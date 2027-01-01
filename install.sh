#!/bin/bash
# Fetch dotbrew and start setup.sh. Run it as
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/nigelng/dotbrew/main/install.sh)"
# and not as "curl ... | bash": the checklist needs the terminal for answers.
# Options for setup.sh go after a "--", for example: -- --dry-run
set -euo pipefail

URL=${DOTBREW_URL:-https://github.com/nigelng/dotbrew.git}
DIR=${DOTBREW_DIR:-$HOME/Workspaces/dotbrew}
BREW_PATHS=${DOTBREW_BREW_PATHS:-/opt/homebrew/bin/brew /usr/local/bin/brew}

die() {
  echo "dotbrew: $*" >&2
  exit 1
}

have_brew() {
  command -v brew >/dev/null 2>&1 && return 0
  (
    set -f
    for b in $BREW_PATHS; do [ -x "$b" ] && exit 0; done
    exit 1
  )
}

dry_run() {
  local arg
  for arg in "$@"; do
    case $arg in --dry-run | -n) return 0 ;; esac
  done
  return 1
}

# One spelling for an origin URL: no trailing slash or .git, GitHub SSH as HTTPS.
norm_url() {
  local u=${1%/}
  u=${u%.git}
  case $u in git@github.com:*) u=https://github.com/${u#git@github.com:} ;; esac
  printf '%s' "$u"
}

# Same offer as in setup.sh, needed here because git comes with Homebrew.
offer_brew() {
  local answer script
  if dry_run "$@"; then return 0; fi
  echo "Homebrew is missing. If your company provides its own, answer no and use that."
  read -r -p "Install Homebrew now with its official installer? [y/N] " answer || answer=
  case $answer in y | Y | yes | Yes | YES) ;; *) return 0 ;; esac
  script=$(curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 60 \
    https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) ||
    die "could not download the Homebrew installer"
  /bin/bash -c "$script" || die "the Homebrew install failed (see above)"
}

main() {
  [ "$(uname -s)" = Darwin ] || die "macOS only"
  # Installing Homebrew also installs the command line tools that git needs.
  have_brew || offer_brew "$@"
  have_brew ||
    die "Homebrew is missing. Install it from https://brew.sh, then run this again."

  if [ ! -e "$DIR" ]; then
    git clone -- "$URL" "$DIR" || die "could not clone $URL"
  elif [ ! -e "$DIR/.git" ] ||
    [ "$(norm_url "$(git -C "$DIR" config --get remote.origin.url 2>/dev/null)")" != "$(norm_url "$URL")" ]; then
    die "$DIR exists but is not a clone of $URL. Move it, or set DOTBREW_DIR."
  elif [ "$(git -C "$DIR" symbolic-ref -q HEAD)" != refs/heads/main ]; then
    die "$DIR is not on main. Run 'git switch main' there, or run its setup.sh directly."
  elif dry_run "$@"; then
    # Config files in $HOME link into the clone, so a pull would change them.
    echo "dotbrew: dry run, so $DIR was not updated."
  elif [ -n "$(git -C "$DIR" status --porcelain)" ]; then
    echo "dotbrew: $DIR has local changes, so it was not updated."
  else
    git -C "$DIR" pull --ff-only origin main ||
      die "could not update $DIR. Fix it there, or run its setup.sh."
  fi
  exec /bin/bash "$DIR/setup.sh" "$@"
}

main "$@"
