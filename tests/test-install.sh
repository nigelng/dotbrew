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
# Homebrew missing: a stub curl serves an installer that creates a stub brew.
rm -rf "$clone"
mkdir -p "$tmp/bare" "$tmp/brewbin"
cat >"$tmp/bare/curl" <<EOF
#!/bin/bash
case "\$*" in *Homebrew/install*) ;; *) exit 0 ;; esac
[ -z "\${NO_DOWNLOAD:-}" ] || exit 22
echo 'cp "$tmp/new-brew" "$tmp/brewbin/brew"'
EOF
cat >"$tmp/new-brew" <<EOF
#!/bin/bash
[ "\$1" != shellenv ] || echo 'export PATH="$tmp/brewbin:\$PATH"'
EOF
chmod +x "$tmp/bare/curl" "$tmp/new-brew"
export PATH="$tmp/bare:/usr/bin:/bin:/usr/sbin:/sbin" DOTBREW_BREW_PATHS="$tmp/brewbin/brew"

out=$(echo n | install) && fail "went on without Homebrew"
grep -q 'https://brew.sh' <<<"$out" || fail "no instructions after answering no"
out=$(install </dev/null) && fail "no answer was taken as yes"
out=$(echo y | install --dry-run) && fail "dry run went on without Homebrew"
out=$(echo y | NO_DOWNLOAD=1 install) && fail "ignored a failed download"
grep -q 'could not download' <<<"$out" || fail "unclear download error: $out"
[ ! -e "$tmp/brewbin/brew" ] && [ ! -e "$clone" ] || fail "changed something without a yes"
out=$(echo y | install) || fail "install after yes: $out"
grep -qx 'v3 args:' <<<"$out" || fail "setup did not start after installing Homebrew"

# setup.sh makes the same offer in its checklist. Without a terminal it stops
# there, which is far enough to see the result.
rm "$tmp/brewbin/brew"
checklist() { /bin/bash "$repo/setup.sh" "$@" checklist 2>&1 || true; }
grep -q '\[todo\] Homebrew' <<<"$(echo n | checklist)" || fail "checklist: no was ignored"
grep -q '\[todo\] Homebrew' <<<"$(echo y | checklist --dry-run)" || fail "checklist: dry run"
grep -q '\[todo\] Homebrew' <<<"$(echo y | NO_DOWNLOAD=1 checklist)" || fail "checklist: failed download"
[ ! -e "$tmp/brewbin/brew" ] || fail "checklist installed Homebrew without a yes"
grep -q '\[ok\]   Homebrew' <<<"$(echo y | checklist)" || fail "checklist: Homebrew not picked up"
[ ! -e "$HOME/.local/state/dotbrew/checklist-passed" ] || fail "checklist passed without its questions"
echo "ok"
