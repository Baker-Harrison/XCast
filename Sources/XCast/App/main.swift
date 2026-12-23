import AppKit

unsetenv("ELECTRON_RUN_AS_NODE")

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
