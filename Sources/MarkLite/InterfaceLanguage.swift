import AppKit

enum InterfaceLanguage: Int, CaseIterable {
  case system, chinese, english

  var label: String {
    switch self {
    case .system: return tr("Follow System", "跟随系统")
    case .chinese: return "简体中文"
    case .english: return "English"
    }
  }

  private static let key = "AppleLanguages"

  // Read only the app domain here. The inherited global value is not an override.
  static var selected: Self {
    guard let id = Bundle.main.bundleIdentifier,
      let languages = UserDefaults.standard.persistentDomain(forName: id)?[key] as? [String],
      let first = languages.first
    else { return .system }
    if first.hasPrefix("zh") { return .chinese }
    if first.hasPrefix("en") { return .english }
    return .system
  }

  static var usesChinese: Bool {
    let defaults = UserDefaults.standard
    let preferred =
      defaults.string(forKey: "Interface") ?? defaults.stringArray(forKey: key)?.first ?? Locale
      .preferredLanguages.first ?? "en"
    return preferred.hasPrefix("zh")
  }

  // AppleLanguages in this application's domain also selects the localization
  // of system-provided panels when AppKit starts. Never write the global domain.
  func save() {
    let defaults = UserDefaults.standard
    switch self {
    case .system: defaults.removeObject(forKey: Self.key)
    case .chinese: defaults.set(["zh-Hans"], forKey: Self.key)
    case .english: defaults.set(["en"], forKey: Self.key)
    }
    defaults.removeObject(forKey: "Interface")
  }

  static func migrate() {
    guard let id = Bundle.main.bundleIdentifier,
      let old = UserDefaults.standard.persistentDomain(forName: id)?["Interface"] as? String
    else { return }
    if selected == .system, ["en", "zh"].contains(old) {
      (old == "en" ? Self.english : Self.chinese).save()
    } else {
      UserDefaults.standard.removeObject(forKey: "Interface")
    }
  }
}

func tr(_ en: String, _ zh: String) -> String {
  InterfaceLanguage.usesChinese ? zh : en
}
