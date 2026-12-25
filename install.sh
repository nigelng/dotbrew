#!/bin/bash
# Fetch dotbrew and start setup.sh. Run it as
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/nigelng/dotbrew/main/install.sh)"
# and not as "curl ... | bash": the checklist needs the terminal for answers.
# Options for setup.sh go after a "--", for example: -- --dry-run
set -euo pipefail

URL=${DOTBREW_URL:-https://github.com/nigelng/dotbrew.git}
DIR=${DOTBREW_DIR:-$HOME/Workspaces/dotbrew}

die() {
  echo "dotbrew: $*" >&2
  exit 1
}

main() {
  [ "$(uname -s)" = Darwin ] || die "macOS only"
  # Installing Homebrew also installs the command line tools that git needs.
  command -v brew >/dev/null 2>&1 || [ -x /opt/homebrew/bin/brew ] || [ -x /usr/local/bin/brew ] ||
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
