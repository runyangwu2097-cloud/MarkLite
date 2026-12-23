import AppKit

final class Editor: NSTextView, NSTextStorageDelegate {
  var index = Index()
  var source = false
  var size: CGFloat = 17
  var changed: (() -> Void)?
  var newline = "\n"
  var content: NSString { textStorage!.mutableString }
  var dirty = NSRange()
  var repaintAll = true
  var lastViewport = NSRange()
  var plain: [NSAttributedString.Key: Any] {
    let p = NSMutableParagraphStyle()
    p.lineSpacing = 5
    p.paragraphSpacing = 4
    return [
      .font: source
        ? NSFont.monospacedSystemFont(ofSize: size - 2, weight: .regular)
        : NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.textColor, .paragraphStyle: p,
    ]
  }
  func load(_ value: String) {
    isRichText = false
    allowsUndo = true
    usesFindBar = true
    isIncrementalSearchingEnabled = true
    registerForDraggedTypes([.fileURL])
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
    textContainerInset = NSSize(width: 32, height: 34)
    newline = value.first(where: { $0.isNewline }).map(String.init) ?? "\n"
    textStorage?.delegate = nil
    string = value
    index = Index()
    index.update(content, range: NSMakeRange(0, content.length), delta: content.length)
    textStorage?.delegate = self
    typingAttributes = plain
    setSelectedRange(NSMakeRange(0, 0))
    refresh()
  }
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    let x = max(24, (newSize.width - 710) / 2)
    if abs(textContainerInset.width - x) > 1 { textContainerInset = NSSize(width: x, height: 34) }
  }
  func textStorage(
    _ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange,
    changeInLength delta: Int
  ) {
    guard mask.contains(.editedCharacters) else { return }
    let start = max(0, range.location - 1)
    let end = min(content.length, NSMaxRange(range) + 1)
    let lines = content.lineRange(for: NSMakeRange(start, end - start))
    let old = index.fences.count
    index.update(content, range: lines, delta: delta)
    repaintAll = repaintAll || old != index.fences.count || dirty.length > 0
    dirty = lines
  }
  override func didChangeText() {
    super.didChangeText()
    guard !hasMarkedText() else { return }
    paint()
    changed?()
  }
  override func unmarkText() {
    super.unmarkText()
    paint()
    changed?()
  }
  func refresh() {
    repaintAll = true
    paint()
  }
  func toggle() {
    guard !hasMarkedText() else { return }
    let origin = visibleRect.origin
    source.toggle()
    refresh()
    scroll(origin)
  }
  private var painting = false
  func paint() {
    guard !painting, !hasMarkedText(), let store = textStorage else { return }
    painting = true
    defer { painting = false }
    var visible = NSMakeRange(0, store.length)
    if !repaintAll && dirty.length > 0 {
      visible = dirty
    } else if store.length > 6000, let lm = layoutManager, let tc = textContainer {
      let rect = visibleRect.insetBy(dx: 0, dy: -350).offsetBy(
        dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
      visible = content.lineRange(
        for: lm.characterRange(
          forGlyphRange: lm.glyphRange(forBoundingRect: rect, in: tc), actualGlyphRange: nil))
    }
    var work = visible
    if !repaintAll {
      if dirty.length > 0 {
        work = dirty
      } else if NSIntersectionRange(lastViewport, visible) == visible {
        return
      }
    }
    if dirty.length == 0 || repaintAll { lastViewport = visible }
    dirty = NSRange()
    repaintAll = false
    let normal = plain
    store.beginEditing()
    store.setAttributes(normal, range: work)
    if !source {
      var i = work.location
      while i < NSMaxRange(work) {
        var end = 0
        var body = 0
        content.getLineStart(nil, end: &end, contentsEnd: &body, for: NSMakeRange(i, 0))
        if body > i && body - i < 16384 { style(NSMakeRange(i, body - i), store) }
        i = end
      }
    }
    store.endEditing()
    typingAttributes = normal
  }
  static let tokens = try! NSRegularExpression(
    pattern:
      #"(^ {0,3}#{1,6}[ \t]+)|(^\s*>+)|(^\s*(?:[-+*]|\d+[.)])\s+)|(`[^`]+`)|(\*\*[^*]+\*\*|__[^_]+__)|(\*[^*]+\*|(?<!\w)_[^_]+_(?!\w))|(~~[^~]+~~)|(\[[^\]]+\]\([^)]+\))|(^---+$)"#
  )
  func style(_ line: NSRange, _ store: NSTextStorage) {
    let accent = NSColor.systemTeal
    let mono = NSFont.monospacedSystemFont(ofSize: size - 2, weight: .regular)
    if index.code(line.location) {
      store.addAttributes(
        [.font: mono, .foregroundColor: accent, .backgroundColor: NSColor.quaternaryLabelColor],
        range: line)
      return
    }
    let value = content.substring(with: line)
    var base = size
    for match in Self.tokens.matches(in: value, range: NSMakeRange(0, line.length)) {
      let r = NSMakeRange(line.location + match.range.location, match.range.length)
      switch (1..<match.numberOfRanges).first(where: { match.range(at: $0).location != NSNotFound })
      {
      case 1:
        let level = content.substring(with: r).filter { $0 == "#" }.count
        base += CGFloat([15, 9, 5, 3, 2, 1][level - 1])
        store.addAttribute(
          .font, value: NSFont.systemFont(ofSize: base, weight: .bold), range: line)
      case 2: store.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line)
      case 3, 9: break
      case 4:
        store.addAttributes(
          [.font: mono, .backgroundColor: NSColor.quaternaryLabelColor], range: r)
      case 5:
        store.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: base), range: r)
        continue
      case 6:
        let font = NSFontManager.shared.convert(
          .systemFont(ofSize: base), toHaveTrait: .italicFontMask)
        store.addAttributes([.font: font, .obliqueness: 0.1], range: r)
        continue
      case 7:
        store.addAttribute(.strikethroughStyle, value: 1, range: r)
        continue
      default: break
      }
      store.addAttribute(.foregroundColor, value: accent, range: r)
    }
  }
  func replace(_ r: NSRange, _ value: String, select: NSRange? = nil) {
    guard !hasMarkedText(), shouldChangeText(in: r, replacementString: value) else { return }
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
    super.insertText(string, replacementRange: replacementRange)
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
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    dropped(sender).isEmpty ? super.draggingEntered(sender) : .copy
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let files = dropped(sender)
    if files.isEmpty { return super.performDragOperation(sender) }
    for url in files {
      NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
        if let error { NSApp.presentError(error) }
      }
    }
    return true
  }
}
