import AppKit

final class PageScroll: NSScrollView {
  override func reflectScrolledClipView(_ clip: NSClipView) {
    super.reflectScrolledClipView(clip)
    (documentView as? PageView)?.moved()
  }
  override func scrollWheel(with event: NSEvent) {
    (documentView as? PageView)?.cancelMotion()
    super.scrollWheel(with: event)
  }
}

// An independent document view. Only a paragraph being edited has a
// text container. The backing document continues to own undo and saving.
final class PageView: NSView {
  weak var owner: MarkDocument?
  var editor: Editor { owner!.editor }
  var rows = [PageRow]()
  var cache = [RowKey: PageRow]()
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    cache.removeAll()
    schedule()
  }
  var input: ParagraphInput?
  var active: Int?
  var syncing = false
  private var changing = false
  private var pending = false
  private var motion: Timer?
  private var loadedWidth: CGFloat = 0
  var originalHeight: CGFloat = 0
  var revision: UInt = 0
  var dragStart: Int?
  var readingSelection: NSRange? {
    didSet { if oldValue != readingSelection { needsDisplay = true } }
  }
  private var selectionStart: Int?
  private var imageRows = [Int]()
  private var waiting = Set<URL>()
  private(set) var layouts = 0
  override var isFlipped: Bool { true }
  override var isOpaque: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  var shown: Bool { enclosingScrollView?.isHidden == false }
  func index(at y: CGFloat) -> Int {
    var l = 0
    var h = rows.count
    while l < h {
      let m = (l + h) / 2
      if rows[m].box.maxY <= y { l = m + 1 } else { h = m }
    }
    return min(l, max(0, rows.count - 1))
  }
  func index(offset: Int) -> Int {
    var l = 0
    var h = rows.count
    while l < h {
      let m = (l + h) / 2
      if rows[m].range.location <= offset { l = m + 1 } else { h = m }
    }
    return max(0, l - 1)
  }
  func anchor() -> (Int, CGFloat) {
    guard !rows.isEmpty else { return (0, 42) }
    let row = rows[index(at: visibleRect.minY)]
    return (row.range.location, row.box.minY - visibleRect.minY)
  }
  func restore(_ point: (Int, CGFloat)) {
    guard !rows.isEmpty else { return }
    scroll(CGPoint(x: 0, y: max(0, rows[index(offset: point.0)].box.minY - point.1)))
  }
  func schedule() {
    guard shown, !pending, !changing else { return }
    pending = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pending = false
      if self.shown, self.owner != nil, !self.editor.composing { self.rebuild() }
    }
  }
  func rebuild(at point: (Int, CGFloat)? = nil) {
    guard !changing, owner != nil, let scroll = enclosingScrollView, shown else { return }
    if let input, input.string.contains(where: { $0.isNewline }) {
      guard !input.marked else { return }
      finish()
      return
    }
    changing = true
    let old = point ?? anchor()
    let width = max(100, scroll.contentSize.width)
    loadedWidth = width
    let offset = active.map { rows[$0].range.location }
    if revision != editor.revision {
      readingSelection = nil
      selectionStart = nil
      dragStart = nil
    }
    rows = compose(width: width)
    layouts += 1
    revision = editor.revision
    imageRows = rows.indices.filter { rows[$0].image != nil }
    if let offset, let input {
      active = index(offset: offset)
      originalHeight = rows[active!].box.height
      input.frame.size.width = rows[active!].box.width
      input.frame.origin = rows[active!].box.origin
      resizeInput()
    }
    resize()
    restore(old)
    changing = false
    needsDisplay = true
    moved()
  }
  func resize() {
    setFrameSize(
      NSSize(
        width: loadedWidth,
        height: max(enclosingScrollView?.contentSize.height ?? 0, (rows.last?.box.maxY ?? 0) + 42)))
  }
  func moved() {
    guard !changing, shown, owner != nil, !rows.isEmpty else { return }
    if let scroll = enclosingScrollView, abs(scroll.contentSize.width - loadedWidth) > 0.5 {
      schedule()
      return
    }
    let rect = visibleRect
    guard !rect.isEmpty else { return }
    let n =
      rect.minY <= 1
      ? 0
      : rect.maxY >= bounds.maxY - 1
        ? editor.content.length : rows[index(at: rect.minY + 32)].range.location
    owner?.markPageSection(n)
    let margin = rect.insetBy(dx: 0, dy: -rect.height * 1.5)
    for i in imageRows where rows[i].box.intersects(margin) { request(rows[i]) }
  }
  func request(_ row: PageRow) {
    guard let url = row.image, !waiting.contains(url), !editor.images.hasFailed(url),
      editor.images.cachedPreview(url, width: row.box.width) == nil
    else { return }
    waiting.insert(url)
    _ = editor.images.preview(url, width: row.box.width) { [weak self] in
      self?.imageChanged(url)
    }
  }
  func imageChanged(_ url: URL) {
    waiting.remove(url)
    guard owner != nil, shown, !changing else { return }
    changing = true
    let old = anchor()
    var changed = false
    for i in imageRows where rows[i].image == url && i != active {
      let box = rows[i].box
      let height = editor.images.height(for: url, width: box.width)
      if abs(height - box.height) > 1 {
        adjust(i, height)
        changed = true
      }
      setNeedsDisplay(rows[i].box)
    }
    if changed {
      resize()
      restore(old)
      needsDisplay = true
    }
    changing = false
    if changed { moved() }
  }
  func resetImages() {
    waiting.removeAll()
    needsDisplay = true
    moved()
  }
  func adjust(_ i: Int, _ height: CGFloat) {
    let delta = height - rows[i].box.height
    guard delta != 0 else { return }
    rows[i].box.size.height = height
    for j in (i + 1)..<rows.count { rows[j].box.origin.y += delta }
    if let active { input?.frame.origin = rows[active].box.origin }
  }
  override func draw(_ dirtyRect: NSRect) {
    Reading.paper.setFill()
    dirtyRect.fill()
    guard owner != nil, !rows.isEmpty, let context = NSGraphicsContext.current?.cgContext else {
      return
    }
    for i in index(at: dirtyRect.minY)...index(at: dirtyRect.maxY) where i != active {
      let row = rows[i]
      if row.kind == "image" {
        if let url = row.image, let image = editor.images.cachedPreview(url, width: row.box.width) {
          editor.drawPreview(image, in: row.box)
        } else {
          request(row)
          let error = row.image.map { editor.images.hasFailed($0) } ?? true
          ((error ? tr("Click to retry", "图片无法读取，点击重试") : tr("Loading…", "正在加载…")) as NSString)
            .draw(
              at: row.box.origin, withAttributes: [.foregroundColor: NSColor.secondaryLabelColor])
        }
      } else {
        row.draw(context, editor, clip: dirtyRect)
      }
      if let readingSelection { row.drawSelection(readingSelection) }
    }
  }
  func cancelMotion() {
    motion?.invalidate()
    motion = nil
  }
  func jump(to offset: Int) {
    guard !editor.composing else { return }
    finish()
    cancelMotion()
    editor.setSelectedRange(NSMakeRange(min(offset, editor.content.length), 0))
    editor.revealSelection()
    editor.leaveMarkup(nil)
    if !rows.contains(where: { $0.range.location == offset }) { rebuild() }
    let from = visibleRect.minY
    let start = ProcessInfo.processInfo.systemUptime
    let to = max(0, rows[index(offset: offset)].box.minY - 24)
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      scroll(CGPoint(x: 0, y: to))
      return
    }
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
      guard let self, self.shown else {
        timer.invalidate()
        return
      }
      let t = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.26)
      self.scroll(CGPoint(x: 0, y: from + (to - from) * t * t * (3 - 2 * t)))
      if t >= 1 { self.cancelMotion() }
    }
    motion = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private func beginEditing(at offset: Int) {
    guard !editor.composing, offset >= 0, offset <= editor.content.length else { return }
    cancelMotion()
    readingSelection = nil
    selectionStart = nil
    dragStart = nil
    edit(at: offset)
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    guard !rows.isEmpty, !editor.composing else { return nil }
    let point = convert(event.locationInWindow, from: nil)
    let menu = NSMenu()
    let item = menu.addItem(
      withTitle: tr("Edit", "编辑"), action: #selector(editHere(_:)), keyEquivalent: "")
    item.tag = rows[index(at: point.y)].offset(point)
    item.representedObject = NSNumber(value: editor.revision)
    item.target = self
    if let selection = readingSelection, selection.length > 0 {
      menu.addItem(withTitle: tr("Copy", "复制"), action: #selector(copy(_:)), keyEquivalent: "")
        .target = self
    }
    return menu
  }
  @objc func editHere(_ item: NSMenuItem) {
    guard (item.representedObject as? NSNumber)?.uintValue == editor.revision else { return }
    beginEditing(at: item.tag)
  }
  override func mouseDown(with event: NSEvent) {
    cancelMotion()
    guard !rows.isEmpty, !editor.composing else { return }
    let p = convert(event.locationInWindow, from: nil)
    let row = rows[index(at: p.y)]
    let offset = row.offset(p)
    dragStart = nil
    finish()
    readingSelection = nil
    window?.makeFirstResponder(self)
    if let heading = rows[index(offset: row.range.location)].heading, row.control.contains(p) {
      guard event.clickCount == 1 else { return }
      editor.toggleHeading(heading)
      rebuild()
      return
    }
    if event.modifierFlags.contains(.command) {
      beginEditing(at: offset)
      return
    }
    if row.kind == "image", let url = row.image {
      if editor.images.hasFailed(url) {
        editor.images.retry(url)
        request(row)
      }
      if event.clickCount == 2, let host = window?.contentView {
        _ = ImagePreview(editor: editor, url: url, host: host)
      }
      return
    }
    if ["todo", "done"].contains(row.kind), p.x < row.box.minX + row.indent {
      guard event.clickCount == 1 else { return }
      editor.toggleTask(at: row.range.location)
      editor.leaveMarkup(nil)
      rebuild()
      return
    }
    if event.clickCount >= 2 {
      let range = rows[index(offset: offset)].range
      guard range.length > 0, NSMaxRange(range) <= editor.content.length else { return }
      if event.clickCount >= 3 {
        readingSelection = range
      } else if !row.lines.isEmpty {
        let text = editor.content.substring(with: range)
        let index = min(range.length - 1, max(0, row.offset(p, character: true) - range.location))
        let start = (text as NSString).rangeOfComposedCharacterSequence(at: index).location
        let word = NSAttributedString(string: text).doubleClick(at: start)
        readingSelection = NSMakeRange(range.location + word.location, word.length)
      }
      selectionStart = readingSelection?.location ?? offset
      return
    }
    let start = event.modifierFlags.contains(.shift) ? selectionStart ?? offset : offset
    selectionStart = start
    dragStart = start
    if start != offset { readingSelection = NSMakeRange(min(start, offset), abs(start - offset)) }
  }
  override func mouseDragged(with event: NSEvent) {
    guard let start = dragStart, !rows.isEmpty, input == nil else { return }
    let point = convert(event.locationInWindow, from: nil)
    let end = rows[index(at: point.y)].offset(point)
    readingSelection = NSMakeRange(min(start, end), abs(start - end))
  }
  @objc func copy(_ sender: Any?) {
    guard let r = readingSelection, r.length > 0, NSMaxRange(r) <= editor.content.length else {
      return
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(editor.content.substring(with: r), forType: .string)
  }
  override func mouseUp(with event: NSEvent) { dragStart = nil }
  @objc func paste(_ sender: Any?) {
    fullEditor(selection)
    editor.paste(sender)
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      readingSelection = nil
      finish()
      return
    }
    if [36, 76].contains(event.keyCode), !rows.isEmpty,
      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    {
      let n = readingSelection?.location ?? selectionStart ?? editor.selectedRange().location
      let target =
        rows[index(offset: n)].box.intersects(visibleRect)
        ? n : rows[index(at: visibleRect.minY + 32)].range.location
      beginEditing(at: target)
      return
    }
    if [116, 121, 115, 119, 125, 126].contains(event.keyCode) {
      let dy: CGFloat =
        event.keyCode == 115
        ? -bounds.height
        : event.keyCode == 119
          ? bounds.height
          : (event.keyCode == 116 || event.keyCode == 126 ? -1 : 1)
            * (event.keyCode >= 125 ? 36 : visibleRect.height * 0.9)
      scroll(CGPoint(x: 0, y: max(0, visibleRect.minY + dy)))
      return
    }
    // Typing in the reading view must not insert at an old caret.
    if event.modifierFlags.contains(.command) { super.keyDown(with: event) }
  }
}

extension MarkDocument {
  override func showWindows() {
    page.owner = self
    super.showWindows()
    if editor.previewing && !page.shown { showPage() }
  }
  func showPage(position: (Int, CGFloat)? = nil) {
    guard !editor.source, !editor.composing, let body = scroll.superview else { return }
    if pageScroll.superview == nil {
      page.owner = self
      pageScroll.frame = scroll.frame
      pageScroll.autoresizingMask = [.width, .height]
      pageScroll.hasVerticalScroller = true
      pageScroll.backgroundColor = Reading.paper
      pageScroll.documentView = page
      body.addSubview(pageScroll)
    }
    pageScroll.isHidden = false
    scroll.isHidden = true
    page.rebuild(at: position)
    editor.window?.makeFirstResponder(page)
  }
}
