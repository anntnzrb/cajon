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

    xdg.configFile = lib.mkMerge [
      (lib.mkIf (cfg.settingsFile != null) {
        "cajon/settings.json".source = cfg.settingsFile;
      })
      (lib.mkIf (cfg.initFile != null) {
        "cajon/init" = {
          source = cfg.initFile;
          executable = true;
        };
      })
    ];

    # `onChange` does not run when a file goes away, for example with the last rule.
    home.activation.cajonReload = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      # It exits with an error when cajon is not running, and that must not stop the activation.
      run --silence ${lib.getExe cfg.package} reload || true
    '';

    launchd.agents.cajon = {
      enable = true;
      config = cfg.launchdConfig // {
        ProgramArguments = cfg.arguments;
        # launchd does not know the XDG_CONFIG_HOME of the shell.
        EnvironmentVariables.XDG_CONFIG_HOME = config.xdg.configHome;
      };
    };
  };
}
