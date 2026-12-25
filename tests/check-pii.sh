#!/bin/bash
# Fail when a file git would publish holds an email address, a home path with a
# user name, a private key or token, or a term from .pii-denylist.local
# (untracked, one per line: your employer, internal hosts, your name).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
bad=0
scan() {
  local label=$1 hits
  shift
  hits=$(git grep --untracked -nI "$@" -- . ':!tests/check-pii.sh' |
    grep -vE 'git@github\.com|users\.noreply\.github\.com' || true)
  if [ -n "$hits" ]; then
    printf '%s:\n%s\n' "$label" "$hits" >&2
    bad=1
  fi
}
scan "email address" -E -e '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}'
scan "home path" -E -e '/Users/[A-Za-z0-9]'
scan "key or token" -E -e 'BEGIN [A-Z ]*PRIVATE KEY|ssh-(rsa|ed25519) AAAA|gh[pousr]_[A-Za-z0-9]{20}|github_pat_|sk-ant-|AKIA[0-9A-Z]{16}'
if [ -f .pii-denylist.local ]; then
  while IFS= read -r term; do
    [ -z "$term" ] || scan "denylisted term" -i -F -e "$term"
  done <.pii-denylist.local
fi
[ "$bad" = 0 ] && echo "no PII found"
exit "$bad"
