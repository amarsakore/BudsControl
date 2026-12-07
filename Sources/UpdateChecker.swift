import AppKit
import Foundation

/// Looks for a newer release on GitHub and, when asked, installs it: downloads BudsControl.zip,
/// checks it's a Buds Control bundle, swaps it in for the running app and relaunches.
final class UpdateChecker: ObservableObject {
    struct Release: Equatable {
        let version: String
        let page: URL
        let zip: URL?
        let notes: String
    }

    enum InstallState: Equatable { case idle, downloading, installing, failed(String) }

    @Published private(set) var available: Release?
    @Published private(set) var checking = false
    @Published private(set) var lastResult: String?
    @Published private(set) var install: InstallState = .idle

    private static let endpoint = URL(string: "https://api.github.com/repos/amarsakore/BudsControl/releases/latest")!
    private static let bundleID = "io.github.amarsakore.budscontrol"
    private var timer: Timer?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Checks at launch and then every 24 h, while automatic checks are on.
    func startAutomaticChecks(enabled: @escaping () -> Bool) {
        timer?.invalidate()
        let t = Timer(timeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            if enabled() { self?.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if enabled() { check() }
    }

    func check() {
        guard !checking else { return }
        checking = true
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            var release: Release?
            var message: String
            if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String,
               let page = (json["html_url"] as? String).flatMap(URL.init(string:)) {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if Self.isNewer(version, than: Self.currentVersion) {
                    let assets = json["assets"] as? [[String: Any]] ?? []
                    let zip = assets.first { ($0["name"] as? String) == "BudsControl.zip" }?["browser_download_url"] as? String
                    release = Release(version: version, page: page, zip: zip.flatMap(URL.init(string:)),
                                      notes: Self.summary(of: json["body"] as? String ?? ""))
                    message = "Version \(version) is available."
                } else {
                    message = "You're up to date (\(Self.currentVersion))."
                }
            } else {
                message = "Couldn't check for updates" + (error.map { ": \($0.localizedDescription)" } ?? ".")
            }
            DispatchQueue.main.async {
                self?.available = release
                self?.lastResult = message
                self?.checking = false
            }
        }.resume()
    }

    /// The release notes up to the "Install" section, without Markdown markers.
    static func summary(of body: String) -> String {
        let main = body.components(separatedBy: "\n## Install").first ?? body
        return main.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "## ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Install

    /// Asks first, showing the release notes, then installs. Without a zip it opens the page.
    func promptAndInstall() {
        guard let release = available else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Update to Buds Control \(release.version)?"
        alert.informativeText = String(release.notes.prefix(900))
        alert.addButton(withTitle: release.zip == nil ? "Open Release Page" : "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        if release.zip != nil { alert.addButton(withTitle: "Release Page") }
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let zip = release.zip { download(zip) } else { NSWorkspace.shared.open(release.page) }
        case .alertThirdButtonReturn: NSWorkspace.shared.open(release.page)
        default: break
        }
    }

    private func download(_ url: URL) {
        install = .downloading
        URLSession.shared.downloadTask(with: url) { [weak self] file, response, error in
            guard let self else { return }
            guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                self.fail("Download failed" + (error.map { ": \($0.localizedDescription)" } ?? "."))
                return
            }
            do { try self.installZip(at: file) } catch { self.fail(error.localizedDescription) }
        }.resume()
    }

    private func installZip(at zip: URL) throws {
        DispatchQueue.main.async { self.install = .installing }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("BudsControlUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])

        // Find the app inside and make sure it's really Buds Control, and actually newer.
        let found = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
            .first { $0.pathExtension == "app" }
        guard let newApp = found, let bundle = Bundle(url: newApp),
              bundle.bundleIdentifier == Self.bundleID,
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              Self.isNewer(version, than: Self.currentVersion) else {
            throw UpdateError("The download isn't a newer Buds Control.")
        }
        // Quarantine from the download would make Gatekeeper block the relaunch.
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        let current = Bundle.main.bundleURL
        guard fm.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            throw UpdateError("Can't write to \(current.deletingLastPathComponent().path). Move Buds Control to Applications and try again.")
        }
        // Swap: move the old app aside, move the new one in, and put the old one back on failure.
        let backup = work.appendingPathComponent("old.app")
        try fm.moveItem(at: current, to: backup)
        do {
            try fm.moveItem(at: newApp, to: current)
        } catch {
            try? fm.moveItem(at: backup, to: current)
            throw error
        }
        relaunch(current)
    }

    /// Opens the new copy once this process has exited, then quits. The helper shell is started in
    /// its own session (setsid via nohup + &) so it outlives the app.
    private func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let wait = "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "/usr/bin/nohup /bin/sh -c '\(wait)' sh \"$0\" >/dev/null 2>&1 &", app.path]
        try? p.run()
        p.waitUntilExit()
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private func fail(_ message: String) {
        DispatchQueue.main.async {
            self.install = .failed(message)
            self.lastResult = "Update failed: \(message)"
        }
    }

    @discardableResult
    private func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw UpdateError("\(URL(fileURLWithPath: tool).lastPathComponent) failed (\(p.terminationStatus)).") }
        return p.terminationStatus
    }

    private struct UpdateError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
