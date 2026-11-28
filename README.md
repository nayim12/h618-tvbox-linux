# h618-tvbox-linux

Run **Armbian Linux (Debian 13, kernel 6.18) with a desktop** on a cheap Allwinner **H618**
Android TV box whose board is labelled **`ST-H313_V1.1`** — booting from SD card, with the
stock Android left on the internal eMMC.

Everything here was worked out on real hardware with a USB-serial adapter. Most generic
"H618 TV box" images do **not** boot on this board, for the reasons listed below.

## Download

A ready-to-flash SD image is attached to the
[latest release](https://github.com/nayim12/h618-tvbox-linux/releases/latest):
`armbian-h618-st-h313-v1.0.img.xz` (flash with balenaEtcher or Raspberry Pi Imager; no
need to unpack). First login on the serial console or via SSH: `root` / `1234`, then
Armbian asks you to set your own password and create a user.

The image contains every boot fix below, but not the Wi-Fi driver or the desktop — those are
installed on the box afterwards (see *Building*, last paragraph).

## Hardware

| Part | Chip | Linux status |
|---|---|---|
| SoC | Allwinner **H618** (4× Cortex-A53), **secure boot enabled** | ✅ needs a TOC0 bootloader |
| PMIC | X-Powers **AXP313A** (AXP1530) | ✅ |
| RAM + eMMC | Samsung **KMQN10006M-B318** eMCP: **1.5 GB LPDDR3** (2 × 768 MB ranks) + 8 GB eMMC 5.0 | ✅ with the RAM-layout fix |
| Ethernet | H618 internal 100M EMAC + **AC300** EPHY | ✅ via overlay |
| Wi-Fi | iComm **SV6256P** (SSV6006C, SDIO) | ✅ [cdhigh/armbian_sv6256p](https://github.com/cdhigh/armbian_sv6256p) (DKMS), ~50 Mbit/s |
| HDMI | H618 DE33 / DW-HDMI | ✅ 1080p, framebuffer + Xorg |
| USB | 2× USB-A (one is USB0/OTG, one is **USB2**) | ✅ after enabling USB2/3 |
| Bluetooth | Barrot BR8052 | ❓ untested |
| GPU | Mali-G31 (Panfrost) | ❌ power-domain probe fails; desktop uses software rendering |

## What was wrong, and the fixes

1. **Secure boot.** The SoC's BROM only accepts a **TOC0**-signed SPL and silently falls back
   to Android otherwise. Mainline U-Boot is built with `CONFIG_SPL_IMAGE_TYPE_SUNXI_TOC0=y`;
   a self-generated `root_key.pem` is accepted (no ROTPK is burned on these boxes).
2. **1.5 GB dual-rank RAM.** Mainline's H616 DRAM driver maps each 768 MB rank into a 1 GB
   window, leaving holes at `0x70000000` and `0xB0000000`, and its "1.5 GB" check only probes
   `0xA0000000`, so it reports 2 GB. Linux then used the holes → random freezes, segfaults
   while unpacking packages, kernel Oops. Fix: U-Boot keeps `SUNXI_DRAM_MAX_SIZE=0x60000000`
   for itself and rewrites the memory node passed to Linux to
   `0x40000000+768M` and `0x80000000+768M` (`uboot-split-ranks.patch.sh`).
   Verified with `memtester` on 1.1 GB and heavy `apt` installs.
3. **DRAM settings.** U-Boot uses the `tanix_tx1` LPDDR3 parameters (same RAM type, AXP313,
   1.2 V) at **600 MHz**. The Transpeed kernel DT sets DRAM to 1.36 V (DDR3) — the overlay
   pins **DCDC3 to 1.2 V**.
4. **SD card detect.** The Transpeed DT's card-detect pin (PI16) doesn't match → `broken-cd`.
5. **eMMC HS200.** The eMMC fails in HS200/DDR (`data error, send stop command failed`), which
   made the initramfs hang at "Scanning for Btrfs filesystems". Fix: remove
   `mmc-hs200-1_8v`, `mmc-ddr-1_8v`, `mmc-ddr-3_3v`; `max-frequency = 52 MHz` (what the stock
   firmware uses).
6. **Wrong Wi-Fi driver.** The X96Q image force-loads the UWE5622/AW859A driver
   (`aw859a-wifi`/`aw859a-bluetooth` services) which loops on the missing chip and corrupts
   memory. Masked + `modprobe.blacklist` on the kernel command line.
7. **Ethernet.** Overlay enables EMAC1 + internal AC300 PHY (clocked by PWM5 on PA12),
   copied from the Orange Pi Zero 2W DT.
8. **Dead USB port.** The second USB-A port is on **USB2**, disabled in the Transpeed DT.
   The overlay enables USB2/USB3 and adds USB1's VBUS switch on **PH8**, both taken from the
   stock Android DT (`extract-stock-dtb.py` reads it read-only from the eMMC).

## Repository layout

```
build/
  build.sh                    build TF-A (sun50i_h616) + U-Boot (TOC0, tanix_tx1 DRAM, Transpeed DT)
  uboot-split-ranks.patch.sh  U-Boot patch: hand Linux the two real 768 MB RAM ranges
  h618-ac300-ethernet.dts     DT overlay: Ethernet, DRAM 1.2 V, USB2/3, USB1 VBUS (PH8)
  make-image.sh               build a flashable Armbian image with every fix applied
  make-raspios.sh             experimental: Raspberry Pi OS userland on the same boot chain
  wifi-connect.sh             tiny netplan Wi-Fi helper (minimal image, before NetworkManager)
  extract-stock-dtb.py        dump the stock Android device trees from the eMMC (read-only)
  backup-box.sh               back up the running SD system to a flashable image over the network
  backup-android-emmc.sh      full, verified raw backup of the stock Android eMMC (run on the box)
  fetch-android-backup.sh     copy that backup to the PC, compress, verify
  reboot-test.sh              reboot N times and check network, eMMC, RAM, desktop
  stock-dram-params.txt       DRAM parameters read from the stock Android DT
  uboot-*.txt                 U-Boot console snippets used while debugging (manual boot, RAM probe)
  tvbox.conf.example          local settings (box IP, project path, SSH key) -> ~/.tvbox.conf
serial.ps1                    live serial console for Windows (COM port, logs to a file)
```

## Building

Tested on Windows 11 + WSL Ubuntu 24.04 (all build steps run as root in WSL).

1. `cp build/tvbox.conf.example ~/.tvbox.conf` (in WSL: `/root/.tvbox.conf`) and edit it.
2. Download the Armbian community **X96Q trixie minimal** image (6.18 kernel) and unpack it
   to `/root/tvbox/x96q.img`.
3. Clone U-Boot and TF-A into `/root/tvbox/u-boot` and `/root/tvbox/tf-a`, then run
   `uboot-split-ranks.patch.sh` and `DRAM_MAX=0x60000000 bash build.sh`
   (a TOC0 signing key `root_key.pem` is generated on first build).
4. `dtc -@ -I dts -O dtb -o build/h618-ac300-ethernet.dtbo build/h618-ac300-ethernet.dts`
5. `bash build/make-image.sh` → flash `image/armbian-h618-stable.img` with balenaEtcher.

On the running box afterwards: `apt install linux-headers-current-sunxi64 dkms build-essential`
(match the running kernel), install the SV6256P driver, and optionally
`armbian-config --cmd XFCE05` for the XFCE desktop. Hold `linux-u-boot-*`, the kernel/dtb
packages and the BSP package — an update would overwrite the TOC0 bootloader or the DT fixes.
After a kernel upgrade, re-apply `broken-cd` and the eMMC fix to the new DTB.

## Disclaimer

Use at your own risk. Back up the stock eMMC first (`backup-android-emmc.sh`). The SD card
boot never writes to the eMMC; Android boots again when the SD card is removed.
