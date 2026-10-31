# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"
export PATH="$HOME/.local/bin:$PATH"

# Set name of the theme to load.
# Look in ~/.oh-my-zsh/themes/
# Optionally, if you set this to "random", it'll load a random theme each
# time that oh-my-zsh is loaded.
ZSH_THEME="gentoo"

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion. Case
# sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment the following line to disable bi-weekly auto-update checks.
# DISABLE_AUTO_UPDATE="true"

# Uncomment the following line to change how often to auto-update (in days).
# export UPDATE_ZSH_DAYS=13

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# The optional three formats: "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Check the READMEs in ~/.oh-my-zsh/plugins/
plugins=(
    git mercurial colored-man-pages colorize command-not-found
    conda-zsh-completion pip sudo themes z copyfile dirhistory extract
    zsh-syntax-highlighting
)

# User configuration

# export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
# export MANPATH="/usr/local/man:$MANPATH"

HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000
setopt append_history
setopt extended_history
setopt hist_expire_dups_first
setopt hist_ignore_all_dups
setopt hist_ignore_space
setopt hist_reduce_blanks
setopt inc_append_history
setopt share_history

export FZF_DEFAULT_COMMAND='rg --files --hidden --glob "!.git/*" --glob "!sources/*" --glob "!vim/*" --glob "!tmux/*" --glob "!node_modules/*" --glob "!build/*" --glob "!dist/*"'
if (( $+commands[fd] )); then
    export FZF_CTRL_T_COMMAND='fd --type d --hidden --exclude .git --exclude sources --exclude node_modules --exclude build --exclude dist'
elif (( $+commands[fdfind] )); then
    export FZF_CTRL_T_COMMAND='fdfind --type d --hidden --exclude .git --exclude sources --exclude node_modules --exclude build --exclude dist'
else
    export FZF_CTRL_T_COMMAND='find . -type d -not -path "*/.git/*" -not -path "*/sources/*" -not -path "*/node_modules/*" -not -path "*/build/*" -not -path "*/dist/*"'
fi
export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border'

if [ -f "$ZSH/oh-my-zsh.sh" ]; then
    source "$ZSH/oh-my-zsh.sh"
fi

if [[ -o interactive && -t 0 && -t 1 && -z "${CONFIGS_SKIP_ZSH_THEME_PICKER:-}" ]] &&
    [[ -d "$ZSH/themes" ]] && command -v select-config >/dev/null 2>&1; then
    zsh_theme_picker_seen="${XDG_STATE_HOME:-$HOME/.local/state}/configs/zsh-theme-picker-seen"
    if [[ ! -e "$zsh_theme_picker_seen" ]]; then
        mkdir -p "${zsh_theme_picker_seen:h}"
        : > "$zsh_theme_picker_seen"
        select-config --zsh-theme
    fi
    unset zsh_theme_picker_seen
fi

if command -v fzf >/dev/null 2>&1; then
    eval "$(fzf --zsh)"
fi

export LESS='-Ri'
export PATH="$PATH:$HOME/.cargo/bin"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='mvim'
# fi

export EDITOR='vim'
export GIT_EDITOR="$EDITOR"
export DIFF_TOOL='vimdiff'
export GIT_DIFF_TOOL="$DIFF_TOOL"

# Compilation flags
# export ARCHFLAGS="-arch x86_64"

# ssh
# export SSH_KEY_PATH="~/.ssh/dsa_id"

# Set personal aliases, overriding those provided by oh-my-zsh libs,
# plugins, and themes. Aliases can be placed here, though oh-my-zsh
# users are encouraged to define aliases within the ZSH_CUSTOM folder.
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"
#
alias grep='grep --color=always'
alias vi='vim'
alias sl='sl -e -a -F'
alias minicom='minicom --wrap --color=on'
if (( ! $+commands[bat] && $+commands[batcat] )); then
    alias bat='batcat'
fi

if [ -r "$HOME/.config/configs/nvm-env.sh" ]; then
    source "$HOME/.config/configs/nvm-env.sh"
fi
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [ -s "$NVM_DIR/nvm.sh" ]; then
    source "$NVM_DIR/nvm.sh" --no-use
    nvm use --silent default >/dev/null || {
        printf '%s\n' 'NVM: default Node version is missing; run nvm install and nvm alias default VERSION.' >&2
    }
fi
if [ -s "$NVM_DIR/bash_completion" ]; then
    source "$NVM_DIR/bash_completion"
fi

if [ -r "$HOME/.zshrc.local" ]; then
    source "$HOME/.zshrc.local"
fi

if [[ -o interactive ]] &&
    command -v fortune >/dev/null 2>&1 &&
    command -v cowsay >/dev/null 2>&1; then
    fortune | cowsay
fi
