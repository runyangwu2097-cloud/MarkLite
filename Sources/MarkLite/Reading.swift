import AppKit

enum Reading {
  private static func pair(_ light: Int, _ dark: Int) -> NSColor {
    NSColor(name: nil) { appearance in
      let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      return NSColor(
        srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
  }
  static let ink = pair(0x313639, 0xDEDFe1)
  static let heading = pair(0x171B1E, 0xFAFAFA)
  static let accent = pair(0x106961, 0x79D5C1)
  static let paper = pair(0xFFFFFF, 0x202123)
  static let code = pair(0xF4F6F7, 0x2B2E31)
  static let inline = pair(0x994326, 0xFFB795)
  static let string = pair(0xA83F31, 0xFFA38C)
  static let keyword = pair(0x8535A3, 0xDCA3FF)
  static let function = pair(0x355FA9, 0x94BFFF)
  static let number = pair(0x0C7064, 0x77DCCC)
  static let panel = pair(0xF5F5F4, 0x28292B)
}
final class WritingPane: NSView {
  override func draw(_ dirtyRect: NSRect) {
    Reading.paper.setFill()
    dirtyRect.fill()
  }
}
final class NavigationPane: NSView {
  override func draw(_ dirtyRect: NSRect) {
    Reading.panel.setFill()
    dirtyRect.fill()
  }
}
