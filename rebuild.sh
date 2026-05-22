#!/bin/sh
set -e

TARGET="ramge@172.20.0.10"
FLAKE_DIR="/home/ramge/sync/gh/NgarumaVTC/nixos"

# Alle Änderungen stagen (Flake sieht nur staged files)
git add .

# mkuu1 deployen (baut lokal, pusht Closure per SSH)
nixos-rebuild switch --flake .#mkuu1 --target-host "$TARGET" --sudo

# Client-Image bauen (auf mkuu1, braucht es im dortigen /nix/store für PXE)
ssh "$TARGET" "sudo nix build ${FLAKE_DIR}#nixosConfigurations.client.config.system.build.toplevel --impure"
