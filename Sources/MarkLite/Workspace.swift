import AppKit
import CryptoKit

func tr(_ en: String, _ zh: String) -> String {
  let lang =
    UserDefaults.standard.string(forKey: "Interface") ?? Locale.preferredLanguages.first ?? "en"
  return lang.hasPrefix("zh") ? zh : en
}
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
      editor.needsDisplay = true
    }
  }
  var initial = ""
  let editor = Editor(frame: NSMakeRect(0, 0, 740, 600))
  let scroll = NSScrollView()
  let split = NSSplitView()
  let side = NSView()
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
  var sideWidth: CGFloat = 218
  var stats = ""
  var counter: DispatchWorkItem?
  var observer: NSObjectProtocol?
  var pendingDigest: SHA256.Digest?
  override func read(from data: Data, ofType typeName: String) throws {
    initial = try format.decode(data)
    if !windowControllers.isEmpty {
      stopProtection()
      editor.load(initial)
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
      contentRect: NSMakeRect(0, 0, 980, 680),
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
    let stack = NSStackView(views: [button, mode])
    stack.spacing = 14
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
    side.frame = NSMakeRect(0, 0, 218, 680)
    tabs.frame = NSMakeRect(12, 694, 194, 28)
    tabs.autoresizingMask = [.width, .minYMargin]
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
    tree.rowHeight = 29
    tree.style = .inset
    tree.indentationPerLevel = 12
    tree.delegate = self
    tree.dataSource = self
    tree.target = self
    tree.action = #selector(jump)
    list.documentView = tree
    side.addSubview(list)
    let body = NSView(frame: NSMakeRect(0, 0, 761, 680))
    scroll.frame = NSMakeRect(0, 31, 761, 649)
    scroll.autoresizingMask = [.width, .height]
    scroll.hasVerticalScroller = true
    scroll.documentView = editor
    body.addSubview(scroll)
    status.frame = NSMakeRect(14, 7, 733, 17)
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
    editor.load(initial)
    initial = ""
    editor.delegate = self
    undoManager?.levelsOfUndo = 150
    editor.changed = { [weak self] in
      self?.update()
      self?.scheduleProtection()
    }
    scroll.contentView.postsBoundsChangedNotifications = true
    observer = NotificationCenter.default.addObserver(
      forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
    ) { [weak self] _ in
      self?.editor.requestViewportPaint()
    }
    update()
    w.makeFirstResponder(editor)
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.split.setPosition(self.sideWidth, ofDividerAt: 0)
      self.editor.scroll(.zero)
      self.editor.refresh()
    }
  }
  override func close() {
    protectionEnabled = false
    statsTicket &+= 1
    stopProtection()
    editor.images.purge()
    counter?.cancel()
    if let observer { NotificationCenter.default.removeObserver(observer) }
    super.close()
  }
  func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
    view !== side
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
    if !side.isHidden { sideWidth = side.frame.width }
    side.isHidden.toggle()
    split.adjustSubviews()
    if !side.isHidden { split.setPosition(sideWidth, ofDividerAt: 0) }
  }
  @objc func switchMode() {
    editor.toggle()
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
    if let node = item as? Node {
      field.stringValue = node.url.lastPathComponent
      field.toolTip = node.url.path
    } else if let h = (item as? Row)?.heading {
      field.stringValue = String(repeating: "  ", count: h.level - 1) + h.title
      field.font = .systemFont(ofSize: 13, weight: h.level == 1 ? .semibold : .regular)
    }
    field.lineBreakMode = .byTruncatingTail
    return field
  }
  @objc func jump() {
    guard tree.selectedRow >= 0 else { return }
    guard tree.selectedRow < tree.numberOfRows else { return }
    let item = tree.item(atRow: tree.selectedRow)
    if item is Row {
      let current = editor.index.outline
      guard tree.selectedRow < current.count else { return }
      let r = NSMakeRange(min(current[tree.selectedRow].offset, editor.content.length), 0)
      editor.setSelectedRange(r)
      editor.scrollRangeToVisible(r)
      editor.window?.makeFirstResponder(editor)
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
  func syncOutline() {
    let outline = editor.index.outline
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
        var words = 0
        var inside = false
        for c in s {
          let han = c.unicodeScalars.first.map { (0x3400...0x9fff).contains($0.value) } ?? false
          let word = !han && (c.isLetter || c.isNumber)
          if han || (word && !inside) { words += 1 }
          inside = word
        }
        let result = "\(words) " + tr("words", "字") + "    \(s.count) " + tr("characters", "字符")
        DispatchQueue.main.async { [weak self] in
          guard let self, self.statsTicket == ticket else { return }
          self.stats = result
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
    editor.focusChanged()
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
