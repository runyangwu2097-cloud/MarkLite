# MarkLite 0.2.1 stability checks

Apple Silicon, macOS 26.7.3. Build 3. The running 0.2.0 installation remained open during testing and the bundle swap. The old process still uses its original executable until relaunched. Its original signed bundle was retained in a hidden sibling directory. No privacy permissions were changed.

## Installed application

The four available MarkLite incident reports were associated with a prior workspace signature failure and three earlier integration assertion traps. None identified the installed executable under ~/Applications. No new report was observed during these checks. Absence of a report cannot exclude termination without a crash log.

The developer-signed application passed strict code signature verification. Twenty independent invocations of the new installed executable with `--check-editor` all returned success. This path starts AppKit with a prohibited activation policy, before attaching the application delegate. It loads a generated mixed Chinese/emoji CRLF document into an unordered document window, switches modes, checks selection, commits marked input and compares serialized bytes. It skips restoration, normal launch UI and real user files. It does not test physical keyboard latency, the candidate panel, active window rendering or long-term foreground stability.

## Background timings

Run `scripts/stability` to build an optimized runner. Repeat against the sources of e2e5cc4 with the same runner to compare the previous version. The measured window stays offscreen. The sizes are UTF-16 units. Setup is one document window construction including initial layout, excluding disk read and source generation. Each P95 is elapsed milliseconds for synchronous editor calls. Input inserts 100 Chinese characters near the front. Cursor measures 200 moves within that line. Each of 40 composition sequences sets four successive marked ranges then commits one character. This differs from the 0.2.0 display-inclusive benchmark.

| Size | Version | Setup ms | Input P95 | Cursor P95 | Composition P95 |
| ---: | --- | ---: | ---: | ---: | ---: |
| 10,000 | 0.2.0 | 73.84 | 0.42 | 0.094 | 3.31 |
| 10,000 | 0.2.1 | 70.82 | 0.35 | 0.041 | 2.07 |
| 100,000 | 0.2.0 | 43.61 | 15.14 | 6.524 | 67.88 |
| 100,000 | 0.2.1 | 45.73 | 0.69 | 0.042 | 3.63 |
| 500,000 | 0.2.0 | 56.19 | 13.94 | 6.636 | 68.25 |
| 500,000 | 0.2.1 | 156.14 | 2.18 | 0.047 | 18.31 |

Sampling the isolated baseline showed repeated font fixing in TextKit. Resolving lazy attributes up front adds about 100 ms at 500k in this run. Limiting the pass to the first 32,768 units brought 100k composition P95 back to 67.98 ms. The full pass was retained. The 500k composition numbers varied across runs, with a final worst sample of 51.78 ms. Large-line and many-heading edits still have linear work.

## Regression coverage

- scripts/stability passed 1,000 deterministic mixed edits. After each step, UTF-8 bytes and incremental line, fence and heading indexes matched a full reference rebuild. Cases included emoji, combining characters, Chinese, CRLF, selection replacement and mode changes.
- scripts/test passed the editor and file checks plus callback counts during composition and unmarking. It does not order any window onscreen.
- scripts/integration passed a 3.4-second candidate hold, byte-preserving autosave, invalidation of delayed save work by a new edit, external-change protection, two hidden documents, abrupt exit, restoration in another process and closing with a queued draft write. This version skips onscreen tab interaction.
- The arm64 ZIP passed extraction, version, ad hoc signature and SHA-256 checks. There was no GitHub Release.
