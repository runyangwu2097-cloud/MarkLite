import AppKit

extension MindMap: NSTextFieldDelegate {
  func beginInput(
    _ placeholder: String, initial: String = "", child: Bool = false,
    inserting: Bool = false, commit: @escaping (String) -> Void
  ) {
    guard input == nil else {
      if let input { window?.makeFirstResponder(input) }
      return
    }
    let anchor = canvas.boxes[selected] ?? NSMakeRect(36, 36, 0, 38)
    var x = anchor.minX
    var y = anchor.minY
    if inserting && !nodes.isEmpty {
      if child { x = anchor.maxX + 54 } else { y = anchor.maxY + 12 }
    }
    let width = min(440, max(200, viewport.contentView.bounds.width - 48))
    let field = NSTextField(frame: NSMakeRect(x, y, width, 36))
    field.font = .systemFont(ofSize: 15)
    field.bezelStyle = .roundedBezel
    field.cell?.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.placeholderString = placeholder
    field.setAccessibilityLabel(placeholder)
    field.stringValue = initial
    field.delegate = self
    continuing = inserting
    input = field
    let index = selected
    let original = snapshot
    inputAction = { [weak self] value in
      guard let self, self.snapshot == original, self.selected == index else { return }
      commit(value)
    }
    canvas.setFrameSize(
      NSMakeSize(
        max(canvas.bounds.width, field.frame.maxX + 24),
        max(canvas.bounds.height, field.frame.maxY + 24)))
    canvas.addSubview(field)
    canvas.scrollToVisible(field.frame.insetBy(dx: -12, dy: -12))
    window?.makeFirstResponder(field)
    (field.currentEditor() as? NSTextView)?.setSelectedRange(NSMakeRange(0, initial.utf16.count))
  }

  func finishInput(cancel: Bool = false) {
    guard let field = input else { return }
    let text = field.currentEditor()?.string ?? field.stringValue
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let commit = inputAction
    input = nil
    inputAction = nil
    field.delegate = nil
    field.abortEditing()
    field.removeFromSuperview()
    canvas.arrange()
    if !cancel && !value.isEmpty && !value.contains(where: { $0.isNewline }) { commit?(value) }
    canvas.reveal()
  }

  func controlTextDidEndEditing(_ obj: Notification) {
    if let field = obj.object as? NSTextField, field === input { finishInput() }
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard !textView.hasMarkedText() else { return false }
    let cancel = selector == #selector(NSResponder.cancelOperation(_:))
    guard
      cancel || selector == #selector(NSResponder.insertNewline(_:))
        || selector == #selector(NSResponder.insertTab(_:))
    else { return false }
    let previous = snapshot
    let next = !cancel && (continuing || selector == #selector(NSResponder.insertTab(_:)))
    finishInput(cancel: cancel)
    window?.makeFirstResponder(canvas)
    if next && previous != snapshot { add(selector == #selector(NSResponder.insertTab(_:))) }
    return true
  }
}
