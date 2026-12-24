import AppKit

// Only row indices are stable when an earlier image or paragraph changes size.
struct PageImages {
  private var ordered = [Int]()
  private var byURL = [URL: [Int]]()
  private var previousTop: CGFloat = 0
  private var descending = true

  init(_ rows: PageRows = PageRows()) {
    for i in rows.indices {
      if let url = rows[i].image {
        ordered.append(i)
        byURL[url, default: []].append(i)
      }
    }
  }

  subscript(url: URL) -> [Int] { byURL[url] ?? [] }

  mutating func nearby(_ rect: CGRect, in rows: PageRows) -> [Int] {
    guard !ordered.isEmpty else { return [] }
    if rect.minY != previousTop { descending = rect.minY > previousTop }
    previousTop = rect.minY
    let start = rect.minY - rect.height * (descending ? 1 : 2)
    let end = rect.maxY + rect.height * (descending ? 2 : 1)
    var l = 0
    var h = ordered.count
    while l < h {
      let m = (l + h) / 2
      if rows[ordered[m]].box.maxY <= start { l = m + 1 } else { h = m }
    }
    var above = [Int]()
    var visible = [Int]()
    var below = [Int]()
    for i in ordered[l...] {
      let box = rows[i].box
      if box.minY >= end { break }
      if box.maxY <= rect.minY {
        above.append(i)
      } else if box.minY >= rect.maxY {
        below.append(i)
      } else {
        visible.append(i)
      }
    }
    return descending ? visible + below + above.reversed() : visible + above.reversed() + below
  }
}
