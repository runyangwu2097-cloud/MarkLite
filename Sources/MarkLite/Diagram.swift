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
  static func diagram(_ data: Data, pixels: Int = 1400, targetWidth: Int? = nil) -> CGImage? {
    guard DiagramReader().accepts(data), let image = NSImage(data: data) else { return nil }
    let size = image.size
    guard size.width > 0, size.height > 0, max(size.width, size.height) <= 16384 else { return nil }
    let scale: CGFloat
    if let targetWidth {
      scale = min(CGFloat(targetWidth) / size.width, 1904 / size.height)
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
    return rep.cgImage
  }
}
