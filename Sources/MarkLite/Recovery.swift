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
  // Serial per document: a successful save/close must not be followed by
  // an older in-flight snapshot resurrecting a discarded draft.
  private let queue = DispatchQueue(label: "MarkLite.draft", qos: .utility)
  private var pending: DispatchWorkItem?
  func enqueue(_ text: String, name: String, completion: @escaping (Bool) -> Void) {
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      let success = (try? self.write(text, name: name)) != nil
      DispatchQueue.main.async { completion(success) }
    }
    pending = work
    queue.async(execute: work)
  }
  func discard() {
    pending?.cancel()
    pending = nil
    queue.sync { try? FileManager.default.removeItem(at: url) }
  }
  static func read(_ url: URL) throws -> Draft {
    try PropertyListDecoder().decode(Draft.self, from: Data(contentsOf: url))
  }
}

extension MarkDocument {
  static var automatic: Bool { !UserDefaults.standard.bool(forKey: "ManualSave") }
  func scheduleProtection() {
    guard protectionEnabled, !editor.composing else { return }
    // Throttle checkpoints separately from the idle save so long typing sessions are covered.
    if checkpoint == nil {
      let item = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.checkpoint = nil
        guard !self.editor.composing else {
          self.scheduleAfterComposition()
          return
        }
        self.writeDraft()
      }
      checkpoint = item
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }
    scheduleIdleSave()
  }
  private func scheduleIdleSave() {
    autosaveJob?.cancel()
    saveTicket &+= 1
    guard protectionEnabled, Self.automatic, fileURL != nil else { return }
    let job = DispatchWorkItem { [weak self] in self?.saveIfIdle() }
    autosaveJob = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: job)
  }
  private func scheduleAfterComposition() {
    let job = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.checkpoint = nil
      if self.editor.composing { self.scheduleAfterComposition() } else { self.writeDraft() }
    }
    checkpoint = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: job)
  }
  func writeDraft() {
    guard protectionEnabled, !editor.composing else { return }
    draftTicket &+= 1
    let ticket = draftTicket
    if fileURL == nil && editor.content.length == 0 {
      journal.discard()
      return
    }
    journal.enqueue(editor.string, name: displayName) { [weak self] ok in
      guard let self, self.draftTicket == ticket else { return }
      self.draftFailed = !ok
      self.showStatus()
    }
  }
  func saveIfIdle() {
    guard protectionEnabled, Self.automatic, let url = fileURL, let type = fileType else { return }
    guard !editor.composing, !saving, editor.window?.attachedSheet == nil else {
      scheduleIdleSave()
      return
    }
    let version = editor.revision
    let ticket = saveTicket
    let snapshot = editor.string
    let baseline = format
    // AppKit may not have closed its undo group yet. Compare actual bytes,
    // including BOM, instead of relying on isDocumentEdited.
    background.async { [weak self] in
      let unchanged =
        (try? baseline.encode(snapshot)).map { SHA256.hash(data: $0) == baseline.fingerprint }
        ?? false
      let conflict = !unchanged && (try? baseline.check(url)) == nil
      DispatchQueue.main.async { [weak self] in
        guard let self, self.protectionEnabled, self.saveTicket == ticket, self.fileURL == url,
          Self.automatic
        else { return }
        guard self.editor.revision == version, !self.editor.composing, !self.saving,
          self.editor.window?.attachedSheet == nil
        else {
          self.scheduleIdleSave()
          return
        }
        if unchanged {
          self.stopProtection()
          self.saveFailed = false
          self.showStatus()
          return
        }
        guard !conflict else {
          self.saveFailed = true
          self.showStatus()
          return
        }
        // The final coordinated NSDocument write repeats the conflict check.
        self.saving = true
        self.save(to: url, ofType: type, for: .saveOperation) { [weak self] error in
          guard let self else { return }
          self.saving = false
          self.saveFailed = error != nil
          self.showStatus()
        }
      }
    }
  }
  func stopProtection() {
    saveTicket &+= 1
    draftTicket &+= 1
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
        #if !INTEGRATION
          d.showWindows()
        #endif
        d.writeDraft()
      } catch { NSApp.presentError(error) }
    }
  }
}
