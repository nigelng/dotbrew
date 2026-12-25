#!/bin/bash
# Runs install.sh the way the README does, against a local stand-in repo.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" DOTBREW_URL="$tmp/origin"
unset DOTBREW_DIR
clone="$HOME/Workspaces/dotbrew"
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
install() { /bin/bash -c "$(cat "$repo/install.sh")" -- "$@" 2>&1; }
release() {
  echo "echo \"$1 args:\$*\"" >"$DOTBREW_URL/setup.sh"
  git -C "$DOTBREW_URL" add setup.sh
  git -C "$DOTBREW_URL" -c user.name=t -c user.email= -c commit.gpgSign=false commit -qm "$1"
}

mkdir -p "$HOME" "$tmp/bin"
printf '#!/bin/bash\n' >"$tmp/bin/brew"
chmod +x "$tmp/bin/brew"
export PATH="$tmp/bin:$PATH"
git init -q "$DOTBREW_URL"

release v1
grep -qx 'v1 args:--dry-run brew' <<<"$(install --dry-run brew)" || fail "fresh install"
release v2
grep -qx 'v2 args:' <<<"$(install)" || fail "existing clone not updated"

release v3
echo 'echo mine' >"$clone/setup.sh"
out=$(install)
grep -q 'has local changes' <<<"$out" || fail "no notice about local changes"
grep -qx mine <<<"$out" || fail "local changes lost"

rm -rf "$clone"
mkdir -p "$clone"
echo keep >"$clone/file"
out=$(install) && fail "accepted a folder that is not dotbrew"
grep -q 'not a clone' <<<"$out" || fail "unclear error: $out"
[ "$(cat "$clone/file")" = keep ] || fail "touched someone else's folder"
echo "ok"
