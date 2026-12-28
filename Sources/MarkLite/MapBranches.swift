import AppKit

extension MindMap {
  // Only operate on complete, contiguous Markdown nodes, never on intervening prose.
  func branchRange(_ i: Int) -> NSRange? {
    guard nodes.indices.contains(i), !run.filtering else { return nil }
    let source = snapshot as NSString
    var end = nodes[i].start
    for j in i..<nodes.count {
      if j > i && nodes[j].level <= nodes[i].level { break }
      guard nodes[j].start == end else { return nil }
      end = NSMaxRange(source.lineRange(for: nodes[j].body))
    }
    return NSMakeRange(nodes[i].start, end - nodes[i].start)
  }

  func removeBranch() {
    guard let range = branchRange(selected) else {
      NSSound.beep()
      return
    }
    if !nodes[selected].children.isEmpty {
      let original = snapshot
      let alert = NSAlert()
      alert.messageText = tr("Delete this node and its descendants?", "删除此节点和全部子节点？")
      alert.addButton(withTitle: tr("Cancel", "取消"))
      alert.addButton(withTitle: tr("Delete", "删除"))
      guard alert.runModal() == .alertSecondButtonReturn, snapshot == original else { return }
    }
    folded.removeAll()
    edit(range, "")
  }

  func promote() {
    guard let range = branchRange(selected), let parent = nodes[selected].parent else {
      NSSound.beep()
      return
    }
    let node = nodes[selected]
    if !nodes[parent].heading, let grandparent = nodes[parent].parent {
      move(selected, under: grandparent)
      return
    }
    let s = snapshot as NSString
    var after = parent + 1
    while after < nodes.count && nodes[after].level > nodes[parent].level { after += 1 }
    let stop = after < nodes.count ? nodes[after].start : s.length
    let rest = s.substring(with: NSMakeRange(NSMaxRange(range), stop - NSMaxRange(range)))
    let nl = snapshot.contains("\r\n") ? "\r\n" : "\n"
    let separator = !rest.isEmpty && rest.utf8.last != 10 ? nl : ""
    let branch = NSMutableString(string: s.substring(with: range))
    var count = 0
    for j in selected..<after {
      let child = nodes[j]
      if child.start >= NSMaxRange(range) { break }
      count += 1
      if child.heading {
        branch.deleteCharacters(
          in: NSMakeRange(
            child.start - range.location - (count - 1) * (node.level - nodes[parent].level),
            node.level - nodes[parent].level))
      }
    }
    if !node.heading {
      if node.markerLength == 0 {
        branch.insert(node.kind.marker, at: NSMaxRange(node.body) - range.location)
      }
      branch.replaceCharacters(
        in: NSMakeRange(0, node.prefix.utf16.count), with: nodes[parent].prefix)
    }
    folded.removeAll()
    selected = after - count
    edit(NSMakeRange(range.location, stop - range.location), rest + separator + (branch as String))
  }
}

extension MapCanvas {
  @objc func copy(_ sender: Any?) {
    guard let map, let range = map.branchRange(map.selected) else {
      NSSound.beep()
      return
    }
    let value = (map.snapshot as NSString).substring(with: range)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType: .string)
  }
  @objc func paste(_ sender: Any?) {
    guard let map, let text = NSPasteboard.general.string(forType: .string) else { return }
    map.place(text, under: map.selected)
  }
}

extension MindMap {
  func move(_ i: Int, under p: Int) {
    guard let range = branchRange(i) else {
      NSSound.beep()
      return
    }
    place((snapshot as NSString).substring(with: range), under: p, removing: range)
  }

  // A heading cannot remain a heading inside a list. Encode its role explicitly.
  func place(_ text: String, under p: Int, removing source: NSRange? = nil) {
    guard !run.filtering, nodes.indices.contains(p) else {
      NSSound.beep()
      return
    }
    let raw = text as NSString
    let topics = MapTopic.parse(raw)
    guard !topics.isEmpty else {
      NSSound.beep()
      return
    }
    let nl = snapshot.contains("\r\n") ? "\r\n" : "\n"
    let indent = nodes[p].heading ? "" : String(nodes[p].prefix.prefix { $0.isWhitespace }) + "    "
    var cursor = 0
    var block = ""
    var depths = [Int]()
    for n in topics {
      guard cursor == n.start else {
        NSSound.beep()
        return
      }
      let line = raw.lineRange(for: n.body)
      cursor = NSMaxRange(line)
      let depth = n.parent.map { depths[$0] + 1 } ?? 0
      depths.append(depth)
      let marker = n.heading && n.module && n.markerLength == 0 ? TopicKind.module.marker : ""
      let bullet = n.heading ? "-" : String(n.prefix.drop(while: { $0.isWhitespace }))
      let tail = raw.substring(
        with: NSMakeRange(n.start + n.prefix.utf16.count, line.length - n.prefix.utf16.count))
      block +=
        indent + String(repeating: "    ", count: depth) + bullet
        + tail.trimmingCharacters(in: .newlines) + marker + nl
    }
    guard cursor == raw.length else {
      NSSound.beep()
      return
    }
    let s = snapshot as NSString
    var dest = p + 1
    while dest < nodes.count && nodes[dest].level > nodes[p].level && !nodes[dest].heading {
      dest += 1
    }
    let pos = NSMaxRange(s.lineRange(for: nodes[dest - 1].body))
    if let source, NSLocationInRange(nodes[p].start, source) {
      NSSound.beep()
      return
    }
    let removal = source ?? NSMakeRange(pos, 0)
    let lo = min(pos, removal.location)
    let hi = max(pos, NSMaxRange(removal))
    let replacement = NSMutableString(string: s.substring(with: NSMakeRange(lo, hi - lo)))
    replacement.deleteCharacters(in: NSMakeRange(removal.location - lo, removal.length))
    let insertion = pos <= removal.location ? 0 : replacement.length
    let previous =
      insertion > 0
      ? replacement.character(at: insertion - 1) : (lo > 0 ? s.character(at: lo - 1) : 10)
    if previous != 10 && previous != 13 { block = nl + block }
    replacement.insert(block, at: insertion)
    folded.removeAll()
    selected = dest - (pos >= NSMaxRange(removal) && source != nil ? topics.count : 0)
    edit(NSMakeRange(lo, hi - lo), replacement as String)
  }
}
