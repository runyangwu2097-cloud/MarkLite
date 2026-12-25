# Releasing MarkLite

Run from the repository root on an Apple Silicon Mac with the Command Line Tools, Git and GitHub CLI. The GitHub CLI and Git must have write access to MarkLite and [homebrew-tap](https://github.com/runyangwu2097-cloud/homebrew-tap). Only publish from a reviewed, clean commit on origin/main.

1. Update both version keys in Info.plist, the download links and checksums in both READMEs, and prepare bilingual release notes in `.build/release-notes.md`.
2. Run `scripts/update-test --live` to test GitHub’s latest-release redirect. This optional online check is separate from the offline tests. Run `scripts/package` for a local DMG and ZIP rehearsal. Keep the installed development copy separate.
3. Commit and push the reviewed changes to main. Run `scripts/release --notes .build/release-notes.md`. The script runs the editor, update, language and integration tests, creates the archives and checksums, and publishes the four assets on a new tag.
4. The script checks the tag, compares all downloads byte for byte, verifies both SHA-256 files, mounts the DMG read-only, and checks both bundles for architecture, ad hoc signature, identifier and version. Only the latest verified release can update the Cask. Git pushes the generated `Casks/marklite.rb` and verifies it against the remote before deleting the four local assets.
5. If the release exists but verification or tap publication failed, keep the original files in dist. Fix the connectivity or permissions issue and run `scripts/release --verify-only` from the same commit. Do not rebuild the archives or move a published tag. A digest mismatch requires investigation.
6. Confirm the public installation and upgrade paths on a test Mac. Check the release page and run `scripts/update-test --live` again.

The public app is ad hoc signed. This workflow does not request a certificate, submit anything for notarization, or modify Gatekeeper.
