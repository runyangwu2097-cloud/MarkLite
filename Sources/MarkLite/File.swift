import CryptoKit
import Foundation

struct FileFormat {
  var encoding = String.Encoding.utf8
  var prefix = Data()
  var fingerprint: SHA256.Digest?
  mutating func decode(_ data: Data) throws -> String {
    var format = FileFormat()
    for (bytes, enc) in [
      ([UInt8](arrayLiteral: 239, 187, 191), String.Encoding.utf8),
      ([255, 254], .utf16LittleEndian), ([254, 255], .utf16BigEndian),
    ] where data.starts(with: bytes) {
      format.prefix = Data(bytes)
      format.encoding = enc
      break
    }
    guard let value = String(data: data.dropFirst(format.prefix.count), encoding: format.encoding),
      !value.utf8.contains(0), try format.encode(value) == data
    else { throw CocoaError(.fileReadInapplicableStringEncoding) }
    format.fingerprint = SHA256.hash(data: data)
    self = format
    return value
  }
  func encode(_ value: String) throws -> Data {
    guard let bytes = value.data(using: encoding) else {
      throw CocoaError(.fileWriteInapplicableStringEncoding)
    }
    return prefix + bytes
  }
  func check(_ url: URL) throws {
    if let fingerprint, try SHA256.hash(data: Data(contentsOf: url)) != fingerprint {
      throw NSError(
        domain: "MarkLite", code: 1,
        userInfo: [
          NSLocalizedDescriptionKey:
            tr("File changed on disk. Use Save As to keep your edits.", "文件已被外部修改，请另存为。")
        ])
    }
  }
}
