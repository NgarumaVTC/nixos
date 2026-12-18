# hapax3.rsc – Schulrouter Ngaruma VTC (MikroTik hAP ax3, RouterOS 7, wifi-qcom)
#
# Soll-Konfiguration nach KaziLab/network.org und KaziLab/implementation.org,
# Phase 1 (1.1–1.6). Adressen wie in common/network.nix (SPoT).
#
# Ports wie am Gerät beschriftet (Trunk, Trunk, mgmt, student90, uplink):
#   ether1        Trunk: VLAN1 untagged, 89 + 90 tagged, PoE aus
#   ether2        Trunk: wie ether1 (zweiter Switch / Gebäude)
#   ether3        mgmt: Admin 172.20.0.0/24 untagged = Notzugang
#   ether4        student90: Access VLAN90 (Thin Client direkt am Router)
#   ether5        uplink: WAN, DHCP-Client am Airtel-LTE-Modem (CGNAT), Masquerade
#   wifi1 (5G)    NgarumaAdmin    -> Admin 172.20.0.0/24
#   wifi-teachers NgarumaTeachers -> VLAN89 172.20.89.0/24 (virtuell auf wifi1)
#   wifi2 (2,4G)  NgarumaStudents -> 172.20.91.0/24, NICHT in der Bridge,
#                 Client-Isolation, 20 MHz
#   VLAN90        Schüler kabelgebunden 172.20.90.0/24 (Thin Clients, PXE)
#   wg-lango      172.20.200.2/24, Peer lango1 (Hub), Keepalive gegen CGNAT
#
# Dieses Repo ist ÖFFENTLICH: keine Passphrasen, keine Private Keys hier.
# Sie liegen als Dateien auf dem Gerät und werden beim Einspielen gelesen:
#   wifi-admin.txt, wifi-teachers.txt, wifi-students.txt   (je eine Zeile)
#   wg-lango.key   (Private Key; fehlt er, erzeugt RouterOS einen neuen,
#                   dann den Public Key in common/network.nix nachtragen)
# Fehlt eine Passphrase-Datei, bleibt das betreffende WLAN abgeschaltet.
#
# Einspielen:
#   1. Vorher Ist-Stand sichern: /export file=hapax3-alt  +  /system backup save
#   2. User ramge mit SSH-Key muss existieren (keep-users behält ihn).
#   3. Geheimnis-Dateien hochladen, dann:
#        /import file-name=hapax3.rsc dry-run verbose=yes
#        /system reset-configuration no-defaults=yes keep-users=yes \
#            run-after-reset=hapax3.rsc
#   4. Danach Zugang über ether3 (172.20.0.1, DHCP) oder über WireGuard.
#
# Stellen mit PRÜFEN sind auf echter Hardware noch nicht verifiziert.
# Verifiziert 2026-12-18: wifi1 = 5 GHz, wifi2 = 2,4 GHz (defconf-Ausgabe).

:delay 5s

/system identity set name=hapax3
/user set [ find name=admin ] disabled=yes
:if ([:len [/user ssh-keys find user=ramge]] = 0) do={
    /user ssh-keys add user=ramge key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7hZEwE6fYUWZpqz7a/NYEnC/72e2/4VAvoPA3FxaWo ramge"
}
/system clock set time-zone-autodetect=no time-zone-name=Africa/Dar_es_Salaam
/system ntp client set enabled=yes servers=pool.ntp.org
/system ntp server set enabled=yes
/system package update set channel=long-term

# IPv6 aus: ohne no-defaults-Firewall für IPv6 wäre das WAN offen.
/ipv6 settings set disable-ipv6=yes

# Liest eine Geheimnis-Datei und schneidet das Zeilenende ab ("" wenn fehlt).
:global hapax3Secret do={
    :local f [/file find name=$1]
    :if ([:len $f] = 0) do={ :return "" }
    :local c [/file get $f contents]
    :while ([:len $c] > 0 && ([:pick $c ([:len $c] - 1)] = "\n" || [:pick $c ([:len $c] - 1)] = "\r")) do={
        :set c [:pick $c 0 ([:len $c] - 1)]
    }
    :return $c
}

/interface ethernet
set [ find default-name=ether1 ] poe-out=off

# --- WLAN --------------------------------------------------------------------
# country=Tanzania und :rndstr auf dem Gerät geprüft (2026-12-18).
{
    :global hapax3Secret
    :local pAdmin    [$hapax3Secret "wifi-admin.txt"]
    :local pTeachers [$hapax3Secret "wifi-teachers.txt"]
    :local pStudents [$hapax3Secret "wifi-students.txt"]
    :local offAdmin    ([:len $pAdmin] < 8)
    :local offTeachers ([:len $pTeachers] < 8)
    :local offStudents ([:len $pStudents] < 8)
    :if ($offAdmin)    do={ :set pAdmin    [:rndstr length=32] }
    :if ($offTeachers) do={ :set pTeachers [:rndstr length=32] }
    :if ($offStudents) do={ :set pStudents [:rndstr length=32] }

    /interface wifi channel
    add name=ch-5g band=5ghz-ax width=20/40/80mhz
    add name=ch-2g band=2ghz-ax width=20mhz comment="20 MHz: Reichweite durch Lehmwände"

    /interface wifi datapath
    add name=dp-isolated client-isolation=yes comment="Schüler-WLAN: Clients sehen sich nicht"

    /interface wifi security
    add name=sec-admin    authentication-types=wpa2-psk,wpa3-psk passphrase=$pAdmin
    add name=sec-teachers authentication-types=wpa2-psk,wpa3-psk passphrase=$pTeachers
    add name=sec-students authentication-types=wpa2-psk passphrase=$pStudents

    /interface wifi configuration
    add name=cfg-admin    mode=ap ssid=NgarumaAdmin    country=Tanzania channel=ch-5g security=sec-admin
    add name=cfg-teachers mode=ap ssid=NgarumaTeachers country=Tanzania channel=ch-5g security=sec-teachers
    add name=cfg-students mode=ap ssid=NgarumaStudents country=Tanzania channel=ch-2g security=sec-students \
        datapath=dp-isolated

    /interface wifi
    set [ find default-name=wifi1 ] configuration=cfg-admin disabled=$offAdmin
    add name=wifi-teachers master-interface=wifi1 configuration=cfg-teachers disabled=$offTeachers
    set [ find default-name=wifi2 ] configuration=cfg-students disabled=$offStudents
}

# --- Bridge und VLANs --------------------------------------------------------
/interface bridge
add name=bridge pvid=1 vlan-filtering=yes comment="Schule: VLAN1 untagged = Admin"

/interface bridge port
add bridge=bridge interface=ether1 pvid=1 comment="Trunk (1 untagged, 89/90 tagged)"
add bridge=bridge interface=ether2 pvid=1 comment="Trunk (1 untagged, 89/90 tagged)"
add bridge=bridge interface=ether3 pvid=1 frame-types=admit-only-untagged-and-priority-tagged comment="mgmt / Notzugang"
add bridge=bridge interface=ether4 pvid=90 frame-types=admit-only-untagged-and-priority-tagged comment=student90
add bridge=bridge interface=wifi1 pvid=1 comment=NgarumaAdmin
add bridge=bridge interface=wifi-teachers pvid=89 comment=NgarumaTeachers

/interface bridge vlan
add bridge=bridge vlan-ids=89 tagged=bridge,ether1,ether2 untagged=wifi-teachers comment=Teachers
add bridge=bridge vlan-ids=90 tagged=bridge,ether1,ether2 untagged=ether4 comment="Students wired"

/interface vlan
add interface=bridge name=vlan89-teachers vlan-id=89
add interface=bridge name=vlan90-students vlan-id=90

# --- WireGuard zu lango1 -----------------------------------------------------
{
    :global hapax3Secret
    :local k [$hapax3Secret "wg-lango.key"]
    /interface wireguard add name=wg-lango listen-port=51820 mtu=1420 comment="Hub lango1 (Hetzner)"
    :if ([:len $k] = 44) do={ /interface wireguard set [find name=wg-lango] private-key=$k }
}
# Peer erst, wenn lango1 steht (PLAN-lango1-cloud-router.md, Phase 2) und sein
# Public Key in common/network.nix eingetragen ist:
# /interface wireguard peers add interface=wg-lango name=lango1 \
#     endpoint-address=lango1.ngarumavtc.org endpoint-port=51820 \
#     allowed-address=172.20.200.0/24 persistent-keepalive=25s public-key="<lango1>"

# --- Interface-Listen --------------------------------------------------------
# ADMIN:  darf den Router verwalten und in alle Schulnetze
# INTERN: alle Schulnetze (DNS/DHCP/NTP am Router, Internet)
/interface list
add name=WAN
add name=ADMIN
add name=INTERN

/interface list member
add interface=ether5 list=WAN
add interface=bridge list=ADMIN
add interface=wg-lango list=ADMIN
add interface=bridge list=INTERN
add interface=vlan89-teachers list=INTERN
add interface=vlan90-students list=INTERN
add interface=wifi2 list=INTERN

/ip neighbor discovery-settings set discover-interface-list=ADMIN

# --- Adressen, DHCP ----------------------------------------------------------
/ip address
add address=172.20.0.1/24   interface=bridge          comment="Admin & Mgmt"
add address=172.20.89.1/24  interface=vlan89-teachers comment=Teachers
add address=172.20.90.1/24  interface=vlan90-students comment="Students wired"
add address=172.20.91.1/24  interface=wifi2           comment="Students Wi-Fi"
add address=172.20.200.2/24 interface=wg-lango        comment="WG zu lango1"

/ip dhcp-client
add interface=ether5 use-peer-dns=no use-peer-ntp=no comment="WAN: Airtel-LTE-Modem"

/ip pool
add name=pool-admin    ranges=172.20.0.100-172.20.0.199
add name=pool-teachers ranges=172.20.89.100-172.20.89.199
add name=pool-students ranges=172.20.90.200-172.20.90.249
add name=pool-wifi     ranges=172.20.91.100-172.20.91.250

/ip dhcp-server
add name=dhcp-admin    interface=bridge          address-pool=pool-admin    lease-time=8h
add name=dhcp-teachers interface=vlan89-teachers address-pool=pool-teachers lease-time=8h
add name=dhcp-students interface=vlan90-students address-pool=pool-students lease-time=8h
add name=dhcp-wifi     interface=wifi2           address-pool=pool-wifi     lease-time=1h

# PXE: web01 (172.20.0.21) liefert per TFTP undionly.kpxe bzw. ipxe.efi, die
# eingebettete iPXE-Kette holt dann boot.ipxe per HTTP. BIOS ist Vorgabe,
# UEFI-Clients bekommen per Lease das Option-Set "uefi" (todo.org: besser
# Option 93 statt per MAC). PRÜFEN: Vorrang Option 67 vor boot-file-name.
/ip dhcp-server option
add name=boot-efi code=67 value="'ipxe.efi'"
/ip dhcp-server option sets
add name=uefi options=boot-efi

/ip dhcp-server network
add address=172.20.0.0/24  gateway=172.20.0.1  dns-server=172.20.0.1  ntp-server=172.20.0.1  domain=ngarumavtc.ac.tz
add address=172.20.89.0/24 gateway=172.20.89.1 dns-server=172.20.89.1 ntp-server=172.20.89.1 domain=ngarumavtc.ac.tz
add address=172.20.90.0/24 gateway=172.20.90.1 dns-server=172.20.90.1 ntp-server=172.20.90.1 domain=ngarumavtc.ac.tz \
    next-server=172.20.0.21 boot-file-name=undionly.kpxe
add address=172.20.91.0/24 gateway=172.20.91.1 dns-server=172.20.91.1 domain=ngarumavtc.ac.tz

/ip dhcp-server lease
add server=dhcp-students address=172.20.90.151 mac-address=30:9C:23:DB:3F:41 dhcp-option-set=uefi comment="tc90151 (Futro S740, UEFI)"
# tc01 (172.20.90.100): MAC nachtragen, sobald bekannt (common/network.nix)

# --- DNS ---------------------------------------------------------------------
# Cloudflare Family: Malware- und Erwachsenenfilter.
/ip dns set allow-remote-requests=yes servers=1.1.1.3,1.0.0.3
/ip dns static
add address=172.20.0.1  name=hapax3.ngarumavtc.ac.tz type=A
add address=172.20.0.21 name=web01.ngarumavtc.ac.tz  type=A

# --- Firewall ----------------------------------------------------------------
/ip firewall filter
add chain=input action=accept connection-state=established,related,untracked comment="accept established,related,untracked"
add chain=input action=drop connection-state=invalid comment="drop invalid"
add chain=input action=accept protocol=icmp comment="accept ICMP"
add chain=input action=accept dst-address=127.0.0.1 in-interface=lo comment="accept loopback"
add chain=input action=accept in-interface-list=ADMIN comment="Verwaltung nur aus ADMIN"
add chain=input action=accept in-interface-list=INTERN protocol=udp dst-port=53,67,123 comment="DNS, DHCP, NTP"
add chain=input action=accept in-interface-list=INTERN protocol=tcp dst-port=53 comment="DNS (TCP)"
add chain=input action=drop comment="drop all else"

add chain=forward action=fasttrack-connection connection-state=established,related comment=fasttrack
add chain=forward action=accept connection-state=established,related,untracked comment="accept established,related,untracked"
add chain=forward action=drop connection-state=invalid comment="drop invalid"
add chain=forward action=accept in-interface-list=ADMIN comment="ADMIN darf überall hin"
add chain=forward action=accept src-address=172.20.90.0/24 dst-address=172.20.0.21 protocol=udp dst-port=69 comment="Netboot: TFTP zu web01"
add chain=forward action=accept src-address=172.20.90.0/24 dst-address=172.20.0.21 protocol=tcp dst-port=80 comment="Netboot: HTTP zu web01"
add chain=forward action=accept in-interface-list=INTERN out-interface=wg-lango dst-address=172.20.200.3 comment="Schule -> mkuu2 (Web, Mail, ntfy)"
add chain=forward action=accept in-interface-list=INTERN out-interface-list=WAN comment="Internet"
add chain=forward action=drop comment="drop all else (Schüler/Lehrer -> Admin, Schüler -> Lehrer)"

/ip firewall mangle
add chain=forward action=change-mss new-mss=1360 out-interface=wg-lango protocol=tcp tcp-flags=syn comment="MSS-Clamping WireGuard"

/ip firewall nat
add chain=srcnat action=masquerade out-interface=ether5 comment="Masquerade nur ins LTE"

# --- Dienste -----------------------------------------------------------------
/ip service
set telnet disabled=yes
set ftp disabled=yes
set www disabled=yes
set www-ssl disabled=yes
set api disabled=yes
set api-ssl disabled=yes
set reverse-proxy disabled=yes
set ssh address=172.20.0.0/24,172.20.200.0/24
set winbox address=172.20.0.0/24,172.20.200.0/24

/ip ssh set strong-crypto=yes host-key-type=ed25519
/tool mac-server set allowed-interface-list=ADMIN
/tool mac-server mac-winbox set allowed-interface-list=ADMIN
/tool bandwidth-server set enabled=no

# QoS (implementation.org 1.7) folgt separat.

/system script environment remove [ find name=hapax3Secret ]
:log info "hapax3.rsc: fertig eingespielt"
