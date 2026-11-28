#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Back up the running TV box (Armbian on SD) into a flashable image, without reading the
# whole card: copies the first 4 MiB (MBR + TOC0 U-Boot) and all files of the root fs,
# then rebuilds an ext4 partition (same UUID) sized to the data.
# Run as root in WSL:  bash backup-box.sh [box-ip]
set -e
IP=${1:-${TVBOX_IP:?set TVBOX_IP in ~/.tvbox.conf}}
STAMP=$(date +%Y%m%d-%H%M)
D=/root/tvbox/backup; mkdir -p $D; cd $D
OUTDIR="$PROJECT_DIR/image"

# key for WSL's ssh (Windows copy has open permissions)
install -m 700 -d /root/.ssh
install -m 600 "${TVBOX_KEY_WSL:?set TVBOX_KEY_WSL in ~/.tvbox.conf}" /root/.ssh/tvbox_ed25519
S="ssh -i /root/.ssh/tvbox_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@$IP"

DEV=$($S 'findmnt -no SOURCE / | sed "s/p[0-9]*$//"')
UUID=$($S 'findmnt -no UUID /')
LABEL=$($S 'e2label $(findmnt -no SOURCE /) 2>/dev/null || true')
echo ">> box root on $DEV, UUID $UUID, label '$LABEL'"

echo ">> copying first 4 MiB of $DEV (partition table + U-Boot)"
$S "dd if=$DEV bs=1M count=4 status=none" > head4m.bin
echo "   header at 8 KiB: $(dd if=head4m.bin bs=1 skip=8192 count=8 status=none)"

echo ">> step 1: copying all files raw over Ethernet (no compression on the box)"
set -o pipefail
$S 'sync; tar --one-file-system --numeric-owner --xattrs --acls -cpf - -C / \
      --exclude=./proc --exclude=./sys --exclude=./dev --exclude=./run --exclude=./tmp \
      --exclude=./var/tmp --exclude=./var/cache/apt/archives --exclude=./swapfile .' \
   | pv -f -i 5 -r -b > rootfs-$STAMP.tar
tar -tf rootfs-$STAMP.tar > /dev/null && echo "   tar archive complete: $(du -h rootfs-$STAMP.tar | cut -f1)"
echo ">> step 2: compressing on the PC"
zstd -3 -T0 -q --rm rootfs-$STAMP.tar -o rootfs-$STAMP.tar.zst
zstd -tq rootfs-$STAMP.tar.zst && echo "   compressed archive OK: $(du -h rootfs-$STAMP.tar.zst | cut -f1)"
set +o pipefail

USED_MB=$(zstd -dc rootfs-$STAMP.tar.zst | wc -c | awk '{print int($1/1048576)}')
ROOT_MB=$(( (USED_MB * 12 / 10 + 1024 + 255) / 256 * 256 ))
echo ">> data ${USED_MB} MiB -> partition ${ROOT_MB} MiB"

rm -f rootfs.ext4; truncate -s ${ROOT_MB}M rootfs.ext4
mkfs.ext4 -q ${LABEL:+-L "$LABEL"} -U $UUID rootfs.ext4
mkdir -p mnt; mount -o loop rootfs.ext4 mnt
zstd -dc rootfs-$STAMP.tar.zst | tar --numeric-owner --xattrs --xattrs-include='*' --acls -xpf - -C mnt
mkdir -p mnt/proc mnt/sys mnt/dev mnt/run mnt/tmp mnt/var/tmp mnt/var/cache/apt/archives/partial
chmod 1777 mnt/tmp mnt/var/tmp
sync; umount mnt

IMG=armbian-h618-backup-$STAMP.img
rm -f $IMG; truncate -s $(( 4 + ROOT_MB ))M $IMG
dd if=head4m.bin of=$IMG conv=notrunc status=none           # MBR + U-Boot area as on the card
printf 'label: dos\nstart=8192, type=83\n' | sfdisk -q $IMG  # partition 1 sized to the new fs
dd if=rootfs.ext4 of=$IMG bs=1M seek=4 conv=notrunc,sparse status=none
fdisk -l $IMG | tail -1
echo ">> U-Boot header in image: $(dd if=$IMG bs=1 skip=8192 count=8 status=none)"
cp --sparse=always $IMG "$OUTDIR/"
cp rootfs-$STAMP.tar.zst "$OUTDIR/"
ls -la "$OUTDIR/$IMG" "$OUTDIR/rootfs-$STAMP.tar.zst"
echo ">> BACKUP DONE"
