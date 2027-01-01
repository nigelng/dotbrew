#!/usr/bin/env bash
# Regression tests for tests/check-pii.sh using throwaway git repos.
# Constructs synthetic tokens dynamically so this file stays PII-free.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/test-pii.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

init_repo() {
  local dir=$1
  mkdir -p "$dir/tests"
  cp "$ROOT/tests/check-pii.sh" "$dir/tests/check-pii.sh"
  chmod +x "$dir/tests/check-pii.sh"
  git -C "$dir" init -q -b main
  git -C "$dir" add tests/check-pii.sh
}

run_pii() {
  (cd "$1" && tests/check-pii.sh) 2>&1
}

# Clean repo passes, including allowed GitHub SSH and noreply email.
r="$tmp/clean"
init_repo "$r"
printf 'url = git@github.com:org/repo.git\nauthor = 1+user@users.noreply.github.com\n' >"$r/note.txt"
out=$(run_pii "$r") || fail "clean repo failed: $out"
grep -q 'no PII found' <<<"$out" || fail "missing clean notice: $out"

# Real email is caught.
r="$tmp/email"
init_repo "$r"
printf 'contact = alice%sexample.com\n' '@' >"$r/note.txt"
out=$(run_pii "$r") && fail "real email not caught"
grep -q 'email address:' <<<"$out" || fail "wrong email label: $out"

# GitLab token on the same line as git@github.com is NOT hidden by the email filter.
r="$tmp/glpat"
init_repo "$r"
printf 'git@github.com %s-abcdefghijklmnop\n' 'glpat' >"$r/note.txt"
out=$(run_pii "$r") && fail "GitLab token alongside git@github.com was missed"
grep -q 'key or token:' <<<"$out" || fail "wrong token label: $out"

# 1Password service account token and AWS STS key are caught.
r="$tmp/tokens"
init_repo "$r"
printf 't1=%s%s\n' 'ops_eyJ' '0123456789abcdefghijklmno' >"$r/a.txt"
out=$(run_pii "$r") && fail "1Password token not caught"
rm "$r/a.txt"
printf 't2=%s0123456789ABCDEF\n' 'ASIA' >"$r/b.txt"
out=$(run_pii "$r") && fail "AWS STS key not caught"
rm "$r/b.txt"
printf 'k=%s %sZZZZ\n' 'ecdsa-sha2-nistp256' 'AAAA' >"$r/c.txt"
out=$(run_pii "$r") && fail "ecdsa SSH public key not caught"

# .pii-denylist.local: handles missing trailing newline, skips # comments, and
# is not hidden by git@github.com on the same line.
r="$tmp/deny"
init_repo "$r"
printf '# comment line\n\nSecretCorp' >"$r/.pii-denylist.local"
printf 'git@github.com secretcorp internal\n' >"$r/note.txt"
out=$(run_pii "$r") && fail "denylisted term without trailing newline was missed"
grep -q 'denylisted term:' <<<"$out" || fail "wrong denylist label: $out"

# Comment line in .pii-denylist.local is ignored.
printf 'comment line only\n' >"$r/note.txt"
out=$(run_pii "$r") || fail "comment in denylist triggered false positive: $out"

echo "ok"
