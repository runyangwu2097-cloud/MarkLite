import AppKit
import ImageIO

final class Images {
  private static let metadata = DispatchQueue(label: "MarkLite.imageSizes", qos: .utility)
  static let queue = DispatchQueue(label: "MarkLite.thumbnails", qos: .userInitiated)
  static let supported = ["png", "jpg", "jpeg", "heic", "gif", "tif", "tiff", "webp", "bmp"]
  static var folder: String { UserDefaults.standard.string(forKey: "AssetFolder") ?? "assets" }
  var observed: ((URL) -> Void)?
  var base: URL? {
    didSet {
      if base != oldValue {
        ratios.removeAll()
        purge()
      }
    }
  }
  let cache = NSCache<NSURL, NSImage>()
  private var recent = [(url: URL, cost: Int)]()
  private var widths = [URL: Int]()
  private var loading = Set<URL>()
  private var ratios = [URL: CGFloat]()
  private var failed = Set<URL>()
  fileprivate var generation = 0
  fileprivate var hasPreviewRoom: Bool {
    recent.count < cache.countLimit
      && recent.reduce(0, { $0 + $1.cost }) < cache.totalCostLimit - 12 * 1024 * 1024
  }
  init() {
    cache.totalCostLimit = 64 * 1024 * 1024
    cache.countLimit = 20
  }
  func purge() {
    generation += 1
    cache.removeAllObjects()
    recent.removeAll()
    widths.removeAll()
    failed.removeAll()
    loading.removeAll()
  }
  static func valid(_ name: String) -> Bool {
    !name.isEmpty && name.range(of: #"^[\p{L}\p{N}_-]+$"#, options: .regularExpression) != nil
  }
  func local(_ path: String) -> URL? {
    guard let base else { return nil }
    return Self.resolve(path, in: base)
  }
  private static func resolve(_ path: String, in base: URL) -> URL? {
    guard !path.contains(":"), !path.hasPrefix("/"), !path.isEmpty else { return nil }
    let root = base.resolvingSymlinksInPath()
    let target = root.appendingPathComponent(path.removingPercentEncoding ?? path)
      .standardizedFileURL.resolvingSymlinksInPath()
    guard target.path.hasPrefix(root.path + "/"),
      (Self.supported + ["svg"]).contains(target.pathExtension.lowercased())
    else { return nil }
    return target
  }
  // Read geometry independently of pixel decoding. Do not retain image data
  // or accept stale measurements after a reload, Save As or memory purge.
  static func ratio(at url: URL) -> CGFloat? {
    guard let meta = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      meta.isRegularFile == true
    else { return nil }
    if url.pathExtension.lowercased() == "svg" {
      guard let count = meta.fileSize, count <= 2_000_000,
        let data = try? Data(contentsOf: url)
      else { return nil }
      return diagramRatio(data)
    }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
      let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0
    else { return nil }
    let rotated = (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1)
    return rotated ? CGFloat(width) / CGFloat(height) : CGFloat(height) / CGFloat(width)
  }
  func measure(_ text: String, changed: @escaping (URL) -> Void) {
    guard let base, text.contains("![") else { return }
    let token = generation
    Self.metadata.async { [weak self] in
      for path in ExternalChanges.references(in: text).prefix(128) {
        guard self != nil else { return }
        guard let url = Self.resolve(path, in: base), let ratio = Self.ratio(at: url) else {
          continue
        }
        DispatchQueue.main.async { [weak self] in
          guard let self, self.generation == token, self.ratios[url] == nil else { return }
          self.ratios[url] = ratio
          changed(url)
        }
      }
    }
  }
  static func thumbnail(_ url: URL, pixels: Int = 1400, targetWidth: Int? = nil) -> CGImage? {
    guard let meta = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      meta.isRegularFile == true
    else { return nil }
    if url.pathExtension.lowercased() == "svg" {
      guard let count = meta.fileSize, count <= 2_000_000, let data = try? Data(contentsOf: url)
      else { return nil }
      return diagram(data, pixels: pixels, targetWidth: targetWidth)
    }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let decoded = CGImageSourceCreateThumbnailAtIndex(
      src, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
      ] as CFDictionary)
    // A neighboring PNG can share the viewport with an SVG. Pay for the
    // high-quality reduction once on the image queue, not on every scroll.
    guard let decoded, let targetWidth, targetWidth > 0, decoded.width > targetWidth,
      url.pathExtension.lowercased() == "png"
    else { return decoded }
    let h = max(
      1, Int((Double(decoded.height) * Double(targetWidth) / Double(decoded.width)).rounded()))
    guard
      let ctx = CGContext(
        data: nil, width: targetWidth, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: decoded.colorSpace?.model == .rgb
          ? decoded.colorSpace! : CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return decoded }
    ctx.interpolationQuality = .high
    ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: targetWidth, height: h))
    return ctx.makeImage() ?? decoded
  }
  func height(for path: String, width: CGFloat) -> CGFloat {
    guard let url = local(path) else { return 190 }
    return height(for: url, width: width)
  }
  func height(for url: URL, width: CGFloat) -> CGFloat {
    guard let ratio = ratios[url] else { return 190 }
    return min(4096, max(70, ceil(width * ratio) + 8))
  }
  func preview(_ url: URL, width: CGFloat = 1024, redraw: @escaping () -> Void) -> NSImage? {
    if let hit = cachedPreview(url, width: width) { return hit }
    let pixels = targetPixels(url, width: width)
    let cached = cache.object(forKey: url as NSURL)
    guard !failed.contains(url), loading.insert(url).inserted else { return cached }
    let version = generation
    Self.queue.async { [weak self] in
      guard self != nil else { return }
      let image = Self.thumbnail(url, pixels: 2048, targetWidth: pixels)
      DispatchQueue.main.async { [weak self] in
        guard let self, version == self.generation else { return }
        self.loading.remove(url)
        if let image {
          if self.ratios.count > 512 {
            self.ratios.removeAll()
            self.widths.removeAll()
          }
          self.widths[url] = pixels
          let actual = CGFloat(image.height) / CGFloat(image.width)
          // Rounding to whole thumbnail pixels must not move the paragraph.
          if abs((self.ratios[url] ?? -1) - actual) * CGFloat(image.width) > 1 {
            self.ratios[url] = actual
          }
          // Make room before insertion so NSCache need not evict the incoming preview.
          let cost = image.bytesPerRow * image.height
          self.recent.removeAll { $0.url == url }
          self.cache.removeObject(forKey: url as NSURL)
          while !self.recent.isEmpty
            && (self.recent.count >= self.cache.countLimit
              || self.recent.reduce(cost, { $0 + $1.cost }) > self.cache.totalCostLimit)
          {
            self.cache.removeObject(forKey: self.recent.removeFirst().url as NSURL)
          }
          self.recent.append((url, cost))
          self.cache.setObject(
            NSImage(cgImage: image, size: .zero), forKey: url as NSURL,
            cost: cost)
        } else {
          if self.failed.count > 256 { self.failed.removeAll() }
          self.failed.insert(url)
        }
        redraw()
      }
    }
    return cached
  }
  private func targetPixels(_ url: URL, width: CGFloat) -> Int {
    ["svg", "png"].contains(url.pathExtension.lowercased())
      ? min(2048, max(2, Int((width * 2).rounded()))) : 2048
  }
  func cachedPreview(_ url: URL, width: CGFloat) -> NSImage? {
    if let cached = cache.object(forKey: url as NSURL),
      widths[url] == targetPixels(url, width: width)
        || (widths[url] == 2048 && url.pathExtension.lowercased() == "png")
    {
      if recent.last?.url != url, let i = recent.firstIndex(where: { $0.url == url }) {
        let hit = recent.remove(at: i)
        recent.append(hit)
      }
      return cached
    }
    return nil
  }
  func retry(_ url: URL) { failed.remove(url) }
  func hasFailed(_ url: URL) -> Bool { failed.contains(url) }
  func save(_ data: Data, ext: String) throws -> String {
    let dir = Self.folder
    guard let base, Self.valid(dir), Self.supported.contains(ext),
      CGImageSourceCreateWithData(data as CFData, nil) != nil
    else { throw CocoaError(.fileWriteUnknown) }
    let folder = base.appendingPathComponent(dir, isDirectory: true)
    let name = UUID().uuidString + "." + ext
    guard let target = local(dir + "/" + name),
      target.deletingLastPathComponent().standardizedFileURL.path
        == base.resolvingSymlinksInPath().appendingPathComponent(dir).path,
      (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
    else { throw CocoaError(.fileWriteNoPermission) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try data.write(to: target, options: .withoutOverwriting)
    return "![image](\(dir)/\(name))"
  }
}

extension Editor {
  // For small sets of local diagrams, use idle gaps after opening to populate
  // the existing cache. Queue one at a time so visible requests take priority.
  func prepareDiagrams(_ references: Set<String>) {
    guard images.base != nil, !source, !references.isEmpty, references.count <= 12 else { return }
    let paths = references.filter { $0.lowercased().hasSuffix(".svg") }.sorted()
    let version = images.generation
    let document = revision
    func next(_ i: Int) {
      guard i < paths.count else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self] in
        guard let self, !self.source, self.revision == document,
          self.images.generation == version, self.images.hasPreviewRoom
        else { return }
        let path = paths[i]
        if let url = self.images.local(path), self.images.cache.object(forKey: url as NSURL) == nil
        {
          let width = self.inkWidth
          _ = self.previewImage(
            url, path: path, width: width,
            height: self.images.height(for: path, width: width))
        }
        Images.queue.async { DispatchQueue.main.async { next(i + 1) } }
      }
    }
    next(0)
  }
  // Styled rows outlive decoded bitmaps. Revisit only the newly exposed edge.
  func prefetchReturningImages(in window: NSRange, previous: NSRange, store: NSTextStorage) {
    let overlap = NSIntersectionRange(window, previous)
    func prefetch(_ range: NSRange) {
      guard range.length > 0 else { return }
      store.enumerateAttribute(.imageSource, in: range) { value, row, _ in
        guard let url = value as? URL, images.cache.object(forKey: url as NSURL) == nil else {
          return
        }
        let line = content.substring(with: row) as NSString
        guard
          let match = Self.imageLine.firstMatch(
            in: line as String, range: NSMakeRange(0, line.length))
        else { return }
        let path = line.substring(with: match.range(at: 2))
        guard images.local(path) == url else { return }
        let width = inkWidth
        _ = previewImage(
          url, path: path, width: width, height: images.height(for: path, width: width))
      }
    }
    if overlap.length == 0 {
      prefetch(window)
      return
    }
    prefetch(NSMakeRange(window.location, overlap.location - window.location))
    prefetch(NSMakeRange(NSMaxRange(overlap), NSMaxRange(window) - NSMaxRange(overlap)))
  }
  // Decoding can finish after the reader has scrolled past the placeholder.
  // Reflow just the matching rows and keep the first visible line stationary.
  func resizeImages(_ url: URL) {
    guard !painting, !composing, !source, !repaintAll, dirty.length == 0,
      let store = textStorage, let lm = layoutManager, let tc = textContainer,
      lastViewport.length > 0, NSMaxRange(lastViewport) <= store.length
    else {
      repaintAll = true
      requestViewportPaint()
      return
    }
    var rows = [NSRange]()
    store.enumerateAttribute(.imageSource, in: lastViewport) { value, range, _ in
      guard value as? URL == url else { return }
      if let style = store.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
        as? NSParagraphStyle,
        style.minimumLineHeight == images.height(for: url, width: inkWidth)
      {
        return
      }
      rows.append(content.lineRange(for: range))
    }
    guard !rows.isEmpty else { return }
    let origin = visibleRect.origin
    // Hit-testing a tall image can return the insertion point after it. Only
    // compensate for a row whose entire old fragment was above the viewport.
    let top = origin.y - textContainerOrigin.y
    let strip = NSMakeRect(0, max(0, top), tc.containerSize.width, 1)
    let glyphs = lm.glyphRange(forBoundingRectWithoutAdditionalLayout: strip, in: tc)
    let anchor =
      glyphs.length > 0 && glyphs.location != NSNotFound
      ? lm.characterIndexForGlyph(at: glyphs.location) : 0
    func position() -> CGFloat {
      guard anchor < store.length else { return 0 }
      return lm.lineFragmentRect(
        forGlyphAt: lm.glyphIndexForCharacter(at: anchor),
        effectiveRange: nil
      ).minY
    }
    let above =
      outlineTimer == nil
      && rows.contains { row in
        guard NSMaxRange(row) <= anchor else { return false }
        let box = lm.lineFragmentRect(
          forGlyphAt: lm.glyphIndexForCharacter(at: row.location),
          effectiveRange: nil, withoutAdditionalLayout: true)
        return !box.isEmpty && box.maxY <= top
      }
    let before = above ? position() : 0
    for row in rows {
      dirty = row
      paint()
    }
    guard above else { return }
    let target = origin.y + position() - before
    if origin.y > 0 && abs(target - visibleRect.minY) >= 1 {
      scroll(NSPoint(x: origin.x, y: max(0, target)))
    }
  }
  func previewImage(_ url: URL, path: String, width: CGFloat, height: CGFloat) -> NSImage? {
    images.preview(url, width: width) { [weak self] in
      guard let self else { return }
      self.page?.imageChanged(url)
      if abs(self.images.height(for: path, width: self.inkWidth) - height) > 1 {
        self.resizeImages(url)
      }
      // A returning thumbnail must not invalidate the entire text view.
      self.decorations(self.visibleRect) { kind, range, box in
        guard kind == "image",
          self.textStorage?.attribute(.imageSource, at: range.location, effectiveRange: nil)
            as? URL == url
        else { return }
        self.setNeedsDisplay(box)
      }
    }
  }
  func drawPreview(_ image: NSImage, in box: NSRect) {
    let scale = min(box.width / image.size.width, (box.height - 8) / image.size.height)
    let w = min(box.width, image.size.width * scale)
    let h = image.size.height * scale
    let rect = NSMakeRect(box.midX - w / 2, round(box.midY - h / 2), w, h)
    guard let context = NSGraphicsContext.current?.cgContext,
      let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return }
    context.saveGState()
    defer { context.restoreGState() }
    let device = context.convertToDeviceSpace(CGPoint(x: rect.minX, y: rect.maxY))
    let aligned = context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
    context.translateBy(x: aligned.x, y: aligned.y)
    context.scaleBy(x: 1, y: -1)
    let pixels = context.convertToDeviceSpace(CGRect(origin: .zero, size: rect.size))
    let native =
      abs(pixels.width - CGFloat(bitmap.width)) < 1
      && abs(pixels.height - CGFloat(bitmap.height)) < 1
    context.interpolationQuality = native ? .none : .high
    let nativeSize = context.convertToUserSpace(
      CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height)
    ).size
    context.draw(bitmap, in: CGRect(origin: .zero, size: native ? nativeSize : rect.size))
  }
  func drawImageLine(_ range: NSRange, in box: NSRect) {
    // AppKit also draws tiles just outside the viewport during momentum scrolling.
    if let url = textStorage?.attribute(.imageSource, at: range.location, effectiveRange: nil)
      as? URL,
      let image = images.cachedPreview(url, width: box.width)
    {
      images.observed?(url)
      drawPreview(image, in: box)
      return
    }
    guard box.intersects(visibleRect) else { return }
    let text = content.substring(with: range)
    guard let match = Self.imageLine.firstMatch(in: text, range: NSMakeRange(0, range.length))
    else { return }
    let path = (text as NSString).substring(with: match.range(at: 2))
    let alt = (text as NSString).substring(with: match.range(at: 1))
    var message = tr("Local relative images only", "仅预览文档目录内的本地图片")
    if let url = images.local(path) {
      images.observed?(url)
      if let image = previewImage(url, path: path, width: box.width, height: box.height) {
        drawPreview(image, in: box)
        return
      }
      message =
        images.hasFailed(url) ? tr("Click to retry", "图片无法读取，点击重试") : tr("Loading…", "正在加载…")
    }
    ((message + "  ·  " + alt) as NSString).draw(
      in: NSMakeRect(box.minX, box.midY - 10, box.width, 24),
      withAttributes: [.foregroundColor: NSColor.secondaryLabelColor])
  }
  func imageURLs(_ board: NSPasteboard) -> [URL] {
    let urls =
      board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      as? [URL] ?? []
    return urls.filter { Images.supported.contains($0.pathExtension.lowercased()) }
  }
  func insertImages(_ board: NSPasteboard, at range: NSRange) -> Bool {
    let files = imageURLs(board)
    guard !files.isEmpty || board.availableType(from: [.png, .tiff]) != nil else { return false }
    guard !hasMarkedText() else { return true }
    guard images.base != nil else {
      let alert = NSAlert()
      alert.messageText = tr("Save this document before adding images.", "请先保存文档，再插入图片。")
      alert.runModal()
      return true
    }
    do {
      var paths = [String]()
      if files.isEmpty {
        if let data = board.data(forType: .png) {
          paths.append(try images.save(data, ext: "png"))
        } else if let data = board.data(forType: .tiff) {
          paths.append(try images.save(data, ext: "tiff"))
        }
      } else {
        for url in files {
          paths.append(
            try images.save(
              Data(contentsOf: url, options: .mappedIfSafe), ext: url.pathExtension.lowercased()))
        }
      }
      guard !paths.isEmpty else { return false }
      let start = content.lineRange(for: NSMakeRange(range.location, 0)).location
      let prefix = start == range.location ? "" : newline
      replace(range, prefix + paths.joined(separator: newline) + newline)
    } catch { NSApp.presentError(error) }
    return true
  }
  override func paste(_ sender: Any?) {
    if NSPasteboard.general.string(forType: .string) != nil && imageURLs(.general).isEmpty {
      super.paste(sender)
      return
    }
    if !insertImages(.general, at: selectedRange()) { super.paste(sender) }
  }
}
