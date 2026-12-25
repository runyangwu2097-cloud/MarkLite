import AppKit

if !CommandLine.arguments.contains("--check-editor") { InterfaceLanguage.migrate() }
let app = NSApplication.shared
if CommandLine.arguments.contains("--check-editor") {
  app.setActivationPolicy(.prohibited)
  do {
    guard try MainActor.assumeIsolated({ try checkEditor() }) else { exit(1) }
    print(
      "PASS editor", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "dev"
    )
    exit(0)
  } catch {
    print(error)
    exit(1)
  }
}
let delegate = App()
app.delegate = delegate
#if MEASURE
  app.setActivationPolicy(.accessory)
#else
  app.setActivationPolicy(.regular)
#endif
app.run()
