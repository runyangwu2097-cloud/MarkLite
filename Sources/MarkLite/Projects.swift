import AppKit

// Only explicitly added projects persist. Documents opened from Finder don't
// silently add their parent directories to the shared project list.
@MainActor final class Projects {
  static let shared = Projects()
  private let defaults: UserDefaults
  private let key = "MarkLite.ProjectRoots.v1"
  private(set) var urls: [URL]
  private let expandedKey = "MarkLite.ExpandedProjects.v1"
  var expanded: Set<String> { Set(defaults.stringArray(forKey: expandedKey) ?? []) }

  func remember(_ paths: Set<String>) {
    let roots = urls.map { $0.path }
    let saved = paths.filter { path in
      roots.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
    defaults.set(saved.sorted(), forKey: expandedKey)
  }
  private let views = NSHashTable<ProjectSidebar>.weakObjects()

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    urls = (defaults.stringArray(forKey: key) ?? []).map {
      URL(fileURLWithPath: $0, isDirectory: true)
    }
  }

  func attach(_ view: ProjectSidebar) { views.add(view) }
  func detach(_ view: ProjectSidebar) { views.remove(view) }

  func add(_ folders: [URL]) {
    for folder in folders {
      let url = URL(
        fileURLWithPath: folder.standardizedFileURL.resolvingSymlinksInPath().path,
        isDirectory: true)
      if !urls.contains(where: { $0.path == url.path }) { urls.append(url) }
    }
    save()
  }

  func remove(_ folder: URL) {
    urls.removeAll { $0.path == folder.path }
    remember(expanded)
    save()
  }

  private func save() {
    defaults.set(urls.map(\.path), forKey: key)
    for view in views.allObjects { view.projectsChanged() }
  }

  static func create(_ name: String, in directory: URL) throws -> URL {
    var leaf = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !leaf.isEmpty, !leaf.hasPrefix("."), !leaf.contains("/"), !leaf.contains(":"),
      leaf.rangeOfCharacter(from: .controlCharacters) == nil
    else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    if !["md", "markdown"].contains((leaf as NSString).pathExtension.lowercased()) {
      leaf += ".md"
    }
    let file = directory.appendingPathComponent(leaf, isDirectory: false)
    try Data().write(to: file, options: .withoutOverwriting)
    return file
  }
}

// One vnode and one background enumeration per expanded directory, even
// when multiple document tabs display it. The last observer releases it.
@MainActor private final class DirectoryFeed {
  private static let pool = NSMapTable<NSString, DirectoryFeed>.strongToWeakObjects()
  static func shared(_ url: URL) -> DirectoryFeed {
    let key = url.path as NSString
    if let feed = pool.object(forKey: key) { return feed }
    let feed = DirectoryFeed(url)
    pool.setObject(feed, forKey: key)
    return feed
  }

  let url: URL
  private let listeners = NSHashTable<ProjectSidebar>.weakObjects()
  private var signal: FileSignal?
  private var job: DispatchWorkItem?
  private var generation = 0
  private var busy = false
  private(set) var latest: [(URL, Bool)]?

  private init(_ url: URL) {
    self.url = url
    signal = FileSignal(url.path, id: 0) { [weak self] in self?.schedule() }
  }

  func observe(_ sidebar: ProjectSidebar, load: Bool) {
    listeners.add(sidebar)
    if load && !busy && job == nil { start() }
  }

  func schedule() {
    generation &+= 1
    if busy { return }
    job?.cancel()
    let next = DispatchWorkItem { [weak self] in self?.start() }
    job = next
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: next)
  }

  private func start() {
    job = nil
    busy = true
    let url = self.url
    let ticket = generation
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let files = Node.list(url).map { ($0.url, $0.folder) }
      DispatchQueue.main.async {
        guard let self else { return }
        self.busy = false
        if ticket == self.generation {
          self.latest = files
          for sidebar in self.listeners.allObjects {
            sidebar.receive(self, files)
          }
        } else {
          self.schedule()
        }
      }
    }
  }
}

@MainActor final class ProjectSidebar: NSObject, NSMenuDelegate {
  weak var doc: MarkDocument?
  var roots = [Node]()
  var expanded = Set<String>()
  var selectedFolder: URL?
  var restoring = false
  var opening = 0
  var pendingReveal = false
  private var watches = [String: DirectoryFeed]()
  private let controls = NSStackView()
  private let addButton = NSButton()
  private let newButton = NSButton()
  private weak var list: NSScrollView?
  private var folders = [String: [Node]]()

  func install(_ doc: MarkDocument, list: NSScrollView) {
    self.doc = doc
    expanded = Projects.shared.expanded
    self.list = list
    Projects.shared.attach(self)
    controls.isHidden = true
    controls.frame = NSMakeRect(12, 5, doc.side.bounds.width - 24, 30)
    controls.autoresizingMask = [.width, .maxYMargin]
    controls.distribution = .fillEqually
    controls.spacing = 6
    for (button, symbol, action) in [
      (newButton, "doc.badge.plus", #selector(newFile)),
      (addButton, "folder.badge.plus", #selector(addFolder)),
    ] {
      button.isBordered = false
      button.imagePosition = .imageLeading
      button.font = .systemFont(ofSize: 12)
      button.contentTintColor = .secondaryLabelColor
      button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      button.target = self
      button.action = action
      controls.addArrangedSubview(button)
    }
    doc.side.addSubview(controls)
    let menu = NSMenu()
    menu.delegate = self
    doc.tree.menu = menu
    localize()
    updateControls()
  }

  func localize() {
    newButton.title = tr("New", "新建")
    addButton.title = tr("Add", "添加")
    newButton.toolTip = tr("New document in folder (⇧⌘N)", "在文件夹中新建文档 (⇧⌘N)")
    addButton.toolTip = tr("Add project (⇧⌘O)", "添加项目 (⇧⌘O)")
    newButton.setAccessibilityLabel(newButton.toolTip)
    addButton.setAccessibilityLabel(addButton.toolTip)
  }

  func updateControls() {
    guard let list else { return }
    let show = doc?.tabs.selectedSegment == 0
    if controls.isHidden == show {
      let top = list.frame.maxY
      let bottom: CGFloat = show ? 40 : 0
      list.frame = NSMakeRect(0, bottom, list.frame.width, top - bottom)
      controls.isHidden = !show
    }
  }

  func projectsChanged() {
    guard let doc else { return }
    selectedFolder = nil
    if doc.tabs.selectedSegment == 0 && !doc.side.isHidden { doc.reloadSidebar() }
  }

  func prepare() {
    guard let doc else { return }
    let paths = Projects.shared.urls
    let old = roots
    roots = paths.map { url in old.first { $0.url.path == url.path } ?? Node(url, directory: true) }
    if !roots.isEmpty {
      doc.root = nil
      if let file = doc.fileURL, !roots.contains(where: { $0.relativePath(to: file) != nil }) {
        let directory = file.deletingLastPathComponent()
        roots.append(
          old.first { $0.url.path == directory.path } ?? Node(directory, directory: true))
      }
    } else if doc.root == nil, let file = doc.fileURL {
      doc.root = Node(file.deletingLastPathComponent())
    }
  }

  func stop() {
    opening += 1
    watches.removeAll()
    folders.removeAll()
  }

  func watch(_ node: Node) {
    let path = node.url.path
    if folders[path]?.contains(where: { $0 === node }) == true { return }
    folders[path, default: []].append(node)
    let feed = DirectoryFeed.shared(node.url)
    watches[path] = feed
    if !node.loaded, let latest = feed.latest { _ = node.merge(latest) }
    // Revalidate inherited home listings even if the node already has children.
    feed.observe(self, load: feed.latest == nil)
  }

  fileprivate func receive(_ feed: DirectoryFeed, _ files: [(URL, Bool)]) {
    let path = feed.url.path
    guard watches[path] === feed, let nodes = folders[path], let doc else { return }
    var changed = false
    for node in nodes where node.merge(files) { changed = true }
    if changed { doc.reloadSidebar(reveal: false) }
  }

  #if INTEGRATION
    func sharesWatch(with sidebar: ProjectSidebar, at path: String) -> Bool {
      watches[path] != nil && watches[path] === sidebar.watches[path]
    }

  #endif
  func didExpand(_ node: Node) {
    expanded.insert(node.url.path)
    Projects.shared.remember(expanded)
    restoring = true
    restore(node)
    restoring = false
  }

  func restore(_ node: Node) {
    guard let doc, node.folder, expanded.contains(node.url.path) else { return }
    watch(node)
    if !doc.tree.isItemExpanded(node) { doc.tree.expandItem(node) }
    for child in node.listed where child.folder && expanded.contains(child.url.path) {
      restore(child)
    }
  }

  func prune() {
    guard let doc else { return }
    for (path, nodes) in folders {
      let active = nodes.filter { node in
        if node === doc.root || (doc.tree.row(forItem: node) >= 0 && doc.tree.isItemExpanded(node))
        {
          return true
        }
        node.invalidate()
        return false
      }
      if active.count == nodes.count { continue }
      folders[path] = active.isEmpty ? nil : active
      if active.isEmpty { watches[path] = nil }
    }
  }

  @objc func addFolder() { doc?.folder() }
  @objc func newFile() {
    guard let doc, let window = doc.editor.window else { return }
    if selectedFolder == nil && doc.fileURL == nil && Projects.shared.urls.isEmpty {
      doc.folder()
    }
    guard
      let directory = selectedFolder ?? doc.fileURL?.deletingLastPathComponent()
        ?? Projects.shared.urls.first
    else { return }
    let alert = NSAlert()
    alert.messageText = tr("New Markdown document", "新建 Markdown 文档")
    alert.informativeText = directory.path
    let field = NSTextField(frame: NSMakeRect(0, 0, 290, 24))
    field.placeholderString = tr("Document name", "文档名称")
    alert.accessoryView = field
    alert.addButton(withTitle: tr("Create", "创建"))
    alert.addButton(withTitle: tr("Cancel", "取消"))
    alert.window.initialFirstResponder = field
    alert.beginSheetModal(for: window) { [weak doc] response in
      guard response == .alertFirstButtonReturn, let doc else { return }
      do {
        let file = try Projects.create(field.stringValue, in: directory)
        doc.openProjectFile(file)
      } catch { NSApp.presentError(error) }
    }
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    guard let doc, doc.tabs.selectedSegment == 0 else { return }
    let row = doc.tree.clickedRow
    let item = row >= 0 ? doc.tree.item(atRow: row) as? Node : nil
    func add(_ title: String, _ action: Selector) {
      let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      entry.target = self
      entry.representedObject = item
    }
    if item != nil { add(tr("New document here…", "在此新建文档…"), #selector(createHere(_:))) }
    add(tr("Add project…", "添加项目…"), #selector(addFolder))
    if let item, roots.contains(where: { $0 === item }),
      Projects.shared.urls.contains(where: { $0.path == item.url.path })
    {
      add(tr("Remove from projects", "从项目列表移除"), #selector(remove(_:)))
    }
  }

  @objc func createHere(_ sender: NSMenuItem) {
    guard let node = sender.representedObject as? Node else { return }
    let previous = selectedFolder
    selectedFolder = node.folder ? node.url : node.url.deletingLastPathComponent()
    newFile()
    selectedFolder = previous
  }

  @objc func remove(_ sender: NSMenuItem) {
    if let node = sender.representedObject as? Node { Projects.shared.remove(node.url) }
  }
}
