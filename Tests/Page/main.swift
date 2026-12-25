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
guard let w = e.window else {
  fail("missing editor")
}
func pump(_ seconds: Double = 0.03) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
pump(0.2)
w.setContentSize(
  NSSize(width: CGFloat(Int(ProcessInfo.processInfo.environment["WIDTH"] ?? "1600")!), height: 960))
w.setFrameOrigin(NSPoint(x: 0, y: 0))
w.layoutIfNeeded()
d.scroll.frame = NSMakeRect(0, 31, d.scroll.frame.width, 929)
pump(0.3)
e.leaveMarkup(nil)
pump()
let page = d.page
d.showPage()
pump(0.4)
require(page.shown && !w.isVisible)
let initial = page.layouts
page.scroll(NSPoint(x: 0, y: page.bounds.height * 0.82))
pump(0.6)
print("start", page.visibleRect, page.bounds, page.rows.count)
let rep = page.bitmapImageRepForCachingDisplay(in: d.pageScroll.contentView.bounds)!
print(page.visibleRect, d.scroll.bounds, w.frame, rep.pixelsWide, rep.pixelsHigh, e.inkWidth)
func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
let caret = e.selectedRange()
var tick = 0
var prev = now()
var frames = [Double]()
var draws = [Double]()
var pos: CGFloat = 0
var jumps = 0
var wrong = 0
var imageFrames = 0
var imageLate = 0
@MainActor func measure() -> (Int, Bool) {
  let r = page.visibleRect
  let n =
    r.minY <= 1
    ? 0
    : r.maxY >= page.bounds.maxY - 1
      ? e.content.length : page.rows[page.index(at: r.minY + 32)].range.location
  let row = d.rows.lastIndex { $0.heading.offset <= n } ?? -1
  let img = page.rows[page.index(at: r.minY)...page.index(at: r.maxY)].contains { $0.image != nil }
  return (row, img)
}
let images = page.rows.filter { $0.image != nil }
let target = images.count > 3 ? images[3].box.midY : page.bounds.midY
let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { timer in
  MainActor.assumeIsolated {
    require(!w.isVisible)
    let a = now()
    let pass = tick / 260
    if tick > 0 {
      let (row, img) = measure()
      if d.tree.selectedRow != row {
        wrong += 1
        if wrong < 5 { print("wrong", tick, Int(page.visibleRect.minY), row, d.tree.selectedRow) }
      }
      let drift = page.visibleRect.minY - pos
      if abs(drift) > 1 {
        jumps += 1
        if jumps < 5 { print("drift", tick, Int(pos), drift) }
      }
      if img {
        imageFrames += 1
        if a - prev > 16.67 { imageLate += 1 }
      }
    }
    let dy: CGFloat =
      pass < 4 ? (pass % 2 == 0 ? -209.5 : 209.5) : (tick % 40 < 20 ? 185.5 : -185.5)
    let y = page.visibleRect.minY
    if pass == 4 {
      page.scroll(
        NSPoint(
          x: 0,
          y: max(0, target - page.visibleRect.height / 2 + CGFloat(abs(tick % 40 - 20) - 10) * 44)))
    } else {
      page.scroll(NSPoint(x: 0, y: max(0, y + dy)))
    }
    pos = page.visibleRect.minY
    let b = now()
    autoreleasepool { page.cacheDisplay(in: d.pageScroll.contentView.bounds, to: rep) }
    let c = now()
    if a - prev > 16.67 { print("slow", tick, Int(y), Int(a - prev), Int(c - b)) }
    frames.append(a - prev)
    draws.append(c - b)
    prev = a
    tick += 1
    if tick % 260 == 0 {
      print(
        "pass", pass, "y", Int(pos), "miss16", frames.filter { $0 > 16.67 }.count, "max",
        Int(frames.max()!), "draw95", draws.sorted()[247], "wrong", wrong, "jump", jumps, "image",
        imageFrames, imageLate)
      require(wrong == 0 && jumps == 0, "scroll drift or incorrect outline")
      frames = []
      draws = []
      wrong = 0
      jumps = 0
      imageFrames = 0
      imageLate = 0
      fflush(stdout)
    }
    if tick == 1300 { timer.invalidate() }
  }
}
while timer.isValid { pump(0.05) }
pump(0.4)
print(
  "settled", page.visibleRect.minY - pos, MainActor.assumeIsolated { measure().0 },
  d.tree.selectedRow, caret == e.selectedRange(), e.previewing)
require(initial == page.layouts, "scroll triggered full layout")
require(e.selectedRange() == caret && e.previewing)
require(images.allSatisfy { $0.box.width == page.rows[0].box.width })
for row in images {
  page.restore((row.range.location, 20))
  pump(0.08)
  guard let url = row.image else { fail("missing image") }
  require(e.images.cachedPreview(url, width: row.box.width) != nil, "missing thumbnail")
}
// Simulate several late size corrections above an already settled viewport.
let above = images.filter { $0.box.maxY < page.bounds.height * 0.60 }.prefix(3)
if !above.isEmpty {
  for row in above {
    page.adjust(page.index(offset: row.range.location), row.box.height + 88)
  }
  page.resize()
  page.scroll(CGPoint(x: 0, y: page.bounds.height * 0.65))
  let pinned = page.anchor()
  for row in above { page.imageChanged(row.image!) }
  pump(0.1)
  let landed = page.anchor()
  require(pinned.0 == landed.0 && abs(pinned.1 - landed.1) < 1, "image anchor shifted")
  for row in above {
    require(page.rows[page.index(offset: row.range.location)].box.height == row.box.height)
  }
  print("PASS late image sizes preserve reading anchor")
}
// Exercise a rendered paragraph without depending on a specific document.
guard
  let sample = page.rows.first(where: {
    $0.range.length > 24 && $0.kind.isEmpty && !$0.code && $0.heading == nil
      && $0.lines.contains { !$0.backgrounds.isEmpty }
  }) ?? page.rows.first(where: { $0.range.length > 24 && !$0.lines.isEmpty })
else {
  fail("expected a paragraph for editing")
}
let offset = sample.range.location
page.restore((offset, 20))
pump(0.2)
page.cacheDisplay(in: d.pageScroll.contentView.bounds, to: rep)
try rep.representation(using: .png, properties: [:])!.write(
  to: out.appendingPathComponent("page.png"))
func click(_ p: NSPoint, _ count: Int, _ flags: NSEvent.ModifierFlags = []) {
  let event = NSEvent.mouseEvent(
    with: .leftMouseDown, location: page.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
    windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: count, pressure: 1)!
  page.mouseDown(with: event)
}
if let row = page.rows.first(where: { $0.kind == "row" }), let table = row.table {
  page.restore((row.range.location, 20))
  let point = CGPoint(x: row.box.minX + 13, y: row.box.minY + 17)
  click(point, 2)
  require(page.selection.length > 0 && page.selection.length < row.range.length, "guide table word")
  click(point, 3)
  require(page.selection == row.range, "guide table row")
  require(table.widths.count >= 2)
  print("PASS guide table word and row", page.rows.filter { $0.table != nil }.count)
}
let clipboard = NSPasteboard.withUniqueName()
for row in page.rows where row.language != nil {
  guard let text = page.codeText(at: row.range.location), !text.isEmpty else { continue }
  page.copyCode(at: row.range.location, to: clipboard)
  require(clipboard.string(forType: .string) == text)
}
clipboard.releaseGlobally()
print("PASS private code copy", page.rows.filter { $0.language != nil }.count)
page.restore((offset, 20))
let targetRow = page.rows[page.index(offset: offset)]
let pt = CGPoint(x: targetRow.box.minX + 44, y: targetRow.box.minY + 10)
click(pt, 1)
require(page.input == nil && page.shown && e.previewing, "single click must remain in reading mode")
click(pt, 2)
require(
  page.input == nil && page.selection.length > 0 && page.selection.length < targetRow.range.length,
  "word")
click(pt, 3)
require(page.input == nil && page.selection == targetRow.range, "paragraph")
click(pt, 1, .command)
require(page.input != nil && page.selection.location == targetRow.offset(pt), "command click")
func key(_ code: UInt16) -> NSEvent {
  NSEvent.keyEvent(
    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
    context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
}
page.input!.keyDown(with: key(53))
require(page.input == nil && e.previewing, "escape")
for code: UInt16 in [36, 76] {
  click(pt, 1)
  page.keyDown(with: key(code))
  require(page.input != nil && page.selection.location == targetRow.offset(pt), "return")
  page.finish()
}
let right = NSEvent.mouseEvent(
  with: .rightMouseDown, location: page.convert(pt, to: nil), modifierFlags: [], timestamp: 0,
  windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
let menu = page.menu(for: right)!
menu.performActionForItem(at: 0)
require(page.input != nil && page.selection.location == targetRow.offset(pt), "context edit")
page.finish()
print("PASS word, paragraph, command click, return, keypad enter, escape and context menu")
if let image = images.first {
  page.restore((image.range.location, 20))
  let center = CGPoint(x: image.box.midX, y: image.box.midY)
  click(center, 1)
  click(center, 2)
  guard let preview = w.contentView?.subviews.compactMap({ $0 as? ImagePreview }).first else {
    fail("double click preview")
  }
  require(page.input == nil)
  preview.closePreview()
  let context = NSEvent.mouseEvent(
    with: .rightMouseDown, location: page.convert(center, to: nil), modifierFlags: [], timestamp: 0,
    windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
  let options = page.menu(for: context)!
  let action = options.indexOfItem(withTitle: tr("Preview Image", "预览图片"))
  require(action >= 0)
  for title in [
    tr("Copy Image", "复制图片"), tr("Show in Finder", "在 Finder 中显示"),
    tr("Open in Preview", "用预览打开"),
  ] { require(options.indexOfItem(withTitle: title) >= 0) }
  let privateBoard = NSPasteboard.withUniqueName()
  page.copyImage(image.image!, to: privateBoard)
  let timeout = Date(timeIntervalSinceNow: 5)
  while privateBoard.types?.isEmpty != false && Date() < timeout { pump() }
  require(NSImage(pasteboard: privateBoard) != nil, "private image copy")
  privateBoard.releaseGlobally()
  let top = page.visibleRect.minY
  options.performActionForItem(at: action)
  guard let overlay = w.contentView?.subviews.compactMap({ $0 as? ImagePreview }).first else {
    fail("context image preview")
  }
  overlay.closePreview()
  require(page.input == nil && page.visibleRect.minY == top)
  print("PASS context image preview preserves viewport")
}
page.restore((offset, 20))
page.edit(at: offset)
guard let field = page.input else { fail("paragraph editor") }
require(field.string.utf16.count < e.content.length)
let missing = NSMakeRange(NSNotFound, 0)
field.setMarkedText("zhong", selectedRange: NSMakeRange(5, 0), replacementRange: missing)
require(e.composing && Data(e.string.utf8) == source, "composition leaked")
field.insertText("中", replacementRange: missing)
require(!e.composing && e.content.substring(with: NSMakeRange(offset, 1)) == "中", "commit")
field.setSelectedRange(NSMakeRange(offset - page.rows[page.active!].range.location, 1))
field.insertText("", replacementRange: missing)
page.finish()
require(Data(e.string.utf8) == source && page.input == nil && e.previewing, "roundtrip")
require(!w.isVisible)
if let h = e.index.outline.first(where: { e.section($0).length > 0 }) {
  e.toggleHeading(h)
  page.rebuild()
  let body = e.section(h)
  require(!page.rows.contains { NSLocationInRange($0.range.location, body) }, "fold")
  e.expandSections(nil)
  page.rebuild()
}
page.edit(at: offset)
page.input!.insertText("🍎", replacementRange: missing)
page.finish()
e.breakUndoCoalescing()
require(d.undoManager?.canUndo == true && e.string.contains("🍎"), "undo registration")
d.undoManager?.undo()
pump(0.15)
require(Data(e.string.utf8) == source, "native undo restores document")
if let first = images.first, let url = first.image, let host = w.contentView {
  page.restore((first.range.location, 30))
  let before = page.visibleRect.origin
  let overlay = ImagePreview(editor: e, url: url, host: host)
  overlay.larger()
  overlay.closePreview()
  require(page.visibleRect.origin == before, "image preview return")
}
if let svg = images.compactMap({ $0.image }).first(where: { $0.pathExtension.lowercased() == "svg" }
), let host = w.contentView {
  let preview = ImagePreview(editor: e, url: svg, host: host)
  let deadline = Date(timeIntervalSinceNow: 3)
  while preview.vector == nil && Date() < deadline { pump() }
  require(preview.vector != nil, "keep SVG vectors for zoom")
  for _ in 0..<12 { preview.larger() }
  let area = NSMakeRect(preview.bounds.midX - 160, preview.bounds.midY - 80, 320, 160)
  let bitmap = preview.bitmapImageRepForCachingDisplay(in: area)!
  preview.cacheDisplay(in: area, to: bitmap)
  require(preview.zoom == 12 && !w.isVisible)
  preview.closePreview()
  print("PASS SVG vector preview at 12x")
}
if d.rows.count >= 4 {
  // Mirror the outline's selection-before-action sequence. Record intermediate
  // selections as well as the final position, including rapid retargeting.
  func choose(_ row: Int, duration: Double) {
    d.tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    let offset = e.index.outline[row].offset
    d.jump()
    let end = Date(timeIntervalSinceNow: duration)
    var seen = Set<Int>()
    while Date() < end {
      pump(0.006)
      seen.insert(d.tree.selectedRow)
    }
    if duration >= 0.35 {
      let y = page.rows[page.index(offset: offset)].box.minY - 24
      let expected = max(0, min(y, page.bounds.height - page.visibleRect.height))
      require(abs(page.visibleRect.minY - expected) < 1, "outline missed target")
    }
    require(seen == [row], "outline jumped away from \(row) to \(seen.sorted())")
  }
  choose(1, duration: 0.35)
  choose(2, duration: 0.35)
  choose(d.rows.count - 1, duration: 0.08)
  choose(d.rows.count / 2, duration: 0.35)
  choose(d.rows.count - 2, duration: 0.35)
  choose(d.rows.count - 1, duration: 0.35)
  require(page.input == nil && e.previewing, "outline jump left reading mode")
  choose(1, duration: 0.07)
  page.scroll(CGPoint(x: 0, y: 0))
  pump(0.32)
  require(page.visibleRect.minY == 0 && d.tree.selectedRow == 0, "interrupted outline jump")
  print("PASS outline selection stays fixed through animation and resumes following on scroll")
}
page.restore((offset, 32))
let prior = page.anchor()
page.edit(at: prior.0)
page.finish()
require(abs(prior.1 - page.anchor().1) < 1, "anchor after escape")
// Exit after scrolling away from the insertion point, then allow queued
// layout, focus and bounds notifications to finish.
func checkPosition(_ position: (Int, CGFloat), _ label: String) {
  pump(0.18)
  let actual = page.rows[page.index(offset: position.0)].box.minY - page.visibleRect.minY
  require(abs(actual - position.1) < 1, "\(label): expected \(position.1), got \(actual)")
}
page.edit(at: offset)
page.input!.insertText("临时编辑", replacementRange: missing)
page.scroll(CGPoint(x: 0, y: page.bounds.height * 0.36))
pump(0.1)
let afterScroll = page.anchor()
page.input!.keyDown(with: key(53))
checkPosition(afterScroll, "paragraph escape after scrolling")
e.breakUndoCoalescing()
d.undoManager?.undo()
pump(0.15)
require(Data(e.string.utf8) == source)
page.fullEditor(NSMakeRange(offset, 0))
pump(0.1)
e.scroll(CGPoint(x: 0, y: e.bounds.height * 0.4))
pump(0.15)
guard let beforeEscape = e.readingAnchor() else { fail("missing editor position") }
require(beforeEscape.0 != offset)
e.keyDown(with: key(53))
require(page.shown)
checkPosition(beforeEscape, "full editor escape")
print("PASS Esc preserves viewport across paragraph and full editing")
page.restore((offset, 32))
let line = e.content.substring(with: page.rows[page.index(at: page.visibleRect.minY + 34)].range)
let updated = "新增段落\n" + e.string
e.reloadPreservingPosition(updated)
pump(0.1)
require(
  page.rows.contains {
    e.content.substring(with: $0.range) == line && $0.box.intersects(page.visibleRect)
  }, "external reload anchor")
e.reloadPreservingPosition(String(decoding: source, as: UTF8.self))
require(Data(e.string.utf8) == source)
if let h = e.index.outline.last(where: { e.section($0).length > 0 }) {
  e.toggleHeading(h)
  page.rebuild()
  page.scroll(CGPoint(x: 0, y: page.bounds.height * 0.4))
  let saved = page.anchor()
  d.rememberReading()
  let reopened = MarkDocument()
  try reopened.read(from: source, ofType: "Markdown")
  reopened.fileURL = input
  reopened.makeWindowControllers()
  reopened.editor.window?.setContentSize(w.contentLayoutRect.size)
  reopened.editor.window?.layoutIfNeeded()
  pump(0.2)
  reopened.showPage(position: reopened.rememberedPosition())
  pump(0.2)
  let restored = reopened.page.anchor()
  require(!reopened.editor.window!.isVisible && reopened.editor.folded.contains(h.offset))
  require(restored.0 == saved.0 && abs(restored.1 - saved.1) <= 1, "reopen anchor")
  reopened.close()
  print("PASS reopened guide reading position and folds")
}
d.close()
print("PASS independent reading and native composition")
let big = MarkDocument()
big.initial =
  "# 性能测试\n" + String(repeating: "普通段落 **中文** 和 `code` 文本\n", count: 10000) + "## 末尾\n正文"
big.makeWindowControllers()
big.editor.leaveMarkup(nil)
big.showPage()
big.pageScroll.frame = NSMakeRect(0, 31, 1330, 929)
big.page.rebuild()
let p = big.page
require(!p.window!.isVisible)
var costs = [Double]()
let fullLayouts = p.layouts
for _ in 0..<10 {
  p.edit(at: p.rows[22].range.location)
  p.input!.insertText("新", replacementRange: NSMakeRange(NSNotFound, 0))
  let t = now()
  p.finish()
  costs.append(now() - t)
}
require(p.layouts == fullLayouts, "ordinary edits rebuilt document")
print("10k finish ms", costs.sorted())
for i in [8, 9500, 400, 2, 9999] {
  p.edit(at: p.rows[i].range.location)
  p.input!.insertText(String(repeating: "中文🍎", count: 60), replacementRange: missing)
  p.finish()
}
require(p.layouts == fullLayouts)
let fresh = p.compose(width: big.pageScroll.contentSize.width)
require(fresh.count == p.rows.count)
for i in fresh.indices {
  let actual = p.rows[i]
  require(
    actual.box == fresh[i].box && actual.range == fresh[i].range
      && actual.heading == fresh[i].heading && actual.lines.count == fresh[i].lines.count,
    "incremental layout diverged at \(i)")
}
p.edit(at: p.rows[15].range.location)
p.input!.insertText("## 新标题\n", replacementRange: missing)
p.finish()
require(p.layouts > fullLayouts && p.rows[15].heading?.title == "新标题")
require(!p.window!.isVisible)
print("PASS 10k local edits match complete composition and structural fallback")
big.close()
