import AppKit

try FileTests().testConflict()
try FileTests().testRoundTrip()
var index = Index()
let sample = "# 中文\n```\n# example\n```\n## End" as NSString
index.update(sample, range: NSMakeRange(0, sample.length), delta: sample.length)
require(index.outline.map { $0.title } == ["中文", "End"])
print("PASS files, conflict, encoding, outline")
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let doc = MarkDocument()
let raw = "标题\r\n\r\n**中文**  \r\n"
try doc.read(from: Data(raw.utf8), ofType: "Markdown")
doc.makeWindowControllers()
doc.editor.window?.alphaValue = 0
let e = doc.editor
require(e.string == raw)
let sel = NSMakeRange(8, 2)
e.setSelectedRange(sel)
e.toggle()
e.toggle()
require(e.selectedRange() == sel && e.string == raw)
e.wrap("*", "*")
e.breakUndoCoalescing()
doc.undoManager?.undo()
require(e.string == raw, "undo")
doc.undoManager?.redo()
require(e.string != raw, "redo")
e.setSelectedRange(NSRange(location: 0, length: 0))
e.setMarkedText(
  "zhong", selectedRange: NSMakeRange(5, 0), replacementRange: NSMakeRange(NSNotFound, 0))
require(e.hasMarkedText())
e.insertText("中", replacementRange: NSMakeRange(NSNotFound, 0))
require(e.string.hasPrefix("中标题") && !e.hasMarkedText())
print("PASS selection, undo/redo, marked text")
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
require(doc.isDocumentEdited)
let target = FileManager.default.temporaryDirectory.appendingPathComponent(
  UUID().uuidString + ".md")
defer { try? FileManager.default.removeItem(at: target) }
try doc.writeSafely(to: target, ofType: "Markdown", for: .saveAsOperation)
let bytes = try Data(contentsOf: target)
require(bytes == Data(e.string.utf8))
print("PASS safe save")
require(abs(doc.side.frame.width - 1080 * 302.5 / 1920) < 2)
doc.toggleSide()
doc.toggleSide()
require(!doc.side.isHidden)
let big = String(repeating: "## 段落\n正文 **粗体**\n", count: 8000)
let large = Editor(frame: NSMakeRect(0, 0, 650, 550))
large.load(big)
large.replace(NSMakeRange(3, 2), "新标题")
require(large.index.outline.first?.title == "新标题" && large.index.outline.count == 8000)
require(large.index.line(at: large.content.length) == 16001)
print("PASS sidebar and large edit")
let menuApp = App()
menuApp.applicationWillFinishLaunching(
  Notification(name: NSApplication.willFinishLaunchingNotification))
let items = NSApp.mainMenu!.items.flatMap { $0.submenu?.items ?? [] }
for key in ["s", "n", "o", "w", "z", "b", "i", "k", "f", "/", "0", "6", "+", "-"] {
  require(items.contains { $0.keyEquivalent == key })
}
let t = Editor(frame: NSMakeRect(0, 0, 700, 400))
t.load("# Title\n**bold** and `code`\n- item")
func fontAt(_ i: Int) -> NSFont {
  t.textStorage!.attribute(.font, at: i, effectiveRange: nil) as! NSFont
}
require(fontAt(0).pointSize > fontAt(9).pointSize)
require(NSFontManager.shared.traits(of: fontAt(10)).contains(.boldFontMask))
require(fontAt(22).isFixedPitch)
t.setSelectedRange(NSMakeRange(t.content.length, 0))
t.insertNewline(nil)
require(t.string.hasSuffix("- item\n- "))
t.insertNewline(nil)
require(t.string.hasSuffix("- item\n"))
t.insertText("[", replacementRange: NSMakeRange(NSNotFound, 0))
require(t.string.hasSuffix("[]"))
print("PASS menu bindings, Markdown styles and keyboard editing")
doc.fileURL = target
try doc.writeSafely(to: target, ofType: "Markdown", for: .saveOperation)
let external = Data("外部版本".utf8)
try external.write(to: target, options: .atomic)
do {
  try doc.writeSafely(to: target, ofType: "Markdown", for: .saveOperation)
  fail("conflict ignored")
} catch {}
let after = try Data(contentsOf: target)
require(after == external)
print("PASS external modification protected")
let finder = items.first {
  $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask.contains(.shift)
}!
e.window?.makeFirstResponder(e)
e.performTextFinderAction(finder)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
require(doc.scroll.isFindBarVisible)
print("PASS replace bar")
let live = MarkDocument()
live.initial =
  "# 标题\n\n**粗体** 和 *斜体*\n- [ ] 任务\n| 列 | 时间 |\n| --- | --- |\n| 早 | 9 |\n```swift\nlet x = 1\n```"
let original = live.initial
live.makeWindowControllers()
live.editor.window?.alphaValue = 0
let v = live.editor
func hidden(_ i: Int) -> Bool {
  (v.textStorage!.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor)
    == NSColor.clear
}
v.setSelectedRange(NSMakeRange(3, 0))
require(!hidden(0) && hidden(6))
v.setSelectedRange(NSMakeRange(9, 0))
require(hidden(0) && !hidden(6))
v.setSelectedRange(v.content.range(of: "斜体"))
require(hidden(6) && !hidden(v.content.range(of: "*斜体").location))
v.toggle()
require(!hidden(0) && !hidden(6))
v.toggle()
require(v.string == original)
let taskOffset = v.content.range(of: "任务").location
v.toggleTask(at: taskOffset)
require(v.string.contains("[x]"))
v.toggleTask(at: taskOffset)
require(v.string == original)
let header = v.content.range(of: "| 列").location
require(hidden(header))
v.setSelectedRange(NSMakeRange(header + 2, 0))
require(!hidden(header))
let keyword = v.content.range(of: "let x").location
require(
  v.textStorage!.attribute(.foregroundColor, at: keyword, effectiveRange: nil) as? NSColor
    == NSColor.systemPurple)
print("PASS focus, selection, source, checkbox, table, fenced syntax")
let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent(
  UUID().uuidString, isDirectory: true)
try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: sandbox) }
let images = Images()
images.base = sandbox
let fixture = URL(fileURLWithPath: "Examples/assets/coast.png")
let payload = try Data(contentsOf: fixture)
let markdown = try images.save(payload, ext: "png")
let name = String(markdown.dropFirst(9).dropLast())
let file = images.local(name)!
let bytesSaved = try Data(contentsOf: file)
require(
  bytesSaved == payload && images.local("../outside.png") == nil
    && images.local("https://example.org/remote.png") == nil)
let thumb = Images.thumbnail(file)!
require(thumb.width == 1400 && thumb.height == 420)
var completed = false
_ = images.preview(file) { completed = true }
for _ in 0..<80 where !completed { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025)) }
require(completed && images.cache.object(forKey: file as NSURL) != nil)
images.purge()
require(images.cache.object(forKey: file as NSURL) == nil)
let clipboard = NSPasteboard.withUniqueName()
defer { clipboard.releaseGlobally() }
clipboard.setData(payload, forType: .png)
v.images.base = sandbox
require(v.insertImages(clipboard, at: NSMakeRange(v.content.length, 0)))
require(v.string.contains("![image]("))
let journal = Journal(sandbox.appendingPathComponent("copy.draft"))
try journal.write(original, name: "草稿")
let draft = try Journal.read(journal.url)
require(draft.text == original && draft.name == "草稿")
journal.discard()
require(!FileManager.default.fileExists(atPath: journal.url.path))
print("PASS private clipboard, local asset, thumbnail, cache release and draft round trip")
let ime = Editor(frame: NSMakeRect(0, 0, 640, 400))
ime.load("原文")
var changes = [String]()
ime.changed = { changes.append(ime.string) }
for word in ["n", "ni", "nih", "nihao"] {
  ime.setMarkedText(
    word, selectedRange: NSMakeRange(word.count, 0), replacementRange: NSMakeRange(NSNotFound, 0))
  ime.leaveMarkup(nil)
  require(!ime.previewing && ime.hasMarkedText())
  require(changes.isEmpty)
}
ime.insertText("你好", replacementRange: NSMakeRange(NSNotFound, 0))
require(changes == ["你好原文"], "IME commits once")
ime.setMarkedText(
  "A", selectedRange: NSMakeRange(1, 0), replacementRange: NSMakeRange(NSNotFound, 0))
ime.unmarkText()
require(changes.last == ime.string && changes.count == 2, "unmark commits once")
print("PASS no intermediate pinyin callbacks and exactly one committed change")
let diagramStart = #"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">"#
func decodeDiagram(_ body: String) -> CGImage? {
  Images.diagram(Data((diagramStart + body + "</svg>").utf8))
}
require(decodeDiagram(#"<rect width="50" height="30" fill="red"/>"#)?.height == 700)
for bad in ["<script/>", #"<image href="file:///test"/>"#, #"<rect fill="url(other)"/>"#] {
  require(decodeDiagram(bad) == nil)
}
let sentence = String(repeating: "长句换行", count: 60)
let rendered = TableCells(
  row: "| **标题** | " + sentence + " |", divider: "| --- | --------- |", width: 420, pointSize: 16,
  header: false)
require(rendered?.values.map { $0.string } == ["标题", sentence])
require((rendered?.height ?? 0) > 100)
print("PASS static diagrams and wrapped table cells")
v.setSelectedRange(NSMakeRange(header + 2, 0))
let beforeEscape = v.string
let escape = NSEvent.keyEvent(
  with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
  characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)!
v.keyDown(with: escape)
require(hidden(header) && v.selectedRange().location == header + 2 && v.string == beforeEscape)
v.setSelectedRange(NSMakeRange(header + 3, 0))
require(!hidden(header))
let sections = MarkDocument()
let foldSample =
  "# First\nintro\n## Child\n" + String(repeating: "中文\n", count: 100)
  + "```\n# Fake\n```\n# Last\nend"
sections.initial = foldSample
sections.makeWindowControllers()
let ev = sections.editor
let hs = ev.index.outline
require(hs.count == 3)
func top(_ n: Int) -> CGFloat {
  let lm = ev.layoutManager!
  lm.ensureLayout(for: ev.textContainer!)
  return lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: n), effectiveRange: nil).minY
}
let beforeFold = top(hs[2].offset)
ev.toggleHeading(hs[1])
let afterFold = top(hs[2].offset)
require(!ev.shouldChangeText(in: NSMakeRange(hs[2].offset - 1, 1), replacementString: ""))
require(ev.folded.isEmpty && ev.string == foldSample)
ev.toggleHeading(hs[1])
require(afterFold - top(hs[1].offset) < 65 && beforeFold > afterFold + 1000, "section height")
ev.toggleHeading(hs[0])
require(top(hs[2].offset) < 80)
let savedFold = try sections.data(ofType: "Markdown")
require(savedFold == Data(foldSample.utf8))
ev.toggleHeading(hs[0])
require(ev.folded == [hs[1].offset])
ev.replace(NSMakeRange(9, 0), "新的")
require(ev.folded == [hs[1].offset + 2])
ev.setSelectedRange(ev.content.range(of: "中文"))
require(ev.folded.isEmpty && ev.string.contains("Fake"))
ev.toggleSection(nil)
ev.toggle()
require(ev.folded.isEmpty && ev.source)
print("PASS Escape, nested sections, heading offsets, hidden navigation, source and save")
let typography = Editor(frame: NSMakeRect(0, 0, 720, 560))
typography.load("# A\n## B\n### C\n#### D\n##### E\n###### F\n正文")
for (label, points) in zip(["A", "B", "C", "D", "E", "F", "正文"], [26, 22, 19, 18, 17, 16, 17]) {
  let offset = typography.content.range(of: label).location
  let font = typography.textStorage?.attribute(.font, at: offset, effectiveRange: nil) as? NSFont
  require(font?.pointSize == CGFloat(points), "heading scale " + label)
}
print("PASS compact heading sizes and unchanged body")

// A mixed font run must retain the last stroke at fractional scroll origins.
func checkTableInk(_ scale: Int, _ offset: CGFloat) {
  let width = 240 * scale
  let height = 54 * scale
  guard
    let cell = TableCells(
      row: "| 首行 `abc` 的前几项 |", divider: "| --- |", width: 240, pointSize: 17, header: false),
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else { fail("table bitmap") }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  let cg = context.cgContext
  NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
  cg.translateBy(x: 0, y: CGFloat(height))
  cg.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
  NSColor.white.setFill()
  NSRect(x: 0, y: 0, width: 240, height: 54).fill()
  NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
    cell.draw(in: NSRect(x: 0, y: offset, width: 240, height: cell.height), header: false)
  }
  func bottom(_ x: Int, _ end: Int) -> Int {
    for y in (12 * scale..<34 * scale).reversed() {
      for i in x * scale..<end * scale
      where (bitmap.colorAt(x: i, y: y)?.greenComponent ?? 1) < 0.82 { return y }
    }
    return -1
  }
  let hook = bottom(30, 37)
  let reference = bottom(94, 100)
  require(
    hook > 0 && reference > 0 && hook >= reference,
    "clipped hook at \(scale)x \(offset): \(hook) \(reference)")
}
for scale in [1, 2] { for y: CGFloat in [0, 0.25, 0.5, 0.75] { checkTableInk(scale, y) } }
print("PASS mixed-font table ink at 1x and 2x")
