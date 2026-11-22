import SwiftUI

public struct ModulePageHeader: View {
    let name: String
    let summary: String
    let symbol: String
    let color: Color
    @Binding var isEnabled: Bool

    public init(name: String, summary: String, symbol: String, color: Color, isEnabled: Binding<Bool>) {
        self.name = name
        self.summary = summary
        self.symbol = symbol
        self.color = color
        _isEnabled = isEnabled
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            XCastIconBadge(symbol: symbol, color: color, size: 32)
                .opacity(isEnabled ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 14.5, weight: .semibold))
                Text(summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Text(isEnabled ? "On" : "Off")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isEnabled ? Color.green : Color.secondary)
                Toggle("Enable \(name)", isOn: $isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help(isEnabled ? "Turn \(name) off" : "Turn \(name) on")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .animation(.easeOut(duration: 0.15), value: isEnabled)
    }
}
