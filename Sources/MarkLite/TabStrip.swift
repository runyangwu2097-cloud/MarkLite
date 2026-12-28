import AppKit

// A shared underline style for sidebar navigation and document tabs.
@MainActor class LineStrip: NSView {
  let line = NSView()
  private var targetFrame = NSRect.zero
  override init(frame: NSRect) {
    super.init(frame: frame)
    line.wantsLayer = true
    line.layer?.cornerRadius = 1
    addSubview(line)
    refreshColors()
  }
  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.separatorColor.setFill()
    NSMakeRect(0, 0, bounds.width, 1 / (window?.backingScaleFactor ?? 2)).fill()
  }

  func refreshColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      line.layer?.backgroundColor = Reading.accent.cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }

  func moveLine(_ rect: NSRect, from start: NSRect? = nil, animate: Bool = false) {
    if rect == targetFrame && start == nil { return }
    targetFrame = rect
    if let start { line.frame = start }
    if animate && !line.frame.isEmpty && window?.isVisible == true
      && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    {
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.18
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        line.animator().frame = rect
      }
    } else {
      line.frame = rect
    }
  }

  func textButton(_ title: String, tag: Int, action: Selector) -> NSButton {
    let b = NSButton(title: title, target: self, action: action)
    b.tag = tag
    b.isBordered = false
    b.setButtonType(.momentaryChange)
    b.font = .systemFont(ofSize: 13, weight: .medium)
    b.lineBreakMode = .byTruncatingTail
    b.setAccessibilityLabel(title)
    return b
  }

  func tint(_ button: NSButton, selected: Bool) {
    button.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .regular)
    button.contentTintColor = selected ? Reading.accent : .secondaryLabelColor
    button.setAccessibilitySelected(selected)
  }
}

final class SidebarTabs: LineStrip {
  weak var owner: MarkDocument?
  private var choices = [NSButton]()
  var selectedSegment = 1 {
    didSet { update(animate: oldValue != selectedSegment) }
  }
  override init(frame: NSRect) {
    super.init(frame: frame)
    for title in [tr("Files", "文件"), tr("Outline", "大纲")] {
      let b = textButton(title, tag: choices.count, action: #selector(pick(_:)))
      choices.append(b)
      addSubview(b)
    }
    update()
  }
  required init?(coder: NSCoder) { fatalError() }
  func setLabel(_ title: String, forSegment index: Int) {
    choices[index].title = title
    choices[index].setAccessibilityLabel(title)
  }
  func label(forSegment index: Int) -> String? { choices[index].title }
  @objc private func pick(_ sender: NSButton) {
    guard selectedSegment != sender.tag else { return }
    selectedSegment = sender.tag
    owner?.changeTab()
  }
  override func layout() {
    super.layout()
    update()
  }
  private func update(animate: Bool = false) {
    let width = floor(bounds.width / 2)
    for button in choices {
      let active = button.tag == selectedSegment
      tint(button, selected: active)
      button.frame = NSMakeRect(CGFloat(button.tag) * width, 2, width, max(0, bounds.height - 2))
      if active {
        moveLine(NSMakeRect(button.frame.minX + 7, 0, max(0, width - 14), 2), animate: animate)
      }
    }
  }
}

@MainActor final class DocumentTabs {
  private struct Entry { weak var doc: MarkDocument? }
  private var entries = [Entry]()
  var documents: [MarkDocument] { entries.compactMap(\.doc) }
  private(set) weak var selected: MarkDocument?

  func attach(_ doc: MarkDocument) {
    entries.append(Entry(doc: doc))
    selected = doc
    doc.strip.owner = doc
    refresh()
  }

  func refresh() { selected?.strip.refresh() }

  private func restoreLayout(_ doc: MarkDocument, from source: MarkDocument, origin: NSPoint?) {
    doc.sideRatio = source.sideRatio
    if !doc.side.isHidden { doc.split.setPosition(doc.sideWidth, ofDividerAt: 0) }
    doc.editor.window?.layoutIfNeeded()
    doc.split.adjustSubviews()
    (doc.strip.superview as? WritingPane)?.layoutDocument()
    doc.alignFileSelection(origin: origin)
  }

  func close(_ doc: MarkDocument) {
    guard let index = entries.firstIndex(where: { $0.doc === doc }) else { return }
    entries.remove(at: index)
    if selected === doc {
      let remaining = documents
      selected = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)]
      if let next = selected {
        if let frame = doc.editor.window?.frame {
          next.editor.window?.setFrame(frame, display: false)
        }
        let origin = doc.tabs.selectedSegment == 0 && !doc.side.isHidden ? doc.tree.visibleRect.origin : nil
        restoreLayout(next, from: doc, origin: origin)
        #if !INTEGRATION
          next.showWindows()
        #endif
      }
    }
    refresh()
  }

  func join(_ doc: MarkDocument) {
    guard let source = selected, source !== doc, !source.editor.composing,
      let front = source.editor.window, let parked = doc.editor.window,
      front.attachedSheet == nil, parked.attachedSheet == nil,
      let first = source.windowControllers.first, let second = doc.windowControllers.first,
      let current = front.contentView, let incoming = parked.contentView
    else { return }
    if doc.group !== self {
      if doc.group.documents.count > 1 || parked.isVisible {
        doc.group.join(doc)
        doc.editor.window?.makeKeyAndOrderFront(nil)
        return
      }
      doc.group = self
      entries.append(Entry(doc: doc))
    }
    source.projects.opening += 1
    source.rememberReading()
    if source.checkpoint != nil {
      source.checkpoint?.cancel()
      source.checkpoint = nil
      source.writeDraft()
    }
    let fileOrigin = source.tabs.selectedSegment == 0 && !source.side.isHidden
      ? source.tree.visibleRect.origin : nil
    let oldLine = source.strip.line.frame
    let oldOffset = source.strip.offset
    // Keep the visible NSWindow (including its Space and full-screen state).
    // Each document retains its controller, views, undo stack and responder.
    source.lastResponder = front.firstResponder as? NSView
    front.makeFirstResponder(nil)
    parked.makeFirstResponder(nil)
    let a = front.titlebarAccessoryViewControllers.first
    let b = parked.titlebarAccessoryViewControllers.first
    if a != nil { front.removeTitlebarAccessoryViewController(at: 0) }
    if b != nil { parked.removeTitlebarAccessoryViewController(at: 0) }
    parked.setFrame(front.frame, display: false)
    front.contentView = nil
    parked.contentView = nil
    first.window = nil
    second.window = nil
    parked.contentView = current
    front.contentView = incoming
    first.window = parked
    second.window = front
    if let a { parked.addTitlebarAccessoryViewController(a) }
    if let b { front.addTitlebarAccessoryViewController(b) }
    selected = doc
    for (controller, document) in [(first, source), (second, doc)] {
      controller.synchronizeWindowTitleWithDocumentName()
      controller.window?.representedURL = document.fileURL
      controller.window?.isDocumentEdited = document.isDocumentEdited
    }
    // Restore the previous tab only after it has left the visible window.
    source.alignFileSelection()
    restoreLayout(doc, from: source, origin: fileOrigin)
    if doc.editor.previewing && !doc.page.shown { doc.showPage(position: doc.rememberedPosition()) }
    let focus = doc.lastResponder
    front.makeFirstResponder(
      focus?.window === front ? focus : (doc.page.shown ? doc.page : doc.editor))
    doc.strip.refresh(from: oldLine, offset: oldOffset)
  }
}

final class DocumentStrip: LineStrip {
  weak var owner: MarkDocument?
  private let scroll = NSScrollView()
  private let track = NSView()
  private let plus = NSButton()
  private var buttons = [NSButton]()
  private var closes = [NSButton]()
  private var dirty = [Bool]()
  private var activeIndex = -1
  private var signature = [String]()
  var offset: CGFloat { scroll.contentView.bounds.minX }

  override init(frame: NSRect) {
    super.init(frame: frame)
    scroll.drawsBackground = false
    scroll.documentView = track
    scroll.automaticallyAdjustsContentInsets = false
    addSubview(scroll)
    line.removeFromSuperview()
    track.addSubview(line)
    plus.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    plus.isBordered = false
    plus.target = self
    plus.action = #selector(newTab)
    plus.contentTintColor = .secondaryLabelColor
    addSubview(plus)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow],
        owner: self, userInfo: nil))
  }
  required init?(coder: NSCoder) { fatalError() }

  func refresh(from oldLine: NSRect? = nil, offset: CGFloat? = nil) {
    guard let owner else { return }
    let docs = owner.group.documents
    let labels = docs.map { doc -> String in
      let title = doc.fileURL?.deletingPathExtension().lastPathComponent ?? doc.displayName ?? ""
      let duplicate = docs.contains {
        $0 !== doc && $0.fileURL?.deletingPathExtension().lastPathComponent == title
      }
      if duplicate, let folder = doc.fileURL?.deletingLastPathComponent().lastPathComponent {
        return folder + " / " + title
      }
      return title
    }
    let key =
      docs.enumerated().map { i, d in
        "\(ObjectIdentifier(d)) \(labels[i]) \(d.isDocumentEdited) \(d.fileURL?.path ?? "")"
      } + [tr("Close", "关闭")]
    guard signature != key || oldLine != nil else { return }
    if signature != key {
      signature = key
      track.subviews.filter { $0 !== line }.forEach { $0.removeFromSuperview() }
      buttons.removeAll()
      closes.removeAll()
      dirty = docs.map(\.isDocumentEdited)
      activeIndex = docs.firstIndex(where: { $0 === owner }) ?? -1
      plus.toolTip = tr("New Tab (⌘T)", "新建标签页 (⌘T)")
      plus.setAccessibilityLabel(plus.toolTip)
      for (index, doc) in docs.enumerated() {
        let button = textButton(labels[index], tag: index, action: #selector(choose(_:)))
        button.toolTip = doc.fileURL?.path ?? doc.displayName
        tint(button, selected: doc === owner)
        buttons.append(button)
        track.addSubview(button)
        let close = textButton("", tag: index, action: #selector(closeTab(_:)))
        close.image = NSImage(
          systemSymbolName: doc.isDocumentEdited ? "circle.fill" : "xmark",
          accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(pointSize: doc.isDocumentEdited ? 7 : 10, weight: .medium))
        close.contentTintColor = doc.isDocumentEdited ? Reading.accent : .secondaryLabelColor
        close.toolTip =
          tr("Close ", "关闭 ") + labels[index]
          + (doc.isDocumentEdited ? tr(" (unsaved)", "（未保存）") : "")
        close.setAccessibilityLabel(close.toolTip)
        closes.append(close)
        track.addSubview(close)
      }
    }
    position(from: oldLine, offset: offset)
  }

  override func layout() {
    super.layout()
    position()
  }

  private func position(from old: NSRect? = nil, offset: CGFloat? = nil) {
    plus.frame = NSMakeRect(bounds.width - 36, 3, 32, 34)
    scroll.frame = NSMakeRect(6, 0, max(0, bounds.width - 44), bounds.height)
    var x: CGFloat = 0
    var active = NSRect.zero
    for (i, b) in buttons.enumerated() {
      let width = min(255, max(70, ceil(b.intrinsicContentSize.width) + 12))
      b.frame = NSMakeRect(x + 6, 2, width, 36)
      closes[i].frame = NSMakeRect(b.frame.maxX, 8, 22, 24)
      if i == activeIndex {
        active = NSMakeRect(x + 7, 0, width + 20, 2)
      }
      x += width + 36
    }
    track.frame = NSMakeRect(0, 0, max(x, scroll.bounds.width), bounds.height)
    let left = min(max(0, x - scroll.bounds.width), max(0, offset ?? self.offset))
    scroll.contentView.scroll(to: NSPoint(x: left, y: 0))
    track.scrollToVisible(active.insetBy(dx: -5, dy: 0))
    updateCloseButtons(window?.mouseLocationOutsideOfEventStream)
    moveLine(active, from: old?.offsetBy(dx: self.offset - left, dy: 0), animate: old != nil)
  }

  override func mouseMoved(with event: NSEvent) { updateCloseButtons(event.locationInWindow) }
  override func mouseEntered(with event: NSEvent) { updateCloseButtons(event.locationInWindow) }
  override func mouseExited(with event: NSEvent) { updateCloseButtons(nil) }

  private func updateCloseButtons(_ point: NSPoint?) {
    let local = point.map { track.convert($0, from: nil) }
    for (i, close) in closes.enumerated() {
      let frame = buttons[i].frame.union(close.frame).insetBy(dx: -5, dy: -2)
      let hovered = local.map { frame.contains($0) } ?? false
      close.isHidden = i != activeIndex && !dirty[i] && !hovered
    }
  }

  @objc private func choose(_ button: NSButton) {
    guard let owner else { return }
    let docs = owner.group.documents
    if docs.indices.contains(button.tag) { owner.group.join(docs[button.tag]) }
  }
  @objc private func closeTab(_ button: NSButton) {
    guard let owner else { return }
    let docs = owner.group.documents
    guard docs.indices.contains(button.tag) else { return }
    let target = docs[button.tag]
    owner.group.join(target)
    if owner.group.selected === target { target.editor.window?.performClose(nil) }
  }
  @objc private func newTab() { (NSApp.delegate as? App)?.newTab() }
}
