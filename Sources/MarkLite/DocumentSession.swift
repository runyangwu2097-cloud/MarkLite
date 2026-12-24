import AppKit

// One session per document. The native undo manager and input method keep
// using the original storage. The reader never maintains a second source.
@MainActor
final class DocumentSession {
  private let storage: NSTextStorage
  let images = Images()
  private(set) var index = Index()
  private(set) var revision: UInt = 0
  var content: NSString { storage.mutableString }

  init(storage: NSTextStorage) {
    self.storage = storage
  }

  func reload() {
    revision &+= 1
    index = Index()
    index.update(content, range: NSMakeRange(0, content.length), delta: content.length)
  }

  // Include both sides of a line break when editing across a boundary.
  func changed(_ range: NSRange, delta: Int) -> NSRange {
    revision &+= 1
    let start = max(0, range.location - 1)
    let end = min(content.length, NSMaxRange(range) + 1)
    let lines = content.lineRange(for: NSMakeRange(start, end - start))
    index.update(content, range: lines, delta: delta)
    return lines
  }
}
