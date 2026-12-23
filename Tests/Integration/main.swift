import AppKit

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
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
    recovered.close()
    require(!FileManager.default.fileExists(atPath: journal.path))
    print("PASS process restart restored untitled text, protected original, removed closed draft")
    exit(0)
  }
  try Data(source.utf8).write(to: file, options: .withoutOverwriting)
  let (raw, _) = try await controller.openDocument(withContentsOf: file, display: true)
  guard let d = raw as? MarkDocument else { fail("open failed") }
  let e = d.editor
  await wait(0.3)
  e.setSelectedRange(NSMakeRange(4, 0))
  e.toggle()
  e.toggle()
  require(!d.isDocumentEdited && e.string == source)
  e.replace(NSMakeRange(e.content.length, 0), "海风")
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
  e.replace(NSMakeRange(0, 0), "local")
  try Data("EXTERNAL".utf8).write(to: file, options: .atomic)
  for _ in 0..<60 where !d.saveFailed { await wait(0.1) }
  let external = try Data(contentsOf: file)
  require(external == Data("EXTERNAL".utf8) && d.saveFailed)
  guard
    let item = NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }).first(where: {
      $0.keyEquivalent == "t"
    })
  else { fail("missing tab command") }
  delegate.command(item)
  await wait(0.4)
  guard let second = controller.documents.first(where: { $0 !== d }) as? MarkDocument else {
    fail("missing second document")
  }
  require(second !== d && second.editor.window?.tabbedWindows?.count == 2)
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
  print("PASS autosave conflict, native tabs, checkpoint before abrupt exit")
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
