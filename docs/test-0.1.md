# Verification — 0.1.0

Test host: arm64, macOS 26.7.3, Swift 6.3.3 Command Line Tools. Deployment target 13.0. Tested with a graphical login. Run `scripts/test` for the native checks. The test executable uses preconditions and exits nonzero on failure.

| Area | Evidence and limits |
| --- | --- |
| File fidelity | Passed exact byte checks for empty, Chinese, emoji, combining accents, trailing spaces, mixed LF/CRLF, UTF-8 with/without BOM, native BOM UTF-16 and 100,000 repeated lines. Rejected malformed UTF-8. |
| Document writes | Passed temporary NSDocument safe Save As and save. Replaced the target externally and checked refusal plus unchanged external bytes. Dirty state observed after undo grouping. Power loss and simultaneous writes during the check/write interval untested. |
| Editing | Passed heading, fenced heading exclusion, bold and inline code font assertions, mode/selection and CRLF fidelity, undo/redo, programmatic marked text composition and commit, lists and pair insertion. Physical IME candidate UI and all OS input sources unverified. |
| Navigation | Passed sidebar width and toggle checks, menu key registration, native replace bar opening, and an edit in a generated 8,000-section document. Full keyboard event sequences and interactive replacement not exhaustively exercised. |
| UI | Opened the Chinese sample in a running app. Inspected light 1060 × 730, dark 780 × 560 and source 650 × 470 content sizes with scripts/screenshots. Fixed initial sidebar collapse and unexpected resizing. |
| Lifetime | scripts/benchmark checks window release over 100 cycles. See performance report. No image resources are loaded by the editor, so image release is untested until image support ships. |
| Packaging | arm64 archive extracted and checked locally. GitHub upload and round trip intentionally unexecuted. |

Other unverified items include macOS 13 hardware, Intel, monitor handoff, direct Finder double-click associations, drag and drop, modal save/discard interactions, and real memory pressure. No file association defaults or privacy settings were changed.

[Light](light.png) · [Dark](dark.png) · [Source](source.png)
