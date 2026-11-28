#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Build a ready-to-flash Armbian image for the ST-H313_V1.1 (Allwinner H618) TV box.
# Starts from the stock Armbian X96Q community image and applies every fix found so far.
# Run as root in WSL:  bash make-image.sh
set -e
W=/root/tvbox
B="$PROJECT_DIR/build"
OUT="$PROJECT_DIR/image/${IMG_NAME:-armbian-h618-stable.img}"
UB=$W/u-boot/u-boot-sunxi-with-spl.bin          # TOC0, tanix_tx1 DRAM, 600 MHz, 1.5 GiB cap, Transpeed DT
DTBO="$B/h618-ac300-ethernet.dtbo"                # EMAC1 + AC300 PHY, DCDC3 = 1.2 V

cd $W
cp x96q.img stable.img

# 1) bootloader: secure-boot (TOC0) U-Boot at 8 KiB
dd if=/dev/zero of=stable.img bs=1024 seek=8 count=$((4096-8)) conv=notrunc status=none
dd if=$UB of=stable.img bs=1024 seek=8 conv=notrunc status=none

mount -o loop,offset=$((8192*512)) stable.img mnt
R=$W/mnt

# 2) boot config: H618 Transpeed DT + our overlay, quiet console
ENV=$R/boot/armbianEnv.txt
sed -i 's/^verbosity=.*/verbosity=1/; /^extraargs=/d; /^fdtfile=/d; /^user_overlays=/d' $ENV
echo 'fdtfile=allwinner/sun50i-h618-transpeed-8k618-t.dtb' >> $ENV
echo 'user_overlays=h618-ac300-ethernet' >> $ENV
# the UWE5622 driver is loaded from the initramfs too; block it on the kernel command line
echo 'extraargs=modprobe.blacklist=sprdwl_ng,sprdbt_tty,uwe5622_bsp_sdio' >> $ENV
mkdir -p $R/boot/overlay-user
cp "$DTBO" $R/boot/overlay-user/h618-ac300-ethernet.dtbo

# 3) kernel DT: SD card-detect pin unknown on this board -> poll for the card
KDTB=$R/boot/dtb/allwinner/sun50i-h618-transpeed-8k618-t.dtb
fdtput -d $KDTB /soc/mmc@4020000 cd-gpios 2>/dev/null || true
fdtput -t s $KDTB /soc/mmc@4020000 broken-cd ""
# eMMC (mmc@4022000) fails in HS200/DDR on this board (endless "data error" stalls the
# initramfs root search); the vendor runs it at 52 MHz SDR, 8-bit
for p in mmc-hs200-1_8v mmc-ddr-1_8v mmc-ddr-3_3v; do fdtput -d $KDTB /soc/mmc@4022000 $p 2>/dev/null || true; done
fdtput -t u $KDTB /soc/mmc@4022000 max-frequency 52000000

# 4) wrong Wi-Fi/BT driver (UWE5622) off; the board has an SV6256P
sed -i -E 's/^(sprd|uwe5622)/# &/' $R/etc/modules
printf 'blacklist sprdwl_ng\nblacklist sprdbt_tty\nblacklist uwe5622_bsp_sdio\n' > $R/etc/modprobe.d/no-uwe5622.conf

# services that force-load the UWE5622/AW859A driver by name (modprobe sprdwl_ng / sprdbt_tty)
for s in aw859a-wifi aw859a-bluetooth; do
  rm -f $R/etc/systemd/system/multi-user.target.wants/$s.service
  ln -sf /dev/null $R/etc/systemd/system/$s.service
done
printf 'install sprdwl_ng /bin/false\ninstall sprdbt_tty /bin/false\ninstall uwe5622_bsp_sdio /bin/false\n' >> $R/etc/modprobe.d/no-uwe5622.conf

# optional: your own SSH key for root (ADD_SSH_KEY=1), so the box can be managed right after
# first boot. Never set this for images you share.
if [ "${ADD_SSH_KEY:-0}" = 1 ] && [ -f "$B/tvbox_ed25519.pub" ]; then
  mkdir -p $R/root/.ssh && chmod 700 $R/root/.ssh
  cat "$B/tvbox_ed25519.pub" > $R/root/.ssh/authorized_keys && chmod 600 $R/root/.ssh/authorized_keys
fi

# 5) CPU capped at 1.008 GHz until stability is proven
printf 'ENABLE=true\nMIN_SPEED=480000\nMAX_SPEED=1008000\nGOVERNOR=ondemand\n' > $R/etc/default/cpufrequtils

echo "--- armbianEnv.txt"; cat $ENV
echo "--- /etc/modules"; grep -v '^$' $R/etc/modules
umount mnt

cp stable.img "$OUT"
sha256sum "$OUT"
