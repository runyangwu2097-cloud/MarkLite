# MarkLite

[简体中文](README.zh-CN.md) · [User guide](docs/guide.md) · [Release notes](https://github.com/runyangwu2097-cloud/MarkLite/releases/tag/v0.9.8)

A native Markdown editor for Mac. Write in a single column, follow the outline through long documents and open diagrams for a closer look. MarkLite works offline with local files and requires no account.

**[Download MarkLite 0.9.8 DMG](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.dmg)** · [ZIP](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.zip) · [DMG checksum](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.dmg.sha256) · [ZIP checksum](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.zip.sha256) · [All releases](https://github.com/runyangwu2097-cloud/MarkLite/releases)

## What's new in 0.9.8

- Closing the last tab returns to the start page without creating an untitled document or closing the window.
- Browse files in Projects and jump to headings in Outline. Switching files preserves expanded folders and fixes sidebar flicker and inconsistent filename truncation.
- Every tab has a close button. Closing the active tab keeps the same window and zoom state.

## Test maps

- Edit test maps directly in Markdown. Use Tab to add a child, Enter to add a sibling, and Option–Tab to add a module. Try the [login regression example](Examples/TestMap.md).
- Filter by tag and status, update matching nodes in batches, and jump to the next failure. Module progress counts case titles only.
- P0–P2 badges, module progress bars and full-height content accents appear on the canvas and in PNG and SVG exports.

## Installation

Requires an Apple Silicon Mac running macOS 13 or later. Choose one installation method to avoid duplicate apps.

**DMG or ZIP.** Open the DMG, drag MarkLite to Applications, eject the disk and launch MarkLite from Applications. Alternatively, unzip the ZIP and move the app to Applications. Save your work and quit before replacing an older copy.

**Homebrew.** With [Homebrew](https://brew.sh/) installed, run the following command to install from the [project tap](https://github.com/runyangwu2097-cloud/homebrew-tap). If you installed manually, quit and move the old app out of Applications first.

```sh
brew install --cask runyangwu2097-cloud/tap/marklite
```

Quit MarkLite before upgrading.

```sh
brew update && brew upgrade --cask runyangwu2097-cloud/tap/marklite
```

To uninstall the app, run

```sh
brew uninstall --cask marklite
```

**Updates.** Choose **MarkLite → Check for Updates…** to look up the latest stable release on GitHub. The check runs only on request, sends no document contents and never installs or restarts the app.

**First launch.** All three methods distribute an ad hoc signed app without Apple notarization. macOS may block it. Check the source and download the matching .sha256 file alongside the archive. In that folder, run the command below. For ZIP, replace dmg with zip.

```sh
shasum -a 256 -c MarkLite-0.9.8-arm64.dmg.sha256
```

Stop if verification fails. A checksum confirms only that the files match. If you trust the source and macOS cannot verify the developer, see [Apple’s guidance](https://support.apple.com/en-us/102445). Keep Gatekeeper enabled.

![MarkLite 0.5.2 in light mode with the outline, a coastal illustration and a checklist](docs/v0.5.2/en-light.png)

## Tips for working with Markdown

- **Switch languages.** Choose **MarkLite → Language** to follow macOS or select English or Simplified Chinese. Menus, the sidebar and the status bar update immediately. Quit and reopen MarkLite to update system dialogs such as Open and Save. This setting affects only MarkLite.
- **Right-click where you work.** Format selected text, add a link or change the heading level. Right-click a heading to fold it, an image to preview it or a task to toggle its status.
- **Remove blank lines in place.** Backspace and forward delete at paragraph boundaries keep you in the paragraph editor without jumping to the bottom of the viewport.
- **Read selected text more easily.** Highlights sit behind the text, preserve syntax colors and follow inline code backgrounds without filling the gaps between lines.

### Long-document performance

Regular edits reflow one paragraph at a time. MarkLite loads visible images first and preloads nearby images in the direction you scroll. The outline keeps your destination highlighted during a jump and follows the page again when you scroll.

In one [hidden-window test](Tests/Page/main.swift) of 0.5.4, we edited a paragraph near the top of a 10,000-line document ten times. Median processing time to exit editing was **0.22 ms**. Across 1,300 scroll samples in another document with images, we detected no position drift or incorrect outline highlights. 6 intervals exceeded 16.67 ms. On-screen frame rates vary by device and document.

## Reading and editing

- **Fold a section.** Click the arrow beside a heading or press ⌥⌘L. Nested headings fold with it. Press ⇧⌥⌘L to expand everything. Following the outline reveals hidden destinations.
- **Edit in place.** Double-click a word or triple-click a paragraph to select it. Command-click, press Return or choose Edit from the context menu to edit with the native macOS input method. Press Esc to resume reading at the current position, or ⌘/ to switch between Live and Source.
- **Inspect diagrams.** Local images, including supported static SVGs, fit the text column. Double-click to preview supported static SVGs at up to 12× magnification. Pinch or scroll to zoom, drag to pan and press Esc to return to your reading position. Command-click to edit the image link.
- **Work with structured notes.** Check off tasks, edit tables one row at a time and read syntax-highlighted code in light or dark mode. Long table cells wrap automatically.

![Dark mode in MarkLite 0.5.2 showing a table, inline code and a Swift code block](docs/v0.5.2/en-dark.png)

## Files and recovery

**Project sidebar.** Use ⇧⌘O to add one or more project folders. MarkLite remembers project paths and manually expanded folders locally. Removing a project from its context menu keeps its files on disk. Opening a file in Finder does not add a project.

Click a document to open or reuse a tab in the current window. Switch tabs with Control-Tab or Control-Shift-Tab. The sidebar reveals and highlights the active file. Select a folder and press ⇧⌘N, use the new document button or choose New document here from its context menu. MarkLite adds .md when omitted and never overwrites a namesake.

Open a file with ⌘O or a new tab with ⌘T. Save with ⌘S. Named documents auto-save after three idle seconds by default. MarkLite preserves supported encodings and line endings. MarkLite refreshes files and images when they change on disk. Press ⌘R to refresh manually. MarkLite preserves unsaved local edits and flags conflicts. Recovered drafts open as untitled documents.

## Build from source

MarkLite uses Swift, AppKit, Core Text and TextKit 1. With Swift 5.9 or later and the Command Line Tools installed, run these commands from the repository root.

```sh
scripts/test
scripts/language-test
scripts/update-test
scripts/integration
scripts/stability
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

[Architecture](docs/architecture.md) · [Test report](docs/test-report.md) · [Performance](docs/performance-report.md) · [0.2.1 stability report](docs/stability-0.2.1.md)

## Development and packaging

- Run `scripts/benchmark` and `scripts/screenshots` in a logged-in graphical session. Use scripts/stability for invisible editor timings. An installed binary accepts --check-editor for an in-memory smoke test. Window capture requires screen recording permission.
- `scripts/deploy` installs a development-signed copy under ~/Applications. To pin an identity set MARKLITE_ID. Increase CFBundleVersion on upgrades.
- `scripts/package` builds an Apple Silicon DMG and ZIP with separate SHA-256 checksums. The release script verifies all four downloads before updating the Homebrew tap. See the [maintainer guide](docs/releasing.md).

[MIT License](LICENSE)
