import AppKit

extension Editor {
  static let separator = try! NSRegularExpression(pattern: #"^\s*\|(?:\s*:?-{3,}:?\s*\|){2,}\s*$"#)
  func tableKind(_ line: NSRange, _ text: String) -> String? {
    let row = text.trimmingCharacters(in: .whitespaces)
    guard row.hasPrefix("|"), row.hasSuffix("|"), row.filter({ $0 == "|" }).count >= 3 else {
      return nil
    }
    func separator(_ s: String) -> Bool {
      Self.separator.firstMatch(in: s, range: NSMakeRange(0, s.utf16.count)) != nil
    }
    func read(_ offset: Int) -> String {
      content.substring(with: content.lineRange(for: NSMakeRange(offset, 0))).trimmingCharacters(
        in: .whitespacesAndNewlines)
    }
    if separator(row) { return "divider" }
    let next = NSMaxRange(content.lineRange(for: line))
    if next < content.length, separator(read(next)) { return "header" }
    var p = line.location
    while p > 0 {
      let prior = content.lineRange(for: NSMakeRange(p - 1, 0))
      if prior.location >= p { break }
      p = prior.location
      let above = read(p)
      if !above.hasPrefix("|") { break }
      if separator(above) { return "row" }
    }
    return nil
  }
  func decorations(_ rect: NSRect, visit: (String, NSRange, NSRect) -> Void) {
    guard !source, let lm = layoutManager, let tc = textContainer, let store = textStorage else {
      return
    }
    let origin = textContainerOrigin
    let glyphs = lm.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y), in: tc)
    let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    guard NSMaxRange(chars) <= store.length else { return }
    store.enumerateAttribute(.decoration, in: chars) { value, range, _ in
      guard let kind = value as? String else { return }
      var full = NSRange()
      _ = store.attribute(
        .decoration, at: range.location, longestEffectiveRange: &full,
        in: NSMakeRange(0, store.length))
      let glyph = lm.glyphIndexForCharacter(at: full.location)
      let fragment = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      var box = fragment.offsetBy(dx: origin.x, dy: origin.y)
      let pad = tc.lineFragmentPadding
      box.origin.x += pad
      box.size.width -= 2 * pad
      if ["done", "todo", "bullet", "quote"].contains(kind) {
        let indent =
          (store.attribute(.paragraphStyle, at: full.location, effectiveRange: nil)
          as? NSParagraphStyle)?.firstLineHeadIndent ?? 0
        box.origin.x += indent - (kind == "quote" ? 12 : kind == "bullet" ? 18 : 26)
        box.size.width = 21
      }
      visit(kind, full, box)
    }
  }
  override func drawBackground(in rect: NSRect) {
    super.drawBackground(in: rect)
    guard !source, !index.fences.isEmpty else { return }
    decorations(rect) { kind, r, box in
      guard kind == "code" || kind == "fence" else { return }
      NSColor.secondaryLabelColor.withAlphaComponent(0.09).setFill()
      box.insetBy(dx: -5, dy: 0).fill()
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    decorations(dirtyRect) { kind, r, b in
      let accent = NSColor.systemTeal
      let mid = b.minY + (size + 6) / 2
      switch kind {
      case "done", "todo":
        let box = NSRect(x: b.minX + 1, y: mid - 8, width: 16, height: 16)
        let border = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
        border.lineWidth = 1.5
        if kind == "done" {
          accent.setFill()
          border.fill()
          let mark = NSBezierPath()
          mark.move(to: NSPoint(x: box.minX + 3, y: mid))
          mark.line(to: NSPoint(x: box.minX + 7, y: mid + 4))
          mark.line(to: NSPoint(x: box.minX + 13, y: mid - 4))
          mark.lineWidth = 2
          NSColor.white.setStroke()
          mark.stroke()
        } else {
          NSColor.secondaryLabelColor.setStroke()
          border.stroke()
        }
      case "bullet":
        accent.setFill()
        NSBezierPath(ovalIn: NSMakeRect(b.minX + 4, mid - 3, 6, 6)).fill()
      case "quote":
        accent.setFill()
        NSMakeRect(b.minX, b.minY, 3, b.height).fill()
      case "rule":
        NSColor.separatorColor.setFill()
        NSMakeRect(b.minX, b.midY, b.width, 1).fill()
      case "header", "row":
        let cells = content.substring(with: r).trimmingCharacters(in: .whitespaces).dropFirst()
          .dropLast().split(separator: "|", omittingEmptySubsequences: false)
        guard !cells.isEmpty else { return }
        let width = b.width / CGFloat(cells.count)
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        for (i, cell) in cells.enumerated() {
          let box = NSMakeRect(b.minX + CGFloat(i) * width, b.minY, width, b.height)
          if kind == "header" {
            accent.withAlphaComponent(0.13).setFill()
            box.fill()
          }
          NSColor.separatorColor.setStroke()
          NSBezierPath(rect: box).stroke()
          (cell.trimmingCharacters(in: .whitespaces) as NSString).draw(
            in: box.insetBy(dx: min(9, width / 3), dy: 5),
            withAttributes: [
              .font: NSFont.systemFont(
                ofSize: size - 1, weight: kind == "header" ? .semibold : .regular),
              .foregroundColor: NSColor.textColor, .paragraphStyle: p,
            ])
        }
      case "image": drawImageLine(r, in: b)
      default: break
      }
    }
  }
  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    var hit: (String, NSRange)?
    decorations(visibleRect) { kind, r, b in if b.contains(point) { hit = (kind, r) } }
    if let (kind, r) = hit, !event.modifierFlags.contains(.shift) {
      if kind == "todo" || kind == "done" {
        toggleTask(at: r.location)
        return
      }
      if ["row", "header", "image", "divider", "rule", "fence"].contains(kind) {
        window?.makeFirstResponder(self)
        setSelectedRange(NSMakeRange(r.location, 0))
        return
      }
    }
    super.mouseDown(with: event)
  }
}
