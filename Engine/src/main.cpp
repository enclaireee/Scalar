#include "ast.hpp"
#include "calculus.hpp"
#include "ee.hpp"
#include "format.hpp"
#include "giac_backend.hpp"
#include "matrix.hpp"
#include "parser.hpp"
#include "poly.hpp"
#include "simplify.hpp"

#include <yyjson.h>

#include <chrono>
#include <cmath>
#include <cstdio>
#include <iostream>
#include <set>
#include <string>
#include <vector>

using namespace scalar;

namespace {

static void addSafeReal(yyjson_mut_doc* doc, yyjson_mut_val* obj, const char* key, double v) {
    if (std::isfinite(v)) {
        yyjson_mut_obj_add_real(doc, obj, key, v);
    } else {
        yyjson_mut_obj_add_null(doc, obj, key);
    }
}

// Significant digits for the decimal readout of results that aren't a single number
// (solutions, systems, matrices, expressions with variables).
constexpr int kApproxDigits = 6;

static bool isFreeOfVars(const ExprPtr& e) {
    std::set<std::string> fv;
    collectFreeVars(e, fv);
    return fv.empty();
}

/// Replaces every constant sub-expression that isn't a whole number (2/3, sqrt(3), pi/4) with
/// its decimal value, leaving variables and exponents exact:
///   [(2*sqrt(3) + 6)/4, ...] -> [2.36603, ...]     x + 1/2 -> x + 0.5
/// Complex constants and anything that can't be evaluated are kept as they are.
static ExprPtr approximateConstants(const ExprPtr& e, const EvalContext& ctx) {
    if (!e) return e;
    if (e->kind == ExprKind::Real || e->isInteger()) return e;
    if (e->kind == ExprKind::Rational) return Expr::makeReal(e->toDouble());

    const bool isContainer = e->kind == ExprKind::Equation || e->kind == ExprKind::List ||
                             e->kind == ExprKind::Matrix;
    if (!isContainer && isFreeOfVars(e)) {
        std::complex<double> v;
        if (evalComplex(e, ctx, v) && std::isfinite(v.real()) && std::isfinite(v.imag()) &&
            std::abs(v.imag()) <= 1e-12 * std::max(1.0, std::abs(v.real()))) {
            return Expr::makeReal(v.real());
        }
    }

    std::vector<ExprPtr> args;
    args.reserve(e->args.size());
    switch (e->kind) {
        case ExprKind::Pow:
            // Keep the exponent exact: x^2 stays x^2, not x^2.0.
            return Expr::makePow(approximateConstants(e->args[0], ctx), e->args[1]);
        case ExprKind::Add:
        case ExprKind::Mul:
        case ExprKind::Func:
        case ExprKind::Equation:
        case ExprKind::List:
        case ExprKind::Matrix:
            for (const auto& a : e->args) args.push_back(approximateConstants(a, ctx));
            break;
        default:
            return e;
    }
    switch (e->kind) {
        case ExprKind::Add: return Expr::makeAdd(std::move(args));
        case ExprKind::Mul: return Expr::makeMul(std::move(args));
        case ExprKind::Func: return Expr::makeFunc(e->name, std::move(args));
        case ExprKind::Equation: return Expr::makeEq(args[0], args[1]);
        case ExprKind::List: return Expr::makeList(std::move(args));
        case ExprKind::Matrix: return Expr::makeMatrix(e->rows, e->cols, std::move(args));
        default: return e;
    }
}

struct NumericItem {
    std::string name; // "x" for `x = 5/3`, empty for a bare value
    std::complex<double> value;
};

/// The values of a list of solutions (`[2/3, 1]`, `[x = 5/3, y = 2/3]`) or of a single
/// `x = 2/3`, when every one of them is a plain number. Returns false otherwise.
static bool collectNumericItems(const ExprPtr& res, const EvalContext& ctx, std::vector<NumericItem>& out) {
    std::vector<ExprPtr> elems;
    if (res->kind == ExprKind::List) {
        elems = res->args;
    } else if (res->kind == ExprKind::Equation) {
        elems = {res};
    } else {
        return false;
    }
    for (const auto& el : elems) {
        NumericItem item;
        ExprPtr val = el;
        if (el->kind == ExprKind::Equation) {
            if (el->args[0]->kind != ExprKind::Symbol) return false;
            item.name = el->args[0]->name;
            val = el->args[1];
        }
        if (val->kind == ExprKind::List || val->kind == ExprKind::Matrix ||
            val->kind == ExprKind::Equation || !isFreeOfVars(val)) {
            return false;
        }
        if (!evalComplex(val, ctx, item.value) || !std::isfinite(item.value.real()) ||
            !std::isfinite(item.value.imag())) {
            return false;
        }
        out.push_back(std::move(item));
    }
    return !out.empty();
}

static void addId(yyjson_mut_doc* doc, yyjson_mut_val* obj, yyjson_val* idVal) {
    if (!idVal) {
        yyjson_mut_obj_add_int(doc, obj, "id", 0);
    } else if (yyjson_is_int(idVal)) {
        yyjson_mut_obj_add_int(doc, obj, "id", yyjson_get_sint(idVal));
    } else if (yyjson_is_str(idVal)) {
        yyjson_mut_obj_add_strcpy(doc, obj, "id", yyjson_get_str(idVal));
    } else {
        yyjson_mut_obj_add_int(doc, obj, "id", 0);
    }
}

static EvalContext parseContext(yyjson_val* root,
                                std::set<std::string>& knownVars,
                                std::set<std::string>& knownFuncs) {
    EvalContext ctx;
    if (yyjson_val* am = yyjson_obj_get(root, "angleMode")) {
        if (yyjson_is_str(am) && std::string(yyjson_get_str(am)) == "deg") {
            ctx.degMode = true;
        }
    }
    if (yyjson_val* iu = yyjson_obj_get(root, "imagUnit")) {
        if (yyjson_is_str(iu)) {
            std::string s = yyjson_get_str(iu);
            if (s == "i" || s == "j") ctx.imagUnit = s;
        }
    }
    if (yyjson_val* pr = yyjson_obj_get(root, "precision")) {
        if (yyjson_is_int(pr)) {
            ctx.precision = static_cast<int>(yyjson_get_sint(pr));
        }
    }
    if (yyjson_val* anf = yyjson_obj_get(root, "autoNumericFallback")) {
        if (yyjson_is_bool(anf)) {
            ctx.autoNumericFallback = yyjson_get_bool(anf);
        }
    }

    yyjson_val* varsObj = yyjson_obj_get(root, "vars");
    yyjson_val* funcsObj = yyjson_obj_get(root, "funcs");

    // Pass 1: collect all known variable and function names so tokenizer & parser recognize them
    if (varsObj && yyjson_is_obj(varsObj)) {
        yyjson_val *k, *v;
        size_t idx, max;
        yyjson_obj_foreach(varsObj, idx, max, k, v) {
            if (yyjson_is_str(k)) {
                knownVars.insert(yyjson_get_str(k));
            }
        }
    }
    if (funcsObj && yyjson_is_obj(funcsObj)) {
        yyjson_val *k, *v;
        size_t idx, max;
        yyjson_obj_foreach(funcsObj, idx, max, k, v) {
            if (yyjson_is_str(k)) {
                knownFuncs.insert(yyjson_get_str(k));
            }
        }
    }

    // Pass 2: parse user-defined functions
    if (funcsObj && yyjson_is_obj(funcsObj)) {
        yyjson_val *k, *v;
        size_t idx, max;
        yyjson_obj_foreach(funcsObj, idx, max, k, v) {
            if (!yyjson_is_str(k) || !yyjson_is_obj(v)) continue;
            std::string fname = yyjson_get_str(k);
            yyjson_val* bodyVal = yyjson_obj_get(v, "body");
            if (!bodyVal || !yyjson_is_str(bodyVal)) continue;
            std::string bodyStr = yyjson_get_str(bodyVal);
            if (bodyStr.empty()) continue;

            UserFuncDef def;
            std::set<std::string> bodyKnownVars = knownVars;
            if (yyjson_val* paramsVal = yyjson_obj_get(v, "params")) {
                if (yyjson_is_arr(paramsVal)) {
                    yyjson_val* p;
                    size_t pidx, pmax;
                    yyjson_arr_foreach(paramsVal, pidx, pmax, p) {
                        if (yyjson_is_str(p)) {
                            std::string pname = yyjson_get_str(p);
                            def.params.push_back(pname);
                            bodyKnownVars.insert(pname);
                        }
                    }
                }
            }
            try {
                def.body = parseExpr(bodyStr, bodyKnownVars, ctx.degMode, knownFuncs);
                ctx.funcs[fname] = std::move(def);
            } catch (...) {}
        }
    }

    // Pass 3: parse variables (raw numbers, rationals, complex & symbolic expressions)
    if (varsObj && yyjson_is_obj(varsObj)) {
        std::map<std::string, ExprPtr> rawVars;
        yyjson_val *k, *v;
        size_t idx, max;
        yyjson_obj_foreach(varsObj, idx, max, k, v) {
            if (!yyjson_is_str(k)) continue;
            std::string vname = yyjson_get_str(k);
            if (yyjson_is_str(v)) {
                std::string valStr = yyjson_get_str(v);
                if (valStr.empty()) continue;
                try {
                    rawVars[vname] = parseExpr(valStr, knownVars, ctx.degMode, knownFuncs);
                } catch (...) {}
            } else if (yyjson_is_sint(v)) {
                rawVars[vname] = Expr::makeInt(yyjson_get_sint(v));
            } else if (yyjson_is_uint(v)) {
                rawVars[vname] = Expr::makeMPZ(mpz_class(static_cast<unsigned long>(yyjson_get_uint(v))));
            } else if (yyjson_is_num(v)) {
                rawVars[vname] = Expr::makeReal(yyjson_get_num(v));
            }
        }

        // Expand any user function calls inside variable values
        if (!ctx.funcs.empty()) {
            for (auto& [vname, expr] : rawVars) {
                try {
                    expr = expandUserFuncs(expr, ctx.funcs);
                } catch (...) {}
            }
        }

        // Resolve cross-variable references (cycle-safe, bounded passes)
        for (int pass = 0; pass < 8; ++pass) {
            bool changed = false;
            for (auto& [vname, expr] : rawVars) {
                std::map<std::string, ExprPtr> others;
                for (const auto& [oname, oexpr] : rawVars) {
                    if (oname != vname && !dependsOn(oexpr, vname)) {
                        others[oname] = oexpr;
                    }
                }
                if (others.empty()) continue;
                ExprPtr next = substituteVars(expr, others);
                if (!exprEqual(next, expr)) {
                    expr = next;
                    changed = true;
                }
            }
            if (!changed) break;
        }

        EvalContext baseCtx;
        baseCtx.degMode = ctx.degMode;
        baseCtx.imagUnit = ctx.imagUnit;
        baseCtx.precision = ctx.precision;
        baseCtx.autoNumericFallback = ctx.autoNumericFallback;

        for (const auto& [vname, expr] : rawVars) {
            try {
                ctx.vars[vname] = simplify(expr, baseCtx);
            } catch (...) {
                ctx.vars[vname] = expr;
            }
        }
    }

    return ctx;
}

static std::string getStrField(yyjson_val* root, const char* key, const std::string& def = "") {
    if (yyjson_val* v = yyjson_obj_get(root, key)) {
        if (yyjson_is_str(v)) return yyjson_get_str(v);
    }
    return def;
}

static double getNumField(yyjson_val* root, const char* key, double def) {
    if (yyjson_val* v = yyjson_obj_get(root, key)) {
        if (yyjson_is_num(v)) return yyjson_get_num(v);
    }
    return def;
}

static int getIntField(yyjson_val* root, const char* key, int def) {
    if (yyjson_val* v = yyjson_obj_get(root, key)) {
        if (yyjson_is_int(v)) return static_cast<int>(yyjson_get_sint(v));
        if (yyjson_is_num(v)) return static_cast<int>(yyjson_get_num(v));
    }
    return def;
}

static void handleEval(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp,
                       const std::chrono::steady_clock::time_point& t0) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = parseContext(req, knownVars, knownFuncs);

    ExprPtr ast = parseExpr(exprStr, knownVars, ctx.degMode, knownFuncs);
    ExprPtr expanded = expandUserFuncs(ast, ctx.funcs);
    ExprPtr subbed = substituteVars(expanded, ctx.vars);
    ExprPtr res = simplify(subbed, ctx);

    std::string exactStr = toExactString(res, ctx.imagUnit, ctx.precision);
    std::string latexStr = toLatex(res, ctx.imagUnit, ctx.precision);

    // Determine kind, numeric value, polar, bases, plotHint
    std::string kind = "expression";
    std::string plotHint = "none";
    bool isComplex = false;
    bool hasNumeric = false;
    std::complex<double> numVal(0.0, 0.0);

    std::set<std::string> freeVars;
    collectFreeVars(res, freeVars);

    if (res->kind == ExprKind::Matrix) {
        kind = "matrix";
    } else if (res->kind == ExprKind::Equation) {
        kind = "equation";
    } else if (res->kind == ExprKind::List) {
        kind = "expression";
    } else if (isTransferFunction(res, ctx)) {
        kind = "transfer_function";
        plotHint = "bode";
    } else if (freeVars.empty()) {
        if (evalComplex(res, ctx, numVal) && std::isfinite(numVal.real()) && std::isfinite(numVal.imag())) {
            hasNumeric = true;
            if (std::abs(numVal.imag()) > 1e-12) {
                isComplex = true;
                kind = "complex";
            } else {
                numVal = {numVal.real(), 0.0};
                if (res->isInteger()) {
                    kind = "integer";
                } else {
                    kind = "number";
                }
            }
        }
    } else if (freeVars.size() == 1) {
        kind = "expression";
        plotHint = "2d";
    }

    auto t1 = std::chrono::steady_clock::now();
    double elapsedMs = std::chrono::duration<double, std::milli>(t1 - t0).count();

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_strcpy(doc, resp, "exact", exactStr.c_str());
    yyjson_mut_obj_add_strcpy(doc, resp, "latex", latexStr.c_str());

    // Results that aren't one number (solutions, systems, matrices, expressions with variables)
    // still get a decimal readout whenever the exact form holds a fraction or a constant:
    // `numeric` is the result with those constants as decimals, and `numericItems` lists the
    // values of solutions so the app can format them in the user's number style.
    std::string approxStr;
    std::vector<NumericItem> numericItems;
    if (!hasNumeric) {
        ExprPtr approx = approximateConstants(res, ctx);
        std::string candidate = toExactString(approx, ctx.imagUnit, kApproxDigits);
        // Compare at the same precision, so results that are already decimals add nothing.
        if (candidate != toExactString(res, ctx.imagUnit, kApproxDigits)) {
            approxStr = candidate;
            collectNumericItems(res, ctx, numericItems);
        }
    }

    if (hasNumeric) {
        std::string numStr = formatComplexNumeric(numVal, ctx.imagUnit, ctx.precision);
        yyjson_mut_obj_add_strcpy(doc, resp, "numeric", numStr.c_str());
        addSafeReal(doc, resp, "numericValue", numVal.real());
        addSafeReal(doc, resp, "imagValue", numVal.imag());
    } else {
        if (!approxStr.empty()) {
            yyjson_mut_obj_add_strcpy(doc, resp, "numeric", approxStr.c_str());
        } else {
            yyjson_mut_obj_add_null(doc, resp, "numeric");
        }
        yyjson_mut_obj_add_null(doc, resp, "numericValue");
        yyjson_mut_obj_add_real(doc, resp, "imagValue", 0.0);
    }

    if (!numericItems.empty()) {
        yyjson_mut_val* items = yyjson_mut_arr(doc);
        for (const auto& item : numericItems) {
            yyjson_mut_val* obj = yyjson_mut_obj(doc);
            if (item.name.empty()) {
                yyjson_mut_obj_add_null(doc, obj, "name");
            } else {
                yyjson_mut_obj_add_strcpy(doc, obj, "name", item.name.c_str());
            }
            addSafeReal(doc, obj, "re", item.value.real());
            addSafeReal(doc, obj, "im", item.value.imag());
            yyjson_mut_arr_append(items, obj);
        }
        yyjson_mut_obj_add_val(doc, resp, "numericItems", items);
    } else {
        yyjson_mut_obj_add_null(doc, resp, "numericItems");
    }
    yyjson_mut_obj_add_bool(doc, resp, "isComplex", isComplex);

    if (isComplex) {
        double mag = std::abs(numVal);
        double angRad = std::arg(numVal);
        double angDeg = angRad * 180.0 / PI;
        double db = (mag > 1e-300) ? 20.0 * std::log10(mag) : -300.0;
        yyjson_mut_val* polar = yyjson_mut_obj(doc);
        addSafeReal(doc, polar, "mag", mag);
        addSafeReal(doc, polar, "angleDeg", angDeg);
        addSafeReal(doc, polar, "angleRad", angRad);
        addSafeReal(doc, polar, "db", db);
        yyjson_mut_obj_add_val(doc, resp, "polar", polar);
    } else {
        yyjson_mut_obj_add_null(doc, resp, "polar");
    }

    if (kind == "integer" && res->isInteger()) {
        auto b = formatIntBases(res->rat.get_num());
        yyjson_mut_val* bases = yyjson_mut_obj(doc);
        yyjson_mut_obj_add_strcpy(doc, bases, "dec", b.dec.c_str());
        yyjson_mut_obj_add_strcpy(doc, bases, "hex", b.hex.c_str());
        yyjson_mut_obj_add_strcpy(doc, bases, "bin", b.bin.c_str());
        yyjson_mut_obj_add_strcpy(doc, bases, "oct", b.oct.c_str());
        yyjson_mut_obj_add_val(doc, resp, "bases", bases);
    } else {
        yyjson_mut_obj_add_null(doc, resp, "bases");
    }

    yyjson_mut_obj_add_strcpy(doc, resp, "kind", kind.c_str());
    yyjson_mut_obj_add_strcpy(doc, resp, "plotHint", plotHint.c_str());
    addSafeReal(doc, resp, "elapsedMs", elapsedMs);
    yyjson_mut_obj_add_null(doc, resp, "error");
}

static void handleInspect(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = parseContext(req, knownVars, knownFuncs);

    ExprPtr ast = parseExpr(exprStr, knownVars, ctx.degMode, knownFuncs);
    ExprPtr expanded = expandUserFuncs(ast, ctx.funcs);
    ExprPtr res = simplify(substituteVars(expanded, ctx.vars), ctx);

    yyjson_mut_val* items = yyjson_mut_arr(doc);
    auto pushItem = [&](const std::string& label, const std::string& ex, const std::string& lx) {
        yyjson_mut_val* it = yyjson_mut_obj(doc);
        yyjson_mut_obj_add_strcpy(doc, it, "label", label.c_str());
        yyjson_mut_obj_add_strcpy(doc, it, "exact", ex.c_str());
        yyjson_mut_obj_add_strcpy(doc, it, "latex", lx.c_str());
        yyjson_mut_arr_append(items, it);
    };
    auto pushExpr = [&](const std::string& label, const ExprPtr& e) {
        pushItem(label, toExactString(e, ctx.imagUnit, ctx.precision), toLatex(e, ctx.imagUnit, ctx.precision));
    };

    std::set<std::string> fv;
    collectFreeVars(res, fv);

    auto pushPoleZeroAndStability = [&](const ExprPtr& targetExpr, const std::string& pzVar) {
        try {
            auto pz = computePoleZero(targetExpr, pzVar, ctx);
            if (!pz.poles.empty()) {
                bool hasRHP = false;
                bool hasImagAxis = false;
                for (const auto& p : pz.poles) {
                    if (p.real() > 1e-9) {
                        hasRHP = true;
                        break;
                    }
                    if (std::abs(p.real()) <= 1e-9) {
                        hasImagAxis = true;
                    }
                }
                std::string stab = hasRHP ? "Unstable" : (hasImagAxis ? "Marginally Stable" : "BIBO Stable");
                pushItem("Stability", stab, "\\text{" + stab + "}");
            }
            std::string pStr, zStr;
            for (size_t i = 0; i < pz.poles.size(); ++i) {
                if (i > 0) pStr += ", ";
                pStr += formatComplexNumeric(pz.poles[i], ctx.imagUnit, 6);
            }
            for (size_t i = 0; i < pz.zeros.size(); ++i) {
                if (i > 0) zStr += ", ";
                zStr += formatComplexNumeric(pz.zeros[i], ctx.imagUnit, 6);
            }
            pushItem("Poles", pStr.empty() ? "none" : pStr, pStr.empty() ? "\\text{none}" : pStr);
            pushItem("Zeros", zStr.empty() ? "none" : zStr, zStr.empty() ? "\\text{none}" : zStr);
        } catch (...) {}
    };

    if (res->kind == ExprKind::Equation) {
        if (!fv.empty()) {
            try {
                ExprPtr sol = solveEquation(res, *fv.begin(), ctx);
                pushExpr("Solutions (" + *fv.begin() + ")", sol);
            } catch (...) {}
        }
    } else if (res->kind == ExprKind::Matrix) {
        if (res->rows == res->cols) {
            try { pushExpr("Determinant", matrixDet(res, ctx)); } catch (...) {}
            try { pushExpr("Trace", matrixTrace(res, ctx)); } catch (...) {}
            try { pushExpr("Inverse", matrixInv(res, ctx)); } catch (...) {}
            try { pushExpr("Eigenvalues", matrixEigenvals(res, ctx)); } catch (...) {}
        }
        try { pushExpr("RREF", matrixRref(res, ctx)); } catch (...) {}
        try { pushExpr("Transpose", matrixTranspose(res)); } catch (...) {}
    } else if (isTransferFunction(res, ctx)) {
        const std::string tfVar = *fv.begin();
        pushPoleZeroAndStability(res, tfVar);
        try {
            ExprPtr dc = simplify(substitute(res, tfVar, Expr::makeInt(0)), ctx);
            pushExpr("DC Gain", dc);
        } catch (...) {}
        ExprPtr sDomain = (tfVar == "s") ? res : toSDomainExpr(res, tfVar, ctx);
        try {
            ExprPtr pf = partialFractionsExpr(sDomain, "s", ctx);
            if (!exprEqual(pf, sDomain)) pushExpr("Partial Fractions", pf);
        } catch (...) {}
        try {
            ExprPtr il = inverseLaplaceTransform(sDomain, "s", "t", ctx);
            if (!(il->kind == ExprKind::Func && il->name == "ilaplace")) {
                pushExpr("Impulse Response h(t)", il);
            }
        } catch (...) {}
    } else if (fv.size() == 1) {
        const std::string& var = *fv.begin();
        if (isRationalTransferFunction(res, var, ctx)) {
            pushPoleZeroAndStability(res, var);
        }
        try {
            ExprPtr expd = expandExpr(res, ctx);
            if (!exprEqual(expd, res)) pushExpr("Expanded", expd);
        } catch (...) {}
        try {
            ExprPtr fac = factorExpr(res, ctx);
            if (!exprEqual(fac, res)) pushExpr("Factored", fac);
        } catch (...) {}
        try {
            ExprPtr pf = partialFractionsExpr(res, var, ctx);
            if (!exprEqual(pf, res)) pushExpr("Partial Fractions", pf);
        } catch (...) {}
        try {
            ExprPtr d = diffExpr(res, var, ctx);
            pushExpr("Derivative", d);
        } catch (...) {}
        try {
            ExprPtr ig = indefiniteIntegral(res, var, ctx);
            if (!(ig->kind == ExprKind::Func && ig->name == "int")) {
                pushExpr("Integral", ig);
            }
        } catch (...) {}
        try {
            ExprPtr roots = solveEquation(res, var, ctx);
            pushExpr("Roots", roots);
        } catch (...) {}
    } else if (fv.empty()) {
        std::complex<double> z;
        if (evalComplex(res, ctx, z) && std::isfinite(z.real()) && std::isfinite(z.imag())) {
            if (std::abs(z.imag()) > 1e-12) {
                double mag = std::abs(z);
                double angDeg = std::arg(z) * 180.0 / PI;
                double db = (mag > 1e-300) ? 20.0 * std::log10(mag) : -300.0;
                std::string polarS = formatDouble(mag, 6) + " ∠ " + formatDouble(angDeg, 4) + "°";
                std::string polarL = formatDouble(mag, 6) + " \\angle " + formatDouble(angDeg, 4) + "^\\circ";
                pushItem("Polar Form", polarS, polarL);
                pushItem("Magnitude (dB)", formatDouble(db, 4) + " dB", formatDouble(db, 4) + "\\text{ dB}");
                std::string conjS = formatComplexNumeric(std::conj(z), ctx.imagUnit, ctx.precision);
                pushItem("Conjugate", conjS, conjS);
            } else {
                if (res->isInteger()) {
                    auto b = formatIntBases(res->rat.get_num());
                    pushItem("Hexadecimal", b.hex, "\\texttt{" + b.hex + "}");
                    pushItem("Binary", b.bin, "\\texttt{" + b.bin + "}");
                    pushItem("Octal", b.oct, "\\texttt{" + b.oct + "}");
                } else {
                    std::string ns = formatDouble(z.real(), ctx.precision);
                    pushItem("Decimal", ns, ns);
                }
                if (z.real() > 0.0) {
                    double db20 = 20.0 * std::log10(z.real());
                    double db10 = 10.0 * std::log10(z.real());
                    pushItem("dB (20 log10)", formatDouble(db20, 4) + " dB", formatDouble(db20, 4) + "\\text{ dB}");
                    pushItem("dB (10 log10)", formatDouble(db10, 4) + " dB", formatDouble(db10, 4) + "\\text{ dB}");
                }
            }
        }
    }

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_val(doc, resp, "items", items);
    yyjson_mut_obj_add_null(doc, resp, "error");
}

static void handlePlot2D(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");
    std::string var = getStrField(req, "var", "x");
    double xMin = getNumField(req, "xMin", -10.0);
    double xMax = getNumField(req, "xMax", 10.0);
    int samples = getIntField(req, "samples", 400);

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = parseContext(req, knownVars, knownFuncs);
    ctx.vars.erase(var); // don't overwrite plot variable

    ExprPtr ast = parseExpr(exprStr, knownVars, ctx.degMode, knownFuncs);
    ExprPtr expanded = expandUserFuncs(ast, ctx.funcs);
    ExprPtr res = simplify(substituteVars(expanded, ctx.vars), ctx);
    if (res->kind == ExprKind::Equation) res = simplify(sub(res->args[0], res->args[1]), ctx);

    auto p = computePlot2D(res, var, xMin, xMax, samples, ctx);

    auto writePairs = [&](const std::vector<std::pair<double, double>>& vec) {
        yyjson_mut_val* arr = yyjson_mut_arr(doc);
        for (const auto& pt : vec) {
            if (!std::isfinite(pt.first) || !std::isfinite(pt.second)) continue;
            yyjson_mut_val* pair = yyjson_mut_arr(doc);
            yyjson_mut_arr_add_real(doc, pair, pt.first);
            yyjson_mut_arr_add_real(doc, pair, pt.second);
            yyjson_mut_arr_append(arr, pair);
        }
        return arr;
    };

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_val(doc, resp, "points", writePairs(p.points));
    yyjson_mut_obj_add_val(doc, resp, "roots", writePairs(p.roots));
    yyjson_mut_obj_add_val(doc, resp, "extrema", writePairs(p.extrema));
    yyjson_mut_obj_add_null(doc, resp, "error");
}

static void handleBode(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");
    std::string var = getStrField(req, "var", "s");
    double fMin = getNumField(req, "fMin", 1.0);
    double fMax = getNumField(req, "fMax", 1e6);
    int samples = getIntField(req, "samples", 300);

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = parseContext(req, knownVars, knownFuncs);
    ctx.vars.erase(var);

    ExprPtr ast = parseExpr(exprStr, knownVars, ctx.degMode, knownFuncs);
    ExprPtr expanded = expandUserFuncs(ast, ctx.funcs);
    ExprPtr res = simplify(substituteVars(expanded, ctx.vars), ctx);

    auto b = computeBode(res, var, fMin, fMax, samples, ctx);

    auto writeVec = [&](const std::vector<double>& v) {
        yyjson_mut_val* arr = yyjson_mut_arr(doc);
        for (double x : v) yyjson_mut_arr_add_real(doc, arr, std::isfinite(x) ? x : 0.0);
        return arr;
    };

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_val(doc, resp, "freqs", writeVec(b.freqs));
    yyjson_mut_obj_add_val(doc, resp, "magDb", writeVec(b.magDb));
    yyjson_mut_obj_add_val(doc, resp, "phaseDeg", writeVec(b.phaseDeg));
    if (b.cutoffHz.has_value()) addSafeReal(doc, resp, "cutoffHz", *b.cutoffHz);
    else yyjson_mut_obj_add_null(doc, resp, "cutoffHz");
    if (b.gainMarginDb.has_value()) addSafeReal(doc, resp, "gainMarginDb", *b.gainMarginDb);
    else yyjson_mut_obj_add_null(doc, resp, "gainMarginDb");
    if (b.phaseMarginDeg.has_value()) addSafeReal(doc, resp, "phaseMarginDeg", *b.phaseMarginDeg);
    else yyjson_mut_obj_add_null(doc, resp, "phaseMarginDeg");
    yyjson_mut_obj_add_null(doc, resp, "error");
}

static void handlePoleZero(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");
    std::string var = getStrField(req, "var", "s");

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = parseContext(req, knownVars, knownFuncs);
    ctx.vars.erase(var);

    ExprPtr ast = parseExpr(exprStr, knownVars, ctx.degMode, knownFuncs);
    ExprPtr expanded = expandUserFuncs(ast, ctx.funcs);
    ExprPtr res = simplify(substituteVars(expanded, ctx.vars), ctx);

    auto pz = computePoleZero(res, var, ctx);

    auto writeComplex = [&](const std::vector<std::complex<double>>& vec) {
        yyjson_mut_val* arr = yyjson_mut_arr(doc);
        for (const auto& c : vec) {
            yyjson_mut_val* pair = yyjson_mut_arr(doc);
            yyjson_mut_arr_add_real(doc, pair, std::isfinite(c.real()) ? c.real() : 0.0);
            yyjson_mut_arr_add_real(doc, pair, std::isfinite(c.imag()) ? c.imag() : 0.0);
            yyjson_mut_arr_append(arr, pair);
        }
        return arr;
    };

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_val(doc, resp, "poles", writeComplex(pz.poles));
    yyjson_mut_obj_add_val(doc, resp, "zeros", writeComplex(pz.zeros));
    yyjson_mut_obj_add_null(doc, resp, "error");
}

} // namespace

int main() {
    std::ios::sync_with_stdio(false);
    std::cin.tie(nullptr);

    std::string line;
    while (std::getline(std::cin, line)) {
        if (line.empty()) continue;

        auto t0 = std::chrono::steady_clock::now();
        yyjson_doc* inDoc = yyjson_read(line.data(), line.size(), 0);
        yyjson_mut_doc* outDoc = yyjson_mut_doc_new(nullptr);
        yyjson_mut_val* resp = yyjson_mut_obj(outDoc);
        yyjson_mut_doc_set_root(outDoc, resp);

        if (!inDoc) {
            yyjson_mut_obj_add_int(outDoc, resp, "id", 0);
            yyjson_mut_obj_add_bool(outDoc, resp, "ok", false);
            yyjson_mut_obj_add_strcpy(outDoc, resp, "error", "Invalid JSON input");
        } else {
            yyjson_val* root = yyjson_doc_get_root(inDoc);
            yyjson_val* idVal = yyjson_obj_get(root, "id");
            addId(outDoc, resp, idVal);

            std::string op = getStrField(root, "op", "eval");
            try {
                if (op == "eval") {
                    handleEval(root, outDoc, resp, t0);
                } else if (op == "inspect") {
                    handleInspect(root, outDoc, resp);
                } else if (op == "plot2d") {
                    handlePlot2D(root, outDoc, resp);
                } else if (op == "bode") {
                    handleBode(root, outDoc, resp);
                } else if (op == "polezero") {
                    handlePoleZero(root, outDoc, resp);
                } else {
                    throw std::runtime_error("Unknown op: " + op);
                }
            } catch (const std::exception& ex) {
                yyjson_mut_obj_add_bool(outDoc, resp, "ok", false);
                yyjson_mut_obj_add_strcpy(outDoc, resp, "error", ex.what());
            } catch (...) {
                yyjson_mut_obj_add_bool(outDoc, resp, "ok", false);
                yyjson_mut_obj_add_strcpy(outDoc, resp, "error", "Internal engine error");
            }
            yyjson_doc_free(inDoc);
        }

        size_t len = 0;
        char* jsonStr = yyjson_mut_write(outDoc, 0, &len);
        if (jsonStr) {
            std::fwrite(jsonStr, 1, len, stdout);
            std::fputc('\n', stdout);
            std::fflush(stdout);
            std::free(jsonStr);
        }
        yyjson_mut_doc_free(outDoc);
    }

    return 0;
}
