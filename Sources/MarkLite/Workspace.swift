import AppKit
import CryptoKit

class Node: NSObject {
  let url: URL
  let folder: Bool
  init(_ url: URL) {
    self.url = url
    folder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
  }
  lazy var children: [Node] = {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
    return urls.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }.map(Node.init).filter {
      $0.folder || ["md", "markdown", "txt"].contains($0.url.pathExtension.lowercased())
    }
  }()
}
final class Row: NSObject {
  var heading: Heading
  init(_ h: Heading) { heading = h }
}
@objc(MarkDocument)
final class MarkDocument: NSDocument, NSOutlineViewDataSource, NSOutlineViewDelegate,
  NSSplitViewDelegate, NSTextViewDelegate
{
  let external = ExternalChanges()
  @objc func refreshFromDisk(_ sender: Any?) {
    guard fileURL != nil else {
      external.notice(tr("Save the document first", "请先保存文档"))
      return
    }
    external.schedule(manual: true)
  }
  var journal = Journal()
  let background = DispatchQueue(label: "MarkLite.document", qos: .utility)
  var saveTicket: UInt = 0, draftTicket: UInt = 0
  var statsTicket: UInt = 0
  var checkpoint: DispatchWorkItem?
  var autosaveJob: DispatchWorkItem?
  var saving = false, saveFailed = false, draftFailed = false
  var protectionEnabled = false
  var format = FileFormat()
  override var fileURL: URL? {
    didSet {
      editor.images.base = fileURL?.deletingLastPathComponent()
      if page.shown {
        page.resetImages()
        page.schedule()
      }
      editor.needsDisplay = true
      DispatchQueue.main.async { [weak self] in
        if let self, self.protectionEnabled { self.external.start(self) }
      }
    }
  }
  var initial = ""
  let editor = Editor(frame: NSMakeRect(0, 0, 740, 600))
  var session: DocumentSession { editor.session }
  let page = PageView()
  let pageScroll = PageScroll()
  let scroll = NSScrollView()
  let split = NSSplitView()
  let side = NavigationPane()
  let tree = NSOutlineView()
  let status = NSTextField(labelWithString: "")
  let mode = NSSegmentedControl(
    labels: [tr("Live", "排版"), tr("Source", "源码")], trackingMode: .selectOne, target: nil,
    action: nil)
  let tabs = NSSegmentedControl(
    labels: [tr("Files", "文件"), tr("Outline", "大纲")], trackingMode: .selectOne, target: nil,
    action: nil)
  var root: Node?
  var rows = [Row]()
  var sideRatio: CGFloat = 302.5 / 1920
  var sideWidth: CGFloat { max(156, min(380, split.bounds.width * sideRatio)) }
  private weak var sidebarButton: NSButton?
  private weak var refreshButton: NSButton?
  private var counts: (words: Int, characters: Int)?
  private var stats: String {
    guard let counts else { return "" }
    return "\(counts.words) " + tr("words", "字") + "    \(counts.characters) "
      + tr("characters", "字符")
  }

  func refreshLanguage() {
    tabs.setLabel(tr("Files", "文件"), forSegment: 0)
    tabs.setLabel(tr("Outline", "大纲"), forSegment: 1)
    mode.setLabel(tr("Live", "排版"), forSegment: 0)
    mode.setLabel(tr("Source", "源码"), forSegment: 1)
    mode.sizeToFit()
    if let stack = mode.superview as? NSStackView { stack.frame.size = stack.fittingSize }
    sidebarButton?.toolTip = tr("Toggle sidebar", "显示或隐藏侧栏")
    sidebarButton?.setAccessibilityLabel(tr("Sidebar", "侧栏"))
    let label = tr("Refresh document and images (⌘R)", "刷新文档和图片（⌘R）")
    refreshButton?.toolTip = label
    refreshButton?.setAccessibilityLabel(label)
    for case let overlay as ImagePreview in editor.window?.contentView?.subviews ?? [] {
      overlay.refreshLanguage()
    }
    page.needsDisplay = true
    editor.needsDisplay = true
    showStatus()
  }
  var counter: DispatchWorkItem?
  var observer: NSObjectProtocol?
  private var liveScrollObserver: NSObjectProtocol?
  private var followsViewport = false
  private var lastScrollY: CGFloat = 0
  var pendingDigest: SHA256.Digest?
  override func read(from data: Data, ofType typeName: String) throws {
    initial = try format.decode(data)
    if !windowControllers.isEmpty {
      stopProtection()
      page.detach()
      editor.load(initial)
      page.schedule()
      initial = ""
      update()
    }
  }
  override func data(ofType typeName: String) throws -> Data {
    guard !editor.composing else { throw CocoaError(.userCancelled) }
    let bytes = try format.encode(windowControllers.isEmpty ? initial : editor.string)
    pendingDigest = SHA256.hash(data: bytes)
    return bytes
  }
  override func writeSafely(
    to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType
  ) throws {
    if url.standardizedFileURL == fileURL?.standardizedFileURL { try format.check(url) }
    try super.writeSafely(to: url, ofType: typeName, for: operation)
    if operation == .saveOperation || operation == .saveAsOperation {
      format.fingerprint = pendingDigest
      saveFailed = false
      draftFailed = false
      stopProtection()
    }
  }
  override func makeWindowControllers() {
    let w = NSWindow(
      contentRect: NSMakeRect(0, 0, 1080, 740),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    #if MEASURE
      w.isRestorable = false
    #endif
    #if INTEGRATION
      w.alphaValue = 0
      w.isRestorable = false
    #endif
    w.tabbingIdentifier = "MarkLite.Document"
    if NSApp.delegate is App {
      w.tabbingMode = .preferred
      protectionEnabled = true
    }
    w.animationBehavior = .none
    w.minSize = NSMakeSize(610, 420)
    w.center()
    if !CommandLine.arguments.contains("--measure")
      && !CommandLine.arguments.contains("--check-editor")
    {
      w.setFrameAutosaveName("Writing")
    }
    let controller = NSWindowController(window: w)
    addWindowController(controller)
    let bar = NSTitlebarAccessoryViewController()
    mode.target = self
    mode.action = #selector(switchMode)
    mode.selectedSegment = 0
    mode.sizeToFit()
    let button = NSButton(
      image: NSImage(
        systemSymbolName: "sidebar.left", accessibilityDescription: tr("Sidebar", "侧栏"))!,
      target: self, action: #selector(toggleSide))
    button.isBordered = false
    button.toolTip = tr("Toggle sidebar", "显示或隐藏侧栏")
    let label = tr("Refresh document and images (⌘R)", "刷新文档和图片（⌘R）")
    let refresh = NSButton(
      image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: label)!,
      target: self, action: #selector(refreshFromDisk(_:)))
    refresh.isBordered = false
    refresh.toolTip = label
    sidebarButton = button
    refreshButton = refresh
    let stack = NSStackView(views: [button, refresh, mode])
    stack.spacing = 18
    stack.edgeInsets = NSEdgeInsets(top: 1, left: 6, bottom: 1, right: 14)
    stack.frame.size = stack.fittingSize
    bar.view = stack
    bar.layoutAttribute = .right
    w.addTitlebarAccessoryViewController(bar)
    let view = w.contentView!
    split.frame = view.bounds
    split.autoresizingMask = [.width, .height]
    split.isVertical = true
    split.dividerStyle = .thin
    view.addSubview(split)
    side.frame = NSMakeRect(0, 0, 232, 740)
    tabs.frame = NSMakeRect(12, 694, 194, 28)
    tabs.autoresizingMask = [.width, .minYMargin]
    tabs.segmentStyle = .rounded
    tabs.selectedSegment = 1
    tabs.target = self
    tabs.action = #selector(changeTab)
    side.addSubview(tabs)
    let list = NSScrollView(frame: NSMakeRect(0, 0, 218, 678))
    list.autoresizingMask = [.width, .height]
    list.drawsBackground = false
    list.hasVerticalScroller = true
    let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    tree.addTableColumn(col)
    tree.outlineTableColumn = col
    tree.headerView = nil
    tree.backgroundColor = .clear
    tree.rowHeight = 32
    tree.style = .inset
    tree.indentationPerLevel = 12
    tree.delegate = self
    tree.dataSource = self
    tree.target = self
    tree.action = #selector(jump)
    list.documentView = tree
    side.addSubview(list)
    let body = WritingPane(frame: NSMakeRect(0, 0, 847, 740))
    scroll.frame = NSMakeRect(0, 31, 847, 709)
    scroll.autoresizingMask = [.width, .height]
    scroll.hasVerticalScroller = true
    scroll.backgroundColor = Reading.paper
    scroll.documentView = editor
    body.addSubview(scroll)
    status.frame = NSMakeRect(14, 7, 819, 17)
    status.autoresizingMask = [.width]
    status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    status.textColor = .secondaryLabelColor
    status.alignment = .right
    status.lineBreakMode = .byTruncatingHead
    body.addSubview(status)
    split.addSubview(side)
    split.addSubview(body)
    split.delegate = self
    split.adjustSubviews()
    w.layoutIfNeeded()
    split.setPosition(sideWidth, ofDividerAt: 0)
    tabs.frame = NSMakeRect(12, side.bounds.height - 48, side.bounds.width - 24, 28)
    list.frame = NSMakeRect(0, 0, side.bounds.width, side.bounds.height - 64)
    editor.images.observed = { [weak self] url in self?.external.track(url) }
    external.start(self)
    editor.load(initial)
    if fileURL != nil && !initial.isEmpty { editor.leaveMarkup(nil) }
    initial = ""
    if NSApp.delegate is App { page.owner = self }
    editor.page = page
    editor.delegate = self
    undoManager?.levelsOfUndo = 150
    editor.changed = { [weak self] in
      if let self, self.page.shown, !self.page.syncing {
        self.page.detach()
        self.page.schedule()
      }
      self?.update()
      self?.scheduleProtection()
    }
    editor.viewportDidPaint = { [weak self] in
      guard let self else { return }
      let y = self.scroll.contentView.bounds.minY
      guard !self.page.shown, self.editor.outlineTimer == nil else { return }
      if y != self.lastScrollY {
        self.lastScrollY = y
        self.followsViewport = true
      }
      if self.followsViewport { self.markSection(afterLayout: true) }
    }
    liveScrollObserver = NotificationCenter.default.addObserver(
      forName: NSScrollView.willStartLiveScrollNotification, object: scroll, queue: .main
    ) { [weak self] _ in
      self?.editor.stopOutlineScroll()
    }
    scroll.contentView.postsBoundsChangedNotifications = true
    observer = NotificationCenter.default.addObserver(
      forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      guard !self.page.shown else { return }
      self.editor.requestViewportPaint()
      // During momentum scrolling the next event can arrive before the queued
      // paint. Use existing geometry now and reconcile after layout settles.
      if self.editor.outlineTimer == nil, !self.editor.painting,
        self.scroll.contentView.bounds.minY != self.lastScrollY
      {
        self.followsViewport = true
        self.markSection()
      }
    }
    update()
    w.makeFirstResponder(editor)
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.split.setPosition(self.sideWidth, ofDividerAt: 0)
      if !self.page.shown {
        self.editor.scroll(.zero)
        self.editor.refresh()
      }
    }
  }
  override func close() {
    rememberReading()
    page.cancelMotion()
    page.detach()
    page.owner = nil
    external.stop()
    protectionEnabled = false
    statsTicket &+= 1
    stopProtection()
    editor.stopOutlineScroll()
    editor.images.purge()
    counter?.cancel()
    editor.viewportDidPaint = nil
    if let liveScrollObserver { NotificationCenter.default.removeObserver(liveScrollObserver) }
    if let observer { NotificationCenter.default.removeObserver(observer) }
    super.close()
  }
  func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
    guard let body = splitView.subviews.last, body !== side, splitView.bounds.width > 0 else {
      return
    }
    let bounds = splitView.bounds
    if side.isHidden {
      body.frame = bounds
      return
    }
    // Fractional device pixels can make TextKit and the scroll view repeatedly resize each other.
    let scale = splitView.window?.backingScaleFactor ?? 1
    let width = (sideWidth * scale).rounded() / scale
    side.frame = NSMakeRect(0, 0, width, bounds.height)
    let x = width + splitView.dividerThickness
    body.frame = NSMakeRect(x, 0, max(0, bounds.width - x), bounds.height)
  }
  func splitView(
    _ splitView: NSSplitView, constrainSplitPosition proposedPosition: CGFloat,
    ofSubviewAt dividerIndex: Int
  ) -> CGFloat {
    if splitView.bounds.width > 0 && !side.isHidden {
      sideRatio = max(156, min(380, proposedPosition)) / splitView.bounds.width
    }
    return proposedPosition
  }
  func splitView(
    _ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
    ofSubviewAt dividerIndex: Int
  ) -> CGFloat { 156 }
  func splitView(
    _ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
    ofSubviewAt dividerIndex: Int
  ) -> CGFloat { min(380, splitView.bounds.width - 350) }
  @objc func toggleSide() {

    side.isHidden.toggle()
    split.adjustSubviews()
    if !side.isHidden { split.setPosition(sideWidth, ofDividerAt: 0) }
  }
  @objc func switchMode() {
    guard !editor.composing else { return }
    if page.shown { page.fullEditor(page.selection) }
    let position = editor.readingAnchor()
    editor.toggle()
    if !editor.source {
      editor.leaveMarkup(nil)
      showPage(position: position)
    }
    mode.selectedSegment = editor.source ? 1 : 0
    showStatus()
  }
  @objc func changeTab() {
    if tabs.selectedSegment == 0 && root == nil {
      if let url = fileURL {
        root = Node(url.deletingLastPathComponent())
      } else {
        folder()
        return
      }
    }
    tree.reloadData()
    markSection()
  }
  @objc func folder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    if panel.runModal() == .OK, let url = panel.url {
      root = Node(url)
      tabs.selectedSegment = 0
      if side.isHidden { toggleSide() }
    } else if root == nil {
      tabs.selectedSegment = 1
    }
    tree.reloadData()
  }
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    tabs.selectedSegment == 1 ? rows.count : ((item as? Node) ?? root)?.children.count ?? 0
  }
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? Node)?.folder ?? false
  }
  func outlineView(_ outlineView: NSOutlineView, child i: Int, ofItem item: Any?) -> Any {
    if tabs.selectedSegment == 1 {
      if rows.indices.contains(i) { return rows[i] }
    } else if let children = ((item as? Node) ?? root)?.children, children.indices.contains(i) {
      return children[i]
    }
    return NSObject()
  }
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any)
    -> NSView?
  {
    let field = NSTextField(labelWithString: "")
    let cell = NSTableCellView(frame: NSMakeRect(0, 0, 180, 32))
    var inset: CGFloat = 3
    if let node = item as? Node {
      field.stringValue = node.url.lastPathComponent
      field.toolTip = node.url.path
      let icon = NSImageView(frame: NSMakeRect(2, 8, 16, 16))
      icon.image = NSImage(
        systemSymbolName: node.folder ? "folder" : "doc.text", accessibilityDescription: nil)
      icon.contentTintColor = node.folder ? Reading.accent : .secondaryLabelColor
      cell.addSubview(icon)
      cell.imageView = icon
      inset = 25
    } else if let h = (item as? Row)?.heading {
      field.stringValue = h.title.replacingOccurrences(of: "`", with: "").replacingOccurrences(
        of: "**", with: "")
      field.toolTip = h.title
      inset += CGFloat(h.level - 1) * 12
      field.textColor = h.level > 2 ? .secondaryLabelColor : .labelColor
      field.font = .systemFont(
        ofSize: h.level == 1 ? 14 : 13,
        weight: h.level == 1 ? .semibold : (h.level == 2 ? .medium : .regular))
    }
    field.lineBreakMode = .byTruncatingTail
    field.frame = NSMakeRect(inset, 7, 180 - inset, 18)
    field.autoresizingMask = [.width, .minYMargin, .maxYMargin]
    cell.addSubview(field)
    cell.textField = field
    return cell
  }
  @objc func jump() {
    guard tree.selectedRow >= 0 else { return }
    guard tree.selectedRow < tree.numberOfRows else { return }
    let item = tree.item(atRow: tree.selectedRow)
    if item is Row {
      let current = session.index.outline
      guard tree.selectedRow < current.count else { return }
      guard !editor.composing else { return }
      editor.window?.makeFirstResponder(tree)
      followsViewport = false
      if page.shown {
        page.jump(to: current[tree.selectedRow].offset)
        return
      }
      editor.readHeading(at: current[tree.selectedRow].offset)
    } else if let node = item as? Node {
      if node.folder {
        if tree.isItemExpanded(node) { tree.collapseItem(node) } else { tree.expandItem(node) }
      } else {
        NSDocumentController.shared.openDocument(withContentsOf: node.url, display: true) {
          [weak self] doc, _, error in
          if let other = doc as? MarkDocument {
            other.root = self?.root
            other.tabs.selectedSegment = 0
            other.tree.reloadData()
          }
          if let error { NSApp.presentError(error) }
        }
      }
    }
  }
  func markSection(afterLayout: Bool = false) {
    guard tabs.selectedSegment == 1, !editor.composing else { return }
    if page.shown {
      page.moved()
      return
    }
    var caret = editor.selectedRange().location
    if followsViewport, let lm = editor.layoutManager, let tc = editor.textContainer {
      let rect = editor.visibleRect
      // Sample just below the heading landing margin without moving the caret.
      if rect.minY <= 1 {
        caret = 0
      } else if rect.maxY >= editor.bounds.maxY - 1 {
        caret = editor.content.length
      } else {
        let y = max(0, rect.minY + 32 - editor.textContainerOrigin.y)
        let strip = NSMakeRect(0, y, tc.containerSize.width, 1)
        let glyphs =
          afterLayout
          ? lm.glyphRange(forBoundingRect: strip, in: tc)
          : lm.glyphRange(forBoundingRectWithoutAdditionalLayout: strip, in: tc)
        guard glyphs.length > 0, glyphs.location != NSNotFound else { return }
        caret = lm.characterIndexForGlyph(at: glyphs.location)
      }
    }
    markPageSection(caret)
  }
  func markPageSection(_ caret: Int) {
    guard tabs.selectedSegment == 1 else { return }
    var lo = 0
    var hi = rows.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if rows[mid].heading.offset <= caret { lo = mid + 1 } else { hi = mid }
    }
    var row = lo - 1
    while row >= 0
      && editor.hiddenSections.contains(where: {
        NSLocationInRange(rows[row].heading.offset, $0)
      })
    { row -= 1 }
    guard row != tree.selectedRow, row < tree.numberOfRows else { return }
    if row < 0 {
      tree.deselectAll(nil)
      return
    }
    tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    tree.scrollRowToVisible(row)
  }
  func syncOutline() {
    defer { markSection() }
    let outline = session.index.outline
    if rows.count != outline.count {
      rows = outline.map(Row.init)
      if tabs.selectedSegment == 1 { tree.reloadData() }
      return
    }
    for i in rows.indices {
      let old = rows[i].heading
      rows[i].heading = outline[i]
      if tabs.selectedSegment == 1
        && (old.title != outline[i].title || old.level != outline[i].level)
      {
        tree.reloadItem(rows[i])
      }
    }
  }
  func update() {
    if editor.content.length < 6000 || statsTicket == 0 { syncOutline() }
    statsTicket &+= 1
    let ticket = statsTicket
    counter?.cancel()
    let task = DispatchWorkItem { [weak self] in
      guard let self else { return }
      guard self.statsTicket == ticket, !self.editor.composing else { return }
      self.syncOutline()
      let s = self.editor.string
      self.background.async { [weak self] in
        let images = ExternalChanges.references(in: s)
        var words = 0
        var inside = false
        for c in s {
          let han = c.unicodeScalars.first.map { (0x3400...0x9fff).contains($0.value) } ?? false
          let word = !han && (c.isLetter || c.isNumber)
          if han || (word && !inside) { words += 1 }
          inside = word
        }
        let result = (words, s.count)
        DispatchQueue.main.async { [weak self] in
          guard let self, self.statsTicket == ticket else { return }
          self.external.syncReferences(images)
          if ticket == 1 { self.editor.prepareDiagrams(images) }
          self.counts = result
          self.showStatus()
        }
      }
    }
    counter = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: task)
    showStatus()
  }
  func textViewDidChangeSelection(_ notification: Notification) {
    guard !editor.composing else { return }
    if page.shown {
      showStatus()
      return
    }
    editor.focusChanged()
    followsViewport = false
    markSection()
    showStatus()
  }
  override func updateChangeCount(_ change: NSDocument.ChangeType) {
    super.updateChangeCount(change)
    showStatus()
  }
  func showStatus() {
    if draftFailed {
      status.stringValue = tr("Recovery failed – save now", "恢复副本写入失败，请立即保存")
      return
    }
    if saveFailed {
      status.stringValue = tr("Auto-save stopped – check file and Save As", "自动保存已停止，请检查原文件并另存为")
      return
    }
    let p = min(editor.selectedRange().location, editor.content.length)
    let first = editor.content.lineRange(for: NSMakeRange(p, 0)).location
    let line = editor.index.line(at: first)
    let column = editor.content.substring(with: NSMakeRange(first, p - first)).count + 1
    status.stringValue =
      stats + "     \(line):\(column)     " + mode.label(
        forSegment: mode.selectedSegment < 0 ? 0 : mode.selectedSegment)! + "     "
      + (isDocumentEdited
        ? tr("Edited", "已修改") : (fileURL == nil ? tr("Untitled", "未命名") : tr("Saved", "已保存")))
  }
}
