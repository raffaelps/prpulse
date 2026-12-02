#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/swift-env.sh
configuration="${1:-release}"
if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
  echo "Uso: bash scripts/build.sh [release|debug]" >&2
  exit 1
fi
if [[ "$configuration" == "release" ]]; then swift_options+=(-debug-info-format none); fi
if [[ "${PRPULSE_OFFLINE_BUILD:-0}" == "1" ]]; then
  swift_options+=(--scratch-path .build/offline)
  default_app="$PWD/.build/offline/PR Pulse.app"
else
  default_app="$PWD/dist/PR Pulse.app"
fi
app="${PRPULSE_APP_PATH:-$default_app}"
mkdir -p "$(dirname "$app")"
staging="$(mktemp -d "$(dirname "$app")/.prpulse-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/PR Pulse.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
if [[ "${PRPULSE_UNIVERSAL:-0}" == "1" ]]; then
  binaries=()
  for arch in arm64 x86_64; do
    triple="$arch-apple-macosx14.0"
    swift build "${swift_options[@]}" -c "$configuration" --triple "$triple"
    binary_dir="$(swift build "${swift_options[@]}" -c "$configuration" --triple "$triple" --show-bin-path)"
    # Newer SwiftPM builds every triple into the same folder; copy each slice before the next build.
    cp "$binary_dir/PRPulse" "$staging/PRPulse-$arch"
    lipo "$staging/PRPulse-$arch" -verify_arch "$arch"
    binaries+=("$staging/PRPulse-$arch")
  done
  lipo -create "${binaries[@]}" -output "$bundle/Contents/MacOS/PRPulse"
  # One architecture per call: lipo's multi-arch parsing differs between Xcode versions.
  for arch in arm64 x86_64; do lipo "$bundle/Contents/MacOS/PRPulse" -verify_arch "$arch"; done
else
  swift build "${swift_options[@]}" -c "$configuration"
  binary_dir="$(swift build "${swift_options[@]}" -c "$configuration" --show-bin-path)"
  cp "$binary_dir/PRPulse" "$bundle/Contents/MacOS/PRPulse"
fi
if [[ "${PRPULSE_OFFLINE_BUILD:-0}" != "1" ]]; then
  framework="$(python3 scripts/sparkle-path.py framework)"
  mkdir -p "$bundle/Contents/Frameworks"
  ditto "$framework" "$bundle/Contents/Frameworks/Sparkle.framework"
fi
bash scripts/build-icon.sh
cp Resources/Info.plist "$bundle/Contents/Info.plist"
cp Resources/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
python3 scripts/configure-bundle.py "$bundle/Contents/Info.plist"
bash scripts/sign-app.sh "$bundle"
# Replace the bundle by renaming, without overwriting an executable mapped by a running app.
if [[ -e "$app" ]]; then mv "$app" "$staging/previous.app"; fi
mv "$bundle" "$app"
echo "Criado: $app"
if [[ "${PRPULSE_OFFLINE_BUILD:-0}" == "1" ]]; then
  echo "Build offline de validação: Sparkle não incluído; não distribuir."
fi
