#!/bin/bash
# Provision a Mac with Homebrew and plain config files (no Nix).
# Safe to re-run. Never uninstalls anything; replaced files are backed up.
# Runs on the stock macOS bash 3.2.
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
ALL_STEPS="identity brew dotfiles runtimes claude openwith rex macos touchid gitlab"
KIT_PLUGINS="lifecycle relay next-steps"
STATE="$HOME/.local/state/dotbrew"
BACKUP="$STATE/backup/$(date +%Y%m%d-%H%M%S)"
NODE_VERSION=24
PYTHON_VERSION=3.14
BREW_PATHS=${DOTBREW_BREW_PATHS:-/opt/homebrew/bin/brew /usr/local/bin/brew}
DRY_RUN=0
SKIP_AUTH=0
WARNINGS=0
TODO=0
BUNDLED=0

usage() {
  cat <<EOF
usage: ./setup.sh [--dry-run] [--skip-auth] [step...]
       ./setup.sh [--skip-auth] checklist

--skip-auth leaves the GitLab and Claude sign-ins for later: no GitLab
            question, and no need to know your Claude account yet.

checklist   what to do by hand first. Nothing else runs until it has passed
            once; run it by name to go through it again.

Steps (default: all, in this order):
  identity  ask for git name, email and signing key (saved in ~/.gitconfig)
  brew      install the Brewfile, skipping apps that are already installed
  dotfiles  link home/ into \$HOME and hook ~/.zshrc and ~/.ssh/config
  runtimes  Node $NODE_VERSION and Yarn (fnm, corepack), Python $PYTHON_VERSION (uv), yazi add-ons
  claude    nng-kit plugins for Claude Code
  openwith  open Markdown in MarkEdit and code files in CotEditor
  rex       Rex theme, font, tabs and other settings that are not set yet
  macos     Finder, Dock, keyboard, trackpad and screenshot preferences
  touchid   Touch ID for sudo (asks for your password)
  gitlab    offer to sign in to GitLab; optional, answer no to skip

Only when named:
  upgrade   update the Brewfile packages, yazi add-ons and nng-kit plugins

A step installs the tools it needs when they are missing, if the Brewfile
lists them.
EOF
}

say() { printf '\n==> %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() {
  printf '    warning: %s\n' "$*" >&2
  WARNINGS=$((WARNINGS + 1))
}
have() { command -v "$1" >/dev/null 2>&1; }

run() {
  if [ "$DRY_RUN" = 1 ]; then
    printf '    would run:'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

brew_prefix() { brew --prefix 2>/dev/null || echo /opt/homebrew; }

brewfile_kind() {
  awk -v pkg="\"$1\"" '
    $1 == "brew" && ($2 == pkg || index($2, pkg ",") == 1) { print "--formula"; found = 1; exit }
    $1 == "cask" && ($2 == pkg || index($2, pkg ",") == 1) { print "--cask"; found = 1; exit }
    END { exit !found }
  ' "$REPO/Brewfile"
}

# need <Brewfile package> test...: install the package when the test fails, but
# only if the Brewfile lists it; removing its line opts out.
# Fails when the test still fails after that, with a warning if it is listed.
need() {
  local pkg=$1 kind
  shift
  if "$@" >/dev/null 2>&1; then return 0; fi
  if ! kind=$(brewfile_kind "$pkg"); then
    info "$pkg is not in the Brewfile; skipping"
    return 1
  fi
  if [ "$DRY_RUN" = 1 ]; then
    # After the brew step's preview, count the package as installed.
    [ "$BUNDLED" = 1 ] || run brew install "$kind" "$pkg"
    return 0
  fi
  if ! have brew; then
    warn "$pkg is missing and Homebrew is not installed; fix that, then re-run"
    return 1
  fi
  info "$pkg is missing; installing it"
  if HOMEBREW_NO_AUTO_UPDATE=1 brew install "$kind" "$pkg" && "$@" >/dev/null 2>&1; then return 0; fi
  warn "$pkg is missing and could not be installed; fix that, then re-run"
  return 1
}

find_brew() {
  (
    set -f
    for b in $BREW_PATHS; do
      if [ -x "$b" ]; then
        printf '%s\n' "$b"
        exit 0
      fi
    done
    exit 1
  )
}

load_brew() {
  local b
  b=$(find_brew) || return 1
  eval "$("$b" shellenv)"
}

# check "label" "how to fix it" command...
check() {
  local label=$1 fix=$2
  shift 2
  if "$@" >/dev/null 2>&1; then
    info "[ok]   $label"
  else
    info "[todo] $label"
    info "       $fix"
    TODO=$((TODO + 1))
  fi
}

# ask_yes "question": anything but a yes, or no answer at all, is a no.
ask_yes() {
  local answer
  read -r -p "    [ask]  $1 [y/N] " answer || answer=
  case $answer in y | Y | yes | Yes | YES) return 0 ;; esac
  return 1
}

confirm() {
  if [ "$DRY_RUN" = 1 ]; then
    info "[ask]  $1"
    return 0
  fi
  ask_yes "$1" || TODO=$((TODO + 1))
}

is_admin() { grep -qE '(^| )admin( |$)' <<<"$(id -Gn)"; }
op_agent_on() {
  local rc=0
  SSH_AUTH_SOCK="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock" \
    ssh-add -l || rc=$?
  [ "$rc" = 0 ] || [ "$rc" = 1 ] # 0: keys loaded; 1: agent on without keys; 2: no agent
}

# Same offer as in install.sh, for a clone made by hand.
offer_brew() {
  local script
  info "Homebrew is missing. If your company provides its own, answer no and use that."
  ask_yes "Install Homebrew now with its official installer?" || return 0
  if script=$(curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 60 \
    https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) &&
    /bin/bash -c "$script"; then
    load_brew || true
    info "Open a new terminal window before you run brew yourself."
  else
    info "the Homebrew install failed (see above)"
  fi
}

# offer_1password <path of the app>
offer_1password() {
  info "1Password is missing. If your company provides it, answer no and use that."
  ask_yes "Install 1Password now with Homebrew?" || return 0
  if brew install --cask 1password; then
    if ask_yes "Open 1Password now?"; then
      open "$1" || info "could not open it; open 1Password yourself"
    fi
    info "In 1Password, sign in, and in Settings > Developer turn on"
    info "'Use the SSH agent' and 'Integrate with 1Password CLI'."
    read -r -p "    Press Return when that is done. " || true
  else
    info "the 1Password install failed (see above)"
  fi
}

checklist() {
  local op_app="${APPS_DIR:-/Applications}/1Password.app"
  TODO=0
  say "checklist"
  check "admin account" "ask IT for admin rights" is_admin
  if [ "$DRY_RUN" = 0 ] && ! have brew; then offer_brew; fi
  check "Homebrew" "install it from https://brew.sh" have brew
  check "GitHub is reachable" "check the network, VPN or proxy" \
    curl -fsSI --proto '=https' --tlsv1.2 --max-time 10 https://github.com
  if [ "$DRY_RUN" = 0 ] && [ ! -d "$op_app" ] && have brew; then offer_1password "$op_app"; fi
  check "1Password app" "brew install --cask 1password, then sign in" test -d "$op_app"
  check "1Password SSH agent" "1Password > Settings > Developer > Use the SSH agent" op_agent_on
  if [ "$DRY_RUN" = 0 ] && [ ! -t 0 ]; then
    echo "The checklist asks questions; run ./setup.sh checklist in a terminal." >&2
    return 1
  fi
  confirm "1Password is signed in, and Settings > Developer > Integrate with 1Password CLI is on?"
  confirm "IT allows the apps in the Brewfile and personal config files?"
  if [ "$SKIP_AUTH" = 1 ]; then
    confirm "IT allows Claude Code on work code?"
  else
    confirm "IT allows Claude Code on work code, and you know which account to use? (--skip-auth: decide later)"
  fi
  confirm "You have your work email and SSH public key (from 1Password) ready to paste?"
  if [ "$TODO" != 0 ]; then
    info "$TODO item(s) left"
    return 1
  fi
  if [ "$DRY_RUN" = 0 ]; then
    mkdir -p "$STATE"
    touch "$STATE/checklist-passed"
  fi
}

# Casks whose app exists but was not installed by brew (for example by IT).
casks_to_skip() {
  local installed token app
  installed=" $(brew list --cask 2>/dev/null | tr '\n' ' ') "
  sed -nE 's/^cask "([^"]+)"[[:space:]]+#[[:space:]]*app:[[:space:]]*(.+[^[:space:]])[[:space:]]*$/\1|\2/p' "$REPO/Brewfile" |
    while IFS='|' read -r token app; do
      case $installed in *" $token "*) continue ;; esac
      if [ -e "${APPS_DIR:-/Applications}/$app" ]; then printf '%s ' "$token"; fi
    done
}

# brew_bundle [flag...]: install the Brewfile, leaving apps IT installed alone.
brew_bundle() {
  local skip merged
  if ! have brew; then
    echo "Homebrew is missing. Install it from https://brew.sh, then re-run." >&2
    exit 1
  fi
  BUNDLED=1
  skip=$(casks_to_skip)
  skip=${skip% }
  [ -z "$skip" ] || info "already installed outside brew, leaving alone: $skip"
  merged="${HOMEBREW_BUNDLE_CASK_SKIP:-}${HOMEBREW_BUNDLE_CASK_SKIP:+ }${skip}"
  HOMEBREW_BUNDLE_CASK_SKIP="$merged" \
    run brew bundle install "$@" --file "$REPO/Brewfile" ||
    warn "some packages failed (see above); fix or drop them, then re-run"
}

# A re-run only adds what is missing; the upgrade step updates.
step_brew() { brew_bundle --no-upgrade; }

step_upgrade() {
  local plugin src module target=${DOTBREW_SUDO_LOCAL:-/etc/pam.d/sudo_local}
  # Without --no-upgrade, brew bundle also upgrades what is outdated. Apps that
  # update themselves (auto_updates casks) are left to do so.
  brew_bundle
  src="$(brew_prefix)/lib/pam/pam_reattach.so"
  if [ -r "$src" ] && [ -r "$target" ]; then
    module=$(awk '$1 == "auth" && $3 ~ /pam_reattach\.so$/ { print $3; exit }' "$target")
    if [ -n "$module" ] && [ -r "$module" ] && ! cmp -s "$src" "$module"; then
      info "pam-reattach was updated; run ./setup.sh touchid to refresh $module"
    fi
  fi
  # yazi add-ons follow yazi, which can break older ones.
  if need yazi have ya; then run ya pkg upgrade || warn "yazi add-ons did not update"; fi
  need claude-code have claude || return 0
  run claude plugin marketplace update nng-kit || {
    warn "could not refresh nng-kit; run the claude step first if it was never added"
    return 0
  }
  for plugin in $KIT_PLUGINS; do
    run claude plugin update "$plugin@nng-kit" || warn "$plugin did not update"
  done
  info "restart Claude Code to load updated plugins"
}

# True when any directory between $HOME (exclusive) and $1 (inclusive) is a symlink.
parent_has_symlink() {
  local d=$1
  while [ "$d" != "$HOME" ] && [ "$d" != / ] && [ "$d" != . ]; do
    if [ -L "$d" ]; then return 0; fi
    d=$(dirname "$d")
  done
  return 1
}

link_file() {
  local src=$1 dest=$2 parent
  parent=$(dirname "$dest")
  if parent_has_symlink "$parent"; then
    warn "refusing to link through symlinked directory: $parent"
    return 0
  fi
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then return 0; fi
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    info "backing up $dest"
    run mkdir -p "$(dirname "$BACKUP/${dest#"$HOME"/}")"
    run mv -- "$dest" "$BACKUP/${dest#"$HOME"/}"
  fi
  run mkdir -p "$parent"
  run ln -s -- "$src" "$dest"
}

# Write stdin to a file only when the file does not exist yet.
seed_file() {
  if [ -e "$1" ] || [ -L "$1" ]; then
    cat >/dev/null
  elif [ "$DRY_RUN" = 1 ]; then
    cat >/dev/null
    info "would create $1"
  else
    mkdir -p "$(dirname "$1")"
    cat >"$1"
  fi
}

# What dotbrew.zsh and the git config use. dotbrew.zsh skips what is missing, so
# a shell always starts. Missing formulas are installed in one batch to avoid
# paying Homebrew startup overhead once per tool.
shell_tools() {
  local prefix tool zimfw zim_home="$HOME/.local/share/zim" zimrc="$HOME/.config/zsh/zimrc"
  local -a missing=()
  prefix=$(brew_prefix)
  zimfw="$prefix/opt/zimfw/share/zimfw.zsh"
  for tool in direnv eza fnm fzf git-lfs vivid zoxide; do
    have "$tool" || { brewfile_kind "$tool" >/dev/null 2>&1 && missing+=("$tool"); } || true
  done
  have delta || { brewfile_kind git-delta >/dev/null 2>&1 && missing+=(git-delta); } || true
  for tool in zsh-autosuggestions zsh-history-substring-search zsh-syntax-highlighting; do
    [ -r "$prefix/share/$tool/$tool.zsh" ] || { brewfile_kind "$tool" >/dev/null 2>&1 && missing+=("$tool"); } || true
  done
  [ -r "$prefix/share/powerlevel10k/powerlevel10k.zsh-theme" ] ||
    { brewfile_kind powerlevel10k >/dev/null 2>&1 && missing+=(powerlevel10k); } || true
  [ -r "$zimfw" ] || { brewfile_kind zimfw >/dev/null 2>&1 && missing+=(zimfw); } || true

  if [ "${#missing[@]}" -gt 0 ]; then
    if [ "$DRY_RUN" = 1 ]; then
      [ "$BUNDLED" = 1 ] || run brew install --formula "${missing[@]}"
    elif ! have brew; then
      warn "missing shell tools (${missing[*]}) and Homebrew is not installed; fix that, then re-run"
    else
      info "installing missing shell tools: ${missing[*]}"
      if ! HOMEBREW_NO_AUTO_UPDATE=1 brew install --formula "${missing[@]}"; then
        # Batch failed: fall back per package so working tools still install.
        for tool in "${missing[@]}"; do
          case $tool in
            git-delta) need git-delta have delta || true ;;
            zsh-*) need "$tool" test -r "$prefix/share/$tool/$tool.zsh" || true ;;
            powerlevel10k) need powerlevel10k test -r "$prefix/share/powerlevel10k/powerlevel10k.zsh-theme" || true ;;
            zimfw) need zimfw test -r "$zimfw" || true ;;
            *) need "$tool" have "$tool" || true ;;
          esac
        done
      fi
    fi
  fi

  if [ ! -r "$zimfw" ]; then
    if [ "$DRY_RUN" = 0 ] || ! brewfile_kind zimfw >/dev/null 2>&1; then
      return 0
    fi
  fi
  # Download the modules now, not in the first shell.
  if [ ! "$zim_home/init.zsh" -nt "$zimrc" ]; then
    # shellcheck disable=SC2016 # $1 is for zsh to expand
    run env ZIM_HOME="$zim_home" ZIM_CONFIG_FILE="$zimrc" \
      zsh -fc 'source "$1" init -q' zsh "$zimfw" ||
      warn "zimfw modules did not download; the next shell tries again"
  fi
}

step_dotfiles() {
  local src tmp
  if [ "$DRY_RUN" = 0 ] && [ ! -L "$HOME/.ssh" ]; then
    install -d -m 700 "$HOME/.ssh"
  fi
  while IFS= read -r -d '' src; do
    link_file "$src" "$HOME/${src#"$REPO"/home/}"
  done < <(find "$REPO/home" -type f ! -name .DS_Store -print0)

  # btop rewrites its config on exit, so it gets a copy and not a link.
  echo 'color_theme = "catppuccin_mocha"' | seed_file "$HOME/.config/btop/btop.conf"

  # ~/.zshrc stays a local file: other installers append to it, and that must
  # not end up in a public repo. Ours goes first (p10k instant prompt).
  if ! grep -qsE '^[[:space:]]*[^#].*dotbrew\.zsh' "$HOME/.zshrc"; then
    if [ "$DRY_RUN" = 1 ]; then
      info "would add the dotbrew line to the top of ~/.zshrc"
    else
      tmp=$(mktemp "$HOME/.zshrc.dotbrew.XXXXXX")
      # shellcheck disable=SC2016 # $HOME is for zsh to expand
      printf '%s\n\n' 'source "$HOME/.config/zsh/dotbrew.zsh" # dotbrew: keep first; local lines below' >"$tmp"
      if [ -L "$HOME/.zshrc" ]; then
        info "backing up symlink $HOME/.zshrc"
        mkdir -p "$BACKUP"
        if [ -r "$HOME/.zshrc" ]; then cat "$HOME/.zshrc" >>"$tmp"; fi
        mv -- "$HOME/.zshrc" "$BACKUP/.zshrc"
      elif [ -f "$HOME/.zshrc" ]; then
        mkdir -p "$BACKUP"
        cp -- "$HOME/.zshrc" "$BACKUP/.zshrc"
        cat "$HOME/.zshrc" >>"$tmp"
      fi
      if ! mv -f -- "$tmp" "$HOME/.zshrc"; then
        rm -f "$tmp"
        return 1
      fi
    fi
  fi

  # Appended last, under "Match all", so existing ssh settings win.
  if [ "$DRY_RUN" = 0 ]; then
    if [ -L "$HOME/.ssh" ]; then
      warn "$HOME/.ssh is a symlink; skipping ~/.ssh/config"
    elif ! grep -qsE '^[[:space:]]*Include[[:space:]].*dotbrew\.conf' "$HOME/.ssh/config"; then
      tmp=$(umask 077 && mktemp "$HOME/.ssh/config.dotbrew.XXXXXX")
      if [ -L "$HOME/.ssh/config" ]; then
        info "backing up symlink $HOME/.ssh/config"
        mkdir -p "$BACKUP/.ssh"
        if [ -r "$HOME/.ssh/config" ]; then cat "$HOME/.ssh/config" >"$tmp"; fi
        mv -- "$HOME/.ssh/config" "$BACKUP/.ssh/config"
      elif [ -f "$HOME/.ssh/config" ]; then
        mkdir -p "$BACKUP/.ssh"
        cp -- "$HOME/.ssh/config" "$BACKUP/.ssh/config"
        cat "$HOME/.ssh/config" >"$tmp"
      fi
      printf '\nMatch all\n  Include ~/.ssh/dotbrew.conf\n' >>"$tmp"
      chmod 600 "$tmp"
      if ! mv -f -- "$tmp" "$HOME/.ssh/config"; then
        rm -f "$tmp"
        return 1
      fi
    elif [ -f "$HOME/.ssh/config" ] && [ ! -L "$HOME/.ssh/config" ]; then
      chmod 600 "$HOME/.ssh/config"
    fi
  elif ! grep -qsE '^[[:space:]]*Include[[:space:]].*dotbrew\.conf' "$HOME/.ssh/config"; then
    info "would include dotbrew.conf at the end of ~/.ssh/config"
  fi

  shell_tools
}

ask_git() {
  local key=$1 prompt=$2 value
  if git config --file "$HOME/.gitconfig" --get "$key" >/dev/null 2>&1; then return 0; fi
  read -r -p "    $prompt: " value || value=
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  [ -n "$value" ] || return 0
  if [ "$key" = user.signingKey ]; then
    case $value in
      *"PRIVATE KEY"*)
        warn "refusing to store a private key in ~/.gitconfig; paste the public key instead"
        return 0
        ;;
      ssh-* | sk-ssh-* | ecdsa-sha2-* | key::*) ;;
      *)
        if [ ! -r "$value" ]; then
          warn "signing key does not look like an SSH public key or readable key file; skipped"
          return 0
        fi
        ;;
    esac
  fi
  git config --file "$HOME/.gitconfig" -- "$key" "$value"
}

step_identity() {
  local op_sign="${APPS_DIR:-/Applications}/1Password.app/Contents/MacOS/op-ssh-sign"
  if [ "$DRY_RUN" = 1 ]; then
    info "would ask for any missing git name, email and signing key"
    return 0
  fi
  # git config --global writes here when the file exists, never to the repo.
  touch "$HOME/.gitconfig"
  if [ ! -t 0 ]; then
    warn "no terminal; run ./setup.sh identity to set your git identity"
    return 0
  fi
  ask_git user.name "Git name"
  ask_git user.email "Git email (work)"
  ask_git user.signingKey "SSH public key from 1Password for signing (blank to skip)"
  if git config --file "$HOME/.gitconfig" --get user.signingKey >/dev/null; then
    [ -x "$op_sign" ] || warn "1Password signing helper not found at $op_sign"
    git config --file "$HOME/.gitconfig" -- gpg.format ssh
    git config --file "$HOME/.gitconfig" -- gpg.ssh.program "$op_sign"
    git config --file "$HOME/.gitconfig" -- commit.gpgSign true
    git config --file "$HOME/.gitconfig" -- tag.gpgSign true
  fi
}

step_runtimes() {
  local pkg
  if need fnm have fnm; then
    { run fnm install --corepack-enabled "$NODE_VERSION" &&
      run fnm default "$NODE_VERSION" &&
      run env COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
        fnm exec --using="$NODE_VERSION" corepack install -g yarn@stable; } ||
      warn "Node or Yarn install failed"
  fi
  if need uv have uv; then
    run uv python install --default --preview-features python-install-default "$PYTHON_VERSION" ||
      warn "Python install failed"
  fi
  if need yazi have ya; then
    for pkg in flavors:catppuccin-mocha plugins:git plugins:piper; do
      [ -d "$HOME/.config/yazi/${pkg%%:*}/${pkg#*:}.yazi" ] ||
        run ya pkg add "yazi-rs/$pkg" || warn "yazi $pkg install failed"
    done
  fi
}

step_claude() {
  local plugin
  need claude-code have claude || return 0
  if ! grep -qw 'nng-kit' <<<"$(claude plugin marketplace list 2>/dev/null)"; then
    run claude plugin marketplace add nigelng/nng-kit || {
      warn "could not add nng-kit (network, or managed Claude settings)"
      return 0
    }
  fi
  for plugin in $KIT_PLUGINS; do
    run claude plugin install "$plugin@nng-kit" || warn "$plugin did not install"
  done
  # The kit's other CLIs are not installed here.
  seed_file "$HOME/.config/nng-kit/tiers.json" <<'EOF'
{
  "tools": {
    "grok": { "enabled": false },
    "devin": { "enabled": false },
    "agy": { "enabled": false }
  }
}
EOF
}

open_with() {
  local bundle=$1 type
  shift
  for type in "$@"; do
    run duti -s "$bundle" "$type" all || warn "could not set the app for $type"
  done
}

step_openwith() {
  local app apps_dir="${APPS_DIR:-/Applications}"
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  need duti have duti || return 0
  # A freshly installed app may not be registered with macOS yet.
  for app in MarkEdit CotEditor; do
    if [ -d "$apps_dir/$app.app" ] && [ -x "$lsregister" ]; then
      run "$lsregister" -f "$apps_dir/$app.app" || warn "could not register $app with LaunchServices"
    fi
  done
  if brewfile_kind markedit >/dev/null 2>&1 || [ -d "$apps_dir/MarkEdit.app" ]; then
    open_with app.cyan.markedit net.daringfireball.markdown .md .markdown
  else
    info "markedit is not in the Brewfile or $apps_dir; skipping Markdown defaults"
  fi
  # No .ts: macOS treats it as MPEG-2 video, so it would capture videos too.
  # public.unix-executable covers scripts without an extension.
  if brewfile_kind coteditor >/dev/null 2>&1 || [ -d "$apps_dir/CotEditor.app" ]; then
    open_with com.coteditor.CotEditor \
      public.unix-executable public.shell-script public.json public.yaml \
      public.xml public.plain-text \
      .sh .bash .zsh .py .rb .go .rs .lua .java .kt .js .tsx .css .sql \
      .yml .toml .ini .conf .txt .diff .patch
  else
    info "coteditor is not in the Brewfile or $apps_dir; skipping code file defaults"
  fi
}

# A preference that a management profile forces is ignored by macOS, not broken.
pref() { run defaults write "$@" || warn "could not set $1 $2"; }

# Read all existing keys for a defaults domain in one IPC call.
# Sets EXISTING_PREF_KEYS (newline-wrapped) on success.
read_pref_keys() {
  local domain=$1 xml keys
  if xml=$(defaults export "$domain" - 2>/dev/null | /usr/bin/plutil -convert xml1 -o - - 2>/dev/null) &&
    grep -q '<plist' <<<"$xml"; then
    keys=$(printf '%s\n' "$xml" | sed -nE 's/^	<key>(.+)<\/key>$/\1/p')
    EXISTING_PREF_KEYS=$'\n'"$keys"$'\n'
    return 0
  fi
  return 1
}

step_rex() {
  local domain=com.superlogical.rex key type value bulk=0 EXISTING_PREF_KEYS=""
  if read_pref_keys "$domain"; then bulk=1; fi
  while IFS=$'\t' read -r key type value || [ -n "$key" ]; do
    case $key in '' | '#'*) continue ;; esac
    case $type in
      string | bool | int | float) ;;
      *)
        warn "invalid Rex setting type for $key: $type"
        continue
        ;;
    esac
    if [ -z "$value" ]; then
      warn "missing Rex setting value for $key"
      continue
    fi
    # Keep whatever was chosen in Rex itself.
    if [ "$bulk" = 1 ]; then
      case $EXISTING_PREF_KEYS in *$'\n'"$key"$'\n'*) continue ;; esac
    elif defaults read "$domain" "$key" >/dev/null 2>&1; then
      continue
    fi
    pref "$domain" "$key" "-$type" "$value"
  done <"$REPO/config/rex-settings.tsv"
  info "if Rex is open, quit and reopen it"
}

step_macos() {
  local d
  pref NSGlobalDomain NSNavPanelExpandedStateForSaveMode -bool true
  pref NSGlobalDomain NSNavPanelExpandedStateForSaveMode2 -bool true
  pref NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false
  pref NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false
  pref NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false
  pref NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false
  pref NSGlobalDomain AppleKeyboardUIMode -int 3
  pref NSGlobalDomain KeyRepeat -int 2
  pref NSGlobalDomain InitialKeyRepeat -int 10
  pref NSGlobalDomain AppleTemperatureUnit -string Celsius
  pref NSGlobalDomain AppleICUForce24HourTime -bool true
  pref NSGlobalDomain AppleShowAllExtensions -bool true
  pref NSGlobalDomain com.apple.mouse.tapBehavior -int 1

  for d in com.apple.AppleMultitouchTrackpad com.apple.driver.AppleBluetoothMultitouch.trackpad; do
    pref "$d" Clicking -bool true
    pref "$d" TrackpadRightClick -bool true
    pref "$d" TrackpadThreeFingerDrag -bool true
  done

  pref com.apple.finder FXEnableExtensionChangeWarning -bool false
  pref com.apple.finder ShowPathbar -bool true
  pref com.apple.finder FXPreferredViewStyle -string Nlsv

  pref com.apple.dock tilesize -int 48
  pref com.apple.dock orientation -string left
  pref com.apple.dock show-process-indicators -bool true
  pref com.apple.dock enable-spring-load-actions-on-all-items -bool true
  pref com.apple.dock mru-spaces -bool false

  pref com.apple.menuextra.clock Show24Hour -bool true
  pref com.apple.menuextra.clock ShowDayOfWeek -bool true

  run mkdir -p "$HOME/Desktop/Screenshots"
  pref com.apple.screencapture location -string "$HOME/Desktop/Screenshots"
  pref com.apple.screencapture type -string png

  run killall Dock Finder SystemUIServer || true
  info "keyboard and trackpad changes apply after you log out and in"
}

# True when every existing ancestor of $1 (up to /) is a root-owned directory
# that is neither a symlink nor group/world-writable.
dir_is_root_safe() {
  local d=$1 owner mode
  while :; do
    if [ -L "$d" ]; then return 1; fi
    if [ -e "$d" ]; then
      [ -d "$d" ] || return 1
      owner=$(/usr/bin/stat -f '%u' "$d") || return 1
      mode=$(/usr/bin/stat -f '%Lp' "$d") || return 1
      [ "$owner" = 0 ] || return 1
      [ "$((8#$mode & 022))" = 0 ] || return 1
    fi
    [ "$d" = / ] && break
    d=$(dirname "$d")
  done
  return 0
}

# Pick a root-owned path for pam_reattach.so: default /usr/local/lib/pam when
# its existing ancestors are root-only, else /Library/Security/dotbrew.
pam_module_path() {
  local candidate
  if [ -n "${DOTBREW_PAM_MODULE:-}" ]; then
    candidate=$DOTBREW_PAM_MODULE
    if [ ! -L "$candidate" ] && dir_is_root_safe "$(dirname "$candidate")"; then
      printf '%s\n' "$candidate"
      return 0
    fi
    return 1
  fi
  for candidate in /usr/local/lib/pam/pam_reattach.so /Library/Security/dotbrew/pam_reattach.so; do
    if [ ! -L "$candidate" ] && dir_is_root_safe "$(dirname "$candidate")"; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

install_pam_module() {
  local src=$1 module=$2
  run sudo /usr/bin/install -d -o root -g wheel -m 755 "$(dirname "$module")" &&
    run sudo /usr/bin/install -S -o root -g wheel -m 444 "$src" "$module"
}

step_touchid() {
  local target=${DOTBREW_SUDO_LOCAL:-/etc/pam.d/sudo_local} module existing_module
  local tid="auth sufficient pam_tid.so" content src tmp rc=0
  src="$(brew_prefix)/lib/pam/pam_reattach.so"
  if grep -qsE '^auth.*pam_tid' "$target"; then
    if grep -qE '^auth.*pam_reattach' "$target"; then
      existing_module=$(awk '$1 == "auth" && $3 ~ /pam_reattach\.so$/ { print $3; exit }' "$target")
      if [ ! -L "$target" ] && [ -n "$existing_module" ] && [ -r "$src" ] &&
        [ -e "$existing_module" ] && [ ! -L "$existing_module" ] &&
        ! cmp -s "$src" "$existing_module"; then
        if dir_is_root_safe "$(dirname "$existing_module")"; then
          info "updating $existing_module"
          install_pam_module "$src" "$existing_module" || warn "could not update $existing_module"
        else
          warn "$existing_module parent directory is not root-owned; skipping refresh"
        fi
        return 0
      fi
      info "already on"
      return 0
    fi
    # Without pam-reattach, this script writes only the Touch ID line. Add
    # pam-reattach to that, but not to a symlink or a file someone else wrote.
    if [ -L "$target" ] || [ "$(cat "$target")" != "$tid" ]; then
      info "already on, but without pam-reattach it may not work inside Rex"
      info "$target was not written by dotbrew; leaving it alone"
      return 0
    fi
  elif [ -L "$target" ]; then
    warn "$target is a symlink; leaving it alone"
    return 0
  elif [ -e "$target" ]; then
    warn "$target exists without Touch ID (perhaps set by IT); leaving it alone"
    return 0
  fi
  content=$tid
  if need pam-reattach test -r "$src"; then
    if module=$(pam_module_path); then
      # sudo loads this as root, so use a root-owned copy: the Homebrew one can
      # be replaced by anything running as you.
      if install_pam_module "$src" "$module"; then
        content="auth optional $module"$'\n'"$tid"
      else
        warn "could not install $module; continuing without pam-reattach"
        [ ! -e "$target" ] || return 0
      fi
    else
      warn "no root-owned directory available for pam_reattach.so; continuing without pam-reattach"
      [ ! -e "$target" ] || return 0
    fi
  elif [ -e "$target" ]; then
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then
    info "would write $target"
    return 0
  fi
  # Written last: anything running as you could change it while brew installs.
  tmp=$(mktemp)
  printf '%s\n' "$content" >"$tmp"
  sudo /usr/bin/install -S -o root -g wheel -m 444 "$tmp" "$target" || rc=$?
  rm -f "$tmp"
  if [ "$rc" != 0 ]; then
    warn "could not write $target (sudo failed)"
  fi
}

step_gitlab() {
  need glab have glab || return 0
  if [ "$SKIP_AUTH" = 1 ]; then
    info "sign-in skipped; run ./setup.sh gitlab whenever you want"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then
    info "would offer to sign in to GitLab"
    return 0
  fi
  if glab auth status >/dev/null 2>&1; then
    info "already signed in"
    return 0
  fi
  # glab asks for the GitLab address, so a company host never lands in this repo.
  if ask_yes "Sign in to GitLab now? (optional)"; then
    glab auth login || warn "GitLab sign-in did not finish; try ./setup.sh gitlab"
  else
    info "skipped; run ./setup.sh gitlab whenever you want"
  fi
}

main() {
  local -a steps=()
  local step only_checklist=0
  while [ $# -gt 0 ]; do
    case $1 in
      -n | --dry-run) DRY_RUN=1 ;;
      --skip-auth) SKIP_AUTH=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      checklist) only_checklist=1 ;;
      identity | brew | dotfiles | runtimes | claude | openwith | rex | macos | touchid | gitlab | upgrade)
        steps+=("$1")
        ;;
      *)
        echo "unknown step: $1" >&2
        usage >&2
        exit 2
        ;;
    esac
    shift
  done
  if [ "$(uname -s)" != Darwin ]; then
    echo "macOS only" >&2
    exit 1
  fi
  if [ "$(id -u)" = 0 ]; then
    echo "run as yourself, not with sudo" >&2
    exit 1
  fi
  have brew || load_brew || true
  if [ "$only_checklist" = 1 ] || [ ! -e "$STATE/checklist-passed" ]; then
    if ! checklist && [ "$DRY_RUN" = 0 ]; then
      echo "Setup has not started. Finish the checklist, then re-run." >&2
      exit 1
    fi
    if [ "$only_checklist" = 1 ] && [ "${#steps[@]}" = 0 ]; then exit 0; fi
  fi
  if [ "${#steps[@]}" = 0 ]; then
    for step in $ALL_STEPS; do
      say "$step"
      "step_$step"
    done
  else
    for step in "${steps[@]}"; do
      say "$step"
      "step_$step"
    done
  fi
  say "finished with $WARNINGS warning(s)"
  if [ -d "$BACKUP" ]; then info "replaced files: $BACKUP"; fi
  if [ "${#steps[@]}" = 0 ]; then
    if [ "$SKIP_AUTH" = 1 ]; then
      info "still to do: open Rex, then log out and in"
      info "sign in when you are ready: run 'claude', and ./setup.sh gitlab"
    else
      info "still to do: open Rex, run 'claude' to sign in, then log out and in"
    fi
  fi
  [ "$WARNINGS" = 0 ]
}

main "$@"
