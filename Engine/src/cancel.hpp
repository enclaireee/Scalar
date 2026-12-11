#pragma once

#include <atomic>
#include <stdexcept>

namespace scalar {

// Cooperative cancellation for the request currently being computed.
// The stdin reader thread sets the flag when the client sends {"op":"cancel","id":N} for the
// running request; long-running loops call checkCancel() and unwind with CancelledError.
inline std::atomic<bool>& cancelFlag() {
    static std::atomic<bool> flag{false};
    return flag;
}

struct CancelledError : std::runtime_error {
    CancelledError() : std::runtime_error("cancelled") {}
};

inline void checkCancel() {
    if (cancelFlag().load(std::memory_order_relaxed)) throw CancelledError();
}

} // namespace scalar
