#include "poly.hpp"
#include "cancel.hpp"
#include "simplify.hpp"

#include <Eigen/Dense>
#include <Eigen/Eigenvalues>
#include <algorithm>
#include <climits>
#include <cmath>
#include <numeric>

namespace scalar {

void PolyQ::trim() {
    while (!c.empty() && c.back() == 0) c.pop_back();
}

int PolyQ::degree() const {
    return static_cast<int>(c.size()) - 1;
}

PolyQ PolyQ::constant(const mpq_class& v) {
    PolyQ p;
    if (v != 0) p.c.push_back(v);
    return p;
}

PolyQ PolyQ::varX() {
    PolyQ p;
    p.c = {mpq_class(0), mpq_class(1)};
    return p;
}

PolyQ PolyQ::operator+(const PolyQ& o) const {
    PolyQ r;
    size_t n = std::max(c.size(), o.c.size());
    r.c.resize(n, mpq_class(0));
    for (size_t i = 0; i < c.size(); ++i) r.c[i] += c[i];
    for (size_t i = 0; i < o.c.size(); ++i) r.c[i] += o.c[i];
    r.trim();
    return r;
}

PolyQ PolyQ::operator-(const PolyQ& o) const {
    PolyQ r;
    size_t n = std::max(c.size(), o.c.size());
    r.c.resize(n, mpq_class(0));
    for (size_t i = 0; i < c.size(); ++i) r.c[i] += c[i];
    for (size_t i = 0; i < o.c.size(); ++i) r.c[i] -= o.c[i];
    r.trim();
    return r;
}

PolyQ PolyQ::operator-() const {
    PolyQ r = *this;
    for (auto& v : r.c) v = -v;
    return r;
}

PolyQ PolyQ::operator*(const PolyQ& o) const {
    if (isZero() || o.isZero()) return zero();
    PolyQ r;
    r.c.resize(c.size() + o.c.size() - 1, mpq_class(0));
    for (size_t i = 0; i < c.size(); ++i) {
        if (c[i] == 0) continue;
        for (size_t j = 0; j < o.c.size(); ++j) {
            if (o.c[j] == 0) continue;
            r.c[i + j] += c[i] * o.c[j];
        }
    }
    r.trim();
    return r;
}

PolyQ PolyQ::operator*(const mpq_class& s) const {
    if (s == 0 || isZero()) return zero();
    PolyQ r = *this;
    for (auto& v : r.c) v *= s;
    r.trim();
    return r;
}

void PolyQ::divmod(const PolyQ& a, const PolyQ& b, PolyQ& q, PolyQ& r) {
    if (b.isZero()) throw std::runtime_error("Polynomial division by zero");
    q = zero();
    r = a;
    int db = b.degree();
    mpq_class lb = b.leading();
    while (!r.isZero() && r.degree() >= db) {
        int shift = r.degree() - db;
        mpq_class factor = r.leading() / lb;
        if (static_cast<int>(q.c.size()) <= shift) q.c.resize(shift + 1, mpq_class(0));
        q.c[shift] += factor;
        for (int i = 0; i <= db; ++i) {
            r.c[i + shift] -= factor * b.c[i];
        }
        r.trim();
    }
    q.trim();
}

PolyQ PolyQ::gcd(PolyQ a, PolyQ b) {
    a.trim();
    b.trim();
    while (!b.isZero()) {
        PolyQ q, r;
        divmod(a, b, q, r);
        a = std::move(b);
        b = std::move(r);
    }
    if (!a.isZero()) {
        mpq_class invLead = mpq_class(1) / a.leading();
        a = a * invLead;
    }
    return a;
}

PolyQ PolyQ::deriv() const {
    if (degree() <= 0) return zero();
    PolyQ d;
    d.c.resize(c.size() - 1);
    for (size_t i = 1; i < c.size(); ++i) {
        d.c[i - 1] = c[i] * mpq_class(static_cast<long>(i));
    }
    d.trim();
    return d;
}

mpq_class PolyQ::eval(const mpq_class& x) const {
    mpq_class acc(0);
    for (int i = degree(); i >= 0; --i) {
        acc = acc * x + c[i];
    }
    return acc;
}

std::vector<double> PolyQ::toDoubleCoeffs() const {
    std::vector<double> out(c.size());
    for (size_t i = 0; i < c.size(); ++i) out[i] = c[i].get_d();
    return out;
}

// --- PolyD ---

void PolyD::trim(double eps) {
    double maxAbs = 0.0;
    for (double v : c) maxAbs = std::max(maxAbs, std::abs(v));
    double thresh = std::max(eps, eps * maxAbs);
    while (!c.empty() && std::abs(c.back()) <= thresh) c.pop_back();
}

int PolyD::degree() const {
    return static_cast<int>(c.size()) - 1;
}

PolyD PolyD::operator+(const PolyD& o) const {
    PolyD r;
    r.c.resize(std::max(c.size(), o.c.size()), 0.0);
    for (size_t i = 0; i < c.size(); ++i) r.c[i] += c[i];
    for (size_t i = 0; i < o.c.size(); ++i) r.c[i] += o.c[i];
    r.trim();
    return r;
}

PolyD PolyD::operator-(const PolyD& o) const {
    PolyD r;
    r.c.resize(std::max(c.size(), o.c.size()), 0.0);
    for (size_t i = 0; i < c.size(); ++i) r.c[i] += c[i];
    for (size_t i = 0; i < o.c.size(); ++i) r.c[i] -= o.c[i];
    r.trim();
    return r;
}

PolyD PolyD::operator*(const PolyD& o) const {
    if (isZero() || o.isZero()) return {};
    PolyD r;
    r.c.resize(c.size() + o.c.size() - 1, 0.0);
    for (size_t i = 0; i < c.size(); ++i) {
        for (size_t j = 0; j < o.c.size(); ++j) {
            r.c[i + j] += c[i] * o.c[j];
        }
    }
    r.trim();
    return r;
}

std::complex<double> PolyD::eval(std::complex<double> z) const {
    std::complex<double> acc(0.0, 0.0);
    for (int i = degree(); i >= 0; --i) {
        acc = acc * z + c[i];
    }
    return acc;
}

// --- Conversions ---

bool exprToPolyQ(const ExprPtr& e, const std::string& var, PolyQ& out) {
    if (!e) return false;
    switch (e->kind) {
        case ExprKind::Rational:
            out = PolyQ::constant(e->rat);
            return true;
        case ExprKind::Symbol:
            if (e->name == var) { out = PolyQ::varX(); return true; }
            return false;
        case ExprKind::Add: {
            out = PolyQ::zero();
            for (const auto& a : e->args) {
                PolyQ t;
                if (!exprToPolyQ(a, var, t)) return false;
                out = out + t;
            }
            return true;
        }
        case ExprKind::Mul: {
            out = PolyQ::constant(mpq_class(1));
            for (const auto& a : e->args) {
                PolyQ t;
                if (!exprToPolyQ(a, var, t)) return false;
                out = out * t;
            }
            return true;
        }
        case ExprKind::Pow: {
            if (!e->args[1]->isInteger()) return false;
            if (!e->args[1]->rat.get_num().fits_slong_p()) return false;
            long exp = e->args[1]->rat.get_num().get_si();
            if (exp < 0 || exp > 64) return false;
            PolyQ base;
            if (!exprToPolyQ(e->args[0], var, base)) return false;
            out = PolyQ::constant(mpq_class(1));
            for (long i = 0; i < exp; ++i) out = out * base;
            return true;
        }
        default:
            return false;
    }
}

bool exprToRatFuncQ(const ExprPtr& e, const std::string& var, PolyQ& num, PolyQ& den) {
    if (!e) return false;
    switch (e->kind) {
        case ExprKind::Rational:
            num = PolyQ::constant(e->rat);
            den = PolyQ::constant(mpq_class(1));
            return true;
        case ExprKind::Symbol:
            if (e->name == var) {
                num = PolyQ::varX();
                den = PolyQ::constant(mpq_class(1));
                return true;
            }
            return false;
        case ExprKind::Add: {
            num = PolyQ::zero();
            den = PolyQ::constant(mpq_class(1));
            for (const auto& a : e->args) {
                PolyQ tn, td;
                if (!exprToRatFuncQ(a, var, tn, td)) return false;
                num = num * td + tn * den;
                den = den * td;
            }
            break;
        }
        case ExprKind::Mul: {
            num = PolyQ::constant(mpq_class(1));
            den = PolyQ::constant(mpq_class(1));
            for (const auto& a : e->args) {
                PolyQ tn, td;
                if (!exprToRatFuncQ(a, var, tn, td)) return false;
                num = num * tn;
                den = den * td;
            }
            break;
        }
        case ExprKind::Pow: {
            if (!e->args[1]->isInteger() || !e->args[1]->rat.get_num().fits_slong_p()) return false;
            long exp = e->args[1]->rat.get_num().get_si();
            if (exp == LONG_MIN || exp > 32 || exp < -32) return false;
            PolyQ bn, bd;
            if (!exprToRatFuncQ(e->args[0], var, bn, bd)) return false;
            if (exp < 0) {
                std::swap(bn, bd);
                exp = -exp;
            }
            num = PolyQ::constant(mpq_class(1));
            den = PolyQ::constant(mpq_class(1));
            for (long i = 0; i < exp; ++i) {
                num = num * bn;
                den = den * bd;
            }
            break;
        }
        case ExprKind::Func: {
            if (e->name == "parallel" && e->args.size() == 2) {
                PolyQ an, ad, bn, bd;
                if (!exprToRatFuncQ(e->args[0], var, an, ad) ||
                    !exprToRatFuncQ(e->args[1], var, bn, bd)) return false;
                // (an/ad * bn/bd) / (an/ad + bn/bd) = (an*bn) / (an*bd + bn*ad)
                num = an * bn;
                den = an * bd + bn * ad;
                break;
            }
            return false;
        }
        default:
            return false;
    }
    if (den.isZero()) return false;
    PolyQ g = PolyQ::gcd(num, den);
    if (g.degree() > 0) {
        PolyQ qn, rn, qd, rd;
        PolyQ::divmod(num, g, qn, rn);
        PolyQ::divmod(den, g, qd, rd);
        num = qn;
        den = qd;
    }
    // Normalize denominator leading coeff to 1
    if (!den.isZero()) {
        mpq_class invL = mpq_class(1) / den.leading();
        num = num * invL;
        den = den * invL;
    }
    return true;
}

bool exprToRatFuncD(const ExprPtr& e, const std::string& var, const EvalContext& ctx,
                    PolyD& num, PolyD& den) {
    // First try exact rational function
    PolyQ nq, dq;
    if (exprToRatFuncQ(e, var, nq, dq)) {
        num.c = nq.toDoubleCoeffs();
        den.c = dq.toDoubleCoeffs();
        num.trim();
        den.trim();
        return !den.isZero();
    }
    // Fallback: recursive double rational function (allows pi, Real, constant funcs)
    if (!e) return false;
    if (!dependsOn(e, var)) {
        std::complex<double> val;
        if (!evalComplex(e, ctx, val) || std::abs(val.imag()) > 1e-12) return false;
        num.c = (std::abs(val.real()) > 1e-15) ? std::vector<double>{val.real()} : std::vector<double>{};
        den.c = {1.0};
        return true;
    }
    switch (e->kind) {
        case ExprKind::Symbol:
            if (e->name == var) {
                num.c = {0.0, 1.0};
                den.c = {1.0};
                return true;
            }
            return false;
        case ExprKind::Add: {
            num.c = {};
            den.c = {1.0};
            for (const auto& a : e->args) {
                PolyD tn, td;
                if (!exprToRatFuncD(a, var, ctx, tn, td)) return false;
                num = num * td + tn * den;
                den = den * td;
            }
            return !den.isZero();
        }
        case ExprKind::Mul: {
            num.c = {1.0};
            den.c = {1.0};
            for (const auto& a : e->args) {
                PolyD tn, td;
                if (!exprToRatFuncD(a, var, ctx, tn, td)) return false;
                num = num * tn;
                den = den * td;
            }
            return !den.isZero();
        }
        case ExprKind::Pow: {
            std::complex<double> pval;
            if (!evalComplex(e->args[1], ctx, pval) || std::abs(pval.imag()) > 1e-12) return false;
            double rd = std::round(pval.real());
            if (std::abs(pval.real() - rd) > 1e-12 || std::abs(rd) > 32) return false;
            int exp = static_cast<int>(rd);
            PolyD bn, bd;
            if (!exprToRatFuncD(e->args[0], var, ctx, bn, bd)) return false;
            if (exp < 0) { std::swap(bn, bd); exp = -exp; }
            num.c = {1.0};
            den.c = {1.0};
            for (int i = 0; i < exp; ++i) {
                num = num * bn;
                den = den * bd;
            }
            return !den.isZero();
        }
        case ExprKind::Func: {
            if (e->name == "parallel" && e->args.size() == 2) {
                PolyD an, ad, bn, bd;
                if (!exprToRatFuncD(e->args[0], var, ctx, an, ad) ||
                    !exprToRatFuncD(e->args[1], var, ctx, bn, bd)) return false;
                num = an * bn;
                den = an * bd + bn * ad;
                return !den.isZero();
            }
            return false;
        }
        default:
            return false;
    }
}

ExprPtr polyQToExpr(const PolyQ& p, const std::string& var) {
    if (p.isZero()) return Expr::makeInt(0);
    std::vector<ExprPtr> terms;
    ExprPtr x = Expr::makeSym(var);
    for (int i = p.degree(); i >= 0; --i) {
        if (p.c[i] == 0) continue;
        ExprPtr c = Expr::makeRat(p.c[i]);
        if (i == 0) {
            terms.push_back(c);
        } else {
            ExprPtr xpow = (i == 1) ? x : Expr::makePow(x, Expr::makeInt(i));
            if (p.c[i] == 1) terms.push_back(xpow);
            else terms.push_back(Expr::makeMul({c, xpow}));
        }
    }
    if (terms.empty()) return Expr::makeInt(0);
    if (terms.size() == 1) return terms[0];
    return Expr::makeAdd(std::move(terms));
}

// --- Factoring over Q ---

static std::vector<long> divisorsOf(long n) {
    if (n == LONG_MIN) return {1};
    n = std::abs(n);
    if (n == 0) return {1};
    std::vector<long> divs;
    for (long d = 1; d <= n / d; ++d) {
        if (n % d == 0) {
            divs.push_back(d);
            if (d != n / d) divs.push_back(n / d);
        }
    }
    std::sort(divs.begin(), divs.end());
    return divs;
}

ExprPtr factorPolyQ(const PolyQ& orig, const std::string& var) {
    PolyQ p = orig;
    p.trim();
    if (p.degree() <= 0) return polyQToExpr(p, var);

    // Clear denominators -> integer polynomial
    mpz_class lcmDen(1);
    for (const auto& q : p.c) {
        mpz_lcm(lcmDen.get_mpz_t(), lcmDen.get_mpz_t(), q.get_den().get_mpz_t());
    }
    PolyQ intP = p * mpq_class(lcmDen);

    // Extract GCD of integer numerators
    mpz_class gcdNum(0);
    for (const auto& q : intP.c) {
        mpz_class a = abs(q.get_num());
        if (gcdNum == 0) gcdNum = a;
        else mpz_gcd(gcdNum.get_mpz_t(), gcdNum.get_mpz_t(), a.get_mpz_t());
    }
    if (gcdNum == 0) gcdNum = 1;
    mpq_class content(gcdNum, lcmDen);
    if (intP.leading() < 0) content = -content;
    PolyQ prim = p * (mpq_class(1) / content);

    std::vector<ExprPtr> factors;
    if (content != 1) factors.push_back(Expr::makeRat(content));

    // Factor out x^k
    int xPow = 0;
    while (xPow < static_cast<int>(prim.c.size()) && prim.c[xPow] == 0) ++xPow;
    if (xPow > 0) {
        prim.c.erase(prim.c.begin(), prim.c.begin() + xPow);
        ExprPtr x = Expr::makeSym(var);
        factors.push_back(xPow == 1 ? x : Expr::makePow(x, Expr::makeInt(xPow)));
    }

    // Rational Root Theorem to extract all linear factors (q*x - p)
    std::map<std::pair<long, long>, int> linFactors; // (q, -p) -> multiplicity for q*x + (-p)
    bool found = true;
    while (found && prim.degree() >= 1) {
        found = false;
        // Make prim integer primitive again
        mpz_class lcmD(1);
        for (const auto& q : prim.c) mpz_lcm(lcmD.get_mpz_t(), lcmD.get_mpz_t(), q.get_den().get_mpz_t());
        prim = prim * mpq_class(lcmD);
        // Check if leading & constant fit in long
        if (!prim.c[0].get_num().fits_slong_p() || !prim.leading().get_num().fits_slong_p()) break;
        long a0Raw = prim.c[0].get_num().get_si();
        long anRaw = prim.leading().get_num().get_si();
        if (a0Raw == LONG_MIN || anRaw == LONG_MIN) break;
        long a0 = std::abs(a0Raw);
        long an = std::abs(anRaw);
        if (a0 > 100000 || an > 100000) break;

        auto pDivs = divisorsOf(a0);
        auto qDivs = divisorsOf(an);

        for (long qd : qDivs) {
            checkCancel();
            for (long pd : pDivs) {
                if (std::gcd(pd, qd) != 1) continue;
                for (int sign : {1, -1}) {
                    mpq_class root(sign * pd, qd);
                    if (prim.eval(root) == 0) {
                        // Divide prim by (qd * x - sign * pd)
                        PolyQ lin;
                        lin.c = {mpq_class(-sign * pd), mpq_class(qd)};
                        PolyQ quo, rem;
                        PolyQ::divmod(prim, lin, quo, rem);
                        if (rem.isZero()) {
                            prim = quo;
                            linFactors[{qd, -sign * pd}]++;
                            found = true;
                            break;
                        }
                    }
                }
                if (found) break;
            }
            if (found) break;
        }
    }

    ExprPtr x = Expr::makeSym(var);
    for (const auto& kv : linFactors) {
        long qd = kv.first.first;
        long c0 = kv.first.second;
        int mult = kv.second;
        ExprPtr termX = (qd == 1) ? x : Expr::makeMul({Expr::makeInt(qd), x});
        ExprPtr fac = Expr::makeAdd({termX, Expr::makeInt(c0)});
        factors.push_back(mult == 1 ? fac : Expr::makePow(fac, Expr::makeInt(mult)));
    }

    if (prim.degree() >= 1) {
        factors.push_back(polyQToExpr(prim, var));
    } else if (!prim.isZero() && prim.c[0] != 1) {
        // Absorb remaining constant into content
        if (!factors.empty() && factors[0]->kind == ExprKind::Rational) {
            factors[0] = Expr::makeRat(factors[0]->rat * prim.c[0]);
            if (factors[0]->isOne()) factors.erase(factors.begin());
        } else {
            factors.insert(factors.begin(), Expr::makeRat(prim.c[0]));
        }
    }

    if (factors.empty()) return Expr::makeInt(1);
    if (factors.size() == 1) return factors[0];
    return Expr::makeMul(std::move(factors));
}

// --- Complex roots via Eigen Companion Matrix ---

std::vector<std::complex<double>> polyRootsD(const PolyD& orig) {
    PolyD p = orig;
    p.trim();
    int n = p.degree();
    std::vector<std::complex<double>> roots;
    if (n <= 0) return roots;

    // Strip zero roots
    int zeroMult = 0;
    while (zeroMult < n && std::abs(p.c[zeroMult]) < 1e-15) {
        roots.emplace_back(0.0, 0.0);
        ++zeroMult;
    }
    if (zeroMult > 0) {
        p.c.erase(p.c.begin(), p.c.begin() + zeroMult);
        n = p.degree();
    }
    if (n == 0) return roots;

    if (n == 1) {
        roots.emplace_back(-p.c[0] / p.c[1], 0.0);
        return roots;
    }
    if (n == 2) {
        double a = p.c[2], b = p.c[1], c = p.c[0];
        double disc = b * b - 4.0 * a * c;
        if (disc >= 0.0) {
            double s = std::sqrt(disc);
            roots.emplace_back((-b + s) / (2.0 * a), 0.0);
            roots.emplace_back((-b - s) / (2.0 * a), 0.0);
        } else {
            double s = std::sqrt(-disc);
            roots.emplace_back(-b / (2.0 * a), s / (2.0 * a));
            roots.emplace_back(-b / (2.0 * a), -s / (2.0 * a));
        }
        return roots;
    }

    // Companion matrix (n x n)
    Eigen::MatrixXd C = Eigen::MatrixXd::Zero(n, n);
    for (int i = 1; i < n; ++i) C(i, i - 1) = 1.0;
    double lead = p.c[n];
    for (int i = 0; i < n; ++i) C(i, n - 1) = -p.c[i] / lead;

    Eigen::EigenSolver<Eigen::MatrixXd> solver(C, false);
    auto evals = solver.eigenvalues();
    for (int i = 0; i < n; ++i) {
        std::complex<double> r = evals[i];
        if (std::abs(r.imag()) < 1e-10) r = {r.real(), 0.0};
        if (std::abs(r.real()) < 1e-12) r = {0.0, r.imag()};
        roots.push_back(r);
    }

    // Sort roots with a strict weak ordering: real part desc, then imag part desc
    std::sort(roots.begin(), roots.end(), [](const auto& a, const auto& b) {
        if (a.real() != b.real()) return a.real() > b.real();
        return a.imag() > b.imag();
    });
    return roots;
}

std::vector<std::complex<double>> polyRootsQ(const PolyQ& p) {
    PolyD d;
    d.c = p.toDoubleCoeffs();
    return polyRootsD(d);
}

// --- Partial Fractions ---

static void divmodD(const PolyD& a, const PolyD& b, PolyD& q, PolyD& r) {
    q.c.clear();
    r = a;
    r.trim();
    int db = b.degree();
    if (db < 0) return;
    double lb = b.c[db];
    if (lb == 0.0) return;
    while (!r.isZero() && r.degree() >= db) {
        int shift = r.degree() - db;
        double fac = r.c.back() / lb;
        if (static_cast<int>(q.c.size()) <= shift) q.c.resize(shift + 1, 0.0);
        q.c[shift] += fac;
        for (int i = 0; i <= db; ++i) r.c[i + shift] -= fac * b.c[i];
        r.trim();
    }
    q.trim();
}

static ExprPtr doubleToCleanExpr(double v) {
    if (!std::isfinite(v)) return Expr::makeReal(v);
    if (std::abs(v) < 1e-10) return Expr::makeInt(0);
    // Check if close to a small rational p/q (q <= 1000)
    for (long q = 1; q <= 1000; ++q) {
        double p = std::round(v * q);
        if (std::abs(p) <= 1e15 && std::abs(v - p / q) < 1e-9 * std::max(1.0, std::abs(v))) {
            return Expr::makeRat(static_cast<long>(p), q);
        }
    }
    return Expr::makeReal(v);
}

PartFracResult computePartialFractions(const PolyD& numIn, const PolyD& denIn) {
    PartFracResult res;
    PolyD num = numIn, den = denIn;
    num.trim();
    den.trim();
    if (den.isZero()) return res;
    if (den.degree() == 0) {
        res.quotient = num;
        for (auto& v : res.quotient.c) v /= den.c[0];
        res.ok = true;
        return res;
    }

    // Normalize denominator leading coeff to 1
    double lead = den.c.back();
    for (auto& v : num.c) v /= lead;
    for (auto& v : den.c) v /= lead;

    PolyD rem;
    divmodD(num, den, res.quotient, rem);
    if (rem.isZero()) {
        res.ok = true;
        return res;
    }

    // Find roots of denominator and group into real roots (with mult) & complex conjugate pairs (with mult)
    auto roots = polyRootsD(den);
    int n = den.degree();

    struct Factor {
        bool isQuad;
        double r; // root or real part
        double b; // imag part (>0)
        int mult;
    };
    std::vector<Factor> factors;
    std::vector<bool> used(roots.size(), false);
    const double tol = 1e-5;

    for (size_t i = 0; i < roots.size(); ++i) {
        if (used[i]) continue;
        used[i] = true;
        if (std::abs(roots[i].imag()) < tol) {
            double r = roots[i].real();
            int mult = 1;
            for (size_t j = i + 1; j < roots.size(); ++j) {
                if (!used[j] && std::abs(roots[j].imag()) < tol && std::abs(roots[j].real() - r) < tol) {
                    used[j] = true;
                    r = (r * mult + roots[j].real()) / (mult + 1);
                    ++mult;
                }
            }
            factors.push_back({false, r, 0.0, mult});
        } else {
            double a = roots[i].real();
            double b = std::abs(roots[i].imag());
            // Consume conjugate
            for (size_t j = i + 1; j < roots.size(); ++j) {
                if (!used[j] && std::abs(roots[j].real() - a) < tol &&
                    std::abs(roots[j].imag() + roots[i].imag()) < tol) {
                    used[j] = true;
                    break;
                }
            }
            int mult = 1;
            for (size_t j = i + 1; j < roots.size(); ++j) {
                if (!used[j] && std::abs(roots[j].real() - a) < tol &&
                    std::abs(std::abs(roots[j].imag()) - b) < tol) {
                    used[j] = true;
                    // also consume its conjugate
                    for (size_t k = j + 1; k < roots.size(); ++k) {
                        if (!used[k] && std::abs(roots[k].real() - a) < tol &&
                            std::abs(roots[k].imag() + roots[j].imag()) < tol) {
                            used[k] = true;
                            break;
                        }
                    }
                    ++mult;
                }
            }
            factors.push_back({true, a, b, mult});
        }
    }

    // Build basis polynomials for unknown coefficients: total unknowns = n
    std::vector<PolyD> basis;
    std::vector<PartFracTerm> templates;

    // Helper: compute den / factor_poly
    auto makeLin = [](double r) { PolyD p; p.c = {-r, 1.0}; return p; };
    auto makeQuad = [](double a, double b) { PolyD p; p.c = {a * a + b * b, -2.0 * a, 1.0}; return p; };
    auto polyPow = [](const PolyD& base, int k) {
        PolyD acc; acc.c = {1.0};
        for (int i = 0; i < k; ++i) acc = acc * base;
        return acc;
    };

    for (size_t fi = 0; fi < factors.size(); ++fi) {
        // Product of all OTHER factors
        PolyD other; other.c = {1.0};
        for (size_t fj = 0; fj < factors.size(); ++fj) {
            if (fi == fj) continue;
            PolyD fp = factors[fj].isQuad ? makeQuad(factors[fj].r, factors[fj].b) : makeLin(factors[fj].r);
            other = other * polyPow(fp, factors[fj].mult);
        }
        const auto& f = factors[fi];
        PolyD fp = f.isQuad ? makeQuad(f.r, f.b) : makeLin(f.r);
        for (int k = 1; k <= f.mult; ++k) {
            PolyD multPoly = other * polyPow(fp, f.mult - k);
            if (!f.isQuad) {
                basis.push_back(multPoly);
                PartFracTerm t;
                t.isQuadratic = false;
                t.r = f.r;
                t.power = k;
                templates.push_back(t);
            } else {
                // (A*x + B) -> two basis vectors: x * multPoly and 1 * multPoly
                PolyD xPoly; xPoly.c = {0.0, 1.0};
                basis.push_back(xPoly * multPoly);
                basis.push_back(multPoly);
                PartFracTerm t;
                t.isQuadratic = true;
                t.r = f.r;
                t.b = f.b;
                t.power = k;
                templates.push_back(t);
            }
        }
    }

    if (static_cast<int>(basis.size()) != n) return res;

    Eigen::MatrixXd M = Eigen::MatrixXd::Zero(n, n);
    Eigen::VectorXd rhs = Eigen::VectorXd::Zero(n);
    for (int col = 0; col < n; ++col) {
        for (int row = 0; row <= basis[col].degree() && row < n; ++row) {
            M(row, col) = basis[col].c[row];
        }
    }
    for (int row = 0; row <= rem.degree() && row < n; ++row) {
        rhs(row) = rem.c[row];
    }

    Eigen::VectorXd sol = M.fullPivLu().solve(rhs);
    if ((M * sol - rhs).norm() > 1e-4 * std::max(1.0, rhs.norm())) {
        return res;
    }

    int idx = 0;
    for (auto t : templates) {
        if (!t.isQuadratic) {
            t.A = sol(idx++);
            if (std::abs(t.A) > 1e-9) res.terms.push_back(t);
        } else {
            t.A = sol(idx++);
            t.B = sol(idx++);
            if (std::abs(t.A) > 1e-9 || std::abs(t.B) > 1e-9) res.terms.push_back(t);
        }
    }
    res.ok = true;
    return res;
}

ExprPtr partFracToExpr(const PartFracResult& pf, const std::string& var) {
    std::vector<ExprPtr> sumTerms;
    ExprPtr x = Expr::makeSym(var);

    // Quotient polynomial
    for (int i = pf.quotient.degree(); i >= 0; --i) {
        if (std::abs(pf.quotient.c[i]) < 1e-10) continue;
        ExprPtr c = doubleToCleanExpr(pf.quotient.c[i]);
        if (i == 0) sumTerms.push_back(c);
        else {
            ExprPtr xp = (i == 1) ? x : Expr::makePow(x, Expr::makeInt(i));
            sumTerms.push_back(mul(c, xp));
        }
    }

    for (const auto& t : pf.terms) {
        if (!t.isQuadratic) {
            ExprPtr num = doubleToCleanExpr(t.A);
            ExprPtr lin = (std::abs(t.r) < 1e-10) ? x : sub(x, doubleToCleanExpr(t.r));
            ExprPtr den = (t.power == 1) ? lin : Expr::makePow(lin, Expr::makeInt(t.power));
            sumTerms.push_back(divExpr(num, den));
        } else {
            ExprPtr num;
            if (std::abs(t.A) > 1e-10 && std::abs(t.B) > 1e-10) {
                num = add(mul(doubleToCleanExpr(t.A), x), doubleToCleanExpr(t.B));
            } else if (std::abs(t.A) > 1e-10) {
                num = mul(doubleToCleanExpr(t.A), x);
            } else {
                num = doubleToCleanExpr(t.B);
            }
            // x^2 - 2*a*x + (a^2 + b^2)
            double c1 = -2.0 * t.r;
            double c0 = t.r * t.r + t.b * t.b;
            std::vector<ExprPtr> qTerms = {Expr::makePow(x, Expr::makeInt(2))};
            if (std::abs(c1) > 1e-10) qTerms.push_back(mul(doubleToCleanExpr(c1), x));
            if (std::abs(c0) > 1e-10) qTerms.push_back(doubleToCleanExpr(c0));
            ExprPtr quad = (qTerms.size() == 1) ? qTerms[0] : Expr::makeAdd(std::move(qTerms));
            ExprPtr den = (t.power == 1) ? quad : Expr::makePow(quad, Expr::makeInt(t.power));
            sumTerms.push_back(divExpr(num, den));
        }
    }

    if (sumTerms.empty()) return Expr::makeInt(0);
    if (sumTerms.size() == 1) return sumTerms[0];
    return Expr::makeAdd(std::move(sumTerms));
}

ExprPtr partialFractionsExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx) {
    PolyD num, den;
    if (!exprToRatFuncD(e, var, ctx, num, den)) return e;
    auto pf = computePartialFractions(num, den);
    if (!pf.ok) return e;
    return simplify(partFracToExpr(pf, var), ctx);
}

} // namespace scalar
