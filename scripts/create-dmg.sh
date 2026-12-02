#!/bin/bash
# Builds the drag-to-Applications installer, styled like the kiro-usage one.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-dist/PR Pulse.app}"
[[ -d "$app" ]] || { echo "App não encontrado: $app" >&2; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
output="${2:-dist/PRPulse-$version.dmg}"
mkdir -p .build "$(dirname "$output")"
# dmgbuild writes the Finder layout itself, so the background and icon positions also
# apply on CI, where create-dmg has to skip its Finder AppleScript. Pinned for reproducibility.
venv=.build/dmgbuild-venv
if [[ ! -x "$venv/bin/dmgbuild" ]]; then
  python3 -m venv "$venv"
  "$venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==1.6.5 ds-store==1.3.1 mac-alias==2.2.2
fi
rm -f "$output"
"$venv/bin/dmgbuild" -s scripts/dmg-settings.py -D app="$app" "PR Pulse $version" "$output"
hdiutil verify "$output"
if [[ -n "${CODE_SIGN_IDENTITY:-}" && "$CODE_SIGN_IDENTITY" != "-" ]]; then
  codesign --force --sign "$CODE_SIGN_IDENTITY" --timestamp "$output"
fi
echo "Instalador criado: $output"
