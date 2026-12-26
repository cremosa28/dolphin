// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <atomic>
#include <chrono>
#include <cstdint>

namespace SlippiIOSDiagnostics
{
// Monotonic, process-local counters. Producers never perform file I/O.
extern std::atomic<std::uint64_t> rendered_frames;
extern std::atomic<std::uint64_t> vblanks;
extern std::atomic<std::uint64_t> stalls;
extern std::atomic<std::uint64_t> rollback_loads;
extern std::atomic<std::uint64_t> missing_states;
extern std::atomic<std::uint64_t> last_online_us;
extern std::atomic<std::uint64_t> ping_us;
extern std::atomic<std::int32_t> online_frame;
extern std::atomic<std::uint64_t> match_number;

inline std::uint64_t NowUs()
{
  return std::chrono::duration_cast<std::chrono::microseconds>(
             std::chrono::steady_clock::now().time_since_epoch()).count();
}
}
