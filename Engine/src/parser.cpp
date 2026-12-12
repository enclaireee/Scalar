#include "parser.hpp"

#include <cctype>
#include <cmath>
#include <limits>
#include <sstream>
#include <stdexcept>
#include <vector>

namespace scalar {

namespace {

enum class TokKind {
    End,
    Number,
    Ident,
    Plus,
    Minus,
    Star,
    Slash,
    Percent,
    Caret,
    Bang,
    Parallel, // ||
    Angle,    // ∠
    Degree,   // °
    Eq,       // =
    LParen,
    RParen,
    LBracket,
    RBracket,
    Comma,
    Pipe      // | for abs? (not ambiguous with ||)
};

struct Token {
    TokKind kind = TokKind::End;
    std::string text;
    ExprPtr numVal;
    size_t pos = 0;
};

static bool isKnownFunc(const std::string& s) {
    static const std::set<std::string> funcs = {
        "sin", "cos", "tan", "sec", "csc", "cot",
        "asin", "acos", "atan", "atan2", "arcsin", "arccos", "arctan",
        "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
        "exp", "ln", "log", "log10", "log2", "sqrt", "cbrt",
        "abs", "mag", "arg", "phase", "re", "real", "im", "imag", "conj",
        "floor", "ceil", "round", "sign", "sgn", "mod", "min", "max",
        "gcd", "lcm", "factorial", "nCr", "nPr", "comb", "perm",
        "db", "db10", "db20", "polar", "phasor", "rect", "parallel",
        "diff", "deriv", "d", "int", "integrate", "solve", "roots",
        "factor", "expand", "simplify", "partfrac", "limit", "lim",
        "taylor", "series", "sum", "prod",
        "laplace", "ilaplace", "invlaplace",
        "det", "inv", "transpose", "T", "trace", "tr", "rref", "rank",
        "eigenvals", "eigen", "eig", "norm", "dot", "cross", "eye", "zeros", "poles",
        "dcgain", "evalf", "approx", "N", "deg", "rad"
    };
    return funcs.count(s) > 0;
}

static ExprPtr parseDecimalToExpr(const std::string& numStr) {
    // Parse [digits][.digits][e[+-]digits] into exact mpq_class if exponent in [-18, 18], else Real
    size_t ePos = numStr.find_first_of("eE");
    std::string mant = (ePos == std::string::npos) ? numStr : numStr.substr(0, ePos);
    long exp10 = 0;
    bool expOverflow = false;
    if (ePos != std::string::npos) {
        try {
            exp10 = std::stol(numStr.substr(ePos + 1));
        } catch (const std::out_of_range&) {
            expOverflow = true;
            std::string expPart = numStr.substr(ePos + 1);
            bool negExp = !expPart.empty() && expPart[0] == '-';
            return negExp ? Expr::makeInt(0)
                          : Expr::makeReal(std::numeric_limits<double>::infinity());
        }
    }
    size_t dotPos = mant.find('.');
    std::string digits;
    if (dotPos == std::string::npos) {
        digits = mant;
    } else {
        digits = mant.substr(0, dotPos) + mant.substr(dotPos + 1);
        exp10 -= static_cast<long>(mant.size() - dotPos - 1);
    }
    // Strip leading zeros
    size_t firstNonZero = digits.find_first_not_of('0');
    if (firstNonZero == std::string::npos) {
        return Expr::makeInt(0);
    }
    digits = digits.substr(firstNonZero);

    if (!expOverflow && exp10 >= -18 && exp10 <= 18 && digits.size() <= 40) {
        mpz_class num(digits, 10);
        mpz_class den(1);
        if (exp10 > 0) {
            mpz_class pow10;
            mpz_ui_pow_ui(pow10.get_mpz_t(), 10, static_cast<unsigned long>(exp10));
            num *= pow10;
        } else if (exp10 < 0) {
            mpz_ui_pow_ui(den.get_mpz_t(), 10, static_cast<unsigned long>(-exp10));
        }
        mpq_class q(num, den);
        q.canonicalize();
        return Expr::makeRat(q);
    }
    try {
        return Expr::makeReal(std::stod(numStr));
    } catch (const std::out_of_range&) {
        if (exp10 < 0) return Expr::makeReal(0.0);
        return Expr::makeReal(std::numeric_limits<double>::infinity());
    }
}

static std::vector<Token> tokenize(const std::string& s,
                                   const std::set<std::string>& knownVars,
                                   const std::set<std::string>& knownFuncs) {
    std::vector<Token> toks;
    size_t i = 0;
    const size_t n = s.size();

    auto matchUTF8 = [&](const char* seq) -> bool {
        size_t len = std::strlen(seq);
        if (i + len <= n && s.compare(i, len, seq) == 0) {
            i += len;
            return true;
        }
        return false;
    };

    while (i < n) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        if (std::isspace(c)) { ++i; continue; }

        size_t start = i;

        // UTF-8 math symbols
        if (matchUTF8("\xC3\x97")) { toks.push_back({TokKind::Star, "*", nullptr, start}); continue; }     // ×
        if (matchUTF8("\xC3\xB7")) { toks.push_back({TokKind::Slash, "/", nullptr, start}); continue; }    // ÷
        if (matchUTF8("\xE2\x88\x92")) { toks.push_back({TokKind::Minus, "-", nullptr, start}); continue; } // −
        if (matchUTF8("\xCF\x80")) { toks.push_back({TokKind::Ident, "pi", nullptr, start}); continue; }   // π
        if (matchUTF8("\xE2\x88\x9E")) { toks.push_back({TokKind::Ident, "inf", nullptr, start}); continue; } // ∞
        if (matchUTF8("\xE2\x88\x9A")) { toks.push_back({TokKind::Ident, "sqrt", nullptr, start}); continue; } // √
        if (matchUTF8("\xE2\x88\xA0")) { toks.push_back({TokKind::Angle, "∠", nullptr, start}); continue; } // ∠
        if (matchUTF8("\xC2\xB0")) { toks.push_back({TokKind::Degree, "°", nullptr, start}); continue; }   // °
        if (matchUTF8("\xC2\xB7")) { toks.push_back({TokKind::Star, "*", nullptr, start}); continue; }     // ·

        // Numbers: hex 0x, bin 0b, oct 0o, or decimal
        if (std::isdigit(c) || (c == '.' && i + 1 < n && std::isdigit(static_cast<unsigned char>(s[i + 1])))) {
            if (c == '0' && i + 1 < n && (s[i + 1] == 'x' || s[i + 1] == 'X')) {
                i += 2;
                size_t dStart = i;
                while (i < n && std::isxdigit(static_cast<unsigned char>(s[i]))) ++i;
                if (i == dStart) throw std::runtime_error("Invalid hex literal");
                mpz_class val(s.substr(dStart, i - dStart), 16);
                toks.push_back({TokKind::Number, s.substr(start, i - start), Expr::makeMPZ(val), start});
                continue;
            }
            if (c == '0' && i + 1 < n && (s[i + 1] == 'b' || s[i + 1] == 'B')) {
                i += 2;
                size_t dStart = i;
                while (i < n && (s[i] == '0' || s[i] == '1')) ++i;
                if (i == dStart) throw std::runtime_error("Invalid binary literal");
                mpz_class val(s.substr(dStart, i - dStart), 2);
                toks.push_back({TokKind::Number, s.substr(start, i - start), Expr::makeMPZ(val), start});
                continue;
            }
            if (c == '0' && i + 1 < n && (s[i + 1] == 'o' || s[i + 1] == 'O')) {
                i += 2;
                size_t dStart = i;
                while (i < n && s[i] >= '0' && s[i] <= '7') ++i;
                if (i == dStart) throw std::runtime_error("Invalid octal literal");
                mpz_class val(s.substr(dStart, i - dStart), 8);
                toks.push_back({TokKind::Number, s.substr(start, i - start), Expr::makeMPZ(val), start});
                continue;
            }

            while (i < n && std::isdigit(static_cast<unsigned char>(s[i]))) ++i;
            if (i < n && s[i] == '.') {
                ++i;
                while (i < n && std::isdigit(static_cast<unsigned char>(s[i]))) ++i;
            }
            if (i < n && (s[i] == 'e' || s[i] == 'E')) {
                size_t save = i;
                ++i;
                if (i < n && (s[i] == '+' || s[i] == '-')) ++i;
                if (i < n && std::isdigit(static_cast<unsigned char>(s[i]))) {
                    while (i < n && std::isdigit(static_cast<unsigned char>(s[i]))) ++i;
                } else {
                    i = save; // e.g., 2e means 2 * e
                }
            }

            std::string numStr = s.substr(start, i - start);
            ExprPtr val = parseDecimalToExpr(numStr);

            // Check optional SI engineering suffix (k, M, G, T, u, µ, n, p, f) when not followed by alpha and not in knownVars
            int siExp = 0;
            size_t suffixLen = 0;
            if (i < n) {
                char sc = s[i];
                bool nextIsIdent = (i + 1 < n) && (std::isalnum(static_cast<unsigned char>(s[i + 1])) || s[i + 1] == '_');
                if (!nextIsIdent) {
                    std::string oneChar(1, sc);
                    if (knownVars.count(oneChar) == 0 && knownFuncs.count(oneChar) == 0) {
                        if (sc == 'k') { siExp = 3; suffixLen = 1; }
                        else if (sc == 'M') { siExp = 6; suffixLen = 1; }
                        else if (sc == 'G') { siExp = 9; suffixLen = 1; }
                        else if (sc == 'T') { siExp = 12; suffixLen = 1; }
                        else if (sc == 'u') { siExp = -6; suffixLen = 1; }
                        else if (sc == 'n') { siExp = -9; suffixLen = 1; }
                        else if (sc == 'p') { siExp = -12; suffixLen = 1; }
                        else if (sc == 'f') { siExp = -15; suffixLen = 1; }
                    }
                }
                if (suffixLen == 0 && i + 2 <= n && s.compare(i, 2, "\xC2\xB5") == 0) {
                    siExp = -6;
                    suffixLen = 2;
                }
            }
            if (suffixLen > 0) {
                i += suffixLen;
                if (val->kind == ExprKind::Rational) {
                    mpz_class scale;
                    mpz_ui_pow_ui(scale.get_mpz_t(), 10, static_cast<unsigned long>(std::abs(siExp)));
                    mpq_class q = val->rat;
                    if (siExp > 0) q *= scale;
                    else q /= scale;
                    q.canonicalize();
                    val = Expr::makeRat(q);
                } else {
                    val = Expr::makeReal(val->realVal * std::pow(10.0, siExp));
                }
            }

            toks.push_back({TokKind::Number, s.substr(start, i - start), val, start});
            continue;
        }

        // Identifiers
        if (std::isalpha(c) || c == '_') {
            while (i < n && (std::isalnum(static_cast<unsigned char>(s[i])) || s[i] == '_')) ++i;
            std::string id = s.substr(start, i - start);
            toks.push_back({TokKind::Ident, id, nullptr, start});
            continue;
        }

        // Operators & delimiters
        if (c == '+') { toks.push_back({TokKind::Plus, "+", nullptr, start}); ++i; continue; }
        if (c == '-') { toks.push_back({TokKind::Minus, "-", nullptr, start}); ++i; continue; }
        if (c == '*') {
            if (i + 1 < n && s[i + 1] == '*') {
                toks.push_back({TokKind::Caret, "**", nullptr, start});
                i += 2;
            } else {
                toks.push_back({TokKind::Star, "*", nullptr, start});
                ++i;
            }
            continue;
        }
        if (c == '/') { toks.push_back({TokKind::Slash, "/", nullptr, start}); ++i; continue; }
        if (c == '%') { toks.push_back({TokKind::Percent, "%", nullptr, start}); ++i; continue; }
        if (c == '^') { toks.push_back({TokKind::Caret, "^", nullptr, start}); ++i; continue; }
        if (c == '!') { toks.push_back({TokKind::Bang, "!", nullptr, start}); ++i; continue; }
        if (c == '|') {
            if (i + 1 < n && s[i + 1] == '|') {
                toks.push_back({TokKind::Parallel, "||", nullptr, start});
                i += 2;
            } else {
                toks.push_back({TokKind::Pipe, "|", nullptr, start});
                ++i;
            }
            continue;
        }
        if (c == '=') {
            if (i + 1 < n && s[i + 1] == '=') { i += 2; } else { ++i; }
            toks.push_back({TokKind::Eq, "=", nullptr, start});
            continue;
        }
        if (c == '(') { toks.push_back({TokKind::LParen, "(", nullptr, start}); ++i; continue; }
        if (c == ')') { toks.push_back({TokKind::RParen, ")", nullptr, start}); ++i; continue; }
        if (c == '[') { toks.push_back({TokKind::LBracket, "[", nullptr, start}); ++i; continue; }
        if (c == ']') { toks.push_back({TokKind::RBracket, "]", nullptr, start}); ++i; continue; }
        if (c == ',') { toks.push_back({TokKind::Comma, ",", nullptr, start}); ++i; continue; }

        throw std::runtime_error(std::string("Unexpected character: '") + s[i] + "'");
    }

    toks.push_back({TokKind::End, "", nullptr, n});
    return toks;
}

class Parser {
public:
    Parser(std::vector<Token> toks,
           const std::set<std::string>& knownVars,
           bool degMode,
           const std::set<std::string>& knownFuncs)
        : toks_(std::move(toks)), knownVars_(knownVars), knownFuncs_(knownFuncs), degMode_(degMode) {}

    ExprPtr parse() {
        ExprPtr e = parseEquation();
        if (peek().kind != TokKind::End) {
            throw std::runtime_error("Unexpected token '" + peek().text + "'");
        }
        return e;
    }

private:
    std::vector<Token> toks_;
    const std::set<std::string>& knownVars_;
    const std::set<std::string>& knownFuncs_;
    bool degMode_;
    size_t pos_ = 0;
    int depth_ = 0;
    static constexpr int kMaxDepth = 256;

    struct DepthGuard {
        int& d;
        explicit DepthGuard(int& depth) : d(depth) {
            if (++d > kMaxDepth) {
                throw std::runtime_error("Expression nesting too deep");
            }
        }
        ~DepthGuard() { --d; }
    };

    const Token& peek(size_t offset = 0) const {
        if (pos_ + offset >= toks_.size()) return toks_.back();
        return toks_[pos_ + offset];
    }

    const Token& consume() {
        const Token& t = peek();
        if (pos_ + 1 < toks_.size()) ++pos_;
        return t;
    }

    bool match(TokKind k) {
        if (peek().kind == k) { consume(); return true; }
        return false;
    }

    ExprPtr parseEquation() {
        DepthGuard dg(depth_);
        ExprPtr lhs = parseAdd();
        if (match(TokKind::Eq)) {
            ExprPtr rhs = parseAdd();
            return Expr::makeEq(lhs, rhs);
        }
        return lhs;
    }

    ExprPtr parseAdd() {
        ExprPtr left = parseMul();
        while (peek().kind == TokKind::Plus || peek().kind == TokKind::Minus) {
            TokKind op = consume().kind;
            ExprPtr right = parseMul();
            if (op == TokKind::Plus) left = add(left, right);
            else left = sub(left, right);
        }
        return left;
    }

    bool canStartImplicitMul(TokKind k) const {
        return k == TokKind::Ident || k == TokKind::LParen || k == TokKind::Number;
    }

    ExprPtr parseMul() {
        ExprPtr left = parseUnary();
        while (true) {
            TokKind k = peek().kind;
            if (k == TokKind::Star) {
                consume();
                left = mul(left, parseUnary());
            } else if (k == TokKind::Slash) {
                consume();
                left = divExpr(left, parseUnary());
            } else if (k == TokKind::Percent) {
                consume();
                left = Expr::makeFunc("mod", {left, parseUnary()});
            } else if (k == TokKind::Parallel) {
                consume();
                left = Expr::makeFunc("parallel", {left, parseUnary()});
            } else if (canStartImplicitMul(k)) {
                // Implicit multiplication (e.g., 2x, 2(x+1), (x+1)(x-1), 2sin(x), 3j)
                left = mul(left, parsePower());
            } else {
                break;
            }
        }
        return left;
    }

    ExprPtr parseUnary() {
        DepthGuard dg(depth_);
        if (match(TokKind::Plus)) return parseUnary();
        if (match(TokKind::Minus)) return neg(parseUnary());
        return parsePower();
    }

    ExprPtr parsePower() {
        ExprPtr base = parsePostfix();
        if (match(TokKind::Caret)) {
            ExprPtr exp = parseUnary(); // right-associative, allows x^-2
            return powExpr(base, exp);
        }
        if (match(TokKind::Angle)) {
            ExprPtr ang = parseUnary();
            return Expr::makeFunc("polar", {base, ang});
        }
        return base;
    }

    ExprPtr parsePostfix() {
        ExprPtr e = parsePrimary();
        while (true) {
            if (match(TokKind::Bang)) {
                e = Expr::makeFunc("factorial", {e});
            } else if (match(TokKind::Degree)) {
                if (!degMode_) {
                    e = mul(e, divExpr(Expr::makeSym("pi"), Expr::makeInt(180)));
                }
            } else {
                break;
            }
        }
        return e;
    }

    ExprPtr parsePrimary() {
        const Token& t = peek();
        if (t.kind == TokKind::Number) {
            consume();
            return t.numVal;
        }
        if (t.kind == TokKind::Ident) {
            std::string name = consume().text;

            // Normalize function aliases (only when not shadowed by a user-defined function)
            bool isUserFunc = knownFuncs_.count(name) > 0;
            if (!isUserFunc) {
                if (name == "arcsin") name = "asin";
                else if (name == "arccos") name = "acos";
                else if (name == "arctan") name = "atan";
                else if (name == "deriv") name = "diff";
                else if (name == "lim") name = "limit";
                else if (name == "invlaplace") name = "ilaplace";
                else if (name == "tr") name = "trace";
                else if (name == "N") name = "evalf";
                else if (name == "comb") name = "nCr";
                else if (name == "perm") name = "nPr";
                else if (name == "LN" || name == "Ln") name = "ln";
                else if (name == "LOG" || name == "Log") name = "log";
                else if (name == "LOG10" || name == "Log10") name = "log10";
                else if (name == "LOG2" || name == "Log2") name = "log2";
            }

            // Subscripted base logarithm: log_2(8), log_10(100), log_b(x)
            if (!isUserFunc && name.size() > 4 &&
                (name.rfind("log_", 0) == 0 || name.rfind("LOG_", 0) == 0 || name.rfind("Log_", 0) == 0) &&
                peek().kind == TokKind::LParen) {
                std::string baseRaw = name.substr(4);
                consume(); // '('
                std::vector<ExprPtr> args;
                if (peek().kind != TokKind::RParen) {
                    args.push_back(parseEquation());
                    while (match(TokKind::Comma)) {
                        args.push_back(parseEquation());
                    }
                }
                if (!match(TokKind::RParen)) {
                    throw std::runtime_error("Expected ')' after arguments to " + name);
                }
                if (args.size() == 1) {
                    if (baseRaw == "2") return Expr::makeFunc("log2", std::move(args));
                    if (baseRaw == "10") return Expr::makeFunc("log10", std::move(args));
                    ExprPtr baseExpr = parseExpr(baseRaw, knownVars_, degMode_, knownFuncs_);
                    return Expr::makeFunc("log", {args[0], baseExpr});
                }
                return Expr::makeFunc(name, std::move(args));
            }

            // Function call?
            if (peek().kind == TokKind::LParen && (isKnownFunc(name) || isUserFunc || knownVars_.count(name) == 0)) {
                // Distinguish f(x) vs x(x+1): single-letter non-function variable followed by '(' is implicit mul!
                if (!isKnownFunc(name) && !isUserFunc && name.size() == 1 && name != "d" && name != "N" && name != "T") {
                    // Single letter variable like x(x+1) -> return symbol, let parseMul handle implicit mul
                    if ((name == "j" || name == "i") && knownVars_.count(name) == 0) {
                        return Expr::makeSym("i");
                    }
                    return Expr::makeSym(name);
                }
                consume(); // '('
                std::vector<ExprPtr> args;
                if (peek().kind != TokKind::RParen) {
                    args.push_back(parseEquation());
                    while (match(TokKind::Comma)) {
                        args.push_back(parseEquation());
                    }
                }
                if (!match(TokKind::RParen)) {
                    throw std::runtime_error("Expected ')' after arguments to " + name);
                }
                return Expr::makeFunc(name, std::move(args));
            }

            // Imaginary unit canonicalization: j -> i (unless j is an explicit variable)
            if (name == "j" && knownVars_.count("j") == 0) {
                return Expr::makeSym("i");
            }
            if (name == "oo") {
                return Expr::makeSym("inf");
            }
            return Expr::makeSym(name);
        }
        if (match(TokKind::LParen)) {
            ExprPtr inner = parseEquation();
            if (!match(TokKind::RParen)) {
                throw std::runtime_error("Expected ')'");
            }
            return inner;
        }
        if (match(TokKind::LBracket)) {
            std::vector<ExprPtr> elems;
            if (peek().kind != TokKind::RBracket) {
                elems.push_back(parseEquation());
                while (match(TokKind::Comma)) {
                    elems.push_back(parseEquation());
                }
            }
            if (!match(TokKind::RBracket)) {
                throw std::runtime_error("Expected ']'");
            }
            // Check if all elements are Lists of the same non-zero size -> Matrix!
            if (!elems.empty() && elems[0]->kind == ExprKind::List && !elems[0]->args.empty()) {
                size_t cols = elems[0]->args.size();
                bool isMat = true;
                for (const auto& row : elems) {
                    if (row->kind != ExprKind::List || row->args.size() != cols) {
                        isMat = false;
                        break;
                    }
                }
                if (isMat) {
                    std::vector<ExprPtr> flat;
                    flat.reserve(elems.size() * cols);
                    for (const auto& row : elems) {
                        for (const auto& cell : row->args) flat.push_back(cell);
                    }
                    return Expr::makeMatrix(elems.size(), cols, std::move(flat));
                }
            }
            return Expr::makeList(std::move(elems));
        }

        throw std::runtime_error("Unexpected token '" + t.text + "' in expression");
    }
};

} // namespace

ExprPtr parseExpr(const std::string& input,
                  const std::set<std::string>& knownVars,
                  bool degMode,
                  const std::set<std::string>& knownFuncs) {
    auto toks = tokenize(input, knownVars, knownFuncs);
    Parser p(std::move(toks), knownVars, degMode, knownFuncs);
    return p.parse();
}

} // namespace scalar
