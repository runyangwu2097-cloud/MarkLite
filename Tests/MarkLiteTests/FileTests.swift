import Foundation

struct FileTests {
  func testRoundTrip() throws {
    var f = FileFormat()
    for s in [
      "", "中文😄  \n\n", "a\r\nb\r\n", "e\u{301}\r中文\n", String(repeating: "段落\r\n", count: 100000),
    ] {
      for data in [Data(s.utf8), Data([239, 187, 191]) + Data(s.utf8), s.data(using: .utf16)!] {
        let t = try f.decode(data)
        precondition(t == s)
        let encoded = try f.encode(t)
        precondition(encoded == data)
      }
    }
    precondition((try? f.decode(Data([255]))) == nil)
  }
  func testConflict() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("old".utf8).write(to: url, options: .withoutOverwriting)
    var f = FileFormat()
    _ = try f.decode(Data(contentsOf: url))
    try f.check(url)
    try Data("new".utf8).write(to: url)
    do {
      try f.check(url)
      fatalError()
    } catch {}
  }
}
