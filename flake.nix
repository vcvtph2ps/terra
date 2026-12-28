{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    flake-utils.url = "github:numtide/flake-utils";

    chariot.url = "github:chariot-build/chariot/";
    chariot.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, flake-utils, ... }@inputs:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        commonPackages = with pkgs; [
          inputs.chariot.packages.${system}.default

          wget # Required by Chariot
          libarchive # Required by Chariot

          python3 # Used heavily by tools

          llvmPackages_22.clang-tools # clang-format & clang-tidy
          tree
          gdb
          qemu
          mtools
        ];

        ia64 = import ./nix/ia64.nix { inherit pkgs; };

        shellHook = ''
          export __fish_machine='(dev:terra)'
          export SHELL="${pkgs.fish}/bin/fish"

          if [[ $- == *i* ]]; then
             exec "$SHELL"
          fi
        '';
      in
      {
        formatter = nixpkgs.legacyPackages.${system}.nixfmt-tree;

        devShells.default = pkgs.mkShell {
          inherit shellHook;
          nativeBuildInputs = commonPackages;
        };

        devShells.ia64 = pkgs.mkShell {
          inherit shellHook;
          nativeBuildInputs =
            commonPackages
            ++ (with ia64; [
              toolchain
              qemu
            ]);

          QEMU_SYSTEM_IA64 = "${ia64.qemu}/bin/qemu-system-ia64";
        };

        packages.ia64-toolchain = ia64.toolchain;
        packages.ia64-qemu = ia64.qemu;
      }
    );
}
