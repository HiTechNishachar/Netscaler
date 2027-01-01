# ====================================================================
# 30_triage_engine.sh - NSSHOW, NSTRIAGE & CONTEXT-AWARE NSDEEP ENGINE
# ====================================================================
# Install as: ~/.ns_toolkit/30_triage_engine.sh
# Requires  : 00_core.sh, 10_adc_tools.sh, 20_mps_tools.sh loaded first

# Internal helper: assemble a file with an exact line-numbered Table of Contents
# Usage: _ns_write_with_toc <out_file> <title> <meta_file> <body_file> <toc_entries_file>
# toc_entries_file format: "<body_line_num>|<section_title>"
_ns_write_with_toc() {
    local out_file="$1"
    local title="$2"
    local meta_file="$3"
    local body_file="$4"
    local toc_file="$5"

    local meta_lines=0 toc_count=0
    [ -f "$meta_file" ] && meta_lines=$(wc -l < "$meta_file" | tr -d ' ')
    [ -f "$toc_file" ]  && toc_count=$(wc -l < "$toc_file" | tr -d ' ')

    # Header (3 lines) + meta_lines + blank (1) + TOC header (2) + toc_count + TOC footer (2)
    local offset=$(( 3 + meta_lines + 1 + 2 + toc_count + 2 ))

    {
        echo "================================================================================"
        echo "  $title"
        echo "================================================================================"
        [ -f "$meta_file" ] && cat "$meta_file"
        echo ""
        echo "TABLE OF CONTENTS (Exact Line Numbers):"
        echo "--------------------------------------------------------------------------------"
        local bline stitle
        while IFS='|' read -r bline stitle; do
            [ -z "$bline" ] && continue
            printf "  Line %6d  |  %s\n" "$((bline + offset))" "$stitle"
        done < "$toc_file"
        echo "================================================================================"
        echo ""
        cat "$body_file"
    } > "${out_file}.tmp.$$"
    _ns_write_atomic "$out_file" "${out_file}.tmp.$$"
}

# --------------------------------------------------------------------
# Internal helper: kill a background subshell and its entire descendant tree cleanly
_ns_kill_tree() {
    local p="$1" c
    [ -n "$p" ] || return 0
    for c in $(pgrep -P "$p" 2>/dev/null); do
        _ns_kill_tree "$c"
    done
    kill -9 "$p" 2>/dev/null || true
}

# 1. SERVER-VERIFIED CONTEXT-AWARE 'show' RUNNER (nsshow)
# --------------------------------------------------------------------
nsshow() {
    local FAST_MODE=0
    local NO_PROMPT=0
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                echo "Usage: nsshow [-f | --fast] [--noprompt]"
                echo ""
                echo "What it does:"
                echo "  Runs the analysis server's 'show' utility with context-aware flags verified"
                echo "  for each bundle type, suppresses Python SyntaxWarning noise, enforces strict"
                echo "  read-only rules (NEVER invokes -gz or graph flags), and saves plain-text"
                echo "  output into <CASE_NUM>_triage/<Node>/02_show_triage.txt."
                echo ""
                echo "Bundle-Aware Execution Matrix:"
                echo "  - ADC / BLX : Fast (-f): -i -v -u -r -P -p -n -N -ha -bt --classic"
                echo "                Full adds: --cpu --mem --nic -imall"
                echo "  - Console   : Runs inside inner .mps/ (with folder-rename guard)."
                echo "                Fast (-f): --adm info/lic/crash/cve/agents | Full adds: md/apps/imall"
                echo "  - Agent     : Fast (-f): --adm info/crash | Full adds: --adm imall"
                echo "  - SDX       : Auto-cd into SDX/Management_Service_* (required by show --sdx)."
                echo "                Fast (-f): --sdx info/xenhealth/md | Full adds: --sdx xenport"
                echo ""
                echo "Options:"
                echo "  -f, --fast    Run fast live-call subset (skips slow CPU/Mem/NIC & heavy ADM/SDX)."
                echo "  --noprompt    Skip the end-of-run 'Open in less?' prompt (used by nsdeep)."
                echo ""
                echo "Interactive Tip:"
                echo "  Press 's' while any slow check is running to skip just that check."
                return 0
                ;;
            -f|--fast)    FAST_MODE=1 ;;
            --noprompt)   NO_PROMPT=1 ;;
            -gz|--gz)
                echo "[READ-ONLY GUARD] Ignoring '$arg': this toolkit never extracts customer .gz files in place."
                ;;
        esac
    done

    _ns_ctx || return 1
    if ! _have show; then
        echo -e "\n[!] 'show' command not found on this host. Skipping Phase 2."
        return 1
    fi

    local OUTDIR
    OUTDIR=$(_ns_case_triage_dir --mkdir)
    local OUTFILE="$OUTDIR/${_NS_FILE_PREFIX}_02_show_triage.txt"
    local BTYPE="$_NS_TYPE"
    local RUN_CWD="$_NS_ROOT"
    local CMDS=()

    case "$BTYPE" in
        ADC|BLX)
            CMDS=("show -i" "show -v" "show -u" "show -r" "show -P" "show -p" "show -n" "show -N" "show -ha" "show -bt" "show --classic")
            if [ "$FAST_MODE" -eq 0 ]; then
                CMDS+=("show --cpu" "show --mem" "show --nic" "show -imall")
            fi
            ;;
        ADM)
            CMDS=("show --adm info" "show --adm lic" "show --adm crash" "show --adm cve" "show --adm agents")
            if [ "$FAST_MODE" -eq 0 ]; then
                CMDS+=("show --adm md" "show --adm apps" "show --adm imall")
            fi
            ;;
        ADM_AGENT)
            CMDS=("show --adm info" "show --adm crash")
            if [ "$FAST_MODE" -eq 0 ]; then
                CMDS+=("show --adm imall")
            fi
            ;;
        SDX)
            if [ -n "$_NS_SVM_ROOT" ] && [ -d "$_NS_SVM_ROOT" ]; then
                RUN_CWD="$_NS_SVM_ROOT"
            elif [ -n "$_NS_DOM0_ROOT" ] && [ -d "$_NS_DOM0_ROOT" ]; then
                RUN_CWD="$_NS_DOM0_ROOT"
            fi
            CMDS=("show --sdx info" "show --sdx xenhealth" "show --sdx md")
            if [ "$FAST_MODE" -eq 0 ]; then
                CMDS+=("show --sdx xenport")
            fi
            ;;
        *)
            echo -e "\n[!] Phase 2 (show): Unsupported bundle type '$BTYPE'."
            return 1
            ;;
    esac

    local TOTAL=${#CMDS[@]}
    local mode_lbl="FULL"
    [ "$FAST_MODE" -eq 1 ] && mode_lbl="FAST"

    local show_quiet="${_NS_SHOW_QUIET:-0}"
    if [ "$show_quiet" != "1" ]; then
        _ns_tty "\n\e[1m=======================================================================\e[0m"
        _ns_tty "\e[1m [PHASE 2: 'show' SUITE ($mode_lbl) -- DETECTED: $BTYPE ($TOTAL CHECKS)] \e[0m"
        _ns_tty "\e[1m=======================================================================\e[0m"
        _ns_tty "[*] Saving to: $OUTFILE | CWD: $(basename "$RUN_CWD") | Press 's' to skip a slow check."
    fi

    local show_bin
    show_bin=$(command -v show 2>/dev/null || echo "show")

    {
        if type _ns_report_header >/dev/null 2>&1; then
            _ns_report_header "02 SERVER 'show' SUITE TRIAGE ($BTYPE)" "$mode_lbl"
        fi
        echo "  Show CWD    : $RUN_CWD  |  Show Binary: $show_bin  |  Read-Only: Zero -gz/graph"
        echo "================================================================================"
        echo ""
    } > "$OUTFILE"

    local idx=0
    local spin='|/-\'
    local has_tty=0
    [ "${_NS_NO_TTY:-0}" != "1" ] && [ "$show_quiet" != "1" ] && [ -t 0 ] && [ -r /dev/tty ] && has_tty=1
    local max_wait="${NS_SHOW_TIMEOUT:-0}"
    local active_pid=""
    local aborted=0

    trap 'aborted=1; if [ -n "$active_pid" ]; then _ns_kill_tree "$active_pid"; fi' INT

    local cmd
    for cmd in "${CMDS[@]}"; do
        [ "$aborted" -eq 1 ] && break
        idx=$((idx + 1))
        local start_sec=$SECONDS
        local skipped=0
        local timed_out=0
        local cmd_rc=0
        local raw_out tmp_out
        raw_out=$(mktemp "/tmp/ns_show_raw.XXXXXX")
        tmp_out=$(mktemp "/tmp/ns_show.XXXXXX")

        local cmd_arr=()
        read -r -a cmd_arr <<< "$cmd"

        if [ "$cmd" = "show --classic" ] && [ -n "${_NS_CACHE_DIR:-}" ] && [ -s "$_NS_CACHE_DIR/show_classic.out" ]; then
            ( cp "$_NS_CACHE_DIR/show_classic.out" "$raw_out" 2>/dev/null ) &
        else
            ( cd "$RUN_CWD" && export PYTHONWARNINGS="ignore::SyntaxWarning" && "${cmd_arr[@]}" </dev/null > "$raw_out" 2>&1 ) &
        fi
        local pid=$!
        active_pid="$pid"

        local i=0
        while kill -0 "$pid" 2>/dev/null; do
            if [ "$aborted" -eq 1 ]; then
                _ns_kill_tree "$pid"
                wait "$pid" 2>/dev/null
                break
            fi
            local elapsed=$((SECONDS - start_sec))
            if [ "$max_wait" -gt 0 ] && [ "$elapsed" -ge "$max_wait" ]; then
                _ns_kill_tree "$pid"
                wait "$pid" 2>/dev/null
                timed_out=1
                break
            fi
            local char="${spin:$((i % 4)):1}"
            if [ "$has_tty" -eq 1 ]; then
                local t_lbl="${elapsed}s"
                [ "$max_wait" -gt 0 ] && t_lbl="${elapsed}s/${max_wait}s"
                if [ "$elapsed" -ge 180 ]; then
                    { printf "\r\033[33m  [%d/%d] [%s] Running: %-24s (%s -- slow, press 's' to skip)\033[0m   " "$idx" "$TOTAL" "$char" "$cmd" "$t_lbl" >/dev/tty; } 2>/dev/null || true
                else
                    { printf "\r  [%d/%d] [%s] Running: %-24s (%s) [press 's' to skip]   " "$idx" "$TOTAL" "$char" "$cmd" "$t_lbl" >/dev/tty; } 2>/dev/null || true
                fi
                local key=""
                if read -r -s -n 1 -t 0.25 key </dev/tty 2>/dev/null; then
                    if [ "$key" = "s" ] || [ "$key" = "S" ]; then
                        _ns_kill_tree "$pid"
                        wait "$pid" 2>/dev/null
                        skipped=1
                        break
                    fi
                fi
            else
                sleep 0.05
            fi
            i=$((i + 1))
        done

        active_pid=""
        if [ "$aborted" -eq 1 ]; then
            rm -f "$raw_out" "$tmp_out"
            _ns_tty "\n[!] nsshow aborted by Ctrl+C."
            trap - INT
            return 130
        fi

        if [ "$skipped" -eq 0 ] && [ "$timed_out" -eq 0 ]; then
            wait "$pid" 2>/dev/null
            cmd_rc=$?
        fi

        local total_elapsed=$((SECONDS - start_sec))

        local upstream_err=0
        if [ "$skipped" -eq 0 ] && [ "$timed_out" -eq 0 ]; then
            if [ -s "$raw_out" ]; then
                LC_ALL=C grep -a -vE "SyntaxWarning:|sdx_matched_bug_report" "$raw_out" | _ns_strip_ansi > "$tmp_out"
                if [ "$cmd" = "show --classic" ] && [ -n "${_NS_CACHE_DIR:-}" ] && [ -d "$_NS_CACHE_DIR" ] && [ ! -s "$_NS_CACHE_DIR/show_classic.out" ] && [ -s "$tmp_out" ]; then
                    cp "$tmp_out" "$_NS_CACHE_DIR/show_classic.out" 2>/dev/null || true
                fi
            fi
            if [ -s "$tmp_out" ] && grep -q "Traceback (most recent call last):" "$tmp_out" 2>/dev/null; then
                upstream_err=1
                local err_tail
                err_tail=$(grep -v '^[[:space:]]*$' "$tmp_out" 2>/dev/null | tail -n 1)
                {
                    echo "[UPSTREAM SHOW BUG] '$cmd' crashed inside the server's show binary (not a bundle error)."
                    echo "  Exception : ${err_tail:-Python Traceback}"
                    echo "  Note      : Full traceback truncated cleanly by nsshow wrapper."
                } > "$tmp_out"
            fi
            if [ ! -s "$tmp_out" ]; then
                local raw_sz
                raw_sz=$(wc -c < "$raw_out" 2>/dev/null | tr -d ' ')
                echo "[NO OUTPUT from '$cmd' | rc=$cmd_rc | raw_bytes=${raw_sz:-0} | cwd=$RUN_CWD | bin=$show_bin]" > "$tmp_out"
            fi
        fi
        rm -f "$raw_out"

        # Console folder-rename guard: stop repeating 'Pattern not found' across all 8 ADM checks
        if [ "$BTYPE" = "ADM" ] && [ "$idx" -eq 1 ] && [ "$skipped" -eq 0 ] && [ "$timed_out" -eq 0 ] && grep -qi "Pattern not found for 'NetScaler_ADM'" "$tmp_out" 2>/dev/null; then
            {
                echo "================================================================================"
                echo ">>> COMMAND: $cmd"
                echo "================================================================================"
                cat "$tmp_out"
                echo ""
                echo "[GUARD] 'show --adm' requires standard NetScaler_ADM/Console folder naming."
                echo "        Skipping remaining --adm subcommands to avoid repeated errors."
                echo "        Use native toolkit commands (mpshealth, mpsdb, mpslic, mpstelem, mpsinv, mpscve)."
                echo ""
            } >> "$OUTFILE"
            rm -f "$tmp_out"
            _ns_tty "$(printf '\r  [%d/%d] [GUARD] show --adm skipped (renamed folder); using native mps* checks.\n' "$idx" "$TOTAL")"
            break
        fi

        {
            echo "================================================================================"
            echo ">>> COMMAND: $cmd"
            echo "================================================================================"
            if [ "$skipped" -eq 1 ]; then
                echo "[SKIPPED BY USER after ${total_elapsed}s]"
            elif [ "$timed_out" -eq 1 ]; then
                echo "[TIMED OUT after ${total_elapsed}s (limit: ${max_wait}s; override via NS_SHOW_TIMEOUT=<sec>)]"
            else
                cat "$tmp_out"
            fi
            echo ""
        } >> "$OUTFILE"
        rm -f "$tmp_out"

        if [ "$has_tty" -eq 1 ]; then
            if [ "$skipped" -eq 1 ]; then
                { printf "\r  [%d/%d] [SKIP]    %-24s (skipped at %ds)                      \n" "$idx" "$TOTAL" "$cmd" "$total_elapsed" >/dev/tty; } 2>/dev/null || true
            elif [ "$timed_out" -eq 1 ]; then
                { printf "\r  [%d/%d] [TIMEOUT] %-24s (killed at %ds)                       \n" "$idx" "$TOTAL" "$cmd" "$total_elapsed" >/dev/tty; } 2>/dev/null || true
            elif [ "$upstream_err" -eq 1 ]; then
                { printf "\r  [%d/%d] [UPSTREAM] %-23s (show crash caught at %ds)           \n" "$idx" "$TOTAL" "$cmd" "$total_elapsed" >/dev/tty; } 2>/dev/null || true
            else
                { printf "\r  [%d/%d] [DONE]    %-24s (%ds)                                  \n" "$idx" "$TOTAL" "$cmd" "$total_elapsed" >/dev/tty; } 2>/dev/null || true
            fi
        fi
    done
    trap - INT

    [ "$show_quiet" != "1" ] && _ns_tty "\n[*] Phase 2 complete. Saved to: $OUTFILE"
    if [ "$NO_PROMPT" -eq 0 ] && [ "$has_tty" -eq 1 ] && [ -t 1 ] && [ "${_NS_REC_ACTIVE:-0}" != "1" ]; then
        local open_choice=""
        read -r -p "Open $OUTFILE in less now? [y/N] ('/>>>' jumps sections, 'q' quits): " open_choice </dev/tty 2>/dev/null || open_choice=""
        if [[ "$open_choice" =~ ^[Yy]$ ]]; then
            less -SR "$OUTFILE"
        fi
    fi
}

# --------------------------------------------------------------------
# 1b. KNOWN ESCALATION FINGERPRINT SCANNER (nsfp -- CACHED FOR NSDEEP)
# --------------------------------------------------------------------
nsfp() {
    local MODE="human"
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                echo "Usage: nsfp [--scorecard]"
                echo ""
                echo "What it does:"
                echo "  Single-pass offline scanner for high-signal escalation fingerprints across"
                echo "  ADC/BLX, SDX, Console (ADM), Console Agent, Backups, and standalone ns.conf:"
                echo "    - B1  : 0-byte .nshostuuid/.F1.key/.F2.key + certKey \"\" + KEK creation errors"
                echo "    - B2  : MPRD loopback closed-port RST storm ('Limiting closed port RST ... to 199')"
                echo "    - B3  : Analytics-profile loop (>20 af_collector_rest_ / -transport rest)"
                echo "    - B4  : Azure VPX mcevfN pciX bus swap across messages* (+ peer re-init tell)"
                echo "    - B5  : AWS VPX cloud-ha-daemon.log* PIP->ENI flip & SigV4 AuthFailure"
                echo "    - B6  : Console ISSU dual-primary ('start ns migration' with zero -syncvlan)"
                echo "    - B7  : SDX factory var/mps/svm.conf truncated 'ifconfi' / missing 169.254.0.10"
                echo "    - B8  : SDX LAS invalid token -> 1-Mbps throttle (New THPT Limit: 1 / = 1)"
                echo "    - B9  : SDX OOS classifier (Sig A real VPX vs Sig B 127.0.0.1:5555) & force_stop"
                echo "    - B10 : Console port-80 NITRO licence deadlock (+ errorcode 1125)"
                echo "    - B11 : Console evergreen asset disabled (NSConsoleAssetDelivery.json)"
                echo "    - B12 : Gateway username shell-injection (IFS/curl/LogonPoint/a/INDEX:)"
                echo "    - B13 : GUI backup download >8 MB HTTP 500 (filedownload.*ns_sys_backup.* 500)"
                echo "    - B14 : OAuth state Base64 decode interop ('OAUTH: base64 decode of state failed')"
                echo "    - B15 : Built-in AppFW endpoint protection (APPFW_SCHEMA_VALUE_INCORRECT + wafProtection)"
                echo "    - Plus: LAS expiry auto-reboot, SAML wrong authnProfile owner, portAllocFailed vs"
                echo "            portAllocExceed, MPRD nsconfigd/nsnetsvc crash loop & NTP silent-blindness"
                echo ""
                echo "Options:"
                echo "  --scorecard  Emit machine-readable CRIT|/WARN| lines (caches output for nsdeep)."
                return 0
                ;;
            --scorecard) MODE="scorecard" ;;
        esac
    done

    _ns_ctx || return 1

    # Fast cache hit inside nsdeep (zero duplicate log scans)
    if [ -n "${_NS_CACHE_DIR:-}" ] && [ -d "$_NS_CACHE_DIR" ]; then
        if [ "$MODE" = "scorecard" ] && [ -f "$_NS_CACHE_DIR/nsfp_sc" ]; then
            cat "$_NS_CACHE_DIR/nsfp_sc"
            return 0
        elif [ "$MODE" = "human" ] && [ -f "$_NS_CACHE_DIR/nsfp_out" ]; then
            cat "$_NS_CACHE_DIR/nsfp_out" | _nspage
            return 0
        fi
    fi

    local BROOT="$_NS_ROOT" BTYPE="$_NS_TYPE" CONF="${_NS_CONF:-}" SHOWCMDS="${_NS_SHOWCMDS:-}"
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    local fp_crit=() fp_warn=() fp_info=()
    _fp_add() {
        local sev="$1" tag="$2" msg="$3" evid="${4:-}"
        local full="[$tag] $msg"
        [ "$sev" = "CRIT" ] && fp_crit+=("${full}${evid:+ | Evidence: $evid}")
        [ "$sev" = "WARN" ] && fp_warn+=("${full}${evid:+ | Evidence: $evid}")
        [ "$sev" = "INFO" ] && fp_info+=("${full}${evid:+ | Evidence: $evid}")
    }

    local cfg_dir=""
    if [ -d "$BROOT/nsconfig" ]; then
        cfg_dir="$BROOT/nsconfig"
    elif [ -n "$CONF" ] && [ "$(basename "$(dirname "$CONF")")" = "nsconfig" ]; then
        cfg_dir=$(dirname "$CONF")
    fi

    # --- Static Config & Flash Checks (B1, B3, B6 pre-flag) ---
    local has_syncvlan=0
    if [ -n "$CONF" ] && [ -r "$CONF" ]; then
        local cf_stats af_dupes=0 af_coll=0 empty_ck=0
        cf_stats=$(awk '
            { gsub(/\r/, "") }
            /^[ \t]*(#|$)/ { next }
            {
                low = tolower($0)
                if (low ~ /^add[ \t]+analytics[ \t]+profile[ \t]+af_collector_rest_/) afd++
                if (low ~ /^add[ \t]+appflow[ \t]+collector[ \t]+/ && low ~ /-transport[ \t]+rest/) afc++
                if (low ~ /^add[ \t]+ssl[ \t]+certkey[ \t]+/ && $0 ~ /[ \t]+""([ \t]|$)/ && low !~ /-passcrypt|-encrypted|-kek/) eck++
                if (low ~ /-syncvlan[ \t]+/) sv = 1
            }
            END { printf "%d|%d|%d|%d\n", afd+0, afc+0, eck+0, sv+0 }
        ' "$CONF" 2>/dev/null)
        IFS='|' read -r af_dupes af_coll empty_ck has_syncvlan <<< "$cf_stats"
        af_dupes=${af_dupes:-0}; af_coll=${af_coll:-0}; empty_ck=${empty_ck:-0}; has_syncvlan=${has_syncvlan:-0}

        if [ "$af_dupes" -gt 20 ]; then
            _fp_add CRIT "B3-AF-LOOP" "Analytics-profile config loop: $af_dupes duplicate af_collector_rest_ lines in ns.conf (/var full & reboot-loop risk)"
        elif [ "$af_coll" -gt 0 ]; then
            _fp_add WARN "B3-AF-REST" "Deprecated 'add appflow collector -transport rest' present ($af_coll line(s); analytics-profile loop trigger)"
        fi
        if [ "$empty_ck" -gt 0 ]; then
            _fp_add CRIT "B1-KEK-EMPTY" "$empty_ck certKey line(s) saved with literal empty passphrase \"\" (check 0-byte .nshostuuid / KEK fragments)"
        fi
    fi

    # B1: 0-byte .nshostuuid / .F1.key / .F2.key in shell/ls_lRtrp_flash.out or local nsconfig/
    local z_keys=""
    if [ -r "$sroot/shell/ls_lRtrp_flash.out" ]; then
        z_keys=$(awk '
            { gsub(/\r/, "") }
            /^\/flash\/nsconfig(\/.*)?:$/ { in_nsc=1; next }
            in_nsc && /^$/ { in_nsc=0; next }
            in_nsc && /^\// { in_nsc=0 }
            in_nsc && ($NF == ".nshostuuid" || $NF == ".F1.key" || $NF == ".F2.key") && $5 == "0" {
                out = out (out ? ", " : "") $NF
            }
            END { print out }
        ' "$sroot/shell/ls_lRtrp_flash.out" 2>/dev/null)
    fi
    if [ -n "$cfg_dir" ]; then
        local kf
        for kf in .nshostuuid .F1.key .F2.key; do
            if [ -f "$cfg_dir/$kf" ] && [ ! -s "$cfg_dir/$kf" ]; then
                case ", $z_keys," in *", $kf,"*) ;; *) z_keys="${z_keys:+${z_keys}, }${kf}" ;; esac
            fi
        done
    fi
    [ -n "$z_keys" ] && _fp_add CRIT "B1-ZERO-KEY" "0-byte host/KEK file(s) detected: $z_keys (causes certKey \"\" save & HA desync on reboot)"

    # B12: Extensionless LogonPoint/a file on disk or in ls_lRtrp*.out
    local lp_a_hit=""
    if [ -f "$sroot/var/netscaler/logon/LogonPoint/a" ] || [ -f "$sroot/netscaler/logon/LogonPoint/a" ]; then
        lp_a_hit="LogonPoint/a present on filesystem"
    else
        local lsf
        for lsf in "$sroot/shell/ls_lRtrp.out" "$sroot/shell/ls_lRtrp_var.out"; do
            [ -r "$lsf" ] || continue
            if awk '
                { gsub(/\r/, "") }
                /^\/var\/netscaler\/logon\/LogonPoint:$/ { in_lp=1; next }
                in_lp && /^$/ { in_lp=0; next }
                in_lp && /^\/.*:$/ { in_lp=0 }
                in_lp && $NF == "a" && $1 ~ /^-/ { found=1; exit }
                END { exit (found ? 0 : 1) }
            ' "$lsf" 2>/dev/null; then
                lp_a_hit="LogonPoint/a listed in $(basename "$lsf")"
                break
            fi
        done
    fi
    [ -n "$lp_a_hit" ] && _fp_add CRIT "B12-EXFIL-A" "CRITICAL IOC: $lp_a_hit (tarball staging of /flash/nsconfig)"

    # --- ADC / BLX Runtime Log & showcmds Checks ---
    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then
        if [ -d "$sroot/var/log" ]; then
            local nsl_f=() msg_f=() ha_f=() aws_f=() f
            while IFS= read -r f; do [ -n "$f" ] && nsl_f+=("$f"); done < <(_ns_collect_logs "$sroot/var/log" 3 "ns.log")
            while IFS= read -r f; do [ -n "$f" ] && msg_f+=("$f"); done < <(_ns_collect_logs "$sroot/var/log" 3 "messages")
            while IFS= read -r f; do [ -n "$f" ] && ha_f+=("$f"); done  < <(_ns_collect_logs "$sroot/var/log" 2 "httpaccess.log" "httpaccess-vpn.log")
            while IFS= read -r f; do [ -n "$f" ] && aws_f+=("$f"); done < <(_ns_collect_logs "$sroot/var/log" 2 "cloud-ha-daemon.log")

            local r199_c=0 cfgd_c=0 lexp_c=0
            if [ ${#nsl_f[@]} -gt 0 ]; then
                local nsl_fp
                nsl_fp=$(_ns_zcat "${nsl_f[@]}" | LC_ALL=C cut -c1-450 | LC_ALL=C awk '
                    BEGIN { kek=0; rst199=0; rst_max=0; issu=0; thpt1=0; inj=0; ob64=0; afws=0; lexp=0; sown=0; paf=0; pae=0; cfgd=0; nsvc=0; nssync=0; preinit=0 }
                    {
                        gsub(/\r/, "")
                        low = tolower($0)
                        if (index($0, "LOGIN_FAILED") > 0) {
                            if (index($0, "${IFS}") > 0 || $0 ~ /;(curl|fetch|wget|tar|sh|bash)/ || index($0, "LogonPoint/a") > 0 || $0 ~ /pitboss.*NSPPE/ || $0 ~ /\|[ \t]*(sh|bash)/) {
                                inj++; inj_ex = substr($0, 1, 180)
                            }
                            next
                        }
                        if (index($0, "CMD_EXECUTED") > 0) {
                            if ($0 ~ /Command "start ns migration".*Status "Success"/) { issu++; issu_ex = substr($0, 1, 160) }
                            next
                        }
                        if (low ~ /ns_get_kek_fragments|ns_generate_kek\(\)/) { kek++; kek_ex = substr($0, 1, 160) }
                        if (match($0, /Limiting closed port RST response from [0-9]+ to 199/)) {
                            rst199++
                            ms = substr($0, RSTART, RLENGTH)
                            gsub(/[^0-9]/, " ", ms); sub(/^[ \t]+/, "", ms); split(ms, ma, /[ \t]+/)
                            if ((ma[1]+0) > rst_max) rst_max = ma[1] + 0
                        }
                        if ($0 ~ /platformLicensedThroughput[ \t]*=[ \t]*1([^0-9]|$)/) { thpt1++; t1_ex = substr($0, 1, 160) }
                        if (low ~ /oauth:[ \t]*base64 decode of state failed/) { ob64++; ob64_ex = substr($0, 1, 160) }
                        if (index($0, "APPFW_SCHEMA_VALUE_INCORRECT") > 0) { afws++; afws_ex = substr($0, 1, 180) }
                        if (low ~ /nscfe_licenseexp_timer_handler/) { lexp++; lexp_ex = substr($0, 1, 160) }
                        if (low ~ /not authorized to access session created by/) { sown++; sown_ex = substr($0, 1, 160) }
                        if (index($0, "TRAP_DROPPED") > 0 || index($0, "PORT-ALLOC") > 0) {
                            if (low ~ /portallocfailed/) paf++
                            if (low ~ /portallocexceed|port-alloc-exceed/) pae++
                        }
                        if (low ~ /nsconfigd/ && low ~ /signal 11/) cfgd++
                        if (low ~ /nsnetsvc/ && low ~ /signal 6/) nsvc++
                        if (index($0, "NSSYNC: Clear config failed") > 0) nssync++
                        if (index($0, "InitDueToRequestFrom HA peer node") > 0) preinit++
                    }
                    END {
                        printf "S|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d\n", kek, rst199, rst_max, issu, thpt1, inj, ob64, afws, lexp, sown, paf, pae, cfgd, nsvc, nssync, preinit
                        if (kek_ex != "") printf "E|KEK|%s\n", kek_ex
                        if (issu_ex != "") printf "E|ISSU|%s\n", issu_ex
                        if (t1_ex != "") printf "E|T1|%s\n", t1_ex
                        if (inj_ex != "") printf "E|INJ|%s\n", inj_ex
                        if (ob64_ex != "") printf "E|OB64|%s\n", ob64_ex
                        if (afws_ex != "") printf "E|AFWS|%s\n", afws_ex
                        if (lexp_ex != "") printf "E|LEXP|%s\n", lexp_ex
                        if (sown_ex != "") printf "E|SOWN|%s\n", sown_ex
                    }
                ')
                local kek_c rmax issu_c t1_c inj_c ob64_c afws_c sown_c paf_c pae_c nsvc_c nss_c prei_c
                IFS='|' read -r _ kek_c r199_c rmax issu_c t1_c inj_c ob64_c afws_c lexp_c sown_c paf_c pae_c cfgd_c nsvc_c nss_c prei_c <<< "$(echo "$nsl_fp" | grep '^S|' | head -n 1)"
                [ "${kek_c:-0}" -gt 0 ]  && _fp_add CRIT "B1-KEK-FAIL" "KEK creation failed ($kek_c hit(s) in ns.log*)" "$(echo "$nsl_fp" | awk -F'|' '$1=="E" && $2=="KEK" {sub(/^E\|KEK\|/,"");print;exit}')"
                [ "${r199_c:-0}" -gt 0 ] && _fp_add CRIT "B2-RST-STORM" "Loopback closed-port RST storm: $r199_c throttle hit(s) (peak ${rmax}/sec clamped to 199)"
                [ "${issu_c:-0}" -gt 0 ] && [ "$has_syncvlan" -eq 0 ] && _fp_add CRIT "B6-ISSU-NOSV" "Console ISSU dual-primary trap: 'start ns migration' ran ($issu_c hit(s)) with NO -syncvlan in ns.conf"
                [ "${t1_c:-0}" -gt 0 ]   && _fp_add CRIT "B8-THPT-1" "SDX LAS invalid-token throttle: platformLicensedThroughput=1 ($t1_c hit(s) -- drops inbound HA heartbeats)"
                [ "${inj_c:-0}" -gt 0 ]  && _fp_add CRIT "B12-CMD-INJ" "Active Gateway username shell-injection payload(s) in LOGIN_FAILED ($inj_c hit(s))" "$(echo "$nsl_fp" | awk -F'|' '$1=="E" && $2=="INJ" {sub(/^E\|INJ\|/,"");print;exit}')"
                [ "${ob64_c:-0}" -gt 0 ] && _fp_add WARN "B14-OAUTH-B64" "OAuth state Base64 decode failure ($ob64_c hit(s) -- IdP URL-safe vs standard Base64 padding interop)"
                if [ "${afws_c:-0}" -gt 0 ]; then
                    local wp_note=""
                    if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
                        wp_note=$(awk 'tolower($0) ~ /wafprotection/ { gsub(/\r/, ""); gsub(/^[ \t]+/, ""); print; exit }' "$SHOWCMDS" 2>/dev/null)
                    fi
                    _fp_add WARN "B15-WAF-EP" "Built-in AppFW endpoint block: APPFW_SCHEMA_VALUE_INCORRECT ($afws_c hit(s)${wp_note:+; $wp_note}) -- relax single URL via -restValidation before disabling wafProtection"
                fi
                [ "${lexp_c:-0}" -gt 0 ] && _fp_add CRIT "GEM-LAS-REBOOT" "LAS expiry auto-reboot trigger (nscfe_licenseexp_timer_handler: $lexp_c hit(s) -- NOT a kernel crash)"
                [ "${sown_c:-0}" -gt 0 ] && _fp_add WARN "GEM-SAML-OWNER" "SAML wrong authnProfile owner: 'not authorized to access session created by' ($sown_c hit(s))"
                if [ "${paf_c:-0}" -gt 0 ]; then
                    _fp_add CRIT "GEM-PORTALLOC" "Real ephemeral port exhaustion: portAllocFailed ($paf_c hit(s); check 'show portallocation -protocol 0' for UDP)"
                elif [ "${pae_c:-0}" -gt 0 ]; then
                    _fp_add INFO "GEM-PA-EXCEED" "PORT-ALLOC-EXCEED trap spam ($pae_c hit(s)) with 0 portAllocFailed (unset-threshold alert flood)"
                fi
                if [ "${cfgd_c:-0}" -gt 0 ] && [ "${nsvc_c:-0}" -gt 0 ]; then
                    _fp_add CRIT "GEM-MPRD-MGMT" "MPRD mgmt-daemon crash loop: nsconfigd sig11 ($cfgd_c) + nsnetsvc sig6 ($nsvc_c)$([ "${nss_c:-0}" -gt 0 ] && echo " + NSSYNC Clear config failed ($nss_c)")"
                fi
                [ "${prei_c:-0}" -ge 5 ] && _fp_add WARN "B4-PEER-REINIT" "Peer re-init flood: InitDueToRequestFrom HA peer node ($prei_c hits -- check peer Azure mcevf PCI bus swap!)"
            fi

            if [ ${#msg_f[@]} -gt 0 ]; then
                local msg_fp
                msg_fp=$(_ns_zcat "${msg_f[@]}" | LC_ALL=C cut -c1-450 | LC_ALL=C awk '
                    BEGIN { r199=0; rmax=0; cfgd=0; nsvc=0; lexp=0 }
                    {
                        gsub(/\r/, "")
                        if (index($0, "LOGIN_FAILED") > 0) next
                        low = tolower($0)
                        if (match($0, /Limiting closed port RST response from [0-9]+ to 199/)) {
                            r199++
                            ms = substr($0, RSTART, RLENGTH)
                            gsub(/[^0-9]/, " ", ms); sub(/^[ \t]+/, "", ms); split(ms, ma, /[ \t]+/)
                            if ((ma[1]+0) > rmax) rmax = ma[1] + 0
                        }
                        if (match(low, /mcevf[0-9]+/)) {
                            nic = substr(low, RSTART, RLENGTH)
                            if (match(low, /pci[0-9]+/)) {
                                bus = substr(low, RSTART, RLENGTH)
                                if (!(nic in first_bus)) {
                                    first_bus[nic] = bus
                                } else if (last_bus[nic] != bus && first_bus[nic] != bus) {
                                    swapped[nic] = first_bus[nic] " <-> " bus
                                }
                                last_bus[nic] = bus
                            }
                        }
                        if (low ~ /nsconfigd/ && low ~ /signal 11/) cfgd++
                        if (low ~ /nsnetsvc/ && low ~ /signal 6/) nsvc++
                        if (low ~ /nscfe_licenseexp_timer_handler/) lexp++
                    }
                    END {
                        printf "S|%d|%d|%d|%d|%d\n", r199, rmax, cfgd, nsvc, lexp
                        for (n in swapped) printf "SWAP|%s|%s\n", n, swapped[n]
                    }
                ')
                local mr199 mrmax mcfgd mnsvc mlexp mswaps
                IFS='|' read -r _ mr199 mrmax mcfgd mnsvc mlexp <<< "$(echo "$msg_fp" | grep '^S|' | head -n 1)"
                mswaps=$(echo "$msg_fp" | awk -F'|' '$1=="SWAP" { out = out (out ? ", " : "") $2 " (" $3 ")" } END { print out }')
                if [ -n "$mswaps" ]; then
                    _fp_add CRIT "B4-AZURE-VF" "Azure Accelerated Networking mcevf PCI bus swap detected in messages*: $mswaps (one-way HA/traffic loss until node reboot!)"
                fi
                if [ "${mr199:-0}" -gt 0 ] && [ "${r199_c:-0}" -eq 0 ]; then
                    _fp_add CRIT "B2-RST-STORM" "Loopback closed-port RST storm in messages*: $mr199 throttle hit(s) (peak ${mrmax}/sec clamped to 199)"
                fi
                if [ "${mcfgd:-0}" -gt 0 ] && [ "${mnsvc:-0}" -gt 0 ] && [ "${cfgd_c:-0}" -eq 0 ]; then
                    _fp_add CRIT "GEM-MPRD-MGMT" "MPRD mgmt-daemon crash loop in messages*: nsconfigd sig11 ($mcfgd) + nsnetsvc sig6 ($mnsvc)"
                fi
                if [ "${mlexp:-0}" -gt 0 ] && [ "${lexp_c:-0}" -eq 0 ]; then
                    _fp_add CRIT "GEM-LAS-REBOOT" "LAS expiry auto-reboot trigger in messages* (nscfe_licenseexp_timer_handler: $mlexp hit(s))"
                fi
            fi

            if [ ${#ha_f[@]} -gt 0 ]; then
                local ha_fp
                ha_fp=$(_ns_zcat "${ha_f[@]}" | LC_ALL=C cut -c1-450 | LC_ALL=C awk '
                    {
                        gsub(/\r/, "")
                        if (index($0, "INDEX:") > 0) { idx_c++; idx_ex = substr($0, 1, 160) }
                        if ($0 ~ /filedownload.*ns_sys_backup.* 500 /) { bkp500++; bkp_ex = substr($0, 1, 180) }
                    }
                    END {
                        printf "S|%d|%d\n", idx_c+0, bkp500+0
                        if (idx_ex != "") printf "IDX|%s\n", idx_ex
                        if (bkp_ex != "") printf "BKP|%s\n", bkp_ex
                    }
                ')
                local hidx hbkp
                IFS='|' read -r _ hidx hbkp <<< "$(echo "$ha_fp" | grep '^S|' | head -n 1)"
                [ "${hidx:-0}" -gt 0 ] && _fp_add CRIT "B12-INDEX-IOC" "CRITICAL HTTP IOC: INDEX: marker in httpaccess*.log* ($hidx hit(s))"
                [ "${hbkp:-0}" -gt 0 ] && _fp_add WARN "B13-BKP-500" "GUI backup download HTTP 500 ($hbkp hit(s) on filedownload/ns_sys_backup -- check >8 MB GUI download limit)"
            fi

            if [ ${#aws_f[@]} -gt 0 ]; then
                local aws_fp
                aws_fp=$(_ns_zcat "${aws_f[@]}" | LC_ALL=C cut -c1-400 | LC_ALL=C awk '
                    BEGIN { saw_pip=0; flip=0; authf=0 }
                    {
                        gsub(/\r/, "")
                        if ($0 ~ /AWS HA type is PIP/) saw_pip = 1
                        if ($0 ~ /AWS HA type is ENI/ && saw_pip) flip = 1
                        if ($0 ~ /AuthFailure/ && $0 ~ /DescribeInstances|EC2|SigV4|token/) authf++
                    }
                    END { printf "%d|%d\n", flip, authf }
                ')
                local aflip aauth
                IFS='|' read -r aflip aauth <<< "$aws_fp"
                if [ "${aflip:-0}" -eq 1 ] || [ "${aauth:-0}" -gt 0 ]; then
                    _fp_add CRIT "B5-AWS-HA" "AWS cloud-ha-daemon defect: PIP->ENI flip=${aflip:-0} | AuthFailure=${aauth:-0} (check NTP/clock skew >300s vs AWS SigV4!)"
                fi
            fi
        fi

        if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ] && grep -qi "show ns laslicense" "$SHOWCMDS" 2>/dev/null; then
            local las_dte
            las_dte=$(_ns_showcmd_section "$SHOWCMDS" "show ns laslicense" | awk -F':' 'tolower($1) ~ /daystoexpiration/ { gsub(/[^0-9-]/, "", $2); print $2; exit }')
            if [ -n "$las_dte" ] && [ "$las_dte" -le 30 ] 2>/dev/null; then
                _fp_add CRIT "GEM-LAS-EXP" "LAS license DaysToExpiration=${las_dte} day(s) (appliance auto-reboots unlicensed on expiry!)"
            fi
        fi

        local ntpd_etc=0 nsc_ntp_srv=0 ntpq_blind=""
        if _ns_has_glob "$sroot/shell/ps-alux*" || _ns_has_glob "$sroot/shell/ps-aux*"; then
            grep -qE "ntpd[[:space:]].*-c[[:space:]]+/etc/ntp\.conf" "$sroot"/shell/ps-alux* "$sroot"/shell/ps-aux* 2>/dev/null && ntpd_etc=1
        fi
        [ -r "$sroot/nsconfig/ntp.conf" ] && grep -qE "^[[:space:]]*(server|pool)[[:space:]]+" "$sroot/nsconfig/ntp.conf" 2>/dev/null && nsc_ntp_srv=1
        local nq_f
        for nq_f in "$sroot/shell/ntpq-npcrv.out" "$sroot/shell/ntpq-pn.out" "$sroot/shell/ntpq-p.out"; do
            [ -s "$nq_f" ] || continue
            if grep -qE "reftime=\(no time\)|No association ID" "$nq_f" 2>/dev/null; then
                ntpq_blind="$(basename "$nq_f")"
                break
            fi
        done
        if [ "$ntpd_etc" -eq 1 ] && [ "$nsc_ntp_srv" -eq 1 ]; then
            _fp_add WARN "C6-NTP-BLIND" "NTP silent-blindness: ntpd runs with serverless '/etc/ntp.conf' while nsconfig/ntp.conf has server(s)${ntpq_blind:+ ($ntpq_blind never synced)}"
        elif [ -n "$ntpq_blind" ]; then
            _fp_add WARN "C6-NTP-NOSYNC" "NTP never synced: reftime=(no time) / No association IDs in $ntpq_blind"
        fi
    fi

    # --- SDX / Console (ADM) Checks (B7, B8, B9, B10, B11) ---
    if [ "$BTYPE" = "SDX" ] || [ "$BTYPE" = "ADM" ]; then
        if [ "$BTYPE" = "SDX" ]; then
            local svm_cf=""
            [ -r "$sroot/var/mps/svm.conf" ] && svm_cf="$sroot/var/mps/svm.conf"
            [ -z "$svm_cf" ] && [ -r "$BROOT/var/mps/svm.conf" ] && svm_cf="$BROOT/var/mps/svm.conf"
            if [ -n "$svm_cf" ]; then
                local svm_bad=""
                grep -qE '(^|[[:space:]])ifconfi([^g]|$)' "$svm_cf" 2>/dev/null && svm_bad="truncated 'ifconfi'"
                grep -q "169\.254\.0\.10" "$svm_cf" 2>/dev/null || svm_bad="${svm_bad:+${svm_bad} + }missing 169.254.0.10"
                [ -n "$svm_bad" ] && _fp_add CRIT "B7-SVM-CONF" "SDX factory var/mps/svm.conf defect: $svm_bad (breaks SVM<->Dom0 internal API)"
            fi
        fi

        if [ "$BTYPE" = "ADM" ]; then
            local ad_jf=""
            if [ -s "$sroot/var/mps/asset_delivery/assets_package/assets/NSConsoleAssetDelivery.json" ]; then
                ad_jf="$sroot/var/mps/asset_delivery/assets_package/assets/NSConsoleAssetDelivery.json"
            elif [ -s "$sroot/var/mps/asset_delivery/NSConsoleAssetDelivery.json" ]; then
                ad_jf="$sroot/var/mps/asset_delivery/NSConsoleAssetDelivery.json"
            fi
            if [ -n "$ad_jf" ]; then
                local ad_dis=0
                ad_dis=$(awk '/"(enabled|is_enabled|asset_delivery_enabled|ui_visible)"[ \t]*:[ \t]*false/ { c++ } END { print c+0 }' "$ad_jf" 2>/dev/null)
                [ "${ad_dis:-0}" -gt 0 ] && _fp_add WARN "B11-ASSET-OFF" "Console evergreen asset delivery disabled ($ad_dis false flag(s) in NSConsoleAssetDelivery.json)"
            fi
        fi

        local mlog="$sroot/var/mps/log"
        if [ -d "$mlog" ]; then
            local mcfg_f=() minv_f=() msvc_f=() mf
            while IFS= read -r mf; do [ -n "$mf" ] && mcfg_f+=("$mf"); done < <(_ns_collect_logs "$mlog" 2 "mps_config.log")
            while IFS= read -r mf; do [ -n "$mf" ] && minv_f+=("$mf"); done < <(_ns_collect_logs "$mlog" 2 "mps_inventory.log")
            while IFS= read -r mf; do [ -n "$mf" ] && msvc_f+=("$mf"); done < <(_ns_collect_logs "$mlog" 2 "mps_service.log")

            if [ ${#mcfg_f[@]} -gt 0 ]; then
                local mc_stat
                mc_stat=$(_ns_zcat "${mcfg_f[@]}" | LC_ALL=C cut -c1-450 | LC_ALL=C awk '
                    {
                        low = tolower($0)
                        if (low ~ /new thpt limit:[ \t]*1([^0-9]|$)/ || low ~ /throughput_limit[ \t]*=[ \t]*["\047]?1["\047]?([^0-9]|$)/) th++
                        if (low ~ /http:\/\/[^ \t\/]+:80\/|http:\/\/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/nitro\//) p80++
                        if (low ~ /system unlicensed|appliance is unlicensed|not licensed/) ul++
                        if (low ~ /errorcode["\047 ]*[:=][ \t]*1125([^0-9]|$)/) e1125++
                    }
                    END { printf "%d|%d|%d|%d\n", th+0, p80+0, ul+0, e1125+0 }
                ')
                local m_th m_p80 m_ul m_1125
                IFS='|' read -r m_th m_p80 m_ul m_1125 <<< "$mc_stat"
                [ "${m_th:-0}" -gt 0 ]   && _fp_add CRIT "B8-SDX-THPT1" "SDX LAS invalid-token 1-Mbps throttle in mps_config.log* ($m_th hit(s): New THPT Limit: 1)"
                [ "${m_p80:-0}" -gt 0 ] && [ "${m_ul:-0}" -gt 0 ] && _fp_add CRIT "B10-PORT80-DL" "Console port-80 NITRO licence deadlock (HTTP:80=$m_p80 + 'system unlicensed'=$m_ul in mps_config.log*)"
                [ "${m_1125:-0}" -gt 0 ] && _fp_add WARN "B10-ERR-1125" "NITRO errorcode 1125 in mps_config.log* ($m_1125 hit(s) -- unlicensed/reboot-required)"
            fi
            if [ ${#minv_f[@]} -gt 0 ]; then
                local oos_stat oa ob
                oos_stat=$(_ns_zcat "${minv_f[@]}" | LC_ALL=C awk '
                    /OOS Reason:/ { if ($0 ~ /127\.0\.0\.1[,: ]+5555/) b++; else a++ }
                    END { printf "%d|%d\n", a+0, b+0 }
                ')
                IFS='|' read -r oa ob <<< "$oos_stat"
                [ "${oa:-0}" -gt 0 ] && _fp_add WARN "B9-OOS-A" "Real VPX OOS events in mps_inventory.log*: $oa hit(s) (run 'mpsinv')"
                [ "${ob:-0}" -gt 0 ] && _fp_add INFO "B9-OOS-B" "Localhost 127.0.0.1:5555 fake/SVM-side OOS events in mps_inventory.log*: $ob hit(s) (NOT a VPX outage)"
            fi
            if [ ${#msvc_f[@]} -gt 0 ]; then
                local fstop_c
                fstop_c=$(LC_ALL=C zgrep -hcE "action=(force_stop|stop)([^a-zA-Z0-9_]|$)" "${msvc_f[@]}" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                [ "${fstop_c:-0}" -gt 0 ] && _fp_add WARN "B9-FORCE-STOP" "VPX stop/force_stop API call(s) logged in mps_service.log*: $fstop_c hit(s) (run 'mpsinv')"
            fi
        fi
    fi

    local sc_buf="" out_buf="" it
    for it in "${fp_crit[@]}"; do sc_buf="${sc_buf}CRIT|${it}"$'\n'; done
    for it in "${fp_warn[@]}"; do sc_buf="${sc_buf}WARN|${it}"$'\n'; done

    out_buf=$(
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  KNOWN ESCALATION FINGERPRINTS [nsfp | $BTYPE]\e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        echo "  Target : $(basename "$BROOT")"
        if [ ${#fp_crit[@]} -eq 0 ] && [ ${#fp_warn[@]} -eq 0 ] && [ ${#fp_info[@]} -eq 0 ]; then
            echo -e "\e[32m  [ALL CLEAR] Zero known escalation fingerprints matched.\e[0m"
        else
            for it in "${fp_crit[@]}"; do echo -e "\e[31m  [CRITICAL] $it\e[0m"; done
            for it in "${fp_warn[@]}"; do echo -e "\e[33m  [WARNING]  $it\e[0m"; done
            for it in "${fp_info[@]}"; do echo "  [INFO]     $it"; done
        fi
        echo ""
    )

    if [ -n "${_NS_CACHE_DIR:-}" ] && [ -d "$_NS_CACHE_DIR" ]; then
        printf '%s' "$sc_buf"  > "$_NS_CACHE_DIR/nsfp_sc"
        printf '%s\n' "$out_buf" > "$_NS_CACHE_DIR/nsfp_out"
    fi

    unset -f _fp_add
    if [ "$MODE" = "scorecard" ]; then
        printf '%s' "$sc_buf"
    else
        printf '%s\n' "$out_buf" | _nspage
    fi
}

# --------------------------------------------------------------------
# 2. MASTER TRIAGE ENGINE (nstriage -- ALL 5 BUNDLES, NO nstriage_save)
# --------------------------------------------------------------------
nstriage() {
    local RUN_SHOW=1
    local SHOW_FAST=0
    local SILENT_END=0
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                echo "Usage: nstriage [-q | -f]"
                echo ""
                echo "What it does:"
                echo "  Runs an automated, strictly read-only Phase 1 silent-killer triage tailored"
                echo "  to the detected bundle type (ADC VPX/MPX, BLX, SDX, Console/ADM, or Agent),"
                echo "  prints an Executive Scorecard (including [TELEMETRY]), auto-saves plain text"
                echo "  to <CASE_NUM>_triage/<Node>/01_nstriage_report.txt, and optionally runs"
                echo "  Phase 2 ('nsshow') into 02_show_triage.txt."
                echo ""
                echo "Options:"
                echo "  (none)         Full Phase 1 + Scorecard + Full Phase 2 'nsshow' + alert."
                echo "  -q, --quick    Quick mode (~5s): Phase 1 + Scorecard + auto-save (skips Phase 2)."
                echo "  -f, --fast     Phase 1 + Fast Phase 2 ('nsshow -f') + alert."
                echo ""
                echo "What Phase 1 Checks Automatically:"
                echo "  - ADC / BLX / MPX : Disk (with Linux LVM wrap join + / fallback), nested MPX cores"
                echo "                      & UNO summaries, core_not_uploaded.out, crash-anchored sweep,"
                echo "                      ARP/MAC chaos, RAM-to-vCPU (FreeBSD + Linux BLX), LAS & legacy .lic,"
                echo "                      HA & unsaved config drift, error_ns.conf/issues_ns.conf, MPX IPMI/"
                echo "                      SMART, quote-aware SSL audit, DOWN entities, AAA/WAF/Monitors."
                echo "  - Console / Agent : Disk & top space hogs, daemons & cores, [TELEMETRY] verdict,"
                echo "    / SDX             DB/PGXL/corruption, LAS/Cloud Connect, Agent tunnel/SDC, CVE,"
                echo "                      and SDX xen.csv reachability + IPMI + Dom0 RAID/xensource."
                echo ""
                echo "Examples:"
                echo "  nstriage -q    -> Rapid 5-second health check & Executive Scorecard"
                echo "  nstriage       -> Full Phase 1 + Phase 2 triage into WinSCP case folder"
                return 0
                ;;
            -q|--quick|--noshow|-n) RUN_SHOW=0 ;;
            -f|--fast)              RUN_SHOW=1; SHOW_FAST=1 ;;
            --silent-end)           SILENT_END=1 ;;
        esac
    done

    _ns_ctx || return 1
    local t_start=$SECONDS
    local OUTDIR
    OUTDIR=$(_ns_case_triage_dir --mkdir)
    local REPORT="$OUTDIR/${_NS_FILE_PREFIX}_01_nstriage_report.txt"
    local TMP_RPT
    TMP_RPT=$(mktemp "/tmp/ns_triage.XXXXXX")

    local SC_CRIT=()
    local SC_WARN=()
    local SC_TELEM=""
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"

    local LNS_TMP=""
    trap '_ns_spin_stop; rm -f "$TMP_RPT" "$LNS_TMP"; trap - INT; return 130' INT
    _step() {
        _ns_spin_start "[nstriage $1] $2"
    }

    # Newest-first active + .0/.1 rotated log lists (strictly read-only, handles .0 + .0.gz)
    local LOG_NS=() LOG_MSG=() LOG_NOT=()
    local lf
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_NS+=("$lf"); done  < <(_ns_list_rotated_logs "$sroot/var/log" "ns.log" 2)
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_MSG+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "messages" 2)
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_NOT+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "notice.log" 2)

    local LOG_SIZE_NOTE=""
    if [ ${#LOG_NS[@]} -gt 0 ] && [ -f "${LOG_NS[0]}" ] && [[ "${LOG_NS[0]}" != *.gz ]]; then
        local l0_sz=0
        case "$(uname -s 2>/dev/null)" in
            FreeBSD|Darwin|OpenBSD|NetBSD) l0_sz=$(stat -f %z "${LOG_NS[0]}" 2>/dev/null || echo 0) ;;
            *) l0_sz=$(stat -c %s "${LOG_NS[0]}" 2>/dev/null || echo 0) ;;
        esac
        if [ "${l0_sz:-0}" -gt 157286400 ]; then
            LNS_TMP=$(mktemp "/tmp/ns_lns50m.XXXXXX")
            tail -c 52428800 "${LOG_NS[0]}" > "$LNS_TMP" 2>/dev/null
            LOG_NS=("$LNS_TMP")
            LOG_SIZE_NOTE="[NOTE] Active ns.log exceeds 150 MB; Phase 1 sampled newest 50 MB (full dedup in 04_recent_logs.txt)."
        fi
    fi

    {
        if type _ns_report_header >/dev/null 2>&1; then
            _ns_report_header "01 PHASE 1 SILENT-KILLER AUDIT & EXECUTIVE SCORECARD" "$([ "$RUN_SHOW" -eq 0 ] && echo 'QUICK (-q)' || echo 'FULL')"
        fi
        [ -n "$LOG_SIZE_NOTE" ] && echo "  $LOG_SIZE_NOTE"
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m [AUTOMATED MASTER TRIAGE -- BUNDLE: $(basename "$_NS_ROOT") ($_NS_TYPE)] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        _step "1/9" "Gathering system dashboard"
        sysinfo

        # ====================================================================
        # BRANCH C: BACKUPS (FULL / BASIC) & STANDALONE NS.CONF (STATIC AUDIT)
        # ====================================================================
        if [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ] || [ "$_NS_TYPE" = "NSCONF" ]; then
            RUN_SHOW=0
            SC_TELEM="N/A|Static config/backup mode (no runtime logs)"

            _step "3/9" "Running static config & upgrade readiness audit (nsaudit)"
            if type nsaudit >/dev/null 2>&1; then
                _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsaudit
                while IFS='|' read -r sev msg; do
                    [ -z "$msg" ] && continue
                    [ "$sev" = "CRIT" ] && SC_CRIT+=("$msg")
                    [ "$sev" = "WARN" ] && SC_WARN+=("$msg")
                done < <(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsaudit --scorecard 2>/dev/null)
            fi

            if [ "$_NS_TYPE" = "BACKUP_FULL" ]; then
                _step "6/9" "Running offline openssl SSL & LAS license audit"
                echo -e "\n\e[1m[!] OFFLINE SSL CERTIFICATE AUDIT (nsconfig/ssl/)\e[0m"
                echo "-----------------------------------------------------------------------"
                local b_cert_out
                b_cert_out=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nscerts 2>/dev/null)
                echo "$b_cert_out"
                if echo "$b_cert_out" | grep -q "\[EXPIRED\]"; then
                    SC_CRIT+=("Expired SSL certificate(s) verified via offline openssl in nsconfig/ssl/")
                fi
                if echo "$b_cert_out" | grep -q "\[KEY MISMATCH!\]"; then
                    SC_CRIT+=("SSL certificate and private key mismatch detected in nsconfig/ssl/")
                fi
                if echo "$b_cert_out" | grep -q "\[WEAK SHA-1\]"; then
                    SC_WARN+=("Weak SHA-1 SSL certificate(s) detected in nsconfig/ssl/")
                fi

                if [ -d "$_NS_ROOT/nsconfig/license" ]; then
                    echo -e "\n\e[1m[!] OFFLINE LICENSING & LAS AUDIT (nsconfig/license/)\e[0m"
                    echo "-----------------------------------------------------------------------"
                    local b_lic_out
                    b_lic_out=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nslic 2>/dev/null)
                    echo "$b_lic_out"
                    echo "$b_lic_out" | grep -q "\[EXPIRED!\]" && SC_CRIT+=("nsconfig/license/las_cert.pem is EXPIRED")
                    echo "$b_lic_out" | grep -q "\[EXPIRING <30 DAYS\]" && SC_WARN+=("nsconfig/license/las_cert.pem expires within 30 days")
                fi
            fi

            _step "8/9" "Checking config security posture & persistence"
            local b_sec_out
            b_sec_out=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nssec 2>/dev/null)
            if echo "$b_sec_out" | grep -q "NSSEC VERDICT: REVIEW REQUIRED"; then
                echo "$b_sec_out" | grep -E "\[SUSPICIOUS|\[REVIEW\]|NSSEC VERDICT"
                SC_CRIT+=("Suspicious persistence or webshell file(s) flagged by nssec")
            fi
            if type nsfp >/dev/null 2>&1; then
                local b_fp_sc fsev fmsg
                b_fp_sc=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsfp --scorecard 2>/dev/null | grep -vE "^(CRIT|WARN)\|\[(B3-AF-LOOP|B3-AF-REST|B1-KEK-EMPTY)\]")
                while IFS='|' read -r fsev fmsg; do
                    [ -z "$fmsg" ] && continue
                    [ "$fsev" = "CRIT" ] && SC_CRIT+=("$fmsg")
                    [ "$fsev" = "WARN" ] && SC_WARN+=("$fmsg")
                done <<< "$b_fp_sc"
            fi
        else

        # --- 1. STORAGE, CORES & SYSTEM PANICS (CROSS-PLATFORM FreeBSD + Linux BLX) ---
        _step "2/9" "Checking disk space, cores & panics"
        echo -e "\n\e[1m[!] 1. STORAGE & SYSTEM PANICS (/var, /tmp, /flash, / & Core Dumps)\e[0m"
        echo "-----------------------------------------------------------------------"
        local DISK_FILE
        DISK_FILE=$(find "$sroot" -maxdepth 3 -type f \( -name "df-akin.out" -o -name "df-kh.out" -o -name "df-h.out" \) 2>/dev/null | head -n 1)
        if [ -n "$DISK_FILE" ]; then
            # Join wrapped Linux LVM df lines before evaluating usage
            local DF_FLAT
            DF_FLAT=$(awk '
                NR==1 { print; next }
                NF==1 { prev=$0; next }
                prev != "" { print prev " " $0; prev=""; next }
                { print }
            ' "$DISK_FILE" 2>/dev/null | tr -d '\r')

            # Parse exact numeric Capacity/Use% column ($5) and optional %iused ($8 on FreeBSD df -akin)
            # Exclude FreeBSD compressed RAM disk root (/ on /dev/md* or non-BLX /) which sits at 95-98% by design
            local DF_PARSED
            DF_PARSED=$(echo "$DF_FLAT" | awk -v btype="$_NS_TYPE" '
                NR==1 { next }
                $1 ~ /^(devfs|procfs|fdescfs|linprocfs|tmpfs|overlay)$/ { next }
                $NF ~ /^\/(dev|proc)$/ { next }
                NF >= 6 && $5 ~ /%$/ {
                    cap_s = $5; gsub(/%/, "", cap_s); cap = cap_s + 0
                    mnt = $NF
                    avail = $4
                    if (mnt == "/" && ($1 ~ /^\/dev\/md/ || btype != "BLX")) { next }
                    if (cap >= 90) {
                        printf "DISK|%s|%s|%s\n", mnt, $5, avail
                    }
                    if (NF >= 9 && $8 ~ /%$/ && $1 !~ /^\/dev\/md/) {
                        iu_s = $8; gsub(/%/, "", iu_s); iu = iu_s + 0
                        if (iu >= 90) {
                            printf "INODE|%s|%s|%s\n", mnt, $8, avail
                        }
                    }
                }
            ')

            local DISK_HIGH INODE_HIGH
            DISK_HIGH=$(echo "$DF_PARSED" | grep "^DISK|")
            INODE_HIGH=$(echo "$DF_PARSED" | grep "^INODE|")

            if [ -n "$DISK_HIGH" ]; then
                local CRIT_PARTS OTHER_PARTS
                CRIT_PARTS=$(echo "$DISK_HIGH" | awk -F'|' -v btype="$_NS_TYPE" '$2=="/var" || $2=="/tmp" || $2=="/var/tmp" || $2=="/flash" || (btype=="BLX" && $2=="/") { printf "      %s is at %s disk capacity (Avail: %s)\n", $2, $3, $4 }')
                OTHER_PARTS=$(echo "$DISK_HIGH" | awk -F'|' -v btype="$_NS_TYPE" '$2!="/var" && $2!="/tmp" && $2!="/var/tmp" && $2!="/flash" && !(btype=="BLX" && $2=="/") { printf "      %s is at %s disk capacity (Avail: %s)\n", $2, $3, $4 }')
                if [ -n "$CRIT_PARTS" ]; then
                    echo -e "\e[31m -> [CRITICAL]: Essential partitions (/var, /tmp, /flash) are >=90% full:\e[0m"
                    echo "$CRIT_PARTS"
                    SC_CRIT+=("Critical partition >=90% full (/var, /tmp, or /flash)")
                else
                    echo " -> Critical partitions (/var, /tmp, /flash) are OK."
                fi
                if [ -n "$OTHER_PARTS" ]; then
                    echo -e "\e[93m -> Note: Other non-critical partitions are >=90% full:\e[0m"
                    echo "$OTHER_PARTS"
                fi
            else
                echo " -> Disk Space: OK (No real partitions >=90% capacity)."
            fi

            if [ -n "$INODE_HIGH" ]; then
                echo -e "\e[33m -> [WARNING]: High inode usage (%iused >=90%) on real filesystem(s):\e[0m"
                echo "$INODE_HIGH" | awk -F'|' '{ printf "      %s is at %s inodes used\n", $2, $3 }'
                SC_WARN+=("Filesystem inode usage (%iused) >=90%")
            fi

            # Check /var free space (supports human units G/M/K AND raw FreeBSD df -akin 1K-blocks); fall back to / on BLX
            local CHK_MNT="/var"
            local VAR_AVAIL
            VAR_AVAIL=$(echo "$DF_FLAT" | awk '$NF=="/var" {print $4; exit}')
            if [ -z "$VAR_AVAIL" ] && [ "$_NS_TYPE" = "BLX" ]; then
                CHK_MNT="/"
                VAR_AVAIL=$(echo "$DF_FLAT" | awk '$NF=="/" {print $4; exit}')
            fi
            if [ -n "$VAR_AVAIL" ]; then
                local VAR_VAL VAR_UNIT
                VAR_VAL=$(echo "$VAR_AVAIL" | grep -oE "^[0-9]+" | head -n 1)
                VAR_UNIT=$(echo "$VAR_AVAIL" | grep -oE "[A-Za-z]+" | head -n 1)
                if [ "$VAR_UNIT" = "G" ] || [ "$VAR_UNIT" = "GB" ]; then
                    if [ -n "$VAR_VAL" ] && [ "$VAR_VAL" -lt 7 ]; then
                        echo -e "\e[31m -> [WARNING]: $CHK_MNT has less than 7GB free ($VAR_AVAIL remaining).\e[0m"
                        SC_WARN+=("$CHK_MNT low space ($VAR_AVAIL free)")
                    else
                        echo " -> $CHK_MNT Space: OK ($VAR_AVAIL available)."
                    fi
                elif [ "$VAR_UNIT" = "M" ] || [ "$VAR_UNIT" = "MB" ] || [ "$VAR_UNIT" = "K" ] || [ "$VAR_UNIT" = "KB" ]; then
                    echo -e "\e[31m -> [CRITICAL]: $CHK_MNT has critically low space ($VAR_AVAIL remaining).\e[0m"
                    SC_CRIT+=("$CHK_MNT critically low ($VAR_AVAIL free)")
                elif [ -z "$VAR_UNIT" ] && [ -n "$VAR_VAL" ]; then
                    local var_gb=$(( VAR_VAL / 1048576 ))
                    if [ "$VAR_VAL" -lt 1048576 ]; then
                        echo -e "\e[31m -> [CRITICAL]: $CHK_MNT has critically low space (<1GB; ${VAR_VAL}K remaining).\e[0m"
                        SC_CRIT+=("$CHK_MNT critically low (<1GB free)")
                    elif [ "$var_gb" -lt 7 ]; then
                        echo -e "\e[31m -> [WARNING]: $CHK_MNT has less than 7GB free (~${var_gb}GB / ${VAR_VAL}K remaining).\e[0m"
                        SC_WARN+=("$CHK_MNT low space (~${var_gb}GB free)")
                    else
                        echo " -> $CHK_MNT Space: OK (~${var_gb}GB / ${VAR_VAL}K available)."
                    fi
                fi
            fi
        else
            echo " -> Disk log (df-*) not found."
        fi

        # Core Dumps: Physical files (depth 4 for MPX var/core/<N>/), directory_listing.txt, UNO_*.txt & core_not_uploaded.out
        local CORES_PHYS CORES_LIST CORE_NOT_UP UNO_FILES
        CORES_PHYS=$(find "$sroot/var" -maxdepth 4 -type f \( -path "*/var/crash/*" -o -path "*/var/core/*" \) ! -name "directory_listing.txt" ! -name "bounds" ! -name "UNO_*.txt" ! -name "*.gdb" ! -name "pitboss_policy*" ! -name "newnslog*" ! -name "newproflog*" ! -name "support*.tgz" ! -name "*.out" ! -name "*.log" -exec ls -lah {} + 2>/dev/null)
        CORES_LIST=$(find "$sroot/var" -maxdepth 3 -type f \( -path "*/var/crash/directory_listing.txt" -o -path "*/var/core/directory_listing.txt" \) -exec cat {} + 2>/dev/null | _ns_filter_core_listing)
        UNO_FILES=$(find "$sroot/var" -maxdepth 4 -type f -name "UNO_*.txt" 2>/dev/null)
        CORE_NOT_UP=""
        [ -s "$_NS_ROOT/offline_analysis/core_not_uploaded.out" ] && CORE_NOT_UP="$_NS_ROOT/offline_analysis/core_not_uploaded.out"

        local CORE_FOUND=0 CORE_TS="" CORE_TS_SRC=""
        if [ -n "$CORES_PHYS" ] || [ -n "$CORES_LIST" ] || [ -n "$CORE_NOT_UP" ]; then
            CORE_FOUND=1
            echo -e "\e[31m -> [CRITICAL]: Core/Crash dump(s) detected:\e[0m"
            [ -n "$CORE_NOT_UP" ] && { echo "      [NOT UPLOADED] offline_analysis/core_not_uploaded.out present:"; head -n 5 "$CORE_NOT_UP" | sed 's/^/        /'; }
            [ -n "$CORES_PHYS" ]  && echo "$CORES_PHYS" | sed 's/^/      [FILE] /'
            [ -n "$CORES_LIST" ]  && echo "$CORES_LIST" | sed 's/^/      [INV]  /'
            if [ -n "$UNO_FILES" ]; then
                echo "$UNO_FILES" | sed 's/^/      [UNO]  /'
                local first_uno
                first_uno=$(echo "$UNO_FILES" | head -n 1)
                if [ -s "$first_uno" ]; then
                    echo "      [UNO Crash Signature ($(basename "$first_uno"))]:"
                    grep -iE 'signal|panic|crash|fault|assert|frame|#0|#1|#2|backtrace|reason|time' "$first_uno" 2>/dev/null | head -n 8 | sed 's/^/        /'
                fi
            fi
            local CORE_NAMES
            CORE_NAMES=$(printf '%s\n%s\n' "$CORES_PHYS" "$CORES_LIST" | awk 'NF > 0 { f = $NF; sub(/.*\//, "", f); if (f != "") print f }' | sort -u | tr '\n' ' ' | sed 's/[[:space:]]*$//')
            SC_CRIT+=("Core/Crash dump(s) present: ${CORE_NAMES:-see Section 1}")

            # Anchor crash timestamp STRICTLY to appliance-native time
            if [ -n "$CORES_LIST" ]; then
                CORE_TS=$(echo "$CORES_LIST" | grep -oE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}' | head -n 1)
                [ -n "$CORE_TS" ] && CORE_TS_SRC="directory_listing.txt (appliance local)"
            fi
            if [ -z "$CORE_TS" ] && [ -n "$UNO_FILES" ]; then
                local uno_f1
                uno_f1=$(echo "$UNO_FILES" | head -n 1)
                CORE_TS=$(grep -oE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}' "$uno_f1" 2>/dev/null | head -n 1)
                [ -n "$CORE_TS" ] && CORE_TS_SRC="$(basename "$uno_f1") (appliance local)"
            fi
            if [ -z "$CORE_TS" ] && [ -d "$_NS_ROOT/bigfoot_analysis" ]; then
                CORE_TS=$(grep -hiE "Failover due to crash at" "$_NS_ROOT"/bigfoot_analysis/failover_analysis* 2>/dev/null | grep -oE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}' | head -n 1)
                [ -n "$CORE_TS" ] && CORE_TS_SRC="bigfoot failover_analysis (appliance local)"
            fi
            if [ -z "$CORE_TS" ] && [ -n "$CORES_PHYS" ]; then
                CORE_TS=$(echo "$CORES_PHYS" | grep -oE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}' | head -n 1)
                [ -n "$CORE_TS" ] && CORE_TS_SRC="core file mtime (server TZ)"
            fi
        else
            echo " -> Core Dumps: None found."
        fi

        # Single-pass decompression over LOG_MSG (replaces 4 separate zgrep passes!)
        local _MSG_ONEPASS="" BOOT_EV="" NET_ANOM="" LIC_MSG_RAW="" HA_MSG="" PB_MSG=""
        if [ ${#LOG_MSG[@]} -gt 0 ]; then
            _MSG_ONEPASS=$(_ns_zcat "${LOG_MSG[@]}" | LC_ALL=C cut -c1-450 | LC_ALL=C awk '
                BEGIN { bn=0; nn=0; ln=0; hn=0; pn=0 }
                {
                    gsub(/\r/, "")
                    if (index($0, "LOGIN_FAILED") > 0) next
                    low = tolower($0)
                    if (low !~ /debugger_on_panic|panic_on_nmi|initmas:/ && low ~ /booting|freebsd|panic|core dumped|exited on signal/) {
                        bn++; bbuf[(bn-1)%6+1] = $0
                    }
                    if (low ~ /duplicate ip|moved from|arp info overwritten|mac address has changed/) {
                        nn++; nbuf[(nn-1)%10+1] = $0
                    }
                    if (index($0, "CMD_EXECUTED") == 0 && index($0, "objectClass=") == 0) {
                        if (low ~ /license.*expired|grace period|las_activation|nscfe_licenseexp_timer_handler|platformlicensedthroughput[ \t]*=[ \t]*1([^0-9]|$)/ || low ~ /(^|[^a-z0-9_])las([^a-z0-9_]|$).*(fail|error|expired|denied)/) {
                            ln++; lbuf[(ln-1)%4+1] = $0
                        }
                    }
                    if (low ~ /version mismatch|partial_fail|staysecondary|stayprimary|ha_state|failover/) {
                        hn++; hbuf[(hn-1)%8+1] = $0
                    }
                    if (index($0, "CMD_EXECUTED") == 0 && low ~ /pitboss.*(exited|sigabrt|sigterm|sigkill|missed heartbeats|declaring system failure|cannot continue|died due to receiving signal)/) {
                        pn++; pbuf[(pn-1)%6+1] = $0
                    }
                }
                END {
                    st=(bn>6)?bn-5:1;   for(i=st;i<=bn;i++) printf "BOOT|%s\n", bbuf[(i-1)%6+1]
                    st=(nn>10)?nn-9:1;  for(i=st;i<=nn;i++) printf "NET|%s\n",  nbuf[(i-1)%10+1]
                    st=(ln>4)?ln-3:1;   for(i=st;i<=ln;i++) printf "LIC|%s\n",  lbuf[(i-1)%4+1]
                    st=(hn>8)?hn-7:1;   for(i=st;i<=hn;i++) printf "HA|%s\n",   hbuf[(i-1)%8+1]
                    st=(pn>6)?pn-5:1;   for(i=st;i<=pn;i++) printf "PB|%s\n",   pbuf[(i-1)%6+1]
                }
            ')
            BOOT_EV=$(echo "$_MSG_ONEPASS" | awk -F'|' '$1=="BOOT" { sub(/^BOOT\|/, ""); print }')
            NET_ANOM=$(echo "$_MSG_ONEPASS" | awk -F'|' '$1=="NET" { sub(/^NET\|/, ""); print }')
            LIC_MSG_RAW=$(echo "$_MSG_ONEPASS" | awk -F'|' '$1=="LIC" { sub(/^LIC\|/, ""); print }')
            HA_MSG=$(echo "$_MSG_ONEPASS" | awk -F'|' '$1=="HA" { sub(/^HA\|/, ""); print }')
            PB_MSG=$(echo "$_MSG_ONEPASS" | awk -F'|' '$1=="PB" { sub(/^PB\|/, ""); print }')
        fi
        if [ -r "$sroot/var/nslog/dmesg.boot" ]; then
            local dm_ev
            dm_ev=$(grep -HinE "booting|FreeBSD|panic|core dumped|exited on signal" "$sroot/var/nslog/dmesg.boot" 2>/dev/null | grep -viE "debugger_on_panic|panic_on_nmi|initmas:" | tail -n 3)
            [ -n "$dm_ev" ] && BOOT_EV=$(printf '%s\n%s\n' "$BOOT_EV" "$dm_ev" | grep -v '^$' | tail -n 6)
        fi
        [ -n "$BOOT_EV" ] && echo "$BOOT_EV" || echo " -> No recent boot/panic events found."
        [ -n "$PB_MSG" ] && { echo -e "\e[33m[Pitboss Watchdog Events (LOGIN_FAILED excluded)]:\e[0m"; echo "$PB_MSG" | sed 's/^/  /'; }

        # Hidden OS / Disk / RAID / BLX Boot Alerts (Guard A3: suppress factory raid/r0 MBR [CORRUPT] when modified: false)
        local OS_SILENT="" raid_r0_benign=0
        local os_files=() osf
        while IFS= read -r osf; do [ -n "$osf" ] && os_files+=("$osf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "savecore.log" "disk_resize.log" "fsck.log" "check_raid.log" "pe_distrib_err.log" "blx-boot.log")
        if [ ${#os_files[@]} -gt 0 ]; then
            local gpart_mod_false=0 gp_f
            for gp_f in "$sroot/var/log/check_raid.log" "$sroot"/shell/gpart*.out; do
                [ -r "$gp_f" ] || continue
                if awk '
                    { gsub(/\r/, "") }
                    /^[ \t]*Geom name:[ \t]*raid\/r0([ \t]|$)/ { in_r0 = 1; next }
                    /^[ \t]*Geom name:/ { in_r0 = 0; next }
                    in_r0 && /^[ \t]*modified:[ \t]*false([ \t]|$)/ { ok = 1; exit }
                    END { exit (ok ? 0 : 1) }
                ' "$gp_f" 2>/dev/null; then
                    gpart_mod_false=1
                    break
                fi
            done
            local os_raw=""
            if [ "$gpart_mod_false" -eq 1 ]; then
                local _of _of_bn _of_out
                for _of in "${os_files[@]}"; do
                    _of_bn=$(basename "$_of")
                    _of_out=$(_ns_zcat "$_of" | LC_ALL=C awk -v fn="$_of_bn" '
                        {
                            gsub(/\r/, "")
                            line = $0
                            low = tolower(line)
                            if (line ~ /^[ \t]*Geom name:[ \t]*raid\/r0([ \t]|$)/) { in_r0 = 1; r0_state_ln = ""; r0_mod_false = 0; next }
                            if (line ~ /^[ \t]*Geom name:/) {
                                if (in_r0 && r0_state_ln != "" && !r0_mod_false) print r0_state_ln
                                in_r0 = 0; r0_state_ln = ""; r0_mod_false = 0
                            }
                            if (in_r0 && low ~ /^[ \t]*state:[ \t]*corrupt([ \t]|$)/) {
                                r0_state_ln = fn ":" NR ":" substr(line, 1, 300)
                                next
                            }
                            if (in_r0 && low ~ /^[ \t]*modified:[ \t]*false([ \t]|$)/) {
                                r0_mod_false = 1
                                benign = 1
                                next
                            }
                            if (low ~ /error|fail|degraded|corrupt|panic|crash|abort|truncated|salvage|inconsistency/) {
                                if (low ~ /raid\/r0.*corrupt/) {
                                    benign = 1
                                    next
                                }
                                printf "%s:%d:%s\n", fn, NR, substr(line, 1, 300)
                            }
                        }
                        END {
                            if (in_r0 && r0_state_ln != "" && !r0_mod_false) print r0_state_ln
                            if (benign) print "__NS_R0_BENIGN__"
                        }
                    ')
                    if [ -n "$_of_out" ]; then
                        if echo "$_of_out" | grep -q "^__NS_R0_BENIGN__$"; then
                            raid_r0_benign=1
                        fi
                        _of_out=$(echo "$_of_out" | grep -v "^__NS_R0_BENIGN__$")
                        [ -n "$_of_out" ] && os_raw="${os_raw}${os_raw:+$'\n'}${_of_out}"
                    fi
                done
                [ -n "$os_raw" ] && OS_SILENT=$(echo "$os_raw" | tail -n 8)
            else
                os_raw=$(LC_ALL=C zgrep -HinE "error|fail|degraded|corrupt|panic|crash|abort|truncated|salvage|inconsistency" "${os_files[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-350)
                [ -n "$os_raw" ] && OS_SILENT=$(echo "$os_raw" | tail -n 8)
            fi
        fi
        if [ "$raid_r0_benign" -eq 1 ]; then
            echo " -> [INFO] Factory Intel graid 'raid/r0 MBR [CORRUPT]' with 'modified: false' suppressed as benign geometry."
        fi
        if [ -n "$OS_SILENT" ]; then
            echo -e "\e[33m[OS / Boot / RAID / Savecore Alerts]:\e[0m"
            echo "$OS_SILENT" | sed 's/^/  /'
            SC_WARN+=("OS/Boot/RAID/Savecore/BLX-boot errors found in var/log")
        fi

        # Crash-Anchored Forensic Sweep (Guard A1: exclude LOGIN_FAILED username injection payloads)
        if [ "$CORE_FOUND" -eq 1 ] && [ -n "$CORE_TS" ]; then
            local c_mon_day c_hr
            c_mon_day=$(echo "$CORE_TS" | awk '{print $1"[[:space:]]+"$2}')
            c_hr=$(echo "$CORE_TS" | awk '{print $3}' | cut -d: -f1)
            echo -e "\n\e[1;33m [!] CRASH-ANCHORED SWEEP (Around $CORE_TS -- hour ${c_hr}:xx | Source: $CORE_TS_SRC):\e[0m"
            local SWEEP_HITS=""
            if [ ${#LOG_NS[@]} -gt 0 ] || [ ${#LOG_MSG[@]} -gt 0 ]; then
                SWEEP_HITS=$(zgrep -HinE "${c_mon_day}[[:space:]]+${c_hr}:[0-9]{2}" "${LOG_NS[@]}" "${LOG_MSG[@]}" 2>/dev/null | grep -vi "LOGIN_FAILED" | grep -iE "APPFW_|BOT_|CMD_EXECUTED|signal|pitboss|STATECHANGE|Version Mismatch|PARTIAL_FAIL|core dumped" | tail -n 15)
            fi
            [ -n "$SWEEP_HITS" ] && echo "$SWEEP_HITS" || echo " -> No high-signal trigger lines matched in hour ${c_hr}:xx."
        fi

        # --- 2. L2/L3 NETWORK & ARP CHAOS ---
        _step "3/9" "Checking ARP & L2/L3 anomalies"
        echo -e "\n\e[1m[!] 2. NETWORK ANOMALIES (Duplicate IPs, MAC Flaps, ARP Overwrites)\e[0m"
        echo "-----------------------------------------------------------------------"
        if [ -n "$NET_ANOM" ]; then
            echo "$NET_ANOM"
            SC_WARN+=("ARP/MAC flapping or duplicate IP detected in messages")
        else
            echo " -> ARP/MAC: No immediate network chaos detected."
        fi

        # NTP Sync, Silent-Blindness (C6) & Hypervisor Clock-War Check
        local ntpq_f="" ntp_jumps="" ntp_peer_bad=0 ntp_etc_blind=0
        for ntpq_f in "$sroot/shell/ntpq-npcrv.out" "$sroot/shell/ntpq-pn.out" "$sroot/shell/ntpq-p.out"; do
            [ -s "$ntpq_f" ] && break
            ntpq_f=""
        done
        local ntp_logs=()
        while IFS= read -r lf; do [ -n "$lf" ] && ntp_logs+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "ntpd.log" 2)
        if { _ns_has_glob "$sroot/shell/ps-alux*" || _ns_has_glob "$sroot/shell/ps-aux*"; } && [ -r "$sroot/nsconfig/ntp.conf" ]; then
            if grep -qE "ntpd[[:space:]].*-c[[:space:]]+/etc/ntp\.conf" "$sroot"/shell/ps-alux* "$sroot"/shell/ps-aux* 2>/dev/null && grep -qE "^[[:space:]]*(server|pool)[[:space:]]+" "$sroot/nsconfig/ntp.conf" 2>/dev/null; then
                ntp_etc_blind=1
            fi
        fi

        if [ -n "$ntpq_f" ] || [ ${#ntp_logs[@]} -gt 0 ] || [ "$ntp_etc_blind" -eq 1 ]; then
            echo -e "\n[NTP Sync & Clock-Jump Check]:"
            if [ "$ntp_etc_blind" -eq 1 ]; then
                echo -e "\e[33m -> [WARNING]: NTP silent-blindness: ntpd running with serverless '/etc/ntp.conf' while nsconfig/ntp.conf defines server(s)!\e[0m"
                SC_WARN+=("NTP silent-blindness: ntpd -c /etc/ntp.conf ignores nsconfig/ntp.conf")
            fi
            if [ -n "$ntpq_f" ]; then
                local ntpq_out
                ntpq_out=$(grep -E '^[*+]|no_sys_peer|offset=|reftime=|No association ID' "$ntpq_f" 2>/dev/null | head -n 10)
                if [ -n "$ntpq_out" ]; then
                    echo "$ntpq_out" | sed 's/^/  /'
                fi
                if grep -qE "no_sys_peer|reftime=\(no time\)|No association ID" "$ntpq_f" 2>/dev/null; then
                    ntp_peer_bad=1
                    echo -e "\e[33m -> [WARNING]: NTP unsynced / no_sys_peer / reftime=(no time) in $(basename "$ntpq_f").\e[0m"
                    SC_WARN+=("NTP unsynced / no_sys_peer in $(basename "$ntpq_f")")
                fi
            fi
            if [ ${#ntp_logs[@]} -gt 0 ]; then
                ntp_jumps=$(zgrep -HinE "clock_step|no_sys_peer|spike_detect" "${ntp_logs[@]}" 2>/dev/null | tail -n 10)
                if [ -n "$ntp_jumps" ]; then
                    echo -e "\e[33m -> [WARNING]: NTP clock steps / peer loss detected in var/log/ntpd.log*:\e[0m"
                    echo "$ntp_jumps" | sed 's/^/      /'
                    SC_WARN+=("NTP clock steps / peer loss detected in var/log/ntpd.log*")
                    if grep -q "vmtoolsd" "$sroot"/shell/ps-alux* "$sroot"/shell/ps-aux* 2>/dev/null; then
                        echo -e "\e[33m -> [NOTE]: vmtoolsd is running alongside ntpd (check ESXi host time sync / clock-war).\e[0m"
                        SC_WARN+=("vmtoolsd running alongside ntpd with clock steps (check ESXi host time sync)")
                    fi
                elif [ "$ntp_peer_bad" -eq 0 ] && [ "$ntp_etc_blind" -eq 0 ]; then
                    echo " -> NTP Logs: No clock_step / no_sys_peer / spike_detect events found."
                fi
            fi
        fi

        # Compute Telemetry verdict for Executive Scorecard across ALL bundle types
        SC_TELEM=$(_ns_telemetry_verdict "$sroot")

        # ====================================================================
        # BRANCH A: ADC (VPX / MPX) & BLX TRIAGE
        # ====================================================================
        if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
            local _NSL_ONEPASS="" LIC_NS_HITS="" AAA_FAIL="" WAF_DR=""
            if [ ${#LOG_NS[@]} -gt 0 ]; then
                _NSL_ONEPASS=$(_ns_zcat "${LOG_NS[@]}" | LC_ALL=C awk '
                    BEGIN { ln=0; an=0; wn=0 }
                    {
                        low = tolower($0)
                        is_cmd = (index($0, "CMD_EXECUTED") > 0)
                        if (!is_cmd && index($0, "LOGIN_FAILED") == 0 && index($0, "objectClass=") == 0) {
                            if (low ~ /license.*expired|grace period|las_activation/ || low ~ /(^|[^a-z0-9_])las([^a-z0-9_]|$).*(fail|error|expired|denied)/) {
                                ln++; lbuf[(ln-1)%4+1] = $0
                            }
                        }
                        if (!is_cmd && ($0 ~ /LOGIN_FAILED|SAML.*FAIL|LDAP.*FAIL|EPA_FAIL|local0\.(err|crit|alert|warning).*AAA/ || low ~ /(^|[^a-z])sta[ _-].*(fail|error|timeout|invalid)/)) {
                            an++; abuf[(an-1)%10+1] = $0
                        }
                        if ($0 ~ /APPFW_.*(BLOCKED|DROPPED|STARTURL|VIOLATION|<blocked>)|APPFW_SCHEMA_VALUE_INCORRECT|BOT_.*_BLOCKED/) {
                            wn++; wbuf[(wn-1)%10+1] = $0
                        }
                    }
                    END {
                        st=(ln>4)?ln-3:1;   for(i=st;i<=ln;i++) printf "LIC|%s\n", lbuf[(i-1)%4+1]
                        st=(an>10)?an-9:1;  for(i=st;i<=an;i++) printf "AAA|%s\n", abuf[(i-1)%10+1]
                        st=(wn>10)?wn-9:1;  for(i=st;i<=wn;i++) printf "WAF|%s\n", wbuf[(i-1)%10+1]
                    }
                ')
                LIC_NS_HITS=$(echo "$_NSL_ONEPASS" | awk -F'|' '$1=="LIC" { sub(/^LIC\|/, ""); print }')
                AAA_FAIL=$(echo "$_NSL_ONEPASS"    | awk -F'|' '$1=="AAA" { sub(/^AAA\|/, ""); print }')
                WAF_DR=$(echo "$_NSL_ONEPASS"      | awk -F'|' '$1=="WAF" { sub(/^WAF\|/, ""); print }')
            fi
            # --- 3. CPU, MEMORY, RAM-TO-VCPU, BIGFOOT & MPX HARDWARE ---
            _step "4/9" "Checking CPU, memory, RAM sizing, Bigfoot & MPX HW"
            local TELEM_STATS=""
            if [ -s "$_NS_ROOT/offline_analysis/stats_newnslog" ]; then
                TELEM_STATS=$(cat "$_NS_ROOT/offline_analysis/stats_newnslog" 2>/dev/null)
            elif _have nsconmsg && [ -e "$_NS_ROOT/var/nslog/newnslog" ]; then
                TELEM_STATS=$(nsconmsg -K "$_NS_ROOT/var/nslog/newnslog" -s totaled -d statns 2>/dev/null)
            fi

            echo -e "\n\e[1m[!] 3. CPU, MEMORY, RAM SIZING, BIGFOOT & HARDWARE HEALTH\e[0m"
            echo "-----------------------------------------------------------------------"
            local SYSCTL
            SYSCTL=$(find "$_NS_ROOT" -maxdepth 3 -name "sysctl-a.out" 2>/dev/null | head -n 1)
            if [ -n "$SYSCTL" ]; then
                local mem_b ncpu
                mem_b=$(grep -i "^hw\.physmem" "$SYSCTL" 2>/dev/null | grep -oE '[0-9]+' | head -n 1)
                ncpu=$(grep -i "^hw\.ncpu" "$SYSCTL" 2>/dev/null | grep -oE '[0-9]+' | head -n 1)
                if [ -n "$mem_b" ] && [ -n "$ncpu" ] && [ "$ncpu" -gt 0 ]; then
                    local mem_gb=$(( mem_b / 1024 / 1024 / 1024 ))
                    local rec_gb=$(( ncpu * 4 ))
                    if [ "$mem_gb" -lt 4 ] || [ "$mem_gb" -lt $(( ncpu * 2 )) ]; then
                        echo -e "\e[33m -> [WARNING]: Undersized RAM (~${mem_gb}GB allocated for ${ncpu} vCPU; Citrix recommends >=${rec_gb}GB)\e[0m"
                        SC_WARN+=("Undersized RAM (~${mem_gb}GB for ${ncpu} vCPU; recommend >=${rec_gb}GB)")
                    fi
                fi
            fi

            # BLX Linux RAM / Worker sizing check
            if [ "$_NS_TYPE" = "BLX" ] && [ -r "$_NS_ROOT/shell/top-b.out" ]; then
                local blx_mem_mb
                blx_mem_mb=$(awk '
                    /^(KiB|MiB|GiB)[ ]+Mem/ {
                        unit = $1
                        gsub(/,/, "")
                        for (i = 1; i <= NF; i++) {
                            if ($i ~ /^[0-9]+(\.[0-9]+)?$/ && $(i+1) == "total") {
                                v = $i + 0
                                if (unit == "KiB") v = v / 1024
                                else if (unit == "GiB") v = v * 1024
                                printf "%d", v
                                exit
                            }
                        }
                    }
                ' "$_NS_ROOT/shell/top-b.out" 2>/dev/null)
                if [ -n "$blx_mem_mb" ] && [ "$blx_mem_mb" -lt 4096 ]; then
                    echo -e "\e[33m -> [WARNING]: Low BLX Linux host RAM (${blx_mem_mb} MiB total; recommend >=4096 MiB)\e[0m"
                    SC_WARN+=("Low BLX Linux host RAM (${blx_mem_mb} MiB)")
                fi
            fi

            if [ -n "$TELEM_STATS" ]; then
                local HW_DR
                HW_DR=$(echo "$TELEM_STATS" | grep -iE 'mem_err|mbuf|cpu_err|cpu_use' | grep -v -w '0' | head -n 15)
                if [ -n "$HW_DR" ]; then
                    echo "$HW_DR"
                    SC_WARN+=("CPU/Memory/mbuf error counters non-zero in telemetry")
                else
                    echo " -> Telemetry: No severe CPU/Memory drops recorded."
                fi
            else
                echo " -> Telemetry: No offline stats_newnslog or nsconmsg data available."
            fi

            if [ -d "$_NS_ROOT/bigfoot_analysis" ]; then
                local BF_HITS
                BF_HITS=$(grep -HinE "failover|leak|high|critical|exceeded|limit" "$_NS_ROOT"/bigfoot_analysis/failover_analysis* "$_NS_ROOT"/bigfoot_analysis/ns_memleak* "$_NS_ROOT"/bigfoot_analysis/highpecpu* "$_NS_ROOT"/bigfoot_analysis/system_limits* 2>/dev/null | grep -viE 'no leak|0 exceeded|within limit|normal' | head -n 10)
                [ -n "$BF_HITS" ] && echo -e "\e[33m[Bigfoot Highlights]:\e[0m\n$BF_HITS"
            fi

            # MPX Hardware Health (Accurate IPMI status column + SMART raw attribute > 0 parsing)
            if _ns_has_glob "$_NS_ROOT/shell/ipmitool_*.out" || _ns_has_glob "$_NS_ROOT/shell/smartctl_*.out"; then
                local mpx_hw_bad=""
                if [ -s "$_NS_ROOT/shell/ipmitool_sensor_list.out" ]; then
                    local ipmi_s
                    ipmi_s=$(grep -HinE "\|[[:space:]]*(cr|nc|nr|lcr|ucr|lnr|unr|critical|non-recoverable|degraded|fault|failed)[[:space:]]*(\||$)" "$_NS_ROOT/shell/ipmitool_sensor_list.out" 2>/dev/null | sed 's|^/[^:]*/||' | head -n 8)
                    [ -n "$ipmi_s" ] && mpx_hw_bad="${mpx_hw_bad}${mpx_hw_bad:+$'\n'}${ipmi_s}"
                fi
                if [ -s "$_NS_ROOT/shell/ipmitool_sel_elist.out" ]; then
                    local ipmi_sel
                    ipmi_sel=$(grep -HinE "redundancy lost|power supply.*deassert|uncorrectable|critical|non-recoverable|overheat|ecc error" "$_NS_ROOT/shell/ipmitool_sel_elist.out" 2>/dev/null | sed 's|^/[^:]*/||' | tail -n 6)
                    [ -n "$ipmi_sel" ] && mpx_hw_bad="${mpx_hw_bad}${mpx_hw_bad:+$'\n'}${ipmi_sel}"
                fi
                local sm_f
                for sm_f in "$_NS_ROOT"/shell/smartctl_*.out; do
                    [ -s "$sm_f" ] || continue
                    local sm_bad
                    sm_bad=$(awk -v fn="$(basename "$sm_f")" '
                        /SMART overall-health/ && toupper($0) !~ /PASSED/ { printf "%s:%d:%s\n", fn, NR, $0 }
                        /(Reallocated_Sector_Ct|Current_Pending_Sector|Offline_Uncorrectable|Reported_Uncorrect|Media_Wearout_Indicator)/ {
                            if ($1 ~ /^[0-9]+$/ && $NF ~ /^[0-9]+$/ && ($NF + 0) > 0 && $2 != "Media_Wearout_Indicator") {
                                printf "%s:%d:%s (RAW=%s)\n", fn, NR, $2, $NF
                            }
                        }
                    ' "$sm_f" 2>/dev/null | head -n 6)
                    [ -n "$sm_bad" ] && mpx_hw_bad="${mpx_hw_bad}${mpx_hw_bad:+$'\n'}${sm_bad}"
                done
                if [ -n "$mpx_hw_bad" ]; then
                    echo -e "\e[31m[MPX Hardware / IPMI / SMART Alerts]:\e[0m"
                    echo "$mpx_hw_bad" | sed 's/^/  /'
                    SC_CRIT+=("MPX Hardware / IPMI / PSU / SMART anomaly detected")
                else
                    echo " -> MPX Hardware (IPMI/SMART): No critical hardware faults flagged."
                fi
            fi

            # --- 4. LICENSING, LAS JSON & LEGACY .LIC ---
            _step "5/9" "Auditing licensing, LAS JSON & legacy .lic"
            echo -e "\n\e[1m[!] 4. LICENSING, LAS ENTITLEMENT, RATE LIMITS & LEGACY .LIC CHECK\e[0m"
            echo "-----------------------------------------------------------------------"
            if [ -r "$_NS_ROOT/nsconfig/license/.laslicinfo" ]; then
                echo "[LAS Info (.laslicinfo)]:"
                _ns_parse_laslicinfo "$_NS_ROOT/nsconfig/license/.laslicinfo"
            fi
            if [ -s "$_NS_ROOT/nsconfig/license/las_cert.pem" ] && _have openssl; then
                local lce_end
                lce_end=$(openssl x509 -in "$_NS_ROOT/nsconfig/license/las_cert.pem" -noout -enddate 2>/dev/null | cut -d= -f2)
                if ! openssl x509 -in "$_NS_ROOT/nsconfig/license/las_cert.pem" -noout -checkend 0 >/dev/null 2>&1; then
                    echo -e "\e[31m -> [CRITICAL]: nsconfig/license/las_cert.pem is EXPIRED ($lce_end)!\e[0m"
                    SC_CRIT+=("LAS client cert (las_cert.pem) is EXPIRED ($lce_end)")
                elif ! openssl x509 -in "$_NS_ROOT/nsconfig/license/las_cert.pem" -noout -checkend 2592000 >/dev/null 2>&1; then
                    echo -e "\e[33m -> [WARNING]: nsconfig/license/las_cert.pem expires within 30 days ($lce_end).\e[0m"
                    SC_WARN+=("LAS client cert (las_cert.pem) expires within 30 days ($lce_end)")
                fi
            fi
            if [ -n "$TELEM_STATS" ]; then
                local LIC_DR
                LIC_DR=$(echo "$TELEM_STATS" | grep -iE 'limit_drop|bw_limit|max_clients|rate_limit' | grep -v -w '0' | head -n 10)
                if [ -n "$LIC_DR" ]; then
                    echo "$LIC_DR"
                    SC_WARN+=("License/Bandwidth/Rate limit drops recorded")
                else
                    echo " -> No telemetry limit drops found."
                fi
            fi

            local OLD_LICS
            OLD_LICS=$(find "$_NS_ROOT" -maxdepth 4 -path "*/nsconfig/license/*" -name "*.lic" 2>/dev/null)
            if [ -n "$OLD_LICS" ]; then
                echo -e "\e[33m -> [WARNING]: Legacy .lic file(s) found (can conflict with LAS):\e[0m"
                echo "$OLD_LICS" | sed 's/^/      /'
                SC_WARN+=("Legacy .lic files present in nsconfig/license/")
            fi

            local LIC_MSG="$LIC_MSG_RAW"
            if [ -f "$_NS_ROOT/var/log/license.log" ]; then
                local lic_f_hits
                lic_f_hits=$(grep -HinE "license.*expired|grace period|nscfe_licenseexp_timer_handler|(^|[^a-zA-Z0-9_])las([^a-zA-Z0-9_]|$).*(fail|error|expired|denied)|las_activation" "$_NS_ROOT/var/log/license.log" 2>/dev/null | grep -ivE "LOGIN_FAILED|CMD_EXECUTED|objectClass=" | tail -n 4)
                [ -n "$lic_f_hits" ] && LIC_MSG=$(printf '%s\n%s\n' "$LIC_MSG" "$lic_f_hits" | grep -v '^$' | tail -n 4)
            fi
            [ -n "$LIC_NS_HITS" ] && LIC_MSG=$(printf '%s\n%s\n' "$LIC_MSG" "$LIC_NS_HITS" | grep -v '^$' | tail -n 4)
            if [ -n "$LIC_MSG" ]; then
                echo "$LIC_MSG"
                SC_CRIT+=("License expiration / grace period / LAS failure warning in logs")
            else
                echo " -> No license expiration logs found."
            fi

            # --- 5. HA STATE, POST-UPGRADE CONFIG ERRORS & CONFIG DRIFT ---
            _step "6/9" "Checking HA state, config errors & drift"
            echo -e "\n\e[1m[!] 5. HA STATE, POST-UPGRADE CONFIG ERRORS & UNSAVED CONFIG DRIFT\e[0m"
            echo "-----------------------------------------------------------------------"
            local HA_EV=""
            if [ -s "$_NS_ROOT/offline_analysis/event_newnslog" ]; then
                HA_EV=$(grep -iE 'ha_state' "$_NS_ROOT/offline_analysis/event_newnslog" | tail -n 8)
            elif _have nsconmsg && [ -e "$_NS_ROOT/var/nslog/newnslog" ]; then
                HA_EV=$(nsconmsg -K "$_NS_ROOT/var/nslog/newnslog" -d event 2>/dev/null | grep -iE 'ha_state' | tail -n 8)
            fi
            [ -n "$HA_EV" ] && { echo "$HA_EV"; SC_WARN+=("HA state transitions detected in telemetry"); }

            # HA_MSG populated from single-pass _MSG_ONEPASS above
            if [ -n "$HA_MSG" ]; then
                echo -e "\e[33m[HA Log Events (messages*)]:\e[0m"
                echo "$HA_MSG"
                SC_WARN+=("HA Version Mismatch / PARTIAL_FAIL / failover event in messages*")
            elif [ -z "$HA_EV" ]; then
                echo " -> No HA state changes or mismatches found."
            fi

            # Check non-empty post-upgrade error_ns.conf / warn_ns.conf / issues_ns.conf
            local cfg_err_f
            for cfg_err_f in "$_NS_ROOT/nsconfig/error_ns.conf" "$_NS_ROOT/nsconfig/issues_ns.conf" "$_NS_ROOT/nsconfig/warn_ns.conf"; do
                if [ -s "$cfg_err_f" ]; then
                    local ce_cnt
                    ce_cnt=$(wc -l < "$cfg_err_f" | tr -d ' ')
                    echo -e "\e[33m -> [NOTE]: $(basename "$cfg_err_f") is non-empty ($ce_cnt line(s)) -- review post-upgrade/boot config load issues:\e[0m"
                    head -n 5 "$cfg_err_f" | sed 's/^/      /'
                    [ "$(basename "$cfg_err_f")" = "error_ns.conf" ] && SC_WARN+=("nsconfig/error_ns.conf non-empty ($ce_cnt line(s))")
                fi
            done

            if [ -s "$_NS_ROOT/nsconfig/admautoreg.state" ]; then
                echo " -> ADM AutoReg State: $(head -n 2 "$_NS_ROOT/nsconfig/admautoreg.state" | tr '\n' ' ' | tr -d '\r')"
            fi

            local DRIFT_OUT drift_rc
            DRIFT_OUT=$(nsdiff -q)
            drift_rc=$?
            echo " -> Config Drift: $DRIFT_OUT"
            [ "$drift_rc" -eq 2 ] && SC_WARN+=("${DRIFT_OUT#\[WARNING\] }")
            if [ -n "$_NS_SHOWCMDS" ]; then
                local CFG_TIMES
                CFG_TIMES=$(grep -iE "Last Config (Changed|Saved) Time" "$_NS_SHOWCMDS" 2>/dev/null | head -n 2 | sed 's/^/      /')
                [ -n "$CFG_TIMES" ] && echo "$CFG_TIMES"
            fi

            # --- 6. DEEP SSL AUDIT (QUOTE-AWARE) ---
            _step "7/9" "Running Quote-Aware Deep SSL audit"
            echo -e "\n\e[1m[!] 6. DEEP SSL AUDIT (Expired Certs, Missing Chains, Unbound SSL vServers)\e[0m"
            echo "-----------------------------------------------------------------------"
            local EXP_OUT
            EXP_OUT=$(nscerts -e 2>/dev/null | grep -E "\[EXPIRED\]|\[Chain\]|\[Bound To\]")
            if [ -n "$EXP_OUT" ]; then
                echo "$EXP_OUT"
                local exp_plain exp_bound_cnt exp_unused_cnt
                exp_plain=$(echo "$EXP_OUT" | _ns_strip_ansi)
                exp_bound_cnt=$(echo "$exp_plain" | grep -cE "\[Bound To\]:[[:space:]]*(vserver|service|serviceGroup)" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                exp_unused_cnt=$(echo "$exp_plain" | grep -c "Unused (not bound in ns.conf)" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                if [ "${exp_bound_cnt:-0}" -gt 0 ]; then
                    SC_CRIT+=("Bound expired SSL certificate(s) affecting live vServer/Service (run 'nscerts -e')")
                elif [ "${exp_unused_cnt:-0}" -gt 0 ]; then
                    SC_WARN+=("Unused expired SSL certificate(s) present (not bound in ns.conf -- run 'nscerts -e')")
                else
                    SC_CRIT+=("Expired SSL certificate(s) detected (run 'nscerts -e')")
                fi
            else
                echo " -> Expired Certs: None found."
            fi

            if [ -n "$_NS_CONF" ]; then
                local UNBOUND_SSL
                UNBOUND_SSL=$(awk '
                    function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                        n=0; tok=""; inq=0; len=length(line)
                        for (i=1; i<=len; i++) {
                            ch = substr(line, i, 1)
                            if (ch == "\"") { inq = !inq; continue }
                            if (!inq && (ch == " " || ch == "\t")) { if (tok != "") { n++; out[n]=tok; tok="" } }
                            else { tok = tok ch }
                        }
                        if (tok != "") { n++; out[n]=tok }
                        return n
                    }
                    /^add (lb|cs|vpn) vserver / {
                        gsub(/\r/, ""); nt = parse_tokens($0, t)
                        if (nt >= 5 && (t[5]=="SSL" || t[5]=="SSL_BRIDGE" || t[5]=="DTLS" || t[2]=="vpn")) {
                            vs[t[4]]=1
                            if ($0 ~ /-state[ \t]+DISABLED/) dis[t[4]]=1
                        }
                    }
                    /^disable (lb|cs|vpn) vserver / {
                        gsub(/\r/, ""); nt = parse_tokens($0, t)
                        if (nt >= 4) dis[t[4]]=1
                    }
                    /^bind ssl vserver / && $0 ~ /-certkeyName / {
                        gsub(/\r/, ""); nt = parse_tokens($0, t)
                        if (nt >= 4) has_cert[t[4]]=1
                    }
                    END { for (v in vs) if (!(v in dis) && !(v in has_cert)) print "      - " v }
                ' "$_NS_CONF" 2>/dev/null | sort)
                if [ -n "$UNBOUND_SSL" ]; then
                    echo -e "\e[31m -> [CRITICAL]: Active SSL/VPN vServer(s) with NO certificate bound:\e[0m"
                    echo "$UNBOUND_SSL"
                    SC_CRIT+=("SSL/VPN vServer(s) missing certificate binding")
                else
                    echo " -> SSL vServer Bindings: All active SSL/VPN vServers have certs bound."
                fi

                local NO_CHAIN
                NO_CHAIN=$(awk '
                    function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                        n=0; tok=""; inq=0; len=length(line)
                        for (i=1; i<=len; i++) {
                            ch = substr(line, i, 1)
                            if (ch == "\"") { inq = !inq; continue }
                            if (!inq && (ch == " " || ch == "\t")) { if (tok != "") { n++; out[n]=tok; tok="" } }
                            else { tok = tok ch }
                        }
                        if (tok != "") { n++; out[n]=tok }
                        return n
                    }
                    /^link ssl certKey / { gsub(/\r/, ""); nt = parse_tokens($0, t); if (nt >= 5) linked[t[4]]=1 }
                    /^bind ssl vserver / {
                        gsub(/\r/, ""); nt = parse_tokens($0, t)
                        for (i=1; i<nt; i++) if (t[i]=="-certkeyName") bound[t[i+1]]=1
                    }
                    END { for (c in bound) if (!(c in linked)) print c }
                ' "$_NS_CONF" 2>/dev/null | sort)
                if [ -n "$NO_CHAIN" ]; then
                    local nc_cnt
                    nc_cnt=$(echo "$NO_CHAIN" | wc -l | tr -d ' ')
                    echo -e "\e[33m -> [NOTE]: $nc_cnt bound cert(s) have no 'link ssl certKey' chain (verify if self-signed/root or missing intermediate):\e[0m"
                    echo "$NO_CHAIN" | head -n 8 | sed 's/^/      - /'
                fi
            fi

            # --- 7. DOWN ENTITIES SNAPSHOT ---
            _step "8/9" "Checking DOWN vServers & Services"
            echo -e "\n\e[1m[!] 7. DOWN ENTITIES SNAPSHOT (vServers & Services)\e[0m"
            echo "-----------------------------------------------------------------------"
            if [ -n "$_NS_SHOWCMDS" ]; then
                local DOWN_ENT
                DOWN_ENT=$(grep -E "State: (DOWN|OUT OF SERVICE)" "$_NS_SHOWCMDS" 2>/dev/null | grep -v "DISABLED" | head -n 15)
                if [ -n "$DOWN_ENT" ]; then
                    echo "$DOWN_ENT"
                    local dcnt
                    dcnt=$(echo "$DOWN_ENT" | wc -l | tr -d ' ')
                    SC_CRIT+=("$dcnt DOWN / OUT OF SERVICE entity line(s) in showcmds.txt")
                else
                    echo " -> Entities: No DOWN or OUT OF SERVICE vServers/Services found."
                fi
            else
                echo " -> showcmds.txt not found."
            fi

            # --- 8. GATEWAY/AAA, WAF & MONITORS ---
            _step "9/9" "Scanning active + rotated logs for AAA, WAF & monitors"
            echo -e "\n\e[1m[!] 8. GATEWAY/AAA, WAF & BACKEND MONITORS (Active + .0/.1 Rotated)\e[0m"
            echo "-----------------------------------------------------------------------"
            [ -n "$AAA_FAIL" ] && { echo -e "\e[33m[AAA/Gateway Failures]:\e[0m\n$AAA_FAIL"; SC_WARN+=("Gateway/AAA failures in ns.log* (run 'nsgw' for Gateway/CVAD boundary report)"); } || echo " -> AAA/Gateway: No errors/failures in recent ns.log*."
            if [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ] && [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null; then
                local sta_dn_cnt
                sta_dn_cnt=$(awk '
                    BEGIN { in_vpn=0 }
                    /^(>|exec:[ \t]*)?[ \t]*show vpn (vserver|sta)/ { in_vpn=1; next }
                    in_vpn && (/^exec:/ || /^>/) { in_vpn=0 }
                    in_vpn && tolower($0) ~ /sta server:.*down|sta.*state:[ \t]*down/ { c++ }
                    END { print c+0 }
                ' "$_NS_SHOWCMDS" 2>/dev/null)
                if [ "${sta_dn_cnt:-0}" -gt 0 ]; then
                    echo -e "\e[31m -> [CRITICAL]: $sta_dn_cnt Gateway STA Server(s) marked DOWN in showcmds.txt (run 'nsgw')!\e[0m"
                    SC_CRIT+=("$sta_dn_cnt Gateway STA Server(s) marked DOWN in showcmds.txt (run 'nsgw')")
                fi
            fi
            if [ -n "$WAF_DR" ]; then
                echo -e "\e[33m[WAF/Bot Blocks]:\e[0m\n$WAF_DR"
                if echo "$WAF_DR" | grep -q "APPFW_SCHEMA_VALUE_INCORRECT" && [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ]; then
                    local wp_line
                    wp_line=$(grep -i "wafProtection" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | tr -d '\r')
                    [ -n "$wp_line" ] && echo "  [show aaa parameter]: $wp_line"
                fi
                SC_WARN+=("AppFW/Bot blocks detected in ns.log*")
            else
                echo " -> WAF/Bot: No blocks in recent ns.log*."
            fi

            local MON_FAIL=""
            if [ ${#LOG_NOT[@]} -gt 0 ]; then
                MON_FAIL=$(LC_ALL=C zgrep -HinE "EVENT DEVICE(UP|DOWN)|MON_PROBE|MONITOR_FAILURE|EVENT.*(UP|DOWN)" "${LOG_NOT[@]}" 2>/dev/null | LC_ALL=C grep -viE "ns_cleanup|telemetry_orchestrator" | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 8)
            fi
            [ -n "$MON_FAIL" ] && echo -e "\e[33m[Monitor Flaps]:\e[0m\n$MON_FAIL" || echo " -> Monitors: No recent UP/DOWN flaps in notice.log*."

            if [ -n "$TELEM_STATS" ]; then
                local SSL_FAIL
                SSL_FAIL=$(echo "$TELEM_STATS" | grep -iE 'handshake_fail|cipher_mismatch|retransmit|surgeq|nic_err_|ssl_err_|tcp_err_badchecksum|http_err_server_busy|cc_cpu_use' | grep -v -w '0' | head -n 12)
                [ -n "$SSL_FAIL" ] && echo -e "\e[33m[SSL Telemetry Drops]:\e[0m\n$SSL_FAIL"
            fi

            # Support-bundle extra checks (custom monitor nsumond.log, signedexe.log, GSLB MEP DOWN in showcmds.txt)
            if [ -s "$sroot/var/nslog/signedexe.log" ] && grep -qiE 'unsigned|fail|mismatch|tamper|denied|violation|invalid|error' "$sroot/var/nslog/signedexe.log" 2>/dev/null; then
                echo -e "\e[31m -> [CRITICAL]: Signed-executable integrity alert in var/nslog/signedexe.log (run 'nssec')!\e[0m"
                SC_CRIT+=("Signed-executable integrity violation in var/nslog/signedexe.log (run 'nssec')")
            fi
            local um_log=""
            [ -s "$sroot/var/nslog/nsumond/nsumond.log" ] && um_log="$sroot/var/nslog/nsumond/nsumond.log"
            [ -z "$um_log" ] && [ -s "$sroot/var/nslog/nsumond.log" ] && um_log="$sroot/var/nslog/nsumond.log"
            if [ -n "$um_log" ] && grep -qiE 'error|fail|timeout|refused|critical' "$um_log" 2>/dev/null; then
                echo -e "\e[33m -> [WARNING]: Custom user-monitor (nsumond) errors logged ($um_log -- run 'nsnotice')!\e[0m"
                SC_WARN+=("Custom monitor (nsumond) errors detected (run 'nsnotice')")
            fi
            if [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ] && grep -qi "show gslb site" "$_NS_SHOWCMDS" 2>/dev/null; then
                local gslb_dn
                gslb_dn=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show gslb site" | grep -iE 'Status:[[:space:]]*DOWN|MEP.*(DOWN|failed|disconnected)' | head -n 5)
                if [ -n "$gslb_dn" ]; then
                    echo -e "\e[31m -> [CRITICAL]: GSLB remote site / MEP marked DOWN in showcmds.txt (run 'nsgslb'):\e[0m"
                    echo "$gslb_dn" | sed 's/^/      /'
                    SC_CRIT+=("GSLB remote site / MEP marked DOWN in showcmds.txt (run 'nsgslb')")
                fi
            fi

            # Static config red flags (classic policies, SNI-no-fallback, USIP-no-PBR, SAML)
            if type nsaudit >/dev/null 2>&1; then
                local na_sc
                na_sc=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsaudit --scorecard 2>/dev/null | grep -v "Active SSL/VPN vServer(s) missing certificate" | grep -v "legacy .lic file")
                if [ -n "$na_sc" ]; then
                    while IFS='|' read -r nsev nmsg; do
                        [ -z "$nmsg" ] && continue
                        [ "$nsev" = "CRIT" ] && SC_CRIT+=("$nmsg")
                        [ "$nsev" = "WARN" ] && SC_WARN+=("$nmsg")
                    done <<< "$na_sc"
                fi
            fi

            # Known escalation fingerprints (cached once in _NS_CACHE_DIR for nsdeep 03_system_inventory.txt)
            if type nsfp >/dev/null 2>&1; then
                local fp_sc fsev fmsg
                fp_sc=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsfp --scorecard 2>/dev/null | grep -vE "^(CRIT|WARN)\|\[(B3-AF-LOOP|B3-AF-REST|B1-KEK-EMPTY|C6-NTP-BLIND|C6-NTP-NOSYNC)\]")
                while IFS='|' read -r fsev fmsg; do
                    [ -z "$fmsg" ] && continue
                    [ "$fsev" = "CRIT" ] && SC_CRIT+=("$fmsg")
                    [ "$fsev" = "WARN" ] && SC_WARN+=("$fmsg")
                done <<< "$fp_sc"
            fi

        # ====================================================================
        # BRANCH B: CONSOLE (ADM), CONSOLE AGENT & SDX TRIAGE
        # ====================================================================
        else
            local logdir="$sroot/var/mps/log"

            _step "4/9" "Checking MPS disk hogs & Telemetry pipeline"
            echo -e "\n\e[1m[!] 3. MPS / SDX DISK BLOAT & TELEMETRY STATUS\e[0m"
            echo "-----------------------------------------------------------------------"
            if [ -s "$sroot/shell/disk_usage.txt" ]; then
                if grep -qiE "Total DB Size| size:[[:space:]]*[0-9]+" "$sroot/shell/disk_usage.txt" 2>/dev/null; then
                    echo "[Top 8 Largest PostgreSQL Tables (shell/disk_usage.txt)]:"
                else
                    echo "[Top 8 Space Hogs (shell/disk_usage.txt)]:"
                fi
                _ns_top_disk_usage "$sroot/shell/disk_usage.txt" 8 "  "
            fi
            echo "[Telemetry Verdict]: ${SC_TELEM%%|*} -- ${SC_TELEM#*|}"

            _step "6/9" "Scanning MPS / Agent / DB / LAS / CVE subsystem errors"
            echo -e "\n\e[1m[!] 4. SUBSYSTEM CRITICAL ERRORS ($_NS_TYPE)\e[0m"
            echo "-----------------------------------------------------------------------"

            # Database & Corruption (Console / SDX -- newest logs, exclude healthy table lines, downgrade postmaster.pid)
            if [ "$_NS_TYPE" = "ADM" ] || [ "$_NS_TYPE" = "SDX" ]; then
                local db_files=() dbf
                while IFS= read -r dbf; do [ -n "$dbf" ] && db_files+=("$dbf"); done < <(_ns_collect_logs "$logdir" 2 "DbCorruptionCheck.log" "postgresql-*.log*" "pgxl_node_client*.log*" "pg_ctl.log")
                local db_err="" db_pid_note=""
                if [ ${#db_files[@]} -gt 0 ]; then
                    db_pid_note=$(LC_ALL=C zgrep -HinE "postmaster\.pid" "${db_files[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 4)
                    db_err=$(LC_ALL=C zgrep -HinE "FATAL|PANIC|corrupt|connection slots|No space left|too many clients" "${db_files[@]}" 2>/dev/null | LC_ALL=C grep -viE 'Table is healthy|Verifying table|postmaster\.pid|\[Debug\]' | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-350 | tail -n 8)
                fi
                if [ -n "$db_err" ]; then
                    echo -e "\e[31m[Database / PGXL Critical Errors]:\e[0m"
                    echo "$db_err" | sed 's/^/  /'
                    SC_CRIT+=("PostgreSQL/PGXL FATAL/corruption/connection-slot errors (run 'mpsdb')")
                else
                    echo " -> Database (Postgres/PGXL): No FATAL/corruption errors in recent logs."
                fi
                if [ -n "$db_pid_note" ]; then
                    echo -e "\e[33m -> [NOTE] Postgres boot/lock notice (postmaster.pid):\e[0m"
                    echo "$db_pid_note" | sed 's/^/      /'
                fi
            fi

            # Cloud Agent / SDC (Agent -- newest logs, anchored HTTP codes)
            if [ "$_NS_TYPE" = "ADM_AGENT" ]; then
                local ag_files=() agf
                while IFS= read -r agf; do [ -n "$agf" ] && ag_files+=("$agf"); done < <(_ns_collect_logs "$logdir" 2 "mps_cloudagent.log" "agent_self_healing.log" "register_agent_cloud.py.log")
                while IFS= read -r agf; do [ -n "$agf" ] && ag_files+=("$agf"); done < <(_ns_collect_logs "$sroot/var/sdc/log" 2 "sdc.log")
                local ag_err=""
                if [ ${#ag_files[@]} -gt 0 ]; then
                    ag_err=$(LC_ALL=C zgrep -HinE "\[Error\]|\[ERROR\]|\[FATAL\]|Exception| (407|502|503) |Message Router URL is empty|disconnect|certificate" "${ag_files[@]}" 2>/dev/null | LC_ALL=C cut -c1-450 | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C sed 's|^/[^:]*/||' | LC_ALL=C cut -c1-350 | tail -n 10)
                fi
                if [ -n "$ag_err" ]; then
                    echo -e "\e[31m[Agent / Cloud Tunnel / SDC Errors]:\e[0m"
                    echo "$ag_err" | sed 's/^/  /'
                    SC_CRIT+=("Agent/Cloud/SDC errors detected (run 'mpsagent')")
                else
                    echo " -> Agent / SDC: No critical errors in recent logs."
                fi
            fi

            # Inventory / Service / LAS / CVE (newest logs, exclude [Debug] & healthy JSON, anchor 401/403)
            local mps_files=() mpf
            while IFS= read -r mpf; do [ -n "$mpf" ] && mps_files+=("$mpf"); done < <(_ns_collect_logs "$logdir" 2 "mps_inventory.log" "mps_service.log" "mps_event.log" "cc_on_prem_las.log" "cve_version_check.log*")
            while IFS= read -r mpf; do [ -n "$mpf" ] && mps_files+=("$mpf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "ProdlicSDK*.log*")
            local mps_err=""
            if [ ${#mps_files[@]} -gt 0 ]; then
                mps_err=$(LC_ALL=C zgrep -HinE "\[Error\]|\[Fatal\]|ERROR|FATAL|Traceback| (401|403) |grace|expired|capacity" "${mps_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|no upgrade required' | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-350 | tail -n 12)
            fi
            if [ -n "$mps_err" ]; then
                echo -e "\e[33m[MPS Service / Inventory / LAS / CVE Highlights]:\e[0m"
                echo "$mps_err" | sed 's/^/  /'
                SC_WARN+=("MPS subsystem errors found (run 'mpsinv' / 'mpslic' / 'mpscve')")
            else
                echo " -> MPS Services / LAS / Inventory: No recent errors found."
            fi

            # SDX-specific XenServer & Dom0 Hardware/RAID checks
            if [ "$_NS_TYPE" = "SDX" ]; then
                _step "8/9" "Checking SDX Xen reachability, IPMI & Dom0 RAID"
                echo -e "\n\e[1m[!] 5. SDX XENSERVER & DOM0 HARDWARE / RAID CHECKS\e[0m"
                echo "-----------------------------------------------------------------------"
                if [ -s "$sroot/var/mps/mpsdb/xen.csv" ]; then
                    local xen_unreach
                    xen_unreach=$(awk -F',' '
                        NR==1 { for(i=1;i<=NF;i++) { gsub(/\r|"/, "", $i); col[$i]=i }; next }
                        {
                            c = col["is_xen_reachable"]
                            if (c > 0) {
                                v = tolower($(c)); gsub(/\r|"[[:space:]]*/, "", v)
                                if (v == "false" || v == "0" || v == "no") { print $0; exit }
                            }
                        }
                    ' "$sroot/var/mps/mpsdb/xen.csv" 2>/dev/null)
                    if [ -n "$xen_unreach" ]; then
                        echo -e "\e[31m -> [CRITICAL]: xen.csv reports is_xen_reachable=false!\e[0m"
                        SC_CRIT+=("SDX XenServer Dom0 marked unreachable in xen.csv")
                    fi
                fi
                local xh_bad="" xh_f
                for xh_f in "$sroot"/var/mps/mpsdb/xen_health_*.csv; do
                    [ -s "$xh_f" ] || continue
                    local xh_h
                    xh_h=$(awk 'NR>1' "$xh_f" 2>/dev/null | grep -iE 'fail|down|crit|degraded|error' | head -n 4)
                    [ -n "$xh_h" ] && xh_bad="${xh_bad}${xh_bad:+\n}$(basename "$xh_f"): $xh_h"
                done
                if [ -n "$xh_bad" ]; then
                    echo -e "\e[31m[SDX Xen Health Alerts]:\e[0m"
                    printf '%b\n' "$xh_bad" | head -n 8 | sed 's/^/  /'
                    SC_CRIT+=("SDX xen_health_*.csv degraded/failed alerts (run 'mpshealth')")
                fi
                local sdx_ipmi_f=""
                [ -s "$sroot/var/mps/system_health/ipmi_sensor_list.txt" ] && sdx_ipmi_f="$sroot/var/mps/system_health/ipmi_sensor_list.txt"
                [ -z "$sdx_ipmi_f" ] && [ -n "$_NS_DOM0_ROOT" ] && [ -s "$_NS_DOM0_ROOT/ipmitool-sensor-list.txt" ] && sdx_ipmi_f="$_NS_DOM0_ROOT/ipmitool-sensor-list.txt"
                if [ -n "$sdx_ipmi_f" ]; then
                    local sdx_ipmi
                    sdx_ipmi=$(grep -iE '\|[[:space:]]*(cr|nc|nr|lcr|ucr|lnr|unr|critical|non-recoverable|degraded|fault|failed)[[:space:]]*(\||$)' "$sdx_ipmi_f" 2>/dev/null | head -n 6)
                    if [ -n "$sdx_ipmi" ]; then
                        echo -e "\e[31m[SDX IPMI Sensor Alerts]:\e[0m"
                        echo "$sdx_ipmi" | sed 's/^/  /'
                        SC_CRIT+=("SDX IPMI hardware sensor critical/fault detected")
                    fi
                fi
                if [ -n "$_NS_DOM0_ROOT" ] && [ -s "$_NS_DOM0_ROOT/mdstat.out" ]; then
                    if grep -qE '\(F\)|\[_U\]|\[U_\]|\[__\]' "$_NS_DOM0_ROOT/mdstat.out" 2>/dev/null; then
                        echo -e "\e[31m -> [CRITICAL]: Degraded/Failed Dom0 Software RAID in mdstat.out!\e[0m"
                        cat "$_NS_DOM0_ROOT/mdstat.out" | sed 's/^/      /'
                        SC_CRIT+=("SDX Dom0 Software RAID degraded/failed (mdstat.out)")
                    else
                        echo " -> Dom0 RAID (mdstat.out): OK."
                    fi
                fi
                if [ -n "$_NS_DOM0_ROOT" ] && [ -s "$_NS_DOM0_ROOT/df-alT.out" ]; then
                    local d0_full
                    d0_full=$(awk '
                        NR==1 { next }
                        $2 ~ /^(tmpfs|devtmpfs|devpts|proc|sysfs)$/ { next }
                        $NF == "/dev" || $NF == "/proc" || $NF == "/sys" { next }
                        {
                            for (i=1; i<=NF; i++) {
                                if ($i ~ /^[0-9]+%$/) {
                                    p = $i; gsub(/%/, "", p)
                                    if ((p + 0) >= 90) { print $0; break }
                                }
                            }
                        }
                    ' "$_NS_DOM0_ROOT/df-alT.out" 2>/dev/null)
                    if [ -n "$d0_full" ]; then
                        echo -e "\e[31m -> [CRITICAL]: Dom0 partition >=90% full (df-alT.out):\e[0m"
                        echo "$d0_full" | sed 's/^/      /'
                        SC_CRIT+=("SDX Dom0 disk partition >=90% full")
                    fi
                fi
            fi
            if type nsfp >/dev/null 2>&1; then
                local b_fp_sc2 fsev2 fmsg2
                b_fp_sc2=$(_NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsfp --scorecard 2>/dev/null)
                while IFS='|' read -r fsev2 fmsg2; do
                    [ -z "$fmsg2" ] && continue
                    [ "$fsev2" = "CRIT" ] && SC_CRIT+=("$fmsg2")
                    [ "$fsev2" = "WARN" ] && SC_WARN+=("$fmsg2")
                done <<< "$b_fp_sc2"
            fi
        fi

        fi

        # --- EXECUTIVE SCORECARD ---
        _ns_bundle_meta "$_NS_ROOT" "$_NS_TYPE" >/dev/null 2>&1 || true
        local sc_cov="$_NS_META_COV"
        [ -n "$_NS_META_COV_MISS" ] && sc_cov="PARTIAL (missing: $_NS_META_COV_MISS)"
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m [EXECUTIVE SCORECARD] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        echo "  [COVERAGE]  $sc_cov"
        echo "  [TELEMETRY] ${SC_TELEM%%|*} -- ${SC_TELEM#*|}"
        if [ ${#SC_CRIT[@]} -eq 0 ] && [ ${#SC_WARN[@]} -eq 0 ]; then
            if [ "$_NS_META_COV" = "PARTIAL" ]; then
                echo -e "\e[33m  [PARTIAL BUNDLE] No issues flagged in available files, but core artifacts are missing ($_NS_META_COV_MISS).\e[0m"
            else
                echo -e "\e[32m  [ALL CLEAR] No critical silent killers or warnings flagged in Phase 1.\e[0m"
            fi
        else
            local item _seen_sc="|"
            for item in "${SC_CRIT[@]}"; do
                case "$_seen_sc" in *"|C:$item|"*) continue ;; esac
                _seen_sc="${_seen_sc}C:$item|"
                echo -e "\e[31m  [CRITICAL]  $item\e[0m"
            done
            for item in "${SC_WARN[@]}"; do
                case "$_seen_sc" in *"|W:$item|"*) continue ;; esac
                _seen_sc="${_seen_sc}W:$item|"
                echo -e "\e[33m  [WARNING]   $item\e[0m"
            done
        fi
        echo -e "\e[1m=======================================================================\e[0m"
    } > "$TMP_RPT"

    _ns_spin_stop

    if [ "$SILENT_END" -eq 0 ]; then
        cat "$TMP_RPT"
    fi

    [ -n "$LNS_TMP" ] && rm -f "$LNS_TMP"
    local tmp_plain
    tmp_plain=$(mktemp "/tmp/ns_trip.XXXXXX")
    _ns_strip_ansi < "$TMP_RPT" > "$tmp_plain"
    rm -f "$TMP_RPT"
    _ns_write_atomic "$REPORT" "$tmp_plain"

    if [ "$SILENT_END" -eq 0 ]; then
        echo -e "\n\e[32m[OK] Phase 1 report saved to: $REPORT\e[0m"
    fi

    # --- PHASE 2: RUN AUTO-DETECTED 'show' SUITE ---
    if [ "$RUN_SHOW" -eq 1 ]; then
        if [ "$SHOW_FAST" -eq 1 ]; then
            nsshow -f
        else
            nsshow
        fi
    fi

    trap - INT
    unset -f _step
    if [ "$SILENT_END" -eq 0 ]; then
        local elapsed=$((SECONDS - t_start))
        printf '\a\033[32m[DONE]\033[0m nstriage completed in %ss | Reports in: %s\n' "$elapsed" "$OUTDIR"
    fi
}

# --------------------------------------------------------------------
# 3. SINGLE-NODE DOSSIER WORKER (_nsdeep_run_node -- CALLED BY nsdeep)
# --------------------------------------------------------------------
_nsdeep_run_node() {
    local QUICK_MODE="$1"
    local TIME_SLICE="$2"
    local t0=$SECONDS
    export _NS_CACHE_DIR
    _NS_CACHE_DIR=$(mktemp -d "/tmp/ns_cache.XXXXXX")
    trap '_ns_spin_stop; [ -n "${_NS_CACHE_DIR:-}" ] && rm -rf "$_NS_CACHE_DIR"' EXIT INT

    if [ "$_NS_TYPE" = "NSCONF" ] && [ -f "$_NS_ROOT" ]; then _ns_populate_ctx_details; else _ns_ctx 1 || return 1; fi
    local OUTDIR
    OUTDIR=$(_ns_case_triage_dir --mkdir)
    local BTYPE="$_NS_TYPE"
    local BNAME
    BNAME=$(basename "$_NS_ROOT")
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    local mode_lbl="FULL"
    local max_rot=5 max_raw=50000 max_out=1000
    if [ "$QUICK_MODE" -eq 1 ]; then
        mode_lbl="QUICK (-q)"
        max_rot=1; max_raw=20000; max_out=500
    fi

    local is_static_only=0
    local total_steps=4
    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then
        total_steps=5
    elif [ "$BTYPE" = "BACKUP_FULL" ]; then
        is_static_only=1; total_steps=3
    elif [ "$BTYPE" = "BACKUP_BASIC" ] || [ "$BTYPE" = "NSCONF" ]; then
        is_static_only=1; total_steps=2
    fi

    echo -e "\n\e[1;36m================================================================================\e[0m"
    echo -e "\e[1m  NSDEEP DOSSIER [$mode_lbl] -> $BNAME [$BTYPE]\e[0m"
    echo -e "  Output Folder : \e[32m$OUTDIR\e[0m
  File Prefix   : \e[36m${_NS_FILE_PREFIX}_\e[0m"
    echo -e "\e[1;36m================================================================================\e[0m"

    # --- STEP 1: 01_nstriage_report.txt ---
    local s1=$SECONDS
    printf "  [1/%d] Generating 01_nstriage_report.txt (Phase 1 Scorecard)..." "$total_steps"
    _NS_INTERNAL_CALL=1 nstriage -q --silent-end >/dev/null 2>&1
    _ns_spin_stop
    if [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [1/%d] Generating 01_nstriage_report.txt (Phase 1 Scorecard)..." "$total_steps" >/dev/tty; } 2>/dev/null || true; fi
    printf " DONE (%ds)\n" "$((SECONDS - s1))"

    # --- STEP 2: 02_show_triage.txt (Live ticker with >180s yellow slow hint & 's' skip; skipped on Backups/NSCONF) ---
    local step_inv=3 step_log=4 step_diff=5 show_ok=0
    if [ "$is_static_only" -eq 1 ]; then
        step_inv=2; step_diff=3
    else
        local s2=$SECONDS
        printf "  [2/%d] Generating 02_show_triage.txt ('show' %s)...\n" "$total_steps" "$mode_lbl"
        if _have show; then
            if [ "$QUICK_MODE" -eq 1 ]; then
                _NS_INTERNAL_CALL=1 nsshow -f --noprompt >/dev/null 2>&1
            else
                _NS_INTERNAL_CALL=1 nsshow --noprompt >/dev/null 2>&1
            fi
            _ns_spin_stop
            local f02="$OUTDIR/${_NS_FILE_PREFIX}_02_show_triage.txt"
            if [ -s "$f02" ] && ! grep -q "\[GUARD\] 'show --adm' requires standard" "$f02" 2>/dev/null; then
                show_ok=1
            fi
            printf "  [2/%d] 02_show_triage.txt DONE (%ds)\n" "$total_steps" "$((SECONDS - s2))"
        else
            local f02_tmp
            f02_tmp=$(mktemp "/tmp/ns_s02.XXXXXX")
            {
                _ns_report_header "02 SERVER 'show' SUITE TRIAGE ($BTYPE)" "$mode_lbl"
                echo "PHASE 2 SHOW TRIAGE SKIPPED: 'show' utility not installed on this host (native fallbacks included in 03_system_inventory.txt)."
            } > "$f02_tmp"
            _ns_write_atomic "$OUTDIR/${_NS_FILE_PREFIX}_02_show_triage.txt" "$f02_tmp"
            printf "  [2/%d] 02_show_triage.txt SKIPPED (no 'show' binary; fallbacks enabled in 03_)\n" "$total_steps"
        fi
    fi

    # --- STEP 3: 03_system_inventory.txt (Zero-overlap architecture & audits + exact line-numbered TOC) ---
    local s3=$SECONDS
    printf "  [%d/%d] Generating 03_system_inventory.txt (TOC + Architecture & Audits)..." "$step_inv" "$total_steps"
    local inv_meta inv_body inv_toc
    inv_meta=$(mktemp "/tmp/ns_inv_m.XXXXXX")
    inv_body=$(mktemp "/tmp/ns_inv_b.XXXXXX")
    inv_toc=$(mktemp "/tmp/ns_inv_t.XXXXXX")

    {
        _ns_report_header "03 SYSTEM INVENTORY, ARCHITECTURE & AUDITS" "$mode_lbl"
        echo "  Note         : System dashboard (sysinfo) & Executive Scorecard are at the top of 01_nstriage_report.txt."
    } > "$inv_meta"

    # Build queued sections dynamically so [$step_inv/$total_steps] & ($inv_idx/$inv_total) are 100% exact (BUG-07)
    local q_titles=() q_cmds=()
    _q_inv() { q_titles+=("$1"); shift; q_cmds+=("$*"); }

    local has_gw=0 has_gslb=0 has_ch=0
    [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1 && has_gw=1
    if { [ -s "$_NS_ROOT/shell/gslb_running_config.conf" ] || { [ -n "$_NS_CONF" ] && grep -qiE '^add gslb (vserver|site) ' "$_NS_CONF" 2>/dev/null; }; } && type nsgslb >/dev/null 2>&1; then has_gslb=1; fi
    if [ -r "$_NS_ROOT/var/log/callhome.log" ] || [ -r "$_NS_ROOT/nsconfig/.callhome.conf" ] || [ -d "$_NS_ROOT/var/mastools/logs" ] || _ns_has_glob "$_NS_ROOT/var/log/mastools*.log*" || _ns_has_glob "$_NS_ROOT/var/log/admautoreg.log*"; then has_ch=1; fi

    _ns_gw_ptr() {
        echo "  -> Full 8-section Gateway <-> CVAD boundary proof, Wireshark filters & CVAD handoff note saved to:"
        echo "     ${_NS_FILE_PREFIX}_07_gw_cvad_report.txt  (generated once without duplication)"
    }

    if [ "$BTYPE" = "BACKUP_FULL" ]; then
        _q_inv "STATIC CONFIG & BACKUP AUDIT (nsaudit)" "nsaudit"
        _q_inv "KNOWN ESCALATION FINGERPRINTS (nsfp)" "nsfp"
        [ "$has_gw" -eq 1 ] && _q_inv "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" "_ns_gw_ptr"
        _q_inv "TOPOLOGY & IPs (nsips)" "nsips"
        _q_inv "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" "nslist"
        _q_inv "OFFLINE SSL CERTIFICATE AUDIT (nscerts)" "nscerts"
        _q_inv "SSL CHAINS & BINDINGS (nscerts -b)" "nscerts -b"
        _q_inv "3-TIER EFFECTIVE TLS & CIPHER MATRIX (nstls)" "nstls"
        _q_inv "LICENSE & LAS JSON AUDIT (nslic)" "nslic"
        _q_inv "CONFIG SECURITY, THEMES & PERSISTENCE (nssec)" "nssec"
    elif [ "$BTYPE" = "BACKUP_BASIC" ] || [ "$BTYPE" = "NSCONF" ]; then
        _q_inv "STATIC CONFIG & UPGRADE AUDIT (nsaudit)" "nsaudit"
        _q_inv "KNOWN ESCALATION FINGERPRINTS (nsfp)" "nsfp"
        [ "$has_gw" -eq 1 ] && _q_inv "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" "_ns_gw_ptr"
        _q_inv "TOPOLOGY & IPs (nsips)" "nsips"
        _q_inv "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" "nslist"
        _q_inv "SSL CHAINS & BINDINGS (nscerts -b)" "nscerts -b"
        _q_inv "3-TIER EFFECTIVE TLS & CIPHER MATRIX (nstls)" "nstls"
        _q_inv "CONFIG SECURITY & PERSISTENCE (nssec)" "nssec"
    elif [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then
        _q_inv "STATIC CONFIG & UPGRADE AUDIT (nsaudit)" "nsaudit"
        _q_inv "KNOWN ESCALATION FINGERPRINTS (nsfp)" "nsfp"
        [ "$has_gw" -eq 1 ] && _q_inv "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" "_ns_gw_ptr"
        _q_inv "TOPOLOGY & IPs (nsips)" "nsips"
        _q_inv "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" "nslist"
        _q_inv "SSL CERTIFICATES STATUS (nscerts)" "nscerts"
        _q_inv "SSL CHAINS & BINDINGS (nscerts -b)" "nscerts -b"
        _q_inv "3-TIER EFFECTIVE TLS & CIPHER MATRIX (nstls)" "nstls"
        _q_inv "HA NODE STATE & SYNC (nsha)" "nsha"
        _q_inv "LICENSE & LAS JSON AUDIT (nslic)" "nslic"
        _q_inv "SECURITY & LOGIN SWEEP (nssec)" "nssec"
        _q_inv "OFFLINE NEWNSLOG EVENTS & DROPS (nsoffline)" "nsoffline"
        [ "$has_gslb" -eq 1 ] && _q_inv "GSLB & MEP SYNC AUDIT (nsgslb)" "nsgslb"
        [ "$has_ch" -eq 1 ]   && _q_inv "CALLHOME & BUILT-IN AGENT (mpstelem --meta)" "mpstelem --meta"
        if [ "$show_ok" -eq 0 ]; then
            _q_inv "ROUTING TABLE [FALLBACK] (nsroute)" "nsroute"
            _q_inv "PROCESS SNAPSHOT [FALLBACK] (nsps)" "nsps"
            _q_inv "CORE / CRASH DUMPS & UNO [FALLBACK] (nscrashes)" "nscrashes"
            _q_inv "REBOOTS & PANICS [FALLBACK] (nsboot)" "nsboot"
        fi
    else
        _q_inv "KNOWN ESCALATION FINGERPRINTS (nsfp)" "nsfp"
        _q_inv "MPS / SDX HEALTH, CERTS & DISK HOGS (mpshealth --meta)" "mpshealth --meta"
        _q_inv "TELEMETRY PIPELINE SUMMARY (mpstelem --meta)" "mpstelem --meta"
        _q_inv "LICENSING / LAS TABLES (mpslic --meta)" "mpslic --meta"
        _q_inv "INVENTORY & OOS / STOP SUMMARY (mpsinv --meta)" "mpsinv --meta"
        if [ "$BTYPE" = "ADM_AGENT" ]; then
            _q_inv "AGENT TUNNEL, PROXY, TLS & SDC (mpsagent)" "mpsagent"
        else
            _q_inv "DATABASE / POSTGRES TABLES & CORRUPTION (mpsdb --meta)" "mpsdb --meta"
        fi
        if [ "$BTYPE" = "ADM" ]; then
            _q_inv "CVE & STALE-INVENTORY AUDIT (mpscve)" "_NS_NO_SHOW=1 mpscve --meta"
        fi
        _q_inv "SECURITY & LOGIN SWEEP (nssec)" "nssec"
        if [ "$show_ok" -eq 0 ]; then
            _q_inv "ROUTING TABLE [FALLBACK] (nsroute)" "nsroute"
            _q_inv "PROCESS SNAPSHOT [FALLBACK] (nsps)" "nsps"
            _q_inv "CORE / CRASH DUMPS [FALLBACK] (nscrashes)" "nscrashes"
            _q_inv "REBOOTS & PANICS [FALLBACK] (nsboot)" "nsboot"
        fi
    fi

    local inv_total=${#q_titles[@]} inv_idx=0 qi
    for qi in "${!q_titles[@]}"; do
        inv_idx=$((qi + 1))
        local title="${q_titles[$qi]}" cmd_str="${q_cmds[$qi]}"
        _ns_spin_start "[$step_inv/$total_steps] Inventory ($inv_idx/$inv_total): $title"
        local cur_line=$(( $(wc -l < "$inv_body" | tr -d ' ') + 1 ))
        printf '%d|%s\n' "$cur_line" "$title" >> "$inv_toc"
        {
            echo "================================================================================"
            echo ">>> SECTION: $title"
            echo "================================================================================"
            _NS_INTERNAL_CALL=1 _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 eval "$cmd_str" 2>&1 | _ns_strip_ansi
            echo ""
        } >> "$inv_body"
        _ns_spin_stop
    done
    unset -f _q_inv _ns_gw_ptr

    _ns_write_with_toc "$OUTDIR/${_NS_FILE_PREFIX}_03_system_inventory.txt" "03 SYSTEM INVENTORY ($BNAME | $BTYPE)" "$inv_meta" "$inv_body" "$inv_toc"
    rm -f "$inv_meta" "$inv_body" "$inv_toc"
    _ns_spin_stop
    if [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [%d/%d] Generating 03_system_inventory.txt (TOC + Architecture & Audits)..." "$step_inv" "$total_steps" >/dev/tty; } 2>/dev/null || true; fi
    printf " DONE (%ds)\n" "$((SECONDS - s3))"

    # --- STEP 4: 04_recent_logs.txt (Skipped cleanly for Backups & standalone ns.conf) ---
    if [ "$is_static_only" -eq 0 ]; then
    local s4=$SECONDS
    printf "  [4/%d] Generating 04_recent_logs.txt (Smart Dedup, max %d rot / %d raw)..." "$total_steps" "$max_rot" "$max_raw"
    local log_meta log_body log_toc
    log_meta=$(mktemp "/tmp/ns_log_m.XXXXXX")
    log_body=$(mktemp "/tmp/ns_log_b.XXXXXX")
    log_toc=$(mktemp "/tmp/ns_log_t.XXXXXX")

    {
        _ns_report_header "04 RECENT LOGS & SMART DEDUP (Event Scorecards + Timelines)" "$mode_lbl"
        echo "  Dedup Caps   : Max Rotated Files=$max_rot | Raw Ceiling=$max_raw | Timeline Cap=$max_out"
        [ -n "$TIME_SLICE" ] && echo "Time Slice   : $TIME_SLICE"
        echo "Generated At : $(date '+%Y-%m-%d %H:%M:%S %Z')"
    } > "$log_meta"

    # Helper: select newest max_rot files per base (or dated glob), then scan oldest->newest chronologically with LC_ALL=C
    local sec_idx=0 sec_total=8
    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then sec_total=7
    elif [ "$BTYPE" = "ADM_AGENT" ]; then sec_total=10
    fi
    _log_dedup_section() {
        local title="$1"
        local ldir="$2"
        local pattern="$3"
        local exclude_pat="$4"
        shift 4
        local bases=("$@")
        sec_idx=$((sec_idx + 1))

        local cur_line=$(( $(wc -l < "$log_body" | tr -d ' ') + 1 ))
        printf '%d|%s\n' "$cur_line" "$title" >> "$log_toc"

        local files=() b f
        local seen_f="|"
        for b in "${bases[@]}"; do
            local batch=()
            case "$b" in
                *"*"*)
                    while IFS= read -r f; do [ -n "$f" ] && batch+=("$f"); done < <(_ns_list_dated_logs "$ldir" "$b" "$((max_rot + 1))")
                    ;;
                *)
                    while IFS= read -r f; do [ -n "$f" ] && batch+=("$f"); done < <(_ns_list_rotated_logs "$ldir" "$b" "$max_rot")
                    ;;
            esac
            local bi=$(( ${#batch[@]} - 1 ))
            while [ "$bi" -ge 0 ]; do
                f="${batch[$bi]}"
                case "$seen_f" in *"|$f|"*) ;; *) seen_f="${seen_f}${f}|"; files+=("$f") ;; esac
                bi=$((bi - 1))
            done
        done

        _ns_spin_start "[4/$total_steps] Logs ($sec_idx/$sec_total): zgrep+dedup ${#files[@]} file(s) -> ${title:0:36}"
        {
            echo "================================================================================"
            echo ">>> LOG SECTION: $title"
            echo "    Files Scanned (newest ceiling, chronological order): ${#files[@]}"
            echo "================================================================================"
            if [ ${#files[@]} -eq 0 ]; then
                echo " -> No matching log files found in $ldir."
            elif [ -n "$exclude_pat" ]; then
                LC_ALL=C zgrep -HinE -- "$pattern" "${files[@]}" 2>/dev/null | LC_ALL=C grep -ivE -- "$exclude_pat" | _ns_strip_ansi | _ns_smart_dedup "$max_raw" "$max_out"
            else
                LC_ALL=C zgrep -HinE -- "$pattern" "${files[@]}" 2>/dev/null | _ns_strip_ansi | _ns_smart_dedup "$max_raw" "$max_out"
            fi
            echo ""
        } >> "$log_body"
        _ns_spin_stop
    }

    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then
        local vld="$_NS_ROOT/var/log"
        _log_dedup_section "APPFW & BOT BLOCKS (ns.log*)" "$vld" "APPFW_[A-Z_]+|BOT_[A-Z_]+" "" "ns.log"
        _log_dedup_section "AAA / SAML / LDAP / LOGIN / EPA (ns.log*)" "$vld" "LOGIN_FAILED|SAML|LDAP|EPA_FAIL|AAA" "CMD_EXECUTED" "ns.log"
        _log_dedup_section "SSLVPN / STA / ICA (ns.log* & nsvpn.log*)" "$vld" "sslvpn|STA ticket|ICA|VPN_|LOGIN_FAILED" "CMD_EXECUTED" "ns.log" "nsvpn.log"
        _log_dedup_section "MONITOR & SERVICE FLAPS (notice.log*)" "$vld" "EVENT DEVICE(UP|DOWN)|MON_PROBE|MONITOR_FAILURE|EVENT.*(UP|DOWN)" "ns_cleanup|telemetry_orchestrator" "notice.log"
        _log_dedup_section "HTTP 5xx ERRORS (httperror*.log*)" "$vld" " 5[0-9]{2} " "" "httperror.log" "httperror-vpn.log"
        _log_dedup_section "NITRO API ERRORS (nitro.log*)" "$vld" '"severity":[[:space:]]*"ERROR"|"errorcode":|fail|error' 'Status "Success"|"errorcode":[[:space:]]*0' "nitro.log"
        _log_dedup_section "SYSTEM / KERNEL / HA / ARP (messages*)" "$vld" "panic|core dumped|exited on signal|Version Mismatch|PARTIAL_FAIL|failover|duplicate IP|moved from|grace period|license.*expired" "" "messages"
    else
        local mld="$sroot/var/mps/log"
        local vld="$sroot/var/log"
        local mps_noise='\[Debug\]|"errorcode":[[:space:]]*0|"severity":[[:space:]]*"NONE"|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|error_code:[[:space:]]*0|failed condition check|servererrorpage\.aspx'
        if [ "$BTYPE" = "ADM_AGENT" ]; then
            _log_dedup_section "CLOUD AGENT ERRORS (mps_cloudagent.log*)" "$mld" "\[Error\]|\[FATAL\]|errorcode:|AgentMsgRouterClient|disconnect|proxy|ssl|tls| (407|502|503) " "$mps_noise" "mps_cloudagent.log"
            _log_dedup_section "AGENT SELF-HEALING, TIME-SYNC & REGISTRATION" "$mld" "ERROR|WARN|FAIL|CRITICAL|exception|Traceback|crash|restart|timeout|skew|drift" "${mps_noise}|\[INFO\]" "agent_self_healing.log" "register_agent_cloud.py.log" "agent_upgrade.log" "agent_diag*.log*" "agent_time_sync*.log*"
        fi
        _log_dedup_section "SDC ERRORS (var/sdc/log/sdc.log*)" "$sroot/var/sdc/log" "\[ERROR\]|\[CRITICAL\]|Exception|Traceback|fail" "$mps_noise" "sdc.log"
        _log_dedup_section "TELEMETRY & FORWARDERS (nstelemetry.log*, tlmy_*)" "$mld" "ERROR|FATAL|Traceback|fail| (401|403|407|502|503) |proxy|ssl|tls|timeout" "$mps_noise" "nstelemetry.log" "tlmy_forwarder.py.log" "tlmy_insights_forwarder.py.log" "console_tlmy_download.py.log" "service_tlmy_diagnostics.py.log" "onprem_tlmy_diagnostics.py.log"
        _log_dedup_section "INVENTORY, SERVICE & EVENT ERRORS" "$mld" "\[Error\]|\[Fatal\]|ERROR|FATAL|Traceback| (401|403) |timeout|refused" "$mps_noise" "mps_inventory.log" "mps_service.log" "mps_event.log"
        _log_dedup_section "APPFLOW DECODER & ANALYTICS (mps_af*)" "$mld" "\[Error\]|\[Fatal\]|ERROR|FATAL|Exception|overflow|queue full|drop(ped|ping)?" "$mps_noise" "mps_afdecoder.log" "mps_afanalytics.log"
        _log_dedup_section "DATABASE / PGXL / POSTGRES ERRORS" "$mld" "FATAL|PANIC|ERROR|connection slots|corrupt|No space left|deadlock" "Table is healthy|Verifying table|\[Debug\]" "postgresql-*.log*" "pgxl_node_client*.log*" "pg_ctl.log" "DbCorruptionCheck.log"
        _log_dedup_section "LICENSING / LAS / PRODLIC ERRORS" "$mld" "error|fail|grace|expired|denied|entitlement|timeout" "$mps_noise" "cc_on_prem_las.log" "*cloud_connect_diagnostics*.log*" "mps_cloudconnect.log" "license*.log*"
        _log_dedup_section "CVE & ADVISORIES (cve_*.log*)" "$mld" "CVE-|vulnerable|error|fail" "no upgrade required|\[Debug\]" "cve_version_check.log*" "cve_upgrade.log*"
        _log_dedup_section "SYSTEM MESSAGES (var/log/messages*, lstream & ProdlicSDK)" "$vld" "error|fail|panic|core dumped|capacity|grace" "debugger_on_panic|panic_on_nmi|initmas:" "messages" "lstream.log*" "ProdlicSDK*.log*" "license.log"
    fi

    # Optional -t "<timestamp>" Cross-Log Incident Slice
    if [ -n "$TIME_SLICE" ]; then
        local cur_line=$(( $(wc -l < "$log_body" | tr -d ' ') + 1 ))
        printf '%d|%s\n' "$cur_line" "INCIDENT TIME SLICE (-t '$TIME_SLICE')" >> "$log_toc"
        {
            echo "================================================================================"
            echo ">>> INCIDENT TIME SLICE (-t '$TIME_SLICE')"
            echo "================================================================================"
            local t_files=() tf
            while IFS= read -r tf; do [ -n "$tf" ] && t_files+=("$tf"); done < <(_ns_collect_logs "$sroot/var/log" "$max_rot" "ns.log" "messages" "notice.log" "httperror.log" "httperror-vpn.log" "nitro.log")
            [ -d "$sroot/var/mps/log" ] && while IFS= read -r tf; do [ -n "$tf" ] && t_files+=("$tf"); done < <(_ns_collect_logs "$sroot/var/mps/log" "$max_rot" "mps_cloudagent.log" "mps_inventory.log" "mps_service.log" "nstelemetry.log" "onprem_cloud_connect_diagnostics.log")
            [ -d "$sroot/var/sdc/log" ] && while IFS= read -r tf; do [ -n "$tf" ] && t_files+=("$tf"); done < <(_ns_collect_logs "$sroot/var/sdc/log" "$max_rot" "sdc.log")
            if [ ${#t_files[@]} -gt 0 ]; then
                LC_ALL=C zgrep -HinE -- "$TIME_SLICE" "${t_files[@]}" 2>/dev/null | _ns_strip_ansi | LC_ALL=C sed 's|^/[^:]*/||' | LC_ALL=C cut -c1-450 | head -n "$max_out"
            else
                echo " -> No logs available to slice."
            fi
            echo ""
        } >> "$log_body"
    fi

    _ns_write_with_toc "$OUTDIR/${_NS_FILE_PREFIX}_04_recent_logs.txt" "04 RECENT LOGS & SMART DEDUP ($BNAME | $BTYPE)" "$log_meta" "$log_body" "$log_toc"
    rm -f "$log_meta" "$log_body" "$log_toc"
    if [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [4/%d] Generating 04_recent_logs.txt (Smart Dedup, max %d rot / %d raw)..." "$total_steps" "$max_rot" "$max_raw" >/dev/tty; } 2>/dev/null || true; fi
    printf " DONE (%ds)\n" "$((SECONDS - s4))"

    fi

    # --- STEP 5: 05_config_diff.txt (ADC / BLX Saved-vs-Running + BACKUP_FULL save/upgrade history) ---
    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ] || [ "$BTYPE" = "BACKUP_FULL" ]; then
        local s5=$SECONDS
        local diff_lbl="Full Saved vs Running Diff"
        [ "$BTYPE" = "BACKUP_FULL" ] && diff_lbl="Backup Config History Diff (ns.conf.0 & NS*)"
        printf "  [%d/%d] Generating 05_config_diff.txt (%s)..." "$step_diff" "$total_steps" "$diff_lbl"
        _ns_spin_start "[$step_diff/$total_steps] Running nsdiff -f ($diff_lbl)"
        local f05_tmp
        f05_tmp=$(mktemp "/tmp/ns_d05.XXXXXX")
        {
            _ns_report_header "05 SAVED VS. RUNNING & HISTORICAL CONFIG DIFF (nsdiff -f)" "$mode_lbl"
            _NS_INTERNAL_CALL=1 _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsdiff -f 2>&1 | _ns_strip_ansi
        } > "$f05_tmp"
        _ns_write_atomic "$OUTDIR/${_NS_FILE_PREFIX}_05_config_diff.txt" "$f05_tmp"
        _ns_spin_stop
        if [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [%d/%d] Generating 05_config_diff.txt (%s)..." "$step_diff" "$total_steps" "$diff_lbl" >/dev/tty; } 2>/dev/null || true; fi
        printf " DONE (%ds)\n" "$((SECONDS - s5))"
    fi

    # --- BONUS AUTO-REPORT: 07_gw_cvad_report.txt (Auto-generated whenever Gateway VPN vServers exist) ---
    if [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1; then
        local sgw=$SECONDS
        printf "  [+] Generating 07_gw_cvad_report.txt (Gateway <-> CVAD Boundary Proof)..."
        _ns_spin_start "[+] Running nsgw -s (Gateway <-> CVAD Boundary Report)"
        _NS_INTERNAL_CALL=1 _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsgw -s >/dev/null 2>&1
        _ns_spin_stop
        if [ "${_NS_NO_TTY:-0}" != "1" ] && [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [+] Generating 07_gw_cvad_report.txt (Gateway <-> CVAD Boundary Proof)..." >/dev/tty; } 2>/dev/null || true; fi
        printf " DONE (%ds)\n" "$((SECONDS - sgw))"
    fi

    unset -f _log_dedup_section
    [ -n "${_NS_CACHE_DIR:-}" ] && rm -rf "$_NS_CACHE_DIR" && unset _NS_CACHE_DIR
    trap - EXIT INT
    echo -e "  \e[32m[NODE COMPLETE]\e[0m Finished $BNAME in $((SECONDS - t0))s -> $OUTDIR"
}

# --------------------------------------------------------------------
# 4. REUSABLE CASE SUMMARY BUILDER & CASE DOSSIER GENERATOR (nsdeep)
# --------------------------------------------------------------------
_ns_build_case_summary() {
    local csum_dir="$1" mode_lbl="${2:-AUTO}" quiet="${3:-0}"
    [ -d "$csum_dir" ] || return 1

    local rpts=() r
    while IFS= read -r r; do
        [ -f "$r" ] && rpts+=("$r")
    done < <(find "$csum_dir" -mindepth 2 -maxdepth 2 -type f -name "*_01_nstriage_report.txt" 2>/dev/null | sort)

    local tot_r=${#rpts[@]}
    if [ "$tot_r" -lt 2 ]; then
        return 0
    fi

    local tbase="${csum_dir##*/}"
    local csum_num="${tbase%_triage}"
    local case_root
    case_root=$(dirname "$csum_dir")
    local csum_file="$csum_dir/${csum_num}_00_CASE_SUMMARY.txt"
    local csum_tmp
    csum_tmp=$(mktemp "/tmp/ns_csum.XXXXXX")

    {
        echo "================================================================================"
        echo "  FILE PURPOSE : 00 ONE-PAGE EXECUTIVE CASE SUMMARY ($tot_r BUNDLES)"
        echo "  CASE / ROOT  : Case $csum_num  |  $case_root"
        echo "  REPORT BUILT : $(date '+%Y-%m-%d %H:%M:%S %Z')  |  Mode: $mode_lbl"
        echo "================================================================================"
        echo ""
        echo "[1. BUNDLE INVENTORY & ARTIFACT COVERAGE]:"
        echo "--------------------------------------------------------------------------------"
        local rpt01
        for rpt01 in "${rpts[@]}"; do
            grep -E "^  (CASE / NODE|FIRMWARE|BUNDLE TIME|COVERAGE)" "$rpt01" 2>/dev/null
            echo "  ------------------------------------------------------------------------------"
        done
        echo ""
        echo "[2. COMBINED EXECUTIVE SCORECARDS ACROSS ALL NODES]:"
        echo "--------------------------------------------------------------------------------"
        for rpt01 in "${rpts[@]}"; do
            local nd_lbl
            nd_lbl=$(basename "$(dirname "$rpt01")")
            echo ">>> NODE: $nd_lbl"
            awk '/\[EXECUTIVE SCORECARD\]/{f=1; next} f && /^===/{if(c++) exit; next} f{print "  " $0}' "$rpt01" 2>/dev/null
            echo ""
        done
        local m00="$csum_dir/${csum_num}_00_cross_bundle_match.txt"
        if [ -f "$m00" ]; then
            echo "[3. CROSS-BUNDLE PARITY & FIRMWARE HIGHLIGHTS (see 00_cross_bundle_match.txt)]:"
            echo "--------------------------------------------------------------------------------"
            grep -E "PAIRING TYPE|\[ADC Actual\]|\[ADM Polled\]|\[FIRMWARE JUMP\]|\[HA Config Parity\]|\[CRITICAL\] RPC Node" "$m00" 2>/dev/null | sed 's/^/  /'
        fi
    } > "$csum_tmp"
    _ns_write_atomic "$csum_file" "$csum_tmp"
    if [ "$quiet" != "1" ]; then
        echo -e "\e[32m[OK] One-page case summary saved ($tot_r bundles): $csum_file\e[0m"
    fi
    return 0
}

nsdeep() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsdeep" || return 1; fi
    local QUICK_MODE=0
    local ALL_MODE=0
    local LATEST_MODE=0
    local UNPACK_FIRST=0
    local CONSOLIDATE_MODE=0
    local JOBS=1
    local TIME_SLICE=""

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsdeep [-q] [-u] [-a | -L] [-j <N>] [-c] [-t \"<timestamp_pattern>\"]"
                echo ""
                echo "What it does:"
                echo "  One-command WinSCP-ready Case Dossier generator. Strictly read-only."
                echo "  Adapts automatically to where you run it:"
                echo "    - Inside a bundle : Runs immediately on that node with zero prompts (and"
                echo "                        refreshes 00_CASE_SUMMARY.txt if sibling nodes exist)."
                echo "    - At a case root  : Discovers all extracted bundles (ADC, BLX, SDX,"
                echo "                        hosted SDX VPXs, Console, Agent, Backups, ns.conf),"
                echo "                        badges [OLDER SNAPSHOT] & [ABBR-DUP], opens a picker"
                echo "                        ('1-4', 'A -1', 'L'=Latest/Full, 'A'=All), runs nodes"
                echo "                        (optionally in parallel with -j N), and builds 00_*."
                echo ""
                echo "Options:"
                echo "  -q, --quick        Fast live-call mode (nsshow -f, active + .0 logs only)."
                echo "  -u, --unpack       Unpack pending outer/inner archives first (via nsunpack)."
                echo "  -a, --all          Non-interactive: run on ALL discovered bundles at case root."
                echo "  -L, --latest       Non-interactive: run only on LATEST/FULL bundles (skips older"
                echo "                     duplicate snapshots & redundant collector_abbr_* VPXs)."
                echo "  -j, --jobs <N>     Parallel node worker pool (e.g., -j 2 or -j 4; buffered output)."
                echo "  -c, --consolidate  Auto-consolidate into <CASE>_triage/consolidated/ (<=10 files)."
                echo "  -t \"<pattern>\"     Include a targeted cross-log incident time slice in 04_recent_logs.txt."
                echo ""
                echo "Examples:"
                echo "  nsdeep -q                       -> Fast dossier for active node (or case picker)"
                echo "  nsdeep -u -L -q -j 2 -c         -> Unpack + parallel fast dossier on latest/full + consolidated/"
                echo "  nsdeep -a -q -c                 -> Fast dossier for EVERY bundle in the case + consolidated/"
                echo "  nsdeep -t 'Dec 24 12:0[0-5]'    -> Full dossier + 5-minute incident log slice"
                return 0
                ;;
            -q|--quick)       QUICK_MODE=1; shift ;;
            -u|--unpack)      UNPACK_FIRST=1; shift ;;
            -a|--all)         ALL_MODE=1; shift ;;
            -L|--latest)      ALL_MODE=1; LATEST_MODE=1; shift ;;
            -c|--consolidate) CONSOLIDATE_MODE=1; shift ;;
            -j|--jobs)
                if [ -z "${2:-}" ] || ! [[ "$2" =~ ^[0-9]+$ ]] || [ "$2" -lt 1 ]; then
                    echo "[ERROR] -j requires a positive worker count (e.g., -j 2 or -j 4)"; return 1
                fi
                JOBS="$2"; shift 2 ;;
            -j[0-9]*)
                JOBS="${1#-j}"
                if ! [[ "$JOBS" =~ ^[0-9]+$ ]] || [ "$JOBS" -lt 1 ]; then
                    echo "[ERROR] Invalid -j worker count: $1"; return 1
                fi
                shift ;;
            -t|--time)
                if [ -z "${2:-}" ]; then echo "[ERROR] -t requires a timestamp pattern (e.g., -t 'Dec 24 12:00')"; return 1; fi
                TIME_SLICE="$2"; shift 2 ;;
            *)
                echo "[ERROR] Unknown option: $1 (run 'nsdeep -h' for usage)"
                return 1 ;;
        esac
    done

    local total_start=$SECONDS
    local mode_str
    mode_str=$([ "$QUICK_MODE" -eq 1 ] && echo "QUICK (-q)" || echo "FULL")

    _nsd_strip_ext() {
        local s="$1"
        s="${s%.tar.gz}"; s="${s%.TAR.GZ}"; s="${s%.tgz}"; s="${s%.TGZ}"
        s="${s%.tar.bz2}"; s="${s%.TAR.BZ2}"; s="${s%.tbz2}"; s="${s%.TBZ2}"
        s="${s%.tar.xz}"; s="${s%.TAR.XZ}"; s="${s%.txz}"; s="${s%.TXZ}"
        s="${s%.tar}"; s="${s%.TAR}"; s="${s%.zip}"; s="${s%.ZIP}"
        printf '%s' "$s"
    }

    local chk="$PWD" inside_root="" inside_type=""
    while [ -n "$chk" ] && [ "$chk" != "/" ]; do
        inside_type=$(_ns_detect_type "$chk")
        if [ -n "$inside_type" ]; then
            inside_root="$chk"
            break
        fi
        chk=$(dirname "$chk")
    done

    if [ -n "$inside_root" ]; then
        unset -f _nsd_strip_ext
        ( cd "$inside_root" && _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
        local rc=$?
        local total_el=$((SECONDS - total_start))
        if [ $rc -eq 0 ]; then
            _ns_ctx >/dev/null 2>&1
            if [ -d "$_NS_TRIAGE_BASE" ]; then
                local sib_cnt
                sib_cnt=$(find "$_NS_TRIAGE_BASE" -mindepth 2 -maxdepth 2 -type f -name "*_01_nstriage_report.txt" 2>/dev/null | wc -l | tr -d ' ')
                if [ "${sib_cnt:-0}" -ge 2 ]; then
                    _NS_INTERNAL_CALL=1 nsmatch -s >/dev/null 2>&1 || true
                    _ns_build_case_summary "$_NS_TRIAGE_BASE" "$mode_str" 0
                fi
                if [ "$CONSOLIDATE_MODE" -eq 1 ]; then
                    _NS_INTERNAL_CALL=1 nsmerge -a -c "$_NS_TRIAGE_BASE"
                fi
            fi
            local t_sz
            t_sz=$(du -sh "$_NS_TRIAGE_BASE" 2>/dev/null | awk '{print $1}')
            echo -e "\n\e[1;32m================================================================================\e[0m"
            printf '\a\033[1;32m[DONE]\033[0m nsdeep completed in %ss | WinSCP folder: %s (%s)\n' "$total_el" "$_NS_TRIAGE_BASE" "${t_sz:-?}"
            if [ -d "$_NS_TRIAGE_BASE/consolidated" ]; then
                local c_fc
                c_fc=$(find "$_NS_TRIAGE_BASE/consolidated" -maxdepth 1 -type f -name "*.txt" 2>/dev/null | wc -l | tr -d ' ')
                echo -e "       Consolidated AI Pack (${c_fc}/10 files): \e[36m$_NS_TRIAGE_BASE/consolidated/\e[0m"
            fi
            echo -e "\e[1;33m  TIP:\e[0m Type \e[1mrec\e[0m to record manual deep-dives into \e[36m06_session_rec.txt\e[0m, or run \e[1mnsmerge\e[0m."
            echo -e "\e[1;32m================================================================================\e[0m\n"
        fi
        return $rc
    fi

    if [ "$UNPACK_FIRST" -eq 1 ]; then
        if [ "$LATEST_MODE" -eq 1 ]; then
            _NS_INTERNAL_CALL=1 nsunpack -L || true
        else
            _NS_INTERNAL_CALL=1 nsunpack -a || true
        fi
    fi

    local old_dirs
    old_dirs=$(find "$PWD" -maxdepth 1 -type d \( -name "Old" -o -name "old" -o -name "OLD" -o -name "archive" -o -name "Archive" -o -name "backup_old" \) -exec basename {} \; 2>/dev/null | tr '\n' ' ')
    if [ -n "$old_dirs" ]; then
        echo -e "\n\e[90m[NOTE] Skipped archived folder(s): ${old_dirs}(cd into them directly if you want to scan old bundles)\e[0m"
    fi
    local archives nested_arcs
    archives=$(find "$PWD" -maxdepth 1 -type f \( -iname "*.tgz" -o -iname "*.tar.gz" -o -iname "*.tar.bz2" -o -iname "*.tbz2" -o -iname "*.tar.xz" -o -iname "*.txz" -o -iname "*.zip" -o -iname "*.tar" \) 2>/dev/null | sort)
    if [ -n "$archives" ]; then
        local unext_arcs="" af astem
        while IFS= read -r af; do
            if [ -z "$af" ]; then continue; fi
            astem=$(_nsd_strip_ext "$af")
            if [ -d "$astem" ]; then continue; fi
            if [[ "$(basename "$af")" == *Console* ]] && [ -d "$PWD/NetScalerConsole" ]; then continue; fi
            unext_arcs="${unext_arcs}${unext_arcs:+$'\n'}${af}"
        done <<< "$archives"
        if [ -n "$unext_arcs" ]; then
            echo -e "\n\e[33m[NOTE] Unextracted archive(s) detected in $PWD (run 'nsunpack' or 'nsdeep -u'):\e[0m"
            echo "$unext_arcs" | sed 's/^/  - /'
        fi
    fi
    unset -f _nsd_strip_ext

    nested_arcs=$(find "$PWD" -mindepth 2 -maxdepth 3 -type f \( -iname "Management_Service_*.tar.gz" -o -iname "Management_Service_*.tgz" -o -iname "xen_*.tar.bz2" -o -iname "ns_*.tgz" -o -iname "collector_*.tgz" \) ! -path "*_triage/*" ! -path "*/Old/*" ! -path "*/old/*" ! -path "*/var/*" 2>/dev/null | sort)
    if [ -n "$nested_arcs" ]; then
        local pend_nested="" nf npar nbn nip
        while IFS= read -r nf; do
            if [ -z "$nf" ]; then continue; fi
            npar=$(dirname "$nf"); nbn=$(basename "$nf")
            case "$nbn" in
                Management_Service_*) if find "$npar" -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | grep -q .; then continue; fi ;;
                xen_*)                if find "$npar" -maxdepth 1 -type d -name "bug-report-*" 2>/dev/null | grep -q .; then continue; fi ;;
                ns_*|collector_*)
                    nip=$(echo "$nbn" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1 || true)
                    if [ -n "$nip" ] && find "$npar" -maxdepth 1 -type d -name "collector_*${nip}*" 2>/dev/null | grep -q .; then
                        continue
                    fi
                    ;;
            esac
            pend_nested="${pend_nested}${pend_nested:+$'\n'}${nf#$PWD/}"
        done <<< "$nested_arcs"
        if [ -n "$pend_nested" ]; then
            echo -e "\n\e[33m[NOTE] Nested SDX/VPX inner archive(s) still compressed (run 'nsunpack' to unwrap cleanly):\e[0m"
            echo "$pend_nested" | head -n 10 | sed 's/^/  - /'
        fi
    fi

    local btypes=() bpaths=() cls_in=()
    local bt bp
    while IFS='|' read -r bt bp; do
        [ -z "$bp" ] && continue
        btypes+=("$bt")
        bpaths+=("$bp")
        local cip=""
        if [ "$bt" = "ADC" ] || [ "$bt" = "BLX" ]; then
            [ -r "$bp/nsconfig/ns.conf" ] && cip=$(awk '/^set ns config / {for(i=1;i<=NF;i++) if($i=="-IPAddress"){print $(i+1); exit}}' "$bp/nsconfig/ns.conf" 2>/dev/null)
        elif [ "$bt" = "NSCONF" ] && [ -r "$bp" ]; then
            cip=$(awk '/^set ns config / {for(i=1;i<=NF;i++) if($i=="-IPAddress"){print $(i+1); exit}}' "$bp" 2>/dev/null)
        fi
        cls_in+=("${bt}|${bp}|${cip}")
    done < <(_ns_discover_bundles "$PWD")

    local total_b=${#bpaths[@]}
    if [ "$total_b" -eq 0 ]; then
        echo -e "\e[31m[!] No extracted NetScaler bundles found in $PWD.\e[0m"
        return 1
    fi

    _ns_classify_items "bundles" "${cls_in[@]}"
    local keep_l_csv="" idx
    for idx in "${!bpaths[@]}"; do
        keep_l_csv="${keep_l_csv}${keep_l_csv:+,}${_NS_CLS_KEEP_L[$idx]:-1}"
    done

    local selected_idx=()
    if [ "$ALL_MODE" -eq 1 ] || [ "$total_b" -eq 1 ]; then
        for idx in "${!bpaths[@]}"; do
            if [ "$LATEST_MODE" -eq 1 ] && [ "$total_b" -gt 1 ] && [ "${_NS_CLS_KEEP_L[$idx]:-1}" != "1" ]; then
                echo -e "\e[90m  [SKIP -L] ${bpaths[$idx]#$PWD/} ${_NS_CLS_BADGE[$idx]:-}\e[0m"
                continue
            fi
            selected_idx+=("$idx")
        done
        if [ ${#selected_idx[@]} -eq 0 ]; then
            for idx in "${!bpaths[@]}"; do selected_idx+=("$idx"); done
        fi
    else
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m [NSDEEP CASE-ROOT PICKER -- FOUND $total_b BUNDLES IN $(basename "$PWD")] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        local _max_rel=24
        for idx in "${!bpaths[@]}"; do
            local _r="${bpaths[$idx]#$PWD/}"
            [ "${#_r}" -gt "$_max_rel" ] && _max_rel="${#_r}"
        done
        for idx in "${!bpaths[@]}"; do
            local rel="${bpaths[$idx]#$PWD/}" bdg="${_NS_CLS_BADGE[$idx]:-}"
            local bcol=""
            [[ "$bdg" == *"OLDER"* || "$bdg" == *"ABBR-DUP"* ]] && bcol="\e[33m"
            [[ "$bdg" == "[ADC-ABBR]" ]] && bcol="\e[36m"
            if [ -n "$bdg" ]; then
                printf "  [%2d] %-*s  [%-12s] ${bcol}%s\e[0m\n" "$((idx + 1))" "$_max_rel" "$rel" "${btypes[$idx]}" "$bdg"
            else
                printf "  [%2d] %-*s  [%s]\n" "$((idx + 1))" "$_max_rel" "$rel" "${btypes[$idx]}"
            fi
        done
        echo ""
        local pick=""
        if [ -t 0 ] && [ -r /dev/tty ]; then
            read -r -p "Select [e.g. '1-4', 'A -1', 'L'=Latest/Full, 'A'=ALL, or 'q' to cancel]: " pick </dev/tty || pick=""
        fi
        if [ -z "$pick" ] || [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
            echo "Cancelled."
            return 0
        fi
        local p_idx
        while IFS= read -r p_idx; do
            [ -n "$p_idx" ] && selected_idx+=("$p_idx")
        done < <(_ns_parse_pick "$pick" "$total_b" "$keep_l_csv" "$keep_l_csv")
        if [ ${#selected_idx[@]} -eq 0 ]; then
            echo "No valid bundles selected."
            return 1
        fi
    fi

    local force_case_root="$PWD"
    local cwalk="$PWD"
    while [ -n "$cwalk" ] && [ "$cwalk" != "/" ]; do
        local cseg="${cwalk##*/}"
        if [[ "$cseg" =~ ^[0-9]{6,12}$ ]]; then
            force_case_root="$cwalk"
            break
        fi
        cwalk=$(dirname "$cwalk")
    done

    local run_cnt=${#selected_idx[@]} sidx
    if [ "$JOBS" -le 1 ] || [ "$run_cnt" -le 1 ]; then
        for sidx in "${selected_idx[@]}"; do
            local target_p="${bpaths[$sidx]}"
            local target_t="${btypes[$sidx]}"
            if [ -f "$target_p" ] && [ "$target_t" = "NSCONF" ]; then
                ( export _NS_FORCE_CASE_DIR="$force_case_root"; _NS_ROOT="$target_p"; _NS_TYPE="NSCONF"; _ns_populate_ctx_details; _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
            else
                ( export _NS_FORCE_CASE_DIR="$force_case_root"; cd "$target_p" && _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
            fi
        done
    else
        echo -e "\n\e[1;36m[*] Parallel worker pool active (-j $JOBS across $run_cnt selected bundle(s))...\e[0m"
        local j_tmp
        j_tmp=$(mktemp -d "/tmp/ns_deep_j.XXXXXX")
        local active_pids=() active_slots=() k=0
        trap 'echo -e "\n\e[33m[ABORT] Stopping parallel nsdeep workers...\e[0m"; for _wp in "${active_pids[@]}"; do kill "$_wp" 2>/dev/null || true; done; rm -rf "$j_tmp"; trap - INT; return 130' INT

        for k in "${!selected_idx[@]}"; do
            sidx="${selected_idx[$k]}"
            local target_p="${bpaths[$sidx]}"
            local target_t="${btypes[$sidx]}"
            local log_k="$j_tmp/job_${k}.log"
            echo -e "  \e[90m[QUEUE $((k + 1))/$run_cnt]\e[0m Starting ${target_p#$PWD/} [$target_t]..."
            if [ -f "$target_p" ] && [ "$target_t" = "NSCONF" ]; then
                ( export _NS_FORCE_CASE_DIR="$force_case_root" _NS_NO_TTY=1; _NS_ROOT="$target_p"; _NS_TYPE="NSCONF"; _ns_populate_ctx_details; _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" ) >"$log_k" 2>&1 &
            else
                ( export _NS_FORCE_CASE_DIR="$force_case_root" _NS_NO_TTY=1; cd "$target_p" && _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" ) >"$log_k" 2>&1 &
            fi
            active_pids+=("$!")
            active_slots+=("$k")

            if [ "${#active_pids[@]}" -ge "$JOBS" ]; then
                wait "${active_pids[0]}" 2>/dev/null || true
                [ -f "$j_tmp/job_${active_slots[0]}.log" ] && cat "$j_tmp/job_${active_slots[0]}.log"
                active_pids=("${active_pids[@]:1}")
                active_slots=("${active_slots[@]:1}")
            fi
        done

        local rem_i
        for rem_i in "${!active_pids[@]}"; do
            wait "${active_pids[$rem_i]}" 2>/dev/null || true
            [ -f "$j_tmp/job_${active_slots[$rem_i]}.log" ] && cat "$j_tmp/job_${active_slots[$rem_i]}.log"
        done
        rm -rf "$j_tmp"
        trap - INT
    fi

    local cnum="${force_case_root##*/}"
    local triage_out="$force_case_root/${cnum}_triage"

    local total_scanned=0
    if [ -d "$triage_out" ]; then
        total_scanned=$(find "$triage_out" -mindepth 2 -maxdepth 2 -type f -name "*_01_nstriage_report.txt" 2>/dev/null | wc -l | tr -d ' ')
    fi
    if [ "$run_cnt" -ge 2 ] || [ "${total_scanned:-0}" -ge 2 ]; then
        echo -e "\n\e[1;36m[*] Multi-bundle case ($total_scanned total scanned) -- updating 00_CASE_SUMMARY.txt & 'nsmatch -s'...\e[0m"
        _NS_INTERNAL_CALL=1 nsmatch -s
        _ns_build_case_summary "$triage_out" "$mode_str" 0
    fi

    if [ "$CONSOLIDATE_MODE" -eq 1 ] && [ -d "$triage_out" ]; then
        local m_flag="-a"
        [ "$LATEST_MODE" -eq 1 ] && m_flag="-L"
        _NS_INTERNAL_CALL=1 nsmerge "$m_flag" -c "$triage_out"
    fi

    local total_el=$((SECONDS - total_start))
    local t_sz
    t_sz=$(du -sh "$triage_out" 2>/dev/null | awk '{print $1}')
    echo -e "\n\e[1;32m================================================================================\e[0m"
    printf '\a\033[1;32m[DONE]\033[0m nsdeep processed %d bundle(s) in %ss | WinSCP folder: %s (%s)\n' "$run_cnt" "$total_el" "$triage_out" "${t_sz:-?}"
    if [ -d "$triage_out/consolidated" ]; then
        local c_fc c_sz
        c_fc=$(find "$triage_out/consolidated" -maxdepth 1 -type f -name "*.txt" 2>/dev/null | wc -l | tr -d ' ')
        c_sz=$(du -sh "$triage_out/consolidated" 2>/dev/null | awk '{print $1}')
        echo -e "  \e[1;36mAI Upload Pack:\e[0m $triage_out/consolidated/  (${c_fc}/10 files | ${c_sz:-?})"
    fi
    echo -e "\e[1;33m  TIP:\e[0m Run \e[1mnsmerge\e[0m for <=10 consolidated AI-upload files, \e[1mnsnode\e[0m to hop nodes, or \e[1mrec\e[0m."
    echo -e "\e[1;32m================================================================================\e[0m\n"
}

# --------------------------------------------------------------------
# 5. INTERACTIVE 2-STEP AI REPORT CONSOLIDATOR (nsmerge -- <=10 FILE PACKER)
# --------------------------------------------------------------------
nsmerge() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsmerge" || return 1; fi

    local AUTO_ALL=0 LATEST_ONLY=0 LAYOUT="" CLEAN_FIRST=0 SLIM_MODE=0 REDACT_MODE=0 TARGET_ARG=""
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsmerge [-a|--all | -L|--latest] [--per-bundle | --group | --single] [--slim] [--redact] [-c|--clean] [triage_or_case_dir]"
                echo ""
                echo "What it does (WinSCP & AI 10-File Upload Consolidator):"
                echo "  Merges generated <CASE_NUM>_triage/ reports into 2-level TOC-indexed, section-based"
                echo "  plain-text files inside <CASE_NUM>_triage/consolidated/ while leaving EVERY"
                echo "  original 00_..07_ report file untouched."
                echo ""
                echo "  - Interactive mode (no flags): Opens a 2-step menu (supporting ranges '1-4',"
                echo "    exclusions 'A -1', and 'L'=Latest/Full) to select bundles & layout."
                echo "  - Auto mode (-a / nsdeep -c) : Auto-cleans stale layout files, refreshes"
                echo "    00_CASE_SUMMARY.txt, prepends an AI Case Manifest to 00_CASE_OVERVIEW.txt,"
                echo "    and picks Per-Bundle (<=9 nodes) or Role-Grouped (>=10 nodes) to fit <=10 files."
                echo ""
                echo "Layouts:"
                echo "  --per-bundle   00_CASE_OVERVIEW.txt + 1 CONSOLIDATED file per bundle (default <=9 nodes)"
                echo "  --group        00_CASE_OVERVIEW.txt + grouped by role (ALL_SDX, ALL_ADC, ALL_MPS, ALL_BACKUP)"
                echo "  --single       1 single <CASE>_ALL_IN_ONE_CONSOLIDATED.txt containing overview + all nodes"
                echo ""
                echo "Options:"
                echo "  -a, --all      Non-interactive: consolidate all bundle folders (auto-cleans stale files)."
                echo "  -L, --latest   Non-interactive: consolidate only latest/full bundle folders (skips older/abbr-dups)."
                echo "  --slim         Omit bulky raw 02_show_triage.txt dumps (keeps 01_ scorecard, 03_..07_ reports)."
                echo "  --redact       Also export stateful IP/secret-sanitized copies into consolidated_redacted/."
                echo "  -c, --clean    Clear old files in consolidated/ before writing fresh consolidated files."
                return 0
                ;;
            -a|--all)      AUTO_ALL=1; CLEAN_FIRST=1; shift ;;
            -L|--latest)   AUTO_ALL=1; LATEST_ONLY=1; CLEAN_FIRST=1; shift ;;
            --per-bundle)  LAYOUT="per-bundle"; shift ;;
            --group)       LAYOUT="group"; shift ;;
            --single)      LAYOUT="single"; shift ;;
            --slim)        SLIM_MODE=1; shift ;;
            --redact)      REDACT_MODE=1; shift ;;
            -c|--clean)    CLEAN_FIRST=1; shift ;;
            -*)            echo "[ERROR] Unknown option: $1 (run 'nsmerge -h' for usage)"; return 1 ;;
            *)             TARGET_ARG="$1"; shift ;;
        esac
    done

    local tdir=""
    if [ -n "$TARGET_ARG" ]; then
        if [ -d "$TARGET_ARG" ] && [[ "${TARGET_ARG%/}" == *_triage ]]; then
            tdir="${TARGET_ARG%/}"
        elif [ -d "$TARGET_ARG/${TARGET_ARG##*/}_triage" ]; then
            tdir="$TARGET_ARG/${TARGET_ARG##*/}_triage"
        elif [ -d "$TARGET_ARG" ]; then
            tdir=$(find "$TARGET_ARG" -maxdepth 1 -type d -name "*_triage" 2>/dev/null | sort | head -n 1)
        fi
    else
        local walk="$PWD"
        while [ -n "$walk" ] && [ "$walk" != "/" ]; do
            local wbase="${walk##*/}"
            if [[ "$wbase" == *_triage ]] && [ -d "$walk" ]; then
                tdir="$walk"; break
            elif [ -d "$walk/${wbase}_triage" ]; then
                tdir="$walk/${wbase}_triage"; break
            fi
            walk=$(dirname "$walk")
        done
        if [ -z "$tdir" ]; then
            tdir=$(find "$PWD" -maxdepth 1 -type d -name "*_triage" 2>/dev/null | sort | head -n 1)
        fi
    fi

    if [ -z "$tdir" ] || [ ! -d "$tdir" ]; then
        echo -e "\e[31m[!] Could not find a <CASE_NUM>_triage folder from ${TARGET_ARG:-$PWD} (run 'nsdeep -q' first).\e[0m"
        return 1
    fi

    local tbase="${tdir##*/}"
    local cnum="${tbase%_triage}"
    local out_dir="$tdir/consolidated"
    local red_dir="$tdir/consolidated_redacted"

    _ns_build_case_summary "$tdir" "CONSOLIDATED-REFRESH" 1 >/dev/null 2>&1 || true

    local ov_files=() of
    for of in "$tdir"/*_00_CASE_SUMMARY.txt "$tdir"/00_CASE_SUMMARY.txt "$tdir"/*_00_cross_bundle_match.txt "$tdir"/00_cross_bundle_match.txt; do
        if [ ! -s "$of" ]; then continue; fi
        local dup=0 ex
        for ex in "${ov_files[@]}"; do
            if [ "$ex" = "$of" ]; then dup=1; break; fi
        done
        if [ "$dup" -eq 0 ]; then ov_files+=("$of"); fi
    done

    local nodes=() n_fcnts=() n_sizes=() n_roles=() cls_in=() nd
    while IFS= read -r nd; do
        if [ -z "$nd" ]; then continue; fi
        local nbn="${nd##*/}"
        if [ "$nbn" = "consolidated" ] || [ "$nbn" = "consolidated_redacted" ]; then continue; fi
        local fcnt
        fcnt=$(find "$nd" -maxdepth 1 -type f -name "*.txt" -size +0c 2>/dev/null | wc -l | tr -d ' ')
        if [ "${fcnt:-0}" -eq 0 ]; then continue; fi
        local nsz
        nsz=$(du -sh "$nd" 2>/dev/null | awk '{print $1}')
        local rgrp="ADC" ctype="ADC"
        case "$nbn" in
            SDX-*)                             rgrp="SDX";    ctype="SDX" ;;
            Console-*|Agent-*)                 rgrp="MPS";    ctype="ADM" ;;
            BackupFull-*|BackupBasic-*|Conf-*) rgrp="BACKUP"; ctype="BACKUP_FULL" ;;
            BLX-*)                             rgrp="ADC";    ctype="BLX" ;;
            P-*|S-*|ADC-*|*)                   rgrp="ADC";    ctype="ADC" ;;
        esac
        local nip
        nip=$(echo "$nbn" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
        nodes+=("$nbn")
        n_fcnts+=("$fcnt")
        n_sizes+=("${nsz:-?}")
        n_roles+=("$rgrp")
        cls_in+=("${ctype}|${nd}|${nip}")
    done < <(find "$tdir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)

    local total_n=${#nodes[@]}
    if [ "$total_n" -eq 0 ] && [ ${#ov_files[@]} -eq 0 ]; then
        echo -e "\e[31m[!] No non-empty triage report files found inside $tdir.\e[0m"
        return 1
    fi

    _ns_classify_items "bundles" "${cls_in[@]}"
    local keep_l_csv="" idx
    for idx in "${!nodes[@]}"; do
        keep_l_csv="${keep_l_csv}${keep_l_csv:+,}${_NS_CLS_KEEP_L[$idx]:-1}"
    done

    local _nsm_tmps=()
    _nsm_cleanup() {
        local tf
        for tf in "${_nsm_tmps[@]}"; do
            [ -n "$tf" ] && rm -f "$tf" 2>/dev/null || true
        done
        trap - INT
        unset -f _nsm_collect_node_parts _nsm_build_manifest _nsm_pack_files _nsm_file_bytes _nsm_cleanup 2>/dev/null || true
    }
    trap 'echo -e "\n\e[33m[ABORT] nsmerge interrupted by user (Ctrl+C).\e[0m"; _nsm_cleanup; return 130' INT

    local sel_idx=()
    if [ "$AUTO_ALL" -eq 1 ] || [ -n "$LAYOUT" ]; then
        for idx in "${!nodes[@]}"; do
            if [ "$LATEST_ONLY" -eq 1 ] && [ "$total_n" -gt 1 ] && [ "${_NS_CLS_KEEP_L[$idx]:-1}" != "1" ]; then
                continue
            fi
            sel_idx+=("$idx")
        done
        if [ ${#sel_idx[@]} -eq 0 ]; then
            for idx in "${!nodes[@]}"; do sel_idx+=("$idx"); done
        fi
    else
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m [NSMERGE REPORT CONSOLIDATOR -- CASE $cnum ($total_n BUNDLE FOLDER(S))] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        if [ ${#ov_files[@]} -gt 0 ]; then
            echo -e "  \e[36m[00]\e[0m Case Overview (${#ov_files[@]} root file(s): 00_CASE_SUMMARY / 00_cross_bundle_match)"
        fi
        local max_w=28
        for idx in "${!nodes[@]}"; do
            if [ "${#nodes[$idx]}" -gt "$max_w" ]; then max_w="${#nodes[$idx]}"; fi
        done
        for idx in "${!nodes[@]}"; do
            local bdg="${_NS_CLS_BADGE[$idx]:-}"
            printf "  [%2d] %-*s  (%d report files, %5s)  [%-6s] %s\n" "$((idx + 1))" "$max_w" "${nodes[$idx]}" "${n_fcnts[$idx]}" "${n_sizes[$idx]}" "${n_roles[$idx]}" "$bdg"
        done
        echo ""
        local pick=""
        if [ -t 0 ] && [ -r /dev/tty ]; then
            read -r -p "Step 1/2 - Select [e.g. '1-4', 'A -1', 'L'=Latest/Full, 'A'=ALL (Enter=ALL), or 'q']: " pick </dev/tty || pick=""
        fi
        if [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
            echo "Cancelled."
            _nsm_cleanup
            return 0
        fi
        if [ -z "$pick" ]; then
            if [ "${_NS_NO_TTY:-0}" = "1" ]; then
                echo "Cancelled (non-TTY; pass '-a' for non-interactive consolidation)."
                _nsm_cleanup
                return 0
            fi
            for idx in "${!nodes[@]}"; do sel_idx+=("$idx"); done
        else
            local p_idx
            while IFS= read -r p_idx; do
                [ -n "$p_idx" ] && sel_idx+=("$p_idx")
            done < <(_ns_parse_pick "$pick" "$total_n" "$keep_l_csv" "$keep_l_csv")
        fi
        if [ ${#sel_idx[@]} -eq 0 ] && [ ${#ov_files[@]} -eq 0 ]; then
            echo "No valid bundles selected."
            _nsm_cleanup
            return 1
        fi
    fi

    local sel_cnt=${#sel_idx[@]}
    local ov_cnt=0
    if [ "$sel_cnt" -gt 0 ] || [ ${#ov_files[@]} -gt 0 ]; then ov_cnt=1; fi

    local has_sdx=0 has_adc=0 has_mps=0 has_bkp=0 si
    for si in "${sel_idx[@]}"; do
        case "${n_roles[$si]}" in
            SDX)    has_sdx=1 ;;
            MPS)    has_mps=1 ;;
            BACKUP) has_bkp=1 ;;
            *)      has_adc=1 ;;
        esac
    done
    local grp_files=$(( ov_cnt + has_sdx + has_adc + has_mps + has_bkp ))
    local pb_files=$(( ov_cnt + sel_cnt ))

    if [ -z "$LAYOUT" ]; then
        if [ "$AUTO_ALL" -eq 1 ]; then
            if [ "$pb_files" -le 10 ]; then
                LAYOUT="per-bundle"
            else
                LAYOUT="group"
            fi
        else
            local def_choice="1"
            if [ "$pb_files" -gt 10 ]; then def_choice="2"; fi
            echo ""
            echo -e "\e[1mStep 2/2 - Choose consolidation layout (Gemini / AI limit = 10 files):\e[0m"
            if [ "$pb_files" -le 10 ]; then
                printf "  [1] Per-Bundle   (%d file(s): 1 per bundle + 00_CASE_OVERVIEW) \e[32m[RECOMMENDED <=10]\e[0m\n" "$pb_files"
            else
                printf "  [1] Per-Bundle   (%d file(s): 1 per bundle + 00_CASE_OVERVIEW) \e[33m[EXCEEDS 10-FILE CAP!]\e[0m\n" "$pb_files"
            fi
            printf "  [2] Role-Grouped (%d file(s): grouped into ALL_SDX / ALL_ADC / ALL_MPS + 00_CASE_OVERVIEW)%s\n" "$grp_files" "$([ "$def_choice" = "2" ] && echo ' [RECOMMENDED <=10]' || echo '')"
            printf "  [3] Single-File  (1 file   : %s_ALL_IN_ONE_CONSOLIDATED.txt)\n" "$cnum"
            local lpick=""
            if [ -t 0 ] && [ -r /dev/tty ]; then
                read -r -p "Layout choice [1-3, Enter=$def_choice, or 'q' to quit]: " lpick </dev/tty || lpick=""
            fi
            if [ "$lpick" = "q" ] || [ "$lpick" = "Q" ]; then echo "Cancelled."; _nsm_cleanup; return 0; fi
            if [ -z "$lpick" ]; then lpick="$def_choice"; fi
            case "$lpick" in
                1) LAYOUT="per-bundle" ;;
                2) LAYOUT="group" ;;
                3) LAYOUT="single" ;;
                *) echo "[ERROR] Invalid layout choice: $lpick"; _nsm_cleanup; return 1 ;;
            esac
            CLEAN_FIRST=1
        fi
    fi

    _nsm_file_bytes() {
        local f="$1" b=0
        case "$(uname -s 2>/dev/null)" in
            FreeBSD|Darwin|OpenBSD|NetBSD) b=$(stat -f %z "$f" 2>/dev/null || echo 0) ;;
            *) b=$(stat -c %s "$f" 2>/dev/null || echo 0) ;;
        esac
        printf '%s' "${b:-0}"
    }

    _nsm_collect_node_parts() {
        local ndir="$1" f
        while IFS= read -r f; do
            [ -s "$f" ] || continue
            if [ "$SLIM_MODE" -eq 1 ] && [[ "${f##*/}" == *_02_show_triage.txt ]]; then
                continue
            fi
            printf '%s\n' "$f"
        done < <(find "$ndir" -maxdepth 1 -type f -name "*.txt" 2>/dev/null | sort)
    }

    _nsm_build_manifest() {
        local mf_out="$1"
        {
            echo "================================================================================"
            echo "  AI / GEMINI CASE MANIFEST -- CASE $cnum (Layout: $LAYOUT$([ "$SLIM_MODE" -eq 1 ] && echo ' | SLIM: 02_show omitted' || echo ''))"
            echo "================================================================================"
            echo "  How to read this upload pack:"
            echo "    - Start with 00_CASE_OVERVIEW.txt for cross-node scorecards, clock/TZ & HA parity."
            echo "    - Each consolidated file begins with a 2-level exact line-numbered Table of Contents."
            echo ""
            echo "  [SELECTED NODE INVENTORY & TOP FLAGS]:"
            echo "  ------------------------------------------------------------------------------"
            local si nname rpt01 fw btime crits warns
            for si in "${sel_idx[@]}"; do
                nname="${nodes[$si]}"
                rpt01=$(find "$tdir/$nname" -maxdepth 1 -type f -name "*_01_nstriage_report.txt" 2>/dev/null | head -n 1)
                fw="N/A"; btime="N/A"; crits=0; warns=0
                if [ -s "$rpt01" ]; then
                    fw=$(awk -F': ' '/^  FIRMWARE/{print $2; exit}' "$rpt01" 2>/dev/null | cut -c1-44)
                    btime=$(awk -F': ' '/^  BUNDLE TIME/{print $2; exit}' "$rpt01" 2>/dev/null | cut -c1-48)
                    crits=$(grep -c '\[CRITICAL\]' "$rpt01" 2>/dev/null || true)
                    warns=$(grep -c '\[WARNING\]' "$rpt01" 2>/dev/null || true)
                fi
                printf "  * %-38s | Role: %-6s | CRIT:%-2s WARN:%-2s\n" "$nname" "${n_roles[$si]}" "${crits:-0}" "${warns:-0}"
                printf "      Firmware : %s\n" "${fw:-N/A}"
                printf "      Clock/TZ : %s\n" "${btime:-N/A}"
            done
            echo "================================================================================"
            echo ""
        } > "$mf_out"
    }

    _nsm_pack_files() {
        local out_f="$1" title="$2"
        shift 2
        local m_meta m_body m_toc m_clean
        m_meta=$(mktemp "/tmp/ns_mrg_m.XXXXXX")
        m_body=$(mktemp "/tmp/ns_mrg_b.XXXXXX")
        m_toc=$(mktemp "/tmp/ns_mrg_t.XXXXXX")
        m_clean=$(mktemp "/tmp/ns_mrg_c.XXXXXX")
        _nsm_tmps+=("$m_meta" "$m_body" "$m_toc" "$m_clean")

        local p_idx=0 f bn cur
        for f in "$@"; do
            if [ ! -s "$f" ]; then continue; fi
            p_idx=$((p_idx + 1))
            bn="${f##*/}"
            _ns_strip_ansi < "$f" > "$m_clean"
            cur=$(( $(wc -l < "$m_body" | tr -d ' ') + 1 ))
            printf '%d|PART %d: %s\n' "$cur" "$p_idx" "$bn" >> "$m_toc"

            awk -v base="$((cur + 3))" '
                /^>>> (SECTION|LOG SECTION|COMMAND|INCIDENT TIME SLICE|NODE):?/ {
                    lbl = $0
                    sub(/^>>> +/, "", lbl)
                    if (length(lbl) > 68) lbl = substr(lbl, 1, 65) "..."
                    printf "%d|    -> %s\n", (base + NR - 1), lbl
                }
            ' "$m_clean" >> "$m_toc"

            {
                echo "================================================================================"
                echo ">>> PART ${p_idx}: ${bn}"
                echo "================================================================================"
                cat "$m_clean"
                echo ""
            } >> "$m_body"
        done
        if [ "$p_idx" -gt 0 ]; then
            {
                echo "  CASE / LAYOUT: Case $cnum  |  Layout: $LAYOUT$([ "$SLIM_MODE" -eq 1 ] && echo ' (SLIM)' || echo '')  |  Merged Parts: $p_idx"
                echo "  GENERATED AT : $(date '+%Y-%m-%d %H:%M:%S %Z')  |  Originals untouched in: $tdir"
            } > "$m_meta"
            _ns_write_with_toc "$out_f" "CONSOLIDATED REPORT: $title" "$m_meta" "$m_body" "$m_toc"
        fi
        rm -f "$m_meta" "$m_body" "$m_toc" "$m_clean"
    }

    mkdir -p "$out_dir" || { _nsm_cleanup; echo "[ERROR] Cannot create $out_dir"; return 1; }
    if [ "$CLEAN_FIRST" -eq 1 ]; then
        rm -f "$out_dir"/*.txt 2>/dev/null || true
    fi

    local mf_tmp mf_dir mf_named
    mf_tmp=$(mktemp "/tmp/ns_mrg_mf.XXXXXX")
    _nsm_tmps+=("$mf_tmp")
    _nsm_build_manifest "$mf_tmp"
    mf_dir=$(mktemp -d "/tmp/ns_mrg_md.XXXXXX")
    mf_named="$mf_dir/${cnum}_00_AI_CASE_MANIFEST.txt"
    cp "$mf_tmp" "$mf_named"

    local created_files=()
    if [ "$LAYOUT" = "single" ]; then
        local all_parts=("$mf_named" "${ov_files[@]}") f
        for si in "${sel_idx[@]}"; do
            while IFS= read -r f; do
                [ -s "$f" ] && all_parts+=("$f")
            done < <(_nsm_collect_node_parts "$tdir/${nodes[$si]}")
        done
        local sf="$out_dir/${cnum}_ALL_IN_ONE_CONSOLIDATED.txt"
        _nsm_pack_files "$sf" "Case $cnum All-In-One ($sel_cnt bundle(s))" "${all_parts[@]}"
        if [ -s "$sf" ]; then created_files+=("$sf"); fi
    elif [ "$LAYOUT" = "group" ]; then
        local ov_in=("$mf_named" "${ov_files[@]}")
        local ovf="$out_dir/${cnum}_00_CASE_OVERVIEW.txt"
        _nsm_pack_files "$ovf" "Case $cnum Overview & AI Manifest" "${ov_in[@]}"
        if [ -s "$ovf" ]; then created_files+=("$ovf"); fi

        local rg
        for rg in SDX ADC MPS BACKUP; do
            local g_parts=() g_cnt=0 f
            for si in "${sel_idx[@]}"; do
                if [ "${n_roles[$si]}" != "$rg" ]; then continue; fi
                g_cnt=$((g_cnt + 1))
                while IFS= read -r f; do
                    [ -s "$f" ] && g_parts+=("$f")
                done < <(_nsm_collect_node_parts "$tdir/${nodes[$si]}")
            done
            if [ ${#g_parts[@]} -gt 0 ]; then
                local gf="$out_dir/${cnum}_ALL_${rg}_CONSOLIDATED.txt"
                _nsm_pack_files "$gf" "Case $cnum All $rg Nodes ($g_cnt bundle(s))" "${g_parts[@]}"
                if [ -s "$gf" ]; then created_files+=("$gf"); fi
            fi
        done
    else
        local ov_in=("$mf_named" "${ov_files[@]}")
        local ovf="$out_dir/${cnum}_00_CASE_OVERVIEW.txt"
        _nsm_pack_files "$ovf" "Case $cnum Overview & AI Manifest" "${ov_in[@]}"
        if [ -s "$ovf" ]; then created_files+=("$ovf"); fi

        for si in "${sel_idx[@]}"; do
            local nname="${nodes[$si]}" n_parts=() f
            while IFS= read -r f; do
                [ -s "$f" ] && n_parts+=("$f")
            done < <(_nsm_collect_node_parts "$tdir/$nname")
            if [ ${#n_parts[@]} -gt 0 ]; then
                local nf="$out_dir/${cnum}_${nname}_CONSOLIDATED.txt"
                _nsm_pack_files "$nf" "$nname" "${n_parts[@]}"
                if [ -s "$nf" ]; then created_files+=("$nf"); fi
            fi
        done
    fi
    rm -rf "$mf_dir" 2>/dev/null || true

    local actual_files=() af
    while IFS= read -r af; do
        [ -f "$af" ] && actual_files+=("$af")
    done < <(find "$out_dir" -maxdepth 1 -type f -name "*.txt" 2>/dev/null | sort)

    local c_new=${#created_files[@]}
    local c_tot=${#actual_files[@]}
    echo -e "\n\e[1;32m================================================================================\e[0m"
    echo -e "\e[1;32m [NSMERGE COMPLETE] Wrote $c_new file(s) ($c_tot total in folder) [Layout: $LAYOUT$([ "$SLIM_MODE" -eq 1 ] && echo ' | SLIM' || echo '')]\e[0m"
    echo -e "  Folder : \e[36m$out_dir\e[0m  (originals in $tbase/ untouched)"
    echo "--------------------------------------------------------------------------------"
    local cf csz clines cbytes ctok tbadge heavy_any=0
    for cf in "${actual_files[@]}"; do
        csz=$(du -h "$cf" 2>/dev/null | awk '{print $1}')
        clines=$(wc -l < "$cf" 2>/dev/null | tr -d ' ')
        cbytes=$(_nsm_file_bytes "$cf")
        ctok=$(( (cbytes + 2048) / 4096 ))
        [ "$ctok" -lt 1 ] && ctok=1
        if [ "$cbytes" -gt 1258291 ]; then
            tbadge="[HEAVY -- try --slim]"
            heavy_any=1
        else
            tbadge="[OK]"
        fi
        printf "  - %-52s (%5s | %6s ln | ~%4dK tok %s)\n" "${cf##*/}" "${csz:-?}" "${clines:-0}" "$ctok" "$tbadge"
    done
    if [ "$c_tot" -gt 10 ]; then
        echo -e "\e[33m  [NOTE] $c_tot files in consolidated/ exceed the 10-file upload cap -- run 'nsmerge -c --group' or 'nsmerge -c --single'.\e[0m"
    else
        echo -e "\e[32m  [READY] $c_tot/10 file budget$([ "$heavy_any" -eq 1 ] && echo ' (1+ heavy file -- consider nsmerge --slim)' || echo ' -- ready for Gemini / AI upload!')\e[0m"
    fi

    if [ "$REDACT_MODE" -eq 1 ] && [ ${#actual_files[@]} -gt 0 ]; then
        local red_out mapped_ips red_cnt
        red_out=$(_ns_redact_batch "$red_dir" "${actual_files[@]}")
        mapped_ips=$(echo "$red_out" | awk -F'=' '/^MAPPED_IPS=/{print $2; exit}')
        red_cnt=$(find "$red_dir" -maxdepth 1 -type f -name "*.txt" 2>/dev/null | wc -l | tr -d ' ')
        echo "--------------------------------------------------------------------------------"
        echo -e "\e[1;36m  [REDACTED PACK]\e[0m $red_cnt sanitized file(s) (${mapped_ips:-0} distinct IPv4s mapped consistently):"
        echo -e "  Folder : \e[36m$red_dir\e[0m"
    fi
    echo -e "\e[1;32m================================================================================\e[0m\n"

    _nsm_cleanup
    return 0
}

# --------------------------------------------------------------------
# 6. ONE-COMMAND END-TO-END CASE PIPELINE (nsgo [case_num_or_dir] [options])
# --------------------------------------------------------------------
nsgo() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsgo" || return 1; fi

    local LATEST_ONLY=1 QUICK_MODE=1 JOBS=2 DO_MERGE=1 SLIM_MODE=0 REDACT_MODE=0 TIME_SLICE="" CASE_TARGET=""
    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsgo [case_num_or_dir] [-L|--latest | -a|--all] [-f|--full] [-j <N>] [--slim] [--redact] [--no-merge] [-t \"<ts>\"]"
                echo ""
                echo "What it does (One-Command Case Pipeline):"
                echo "  1) Jumps into /upload/ftp/<case_num> (or <dir> / current directory if omitted)."
                echo "  2) Safely unpacks pending outer & Layer-2 SDX/VPX archives ('nsunpack -L' by"
                echo "     default so older duplicate snapshots are skipped; '-a' unpacks every archive)."
                echo "  3) Runs parallel fast dossier generation ('nsdeep -L -q -j 2' by default)."
                echo "  4) Builds the <=10-file 2-level TOC consolidated AI pack in <CASE>_triage/consolidated/"
                echo "     (with optional '--slim' and stateful '--redact')."
                echo ""
                echo "Options:"
                echo "  -L, --latest     Process only latest/full bundles per IP (default)."
                echo "  -a, --all        Process ALL archives & snapshots (including older duplicates)."
                echo "  -f, --full       Run full nsdeep mode instead of quick (-q) mode."
                echo "  -j, --jobs <N>   Parallel node workers (default: -j 2)."
                echo "  --slim           Omit bulky 02_show_triage.txt in consolidated AI pack."
                echo "  --redact         Also generate consolidated_redacted/ with stateful IP/secret masking."
                echo "  --no-merge       Skip the final nsmerge consolidation step."
                echo "  -t \"<pattern>\"   Include a targeted cross-log incident time slice in 04_recent_logs.txt."
                echo ""
                echo "Examples:"
                echo "  nsgo 101973297                  -> cd + unpack latest + parallel fast triage + consolidated/"
                echo "  nsgo 101973297 --slim --redact  -> Same + slim AI pack + sanitized consolidated_redacted/"
                echo "  nsgo -a -j 4                    -> Run on current folder across ALL snapshots with 4 workers"
                return 0
                ;;
            -L|--latest)   LATEST_ONLY=1; shift ;;
            -a|--all)      LATEST_ONLY=0; shift ;;
            -f|--full)     QUICK_MODE=0; shift ;;
            --slim)        SLIM_MODE=1; shift ;;
            --redact)      REDACT_MODE=1; shift ;;
            --no-merge)    DO_MERGE=0; shift ;;
            -j|--jobs)
                if [ -z "${2:-}" ] || ! [[ "$2" =~ ^[0-9]+$ ]] || [ "$2" -lt 1 ]; then
                    echo "[ERROR] -j requires a positive worker count"; return 1
                fi
                JOBS="$2"; shift 2 ;;
            -j[0-9]*)
                JOBS="${1#-j}"; shift ;;
            -t|--time)
                if [ -z "${2:-}" ]; then echo "[ERROR] -t requires a timestamp pattern"; return 1; fi
                TIME_SLICE="$2"; shift 2 ;;
            -*)
                echo "[ERROR] Unknown option: $1 (run 'nsgo -h' for usage)"; return 1 ;;
            *)
                CASE_TARGET="$1"; shift ;;
        esac
    done

    local go_start=$SECONDS
    if [ -n "$CASE_TARGET" ]; then
        if [ -d "$CASE_TARGET" ]; then
            cd "$CASE_TARGET" || return 1
        elif [ -d "/upload/ftp/$CASE_TARGET" ]; then
            cd "/upload/ftp/$CASE_TARGET" || return 1
        else
            echo "[ERROR] Case folder not found: $CASE_TARGET (checked ./ and /upload/ftp/$CASE_TARGET)"
            return 1
        fi
        _NS_ROOT="" _NS_TYPE=""
    fi

    echo -e "\n\e[1;36m================================================================================\e[0m"
    echo -e "\e[1;36m [NSGO PIPELINE] Case Folder: $PWD  |  Scope: $([ "$LATEST_ONLY" -eq 1 ] && echo 'LATEST/FULL (-L)' || echo 'ALL (-a)')  |  Workers: -j $JOBS\e[0m"
    echo -e "\e[1;36m================================================================================\e[0m"

    if [ "$LATEST_ONLY" -eq 1 ]; then
        _NS_INTERNAL_CALL=1 nsunpack -L 2>/dev/null || true
    else
        _NS_INTERNAL_CALL=1 nsunpack -a 2>/dev/null || true
    fi

    local deep_args=("-j" "$JOBS")
    [ "$LATEST_ONLY" -eq 1 ] && deep_args+=("-L") || deep_args+=("-a")
    [ "$QUICK_MODE" -eq 1 ]  && deep_args+=("-q")
    [ -n "$TIME_SLICE" ]     && deep_args+=("-t" "$TIME_SLICE")

    _NS_INTERNAL_CALL=1 nsdeep "${deep_args[@]}" || return $?

    if [ "$DO_MERGE" -eq 1 ]; then
        local mrg_args=("-c")
        [ "$LATEST_ONLY" -eq 1 ] && mrg_args+=("-L") || mrg_args+=("-a")
        [ "$SLIM_MODE" -eq 1 ]   && mrg_args+=("--slim")
        [ "$REDACT_MODE" -eq 1 ] && mrg_args+=("--redact")
        _NS_INTERNAL_CALL=1 nsmerge "${mrg_args[@]}" || return $?
    fi

    echo -e "\e[1;32m[NSGO DONE]\e[0m Full case pipeline completed in $((SECONDS - go_start))s in $PWD."
    return 0
}
