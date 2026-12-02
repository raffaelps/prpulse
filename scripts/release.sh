#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PRPULSE_VERSION:?release version required}"
: "${PRPULSE_BUILD:?increasing build number required}"
: "${SPARKLE_PRIVATE_KEY:?Sparkle signing secret required; run scripts/publish.sh}"
[[ "${PRPULSE_OFFLINE_BUILD:-0}" != "1" ]] || { echo "Cannot release an offline build." >&2; exit 1; }
export PRPULSE_DISTRIBUTION=1
export PRPULSE_UNIVERSAL=1
bash scripts/build.sh release
app="$PWD/dist/PR Pulse.app"
archive="$PWD/dist/PRPulse-$PRPULSE_VERSION.zip"
# Notarize the app first so both distribution formats carry its stapled ticket.
if [[ -n "${NOTARY_PROFILE:-}${NOTARY_KEY_BASE64:-}${NOTARY_KEY_ID:-}${NOTARY_ISSUER_ID:-}" ]]; then
  temporary_archive="$PWD/.build/notarize-$PRPULSE_VERSION.zip"
  ditto -c -k --sequesterRsrc --keepParent "$app" "$temporary_archive"
  bash scripts/notarize.sh "$temporary_archive" "$app"
  spctl --assess --verbose --type execute "$app"
  rm -f "$temporary_archive"
fi
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
dmg="$PWD/dist/PRPulse-$PRPULSE_VERSION.dmg"
bash scripts/create-dmg.sh "$app" "$dmg"
bash scripts/notarize.sh "$dmg" "$dmg"
staging="$(mktemp -d "$PWD/.build/appcast.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
key_file="$staging/private-key"
umask 077
printf '%s' "$SPARKLE_PRIVATE_KEY" > "$key_file"
mkdir "$staging/updates"
cp "$archive" "$staging/updates/"
sparkle_bin="$(python3 scripts/sparkle-path.py bin)"
"$sparkle_bin/generate_appcast" --ed-key-file "$key_file" \
  --download-url-prefix "https://github.com/raffaelps/prpulse/releases/download/v$PRPULSE_VERSION/" \
  "$staging/updates"
cp "$staging/updates/appcast.xml" dist/appcast.xml
python3 scripts/validate-appcast.py dist/appcast.xml "$PRPULSE_BUILD"
(cd dist && shasum -a 256 "PRPulse-$PRPULSE_VERSION.zip" "PRPulse-$PRPULSE_VERSION.dmg" appcast.xml > SHA256SUMS)
echo "Release $PRPULSE_VERSION pronta em dist/."
