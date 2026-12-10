#include "ee.hpp"
#include "calculus.hpp"
#include "poly.hpp"
#include "simplify.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <set>

namespace scalar {

Plot2DResult computePlot2D(const ExprPtr& e, const std::string& var,
                           double xMin, double xMax, int samples,
                           const EvalContext& ctx) {
    Plot2DResult res;
    if (samples < 2) samples = 2;
    if (samples > 5000) samples = 5000;
    if (xMax <= xMin) throw std::runtime_error("xMax must be greater than xMin");

    auto evalF = [&](double x) -> double {
        std::complex<double> z;
        if (!evalComplexWithVar(e, var, {x, 0.0}, ctx, z)) return std::numeric_limits<double>::quiet_NaN();
        if (std::abs(z.imag()) > 1e-6) return std::numeric_limits<double>::quiet_NaN();
        return z.real();
    };

    double dx = (xMax - xMin) / static_cast<double>(samples - 1);
    std::vector<double> xs(samples), ys(samples);
    res.points.reserve(samples);

    for (int i = 0; i < samples; ++i) {
        double x = xMin + i * dx;
        double y = evalF(x);
        xs[i] = x;
        ys[i] = y;
        if (std::isfinite(y) && std::abs(y) < 1e12) {
            res.points.emplace_back(x, y);
        }
    }

    // Find roots via sign changes + Brent refinement
    auto addRoot = [&](double r) {
        for (const auto& ex : res.roots) {
            if (std::abs(ex.first - r) < 1e-5 * std::max(1.0, xMax - xMin)) return;
        }
        if (std::abs(r) < 1e-12) r = 0.0;
        res.roots.emplace_back(r, 0.0);
    };

    for (int i = 0; i + 1 < samples; ++i) {
        if (!std::isfinite(ys[i]) || !std::isfinite(ys[i + 1])) continue;
        if (std::abs(ys[i]) < 1e-12) {
            addRoot(xs[i]);
        } else if (ys[i] * ys[i + 1] < 0.0 && std::abs(ys[i] - ys[i + 1]) < 1e6) {
            double r;
            if (brentRoot(evalF, xs[i], xs[i + 1], 1e-10, r)) {
                double check = evalF(r);
                if (std::isfinite(check) && std::abs(check) < 1e-4) addRoot(r);
            }
        }
    }

    // Find local extrema via finite-difference slope sign change + golden-section / Brent on derivative
    auto evalDeriv = [&](double x) -> double {
        double h = std::max(1e-6, 1e-5 * std::abs(x));
        double fp = evalF(x + h), fm = evalF(x - h);
        if (!std::isfinite(fp) || !std::isfinite(fm)) return std::numeric_limits<double>::quiet_NaN();
        return (fp - fm) / (2.0 * h);
    };

    auto addExtremum = [&](double x) {
        double y = evalF(x);
        if (!std::isfinite(y) || std::abs(y) > 1e10) return;
        for (const auto& ex : res.extrema) {
            if (std::abs(ex.first - x) < 1e-4 * std::max(1.0, xMax - xMin)) return;
        }
        if (std::abs(x) < 1e-12) x = 0.0;
        if (std::abs(y) < 1e-12) y = 0.0;
        res.extrema.emplace_back(x, y);
    };

    for (int i = 1; i + 1 < samples; ++i) {
        if (!std::isfinite(ys[i - 1]) || !std::isfinite(ys[i]) || !std::isfinite(ys[i + 1])) continue;
        double d1 = ys[i] - ys[i - 1];
        double d2 = ys[i + 1] - ys[i];
        if ((d1 >= 0.0 && d2 < 0.0) || (d1 <= 0.0 && d2 > 0.0)) {
            double left = (d1 == 0.0 && i >= 2) ? xs[i - 2] : xs[i - 1];
            double r;
            if (brentRoot(evalDeriv, left, xs[i + 1], 1e-9, r)) {
                addExtremum(r);
            } else {
                addExtremum(xs[i]);
            }
        }
    }

    return res;
}

BodeResult computeBode(const ExprPtr& e, const std::string& var,
                       double fMin, double fMax, int samples,
                       const EvalContext& ctx) {
    BodeResult res;
    if (fMin <= 0 || fMax <= fMin) throw std::runtime_error("Invalid frequency range for Bode plot");
    if (samples < 2) samples = 2;
    if (samples > 5000) samples = 5000;

    res.freqs.reserve(samples);
    res.magDb.reserve(samples);
    res.phaseDeg.reserve(samples);

    double logMin = std::log10(fMin);
    double logMax = std::log10(fMax);

    double prevPhase = 0.0;
    bool hasPrev = false;

    for (int i = 0; i < samples; ++i) {
        double t = static_cast<double>(i) / static_cast<double>(samples - 1);
        double f = std::pow(10.0, logMin + t * (logMax - logMin));
        double w = 2.0 * PI * f;
        std::complex<double> s(0.0, w);
        std::complex<double> H;
        if (!evalComplexWithVar(e, var, s, ctx, H)) {
            throw std::runtime_error("Cannot evaluate transfer function numerically at s = j*2*pi*f");
        }
        double mag = std::abs(H);
        double db = (mag > 1e-300) ? (20.0 * std::log10(mag)) : -300.0;
        double ph = std::arg(H) * 180.0 / PI;

        // Unwrap phase continuously
        if (hasPrev) {
            while (ph - prevPhase > 180.0) ph -= 360.0;
            while (ph - prevPhase < -180.0) ph += 360.0;
        }
        prevPhase = ph;
        hasPrev = true;

        res.freqs.push_back(f);
        res.magDb.push_back(db);
        res.phaseDeg.push_back(ph);
    }

    // Estimate -3 dB cutoff frequency relative to passband peak (or DC gain)
    double maxDb = *std::max_element(res.magDb.begin(), res.magDb.end());
    double targetDb = maxDb - 3.0102999566; // -3 dB (1/sqrt(2))
    for (int i = 0; i + 1 < samples; ++i) {
        double d0 = res.magDb[i] - targetDb;
        double d1 = res.magDb[i + 1] - targetDb;
        if ((d0 >= 0.0 && d1 < 0.0) || (d0 <= 0.0 && d1 > 0.0)) {
            double frac = d0 / (d0 - d1);
            double logF = std::log10(res.freqs[i]) + frac * (std::log10(res.freqs[i + 1]) - std::log10(res.freqs[i]));
            res.cutoffHz = std::pow(10.0, logF);
            break;
        }
    }

    // Phase margin: at gain crossover where magDb crosses 0 dB
    for (int i = 0; i + 1 < samples; ++i) {
        if ((res.magDb[i] >= 0.0 && res.magDb[i + 1] < 0.0) ||
            (res.magDb[i] <= 0.0 && res.magDb[i + 1] > 0.0)) {
            double frac = res.magDb[i] / (res.magDb[i] - res.magDb[i + 1]);
            double phAtCross = res.phaseDeg[i] + frac * (res.phaseDeg[i + 1] - res.phaseDeg[i]);
            res.phaseMarginDeg = 180.0 + phAtCross;
            break;
        }
    }

    // Gain margin: at phase crossover where phase crosses -180 deg
    for (int i = 0; i + 1 < samples; ++i) {
        double p0 = res.phaseDeg[i] + 180.0;
        double p1 = res.phaseDeg[i + 1] + 180.0;
        if ((p0 >= 0.0 && p1 < 0.0) || (p0 <= 0.0 && p1 > 0.0)) {
            double frac = p0 / (p0 - p1);
            double dbAtCross = res.magDb[i] + frac * (res.magDb[i + 1] - res.magDb[i]);
            res.gainMarginDb = -dbAtCross;
            break;
        }
    }

    return res;
}

PoleZeroResult computePoleZero(const ExprPtr& e, const std::string& var,
                               const EvalContext& ctx) {
    PoleZeroResult res;
    PolyD num, den;
    if (!exprToRatFuncD(e, var, ctx, num, den)) {
        throw std::runtime_error("Expression is not a rational transfer function in " + var);
    }
    res.zeros = polyRootsD(num);
    res.poles = polyRootsD(den);
    return res;
}

bool isTransferFunction(const ExprPtr& e, const EvalContext& ctx) {
    if (!e || e->kind == ExprKind::Equation || e->kind == ExprKind::Matrix || e->kind == ExprKind::List) {
        return false;
    }
    std::set<std::string> fv;
    collectFreeVars(e, fv);
    if (fv.size() != 1 || fv.count("s") == 0) return false;
    PolyD num, den;
    return exprToRatFuncD(e, "s", ctx, num, den) && den.degree() >= 1;
}

} // namespace scalar
