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
#
# Inhalte von www.ngarumavtc.org (seit 2026-12-19):
#   /                Start, Impressum, Datenschutz, /_site/ — aus ./www (Store)
#   /math/           NgarumaVTC/math, von ngaruma-math-sync alle 15 min aus dem
#                    öffentlichen Repo gebaut (scripts/publish.sh site), vorher
#                    GitHub Pages unter math.ngarumavtc.org (leitet jetzt hierher)
#   /intern/         Dateien aus /var/lib/ngaruma-intern (ramge schiebt per rsync),
#                    HTTP-Basic-Auth, Konten in sops (intern_htpasswd), Pflege
#                    mit scripts/intern-user.sh
#
# Logs (so in www/datenschutz.html beschrieben — bei Änderung dort nachziehen!):
#   externe IPs in allen Access-Logs auf /24 gekürzt, intern voll; www und Apex
#   eigene Logs unter /var/log/nginx/www, 14 Tage. Fehlerlog mit voller IP
#   (auch fehlgeschlagene Logins), ebenfalls 14 Tage. Redirects (http://,
#   Apex, math.) landen im globalen access.log (NixOS-Rotation, 26 Wochen).
{ config, lib, pkgs, ... }:

let
  domain = "ngarumavtc.org";

  # Wer „intern“ ist: WG-Netz + Schul-LANs (172.20.0.0/16) und das
  # homelab-VLAN10, aus dem administriert wird (direkt über die DMZ).
  internal = [ "127.0.0.1" "::1" "172.20.0.0/16" "172.19.10.0/24" ];
  allowInternal = ''
    ${lib.concatMapStrings (n: "allow ${n};\n") internal}deny all;
  '';

  publicVhosts = [ "www.${domain}" domain "math.${domain}" ];
  internalVhosts = [ ];

  known = [ "_catchall" ] ++ publicVhosts ++ internalVhosts;
  unknown = lib.subtractLists known (lib.attrNames config.services.nginx.virtualHosts);

  logdir = "/var/log/nginx/www";
  mathDir = "/var/lib/ngaruma-math";
  internDir = "/var/lib/ngaruma-intern";

  # Statischer Teil; Latin Modern Roman als OTF aus lmodern, also keine
  # Anfrage an fremde Server beim Seitenaufruf.
  site = pkgs.runCommand "www-ngarumavtc-org" { } ''
    mkdir -p $out/_site/fonts
    for f in index impressum datenschutz; do
      cp ${./www}/$f.html $out/$f.html
    done
    cp ${./www/style.css} $out/_site/style.css
    lm=${pkgs.lmodern}/share/fonts/opentype/public/lm
    for s in regular bold italic; do
      cp $lm/lmroman10-$s.otf $out/_site/fonts/
    done
  '';

  # add_header vererbt sich nicht in locations mit eigenem add_header —
  # darum als Baustein, der in /intern/ wiederholt wird. Keine strenge CSP:
  # sie bricht den PDF-Viewer von Chrome.
  headers = ''
    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
  '';
  logs = ''
    access_log ${logdir}/access.log kurz;
    error_log ${logdir}/error.log warn;
    log_not_found off;
  '';

  mathSync = pkgs.writeShellApplication {
    name = "ngaruma-math-sync";
    runtimeInputs = with pkgs; [ bash git coreutils findutils gnused gnugrep gawk
      file poppler-utils qpdf ];
    text = ''
      cd ${mathDir}
      # Das Repo und daneben learning-tools (Präambel, publish.sh); beide flach.
      holen() {
        if [ -d "$2/.git" ]; then
          git -C "$2" fetch --quiet --depth 1 origin main
          git -C "$2" reset --quiet --hard FETCH_HEAD
        else
          git clone --quiet --depth 1 "$1" "$2"
        fi
      }
      holen https://github.com/NgarumaVTC/math repo
      holen https://github.com/aramge/learning-tools learning-tools
      # Neu gebaut wird, wenn sich eins der beiden geändert hat.
      rev=$(git -C repo rev-parse --short=12 HEAD)-$(git -C learning-tools rev-parse --short=8 HEAD)
      [ "$(readlink current 2>/dev/null)" = "site-$rev" ] && exit 0
      rm -rf "site-$rev"
      # publish.sh schreibt nur nach build/www (im Repo, nicht versioniert) und
      # startet nix shell, wenn pdftotext/qpdf fehlen; die sind hier im PATH.
      (cd repo && TOOLS=${mathDir}/learning-tools ${mathDir}/learning-tools/scripts/publish.sh site build/www)
      cp -a repo/build/www "site-$rev"
      ln -sfn "site-$rev" current.tmp
      mv -T current.tmp current
      find . -maxdepth 1 -name 'site-*' ! -name "site-$rev" -exec rm -rf {} +
      echo "math: site-$rev"
    '';
  };
in
{
  assertions = [{
    assertion = unknown == [ ];
    message = "mkuu2/web.nix: vhost(s) ${lib.concatStringsSep ", " unknown} "
      + "weder in publicVhosts noch in internalVhosts eingetragen.";
  }];

  sops.secrets.hetzner_dns_env = { };
  # htpasswd-Zeilen (bcrypt), gepflegt mit scripts/intern-user.sh
  sops.secrets.intern_htpasswd = { owner = "nginx"; mode = "0400"; };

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

    # Vor den vhosts: IP-Kürzung für alle Access-Logs (s. Kopf).
    commonHttpConfig = ''
      geo $ip_intern {
        default 0;
      ${lib.concatMapStrings (n: "  ${n} 1;\n") internal}}
      map $remote_addr $ip_gekuerzt {
        "~^(?P<n>\d+\.\d+\.\d+)\.\d+$"                      "''${n}.0";
        "~^(?P<n>[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F]*):"  "''${n}::";
        default                                             "-";
      }
      map $ip_intern $ip_log {
        1       $remote_addr;
        default $ip_gekuerzt;
      }
      log_format kurz '$ip_log - - [$time_local] "$request" $status $body_bytes_sent '
                      '"$http_referer" "$http_user_agent" "$host"';
      access_log /var/log/nginx/access.log kurz;
    '';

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
        root = "${site}";
        extraConfig = headers + logs;
        locations."= /math".return = "301 /math/";
        locations."= /intern".return = "301 /intern/";
        locations."/math/".alias = "${mathDir}/current/";
        locations."/intern/" = {
          alias = "${internDir}/";
          basicAuthFile = config.sops.secrets.intern_htpasswd.path;
          extraConfig = headers + ''
            add_header X-Robots-Tag "noindex, nofollow" always;
            autoindex on;
            autoindex_exact_size off;
            charset utf-8;
          '';
        };
      };
      ${domain} = {
        useACMEHost = domain;
        forceSSL = true;
        globalRedirect = "www.${domain}";
      };
      # Alte Adresse des Mathe-Materials (bis 2026-12 GitHub Pages).
      "math.${domain}" = {
        useACMEHost = domain;
        forceSSL = true;
        locations."/".return = "301 https://www.${domain}/math$request_uri";
      };
    } // lib.genAttrs internalVhosts (_: { extraConfig = allowInternal; });
  };

  users.users.ngaruma-www = { isSystemUser = true; group = "ngaruma-www"; };
  # ramge schiebt /intern/-Dateien per rsync; ohne Mitgliedschaft in nginx
  # löscht der Kernel das setgid-Bit neuer Ordner, und nginx kann nicht lesen.
  users.users.ramge.extraGroups = [ "nginx" ];
  users.groups.ngaruma-www = { };

  systemd.tmpfiles.rules = [
    "d ${logdir} 0750 nginx nginx -"
    "d ${mathDir} 0755 ngaruma-www ngaruma-www -"
    "d ${internDir} 2750 ramge nginx -"
  ];

  systemd.services.ngaruma-math-sync = {
    description = "NgarumaVTC/math holen und /math/ bauen";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      User = "ngaruma-www";
      Group = "ngaruma-www";
      UMask = "0022";
      ExecStart = lib.getExe mathSync;
      ProtectSystem = "strict";
      ReadWritePaths = [ mathDir ];
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
    restartIfChanged = false;
  };
  systemd.timers.ngaruma-math-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "2min"; OnUnitActiveSec = "15min"; };
  };

  # Eigener Eintrag: das nginx-Standardmuster greift nicht in Unterordner.
  services.logrotate.settings.nginx-www = {
    files = [ "${logdir}/*.log" ];
    frequency = "daily";
    rotate = 14;
    compress = true;
    delaycompress = true;
    missingok = true;
    notifempty = true;
    su = "nginx nginx";
    postrotate = "[ ! -f /var/run/nginx/nginx.pid ] || kill -USR1 `cat /var/run/nginx/nginx.pid`";
  };

  # 80/443 kommen über wg0 (Internet via lango1) und eno1 (homelab-VLAN10).
  networking.firewall.allowedTCPPorts = [ 80 443 ];
}
