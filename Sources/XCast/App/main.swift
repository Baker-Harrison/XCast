import AppKit

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
// Run as a menu bar (agent) app: no Dock icon, no app switcher entry.
application.setActivationPolicy(.accessory)
application.run()
