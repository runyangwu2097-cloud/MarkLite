import AppKit

final class Editor: NSTextView, NSTextStorageDelegate {
  weak var page: PageView?
  private(set) lazy var session = DocumentSession(storage: textStorage!)
  var index: Index { session.index }
  var images: Images { session.images }
  let reader = ReadingRenderer()
  #if INTEGRATION
    var readerStats: (builds: Int, hits: Int) { (reader.builds, reader.hits) }
  #endif
  var outlineTimer: Timer?
  var source = false
  var previewing = false {
    didSet {
      guard oldValue != previewing else { return }
      // Keep reading coordinates stable, but let the native editor lay out
      // only the affected paragraphs during cursor movement and typing.
      layoutManager?.allowsNonContiguousLayout = !previewing || content.length > 100_000
      insertionPointColor = previewing ? .clear : Reading.accent
      updateInsertionPointStateAndRestartTimer(!previewing)
    }
  }
  override var shouldDrawInsertionPoint: Bool {
    !previewing && super.shouldDrawInsertionPoint
  }
  var folded = Set<Int>()
  var hiddenSections = [NSRange]()
  var size: CGFloat = 17
  var changed: (() -> Void)?
  var newline = "\n"
  var content: NSString { session.content }
  var dirty = NSRange()
  private var inputDepth = 0
  private var foldsChanged = false
  private var pendingChange = false
  var composing: Bool { inputDepth > 0 || hasMarkedText() || page?.input?.marked == true }
  var revision: UInt { session.revision }
  var viewportDidPaint: (() -> Void)?
  private var scrollPaintPending = false
  func requestViewportPaint() {
    guard !scrollPaintPending else { return }
    scrollPaintPending = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scrollPaintPending = false
      self.paint()
      self.viewportDidPaint?()
    }
  }
  private var preparationPending = false
  // Keep the first screen synchronous. Fill the contiguous styled range in
  // short idle slices, yielding to input and on-demand layout between slices.
  private var canPrepare: Bool {
    page?.shown != true && !source && !composing && hiddenSections.isEmpty && window != nil
      && (6001...100_000).contains(content.length) && lastViewport.length > 0
      && lastViewport.length < content.length
  }
  private func schedulePreparation() {
    guard !preparationPending, canPrepare else { return }
    preparationPending = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.003) { [weak self] in
      guard let self else { return }
      self.preparationPending = false
      guard self.canPrepare, !self.painting, !self.repaintAll, self.dirty.length == 0,
        let store = self.textStorage
      else { return }
      if self.scrollPaintPending {
        self.schedulePreparation()
        return
      }
      self.painting = true
      if self.lastViewport.location > 0 {
        // After a jump, fill the gap above the viewport before scrolling
        // exposes it. Work backwards in complete, bounded groups of lines.
        let end = self.lastViewport.location
        var start = end
        for _ in 0..<16 where start > 0 && end - start < 1200 {
          start = self.content.lineRange(for: NSMakeRange(start - 1, 1)).location
        }
        _ = self.applyStyles(NSMakeRange(start, end - start), store, deadline: .infinity)
        self.lastViewport = NSMakeRange(start, NSMaxRange(self.lastViewport) - start)
      } else {
        let start = NSMaxRange(self.lastViewport)
        let end = self.applyStyles(
          NSMakeRange(start, store.length - start), store,
          deadline: ProcessInfo.processInfo.systemUptime + 0.0015)
        self.lastViewport.length += end - start
      }
      self.painting = false
      self.reader.prepare(self)
      self.schedulePreparation()
    }
  }
  var repaintAll = true
  var lastViewport = NSRange()
  private var previewWindow = NSRange()
  var plain: [NSAttributedString.Key: Any] {
    let p = NSMutableParagraphStyle()
    p.lineSpacing = source ? 5 : round(size * 0.42)
    p.paragraphSpacing = source ? 4 : 6
    return [
      .font: source
        ? NSFont.monospacedSystemFont(ofSize: size - 2, weight: .regular)
        : NSFont.systemFont(ofSize: size),
      .foregroundColor: source ? NSColor.textColor : Reading.ink, .paragraphStyle: p,
    ]
  }
  func load(_ value: String) {
    backgroundColor = Reading.paper
    insertionPointColor = Reading.accent
    isRichText = false
    allowsUndo = true
    usesFindBar = true
    isIncrementalSearchingEnabled = true
    registerForDraggedTypes([.fileURL, .png, .tiff])
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticTextReplacementEnabled = false
    isAutomaticSpellingCorrectionEnabled = false
    isContinuousSpellCheckingEnabled = false
    isGrammarCheckingEnabled = false
    isAutomaticLinkDetectionEnabled = false
    isAutomaticDataDetectionEnabled = false
    isHorizontallyResizable = false
    isVerticallyResizable = true
    autoresizingMask = [.width]
    textContainer?.widthTracksTextView = true
    layoutManager?.allowsNonContiguousLayout = true
    textContainerInset = NSSize(width: 32, height: 42)
    newline = value.first(where: { $0.isNewline }).map(String.init) ?? "\n"
    textStorage?.delegate = nil
    previewing = false
    stopOutlineScroll()
    dirty = NSRange()
    pendingChange = false
    foldsChanged = false
    folded = []
    hiddenSections = []
    string = value
    session.reload()
    let version = revision
    images.measure(value) { [weak self] url in
      guard let self, self.revision == version, !self.source else { return }
      self.page?.imageChanged(url)
      self.resizeImages(url)
    }
    // Resolve lazy font fallback once. Otherwise a new edit near the start can
    // extend the pending attributes range back across the whole visible layout.
    textStorage?.ensureAttributesAreFixed(in: NSMakeRange(0, content.length))
    textStorage?.delegate = self
    typingAttributes = plain
    // Start between title and body when the document opens with a standalone ATX title.
    let first = content.lineRange(for: NSMakeRange(0, 0))
    let next = NSMaxRange(first)
    let title =
      index.headings.first?.offset == 0 && next < content.length
      && [10, 13].contains(content.character(at: next))
    setSelectedRange(NSMakeRange(title ? next : 0, 0))
    focus = selectedRange()
    refresh()
  }
  var inkWidth: CGFloat {
    guard let tc = textContainer else { return 600 }
    let width = tc.containerSize.width - 2 * tc.lineFragmentPadding
    return width > 1 ? width : 600
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = super.menu(for: event)?.copy() as? NSMenu ?? NSMenu()
    guard !composing else { return menu }
    menu.addItem(.separator())
    addFormatMenu(to: menu, range: selectedRange())
    return menu
  }
  override func setFrameSize(_ newSize: NSSize) {
    let resized = abs(newSize.width - frame.width) > 0.5
    super.setFrameSize(newSize)
    if resized {
      repaintAll = true
      requestViewportPaint()
    }
    let x = max(24, min(52, newSize.width * 0.065), (newSize.width - 736) / 2)
    if abs(textContainerInset.width - x) > 1 { textContainerInset = NSSize(width: x, height: 42) }
  }
  func textStorage(
    _ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange,
    changeInLength delta: Int
  ) {
    reader.invalidate(from: max(0, range.location - 1))
    guard mask.contains(.editedCharacters) else { return }
    // Do not update insertion-point state from didProcessEditing. AppKit
    // can ask for glyphs before the storage transaction has ended.
    stopOutlineScroll()
    if range.location < NSMaxRange(lastViewport) { lastViewport = NSRange() }
    let old = index.fences.count
    var lines = session.changed(range, delta: delta)
    if !folded.isEmpty {
      let oldEnd = NSMaxRange(range) - delta
      func shift(_ n: Int) -> Int {
        n < range.location ? n : (n >= oldEnd ? n + delta : NSMaxRange(range))
      }
      hiddenSections = hiddenSections.map { r in
        let start = shift(r.location)
        return NSMakeRange(start, max(0, shift(NSMaxRange(r)) - start))
      }
      folded = Set(folded.compactMap { n in n >= range.location && n < oldEnd ? nil : shift(n) })
      foldsChanged = true
    }
    if dirty.length > 0 && dirty.location != lines.location { repaintAll = true }
    repaintAll =
      repaintAll || old != index.fences.count
      || index.fences.contains(where: { $0 >= lines.location && $0 < NSMaxRange(lines) })
    // A pipe-row edit can change both the header above and the data rows below it.
    if content.range(of: "|", options: [], range: lines).location != NSNotFound {
      var lower = lines.location
      var upper = NSMaxRange(lines)
      while lower > 0 && upper - lower < 6001 {
        let prev = content.lineRange(for: NSMakeRange(lower - 1, 0))
        if prev.location >= lower
          || content.range(of: "|", options: [], range: prev).location == NSNotFound
        {
          break
        }
        lower = prev.location
      }
      while upper < content.length && upper - lower < 6001 {
        let next = content.lineRange(for: NSMakeRange(upper, 0))
        if next.length == 0
          || content.range(of: "|", options: [], range: next).location == NSNotFound
        {
          break
        }
        upper = NSMaxRange(next)
      }
      lines = NSMakeRange(lower, upper - lower)
      if lines.length > 6000 { repaintAll = true }
    }
    dirty = lines
  }
  // AppKit can unmark and replace text within one insertText call. Do not
  // expose the intermediate pinyin or restyle the candidate range.
  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    inputDepth += 1
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    inputDepth -= 1
    finishInput()
  }
  override func didChangeText() {
    super.didChangeText()
    pendingChange = true
    finishInput()
  }
  override func unmarkText() {
    inputDepth += 1
    super.unmarkText()
    inputDepth -= 1
    finishInput()
  }
  private func finishInput() {
    guard !composing, pendingChange else { return }
    pendingChange = false
    // The paragraph field handles input and PageView owns the visible layout.
    // Refresh the hidden TextKit view only when fullEditor brings it back.
    if page?.syncing == true, page?.shown == true, !foldsChanged {
      dirty = NSRange()
      repaintAll = true
      focus = selectedRange()
      changed?()
      return
    }
    previewing = false
    focus = selectedRange()
    if foldsChanged {
      foldsChanged = false
      updateFolds()
      revealSelection()
    } else {
      paint()
    }
    changed?()
  }
  func refresh() {
    reader.invalidate()
    repaintAll = true
    paint()
  }
  func toggle() {
    guard !composing else { return }
    let origin = visibleRect.origin
    expandSections(nil)
    previewing = false
    stopOutlineScroll()
    source.toggle()
    refresh()
    scroll(origin)
  }
  var focus = NSRange()
  var painting = false
  func paint() {
    guard !painting, !composing, let store = textStorage else { return }
    painting = true
    defer { painting = false }
    var visible = NSMakeRange(0, store.length)
    if !repaintAll && dirty.length > 0 {
      visible = dirty
    } else if store.length > 6000, let lm = layoutManager, let tc = textContainer {
      // Lay out a screen ahead so a fast scroll does not expose unstyled lines.
      let margin = 350 + min(1200, visibleRect.height)
      let rect = visibleRect.insetBy(dx: 0, dy: -margin).offsetBy(
        dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
      visible = content.lineRange(
        for: lm.characterRange(
          forGlyphRange: lm.glyphRange(forBoundingRect: rect, in: tc), actualGlyphRange: nil))
    }
    let previousWindow = previewWindow
    if dirty.length == 0 || repaintAll { previewWindow = visible }
    var styled = visible
    var work = visible
    if !repaintAll {
      if dirty.length > 0 {
        work = dirty
      } else {
        // Preserve attributes in the overlap during ordinary forward/backward scrolling.
        let overlap = NSIntersectionRange(lastViewport, visible)
        if overlap == visible {
          if !source && previousWindow != visible {
            prefetchReturningImages(in: visible, previous: previousWindow, store: store)
          }
          return
        }
        // Attributes live in textStorage beyond the viewport. Keep the contiguous
        // styled range across direction changes, but never bridge an unstyled gap.
        if overlap.length > 0 { styled = NSUnionRange(lastViewport, visible) }
        if overlap.length > 0 && overlap.location == visible.location {
          work = NSMakeRange(NSMaxRange(overlap), NSMaxRange(visible) - NSMaxRange(overlap))
        } else if overlap.length > 0 && NSMaxRange(visible) == NSMaxRange(overlap) {
          work = NSMakeRange(visible.location, overlap.location - visible.location)
        }
      }
    }
    if dirty.length == 0 || repaintAll { lastViewport = styled }
    dirty = NSRange()
    repaintAll = false
    _ = applyStyles(work, store)
    typingAttributes = plain
    schedulePreparation()
  }
  private func applyStyles(_ work: NSRange, _ store: NSTextStorage, deadline: Double? = nil) -> Int
  {
    var limit = NSMaxRange(work)
    var remaining = 48
    let normal = plain
    store.beginEditing()
    if deadline == nil { store.setAttributes(normal, range: work) }
    if !source {
      // Keep blank Markdown separators smaller than full lines of prose.
      let gap = NSMutableParagraphStyle()
      gap.maximumLineHeight = round(size * 0.86)
      var i = work.location
      while i < limit {
        if let r = hiddenSections.first(where: { NSLocationInRange(i, $0) }) {
          store.setAttributes(Self.foldStyle, range: NSIntersectionRange(r, work))
          i = NSMaxRange(r)
          continue
        }
        var end = 0
        var body = 0
        content.getLineStart(nil, end: &end, contentsEnd: &body, for: NSMakeRange(i, 0))
        if deadline != nil { store.setAttributes(normal, range: NSMakeRange(i, end - i)) }
        if (body > i || index.code(i)) && body - i < 16384 {
          style(NSMakeRange(i, body - i), store, preload: deadline == nil)
        } else if body == i && end > i {
          store.addAttribute(.paragraphStyle, value: gap, range: NSMakeRange(i, end - i))
        }
        i = end
        if let deadline {
          remaining -= 1
          if remaining == 0 || ProcessInfo.processInfo.systemUptime >= deadline { break }
        }
      }
      limit = i
    }
    store.endEditing()
    return limit
  }
  static let tokens = try! NSRegularExpression(
    pattern:
      #"(^ {0,3}#{1,6}[ \t]+)|(^\s*>+)|(^\s*(?:[-+*]|\d+[.)])\s+)|(`[^`]+`)|(\*\*[^*]+\*\*|__[^_]+__)|(\*[^*]+\*|(?<!\w)_[^_]+_(?!\w))|(~~[^~]+~~)|(\[[^\]]+\]\([^)]+\))|(^---+$)"#
  )
  func replace(_ r: NSRange, _ value: String, select: NSRange? = nil) {
    guard !composing, r.location <= content.length, r.length <= content.length - r.location,
      shouldChangeText(in: r, replacementString: value)
    else { return }
    replaceCharacters(in: r, with: value)
    setSelectedRange(select ?? NSMakeRange(r.location + value.utf16.count, 0))
    didChangeText()
  }
  func wrap(_ a: String, _ b: String) {
    let r = selectedRange()
    replace(
      r, a + content.substring(with: r) + b,
      select: NSMakeRange(r.location + a.utf16.count, r.length))
  }
  func heading(_ n: Int) {
    let line = content.lineRange(for: NSMakeRange(selectedRange().location, 0))
    let prefix = content.substring(with: line).prefix { $0 == "#" }
    var count = prefix.count
    if count > 6 || count >= line.length || content.character(at: line.location + count) != 32 {
      count = 0
    } else if count > 0 {
      count += 1
    }
    replace(NSMakeRange(line.location, count), n == 0 ? "" : String(repeating: "#", count: n) + " ")
  }
  override func insertText(_ string: Any, replacementRange: NSRange) {
    if !hasMarkedText(), replacementRange.location == NSNotFound, let s = string as? String,
      let close = ["(": ")", "[": "]", "{": "}", "（": "）", "「": "」"][s]
    {
      wrap(s, close)
      return
    }
    inputDepth += 1
    super.insertText(string, replacementRange: replacementRange)
    inputDepth -= 1
    finishInput()
  }
  override func insertNewline(_ sender: Any?) {
    if hasMarkedText() {
      super.insertNewline(sender)
      return
    }
    let r = selectedRange()
    let start = content.lineRange(for: NSMakeRange(r.location, 0)).location
    let before = content.substring(with: NSMakeRange(start, r.location - start))
    var prefix = ""
    if !index.code(start),
      let match = before.range(
        of: #"^[ \t]*(?:[-+*>]|[0-9]{1,8}\.)[ \t]+"#, options: .regularExpression)
    {
      prefix = String(before[match])
      if let task = Self.task.firstMatch(in: before, range: NSMakeRange(0, before.utf16.count)) {
        prefix = prefix + "[ ] "
        if task.range.length == before.utf16.count {
          replace(NSMakeRange(start, r.location - start), "")
          return
        }
      }
      if prefix == before {
        replace(NSMakeRange(start, r.location - start), "")
        return
      }
      if let digits = prefix.range(of: "[0-9]+", options: .regularExpression),
        let n = Int(prefix[digits])
      {
        prefix.replaceSubrange(digits, with: String(n + 1))
      }
    }
    replace(r, newline + prefix)
  }
  override func insertTab(_ sender: Any?) { replace(selectedRange(), "    ") }
  override func insertBacktab(_ sender: Any?) {
    let line = content.lineRange(for: NSMakeRange(selectedRange().location, 0))
    let count = content.substring(with: line).prefix(4).prefix { $0 == " " }.count
    if count > 0 { replace(NSMakeRange(line.location, count), "") }
  }
}

extension Editor {
  private func dropped(_ sender: NSDraggingInfo) -> [URL] {
    let objects =
      sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return objects.filter { ["md", "markdown", "txt"].contains($0.pathExtension.lowercased()) }
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    if sender.draggingPasteboard.availableType(from: [.fileURL, .png, .tiff]) != nil {
      return .copy
    }
    return super.draggingUpdated(sender)
  }
  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    sender.draggingPasteboard.availableType(from: [.fileURL, .png, .tiff]) != nil
      || super.prepareForDragOperation(sender)
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    dropped(sender).isEmpty && imageURLs(sender.draggingPasteboard).isEmpty
      ? super.draggingEntered(sender) : .copy
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let files = dropped(sender)
    if files.isEmpty,
      insertImages(
        sender.draggingPasteboard,
        at: NSMakeRange(
          characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil)), 0))
    {
      return true
    }
    if files.isEmpty { return super.performDragOperation(sender) }
    for url in files {
      NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
        if let error { NSApp.presentError(error) }
      }
    }
    return true
  }
}
