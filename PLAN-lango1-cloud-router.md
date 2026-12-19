# Plan: lango1 (Cloud-Router) + mkuu2 (Arbeitspferd im Homelab)

*lango = Tor, Pforte (Swahili)*

## Kontext

Die Schule hängt hinter Airtel-LTE mit CGNAT und hat keine öffentliche
IP. NgarumaVTC braucht einen eigenen festen Punkt im Internet. Vorbild ist
`pub` (homelab: FreeBSD, pf, WG-Hub, `rdr` an kurt ohne Source-NAT).

Aufteilung (Entscheidung 2026-12-15, nachdem die CX23 ausverkauft war):

- **lango1**: Hetzner CPX02, reiner Router. WG-Hub, Firewall,
  Portweiterleitung. Er hält praktisch keine Daten und lässt sich jederzeit
  aus dem Flake neu aufsetzen.
- **mkuu2**: Arbeitspferd im Homelab. Läuft Webserver, Mail und ntfy.
  Das Homelab ist zuverlässig, Platz und Rechenleistung sind dort billig.
  Hardware: der bisherige **schoenfinkel** (Fujitsu Futro S740, Celeron
  J4105, 16 GiB RAM, 1× Transcend MTS430S 512 GB SATA-M.2, ~6–10 W). Er wird aus dem
  homelab-Flake gelöst, in mkuu2 umbenannt und komplett aus diesem Flake
  neu installiert.
- **mkuu1** (Schule): sobald live, übernimmt er die schulinternen Dienste.
  Was dann auf mkuu2 bleibt, wird später entschieden.

Bisher war geplant, ngarumavtc.org vorerst per Reverse Proxy über `pub`
laufen zu lassen (homelab/todo.org, Abschnitt „Kontext“). Dieser Plan
ersetzt das.

## Entscheidungen

| Thema           | Entscheidung                                                       |
|-----------------|--------------------------------------------------------------------|
| Flake           | `NgarumaVTC/nixos`, Hosts `hosts/lango1/` und `hosts/mkuu2/`       |
| lango1          | Hetzner CPX02 (1 vCPU AMD, 1 GB RAM, 20 GB), x86_64, 4,99 €/Mon    |
| Dateisystem     | mkuu2 ZFS per disko; lango1 ext4 + zram (kein ZFS, s. unten)       |
| mkuu2           | schoenfinkel (Futro S740), physisch, eigener Host                  |
| VPN-Topologie   | lango1 ist eigener Hub, keine Kopplung an pub                      |
| Homelab-Anbindung | mkuu2 wählt sich *selbst* bei lango1 ein; Admin-Zugang aus dem Homelab über rb5009 (Site-Peer .4, nur VLAN10) |
| mkuu2-Netz      | eigene DMZ VLAN96 auf rb5009: Homelab → mkuu2 ja, mkuu2 → Homelab nur Antworten (Entscheidung 2026-12-19) |
| DNS             | Hetzner DNS (Zone existiert, NS = hydrogen/oxygen/helium)          |
| TLS             | Wildcard `*.ngarumavtc.org` per ACME DNS-01 auf mkuu2              |
| Mail            | simple-nixos-mailserver auf mkuu2, Ein- und Ausgang über lango1    |
| SSH lango1      | Erst öffentlich (Key), nach WG-Verifikation nur auf WG-IP          |
| Notzugang       | Hetzner-Konsole mit root-Passwort (Hash aus sops)                  |

**Warum mkuu2 direkt WG spricht statt über wapac:** Bei DNAT ohne
Source-NAT muss die Antwort denselben Weg zurücknehmen. Das gilt auch für
ausgehende Mail, die von der lango1-IP kommen muss (PTR, SPF). Mit einer
eigenen WG-Default-Route auf mkuu2 ist das symmetrisch. Es braucht kein
Policy-Routing auf RouterOS und keine Änderung am Homelab-Router. Das
direkt angeschlossene LAN (172.19.10.0/24) bleibt trotzdem erreichbar.

## Adressplan (Ergänzung in `common/network.nix`)

WG-Netz innerhalb von 172.20.0.0/16. Es überschneidet sich nicht mit dem
Homelab (172.19.0.0/16, 10.200.200.0/24).

| Knoten          | WG-IP           | AllowedIPs auf lango1                           |
|-----------------|-----------------|-------------------------------------------------|
| lango1 (Hub)    | 172.20.200.1    | –                                               |
| hapax3 (Schule) | 172.20.200.2    | 172.20.200.2, 172.20.0.0/24, .89.0/24, .90.0/24 |
| mkuu2 (Homelab) | 172.20.200.3    | 172.20.200.3/32                                 |
| rb5009 (Site)   | 172.20.200.4    | 172.20.200.4/32 (Homelab maskiert dahinter)     |
| Admin-Laptop    | 172.20.200.100+ | eigene /32                                      |
| Admin-Handy     | 172.20.200.110+ | eigene /32                                      |

Auf mkuu2: Peer lango1 mit `AllowedIPs = 0.0.0.0/0` (wg-quick, Table auto).

Die Public Keys stehen im Klartext in `network.nix`, die Private Keys in
sops.

## lango1: Routerfunktion

**DNAT ohne SNAT** (nftables), wie pub → kurt:

| Port(s)                 | Ziel                 |
|-------------------------|----------------------|
| 80, 443                 | mkuu2 172.20.200.3   |
| 25, 465, 587, 993       | mkuu2 172.20.200.3   |
| 51820/udp               | lango1 selbst (WG)   |
| 22                      | lango1, nur Phase 1  |

mkuu2 sieht die echten Client-IPs. Damit greifen die nginx-Allowlist und
rspamd/postscreen.

**Forwarding-Policy** (default drop):
- Internet → mkuu2 nur für die DNAT-Ports
- Admin-Peers → alles (Schul-LANs, mkuu2, Internet per Masquerade für
  Full-Tunnel)
- mkuu2 → Internet (Masquerade auf die lango1-IP, für ausgehende Mail und
  Updates), → Schul-LANs nur gezielt (z. B. Backup-Pull von mkuu1, später)
- hapax3/Schul-LANs → mkuu2 (Web, Mail, ntfy), sonst nichts
- `scrub`/MSS-Clamping auf wg0 (Lehre von pub: max-mss 1360)

**Heartbeat** (systemd-Timer auf lango1): Ist der letzte WG-Handshake von
hapax3 bzw. mkuu2 älter als 15 min, geht eine Meldung an ntfy. Fällt
mkuu2 selbst aus, kann ntfy nichts zustellen. Dafür gibt es die
Außenüberwachung durch kurt (siehe unten).

**Ressourcen**: kein ZFS, zram-Swap,
`nix.gc` aggressiv (20 GB Platte). Gebaut wird nur lokal und dann gepusht
(`--target-host`), auf lango1 wird nie gebaut.

## mkuu2: Dienste

### Web
nginx mit dem Lockdown-Muster von kurt
(`homelab/nixos/hosts/kurt/nginx-lockdown.nix`): Catch-all
`default_server`, Listen `publicVhosts` / `internalVhosts`, Assertion.

| vhost                         | Liste    | Inhalt                                    |
|-------------------------------|----------|-------------------------------------------|
| `ngarumavtc.org`              | public   | Redirect auf www                          |
| `www.ngarumavtc.org`          | public   | Statische Schulwebseite                   |
| `intern.ngarumavtc.org`       | internal | Intranet/Doku, Allowlist 172.20.0.0/16    |
| `mail.ngarumavtc.org`         | public   | ACME/Autoconfig, keine Webmail            |
| `ntfy.ngarumavtc.org`         | public   | ntfy (deny-all default, Tokens)           |

Öffentliche Namen zeigen per A/AAAA auf lango1. `intern` zeigt per A auf
**172.20.200.3**. Wer im VPN ist, erreicht ihn, alle anderen gar nicht.
Die Startseite liegt deklarativ in `hosts/mkuu2/www/`, größere Inhalte
kommen per rsync (Muster `www-publish`).

**IPv6**: lango1 hat ein öffentliches /64. Da das WG-Netz IPv4-only ist
(KaziLab-KISS), bekommt nur lango1 selbst ein AAAA, und auch nur für den
Namen `lango1`. Die Dienstnamen bleiben vorerst IPv4-only. Später ist
eventuell ein IPv6-DNAT möglich.

### Mail
simple-nixos-mailserver (Postfix, Dovecot, rspamd), passend zum
nixpkgs-Zweig.

- Konten deklarativ, Passwort-Hashes aus sops; später LDAP gegen lldap
- MX `mail.ngarumavtc.org` → lango1; SPF `ip4:<lango1-IP>`; DKIM;
  DMARC `p=quarantine`; später MTA-STS
- PTR für die lango1-IPv4 → `mail.ngarumavtc.org` (Hetzner-Konsole)
- Postfix-`myhostname` = `mail.ngarumavtc.org`, HELO passt zum PTR
- **Hetzner-Sperre**: ausgehend 25/465 ist bei neuen Cloud-Servern
  gesperrt. Weil die Mail über lango1 rausgeht, trifft die Sperre auch
  mkuu2. Freischaltung per Support-Antrag nach der ersten bezahlten
  Rechnung. Bis dahin funktioniert nur der Empfang.

### ntfy
Tokens für Publisher (lango1, mkuu1, hapax3-Skript) und den Subscriber
(Axel) in sops.

## Backup

- **lango1**: hält keine Daten. Rollback über NixOS-Generationen.
  Wiederherstellung = neu installieren aus dem Flake + sops.
- **mkuu2**: Single-Disk, also ist das Backup Pflicht und nicht nur
  Kür. sanoid lokal, Pull per zrepl auf kaprekar (wie bei kurt). Wichtig
  sind Mail (`/var/vmail`, DKIM-Keys), ntfy-DB, ACME-Account und
  Web-Inhalte. Datasets entsprechend schneiden (`zroot/vmail`,
  `zroot/srv`, `zroot/var`).

## Außenüberwachung

kurt prüft per Timer `https://www.ngarumavtc.org` (über das Internet, also
über lango1) und den Mailport 25. Alarm geht über die homelab-Mail, nicht
über ntfy, weil ntfy selbst ausfallen kann.

## Disk-Layout und Installation lango1 (Stand 2026-12-19)

**Kein ZFS auf lango1** (Entscheidung 2026-12-19). nixos-anywhere geht auf
1 GB RAM nicht: Die kexec-Initrd (~450 MB) passt weder aus dem Rescue noch
aus Debian heraus. Das NixOS-ISO scheiterte an der Tastatur der
Hetzner-Web-Konsole. lango1 hält keine Daten, ZFS brachte dort nur RAM-Last.

Layout = Hetzners Debian-13-Image: sda1 ext4 `/`, sda14 BIOS-Boot,
sda15 ESP (`/boot/efi`). Hetzner bootet per UEFI über `EFI/BOOT`;
GRUB ist für beide Wege installiert. Rollback über NixOS-Generationen.

Installation/Notfall: `hosts/lango1/install-from-debian.sh`
1. Hetzner „Rebuild“ mit Debian 13. Der Rebuild nimmt die SSH-Keys vom
   Anlegen des Servers, nicht die aktuellen → Rescue aktivieren (mit Key),
   `install-from-debian.sh addkey`
2. `install-from-debian.sh prepare` (nix-bin per apt, System kopieren, GRUB)
3. Rescue aktivieren & Reset, `install-from-debian.sh finish`
   (Debian-Root nach /old-root, Host-Key zurück, Reboot)

Host-Key: `secrets/hostkeys/lango1.yaml` (nur Ngaruma-Admin-Key).

## Phasen

### Phase 0: Vorbereitung (ohne Server)
- [x] Hetzner: Projekt „NgarumaVTC“ (2026-12-19; lango1 samt Primary IPs und
      Zone ngarumavtc.org aus „Default“ transferiert, pub bleibt dort)
- [x] Hetzner DNS: Zone ngarumavtc.org in eigenem Projekt „NgarumaVTC-DNS“
      (Cloud-Tokens gelten pro Projekt; so kann der ACME-Token auf mkuu2
      lango1 nicht anfassen). Token „mkuu2-acme“ (R/W) in secrets/mkuu2.yaml
- [x] `flake.nix`: Input `disko`, `nixosConfigurations.lango1` (+ `mkuu2`)
- [x] `common/network.nix`: lango1, mkuu2, `wg`-Block (Public Keys folgen in Phase 2)
- [x] (lango1, 2026-12-19) Host-SSH-Keys für lango1 und mkuu2 lokal erzeugen → `ssh-to-age` →
      `.sops.yaml` (eigene Rules: `secrets/lango1.yaml`,
      `secrets/mkuu2.yaml`, jeweils ramge + Host)
- [x] `hosts/lango1/`: `configuration.nix`, qemu-guest-Profil (disko.nix wieder entfernt)
- [x] lango1 baut lokal (Closure 1,4 GiB)
- [x] root-Passwort-Hash in `secrets/lango1.yaml` (Passwort in Vaultwarden)
- [x] sops-Admin-Key: Vaultwarden „ngaruma-sops-age-key“ (alter ramge-Key war verschollen)

### Phase 1: lango1 anlegen und installieren
- [x] CPX02 läuft: Helsinki, 20 TB Traffic, 5.222.62.146 / 2a01:4f9:c014:d111::/64
- [x] ~~nixos-anywhere~~ und ~~NixOS-ISO~~ gescheitert (s. Disk-Layout)
- [x] Installiert per `install-from-debian.sh` (NixOS 26.11, 2026-12-19)
- [ ] Hetzner-Konsole testen: Login als root mit Passwort
- [x] `rebuild-lango1.sh` (über wg0, Host-Key aus network.nix)
- [x] DNS: `lango1.ngarumavtc.org` A (kein AAAA, s. IPv6-Entscheidung)

### Phase 2: WireGuard-Hub
- [x] wg0 auf lango1, Peers aus `network.nix` (Peer ohne publicKey wird übersprungen)
- [x] Admin-Laptop mbp2 (.100, homelab `hosts/mbp2/ngaruma-wg.nix`,
      Split-Tunnel 172.20.0.0/16, Key nur auf dem Gerät)
- [x] Site-Peer rb5009 (.4, `wg-ngaruma`, Key nur auf dem Gerät): nur
      homelab-VLAN10 darf hin, maskiert hinter .4, von dort nur Antworten.
      Solange das Labor steht, nur 172.20.200.0/24 durch den Tunnel.
- [x] SSH auf lango1 nur über wg0 (Firewall, sshd hört weiter auf allen
      Adressen). Notweg: Hetzner-Rescue mit SSH-Key; Konsole ungetestet.
- [x] Hetzner Cloud Firewall „lango1“ als zweite Schicht: vorerst nur
      51820/udp + ICMP. 80/443 mit Phase 3, 25/465/587/993 mit Phase 5 dazu.
- [ ] hapax3-Peer vorbereiten (KaziLab/implementation.org §1.6), aktiv
      erst mit dem Router in der Schule

### Phase 3: mkuu2 (ex schoenfinkel) aufsetzen
- [x] RAM geprüft (2026-12-15): 16 GiB (1× DDR4-2133 in A1_DIMM0), 4 Kerne,
      sda = TS512GMTS430S 476,9 GiB
- [x] Reboot-Test (2026-12-19: Warmstart ok, nach ~55 s zurück, Tunnel steht)
- [ ] BIOS: nach Stromausfall automatisch einschalten (AC Power Recovery) —
      bootet bisher NICHT von selbst; hängt am Shelly homelab (mit kurt +
      rb5009), also nie über den Shelly testen (homelab/todo.org)
- [x] (2026-12-19) homelab-Flake: `hosts/schoenfinkel` entfernen, Secrets
      `secrets/schoenfinkel.yaml` und den sops-Key austragen; den
      keyfreq-Shipper prüfen; `ansible/inventory.yml` und bestand.org
      anpassen
- [x] Netz (2026-12-19): DMZ VLAN96 auf rb5009, mkuu2 an rb5009 ether6 im RZ
      (Access VLAN96), fest 172.19.96.21/24, GW .1. Firewall: VLAN10 → mkuu2
      ja, mkuu2 → Internet ja, mkuu2 → Homelab nur Antworten (geprüft).
      DNS-Name `mkuu2` auf rb5009; sf/schoenfinkel und alte Lease entfernt.
- [x] NixOS + ZFS per disko (2026-12-18, nixos-anywhere), 26.11 seit 2026-12-19
- [x] WG-Client (wg-quick, Key nur auf mkuu2) mit Default-Route über lango1;
      172.19.0.0/16 bleibt direkt über die DMZ
- [x] Prüfen: `curl ifconfig.me` auf mkuu2 zeigt 5.222.62.146, SSH aus
      dem Homelab-LAN geht weiter
- [x] DNAT 80/443 auf lango1 aktiv, 80/443 in der Hetzner-Firewall offen (2026-12-19)

### Phase 4: Web + TLS auf mkuu2
- [x] ACME DNS-01 Wildcard `*.ngarumavtc.org` + Apex (lego `hetzner`
      spricht die Cloud-API; LE YE2, erste Ausstellung 2026-12-19)
- [x] nginx mit Lockdown (`hosts/mkuu2/web.nix`): Catch-all, public/internal-
      Listen mit Assertion; www = Platzhalter, Apex → 301 www; A-Records @/www
- [x] Test über die öffentliche IP (homelab → Internet → lango1): 200/301,
      mkuu2 sieht die echte Client-IP
- [x] Außentest über das Mobilnetz (2026-12-19, Handy: lädt)
- [x] Inhalt für www (2026-12-19): Start (englisch, „nicht offiziell“),
      Impressum/Datenschutz (deutsch), /math/ (ngaruma-math-sync baut alle 15 min
      aus NgarumaVTC/math; math.ngarumavtc.org → 301, GitHub Pages gelöscht),
      /intern/ (Basic-Auth, Konten per `scripts/intern-user.sh`, Dateien per
      `rsync -rt --chmod=D2750,F640 <quelle>/ ramge@172.19.96.21:/var/lib/ngaruma-intern/`)
- Hinweis: networking.nat legt für WG-Peers → 172.20.200.3:80/443 ein
  Hairpin-SNAT an (Quelle wird 172.20.200.1); intern bleibt es 172.20/16.

### Phase 5: Mail auf mkuu2
- [x] Antrag auf Freischaltung von Port 25/465 gestellt (2026-12-19, Limits →
      individuelle Anfrage; „in Überprüfung“, Antwort per Mail). Gilt pro
      Account, also auch für pub. Port 587 ist ohnehin offen.
- [ ] Freischaltung bestätigt
- [ ] PTR lango1-IPv4 → `mail.ngarumavtc.org`
- [ ] DNAT 25/465/587/993 aktivieren, Ports in der Hetzner-Firewall öffnen
- [ ] simple-nixos-mailserver, erste Konten, Postmaster-/Abuse-Aliase
- [ ] MX/SPF/DKIM/DMARC; Test mit mail-tester.com und an Gmail/Outlook

### Phase 6: Monitoring und Backup
- [ ] ntfy auf mkuu2, Tokens in sops
- [ ] Heartbeat-Timer auf lango1 (hapax3, mkuu2) → ntfy
- [ ] Außenüberwachung durch kurt
- [ ] sanoid/syncoid mkuu2 → kaprekar

### Phase 7: Dokumentation
- [ ] KaziLab/architecture.org + README-Diagramm: lango1/mkuu2 statt
      „VPS/home server in Germany“
- [ ] KaziLab/network.org: WG-Netz 172.20.200.0/24
- [ ] homelab/todo.org: „ngarumavtc.org via pub“ ersetzen,
      „schoenfinkel → Terminal“ streichen
- [ ] Zugangsdaten ins Handover-Inventar (KaziLab/todo.org → handover.org)

## Offene Punkte

- **Bonus: Standby für mkuu1.** mkuu2 ist dieselbe Geräteklasse wie die
  Thin Clients und komplett im NgarumaVTC-Flake. Er könnte später nach
  Tansania reisen und dort als billiger Standby dienen
  (nixos/todo.org, „Single Point of Failure“). Dann muss vorher etwas
  anderes seine Dienste übernehmen.
- **nixpkgs-Zweig**: Das Flake läuft auf `nixos-unstable`. Für einen
  öffentlich erreichbaren Mailserver wäre `nixos-26.05` (+ SNM-Branch)
  ruhiger.
- **Übergabe**: mkuu2 steht in deinem Homelab. Bei einer Übergabe zieht
  die Kiste einfach mit um: Sie wählt sich überall per WG bei lango1 ein,
  ein Standortwechsel ändert nichts an der Konfiguration.
- **Webmail** (Roundcube) für Lehrkräfte: auf mkuu2 jetzt problemlos
  möglich, falls gewünscht.
