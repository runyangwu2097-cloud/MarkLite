import AppKit
import ImageIO

final class Images {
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
  private var widths = [URL: Int]()
  private var loading = Set<URL>()
  private var ratios = [URL: CGFloat]()
  private var failed = Set<URL>()
  private var generation = 0
  init() {
    cache.totalCostLimit = 36 * 1024 * 1024
    cache.countLimit = 20
  }
  func purge() {
    generation += 1
    cache.removeAllObjects()
    widths.removeAll()
    failed.removeAll()
    loading.removeAll()
  }
  static func valid(_ name: String) -> Bool {
    !name.isEmpty && name.range(of: #"^[\p{L}\p{N}_-]+$"#, options: .regularExpression) != nil
  }
  func local(_ path: String) -> URL? {
    guard let base, !path.contains(":"), !path.hasPrefix("/"), !path.isEmpty else { return nil }
    let root = base.resolvingSymlinksInPath()
    let target = root.appendingPathComponent(path.removingPercentEncoding ?? path)
      .standardizedFileURL.resolvingSymlinksInPath()
    guard target.path.hasPrefix(root.path + "/"),
      (Self.supported + ["svg"]).contains(target.pathExtension.lowercased())
    else { return nil }
    return target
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
    return CGImageSourceCreateThumbnailAtIndex(
      src, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
      ] as CFDictionary)
  }
  func height(for path: String, width: CGFloat) -> CGFloat {
    guard let url = local(path), let ratio = ratios[url] else { return 190 }
    return min(4096, max(70, ceil(width * ratio) + 8))
  }
  func preview(_ url: URL, width: CGFloat = 1024, redraw: @escaping () -> Void) -> NSImage? {
    let pixels =
      url.pathExtension.lowercased() == "svg" ? min(2048, max(2, Int(width.rounded()) * 2)) : 2048
    let cached = cache.object(forKey: url as NSURL)
    if let cached, widths[url] == pixels { return cached }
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
          self.ratios[url] = CGFloat(image.height) / CGFloat(image.width)
          self.cache.setObject(
            NSImage(cgImage: image, size: .zero), forKey: url as NSURL,
            cost: image.bytesPerRow * image.height)
        } else {
          if self.failed.count > 256 { self.failed.removeAll() }
          self.failed.insert(url)
        }
        redraw()
      }
    }
    return cached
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
  func drawImageLine(_ range: NSRange, in box: NSRect) {
    guard box.intersects(visibleRect) else { return }
    let text = content.substring(with: range)
    guard let match = Self.imageLine.firstMatch(in: text, range: NSMakeRange(0, range.length))
    else { return }
    let path = (text as NSString).substring(with: match.range(at: 2))
    let alt = (text as NSString).substring(with: match.range(at: 1))
    var message = tr("Local relative images only", "仅预览文档目录内的本地图片")
    if let url = images.local(path) {
      images.observed?(url)
      if let image = images.preview(
        url, width: box.width,
        redraw: { [weak self] in
          guard let self else { return }
          if abs(self.images.height(for: path, width: self.inkWidth) - box.height) > 1 {
            self.repaintAll = true
            self.requestViewportPaint()
          }
          self.needsDisplay = true
        })
      {
        let scale = min(box.width / image.size.width, (box.height - 8) / image.size.height)
        let w = min(box.width, image.size.width * scale)
        let h = image.size.height * scale
        image.draw(
          in: NSMakeRect(box.midX - w / 2, round(box.midY - h / 2), w, round(h)),
          from: .zero,
          operation: .sourceOver, fraction: 1, respectFlipped: true,
          hints: [.interpolation: NSImageInterpolation.high.rawValue])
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
