import AppKit
import SwiftUI

/// An earbuds glyph inside a ring that fills with the earbuds' battery level.
struct BatteryRing: View {
    let level: Int?
    var charging = false
    var size: CGFloat = 32
    var lineWidth: CGFloat = 2.5
    var symbol = "airpodspro"
    /// A short label ("L", "R") drawn instead of the symbol; reads better than a tiny glyph.
    var letter: String? = nil

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(level ?? 0) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let letter {
                Text(letter).font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: level)
        .accessibilityElement()
        .accessibilityLabel(level.map { "Earbuds battery \($0) percent" } ?? "Earbuds battery unavailable")
    }

    private var color: Color {
        guard let level else { return .clear }
        if charging { return .green }
        return level <= 20 ? .red : .accentColor
    }
}

/// What the menu bar shows next to the icon.
enum MenuBarBattery: String, CaseIterable, Identifiable {
    case off, lowest, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "Icon only"
        case .lowest: "Lowest bud (82%)"
        case .both: "Left and right (L82 R80)"
        }
    }

    /// The text beside the icon, or nil for none.
    func text(left: BudsController.Battery?, right: BudsController.Battery?) -> String? {
        let charging = left?.charging == true || right?.charging == true
        let bolt = charging ? "⚡︎" : ""
        switch self {
        case .off: return nil
        case .lowest:
            return [left?.level, right?.level].compactMap { $0 }.min().map { "\(bolt)\($0)%" }
        case .both:
            guard left != nil || right != nil else { return nil }
            return bolt + [left.map { "L\($0.level)" }, right.map { "R\($0.level)" }].compactMap { $0 }.joined(separator: " ")
        }
    }
}

/// Menu bar version: a template image so it follows the menu bar's light/dark appearance.
enum MenuBarIcon {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

    static func image(level: Int?, connected: Bool, released: Bool = false, text: String? = nil) -> NSImage {
        let text = released || !connected ? nil : text
        let label = text.map { NSAttributedString(string: $0, attributes: [.font: font, .foregroundColor: NSColor.black]) }
        let textWidth = label.map { ceil($0.size().width) + 4 } ?? 0
        let size = NSSize(width: 20 + textWidth, height: 18)
        let image = NSImage(size: size, flipped: false) { full in
            if let label {
                let s = label.size()
                label.draw(at: NSPoint(x: 21, y: (full.height - s.height) / 2))
            }
            let rect = NSRect(x: 0, y: 0, width: 20, height: full.height)
            // Released to the phone: a phone glyph instead of the battery ring, so it's clear the
            // Mac let go on purpose rather than lost the buds.
            if released {
                let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                if let glyph = NSImage(systemSymbolName: "iphone.radiowaves.left.and.right", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) {
                    let g = glyph.size
                    glyph.draw(in: NSRect(x: (rect.width - g.width) / 2, y: (rect.height - g.height) / 2,
                                          width: g.width, height: g.height))
                }
                return true
            }
            let diameter: CGFloat = 16.5
            let ringRect = NSRect(x: (rect.width - diameter) / 2, y: (rect.height - diameter) / 2,
                                  width: diameter, height: diameter).insetBy(dx: 0.9, dy: 0.9)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
            let radius = ringRect.width / 2

            // Track
            NSColor.black.withAlphaComponent(connected ? 0.28 : 0.2).setStroke()
            let track = NSBezierPath(ovalIn: ringRect)
            track.lineWidth = 1.8
            track.stroke()

            // Battery arc, clockwise from 12 o'clock.
            if connected, let level, level > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                              endAngle: 90 - 360 * CGFloat(min(level, 100)) / 100, clockwise: true)
                arc.lineWidth = 1.8
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }

            // Glyph
            let config = NSImage.SymbolConfiguration(pointSize: 7.5, weight: .semibold)
            if let glyph = NSImage(systemSymbolName: "airpodspro", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let g = glyph.size
                glyph.draw(in: NSRect(x: center.x - g.width / 2, y: center.y - g.height / 2, width: g.width, height: g.height),
                           from: .zero, operation: .sourceOver, fraction: connected ? 1 : 0.45)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = released ? "Buds Control, buds with your phone"
            : level.map { "Buds Control, battery \($0)%" } ?? "Buds Control"
        return image
    }
}
