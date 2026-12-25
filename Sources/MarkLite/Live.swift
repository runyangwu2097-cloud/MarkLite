import AppKit

extension NSAttributedString.Key {
  static let imageSource = Self("MarkLite.ImageSource")
  static let inlineCode = NSAttributedString.Key("MarkLite.InlineCode")
  static let decoration = NSAttributedString.Key("MarkLite.Decoration")
}

extension Editor {
  func touches(_ r: NSRange) -> Bool {
    if previewing { return false }
    let s = selectedRange()
    if s.length == 0 { return s.location >= r.location && s.location <= NSMaxRange(r) }
    return NSIntersectionRange(s, r).length > 0
  }
  func conceal(_ store: NSTextStorage, _ r: NSRange) {
    guard r.length > 0 else { return }
    store.addAttributes(
      [
        .foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 0.01),
        .strikethroughStyle: 0, .underlineStyle: 0,
      ], range: r)
  }
  // Repaint only the lines losing and gaining focus. Character edits own their own invalidation.
  func focusChanged() {
    let current = selectedRange()
    let previous = focus
    focus = current
    guard !source, !painting, !composing, dirty.length == 0, current != previous else {
      return
    }
    revealSelection()
    if current.length > 6000 || previous.length > 6000 {
      previewing = false
      refresh()
      return
    }
    if previewing {
      previewing = false
      redrawFocus()
      return
    }
    // A caret moving inside the same inline span doesn't change the rendering.
    if current.length == 0, previous.length == 0, previous.location <= content.length {
      let line = content.lineRange(for: current)
      if line.location <= previous.location && previous.location < NSMaxRange(line) {
        if line.length >= 16386 { return }
        let value = content.substring(with: line)
        let changes = Self.tokens.matches(in: value, range: NSMakeRange(0, line.length)).contains {
          match in
          guard (4...8).contains(where: { match.range(at: $0).location != NSNotFound }) else {
            return false
          }
          let r = NSMakeRange(line.location + match.range.location, match.range.length)
          func inside(_ p: Int) -> Bool { p >= r.location && p <= NSMaxRange(r) }
          return inside(current.location) != inside(previous.location)
        }
        if !changes && !value.hasPrefix("![") { return }
      }
    }
    var seen = Set<Int>()
    for r in [previous, current] where NSMaxRange(r) <= content.length {
      let line = content.lineRange(for: r)
      if line.length > 0 && seen.insert(line.location).inserted {
        dirty = line
        paint()
      }
    }
  }
  static let syntax = try! NSRegularExpression(
    pattern:
      #"(//.*|# .*|"(?:\\.|[^"\\])*"|'[^']*')|\b(let|var|func|if|else|in|for|while|guard|return|import|def|class|struct|enum|public|private|const|function|async|await|true|false|nil|null|print|throw|try|switch|case|break)\b|\b\d+(?:\.\d+)?\b"#
  )
  static let task = try! NSRegularExpression(pattern: #"^(\s*)[-*+]\s+\[([ xX])\]\s+"#)
  nonisolated static let imageLine = try! NSRegularExpression(
    pattern: #"^\s*!\[([^\]]*)\]\((.+)\)\s*$"#)
  func decorate(
    _ store: NSTextStorage, _ kind: String, _ range: NSRange, height: CGFloat = 0,
    indent: CGFloat = 0
  ) {
    conceal(store, range)
    let p = NSMutableParagraphStyle()
    p.minimumLineHeight = height > 0 ? height : size + 9
    if indent > 0 {
      p.lineSpacing = 4
      p.paragraphSpacing = 4
    }
    p.firstLineHeadIndent = indent
    p.headIndent = indent
    store.addAttribute(.paragraphStyle, value: p, range: store.mutableString.lineRange(for: range))
    store.addAttribute(.decoration, value: kind, range: range)
  }
  func style(
    _ line: NSRange, _ store: NSTextStorage, preload: Bool, readingWidth: CGFloat? = nil,
    sourceOffset: Int? = nil, viewport: TableViewport? = nil
  ) {
    // A local layout buffer uses zero-based attribute ranges. Structure still
    // belongs to the original document, even when the row starts at zero.
    let content = store.mutableString
    let source = NSMakeRange(sourceOffset ?? line.location, line.length)
    let inkWidth = readingWidth ?? self.inkWidth
    func touches(_ range: NSRange) -> Bool { readingWidth == nil && self.touches(range) }
    let value = content.substring(with: line)
    let local = NSMakeRange(0, line.length)
    let accent = Reading.accent
    let mono = NSFont.monospacedSystemFont(ofSize: size - 2, weight: .regular)
    let active = touches(line)
    if index.code(source.location) {
      let p = NSMutableParagraphStyle()
      p.lineSpacing = 3
      p.paragraphSpacing = 2
      p.firstLineHeadIndent = 11
      p.headIndent = 24
      p.tailIndent = -10
      store.addAttributes([.font: mono, .paragraphStyle: p], range: content.lineRange(for: line))
      if value.trimmingCharacters(in: .whitespaces).hasPrefix("```")
        || value.trimmingCharacters(in: .whitespaces).hasPrefix("~~~")
      {
        if !active { decorate(store, "fence", line, height: 11) }
        return
      }
      if !value.isEmpty { highlight(line, value, store, sourceOffset: source.location) }
      return
    }
    if let image = Self.imageLine.firstMatch(in: value, range: local) {
      let path = (value as NSString).substring(with: image.range(at: 2))
      let height = images.height(for: path, width: inkWidth)
      // Start decoding in the lookahead region, before the placeholder is visible.
      if let url = images.local(path) {
        store.addAttribute(.imageSource, value: url, range: line)
        // Styling offscreen paragraphs must not decode the whole image library.
        if preload { _ = previewImage(url, path: path, width: inkWidth, height: height) }
      }
      if active && (selectedRange().location != line.location || selectedRange().length > 0) {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacing = max(0, height - size - 4)
        store.addAttribute(.paragraphStyle, value: p, range: content.lineRange(for: line))
        store.addAttribute(.foregroundColor, value: accent, range: line)
      } else {
        decorate(store, "image", line, height: height)
      }
      return
    }
    if !active {
      if let (kind, divider) = tableKind(source, value) {
        if kind == "divider" {
          decorate(store, kind, line, height: 2)
          return
        }
        if let cells = TableCells(
          row: value, divider: divider, width: viewport?.width ?? inkWidth, pointSize: size,
          header: kind == "header", hints: viewport?.weights)
        {
          decorate(store, kind, line, height: cells.height)
          store.addAttribute(.tableCells, value: cells, range: line)
          return
        }
      }
    }
    var base = size
    for m in Self.tokens.matches(in: value, range: local) {
      let r = NSMakeRange(line.location + m.range.location, m.range.length)
      let kind = (1..<m.numberOfRanges).first { m.range(at: $0).location != NSNotFound }
      var trim = 0
      switch kind {
      case 1:
        let level = content.substring(with: r).filter { $0 == "#" }.count
        base += CGFloat([9, 5, 2, 1, 0, -1][level - 1])
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = source.location == 0 ? 0 : (level <= 2 ? 10 : 5)
        p.paragraphSpacing = level <= 2 ? 6 : 3
        p.lineSpacing = 4
        store.addAttributes(
          [
            .paragraphStyle: p, .foregroundColor: Reading.heading,
            .font: NSFont.systemFont(ofSize: base, weight: level <= 2 ? .bold : .semibold),
          ], range: line)
        if !active {
          conceal(store, r)
          continue
        }
      case 2:
        store.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line)
        if !active {
          decorate(store, "quote", r, indent: 12)
          // Keep the rule discoverable when only wrapped continuation lines repaint.
          store.addAttribute(.decoration, value: "quote", range: line)
          continue
        }
      case 3:
        if !active {
          if let task = Self.task.firstMatch(in: value, range: local) {
            let checked = (value as NSString).substring(with: task.range(at: 2)) != " "
            if checked {
              store.addAttributes(
                [.strikethroughStyle: 1, .foregroundColor: NSColor.secondaryLabelColor], range: line
              )
            }
            decorate(
              store,
              checked ? "done" : "todo", NSMakeRange(line.location, task.range.length),
              indent: 26 + CGFloat(task.range(at: 1).length) * 5)
            continue
          }
          let prefix = content.substring(with: r).trimmingCharacters(in: .whitespaces)
          if prefix.count == 1 {
            let leading = value.prefix(while: { $0.isWhitespace }).count
            decorate(store, "bullet", r, indent: 18 + CGFloat(leading) * 5)
            continue
          }
        }
      case 4:
        // Hidden delimiters have a tiny font and can occupy a different
        // fragment. Only visible glyphs should determine the highlight.
        let ink = touches(r) ? r : NSMakeRange(r.location + 1, r.length - 2)
        store.addAttributes(
          [
            .font: mono, .foregroundColor: Reading.inline,
            .inlineCode: true,
          ], range: ink)
        trim = 1
      case 5:
        store.addAttribute(
          .font, value: NSFont.systemFont(ofSize: base, weight: .semibold), range: r)
        trim = 2
      case 6:
        store.addAttribute(.obliqueness, value: 0.18, range: r)
        trim = 1
      case 7:
        store.addAttribute(.strikethroughStyle, value: 1, range: r)
        trim = 2
      case 8:
        store.addAttributes([.foregroundColor: Reading.accent, .underlineStyle: 1], range: r)
        let tail = content.range(of: "](", options: [], range: r)
        if !touches(r), tail.location != NSNotFound {
          if readingWidth != nil, tail.location > r.location + 1, NSMaxRange(tail) < NSMaxRange(r) {
            let url = content.substring(
              with: NSMakeRange(NSMaxRange(tail), NSMaxRange(r) - NSMaxRange(tail) - 1))
            if !url.isEmpty && !url.contains(":") {
              store.addAttribute(
                .readingLink, value: url,
                range: NSMakeRange(r.location + 1, tail.location - r.location - 1))
            }
          }
          conceal(store, NSMakeRange(r.location, 1))
          conceal(store, NSMakeRange(tail.location, NSMaxRange(r) - tail.location))
        }
        continue
      case 9:
        if !active {
          decorate(store, "rule", line, height: 12)
          continue
        }
      default: break
      }
      if trim > 0 {
        if !touches(r) {
          conceal(store, NSMakeRange(r.location, trim))
          conceal(store, NSMakeRange(NSMaxRange(r) - trim, trim))
        }
      } else {
        store.addAttribute(.foregroundColor, value: accent, range: r)
      }
    }
  }
  func toggleTask(at offset: Int) {
    let line = content.lineRange(for: NSMakeRange(offset, 0))
    guard !index.code(line.location),
      let m = Self.task.firstMatch(
        in: content.substring(with: line), range: NSMakeRange(0, line.length))
    else { return }
    let r = NSMakeRange(line.location + m.range(at: 2).location, 1)
    replace(r, content.substring(with: r) == " " ? "x" : " ", select: selectedRange())
  }
}
