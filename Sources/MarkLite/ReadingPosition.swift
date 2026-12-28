import AppKit

// Keep a source anchor plus its vertical displacement, including partially visible images.
extension Editor {
  // Capture the paragraph at the viewport edge before revealing or hiding
  // syntax. The insertion point may be many screens away.
  func readingAnchor() -> (Int, CGFloat)? {
    guard content.length > 0, let lm = layoutManager, let tc = textContainer else { return nil }
    let top = visibleRect.minY
    let origin = textContainerOrigin.y
    let strip = NSMakeRect(0, max(0, top - origin), tc.containerSize.width, 1)
    let glyphs = lm.glyphRange(forBoundingRect: strip, in: tc)
    guard glyphs.location != NSNotFound, glyphs.length > 0 else { return nil }
    let character = lm.characterIndexForGlyph(at: glyphs.location)
    let start = content.lineRange(for: NSMakeRange(character, 0)).location
    guard start < content.length else { return nil }
    let rect = lm.lineFragmentRect(
      forGlyphAt: lm.glyphIndexForCharacter(at: start), effectiveRange: nil)
    return (start, rect.minY + origin - top)
  }

  func reloadPreservingPosition(_ value: String) {
    let pageAnchor = page?.shown == true ? page?.anchor() : nil
    let before = string as NSString
    let after = value as NSString
    // The backing text view does not own the caret during paragraph editing.
    let field = page?.input
    let resumeEditing = field != nil && pageAnchor != nil
    let hadFocus = field != nil && window?.firstResponder === field
    let caret = resumeEditing ? (page?.selection ?? selectedRange()) : selectedRange()
    if resumeEditing { page?.detach() }
    let wasPreview = previewing
    let savedFolds = folded
    let origin = visibleRect.origin
    let top =
      layoutManager.flatMap { lm in
        textContainer.map { tc in
          let point = NSPoint(
            x: tc.lineFragmentPadding + 1, y: max(0, origin.y - textContainerOrigin.y + 1))
          return min(
            before.length,
            lm.characterIndex(for: point, in: tc, fractionOfDistanceBetweenInsertionPoints: nil))
        }
      } ?? 0
    func y(_ n: Int) -> CGFloat {
      guard n < content.length, let lm = layoutManager else { return visibleRect.minY }
      return lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: n), effectiveRange: nil)
        .minY + textContainerOrigin.y
    }
    let gap = y(top) - origin.y
    let prefix = before.commonPrefix(with: value, options: .literal).utf16.count
    var suffix = 0
    while suffix < min(before.length, after.length) - prefix
      && before.character(at: before.length - 1 - suffix)
        == after.character(at: after.length - 1 - suffix)
    { suffix += 1 }
    func map(_ n: Int) -> Int {
      if n < prefix { return n }
      if n >= before.length - suffix { return max(0, after.length - (before.length - n)) }
      let range = before.lineRange(for: NSMakeRange(n, 0))
      let line = before.substring(with: range).trimmingCharacters(in: .newlines)
      if !line.isEmpty {
        let result = after.range(of: line, options: .literal)
        if result.location != NSNotFound {
          return result.location + min(n - range.location, result.length)
        }
      }
      let p = min(after.length, max(0, n + after.length - before.length))
      return p == after.length ? p : after.rangeOfComposedCharacterSequence(at: p).location
    }
    let anchor = map(top)
    let start = map(caret.location)
    let end = map(NSMaxRange(caret))
    let folds = Set(savedFolds.map(map))
    let delegate = self.delegate
    self.delegate = nil
    load(value)
    setSelectedRange(NSMakeRange(start, max(0, end - start)))
    focus = selectedRange()
    previewing = wasPreview
    folded = folds
    if !folds.isEmpty {
      updateFolds()
      revealSelection()
    }
    self.delegate = delegate
    for _ in 0..<3 {
      let position = origin.y <= 1 ? 0 : max(0, y(anchor) - gap)
      scroll(NSPoint(x: origin.x, y: position))
      refresh()
    }
    if let pageAnchor, let page {
      page.rebuild(at: (map(min(pageAnchor.0, before.length)), pageAnchor.1))
      if resumeEditing {
        page.edit(at: start, focus: hadFocus)
        if let field = page.input, let i = page.active {
          let range = page.rows[i].range
          let local = min(range.length, max(0, start - range.location))
          field.setSelectedRange(NSMakeRange(local, min(range.length - local, max(0, end - start))))
        }
      }
    }
    needsDisplay = true
  }
}
