#include "calculus.hpp"
#include "numeric.hpp"
#include "poly.hpp"
#include "simplify.hpp"

#include <Eigen/Dense>
#include <algorithm>
#include <cmath>
#include <functional>
#include <limits>
#include <set>

namespace scalar {

namespace {

// Check if expr is linear in var: a*var + b (where a != 0 and a, b do not depend on var)
static bool matchLinear(const ExprPtr& e, const std::string& var, const EvalContext& ctx,
                        ExprPtr& aOut, ExprPtr& bOut) {
    if (!dependsOn(e, var)) return false;
    ExprPtr d1 = diffExpr(e, var, ctx);
    if (dependsOn(d1, var)) return false;
    if (d1->isZero()) return false;
    aOut = d1;
    bOut = simplify(substitute(e, var, Expr::makeInt(0)), ctx);
    return true;
}

// Gauss-Kronrod G7-K15 adaptive quadrature
static double gk15Panel(const std::function<double(double)>& f, double a, double b, double& errOut) {
    static const double xgk[8] = {
        0.991455371120812639206854697526329,
        0.949107912342758524526189684047851,
        0.864864423359769072789712788640926,
        0.741531185599394439863864773280788,
        0.586087235467691130294144838258730,
        0.405845151377397166906606412076961,
        0.207784955007898467600689403773245,
        0.0
    };
    static const double wgk[8] = {
        0.022935322010529224963732008058970,
        0.063092092629978553290700663189204,
        0.104790010322250183839876322541518,
        0.140653259715525918745189590510238,
        0.169004726639267902826583426598550,
        0.190350578064785409913256402421014,
        0.204432940075298892414161999234649,
        0.209482141084727828012999174891714
    };
    static const double wg[4] = {
        0.129484966168869693270611432679082,
        0.279705391489276667901467771423780,
        0.381830050505118944950369775488975,
        0.417959183673469387755102040816327
    };

    double mid = 0.5 * (a + b);
    double half = 0.5 * (b - a);
    double fc = f(mid);
    double resK = wgk[7] * fc;
    double resG = wg[3] * fc;

    for (int j = 0; j < 7; ++j) {
        double dx = half * xgk[j];
        double fsum = f(mid - dx) + f(mid + dx);
        resK += wgk[j] * fsum;
        if (j % 2 == 1) resG += wg[j / 2] * fsum;
    }
    resK *= half;
    resG *= half;
    errOut = std::abs(resK - resG);
    return resK;
}

static double adaptiveGK15(const std::function<double(double)>& f, double a, double b,
                           double tol, int depth) {
    checkCancel();
    double err = 0.0;
    double val = gk15Panel(f, a, b, err);
    if (!std::isfinite(val)) return val;
    if (err <= tol || depth <= 0) return val;
    double mid = 0.5 * (a + b);
    return adaptiveGK15(f, a, mid, tol * 0.5, depth - 1) +
           adaptiveGK15(f, mid, b, tol * 0.5, depth - 1);
}

static ExprPtr cleanDoubleExpr(double v) {
    if (!std::isfinite(v)) return Expr::makeReal(v);
    if (std::abs(v) < 1e-11) return Expr::makeInt(0);
    for (long q = 1; q <= 200; ++q) {
        double p = std::round(v * q);
        if (std::abs(p) <= 1e15 && std::abs(v - p / q) < 1e-9 * std::max(1.0, std::abs(v))) {
            return Expr::makeRat(static_cast<long>(p), q);
        }
    }
    return Expr::makeReal(v);
}

} // namespace

// --- Symbolic Differentiation ---

ExprPtr diffExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx) {
    if (!e || !dependsOn(e, var)) return Expr::makeInt(0);

    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
            return Expr::makeInt(0);
        case ExprKind::Symbol:
            return (e->name == var) ? Expr::makeInt(1) : Expr::makeInt(0);
        case ExprKind::Add: {
            std::vector<ExprPtr> terms;
            terms.reserve(e->args.size());
            for (const auto& t : e->args) terms.push_back(diffExpr(t, var, ctx));
            return simplify(Expr::makeAdd(std::move(terms)), ctx);
        }
        case ExprKind::Mul: {
            // Product rule: sum_i (f'_i * prod_{j != i} f_j)
            std::vector<ExprPtr> sumTerms;
            for (size_t i = 0; i < e->args.size(); ++i) {
                if (!dependsOn(e->args[i], var)) continue;
                ExprPtr df = diffExpr(e->args[i], var, ctx);
                std::vector<ExprPtr> prod;
                prod.reserve(e->args.size());
                for (size_t j = 0; j < e->args.size(); ++j) {
                    prod.push_back(j == i ? df : e->args[j]);
                }
                sumTerms.push_back(Expr::makeMul(std::move(prod)));
            }
            if (sumTerms.empty()) return Expr::makeInt(0);
            return simplify(Expr::makeAdd(std::move(sumTerms)), ctx);
        }
        case ExprKind::Pow: {
            ExprPtr f = e->args[0];
            ExprPtr g = e->args[1];
            bool depF = dependsOn(f, var);
            bool depG = dependsOn(g, var);
            if (depF && !depG) {
                // Power rule: g * f^(g - 1) * f'
                ExprPtr df = diffExpr(f, var, ctx);
                return simplify(mul(mul(g, powExpr(f, sub(g, Expr::makeInt(1)))), df), ctx);
            }
            if (!depF && depG) {
                // Exponential rule: f^g * ln(f) * g'
                ExprPtr dg = diffExpr(g, var, ctx);
                ExprPtr lnF = (f->kind == ExprKind::Symbol && f->name == "e")
                                  ? Expr::makeInt(1)
                                  : Expr::makeFunc("ln", {f});
                return simplify(mul(mul(e, lnF), dg), ctx);
            }
            // General f^g: f^g * (g' * ln(f) + g * f' / f)
            ExprPtr df = diffExpr(f, var, ctx);
            ExprPtr dg = diffExpr(g, var, ctx);
            ExprPtr term1 = mul(dg, Expr::makeFunc("ln", {f}));
            ExprPtr term2 = divExpr(mul(g, df), f);
            return simplify(mul(e, add(term1, term2)), ctx);
        }
        case ExprKind::Func: {
            if (e->args.empty()) return Expr::makeInt(0);
            const std::string& fn = e->name;
            if (fn == "log" && e->args.size() == 2) {
                ExprPtr u = e->args[0];
                ExprPtr b = e->args[1];
                if (!dependsOn(b, var)) {
                    ExprPtr du = diffExpr(u, var, ctx);
                    if (du->isZero()) return Expr::makeInt(0);
                    ExprPtr outer = divExpr(Expr::makeInt(1), mul(u, Expr::makeFunc("ln", {b})));
                    return simplify(mul(outer, du), ctx);
                }
                return diffExpr(divExpr(Expr::makeFunc("ln", {u}), Expr::makeFunc("ln", {b})), var, ctx);
            }
            ExprPtr u = e->args[0];
            ExprPtr du = diffExpr(u, var, ctx);
            if (du->isZero()) return Expr::makeInt(0);

            ExprPtr outer = nullptr;
            bool isTrigForward = false;
            bool isTrigInverse = false;
            if (fn == "sin") { outer = Expr::makeFunc("cos", {u}); isTrigForward = true; }
            else if (fn == "cos") { outer = neg(Expr::makeFunc("sin", {u})); isTrigForward = true; }
            else if (fn == "tan") { outer = powExpr(Expr::makeFunc("cos", {u}), Expr::makeInt(-2)); isTrigForward = true; }
            else if (fn == "sec") { outer = mul(Expr::makeFunc("sec", {u}), Expr::makeFunc("tan", {u})); isTrigForward = true; }
            else if (fn == "csc") { outer = neg(mul(Expr::makeFunc("csc", {u}), Expr::makeFunc("cot", {u}))); isTrigForward = true; }
            else if (fn == "cot") { outer = neg(powExpr(Expr::makeFunc("sin", {u}), Expr::makeInt(-2))); isTrigForward = true; }
            else if (fn == "asin") { outer = powExpr(sub(Expr::makeInt(1), powExpr(u, Expr::makeInt(2))), Expr::makeRat(-1, 2)); isTrigInverse = true; }
            else if (fn == "acos") { outer = neg(powExpr(sub(Expr::makeInt(1), powExpr(u, Expr::makeInt(2))), Expr::makeRat(-1, 2))); isTrigInverse = true; }
            else if (fn == "atan") { outer = powExpr(add(Expr::makeInt(1), powExpr(u, Expr::makeInt(2))), Expr::makeInt(-1)); isTrigInverse = true; }
            else if (fn == "sinh") outer = Expr::makeFunc("cosh", {u});
            else if (fn == "cosh") outer = Expr::makeFunc("sinh", {u});
            else if (fn == "tanh") outer = powExpr(Expr::makeFunc("cosh", {u}), Expr::makeInt(-2));
            else if (fn == "exp") outer = Expr::makeFunc("exp", {u});
            else if (fn == "ln") outer = powExpr(u, Expr::makeInt(-1));
            else if (fn == "log" || fn == "log10") outer = divExpr(Expr::makeInt(1), mul(u, Expr::makeFunc("ln", {Expr::makeInt(10)})));
            else if (fn == "log2") outer = divExpr(Expr::makeInt(1), mul(u, Expr::makeFunc("ln", {Expr::makeInt(2)})));
            else if (fn == "sqrt") outer = divExpr(Expr::makeInt(1), mul(Expr::makeInt(2), Expr::makeFunc("sqrt", {u})));
            else if (fn == "abs") outer = divExpr(u, Expr::makeFunc("abs", {u}));

            if (outer) {
                if (ctx.degMode && isTrigForward) {
                    outer = mul(outer, divExpr(Expr::makeSym("pi"), Expr::makeInt(180)));
                } else if (ctx.degMode && isTrigInverse) {
                    outer = mul(outer, divExpr(Expr::makeInt(180), Expr::makeSym("pi")));
                }
                return simplify(mul(outer, du), ctx);
            }
            return Expr::makeFunc("diff", {e, Expr::makeSym(var)});
        }
        default:
            return Expr::makeFunc("diff", {e, Expr::makeSym(var)});
    }
}

// --- Indefinite Integration ---

static ExprPtr tryIntegrate(const ExprPtr& e, const std::string& var, const EvalContext& ctx, int depth);

static ExprPtr tryIntegrateBasic(const ExprPtr& e, const std::string& var, const EvalContext& ctx, int depth) {
    if (!dependsOn(e, var)) return simplify(mul(e, Expr::makeSym(var)), ctx);

    // Variable itself
    if (e->kind == ExprKind::Symbol && e->name == var) {
        return simplify(mul(Expr::makeRat(1, 2), powExpr(e, Expr::makeInt(2))), ctx);
    }

    // Sum: integrate term by term
    if (e->kind == ExprKind::Add) {
        std::vector<ExprPtr> res;
        for (const auto& t : e->args) {
            ExprPtr it = tryIntegrate(t, var, ctx, depth);
            if (!it) return nullptr;
            res.push_back(it);
        }
        return simplify(Expr::makeAdd(std::move(res)), ctx);
    }

    // Product: pull out constant factors
    if (e->kind == ExprKind::Mul) {
        std::vector<ExprPtr> consts, dep;
        for (const auto& f : e->args) {
            if (dependsOn(f, var)) dep.push_back(f);
            else consts.push_back(f);
        }
        if (!consts.empty() && !dep.empty()) {
            ExprPtr cPart = (consts.size() == 1) ? consts[0] : Expr::makeMul(consts);
            ExprPtr dPart = (dep.size() == 1) ? dep[0] : Expr::makeMul(dep);
            ExprPtr id = tryIntegrate(dPart, var, ctx, depth);
            if (id) return simplify(mul(cPart, id), ctx);
        }
    }

    // Power: (a*x + b)^n or a^(c*x + d)
    if (e->kind == ExprKind::Pow) {
        ExprPtr base = e->args[0];
        ExprPtr exp = e->args[1];
        ExprPtr a, b;
        if (!dependsOn(exp, var) && matchLinear(base, var, ctx, a, b)) {
            if (exp->isNegOne()) {
                return simplify(divExpr(Expr::makeFunc("ln", {Expr::makeFunc("abs", {base})}), a), ctx);
            }
            ExprPtr np1 = simplify(add(exp, Expr::makeInt(1)), ctx);
            return simplify(divExpr(powExpr(base, np1), mul(a, np1)), ctx);
        }
        if (!dependsOn(base, var) && matchLinear(exp, var, ctx, a, b)) {
            ExprPtr lnB = (base->kind == ExprKind::Symbol && base->name == "e")
                              ? Expr::makeInt(1)
                              : Expr::makeFunc("ln", {base});
            return simplify(divExpr(e, mul(a, lnB)), ctx);
        }
    }

    // Standard single-arg functions of linear u = a*x + b
    if (e->kind == ExprKind::Func && e->args.size() == 1) {
        ExprPtr u = e->args[0];
        ExprPtr a, b;
        if (matchLinear(u, var, ctx, a, b)) {
            const std::string& fn = e->name;
            ExprPtr prim = nullptr;
            if (fn == "sin") prim = neg(Expr::makeFunc("cos", {u}));
            else if (fn == "cos") prim = Expr::makeFunc("sin", {u});
            else if (fn == "tan") prim = neg(Expr::makeFunc("ln", {Expr::makeFunc("abs", {Expr::makeFunc("cos", {u})})}));
            else if (fn == "exp") prim = Expr::makeFunc("exp", {u});
            else if (fn == "sinh") prim = Expr::makeFunc("cosh", {u});
            else if (fn == "cosh") prim = Expr::makeFunc("sinh", {u});
            else if (fn == "ln") prim = sub(mul(u, Expr::makeFunc("ln", {u})), u);
            else if (fn == "sqrt") prim = mul(Expr::makeRat(2, 3), powExpr(u, Expr::makeRat(3, 2)));
            if (prim) return simplify(divExpr(prim, a), ctx);
        }
    }

    // Rational functions via partial fractions!
    {
        PolyD num, den;
        if (exprToRatFuncD(e, var, ctx, num, den) && den.degree() >= 1) {
            auto pf = computePartialFractions(num, den);
            if (pf.ok) {
                std::vector<ExprPtr> parts;
                ExprPtr x = Expr::makeSym(var);
                // Integrate quotient polynomial
                for (int i = 0; i <= pf.quotient.degree(); ++i) {
                    if (std::abs(pf.quotient.c[i]) < 1e-11) continue;
                    parts.push_back(mul(cleanDoubleExpr(pf.quotient.c[i] / (i + 1)),
                                        powExpr(x, Expr::makeInt(i + 1))));
                }
                bool allHandled = true;
                for (const auto& t : pf.terms) {
                    if (!t.isQuadratic) {
                        ExprPtr lin = (std::abs(t.r) < 1e-10) ? x : sub(x, cleanDoubleExpr(t.r));
                        if (t.power == 1) {
                            parts.push_back(mul(cleanDoubleExpr(t.A), Expr::makeFunc("ln", {Expr::makeFunc("abs", {lin})})));
                        } else {
                            int p = t.power - 1;
                            parts.push_back(mul(cleanDoubleExpr(-t.A / p), powExpr(lin, Expr::makeInt(-p))));
                        }
                    } else if (t.power == 1) {
                        // (A*x + B) / ((x - a)^2 + b^2)
                        // = (A/2) * ln((x-a)^2 + b^2) + ((B + A*a)/b) * atan((x - a)/b)
                        ExprPtr xmA = (std::abs(t.r) < 1e-10) ? x : sub(x, cleanDoubleExpr(t.r));
                        ExprPtr quad = add(powExpr(xmA, Expr::makeInt(2)), cleanDoubleExpr(t.b * t.b));
                        if (std::abs(t.A) > 1e-10) {
                            parts.push_back(mul(cleanDoubleExpr(0.5 * t.A), Expr::makeFunc("ln", {quad})));
                        }
                        double cAtan = (t.B + t.A * t.r) / t.b;
                        if (std::abs(cAtan) > 1e-10) {
                            parts.push_back(mul(cleanDoubleExpr(cAtan),
                                                Expr::makeFunc("atan", {divExpr(xmA, cleanDoubleExpr(t.b))})));
                        }
                    } else if (t.power == 2) {
                        // (A*u + C) / (u^2 + b^2)^2 where u = x - a, C = B + A*a
                        ExprPtr u = (std::abs(t.r) < 1e-10) ? x : sub(x, cleanDoubleExpr(t.r));
                        double b2 = t.b * t.b;
                        ExprPtr quad = add(powExpr(u, Expr::makeInt(2)), cleanDoubleExpr(b2));
                        if (std::abs(t.A) > 1e-10) {
                            parts.push_back(divExpr(cleanDoubleExpr(-0.5 * t.A), quad));
                        }
                        double C = t.B + t.A * t.r;
                        if (std::abs(C) > 1e-10) {
                            parts.push_back(divExpr(mul(cleanDoubleExpr(C / (2.0 * b2)), u), quad));
                            parts.push_back(mul(cleanDoubleExpr(C / (2.0 * b2 * t.b)),
                                                Expr::makeFunc("atan", {divExpr(u, cleanDoubleExpr(t.b))})));
                        }
                    } else {
                        allHandled = false;
                        break;
                    }
                }
                if (allHandled && !parts.empty()) return simplify(Expr::makeAdd(std::move(parts)), ctx);
            }
        }
    }

    // Integration by parts for x^n * f(a*x+b) where f in {exp, sin, cos, ln}
    if (depth > 0 && e->kind == ExprKind::Mul && e->args.size() == 2) {
        auto tryIBP = [&](const ExprPtr& uCand, const ExprPtr& dvCand) -> ExprPtr {
            // Check uCand = x^n (n >= 1 small int) or ln(x)
            bool goodU = false;
            if (uCand->kind == ExprKind::Symbol && uCand->name == var) goodU = true;
            if (uCand->kind == ExprKind::Pow && uCand->args[0]->kind == ExprKind::Symbol &&
                uCand->args[0]->name == var && uCand->args[1]->isInteger() &&
                uCand->args[1]->toDouble() >= 1 && uCand->args[1]->toDouble() <= 4) goodU = true;
            if (uCand->kind == ExprKind::Func && uCand->name == "ln") goodU = true;
            if (!goodU) return nullptr;

            ExprPtr v = tryIntegrate(dvCand, var, ctx, depth - 1);
            if (!v) return nullptr;
            ExprPtr du = diffExpr(uCand, var, ctx);
            ExprPtr vdu = simplify(mul(v, du), ctx);
            ExprPtr intVdu = tryIntegrate(vdu, var, ctx, depth - 1);
            if (!intVdu) return nullptr;
            return simplify(sub(mul(uCand, v), intVdu), ctx);
        };
        if (auto r = tryIBP(e->args[0], e->args[1])) return r;
        if (auto r = tryIBP(e->args[1], e->args[0])) return r;
    }

    // Try expanding algebraic products first
    if (depth > 0) {
        ExprPtr expE = expandExpr(e, ctx);
        if (!exprEqual(expE, e)) {
            if (auto r = tryIntegrate(expE, var, ctx, depth - 1)) return r;
        }
    }

    return nullptr;
}

static ExprPtr tryIntegrate(const ExprPtr& e, const std::string& var, const EvalContext& ctx, int depth) {
    return tryIntegrateBasic(e, var, ctx, depth);
}

ExprPtr indefiniteIntegral(const ExprPtr& e, const std::string& var, const EvalContext& ctx) {
    if (auto res = tryIntegrate(e, var, ctx, 3)) return res;
    return Expr::makeFunc("int", {e, Expr::makeSym(var)});
}

ExprPtr definiteIntegral(const ExprPtr& e, const std::string& var,
                         const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx) {
    // Reject rational integrands with a real pole strictly inside (min(a,b), max(a,b))
    std::complex<double> zaBound, zbBound;
    bool hasFiniteRealBounds = evalComplex(a, ctx, zaBound) && evalComplex(b, ctx, zbBound) &&
                               std::isfinite(zaBound.real()) && std::isfinite(zbBound.real()) &&
                               std::abs(zaBound.imag()) < 1e-12 && std::abs(zbBound.imag()) < 1e-12;
    if (hasFiniteRealBounds) {
        double lo = std::min(zaBound.real(), zbBound.real());
        double hi = std::max(zaBound.real(), zbBound.real());
        PolyD rNum, rDen;
        if (exprToRatFuncD(e, var, ctx, rNum, rDen) && rDen.degree() >= 1) {
            auto poles = polyRootsD(rDen);
            for (const auto& p : poles) {
                if (std::abs(p.imag()) < 1e-9 && p.real() > lo + 1e-9 && p.real() < hi - 1e-9) {
                    throw std::runtime_error("Integral diverges (singularity inside integration interval)");
                }
            }
        }
    }

    // Try symbolic antiderivative first
    if (auto anti = tryIntegrate(e, var, ctx, 3)) {
        ExprPtr fb = simplify(substitute(anti, var, b), ctx);
        ExprPtr fa = simplify(substitute(anti, var, a), ctx);
        std::complex<double> zb, za;
        bool numOk = evalComplex(fb, ctx, zb) && evalComplex(fa, ctx, za);
        if (!numOk || (std::isfinite(zb.real()) && std::isfinite(za.real()) &&
                       std::abs(zb.imag()) < 1e-10 && std::abs(za.imag()) < 1e-10)) {
            return simplify(sub(fb, fa), ctx);
        }
    }
    // Numeric fallback: adaptive Gauss-Kronrod G7-K15
    if (hasFiniteRealBounds) {
        double lo = zaBound.real(), hi = zbBound.real();
        const NumericProgram prog = NumericProgram::compile(e, &var, ctx);
        auto fn = [&](double x) -> double {
            std::complex<double> v;
            if (!prog.eval({x, 0.0}, v)) return std::numeric_limits<double>::quiet_NaN();
            if (!std::isfinite(v.real()) || !std::isfinite(v.imag())) return std::numeric_limits<double>::quiet_NaN();
            if (std::abs(v.imag()) > 1e-9 * std::max(1.0, std::abs(v.real()))) {
                return std::numeric_limits<double>::quiet_NaN();
            }
            return v.real();
        };
        double val = adaptiveGK15(fn, lo, hi, 1e-11, 14);
        if (std::isfinite(val)) {
            if (std::abs(val) < 1e-13) val = 0.0;
            return Expr::makeReal(val);
        }
    }
    return Expr::makeFunc("int", {e, Expr::makeSym(var), a, b});
}

// --- Brent's Root Finder ---

bool brentRoot(const std::function<double(double)>& f, double a, double b,
               double tol, double& rootOut) {
    double fa = f(a), fb = f(b);
    if (!std::isfinite(fa) || !std::isfinite(fb)) return false;
    if (std::abs(fa) < tol) { rootOut = a; return true; }
    if (std::abs(fb) < tol) { rootOut = b; return true; }
    if (fa * fb > 0.0) return false;

    double c = a, fc = fa, d = b - a, e = d;
    for (int iter = 0; iter < 100; ++iter) {
        if ((fb > 0 && fc > 0) || (fb < 0 && fc < 0)) {
            c = a; fc = fa; d = e = b - a;
        }
        if (std::abs(fc) < std::abs(fb)) {
            a = b; b = c; c = a;
            fa = fb; fb = fc; fc = fa;
        }
        double tol1 = 2.0 * 2.22e-16 * std::abs(b) + 0.5 * tol;
        double xm = 0.5 * (c - b);
        if (std::abs(xm) <= tol1 || std::abs(fb) < 1e-14) {
            rootOut = b;
            return true;
        }
        if (std::abs(e) >= tol1 && std::abs(fa) > std::abs(fb)) {
            double s = fb / fa, p, q;
            if (a == c) {
                p = 2.0 * xm * s;
                q = 1.0 - s;
            } else {
                q = fa / fc;
                double r = fb / fc;
                p = s * (2.0 * xm * q * (q - r) - (b - a) * (r - 1.0));
                q = (q - 1.0) * (r - 1.0) * (s - 1.0);
            }
            if (p > 0) q = -q;
            p = std::abs(p);
            if (2.0 * p < std::min(3.0 * xm * q - std::abs(tol1 * q), std::abs(e * q))) {
                e = d;
                d = p / q;
            } else {
                d = xm; e = d;
            }
        } else {
            d = xm; e = d;
        }
        a = b; fa = fb;
        b += (std::abs(d) > tol1) ? d : (xm > 0 ? tol1 : -tol1);
        fb = f(b);
    }
    rootOut = b;
    return std::abs(fb) < 1e-6;
}

// --- Equation Solving ---

static ExprPtr solveEquationImpl(const ExprPtr& eqOrExpr, const std::string& var,
                                 const EvalContext& ctx, int depth);

static bool trySolveSymbolicInverted(const ExprPtr& expr, const std::string& var,
                                     const EvalContext& ctx, int depth, ExprPtr& out) {
    if (depth >= 8) return false;

    // 1. Decompose expr = depTerm + constSum = 0 -> depTerm = -constSum
    ExprPtr depTerm = nullptr;
    std::vector<ExprPtr> constTerms;
    if (expr->kind == ExprKind::Add) {
        std::vector<ExprPtr> depTerms;
        for (const auto& t : expr->args) {
            if (dependsOn(t, var)) depTerms.push_back(t);
            else constTerms.push_back(t);
        }
        if (depTerms.size() != 1) return false;
        depTerm = depTerms[0];
    } else {
        if (!dependsOn(expr, var)) return false;
        depTerm = expr;
    }

    ExprPtr rhs = Expr::makeInt(0);
    if (!constTerms.empty()) {
        ExprPtr cSum = (constTerms.size() == 1) ? constTerms[0] : Expr::makeAdd(std::move(constTerms));
        rhs = simplify(neg(cSum), ctx);
    }

    // 2. Factor constant multipliers out of depTerm: A * T = rhs -> T = rhs / A
    ExprPtr T = depTerm;
    ExprPtr target = rhs;
    if (depTerm->kind == ExprKind::Mul) {
        std::vector<ExprPtr> depFactors, constFactors;
        for (const auto& f : depTerm->args) {
            if (dependsOn(f, var)) depFactors.push_back(f);
            else constFactors.push_back(f);
        }
        if (depFactors.size() != 1) return false;
        T = depFactors[0];
        if (!constFactors.empty()) {
            ExprPtr A = (constFactors.size() == 1) ? constFactors[0] : Expr::makeMul(std::move(constFactors));
            A = simplify(A, ctx);
            if (A->isZero()) return false;
            target = simplify(divExpr(rhs, A), ctx);
        }
    }

    // 3. Invert T = target for logarithmic, exponential, and reciprocal equations
    if (T->kind == ExprKind::Func && !T->args.empty()) {
        const std::string& fn = T->name;
        const ExprPtr& u = T->args[0];

        if (fn == "ln" && T->args.size() == 1 && dependsOn(u, var)) {
            ExprPtr newRhs = simplify(powExpr(Expr::makeSym("e"), target), ctx);
            out = solveEquationImpl(sub(u, newRhs), var, ctx, depth + 1);
            return true;
        }
        if ((fn == "log" || fn == "log10") && T->args.size() == 1 && dependsOn(u, var)) {
            ExprPtr newRhs = simplify(powExpr(Expr::makeInt(10), target), ctx);
            out = solveEquationImpl(sub(u, newRhs), var, ctx, depth + 1);
            return true;
        }
        if (fn == "log2" && T->args.size() == 1 && dependsOn(u, var)) {
            ExprPtr newRhs = simplify(powExpr(Expr::makeInt(2), target), ctx);
            out = solveEquationImpl(sub(u, newRhs), var, ctx, depth + 1);
            return true;
        }
        if (fn == "log" && T->args.size() == 2 && dependsOn(u, var) && !dependsOn(T->args[1], var)) {
            ExprPtr newRhs = simplify(powExpr(T->args[1], target), ctx);
            out = solveEquationImpl(sub(u, newRhs), var, ctx, depth + 1);
            return true;
        }
        if (fn == "exp" && T->args.size() == 1 && dependsOn(u, var)) {
            if (target->isZero() || (target->isNumber() && target->toDouble() <= 0.0)) return false;
            ExprPtr newRhs = simplify(Expr::makeFunc("ln", {target}), ctx);
            out = solveEquationImpl(sub(u, newRhs), var, ctx, depth + 1);
            return true;
        }
    }

    if (T->kind == ExprKind::Pow) {
        const ExprPtr& base = T->args[0];
        const ExprPtr& exponent = T->args[1];
        if (!dependsOn(base, var) && dependsOn(exponent, var)) {
            if (target->isZero() || (target->isNumber() && target->toDouble() <= 0.0)) return false;
            ExprPtr newRhs;
            if (base->kind == ExprKind::Symbol && base->name == "e") {
                newRhs = simplify(Expr::makeFunc("ln", {target}), ctx);
            } else {
                ExprPtr exactLog = simplify(Expr::makeFunc("log", {target, base}), ctx);
                if (exactLog->kind != ExprKind::Func || exactLog->name != "log") {
                    newRhs = exactLog;
                } else {
                    newRhs = simplify(divExpr(Expr::makeFunc("ln", {target}), Expr::makeFunc("ln", {base})), ctx);
                }
            }
            out = solveEquationImpl(sub(exponent, newRhs), var, ctx, depth + 1);
            return true;
        }
        if (dependsOn(base, var) && exponent->isNegOne() && !target->isZero()) {
            ExprPtr newRhs = simplify(divExpr(Expr::makeInt(1), target), ctx);
            out = solveEquationImpl(sub(base, newRhs), var, ctx, depth + 1);
            return true;
        }
    }

    return false;
}

static ExprPtr solveEquationImpl(const ExprPtr& eqOrExpr, const std::string& var,
                                 const EvalContext& ctx, int depth) {
    ExprPtr expr = eqOrExpr;
    if (expr->kind == ExprKind::Equation) {
        expr = simplify(sub(expr->args[0], expr->args[1]), ctx);
    } else {
        expr = simplify(expr, ctx);
    }

    // 1. Exact polynomial in var (degree 1, 2, or higher via companion matrix)
    PolyQ pq;
    if (exprToPolyQ(expr, var, pq) && pq.degree() >= 1) {
        if (pq.degree() == 1) {
            mpq_class r = -pq.c[0] / pq.c[1];
            return Expr::makeList({Expr::makeRat(r)});
        }
        if (pq.degree() == 2) {
            ExprPtr a = Expr::makeRat(pq.c[2]);
            ExprPtr b = Expr::makeRat(pq.c[1]);
            ExprPtr c = Expr::makeRat(pq.c[0]);
            ExprPtr disc = simplify(sub(powExpr(b, Expr::makeInt(2)),
                                        mul(Expr::makeInt(4), mul(a, c))), ctx);
            ExprPtr sqrtD = simplify(Expr::makeFunc("sqrt", {disc}), ctx);
            ExprPtr r1 = simplify(divExpr(add(neg(b), sqrtD), mul(Expr::makeInt(2), a)), ctx);
            ExprPtr r2 = simplify(divExpr(sub(neg(b), sqrtD), mul(Expr::makeInt(2), a)), ctx);
            if (exprEqual(r1, r2)) return Expr::makeList({r1});
            return Expr::makeList({r1, r2});
        }
        // Degree >= 3: Eigen companion matrix roots
        auto roots = polyRootsQ(pq);
        std::vector<ExprPtr> sol;
        for (const auto& r : roots) {
            if (std::abs(r.imag()) < 1e-9) {
                sol.push_back(cleanDoubleExpr(r.real()));
            } else {
                sol.push_back(simplify(add(cleanDoubleExpr(r.real()),
                                           mul(cleanDoubleExpr(r.imag()), Expr::makeSym("i"))), ctx));
            }
        }
        return Expr::makeList(std::move(sol));
    }

    // 2. Symbolic linear in var (even with other symbols! e.g. a*x + b = 0 -> -b/a)
    {
        ExprPtr a, b;
        if (matchLinear(expr, var, ctx, a, b)) {
            return Expr::makeList({simplify(divExpr(neg(b), a), ctx)});
        }
    }

    // 3. Rational function N(x)/D(x) = 0 -> solve N(x) = 0
    {
        PolyD num, den;
        if (exprToRatFuncD(expr, var, ctx, num, den) && num.degree() >= 1) {
            auto roots = polyRootsD(num);
            std::vector<ExprPtr> sol;
            for (const auto& r : roots) {
                if (std::abs(den.eval(r)) < 1e-8) continue; // skip removable poles
                if (std::abs(r.imag()) < 1e-9) sol.push_back(cleanDoubleExpr(r.real()));
                else sol.push_back(simplify(add(cleanDoubleExpr(r.real()),
                                                mul(cleanDoubleExpr(r.imag()), Expr::makeSym("i"))), ctx));
            }
            if (!sol.empty()) return Expr::makeList(std::move(sol));
        }
    }

    // 3.5 Symbolic inversion for logarithmic & exponential equations
    {
        ExprPtr symSol;
        if (trySolveSymbolicInverted(expr, var, ctx, depth, symSol)) {
            return symSol;
        }
    }

    // 4. Transcendental numeric root-finding via multi-interval scan + Brent's method
    const NumericProgram prog = NumericProgram::compile(expr, &var, ctx);
    auto fn = [&](double x) -> double { return prog.evalReal(x, 1e-6); };

    std::vector<double> foundRoots;
    auto addRoot = [&](double r) {
        if (!std::isfinite(r)) return;
        for (double ex : foundRoots) {
            if (std::abs(ex - r) < 1e-6) return;
        }
        foundRoots.push_back(r);
    };

    // Scan [-50, 50] with fine grid around [-10, 10]
    std::vector<double> grid;
    for (int i = -200; i <= 200; ++i) grid.push_back(i * 0.05); // [-10, 10] step 0.05
    for (int i = 11; i <= 50; ++i) { grid.push_back(-i); grid.push_back(i); }
    std::sort(grid.begin(), grid.end());

    double prevX = grid[0], prevY = fn(prevX);
    for (size_t i = 1; i < grid.size(); ++i) {
        double x = grid[i], y = fn(x);
        if (std::isfinite(prevY) && std::isfinite(y)) {
            if (std::abs(y) < 1e-12) addRoot(x);
            else if (prevY * y < 0.0) {
                double r;
                if (brentRoot(fn, prevX, x, 1e-12, r)) addRoot(r);
            }
        }
        prevX = x; prevY = y;
    }

    if (!foundRoots.empty()) {
        std::sort(foundRoots.begin(), foundRoots.end());
        std::vector<ExprPtr> sol;
        for (double r : foundRoots) {
            if (std::abs(r) < 1e-12) r = 0.0;
            sol.push_back(Expr::makeReal(r));
        }
        return Expr::makeList(std::move(sol));
    }

    throw std::runtime_error("No solutions found for equation");
}

ExprPtr solveEquation(const ExprPtr& eqOrExpr, const std::string& var, const EvalContext& ctx) {
    return solveEquationImpl(eqOrExpr, var, ctx, 0);
}

ExprPtr solveSystem(const std::vector<ExprPtr>& eqs, const std::vector<std::string>& varsIn,
                    const EvalContext& ctx) {
    std::vector<std::string> vars = varsIn;
    if (vars.empty()) {
        std::set<std::string> fv;
        for (const auto& eq : eqs) collectFreeVars(eq, fv);
        vars.assign(fv.begin(), fv.end());
    }
    size_t n = vars.size();
    if (n == 0 || eqs.size() != n) {
        throw std::runtime_error("System solve requires equal number of equations and variables");
    }

    Eigen::MatrixXcd A(n, n);
    Eigen::VectorXcd b(n);
    for (size_t i = 0; i < n; ++i) {
        checkCancel();
        ExprPtr e = eqs[i];
        if (e->kind == ExprKind::Equation) e = simplify(sub(e->args[0], e->args[1]), ctx);
        else e = simplify(e, ctx);

        // Constant term (all vars = 0)
        ExprPtr cTerm = e;
        for (const auto& v : vars) cTerm = substitute(cTerm, v, Expr::makeInt(0));
        std::complex<double> cz;
        if (!evalComplex(cTerm, ctx, cz)) throw std::runtime_error("Non-numeric constant in linear system");
        b(i) = -cz;

        for (size_t j = 0; j < n; ++j) {
            ExprPtr df = diffExpr(e, vars[j], ctx);
            std::complex<double> dz;
            if (!evalComplex(df, ctx, dz)) throw std::runtime_error("Nonlinear or symbolic system not supported");
            A(i, j) = dz;
        }
    }

    Eigen::FullPivLU<Eigen::MatrixXcd> lu(A);
    if (!lu.isInvertible()) throw std::runtime_error("Linear system is singular");
    Eigen::VectorXcd x = lu.solve(b);

    std::vector<ExprPtr> out;
    for (size_t j = 0; j < n; ++j) {
        std::complex<double> val = x(j);
        ExprPtr valExpr;
        if (std::abs(val.imag()) < 1e-11 * std::max(1.0, std::abs(val.real()))) {
            valExpr = cleanDoubleExpr(val.real());
        } else {
            ExprPtr reE = (std::abs(val.real()) < 1e-11 * std::abs(val.imag()))
                              ? Expr::makeInt(0)
                              : cleanDoubleExpr(val.real());
            ExprPtr imE = mul(cleanDoubleExpr(val.imag()), Expr::makeSym("i"));
            valExpr = simplify(add(reE, imE), ctx);
        }
        out.push_back(Expr::makeEq(Expr::makeSym(vars[j]), valExpr));
    }
    return Expr::makeList(std::move(out));
}

// --- Limits ---

ExprPtr computeLimit(const ExprPtr& e, const std::string& var, const ExprPtr& point,
                     const EvalContext& ctx) {
    // Limit at +inf or -inf
    bool isInf = (point->kind == ExprKind::Symbol && point->name == "inf");
    bool isNegInf = (point->kind == ExprKind::Mul && point->args.size() == 2 &&
                     point->args[0]->isNegOne() && point->args[1]->kind == ExprKind::Symbol &&
                     point->args[1]->name == "inf");

    if (isInf || isNegInf) {
        PolyQ num, den;
        if (exprToRatFuncQ(e, var, num, den)) {
            if (num.degree() < den.degree()) return Expr::makeInt(0);
            if (num.degree() == den.degree()) return Expr::makeRat(num.leading() / den.leading());
            bool pos = (num.leading() / den.leading()) > 0;
            if (isNegInf && ((num.degree() - den.degree()) % 2 != 0)) pos = !pos;
            return pos ? Expr::makeSym("inf") : neg(Expr::makeSym("inf"));
        }
        // Numeric asymptotic probe
        double sign = isNegInf ? -1.0 : 1.0;
        std::complex<double> v1, v2;
        if (evalComplexWithVar(e, var, {sign * 1e6, 0.0}, ctx, v1) &&
            evalComplexWithVar(e, var, {sign * 1e8, 0.0}, ctx, v2) &&
            std::isfinite(v2.real())) {
            if (std::abs(v2.real() - v1.real()) < 1e-4 * std::max(1.0, std::abs(v2.real()))) {
                return cleanDoubleExpr(v2.real());
            }
            if (std::abs(v2.real()) > 1e10) {
                return v2.real() > 0 ? Expr::makeSym("inf") : neg(Expr::makeSym("inf"));
            }
        }
        return Expr::makeFunc("limit", {e, Expr::makeSym(var), point});
    }

    // Finite point: try rational simplification first
    {
        PolyQ num, den;
        if (exprToRatFuncQ(e, var, num, den)) {
            ExprPtr red = divExpr(polyQToExpr(num, var), polyQToExpr(den, var));
            try {
                return simplify(substitute(red, var, point), ctx);
            } catch (...) {}
        }
    }

    // Try direct substitution
    try {
        ExprPtr direct = simplify(substitute(e, var, point), ctx);
        std::complex<double> z;
        if (!evalComplex(direct, ctx, z) || std::isfinite(z.real())) {
            return direct;
        }
    } catch (...) {
        // Division by zero -> try L'Hopital!
    }

    // L'Hopital's rule for N/D when 0/0
    ExprPtr num = e, den = Expr::makeInt(1);
    if (e->kind == ExprKind::Mul) {
        std::vector<ExprPtr> nF, dF;
        for (const auto& f : e->args) {
            if (f->kind == ExprKind::Pow && f->args[1]->isNumber() && f->args[1]->toDouble() < 0) {
                dF.push_back(simplify(powExpr(f->args[0], neg(f->args[1])), ctx));
            } else {
                nF.push_back(f);
            }
        }
        if (!dF.empty()) {
            num = nF.empty() ? Expr::makeInt(1) : simplify(Expr::makeMul(nF), ctx);
            den = simplify(Expr::makeMul(dF), ctx);
        }
    }
    if (!den->isOne()) {
        // Verify 0/0 indeterminate form before applying L'Hopital's rule
        bool canLHopital = false;
        try {
            ExprPtr nv0 = simplify(substitute(num, var, point), ctx);
            ExprPtr dv0 = simplify(substitute(den, var, point), ctx);
            std::complex<double> zn, zd;
            bool nZero = nv0->isZero() || (evalComplex(nv0, ctx, zn) && std::abs(zn) < 1e-12);
            bool dZero = dv0->isZero() || (evalComplex(dv0, ctx, zd) && std::abs(zd) < 1e-12);
            if (nZero && dZero) {
                canLHopital = true;
            }
        } catch (...) {
            // Indeterminate inf/inf or nested 0/0 inside num/den — allow fallback check below
        }
        if (canLHopital) {
            for (int iter = 0; iter < 6; ++iter) {
                checkCancel();
                num = diffExpr(num, var, ctx);
                den = diffExpr(den, var, ctx);
                try {
                    ExprPtr nv = simplify(substitute(num, var, point), ctx);
                    ExprPtr dv = simplify(substitute(den, var, point), ctx);
                    std::complex<double> zn, zd;
                    bool nZero = nv->isZero() || (evalComplex(nv, ctx, zn) && std::abs(zn) < 1e-12);
                    bool dZero = dv->isZero() || (evalComplex(dv, ctx, zd) && std::abs(zd) < 1e-12);
                    if (!dZero) return simplify(divExpr(nv, dv), ctx);
                    if (!nZero) break; // finite non-zero / 0 -> diverges, let two-sided check decide
                } catch (...) {}
            }
        }
    }

    // Numeric two-sided limit fallback
    std::complex<double> zp;
    if (evalComplex(point, ctx, zp) && std::abs(zp.imag()) < 1e-12) {
        double p = zp.real();
        std::complex<double> vp, vm;
        if (evalComplexWithVar(e, var, {p + 1e-7, 0.0}, ctx, vp) &&
            evalComplexWithVar(e, var, {p - 1e-7, 0.0}, ctx, vm) &&
            std::isfinite(vp.real()) && std::isfinite(vm.real()) &&
            std::abs(vp.real() - vm.real()) < 1e-4) {
            return cleanDoubleExpr(0.5 * (vp.real() + vm.real()));
        }
    }

    return Expr::makeFunc("limit", {e, Expr::makeSym(var), point});
}

// --- Taylor Series ---

ExprPtr computeTaylor(const ExprPtr& e, const std::string& var, const ExprPtr& center,
                      int order, const EvalContext& ctx) {
    std::vector<ExprPtr> terms;
    ExprPtr deriv = e;
    mpz_class fact(1);
    ExprPtr xMinusA = center->isZero() ? Expr::makeSym(var) : sub(Expr::makeSym(var), center);

    for (int k = 0; k <= order; ++k) {
        if (k > 0) {
            deriv = diffExpr(deriv, var, ctx);
            fact *= k;
        }
        ExprPtr val = simplify(substitute(deriv, var, center), ctx);
        if (!val->isZero()) {
            ExprPtr coeff = simplify(divExpr(val, Expr::makeMPZ(fact)), ctx);
            if (k == 0) terms.push_back(coeff);
            else if (k == 1) terms.push_back(simplify(mul(coeff, xMinusA), ctx));
            else terms.push_back(simplify(mul(coeff, powExpr(xMinusA, Expr::makeInt(k))), ctx));
        }
    }
    if (terms.empty()) return Expr::makeInt(0);
    return simplify(Expr::makeAdd(std::move(terms)), ctx);
}

// --- Sum / Product ---

ExprPtr computeSumProd(const ExprPtr& body, const std::string& var,
                       const ExprPtr& startE, const ExprPtr& endE, bool isProd,
                       const EvalContext& ctx) {
    if (startE->isInteger() && endE->isInteger() &&
        startE->rat.get_num().fits_slong_p() && endE->rat.get_num().fits_slong_p()) {
        long lo = startE->rat.get_num().get_si();
        long hi = endE->rat.get_num().get_si();
        if (hi < lo) return Expr::makeInt(isProd ? 1 : 0);
        unsigned long span = static_cast<unsigned long>(hi) - static_cast<unsigned long>(lo);
        if (span <= 10000UL) {
            // Collect every simplified term, then combine once. Re-simplifying a growing
            // accumulator after each term made this quadratic in the number of terms.
            std::vector<ExprPtr> terms;
            terms.reserve(static_cast<size_t>(span + 2));
            terms.push_back(Expr::makeInt(isProd ? 1 : 0));
            for (unsigned long step = 0; step <= span; ++step) {
                if ((step & 63UL) == 0) checkCancel();
                long k = static_cast<long>(static_cast<unsigned long>(lo) + step);
                terms.push_back(simplify(substitute(body, var, Expr::makeInt(k)), ctx));
            }
            return isProd ? simplify(Expr::makeMul(std::move(terms)), ctx)
                          : simplify(Expr::makeAdd(std::move(terms)), ctx);
        }
    }
    return Expr::makeFunc(isProd ? "prod" : "sum", {body, Expr::makeSym(var), startE, endE});
}

// --- Laplace & Inverse Laplace ---

ExprPtr laplaceTransform(const ExprPtr& e, const std::string& tVar, const std::string& sVar,
                         const EvalContext& ctx) {
    ExprPtr s = Expr::makeSym(sVar);

    // Constant c -> c / s
    if (!dependsOn(e, tVar)) {
        return simplify(divExpr(e, s), ctx);
    }

    // Linearity: sum
    if (e->kind == ExprKind::Add) {
        std::vector<ExprPtr> terms;
        for (const auto& t : e->args) terms.push_back(laplaceTransform(t, tVar, sVar, ctx));
        return simplify(Expr::makeAdd(std::move(terms)), ctx);
    }

    // Product: pull out constants, handle exp(a*t)*f(t) shift, t^n*f(t)
    if (e->kind == ExprKind::Mul) {
        std::vector<ExprPtr> consts, dep;
        for (const auto& f : e->args) {
            if (dependsOn(f, tVar)) dep.push_back(f);
            else consts.push_back(f);
        }
        if (!consts.empty() && !dep.empty()) {
            ExprPtr cPart = (consts.size() == 1) ? consts[0] : Expr::makeMul(consts);
            ExprPtr dPart = (dep.size() == 1) ? dep[0] : Expr::makeMul(dep);
            return simplify(mul(cPart, laplaceTransform(dPart, tVar, sVar, ctx)), ctx);
        }
        // Check for exp(a*t) frequency shift: L{exp(a*t) * f(t)} = F(s - a)
        for (size_t i = 0; i < dep.size(); ++i) {
            ExprPtr f = dep[i];
            ExprPtr a, b;
            bool isExp = false;
            if (f->kind == ExprKind::Func && f->name == "exp" && f->args.size() == 1 &&
                matchLinear(f->args[0], tVar, ctx, a, b) && b->isZero()) {
                isExp = true;
            } else if (f->kind == ExprKind::Pow && f->args[0]->kind == ExprKind::Symbol &&
                       f->args[0]->name == "e" && matchLinear(f->args[1], tVar, ctx, a, b) && b->isZero()) {
                isExp = true;
            }
            if (isExp && dep.size() >= 2) {
                std::vector<ExprPtr> rest;
                for (size_t j = 0; j < dep.size(); ++j) if (j != i) rest.push_back(dep[j]);
                ExprPtr restE = (rest.size() == 1) ? rest[0] : Expr::makeMul(rest);
                ExprPtr F = laplaceTransform(restE, tVar, sVar, ctx);
                return simplify(substitute(F, sVar, sub(s, a)), ctx);
            }
        }
    }

    // t -> 1/s^2
    if (e->kind == ExprKind::Symbol && e->name == tVar) {
        return simplify(powExpr(s, Expr::makeInt(-2)), ctx);
    }

    // t^n -> n! / s^(n+1), or e^(a*t) -> 1/(s-a)
    if (e->kind == ExprKind::Pow) {
        if (e->args[0]->kind == ExprKind::Symbol && e->args[0]->name == tVar &&
            e->args[1]->isInteger() && e->args[1]->toDouble() >= 0 && e->args[1]->toDouble() <= 12) {
            long n = e->args[1]->rat.get_num().get_si();
            mpz_class fac;
            mpz_fac_ui(fac.get_mpz_t(), static_cast<unsigned long>(n));
            return simplify(divExpr(Expr::makeMPZ(fac), powExpr(s, Expr::makeInt(n + 1))), ctx);
        }
        if (e->args[0]->kind == ExprKind::Symbol && e->args[0]->name == "e") {
            ExprPtr a, b;
            if (matchLinear(e->args[1], tVar, ctx, a, b) && b->isZero()) {
                return simplify(divExpr(Expr::makeInt(1), sub(s, a)), ctx);
            }
        }
    }

    // exp(a*t), sin(w*t), cos(w*t), sinh(a*t), cosh(a*t)
    if (e->kind == ExprKind::Func && e->args.size() == 1) {
        ExprPtr a, b;
        if (matchLinear(e->args[0], tVar, ctx, a, b) && b->isZero()) {
            const std::string& fn = e->name;
            if (fn == "exp") return simplify(divExpr(Expr::makeInt(1), sub(s, a)), ctx);
            if (fn == "sin") return simplify(divExpr(a, add(powExpr(s, Expr::makeInt(2)), powExpr(a, Expr::makeInt(2)))), ctx);
            if (fn == "cos") return simplify(divExpr(s, add(powExpr(s, Expr::makeInt(2)), powExpr(a, Expr::makeInt(2)))), ctx);
            if (fn == "sinh") return simplify(divExpr(a, sub(powExpr(s, Expr::makeInt(2)), powExpr(a, Expr::makeInt(2)))), ctx);
            if (fn == "cosh") return simplify(divExpr(s, sub(powExpr(s, Expr::makeInt(2)), powExpr(a, Expr::makeInt(2)))), ctx);
        }
    }

    return Expr::makeFunc("laplace", {e, Expr::makeSym(tVar), s});
}

ExprPtr inverseLaplaceTransform(const ExprPtr& e, const std::string& sVar, const std::string& tVar,
                                const EvalContext& ctx) {
    PolyD num, den;
    if (!exprToRatFuncD(e, sVar, ctx, num, den) || den.degree() < 1) {
        return Expr::makeFunc("ilaplace", {e, Expr::makeSym(sVar), Expr::makeSym(tVar)});
    }
    auto pf = computePartialFractions(num, den);
    if (!pf.ok) {
        return Expr::makeFunc("ilaplace", {e, Expr::makeSym(sVar), Expr::makeSym(tVar)});
    }

    ExprPtr t = Expr::makeSym(tVar);
    std::vector<ExprPtr> terms;

    // Handle improper rational quotient (constant -> c0 * dirac(t); higher degree -> unevaluated)
    if (!pf.quotient.isZero()) {
        if (pf.quotient.degree() == 0) {
            terms.push_back(simplify(mul(cleanDoubleExpr(pf.quotient.c[0]),
                                         Expr::makeFunc("dirac", {t})), ctx));
        } else {
            return Expr::makeFunc("ilaplace", {e, Expr::makeSym(sVar), Expr::makeSym(tVar)});
        }
    }

    for (const auto& pt : pf.terms) {
        if (!pt.isQuadratic) {
            // A / (s - r)^k -> (A / (k-1)!) * t^(k-1) * exp(r*t)
            double fac = 1.0;
            for (int k = 2; k < pt.power; ++k) fac *= k;
            ExprPtr coeff = cleanDoubleExpr(pt.A / fac);
            std::vector<ExprPtr> prod = {coeff};
            if (pt.power > 1) {
                prod.push_back(pt.power == 2 ? t : powExpr(t, Expr::makeInt(pt.power - 1)));
            }
            if (std::abs(pt.r) > 1e-10) {
                prod.push_back(Expr::makeFunc("exp", {simplify(mul(cleanDoubleExpr(pt.r), t), ctx)}));
            }
            terms.push_back(simplify(Expr::makeMul(std::move(prod)), ctx));
        } else if (pt.power == 1) {
            // (A*s + B) / ((s - a)^2 + w^2)
            // = exp(a*t) * (A*cos(w*t) + ((B + A*a)/w)*sin(w*t))
            double a = pt.r;
            double w = pt.b;
            double cCos = pt.A;
            double cSin = (pt.B + pt.A * a) / w;
            ExprPtr wt = simplify(mul(cleanDoubleExpr(w), t), ctx);
            std::vector<ExprPtr> trigTerms;
            if (std::abs(cCos) > 1e-9) {
                trigTerms.push_back(simplify(mul(cleanDoubleExpr(cCos), Expr::makeFunc("cos", {wt})), ctx));
            }
            if (std::abs(cSin) > 1e-9) {
                trigTerms.push_back(simplify(mul(cleanDoubleExpr(cSin), Expr::makeFunc("sin", {wt})), ctx));
            }
            if (trigTerms.empty()) continue;
            ExprPtr trig = (trigTerms.size() == 1) ? trigTerms[0] : Expr::makeAdd(std::move(trigTerms));
            if (std::abs(a) > 1e-10) {
                ExprPtr ex = Expr::makeFunc("exp", {simplify(mul(cleanDoubleExpr(a), t), ctx)});
                terms.push_back(simplify(mul(ex, trig), ctx));
            } else {
                terms.push_back(trig);
            }
        } else if (pt.power == 2) {
            // (A*u + C) / (u^2 + w^2)^2, u = s - a, C = B + A*a
            // L^-1{u/(u^2+w^2)^2} = t*sin(w*t)/(2*w)
            // L^-1{1/(u^2+w^2)^2} = (sin(w*t) - w*t*cos(w*t))/(2*w^3)
            double a = pt.r;
            double w = pt.b;
            double C = pt.B + pt.A * a;
            ExprPtr wt = simplify(mul(cleanDoubleExpr(w), t), ctx);
            std::vector<ExprPtr> trigTerms;
            double cTSin = pt.A / (2.0 * w);
            double cSin = C / (2.0 * w * w * w);
            double cTCos = -C / (2.0 * w * w);
            if (std::abs(cTSin) > 1e-9) {
                trigTerms.push_back(simplify(mul(mul(cleanDoubleExpr(cTSin), t), Expr::makeFunc("sin", {wt})), ctx));
            }
            if (std::abs(cSin) > 1e-9) {
                trigTerms.push_back(simplify(mul(cleanDoubleExpr(cSin), Expr::makeFunc("sin", {wt})), ctx));
            }
            if (std::abs(cTCos) > 1e-9) {
                trigTerms.push_back(simplify(mul(mul(cleanDoubleExpr(cTCos), t), Expr::makeFunc("cos", {wt})), ctx));
            }
            if (trigTerms.empty()) continue;
            ExprPtr trig = (trigTerms.size() == 1) ? trigTerms[0] : Expr::makeAdd(std::move(trigTerms));
            if (std::abs(a) > 1e-10) {
                ExprPtr ex = Expr::makeFunc("exp", {simplify(mul(cleanDoubleExpr(a), t), ctx)});
                terms.push_back(simplify(mul(ex, trig), ctx));
            } else {
                terms.push_back(trig);
            }
        } else {
            // Do not silently drop higher-order repeated complex poles
            return Expr::makeFunc("ilaplace", {e, Expr::makeSym(sVar), Expr::makeSym(tVar)});
        }
    }

    if (terms.empty()) return Expr::makeInt(0);
    return simplify(Expr::makeAdd(std::move(terms)), ctx);
}

} // namespace scalar
