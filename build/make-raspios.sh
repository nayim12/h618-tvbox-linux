#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Build a bootable SD image for the ST-H313_V1.1 (Allwinner H618) TV box that runs the
# real Raspberry Pi OS (64-bit, trixie) userland on top of the H618 boot chain we made:
#   TOC0 U-Boot (secure boot, 2x768 MiB RAM fix) -> Armbian 6.18.65 kernel + uInitrd
#   -> Raspberry Pi OS root filesystem.
# Inputs (in /root/tvbox/pios): raspios.img.xz, h618-bootparts.tar.gz (from the working box).
# Run as root in WSL:  bash make-raspios.sh
set -e
W=/root/tvbox; P=$W/pios; B="$PROJECT_DIR/build"
OUT="$PROJECT_DIR/image/raspios-h618.img"
UB=$W/u-boot/u-boot-sunxi-with-spl.bin
cd $P

[ -s raspios.img ] || { echo ">> unpacking Pi OS image"; xz -dkc raspios.img.xz > raspios.img; }

# Pi OS partition 2 = root filesystem
read P2START P2SECT < <(fdisk -l -o Device,Start,Sectors raspios.img | awk '/img2/{print $2, $3}')
echo ">> Pi OS rootfs at sector $P2START ($((P2SECT/2048)) MiB)"
mkdir -p src dst
mountpoint -q src || mount -o loop,ro,offset=$((P2START*512)) raspios.img src

USED_MB=$(du -sxm src | cut -f1)
ROOT_MB=$(( (USED_MB + 2048 + 255) / 256 * 256 ))   # used + 2 GiB headroom, 256 MiB aligned
echo ">> Pi OS uses ${USED_MB} MiB, new rootfs ${ROOT_MB} MiB"

NEWUUID=$(cat /proc/sys/kernel/random/uuid)
rm -f rootfs.ext4; truncate -s ${ROOT_MB}M rootfs.ext4
mkfs.ext4 -q -L rootfs -U $NEWUUID rootfs.ext4
mountpoint -q dst || mount -o loop rootfs.ext4 dst

echo ">> copying Pi OS files"
rsync -aHAX --numeric-ids src/ dst/

echo ">> adding H618 kernel, modules, Wi-Fi driver, boot files"
tar -xzf h618-bootparts.tar.gz -C dst --keep-directory-symlink

# boot config -> new root filesystem
sed -i "s/^rootdev=.*/rootdev=UUID=$NEWUUID/" dst/boot/armbianEnv.txt
grep -q '^verbosity=' dst/boot/armbianEnv.txt || echo 'verbosity=1' >> dst/boot/armbianEnv.txt

# fstab: single ext4 root; Pi OS's /boot/firmware (FAT) does not exist here
cat > dst/etc/fstab <<EOF
proc            /proc   proc    defaults          0 0
UUID=$NEWUUID   /       ext4    defaults,noatime  0 1
EOF

# keep Pi kernels/firmware/EEPROM tools from being installed or updated (they target Broadcom)
cat > dst/etc/apt/preferences.d/no-rpi-boot <<'EOF'
Package: linux-image-rpi* linux-headers-rpi* linux-image-*-rpi* raspi-firmware rpi-eeprom* raspberrypi-bootloader raspberrypi-kernel*
Pin: release *
Pin-Priority: -1
EOF
ln -sf /dev/null dst/etc/systemd/system/rpi-eeprom-update.service

# SSH on, with the PC's key for root (user-approved)
ln -sf /usr/lib/systemd/system/ssh.service dst/etc/systemd/system/multi-user.target.wants/ssh.service
if [ -f "$B/tvbox_ed25519.pub" ]; then
  mkdir -p dst/root/.ssh && chmod 700 dst/root/.ssh
  tr -d '\r' < "$B/tvbox_ed25519.pub" > dst/root/.ssh/authorized_keys && chmod 600 dst/root/.ssh/authorized_keys
fi

# Wi-Fi: load the SV6256P driver; pre-add the open home network for NetworkManager
echo ssv6x5x > dst/etc/modules-load.d/ssv6x5x.conf
if [ -n "$WIFI_OPEN_SSID" ]; then
  f="dst/etc/NetworkManager/system-connections/$WIFI_OPEN_SSID.nmconnection"
  printf '[connection]\nid=%s\ntype=wifi\nautoconnect=true\n\n[wifi]\nmode=infrastructure\nssid=%s\n\n[ipv4]\nmethod=auto\n\n[ipv6]\nmethod=auto\n' "$WIFI_OPEN_SSID" "$WIFI_OPEN_SSID" > "$f"
  chmod 600 "$f"
fi

echo ">> sessions available:"; ls dst/usr/share/xsessions dst/usr/share/wayland-sessions 2>/dev/null | tr '\n' ' '; echo
sync; umount dst; umount src

# assemble: 4 MiB gap (U-Boot at 8 KiB) + rootfs partition
IMG=$P/raspios-h618.img
rm -f $IMG; truncate -s $(( 4 + ROOT_MB ))M $IMG
printf 'label: dos\nstart=8192, type=83\n' | sfdisk -q $IMG
dd if=$UB of=$IMG bs=1024 seek=8 conv=notrunc status=none
dd if=rootfs.ext4 of=$IMG bs=1M seek=4 conv=notrunc,sparse status=none
fdisk -l $IMG | tail -2
echo ">> U-Boot header: $(dd if=$IMG bs=1 skip=8192 count=8 status=none)"
cp --sparse=always $IMG "$OUT"
ls -la "$OUT"; echo "rootfs UUID $NEWUUID"
