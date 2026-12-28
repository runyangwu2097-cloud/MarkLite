import AppKit

extension MarkDocument {
  func closeTab() {
    guard let window = editor.window, window.attachedSheet == nil, !editor.composing else { return }
    if group.documents.count == 1, let app = NSApp.delegate as? App,
      app.home != nil || app.docs.documents.contains(where: { $0 !== self }) {
      window.performClose(nil)
      return
    }
    mindMap?.finishInput()
    canClose(
      withDelegate: self, shouldClose: #selector(finishTabClose(_:approved:context:)),
      contextInfo: nil)
  }

  @objc private func finishTabClose(
    _ document: NSDocument, approved: Bool, context: UnsafeMutableRawPointer?
  ) {
    guard approved, document === self else { return }
    let tabs = group.documents
    if tabs.count > 1, group.selected === self, let index = tabs.firstIndex(where: { $0 === self }) {
      // Swap the next tab into the visible window before closing the parked controller.
      let next = tabs[index + 1 < tabs.count ? index + 1 : index - 1]
      group.join(next)
      guard group.selected === next else { return }
    }
    guard let app = NSApp.delegate as? App, let controller = windowControllers.first,
      let window = controller.window, group.documents.count == 1, app.home == nil,
      app.docs.documents.allSatisfy({ $0 === self })
    else {
      close()
      return
    }
    let ratio = !side.isHidden && split.bounds.width > 0 ? side.frame.width / split.bounds.width : sideRatio
    window.makeFirstResponder(nil)
    while !window.titlebarAccessoryViewControllers.isEmpty {
      window.removeTitlebarAccessoryViewController(at: 0)
    }
    controller.window = nil
    close()
    app.showHome(in: window, sidebar: ratio)
  }
}

extension App {
  func showHome(in existing: NSWindow? = nil, sidebar: CGFloat = MarkDocument.defaultSideRatio) {
    if let home {
      home.window?.makeKeyAndOrderFront(nil)
      return
    }
    let window =
      existing
      ?? NSWindow(
        contentRect: NSMakeRect(0, 0, 1080, 740),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
        defer: false)
    if existing == nil {
      window.center()
      window.minSize = NSMakeSize(610, 420)
      window.setFrameAutosaveName("Writing")
    }
    window.tabbingMode = .disallowed
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.representedURL = nil
    window.isDocumentEdited = false
    window.title = "MarkLite"
    home = StartWindow(window: window, sidebar: sidebar)
    window.makeKeyAndOrderFront(nil)
  }

  func replaceHome(with doc: MarkDocument) {
    guard let home, let front = home.window, let controller = doc.windowControllers.first,
      let parked = controller.window, parked !== front, !parked.isVisible,
      let view = parked.contentView
    else { return }
    let origin = home.fileOrigin
    home.transferProjects(to: doc)
    let accessories = parked.titlebarAccessoryViewControllers
    for _ in accessories { parked.removeTitlebarAccessoryViewController(at: 0) }
    parked.contentView = nil
    controller.window = nil
    front.delegate = nil
    home.window = nil
    self.home = nil
    doc.sideRatio = home.sidebar
    front.contentView = view
    controller.window = front
    for accessory in accessories { front.addTitlebarAccessoryViewController(accessory) }
    front.isRestorable = parked.isRestorable
    front.representedURL = doc.fileURL
    front.isDocumentEdited = doc.isDocumentEdited
    controller.synchronizeWindowTitleWithDocumentName()
    front.layoutIfNeeded()
    doc.split.setPosition(doc.sideWidth, ofDividerAt: 0)
    doc.splitView(doc.split, resizeSubviewsWithOldSize: doc.split.bounds.size)
    (doc.strip.superview as? WritingPane)?.layoutDocument()
    doc.alignFileSelection(origin: origin)
    front.makeFirstResponder(doc.editor)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag && docs.documents.isEmpty {
      showHome()
      return false
    }
    return true
  }
}

private final class HomeLayout: NSView {
  var ratio = MarkDocument.defaultSideRatio
  override func resizeSubviews(withOldSize oldSize: NSSize) {
    guard subviews.count == 2 else { return }
    let width = MarkDocument.sidebarWidth(in: self, ratio: ratio)
    subviews[0].frame = NSMakeRect(0, 0, width, bounds.height)
    subviews[1].frame = NSMakeRect(width, 0, bounds.width - width, bounds.height)
  }
}

final class StartWindow: NSWindowController, NSWindowDelegate, NSOutlineViewDataSource,
  NSOutlineViewDelegate
{
  private let tree = SidebarTree()
  fileprivate var fileOrigin: NSPoint { tree.visibleRect.origin }
  private var roots = [Node]()
  fileprivate let sidebar: CGFloat
  private var recents = [URL]()
  init(window: NSWindow, sidebar: CGFloat) {
    self.sidebar = sidebar
    super.init(window: window)
    window.delegate = self
    tree.configureColumn()
    tree.selectionHighlightStyle = .none
    tree.dataSource = self
    tree.delegate = self
    tree.target = self
    tree.action = #selector(chooseFile)
    rebuild()
  }
  required init?(coder: NSCoder) { fatalError() }
  func windowWillClose(_ notification: Notification) {
    if let app = NSApp.delegate as? App, app.home === self { app.home = nil }
  }
  func rebuild() {
    guard let window else { return }
    let root = HomeLayout(frame: window.contentView!.bounds)
    root.ratio = sidebar
    window.contentView = root
    let w = MarkDocument.sidebarWidth(in: root, ratio: sidebar)
    let side = NavigationPane(frame: NSMakeRect(0, 0, w, root.bounds.height))
    side.autoresizingMask = [.height]
    root.addSubview(side)
    let tabs = SidebarTabs(frame: NSMakeRect(12, side.bounds.height - 40, w - 24, 40))
    tabs.autoresizingMask = [.width, .minYMargin]
    tabs.showProjectsOnly()
    side.addSubview(tabs)
    let add = NSButton(
      image: NSImage(
        systemSymbolName: "folder.badge.plus", accessibilityDescription: tr("Add Project", "添加项目"))!,
      target: self, action: #selector(addFolder))
    add.isBordered = false
    add.toolTip = tr("Add Project", "添加项目")
    add.title = tr("Add Project", "添加项目")
    add.imagePosition = .imageLeading
    add.contentTintColor = .secondaryLabelColor
    add.font = .systemFont(ofSize: 12)
    let addWidth = min(w - 24, ceil(add.intrinsicContentSize.width) + 8)
    add.frame = NSMakeRect(floor((w - addWidth) / 2), 5, addWidth, 30)
    add.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
    side.addSubview(add)
    let list = NSScrollView(frame: NSMakeRect(0, 40, w, side.bounds.height - 88))
    list.autoresizingMask = [.height, .width]
    list.hasVerticalScroller = true
    list.drawsBackground = false
    list.documentView = tree
    tree.sizeLastColumnToFit()
    side.addSubview(list)
    let page = HomePage(frame: NSMakeRect(w, 0, root.bounds.width - w, root.bounds.height))
    page.autoresizingMask = [.width, .height]
    root.addSubview(page)
    let docs = NSDocumentController.shared
    recents = Array(docs.recentDocumentURLs.prefix(4))
    page.populate(self, recents: recents)
    reloadProjects()
  }
  // Hand off the displayed nodes before the first document frame. Waiting for
  // individual directory feeds would briefly collapse each expanded branch.
  fileprivate func transferProjects(to doc: MarkDocument) {
    guard !roots.isEmpty, doc.tabs.selectedSegment == 0 else { return }
    doc.projects.stop()
    doc.projects.roots = roots
    for index in 0..<tree.numberOfRows {
      guard let node = tree.item(atRow: index) as? Node, node.folder else { continue }
      if tree.isItemExpanded(node) {
        doc.projects.expanded.insert(node.url.path)
      } else {
        doc.projects.expanded.remove(node.url.path)
      }
    }
    doc.reloadSidebar()
  }

  func reloadProjects() {
    roots = Projects.shared.urls.map { Node($0, directory: true) }
    tree.reloadData()
    let expanded = Projects.shared.expanded
    var row = 0
    while row < tree.numberOfRows {
      if let node = tree.item(atRow: row) as? Node, node.folder, expanded.contains(node.url.path) {
        tree.expandItem(node)
      }
      row += 1
    }
  }
  @objc func addFolder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    let projects = Projects.shared
    projects.add(panel.urls)
    projects.remember(projects.expanded.union(panel.urls.map { $0.resolvingSymlinksInPath().path }))
    reloadProjects()
  }
  @objc func create() { NSDocumentController.shared.newDocument(nil) }
  @objc func openFile() { NSDocumentController.shared.openDocument(nil) }
  @objc func recent(_ sender: NSButton) { open(recents[sender.tag]) }
  func open(_ url: URL) {
    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
      if let error { NSApp.presentError(error) }
    }
  }
  @objc func chooseFile() {
    guard tree.selectedRow >= 0, let node = tree.item(atRow: tree.selectedRow) as? Node else {
      return
    }
    if !node.folder {
      open(node.url)
    } else if tree.isItemExpanded(node) {
      tree.collapseItem(node)
    } else {
      tree.expandItem(node)
    }
  }
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    (item as? Node)?.children.count ?? roots.count
  }
  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    ((item as? Node)?.children ?? roots)[index]
  }
  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? Node)?.folder == true
  }
  func outlineViewSelectionDidChange(_ notification: Notification) {
    if tree.selectionHighlightStyle == .none { FileRow.sync(tree) }
  }

  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    guard let node = item as? Node else { return nil }
    return FileRow(current: false, folder: node.folder)
  }
  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any)
    -> NSView?
  {
    guard let node = item as? Node else { return nil }
    let cell = NSTableCellView(frame: NSMakeRect(0, 0, 180, 32))
    let image = NSImageView(frame: NSMakeRect(2, 8, 16, 16))
    image.image = NSImage(
      systemSymbolName: node.folder ? "folder" : "doc.text", accessibilityDescription: nil)
    image.contentTintColor = node.folder ? Reading.accent : .secondaryLabelColor
    cell.addSubview(image)
    let label = NSTextField(labelWithString: node.url.lastPathComponent)
    if roots.contains(where: { $0 === node }) {
      label.font = .systemFont(ofSize: 13, weight: .semibold)
      image.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)
    }
    label.frame = NSMakeRect(25, 7, 155, 18)
    label.lineBreakMode = .byTruncatingTail
    cell.textField = label
    cell.imageView = image
    label.autoresizingMask = [.width]
    cell.addSubview(label)
    cell.toolTip = node.url.path
    return cell
  }
}

private final class HomePage: NSView {
  override var isFlipped: Bool { true }
  let panel = NSView()
  override func draw(_ dirtyRect: NSRect) {
    Reading.paper.setFill()
    bounds.fill()
  }
  override func layout() {
    super.layout()
    let width = min(388, bounds.width - 56)
    panel.frame = NSMakeRect(
      (bounds.width - width) / 2, max(10, (bounds.height - panel.frame.height) * 0.44), width,
      panel.frame.height)
  }
  func populate(_ owner: StartWindow, recents: [URL]) {
    addSubview(panel)
    let width: CGFloat = 388
    panel.frame = NSMakeRect(
      0, 0, width, 156 + (recents.isEmpty ? 0 : 44 + CGFloat(recents.count) * 36))
    var y = panel.frame.height
    func label(_ text: String, _ rect: NSRect, _ size: CGFloat, _ color: NSColor) {
      let field = NSTextField(labelWithString: text)
      field.font = .systemFont(ofSize: size, weight: .semibold)
      field.textColor = color
      field.frame = rect
      panel.addSubview(field)
    }
    y -= 44
    let icon = NSImageView(frame: NSMakeRect(0, y, 44, 44))
    icon.image = NSApp.applicationIconImage
    icon.imageScaling = .scaleProportionallyUpOrDown
    panel.addSubview(icon)
    label("MarkLite", NSMakeRect(54, y + 5, 220, 34), 26, Reading.ink)
    y -= 18
    func row(
      _ title: String, _ symbol: String, _ shortcut: String, _ action: Selector, _ index: Int = -1
    ) {
      y -= 36
      let button = NSButton(
        title: "  " + title,
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!, target: owner,
        action: action)
      button.imagePosition = .imageLeading
      button.isBordered = false
      button.alignment = .left
      button.font = .systemFont(ofSize: 14, weight: index < 0 ? .medium : .regular)
      button.contentTintColor = index < 0 ? Reading.accent : Reading.ink
      button.frame = NSMakeRect(4, y, width - 82, 33)
      button.autoresizingMask = [.width]
      button.tag = index
      button.cell?.lineBreakMode = .byTruncatingMiddle
      if index >= 0 { button.toolTip = recents[index].path }
      panel.addSubview(button)
      let hint = NSTextField(labelWithString: shortcut)
      hint.alignment = .right
      hint.frame = NSMakeRect(width - 78, y + 7, 74, 19)
      hint.autoresizingMask = [.minXMargin]
      hint.textColor = .secondaryLabelColor
      hint.lineBreakMode = .byTruncatingMiddle
      panel.addSubview(hint)
    }
    row(tr("New Document", "新建文档"), "square.and.pencil", "⌘N", #selector(StartWindow.create))
    row(tr("Open File…", "打开文件…"), "doc", "⌘O", #selector(StartWindow.openFile))
    row(tr("Add Project…", "添加项目…"), "folder.badge.plus", "⇧⌘O", #selector(StartWindow.addFolder))
    if !recents.isEmpty {
      y -= 44
      label(tr("Recent Files", "最近打开"), NSMakeRect(3, y, 180, 19), 12, .secondaryLabelColor)
      for (i, url) in recents.enumerated() {
        row(
          url.lastPathComponent, "doc.text", url.deletingLastPathComponent().lastPathComponent,
          #selector(StartWindow.recent(_:)), i)
      }
    }
    needsLayout = true
  }
}
