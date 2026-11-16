import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
extension FocusController {
    func makeEmbeddedMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.delegate = self
        sub.autoenablesItems = false
        let item = NSMenuItem(title: "Focus Timer", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        model.now = Date()
        let enabled = model.controlsEnabled

        let status = model.phase != nil ? "\(model.headerTitle) · \(model.bigTime)" : model.headerTitle
        let header = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if !model.goal.isEmpty {
            let goal = NSMenuItem(title: model.goal.replacingOccurrences(of: "\n", with: " "), action: nil, keyEquivalent: "")
            goal.isEnabled = false
            menu.addItem(goal)
        }
        menu.addItem(.separator())

        if model.phase == .tomato {
            add(menu, "Stop Focus Session", #selector(menuStop), enabled: enabled)
        } else {
            add(menu, "Start Focus Session", #selector(menuStartTomato), enabled: enabled)
        }
        if let phase = model.phase, phase.isBreak {
            add(menu, "Stop Break", #selector(menuStop), enabled: enabled)
        } else if model.upcoming == .longBreak {
            add(menu, "Start Long Break", #selector(menuStartLong), enabled: enabled)
        } else {
            add(menu, "Start Break", #selector(menuStartBreak), enabled: enabled)
        }
        if model.phase != nil, enabled {
            add(menu, model.pausedRemaining == nil ? "Pause" : "Resume", #selector(menuPause))
        }
        menu.addItem(.separator())
        add(menu, "Show Focus Timer", #selector(menuShow))
        add(menu, "Weekly Stats", #selector(menuStats))
        if menu === statusMenu {
            menu.addItem(.separator())
            add(menu, "Focus Timer Settings…", #selector(menuSettings))
        }
    }

    func add(_ menu: NSMenu, _ title: String, _ action: Selector, enabled: Bool = true) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc func menuStartTomato() { model.startTomato() }
    @objc func menuStartBreak() { model.startShortBreak() }
    @objc func menuStartLong() { model.startLongBreak() }
    @objc func menuPause() { model.togglePause() }
    @objc func menuStop() { model.stop() }
    @objc func menuShow() { showTimer() }
    @objc func menuStats() { showStats() }
    @objc func menuSettings() { XCastHost.openSettings("focus") }
    @objc func menuTogglePin() { model.pinOnTop.toggle() }
}
