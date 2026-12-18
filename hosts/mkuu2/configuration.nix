# mkuu2 – Arbeitspferd im Homelab (ex schoenfinkel, Fujitsu Futro S740)
#
# Phase 3 aus PLAN-lango1-cloud-router.md: zunächst nur das Grundsystem.
# Web, Mail und ntfy folgen in Phase 4/6, der WireGuard-Tunnel zu lango1
# erst, wenn lango1 steht.
#
# Hardware: Celeron J4105, 16 GiB RAM, 1x Transcend MTS430S 512 GB SATA-M.2.
# disko.nix und hardware-configuration.nix stammen unverändert vom
# schoenfinkel des homelab-Flakes (gleiche Kiste).
#
# Installation (plättet die Platte!):
#   nix run github:nix-community/nixos-anywhere -- --flake .#mkuu2 \
#       --target-host root@<aktuelle IP>
{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./disko.nix
    ../../common/default.nix
  ];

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

  # Netz: homelab-LAN, getaggtes VLAN10 auf eno1 (hex ether3 ist ein Trunk).
  # DHCP vom homelab-Router; die feste Lease hängt an der MAC von eno1.
  networking.useDHCP = false;
  networking.vlans.vlan10 = {
    id = 10;
    interface = "eno1";
  };
  networking.interfaces.vlan10.useDHCP = true;

  services.zfs.autoScrub.enable = true;
  services.zfs.trim.enable = true;
}
