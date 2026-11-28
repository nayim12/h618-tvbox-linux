#!/bin/bash
# local settings (TVBOX_IP, PROJECT_DIR, TVBOX_KEY_WSL) - see tvbox.conf.example
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
PROJECT_DIR=${PROJECT_DIR:?set PROJECT_DIR in ~/.tvbox.conf}
# Copy the Android eMMC backup from the TV box to the PC (run as root in WSL).
# Box sends raw over Ethernet; the PC compresses while receiving; then the SHA-256 of the
# decompressed image is compared with the checksum the box recorded.
set -e
IP=${1:-${TVBOX_IP:?set TVBOX_IP in ~/.tvbox.conf}}
OUT="$PROJECT_DIR/image/android-emmc-backup"
install -m 700 -d /root/.ssh
install -m 600 "${TVBOX_KEY_WSL:?set TVBOX_KEY_WSL in ~/.tvbox.conf}" /root/.ssh/tvbox_ed25519
S="ssh -i /root/.ssh/tvbox_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@$IP"

D=$($S 'ls -d /root/android-emmc-backup-*/ | tail -1')
# wait until the box-side backup script has finished writing SHA256SUMS
$S 'while pgrep -f "^/bin/bash /root/backup-android-emmc.sh" >/dev/null; do sleep 5; done'
NAME=$(basename "$D")
mkdir -p "$OUT/$NAME"; cd "$OUT/$NAME"
echo ">> fetching $D from the box to $OUT/$NAME"

for f in emmc-boot0.img emmc-boot1.img emmc-id.txt partitions.txt partition-table.sfdisk SHA256SUMS; do
  $S "cat $D/$f" > "$f"
done
echo ">> emmc-full.img (7.3 GB raw over Ethernet, compressed on the PC)"
$S "cat $D/emmc-full.img" | pv -f -i 5 -s 7818182656 | zstd -3 -T0 -q -o emmc-full.img.zst

echo ">> verifying"
WANT=$(awk '/emmc-full.img/{print $1}' SHA256SUMS)
GOT=$(zstd -dc emmc-full.img.zst | sha256sum | cut -d" " -f1)
echo "box checksum $WANT"; echo "PC copy      $GOT"
for f in emmc-boot0.img emmc-boot1.img; do grep " $f" SHA256SUMS | sha256sum -c --quiet && echo "$f OK"; done
[ -n "$WANT" ] && [ "$WANT" = "$GOT" ] && echo ">> ANDROID BACKUP STORED ON PC AND VERIFIED" || { echo ">> MISMATCH"; exit 1; }
ls -la
