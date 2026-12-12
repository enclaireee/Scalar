#include "ee.hpp"
#include "calculus.hpp"
#include "numeric.hpp"
#include "poly.hpp"
#include "simplify.hpp"

#include <algorithm>
#include <cmath>
#include <functional>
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

    // Compile once; every sample below runs the flat program instead of walking the tree.
    const NumericProgram prog = NumericProgram::compile(e, &var, ctx);
    auto evalF = [&](double x) -> double { return prog.evalReal(x, 1e-6); };

    double dx = (xMax - xMin) / static_cast<double>(samples - 1);
    std::vector<double> xs(samples), ys(samples);

    for (int i = 0; i < samples; ++i) {
        if ((i & 63) == 0) checkCancel();
        double x = xMin + i * dx;
        xs[i] = x;
        ys[i] = evalF(x);
    }

    // Output curve: the uniform grid plus adaptive refinement points, so sharp bends, narrow peaks
    // and domain edges (sqrt, ln, ...) render accurately without raising the base sample count.
    // Roots and extrema below still come from the uniform grid.
    auto plottable = [](double y) { return std::isfinite(y) && std::abs(y) < 1e12; };
    double ySpread = 1.0;
    {
        std::vector<double> fin;
        fin.reserve(samples);
        for (double y : ys) if (plottable(y)) fin.push_back(y);
        if (fin.size() >= 2) {
            std::sort(fin.begin(), fin.end());
            double lo = fin[static_cast<size_t>(0.05 * (fin.size() - 1))];
            double hi = fin[static_cast<size_t>(0.95 * (fin.size() - 1))];
            ySpread = hi - lo;
            if (!(ySpread > 0.0)) ySpread = fin.back() - fin.front();
            if (!(ySpread > 0.0)) ySpread = std::max(1.0, std::abs(fin.front()));
        }
    }
    const double bendTol = ySpread * 2e-3;
    const int refineBudget = samples; // at most doubles the point count
    int refineUsed = 0;
    res.points.reserve(static_cast<size_t>(samples) * 2);

    // Recursively bisect [x0, x1] where the midpoint departs from the chord.
    std::function<void(double, double, double, double, int)> refineBend =
        [&](double x0, double y0, double x1, double y1, int depth) {
            if (depth <= 0 || refineUsed >= refineBudget) return;
            double xm = 0.5 * (x0 + x1);
            double ym = evalF(xm);
            if (!plottable(ym)) return;
            if (std::abs(ym - 0.5 * (y0 + y1)) <= bendTol) return;
            ++refineUsed;
            refineBend(x0, y0, xm, ym, depth - 1);
            res.points.emplace_back(xm, ym);
            refineBend(xm, ym, x1, y1, depth - 1);
        };

    // Walk from a plottable endpoint toward an unplottable one to find where the curve ends.
    auto refineEdge = [&](double xIn, double xOut) -> std::pair<bool, std::pair<double, double>> {
        double bestX = xIn, bestY = std::numeric_limits<double>::quiet_NaN();
        bool found = false;
        for (int k = 0; k < 10 && refineUsed < refineBudget; ++k) {
            double xm = 0.5 * (xIn + xOut);
            double ym = evalF(xm);
            if (plottable(ym)) {
                xIn = xm;
                bestX = xm;
                bestY = ym;
                found = true;
            } else {
                xOut = xm;
            }
        }
        if (found) ++refineUsed;
        return {found, {bestX, bestY}};
    };

    for (int i = 0; i < samples; ++i) {
        if ((i & 63) == 0) checkCancel();
        bool here = plottable(ys[i]);
        if (i > 0) {
            bool prev = plottable(ys[i - 1]);
            if (prev && !here) {
                auto edge = refineEdge(xs[i - 1], xs[i]);
                if (edge.first) res.points.push_back(edge.second);
            } else if (!prev && here) {
                auto edge = refineEdge(xs[i], xs[i - 1]);
                if (edge.first) res.points.push_back(edge.second);
            } else if (prev && here) {
                refineBend(xs[i - 1], ys[i - 1], xs[i], ys[i], 4);
            }
        }
        if (here) res.points.emplace_back(xs[i], ys[i]);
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

    const NumericProgram prog = NumericProgram::compile(e, &var, ctx);
    const bool isAngularFreqVar = (var == "w" || var == "omega");
    const bool isHzFreqVar = (var == "f");

    for (int i = 0; i < samples; ++i) {
        double t = static_cast<double>(i) / static_cast<double>(samples - 1);
        double f = std::pow(10.0, logMin + t * (logMax - logMin));
        double w = 2.0 * PI * f;
        std::complex<double> evalPt;
        if (isAngularFreqVar) {
            evalPt = std::complex<double>(w, 0.0);
        } else if (isHzFreqVar) {
            evalPt = std::complex<double>(f, 0.0);
        } else {
            evalPt = std::complex<double>(0.0, w);
        }
        std::complex<double> H;
        if ((i & 63) == 0) checkCancel();
        if (!prog.eval(evalPt, H)) {
            throw std::runtime_error("Cannot evaluate transfer function numerically across frequency sweep");
        }
        double mag = std::abs(H);
        double db;
        if (!std::isfinite(mag)) {
            db = std::isnan(mag) ? std::numeric_limits<double>::quiet_NaN() : 300.0;
        } else {
            db = (mag > 1e-300) ? (20.0 * std::log10(mag)) : -300.0;
        }
        double ph = (std::isfinite(H.real()) && std::isfinite(H.imag()) && mag > 0.0)
                        ? (std::arg(H) * 180.0 / PI)
                        : std::numeric_limits<double>::quiet_NaN();

        // Unwrap phase continuously without letting a NaN pole sample poison subsequent frequencies
        if (std::isfinite(ph)) {
            if (hasPrev) {
                while (ph - prevPhase > 180.0) ph -= 360.0;
                while (ph - prevPhase < -180.0) ph += 360.0;
            }
            prevPhase = ph;
            hasPrev = true;
        }

        res.freqs.push_back(f);
        res.magDb.push_back(db);
        res.phaseDeg.push_back(ph);
    }

    // Estimate -3 dB cutoff frequency relative to passband peak (ignoring non-finite samples)
    double maxDb = -std::numeric_limits<double>::infinity();
    for (double d : res.magDb) {
        if (std::isfinite(d) && d > maxDb) maxDb = d;
    }
    if (!std::isfinite(maxDb)) return res;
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

static bool extractTransferRatFunc(const ExprPtr& e, const std::string& var,
                                   const EvalContext& ctx, PolyD& num, PolyD& den) {
    if (!e || e->kind == ExprKind::Equation || e->kind == ExprKind::Matrix || e->kind == ExprKind::List) {
        return false;
    }
    if (var == "w" || var == "omega" || var == "f") {
        const std::string sName = "__s_pz";
        ExprPtr sSym = Expr::makeSym(sName);
        ExprPtr subExpr;
        if (var == "f") {
            // s = j*2*pi*f => f = -j*s / (2*pi)
            subExpr = divExpr(mul(Expr::makeInt(-1), mul(Expr::makeSym("i"), sSym)),
                              mul(Expr::makeInt(2), Expr::makeSym("pi")));
        } else {
            // s = j*w => w = -j*s
            subExpr = mul(Expr::makeInt(-1), mul(Expr::makeSym("i"), sSym));
        }
        ExprPtr transformed = simplify(substitute(e, var, subExpr), ctx);
        if (exprToRatFuncD(transformed, sName, ctx, num, den)) {
            return true;
        }
        ExprPtr expanded = simplify(expandExpr(transformed, ctx), ctx);
        return exprToRatFuncD(expanded, sName, ctx, num, den);
    }
    return exprToRatFuncD(e, var, ctx, num, den);
}

ExprPtr toSDomainExpr(const ExprPtr& e, const std::string& var, const EvalContext& ctx) {
    if (!e || var == "s") return e;
    ExprPtr sSym = Expr::makeSym("s");
    if (var == "w" || var == "omega") {
        ExprPtr subExpr = mul(Expr::makeInt(-1), mul(Expr::makeSym("i"), sSym));
        return simplify(substitute(e, var, subExpr), ctx);
    }
    if (var == "f") {
        ExprPtr subExpr = divExpr(mul(Expr::makeInt(-1), mul(Expr::makeSym("i"), sSym)),
                                  mul(Expr::makeInt(2), Expr::makeSym("pi")));
        return simplify(substitute(e, var, subExpr), ctx);
    }
    return simplify(substitute(e, var, sSym), ctx);
}

bool isFrequencyVar(const std::string& var) {
    return var == "s" || var == "w" || var == "omega" || var == "f";
}

PoleZeroResult computePoleZero(const ExprPtr& e, const std::string& var,
                               const EvalContext& ctx) {
    PoleZeroResult res;
    PolyD num, den;
    if (!extractTransferRatFunc(e, var, ctx, num, den)) {
        throw std::runtime_error("Expression is not a rational transfer function in " + var);
    }
    res.zeros = polyRootsD(num);
    res.poles = polyRootsD(den);
    return res;
}

bool isRationalTransferFunction(const ExprPtr& e, const std::string& var, const EvalContext& ctx) {
    PolyD num, den;
    return extractTransferRatFunc(e, var, ctx, num, den) && den.degree() >= 1;
}

bool isTransferFunction(const ExprPtr& e, const EvalContext& ctx) {
    if (!e || e->kind == ExprKind::Equation || e->kind == ExprKind::Matrix || e->kind == ExprKind::List) {
        return false;
    }
    std::set<std::string> fv;
    collectFreeVars(e, fv);
    if (fv.size() != 1) return false;
    const std::string& v = *fv.begin();
    if (!isFrequencyVar(v)) return false;
    return isRationalTransferFunction(e, v, ctx);
}

} // namespace scalar
