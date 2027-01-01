# Shared zsh setup, sourced from the top of ~/.zshrc by setup.sh. Keep
# work-specific or private lines in ~/.zshrc, below the dotbrew block.

if [[ -z $HOMEBREW_PREFIX ]]; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    export HOMEBREW_PREFIX=/opt/homebrew
    export HOMEBREW_CELLAR=/opt/homebrew/Cellar
    export HOMEBREW_REPOSITORY=/opt/homebrew
    path=(/opt/homebrew/bin /opt/homebrew/sbin $path)
    fpath=(/opt/homebrew/share/zsh/site-functions $fpath)
  elif [[ -x /usr/local/bin/brew ]]; then
    export HOMEBREW_PREFIX=/usr/local
    export HOMEBREW_CELLAR=/usr/local/Cellar
    export HOMEBREW_REPOSITORY=/usr/local/Homebrew
    path=(/usr/local/bin /usr/local/sbin $path)
    fpath=(/usr/local/share/zsh/site-functions $fpath)
  fi
fi
path=("$HOME/.local/bin" $path)
typeset -U path fpath

# direnv first: it may print, and p10k's instant prompt must come after output.
export DIRENV_LOG_FORMAT=
(( $+commands[direnv] )) && emulate zsh -c "$(direnv export zsh)"

# Build zimfw's init.zsh when it is missing or old, and say so when that is not
# possible. Also before the instant prompt, because it may print.
ZIM_CONFIG_FILE="$HOME/.config/zsh/zimrc"
ZIM_HOME="$HOME/.local/share/zim"
() {
  local zimfw="$HOMEBREW_PREFIX/opt/zimfw/share/zimfw.zsh" repo=$1 problem
  if [[ -r $zimfw ]]; then
    [[ $ZIM_HOME/init.zsh -nt $ZIM_CONFIG_FILE ]] || source "$zimfw" init -q
    [[ -r $ZIM_HOME/init.zsh ]] || problem='zimfw modules are missing'
  elif grep -qs '^brew "zimfw"' "$repo/Brewfile"; then # no such line: opted out
    problem='zimfw is not installed'
  fi
  [[ -z $problem ]] || print -ru2 -- "dotbrew: $problem, so the G* git aliases are off. Fix: ${(q-)repo}/setup.sh dotfiles"
} "${${(%):-%x}:A:h:h:h:h}"

if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

export EDITOR=nvim VISUAL=nvim MANPAGER='nvim +Man!'
export EZA_CONFIG_DIR="$HOME/.config/eza"
export FNM_COREPACK_ENABLED=true
export FZF_DEFAULT_OPTS='--color=bg+:#313244,bg:#1e1e2e,fg:#cdd6f4,fg+:#cdd6f4,hl:#f38ba8,hl+:#f38ba8,spinner:#f5e0dc,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc,marker:#f5e0dc,prompt:#cba6f7'

HISTSIZE=10000 SAVEHIST=10000
setopt autocd extended_history share_history hist_ignore_dups hist_ignore_space
bindkey -e

# zimfw: G* git aliases, completion, terminal titles.
zstyle ':zim:git' aliases-prefix 'G'
[[ -r $HOMEBREW_PREFIX/opt/zimfw/share/zimfw.zsh && -r $ZIM_HOME/init.zsh ]] && source "$ZIM_HOME/init.zsh"

# Cache static tool init scripts keyed by resolved binary path + mtime so
# upgrades invalidate automatically without spawning 4 subprocesses per shell.
_dotbrew_source_cached() {
  local name=$1 bin=$2 cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotbrew"
  shift 2
  (( $+commands[$bin] )) || return 0
  local real=${commands[$bin]:A} cache="$cache_dir/$name.zsh" first='' tmp
  [[ -r $cache && ! -L $cache ]] && read -r first <"$cache"
  if [[ $first != "# $real" || $real -nt $cache ]]; then
    if [[ ! -L $cache_dir ]] && mkdir -p "$cache_dir" 2>/dev/null; then
      chmod 700 "$cache_dir" 2>/dev/null || true
      tmp="$cache.$$.tmp"
      if { print -r -- "# $real"; "$@"; } >"$tmp" 2>/dev/null && [[ -s $tmp ]]; then
        mv -f -- "$tmp" "$cache" 2>/dev/null || rm -f -- "$tmp"
      else
        rm -f -- "$tmp"
        return 0
      fi
    else
      eval "$("$@")"
      return
    fi
  fi
  [[ -r $cache && ! -L $cache ]] && source "$cache"
}
_dotbrew_vivid_init() {
  local c
  c=$(vivid generate catppuccin-mocha) && [[ -n $c ]] && print -r -- "export LS_COLORS=${(qq)c}"
}

_dotbrew_source_cached fzf fzf fzf --zsh
_dotbrew_source_cached zoxide zoxide zoxide init zsh
_dotbrew_source_cached direnv direnv direnv hook zsh
[[ -z ${LS_COLORS:-} ]] && _dotbrew_source_cached vivid vivid _dotbrew_vivid_init
unfunction _dotbrew_source_cached _dotbrew_vivid_init

(( $+commands[fnm] )) && eval "$(fnm env --use-on-cd --shell zsh)"

if (( $+commands[eza] )); then
  alias eza='eza --icons auto --git --group-directories-first --header'
  alias ls=eza ll='eza -l' la='eza -a' lt='eza --tree' lla='eza -la'
fi
alias vim=nvim vimdiff='nvim -d' cls=clear wo='cd ~/Workspaces' Gcg='git gc'
alias collect-garbage='brew cleanup --prune=all'

# yazi, changing to its last directory on quit.
y() {
  local tmp cwd
  tmp=$(mktemp -t yazi-cwd) || return
  {
    yazi "$@" --cwd-file="$tmp"
    cwd=$(<"$tmp")
    [[ -n $cwd && $cwd != "$PWD" && -d $cwd ]] && builtin cd -- "$cwd"
  } always {
    rm -f -- "$tmp"
  }
}

# lazygit, changing to its last repo or worktree on quit.
lg() {
  local tmp cwd
  tmp=$(mktemp -t lazygit-cwd) || return
  {
    LAZYGIT_NEW_DIR_FILE="$tmp" lazygit "$@"
    cwd=$(<"$tmp")
    [[ -n $cwd && $cwd != "$PWD" && -d $cwd ]] && builtin cd -- "$cwd"
  } always {
    rm -f -- "$tmp"
  }
}

[[ -n $REX_BIN_DIR && -d $REX_BIN_DIR ]] && path=("$REX_BIN_DIR" $path)
[[ -r "$HOME/.config/zsh/rexdev.zsh" ]] && source "$HOME/.config/zsh/rexdev.zsh"

for _f in zsh-autosuggestions zsh-syntax-highlighting zsh-history-substring-search; do
  [[ -r $HOMEBREW_PREFIX/share/$_f/$_f.zsh ]] && source "$HOMEBREW_PREFIX/share/$_f/$_f.zsh"
done
unset _f
if (( $+widgets[history-substring-search-up] )); then
  bindkey '^[[A' history-substring-search-up
  bindkey '^[[B' history-substring-search-down
  [[ -n ${terminfo[kcuu1]:-} ]] && bindkey "$terminfo[kcuu1]" history-substring-search-up
  [[ -n ${terminfo[kcud1]:-} ]] && bindkey "$terminfo[kcud1]" history-substring-search-down
fi
bindkey '^B' backward-word
bindkey '^F' forward-word

[[ -r $HOMEBREW_PREFIX/share/powerlevel10k/powerlevel10k.zsh-theme ]] &&
  source "$HOMEBREW_PREFIX/share/powerlevel10k/powerlevel10k.zsh-theme"
[[ -r ~/.p10k.zsh ]] && source ~/.p10k.zsh
true
