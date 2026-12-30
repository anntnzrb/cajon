# Publish a release

A tag starts [release.yml](../.github/workflows/release.yml). It builds the app, signs it, installs and removes it with Homebrew on a test Mac, publishes `cajon.zip`, and updates the cask in [anntnzrb/homebrew-tap](https://github.com/anntnzrb/homebrew-tap).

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

## Each release

1. Change the version in `Sources/CajonProtocol/Version.swift`, and push the commit to `main`.
2. To try it without publishing, run `gh workflow run release.yml`.
3. Push a tag with the same version:

   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```

If a step fails, for example because the token expired, correct the cause and run the failed job again. A release that is already published stays as it is.
