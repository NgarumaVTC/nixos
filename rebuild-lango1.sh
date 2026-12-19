#!/usr/bin/env bash
# rebuild-lango1.sh – lango1 lokal bauen und über WireGuard aktivieren.
#
#   ./rebuild-lango1.sh            # switch
#   ./rebuild-lango1.sh boot       # nur Boot-Eintrag (z.B. nach flake update)
#   ./rebuild-lango1.sh dry-build
#
# SSH auf lango1 geht nur über wg0 (172.20.200.1): von einem Admin-Peer
# (mbp2) oder aus dem homelab-VLAN10 über rb5009. Gebaut wird nie auf
# lango1. Den Host-Key nehmen wir aus common/network.nix, nicht aus
# ~/.ssh/known_hosts (Trust on first use entfällt).
#
# Achtung: Ändert der Deploy wg0 (Peers, Keys), vergisst lango1 die
# Endpunkte; die Peers sind bis zu ihrem nächsten Handshake (≤ ~2 min) weg.
set -euo pipefail
cd "$(dirname "$0")"

action=${1:-switch}
target=root@172.20.200.1

kh=$(mktemp); trap 'rm -f "$kh"' EXIT
hostkey=$(nix eval --raw --file common/network.nix lango1.hostKey)
echo "172.20.200.1 $hostkey" > "$kh"
export NIX_SSHOPTS="-o UserKnownHostsFile=$kh -o StrictHostKeyChecking=yes"

# Flake sieht nur, was git kennt: neue Dateien vorher git add (-N reicht).
nixos-rebuild "$action" --flake .#lango1 --target-host "$target"
