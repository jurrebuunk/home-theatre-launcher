{
  description = "Home Theatre Launcher — minimal Nix-configured TV launcher (labwc + Qt/QML)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      package = pkgs.callPackage ./nix/package.nix { };
      web = pkgs.callPackage ./nix/web.nix { };
    in
    {
      packages.${system} = {
        home-theatre-launcher = package;
        home-theatre-web = web;
        default = package;
      };

      nixosModules = rec {
        home-theatre-launcher = import ./nix/module.nix { inherit self; };
        default = home-theatre-launcher;
      };

      # Ready-made app entries, e.g. (home-theatre-launcher.lib.apps.moonlight { inherit pkgs; })
      lib.apps = import ./nix/apps.nix;

      # The whole launcher in a VM with fake apps and a fake streaming PC: `nix run .#vm`
      nixosConfigurations.demo-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ (import ./nix/demo.nix { inherit self; }) ];
      };

      apps.${system} = {
        vm = {
          type = "app";
          # Libraries from the caller's environment (LD_LIBRARY_PATH) must not
          # leak into this QEMU; the disk lives in ~/.local/state, not in the cwd.
          program = toString (pkgs.writeShellScript "home-theatre-demo-vm" ''
            unset LD_LIBRARY_PATH
            state="''${XDG_STATE_HOME:-$HOME/.local/state}/home-theatre-launcher"
            mkdir -p "$state"
            export NIX_DISK_IMAGE="''${NIX_DISK_IMAGE:-$state/demo-vm.qcow2}"
            exec ${self.nixosConfigurations.demo-vm.config.system.build.vm}/bin/run-home-theatre-demo-vm "$@"
          '');
        };
        # Windowed demo with fake apps/Bluetooth: `nix run .#demo`
        demo = {
          type = "app";
          program = toString (pkgs.writeShellScript "home-theatre-launcher-demo" ''
            export FONTCONFIG_FILE=${pkgs.makeFontsConf { fontDirectories = [ pkgs.geist-font pkgs.ibm-plex ]; }}
            exec ${package}/bin/home-theatre-launcher --demo --windowed "$@"
          '');
        };
      };

      checks.${system} = {
        inherit package web;
        vm = pkgs.testers.runNixOSTest (import ./nix/tests/vm.nix { inherit self; });
        vm-network = pkgs.testers.runNixOSTest (import ./nix/tests/network.nix { inherit self; });
        vm-moonlight = pkgs.testers.runNixOSTest (import ./nix/tests/moonlight.nix { inherit self; });
        vm-demo = pkgs.testers.runNixOSTest (import ./nix/tests/demo.nix { inherit self; });
      };

      devShells.${system}.default = pkgs.mkShell {
        inputsFrom = [ package ];
      };
    };
}
