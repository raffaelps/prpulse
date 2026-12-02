#!/bin/bash
# Run on the user's Mac terminal, where Git metadata and GitHub network access are available.
set -euo pipefail
cd "$(dirname "$0")/.."
repo="raffaelps/prpulse"
remote_url="https://github.com/$repo.git"
export GH_HOST=github.com
command -v gh >/dev/null || { echo "Instale o GitHub CLI: brew install gh" >&2; exit 1; }
gh auth status --active --hostname github.com
visibility="$(gh repo view "$repo" --json isPrivate --jq '.isPrivate')"
if [[ "$visibility" != "false" ]]; then
  echo "O feed Sparkle precisa ser público. Este repositório é privado; não alterei sua visibilidade." >&2
  echo "Configure um canal público de distribuição antes de publicar, ou escolha tornar o repositório público." >&2
  exit 1
fi
source scripts/swift-env.sh
unset PRPULSE_OFFLINE_BUILD
swift package "${swift_options[@]}" resolve
sparkle_bin="$(python3 scripts/sparkle-path.py bin)"
mkdir -p .release-secrets
chmod 700 .release-secrets
private_key="$PWD/.release-secrets/sparkle-private-key"
public_key="$PWD/Resources/SparklePublicKey.txt"
key_log="$(mktemp)"
trap 'rm -f "$key_log"' EXIT
umask 077
# Isolate this product's signing identity from other Sparkle apps on this Mac.
"$sparkle_bin/generate_keys" --account com.codekoala.prpulse > "$key_log"
python3 - "$key_log" "$public_key" <<'PY'
import base64, re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
keys = [v for v in re.findall(r'(?<![A-Za-z0-9+/])[A-Za-z0-9+/]{43}=(?![A-Za-z0-9+/=])', text)
        if len(base64.b64decode(v, validate=True)) == 32]
if len(set(keys)) != 1:
    raise SystemExit('Não foi possível extrair a chave pública retornada pelo Sparkle.')
path = Path(sys.argv[2])
key = keys[0]
if path.read_text().strip() not in ('', key):
    raise SystemExit('A chave pública existente é diferente; rotação exige um procedimento separado.')
path.write_text(key + '\n')
PY
if [[ ! -f "$private_key" ]]; then
  "$sparkle_bin/generate_keys" --account com.codekoala.prpulse -x "$private_key"
fi
chmod 600 "$private_key"
# Upload through stdin: the signing secret is never printed or added to a git commit.
gh secret set SPARKLE_PRIVATE_KEY --repo "$repo" < "$private_key"

if [[ ! -e .git ]]; then
  git init -b master
  git remote add origin "$remote_url"
fi
actual_remote="$(git remote get-url origin)"
if [[ "$actual_remote" != "$remote_url" && "$actual_remote" != "git@github.com:$repo.git" ]]; then
  echo "origin aponta para outro repositório; não alterei nem enviei os commits." >&2; exit 1
fi
if [[ -n "$(git diff --cached --name-only)" ]]; then
  echo "Há alterações já staged. Finalize esse commit antes de executar publish.sh." >&2; exit 1
fi
git fetch origin
if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
  if git show-ref --verify --quiet refs/remotes/origin/master; then
    git reset --mixed origin/master
  elif git show-ref --verify --quiet refs/remotes/origin/main; then
    git reset --mixed origin/main
  fi
fi
branch="$(git symbolic-ref --short HEAD)"
[[ "$branch" == "master" ]] || { echo "Execute na branch master; branch atual: $branch" >&2; exit 1; }
# Stage exact project files, preserving unrelated remote files and never using force push.
python3 - <<'PY'
from pathlib import Path
import subprocess
paths = [Path('Package.swift'), Path('README.md'), Path('.gitignore'), Path('LICENSE')]
if Path('Package.resolved').exists(): paths.append(Path('Package.resolved'))
for name in ['Sources', 'Tests', 'Resources', 'scripts', '.github', 'docs']:
    paths += [p for p in Path(name).rglob('*') if p.is_file() and '__pycache__' not in p.parts]
subprocess.run(['git', 'add', '--', *[str(p) for p in paths]], check=True)
PY
if ! git diff --cached --quiet; then
  git commit -m "Add PR Pulse with signed updates and automated macOS releases"
fi
git push -u origin master
gh repo edit "$repo" --default-branch master
echo "Código enviado. Acompanhe a geração do DMG: https://github.com/$repo/actions"
echo "Releases: https://github.com/$repo/releases"
echo "Guarde uma cópia segura de .release-secrets/sparkle-private-key; não faça commit desse arquivo."
