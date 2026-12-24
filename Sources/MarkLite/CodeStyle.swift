import AppKit

extension Editor {
  private static let cTokens = try! NSRegularExpression(
    pattern:
      #"(//.*|/\*.*?(?:\*/|$))|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|(#\s*\w+|\b(?:int|char|short|long|float|double|void|bool|u?int(?:8|16|32|64)_t|size_t|const|static|extern|volatile|unsigned|signed|if|else|while|for|return|continue|break|do|switch|case|default|struct|enum|union|typedef|sizeof|goto|inline|NULL|true|false)\b)|(\b\w+(?=\s*\())|\b(?:0x[\da-fA-F]+|\d+(?:\.\d+)?)[uUlL]*\b"#
  )
  private static let shellTokens = try! NSRegularExpression(
    pattern:
      #"(#.*)|("(?:\\.|[^"\\])*"|'[^']*')|(\b(?:include|ifeq|ifneq|endif|then|elif|fi|done|for|in|export|override|define|if|else|do|while|case|esac|echo|make|cd|set|exit)\b)|(\$\([^)]+\)|\$\{[^}]+\}|\$\w+|\b\w+(?=\s*[?:+]?=))|\b\d+\b"#
  )
  func highlight(_ line: NSRange, _ value: String, _ store: NSTextStorage, sourceOffset: Int) {
    guard let opening = index.openingFence(sourceOffset) else { return }
    let language = content.substring(with: content.lineRange(for: NSMakeRange(opening, 0)))
      .trimmingCharacters(in: CharacterSet(charactersIn: "`~ \r\n\t")).lowercased()
    if ["plaintext", "text", "txt"].contains(language) { return }
    let pattern: NSRegularExpression
    switch language {
    case "c", "cpp", "h", "c++": pattern = Self.cTokens
    case "bash", "sh", "shell", "make", "makefile", "zsh": pattern = Self.shellTokens
    default: pattern = Self.syntax
    }
    for m in pattern.matches(in: value, range: NSMakeRange(0, line.length)) {
      let color: NSColor
      if pattern === Self.syntax {
        if m.range(at: 1).location != NSNotFound {
          let first = (value as NSString).character(at: m.range.location)
          color = first == 47 || first == 35 ? .secondaryLabelColor : .systemRed
        } else {
          color = m.range(at: 2).location != NSNotFound ? .systemPurple : .systemBlue
        }
      } else if m.range(at: 1).location != NSNotFound {
        color = .secondaryLabelColor
      } else if m.range(at: 2).location != NSNotFound {
        color = Reading.string
      } else if m.range(at: 3).location != NSNotFound {
        color = Reading.keyword
      } else if m.range(at: 4).location != NSNotFound {
        color = Reading.function
      } else {
        color = Reading.number
      }
      store.addAttribute(
        .foregroundColor, value: color,
        range: NSMakeRange(line.location + m.range.location, m.range.length))
    }
  }
}
