{
  lib,
  runCommand,
  actionlint,
  nixfmt,
  shellcheck,
}:

runCommand "cajon-lint"
  {
    src = lib.fileset.toSource {
      root = ../.;
      fileset = lib.fileset.unions [
        ../.github
        ../flake.nix
        ../nix
        ../scripts
      ];
    };
    nativeBuildInputs = [
      actionlint
      nixfmt
      shellcheck
    ];
  }
  ''
    cd "$src"
    nixfmt --check flake.nix nix/*.nix
    shellcheck scripts/*.sh
    actionlint -config-file .github/actionlint.yaml .github/workflows/*.yml
    touch "$out"
  ''
