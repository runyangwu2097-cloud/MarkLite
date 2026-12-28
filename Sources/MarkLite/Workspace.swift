import AppKit
import CryptoKit

class Node: NSObject {
  let url: URL
  let folder: Bool
  init(_ url: URL, directory: Bool? = nil) {
    self.url = url
    folder =
      directory ?? ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
  }
  // Follow only the current document's ancestors, never scan sibling folders.
  func relativePath(to file: URL) -> [String]? {
    func suffix(_ base: URL, _ target: URL) -> [String]? {
      let parent = base.pathComponents
      let path = target.pathComponents
      guard path.count > parent.count, path.starts(with: parent) else { return nil }
      return Array(path.dropFirst(parent.count))
    }
    return suffix(url.standardizedFileURL, file.standardizedFileURL)
      ?? suffix(url.resolvingSymlinksInPath(), file.resolvingSymlinksInPath())
  }

  func branch(to file: URL, cachedOnly: Bool = false) -> [Node]? {
    guard let parts = relativePath(to: file) else { return nil }
    var branch = [Node]()
    var parent = self
    for part in parts {
      guard parent.folder,
        let child = (cachedOnly ? parent.listed : parent.children).first(where: {
          $0.url.lastPathComponent == part
        })
      else { return nil }
      branch.append(child)
      parent = child
    }
    return parent.folder ? nil : branch
  }

  private var cache: [Node]?
  var loaded: Bool { cache != nil }
  var listed: [Node] { cache ?? [] }
  var children: [Node] {
    if let cache { return cache }
    let initial = Self.list(url)
    cache = initial
    return initial
  }
  func invalidate() {
    cache = nil
  }
  static func list(_ url: URL) -> [Node] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
    return urls.map { entry in
      let directory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
      return Node(
        url.appendingPathComponent(entry.lastPathComponent, isDirectory: directory),
        directory: directory)
    }.filter {
      $0.folder || ["md", "markdown", "txt"].contains($0.url.pathExtension.lowercased())
    }.sorted {
      $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent)
        == .orderedAscending
    }
  }
  func merge(_ fresh: [(URL, Bool)]) -> Bool {
    let old = cache ?? []
    if loaded && old.elementsEqual(fresh, by: { $0.url == $1.0 && $0.folder == $1.1 }) {
      return false
    }
    let known = Dictionary(uniqueKeysWithValues: old.map { ($0.url, $0) })
    cache = fresh.map { url, folder in
      if let existing = known[url], existing.folder == folder { return existing }
      return Node(url, directory: folder)
    }
    return true
  }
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
  var mindMap: MindMap?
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
      // NSDocument reassigns the same URL after an in-place save.
      guard oldValue != fileURL else { return }
      editor.images.base = fileURL?.deletingLastPathComponent()
      if page.shown {
        page.resetImages()
        page.schedule()
      }
      editor.needsDisplay = true
      DispatchQueue.main.async { [weak self] in
        guard let self, self.protectionEnabled else { return }
        self.group.refresh()
        if oldValue != nil || (self.root != nil && self.fileURL != nil) {
          self.documentMoved(from: oldValue)
        }
        self.external.start(self)
      }
    }
  }
  @MainActor private func documentMoved(from oldValue: URL?) {
    if !projects.roots.isEmpty {
      projects.stop()
      projects.roots.removeAll()
      if tabs.selectedSegment == 0 { reloadSidebar() }
    } else if let root {
      // Save As and renames invalidate the cached directory listing.
      if let fileURL, root.relativePath(to: fileURL) == nil,
        let oldValue, root.relativePath(to: oldValue) != nil
      {
        self.root = Node(fileURL.deletingLastPathComponent())
      } else {
        self.root = Node(root.url)
      }
      if tabs.selectedSegment == 0 { reloadSidebar() }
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
  let tree = SidebarTree()
  let status = NSTextField(labelWithString: "")
  let mode = NSSegmentedControl(
    labels: [tr("Live", "排版"), tr("Source", "源码")], trackingMode: .selectOne, target: nil,
    action: nil)
  let tabs = SidebarTabs(frame: .zero)
  let strip = DocumentStrip(frame: .zero)
  var group = DocumentTabs()
  weak var lastResponder: NSView?
  let projects = ProjectSidebar()
  var root: Node?
  private weak var currentFile: Node?
  var rows = [Row]()
  static let defaultSideRatio: CGFloat = 302.5 / 1920
  var sideRatio = MarkDocument.defaultSideRatio
  static func sidebarWidth(in view: NSView, ratio: CGFloat) -> CGFloat {
    let scale = view.window?.backingScaleFactor ?? 1
    let preferred = ratio == defaultSideRatio ? max(236, view.bounds.width * ratio) : view.bounds.width * ratio
    let width = max(156, min(380, view.bounds.width - 350, preferred))
    return (width * scale).rounded() / scale
  }
  var sideWidth: CGFloat { Self.sidebarWidth(in: split, ratio: sideRatio) }
  private weak var sidebarButton: NSButton?
  private weak var refreshButton: NSButton?
  private var counts: (words: Int, characters: Int)?
  private var stats: String {
    guard let counts else { return "" }
    return "\(counts.words) " + tr("words", "字") + "    \(counts.characters) "
      + tr("characters", "字符")
  }

  func refreshLanguage() {
    group.refresh()
    projects.localize()
    tabs.setLabel(tr("Projects", "项目"), forSegment: 0)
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
      w.tabbingMode = .disallowed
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
    let mapButton = NSButton(image: NSImage(systemSymbolName: "point.3.connected.trianglepath.dotted", accessibilityDescription: tr("Mind Map", "思维导图"))!, target: self, action: #selector(toggleMap))
    mapButton.isBordered = false
    mapButton.toolTip = tr("Toggle Mind Map", "切换思维导图")
    let stack = NSStackView(views: [button, refresh, mapButton, mode])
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
    tabs.owner = self
    tabs.selectedSegment = 1
    side.addSubview(tabs)
    let list = NSScrollView(frame: NSMakeRect(0, 0, 218, 678))
    list.autoresizingMask = [.width, .height]
    list.drawsBackground = false
    list.hasVerticalScroller = true
    tree.configureColumn()
    tree.selectionHighlightStyle = .none
    tree.delegate = self
    tree.dataSource = self
    tree.target = self
    tree.action = #selector(jump)
    list.documentView = tree
    tree.sizeLastColumnToFit()
    side.addSubview(list)
    let body = WritingPane(frame: NSMakeRect(0, 0, 847, 740))
    strip.frame = NSMakeRect(0, 700, 847, 40)
    strip.autoresizingMask = [.width, .minYMargin]
    body.addSubview(strip)
    scroll.frame = NSMakeRect(0, 31, 847, 669)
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
    // Finish hidden-window layout before TextKit measures the first table.
    splitView(split, resizeSubviewsWithOldSize: split.bounds.size)
    body.layoutDocument()
    scroll.tile()
    tabs.frame = NSMakeRect(12, side.bounds.height - 40, side.bounds.width - 24, 40)
    list.frame = NSMakeRect(0, 0, side.bounds.width, side.bounds.height - 48)
    group.attach(self)
    projects.install(self, list: list)
    if NSApp.delegate is App && !Projects.shared.urls.isEmpty {
      tabs.selectedSegment = 0
      reloadSidebar()
    }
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
      if abs(self.side.frame.width - self.sideWidth) >= 1 {
        self.split.setPosition(self.sideWidth, ofDividerAt: 0)
      }
      if !self.page.shown {
        self.editor.scroll(.zero)
        self.editor.refresh()
      }
    }
  }
  override func close() {
    group.close(self)
    projects.stop()
    Projects.shared.detach(projects)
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
    let width = sideWidth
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
    if !side.isHidden {
      split.setPosition(sideWidth, ofDividerAt: 0)
      if tabs.selectedSegment == 0 { reloadSidebar() }
    } else {
      projects.stop()
      projects.roots.removeAll()
      root = nil
    }
  }
  @objc func switchMode() {
    if mindMap != nil {
      let requested = mode.selectedSegment
      toggleMap()
      if requested == (editor.source ? 1 : 0) { return }
    }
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
  @objc func changeTab() { reloadSidebar() }

  func reloadSidebar(reveal: Bool = true) {
    let origin = tree.visibleRect.origin
    projects.restoring = true
    defer { projects.restoring = false }
    tree.selectionHighlightStyle = tabs.selectedSegment == 0 ? .none : .regular
    tree.deselectAll(nil)
    projects.updateControls()
    guard tabs.selectedSegment == 0 else {
      projects.stop()
      projects.roots.removeAll()
      root = nil
      currentFile = nil
      tree.reloadData()
      markSection()
      return
    }
    projects.prepare()
    let top = root.map { [$0] } ?? projects.roots
    currentFile = nil
    if let file = fileURL,
      let project = top.filter({ $0.relativePath(to: file) != nil })
        .max(by: { $0.url.path.count < $1.url.path.count })
    {
      if reveal, let parts = project.relativePath(to: file) {
        var folder = project.url
        projects.expanded.insert(folder.path)
        for name in parts.dropLast() {
          folder.appendPathComponent(name, isDirectory: true)
          projects.expanded.insert(folder.path)
        }
        projects.pendingReveal = true
      }
      currentFile = project.branch(to: file, cachedOnly: root == nil)?.last
    }
    tree.reloadData()
    if let root {
      projects.watch(root)
      for node in root.children where node.folder { projects.restore(node) }
    } else {
      for node in projects.roots { projects.restore(node) }
    }
    if currentFile == nil, let file = fileURL {
      currentFile = top.compactMap { $0.branch(to: file, cachedOnly: true)?.last }.first
    }
    projects.prune()
    if !reveal { tree.scroll(origin) }
    guard let currentFile else { return }
    let index = tree.row(forItem: currentFile)
    guard index >= 0 else { return }
    tree.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    if reveal || projects.pendingReveal { tree.scrollRowToVisible(index) }
    projects.pendingReveal = false
  }

  func outlineViewItemDidExpand(_ notification: Notification) {
    guard !projects.restoring, let node = notification.userInfo?["NSObject"] as? Node else {
      return
    }
    projects.didExpand(node)
    if let fileURL, node.relativePath(to: fileURL) != nil {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.tabs.selectedSegment == 0, self.tree.isItemExpanded(node) else {
          return
        }
        self.reloadSidebar(reveal: false)
      }
    }
  }

  func outlineViewItemDidCollapse(_ notification: Notification) {
    guard !projects.restoring, let node = notification.userInfo?["NSObject"] as? Node else {
      return
    }
    projects.pendingReveal = false
    projects.expanded.remove(node.url.path)
    Projects.shared.remember(projects.expanded)
    projects.prune()
  }

  @objc func folder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK, let first = panel.urls.first else { return }
    projects.expanded.insert(first.resolvingSymlinksInPath().path)
    Projects.shared.add(panel.urls)
    Projects.shared.remember(projects.expanded)
    projects.selectedFolder = first
    tabs.selectedSegment = 0
    if side.isHidden { toggleSide() } else { reloadSidebar() }
  }

  private func entries(_ item: Any?) -> [Node] {
    if let node = item as? Node {
      return root == nil ? node.listed : node.children
    }
    return root?.children ?? projects.roots
  }

  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    tabs.selectedSegment == 1 ? rows.count : entries(item).count
  }
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? Node)?.folder ?? false
  }
  func outlineView(_ outlineView: NSOutlineView, child i: Int, ofItem item: Any?) -> Any {
    if tabs.selectedSegment == 1 {
      if rows.indices.contains(i) { return rows[i] }
    } else {
      let children = entries(item)
      if children.indices.contains(i) { return children[i] }
    }
    return NSObject()
  }
  func outlineViewSelectionDidChange(_ notification: Notification) {
    if tree.selectionHighlightStyle == .none { FileRow.sync(tree) }
  }

  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    guard let node = item as? Node else { return nil }
    return FileRow(current: node === currentFile, folder: node.folder)
  }

  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any)
    -> NSView?
  {
    let field = NSTextField(labelWithString: "")
    let cell = NSTableCellView(frame: NSMakeRect(0, 0, 180, 32))
    var inset: CGFloat = 3
    if let node = item as? Node {
      field.stringValue = node.url.lastPathComponent
      if projects.roots.last === node
        && !Projects.shared.urls.contains(where: { $0.path == node.url.path })
      {
        field.stringValue = tr("Current folder", "当前文件夹") + " · " + node.url.lastPathComponent
      }
      field.toolTip = node.url.path
      let icon = NSImageView(frame: NSMakeRect(2, 8, 16, 16))
      icon.image = NSImage(
        systemSymbolName: node.folder ? "folder" : "doc.text", accessibilityDescription: nil)
      if projects.roots.contains(where: { $0 === node }) {
        field.font = .systemFont(ofSize: 13, weight: .semibold)
        icon.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)
      }
      let active = node === currentFile
      icon.contentTintColor = node.folder || active ? Reading.accent : .secondaryLabelColor
      if active {
        field.textColor = Reading.accent
        icon.image = NSImage(
          systemSymbolName: "doc.text.fill",
          accessibilityDescription: tr("Current file", "当前文件"))
      }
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
  func alignFileSelection(origin: NSPoint? = nil) {
    guard tabs.selectedSegment == 0, !side.isHidden, let currentFile else { return }
    let row = tree.row(forItem: currentFile)
    guard row >= 0 else { return }
    if tree.selectedRow != row {
      tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }
    if let origin {
      if tree.visibleRect.origin != origin { tree.scroll(origin) }
      let rect = tree.rect(ofRow: row)
      if rect.minY < tree.visibleRect.minY || rect.maxY > tree.visibleRect.maxY {
        tree.scrollRowToVisible(row)
      }
    }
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
        projects.opening += 1
        projects.selectedFolder = node.url
        if tree.isItemExpanded(node) { tree.collapseItem(node) } else { tree.expandItem(node) }
      } else {
        projects.selectedFolder = nil
        guard node !== currentFile else {
          projects.opening += 1
          return
        }
        openProjectFile(node.url)
      }
    }
  }

  func openProjectFile(_ url: URL) {
    guard !editor.composing else {
      reloadSidebar()
      return
    }
    projects.opening += 1
    let ticket = projects.opening
    Task { @MainActor [weak self] in
      guard let self, let parent = self.editor.window else { return }
      do {
        let (document, existing) = try await NSDocumentController.shared.openDocument(
          withContentsOf: url, display: false)
        guard let other = document as? MarkDocument else { return }
        guard self.projects.opening == ticket, self.protectionEnabled else {
          if !existing && other.windowControllers.isEmpty && !other.isDocumentEdited {
            other.close()
          }
          return
        }
        if other.windowControllers.isEmpty { other.makeWindowControllers() }
        guard let child = other.editor.window, parent !== child else { return }
        other.sideRatio = self.sideRatio
        other.projects.expanded = self.projects.expanded
        other.projects.selectedFolder = nil
        other.tabs.selectedSegment = 0
        if other.side.isHidden { other.toggleSide() } else { other.reloadSidebar() }
        self.group.join(other)

      } catch {
        if self.projects.opening == ticket {
          self.reloadSidebar(reveal: false)
          NSApp.presentError(error)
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
    if let map = mindMap, map.snapshot != editor.string { map.reload() }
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
    let wasEdited = isDocumentEdited
    super.updateChangeCount(change)
    if wasEdited != isDocumentEdited { group.refresh() }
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
