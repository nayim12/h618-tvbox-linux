#!/bin/bash
# Reboot the TV box N times and check it comes back each time (run from Git Bash on the PC).
# Usage: bash reboot-test.sh [count]
N=${1:-3}
KEY="$HOME/.ssh/tvbox_ed25519"
[ -f ~/.tvbox.conf ] && . ~/.tvbox.conf
IP=${TVBOX_IP:?set TVBOX_IP in ~/.tvbox.conf}
S="ssh -i $KEY -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@$IP"
for i in $(seq 1 "$N"); do
  echo "=== reboot $i/$N at $(date +%T)"
  $S 'sync; systemctl reboot' >/dev/null 2>&1
  sleep 15
  t0=$SECONDS
  until $S true 2>/dev/null; do
    if [ $((SECONDS - t0)) -gt 150 ]; then echo "FAIL: no SSH after 165 s"; exit 1; fi
    sleep 3
  done
  echo "  back after ~$((SECONDS - t0 + 15)) s"
  $S 'echo "  up $(uptime -p) | eMMC errors: $(dmesg | grep -c "4022000.mmc: data error") | eth0 $(ip -4 -br addr show eth0 | awk "{print \$3}") | wlan0 $(ip -4 -br addr show wlan0 | awk "{print \$3}") | RAM $(free -m | awk "/Mem:/{print \$2}") MB"'
  # desktop: give LightDM autologin up to 60 s to start the XFCE session
  $S 'for t in $(seq 1 20); do pgrep -x xfce4-session >/dev/null && break; sleep 3; done; echo "  desktop: lightdm $(systemctl is-active lightdm) | xfce4-session $(pgrep -x xfce4-session >/dev/null && echo "running ($(ps -o user= -C xfce4-session | head -1))" || echo MISSING) | Xorg $(pgrep -x Xorg >/dev/null && echo running || echo MISSING)"'
done
echo "=== all $N reboots OK"
