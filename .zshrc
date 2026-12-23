# Shell Initialization
export XDG_CONFIG_HOME="$HOME/.config"
export STARSHIP_CONFIG="$HOME/.config/starship.toml"
export TMUX_CONF="$HOME/.config/tmux/tmux.conf"
export EDITOR="nvim"

[ -d /opt/homebrew/bin ] && export PATH="/opt/homebrew/bin:$PATH"
[ -d "$HOME/bin" ] && export PATH="$PATH:$HOME/bin"
[ -d "$HOME/.local/bin" ] && export PATH="$HOME/.local/bin:$PATH"

command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh)"

# NVM
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

# FZF
command -v fzf >/dev/null 2>&1 && source <(fzf --zsh) 2>/dev/null || true

# Completions
[ -d "$HOME/.docker/completions" ] && FPATH="$HOME/.docker/completions:$FPATH"
autoload -Uz compinit
compinit -C

# Modern CLI polish (guarded if installed)
if command -v eza >/dev/null 2>&1; then
  alias ls='eza --icons=auto --group-directories-first'
  alias ll='eza -la --icons=auto --group-directories-first --git'
  alias lt='eza --tree --level=2 --icons=auto'
else
  alias ls='ls --color=auto'
  alias ll='ls -lah --color=auto'
fi
command -v bat >/dev/null 2>&1 && alias cat='bat --paging=never'
command -v fastfetch >/dev/null 2>&1 && alias ff='fastfetch'

# Yazi wrapper that changes cwd on exit
function y() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && builtin cd -- "$cwd"
  rm -f -- "$tmp"
}

alias theme='~/.config/theme/theme'
