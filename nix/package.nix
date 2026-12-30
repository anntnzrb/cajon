{
  lib,
  swiftPackages,
  swift,
  swiftpm,
  swift-format,
  apple-sdk_27,
  darwinMinVersionHook,
  cctools,
  installShellFiles,
  libicns,
  librsvg,
  commit ? null,
}:

let
  versionFile = lib.fileContents ../Sources/CajonProtocol/Version.swift;
  commitText = if commit == null then "" else commit;
in
swiftPackages.stdenv.mkDerivation (finalAttrs: {
  pname = "cajon";
  version = lib.head (builtins.match ''.*let version = "([^"]+)".*'' versionFile);

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../.swift-format
      ../Bench
      ../COPYING
      ../Info.plist
      ../LoginItem.plist
      ../Package.swift
      ../Sources
      ../Tests
      ../packaging
      # The tests compare these with the program, and the app carries them.
      ../README.md
      (lib.fileset.difference ../docs ../docs/research)
    ];
  };

  strictDeps = true;
  nativeBuildInputs = [
    swift
    swiftpm
    swift-format
    installShellFiles
    libicns
    librsvg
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
    # This build has no desktop session, where AppKit can wait forever for the clipboard.
    if grep -rnwE 'import (AppKit|SwiftUI)' Tests/Cajon*; then
      echo "error: a test that needs AppKit belongs in Tests/WindowTests" >&2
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
    mkdir -p "$contents/MacOS" "$contents/Library/LaunchAgents" "$contents/Resources/docs" "$out/bin"
    ${lib.getExe' cctools "vtool"} \
      -set-build-version macos 27.0 ${lib.versions.majorMinor apple-sdk_27.version} -replace \
      -output "$contents/MacOS/cajon" "$(swiftpmBinPath)/cajon"
    chmod 755 "$contents/MacOS/cajon"
    substitute Info.plist "$contents/Info.plist" \
      --replace-fail '@VERSION@' '${finalAttrs.version}' \
      --replace-fail '@COMMIT@' '${commitText}'
    cp LoginItem.plist "$contents/Library/LaunchAgents/io.github.anntnzrb.cajon.plist"
    cp README.md "$contents/Resources/README.md"
    cp docs/*.md "$contents/Resources/docs/"
    cp -R docs/assets docs/decisions "$contents/Resources/docs/"
    cp COPYING packaging/cajon.1 "$contents/Resources/"
    cp -R packaging/completions "$contents/Resources/completions"
    # macOS makes the smaller ones itself. It put a grey box around the icon when they were here.
    for size in 128 256 512 1024; do
      rsvg-convert --width "$size" --height "$size" docs/assets/logo.svg --output "icon-$size.png"
    done
    png2icns "$contents/Resources/cajon.icns" icon-*.png
    installManPage packaging/cajon.1
    installShellCompletion --bash packaging/completions/cajon.bash \
      --fish packaging/completions/cajon.fish --zsh packaging/completions/_cajon
    ln -s "$contents/MacOS/cajon" "$out/bin/cajon"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    contents="$out/Applications/cajon.app/Contents"
    expected='${finalAttrs.version}${lib.optionalString (commit != null) " (${commit})"}'
    [ "$("$out/bin/cajon" --version)" = "$expected" ]
    diff -r docs "$contents/Resources/docs"
    cmp README.md "$contents/Resources/README.md"
    grep -A1 -F '<key>CFBundleIconFile</key>' "$contents/Info.plist" | grep -qF '<string>cajon</string>'
    icns2png --list "$contents/Resources/cajon.icns" | grep -qF 1024x1024
    bash -n "$out/share/bash-completion/completions/cajon.bash"
    grep -A1 -F '<key>CajonCommit</key>' "$contents/Info.plist" |
      grep -qF '<string>${commitText}</string>'
    runHook postInstallCheck
  '';

  meta = {
    description = "Workspace manager for macOS";
    license = lib.licenses.agpl3Plus;
    mainProgram = "cajon";
    platforms = [ "aarch64-darwin" ];
  };
})
