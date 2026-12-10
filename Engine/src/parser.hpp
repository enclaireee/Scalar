#pragma once

#include "ast.hpp"
#include <set>
#include <string>

namespace scalar {

ExprPtr parseExpr(const std::string& input,
                  const std::set<std::string>& knownVars = {},
                  bool degMode = false);

} // namespace scalar
