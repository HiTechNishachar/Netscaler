# ====================================================================
# NETSCALER ANALYSIS TOOLKIT - PERSONAL ~/.bashrc LOADER (FreeBSD)
# ====================================================================
# Install as: ~/.bashrc
# Interactive shell guard (prevents banner/output from breaking scp/sftp/rsync/WinSCP)
case $- in *i*) ;; *) return 0 ;; esac

# FreeBSD environment & colors
export BLOCKSIZE=K
export CLICOLOR=1
export LSCOLORS='ExGxFxdxCxDxDxhbadExEx'
export LESS='-R -M -i'
export LESSHISTFILE=-

# History & Readline upgrades (Up/Down prefix search + live multi-tab sync)
export HISTSIZE=50000
export HISTFILESIZE=100000
export HISTCONTROL=ignoreboth:erasedups
export HISTTIMEFORMAT='%F %T  '
export HISTIGNORE='ls:ll:la:lt:h:c:clear:pwd:cd:cd ..:..:bg:fg:exit'
shopt -s histappend cmdhist checkwinsize cdspell dirspell globstar extglob no_empty_cmd_completion hostcomplete 2>/dev/null

bind 'set bell-style visible'            2>/dev/null
bind 'set completion-ignore-case on'     2>/dev/null
bind 'set show-all-if-ambiguous on'      2>/dev/null
bind 'set colored-stats on'              2>/dev/null
bind 'set visible-stats on'              2>/dev/null
bind 'set mark-symlinked-directories on' 2>/dev/null
bind '"\e[A": history-search-backward'   2>/dev/null
bind '"\e[B": history-search-forward'    2>/dev/null
bind '"\e[1;5C": forward-word'           2>/dev/null
bind '"\e[1;5D": backward-word'          2>/dev/null
stty -ixon 2>/dev/null

# FreeBSD checksum equivalents & colored grep/diff
if ! command -v md5sum >/dev/null 2>&1 && command -v md5 >/dev/null 2>&1; then alias md5sum='md5 -r'; fi
if ! command -v sha1sum >/dev/null 2>&1 && command -v sha1 >/dev/null 2>&1; then alias sha1sum='sha1 -r'; fi
if ! command -v sha256sum >/dev/null 2>&1 && command -v sha256 >/dev/null 2>&1; then alias sha256sum='sha256 -r'; fi
alias grep='grep --color=auto'
alias egrep='egrep --color=auto'
alias fgrep='fgrep --color=auto'
if diff --color=auto /dev/null /dev/null >/dev/null 2>&1; then alias diff='diff --color=auto'; fi

# Load modular NetScaler Analysis Toolkit
if [ -r "$HOME/.ns_toolkit/load_toolkit.sh" ]; then
    source "$HOME/.ns_toolkit/load_toolkit.sh"
fi
