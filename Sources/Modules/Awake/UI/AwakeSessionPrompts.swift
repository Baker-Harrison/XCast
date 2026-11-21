import AppKit

@MainActor
enum AwakeSessionPrompts {
    static func customDuration() -> SessionKind? {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Start Session for a Custom Duration"
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let hours = NSTextField(string: "1"), minutes = NSTextField(string: "30")
        for field in [hours, minutes] {
            field.alignment = .right
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 56).isActive = true
        }
        let stack = NSStackView(views: [hours, NSTextField(labelWithString: "hours"), minutes, NSTextField(labelWithString: "minutes")])
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = hours
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let total = max(0, Int(hours.stringValue) ?? 0) * 60 + max(0, Int(minutes.stringValue) ?? 0)
        return total > 0 ? .duration(Double(total) * 60) : nil
    }

    static func untilTime() -> SessionKind? {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Keep Awake Until…"
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(3600)
        picker.minDate = Date()
        picker.sizeToFit()
        alert.accessoryView = picker
        guard alert.runModal() == .alertFirstButtonReturn, picker.dateValue > Date() else { return nil }
        return .untilDate(picker.dateValue)
    }

    static func whileDownloading() -> SessionKind? {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.message = "Choose the file that is downloading. The session ends when the file disappears (renamed on completion) or stops growing for 2 minutes."
        panel.prompt = "Watch"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return .whileDownloading(path: url.path)
    }
}
