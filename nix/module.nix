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

    rules = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        "org.mozilla.firefox" = "web";
      };
      description = ''
        The workspace for the new windows of each app, by bundle ID. `cajon state` shows the IDs.
        With a rule or a shortcut here, `cajon rule` and `cajon bind` last until the next restart or `cajon reload`.
      '';
    };

    shortcuts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.nullOr lib.types.str);
      default = { };
      example = {
        "option+b" = "workspace web";
        "option+shift+b" = "send web";
        "option+tab" = null;
      };
      description = ''
        What each shortcut does, in addition to the standard ones. `null` removes a standard one.
        `cajon guide` lists the keys.
      '';
    };

    settingsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      internal = true;
      readOnly = true;
      description = "The checked rules and shortcuts, or null when there are none.";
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
    settingsFile =
      if cfg.rules == { } && cfg.shortcuts == { } then
        null
      else
        pkgs.runCommand "cajon-settings.json"
          {
            settings = builtins.toJSON { inherit (cfg) rules shortcuts; };
            passAsFile = [ "settings" ];
          }
          ''
            ${lib.getExe cfg.package} check-settings "$settingsPath"
            cp "$settingsPath" "$out"
          '';
    arguments = [
      "${../scripts}/agent.sh"
      "${cfg.package}/Applications/cajon.app"
      cfg.signingIdentity
    ]
    ++ lib.optional (cfg.settingsFile != null) "${cfg.settingsFile}";
    launchdConfig = {
      RunAtLoad = true;
      # It exits with success when it is told to quit.
      KeepAlive.SuccessfulExit = false;
      LimitLoadToSessionType = "Aqua";
      ProcessType = "Interactive";
    };
  };
}
