# Release measurements · 0.2.0

See [0.2.1 installed-binary tests and background measurements](stability-0.2.1.md) for the newer build.

macOS 26.7.3, arm64, Swift 6.3.3. Run scripts/benchmark. One separate optimized MLBench process per sample. Each process verifies one visible editor and no restored documents. The background run orders the window behind other windows. It cannot represent foreground compositing or keyboard-to-screen latency.

| UTF-16 units | Launch ms | Stable MiB | Peak MiB | Idle CPU % | P95 ms | 2 s after input MiB |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | 614.08 | 21.99 | 115.86 | 0.028 | 3.48 | 40.74 |
| 10,000 | 178.89 | 45.99 | 121.97 | 0.061 | 4.57 | 46.22 |
| 100,000 | 197.77 | 56.81 | 121.13 | 0.040 | 16.53 | 47.13 |

The pre-input memory targets were met. Peak use was higher. First process launch exceeded 500 ms. At 100k the P95 missed 16 ms. Later launches benefit from warm caches. Reboot-level cold launch was not tested. Startup includes generating text but excludes file reads. The initial foreground pass measured 706 ms startup, 25.08 / 43.11 / 54.06 MiB stable and 1.77 / 1.78 / 15.76 ms P95. Its idle CPU was 1.210 / 0.059 / 0.528 percent during other desktop activity. Foreground idle CPU is not consistently below target.

The source repeats Chinese headings, bold text and blank lines. Mach task_vm_info supplies physical footprint after 4 s and lifetime peak through input. CPU is process clock time divided by 8 s wall time. Input samples are 100 individual insertions near the start at roughly 20 ms intervals, including synchronous display and excluding IME, hardware and later asynchronous work. A front edit still shifts later structural offsets. Full text counts and local checkpoint writes are delayed. No profiler attribution of startup overhead is claimed.

100 transparent blank window cycles ended with zero tracked live windows and 20.08 MiB after settling. The earlier foreground pass also tracked zero remaining windows with 31.99 MiB after settling. Neither establishes leak freedom. [Previous version](performance-0.1.md).

## Background log

```
launch ms 614.0825420152396
ready 0
visible editors 1
stable footprint 21.99 MiB lifetimeMax 22.86 MiB
idle % 0.02769870116284521
input p95 ms 3.4809582866728306 footprint 40.74 MiB lifetimeMax 115.86 MiB
launch ms 178.89458290301263
ready 10000
visible editors 1
stable footprint 45.99 MiB lifetimeMax 109.50 MiB
idle % 0.061440240849934755
input p95 ms 4.568041767925024 footprint 46.22 MiB lifetimeMax 121.97 MiB
launch ms 197.7732500527054
ready 100000
visible editors 1
stable footprint 56.81 MiB lifetimeMax 120.34 MiB
idle % 0.04047868337344402
input p95 ms 16.532416688278317 footprint 47.13 MiB lifetimeMax 121.13 MiB
10 footprint 38.19 MiB lifetimeMax 39.38 MiB released true true live 0
20 footprint 34.00 MiB lifetimeMax 41.22 MiB released true true live 0
30 footprint 30.22 MiB lifetimeMax 45.11 MiB released true true live 0
40 footprint 30.30 MiB lifetimeMax 45.11 MiB released true true live 0
50 footprint 36.06 MiB lifetimeMax 45.11 MiB released true true live 0
60 footprint 29.61 MiB lifetimeMax 45.11 MiB released true true live 0
70 footprint 37.72 MiB lifetimeMax 45.11 MiB released true true live 0
80 footprint 33.38 MiB lifetimeMax 45.11 MiB released true true live 0
90 footprint 39.59 MiB lifetimeMax 45.11 MiB released true true live 0
100 footprint 35.83 MiB lifetimeMax 45.11 MiB released true true live 0
after settling footprint 20.08 MiB lifetimeMax 45.11 MiB live 0
```
