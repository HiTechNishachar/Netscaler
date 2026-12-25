# ====================================================================
# NETSCALER ANALYSIS TOOLKIT - SHAREABLE FULL-PATH LOADER
# ====================================================================
# Install as: ~/.ns_toolkit/load_toolkit.sh
#
# Friends on the same FreeBSD host can source this file directly:
#   source /home/brahmadatt.mishra/.ns_toolkit/load_toolkit.sh
#
# One-time host permission setup by owner:
#   chmod 711 ~ && chmod -R a+rX ~/.ns_toolkit
# ====================================================================

# Interactive shell guard (critical: never print output on scp/sftp/WinSCP)
case $- in *i*) ;; *) return 0 ;; esac

# Resolve the absolute path of this toolkit directory regardless of who sources it
_NS_TOOLKIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
export _NS_TOOLKIT_DIR
export _NS_TOOLKIT_VERSION="3.0-modular"

# Safe baseline aliases for colleagues who source this file without our ~/.bashrc
if ! command -v md5sum >/dev/null 2>&1 && command -v md5 >/dev/null 2>&1; then alias md5sum='md5 -r'; fi
if ! command -v sha1sum >/dev/null 2>&1 && command -v sha1 >/dev/null 2>&1; then alias sha1sum='sha1 -r'; fi
if ! command -v sha256sum >/dev/null 2>&1 && command -v sha256 >/dev/null 2>&1; then alias sha256sum='sha256 -r'; fi

# Auto-load numbered modules in deterministic order (00_core.sh -> 90_help.sh)
_ns_loaded_count=0
for _ns_mod in "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
    if [ -r "$_ns_mod" ]; then
        source "$_ns_mod"
        _ns_loaded_count=$((_ns_loaded_count + 1))
    fi
done
unset _ns_mod

nsreload() {
    case "$1" in
        -h|--help)
            echo "Usage: nsreload [-q]"
            echo ""
            echo "What it does:"
            echo "  Reloads all NetScaler Analysis Toolkit modules directly from:"
            echo "    $_NS_TOOLKIT_DIR"
            echo "  Works identically for both the owner and colleagues sharing the toolkit."
            echo ""
            echo "Options:"
            echo "  -q, --quiet   Reload modules silently without re-printing the ASCII banner."
            echo ""
            echo "Examples:"
            echo "  nsreload      -> Reload everything and display the banner."
            echo "  nsreload -q   -> Reload silently after a quick edit."
            return 0
            ;;
        -q|--quiet)
            _NS_QUIET_LOAD=1 source "$_NS_TOOLKIT_DIR/load_toolkit.sh"
            echo "[OK] Reloaded $_ns_loaded_count toolkit module(s) from $_NS_TOOLKIT_DIR"
            return 0
            ;;
    esac
    source "$_NS_TOOLKIT_DIR/load_toolkit.sh"
}

nscheck() {
    case "$1" in
        -h|--help)
            echo "Usage: nscheck"
            echo ""
            echo "What it does:"
            echo "  Runs three hygiene & syntax checks on load_toolkit.sh and every numbered"
            echo "  module inside $_NS_TOOLKIT_DIR:"
            echo "    1. bash -n syntax validation (catches typos/unclosed blocks)."
            echo "    2. Windows CRLF (\\r) byte scan (prevents FreeBSD parser failures)."
            echo "    3. Trailing-whitespace-after-backslash scan (prevents broken continuations)."
            echo "    4. FreeBSD mktemp template check (ensures XXXXXX is always at the end)."
            echo ""
            echo "Example:"
            echo "  nscheck       -> Verify all toolkit modules are clean before a shift."
            return 0
            ;;
    esac

    local f errors=0 checked=0
    echo -e "\n\e[1m=== [NETSCALER TOOLKIT HEALTH CHECK: $_NS_TOOLKIT_DIR] ===\e[0m"
    for f in "$_NS_TOOLKIT_DIR/load_toolkit.sh" "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$f" ] || continue
        checked=$((checked + 1))
        local name="${f##*/}"
        local issues=""
        if ! bash -n "$f" 2>/dev/null; then
            issues="${issues}[SYNTAX ERROR] "
        fi
        if grep -q $'\r' "$f" 2>/dev/null; then
            issues="${issues}[CRLF \\r FOUND] "
        fi
        if grep -qE '\\[[:space:]]+$' "$f" 2>/dev/null; then
            issues="${issues}[BROKEN \\ CONTINUATION] "
        fi
        if [ "$name" != "load_toolkit.sh" ] && grep -qE 'mktemp[[:space:]].*XXXXXX\.' "$f" 2>/dev/null; then
            issues="${issues}[FREEBSD MKTEMP SUFFIX] "
        fi
        if [ -z "$issues" ]; then
            printf "  \e[32m[OK]\e[0m   %s\n" "$name"
        else
            printf "  \e[31m[FAIL]\e[0m %-24s %s\n" "$name" "$issues"
            errors=$((errors + 1))
        fi
    done

    if [ "$checked" -eq 0 ]; then
        echo -e "  \e[31m[ERROR]\e[0m No toolkit modules found in $_NS_TOOLKIT_DIR"
        return 1
    elif [ "$errors" -eq 0 ]; then
        echo -e "\n\e[32m[PASS] All $checked file(s) passed syntax, LF line-ending, and parser checks.\e[0m\n"
        return 0
    else
        echo -e "\n\e[31m[FAIL] $errors of $checked file(s) need attention.\e[0m\n"
        return 1
    fi
}

# Print ASCII Banner & Author Credit (suppressed during 'rec' subshells or quiet reloads)
if [ "${_NS_QUIET_LOAD:-0}" != "1" ] && [ "${_NS_REC_ACTIVE:-0}" != "1" ]; then
    echo -e "\e[1;36m"
    cat << 'EOF'
================================================================================
  _   _      _   ____            _             _____           _ _    _ _
 | \ | | ___| |_/ ___|  ___ __ _| | ___ _ __  |_   _|__   ___ | | | _(_) |_
 |  \| |/ _ \ __\___ \ / __/ _` | |/ _ \ '__|   | |/ _ \ / _ \| | |/ / | __|
 | |\  |  __/ |_ ___) | (_| (_| | |  __/ |      | | (_) | (_) | |   <| | |_
 |_| \_|\___|\__|____/ \___\__,_|_|\___|_|      |_|\___/ \___/|_|_|\_\_|\__|

  ____            _                        ____        _   _
 | __ ) _ __ __ _| |__  _ __ ___   __ _   |  _ \  __ _| |_| |_
 |  _ \| '__/ _` | '_ \| '_ ` _ \ / _` |  | | | |/ _` | __| __|
 | |_) | | | (_| | | | | | | | | | (_| |  | |_| | (_| | |_| |_
 |____/|_|  \__,_|_| |_|_| |_| |_|\__,_|  |____/ \__,_|\__|\__|
================================================================================
EOF
    echo -e "\e[0m\e[1;33m  Crafted & Maintained by : Brahma Datt\e[0m"
    echo -e "\e[36m  Supported Bundles       :\e[0m ADC (VPX/MPX) | BLX | SDX (SVM+Dom0) | Console (ADM) | Agent"
    echo -e "\e[36m  Toolkit Path            :\e[0m $_NS_TOOLKIT_DIR ($_ns_loaded_count module(s) loaded)"
    echo -e "\e[36m  Read-Only Safeguard     :\e[0m Customer logs & .gz archives are NEVER modified in place"
    echo -e "\e[90m--------------------------------------------------------------------------------\e[0m"
    echo -e "\e[1;32m  Quick Start:\e[0m"
    echo "    nsusage           -> Full explanatory command guide & workflow examples"
    echo "    nsdeep -q         -> Fast WinSCP-ready dossier (works inside bundle OR case root)"
    echo "    nstriage -q       -> Rapid Phase 1 health & silent-killer scorecard"
    echo "    rec               -> Record your manual shell session to 06_session_rec.txt"
    echo "    lcsh              -> Live NetScaler CLI / FreeBSD troubleshooting cheat sheet"
    echo -e "\e[1;36m================================================================================\e[0m\n"
fi
unset _NS_QUIET_LOAD
