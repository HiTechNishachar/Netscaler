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

nsupdate() {
    local repo="HiTechNishachar/Netscaler"
    local branch="main"
    local subdir="ns_toolkit"
    local update_bashrc=0

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsupdate [-b <branch>] [--with-bashrc]"
                echo ""
                echo "What it does:"
                echo "  Pulls the latest NetScaler Analysis Toolkit directly from GitHub:"
                echo "    https://github.com/HiTechNishachar/Netscaler/tree/main/ns_toolkit"
                echo "  Supports BOTH loose .sh files in ns_toolkit/ AND ns_toolkit_complete_v3.zip."
                echo "  Validates every downloaded script (bash -n, zero CRLF, zero broken \\, FreeBSD"
                echo "  mktemp safety) BEFORE replacing anything, then sets permissions and reloads."
                echo ""
                echo "Options:"
                echo "  -b <branch>     Pull from a specific GitHub branch (default: main)."
                echo "  --with-bashrc   Also back up and update ~/.bashrc from bashrc_loader.sh."
                echo ""
                echo "Examples:"
                echo "  nsupdate                 -> Pull latest main into $_NS_TOOLKIT_DIR & reload"
                echo "  nsupdate --with-bashrc   -> Update toolkit modules AND ~/.bashrc"
                return 0
                ;;
            -b|--branch)
                if [ -z "$2" ]; then echo "[ERROR] -b requires a branch name."; return 1; fi
                branch="$2"; shift 2 ;;
            --with-bashrc)
                update_bashrc=1; shift ;;
            *)
                echo "[ERROR] Unknown option: $1 (run 'nsupdate -h' for usage)"; return 1 ;;
        esac
    done

    if [ ! -w "$_NS_TOOLKIT_DIR" ]; then
        echo -e "\e[31m[ERROR] No write permission on $_NS_TOOLKIT_DIR (only the toolkit owner can run nsupdate).\e[0m"
        return 1
    fi

    local url="https://github.com/${repo}/archive/refs/heads/${branch}.tar.gz"
    local tmp_dir
    tmp_dir=$(mktemp -d "/tmp/ns_update.XXXXXX") || { echo "[ERROR] mktemp failed."; return 1; }
    local archive="$tmp_dir/repo.tar.gz"

    echo -e "\n\e[1;36m[*] Pulling latest toolkit from GitHub (${repo} @ ${branch})...\e[0m"
    local dl_rc=1
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$archive"
        dl_rc=$?
    elif command -v fetch >/dev/null 2>&1; then
        fetch -qo "$archive" "$url"
        dl_rc=$?
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$archive" "$url"
        dl_rc=$?
    else
        echo "[ERROR] Neither curl, fetch, nor wget is installed on this host."
        rm -rf "$tmp_dir"
        return 1
    fi

    if [ "$dl_rc" -ne 0 ] || [ ! -s "$archive" ]; then
        echo -e "\e[31m[ERROR] Download failed (rc=$dl_rc) from: $url\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    mkdir -p "$tmp_dir/ext"
    if ! tar -xf "$archive" -C "$tmp_dir/ext" 2>/dev/null; then
        echo -e "\e[31m[ERROR] Failed to extract downloaded GitHub archive.\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    # Locate ns_toolkit/ directory inside extracted repo
    local tk_src=""
    tk_src=$(find "$tmp_dir/ext" -maxdepth 3 -type d -name "$subdir" 2>/dev/null | head -n 1)
    [ -z "$tk_src" ] && tk_src="$tmp_dir/ext"

    # If repo stores ns_toolkit_complete_v3.zip instead of loose .sh files, extract the zip automatically
    local stage_dir="$tk_src"
    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        local zf
        zf=$(find "$tk_src" -maxdepth 2 -type f -name "ns_toolkit*.zip" 2>/dev/null | head -n 1)
        if [ -n "$zf" ]; then
            echo "[*] Found archive $(basename "$zf") inside ${subdir}/ -- extracting..."
            mkdir -p "$tmp_dir/zip_ext"
            if ! { unzip -qo -d "$tmp_dir/zip_ext" "$zf" 2>/dev/null || tar -xf "$zf" -C "$tmp_dir/zip_ext" 2>/dev/null; }; then
                echo -e "\e[31m[ERROR] Failed to extract $zf\e[0m"
                rm -rf "$tmp_dir"
                return 1
            fi
            local found_ld
            found_ld=$(find "$tmp_dir/zip_ext" -maxdepth 3 -type f -name "load_toolkit.sh" 2>/dev/null | head -n 1)
            [ -n "$found_ld" ] && stage_dir="$(dirname "$found_ld")"
        fi
    fi

    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        echo -e "\e[31m[ERROR] Could not locate load_toolkit.sh in ${repo}/${subdir} (branch: ${branch}).\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    # Pre-install safety gate: validate every .sh file BEFORE touching ~/.ns_toolkit/
    echo "[*] Running pre-install hygiene & syntax checks..."
    local f fn bad=0 mod_cnt=0
    for f in "$stage_dir/load_toolkit.sh" "$stage_dir"/[0-9][0-9]_*.sh; do
        [ -f "$f" ] || continue
        fn="${f##*/}"
        [ "$fn" != "load_toolkit.sh" ] && mod_cnt=$((mod_cnt + 1))
        if ! bash -n "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: bash -n syntax error"
            bad=$((bad + 1))
        elif grep -q $'\r' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: Windows CRLF (\\r) detected"
            bad=$((bad + 1))
        elif grep -qE '\\[[:space:]]+$' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: broken backslash continuation"
            bad=$((bad + 1))
        elif [ "$fn" != "load_toolkit.sh" ] && grep -qE 'mktemp[[:space:]].*XXXXXX\.' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: FreeBSD-incompatible mktemp suffix"
            bad=$((bad + 1))
        fi
    done

    if [ "$mod_cnt" -eq 0 ] || [ "$bad" -gt 0 ]; then
        echo -e "\e[31m[ABORT] Pre-install validation failed (modules=$mod_cnt, errors=$bad). Existing toolkit untouched.\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    # Prune retired/renamed numbered modules before copying new ones
    local old_m old_bn
    for old_m in "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$old_m" ] || continue
        old_bn="${old_m##*/}"
        if [ ! -f "$stage_dir/$old_bn" ]; then
            echo "  [*] Pruning retired module: $old_bn"
            rm -f "$old_m"
        fi
    done

    # Install verified files
    cp "$stage_dir/load_toolkit.sh" "$_NS_TOOLKIT_DIR/"
    cp "$stage_dir"/[0-9][0-9]_*.sh "$_NS_TOOLKIT_DIR/"
    [ -f "$stage_dir/ns_dryrun_test.sh" ] && cp "$stage_dir/ns_dryrun_test.sh" "$_NS_TOOLKIT_DIR/"

    if [ "$update_bashrc" -eq 1 ] && [ -f "$stage_dir/bashrc_loader.sh" ]; then
        cp "$HOME/.bashrc" "$HOME/.bashrc.bak.$(date +%Y%m%d_%H%M%S)" 2>/dev/null || true
        cp "$stage_dir/bashrc_loader.sh" "$HOME/.bashrc"
        echo "[*] Updated ~/.bashrc (previous copy backed up)."
    fi

    chmod -R a+rX "$_NS_TOOLKIT_DIR" 2>/dev/null || true
    rm -rf "$tmp_dir"

    echo -e "\e[32m[OK] Updated $((mod_cnt + 1)) toolkit file(s) from GitHub (${repo} @ ${branch}).\e[0m"
    nsreload -q
    nscheck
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
