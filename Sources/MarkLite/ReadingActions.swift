import AppKit

extension PageRow {
  var copyButton: CGRect {
    CGRect(x: box.maxX - 62, y: box.minY + 4, width: 54, height: 23)
  }

  func drawCodeHeader(_ language: String) {
    let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    let label = language.isEmpty ? tr("Code", "代码") : language
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    (label as NSString).draw(
      in: CGRect(
        x: box.minX + 10, y: box.minY + 8,
        width: max(0, box.width - 84), height: 18),
      withAttributes: [.font: font, .foregroundColor: Reading.ink, .paragraphStyle: style])
    Reading.accent.withAlphaComponent(0.09).setFill()
    NSBezierPath(roundedRect: copyButton, xRadius: 5, yRadius: 5).fill()
    let title = tr("Copy", "复制") as NSString
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Reading.accent]
    let size = title.size(withAttributes: attrs)
    title.draw(
      at: CGPoint(
        x: copyButton.midX - size.width / 2,
        y: copyButton.midY - size.height / 2), withAttributes: attrs)
  }

  func link(at point: CGPoint) -> String? {
    guard !links.isEmpty, box.contains(point) else { return nil }
    let n = offset(point, character: true) - range.location
    return links.first { NSLocationInRange(n, $0.0) }?.1
  }
}

extension PageView {
  func codeText(at offset: Int) -> String? {
    let fences = session.index.fences
    guard let i = fences.firstIndex(of: offset), i.isMultiple(of: 2) else { return nil }
    let start = NSMaxRange(session.content.lineRange(for: NSMakeRange(offset, 0)))
    let end = i + 1 < fences.count ? fences[i + 1] : session.content.length
    guard start <= end else { return nil }
    return session.content.substring(with: NSMakeRange(start, end - start))
  }

  func copyCode(at offset: Int, to board: NSPasteboard) {
    guard let text = codeText(at: offset), !text.isEmpty else { return }
    board.clearContents()
    if board.setString(text, forType: .string) {
      owner?.external.notice(tr("Code copied", "代码已复制"))
    }
  }

  func follow(_ destination: String) {
    guard let owner, !editor.composing else { return }
    let parts = destination.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    guard let first = parts.first else { return }
    let fragment = parts.count == 2 ? String(parts[1]).removingPercentEncoding : nil
    if first.isEmpty {
      owner.followHeading(fragment ?? "")
      return
    }
    guard let base = owner.fileURL?.deletingLastPathComponent(),
      let url = Self.markdownURL(String(first), base: base)
    else {
      owner.external.notice(tr("Local Markdown link unavailable", "无法打开此本地文档链接"))
      return
    }
    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { doc, _, error in
      if let error {
        NSApp.presentError(error)
        return
      }
      if let fragment { (doc as? MarkDocument)?.followHeading(fragment) }
    }
  }

  static func markdownURL(_ path: String, base: URL) -> URL? {
    guard let name = path.removingPercentEncoding, !name.hasPrefix("/"),
      !name.contains(":"), !name.contains("\0")
    else { return nil }
    let root = base.resolvingSymlinksInPath()
    let url = root.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
    guard url.path.hasPrefix(root.path + "/"),
      ["md", "markdown"].contains(url.pathExtension.lowercased()),
      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { return nil }
    return url
  }
}

extension MarkDocument {
  func followHeading(_ fragment: String) {
    guard !editor.composing else { return }
    let offset = fragment.isEmpty ? 0 : session.index.anchorOffset(fragment)
    guard let offset else {
      external.notice(tr("Heading not found", "未找到对应标题"))
      return
    }
    if page.shown { page.jump(to: offset) } else { editor.readHeading(at: offset) }
  }
}

extension Index {
  func anchorOffset(_ fragment: String) -> Int? {
    let key = fragment.lowercased()
    var taken = Set<String>()
    for heading in outline {
      let title = heading.title.lowercased().trimmingCharacters(in: .whitespaces)
      let slug = title.filter { $0.isLetter || $0.isNumber || " -_".contains($0) }
        .replacingOccurrences(of: " ", with: "-")
      var candidate = slug
      var i = 0
      while !taken.insert(candidate).inserted {
        i += 1
        candidate = slug + "-" + String(i)
      }
      if key == title || candidate == key { return heading.offset }
    }
    return nil
  }
}

extension NSAttributedString.Key {
  static let readingLink = Self("MarkLite.ReadingLink")
}
