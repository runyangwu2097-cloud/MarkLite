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
  private static func displayText(_ raw: String, offsets: inout [Int]) -> String {
    guard raw.contains("<") else { return raw }
    let result = NSMutableString(string: raw)
    for match in breaks.matches(in: raw, range: NSMakeRange(0, result.length)).reversed()
    where match.range(at: 1).location == NSNotFound {
      offsets.removeSubrange((match.range.location + 1)..<NSMaxRange(match.range))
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
  // UTF-16 positions relative to the source row, so cached rows can move.
  private var sources = [[Int]]()
  static func parts(_ row: String) -> [String] {
    row.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst().dropLast().split(
      separator: "|", omittingEmptySubsequences: false
    ).map { $0.trimmingCharacters(in: .whitespaces) }
  }
  init?(
    row: String, divider: String, width: CGFloat, pointSize: CGFloat, header: Bool,
    hints: [CGFloat]? = nil
  ) {
    let cells = Self.parts(row)
    let rules = Self.parts(divider)
    guard !cells.isEmpty, cells.count == rules.count, width >= CGFloat(cells.count) * 36 else {
      return nil
    }
    // Separator lengths carry useful column-width hints in aligned Markdown.
    let weights: [CGFloat]
    if let hints, hints.count == rules.count {
      weights = hints
    } else {
      weights = rules.map { CGFloat(max(1, $0.count)) }
    }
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
    let source = row as NSString
    var cursor = source.range(of: "|").location
    for (i, raw) in cells.enumerated() {
      guard cursor != NSNotFound else { return nil }
      let rest = NSMakeRange(cursor + 1, source.length - cursor - 1)
      cursor = source.range(of: "|", range: rest).location
      guard cursor != NSNotFound else { return nil }
      let cell = NSMakeRange(rest.location, cursor - rest.location)
      let startIndex =
        raw.isEmpty ? cell.location : source.range(of: raw, options: .literal, range: cell).location
      guard startIndex != NSNotFound else { return nil }
      var offsets = Array(startIndex..<(startIndex + raw.utf16.count))
      let text = Self.displayText(raw, offsets: &offsets)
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
        offsets.removeSubrange((NSMaxRange(r) - trim)..<NSMaxRange(r))
        offsets.removeSubrange(r.location..<(r.location + trim))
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
      sources.append(offsets)
      layouts.append(lines)
      h = max(h, bottom - p.lineSpacing + 20)
      result.append(value)
    }
    height = h
    values = result
  }
  func insertion(at p: CGPoint, in box: CGRect) -> Int? {
    var x = p.x - box.minX
    for i in widths.indices {
      if x >= widths[i] && i < widths.count - 1 {
        x -= widths[i]
        continue
      }
      let map = sources[i]
      guard
        let line = layouts[i].first(where: { p.y - box.minY - 10 <= $0.bottom + 2 })
          ?? layouts[i].last, let last = map.last
      else { return nil }
      let n = CTLineGetStringIndexForPosition(line.text, CGPoint(x: x - 8 - line.x, y: 0))
      if n == kCFNotFound { return nil }
      return map.indices.contains(n) ? map[n] : last + 1
    }
    return nil
  }

  func visibleText(in range: NSRange) -> String {
    var cells = [String]()
    var previous = -1
    for (i, map) in sources.enumerated() {
      guard let a = map.firstIndex(where: { $0 >= range.location }),
        map[a] < NSMaxRange(range)
      else { continue }
      let b = map[a...].firstIndex(where: { $0 >= NSMaxRange(range) }) ?? map.count
      if previous >= 0 {
        cells.append(contentsOf: repeatElement("", count: i - previous - 1))
      }
      previous = i
      cells.append((values[i].string as NSString).substring(with: NSMakeRange(a, b - a)))
    }
    return cells.joined(separator: "\t")
  }

  func word(at point: CGPoint, in box: CGRect) -> NSRange? {
    var x = point.x - box.minX
    let y = point.y - box.minY - 10
    for i in widths.indices {
      if x >= widths[i] {
        x -= widths[i]
        continue
      }
      guard let line = layouts[i].first(where: { y >= $0.top && y < $0.bottom }) else { return nil }
      x -= 8 + line.x
      guard x >= 0, x < CTLineGetTypographicBounds(line.text, nil, nil, nil) else { return nil }
      var index = CTLineGetStringIndexForPosition(line.text, CGPoint(x: x, y: 0))
      guard index != kCFNotFound else { return nil }
      if index > CTLineGetStringRange(line.text).location,
        CTLineGetOffsetForStringIndex(line.text, index, nil) > x
      {
        index -= 1
      }
      let map = sources[i]
      guard map.indices.contains(index) else { return nil }
      let start = (values[i].string as NSString).rangeOfComposedCharacterSequence(at: index)
        .location
      let word = values[i].doubleClick(at: start)
      guard word.length > 0, NSMaxRange(word) <= map.count else { return nil }
      return NSMakeRange(map[word.location], map[NSMaxRange(word) - 1] + 1 - map[word.location])
    }
    return nil
  }

  func draw(in box: NSRect, header: Bool, selection: NSRange? = nil) {
    if header {
      Reading.accent.withAlphaComponent(0.08).setFill()
      box.fill()
    }
    var x = box.minX
    for i in widths.indices {
      let rect = NSMakeRect(x, box.minY, widths[i], box.height)
      x += widths[i]
      if let clip = NSGraphicsContext.current?.cgContext.boundingBoxOfClipPath,
        !clip.intersects(rect)
      {
        continue
      }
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
      let selected = selection.flatMap { range -> Range<Int>? in
        let map = sources[i]
        guard let start = map.firstIndex(where: { $0 >= range.location }) else { return nil }
        return start..<(map[start...].firstIndex(where: { $0 >= NSMaxRange(range) }) ?? map.count)
      }
      for line in lines.dropFirst(first) {
        if y + line.top > clip.maxY { break }
        if let selected {
          let span = CTLineGetStringRange(line.text)
          let part = selected.clamped(to: span.location..<(span.location + span.length))
          if !part.isEmpty {
            let a = CTLineGetOffsetForStringIndex(line.text, part.lowerBound, nil)
            let b = CTLineGetOffsetForStringIndex(line.text, part.upperBound, nil)
            context.setFillColor(
              NSColor.selectedTextBackgroundColor.withAlphaComponent(0.72).cgColor)
            context.fill(
              CGRect(
                x: line.x + min(a, b), y: -line.bottom,
                width: abs(b - a), height: line.bottom - line.top))
          }
        }
        let position = CGPoint(x: line.x, y: -line.baseline)
        let device = context.convertToDeviceSpace(position)
        context.textPosition = context.convertToUserSpace(
          CGPoint(x: device.x, y: device.y.rounded()))
        CTLineDraw(line.text, context)
      }
      context.textMatrix = matrix
      context.restoreGState()
    }
  }
}
