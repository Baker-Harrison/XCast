import AppKit
import Combine
import SwiftUI
import XCastKit

@MainActor
extension FocusController {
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
            addMenuItem(menu, "Stop Focus Session", #selector(menuStop), enabled: enabled)
        } else {
            addMenuItem(menu, "Start Focus Session", #selector(menuStartTomato), enabled: enabled)
        }
        if let phase = model.phase, phase.isBreak {
            addMenuItem(menu, "Stop Break", #selector(menuStop), enabled: enabled)
        } else if model.upcoming == .longBreak {
            addMenuItem(menu, "Start Long Break", #selector(menuStartLong), enabled: enabled)
        } else {
            addMenuItem(menu, "Start Break", #selector(menuStartBreak), enabled: enabled)
        }
        if model.phase != nil, enabled {
            addMenuItem(menu, model.pausedRemaining == nil ? "Pause" : "Resume", #selector(menuPause))
        }
        menu.addItem(.separator())
        addMenuItem(menu, "Show Focus Timer", #selector(menuShow))
        addMenuItem(menu, "Weekly Stats", #selector(menuStats))
        if menu === statusMenu {
            menu.addItem(.separator())
            addMenuItem(menu, "Focus Timer Settings…", #selector(menuSettings))
        }
    }

    @objc func menuStartTomato() { model.startTomato() }
    @objc func menuStartBreak() { model.startShortBreak() }
    @objc func menuStartLong() { model.startLongBreak() }
    @objc func menuPause() { model.togglePause() }
    @objc func menuStop() { model.stop() }
    @objc func menuShow() { showTimer() }
    @objc func menuStats() { showStats() }
    @objc func menuSettings() { openSettings() }
}
