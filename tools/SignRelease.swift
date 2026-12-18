import Foundation
import CryptoKit

// This tool is compiled separately. Only the public key belongs in the app.
let fm = FileManager.default
let directory = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Sumlet Release")
let keyURL = directory.appendingPathComponent("ed25519.key")
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

do {
    let args = CommandLine.arguments
    if args.count == 2 && args[1] == "generate" {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let key = Curve25519.Signing.PrivateKey()
        umask(0o077)
        try key.rawRepresentation.write(to: keyURL, options: .withoutOverwriting)
        print(key.publicKey.rawRepresentation.base64EncodedString())
        exit(0)
    }
    guard args.count == 4 else { fail("Specify Info.plist, ZIP, and output manifest, or generate a new key once.") }
    guard let attrs = try? fm.attributesOfItem(atPath: keyURL.path),
          attrs[.type] as? FileAttributeType == .typeRegular,
          let perms = attrs[.posixPermissions] as? Int, perms & 0o077 == 0 else {
        fail("Missing or insecure signing key. Restore the original key with mode 0600.")
    }
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyURL))
    let plist = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
          info["SumletUpdateKey"] as? String == key.publicKey.rawRepresentation.base64EncodedString(),
          info["CFBundleIdentifier"] as? String == "local.sumlet.calculator",
          let version = info["CFBundleShortVersionString"] as? String,
          let build = info["CFBundleVersion"] as? String else { fail("Wrong signing key or bundle.") }
    let zip = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    let hash = Data(SHA256.hash(data: zip)).base64EncodedString()
    let message = Data("Sumlet-arm64-v1 \(build) \(version) \(zip.count) \(hash)\n".utf8)
    let signature = try key.signature(for: message)
    try (message + Data((signature.base64EncodedString() + "\n").utf8)).write(to: URL(fileURLWithPath: args[3]), options: .atomic)
} catch { fail(error.localizedDescription) }
