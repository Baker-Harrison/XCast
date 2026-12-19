import AppKit
import SwiftUI

public struct ModuleLivePill: Identifiable {
    public var id: String
    public var moduleID: String
    public var title: String
    public var subtitle: String?
    public var symbol: String
    public var tint: Color
    public var priority: Int
    public var openAction: @MainActor () -> Void
    public var quickAction: (@MainActor () -> String?)?
    public var quickActionSymbol: String?
    public var quickActionHelp: String?

    public init(
        id: String,
        moduleID: String,
        title: String,
        subtitle: String? = nil,
        symbol: String,
        tint: Color,
        priority: Int = 50,
        openAction: @escaping @MainActor () -> Void,
        quickAction: (@MainActor () -> String?)? = nil,
        quickActionSymbol: String? = nil,
        quickActionHelp: String? = nil
    ) {
        self.id = id
        self.moduleID = moduleID
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.tint = tint
        self.priority = priority
        self.openAction = openAction
        self.quickAction = quickAction
        self.quickActionSymbol = quickActionSymbol
        self.quickActionHelp = quickActionHelp
    }
}

public struct ModuleWorkspace {
    public var id: String
    public var title: String
    public var symbol: String
    public var tint: Color
    public var subtitle: String?
    public var onAppear: (@MainActor () -> Void)?
    public var onDisappear: (@MainActor () -> Void)?
    public var handleKey: (@MainActor (NSEvent) -> Bool)?
    public var makeView: @MainActor () -> AnyView

    public init(
        id: String,
        title: String,
        symbol: String,
        tint: Color,
        subtitle: String? = nil,
        onAppear: (@MainActor () -> Void)? = nil,
        onDisappear: (@MainActor () -> Void)? = nil,
        handleKey: (@MainActor (NSEvent) -> Bool)? = nil,
        makeView: @escaping @MainActor () -> AnyView
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.subtitle = subtitle
        self.onAppear = onAppear
        self.onDisappear = onDisappear
        self.handleKey = handleKey
        self.makeView = makeView
    }
}

public struct FinishWorkspace: Sendable {
    private let action: @MainActor @Sendable () -> Void
    public init(_ action: @escaping @MainActor @Sendable () -> Void) { self.action = action }
    @MainActor public func callAsFunction() { action() }
}

public extension EnvironmentValues {
    @Entry var finishWorkspace = FinishWorkspace {}
}
