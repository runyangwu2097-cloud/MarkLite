import AppKit

// Runs inside the signed binary before installing the app delegate. No window
// ordering, user documents, recent files, clipboard or recovery scan.
@MainActor func checkEditor() throws -> Bool {
  let doc = MarkDocument()
  let source = String(repeating: "## 海岸\r\n中文 **组合输入** 👋🏽\r\n\r\n", count: 4200)
  try doc.read(from: Data(source.utf8), ofType: "Markdown")
  doc.makeWindowControllers()
  defer { doc.close() }
  let editor = doc.editor
  guard editor.window?.isVisible == false else { return false }
  let selected = editor.content.range(of: "组合输入")
  guard selected.location != NSNotFound else { return false }
  editor.setSelectedRange(selected)
  editor.toggle()
  editor.toggle()
  guard editor.selectedRange() == selected else { return false }
  editor.setSelectedRange(NSMakeRange(0, 0))
  let missing = NSMakeRange(NSNotFound, 0)
  for part in ["z", "zh", "zhong"] {
    editor.setMarkedText(
      part, selectedRange: NSMakeRange(part.utf16.count, 0), replacementRange: missing)
    guard editor.composing else { return false }
  }
  editor.insertText("中", replacementRange: missing)
  let actual = try doc.data(ofType: "Markdown")
  return !editor.composing && actual == Data(("中" + source).utf8)
    && editor.window?.isVisible == false
}
