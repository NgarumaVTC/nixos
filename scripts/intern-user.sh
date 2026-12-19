#!/usr/bin/env bash
# Konten für den internen Bereich https://www.ngarumavtc.org/intern/ pflegen.
#
#   scripts/intern-user.sh list              Benutzernamen anzeigen
#   scripts/intern-user.sh add <name>        Konto anlegen oder Passwort neu setzen;
#                                            das Passwort wird erzeugt und EINMAL angezeigt
#   scripts/intern-user.sh add -p <name>     dasselbe, Passwort selbst eingeben
#   scripts/intern-user.sh del <name>        Konto löschen
#
# Die Konten stehen als htpasswd-Zeilen (bcrypt) in secrets/mkuu2.yaml unter
# intern_htpasswd. Wirksam erst nach dem Deploy von mkuu2 (nixos-rebuild switch --flake .#mkuu2 --target-host root@172.19.96.21).
# Braucht den Ngaruma-sops-Key (SOPS_AGE_KEY_CMD bzw. SOPS_AGE_KEY_FILE).
set -euo pipefail

cd "$(dirname "$0")/.."
f=secrets/mkuu2.yaml
key='["intern_htpasswd"]'

die() { echo "$*" >&2; exit 1; }
usage() { sed -n '2,9s/^# \{0,1\}//p' "$0"; exit 1; }

htpasswd() {
  if type -P htpasswd >/dev/null; then command htpasswd "$@"
  else nix shell nixpkgs#apacheHttpd -c htpasswd "$@"; fi
}

current() { sops decrypt --extract "$key" "$f" 2>/dev/null || true; }

store() {
  local inhalt=$1
  sops set "$f" "$key" "$(printf '%s' "$inhalt" | jq -Rs .)"
  grep -q 'intern_htpasswd: ENC\[' "$f" || die "FEHLER: $f enthält intern_htpasswd nicht verschlüsselt!"
}

check_name() {
  [[ $1 =~ ^[a-z][a-z0-9._-]{1,31}$ ]] || die "Name: Kleinbuchstaben, Ziffern, . _ - (2–32 Zeichen, Buchstabe vorn)."
}

# Ohne verwechselbare Zeichen (0/O, 1/l/I), gut auf dem Handy abzutippen.
gen_password() {
  local alphabet='abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
  local pw=''
  while ((${#pw} < 14)); do
    pw+=$(LC_ALL=C tr -dc "$alphabet" </dev/urandom | head -c $((14 - ${#pw})))
  done
  printf '%s' "$pw"
}

cmd=${1:-}; shift || true
case $cmd in
  list)
    current | cut -d: -f1 | sed '/^$/d'
    ;;
  add)
    eigen=0
    [[ ${1:-} == -p ]] && { eigen=1; shift; }
    name=${1:-}; [[ -n $name ]] || usage
    check_name "$name"
    if ((eigen)); then
      read -rsp "Passwort für $name: " pw; echo
      read -rsp "Noch einmal: " pw2; echo
      [[ $pw == "$pw2" ]] || die "Passwörter verschieden – nichts geändert."
      ((${#pw} >= 12)) || die "Mindestens 12 Zeichen – nichts geändert."
      unset pw2
    else
      pw=$(gen_password)
    fi
    zeile=$(printf '%s\n' "$pw" | htpasswd -niBC 10 "$name")
    [[ $zeile == "$name:\$2y\$"* ]] || die "htpasswd lieferte nichts Brauchbares – nichts geändert."
    neu=$(current | grep -v "^$name:" || true)
    store "$(printf '%s\n%s\n' "$neu" "$zeile" | sed '/^$/d')"
    if ((eigen)); then
      echo "OK: $name gespeichert."
    else
      echo "OK: $name gespeichert. Passwort (wird nicht wieder angezeigt):"
      echo
      echo "    $pw"
      echo
    fi
    unset pw
    echo "Wirksam nach dem Deploy von mkuu2; committen mit git add -f $f"
    ;;
  del)
    name=${1:-}; [[ -n $name ]] || usage
    alt=$(current)
    grep -q "^$name:" <<<"$alt" || die "$name gibt es nicht."
    store "$(grep -v "^$name:" <<<"$alt" || true)"
    echo "OK: $name gelöscht. Wirksam nach dem Deploy von mkuu2."
    ;;
  *) usage ;;
esac
