import AppKit

@MainActor
enum AwakeSessionPrompts {
    private static func makeAlert(_ title: String, accessory: NSView) -> NSAlert {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = accessory
        return alert
    }

    static func customDuration() -> SessionKind? {
        let hours = NSTextField(string: "1"), minutes = NSTextField(string: "30")
        for field in [hours, minutes] {
            field.alignment = .right
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(equalToConstant: 56).isActive = true
        }
        let stack = NSStackView(views: [hours, NSTextField(labelWithString: "hours"), minutes, NSTextField(labelWithString: "minutes")])
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        let alert = makeAlert("Start Session for a Custom Duration", accessory: stack)
        alert.window.initialFirstResponder = hours
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let total = max(0, Int(hours.stringValue) ?? 0) * 60 + max(0, Int(minutes.stringValue) ?? 0)
        return total > 0 ? .duration(Double(total) * 60) : nil
    }

    static func untilTime() -> SessionKind? {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(3600)
        picker.minDate = Date()
        picker.sizeToFit()
        let alert = makeAlert("Keep Awake Until…", accessory: picker)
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
