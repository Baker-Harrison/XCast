import AppKit
import Combine
import Security
import XCastKit

@MainActor
final class CloudSync: ObservableObject {
    static let settingsKey = "windowsSettings.v1"

    private let store: Store
    private lazy var keyValues = NSUbiquitousKeyValueStore.default
    private var bag = Set<AnyCancellable>()
    private var observer: NSObjectProtocol?
    private var applying = false
    @Published var lastSyncText: String?

    init(store: Store) {
        self.store = store
    }

    static let isAvailable: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.ubiquity-kvstore-identifier" as CFString, nil) != nil
    }()

    var enabled: Bool { store.syncsWithICloud }
    var isActive: Bool { enabled && Self.isAvailable }
    var signedIn: Bool { FileManager.default.ubiquityIdentityToken != nil }

    func start() {
        guard Self.isAvailable, observer == nil else { return }
        observer = MainThread.observe(NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: keyValues) { [weak self] in
            guard let self, self.isActive else { return }
            self.pull()
        }
        store.settings.$value.dropFirst().debounce(for: .seconds(1), scheduler: RunLoop.main).sink { [weak self] _ in
            MainThread.next {
                guard let self, self.isActive, !self.applying else { return }
                self.push()
            }
        }.store(in: &bag)
        if isActive { keyValues.synchronize() }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        bag.removeAll()
    }

    func requestEnable(_ on: Bool) {
        guard on else { setEnabled(false); return }
        guard Self.isAvailable else { return }
        guard signedIn else {
            let alert = NSAlert()
            alert.messageText = "Sign in to iCloud"
            alert.informativeText = "To keep all your Macs in sync, sign in to your iCloud account in System Settings."
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane?AppleAccount") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        keyValues.synchronize()
        guard remoteSettings() != nil else {
            setEnabled(true)
            push()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Choose Data Source"
        alert.informativeText = "There’s already a backup in iCloud. Select which data you’d like to keep."
        alert.addButton(withTitle: "From iCloud")
        alert.addButton(withTitle: "From This Mac")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: setEnabled(true); pull()
        case .alertSecondButtonReturn: setEnabled(true); push()
        default: break
        }
    }

    private func setEnabled(_ value: Bool) {
        objectWillChange.send()
        store.syncsWithICloud = value
    }

    func remoteSettings() -> WindowsSettings? {
        if let data = keyValues.data(forKey: Self.settingsKey) {
            return SettingsCoding.decode(WindowsSettings.self, from: data, fillingGapsFrom: WindowsSettings())
        }
        guard keyValues.data(forKey: "horizontalCommands") != nil else { return nil }
        return WindowsSettings { [keyValues] in keyValues.object(forKey: $0) }
    }

    func push() {
        guard Self.isAvailable, let data = try? JSONEncoder().encode(store.value) else { return }
        keyValues.set(data, forKey: Self.settingsKey)
        keyValues.synchronize()
        stamp()
    }

    func pull() {
        guard Self.isAvailable, let remote = remoteSettings() else { return }
        applying = true
        store.settings.value = remote.syncedCopy(keepingLocal: store.value)
        applying = false
        stamp()
    }

    private func stamp() {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        lastSyncText = formatter.string(from: Date())
    }
}
