#include "ast.hpp"

#include <algorithm>
#include <cmath>
#include <limits>

namespace scalar {

ExprPtr Expr::makeInt(int64_t v) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Rational;
    e->rat = mpq_class(static_cast<long>(v), 1);
    return e;
}

ExprPtr Expr::makeMPZ(const mpz_class& v) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Rational;
    e->rat = mpq_class(v);
    return e;
}

ExprPtr Expr::makeRat(const mpq_class& q) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Rational;
    e->rat = q;
    e->rat.canonicalize();
    return e;
}

ExprPtr Expr::makeRat(int64_t num, int64_t den) {
    if (den == 0) {
        throw std::runtime_error("Division by zero");
    }
    mpq_class q(static_cast<long>(num), static_cast<long>(den));
    q.canonicalize();
    return makeRat(q);
}

ExprPtr Expr::makeReal(double d) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Real;
    e->realVal = d;
    return e;
}

ExprPtr Expr::makeSym(const std::string& name) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Symbol;
    e->name = name;
    return e;
}

ExprPtr Expr::makeAdd(std::vector<ExprPtr> terms) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Add;
    e->args = std::move(terms);
    return e;
}

ExprPtr Expr::makeMul(std::vector<ExprPtr> factors) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Mul;
    e->args = std::move(factors);
    return e;
}

ExprPtr Expr::makePow(ExprPtr base, ExprPtr exp) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Pow;
    e->args = {std::move(base), std::move(exp)};
    return e;
}

ExprPtr Expr::makeFunc(const std::string& name, std::vector<ExprPtr> args) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Func;
    e->name = name;
    e->args = std::move(args);
    return e;
}

ExprPtr Expr::makeEq(ExprPtr lhs, ExprPtr rhs) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Equation;
    e->args = {std::move(lhs), std::move(rhs)};
    return e;
}

ExprPtr Expr::makeMatrix(size_t rows, size_t cols, std::vector<ExprPtr> elems) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::Matrix;
    e->rows = rows;
    e->cols = cols;
    e->args = std::move(elems);
    return e;
}

ExprPtr Expr::makeList(std::vector<ExprPtr> elems) {
    auto e = std::make_shared<Expr>();
    e->kind = ExprKind::List;
    e->args = std::move(elems);
    return e;
}

bool Expr::isZero() const {
    if (kind == ExprKind::Rational) return rat == 0;
    if (kind == ExprKind::Real) return realVal == 0.0;
    return false;
}

bool Expr::isOne() const {
    if (kind == ExprKind::Rational) return rat == 1;
    if (kind == ExprKind::Real) return realVal == 1.0;
    return false;
}

bool Expr::isNegOne() const {
    if (kind == ExprKind::Rational) return rat == -1;
    if (kind == ExprKind::Real) return realVal == -1.0;
    return false;
}

bool Expr::isInteger() const {
    return kind == ExprKind::Rational && rat.get_den() == 1;
}

bool Expr::isNumber() const {
    return kind == ExprKind::Rational || kind == ExprKind::Real;
}

bool Expr::isImagUnit() const {
    return kind == ExprKind::Symbol && name == "i";
}

double Expr::toDouble() const {
    if (kind == ExprKind::Rational) return rat.get_d();
    if (kind == ExprKind::Real) return realVal;
    return std::numeric_limits<double>::quiet_NaN();
}

int exprCompare(const ExprPtr& a, const ExprPtr& b) {
    if (a == b) return 0;
    if (!a) return -1;
    if (!b) return 1;
    if (a->kind != b->kind) {
        return static_cast<int>(a->kind) < static_cast<int>(b->kind) ? -1 : 1;
    }
    switch (a->kind) {
        case ExprKind::Rational:
            if (a->rat < b->rat) return -1;
            if (a->rat > b->rat) return 1;
            return 0;
        case ExprKind::Real:
            if (a->realVal < b->realVal) return -1;
            if (a->realVal > b->realVal) return 1;
            return 0;
        case ExprKind::Symbol:
            if (a->name < b->name) return -1;
            if (a->name > b->name) return 1;
            return 0;
        case ExprKind::Func:
            if (a->name != b->name) return a->name < b->name ? -1 : 1;
            // fall through to compare args
        case ExprKind::Add:
        case ExprKind::Mul:
        case ExprKind::Pow:
        case ExprKind::Equation:
        case ExprKind::List: {
            size_t n = std::min(a->args.size(), b->args.size());
            for (size_t i = 0; i < n; ++i) {
                int c = exprCompare(a->args[i], b->args[i]);
                if (c != 0) return c;
            }
            if (a->args.size() < b->args.size()) return -1;
            if (a->args.size() > b->args.size()) return 1;
            return 0;
        }
        case ExprKind::Matrix: {
            if (a->rows != b->rows) return a->rows < b->rows ? -1 : 1;
            if (a->cols != b->cols) return a->cols < b->cols ? -1 : 1;
            for (size_t i = 0; i < a->args.size(); ++i) {
                int c = exprCompare(a->args[i], b->args[i]);
                if (c != 0) return c;
            }
            return 0;
        }
    }
    return 0;
}

bool exprEqual(const ExprPtr& a, const ExprPtr& b) {
    return exprCompare(a, b) == 0;
}

static bool isConstantSymbol(const std::string& s) {
    return s == "pi" || s == "e" || s == "i" || s == "inf" || s == "oo";
}

void collectFreeVars(const ExprPtr& e, std::set<std::string>& out) {
    if (!e) return;
    switch (e->kind) {
        case ExprKind::Symbol:
            if (!isConstantSymbol(e->name)) out.insert(e->name);
            break;
        case ExprKind::Add:
        case ExprKind::Mul:
        case ExprKind::Pow:
        case ExprKind::Equation:
        case ExprKind::Matrix:
        case ExprKind::List:
            for (const auto& a : e->args) collectFreeVars(a, out);
            break;
        case ExprKind::Func: {
            // For binding functions (diff, int, limit, taylor, sum, prod, solve, laplace, ilaplace),
            // don't treat bound var as free if it's a bound integration/summation var
            if ((e->name == "sum" || e->name == "prod" || e->name == "limit") && e->args.size() >= 2 &&
                e->args[1]->kind == ExprKind::Symbol) {
                std::set<std::string> inner;
                collectFreeVars(e->args[0], inner);
                inner.erase(e->args[1]->name);
                out.insert(inner.begin(), inner.end());
                for (size_t k = 2; k < e->args.size(); ++k) collectFreeVars(e->args[k], out);
            } else if ((e->name == "int" || e->name == "integrate") && e->args.size() >= 4 &&
                       e->args[1]->kind == ExprKind::Symbol) {
                std::set<std::string> inner;
                collectFreeVars(e->args[0], inner);
                inner.erase(e->args[1]->name);
                out.insert(inner.begin(), inner.end());
                collectFreeVars(e->args[2], out);
                collectFreeVars(e->args[3], out);
            } else {
                for (const auto& a : e->args) collectFreeVars(a, out);
            }
            break;
        }
        default:
            break;
    }
}

bool dependsOn(const ExprPtr& e, const std::string& var) {
    if (!e) return false;
    if (e->kind == ExprKind::Symbol) return e->name == var;
    for (const auto& a : e->args) {
        if (dependsOn(a, var)) return true;
    }
    return false;
}

ExprPtr substitute(const ExprPtr& e, const std::string& var, const ExprPtr& replacement) {
    if (!e) return e;
    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
            return e;
        case ExprKind::Symbol:
            return (e->name == var) ? replacement : e;
        case ExprKind::Add: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substitute(a, var, replacement));
            return Expr::makeAdd(std::move(args));
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substitute(a, var, replacement));
            return Expr::makeMul(std::move(args));
        }
        case ExprKind::Pow:
            return Expr::makePow(substitute(e->args[0], var, replacement),
                                 substitute(e->args[1], var, replacement));
        case ExprKind::Func: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substitute(a, var, replacement));
            return Expr::makeFunc(e->name, std::move(args));
        }
        case ExprKind::Equation:
            return Expr::makeEq(substitute(e->args[0], var, replacement),
                                substitute(e->args[1], var, replacement));
        case ExprKind::Matrix: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substitute(a, var, replacement));
            return Expr::makeMatrix(e->rows, e->cols, std::move(args));
        }
        case ExprKind::List: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substitute(a, var, replacement));
            return Expr::makeList(std::move(args));
        }
    }
    return e;
}

ExprPtr substituteVars(const ExprPtr& e, const std::map<std::string, ExprPtr>& vars) {
    if (!e || vars.empty()) return e;
    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
            return e;
        case ExprKind::Symbol: {
            auto it = vars.find(e->name);
            return (it != vars.end()) ? it->second : e;
        }
        case ExprKind::Add: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substituteVars(a, vars));
            return Expr::makeAdd(std::move(args));
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substituteVars(a, vars));
            return Expr::makeMul(std::move(args));
        }
        case ExprKind::Pow:
            return Expr::makePow(substituteVars(e->args[0], vars),
                                 substituteVars(e->args[1], vars));
        case ExprKind::Func: {
            // Do not substitute bound variable names in calculus/solver functions
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            bool hasBoundVar = (e->name == "diff" || e->name == "int" || e->name == "integrate" ||
                                e->name == "solve" || e->name == "limit" || e->name == "taylor" ||
                                e->name == "series" || e->name == "sum" || e->name == "prod" ||
                                e->name == "partfrac" || e->name == "laplace" || e->name == "ilaplace");
            if (hasBoundVar && e->args.size() >= 2 && e->args[1]->kind == ExprKind::Symbol) {
                auto localVars = vars;
                localVars.erase(e->args[1]->name);
                if (e->args.size() >= 3 && (e->name == "laplace" || e->name == "ilaplace") &&
                    e->args[2]->kind == ExprKind::Symbol) {
                    localVars.erase(e->args[2]->name);
                }
                for (size_t i = 0; i < e->args.size(); ++i) {
                    if (i == 1 || (i == 2 && (e->name == "laplace" || e->name == "ilaplace"))) {
                        args.push_back(e->args[i]);
                    } else {
                        args.push_back(substituteVars(e->args[i], localVars));
                    }
                }
            } else {
                for (const auto& a : e->args) args.push_back(substituteVars(a, vars));
            }
            return Expr::makeFunc(e->name, std::move(args));
        }
        case ExprKind::Equation:
            return Expr::makeEq(substituteVars(e->args[0], vars),
                                substituteVars(e->args[1], vars));
        case ExprKind::Matrix: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substituteVars(a, vars));
            return Expr::makeMatrix(e->rows, e->cols, std::move(args));
        }
        case ExprKind::List: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(substituteVars(a, vars));
            return Expr::makeList(std::move(args));
        }
    }
    return e;
}

static ExprPtr expandUserFuncsImpl(const ExprPtr& e,
                                   const std::map<std::string, UserFuncDef>& funcs,
                                   int depth,
                                   int maxDepth) {
    if (!e || funcs.empty()) return e;
    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
        case ExprKind::Symbol:
            return e;
        case ExprKind::Add: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
            return Expr::makeAdd(std::move(args));
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
            return Expr::makeMul(std::move(args));
        }
        case ExprKind::Pow:
            return Expr::makePow(expandUserFuncsImpl(e->args[0], funcs, depth, maxDepth),
                                 expandUserFuncsImpl(e->args[1], funcs, depth, maxDepth));
        case ExprKind::Equation:
            return Expr::makeEq(expandUserFuncsImpl(e->args[0], funcs, depth, maxDepth),
                                expandUserFuncsImpl(e->args[1], funcs, depth, maxDepth));
        case ExprKind::Matrix: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
            return Expr::makeMatrix(e->rows, e->cols, std::move(args));
        }
        case ExprKind::List: {
            std::vector<ExprPtr> args;
            args.reserve(e->args.size());
            for (const auto& a : e->args) args.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
            return Expr::makeList(std::move(args));
        }
        case ExprKind::Func: {
            std::vector<ExprPtr> expandedArgs;
            expandedArgs.reserve(e->args.size());
            for (const auto& a : e->args) {
                expandedArgs.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
            }

            auto it = funcs.find(e->name);
            if (it == funcs.end()) {
                return Expr::makeFunc(e->name, std::move(expandedArgs));
            }

            if (depth >= maxDepth) {
                throw std::runtime_error("Maximum function expansion depth exceeded (possible infinite recursion in '" + e->name + "')");
            }

            const UserFuncDef& def = it->second;
            if (expandedArgs.size() != def.params.size()) {
                throw std::runtime_error("Function '" + e->name + "' expects " +
                                         std::to_string(def.params.size()) + " argument(s), got " +
                                         std::to_string(expandedArgs.size()));
            }

            std::map<std::string, ExprPtr> paramBindings;
            for (size_t i = 0; i < def.params.size(); ++i) {
                paramBindings[def.params[i]] = expandedArgs[i];
            }

            ExprPtr bodySub = substituteVars(def.body, paramBindings);
            return expandUserFuncsImpl(bodySub, funcs, depth + 1, maxDepth);
        }
    }
    return e;
}

ExprPtr expandUserFuncs(const ExprPtr& e, const std::map<std::string, UserFuncDef>& funcs, int maxDepth) {
    return expandUserFuncsImpl(e, funcs, 0, maxDepth);
}

static bool evalComplexImpl(const ExprPtr& e, const std::string* varName,
                            std::complex<double> varVal, const EvalContext& ctx,
                            std::complex<double>& out) {
    if (!e) return false;
    switch (e->kind) {
        case ExprKind::Rational:
            out = std::complex<double>(e->rat.get_d(), 0.0);
            return true;
        case ExprKind::Real:
            out = std::complex<double>(e->realVal, 0.0);
            return true;
        case ExprKind::Symbol: {
            if (varName && e->name == *varName) {
                out = varVal;
                return true;
            }
            if (e->name == "pi") { out = {PI, 0.0}; return true; }
            if (e->name == "e") { out = {E_CONST, 0.0}; return true; }
            if (e->name == "i") { out = {0.0, 1.0}; return true; }
            if (e->name == "inf" || e->name == "oo") {
                out = {std::numeric_limits<double>::infinity(), 0.0};
                return true;
            }
            auto it = ctx.vars.find(e->name);
            if (it != ctx.vars.end()) {
                return evalComplexImpl(it->second, varName, varVal, ctx, out);
            }
            return false;
        }
        case ExprKind::Add: {
            std::complex<double> acc(0.0, 0.0);
            for (const auto& a : e->args) {
                std::complex<double> v;
                if (!evalComplexImpl(a, varName, varVal, ctx, v)) return false;
                acc += v;
            }
            out = acc;
            return true;
        }
        case ExprKind::Mul: {
            std::complex<double> acc(1.0, 0.0);
            for (const auto& a : e->args) {
                std::complex<double> v;
                if (!evalComplexImpl(a, varName, varVal, ctx, v)) return false;
                acc *= v;
            }
            out = acc;
            return true;
        }
        case ExprKind::Pow: {
            std::complex<double> b, p;
            if (!evalComplexImpl(e->args[0], varName, varVal, ctx, b)) return false;
            if (!evalComplexImpl(e->args[1], varName, varVal, ctx, p)) return false;
            // Fast & accurate integer power
            if (std::abs(p.imag()) < 1e-15 && std::abs(p.real() - std::round(p.real())) < 1e-15 &&
                std::abs(p.real()) <= 1000) {
                int n = static_cast<int>(std::round(p.real()));
                if (n == 0) { out = {1.0, 0.0}; return true; }
                bool negExp = n < 0;
                int k = std::abs(n);
                std::complex<double> res(1.0, 0.0), base = b;
                while (k > 0) {
                    if (k & 1) res *= base;
                    base *= base;
                    k >>= 1;
                }
                out = negExp ? (std::complex<double>(1.0, 0.0) / res) : res;
                return true;
            }
            // Real negative base with fractional power: std::pow handles complex principal branch
            if (std::abs(b.imag()) < 1e-15 && std::abs(p.imag()) < 1e-15 && b.real() >= 0.0) {
                out = {std::pow(b.real(), p.real()), 0.0};
            } else {
                out = std::pow(b, p);
            }
            return true;
        }
        case ExprKind::Func: {
            const std::string& f = e->name;
            auto evalArg = [&](size_t idx, std::complex<double>& v) {
                if (idx >= e->args.size()) return false;
                return evalComplexImpl(e->args[idx], varName, varVal, ctx, v);
            };
            double degToRad = ctx.degMode ? (PI / 180.0) : 1.0;
            double radToDeg = ctx.degMode ? (180.0 / PI) : 1.0;

            if (e->args.size() == 1) {
                std::complex<double> z;
                if (!evalArg(0, z)) return false;
                if (f == "sin") { out = std::sin(z * degToRad); return true; }
                if (f == "cos") { out = std::cos(z * degToRad); return true; }
                if (f == "tan") { out = std::tan(z * degToRad); return true; }
                if (f == "sec") { out = 1.0 / std::cos(z * degToRad); return true; }
                if (f == "csc") { out = 1.0 / std::sin(z * degToRad); return true; }
                if (f == "cot") { out = std::cos(z * degToRad) / std::sin(z * degToRad); return true; }
                if (f == "asin") { out = std::asin(z) * radToDeg; return true; }
                if (f == "acos") { out = std::acos(z) * radToDeg; return true; }
                if (f == "atan") { out = std::atan(z) * radToDeg; return true; }
                if (f == "sinh") { out = std::sinh(z); return true; }
                if (f == "cosh") { out = std::cosh(z); return true; }
                if (f == "tanh") { out = std::tanh(z); return true; }
                if (f == "asinh") { out = std::asinh(z); return true; }
                if (f == "acosh") { out = std::acosh(z); return true; }
                if (f == "atanh") { out = std::atanh(z); return true; }
                if (f == "exp") { out = std::exp(z); return true; }
                if (f == "ln") { out = std::log(z); return true; }
                if (f == "log" || f == "log10") { out = std::log10(z); return true; }
                if (f == "log2") { out = std::log(z) / std::log(2.0); return true; }
                if (f == "sqrt") { out = std::sqrt(z); return true; }
                if (f == "cbrt") {
                    if (std::abs(z.imag()) < 1e-15) out = {std::cbrt(z.real()), 0.0};
                    else out = std::pow(z, 1.0 / 3.0);
                    return true;
                }
                if (f == "abs" || f == "mag") { out = {std::abs(z), 0.0}; return true; }
                if (f == "arg" || f == "phase") { out = {std::arg(z) * radToDeg, 0.0}; return true; }
                if (f == "re" || f == "real") { out = {z.real(), 0.0}; return true; }
                if (f == "im" || f == "imag") { out = {z.imag(), 0.0}; return true; }
                if (f == "conj") { out = std::conj(z); return true; }
                if (f == "db" || f == "db20") { out = {20.0 * std::log10(std::abs(z)), 0.0}; return true; }
                if (f == "db10") { out = {10.0 * std::log10(std::abs(z)), 0.0}; return true; }
                if (f == "floor") { out = {std::floor(z.real()), 0.0}; return true; }
                if (f == "ceil") { out = {std::ceil(z.real()), 0.0}; return true; }
                if (f == "round") { out = {std::round(z.real()), 0.0}; return true; }
                if (f == "sign" || f == "sgn") {
                    double r = z.real();
                    out = {r > 0 ? 1.0 : (r < 0 ? -1.0 : 0.0), 0.0};
                    return true;
                }
                if (f == "deg") { out = {z.real() * 180.0 / PI, 0.0}; return true; }
                if (f == "rad") { out = {z.real() * PI / 180.0, 0.0}; return true; }
                if (f == "factorial") {
                    if (std::abs(z.imag()) < 1e-15 && z.real() >= 0.0) {
                        out = {std::tgamma(z.real() + 1.0), 0.0};
                        return true;
                    }
                    return false;
                }
            } else if (e->args.size() == 2) {
                std::complex<double> a, b;
                if (!evalArg(0, a) || !evalArg(1, b)) return false;
                if (f == "atan2") { out = {std::atan2(a.real(), b.real()) * radToDeg, 0.0}; return true; }
                if (f == "log") { out = std::log(a) / std::log(b); return true; }
                if (f == "mod") { out = {std::fmod(a.real(), b.real()), 0.0}; return true; }
                if (f == "parallel") { out = (a * b) / (a + b); return true; }
                if (f == "polar" || f == "phasor") {
                    double ang = b.real() * degToRad;
                    out = std::polar(a.real(), ang);
                    return true;
                }
                if (f == "min") { out = {std::min(a.real(), b.real()), 0.0}; return true; }
                if (f == "max") { out = {std::max(a.real(), b.real()), 0.0}; return true; }
            }
            return false;
        }
        default:
            return false;
    }
}

bool evalComplex(const ExprPtr& e, const EvalContext& ctx, std::complex<double>& out) {
    return evalComplexImpl(e, nullptr, {0.0, 0.0}, ctx, out);
}

bool evalComplexWithVar(const ExprPtr& e, const std::string& var, std::complex<double> val,
                        const EvalContext& ctx, std::complex<double>& out) {
    return evalComplexImpl(e, &var, val, ctx, out);
}

} // namespace scalar
