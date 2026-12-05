import AppKit
import Combine
import Security
import XCastKit

@MainActor
final class CloudSync: ObservableObject {
    static let settingsKey = "windowsSettings.v1"
    private static let stampFormatter: DateFormatter = { let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short; return f }()

    private let store: Store
    private lazy var keyValues = NSUbiquitousKeyValueStore.default
    private var bag = Set<AnyCancellable>(), observer: NSObjectProtocol?, applying = false
    @Published var lastSyncText: String?

    init(store: Store) { self.store = store }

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
            if let self, self.isActive { self.pull() }
        }
        store.settings.$value.dropFirst().debounce(for: .seconds(1), scheduler: RunLoop.main).sink { [weak self] _ in
            MainThread.next { if let self, self.isActive, !self.applying { self.push() } }
        }.store(in: &bag)
        if isActive { keyValues.synchronize() }
    }

    func stop() { if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil; bag.removeAll() }

    func requestEnable(_ on: Bool) {
        guard on else { setEnabled(false); return }
        guard Self.isAvailable else { return }
        guard signedIn else {
            if prompt("Sign in to iCloud", "To keep all your Macs in sync, sign in to your iCloud account in System Settings.",
                      buttons: ["Open System Settings", "Cancel"]) == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane?AppleAccount") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        keyValues.synchronize()
        guard remoteSettings() != nil else { setEnabled(true); push(); return }
        switch prompt("Choose Data Source", "There’s already a backup in iCloud. Select which data you’d like to keep.", buttons: ["From iCloud", "From This Mac", "Cancel"]) {
        case .alertFirstButtonReturn: setEnabled(true); pull()
        case .alertSecondButtonReturn: setEnabled(true); push()
        default: break
        }
    }

    private func prompt(_ title: String, _ message: String, buttons: [String]) -> NSApplication.ModalResponse {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(); return alert.runModal()
    }

    private func setEnabled(_ value: Bool) { objectWillChange.send(); store.syncsWithICloud = value }

    func remoteSettings() -> WindowsSettings? {
        if let data = keyValues.data(forKey: Self.settingsKey) {
            return SettingsCoding.decode(WindowsSettings.self, from: data, fillingGapsFrom: WindowsSettings())
        }
        return keyValues.data(forKey: "horizontalCommands") != nil ? WindowsSettings { [keyValues] in keyValues.object(forKey: $0) } : nil
    }

    func push() {
        guard Self.isAvailable, let data = try? JSONEncoder().encode(store.value) else { return }
        keyValues.set(data, forKey: Self.settingsKey); keyValues.synchronize()
        lastSyncText = Self.stampFormatter.string(from: Date())
    }

    func pull() {
        guard Self.isAvailable, let remote = remoteSettings() else { return }
        applying = true; store.settings.value = remote.syncedCopy(keepingLocal: store.value); applying = false
        lastSyncText = Self.stampFormatter.string(from: Date())
    }
}
