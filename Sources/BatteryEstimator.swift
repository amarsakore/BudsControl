import Combine
import Foundation

/// Estimates listening time left from how fast the lower bud's battery has been dropping.
///
/// The drain math is a plain value type (`BatteryDrain`) so it can be checked without buds.
struct BatteryDrain {
    struct Sample { let time: Date; let level: Int }
    private(set) var samples: [Sample] = []

    /// Measured over at least this long and this many percent, so one noisy reading doesn't count.
    static let minSpan: TimeInterval = 10 * 60
    static let minDrop = 3

    mutating func reset() { samples = [] }

    /// Adds a reading. Charging, or a level that went up, starts a new measurement.
    mutating func add(level: Int, charging: Bool, at time: Date) {
        if charging { reset(); return }
        if let last = samples.last {
            if level > last.level { reset() } else if level == last.level { return }
        }
        samples.append(Sample(time: time, level: level))
        // An hour of history is plenty, and old samples would hide a change in volume or ANC.
        while samples.count > 2, let first = samples.first, time.timeIntervalSince(first.time) > 3600 {
            samples.removeFirst()
        }
    }

    /// Percent per minute, once enough has been measured.
    var ratePerMinute: Double? {
        guard let first = samples.first, let last = samples.last else { return nil }
        let span = last.time.timeIntervalSince(first.time)
        let drop = first.level - last.level
        guard span >= Self.minSpan, drop >= Self.minDrop else { return nil }
        return Double(drop) / (span / 60)
    }

    /// Time left at `rate`, rounded to 10 minutes.
    static func remaining(level: Int, ratePerMinute rate: Double) -> TimeInterval? {
        guard rate > 0 else { return nil }
        let minutes = Double(level) / rate
        return (minutes / 10).rounded() * 10 * 60
    }

    static func format(_ t: TimeInterval) -> String {
        let minutes = Int(t / 60)
        if minutes < 60 { return "About \(max(minutes, 10)) min left" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "About \(h) h left" : "About \(h) h \(m) min left"
    }
}

final class BatteryEstimator: ObservableObject {
    @Published private(set) var remaining: TimeInterval?
    private var drain = BatteryDrain()
    private var subscription: AnyCancellable?
    private static let rateKey = "batteryRatePerMin"

    /// Screenshots only: show what a measured rate looks like.
    func setDemo(remaining: TimeInterval) { self.remaining = remaining }

    func observe(_ buds: BudsController) {
        subscription = Publishers.CombineLatest3(buds.$left, buds.$right, buds.$wear)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] left, right, wear in
                self?.update(left: left, right: right, wear: wear)
            }
    }

    private func update(left: BudsController.Battery?, right: BudsController.Battery?,
                        wear: [Int: BudsController.Wear]) {
        let levels = [left?.level, right?.level].compactMap { $0 }
        guard let level = levels.min() else { drain.reset(); remaining = nil; return }
        let charging = left?.charging == true || right?.charging == true
        // Only measure while listening: buds in the case or on the desk barely drain.
        let worn = wear.values.contains(.inEar)
        if charging || !worn { drain.reset() } else { drain.add(level: level, charging: false, at: Date()) }

        if let rate = drain.ratePerMinute { UserDefaults.standard.set(rate, forKey: Self.rateKey) }
        let rate = drain.ratePerMinute ?? UserDefaults.standard.double(forKey: Self.rateKey)
        remaining = charging || !worn ? nil : BatteryDrain.remaining(level: level, ratePerMinute: rate)
    }
}
