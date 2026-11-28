#!/bin/bash
# wifi-connect: join a Wi-Fi network on wlan0 (netplan + systemd-networkd).
# Asks for the network name and password; the password is not echoed and is
# stored only in /etc/netplan/30-wifi.yaml (root-only, mode 600).
set -e
[ "$(id -u)" -eq 0 ] || { echo "Run as root."; exit 1; }

echo "Nearby networks:"
ip link set wlan0 up 2>/dev/null || true
iw dev wlan0 scan 2>/dev/null | awk '/^BSS/{s=""} /signal:/{s=$2} /SSID:/{sub(/^[ \t]*SSID: /,""); if($0!="") print s" dBm  "$0}' | sort -rn | uniq | head -10
echo

read -r -p "Network name (SSID): " SSID
[ -n "$SSID" ] || { echo "No SSID given."; exit 1; }
read -r -s -p "Password (leave empty for an open network): " PASS; echo
if [ -n "$PASS" ] && [ ${#PASS} -lt 8 ]; then echo "WPA passwords are at least 8 characters."; exit 1; fi

F=/etc/netplan/30-wifi.yaml
umask 077
# escape for a YAML double-quoted string
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
cat > "$F" <<EOF
network:
  version: 2
  renderer: networkd
  wifis:
    wlan0:
      dhcp4: true
      dhcp6: true
      optional: true
      access-points:
        "$(esc "$SSID")": $( [ -n "$PASS" ] && printf '\n          password: "%s"' "$(esc "$PASS")" || printf '{}' )
EOF
chmod 600 "$F"
unset PASS

echo "Connecting to \"$SSID\" ..."
netplan apply
for i in $(seq 1 30); do
  ip -4 -br addr show wlan0 | grep -q ' [0-9]' && break
  sleep 1
done
echo
ip -br addr show wlan0
iw dev wlan0 link | grep -E 'SSID|signal|tx bitrate' || echo "Not connected yet (check the password and try again)."
