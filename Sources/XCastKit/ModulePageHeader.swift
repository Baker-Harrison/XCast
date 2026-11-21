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
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundColor(.white)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 16, weight: .semibold))
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            Toggle("Enable \(name)", isOn: $isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .help(isEnabled ? "Turn \(name) off" : "Turn \(name) on")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}
