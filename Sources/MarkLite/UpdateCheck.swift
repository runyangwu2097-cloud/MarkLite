import Foundation

enum UpdateCheck {
  static let releases = "https://github.com/runyangwu2097-cloud/MarkLite/releases"
  static let latest = URL(string: releases + "/latest")!

  static func components(_ version: String) throws -> [Int] {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3 else { throw URLError(.cannotParseResponse) }
    return try parts.map { part in
      guard let n = Int(part), n >= 0, String(n) == part else {
        throw URLError(.cannotParseResponse)
      }
      return n
    }
  }

  static func newer(_ remote: String, than local: String) throws -> Bool {
    try components(local).lexicographicallyPrecedes(components(remote))
  }

  static func version(from response: URLResponse) throws -> String {
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
      let url = http.url, url.lastPathComponent.hasPrefix("v"),
      url.absoluteString == releases + "/tag/" + url.lastPathComponent
    else { throw URLError(.badServerResponse) }
    let version = String(url.lastPathComponent.dropFirst())
    _ = try components(version)
    return version
  }

  // Explicit user action only. No document data, credentials, persistent
  // cookies or dependency on the anonymous GitHub REST API quota.
  static func fetch() async throws -> String {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.timeoutIntervalForResource = 18
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    var request = URLRequest(
      url: latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
    request.httpMethod = "HEAD"
    let (_, response) = try await session.data(for: request)
    return try version(from: response)
  }
}
