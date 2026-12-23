import AppKit

extension NSAttributedString.Key {
  static let tableCells = Self("MarkLite.TableCells")
}

final class TableCells: NSObject {
  let values: [NSAttributedString]
  let widths: [CGFloat]
  let height: CGFloat
  static let inline = try! NSRegularExpression(pattern: #"`[^`]+`|\*\*[^*]+\*\*"#)
  static let drawing: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
  static func parts(_ row: String) -> [String] {
    row.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst().dropLast().split(
      separator: "|", omittingEmptySubsequences: false
    ).map { $0.trimmingCharacters(in: .whitespaces) }
  }
  init?(row: String, divider: String, width: CGFloat, pointSize: CGFloat, header: Bool) {
    let cells = Self.parts(row)
    let rules = Self.parts(divider)
    guard !cells.isEmpty, cells.count == rules.count, width >= CGFloat(cells.count) * 36 else {
      return nil
    }
    // Separator lengths carry useful column-width hints in aligned Markdown.
    let weights = rules.map { CGFloat(max(1, $0.count)) }
    let total = weights.reduce(0, +)
    let minimum = min(width / CGFloat(cells.count), max(92, pointSize * 7.8))
    var remaining = width
    var unassigned = Set(cells.indices)
    var distribution = Array(repeating: minimum, count: cells.count)
    var sum = total
    while let i = unassigned.first(where: { weights[$0] * remaining / sum < minimum }) {
      remaining -= minimum
      sum -= weights[i]
      unassigned.remove(i)
    }
    for i in unassigned { distribution[i] = weights[i] * remaining / sum }
    widths = distribution
    let font = NSFont.systemFont(ofSize: pointSize - 1, weight: header ? .semibold : .regular)
    var h: CGFloat = pointSize + 16
    var result = [NSAttributedString]()
    for (i, text) in cells.enumerated() {
      let p = NSMutableParagraphStyle()
      p.lineSpacing = 3
      p.lineBreakMode = .byWordWrapping
      if rules[i].hasSuffix(":") { p.alignment = rules[i].hasPrefix(":") ? .center : .right }
      let value = NSMutableAttributedString(
        string: text,
        attributes: [.paragraphStyle: p, .font: font, .foregroundColor: NSColor.textColor])
      for match in Self.inline.matches(in: text, range: NSMakeRange(0, value.length)).reversed() {
        let r = match.range
        let code = (text as NSString).character(at: r.location) == 96
        let trim = code ? 1 : 2
        let inner = (text as NSString).substring(
          with: NSMakeRange(r.location + trim, r.length - 2 * trim))
        let f =
          code
          ? NSFont.monospacedSystemFont(ofSize: pointSize - 3, weight: .regular)
          : NSFont.boldSystemFont(ofSize: pointSize - 1)
        value.replaceCharacters(
          in: r,
          with: NSAttributedString(
            string: inner,
            attributes: [
              .font: f, .paragraphStyle: p,
              .foregroundColor: code ? NSColor.systemIndigo : NSColor.textColor,
            ]))
      }
      let measured = value.boundingRect(
        with: NSSize(width: distribution[i] - 16, height: 100000), options: Self.drawing)
      h = max(h, ceil(measured.height) + 16)
      result.append(value)
    }
    height = h
    values = result
  }
  func draw(in box: NSRect, header: Bool) {
    if header {
      NSColor.systemTeal.withAlphaComponent(0.12).setFill()
      box.fill()
    }
    var x = box.minX
    for i in widths.indices {
      let rect = NSMakeRect(x, box.minY, widths[i], box.height)
      NSColor.separatorColor.setStroke()
      NSBezierPath(rect: rect).stroke()
      values[i].draw(with: rect.insetBy(dx: 8, dy: 6), options: Self.drawing)
      x += widths[i]
    }
  }
}
