# What the nix-darwin module and the Home Manager module share.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.cajon;
in
{
  options.services.cajon = {
    enable = lib.mkEnableOption "cajon, a workspace manager";

    package = lib.mkOption {
      type = lib.types.package;
      defaultText = lib.literalMD "the package of the cajon flake";
      description = "The cajon package to use.";
    };

    signingIdentity = lib.mkOption {
      type = lib.types.str;
      default = "cajon";
      description = ''
        The name of the code signing certificate in the login keychain of the user.
        macOS keeps the permission to control windows only while the certificate stays the same.
      '';
    };

    commandPackage = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      description = "Only the command: a second cajon.app would have another signature.";
    };

    launchdConfig = lib.mkOption {
      type = lib.types.attrs;
      internal = true;
      readOnly = true;
      description = "The launchd agent, without the command.";
    };

    arguments = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      internal = true;
      readOnly = true;
      description = "The command of the launchd agent.";
    };
  };

  config.services.cajon = {
    commandPackage = pkgs.runCommand "cajon-command" { } ''
      mkdir -p "$out/bin"
      ln -s ${lib.getExe cfg.package} "$out/bin/cajon"
    '';
    arguments = [
      "${../scripts}/agent.sh"
      "${cfg.package}/Applications/cajon.app"
      cfg.signingIdentity
    ];
    launchdConfig = {
      RunAtLoad = true;
      # It exits with success when it is told to quit.
      KeepAlive.SuccessfulExit = false;
      LimitLoadToSessionType = "Aqua";
      ProcessType = "Interactive";
    };
  };
}
