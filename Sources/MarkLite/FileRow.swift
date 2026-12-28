import AppKit

// File identity survives focus changes and empty-space clicks. AppKit's selection
// is still used for keyboard navigation and accessibility.
final class FileRow: NSTableRowView {
  let current: Bool
  private(set) var hovered = false
  private var tracking: NSTrackingArea?

  init(current: Bool) {
    self.current = current
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
  override func drawSelection(in dirtyRect: NSRect) {}

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
    setHover(window.map { visibleRect.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false)
  }

  override func mouseEntered(with event: NSEvent) { setHover(true) }
  override func mouseExited(with event: NSEvent) { setHover(false) }

  func setHover(_ value: Bool) {
    guard hovered != value else { return }
    hovered = value
    needsDisplay = true
  }

  override func drawBackground(in dirtyRect: NSRect) {
    guard current || hovered || (isSelected && window?.firstResponder is NSOutlineView) else { return }
    let rect = bounds.insetBy(dx: 3, dy: 2)
    let color = current ? Reading.accent : NSColor.labelColor
    color.withAlphaComponent(current ? (hovered ? 0.16 : 0.11) : 0.055).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    if current {
      Reading.accent.setFill()
      let mark = NSMakeRect(rect.minX, rect.midY - 8, 3, 16)
      NSBezierPath(roundedRect: mark, xRadius: 1.5, yRadius: 1.5).fill()
    }
  }
}
