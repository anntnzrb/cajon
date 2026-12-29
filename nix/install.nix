{
  writeShellApplication,
  cajon,
}:

writeShellApplication {
  name = "cajon-install";
  text = ''
    export CAJON_APP="${cajon}/Applications/Cajon.app"
    exec ${../scripts}/install.sh "$@"
  '';
}
