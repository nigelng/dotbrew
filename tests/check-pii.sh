#!/bin/bash
# Fail when a file git would publish holds an email address, a home path with a
# user name, a private key or token, or a term from .pii-denylist.local
# (untracked, one per line: your employer, internal hosts, your name).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
bad=0
scan() {
  local label=$1 filter=$2 hits
  shift 2
  hits=$(git grep --untracked -nI "$@" -- . ':!tests/check-pii.sh' ':!.pii-denylist.local' || true)
  if [ -n "$filter" ] && [ -n "$hits" ]; then
    hits=$(printf '%s\n' "$hits" | grep -vE "$filter" || true)
  fi
  if [ -n "$hits" ]; then
    printf '%s:\n%s\n' "$label" "$hits" >&2
    bad=1
  fi
}
scan "email address" 'git@github\.com|users\.noreply\.github\.com' \
  -E -e '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}'
scan "home path" '' -E -e '/Users/[A-Za-z0-9]'
scan "key or token" '' -E -e 'BEGIN [A-Z ]*PRIVATE KEY|(ssh-(rsa|ed25519)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) AAAA|gh[pousr]_[A-Za-z0-9]{20}|github_pat_|gl(pat|ptt|dt|rt|cbt|oas)-[A-Za-z0-9_-]{10,}|ops_eyJ[A-Za-z0-9_-]{20,}|sk-ant-|(AKIA|ASIA)[0-9A-Z]{16}'
if [ -f .pii-denylist.local ]; then
  while IFS= read -r term || [ -n "$term" ]; do
    term=${term%$'\r'}
    term="${term#"${term%%[![:space:]]*}"}"
    term="${term%"${term##*[![:space:]]}"}"
    case $term in '' | '#'*) continue ;; esac
    scan "denylisted term" '' -i -F -e "$term"
  done <.pii-denylist.local
fi
[ "$bad" = 0 ] && echo "no PII found"
exit "$bad"
