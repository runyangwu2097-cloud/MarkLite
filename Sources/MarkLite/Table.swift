import AppKit
import CoreText

extension NSAttributedString.Key {
  static let tableCells = Self("MarkLite.TableCells")
}

final class TableCells: NSObject {
  let values: [NSAttributedString]
  let widths: [CGFloat]
  let height: CGFloat
  static let inline = try! NSRegularExpression(pattern: #"`[^`]+`|\*\*[^*]+\*\*"#)
  private static let breaks = try! NSRegularExpression(
    pattern: #"(`[^`]+`)|(?<!\\)<br[ \t]*/?>"#, options: .caseInsensitive)

  // Only normalize display text. Code spans and the source row stay literal.
  private static func displayText(_ raw: String) -> String {
    guard raw.contains("<") else { return raw }
    let result = NSMutableString(string: raw)
    for match in breaks.matches(in: raw, range: NSMakeRange(0, result.length)).reversed()
    where match.range(at: 1).location == NSNotFound {
      result.replaceCharacters(in: match.range, with: "\n")
    }
    return result as String
  }

  private struct Line {
    let text: CTLine
    let x: CGFloat
    let baseline: CGFloat
    let top: CGFloat
    let bottom: CGFloat
  }
  private var layouts = [[Line]]()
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
    let font = NSFont.systemFont(ofSize: pointSize - 2, weight: header ? .semibold : .regular)
    var h: CGFloat = pointSize + 16
    var result = [NSAttributedString]()
    for (i, raw) in cells.enumerated() {
      let text = Self.displayText(raw)
      let p = NSMutableParagraphStyle()
      p.lineSpacing = 5
      p.lineBreakMode = .byWordWrapping
      if rules[i].hasSuffix(":") { p.alignment = rules[i].hasPrefix(":") ? .center : .right }
      let value = NSMutableAttributedString(
        string: text,
        attributes: [.paragraphStyle: p, .font: font, .foregroundColor: Reading.ink])
      for match in Self.inline.matches(in: text, range: NSMakeRange(0, value.length)).reversed() {
        let r = match.range
        let code = (text as NSString).character(at: r.location) == 96
        let trim = code ? 1 : 2
        let inner = (text as NSString).substring(
          with: NSMakeRange(r.location + trim, r.length - 2 * trim))
        let f =
          code
          ? NSFont.monospacedSystemFont(ofSize: pointSize - 3, weight: .regular)
          : NSFont.systemFont(ofSize: pointSize - 2, weight: .semibold)
        value.replaceCharacters(
          in: r,
          with: NSAttributedString(
            string: inner,
            attributes: [
              .font: f, .paragraphStyle: p,
              .foregroundColor: code ? Reading.inline : Reading.ink,
            ]))
      }
      // Measure and draw the same shaped lines. Include actual ink extents of
      // fallback glyphs, which can extend past the typographic descent.
      let available = distribution[i] - 16
      let typesetter = CTTypesetterCreateWithAttributedString(value)
      var lines = [Line]()
      var start = 0
      var bottom: CGFloat = 0
      let flush: CGFloat = p.alignment == .right ? 1 : (p.alignment == .center ? 0.5 : 0)
      while start < value.length {
        var count = CTTypesetterSuggestLineBreak(typesetter, start, available)
        if count == 0 {
          count = (value.string as NSString).rangeOfComposedCharacterSequence(at: start).length
        }
        let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let ink = bounds.isNull ? CGRect.zero : bounds
        let baseline = bottom + ceil(max(ascent, ink.maxY))
        let x = CTLineGetPenOffsetForFlush(line, flush, available)
        let endY = baseline + ceil(max(descent, -ink.minY))
        lines.append(Line(text: line, x: x, baseline: baseline, top: bottom, bottom: endY))
        bottom = endY + p.lineSpacing
        start += count
      }
      layouts.append(lines)
      h = max(h, bottom - p.lineSpacing + 20)
      result.append(value)
    }
    height = h
    values = result
  }
  func draw(in box: NSRect, header: Bool) {
    if header {
      Reading.accent.withAlphaComponent(0.08).setFill()
      box.fill()
    }
    var x = box.minX
    for i in widths.indices {
      let rect = NSMakeRect(x, box.minY, widths[i], box.height)
      Reading.ink.withAlphaComponent(0.13).setStroke()
      NSBezierPath(rect: rect).stroke()
      guard let context = NSGraphicsContext.current?.cgContext else { return }
      let clip = context.boundingBoxOfClipPath.insetBy(dx: -1, dy: -1)
      let y = rect.minY + 10
      let lines = layouts[i]
      var first = 0
      var end = lines.count
      while first < end {
        let mid = (first + end) / 2
        if y + lines[mid].bottom < clip.minY { first = mid + 1 } else { end = mid }
      }
      context.saveGState()
      let matrix = context.textMatrix
      context.textMatrix = .identity
      context.translateBy(x: rect.minX + 8, y: rect.minY + 10)
      context.scaleBy(x: 1, y: -1)
      for line in lines.dropFirst(first) {
        if y + line.top > clip.maxY { break }
        let position = CGPoint(x: line.x, y: -line.baseline)
        let device = context.convertToDeviceSpace(position)
        context.textPosition = context.convertToUserSpace(
          CGPoint(x: device.x, y: device.y.rounded()))
        CTLineDraw(line.text, context)
      }
      context.textMatrix = matrix
      context.restoreGState()
      x += widths[i]
    }
  }
}
