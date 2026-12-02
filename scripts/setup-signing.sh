#!/bin/bash
# Configures Developer ID signing and Apple notarization for the release workflow.
# Run it yourself in Terminal: it reads the exported certificate, its password and the
# App Store Connect API key, validates them locally and stores them as GitHub secrets.
# Nothing secret is printed, written to the repository or passed on the command line.
#
# Usage: bash scripts/setup-signing.sh <DeveloperID.p12> <AuthKey_KEYID.p8>
set -euo pipefail
cd "$(dirname "$0")/.."
repo="raffaelps/prpulse"
p12="${1:?Informe o certificado exportado: bash scripts/setup-signing.sh <arquivo.p12> <AuthKey_KEYID.p8>}"
p8="${2:?Informe a chave da API do App Store Connect (AuthKey_KEYID.p8)}"
[[ -f "$p12" ]] || { echo "Certificado não encontrado: $p12" >&2; exit 1; }
[[ -f "$p8" ]] || { echo "Chave não encontrada: $p8" >&2; exit 1; }
command -v gh >/dev/null || { echo "Instale o GitHub CLI: brew install gh" >&2; exit 1; }
gh auth status --active --hostname github.com >/dev/null

workdir="$(mktemp -d)"
keychain="$workdir/check.keychain-db"
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$workdir"
}
trap cleanup EXIT

# 1. Certificate: import into a throwaway keychain exactly like the workflow does.
read -rs -p "Senha que você definiu ao exportar o .p12: " p12_password; echo
keychain_password="$(openssl rand -hex 24)"
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
if ! security import "$p12" -P "$p12_password" -k "$keychain" -t cert -f pkcs12 -A >/dev/null 2>&1; then
  echo "Não foi possível abrir o .p12 com essa senha." >&2; exit 1
fi
# The SHA-1 avoids name matching issues with accents (e.g. "í") between Keychain and codesign.
identity="$(security find-identity -v -p codesigning "$keychain" | awk '/Developer ID Application/ {print $2; exit}')"
name="$(security find-identity -v -p codesigning "$keychain" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
[[ -n "$identity" ]] || { echo "O .p12 não contém um certificado Developer ID Application com chave privada." >&2; exit 1; }
echo "Certificado OK: $name"

# 2. Notarization key: ask Apple to accept it before storing anything.
key_id="$(basename "$p8" | sed -n 's/^AuthKey_\([A-Z0-9]*\)\.p8$/\1/p')"
[[ -n "$key_id" ]] || read -r -p "Key ID da chave da API: " key_id
read -r -p "Issuer ID (App Store Connect › Usuários e Acesso › Integrações): " issuer_id
if ! xcrun notarytool history --key "$p8" --key-id "$key_id" --issuer "$issuer_id" >/dev/null 2>&1; then
  echo "A Apple não aceitou a chave da API. Confira o arquivo .p8, o Key ID e o Issuer ID." >&2; exit 1
fi
echo "Chave de notarização OK: $key_id"

# 3. Store secrets through stdin only.
base64 -i "$p12" | tr -d '\n' | gh secret set DEVELOPER_ID_P12_BASE64 --repo "$repo"
printf '%s' "$p12_password" | gh secret set DEVELOPER_ID_P12_PASSWORD --repo "$repo"
printf '%s' "$identity" | gh secret set CODE_SIGN_IDENTITY --repo "$repo"
base64 -i "$p8" | tr -d '\n' | gh secret set NOTARY_KEY_BASE64 --repo "$repo"
printf '%s' "$key_id" | gh secret set NOTARY_KEY_ID --repo "$repo"
printf '%s' "$issuer_id" | gh secret set NOTARY_ISSUER_ID --repo "$repo"
unset p12_password

echo
echo "Secrets configurados em $repo. A próxima release sai assinada com Developer ID e notarizada."
echo "Guarde o .p12 e o .p8 num cofre (ex.: 1Password) e apague as cópias soltas:"
echo "  rm -P \"$p12\" \"$p8\""
