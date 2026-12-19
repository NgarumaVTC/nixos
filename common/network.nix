{
  # Globale Infrastruktur-Variablen
  domain = "ngarumavtc.ac.tz";
  gateways = {
    default = "172.20.0.1";
    students = "172.20.90.1";
  };
  nameservers = [ "172.20.0.1" ];

  # --- Cloud-Router (Hetzner CPX02 Helsinki, Projekt „NgarumaVTC“) ---
  # Siehe PLAN-lango1-cloud-router.md
  lango1 = {
    ipv4 = "5.222.62.146";
    ipv6 = "2a01:4f9:c014:d111::1";   # aus 2a01:4f9:c014:d111::/64, GW fe80::1
    hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEzqBIvYnE+GrOp2Iz1PzvoKFaMn/1S/gvRabCa9vK4R root@lango1";
  };

  # --- WireGuard (Hub lango1) ---
  # Private Key von lango1 in sops (secrets/lango1.yaml, wg_private_key).
  # Admin-Peers erzeugen ihren Key selbst, er verlässt das Gerät nie.
  wg = {
    subnet = "172.20.200.0/24";
    port = 51820;
    peers = {
      lango1 = { ip = "172.20.200.1";                       # Hub
                 publicKey = "1PVa+4vz64TSMa0JZo7yeoPAMcXhnyiItYKr6mjtU1Y="; };
      hapax3 = { ip = "172.20.200.2";                       # Schule
                 routes = [ "172.20.0.0/24" "172.20.89.0/24" "172.20.90.0/24" ]; };
      mkuu2  = { ip = "172.20.200.3";                       # Homelab-DMZ, Default-Route über lango1
                 publicKey = "noQ3t4SwqQlOWYsRl0uIn3ZHx3GtHpQUxrhaW02xRCw="; };  # Key nur auf mkuu2
      # Site-Peer homelab Kappeln (RouterOS, Key nur auf dem Gerät). Nur VLAN10
      # darf hin, maskiert hinter .4; von hier ins Homelab nur Antworten
      # (Regeln auf rb5009). Darf zu den Peers/Schul-LANs, nicht ins Internet.
      rb5009 = { ip = "172.20.200.4";
                 publicKey = "qh8Is/dXfYH9Q3R4GJM2mJJ7+BW2CJA+O+XahnT3mTM="; };
      # Admin-Laptops ab .100, Admin-Handys ab .110 (lango1 lässt .100–.127 überall hin)
      mbp2   = { ip = "172.20.200.100";                     # Axels NixOS-Laptop (homelab-Flake)
                 publicKey = "EhKnvtk/wGiF9NYNtQsfmqB1hLoEJLRqfIopwNYGhxs="; };
    };
  };

  # Die Single Source of Truth für alle Geräte
  nodes = {
    # --- INFRASTRUKTUR / HOSTS ---
    hapax3 = {
      ip = "172.20.0.1";
      vlan = 1;
    };
    ngarumavtc1 = {
      ip = "172.20.0.10";
      # Falls du der Bridge/dem Host-Interface auch das Muster aufzwingen willst:
      mac = "02:00:00:00:00:10";
      vlan = 1;
    };

    # --- VIRTUELLE CONTAINER (Subnetz 0) ---
    mgmt1 = {
      ip = "172.20.0.11";
      mac = "02:00:00:00:00:11"; # Muster generiert
      vlan = 1;
    };
    web01 = {
      ip = "172.20.0.21";
      mac = "02:00:00:00:00:21"; # Muster generiert
      vlan = 1;
    };
    ctauth = { 
      ip = "172.20.90.12";
      mac = "02:00:00:00:90:12"; # Muster generiert
      vlan = 90;
    };

    # --- VIRTUELLER CONTAINER (Subnetz 90 - Ein Container für alle Schüler) ---
    students = {
      ip = "172.20.90.51";
      mac = "02:00:00:00:90:51";
      vlan = 90;
    };

    # --- PHYSISCHE THIN CLIENTS ---
    tc90151 = {
      ip = "172.20.90.151";
      # Physische Hardware -> Echte, eingebrannte MAC für DHCP/PXE behalten!
      mac = "30:9C:23:DB:3F:41";
      vlan = 90;
    };
    tc01 = {
      ip = "172.20.90.100";
      # MAC noch eintragen, sobald der Client ans Netz geht
      vlan = 90;
    };
  };
}
