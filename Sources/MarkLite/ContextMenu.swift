import AppKit

// Keep the clicked source range, even when the insertion point is elsewhere.
// A disk reload while a menu is tracking invalidates the snapshot.
private struct MenuLocation {
  let range: NSRange
  let revision: UInt
}

extension Editor {
  func applyFormat(_ tag: Int) {
    switch tag {
    case 0...6: heading(tag)
    case 7: wrap("**", "**")
    case 8: wrap("*", "*")
    case 9: wrap("[", "](url)")
    default: break
    }
  }

  func addFormatMenu(to menu: NSMenu, range: NSRange) {
    let format = NSMenu(title: tr("Format", "格式"))
    let location = MenuLocation(range: range, revision: revision)
    func add(_ title: String, tag: Int) {
      let item = format.addItem(
        withTitle: title, action: #selector(formatHere(_:)), keyEquivalent: "")
      item.representedObject = location
      item.tag = tag
      item.target = self
    }
    for (i, title) in [tr("Bold", "粗体"), tr("Italic", "斜体"), tr("Link", "链接")].enumerated() {
      add(title, tag: 7 + i)
    }
    format.addItem(.separator())
    add(tr("Body", "正文"), tag: 0)
    for i in 1...6 { add(tr("Heading ", "标题 ") + String(i), tag: i) }
    menu.addItem(withTitle: format.title, action: nil, keyEquivalent: "").submenu = format
  }

  @objc private func formatHere(_ sender: NSMenuItem) {
    guard !composing, let at = sender.representedObject as? MenuLocation,
      at.revision == revision, NSMaxRange(at.range) <= content.length
    else { return }
    if let page, page.shown {
      let wasEditing = page.input != nil
      let position = page.anchor()
      page.finish()
      guard at.revision == revision else { return }
      page.syncing = true
      setSelectedRange(at.range)
      applyFormat(sender.tag)
      page.syncing = false
      let result = selectedRange()
      page.rebuild(at: position)
      if wasEditing || at.range.length == 0 {
        page.edit(at: result.location)
        if let input = page.input, let i = page.active,
          NSMaxRange(result) <= NSMaxRange(page.rows[i].range)
        {
          input.setSelectedRange(
            NSMakeRange(result.location - page.rows[i].range.location, result.length))
        }
      }
    } else {
      setSelectedRange(at.range)
      applyFormat(sender.tag)
    }
  }
}

extension PageView {
  func addReadingActions(to menu: NSMenu, row: PageRow, offset: Int) {
    guard let owner else { return }
    let target =
      readingSelection.flatMap { NSLocationInRange(offset, $0) ? $0 : nil }
      ?? NSMakeRange(offset, 0)
    func add(_ title: String, _ action: Selector) {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      item.target = self
      item.representedObject = NSNumber(value: session.revision)
      item.tag = row.range.location
    }
    if row.image != nil {
      add(tr("Preview Image", "预览图片"), #selector(previewHere(_:)))
    } else if !row.code && row.table == nil && row.kind != "divider" {
      editor.addFormatMenu(to: menu, range: target)
    }
    if row.kind == "todo" || row.kind == "done" {
      add(
        row.kind == "todo" ? tr("Mark Complete", "标为已完成") : tr("Mark Incomplete", "标为未完成"),
        #selector(toggleTaskHere(_:)))
    }
    if let h = row.heading, editor.section(h).length > 0 {
      add(
        editor.folded.contains(h.offset)
          ? tr("Expand Section", "展开本节") : tr("Fold Section", "折叠本节"),
        #selector(foldHere(_:)))
    }
    if !editor.folded.isEmpty {
      add(tr("Expand All Sections", "展开全部章节"), #selector(expandSections(_:)))
    }
    menu.addItem(.separator())
    menu.addItem(
      withTitle: owner.side.isHidden ? tr("Show Sidebar", "显示侧栏") : tr("Hide Sidebar", "隐藏侧栏"),
      action: #selector(MarkDocument.toggleSide), keyEquivalent: ""
    ).target = owner
    if owner.fileURL != nil {
      menu.addItem(
        withTitle: tr("Refresh from Disk", "从磁盘刷新"),
        action: #selector(MarkDocument.refreshFromDisk(_:)), keyEquivalent: ""
      ).target = owner
    }
  }

  private func clickedRow(_ item: NSMenuItem) -> PageRow? {
    guard !editor.composing, (item.representedObject as? NSNumber)?.uintValue == session.revision,
      !rows.isEmpty
    else { return nil }
    let row = rows[index(offset: item.tag)]
    return row.range.location == item.tag ? row : nil
  }
  @objc private func previewHere(_ item: NSMenuItem) {
    guard let url = clickedRow(item)?.image, let host = window?.contentView else { return }
    _ = ImagePreview(editor: editor, url: url, host: host)
  }
  @objc private func foldHere(_ item: NSMenuItem) {
    finish()
    guard let heading = clickedRow(item)?.heading else { return }
    editor.toggleHeading(heading)
    rebuild()
  }
  @objc private func toggleTaskHere(_ item: NSMenuItem) {
    finish()
    guard let row = clickedRow(item) else { return }
    editor.toggleTask(at: row.range.location)
    editor.leaveMarkup(nil)
    rebuild()
  }
}
