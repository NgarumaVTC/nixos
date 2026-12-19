# mkuu2 – Arbeitspferd im Homelab (ex schoenfinkel, Fujitsu Futro S740)
#
# Phase 3 aus PLAN-lango1-cloud-router.md: zunächst nur das Grundsystem.
# Web, Mail und ntfy folgen in Phase 4/6. WireGuard zu lango1 mit
# Default-Route seit 2026-12-19.
#
# Hardware: Celeron J4105, 16 GiB RAM, 1x Transcend MTS430S 512 GB SATA-M.2.
# disko.nix und hardware-configuration.nix stammen unverändert vom
# schoenfinkel des homelab-Flakes (gleiche Kiste).
#
# Installation (plättet die Platte!):
#   nix run github:nix-community/nixos-anywhere -- --flake .#mkuu2 \
#       --target-host root@<aktuelle IP>
{ config, lib, pkgs, ... }:

let
  net = import ../../common/network.nix;
in
{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../../common/default.nix
    ./web.nix
  ];

  sops = {
    defaultSopsFile = ../../secrets/mkuu2.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  };

  system.stateVersion = "26.05";

  networking.hostName = "mkuu2";
  networking.hostId = "d3ec8dcd";  # sha256("mkuu2")[:8]

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
    supportedFilesystems = [ "zfs" ];
    zfs.forceImportRoot = false;  # Neuinstallation: Default ab 26.11
  };

  # Netz: DMZ VLAN96 im homelab, ungetaggt an rb5009 ether6 (Access-Port,
  # seit 2026-12-19). Feste Adresse, keine DHCP-Abhängigkeit vom Router.
  # rb5009: homelab-VLAN10 → mkuu2 erlaubt, mkuu2 → Internet erlaubt,
  # mkuu2 → homelab nur Antworten. DNS direkt (rb5009 nimmt aus der DMZ
  # nichts an); später läuft alles über den WG-Tunnel zu lango1 (Phase 3).
  networking.useDHCP = false;
  networking.interfaces.eno1.ipv4.addresses = [
    { address = "172.19.96.21"; prefixLength = 24; }
  ];
  networking.defaultGateway = { address = "172.19.96.1"; interface = "eno1"; };
  networking.nameservers = [ "9.9.9.9" "1.1.1.1" ];
  # Homelab bleibt direkt erreichbar (Antworten an VLAN10), nicht über lango1.
  # wg-quick unterdrückt nur die Default-Route der main-Tabelle, nicht diese.
  networking.interfaces.eno1.ipv4.routes = [
    { address = "172.19.0.0"; prefixLength = 16; via = "172.19.96.1"; }
  ];

  # --- WireGuard zu lango1, Default-Route (Phase 3) ---
  # Ausgehend (Updates, später Mail) mit der lango1-IP; eingehend DNAT von
  # lango1 ohne SNAT, Antworten nehmen denselben Weg zurück. Der Key wird
  # auf mkuu2 erzeugt und verlässt ihn nie; bei Neuinstallation neuen
  # Public Key in common/network.nix (wg.peers.mkuu2) eintragen.
  networking.wg-quick.interfaces.wg0 = {
    address = [ "${net.wg.peers.mkuu2.ip}/32" ];
    privateKeyFile = "/var/lib/wireguard/wg0.key";
    generatePrivateKeyFile = true;
    peers = [
      {
        publicKey = net.wg.peers.lango1.publicKey;
        endpoint = "${net.lango1.ipv4}:${toString net.wg.port}";
        allowedIPs = [ "0.0.0.0/0" ];
        persistentKeepalive = 25;
      }
    ];
  };

  services.zfs.autoScrub.enable = true;
  services.zfs.trim.enable = true;
}
