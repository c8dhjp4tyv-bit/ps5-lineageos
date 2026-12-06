#!/usr/bin/env python3
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
"""Exercise the bootstrap in QEMU using regular files only; no Android/HAL or PS5 test."""
import argparse
import gzip
import runpy
import selectors
import stat
import struct
import subprocess
import time
import uuid
import zlib
from pathlib import Path

PROBE = r"""
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
int main(void) {
    mkdir("/dev",0755); mkdir("/proc",0555);
    mount("devtmpfs","/dev","devtmpfs",0,0);
    mount("proc","/proc","proc",0,0);
    int fd=open("/dev/console",O_RDWR); dup2(fd,1); dup2(fd,2);
    char s[4096]={0}; fd=open("/proc/cmdline",O_RDONLY); read(fd,s,sizeof(s)-1);
    printf("AB1_QEMU_TARGET %s\n",s); fflush(stdout);
    for (;;) pause();
}
"""
BOOT_UUID = uuid.UUID("a5af446c-ae07-4a4a-b079-1c25c8c0397f")
MISC_OFFSET = 528384 * 512
# PS5-only firmware services cannot run on emulated PC hardware. VM-only args.
BLACKLIST = "mp1_init,ps5_fan_init,ps5_led_init,ps5_buzzer_init,ps5_cec_init,ps5_cpufreq_module_init,usbc_dp_init,icc_init"


def disk_image(path, image, metadata, *, command=b"", merge=None, corrupt_b=False):
    sectors = 300 * 2048
    entries = bytearray(128 * 128)
    parts = [("boot", 2048, 4095, BOOT_UUID),
             ("boot_a", 4096, 266239, uuid.uuid4()),
             ("boot_b", 266240, 528383, uuid.uuid4()),
             ("misc", 528384, 536575, uuid.uuid4())]
    for i, (name, start, end, guid) in enumerate(parts):
        entries[i * 128:(i + 1) * 128] = struct.pack(
            "<16s16sQQQ72s", uuid.UUID("0fc63daf-8483-4772-8e79-3d69d8477de4").bytes_le,
            guid.bytes_le, start, end, 0, name.encode("utf-16-le"))
    disk_uuid = uuid.uuid4()

    def header(lba, backup, table):
        data = bytearray(512)
        struct.pack_into("<8sIIIIQQQQ16sQIII", data, 0, b"EFI PART", 0x10000, 92, 0, 0,
                         lba, backup, 34, sectors - 34, disk_uuid.bytes_le, table,
                         128, 128, zlib.crc32(entries))
        struct.pack_into("<I", data, 16, zlib.crc32(data[:92]))
        return data

    mbr = bytearray(512)
    mbr[446:462] = struct.pack("<B3sB3sII", 0, b"\0\x02\0", 0xee, b"\xff" * 3, 1, sectors - 1)
    mbr[510:] = b"\x55\xaa"
    with path.open("wb") as out:
        out.truncate(sectors * 512)
        chunks = [(0, mbr), (512, header(1, sectors - 1, 2)), (1024, entries),
                  ((sectors - 33) * 512, entries), ((sectors - 1) * 512, header(sectors - 1, 1, sectors - 33)),
                  (4096 * 512, image), (266240 * 512, bytes(8) + image[8:] if corrupt_b else image),
                  (MISC_OFFSET + 2048, metadata), (MISC_OFFSET, command)]
        if merge is not None:
            chunks.append((MISC_OFFSET + 32768, merge))
        for offset, data in chunks:
            out.seek(offset)
            out.write(data)


def seal(metadata):
    struct.pack_into("<I", metadata, 28, zlib.crc32(metadata[:28]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kernel", type=Path, required=True)
    parser.add_argument("--dispatcher", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--accel", default="kvm", choices=("kvm", "tcg"))
    args = parser.parse_args()
    if args.output.exists():
        parser.error("output directory must not exist")
    args.output.mkdir(parents=True)
    work = args.output.resolve()
    helpers = runpy.run_path(str(Path(__file__).resolve().with_name("assemble-ab.py")))
    pack = helpers["newc"]
    (work / "probe.c").write_text(PROBE)
    subprocess.run(["gcc", "-static", "-Os", str(work / "probe.c"), "-o", str(work / "probe")], check=True)
    dirs = [(s, stat.S_IFDIR | 0o755, b"") for s in ("dev", "proc", "sys")]
    bootstrap = gzip.compress(pack([("init", stat.S_IFREG | 0o755, args.dispatcher.read_bytes())] + dirs), mtime=0)
    (work / "bootstrap.img").write_bytes(bootstrap)
    ramdisk = gzip.compress(pack([("init", stat.S_IFREG | 0o755, (work / "probe").read_bytes())] + dirs), mtime=0)
    kernel = args.kernel.read_bytes()
    header = bytearray(4096)
    header[:8] = b"ANDROID!"
    struct.pack_into("<I", header, 8, len(kernel))
    struct.pack_into("<I", header, 16, len(ramdisk))
    struct.pack_into("<I", header, 36, 4096)
    struct.pack_into("<I", header, 40, 1)
    struct.pack_into("<I", header, 1644, 1648)
    cmd = b"console=ttyS0,115200"
    header[64:64 + len(cmd)] = cmd
    image = bytes(header) + kernel + bytes(-len(kernel) % 4096) + ramdisk
    initial = helpers["metadata"]()
    active_b = bytearray(initial)
    active_b[12] = 14 | 0x90
    active_b[14] = 15 | (6 << 4)
    seal(active_b)
    exhausted = bytearray(active_b)
    exhausted[14] = 15
    seal(exhausted)
    corrupt = bytearray(initial)
    corrupt[28] ^= 1
    merging = bytearray(64)
    merging[0] = 2
    struct.pack_into("<I", merging, 1, 0x56740ab0)
    merging[5:7] = bytes((3, 1))
    cases = [("slot-a", initial, "_a", {}),
             ("slot-b", active_b, "_b", {}),
             ("exhausted-b", exhausted, "_a", {}),
             ("bad-b-image", active_b, "_a", {"corrupt_b": True}),
             ("bad-crc", corrupt, "STOP: invalid boot control metadata", {}),
             ("merge-guard", initial, "STOP: refusing rollback during snapshot merge", {"merge": merging}),
             ("recovery-guard", initial, "STOP: BCB recovery/bootloader commands", {"command": b"boot-recovery"})]
    for name, metadata, expected, extra in cases:
        disk = work / (name + ".img")
        disk_image(disk, image, metadata, **extra)
        cmdline = f"root=/dev/ram0 rw rdinit=/init console=ttyS0,115200 initcall_blacklist={BLACKLIST} androidboot.boot_part_uuid={BOOT_UUID} panic=0"
        command = ["qemu-system-x86_64", "-machine", f"q35,accel={args.accel}",
                   "-cpu", "host" if args.accel == "kvm" else "max", "-m", "2048", "-smp", "2",
                   "-display", "none", "-serial", "stdio", "-monitor", "none", "-no-reboot",
                   "-kernel", str(args.kernel.resolve()), "-initrd", str(work / "bootstrap.img"),
                   "-append", cmdline, "-device", "qemu-xhci", "-drive",
                   f"if=none,id=usb,file={disk},format=raw", "-device", "usb-storage,drive=usb"]
        log = bytearray()
        with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as vm:
            selector = selectors.DefaultSelector()
            selector.register(vm.stdout, selectors.EVENT_READ)
            deadline = time.monotonic() + (45 if args.accel == "kvm" else 120)
            success = False
            try:
                while time.monotonic() < deadline and vm.poll() is None:
                    for key, _ in selector.select(timeout=1):
                        data = key.fileobj.read1(65536)
                        if not data:
                            break
                        log.extend(data)
                    text = log.decode(errors="replace")
                    if expected.startswith("_"):
                        success = any(line.startswith("AB1_QEMU_TARGET ") and f"androidboot.slot_suffix={expected}" in line for line in text.splitlines())
                    else:
                        success = expected in text
                    if success:
                        break
            finally:
                selector.close()
                vm.terminate()
                try:
                    remaining, _ = vm.communicate(timeout=5)
                except subprocess.TimeoutExpired:
                    vm.kill()
                    remaining, _ = vm.communicate()
                log.extend(remaining)
                (work / (name + ".log")).write_bytes(log)
        if not success:
            raise RuntimeError(f"{name}: expected {expected}; inspect {work / (name + '.log')}")
        with disk.open("rb") as source:
            source.seek(MISC_OFFSET + 2048)
            after = source.read(32)
        if expected.startswith("_"):
            selected = ord(expected[1]) - ord("a")
            want = bytearray(metadata)
            if not want[12 + 2 * selected] & 0x80:
                want[12 + 2 * selected] -= 0x10
            want[:4] = expected.encode() + bytes(2)
            seal(want)
            assert after == want, f"{name}: wrong persisted metadata"
        else:
            assert after == metadata, f"{name}: STOP modified metadata"
        # Keep small logs, not hundreds of megabytes of disposable VM disk data.
        disk.unlink()
        print(f"{name}: PASS", flush=True)
    print("QEMU-only bootstrap tests passed; PS5 and Android OTA are NOT tested.")


if __name__ == "__main__":
    main()
