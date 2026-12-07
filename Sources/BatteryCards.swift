import SwiftUI

/// Three cards for the left bud, right bud and case: ring, big percentage, and what it's doing.
struct BatteryCards: View {
    @ObservedObject var buds: BudsController

    var body: some View {
        HStack(spacing: 8) {
            BatteryCard(name: "Left", symbol: "L", battery: buds.left, status: status(1, buds.left))
            BatteryCard(name: "Right", symbol: "R", battery: buds.right, status: status(2, buds.right))
            BatteryCard(name: "Case", symbol: "airpods.chargingcase", battery: buds.caseBattery,
                        status: buds.caseBattery?.charging == true ? "Charging" : buds.caseBattery == nil ? "Closed" : "Case")
        }
    }

    private func status(_ side: Int, _ battery: BudsController.Battery?) -> String {
        if battery?.charging == true { return "Charging" }
        switch buds.wear[side] {
        case .inEar: return "In ear"
        case .outOfEar: return "Out"
        case .inCase: return "In case"
        case nil: return battery == nil ? "—" : " "
        }
    }
}

private struct BatteryCard: View {
    let name: String
    let symbol: String
    let battery: BudsController.Battery?
    let status: String

    var body: some View {
        VStack(spacing: 4) {
            BatteryRing(level: battery?.level, charging: battery?.charging == true, size: 30, lineWidth: 2.5,
                        symbol: symbol, letter: symbol.count == 1 ? symbol : nil)
            HStack(spacing: 1) {
                if battery?.charging == true {
                    Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green)
                }
                Text(battery.map { "\($0.level)%" } ?? "—")
                    .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(low ? Color.red : Color.primary)
                    .contentTransition(.numericText())
            }
            Text(status)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .roundedRectGlass(cornerRadius: 14)
        .animation(.snappy, value: battery?.level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    private var low: Bool { battery.map { $0.level <= 20 && !$0.charging } ?? false }

    private var accessibility: String {
        guard let battery else { return "\(name), no reading" }
        return "\(name) \(battery.level) percent" + (status.trimmingCharacters(in: .whitespaces).isEmpty ? "" : ", \(status)")
    }
}
