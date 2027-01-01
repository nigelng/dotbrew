# rexdev [-w BRANCH [-s]] [dir]: Claude Code in this Rex pane plus the dev
# floats from dev_layout (~/.config/rex/init.lua): Changes (lazygit), Terminal
# and File Tree (yazi); cmd+shift+g/t/e toggle them.
# -w BRANCH opens it in a new Rex tab on a git worktree at
# <repo>.worktrees/<branch> (created if missing); -s uses a new session.

rexdev() {
  local wt_branch="" new_session=0 opt OPTARG OPTIND=1
  local usage="usage: rexdev [-w branch [-s]] [dir]
  -w BRANCH  open in a new Rex tab on a worktree at <repo>.worktrees/<branch>
  -s         with -w, open a new Rex session instead of a tab
  -h         show this help"
  [[ ${1:-} == --help ]] && { print -r -- "$usage"; return 0; }
  while getopts "w:sh" opt; do
    case $opt in
      w) wt_branch=$OPTARG ;;
      s) new_session=1 ;;
      h) print -r -- "$usage"; return 0 ;;
      *) print -u2 -r -- "$usage"; return 2 ;;
    esac
  done
  shift $((OPTIND - 1))
  (( $# > 1 )) && { print -u2 -r -- "$usage"; return 2; }
  (( new_session )) && [[ -z $wt_branch ]] && { print -u2 "rexdev: -s needs -w branch"; return 2; }
  (( $+commands[claude] )) || { print -u2 "rexdev: claude is not installed"; return 1; }
  (( $+commands[rex] )) || { print -u2 "rexdev: rex is not installed"; return 1; }
  local dir=${1:-$PWD}; dir=${dir:A}
  [[ -n $REX_BLOCK ]] || { print -u2 "rexdev: run inside a Rex pane"; return 1; }
  [[ -d $dir ]] || { print -u2 "rexdev: not a directory: $dir"; return 1; }
  if [[ -n $wt_branch ]]; then
    # Rejects names git would read as options or that escape .worktrees/ (..).
    if [[ $wt_branch == -* ]] || ! git check-ref-format --branch "$wt_branch" >/dev/null; then
      print -u2 "rexdev: invalid branch name: $wt_branch"
      return 2
    fi
    local common repo wt
    common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir) || return
    repo=${common:h}
    wt="${repo:h}/${repo:t}.worktrees/${wt_branch//\//-}"
    if [[ -d $wt ]]; then
      local cur
      cur=$(git -C "$wt" symbolic-ref --quiet --short HEAD)
      if [[ $cur != "$wt_branch" ]]; then
        print -u2 "rexdev: $wt is on branch ${cur:-(detached)}, not $wt_branch"
        return 1
      fi
    else
      if git -C "$repo" show-ref --verify --quiet "refs/heads/$wt_branch"; then
        git -C "$repo" worktree add -- "$wt" "$wt_branch" || return
      else
        git -C "$repo" worktree add -b "$wt_branch" -- "$wt" || return
      fi
    fi
    if (( new_session )); then
      rex session new "$wt_branch" --window "$wt_branch" --cwd "$wt" -- zsh -ic "rexdev; exec zsh"
    else
      rex window new "$wt_branch" --cwd "$wt" -- zsh -ic "rexdev; exec zsh"
    fi
    return
  fi
  cd -- "$dir" || return
  rex block rename "$REX_BLOCK" claude || return
  # A missing layout is not fatal: warn and still start the agent.
  rex do dev_layout -s "$REX_BLOCK" -b "$REX_BLOCK" "dir=$dir" >/dev/null ||
    print -u2 "rexdev: dev_layout failed (try: rex config reload)"
  claude
}
