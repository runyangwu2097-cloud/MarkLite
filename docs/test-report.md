# Verification · 0.2.0

See [0.2.1 installed-binary tests and background measurements](stability-0.2.1.md) for the newer build.

Apple Silicon, macOS 26.7.3, Swift 6.3.3. Deployment target 13.0. [0.1 checks](test-0.1.md) remain in the suite.

- scripts/test passed exact-byte encoding and newline checks, external conflict rejection, safe save, programmatic marked text, undo/redo, outline, selection, menu bindings, find bar and large edits. Additional checks passed for focus reveal, selection expansion, mode changes, task toggling, table editing, code color, private clipboard, asset bytes, blocked remote and escaping paths, 2400 × 720 to 1400 × 420 thumbnail, cache purge and draft persistence.
- scripts/integration passed twice after runner isolation. It opened a generated CRLF document, saved edits on idle, refused an external overwrite, opened a second tab, checkpointed unsaved Chinese text and exited without a normal close. A second process restored a separate untitled document, checked the original bytes and removed the draft on close.
- Three development crashes were traced to assertion traps in the original integration runner, which used the production executable name. A delayed dirty flag and assuming an active current document made the tests unreliable. The save code now checks bytes when necessary. The runner uses bounded polling, explicit document references, normal failure exits and its own executable name. A separate earlier development build failed code signature validation. Installed and packaged builds were verified independently.
- scripts/benchmark completed all three sizes and 100 open/close cycles. See [measurements](performance-report.md).
- Inspected native [light](light.png), [dark](dark.png), [inline focus](focus.png), [image and code](media.png) and [source](source.png) windows. Corrected table rendering across fallback font runs. Verified the installed build opened the example. No new MarkLite crash report appeared during the final checks.
- Checked ZIP contents, version, ad hoc signature and SHA-256. No public release uploaded.

Not verified on macOS 13 hardware or Intel. Physical IME candidate UI, every drag source, multiple monitors, power loss, actual system memory pressure, long-term use and concurrent writers during replacement remain unverified. Image removal is intentionally manual. Syntax matching is a Markdown subset.
