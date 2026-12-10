#pragma once

#include "ast.hpp"

namespace scalar {

// Full symbolic simplification + evaluation of CAS/Matrix/EE functions
ExprPtr simplify(const ExprPtr& e, const EvalContext& ctx);

// Algebraic expansion (distributes products over sums and positive integer powers)
ExprPtr expandExpr(const ExprPtr& e, const EvalContext& ctx);

// Factor expression (univariate polynomial factoring or common factor extraction)
ExprPtr factorExpr(const ExprPtr& e, const EvalContext& ctx);

// Extract (a, b) if expression is an exact or numeric complex number a + b*i
bool extractComplexParts(const ExprPtr& e, double& re, double& im);

} // namespace scalar
