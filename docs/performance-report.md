# Release performance — 0.1.0

Apple Silicon, macOS 26.7.3, Swift 6.3.3. Run scripts/benchmark from an interactive session with no other builds running. The following is one uninterrupted final run. Values vary with OS rendering, focus, system load and cache state.

| Characters | Launch ms | Stable MiB | Lifetime peak MiB | Idle CPU % | Input P95 ms | 2 s after typing MiB |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | 510.22 | 30.44 | 119.34 | 0.048 | 3.93 | 110.84 |
| 10,000 | 197.12 | 50.44 | 132.94 | 0.070 | 3.87 | 78.31 |
| 100,000 | 221.10 | 63.05 | 137.25 | 0.082 | 16.70 | 52.58 |

The pre-input footprint and idle CPU meet the three budgets in this run. Peak and post-input footprints can be substantially higher. The initial process exceeded 500 ms and the largest input missed 16 ms. Each row is a new process. Only the first launch approximates cold startup. No reboot or disk cache flush was performed. The later two launches can use cached system libraries. Launch measures process spawn through first window display, including generated content and excluding disk reading and actual keyboard delivery.

The optimized instrumented binary uses the same editor. A separate bundle ID and ignored restoration state prevent stale test windows. The single-window assertion passed for each sample. Earlier unisolated measurements had multiple restored windows and were discarded. A preliminary isolated run overlapped other work and measured 46.61 / 42.42 / 120.99 MiB before input. These targets are not guaranteed.

Physical footprint and lifetime peak come from Mach task_vm_info, sampled after four seconds and after typing. Process CPU uses clock over eight idle seconds. Generated text repeats a Chinese heading, emphasis and blank line. The test inserts 100 individual Chinese characters at the front with 20 ms pauses. P95 includes NSTextView insertion and synchronous displayIfNeeded, excluding hardware, candidate composition, deferred statistics and compositor latency.

100 blank document window cycles finished with zero live tracked windows at every ten-cycle checkpoint. At 20, 50, 100 and three seconds after the loop, footprint was 45.02, 42.99, 46.30 and 26.63 MiB. No sustained upward trend was observed. This does not prove the absence of all leaks.

Optimization work reduced viewport layout during edits, replaced sorting all headings with ordered local replacement, delayed large outline refreshes and removed sidebar blur. Editing at the front still shifts all later offsets, and TextKit can invalidate layout downstream. These are candidates for profiling alongside window creation and transient display allocations. No attribution of the launch or peak-memory cost to a specific system component has been verified.

## Final log (measurement lines only)

```
launch ms 510.22225013002753
ready 0
visible editors 1
stable footprint 30.44 MiB lifetimeMax 80.70 MiB
idle % 0.04805376188947653
input p95 ms 3.9290417917072773 footprint 110.84 MiB lifetimeMax 119.34 MiB
launch ms 197.12362485006452
ready 10000
visible editors 1
stable footprint 50.44 MiB lifetimeMax 132.94 MiB
idle % 0.07036695420665003
input p95 ms 3.870875108987093 footprint 78.31 MiB lifetimeMax 132.94 MiB
launch ms 221.09570796601474
ready 100000
visible editors 1
stable footprint 63.05 MiB lifetimeMax 128.05 MiB
idle % 0.08209121295434052
input p95 ms 16.69558323919773 footprint 52.58 MiB lifetimeMax 137.25 MiB
10 footprint 89.16 MiB lifetimeMax 99.78 MiB released true true live 0
20 footprint 45.02 MiB lifetimeMax 99.78 MiB released true true live 0
30 footprint 42.92 MiB lifetimeMax 99.78 MiB released true true live 0
40 footprint 42.97 MiB lifetimeMax 99.78 MiB released true true live 0
50 footprint 42.99 MiB lifetimeMax 99.78 MiB released true true live 0
60 footprint 44.95 MiB lifetimeMax 99.78 MiB released true true live 0
70 footprint 42.34 MiB lifetimeMax 99.78 MiB released true true live 0
80 footprint 48.11 MiB lifetimeMax 99.78 MiB released true true live 0
90 footprint 48.13 MiB lifetimeMax 99.78 MiB released true true live 0
100 footprint 46.30 MiB lifetimeMax 99.78 MiB released true true live 0
after settling footprint 26.63 MiB lifetimeMax 99.78 MiB live 0
```
