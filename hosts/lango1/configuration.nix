# lango1 – Cloud-Router für NgarumaVTC (Hetzner CPX02, Helsinki)
#
# Reiner Router: WG-Hub, Firewall, DNAT an mkuu2. Hält keine Daten,
# Wiederherstellung = Neuinstallation aus diesem Flake + sops.
# Plan: PLAN-lango1-cloud-router.md (hier: Phase 0/1, Grundsystem).
#
# Bewusst ohne common/default.nix: dessen Paketliste (claude-code, gh, …)
# passt nicht auf 1 GB RAM / 20 GB Platte.
#
# Installation (plättet die Platte!), aus dem Hetzner-Rescue-System:
#   d=$(mktemp -d); install -d -m755 $d/etc/ssh
#   sops -d --extract '["ssh_host_ed25519_key"]' secrets/hostkeys/lango1.yaml \
#       > $d/etc/ssh/ssh_host_ed25519_key; chmod 600 $d/etc/ssh/ssh_host_ed25519_key
#   sops -d --extract '["ssh_host_ed25519_key_pub"]' secrets/hostkeys/lango1.yaml \
#       > $d/etc/ssh/ssh_host_ed25519_key.pub
#   nix run github:nix-community/nixos-anywhere -- --flake .#lango1 \
#       --extra-files $d --target-host root@5.222.62.146
#   rm -rf $d
{ config, lib, pkgs, modulesPath, ... }:

let
  net = import ../../common/network.nix;
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disko.nix
    ../../users/ramge/nixos.nix
  ];

  system.stateVersion = "26.05";

  networking.hostName = "lango1";
  networking.hostId = "8b9bc481";  # sha256("lango1")[:8]

  # --- Boot: GRUB hybrid (BIOS über EF02, UEFI über die ESP) ---
  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;  # kein NVRAM-Eintrag nötig
    configurationLimit = 5;        # ESP hat nur 512M
  };
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.forceImportRoot = false;
  boot.initrd.availableKernelModules = [ "virtio_pci" "virtio_scsi" "sd_mod" "sr_mod" ];

  # --- Wenig RAM: ARC klein halten, zram als Swap ---
  boot.kernelParams = [ "zfs.zfs_arc_max=134217728" ];  # 128 MiB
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

  services.zfs.autoScrub.enable = true;
}
