import AppKit
import CryptoKit

@main
struct UpdateTests {
    static func main() throws {
        let fm = FileManager.default
        let args = CommandLine.arguments
        let dir = URL(fileURLWithPath: args[1], isDirectory: true)
        let info = try StagedUpdate.info(dir.appendingPathComponent("Sumlet.app"))
        let key = info["SumletUpdateKey"] as! String
        let build = Int(info["CFBundleVersion"] as! String)!
        let version = info["CFBundleShortVersionString"] as! String
        let data = try Data(contentsOf: dir.appendingPathComponent("Sumlet.update"))
        let archive = try Data(contentsOf: dir.appendingPathComponent("Sumlet-arm64.zip"))
        let release = try Release(data, key: key)
        precondition(UpdateRequest.allowed(release.archive))
        precondition(UpdateRequest.allowed(Release.latest))
        for url in ["http://github.com/x", "https://github.com.example.org", "https://github.com:8000"] {
            precondition(!UpdateRequest.allowed(URL(string: url)))
        }
        precondition(release.version == version && release.build == build)
        try release.verify(archive)
        precondition(release.newer(than: build-1, version: "0.1.0"))
        precondition(!release.newer(than: build+1, version: "0.1.0"))
        precondition(!release.newer(than: build, version: version))
        precondition(!release.newer(than: build-1, version: "10000.0.0"))
        var bad = data
        bad[0] ^= 1
        let otherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        precondition((try? Release(data, key: otherKey)) == nil)
        for malformed in [bad, Data(), data.dropLast(), data.prefix(8), data + data, Data(count: 1025)] {
            precondition((try? Release(malformed, key: key)) == nil)
        }
        var modified = archive
        modified[modified.count / 2] ^= 1
        precondition((try? release.verify(modified)) == nil)
        precondition((try? release.verify(archive.dropLast())) == nil)
        print("Signature, digest, size, malformed input, version and downgrade checks passed")

        // All swaps happen in this scratch directory. The live app is never a target.
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let target = scratch.appendingPathComponent("Sumlet.app")
        let contents = target.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = contents.appendingPathComponent("Info.plist")
        var old = info
        old["CFBundleVersion"] = String(build-1)
        old["CFBundleShortVersionString"] = "0.1.0"
        let original = try PropertyListSerialization.data(fromPropertyList: old, format: .xml, options: 0)
        try original.write(to: plist)
        let staged = try StagedUpdate(release, bytes: archive, target: target)
        let extra = staged.bundle.appendingPathComponent("Contents/Resources/other")
        try Data().write(to: extra)
        precondition((try? StagedUpdate.validateLayout(staged.bundle)) == nil)
        try fm.removeItem(at: extra)
        let disposable = try StagedUpdate(release, bytes: archive, target: target)
        let icon = disposable.bundle.appendingPathComponent("Contents/Resources/Sumlet.icns")
        try fm.removeItem(at: icon)
        try fm.createSymbolicLink(at: icon, withDestinationURL: plist)
        precondition((try? StagedUpdate.validateLayout(disposable.bundle)) == nil)
        disposable.remove()
        print("Redirect, unexpected file and symbolic link checks passed")
        var launched = false
        var result: StagedUpdate.Outcome?
        staged.activate(from: build-1, launch: { url, done in
            launched = true
            precondition((try? StagedUpdate.info(url)["CFBundleVersion"] as? String) == String(build))
            done(false)
        }) { result = $0 }
        let restored = try Data(contentsOf: plist)
        precondition(launched && result == .unchanged && restored == original)
        precondition(!fm.fileExists(atPath: staged.directory.path))
        let retry = try StagedUpdate(release, bytes: archive, target: target)
        if args.contains("--launch") {
            _ = NSApplication.shared
            result = nil
            retry.activate(from: build-1) { result = $0 }
            let deadline = Date(timeIntervalSinceNow: 30)
            while result == nil && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            let installed = NSRunningApplication.runningApplications(withBundleIdentifier: "local.sumlet.calculator")
                .first { $0.bundleURL?.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path }
            guard let installed, installed.isFinishedLaunching, installed.terminate() else {
                fatalError("Replacement app failed to launch")
            }
            for _ in 0..<50 where !installed.isTerminated {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            precondition(installed.isTerminated)
            print("Real replacement launch and exit passed")
        } else {
            retry.activate(from: build-1, launch: { _, done in done(true) }) { result = $0 }
        }
        let updated = try StagedUpdate.info(target)
        precondition(result == .installed && updated["CFBundleVersion"] as? String == String(build))
        precondition(!fm.fileExists(atPath: retry.directory.path))
        let replay = try StagedUpdate(release, bytes: archive, target: target)
        replay.activate(from: build, launch: { _, _ in fatalError("Reinstalled current build") }) { result = $0 }
        precondition(result == .unchanged)
        print("Bundle verification, atomic exchange, simulated failed launch, rollback and replay checks passed")

        if args.contains("--online") {
            _ = UpdateRequest(Release.latest, limit: 1024) { bytes in
                guard bytes == data else { print("Published manifest mismatch"); exit(1) }
                _ = UpdateRequest(release.archive, limit: release.size) { bytes in
                    guard bytes == archive else { print("Published archive mismatch"); exit(1) }
                    print("GitHub latest manifest and versioned ZIP match the signed release")
                    exit(0)
                }
            }
            RunLoop.main.run()
        }
    }
}
