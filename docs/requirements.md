# 0.1.0 plan
1. Establish UTF-8 (including BOM), BOM UTF-16 and exact newline round trips. Refuse ambiguous saves. Test against generated fixtures.
2. Build AppKit document windows, incremental Markdown styling, source toggle, outline and file tree, find/replace, status, bilingual menus and keyboard editing. Verify marked text, undo and selection.
3. Exercise release builds in both appearances and multiple sizes. Measure footprint (40/60/120 MiB blank/10k/100k), idle CPU (<0.1%), p95 input (<16 ms), launch (<500 ms), 100 window cycles. Package, verify and install locally. Publish source only.
4. Defer syntax folding, image management, table layout, tasks, code highlighting, dedicated tabs and recovery to 0.2. Export, focus, math, diagrams and preferences follow in 0.3.

# 0.2.0 scope

Reveal source only for the active block or inline token. Preserve source bytes, selected UTF-16 ranges and IME composition. Provide clickable task controls, editable table rows, code coloring, native tabs, local image imports with bounded previews, conflict-aware idle saves and draft recovery. Exercise a two-process restart using disposable files. Keep test executables distinct from the installed app.
