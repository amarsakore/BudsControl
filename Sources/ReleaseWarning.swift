import AppKit
import Combine
import SwiftUI

/// The bezel shown for a few seconds before auto-release hands the buds to the phone, with a
/// button to keep them on this Mac. Unlike the mode HUD it takes clicks.
final class ReleaseWarning {
    private var panel: NSPanel?
    private var subscription: AnyCancellable?

    func observe(_ buds: BudsController) {
        subscription = buds.$pendingRelease
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak buds] deadline in
                guard let self, let buds else { return }
                if let deadline { self.show(buds: buds, deadline: deadline) } else { self.hide() }
            }
    }

    private func show(buds: BudsController, deadline: Date) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let view = ReleaseWarningView(deviceName: buds.deviceName, phone: buds.otherHostName ?? "your phone",
                                      deadline: deadline) { [weak buds] in buds?.cancelPendingRelease() }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        panel.contentView = host
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + 120,
                                  width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 },
                                             completionHandler: { panel.orderOut(nil) })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        return panel
    }
}

private struct ReleaseWarningView: View {
    let deviceName: String
    let phone: String
    let deadline: Date
    let onKeep: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "iphone.and.arrow.right.outward")
                .font(.system(size: 22, weight: .medium))
                .frame(width: 44, height: 44)
                .tintedCircleGlass(.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    let left = max(0, Int(deadline.timeIntervalSince(context.date).rounded(.up)))
                    Text("Switching to \(phone) in \(left) s").font(.headline).monospacedDigit()
                }
                Text("This Mac has been silent").font(.subheadline).foregroundStyle(.secondary)
            }
            Button("Keep on Mac", action: onKeep)
                .buttonStyle(.glassProminent)
                .controlSize(.regular)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .capsuleGlass()
        .padding(20)
    }
}
