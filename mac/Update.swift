import AppKit
import CryptoKit

enum UpdateError: Error {
    case invalid, install
}

// The signed manifest binds the version and length to a SHA-256 digest.
// All download locations are built locally, never supplied by a feed.
struct Release {
    static let base = "https://github.com/GutWulf/Sumlet/releases"
    static let latest = URL(string: base + "/latest/download/Sumlet.update")!
    let build: Int
    let version: String
    let size: Int
    let digest: Data
    let publicKey: String
    var archive: URL { URL(string: Self.base + "/download/v" + version + "/Sumlet-arm64.zip")! }
    var notes: URL { URL(string: Self.base + "/tag/v" + version)! }

    init(_ data: Data, key: String) throws {
        guard data.count <= 1024, let line = data.firstIndex(of: 10), data.last == 10,
              let raw = Data(base64Encoded: key),
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let signature = Data(base64Encoded: data[(line+1)...].dropLast()),
              verifier.isValidSignature(signature, for: data[...line]),
              let text = String(data: data[..<line], encoding: .ascii) else { throw UpdateError.invalid }
        let fields = text.components(separatedBy: " ")
        guard fields.count == 5, fields[0] == "Sumlet-arm64-v1",
              let number = Int(fields[1]), number > 0, String(number) == fields[1],
              let count = Int(fields[3]), (1...4_194_304).contains(count),
              let hash = Data(base64Encoded: fields[4]), hash.count == 32 else { throw UpdateError.invalid }
        let parts = fields[2].components(separatedBy: ".")
        guard parts.count == 3, parts.allSatisfy({ part in
            guard let n = UInt32(part) else { return false }
            return String(n) == part
        }) else { throw UpdateError.invalid }
        build = number
        version = fields[2]
        size = count
        digest = hash
        publicKey = key
    }

    func newer(than number: Int, version current: String) -> Bool {
        build > number && version.compare(current, options: .numeric) == .orderedDescending
    }

    func verify(_ bytes: Data) throws {
        guard bytes.count == size, Data(SHA256.hash(data: bytes)) == digest else { throw UpdateError.invalid }
    }
}

// One short-lived request. Enforce a limit even without a Content-Length.
final class UpdateRequest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let done: (Data?) -> Void
    private var bytes = Data()

    init(_ url: URL, limit: Int, done: @escaping (Data?) -> Void) {
        self.limit = limit
        self.done = done
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = limit <= 1024 ? 15 : 90
        let session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session.dataTask(with: url).resume()
        session.finishTasksAndInvalidate()
    }

    static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return false }
        return ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.allowed(request.url) ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let ok = Self.allowed(response.url) && (response as? HTTPURLResponse)?.statusCode == 200
            && response.expectedContentLength <= limit
        completionHandler(ok ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= limit - bytes.count else { dataTask.cancel(); return }
        bytes.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        done(error == nil ? bytes : nil)
    }
}

// The replacement stays on the installation volume. No elevated helper is
// used, and a failed exchange never deletes the running app.
struct StagedUpdate {
    let release: Release
    let directory: URL
    let target: URL
    var bundle: URL { directory.appendingPathComponent("Sumlet.app") }

    init(_ release: Release, bytes: Data, target: URL) throws {
        try release.verify(bytes)
        self.release = release
        let fm = FileManager.default
        self.target = target
        directory = target.deletingLastPathComponent().appendingPathComponent(".sumlet-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let zip = directory.appendingPathComponent("release.zip")
            try bytes.write(to: zip, options: .withoutOverwriting)
            try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, directory.path])
            try Self.validateLayout(bundle)
            try Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", bundle.path])
            let info = try Self.info(bundle)
            guard info["CFBundleVersion"] as? String == String(release.build),
                  info["CFBundleShortVersionString"] as? String == release.version,
                  info["SumletUpdateKey"] as? String == release.publicKey else { throw UpdateError.invalid }
        } catch {
            remove()
            throw error
        }
    }

    // The distributed app is a single executable with three resources.
    // Reject links, extra helpers and other unexpected payloads.
    static func validateLayout(_ bundle: URL) throws {
        let fm = FileManager.default
        var files: Set<String> = ["Contents/Info.plist", "Contents/MacOS/Sumlet",
            "Contents/_CodeSignature/CodeResources", "Contents/Resources/Sumlet.icns",
            "Contents/Resources/ecb.xml", "Contents/Resources/rub.json"]
        var dirs: Set<String> = ["Contents", "Contents/MacOS", "Contents/_CodeSignature", "Contents/Resources"]
        guard let paths = fm.enumerator(atPath: bundle.path) else { throw UpdateError.invalid }
        for case let path as String in paths {
            let attrs = try fm.attributesOfItem(atPath: bundle.appendingPathComponent(path).path)
            let type = attrs[.type] as? FileAttributeType
            if type == .typeDirectory && dirs.remove(path) != nil { continue }
            guard type == .typeRegular, files.remove(path) != nil else { throw UpdateError.invalid }
        }
        guard files.isEmpty && dirs.isEmpty else { throw UpdateError.invalid }
    }

    static func info(_ app: URL) throws -> [String:Any] {
        let plist = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == "local.sumlet.calculator",
              info["CFBundleExecutable"] as? String == "Sumlet",
              try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw UpdateError.invalid }
        return info
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.install }
    }

    private func swap() throws {
        guard renameatx_np(AT_FDCWD, target.path, AT_FDCWD, bundle.path, UInt32(RENAME_SWAP)) == 0 else {
            throw UpdateError.install
        }
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

extension StagedUpdate {
    enum Outcome { case installed, unchanged, restoreRequired }

    // Only the signed new bundle can replace the app we actually launched.
    // Keep the old process and its files alive until Launch Services succeeds.
    func activate(from build: Int, launch: (URL, @escaping (Bool) -> Void) -> Void = StagedUpdate.launch,
                  completion: @escaping (Outcome) -> Void) {
        do {
            let old = try Self.info(target)
            let next = try Self.info(bundle)
            guard old["CFBundleVersion"] as? String == String(build),
                  old["SumletUpdateKey"] as? String == release.publicKey,
                  next["SumletUpdateKey"] as? String == release.publicKey,
                  next["CFBundleVersion"] as? String == String(release.build),
                  let version = old["CFBundleShortVersionString"] as? String,
                  release.newer(than: build, version: version) else { throw UpdateError.invalid }
            try swap()
        } catch {
            remove()
            completion(.unchanged)
            return
        }
        launch(target) { ok in
            if !ok {
                do { try swap() } catch { completion(.restoreRequired); return }
            }
            remove()
            completion(ok ? .installed : .unchanged)
        }
    }

    static func launch(_ app: URL, completion: @escaping (Bool) -> Void) {
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: options) { running, error in
            DispatchQueue.main.asyncAfter(deadline: .now()+1) {
                guard error == nil, let running, running.processIdentifier != getpid(),
                      running.bundleIdentifier == "local.sumlet.calculator",
                      running.bundleURL?.standardizedFileURL.path == app.standardizedFileURL.path,
                      !running.isTerminated else { completion(false); return }
                completion(true)
            }
        }
    }
}
