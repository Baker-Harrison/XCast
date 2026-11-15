import AppKit
import Combine
import Security

/// Synchronises commands and preferences through iCloud key-value storage.
///
/// This needs the iCloud key-value entitlement, which XCast isn't signed with. Without it, sync stays
/// off, the store is never touched, and Settings explains why.
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()
    private lazy var kv = NSUbiquitousKeyValueStore.default
    private var bag = Set<AnyCancellable>()
    private var observer: NSObjectProtocol?
    private var applying = false

    private static let enabledKey = Store.prefix + "preferencesSync"
    @Published private(set) var enabled: Bool = UserDefaults.standard.bool(forKey: CloudSync.enabledKey)
    @Published var lastSyncText: String?

    private let dataKeys = ["horizontalCommands", "verticalCommands"]
    private let scalarKeys = ["snapWindows", "restoreToOriginalSize", "showGreenButtonMenu", "greenButtonDelay",
                              "greenButtonAppearance", "greenButtonModifier", "paddingEnabled", "padding", "fitTightlyToScreenEdges",
                              "highlightActivationAreas", "activationAreaAppearance", "activationAreaScale", "activationAreaEdgeWidth",
                              "activationAreaOutline", "targetAreaAppearance", "targetAreaOutline", "ignoredApps"]

    /// Whether this build of XCast can reach iCloud key-value storage at all.
    static let isAvailable: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.ubiquity-kvstore-identifier" as CFString, nil) != nil
    }()

    /// Sync is on only when the user turned it on and the entitlement is there.
    var isActive: Bool { enabled && CloudSync.isAvailable }

    var signedIn: Bool { FileManager.default.ubiquityIdentityToken != nil }

    func start() {
        guard CloudSync.isAvailable, observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                          object: kv, queue: .main) { _ in
            MainActor.assumeIsolated {
                let sync = CloudSync.shared
                if sync.isActive { sync.pull() }
            }
        }
        Store.shared.objectWillChange.debounce(for: .seconds(1), scheduler: DispatchQueue.main).sink { _ in
            MainActor.assumeIsolated {
                let sync = CloudSync.shared
                guard sync.isActive, !sync.applying else { return }
                sync.push()
            }
        }.store(in: &bag)
        if isActive { kv.synchronize() }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        bag.removeAll()
    }

    func requestEnable(_ on: Bool) {
        guard on else { set(false); return }
        guard CloudSync.isAvailable else { return }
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
        kv.synchronize()
        if kv.data(forKey: "horizontalCommands") != nil {
            let alert = NSAlert()
            alert.messageText = "Choose Data Source"
            alert.informativeText = "There’s already a backup in iCloud. Select which data you’d like to keep."
            alert.addButton(withTitle: "From iCloud")
            alert.addButton(withTitle: "From This Mac")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            switch alert.runModal() {
            case .alertFirstButtonReturn: set(true); pull()
            case .alertSecondButtonReturn: set(true); push()
            default: break
            }
        } else {
            set(true); push()
        }
    }

    private func set(_ v: Bool) { enabled = v; UserDefaults.standard.set(v, forKey: CloudSync.enabledKey) }

    func push() {
        guard CloudSync.isAvailable else { return }
        let d = UserDefaults.standard
        for k in dataKeys { if let v = d.data(forKey: Store.prefix + k) { kv.set(v, forKey: k) } }
        for k in scalarKeys { if let v = d.object(forKey: Store.prefix + k) { kv.set(v, forKey: k) } }
        kv.synchronize(); stamp()
    }

    func pull() {
        guard CloudSync.isAvailable else { return }
        applying = true
        let d = UserDefaults.standard
        for k in dataKeys { if let v = kv.data(forKey: k) { d.set(v, forKey: Store.prefix + k) } }
        for k in scalarKeys { if let v = kv.object(forKey: k) { d.set(v, forKey: Store.prefix + k) } }
        Store.shared.reloadFromDefaults()
        applying = false; stamp()
    }

    private func stamp() {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
        lastSyncText = f.string(from: Date())
    }
}
