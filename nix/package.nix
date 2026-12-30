{
  lib,
  swiftPackages,
  swift,
  swiftpm,
  swift-format,
  apple-sdk_27,
  darwinMinVersionHook,
  cctools,
}:

let
  versionFile = lib.fileContents ../Sources/CajonProtocol/Version.swift;
in
swiftPackages.stdenv.mkDerivation (finalAttrs: {
  pname = "cajon";
  version = lib.head (builtins.match ''.*let version = "([^"]+)".*'' versionFile);

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../.swift-format
      ../Bench
      ../Info.plist
      ../LoginItem.plist
      ../Package.swift
      ../Sources
      ../Tests
      # The tests compare these with the program.
      ../README.md
      ../docs/cli.md
      ../docs/configuration.md
      ../docs/install.md
      ../docs/manual.md
    ];
  };

  strictDeps = true;
  nativeBuildInputs = [
    swift
    swiftpm
    swift-format
  ];
  buildInputs = [
    apple-sdk_27
    (darwinMinVersionHook "27.0")
  ];

  # CajonCore must stay free of Apple frameworks, but the compiler allows any import.
  preBuild = ''
    if grep -rnE '^[[:space:]]*(@[[:alnum:]_]+[[:space:]]+|(public|package|internal|fileprivate|private)[[:space:]]+)*import[[:space:]]' Sources/CajonCore; then
      echo "error: CajonCore must not import anything" >&2
      exit 1
    fi
    swift-format lint --strict --recursive Bench Sources Tests Package.swift
  '';

  doCheck = true;
  # SwiftPM can succeed without running a test.
  preCheck = ''
    swiftpmFlagsArray+=(--xunit-output "$NIX_BUILD_TOP/tests.xml")
  '';
  postCheck = ''
    if ! grep -qs '<testcase ' "$NIX_BUILD_TOP"/tests*.xml; then
      echo "error: no test ran" >&2
      exit 1
    fi
    # swiftpmBinPath passes the same flags to swift build, which refuses this one.
    swiftpmFlagsArray=()
  '';

  # The linker of nixpkgs records SDK 14.4, and macOS can choose old behavior from it.
  # This breaks the signature. The fixup phase of nixpkgs signs the program again.
  installPhase = ''
    runHook preInstall
    contents="$out/Applications/cajon.app/Contents"
    mkdir -p "$contents/MacOS" "$contents/Library/LaunchAgents" "$out/bin"
    ${lib.getExe' cctools "vtool"} \
      -set-build-version macos 27.0 ${lib.versions.majorMinor apple-sdk_27.version} -replace \
      -output "$contents/MacOS/cajon" "$(swiftpmBinPath)/cajon"
    chmod 755 "$contents/MacOS/cajon"
    substitute Info.plist "$contents/Info.plist" --replace-fail '@VERSION@' '${finalAttrs.version}'
    cp LoginItem.plist "$contents/Library/LaunchAgents/io.github.anntnzrb.cajon.plist"
    ln -s "$contents/MacOS/cajon" "$out/bin/cajon"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    [ "$("$out/bin/cajon" --version)" = '${finalAttrs.version}' ]
    runHook postInstallCheck
  '';

  meta = {
    description = "Workspace manager for macOS";
    license = lib.licenses.agpl3Plus;
    mainProgram = "cajon";
    platforms = [ "aarch64-darwin" ];
  };
})
