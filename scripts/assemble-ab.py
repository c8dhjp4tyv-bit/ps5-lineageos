#!/usr/bin/env python3
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
"""Assemble A/B bootstrap files without mounting or modifying any device."""
import argparse
import gzip
import hashlib
import shutil
import stat
import struct
import zlib
from pathlib import Path


def newc(entries):
    archive = bytearray()
    for ino, (name, mode, data) in enumerate(entries + [("TRAILER!!!", 0, b"")], 1):
        encoded = name.encode() + b"\0"
        fields = (ino, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(encoded), 0)
        archive += b"070701" + b"".join(f"{v:08x}".encode() for v in fields)
        archive += encoded
        archive += b"\0" * (-len(archive) % 4)
        archive += data
        archive += b"\0" * (-len(archive) % 4)
    archive += b"\0" * (-len(archive) % 512)
    return bytes(archive)


def metadata():
    data = bytearray(32)
    data[:4] = b"_a\0\0"
    data[4:8] = b"BCAB"
    data[8:10] = bytes((1, 2))
    data[12] = 15 | (7 << 4)
    struct.pack_into("<I", data, 28, zlib.crc32(data[:28]))
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--product-out", type=Path, required=True)
    parser.add_argument("--dispatcher", type=Path, required=True)
    parser.add_argument("--reference-bootfiles", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("output must not exist (never overwrite an earlier test)")
    product, ref = args.product_out, args.reference_bootfiles
    boot = (product / "boot.img").read_bytes()
    if boot[:8] != b"ANDROID!" or struct.unpack_from("<I", boot, 40)[0] != 1:
        parser.error("expected an Android v1 boot image")
    if len(boot) > 128 * 1024 * 1024:
        parser.error("boot image exceeds the raw slot partition")
    args.output.mkdir(parents=True)
    target = args.output / "bootfiles"
    target.mkdir()
    shutil.copy2(product / "kernel", target / "bzImage")
    shutil.copy2(ref / "vram.txt", target / "vram.txt")
    if (ref / "lib").is_dir():
        shutil.copytree(ref / "lib", target / "lib")
    # The installer replaces the disk-specific UUID after partitioning.
    cmdline = (ref / "cmdline.txt").read_text().split()
    cmdline = [x for x in cmdline if not x.startswith(("androidboot.slot_suffix=", "androidboot.boot_part_uuid="))]
    cmdline.append("androidboot.boot_part_uuid=@BOOT_PARTUUID@")
    (target / "cmdline.txt").write_text(" ".join(cmdline) + "\n")
    entries = [("init", stat.S_IFREG | 0o755, args.dispatcher.read_bytes())]
    for name in ("dev", "proc", "sys"):
        entries.append((name, stat.S_IFDIR | 0o755, b""))
    firmware = product / "ramdisk/lib/firmware"
    if not firmware.is_dir():
        parser.error("ramdisk firmware directory is missing")
    for name in ("lib", "lib/firmware"):
        entries.append((name, stat.S_IFDIR | 0o755, b""))
    for f in sorted(firmware.rglob("*")):
        name = "lib/firmware/" + str(f.relative_to(firmware))
        if f.is_symlink():
            parser.error(f"unexpected firmware symlink: {f}")
        entries.append((name, (stat.S_IFDIR | 0o755) if f.is_dir() else (stat.S_IFREG | 0o644), b"" if f.is_dir() else f.read_bytes()))
    (target / "initrd.img").write_bytes(gzip.compress(newc(entries), mtime=0))
    shutil.copy2(args.dispatcher, args.output / "prospero_boot_dispatcher")
    shutil.copy2(product / "boot.img", args.output / "boot.img")
    shutil.copy2(product / "super.img", args.output / "super.img")
    (args.output / "boot-control.bin").write_bytes(metadata())
    # All subsequent copies must be added before regenerating SHA256SUMS.
    sums = []
    for f in sorted(args.output.rglob("*")):
        if f.is_file():
            with f.open("rb") as src:
                digest = hashlib.file_digest(src, "sha256").hexdigest()
            sums.append(f"{digest}  {f.relative_to(args.output)}\n")
    (args.output / "SHA256SUMS").write_text("".join(sums))


if __name__ == "__main__":
    main()
