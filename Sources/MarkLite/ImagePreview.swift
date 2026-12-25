import AppKit

// This overlay owns its zoom and pan. The text view never becomes the zoom target.
final class ImagePreview: NSView {
  private weak var editor: Editor?
  private weak var previous: NSResponder?
  private let url: URL
  private var request = 0
  private var picture: NSImage?
  private(set) var vector: NSImageRep?
  private var failed = false
  private(set) var zoom: CGFloat = 1
  private var offset = NSPoint.zero
  private let controls = NSStackView()
  private let percent = NSTextField(labelWithString: "100%")
  override var acceptsFirstResponder: Bool { true }
  init(editor: Editor, url: URL, host: NSView) {
    self.editor = editor
    previous = host.window?.firstResponder
    self.url = url
    picture = editor.images.cache.object(forKey: url as NSURL)
    super.init(frame: host.bounds)
    appearance = NSAppearance(named: .darkAqua)
    autoresizingMask = [.width, .height]
    func button(_ symbol: String, _ label: String, _ action: Selector) {
      let b = NSButton(
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: self,
        action: action)
      b.toolTip = label
      b.isBordered = false
      b.contentTintColor = .white
      b.widthAnchor.constraint(equalToConstant: 32).isActive = true
      b.heightAnchor.constraint(equalToConstant: 30).isActive = true
      b.refusesFirstResponder = true
      controls.addArrangedSubview(b)
    }
    button("minus", tr("Zoom out", "缩小"), #selector(smaller))
    percent.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    percent.textColor = .white
    percent.alignment = .center
    percent.widthAnchor.constraint(equalToConstant: 56).isActive = true
    controls.addArrangedSubview(percent)
    button("plus", tr("Zoom in", "放大"), #selector(larger))
    button("arrow.down.right.and.arrow.up.left", tr("Fit to window", "适应窗口"), #selector(fit))
    button("xmark", tr("Close (Esc)", "关闭（Esc）"), #selector(closePreview))
    controls.spacing = 10
    addSubview(controls)
    host.addSubview(self)
    host.window?.makeFirstResponder(self)
    reloadImage()
  }
  func refreshLanguage() {
    let labels = [
      tr("Zoom out", "缩小"), tr("Zoom in", "放大"),
      tr("Fit to window", "适应窗口"), tr("Close (Esc)", "关闭（Esc）"),
    ]
    for (button, label) in zip(controls.arrangedSubviews.compactMap({ $0 as? NSButton }), labels) {
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
    needsDisplay = true
  }
  func reloadImage() {
    request += 1
    let token = request
    let url = self.url
    Images.queue.async { [weak self] in
      guard self != nil else { return }
      let svg = Images.vectorPreview(url)
      let high = svg == nil ? Images.thumbnail(url, pixels: 3584) : nil
      DispatchQueue.main.async { [weak self] in
        guard let self, self.request == token else { return }
        self.vector = svg?.representations.first
        if let svg {
          self.picture = svg
        } else if let high {
          self.picture = NSImage(cgImage: high, size: .zero)
        }
        self.failed = self.picture == nil
        self.needsDisplay = true
      }
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let s = controls.fittingSize
    controls.frame = NSMakeRect(round(bounds.midX - s.width / 2), 14, s.width, s.height)
    clamp()
  }
  private var viewport: NSRect {
    NSMakeRect(18, 56, max(1, bounds.width - 36), max(1, bounds.height - 76))
  }
  private var extent: NSSize {
    guard let s = picture?.size, s.width > 0, s.height > 0 else { return .zero }
    let scale = min(viewport.width / s.width, viewport.height / s.height) * zoom
    return NSMakeSize(s.width * scale, s.height * scale)
  }
  private func clamp() {
    let s = extent
    let x = max(0, (s.width - viewport.width) / 2)
    let y = max(0, (s.height - viewport.height) / 2)
    offset.x = min(x, max(-x, offset.x))
    offset.y = min(y, max(-y, offset.y))
    needsDisplay = true
  }
  private func scale(_ factor: CGFloat, around point: NSPoint) {
    let old = zoom
    zoom = max(1, min(12, zoom * factor))
    let k = zoom / old
    offset.x = offset.x * k + (point.x - viewport.midX) * (1 - k)
    offset.y = offset.y * k + (point.y - viewport.midY) * (1 - k)
    percent.stringValue = "\(Int((zoom*100).rounded()))%"
    clamp()
  }
  @objc func smaller() { scale(0.8, around: NSMakePoint(viewport.midX, viewport.midY)) }
  @objc func larger() { scale(1.25, around: NSMakePoint(viewport.midX, viewport.midY)) }
  @objc func fit() { scale(1 / zoom, around: .zero) }
  @objc func closePreview() {
    let w = window
    removeFromSuperview()
    w?.makeFirstResponder(previous ?? editor)
  }
  override func cancelOperation(_ sender: Any?) { closePreview() }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: closePreview()
    case 24, 69: larger()
    case 27, 78: smaller()
    case 29: fit()
    default: break
    }
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard event.modifierFlags.contains(.command), [24, 69, 27, 78, 29].contains(event.keyCode)
    else { return super.performKeyEquivalent(with: event) }
    keyDown(with: event)
    return true
  }
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    if event.clickCount == 2 {
      if zoom > 1 { fit() } else { scale(2, around: convert(event.locationInWindow, from: nil)) }
    }
  }
  override func mouseDragged(with event: NSEvent) {
    offset.x += event.deltaX
    offset.y -= event.deltaY
    clamp()
  }
  override func magnify(with event: NSEvent) {
    scale(1 + event.magnification, around: convert(event.locationInWindow, from: nil))
  }
  override func scrollWheel(with event: NSEvent) {
    let speed: CGFloat = event.hasPreciseScrollingDeltas ? 0.008 : 0.14
    scale(exp(event.scrollingDeltaY * speed), around: convert(event.locationInWindow, from: nil))
  }
  override func draw(_ dirtyRect: NSRect) {
    NSColor(white: 0.085, alpha: 1).setFill()
    dirtyRect.fill()
    if let picture {
      let s = extent
      viewport.clip()
      let rect = NSMakeRect(
        viewport.midX + offset.x - s.width / 2, viewport.midY + offset.y - s.height / 2, s.width,
        s.height)
      // Draw the validated SVG representation at the current scale, bypassing
      // NSImage's bitmap cache. Only the clipped viewport is visible.
      if let vector, vector.draw(in: rect) { return }
      picture.draw(
        in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: [.interpolation: NSImageInterpolation.high.rawValue])
    } else {
      let message =
        failed ? tr("Image unavailable · Esc", "图片无法读取 · Esc 返回") : tr("Loading…", "正在加载…")
      let style = NSMutableParagraphStyle()
      style.alignment = .center
      (message as NSString).draw(
        in: NSMakeRect(0, bounds.midY, bounds.width, 30),
        withAttributes: [.foregroundColor: NSColor.white, .paragraphStyle: style])
    }
  }
}
