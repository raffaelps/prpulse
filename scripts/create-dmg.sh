#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-dist/PR Pulse.app}"
[[ -d "$app" ]] || { echo "App não encontrado: $app" >&2; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
output="${2:-dist/PRPulse-$version.dmg}"
mkdir -p .build "$(dirname "$output")"
staging="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/PR Pulse.app"
if command -v create-dmg >/dev/null 2>&1; then
  # Same drag-to-Applications layout used by the kiro-usage release script.
  if [[ -f "$output" ]]; then rm -f "$output"; fi
  options=(--volname "PR Pulse $version" --volicon Resources/AppIcon.icns
    --window-size 660 400 --icon-size 128 --text-size 13
    --icon "PR Pulse.app" 170 190 --hide-extension "PR Pulse.app"
    --app-drop-link 490 190 --no-internet-enable)
  if [[ "${CI:-false}" == "true" ]]; then options+=(--skip-jenkins); fi
  create-dmg "${options[@]}" "$output" "$staging"
else
  ln -s /Applications "$staging/Applications"
  hdiutil create -volname "PR Pulse $version" -srcfolder "$staging" -format UDZO -ov "$output"
fi
hdiutil verify "$output"
if [[ -n "${CODE_SIGN_IDENTITY:-}" && "$CODE_SIGN_IDENTITY" != "-" ]]; then
  codesign --force --sign "$CODE_SIGN_IDENTITY" --timestamp "$output"
fi
echo "Instalador criado: $output"
