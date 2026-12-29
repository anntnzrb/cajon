#!/usr/bin/env bash
# Creates a self-signed code signing certificate, valid for 20 years, as a PKCS #12 file.
# The password comes from CERTIFICATE_PASSWORD.
#
# usage: make-certificate.sh <name> <new .p12 file>
set -euo pipefail

: "${CERTIFICATE_PASSWORD:?}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
umask 077
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 7300 -nodes \
  -subj "/CN=$1" -keyout "$work/key.pem" -out "$work/certificate.pem" \
  -config /dev/stdin -extensions code_signing 2>/dev/null <<'CONFIG'
[req]
distinguished_name = name
[name]
[code_signing]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG
/usr/bin/openssl pkcs12 -export -name "$1" -passout env:CERTIFICATE_PASSWORD \
  -inkey "$work/key.pem" -in "$work/certificate.pem" -out "$2"
