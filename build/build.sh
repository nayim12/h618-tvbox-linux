#!/bin/bash
set -e
export CROSS_COMPILE=aarch64-linux-gnu-
cd /root/tvbox
echo "### TF-A"
make -C tf-a -j"$(nproc)" PLAT=sun50i_h616 DEBUG=0 bl31 >/tmp/tfa.log 2>&1 || { tail -30 /tmp/tfa.log; exit 1; }
BL31=$(readlink -f tf-a/build/sun50i_h616/release/bl31.bin); ls -la "$BL31"
echo "### U-Boot"
cd u-boot
make -s distclean
# this box has 1.5 GiB LPDDR3 that probes as 2 GiB: cap usable RAM at 1.5 GiB
git checkout -q arch/arm/mach-sunxi/Kconfig
# only SUNXI_DRAM_MAX_SIZE (do NOT touch SUNXI_BL31_BASE, which shares the same "if MACH_SUN50I_H616" pattern)
sed -i -E "/^config SUNXI_DRAM_MAX_SIZE/,/^$/ s/^\tdefault 0x[0-9a-fA-F]+ if MACH_SUN50I_H616 /\tdefault ${DRAM_MAX:-0x60000000} if MACH_SUN50I_H616 /" arch/arm/mach-sunxi/Kconfig
git diff --stat arch/arm/mach-sunxi/Kconfig
grep -n 'if MACH_SUN50I_H616 ' arch/arm/mach-sunxi/Kconfig | head -2
make -s tanix_tx1_defconfig
# use the H618 Transpeed board DT (has the SD slot); poll for the card instead of trusting its CD pin
TDTS=dts/upstream/src/arm64/allwinner/sun50i-h618-transpeed-8k618-t.dts
sed -i 's#^\tcd-gpios = <&pio 8 16 GPIO_ACTIVE_LOW>;.*#\tbroken-cd;#' "$TDTS"
grep -n -A4 '^&mmc0' "$TDTS"
./scripts/config --set-str DEFAULT_DEVICE_TREE "allwinner/sun50i-h618-transpeed-8k618-t" --set-str OF_LIST "allwinner/sun50i-h618-transpeed-8k618-t" --set-val DRAM_CLK ${DRAM_CLK:-600}
./scripts/config --disable SPL_IMAGE_TYPE_SUNXI_EGON --enable SPL_IMAGE_TYPE_SUNXI_TOC0 --set-val SUNXI_DRAM_MAX_SIZE 0x60000000
make -s olddefconfig
grep -E 'DEFAULT_DEVICE_TREE|DRAM_MAX_SIZE|SPL_IMAGE_TYPE|DRAM_CLK|DRAM_SUNXI_H616|AXP313|DCDC3' .config
[ -f /root/tvbox/root_key.pem ] || openssl genrsa -out /root/tvbox/root_key.pem 2048 2>/dev/null
cp /root/tvbox/root_key.pem root_key.pem
make -j"$(nproc)" BL31="$BL31" SCP=/dev/null >/tmp/uboot.log 2>&1 || { tail -40 /tmp/uboot.log; exit 1; }
grep -iE 'warn|toc0|key' /tmp/uboot.log | tail -15 || true
ls -la u-boot-sunxi-with-spl.bin
echo "### header"; xxd -l 64 u-boot-sunxi-with-spl.bin
