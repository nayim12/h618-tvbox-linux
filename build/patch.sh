#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
set -e
cd /root/tvbox
UB=u-boot/u-boot-sunxi-with-spl.bin
OUT="$PROJECT_DIR/image/armbian-h618-toc0.img"
cp variant.img toc0.img
# clear old bootloader area (8 KiB .. 4 MiB, partition starts at 4 MiB), then write TOC0 U-Boot at 8 KiB
dd if=/dev/zero of=toc0.img bs=1024 seek=8 count=$((4096-8)) conv=notrunc status=none
dd if=$UB of=toc0.img bs=1024 seek=8 conv=notrunc status=none
echo "header at 8K:"; dd if=toc0.img bs=1 skip=8192 count=8 status=none | xxd
fdisk -l toc0.img | tail -2
mount -o loop,offset=$((8192*512)) toc0.img mnt
grep -E 'fdtfile|verbosity|console' mnt/boot/armbianEnv.txt
# kernel DT: same SD card-detect workaround as U-Boot
KDTB=mnt/boot/dtb/allwinner/sun50i-h618-transpeed-8k618-t.dtb
fdtput -d "$KDTB" /soc/mmc@4020000 cd-gpios 2>/dev/null || true
fdtput -t s "$KDTB" /soc/mmc@4020000 broken-cd ""
echo "kernel mmc0 props:"; fdtget -p "$KDTB" /soc/mmc@4020000 | tr '\n' ' '; echo
umount mnt
cp toc0.img "$OUT"
cp $UB "$PROJECT_DIR/image/u-boot-tanix_tx1-toc0.bin"
sha256sum "$OUT"
