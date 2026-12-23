import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(
  fileURLWithPath: ProcessInfo.processInfo.environment["MARK_TEST_ROOT"] ?? "/dev/null")
let missing = NSMakeRange(NSNotFound, 0)
func measure(_ label: String, _ count: Int, _ action: (Int) -> Void) {
  var samples = [Double]()
  for i in 0..<count {
    autoreleasepool {
      let t = ProcessInfo.processInfo.systemUptime
      action(i)
      samples.append((ProcessInfo.processInfo.systemUptime - t) * 1000)
    }
  }
  let sorted = samples.sorted()
  print(label, "p95 ms", sorted[Int(ceil(Double(count) * 0.95)) - 1], "max", sorted.last ?? 0)
  fflush(stdout)
}
func benchmark(_ count: Int) {
  let d = MarkDocument()
  d.initial = String(
    String(repeating: "## 海岸\n清晨沿着**灯塔**行走。\n\n", count: count / 20 + 1).prefix(count))
  let start = ProcessInfo.processInfo.systemUptime
  d.makeWindowControllers()
  print("setup", count, (ProcessInfo.processInfo.systemUptime - start) * 1000)
  let e = d.editor
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
  require(e.window?.isVisible == false)
  e.setSelectedRange(NSMakeRange(0, 0))
  measure("input \(count)", 100) { _ in e.insertText("字", replacementRange: missing) }
  measure("cursor \(count)", 200) { i in e.setSelectedRange(NSMakeRange(2 + i % 88, 0)) }
  measure("ime \(count)", 40) { _ in
    for s in ["z", "zh", "zhon", "zhong"] {
      e.setMarkedText(s, selectedRange: NSMakeRange(s.utf16.count, 0), replacementRange: missing)
    }
    e.insertText("中", replacementRange: missing)
    require(!e.hasMarkedText())
  }
  require(e.content.length == count + 140)
  d.close()
}
for count in [10000, 100000, 500000] { autoreleasepool { benchmark(count) } }
// Exercise grapheme boundaries and repeated selection/marked-range transitions.
func mixedEdits() {
  let d = MarkDocument()
  d.initial = "# 标题\r\n\r\n甲 **加粗** 海风 🐚 e\u{301}\n\n- [ ] 任务\n"
  d.makeWindowControllers()
  let e = d.editor
  var expected = e.string
  var state: UInt64 = 123
  func pick(_ n: Int) -> Int {
    state = state &* 6_364_136_223_846_793_005 &+ 1
    return Int(state >> 32) % n
  }
  let fragments = ["中", "🐚", "e\u{301}", "🇨🇳", "\r\n", "\n", "# 标题\n", "👨‍👩‍👧", "**潮**", "\n```swift\n"]
  for step in 0..<1000 {
    autoreleasepool {
      let offset = pick(expected.count + 1)
      let i = expected.index(expected.startIndex, offsetBy: offset)
      let end = i == expected.endIndex || step % 3 == 0 ? i : expected.index(after: i)
      let range = NSRange(i..<end, in: expected)
      e.setSelectedRange(range)
      let addition = fragments[pick(fragments.count)]
      if step % 5 == 0 {
        e.setMarkedText("hai", selectedRange: NSMakeRange(3, 0), replacementRange: missing)
        require(e.composing)
        let wasSource = e.source
        e.toggle()
        require(e.source == wasSource)
        e.insertText("海", replacementRange: missing)
        expected.replaceSubrange(i..<end, with: "海")
      } else {
        e.replace(range, addition)
        expected.replaceSubrange(i..<end, with: addition)
      }
      if step % 17 == 0 {
        let sel = e.selectedRange()
        e.toggle()
        require(e.selectedRange() == sel)
      }
      require(e.string.utf8.elementsEqual(expected.utf8), "text mismatch at step \(step)")
      var reference = Index()
      reference.update(
        expected as NSString, range: NSMakeRange(0, expected.utf16.count),
        delta: expected.utf16.count)
      require(
        reference.breaks == e.index.breaks && reference.headings == e.index.headings
          && reference.fences == e.index.fences, "index mismatch at step \(step)")
    }
  }
  d.close()
  print("PASS 1000 mixed edits, emoji, Chinese composition, selection, index parity")
}
mixedEdits()
