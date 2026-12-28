import AppKit

// Both pages use the same column geometry, including during a window handoff.
final class SidebarTree: NSOutlineView {
  override func setFrameSize(_ newSize: NSSize) {
    let oldWidth = frame.width
    super.setFrameSize(newSize)
    if frame.width != oldWidth && frame.width > 0 && !tableColumns.isEmpty {
      sizeLastColumnToFit()
    }
  }

  func configureColumn() {
    style = .fullWidth
    indentationPerLevel = 10
    rowHeight = 32
    headerView = nil
    backgroundColor = .clear
    columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    column.resizingMask = .autoresizingMask
    addTableColumn(column)
    outlineTableColumn = column
  }
}

// File identity survives focus changes and empty-space clicks. AppKit's selection
// is still used for keyboard navigation and accessibility.
final class FileRow: NSTableRowView {
  let current: Bool
  private(set) var hovered = false
  private var tracking: NSTrackingArea?

  private let folder: Bool
  private(set) var active: Bool

  static func sync(_ tree: NSOutlineView) {
    let index = tree.selectedRow
    let fileSelected = index >= 0 && (tree.item(atRow: index) as? Node)?.folder == false
    tree.enumerateAvailableRowViews { view, i in
      guard let row = view as? FileRow, !row.folder else { return }
      let highlight = fileSelected ? i == index : row.current
      guard row.active != highlight else { return }
      row.active = highlight
      row.needsDisplay = true
      guard let cell = row.view(atColumn: 0) as? NSTableCellView else { return }
      cell.textField?.textColor = highlight ? Reading.accent : .labelColor
      cell.imageView?.contentTintColor = highlight ? Reading.accent : .secondaryLabelColor
      cell.imageView?.image = NSImage(systemSymbolName: highlight ? "doc.text.fill" : "doc.text", accessibilityDescription: nil)
    }
  }

  init(current: Bool, folder: Bool) {
    active = current
    self.folder = folder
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
    // Show the destination immediately while NSDocument opens it asynchronously.
    guard active || hovered || (isSelected && window?.firstResponder is NSOutlineView) else { return }
    let rect = bounds.insetBy(dx: 3, dy: 2)
    let color = active ? Reading.accent : NSColor.labelColor
    color.withAlphaComponent(active ? 0.13 : 0.055).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    if active {
      Reading.accent.setFill()
      let mark = NSMakeRect(rect.minX, rect.midY - 8, 3, 16)
      NSBezierPath(roundedRect: mark, xRadius: 1.5, yRadius: 1.5).fill()
    }
  }
}
