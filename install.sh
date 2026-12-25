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
  local b
  command -v brew >/dev/null 2>&1 && return 0
  for b in $BREW_PATHS; do [ -x "$b" ] && return 0; done
  return 1
}

# Same offer as in setup.sh, needed here because git comes with Homebrew.
offer_brew() {
  local answer script
  case " $* " in *" --dry-run "* | *" -n "*) return 0 ;; esac
  echo "Homebrew is missing. If your company provides its own, answer no and use that."
  read -r -p "Install Homebrew now with its official installer? [y/N] " answer || answer=
  case $answer in y | Y | yes) ;; *) return 0 ;; esac
  script=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) ||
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
    git clone "$URL" "$DIR" || die "could not clone $URL"
  elif [ "$(git -C "$DIR" config --get remote.origin.url 2>/dev/null)" != "$URL" ]; then
    die "$DIR exists but is not a clone of $URL. Move it, or set DOTBREW_DIR."
  elif [ -n "$(git -C "$DIR" status --porcelain)" ]; then
    echo "dotbrew: $DIR has local changes, so it was not updated."
  else
    git -C "$DIR" pull --ff-only || die "could not update $DIR. Fix it there, or run its setup.sh."
  fi
  exec /bin/bash "$DIR/setup.sh" "$@"
}

main "$@"
