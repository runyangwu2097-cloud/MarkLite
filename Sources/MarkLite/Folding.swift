import AppKit

extension Editor {
  // A deletion at the join must reveal the affected text before it can remove it.
  override func shouldChangeText(in range: NSRange, replacementString replacement: String?) -> Bool
  {
    if !composing, range.length > 0, range.location != NSNotFound,
      hiddenSections.contains(where: { NSIntersectionRange($0, range).length > 0 })
    {
      expandSections(nil)
      return false
    }
    return super.shouldChangeText(in: range, replacementString: replacement)
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53
      && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty && !source
      && !composing && enclosingScrollView?.isFindBarVisible != true
    {
      let position = readingAnchor()
      leaveMarkup(nil)
      page?.owner?.showPage(position: position)
      return
    }
    super.keyDown(with: event)
  }
  @objc func leaveMarkup(_ sender: Any?) {
    guard !source, !composing, !previewing else { return }
    previewing = true
    redrawFocus()
    reader.prepare(self)
  }
  func redrawFocus() {
    let r = selectedRange()
    if r.length > 6000 || dirty.length > 0 {
      refresh()
      return
    }
    let paragraph = content.lineRange(for: r)
    // Revealing or concealing an offscreen paragraph can alter its height.
    let origin = visibleRect.origin
    var anchor: (Int, CGFloat)?
    if origin.y > textContainerOrigin.y, let lm = layoutManager, let tc = textContainer {
      let strip = NSMakeRect(0, origin.y - textContainerOrigin.y, tc.containerSize.width, 1)
      let glyphs = lm.glyphRange(forBoundingRectWithoutAdditionalLayout: strip, in: tc)
      if glyphs.length > 0, glyphs.location != NSNotFound {
        let index = lm.characterIndexForGlyph(at: glyphs.location)
        if NSMaxRange(paragraph) <= index {
          let line = lm.lineFragmentRect(
            forGlyphAt: glyphs.location, effectiveRange: nil,
            withoutAdditionalLayout: true)
          if !line.isEmpty { anchor = (index, line.minY - origin.y) }
        }
      }
    }
    dirty = paragraph
    paint()
    if let (index, gap) = anchor, let lm = layoutManager, index < content.length {
      let line = lm.lineFragmentRect(
        forGlyphAt: lm.glyphIndexForCharacter(at: index),
        effectiveRange: nil)
      let y = max(0, line.minY - gap)
      if abs(visibleRect.minY - y) >= 1 { scroll(NSPoint(x: origin.x, y: y)) }
    }
  }
  func section(_ h: Heading) -> NSRange {
    let start = NSMaxRange(content.lineRange(for: NSMakeRange(h.offset, 0)))
    let end =
      index.headings.dropFirst(index.headingStart(start)).first {
        $0.level <= h.level && !index.code($0.offset)
      }?.offset ?? content.length
    return NSMakeRange(start, max(0, end - start))
  }
  @objc func toggleSection(_ sender: Any?) {
    guard
      let h = index.headings.last(where: {
        $0.offset <= selectedRange().location && !index.code($0.offset)
      })
    else { return }
    toggleHeading(h)
  }
  func toggleHeading(_ h: Heading) {
    guard !source, !composing else { return }
    let body = section(h)
    guard body.length > 0 else { return }
    if folded.remove(h.offset) == nil {
      if intersectsSelection(body) {
        setSelectedRange(NSMakeRange(h.offset, 0))
        leaveMarkup(nil)
      }
      folded.insert(h.offset)
    }
    updateFolds()
  }
  @objc func expandSections(_ sender: Any?) {
    guard !composing, !folded.isEmpty else { return }
    folded.removeAll()
    updateFolds()
  }
  func intersectsSelection(_ body: NSRange) -> Bool {
    let r = selectedRange()
    return NSLocationInRange(r.location, body) || NSIntersectionRange(r, body).length > 0
  }
  func revealSelection() {
    guard !painting, !composing, !folded.isEmpty,
      hiddenSections.contains(where: intersectsSelection)
    else { return }
    folded = folded.filter { offset in
      guard let h = index.headings.first(where: { $0.offset == offset }) else { return false }
      return !intersectsSelection(section(h))
    }
    updateFolds()
  }
  func updateFolds() {
    guard let store = textStorage else { return }
    let old = hiddenSections
    hiddenSections = []
    for offset in folded.sorted() {
      let i = index.headingStart(offset)
      guard i < index.headings.count, index.headings[i].offset == offset, !index.code(offset) else {
        folded.remove(offset)
        continue
      }
      let h = index.headings[i]
      if let last = hiddenSections.last, NSLocationInRange(h.offset, last) { continue }
      let r = section(h)
      if r.length > 0 { hiddenSections.append(r) }
    }
    if old == hiddenSections {
      paint()
      return
    }
    store.beginEditing()
    for r in old where NSMaxRange(r) <= store.length { store.setAttributes(plain, range: r) }
    for r in hiddenSections { store.setAttributes(Self.foldStyle, range: r) }
    store.endEditing()
    refresh()
    needsDisplay = true
  }
  static let foldStyle: [NSAttributedString.Key: Any] = {
    let p = NSMutableParagraphStyle()
    p.maximumLineHeight = 0.001
    p.lineBreakMode = .byClipping
    return [
      .font: NSFont.systemFont(ofSize: 0.01), .foregroundColor: NSColor.clear, .paragraphStyle: p,
    ]
  }()
  func foldControls(_ rect: NSRect, _ visit: (Heading, NSRect) -> Void) {
    guard !source, let lm = layoutManager, let tc = textContainer, !index.headings.isEmpty else {
      return
    }
    let o = textContainerOrigin
    let g = lm.glyphRange(forBoundingRect: rect.offsetBy(dx: -o.x, dy: -o.y), in: tc)
    let chars = lm.characterRange(forGlyphRange: g, actualGlyphRange: nil)
    var i = index.headingStart(chars.location)
    while i < index.headings.count {
      let h = index.headings[i]
      if h.offset >= NSMaxRange(chars) { break }
      i += 1
      if let r = hiddenSections.first(where: { NSLocationInRange(h.offset, $0) }) {
        i = index.headingStart(NSMaxRange(r))
        continue
      }
      guard !index.code(h.offset), section(h).length > 0 else { continue }
      let line = lm.lineFragmentRect(
        forGlyphAt: lm.glyphIndexForCharacter(at: h.offset), effectiveRange: nil)
      visit(h, NSMakeRect(o.x + tc.lineFragmentPadding - 24, o.y + line.midY - 11, 22, 22))
    }
  }
}
extension Index {
  func headingStart(_ offset: Int) -> Int {
    var lo = 0
    var hi = headings.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if headings[mid].offset < offset { lo = mid + 1 } else { hi = mid }
    }
    return lo
  }
}
