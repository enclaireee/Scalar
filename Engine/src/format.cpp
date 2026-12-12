#include "format.hpp"

#include <algorithm>
#include <cmath>
#include <iomanip>
#include <sstream>

namespace scalar {

std::string formatDouble(double v, int precision) {
    if (!std::isfinite(v)) {
        if (std::isnan(v)) return "NaN";
        return v > 0 ? "inf" : "-inf";
    }
    if (v == 0.0) v = 0.0; // fold -0.0 without erasing tiny engineering values (e.g. 1f = 1e-15)
    if (precision < 1) precision = 1;
    if (precision > 15) precision = 15;
    std::ostringstream oss;
    oss << std::setprecision(precision) << v;
    std::string s = oss.str();
    if (s == "-0") s = "0";
    return s;
}

std::string formatComplexNumeric(std::complex<double> z, const std::string& imagUnit, int precision) {
    double re = z.real(), im = z.imag();
    if (std::isnan(re) || std::isnan(im)) return "NaN";
    double scale = std::max(std::abs(re), std::abs(im));
    if (scale > 0.0) {
        if (std::abs(re) < 1e-13 * scale) re = 0.0;
        if (std::abs(im) < 1e-13 * scale) im = 0.0;
    }
    if (im == 0.0) return formatDouble(re, precision);
    std::string imAbs = formatDouble(std::abs(im), precision);
    std::string imStr = (imAbs == "1") ? imagUnit : (imAbs + imagUnit);
    if (re == 0.0) return (im < 0 ? "-" : "") + imStr;
    return formatDouble(re, precision) + (im < 0 ? " - " : " + ") + imStr;
}

IntBases formatIntBases(const mpz_class& n) {
    IntBases b;
    b.dec = n.get_str(10);
    bool neg = n < 0;
    mpz_class a = abs(n);
    std::string prefix = neg ? "-" : "";
    std::string hx = a.get_str(16);
    for (char& c : hx) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    b.hex = prefix + "0x" + hx;
    b.bin = prefix + "0b" + a.get_str(2);
    b.oct = prefix + "0o" + a.get_str(8);
    return b;
}

namespace {

static bool isNegativeTerm(const ExprPtr& e, ExprPtr& posOut) {
    if (e->kind == ExprKind::Rational && e->rat < 0) {
        posOut = Expr::makeRat(-e->rat);
        return true;
    }
    if (e->kind == ExprKind::Real && e->realVal < 0.0) {
        posOut = Expr::makeReal(-e->realVal);
        return true;
    }
    if (e->kind == ExprKind::Mul && !e->args.empty()) {
        ExprPtr firstPos;
        if (isNegativeTerm(e->args[0], firstPos)) {
            std::vector<ExprPtr> fs;
            if (!firstPos->isOne()) fs.push_back(firstPos);
            for (size_t i = 1; i < e->args.size(); ++i) fs.push_back(e->args[i]);
            if (fs.empty()) posOut = Expr::makeInt(1);
            else if (fs.size() == 1) posOut = fs[0];
            else posOut = Expr::makeMul(std::move(fs));
            return true;
        }
    }
    return false;
}

static void splitNumDen(const ExprPtr& mulExpr, std::vector<ExprPtr>& numF, std::vector<ExprPtr>& denF) {
    for (const auto& f : mulExpr->args) {
        if (f->kind == ExprKind::Rational && f->rat.get_den() != 1) {
            if (f->rat.get_num() != 1) numF.push_back(Expr::makeMPZ(f->rat.get_num()));
            denF.push_back(Expr::makeMPZ(f->rat.get_den()));
        } else if (f->kind == ExprKind::Pow && f->args[1]->kind == ExprKind::Rational && f->args[1]->rat < 0) {
            mpq_class posExp = -f->args[1]->rat;
            if (posExp == 1) denF.push_back(f->args[0]);
            else denF.push_back(Expr::makePow(f->args[0], Expr::makeRat(posExp)));
        } else {
            numF.push_back(f);
        }
    }
}

static std::string toExactRec(const ExprPtr& e, const std::string& iu, int prec, int parentPrec);

static std::string joinMulExact(const std::vector<ExprPtr>& fs, const std::string& iu, int prec) {
    if (fs.empty()) return "1";
    std::string out;
    for (size_t i = 0; i < fs.size(); ++i) {
        if (i == 0 && fs[i]->isNegOne() && fs.size() > 1) {
            out += "-";
            continue;
        }
        std::string s = toExactRec(fs[i], iu, prec, 2);
        if (!out.empty() && out != "-") {
            // Omit * between number and i/j or single symbol if clean, else use *
            if (fs[i]->isImagUnit() && fs[i - 1]->isNumber()) {
                out += s;
            } else {
                out += "*" + s;
            }
        } else {
            out += s;
        }
    }
    return out;
}

static std::string toExactRec(const ExprPtr& e, const std::string& iu, int prec, int parentPrec) {
    if (!e) return "";
    switch (e->kind) {
        case ExprKind::Rational: {
            if (e->rat.get_den() == 1) return e->rat.get_num().get_str(10);
            std::string s = e->rat.get_num().get_str(10) + "/" + e->rat.get_den().get_str(10);
            return (parentPrec >= 3) ? ("(" + s + ")") : s;
        }
        case ExprKind::Real:
            return formatDouble(e->realVal, prec);
        case ExprKind::Symbol:
            if (e->name == "i") return iu;
            return e->name;
        case ExprKind::Add: {
            std::string out;
            for (size_t i = 0; i < e->args.size(); ++i) {
                ExprPtr pos;
                if (i == 0) {
                    out += toExactRec(e->args[i], iu, prec, 1);
                } else if (isNegativeTerm(e->args[i], pos)) {
                    out += " - " + toExactRec(pos, iu, prec, 1);
                } else {
                    out += " + " + toExactRec(e->args[i], iu, prec, 1);
                }
            }
            return (parentPrec >= 2) ? ("(" + out + ")") : out;
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> numF, denF;
            splitNumDen(e, numF, denF);
            std::string numS = joinMulExact(numF, iu, prec);
            if (denF.empty()) {
                return (parentPrec >= 3) ? ("(" + numS + ")") : numS;
            }
            std::string denS = (denF.size() == 1) ? toExactRec(denF[0], iu, prec, 3)
                                                  : ("(" + joinMulExact(denF, iu, prec) + ")");
            std::string res = numS + "/" + denS;
            return (parentPrec >= 3) ? ("(" + res + ")") : res;
        }
        case ExprKind::Pow: {
            if (e->args[1]->kind == ExprKind::Rational && e->args[1]->rat < 0) {
                mpq_class posExp = -e->args[1]->rat;
                std::string denS = (posExp == 1)
                                       ? toExactRec(e->args[0], iu, prec, 3)
                                       : (toExactRec(e->args[0], iu, prec, 3) + "^" +
                                          toExactRec(Expr::makeRat(posExp), iu, prec, 3));
                std::string res = "1/" + denS;
                return (parentPrec >= 3) ? ("(" + res + ")") : res;
            }
            std::string b = toExactRec(e->args[0], iu, prec, 3);
            std::string p = toExactRec(e->args[1], iu, prec, 3);
            return b + "^" + p;
        }
        case ExprKind::Func: {
            std::string out = e->name + "(";
            for (size_t i = 0; i < e->args.size(); ++i) {
                if (i > 0) out += ", ";
                out += toExactRec(e->args[i], iu, prec, 0);
            }
            out += ")";
            return out;
        }
        case ExprKind::Equation:
            return toExactRec(e->args[0], iu, prec, 0) + " = " + toExactRec(e->args[1], iu, prec, 0);
        case ExprKind::Matrix: {
            std::string out = "[";
            for (size_t r = 0; r < e->rows; ++r) {
                if (r > 0) out += ", ";
                out += "[";
                for (size_t c = 0; c < e->cols; ++c) {
                    if (c > 0) out += ", ";
                    out += toExactRec(e->args[r * e->cols + c], iu, prec, 0);
                }
                out += "]";
            }
            out += "]";
            return out;
        }
        case ExprKind::List: {
            std::string out = "[";
            for (size_t i = 0; i < e->args.size(); ++i) {
                if (i > 0) out += ", ";
                out += toExactRec(e->args[i], iu, prec, 0);
            }
            out += "]";
            return out;
        }
    }
    return "";
}

static std::string toLatexRec(const ExprPtr& e, const std::string& iu, int prec, int parentPrec);

static std::string joinMulLatex(const std::vector<ExprPtr>& fs, const std::string& iu, int prec) {
    if (fs.empty()) return "1";
    std::string out;
    for (size_t i = 0; i < fs.size(); ++i) {
        if (i == 0 && fs[i]->isNegOne() && fs.size() > 1) {
            out += "-";
            continue;
        }
        std::string s = toLatexRec(fs[i], iu, prec, 2);
        if (!out.empty() && out != "-") {
            bool prevNum = fs[i - 1]->isNumber();
            bool curNum = fs[i]->isNumber();
            if (prevNum && curNum) out += " \\cdot " + s;
            else if (fs[i]->kind == ExprKind::Add) out += s;
            else if (prevNum) out += s;
            else out += " \\cdot " + s;
        } else {
            out += s;
        }
    }
    return out;
}

static std::string toLatexRec(const ExprPtr& e, const std::string& iu, int prec, int parentPrec) {
    if (!e) return "";
    switch (e->kind) {
        case ExprKind::Rational: {
            if (e->rat.get_den() == 1) return e->rat.get_num().get_str(10);
            bool neg = e->rat < 0;
            mpz_class num = abs(e->rat.get_num());
            mpz_class den = e->rat.get_den();
            std::string f = (neg ? "-" : "") + std::string("\\frac{") + num.get_str(10) + "}{" + den.get_str(10) + "}";
            return (parentPrec >= 3) ? ("\\left(" + f + "\\right)") : f;
        }
        case ExprKind::Real:
            return formatDouble(e->realVal, prec);
        case ExprKind::Symbol:
            if (e->name == "i") return iu;
            if (e->name == "pi") return "\\pi";
            if (e->name == "inf") return "\\infty";
            if (e->name == "omega") return "\\omega";
            if (e->name == "theta") return "\\theta";
            if (e->name == "alpha") return "\\alpha";
            if (e->name == "beta") return "\\beta";
            if (e->name == "gamma") return "\\gamma";
            if (e->name == "delta") return "\\delta";
            return e->name;
        case ExprKind::Add: {
            std::string out;
            for (size_t i = 0; i < e->args.size(); ++i) {
                ExprPtr pos;
                if (i == 0) {
                    out += toLatexRec(e->args[i], iu, prec, 1);
                } else if (isNegativeTerm(e->args[i], pos)) {
                    out += " - " + toLatexRec(pos, iu, prec, 1);
                } else {
                    out += " + " + toLatexRec(e->args[i], iu, prec, 1);
                }
            }
            return (parentPrec >= 2) ? ("\\left(" + out + "\\right)") : out;
        }
        case ExprKind::Mul: {
            std::vector<ExprPtr> numF, denF;
            splitNumDen(e, numF, denF);
            if (denF.empty()) {
                std::string s = joinMulLatex(numF, iu, prec);
                return (parentPrec >= 3) ? ("\\left(" + s + "\\right)") : s;
            }
            // Pull leading negative sign outside \frac
            bool negSign = false;
            if (!numF.empty()) {
                ExprPtr pos;
                if (isNegativeTerm(numF[0], pos)) {
                    negSign = true;
                    if (pos->isOne() && numF.size() > 1) numF.erase(numF.begin());
                    else numF[0] = pos;
                }
            }
            std::string numS = (numF.size() == 1) ? toLatexRec(numF[0], iu, prec, 0) : joinMulLatex(numF, iu, prec);
            std::string denS = (denF.size() == 1) ? toLatexRec(denF[0], iu, prec, 0) : joinMulLatex(denF, iu, prec);
            std::string res = (negSign ? "-" : "") + std::string("\\frac{") + numS + "}{" + denS + "}";
            return (parentPrec >= 3) ? ("\\left(" + res + "\\right)") : res;
        }
        case ExprKind::Pow: {
            if (e->args[1]->kind == ExprKind::Rational && e->args[1]->rat < 0) {
                mpq_class posExp = -e->args[1]->rat;
                std::string denS = (posExp == 1)
                                       ? toLatexRec(e->args[0], iu, prec, 0)
                                       : (toLatexRec(e->args[0], iu, prec, 3) + "^{" +
                                          toLatexRec(Expr::makeRat(posExp), iu, prec, 0) + "}");
                std::string res = "\\frac{1}{" + denS + "}";
                return (parentPrec >= 3) ? ("\\left(" + res + "\\right)") : res;
            }
            std::string b = toLatexRec(e->args[0], iu, prec, 3);
            std::string p = toLatexRec(e->args[1], iu, prec, 0);
            return b + "^{" + p + "}";
        }
        case ExprKind::Func: {
            const std::string& fn = e->name;
            if (fn == "sqrt" && e->args.size() == 1) {
                return "\\sqrt{" + toLatexRec(e->args[0], iu, prec, 0) + "}";
            }
            if (fn == "abs" && e->args.size() == 1) {
                return "\\left|" + toLatexRec(e->args[0], iu, prec, 0) + "\\right|";
            }
            if (fn == "exp" && e->args.size() == 1) {
                return "e^{" + toLatexRec(e->args[0], iu, prec, 0) + "}";
            }
            if (fn == "factorial" && e->args.size() == 1) {
                return toLatexRec(e->args[0], iu, prec, 3) + "!";
            }
            if (fn == "log2" && e->args.size() == 1) {
                return "\\log_{2}\\left(" + toLatexRec(e->args[0], iu, prec, 0) + "\\right)";
            }
            if (fn == "log10" && e->args.size() == 1) {
                return "\\log_{10}\\left(" + toLatexRec(e->args[0], iu, prec, 0) + "\\right)";
            }
            if (fn == "log" && e->args.size() == 2) {
                return "\\log_{" + toLatexRec(e->args[1], iu, prec, 0) + "}\\left(" +
                       toLatexRec(e->args[0], iu, prec, 0) + "\\right)";
            }
            static const std::set<std::string> latexFns = {
                "sin", "cos", "tan", "sec", "csc", "cot",
                "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
                "ln", "log", "det"
            };
            std::string fname = fn;
            if (fn == "asin") fname = "arcsin";
            else if (fn == "acos") fname = "arccos";
            else if (fn == "atan") fname = "arctan";
            std::string prefix = latexFns.count(fname) ? ("\\" + fname) : ("\\operatorname{" + fname + "}");
            std::string out = prefix + "\\left(";
            for (size_t i = 0; i < e->args.size(); ++i) {
                if (i > 0) out += ", ";
                out += toLatexRec(e->args[i], iu, prec, 0);
            }
            out += "\\right)";
            return out;
        }
        case ExprKind::Equation:
            return toLatexRec(e->args[0], iu, prec, 0) + " = " + toLatexRec(e->args[1], iu, prec, 0);
        case ExprKind::Matrix: {
            std::string out = "\\begin{bmatrix}";
            for (size_t r = 0; r < e->rows; ++r) {
                if (r > 0) out += " \\\\ ";
                for (size_t c = 0; c < e->cols; ++c) {
                    if (c > 0) out += " & ";
                    out += toLatexRec(e->args[r * e->cols + c], iu, prec, 0);
                }
            }
            out += "\\end{bmatrix}";
            return out;
        }
        case ExprKind::List: {
            std::string out = "\\left[";
            for (size_t i = 0; i < e->args.size(); ++i) {
                if (i > 0) out += ", ";
                out += toLatexRec(e->args[i], iu, prec, 0);
            }
            out += "\\right]";
            return out;
        }
    }
    return "";
}

} // namespace

std::string toExactString(const ExprPtr& e, const std::string& imagUnit, int precision) {
    return toExactRec(e, imagUnit, precision, 0);
}

std::string toLatex(const ExprPtr& e, const std::string& imagUnit, int precision) {
    return toLatexRec(e, imagUnit, precision, 0);
}

} // namespace scalar
