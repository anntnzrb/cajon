{ config, lib, ... }:

let
  cfg = config.services.cajon;
in
{
  imports = [ ./module.nix ];

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.commandPackage ];

    launchd.user.agents.cajon = {
      command = lib.escapeShellArgs cfg.arguments;
      serviceConfig = cfg.launchdConfig;
      managedBy = "services.cajon.enable";
    };
  };
}
