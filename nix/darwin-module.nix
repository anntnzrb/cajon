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
    enable = lib.mkEnableOption "Cajón, a workspace manager";

    package = lib.mkOption {
      type = lib.types.package;
      defaultText = lib.literalMD "the package of the Cajón flake";
      description = "The Cajón package to use.";
    };

    signingIdentity = lib.mkOption {
      type = lib.types.str;
      default = "cajon";
      description = ''
        The name of the code signing certificate in the login keychain of the user.
        macOS keeps the permission to control windows only while the certificate stays the same.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Only the command: a second Cajon.app in /Applications would have another signature.
    environment.systemPackages = [
      (pkgs.runCommand "cajon-command" { } ''
        mkdir -p "$out/bin"
        ln -s ${lib.getExe cfg.package} "$out/bin/cajon"
      '')
    ];

    launchd.user.agents.cajon = {
      command = lib.escapeShellArgs [
        "${../scripts}/agent.sh"
        "${cfg.package}/Applications/Cajon.app"
        cfg.signingIdentity
      ];
      serviceConfig = {
        RunAtLoad = true;
        # It exits with success when it is told to quit.
        KeepAlive.SuccessfulExit = false;
        LimitLoadToSessionType = "Aqua";
        ProcessType = "Interactive";
      };
      managedBy = "services.cajon.enable";
    };
  };
}
