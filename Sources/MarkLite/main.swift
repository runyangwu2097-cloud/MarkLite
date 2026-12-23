import AppKit

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
#if MEASURE
  app.setActivationPolicy(.accessory)
#else
  app.setActivationPolicy(.regular)
#endif
app.run()
