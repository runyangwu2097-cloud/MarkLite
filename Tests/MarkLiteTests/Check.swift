import Foundation

func require(
  _ ok: Bool, _ reason: String = "check failed", file: StaticString = #fileID, line: UInt = #line
) {
  guard ok else { fail("\(file):\(line) \(reason)") }
}
func fail(_ reason: String) -> Never {
  fputs("FAIL \(reason)\n", stderr)
  exit(EXIT_FAILURE)
}
