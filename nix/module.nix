# What the nix-darwin module and the Home Manager module share.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.cajon;
  settings = {
    inherit (cfg) rules shortcuts;
  }
  // lib.optionalAttrs (!cfg.checkForUpdates) { check_updates = false; };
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
        A rule here belongs to the module, so `cajon rule` lasts only until the next restart or
        `cajon reload`.
      '';
    };

    shortcuts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.nullOr lib.types.str);
      default = { };
      example = {
        "option+b" = "workspace web";
        "option+shift+b" = "send web";
        "option+return" = "run ~/bin/my-script";
        "option+tab" = null;
      };
      description = ''
        What each shortcut does, in addition to the standard ones. `null` removes a standard one.
        `"run <line>"` starts a program in the home folder with `/bin/sh -c`, without waiting for
        it. `cajon guide` lists the keys. A shortcut here belongs to the module, so `cajon bind`
        lasts only until the next restart or `cajon reload`.
      '';
    };

    checkForUpdates = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether cajon asks GitHub once a day whether there is a newer version, and only says so in
        the menu. With Nix, updates come from the flake, so this matters less. `false` turns off
        the daily question to GitHub.
      '';
    };

    init = lib.mkOption {
      type = lib.types.nullOr lib.types.lines;
      default = null;
      example = ''
        #!/bin/sh
        cajon rule org.mozilla.firefox web
      '';
      description = ''
        The text of a program that cajon starts when it begins to manage windows and on
        `cajon reload`. Include its first line, such as `#!/bin/sh`. `cajon` is on its PATH.
      '';
    };

    settingsFile = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      internal = true;
      readOnly = true;
      description = "The checked settings, or null when nothing is set.";
    };

    initFile = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      internal = true;
      readOnly = true;
      description = "The program `init`, or null when there is none.";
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
      description = "The arguments that both modules pass to agent.sh before those of cajon run.";
    };
  };

  config.services.cajon = {
    commandPackage = pkgs.runCommand "cajon-command" { } ''
      mkdir -p "$out/bin"
      ln -s ${lib.getExe cfg.package} "$out/bin/cajon"
      # The man page and the completions of the shells.
      ln -s ${cfg.package}/share "$out/share"
    '';
    settingsFile =
      if cfg.rules == { } && cfg.shortcuts == { } && cfg.checkForUpdates then
        null
      else
        pkgs.runCommand "cajon-settings.json"
          {
            settings = builtins.toJSON settings;
            passAsFile = [ "settings" ];
          }
          ''
            ${lib.getExe cfg.package} check-settings "$settingsPath"
            cp "$settingsPath" "$out"
          '';
    initFile = if cfg.init == null then null else pkgs.writeScript "cajon-init" cfg.init;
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
