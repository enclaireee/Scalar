#pragma once

#include "ast.hpp"
#include <complex>
#include <string>

namespace scalar {

std::string toExactString(const ExprPtr& e, const std::string& imagUnit = "j", int precision = 10);
std::string toLatex(const ExprPtr& e, const std::string& imagUnit = "j", int precision = 10);

std::string formatDouble(double v, int precision = 10);
std::string formatComplexNumeric(std::complex<double> z, const std::string& imagUnit = "j", int precision = 10);

struct IntBases {
    std::string dec;
    std::string hex;
    std::string bin;
    std::string oct;
};

IntBases formatIntBases(const mpz_class& n);

} // namespace scalar
