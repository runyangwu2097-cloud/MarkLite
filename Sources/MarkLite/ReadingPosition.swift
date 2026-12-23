import AppKit

// Keep a source anchor plus its vertical displacement, including partially visible images.
extension Editor {
  func reloadPreservingPosition(_ value: String) {
    let before = string as NSString
    let after = value as NSString
    let caret = selectedRange()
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
    needsDisplay = true
  }
}
