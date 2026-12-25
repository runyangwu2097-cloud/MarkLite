import AppKit

InterfaceLanguage.migrate()
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let delegate = App()
app.delegate = delegate
let expected = CommandLine.arguments.last!
@MainActor func checkLanguage() throws {
  let choice: InterfaceLanguage =
    expected == "en" ? .english : expected == "zh" ? .chinese : .system
  let system =
    UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"]
    as? [String]
  let chinese = choice == .chinese || (choice == .system && system?.first?.hasPrefix("zh") == true)
  let open = NSOpenPanel()
  let save = NSSavePanel()
  print(expected, Bundle.main.preferredLocalizations, open.prompt ?? "", save.prompt ?? "")
  require(InterfaceLanguage.selected == choice)
  require(InterfaceLanguage.usesChinese == chinese)
  require(Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == chinese)
  require(!open.isVisible && !save.isVisible)
  if choice != .system {
    require(open.prompt == (chinese ? "打开" : "Open"), "open panel")
    require(save.prompt == (chinese ? "保存" : "Save"), "save panel")
  }
  let docs = NSDocumentController.shared
  let d = try docs.openUntitledDocumentAndDisplay(false) as! MarkDocument
  d.initial = "# Guide\n" + String(repeating: "中文 **test**\n", count: 300)
  d.makeWindowControllers()
  d.editor.leaveMarkup(nil)
  d.showPage()
  d.page.restore((d.page.rows[40].range.location, 0))
  d.page.edit(at: d.page.rows[41].range.location)
  let field = d.page.input!
  field.insertText("新增", replacementRange: NSMakeRange(NSNotFound, 0))
  d.updateChangeCount(.changeDone)
  let text = d.editor.string
  require(text.contains("新增") && d.isDocumentEdited)
  let top = d.page.visibleRect.minY
  let caret = field.selectedRange()
  field.setMarkedText(
    "zhong", selectedRange: NSMakeRange(5, 0), replacementRange: NSMakeRange(NSNotFound, 0))
  let markedSelection = field.selectedRange()
  func choose(_ option: InterfaceLanguage) {
    let submenu = NSApp.mainMenu!.items[0].submenu!.items.first { $0.submenu != nil }!.submenu!
    require(submenu.items.filter { $0.state == .on }.count == 1)
    let item = submenu.items.first { $0.tag == option.rawValue }!
    delegate.language(item)
    require(InterfaceLanguage.selected == option)
    let zh = InterfaceLanguage.usesChinese
    require(
      zh == (option == .chinese || (option == .system && system?.first?.hasPrefix("zh") == true)),
      "language did not update")
    require(d.tabs.label(forSegment: 1) == (zh ? "大纲" : "Outline"))
    require(d.mode.label(forSegment: 1) == (zh ? "源码" : "Source"))
    require(NSApp.mainMenu!.items[1].title == (zh ? "文件" : "File"))
    require(d.editor.string == text && d.isDocumentEdited && d.page.input === field)
    require(
      field.hasMarkedText() && field.selectedRange() == markedSelection
        && d.page.visibleRect.minY == top)
    require(!d.editor.window!.isVisible)
    require(
      system == UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[
        "AppleLanguages"] as? [String])
  }
  choose(.english)
  choose(.chinese)
  choose(.system)
  choose(expected == "start" ? .english : expected == "en" ? .chinese : .system)
  field.insertText("中", replacementRange: NSMakeRange(NSNotFound, 0))
  require(!field.hasMarkedText() && field.selectedRange().location == caret.location + 1)
  require(d.editor.string.contains("新增中"))
  d.close()
  print("PASS", expected)
}
Task { @MainActor in
  do { try checkLanguage() } catch { fail(String(describing: error)) }
  exit(0)
}
app.run()
