#pragma once

// Per-node numeric semantics shared by the tree-walking evaluator (evalComplex in ast.cpp) and the
// compiled evaluator (NumericProgram in numeric.cpp). Keeping one definition guarantees that both
// paths produce identical results.

#include <cmath>
#include <complex>
#include <cstdint>
#include <string>
#include <unordered_map>

namespace scalar {
namespace numops {

enum class F1 : uint8_t {
    Sin, Cos, Tan, Sec, Csc, Cot, Asin, Acos, Atan, Sinh, Cosh, Tanh, Asinh, Acosh, Atanh,
    Exp, Ln, Log10, Log2, Sqrt, Cbrt, Abs, Arg, Re, Im, Conj, Db20, Db10, Floor, Ceil, Round,
    Sign, Deg, Rad, Factorial
};

enum class F2 : uint8_t { Atan2, LogBase, Mod, Parallel, Polar, Min, Max };

// Returns -1 when name is not a numerically evaluable 1-argument function.
inline int func1Id(const std::string& name) {
    static const std::unordered_map<std::string, F1> table = {
        {"sin", F1::Sin}, {"cos", F1::Cos}, {"tan", F1::Tan}, {"sec", F1::Sec}, {"csc", F1::Csc},
        {"cot", F1::Cot}, {"asin", F1::Asin}, {"acos", F1::Acos}, {"atan", F1::Atan},
        {"sinh", F1::Sinh}, {"cosh", F1::Cosh}, {"tanh", F1::Tanh}, {"asinh", F1::Asinh},
        {"acosh", F1::Acosh}, {"atanh", F1::Atanh}, {"exp", F1::Exp}, {"ln", F1::Ln},
        {"log", F1::Log10}, {"log10", F1::Log10}, {"log2", F1::Log2}, {"sqrt", F1::Sqrt},
        {"cbrt", F1::Cbrt}, {"abs", F1::Abs}, {"mag", F1::Abs}, {"arg", F1::Arg}, {"phase", F1::Arg},
        {"re", F1::Re}, {"real", F1::Re}, {"im", F1::Im}, {"imag", F1::Im}, {"conj", F1::Conj},
        {"db", F1::Db20}, {"db20", F1::Db20}, {"db10", F1::Db10}, {"floor", F1::Floor},
        {"ceil", F1::Ceil}, {"round", F1::Round}, {"sign", F1::Sign}, {"sgn", F1::Sign},
        {"deg", F1::Deg}, {"rad", F1::Rad}, {"factorial", F1::Factorial},
    };
    auto it = table.find(name);
    return it == table.end() ? -1 : static_cast<int>(it->second);
}

// Returns -1 when name is not a numerically evaluable 2-argument function.
inline int func2Id(const std::string& name) {
    static const std::unordered_map<std::string, F2> table = {
        {"atan2", F2::Atan2}, {"log", F2::LogBase}, {"mod", F2::Mod}, {"parallel", F2::Parallel},
        {"polar", F2::Polar}, {"phasor", F2::Polar}, {"min", F2::Min}, {"max", F2::Max},
    };
    auto it = table.find(name);
    return it == table.end() ? -1 : static_cast<int>(it->second);
}

constexpr double kPi = 3.141592653589793238462643383279502884;

// Returns false only for factorial outside its real, non-negative domain.
inline bool applyFunc1(int id, std::complex<double> z, double degToRad, double radToDeg,
                       std::complex<double>& out) {
    switch (static_cast<F1>(id)) {
        case F1::Sin: out = std::sin(z * degToRad); return true;
        case F1::Cos: out = std::cos(z * degToRad); return true;
        case F1::Tan: out = std::tan(z * degToRad); return true;
        case F1::Sec: out = 1.0 / std::cos(z * degToRad); return true;
        case F1::Csc: out = 1.0 / std::sin(z * degToRad); return true;
        case F1::Cot: out = std::cos(z * degToRad) / std::sin(z * degToRad); return true;
        case F1::Asin: out = std::asin(z) * radToDeg; return true;
        case F1::Acos: out = std::acos(z) * radToDeg; return true;
        case F1::Atan: out = std::atan(z) * radToDeg; return true;
        case F1::Sinh: out = std::sinh(z); return true;
        case F1::Cosh: out = std::cosh(z); return true;
        case F1::Tanh: out = std::tanh(z); return true;
        case F1::Asinh: out = std::asinh(z); return true;
        case F1::Acosh: out = std::acosh(z); return true;
        case F1::Atanh: out = std::atanh(z); return true;
        case F1::Exp: out = std::exp(z); return true;
        case F1::Ln: out = std::log(z); return true;
        case F1::Log10: out = std::log10(z); return true;
        case F1::Log2: out = std::log(z) / std::log(2.0); return true;
        case F1::Sqrt: out = std::sqrt(z); return true;
        case F1::Cbrt:
            if (std::abs(z.imag()) < 1e-15) out = {std::cbrt(z.real()), 0.0};
            else out = std::pow(z, 1.0 / 3.0);
            return true;
        case F1::Abs: out = {std::abs(z), 0.0}; return true;
        case F1::Arg: out = {std::arg(z) * radToDeg, 0.0}; return true;
        case F1::Re: out = {z.real(), 0.0}; return true;
        case F1::Im: out = {z.imag(), 0.0}; return true;
        case F1::Conj: out = std::conj(z); return true;
        case F1::Db20: out = {20.0 * std::log10(std::abs(z)), 0.0}; return true;
        case F1::Db10: out = {10.0 * std::log10(std::abs(z)), 0.0}; return true;
        case F1::Floor: out = {std::floor(z.real()), 0.0}; return true;
        case F1::Ceil: out = {std::ceil(z.real()), 0.0}; return true;
        case F1::Round: out = {std::round(z.real()), 0.0}; return true;
        case F1::Sign: {
            double r = z.real();
            out = {r > 0 ? 1.0 : (r < 0 ? -1.0 : 0.0), 0.0};
            return true;
        }
        case F1::Deg: out = {z.real() * 180.0 / kPi, 0.0}; return true;
        case F1::Rad: out = {z.real() * kPi / 180.0, 0.0}; return true;
        case F1::Factorial:
            if (std::abs(z.imag()) < 1e-15 && z.real() >= 0.0) {
                out = {std::tgamma(z.real() + 1.0), 0.0};
                return true;
            }
            return false;
    }
    return false;
}

inline void applyFunc2(int id, std::complex<double> a, std::complex<double> b, double degToRad,
                       double radToDeg, std::complex<double>& out) {
    switch (static_cast<F2>(id)) {
        case F2::Atan2: out = {std::atan2(a.real(), b.real()) * radToDeg, 0.0}; return;
        case F2::LogBase: out = std::log(a) / std::log(b); return;
        case F2::Mod: out = {std::fmod(a.real(), b.real()), 0.0}; return;
        case F2::Parallel: {
            double ma = std::abs(a), mb = std::abs(b);
            if (ma == 0.0 || mb == 0.0) { out = {0.0, 0.0}; return; }
            double scale = std::max(ma, mb);
            std::complex<double> sa = a / scale, sb = b / scale;
            out = scale * (sa * sb) / (sa + sb);
            return;
        }
        case F2::Polar: out = std::polar(a.real(), b.real() * degToRad); return;
        case F2::Min: out = {std::min(a.real(), b.real()), 0.0}; return;
        case F2::Max: out = {std::max(a.real(), b.real()), 0.0}; return;
    }
}

inline std::complex<double> applyPow(std::complex<double> b, std::complex<double> p) {
    // Fast & accurate integer power
    if (std::abs(p.imag()) < 1e-15 && std::abs(p.real() - std::round(p.real())) < 1e-15 &&
        std::abs(p.real()) <= 1000) {
        int n = static_cast<int>(std::round(p.real()));
        if (n == 0) return {1.0, 0.0};
        bool negExp = n < 0;
        int k = std::abs(n);
        std::complex<double> res(1.0, 0.0), base = b;
        while (k > 0) {
            if (k & 1) res *= base;
            base *= base;
            k >>= 1;
        }
        return negExp ? (std::complex<double>(1.0, 0.0) / res) : res;
    }
    // Real non-negative base with real power stays real; otherwise principal complex branch
    if (std::abs(b.imag()) < 1e-15 && std::abs(p.imag()) < 1e-15 && b.real() >= 0.0) {
        return {std::pow(b.real(), p.real()), 0.0};
    }
    return std::pow(b, p);
}

} // namespace numops
} // namespace scalar
