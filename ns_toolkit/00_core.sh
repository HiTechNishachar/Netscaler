# ====================================================================
# 00_core.sh - CORE ENGINE, 5-WAY DETECTION, DEDUP, ROUTER & RECORDER
# ====================================================================
# Install as: ~/.ns_toolkit/00_core.sh

# Silent capability probe & safe TTY writer (never errors in pipes/non-TTY runs)
_have() { command -v "$1" >/dev/null 2>&1; }
_ns_tty() {
    [ "${_NS_NO_TTY:-0}" = "1" ] && return 0
    if [ -t 1 ] || [ -c /dev/tty ]; then
        { printf '%b\n' "$*" >/dev/tty; } 2>/dev/null || true
    fi
}

# Universal live TTY progress ticker (zero job-control noise, zero FD leaks, no-op in pipes/rec/tests)
_NS_SPIN_PID=""
_ns_spin_start() {
    local msg="$1"
    [ "${_NS_SPIN_LOCK:-0}" = "1" ] && return 0
    _ns_spin_stop
    [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 0 ] && [ -c /dev/tty ] && [ "${_NS_REC_ACTIVE:-0}" != "1" ] || return 0
    local parent_pid="${BASHPID:-$$}"
    local cols
    cols=$(tput cols </dev/tty 2>/dev/null || echo "${COLUMNS:-80}")
    [ -z "$cols" ] || [ "$cols" -lt 40 ] && cols=80
    local max_m=$((cols - 18))
    [ "$max_m" -lt 20 ] && max_m=20
    local dmsg="$msg"
    if [ "${#dmsg}" -gt "$max_m" ]; then
        dmsg="${dmsg:0:$((max_m - 2))}.."
    fi
    _NS_SPIN_PID=$(
        (
            local spin='|/-\' i=0 t0=$SECONDS
            while kill -0 "$parent_pid" 2>/dev/null; do
                if [ $((i % 6)) -eq 0 ] && [ "$i" -gt 0 ]; then
                    local rc_cols
                    rc_cols=$(tput cols </dev/tty 2>/dev/null || echo "${COLUMNS:-80}")
                    [ -n "$rc_cols" ] && [ "$rc_cols" -ge 40 ] && max_m=$((rc_cols - 18))
                    [ "$max_m" -lt 20 ] && max_m=20
                    dmsg="$msg"
                    [ "${#dmsg}" -gt "$max_m" ] && dmsg="${dmsg:0:$((max_m - 2))}.."
                fi
                local ch="${spin:$((i % 4)):1}"
                local el=$((SECONDS - t0))
                printf '\r\033[K\033[36m  [%s]\033[0m %s (%ds)...' "$ch" "$dmsg" "$el" >/dev/tty 2>/dev/null || exit 0
                sleep 0.5
                i=$((i + 1))
            done
        ) </dev/null >/dev/null 2>&1 &
        echo $!
    )
}

_ns_spin_stop() {
    if [ -n "${_NS_SPIN_PID:-}" ]; then
        local sp="$_NS_SPIN_PID"
        _NS_SPIN_PID=""
        kill "$sp" 2>/dev/null || true
        [ "${_NS_NO_TTY:-0}" != "1" ] && [ -c /dev/tty ] && { printf '\r\033[K' >/dev/tty; } 2>/dev/null || true
    fi
}

# Shared shell/disk_usage.txt parser: handles both Console PostgreSQL table sizes and du -h output
_ns_top_disk_usage() {
    local du_f="$1"
    local lim="${2:-15}"
    local indent="${3:-    }"
    [ -s "$du_f" ] || return 1
    if grep -qiE "db_table_size.*not found|not found|No such file or directory" "$du_f" 2>/dev/null && ! grep -qiE "Total DB Size| size:[[:space:]]*[0-9]+|^[[:space:]]*[0-9]+(\.[0-9]+)?[GTMKgtmk][[:space:]]+" "$du_f" 2>/dev/null; then
        printf "%s-> N/A (not collected on this appliance type: %s)\n" "$indent" "$(head -n 1 "$du_f" 2>/dev/null | tr -d '\r' | cut -c1-80)"
        return 0
    fi
    if grep -qiE "Total DB Size| size:[[:space:]]*[0-9]+" "$du_f" 2>/dev/null; then
        grep -i "Total DB Size" "$du_f" 2>/dev/null | head -n 2 | tr -d '\r' | sed "s/^/${indent}/"
        awk '
            /size:[[:space:]]*[0-9]+/ {
                gsub(/\r/, "")
                line = $0
                if (match(line, /size:[[:space:]]*[0-9]+(\.[0-9]+)?[[:space:]]*(TB|GB|MB|kB|KB|bytes|B)/)) {
                    sub_s = substr(line, RSTART, RLENGTH)
                    sub(/^size:[[:space:]]*/, "", sub_s)
                    split(sub_s, p, /[[:space:]]+/)
                    val = p[1] + 0; unit = tolower(p[2])
                    mult = 1
                    if (unit == "kb") mult = 1024
                    else if (unit == "mb") mult = 1048576
                    else if (unit == "gb") mult = 1073741824
                    else if (unit == "tb") mult = 1099511627776
                    bytes = val * mult
                    if (bytes > 0) printf "%018.0f|%s\n", bytes, line
                }
            }
        ' "$du_f" 2>/dev/null | sort -r | head -n "$lim" | cut -d'|' -f2- | sed "s/^/${indent}/"
    else
        local du_hits
        du_hits=$(awk '/^[[:space:]]*[0-9]+(\.[0-9]+)?[GTMKgtmk][[:space:]]+/ { print }' "$du_f" 2>/dev/null | head -n "$lim")
        if [ -n "$du_hits" ]; then
            echo "$du_hits" | sed "s/^/${indent}/"
        else
            grep -v '^[[:space:]]*$' "$du_f" 2>/dev/null | head -n "$lim" | sed "s/^/${indent}/"
        fi
    fi
}

# Centralized ANSI & OSC escape stripper (FreeBSD BSD sed + non-UTF-8 byte safe)
_ns_strip_ansi() {
    local esc bel
    esc=$(printf '\033')
    bel=$(printf '\007')
    LC_ALL=C sed -e "s/${esc}\[[0-9;?]*[a-zA-Z]//g" -e "s/${esc}\][^${bel}]*${bel}//g" | tr -d '\r'
}

# Portable file mtime formatter (clean on both FreeBSD/macOS and Linux/WSL)
_ns_file_mtime() {
    local f="$1"
    [ -e "$f" ] || { echo "Unknown time"; return 1; }
    case "$(uname -s 2>/dev/null)" in
        FreeBSD|Darwin|OpenBSD|NetBSD)
            stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$f" 2>/dev/null || echo "Unknown time"
            ;;
        *)
            stat -c '%y' "$f" 2>/dev/null | cut -c1-16 || echo "Unknown time"
            ;;
    esac
}

# Portable Unix epoch -> YYYY-MM-DD formatter (FreeBSD date -r / GNU date -d)
_ns_epoch_to_date() {
    local ep="$1"
    [[ "$ep" =~ ^[0-9]{9,11}$ ]] || { echo "$ep"; return 0; }
    local dt=""
    case "$(uname -s 2>/dev/null)" in
        FreeBSD|Darwin|OpenBSD|NetBSD)
            dt=$(date -u -r "$ep" '+%Y-%m-%d' 2>/dev/null)
            ;;
        *)
            dt=$(date -u -d "@$ep" '+%Y-%m-%d' 2>/dev/null)
            ;;
    esac
    if [ -n "$dt" ]; then
        local now_ep
        now_ep=$(date +%s 2>/dev/null || echo 0)
        if [ "$now_ep" -gt 0 ] && [ "$ep" -lt "$now_ep" ]; then
            echo "${dt} [EXPIRED]"
        else
            echo "$dt"
        fi
    else
        echo "$ep"
    fi
}

# Quote-aware CSV column extractor (handles quoted commas like "CNS_A,CNS_B" without column shift)
# Usage: _ns_csv_extract <csv_file> <comma_want_list> [filter_substr] [max_rows] [header_flag:1|0]
_ns_csv_extract() {
    local f="$1" want="$2" flt="${3:-}" maxr="${4:-15}" show_hdr="${5:-1}"
    [ -s "$f" ] || return 1
    awk -v want=",$want," -v flt="$flt" -v maxr="$maxr" -v show_hdr="$show_hdr" '
        function parse_csv(line, out,    n, i, len, ch, inq, fld) {
            n = 0; inq = 0; fld = ""; len = length(line)
            for (i = 1; i <= len; i++) {
                ch = substr(line, i, 1)
                if (ch == "\"") {
                    if (inq && i < len && substr(line, i + 1, 1) == "\"") {
                        fld = fld "\""
                        i++
                    } else {
                        inq = !inq
                    }
                } else if (ch == "," && !inq) {
                    n++; out[n] = fld; fld = ""
                } else {
                    fld = fld ch
                }
            }
            n++; out[n] = fld
            return n
        }
        NR == 1 {
            gsub(/\r/, "")
            nf = parse_csv($0, h)
            nc = 0
            for (i = 1; i <= nf; i++) {
                lh = tolower(h[i])
                if (lh ~ /signed_token|jwt|blob|cert|password/ || (lh ~ /(^|_)token$/ && lh !~ /exp/)) continue
                if (index(tolower(want), "," lh ",") > 0) {
                    nc++; cols[nc] = i; hdrs[nc] = h[i]
                }
            }
            if (nc == 0) {
                for (i = 1; i <= nf && nc < 8; i++) {
                    lh = tolower(h[i])
                    if (lh ~ /signed_token|jwt|blob|cert|password/ || (lh ~ /(^|_)token$/ && lh !~ /exp/)) continue
                    nc++; cols[nc] = i; hdrs[nc] = h[i]
                }
            }
            if (show_hdr == 1 && nc > 0) {
                out = ""
                for (k = 1; k <= nc; k++) out = out (k > 1 ? " | " : "") hdrs[k]
                print "HDR|" out
            }
            next
        }
        {
            gsub(/\r/, "")
            if (flt != "" && index(tolower($0), tolower(flt)) == 0) next
            nf = parse_csv($0, row)
            out = ""
            for (k = 1; k <= nc; k++) {
                v = (cols[k] <= nf) ? row[cols[k]] : ""
                if (length(v) > 64) v = substr(v, 1, 61) "..."
                out = out (k > 1 ? " | " : "") v
            }
            print "ROW|" out
            if (++shown >= maxr) exit
        }
    ' "$f" 2>/dev/null
}

# --------------------------------------------------------------------
# 1. GLOBAL BUNDLE & OUTPUT CONTEXT STATE
# --------------------------------------------------------------------
_NS_ROOT=""
_NS_TYPE=""
_NS_CONF=""
_NS_SHOWCMDS=""
_NS_SVM_ROOT=""
_NS_DOM0_ROOT=""
_NS_PROV_ROOT=""
_NS_SB_ROOT=""
_NS_CASE_DIR=""
_NS_CASE_NUM=""
_NS_TRIAGE_BASE=""
_NS_NODE_DIR=""
_NS_FILE_PREFIX=""

# --------------------------------------------------------------------
# 2. NAVIGATION, UTILITIES & SMART 500-LINE PAGER
# --------------------------------------------------------------------
alias ll='ls -lah'
alias lr='ls -lahR'
alias llr="find . -print | sed -e 's;[^/]*/;|____;g;s;____|; |;g'"
alias ..='cd ..'
alias ...='cd ../..'
alias csh='nsreload'

cs() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "cs" || return 1; fi
    case "$1" in
        -h|--help|"")
            echo "Usage: cs <case_number>"
            echo ""
            echo "What it does:"
            echo "  Jumps directly into /upload/ftp/<case_number> on the analysis server."
            echo ""
            echo "Example:"
            echo "  cs 101963844   -> cd /upload/ftp/101963844"
            return 0
            ;;
    esac
    cd "/upload/ftp/$1" 2>/dev/null || echo "[ERROR] Case folder not found: /upload/ftp/$1"
}

ff() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "ff" || return 1; fi
    case "$1" in
        -h|--help|"")
            echo "Usage: ff <filename_pattern>"
            echo ""
            echo "What it does:"
            echo "  Case-insensitive recursive filename search from the current directory."
            echo "  Output auto-pages in 'less' only if it exceeds 500 lines."
            echo ""
            echo "Examples:"
            echo "  ff laslicinfo      -> Find any file containing 'laslicinfo' in its name"
            echo "  ff '*.csv'         -> Find all CSV dumps under current directory"
            return 0
            ;;
    esac
    find . -type f -iname "*$1*" 2>/dev/null | _nspage
}

ft() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "ft" || return 1; fi
    case "$1" in
        -h|--help|"")
            echo "Usage: ft <search_text>"
            echo ""
            echo "What it does:"
            echo "  Binary-safe, case-insensitive recursive text search (grep -iIHrn) from '.'."
            echo "  Safely handles patterns starting with '-' using '--'."
            echo ""
            echo "Examples:"
            echo "  ft 10.10.1.50          -> Find all occurrences of an IP across extracted files"
            echo "  ft 'errorcode: 2138'   -> Find exact NITRO/MPS error strings"
            return 0
            ;;
    esac
    grep -iIHrn --color=always -- "$1" . 2>/dev/null | _nspage
}

# JSON pretty-printer (requires jq)
if _have jq; then
    alias jsonv='jq -C .'
    json() {
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "json" || return 1; fi
        case "$1" in
            -h|--help|"")
                echo "Usage: json <file.json>"
                echo ""
                echo "What it does:"
                echo "  Color-formats a JSON file (e.g., .laslicinfo or deployment_info.json) via jq."
                return 0
                ;;
        esac
        jq -C . "$@" | _nspage
    }
fi

# Completion bell & status notifier (Usage: longcmd; alert)
alert() {
    local rc=$?
    case "$1" in
        -h|--help)
            echo "Usage: <long_command>; alert"
            echo ""
            echo "What it does:"
            echo "  Rings the terminal bell and prints green [DONE] or red [FAIL <rc>] with the"
            echo "  last command executed. Also called automatically when nstriage/nsdeep finish."
            return 0
            ;;
    esac
    if [ "$rc" -eq 0 ]; then
        printf '\a\033[32m[DONE]\033[0m %s\n' "$(history 1 | sed 's/^ *[0-9]* *//')"
    else
        printf '\a\033[31m[FAIL %s]\033[0m %s\n' "$rc" "$(history 1 | sed 's/^ *[0-9]* *//')"
    fi
    return $rc
}

# Smart 500-line pager: prints directly if <= 500 lines OR if 'rec' is active; opens less only if > 500 lines
_nspage() {
    if [ "${_NS_REC_ACTIVE:-0}" = "1" ] || [ ! -t 1 ]; then
        local first_line
        if IFS= read -r first_line; then
            printf '%s\n' "$first_line"
            cat
        else
            echo " -> None found."
        fi
        return 0
    fi

    local lines=()
    local line
    local count=0
    while IFS= read -r line; do
        lines+=("$line")
        count=$((count + 1))
        if [ "$count" -gt 500 ]; then
            {
                printf '%s\n' "${lines[@]}"
                cat
            } | less -SR
            return 0
        fi
    done
    if [ "$count" -eq 0 ]; then
        echo " -> None found."
    else
        printf '%s\n' "${lines[@]}"
    fi
}

# --------------------------------------------------------------------
# 3. 8-WAY AUTO-DETECTION (SDX -> AGENT -> ADM -> BLX -> BACKUP -> ADC -> NSCONF)
# --------------------------------------------------------------------
_ns_has_glob() {
    compgen -G "$1" >/dev/null 2>&1
}

# Helper: check if a standalone file looks like a NetScaler ns.conf
_ns_is_nsconf_file() {
    local f="$1"
    [ -f "$f" ] && [ -r "$f" ] || return 1
    case "${f##*/}" in
        ns.conf|ns.conf.*|*.conf) ;;
        *) return 1 ;;
    esac
    head -n 15 "$f" 2>/dev/null | grep -qiE '^#.*(NS|BLX|NetScaler).*Build|^set ns config |^add (lb|cs|vpn|gslb) vserver |^add server '
}

_ns_detect_type() {
    local d="$1"
    if [ -f "$d" ]; then
        _ns_is_nsconf_file "$d" && echo "NSCONF" || echo ""
        return 0
    fi
    [ -d "$d" ] || { echo ""; return 0; }

    local dbase="${d##*/}"

    # 1. SDX (Checked FIRST; NEVER classify a numeric case root as SDX just because a standalone bug-report-* sits inside it!)
    local is_case_num=0
    [[ "$dbase" =~ ^[0-9]{6,12}$ ]] && is_case_num=1
    if [ "$is_case_num" -eq 0 ]; then
        if _ns_has_glob "$d/SDX/Management_Service_*" || [ -f "$d/var/mps/log/initsvm.log" ] || [ -f "$d/var/mps/log/installsvm.log" ] || [ -f "$d/var/mps/mpsdb/xen.csv" ] || [ -f "$d/etc/sdx-inventory" ] || [ -f "$d/etc/xensource-inventory" ]; then
            echo "SDX"
            return 0
        fi
        # Only treat parent containing bug-report-* as SDX if it does NOT contain non-SDX sibling bundles (e.g., collector_P_*, *.mps)
        if _ns_has_glob "$d/bug-report-*" && ! _ns_has_glob "$d/collector_*" && ! _ns_has_glob "$d/*.mps" && ! _ns_has_glob "$d/NetScaler_*" && ! _ns_has_glob "$d/*.conf" && ! _ns_has_glob "$d/*[bB]ackup*"; then
            echo "SDX"
            return 0
        fi
    fi

    # 2. Console Agent (ADM_AGENT) -- checked BEFORE Console (both share mps/version.conf)
    if [ -f "$d/mpsconfig/.lmp/agent" ] || _ns_has_glob "$d/var/mps/log/mps_cloudagent.log*" || _ns_has_glob "$d/var/mps/log/agent_self_healing.log*" || _ns_has_glob "$d/var/mps/log/register_agent_cloud.py.log*"; then
        echo "ADM_AGENT"
        return 0
    fi

    # 3. Console (ADM) -- verified Console DB schema or admsysinfo_console
    if [ -f "$d/var/mps/adm_db_schema_dump.sql" ] || _ns_has_glob "$d/var/mps/log/admsysinfo_console.log*"; then
        echo "ADM"
        return 0
    fi

    # Minimal MPS fallback (when adm_db_schema_dump.sql is absent): distinguish Agent vs Console by mpsdb CSVs
    if [ -d "$d/var/mps" ] || [ -f "$d/mps/version.conf" ]; then
        if [ -d "$d/var/mps/mpsdb" ] && _ns_has_glob "$d/var/mps/mpsdb/*.csv"; then
            echo "ADM"
        else
            echo "ADM_AGENT"
        fi
        return 0
    fi

    # 4. BLX (Linux NetScaler) -- explicit BLX markers only (never loose Linux uname)
    if [ -f "$d/etc/blx/blx.conf" ] || [ -f "$d/root/.blx/blx-mode" ] || [ -f "$d/var/log/blx-boot.log" ]; then
        echo "BLX"
        return 0
    fi

    # 5. NetScaler Backups (Checked BEFORE ADC because backups also contain nsconfig/ns.conf & var/nslog/asl)
    if [ -f "$d/nsbackup.txt" ] && [ -f "$d/nsconfig/ns.conf" ]; then
        if [ -d "$d/nsconfig/ssl" ] || [ -d "$d/nsconfig/license" ] || grep -qE '^[^,]+,[[:space:]]*[23][[:space:]]*,' "$d/nsbackup.txt" 2>/dev/null; then
            echo "BACKUP_FULL"
        else
            echo "BACKUP_BASIC"
        fi
        return 0
    fi

    # 6. ADC (VPX / VPX-on-SDX / MPX techsupport bundle)
    if [ -f "$d/nsconfig/ns.conf" ] || [ -d "$d/var/nslog" ]; then
        echo "ADC"
        return 0
    fi

    echo ""
    return 0
}

# Discover bundles (and standalone ns.conf files) cleanly 1-2 levels under a directory
# Skips Old/archive/backup_old folders by default so stale bundles aren't silently swept
# Output format per line: "<TYPE>|<ABS_PATH>"
_ns_discover_bundles() {
    local base="${1:-$PWD}"
    [ -d "$base" ] || return 1

    local raw_dirs=()
    local sub
    while IFS= read -r sub; do
        [ -z "$sub" ] && continue
        local bname="${sub##*/}"
        case "$bname" in
            *_triage|triage_output|bigfoot_analysis|conFetch|offline_analysis|*.provisioning|*.stylebooks|var|etc|shell|nsconfig|flash|netscaler|mps|mpsconfig|nodes|root|usr|boot|dev|opt|proc|run|sys|Old|old|OLD|archive|Archive|ARCHIVE|backup_old|old_bundles)
                continue
                ;;
        esac
        case "$sub" in
            *"_triage/"*|*"/triage_output/"*|*"/bigfoot_analysis/"*|*"/conFetch/"*|*"/offline_analysis/"*|*"/Old/"*|*"/old/"*|*"/OLD/"*|*"/archive/"*|*"/Archive/"*)
                continue
                ;;
        esac
        raw_dirs+=("$sub")
    done < <(find "$base" -mindepth 1 -maxdepth 2 -type d 2>/dev/null | sort)

    local found_roots=()
    local d t parent_already r
    for d in "${raw_dirs[@]}"; do
        parent_already=0
        for r in "${found_roots[@]}"; do
            case "$d/" in
                "$r/"*) parent_already=1; break ;;
            esac
        done
        [ "$parent_already" -eq 1 ] && continue

        t=$(_ns_detect_type "$d")
        if [ -n "$t" ]; then
            found_roots+=("$d")
            printf '%s|%s\n' "$t" "$d"
        fi
    done

    # Also detect standalone ns.conf / *.conf files sitting directly in $base (depth 1)
    local cf
    while IFS= read -r cf; do
        [ -z "$cf" ] && continue
        if _ns_is_nsconf_file "$cf"; then
            printf 'NSCONF|%s\n' "$cf"
        fi
    done < <(find "$base" -maxdepth 1 -type f \( -name "ns.conf" -o -name "ns.conf.*" -o -name "*.conf" \) 2>/dev/null | sort)
}

# Populate auxiliary pointers (SDX SVM/Dom0, Console 3-sibling links, ns.conf, showcmds, case triage dir)
_ns_populate_ctx_details() {
    _NS_CONF=""
    _NS_SHOWCMDS=""
    _NS_SVM_ROOT=""
    _NS_DOM0_ROOT=""
    _NS_PROV_ROOT=""
    _NS_SB_ROOT=""

    if [ "$_NS_TYPE" = "NSCONF" ]; then
        if [ -f "$_NS_ROOT" ]; then
            _NS_CONF="$_NS_ROOT"
        else
            _NS_CONF=$(find "$_NS_ROOT" -maxdepth 1 -type f \( -name "ns.conf" -o -name "*.conf" \) 2>/dev/null | sort | head -n 1)
        fi
        _ns_case_triage_dir >/dev/null 2>&1
        return 0
    fi

    if [ "$_NS_TYPE" = "SDX" ]; then
        local p1 p2
        p1=$(dirname "$_NS_ROOT")
        p2=$(dirname "$p1")
        local p1b="${p1##*/}" p2b="${p2##*/}"
        # Promote upward ONLY into a genuine SDX wrapper (never into a numeric case root or multi-bundle folder)
        if [ "$p1" != "/" ] && ! [[ "$p1b" =~ ^[0-9]{6,12}$ ]] && [ "$(_ns_detect_type "$p1")" = "SDX" ]; then
            _NS_ROOT="$p1"
        elif [ "$p2" != "/" ] && ! [[ "$p2b" =~ ^[0-9]{6,12}$ ]] && [ "$(_ns_detect_type "$p2")" = "SDX" ]; then
            _NS_ROOT="$p2"
        fi

        _NS_SVM_ROOT=$(find "$_NS_ROOT" -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | head -n 1)
        if [ -z "$_NS_SVM_ROOT" ] && { [ -f "$_NS_ROOT/var/mps/log/initsvm.log" ] || [ -f "$_NS_ROOT/var/mps/mpsdb/xen.csv" ]; }; then
            _NS_SVM_ROOT="$_NS_ROOT"
        fi
        _NS_DOM0_ROOT=$(find "$_NS_ROOT" -maxdepth 2 -type d -name "bug-report-*" 2>/dev/null | head -n 1)
        if [ -z "$_NS_DOM0_ROOT" ] && { [ -f "$_NS_ROOT/etc/sdx-inventory" ] || [ -f "$_NS_ROOT/etc/xensource-inventory" ]; }; then
            _NS_DOM0_ROOT="$_NS_ROOT"
        fi
    elif [ "$_NS_TYPE" = "ADM" ]; then
        case "$_NS_ROOT" in
            *.mps)
                local prefix="${_NS_ROOT%.mps}"
                [ -d "${prefix}.provisioning" ] && _NS_PROV_ROOT="${prefix}.provisioning"
                [ -d "${prefix}.stylebooks" ]   && _NS_SB_ROOT="${prefix}.stylebooks"
                ;;
        esac
    fi

    if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ] || [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ]; then
        if [ -f "$_NS_ROOT/nsconfig/ns.conf" ]; then
            _NS_CONF="$_NS_ROOT/nsconfig/ns.conf"
        else
            _NS_CONF=$(find "$_NS_ROOT" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | head -n 1)
        fi
        if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
            _NS_SHOWCMDS=$(find "$_NS_ROOT" -maxdepth 3 -type f \( -name "showcmds.txt" -o -name "nsout" \) 2>/dev/null | head -n 1)
        fi
    fi

    _ns_case_triage_dir >/dev/null 2>&1
}

_ns_ctx() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "${FUNCNAME[1]:-CTX}" || return 1; fi
    local force="${1:-0}"

    if [ "$force" != "1" ] && [ -n "$_NS_ROOT" ] && [ -e "$_NS_ROOT" ]; then
        if [ -f "$_NS_ROOT" ]; then
            local fdir
            fdir=$(dirname "$_NS_ROOT")
            case "$PWD/" in
                "$fdir/"*) return 0 ;;
            esac
        else
            case "$PWD/" in
                "$_NS_ROOT/"*) return 0 ;;
            esac
        fi
    fi

    _NS_ROOT=""
    _NS_TYPE=""
    _NS_CONF=""
    _NS_SHOWCMDS=""
    _NS_SVM_ROOT=""
    _NS_DOM0_ROOT=""
    _NS_PROV_ROOT=""
    _NS_SB_ROOT=""
    _NS_CASE_DIR=""
    _NS_CASE_NUM=""
    _NS_TRIAGE_BASE=""
    _NS_NODE_DIR=""
    _NS_FILE_PREFIX=""

    # 1. Upward walk from PWD
    local dir="$PWD"
    while [ -n "$dir" ] && [ "$dir" != "/" ]; do
        local t
        t=$(_ns_detect_type "$dir")
        if [ -n "$t" ]; then
            _NS_ROOT="$dir"
            _NS_TYPE="$t"
            break
        fi
        dir=$(dirname "$dir")
    done

    # 2. Downward peek (if sitting in case root, backup wrapper, Console wrapper, or standalone ns.conf dir)
    if [ -z "$_NS_ROOT" ]; then
        _ns_tty "\e[90m[*] Scanning for extracted bundles / backups / ns.conf in $PWD...\e[0m"
        local candidates=()
        local ctypes=()
        local ctype cpath
        while IFS='|' read -r ctype cpath; do
            [ -z "$cpath" ] && continue
            ctypes+=("$ctype")
            candidates+=("$cpath")
        done < <(_ns_discover_bundles "$PWD")

        if [ ${#candidates[@]} -eq 1 ]; then
            _NS_ROOT="${candidates[0]}"
            _NS_TYPE="${ctypes[0]}"
            _ns_tty "\e[36m[*] Auto-detected target: $(basename "$_NS_ROOT") [$_NS_TYPE]\e[0m"
            [ -d "$_NS_ROOT" ] && cd "$_NS_ROOT" 2>/dev/null || true
        elif [ ${#candidates[@]} -gt 1 ]; then
            _ns_tty "\n\e[1;33m[!] Not inside a bundle. Found ${#candidates[@]} targets here:\e[0m"
            local idx _max_rel=20
            for idx in "${!candidates[@]}"; do
                local _r="${candidates[$idx]#$PWD/}"
                [ "${#_r}" -gt "$_max_rel" ] && _max_rel="${#_r}"
            done
            for idx in "${!candidates[@]}"; do
                local rel="${candidates[$idx]#$PWD/}"
                _ns_tty "$(printf '  [%d] %-*s  [%s]' "$((idx + 1))" "$_max_rel" "$rel" "${ctypes[$idx]}")"
            done
            local pick=""
            if [ -t 0 ] && [ -r /dev/tty ]; then
                read -r -p "Select target number to enter & run (or 'q' to cancel): " pick </dev/tty 2>/dev/null || pick=""
            fi
            if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "${#candidates[@]}" ]; then
                _NS_ROOT="${candidates[$((pick - 1))]}"
                _NS_TYPE="${ctypes[$((pick - 1))]}"
                [ -d "$_NS_ROOT" ] && cd "$_NS_ROOT" 2>/dev/null || true
            else
                _ns_tty "Cancelled."
                return 1
            fi
        else
            local archives
            archives=$(find "$PWD" -maxdepth 1 -type f \( -iname "*.tgz" -o -iname "*.tar.gz" -o -iname "*.tar.bz2" -o -iname "*.zip" -o -iname "*.tar" \) 2>/dev/null)
            if [ -n "$archives" ]; then
                _ns_tty "\e[33m[!] No extracted bundle/backup found here, but unextracted archive(s) exist:\e[0m"
                _ns_tty "$(echo "$archives" | sed 's/^/  - /')"
                _ns_tty "    Extract one first (e.g., tar -xzvf <file>)"
            else
                _ns_tty "\e[31m[!] No NetScaler bundle, backup, or ns.conf detected in or above: $PWD\e[0m"
            fi
            return 1
        fi
    fi

    _ns_populate_ctx_details
    return 0
}

# --------------------------------------------------------------------
# 4. UNIFIED WINSCP-READY CASE TRIAGE FOLDER ROUTER
# --------------------------------------------------------------------
_ns_case_triage_dir() {
    local do_mkdir=0
    [ "$1" = "--mkdir" ] && do_mkdir=1

    local root="${_NS_ROOT:-$PWD}"
    local btype="${_NS_TYPE:-}"
    local bname
    bname=$(basename "$root")

    # 1. Extract numeric case number from path (e.g., /upload/ftp/101963844/...)
    #    If nsdeep launched from a non-numeric case root, _NS_FORCE_CASE_DIR pins all nodes together.
    local case_dir="" case_num=""
    local cur="$root"
    while [ -n "$cur" ] && [ "$cur" != "/" ]; do
        local seg="${cur##*/}"
        if [[ "$seg" =~ ^[0-9]{6,12}$ ]]; then
            case_num="$seg"
            case_dir="$cur"
            break
        fi
        cur=$(dirname "$cur")
    done

    if [ -z "$case_num" ]; then
        if [ -n "${_NS_FORCE_CASE_DIR:-}" ] && [ -d "${_NS_FORCE_CASE_DIR}" ]; then
            case_dir="$_NS_FORCE_CASE_DIR"
            case_num=$(basename "$case_dir" | sed 's/[^A-Za-z0-9._-]/_/g')
        else
            case_dir=$(dirname "$root")
            case_num=$(echo "$bname" | sed 's/[^A-Za-z0-9._-]/_/g')
        fi
    fi

    # Handle wrapper parent name when backup extracts into generic 'backup/' folder
    local label_src="$bname"
    if [ "$bname" = "backup" ] && { [ "$btype" = "BACKUP_FULL" ] || [ "$btype" = "BACKUP_BASIC" ]; }; then
        local par_b
        par_b=$(basename "$(dirname "$root")")
        if [ -n "$par_b" ] && [ "$par_b" != "/" ] && ! [[ "$par_b" =~ ^[0-9]{6,12}$ ]]; then
            label_src="$par_b"
        fi
    fi

    # 2. Determine normalized role prefix (P-, S-, BLX-, SDX-, Console-, Agent-, BackupFull-, BackupBasic-, Conf-)
    local role="ADC"
    case "$btype" in
        SDX)          role="SDX" ;;
        ADM_AGENT)    role="Agent" ;;
        ADM)          role="Console" ;;
        BLX)          role="BLX" ;;
        BACKUP_FULL)  role="BackupFull" ;;
        BACKUP_BASIC) role="BackupBasic" ;;
        NSCONF)       role="Conf" ;;
        ADC)
            case "$bname" in
                *_P_*|collector_P_*) role="P" ;;
                *_S_*|collector_S_*) role="S" ;;
                *)
                    if [ -n "$_NS_SHOWCMDS" ] && grep -qiE "Master State:[[:space:]]*Primary" "$_NS_SHOWCMDS" 2>/dev/null; then
                        role="P"
                    elif [ -n "$_NS_SHOWCMDS" ] && grep -qiE "Master State:[[:space:]]*Secondary" "$_NS_SHOWCMDS" 2>/dev/null; then
                        role="S"
                    else
                        role="ADC"
                    fi
                    ;;
            esac
            ;;
        *) role="Node" ;;
    esac

    # 3. Extract IP & DateTime token cleanly from bundle/file name (+ preserve distinct trailing suffix to avoid collisions)
    local ip_tok="" dt_tok="" tail_sfx=""
    ip_tok=$(echo "$label_src" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
    if [ -z "$ip_tok" ] && [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
        ip_tok=$(awk '/^set ns config / { for(i=1;i<=NF;i++) if($i=="-IPAddress") { print $(i+1); exit } }' "$_NS_CONF" 2>/dev/null)
    fi
    [ -z "$ip_tok" ] && ip_tok="noIP"

    dt_tok=$(echo "$label_src" | grep -oE '[0-9]{1,2}[A-Za-z]{3}[0-9]{4}(_[0-9]{2}_[0-9]{2}(_[0-9]{2})?)?' | head -n 1)
    if [ -z "$dt_tok" ]; then
        dt_tok=$(echo "$label_src" | grep -oE '[0-9]{8}(_?[0-9]{4,6})?' | head -n 1)
    fi
    if [ -n "$dt_tok" ]; then
        local after_dt="${label_src#*"$dt_tok"}"
        after_dt="${after_dt%.mps}"
        after_dt="${after_dt%.conf}"
        if [[ "$after_dt" =~ ^[_-][A-Za-z0-9._-]+$ ]]; then
            tail_sfx=$(echo "$after_dt" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-16)
        fi
    else
        dt_tok=$(echo "${label_src%.conf}" | sed 's/[^A-Za-z0-9._-]/_/g' | cut -c1-24)
    fi

    local node_tag="${role}-${ip_tok}-${dt_tok}${tail_sfx}"
    node_tag=$(echo "$node_tag" | sed 's/[^A-Za-z0-9._-]/_/g')

    _NS_CASE_DIR="$case_dir"
    _NS_CASE_NUM="$case_num"
    _NS_TRIAGE_BASE="$case_dir/${case_num}_triage"
    _NS_NODE_DIR="$_NS_TRIAGE_BASE/$node_tag"
    if [ "$case_num" = "$(echo "$bname" | sed 's/[^A-Za-z0-9._-]/_/g')" ]; then
        _NS_FILE_PREFIX="${node_tag}"
    else
        _NS_FILE_PREFIX="${case_num}_${node_tag}"
    fi

    if [ "$do_mkdir" -eq 1 ]; then
        if ! mkdir -p "$_NS_NODE_DIR" 2>/dev/null; then
            local fb_base="$root"
            [ -f "$fb_base" ] && fb_base=$(dirname "$fb_base")
            _NS_TRIAGE_BASE="$fb_base/triage_output"
            _NS_NODE_DIR="$_NS_TRIAGE_BASE"
            mkdir -p "$_NS_NODE_DIR" 2>/dev/null || _NS_NODE_DIR="$fb_base"
        fi
    fi

    echo "$_NS_NODE_DIR"
}

nsctx() {
    case "$1" in
        -h|--help)
            echo "Usage: nsctx [-r|--reset]"
            echo ""
            echo "What it does:"
            echo "  Displays the currently detected & cached NetScaler bundle context, including:"
            echo "    - Bundle Root & Type (SDX / ADM_AGENT / ADM / BLX / ADC)"
            echo "    - Sub-roots (SDX SVM + Dom0, or Console .provisioning + .stylebooks siblings)"
            echo "    - Key files (ns.conf, showcmds.txt) and WinSCP triage output folder path"
            echo ""
            echo "Options:"
            echo "  -r, --reset   Clear the cached context and force fresh auto-detection from PWD."
            echo ""
            echo "Examples:"
            echo "  nsctx         -> Verify which bundle & output path are currently active"
            echo "  nsctx -r      -> Force re-detection after extracting a new bundle"
            return 0
            ;;
        -r|--reset)
            _NS_ROOT="" _NS_TYPE="" _NS_CONF="" _NS_SHOWCMDS="" _NS_SVM_ROOT="" _NS_DOM0_ROOT="" _NS_PROV_ROOT="" _NS_SB_ROOT=""
            echo "[*] Bundle context cache cleared."
            _ns_ctx 1 || return 1
            ;;
        *)
            _ns_ctx || return 1
            ;;
    esac

    echo -e "\n\e[1m=== [ACTIVE BUNDLE CONTEXT] ===\e[0m"
    echo "  [Root]          : $_NS_ROOT"
    echo "  [Type]          : $_NS_TYPE"
    [ -n "$_NS_SVM_ROOT" ]  && echo "  [SDX SVM Root]  : $_NS_SVM_ROOT"
    [ -n "$_NS_DOM0_ROOT" ] && echo "  [SDX Dom0 Root] : $_NS_DOM0_ROOT"
    [ -n "$_NS_PROV_ROOT" ] && echo "  [Provisioning]  : $_NS_PROV_ROOT"
    [ -n "$_NS_SB_ROOT" ]   && echo "  [StyleBooks]    : $_NS_SB_ROOT"
    [ -n "$_NS_CONF" ]      && echo "  [ns.conf]       : $_NS_CONF"
    [ -n "$_NS_SHOWCMDS" ]  && echo "  [showcmds]      : $_NS_SHOWCMDS"
    echo "  [Case Output]   : $_NS_NODE_DIR"
    echo ""
}

nsroot() {
    case "$1" in
        -h|--help)
            echo "Usage: nsroot"
            echo ""
            echo "What it does:"
            echo "  Jumps (cd) immediately back to the active bundle root from anywhere deep"
            echo "  inside var/log, nsconfig, or SDX subdirectories."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    if [ -f "$_NS_ROOT" ]; then cd "$(dirname "$_NS_ROOT")" && pwd; else cd "$_NS_ROOT" && pwd; fi
}

# --------------------------------------------------------------------
# 5. 3-TIER APPLIANCE CLOCK & TIMEZONE RESOLVER (_ns_get_tz)
# --------------------------------------------------------------------
# Usage: _ns_get_tz [bundle_root]
# Uses strictly portable awk regexes (zero {m,n} intervals for FreeBSD/mawk safety)
_ns_get_tz() {
    local target="${1:-$_NS_ROOT}"
    if [ -z "$target" ]; then echo "Unknown (no bundle root)"; return 1; fi

    local search_root="$target"
    if [ "$target" = "$_NS_ROOT" ] && [ -n "$_NS_SVM_ROOT" ]; then
        search_root="$_NS_SVM_ROOT"
    fi

    local tz_str="" tz_src=""

    # Standalone ns.conf file shortcut
    if [ -f "$search_root" ]; then
        local lm
        lm=$(head -n 5 "$search_root" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r' | xargs)
        if [ -n "$lm" ]; then echo "$lm [ns.conf Last modified]"; else echo "$(_ns_file_mtime "$search_root") [file mtime]"; fi
        return 0
    fi

    # Tier 1: shell/date.out or Dom0 curtime.out
    local date_f
    date_f=$(find "$search_root" -maxdepth 3 -type f \( -name "date.out" -o -name "curtime.out" \) 2>/dev/null | head -n 1)
    if [ -n "$date_f" ] && [ -s "$date_f" ]; then
        tz_str=$(head -n 1 "$date_f" 2>/dev/null | tr -d '\r' | xargs)
        tz_src="$(basename "$date_f")"
    fi

    # Tier 2: showtech_info.out or showcmds.txt
    if [ -z "$tz_str" ]; then
        local st_f
        st_f=$(find "$search_root" -maxdepth 3 -type f -name "showtech_info.out" 2>/dev/null | head -n 1)
        if [ -n "$st_f" ] && [ -s "$st_f" ]; then
            tz_str=$(grep -iE 'time|date|UTC|GMT' "$st_f" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
            [ -n "$tz_str" ] && tz_src="showtech_info.out"
        fi
    fi
    if [ -z "$tz_str" ]; then
        local local_showcmds=""
        if [ "$target" = "$_NS_ROOT" ] && [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ]; then
            local_showcmds="$_NS_SHOWCMDS"
        else
            local_showcmds=$(find "$search_root" -maxdepth 3 -type f \( -name "showcmds.txt" -o -name "nsout" \) 2>/dev/null | head -n 1)
        fi
        if [ -n "$local_showcmds" ] && [ -r "$local_showcmds" ]; then
            tz_str=$(grep -iE '(Local|Current) time:|System Time:' "$local_showcmds" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
            [ -n "$tz_str" ] && tz_src="showcmds.txt"
        fi
    fi

    # Tier 3: Infer local-vs-GMT offset from var/log/ns.log
    if [ -z "$tz_str" ] && [ -r "$search_root/var/log/ns.log" ]; then
        local inferred
        inferred=$(awk '
            /[0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][0-9][0-9]:[0-9][0-9]:[0-9][0-9]:[0-9][0-9] GMT/ {
                split($3, l, ":")
                lmin = l[1]*60 + l[2]
                for (i=4; i<=NF; i++) {
                    if ($i ~ /^[0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][0-9][0-9]:[0-9][0-9]:[0-9][0-9]:[0-9][0-9]$/ && $(i+1) == "GMT") {
                        split($i, dt, ":")
                        gmin = dt[2]*60 + dt[3]
                        diff = lmin - gmin
                        if (diff > 720) diff -= 1440
                        if (diff < -720) diff += 1440
                        sign = (diff >= 0) ? "+" : "-"
                        if (diff < 0) diff = -diff
                        hh = int(diff / 60)
                        mm = diff % 60
                        printf "Local %s %s %s vs %s GMT (Inferred UTC%s%02d:%02d)", $1, $2, $3, $i, sign, hh, mm
                        exit
                    }
                }
            }
        ' "$search_root/var/log/ns.log" 2>/dev/null)
        if [ -n "$inferred" ]; then
            tz_str="$inferred"
            tz_src="ns.log local-vs-GMT"
        fi
    fi

    # Fallback: last timestamp from messages/ns.log/mps_cloudagent.log
    if [ -z "$tz_str" ]; then
        local any_log
        for any_log in "$search_root/var/mps/log/mps_cloudagent.log" "$search_root/var/log/messages" "$search_root/var/log/ns.log"; do
            if [ -s "$any_log" ]; then
                tz_str=$(tail -n 1 "$any_log" 2>/dev/null | cut -c1-24 | tr -d '\r')
                tz_src="tail $(basename "$any_log")"
                break
            fi
        done
    fi

    # Append NTP/Chrony server summary if configured
    local ntp_hint=""
    local ntp_f=""
    for ntp_f in "$search_root/nsconfig/ntp.conf" "$search_root/etc/ntp.conf" "$search_root/etc/chrony.conf"; do
        if [ -r "$ntp_f" ]; then
            local srvs
            srvs=$(awk '/^[[:space:]]*(server|pool)[[:space:]]+/ {print $2}' "$ntp_f" 2>/dev/null | head -n 2 | tr '\n' ',' | sed 's/,$//')
            if [ -n "$srvs" ]; then
                ntp_hint=" | NTP: $srvs"
                break
            fi
        fi
    done

    if [ -n "$tz_str" ]; then
        echo "$tz_str [$tz_src]$ntp_hint"
    else
        echo "Timezone unavailable$ntp_hint"
    fi
}

# --------------------------------------------------------------------
# 6. NEWEST-FIRST ROTATED LOG WALKER (_ns_list_rotated_logs)
# --------------------------------------------------------------------
_ns_list_rotated_logs() {
    local dir="$1"
    local base="$2"
    local max_rot="${3:-5}"
    [ -d "$dir" ] || return 0

    [ -f "$dir/$base" ] && printf '%s\n' "$dir/$base"

    # Count found rotated generations (handles both BSD newsyslog starting at .0 and Python RotatingFileHandler starting at .1)
    local n=0 found=0 max_idx=$((max_rot + 2))
    while [ "$n" -le "$max_idx" ] && [ "$found" -lt "$max_rot" ]; do
        if [ -f "$dir/$base.$n" ]; then
            printf '%s\n' "$dir/$base.$n"
            found=$((found + 1))
        elif [ -f "$dir/$base.$n.gz" ]; then
            printf '%s\n' "$dir/$base.$n.gz"
            found=$((found + 1))
        fi
        n=$((n + 1))
    done
}

# Glob-aware newest-first log walker for dated/numbered logs (e.g., postgresql-*.log*, cve_upgrade.log*, ProdlicSDK*.log*, lstream.log*)
# Emits exact active *.log files FIRST (so active cve_upgrade.log is never pushed out by dated archives), then reverse-sorted rotated/dated files.
_ns_list_dated_logs() {
    local dir="$1"
    local glob_pat="$2"
    local max_files="${3:-6}"
    [ -d "$dir" ] || return 0

    local all_f=() active_f=() rotated_f=() f
    while IFS= read -r f; do
        [ -z "$f" ] && continue
        case "$f" in
            *.gz) [ -f "${f%.gz}" ] && continue ;;
        esac
        all_f+=("$f")
    done < <(find "$dir" -maxdepth 1 -type f -name "$glob_pat" 2>/dev/null | (sort -Vr 2>/dev/null || sort -r))

    for f in "${all_f[@]}"; do
        local bn="${f##*/}"
        if [[ "$bn" =~ \.log$ ]] && ! [[ "$bn" =~ [0-9]{4}-[0-9]{2}-[0-9]{2} ]]; then
            active_f+=("$f")
        else
            rotated_f+=("$f")
        fi
    done

    local cnt=0
    for f in "${active_f[@]}" "${rotated_f[@]}"; do
        [ -z "$f" ] && continue
        printf '%s\n' "$f"
        cnt=$((cnt + 1))
        [ "$cnt" -ge "$max_files" ] && break
    done
}

# --------------------------------------------------------------------
# Helper: collect active + newest max_rot files per base (or dated glob),
# ordered oldest->newest so chronological scans & 'tail' always surface newest events.
_ns_collect_logs() {
    local ldir="$1" max_r="${2:-3}"
    shift 2
    [ -d "$ldir" ] || return 0
    local b f seen="|"
    for b in "$@"; do
        local batch=()
        case "$b" in
            *"*"*)
                while IFS= read -r f; do [ -n "$f" ] && batch+=("$f"); done < <(_ns_list_dated_logs "$ldir" "$b" "$((max_r + 1))")
                ;;
            *)
                while IFS= read -r f; do [ -n "$f" ] && batch+=("$f"); done < <(_ns_list_rotated_logs "$ldir" "$b" "$max_r")
                ;;
        esac
        local bi=$(( ${#batch[@]} - 1 ))
        while [ "$bi" -ge 0 ]; do
            f="${batch[$bi]}"
            case "$seen" in *"|$f|"*) ;; *) seen="${seen}${f}|"; printf '%s\n' "$f" ;; esac
            bi=$((bi - 1))
        done
    done
}

# 7. IN-MEMORY SMART LOG DEDUPLICATOR (_ns_smart_dedup)
# --------------------------------------------------------------------
# Portable awk (zero {m,n} interval expressions -> 100% FreeBSD awk & mawk safe)
_ns_smart_dedup() {
    local max_raw="${1:-50000}"
    local max_out="${2:-1000}"

    LC_ALL=C awk -v max_raw="$max_raw" -v max_out="$max_out" -v max_line_len="600" '
    function extract_ts(s,   t) {
        if (match(s, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][T ][0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) {
            return substr(s, RSTART, RLENGTH)
        }
        if (match(s, /(^|[^0-9])[0-9][0-9]?[ ]+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[ ]+[0-9][0-9][ ]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) {
            t = substr(s, RSTART, RLENGTH)
            sub(/^[^0-9]+/, "", t)
            return t
        }
        if (match(s, /(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[ ]+[0-9]+[ ]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) {
            return substr(s, RSTART, RLENGTH)
        }
        return "N/A"
    }
    function normalize(s) {
        # Strip zgrep path/file:lineno: prefix ONLY when it looks like a real path/log file
        sub(/^[^ ]*\/[^ :]+:[0-9]+:/, "", s)
        sub(/^[^ ]*\.(log|out|txt|conf)(\.[0-9]+)?(\.gz)?:[0-9]+:/, "", s)
        # Pre-cap before regex passes so giant JSON/config blobs never burn CPU
        if (length(s) > 400) s = substr(s, 1, 400)
        # Mask ISO-8601 timestamps (with optional fractional seconds and Z)
        gsub(/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][T ][0-9][0-9]:[0-9][0-9]:[0-9][0-9]([.,][0-9]+)?Z?/, "<TS>", s)
        # Mask Console DD Mon YY HH:MM:SS(.mmm)? timestamps (e.g. 19 Oct 26 05:26:23.258)
        gsub(/[0-9][0-9]?[ ]+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[ ]+[0-9][0-9][ ]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?/, "<TS>", s)
        # Mask ADC embedded GMT timestamps
        gsub(/[0-9][0-9]\/[0-9][0-9]\/[0-9][0-9][0-9][0-9]:[0-9][0-9]:[0-9][0-9]:[0-9][0-9][ ]+GMT/, "<GMT>", s)
        # Mask syslog timestamps
        gsub(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[ ]+[0-9]+[ ]+[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/, "<TS>", s)
        # Mask Agent OpenTelemetry trace-id & span-id
        gsub(/trace-id=[0-9a-fA-F]+/, "trace-id=<HEX>", s)
        gsub(/span-id=[0-9a-fA-F]+/, "span-id=<HEX>", s)
        # Mask UUIDs (8-4-4-4-12 hex)
        gsub(/[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]/, "<UUID>", s)
        # Mask IPv4 with optional :port
        gsub(/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(:[0-9]+)?/, "<IP>", s)
        # Mask full/compressed IPv6 addresses
        gsub(/[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F:]+/, "<IPV6>", s)
        gsub(/[0-9a-fA-F]+::[0-9a-fA-F:]*/, "<IPV6>", s)
        # Mask cookies / session tokens
        gsub(/(NSC_|JSESSIONID=|session_id=|sessionid=|token=)[A-Za-z0-9._-]+/, "<TOKEN>", s)
        # Mask bracketed PIDs, worker numbers & Console [#220] thread IDs
        gsub(/\[#?[0-9]+\]/, "[<PID>]", s)
        # Mask long numeric IDs (5+ digits)
        gsub(/[0-9][0-9][0-9][0-9][0-9]+/, "<NUM>", s)
        # Collapse whitespace
        gsub(/[ \t]+/, " ", s)
        sub(/^ /, "", s)
        if (length(s) > 180) s = substr(s, 1, 180) "..."
        return s
    }
    {
        raw_total++
        if (raw_total > max_raw) {
            hit_ceiling = 1
            exit
        }
        gsub(/\r/, "")
        # Shorten absolute zgrep file paths (/upload/ftp/.../var/log/ns.log:12:) to basename:lineno:
        if (match($0, /^\/[^ :]+:[0-9]+:/)) {
            pfx = substr($0, 1, RLENGTH)
            rest = substr($0, RLENGTH + 1)
            sub(/^.*\//, "", pfx)
            $0 = pfx rest
        }
        # Pre-slice oversized single-line payloads (e.g. 1.7MB NITRORESP JSON) BEFORE regex/storage
        orig_len = length($0)
        if (orig_len > max_line_len) {
            $0 = substr($0, 1, max_line_len) "... [truncated from " orig_len " chars]"
        }
        ts = extract_ts($0)
        sig = normalize($0)

        if (!(sig in cnt)) {
            uniq_n++
            sigs[uniq_n] = sig
            first_ts[sig] = ts
            sample[sig] = $0
            cnt[sig] = 0
            tail_pos[sig] = 0
        }
        cnt[sig]++
        last_ts[sig] = ts
        c = cnt[sig]

        if (c <= 10) {
            head_line[sig, c] = $0
            head_ord[sig, c] = raw_total
        } else {
            slot = ((c - 11) % 10) + 1
            tail_line[sig, slot] = $0
            tail_ord[sig, slot] = raw_total
            tail_pos[sig] = slot
        }
    }
    END {
        if (raw_total == 0) {
            print " -> None found."
            exit
        }

        scanned = hit_ceiling ? max_raw : raw_total
        printf "[EVENT SCORECARD] Scanned: %d raw matches | Unique Patterns: %d", scanned, uniq_n
        if (hit_ceiling) printf " [CEILING HIT: stopped at %d matches]", max_raw
        printf "\n"
        print "--------------------------------------------------------------------------------"

        # Partial top-K selection sort (K=40): O(K*N) instead of O(N^2)
        show_sc = (uniq_n > 40) ? 40 : uniq_n
        for (i = 1; i <= uniq_n; i++) order[i] = i
        for (i = 1; i <= show_sc; i++) {
            best = i
            for (j = i + 1; j <= uniq_n; j++) {
                if (cnt[sigs[order[j]]] > cnt[sigs[order[best]]]) best = j
            }
            if (best != i) {
                tmp = order[i]; order[i] = order[best]; order[best] = tmp
            }
        }

        for (i = 1; i <= show_sc; i++) {
            s = sigs[order[i]]
            printf "  [%6d hits] (%s -> %s)\n", cnt[s], first_ts[s], last_ts[s]
            printf "               Pattern : %s\n", s
            samp = sample[s]
            if (length(samp) > 240) samp = substr(samp, 1, 240) "..."
            printf "               Sample  : %s\n", samp
        }
        if (uniq_n > 40) {
            printf "  ... (%d additional low-frequency unique patterns omitted from scorecard)\n", uniq_n - 40
        }

        print ""
        printf "[SMART-CAPPED TIMELINE] (First 10 + Last 10 per repeating pattern | 100%% rare | Cap: %d lines)\n", max_out
        print "--------------------------------------------------------------------------------"

        for (i = 1; i <= uniq_n; i++) {
            s = sigs[i]
            c = cnt[s]
            hmax = (c < 10) ? c : 10
            for (k = 1; k <= hmax; k++) {
                idx = head_ord[s, k]
                kept[idx] = head_line[s, k]
                kept_n++
                kept_idx[kept_n] = idx
            }
            if (c > 10) {
                tcount = (c - 10 < 10) ? (c - 10) : 10
                omitted = c - 10 - tcount
                if (c - 10 <= 10) {
                    start_slot = 1
                } else {
                    start_slot = (tail_pos[s] % 10) + 1
                }
                for (k = 0; k < tcount; k++) {
                    sl = ((start_slot - 1 + k) % 10) + 1
                    idx = tail_ord[s, sl]
                    if (k == 0 && omitted > 0) {
                        omit_before[idx] = omitted
                    }
                    kept[idx] = tail_line[s, sl]
                    kept_n++
                    kept_idx[kept_n] = idx
                }
            }
        }

        gap = int(kept_n / 2)
        while (gap > 0) {
            for (i = gap + 1; i <= kept_n; i++) {
                v = kept_idx[i]
                j = i
                while (j > gap && kept_idx[j - gap] > v) {
                    kept_idx[j] = kept_idx[j - gap]
                    j -= gap
                }
                kept_idx[j] = v
            }
            gap = int(gap / 2)
        }

        printed = 0
        for (i = 1; i <= kept_n; i++) {
            if (printed >= max_out) {
                printf "... [TIMELINE CAP REACHED: %d lines shown; %d additional kept lines truncated]\n", max_out, kept_n - i + 1
                break
            }
            idx = kept_idx[i]
            if (idx in omit_before) {
                printf "  ... [omitted %d repeated occurrence(s) of matching pattern] ...\n", omit_before[idx]
            }
            print kept[idx]
            printed++
        }
    }
    '
}

# --------------------------------------------------------------------
# 8. SESSION RECORDER ('rec') -- BSD SED SAFE + WINSCP ROUTED
# --------------------------------------------------------------------
_ns_rec_watchdog() {
    [ "${_NS_REC_ACTIVE:-0}" = "1" ] || return 0
    local now
    now=$(date +%s)

    if [ -n "${_NS_REC_LAST_TS:-}" ] && [ $((now - _NS_REC_LAST_TS)) -ge 7200 ]; then
        _ns_tty "\n\e[33m[REC] Auto-stopping: no commands run for 2 hours.\e[0m"
        exit 0
    fi

    if [ -n "${_NS_REC_ROOT:-}" ]; then
        case "$PWD/" in
            "$_NS_REC_ROOT/"*) ;;
            *)
                _ns_tty "\n\e[33m[REC] Auto-stopping: switched outside recorded folder ($_NS_REC_ROOT).\e[0m"
                exit 0
                ;;
        esac
    fi

    export _NS_REC_LAST_TS="$now"
}

case ";${PROMPT_COMMAND:-};" in
    *"_ns_rec_watchdog"*) ;;
    *) PROMPT_COMMAND="history -a; _ns_rec_watchdog${PROMPT_COMMAND:+; $PROMPT_COMMAND}" ;;
esac

rec() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "rec" || return 1; fi
    case "$1" in
        -h|--help)
            echo "Usage: rec [stop | status]"
            echo ""
            echo "What it does:"
            echo "  Records every command you type and its clean plain-text output (ANSI colors &"
            echo "  terminal title codes stripped safely for FreeBSD) into 06_session_rec.txt."
            echo ""
            echo "Where logs are saved:"
            echo "  - Inside a bundle : <CASE_NUM>_triage/<Node>/<CASE>_<Node>_06_session_rec.txt"
            echo "  - Outside a bundle: ./06_session_rec.txt"
            echo ""
            echo "Safety & Automation:"
            echo "  - Disables the 500-line pager so full output is captured cleanly."
            echo "  - Appends with a timestamp divider if 06_session_rec.txt already exists."
            echo "  - Auto-stops if idle for 2 hours or if you cd/cs outside the recorded root."
            echo ""
            echo "Subcommands:"
            echo "  rec          -> Start recording session"
            echo "  rec status   -> Show active recording target & log file"
            echo "  rec stop     -> Stop recording (equivalent to typing 'exit')"
            return 0
            ;;
        status)
            if [ "${_NS_REC_ACTIVE:-0}" = "1" ]; then
                echo "[REC] ACTIVE | Folder: $_NS_REC_ROOT | Log: $_NS_REC_FILE"
            else
                echo "[REC] Not currently recording. Run 'rec' to start."
            fi
            return 0
            ;;
        stop)
            if [ "${_NS_REC_ACTIVE:-0}" = "1" ]; then
                echo "[REC] Stopping recording..."
                exit 0
            else
                echo "[REC] Not currently recording."
                return 0
            fi
            ;;
    esac

    if [ "${_NS_REC_ACTIVE:-0}" = "1" ]; then
        echo "[REC] Already recording to: $_NS_REC_FILE (type 'rec stop' or 'exit' to finish)."
        return 0
    fi

    if ! _have script; then
        echo "[ERROR] 'script' utility not found on this host."
        return 1
    fi

    local target_root="$PWD"
    local final_log="$PWD/06_session_rec.txt"

    local chk="$PWD"
    local found_b="" found_t=""
    while [ -n "$chk" ] && [ "$chk" != "/" ]; do
        found_t=$(_ns_detect_type "$chk")
        if [ -n "$found_t" ]; then
            found_b="$chk"
            break
        fi
        chk=$(dirname "$chk")
    done

    if [ -n "$found_b" ]; then
        _NS_ROOT="$found_b"
        _NS_TYPE="$found_t"
        _ns_populate_ctx_details
        target_root="$_NS_ROOT"
        local node_dir
        node_dir=$(_ns_case_triage_dir --mkdir)
        final_log="$node_dir/${_NS_FILE_PREFIX}_06_session_rec.txt"
    fi

    local raw_tmp
    raw_tmp=$(mktemp "/tmp/ns_rec.XXXXXX")
    local start_ts
    start_ts=$(date '+%Y-%m-%d %H:%M:%S %Z')

    echo -e "\n\e[1;32m[REC] Recording started -> $final_log\e[0m"
    echo -e "\e[90m      Pager disabled for clean text. Auto-stops after 2h idle or leaving folder.\e[0m"
    echo -e "\e[90m      Type 'rec stop' or 'exit' to end recording.\e[0m\n"

    trap 'rm -f "$raw_tmp"; trap - INT' INT
    {
        echo ""
        if [ -n "$found_b" ] && type _ns_report_header >/dev/null 2>&1; then
            _ns_report_header "06 MANUAL SESSION TRANSCRIPT (rec)" "INTERACTIVE"
        else
            echo "================================================================================"
            echo "  FILE PURPOSE : 06 MANUAL SESSION TRANSCRIPT (rec)"
            echo "  DIRECTORY    : $target_root"
            echo "  STARTED AT   : $start_ts"
            echo "================================================================================"
        fi
    } >> "$final_log"

    if [ "$(uname -s 2>/dev/null)" = "Linux" ]; then
        _NS_REC_ACTIVE=1 _NS_REC_ROOT="$target_root" _NS_REC_FILE="$final_log" _NS_REC_LAST_TS="$(date +%s)" script -q -c "$SHELL" "$raw_tmp"
    else
        _NS_REC_ACTIVE=1 _NS_REC_ROOT="$target_root" _NS_REC_FILE="$final_log" _NS_REC_LAST_TS="$(date +%s)" script -q "$raw_tmp" "$SHELL"
    fi
    trap - INT

    _ns_strip_ansi < "$raw_tmp" 2>/dev/null >> "$final_log"
    rm -f "$raw_tmp"

    {
        echo "--------------------------------------------------------------------------------"
        echo "SESSION RECORDING ENDED   : $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "================================================================================"
        echo ""
    } >> "$final_log"

    echo -e "\n\e[1;32m[REC] Saved clean plain-text session log to: $final_log\e[0m\n"
}

# --------------------------------------------------------------------
# 10. MULTI-CONFIG DISCOVERY, PICKER & COMPARISON ENGINE (v3.4)
# --------------------------------------------------------------------
# Discovers all NetScaler configs in a bundle/backup in priority order:
#   nsconfig/ns.conf -> shell/ns_running_config.conf -> ns.conf.* -> unified -> partitions
# Output lines: filepath|tag|version|timestamp|size
_ns_list_configs() {
    local root="${1:-$_NS_ROOT}"
    [ -n "$root" ] || return 1

    local raw_ordered=() f
    if [ -f "$root" ]; then
        raw_ordered+=("$root")
    else
        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | sort)
        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f \( -iname "*ns_running_config.conf*" -o -iname "*runningconfig*.txt" \) 2>/dev/null | sort)
        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f \( -path "*/nsconfig/ns.conf.*" -o -path "*/nsconfig/*unified*.conf*" \) 2>/dev/null | (sort -V 2>/dev/null || sort))
        if [ -d "$root/nsconfig/partitions" ]; then
            while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root/nsconfig/partitions" -maxdepth 2 -type f -name "ns.conf" 2>/dev/null | sort)
        fi
    fi

    local seen="|" c_ver c_ts c_sz c_tag
    for f in "${raw_ordered[@]}"; do
        [ -r "$f" ] || continue
        case "$seen" in *"|$f|"*) continue ;; esac
        seen="${seen}${f}|"

        c_ver=$(head -n 5 "$f" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r|' | xargs)
        [ -z "$c_ver" ] && c_ver="Version N/A"

        c_ts=$(head -n 5 "$f" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r|' | xargs)
        if [ -n "$c_ts" ]; then
            c_ts="$c_ts (saved)"
        else
            c_ts="$(_ns_file_mtime "$f") (mtime)"
        fi

        c_sz=$(du -h "$f" 2>/dev/null | awk '{print $1}')

        case "$f" in
            */nsconfig/partitions/*/ns.conf)
                local pdir="${f%/ns.conf}"
                c_tag="PART:${pdir##*/}"
                ;;
            *running*)          c_tag="RUNNING" ;;
            */nsconfig/ns.conf) c_tag="SAVED" ;;
            */ns.conf.NS*)      c_tag="UPGRADE" ;;
            */ns.conf.new)      c_tag="NEW" ;;
            */ns.conf.old)      c_tag="OLD" ;;
            *unified*)          c_tag="UNIFIED" ;;
            */ns.conf.*)        c_tag="ARCHIVE" ;;
            *)                  c_tag="CONFIG" ;;
        esac

        printf '%s|%s|%s|%s|%s\n' "$f" "$c_tag" "$c_ver" "$c_ts" "${c_sz:-?}"
    done
}

# Interactive numbered config picker (prints menu to stderr/tty, chosen path to stdout)
_ns_pick_config() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "${FUNCNAME[1]:-pick_config}" || return 1; fi
    local root="${1:-$_NS_ROOT}"
    local files=() tags=() vers=() times=() sizes=()
    local cf tg vr ts sz
    while IFS='|' read -r cf tg vr ts sz; do
        [ -z "$cf" ] && continue
        files+=("$cf"); tags+=("$tg"); vers+=("$vr"); times+=("$ts"); sizes+=("$sz")
    done < <(_ns_list_configs "$root")

    local total=${#files[@]}
    if [ "$total" -eq 0 ]; then
        echo "[ERROR] No ns.conf or historical config files found under $root." >&2
        return 1
    fi
    if [ "$total" -eq 1 ]; then
        echo "${files[0]}"
        return 0
    fi

    {
        echo -e "\n\e[1m=== [SELECT CONFIG FILE ($total found)] ===\e[0m"
        printf "  \e[90m%-4s %-12s %-22s %-32s %-7s %s\e[0m\n" "#" "TAG" "NS VERSION" "TIMESTAMP" "SIZE" "FILE"
        echo "  --------------------------------------------------------------------------------------"
        local i rel
        for i in "${!files[@]}"; do
            rel="${files[$i]#$root/}"
            printf "  [%2d] %-12s %-22s %-32s %-7s %s\n" "$((i + 1))" "${tags[$i]}" "${vers[$i]}" "${times[$i]}" "${sizes[$i]}" "$rel"
        done
        echo ""
    } >&2

    local pick=""
    read -r -p "Pick config [1-$total, or 'q' to cancel]: " pick </dev/tty >&2
    if [ -z "$pick" ] || [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
        return 1
    fi
    if ! [[ "$pick" =~ ^[0-9]+$ ]] || [ "$pick" -lt 1 ] || [ "$pick" -gt "$total" ]; then
        echo "[ERROR] Invalid selection: $pick" >&2
        return 1
    fi
    echo "${files[$((pick - 1))]}"
}

# Shared multi-config runner: executes <cmd> -c <each_conf> [args...] across all configs found
# Usage: _ns_run_all_configs <cmd_name> <full_0_or_1> [extra_args...]
_ns_run_all_configs() {
    local cmd_name="$1"
    local full_mode="${2:-0}"
    shift 2

    _ns_ctx || return 1
    local root="$_NS_ROOT"
    local files=() tags=() vers=() times=() sizes=()
    local cf tg vr ts sz
    while IFS='|' read -r cf tg vr ts sz; do
        [ -z "$cf" ] && continue
        files+=("$cf"); tags+=("$tg"); vers+=("$vr"); times+=("$ts"); sizes+=("$sz")
    done < <(_ns_list_configs "$root")

    local total=${#files[@]}
    if [ "$total" -eq 0 ]; then
        echo " -> No NetScaler config files found under $root."
        return 1
    fi

    local mc_tmp
    mc_tmp=$(mktemp "/tmp/ns_mconf.XXXXXX")
    trap 'rm -f "$mc_tmp"; trap - INT' INT

    {
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  MULTI-CONFIG SCAN: ${cmd_name}${*:+ $*}  ($total config file(s) found)\e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        printf "  \e[90m%-4s %-12s %-22s %-32s %-7s %s\e[0m\n" "#" "TAG" "VERSION" "TIMESTAMP" "SIZE" "FILE"
        echo "  --------------------------------------------------------------------------------------"
        local i rel
        for i in "${!files[@]}"; do
            rel="${files[$i]#$root/}"
            printf "  [%2d] %-12s %-22s %-32s %-7s %s\n" "$((i + 1))" "${tags[$i]}" "${vers[$i]}" "${times[$i]}" "${sizes[$i]}" "$rel"
        done

        local seen_hashes=() seen_rels=()
        local uniq_cnt=0 ident_cnt=0 base_rel="" base_hash=""

        for i in "${!files[@]}"; do
            cf="${files[$i]}"
            rel="${cf#$root/}"
            _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 _NS_MULTI_CONF_MODE=1 "$cmd_name" -c "$cf" "$@" > "$mc_tmp" 2>&1

            # Normalize output before hashing so file paths & timestamps don't trigger false diffs
            local h
            h=$(_ns_strip_ansi < "$mc_tmp" | sed -E '/^[[:space:]]*(\[Source\]|Config Source|Generated At|Target[[:space:]]*:|Config[[:space:]]*:|Firmware Build[[:space:]]*:)/d' | cksum | awk '{print $1 ":" $2}')

            local matched_rel="" j
            for j in "${!seen_hashes[@]}"; do
                if [ "${seen_hashes[$j]}" = "$h" ]; then
                    matched_rel="${seen_rels[$j]}"
                    break
                fi
            done

            echo -e "\n\e[1;36m--------------------------------------------------------------------------------\e[0m"
            echo -e "\e[1;36m[$((i + 1))/$total] [${tags[$i]}] $rel  |  ${vers[$i]}  |  ${times[$i]}\e[0m"
            echo -e "\e[1;36m--------------------------------------------------------------------------------\e[0m"

            if [ "$i" -eq 0 ]; then
                base_rel="$rel"
                base_hash="$h"
                seen_hashes+=("$h")
                seen_rels+=("$rel")
                uniq_cnt=$((uniq_cnt + 1))
                cat "$mc_tmp"
            elif [ -n "$matched_rel" ] && [ "$full_mode" -eq 0 ]; then
                ident_cnt=$((ident_cnt + 1))
                echo -e "  \e[90m-> [IDENTICAL to $matched_rel] (no config difference for this view; use -A to force full print)\e[0m"
            else
                if [ -z "$matched_rel" ]; then
                    seen_hashes+=("$h")
                    seen_rels+=("$rel")
                    uniq_cnt=$((uniq_cnt + 1))
                else
                    ident_cnt=$((ident_cnt + 1))
                fi
                if [ "$h" != "$base_hash" ]; then
                    echo -e "  \e[1;33m-> [DIFFERS from $base_rel]\e[0m"
                else
                    echo -e "  \e[90m-> [IDENTICAL to $base_rel (printed because -A was used)]\e[0m"
                fi
                cat "$mc_tmp"
            fi
        done

        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  MULTI-CONFIG SUMMARY: Scanned $total config(s) | $uniq_cnt unique variation(s) | $ident_cnt identical\e[0m"
        echo -e "\e[1m================================================================================\e[0m\n"
    } | _nspage

    rm -f "$mc_tmp"
    trap - INT
}

# --------------------------------------------------------------------
# 11. SHARED CONSTANTS, METADATA CACHE, REDACTION & QOL (v3.6)
# --------------------------------------------------------------------

# Safe reader for shell/xenstore_info.out: strictly redacts priv, pw, svmpriv, and Priv2
_ns_xenstore_safe() {
    local xf="${1:-${_NS_ROOT:-.}/shell/xenstore_info.out}"
    [ -r "$xf" ] && [ -s "$xf" ] || return 1
    awk '
        {
            gsub(/\r/, "")
            line = $0
            eq = index(line, "=")
            if (eq > 0) {
                lhs = substr(line, 1, eq - 1)
                key = lhs
                gsub(/^[ \t]+|[ \t]+$/, "", key)
                lkey = tolower(key)
                if (lkey == "priv" || lkey == "pw" || lkey == "svmpriv" || lkey == "priv2") {
                    lead = lhs
                    sub(/[^ \t].*$/, "", lead)
                    printf "%s%s = \"<REDACTED>\"\n", lead, key
                    next
                }
            }
            print line
        }
    ' "$xf" 2>/dev/null
}

# Portable version/build parser -> BRANCH|BMAJ|BMIN|FIPS|RAW (pure FreeBSD awk)
_ns_parse_ver_build() {
    local raw="${1:-}" conf="${2:-${_NS_CONF:-}}" sc="${3:-${_NS_SHOWCMDS:-}}"
    if [ -z "$raw" ] && [ -n "$conf" ] && [ -r "$conf" ]; then
        raw=$(head -n 5 "$conf" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1)
    fi
    if [ -z "$raw" ] && [ -n "$sc" ] && [ -r "$sc" ]; then
        raw=$(grep -m 1 -iE '(NetScaler|NS[0-9]|BLX).*Build[[:space:]]+[0-9]' "$sc" 2>/dev/null)
    fi
    [ -n "$raw" ] || return 1
    printf '%s\n' "$raw" | awk '
        {
            gsub(/\r|^#[ \t]*/, "")
            s = $0; low = tolower(s)
            fips = (low ~ /fips/) ? 1 : 0
            br = ""; bmaj = 0; bmin = 0
            if (match(s, /(NS|BLX)[ \t-]*[0-9]+\.[0-9]+/)) {
                t = substr(s, RSTART, RLENGTH)
                sub(/^(NS|BLX)[ \t-]*/, "", t)
                br = t
            }
            if (match(low, /build[ \t:]+[0-9]+\.[0-9]+/)) {
                b = substr(s, RSTART, RLENGTH)
                sub(/^[Bb][Uu][Ii][Ll][Dd][ \t:]+/, "", b)
                split(b, bp, ".")
                bmaj = bp[1] + 0
                bmin = bp[2] + 0
            }
            if (br != "") printf "%s|%d|%d|%d|%s\n", br, bmaj, bmin, fips, s
        }
    '
}
_NS_AWK_PARSE_TOKENS='function parse_tokens(line, out,    n, len, i, ch, inq, tok) { n=0; tok=""; inq=0; len=length(line); for (i=1; i<=len; i++) { ch=substr(line,i,1); if (ch=="\"") { inq=!inq; continue } if (!inq && (ch==" " || ch=="\t")) { if (tok!="") { n++; out[n]=tok; tok="" } } else { tok=tok ch } } if (tok!="") { n++; out[n]=tok } return n }'
_NS_MPS_NOISE_RE='\[Debug\]|"errorcode":[[:space:]]*0|"severity":[[:space:]]*"NONE"|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|error_code:[[:space:]]*0|failed condition check|servererrorpage\.aspx'
_NS_IPMI_CRIT_RE='\|[[:space:]]*(cr|nc|nr|lcr|ucr|lnr|unr|critical|non-recoverable|degraded|fault|failed)[[:space:]]*(\||$)'
_NS_TLS_WEAK_RE='-(ssl3|tls1|tls11)[[:space:]]+ENABLED'

_ns_time_compare() {
    local tc="$1" ts="$2"
    awk -v tc="$tc" -v ts="$ts" '
        function to_ord(s,    m, mon, n, a, hms, yr) {
            mon["jan"]="01"; mon["feb"]="02"; mon["mar"]="03"; mon["apr"]="04"
            mon["may"]="05"; mon["jun"]="06"; mon["jul"]="07"; mon["aug"]="08"
            mon["sep"]="09"; mon["oct"]="10"; mon["nov"]="11"; mon["dec"]="12"
            sub(/^[A-Za-z]+[ ]+/, "", s)
            n = split(s, a, /[ ]+/)
            if (n >= 4 && (tolower(a[1]) in mon)) {
                m = mon[tolower(a[1])]
                split(a[3], hms, ":")
                yr = (a[n] ~ /^[0-9][0-9][0-9][0-9]$/) ? a[n]+0 : a[4]+0
                return sprintf("%04d%s%02d%02d%02d%02d", yr, m, a[2]+0, hms[1]+0, hms[2]+0, hms[3]+0)
            }
            return ""
        }
        BEGIN {
            if (tc == ts) { print "saved"; exit }
            oc = to_ord(tc); os = to_ord(ts)
            if (oc != "" && os != "") {
                if (os >= oc) print "saved"; else print "unsaved"
            } else {
                print "unsaved"
            }
        }
    '
}

_ns_write_atomic() {
    local dest="$1" src_tmp="$2"
    [ -f "$src_tmp" ] || return 1
    if mv -f "$src_tmp" "$dest" 2>/dev/null; then
        return 0
    fi
    cp "$src_tmp" "$dest" 2>/dev/null && rm -f "$src_tmp" 2>/dev/null
}

_ns_bundle_meta() {
    local root="${1:-$_NS_ROOT}" btype="${2:-$_NS_TYPE}"
    _NS_META_BUILD="Unknown"
    _NS_META_NSIP="Unknown"
    _NS_META_TIME="Unknown"
    _NS_META_AGE_DAYS=""
    _NS_META_AGE_TAG=""
    _NS_META_COV="FULL"
    _NS_META_COV_MISS=""

    [ -n "$root" ] || return 1
    _NS_META_TIME=$(_ns_get_tz "$root")

    if [ -n "${_NS_CONF:-}" ] && [ -r "$_NS_CONF" ]; then
        _NS_META_BUILD=$(head -n 5 "$_NS_CONF" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r' | xargs)
        _NS_META_NSIP=$(awk '/^set ns config / { for(i=1;i<=NF;i++) if($i=="-IPAddress") { print $(i+1); exit } }' "$_NS_CONF" 2>/dev/null)
    elif [ -r "$root/mps/version.conf" ]; then
        _NS_META_BUILD=$(head -n 1 "$root/mps/version.conf" 2>/dev/null | tr -d '\r' | xargs)
    elif [ -n "${_NS_SVM_ROOT:-}" ] && [ -r "$_NS_SVM_ROOT/mps/version.conf" ]; then
        _NS_META_BUILD=$(head -n 1 "$_NS_SVM_ROOT/mps/version.conf" 2>/dev/null | tr -d '\r' | xargs)
    fi
    [ -z "$_NS_META_BUILD" ] && _NS_META_BUILD="Unknown"
    [ -z "$_NS_META_NSIP" ] && _NS_META_NSIP=$(basename "$root" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
    [ -z "$_NS_META_NSIP" ] && _NS_META_NSIP="Unknown"

    local d_str=""
    d_str=$(echo "$_NS_META_TIME" | grep -oE '[A-Z][a-z]{2}[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}:[0-9]{2}[[:space:]]+([A-Z]+[[:space:]]+)?[0-9]{4}' | head -n 1)
    if [ -n "$d_str" ]; then
        local b_ep="" n_ep=""
        case "$(uname -s 2>/dev/null)" in
            FreeBSD|Darwin|OpenBSD|NetBSD)
                local d_notz
                d_notz=$(echo "$d_str" | sed -E 's/[[:space:]]+[A-Z]{2,5}[[:space:]]+([0-9]{4})$/ \1/')
                b_ep=$(date -j -f '%b %e %H:%M:%S %Z %Y' "$d_str" +%s 2>/dev/null || date -j -f '%b %e %H:%M:%S %Y' "$d_notz" +%s 2>/dev/null)
                ;;
            *)
                b_ep=$(date -d "$d_str" +%s 2>/dev/null)
                ;;
        esac
        n_ep=$(date +%s 2>/dev/null || echo 0)
        if [ -n "$b_ep" ] && [ "$b_ep" -gt 0 ] && [ "$n_ep" -gt "$b_ep" ]; then
            _NS_META_AGE_DAYS=$(( (n_ep - b_ep) / 86400 ))
            if [ "$_NS_META_AGE_DAYS" -gt 14 ]; then
                _NS_META_AGE_TAG=" [STALE: ${_NS_META_AGE_DAYS}d old]"
            else
                _NS_META_AGE_TAG=" (${_NS_META_AGE_DAYS}d old)"
            fi
        fi
    fi

    local miss=()
    if [ "$btype" = "ADC" ] || [ "$btype" = "BLX" ]; then
        { [ -z "${_NS_CONF:-}" ] || [ ! -r "$_NS_CONF" ]; } && miss+=("ns.conf")
        { [ -z "${_NS_SHOWCMDS:-}" ] || [ ! -r "$_NS_SHOWCMDS" ]; } && miss+=("showcmds.txt")
        [ ! -d "$root/var/log" ] && miss+=("var/log")
    elif [ "$btype" = "ADM" ] || [ "$btype" = "ADM_AGENT" ]; then
        [ ! -d "$root/var/mps/log" ] && miss+=("var/mps/log")
    elif [ "$btype" = "SDX" ]; then
        [ -z "${_NS_SVM_ROOT:-}" ] && miss+=("Management_Service_*")
        [ -z "${_NS_DOM0_ROOT:-}" ] && miss+=("Dom0 bug-report-*")
    elif [ "$btype" = "BACKUP_FULL" ]; then
        [ ! -d "$root/nsconfig/ssl" ] && miss+=("nsconfig/ssl")
        [ -z "${_NS_CONF:-}" ] && miss+=("ns.conf")
    elif [ "$btype" = "BACKUP_BASIC" ] || [ "$btype" = "NSCONF" ]; then
        [ -z "${_NS_CONF:-}" ] && miss+=("ns.conf")
    fi

    if [ ${#miss[@]} -gt 0 ]; then
        _NS_META_COV="PARTIAL"
        _NS_META_COV_MISS=$(printf '%s, ' "${miss[@]}" | sed 's/, $//')
    else
        _NS_META_COV="FULL"
        _NS_META_COV_MISS=""
    fi
}

_ns_report_header() {
    local purpose="$1" mode_lbl="${2:-STANDARD}"
    local bname node_lbl cnum
    bname=$(basename "${_NS_ROOT:-$PWD}")
    node_lbl="${_NS_NODE_DIR##*/}"
    [ -z "$node_lbl" ] && node_lbl="$bname"
    cnum="${_NS_CASE_NUM:-N/A}"
    _ns_bundle_meta "${_NS_ROOT:-$PWD}" "${_NS_TYPE:-UNKNOWN}"
    local cov_str="$_NS_META_COV"
    [ -n "$_NS_META_COV_MISS" ] && cov_str="PARTIAL (missing: $_NS_META_COV_MISS)"

    echo "================================================================================"
    echo "  FILE PURPOSE : $purpose"
    echo "  CASE / NODE  : Case $cnum  |  $node_lbl  [${_NS_TYPE:-UNKNOWN}]"
    echo "  BUNDLE NAME  : $bname"
    echo "  BUNDLE PATH  : ${_NS_ROOT:-$PWD}"
    echo "  FIRMWARE     : $_NS_META_BUILD  |  NSIP: $_NS_META_NSIP"
    echo "  BUNDLE TIME  : ${_NS_META_TIME}${_NS_META_AGE_TAG}"
    echo "  REPORT BUILT : $(date '+%Y-%m-%d %H:%M:%S %Z')  |  Mode: $mode_lbl"
    echo "  COVERAGE     : $cov_str"
    echo "================================================================================"
}

nsredact() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsredact" || return 1; fi
    case "${1:-}" in
        -h|--help|"")
            echo "Usage: nsredact <input_file> [output_file]"
            echo ""
            echo "What it does (100% read-only on input):"
            echo "  Masks IPv4/IPv6 addresses (stateful <IP_1>, <IP_2> so flow topology stays"
            echo "  readable), passwords, secrets, LDAP bindpw, SNMP community strings, and JWT"
            echo "  tokens into a share-safe copy under /tmp (or output_file)."
            echo "  Refuses to overwrite input or write inside active customer bundle folders."
            return 0
            ;;
    esac
    local inp="$1" out="${2:-}"
    [ -r "$inp" ] || { echo "[ERROR] Cannot read input file: $inp"; return 1; }
    if [ -z "$out" ]; then
        local bn
        bn=$(basename "$inp")
        out="/tmp/ns_redacted_${bn}.$(date +%H%M%S)"
    fi
    if [ "$out" -ef "$inp" ]; then
        echo "[ERROR] Output path cannot overwrite the input file."; return 1
    fi
    local out_dir_abs=""
    out_dir_abs=$(cd "$(dirname "$out")" 2>/dev/null && pwd) || { echo "[ERROR] Output directory does not exist: $(dirname "$out")"; return 1; }
    if [ -n "${_NS_ROOT:-}" ] && [ -d "$_NS_ROOT" ]; then
        case "$out_dir_abs/" in
            "$_NS_ROOT/"*) echo "[ERROR] Refusing to write redacted file inside customer bundle ($_NS_ROOT). Use /tmp."; return 1 ;;
        esac
    fi
    local tmp_red
    tmp_red=$(mktemp "/tmp/ns_red.XXXXXX") || return 1
    awk '
        BEGIN { ip_n=0 }
        {
            gsub(/\r/, "")
            s = $0
            eq = index(s, "=")
            if (eq > 0) {
                lhs = substr(s, 1, eq - 1)
                k = lhs; gsub(/^[ \t]+|[ \t]+$/, "", k); lk = tolower(k)
                if (lk == "priv" || lk == "pw" || lk == "svmpriv" || lk == "priv2") {
                    lead = lhs; sub(/[^ \t].*$/, "", lead)
                    print lead k " = \"<REDACTED>\""
                    next
                }
            }
            out_s = ""
            rem = s
            while (match(rem, /-(password|passwd|passcrypt|bindpw|binddnPassword|passphrase|secret|tacacsSecret|kcdPassword|communityName|clientSecret|authKey|sharedSecret|encKey|privateKey|radKey|ldapBindDnPassword)[ \t]+("[^"]*"|[^ \t]+)/)) {
                pre = substr(rem, 1, RSTART - 1)
                mstr = substr(rem, RSTART, RLENGTH)
                rem = substr(rem, RSTART + RLENGTH)
                flag = mstr
                sub(/[ \t]+.*$/, "", flag)
                out_s = out_s pre flag " <REDACTED>"
            }
            s = out_s rem
            gsub(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/, "<JWT_REDACTED>", s)
            gsub(/NSC_[A-Za-z0-9._-]+/, "NSC_<REDACTED>", s)
            while (match(s, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
                ip = substr(s, RSTART, RLENGTH)
                if (!(ip in ip_map)) { ip_n++; ip_map[ip] = "IP_" ip_n }
                s = substr(s, 1, RSTART-1) "<" ip_map[ip] ">" substr(s, RSTART+RLENGTH)
            }
            gsub(/[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F:]+/, "<IPV6_REDACTED>", s)
            print s
        }
    ' "$inp" > "$tmp_red" 2>/dev/null
    _ns_write_atomic "$out" "$tmp_red" || { rm -f "$tmp_red"; return 1; }
    echo -e "\e[32m[OK] Redacted copy saved to: $out\e[0m"
}

nsunpack() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsunpack" || return 1; fi
    case "${1:-}" in
        -h|--help|"")
            echo "Usage: nsunpack <archive.{tgz,tar.gz,tar.bz2,tar.xz,tar,zip}> [dest_dir]"
            echo ""
            echo "What it does:"
            echo "  Inspects archive entries FIRST (rejects '..' traversal and leading '/'),"
            echo "  then extracts cleanly into dest_dir (or sibling folder). Original untouched."
            return 0
            ;;
    esac
    local arc="$1" dest="${2:-}"
    [ -r "$arc" ] || { echo "[ERROR] Cannot read archive: $arc"; return 1; }
    if [ -z "$dest" ]; then
        local stem
        stem=$(basename "$arc")
        stem="${stem%.tar.gz}"; stem="${stem%.tgz}"; stem="${stem%.tar.bz2}"; stem="${stem%.tar.xz}"; stem="${stem%.tar}"; stem="${stem%.zip}"
        dest="$(dirname "$arc")/${stem}"
    fi
    local bad_entries=""
    case "$arc" in
        *.zip|*.ZIP)
            if _have unzip; then
                bad_entries=$(unzip -Z1 "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5)
            else
                bad_entries=$(tar -tf "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5)
            fi
            [ -n "$bad_entries" ] && { echo "[ABORT] Unsafe path(s) in archive: $bad_entries"; return 1; }
            mkdir -p "$dest" || return 1
            { unzip -qo -d "$dest" "$arc" 2>/dev/null || tar -xf "$arc" -C "$dest"; } || { echo "[ERROR] Extraction failed."; return 1; }
            ;;
        *.tgz|*.tar.gz|*.tar.bz2|*.tar.xz|*.tar)
            bad_entries=$(tar -tf "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5)
            [ -n "$bad_entries" ] && { echo "[ABORT] Unsafe path(s) in archive: $bad_entries"; return 1; }
            mkdir -p "$dest" || return 1
            tar -xf "$arc" -C "$dest" || { echo "[ERROR] Extraction failed."; return 1; }
            ;;
        *)
            echo "[ERROR] Unsupported archive extension: $arc"; return 1 ;;
    esac
    echo -e "\e[32m[OK] Safely extracted $(basename "$arc") -> $dest\e[0m"
}

_ns_topic_complete() {
    local cur="${COMP_WORDS[COMP_CWORD]}" cmd="${COMP_WORDS[0]}"
    COMPREPLY=()
    case "$cmd" in
        nsusage)  COMPREPLY=($(compgen -W "workflow triage adc mps logs pcap admin all -h" -- "$cur")) ;;
        lcsh)     COMPREPLY=($(compgen -W "ports base gw pipes scripts trace qol hw all -h" -- "$cur")) ;;
        nsaccess) COMPREPLY=($(compgen -W "allow rm open close status log -h" -- "$cur")) ;;
        nsclean)  COMPREPLY=($(compgen -W "-f --force --prune-logs -h" -- "$cur")) ;;
        nsreset)  COMPREPLY=($(compgen -W "-p --pcap -l --list -h" -- "$cur")) ;;
        nsperf)   COMPREPLY=($(compgen -W "--grafana -g -f -hc -h" -- "$cur")) ;;
        nsfp)     COMPREPLY=($(compgen -W "--scorecard -h" -- "$cur")) ;;
        nsaudit)
            if [ "${COMP_WORDS[COMP_CWORD-1]}" = "-p" ] && [ -n "${_NS_ROOT:-}" ] && [ -d "$_NS_ROOT/nsconfig/partitions" ]; then
                local parts
                parts=$(ls -1 "$_NS_ROOT/nsconfig/partitions" 2>/dev/null | tr '\n' ' ')
                COMPREPLY=($(compgen -W "$parts" -- "$cur"))
            else
                COMPREPLY=($(compgen -W "-a -A -c -C -p --upgrade --bindings --aaa --backup -h" -- "$cur"))
            fi ;;
    esac
}
complete -F _ns_topic_complete nsusage lcsh nsaccess nsclean nsaudit nsreset nsperf nsfp 2>/dev/null
