import AppKit

let dir = CommandLine.arguments[1]
for n in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = n * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let tile = NSBezierPath(roundedRect: NSMakeRect(95, 95, 834, 834), xRadius: 188, yRadius: 188)
    NSGradient(
      starting: NSColor(srgbRed: 0.06, green: 0.58, blue: 0.55, alpha: 1),
      ending: NSColor(srgbRed: 0.03, green: 0.21, blue: 0.29, alpha: 1))!.draw(in: tile, angle: -65)
    let mark = NSBezierPath()
    mark.move(to: NSMakePoint(296, 345))
    for (x, y) in [(296, 670), (510, 460), (726, 670), (726, 452)] {
      mark.line(to: NSMakePoint(CGFloat(x), CGFloat(y)))
    }
    mark.lineWidth = 82
    mark.lineJoinStyle = .round
    mark.lineCapStyle = .round
    NSColor.white.setStroke()
    mark.stroke()
    NSColor(srgbRed: 0.72, green: 1, blue: 0.79, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSMakeRect(476, 303, 292, 76), xRadius: 38, yRadius: 38).fill()
    let name = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: dir + "/" + name))
  }
}
