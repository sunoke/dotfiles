{
  description = "kichi flake (Framework 13 AMD AI 300)";

  # Simula ships a binary cachix (https://simula.cachix.org). Add it as a
  # non-flake-override so flakes that use our inputs still pull prebuilt
  # Simula artifacts.
  nixConfig = {
    extra-substituters = [ "https://simula.cachix.org" ];
    extra-trusted-public-keys = [
      "simula.cachix.org-1:Sr0SD5FIjc8cUVIeBHl8VJswQEJOBIE6u3wpmjslGBA="
    ];
  };

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nixvim.url = "github:nix-community/nixvim";
    nixvim.inputs.nixpkgs.follows = "nixpkgs";
    kickstart-nixvim.url = "github:sunoke/kickstart.nixvim";
    kickstart-nixvim.inputs.nixpkgs.follows = "nixpkgs";
    kickstart-nixvim.inputs.nixvim.follows = "nixvim";
    opencode.url = "github:GutMutCode/opencode-nix";
    opencode.inputs.nixpkgs.follows = "nixpkgs";
    voicebox = {
      url = "github:jamiepine/voicebox";
      flake = false;
    };
    llama-cpp.url = "github:ggml-org/llama.cpp";
    llama-cpp.inputs.nixpkgs.follows = "nixpkgs";

    # Simula VR window manager + its bundled SimulaVR/monado-xv fork.
    # Rokid Max 2 (USB 04d2:2002) is supported via the in-tree `d_rokid` driver
    # in monado-xv (treated as a Rokid Air / Max class device, 1920x1200 3DoF).
    # See: https://github.com/SimulaVR/Simula
    simula = {
      url = "github:SimulaVR/Simula";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nixvim,
      kickstart-nixvim,
      opencode,
      voicebox,
      llama-cpp,
      simula,
      ...
    }:
    let
      lib = nixpkgs.lib;
      system = "x86_64-linux";
    in
    {
      nixosConfigurations = {
        kichi = lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit llama-cpp simula;
          };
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
                inherit opencode;
                inherit simula;
                inherit voicebox;
              };
            }
          ];
        };
      };
    };
}
