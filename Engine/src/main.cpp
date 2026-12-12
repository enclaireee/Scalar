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

#include <algorithm>
#include <chrono>
#include <climits>
#include <cmath>
#include <condition_variable>
#include <cstdio>
#include <deque>
#include <iostream>
#include <list>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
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

// Bounded least-recently-used map (entry count and approximate byte budget).
template <typename V>
class LruCache {
public:
    LruCache(size_t maxEntries, size_t maxBytes) : maxEntries_(maxEntries), maxBytes_(maxBytes) {}

    V* get(const std::string& key) {
        auto it = index_.find(key);
        if (it == index_.end()) return nullptr;
        entries_.splice(entries_.begin(), entries_, it->second);
        return &it->second->value;
    }

    void put(const std::string& key, V value, size_t bytes) {
        if (bytes > maxBytes_ / 4) return; // never let one entry dominate
        auto it = index_.find(key);
        if (it != index_.end()) {
            bytes_ -= it->second->bytes;
            entries_.erase(it->second);
            index_.erase(it);
        }
        entries_.push_front(Entry{key, std::move(value), bytes});
        index_[key] = entries_.begin();
        bytes_ += bytes;
        while (!entries_.empty() && (entries_.size() > maxEntries_ || bytes_ > maxBytes_)) {
            bytes_ -= entries_.back().bytes;
            index_.erase(entries_.back().key);
            entries_.pop_back();
        }
    }

private:
    struct Entry {
        std::string key;
        V value;
        size_t bytes;
    };
    size_t maxEntries_;
    size_t maxBytes_;
    size_t bytes_ = 0;
    std::list<Entry> entries_;
    std::unordered_map<std::string, typename std::list<Entry>::iterator> index_;
};

// Per-variable memo for parseContext. Each sheet line sends a slightly different environment, so
// whole-context caching alone misses whenever an earlier line changes; but most individual binding
// strings repeat across requests. Parsing depends only on the text, the angle mode and which of
// the known variable/function names occur in that text (the tokenizer only ever asks whether a
// name it read is known), so that is the key. The simplified form also depends on the numeric
// settings, which are part of the key too.
struct VarMemo {
    bool parseFailed = false;
    ExprPtr parsed;
    ExprPtr simplified; // simplify(parsed) under the keyed settings, filled lazily
};

static LruCache<VarMemo>& varMemoCache() {
    static LruCache<VarMemo> cache(4096, 4u << 20);
    return cache;
}

static std::string varMemoKey(const std::string& text, const EvalContext& ctx,
                              const std::set<std::string>& knownVars,
                              const std::set<std::string>& knownFuncs) {
    std::string key;
    key.reserve(text.size() + 64);
    key += ctx.degMode ? 'D' : 'R';
    key += ctx.imagUnit;
    key += std::to_string(ctx.precision);
    key += ctx.autoNumericFallback ? 'A' : 'a';
    key += '\x1f';
    key += text;
    key += "\x1f" "V";
    for (const auto& name : knownVars) {
        if (!name.empty() && text.find(name) != std::string::npos) {
            key += name;
            key += ',';
        }
    }
    key += "\x1f" "F";
    for (const auto& name : knownFuncs) {
        if (!name.empty() && text.find(name) != std::string::npos) {
            key += name;
            key += ',';
        }
    }
    return key;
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
            } catch (const CancelledError&) {
                throw;
            } catch (...) {}
        }
    }

    // Pass 3: parse variables (raw numbers, rationals, complex & symbolic expressions)
    if (varsObj && yyjson_is_obj(varsObj)) {
        std::map<std::string, ExprPtr> rawVars;
        std::map<std::string, std::string> memoKeys; // var -> VarMemo key, for memoized simplify
        yyjson_val *k, *v;
        size_t idx, max;
        yyjson_obj_foreach(varsObj, idx, max, k, v) {
            if (!yyjson_is_str(k)) continue;
            std::string vname = yyjson_get_str(k);
            if (yyjson_is_str(v)) {
                std::string valStr = yyjson_get_str(v);
                if (valStr.empty()) continue;
                std::string key = varMemoKey(valStr, ctx, knownVars, knownFuncs);
                if (const VarMemo* hit = varMemoCache().get(key)) {
                    if (!hit->parseFailed) {
                        rawVars[vname] = hit->parsed;
                        memoKeys[vname] = key;
                    }
                    continue;
                }
                VarMemo fresh;
                try {
                    fresh.parsed = parseExpr(valStr, knownVars, ctx.degMode, knownFuncs);
                } catch (const CancelledError&) {
                    throw;
                } catch (...) {
                    fresh.parseFailed = true;
                }
                if (!fresh.parseFailed) {
                    rawVars[vname] = fresh.parsed;
                    memoKeys[vname] = key;
                }
                varMemoCache().put(key, std::move(fresh), key.size() * 4 + 256);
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
                } catch (const CancelledError&) {
                    throw;
                } catch (...) {}
            }
        }

        // Resolve cross-variable references (cycle-safe, bounded passes). Skipped entirely when no
        // value mentions another variable's name, which is the common case for Workbench sheets
        // (each binding arrives already evaluated), since substitution would then change nothing.
        bool hasCrossRefs = false;
        if (rawVars.size() > 1) {
            for (const auto& [vname, expr] : rawVars) {
                std::set<std::string> syms;
                collectAllSymbols(expr, syms);
                for (const auto& sym : syms) {
                    if (sym != vname && rawVars.count(sym)) {
                        hasCrossRefs = true;
                        break;
                    }
                }
                if (hasCrossRefs) break;
            }
        }
        for (int pass = 0; hasCrossRefs && pass < 8; ++pass) {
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
            // Reuse the memoized simplification when expansion/resolution left the parsed value
            // untouched (same node, thanks to structure sharing).
            VarMemo* memo = nullptr;
            auto mk = memoKeys.find(vname);
            if (mk != memoKeys.end()) {
                memo = varMemoCache().get(mk->second);
                if (memo && memo->parsed != expr) memo = nullptr;
            }
            if (memo && memo->simplified) {
                ctx.vars[vname] = memo->simplified;
                continue;
            }
            try {
                ctx.vars[vname] = simplify(expr, baseCtx);
                if (memo && !cancelFlag().load()) memo->simplified = ctx.vars[vname];
            } catch (const CancelledError&) {
                throw;
            } catch (...) {
                ctx.vars[vname] = expr;
            }
        }
    }

    return ctx;
}

// ---------------------------------------------------------------------------------------------
// Caching
//
// The client is stateless: every request carries the full variable/function environment, and a
// Workbench sheet re-sends identical requests for every unchanged line on each keystroke. Two LRU
// caches keyed by a canonical (key-sorted) serialization of the request avoid redoing that work:
//   * contextCache: parsed + simplified EvalContext for a given environment and settings
//   * responseCache: the full response body for a given request (minus its id)
// Both are exact: the engine is a pure function of the request.
// ---------------------------------------------------------------------------------------------

// Deterministic JSON text for a value: object keys sorted, so dictionaries that differ only in key
// order (Swift's JSONEncoder does not sort) produce the same cache key.
static void appendCanonicalJson(yyjson_val* v, std::string& out, int depth = 0) {
    if (!v || depth > 64) {
        out += "null";
        return;
    }
    if (yyjson_is_obj(v)) {
        std::vector<std::pair<std::string, yyjson_val*>> kv;
        yyjson_val *k, *val;
        size_t idx, max;
        yyjson_obj_foreach(v, idx, max, k, val) {
            kv.emplace_back(std::string(yyjson_get_str(k), yyjson_get_len(k)), val);
        }
        std::stable_sort(kv.begin(), kv.end(),
                         [](const auto& a, const auto& b) { return a.first < b.first; });
        out += '{';
        bool first = true;
        for (const auto& [key, item] : kv) {
            if (!first) out += ',';
            first = false;
            out += '"';
            for (char c : key) {
                if (c == '"' || c == '\\') out += '\\';
                out += c;
            }
            out += "\":";
            appendCanonicalJson(item, out, depth + 1);
        }
        out += '}';
        return;
    }
    if (yyjson_is_arr(v)) {
        out += '[';
        yyjson_val* item;
        size_t idx, max;
        yyjson_arr_foreach(v, idx, max, item) {
            if (idx > 0) out += ',';
            appendCanonicalJson(item, out, depth + 1);
        }
        out += ']';
        return;
    }
    size_t len = 0;
    char* text = yyjson_val_write(v, 0, &len);
    if (text) {
        out.append(text, len);
        std::free(text);
    }
}

struct CachedContext {
    EvalContext ctx;
    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
};

static LruCache<CachedContext>& contextCache() {
    static LruCache<CachedContext> cache(64, 4u << 20);
    return cache;
}

// Same as parseContext, memoized on exactly the request fields parseContext reads.
static EvalContext loadContext(yyjson_val* root,
                               std::set<std::string>& knownVars,
                               std::set<std::string>& knownFuncs) {
    std::string key;
    static const char* fields[] = {"angleMode", "imagUnit", "precision", "autoNumericFallback", "vars", "funcs"};
    for (const char* f : fields) {
        key += f;
        key += '=';
        appendCanonicalJson(yyjson_obj_get(root, f), key);
        key += ';';
    }
    if (const CachedContext* hit = contextCache().get(key)) {
        knownVars = hit->knownVars;
        knownFuncs = hit->knownFuncs;
        return hit->ctx;
    }
    CachedContext fresh;
    fresh.ctx = parseContext(root, fresh.knownVars, fresh.knownFuncs);
    knownVars = fresh.knownVars;
    knownFuncs = fresh.knownFuncs;
    EvalContext out = fresh.ctx;
    if (cancelFlag().load()) return out; // possibly incomplete: never cache
    size_t approxBytes = key.size() + 256 * (fresh.ctx.vars.size() + fresh.ctx.funcs.size() + 1);
    contextCache().put(key, std::move(fresh), approxBytes);
    return out;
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
        if (yyjson_is_int(v)) {
            int64_t s = yyjson_get_sint(v);
            if (s < INT_MIN) return INT_MIN;
            if (s > INT_MAX) return INT_MAX;
            return static_cast<int>(s);
        }
        if (yyjson_is_num(v)) {
            double d = yyjson_get_num(v);
            if (!std::isfinite(d)) return def;
            if (d < static_cast<double>(INT_MIN)) return INT_MIN;
            if (d > static_cast<double>(INT_MAX)) return INT_MAX;
            return static_cast<int>(d);
        }
    }
    return def;
}

static void handleEval(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = loadContext(req, knownVars, knownFuncs);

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
    yyjson_mut_obj_add_null(doc, resp, "error");
}

static void handleInspect(yyjson_val* req, yyjson_mut_doc* doc, yyjson_mut_val* resp) {
    std::string exprStr = getStrField(req, "expr");
    if (exprStr.empty()) throw std::runtime_error("Empty expression");

    std::set<std::string> knownVars;
    std::set<std::string> knownFuncs;
    EvalContext ctx = loadContext(req, knownVars, knownFuncs);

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
                bool unstable = false;
                bool hasImagAxis = false;
                std::vector<std::complex<double>> imagAxisPoles;
                for (const auto& p : pz.poles) {
                    if (p.real() > 1e-9) {
                        unstable = true;
                        break;
                    }
                    if (std::abs(p.real()) <= 1e-9) {
                        // Repeated poles on the jw-axis (e.g. 1/s^2, 1/(s^2+w^2)^2) are unstable!
                        for (const auto& prev : imagAxisPoles) {
                            if (std::abs(p - prev) < 1e-5) {
                                unstable = true;
                                break;
                            }
                        }
                        if (unstable) break;
                        imagAxisPoles.push_back(p);
                        hasImagAxis = true;
                    }
                }
                std::string stab = unstable ? "Unstable" : (hasImagAxis ? "Marginally Stable" : "BIBO Stable");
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
        } catch (const CancelledError&) {
            throw;
        } catch (...) {}
    };

    if (res->kind == ExprKind::Equation) {
        if (!fv.empty()) {
            try {
                ExprPtr sol = solveEquation(res, *fv.begin(), ctx);
                pushExpr("Solutions (" + *fv.begin() + ")", sol);
            } catch (const CancelledError&) { throw; } catch (...) {}
        }
    } else if (res->kind == ExprKind::Matrix) {
        if (res->rows == res->cols) {
            try { pushExpr("Determinant", matrixDet(res, ctx)); } catch (const CancelledError&) { throw; } catch (...) {}
            try { pushExpr("Trace", matrixTrace(res, ctx)); } catch (const CancelledError&) { throw; } catch (...) {}
            try { pushExpr("Inverse", matrixInv(res, ctx)); } catch (const CancelledError&) { throw; } catch (...) {}
            try { pushExpr("Eigenvalues", matrixEigenvals(res, ctx)); } catch (const CancelledError&) { throw; } catch (...) {}
        }
        try { pushExpr("RREF", matrixRref(res, ctx)); } catch (const CancelledError&) { throw; } catch (...) {}
        try { pushExpr("Transpose", matrixTranspose(res)); } catch (const CancelledError&) { throw; } catch (...) {}
    } else if (isTransferFunction(res, ctx)) {
        const std::string tfVar = *fv.begin();
        pushPoleZeroAndStability(res, tfVar);
        try {
            ExprPtr dc = simplify(substitute(res, tfVar, Expr::makeInt(0)), ctx);
            pushExpr("DC Gain", dc);
        } catch (const CancelledError&) { throw; } catch (...) {}
        ExprPtr sDomain = (tfVar == "s") ? res : toSDomainExpr(res, tfVar, ctx);
        try {
            ExprPtr pf = partialFractionsExpr(sDomain, "s", ctx);
            if (!exprEqual(pf, sDomain)) pushExpr("Partial Fractions", pf);
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr il = inverseLaplaceTransform(sDomain, "s", "t", ctx);
            if (!(il->kind == ExprKind::Func && il->name == "ilaplace")) {
                pushExpr("Impulse Response h(t)", il);
            }
        } catch (const CancelledError&) { throw; } catch (...) {}
    } else if (fv.size() == 1) {
        const std::string& var = *fv.begin();
        if (isRationalTransferFunction(res, var, ctx)) {
            pushPoleZeroAndStability(res, var);
        }
        try {
            ExprPtr expd = expandExpr(res, ctx);
            if (!exprEqual(expd, res)) pushExpr("Expanded", expd);
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr fac = factorExpr(res, ctx);
            if (!exprEqual(fac, res)) pushExpr("Factored", fac);
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr pf = partialFractionsExpr(res, var, ctx);
            if (!exprEqual(pf, res)) pushExpr("Partial Fractions", pf);
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr d = diffExpr(res, var, ctx);
            pushExpr("Derivative", d);
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr ig = indefiniteIntegral(res, var, ctx);
            if (!(ig->kind == ExprKind::Func && ig->name == "int")) {
                pushExpr("Integral", ig);
            }
        } catch (const CancelledError&) { throw; } catch (...) {}
        try {
            ExprPtr roots = solveEquation(res, var, ctx);
            pushExpr("Roots", roots);
        } catch (const CancelledError&) { throw; } catch (...) {}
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
    EvalContext ctx = loadContext(req, knownVars, knownFuncs);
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

    yyjson_mut_val* xsArr = yyjson_mut_arr(doc);
    yyjson_mut_val* ysArr = yyjson_mut_arr(doc);
    for (const auto& pt : p.points) {
        if (!std::isfinite(pt.first) || !std::isfinite(pt.second)) continue;
        yyjson_mut_arr_add_real(doc, xsArr, pt.first);
        yyjson_mut_arr_add_real(doc, ysArr, pt.second);
    }

    yyjson_mut_obj_add_bool(doc, resp, "ok", true);
    yyjson_mut_obj_add_val(doc, resp, "xs", xsArr);
    yyjson_mut_obj_add_val(doc, resp, "ys", ysArr);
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
    EvalContext ctx = loadContext(req, knownVars, knownFuncs);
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
    EvalContext ctx = loadContext(req, knownVars, knownFuncs);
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

// ---------------------------------------------------------------------------------------------
// Request loop
//
// A reader thread drains stdin so a {"op":"cancel","id":N} line can interrupt request N while the
// main thread is computing it (cooperative: long-running code calls checkCancel()). Requests are
// still answered strictly in order, one at a time, on the main thread.
// ---------------------------------------------------------------------------------------------

struct Inbox {
    std::mutex mu;
    std::condition_variable cv;
    std::deque<std::string> lines;
    bool eof = false;
    long long running = LLONG_MIN;     // id being computed now
    long long lastStarted = LLONG_MIN; // highest id started so far
    std::unordered_set<long long> cancelledQueued;
};

static bool parseCancel(const std::string& line, long long& target) {
    if (line.find("\"cancel\"") == std::string::npos) return false;
    yyjson_doc* d = yyjson_read(line.data(), line.size(), 0);
    if (!d) return false;
    bool isCancel = false;
    yyjson_val* root = yyjson_doc_get_root(d);
    yyjson_val* op = yyjson_obj_get(root, "op");
    yyjson_val* id = yyjson_obj_get(root, "id");
    if (op && yyjson_is_str(op) && std::string(yyjson_get_str(op)) == "cancel" && id && yyjson_is_int(id)) {
        target = yyjson_get_sint(id);
        isCancel = true;
    }
    yyjson_doc_free(d);
    return isCancel;
}

static void readerLoop(Inbox& in) {
    std::string line;
    while (std::getline(std::cin, line)) {
        if (line.empty()) continue;
        long long target = 0;
        if (parseCancel(line, target)) {
            std::lock_guard<std::mutex> lock(in.mu);
            if (in.running == target) {
                cancelFlag().store(true);
            } else if (target > in.lastStarted) {
                in.cancelledQueued.insert(target); // still queued: answer it as cancelled when reached
            }
            continue;
        }
        {
            std::lock_guard<std::mutex> lock(in.mu);
            in.lines.push_back(std::move(line));
        }
        in.cv.notify_one();
        line.clear();
    }
    {
        std::lock_guard<std::mutex> lock(in.mu);
        in.eof = true;
    }
    in.cv.notify_one();
}

static std::string idJson(yyjson_val* idVal) {
    if (idVal && yyjson_is_int(idVal)) return std::to_string(yyjson_get_sint(idVal));
    if (idVal && yyjson_is_str(idVal)) {
        size_t len = 0;
        char* text = yyjson_val_write(idVal, 0, &len);
        std::string out = text ? std::string(text, len) : "0";
        std::free(text);
        return out;
    }
    return "0";
}

// Writes {"id":<id>,<body>[,"elapsedMs":x]} as one line. `body` is the response object's members.
static void writeResponse(const std::string& id, const std::string& body, bool withElapsed, double elapsedMs) {
    std::string out;
    out.reserve(body.size() + 48);
    out += "{\"id\":";
    out += id;
    if (!body.empty()) {
        out += ',';
        out += body;
    }
    if (withElapsed && std::isfinite(elapsedMs)) {
        char buf[64];
        std::snprintf(buf, sizeof(buf), ",\"elapsedMs\":%.6g", elapsedMs);
        out += buf;
    }
    out += "}\n";
    std::fwrite(out.data(), 1, out.size(), stdout);
    std::fflush(stdout);
}

static std::string errorBody(const char* message) {
    yyjson_mut_doc* doc = yyjson_mut_doc_new(nullptr);
    yyjson_mut_val* obj = yyjson_mut_obj(doc);
    yyjson_mut_doc_set_root(doc, obj);
    yyjson_mut_obj_add_bool(doc, obj, "ok", false);
    yyjson_mut_obj_add_strcpy(doc, obj, "error", message);
    size_t len = 0;
    char* text = yyjson_mut_write(doc, 0, &len);
    std::string body = (text && len >= 2) ? std::string(text + 1, len - 2) : "\"ok\":false";
    std::free(text);
    yyjson_mut_doc_free(doc);
    return body;
}

static LruCache<std::string>& responseCache() {
    static LruCache<std::string> cache(512, 6u << 20);
    return cache;
}

static void processLine(const std::string& line, Inbox& inbox) {
    auto t0 = std::chrono::steady_clock::now();
    yyjson_doc* inDoc = yyjson_read(line.data(), line.size(), 0);
    if (!inDoc) {
        writeResponse("0", errorBody("Invalid JSON input"), false, 0.0);
        return;
    }
    yyjson_val* root = yyjson_doc_get_root(inDoc);
    yyjson_val* idVal = yyjson_obj_get(root, "id");
    const std::string id = idJson(idVal);
    const bool hasIntId = idVal && yyjson_is_int(idVal);
    const long long intId = hasIntId ? yyjson_get_sint(idVal) : LLONG_MIN;
    const std::string op = getStrField(root, "op", "eval");
    const bool isEval = (op == "eval");

    {
        std::lock_guard<std::mutex> lock(inbox.mu);
        if (hasIntId && inbox.cancelledQueued.erase(intId)) {
            yyjson_doc_free(inDoc);
            writeResponse(id, errorBody("cancelled"), false, 0.0);
            return;
        }
        inbox.running = intId;
        if (hasIntId) inbox.lastStarted = std::max(inbox.lastStarted, intId);
        cancelFlag().store(false);
    }

    // Cache key: the whole request except its id
    std::string cacheKey;
    {
        yyjson_val *k, *v;
        size_t idx, max;
        std::vector<std::pair<std::string, yyjson_val*>> kv;
        if (yyjson_is_obj(root)) {
            yyjson_obj_foreach(root, idx, max, k, v) {
                std::string key(yyjson_get_str(k), yyjson_get_len(k));
                if (key != "id") kv.emplace_back(std::move(key), v);
            }
        }
        std::stable_sort(kv.begin(), kv.end(), [](const auto& a, const auto& b) { return a.first < b.first; });
        for (const auto& [key, val] : kv) {
            cacheKey += key;
            cacheKey += '=';
            appendCanonicalJson(val, cacheKey);
            cacheKey += ';';
        }
    }

    std::string body;
    bool cacheable = false;
    if (const std::string* hit = responseCache().get(cacheKey)) {
        body = *hit;
    } else {
        yyjson_mut_doc* outDoc = yyjson_mut_doc_new(nullptr);
        yyjson_mut_val* resp = yyjson_mut_obj(outDoc);
        yyjson_mut_doc_set_root(outDoc, resp);
        try {
            if (op == "eval") {
                handleEval(root, outDoc, resp);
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
            cacheable = true;
        } catch (const std::exception& ex) {
            yyjson_mut_obj_add_bool(outDoc, resp, "ok", false);
            yyjson_mut_obj_add_strcpy(outDoc, resp, "error", ex.what());
        } catch (...) {
            yyjson_mut_obj_add_bool(outDoc, resp, "ok", false);
            yyjson_mut_obj_add_strcpy(outDoc, resp, "error", "Internal engine error");
        }
        size_t len = 0;
        char* text = yyjson_mut_write(outDoc, 0, &len);
        if (text && len >= 2) body.assign(text + 1, len - 2);
        std::free(text);
        yyjson_mut_doc_free(outDoc);
    }
    yyjson_doc_free(inDoc);

    bool wasCancelled;
    {
        std::lock_guard<std::mutex> lock(inbox.mu);
        inbox.running = LLONG_MIN;
        wasCancelled = cancelFlag().exchange(false);
    }
    if (wasCancelled) {
        // Partial results (e.g. an inspect whose later items were cut short) are never cached
        // or reported as success.
        writeResponse(id, errorBody("cancelled"), false, 0.0);
        return;
    }
    if (cacheable) responseCache().put(cacheKey, body, cacheKey.size() + body.size() + 64);

    double elapsedMs = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    writeResponse(id, body, isEval, elapsedMs);
}

} // namespace

int main() {
    std::ios::sync_with_stdio(false);
    std::cin.tie(nullptr);

    Inbox inbox;
    std::thread reader(readerLoop, std::ref(inbox));

    while (true) {
        std::string line;
        {
            std::unique_lock<std::mutex> lock(inbox.mu);
            inbox.cv.wait(lock, [&] { return !inbox.lines.empty() || inbox.eof; });
            if (inbox.lines.empty()) break; // eof and fully drained
            line = std::move(inbox.lines.front());
            inbox.lines.pop_front();
        }
        processLine(line, inbox);
    }

    reader.join();
    return 0;
}
