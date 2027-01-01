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
git init -q -b main "$DOTBREW_URL"

release v1
grep -qx 'v1 args:--dry-run brew' <<<"$(install --dry-run brew)" || fail "fresh install"
release v2
grep -qx 'v2 args:' <<<"$(install)" || fail "existing clone not updated"

# A dry run leaves an existing clone alone but still starts setup.sh.
release v3
head=$(git -C "$clone" rev-parse HEAD)
for flag in --dry-run -n; do
  out=$(install "$flag" brew)
  grep -qx "v2 args:$flag brew" <<<"$out" || fail "$flag: setup did not start: $out"
  grep -q 'was not updated' <<<"$out" || fail "$flag: no notice"
  [ "$(git -C "$clone" rev-parse HEAD)" = "$head" ] || fail "$flag updated the clone"
done

# The same repo, spelled with or without .git or a slash, or over SSH.
origin() { git -C "$clone" remote set-url origin "$1"; }
origin "$DOTBREW_URL.git/"
grep -qx 'v2 args:-n' <<<"$(install -n)" || fail "origin differing by .git refused"
for url in git@github.com:o/r git@github.com:o/r.git https://github.com/o/r; do
  origin "$url"
  out=$(DOTBREW_URL=https://github.com/o/r.git install -n) || fail "refused $url: $out"
done
for url in git@example.com:o/r ssh://git@github.com/o/r https://github.com/o/r2; do
  origin "$url"
  out=$(DOTBREW_URL=https://github.com/o/r.git install -n) && fail "accepted $url"
done
origin "$DOTBREW_URL"

# Another branch may be someone else's code: neither update nor run it.
git -C "$clone" switch -qc other
out=$(install) && fail "ran a clone on another branch"
grep -q 'not on main' <<<"$out" || fail "unclear branch error: $out"
grep -q 'args:' <<<"$out" && fail "ran setup.sh from another branch"
out=$(install --dry-run) && fail "dry run ran a clone on another branch"
git -C "$clone" switch -q --detach
out=$(install) && fail "ran a detached clone"
grep -q 'not on main' <<<"$out" || fail "unclear detached error: $out"
git -C "$clone" switch -q main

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

# A non-git subfolder inside a parent git repo must also be rejected.
parent_repo="$tmp/parent-repo"
git init -q -b main "$parent_repo"
git -C "$parent_repo" remote add origin "$DOTBREW_URL"
mkdir -p "$parent_repo/sub"
out=$(DOTBREW_DIR="$parent_repo/sub" install) && fail "accepted subfolder of another git repo"
grep -q 'not a clone' <<<"$out" || fail "unclear subfolder error: $out"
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
case "\$*" in
  shellenv) echo 'export PATH="$tmp/brewbin:\$PATH"' ;;
  "install --cask 1password") [ -z "\${NO_1PASSWORD:-}" ] && mkdir -p "$tmp/apps/1Password.app" ;;
esac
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
export APPS_DIR="$tmp/apps"
checklist() { /bin/bash "$repo/setup.sh" "$@" checklist 2>&1 || true; }
grep -q '\[todo\] Homebrew' <<<"$(echo n | checklist)" || fail "checklist: no was ignored"
grep -q '\[todo\] Homebrew' <<<"$(echo y | checklist --dry-run)" || fail "checklist: dry run"
grep -q '\[todo\] Homebrew' <<<"$(echo y | NO_DOWNLOAD=1 checklist)" || fail "checklist: failed download"
[ ! -e "$tmp/brewbin/brew" ] || fail "checklist installed Homebrew without a yes"
grep -q '\[ok\]   Homebrew' <<<"$(echo y | checklist)" || fail "checklist: Homebrew not picked up"

# With Homebrew there, the checklist offers 1Password too.
app="$APPS_DIR/1Password.app"
grep -q '\[todo\] 1Password app' <<<"$(echo n | checklist)" || fail "1Password: no was ignored"
grep -q 'Install 1Password' <<<"$(echo y | checklist --dry-run)" && fail "1Password: offered in a dry run"
grep -q '1Password install failed' <<<"$(echo y | NO_1PASSWORD=1 checklist)" || fail "1Password: failure not reported"
[ ! -e "$app" ] || fail "1Password installed without a yes"
printf '#!/bin/bash\necho "open $*"\n' >"$tmp/bare/open"
chmod +x "$tmp/bare/open"
out=$(printf 'y\nn\n\n' | checklist)
grep -q '\[ok\]   1Password app' <<<"$out" || fail "1Password: not picked up"
grep -q '^open ' <<<"$out" && fail "1Password: opened without a yes"
rm -r "$app"
grep -qF "open $app" <<<"$(printf 'y\ny\n\n' | checklist)" || fail "1Password: not opened after a yes"
grep -q '1Password is missing' <<<"$(checklist </dev/null)" && fail "1Password: offered when installed"
[ ! -e "$HOME/.local/state/dotbrew/checklist-passed" ] || fail "checklist passed without its questions"
echo "ok"
