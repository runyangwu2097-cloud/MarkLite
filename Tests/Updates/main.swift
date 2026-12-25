import Foundation

let valid = UpdateCheck.releases + "/tag/v0.5.3"
func version(_ link: String, _ status: Int = 200) -> String? {
  try? UpdateCheck.version(
    from: HTTPURLResponse(
      url: URL(string: link)!, statusCode: status, httpVersion: nil, headerFields: nil)!)
}
require(version(valid) == "0.5.3")
require(version(valid, 403) == nil && version(valid, 404) == nil)
for link in [
  valid + "-beta", valid + "/evil", valid + "?a", valid + ".1",
  valid.replacingOccurrences(of: "github.com", with: "example.org"),
  UpdateCheck.latest.absoluteString,
] {
  require(version(link) == nil, link)
}
require(try UpdateCheck.newer("0.10.0", than: "0.9.9"))
require(try !UpdateCheck.newer("0.5.3", than: "0.5.3"))
require(try !UpdateCheck.newer("0.5.2", than: "0.5.3"))
print("PASS update versions, redirects and HTTP failures")
if CommandLine.arguments.contains("--live") {
  print("Latest GitHub release", try await UpdateCheck.fetch())
}
