import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2])
let source = try Data(contentsOf: input)
let d = MarkDocument()
try d.read(from: source, ofType: "Markdown")
d.fileURL = input
d.makeWindowControllers()
let e = d.editor
guard let w = e.window, let lm = e.layoutManager, let tc = e.textContainer else {
  fail("missing editor")
}
func pump(_ seconds: Double = 0.03) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
func render() -> NSBitmapImageRep {
  require(!w.isVisible)
  let area = e.visibleRect
  guard let rep = e.bitmapImageRepForCachingDisplay(in: area) else { fail("no bitmap") }
  e.cacheDisplay(in: area, to: rep)
  return rep
}
func jump(_ n: Int) {
  for _ in 0..<3 {
    let r = NSMakeRange(n, 0)
    e.scrollRangeToVisible(r)
    e.paint()
    let box = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: n), effectiveRange: nil)
    e.scroll(NSPoint(x: 0, y: max(0, box.minY + e.textContainerOrigin.y - 20)))
    e.paint()
  }
}
func snap(_ name: String, _ n: Int) throws {
  jump(n)
  _ = render()
  pump(0.15)
  let rep = render()
  print(name, e.visibleRect, rep.pixelsWide, rep.pixelsHigh)
  try rep.representation(using: .png, properties: [:])?.write(
    to: out.appendingPathComponent(name + ".png"))
}
func bench(_ label: String, _ count: Int, _ action: (Int) -> Void) {
  var samples = [Double]()
  for i in 0..<count {
    autoreleasepool {
      let start = ProcessInfo.processInfo.systemUptime
      action(i)
      samples.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
    }
    pump(0.002)
  }
  let s = samples.sorted()
  print(
    label, "P50", s[count / 2], "P95", s[Int(ceil(Double(count) * 0.95)) - 1], "max", s.last ?? 0,
    "over16", s.filter { $0 > 16 }.count)
  fflush(stdout)
}
pump(0.1)
require(e.previewing && !e.shouldDrawInsertionPoint, "existing file opens in reader")
_ = render()
let initialHits = e.readerStats.hits
_ = render()
require(e.readerStats.hits > initialHits, "second draw reuses reading layout")
func captureWindow(_ name: String) throws {
  guard let view = w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
  else { fail("window") }
  w.layoutIfNeeded()
  view.cacheDisplay(in: view.bounds, to: rep)
  try rep.representation(using: .png, properties: [:])?.write(
    to: out.appendingPathComponent(name + ".png"))
}
let text = e.string as NSString
func positions(_ pattern: String) -> [Int] {
  (try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)).matches(
    in: text as String, range: NSMakeRange(0, text.length)
  ).map { $0.range.location }
}
let images = positions(#"^!\["#)
let tables = positions(#"^\|\s*:?-{3,}"#)
let blocks = positions(#"^```\w+"#)
print("length", text.length, "images", images.count, "tables", tables.count, "code", blocks.count)
let c = positions(#"^```c$"#).first ?? blocks.first ?? 0
if let row = tables.first { try snap("table", max(0, row - 1)) }
func checkImageColumn(_ name: String, _ offset: Int) throws {
  try snap(name, offset)
  var found = false
  e.decorations(e.visibleRect) { kind, range, box in
    guard kind == "image", range.location == offset else { return }
    found = true
    let left = e.textContainerOrigin.x + tc.lineFragmentPadding
    require(
      abs(box.minX - left) < 0.01 && abs(box.maxX - left - e.inkWidth) < 0.01,
      "image outside column")
    print("column", name, box.width, e.inkWidth)
  }
  require(found, "missing image")
}
if let image = images.first {
  e.setSelectedRange(NSMakeRange(image, 0))
  try checkImageColumn("image", image)
  var hit: NSRect?
  e.decorations(e.visibleRect) { kind, r, box in
    if kind == "image" && r.location == image { hit = box.intersection(e.visibleRect) }
  }
  guard let hit else { fail("missing image at caret") }
  let point = e.convert(NSPoint(x: hit.midX, y: hit.midY), to: nil)
  func clickImage(_ count: Int, _ flags: NSEvent.ModifierFlags = []) {
    guard
      let click = NSEvent.mouseEvent(
        with: .leftMouseDown, location: point, modifierFlags: flags, timestamp: 0,
        windowNumber: w.windowNumber, context: nil, eventNumber: count, clickCount: count,
        pressure: 1)
    else { fail("image click") }
    e.mouseDown(with: click)
  }
  let origin = e.visibleRect.origin
  let caret = e.selectedRange()
  clickImage(1)
  require(!(w.contentView?.subviews.last is ImagePreview))
  clickImage(2)
  guard let overlay = w.contentView?.subviews.last as? ImagePreview else { fail("no preview") }
  pump(0.25)
  try captureWindow("preview")
  overlay.larger()
  overlay.larger()
  overlay.smaller()
  overlay.fit()
  require(overlay.zoom == 1)
  overlay.larger()
  overlay.larger()
  require(overlay.zoom > 1.5)
  try captureWindow("zoom")
  guard
    let esc = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: w.windowNumber, context: nil, characters: "\u{1b}",
      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)
  else { fail("esc") }
  require(w.firstResponder === overlay)
  w.sendEvent(esc)
  pump()
  require(
    overlay.superview == nil && e.selectedRange() == caret && e.visibleRect.origin == origin
      && e.string == text as String, "return to reading position")
  clickImage(1, .option)
  require(e.selectedRange().location == image + 2)
  e.keyDown(with: esc)
  try checkImageColumn("after-escape", image)
  e.setSelectedRange(NSMakeRange(0, 0))
}
if !blocks.isEmpty { try snap("code", c) }
jump(0)
bench("scroll+bitmap", 120) { i in
  let dy: CGFloat = i < 100 ? 156 : -156
  e.scroll(NSPoint(x: 0, y: max(0, e.visibleRect.minY + dy)))
  e.paint()
  _ = render()
}
guard let paragraph = positions(#"^[\p{Han}]{4}.{22}"#).first else {
  fail("Chinese benchmark paragraph missing")
}
jump(paragraph)
bench("cursor", 180) { i in
  e.setSelectedRange(NSMakeRange(paragraph + i % 22, 0))
  lm.ensureLayout(forCharacterRange: e.selectedRange())
}
let missing = NSMakeRange(NSNotFound, 0)
bench("composition", 40) { i in
  for s in ["z", "zh", "zhon", "zhong"] {
    e.setMarkedText(s, selectedRange: NSMakeRange(s.utf16.count, 0), replacementRange: missing)
  }
  e.insertText("中", replacementRange: missing)
  require(!e.hasMarkedText())
}
let originalRange = NSMakeRange(paragraph + 179 % 22, 40)
require(e.content.substring(with: originalRange) == String(repeating: "中", count: 40))
e.replace(originalRange, "")
require(Data(e.string.utf8) == source, "source changed")
let starts = positions(#"^."#)
bench("cross-line cursor", min(180, starts.count)) { i in
  let range = NSMakeRange(starts[i], 0)
  e.setSelectedRange(range)
  e.scrollRangeToVisible(range)
  e.paint()
  lm.ensureLayout(forCharacterRange: range)
}
e.setSelectedRange(NSMakeRange(0, 0))
w.setContentSize(NSSize(width: w.contentView!.bounds.width, height: 1000))
pump()
for (i, n) in images.enumerated() {
  try snap("img-\(i)", n)
  let r = text.lineRange(for: NSMakeRange(n, 0))
  guard
    let match = Editor.imageLine.firstMatch(
      in: text as String, options: .withTransparentBounds, range: NSMakeRange(n, r.length - 1)),
    let url = e.images.local(text.substring(with: match.range(at: 2)))
  else { fail("invalid local image") }
  require(e.images.cache.object(forKey: url as NSURL) != nil, "image missing")
}
for (i, n) in tables.enumerated() {
  try snap("tbl-\(i)", text.lineRange(for: NSMakeRange(max(0, n - 1), 0)).location)
}
for n in positions(#"^\|"#) where !tables.contains(n) {
  jump(n)
  require(
    e.textStorage?.attribute(.tableCells, at: n, effectiveRange: nil) is TableCells,
    "row missing at \(n)")
}
var languages = Set<String>()
for n in blocks {
  let line = text.lineRange(for: NSMakeRange(n, 0))
  let body = NSMaxRange(line)
  let lang = text.substring(with: line)
  if languages.insert(lang).inserted {
    try snap("lang-\(languages.count)", body)
  } else {
    jump(body)
    _ = render()
  }
  require(e.index.code(body))
  require(
    (e.textStorage?.attribute(.paragraphStyle, at: body, effectiveRange: nil) as? NSParagraphStyle)?
      .firstLineHeadIndent == 11, "code layout at \(body)")
}
require(Data(e.string.utf8) == source)
e.setSelectedRange(NSMakeRange(paragraph, 0))
jump(0)
pump()
try captureWindow("workspace")
if d.rows.count > 2 {
  let h = d.rows[1].heading
  e.toggleHeading(h)
  pump()
  jump(0)
  try captureWindow("folded")
  var hit: NSRect?
  e.foldControls(e.visibleRect) { heading, frame in if heading.offset == h.offset { hit = frame } }
  guard let hit else { fail("missing fold control") }
  require(e.hiddenSections.count == 1 && Data(e.string.utf8) == source)
  let point = e.convert(NSPoint(x: hit.midX, y: hit.midY), to: nil)
  guard
    let click = NSEvent.mouseEvent(
      with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
      windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
  else { fail("mouse") }
  e.mouseDown(with: click)
  require(e.folded.isEmpty && Data(e.string.utf8) == source, "expand by click")
  pump()
  jump(0)
}
d.tabs.selectedSegment = 0
d.changeTab()
pump()
require(d.tree.numberOfRows > 0)
try captureWindow("files")
d.tabs.selectedSegment = 1
d.changeTab()
if d.rows.count > 2 {
  let parent = d.rows[0].heading
  if NSLocationInRange(d.rows[2].heading.offset, e.section(parent)) {
    e.toggleHeading(parent)
    require(e.folded.contains(parent.offset))
  }
  d.tree.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
  d.jump()
  require(e.selectedRange().location == d.rows[2].heading.offset && e.hiddenSections.isEmpty)
  pump(0.08)
  let last = d.rows.count - 1
  d.tree.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
  d.jump()
  pump(0.09)
  print("mid-scroll", e.visibleRect.minY)
  d.tree.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
  d.jump()
  pump(0.45)
  let offset = d.rows[2].heading.offset
  let line = lm.lineFragmentRect(
    forGlyphAt: lm.glyphIndexForCharacter(at: offset), effectiveRange: nil)
  let y = line.minY + e.textContainerOrigin.y - e.visibleRect.minY
  print("outline", y, e.previewing, w.firstResponder === d.tree)
  require(
    e.outlineTimer == nil && abs(y - 24) < 3 && e.previewing && w.firstResponder !== e,
    "reading mode")
  require(
    e.textStorage?.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? NSColor
      == .clear, "heading markers")
  try captureWindow("outline")
  d.tree.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
  d.jump()
  pump(0.07)
  NotificationCenter.default.post(
    name: NSScrollView.willStartLiveScrollNotification, object: d.scroll)
  require(e.outlineTimer == nil, "manual scroll must interrupt navigation")
  let stopped = e.visibleRect.origin
  pump(0.35)
  require(e.outlineTimer == nil && e.visibleRect.origin == stopped, "interrupted animation")
  if let image = images.first {
    let caret = e.selectedRange()
    jump(image)
    pump(0.15)
    let start = e.visibleRect.minY
    for delta: CGFloat in [160, 320, 0] {
      e.scroll(NSPoint(x: 0, y: start + delta))
      pump(0.08)
      require(abs(e.visibleRect.minY - start - delta) < 1, "unexpected jump near image")
      require(e.selectedRange() == caret && e.previewing, "scroll changed reading state")
    }
    let expected = d.rows.lastIndex { $0.heading.offset <= image } ?? -1
    require(
      d.tree.selectedRow == expected,
      "image outline expected \(expected), got \(d.tree.selectedRow)")
    // Cross each diagram in both directions without moving the text selection.
    for offset in images {
      jump(offset)
      pump(0.05)
      let origin = e.visibleRect.minY
      for delta: CGFloat in [210, 420, 210, 0, -210, 0] {
        e.scroll(NSPoint(x: 0, y: max(0, origin + delta)))
        let requested = e.visibleRect.minY
        pump(1.0 / 120)
        require(abs(e.visibleRect.minY - requested) < 1, "drift crossing image at \(offset)")
        require(e.selectedRange() == caret && e.previewing && e.outlineTimer == nil)
      }
      pump(0.06)
      let section = d.rows.lastIndex { $0.heading.offset <= offset } ?? -1
      if e.visibleRect.maxY < e.bounds.maxY - 1 {
        require(d.tree.selectedRow == section, "outline after reversing at \(offset)")
      }
    }
  }
}
d.switchMode()
require(e.source)
d.switchMode()
require(!e.source && Data(e.string.utf8) == source)
e.setSelectedRange(NSMakeRange(NSMaxRange(text.lineRange(for: NSMakeRange(c, 0))), 0))
require(
  d.tree.selectedRow == d.rows.lastIndex(where: { $0.heading.offset <= e.selectedRange().location })
    ?? -1)
w.setContentSize(NSSize(width: 1920, height: 1080))
pump()
print("wide", d.side.frame.width, d.split.bounds.width)
require(!d.side.isHidden && abs(d.side.frame.width - 302.5) < 1)
if let first = images.first { try checkImageColumn("wide-image", first) }
w.appearance = NSAppearance(named: .darkAqua)
w.setContentSize(NSSize(width: 880, height: 700))
pump()
if let first = images.first { try checkImageColumn("narrow-image", first) }
jump(c)
pump()
try captureWindow("night")
d.close()
print("PASS invisible window and source fidelity")
