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
extern std::atomic<std::uint64_t> last_frame_us;
extern std::atomic<std::uint64_t> frame_gap_max_us;
extern std::atomic<std::uint64_t> frame_gaps_over_25ms;
extern std::atomic<std::uint64_t> frame_gaps_over_50ms;
extern std::atomic<std::uint64_t> ping_peak_us;
extern std::atomic<std::uint64_t> startup_stall_polls;
extern std::atomic<std::uint64_t> drawable_wait_max_us;
extern std::atomic<std::uint64_t> drawable_wait_over_8ms;
extern std::atomic<std::uint64_t> drawable_unavailable;

inline void ObserveMax(std::atomic<std::uint64_t>& counter, std::uint64_t value)
{
  auto previous = counter.load(std::memory_order_relaxed);
  while (value > previous &&
         !counter.compare_exchange_weak(previous, value, std::memory_order_relaxed))
  {
  }
}

inline std::uint64_t NowUs()
{
  return std::chrono::duration_cast<std::chrono::microseconds>(
             std::chrono::steady_clock::now().time_since_epoch()).count();
}
}
