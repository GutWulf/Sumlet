import AppKit

// Everything runs on the main queue except staging. No background service,
// repeating timer or persistent network connection is needed.
final class Updater: NSObject {
    private let prefs = UserDefaults.standard
    private let current = Bundle.main.infoDictionary!
    private var checking = false
    private var installing = false
    private var attempted = false
    private(set) var restarting = false
    private(set) var available: Release?
    var changed: (() -> Void)?
    var canRestart: (() -> Bool)?
    var prepare: (() -> Void)?
    private var automatic: Bool { !prefs.bool(forKey: "updates.disabled") }
    private var unattended: Bool { automatic && prefs.bool(forKey: "updates.install") }
    private var version: String { current["CFBundleShortVersionString"] as! String }
    private var build: Int { Int(current["CFBundleVersion"] as! String)! }
    private var key: String { current["SumletUpdateKey"] as! String }

    func onOpen() {
        #if QA
        guard CommandLine.arguments.contains("--live-updates") else { return }
        #endif
        guard automatic else { return }
        let elapsed = Date().timeIntervalSince1970 - prefs.double(forKey: "updates.last")
        if elapsed < 0 || elapsed >= 86400 { check() }
        else if available == nil, let data = prefs.data(forKey: "updates.pending"),
                let release = try? Release(data, key: key), release.newer(than: build, version: version) {
            available = release
            changed?()
        }
    }

    func onHide() {
        if unattended && !attempted && canRestart?() == true { install(manual: false) }
    }

    func addItems(to menu: NSMenu) {
        let sub = NSMenu()
        let title = installing ? "Installing…" : checking ? "Checking…" : "Check for Updates…"
        if let release = available, !installing && !checking {
            menu.addItem(withTitle: "Update to \(release.version) & Restart", action: #selector(startInstall), keyEquivalent: "").target = self
            sub.addItem(withTitle: "Release Notes", action: #selector(notes), keyEquivalent: "").target = self
        }
        let checkItem = sub.addItem(withTitle: title, action: installing || checking ? nil : #selector(manualCheck), keyEquivalent: "")
        checkItem.target = self
        sub.addItem(.separator())
        let auto = sub.addItem(withTitle: "Check Daily", action: #selector(toggleCheck), keyEquivalent: "")
        auto.target = self
        auto.state = automatic ? .on : .off
        let install = sub.addItem(withTitle: "Install When Hidden", action: automatic ? #selector(toggleInstall) : nil, keyEquivalent: "")
        install.target = self
        install.state = unattended ? .on : .off
        menu.addItem(withTitle: installing ? "Installing Update…" : "Updates · \(version)", action: nil, keyEquivalent: "").submenu = sub
    }

    @objc private func toggleCheck() {
        prefs.set(automatic, forKey: "updates.disabled")
        if automatic { onOpen() } else { prefs.removeObject(forKey: "updates.install") }
    }
    @objc private func toggleInstall() {
        prefs.set(!unattended, forKey: "updates.install")
    }
    @objc private func manualCheck() { check(manual: true) }
    @objc private func startInstall() { install(manual: true) }
    @objc private func notes() {
        if let available { NSWorkspace.shared.open(available.notes) }
    }

    private func alert(_ title: String, _ detail: String) {
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = detail
        dialog.runModal()
    }

    private func check(manual: Bool = false) {
        guard !checking && !installing else { return }
        checking = true
        prefs.set(Date().timeIntervalSince1970, forKey: "updates.last")
        _ = UpdateRequest(Release.latest, limit: 1024) { [weak self] data in
            guard let self else { return }
            self.checking = false
            guard let data, let release = try? Release(data, key: self.key),
                  release.build >= self.prefs.integer(forKey: "updates.highest") else {
                if manual { self.alert("Couldn’t check for updates", "GitHub was unreachable or the release couldn’t be verified. Your app is unchanged.") }
                return
            }
            self.prefs.set(release.build, forKey: "updates.highest")
            let newer = release.newer(than: self.build, version: self.version)
            self.prefs.set(newer ? data : nil, forKey: "updates.pending")
            self.available = newer ? release : nil
            self.changed?()
            if !manual { self.onHide(); return }
            guard newer else { self.alert("Sumlet is up to date", "Installed version \(self.version)"); return }
            let dialog = NSAlert()
            dialog.messageText = "Sumlet \(release.version) is available"
            dialog.informativeText = "Your notebooks will be saved before Sumlet restarts."
            dialog.addButton(withTitle: "Update & Restart")
            dialog.addButton(withTitle: "Later")
            dialog.addButton(withTitle: "Release Notes")
            let answer = dialog.runModal()
            if answer == .alertFirstButtonReturn { self.startInstall() }
            else {
                self.attempted = true
                if answer == .alertThirdButtonReturn { self.notes() }
            }
        }
    }

    private func failed() {
        installing = false
        restarting = false
        alert("Couldn’t install the update", "Sumlet kept the current version. Check your connection and make sure Sumlet is in a writable folder, then try again.")
    }

    private func install(manual: Bool) {
        guard let release = available, !checking && !installing else { return }
        attempted = true
        installing = true
        let url = Bundle.main.bundleURL
        _ = UpdateRequest(release.archive, limit: release.size) { [weak self] bytes in
            guard let self else { return }
            guard let bytes else { self.failed(); return }
            DispatchQueue.global(qos: .utility).async {
                let staged = try? StagedUpdate(release, bytes: bytes, target: url)
                DispatchQueue.main.async {
                    guard let staged else { self.failed(); return }
                    guard manual || (self.unattended && self.canRestart?() == true) else {
                        staged.remove()
                        self.installing = false
                        self.attempted = false
                        return
                    }
                    self.restarting = true
                    self.prepare?()
                    staged.activate(from: self.build) { result in
                        switch result {
                        case .installed: NSApp.terminate(nil)
                        case .unchanged: self.failed()
                        case .restoreRequired:
                            self.restarting = false
                            self.installing = false
                            self.alert("Restore the previous version", "Automatic recovery failed. Your previous app is at " + staged.bundle.path)
                            NSWorkspace.shared.activateFileViewerSelecting([staged.bundle])
                        }
                    }
                }
            }
        }
    }
}
