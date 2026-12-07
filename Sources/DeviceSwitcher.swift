import SwiftUI

/// "This Mac | OnePlus 15": which device has the buds, and one tap to move them.
struct DeviceSwitcher: View {
    @ObservedObject var buds: BudsController

    enum Target: Hashable, Identifiable {
        case mac, phone
        var id: Self { self }
    }

    var body: some View {
        LiquidSegmented(items: [Target.mac, .phone], selection: selection, height: 26,
                        onSelect: select) { target, selected in
            HStack(spacing: 5) {
                if busy(target) {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: target == .mac ? "laptopcomputer" : "iphone")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(target == .mac ? "This Mac" : phoneName)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .help(target == .mac ? "Play audio from this Mac" : "Hand the buds to \(phoneName)")
            .accessibilityLabel(target == .mac ? "Use on this Mac" : "Hand to \(phoneName)")
        }
    }

    private var phoneName: String {
        buds.otherHostName ?? buds.hosts.first { !$0.isThisMac }?.name ?? "Phone"
    }

    private var selection: Target? {
        if buds.released { return .phone }
        return buds.link == .connected ? .mac : nil
    }

    private func busy(_ target: Target) -> Bool {
        target == .mac && !buds.released && buds.link == .connecting
    }

    private func select(_ target: Target) {
        switch target {
        case .mac where buds.released || buds.link != .connected: buds.useOnThisMac()
        case .phone where !buds.released: buds.releaseToOtherDevice()
        default: break
        }
    }
}
