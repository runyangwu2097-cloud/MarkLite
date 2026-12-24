# MarkLite

[简体中文](README.zh-CN.md) · [User guide](docs/guide.md) · [Release notes](https://github.com/runyangwu2097-cloud/MarkLite/releases/tag/v0.5.0)

A native Markdown editor for Mac. Write in a single column, follow the outline through long documents and open diagrams for a closer look. MarkLite works offline with local files and requires no account.

**[Download MarkLite 0.5.0 for Apple Silicon](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.5.0/MarkLite-0.5.0-arm64.zip)** · [SHA-256](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.5.0/MarkLite-0.5.0-arm64.zip.sha256) · [All releases](https://github.com/runyangwu2097-cloud/MarkLite/releases)

Requires macOS 13 or later. Unzip the download and drag **MarkLite.app** into Applications. The release uses an ad hoc signature and is not notarized by Apple. macOS may block it on first launch.

![MarkLite 0.2.8 in light mode with the outline, a coastal illustration and a checklist](docs/v0.2.8/en-light.png)

## Reading and writing in 0.5.0

- **Work with long documents.** Ordinary paragraph edits use incremental layout. MarkLite prioritizes visible images and preloads nearby ones in the direction you scroll.
- **Navigate without editing.** Choose a heading in Outline to scroll smoothly to it. The heading stays formatted and focus stays in the sidebar. MarkLite respects Reduce Motion.
- **Fold a section.** Click the arrow beside a heading or press ⌥⌘L. Nested headings fold with it. Press ⇧⌥⌘L to expand everything. Following the outline reveals hidden destinations.
- **Edit in place.** Double-click a word or triple-click a paragraph to select it. Command-click, press Return or choose Edit from the context menu to edit. Press Esc to resume reading at the current position, or ⌘/ to switch between Live and Source.
- **Inspect diagrams.** Local images, including supported static SVGs, fit the text column. Double-click to preview, pinch or scroll to zoom, drag to pan and press Esc to return to your reading position. Command-click to edit the image link.
- **Work with structured notes.** Check off tasks, edit tables one row at a time and read syntax-highlighted code in light or dark mode. Long table cells wrap automatically.

![Dark mode in MarkLite 0.2.8 showing a table, inline code and a Swift code block](docs/v0.2.8/en-dark.png)

## Files and recovery

Open a file with ⌘O, a folder with ⇧⌘O or a new tab with ⌘T. Save with ⌘S. Named documents auto-save after three idle seconds by default. MarkLite preserves supported encodings and line endings. External changes to files and images refresh automatically. MarkLite preserves unsaved local edits and flags conflicts. Recovered drafts open as untitled documents.

## Build from source

MarkLite uses Swift, AppKit and TextKit 1. With Swift 5.9 or later and the Command Line Tools installed, run these commands from the repository root.

```sh
scripts/test
scripts/integration
scripts/stability
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

[Architecture](docs/architecture.md) · [Test report](docs/test-report.md) · [Performance](docs/performance-report.md) · [0.2.1 stability report](docs/stability-0.2.1.md)

## Development and packaging

- Run `scripts/benchmark` and `scripts/screenshots` in a logged-in graphical session. Use scripts/stability for invisible editor timings. An installed binary accepts --check-editor for an in-memory smoke test. Window capture requires screen recording permission.
- `scripts/deploy` installs a development-signed copy under ~/Applications. To pin an identity set MARKLITE_ID. Increase CFBundleVersion on upgrades.
- `scripts/package` builds a separate ad hoc signed ZIP and checksum for the host architecture. No Developer ID or notarization. Gatekeeper may block downloaded copies.
- For authorized maintainers only, push the tested commit to main and run `scripts/release --notes .build/release-notes.md`. If post-upload verification fails, keep dist and rerun with `--verify-only` on the same commit. The script compares the tag, bytes, checksum, signature and version before deleting the two local assets.

Use `scripts/deploy --keep-running` to leave an existing session open during a local upgrade. Restart to load the new build.

[MIT License](LICENSE)
