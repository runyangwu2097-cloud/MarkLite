import AppKit

final class ParagraphInput: NSTextView {
  weak var page: PageView?
  var needsSplit = false
  var initialTop: CGFloat?
  var localRevision: UInt?
  var depth = 0
  var marked: Bool { depth > 0 || hasMarkedText() }
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = super.menu(for: event)?.copy() as? NSMenu ?? NSMenu()
    guard let page, !marked else { return menu }
    menu.addItem(.separator())
    page.editor.addFormatMenu(to: menu, range: page.selection)
    menu.addItem(
      withTitle: tr("Finish Editing", "退出编辑"), action: #selector(leaveMarkup(_:)), keyEquivalent: ""
    ).target = self
    return menu
  }
  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    depth += 1
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    depth -= 1
    page?.resizeInput()
  }
  override func unmarkText() {
    depth += 1
    super.unmarkText()
    depth -= 1
    page?.syncInput()
  }
  override func insertText(_ string: Any, replacementRange: NSRange) {
    depth += 1
    super.insertText(string, replacementRange: replacementRange)
    depth -= 1
    page?.syncInput()
  }
  override func paste(_ sender: Any?) {
    if let page, !marked,
      NSPasteboard.general.string(forType: .string) == nil
        || !page.editor.imageURLs(.general).isEmpty
    {
      page.fullEditor(page.selection)
      page.editor.paste(sender)
    } else {
      super.paste(sender)
    }
  }
  override func didChangeText() {
    super.didChangeText()
    page?.syncInput()
  }
  override func keyDown(with event: NSEvent) {
    if !marked, let page {
      if event.keyCode == 53 {
        page.finish()
        return
      }
      let r = selectedRange()
      if r.length == 0
        && ((r.location == 0 && [51, 123, 126].contains(event.keyCode))
          || (r.location == string.utf16.count && [117, 124, 125].contains(event.keyCode)))
      {
        if [51, 117].contains(event.keyCode),
          event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
          page.deleteBlankBoundary(backward: event.keyCode == 51)
        {
          return
        }
        if [123, 124, 125, 126].contains(event.keyCode),
          event.modifierFlags.intersection([.command, .option, .shift]).isEmpty
        {
          let previous = event.keyCode == 123 || event.keyCode == 126
          let offset = page.selection.location
          page.finish()
          let adjacent = page.index(offset: offset) + (previous ? -1 : 1)
          if page.rows.indices.contains(adjacent) {
            let row = page.rows[adjacent]
            page.edit(at: previous ? NSMaxRange(row.range) : row.range.location)
            page.scrollToVisible(row.box)
          }
        } else {
          page.fullEditor(page.selection)
          page.editor.keyDown(with: event)
        }
        return
      }
    }
    super.keyDown(with: event)
  }
  @objc func leaveMarkup(_ sender: Any?) { page?.finish() }
  override func performTextFinderAction(_ sender: Any?) {
    guard let page, !marked else { return }
    page.fullEditor(page.selection)
    page.editor.performTextFinderAction(sender)
  }
}

extension PageView {
  var selection: NSRange {
    guard let i = active, let input else { return readingSelection ?? editor.selectedRange() }
    let r = input.selectedRange()
    return NSMakeRange(rows[i].range.location + r.location, r.length)
  }
  func edit(at offset: Int, focus: Bool = true) {
    guard !editor.composing, !rows.isEmpty else { return }
    finish()
    let i = index(offset: offset)
    let row = rows[i]
    guard NSMaxRange(row.range) <= editor.content.length else {
      rebuild()
      return
    }
    let entryAnchor = anchor()
    originalHeight = row.box.height
    let field = ParagraphInput(frame: row.box)
    if revision == editor.revision, row.image == nil, row.heading == nil,
      !row.code, editor.folded.isEmpty, row.kind != "image",
      !editor.content.substring(with: row.range).contains("|")
    {
      field.localRevision = revision
    }
    field.isRichText = false
    field.allowsUndo = false
    field.isHorizontallyResizable = false
    field.isVerticallyResizable = false
    field.textContainerInset = .zero
    field.textContainer?.lineFragmentPadding = 0
    field.textContainer?.widthTracksTextView = true
    field.textContainer?.heightTracksTextView = false
    field.textContainer?.containerSize = NSSize(
      width: row.box.width, height: CGFloat.greatestFiniteMagnitude)
    field.isAutomaticQuoteSubstitutionEnabled = false
    field.isAutomaticDashSubstitutionEnabled = false
    field.backgroundColor = Reading.paper
    field.insertionPointColor = Reading.accent
    field.string = editor.content.substring(with: row.range)
    field.textColor = Reading.ink
    field.font =
      row.code
      ? .monospacedSystemFont(ofSize: editor.size - 2, weight: .regular)
      : .systemFont(
        ofSize: editor.size + (row.heading == nil ? 0 : 4),
        weight: row.heading == nil ? .regular : .semibold)
    field.defaultParagraphStyle = editor.plain[.paragraphStyle] as? NSParagraphStyle
    field.setSelectedRange(
      NSMakeRange(min(row.range.length, max(0, offset - row.range.location)), 0))
    input = field
    active = i
    addSubview(field)
    field.page = self
    if focus { window?.makeFirstResponder(field) }
    resizeInput()
    restore(entryAnchor)
    if entryAnchor.0 == row.range.location { field.initialTop = visibleRect.minY }
    needsDisplay = true
  }
  func resizeInput() {
    guard let i = active, let field = input, let lm = field.layoutManager,
      let tc = field.textContainer
    else { return }
    lm.ensureLayout(for: tc)
    let h = ceil(max(lm.usedRect(for: tc).maxY, lm.extraLineFragmentRect.maxY, editor.size + 6)) + 6
    field.frame.size.height = h
    if rows[i].box.height != h {
      adjust(i, h)
      resize()
      needsDisplay = true
    }
  }
  func syncInput() {
    guard !syncing, let field = input, !field.marked, let i = active else { return }
    syncing = true
    defer { syncing = false }
    let r = rows[i].range
    guard NSMaxRange(r) <= editor.content.length else { return }
    let text = field.string
    if !editor.content.substring(with: r).utf8.elementsEqual(text.utf8) {
      let previous = editor.revision
      editor.replace(r, text, select: selection)
      guard editor.revision != previous else { return }
      let delta = text.utf16.count - r.length
      rows.edit(i, delta: delta)
      if field.localRevision == previous {
        field.localRevision = editor.revision
      }
      resizeInput()
    }
  }
  // Crossing an empty row only removes its separator. Keep the visible page
  // as the scroll owner instead of revealing a caret in the hidden text view.
  fileprivate func deleteBlankBoundary(backward: Bool) -> Bool {
    guard let i = active, !editor.composing else { return false }
    let left = backward ? i - 1 : i
    guard left >= 0, left + 1 < rows.count else { return true }
    let a = rows[left].range
    let b = rows[left + 1].range
    guard a.length == 0 || b.length == 0 else { return false }
    let join = NSMaxRange(a)
    let length = b.location - join
    guard (1...2).contains(length), b.location <= session.content.length,
      ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"].contains(
        session.content.substring(with: NSMakeRange(join, length)))
    else { return false }

    let before = anchor()
    let version = session.revision
    cancelMotion()
    syncing = true
    editor.replace(NSMakeRange(join, length), "")
    syncing = false
    guard session.revision != version else { return true }
    window?.makeFirstResponder(self)
    detach()
    let top = before.0 >= b.location ? before.0 - length : before.0
    rebuild(at: (top, before.1))
    edit(at: join)
    return true
  }

  func detach() {
    input?.page = nil
    input?.removeFromSuperview()
    input = nil
    active = nil
  }
  func finish(navigating: Bool = false) {
    guard let i = active, !editor.composing else { return }
    if !navigating { cancelMotion() }
    // Capture before committing or moving the first responder. The current
    // top paragraph can be unrelated to the one we are editing.
    let top = visibleRect.minY
    // A partially visible row may shrink enough in the native field that
    // the next row temporarily becomes the first visible one.
    let visible = input?.initialTop == top ? i : index(at: top)
    let gap = rows[visible].box.minY - top
    syncInput()
    let caret = selection
    let old = (rows[visible].range.location, gap)
    let needsSplit = input?.needsSplit == true
    let local = input?.localRevision == editor.revision
    window?.makeFirstResponder(self)
    detach()
    if NSMaxRange(caret) <= editor.content.length { editor.setSelectedRange(caret) }
    editor.leaveMarkup(nil)
    if needsSplit || revision != editor.revision {
      if local, reflowParagraph(i, anchor: old) { return }
      rebuild(at: old)
    } else {
      adjust(i, originalHeight)
      resize()
      restore(old)
      needsDisplay = true
    }
  }
  func fullEditor(_ range: NSRange) {
    guard !editor.composing else { return }
    finish()
    enclosingScrollView?.isHidden = true
    owner?.scroll.isHidden = false
    editor.window?.makeFirstResponder(editor)
    editor.previewing = false
    if NSMaxRange(range) <= editor.content.length {
      editor.setSelectedRange(range)
      editor.refresh()
      editor.scrollRangeToVisible(range)
    }
  }
  @objc func leaveMarkup(_ sender: Any?) { finish() }
  @objc func toggleSection(_ sender: Any?) {
    finish()
    editor.toggleSection(sender)
    rebuild()
  }
  @objc func expandSections(_ sender: Any?) {
    finish()
    editor.expandSections(sender)
    rebuild()
  }
  override func selectAll(_ sender: Any?) {
    readingSelection = NSMakeRange(0, editor.content.length)
  }
  override func performTextFinderAction(_ sender: Any?) {
    fullEditor(selection)
    editor.performTextFinderAction(sender)
  }
}
