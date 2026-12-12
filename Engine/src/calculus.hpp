#pragma once

#include "ast.hpp"
#include <functional>
#include <string>
#include <vector>

namespace scalar {

ExprPtr diffExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx);

ExprPtr indefiniteIntegral(const ExprPtr& e, const std::string& var, const EvalContext& ctx);
ExprPtr definiteIntegral(const ExprPtr& e, const std::string& var,
                         const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx);

ExprPtr solveEquation(const ExprPtr& eqOrExpr, const std::string& var, const EvalContext& ctx);
ExprPtr solveSystem(const std::vector<ExprPtr>& eqs, const std::vector<std::string>& vars,
                    const EvalContext& ctx);

ExprPtr computeLimit(const ExprPtr& e, const std::string& var, const ExprPtr& point,
                     const EvalContext& ctx);

ExprPtr computeTaylor(const ExprPtr& e, const std::string& var, const ExprPtr& center,
                      int order, const EvalContext& ctx);

ExprPtr computeSumProd(const ExprPtr& body, const std::string& var,
                       const ExprPtr& startE, const ExprPtr& endE, bool isProd,
                       const EvalContext& ctx);

ExprPtr laplaceTransform(const ExprPtr& e, const std::string& tVar, const std::string& sVar,
                         const EvalContext& ctx);
ExprPtr inverseLaplaceTransform(const ExprPtr& e, const std::string& sVar, const std::string& tVar,
                                const EvalContext& ctx);

// Reusable numeric root finder (Brent's method on [a, b] where f(a)*f(b) <= 0)
bool brentRoot(const std::function<double(double)>& f, double a, double b,
               double tol, double& rootOut);

} // namespace scalar
