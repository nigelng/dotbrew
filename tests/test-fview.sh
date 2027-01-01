#!/usr/bin/env bash
# Offline harness for home/.local/bin/fview.
# Bash 3.2 compatible and shellcheck-clean.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FVIEW="$ROOT/home/.local/bin/fview"
STYLE=/styles/catppuccin-mocha.json
UID_N=$(id -u)

work=""
fails=0
n=0
rc=0

cleanup() { [[ -z $work ]] || rm -rf "$work"; }
trap cleanup EXIT

report() {
  n=$((n + 1))
  if [[ $2 -eq 0 ]]; then
    echo "ok $n - $1"
  else
    echo "not ok $n - $1"
    [[ -z ${3:-} ]] || printf '  # %s\n' "$3" | head -n 12
    fails=$((fails + 1))
  fi
}

work=$(mktemp -d "${TMPDIR:-/tmp}/test-fview.XXXXXX")
mkdir -p "$work/bin" "$work/bin-norex" "$work/logs" "$work/fixtures" "$work/tmp"

for t in glow bat eza chafa pdftotext 7zz bsdtar rex open; do
  cat >"$work/bin/$t" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' "$t" "\$*" >>"\${STUB_LOG:?}/argv.log"
[[ "\${STUB_141:-}" != "$t" ]] || exit 141
exit 0
EOF
  chmod +x "$work/bin/$t"
  if [[ $t != rex ]]; then
    cp "$work/bin/$t" "$work/bin-norex/$t"
  fi
done

cat >"$work/bin/less" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf 'less %s\n' "$*" >>"${STUB_LOG:?}/argv.log"
exit 0
EOF
chmod +x "$work/bin/less"
cp "$work/bin/less" "$work/bin-norex/less"

cat >"$work/bin/git" <<'EOF'
#!/usr/bin/env bash
if [[ $1 == rev-parse ]]; then
  case ${*: -1} in
    'bad^{commit}') exit 1 ;;
    'norepo^{commit}')
      echo 'fatal: not a git repository (or any of the parent directories): .git' >&2
      exit 128
      ;;
  esac
  exit 0
fi
printf 'git %s\n' "$*" >>"${STUB_LOG:?}/argv.log"
[[ $1 == show && $2 != missing:* && $2 != missing^:* && $2 != del:* ]] || exit 128
printf 'blob\n'
EOF
chmod +x "$work/bin/git"
cp "$work/bin/git" "$work/bin-norex/git"

cat >"$work/bin/jq" <<'EOF'
#!/usr/bin/env bash
printf 'jq %s\n' "$*" >>"${STUB_LOG:?}/argv.log"
file=
for a in "$@"; do file=$a; done
if grep -q '{' "$file" 2>/dev/null; then
  exit 0
fi
exit 1
EOF
chmod +x "$work/bin/jq"
cp "$work/bin/jq" "$work/bin-norex/jq"

mkdir -p "$work/fixtures/adir"
printf '{}\n' >"$work/fixtures/ok.json"
printf 'not json\n' >"$work/fixtures/bad.json"
printf 'x\n' >"$work/fixtures/note.md"
printf 'x\n' >"$work/fixtures/NOTE.MD"
printf 'x\n' >"$work/fixtures/readme.txt"
printf 'x\n' >"$work/fixtures/doc.pdf"
printf 'x\n' >"$work/fixtures/sample.png"
printf 'x\n' >"$work/fixtures/sample.zip"
printf 'x\n' >"$work/fixtures/sample.tar.gz"
# >1 MiB JSON file to verify preview skips jq and falls back to capped bat.
dd if=/dev/zero bs=1024 count=1025 2>/dev/null | tr '\0' ' ' >"$work/fixtures/big.json"

run() {
  local style=$1 cols=$2 lines=$3 rexblock=$4
  shift 4
  rc=0
  : >"$work/logs/argv.log"
  env PATH="$work/bin:/usr/bin:/bin" \
    STUB_LOG="$work/logs" \
    FVIEW_GLOW_STYLE="$style" \
    FZF_PREVIEW_COLUMNS="$cols" \
    FZF_PREVIEW_LINES="$lines" \
    REX_BLOCK="$rexblock" \
    STUB_141="${STUB_141:-}" \
    TMPDIR="$work/tmp" \
    bash "$FVIEW" "$@" >/dev/null 2>"$work/logs/err" || rc=$?
}

assert() {
  local name=$1 want=$2 got
  got=$(cat "$work/logs/argv.log")
  if [[ $rc -eq 0 && $got == "$want" ]]; then
    report "$name" 0
  else
    report "$name" 1 "rc=$rc got=$(printf %q "$got") want=$(printf %q "$want") err=$(cat "$work/logs/err" 2>/dev/null)"
  fi
}

dir=$work/fixtures/adir
md=$work/fixtures/note.md
md_upper=$work/fixtures/NOTE.MD
ok=$work/fixtures/ok.json
bad=$work/fixtures/bad.json
big=$work/fixtures/big.json
txt=$work/fixtures/readme.txt
pdf=$work/fixtures/doc.pdf
png=$work/fixtures/sample.png
zip=$work/fixtures/sample.zip
tgz=$work/fixtures/sample.tar.gz

run "$STYLE" "" "" "" "$dir"
assert "preview directory -> eza" "eza --tree -L 2 --color=always --icons -- $dir"

run "$STYLE" 100 40 "" "$md"
assert "preview .md -> glow" "glow -s $STYLE -w 100 -- $md"

run "$STYLE" 100 40 "" "$md_upper"
assert "preview .MD (case-insensitive) -> glow" "glow -s $STYLE -w 100 -- $md_upper"

run "$STYLE" "" "" "" "$ok"
assert "preview .json -> jq" "jq -C . -- $ok"

run "$STYLE" "" "" "" "$bad"
assert "preview bad .json -> capped bat fallback" "jq -C . -- $bad
bat --color=always --style=numbers,changes --line-range :200 -- $bad"

run "$STYLE" "" "" "" "$big"
assert "preview large .json (>1 MiB) -> capped bat (skips jq)" "bat --color=always --style=numbers,changes --line-range :200 -- $big"

run "$STYLE" 100 40 "" "$png"
assert "preview image -> chafa" "chafa -s 100x40 -- $png"

run "$STYLE" "" "" "" "$pdf"
assert "preview pdf -> pdftotext --" "pdftotext -l 3 -- $pdf -"

run "$STYLE" "" "" "" "$zip"
assert "preview archive -> 7zz l -p\"\" --" "7zz l -p -- $zip"

run "$STYLE" "" "" "" "$tgz"
assert "preview tarball -> bsdtar" "bsdtar -tvf $tgz"

run "$STYLE" "" "" "" "$txt"
assert "preview other -> capped bat" "bat --color=always --style=numbers,changes --line-range :200 -- $txt"

run "$STYLE" "" "" "" --pager "$txt"
assert "pager other -> uncapped bat" "bat --paging=always -- $txt"

run "$STYLE" "" "" block --open "$txt"
assert "open inside Rex -> rex open" "rex open $txt"

# REX_BLOCK set but rex binary not on PATH falls back to open.
rc=0
: >"$work/logs/argv.log"
env PATH="$work/bin-norex:/usr/bin:/bin" STUB_LOG="$work/logs" \
  REX_BLOCK=block TMPDIR="$work/tmp" \
  bash "$FVIEW" --open "$txt" >/dev/null 2>"$work/logs/err" || rc=$?
assert "open inside Rex without rex binary -> open fallback" "open $txt"

# Leading-dash relative path is anchored with ./.
run "$STYLE" "" "" "" --open -- -dash.txt
assert "leading-dash relative path anchored with ./" "open ./-dash.txt"

# Pager archive passes -p"" -- and handles producer SIGPIPE (141).
STUB_141=7zz run "$STYLE" "" "" "" --pager "$zip"
assert "pager archive -> 7zz -p\"\" -- | less (SIGPIPE ok)" "7zz l -p -- $zip
less -R"

# --rev checks mode 700 on tmproot, cleans up on pager, and falls back to REV^.
run "$STYLE" "" "" "" --pager --rev abc123 docs/a.md
got=$(cat "$work/logs/argv.log")
line1=$(printf '%s\n' "$got" | sed -n 1p)
line2=$(printf '%s\n' "$got" | sed -n 2p)
if [[ $rc -eq 0 && $line1 == "git show abc123:docs/a.md" && $line2 == "glow -p -s $STYLE -- $work/tmp/fview-$UID_N/"*"/a.md" ]] &&
  [[ -z $(find "$work/tmp/fview-$UID_N" -mindepth 1 -maxdepth 1) ]]; then
  report "pager --rev -> git show, glow, temp cleaned" 0
else
  report "pager --rev -> git show, glow, temp cleaned" 1 "rc=$rc got=$(printf %q "$got")"
fi

# Leading-dash --rev is rejected before calling git rev-parse.
run "$STYLE" "" "" "" --pager --rev --help docs/a.md
if [[ $rc -eq 1 && ! -s $work/logs/argv.log ]] && grep -q 'not a valid commit' "$work/logs/err"; then
  report "--rev rejects leading-dash revision" 0
else
  report "--rev rejects leading-dash revision" 1 "rc=$rc err=$(cat "$work/logs/err" 2>/dev/null)"
fi

# Symlink tmproot is refused.
rm -rf "$work/tmp/fview-$UID_N"
mkdir -p "$work/target"
ln -s "$work/target" "$work/tmp/fview-$UID_N"
run "$STYLE" "" "" "" --pager --rev abc123 docs/a.md
if [[ $rc -eq 1 && ! -s $work/logs/argv.log ]] && grep -q 'refusing symlink temp root' "$work/logs/err"; then
  report "--rev refuses symlink temp root" 0
else
  report "--rev refuses symlink temp root" 1 "rc=$rc err=$(cat "$work/logs/err" 2>/dev/null)"
fi
rm -f "$work/tmp/fview-$UID_N"

# --rev deleted in REV falls back to REV^.
run "$STYLE" "" "" "" --pager --rev del docs/c.md
if [[ $rc -eq 0 ]] && grep -q 'deleted in del; showing del^' "$work/logs/err"; then
  report "--rev deleted path falls back to REV^" 0
else
  report "--rev deleted path falls back to REV^" 1 "rc=$rc err=$(cat "$work/logs/err" 2>/dev/null)"
fi

# --open --rev keeps temp file for async opener.
run "$STYLE" "" "" "" --open --rev abc123 img/b.png
line2=$(sed -n 2p "$work/logs/argv.log")
if [[ $rc -eq 0 && $line2 == "open $work/tmp/fview-$UID_N/"*"/b.png" && -f ${line2#open } ]]; then
  report "--open --rev keeps temp copy for async opener" 0
else
  report "--open --rev keeps temp copy for async opener" 1 "rc=$rc line2=$line2"
fi

echo "1..$n"
if [[ $fails -ne 0 ]]; then
  echo "FAILED: $fails/$n" >&2
  exit 1
fi
echo "PASS: $n/$n"
