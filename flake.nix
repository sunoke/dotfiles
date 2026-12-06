{
  description = "NixOS hosts: kichi (Framework 13) and hashi (Chuwi i3)";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.11";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nixvim.url = "github:nix-community/nixvim/nixos-26.11";
    kickstart-nixvim.url = "github:sunoke/kickstart.nixvim";
    kickstart-nixvim.inputs.nixpkgs.follows = "nixpkgs";
    kickstart-nixvim.inputs.nixvim.follows = "nixvim";
    # TUIOS terminal multiplexer/workstation, pinned to its v0.10.1 release.
    # Needs Go 1.26.8+ to build, so it keeps its own flake nixpkgs (no follows).
    # https://tuios.dev/docs/getting-started
    tuios.url = "github:Gaurav-Gosain/tuios/v0.10.1";
    # Pi coding agent (pi.dev) — vendored from ~/Projects/pi.dev (not on GitHub
    # yet). Swap to "github:sunoke/pi" if/when it's pushed.
    pi.url = "path:./pi";
    voicebox = {
      url = "github:jamiepine/voicebox";
      flake = false;
    };
    # Local push-to-talk dictation. Pin stable releases; Vulkan supports the
    # Framework 13's Radeon 860M without a separate ROCm runtime.
    voxtype.url = "github:peteonrails/voxtype/v1.3.1";
    voxtype.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nixvim,
      kickstart-nixvim,
      voicebox,
      voxtype,
      pi,
      tuios,
      ...
    }:
    let
      lib = nixpkgs.lib;
      system = "x86_64-linux";
    in
    {
      nixosConfigurations = {
        hashi = lib.nixosSystem {
          inherit system;
          modules = [ ./hosts/hashi/configuration.nix ];
        };

        kichi = lib.nixosSystem {
          inherit system;
          modules = [
            ./configuration.nix
            home-manager.nixosModules.home-manager
            {
              # inherit inputs;
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.users.sunoke = ./home.nix;
              home-manager.extraSpecialArgs = {
                inherit kickstart-nixvim;
                inherit nixvim;
                inherit tuios;
                inherit pi;
                inherit voicebox;
                inherit voxtype;
              };
            }
          ];
        };
      };
    };
}
