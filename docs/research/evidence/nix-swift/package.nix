{
  lib,
  swiftPackages,
  swift,
  swiftpm,
  swift-format,
  apple-sdk_27,
  darwinMinVersionHook,
}:

swiftPackages.stdenv.mkDerivation {
  pname = "example";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Package.swift
      ./Sources
      ./Tests
      ./Info.plist
      ./.swift-format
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

  # The compiler lets any target import a system framework, so check the core here.
  preBuild = ''
    if grep -rnE '^[[:space:]]*(@[[:alnum:]_]+ +|public +|internal +)*import ' Sources/ExampleCore; then
      echo "error: ExampleCore must not import anything" >&2
      exit 1
    fi
    swift-format lint --strict --recursive Sources Tests Package.swift
  '';

  doCheck = true;

  installPhase = ''
    runHook preInstall
    app="$out/Applications/Example.app/Contents"
    install -Dm755 "$(swiftpmBinPath)/example" "$app/MacOS/example"
    install -Dm644 Info.plist "$app/Info.plist"
    mkdir -p "$out/bin"
    ln -s "$app/MacOS/example" "$out/bin/example"
    runHook postInstall
  '';

  meta = {
    mainProgram = "example";
    platforms = [ "aarch64-darwin" ];
  };
}
