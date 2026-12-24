import AppKit

// A display list contains document coordinates, never a copy of the Markdown.
// TextKit owns shaping and hit testing. Images have a separate pixel cache.
@MainActor
final class ReadingRenderer {
  struct Band {
    let end: Int
    let anchor: Int
    let fragment: NSRect
    var inline: [NSRect] = []
    var code: [NSRect] = []
    var controls: [(Heading, NSRect)] = []
    var decorations: [(String, NSRange, NSRect)] = []
  }

  private let height: CGFloat = 512
  private var preparing = false
  private var bands: [Int: Band] = [:]
  private var origin = NSPoint.zero
  private var width: CGFloat = 0
  private(set) var builds = 0
  private(set) var hits = 0

  func invalidate(from character: Int = 0) {
    if character == 0 {
      bands.removeAll(keepingCapacity: true)
    } else if !bands.isEmpty {
      bands = bands.filter { $0.value.end < character }
    }
  }

  private func plan(
    _ key: Int, rect: NSRect, editor: Editor, lm: NSLayoutManager,
    tc: NSTextContainer
  ) -> Band {
    // TextKit may refine estimated positions without a storage edit.
    // Never reuse absolute decoration coordinates across such a shift.
    if let existing = bands[key],
      existing.anchor < lm.numberOfGlyphs,
      lm.lineFragmentRect(
        forGlyphAt: existing.anchor, effectiveRange: nil,
        withoutAdditionalLayout: true) == existing.fragment
    {
      hits += 1
      return existing
    }
    let area = rect.insetBy(dx: 0, dy: -20)
    let glyphs = lm.glyphRange(forBoundingRect: area.offsetBy(dx: -origin.x, dy: -origin.y), in: tc)
    let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    let fragment =
      glyphs.length == 0
      ? NSRect.zero : lm.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
    var band = Band(end: NSMaxRange(chars), anchor: glyphs.location, fragment: fragment)
    editor.backgroundBoxes(
      in: rect, inline: { band.inline.append($0) }, code: { band.code.append($0) })
    editor.foldControls(area) { band.controls.append(($0, $1)) }
    editor.decorations(area) { band.decorations.append(($0, $1, $2)) }
    builds += 1
    if bands.count >= 96 {
      bands = bands.filter { abs($0.key - key) < 40 }
    }
    if glyphs.length > 0 && NSIntersectionRange(chars, editor.lastViewport) == chars {
      bands[key] = band
    }
    return band
  }

  // Prepare geometry off the scrolling path. One band per run-loop turn;
  // the visible area always takes priority over speculative work.
  func prepare(_ editor: Editor) {
    guard editor.page?.shown != true, !preparing, editor.previewing,
      editor.lastViewport.length == editor.content.length,
      editor.content.length > 0, editor.content.length <= 100_000, editor.window != nil
    else { return }
    preparing = true
    let revision = editor.revision
    func step(_ key: Int) {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.003) { [weak self, weak editor] in
        guard let self else { return }
        guard let editor, editor.page?.shown != true, editor.revision == revision,
          editor.previewing, !editor.composing,
          !editor.painting, !editor.repaintAll, editor.window != nil, !editor.source,
          let lm = editor.layoutManager, let tc = editor.textContainer,
          editor.lastViewport.length == editor.content.length, key < 96,
          CGFloat(key) * self.height < editor.bounds.height
        else {
          self.preparing = false
          return
        }
        self.syncGeometry(editor, tc)
        if self.bands[key] == nil {
          let tile = NSMakeRect(0, CGFloat(key) * self.height, editor.bounds.width, self.height)
          _ = self.plan(key, rect: tile, editor: editor, lm: lm, tc: tc)
        }
        step(key + 1)
      }
    }
    step(0)
  }

  private func syncGeometry(_ editor: Editor, _ tc: NSTextContainer) {
    if origin != editor.textContainerOrigin || width != tc.containerSize.width {
      invalidate()
      origin = editor.textContainerOrigin
      width = tc.containerSize.width
    }
  }

  func draw(_ rect: NSRect, editor: Editor, lm: NSLayoutManager, tc: NSTextContainer) {
    guard !rect.isEmpty else { return }
    syncGeometry(editor, tc)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    rect.clip()
    Reading.paper.setFill()
    rect.fill()
    let first = Int(floor(rect.minY / height))
    let limit = Int(ceil(rect.maxY / height))
    var visible: [(Band, NSRect)] = []
    for key in first..<limit {
      let tile = NSMakeRect(0, CGFloat(key) * height, editor.bounds.width, height)
      let clip = tile.intersection(rect)
      let band = plan(key, rect: tile, editor: editor, lm: lm, tc: tc)
      visible.append((band, clip))
      NSGraphicsContext.saveGraphicsState()
      clip.clip()
      for box in band.code where box.intersects(clip) { editor.drawCodeBox(box) }
      for box in band.inline where box.intersects(clip) { editor.drawInlineBox(box) }
      NSGraphicsContext.restoreGraphicsState()
    }
    // Submit a single text run and draw each image only once, including
    // images that span multiple cache bands.
    let glyphs = lm.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y), in: tc)
    if glyphs.length > 0 { lm.drawGlyphs(forGlyphRange: glyphs, at: origin) }
    var painted = Set<Int>()
    var arrows = Set<Int>()
    for (band, clip) in visible {
      for (heading, box) in band.controls where box.intersects(clip) {
        if arrows.insert(heading.offset).inserted {
          editor.drawFold(heading, box)
        }
      }
      for (kind, range, box) in band.decorations where box.intersects(clip) {
        if kind == "quote" {
          NSGraphicsContext.saveGraphicsState()
          clip.clip()
          editor.drawDecoration(kind, range, box)
          NSGraphicsContext.restoreGraphicsState()
        } else if painted.insert(range.location).inserted {
          editor.drawDecoration(kind, range, box)
        }
      }
    }
  }
}
