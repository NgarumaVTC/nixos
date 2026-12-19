{
  description = "Ngaruma VTC School Server Flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, sops-nix, disko }: {
    nixosConfigurations.mkuu1 = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit self; };
      modules = [
        sops-nix.nixosModules.sops
        ./hosts/mkuu1/hardware-configuration.nix
        ./hosts/mkuu1/configuration.nix
      ];
    };

    # mkuu2: Arbeitspferd im Homelab (ex schoenfinkel), Installation per nixos-anywhere
    nixosConfigurations.mkuu2 = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        disko.nixosModules.disko
        sops-nix.nixosModules.sops
        ./hosts/mkuu2/configuration.nix
      ];
    };

    # lango1: Cloud-Router (Hetzner), Installation per hosts/lango1/install-from-debian.sh
    nixosConfigurations.lango1 = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        sops-nix.nixosModules.sops
        ./hosts/lango1/configuration.nix
      ];
    };

    nixosConfigurations.client =nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./hosts/client/configuration.nix
      ];
    };
  };
}
