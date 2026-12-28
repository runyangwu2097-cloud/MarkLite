import AppKit

final class PageScroll: NSScrollView {
  override func reflectScrolledClipView(_ clip: NSClipView) {
    super.reflectScrolledClipView(clip)
    (documentView as? PageView)?.moved()
  }
  override func scrollWheel(with event: NSEvent) {
    if let page = documentView as? PageView {
      page.cancelMotion()
      let shift = event.modifierFlags.contains(.shift)
      let dx = shift && event.scrollingDeltaX == 0 ? event.scrollingDeltaY : event.scrollingDeltaX
      if dx != 0, shift || abs(dx) > abs(event.scrollingDeltaY),
        page.panTable(
          at: page.convert(event.locationInWindow, from: nil),
          by: -dx * (event.hasPreciseScrollingDeltas ? 1 : 24))
      {
        return
      }
    }
    super.scrollWheel(with: event)
  }
}

// An independent document view. Only a paragraph being edited has a
// text container. The backing document continues to own undo and saving.
final class PageView: NSView {
  weak var owner: MarkDocument?
  var editor: Editor { owner!.editor }
  var session: DocumentSession { owner!.session }
  var rows = PageRows()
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
  // Keep the requested heading selected even when several final headings
  // share the same clamped scroll position.
  private var targetHeading: Int?
  private var expectedY: CGFloat?
  private var loadedWidth: CGFloat = 0
  var originalHeight: CGFloat = 0
  var revision: UInt = 0
  private var pendingLink: String?
  var dragStart: Int?
  var readingSelection: NSRange? {
    didSet { if oldValue != readingSelection { needsDisplay = true } }
  }
  private var selectionStart: Int?
  private var imageRows = PageImages()
  private var changedImages = Set<URL>()
  private var motionStart: CGFloat = 0
  private var waiting = Set<URL>()
  private(set) var layouts = 0
  override var isFlipped: Bool { true }
  override var isOpaque: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  var shown: Bool { enclosingScrollView?.isHidden == false }
  func panTable(at p: CGPoint, by delta: CGFloat) -> Bool {
    guard !rows.isEmpty, input == nil else { return false }
    let row = rows[index(at: p.y)]
    guard row.box.contains(p), let viewport = row.viewport, viewport.width > row.box.width else {
      return false
    }
    viewport.move(by: delta, visible: row.box.width)
    needsDisplay = true
    return true
  }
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
      guard let self, self.pending else { return }
      self.pending = false
      if self.shown, self.owner != nil, !self.editor.composing { self.rebuild() }
    }
  }
  func rebuild(at point: (Int, CGFloat)? = nil) {
    guard !changing, owner != nil, let scroll = enclosingScrollView, shown else { return }
    guard input?.marked != true else { return }
    // A synchronous rebuild also satisfies any queued width/appearance update.
    pending = false
    changing = true
    let old = point ?? anchor()
    let width = max(100, scroll.contentSize.width)
    loadedWidth = width
    let offset = active.map { rows[$0].range.location }
    if revision != session.revision {
      if expectedY != nil { cancelMotion() }
      readingSelection = nil
      selectionStart = nil
      dragStart = nil
    }
    // A native field can span several physical lines. Keep it as a single
    // source range until explicit exit, even when resizing during an edit.
    var composed = compose(width: width)
    if let active, let input, input.string.contains(where: { $0.isNewline }) {
      let range = rows[active].range
      guard let first = composed.firstIndex(where: { $0.range.location == range.location }),
        let last = composed.lastIndex(where: { NSMaxRange($0.range) == NSMaxRange(range) }),
        last >= first
      else {
        changing = false
        return
      }
      let top = composed[first].box.minY
      let shift = composed[last].box.maxY - top - input.frame.height
      let box = CGRect(
        x: composed[first].box.minX, y: top,
        width: composed[first].box.width, height: input.frame.height)
      composed.replaceSubrange(first...last, with: [PageRow(range: range, box: box)])
      for i in (first + 1)..<composed.count { composed[i].box.origin.y -= shift }
      input.needsSplit = true
    }
    rows = PageRows(composed)
    input?.localRevision = nil
    layouts += 1
    revision = session.revision
    imageRows = PageImages(rows)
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
    if let scroll = enclosingScrollView, abs(max(100, scroll.contentSize.width) - loadedWidth) > 0.5
    {
      schedule()
      return
    }
    let rect = visibleRect
    guard !rect.isEmpty else { return }
    let n =
      rect.minY <= 1
      ? 0
      : rect.maxY >= bounds.maxY - 1
        ? session.content.length : rows[index(at: rect.minY + 32)].range.location
    if let expectedY, abs(rect.minY - expectedY) > 0.5 { cancelMotion() }
    owner?.markPageSection(targetHeading ?? n)
    prefetch(rect)
  }
  private func prefetch(_ rect: CGRect) {
    for i in imageRows.nearby(rect, in: rows) {
      // Don't fill the serial decoder queue with speculative work during a fling.
      if waiting.count >= 2 && !rows[i].box.intersects(rect) { break }
      if !session.images.hasPreviewRoom,
        !rows[i].box.intersects(rect.insetBy(dx: 0, dy: -rect.height))
      {
        continue
      }
      request(rows[i])
    }
  }
  func request(_ row: PageRow) {
    guard let url = row.image, !waiting.contains(url), !session.images.hasFailed(url),
      session.images.cachedPreview(url, width: row.box.width) == nil
    else { return }
    waiting.insert(url)
    _ = session.images.preview(url, width: row.box.width) { [weak self] in
      self?.imageChanged(url)
    }
  }
  func imageChanged(_ url: URL) {
    waiting.remove(url)
    guard owner != nil, shown else { return }
    let schedule = changedImages.isEmpty
    changedImages.insert(url)
    if schedule {
      DispatchQueue.main.async { [weak self] in self?.applyImageChanges() }
    }
  }

  private func applyImageChanges() {
    let urls = changedImages
    changedImages.removeAll(keepingCapacity: true)
    guard owner != nil, shown, !urls.isEmpty else { return }
    changing = true
    let old = anchor()
    let top = visibleRect.minY
    var changed = false
    for url in urls {
      for i in imageRows[url] where i != active {
        let box = rows[i].box
        let height = session.images.height(for: url, width: box.width)
        if abs(height - box.height) > 1 {
          adjust(i, height)
          changed = true
        }
        if box.intersects(visibleRect) { setNeedsDisplay(box) }
      }
    }
    if changed {
      resize()
      restore(old)
      // A compensated scroll is internal, not a user interrupt.
      if expectedY != nil {
        motionStart += visibleRect.minY - top
        expectedY = visibleRect.minY
      }
      needsDisplay = true
    }
    changing = false
    if changed { moved() } else if session.images.hasPreviewRoom { prefetch(visibleRect) }
  }
  func resetImages() {
    changedImages.removeAll()
    waiting.removeAll()
    needsDisplay = true
    moved()
  }
  func adjust(_ i: Int, _ height: CGFloat) {
    rows.resize(i, height: height)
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
        if let url = row.image, let image = session.images.cachedPreview(url, width: row.box.width)
        {
          editor.drawPreview(image, in: row.box)
        } else {
          request(row)
          let error = row.image.map { session.images.hasFailed($0) } ?? true
          ((error ? tr("Click to retry", "图片无法读取，点击重试") : tr("Loading…", "正在加载…")) as NSString)
            .draw(
              at: row.box.origin, withAttributes: [.foregroundColor: NSColor.secondaryLabelColor])
        }
      } else {
        row.draw(context, editor, clip: dirtyRect, selection: readingSelection)
      }
      if row.lines.isEmpty, row.range.length == 0, let readingSelection,
        NSLocationInRange(row.range.location, readingSelection)
      {
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.72).setFill()
        CGRect(x: row.box.minX + row.indent, y: row.box.minY, width: 5, height: row.box.height)
          .fill()
      }
      if row.lines.isEmpty, let readingSelection,
        row.table == nil || NSIntersectionRange(row.range, readingSelection) == row.range,
        NSIntersectionRange(row.range, readingSelection).length > 0
      {
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.42).setFill()
        row.box.fill()
      }
    }
  }
  func cancelMotion() {
    motion?.invalidate()
    motion = nil
    targetHeading = nil
    expectedY = nil
  }
  private func advance(to offset: Int, from start: CGFloat, progress: CGFloat) {
    // The target may move while an image above it finishes loading.
    let destination = max(0, rows[index(offset: offset)].box.minY - 24)
    expectedY = nil
    scroll(CGPoint(x: 0, y: start + (destination - start) * progress))
    expectedY = visibleRect.minY
  }
  func jump(to offset: Int) {
    guard !editor.composing, !rows.isEmpty, offset >= 0, offset < session.content.length else {
      return
    }
    cancelMotion()
    targetHeading = offset
    finish(navigating: true)
    editor.setSelectedRange(NSMakeRange(offset, 0))
    editor.revealSelection()
    editor.leaveMarkup(nil)
    if rows[index(offset: offset)].range.location != offset { rebuild() }
    owner?.markPageSection(offset)
    motionStart = visibleRect.minY
    expectedY = motionStart
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      advance(to: offset, from: motionStart, progress: 1)
      return
    }
    let start = ProcessInfo.processInfo.systemUptime
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
      guard let self, self.shown, self.motion === timer else {
        timer.invalidate()
        return
      }
      let t = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.26)
      self.advance(to: offset, from: self.motionStart, progress: t * t * (3 - 2 * t))
      if t >= 1 {
        timer.invalidate()
        self.motion = nil
      }
    }
    motion = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private func beginEditing(at offset: Int) {
    guard !editor.composing, offset >= 0, offset <= session.content.length else { return }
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
    item.representedObject = NSNumber(value: session.revision)
    item.target = self
    if let selection = readingSelection, selection.length > 0 {
      menu.addItem(withTitle: tr("Copy", "复制"), action: #selector(copy(_:)), keyEquivalent: "")
        .target = self
    }
    addReadingActions(to: menu, row: rows[index(at: point.y)], offset: item.tag)
    return menu
  }
  @objc func editHere(_ item: NSMenuItem) {
    guard (item.representedObject as? NSNumber)?.uintValue == session.revision else { return }
    beginEditing(at: item.tag)
  }
  override func mouseDown(with event: NSEvent) {
    cancelMotion()
    guard !rows.isEmpty, !editor.composing else { return }
    pendingLink = nil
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
    if row.language != nil, row.copyButton.contains(p) {
      if event.clickCount == 1 { copyCode(at: row.range.location, to: .general) }
      return
    }
    if event.clickCount == 1, !event.modifierFlags.contains(.shift) {
      pendingLink = row.link(at: p)
    }
    if row.kind == "image", let url = row.image {
      if session.images.hasFailed(url) {
        session.images.retry(url)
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
      guard range.length > 0, NSMaxRange(range) <= session.content.length else { return }
      if event.clickCount >= 3 {
        readingSelection = range
      } else if let table = row.table {
        if let word = table.word(at: p, in: row.tableBox), NSMaxRange(word) <= range.length {
          readingSelection = NSMakeRange(range.location + word.location, word.length)
        }
      } else if !row.lines.isEmpty {
        let text = session.content.substring(with: range)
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
    pendingLink = nil
    autoscroll(with: event)
    let point = convert(event.locationInWindow, from: nil)
    let row = rows[index(at: point.y)]
    if let viewport = row.viewport, viewport.width > row.box.width,
      rows[index(offset: start)].viewport === viewport
    {
      let dx = point.x < row.box.minX ? -16 : (point.x > row.box.maxX ? 16 : 0)
      if dx != 0 {
        viewport.move(by: CGFloat(dx), visible: row.box.width)
        needsDisplay = true
      }
    }
    let end = row.offset(point)
    readingSelection = NSMakeRange(min(start, end), abs(start - end))
  }
  func copyText(_ r: NSRange) -> String {
    guard !rows.isEmpty, r.length > 0, NSMaxRange(r) <= session.content.length else { return "" }
    let first = index(offset: r.location)
    let last = index(offset: NSMaxRange(r) - 1)
    if rows[first].table != nil, rows[last].table != nil,
      rows[first].viewport === rows[last].viewport, r != rows[first].range
    {
      return rows[first...last].compactMap { row -> String? in
        guard let table = row.table else { return nil }
        let part = NSIntersectionRange(row.range, r)
        guard part.length > 0 else { return nil }
        return table.visibleText(in: NSMakeRange(part.location - row.range.location, part.length))
      }.joined(separator: "\n")
    }
    return session.content.substring(with: r)
  }
  @objc func copy(_ sender: Any?) {
    guard let r = readingSelection, r.length > 0, NSMaxRange(r) <= session.content.length else {
      return
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(copyText(r), forType: .string)
  }
  override func mouseUp(with event: NSEvent) {
    defer {
      dragStart = nil
      pendingLink = nil
    }
    guard let pendingLink, dragStart != nil, !rows.isEmpty else { return }
    let p = convert(event.locationInWindow, from: nil)
    if rows[index(at: p.y)].link(at: p) == pendingLink { follow(pendingLink) }
  }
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
    if let active = group.selected, active !== self {
      group.join(self)
      if group.selected === self { editor.window?.makeKeyAndOrderFront(nil) }
      return
    }
    (NSApp.delegate as? App)?.replaceHome(with:self)
    if editor.previewing && !page.shown { showPage(position: rememberedPosition()) }
    super.showWindows()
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

extension PageView {
  // Commit only a single physical line. Changes that can affect a table,
  // folding, a fence, or the number of rows go through normal composition.
  func reflowParagraph(_ i: Int, anchor: (Int, CGFloat)) -> Bool {
    guard !changing, !pending, let scroll = enclosingScrollView,
      loadedWidth == max(100, scroll.contentSize.width), editor.folded.isEmpty
    else { return false }
    let old = rows[i]
    let r = old.range
    let h = session.index.headingStart(r.location)
    guard r.length > 0, NSMaxRange(r) <= session.content.length,
      !session.index.code(r.location),
      h == session.index.headings.count || session.index.headings[h].offset != r.location
    else { return false }
    let raw = session.content.substring(with: r)
    guard !raw.contains("|"), !raw.contains(where: { $0.isNewline }) else { return false }
    let row = layoutRow(raw, range: r, box: old.box, heading: nil, code: false)
    guard row.kind != "image" else { return false }
    changing = true
    readingSelection = nil
    selectionStart = nil
    dragStart = nil
    rows.replaceLayout(i, with: row)
    revision = session.revision
    resize()
    restore(anchor)
    changing = false
    needsDisplay = true
    moved()
    return true
  }
}
