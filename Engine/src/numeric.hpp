#pragma once

#include "ast.hpp"

#include <complex>
#include <cstdint>
#include <string>
#include <vector>

namespace scalar {

// Compiled numeric evaluator for hot loops (plot sampling, Bode sweeps, quadrature, root scans).
//
// compile() flattens an expression into a small stack-machine program once: function names become
// opcodes, context variables are inlined, and every subtree that does not depend on the sweep
// variable is folded to a constant. eval() then runs the program for each sample point.
//
// Results are bit-for-bit identical to evalComplexWithVar(): both share the same per-node math
// (see numeric.cpp), evaluate operands in the same order, and fail in the same cases. An
// expression that evalComplexWithVar() could never evaluate (unknown symbol or function,
// non-numeric node) compiles to a program whose eval() always returns false.
class NumericProgram {
public:
    // var may be nullptr (no sweep variable). The program keeps no reference to e or ctx.
    static NumericProgram compile(const ExprPtr& e, const std::string* var, const EvalContext& ctx);

    bool eval(std::complex<double> x, std::complex<double>& out) const;

    // Real-valued convenience used by plotting/root finding: NaN when evaluation fails or the
    // result has |imag| > imagTol.
    double evalReal(double x, double imagTol) const;

    bool alwaysFails() const { return alwaysFails_; }

    enum class Op : uint8_t { Const, Var, Add, Mul, Pow, Func1, Func2 };

    struct Instr {
        Op op;
        uint8_t fn;   // function id for Func1/Func2
        uint32_t arg; // const index (Const) or operand count (Add/Mul)
    };

private:
    std::vector<Instr> code_;
    std::vector<std::complex<double>> consts_;
    size_t maxStack_ = 0;
    bool alwaysFails_ = false;
    bool isConstant_ = false;
    std::complex<double> constValue_{0.0, 0.0};
    double degToRad_ = 1.0;
    double radToDeg_ = 1.0;
    mutable std::vector<std::complex<double>> stack_;

    friend struct NumericCompiler;
};

} // namespace scalar
