{
  description = "Swift template probe";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0";

  outputs =
    { self, nixpkgs }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs) lib;
      example = pkgs.callPackage ./package.nix { };
    in
    {
      packages.${system}.default = example;
      checks.${system}.default = example;
      devShells.${system}.default = pkgs.mkShell.override { inherit (pkgs.swiftPackages) stdenv; } {
        inputsFrom = [ example ];
      };
    };
}
