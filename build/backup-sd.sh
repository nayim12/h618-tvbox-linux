#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Make a flashable backup image from the TV box's SD card attached to WSL with
#   wsl --mount \\.\PHYSICALDRIVE<N> --bare        (admin PowerShell)
# Reads the card read-only: first 4 MiB raw (MBR + TOC0 U-Boot) + all files of partition 1,
# then builds an image with the same filesystem UUID, sized to the data.
# Run as root in WSL:  bash backup-sd.sh
set -e
STAMP=$(date +%Y%m%d-%H%M)
D=/root/tvbox/backup; mkdir -p $D; cd $D
OUTDIR="$PROJECT_DIR/image"

# find the SD card: a ~200+ GB disk whose first partition is ext4 with a TOC0 bootloader at 8 KiB
DEV=""
for d in $(lsblk -dno NAME,TYPE | awk '$2=="disk"{print "/dev/"$1}'); do
  [ "$(dd if=$d bs=1 skip=8192 count=8 status=none 2>/dev/null)" = "TOC0.GLH" ] && DEV=$d && break
done
[ -n "$DEV" ] || { echo "SD card with TOC0 bootloader not found (lsblk below)"; lsblk; exit 1; }
PART=${DEV}1
echo ">> SD card: $DEV ($(lsblk -dno SIZE $DEV)), partition $PART $(blkid -o export $PART | grep -E '^(UUID|LABEL|TYPE)=' | tr '\n' ' ')"
UUID=$(blkid -s UUID -o value $PART); LABEL=$(blkid -s LABEL -o value $PART)

dd if=$DEV of=head4m.bin bs=1M count=4 status=none
echo ">> header at 8 KiB: $(dd if=head4m.bin bs=1 skip=8192 count=8 status=none)"

mkdir -p src; mountpoint -q src || mount -o ro,noload $PART src
USED_MB=$(du -sxm src | cut -f1)
ROOT_MB=$(( (USED_MB * 12 / 10 + 1024 + 255) / 256 * 256 ))
echo ">> data ${USED_MB} MiB -> backup partition ${ROOT_MB} MiB"

rm -f rootfs.ext4; truncate -s ${ROOT_MB}M rootfs.ext4
mkfs.ext4 -q ${LABEL:+-L "$LABEL"} -U $UUID rootfs.ext4
mkdir -p dst; mount -o loop rootfs.ext4 dst
echo ">> copying files"
rsync -aHAX --numeric-ids --info=progress2 src/ dst/
sync; umount dst; umount src

IMG=armbian-h618-backup-$STAMP.img
rm -f $IMG; truncate -s $(( 4 + ROOT_MB ))M $IMG
dd if=head4m.bin of=$IMG conv=notrunc status=none
printf 'label: dos\nstart=8192, type=83\n' | sfdisk -q $IMG
dd if=rootfs.ext4 of=$IMG bs=1M seek=4 conv=notrunc,sparse status=none
e2fsck -fn -E journal_only rootfs.ext4 >/dev/null 2>&1; e2fsck -fn rootfs.ext4 | tail -1
echo ">> U-Boot header in image: $(dd if=$IMG bs=1 skip=8192 count=8 status=none)"
cp --sparse=always $IMG "$OUTDIR/"
ls -la "$OUTDIR/$IMG"
echo ">> BACKUP DONE - you can now detach the card:  wsl --unmount \\\\.\\PHYSICALDRIVE<N>"
