import AppKit
import CryptoKit

// Never persist the file path, heading text, or document contents.
private struct ReadingRecord: Codable {
  let file: String
  let offset: Int
  let displacement: CGFloat
  let section: String?
  let distance: Int
  let folds: [String]

  static func key(_ value: String) -> String {
    Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
  }

  static func headings(_ index: Index) -> [(String, Int)] {
    var counts = [String: Int]()
    return index.outline.map { h in
      let label = String(h.level) + ":" + h.title
      counts[label, default: 0] += 1
      return (key(label + ":" + String(counts[label]!)), h.offset)
    }
  }

  static let storage = "MarkLite.ReadingHistory.v1"
  static func read(_ defaults: UserDefaults) -> [Self] {
    guard let data = defaults.data(forKey: storage) else { return [] }
    return (try? PropertyListDecoder().decode([Self].self, from: data)) ?? []
  }
}

extension MarkDocument {
  func rememberReading(in defaults: UserDefaults = .standard) {
    guard let url = fileURL, url.isFileURL, page.shown, !page.rows.isEmpty,
      !page.visibleRect.isEmpty
    else { return }
    let key = ReadingRecord.key(url.standardizedFileURL.path)
    let headings = ReadingRecord.headings(session.index)
    let point = page.anchor()
    let section = headings.last { $0.1 <= point.0 }
    let record = ReadingRecord(
      file: key, offset: point.0, displacement: point.1,
      section: section?.0, distance: point.0 - (section?.1 ?? 0),
      folds: headings.compactMap { editor.folded.contains($0.1) ? $0.0 : nil })
    let old = ReadingRecord.read(defaults).filter { $0.file != key }
    if let data = try? PropertyListEncoder().encode([record] + old.prefix(63)) {
      defaults.set(data, forKey: ReadingRecord.storage)
    }
  }

  func rememberedPosition(in defaults: UserDefaults = .standard) -> (Int, CGFloat)? {
    guard let url = fileURL, url.isFileURL else { return nil }
    let key = ReadingRecord.key(url.standardizedFileURL.path)
    guard let record = ReadingRecord.read(defaults).first(where: { $0.file == key }),
      record.displacement.isFinite
    else { return nil }
    let headings = ReadingRecord.headings(session.index)
    let folded = Set(record.folds)
    editor.folded = Set(headings.compactMap { folded.contains($0.0) ? $0.1 : nil })
    if !editor.folded.isEmpty || !editor.hiddenSections.isEmpty { editor.updateFolds() }
    var offset = record.offset
    if let section = headings.first(where: { $0.0 == record.section }) {
      offset = section.1 + min(session.content.length, max(0, record.distance))
    }
    return (min(session.content.length, max(0, offset)), record.displacement)
  }
}
