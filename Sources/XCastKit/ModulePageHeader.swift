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
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.gradient)
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 17, weight: .semibold))
                Text(summary).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .help(isEnabled ? "Turn \(name) off" : "Turn \(name) on")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}
