import SwiftUI
import IOBluetooth

struct BudsControlApp: App {
    @ObservedObject private var buds = AppModel.shared.buds
    @ObservedObject private var updates = AppModel.shared.updates
    @AppStorage("menuBarBattery") private var menuBarBattery = MenuBarBattery.lowest

    init() {
        AppModel.shared.start()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(buds: buds, updates: updates, estimator: AppModel.shared.estimator)
        } label: {
            // Earbuds glyph inside a ring showing the earbuds' battery; dimmed while disconnected.
            Image(nsImage: MenuBarIcon.image(level: buds.budsBattery, connected: buds.link == .connected,
                                             released: buds.released,
                                             text: menuBarBattery.text(left: buds.left, right: buds.right)))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Borderless windows can't become key by default; snapshots need key so controls draw active.
final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot") {
    // Renders the popover, Settings and the menu bar icon to PNGs (for docs and PRs), using the
    // live buds state, without needing Screen Recording permission.
    let dir = URL(fileURLWithPath: args.count > i + 1 ? args[i + 1] : ".")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    NSApplication.shared.setActivationPolicy(.accessory)
    let model = AppModel.shared
    let demo = args.contains("--demo")
    if demo {
        // Replies in the format real Buds Pro 3 send (product ID, EQ, low latency, gestures).
        // Battery, wear and the noise mode are set to a typical listening session: L 82 %,
        // R 76 %, case 64 % charging, both in ear, ANC Max. The multipoint list uses made-up
        // addresses and names.
        func hostEntry(_ address: [UInt8], _ reserved: UInt8, connected: Bool, thisMac: Bool, _ name: String) -> [UInt8] {
            let n = Array(name.utf8)
            return address.reversed() + [reserved, connected ? 2 : 0, thisMac ? 1 : 0, UInt8(n.count)] + n
        }
        let hostList: [UInt8] = [0x00, 0x03]
            + hostEntry([0x02, 0x00, 0x00, 0x00, 0x00, 0x01], 0x0D, connected: true, thisMac: false, "OnePlus 15")
            + hostEntry([0x02, 0x00, 0x00, 0x00, 0x00, 0x02], 0x0F, connected: true, thisMac: true, "MacBook Pro")
            + [0, 0, 0, 0, 0, 0, 0x03, 0, 0, 0]
        let hex = [
            "AA 0B 00 00 03 81 01 04 00 00 14 40 06",
            "AA 0F 00 00 06 81 03 08 00 00 03 01 52 02 4C 03 C0",
            "AA 0D 00 00 09 81 04 06 00 00 02 01 03 02 03",
            "AA 0D 00 00 0C 81 05 06 00 00 01 01 00 10",
            "AA 09 00 00 0F 81 06 02 00 00 00",
            "AA 0B 00 00 0D 81 07 04 00 00 01 06 00",
            "AA 39 00 00 08 81 08 32 00 00 0C 01 01 01 01 01 01 02 06 01 01 03 12 01 01 04 08 01 01 06 12 01 01 05 07 02 01 01 01 02 01 02 06 02 01 03 05 02 01 04 08 02 01 06 12 02 01 05 07",
        ]
        let frames = hex.map { $0.split(separator: " ").compactMap { UInt8($0, radix: 16) } }
            + [[UInt8](Frame(command: Command.multipointQuery | 0x8000, seq: 2, payload: hostList).encoded())]
        model.buds.loadDemoState(frames: frames)
        model.estimator.setDemo(remaining: (4 * 60 + 10) * 60)
    } else {
        model.start()
    }

    /// Shows the view in a real popover-styled window for a moment and captures what the window
    /// server drew, so Liquid Glass and materials come out exactly as on screen. Capturing the
    /// app's own window needs no Screen Recording permission.
    func save(_ view: some View, _ name: String, dark: Bool, width: CGFloat, then next: @escaping () -> Void) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 16
        backdrop.layer?.masksToBounds = true
        backdrop.addSubview(host)
        let window = KeyableWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.contentView = backdrop
        // Draw controls as they look in the focused popover, not greyed out as in a background window.
        NSApp.activate(ignoringOtherApps: true)
        func fit() {
            host.frame.size = NSSize(width: width, height: 10)
            let size = NSSize(width: width, height: host.fittingSize.height)
            host.frame = NSRect(origin: .zero, size: size)
            window.setContentSize(size)
            if let screen = NSScreen.main { window.setFrameOrigin(NSPoint(x: screen.frame.midX - width / 2, y: screen.frame.midY - size.height / 2)) }
        }
        fit()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // Two passes: views like the More panel measure themselves after the first layout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            fit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let id = CGWindowID(window.windowNumber)
                if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .bestResolution]) {
                    let rep = NSBitmapImageRep(cgImage: cg)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
                    print("wrote", name + ".png", cg.width, "x", cg.height)
                } else {
                    print("capture failed for", name)
                }
                window.orderOut(nil)
                next()
            }
        }
    }

    func saveMenuBar(_ name: String, text: String?, dark: Bool) {
        let icon = MenuBarIcon.image(level: model.buds.budsBattery ?? 80, connected: true, text: text)
        let pad: CGFloat = 8, scale: CGFloat = 3
        let size = NSSize(width: (icon.size.width + pad * 2) * scale, height: (icon.size.height + pad) * scale)
        let out = NSImage(size: size)
        out.lockFocus()
        (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        // Template images are drawn black; tint them the way the menu bar does.
        let tinted = NSImage(size: icon.size, flipped: false) { r in
            icon.draw(in: r)
            (dark ? NSColor.white : NSColor.black).set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: NSRect(x: pad * scale, y: pad / 2 * scale, width: icon.size.width * scale, height: icon.size.height * scale))
        out.unlockFocus()
        if let tiff = out.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent(name + ".png"))
            print("wrote", name + ".png")
        }
    }

    // Give the buds time to connect and report battery, wear and the host list.
    DispatchQueue.main.asyncAfter(deadline: .now() + (demo ? 1 : 9)) {
        let buds = model.buds
        print("link:", buds.link, "battery:", buds.left?.level ?? -1, buds.right?.level ?? -1, buds.caseBattery?.level ?? -1,
              "hosts:", buds.hosts.map { "\($0.name)=\($0.connected)" })
        for dark in [false, true] {
            let suffix = dark ? "-dark" : "-light"
            saveMenuBar("menubar-lowest" + suffix, text: MenuBarBattery.lowest.text(left: buds.left, right: buds.right), dark: dark)
            saveMenuBar("menubar-both" + suffix, text: MenuBarBattery.both.text(left: buds.left, right: buds.right), dark: dark)
        }
        // The main popover is shown folded (More closed); the user's own choice is put back after.
        let defaults = UserDefaults.standard
        let wasExpanded = defaults.object(forKey: "moreExpanded")
        defaults.set(false, forKey: "moreExpanded")
        let popover = { MenuView(buds: buds, updates: model.updates, estimator: model.estimator) }
        save(popover(), "popover-light", dark: false, width: 280) {
            save(popover(), "popover-dark", dark: true, width: 280) {
                if let wasExpanded { defaults.set(wasExpanded, forKey: "moreExpanded") } else { defaults.removeObject(forKey: "moreExpanded") }
                save(SettingsView(model: model), "settings-light", dark: false, width: 560) {
                    exit(buds.link == .connected ? 0 : 1)
                }
            }
        }
    }
    NSApplication.shared.run()
} else if args.contains("--sdp") {
    // Lists the RFCOMM services the buds advertise, to debug channel selection.
    let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    guard let d = paired.first(where: { $0.isConnected() && ($0.name ?? "").lowercased().contains("buds") }) else {
        print("no connected buds"); exit(1)
    }
    print("performSDPQuery:", d.performSDPQuery(nil))
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
        for case let r as IOBluetoothSDPServiceRecord in d.services ?? [] {
            var ch: BluetoothRFCOMMChannelID = 0
            let hasRFCOMM = r.getRFCOMMChannelID(&ch) == kIOReturnSuccess
            print("\(r.getServiceName() ?? "?")  rfcomm=\(hasRFCOMM ? String(ch) : "-")")
        }
        exit(0)
    }
    RunLoop.main.run()
} else if let i = args.firstIndex(of: "--watch") {
    // Logs everything the buds send, for N seconds.
    let seconds = Double(args.count > i + 1 ? args[i + 1] : "60") ?? 60
    let started = Date()
    func stamp() -> String { String(format: "[%6.2fs] ", Date().timeIntervalSince(started)) }
    let buds = BudsController()
    buds.log = { dir, text in
        let arrow = switch dir { case .sent: "-> "; case .received: "<- "; case .info: "" }
        print(stamp() + arrow + text); fflush(stdout)
    }
    buds.onHostsChange = { hosts in
        print(stamp() + "HOSTS " + hosts.map { "\($0.name) connected=\($0.connected) self=\($0.isThisMac)" }
            .joined(separator: " | ")); fflush(stdout)
    }
    buds.start()
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    RunLoop.main.run()
} else if let i = args.firstIndex(of: "--scan") {
    // Sends every query once and prints the last reply to each, for diffing between states.
    let label = args.count > i + 1 ? args[i + 1] : "scan"
    let buds = BudsController()
    var replies: [UInt16: [UInt8]] = [:]
    buds.onFrame = { f in replies[f.command] = f.payload }
    buds.start()
    var queries: [(UInt16, [UInt8])] = (UInt16(0x0101)...UInt16(0x0120)).map { ($0, []) }
    queries.append((0x010C, [0x01, 0x01]))
    queries.append((0x010D, [0x2F] + Array(UInt8(1)...UInt8(0x2F))))
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        for (n, q) in queries.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.09) { buds.sendRaw(command: q.0, payload: q.1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(queries.count) * 0.09 + 2) {
            for cmd in replies.keys.sorted() {
                print(label, String(format: "0x%04X", cmd), replies[cmd]!.map { String(format: "%02X", $0) }.joined(separator: " "))
            }
            exit(buds.link == .connected ? 0 : 1)
        }
    }
    RunLoop.main.run()
} else if let i = args.firstIndex(of: "--raw") {
    // Sends each "CMD:PAYLOAD" (hex) argument 2.5 s apart and logs every packet.
    let started = Date()
    let buds = BudsController()
    buds.log = { dir, text in
        let arrow = switch dir { case .sent: "-> "; case .received: "<- "; case .info: "" }
        print(String(format: "[%6.2fs] ", Date().timeIntervalSince(started)) + arrow + text); fflush(stdout)
    }
    buds.start()
    let commands = args[(i + 1)...].map { $0.split(separator: ":", omittingEmptySubsequences: false).map(String.init) }
    for (n, parts) in commands.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4 + Double(n) * 2.5) {
            let digits = Array(parts.count > 1 ? parts[1] : "")
            let payload = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
            buds.sendRaw(command: UInt16(parts[0], radix: 16) ?? 0, payload: payload)
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6 + Double(commands.count) * 2.5) { exit(0) }
    RunLoop.main.run()
} else if let i = args.firstIndex(of: "--cli") {
    // Command-line mode for debugging and scripting, e.g.:
    //   BudsControl.app/Contents/MacOS/BudsControl --cli status
    //   BudsControl.app/Contents/MacOS/BudsControl --cli anc|transparency|off|smart|max|moderate|mild
    //   ... --cli eq=0 | custom=5,0,3,1,4,3 | lowlatency=on | find=on | gesture=left,doubleTap,next
    let action = args.count > i + 1 ? args[i + 1] : "status"
    let buds = BudsController()
    let started = Date()
    buds.log = { dir, text in
        let arrow = switch dir { case .sent: "-> "; case .received: "<- "; case .info: "" }
        print(String(format: "[%5.0fms] ", Date().timeIntervalSince(started) * 1000) + arrow + text)
    }

    // Like a shortcut press: request the mode right away, before the link is even up.
    if let mode = NoiseMode(rawValue: action) {
        buds.setMode(mode)
    } else if let level = ANCLevel(rawValue: action) {
        buds.setMode(.anc, level: level)
    }
    buds.start()

    // Settings beyond noise control need the buds' current state first, so wait for it.
    let parts = action.split(separator: "=", maxSplits: 1).map(String.init)
    if parts.count == 2 {
        var done = false
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            guard !done, buds.link == .connected, buds.eqID != nil, !buds.gestures.isEmpty else { return }
            done = true
            let value = parts[1]
            switch parts[0] {
            case "eq": UInt8(value).map(buds.setEQ)
            case "custom": buds.setCustomEQ(gains: value.split(separator: ",").compactMap { Int($0) })
            case "lowlatency": buds.setGameMode(value == "on")
            case "find": buds.findBuds(value == "on")
            case "gesture":
                let g = value.split(separator: ",").map(String.init)
                if g.count == 3, let side = EarSide.allCases.first(where: { "\($0)" == g[0] }),
                   let gesture = Gesture.allCases.first(where: { "\($0)" == g[1] }),
                   let act = GestureAction.allCases.first(where: { "\($0)" == g[2] }) {
                    buds.setGesture(act, for: gesture, side: side)
                }
            default: print("unknown action \(parts[0])")
            }
        }
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
        print("device:  \(buds.deviceName) [\(buds.productID ?? "?")] \(buds.link)")
        print("mode:    \(buds.mode?.rawValue ?? "unknown")\(buds.level.map { " (\($0.rawValue))" } ?? "")"
              + (buds.noiseBit.map { " [bit \($0)]" } ?? ""))
        print("battery: L \(buds.left?.level ?? -1)%  R \(buds.right?.level ?? -1)%  case \(buds.caseBattery?.level ?? -1)%")
        print("eq:      \(buds.eqID.map(String.init) ?? "?") \(buds.eqChoices.first { $0.id == buds.eqID }?.name ?? "")"
              + (buds.activeCustomEQ.map { " " + $0.bands.map { "\($0.hz)Hz:\($0.gain)" }.joined(separator: " ") } ?? ""))
        print("lowlat:  \(buds.gameMode.map { $0 ? "on" : "off" } ?? "?")")
        print("model:   \(buds.model.name.isEmpty ? "not in catalog" : buds.model.name), capability bits: "
              + (buds.capabilities.map { "\($0.count)" } ?? "none"))
        print("modes:   \(buds.availableModes.map(\.rawValue)) levels: \(buds.availableLevels.map(\.rawValue))")
        print("shows:   " + DeviceFeature.allCases.filter(buds.supports).map { "\($0)" }.joined(separator: " "))
        for side in EarSide.allCases {
            print("gesture: \(side) " + Gesture.allCases.map { "\($0)=\(buds.gestures[side]?[$0].map { "\($0)" } ?? "?")" }
                .joined(separator: " "))
        }
        exit(buds.link == .connected ? 0 : 1)
    }
    RunLoop.main.run()
} else {
    BudsControlApp.main()
}
