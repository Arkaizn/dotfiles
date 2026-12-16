# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="alanpeabody"

plugins=(git zsh-autosuggestions zsh-syntax-highlighting)

source $ZSH/oh-my-zsh.sh

# Path to user specific tools
export PATH="$HOME/.local/bin:$PATH"

# User configuration
export LANG=de_CH.UTF-8
export EDITOR='vim'

alias ff='clear && fastfetch' 

wal -R -n > /dev/null 2>&1
# Outside a graphical session (herdr panes restored at login, tty, ssh)
# fastfetch looks for displays through libdrm and opens /dev/dri/card1. Before
# niri is up that makes it DRM master, and niri then starts without a screen
# ("Device or resource busy") until a VT switch. sysfs-only never opens it.
if [[ -n $WAYLAND_DISPLAY || -n $DISPLAY ]]; then
    ff
else
    clear && fastfetch --ds-force-drm sysfs-only
fi
