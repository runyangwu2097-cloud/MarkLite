#if MEASURE
  import AppKit
  func memory() -> String {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let result = withUnsafeMutablePointer(to: &info) { p in
      p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    precondition(result == KERN_SUCCESS)
    return String(
      format: "footprint %.2f MiB lifetimeMax %.2f MiB", Double(info.phys_footprint) / 1_048_576,
      Double(info.ledger_phys_footprint_peak) / 1_048_576)
  }
  func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
  @MainActor func measure() async {
    let args = CommandLine.arguments
    if let path = ProcessInfo.processInfo.environment["MARKLITE_SAMPLE"] {
      let doc = MarkDocument()
      try! doc.read(from: URL(fileURLWithPath: path), ofType: "Markdown")
      doc.fileURL = URL(fileURLWithPath: path)
      doc.makeWindowControllers()
      doc.showWindows()
      let w = doc.editor.window!
      doc.editor.setSelectedRange(NSMakeRange(7, 0))
      for (name, appearance, width, height) in [
        ("light", NSAppearance.Name.aqua, 1060, 730), ("dark", .darkAqua, 780, 560),
        ("source", .aqua, 650, 470),
      ] {
        w.appearance = NSAppearance(named: appearance)
        w.setContentSize(NSSize(width: width, height: height))
        w.center()
        if name == "source" { doc.switchMode() }
        await pause(0.6)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(w.windowNumber)", ".build/" + name + ".png"]
        try! process.run()
        process.waitUntilExit()
      }
      exit(0)
    }
    let n = Int(args.last!)!
    if n < 0 {
      let windows = NSHashTable<NSWindow>.weakObjects()
      for i in 1...100 {
        weak var weakDoc: MarkDocument?
        weak var weakWindow: NSWindow?
        do {
          let d = MarkDocument()
          weakDoc = d
          d.makeWindowControllers()
          d.showWindows()
          weakWindow = d.editor.window
          windows.add(weakWindow!)
          await pause(0.012)
          d.close()
          await pause(0.01)
        }
        await pause(0.025)
        if i % 10 == 0 {
          print(
            i, memory(), "released", weakDoc == nil, weakWindow == nil, "live",
            windows.allObjects.count)
        }
      }
      await pause(3)
      print("after settling", memory(), "live", windows.allObjects.count)
      precondition(windows.allObjects.count < 3)
      exit(0)
    }
    let d = MarkDocument()
    if n > 0 {
      d.initial = String(String(repeating: "## 海岸\n清晨沿着**灯塔**行走。\n\n", count: n / 20 + 1).prefix(n))
    }
    d.makeWindowControllers()
    d.showWindows()
    let e = d.editor
    let w = e.window!
    w.displayIfNeeded()
    print("ready", e.content.length)
    fflush(stdout)
    await pause(4)
    let count = NSApp.windows.filter {
      $0.isVisible && $0.contentView?.subviews.contains(where: { $0 is NSSplitView }) == true
    }.count
    print("visible editors", count)
    precondition(count == 1 && NSDocumentController.shared.documents.isEmpty)
    print("stable", memory())
    let start = clock()
    let time = ProcessInfo.processInfo.systemUptime
    await pause(8)
    print(
      "idle %",
      Double(clock() - start) / Double(CLOCKS_PER_SEC)
        / (ProcessInfo.processInfo.systemUptime - time) * 100)
    var samples = [Double]()
    for _ in 0..<100 {
      do {
        let t = ProcessInfo.processInfo.systemUptime
        e.insertText("字", replacementRange: NSMakeRange(NSNotFound, 0))
        w.displayIfNeeded()
        samples.append((ProcessInfo.processInfo.systemUptime - t) * 1000)
        await pause(0.02)
      }
    }
    await pause(2)
    print("input p95 ms", samples.sorted()[94], memory())
    exit(0)
  }
#endif
