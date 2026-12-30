{ config, lib, ... }:

let
  cfg = config.services.cajon;
  arguments =
    cfg.arguments
    ++ lib.optionals (cfg.settingsFile != null) [
      "--settings"
      "${cfg.settingsFile}"
    ]
    ++ lib.optionals (cfg.initFile != null) [
      "--init"
      "${cfg.initFile}"
    ];
in
{
  imports = [ ./module.nix ];

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.commandPackage ];

    launchd.user.agents.cajon = {
      command = lib.escapeShellArgs arguments;
      serviceConfig = cfg.launchdConfig;
      managedBy = "services.cajon.enable";
    };
  };
}
