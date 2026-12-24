import AppKit

extension Editor {
  static let separator = try! NSRegularExpression(pattern: #"^\s*\|(?:\s*:?-{3,}:?\s*\|){2,}\s*$"#)
  func tableKind(_ line: NSRange, _ text: String) -> (String, String)? {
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
    if separator(row) { return ("divider", row) }
    let next = NSMaxRange(content.lineRange(for: line))
    if next < content.length, separator(read(next)) { return ("header", read(next)) }
    var p = line.location
    while p > 0 {
      let prior = content.lineRange(for: NSMakeRange(p - 1, 0))
      if prior.location >= p { break }
      p = prior.location
      let above = read(p)
      if !above.hasPrefix("|") { break }
      if separator(above) { return ("row", above) }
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
      let glyph = lm.glyphIndexForCharacter(at: kind == "quote" ? range.location : full.location)
      var fragment = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      if kind == "quote" {
        let last = lm.glyphIndexForCharacter(at: NSMaxRange(range) - 1)
        let bottom = lm.lineFragmentRect(forGlyphAt: last, effectiveRange: nil).maxY
        fragment.size.height = bottom - fragment.minY
      }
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
        if kind != "quote" {
          // Use the first visual baseline, excluding paragraph and line spacing.
          let baseline = box.minY + lm.location(forGlyphAt: glyph).y
          let center = baseline - NSFont.systemFont(ofSize: size).capHeight / 2
          box.origin.y = center - 10
          box.size.height = 20
        }
      }
      visit(kind, full, box)
    }
  }
  override func drawBackground(in rect: NSRect) {
    super.drawBackground(in: rect)
    backgroundBoxes(in: rect, inline: drawInlineBox, code: drawCodeBox)
  }
  func drawInlineBox(_ box: NSRect) {
    Reading.inline.withAlphaComponent(0.08).setFill()
    NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3).fill()
  }
  func drawCodeBox(_ box: NSRect) {
    Reading.code.setFill()
    NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
  }
  func backgroundBoxes(
    in rect: NSRect, inline: @escaping (NSRect) -> Void, code: @escaping (NSRect) -> Void
  ) {
    guard !source else { return }
    guard let lm = layoutManager, let tc = textContainer else { return }
    let origin = textContainerOrigin
    let glyphs = lm.glyphRange(
      forBoundingRect: rect.insetBy(dx: 0, dy: -16).offsetBy(dx: -origin.x, dy: -origin.y), in: tc)
    // Anchor each visual run to its baseline. The line fragment also contains
    // paragraph spacing, which must not become part of the highlight.
    let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    let mono = NSFont.monospacedSystemFont(ofSize: size - 2, weight: .regular)
    textStorage?.enumerateAttribute(.inlineCode, in: chars) { value, r, _ in
      guard value != nil else { return }
      let run = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
      lm.enumerateLineFragments(forGlyphRange: run) { line, _, _, range, _ in
        let part = NSIntersectionRange(range, run)
        guard part.length > 0 else { return }
        let baseline = line.minY + lm.location(forGlyphAt: part.location).y + origin.y
        let height = ceil(mono.ascender - mono.descender) + 2
        lm.enumerateEnclosingRects(
          forGlyphRange: part, withinSelectedGlyphRange: NSMakeRange(NSNotFound, 0), in: tc
        ) { rect, _ in
          let box = NSMakeRect(
            rect.minX + origin.x - 1, round(baseline - mono.ascender) - 1, rect.width + 2, height)
          inline(box)
        }
      }
    }
    guard !index.fences.isEmpty else { return }
    var block = NSRect.null
    func finishBlock() {
      if !block.isNull {
        code(block)
        block = .null
      }
    }
    lm.enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, range, _ in
      guard range.length > 0 else { return }
      let n = lm.characterIndexForGlyph(at: range.location)
      if self.index.code(n) && !self.hiddenSections.contains(where: { NSLocationInRange(n, $0) }) {
        block = block.union(fragment.offsetBy(dx: origin.x, dy: origin.y))
      } else {
        finishBlock()
      }
    }
    finishBlock()
  }
  override func draw(_ dirtyRect: NSRect) {
    guard !source, !composing, !painting, selectedRange().length == 0,
      enclosingScrollView?.isFindBarVisible != true, let lm = layoutManager,
      let tc = textContainer, content.length > 0
    else {
      drawNative(dirtyRect)
      return
    }
    let rect = bounds.intersection(dirtyRect)
    guard !rect.isEmpty else { return }
    if previewing {
      reader.draw(rect, editor: self, lm: lm, tc: tc)
      return
    }
    // The native text view draws only the active paragraph. A selection,
    // marked text or a search uses its complete native drawing path above.
    let line = content.lineRange(for: selectedRange())
    if line.length == 0 {
      drawNative(rect)
      return
    }
    let first = lm.lineFragmentRect(
      forGlyphAt: lm.glyphIndexForCharacter(at: line.location),
      effectiveRange: nil, withoutAdditionalLayout: true)
    let last = lm.lineFragmentRect(
      forGlyphAt: lm.glyphIndexForCharacter(at: NSMaxRange(line) - 1),
      effectiveRange: nil, withoutAdditionalLayout: true)
    if first.isEmpty || last.isEmpty {
      drawNative(rect)
      return
    }
    let top = first.minY + textContainerOrigin.y
    let bottom = last.maxY + textContainerOrigin.y
    if rect.minY < top {
      reader.draw(
        NSMakeRect(rect.minX, rect.minY, rect.width, min(top, rect.maxY) - rect.minY),
        editor: self, lm: lm, tc: tc)
    }
    let active = NSMakeRect(0, top, bounds.width, bottom - top).intersection(rect)
    if !active.isEmpty {
      NSGraphicsContext.saveGraphicsState()
      active.clip()
      drawNative(active)
      NSGraphicsContext.restoreGraphicsState()
    }
    if rect.maxY > bottom {
      let y = max(bottom, rect.minY)
      reader.draw(NSMakeRect(rect.minX, y, rect.width, rect.maxY - y), editor: self, lm: lm, tc: tc)
    }
  }
  private func drawNative(_ dirtyRect: NSRect) {
    NSGraphicsContext.saveGraphicsState()
    super.draw(dirtyRect)
    NSGraphicsContext.restoreGraphicsState()
    foldControls(dirtyRect, drawFold)
    decorations(dirtyRect, visit: drawDecoration)
  }
  func drawFold(_ h: Heading, _ b: NSRect) {
    let closed = folded.contains(h.offset)
    let chevron = NSBezierPath()
    chevron.lineWidth = 1.7
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    let x = b.midX
    let y = b.midY
    chevron.move(to: closed ? NSPoint(x: x - 2, y: y - 4) : NSPoint(x: x - 4, y: y - 2))
    chevron.line(to: closed ? NSPoint(x: x + 2, y: y) : NSPoint(x: x, y: y + 2))
    chevron.line(to: closed ? NSPoint(x: x - 2, y: y + 4) : NSPoint(x: x + 4, y: y - 2))
    (closed ? Reading.accent : NSColor.secondaryLabelColor).setStroke()
    chevron.stroke()
  }
  func drawDecoration(_ kind: String, _ r: NSRange, _ b: NSRect) {
    let accent = Reading.accent
    let mid = b.midY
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
      let cells =
        textStorage?.attribute(.tableCells, at: r.location, effectiveRange: nil) as? TableCells
      cells?.draw(in: b, header: kind == "header")
    case "image": drawImageLine(r, in: b)
    default: break
    }
  }
  override func mouseDown(with event: NSEvent) {
    stopOutlineScroll()
    let point = convert(event.locationInWindow, from: nil)
    var heading: Heading?
    foldControls(visibleRect) { h, b in if b.contains(point) { heading = h } }
    if let heading {
      toggleHeading(heading)
      return
    }
    var hit: (String, NSRange)?
    decorations(visibleRect) { kind, r, b in if b.contains(point) { hit = (kind, r) } }
    if let (kind, r) = hit, kind == "image", !event.modifierFlags.contains(.shift) {
      guard !composing else { return }
      let text = content.substring(with: r)
      let match = Self.imageLine.firstMatch(in: text, range: NSMakeRange(0, r.length))
      let url = match.flatMap { images.local((text as NSString).substring(with: $0.range(at: 2))) }
      if event.modifierFlags.contains(.option) {
        window?.makeFirstResponder(self)
        previewing = false
        setSelectedRange(NSMakeRange(r.location + 2, 0))
        redrawFocus()
      } else if let url {
        if images.hasFailed(url) {
          images.retry(url)
          needsDisplay = true
        }
        if event.clickCount == 2, let host = window?.contentView {
          _ = ImagePreview(editor: self, url: url, host: host)
        }
      }
      return
    }
    defer {
      if previewing && !composing {
        previewing = false
        redrawFocus()
      }
    }
    if let (kind, r) = hit, !event.modifierFlags.contains(.shift) {
      if kind == "todo" || kind == "done" {
        toggleTask(at: r.location)
        return
      }
      if ["row", "header", "divider", "rule", "fence"].contains(kind) {
        window?.makeFirstResponder(self)
        setSelectedRange(NSMakeRange(r.location, 0))
        return
      }
    }
    super.mouseDown(with: event)
  }
}
