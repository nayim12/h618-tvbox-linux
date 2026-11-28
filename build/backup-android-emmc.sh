#!/bin/bash
# Full, read-only backup of the stock Android eMMC onto the SD card (run on the box as root).
# Copies the whole user area (boot0/toc1 + all 17 partitions) and both eMMC boot areas,
# plus partition table, sizes and SHA-256 checksums. Restore (from Linux on this box):
#   dd if=emmc-full.img of=/dev/mmcblkX bs=4M conv=fsync   (X = the eMMC)
set -e
E=$(for d in /dev/mmcblk[0-9]; do [ -e ${d}boot0 ] && echo $d; done | head -1)   # eMMC has boot areas
[ -n "$E" ] || { echo "eMMC not found"; exit 1; }
grep -q "^$E" /proc/mounts && { echo "$E is mounted - refusing"; exit 1; }
D=/root/android-emmc-backup-$(date +%Y%m%d-%H%M); mkdir -p $D; cd $D
echo ">> backing up $E ($(lsblk -dno SIZE $E)) to $D"
sfdisk -d $E > partition-table.sfdisk 2>/dev/null || true
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL,PARTUUID $E > partitions.txt
cat /sys/block/$(basename $E)/device/{name,cid} > emmc-id.txt 2>/dev/null || true
for b in boot0 boot1; do dd if=${E}$b of=emmc-$b.img bs=1M status=none; done
dd if=$E of=emmc-full.img bs=4M iflag=direct status=progress
sync
echo ">> checksums (source vs copy)"
SRC=$(dd if=$E bs=4M iflag=direct status=none | sha256sum | cut -d" " -f1)
DST=$(sha256sum emmc-full.img | cut -d" " -f1)
echo "eMMC   $SRC"; echo "backup $DST"
sha256sum emmc-*.img > SHA256SUMS
[ "$SRC" = "$DST" ] && echo ">> ANDROID BACKUP VERIFIED: $D" || { echo ">> CHECKSUM MISMATCH"; exit 1; }
ls -la $D
