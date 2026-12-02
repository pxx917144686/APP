#!/usr/bin/env python3
import struct
import sys
from pathlib import Path

LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
MH_MAGIC_64 = 0xFEEDFACF
MH_MAGIC = 0xFEEDFACE


def encode_version(text):
    parts = [int(p) for p in text.split(".")]
    while len(parts) < 3:
        parts.append(0)
    return (parts[0] << 16) | (parts[1] << 8) | parts[2]


def patch_macho(blob, target):
    if len(blob) < 32:
        return 0
    magic = struct.unpack_from("<I", blob, 0)[0]
    if magic == MH_MAGIC_64:
        header_size = 32
        ncmds = struct.unpack_from("<I", blob, 16)[0]
    elif magic == MH_MAGIC:
        header_size = 28
        ncmds = struct.unpack_from("<I", blob, 16)[0]
    else:
        return 0

    patched = 0
    offset = header_size
    for _ in range(ncmds):
        if offset + 8 > len(blob):
            break
        cmd, cmdsize = struct.unpack_from("<II", blob, offset)
        if cmdsize < 8:
            break
        if cmd == LC_BUILD_VERSION and offset + 16 <= len(blob):
            struct.pack_into("<I", blob, offset + 12, target)
            patched += 1
        elif cmd == LC_VERSION_MIN_IPHONEOS and offset + 12 <= len(blob):
            struct.pack_into("<I", blob, offset + 8, target)
            patched += 1
        offset += cmdsize
    return patched


def patch_archive(path, target):
    data = bytearray(Path(path).read_bytes())
    if data[:8] != b"!<arch>\n":
        raise SystemExit(f"not an ar archive: {path}")

    pos = 8
    members = 0
    total = 0
    while pos + 60 <= len(data):
        header = bytes(data[pos:pos + 60])
        if header[58:60] != b"`\n":
            raise SystemExit(f"bad member header at {pos}")
        raw_name = header[0:16].decode("ascii", "replace").strip()
        try:
            size = int(header[48:58].decode("ascii").strip())
        except ValueError:
            raise SystemExit(f"bad size at {pos}")
        body = pos + 60
        if raw_name.startswith("#1/"):
            name_len = int(raw_name[3:])
            content = body + name_len
        else:
            name_len = 0
            content = body
        end = body + size
        if end > len(data):
            raise SystemExit(f"truncated member at {pos}")
        members += 1
        patched = patch_macho(memoryview(data)[content:end], target)
        total += patched
        pos = end + (size & 1)

    Path(path).write_bytes(bytes(data))
    return members, total


def main():
    if len(sys.argv) < 3:
        raise SystemExit("usage: patch-appleauth-minos.py <version> <archive> [...]")
    target = encode_version(sys.argv[1])
    for arg in sys.argv[2:]:
        members, total = patch_archive(arg, target)
        print(f"{arg}: {members} members, {total} load commands -> {sys.argv[1]}")


if __name__ == "__main__":
    main()
