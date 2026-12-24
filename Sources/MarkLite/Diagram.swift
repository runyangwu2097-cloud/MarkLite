import AppKit

// Only self-contained vector shapes and text are needed for offline diagrams.
// Validate a bounded UTF-8 document before handing any bytes to the image decoder.
private final class DiagramReader: NSObject, XMLParserDelegate {
  private let elements: Set<String> = [
    "svg", "g", "rect", "path", "line", "polyline", "polygon", "circle", "ellipse", "text", "tspan",
    "title", "desc",
  ]
  private let attributes: Set<String> = [
    "xmlns", "viewBox", "width", "height", "x", "y", "x1", "y1", "x2", "y2", "cx", "cy", "r", "rx",
    "ry", "d", "points", "fill", "fill-rule", "stroke", "stroke-width", "stroke-linecap",
    "stroke-linejoin", "stroke-dasharray", "transform", "opacity", "fill-opacity", "stroke-opacity",
    "font-size", "font-family", "font-weight", "text-anchor", "dominant-baseline", "dx", "dy",
  ]
  private var count = 0, depth = 0
  private(set) var ratio: CGFloat?
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes values: [String: String]
  ) {
    count += 1
    depth += 1
    guard count <= 10000, depth <= 40, elements.contains(name), (count == 1) == (name == "svg"),
      attributes.isSuperset(of: values.keys),
      values["xmlns"] == nil || values["xmlns"] == "http://www.w3.org/2000/svg"
    else {
      parser.abortParsing()
      return
    }
    if count == 1, let width = Double(values["width"] ?? ""),
      let height = Double(values["height"] ?? ""), width >= 1, height >= 1,
      max(width, height) <= 16384
    {
      ratio = height / width
    }
    for key in ["fill", "stroke"] {
      if let paint = values[key],
        paint.range(
          of: #"^(#[0-9a-fA-F]{3,8}|[A-Za-z]+|rgba?\([0-9.,% ]+\))$"#, options: .regularExpression)
          == nil
      {
        parser.abortParsing()
        return
      }
    }
  }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) { depth -= 1 }
  func accepts(_ data: Data) -> Bool {
    guard data.count <= 2_000_000, let xml = String(data: data, encoding: .utf8),
      !xml.contains("<!"), !xml.contains("<?"), !xml.utf8.contains(0)
    else { return false }
    let parser = XMLParser(data: data)
    parser.delegate = self
    parser.shouldResolveExternalEntities = false
    return parser.parse() && count > 0 && depth == 0
  }
}
extension Images {
  static func diagramRatio(_ data: Data) -> CGFloat? {
    let reader = DiagramReader()
    return reader.accepts(data) ? reader.ratio : nil
  }
  static func vectorPreview(_ url: URL) -> NSImage? {
    guard url.pathExtension.lowercased() == "svg",
      let meta = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
      meta.isRegularFile == true, let count = meta.fileSize, count <= 2_000_000,
      let data = try? Data(contentsOf: url)
    else { return nil }
    return validatedDiagram(data)
  }
  private static func validatedDiagram(_ data: Data) -> NSImage? {
    guard DiagramReader().accepts(data), let image = NSImage(data: data) else { return nil }
    let size = image.size
    guard size.width > 0, size.height > 0, max(size.width, size.height) <= 16384 else { return nil }
    return image
  }
  static func diagram(_ data: Data, pixels: Int = 1400, targetWidth: Int? = nil) -> CGImage? {
    guard let image = validatedDiagram(data) else { return nil }
    let size = image.size
    let scale: CGFloat
    if let targetWidth {
      // Spend the same pixel budget on portrait diagrams instead of
      // shrinking them to a fixed short height and enlarging them again.
      let budget: CGFloat = 2048 * 1904
      scale = min(
        CGFloat(min(2048, targetWidth)) / size.width, 8192 / size.height,
        sqrt(budget / (size.width * size.height)))
    } else {
      scale = CGFloat(pixels) / max(size.width, size.height)
    }
    let width = max(1, Int((size.width * scale).rounded()))
    let height = max(1, Int((size.height * scale).rounded()))
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: rep)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true
    image.draw(in: NSMakeRect(0, 0, CGFloat(width), CGFloat(height)))
    if targetWidth != nil {
      context.cgContext.flush()
      enhanceDiagramEdges(rep)
    }
    return rep.cgImage
  }

  // Only process the generated RGBA thumbnail, never the source or zoom view.
  // Clamp to the local color range so black text doesn't acquire a white halo.
  // Two scanlines keep the original neighbors available during in-place writes.
  private static func enhanceDiagramEdges(_ rep: NSBitmapImageRep) {
    let width = rep.pixelsWide
    let height = rep.pixelsHigh
    let stride = rep.bytesPerRow
    guard width > 2, height > 2, let data = rep.bitmapData else { return }
    var above = [UInt8](repeating: 0, count: stride)
    var current = above
    above.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: data, count: stride) }
    for y in 1..<(height - 1) {
      let row = data.advanced(by: y * stride)
      let below = row.advanced(by: stride)
      current.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: row, count: stride) }
      for x in 1..<(width - 1) {
        let i = x * 4
        guard current[i + 3] == 255, above[i + 3] == 255, below[i + 3] == 255,
          current[i - 1] == 255, current[i + 7] == 255
        else { continue }
        if current[i] == above[i] && current[i] == below[i] && current[i] == current[i - 4]
          && current[i] == current[i + 4]
          && current[i + 1] == above[i + 1] && current[i + 1] == below[i + 1]
          && current[i + 1] == current[i - 3] && current[i + 1] == current[i + 5]
          && current[i + 2] == above[i + 2] && current[i + 2] == below[i + 2]
          && current[i + 2] == current[i - 2] && current[i + 2] == current[i + 6]
        {
          continue
        }
        for c in i..<(i + 3) {
          let a = Int(above[c])
          let b = Int(below[c])
          let l = Int(current[c - 4])
          let r = Int(current[c + 4])
          let v = Int(current[c])
          let sharpened = v + (4 * v - a - b - l - r) / 5
          row[c] = UInt8(min(max(v, a, b, l, r), max(min(v, a, b, l, r), sharpened)))
        }
      }
      swap(&above, &current)
    }
  }
}
