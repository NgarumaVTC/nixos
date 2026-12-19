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

  # --- WireGuard-Hub (Phase 2) ---
  # Peers aus common/network.nix; ein Peer ohne publicKey wird übersprungen
  # (hapax3/mkuu2 kommen dazu, sobald ihre Keys feststehen).
  # RouteTable=main legt für jede AllowedIPs eine Route an (Schul-LANs hinter hapax3).
  sops.secrets.wg_private_key = {
    owner = "systemd-network";
    group = "systemd-network";
    mode = "0400";
  };
  systemd.network.netdevs."20-wg0" = {
    netdevConfig = { Kind = "wireguard"; Name = "wg0"; };
    wireguardConfig = {
      PrivateKeyFile = config.sops.secrets.wg_private_key.path;
      ListenPort = net.wg.port;
      RouteTable = "main";
    };
    wireguardPeers = lib.mapAttrsToList (_: p: {
      PublicKey = p.publicKey;
      AllowedIPs = [ "${p.ip}/32" ] ++ (p.routes or [ ]);
    }) (lib.filterAttrs (n: p: n != "lango1" && p ? publicKey) net.wg.peers);
  };
  systemd.network.networks."20-wg0" = {
    matchConfig.Name = "wg0";
    address = [ "${net.wg.peers.lango1.ip}/24" ];
  };

  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

  # --- Firewall ---
  # Eingehend: WireGuard öffentlich, SSH nur über wg0 (seit 2026-12-19).
  # Notweg ohne WG: Hetzner-Rescue (SSH-Key) oder Konsole (root-Passwort).
  # Forwarding default drop; Admin-Peers (.100–.127) dürfen überall hin,
  # ins Internet per Masquerade (Full-Tunnel). Site-Peer rb5009 (.4) nur
  # innerhalb des Tunnels. DNAT 80/443 an mkuu2 (Phase 4).
  networking.nftables.enable = true;
  networking.firewall = {
    enable = true;
    allowedUDPPorts = [ net.wg.port ];
    interfaces.wg0.allowedTCPPorts = [ 22 ];
    filterForward = true;
    extraForwardRules = ''
      # MSS-Clamping (Lehre von pub), wirkt in beide Richtungen
      tcp flags syn tcp option maxseg size set rt mtu
      iifname "wg0" ip saddr 172.20.200.100-172.20.200.127 accept
      iifname "wg0" oifname "wg0" ip saddr ${net.wg.peers.rb5009.ip} accept
      # mkuu2: Default-Route über lango1 → Internet (Masquerade). Zu den
      # Schul-LANs erst gezielt, wenn es gebraucht wird (Backup-Pull o. ä.).
      iifname "wg0" oifname "enp1s0" ip saddr ${net.wg.peers.mkuu2.ip} accept
      # Internet → mkuu2 (DNAT) lässt networking.nat selbst durch
      # („ct status dnat accept“), nur für die forwardPorts.
    '';
  };
  networking.nat = {
    enable = true;
    externalInterface = "enp1s0";
    internalInterfaces = [ "wg0" ];
    # DNAT OHNE Source-NAT an mkuu2 (Antworten gehen über dessen
    # Default-Route wg0 zurück). Web seit Phase 4, Mail folgt in Phase 5.
    forwardPorts = map (port: {
      sourcePort = port;
      destination = "${net.wg.peers.mkuu2.ip}:${toString port}";
      proto = "tcp";
    }) [ 80 443 ];
  };

  # --- Zugang ---
  # SSH nur per Key; erreichbar nur über wg0 (s. Firewall).
  # Abgewiesene Verbindungen (logRefusedConnections) landen im Journal; die
  # Datenschutzerklärung auf www.ngarumavtc.org verspricht 14 Tage.
  services.journald.settings.Journal.MaxRetentionSec = "14day";

  services.openssh = {
    enable = true;
    openFirewall = false;  # nur wg0, s. networking.firewall.interfaces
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
  environment.systemPackages = [ pkgs.wireguard-tools ];

  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "de";
}
