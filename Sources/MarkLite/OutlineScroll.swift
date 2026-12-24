import AppKit

extension Editor {
  func stopOutlineScroll() {
    outlineTimer?.invalidate()
    outlineTimer = nil
  }

  override func scrollWheel(with event: NSEvent) {
    stopOutlineScroll()
    super.scrollWheel(with: event)
  }

  func readHeading(at offset: Int) {
    guard !composing, offset < content.length, let lm = layoutManager else { return }
    stopOutlineScroll()
    let start = visibleRect.minY
    let target = NSMakeRange(offset, 0)
    leaveMarkup(nil)
    setSelectedRange(target)
    revealSelection()
    leaveMarkup(nil)
    let began = ProcessInfo.processInfo.systemUptime
    // Re-evaluate as newly visible Markdown is typeset, especially around images.
    func position(_ view: Editor, _ progress: Double) {
      guard offset < view.content.length else { return }
      let glyph = lm.glyphIndexForCharacter(at: offset)
      let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      let destination = max(0, line.minY + view.textContainerOrigin.y - 24)
      let t = progress * progress * (3 - 2 * progress)
      view.scroll(NSPoint(x: 0, y: start + (destination - start) * t))
    }
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      position(self, 1)
      return
    }
    var expectedY = visibleRect.minY
    let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
      guard let self else {
        timer.invalidate()
        return
      }
      // A scrollbar drag or keyboard scroll can bypass Editor.scrollWheel.
      guard abs(self.visibleRect.minY - expectedY) < 1 else {
        self.stopOutlineScroll()
        self.viewportDidPaint?()
        return
      }
      let elapsed = ProcessInfo.processInfo.systemUptime - began
      position(self, min(1, elapsed / 0.28))
      expectedY = self.visibleRect.minY
      if elapsed >= 0.31 { self.stopOutlineScroll() }
    }
    outlineTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
}
