import AppKit

enum TopicKind: Int, CaseIterable {
  case module = 1
  case title, content
  var marker: String {
    switch self {
    case .module: return " <!--marklite:module-->"
    case .title: return " <!--marklite:title-->"
    case .content: return " <!--marklite:aux-->"
    }
  }
  var label: String {
    switch self {
    case .module: return tr("Module", "模块")
    case .title: return tr("Case title", "用例标题")
    case .content: return tr("Case content", "用例内容")
    }
  }
  var child: TopicKind { self == .module ? .title : .content }
}

struct MapTopic {
  let start: Int
  let body: NSRange
  let prefix: String
  let level: Int
  let parent: Int?
  let state: String
  let name: String
  let tags: [String]
  let kind: TopicKind
  let markerLength: Int
  var auxiliary: Bool { kind == .content }
  var module: Bool { kind == .module }
  var priorities: [String] { tags.filter { Self.priorityColors[$0] != nil } }
  static let priorityColors = ["#P0": 0xC83045, "#P1": 0xAE5108, "#P2": 0x275EB5]
  var children = [Int]()
  var heading: Bool { prefix.hasPrefix("#") }
  static let states = ["", "[ ]", "[x]", "❌", "⛔", "🔄", "⚠️", "⭐"]
  static let pattern = try! NSRegularExpression(
    pattern: #"^(#{1,6}|[ \t]*(?:[-+*]|\d+[.)]))[ \t]+(?:(\[[ xX]\]|❌|⛔|🔄|⚠️|⭐)[ \t]+)?(.+?)[ \t]*$"#
  )
  static func parse(_ text: NSString) -> [Self] {
    var nodes = [Self]()
    var stack = [Int]()
    var pos = 0
    var fence = ""
    var comment = false
    while pos < text.length {
      var end = 0
      var next = 0
      text.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: pos, length: 0))
      defer { pos = next }
      let line = text.substring(with: NSRange(location: pos, length: end - pos))
      let clean = line.trimmingCharacters(in: .whitespaces)
      if !fence.isEmpty {
        if clean.hasPrefix(fence) && clean.allSatisfy({ $0 == fence.first! }) { fence = "" }
        continue
      }
      if comment || clean.hasPrefix("<!--") {
        comment = !clean.contains("-->")
        continue
      }
      if clean.hasPrefix("```") || clean.hasPrefix("~~~") {
        fence = String(clean.prefix { $0 == clean.first! })
        continue
      }
      let s = line as NSString
      guard let m = pattern.firstMatch(in: line, range: NSMakeRange(0, s.length)) else { continue }
      let prefix = s.substring(with: m.range(at: 1))
      let level =
        prefix.first == "#"
        ? prefix.count
        : 7 + prefix.prefix { $0.isWhitespace }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
      while let i = stack.last, nodes[i].level >= level { stack.removeLast() }
      let state = m.range(at: 2).location == NSNotFound ? "" : s.substring(with: m.range(at: 2))
      var name = s.substring(with: m.range(at: 3))
      let explicit = TopicKind.allCases.first {
        name.hasSuffix($0.marker) && name.count > $0.marker.count
      }
      let suffix = explicit?.marker ?? ""
      name.removeLast(suffix.count)
      let kind = explicit ?? (prefix.first == "#" && state.isEmpty ? .module : .title)
      var tags = [String]()
      while let space = name.lastIndex(of: " ") {
        let tail = name[name.index(after: space)...]
        guard tail.hasPrefix("#"), tail.count > 1,
          tail.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) })
        else { break }
        tags.insert(String(tail), at: 0)
        name = String(name[..<space])
      }
      let offset = m.range(at: state.isEmpty ? 3 : 2).location
      if let p = stack.last { nodes[p].children.append(nodes.count) }
      nodes.append(
        Self(
          start: pos,
          body: NSMakeRange(
            pos + offset,
            NSMaxRange(m.range(at: 3)) - offset - suffix.utf16.count),
          prefix: prefix, level: level, parent: stack.last, state: state == "[X]" ? "[x]" : state,
          name: name, tags: tags, kind: kind, markerLength: suffix.utf16.count))
      stack.append(nodes.count - 1)
    }
    return nodes
  }
}

extension MarkDocument {
  @objc func toggleMap() {
    if let map = mindMap {
      map.finishInput()
      map.removeFromSuperview()
      mindMap = nil
      editor.window?.makeFirstResponder(editor)
      if !editor.source {
        editor.leaveMarkup(nil)
        showPage(position: editor.readingAnchor())
      }
      return
    }
    guard !editor.composing, let host = scroll.superview else { return }
    if page.shown { page.fullEditor(page.selection) }
    let map = MindMap(frame: NSMakeRect(0, 31, host.bounds.width, max(0, host.bounds.height - 71)))
    mindMap = map
    map.autoresizingMask = [.width, .height]
    host.addSubview(map)
    map.attach(editor)
  }
}

final class MindMap: NSView {
  weak var editor: Editor?
  var continuing = false
  var input: NSTextField?
  var inputAction: ((String) -> Void)?
  let viewport = NSScrollView()
  let canvas = MapCanvas()
  let progress = NSTextField(labelWithString: "")
  var run = TestExecution()
  let filterButton = NSButton(), batchButton = NSButton(), failureButton = NSButton()
  var nodes = [MapTopic]()
  var selected = 0
  var folded = Set<Int>()
  var snapshot = ""
  var titles: [String] {
    [
      tr("Clear", "清除状态"), tr("Pending", "待测试"), tr("Passed", "通过"), tr("Failed", "失败"),
      tr("Blocked", "阻塞"), tr("Retest", "待复测"), tr("Warning", "风险"), tr("Important", "重要"),
    ]
  }
  func attach(_ e: Editor) {
    editor = e
    wantsLayer = true
    layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    viewport.frame = NSMakeRect(0, 0, bounds.width, bounds.height - 76)
    viewport.autoresizingMask = [.width, .height]
    viewport.hasVerticalScroller = true
    viewport.hasHorizontalScroller = true
    viewport.allowsMagnification = true
    viewport.minMagnification = 0.2
    viewport.maxMagnification = 3
    viewport.backgroundColor = Reading.paper
    canvas.map = self
    viewport.documentView = canvas
    addSubview(viewport)
    let bar = NSView(frame: NSMakeRect(10, bounds.height - 36, bounds.width - 20, 32))
    var x: CGFloat = 0
    func button(_ icon: String, _ title: String, _ action: Selector) {
      let b = NSButton(
        image: NSImage(systemSymbolName: icon, accessibilityDescription: title)!, target: self,
        action: action)
      b.toolTip = title
      b.bezelStyle = .texturedRounded
      b.frame = NSMakeRect(x, 2, 34, 28)
      bar.addSubview(b)
      x += 39
    }
    button("plus", tr("Child (Tab)", "子节点 (Tab)"), #selector(child))
    button("folder.badge.plus", tr("Add module (⌥Tab)", "添加模块 (⌥Tab)"), #selector(addModule))
    button("checkmark.circle", tr("Passed (Space)", "通过 (空格)"), #selector(pass))
    button("tag", tr("Status and tags", "状态和标签"), #selector(menuForNode(_:)))
    button("minus.magnifyingglass", tr("Zoom out", "缩小"), #selector(smaller))
    button("plus.magnifyingglass", tr("Zoom in", "放大"), #selector(larger))
    button("square.and.arrow.up", tr("Export", "导出"), #selector(exportMap))
    progress.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    progress.textColor = .secondaryLabelColor
    progress.frame = NSMakeRect(x, 7, max(0, bar.bounds.width - x - 6), 18)
    progress.autoresizingMask = [.width]
    progress.alignment = .right
    bar.addSubview(progress)
    bar.autoresizingMask = [.width, .minYMargin]
    addSubview(bar)
    installExecutionBar()
    reload()
    window?.makeFirstResponder(canvas)
  }
  func reload() {
    guard let e = editor else { return }
    if snapshot != e.string {
      finishInput(cancel: true)
      canvas.drag = nil
      canvas.target = nil
    }
    snapshot = e.string
    nodes = MapTopic.parse(snapshot as NSString)
    selected = min(selected, max(0, nodes.count - 1))
    refreshExecution()
  }
  func edit(_ range: NSRange, _ value: String) {
    guard let e = editor, e.string == snapshot, !e.composing else {
      reload()
      return
    }
    e.expandSections(nil)
    e.breakUndoCoalescing()
    e.replace(range, value)
    e.breakUndoCoalescing()
    if snapshot != e.string { reload() }
    canvas.reveal()
    window?.makeFirstResponder(canvas)
  }
  func update(state: String? = nil, name: String? = nil, tags: [String]? = nil) {
    guard nodes.indices.contains(selected) else { return }
    let n = nodes[selected]
    guard state == nil || !n.module else { return }
    let value = ([state ?? n.state, name ?? n.name] + (tags ?? n.tags)).filter { !$0.isEmpty }
      .joined(separator: " ")
    let keepTitle = n.heading && n.kind == .title && n.markerLength == 0 && state == ""
    edit(n.body, value + (keepTitle ? TopicKind.title.marker : ""))
  }
  @objc func pass() {
    guard canvas.boxes[selected] != nil else { return }
    if nodes[selected].module { return }
    update(state: nodes[selected].state == "[x]" ? "[ ]" : "[x]")
  }
  @objc func smaller() { viewport.magnification = max(0.2, viewport.magnification / 1.2) }
  @objc func larger() { viewport.magnification = min(3, viewport.magnification * 1.2) }
  @objc func menuForNode(_ sender: NSView) {
    guard canvas.boxes[selected] != nil else { return }
    let m = NSMenu()
    let n = nodes[selected]
    for kind in TopicKind.allCases {
      let item = m.addItem(
        withTitle: tr("Add ", "添加") + kind.label, action: #selector(addKind(_:)), keyEquivalent: "")
      item.target = self
      item.tag = kind.rawValue
    }
    m.addItem(.separator())
    for kind in TopicKind.allCases where kind != n.kind {
      let item = m.addItem(
        withTitle: tr("Convert to ", "转为") + kind.label + "   ⌘" + String(kind.rawValue),
        action: #selector(convertKind(_:)), keyEquivalent: "")
      item.target = self
      item.tag = kind.rawValue
    }
    m.addItem(.separator())
    for (i, t) in titles.enumerated() where !n.module {
      let item = m.addItem(
        withTitle: MapTopic.states[i] + "  " + t, action: #selector(status(_:)), keyEquivalent: "")
      item.target = self
      item.tag = i
      item.state = n.state == MapTopic.states[i] ? .on : .off
    }
    m.addItem(.separator())
    let cases = branchCases()
    if !cases.isEmpty {
      let group = m.addItem(
        withTitle: tr("Mark branch", "批量标记本分支") + " (\(cases.count))", action: nil,
        keyEquivalent: "")
      group.submenu = statusMenu(cases)
      m.addItem(.separator())
    }
    let tags = Set(nodes.flatMap { $0.tags }).union(["#P0", "#P1", "#P2"])
    for tag in tags.sorted() {
      let item = m.addItem(withTitle: tag, action: #selector(tag(_:)), keyEquivalent: "")
      item.target = self
      item.state = n.tags.contains(tag) ? .on : .off
    }
    m.addItem(withTitle: tr("New tag…", "新建标签…"), action: #selector(newTag), keyEquivalent: "")
      .target = self
    m.addItem(withTitle: tr("Rename…", "重命名…"), action: #selector(rename), keyEquivalent: "")
      .target = self
    m.popUp(
      positioning: nil,
      at: sender === canvas
        ? canvas.convert(window!.mouseLocationOutsideOfEventStream, from: nil) : .zero, in: sender)
  }
  @objc func status(_ sender: NSMenuItem) { update(state: MapTopic.states[sender.tag]) }
  @objc func tag(_ sender: NSMenuItem) {
    var tags = nodes[selected].tags
    if MapTopic.priorityColors[sender.title] != nil && !tags.contains(sender.title) {
      tags.removeAll { MapTopic.priorityColors[$0] != nil }
    }
    update(
      tags: tags.contains(sender.title) ? tags.filter { $0 != sender.title } : tags + [sender.title]
    )
  }
  @objc func addKind(_ item: NSMenuItem) { add(true, kind: TopicKind(rawValue: item.tag)) }
  @objc func convertKind(_ item: NSMenuItem) {
    if let kind = TopicKind(rawValue: item.tag) { convert(kind) }
  }
  func convert(_ kind: TopicKind) {
    guard canvas.boxes[selected] != nil, input == nil else { return }
    let n = nodes[selected]
    guard kind != n.kind else { return }
    edit(NSMakeRange(NSMaxRange(n.body), n.markerLength), kind.marker)
  }
  @objc func newTag() {
    beginInput(tr("Tag", "标签")) { [weak self] text in
      guard let self else { return }
      let t = text.hasPrefix("#") ? String(text.dropFirst()) : text
      guard !t.isEmpty, t.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }) else {
        NSSound.beep()
        return
      }
      let old = self.nodes[self.selected].tags
      if !old.contains("#" + t) { self.update(tags: old + ["#" + t]) }
    }
  }
  @objc func rename() {
    guard nodes.indices.contains(selected) else { return }
    beginInput(tr("Edit node", "编辑节点"), initial: nodes[selected].name) { [weak self] text in
      self?.update(name: text)
    }
  }
  @objc func child() { add(true) }
  @objc func addNote() { add(true, kind: .content) }
  @objc func addModule() { add(true, kind: .module) }
  func add(_ child: Bool, kind requested: TopicKind? = nil) {
    guard !run.filtering || canvas.boxes[selected] != nil else {
      NSSound.beep()
      return
    }
    let kind: TopicKind =
      nodes.isEmpty
      ? .module : requested ?? (child ? nodes[selected].kind.child : nodes[selected].kind)
    beginInput(kind.label, child: child, inserting: true) { [weak self] value in
      self?.insertTopic(value, child: child, kind: kind)
    }
  }
  func insertTopic(_ t: String, child: Bool, kind: TopicKind) {
    if run.filtering {
      run = TestExecution()
      refreshExecution()
    }
    let s = snapshot as NSString
    let newline = snapshot.contains("\r\n") ? "\r\n" : "\n"
    var pos = s.length
    var prefix = "#"
    if !nodes.isEmpty {
      let n = nodes[selected]
      prefix =
        child ? (n.heading ? "-" : String(n.prefix.prefix { $0.isWhitespace }) + "    -") : n.prefix
      folded.remove(selected)
      var i = selected + 1
      while i < nodes.count && nodes[i].level > n.level {
        if child && n.heading && nodes[i].heading { break }
        i += 1
      }
      if i < nodes.count { pos = nodes[i].start }
      selected = i
    }
    let suffix =
      (prefix.hasPrefix("#") && kind == .module) || (!prefix.hasPrefix("#") && kind == .title)
      ? "" : kind.marker
    let separator = pos > 0 && s.character(at: pos - 1) != 10 ? newline : ""
    edit(
      NSMakeRange(pos, 0),
      separator + prefix + " " + t + suffix + newline)
  }
}
