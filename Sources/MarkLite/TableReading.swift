import AppKit

// One horizontal viewport per table. Rows cached by content must never share scroll state.
final class TableViewport {
  let weights: [CGFloat]
  let width: CGFloat
  var offset: CGFloat = 0

  init(text: NSString, start: Int, divider: String, available: CGFloat, size: CGFloat) {
    let rules = TableCells.parts(divider)
    var hints = rules.map { CGFloat(min(32, $0.count)) }
    var cursor = start
    // Bound the sampling cost even for very long generated tables.
    for n in 0..<48 where cursor < text.length {
      let line = text.lineRange(for: NSMakeRange(cursor, 0))
      cursor = NSMaxRange(line)
      if n == 1 { continue }
      guard line.length < 16384 else { break }
      let raw = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
      guard raw.hasPrefix("|"), raw.hasSuffix("|") else { break }
      let cells = TableCells.parts(raw)
      guard cells.count == hints.count else { break }
      for (i, value) in cells.enumerated() {
        let units = value.unicodeScalars.prefix(48).reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
        hints[i] = max(hints[i], CGFloat(min(42, units)))
      }
    }
    weights = hints
    width = max(available, CGFloat(rules.count) * max(96, size * 6.5))
  }

  func move(by delta: CGFloat, visible: CGFloat) {
    offset = min(max(0, width - visible), max(0, offset + delta))
  }
}

extension PageRow {
  var tableBox: CGRect { box.offsetBy(dx: -(viewport?.offset ?? 0), dy: 0) }
}
