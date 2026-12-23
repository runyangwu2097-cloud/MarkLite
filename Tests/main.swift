import AppKit

try FileTests().testConflict()
try FileTests().testRoundTrip()
var index = Index()
let sample = "# 中文\n```\n# example\n```\n## End" as NSString
index.update(sample, range: NSMakeRange(0, sample.length), delta: sample.length)
precondition(index.outline.map { $0.title } == ["中文", "End"])
print("PASS files, conflict, encoding, outline")
let app = NSApplication.shared
let doc = MarkDocument()
let raw = "标题\r\n\r\n**中文**  \r\n"
try doc.read(from: Data(raw.utf8), ofType: "Markdown")
doc.makeWindowControllers()
doc.showWindows()
let e = doc.editor
precondition(e.string == raw)
let sel = NSMakeRange(8, 2)
e.setSelectedRange(sel)
e.toggle()
e.toggle()
precondition(e.selectedRange() == sel && e.string == raw)
e.wrap("*", "*")
e.breakUndoCoalescing()
doc.undoManager?.undo()
precondition(e.string == raw, "undo")
doc.undoManager?.redo()
precondition(e.string != raw, "redo")
e.setSelectedRange(NSRange(location: 0, length: 0))
e.setMarkedText(
  "zhong", selectedRange: NSMakeRange(5, 0), replacementRange: NSMakeRange(NSNotFound, 0))
precondition(e.hasMarkedText())
e.insertText("中", replacementRange: NSMakeRange(NSNotFound, 0))
precondition(e.string.hasPrefix("中标题") && !e.hasMarkedText())
print("PASS selection, undo/redo, marked text")
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
precondition(doc.isDocumentEdited)
let target = FileManager.default.temporaryDirectory.appendingPathComponent(
  UUID().uuidString + ".md")
defer { try? FileManager.default.removeItem(at: target) }
try doc.writeSafely(to: target, ofType: "Markdown", for: .saveAsOperation)
let bytes = try Data(contentsOf: target)
precondition(bytes == Data(e.string.utf8))
print("PASS safe save")
precondition(abs(doc.side.frame.width - 218) < 2)
doc.toggleSide()
doc.toggleSide()
precondition(!doc.side.isHidden)
let big = String(repeating: "## 段落\n正文 **粗体**\n", count: 8000)
let large = Editor(frame: NSMakeRect(0, 0, 650, 550))
large.load(big)
large.replace(NSMakeRange(3, 2), "新标题")
precondition(large.index.outline.first?.title == "新标题" && large.index.outline.count == 8000)
precondition(large.index.line(at: large.content.length) == 16001)
print("PASS sidebar and large edit")
let menuApp = App()
menuApp.applicationWillFinishLaunching(
  Notification(name: NSApplication.willFinishLaunchingNotification))
let items = NSApp.mainMenu!.items.flatMap { $0.submenu?.items ?? [] }
for key in ["s", "n", "o", "w", "z", "b", "i", "k", "f", "/", "0", "6", "+", "-"] {
  precondition(items.contains { $0.keyEquivalent == key })
}
let t = Editor(frame: NSMakeRect(0, 0, 700, 400))
t.load("# Title\n**bold** and `code`\n- item")
func fontAt(_ i: Int) -> NSFont {
  t.textStorage!.attribute(.font, at: i, effectiveRange: nil) as! NSFont
}
precondition(fontAt(0).pointSize > fontAt(9).pointSize)
precondition(NSFontManager.shared.traits(of: fontAt(10)).contains(.boldFontMask))
precondition(fontAt(22).isFixedPitch)
t.setSelectedRange(NSMakeRange(t.content.length, 0))
t.insertNewline(nil)
precondition(t.string.hasSuffix("- item\n- "))
t.insertNewline(nil)
precondition(t.string.hasSuffix("- item\n"))
t.insertText("[", replacementRange: NSMakeRange(NSNotFound, 0))
precondition(t.string.hasSuffix("[]"))
print("PASS menu bindings, Markdown styles and keyboard editing")
doc.fileURL = target
try doc.writeSafely(to: target, ofType: "Markdown", for: .saveOperation)
let external = Data("外部版本".utf8)
try external.write(to: target, options: .atomic)
do {
  try doc.writeSafely(to: target, ofType: "Markdown", for: .saveOperation)
  fatalError("conflict ignored")
} catch {}
let after = try Data(contentsOf: target)
precondition(after == external)
print("PASS external modification protected")
let finder = items.first {
  $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask.contains(.shift)
}!
e.window?.makeFirstResponder(e)
e.performTextFinderAction(finder)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
precondition(doc.scroll.isFindBarVisible)
print("PASS replace bar")
let live = MarkDocument()
live.initial =
  "# 标题\n\n**粗体** 和 *斜体*\n- [ ] 任务\n| 列 | 时间 |\n| --- | --- |\n| 早 | 9 |\n```swift\nlet x = 1\n```"
let original = live.initial
live.makeWindowControllers()
live.showWindows()
let v = live.editor
func hidden(_ i: Int) -> Bool {
  (v.textStorage!.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor)
    == NSColor.clear
}
v.setSelectedRange(NSMakeRange(3, 0))
precondition(!hidden(0) && hidden(6))
v.setSelectedRange(NSMakeRange(9, 0))
precondition(hidden(0) && !hidden(6))
v.setSelectedRange(v.content.range(of: "斜体"))
precondition(hidden(6) && !hidden(v.content.range(of: "*斜体").location))
v.toggle()
precondition(!hidden(0) && !hidden(6))
v.toggle()
precondition(v.string == original)
let taskOffset = v.content.range(of: "任务").location
v.toggleTask(at: taskOffset)
precondition(v.string.contains("[x]"))
v.toggleTask(at: taskOffset)
precondition(v.string == original)
let header = v.content.range(of: "| 列").location
precondition(hidden(header))
v.setSelectedRange(NSMakeRange(header + 2, 0))
precondition(!hidden(header))
let keyword = v.content.range(of: "let x").location
precondition(
  v.textStorage!.attribute(.foregroundColor, at: keyword, effectiveRange: nil) as? NSColor
    == NSColor.systemPurple)
print("PASS focus, selection, source, checkbox, table, fenced syntax")
