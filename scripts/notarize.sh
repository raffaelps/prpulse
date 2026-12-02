#!/bin/bash
set -euo pipefail
path="${1:?archive or DMG required}"
staple_target="${2:?app or DMG to staple required}"
if [[ -z "${NOTARY_PROFILE:-}${NOTARY_KEY_BASE64:-}${NOTARY_KEY_ID:-}${NOTARY_ISSUER_ID:-}" ]]; then
  echo "Notarização não configurada; mantendo assinatura local/ad hoc."
  exit 0
fi
[[ -n "${CODE_SIGN_IDENTITY:-}" && "$CODE_SIGN_IDENTITY" != "-" ]] || {
  echo "Notarização exige certificado Developer ID." >&2; exit 1;
}
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$path" --keychain-profile "$NOTARY_PROFILE" --wait
else
  [[ -n "${NOTARY_KEY_BASE64:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]] || {
    echo "Configure todas as três credenciais NOTARY_* ou um NOTARY_PROFILE do Keychain." >&2; exit 1;
  }
  staging="$(mktemp -d)"
  trap 'rm -rf "$staging"' EXIT
  export PRPULSE_NOTARY_KEY_PATH="$staging/AuthKey.p8"
  python3 - <<'PY'
import base64, os
from pathlib import Path
path = Path(os.environ['PRPULSE_NOTARY_KEY_PATH'])
path.write_bytes(base64.b64decode(os.environ['NOTARY_KEY_BASE64'], validate=True))
path.chmod(0o600)
PY
  xcrun notarytool submit "$path" --key "$PRPULSE_NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait
fi
xcrun stapler staple "$staple_target"
xcrun stapler validate "$staple_target"
