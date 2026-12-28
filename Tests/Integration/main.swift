import AppKit

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.prohibited)
guard let dir = ProcessInfo.processInfo.environment["MARK_TEST_ROOT"] else {
  fail("missing sandbox")
}
let root = URL(fileURLWithPath: dir)
let file = root.appendingPathComponent("test.md")
let source = "# 早晨\r\n\r\n**海边**  \r\n"
let unsaved = "未命名的草稿\n🐚\n"
func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
@MainActor func check() async throws {
  let controller = NSDocumentController.shared
  if CommandLine.arguments.last == "resume" {
    guard
      let recovered = controller.documents.compactMap({ $0 as? MarkDocument }).first(where: {
        $0.editor.string == unsaved
      })
    else { fail("missing draft") }
    require(
      recovered.fileURL == nil && recovered.isDocumentEdited
        && recovered.windowControllers.count == 1)
    let data = try Data(contentsOf: file)
    require(data == Data("EXTERNAL".utf8))
    let journal = recovered.journal.url
    recovered.journal.enqueue(String(repeating: "草稿", count: 250000), name: "old") { _ in }
    recovered.close()
    await wait(0.15)
    require(!FileManager.default.fileExists(atPath: journal.path))
    print("PASS process restart restored untitled text, protected original, removed closed draft")
    exit(0)
  }
  UserDefaults.standard.removeObject(forKey: "MarkLite.ProjectRoots.v1")
  UserDefaults.standard.removeObject(forKey: "ManualSave")
  try await homeChecks()
  try mapChecks()
  try await sidebarChecks()
  try await projectChecks()
  try await idleEditingChecks()
  try await externalChecks()
  try Data(source.utf8).write(to: file, options: .withoutOverwriting)
  let (raw, _) = try await controller.openDocument(withContentsOf: file, display: false)
  guard let d = raw as? MarkDocument else { fail("open failed") }
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  let e = d.editor
  require(e.window?.isVisible == false)
  await wait(0.3)
  e.setSelectedRange(NSMakeRange(4, 0))
  e.toggle()
  e.toggle()
  require(!d.isDocumentEdited && e.string == source)
  e.replace(NSMakeRange(e.content.length, 0), "海")
  let missing = NSMakeRange(NSNotFound, 0)
  for s in ["f", "fe", "feng"] {
    e.setMarkedText(s, selectedRange: NSMakeRange(s.utf16.count, 0), replacementRange: missing)
    require(e.composing)
  }
  await wait(3.4)
  let during = try Data(contentsOf: file)
  require(during == Data(source.utf8))
  require(!FileManager.default.fileExists(atPath: d.journal.url.path))
  e.insertText("风", replacementRange: missing)
  require(!e.composing && e.string == source + "海风")
  print("PASS held composition excluded from disk and checkpoint")
  for _ in 0..<75 {
    if (try? Data(contentsOf: file)) == Data((source + "海风").utf8) && !d.isDocumentEdited { break }
    await wait(0.1)
  }
  let result = try Data(contentsOf: file)
  print(
    "autosave", result.count, d.isDocumentEdited, d.saveFailed, d.saving, d.checkpoint != nil,
    d.editor.window?.attachedSheet != nil)
  fflush(stdout)
  require(result == Data((source + "海风").utf8) && !d.isDocumentEdited)
  print("PASS automatic save, exact CRLF and clean state")
  // A delayed preflight must not save an obsolete version or a newer edit early.
  d.background.async { Thread.sleep(forTimeInterval: 0.25) }
  e.replace(NSMakeRange(0, 0), "a")
  d.saveIfIdle()
  e.replace(NSMakeRange(0, 1), "local")
  await wait(0.6)
  let afterRace = try Data(contentsOf: file)
  require(afterRace == result)
  print("PASS stale preflight cancelled")
  try Data("EXTERNAL".utf8).write(to: file, options: .atomic)
  for _ in 0..<60 where !d.saveFailed { await wait(0.1) }
  let external = try Data(contentsOf: file)
  require(external == Data("EXTERNAL".utf8) && d.saveFailed)
  guard let second = try controller.openUntitledDocumentAndDisplay(false) as? MarkDocument else {
    fail("missing document")
  }
  second.makeWindowControllers()
  require(second.editor.window?.isVisible == false)
  second.editor.insertText(unsaved, replacementRange: NSMakeRange(NSNotFound, 0))
  for _ in 0..<50 where !FileManager.default.fileExists(atPath: second.journal.url.path) {
    await wait(0.1)
  }
  print(
    "checkpoint", second.isDocumentEdited, second.protectionEnabled, second.editor.string.count,
    second.draftFailed, second.checkpoint != nil)
  fflush(stdout)
  let snapshot = try Journal.read(second.journal.url)
  require(snapshot.text == unsaved)
  print("PASS autosave conflict, two hidden documents, checkpoint before abrupt exit")
  fflush(stdout)
  _exit(0)
}
Task { @MainActor in
  await wait(0.5)
  do { try await check() } catch {
    print(error)
    exit(1)
  }
}
app.run()

@MainActor func externalChecks() async throws {
  let u = root.appendingPathComponent("watch.md")
  let pic = root.appendingPathComponent("map.svg")
  let body =
    "# Guide\n\n## Fold\nfirst\n## Read\n" + (1...200).map { "第\($0)行 👏 hello\n" }.joined()
    + "![图](map.svg)\n"
  try Data(body.utf8).write(to: u)
  let svg =
    #"<svg xmlns="http://www.w3.org/2000/svg" width="300" height="160"><rect width="200" height="100" fill="red"/></svg>"#
  try Data(svg.utf8).write(to: pic)
  let (raw, _) = try await NSDocumentController.shared.openDocument(
    withContentsOf: u, display: false)
  let d = raw as! MarkDocument
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  let e = d.editor
  await wait(0.5)
  e.toggleHeading(e.index.outline[1])
  let cursor = e.content.range(of: "第88行")
  e.setSelectedRange(cursor)
  e.scrollRangeToVisible(cursor)
  await wait(0.15)
  func relative() -> CGFloat {
    let lm = e.layoutManager!
    return lm.lineFragmentRect(
      forGlyphAt: lm.glyphIndexForCharacter(at: e.content.range(of: "第88行").location),
      effectiveRange: nil
    ).minY - e.visibleRect.minY
  }
  let gap = relative()
  let next = String(repeating: "新增行\n", count: 10) + body
  try Data(next.utf8).write(to: u, options: .atomic)
  await wait(1)
  print("external", d.external.lastNotice, e.selectedRange(), e.folded, relative(), gap)
  fflush(stdout)
  require(e.string == next && !d.isDocumentEdited && !e.window!.isVisible)
  require(
    e.selectedRange() == e.content.range(of: "第88行") && e.folded.contains(e.index.outline[1].offset)
  )
  require(abs(relative() - gap) < 3, "position")
  try Data((next + "end").utf8).write(to: u)
  await wait(0.8)
  require(e.string == next + "end", "in place")
  _ = e.images.preview(pic) {}
  await wait(0.25)
  require(e.images.cache.object(forKey: pic as NSURL) != nil)
  try Data(svg.replacingOccurrences(of: "red", with: "blue").utf8).write(to: pic, options: .atomic)
  await wait(0.8)
  require(e.images.cache.object(forKey: pic as NSURL) == nil, "stale thumbnail")
  require(d.external.lastNotice == tr("Images updated", "外部图片已更新"), "images")
  d.refreshFromDisk(nil)
  await wait(0.4)
  require(d.external.lastNotice == tr("Up to date", "已刷新，文档为最新版本"))
  try FileManager.default.removeItem(at: u)
  await wait(0.55)
  require(e.string == next + "end")
  try Data(body.utf8).write(to: u, options: .atomic)
  await wait(0.9)
  require(e.string == body && !d.isDocumentEdited)
  d.showPage()
  d.page.edit(at: cursor.location)
  d.page.input?.setSelectedRange(NSMakeRange(0, cursor.length))
  try Data(next.utf8).write(to: u, options: .atomic)
  for _ in 0..<40 where e.string != next { await wait(0.05) }
  require(e.string == next && d.page.input != nil && e.window?.firstResponder === d.page.input)
  require(
    d.page.selection == e.content.range(of: "第88行"), "external refresh lost editing selection")
  d.page.finish()
  d.close()
  print(
    "PASS external atomic save, in-place write, images, manual refresh, deletion, recreation, folds, caret and viewport"
  )
}

@MainActor func idleEditingChecks() async throws {
  let url = root.appendingPathComponent("idle.md")
  try Data("# Heading\n正文内容\n下一段\n".utf8).write(to: url)
  let (raw, _) = try await NSDocumentController.shared.openDocument(
    withContentsOf: url, display: false)
  guard let doc = raw as? MarkDocument else { fail("open idle document") }
  if doc.windowControllers.isEmpty { doc.makeWindowControllers() }
  doc.showPage()
  let page = doc.page
  page.edit(at: 12)
  guard let field = page.input, let window = field.window else { fail("missing input") }
  func held(_ stage: String) {
    require(!window.isVisible && page.input === field && window.firstResponder === field, stage)
    print("PASS idle editing", stage)
    fflush(stdout)
  }
  await wait(3.6)
  held("without typing")
  field.insertText("测试", replacementRange: NSMakeRange(NSNotFound, 0))
  await wait(3.8)
  held("after autosave")
  require((try? Data(contentsOf: url)) == Data(doc.editor.string.utf8))
  field.insertText("\n换行", replacementRange: NSMakeRange(NSNotFound, 0))
  await wait(3.8)
  held("after multiline autosave")
  let caret = page.selection
  require((try? Data(contentsOf: url)) == Data(doc.editor.string.utf8))
  page.schedule()
  await wait(0.2)
  held("after layout")
  require(caret == page.selection)
  field.insertText("继续", replacementRange: NSMakeRange(NSNotFound, 0))
  require(doc.editor.string == "# Heading\n正文测试\n换行继续内容\n下一段\n")
  page.rebuild()
  field.keyDown(
    with: NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
      charactersIgnoringModifiers: "",
      isARepeat: false, keyCode: 53)!)
  require(page.input == nil && page.rows.count == 5 && page.rows[2].range.length == 6)
  doc.close()
}

@MainActor func sidebarChecks() async throws {
  let base = root.appendingPathComponent("Sidebar")
  let folder = base.appendingPathComponent("资料/文档")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let target = folder.appendingPathComponent("指南.md")
  try Data("# Test".utf8).write(to: target)
  try Data().write(to: base.appendingPathComponent("指南.md"))
  for i in 0..<60 {
    try Data().write(to: folder.appendingPathComponent("A\(i).md"))
  }
  let (raw, _) = try await NSDocumentController.shared.openDocument(
    withContentsOf: target, display: false)
  let d = raw as! MarkDocument
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  defer { d.close() }
  let tree = d.tree
  func checkFile(_ url: URL) {
    require(tree.selectedRow >= 0, "missing current file")
    let item = tree.item(atRow: tree.selectedRow) as? Node
    require(item?.url.resolvingSymlinksInPath() == url.resolvingSymlinksInPath(), "wrong file")
    require(tree.rect(ofRow: tree.selectedRow).intersects(tree.visibleRect), "offscreen file")
  }
  d.tabs.selectedSegment = 0
  d.changeTab()
  checkFile(target)
  d.root = Node(base)
  d.changeTab()
  checkFile(target)
  let branch = d.root!.branch(to: target)!
  require(branch.count == 3 && tree.isItemExpanded(branch[1]))
  tree.collapseItem(branch[0])
  d.tabs.selectedSegment = 1
  d.changeTab()
  d.tabs.selectedSegment = 0
  d.changeTab()
  checkFile(target)
  let other = base.appendingPathComponent("指南.md")
  d.fileURL = other
  await wait(0.1)
  checkFile(other)
  d.root = Node(folder)
  d.changeTab()
  require(tree.selectedRow == -1, "unrelated folder selected a namesake")
  require(!d.isDocumentEdited && !d.editor.window!.isVisible)
  print("PASS sidebar current document, nested folders, namesakes and path changes")
}

@MainActor func projectChecks() async throws {
  let fm = FileManager.default
  let base = root.appendingPathComponent("Projects")
  let a = base.appendingPathComponent("A")
  let b = base.appendingPathComponent("B")
  let deep = a.appendingPathComponent("目录/子目录")
  try fm.createDirectory(at: deep, withIntermediateDirectories: true)
  try fm.createDirectory(at: b, withIntermediateDirectories: true)
  let source = try Projects.create("笔记", in: deep)
  let content = (1...450).map { "第\($0)段文字" }.joined(separator: "\n\n")
  try Data(content.utf8).write(to: source)
  for invalid in ["笔记.md", "", "  ", "../escape", ".hidden", "A/B"] {
    require((try? Projects.create(invalid, in: deep)) == nil, invalid)
  }
  require((try? Data(contentsOf: source)) == Data(content.utf8))
  let projects = Projects.shared
  let old = projects.urls
  let previous = UserDefaults.standard.object(forKey: "ManualSave")
  UserDefaults.standard.set(true, forKey: "ManualSave")
  defer {
    projects.remove(a.resolvingSymlinksInPath())
    projects.remove(b.resolvingSymlinksInPath())
    UserDefaults.standard.set(previous, forKey: "ManualSave")
  }
  projects.add([a, b, a])
  require(projects.urls.count == old.count + 2 && Projects().urls == projects.urls)
  let controller = NSDocumentController.shared
  let (raw, _) = try await controller.openDocument(withContentsOf: source, display: false)
  let d = raw as! MarkDocument
  if d.windowControllers.isEmpty { d.makeWindowControllers() }
  defer { d.close() }
  await wait(0.2)
  func selected(_ doc: MarkDocument) -> URL? {
    let tree = doc.tree
    guard tree.selectedRow >= 0 else { return nil }
    return (tree.item(atRow: tree.selectedRow) as? Node)?.url.resolvingSymlinksInPath()
  }
  for _ in 0..<50 where selected(d) == nil { await wait(0.02) }
  require(selected(d) == source.resolvingSymlinksInPath(), "project reveal")
  d.side.layoutSubtreeIfNeeded()
  guard let toolbar = d.side.subviews.compactMap({ $0 as? NSStackView }).first else {
    fail("missing project buttons")
  }
  require(!toolbar.isHidden && toolbar.arrangedSubviews.count == 2)
  require(toolbar.frame.maxY <= d.tree.enclosingScrollView!.frame.minY, "toolbar overlaps tree")
  require(toolbar.arrangedSubviews.allSatisfy { $0.frame.width > 0 })
  let second = d.projects.roots.last!
  d.tree.expandItem(second)
  require(Projects().expanded.contains(second.url.path))
  let new = try Projects.create("笔记", in: b)
  await wait(0.6)
  require(second.children.count == 1, "create notification")
  let moved = b.appendingPathComponent("移动.md")
  try fm.moveItem(at: new, to: moved)
  await wait(0.6)
  require(second.children.first?.url.lastPathComponent == "移动.md", "rename notification")
  try fm.removeItem(at: moved)
  await wait(0.6)
  require(second.children.isEmpty, "delete notification")
  print("PASS project persistence, duplicate protection, create, rename and delete")
  let bulk = b.appendingPathComponent("Bulk")
  try fm.createDirectory(at: bulk, withIntermediateDirectories: false)
  for i in 0..<1000 {
    try Data().write(to: bulk.appendingPathComponent("文档\(i).md"))
  }
  await wait(0.6)
  guard let batch = second.children.first else { fail("missing new folder") }
  let started = Date()
  d.tree.expandItem(batch)
  let latency = -started.timeIntervalSinceNow * 1000
  for _ in 0..<150 where !batch.loaded { await wait(0.02) }
  require(batch.listed.count == 1000 && d.tree.numberOfRows >= 1000, "async enumeration")
  print(
    "PASS 1000 files, expansion callback / populated ms", latency,
    -started.timeIntervalSinceNow * 1000)
  d.tree.collapseItem(batch)
  try fm.removeItem(at: bulk)
  await wait(0.4)
  require(second.children.isEmpty)
  let target = try Projects.create("笔记", in: b)
  for _ in 0..<60 where !second.listed.contains(where: { $0.url.lastPathComponent == target.lastPathComponent }) {
    await wait(0.02)
  }
  guard let clicked = second.listed.first(where: { $0.url.lastPathComponent == target.lastPathComponent }) else {fail("missing target")}
  d.editor.window?.setContentSize(NSSize(width: 1640, height: 1030))
  d.editor.window?.layoutIfNeeded()
  d.showPage()
  await wait(0.3)
  d.page.scroll(NSPoint(x: 0, y: 1600))
  await wait(0.2)
  let y = d.page.visibleRect.minY
  require(y > 500)
  let front = d.editor.window!
  d.tree.selectRowIndexes(IndexSet(integer: d.tree.row(forItem: clicked)), byExtendingSelection: false)
  d.jump()
  require(selected(d) == target.resolvingSymlinksInPath(), "selection jumped back before open")
  await wait(0.6)
  guard let child = controller.document(for: target) as? MarkDocument else { fail("switch failed") }
  defer { child.close() }
  require(selected(child) == target.resolvingSymlinksInPath())
  require(child.projects.sharesWatch(with: d.projects, at: second.url.path))
  require(d.group === child.group && d.group.selected === child && child.editor.window === front)
  require(front.windowController?.document as? MarkDocument === child)
  child.editor.insertText("未保存的内容", replacementRange: NSMakeRange(NSNotFound, 0))
  await wait(0.12)
  require(child.editor.string == "未保存的内容")
  child.openProjectFile(source)
  await wait(0.5)
  require(d.editor.window === front && d.group.selected === d)
  require(abs(d.page.visibleRect.minY - y) < 2, "lost reading position")
  d.openProjectFile(target)
  await wait(0.4)
  require(child.editor.string == "未保存的内容")
  require((try? Journal.read(child.journal.url))?.text == child.editor.string, "missing recovery")
  require(child.undoManager?.canUndo == true, "lost undo history")
  require((try? Data(contentsOf: target)) == Data())
  require(controller.document(for: target) === child)
  for height in [480, 1040, 720, 1000] {
    front.setContentSize(NSSize(width: 1480, height: height))
    for doc in [d,child] {
      d.group.join(doc)
      front.layoutIfNeeded()
      let body = doc.strip.superview!
      require(abs(body.frame.height - doc.split.bounds.height) < 1, "pane height")
      require(abs(doc.strip.frame.maxY - body.bounds.height) < 1, "tab strip displaced")
      let viewport = doc.page.shown ? doc.pageScroll : doc.scroll
      require(abs(viewport.frame.maxY - doc.strip.frame.minY) < 1, "document gap")
      require(selected(doc) == doc.fileURL?.resolvingSymlinksInPath(), "wrong file after tab switch")
    }
  }
  let index = child.tree.selectedRow
  guard let row = child.tree.rowView(atRow: index, makeIfNecessary: true) as? FileRow else {
    fail("missing file row")
  }
  child.tree.deselectAll(nil)
  let frame = row.frame
  row.setHover(true)
  require(row.hovered && row.current && row.frame == frame)
  row.setHover(false)
  require(!row.hovered && row.current && row.frame == frame)
  child.alignFileSelection()
  require(child.tree.selectedRow == index)
  print("PASS persistent file highlight, hover and tab layout across window sizes")
  let width = child.strip.frame.width
  child.strip.setFrameSize(NSSize(width: 156, height: 40))
  child.strip.layoutSubtreeIfNeeded()
  require(child.strip.offset > 0, "active tab scrolled out of view")
  child.strip.setFrameSize(NSSize(width: width, height: 40))
  let extra = MarkDocument()
  controller.addDocument(extra)
  extra.makeWindowControllers()
  child.group.join(extra)
  require(extra.editor.window === front && extra.group.documents.count == 3)
  front.setContentSize(NSSize(width: 1300, height: 620))
  let beforeClose = front.frame
  extra.closeTab()
  require(child.editor.window === front && front.frame == beforeClose, "tab replaced window")
  require(abs(child.strip.frame.maxY - child.split.bounds.height) < 1, "gap after close")
  require(child.group.selected === child && child.group.documents.count == 2)
  require(child.editor.window?.windowController?.document as? MarkDocument === child)
  let background = MarkDocument()
  controller.addDocument(background)
  background.makeWindowControllers()
  child.group.join(background)
  child.group.join(child)
  let track = child.strip.subviews.compactMap { ($0 as? NSScrollView)?.documentView }.first!
  let close = track.subviews.compactMap { $0 as? NSButton }.first { $0.tag == 2 && $0.image != nil }!
  require(!close.isHidden && close.isEnabled)
  close.performClick(nil)
  require(child.group.documents.count == 2 && child.group.selected === child && child.editor.window === front)
  print("PASS closing background tab without switching documents")
  print("PASS tab overflow and adjacent selection after close")
  projects.remove(b.resolvingSymlinksInPath())
  require(fm.fileExists(atPath: target.path) && child.editor.string == "未保存的内容")
  print(
    "PASS same-window document reuse, unsaved text, scroll position and non-destructive removal")
}

@MainActor func mapChecks() throws {
  let d = MarkDocument()
  let original = "# 验收 🧪\r\n正文 **保留**\r\n```md\r\n- 示例\r\n```\r\n- 登录 #P0  \r\n    - 验证码\r\n- 退出\r\n"
  try d.read(from: Data(original.utf8), ofType: "md")
  d.makeWindowControllers()
  d.editor.window?.orderFront(nil)
  d.editor.window?.setContentSize(NSSize(width: 1024, height: 680))
  d.editor.window?.layoutIfNeeded()
  d.toggleMap()
  guard let map = d.mindMap else { fail("missing map") }
  require(map.bounds.width > 300, "initial width \(map.frame) split \(d.split.frame) window \(String(describing:d.editor.window?.frame))")
  require(map.nodes.count == 4 && map.nodes[2].parent == 1)
  map.selected = 1
  map.pass()
  let marked = original.replacingOccurrences(of: "- 登录", with: "- [x] 登录")
  require(d.editor.string == marked)
  map.update(tags: ["#P0", "#回归"])
  let bytes = try d.data(ofType: "md")
  let reopened = MarkDocument()
  try reopened.read(from: bytes, ofType: "md")
  reopened.makeWindowControllers()
  reopened.toggleMap()
  require(reopened.mindMap?.nodes[1].tags == ["#P0", "#回归"])
  require(reopened.mindMap?.nodes[1].state == "[x]")
  reopened.close()
  let png = try map.canvas.png()
  require(NSImage(data: png) != nil)
  require(map.bounds.width > 0 && map.bounds.height > 0, "map frame \(map.frame) host \(String(describing: map.superview?.bounds)) scroll \(d.scroll.frame)")
  if let path = ProcessInfo.processInfo.environment["MAP_CAPTURE"] {
    try png.write(to: URL(fileURLWithPath: path))
  }
  map.pass()
  require(d.editor.string.contains("- [ ] 登录 #P0 #回归"))
  map.move(2, under: 3)
  require(map.nodes.last?.name == "验证码" && map.nodes.last?.parent == 2)
  let cases = "# 回归\n## 登录 #冒烟\n- ❌ 手机 #P0\n- [x] 邮箱 #P1\n- ❌ 密码 #P0\n## 退出\n- 注销 #P1\n"
  map.edit(NSMakeRange(0,d.editor.content.length),cases)
  require(map.run.all.total == 4 && map.run.all.passed == 1 && map.run.all.failed == 2)
  require(map.run.counts[1].total == 3 && map.run.counts[1].failed == 2)
  map.selected = 1
  require(map.branchCases() == [2,3,4])
  map.folded = [0,1]
  map.nextFailure()
  require(map.selected == 2 && map.canvas.boxes[2] != nil)
  map.nextFailure()
  require(map.selected == 4)
  map.nextFailure()
  require(map.selected == 2)
  map.run.tag = "#冒烟"
  map.run.state = "❌"
  map.applyFilters()
  require(map.run.matches == [2,4] && Set(map.canvas.boxes.keys) == [0,1,2,4])
  map.batch(map.run.matches,"🔄")
  require(d.editor.string == cases.replacingOccurrences(of:"❌",with:"🔄"))
  require(map.run.matches.isEmpty && !map.batchButton.isEnabled)
  map.run = TestExecution(state:"[ ]")
  map.applyFilters()
  require(map.run.matches == [6])
  map.run = TestExecution()
  map.applyFilters()
  require(map.run.all.failed == 0 && map.run.all.total == 4)
  print("PASS case filters, branch totals, batch scope, failure navigation")
  d.editor.window?.makeKeyAndOrderFront(nil)
  func typeInline(_ text:String, cancel:Bool = false, tab:Bool = false, keep:Bool = false) {
    guard let field = map.input, let view = field.currentEditor() as? NSTextView else {fail("no inline editor at \(text), field=\(String(describing:map.input)), responder=\(String(describing:map.window?.firstResponder)), frame=\(map.frame), key=\(String(describing:map.window?.isKeyWindow))")}
    view.string = text
    let command = cancel ? #selector(NSResponder.cancelOperation(_:)) : tab ? #selector(NSResponder.insertTab(_:)) : #selector(NSResponder.insertNewline(_:))
    require(map.control(field,textView:view,doCommandBy:command))
    if keep { require(map.input != nil); return }
    if map.input != nil {map.finishInput(cancel:true)}
    require(map.input == nil)
  }
  map.edit(NSMakeRange(0,d.editor.content.length),"# 登录回归测试\r\n- 密码登录 #P0\r\n- ❌ 短信登录 #P1\r\n")
  map.selected = 1
  map.addNote()
  typeInline("使用测试账号登录")
  require(map.nodes[2].auxiliary && map.run.matches == [1,2,3] && map.run.all.total == 2)
  map.rename()
  typeInline("输入有效账号和密码后点击登录，确认跳转到首页，右上角显示当前账号。")
  map.newTag()
  typeInline("回归")
  require(map.nodes[2].tags == ["#回归"] && map.canvas.boxes[2]!.height > 38)
  let saved = d.editor.string
  map.rename()
  typeInline("取消",cancel:true)
  require(saved == d.editor.string)
  map.pass()
  require(map.nodes[2].state == "[x]" && map.run.all.passed == 0)
  map.update(state:"❌")
  require(map.run.failures == [2,3] && map.run.all.failed == 1)
  map.run.tag = "#回归"
  map.applyFilters()
  require(map.run.matches == [2] && map.run.all.total == 0 && map.failureButton.isEnabled)
  map.batch(map.run.matches,"[x]")
  require(map.nodes[2].state == "[x]" && map.run.all.passed == 0)
  map.run = TestExecution()
  map.applyFilters()
  map.selected = 3
  map.addNote()
  typeInline("验证码过期后没有提示")
  map.add(false)
  typeInline("关联缺陷 BUG-1024")
  require(map.run.all.total == 2 && map.run.all.failed == 1)
  map.run.state = "❌"
  map.applyFilters()
  require(Set(map.canvas.boxes.keys) == [0,3,4,5] && map.run.matches == [3])
  map.batch(map.run.matches,"[x]")
  map.run = TestExecution()
  map.applyFilters()
  require(map.run.all.total == 2 && map.run.all.passed == 1 && map.run.matches == [1,2,3,4,5])
  require(map.nodes[4].state.isEmpty && map.nodes[5].auxiliary)
  map.selected = 2
  map.convert(.title)
  require(!map.nodes[2].auxiliary && map.nodes[2].state == "[x]" && map.run.all.total == 3)
  map.convert(.content)
  require(map.run.matches == [1,2,3,4,5])
  let auxData = try d.data(ofType:"md")
  let auxDoc = MarkDocument()
  try auxDoc.read(from:auxData,ofType:"md")
  auxDoc.makeWindowControllers()
  auxDoc.toggleMap()
  require(auxDoc.mindMap?.run.all.total == 2 && auxDoc.mindMap?.nodes[2].state == "[x]" && auxDoc.mindMap?.nodes[2].tags == ["#回归"])
  auxDoc.close()
  if let path = ProcessInfo.processInfo.environment["AUX_CAPTURE"] {
    try map.canvas.png().write(to: URL(fileURLWithPath:path))
  }
  print("PASS inline text, cancel, tags, content status, filters, batch and title-only totals, conversion and reopen")
  let legacy = "# 旧版\r\n- [x] 用例 #P0\r\n    - 内容 <!--marklite:aux-->\r\n    - 旧子用例 #P2\r\n## ❌ 已标记标题\r\n"
  map.edit(NSMakeRange(0,d.editor.content.length),legacy)
  require(map.nodes.map{$0.kind} == [.module,.title,.content,.title,.title])
  require(map.run.all.total == 3 && map.run.all.failed == 1 && map.run.all.passed == 1)
  require((try? d.data(ofType:"md")) == Data(legacy.utf8))
  map.edit(NSMakeRange(0,d.editor.content.length),"")
  map.child()
  typeInline("登录回归",tab:true,keep:true)
  typeInline("密码登录 #P0",tab:true,keep:true)
  typeInline("输入有效账号",tab:true,keep:true)
  typeInline("检查首页",keep:true)
  typeInline("检查用户昵称",keep:true)
  typeInline("",cancel:true)
  require(map.nodes.map{$0.kind} == [.module,.title,.content,.content,.content])
  require(map.nodes.map{$0.parent} == [nil,0,1,2,2])
  map.selected = 1
  map.pass()
  map.add(false)
  typeInline("密码错误 #P1")
  map.update(state:"❌")
  map.selected = 0
  map.addModule()
  typeInline("短信登录")
  map.child()
  typeInline("验证码登录 #P2")
  require(map.nodes[6].module && map.nodes[7].kind == .title)
  require(map.nodes[7].priorities == ["#P2"] && map.run.all.total == 3)
  require(map.run.all.failed == 1 && map.run.all.passed == 1)
  if let path=ProcessInfo.processInfo.environment["MODULE_CAPTURE"] {
    try map.canvas.png().write(to:URL(fileURLWithPath:path))
  }
  map.selected=4
  map.promote()
  require(map.nodes[map.selected].parent == 1 && map.nodes[map.selected].auxiliary)
  map.removeBranch()
  require(map.nodes.count == 7)
  map.selected=0
  map.batch(map.branchCases(),"[ ]")
  require(map.run.all.total == 3 && map.run.all.passed == 0 && map.run.all.failed == 0)
  require(map.nodes.filter{$0.module}.allSatisfy{$0.state.isEmpty})
  map.edit(NSMakeRange(0,d.editor.content.length),"# A\n## 登录\n- 用例 #P0\n    - 状态 <!--marklite:aux-->\n# B\n")
  map.move(1,under:4)
  require(map.nodes.map{$0.kind} == [.module,.module,.module,.title,.content])
  require(map.nodes[2].parent == 1 && map.nodes[3].priorities == ["#P0"])
  let copied = (map.snapshot as NSString).substring(with:map.branchRange(2)!)
  map.place(copied,under:0)
  require(map.run.all.total == 2 && map.nodes[1].module && map.nodes[1].parent == 0)
  let preview = """
  # 登录回归
  - [x] 密码登录 #P0
      - 输入正确的账号和密码 <!--marklite:aux-->
  - ❌ 密码错误 #P1
      - 连续输错三次后，检查是否显示剩余尝试次数与锁定提示 <!--marklite:aux-->
  - 验证码登录 #P2
      - 确认验证码过期时间 <!--marklite:aux-->
  """
  map.edit(NSMakeRange(0, d.editor.content.length), preview)
  let canvas = map.canvas
  require(canvas.boxes[0]!.height >= 76 && canvas.stats(0).contains("33%"))
  require(canvas.boxes[4]!.height > canvas.boxes[2]!.height)
  for (index, level) in [(1,3),(3,2),(5,1)] {
    require(canvas.badges(map.nodes[index], canvas.boxes[index]!).first?.level == level)
  }
  let svg = map.svg()
  require(svg.contains("#eeeeff") && svg.contains("#5a54d4") && svg.contains("P2"))
  require((try? XMLDocument(xmlString:svg,options:[])) != nil)
  if let path = ProcessInfo.processInfo.environment["STYLE_CAPTURE"] {
    map.appearance = NSAppearance(named:.aqua)
    try canvas.png().write(to:URL(fileURLWithPath:path+".png"))
    try svg.write(toFile:path+".svg",atomically:true,encoding:.utf8)
    map.appearance = NSAppearance(named:.darkAqua)
    try canvas.png().write(to:URL(fileURLWithPath:path+"-dark.png"))
  }
  print("PASS module metrics, multiline content, priority bars and SVG")
  print("PASS legacy roles, continuous entry, modules, promotion, delete and reset")
  d.toggleMap()
  d.updateChangeCount(.changeCleared)
  d.close()
  print("PASS mind map status, tags, reopen, branch move")
}

@MainActor func homeChecks() async throws {
  let controller = NSDocumentController.shared
  let project = root.appendingPathComponent("MarkLite",isDirectory:true)
  try FileManager.default.createDirectory(at:project,withIntermediateDirectories:true)
  let path = project.appendingPathComponent("Example 项目文档长文件名显示与排版指南.md")
  try Data("# Welcome".utf8).write(to: path)
  Projects.shared.add([project])
  Projects.shared.remember([project.resolvingSymlinksInPath().path])
  defer { Projects.shared.remove(project.resolvingSymlinksInPath()) }
  let (raw, _) = try await controller.openDocument(withContentsOf:path, display:false)
  let doc = raw as! MarkDocument
  if doc.windowControllers.isEmpty {doc.makeWindowControllers()}
  doc.showWindows()
  let window = doc.editor.window!
  await wait(0.15)
  doc.split.setPosition(312, ofDividerAt: 0)
  await wait(0.1)
  let sidebarWidth = doc.side.frame.width
  let frame = window.frame
  doc.closeTab()
  await wait(0.2)
  require(controller.documents.isEmpty, "placeholder document")
  require(delegate.home?.window === window && window.isVisible && !window.isMiniaturized, "no start page")
  require(window.frame == frame && window.representedURL == nil, "window moved")
  require(window.contentView!.subviews.first!.frame.width == sidebarWidth, "home sidebar jumped \(sidebarWidth) -> \(window.contentView!.subviews.first!.frame.width)")
  window.setContentSize(NSSize(width: 840, height: 540))
  window.layoutIfNeeded()
  window.display()
  let side = window.contentView!.subviews.first as! NavigationPane
  let tree = side.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSOutlineView }.first!
  require(tree.numberOfRows==2 && side.bounds.width>150)
  let fileCell = tree.view(atColumn: 0, row: 1, makeIfNecessary: true) as! NSTableCellView
  require(fileCell.textField?.lineBreakMode == .byTruncatingTail)
  func labelRect(_ outline: NSOutlineView) -> NSRect {
    let cell = outline.view(atColumn: 0, row: 1, makeIfNecessary: true) as! NSTableCellView
    let field = cell.textField!
    let rect = field.convert(field.bounds, to: outline)
    return rect
  }
  let before = labelRect(tree)
  let originalFont = fileCell.textField!.font
  let homeNode = tree.item(atRow: 1) as! Node
  let homeWidth = side.frame.width
  require(tree.selectionHighlightStyle == .none)
  tree.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
  guard let row = tree.rowView(atRow: 1, makeIfNecessary: false) as? FileRow else { fail("missing home file row") }
  require(row.isSelected && row.active)
  let pressed = labelRect(tree)
  print("PASS home selection before opening")
  delegate.home?.chooseFile()
  for _ in 0..<40 where delegate.home != nil {await wait(0.05)}
  guard let reopened = controller.document(for:path) as? MarkDocument else {fail("home open")}
  require(reopened.tree.item(atRow: 1) as? Node === homeNode, "replaced home project listing")
  require(reopened.tree.selectedRow == 1, "missing initial file selection")
  require(reopened.editor.window === window && reopened.editor.string == "# Welcome")
  require(reopened.side.frame.width == homeWidth, "document sidebar jumped \(homeWidth) -> \(reopened.side.frame.width)")
  await wait(0.2)
  window.layoutIfNeeded()
  let after = labelRect(reopened.tree)
  let openedCell = reopened.tree.view(atColumn: 0, row: 1, makeIfNecessary: true) as! NSTableCellView
  require(originalFont == fileCell.textField!.font && originalFont == openedCell.textField!.font)
  require(before.width == pressed.width && abs(before.width - after.width) < 1, "filename width changed")
  require(after.width >= homeWidth - 75, "excessive file row padding")
  reopened.closeTab()
  await wait(0.2)
  delegate.home?.create()
  await wait(0.2)
  guard let blank = controller.documents.first as? MarkDocument else {fail("explicit new")}
  require(blank.editor.window === window && delegate.home == nil && controller.documents.count == 1)
  blank.closeTab()
  await wait(0.2)
  require(controller.documents.isEmpty && delegate.home?.window === window)
  delegate.home?.close()
  require(delegate.home == nil)
  print("PASS last tab to home, no document, same window, reopen and new")
}
