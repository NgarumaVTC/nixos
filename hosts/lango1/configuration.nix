# lango1 – Cloud-Router für NgarumaVTC (Hetzner CPX02, Helsinki)
#
# Reiner Router: WG-Hub, Firewall, DNAT an mkuu2. Hält keine Daten,
# Wiederherstellung = Neuinstallation aus diesem Flake + sops.
# Plan: PLAN-lango1-cloud-router.md (hier: Phase 0/1, Grundsystem).
#
# Bewusst ohne common/default.nix: dessen Paketliste (claude-code, gh, …)
# passt nicht auf 1 GB RAM / 20 GB Platte.
#
# Installation: hosts/lango1/install-from-debian.sh (Debian 13 von Hetzner
# wird in-place zu NixOS umgestellt). nixos-anywhere geht hier NICHT: Die
# kexec-Initrd (~450 MB) passt nicht in 1 GB RAM (2026-12-19 aus Rescue und
# aus Debian probiert). Deshalb auch kein ZFS/disko: ext4 auf dem sda1, den
# Hetzners Debian-Image anlegt; Rollback über NixOS-Generationen.
{ config, lib, pkgs, modulesPath, ... }:

let
  net = import ../../common/network.nix;
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ../../users/ramge/nixos.nix
  ];

  system.stateVersion = "26.11";

  networking.hostName = "lango1";

  # --- Platte: Layout aus Hetzners Debian-13-Image (sda1 ext4, sda14 BIOS-Boot,
  # sda15 ESP). Hetzner bootet per UEFI über den Standardpfad EFI/BOOT.
  fileSystems."/" = {
    device = "/dev/disk/by-uuid/0c788ef5-e163-42a1-9564-25f7375ada23";
    fsType = "ext4";
  };
  fileSystems."/boot/efi" = {
    device = "/dev/disk/by-uuid/612F-1B5B";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  # --- Boot: GRUB für UEFI (Standardpfad) und BIOS (sda14) ---
  boot.loader.grub = {
    enable = true;
    device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_136922691";
    efiSupport = true;
    efiInstallAsRemovable = true;  # EFI/BOOT/BOOTX64.EFI, kein NVRAM-Eintrag
    configurationLimit = 10;
  };
  boot.loader.efi.efiSysMountPoint = "/boot/efi";
  boot.initrd.availableKernelModules = [ "virtio_pci" "virtio_scsi" "sd_mod" "sr_mod" ];

  # --- Wenig RAM: zram als Swap ---
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # --- Netz: IPv4 per DHCP, IPv6 statisch aus dem Hetzner-/64 ---
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-wan" = {
    matchConfig.Type = "ether";
    networkConfig.DHCP = "ipv4";
    address = [ "${net.lango1.ipv6}/64" ];
    routes = [ { Gateway = "fe80::1"; } ];
  };

  # --- Firewall: Phase 1 nur SSH; WG, DNAT und Forwarding folgen in Phase 2 ---
  networking.nftables.enable = true;
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [ 22 ];
  };

  # --- Zugang ---
  # Phase 1: SSH öffentlich, nur per Key. Nach WG-Verifikation nur auf wg0.
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };
  users.users.root.openssh.authorizedKeys.keys =
    config.users.users.ramge.openssh.authorizedKeys.keys;
  security.sudo.wheelNeedsPassword = false;

  # Notzugang über die Hetzner-Konsole: root mit Passwort (Hash aus sops).
  # SSH lässt Passwörter nicht zu, das gilt nur an der Konsole.
  users.mutableUsers = false;
  users.users.root.hashedPasswordFile = config.sops.secrets.root_password_hash.path;
  sops = {
    defaultSopsFile = ../../secrets/lango1.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    secrets.root_password_hash.neededForUsers = true;
  };

  # Für „Root-Passwort zurücksetzen“ und sauberes Herunterfahren aus der Konsole
  services.qemuGuest.enable = true;

  # --- Platz sparen (20 GB): nie auf lango1 bauen, nur pushen ---
  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      trusted-users = [ "root" "@wheel" ];  # für nixos-rebuild --target-host
    };
    gc = {
      automatic = true;
      dates = "daily";
      options = "--delete-older-than 3d";
    };
  };
  documentation.enable = false;

  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "de";
}
