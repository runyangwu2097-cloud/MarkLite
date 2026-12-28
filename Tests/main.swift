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
require(abs(doc.side.frame.width - 236) < 1, "default sidebar width at 1080 points, got \(doc.side.frame.width)")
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
require(
  items.contains { $0.action == #selector(App.checkForUpdates(_:)) && $0.target === menuApp },
  "update menu")
for key in ["s", "n", "o", "w", "z", "b", "i", "k", "f", "/", "0", "6", "+", "-"] {
  require(items.contains { $0.keyEquivalent == key })
}
let t = Editor(frame: NSMakeRect(0, 0, 700, 400))
t.load("# Title\n**bold** and `code`\n- item")
func fontAt(_ i: Int) -> NSFont {
  t.textStorage!.attribute(.font, at: i, effectiveRange: nil) as! NSFont
}
require(fontAt(0).pointSize > fontAt(9).pointSize)
require(fontAt(10) == NSFont.systemFont(ofSize: t.size, weight: .semibold))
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
require(abs(v.frame.width - live.scroll.contentSize.width) < 1 && v.inkWidth > 600,
  "initial editor layout: \(v.frame.width), viewport \(live.scroll.contentSize.width), sidebar \(live.side.frame.width)")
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
require(Images.ratio(at: file) == 0.3, "PNG dimensions before decoding")
let thumb = Images.thumbnail(file)!
require(thumb.width == 1400 && thumb.height == 420)
let fitted = Images.thumbnail(file, pixels: 2048, targetWidth: 1440)
require(fitted?.width == 1440 && fitted?.height == 432, "PNG prepared at display size")
var completed = false
_ = images.preview(file) { completed = true }
for _ in 0..<80 where !completed { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025)) }
require(completed && images.cache.object(forKey: file as NSURL) != nil)
require(images.cachedPreview(file, width: 720) === images.cache.object(forKey: file as NSURL))
images.purge()
require(images.cache.object(forKey: file as NSURL) == nil)
require(images.cachedPreview(file, width: 720) == nil)
// A cold image must start decoding during styling, without a draw pass.
let preload = Editor(frame: NSMakeRect(0, 0, 720, 480))
preload.images.base = sandbox
preload.load("正文\n" + markdown + "\n")
for _ in 0..<80 where preload.images.cache.object(forKey: file as NSURL) == nil {
  RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
}
require(preload.images.cache.object(forKey: file as NSURL) != nil, "image prefetch before draw")
require(preload.images.height(for: name, width: 720) == 224, "prefetched image height")
preload.images.purge()
preload.prefetchReturningImages(
  in: NSMakeRange(0, preload.content.length), previous: NSRange(), store: preload.textStorage!)
for _ in 0..<80 where preload.images.cache.object(forKey: file as NSURL) == nil {
  RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
}
require(preload.images.cache.object(forKey: file as NSURL) != nil, "returning image after eviction")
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
let tallSVG = Data(
  #"<svg xmlns="http://www.w3.org/2000/svg" width="600" height="1200"><rect width="600" height="1200" fill="white"/></svg>"#
    .utf8)
let portrait = Images.diagram(tallSVG, targetWidth: 1100)
require(portrait?.width == 1100 && portrait?.height == 2200, "portrait SVG preserves Retina width")
let narrowSVG = Data(
  #"<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1000"><rect width="1" height="50" fill="red"/></svg>"#
    .utf8)
let narrow = Images.diagram(narrowSVG, targetWidth: 1452)
require(
  narrow != nil && narrow!.height <= 8192 && narrow!.width * narrow!.height <= 2048 * 1904,
  "bounded SVG")
print("PASS display-sized thumbnails and portrait SVG limits")
for bad in ["<script/>", #"<image href="file:///test"/>"#, #"<rect fill="url(other)"/>"#] {
  require(decodeDiagram(bad) == nil)
}
let sentence = String(repeating: "长句换行", count: 60)
let rendered = TableCells(
  row: "| **标题** | " + sentence + " |", divider: "| --- | --------- |", width: 420, pointSize: 16,
  header: false)
require(rendered?.values.map { $0.string } == ["标题", sentence])
require(
  (rendered?.values.first?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    == NSFont.systemFont(ofSize: 14, weight: .semibold))
require((rendered?.height ?? 0) > 100)
func breakCells(_ text: String) -> TableCells {
  TableCells(
    row: "| " + text + " | 测试 |", divider: "| --- | --- |", width: 720,
    pointSize: 17, header: false)!
}
let oneLine = breakCells("第一行第二行")
for tag in ["<br>", "<BR/>", "<br />"] {
  let cells = breakCells("第一行" + tag + "第二行")
  require(cells.values[0].string == "第一行\n第二行" && cells.height > oneLine.height)
}
require(breakCells("**甲<br>乙**<br>`<br>`").values[0].string == "甲\n乙\n<br>")
require(breakCells("甲<br><br>乙").height > breakCells("甲<br>乙").height)
print("PASS table hard breaks, repeated breaks and literal inline code")
print("PASS static diagrams and wrapped table cells")
v.setSelectedRange(NSMakeRange(header + 2, 0))
let beforeEscape = v.string
let escape = NSEvent.keyEvent(
  with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
  characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)!
v.keyDown(with: escape)
require(!v.shouldDrawInsertionPoint && v.insertionPointColor.alphaComponent == 0)
require(hidden(header) && v.selectedRange().location == header + 2 && v.string == beforeEscape)
v.setSelectedRange(NSMakeRange(header + 3, 0))
require(v.insertionPointColor == Reading.accent)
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

func checkReaderLayout() throws {
  let reader = MarkDocument()
  let sample = "首行前 gjpqy"
  let headings = (1...6).map { String(repeating: "#", count: $0) + " " + sample }
  let fixture = (headings + [sample, "```c", sample, "```", "首行 `cpu` 的前 8 个累计计数"])
    .joined(separator: "\n")
  try reader.read(from: Data(fixture.utf8), ofType: "Markdown")
  reader.makeWindowControllers()
  let view = reader.editor
  let window = view.window!
  let layout = view.layoutManager!
  for width: CGFloat in [1240, 1440, 1101] {
    window.setContentSize(NSSize(width: width, height: 740))
    window.layoutIfNeeded()
    let pixels = reader.side.frame.width * window.backingScaleFactor
    require(abs(pixels - pixels.rounded()) < 0.001, "fractional sidebar pixels")
  }
  reader.syncOutline()
  for row in 0..<6 {
    let cell = reader.tree.view(atColumn: 0, row: row, makeIfNecessary: true) as! NSTableCellView
    let label = cell.textField!
    require(label.bounds.height >= label.intrinsicContentSize.height, "outline height")
  }
  let samples = try NSRegularExpression(pattern: sample).matches(
    in: fixture, range: NSMakeRange(0, fixture.utf16.count))
  require(samples.count == 8)
  for size: CGFloat in [12, 15, 17, 20, 24, 32] {
    view.size = size
    view.refresh()
    for match in samples {
      let glyph = layout.glyphIndexForCharacter(at: match.range.location)
      let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      let baseline = layout.location(forGlyphAt: glyph).y
      let run = view.textStorage!.attributedSubstring(from: match.range)
      let ink = CTLineGetBoundsWithOptions(
        CTLineCreateWithAttributedString(run), .useGlyphPathBounds)
      require(
        !ink.isEmpty && baseline >= ink.maxY && baseline - ink.minY <= line.height,
        "glyph outside line at \(match.range.location), size \(size)")
    }
  }
  reader.close()
}
try checkReaderLayout()
print("PASS sidebar pixels, outline height and mixed-script ink in headings, body and code")

func checkScrollReuse() {
  let reader = MarkDocument()
  reader.initial = String(repeating: "正文 **重点** 和 `code`。\n", count: 1200)
  reader.makeWindowControllers()
  let editor = reader.editor
  editor.window?.layoutIfNeeded()
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
  editor.leaveMarkup(nil)
  editor.refresh()
  let first = editor.lastViewport
  for y in stride(from: 96, through: 2880, by: 96) {
    editor.scroll(NSPoint(x: 0, y: CGFloat(y)))
    editor.paint()
  }
  let styled = editor.lastViewport
  require(styled.location == first.location && styled.length > first.length)
  let at = editor.content.range(of: "重点").location
  func emphasis() -> NSFont {
    editor.textStorage!.attribute(.font, at: at, effectiveRange: nil) as! NSFont
  }
  let font = emphasis()
  editor.scroll(.zero)
  editor.paint()
  require(editor.lastViewport == styled && font == emphasis())
  let caret = editor.selectedRange()
  let revision = editor.revision
  let until = Date(timeIntervalSinceNow: 2)
  while NSMaxRange(editor.lastViewport) < editor.content.length && Date() < until {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
  }
  require(NSMaxRange(editor.lastViewport) == editor.content.length, "idle style coverage")
  require(editor.revision == revision && editor.selectedRange() == caret && editor.previewing)
  require(editor.visibleRect.minY == 0 && !reader.isDocumentEdited)
  editor.scroll(NSPoint(x: 0, y: 9200))
  editor.refresh()
  require(editor.lastViewport.location > 0)
  let timeout = Date(timeIntervalSinceNow: 3)
  while editor.lastViewport.length < editor.content.length && Date() < timeout {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
  }
  require(editor.lastViewport == NSMakeRange(0, editor.content.length), "prepare above jump")
  require(editor.selectedRange() == caret && editor.previewing && !reader.isDocumentEdited)
  editor.refresh()
  editor.toggle()
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
  require(editor.source && !editor.previewing && editor.lastViewport.length < editor.content.length)
  reader.close()
}
checkScrollReuse()
print("PASS reverse scroll retains styled paragraphs")

func checkReadingOutline() {
  let reader = MarkDocument()
  reader.initial = (0..<6).map { n in
    "# Section \(n)\n" + String(repeating: "中文段落\n", count: 30)
  }.joined()
  reader.makeWindowControllers()
  let editor = reader.editor
  func waitForPaint(_ interval: Double = 0.06) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
  }
  waitForPaint()
  editor.leaveMarkup(nil)
  editor.layoutManager!.ensureLayout(for: editor.textContainer!)
  waitForPaint()
  let caret = editor.selectedRange()
  for row in [2, 4, 1, 0] {
    let lm = editor.layoutManager!
    let glyph = lm.glyphIndexForCharacter(at: reader.rows[row].heading.offset)
    let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    let y = row == 0 ? 0 : line.minY + editor.textContainerOrigin.y - 24
    editor.scroll(NSPoint(x: 0, y: y))
    waitForPaint()
    require(
      reader.tree.selectedRow == row, "scroll expected \(row), got \(reader.tree.selectedRow)")
    require(editor.selectedRange() == caret && editor.previewing && editor.outlineTimer == nil)
  }
  reader.tree.selectRowIndexes(IndexSet(integer: 5), byExtendingSelection: false)
  reader.jump()
  waitForPaint(0.08)
  editor.scroll(NSPoint(x: 0, y: 160))
  waitForPaint(0.4)
  require(
    editor.outlineTimer == nil && abs(editor.visibleRect.minY - 160) < 1,
    "outline animation reclaimed manual scroll")
  require(reader.tree.selectedRow == 0 && editor.previewing)
  reader.close()
}
checkReadingOutline()
print("PASS viewport outline tracking, preserved caret and interrupted jump")

func checkListAlignment() {
  let view = Editor(frame: NSMakeRect(0, 0, 360, 520))
  let sample =
    "- **旅行计划包含多天行程**，每天都记录出发时间和预计抵达的地点。\n"
    + "*   **旅行计划包含多条线路**，把每条线路的交通时间和沿途停留时间加起来。\n"
    + "  + 子项\n"
  view.load(sample)
  view.leaveMarkup(nil)
  let lm = view.layoutManager!
  for size: CGFloat in [14, 17, 22] {
    view.size = size
    view.refresh()
    lm.ensureLayout(for: view.textContainer!)
    var markers = [NSRect]()
    view.decorations(view.bounds) { kind, prefix, box in
      guard kind == "bullet" else { return }
      markers.append(box)
      if markers.count > 2 { return }
      let first = lm.glyphIndexForCharacter(at: NSMaxRange(prefix) + 2)
      var run = NSRange()
      let line = lm.lineFragmentRect(forGlyphAt: first, effectiveRange: &run)
      let baseline = line.minY + view.textContainerOrigin.y + lm.location(forGlyphAt: first).y
      let ink = CTLineGetBoundsWithOptions(
        CTLineCreateWithAttributedString(
          view.textStorage!.attributedSubstring(from: NSMakeRange(NSMaxRange(prefix) + 2, 4))),
        .useGlyphPathBounds)
      require(abs(baseline - ink.midY - box.midY) < 1.5, "bullet vertical alignment")
      let next = NSMaxRange(run)
      let second = lm.lineFragmentRect(forGlyphAt: next, effectiveRange: nil)
      let x = line.minX + lm.location(forGlyphAt: first).x
      require(abs(second.minX + lm.location(forGlyphAt: next).x - x) < 1, "hanging indent")
    }
    require(
      markers.count == 3 && markers[0].minX == markers[1].minX
        && markers[2].minX > markers[1].minX, "list indentation")
    require(view.string == sample)
  }
}
checkListAlignment()
print("PASS list marker center, wrap and nesting")

func checkQuoteRule() {
  let view = Editor(frame: NSMakeRect(0, 0, 740, 1200))
  let quote = "> **⚠️ 行程统计** " + String(repeating: "按日期累计沿途停留时间，", count: 10)
  view.load(quote + "\n普通段落\n")
  view.leaveMarkup(nil)
  let lm = view.layoutManager!
  let tc = view.textContainer!
  for width: CGFloat in [740, 360, 600] {
    view.setFrameSize(NSSize(width: width, height: 1200))
    view.refresh()
    lm.ensureLayout(for: tc)
    func fragment(_ offset: Int) -> NSRect {
      lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: offset), effectiveRange: nil)
        .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
    }
    let first = fragment(0)
    let last = fragment(quote.utf16.count - 1)
    let next = fragment(quote.utf16.count + 1)
    require(last.minY > first.maxY)
    var bars = [NSRect]()
    view.decorations(view.bounds) { kind, _, box in if kind == "quote" { bars.append(box) } }
    require(
      bars.count == 1 && bars[0].minY == first.minY && bars[0].maxY == last.maxY
        && bars[0].maxY <= next.minY, "whole quote height")
    bars.removeAll()
    view.decorations(last.insetBy(dx: 0, dy: 3)) { kind, _, box in
      if kind == "quote" { bars.append(box) }
    }
    require(bars.count == 1 && bars[0].maxY == last.maxY, "quote continuation repaint")
  }
}
checkQuoteRule()
print("PASS full quote rule, resizing and continuation repaint")

func checkReaderTransition() {
  let doc = MarkDocument()
  let value = "# 文档\n## 收起\n内容\n## 阅读\n" + String(repeating: "测试 **重点** 和 `code`\n", count: 90)
  doc.initial = value
  doc.makeWindowControllers()
  let editor = doc.editor
  editor.leaveMarkup(nil)
  let title = editor.index.outline[1]
  editor.toggleHeading(title)
  editor.layoutManager!.ensureLayout(for: editor.textContainer!)
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.09))
  editor.scroll(NSPoint(x: 0, y: 460))
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
  let original = editor.visibleRect.origin
  let selection = doc.tree.selectedRow
  let position = (value as NSString).range(
    of: "重点", options: [],
    range: NSMakeRange(260, (value as NSString).length - 260)
  ).location
  editor.setSelectedRange(NSMakeRange(position, 0))
  require(!editor.previewing && editor.folded.contains(title.offset))
  editor.leaveMarkup(nil)
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
  require(
    editor.previewing && editor.visibleRect.origin == original && doc.tree.selectedRow == selection)
  require(editor.folded.contains(title.offset) && editor.string == value)
  doc.close()
}
checkReaderTransition()
print("PASS reading/editing round trip preserves folds, outline, viewport and source")

func checkReadingInvalidation() {
  let doc = MarkDocument()
  doc.initial = "- 任务\n普通段落\n"
  doc.makeWindowControllers()
  let view = doc.editor
  view.leaveMarkup(nil)
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
  require(view.window?.isVisible == false)
  func snapshot() -> Data {
    view.layoutManager!.ensureLayout(for: view.textContainer!)
    let area = NSMakeRect(0, 0, 360, 120)
    let rep = view.bitmapImageRepForCachingDisplay(in: area)!
    view.cacheDisplay(in: area, to: rep)
    return rep.representation(using: .png, properties: [:])!
  }
  let list = snapshot()
  require(snapshot() == list, "cached list changed")
  view.replace(NSMakeRange(0, 1), ">")
  view.leaveMarkup(nil)
  let quote = snapshot()
  require(quote != list, "stale list after editing")
  view.refresh()
  require(snapshot() == quote, "incremental rendering differs from fresh layout")
  doc.close()
}
checkReadingInvalidation()
print("PASS cached list to quote matches fresh layout")

func checkInlineInk() {
  let view = Editor(frame: NSMakeRect(0, 0, 820, 600))
  view.load("在编辑器中调用 `export_document_pdf()`。它先将当前文档复制到临时目录。\n")
  view.leaveMarkup(nil)
  let ink = view.content.range(of: "export_document_pdf()")
  let lm = view.layoutManager!
  for width: CGFloat in [820, 350, 540] {
    view.setFrameSize(NSSize(width: width, height: 600))
    view.refresh()
    lm.ensureLayout(for: view.textContainer!)
    var boxes = [NSRect]()
    view.backgroundBoxes(in: view.bounds, inline: { boxes.append($0) }, code: { _ in })
    for i in ink.location..<NSMaxRange(ink) {
      let glyph = lm.glyphIndexForCharacter(at: i)
      let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      let point = lm.location(forGlyphAt: glyph)
      let baseline = line.minY + view.textContainerOrigin.y + point.y
      let x = line.minX + view.textContainerOrigin.x + point.x
      let font = view.textStorage!.attribute(.font, at: i, effectiveRange: nil) as! NSFont
      require(
        boxes.contains {
          x >= $0.minX && x < $0.maxX && $0.minY <= baseline - font.ascender
            && $0.maxY >= baseline - font.descender
        }, "inline highlight must cover visible glyphs")
    }
    require(
      view.textStorage!.attribute(.inlineCode, at: ink.location - 1, effectiveRange: nil) == nil)
  }
}
checkInlineInk()
print("PASS inline backgrounds follow visible glyphs across line wraps")

func checkPageClicks() {
  let document = MarkDocument()
  document.initial =
    "# 标题\n- [ ] 待办事项\n普通文字内容\n\n| Name | Value |\n| --- | --- |\n| **Hello** | 中文<br>`Health` |\n"
  document.makeWindowControllers()
  document.editor.leaveMarkup(nil)
  document.showPage()
  let page = document.page
  require(page.window?.isVisible == false)
  func event(_ p: NSPoint, _ type: NSEvent.EventType = .leftMouseDown, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(
      with: type, location: page.convert(p, to: nil), modifierFlags: [], timestamp: 0,
      windowNumber: page.window!.windowNumber, context: nil, eventNumber: 1, clickCount: clicks,
      pressure: 1)!
  }
  page.rows = PageRows(page.compose(width: 800))
  let row = page.rows.first { $0.kind == "row" }!
  let table = row.table!
  let chinese = CGPoint(x: row.box.minX + table.widths[0] + 12, y: row.box.minY + 16)
  page.mouseDown(with: event(chinese, clicks: 2))
  require(
    page.selection.length > 0
      && NSLocationInRange(
        page.selection.location, (document.editor.string as NSString).range(of: "中文")),
    "Chinese cell")
  let point = CGPoint(x: row.box.minX + table.widths[0] + 12, y: row.box.maxY - 16)
  page.mouseDown(with: event(point, clicks: 2))
  require(
    (document.editor.string as NSString).substring(with: page.selection) == "Health",
    "table code after break")
  page.mouseDown(with: event(CGPoint(x: row.box.minX + 13, y: row.box.minY + 16), clicks: 2))
  require(
    (document.editor.string as NSString).substring(with: page.selection) == "Hello", "bold cell")
  page.mouseDown(with: event(point, clicks: 3))
  require(page.selection == row.range && page.input == nil, "triple click table row")
  let box = page.rows[2].box
  page.mouseDown(with: event(CGPoint(x: box.minX + 1, y: box.minY + 10)))
  page.mouseDragged(with: event(CGPoint(x: box.minX + 60, y: box.minY + 10), .leftMouseDragged))
  require(page.selection.length > 0 && page.input == nil && page.shown, "drag in reading mode")
  let task = page.rows[1].box
  page.mouseDown(with: event(CGPoint(x: task.minX + 8, y: task.midY)))
  require(page.rows[1].kind == "done" && page.input == nil, "single-click checkbox")
  func checkCenter(_ row: PageRow) {
    let first = row.lines[0]
    let ink = CTLineGetBoundsWithOptions(first.text, .useGlyphPathBounds)
    require(abs(row.control.midY - (row.box.minY + first.baseline - ink.midY)) < 0.5)
  }
  checkCenter(page.rows[0])
  let triangle = page.rows[0].control
  page.mouseDown(with: event(CGPoint(x: triangle.midX, y: triangle.midY)))
  require(document.editor.folded.contains(0) && page.input == nil, "single-click fold")
  checkCenter(page.rows[0])
  document.close()
  let wrapped = MarkDocument()
  wrapped.initial = "## 四、业务代码侵入\n正文\n### " + String(repeating: "换行标题", count: 18) + "\n正文\n"
  wrapped.makeWindowControllers()
  wrapped.editor.leaveMarkup(nil)
  wrapped.showPage()
  for size: CGFloat in [14, 17, 24] {
    wrapped.editor.size = size
    wrapped.editor.refresh()
    let rows = wrapped.page.compose(width: 320)
    require(rows[2].lines.count > 1)
    checkCenter(rows[0])
    checkCenter(rows[2])
  }
  wrapped.close()
}
checkPageClicks()
print("PASS reading selection, task and fold controls")

func checkPageIndexes() {
  let urls = (0..<3).map { URL(fileURLWithPath: "/fixture/\($0).png") }
  var reference = (0..<1025).map { i in
    PageRow(
      range: NSMakeRange(i * 10, 9),
      box: NSMakeRect(0, CGFloat(i * 20), 240, 20),
      image: urls[i % 3], heading: Heading(title: "标题", offset: i * 10, level: 2))
  }
  var rows = PageRows(reference)
  var images = PageImages(rows)
  for i in [0, 512, 1024, 127, 128, 129, 511, 10, 0] {
    let height: CGFloat = i.isMultiple(of: 2) ? 75 : 12
    let delta = height - reference[i].box.height
    let n = i.isMultiple(of: 2) ? 3 : -1
    rows.resize(i, height: height)
    rows.edit(i, delta: n)
    reference[i].box.size.height = height
    reference[i].range.length += n
    for j in (i + 1)..<reference.count {
      reference[j].range.location += n
      reference[j].heading?.offset += n
      reference[j].box.origin.y += delta
    }
  }
  for i in reference.indices {
    require(
      rows[i].box == reference[i].box && rows[i].range == reference[i].range
        && rows[i].heading == reference[i].heading, "incorrect suffix at \(i)")
  }
  require(images[urls[0]] == Array(stride(from: 0, to: rows.count, by: 3)))
  for y: CGFloat in [4200, 16000, 8200, 0] {
    let rect = NSMakeRect(0, y, 240, 120)
    let nearby = images.nearby(rect, in: rows)
    let visible = reference.indices.filter { reference[$0].box.intersects(rect) }
    require(Array(nearby.prefix(visible.count)) == visible && nearby.count < 32)
    if y == 8200 { require(nearby[visible.count] == visible[0] - 1) }
  }
}
checkPageIndexes()
print("PASS height, UTF-16 and direction-aware image indexes")

func checkBlankDeletion() {
  for newline in ["\n", "\r\n"] {
    for (row, backward) in [(71, true), (72, true), (70, false), (71, false)] {
      let d = MarkDocument()
      let prefix = String(repeating: "前文段落" + newline, count: 70)
      let suffix = String(repeating: "下面的文字" + newline, count: 80)
      d.initial = prefix + "上方🍎" + newline + newline + suffix
      d.makeWindowControllers()
      d.editor.leaveMarkup(nil)
      d.showPage()
      let p = d.page
      d.pageScroll.frame = NSMakeRect(0, 31, 850, 650)
      p.rebuild()
      require(!p.window!.isVisible)
      let range = p.rows[row].range
      p.restore((range.location, 280))
      p.edit(at: backward ? range.location : NSMaxRange(range))
      let before = p.visibleRect.minY
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: p.window!.windowNumber, context: nil,
        characters: backward ? "\u{7f}" : "\u{f728}",
        charactersIgnoringModifiers: backward ? "\u{7f}" : "\u{f728}",
        isARepeat: false, keyCode: backward ? 51 : 117)!
      p.input!.keyDown(with: event)
      require(p.shown && p.input != nil, "blank deletion left paragraph mode")
      require(d.editor.string == prefix + "上方🍎" + newline + suffix, "wrong newline removed")
      require(abs(p.visibleRect.minY - before) < 1, "blank deletion moved viewport")
      let caret = (prefix + "上方🍎" + (row == 72 || (row == 71 && !backward) ? newline : "")).utf16
        .count
      require(p.selection == NSMakeRange(caret, 0), "incorrect join position")
      p.finish()
      require(abs(p.visibleRect.minY - before) < 1, "escape after delete moved viewport")
      d.close()
    }
  }
}
checkBlankDeletion()
print("PASS blank line deletion preserves viewport, paragraph editing and LF/CRLF caret")

func checkReadingMenu() {
  let d = MarkDocument()
  d.initial =
    "# 标题\n点击文字\n- [ ] 事项\n\n## 章节\n调用 `MODULE_UTIL` 处理数据\n" + String(repeating: "跨行选择", count: 70)
  d.makeWindowControllers()
  d.editor.leaveMarkup(nil)
  d.showPage()
  let p = d.page
  d.pageScroll.frame = NSMakeRect(0, 31, 460, 620)
  p.rebuild()
  func menu(_ i: Int) -> NSMenu {
    let box = p.rows[i].box
    let event = NSEvent.mouseEvent(
      with: .rightMouseDown, location: p.convert(CGPoint(x: box.minX + 12, y: box.midY), to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: p.window!.windowNumber, context: nil,
      eventNumber: 1, clickCount: 1, pressure: 1)!
    let menu = p.menu(for: event)!
    menu.update()
    return menu
  }
  func run(_ title: String, in menu: NSMenu) {
    menu.update()
    let n = menu.indexOfItem(withTitle: title)
    require(n >= 0 && menu.items[n].isEnabled, title)
    menu.performActionForItem(at: n)
  }
  let symbol = d.editor.content.range(of: "MODULE_UTIL")
  let row = p.rows[5]
  let line = row.lines.first!
  let selection = row.selectionBox(symbol, on: line)!
  let fill = line.backgrounds.first!.offsetBy(dx: row.box.minX, dy: row.box.minY)
  require(selection == fill, "inline selection must align with its pill")
  let wrapped = p.rows[6]
  require(wrapped.lines.count > 1)
  for line in wrapped.lines {
    let selected = wrapped.selectionBox(wrapped.range, on: line)!
    require(
      selected.minY == wrapped.box.minY + line.top
        && selected.maxY == wrapped.box.minY + line.bottom)
  }
  p.readingSelection = p.rows[1].range
  let format = menu(1).item(withTitle: tr("Format", "格式"))!.submenu!
  run(tr("Bold", "粗体"), in: format)
  require(d.editor.string.contains("**点击文字**") && p.input == nil)
  run(tr("Mark Complete", "标为已完成"), in: menu(2))
  require(d.editor.string.contains("- [x] 事项"))
  run(tr("Fold Section", "折叠本节"), in: menu(4))
  require(d.editor.folded.contains(p.rows[4].range.location))
  run(tr("Expand Section", "展开本节"), in: menu(4))
  require(d.editor.folded.isEmpty)
  run(tr("Edit", "编辑"), in: menu(1))
  let field = p.input!
  field.setSelectedRange(NSMakeRange(2, 4))
  let event = NSEvent.mouseEvent(
    with: .rightMouseDown, location: field.convert(NSPoint(x: 18, y: 10), to: nil),
    modifierFlags: [], timestamp: 0, windowNumber: p.window!.windowNumber, context: nil,
    eventNumber: 1, clickCount: 1, pressure: 1)!
  let local = field.menu(for: event)!
  run(tr("Italic", "斜体"), in: local.item(withTitle: tr("Format", "格式"))!.submenu!)
  require(p.input != nil && d.editor.string.contains("***点击文字***"))
  run(tr("Finish Editing", "退出编辑"), in: p.input!.menu(for: event)!)
  require(p.input == nil && !p.window!.isVisible)
  d.close()
}
checkReadingMenu()
print("PASS contextual formatting, tasks, folds, selection geometry and finish editing")

@MainActor func checkReadingActions() throws {
  let document = MarkDocument()
  document.initial = """
    # 标题 A
    [章节](#标题-a) [文档](notes%20one.md#ref)
    | A | B | C | D |
    | --- | --- | --- | --- |
    | **Hi** | 中文 | | long description of this item |
    | word | 文字 | | `Value` |

    ```swift
    let name = "中文"
    ```
    ## 标题 A
    正文
    """
  document.makeWindowControllers()
  document.editor.leaveMarkup(nil)
  document.showPage()
  defer { document.close() }
  let page = document.page
  page.rows = PageRows(page.compose(width: 340))
  let link = page.rows[1]
  require(link.links.map { $0.1 } == ["#标题-a", "notes%20one.md#ref"])
  require(link.link(at: CGPoint(x: link.box.minX + 6, y: link.box.minY + 10)) == "#标题-a")
  let index = document.session.index
  require(index.anchorOffset("标题-a") == 0)
  require(index.anchorOffset("标题-a-1") == index.outline.last!.offset)
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  try Data().write(to: root.appendingPathComponent("notes one.md"))
  require(PageView.markdownURL("notes%20one.md", base: root)?.lastPathComponent == "notes one.md")
  require(PageView.markdownURL("../outside.md", base: root) == nil)
  require(PageView.markdownURL("file:///tmp/test.md", base: root) == nil)
  let header = page.rows[2]
  let first = page.rows[4]
  let second = page.rows[5]
  require(header.table!.widths == first.table!.widths && header.viewport === second.viewport)
  require(page.panTable(at: CGPoint(x: first.box.midX, y: first.box.midY), by: 1000))
  require(first.tableBox.minX < first.box.minX && link.tableBox == link.box)
  let target = CGPoint(x: second.box.maxX - second.table!.widths[3] + 12, y: second.box.minY + 15)
  let hit = second.table!.word(at: target, in: second.tableBox)!
  let source = document.session.content
  require((source.substring(with: second.range) as NSString).substring(with: hit) == "Value")
  let start = source.range(of: "Hi").location
  let end = NSMaxRange(source.range(of: "Value"))
  let text = page.copyText(NSMakeRange(start, end - start))
  require(text == "Hi\t中文\t\tlong description of this item\nword\t文字\t\tValue", "copy table cells")
  let wide = page.compose(width: 900)
  require(wide[4].table!.widths[3] > wide[4].table!.widths[0])
  let block = page.rows.first { $0.language == "swift" }!
  require(page.codeText(at: block.range.location) == "let name = \"中文\"\n")
  require(page.rows.filter { $0.language != nil }.count == 1)
  require(!page.window!.isVisible)
}
try MainActor.assumeIsolated { try checkReadingActions() }
print("PASS table pan, multi-cell copy, code blocks, heading and local document links")
