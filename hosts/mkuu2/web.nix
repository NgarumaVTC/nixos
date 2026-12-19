# mkuu2 – Web (Phase 4): nginx + Wildcard-Zertifikat *.ngarumavtc.org
#
# Von außen: lango1 leitet 80/443 per DNAT OHNE Source-NAT über wg0 hierher,
# nginx sieht also die echte Client-IP und die Allowlist greift.
# Zertifikat per ACME DNS-01 über die Hetzner-DNS-API (Token in sops,
# secrets/mkuu2.yaml: hetzner_dns_env = "HETZNER_API_TOKEN=…").
#
# Abschottung nach dem Muster von homelab kurt (nginx-lockdown.nix):
#   1. Catch-all: unbekannter/fehlender Host → TLS-Handshake abgelehnt bzw. 444.
#   2. Jeder vhost steht in GENAU einer Liste (public/internal), sonst bricht
#      der Build ab — ein vergessener interner vhost wird nie still öffentlich.
{ config, lib, pkgs, ... }:

let
  domain = "ngarumavtc.org";

  # Wer „intern“ ist: WG-Netz + Schul-LANs (172.20.0.0/16) und das
  # homelab-VLAN10, aus dem administriert wird (direkt über die DMZ).
  internal = [ "127.0.0.1" "::1" "172.20.0.0/16" "172.19.10.0/24" ];
  allowInternal = ''
    ${lib.concatMapStrings (n: "allow ${n};\n") internal}deny all;
  '';

  publicVhosts = [ "www.${domain}" domain ];
  internalVhosts = [ ];

  known = [ "_catchall" ] ++ publicVhosts ++ internalVhosts;
  unknown = lib.subtractLists known (lib.attrNames config.services.nginx.virtualHosts);

  placeholder = pkgs.writeTextDir "index.html" ''
    <!DOCTYPE html>
    <html lang="en">
    <head><meta charset="utf-8"><title>${domain}</title></head>
    <body><h1>${domain}</h1><p>Coming soon.</p></body>
    </html>
  '';
in
{
  assertions = [{
    assertion = unknown == [ ];
    message = "mkuu2/web.nix: vhost(s) ${lib.concatStringsSep ", " unknown} "
      + "weder in publicVhosts noch in internalVhosts eingetragen.";
  }];

  sops.secrets.hetzner_dns_env = { };

  security.acme = {
    acceptTerms = true;
    # Let's Encrypt verschickt keine Ablauf-Mails mehr; die Adresse ist
    # Pflichtfeld. Erreichbar erst mit Mail (Phase 5).
    defaults.email = "postmaster@${domain}";
    certs.${domain} = {
      extraDomainNames = [ "*.${domain}" ];
      dnsProvider = "hetzner";
      environmentFile = config.sops.secrets.hetzner_dns_env.path;
      dnsResolver = "1.1.1.1:53";
      group = "nginx";
    };
  };

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedGzipSettings = true;
    recommendedProxySettings = true;

    virtualHosts = {
      "_catchall" = {
        default = true;
        serverName = "_";
        rejectSSL = true;
        locations."/".return = "444";
      };
      "www.${domain}" = {
        useACMEHost = domain;
        forceSSL = true;
        root = placeholder;
      };
      ${domain} = {
        useACMEHost = domain;
        forceSSL = true;
        globalRedirect = "www.${domain}";
      };
    } // lib.genAttrs internalVhosts (_: { extraConfig = allowInternal; });
  };

  # 80/443 kommen über wg0 (Internet via lango1) und eno1 (homelab-VLAN10).
  networking.firewall.allowedTCPPorts = [ 80 443 ];
}
