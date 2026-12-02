# User Zsh on Omarchy: reuse local packages, never clone on startup.
[[ -o interactive ]] || return 0

export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
HISTFILE="$HOME/.zsh_history"
HISTSIZE=1000000
SAVEHIST=$HISTSIZE
setopt appendhistory extendedhistory hist_ignore_dups interactivecomments no_nomatch

for _omarchy_fpath in /usr/share/zsh/site-functions "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/completions"; do
  [[ ! -d "$_omarchy_fpath" ]] || fpath=("$_omarchy_fpath" $fpath)
done
unset _omarchy_fpath
autoload -Uz compinit
compinit

alias gup='git pull --rebase'
alias gupa='git pull --rebase --autostash'
alias glg='GIT_PAGER="less -FRX" git log --stat'
alias gst='git status'
alias gco='git checkout'

for _omarchy_fzf in /usr/share/fzf/{completion,key-bindings}.zsh; do
  [[ ! -r "$_omarchy_fzf" ]] || source "$_omarchy_fzf"
done
unset _omarchy_fzf
if (( $+commands[zoxide] )); then
  eval "$(zoxide init zsh)"
  source "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/zoxide-history.zsh"
fi

if [[ -r /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme ]]; then
  source /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme
  if [[ -r "$HOME/.p10k.zsh" ]]; then
    source "$HOME/.p10k.zsh"
  else
    source "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/p10k.zsh"
  fi
fi

for _omarchy_zsh in /usr/share/zsh/plugins/zsh-{syntax-highlighting,history-substring-search}/zsh-{syntax-highlighting,history-substring-search}.zsh; do
  [[ ! -r "$_omarchy_zsh" ]] || source "$_omarchy_zsh"
done
unset _omarchy_zsh
if (( $+functions[history-substring-search-up] )); then
  bindkey $'\e[A' history-substring-search-up
  bindkey $'\e[B' history-substring-search-down
fi
