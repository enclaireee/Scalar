#include "matrix.hpp"
#include "cancel.hpp"
#include "simplify.hpp"

#include <Eigen/Dense>
#include <Eigen/Eigenvalues>
#include <climits>
#include <cmath>
#include <stdexcept>

namespace scalar {

namespace {

static bool toEigenDouble(const ExprPtr& m, const EvalContext& ctx, Eigen::MatrixXd& out) {
    if (m->kind != ExprKind::Matrix) return false;
    out.resize(m->rows, m->cols);
    for (size_t r = 0; r < m->rows; ++r) {
        for (size_t c = 0; c < m->cols; ++c) {
            std::complex<double> z;
            if (!evalComplex(m->args[r * m->cols + c], ctx, z) || std::abs(z.imag()) > 1e-12) {
                return false;
            }
            out(r, c) = z.real();
        }
    }
    return true;
}

static bool allRational(const ExprPtr& m) {
    for (const auto& e : m->args) {
        if (e->kind != ExprKind::Rational) return false;
    }
    return true;
}

static ExprPtr fromEigenDouble(const Eigen::MatrixXd& mat) {
    std::vector<ExprPtr> elems;
    elems.reserve(mat.rows() * mat.cols());
    for (Eigen::Index r = 0; r < mat.rows(); ++r) {
        for (Eigen::Index c = 0; c < mat.cols(); ++c) {
            double v = mat(r, c);
            if (std::abs(v) < 1e-12) v = 0.0;
            elems.push_back(Expr::makeReal(v));
        }
    }
    return Expr::makeMatrix(mat.rows(), mat.cols(), std::move(elems));
}

} // namespace

ExprPtr matrixAdd(const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx) {
    if (a->kind != ExprKind::Matrix || b->kind != ExprKind::Matrix) {
        throw std::runtime_error("Cannot add matrix and non-matrix");
    }
    if (a->rows != b->rows || a->cols != b->cols) {
        throw std::runtime_error("Matrix dimensions do not match for addition");
    }
    std::vector<ExprPtr> elems(a->args.size());
    for (size_t i = 0; i < a->args.size(); ++i) {
        elems[i] = simplify(add(a->args[i], b->args[i]), ctx);
    }
    return Expr::makeMatrix(a->rows, a->cols, std::move(elems));
}

ExprPtr matrixScale(const ExprPtr& m, const ExprPtr& s, const EvalContext& ctx) {
    std::vector<ExprPtr> elems(m->args.size());
    for (size_t i = 0; i < m->args.size(); ++i) {
        elems[i] = simplify(mul(m->args[i], s), ctx);
    }
    return Expr::makeMatrix(m->rows, m->cols, std::move(elems));
}

ExprPtr matrixMul(const ExprPtr& a, const ExprPtr& b, const EvalContext& ctx) {
    if (a->cols != b->rows) {
        throw std::runtime_error("Matrix dimensions incompatible for multiplication");
    }
    std::vector<ExprPtr> elems(a->rows * b->cols);
    for (size_t r = 0; r < a->rows; ++r) {
        for (size_t c = 0; c < b->cols; ++c) {
            std::vector<ExprPtr> terms;
            for (size_t k = 0; k < a->cols; ++k) {
                terms.push_back(mul(a->args[r * a->cols + k], b->args[k * b->cols + c]));
            }
            elems[r * b->cols + c] = simplify(Expr::makeAdd(std::move(terms)), ctx);
        }
    }
    return Expr::makeMatrix(a->rows, b->cols, std::move(elems));
}

ExprPtr matrixPow(const ExprPtr& m, long exp, const EvalContext& ctx) {
    if (m->rows != m->cols) throw std::runtime_error("Matrix power requires square matrix");
    size_t n = m->rows;
    if (exp == 0) {
        std::vector<ExprPtr> id(n * n, Expr::makeInt(0));
        for (size_t i = 0; i < n; ++i) id[i * n + i] = Expr::makeInt(1);
        return Expr::makeMatrix(n, n, std::move(id));
    }
    if (exp == LONG_MIN || exp > 1000 || exp < -1000) {
        throw std::runtime_error("Matrix exponent out of supported range (-1000..1000)");
    }
    ExprPtr base = (exp < 0) ? matrixInv(m, ctx) : m;
    unsigned long k = static_cast<unsigned long>(exp < 0 ? -exp : exp);
    ExprPtr res = nullptr;
    while (k > 0) {
        checkCancel();
        if (k & 1UL) res = res ? matrixMul(res, base, ctx) : base;
        k >>= 1;
        if (k > 0) base = matrixMul(base, base, ctx);
    }
    return res;
}

ExprPtr matrixDet(const ExprPtr& m, const EvalContext& ctx) {
    if (m->rows != m->cols) throw std::runtime_error("Determinant requires square matrix");
    size_t n = m->rows;
    if (n == 1) return m->args[0];
    if (n == 2) {
        return simplify(sub(mul(m->args[0], m->args[3]), mul(m->args[1], m->args[2])), ctx);
    }
    // Exact rational Gaussian elimination if all entries are Rational
    if (allRational(m)) {
        std::vector<std::vector<mpq_class>> A(n, std::vector<mpq_class>(n));
        for (size_t r = 0; r < n; ++r)
            for (size_t c = 0; c < n; ++c) A[r][c] = m->args[r * n + c]->rat;
        mpq_class det(1);
        for (size_t col = 0; col < n; ++col) {
            size_t piv = col;
            while (piv < n && A[piv][col] == 0) ++piv;
            if (piv == n) return Expr::makeInt(0);
            if (piv != col) { std::swap(A[piv], A[col]); det = -det; }
            det *= A[col][col];
            for (size_t r = col + 1; r < n; ++r) {
                if (A[r][col] == 0) continue;
                mpq_class fac = A[r][col] / A[col][col];
                for (size_t c = col; c < n; ++c) A[r][c] -= fac * A[col][c];
            }
        }
        return Expr::makeRat(det);
    }
    Eigen::MatrixXd mat;
    if (toEigenDouble(m, ctx, mat)) {
        return Expr::makeReal(mat.determinant());
    }
    // Symbolic cofactor expansion for small matrices (n <= 4)
    if (n <= 4) {
        std::vector<ExprPtr> terms;
        for (size_t c = 0; c < n; ++c) {
            std::vector<ExprPtr> sub;
            for (size_t r = 1; r < n; ++r) {
                for (size_t j = 0; j < n; ++j) {
                    if (j != c) sub.push_back(m->args[r * n + j]);
                }
            }
            ExprPtr minorDet = matrixDet(Expr::makeMatrix(n - 1, n - 1, std::move(sub)), ctx);
            ExprPtr term = mul(m->args[c], minorDet);
            if (c % 2 == 1) term = neg(term);
            terms.push_back(term);
        }
        return simplify(Expr::makeAdd(std::move(terms)), ctx);
    }
    throw std::runtime_error("Cannot compute determinant of large symbolic matrix");
}

ExprPtr matrixInv(const ExprPtr& m, const EvalContext& ctx) {
    if (m->rows != m->cols) throw std::runtime_error("Inverse requires square matrix");
    size_t n = m->rows;

    // Exact rational Gauss-Jordan inverse
    if (allRational(m)) {
        std::vector<std::vector<mpq_class>> aug(n, std::vector<mpq_class>(2 * n, mpq_class(0)));
        for (size_t r = 0; r < n; ++r) {
            for (size_t c = 0; c < n; ++c) aug[r][c] = m->args[r * n + c]->rat;
            aug[r][n + r] = 1;
        }
        for (size_t col = 0; col < n; ++col) {
            size_t piv = col;
            while (piv < n && aug[piv][col] == 0) ++piv;
            if (piv == n) throw std::runtime_error("Matrix is singular (not invertible)");
            if (piv != col) std::swap(aug[piv], aug[col]);
            mpq_class div = aug[col][col];
            for (size_t c = 0; c < 2 * n; ++c) aug[col][c] /= div;
            for (size_t r = 0; r < n; ++r) {
                if (r == col || aug[r][col] == 0) continue;
                mpq_class fac = aug[r][col];
                for (size_t c = 0; c < 2 * n; ++c) aug[r][c] -= fac * aug[col][c];
            }
        }
        std::vector<ExprPtr> elems(n * n);
        for (size_t r = 0; r < n; ++r)
            for (size_t c = 0; c < n; ++c) elems[r * n + c] = Expr::makeRat(aug[r][n + c]);
        return Expr::makeMatrix(n, n, std::move(elems));
    }

    Eigen::MatrixXd mat;
    if (toEigenDouble(m, ctx, mat)) {
        Eigen::FullPivLU<Eigen::MatrixXd> lu(mat);
        if (!lu.isInvertible()) throw std::runtime_error("Matrix is singular (not invertible)");
        return fromEigenDouble(lu.inverse());
    }
    throw std::runtime_error("Cannot invert symbolic matrix");
}

ExprPtr matrixTranspose(const ExprPtr& m) {
    std::vector<ExprPtr> elems(m->rows * m->cols);
    for (size_t r = 0; r < m->rows; ++r)
        for (size_t c = 0; c < m->cols; ++c)
            elems[c * m->rows + r] = m->args[r * m->cols + c];
    return Expr::makeMatrix(m->cols, m->rows, std::move(elems));
}

ExprPtr matrixTrace(const ExprPtr& m, const EvalContext& ctx) {
    if (m->rows != m->cols) throw std::runtime_error("Trace requires square matrix");
    std::vector<ExprPtr> diag;
    for (size_t i = 0; i < m->rows; ++i) diag.push_back(m->args[i * m->cols + i]);
    return simplify(Expr::makeAdd(std::move(diag)), ctx);
}

ExprPtr matrixRref(const ExprPtr& m, const EvalContext& ctx) {
    size_t R = m->rows, C = m->cols;
    if (allRational(m)) {
        std::vector<std::vector<mpq_class>> A(R, std::vector<mpq_class>(C));
        for (size_t r = 0; r < R; ++r)
            for (size_t c = 0; c < C; ++c) A[r][c] = m->args[r * C + c]->rat;
        size_t lead = 0;
        for (size_t r = 0; r < R && lead < C; ++r) {
            size_t i = r;
            while (A[i][lead] == 0) {
                if (++i == R) {
                    i = r;
                    if (++lead == C) goto done_q;
                }
            }
            std::swap(A[i], A[r]);
            mpq_class lv = A[r][lead];
            for (size_t j = 0; j < C; ++j) A[r][j] /= lv;
            for (size_t k = 0; k < R; ++k) {
                if (k == r || A[k][lead] == 0) continue;
                mpq_class fac = A[k][lead];
                for (size_t j = 0; j < C; ++j) A[k][j] -= fac * A[r][j];
            }
            ++lead;
        }
    done_q:
        std::vector<ExprPtr> elems(R * C);
        for (size_t r = 0; r < R; ++r)
            for (size_t c = 0; c < C; ++c) elems[r * C + c] = Expr::makeRat(A[r][c]);
        return Expr::makeMatrix(R, C, std::move(elems));
    }

    Eigen::MatrixXd mat;
    if (!toEigenDouble(m, ctx, mat)) throw std::runtime_error("Cannot compute RREF of symbolic matrix");
    size_t lead = 0;
    for (size_t r = 0; r < R && lead < C; ++r) {
        size_t i = r;
        while (std::abs(mat(i, lead)) < 1e-12) {
            if (++i == R) {
                i = r;
                if (++lead == C) goto done_d;
            }
        }
        mat.row(i).swap(mat.row(r));
        mat.row(r) /= mat(r, lead);
        for (size_t k = 0; k < R; ++k) {
            if (k == r) continue;
            mat.row(k) -= mat(k, lead) * mat.row(r);
        }
        ++lead;
    }
done_d:
    return fromEigenDouble(mat);
}

ExprPtr matrixRank(const ExprPtr& m, const EvalContext& ctx) {
    Eigen::MatrixXd mat;
    if (toEigenDouble(m, ctx, mat)) {
        Eigen::FullPivLU<Eigen::MatrixXd> lu(mat);
        return Expr::makeInt(lu.rank());
    }
    throw std::runtime_error("Cannot compute rank of symbolic matrix");
}

ExprPtr matrixEigenvals(const ExprPtr& m, const EvalContext& ctx) {
    if (m->rows != m->cols) throw std::runtime_error("Eigenvalues require square matrix");
    Eigen::MatrixXd mat;
    if (!toEigenDouble(m, ctx, mat)) throw std::runtime_error("Cannot compute eigenvalues of symbolic matrix");
    Eigen::EigenSolver<Eigen::MatrixXd> es(mat, false);
    auto ev = es.eigenvalues();
    std::vector<ExprPtr> list;
    for (Eigen::Index i = 0; i < ev.size(); ++i) {
        double re = ev[i].real();
        double im = ev[i].imag();
        if (std::abs(im) < 1e-10) {
            double rd = std::round(re);
            if (std::isfinite(rd) && std::abs(rd) <= 9e18 && std::abs(re - rd) < 1e-9) {
                list.push_back(Expr::makeInt(static_cast<int64_t>(rd)));
            } else {
                list.push_back(Expr::makeReal(re));
            }
        } else {
            ExprPtr reE = (std::abs(re) < 1e-12) ? Expr::makeInt(0) : Expr::makeReal(re);
            ExprPtr imE = mul(Expr::makeReal(im), Expr::makeSym("i"));
            list.push_back(simplify(add(reE, imE), ctx));
        }
    }
    return Expr::makeList(std::move(list));
}

} // namespace scalar
