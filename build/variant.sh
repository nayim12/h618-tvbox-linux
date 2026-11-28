#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Make a copy of the X96Q image that boots the Transpeed 8K618-T (H618 + AXP313A) device tree
set -e
W=/root/tvbox
OUT="$PROJECT_DIR/image/x96q-uboot_h618-transpeed-dtb.img"
cd "$W"
cp x96q.img variant.img
mount -o loop,offset=$((8192*512)) variant.img mnt
ENV=mnt/boot/armbianEnv.txt
sed -i 's/^verbosity=.*/verbosity=7/; s/^bootlogo=.*/bootlogo=false/' "$ENV"
grep -q '^fdtfile=' "$ENV" && sed -i 's#^fdtfile=.*#fdtfile=allwinner/sun50i-h618-transpeed-8k618-t.dtb#' "$ENV" \
  || echo 'fdtfile=allwinner/sun50i-h618-transpeed-8k618-t.dtb' >> "$ENV"
grep -q '^extraargs=' "$ENV" || echo 'extraargs=ignore_loglevel' >> "$ENV"
echo "--- new armbianEnv.txt"; cat "$ENV"
echo "--- boot.cmd fdtfile usage"; grep -n 'fdtfile' mnt/boot/boot.cmd | head
umount mnt
cp variant.img "$OUT"
sha256sum "$OUT"
ls -la "$OUT"
