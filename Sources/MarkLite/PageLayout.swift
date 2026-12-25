import AppKit
import CoreText

// Local string offsets let an unchanged paragraph survive edits above it.
struct RowKey: Hashable {
  // Swift String equality normalizes Unicode. Use exact bytes because
  // Core Text hit testing must preserve the original UTF-16 offsets.
  let bytes: Data
  let width, size: CGFloat
  let first: Bool
  let language: String?
  let table: String?
}

struct PageLine {
  let text: CTLine
  let part: NSRange
  let x, top, baseline, bottom: CGFloat
  let backgrounds: [CGRect]
  let strikes: [CGRect]
}

struct PageRow {
  var range: NSRange
  var box: CGRect
  var lines = [PageLine]()
  var kind = ""
  var table: TableCells?
  var image: URL?
  var heading: Heading?
  var code = false
  var indent: CGFloat = 0
  // Keep the first line's visual center relative to the cached row.
  private(set) var firstLineCenter: CGFloat = 14
  var control: CGRect {
    CGRect(x: box.minX - 24, y: box.minY + firstLineCenter - 12, width: 22, height: 24)
  }
  func offset(_ p: CGPoint, character: Bool = false) -> Int {
    guard let line = lines.first(where: { $0.bottom >= p.y - box.minY }) ?? lines.last
    else { return range.location }
    let i = CTLineGetStringIndexForPosition(line.text, CGPoint(x: p.x - box.minX - line.x, y: 0))
    // Core Text returns the nearest insertion boundary. The trailing half
    // of a character must still select the word under the pointer.
    if character, i > line.part.location, i <= NSMaxRange(line.part),
      CTLineGetOffsetForStringIndex(line.text, i, nil) > p.x - box.minX - line.x
    {
      return range.location + i - 1
    }
    return range.location + (i == kCFNotFound ? 0 : min(range.length, max(0, i)))
  }
  mutating func typeset(_ store: NSTextStorage, size: CGFloat) {
    let value = store.attributedSubstring(from: range)
    let style = value.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
    indent = style?.headIndent ?? 0
    let spacing = style?.lineSpacing ?? 0
    var top = style?.paragraphSpacingBefore ?? 0
    let setter = CTTypesetterCreateWithAttributedString(value)
    var start = 0
    while start < value.length {
      let x = start == 0 ? style?.firstLineHeadIndent ?? 0 : indent
      let width = max(1, box.width - x - (code ? 10 : 0))
      var count = CTTypesetterSuggestLineBreak(setter, start, width)
      if count <= 0 {
        count = (value.string as NSString).rangeOfComposedCharacterSequence(at: start).length
      }
      let part = NSMakeRange(start, count)
      let line = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
      var ascent: CGFloat = 0
      var descent: CGFloat = 0
      CTLineGetTypographicBounds(line, &ascent, &descent, nil)
      let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      let base = top + ceil(max(ascent, ink.isNull ? 0 : ink.maxY, size * 0.8))
      if start == 0 {
        firstLineCenter = base - (ink.isEmpty ? size * 0.35 : ink.midY)
      }
      let bottom = base + ceil(max(descent, ink.isNull ? 0 : -ink.minY, size * 0.22))
      var fills = [CGRect]()
      var strikes = [CGRect]()
      value.enumerateAttributes(in: part) { attrs, r, _ in
        guard attrs[.inlineCode] != nil || (attrs[.strikethroughStyle] as? Int ?? 0) != 0,
          let font = attrs[.font] as? NSFont
        else { return }
        let a = CTLineGetOffsetForStringIndex(line, r.location, nil)
        let b = CTLineGetOffsetForStringIndex(line, NSMaxRange(r), nil)
        let left = x + min(a, b)
        let span = abs(a - b)
        if attrs[.inlineCode] != nil {
          fills.append(
            CGRect(
              x: left - 1, y: base - ceil(font.ascender) - 1, width: span + 2,
              height: ceil(font.ascender) - floor(font.descender) + 2))
        }
        if (attrs[.strikethroughStyle] as? Int ?? 0) != 0 {
          strikes.append(CGRect(x: left, y: base - font.xHeight / 2, width: span, height: 1))
        }
      }
      lines.append(
        PageLine(
          text: line, part: part, x: x, top: top, baseline: base, bottom: bottom,
          backgrounds: fills,
          strikes: strikes))
      start += count
      top = bottom + spacing
    }
    box.size.height = ceil(top + (style?.paragraphSpacing ?? 0))
  }

  // Use this line's own bounds, excluding paragraph and interline spacing.
  // A selection confined to an inline span shares its background height.
  func selectionBox(_ selection: NSRange, on line: PageLine) -> CGRect? {
    let source = NSMakeRange(range.location + line.part.location, line.part.length)
    let part = NSIntersectionRange(source, selection)
    guard part.length > 0 else { return nil }
    let a = CTLineGetOffsetForStringIndex(line.text, part.location - range.location, nil)
    let b = CTLineGetOffsetForStringIndex(line.text, NSMaxRange(part) - range.location, nil)
    guard abs(b - a) > 0.1 else { return nil }
    var rect = CGRect(
      x: line.x + min(a, b), y: line.top, width: abs(b - a),
      height: line.bottom - line.top)
    if let span = line.backgrounds.first(where: { $0.minX <= rect.minX && $0.maxX >= rect.maxX }) {
      rect.origin.y = span.minY
      rect.size.height = span.height
      if rect.minX - span.minX <= 1.1 && span.maxX - rect.maxX <= 1.1 { rect = span }
    }
    return rect.offsetBy(dx: box.minX, dy: box.minY)
  }

  func draw(_ context: CGContext, _ editor: Editor, clip: CGRect, selection: NSRange?) {
    if code {
      Reading.code.setFill()
      box.fill()
    }
    if let heading { editor.drawFold(heading, control) }
    if let table {
      table.draw(in: box, header: kind == "header")
      return
    }
    if kind == "quote" {
      editor.drawDecoration(
        kind, range, CGRect(x: box.minX, y: box.minY, width: 3, height: max(1, box.height - 4)))
    } else if ["bullet", "todo", "done"].contains(kind), let first = lines.first {
      let mid = box.minY + first.baseline - NSFont.systemFont(ofSize: editor.size).capHeight / 2
      editor.drawDecoration(
        kind, range,
        CGRect(
          x: box.minX + indent - (kind == "bullet" ? 18 : 26), y: mid - 10, width: 20, height: 20))
    } else if kind == "rule" {
      editor.drawDecoration(kind, range, box)
    }
    guard !lines.isEmpty else { return }
    let matrix = context.textMatrix
    context.textMatrix = .identity
    defer { context.textMatrix = matrix }
    for line in lines {
      if box.minY + line.bottom + 3 < clip.minY { continue }
      if box.minY + line.baseline - editor.size * 2 > clip.maxY { break }
      for fill in line.backgrounds {
        editor.drawInlineBox(fill.offsetBy(dx: box.minX, dy: box.minY))
      }
      if let selection, let bounds = selectionBox(selection, on: line) {
        NSColor.selectedTextBackgroundColor.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
      }
      context.saveGState()
      context.translateBy(x: box.minX + line.x, y: box.minY + line.baseline)
      context.scaleBy(x: 1, y: -1)
      context.textPosition = .zero
      CTLineDraw(line.text, context)
      context.restoreGState()
      for strike in line.strikes {
        Reading.ink.setFill()
        strike.offsetBy(dx: box.minX, dy: box.minY).fill()
      }
    }
  }
}

extension PageView {
  func layoutRow(_ raw: String, range: NSRange, box: CGRect, heading: Heading?, code: Bool)
    -> PageRow
  {
    let e = editor
    let w = box.width
    var row = PageRow(range: NSMakeRange(0, range.length), box: box, heading: heading, code: code)
    let store = NSTextStorage(string: raw, attributes: e.plain)
    if range.length < 16384 {
      e.style(row.range, store, preload: false, readingWidth: w, sourceOffset: range.location)
    }
    row.kind = store.attribute(.decoration, at: 0, effectiveRange: nil) as? String ?? ""
    switch row.kind {
    case "image":
      row.image = store.attribute(.imageSource, at: 0, effectiveRange: nil) as? URL
      row.box.size.height = row.image.map { session.images.height(for: $0, width: w) } ?? 70
    case "header", "row":
      row.table = store.attribute(.tableCells, at: 0, effectiveRange: nil) as? TableCells
      row.box.size.height = row.table?.height ?? 30
    case "divider": row.box.size.height = 2
    case "rule", "fence": row.box.size.height = 12
    default: row.typeset(store, size: e.size)
    }
    row.range = range
    return row
  }

  func compose(width: CGFloat) -> [PageRow] {
    let e = editor
    let text = session.content
    let heads = Dictionary(uniqueKeysWithValues: session.index.outline.map { ($0.offset, $0) })
    let x = max(24, min(52, width * 0.065), (width - 736) / 2) + 5
    let w = max(1, width - 2 * x)
    var y: CGFloat = 42
    var i = 0
    var result = [PageRow]()
    var nextCache = [RowKey: PageRow]()
    var hidden = e.hiddenSections.makeIterator()
    var fold = hidden.next()
    while i < text.length {
      if let section = fold, i >= section.location {
        i = max(i, NSMaxRange(section))
        fold = hidden.next()
        continue
      }
      var end = 0
      var body = 0
      text.getLineStart(nil, end: &end, contentsEnd: &body, for: NSMakeRange(i, 0))
      let range = NSMakeRange(i, body - i)
      var row = PageRow(
        range: range, box: CGRect(x: x, y: y, width: w, height: round(e.size * 0.86)))
      row.heading = heads[i]
      row.code = session.index.code(i)
      if range.length > 0 {
        let raw = text.substring(with: range)
        let language = session.index.openingFence(i).map {
          text.substring(with: text.lineRange(for: NSMakeRange($0, 0)))
        }
        let table = raw.contains("|") ? e.tableKind(range, raw) : nil
        let key = RowKey(
          bytes: Data(raw.utf8), width: w, size: e.size, first: i == 0, language: language,
          table: table.map { $0.0 + $0.1 })
        if let hit = nextCache[key] ?? cache[key], hit.code == row.code {
          var reused = hit
          reused.range = range
          reused.box.origin = row.box.origin
          reused.heading = row.heading
          nextCache[key] = hit
          result.append(reused)
          y = reused.box.maxY
          i = end
          continue
        }
        row = layoutRow(raw, range: range, box: row.box, heading: row.heading, code: row.code)
        if row.kind != "image" { nextCache[key] = row }
      }
      result.append(row)
      y = row.box.maxY
      i = end
    }
    if text.length == 0 || e.string.last?.isNewline == true {
      result.append(
        PageRow(
          range: NSMakeRange(text.length, 0), box: CGRect(x: x, y: y, width: w, height: e.size + 12)
        ))
    }
    cache = nextCache
    return result
  }
}
