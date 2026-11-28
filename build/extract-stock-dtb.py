#!/usr/bin/env python3
"""Find device-tree blobs (FDT) in the stock Android firmware on the eMMC, read-only.
Scans the first 64 MiB of the raw eMMC (boot0/toc1 area) and the 'boot' partition.
Writes /root/stock-dtb/<where>-<offset>.dtb"""
import os, struct, sys

EMMC = sys.argv[1] if len(sys.argv) > 1 else "/dev/mmcblk2"
OUT = "/root/stock-dtb"
os.makedirs(OUT, exist_ok=True)

def scan(path, limit, tag):
    with open(path, "rb") as f:
        data = f.read(limit)
    found, i = 0, 0
    while True:
        i = data.find(b"\xd0\x0d\xfe\xed", i)
        if i < 0:
            break
        size, off_struct, off_strings = struct.unpack(">III", data[i + 4:i + 16])
        version = struct.unpack(">I", data[i + 20:i + 24])[0]
        if 0x100 < size < 0x200000 and off_struct < size and off_strings < size and 16 <= version <= 17:
            name = f"{OUT}/{tag}-{i:#x}.dtb"
            with open(name, "wb") as o:
                o.write(data[i:i + size])
            print(f"{tag}: FDT at {i:#x}, {size} bytes -> {name}")
            found += 1
            i += size
        else:
            i += 4
    return found

n = scan(EMMC, 64 * 1024 * 1024, "raw")
boot = EMMC + "p3"
if os.path.exists(boot):
    n += scan(boot, 32 * 1024 * 1024, "bootpart")
print(f"{n} device tree(s) found")
