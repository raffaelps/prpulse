#!/bin/bash
set -euo pipefail
app="${1:?app bundle required}"
identity="${CODE_SIGN_IDENTITY:--}"
options=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then options+=(--options runtime --timestamp); fi
framework="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d "$framework" ]]; then
  versioned="$framework/Versions/$(readlink "$framework/Versions/Current")"
  for helper in "$versioned"/XPCServices/*.xpc "$versioned/Autoupdate" "$versioned/Updater.app"; do
    if [[ -e "$helper" ]]; then
      codesign "${options[@]}" --preserve-metadata=entitlements "$helper"
    fi
  done
  codesign "${options[@]}" "$framework"
fi
codesign "${options[@]}" "$app"
codesign --verify --deep --strict "$app"
