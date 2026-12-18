"""Losslessly recompress the PNG payloads of iconutil's ICNS file at build time."""
import struct
import sys
import zlib
from pathlib import Path


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def compact(data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        return data
    start, end = None, None
    pos = 8
    compressed = bytearray()
    while pos < len(data):
        size, kind = struct.unpack_from(">I4s", data, pos)
        if kind == b"IDAT":
            if start is None:
                start = pos
            elif end != pos:
                return data
            end = pos + size + 12
            compressed.extend(data[pos + 8:end - 4])
        pos += size + 12
    if not compressed:
        return data
    raw = zlib.decompress(compressed)
    packed = zlib.compress(raw, 9)
    if zlib.decompress(packed) != raw:
        raise ValueError("Icon compression failed")
    candidate = data[:start] + png_chunk(b"IDAT", packed) + data[end:]
    return min(candidate, data, key=len)


def main(path):
    original = path.read_bytes()
    if original[:8] != struct.pack(">4sI", b"icns", len(original)):
        raise ValueError("Invalid ICNS header")
    chunks = bytearray()
    pos = 8
    while pos < len(original):
        kind, length = struct.unpack_from(">4sI", original, pos)
        if length < 8 or pos + length > len(original):
            raise ValueError("Invalid ICNS chunk size")
        if kind == b"TOC ":
            return  # Keep ICNS variants with embedded chunk sizes intact.
        data = compact(original[pos + 8:pos + length])
        chunks.extend(struct.pack(">4sI", kind, len(data) + 8))
        chunks.extend(data)
        pos += length
    path.write_bytes(struct.pack(">4sI", b"icns", len(chunks) + 8) + chunks)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
