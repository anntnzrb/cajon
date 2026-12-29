{
  config,
  lib,
  pkgs,
  osConfig,
  ...
}:

let
  cfg = config.services.cajon;
in
{
  imports = [ ./module.nix ];

  config = lib.mkIf cfg.enable {
    assertions = [
      (lib.hm.assertions.assertPlatform "services.cajon" pkgs lib.platforms.darwin)
      {
        # osConfig is null when Home Manager runs without nix-darwin.
        assertion = !(osConfig.services.cajon.enable or false);
        message = "Enable services.cajon in nix-darwin or in Home Manager, not in both.";
      }
    ];

    home.packages = [ cfg.commandPackage ];

    launchd.agents.cajon = {
      enable = true;
      config = cfg.launchdConfig // {
        ProgramArguments = cfg.arguments;
      };
    };
  };
}
