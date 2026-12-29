{
  writeShellApplication,
  cajon,
}:

writeShellApplication {
  name = "cajon-install";
  text = ''
    export CAJON_APP="${cajon}/Applications/cajon.app"
    exec ${../scripts}/install.sh "$@"
  '';
}
