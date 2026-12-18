# Sumlet 1.4.1 release test

Tested on 18 December 2026 on an Apple Silicon Mac. The local release is an arm64 app targeting macOS 13 or later. Its ad-hoc signature passed strict verification. Developer ID signing, notarization and testing on older macOS versions are outside this local test.

Sumlet 1.4.1 (build 6) was installed and relaunched from this project. The previous app is preserved under `build/Sumlet-v1.4.previous`. The installed release showed **11 MB and 0.0% CPU** in nine one-second samples from `top` at menu-only idle. With the notebook open, 14 samples of the optimized test app ranged from 0.0% to 0.1% CPU and showed 21 MB. These readings are rounded and depend on activity. The earlier four-second open-panel measurements varied from 0.34% to 2.88% during startup.

## Editing and memory

| Measurement | 1.4 | 1.4.1 |
| --- | ---: | ---: |
| Signed bundle on disk | 976 KiB | 808 KiB |
| Executable | 654,144 bytes | 582,464 bytes |
| Icon, all ten renditions | 325,695 bytes | 221,879 bytes |
| Menu at launch | 9.77 MiB | 9.19 MiB |
| Sample notebook open | 21.59 MiB | 21.30 MiB |
| After edits in a 1,000-line notebook | 22.70 MiB | 22.45 MiB |
| CPU per edit, 6 lines | 0.962 ms | 0.815 ms |
| CPU per edit, 300 lines | 3.625 ms | 1.647 ms |
| CPU per edit, 1,000 lines | 9.584 ms | 3.417 ms |
| 95th percentile elapsed time per edit, 1,000 lines | 9.900 ms | 3.721 ms |

Bundle sizes use disk allocation from `du -sk`. Editor measurements are medians of three runs of optimized builds with the same test driver and warm rate caches. Memory is Mach physical footprint. Small RAM differences can fall within run-to-run variation. Refreshing rates and allocating window surfaces can temporarily raise memory usage. For example, a launch that refreshed both feeds reached 32.25 MiB with the panel open.

The driver replaces a digit on the last line of mixed notebooks using AppKit text editing, calls displayIfNeeded, and times parsing, syntax coloring and drawing. After five warmups each run measures 100 edits in the smaller notebooks and 40 at 1,000 lines. CPU uses process time. Elapsed time excludes physical keyboard input and screen presentation.

The editor now colors only affected paragraphs, keeps a single autosave timer, and avoids repeated text measurement. Rust skips unnecessary text replacements and writes answers directly into one output string. The linker omits unused exports. Icon compression preserves the decoded data and macOS decoded all sizes.

## Verification

- All 15 Rust tests passed in debug and release. Rust formatting passed.
- The AppKit suite verified inline rename, copy and paste, wrapped and scrolled lines, variable dependencies, Unicode insertion and deletion, highlighting, Russian results, loan totals and monthly payments, undo, resize and size restoration in a new process.
- Forced rates refresh succeeded for both feeds with reference date 18 December 2026. A simulated failure preserved the last valid answers and revealed the error dot.
- 1,000 rapid edits passed autosave verification. Physical footprint measured 29.05 MiB at 500 edits and 25.53 MiB at 1,000. It settled at 25.64 MiB after hiding.
- 1,000 notebook switches, 200 resizes, 20 hide and show cycles, persistence and deletion passed. Footprint measured 32.44 MiB at 500 switches, 26.42 MiB at 1,000 and 26.63 MiB after hiding.
- The tests used isolated preferences and a private pasteboard. They did not change login settings or reboot the computer.

## Leak checks

The standalone C test evaluated and freed 100,000 eight-line notebooks through the shipping Rust interface. Apple's `leaks` reported **0 leaked bytes**. Without instrumentation the process measured 1,136 KiB at 1,000, 50,000 and 100,000 evaluations.

At exit, the five instrumented AppKit cases reported three NSXPCConnection root cycles each. All stacks originated in Apple's AppIntents LNProcessInstanceRegistryClient. A minimal status item without Sumlet code reproduced the same stacks. The menu-only run reported 18,256 bytes and each of the typing, notebook, interaction and network runs reported 18,624 bytes. No additional application-owned root was identified in these tests.

A live, stack-logged check with the notebook open also traced all three roots to AppIntents. The installed release reported 14,304 bytes in three matching LNDaemonApplicationInterface connection cycles. macOS restricted inspection of the signed process, so the stack attribution comes from the instrumented runs.

An older 1.4 session also showed one 112-byte CFData allocation and two 320-byte mutable dictionaries without allocation stacks. These did not recur in the 1.4.1 runs. Their cause remains unknown. The tests cover short sessions and repeated operations and cannot exclude leaks that require longer use.

See the [test commands](README.md#development). Local measurement logs are in `build/perf/`.
