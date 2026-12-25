#!/bin/bash
# Runs the dotfiles step in a throwaway HOME: links, backups, idempotence.
# Then the checklist gate, and the brew, upgrade and openwith
# steps against stubs.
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
grep -q dotbrew.zsh <<<"$(head -1 "$HOME/.zshrc")" || fail "zshrc hook is not first"
grep -q FROM_IT "$HOME/.zshrc" || fail "zshrc content lost"
[ "$(ssh -F "$HOME/.ssh/config" -G work | awk '$1 == "user" {print $2}')" = someone ] || fail "ssh override lost"

first=$(snapshot)
/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ "$first" = "$(snapshot)" ] || fail "second run changed files"

touch "$HOME/.gitconfig"
git config --global user.name test
grep -q "name = test" "$repo/home/.config/git/config" && fail "git config --global wrote into the repo"
# A stub brew: Rex came from brew, 1Password from IT, the rest are missing.
mkdir -p "$HOME/bin" "$HOME/apps/Rex.app" "$HOME/apps/1Password.app"
cat >"$HOME/bin/brew" <<'EOF'
#!/bin/bash
case "$1 ${2:-}" in
  "list --cask") echo rex-app ;;
  "bundle install") echo "brew $*"; echo "skip:$HOMEBREW_BUNDLE_CASK_SKIP" ;;
esac
EOF
chmod +x "$HOME/bin/brew"
out=$(PATH="$HOME/bin:$PATH" APPS_DIR="$HOME/apps" /bin/bash "$repo/setup.sh" brew)
grep -qE '^skip: *1password *$' <<<"$out" || fail "wrong casks skipped: $out"
grep -q '^brew bundle install --no-upgrade ' <<<"$out" || fail "brew step would upgrade"

# upgrade: allows upgrades, still skips IT's apps, updates each plugin.
printf '#!/bin/bash\necho "claude $*"\n' >"$HOME/bin/claude"
chmod +x "$HOME/bin/claude"
out=$(PATH="$HOME/bin:$PATH" APPS_DIR="$HOME/apps" /bin/bash "$repo/setup.sh" upgrade)
grep -q '^brew bundle install --file ' <<<"$out" || fail "upgrade did not run brew bundle"
grep -q -e '--no-upgrade' <<<"$out" && fail "upgrade passed --no-upgrade"
grep -qE '^skip: *1password *$' <<<"$out" || fail "upgrade would touch IT's apps: $out"
grep -qx 'claude plugin marketplace update nng-kit' <<<"$out" || fail "nng-kit not refreshed"
for plugin in lifecycle relay next-steps; do
  grep -qx "claude plugin update $plugin@nng-kit" <<<"$out" || fail "$plugin not updated"
done

# A dry run on a bare Mac (no tools yet) previews every step without warnings,
# and leaves out the opt-in upgrade.
rm "$HOME/bin/claude"
out=$(PATH="$HOME/bin:/usr/bin:/bin:/usr/sbin:/sbin" /bin/bash "$repo/setup.sh" --dry-run 2>&1) ||
  fail "dry run on a bare Mac: $out"
grep -q '^==> gitlab' <<<"$out" || fail "plain run did not reach the last step"
grep -q '^==> upgrade' <<<"$out" && fail "plain run includes upgrade"

printf '#!/bin/bash\necho "duti $*"\n' >"$HOME/bin/duti"
chmod +x "$HOME/bin/duti"
out=$(PATH="$HOME/bin:$PATH" /bin/bash "$repo/setup.sh" openwith)
grep -qx 'duti -s app.cyan.markedit .md all' <<<"$out" || fail "Markdown app not set"
grep -qx 'duti -s com.coteditor.CotEditor .py all' <<<"$out" || fail "code app not set"

# rex: sets only what is unset, with the right types.
cat >"$HOME/bin/defaults" <<'EOF'
#!/bin/bash
case "$1 $3" in
  "read Workspace.darkThemeID") echo my-own-theme ;;
  read*) exit 1 ;;
  *) echo "defaults $*" ;;
esac
EOF
chmod +x "$HOME/bin/defaults"
out=$(PATH="$HOME/bin:$PATH" /bin/bash "$repo/setup.sh" rex)
grep -qx 'defaults write com.superlogical.rex Workspace.terminalFontName -string IoskeleyMonoTerm Nerd Font Mono' <<<"$out" || fail "Rex font not set"
grep -qx 'defaults write com.superlogical.rex Workspace.terminalFontPointSize -float 15' <<<"$out" || fail "Rex font size not set"
grep -q 'Workspace.darkThemeID' <<<"$out" && fail "overwrote a chosen Rex theme"
awk -F'\t' '!/^#/ && (NF != 3 || $2 !~ /^(string|bool|int|float)$/) {bad = 1} END {exit bad}' "$repo/config/rex-settings.tsv" || fail "malformed rex-settings.tsv"

# gitlab: optional. Signs in only after a yes, and not when already signed in.
cat >"$HOME/bin/glab" <<'EOF'
#!/bin/bash
case "$*" in
  "auth status") [ -n "${SIGNED_IN:-}" ] ;;
  "auth login") echo "glab login"; [ -z "${LOGIN_FAILS:-}" ] ;;
esac
EOF
chmod +x "$HOME/bin/glab"
gitlab() { PATH="$HOME/bin:$PATH" /bin/bash "$repo/setup.sh" gitlab 2>&1; }
out=$(echo n | gitlab) || fail "gitlab: skipping counts as a failure"
grep -q 'glab login' <<<"$out" && fail "gitlab: signed in without a yes"
out=$(gitlab </dev/null) || fail "gitlab: no answer counts as a failure"
grep -q 'glab login' <<<"$out" && fail "gitlab: no answer taken as yes"
grep -qx 'glab login' <<<"$(echo y | gitlab)" || fail "gitlab: yes was ignored"
grep -q 'did not finish' <<<"$(echo y | LOGIN_FAILS=1 gitlab)" || fail "gitlab: failed sign-in not reported"
grep -q 'already signed in' <<<"$(echo y | SIGNED_IN=1 gitlab)" || fail "gitlab: asked again"

/bin/bash "$repo/setup.sh" nope >/dev/null 2>&1 && fail "unknown step accepted"
echo "ok"
