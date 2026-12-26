# ~/.bashrc: executed by bash(1) for non-login shells.
# see /usr/share/doc/bash/examples/startup-files (in the package bash-doc)
# for examples

# If not running interactively, don't do anything
case $- in
    *i*) ;;
      *) return;;
esac

# Attach tmux only for an interactive terminal login outside an existing session.
if [ -z "${TMUX:-}" ] && [ -z "${vscode:-}" ] && [ -t 0 ] && [ -t 1 ] && command -v tmux >/dev/null 2>&1; then
    exec tmux -2 new-session -A -s "$(id -un)"
fi

# Ensure TERM matches tmux default-terminal setting
if [ -n "${TMUX:-}" ] && [ "${TERM:-}" != "tmux-256color" ]; then
    export TERM=tmux-256color
fi

# don't put duplicate lines or lines starting with space in the history.
# See bash(1) for more options
HISTCONTROL=ignoreboth

# append to the history file, don't overwrite it
shopt -s histappend

# for setting history length see HISTSIZE and HISTFILESIZE in bash(1)
HISTSIZE=1000
HISTFILESIZE=2000

# check the window size after each command and, if necessary,
# update the values of LINES and COLUMNS.
shopt -s checkwinsize

# If set, the pattern "**" used in a pathname expansion context will
# match all files and zero or more directories and subdirectories.
#shopt -s globstar

# make less more friendly for non-text input files, see lesspipe(1)
#[ -x /usr/bin/lesspipe ] && eval "$(SHELL=/bin/sh lesspipe)"

# set variable identifying the chroot you work in (used in the prompt below)
if [ -z "${debian_chroot:-}" ] && [ -r /etc/debian_chroot ]; then
    debian_chroot=$(cat /etc/debian_chroot)
fi

# set a fancy prompt (non-color, unless we know we "want" color)
case "$TERM" in
    xterm-color|*-256color) color_prompt=yes;;
esac

# uncomment for a colored prompt, if the terminal has the capability; turned
# off by default to not distract the user: the focus in a terminal window
# should be on the output of commands, not on the prompt
force_color_prompt=yes

if [ -n "$force_color_prompt" ]; then
    if [ -x /usr/bin/tput ] && tput setaf 1 >&/dev/null; then
        # We have color support; assume it's compliant with Ecma-48
        # (ISO/IEC-6429). (Lack of such support is extremely rare, and such
        # a case would tend to support setf rather than setaf.)
        color_prompt=yes
    else
        color_prompt=
    fi
fi

if [ "$color_prompt" = yes ]; then
    PS1='${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w \$\[\033[00m\] '
else
    PS1='${debian_chroot:+($debian_chroot)}\u@\h:\w\$ '
fi
unset color_prompt force_color_prompt

# If this is an xterm set the title to user@host:dir
case "$TERM" in
xterm*|rxvt*)
    PS1="\[\e]0;${debian_chroot:+($debian_chroot)}\u@\h: \w\a\]$PS1"
    ;;
*)
    ;;
esac

# colored GCC warnings and errors
export GCC_COLORS='error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01'

# Alias definitions.
# You may want to put all your additions into a separate file like
# ~/.bash_aliases, instead of adding them here directly.
# See /usr/share/doc/bash-doc/examples in the bash-doc package.

if [ -f ~/.bash_aliases ]; then
    # shellcheck source=/dev/null
    . ~/.bash_aliases
fi

# enable programmable completion features (you don't need to enable
# this, if it's already enabled in /etc/bash.bashrc and /etc/profile
# sources /etc/bash.bashrc).
if ! shopt -oq posix; then
    if [ -f /usr/share/bash-completion/bash_completion ]; then
        # shellcheck source=/dev/null
        . /usr/share/bash-completion/bash_completion
    elif [ -f /etc/bash_completion ]; then
        # shellcheck source=/dev/null
        . /etc/bash_completion
    fi
fi

if [ -f ~/.bash_exports ]; then
    # shellcheck source=/dev/null
    . ~/.bash_exports
fi

if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck source=/dev/null
    . "$HOME/.cargo/env"
fi

if [ -d "$HOME/.nvm" ]; then
    export NVM_DIR="$HOME/.nvm"
    if [ -s "$NVM_DIR/nvm.sh" ]; then
        # shellcheck source=/dev/null
        . "$NVM_DIR/nvm.sh"
    fi
    if [ -s "$NVM_DIR/bash_completion" ]; then
        # shellcheck source=/dev/null
        . "$NVM_DIR/bash_completion"
    fi
fi

_bash_scripts_root=""
for _candidate in "${SOURCE_REPOS:-$HOME/sources/repos}/shmuelie/bash-scripts/main" "$HOME/.local/share/bash-scripts"; do
    if [ -d "$_candidate/lib" ] || [ -d "$_candidate/completions" ]; then
        _bash_scripts_root="$_candidate"
        break
    fi
done
unset _candidate
if [ -n "$_bash_scripts_root" ]; then
    if [ -f "$_bash_scripts_root/lib/git/worktree-navigation.sh" ]; then
        # shellcheck source=/dev/null
        . "$_bash_scripts_root/lib/git/worktree-navigation.sh" "$_bash_scripts_root"
    fi
    if [ -f "$_bash_scripts_root/completions/bash/shm-git-completion.bash" ]; then
        # shellcheck source=/dev/null
        . "$_bash_scripts_root/completions/bash/shm-git-completion.bash"
    fi
fi
unset _bash_scripts_root

# Clear any lingering OSC 9;4 progress bar before displaying a new bash prompt
if [ -n "${TMUX:-}" ]; then
    _tmux_clear_osc94() {
        local rc=$?
        printf '\033]9;4;0\033\134'
        return "$rc"
    }
    case ";${PROMPT_COMMAND:-};" in
        *";_tmux_clear_osc94;"*) ;;
        *) PROMPT_COMMAND="_tmux_clear_osc94${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
    esac
fi
