{ config, pkgs, ... }:

{
  users.users.ramge = {
    isNormalUser = true;
    uid = 1001;
    description = "Axel Ramge";
    extraGroups = [ "wheel" ];
    shell = pkgs.bash; # Zurück zum Standard, spart ZSH-Konfig-Frust
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF7hZEwE6fYUWZpqz7a/NYEnC/72e2/4VAvoPA3FxaWo axel@ramge.de 2026-10"
    ];
  };

  # Nur das Nötigste im System
  environment.systemPackages = with pkgs; [
    vim
    git
    htop
    tmux
  ];
}
