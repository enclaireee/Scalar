#include "ast.hpp"
#include "cancel.hpp"
#include "numeric_ops.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <set>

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
        case ExprKind::Real: {
            bool aNan = std::isnan(a->realVal);
            bool bNan = std::isnan(b->realVal);
            if (aNan || bNan) return (aNan == bNan) ? 0 : (aNan ? -1 : 1);
            if (a->realVal < b->realVal) return -1;
            if (a->realVal > b->realVal) return 1;
            return 0;
        }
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

static inline size_t hashMix(size_t h, size_t v) {
    return h ^ (v + 0x9e3779b97f4a7c15ULL + (h << 6) + (h >> 2));
}

size_t Expr::hash() const {
    if (hashCache != 0) return hashCache;
    size_t h = static_cast<size_t>(kind) * 0x100000001b3ULL + 17;
    switch (kind) {
        case ExprKind::Rational: {
            // Value-based (exprCompare compares rationals by value)
            double d = rat.get_d();
            if (d == 0.0) d = 0.0; // fold -0.0
            h = hashMix(h, std::hash<double>{}(d));
            break;
        }
        case ExprKind::Real:
            // exprCompare treats Reals with neither a<b nor a>b as equal (incl. -0.0 vs 0.0 and NaN),
            // so all Reals share one bucket and fall back to the full comparison.
            break;
        case ExprKind::Symbol:
            h = hashMix(h, std::hash<std::string>{}(name));
            break;
        case ExprKind::Func:
            h = hashMix(h, std::hash<std::string>{}(name));
            for (const auto& a : args) h = hashMix(h, a ? a->hash() : 0);
            break;
        case ExprKind::Matrix:
            h = hashMix(h, rows);
            h = hashMix(h, cols);
            for (const auto& a : args) h = hashMix(h, a ? a->hash() : 0);
            break;
        default:
            for (const auto& a : args) h = hashMix(h, a ? a->hash() : 0);
            break;
    }
    if (h == 0) h = 1;
    hashCache = h;
    return h;
}

bool exprEqual(const ExprPtr& a, const ExprPtr& b) {
    if (a == b) return true;
    if (!a || !b) return false;
    if (a->kind != b->kind) return false;
    if (a->hash() != b->hash()) return false;
    return exprCompare(a, b) == 0;
}

void collectAllSymbols(const ExprPtr& e, std::set<std::string>& out) {
    if (!e) return;
    if (e->kind == ExprKind::Symbol) {
        out.insert(e->name);
        return;
    }
    for (const auto& a : e->args) collectAllSymbols(a, out);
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

// Rebuilds `e` with its args mapped through `fn`, returning `e` itself (no allocation) when every
// mapped arg is the same node. Unchanged subtrees are shared rather than copied.
template <typename Fn>
static ExprPtr mapArgsShared(const ExprPtr& e, Fn&& fn) {
    std::vector<ExprPtr> args;
    bool changed = false;
    for (size_t i = 0; i < e->args.size(); ++i) {
        ExprPtr na = fn(e->args[i]);
        if (!changed && na != e->args[i]) {
            changed = true;
            args.reserve(e->args.size());
            args.insert(args.end(), e->args.begin(), e->args.begin() + static_cast<std::ptrdiff_t>(i));
        }
        if (changed) args.push_back(std::move(na));
    }
    if (!changed) return e;
    switch (e->kind) {
        case ExprKind::Add: return Expr::makeAdd(std::move(args));
        case ExprKind::Mul: return Expr::makeMul(std::move(args));
        case ExprKind::Pow: return Expr::makePow(args[0], args[1]);
        case ExprKind::Func: return Expr::makeFunc(e->name, std::move(args));
        case ExprKind::Equation: return Expr::makeEq(args[0], args[1]);
        case ExprKind::Matrix: return Expr::makeMatrix(e->rows, e->cols, std::move(args));
        case ExprKind::List: return Expr::makeList(std::move(args));
        default: return e;
    }
}

ExprPtr substitute(const ExprPtr& e, const std::string& var, const ExprPtr& replacement) {
    if (!e) return e;
    switch (e->kind) {
        case ExprKind::Rational:
        case ExprKind::Real:
            return e;
        case ExprKind::Symbol:
            return (e->name == var) ? replacement : e;
        default:
            return mapArgsShared(e, [&](const ExprPtr& a) { return substitute(a, var, replacement); });
    }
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
        case ExprKind::Func: {
            // Do not substitute bound variable names in calculus/solver functions
            bool hasBoundVar = (e->name == "diff" || e->name == "int" || e->name == "integrate" ||
                                e->name == "solve" || e->name == "limit" || e->name == "taylor" ||
                                e->name == "series" || e->name == "sum" || e->name == "prod" ||
                                e->name == "partfrac" || e->name == "laplace" || e->name == "ilaplace");
            if (hasBoundVar && e->args.size() >= 2 &&
                (e->args[1]->kind == ExprKind::Symbol ||
                 (e->name == "solve" && e->args[1]->kind == ExprKind::List))) {
                const bool isLaplace = (e->name == "laplace" || e->name == "ilaplace");
                std::set<std::string> boundNames;
                if (e->args[1]->kind == ExprKind::Symbol) {
                    boundNames.insert(e->args[1]->name);
                } else {
                    for (const auto& v : e->args[1]->args) {
                        if (v && v->kind == ExprKind::Symbol) boundNames.insert(v->name);
                    }
                }
                if (e->args.size() >= 3 && isLaplace && e->args[2]->kind == ExprKind::Symbol) {
                    boundNames.insert(e->args[2]->name);
                }
                std::map<std::string, ExprPtr> localVars;
                const std::map<std::string, ExprPtr>* inner = &vars;
                bool shadows = false;
                for (const auto& bn : boundNames) {
                    if (vars.count(bn) > 0) { shadows = true; break; }
                }
                if (shadows) {
                    localVars = vars;
                    for (const auto& bn : boundNames) localVars.erase(bn);
                    inner = &localVars;
                }
                size_t i = 0;
                return mapArgsShared(e, [&](const ExprPtr& a) {
                    size_t idx = i++;
                    if (idx == 1 || (idx == 2 && isLaplace)) return a;
                    return substituteVars(a, *inner);
                });
            }
            return mapArgsShared(e, [&](const ExprPtr& a) { return substituteVars(a, vars); });
        }
        default:
            return mapArgsShared(e, [&](const ExprPtr& a) { return substituteVars(a, vars); });
    }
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
        case ExprKind::Func: {
            auto it = funcs.find(e->name);
            if (it == funcs.end()) {
                return mapArgsShared(e, [&](const ExprPtr& a) { return expandUserFuncsImpl(a, funcs, depth, maxDepth); });
            }

            std::vector<ExprPtr> expandedArgs;
            expandedArgs.reserve(e->args.size());
            for (const auto& a : e->args) {
                expandedArgs.push_back(expandUserFuncsImpl(a, funcs, depth, maxDepth));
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
        default:
            return mapArgsShared(e, [&](const ExprPtr& a) { return expandUserFuncsImpl(a, funcs, depth, maxDepth); });
    }
}

ExprPtr expandUserFuncs(const ExprPtr& e, const std::map<std::string, UserFuncDef>& funcs, int maxDepth) {
    return expandUserFuncsImpl(e, funcs, 0, maxDepth);
}

static bool evalComplexImpl(const ExprPtr& e, const std::string* varName,
                            std::complex<double> varVal, const EvalContext& ctx,
                            std::complex<double>& out,
                            std::set<std::string>& resolving, int depth) {
    if (!e || depth > 256) return false;
    checkCancel();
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
                if (!resolving.insert(e->name).second) return false;
                bool ok = evalComplexImpl(it->second, varName, varVal, ctx, out, resolving, depth + 1);
                resolving.erase(e->name);
                return ok;
            }
            return false;
        }
        case ExprKind::Add: {
            std::complex<double> acc(0.0, 0.0);
            for (const auto& a : e->args) {
                std::complex<double> v;
                if (!evalComplexImpl(a, varName, varVal, ctx, v, resolving, depth + 1)) return false;
                acc += v;
            }
            out = acc;
            return true;
        }
        case ExprKind::Mul: {
            std::complex<double> acc(1.0, 0.0);
            for (const auto& a : e->args) {
                std::complex<double> v;
                if (!evalComplexImpl(a, varName, varVal, ctx, v, resolving, depth + 1)) return false;
                acc *= v;
            }
            out = acc;
            return true;
        }
        case ExprKind::Pow: {
            std::complex<double> b, p;
            if (!evalComplexImpl(e->args[0], varName, varVal, ctx, b, resolving, depth + 1)) return false;
            if (!evalComplexImpl(e->args[1], varName, varVal, ctx, p, resolving, depth + 1)) return false;
            out = numops::applyPow(b, p);
            return true;
        }
        case ExprKind::Func: {
            double degToRad = ctx.degMode ? (PI / 180.0) : 1.0;
            double radToDeg = ctx.degMode ? (180.0 / PI) : 1.0;
            if (e->args.size() == 1) {
                std::complex<double> z;
                if (!evalComplexImpl(e->args[0], varName, varVal, ctx, z, resolving, depth + 1)) return false;
                int id = numops::func1Id(e->name);
                if (id < 0) return false;
                return numops::applyFunc1(id, z, degToRad, radToDeg, out);
            } else if (e->args.size() == 2) {
                std::complex<double> a, b;
                if (!evalComplexImpl(e->args[0], varName, varVal, ctx, a, resolving, depth + 1) ||
                    !evalComplexImpl(e->args[1], varName, varVal, ctx, b, resolving, depth + 1)) {
                    return false;
                }
                int id = numops::func2Id(e->name);
                if (id < 0) return false;
                numops::applyFunc2(id, a, b, degToRad, radToDeg, out);
                return true;
            }
            return false;
        }
        default:
            return false;
    }
}

bool evalComplex(const ExprPtr& e, const EvalContext& ctx, std::complex<double>& out) {
    std::set<std::string> resolving;
    return evalComplexImpl(e, nullptr, {0.0, 0.0}, ctx, out, resolving, 0);
}

bool evalComplexWithVar(const ExprPtr& e, const std::string& var, std::complex<double> val,
                        const EvalContext& ctx, std::complex<double>& out) {
    std::set<std::string> resolving;
    return evalComplexImpl(e, &var, val, ctx, out, resolving, 0);
}

} // namespace scalar
