#pragma once

#include "cancel.hpp"

#include <cmath>
#include <complex>
#include <cstdint>
#include <gmpxx.h>
#include <map>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

namespace scalar {

struct Expr;
using ExprPtr = std::shared_ptr<const Expr>;

enum class ExprKind {
    Rational, // exact mpq_class (covers integers when den == 1)
    Real,     // floating-point double
    Symbol,   // variable or constant (pi, e, i, inf, x, s, ...)
    Add,      // sum of >= 2 terms
    Mul,      // product of >= 2 factors
    Pow,      // base ^ exp
    Func,     // named function call f(arg0, arg1, ...)
    Equation, // lhs = rhs
    Matrix,   // 2D grid of ExprPtr
    List      // ordered list of ExprPtr (solutions, vectors, ...)
};

struct UserFuncDef {
    std::vector<std::string> params;
    ExprPtr body;
};

struct EvalContext {
    std::map<std::string, ExprPtr> vars;
    std::map<std::string, UserFuncDef> funcs;
    bool degMode = false;      // false = rad, true = deg
    std::string imagUnit = "j"; // "j" or "i"
    int precision = 10;
    bool autoNumericFallback = true;
};

struct Expr {
    ExprKind kind;
    mpq_class rat;
    double realVal = 0.0;
    std::string name; // Symbol or Func name
    std::vector<ExprPtr> args;
    size_t rows = 0;
    size_t cols = 0;

    // Lazily computed structural hash (0 = not yet computed). Nodes are immutable once shared,
    // so caching is safe; equal expressions (exprCompare == 0) always share the same hash.
    mutable size_t hashCache = 0;
    size_t hash() const;

    static ExprPtr makeInt(int64_t v);
    static ExprPtr makeMPZ(const mpz_class& v);
    static ExprPtr makeRat(const mpq_class& q);
    static ExprPtr makeRat(int64_t num, int64_t den);
    static ExprPtr makeReal(double d);
    static ExprPtr makeSym(const std::string& name);
    static ExprPtr makeAdd(std::vector<ExprPtr> terms);
    static ExprPtr makeMul(std::vector<ExprPtr> factors);
    static ExprPtr makePow(ExprPtr base, ExprPtr exp);
    static ExprPtr makeFunc(const std::string& name, std::vector<ExprPtr> args);
    static ExprPtr makeEq(ExprPtr lhs, ExprPtr rhs);
    static ExprPtr makeMatrix(size_t rows, size_t cols, std::vector<ExprPtr> elems);
    static ExprPtr makeList(std::vector<ExprPtr> elems);

    bool isZero() const;
    bool isOne() const;
    bool isNegOne() const;
    bool isInteger() const;
    bool isNumber() const; // Rational or Real
    bool isImagUnit() const; // Symbol("i")
    double toDouble() const;
};

// Convenience builders
inline ExprPtr neg(const ExprPtr& e) { return Expr::makeMul({Expr::makeInt(-1), e}); }
inline ExprPtr add(const ExprPtr& a, const ExprPtr& b) { return Expr::makeAdd({a, b}); }
inline ExprPtr sub(const ExprPtr& a, const ExprPtr& b) { return Expr::makeAdd({a, neg(b)}); }
inline ExprPtr mul(const ExprPtr& a, const ExprPtr& b) { return Expr::makeMul({a, b}); }
inline ExprPtr divExpr(const ExprPtr& a, const ExprPtr& b) { return Expr::makeMul({a, Expr::makePow(b, Expr::makeInt(-1))}); }
inline ExprPtr powExpr(const ExprPtr& a, const ExprPtr& b) { return Expr::makePow(a, b); }

// Structural comparison (canonical ordering) and equality
int exprCompare(const ExprPtr& a, const ExprPtr& b);
bool exprEqual(const ExprPtr& a, const ExprPtr& b); // O(1) rejection via structural hash

// Collects every Symbol name in e, including variables bound by diff/int/sum/... (unlike collectFreeVars)
void collectAllSymbols(const ExprPtr& e, std::set<std::string>& out);

// Free variables (excludes constants pi, e, i, inf)
void collectFreeVars(const ExprPtr& e, std::set<std::string>& out);
bool dependsOn(const ExprPtr& e, const std::string& var);

// Substitution & user-defined function expansion
ExprPtr substitute(const ExprPtr& e, const std::string& var, const ExprPtr& replacement);
ExprPtr substituteVars(const ExprPtr& e, const std::map<std::string, ExprPtr>& vars);
ExprPtr expandUserFuncs(const ExprPtr& e, const std::map<std::string, UserFuncDef>& funcs, int maxDepth = 16);

// Fast complex double evaluation (returns false if unbound symbol or non-numeric)
bool evalComplex(const ExprPtr& e, const EvalContext& ctx, std::complex<double>& out);
bool evalComplexWithVar(const ExprPtr& e, const std::string& var, std::complex<double> val,
                        const EvalContext& ctx, std::complex<double>& out);

// Constants
constexpr double PI = 3.141592653589793238462643383279502884;
constexpr double E_CONST = 2.718281828459045235360287471352662498;

} // namespace scalar
