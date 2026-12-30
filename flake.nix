{
  description = "Workspace manager for macOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      commit = self.shortRev or self.dirtyShortRev or null;
      module = nixpkgs.lib.evalModules {
        specialArgs = { inherit pkgs; };
        modules = [
          ./nix/module.nix
          {
            services.cajon = {
              package = self.packages.${system}.default;
              rules."org.mozilla.firefox" = "web";
              shortcuts = {
                "option+b" = "workspace web";
                "option+tab" = null;
              };
            };
          }
        ];
      };
    in
    {
      packages.${system} = rec {
        default = pkgs.callPackage ./nix/package.nix { inherit commit; };
        install = pkgs.callPackage ./nix/install.nix { cajon = default; };
        uninstall = pkgs.callPackage ./nix/uninstall.nix { };
      };

      darwinModules.default = {
        imports = [ ./nix/darwin-module.nix ];
        services.cajon.package = nixpkgs.lib.mkDefault self.packages.${system}.default;
      };

      homeModules.default = {
        imports = [ ./nix/home-module.nix ];
        services.cajon.package = nixpkgs.lib.mkDefault self.packages.${system}.default;
      };

      devShells.${system}.default = pkgs.mkShell.override { inherit (pkgs.swiftPackages) stdenv; } {
        inputsFrom = [ self.packages.${system}.default ];
      };

      formatter.${system} = pkgs.nixfmt-tree;

      checks.${system} = {
        package = self.packages.${system}.default;
        inherit (self.packages.${system}) install uninstall;
        # The rest of the modules needs nix-darwin or Home Manager.
        settings = module.config.services.cajon.settingsFile;
        documentation = pkgs.callPackage ./nix/documentation.nix {
          options = module.options.services.cajon;
        };
        lint = pkgs.callPackage ./nix/lint.nix { };
      };
    };
}
