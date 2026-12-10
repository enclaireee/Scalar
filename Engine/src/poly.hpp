#pragma once

#include "ast.hpp"
#include <complex>
#include <gmpxx.h>
#include <string>
#include <vector>

namespace scalar {

// Exact univariate polynomial over Q: sum_{i=0}^{deg} c[i] * x^i
struct PolyQ {
    std::vector<mpq_class> c;

    void trim();
    int degree() const; // -1 for zero polynomial
    bool isZero() const { return degree() < 0; }
    mpq_class leading() const { return isZero() ? mpq_class(0) : c.back(); }

    static PolyQ zero() { return {}; }
    static PolyQ constant(const mpq_class& v);
    static PolyQ varX();

    PolyQ operator+(const PolyQ& o) const;
    PolyQ operator-(const PolyQ& o) const;
    PolyQ operator-() const;
    PolyQ operator*(const PolyQ& o) const;
    PolyQ operator*(const mpq_class& s) const;

    static void divmod(const PolyQ& a, const PolyQ& b, PolyQ& q, PolyQ& r);
    static PolyQ gcd(PolyQ a, PolyQ b);
    PolyQ deriv() const;
    mpq_class eval(const mpq_class& x) const;
    std::vector<double> toDoubleCoeffs() const;
};

// Double-precision univariate polynomial for numeric roots & transfer functions
struct PolyD {
    std::vector<double> c;
    void trim(double eps = 1e-13);
    int degree() const;
    bool isZero() const { return degree() < 0; }
    PolyD operator+(const PolyD& o) const;
    PolyD operator-(const PolyD& o) const;
    PolyD operator*(const PolyD& o) const;
    std::complex<double> eval(std::complex<double> z) const;
};

// Conversion between Expr and PolyQ / rational functions
bool exprToPolyQ(const ExprPtr& e, const std::string& var, PolyQ& out);
bool exprToRatFuncQ(const ExprPtr& e, const std::string& var, PolyQ& num, PolyQ& den);
bool exprToRatFuncD(const ExprPtr& e, const std::string& var, const EvalContext& ctx,
                    PolyD& num, PolyD& den);

ExprPtr polyQToExpr(const PolyQ& p, const std::string& var);

// Factoring over Q (rational roots, content, quadratics)
ExprPtr factorPolyQ(const PolyQ& p, const std::string& var);

// Complex roots of polynomial via Eigen companion matrix
std::vector<std::complex<double>> polyRootsD(const PolyD& p);
std::vector<std::complex<double>> polyRootsQ(const PolyQ& p);

// Partial fraction term representation (also used by ilaplace!)
struct PartFracTerm {
    bool isQuadratic = false; // false: A / (x - r)^power; true: (A*x + B) / ((x - a)^2 + b^2)^power
    double A = 0.0;
    double B = 0.0;
    double r = 0.0; // real root (or 'a' for quadratic)
    double b = 0.0; // imag part (>0) for quadratic
    int power = 1;
};

struct PartFracResult {
    PolyD quotient;
    std::vector<PartFracTerm> terms;
    bool ok = false;
};

PartFracResult computePartialFractions(const PolyD& num, const PolyD& den);
ExprPtr partFracToExpr(const PartFracResult& pf, const std::string& var);
ExprPtr partialFractionsExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx);

} // namespace scalar
