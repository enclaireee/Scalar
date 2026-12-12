#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${SCRIPT_DIR}/scalar-engine"

if [[ ! -x "$BIN" ]]; then
  echo "ERROR: Binary not found at $BIN" >&2
  exit 1
fi

python3 - "$BIN" <<'PY'
import json
import math
import os
import subprocess
import sys
import time

bin_path = sys.argv[1]

proc = subprocess.Popen(
    [bin_path],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
    bufsize=1,
)

passed = 0
failed = 0
latencies = []

def rpc(payload):
    t0 = time.perf_counter()
    proc.stdin.write(json.dumps(payload) + "\n")
    proc.stdin.flush()
    line = proc.stdout.readline()
    dt_ms = (time.perf_counter() - t0) * 1000.0
    latencies.append(dt_ms)
    if not line:
        raise RuntimeError("Engine exited unexpectedly")
    return json.loads(line), dt_ms

def check(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"  [PASS] {name}")
    else:
        failed += 1
        print(f"  [FAIL] {name} -- {detail}")

print("Running Scalar Engine test suite...")

# 1. Exact rational & arbitrary precision + integer bases
r, _ = rpc({"id": 1, "op": "eval", "expr": "1/3 + 1/6"})
check("exact rational 1/3+1/6 = 1/2", r["ok"] and r["exact"] == "1/2" and abs(r["numericValue"] - 0.5) < 1e-12, r)

r, _ = rpc({"id": 2, "op": "eval", "expr": "255"})
check("integer bases (255)", r["ok"] and r["kind"] == "integer" and r["bases"]["hex"] == "0xFF" and r["bases"]["bin"] == "0b11111111" and r["bases"]["oct"] == "0o377", r)

r, _ = rpc({"id": 3, "op": "eval", "expr": "0xFF + 0b1"})
check("hex + bin literal = 256", r["ok"] and r["exact"] == "256", r)

r, _ = rpc({"id": 4, "op": "eval", "expr": "sqrt(8)"})
check("exact sqrt(8) = 2*sqrt(2)", r["ok"] and "sqrt(2)" in r["exact"] and abs(r["numericValue"] - math.sqrt(8)) < 1e-9, r)

r, _ = rpc({"id": 5, "op": "eval", "expr": "50!"})
check("arbitrary precision 50!", r["ok"] and r["exact"] == str(math.factorial(50)), r)

# 2. Algebra: expand, factor, partfrac
r, _ = rpc({"id": 6, "op": "eval", "expr": "expand((x+1)^3)"})
check("expand((x+1)^3)", r["ok"] and "x^3" in r["exact"] and "3*x^2" in r["exact"] and "3*x" in r["exact"], r)

r, _ = rpc({"id": 7, "op": "eval", "expr": "factor(x^2 - 5*x + 6)"})
check("factor(x^2 - 5x + 6)", r["ok"] and ("x - 2" in r["exact"] and "x - 3" in r["exact"]), r)

r, _ = rpc({"id": 8, "op": "eval", "expr": "partfrac(1/(s^2 + 3*s + 2), s)"})
check("partfrac(1/(s^2+3s+2))", r["ok"] and ("s + 1" in r["exact"] and "s + 2" in r["exact"]), r)

# 3. Calculus: diff, int (indef + def + GK15 numeric), limit, taylor, sum
r, _ = rpc({"id": 9, "op": "eval", "expr": "diff(sin(x^2), x)"})
check("diff(sin(x^2), x)", r["ok"] and "cos(x^2)" in r["exact"] and "2" in r["exact"], r)

r, _ = rpc({"id": 10, "op": "eval", "expr": "int(x*exp(x), x)"})
check("int(x*exp(x), x) by parts", r["ok"] and "exp(x)" in r["exact"], r)

r, _ = rpc({"id": 11, "op": "eval", "expr": "int(sin(x), x, 0, pi)"})
check("int(sin(x), 0, pi) = 2", r["ok"] and abs(r["numericValue"] - 2.0) < 1e-9, r)

r, _ = rpc({"id": 12, "op": "eval", "expr": "int(exp(-x^2), x, 0, 1)"})
check("GK15 numeric int(exp(-x^2), 0, 1)", r["ok"] and abs(r["numericValue"] - 0.746824132812427) < 1e-7, r)

r, _ = rpc({"id": 13, "op": "eval", "expr": "limit(sin(x)/x, x, 0)"})
check("limit(sin(x)/x, x->0) = 1", r["ok"] and r["exact"] == "1", r)

r, _ = rpc({"id": 14, "op": "eval", "expr": "limit((2*x^2 + 1)/(x^2 - 3), x, inf)"})
check("limit at inf = 2", r["ok"] and r["exact"] == "2", r)

r, _ = rpc({"id": 15, "op": "eval", "expr": "taylor(sin(x), x, 0, 5)"})
check("taylor(sin(x), 0, 5)", r["ok"] and "x^5/120" in r["exact"] and "x^3/6" in r["exact"], r)

r, _ = rpc({"id": 16, "op": "eval", "expr": "sum(k^2, k, 1, 10)"})
check("sum(k^2, 1..10) = 385", r["ok"] and r["exact"] == "385", r)

# 4. Solvers: quadratic, cubic, linear system, transcendental
r, _ = rpc({"id": 17, "op": "eval", "expr": "solve(x^2 - 5*x + 6 = 0, x)"})
check("solve quadratic", r["ok"] and "2" in r["exact"] and "3" in r["exact"], r)

r, _ = rpc({"id": 18, "op": "eval", "expr": "solve(x^3 - 6*x^2 + 11*x - 6 = 0, x)"})
check("solve cubic via Eigen companion", r["ok"] and "1" in r["exact"] and "2" in r["exact"] and "3" in r["exact"], r)

r, _ = rpc({"id": 19, "op": "eval", "expr": "solve([2*x + y = 5, x - y = 1], [x, y])"})
check("solve 2x2 linear system", r["ok"] and "x = 2" in r["exact"] and "y = 1" in r["exact"], r)

r, _ = rpc({"id": 20, "op": "eval", "expr": "solve(cos(x) = x, x)"})
check("solve transcendental cos(x)=x (Dottie number)", r["ok"] and "0.739085" in r["exact"], r)

# 5. Matrices
r, _ = rpc({"id": 21, "op": "eval", "expr": "[[1,2],[3,4]] * [[5,6],[7,8]]"})
check("matrix multiplication", r["ok"] and r["kind"] == "matrix" and r["exact"] == "[[19, 22], [43, 50]]" and "\\begin{bmatrix}" in r["latex"], r)

r, _ = rpc({"id": 22, "op": "eval", "expr": "det([[1,2],[3,4]])"})
check("matrix det = -2", r["ok"] and r["exact"] == "-2", r)

r, _ = rpc({"id": 23, "op": "eval", "expr": "inv([[1,2],[3,4]])"})
check("matrix exact rational inv", r["ok"] and r["kind"] == "matrix" and "-2" in r["exact"] and "3/2" in r["exact"], r)

r, _ = rpc({"id": 24, "op": "eval", "expr": "rref([[1,2,3],[4,5,6]])"})
check("matrix rref", r["ok"] and r["kind"] == "matrix" and "[[1, 0, -1], [0, 1, 2]]" == r["exact"], r)

r, _ = rpc({"id": 25, "op": "eval", "expr": "eigenvals([[2,0],[0,5]])"})
check("matrix eigenvals", r["ok"] and "2" in r["exact"] and "5" in r["exact"], r)

r, _ = rpc({"id": 40, "op": "eval", "expr": "eigen([[1, 2], [2, 1]])"})
check("matrix eigen alias", r["ok"] and "3" in r["exact"] and "-1" in r["exact"], r)

r, _ = rpc({"id": 41, "op": "eval", "expr": "integrate(e^(-x), x, 0, inf)"})
check("improper integral integrate(e^(-x), 0, inf) = 1", r["ok"] and r["exact"] == "1" and abs(r["numericValue"] - 1.0) < 1e-12, r)

# 6. EE features: complex, polar, parallel, dB, vars, Laplace, iLaplace, transfer function
r, _ = rpc({"id": 26, "op": "eval", "expr": "3 + 4j", "imagUnit": "j"})
check("complex 3+4j polar", r["ok"] and r["kind"] == "complex" and r["isComplex"] and abs(r["polar"]["mag"] - 5.0) < 1e-9 and abs(r["polar"]["angleDeg"] - 53.13010235) < 1e-4, r)

r, _ = rpc({"id": 27, "op": "eval", "expr": "R || R", "vars": {"R": "4700"}})
check("parallel R || R with vars", r["ok"] and abs(r["numericValue"] - 2350.0) < 1e-9, r)

r, _ = rpc({"id": 28, "op": "eval", "expr": "db(10)"})
check("db(10) = 20", r["ok"] and abs(r["numericValue"] - 20.0) < 1e-9, r)

r, _ = rpc({"id": 29, "op": "eval", "expr": "db10(10)"})
check("db10(10) = 10", r["ok"] and abs(r["numericValue"] - 10.0) < 1e-9, r)

r, _ = rpc({"id": 30, "op": "eval", "expr": "laplace(exp(-2*t)*sin(3*t), t, s)"})
check("laplace(exp(-2t)*sin(3t))", r["ok"] and "s + 2" in r["exact"] and "3" in r["exact"], r)

r, _ = rpc({"id": 31, "op": "eval", "expr": "ilaplace(1/(s^2 + 3*s + 2), s, t)"})
check("ilaplace(1/(s^2+3s+2))", r["ok"] and "exp(-t)" in r["exact"] and "exp(-2*t)" in r["exact"], r)

r, _ = rpc({"id": 32, "op": "eval", "expr": "1/(1 + s*R*C)", "vars": {"R": "4700", "C": "100n"}})
check("transfer_function kind & bode plotHint", r["ok"] and r["kind"] == "transfer_function" and r["plotHint"] == "bode", r)

# 7. op: inspect
r, _ = rpc({"id": 33, "op": "inspect", "expr": "x^2 - 5*x + 6"})
labels = [it["label"] for it in r.get("items", [])]
check("inspect polynomial has Factored/Derivative/Integral/Roots", r["ok"] and "Factored" in labels and "Derivative" in labels and "Roots" in labels, r)

r, _ = rpc({"id": 34, "op": "inspect", "expr": "1/(1 + s*R*C)", "vars": {"R": "4700", "C": "100n"}})
labels = [it["label"] for it in r.get("items", [])]
check("inspect transfer function has Poles/Zeros/DC Gain", r["ok"] and "Poles" in labels and "DC Gain" in labels, r)

# 8. op: plot2d
r, _ = rpc({"id": 35, "op": "plot2d", "expr": "x^2 - 4", "var": "x", "xMin": -5, "xMax": 5, "samples": 200})
roots = [pt[0] for pt in r.get("roots", [])]
extrema = r.get("extrema", [])
check("plot2d points, roots (-2, 2), extremum (0, -4)",
      r["ok"] and len(r["xs"]) == 200 and len(r["ys"]) == 200 and len(roots) == 2 and abs(roots[0] + 2.0) < 1e-4 and abs(roots[1] - 2.0) < 1e-4 and len(extrema) >= 1 and abs(extrema[0][1] + 4.0) < 1e-4,
      {"roots": roots, "extrema": extrema})

# 9. op: bode (RC lowpass: R=4700, C=100n -> fc = 1/(2*pi*4700*1e-7) = 338.6275 Hz)
r, _ = rpc({"id": 36, "op": "bode", "expr": "1/(1 + s*R*C)", "var": "s", "vars": {"R": "4700", "C": "100n"}, "fMin": 1, "fMax": 1e6, "samples": 300})
expected_fc = 1.0 / (2.0 * math.pi * 4700.0 * 1e-7)
check("bode RC lowpass cutoffHz ~ 338.6 Hz",
      r["ok"] and len(r["freqs"]) == 300 and r["cutoffHz"] is not None and abs(r["cutoffHz"] - expected_fc) / expected_fc < 0.02,
      {"cutoffHz": r.get("cutoffHz"), "expected": expected_fc})

# 10. op: polezero
r, _ = rpc({"id": 37, "op": "polezero", "expr": "(s + 10)/(s^2 + 3*s + 2)", "var": "s"})
poles = sorted([p[0] for p in r.get("poles", [])])
zeros = [z[0] for z in r.get("zeros", [])]
check("polezero poles (-2,-1) and zero (-10)",
      r["ok"] and len(poles) == 2 and abs(poles[0] + 2.0) < 1e-6 and abs(poles[1] + 1.0) < 1e-6 and len(zeros) == 1 and abs(zeros[0] + 10.0) < 1e-6,
      r)

# 11. Edge cases (must return ok:false cleanly, never crash)
r, _ = rpc({"id": 38, "op": "eval", "expr": "1/0"})
check("edge case: division by zero", (not r["ok"]) and r["error"] is not None, r)

proc.stdin.write("{invalid json\n")
proc.stdin.flush()
r = json.loads(proc.stdout.readline())
check("edge case: invalid JSON", (not r["ok"]) and r["error"] is not None, r)

r, _ = rpc({"id": 39, "op": "eval", "expr": "sin(30)", "angleMode": "deg"})
check("angleMode deg: sin(30) = 1/2", r["ok"] and r["exact"] == "1/2", r)

# 12. User-defined functions, complex vars, and enhanced transfer function inspection
sinc_funcs = {"f": {"params": ["x"], "body": "sin(x)/x"}}
r, _ = rpc({"id": 42, "op": "eval", "expr": "f(2)", "funcs": sinc_funcs})
check("user func eval f(2) = sin(2)/2", r["ok"] and abs(r["numericValue"] - math.sin(2.0) / 2.0) < 1e-9, r)

r, _ = rpc({"id": 43, "op": "eval", "expr": "diff(f(x), x)", "funcs": sinc_funcs})
check("user func diff(f(x), x)", r["ok"] and "cos(x)" in r["exact"] and "sin(x)" in r["exact"], r)

r, _ = rpc({"id": 44, "op": "plot2d", "expr": "f(x)", "var": "x", "xMin": -5, "xMax": 5, "samples": 100, "funcs": sinc_funcs})
check("user func plot2d f(x)", r["ok"] and len(r["xs"]) >= 90 and len(r["xs"]) == len(r["ys"]), r)

tf_funcs = {"H": {"params": ["s"], "body": "1/(1 + s*R*C)"}}
tf_vars = {"R": "4700", "C": "1e-7"}
r, _ = rpc({"id": 45, "op": "inspect", "expr": "H(s)", "vars": tf_vars, "funcs": tf_funcs})
items_by_label = {it["label"]: it["exact"] for it in r.get("items", [])}
check("inspect user func H(s) has Stability=BIBO Stable, Poles, Zeros, DC Gain",
      r["ok"] and items_by_label.get("Stability") == "BIBO Stable" and "Poles" in items_by_label and "Zeros" in items_by_label and items_by_label.get("DC Gain") == "1",
      items_by_label)

r, _ = rpc({"id": 46, "op": "bode", "expr": "H(s)", "var": "s", "vars": tf_vars, "funcs": tf_funcs, "fMin": 1, "fMax": 1e6, "samples": 300})
check("bode user func H(s) cutoffHz ~ 338.6 Hz",
      r["ok"] and r["cutoffHz"] is not None and abs(r["cutoffHz"] - expected_fc) / expected_fc < 0.02,
      {"cutoffHz": r.get("cutoffHz"), "expected": expected_fc})

r, _ = rpc({"id": 47, "op": "polezero", "expr": "H(s)", "var": "s", "vars": tf_vars, "funcs": tf_funcs})
expected_pole = -1.0 / (4700.0 * 1e-7)
check("polezero user func H(s)",
      r["ok"] and len(r["poles"]) == 1 and abs(r["poles"][0][0] - expected_pole) / abs(expected_pole) < 1e-6,
      r)

r, _ = rpc({"id": 48, "op": "inspect", "expr": "1/(s - 5)"})
stab_unstable = {it["label"]: it["exact"] for it in r.get("items", [])}.get("Stability")
check("inspect unstable TF -> Unstable", r["ok"] and stab_unstable == "Unstable", r)

r, _ = rpc({"id": 49, "op": "inspect", "expr": "1/(s^2 + 4)"})
stab_marginal = {it["label"]: it["exact"] for it in r.get("items", [])}.get("Stability")
check("inspect marginally stable TF -> Marginally Stable", r["ok"] and stab_marginal == "Marginally Stable", r)

r, _ = rpc({"id": 50, "op": "eval", "expr": "rec(1)", "funcs": {"rec": {"params": ["x"], "body": "rec(x) + 1"}}})
check("user func infinite recursion guard", (not r["ok"]) and "depth" in (r.get("error") or "").lower(), r)

r, _ = rpc({"id": 51, "op": "eval", "expr": "Z1 + Z2", "vars": {"Z1": "3 + 4j", "Z2": "1 - 2*j"}})
check("complex expressions in vars", r["ok"] and r["isComplex"] and abs(r["numericValue"] - 4.0) < 1e-9 and abs(r["imagValue"] - 2.0) < 1e-9, r)

# 13. Logarithms, exact log simplification, LaTeX formatting, and log/exp equation solving
r, _ = rpc({"id": 52, "op": "eval", "expr": "log(100)"})
check("log(100) = 2", r["ok"] and r["exact"] == "2", r)

r, _ = rpc({"id": 53, "op": "eval", "expr": "log(1000)"})
check("log(1000) = 3", r["ok"] and r["exact"] == "3", r)

r, _ = rpc({"id": 54, "op": "eval", "expr": "log(0.01)"})
check("log(0.01) = -2", r["ok"] and r["exact"] == "-2", r)

r, _ = rpc({"id": 55, "op": "eval", "expr": "log(10^x)"})
check("log(10^x) = x", r["ok"] and r["exact"] == "x", r)

r, _ = rpc({"id": 56, "op": "eval", "expr": "log2(8)"})
check("log2(8) = 3", r["ok"] and r["exact"] == "3", r)

r, _ = rpc({"id": 57, "op": "eval", "expr": "log2(1/4)"})
check("log2(1/4) = -2", r["ok"] and r["exact"] == "-2", r)

r, _ = rpc({"id": 58, "op": "eval", "expr": "log2(2^x)"})
check("log2(2^x) = x", r["ok"] and r["exact"] == "x", r)

r, _ = rpc({"id": 59, "op": "eval", "expr": "log(27, 3)"})
check("log(27, 3) = 3", r["ok"] and r["exact"] == "3", r)

r, _ = rpc({"id": 60, "op": "eval", "expr": "log(1/9, 3)"})
check("log(1/9, 3) = -2", r["ok"] and r["exact"] == "-2", r)

r, _ = rpc({"id": 61, "op": "eval", "expr": "log(b^x, b)"})
check("log(b^x, b) = x", r["ok"] and r["exact"] == "x", r)

r, _ = rpc({"id": 62, "op": "eval", "expr": "ln(1/e)"})
check("ln(1/e) = -1", r["ok"] and r["exact"] == "-1", r)

r, _ = rpc({"id": 63, "op": "eval", "expr": "ln(e^(-k))"})
check("ln(e^(-k)) = -k", r["ok"] and r["exact"] == "-k", r)

r, _ = rpc({"id": 64, "op": "eval", "expr": "log2(5)"})
check("log2(5) latex formatting", r["ok"] and r["latex"] == "\\log_{2}\\left(5\\right)" and abs(r["numericValue"] - math.log2(5.0)) < 1e-9, r)

r, _ = rpc({"id": 65, "op": "eval", "expr": "log(5, 3)"})
check("log(5, 3) latex formatting", r["ok"] and r["latex"] == "\\log_{3}\\left(5\\right)" and abs(r["numericValue"] - math.log(5.0) / math.log(3.0)) < 1e-9, r)

r, _ = rpc({"id": 66, "op": "eval", "expr": "solve(log(x) = 3, x)"})
check("solve(log(x) = 3, x) = [1000]", r["ok"] and r["exact"] == "[1000]", r)

r, _ = rpc({"id": 67, "op": "eval", "expr": "solve(ln(x) = 2, x)"})
check("solve(ln(x) = 2, x) = [e^2]", r["ok"] and r["exact"] == "[e^2]", r)

r, _ = rpc({"id": 68, "op": "eval", "expr": "solve(ln(2*x - 1) = 0, x)"})
check("solve(ln(2*x - 1) = 0, x) = [1]", r["ok"] and r["exact"] == "[1]", r)

r, _ = rpc({"id": 69, "op": "eval", "expr": "solve(log2(x) = 5, x)"})
check("solve(log2(x) = 5, x) = [32]", r["ok"] and r["exact"] == "[32]", r)

r, _ = rpc({"id": 70, "op": "eval", "expr": "solve(log(x, 3) = 4, x)"})
check("solve(log(x, 3) = 4, x) = [81]", r["ok"] and r["exact"] == "[81]", r)

r, _ = rpc({"id": 71, "op": "eval", "expr": "solve(exp(2*x) = 5, x)"})
check("solve(exp(2*x) = 5, x)", r["ok"] and "ln(5)" in r["exact"] and "2" in r["exact"], r)

r, _ = rpc({"id": 72, "op": "eval", "expr": "solve(e^(x - 1) = 1, x)"})
check("solve(e^(x - 1) = 1, x) = [1]", r["ok"] and r["exact"] == "[1]", r)

# 14. Universal 1-variable transfer functions (x, w, omega, f) + clean fraction LaTeX
r, _ = rpc({"id": 73, "op": "eval", "expr": "(x + 5)/(x^2 + 75*x + 7)"})
check("clean fraction latex without redundant outer parens",
      r["ok"] and "\\frac{" in r["latex"] and "\\frac{\\left(" not in r["latex"], r)

r, _ = rpc({"id": 74, "op": "bode", "expr": "(x + 5)/(x^2 + 75*x + 7)", "var": "x", "fMin": 0.001, "fMax": 1e3, "samples": 100})
check("bode on x-variable rational TF", r["ok"] and len(r["freqs"]) == 100, r)

r, _ = rpc({"id": 75, "op": "polezero", "expr": "(x + 5)/(x^2 + 75*x + 7)", "var": "x"})
check("polezero on x-variable rational TF", r["ok"] and len(r["poles"]) == 2 and len(r["zeros"]) == 1 and abs(r["zeros"][0][0] + 5.0) < 1e-6, r)

r, _ = rpc({"id": 76, "op": "inspect", "expr": "(x + 5)/(x^2 + 75*x + 7)"})
x_items = {it["label"]: it["exact"] for it in r.get("items", [])}
check("inspect on x-variable rational TF includes Stability, Poles, Zeros, Derivative",
      r["ok"] and x_items.get("Stability") == "BIBO Stable" and "Poles" in x_items and "Zeros" in x_items and "Derivative" in x_items, x_items)

expected_w_fc = 1.0 / (2.0 * math.pi * 0.001)
r, _ = rpc({"id": 77, "op": "bode", "expr": "1/(1 + i*w*0.001)", "var": "w", "fMin": 1, "fMax": 1e5, "samples": 200})
check("bode on w-variable TF cutoffHz ~ 159.15 Hz",
      r["ok"] and r["cutoffHz"] is not None and abs(r["cutoffHz"] - expected_w_fc) / expected_w_fc < 0.03,
      {"cutoffHz": r.get("cutoffHz"), "expected": expected_w_fc})

r, _ = rpc({"id": 78, "op": "polezero", "expr": "1/(1 + i*w*0.001)", "var": "w"})
check("polezero on w-variable TF -> pole at -1000",
      r["ok"] and len(r["poles"]) == 1 and abs(r["poles"][0][0] + 1000.0) < 1e-5, r)

r, _ = rpc({"id": 79, "op": "bode", "expr": "1/(1 + i*2*pi*f*0.001)", "var": "f", "fMin": 1, "fMax": 1e5, "samples": 200})
check("bode on f-variable TF cutoffHz ~ 159.15 Hz",
      r["ok"] and r["cutoffHz"] is not None and abs(r["cutoffHz"] - expected_w_fc) / expected_w_fc < 0.03,
      {"cutoffHz": r.get("cutoffHz"), "expected": expected_w_fc})

r, _ = rpc({"id": 80, "op": "polezero", "expr": "1/(1 + i*2*pi*f*0.001)", "var": "f"})
check("polezero on f-variable TF -> pole at -1000",
      r["ok"] and len(r["poles"]) == 1 and abs(r["poles"][0][0] + 1000.0) < 1e-5, r)

r, _ = rpc({"id": 81, "op": "inspect", "expr": "1/(1 + i*w*0.001)"})
w_items = {it["label"]: it["exact"] for it in r.get("items", [])}
check("inspect on w-variable TF includes Stability, Poles, DC Gain",
      r["ok"] and w_items.get("Stability") == "BIBO Stable" and w_items.get("DC Gain") == "1" and "Poles" in w_items, w_items)

# 14. Performance & protocol: caching, adaptive plot sampling, cooperative cancellation
t0 = time.perf_counter()
r, _ = rpc({"id": 90, "op": "eval", "expr": "sum(k*x^k, k, 1, 300)"})
sum_ms = (time.perf_counter() - t0) * 1000.0
check(f"symbolic sum of 300 terms is fast ({sum_ms:.1f} ms)", r["ok"] and "300*x^300" in r["exact"] and sum_ms < 250.0, sum_ms)

ctx_vars = {"R": "4700", "C": "100n", "tau": "R*C"}
r1, _ = rpc({"id": 91, "op": "eval", "expr": "1/(2*pi*tau)", "vars": ctx_vars})
r2, _ = rpc({"id": 92, "op": "eval", "expr": "1/(2*pi*tau)", "vars": dict(reversed(list(ctx_vars.items())))})
strip = lambda d: {k: v for k, v in d.items() if k not in ("id", "elapsedMs")}
check("repeated request (keys reordered) returns identical cached result",
      r1["ok"] and r2["id"] == 92 and strip(r1) == strip(r2) and abs(r1["numericValue"] - 338.627538) < 1e-3, (r1, r2))

r, _ = rpc({"id": 93, "op": "plot2d", "expr": "sqrt(x)", "var": "x", "xMin": -10, "xMax": 10, "samples": 400})
xs = r.get("xs", [])
check("plot2d refines toward domain edge (sqrt reaches x~0)",
      r["ok"] and len(xs) == len(r["ys"]) and xs == sorted(xs) and min(xs) < 0.005, min(xs) if xs else None)

r, _ = rpc({"id": 94, "op": "plot2d", "expr": "sin(10*x)*exp(-x^2/20)", "var": "x", "xMin": -10, "xMax": 10, "samples": 120})
check("plot2d adds refinement points on sharp bends", r["ok"] and 120 < len(r["xs"]) <= 240, len(r.get("xs", [])))

def send_raw(obj):
    proc.stdin.write(json.dumps(obj) + "\n")
    proc.stdin.flush()

t0 = time.perf_counter()
send_raw({"id": 95, "op": "eval", "expr": "expand((a+b+c+d+x)^14)"})
time.sleep(0.05)
send_raw({"id": 95, "op": "cancel"})
send_raw({"id": 96, "op": "eval", "expr": "6*7"})
c1 = json.loads(proc.stdout.readline())
c2 = json.loads(proc.stdout.readline())
cancel_ms = (time.perf_counter() - t0) * 1000.0
check(f"cancel interrupts a running request ({cancel_ms:.0f} ms)",
      c1["id"] == 95 and c1["ok"] is False and c1["error"] == "cancelled" and c2["id"] == 96 and c2["exact"] == "42" and cancel_ms < 1500.0,
      (c1, c2))

send_raw({"id": 97, "op": "eval", "expr": "expand((a+b+c+d+x)^14)"})
send_raw({"id": 98, "op": "eval", "expr": "1+1"})
send_raw({"id": 98, "op": "cancel"})
time.sleep(0.02)
send_raw({"id": 97, "op": "cancel"})
c1 = json.loads(proc.stdout.readline())
c2 = json.loads(proc.stdout.readline())
check("cancel of a queued request answers it as cancelled", c1["error"] == "cancelled" and c2["id"] == 98 and c2["error"] == "cancelled", (c1, c2))

# 15. Decimal readouts for results that aren't a single number
r, _ = rpc({"id": 1500, "op": "eval", "expr": "solve(2*x^2 - 6*x + 3 = 0, x)"})
items = r.get("numericItems") or []
check("solve with irrational roots has decimal items",
      r["ok"] and len(items) == 2 and abs(items[0]["re"] - 2.3660254) < 1e-6 and abs(items[1]["re"] - 0.6339746) < 1e-6
      and r["numeric"] == "[2.36603, 0.633975]", r)

r, _ = rpc({"id": 1501, "op": "eval", "expr": "solve([2*x + y = 4, x - y = 1], [x, y])"})
items = r.get("numericItems") or []
check("linear system with fractions has named decimal items",
      r["ok"] and [i["name"] for i in items] == ["x", "y"] and abs(items[0]["re"] - 5/3) < 1e-12, r)

r, _ = rpc({"id": 1502, "op": "eval", "expr": "solve(x^2 - 5*x + 6 = 0, x)"})
check("whole-number roots add no decimals", r["ok"] and r["numeric"] is None and r.get("numericItems") is None, r)

r, _ = rpc({"id": 1503, "op": "eval", "expr": "solve(x^2 + x + 1 = 0, x)"})
items = r.get("numericItems") or []
check("complex roots carry real and imaginary parts",
      r["ok"] and len(items) == 2 and abs(items[0]["re"] + 0.5) < 1e-12 and abs(abs(items[0]["im"]) - 0.8660254) < 1e-6, r)

r, _ = rpc({"id": 1504, "op": "eval", "expr": "[[1,2],[3,4]]^-1"})
check("matrix with fractions gets a decimal matrix", r["ok"] and r["numeric"] == "[[-2, 1], [1.5, -0.5]]", r)

r, _ = rpc({"id": 1505, "op": "eval", "expr": "diff(x^3/3 + sqrt(2)*x, x)"})
check("expression with a variable gets decimal constants", r["ok"] and r["numeric"] == "x^2 + 1.41421", r)

r, _ = rpc({"id": 1506, "op": "eval", "expr": "solve(cos(x) = x, x)"})
check("results that are already decimals add no second readout", r["ok"] and r["numeric"] is None, r)

r, _ = rpc({"id": 1507, "op": "eval", "expr": "1/3 + 1/6"})
check("single numbers keep their numericValue", r["ok"] and r["numericValue"] == 0.5 and r.get("numericItems") is None, r)

# 16. Hardening & correctness regressions (v1.2.1)
r, _ = rpc({"id": 1600, "op": "eval", "expr": "evalf(a)", "vars": {"a": "b", "b": "a"}})
check("cyclic vars in evalComplexImpl do not hang", r["ok"], r)

r, _ = rpc({"id": 1601, "op": "eval", "expr": "(" * 400 + "1" + ")" * 400})
check("deeply nested parens return error instead of segfault", (not r["ok"]) and "deep" in r.get("error", "").lower(), r)

r, _ = rpc({"id": 1602, "op": "eval", "expr": "sum(k, k, -5000000000000000000, 5000000000000000000)"})
check("huge sum range does not signed-overflow or hang", r["ok"] and "sum(" in r["exact"], r)

r, _ = rpc({"id": 1603, "op": "eval", "expr": "[[2,0],[0,2]]^1000000000000"})
check("unbounded matrix exponent returns range error", not r["ok"], r)

r, _ = rpc({"id": 1604, "op": "eval", "expr": "1e-500"})
check("decimal underflow 1e-500 evaluates cleanly to 0", r["ok"] and r["numericValue"] == 0.0, r)

r, _ = rpc({"id": 1605, "op": "eval", "expr": "1e-19 + 1e-19"})
check("tiny engineering values 1e-19 + 1e-19 are not zeroed", r["ok"] and abs(r["numericValue"] - 2e-19) < 1e-25, r)

r, _ = rpc({"id": 1606, "op": "eval", "expr": "1f"})
check("femto literal 1f keeps non-zero numeric readout", r["ok"] and r["numeric"] != "0" and abs(r["numericValue"] - 1e-15) < 1e-22, r)

r, _ = rpc({"id": 1607, "op": "eval", "expr": "sqrt(2)^2"})
check("sqrt(2)^2 simplifies to 2", r["ok"] and r["exact"] == "2", r)

r, _ = rpc({"id": 1608, "op": "eval", "expr": "limit((sin(x)+1)/x, x, 0)"})
check("L'Hopital does not mis-evaluate non-0/0 limit (sin(x)+1)/x", r["ok"] and r["exact"] != "1", r)

r, _ = rpc({"id": 1609, "op": "eval", "expr": "ilaplace(1/(s^2+1)^2, s, t)"})
check("ilaplace repeated quadratic 1/(s^2+1)^2 is non-zero with sin & cos", r["ok"] and r["exact"] != "0" and "sin(" in r["exact"] and "cos(" in r["exact"], r)

r, _ = rpc({"id": 1610, "op": "eval", "expr": "ilaplace(s/(s+1), s, t)"})
check("ilaplace improper rational s/(s+1) includes dirac(t)", r["ok"] and "dirac(t)" in r["exact"], r)

r, _ = rpc({"id": 1611, "op": "eval", "expr": "int(1/x^2, x, -1, 1)"})
check("definite integral rejects interior pole 1/x^2 on [-1,1]", not r["ok"], r)

r, _ = rpc({"id": 1612, "op": "eval", "expr": "int(sqrt(x), x, -4, 0)"})
check("definite integral over complex domain does not return 0", r["ok"] and r["exact"] != "0", r)

r, _ = rpc({"id": 1613, "op": "eval", "expr": "solve([x + j*y = 1 + 2*j, x - y = 0], [x, y])"})
items = r.get("numericItems") or []
check("complex linear system solves accurately",
      r["ok"] and len(items) == 2 and abs(items[0]["re"] - 1.5) < 1e-6 and abs(items[0]["im"] - 0.5) < 1e-6, r)

r, _ = rpc({"id": 1614, "op": "eval", "expr": "solve([2*x + y = 5, x - y = 1], [x, y])", "vars": {"x": "100"}})
check("solve([eqs],[vars]) shields bound vars from ctx.vars", r["ok"] and "x = 2" in r["exact"] and "y = 1" in r["exact"], r)

r, _ = rpc({"id": 1615, "op": "inspect", "expr": "1/s^2"})
stab = [it["exact"] for it in r.get("items", []) if it["label"] == "Stability"]
check("repeated jw-axis pole 1/s^2 is classified Unstable", r["ok"] and stab == ["Unstable"], r)

r, _ = rpc({"id": 1616, "op": "eval", "expr": "parallel(0, 0)"})
check("parallel(0, 0) evaluates cleanly to 0", r["ok"] and r["exact"] == "0", r)

r, _ = rpc({"id": 1617, "op": "eval", "expr": "diff(sin(x), x)", "angleMode": "deg"})
check("diff(sin(x), x) in deg mode includes pi/180", r["ok"] and "pi" in r["exact"] and "180" in r["exact"], r)

# Measure RSS of running process
rss_kb = int(subprocess.check_output(["ps", "-o", "rss=", "-p", str(proc.pid)], text=True).strip())
rss_mb = rss_kb / 1024.0
check(f"memory footprint < 30 MB ({rss_mb:.2f} MB)", rss_mb < 30.0, f"RSS={rss_mb:.2f} MB")

median_ms = sorted(latencies)[len(latencies) // 2]
p95_ms = sorted(latencies)[int(len(latencies) * 0.95)]
max_median_ms = float(os.environ.get("SCALAR_MAX_MEDIAN_MS", "15.0" if os.environ.get("CI") else "5.0"))
check(f"typical latency < {max_median_ms:g} ms (median={median_ms:.2f} ms, p95={p95_ms:.2f} ms)", median_ms < max_median_ms, f"median={median_ms:.2f} ms")

proc.stdin.close()
proc.wait(timeout=5)

print(f"\nSummary: {passed} passed, {failed} failed | RSS: {rss_mb:.2f} MB | median: {median_ms:.2f} ms | p95: {p95_ms:.2f} ms")
sys.exit(1 if failed else 0)
PY
