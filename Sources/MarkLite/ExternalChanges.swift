import AppKit
import CryptoKit

// Watch both the vnode and its directory. Atomic saves replace the vnode.
private struct Stamp: Equatable {
  let id: ino_t
  let seconds: Int
  let nanos: Int
  let size: off_t
  init?(_ path: String) {
    var info = stat()
    guard stat(path, &info) == 0 else { return nil }
    id = info.st_ino
    seconds = info.st_mtimespec.tv_sec
    nanos = info.st_mtimespec.tv_nsec
    size = info.st_size
  }
}
private final class FileSignal {
  let source: DispatchSourceFileSystemObject
  let id: ino_t
  init?(_ path: String, id: ino_t, changed: @escaping () -> Void) {
    let fd = open(path, O_EVTONLY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    self.id = id
    source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib, .revoke],
      queue: .main)
    source.setEventHandler(handler: changed)
    source.setCancelHandler { Darwin.close(fd) }
    source.resume()
  }
  deinit { source.cancel() }
}

@MainActor final class ExternalChanges {
  weak var doc: MarkDocument?
  private var signals = [String: FileSignal]()
  private var stamps = [String: Stamp]()
  private var assets = Set<String>()
  private var ticket = 0
  private var pending: DispatchWorkItem?
  private var manual = false
  private var changedImages = false
  private var active: NSObjectProtocol?
  private var dismissal: DispatchWorkItem?
  private var toast: NSView?
  private var url: URL?
  private var conflicted = false
  private(set) var lastNotice = ""
  func stop() {
    ticket += 1
    pending?.cancel()
    pending = nil
    if let active { NotificationCenter.default.removeObserver(active) }
    active = nil
    signals.removeAll()
    assets = []
    references = []
    stamps = [:]
    url = nil
    conflicted = false
    manual = false
    changedImages = false
    dismissal?.cancel()
    toast?.removeFromSuperview()
    toast = nil
  }
  func start(_ document: MarkDocument) {
    doc = document
    guard document.protectionEnabled, let path = document.fileURL, path.isFileURL else {
      stop()
      return
    }
    if url == path { return }
    stop()
    url = path
    active = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.schedule() }
    }
    reconcile()
    schedule()
  }
  nonisolated static func references(in text: String) -> Set<String> {
    guard text.contains("![") else { return [] }
    var paths = Set<String>()
    text.enumerateLines { line, stop in
      guard line.hasPrefix("!["),
        let m = Editor.imageLine.firstMatch(in: line, range: NSMakeRange(0, line.utf16.count))
      else { return }
      paths.insert((line as NSString).substring(with: m.range(at: 2)))
      if paths.count >= 512 { stop = true }
    }
    return paths
  }
  private var references = Set<String>()
  func syncReferences(_ paths: Set<String>) {
    guard let doc, url != nil, paths != references else { return }
    references = paths
    let urls = paths.compactMap { doc.editor.images.local($0) }
    assets.formIntersection(urls.map { $0.path })
    stamps = stamps.filter { assets.contains($0.key) }
    for image in urls { track(image) }
    reconcile()
  }
  func track(_ image: URL) {
    guard url != nil, assets.count < 512, assets.insert(image.path).inserted else { return }
    stamps[image.path] = Stamp(image.path)
    watch(image.path)
    watch(image.deletingLastPathComponent().path)
  }
  private func watch(_ path: String) {
    guard let stamp = Stamp(path) else {
      signals[path] = nil
      return
    }
    guard signals[path]?.id != stamp.id else { return }
    signals[path] = FileSignal(path, id: stamp.id) { [weak self] in self?.schedule() }
  }
  private func reconcile() {
    guard let url else { return }
    var paths = assets
    paths.insert(url.path)
    for path in Array(paths) { paths.insert((path as NSString).deletingLastPathComponent) }
    signals = signals.filter { paths.contains($0.key) }
    for path in paths { watch(path) }
    for path in assets {
      let stamp = Stamp(path)
      if stamps[path] != stamp {
        changedImages = true
        stamps[path] = stamp
      }
    }
  }
  func schedule(manual request: Bool = false) {
    guard url != nil else { return }
    manual = manual || request
    ticket += 1
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.check() }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (request ? 0 : 0.32), execute: work)
  }
  private func check() {
    guard let doc, let url, doc.fileURL == url else { return }
    if doc.editor.composing || doc.saving || doc.editor.window?.attachedSheet != nil {
      schedule()
      return
    }
    reconcile()
    let token = ticket
    let version = doc.editor.revision
    let baseline = doc.format
    let current = doc.editor.string
    doc.background.async { [weak self] in
      let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
        .contentModificationDate
      let data = try? Data(contentsOf: url)
      let digest = data.map { SHA256.hash(data: $0) }
      let different = digest != baseline.fingerprint
      let local = different ? try? baseline.encode(current) : nil
      let dirty = local.map { SHA256.hash(data: $0) != baseline.fingerprint } ?? true
      var next = FileFormat()
      let text = different ? data.flatMap { try? next.decode($0) } : nil
      let format = next
      DispatchQueue.main.async { [weak self] in
        guard let self, self.ticket == token, let doc = self.doc, doc.fileURL == url else { return }
        guard version == doc.editor.revision, baseline.fingerprint == doc.format.fingerprint,
          !doc.editor.composing, !doc.saving, doc.editor.window?.attachedSheet == nil
        else {
          self.schedule()
          return
        }
        let requested = self.manual
        let images = self.changedImages || requested
        self.manual = false
        self.changedImages = false
        if images {
          doc.editor.images.purge()
          doc.page.resetImages()
          doc.editor.needsDisplay = true
          for case let preview as ImagePreview in doc.editor.window?.contentView?.subviews ?? [] {
            preview.reloadImage()
          }
        }
        guard data != nil else {
          self.notice(tr("File unavailable. Kept local text.", "暂时无法读取文件，已保留当前内容"))
          return
        }
        if !different {
          if self.conflicted {
            self.conflicted = false
            doc.saveFailed = false
            doc.showStatus()
          }
          if images {
            self.notice(
              requested ? tr("Up to date", "已刷新，文档为最新版本") : tr("Images updated", "外部图片已更新"))
          }
          return
        }
        guard let text else {
          self.notice(tr("Cannot decode file. Kept local text.", "无法识别文件编码，已保留当前内容"))
          return
        }
        if dirty && local != data {
          if !self.conflicted || requested {
            self.conflicted = true
            doc.saveFailed = true
            doc.writeDraft()
            doc.showStatus()
            self.notice(
              tr("External edits detected. Refresh to review.", "外部文件已更新，本地修改已保留。点刷新处理冲突"))
            if requested { self.resolve(doc) }
          }
          return
        }
        self.conflicted = false
        doc.stopProtection()
        doc.format = format
        doc.fileModificationDate = date
        doc.saveFailed = false
        doc.draftFailed = false
        if local != data {
          doc.undoManager?.removeAllActions()
          doc.page.detach()
          doc.editor.reloadPreservingPosition(text)
          doc.syncOutline()
          doc.update()
        }
        doc.updateChangeCount(.changeCleared)
        self.notice(
          images
            ? tr("Document and images refreshed", "文档与图片已刷新") : tr("Updated from disk", "已同步外部文档修改")
        )
      }
    }
  }
  private func resolve(_ doc: MarkDocument) {
    guard let w = doc.editor.window else { return }
    let alert = NSAlert()
    alert.messageText = tr("Both versions have changes", "文档在本地和外部都有修改")
    alert.informativeText = tr(
      "Keep editing or save your changes separately before reopening the original.",
      "自动刷新已暂停。可继续编辑，或将本地内容另存为副本后重新打开原文件。")
    alert.addButton(withTitle: tr("Keep editing", "保留当前内容"))
    alert.addButton(withTitle: tr("Save As…", "另存为…"))
    alert.beginSheetModal(for: w) { [weak doc] result in
      if result == .alertSecondButtonReturn { doc?.saveAs(nil) }
    }
  }
  func notice(_ message: String) {
    guard let host = doc?.editor.window?.contentView else { return }
    lastNotice = message
    dismissal?.cancel()
    toast?.removeFromSuperview()
    let label = NSTextField(labelWithString: message)
    label.font = .systemFont(ofSize: 13, weight: .medium)
    label.textColor = .white
    label.sizeToFit()
    let width = min(host.bounds.width - 20, label.frame.width + 32)
    let box = NSView(frame: NSMakeRect(round((host.bounds.width - width) / 2), 48, width, 36))
    box.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor(white: 0.13, alpha: 0.95).cgColor
    box.layer?.cornerRadius = 10
    label.frame = NSMakeRect(16, 9, width - 32, 18)
    box.addSubview(label)
    host.addSubview(box)
    toast = box
    let hide = DispatchWorkItem { [weak box] in box?.removeFromSuperview() }
    dismissal = hide
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: hide)
  }
}
