import AppKit

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.prohibited)
guard let dir = ProcessInfo.processInfo.environment["MARK_TEST_ROOT"] else {
  fail("missing sandbox")
}
let root = URL(fileURLWithPath: dir)
let file = root.appendingPathComponent("test.md")
let source = "# 早晨\r\n\r\n**海边**  \r\n"
let unsaved = "未命名的草稿\n🐚\n"
func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
@MainActor func check() async throws {
  let controller = NSDocumentController.shared
  if CommandLine.arguments.last == "resume" {
    guard
      let recovered = controller.documents.compactMap({ $0 as? MarkDocument }).first(where: {
        $0.editor.string == unsaved
      })
    else { fail("missing draft") }
    require(
      recovered.fileURL == nil && recovered.isDocumentEdited
        && recovered.windowControllers.count == 1)
    let data = try Data(contentsOf: file)
    require(data == Data("EXTERNAL".utf8))
    let journal = recovered.journal.url
    recovered.journal.enqueue(String(repeating: "草稿", count: 250000), name: "old") { _ in }
    recovered.close()
    await wait(0.15)
    require(!FileManager.default.fileExists(atPath: journal.path))
    print("PASS process restart restored untitled text, protected original, removed closed draft")
    exit(0)
  }
  try await externalChecks()
  try Data(source.utf8).write(to: file, options: .withoutOverwriting)
  let (raw, _) = try await controller.openDocument(withContentsOf: file, display: false)
  guard let d = raw as? MarkDocument else { fail("open failed") }
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  let e = d.editor
  require(e.window?.isVisible == false)
  await wait(0.3)
  e.setSelectedRange(NSMakeRange(4, 0))
  e.toggle()
  e.toggle()
  require(!d.isDocumentEdited && e.string == source)
  e.replace(NSMakeRange(e.content.length, 0), "海")
  let missing = NSMakeRange(NSNotFound, 0)
  for s in ["f", "fe", "feng"] {
    e.setMarkedText(s, selectedRange: NSMakeRange(s.utf16.count, 0), replacementRange: missing)
    require(e.composing)
  }
  await wait(3.4)
  let during = try Data(contentsOf: file)
  require(during == Data(source.utf8))
  require(!FileManager.default.fileExists(atPath: d.journal.url.path))
  e.insertText("风", replacementRange: missing)
  require(!e.composing && e.string == source + "海风")
  print("PASS held composition excluded from disk and checkpoint")
  for _ in 0..<75 {
    if (try? Data(contentsOf: file)) == Data((source + "海风").utf8) && !d.isDocumentEdited { break }
    await wait(0.1)
  }
  let result = try Data(contentsOf: file)
  print(
    "autosave", result.count, d.isDocumentEdited, d.saveFailed, d.saving, d.checkpoint != nil,
    d.editor.window?.attachedSheet != nil)
  fflush(stdout)
  require(result == Data((source + "海风").utf8) && !d.isDocumentEdited)
  print("PASS automatic save, exact CRLF and clean state")
  // A delayed preflight must not save an obsolete version or a newer edit early.
  d.background.async { Thread.sleep(forTimeInterval: 0.25) }
  e.replace(NSMakeRange(0, 0), "a")
  d.saveIfIdle()
  e.replace(NSMakeRange(0, 1), "local")
  await wait(0.6)
  let afterRace = try Data(contentsOf: file)
  require(afterRace == result)
  print("PASS stale preflight cancelled")
  try Data("EXTERNAL".utf8).write(to: file, options: .atomic)
  for _ in 0..<60 where !d.saveFailed { await wait(0.1) }
  let external = try Data(contentsOf: file)
  require(external == Data("EXTERNAL".utf8) && d.saveFailed)
  guard let second = try controller.openUntitledDocumentAndDisplay(false) as? MarkDocument else {
    fail("missing document")
  }
  second.makeWindowControllers()
  require(second.editor.window?.isVisible == false)
  second.editor.insertText(unsaved, replacementRange: NSMakeRange(NSNotFound, 0))
  for _ in 0..<50 where !FileManager.default.fileExists(atPath: second.journal.url.path) {
    await wait(0.1)
  }
  print(
    "checkpoint", second.isDocumentEdited, second.protectionEnabled, second.editor.string.count,
    second.draftFailed, second.checkpoint != nil)
  fflush(stdout)
  let snapshot = try Journal.read(second.journal.url)
  require(snapshot.text == unsaved)
  print("PASS autosave conflict, two hidden documents, checkpoint before abrupt exit")
  fflush(stdout)
  _exit(0)
}
Task { @MainActor in
  await wait(0.5)
  do { try await check() } catch {
    print(error)
    exit(1)
  }
}
app.run()

@MainActor func externalChecks() async throws {
  let u = root.appendingPathComponent("watch.md")
  let pic = root.appendingPathComponent("map.svg")
  let body =
    "# Guide\n\n## Fold\nfirst\n## Read\n" + (1...200).map { "第\($0)行 👏 hello\n" }.joined()
    + "![图](map.svg)\n"
  try Data(body.utf8).write(to: u)
  let svg =
    #"<svg xmlns="http://www.w3.org/2000/svg" width="300" height="160"><rect width="200" height="100" fill="red"/></svg>"#
  try Data(svg.utf8).write(to: pic)
  let (raw, _) = try await NSDocumentController.shared.openDocument(
    withContentsOf: u, display: false)
  let d = raw as! MarkDocument
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  let e = d.editor
  await wait(0.5)
  e.toggleHeading(e.index.outline[1])
  let cursor = e.content.range(of: "第88行")
  e.setSelectedRange(cursor)
  e.scrollRangeToVisible(cursor)
  await wait(0.15)
  func relative() -> CGFloat {
    let lm = e.layoutManager!
    return lm.lineFragmentRect(
      forGlyphAt: lm.glyphIndexForCharacter(at: e.content.range(of: "第88行").location),
      effectiveRange: nil
    ).minY - e.visibleRect.minY
  }
  let gap = relative()
  let next = String(repeating: "新增行\n", count: 10) + body
  try Data(next.utf8).write(to: u, options: .atomic)
  await wait(1)
  print("external", d.external.lastNotice, e.selectedRange(), e.folded, relative(), gap)
  fflush(stdout)
  require(e.string == next && !d.isDocumentEdited && !e.window!.isVisible)
  require(
    e.selectedRange() == e.content.range(of: "第88行") && e.folded.contains(e.index.outline[1].offset)
  )
  require(abs(relative() - gap) < 3, "position")
  try Data((next + "end").utf8).write(to: u)
  await wait(0.8)
  require(e.string == next + "end", "in place")
  _ = e.images.preview(pic) {}
  await wait(0.25)
  require(e.images.cache.object(forKey: pic as NSURL) != nil)
  try Data(svg.replacingOccurrences(of: "red", with: "blue").utf8).write(to: pic, options: .atomic)
  await wait(0.8)
  require(e.images.cache.object(forKey: pic as NSURL) == nil, "stale thumbnail")
  require(d.external.lastNotice == tr("Images updated", "外部图片已更新"), "images")
  d.refreshFromDisk(nil)
  await wait(0.4)
  require(d.external.lastNotice == tr("Up to date", "已刷新，文档为最新版本"))
  try FileManager.default.removeItem(at: u)
  await wait(0.55)
  require(e.string == next + "end")
  try Data(body.utf8).write(to: u, options: .atomic)
  await wait(0.9)
  require(e.string == body && !d.isDocumentEdited)
  d.close()
  print(
    "PASS external atomic save, in-place write, images, manual refresh, deletion, recreation, folds, caret and viewport"
  )
}
