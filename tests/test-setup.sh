#!/bin/bash
# Runs the dotfiles step in a throwaway HOME: links, backups, idempotence.
# Then the checklist gate, and the other steps against stubs. Nothing here may
# reach the real Homebrew.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
HOME=$(cd "$(mktemp -d)" && pwd -P)
export HOME
trap 'rm -rf "$HOME"' EXIT
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
snapshot() { (cd "$HOME" && find . | sort && cat .zshrc .ssh/config) | shasum; }

# A stub brew: Rex came from brew, 1Password from IT, the rest are missing.
# "install" logs the package and adds a stand-in for it, or fails for those in
# BREW_FAILS.
export BREW_LOG="$HOME/brew.log" BREW_CALLS="$HOME/brew-calls.log" STUB_PREFIX="$HOME/brew"
mkdir -p "$HOME/bin" "$HOME/bare" "$STUB_PREFIX"
cat >"$HOME/bin/brew" <<'EOF'
#!/bin/bash
stub() { mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" >"$1" && chmod +x "$1"; }
case "$1 ${2:-}" in
  "list --cask") echo rex-app ;;
  "bundle install") echo "brew $*"; echo "skip:$HOMEBREW_BUNDLE_CASK_SKIP" ;;
  "--prefix ") echo "$STUB_PREFIX" ;;
  "install "*)
    kind=$2
    shift 2
    echo "$kind $*" >>"$BREW_CALLS"
    for pkg in "$@"; do
      echo "$kind $pkg" >>"$BREW_LOG"
      case " ${BREW_FAILS:-} " in *" $pkg "* | *" all "*) exit 1 ;; esac
      case $pkg in
        zimfw) stub "$STUB_PREFIX/opt/zimfw/share/zimfw.zsh" '[[ -z $ZIM_FAILS ]] && mkdir -p $ZIM_HOME && print -r -- "$* $ZIM_CONFIG_FILE" >$ZIM_HOME/init.zsh' ;;
        zsh-*) stub "$STUB_PREFIX/share/$pkg/$pkg.zsh" '' ;;
        powerlevel10k) stub "$STUB_PREFIX/share/$pkg/$pkg.zsh-theme" '' ;;
        pam-reattach) stub "$STUB_PREFIX/lib/pam/pam_reattach.so" '' ;;
        git-delta) stub "$(dirname "$0")/delta" '#!/bin/bash' ;;
        yazi) stub "$(dirname "$0")/ya" '#!/bin/bash' ;;
        claude-code) stub "$(dirname "$0")/claude" '#!/bin/bash' ;;
        *) stub "$(dirname "$0")/$pkg" '#!/bin/bash' ;;
      esac
    done
    ;;
esac
EOF
chmod +x "$HOME/bin/brew"
cp "$HOME/bin/brew" "$HOME/bare/brew"
system=/usr/bin:/bin:/usr/sbin:/sbin
export PATH="$HOME/bin:$system"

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

[ ! -e "$BREW_LOG" ] || fail "dry run installed something"

# dotfiles also installs what dotbrew.zsh and the git config use (in one batch), and the zimfw modules.
: >"$BREW_CALLS"
/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ "$(wc -l <"$BREW_CALLS" | tr -d ' ')" = 1 ] || fail "dotfiles did not batch shell tool installs: $(cat "$BREW_CALLS")"
for pkg in direnv eza fnm fzf git-delta git-lfs vivid zoxide zsh-autosuggestions zsh-history-substring-search \
  zsh-syntax-highlighting powerlevel10k zimfw; do
  grep -qx -e "--formula $pkg" "$BREW_LOG" || fail "dotfiles did not install $pkg"
done
[ -x "$HOME/.local/bin/browse" ] || fail "standalone browse script not linked/executable"
[ "$(cat "$HOME/.local/share/zim/init.zsh")" = "init -q $HOME/.config/zsh/zimrc" ] || fail "zimfw modules not set up"
[ "$(readlink "$HOME/.config/git/config")" = "$repo/home/.config/git/config" ] || fail "not linked"
[ "$(cat "$HOME"/.local/state/dotbrew/backup/*/.config/git/config)" = old ] || fail "no backup"
grep -q dotbrew.zsh <<<"$(head -1 "$HOME/.zshrc")" || fail "zshrc hook is not first"
grep -q FROM_IT "$HOME/.zshrc" || fail "zshrc content lost"
[ "$(ssh -F "$HOME/.ssh/config" -G work | awk '$1 == "user" {print $2}')" = someone ] || fail "ssh override lost"

first=$(snapshot)
rm "$BREW_LOG"
touch "$BREW_LOG"
/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ ! -s "$BREW_LOG" ] || fail "second run installed again: $(cat "$BREW_LOG")"
[ "$first" = "$(snapshot)" ] || fail "second run changed files"

# The aliases and zimfw's init.zsh (here a call to "init") load, and lg follows lazygit to the folder it quit in.
# shellcheck disable=SC2016 # for the stub to expand
printf '#!/bin/bash\nprintf %%s "$HOME/apps" >"$LAZYGIT_NEW_DIR_FILE"\n' >"$HOME/bin/lazygit"
chmod +x "$HOME/bin/lazygit"
mkdir -p "$HOME/apps"
# shellcheck disable=SC2016 # for zsh to expand
out=$(HOMEBREW_PREFIX="$STUB_PREFIX" zsh -fc 'init() { print "init.zsh loaded"; }; source "$HOME/.config/zsh/dotbrew.zsh"; alias; lg; pwd' 2>/dev/null)
for line in ls=eza "ll='eza -l'" "collect-garbage='brew cleanup --prune=all'" "init.zsh loaded" "$HOME/apps"; do
  grep -qxF "$line" <<<"$out" || fail "zsh setup lacks: $line"
done

# A shell without zimfw or its modules says so once, with the fix.
# shellcheck disable=SC2016 # for zsh to expand
zsh_start() { HOMEBREW_PREFIX=$1 zsh -fc 'source "$HOME/.config/zsh/dotbrew.zsh"' 2>&1 | grep '^dotbrew:' || true; }
fix="so the G* git aliases are off. Fix: $repo/setup.sh dotfiles"
[ -z "$(zsh_start "$STUB_PREFIX")" ] || fail "zimfw warning although it is set up"
[ "$(zsh_start "$HOME/none")" = "dotbrew: zimfw is not installed, $fix" ] || fail "no warning without zimfw"
mv "$HOME/.local/share/zim" "$HOME/zim-aside"
[ "$(ZIM_FAILS=1 zsh_start "$STUB_PREFIX")" = "dotbrew: zimfw modules are missing, $fix" ] || fail "no warning without the zimfw modules"
[ -z "$(zsh_start "$STUB_PREFIX")" ] || fail "zimfw warning although the shell built init.zsh"
[ -e "$HOME/.local/share/zim/init.zsh" ] || fail "the shell did not build init.zsh"

# Both happen before p10k's instant prompt, because they may print.
unset XDG_CACHE_HOME
mkdir -p "$HOME/.cache"
prompt="$HOME/.cache/p10k-instant-prompt-$(id -un).zsh"
# shellcheck disable=SC2016 # for zsh to expand
echo 'print -r -- "dotbrew: prompt, init.zsh $([[ -e $ZIM_HOME/init.zsh ]] && print built || print missing)"' >"$prompt"
[ "$(zsh_start "$HOME/none")" = "dotbrew: zimfw is not installed, $fix
dotbrew: prompt, init.zsh built" ] || fail "zimfw warning after the instant prompt"
rm "$HOME/.local/share/zim/init.zsh"
[ "$(zsh_start "$STUB_PREFIX")" = "dotbrew: prompt, init.zsh built" ] || fail "init.zsh built after the instant prompt"
rm "$prompt"

touch "$HOME/.gitconfig"
git config --global user.name test
grep -q "name = test" "$repo/home/.config/git/config" && fail "git config --global wrote into the repo"

# A failed zimfw download is reported and tried again.
rm -r "$HOME/.local/share/zim"
out=$(ZIM_FAILS=1 /bin/bash "$repo/setup.sh" dotfiles 2>&1) && fail "failed zimfw download not reported"
grep -q 'zimfw modules did not download' <<<"$out" || fail "no zimfw warning: $out"
/bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ -e "$HOME/.local/share/zim/init.zsh" ] || fail "zimfw download not tried again"

mkdir -p "$HOME/apps/Rex.app" "$HOME/apps/1Password.app"
out=$(APPS_DIR="$HOME/apps" /bin/bash "$repo/setup.sh" brew)
grep -qE '^skip: *1password *$' <<<"$out" || fail "wrong casks skipped: $out"
grep -q '^brew bundle install --no-upgrade ' <<<"$out" || fail "brew step would upgrade"

# upgrade: allows upgrades, still skips IT's apps, updates each plugin.
printf '#!/bin/bash\necho "claude $*"\n' >"$HOME/bin/claude"
chmod +x "$HOME/bin/claude"
out=$(APPS_DIR="$HOME/apps" /bin/bash "$repo/setup.sh" upgrade)
grep -q '^brew bundle install --file ' <<<"$out" || fail "upgrade did not run brew bundle"
grep -q -e '--no-upgrade' <<<"$out" && fail "upgrade passed --no-upgrade"
grep -qE '^skip: *1password *$' <<<"$out" || fail "upgrade would touch IT's apps: $out"
grep -qx 'claude plugin marketplace update nng-kit' <<<"$out" || fail "nng-kit not refreshed"
for plugin in lifecycle relay next-steps; do
  grep -qx "claude plugin update $plugin@nng-kit" <<<"$out" || fail "$plugin not updated"
done

# A dry run on a bare Mac (no tools yet) previews every step without warnings,
# and leaves out the opt-in upgrade.
out=$(PATH="$HOME/bare:$system" STUB_PREFIX="$HOME/none" /bin/bash "$repo/setup.sh" --dry-run 2>&1) ||
  fail "dry run on a bare Mac: $out"
grep -q '^==> gitlab' <<<"$out" || fail "plain run did not reach the last step"
grep -q '^==> upgrade' <<<"$out" && fail "plain run includes upgrade"
grep -q 'brew install' <<<"$out" && fail "previews an install that the brew step covers"
out=$(PATH="$HOME/bare:$system" /bin/bash "$repo/setup.sh" --dry-run claude gitlab 2>&1) || fail "dry run of claude and gitlab: $out"
grep -q 'would run: brew install --formula glab' <<<"$out" || fail "dry run hides the glab install: $out"
grep -q 'would run: brew install --cask claude-code' <<<"$out" || fail "dry run hides an install: $out"

# Steps run on their own install the tool they need, or warn and move on.
: >"$BREW_LOG"
bare() { PATH="$HOME/bare:$system" /bin/bash "$repo/setup.sh" "$@" 2>&1 </dev/null; }
out=$(BREW_FAILS=all bare runtimes claude openwith gitlab) && fail "failed installs not reported"
for pkg in fnm uv yazi claude-code duti glab; do
  grep -q "warning: $pkg is missing and could not be installed" <<<"$out" || fail "no warning for $pkg: $out"
done
: >"$BREW_LOG"
out=$(bare runtimes claude openwith gitlab) || fail "steps did not install their tools: $out"
[ "$(sort "$BREW_LOG" | tr '\n' ,)" = "--cask claude-code,--formula duti,--formula fnm,--formula glab,--formula uv,--formula yazi," ] ||
  fail "wrong installs: $(cat "$BREW_LOG")"

# Removing a package's line from the Brewfile opts out of installing it.
mkdir -p "$HOME/optout" "$HOME/optout-bin"
cp -R "$repo/setup.sh" "$repo/home" "$repo/config" "$HOME/optout/"
grep -vE '^(brew "glab"|cask "claude-code")' "$repo/Brewfile" >"$HOME/optout/Brewfile"
cp "$HOME/bare/brew" "$HOME/optout-bin/brew"
: >"$BREW_LOG"
# Leaving zimfw out of the Brewfile also turns its warning off.
mkdir -p "$HOME/quiet/home/.config/zsh"
cp "$repo/home/.config/zsh/dotbrew.zsh" "$HOME/quiet/home/.config/zsh/"
echo '# brew "zimfw"' >"$HOME/quiet/Brewfile"
# shellcheck disable=SC2016 # for zsh to expand
out=$(HOMEBREW_PREFIX="$HOME/none" zsh -fc 'source "$HOME/quiet/home/.config/zsh/dotbrew.zsh"' 2>&1) || true
grep -q '^dotbrew:' <<<"$out" && fail "zimfw warning after opting out"
optout() { PATH="$HOME/optout-bin:$system" /bin/bash "$HOME/optout/setup.sh" "$@" claude gitlab 2>&1 </dev/null; }
out=$(optout) || fail "opted-out packages count as a failure: $out"
grep -q 'warning:' <<<"$out" && fail "warns about an opted-out package: $out"
for pkg in glab claude-code; do
  grep -q "$pkg is not in the Brewfile; skipping" <<<"$out" || fail "no skip line for $pkg: $out"
done
[ ! -s "$BREW_LOG" ] || fail "installed an opted-out package: $(cat "$BREW_LOG")"
out=$(optout --dry-run) || fail "dry run with opted-out packages: $out"
grep -q 'brew install' <<<"$out" && fail "previews an opted-out install: $out"

# touchid: a stub sudo that only writes the stand-in for sudo_local.
export DOTBREW_SUDO_LOCAL="$HOME/sudo_local"
cat >"$HOME/bin/sudo" <<'EOF'
#!/bin/bash
[ "${!#}" = "$DOTBREW_SUDO_LOCAL" ] || exit 0
src=$(($# - 1))
cat "${!src}" >"$DOTBREW_SUDO_LOCAL"
EOF
chmod +x "$HOME/bin/sudo"
touchid() { /bin/bash "$repo/setup.sh" touchid 2>&1; }
tid="auth sufficient pam_tid.so"
BREW_FAILS=pam-reattach touchid >/dev/null && fail "touchid: missing pam-reattach not reported"
[ "$(cat "$DOTBREW_SUDO_LOCAL")" = "$tid" ] || fail "touchid: not on without pam-reattach"
BREW_FAILS=pam-reattach touchid >/dev/null && fail "touchid: second failure not reported"
[ "$(cat "$DOTBREW_SUDO_LOCAL")" = "$tid" ] || fail "touchid: changed without pam-reattach"
touchid >/dev/null || fail "touchid: repair failed"
grep -qE '^auth optional (/usr/local/lib/pam|/Library/Security/dotbrew)/pam_reattach\.so$' "$DOTBREW_SUDO_LOCAL" ||
  fail "touchid: pam-reattach not added: $(cat "$DOTBREW_SUDO_LOCAL")"
grep -qx "$tid" "$DOTBREW_SUDO_LOCAL" || fail "touchid: pam_tid missing"
grep -q 'already on' <<<"$(touchid)" || fail "touchid: repaired again"
printf '# from IT\n%s\n' "$tid" >"$DOTBREW_SUDO_LOCAL"
grep -q 'leaving it alone' <<<"$(touchid)" || fail "touchid: no notice for a file from IT"
[ "$(cat "$DOTBREW_SUDO_LOCAL")" = "# from IT
$tid" ] || fail "touchid: changed a file from IT"
rm "$DOTBREW_SUDO_LOCAL"
touchid >/dev/null
grep -qE '^auth optional (/usr/local/lib/pam|/Library/Security/dotbrew)/pam_reattach\.so$' "$DOTBREW_SUDO_LOCAL" ||
  fail "touchid: fresh setup"

# Unsafe (non-root) DOTBREW_PAM_MODULE directory is refused; falls back to pam_tid only.
rm "$DOTBREW_SUDO_LOCAL"
mkdir -p "$HOME/unsafe-pam"
out=$(DOTBREW_PAM_MODULE="$HOME/unsafe-pam/pam_reattach.so" touchid) && fail "touchid: accepted non-root pam dir"
grep -q 'no root-owned directory' <<<"$out" || fail "touchid: unclear unsafe dir warning: $out"
[ "$(cat "$DOTBREW_SUDO_LOCAL")" = "$tid" ] || fail "touchid: wrote unsafe pam_reattach path"

# Symlinked sudo_local is left alone.
rm "$DOTBREW_SUDO_LOCAL"
ln -s "$HOME/nowhere" "$DOTBREW_SUDO_LOCAL"
out=$(touchid) && fail "touchid: did not warn on symlinked sudo_local"
grep -q 'is a symlink' <<<"$out" || fail "touchid: unclear symlink warning: $out"
rm -f "$DOTBREW_SUDO_LOCAL"

printf '#!/bin/bash\necho "duti $*"\n' >"$HOME/bin/duti"
chmod +x "$HOME/bin/duti"
out=$(/bin/bash "$repo/setup.sh" openwith)
grep -qx 'duti -s app.cyan.markedit .md all' <<<"$out" || fail "Markdown app not set"
grep -qx 'duti -s com.coteditor.CotEditor .py all' <<<"$out" || fail "code app not set"

# rex: sets only what is unset, with the right types, using a single defaults export.
cat >"$HOME/bin/defaults" <<'EOF'
#!/bin/bash
case "$1" in
  export)
    cat <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Workspace.darkThemeID</key>
	<string>my-own-theme</string>
</dict>
</plist>
PLIST
    ;;
  read)
    echo "unexpected-defaults-read $*" >&2
    exit 1
    ;;
  *) echo "defaults $*" ;;
esac
EOF
chmod +x "$HOME/bin/defaults"
out=$(/bin/bash "$repo/setup.sh" rex 2>&1)
grep -q 'unexpected-defaults-read' <<<"$out" && fail "step_rex fell back to per-key defaults read: $out"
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
gitlab() { /bin/bash "$repo/setup.sh" gitlab 2>&1; }
out=$(echo n | gitlab) || fail "gitlab: skipping counts as a failure"
grep -q 'glab login' <<<"$out" && fail "gitlab: signed in without a yes"
out=$(gitlab </dev/null) || fail "gitlab: no answer counts as a failure"
grep -q 'glab login' <<<"$out" && fail "gitlab: no answer taken as yes"
grep -qx 'glab login' <<<"$(echo y | gitlab)" || fail "gitlab: yes was ignored"
grep -q 'did not finish' <<<"$(echo y | LOGIN_FAILS=1 gitlab)" || fail "gitlab: failed sign-in not reported"
grep -q 'already signed in' <<<"$(echo y | SIGNED_IN=1 gitlab)" || fail "gitlab: asked again"

# --skip-auth: no GitLab sign-in, no Claude account needed, but IT's permission is.
out=$(echo y | /bin/bash "$repo/setup.sh" --skip-auth gitlab 2>&1) || fail "skip-auth: counts as a failure"
grep -q 'glab login' <<<"$out" && fail "skip-auth: signed in to GitLab"
grep -q 'sign-in skipped' <<<"$out" || fail "skip-auth: no notice: $out"
out=$(/bin/bash "$repo/setup.sh" --dry-run --skip-auth checklist 2>&1) || true
grep -q 'IT allows Claude Code on work code?' <<<"$out" || fail "skip-auth: dropped the permission question"
grep -q 'which account' <<<"$out" && fail "skip-auth: still asks for the Claude account"
out=$(/bin/bash "$repo/setup.sh" --dry-run --skip-auth 2>&1) || fail "skip-auth: dry run: $out"
grep -q "to sign in, then" <<<"$out" && fail "skip-auth: Claude sign-in still listed as to do"

/bin/bash "$repo/setup.sh" nope >/dev/null 2>&1 && fail "unknown step accepted"
/bin/bash "$repo/setup.sh" '*' >/dev/null 2>&1 && fail "glob step accepted"
/bin/bash "$repo/setup.sh" 'brew dotfiles' >/dev/null 2>&1 && fail "space-joined step accepted"

# Symlinked ~/.zshrc and ~/.ssh/config: backed up and replaced without mutating targets.
sym_home="$HOME/sym-home"
mkdir -p "$sym_home/.local/state/dotbrew" "$sym_home/.ssh" "$sym_home/ext"
touch "$sym_home/.local/state/dotbrew/checklist-passed"
printf 'keep-zshrc\n' >"$sym_home/ext/zshrc"
printf 'Host ext\n  User extuser\n' >"$sym_home/ext/ssh_config"
ln -s "$sym_home/ext/zshrc" "$sym_home/.zshrc"
ln -s "$sym_home/ext/ssh_config" "$sym_home/.ssh/config"
HOME="$sym_home" /bin/bash "$repo/setup.sh" dotfiles >/dev/null
[ ! -L "$sym_home/.zshrc" ] || fail "zshrc remained a symlink"
[ ! -L "$sym_home/.ssh/config" ] || fail "ssh config remained a symlink"
[ "$(cat "$sym_home/ext/zshrc")" = keep-zshrc ] || fail "mutated external zshrc symlink target"
[ "$(cat "$sym_home/ext/ssh_config")" = $'Host ext\n  User extuser' ] || fail "mutated external ssh config symlink target"
grep -q 'keep-zshrc' "$sym_home/.zshrc" || fail "lost content when detaching zshrc symlink"
grep -q 'Include ~/.ssh/dotbrew.conf' "$sym_home/.ssh/config" || fail "did not add dotbrew.conf include"
[ "$(/usr/bin/stat -f '%Lp' "$sym_home/.ssh")" = 700 ] || fail ".ssh mode is not 700"
[ "$(/usr/bin/stat -f '%Lp' "$sym_home/.ssh/config")" = 600 ] || fail ".ssh/config mode is not 600"

# Symlinked parent directory is refused instead of linking through it.
mkdir -p "$sym_home/ext-nvim"
rm -rf "$sym_home/.config/nvim"
ln -s "$sym_home/ext-nvim" "$sym_home/.config/nvim"
out=$(HOME="$sym_home" /bin/bash "$repo/setup.sh" dotfiles 2>&1) && fail "linked through symlinked parent dir"
grep -q 'refusing to link through symlinked directory' <<<"$out" || fail "no symlinked parent warning: $out"
[ ! -e "$sym_home/ext-nvim/init.lua" ] || fail "wrote inside symlinked parent dir"

# dotbrew.zsh without zsh-history-substring-search must not bind missing widgets.
# shellcheck disable=SC2016 # for zsh to expand
bound=$(HOMEBREW_PREFIX="$HOME/none" zsh -fc 'source "$HOME/.config/zsh/dotbrew.zsh"; bindkey "^[[A"' 2>/dev/null || true)
grep -q 'history-substring-search-up' <<<"$bound" && fail "bound missing history-substring-search widget"

# rexdev: rejects leading-dash branch names and works under nounset.
# shellcheck disable=SC2016 # for zsh to expand
out=$(zsh -fc 'setopt nounset; source "$HOME/.config/zsh/rexdev.zsh"; rexdev --help' 2>&1) || fail "rexdev --help failed under nounset: $out"
grep -q 'usage: rexdev' <<<"$out" || fail "rexdev --help missing usage: $out"
printf '#!/bin/bash\n' >"$HOME/bin/rex"
chmod +x "$HOME/bin/rex"
# shellcheck disable=SC2016 # for zsh to expand
out=$(REX_BLOCK=b1 zsh -fc 'source "$HOME/.config/zsh/rexdev.zsh"; rexdev -w --help' 2>&1) && fail "rexdev accepted --help as branch name"
grep -q 'invalid branch name' <<<"$out" || fail "rexdev unclear invalid branch error: $out"

# dotbrew.zsh caches static tool init outputs and auto-invalidates on binary upgrade.
cache_home="$HOME/zsh-cache"
tool_v1="$HOME/tool-v1"
tool_v2="$HOME/tool-v2"
cache_bin="$HOME/cache-bin"
mkdir -p "$tool_v1" "$tool_v2" "$cache_bin"
cat >"$tool_v1/zoxide" <<'EOF'
#!/bin/bash
echo "v1" >>"$CACHE_CALLS"
echo 'ZOXIDE_VER=1'
EOF
cat >"$tool_v2/zoxide" <<'EOF'
#!/bin/bash
echo "v2" >>"$CACHE_CALLS"
echo 'ZOXIDE_VER=2'
EOF
chmod +x "$tool_v1/zoxide" "$tool_v2/zoxide"
ln -s "$tool_v1/zoxide" "$cache_bin/zoxide"
export CACHE_CALLS="$HOME/cache-calls.log"
: >"$CACHE_CALLS"
# First start populates cache; second start reuses it without calling zoxide again.
# shellcheck disable=SC2016 # for zsh to expand
out1=$(XDG_CACHE_HOME="$cache_home" HOMEBREW_PREFIX="$STUB_PREFIX" PATH="$cache_bin:$system" \
  zsh -fc 'source "$HOME/.config/zsh/dotbrew.zsh"; print "v=$ZOXIDE_VER"' 2>/dev/null)
# shellcheck disable=SC2016 # for zsh to expand
out2=$(XDG_CACHE_HOME="$cache_home" HOMEBREW_PREFIX="$STUB_PREFIX" PATH="$cache_bin:$system" \
  zsh -fc 'source "$HOME/.config/zsh/dotbrew.zsh"; print "v=$ZOXIDE_VER"' 2>/dev/null)
[ "$out1" = "v=1" ] && [ "$out2" = "v=1" ] || fail "cached zoxide init failed: $out1 / $out2"
[ "$(wc -l <"$CACHE_CALLS" | tr -d ' ')" = 1 ] || fail "zoxide init ran twice instead of using cache: $(cat "$CACHE_CALLS")"
[ "$(/usr/bin/stat -f '%Lp' "$cache_home/dotbrew")" = 700 ] || fail "dotbrew cache dir mode is not 700"
# Upgrading the symlink target invalidates cache even with an older mtime.
touch -t 202001010000 "$tool_v2/zoxide"
ln -sf "$tool_v2/zoxide" "$cache_bin/zoxide"
# shellcheck disable=SC2016 # for zsh to expand
out3=$(XDG_CACHE_HOME="$cache_home" HOMEBREW_PREFIX="$STUB_PREFIX" PATH="$cache_bin:$system" \
  zsh -fc 'source "$HOME/.config/zsh/dotbrew.zsh"; print "v=$ZOXIDE_VER"' 2>/dev/null)
[ "$out3" = "v=2" ] || fail "cache did not invalidate on binary path change: $out3"

echo "ok"
