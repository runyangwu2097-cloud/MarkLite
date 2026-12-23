import AppKit
import CryptoKit

struct Draft: Codable {
  var text: String
  var name: String
  var owner: Int32
}
final class Journal {
  static var directory: URL {
    #if INTEGRATION || MEASURE
      return URL(fileURLWithPath: ProcessInfo.processInfo.environment["MARK_TEST_ROOT"]!)
        .appendingPathComponent("drafts")
    #else
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MarkLite/Recovery", isDirectory: true)
    #endif
  }
  let url: URL
  init(_ url: URL = directory.appendingPathComponent(UUID().uuidString + ".draft")) {
    self.url = url
  }
  func write(_ text: String, name: String) throws {
    let root = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let payload = Draft(text: text, name: name, owner: getpid())
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(payload).write(to: url, options: .atomic)
  }
  func discard() { try? FileManager.default.removeItem(at: url) }
  static func read(_ url: URL) throws -> Draft {
    try PropertyListDecoder().decode(Draft.self, from: Data(contentsOf: url))
  }
}

extension MarkDocument {
  static var automatic: Bool { !UserDefaults.standard.bool(forKey: "ManualSave") }
  func scheduleProtection() {
    guard protectionEnabled, !editor.hasMarkedText() else { return }
    // Throttle checkpoints separately from the idle save so long typing sessions are covered.
    if checkpoint == nil {
      let item = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.checkpoint = nil
        guard !self.editor.hasMarkedText() else {
          self.scheduleAfterComposition()
          return
        }
        self.writeDraft()
      }
      checkpoint = item
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }
    autosaveJob?.cancel()
    guard Self.automatic, fileURL != nil else { return }
    let job = DispatchWorkItem { [weak self] in self?.saveIfIdle() }
    autosaveJob = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: job)
  }
  private func scheduleAfterComposition() {
    let job = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.checkpoint = nil
      if self.editor.hasMarkedText() { self.scheduleAfterComposition() } else { self.writeDraft() }
    }
    checkpoint = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: job)
  }
  func writeDraft() {
    if fileURL == nil && editor.content.length == 0 {
      journal.discard()
      return
    }
    do {
      try journal.write(editor.string, name: displayName)
      draftFailed = false
    } catch { draftFailed = true }
    showStatus()
  }
  func saveIfIdle() {
    guard Self.automatic, !editor.hasMarkedText(), let url = fileURL,
      let type = fileType,
      !saving, editor.window?.attachedSheet == nil
    else { return }
    // Undo grouping can defer the edited flag beyond the idle deadline.
    if !isDocumentEdited, let bytes = try? format.encode(editor.string),
      SHA256.hash(data: bytes) == format.fingerprint
    {
      journal.discard()
      return
    }
    do { try format.check(url) } catch {
      saveFailed = true
      showStatus()
      return
    }
    saving = true
    save(to: url, ofType: type, for: .saveOperation) { [weak self] error in
      guard let self else { return }
      self.saving = false
      self.saveFailed = error != nil
      self.showStatus()
    }
  }
  func stopProtection() {
    checkpoint?.cancel()
    checkpoint = nil
    autosaveJob?.cancel()
    autosaveJob = nil
    journal.discard()
  }
}
extension App {
  func restoreDrafts() {
    let entries =
      (try? FileManager.default.contentsOfDirectory(
        at: Journal.directory, includingPropertiesForKeys: nil)) ?? []
    for url in entries where url.pathExtension == "draft" {
      guard let draft = try? Journal.read(url), kill(draft.owner, 0) != 0, errno == ESRCH else {
        continue
      }
      do {
        guard let d = try docs.openUntitledDocumentAndDisplay(false) as? MarkDocument else {
          continue
        }
        d.journal = Journal(url)
        d.initial = draft.text
        d.displayName = tr("Recovered – ", "已恢复 – ") + draft.name
        d.makeWindowControllers()
        d.updateChangeCount(.changeDone)
        d.showWindows()
        d.writeDraft()
      } catch { NSApp.presentError(error) }
    }
  }
}
