#include "numeric.hpp"
#include "numeric_ops.hpp"

#include <limits>
#include <set>

namespace scalar {

namespace {

// Result of compiling one subtree: either folded to a constant, or code was emitted that
// leaves exactly one value on the stack. `fails` means the subtree can never be evaluated.
struct Piece {
    bool fails = false;
    bool isConst = false;
    std::complex<double> value{0.0, 0.0};
};

} // namespace

struct NumericCompiler {
    NumericProgram& prog;
    const std::string* var;
    const EvalContext& ctx;
    std::set<std::string> resolving; // context variables currently being inlined (cycle guard)

    void emit(NumericProgram::Op op, uint8_t fn, uint32_t arg) {
        prog.code_.push_back({op, fn, arg});
    }

    // Compile operands in order. A node whose operands are all constant is folded at compile time
    // with the same math the runtime uses; otherwise constant operands are emitted as Const ops in
    // their original positions so the runtime sees the same operand sequence as the tree walker.
    template <typename F>
    Piece compileNary(const std::vector<ExprPtr>& args, F&& combine, NumericProgram::Op op, uint8_t fn) {
        std::vector<Piece> pieces;
        std::vector<size_t> codeStart;
        pieces.reserve(args.size());
        codeStart.reserve(args.size() + 1);
        bool allConst = true;
        for (const auto& a : args) {
            codeStart.push_back(prog.code_.size());
            Piece p = compile(a);
            if (p.fails) return p;
            allConst = allConst && p.isConst;
            pieces.push_back(p);
        }
        codeStart.push_back(prog.code_.size());
        if (allConst) {
            Piece r;
            std::vector<std::complex<double>> vals;
            vals.reserve(pieces.size());
            for (const auto& p : pieces) vals.push_back(p.value);
            if (!combine(vals, r.value)) {
                r.fails = true;
                return r;
            }
            r.isConst = true;
            return r;
        }
        // Rebuild this node's code: each non-constant child's code slice in order, with a Const op
        // in place of every folded child.
        std::vector<NumericProgram::Instr> rebuilt;
        rebuilt.reserve(codeStart.back() - codeStart.front() + args.size() + 1);
        for (size_t i = 0; i < args.size(); ++i) {
            if (pieces[i].isConst) {
                prog.consts_.push_back(pieces[i].value);
                rebuilt.push_back({NumericProgram::Op::Const, 0, static_cast<uint32_t>(prog.consts_.size() - 1)});
            } else {
                rebuilt.insert(rebuilt.end(), prog.code_.begin() + codeStart[i], prog.code_.begin() + codeStart[i + 1]);
            }
        }
        rebuilt.push_back({op, fn, static_cast<uint32_t>(args.size())});
        prog.code_.resize(codeStart.front());
        prog.code_.insert(prog.code_.end(), rebuilt.begin(), rebuilt.end());
        return Piece{};
    }

    Piece compileSymbol(const ExprPtr& e) {
        Piece p;
        if (var && e->name == *var) {
            emit(NumericProgram::Op::Var, 0, 0);
            return p;
        }
        if (e->name == "pi") { p.isConst = true; p.value = {PI, 0.0}; return p; }
        if (e->name == "e") { p.isConst = true; p.value = {E_CONST, 0.0}; return p; }
        if (e->name == "i") { p.isConst = true; p.value = {0.0, 1.0}; return p; }
        if (e->name == "inf" || e->name == "oo") {
            p.isConst = true;
            p.value = {std::numeric_limits<double>::infinity(), 0.0};
            return p;
        }
        auto it = ctx.vars.find(e->name);
        if (it == ctx.vars.end() || resolving.count(e->name)) {
            // Unbound symbol, or a cyclic variable definition: never evaluable.
            p.fails = true;
            return p;
        }
        resolving.insert(e->name);
        Piece r = compile(it->second);
        resolving.erase(e->name);
        return r;
    }

    Piece compile(const ExprPtr& e) {
        Piece p;
        if (!e) { p.fails = true; return p; }
        switch (e->kind) {
            case ExprKind::Rational:
                p.isConst = true;
                p.value = {e->rat.get_d(), 0.0};
                return p;
            case ExprKind::Real:
                p.isConst = true;
                p.value = {e->realVal, 0.0};
                return p;
            case ExprKind::Symbol:
                return compileSymbol(e);
            case ExprKind::Add:
                return compileNary(e->args, [](const std::vector<std::complex<double>>& v, std::complex<double>& out) {
                    std::complex<double> acc(0.0, 0.0);
                    for (const auto& x : v) acc += x;
                    out = acc;
                    return true;
                }, NumericProgram::Op::Add, 0);
            case ExprKind::Mul:
                return compileNary(e->args, [](const std::vector<std::complex<double>>& v, std::complex<double>& out) {
                    std::complex<double> acc(1.0, 0.0);
                    for (const auto& x : v) acc *= x;
                    out = acc;
                    return true;
                }, NumericProgram::Op::Mul, 0);
            case ExprKind::Pow:
                return compileNary(e->args, [](const std::vector<std::complex<double>>& v, std::complex<double>& out) {
                    out = numops::applyPow(v[0], v[1]);
                    return true;
                }, NumericProgram::Op::Pow, 0);
            case ExprKind::Func: {
                double degToRad = prog.degToRad_, radToDeg = prog.radToDeg_;
                if (e->args.size() == 1) {
                    int id = numops::func1Id(e->name);
                    if (id < 0) { p.fails = true; return p; }
                    return compileNary(e->args, [id, degToRad, radToDeg](const std::vector<std::complex<double>>& v, std::complex<double>& out) {
                        return numops::applyFunc1(id, v[0], degToRad, radToDeg, out);
                    }, NumericProgram::Op::Func1, static_cast<uint8_t>(id));
                }
                if (e->args.size() == 2) {
                    int id = numops::func2Id(e->name);
                    if (id < 0) { p.fails = true; return p; }
                    return compileNary(e->args, [id, degToRad, radToDeg](const std::vector<std::complex<double>>& v, std::complex<double>& out) {
                        numops::applyFunc2(id, v[0], v[1], degToRad, radToDeg, out);
                        return true;
                    }, NumericProgram::Op::Func2, static_cast<uint8_t>(id));
                }
                p.fails = true;
                return p;
            }
            default:
                p.fails = true;
                return p;
        }
    }
};

NumericProgram NumericProgram::compile(const ExprPtr& e, const std::string* var, const EvalContext& ctx) {
    NumericProgram prog;
    prog.degToRad_ = ctx.degMode ? (PI / 180.0) : 1.0;
    prog.radToDeg_ = ctx.degMode ? (180.0 / PI) : 1.0;
    NumericCompiler c{prog, var, ctx, {}};
    Piece root = c.compile(e);
    if (root.fails) {
        prog.code_.clear();
        prog.alwaysFails_ = true;
        return prog;
    }
    if (root.isConst) {
        prog.code_.clear();
        prog.isConstant_ = true;
        prog.constValue_ = root.value;
        return prog;
    }
    // Exact stack bound by simulation
    size_t sp = 0, maxSp = 0;
    for (const auto& ins : prog.code_) {
        switch (ins.op) {
            case Op::Const:
            case Op::Var: ++sp; break;
            case Op::Add:
            case Op::Mul: sp = sp - ins.arg + 1; break;
            case Op::Pow:
            case Op::Func2: sp -= 1; break;
            case Op::Func1: break;
        }
        if (sp > maxSp) maxSp = sp;
    }
    prog.maxStack_ = maxSp;
    prog.stack_.resize(maxSp + 1);
    return prog;
}

bool NumericProgram::eval(std::complex<double> x, std::complex<double>& out) const {
    if (alwaysFails_) return false;
    if (isConstant_) {
        out = constValue_;
        return true;
    }
    std::complex<double>* st = stack_.data();
    size_t sp = 0;
    for (const auto& ins : code_) {
        switch (ins.op) {
            case Op::Const:
                st[sp++] = consts_[ins.arg];
                break;
            case Op::Var:
                st[sp++] = x;
                break;
            case Op::Add: {
                size_t base = sp - ins.arg;
                std::complex<double> acc(0.0, 0.0);
                for (size_t k = base; k < sp; ++k) acc += st[k];
                st[base] = acc;
                sp = base + 1;
                break;
            }
            case Op::Mul: {
                size_t base = sp - ins.arg;
                std::complex<double> acc(1.0, 0.0);
                for (size_t k = base; k < sp; ++k) acc *= st[k];
                st[base] = acc;
                sp = base + 1;
                break;
            }
            case Op::Pow:
                st[sp - 2] = numops::applyPow(st[sp - 2], st[sp - 1]);
                --sp;
                break;
            case Op::Func1: {
                std::complex<double> r;
                if (!numops::applyFunc1(ins.fn, st[sp - 1], degToRad_, radToDeg_, r)) return false;
                st[sp - 1] = r;
                break;
            }
            case Op::Func2: {
                std::complex<double> r;
                numops::applyFunc2(ins.fn, st[sp - 2], st[sp - 1], degToRad_, radToDeg_, r);
                st[sp - 2] = r;
                --sp;
                break;
            }
        }
    }
    out = st[0];
    return true;
}

double NumericProgram::evalReal(double x, double imagTol) const {
    std::complex<double> z;
    if (!eval({x, 0.0}, z)) return std::numeric_limits<double>::quiet_NaN();
    if (std::abs(z.imag()) > imagTol) return std::numeric_limits<double>::quiet_NaN();
    return z.real();
}

} // namespace scalar
