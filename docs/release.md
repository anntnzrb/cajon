# Publish a release

To publish a version, change it in `Sources/CajonProtocol/Version.swift`, and push the commit to `main`. The rest happens by itself:

1. [ci.yml](../.github/workflows/ci.yml) runs every check, also the ones with real windows. If this version has no release yet, its last job makes the tag, such as `v0.2.0`, and starts the next workflow.
2. [release.yml](../.github/workflows/release.yml) builds the app, signs it, installs and removes it with Homebrew on a test Mac, publishes `cajon.zip` and `cajon.dSYM.zip`, and updates the cask in [anntnzrb/homebrew-tap](https://github.com/anntnzrb/homebrew-tap).
3. Its job `verify` installs cajon with Homebrew on a new Mac, as everyone else does. It fails when that is not the new version, or when the signature is not valid. So a green run means that Homebrew has the new version.

To try all of it without publishing, run the workflow on a branch:

```bash
gh workflow run release.yml --ref main
```

## Symbols

The program ships without symbols, so `cajon.dSYM.zip` keeps them for the version that crashed. Unzip it and give `atos` the load address of cajon and an address from the crash report:

```bash
atos -arch arm64 -o cajon.dSYM/Contents/Resources/DWARF/cajon -l 0x100000000 0x100000f20
```

`dwarfdump --uuid` shows the UUID of the program and of `cajon.dSYM`. They must be the same for `atos` to name the functions.

## When it fails

Correct the cause, for example an expired token, and run the failed jobs again. A release that is already published keeps its file, and the cask gets the checksum of that file.

If you push another version before the first one is published, only the last one can be published. That is enough, because everyone installs the last one.

A tag without a release does not stay behind, because the next push to `main` starts its release again. To do that at once, run `gh workflow run release.yml --ref v0.2.0` with the tag.

When a check says that cajon is above a limit, look for the reason first. The limits for the size are in [package.nix](../nix/package.nix), and the ones for the memory and the idle work in [ci.yml](../.github/workflows/ci.yml). Raise one only when the change is worth it.

## The certificate and the token

Both are already secrets of the repository. Follow this section only to replace one, for example when the token expires.

macOS ties the permission to control windows to the certificate, so every release needs the same one. A new one means that everyone has to allow cajon again. To create it:

```bash
export CERTIFICATE_PASSWORD="$(openssl rand -hex 16)"
scripts/make-certificate.sh cajon ~/cajon-release.p12
base64 -i ~/cajon-release.p12 | gh secret set SIGNING_CERTIFICATE
gh secret set SIGNING_CERTIFICATE_PASSWORD --body "$CERTIFICATE_PASSWORD"
echo "$CERTIFICATE_PASSWORD"
```

Keep the file and the password in a password manager, and then delete the file. GitHub never shows a secret again. If you lose the certificate, everyone has to allow cajon again after the next update.

The workflow also needs a token that can write to the contents of `anntnzrb/homebrew-tap`:

```bash
gh secret set HOMEBREW_TAP_TOKEN
```
