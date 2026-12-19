#!/usr/bin/env bash
# lango1 in-place von Hetzners Debian 13 auf NixOS umstellen.
#
# Warum so: nixos-anywhere braucht kexec, dessen Initrd (~450 MB) nicht in
# 1 GB RAM passt. NIXOS_LUSTRATE (nixos-infect-Weg) gibt es seit 26.11 nicht
# mehr (scripted initrd entfernt). Also zwei Schritte:
#
#   1. prepare – Server läuft mit Debian 13 (Hetzner „Rebuild“), root-SSH per
#      Key geht. Installiert nix-bin per apt, legt den Host-Key ab, kopiert das
#      System, installiert GRUB.
#   2. finish  – Server läuft im Hetzner-Rescue-System (mit SSH-Key aktivieren).
#      Schiebt das Debian-Root nach /old-root, legt Host-Key zurück, bootet.
#
# Zwischen 1 und 2: in der Hetzner-Konsole „Rescue aktivieren & Reset“.
#
# Kommt man nach einem Rebuild nicht per Key auf Debian (Hetzner nimmt die
# Keys vom Anlegen des Servers): Rescue aktivieren, dann
#   ./install-from-debian.sh addkey
# und den Server aus dem Rescue heraus neu starten (macht addkey).
#
# Host-Key: aus secrets/hostkeys/lango1.yaml (sops), oder HOSTKEY_DIR=<dir>
# mit ssh_host_ed25519_key{,.pub}.
set -euo pipefail

HOST=${HOST:-root@5.222.62.146}
FLAKE_DIR=$(cd "$(dirname "$0")/../.." && pwd)
SSHOPTS=(-o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o LogLevel=ERROR)
r() { ssh "${SSHOPTS[@]}" "$HOST" "$@"; }

hostkey_dir() {
  if [ -n "${HOSTKEY_DIR:-}" ]; then echo "$HOSTKEY_DIR"; return; fi
  local d; d=$(mktemp -d /dev/shm/lango1-hk.XXXXXX); chmod 700 "$d"
  (cd "$FLAKE_DIR" &&
   sops -d --extract '["ssh_host_ed25519_key"]' secrets/hostkeys/lango1.yaml > "$d/ssh_host_ed25519_key" &&
   sops -d --extract '["ssh_host_ed25519_key_pub"]' secrets/hostkeys/lango1.yaml > "$d/ssh_host_ed25519_key.pub")
  chmod 600 "$d/ssh_host_ed25519_key"
  echo "$d"
}

put_hostkey() {  # $1 = Zielverzeichnis auf dem Server
  local d; d=$(hostkey_dir)
  r "install -d -m755 $1"
  ssh "${SSHOPTS[@]}" "$HOST" "umask 077; cat > $1/ssh_host_ed25519_key" < "$d/ssh_host_ed25519_key"
  ssh "${SSHOPTS[@]}" "$HOST" "cat > $1/ssh_host_ed25519_key.pub; chmod 644 $1/ssh_host_ed25519_key.pub" < "$d/ssh_host_ed25519_key.pub"
  [ -n "${HOSTKEY_DIR:-}" ] || rm -rf "$d"
}

case "${1:-}" in
  prepare)
    [ "$(r 'grep -c "^ID=debian" /etc/os-release')" = 1 ] || { echo "Ziel ist kein Debian – Abbruch."; exit 1; }
    echo "== System bauen"
    top=$(cd "$FLAKE_DIR" && nix build --no-link --print-out-paths .#nixosConfigurations.lango1.config.system.build.toplevel)
    echo "$top"
    echo "== nix-bin auf Debian"
    r 'DEBIAN_FRONTEND=noninteractive apt-get -qq update && DEBIAN_FRONTEND=noninteractive apt-get -qq install -y nix-bin >/dev/null && nix-store --version'
    echo "== System kopieren"
    NIX_SSHOPTS="${SSHOPTS[*]}" nix copy --to "ssh://$HOST" "$top"
    echo "== Profil setzen, GRUB installieren"
    r "nix-env -p /nix/var/nix/profiles/system --set $top && touch /etc/NIXOS && NIXOS_INSTALL_BOOTLOADER=1 $top/bin/switch-to-configuration boot"
    echo
    echo "prepare fertig. Jetzt in der Hetzner-Konsole: Rescue aktivieren & Reset"
    echo "(mit SSH-Key), dann: $0 finish"
    ;;
  finish)
    [ "$(r hostname)" = rescue ] || { echo "Ziel ist nicht das Rescue-System – Abbruch."; exit 1; }
    r 'set -e; mount /dev/sda1 /mnt; cd /mnt
       test -L nix/var/nix/profiles/system || { echo "Kein NixOS-Profil – erst prepare."; exit 1; }
       mkdir -p old-root
       ls -A | while read -r d; do
         case "$d" in nix|boot|old-root|lost+found) ;; *) mv "$d" old-root/ ;; esac
       done
       mkdir -p etc; touch etc/NIXOS; ls'
    put_hostkey /mnt/etc/ssh
    r 'sync; umount /mnt; (sleep 1; echo b > /proc/sysrq-trigger) >/dev/null 2>&1 &'
    echo "finish fertig, Server bootet NixOS. Debian liegt unter /old-root (später löschen)."
    ;;
  addkey)
    [ "$(r hostname)" = rescue ] || { echo "Ziel ist nicht das Rescue-System – Abbruch."; exit 1; }
    r 'set -e; mount /dev/sda1 /mnt; install -d -m700 /mnt/root/.ssh; cat >> /mnt/root/.ssh/authorized_keys; chmod 600 /mnt/root/.ssh/authorized_keys; umount /mnt; sync; (sleep 1; echo b > /proc/sysrq-trigger) >/dev/null 2>&1 &' \
      < "${PUBKEY:-$HOME/.ssh/id_ed25519.pub}"
    echo "Key eingetragen, Server bootet Debian."
    ;;
  *)
    echo "Aufruf: $0 prepare|finish|addkey"; exit 1 ;;
esac
