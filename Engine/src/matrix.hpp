#pragma once

#include "ast.hpp"

namespace scalar {

ExprPtr matrixAdd(const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx);
ExprPtr matrixScale(const ExprPtr& m, const ExprPtr& s, const EvalContext& ctx);
ExprPtr matrixMul(const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx);
ExprPtr matrixPow(const ExprPtr& m, long exp, const EvalContext& ctx);
ExprPtr matrixDet(const ExprPtr& m, const EvalContext& ctx);
ExprPtr matrixInv(const ExprPtr& m, const EvalContext& ctx);
ExprPtr matrixTranspose(const ExprPtr& m);
ExprPtr matrixTrace(const ExprPtr& m, const EvalContext& ctx);
ExprPtr matrixRref(const ExprPtr& m, const EvalContext& ctx);
ExprPtr matrixRank(const ExprPtr& m, const EvalContext& ctx);
ExprPtr matrixEigenvals(const ExprPtr& m, const EvalContext& ctx);

} // namespace scalar
