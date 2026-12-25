// Only copy PNG chunks needed for rendering. Preserve compressed pixels and
// standard color declarations. A display-specific ICC profile can identify hardware.
import Foundation
import zlib

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}

func filtered(_ data: Data) -> Data {
    let signature = Data([137,80,78,71,13,10,26,10])
    guard data.starts(with: signature) else { fail("Expected a PNG preview") }
    var out = signature
    var i = signature.count
    var hasPixels = false
    while i + 12 <= data.count {
        let n = data[i..<i+4].reduce(0) { $0 * 256 + Int($1) }
        let end = i + n + 12
        guard end <= data.count else { fail("Truncated PNG chunk") }
        let kind = String(decoding: data[i+4..<i+8], as: UTF8.self)
        let check = data[end-4..<end].reduce(0) { $0 * 256 + Int($1) }
        let actual = data.withUnsafeBytes { bytes in
            crc32(0, bytes.bindMemory(to: UInt8.self).baseAddress! + i + 4, UInt32(n + 4))
        }
        guard actual == check else { fail("Invalid PNG checksum") }
        switch kind {
        case "IHDR", "PLTE", "tRNS", "sRGB", "cICP", "gAMA", "cHRM", "IDAT", "IEND":
            out.append(data[i..<end])
        case "iCCP", "eXIf", "tEXt", "zTXt", "iTXt", "tIME", "pHYs":
            break
        default:
            fail("Unexpected PNG chunk. Review the preview before publishing.")
        }
        if kind == "IDAT" { hasPixels = true }
        if kind == "IEND" && hasPixels && end == data.count { return out }
        i = end
    }
    fail("Invalid PNG ending")
}

let clean = CommandLine.arguments.dropFirst().first == "--clean"
let files = CommandLine.arguments.dropFirst(clean ? 2 : 1)
if files.isEmpty { fail("Pass preview PNG paths to check or --clean followed by paths") }
for file in files {
    let url = URL(fileURLWithPath: file)
    guard url.pathExtension.lowercased() == "png",
          try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
          try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { fail("Expected regular PNG files") }
    let bytes = try Data(contentsOf: url)
    let safe = filtered(bytes)
    if safe != bytes {
        guard clean else { fail("Preview has extra metadata. Run swift tools/PreviewMetadata.swift --clean previews/*.png and review the result.") }
        try safe.write(to: url, options: .atomic)
    }
}
