{ writeShellApplication }:

writeShellApplication {
  name = "cajon-uninstall";
  text = ''
    exec ${../scripts}/uninstall.sh
  '';
}
