import Foundation

struct Heading: Equatable {
  let title: String
  var offset: Int
  let level: Int
}
struct Index {
  var headings = [Heading]()
  var breaks = [Int]()
  func lower(_ p: Int) -> Int {
    var start = 0
    var end = breaks.count
    while start < end {
      let mid = (start + end) / 2
      if breaks[mid] < p { start = mid + 1 } else { end = mid }
    }
    return start
  }
  func line(at p: Int) -> Int { lower(p) + 1 }
  var fences = [Int]()
  private static let markers = try! NSRegularExpression(
    pattern: #"(?m)^ {0,3}(?:(#{1,6})[ \t]+([^\r\n]+)|```|~~~)"#)
  mutating func update(_ text: NSString, range: NSRange, delta: Int) {
    let end = NSMaxRange(range) - delta
    let a = lower(range.location)
    let b = lower(end)
    if delta != 0 { for i in b..<breaks.count { breaks[i] += delta } }
    var offsets = [Int]()
    var cursor = range.location
    while cursor < NSMaxRange(range) {
      var next = 0
      var body = 0
      text.getLineStart(nil, end: &next, contentsEnd: &body, for: NSMakeRange(cursor, 0))
      if next > body { offsets.append(next - 1) }
      cursor = next
    }
    breaks.replaceSubrange(a..<b, with: offsets)
    let firstHeading = headings.firstIndex { $0.offset >= range.location } ?? headings.count
    let afterHeading = headings[firstHeading...].firstIndex { $0.offset >= end } ?? headings.count
    var replacements = [Heading]()
    fences.removeAll { $0 >= range.location && $0 < end }
    if delta != 0 { for i in afterHeading..<headings.count { headings[i].offset += delta } }
    for i in fences.indices where fences[i] >= end { fences[i] += delta }
    for m in Self.markers.matches(
      in: text.substring(with: range), range: NSMakeRange(0, range.length))
    {
      if m.range(at: 1).location == NSNotFound {
        fences.append(range.location + m.range.location)
      } else {
        replacements.append(
          Heading(
            title: text.substring(
              with: NSMakeRange(range.location + m.range(at: 2).location, m.range(at: 2).length)),
            offset: range.location + m.range.location, level: m.range(at: 1).length))
      }
    }
    headings.replaceSubrange(firstHeading..<afterHeading, with: replacements)
    fences.sort()
  }
  func openingFence(_ offset: Int) -> Int? {
    var lo = 0
    var hi = fences.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if fences[mid] < offset { lo = mid + 1 } else { hi = mid }
    }
    if lo % 2 == 1 { return fences[lo - 1] }
    return lo < fences.count && fences[lo] == offset ? fences[lo] : nil
  }
  func code(_ offset: Int) -> Bool {
    openingFence(offset) != nil
  }
  var outline: [Heading] { headings.filter { !code($0.offset) } }
}
