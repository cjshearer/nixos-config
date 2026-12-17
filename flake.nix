{
  description = "Cody Shearer's NixOS Configuration";

  inputs = {
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";

    ncro.inputs.nixpkgs.follows = "nixpkgs";
    ncro.url = "github:manic-systems/ncro";

    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";
    nixos-hardware.url = "github:NixOS/nixos-hardware";

    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";
    nixos-wsl.url = "github:nix-community/NixOS-WSL";

    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    systems.url = "github:nix-systems/default-linux";

    zed-extensions.inputs.nixpkgs.follows = "nixpkgs";
    zed-extensions.url = "github:SwornSystems/nix-zed-extensions";
  };

  outputs =
    {
      self,
      systems,
      nixpkgs,
      ...
    }@inputs:
    let
      eachSystem = nixpkgs.lib.genAttrs (import systems);

      overlay =
        final: prev:
        nixpkgs.lib.filesystem.packagesFromDirectoryRecursive {
          callPackage = file: args: nixpkgs.lib.callPackageWith (final // { inherit prev; }) file args;
          directory = ./pkgs;
        };

      packageNames = builtins.attrNames (
        nixpkgs.lib.filesystem.packagesFromDirectoryRecursive {
          callPackage = _: _: null;
          directory = ./pkgs;
        }
      );

      packagesFor = eachSystem (system: nixpkgs.legacyPackages.${system}.extend overlay);
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs' (nixpkgs.lib.fileset.toList ./hosts) (host: rec {
        name = nixpkgs.lib.removeSuffix ".nix" (builtins.baseNameOf host);
        value = nixpkgs.lib.nixosSystem {
          specialArgs = inputs;
          modules = [
            host
            {
              networking.hostName = name;
              nixpkgs.overlays = [ overlay ];
            }
            self.nixosModules.default
          ];
        };
      });

      nixosModules.default.imports = nixpkgs.lib.fileset.toList ./modules;

      packages = eachSystem (system: nixpkgs.lib.getAttrs packageNames packagesFor.${system});

      legacyPackages = packagesFor;
    };
}
