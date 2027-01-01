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

_ns_zcat() {
    if [ $# -eq 0 ]; then return 0; fi
    local has_alt=0 f
    for f in "$@"; do
        case "$f" in
            *.bz2|*.BZ2|*.xz|*.XZ) has_alt=1; break ;;
        esac
    done
    if [ "$has_alt" -eq 0 ]; then
        LC_ALL=C zcat -f "$@" 2>/dev/null
        return $?
    fi
    for f in "$@"; do
        [ -r "$f" ] || continue
        case "$f" in
            *.bz2|*.BZ2)
                if command -v bzcat >/dev/null 2>&1; then
                    LC_ALL=C bzcat "$f" 2>/dev/null
                elif command -v bzip2 >/dev/null 2>&1; then
                    LC_ALL=C bzip2 -dc "$f" 2>/dev/null
                else
                    LC_ALL=C zcat -f "$f" 2>/dev/null
                fi
                ;;
            *.xz|*.XZ)
                if command -v xzcat >/dev/null 2>&1; then
                    LC_ALL=C xzcat "$f" 2>/dev/null
                elif command -v xz >/dev/null 2>&1; then
                    LC_ALL=C xz -dc "$f" 2>/dev/null
                else
                    LC_ALL=C zcat -f "$f" 2>/dev/null
                fi
                ;;
            *)
                LC_ALL=C zcat -f "$f" 2>/dev/null
                ;;
        esac
    done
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
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "alert" || return 1; fi
    case "${1:-}" in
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

    # 1. SDX (Checked FIRST; strictly requires extracted DIRECTORIES/files -- never compressed .tar.gz!)
    local is_case_num=0
    [[ "$dbase" =~ ^[0-9]{6,12}$ ]] && is_case_num=1
    if [ "$is_case_num" -eq 0 ]; then
        if [ -f "$d/var/mps/log/initsvm.log" ] || [ -f "$d/var/mps/log/installsvm.log" ] || [ -f "$d/var/mps/mpsdb/xen.csv" ] || [ -f "$d/etc/sdx-inventory" ] || [ -f "$d/etc/xensource-inventory" ]; then
            echo "SDX"
            return 0
        fi
        if [ -d "$d/SDX" ]; then
            local sdx_svm_n=0
            sdx_svm_n=$(find "$d/SDX" -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | wc -l | tr -d ' ')
            if [ "${sdx_svm_n:-0}" -eq 1 ]; then
                echo "SDX"
                return 0
            elif [ "${sdx_svm_n:-0}" -ge 2 ]; then
                echo ""
                return 0
            fi
        fi
        local dir_svm_n=0
        dir_svm_n=$(find "$d" -maxdepth 1 -type d -name "Management_Service_*" 2>/dev/null | wc -l | tr -d ' ')
        if [ "${dir_svm_n:-0}" -eq 1 ] && ! _ns_has_glob "$d/collector_*" && ! _ns_has_glob "$d/*.mps" && ! _ns_has_glob "$d/NetScaler_*" && ! _ns_has_glob "$d/*.conf" && ! _ns_has_glob "$d/*[bB]ackup*"; then
            echo "SDX"
            return 0
        elif [ "${dir_svm_n:-0}" -ge 2 ]; then
            echo ""
            return 0
        fi
        local dir_dom0_n=0 sdx_dom0_n=0
        dir_dom0_n=$(find "$d" -maxdepth 1 -type d -name "bug-report-*" 2>/dev/null | wc -l | tr -d ' ')
        [ -d "$d/SDX" ] && sdx_dom0_n=$(find "$d/SDX" -maxdepth 1 -type d -name "bug-report-*" 2>/dev/null | wc -l | tr -d ' ')
        if [ $((dir_dom0_n + sdx_dom0_n)) -eq 1 ] && ! _ns_has_glob "$d/collector_*" && ! _ns_has_glob "$d/*.mps" && ! _ns_has_glob "$d/NetScaler_*" && ! _ns_has_glob "$d/*.conf" && ! _ns_has_glob "$d/*[bB]ackup*"; then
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
            if [ "$t" = "SDX" ] && [ -d "$d/SDX" ]; then
                local vpx_d vpx_t
                while IFS= read -r vpx_d; do
                    [ -z "$vpx_d" ] && continue
                    vpx_t=$(_ns_detect_type "$vpx_d")
                    if [ "$vpx_t" = "ADC" ] || [ "$vpx_t" = "BLX" ]; then
                        found_roots+=("$vpx_d")
                        printf '%s|%s\n' "$vpx_t" "$vpx_d"
                    fi
                done < <(find "$d/SDX" -mindepth 1 -maxdepth 1 -type d -name "collector_*" 2>/dev/null | sort)
            fi
        elif [ "${d##*/}" = "SDX" ]; then
            local s_svm s_svm_any=0 s_br s_vpx s_vt
            while IFS= read -r s_svm; do
                [ -z "$s_svm" ] && continue
                s_svm_any=1
                found_roots+=("$s_svm")
                printf 'SDX|%s\n' "$s_svm"
            done < <(find "$d" -mindepth 1 -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | sort)
            if [ "$s_svm_any" -eq 1 ]; then
                while IFS= read -r s_br; do
                    [ -z "$s_br" ] && continue
                    found_roots+=("$s_br")
                done < <(find "$d" -mindepth 1 -maxdepth 2 -type d -name "bug-report-*" 2>/dev/null | sort)
                while IFS= read -r s_vpx; do
                    [ -z "$s_vpx" ] && continue
                    s_vt=$(_ns_detect_type "$s_vpx")
                    if [ "$s_vt" = "ADC" ] || [ "$s_vt" = "BLX" ]; then
                        found_roots+=("$s_vpx")
                        printf '%s|%s\n' "$s_vt" "$s_vpx"
                    fi
                done < <(find "$d" -mindepth 1 -maxdepth 1 -type d -name "collector_*" 2>/dev/null | sort)
            fi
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

        _NS_SVM_ROOT=$(find "$_NS_ROOT" -maxdepth 3 -type d -name "Management_Service_*" 2>/dev/null | sort | head -n 1)
        if [ -z "$_NS_SVM_ROOT" ] && { [ -f "$_NS_ROOT/var/mps/log/initsvm.log" ] || [ -f "$_NS_ROOT/var/mps/mpsdb/xen.csv" ]; }; then
            _NS_SVM_ROOT="$_NS_ROOT"
        fi
        _NS_DOM0_ROOT=$(find "$_NS_ROOT" -maxdepth 3 -type d -name "bug-report-*" 2>/dev/null | sort | head -n 1)
        if [ -z "$_NS_DOM0_ROOT" ] && { [ -f "$_NS_ROOT/etc/sdx-inventory" ] || [ -f "$_NS_ROOT/etc/xensource-inventory" ]; }; then
            _NS_DOM0_ROOT="$_NS_ROOT"
        fi
        if [ -z "$_NS_DOM0_ROOT" ] && [[ "${_NS_ROOT##*/}" == Management_Service_* ]]; then
            local sdx_par
            sdx_par=$(dirname "$_NS_ROOT")
            [ "${sdx_par##*/}" = "SDX" ] && [ -d "$(dirname "$sdx_par")/SDX" ] && sdx_par="$(dirname "$sdx_par")"
            local br_list
            br_list=$(find "$sdx_par" -maxdepth 2 -type d -name "bug-report-*" 2>/dev/null | sort)
            if [ -n "$br_list" ]; then
                _NS_DOM0_ROOT=$(echo "$br_list" | awk -v svm="${_NS_ROOT##*/}" '
                    function mon_num(m,    mm) {
                        mm["jan"]="01"; mm["feb"]="02"; mm["mar"]="03"; mm["apr"]="04"
                        mm["may"]="05"; mm["jun"]="06"; mm["jul"]="07"; mm["aug"]="08"
                        mm["sep"]="09"; mm["oct"]="10"; mm["nov"]="11"; mm["dec"]="12"
                        return mm[tolower(m)]
                    }
                    function sec_of_day(hhmmss,    h, m, s) {
                        h = substr(hhmmss, 1, 2) + 0; m = substr(hhmmss, 3, 2) + 0; s = substr(hhmmss, 5, 2) + 0
                        return h*3600 + m*60 + s
                    }
                    BEGIN {
                        svm_d = ""; svm_t = -1; best = ""; best_diff = 999999999
                        if (match(svm, /[0-9][0-9]?[A-Za-z][A-Za-z][A-Za-z][0-9][0-9][0-9][0-9]_[0-9][0-9]_[0-9][0-9]_[0-9][0-9]/)) {
                            tok = substr(svm, RSTART, RLENGTH)
                            split(tok, a, "_")
                            dstr = a[1]
                            if (match(dstr, /[A-Za-z][A-Za-z][A-Za-z]/)) {
                                dd = sprintf("%02d", substr(dstr, 1, RSTART-1) + 0)
                                mo = mon_num(substr(dstr, RSTART, 3))
                                yy = substr(dstr, RSTART+3, 4)
                                svm_d = yy mo dd
                                svm_t = (a[2]+0)*3600 + (a[3]+0)*60 + (a[4]+0)
                            }
                        }
                    }
                    {
                        cand = $0
                        if (svm_d == "") { if (best == "") best = cand; next }
                        bn = cand; sub(/^.*\//, "", bn)
                        if (match(bn, /bug-report-[0-9]+/)) {
                            ts = substr(bn, RSTART + 11, RLENGTH - 11)
                            if (length(ts) >= 14 && substr(ts, 1, 8) == svm_d) {
                                diff = sec_of_day(substr(ts, 9, 6)) - svm_t
                                if (diff < 0) diff = -diff
                                if (diff < best_diff) { best_diff = diff; best = cand }
                            }
                        }
                    }
                    END { if (best != "") print best }
                ')
            fi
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
                "$_NS_ROOT/"*)
                    if [ "$_NS_TYPE" = "SDX" ] && [[ "$PWD/" == *"/collector_"*"/"* ]]; then
                        :
                    else
                        return 0
                    fi
                    ;;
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
                _ns_tty "    Run 'nsunpack' (or 'nsunpack -a') to extract safely."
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

    local abbr_sfx=""
    [[ "$label_src" == collector_abbr_* ]] && abbr_sfx="-abbr"
    local node_tag="${role}-${ip_tok}-${dt_tok}${tail_sfx}${abbr_sfx}"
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
    case "${1:-}" in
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
# 4B. UNIVERSAL PICKER PARSER, SNAPSHOT/ABBR CLASSIFIER & QUICK NODE JUMPER
# --------------------------------------------------------------------
_ns_classify_items() {
    local mode="$1"; shift
    _NS_CLS_BADGE=()
    _NS_CLS_KEEP_L=()
    local items=("$@")
    local n=${#items[@]}
    if [ "$n" -eq 0 ]; then return 0; fi

    local parsed
    parsed=$(printf '%s\n' "${items[@]}" | awk -F'|' -v mode="$mode" '
        function mon_num(m,    mm) {
            mm["jan"]="01"; mm["feb"]="02"; mm["mar"]="03"; mm["apr"]="04"
            mm["may"]="05"; mm["jun"]="06"; mm["jul"]="07"; mm["aug"]="08"
            mm["sep"]="09"; mm["oct"]="10"; mm["nov"]="11"; mm["dec"]="12"
            return mm[tolower(m)]
        }
        function extract_ts(s,    tok, a, dstr, dd, mo, yy, hh, mi, ss) {
            if (match(s, /[0-9][0-9]?[A-Za-z][A-Za-z][A-Za-z][0-9][0-9][0-9][0-9](_[0-9][0-9]_[0-9][0-9](_[0-9][0-9])?)?/)) {
                tok = substr(s, RSTART, RLENGTH)
                split(tok, a, "_")
                dstr = a[1]
                if (match(dstr, /[A-Za-z][A-Za-z][A-Za-z]/)) {
                    dd = sprintf("%02d", substr(dstr, 1, RSTART-1) + 0)
                    mo = mon_num(substr(dstr, RSTART, 3))
                    yy = substr(dstr, RSTART+3, 4)
                    hh = (a[2] != "" ? sprintf("%02d", a[2]+0) : "00")
                    mi = (a[3] != "" ? sprintf("%02d", a[3]+0) : "00")
                    ss = (a[4] != "" ? sprintf("%02d", a[4]+0) : "00")
                    return yy mo dd hh mi ss
                }
            }
            if (match(s, /20[0-9][0-9][0-1][0-9][0-3][0-9](_?[0-9][0-9][0-9][0-9]([0-9][0-9])?)?/)) {
                tok = substr(s, RSTART, RLENGTH)
                gsub(/_/, "", tok)
                while (length(tok) < 14) tok = tok "0"
                return substr(tok, 1, 14)
            }
            return ""
        }
        function extract_ip(s) {
            if (match(s, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
                return substr(s, RSTART, RLENGTH)
            }
            return ""
        }
        {
            tp[NR] = $1
            pt[NR] = $2
            conf_ip = $3
            bn = $2; sub(/^.*\//, "", bn)
            bname[NR] = bn
            ip = (conf_ip != "" ? conf_ip : extract_ip(bn))
            if (ip == "") ip = extract_ip($2)
            ips[NR] = ip
            ts[NR] = extract_ts(bn)
            if (ts[NR] == "") ts[NR] = extract_ts($2)
            is_abbr[NR] = (bn ~ /^collector_abbr_/ || bn ~ /-abbr$/ ? 1 : 0)

            grp = tp[NR] ":" ip ":" (is_abbr[NR] ? "ABBR" : "FULL")
            grp_key[NR] = grp
            if (ip != "" && !is_abbr[NR] && (tp[NR] == "ADC" || tp[NR] == "BLX")) {
                has_full_adc[ip] = 1
            }
            if (ip != "" && ts[NR] != "") {
                if (!(grp in max_ts) || ts[NR] > max_ts[grp]) {
                    max_ts[grp] = ts[NR]
                }
            }
        }
        END {
            for (i = 1; i <= NR; i++) {
                badge = ""
                keep = 1
                ip = ips[i]
                grp = grp_key[i]
                if (is_abbr[i]) {
                    if (ip != "" && (ip in has_full_adc)) {
                        badge = "[ABBR-DUP of " ip "]"
                        keep = 0
                    } else {
                        badge = "[ADC-ABBR]"
                    }
                }
                if (ip != "" && ts[i] != "" && (grp in max_ts) && ts[i] < max_ts[grp]) {
                    badge = (badge != "" ? badge " [OLDER SNAPSHOT]" : "[OLDER SNAPSHOT]")
                    keep = 0
                }
                printf "%d|%s\n", keep, badge
            }
        }
    ')

    local k b
    while IFS='|' read -r k b; do
        [ -z "$k" ] && continue
        _NS_CLS_KEEP_L+=("$k")
        _NS_CLS_BADGE+=("$b")
    done <<< "$parsed"
}

_ns_parse_pick() {
    local pick_str="$1" total="$2" keep_l_csv="${3:-}" keep_n_csv="${4:-}"
    if [ -z "$pick_str" ] || [ "${total:-0}" -le 0 ]; then return 0; fi

    pick_str="${pick_str//,/ }"

    local inc=() exc=() i
    for ((i=0; i<total; i++)); do inc[$i]=0; exc[$i]=0; done

    local l_arr=() n_arr=()
    IFS=',' read -r -a l_arr <<< "$keep_l_csv"
    IFS=',' read -r -a n_arr <<< "$keep_n_csv"

    local tok a b k
    for tok in $pick_str; do
        case "$tok" in
            a|A|all|ALL)
                for ((i=0; i<total; i++)); do inc[$i]=1; done
                ;;
            l|L|latest|LATEST)
                for ((i=0; i<total; i++)); do
                    if [ "${l_arr[$i]:-1}" = "1" ]; then inc[$i]=1; fi
                done
                ;;
            n|N|new|NEW|pending|PENDING)
                if [ -n "$keep_n_csv" ]; then
                    for ((i=0; i<total; i++)); do
                        if [ "${n_arr[$i]:-1}" = "1" ]; then inc[$i]=1; fi
                    done
                else
                    for ((i=0; i<total; i++)); do inc[$i]=1; done
                fi
                ;;
            -[0-9]*-[0-9]*)
                local rng="${tok#-}"
                a="${rng%%-*}"; b="${rng#*-}"
                if [[ "$a" =~ ^[0-9]+$ ]] && [[ "$b" =~ ^[0-9]+$ ]]; then
                    if [ "$a" -gt "$b" ]; then local tmp="$a"; a="$b"; b="$tmp"; fi
                    for ((k=a; k<=b; k++)); do
                        if [ "$k" -ge 1 ] && [ "$k" -le "$total" ]; then exc[$((k-1))]=1; fi
                    done
                else
                    echo "[WARN] Ignoring invalid exclusion range: $tok" >&2
                fi
                ;;
            -[0-9]*)
                k="${tok#-}"
                if [[ "$k" =~ ^[0-9]+$ ]] && [ "$k" -ge 1 ] && [ "$k" -le "$total" ]; then
                    exc[$((k-1))]=1
                else
                    echo "[WARN] Ignoring invalid exclusion token: $tok" >&2
                fi
                ;;
            [0-9]*-[0-9]*)
                a="${tok%%-*}"; b="${tok#*-}"
                if [[ "$a" =~ ^[0-9]+$ ]] && [[ "$b" =~ ^[0-9]+$ ]]; then
                    if [ "$a" -gt "$b" ]; then local tmp="$a"; a="$b"; b="$tmp"; fi
                    for ((k=a; k<=b; k++)); do
                        if [ "$k" -ge 1 ] && [ "$k" -le "$total" ]; then inc[$((k-1))]=1; fi
                    done
                else
                    echo "[WARN] Ignoring invalid range: $tok" >&2
                fi
                ;;
            [0-9]*)
                if [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "$total" ]; then
                    inc[$((tok-1))]=1
                else
                    echo "[WARN] Ignoring out-of-range selection: $tok" >&2
                fi
                ;;
            *)
                echo "[WARN] Ignoring unrecognized token: $tok" >&2
                ;;
        esac
    done

    local any_inc=0 any_exc=0
    for ((i=0; i<total; i++)); do
        [ "${inc[$i]}" -eq 1 ] && any_inc=1
        [ "${exc[$i]}" -eq 1 ] && any_exc=1
    done
    if [ "$any_inc" -eq 0 ] && [ "$any_exc" -eq 1 ]; then
        for ((i=0; i<total; i++)); do inc[$i]=1; done
    fi

    for ((i=0; i<total; i++)); do
        if [ "${inc[$i]}" -eq 1 ] && [ "${exc[$i]}" -eq 0 ]; then
            printf '%d\n' "$i"
        fi
    done
}

alias nsjump='nsnode'

nsnode() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsnode" || return 1; fi
    case "${1:-}" in
        -h|--help)
            echo "Usage: nsnode [number | R | T | C]"
            echo "Alias: nsjump"
            echo ""
            echo "What it does (Quick Case & Deep-SDX Node Jumper):"
            echo "  Finds the enclosing case root from anywhere deep inside logs/SDX folders,"
            echo "  lists all extracted bundles (plus SDX SVM & Dom0 sub-roots, <CASE>_triage/,"
            echo "  and consolidated/), and jumps (cd) straight to your choice."
            echo ""
            echo "Shortcuts:"
            echo "  nsnode          -> Open interactive numbered jumper menu"
            echo "  nsnode <N>      -> Jump directly to target #N without opening menu"
            echo "  nsnode R        -> Jump to case root (/upload/ftp/<case>)"
            echo "  nsnode T        -> Jump to <CASE>_triage/ output folder"
            echo "  nsnode C        -> Jump to <CASE>_triage/consolidated/ folder"
            return 0
            ;;
    esac

    local case_root="" cur="$PWD"
    while [ -n "$cur" ] && [ "$cur" != "/" ]; do
        local seg="${cur##*/}"
        if [[ "$seg" =~ ^[0-9]{6,12}$ ]]; then
            case_root="$cur"
            break
        fi
        cur=$(dirname "$cur")
    done
    if [ -z "$case_root" ]; then
        local chk="$PWD"
        while [ -n "$chk" ] && [ "$chk" != "/" ]; do
            if [ -n "$(_ns_detect_type "$chk")" ]; then
                case_root=$(dirname "$chk")
                break
            fi
            chk=$(dirname "$chk")
        done
    fi
    [ -z "$case_root" ] && case_root="$PWD"

    local cnum="${case_root##*/}"
    local triage_d="$case_root/${cnum}_triage"
    local cons_d="$triage_d/consolidated"

    case "${1:-}" in
        r|R|root)
            cd "$case_root" && _ns_ctx 1 >/dev/null 2>&1 || true
            echo -e "\e[32m[JUMP]\e[0m Case Root -> $PWD"
            return 0
            ;;
        t|T|triage)
            if [ -d "$triage_d" ]; then
                cd "$triage_d" && echo -e "\e[32m[JUMP]\e[0m Triage Folder -> $PWD"
                return 0
            else
                echo "[!] Triage folder not created yet: $triage_d"; return 1
            fi
            ;;
        c|C|cons|consolidated)
            if [ -d "$cons_d" ]; then
                cd "$cons_d" && echo -e "\e[32m[JUMP]\e[0m Consolidated Folder -> $PWD"
                return 0
            else
                echo "[!] Consolidated folder not created yet: $cons_d (run 'nsmerge' first)"; return 1
            fi
            ;;
    esac

    local j_paths=() j_types=() j_badges=()
    local raw_items=() bt bp
    while IFS='|' read -r bt bp; do
        [ -z "$bp" ] && continue
        local cip=""
        if [ "$bt" = "ADC" ] || [ "$bt" = "BLX" ]; then
            [ -r "$bp/nsconfig/ns.conf" ] && cip=$(awk '/^set ns config / {for(i=1;i<=NF;i++) if($i=="-IPAddress"){print $(i+1); exit}}' "$bp/nsconfig/ns.conf" 2>/dev/null)
        fi
        raw_items+=("${bt}|${bp}|${cip}")
    done < <(_ns_discover_bundles "$case_root")

    if [ ${#raw_items[@]} -gt 0 ]; then
        _ns_classify_items "bundles" "${raw_items[@]}"
        local idx
        for idx in "${!raw_items[@]}"; do
            IFS='|' read -r bt bp _ <<< "${raw_items[$idx]}"
            local bdg="${_NS_CLS_BADGE[$idx]:-}"
            j_paths+=("$bp")
            j_types+=("$bt")
            j_badges+=("$bdg")
            if [ "$bt" = "SDX" ] && [ -d "$bp" ] && [[ "${bp##*/}" != Management_Service_* ]]; then
                local svm_d dom_d
                svm_d=$(find "$bp" -maxdepth 3 -type d -name "Management_Service_*" 2>/dev/null | sort | head -n 1)
                dom_d=$(find "$bp" -maxdepth 3 -type d -name "bug-report-*" 2>/dev/null | sort | head -n 1)
                if [ -n "$svm_d" ] && [ "$svm_d" != "$bp" ]; then
                    j_paths+=("$svm_d"); j_types+=("SDX-SVM"); j_badges+=("")
                fi
                if [ -n "$dom_d" ] && [ "$dom_d" != "$bp" ]; then
                    j_paths+=("$dom_d"); j_types+=("SDX-DOM0"); j_badges+=("")
                fi
            fi
        done
    fi

    local total=${#j_paths[@]}
    if [ "$total" -eq 0 ] && [ ! -d "$triage_d" ]; then
        echo -e "\e[33m[!] No extracted bundles found under $case_root (run 'nsunpack' first).\e[0m"
        return 1
    fi

    local pick="${1:-}"
    if [ -z "$pick" ]; then
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m [NSNODE QUICK JUMPER -- CASE $cnum ($total TARGET(S))] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        printf "  \e[36m[ R]\e[0m %-48s  [CASE ROOT]\n" "$case_root"
        [ -d "$triage_d" ] && printf "  \e[36m[ T]\e[0m %-48s  [WINSCP TRIAGE]\n" "${triage_d#$case_root/}/"
        [ -d "$cons_d" ]   && printf "  \e[36m[ C]\e[0m %-48s  [CONSOLIDATED <=10]\n" "${cons_d#$case_root/}/"
        if [ "$total" -gt 0 ]; then
            echo "  ------------------------------------------------------------------------------"
            local max_rel=28 i rel mark
            for i in "${!j_paths[@]}"; do
                rel="${j_paths[$i]#$case_root/}"
                [ "${#rel}" -gt "$max_rel" ] && max_rel="${#rel}"
            done
            for i in "${!j_paths[@]}"; do
                rel="${j_paths[$i]#$case_root/}"
                mark=" "
                case "$PWD/" in "${j_paths[$i]}/"*) mark="*" ;; esac
                printf " %s[%2d] %-*s  [%-8s] %s\n" "$mark" "$((i + 1))" "$max_rel" "$rel" "${j_types[$i]}" "${j_badges[$i]}"
            done
        fi
        echo ""
        if [ -t 0 ] && [ -r /dev/tty ]; then
            read -r -p "Jump to [1-$total, R=Root, T=Triage, C=Consolidated, or 'q' to cancel]: " pick </dev/tty || pick=""
        fi
    fi

    if [ -z "$pick" ] || [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
        echo "Cancelled."
        return 0
    fi

    case "$pick" in
        r|R) cd "$case_root" && echo -e "\e[32m[JUMP]\e[0m Case Root -> $PWD" ;;
        t|T) [ -d "$triage_d" ] && { cd "$triage_d" && echo -e "\e[32m[JUMP]\e[0m Triage -> $PWD"; } || { echo "[!] No triage dir: $triage_d"; return 1; } ;;
        c|C) [ -d "$cons_d" ]   && { cd "$cons_d" && echo -e "\e[32m[JUMP]\e[0m Consolidated -> $PWD"; } || { echo "[!] No consolidated dir: $cons_d"; return 1; } ;;
        *)
            if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "$total" ]; then
                local dest="${j_paths[$((pick - 1))]}"
                [ -f "$dest" ] && dest=$(dirname "$dest")
                cd "$dest" || return 1
                _NS_ROOT="" _NS_TYPE=""
                _ns_ctx 1 >/dev/null 2>&1 || true
                echo -e "\e[32m[JUMP]\e[0m Active Folder -> $PWD  [${_NS_TYPE:-DIR}]"
            else
                echo "[ERROR] Invalid target selection: $pick"
                return 1
            fi
            ;;
    esac
    return 0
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
        elif [ -f "$dir/$base.$n.bz2" ]; then
            printf '%s\n' "$dir/$base.$n.bz2"
            found=$((found + 1))
        elif [ -f "$dir/$base.$n.xz" ]; then
            printf '%s\n' "$dir/$base.$n.xz"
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
            *.gz)  [ -f "${f%.gz}" ]  && continue ;;
            *.bz2) [ -f "${f%.bz2}" ] && continue ;;
            *.xz)  [ -f "${f%.xz}" ]  && continue ;;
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
        sub(/^[^ ]*\.(log|out|txt|conf)(\.[0-9]+)?(\.(gz|bz2|xz))?:[0-9]+:/, "", s)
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
            "$_NS_REC_ROOT/"*)
                if [[ "$_NS_REC_ROOT/" != *"/collector_"*"/"* ]] && [[ "$PWD/" == *"$_NS_REC_ROOT/"*"/collector_"*"/"* ]]; then
                    _ns_tty "\n\e[33m[REC] Auto-stopping: stepped from SDX parent into nested VPX ($PWD). Run 'rec' again to record this VPX separately.\e[0m"
                    exit 0
                fi
                ;;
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

_ns_redact_batch() {
    local dest_d="$1"; shift
    if [ -z "$dest_d" ] || [ $# -eq 0 ]; then return 1; fi
    mkdir -p "$dest_d" || return 1
    rm -f "$dest_d"/*.txt 2>/dev/null || true

    awk -v dest_d="$dest_d" '
        function map_ips(str,    out, rem, ip, oc) {
            out = ""; rem = str
            while (match(rem, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
                ip = substr(rem, RSTART, RLENGTH)
                split(ip, oc, ".")
                if ((oc[1]+0)<=255 && (oc[2]+0)<=255 && (oc[3]+0)<=255 && (oc[4]+0)<=255) {
                    if (!(ip in ip_map)) { ip_n++; ip_map[ip] = "IP_" ip_n }
                    out = out substr(rem, 1, RSTART - 1) "<" ip_map[ip] ">"
                } else {
                    out = out substr(rem, 1, RSTART + RLENGTH - 1)
                }
                rem = substr(rem, RSTART + RLENGTH)
            }
            return out rem
        }
        function map_ips_fname(str,    out, rem, ip, oc) {
            out = ""; rem = str
            while (match(rem, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
                ip = substr(rem, RSTART, RLENGTH)
                split(ip, oc, ".")
                if ((oc[1]+0)<=255 && (oc[2]+0)<=255 && (oc[3]+0)<=255 && (oc[4]+0)<=255) {
                    if (!(ip in ip_map)) { ip_n++; ip_map[ip] = "IP_" ip_n }
                    out = out substr(rem, 1, RSTART - 1) ip_map[ip]
                } else {
                    out = out substr(rem, 1, RSTART + RLENGTH - 1)
                }
                rem = substr(rem, RSTART + RLENGTH)
            }
            return out rem
        }
        BEGIN { ip_n = 0; cur_out = "" }
        FNR == 1 {
            if (cur_out != "") close(cur_out)
            bn = FILENAME; sub(/^.*\//, "", bn)
            s_bn = map_ips_fname(bn)
            sub(/\.txt$/, "_REDACTED.txt", s_bn)
            cur_out = dest_d "/" s_bn
            out_list[++f_n] = cur_out
        }
        {
            gsub(/\r/, "")
            s = $0
            eq = index(s, "=")
            if (eq > 0) {
                lhs = substr(s, 1, eq - 1)
                k = lhs; gsub(/^[ \t]+|[ \t]+$/, "", k); lk = tolower(k)
                if (lk == "priv" || lk == "pw" || lk == "svmpriv" || lk == "priv2") {
                    lead = lhs; sub(/[^ \t].*$/, "", lead)
                    print lead k " = \"<REDACTED>\"" > cur_out
                    next
                }
            }
            out_s = ""; rem = s
            while (match(rem, /-(password|passwd|passcrypt|bindpw|binddnPassword|passphrase|secret|tacacsSecret|kcdPassword|communityName|clientSecret|authKey|sharedSecret|encKey|privateKey|radKey|ldapBindDnPassword)[ \t]+("[^"]*"|[^ \t]+)/)) {
                pre = substr(rem, 1, RSTART - 1)
                mstr = substr(rem, RSTART, RLENGTH)
                rem = substr(rem, RSTART + RLENGTH)
                flag = mstr; sub(/[ \t]+.*$/, "", flag)
                out_s = out_s pre flag " <REDACTED>"
            }
            s = out_s rem
            gsub(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/, "<JWT_REDACTED>", s)
            gsub(/NSC_[A-Za-z0-9._-]+/, "NSC_<REDACTED>", s)
            s = map_ips(s)
            gsub(/[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F:]+/, "<IPV6_REDACTED>", s)
            print s > cur_out
        }
        END {
            if (cur_out != "") close(cur_out)
            printf "MAPPED_IPS=%d\n", ip_n
            for (i = 1; i <= f_n; i++) print out_list[i]
        }
    ' "$@"
}

alias nsextract='nsunpack'

nsunpack() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsunpack" || return 1; fi

    local ALL_MODE=0 LATEST_MODE=0 FORCE=0 KEEP_INNER=0 NO_NESTED=0
    local ARGS=()
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsunpack [-a|--all | -L|--latest] [-f|--force] [--keep-inner] [--no-nested] [archive ... | <archive> <dest_dir>]"
                echo "Alias: nsextract"
                echo ""
                echo "What it does (Collision-Proof, Bigfoot-Aware NetScaler Bundle Extractor):"
                echo "  - With no args  : Scans current directory for archives, tags each [NEW], [INNER PENDING],"
                echo "                    or [EXTRACTED] (+ [OLDER SNAPSHOT] hints), and opens an interactive"
                echo "                    picker supporting ranges ('1-4'), exclusions ('A -1 -3'), 'L' (Latest),"
                echo "                    and 'N' (New/Pending)."
                echo "  - With -a/--all : Non-interactively extracts all [NEW] and [INNER PENDING] archives."
                echo "  - With -L       : Non-interactively extracts only LATEST new/pending snapshot per IP."
                echo "  - Smart Layer-1 : Isolates generic/colliding archives (SDX/, backup/, loose files) into"
                echo "                    <archive_stem>/, while avoiding double-wrapping when an archive's sole"
                echo "                    top folder already matches <archive_stem> or NetScalerConsole/."
                echo "  - Smart Layer-2 : Automatically unwraps nested SDX/VPX/Console bundle archives"
                echo "                    (Management_Service_*.tar.gz, xen_*.tar.bz2, bug-report-*.tar.*,"
                echo "                    ns_*.tgz, collector_*.tgz), preventing SDX/SDX/ double-nesting."
                echo "  - Bigfoot guard : Skips inner archives already unpacked by the server's Bigfoot daemon."
                echo "  - Disk & Ctrl+C : Checks free disk space (df -k), cleans up cleanly on Ctrl+C, and"
                echo "                    rejects '../' traversal and leading '/' paths."
                echo ""
                echo "Options:"
                echo "  -a, --all       Extract all new or inner-pending archives in current directory."
                echo "  -L, --latest    Extract only latest new/pending snapshot per appliance IP (skips older dups)."
                echo "  -f, --force     Re-extract even if target folder or inner extraction already exists."
                echo "  --keep-inner    Retain duplicate inner SDX/VPX archives after Layer-2 unwrap."
                echo "  --no-nested     Extract Layer-1 only (skip automatic SDX/VPX inner unwrap)."
                return 0
                ;;
            -a|--all)      ALL_MODE=1; shift ;;
            -L|--latest)   ALL_MODE=1; LATEST_MODE=1; shift ;;
            -f|--force)    FORCE=1; shift ;;
            --keep-inner)  KEEP_INNER=1; shift ;;
            --no-nested)   NO_NESTED=1; shift ;;
            -*)            echo "[ERROR] Unknown option: $1 (run 'nsunpack -h' for usage)"; return 1 ;;
            *)             ARGS+=("$1"); shift ;;
        esac
    done

    _nsu_is_archive() {
        case "$1" in
            *.tar.gz|*.tgz|*.tar.bz2|*.tbz2|*.tar.xz|*.txz|*.tar|*.zip|*.ZIP|*.TAR.GZ|*.TGZ|*.TAR.BZ2|*.TBZ2|*.TAR.XZ|*.TXZ|*.TAR) return 0 ;;
            *) return 1 ;;
        esac
    }

    _nsu_stem() {
        local s
        s=$(basename "$1")
        s="${s%.tar.gz}"; s="${s%.TAR.GZ}"; s="${s%.tgz}"; s="${s%.TGZ}"
        s="${s%.tar.bz2}"; s="${s%.TAR.BZ2}"; s="${s%.tbz2}"; s="${s%.TBZ2}"
        s="${s%.tar.xz}"; s="${s%.TAR.XZ}"; s="${s%.txz}"; s="${s%.TXZ}"
        s="${s%.tar}"; s="${s%.TAR}"; s="${s%.zip}"; s="${s%.ZIP}"
        printf '%s' "$s"
    }

    _nsu_file_bytes() {
        local f="$1" b=0
        case "$(uname -s 2>/dev/null)" in
            FreeBSD|Darwin|OpenBSD|NetBSD) b=$(stat -f %z "$f" 2>/dev/null || echo 0) ;;
            *) b=$(stat -c %s "$f" 2>/dev/null || echo 0) ;;
        esac
        printf '%s' "${b:-0}"
    }

    _nsu_check_disk_space() {
        local target_dir="$1" need_bytes="${2:-0}"
        if [ "${need_bytes:-0}" -le 0 ]; then return 0; fi
        local probe="$target_dir"
        while [ ! -d "$probe" ] && [ "$probe" != "/" ] && [ -n "$probe" ]; do
            probe=$(dirname "$probe")
        done
        [ -d "$probe" ] || probe="."
        local avail_kb
        avail_kb=$(df -Pk "$probe" 2>/dev/null | awk 'NR==2 {print $4}')
        if [[ "${avail_kb:-}" =~ ^[0-9]+$ ]]; then
            local est_kb=$(( (need_bytes / 1024) * 3 ))
            if [ "$avail_kb" -lt "$est_kb" ]; then
                local av_mb=$(( avail_kb / 1024 )) est_mb=$(( est_kb / 1024 ))
                echo -e "\e[33m[WARN] Low free disk space on $(df -Pk "$probe" 2>/dev/null | awk 'NR==2 {print $6}'): ${av_mb} MB free vs ~${est_mb} MB estimated uncompressed size.\e[0m"
            fi
        fi
        return 0
    }

    _nsu_inner_is_extracted() {
        local ia="$1"
        if [ "$FORCE" -eq 1 ]; then return 1; fi
        local ibn ipar istem iip
        ibn=$(basename "$ia")
        ipar=$(dirname "$ia")
        istem=$(_nsu_stem "$ia")
        if [ -d "$ipar/$istem" ]; then return 0; fi
        case "$ibn" in
            Management_Service_*|management_service_*)
                if [ -d "$ipar/SDX/$istem" ]; then return 0; fi
                iip=$(echo "$ibn" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
                if [ -n "$iip" ]; then
                    find "$ipar" -mindepth 1 -maxdepth 2 -type d -name "Management_Service_*${iip}*" 2>/dev/null | grep -q . && return 0
                else
                    find "$ipar" -mindepth 1 -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | grep -q . && return 0
                fi
                ;;
            xen_*|bug-report-*)
                find "$ipar" -mindepth 1 -maxdepth 2 -type d -name "bug-report-*" 2>/dev/null | grep -q . && return 0
                ;;
            ns_*|collector_*)
                iip=$(echo "$ibn" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
                if [ -n "$iip" ]; then
                    find "$ipar" -mindepth 1 -maxdepth 1 -type d -name "collector_*${iip}*" 2>/dev/null | grep -q . && return 0
                fi
                ;;
            *.mps.tar.gz|*.mps.tgz|*.provisioning.tar.gz|*.provisioning.tgz|*.stylebooks.tar.gz|*.stylebooks.tgz)
                if [ -d "$ipar/$istem" ]; then return 0; fi
                ;;
        esac
        return 1
    }

    _nsu_list_inner_candidates() {
        local dir="$1"
        if [ ! -d "$dir" ]; then return 0; fi
        find "$dir" -mindepth 1 -maxdepth 2 -type f \( -iname "Management_Service_*.tar.gz" -o -iname "Management_Service_*.tgz" -o -iname "xen_*.tar.bz2" -o -iname "xen_*.tbz2" -o -iname "xen_*.tar.gz" -o -iname "xen_*.tgz" -o -iname "bug-report-*.tar.bz2" -o -iname "bug-report-*.tar.gz" -o -iname "bug-report-*.tgz" -o -iname "ns_*.tgz" -o -iname "ns_*.tar.gz" -o -iname "collector_*.tgz" -o -iname "collector_*.tar.gz" -o -iname "SDX_*.tar.gz" -o -iname "SDX_*.tgz" -o -iname "NetScaler_*.tar.gz" -o -iname "NetScaler_*.tgz" -o -iname "*.mps.tar.gz" -o -iname "*.mps.tgz" -o -iname "*.provisioning.tar.gz" -o -iname "*.provisioning.tgz" -o -iname "*.stylebooks.tar.gz" -o -iname "*.stylebooks.tgz" -o -iname "backup*.tgz" -o -iname "support*.tgz" \) ! -path "*/var/*" ! -path "*/nsconfig/*" ! -path "*/shell/*" ! -path "*/etc/*" ! -path "*/conFetch/*" ! -path "*/offline_analysis/*" ! -path "*/bigfoot_analysis/*" 2>/dev/null | sort
    }

    _nsu_find_pending_inner() {
        local dir="$1" ia
        while IFS= read -r ia; do
            if [ -z "$ia" ]; then continue; fi
            if _nsu_inner_is_extracted "$ia"; then continue; fi
            printf '%s\n' "$ia"
        done < <(_nsu_list_inner_candidates "$dir")
    }

    _nsu_extract_one() {
        local arc="$1" dest="$2" lbl="${3:-$(basename "$1")}"
        if [ ! -r "$arc" ]; then echo "[ERROR] Cannot read archive: $arc"; return 1; fi

        local sz_bytes
        sz_bytes=$(_nsu_file_bytes "$arc")
        local bad_entries=""
        case "$arc" in
            *.zip|*.ZIP)
                if _have unzip; then
                    bad_entries=$(unzip -Z1 "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5 || true)
                else
                    bad_entries=$(tar -tf "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5 || true)
                fi
                if [ -n "$bad_entries" ]; then echo "[ABORT] Unsafe path(s) in archive: $bad_entries"; return 1; fi
                mkdir -p "$dest" || return 1
                _ns_spin_start "Extracting $lbl"
                local zrc=0
                if _have unzip; then
                    unzip -qo -d "$dest" "$arc" 2>/dev/null || tar -xf "$arc" -C "$dest" --no-same-owner 2>/dev/null || tar -xf "$arc" -C "$dest" || zrc=$?
                else
                    tar -xf "$arc" -C "$dest" --no-same-owner 2>/dev/null || tar -xf "$arc" -C "$dest" || zrc=$?
                fi
                _ns_spin_stop
                if [ "$zrc" -ne 0 ]; then echo "[ERROR] Extraction failed for $lbl (rc=$zrc)."; return 1; fi
                ;;
            *.tgz|*.TGZ|*.tar.gz|*.TAR.GZ|*.tar.bz2|*.TAR.BZ2|*.tbz2|*.TBZ2|*.tar.xz|*.TAR.XZ|*.txz|*.TXZ|*.tar|*.TAR)
                if [ "${sz_bytes:-0}" -lt 67108864 ]; then
                    bad_entries=$(tar -tf "$arc" 2>/dev/null | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5 || true)
                else
                    bad_entries=$(tar -tf "$arc" 2>/dev/null | head -n 500 | grep -E '^/|^\.\./|/\.\./|/\.\.$|^\.\.$' | head -n 5 || true)
                fi
                if [ -n "$bad_entries" ]; then echo "[ABORT] Unsafe path(s) in archive: $bad_entries"; return 1; fi
                mkdir -p "$dest" || return 1
                local tflag=""
                case "$arc" in
                    *.tgz|*.TGZ|*.tar.gz|*.TAR.GZ)     tflag="z" ;;
                    *.tar.bz2|*.TAR.BZ2|*.tbz2|*.TBZ2) tflag="j" ;;
                    *.tar.xz|*.TAR.XZ|*.txz|*.TXZ)     tflag="J" ;;
                esac
                local trc=0
                if _have pv && [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ]; then
                    printf "  \e[36m[*]\e[0m %s\n" "$lbl"
                    pv -p -t -e -r -b "$arc" | tar "-x${tflag}f" - -C "$dest" 2>/dev/null
                    local p_rc=("${PIPESTATUS[@]}")
                    if [ "${p_rc[0]:-0}" -ne 0 ] || [ "${p_rc[1]:-0}" -ne 0 ]; then
                        pv -p -t -e -r -b "$arc" | tar -xf - -C "$dest" || trc=$?
                    fi
                else
                    _ns_spin_start "Extracting $lbl"
                    tar "-x${tflag}f" "$arc" -C "$dest" 2>/dev/null || tar -xf "$arc" -C "$dest" || trc=$?
                    _ns_spin_stop
                fi
                if [ "$trc" -ne 0 ]; then echo "[ERROR] Extraction failed for $lbl (rc=$trc)."; return 1; fi
                ;;
            *)
                echo "[ERROR] Unsupported archive extension: $arc"; return 1 ;;
        esac
        return 0
    }

    _nsu_unwrap_inner() {
        local root_d="$1" freshly_unpacked_outer="${2:-0}"
        if [ "$NO_NESTED" -eq 1 ]; then return 0; fi
        local cands=() ia
        while IFS= read -r ia; do
            if [ -n "$ia" ]; then cands+=("$ia"); fi
        done < <(_nsu_list_inner_candidates "$root_d")
        if [ ${#cands[@]} -eq 0 ]; then return 0; fi

        local pend=() skipped_bf=0
        for ia in "${cands[@]}"; do
            if _nsu_inner_is_extracted "$ia"; then
                skipped_bf=$((skipped_bf + 1))
            else
                pend+=("$ia")
            fi
        done

        if [ "$skipped_bf" -gt 0 ] && [ ${#pend[@]} -eq 0 ]; then
            echo -e "  \e[90m[Layer 2] All $skipped_bf nested archive(s) inside $(basename "$root_d") already unpacked (e.g., by Bigfoot) -- skipped.\e[0m"
            return 0
        fi
        if [ "$skipped_bf" -gt 0 ]; then
            echo -e "  \e[90m[Layer 2] Skipped $skipped_bf nested archive(s) already unpacked.\e[0m"
        fi
        if [ ${#pend[@]} -eq 0 ]; then return 0; fi

        echo -e "  \e[36m[Layer 2]\e[0m Unwrapping ${#pend[@]} nested bundle archive(s) inside $(basename "$root_d")..."
        for ia in "${pend[@]}"; do
            if _nsu_inner_is_extracted "$ia"; then
                echo -e "    \e[90m[SKIP]\e[0m $(basename "$ia") (already unpacked)"
                continue
            fi
            local ibn ipar target_d first_e=""
            ibn=$(basename "$ia")
            ipar=$(dirname "$ia")
            case "$ia" in
                *.zip|*.ZIP) first_e=$(unzip -Z1 "$ia" 2>/dev/null | head -n 1 || true) ;;
                *)           first_e=$(tar -tf "$ia" 2>/dev/null | head -n 1 || true) ;;
            esac
            first_e="${first_e#./}"

            if [ "${ipar##*/}" = "SDX" ] && [[ "$first_e" == SDX/* ]]; then
                target_d=$(dirname "$ipar")
            elif [[ "$first_e" == */* ]] && [ "${first_e%%/*}" != "var" ] && [ "${first_e%%/*}" != "nsconfig" ] && [ "${first_e%%/*}" != "etc" ] && [ "${first_e%%/*}" != "shell" ]; then
                target_d="$ipar"
            else
                target_d="$ipar/$(_nsu_stem "$ia")"
            fi

            if _nsu_extract_one "$ia" "$target_d" "inner: $ibn"; then
                local rel_t="${target_d#$root_d}"
                rel_t="${rel_t#/}"
                echo -e "    \e[32m[OK]\e[0m $ibn -> ${rel_t:-.}"
                if [ "$KEEP_INNER" -eq 0 ] && [ "$freshly_unpacked_outer" -eq 1 ]; then
                    rm -f "$ia" 2>/dev/null || true
                elif [ "$KEEP_INNER" -eq 0 ] && [ -O "$ia" ]; then
                    rm -f "$ia" 2>/dev/null || true
                fi
            else
                echo -e "    \e[31m[FAIL]\e[0m Failed to unwrap inner archive: $ibn"
            fi
        done
        return 0
    }

    _nsu_resolve_outer_dest() {
        local arc="$1" custom_dest="${2:-}"
        if [ -n "$custom_dest" ]; then
            printf '%s|%s' "$custom_dest" "$custom_dest"
            return 0
        fi
        local par stem first_e top_d
        par=$(dirname "$arc")
        stem=$(_nsu_stem "$arc")
        case "$arc" in
            *.zip|*.ZIP) first_e=$(unzip -Z1 "$arc" 2>/dev/null | head -n 1 || true) ;;
            *)           first_e=$(tar -tf "$arc" 2>/dev/null | head -n 1 || true) ;;
        esac
        first_e="${first_e#./}"
        top_d="${first_e%%/*}"
        if [[ "$first_e" == */* ]] && [ "$top_d" = "$stem" ]; then
            printf '%s|%s' "$par" "$par/$stem"
        elif [[ "$first_e" == NetScalerConsole/* ]] && [ ! -e "$par/NetScalerConsole" ]; then
            printf '%s|%s' "$par" "$par/NetScalerConsole"
        else
            printf '%s|%s' "$par/$stem" "$par/$stem"
        fi
    }

    _nsu_effective_dir() {
        local f="$1" par stem
        par=$(dirname "$f")
        stem=$(_nsu_stem "$f")
        if [ -d "$par/$stem" ]; then
            printf '%s' "$par/$stem"
        elif [[ "$(basename "$f")" == *Console* ]] && [ -d "$par/NetScalerConsole" ]; then
            printf '%s' "$par/NetScalerConsole"
        else
            printf '%s' "$par/$stem"
        fi
    }

    _nsu_process_outer() {
        local arc="$1" custom_dest="${2:-}"
        local bn stem extract_to check_dir pair
        bn=$(basename "$arc")
        stem=$(_nsu_stem "$arc")
        if [ -n "$custom_dest" ]; then
            extract_to="$custom_dest"; check_dir="$custom_dest"
        elif [ -d "$(dirname "$arc")/$stem" ]; then
            extract_to="$(dirname "$arc")/$stem"; check_dir="$extract_to"
        else
            pair=$(_nsu_resolve_outer_dest "$arc" "")
            extract_to="${pair%%|*}"
            check_dir="${pair#*|}"
        fi

        if [ -d "$check_dir" ] && [ "$FORCE" -eq 0 ]; then
            local pend_in
            pend_in=$(_nsu_find_pending_inner "$check_dir")
            if [ -n "$pend_in" ] && [ "$NO_NESTED" -eq 0 ]; then
                echo -e "\e[33m[*] Outer already extracted ($check_dir); unwrapping pending inner archive(s)...\e[0m"
                _nsu_unwrap_inner "$check_dir" 0
                return $?
            else
                echo -e "\e[90m[SKIP]\e[0m $bn -> $check_dir already extracted (use -f to force re-extract)."
                return 0
            fi
        fi

        _nsu_check_disk_space "$extract_to" "$(_nsu_file_bytes "$arc")"
        local t0=$SECONDS
        if ! _nsu_extract_one "$arc" "$extract_to" "$bn"; then
            return 1
        fi
        echo -e "\e[32m[OK]\e[0m Safely extracted $bn -> $check_dir ($((SECONDS - t0))s)"
        _nsu_unwrap_inner "$check_dir" 1
        return 0
    }

    _nsu_cleanup_fns() {
        _ns_spin_stop 2>/dev/null || true
        trap - INT
        unset -f _nsu_is_archive _nsu_stem _nsu_file_bytes _nsu_check_disk_space _nsu_inner_is_extracted _nsu_list_inner_candidates _nsu_find_pending_inner _nsu_extract_one _nsu_unwrap_inner _nsu_resolve_outer_dest _nsu_effective_dir _nsu_process_outer _nsu_cleanup_fns 2>/dev/null || true
    }

    trap 'echo -e "\n\e[33m[ABORT] nsunpack interrupted by user (Ctrl+C).\e[0m"; _nsu_cleanup_fns; return 130' INT

    if [ ${#ARGS[@]} -gt 0 ]; then
        local rc=0
        if [ ${#ARGS[@]} -eq 2 ] && ! _nsu_is_archive "${ARGS[1]}" && [ ! -f "${ARGS[1]}" ]; then
            _nsu_process_outer "${ARGS[0]}" "${ARGS[1]}" || rc=1
        else
            local a
            for a in "${ARGS[@]}"; do
                _nsu_process_outer "$a" "" || rc=1
            done
        fi
        _nsu_cleanup_fns
        return $rc
    fi

    local arcs=() statuses=() sizes=() cls_in=()
    local f
    while IFS= read -r f; do
        if [ -z "$f" ]; then continue; fi
        if ! _nsu_is_archive "$f"; then continue; fi
        local dest st sz bn atype="ARC"
        bn=$(basename "$f")
        case "$bn" in
            SDX_*|sdx_*) atype="SDX" ;;
            *Console*|*ADM*) atype="MPS" ;;
            *backup*|*Backup*) atype="BKP" ;;
            *) atype="ADC" ;;
        esac
        dest=$(_nsu_effective_dir "$f")
        sz=$(du -h "$f" 2>/dev/null | awk '{print $1}')
        if [ -d "$dest" ]; then
            if [ -n "$(_nsu_find_pending_inner "$dest")" ] && [ "$NO_NESTED" -eq 0 ]; then
                st="INNER PENDING"
            else
                st="EXTRACTED"
            fi
        elif _nsu_inner_is_extracted "$f"; then
            st="EXTRACTED"
        else
            st="NEW"
        fi
        arcs+=("$f")
        statuses+=("$st")
        sizes+=("${sz:-?}")
        cls_in+=("${atype}|${f}|")
    done < <(find "$PWD" -maxdepth 1 -type f 2>/dev/null | sort)

    local total=${#arcs[@]}
    if [ "$total" -eq 0 ]; then
        local pending_dirs=() pd
        while IFS= read -r pd; do
            if [ -z "$pd" ]; then continue; fi
            if [ -n "$(_nsu_find_pending_inner "$pd")" ]; then pending_dirs+=("$pd"); fi
        done < <(find "$PWD" -mindepth 1 -maxdepth 1 -type d ! -name "*_triage" ! -name "Old" ! -name "old" ! -name "download" 2>/dev/null | sort)
        if [ ${#pending_dirs[@]} -gt 0 ]; then
            echo -e "\e[33m[*] Found ${#pending_dirs[@]} folder(s) with pending inner bundle archives in $PWD.\e[0m"
            for pd in "${pending_dirs[@]}"; do _nsu_unwrap_inner "$pd" 0; done
            _nsu_cleanup_fns
            return 0
        fi
        echo -e "\e[33m[!] No supported archives (.tar.gz/.tgz/.tar.bz2/.tar.xz/.tar/.zip) found in $PWD.\e[0m"
        _nsu_cleanup_fns
        return 1
    fi

    _ns_classify_items "archives" "${cls_in[@]}"
    local keep_l_csv="" keep_n_csv="" idx
    for idx in "${!arcs[@]}"; do
        local is_new=0 kl="${_NS_CLS_KEEP_L[$idx]:-1}"
        if [ "$FORCE" -eq 1 ] || [ "${statuses[$idx]}" != "EXTRACTED" ]; then is_new=1; fi
        local kl_eff=0
        if [ "$kl" = "1" ] && [ "$is_new" -eq 1 ]; then kl_eff=1; fi
        keep_l_csv="${keep_l_csv}${keep_l_csv:+,}${kl_eff}"
        keep_n_csv="${keep_n_csv}${keep_n_csv:+,}${is_new}"
    done

    local selected=()
    if [ "$ALL_MODE" -eq 1 ]; then
        for idx in "${!arcs[@]}"; do
            if [ "$LATEST_MODE" -eq 1 ] && [ "${_NS_CLS_KEEP_L[$idx]:-1}" != "1" ]; then continue; fi
            if [ "$FORCE" -eq 1 ] || [ "${statuses[$idx]}" != "EXTRACTED" ]; then
                selected+=("$idx")
            fi
        done
        if [ ${#selected[@]} -eq 0 ]; then
            echo -e "\e[32m[OK]\e[0m All matching archive(s) in $(basename "$PWD") are already extracted (use 'nsunpack -a -f' to force)."
            _nsu_cleanup_fns
            return 0
        fi
    else
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m [NSUNPACK ARCHIVE PICKER -- FOUND $total ARCHIVE(S) IN $(basename "$PWD")] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        local max_n=28 bn
        for idx in "${!arcs[@]}"; do
            bn=$(basename "${arcs[$idx]}")
            if [ "${#bn}" -gt "$max_n" ]; then max_n="${#bn}"; fi
        done
        for idx in "${!arcs[@]}"; do
            bn=$(basename "${arcs[$idx]}")
            local sc="\e[32m" bdg="${_NS_CLS_BADGE[$idx]:-}"
            if [ "${statuses[$idx]}" = "INNER PENDING" ]; then sc="\e[33m"; fi
            if [ "${statuses[$idx]}" = "EXTRACTED" ]; then sc="\e[90m"; fi
            printf "  [%2d] %-*s  (%5s)  ${sc}[%s]\e[0m %s\n" "$((idx + 1))" "$max_n" "$bn" "${sizes[$idx]}" "${statuses[$idx]}" "$bdg"
        done
        echo ""
        local pick=""
        if [ -t 0 ] && [ -r /dev/tty ]; then
            read -r -p "Select [e.g. '1-4', 'A -1', 'N'=New/Pending, 'L'=Latest New, 'A'=Force All, or 'q']: " pick </dev/tty || pick=""
        fi
        if [ -z "$pick" ] || [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
            echo "Cancelled."
            _nsu_cleanup_fns
            return 0
        fi
        case "$pick" in
            a|A|all|ALL) FORCE=1 ;;
        esac
        local p_idx
        while IFS= read -r p_idx; do
            [ -n "$p_idx" ] && selected+=("$p_idx")
        done < <(_ns_parse_pick "$pick" "$total" "$keep_l_csv" "$keep_n_csv")
        if [ ${#selected[@]} -eq 0 ]; then
            echo "No new/pending archives selected."
            _nsu_cleanup_fns
            return 0
        fi
    fi

    local sum_bytes=0 ok_n=0 fail_n=0 sidx
    for sidx in "${selected[@]}"; do
        sum_bytes=$(( sum_bytes + $(_nsu_file_bytes "${arcs[$sidx]}") ))
    done
    _nsu_check_disk_space "$PWD" "$sum_bytes"

    local t_all=$SECONDS
    echo ""
    for sidx in "${selected[@]}"; do
        if _nsu_process_outer "${arcs[$sidx]}" ""; then
            ok_n=$((ok_n + 1))
        else
            fail_n=$((fail_n + 1))
        fi
    done
    echo -e "\n\e[1;32m================================================================================\e[0m"
    printf '\a\033[1;32m[DONE]\033[0m nsunpack finished in %ss (OK: %d | Failed: %d) -- run \033[1mnsdeep -q\033[0m next!\n' "$((SECONDS - t_all))" "$ok_n" "$fail_n"
    echo -e "\e[1;32m================================================================================\e[0m\n"

    _nsu_cleanup_fns
    if [ "$fail_n" -ne 0 ]; then return 1; fi
    return 0
}

_ns_topic_complete() {
    local cur="${COMP_WORDS[COMP_CWORD]}" cmd="${COMP_WORDS[0]}"
    COMPREPLY=()
    case "$cmd" in
        nsusage)  COMPREPLY=($(compgen -W "workflow triage unpack merge go adc mps logs pcap admin all -h" -- "$cur")) ;;
        lcsh)     COMPREPLY=($(compgen -W "ports base gw pipes scripts trace qol hw all -h" -- "$cur")) ;;
        nsaccess) COMPREPLY=($(compgen -W "allow rm open close status log -h" -- "$cur")) ;;
        nsclean)  COMPREPLY=($(compgen -W "-f --force --prune-logs -h" -- "$cur")) ;;
        nsreset)  COMPREPLY=($(compgen -W "-p --pcap -l --list -h" -- "$cur")) ;;
        nsperf)   COMPREPLY=($(compgen -W "--grafana -g -f -hc -h" -- "$cur")) ;;
        nsfp)     COMPREPLY=($(compgen -W "--scorecard -h" -- "$cur")) ;;
        nsunpack|nsextract) COMPREPLY=($(compgen -W "-a --all -L --latest -f --force --keep-inner --no-nested -h" -- "$cur")) ;;
        nsnode|nsjump) COMPREPLY=($(compgen -W "R T C 1 2 3 4 5 6 -h" -- "$cur")) ;;
        nsgo)     COMPREPLY=($(compgen -W "-L --latest -a --all -f --full -j --jobs --slim --redact --no-merge -t --time -h" -- "$cur")) ;;
        nsmerge)  COMPREPLY=($(compgen -W "-a --all -L --latest --per-bundle --group --single --slim --redact -c --clean -h" -- "$cur")) ;;
        nsdeep)   COMPREPLY=($(compgen -W "-q --quick -a --all -L --latest -u --unpack -j --jobs -c --consolidate -t --time -h" -- "$cur")) ;;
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
complete -F _ns_topic_complete nsusage lcsh nsaccess nsclean nsaudit nsreset nsperf nsfp nsunpack nsextract nsmerge nsdeep nsnode nsjump nsgo 2>/dev/null
