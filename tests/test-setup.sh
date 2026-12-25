#!/bin/bash
# Runs the dotfiles step in a throwaway HOME: links, backups, idempotence.
# Then the checklist gate, and the brew and openwith steps against stubs.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
HOME=$(cd "$(mktemp -d)" && pwd -P)
export HOME
trap 'rm -rf "$HOME"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
snapshot() { (cd "$HOME" && find . | sort && cat .zshrc .ssh/config) | shasum; }

mkdir -p "$HOME/.config/git" "$HOME/.ssh"
echo 'export FROM_IT=1' >"$HOME/.zshrc"
echo 'old' >"$HOME/.config/git/config"
printf 'Host work\n  User someone\n' >"$HOME/.ssh/config"

# Nothing runs until the checklist has passed.
gated=$(snapshot)
/bin/bash "$repo/setup.sh" dotfiles </dev/null >/dev/null 2>&1 && fail "ran without the checklist"
[ "$gated" = "$(snapshot)" ] || fail "changed files before the checklist passed"
mkdir -p "$HOME/.local/state/dotbrew"
touch "$HOME/.local/state/dotbrew/checklist-passed"

before=$(snapshot)
/bin/bash "$repo/setup.sh" --dry-run dotfiles identity macos >/dev/null
[ "$before" = "$(snapshot)" ] || fail "dry run changed files"

/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ "$(readlink "$HOME/.config/git/config")" = "$repo/home/.config/git/config" ] || fail "not linked"
[ "$(cat "$HOME"/.local/state/dotbrew/backup/*/.config/git/config)" = old ] || fail "no backup"
head -1 "$HOME/.zshrc" | grep -q dotbrew.zsh || fail "zshrc hook is not first"
grep -q FROM_IT "$HOME/.zshrc" || fail "zshrc content lost"
[ "$(ssh -F "$HOME/.ssh/config" -G work | awk '$1 == "user" {print $2}')" = someone ] || fail "ssh override lost"

first=$(snapshot)
/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ "$first" = "$(snapshot)" ] || fail "second run changed files"

touch "$HOME/.gitconfig"
git config --global user.name test
git -C "$repo" diff --quiet -- home || fail "git config --global wrote into the repo"
# A stub brew: Rex came from brew, 1Password from IT, the rest are missing.
mkdir -p "$HOME/bin" "$HOME/apps/Rex.app" "$HOME/apps/1Password.app"
cat >"$HOME/bin/brew" <<'EOF'
#!/bin/bash
case "$1 ${2:-}" in
  "list --cask") echo rex-app ;;
  "bundle install") echo "skip:$HOMEBREW_BUNDLE_CASK_SKIP" ;;
esac
EOF
chmod +x "$HOME/bin/brew"
out=$(PATH="$HOME/bin:$PATH" APPS_DIR="$HOME/apps" /bin/bash "$repo/setup.sh" brew)
printf '%s\n' "$out" | grep -qE '^skip: *1password *$' || fail "wrong casks skipped: $out"

printf '#!/bin/bash\necho "duti $*"\n' >"$HOME/bin/duti"
chmod +x "$HOME/bin/duti"
out=$(PATH="$HOME/bin:$PATH" /bin/bash "$repo/setup.sh" openwith)
printf '%s\n' "$out" | grep -qx 'duti -s app.cyan.markedit .md all' || fail "Markdown app not set"
printf '%s\n' "$out" | grep -qx 'duti -s com.coteditor.CotEditor .py all' || fail "code app not set"

/bin/bash "$repo/setup.sh" nope >/dev/null 2>&1 && fail "unknown step accepted"
echo "ok"
