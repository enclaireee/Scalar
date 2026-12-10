#pragma once

#include <optional>
#include <string>

#ifdef USE_GIAC
#include <giac/config.h>
#include <giac/giac.h>

namespace scalar {

struct GiacResult {
    std::string exact;
    std::string latex;
};

inline std::optional<GiacResult> evalWithGiac(const std::string& exprStr) {
    try {
        static giac::context ctx;
        giac::gen g(exprStr, &ctx);
        giac::gen res = giac::eval(g, 1, &ctx);
        if (res.type == giac::_STRNG && res.subtype == -1) return std::nullopt;
        GiacResult out;
        out.exact = res.print(&ctx);
        out.latex = giac::gen2tex(res, &ctx);
        return out;
    } catch (...) {
        return std::nullopt;
    }
}

} // namespace scalar
#endif
