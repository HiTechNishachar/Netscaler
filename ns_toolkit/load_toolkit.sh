# ====================================================================
# NETSCALER ANALYSIS TOOLKIT - MODULAR LOADER (v3.6)
# ====================================================================
# Safe host permission setup by owner (strips group/world write):
#   chmod 711 ~ && chmod -R go-w,a+rX ~/.ns_toolkit && chmod 600 ~/.bashrc
# ====================================================================

# Interactive shell guard (critical: never print output on scp/sftp/WinSCP)
case $- in *i*) ;; *) return 0 ;; esac

# Resolve absolute toolkit directory regardless of caller CWD
_NS_TOOLKIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
export _NS_TOOLKIT_DIR
export _NS_TOOLKIT_VERSION="3.6-modular"

# Resolve real caller identity via kernel UID (never trust spoofable $USER)
_NS_CALLER="$(id -un 2>/dev/null || whoami 2>/dev/null || echo unknown)"
_NS_IS_OWNER=0
if [ -O "$_NS_TOOLKIT_DIR" ]; then
    _NS_IS_OWNER=1
    # Test-only privilege-drop hook (ONLY honored when real kernel EUID owns _NS_TOOLKIT_DIR)
    if [ -n "${_NS_TEST_SIMULATE_USER:-}" ]; then
        _NS_CALLER="$_NS_TEST_SIMULATE_USER"
        _NS_IS_OWNER=0
    fi
elif [ -r "$_NS_TOOLKIT_DIR/.owners" ] && grep -qxF "$_NS_CALLER" "$_NS_TOOLKIT_DIR/.owners" 2>/dev/null; then
    _NS_IS_OWNER=1
fi

# Ensure blind sticky drop-box (.usage_logs/ mode 1733) exists on owner load
if [ "$_NS_IS_OWNER" -eq 1 ] && [ -w "$_NS_TOOLKIT_DIR" ] && [ ! -d "$_NS_TOOLKIT_DIR/.usage_logs" ]; then
    mkdir -p "$_NS_TOOLKIT_DIR/.usage_logs" 2>/dev/null && chmod 1733 "$_NS_TOOLKIT_DIR/.usage_logs" 2>/dev/null || true
fi

# --------------------------------------------------------------------
# INTERNAL TAMPER-RESISTANT USAGE LOGGER WITH 100 KB AUTO-ROTATION
# --------------------------------------------------------------------
_ns_log_rotate() {
    local logf="$1" max_bytes=102400
    [ -f "$logf" ] || return 0
    local sz=0
    case "$(uname -s 2>/dev/null)" in
        FreeBSD|Darwin|OpenBSD|NetBSD)
            sz=$(stat -f %z "$logf" 2>/dev/null || echo 0)
            ;;
        *)
            sz=$(stat -c %s "$logf" 2>/dev/null || echo 0)
            ;;
    esac
    [ "${sz:-0}" -ge "$max_bytes" ] || return 0
    # Guard rotation inside 1733 sticky dir so non-owners only rotate files they own
    if [ -O "$logf" ] || [ "$_NS_IS_OWNER" -eq 1 ]; then
        rm -f "${logf}.3" 2>/dev/null || true
        [ -f "${logf}.2" ] && mv -f "${logf}.2" "${logf}.3" 2>/dev/null || true
        [ -f "${logf}.1" ] && mv -f "${logf}.1" "${logf}.2" 2>/dev/null || true
        mv -f "$logf" "${logf}.1" 2>/dev/null || true
    fi
}

_ns_audit_log() {
    local event="${1:-LOAD}" mode="${2:-OWNER}"
    local ldir="$_NS_TOOLKIT_DIR/.usage_logs"
    [ -d "$ldir" ] || return 0
    local logf="$ldir/${_NS_CALLER}.log"
    local ts dir_lbl
    ts=$(date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || date)
    dir_lbl=$(basename "$PWD" 2>/dev/null || echo "?")
    (
        umask 022
        _ns_log_rotate "$logf"
        printf '%s | user=%s | mode=%s | event=%s | dir=%s\n' "$ts" "$_NS_CALLER" "$mode" "$event" "$dir_lbl" >> "$logf"
    ) 2>/dev/null || true
}

# --------------------------------------------------------------------
# PRE-GATE ANTI-LOCKOUT UPDATER (STRICTLY OS DIRECTORY OWNER [ -O ])
# --------------------------------------------------------------------
if [ -O "$_NS_TOOLKIT_DIR" ] && [ -z "${_NS_TEST_SIMULATE_USER:-}" ]; then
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
                echo "What it does (owner-only, pull-only, zero tokens):"
                echo "  Pulls the latest NetScaler Analysis Toolkit from GitHub, validates every"
                echo "  script (bash -n, zero CRLF, zero broken \\, FreeBSD mktemp safety, and"
                echo "  anti-lockout owner check) BEFORE replacing live files, preserves local"
                echo "  .access_allow / .access_open_until / .owners / .usage_logs/, enforces"
                echo "  chmod -R go-w,a+rX (plus 1733 on .usage_logs/), prunes old backups, and reloads."
                echo ""
                echo "Options:"
                echo "  -b <branch>     Pull from a specific GitHub branch (default: main)."
                echo "  --with-bashrc   Also back up and update ~/.bashrc (chmod 600)."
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

    if [ ! -O "$_NS_TOOLKIT_DIR" ]; then
        echo -e "\e[31m[ERROR] Only the OS directory owner can run nsupdate on $_NS_TOOLKIT_DIR.\e[0m"
        return 1
    fi

    local url="https://github.com/${repo}/archive/refs/heads/${branch}.tar.gz"
    local tmp_dir
    tmp_dir=$(mktemp -d "/tmp/ns_update.XXXXXX") || { echo "[ERROR] mktemp failed."; return 1; }
    trap 'rm -rf "$tmp_dir"; trap - INT; return 130' INT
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
        rm -rf "$tmp_dir"; trap - INT
        return 1
    fi

    if [ "$dl_rc" -ne 0 ] || [ ! -s "$archive" ]; then
        echo -e "\e[31m[ERROR] Download failed (rc=$dl_rc) from: $url\e[0m"
        rm -rf "$tmp_dir"; trap - INT
        return 1
    fi

    mkdir -p "$tmp_dir/ext"
    if ! tar -xf "$archive" -C "$tmp_dir/ext" 2>/dev/null; then
        echo -e "\e[31m[ERROR] Failed to extract downloaded GitHub archive.\e[0m"
        rm -rf "$tmp_dir"; trap - INT
        return 1
    fi

    local tk_src=""
    tk_src=$(find "$tmp_dir/ext" -maxdepth 3 -type d -name "$subdir" 2>/dev/null | head -n 1)
    [ -z "$tk_src" ] && tk_src="$tmp_dir/ext"

    local stage_dir="$tk_src"
    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        local zf
        zf=$(find "$tk_src" -maxdepth 2 -type f -name "ns_toolkit*.zip" 2>/dev/null | head -n 1)
        if [ -n "$zf" ]; then
            echo "[*] Found archive $(basename "$zf") inside ${subdir}/ -- extracting..."
            mkdir -p "$tmp_dir/zip_ext"
            if ! { unzip -qo -d "$tmp_dir/zip_ext" "$zf" 2>/dev/null || tar -xf "$zf" -C "$tmp_dir/zip_ext" 2>/dev/null; }; then
                echo -e "\e[31m[ERROR] Failed to extract $zf\e[0m"
                rm -rf "$tmp_dir"; trap - INT
                return 1
            fi
            local found_ld
            found_ld=$(find "$tmp_dir/zip_ext" -maxdepth 3 -type f -name "load_toolkit.sh" 2>/dev/null | head -n 1)
            [ -n "$found_ld" ] && stage_dir="$(dirname "$found_ld")"
        fi
    fi

    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        echo -e "\e[31m[ERROR] Could not locate load_toolkit.sh in ${repo}/${subdir} (branch: ${branch}).\e[0m"
        rm -rf "$tmp_dir"; trap - INT
        return 1
    fi

    echo "[*] Running pre-install hygiene, syntax & anti-lockout checks..."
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
        elif LC_ALL=C grep -q $'[\x07\x1b]' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: raw BEL/ESC control byte detected"
            bad=$((bad + 1))
        fi
    done

    # Anti-lockout guard: verify staged loader preserves [ -O "$_NS_TOOLKIT_DIR" ] or lists caller in _NS_OWNERS
    if ! grep -q -- '-O "\$_NS_TOOLKIT_DIR"' "$stage_dir/load_toolkit.sh" 2>/dev/null; then
        local staged_owners me
        staged_owners=$(grep -E '^_NS_OWNERS=\(' "$stage_dir/load_toolkit.sh" 2>/dev/null | head -n 1)
        me=$(id -un 2>/dev/null || whoami)
        if [ -z "$staged_owners" ] || ! echo "$staged_owners" | grep -qE "[\"']?${me}[\"']?"; then
            echo -e "  \e[31m[FAIL]\e[0m Anti-lockout guard: staged load_toolkit.sh would lock out '$me'!"
            bad=$((bad + 1))
        fi
    fi

    if [ "$mod_cnt" -eq 0 ] || [ "$bad" -gt 0 ]; then
        echo -e "\e[31m[ABORT] Pre-install validation failed (modules=$mod_cnt, errors=$bad). Existing toolkit untouched.\e[0m"
        rm -rf "$tmp_dir"; trap - INT
        return 1
    fi

    local old_m old_bn
    for old_m in "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$old_m" ] || continue
        old_bn="${old_m##*/}"
        if [ ! -f "$stage_dir/$old_bn" ]; then
            echo "  [*] Pruning retired module: $old_bn"
            rm -f "$old_m"
        fi
    done

    cp "$stage_dir/load_toolkit.sh" "$_NS_TOOLKIT_DIR/"
    cp "$stage_dir"/[0-9][0-9]_*.sh "$_NS_TOOLKIT_DIR/"
    [ -f "$stage_dir/ns_dryrun_test.sh" ] && cp "$stage_dir/ns_dryrun_test.sh" "$_NS_TOOLKIT_DIR/"

    if [ "$update_bashrc" -eq 1 ] && [ -f "$stage_dir/bashrc_loader.sh" ]; then
        cp "$HOME/.bashrc" "$HOME/.bashrc.bak.$(date +%Y%m%d_%H%M%S)" 2>/dev/null || true
        cp "$stage_dir/bashrc_loader.sh" "$HOME/.bashrc"
        chmod 600 "$HOME/.bashrc" 2>/dev/null || true
        echo "[*] Updated ~/.bashrc (chmod 600; previous copy backed up)."
    fi

    mkdir -p "$_NS_TOOLKIT_DIR/.usage_logs" 2>/dev/null || true
    chmod -R go-w,a+rX "$_NS_TOOLKIT_DIR" 2>/dev/null || true
    chmod 1733 "$_NS_TOOLKIT_DIR/.usage_logs" 2>/dev/null || true
    rm -rf "$tmp_dir"
    trap - INT

    # Auto-prune stale ~/.bashrc.bak.* (keep 2 newest) & orphaned /tmp/ns_update.*
    local baks=() bk bi
    while IFS= read -r bk; do [ -n "$bk" ] && baks+=("$bk"); done < <(ls -1t "$HOME"/.bashrc.bak.* 2>/dev/null)
    if [ ${#baks[@]} -gt 2 ]; then
        for ((bi=2; bi<${#baks[@]}; bi++)); do rm -f "${baks[$bi]}" 2>/dev/null || true; done
    fi
    find /tmp -maxdepth 1 -user "$(id -u)" -name "ns_update.*" -mmin +1440 -exec rm -rf {} + 2>/dev/null || true

    echo -e "\e[32m[OK] Updated $((mod_cnt + 1)) toolkit file(s) from GitHub (${repo} @ ${branch}).\e[0m"
    nsreload -q
    nscheck
}
fi

# --------------------------------------------------------------------
# DEFAULT-RESTRICTED ACCESS GATE (OWNER + ALLOWLIST + OPTIONAL TEMP OPEN)
# --------------------------------------------------------------------
_ns_access_mode() {
    if [ "$_NS_IS_OWNER" -eq 1 ]; then
        echo "OWNER"
        return 0
    fi
    local now_ep allow_f="$_NS_TOOLKIT_DIR/.access_allow" open_f="$_NS_TOOLKIT_DIR/.access_open_until"
    now_ep=$(date +%s 2>/dev/null || echo 0)

    if [ -r "$allow_f" ]; then
        local u exp lbl
        while IFS='|' read -r u exp lbl; do
            [ -z "$u" ] && continue
            [[ "$u" =~ ^# ]] && continue
            if [ "$u" = "$_NS_CALLER" ]; then
                if [ "${exp:-0}" = "0" ]; then
                    echo "ALLOWLIST:PERM"
                    return 0
                elif [ "$now_ep" -lt "$exp" ]; then
                    local left_m=$(( (exp - now_ep) / 60 ))
                    if [ "$left_m" -ge 60 ]; then
                        echo "ALLOWLIST:$((left_m / 60))h_left"
                    else
                        echo "ALLOWLIST:${left_m}m_left"
                    fi
                    return 0
                fi
            fi
        done < "$allow_f"
    fi

    if [ -r "$open_f" ]; then
        local open_until
        open_until=$(head -n 1 "$open_f" 2>/dev/null | tr -dc '0-9')
        if [ -n "$open_until" ] && [ "$now_ep" -lt "$open_until" ]; then
            local left_h=$(( (open_until - now_ep) / 3600 ))
            echo "TEMP_OPEN:${left_h}h_left"
            return 0
        fi
    fi

    echo "DENIED"
    return 1
}

# Re-checked on EVERY command call so expired/revoked sessions fail immediately
_ns_enforce_access() {
    local ev="${1:-CMD}"
    local st
    st=$(_ns_access_mode)
    if [ "$st" = "DENIED" ]; then
        _ns_audit_log "$ev" "DENIED"
        echo -e "\e[31m[ACCESS DENIED]\e[0m Toolkit access for '$_NS_CALLER' is restricted, expired, or revoked." >&2
        return 1
    fi
    # Log only top-level user invocations (prevents nested sub-call spam inside nsdeep/nstriage)
    if [ "${_NS_SPIN_LOCK:-0}" != "1" ] && [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && [ "${_NS_INTERNAL_CALL:-0}" != "1" ]; then
        local caller_parent=""
        if [ "${FUNCNAME[1]:-}" = "_ns_ctx" ]; then
            caller_parent="${FUNCNAME[3]:-}"
        else
            caller_parent="${FUNCNAME[2]:-}"
        fi
        if [ -z "$caller_parent" ] || [ "$caller_parent" = "main" ]; then
            [ "$ev" != "CTX" ] && _ns_audit_log "$ev" "$st"
        fi
    fi
    return 0
}

_NS_ACC_STATE=$(_ns_access_mode)
if [ "$_NS_ACC_STATE" = "DENIED" ]; then
    _ns_audit_log "LOAD" "DENIED"
    echo -e "\e[31m[ACCESS DENIED]\e[0m This toolkit is restricted to allowlisted users (user '$_NS_CALLER' is not authorized)."
    unset _NS_ACC_STATE
    return 1
fi
_ns_audit_log "LOAD" "$_NS_ACC_STATE"
unset _NS_ACC_STATE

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
            echo "  Options: -q, --quiet   Reload silently without re-printing the banner."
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
    _ns_enforce_access "nscheck" || return 1
    case "$1" in
        -h|--help)
            echo "Usage: nscheck"
            echo ""
            echo "What it does:"
            echo "  Runs syntax (bash -n), zero-CRLF (\\r), zero raw BEL/ESC control-byte,"
            echo "  trailing-backslash, and FreeBSD mktemp template checks across all modules."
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
        if LC_ALL=C grep -q $'[\x07\x1b]' "$f" 2>/dev/null; then
            issues="${issues}[RAW CTRL BYTE] "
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

# --------------------------------------------------------------------
# OWNER-ONLY ALLOWLIST & AUDIT MANAGER (nsaccess / allow) + HOUSEKEEPING (nsclean)
# --------------------------------------------------------------------
if [ "$_NS_IS_OWNER" -eq 1 ]; then
alias allow='nsaccess allow'

nsaccess() {
    case "${1:-status}" in
        -h|--help)
            echo "Usage: nsaccess <subcommand>   (shortcut alias: 'allow <user> [duration]')"
            echo ""
            echo "Owner-only timed allowlist & blind 1733 drop-box audit log manager."
            echo "Default posture: RESTRICTED (only owner + allowlisted users can load or run)."
            echo ""
            echo "Subcommands:"
            echo "  allow <user> [perm|24h|72h|7d|<N>h|<N>m]  Authorize user (menu if duration omitted)"
            echo "  rm <user>                                 Revoke user immediately (blocks open shells)"
            echo "  open [hours]                              Temporarily open toolkit to all (default: 24h)"
            echo "  close                                     End temporary open window immediately"
            echo "  status                                    Show mode, allowlist & last 5 audit entries"
            echo "  log [user|-n N|--denied|--all|--clear]    View or clear usage logs (rotates at 100 KB)"
            return 0
            ;;
    esac

    if [ "$_NS_IS_OWNER" -ne 1 ] || [ ! -w "$_NS_TOOLKIT_DIR" ]; then
        echo -e "\e[31m[ERROR] nsaccess is restricted to the toolkit owner.\e[0m"
        return 1
    fi

    local allow_f="$_NS_TOOLKIT_DIR/.access_allow"
    local open_f="$_NS_TOOLKIT_DIR/.access_open_until"
    local ldir="$_NS_TOOLKIT_DIR/.usage_logs"
    local sub="${1:-status}"
    shift 2>/dev/null || true

    mkdir -p "$ldir" 2>/dev/null
    chmod 1733 "$ldir" 2>/dev/null || true

    case "$sub" in
        allow)
            local u="${1:-}" dur="${2:-}"
            [ -n "$u" ] || { echo "Usage: nsaccess allow <username> [perm|24h|72h|7d|<N>h|<N>m]"; return 1; }
            if [[ "$u" == *"|"* ]] || [[ "$u" == *" "* ]]; then
                echo "[ERROR] Invalid username: '$u'"; return 1
            fi
            if [ -z "$dur" ]; then
                echo "Select access duration for '$u':"
                echo "  [1] Permanent"
                echo "  [2] 24 hours"
                echo "  [3] 72 hours (3 days)"
                echo "  [4] 7 days"
                echo "  [5] Custom hours (e.g., 4, 12, 48)"
                local pick=""
                read -r -p "Choice [1-5]: " pick </dev/tty
                case "$pick" in
                    1) dur="perm" ;;
                    2) dur="24h" ;;
                    3) dur="72h" ;;
                    4) dur="7d" ;;
                    5) read -r -p "Enter hours (e.g. 12): " pick </dev/tty; dur="${pick}h" ;;
                    *) echo "Cancelled."; return 1 ;;
                esac
            fi
            local now_ep exp_ep=0 lbl="perm"
            now_ep=$(date +%s)
            case "$dur" in
                perm|permanent|0) exp_ep=0; lbl="perm" ;;
                *d)
                    local days="${dur%d}"
                    [[ "$days" =~ ^[0-9]+$ ]] && [ "$days" -gt 0 ] || { echo "[ERROR] Invalid duration: $dur"; return 1; }
                    exp_ep=$((now_ep + days * 86400)); lbl="${days}d" ;;
                *h)
                    local hrs="${dur%h}"
                    [[ "$hrs" =~ ^[0-9]+$ ]] && [ "$hrs" -gt 0 ] || { echo "[ERROR] Invalid duration: $dur"; return 1; }
                    exp_ep=$((now_ep + hrs * 3600)); lbl="${hrs}h" ;;
                *m)
                    local mins="${dur%m}"
                    [[ "$mins" =~ ^[0-9]+$ ]] && [ "$mins" -gt 0 ] || { echo "[ERROR] Invalid duration: $dur"; return 1; }
                    exp_ep=$((now_ep + mins * 60)); lbl="${mins}m" ;;
                *)
                    if [[ "$dur" =~ ^[0-9]+$ ]] && [ "$dur" -gt 0 ]; then
                        exp_ep=$((now_ep + dur * 3600)); lbl="${dur}h"
                    else
                        echo "[ERROR] Invalid duration: $dur (use perm, 24h, 72h, 7d, <N>h, or <N>m)"; return 1
                    fi ;;
            esac
            local tmp_a
            tmp_a=$(mktemp "/tmp/ns_acc.XXXXXX")
            [ -f "$allow_f" ] && awk -F'|' -v u="$u" '$1 != u' "$allow_f" > "$tmp_a" 2>/dev/null || true
            printf '%s|%s|%s\n' "$u" "$exp_ep" "$lbl" >> "$tmp_a"
            mv -f "$tmp_a" "$allow_f" 2>/dev/null || { cp "$tmp_a" "$allow_f" && rm -f "$tmp_a"; }
            chmod 644 "$allow_f" 2>/dev/null || true
            echo -e "\e[32m[OK]\e[0m Authorized '$u' ($lbl)."
            ;;
        rm|revoke|remove)
            local u="${1:-}"
            [ -n "$u" ] || { echo "Usage: nsaccess rm <username>"; return 1; }
            if [ -f "$allow_f" ]; then
                local tmp_a
                tmp_a=$(mktemp "/tmp/ns_acc.XXXXXX")
                awk -F'|' -v u="$u" '$1 != u' "$allow_f" > "$tmp_a" 2>/dev/null || true
                mv -f "$tmp_a" "$allow_f" 2>/dev/null || { cp "$tmp_a" "$allow_f" && rm -f "$tmp_a"; }
                chmod 644 "$allow_f" 2>/dev/null || true
            fi
            echo -e "\e[32m[OK]\e[0m Revoked '$u' (immediate effect on next command)."
            ;;
        open)
            local hrs="${1:-24}"
            hrs="${hrs%h}"
            [[ "$hrs" =~ ^[0-9]+$ ]] && [ "$hrs" -gt 0 ] || { echo "[ERROR] Hours must be a positive integer."; return 1; }
            local exp_ep=$(( $(date +%s) + hrs * 3600 ))
            printf '%s\n' "$exp_ep" > "$open_f"
            chmod 644 "$open_f" 2>/dev/null || true
            echo -e "\e[33m[OPEN]\e[0m Temporarily opened toolkit to all users for ${hrs}h."
            ;;
        close)
            rm -f "$open_f"
            echo -e "\e[32m[CLOSED]\e[0m Temporary open window ended (back to allowlist-only)."
            ;;
        status)
            local now_ep mode_lbl="RESTRICTED (Allowlist-Only)"
            now_ep=$(date +%s)
            if [ -r "$open_f" ]; then
                local ou
                ou=$(head -n 1 "$open_f" 2>/dev/null | tr -dc '0-9')
                if [ -n "$ou" ] && [ "$now_ep" -lt "$ou" ]; then
                    mode_lbl="TEMP OPEN ($(( (ou - now_ep) / 3600 ))h $(( ((ou - now_ep) % 3600) / 60 ))m remaining)"
                fi
            fi
            echo -e "\n\e[1m=== [TOOLKIT ACCESS STATUS] ===\e[0m"
            echo "  Toolkit Dir : $_NS_TOOLKIT_DIR (v$_NS_TOOLKIT_VERSION)"
            echo "  Mode        : $mode_lbl"
            if [ -s "$allow_f" ]; then
                echo "  Allowlist   :"
                local u exp lbl
                while IFS='|' read -r u exp lbl; do
                    [ -z "$u" ] && continue
                    if [ "${exp:-0}" = "0" ]; then
                        printf "    - %-24s PERMANENT\n" "$u"
                    elif [ "$now_ep" -lt "$exp" ]; then
                        printf "    - %-24s expires in %dh %dm (%s)\n" "$u" "$(( (exp - now_ep) / 3600 ))" "$(( ((exp - now_ep) % 3600) / 60 ))" "$lbl"
                    else
                        printf "    - %-24s EXPIRED (%s)\n" "$u" "$lbl"
                    fi
                done < "$allow_f"
            else
                echo "  Allowlist   : (none -- only owner can use toolkit)"
            fi
            if [ -d "$ldir" ]; then
                local rlog
                rlog=$(cat "$ldir"/*.log 2>/dev/null | sort | tail -n 5)
                if [ -n "$rlog" ]; then
                    echo "  Last 5 Runs :"
                    echo "$rlog" | sed 's/^/    /'
                fi
            fi
            echo ""
            ;;
        log)
            local n_lines=50 filter_u="" denied_only=0 all_rot=0 do_clear=0
            while [ $# -gt 0 ]; do
                case "$1" in
                    -n)       n_lines="${2:-50}"; shift 2 ;;
                    --denied) denied_only=1; shift ;;
                    --all)    all_rot=1; shift ;;
                    --clear)  do_clear=1; shift ;;
                    *)        filter_u="$1"; shift ;;
                esac
            done
            if [ "$do_clear" -eq 1 ]; then
                rm -f "$ldir"/*.log "$ldir"/*.log.[0-9]* 2>/dev/null || true
                echo -e "\e[32m[OK]\e[0m Cleared all usage logs in $ldir."
                return 0
            fi
            local lglob=("$ldir"/*.log)
            [ "$all_rot" -eq 1 ] && lglob=("$ldir"/*.log "$ldir"/*.log.[0-9])
            if [ "$denied_only" -eq 1 ]; then
                cat "${lglob[@]}" 2>/dev/null | grep "mode=DENIED" | sort | tail -n "$n_lines"
            elif [ -n "$filter_u" ]; then
                cat "${lglob[@]}" 2>/dev/null | grep "user=${filter_u} " | sort | tail -n "$n_lines"
            else
                cat "${lglob[@]}" 2>/dev/null | sort | tail -n "$n_lines"
            fi
            ;;
        *)
            echo "[ERROR] Unknown subcommand: $sub (run 'nsaccess -h' for usage)"; return 1 ;;
    esac
}

nsclean() {
    local force=0 prune_logs=0
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsclean [-f|--force] [--prune-logs]"
                echo ""
                echo "What it does (owner-only; DRY-RUN by default):"
                echo "  Safely finds and removes stale toolkit artifacts ONLY in ~/, ~/.ns_toolkit/,"
                echo "  and /tmp/ns_* owned by your UID. NEVER touches customer case/triage folders!"
                echo ""
                echo "Targets:"
                echo "  1. Old ~/.bashrc.bak.* (keeps 2 newest)"
                echo "  2. Orphaned /tmp/ns_* temp files/dirs owned by you & older than 24h"
                echo "  3. Stale ~/ns_dryrun_report*.txt files"
                echo "  4. Leftover *.bak / *.orig / *.tmp files inside $_NS_TOOLKIT_DIR"
                echo "  5. Usage logs >= 100 KB (rotates) & .log.[4-9]* beyond 3-gen cap"
                echo "     (--prune-logs also removes rotated .log.* older than 30 days)"
                return 0
                ;;
            -f|--force)   force=1; shift ;;
            --prune-logs) prune_logs=1; shift ;;
            *) echo "[ERROR] Unknown option: $1 (run 'nsclean -h' for usage)"; return 1 ;;
        esac
    done

    if [ "$_NS_IS_OWNER" -ne 1 ] || [ ! -w "$_NS_TOOLKIT_DIR" ]; then
        echo -e "\e[31m[ERROR] nsclean is restricted to the toolkit owner.\e[0m"
        return 1
    fi

    local candidates=() c
    local baks=() bk bi
    while IFS= read -r bk; do [ -n "$bk" ] && baks+=("$bk"); done < <(ls -1t "$HOME"/.bashrc.bak.* 2>/dev/null)
    if [ ${#baks[@]} -gt 2 ]; then
        for ((bi=2; bi<${#baks[@]}; bi++)); do candidates+=("${baks[$bi]}"); done
    fi
    local my_uid
    my_uid=$(id -u 2>/dev/null)
    while IFS= read -r c; do [ -n "$c" ] && candidates+=("$c"); done < <(find /tmp -maxdepth 1 -user "$my_uid" -name "ns_*" -mmin +1440 2>/dev/null)
    while IFS= read -r c; do [ -n "$c" ] && candidates+=("$c"); done < <(find "$HOME" -maxdepth 1 -type f -name "ns_dryrun_report*.txt" 2>/dev/null)
    while IFS= read -r c; do [ -n "$c" ] && candidates+=("$c"); done < <(find "$_NS_TOOLKIT_DIR" -maxdepth 2 -type f \( -name "*.bak" -o -name "*.orig" -o -name "*.tmp" \) 2>/dev/null)
    local ldir="$_NS_TOOLKIT_DIR/.usage_logs"
    if [ -d "$ldir" ]; then
        local lf
        for lf in "$ldir"/*.log; do
            [ -f "$lf" ] || continue
            [ "$force" -eq 1 ] && _ns_log_rotate "$lf"
        done
        while IFS= read -r c; do [ -n "$c" ] && candidates+=("$c"); done < <(find "$ldir" -maxdepth 1 -type f -name "*.log.[4-9]*" 2>/dev/null)
        if [ "$prune_logs" -eq 1 ]; then
            while IFS= read -r c; do [ -n "$c" ] && candidates+=("$c"); done < <(find "$ldir" -maxdepth 1 -type f -name "*.log.[0-9]*" -mtime +30 2>/dev/null)
        fi
    fi

    echo -e "\n\e[1m=== [TOOLKIT HOUSEKEEPING: $([ "$force" -eq 1 ] && echo 'CLEANING' || echo 'DRY-RUN PREVIEW')] ===\e[0m"
    if [ ${#candidates[@]} -eq 0 ]; then
        echo -e "  \e[32m-> Clean! No stale toolkit files or old backups found.\e[0m\n"
        return 0
    fi
    local tot_kb=0 sz_k
    for c in "${candidates[@]}"; do
        sz_k=$(du -sk "$c" 2>/dev/null | awk '{print $1+0}')
        tot_kb=$((tot_kb + sz_k))
        if [ "$force" -eq 1 ]; then
            rm -rf "$c" 2>/dev/null && printf "  [REMOVED] %s (%d KB)\n" "$c" "$sz_k"
        else
            printf "  [WOULD REMOVE] %s (%d KB)\n" "$c" "$sz_k"
        fi
    done
    if [ "$force" -eq 1 ]; then
        echo -e "\n\e[32m[OK] Removed ${#candidates[@]} item(s) (~${tot_kb} KB reclaimed).\e[0m\n"
    else
        echo -e "\n\e[33m[DRY-RUN] ${#candidates[@]} item(s) (~${tot_kb} KB) would be removed. Re-run 'nsclean -f' to clean.\e[0m\n"
    fi
}
fi

# Print Option D Banner + Rotating Sassy NetScaler One-Liner (suppressed in 'rec' or quiet reloads)
if [ "${_NS_QUIET_LOAD:-0}" != "1" ] && [ "${_NS_REC_ACTIVE:-0}" != "1" ]; then
    _ns_quotes=(
        'Customer swears '"'"'nothing changed.'"'"' nsdiff says otherwise.'
        'Trust the logs, not the ticket description.'
        'Half of troubleshooting is proving it'"'"'s the backend server.'
        'Another day, another '"'"'worked fine before the firewall team touched nothing.'"'"''
        'Pro tip: A blurry screenshot of PuTTY is not a support bundle.'
        'If the cert expired 400 days ago, is it really an emergency?'
        '90% of outages: an expired cert, unsaved config, or '"'"'just a tiny change.'"'"''
        'Yes, STAYSECONDARY was left on. No, nobody knows who did it.'
        'Works on Primary. Fails on Secondary. Classic HA.'
        'Reminder: '"'"'save ns config'"'"' is not just a polite suggestion.'
        'Classic policies in 2026? Bold strategy -- let'"'"'s see how that upgrade goes.'
        'Clock skew: quietly breaking SAML, Kerberos, and LAS since forever.'
        'It'"'"'s not DNS. There'"'"'s no way it'"'"'s DNS. It was DNS.'
        'Reading 40MB logs manually is a choice. Just not a good one.'
        'No .gz archives were harmed in the making of this triage report.'
        'Saving your eyes from 10,000 lines of [Debug] spam, one bundle at a time.'
        'Bold of the customer to call a 2022 expired cert a P1 outage today.'
        'We didn'"'"'t touch the NetScaler -- famous last words before nsdiff -f.'
        'Somewhere out there, a VPX with 2GB RAM is fighting for its life.'
        'HA sync failed 6 months ago. Today is when everyone noticed.'
        'Yes, your vServer is DOWN. Yes, the backend is returning 503. No, it'"'"'s not a NetScaler bug.'
        'If a config isn'"'"'t saved, did the change even happen? Reboot to find out.'
        'One does not simply upgrade past 14.1-66.x with legacy .lic files still sitting in /nsconfig/license.'
        'nFactor: turning a 2-field login into a choose-your-own-adventure novel.'
        'Nothing bonds a war room faster than realizing someone bound the wrong intermediate cert.'
        'When in doubt, blame asymmetric routing. You'"'"'ll be right surprisingly often.'
        'USIP enabled with no PBR? Hope your backend enjoys talking to strangers.'
        'A packet capture doesn'"'"'t lie, even when three teams on the bridge call do.'
        'Customer uploaded 14 screenshots and zero logs. Classic Friday at 4:55 PM.'
        'If /var is at 100%, your NetScaler isn'"'"'t broken -- it'"'"'s just claustrophobic.'
        'Checking NTP offset before reading 500 lines of SAML errors is self-care.'
        'Plot twist: the intermittent issue happens every single time traffic hits Node 2.'
        'TLS 1.0 called from 2006. It wants its cipher suite back.'
        'There are two types of admins: those who back up ns.conf, and those who will start today.'
        'Your cert chain is missing an intermediate. Your curl works? Great, browsers still hate you.'
        'SNI cert bound, zero default cert bound. Monitors love a good mystery.'
        'Console says the ADC is vulnerable. ADC was upgraded last month. Check telemetry.'
        'The proxy team insists nothing is blocked. HTTP 407 disagrees.'
        'Yes, vmtoolsd and ntpd are fighting over the clock again. Grab popcorn.'
        'A 28MB ns_running_config.conf walks into a bar... nsdiff classifies it in 2 seconds.'
        'Never underestimate an admin who edited ns.conf directly in vi.'
        'If rebooting fixed it, you didn'"'"'t fix it -- you just reset the timer.'
        'Show me a random failover and I'"'"'ll show you a missed heartbeat or an NSPPE core.'
        'Remember: AppFW is not breaking the app if the app looks like SQL injection.'
        'Someone bound a policy with GOTO END at priority 100. Everything below it is decorative.'
        'GSLB MEP is DOWN, and nobody checked TCP 3009 on the firewall.'
        'A clean packet capture is worth a thousand Slack messages.'
        'When the app team blames the load balancer, nsips -w brings receipts.'
        'Two bundles, two timezones, one incident. Thank goodness for nsmatch.'
        'Zero CRLF bytes. FreeBSD sed sleeps peacefully tonight.'
        'Checking the newest log first -- revolutionary concept, we know.'
        'Old/ bundles stay in Old/ where they belong.'
        'Remember: nc is not installed on NetScaler 14.1 -- curl telnet:// sends receipts.'
        'Never run ns_hw_err.bash on a FIPS box. Check sysinfo first!'
        'May your VIPs be UP, your certs be valid, and your configs be saved.'
        'When all else fails, check MTU -- because PMTUD is a fairy tale on enterprise networks.'
    )
    _ns_q="${_ns_quotes[$((RANDOM % ${#_ns_quotes[@]}))]}"
    echo -e "\e[1;36m"
    cat << 'EOF'
================================================================================
   _   _      _   ____            _             _____           _ _    _ _
  | \ | | ___| |_/ ___|  ___ __ _| | ___ _ __  |_   _|__   ___ | | | _(_) |_
  |  \| |/ _ \ __\___ \ / __/ _` | |/ _ \ '__|   | |/ _ \ / _ \| | |/ / | __|
  | |\  |  __/ |_ ___) | (_| (_| | |  __/ |      | | (_) | (_) | |   <| | |_
  |_| \_|\___|\__|____/ \___\__,_|_|\___|_|      |_|\___/ \___/|_|_|\_\_|\__|
                                                          -- by Brahma Datt --
EOF
    echo -e "\e[0m\e[1;33m  > \"${_ns_q}\"\e[0m"
    echo -e "\e[90m--------------------------------------------------------------------------------\e[0m"
    echo -e "\e[36m  Supported :\e[0m ADC (VPX/MPX) | BLX | SDX | Console | Agent | Backups | ns.conf"
    echo -e "\e[36m  Safeguard :\e[0m Strictly Read-Only (.gz archives & customer files never touched)"
    echo -e "\e[36m  Toolkit   :\e[0m $_NS_TOOLKIT_DIR ($_ns_loaded_count module(s) loaded | v${_NS_TOOLKIT_VERSION})"
    echo -e "\e[90m--------------------------------------------------------------------------------\e[0m"
    echo -e "\e[1;32m  nsgo <case>\e[0m  -> 1-cmd unpack+triage+AI   |  \e[1;32mnsunpack\e[0m    -> 2-layer archive picker"
    echo -e "\e[1;32m  nsdeep -q\e[0m    -> WinSCP-ready dossier     |  \e[1;32mnsmerge\e[0m     -> <=10-file AI consolidator"
    echo -e "\e[1;32m  nsfp / nsgw\e[0m  -> Fingerprints & GW/CVAD   |  \e[1;32mnsaudit\e[0m     -> Static config & L2"
    echo -e "\e[1;32m  nsnode / rec\e[0m -> Node jumper & recorder   |  \e[1;32mnsusage\e[0m | \e[1;32mlcsh ports\e[0m | \e[1;32mnsmatch\e[0m"
    echo -e "\e[1;36m================================================================================\e[0m\n"
    unset _ns_quotes _ns_q
fi
unset _NS_QUIET_LOAD
