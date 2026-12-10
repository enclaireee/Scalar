#pragma once

#include "ast.hpp"
#include <complex>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace scalar {

struct Plot2DResult {
    std::vector<std::pair<double, double>> points;
    std::vector<std::pair<double, double>> roots;
    std::vector<std::pair<double, double>> extrema;
};

struct BodeResult {
    std::vector<double> freqs;
    std::vector<double> magDb;
    std::vector<double> phaseDeg;
    std::optional<double> cutoffHz;
    std::optional<double> gainMarginDb;
    std::optional<double> phaseMarginDeg;
};

struct PoleZeroResult {
    std::vector<std::complex<double>> poles;
    std::vector<std::complex<double>> zeros;
};

Plot2DResult computePlot2D(const ExprPtr& e, const std::string& var,
                           double xMin, double xMax, int samples,
                           const EvalContext& ctx);

BodeResult computeBode(const ExprPtr& e, const std::string& var,
                       double fMin, double fMax, int samples,
                       const EvalContext& ctx);

PoleZeroResult computePoleZero(const ExprPtr& e, const std::string& var,
                               const EvalContext& ctx);

bool isFrequencyVar(const std::string& var);
bool isRationalTransferFunction(const ExprPtr& e, const std::string& var, const EvalContext& ctx);
bool isTransferFunction(const ExprPtr& e, const EvalContext& ctx);
ExprPtr toSDomainExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx);

} // namespace scalar
