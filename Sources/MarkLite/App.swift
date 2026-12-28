import AppKit

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  var home: StartWindow?
  let docs = NSDocumentController.shared
  private var checking = false
  private weak var updateItem: NSMenuItem?
  private let launchedInChinese = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
  private var panelNotice: String? {
    guard launchedInChinese != InterfaceLanguage.usesChinese else { return nil }
    return tr("Restart MarkLite to switch system dialogs too", "重启 MarkLite 后，系统对话框也会切换语言")
  }
  private let pressure = DispatchSource.makeMemoryPressureSource(
    eventMask: [.warning, .critical], queue: .main)
  var doc: MarkDocument? {
    (docs.currentDocument ?? NSApp.mainWindow?.windowController?.document
      ?? (docs.documents.count == 1 ? docs.documents.first : nil)) as? MarkDocument
  }
  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
    false
  }
  func applicationWillFinishLaunching(_ notification: Notification) {
    installMenu()
    NotificationCenter.default.addObserver(
      self, selector: #selector(localeChanged(_:)),
      name: NSLocale.currentLocaleDidChangeNotification, object: nil)
  }
  private func installMenu() {
    let main = NSMenu()
    NSApp.mainMenu = main
    func menu(_ name: String) -> NSMenu {
      let item = main.addItem(withTitle: name, action: nil, keyEquivalent: "")
      let m = NSMenu(title: name)
      item.submenu = m
      return m
    }
    var m = menu("MarkLite")
    func add(
      _ title: String, _ key: String, _ action: String, _ flags: NSEvent.ModifierFlags = .command,
      _ tag: Int = 0
    ) {
      let i = m.addItem(
        withTitle: title, action: NSSelectorFromString(action + ":"), keyEquivalent: key)
      i.keyEquivalentModifierMask = flags
      i.tag = tag
      if action == "command" { i.target = self }
    }
    add(tr("About MarkLite", "关于 MarkLite"), "", "orderFrontStandardAboutPanel")
    let check = m.addItem(
      withTitle: updateTitle, action: #selector(checkForUpdates(_:)), keyEquivalent: "")
    check.target = self
    updateItem = check
    let languages = NSMenu(title: tr("Language", "语言"))
    m.addItem(withTitle: languages.title, action: nil, keyEquivalent: "").submenu = languages
    let selected = InterfaceLanguage.selected
    for option in InterfaceLanguage.allCases {
      let item = languages.addItem(
        withTitle: option.label, action: #selector(language(_:)), keyEquivalent: "")
      item.target = self
      item.tag = option.rawValue
      item.state = option == selected ? .on : .off
    }
    if let panelNotice {
      languages.addItem(.separator())
      languages.addItem(withTitle: panelNotice, action: nil, keyEquivalent: "")
    }
    add(tr("Image Folder…", "图片目录…"), "", "command", [], 17)
    add(tr("Auto-save", "自动保存"), "", "command", [], 18)
    m.items.last?.state = MarkDocument.automatic ? .on : .off
    m.addItem(.separator())
    add(tr("Hide", "隐藏"), "h", "hide")
    add(tr("Quit", "退出"), "q", "terminate")
    m = menu(tr("File", "文件"))
    add(tr("New", "新建"), "n", "newDocument")
    add(tr("New Tab", "新建标签页"), "t", "command", .command, 15)
    add(tr("Open…", "打开…"), "o", "openDocument")
    add(tr("Add Project…", "添加项目…"), "o", "command", [.command, .shift], 10)
    add(tr("New Project Document…", "新建项目文档…"), "n", "command", [.command, .shift], 20)
    let recent = NSMenu(title: tr("Open Recent", "最近打开"))
    recent.delegate = self
    m.addItem(withTitle: recent.title, action: nil, keyEquivalent: "").submenu = recent
    add(tr("Refresh from Disk", "从磁盘刷新"), "r", "command", .command, 19)
    add(tr("Close", "关闭"), "w", "command", .command, 23)
    add(tr("Save", "保存"), "s", "saveDocument")
    add(tr("Save As…", "另存为…"), "s", "saveDocumentAs", [.command, .shift])
    m = menu(tr("Edit", "编辑"))
    add(tr("Undo", "撤销"), "z", "undo")
    add(tr("Redo", "重做"), "z", "redo", [.command, .shift])
    for (key, en, zh, act) in [
      ("x", "Cut", "剪切", "cut"), ("c", "Copy", "复制", "copy"), ("v", "Paste", "粘贴", "paste"),
      ("a", "Select All", "全选", "selectAll"),
    ] { add(tr(en, zh), key, act) }
    add(
      tr("Find", "查找"), "f", "performTextFinderAction", .command,
      NSTextFinder.Action.showFindInterface.rawValue)
    add(
      tr("Replace", "替换"), "f", "performTextFinderAction", [.command, .shift],
      NSTextFinder.Action.showReplaceInterface.rawValue)
    m = menu(tr("Format", "格式"))
    for i in 0...6 {
      add(
        i == 0 ? tr("Body", "正文") : tr("Heading ", "标题 ") + String(i), String(i), "command",
        .command, i)
    }
    add(tr("Bold", "粗体"), "b", "command", .command, 7)
    add(tr("Italic", "斜体"), "i", "command", .command, 8)
    add(tr("Link", "链接"), "k", "command", .command, 9)
    add(tr("Toggle Task", "切换任务完成状态"), "d", "command", [.command, .shift], 16)
    m = menu(tr("View", "视图"))
    add(tr("Hide Markdown Markers (Esc)", "隐藏 Markdown 标记（Esc）"), "", "leaveMarkup")
    add(tr("Toggle Section", "折叠或展开当前章节"), "l", "toggleSection", [.command, .option])
    add(tr("Expand All Sections", "展开全部章节"), "l", "expandSections", [.command, .option, .shift])
    add(tr("Toggle Source", "切换源码"), "/", "command", .command, 11)
    add(tr("Sidebar", "侧栏"), "s", "command", [.control, .command], 12)
    add(tr("Larger", "放大"), "+", "command", .command, 13)
    add(tr("Smaller", "缩小"), "-", "command", .command, 14)
    m = menu(tr("Window", "窗口"))
    NSApp.windowsMenu = m
    add(tr("Next Tab", "下一个标签页"), "\t", "command", .control, 21)
    add(tr("Previous Tab", "上一个标签页"), "\t", "command", [.control, .shift], 22)
    add(tr("Minimize", "最小化"), "m", "performMiniaturize")
    add(tr("Zoom", "缩放"), "", "performZoom")
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    for url in docs.recentDocumentURLs {
      let item = menu.addItem(
        withTitle: url.lastPathComponent, action: #selector(openRecent), keyEquivalent: "")
      item.target = self
      item.representedObject = url
      item.toolTip = url.path
    }
  }
  @objc func openRecent(_ sender: NSMenuItem) {
    guard let url = sender.representedObject as? URL else { return }
    docs.openDocument(withContentsOf: url, display: true) { _, _, error in
      if let error { NSApp.presentError(error) }
    }
  }
  @MainActor @objc func language(_ sender: NSMenuItem) {
    guard let choice = InterfaceLanguage(rawValue: sender.tag),
      choice != InterfaceLanguage.selected
    else { return }
    choice.save()
    refreshLanguage()
    doc?.external.notice(panelNotice ?? tr("Language updated", "界面语言已更新"))
  }
  @objc private func localeChanged(_ notification: Notification) {
    if InterfaceLanguage.selected == .system { refreshLanguage() }
  }
  private func refreshLanguage() {
    home?.rebuild()
    installMenu()
    for case let document as MarkDocument in docs.documents {
      document.refreshLanguage()
    }
  }
  @MainActor func newTab() {
    let current = doc
    guard current?.editor.composing != true else { return }
    do {
      guard let other = try docs.openUntitledDocumentAndDisplay(false) as? MarkDocument else { return }
      if other.windowControllers.isEmpty { other.makeWindowControllers() }
      if let current { current.group.join(other) }
      if other.group.selected === other && other.editor.window?.isVisible != true { other.showWindows() }
    } catch { NSApp.presentError(error) }
  }
  @MainActor @objc func command(_ sender: NSMenuItem) {
    if sender.tag == 17 {
      let alert = NSAlert()
      alert.messageText = tr("Image subfolder", "图片子目录")
      alert.informativeText = tr(
        "Letters, numbers, _ or -. Applies to new images.", "可用文字、数字、下划线和短横线。仅影响新图片。")
      let field = NSTextField(string: Images.folder)
      field.frame = NSMakeRect(0, 0, 260, 24)
      alert.accessoryView = field
      alert.addButton(withTitle: tr("Save", "保存"))
      alert.addButton(withTitle: tr("Cancel", "取消"))
      if alert.runModal() == .alertFirstButtonReturn {
        if Images.valid(field.stringValue) {
          UserDefaults.standard.set(field.stringValue, forKey: "AssetFolder")
        } else {
          NSSound.beep()
        }
      }
      return
    }
    if sender.tag == 18 {
      UserDefaults.standard.set(MarkDocument.automatic, forKey: "ManualSave")
      sender.state = MarkDocument.automatic ? .on : .off
      for case let doc as MarkDocument in docs.documents where doc.isDocumentEdited {
        doc.scheduleProtection()
      }
      return
    }
    if sender.tag == 23 {
      if let d = NSApp.keyWindow?.windowController?.document as? MarkDocument {d.closeTab()}
      else {NSApp.keyWindow?.performClose(nil)}
      return
    }
    if sender.tag == 10, let home {home.addFolder();return}
    if sender.tag == 15 { newTab(); return }
    if sender.tag == 10 && doc == nil {showHome();home?.addFolder();return}
    guard let d = doc else { return }
    if let map=d.mindMap, let kind=TopicKind(rawValue:sender.tag) {
      map.convert(kind)
      return
    }
    let e = d.editor
    if d.page.shown && ((0...9).contains(sender.tag) || sender.tag == 16) {
      guard !e.composing else { return }
      d.page.fullEditor(d.page.selection)
    }
    switch sender.tag {
    case 0...9: e.applyFormat(sender.tag)
    case 10: d.folder()
    case 21, 22:
      let items = d.group.documents
      if let i = items.firstIndex(where: { $0 === d }) {
        d.group.join(items[(i + items.count + (sender.tag == 21 ? 1 : -1)) % items.count])
      }
    case 20: d.projects.newFile()
    case 19: d.refreshFromDisk(nil)
    case 11: d.switchMode()
    case 12: d.toggleSide()
    case 16: e.toggleTask(at: e.selectedRange().location)
    default:
      e.size = max(12, min(32, e.size + (sender.tag == 13 ? 1 : -1)))
      e.refresh()
      d.page.schedule()
    }
  }
  func applicationWillTerminate(_ notification: Notification) {
    for case let doc as MarkDocument in docs.documents { doc.rememberReading() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    pressure.setEventHandler { [weak self] in
      for case let d as MarkDocument in self?.docs.documents ?? [] {
        d.editor.images.purge()
        d.page.resetImages()
        d.editor.needsDisplay = true
        if d.tabs.selectedSegment == 1, let root = d.root { d.root = Node(root.url) }

      }
    }
    pressure.resume()
    #if !INTEGRATION && !MEASURE
      NSApp.activate(ignoringOtherApps: true)
    #endif
    #if MEASURE
      Task { await measure() }
    #else
      restoreDrafts()
      if docs.documents.isEmpty && !CommandLine.arguments.contains("--measure") {showHome()}
    #endif
  }
}

extension App {
  private var updateTitle: String {
    checking ? tr("Checking for Updates…", "正在检查更新…") : tr("Check for Updates…", "检查更新…")
  }

  @MainActor @objc func checkForUpdates(_ sender: NSMenuItem) {
    guard !checking,
      let local = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    else { return }
    checking = true
    updateItem?.title = updateTitle
    Task { @MainActor in
      let alert = NSAlert()
      var destination: URL?
      do {
        let remote = try await UpdateCheck.fetch()
        if try UpdateCheck.newer(remote, than: local) {
          alert.messageText = tr("MarkLite \(remote) is available", "发现新版本 MarkLite \(remote)")
          alert.informativeText =
            tr(
              "You have \(local). Download the update from GitHub or quit MarkLite and upgrade with Homebrew.",
              "当前版本为 \(local)。可前往 GitHub 下载，或退出 MarkLite 后使用 Homebrew 升级。")
            + "\n\nbrew upgrade --cask runyangwu2097-cloud/tap/marklite"
          destination = URL(string: UpdateCheck.releases + "/tag/v" + remote)
        } else {
          alert.messageText = tr("No updates available", "暂无可用更新")
          alert.informativeText = tr("Installed version: \(local)", "当前版本为 \(local)")
        }
      } catch {
        alert.messageText = tr("Couldn’t check for updates", "无法检查更新")
        alert.informativeText = tr(
          "Check your connection or view the latest release on GitHub.",
          "请检查网络连接，或前往 GitHub 查看最新版本。")
        destination = UpdateCheck.latest
      }
      checking = false
      updateItem?.title = updateTitle
      if destination != nil {
        alert.addButton(withTitle: tr("View on GitHub", "前往 GitHub"))
        alert.addButton(withTitle: tr("Cancel", "取消"))
      } else {
        alert.addButton(withTitle: tr("OK", "好"))
      }
      if alert.runModal() == .alertFirstButtonReturn, let destination {
        NSWorkspace.shared.open(destination)
      }
    }
  }
}
