# MarkLite

[简体中文](README.zh-CN.md) · [User guide](docs/guide.md) · [Performance](docs/performance-report.md)

A native, local Markdown editor for macOS 13+. Write in a centered column, jump between headings, and switch to monospaced source without changing the file. Built with Swift, AppKit and TextKit 1. No accounts, network requests or web runtime.

![MarkLite showing a Chinese travel journal](docs/light.png)

## Try 0.2.1

Use a Mac with Swift 5.9 or newer and Command Line Tools. From the repository root run the following.

```sh
scripts/test
scripts/integration
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

Use ⌘O to open Markdown or text, ⇧⌘O for a folder, ⌘/ for source and ⇧⌘F for replacement. Save immediately with ⌘S. Named documents save automatically after three idle seconds by default. UTF-8, optional BOM and BOM-marked UTF-16 round trip with original newlines. Conflicting writes to the original file are refused. Keep your own backups.

Live mode reveals Markdown around the caret. Toggle tasks, edit pipe tables one row at a time, paste images into saved documents and use ⌘T for a native tab. Local recovery reopens drafts as untitled copies. See [verification](docs/test-report.md) and [architecture](docs/architecture.md).

## Development and packaging

- Run `scripts/benchmark` and `scripts/screenshots` in a logged-in graphical session. Use scripts/stability for invisible editor timings. An installed binary accepts --check-editor for an in-memory smoke test. Window capture requires screen recording permission.
- `scripts/deploy` installs a development-signed copy under ~/Applications. To pin an identity set MARKLITE_ID. Increase CFBundleVersion on upgrades.
- `scripts/package` builds a separate ad hoc signed ZIP and checksum for the host architecture. No Developer ID or notarization. Gatekeeper may block downloaded copies.
- For authorized maintainers only, push the tested commit to main and run `scripts/release --notes .build/release-notes.md`. If post-upload verification fails, keep dist and rerun with `--verify-only` on the same commit. The script compares the tag, bytes, checksum, signature and version before deleting the two local assets.

MIT licensed. No GitHub Release has been published for this preview.

[0.2.1 stability report](docs/stability-0.2.1.md). For a live upgrade, `scripts/deploy --keep-running` exchanges signed bundles and keeps the previous bundle. Restart at a convenient time to load the new executable.
