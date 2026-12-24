import AppKit

// Rows retain their coordinates at the last full composition. A Fenwick tree
// stores suffix shifts, so a change near the top need not rewrite every row.
struct PageRows: RandomAccessCollection {
  private struct Shift {
    var y: CGFloat = 0
    var characters = 0
  }
  private var base: [PageRow]
  private var shifts = [Shift]()
  init(_ rows: [PageRow] = []) {
    base = rows
  }
  var startIndex: Int { 0 }
  var endIndex: Int { base.count }

  private func shift(at index: Int) -> Shift {
    var result = Shift()
    var i = index
    while i > 0 && !shifts.isEmpty {
      result.y += shifts[i].y
      result.characters += shifts[i].characters
      i -= i & -i
    }
    return result
  }

  subscript(index: Int) -> PageRow {
    var row = base[index]
    if !shifts.isEmpty {
      let delta = shift(at: index)
      row.box.origin.y += delta.y
      row.range.location += delta.characters
      row.heading?.offset += delta.characters
    }
    return row
  }

  // Tree slot i+1 affects rows strictly after row i.
  private mutating func moveFollowing(_ index: Int, by delta: Shift) {
    var i = index + 1
    guard i < base.count, delta.y != 0 || delta.characters != 0 else { return }
    if shifts.isEmpty { shifts = Array(repeating: Shift(), count: base.count) }
    while i < base.count {
      shifts[i].y += delta.y
      shifts[i].characters += delta.characters
      i += i & -i
    }
  }

  mutating func edit(_ index: Int, delta: Int) {
    base[index].range.length += delta
    moveFollowing(index, by: Shift(characters: delta))
  }

  mutating func resize(_ index: Int, height: CGFloat) {
    let delta = height - base[index].box.height
    base[index].box.size.height = height
    moveFollowing(index, by: Shift(y: delta))
  }

  mutating func replaceLayout(_ index: Int, with row: PageRow) {
    let previous = base[index]
    base[index] = row
    base[index].box.origin = previous.box.origin
    base[index].range = previous.range
    base[index].heading = previous.heading
    moveFollowing(index, by: Shift(y: row.box.height - previous.box.height))
  }
}
