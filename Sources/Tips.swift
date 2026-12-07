import SwiftUI

/// One suggestion for the popover. Picked by `Tips.pick`, which only looks at plain values so
/// the priority order can be checked without buds.
struct Tip: Equatable {
    enum Action: Equatable { case installUpdate, enableAutoRelease, enableAutoTakeBack }

    let id: String
    let symbol: String
    let text: String
    var actionTitle: String? = nil
    var action: Action? = nil
    var warning = false
}

enum Tips {
    struct Inputs {
        var updateVersion: String?
        var left: BudsController.Battery?
        var right: BudsController.Battery?
        var wear: [Int: BudsController.Wear] = [:]
        var remaining: TimeInterval?
        var otherHost: String?
        var released = false
        var autoRelease = false
        var autoTakeBack = true
        var dismissed: Set<String> = []
    }

    /// The single most useful tip right now, or nil.
    static func pick(_ i: Inputs) -> Tip? {
        candidates(i).first { !i.dismissed.contains($0.id) }
    }

    static func candidates(_ i: Inputs) -> [Tip] {
        var tips: [Tip] = []
        if let v = i.updateVersion {
            tips.append(Tip(id: "update-\(v)", symbol: "arrow.down.circle", text: "Buds Control \(v) is available",
                            actionTitle: "Update", action: .installUpdate))
        }
        let buds: [(String, BudsController.Battery?)] = [("Left", i.left), ("Right", i.right)]
        if let (side, b) = buds.compactMap({ s, b in b.map { (s, $0) } })
            .filter({ !$0.1.charging && $0.1.level <= 10 }).min(by: { $0.1.level < $1.1.level }) {
            tips.append(Tip(id: "critical", symbol: "battery.0percent",
                            text: "\(side) bud at \(b.level)%. Put it in the case soon", warning: true))
        }
        if let r = i.remaining, r < 30 * 60 {
            tips.append(Tip(id: "remaining", symbol: "hourglass.bottomhalf.filled",
                            text: "\(BatteryDrain.format(r)) of listening", warning: true))
        }
        if let l = i.left, let r = i.right, !l.charging, !r.charging, abs(l.level - r.level) > 25 {
            let faster = l.level < r.level ? "Left" : "Right"
            tips.append(Tip(id: "imbalance", symbol: "scalemass",
                            text: "\(faster) bud is draining faster. Swap which one you use for calls?"))
        }
        if let phone = i.otherHost, !i.released, !i.autoRelease {
            tips.append(Tip(id: "autoRelease", symbol: "iphone.and.arrow.right.outward",
                            text: "Switch to \(phone) automatically when this Mac is quiet?",
                            actionTitle: "Turn on", action: .enableAutoRelease))
        }
        if i.released, !i.autoTakeBack {
            tips.append(Tip(id: "autoTakeBack", symbol: "macbook.and.iphone",
                            text: "Bring the buds back automatically when this Mac plays audio?",
                            actionTitle: "Turn on", action: .enableAutoTakeBack))
        }
        let l = i.wear[1], r = i.wear[2]
        if (l == .inEar && r == .outOfEar) || (l == .outOfEar && r == .inEar) {
            tips.append(Tip(id: "oneOut", symbol: l == .outOfEar ? "airpod.left" : "airpod.right",
                            text: "\(l == .outOfEar ? "Left" : "Right") bud is out of your ear"))
        }
        return tips
    }
}

/// The tip shown in the popover: icon, one line, optional action and a close button.
struct TipCard: View {
    let tip: Tip
    let perform: (Tip.Action) -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: tip.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tip.warning ? Color.orange : Color.accentColor)
                .frame(width: 22)
            Text(tip.text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let title = tip.actionTitle, let action = tip.action {
                Button(title) { perform(action) }
                    .buttonStyle(.glassProminent)
                    .tint(tip.warning ? .orange : .accentColor)
                    .controlSize(.small)
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss tip")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .roundedRectGlass(cornerRadius: 14)
    }
}
