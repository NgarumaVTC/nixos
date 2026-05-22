#!/bin/sh
set -e

TARGET="ramge@172.20.0.10"

# Alle Änderungen stagen (Flake sieht nur staged files)
git add .

# mkuu1 deployen (baut lokal, pusht Closure per SSH)
# Client-Image wird als Abhängigkeit von web01 automatisch mitgebaut
nixos-rebuild switch --flake .#mkuu1 --target-host "$TARGET" --sudo
