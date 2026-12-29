#!/bin/zsh
# Puts the signing certificate and notary login from GitHub's secrets into a new keychain at the path given.
# Only for GitHub's machines, which are thrown away afterwards: it changes which keychains this user searches.
set -e
cd "${0:a:h}/.."
source ./signing.sh
[[ -n $GITHUB_ACTIONS ]] || { echo "This only runs in GitHub Actions. On a Mac, see DEVELOPING.md."; exit 1; }
for v in CERTIFICATE_P12 CERTIFICATE_PASSWORD NOTARY_KEY NOTARY_KEY_ID NOTARY_ISSUER; do
  [[ -n ${(P)v} ]] || { echo "::error::The $v secret is missing. See DEVELOPING.md."; exit 1; }
done

keychain=$1
password=$(uuidgen)
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
print -rn -- "$CERTIFICATE_P12" | base64 -D > "$work/certificate.p12"
print -r -- "$NOTARY_KEY" > "$work/notary.p8"

security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/certificate.p12" -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign
# Without this, codesign waits forever for someone to click Allow.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain" ${(Q)${(z)"$(security list-keychains -d user)"}}

[[ -n $(developer_id) ]] || { echo "::error::CERTIFICATE_P12 has no valid Developer ID Application certificate for team $team."; exit 1; }
xcrun notarytool store-credentials "$notary_profile" --keychain "$keychain" --key "$work/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER"
