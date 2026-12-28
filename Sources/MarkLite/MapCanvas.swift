import AppKit
import UniformTypeIdentifiers

final class MapCanvas: NSView {
  weak var map: MindMap?
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  var boxes = [Int: NSRect]()
  var lines = [Int: [String]]()
  var links = [(CGPoint, CGPoint)]()
  var exporting = false
  var drag: Int?
  var target: Int?
  func label(_ i: Int) -> String {
    guard let map else { return "" }
    let n = map.nodes[i]
    let tags = n.tags.filter { MapTopic.priorityColors[$0] == nil }
    let name = n.name + (tags.isEmpty ? "" : "   " + tags.joined(separator: " "))
    if n.module { return name }
    let marker = ["○", "☐", "✓", "❌", "⛔", "🔄", "⚠️", "⭐"][
      MapTopic.states.firstIndex(of: n.state) ?? 0]
    return (n.state == "[x]" ? "" : marker + "  ") + name
  }
  private func rgb(_ value: Int) -> NSColor {
    NSColor(
      srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
      blue: CGFloat(value & 255) / 255, alpha: 1)
  }
  private var dark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
  private var moduleInk: NSColor { rgb(dark ? 0xe5e4ff : 0x37378b) }
  private let statFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
  func stats(_ i: Int) -> String {
    guard let c = map?.run.counts[i], c.total > 0 else { return "" }
    return tr("Passed ", "通过 ") + "\(c.passed)/\(c.total)    " + tr("Failed ", "失败 ")
      + "\(c.failed)    \(c.passed*100/c.total)%"
  }
  func progressWidth(_ i: Int, _ r: NSRect) -> CGFloat {
    guard let c = map?.run.counts[i], c.total > 0 else { return 0 }
    return (r.width - 30) * CGFloat(c.passed) / CGFloat(c.total)
  }
  struct Badge {
    let text: String
    let x, y: CGFloat
    let level: Int
    let color: Int
    func bar(_ i: Int) -> NSRect {
      let height = CGFloat(5 + 4 * i)
      return NSMakeRect(x + CGFloat(i) * 5, y + 6 - height, 3.5, height)
    }
  }
  func badges(_ n: MapTopic, _ r: NSRect) -> [Badge] {
    n.priorities.reversed().enumerated().compactMap { j, tag in
      guard let k = ["#P0", "#P1", "#P2"].firstIndex(of: tag) else { return nil }
      return Badge(
        text: String(tag.dropFirst()), x: r.maxX - 67 - CGFloat(j) * 48,
        y: n.module ? r.minY + 20 : r.midY, level: 3 - k, color: [0xe73456, 0xec8100, 0x3574ed][k])
    }
  }
  func drawBadges(_ n: MapTopic, _ r: NSRect) {
    for badge in badges(n, r) {
      for i in 0..<3 {
        rgb(badge.color).withAlphaComponent(i < badge.level ? 1 : 0.2).setFill()
        NSBezierPath(roundedRect: badge.bar(i), xRadius: 1, yRadius: 1).fill()
      }
      let ink = dark ? [0xff91a9, 0xffbf74, 0x94beff] : [0xb2183e, 0x974207, 0x1b54ae]
      (badge.text as NSString).draw(
        at: NSPoint(x: badge.x + 19, y: badge.y - 7.5),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 12, weight: .bold),
          .foregroundColor: rgb(ink[3 - badge.level]),
        ])
    }
  }
  private func contentPath(_ r: NSRect) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: r.origin)
    p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.maxY), radius: 9)
    p.appendArc(from: NSPoint(x: r.maxX, y: r.maxY), to: NSPoint(x: r.minX, y: r.maxY), radius: 9)
    p.line(to: NSPoint(x: r.minX, y: r.maxY))
    p.close()
    return p
  }
  func font(_ n: MapTopic) -> NSFont {
    .systemFont(
      ofSize: n.module || n.parent == nil ? 17 : 14, weight: n.auxiliary ? .regular : .semibold)
  }
  func arrange() {
    guard let m = map else { return }
    boxes.removeAll()
    lines.removeAll()
    links.removeAll()
    var heights = [CGFloat](repeating: 0, count: m.nodes.count)
    var widths = heights
    var boxHeights = heights
    for i in m.nodes.indices.reversed() {
      let n = m.nodes[i]
      if m.run.filtering && !m.run.visible[i] { continue }
      let attributes: [NSAttributedString.Key: Any] = [.font: font(n)]
      let text = label(i)
      var rows = [text]
      if (text as NSString).size(withAttributes: attributes).width > 320 {
        rows.removeAll()
        var row = ""
        for character in text {
          let next = row + String(character)
          if !row.isEmpty && (next as NSString).size(withAttributes: attributes).width > 320 {
            rows.append(row)
            row = String(character)
          } else {
            row = next
          }
        }
        rows.append(row)
      }
      lines[i] = rows
      let width = rows.map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0
      widths[i] =
        ceil(width) + 52 + (!n.module && n.state == "[x]" ? 24 : 0) + CGFloat(n.priorities.count)
        * 48
      boxHeights[i] = 38 + CGFloat(rows.count - 1) * 21
      if n.module && m.run.counts[i].total > 0 {
        let statWidth = (stats(i) as NSString).size(withAttributes: [.font: statFont]).width
        widths[i] = max(widths[i], 172, ceil(statWidth) + 31)
        boxHeights[i] += 38
      }
      let children = m.folded.contains(i) ? 0 : n.children.reduce(0) { $0 + heights[$1] }
      heights[i] = max(boxHeights[i] + 20, children)
    }
    var y: CGFloat = 36
    var right: CGFloat = 340
    var cursors = [Int: CGFloat]()
    for (i, n) in m.nodes.enumerated() {
      if heights[i] == 0 { continue }
      var x: CGFloat = 36
      var top = y
      if let p = n.parent {
        guard let box = boxes[p], !m.folded.contains(p) else { continue }
        x = box.maxX + 54
        top = cursors[p]!
        cursors[p] = top + heights[i]
        links.append((CGPoint(x: box.maxX, y: box.midY), CGPoint(x: x, y: top + heights[i] / 2)))
      } else {
        y += heights[i]
      }
      cursors[i] = top
      boxes[i] = NSMakeRect(x, top + (heights[i] - boxHeights[i]) / 2, widths[i], boxHeights[i])
      right = max(right, x + widths[i] + 36)
    }
    setFrameSize(NSMakeSize(right, max(y + 36, 140)))
    needsDisplay = true
  }
  func reveal() {
    if let i = map?.selected, let r = boxes[i] {
      scrollToVisible(r.insetBy(dx: -20, dy: -20))
      needsDisplay = true
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let m = map else { return }
    Reading.paper.setFill()
    dirtyRect.fill()
    if boxes.isEmpty {
      ((m.run.filtering
        ? tr("No matching nodes", "没有匹配的节点，请调整筛选条件")
        : tr("Click + to create a topic", "点击 + 创建第一个节点")) as NSString).draw(
          at: NSPoint(x: 32, y: 50),
          withAttributes: [
            .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 15),
          ])
    }
    rgb(dark ? 0x6866a3 : 0xadaee7).setStroke()
    for (a, b) in links {
      let path = NSBezierPath()
      path.move(to: a)
      path.curve(
        to: b, controlPoint1: NSPoint(x: a.x + 30, y: a.y),
        controlPoint2: NSPoint(x: b.x - 30, y: b.y))
      path.lineWidth = 1.6
      path.stroke()
    }
    for (i, r) in boxes where r.intersects(dirtyRect) {
      let n = m.nodes[i]
      let color: NSColor =
        n.state == "[x]"
        ? .systemGreen : n.state == "❌" ? .systemRed : n.auxiliary ? .systemIndigo : .systemTeal
      let path = n.auxiliary ? contentPath(r) : NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9)
      if n.module {
        rgb(dark ? 0x34345d : 0xeeeeff).setFill()
        path.fill()
        rgb(dark ? 0x66669e : 0xc7c8f6).setStroke()
        path.lineWidth = 1.2
        path.stroke()
        if m.run.counts[i].total > 0 {
          (stats(i) as NSString).draw(
            at: NSPoint(x: r.minX + 15, y: r.maxY - 39),
            withAttributes: [.font: statFont, .foregroundColor: moduleInk])
          moduleInk.withAlphaComponent(0.16).setFill()
          NSBezierPath(
            roundedRect: NSMakeRect(r.minX + 15, r.maxY - 15, r.width - 30, 4), xRadius: 2,
            yRadius: 2
          ).fill()
          let width = progressWidth(i, r)
          if width > 0 {
            rgb(dark ? 0xb0aaff : 0x5a54d4).setFill()
            NSBezierPath(
              roundedRect: NSMakeRect(r.minX + 15, r.maxY - 15, width, 4), xRadius: 2, yRadius: 2
            ).fill()
          }
        }
      } else if n.auxiliary {
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        path.fill()
        color.setFill()
        NSMakeRect(r.minX, r.minY, 3, r.height).fill()
      } else {
        color.withAlphaComponent(n.parent == nil || n.state == "[x]" ? 0.16 : 0.10).setFill()
        path.fill()
      }
      if !exporting && (i == m.selected || i == target) {
        (n.module ? NSColor.systemIndigo : color).setStroke()
        path.lineWidth = 2
        path.stroke()
      }
      drawBadges(n, r)
      let passed = !n.module && n.state == "[x]"
      if passed {
        let x = r.minX + 20
        let y = r.midY
        NSColor(srgbRed: 0.035, green: 0.55, blue: 0.30, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSMakeRect(x - 9, y - 9, 18, 18)).fill()
        let check = NSBezierPath()
        check.move(to: NSPoint(x: x - 4, y: y))
        check.line(to: NSPoint(x: x - 1, y: y + 3))
        check.line(to: NSPoint(x: x + 4.5, y: y - 3))
        check.lineWidth = 2.2
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.white.setStroke()
        check.stroke()
      }
      for (index, line) in (lines[i] ?? []).enumerated() {
        (line as NSString).draw(
          at: NSPoint(
            x: r.minX + (passed ? 36 : n.module ? 15 : 12),
            y: r.minY + 19 + CGFloat(index) * 21 - font(n).pointSize * 0.63),
          withAttributes: [
            .font: font(n), .foregroundColor: n.module ? moduleInk : NSColor.labelColor,
          ])
      }
      if !n.children.isEmpty {
        ((m.folded.contains(i) ? "⊕" : "⊖") as NSString).draw(
          at: NSPoint(x: r.maxX - 22, y: n.module ? r.minY + 11 : r.midY - 9),
          withAttributes: [
            .font: NSFont.systemFont(ofSize: 15),
            .foregroundColor: n.module ? moduleInk : NSColor.secondaryLabelColor,
          ])
      }
    }
  }
  func hit(_ event: NSEvent) -> Int? {
    let p = convert(event.locationInWindow, from: nil)
    return boxes.first { $0.value.contains(p) }?.key
  }
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    drag = nil
    guard let m = map, let i = hit(event), let r = boxes[i] else { return }
    m.selected = i
    needsDisplay = true
    let x = convert(event.locationInWindow, from: nil).x
    if x < r.minX + 32 && !m.nodes[i].module {
      m.pass()
    } else if x > r.maxX - 28 && !m.nodes[i].children.isEmpty {
      if m.folded.remove(i) == nil { m.folded.insert(i) }
      arrange()
      reveal()
    } else if event.clickCount == 2 {
      m.rename()
    } else {
      drag = m.run.filtering ? nil : i
    }
  }
  override func mouseDragged(with event: NSEvent) {
    if drag != nil {
      target = hit(event)
      needsDisplay = true
    }
  }
  override func mouseUp(with event: NSEvent) {
    defer {
      drag = nil
      target = nil
      needsDisplay = true
    }
    guard let i = drag, let p = target, i != p else { return }
    map?.move(i, under: p)
  }
  override func rightMouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    if let i = hit(event), let m = map {
      m.selected = i
      needsDisplay = true
      m.menuForNode(self)
    }
  }
  override func keyDown(with event: NSEvent) {
    guard let m = map else { return }
    if event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
      let key = event.charactersIgnoringModifiers?.lowercased()
    {
      if key == "n" {
        m.nextFailure()
        return
      }
      if let state = ["f": "❌", "b": "⛔", "r": "🔄", "p": "[x]"][key],
        m.run.matches.contains(m.selected)
      {
        m.update(state: state)
        return
      }
    }
    switch event.keyCode {
    case 49: m.pass()
    case 48:
      if event.modifierFlags.contains(.shift) {
        m.promote()
      } else if event.modifierFlags.contains(.option) {
        m.addModule()
      } else {
        m.child()
      }
    case 51, 117: m.removeBranch()
    case 36: m.add(false)
    case 53: (window?.windowController?.document as? MarkDocument)?.toggleMap()
    case 125, 126, 123, 124:
      guard !m.nodes.isEmpty else { return }
      let i = m.selected
      let n = m.nodes[i]
      let dest: Int?
      switch event.keyCode {
      case 123: dest = n.parent
      case 124: dest = n.children.first { boxes[$0] != nil }
      case 125: dest = boxes.keys.filter { $0 > i }.min()
      default: dest = boxes.keys.filter { $0 < i }.max()
      }
      if let d = dest, boxes[d] != nil {
        m.selected = d
        reveal()
      }
    default: super.keyDown(with: event)
    }
  }
}

extension MindMap {
  func svg() -> String {
    var xml =
      "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(canvas.frame.width)\" height=\"\(canvas.frame.height)\"><rect width=\"100%\" height=\"100%\" fill=\"white\"/>"
    for (a, b) in canvas.links {
      xml +=
        "<path d=\"M\(a.x) \(a.y) C\(a.x+30) \(a.y) \(b.x-30) \(b.y) \(b.x) \(b.y)\" stroke=\"#adaee7\" fill=\"none\"/>"
    }
    for (i, r) in canvas.boxes {
      let n = nodes[i]
      let passed = !n.module && n.state == "[x]"
      let fill =
        n.module
        ? "#eeeeff"
        : n.auxiliary ? "#f1f2f3" : passed ? "#dcf6e4" : n.state == "❌" ? "#fde9e8" : "#e2f5f1"
      if n.auxiliary {
        let accent = passed ? "#098c4d" : n.state == "❌" ? "#dc3939" : "#5856d6"
        xml +=
          "<path d=\"M\(r.minX) \(r.minY) H\(r.maxX-9) a9 9 0 0 1 9 9 V\(r.maxY-9) a9 9 0 0 1 -9 9 H\(r.minX) Z\" fill=\"\(fill)\"/><rect x=\"\(r.minX)\" y=\"\(r.minY)\" width=\"3\" height=\"\(r.height)\" fill=\"\(accent)\"/>"
      } else {
        let stroke = n.module ? "#c7c8f6" : "none"
        xml +=
          "<rect x=\"\(r.minX)\" y=\"\(r.minY)\" width=\"\(r.width)\" height=\"\(r.height)\" rx=\"9\" fill=\"\(fill)\" stroke=\"\(stroke)\"/>"
      }
      let ink = n.module ? "#37378b" : "#202124"
      if n.module && run.counts[i].total > 0 {
        xml +=
          "<text x=\"\(r.minX+15)\" y=\"\(r.maxY-27)\" font-family=\"sans-serif\" font-size=\"12\" fill=\"\(ink)\" xml:space=\"preserve\">\(canvas.stats(i))</text>"
        xml +=
          "<rect x=\"\(r.minX+15)\" y=\"\(r.maxY-15)\" width=\"\(r.width-30)\" height=\"4\" rx=\"2\" fill=\"#ceceeb\"/><rect x=\"\(r.minX+15)\" y=\"\(r.maxY-15)\" width=\"\(canvas.progressWidth(i,r))\" height=\"4\" rx=\"2\" fill=\"#5a54d4\"/>"
      }
      for badge in canvas.badges(n, r) {
        let hex = String(format: "#%06X", badge.color)
        for j in 0..<3 {
          let bar = badge.bar(j)
          xml +=
            "<rect x=\"\(bar.minX)\" y=\"\(bar.minY)\" width=\"3.5\" height=\"\(bar.height)\" rx=\"1\" fill=\"\(hex)\" opacity=\"\(j<badge.level ? 1.0:0.2)\"/>"
        }
        let textColor = ["#b2183e", "#974207", "#1b54ae"][3 - badge.level]
        xml +=
          "<text x=\"\(badge.x+19)\" y=\"\(badge.y+4)\" font-family=\"sans-serif\" font-size=\"12\" font-weight=\"bold\" fill=\"\(textColor)\">\(badge.text)</text>"
      }
      if passed {
        xml +=
          "<g transform=\"translate(\(r.minX+20) \(r.midY))\"><circle r=\"9\" fill=\"#098c4d\"/><path d=\"M-4 0 L-1 3 L4.5 -3\" fill=\"none\" stroke=\"white\" stroke-width=\"2.2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></g>"
      }
      for (index, line) in (canvas.lines[i] ?? []).enumerated() {
        let t = line.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
          of: "<", with: "&lt;"
        ).replacingOccurrences(of: ">", with: "&gt;")
        xml +=
          "<text fill=\"\(ink)\" x=\"\(r.minX + (passed ? 36 : 12))\" y=\"\(r.minY+24+CGFloat(index)*21)\" font-family=\"sans-serif\" font-size=\"\(canvas.font(n).pointSize)\" font-weight=\"\(n.auxiliary ? 400:600)\">\(t)</text>"
      }
    }
    return xml + "</svg>"
  }
  @objc func exportMap() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "MindMap.png"
    panel.allowedContentTypes = [.png, .svg]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      if url.pathExtension.lowercased() == "svg" {
        try svg().write(to: url, atomically: true, encoding: .utf8)
      } else {
        let data = try canvas.png()
        try data.write(to: url, options: .atomic)
      }
    } catch { NSApp.presentError(error) }
  }
}

extension MapCanvas {
  func png() throws -> Data {
    let size = bounds.size
    guard size.width * size.height < 16_000_000,
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2,
        pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    defer {
      NSGraphicsContext.restoreGraphicsState()
      exporting = false
    }
    context.cgContext.translateBy(x: 0, y: size.height * 2)
    context.cgContext.scaleBy(x: 2, y: -2)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
    exporting = true
    effectiveAppearance.performAsCurrentDrawingAppearance { draw(bounds) }
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
      throw CocoaError(.fileWriteUnknown)
    }
    return data
  }
}
