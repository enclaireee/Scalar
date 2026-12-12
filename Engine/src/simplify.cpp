#include "simplify.hpp"
#include "calculus.hpp"
#include "ee.hpp"
#include "matrix.hpp"
#include "poly.hpp"

#include <algorithm>
#include <climits>
#include <cmath>
#include <map>

namespace scalar {

namespace {

static bool isSmallInt(const ExprPtr& e, long& out) {
    if (!e || !e->isInteger()) return false;
    if (!e->rat.get_num().fits_slong_p()) return false;
    out = e->rat.get_num().get_si();
    return true;
}

static mpq_class mpqPow(const mpq_class& base, long exp) {
    if (exp == 0) return mpq_class(1);
    bool negE = exp < 0;
    unsigned long k = (exp == LONG_MIN)
        ? (static_cast<unsigned long>(LONG_MAX) + 1UL)
        : static_cast<unsigned long>(negE ? -exp : exp);
    size_t baseBits = std::max(mpz_sizeinbase(base.get_num().get_mpz_t(), 2),
                               mpz_sizeinbase(base.get_den().get_mpz_t(), 2));
    if (baseBits > 1 && k > 0 && baseBits > (200000UL / k)) {
        throw std::runtime_error("Rational power result exceeds precision limit");
    }
    mpz_class num, den;
    mpz_pow_ui(num.get_mpz_t(), base.get_num().get_mpz_t(), k);
    mpz_pow_ui(den.get_mpz_t(), base.get_den().get_mpz_t(), k);
    mpq_class res = negE ? mpq_class(den, num) : mpq_class(num, den);
    res.canonicalize();
    return res;
}

static bool exactRatLogInt(mpq_class v, mpq_class b, long& outK) {
    if (v <= 0 || b <= 0 || b == 1) return false;
    if (v == 1) { outK = 0; return true; }
    int sign = 1;
    if (b < 1) { b = mpq_class(1) / b; sign = -sign; }
    if (v < 1) { v = mpq_class(1) / v; sign = -sign; }
    mpq_class cur = b;
    for (long k = 1; k <= 1000; ++k) {
        if (cur == v) { outK = sign * k; return true; }
        if (cur > v) break;
        if (mpz_sizeinbase(cur.get_num().get_mpz_t(), 2) > 4096 ||
            mpz_sizeinbase(cur.get_den().get_mpz_t(), 2) > 4096) break;
        cur *= b;
    }
    return false;
}

static bool exactRatLog(const mpq_class& val, const mpq_class& base, mpq_class& outExp) {
    if (val <= 0 || base <= 0 || base == 1) return false;
    if (val == 1) { outExp = 0; return true; }
    long k = 0;
    if (exactRatLogInt(val, base, k)) {
        outExp = mpq_class(k);
        return true;
    }
    if (exactRatLogInt(base, val, k) && k != 0) {
        outExp = mpq_class(1, k);
        outExp.canonicalize();
        return true;
    }
    // Check rational powers p/q where base = root^q (for small q = 2..8)
    mpq_class bPos = (base < 1) ? (mpq_class(1) / base) : base;
    int bSign = (base < 1) ? -1 : 1;
    for (unsigned long q = 2; q <= 8; ++q) {
        mpz_class rn, rd;
        if (mpz_root(rn.get_mpz_t(), bPos.get_num().get_mpz_t(), q) &&
            mpz_root(rd.get_mpz_t(), bPos.get_den().get_mpz_t(), q)) {
            mpq_class rootBase(rn, rd);
            rootBase.canonicalize();
            long p = 0;
            if (exactRatLogInt(val, rootBase, p)) {
                outExp = mpq_class(bSign * p, static_cast<long>(q));
                outExp.canonicalize();
                return true;
            }
        }
    }
    return false;
}

// Simplify sqrt(n) for positive integer n: returns (outside, inside) such that sqrt(n) = outside * sqrt(inside)
static std::pair<mpz_class, mpz_class> simplifySqrtInt(mpz_class n) {
    if (n == 0) return {0, 1};
    mpz_class root;
    mpz_sqrt(root.get_mpz_t(), n.get_mpz_t());
    if (root * root == n) return {root, 1};

    mpz_class outside(1);
    mpz_class inside = n;
    // Trial divide small primes up to 10000 for speed
    for (unsigned long d = 2; d <= 10000; ++d) {
        unsigned long sq = d * d;
        if (mpz_cmp_ui(inside.get_mpz_t(), sq) < 0) break;
        while (mpz_divisible_ui_p(inside.get_mpz_t(), sq)) {
            inside /= sq;
            outside *= d;
        }
    }
    return {outside, inside};
}

// Decompose a term into (numeric_coeff, base_key_expr) for Add like-term combining
static void splitTermCoeff(const ExprPtr& term, mpq_class& qCoeff, double& dCoeff, bool& isReal, ExprPtr& key) {
    qCoeff = 1;
    dCoeff = 1.0;
    isReal = false;
    if (term->kind == ExprKind::Rational) {
        qCoeff = term->rat;
        key = Expr::makeInt(1);
        return;
    }
    if (term->kind == ExprKind::Real) {
        isReal = true;
        dCoeff = term->realVal;
        key = Expr::makeInt(1);
        return;
    }
    if (term->kind == ExprKind::Mul && !term->args.empty()) {
        if (term->args[0]->kind == ExprKind::Rational) {
            qCoeff = term->args[0]->rat;
            if (term->args.size() == 2) key = term->args[1];
            else key = Expr::makeMul(std::vector<ExprPtr>(term->args.begin() + 1, term->args.end()));
            return;
        }
        if (term->args[0]->kind == ExprKind::Real) {
            isReal = true;
            dCoeff = term->args[0]->realVal;
            if (term->args.size() == 2) key = term->args[1];
            else key = Expr::makeMul(std::vector<ExprPtr>(term->args.begin() + 1, term->args.end()));
            return;
        }
    }
    key = term;
}

// Check if expr is an exact complex rational a + b*i
static bool isExactComplexQ(const ExprPtr& e, mpq_class& a, mpq_class& b) {
    a = 0;
    b = 0;
    if (e->kind == ExprKind::Rational) { a = e->rat; return true; }
    if (e->isImagUnit()) { b = 1; return true; }
    if (e->kind == ExprKind::Mul && e->args.size() == 2 &&
        e->args[0]->kind == ExprKind::Rational && e->args[1]->isImagUnit()) {
        b = e->args[0]->rat;
        return true;
    }
    if (e->kind == ExprKind::Add) {
        for (const auto& t : e->args) {
            mpq_class ta, tb;
            if (!isExactComplexQ(t, ta, tb)) return false;
            a += ta;
            b += tb;
        }
        return true;
    }
    return false;
}

static ExprPtr makeExactComplexQ(const mpq_class& a, const mpq_class& b) {
    if (b == 0) return Expr::makeRat(a);
    ExprPtr imPart = (b == 1) ? Expr::makeSym("i") : Expr::makeMul({Expr::makeRat(b), Expr::makeSym("i")});
    if (a == 0) return imPart;
    return Expr::makeAdd({Expr::makeRat(a), imPart});
}

// Exact trig values for rational multiples of pi
static ExprPtr tryExactTrig(const std::string& fn, const ExprPtr& arg, bool degMode, const EvalContext& ctx) {
    // Check if arg = q * pi (in radMode) or arg = q (in degMode)
    mpq_class kPi;
    bool hasExactAngle = false;
    if (degMode) {
        if (arg->kind == ExprKind::Rational) {
            kPi = arg->rat / mpq_class(180);
            kPi.canonicalize();
            hasExactAngle = true;
        }
    } else {
        if (arg->isZero()) { kPi = 0; hasExactAngle = true; }
        else if (arg->kind == ExprKind::Symbol && arg->name == "pi") { kPi = 1; hasExactAngle = true; }
        else if (arg->kind == ExprKind::Mul && arg->args.size() == 2 &&
                 arg->args[0]->kind == ExprKind::Rational &&
                 arg->args[1]->kind == ExprKind::Symbol && arg->args[1]->name == "pi") {
            kPi = arg->args[0]->rat;
            hasExactAngle = true;
        }
    }
    if (!hasExactAngle) return nullptr;

    // Reduce kPi mod 2 to [0, 2)
    mpq_class two(2);
    mpz_class fl = kPi.get_num() / (kPi.get_den() * 2);
    kPi -= mpq_class(fl * 2);
    while (kPi < 0) kPi += 2;
    while (kPi >= 2) kPi -= 2;
    kPi.canonicalize();

    // Check if denominator divides 12 -> standard angles!
    if (!kPi.get_den().fits_slong_p() || !kPi.get_num().fits_slong_p()) return nullptr;
    long den = kPi.get_den().get_si();
    long num = kPi.get_num().get_si();
    if (12 % den != 0) return nullptr;
    long idx = num * (12 / den); // in 0..23 representing idx * pi / 12 (i.e. idx * 15 deg)

    auto sinVal = [&](long k) -> ExprPtr {
        k = ((k % 24) + 24) % 24;
        bool negate = false;
        if (k >= 12) { negate = true; k -= 12; }
        if (k > 6) k = 12 - k;
        ExprPtr v = nullptr;
        if (k == 0) v = Expr::makeInt(0);
        else if (k == 2) v = Expr::makeRat(1, 2);
        else if (k == 3) v = divExpr(Expr::makeFunc("sqrt", {Expr::makeInt(2)}), Expr::makeInt(2));
        else if (k == 4) v = divExpr(Expr::makeFunc("sqrt", {Expr::makeInt(3)}), Expr::makeInt(2));
        else if (k == 6) v = Expr::makeInt(1);
        if (!v) return nullptr;
        return negate ? simplify(neg(v), ctx) : simplify(v, ctx);
    };

    if (fn == "sin") return sinVal(idx);
    if (fn == "cos") return sinVal(idx + 6);
    if (fn == "tan") {
        ExprPtr s = sinVal(idx);
        ExprPtr c = sinVal(idx + 6);
        if (s && c && !c->isZero()) return simplify(divExpr(s, c), ctx);
    }
    return nullptr;
}

static ExprPtr simplifyPow(ExprPtr base, ExprPtr exp, const EvalContext& ctx);
static ExprPtr simplifyMul(std::vector<ExprPtr> rawFactors, const EvalContext& ctx);
static ExprPtr simplifyAdd(std::vector<ExprPtr> rawTerms, const EvalContext& ctx);

static ExprPtr simplifyPow(ExprPtr base, ExprPtr exp, const EvalContext& ctx) {
    if (exp->isZero()) return Expr::makeInt(1);
    if (exp->isOne()) return base;
    if (base->isOne()) return Expr::makeInt(1);
    if (base->isZero()) {
        if (exp->isNumber() && exp->toDouble() > 0) return Expr::makeInt(0);
        if (exp->isNumber() && exp->toDouble() < 0) throw std::runtime_error("Division by zero");
    }

    // Matrix integer power
    if (base->kind == ExprKind::Matrix) {
        long n;
        if (isSmallInt(exp, n)) {
            return matrixPow(base, n, ctx);
        }
    }

    // Imaginary unit powers: i^n
    if (base->isImagUnit()) {
        long n;
        if (isSmallInt(exp, n)) {
            long r = ((n % 4) + 4) % 4;
            if (r == 0) return Expr::makeInt(1);
            if (r == 1) return Expr::makeSym("i");
            if (r == 2) return Expr::makeInt(-1);
            return Expr::makeMul({Expr::makeInt(-1), Expr::makeSym("i")});
        }
    }

    // Exact complex rational raised to small integer power (including -1 for rationalization!)
    {
        mpq_class a, b;
        long n;
        if (isExactComplexQ(base, a, b) && b != 0 && isSmallInt(exp, n) && std::abs(n) <= 20) {
            if (n < 0) {
                // 1/(a + b*i) = (a - b*i)/(a^2 + b^2)
                mpq_class norm2 = a * a + b * b;
                if (norm2 == 0) throw std::runtime_error("Division by zero");
                a = a / norm2;
                b = -b / norm2;
                n = -n;
            }
            mpq_class ra(1), rb(0);
            for (long k = 0; k < n; ++k) {
                mpq_class na = ra * a - rb * b;
                mpq_class nb = ra * b + rb * a;
                ra = na; rb = nb;
            }
            return makeExactComplexQ(ra, rb);
        }
    }

    // sqrt(u)^n -> u^(n/2) for even integer n, u^((n-1)/2)*sqrt(u) for odd positive integer n
    if (base->kind == ExprKind::Func && base->name == "sqrt" && base->args.size() == 1) {
        long n;
        if (isSmallInt(exp, n) && n != LONG_MIN && std::abs(n) <= 1000) {
            ExprPtr u = base->args[0];
            if (n % 2 == 0) {
                return simplifyPow(u, Expr::makeInt(n / 2), ctx);
            }
            if (n > 2) {
                return simplifyMul({simplifyPow(u, Expr::makeInt(n / 2), ctx), base}, ctx);
            }
        }
    }

    // Rational ^ integer
    if (base->kind == ExprKind::Rational) {
        long n;
        if (isSmallInt(exp, n) && n != LONG_MIN && std::abs(n) <= 1000) {
            if (n < 0 && base->isZero()) throw std::runtime_error("Division by zero");
            return Expr::makeRat(mpqPow(base->rat, n));
        }
        // Rational ^ (1/2) -> sqrt
        if (exp->kind == ExprKind::Rational && exp->rat == mpq_class(1, 2)) {
            return simplify(Expr::makeFunc("sqrt", {base}), ctx);
        }
    }

    // Real ^ Number
    if (base->kind == ExprKind::Real && exp->isNumber()) {
        double b = base->realVal, p = exp->toDouble();
        if (b >= 0.0 || std::floor(p) == p) {
            return Expr::makeReal(std::pow(b, p));
        }
    }
    if (base->isNumber() && exp->kind == ExprKind::Real) {
        double b = base->toDouble(), p = exp->realVal;
        if (b >= 0.0 || std::floor(p) == p) {
            return Expr::makeReal(std::pow(b, p));
        }
    }

    // (x^a)^b -> x^(a*b) when b is integer (or a is integer and b is rational with base positive)
    if (base->kind == ExprKind::Pow) {
        long bInt;
        if (isSmallInt(exp, bInt)) {
            return simplifyPow(base->args[0], simplifyMul({base->args[1], exp}, ctx), ctx);
        }
    }

    // (a * b)^n -> a^n * b^n for integer n
    if (base->kind == ExprKind::Mul) {
        long n;
        if (isSmallInt(exp, n) && std::abs(n) <= 12) {
            std::vector<ExprPtr> fs;
            fs.reserve(base->args.size());
            for (const auto& f : base->args) {
                fs.push_back(simplifyPow(f, exp, ctx));
            }
            return simplifyMul(std::move(fs), ctx);
        }
    }

    // e^(-inf) -> 0, a^(-inf) -> 0 for a > 1; e^(inf) -> inf; base^(-1) where base == inf -> 0
    if (base->kind == ExprKind::Symbol && base->name == "inf") {
        if (exp->isNumber() && exp->toDouble() < 0.0) return Expr::makeInt(0);
    }
    if (exp->kind == ExprKind::Symbol && exp->name == "inf") {
        if ((base->kind == ExprKind::Symbol && base->name == "e") ||
            (base->isNumber() && base->toDouble() > 1.0)) {
            return Expr::makeSym("inf");
        }
        if (base->isNumber() && base->toDouble() > 0.0 && base->toDouble() < 1.0) {
            return Expr::makeInt(0);
        }
    }
    if (exp->kind == ExprKind::Mul && exp->args.size() == 2 &&
        exp->args[0]->isNumber() && exp->args[0]->toDouble() < 0.0 &&
        exp->args[1]->kind == ExprKind::Symbol && exp->args[1]->name == "inf") {
        if ((base->kind == ExprKind::Symbol && base->name == "e") ||
            (base->isNumber() && base->toDouble() > 1.0)) {
            return Expr::makeInt(0);
        }
    }

    // e^(ln(x)) -> x, 10^(log(x)) -> x, 2^(log2(x)) -> x, b^(log(x, b)) -> x
    if (base->kind == ExprKind::Symbol && base->name == "e" &&
        exp->kind == ExprKind::Func && exp->name == "ln" && exp->args.size() == 1) {
        return exp->args[0];
    }
    if (base->kind == ExprKind::Rational && base->rat == 10 &&
        exp->kind == ExprKind::Func && (exp->name == "log" || exp->name == "log10") && exp->args.size() == 1) {
        return exp->args[0];
    }
    if (base->kind == ExprKind::Rational && base->rat == 2 &&
        exp->kind == ExprKind::Func && exp->name == "log2" && exp->args.size() == 1) {
        return exp->args[0];
    }
    if (exp->kind == ExprKind::Func && exp->name == "log" && exp->args.size() == 2 &&
        exprEqual(base, exp->args[1])) {
        return exp->args[0];
    }

    return Expr::makePow(base, exp);
}

static ExprPtr simplifyMul(std::vector<ExprPtr> rawFactors, const EvalContext& ctx) {
    // Flatten nested Mul
    std::vector<ExprPtr> flat;
    for (const auto& f : rawFactors) {
        if (f->kind == ExprKind::Mul) {
            flat.insert(flat.end(), f->args.begin(), f->args.end());
        } else {
            flat.push_back(f);
        }
    }

    // Handle Matrix multiplication if any factor is a Matrix
    bool hasMatrix = false;
    for (const auto& f : flat) if (f->kind == ExprKind::Matrix) hasMatrix = true;
    if (hasMatrix) {
        ExprPtr acc = flat[0];
        for (size_t k = 1; k < flat.size(); ++k) {
            if (acc->kind == ExprKind::Matrix && flat[k]->kind == ExprKind::Matrix) {
                acc = matrixMul(acc, flat[k], ctx);
            } else if (acc->kind == ExprKind::Matrix) {
                acc = matrixScale(acc, flat[k], ctx);
            } else if (flat[k]->kind == ExprKind::Matrix) {
                acc = matrixScale(flat[k], acc, ctx);
            } else {
                acc = simplifyMul({acc, flat[k]}, ctx);
            }
        }
        return acc;
    }

    mpq_class numQ(1);
    double numD = 1.0;
    bool hasReal = false;

    // Group factors by base -> summed exponent
    struct BaseExp {
        ExprPtr base;
        ExprPtr exp;
    };
    std::vector<BaseExp> groups;

    for (const auto& f : flat) {
        if (f->kind == ExprKind::Rational) {
            if (f->rat == 0) {
                // Do not turn 0 * inf or 0 * NaN into 0
                bool hasInfOrNan = false;
                for (const auto& other : flat) {
                    if ((other->kind == ExprKind::Symbol && (other->name == "inf" || other->name == "oo")) ||
                        (other->kind == ExprKind::Real && !std::isfinite(other->realVal))) {
                        hasInfOrNan = true;
                        break;
                    }
                }
                if (hasInfOrNan) return Expr::makeReal(std::numeric_limits<double>::quiet_NaN());
                return Expr::makeInt(0);
            }
            numQ *= f->rat;
            continue;
        }
        if (f->kind == ExprKind::Real) {
            if (f->realVal == 0.0) {
                bool hasInfOrNan = false;
                for (const auto& other : flat) {
                    if ((other->kind == ExprKind::Symbol && (other->name == "inf" || other->name == "oo")) ||
                        (other->kind == ExprKind::Real && !std::isfinite(other->realVal))) {
                        hasInfOrNan = true;
                        break;
                    }
                }
                if (hasInfOrNan) return Expr::makeReal(std::numeric_limits<double>::quiet_NaN());
                return Expr::makeInt(0);
            }
            hasReal = true;
            numD *= f->realVal;
            continue;
        }
        ExprPtr b = f;
        ExprPtr e = Expr::makeInt(1);
        if (f->kind == ExprKind::Pow) {
            b = f->args[0];
            e = f->args[1];
        }
        bool merged = false;
        for (auto& g : groups) {
            if (exprEqual(g.base, b)) {
                g.exp = simplifyAdd({g.exp, e}, ctx);
                merged = true;
                break;
            }
        }
        if (!merged) {
            groups.push_back({b, e});
        }
    }

    // Reconstruct factors, simplifying powers (like i^2 = -1, sqrt(2)^2 = 2)
    std::vector<ExprPtr> out;
    for (auto& g : groups) {
        if (g.exp->isZero()) continue;
        ExprPtr term = g.exp->isOne() ? g.base : simplifyPow(g.base, g.exp, ctx);
        if (term->kind == ExprKind::Rational) {
            if (term->rat == 0) return Expr::makeInt(0);
            numQ *= term->rat;
        } else if (term->kind == ExprKind::Real) {
            if (term->realVal == 0.0) return Expr::makeInt(0);
            hasReal = true;
            numD *= term->realVal;
        } else if (term->kind == ExprKind::Mul) {
            for (const auto& subf : term->args) {
                if (subf->kind == ExprKind::Rational) numQ *= subf->rat;
                else if (subf->kind == ExprKind::Real) { hasReal = true; numD *= subf->realVal; }
                else out.push_back(subf);
            }
        } else {
            out.push_back(term);
        }
    }

    // Multiply exact complex rationals together: e.g. (3 + 4i) * (1 - 2i) or 2i * (3 + 4i)
    {
        bool allComplex = !out.empty();
        bool hasComplexSum = false;
        for (const auto& f : out) {
            mpq_class ca, cb;
            if (!isExactComplexQ(f, ca, cb)) { allComplex = false; break; }
            if (f->kind == ExprKind::Add) hasComplexSum = true;
        }
        if (allComplex && hasComplexSum && !hasReal) {
            mpq_class ra = numQ, rb(0);
            for (const auto& f : out) {
                mpq_class ca, cb;
                isExactComplexQ(f, ca, cb);
                mpq_class na = ra * ca - rb * cb;
                mpq_class nb = ra * cb + rb * ca;
                ra = na; rb = nb;
            }
            return makeExactComplexQ(ra, rb);
        }
    }

    // Sort non-numeric factors canonically
    std::sort(out.begin(), out.end(), [](const ExprPtr& a, const ExprPtr& b) {
        return exprCompare(a, b) < 0;
    });

    if (hasReal) {
        double total = numD * numQ.get_d();
        if (out.empty()) return Expr::makeReal(total);
        if (std::abs(total - 1.0) > 1e-15) out.insert(out.begin(), Expr::makeReal(total));
    } else {
        if (out.empty()) return Expr::makeRat(numQ);
        if (numQ != 1) out.insert(out.begin(), Expr::makeRat(numQ));
    }

    if (out.size() == 1) return out[0];
    return Expr::makeMul(std::move(out));
}

static ExprPtr simplifyAdd(std::vector<ExprPtr> rawTerms, const EvalContext& ctx) {
    // Flatten nested Add
    std::vector<ExprPtr> flat;
    for (const auto& t : rawTerms) {
        if (t->kind == ExprKind::Add) {
            flat.insert(flat.end(), t->args.begin(), t->args.end());
        } else {
            flat.push_back(t);
        }
    }

    // Matrix addition
    bool hasMatrix = false;
    for (const auto& t : flat) if (t->kind == ExprKind::Matrix) hasMatrix = true;
    if (hasMatrix) {
        ExprPtr acc = flat[0];
        for (size_t k = 1; k < flat.size(); ++k) {
            acc = matrixAdd(acc, flat[k], ctx);
        }
        return acc;
    }

    // Combine like terms
    struct TermGroup {
        ExprPtr key;
        mpq_class qCoeff;
        double dCoeff = 0.0;
        bool isReal = false;
    };
    std::vector<TermGroup> groups;
    mpq_class constQ(0);
    double constD = 0.0;
    bool constReal = false;

    for (const auto& t : flat) {
        if (t->kind == ExprKind::Rational) {
            constQ += t->rat;
            continue;
        }
        if (t->kind == ExprKind::Real) {
            constReal = true;
            constD += t->realVal;
            continue;
        }
        mpq_class qc;
        double dc;
        bool ir;
        ExprPtr key;
        splitTermCoeff(t, qc, dc, ir, key);
        bool merged = false;
        for (auto& g : groups) {
            if (exprEqual(g.key, key)) {
                if (g.isReal || ir) {
                    double cur = g.isReal ? g.dCoeff : g.qCoeff.get_d();
                    double addv = ir ? dc : qc.get_d();
                    double sum = cur + addv;
                    double scale = std::max(std::abs(cur), std::abs(addv));
                    if (scale > 0.0 && std::abs(sum) < 1e-14 * scale) sum = 0.0;
                    g.isReal = true;
                    g.dCoeff = sum;
                } else {
                    g.qCoeff += qc;
                }
                merged = true;
                break;
            }
        }
        if (!merged) {
            groups.push_back({key, qc, dc, ir});
        }
    }

    std::vector<ExprPtr> out;
    for (const auto& g : groups) {
        if (g.isReal) {
            if (g.dCoeff == 0.0) continue;
            if (std::abs(g.dCoeff - 1.0) < 1e-15) out.push_back(g.key);
            else out.push_back(simplifyMul({Expr::makeReal(g.dCoeff), g.key}, ctx));
        } else {
            if (g.qCoeff == 0) continue;
            if (g.qCoeff == 1) out.push_back(g.key);
            else out.push_back(simplifyMul({Expr::makeRat(g.qCoeff), g.key}, ctx));
        }
    }

    // Sort terms canonically (put constant term at the end or sorted)
    std::sort(out.begin(), out.end(), [](const ExprPtr& a, const ExprPtr& b) {
        return exprCompare(a, b) < 0;
    });

    if (constReal) {
        double qd = constQ.get_d();
        double c = constD + qd;
        double scale = std::max(std::abs(constD), std::abs(qd));
        if (scale > 0.0 && std::abs(c) < 1e-14 * scale) c = 0.0;
        if (c != 0.0) out.push_back(Expr::makeReal(c));
    } else if (constQ != 0) {
        out.push_back(Expr::makeRat(constQ));
    }

    if (out.empty()) return Expr::makeInt(0);
    if (out.size() == 1) return out[0];
    return Expr::makeAdd(std::move(out));
}

static ExprPtr simplifyFunc(const std::string& f, std::vector<ExprPtr> args, const EvalContext& ctx) {
    // 1. Symbolic/CAS meta-functions that need raw or partially-simplified args:
    if (f == "diff" && !args.empty()) {
        std::string var = "x";
        int order = 1;
        if (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) var = args[1]->name;
        if (args.size() >= 3) {
            long n;
            if (isSmallInt(simplify(args[2], ctx), n) && n >= 0 && n <= 20) order = static_cast<int>(n);
        }
        ExprPtr cur = simplify(args[0], ctx);
        for (int k = 0; k < order; ++k) cur = diffExpr(cur, var, ctx);
        return cur;
    }
    if ((f == "int" || f == "integrate") && !args.empty()) {
        std::string var = "x";
        if (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) var = args[1]->name;
        else {
            std::set<std::string> fv;
            collectFreeVars(args[0], fv);
            if (fv.size() == 1) var = *fv.begin();
        }
        ExprPtr integrand = simplify(args[0], ctx);
        if (args.size() >= 4) {
            return definiteIntegral(integrand, var, simplify(args[2], ctx), simplify(args[3], ctx), ctx);
        }
        return indefiniteIntegral(integrand, var, ctx);
    }
    if (f == "solve" && !args.empty()) {
        if (args[0]->kind == ExprKind::List) {
            std::vector<std::string> vars;
            if (args.size() >= 2 && args[1]->kind == ExprKind::List) {
                for (const auto& v : args[1]->args) {
                    if (v->kind == ExprKind::Symbol) vars.push_back(v->name);
                }
            }
            return solveSystem(args[0]->args, vars, ctx);
        }
        std::string var = "x";
        if (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) {
            var = args[1]->name;
        } else {
            std::set<std::string> fv;
            collectFreeVars(args[0], fv);
            if (!fv.empty()) var = *fv.begin();
        }
        return solveEquation(args[0], var, ctx);
    }
    if (f == "factor" && args.size() == 1) {
        return factorExpr(simplify(args[0], ctx), ctx);
    }
    if (f == "expand" && args.size() == 1) {
        return expandExpr(simplify(args[0], ctx), ctx);
    }
    if (f == "simplify" && args.size() == 1) {
        ExprPtr s = simplify(args[0], ctx);
        // Also try rational function GCD reduction if single variable
        std::set<std::string> fv;
        collectFreeVars(s, fv);
        if (fv.size() == 1) {
            PolyQ num, den;
            if (exprToRatFuncQ(s, *fv.begin(), num, den)) {
                ExprPtr nE = polyQToExpr(num, *fv.begin());
                if (den.degree() == 0 && den.c[0] == 1) return simplify(nE, ctx);
                ExprPtr dE = polyQToExpr(den, *fv.begin());
                return simplify(divExpr(nE, dE), ctx);
            }
        }
        return s;
    }
    if (f == "partfrac" && !args.empty()) {
        ExprPtr e = simplify(args[0], ctx);
        std::string var = "s";
        if (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) var = args[1]->name;
        else {
            std::set<std::string> fv;
            collectFreeVars(e, fv);
            if (!fv.empty()) var = *fv.begin();
        }
        return partialFractionsExpr(e, var, ctx);
    }
    if (f == "limit" && args.size() >= 3) {
        std::string var = (args[1]->kind == ExprKind::Symbol) ? args[1]->name : "x";
        return computeLimit(simplify(args[0], ctx), var, simplify(args[2], ctx), ctx);
    }
    if ((f == "taylor" || f == "series") && !args.empty()) {
        std::string var = "x";
        ExprPtr center = Expr::makeInt(0);
        int order = 5;
        if (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) var = args[1]->name;
        if (args.size() >= 3) center = simplify(args[2], ctx);
        if (args.size() >= 4) {
            long n;
            if (isSmallInt(simplify(args[3], ctx), n) && n >= 0 && n <= 20) order = static_cast<int>(n);
        }
        return computeTaylor(simplify(args[0], ctx), var, center, order, ctx);
    }
    if ((f == "sum" || f == "prod") && args.size() == 4) {
        std::string var = (args[1]->kind == ExprKind::Symbol) ? args[1]->name : "k";
        return computeSumProd(args[0], var, simplify(args[2], ctx), simplify(args[3], ctx), f == "prod", ctx);
    }
    if (f == "laplace" && !args.empty()) {
        std::string tVar = (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) ? args[1]->name : "t";
        std::string sVar = (args.size() >= 3 && args[2]->kind == ExprKind::Symbol) ? args[2]->name : "s";
        return laplaceTransform(simplify(args[0], ctx), tVar, sVar, ctx);
    }
    if (f == "ilaplace" && !args.empty()) {
        std::string sVar = (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) ? args[1]->name : "s";
        std::string tVar = (args.size() >= 3 && args[2]->kind == ExprKind::Symbol) ? args[2]->name : "t";
        return inverseLaplaceTransform(simplify(args[0], ctx), sVar, tVar, ctx);
    }

    // 2. Simplify all arguments for normal functions
    for (auto& a : args) a = simplify(a, ctx);

    // 3. EE / Transfer function helpers
    if (f == "parallel" && args.size() == 2) {
        if (args[0]->isZero() || args[1]->isZero()) return Expr::makeInt(0);
        ExprPtr sumAB = simplifyAdd({args[0], args[1]}, ctx);
        if (sumAB->isZero()) throw std::runtime_error("Parallel combination with zero sum");
        return simplifyMul({args[0], args[1], simplifyPow(sumAB, Expr::makeInt(-1), ctx)}, ctx);
    }
    if ((f == "poles" || f == "zeros" || f == "dcgain") && !args.empty()) {
        std::string var = (args.size() >= 2 && args[1]->kind == ExprKind::Symbol) ? args[1]->name : "s";
        if (f == "dcgain") {
            return simplify(substitute(args[0], var, Expr::makeInt(0)), ctx);
        }
        auto pz = computePoleZero(args[0], var, ctx);
        const auto& pts = (f == "poles") ? pz.poles : pz.zeros;
        std::vector<ExprPtr> elems;
        for (const auto& c : pts) {
            if (std::abs(c.imag()) < 1e-10) {
                elems.push_back(Expr::makeReal(c.real()));
            } else {
                elems.push_back(simplifyAdd({Expr::makeReal(c.real()),
                                             simplifyMul({Expr::makeReal(c.imag()), Expr::makeSym("i")}, ctx)}, ctx));
            }
        }
        return Expr::makeList(std::move(elems));
    }

    // 4. Matrix functions
    if (f == "det" && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixDet(args[0], ctx);
    if (f == "inv" && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixInv(args[0], ctx);
    if ((f == "transpose" || f == "T") && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixTranspose(args[0]);
    if (f == "trace" && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixTrace(args[0], ctx);
    if (f == "rref" && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixRref(args[0], ctx);
    if (f == "rank" && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixRank(args[0], ctx);
    if ((f == "eigenvals" || f == "eigen" || f == "eig") && args.size() == 1 && args[0]->kind == ExprKind::Matrix) return matrixEigenvals(args[0], ctx);
    if (f == "eye" && args.size() == 1) {
        long n;
        if (isSmallInt(args[0], n) && n >= 1 && n <= 32) {
            std::vector<ExprPtr> elems(n * n, Expr::makeInt(0));
            for (long i = 0; i < n; ++i) elems[i * n + i] = Expr::makeInt(1);
            return Expr::makeMatrix(n, n, std::move(elems));
        }
    }

    // 5. Numeric evalf / approx
    if ((f == "evalf" || f == "approx") && args.size() == 1) {
        std::complex<double> z;
        if (evalComplex(args[0], ctx, z)) {
            if (std::abs(z.imag()) < 1e-14) return Expr::makeReal(z.real());
            return simplifyAdd({Expr::makeReal(z.real()),
                                simplifyMul({Expr::makeReal(z.imag()), Expr::makeSym("i")}, ctx)}, ctx);
        }
    }

    // 6. Exact integer math
    if (f == "factorial" && args.size() == 1) {
        long n;
        if (isSmallInt(args[0], n) && n >= 0 && n <= 2000) {
            mpz_class res;
            mpz_fac_ui(res.get_mpz_t(), static_cast<unsigned long>(n));
            return Expr::makeMPZ(res);
        }
    }
    if ((f == "gcd" || f == "lcm") && args.size() == 2 && args[0]->isInteger() && args[1]->isInteger()) {
        mpz_class r;
        if (f == "gcd") mpz_gcd(r.get_mpz_t(), args[0]->rat.get_num().get_mpz_t(), args[1]->rat.get_num().get_mpz_t());
        else mpz_lcm(r.get_mpz_t(), args[0]->rat.get_num().get_mpz_t(), args[1]->rat.get_num().get_mpz_t());
        return Expr::makeMPZ(r);
    }
    if ((f == "nCr" || f == "nPr") && args.size() == 2) {
        long n, k;
        if (isSmallInt(args[0], n) && isSmallInt(args[1], k) && n >= 0 && k >= 0 && k <= n && n <= 2000) {
            if (f == "nCr") {
                mpz_class r;
                mpz_bin_uiui(r.get_mpz_t(), static_cast<unsigned long>(n), static_cast<unsigned long>(k));
                return Expr::makeMPZ(r);
            } else {
                mpz_class r(1);
                for (long i = 0; i < k; ++i) r *= (n - i);
                return Expr::makeMPZ(r);
            }
        }
    }
    if (f == "mod" && args.size() == 2 && args[0]->isInteger() && args[1]->isInteger() && !args[1]->isZero()) {
        mpz_class r = args[0]->rat.get_num() % args[1]->rat.get_num();
        return Expr::makeMPZ(r);
    }

    // 7. Sqrt exact simplification
    if (f == "sqrt" && args.size() == 1) {
        if (args[0]->isZero()) return Expr::makeInt(0);
        if (args[0]->isOne()) return Expr::makeInt(1);
        if (args[0]->kind == ExprKind::Rational) {
            mpq_class q = args[0]->rat;
            bool isNeg = q < 0;
            if (isNeg) q = -q;
            // sqrt(num/den) = sqrt(num * den) / den
            mpz_class num = q.get_num();
            mpz_class den = q.get_den();
            auto [outN, inN] = simplifySqrtInt(num * den);
            mpq_class coeff(outN, den);
            coeff.canonicalize();
            std::vector<ExprPtr> fs;
            if (coeff != 1) fs.push_back(Expr::makeRat(coeff));
            if (inN != 1) fs.push_back(Expr::makeFunc("sqrt", {Expr::makeMPZ(inN)}));
            if (isNeg) fs.push_back(Expr::makeSym("i"));
            if (fs.empty()) return Expr::makeInt(1);
            return simplifyMul(std::move(fs), ctx);
        }
        if (args[0]->kind == ExprKind::Real) {
            double v = args[0]->realVal;
            if (v >= 0) return Expr::makeReal(std::sqrt(v));
            return simplifyMul({Expr::makeReal(std::sqrt(-v)), Expr::makeSym("i")}, ctx);
        }
    }

    // 8. Complex helper functions
    if (args.size() == 1 && (f == "re" || f == "real" || f == "im" || f == "imag" || f == "conj" || f == "abs" || f == "mag")) {
        mpq_class a, b;
        if (isExactComplexQ(args[0], a, b)) {
            if (f == "re" || f == "real") return Expr::makeRat(a);
            if (f == "im" || f == "imag") return Expr::makeRat(b);
            if (f == "conj") return makeExactComplexQ(a, -b);
            if (f == "abs" || f == "mag") {
                return simplifyFunc("sqrt", {Expr::makeRat(a * a + b * b)}, ctx);
            }
        }
    }
    if ((f == "polar" || f == "phasor") && args.size() == 2) {
        std::complex<double> r, ang;
        if (evalComplex(args[0], ctx, r) && evalComplex(args[1], ctx, ang)) {
            double rad = ctx.degMode ? (ang.real() * PI / 180.0) : ang.real();
            auto z = std::polar(r.real(), rad);
            if (std::abs(z.imag()) < 1e-13) return Expr::makeReal(z.real());
            if (std::abs(z.real()) < 1e-13) return simplifyMul({Expr::makeReal(z.imag()), Expr::makeSym("i")}, ctx);
            return simplifyAdd({Expr::makeReal(z.real()),
                                simplifyMul({Expr::makeReal(z.imag()), Expr::makeSym("i")}, ctx)}, ctx);
        }
    }

    // 9. Exact trig / exp / ln / log
    if (args.size() == 1 && (f == "sin" || f == "cos" || f == "tan")) {
        if (auto exact = tryExactTrig(f, args[0], ctx.degMode, ctx)) return exact;
    }
    if (f == "exp" && args.size() == 1) {
        if (args[0]->isZero()) return Expr::makeInt(1);
        if (args[0]->kind == ExprKind::Symbol && args[0]->name == "inf") return Expr::makeSym("inf");
        if (args[0]->kind == ExprKind::Mul && args[0]->args.size() == 2 &&
            args[0]->args[0]->isNumber() && args[0]->args[0]->toDouble() < 0.0 &&
            args[0]->args[1]->kind == ExprKind::Symbol && args[0]->args[1]->name == "inf") {
            return Expr::makeInt(0);
        }
        if (args[0]->kind == ExprKind::Func && args[0]->name == "ln" && args[0]->args.size() == 1) {
            return args[0]->args[0];
        }
    }
    if (f == "ln" && args.size() == 1) {
        if (args[0]->isOne()) return Expr::makeInt(0);
        if (args[0]->kind == ExprKind::Symbol && args[0]->name == "e") return Expr::makeInt(1);
        if (args[0]->kind == ExprKind::Func && args[0]->name == "exp" && args[0]->args.size() == 1) {
            return args[0]->args[0];
        }
        if (args[0]->kind == ExprKind::Pow) {
            if (args[0]->args[0]->kind == ExprKind::Symbol && args[0]->args[0]->name == "e") {
                return args[0]->args[1];
            }
            if (args[0]->args[0]->kind == ExprKind::Func && args[0]->args[0]->name == "exp" &&
                args[0]->args[0]->args.size() == 1) {
                return simplifyMul({args[0]->args[1], args[0]->args[0]->args[0]}, ctx);
            }
        }
    }
    if ((f == "log" || f == "log10") && args.size() == 1) {
        if (args[0]->isOne()) return Expr::makeInt(0);
        if (args[0]->kind == ExprKind::Rational) {
            mpq_class expQ;
            if (exactRatLog(args[0]->rat, mpq_class(10), expQ)) return Expr::makeRat(expQ);
        }
        if (args[0]->kind == ExprKind::Pow && args[0]->args[0]->kind == ExprKind::Rational) {
            mpq_class baseExp;
            if (exactRatLog(args[0]->args[0]->rat, mpq_class(10), baseExp)) {
                return simplifyMul({Expr::makeRat(baseExp), args[0]->args[1]}, ctx);
            }
        }
    }
    if (f == "log2" && args.size() == 1) {
        if (args[0]->isOne()) return Expr::makeInt(0);
        if (args[0]->kind == ExprKind::Rational) {
            mpq_class expQ;
            if (exactRatLog(args[0]->rat, mpq_class(2), expQ)) return Expr::makeRat(expQ);
        }
        if (args[0]->kind == ExprKind::Pow && args[0]->args[0]->kind == ExprKind::Rational) {
            mpq_class baseExp;
            if (exactRatLog(args[0]->args[0]->rat, mpq_class(2), baseExp)) {
                return simplifyMul({Expr::makeRat(baseExp), args[0]->args[1]}, ctx);
            }
        }
    }
    if (f == "log" && args.size() == 2) {
        const ExprPtr& val = args[0];
        const ExprPtr& base = args[1];
        if (base->kind == ExprKind::Symbol && base->name == "e") {
            return simplifyFunc("ln", {val}, ctx);
        }
        if (!base->isZero() && !base->isOne()) {
            if (val->isOne()) return Expr::makeInt(0);
            if (exprEqual(val, base)) return Expr::makeInt(1);
            if (val->kind == ExprKind::Pow) {
                if (exprEqual(val->args[0], base)) return val->args[1];
                if (val->args[0]->kind == ExprKind::Rational && base->kind == ExprKind::Rational) {
                    mpq_class baseExp;
                    if (exactRatLog(val->args[0]->rat, base->rat, baseExp)) {
                        return simplifyMul({Expr::makeRat(baseExp), val->args[1]}, ctx);
                    }
                }
            }
            if (val->kind == ExprKind::Rational && base->kind == ExprKind::Rational) {
                mpq_class expQ;
                if (exactRatLog(val->rat, base->rat, expQ)) return Expr::makeRat(expQ);
            }
        }
    }

    // 10. If all args are Real (or db/db10/arg/phase), evaluate numerically
    bool anyReal = false;
    bool allConst = true;
    for (const auto& a : args) {
        if (a->kind == ExprKind::Real) anyReal = true;
        std::set<std::string> fv;
        collectFreeVars(a, fv);
        if (!fv.empty()) allConst = false;
    }
    if (allConst && (anyReal || f == "db" || f == "db10" || f == "db20" || f == "arg" || f == "phase" ||
                     f == "floor" || f == "ceil" || f == "round" || f == "sign" || f == "sgn")) {
        ExprPtr tmp = Expr::makeFunc(f, args);
        std::complex<double> z;
        if (evalComplex(tmp, ctx, z)) {
            if (std::isfinite(z.real()) && std::isfinite(z.imag())) {
                if (std::abs(z.imag()) < 1e-13) return Expr::makeReal(z.real());
                return simplifyAdd({Expr::makeReal(z.real()),
                                    simplifyMul({Expr::makeReal(z.imag()), Expr::makeSym("i")}, ctx)}, ctx);
            }
        }
    }

    return Expr::makeFunc(f, std::move(args));
}

} // namespace

ExprPtr simplify(const ExprPtr& e, const EvalContext& ctx) {
    if (!e) return e;
    checkCancel();
    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
        case ExprKind::Symbol:
            return e;
        case ExprKind::Add: {
            std::vector<ExprPtr> ts;
            ts.reserve(e->args.size());
            for (const auto& a : e->args) ts.push_back(simplify(a, ctx));
            return simplifyAdd(std::move(ts), ctx);
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> fs;
            fs.reserve(e->args.size());
            for (const auto& a : e->args) fs.push_back(simplify(a, ctx));
            return simplifyMul(std::move(fs), ctx);
        }
        case ExprKind::Pow:
            return simplifyPow(simplify(e->args[0], ctx), simplify(e->args[1], ctx), ctx);
        case ExprKind::Func:
            return simplifyFunc(e->name, e->args, ctx);
        case ExprKind::Equation:
            return Expr::makeEq(simplify(e->args[0], ctx), simplify(e->args[1], ctx));
        case ExprKind::Matrix: {
            std::vector<ExprPtr> elems;
            elems.reserve(e->args.size());
            for (const auto& a : e->args) elems.push_back(simplify(a, ctx));
            return Expr::makeMatrix(e->rows, e->cols, std::move(elems));
        }
        case ExprKind::List: {
            std::vector<ExprPtr> elems;
            elems.reserve(e->args.size());
            for (const auto& a : e->args) elems.push_back(simplify(a, ctx));
            return Expr::makeList(std::move(elems));
        }
    }
    return e;
}

// Distributes two already-expanded operands: (a1 + a2 + ...) * (b1 + b2 + ...).
static ExprPtr distributeExpanded(const ExprPtr& acc, const ExprPtr& f, const EvalContext& ctx) {
    std::vector<ExprPtr> aTerms = (acc->kind == ExprKind::Add) ? acc->args : std::vector<ExprPtr>{acc};
    std::vector<ExprPtr> bTerms = (f->kind == ExprKind::Add) ? f->args : std::vector<ExprPtr>{f};
    if (!aTerms.empty() && bTerms.size() > 50000 / aTerms.size()) {
        throw std::runtime_error("Expanded expression exceeds maximum term limit");
    }
    std::vector<ExprPtr> prodTerms;
    prodTerms.reserve(aTerms.size() * bTerms.size());
    for (const auto& at : aTerms) {
        checkCancel();
        for (const auto& bt : bTerms) {
            prodTerms.push_back(simplify(mul(at, bt), ctx));
        }
    }
    return simplify(Expr::makeAdd(std::move(prodTerms)), ctx);
}

ExprPtr expandExpr(const ExprPtr& e, const EvalContext& ctx) {
    if (!e) return e;
    switch (e->kind) {
        case ExprKind::Add: {
            std::vector<ExprPtr> ts;
            for (const auto& a : e->args) ts.push_back(expandExpr(a, ctx));
            return simplify(Expr::makeAdd(std::move(ts)), ctx);
        }
        case ExprKind::Mul: {
            // Multiply expanded factors pairwise distributing over Add
            ExprPtr acc = Expr::makeInt(1);
            for (const auto& rawF : e->args) {
                acc = distributeExpanded(acc, expandExpr(rawF, ctx), ctx);
            }
            return acc;
        }
        case ExprKind::Pow: {
            ExprPtr base = expandExpr(e->args[0], ctx);
            ExprPtr exp = simplify(e->args[1], ctx);
            long n;
            if (base->kind == ExprKind::Add && isSmallInt(exp, n) && n >= 2 && n <= 16) {
                // acc stays expanded after every step, so only the new factor is distributed
                // (previously the whole accumulator was re-expanded on each multiplication).
                ExprPtr acc = distributeExpanded(Expr::makeInt(1), base, ctx);
                ExprPtr baseExpanded = acc;
                for (long k = 1; k < n; ++k) {
                    acc = distributeExpanded(acc, baseExpanded, ctx);
                }
                return acc;
            }
            return simplify(powExpr(base, exp), ctx);
        }
        default:
            return simplify(e, ctx);
    }
}

ExprPtr factorExpr(const ExprPtr& e, const EvalContext& ctx) {
    std::set<std::string> fv;
    collectFreeVars(e, fv);
    if (fv.size() == 1) {
        const std::string& var = *fv.begin();
        PolyQ p;
        if (exprToPolyQ(e, var, p)) {
            return factorPolyQ(p, var);
        }
        PolyQ num, den;
        if (exprToRatFuncQ(e, var, num, den)) {
            ExprPtr fNum = factorPolyQ(num, var);
            ExprPtr fDen = factorPolyQ(den, var);
            if (den.degree() == 0 && den.c[0] == 1) return fNum;
            return divExpr(fNum, fDen);
        }
    }
    return e;
}

bool extractComplexParts(const ExprPtr& e, double& re, double& im) {
    re = 0.0;
    im = 0.0;
    if (!e) return false;
    std::set<std::string> fv;
    collectFreeVars(e, fv);
    if (!fv.empty()) return false;
    EvalContext ctx;
    std::complex<double> z;
    if (!evalComplex(e, ctx, z)) return false;
    re = z.real();
    im = z.imag();
    return true;
}

} // namespace scalar
