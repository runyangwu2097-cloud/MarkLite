import AppKit

struct CaseCount {
  var total = 0, passed = 0, failed = 0
  mutating func include(_ value: CaseCount) {
    total += value.total
    passed += value.passed
    failed += value.failed
  }
  var summary: String {
    tr("Passed ", "通过 ") + "\(passed)/\(total)" + (failed > 0 ? "   ✕ \(failed)" : "")
  }
}

struct TestExecution {
  var tag: String?
  var state: String?
  var filtering: Bool { tag != nil || state != nil }
  var counts = [CaseCount]()
  var matches = [Int]()
  var failures = [Int]()
  var visible = [Bool]()
  var all = CaseCount()

  mutating func collect(_ nodes: [MapTopic]) {
    counts = Array(repeating: CaseCount(), count: nodes.count)
    matches.removeAll()
    failures.removeAll()
    visible = Array(repeating: false, count: nodes.count)
    all = CaseCount()
    var tagged = Array(repeating: false, count: nodes.count)
    for (i, n) in nodes.enumerated() {
      tagged[i] = tag.map { n.tags.contains($0) } ?? true
      if let p = n.parent, tagged[p] { tagged[i] = true }
      guard tagged[i], !n.module else { continue }
      let status = n.state.isEmpty ? "[ ]" : n.state
      guard state == nil || state == status else { continue }
      matches.append(i)
      visible[i] = true
      if status == "❌" { failures.append(i) }
      guard !n.auxiliary else { continue }
      counts[i] = CaseCount(
        total: 1, passed: status == "[x]" ? 1 : 0, failed: status == "❌" ? 1 : 0)
    }
    for (i, n) in nodes.enumerated() where n.auxiliary {
      if let p = n.parent { visible[i] = visible[i] || visible[p] }
    }
    for i in nodes.indices.reversed() {
      if let p = nodes[i].parent, visible[i] { visible[p] = true }
      let count = counts[i]
      if let p = nodes[i].parent { counts[p].include(count) } else { all.include(count) }
    }
  }
}

extension MindMap {
  func installExecutionBar() {
    let bar = NSView(frame: NSMakeRect(10, bounds.height - 74, bounds.width - 20, 34))
    bar.autoresizingMask = [.width, .minYMargin]
    addSubview(bar)
    for (index, button) in [filterButton, batchButton, failureButton].enumerated() {
      button.bezelStyle = .rounded
      button.target = self
      button.action = [#selector(filters), #selector(batchMenu), #selector(nextFailure)][index]
      button.autoresizingMask = [.width, .minXMargin, .maxXMargin]
      let w = bar.bounds.width / 3
      button.frame = NSMakeRect(CGFloat(index) * w, 1, w, 32)
      button.cell?.lineBreakMode = .byTruncatingTail
      bar.addSubview(button)
    }
    batchButton.title = tr("Batch status", "批量标记")
  }

  func refreshExecution() {
    run.collect(nodes)
    let parts = [
      run.tag, run.state.flatMap { MapTopic.states.firstIndex(of: $0).map { titles[$0] } },
    ].compactMap { $0 }
    filterButton.title = parts.isEmpty ? tr("Filter nodes", "筛选节点") : parts.joined(separator: " · ")
    filterButton.toolTip = filterButton.title
    failureButton.title = tr("Next failure", "下一失败项") + " (\(run.failures.count))"
    failureButton.isEnabled = run.failures.count > 0
    batchButton.isEnabled = !run.matches.isEmpty
    progress.stringValue = run.all.summary
    progress.toolTip = tr("Passed / cases · failed", "通过数 / 用例数 · 失败数")
    canvas.arrange()
    if canvas.boxes[selected] == nil { selected = canvas.boxes.keys.min() ?? 0 }
  }
  func applyFilters() {
    folded.removeAll()
    refreshExecution()
    selected = run.matches.first ?? 0
    canvas.reveal()
    window?.makeFirstResponder(canvas)
  }
  @objc func filters() {
    let menu = NSMenu()
    func option(_ title: String, _ index: Int, _ checked: Bool) {
      let item = menu.addItem(
        withTitle: title, action: #selector(filterChoice(_:)), keyEquivalent: "")
      item.target = self
      item.tag = index
      item.state = checked ? .on : .off
    }
    option(tr("All nodes", "全部节点"), 0, !run.filtering)
    menu.addItem(.separator())
    for i in 1..<titles.count { option(titles[i], i, run.state == MapTopic.states[i]) }
    menu.addItem(.separator())
    var tags = Set(nodes.flatMap { $0.tags })
    if let tag = run.tag { tags.insert(tag) }
    for tag in tags.sorted() { option(tag, -1, run.tag == tag) }
    menu.popUp(positioning: nil, at: .zero, in: filterButton)
  }
  @objc func filterChoice(_ item: NSMenuItem) {
    if item.tag == 0 {
      run = TestExecution()
    } else if item.tag == -1 {
      run.tag = run.tag == item.title ? nil : item.title
    } else {
      let s = MapTopic.states[item.tag]
      run.state = run.state == s ? nil : s
    }
    applyFilters()
  }
  @objc func nextFailure() {
    let failures = run.failures
    guard let i = failures.first(where: { $0 > selected }) ?? failures.first else { return }
    selected = i
    var p = nodes[i].parent
    while let index = p {
      folded.remove(index)
      p = nodes[index].parent
    }
    canvas.arrange()
    canvas.reveal()
    window?.makeFirstResponder(canvas)
  }
  func branchCases() -> [Int] {
    guard nodes.indices.contains(selected) else { return [] }
    var end = selected + 1
    while end < nodes.count && nodes[end].level > nodes[selected].level { end += 1 }
    return run.matches.filter { (selected..<end).contains($0) }
  }
  func statusMenu(_ indices: [Int]) -> NSMenu {
    let menu = NSMenu()
    for i in 1...5 {
      let item = menu.addItem(
        withTitle: titles[i] + " (\(indices.count))", action: #selector(confirmBatch(_:)),
        keyEquivalent: "")
      item.target = self
      item.tag = i
      item.representedObject = indices
    }
    return menu
  }
  @objc func batchMenu() {
    statusMenu(run.matches).popUp(positioning: nil, at: .zero, in: batchButton)
  }
  @objc func confirmBatch(_ sender: NSMenuItem) {
    guard let indices = sender.representedObject as? [Int] else { return }
    let state = MapTopic.states[sender.tag]
    let original = snapshot
    let alert = NSAlert()
    alert.messageText = tr(
      "Mark \(indices.count) nodes as \(titles[sender.tag])?",
      "将 \(indices.count) 个节点标记为「\(titles[sender.tag])」？")
    alert.informativeText = tr(
      "Includes collapsed nodes. Existing results will be replaced.", "包含折叠的匹配节点，已有测试结果会被覆盖。")
    alert.addButton(withTitle: tr("Apply", "应用"))
    alert.addButton(withTitle: tr("Cancel", "取消"))
    if alert.runModal() == .alertFirstButtonReturn && snapshot == original { batch(indices, state) }
  }
  func batch(_ indices: [Int], _ state: String) {
    let changes = indices.filter {
      nodes.indices.contains($0) && !nodes[$0].module && nodes[$0].state != state
    }
    guard let first = changes.first, let last = changes.last else { return }
    let start = nodes[first].body.location
    let range = NSMakeRange(start, NSMaxRange(nodes[last].body) - start)
    let replacement = NSMutableString(string: (snapshot as NSString).substring(with: range))
    for i in changes.reversed() {
      let n = nodes[i]
      let value = ([state, n.name] + n.tags).joined(separator: " ")
      replacement.replaceCharacters(
        in: NSMakeRange(n.body.location - start, n.body.length), with: value)
    }
    edit(range, replacement as String)
  }
}
