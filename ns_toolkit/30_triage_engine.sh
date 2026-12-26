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
    } > "$out_file"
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
        echo "================================================================================"
        echo "PHASE 2: SHOW SCRIPT TRIAGE ($BTYPE | MODE: $mode_lbl)"
        echo "Bundle Root : $_NS_ROOT"
        echo "Show CWD    : $RUN_CWD"
        echo "Show Binary : $show_bin"
        echo "Generated At: $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Read-Only   : Guaranteed (no -gz or graph flags executed)"
        echo "================================================================================"
        echo ""
    } > "$OUTFILE"

    local idx=0
    local spin='|/-\'
    local has_tty=0
    [ "$show_quiet" != "1" ] && [ -t 0 ] && [ -r /dev/tty ] && has_tty=1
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

        ( cd "$RUN_CWD" && export PYTHONWARNINGS="ignore::SyntaxWarning" && "${cmd_arr[@]}" </dev/null > "$raw_out" 2>&1 ) &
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
                { printf "\r  [%d/%d] [%s] Running: %-24s (%s) [press 's' to skip]   " "$idx" "$TOTAL" "$char" "$cmd" "$t_lbl" >/dev/tty; } 2>/dev/null || true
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

    trap '_ns_spin_stop; rm -f "$TMP_RPT"; trap - INT; return 130' INT
    _step() {
        _ns_spin_start "[nstriage $1] $2"
    }

    # Newest-first active + .0/.1 rotated log lists (strictly read-only, handles .0 + .0.gz)
    local LOG_NS=() LOG_MSG=() LOG_NOT=()
    local lf
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_NS+=("$lf"); done  < <(_ns_list_rotated_logs "$sroot/var/log" "ns.log" 2)
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_MSG+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "messages" 2)
    while IFS= read -r lf; do [ -n "$lf" ] && LOG_NOT+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "notice.log" 2)

    {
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

        local BOOT_EV=""
        if [ ${#LOG_MSG[@]} -gt 0 ]; then
            BOOT_EV=$(zgrep -HinE "booting|FreeBSD|panic|core dumped|exited on signal" "${LOG_MSG[@]}" "$sroot/var/nslog/dmesg.boot" 2>/dev/null | grep -viE "debugger_on_panic|panic_on_nmi|initmas:" | tail -n 6)
        fi
        [ -n "$BOOT_EV" ] && echo "$BOOT_EV" || echo " -> No recent boot/panic events found."

        # Hidden OS / Disk / RAID / BLX Boot Alerts
        local OS_SILENT=""
        local os_files=() osf
        while IFS= read -r osf; do [ -n "$osf" ] && os_files+=("$osf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "savecore.log" "disk_resize.log" "fsck.log" "check_raid.log" "pe_distrib_err.log" "blx-boot.log")
        if [ ${#os_files[@]} -gt 0 ]; then
            OS_SILENT=$(LC_ALL=C zgrep -HinE "error|fail|degraded|corrupt|panic|crash|abort" "${os_files[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-350 | tail -n 8)
        fi
        if [ -n "$OS_SILENT" ]; then
            echo -e "\e[33m[OS / Boot / RAID / Savecore Alerts]:\e[0m"
            echo "$OS_SILENT" | sed 's/^/  /'
            SC_WARN+=("OS/Boot/RAID/Savecore/BLX-boot errors found in var/log")
        fi

        # Crash-Anchored Forensic Sweep
        if [ "$CORE_FOUND" -eq 1 ] && [ -n "$CORE_TS" ]; then
            local c_mon_day c_hr
            c_mon_day=$(echo "$CORE_TS" | awk '{print $1"[[:space:]]+"$2}')
            c_hr=$(echo "$CORE_TS" | awk '{print $3}' | cut -d: -f1)
            echo -e "\n\e[1;33m [!] CRASH-ANCHORED SWEEP (Around $CORE_TS -- hour ${c_hr}:xx | Source: $CORE_TS_SRC):\e[0m"
            local SWEEP_HITS=""
            if [ ${#LOG_NS[@]} -gt 0 ] || [ ${#LOG_MSG[@]} -gt 0 ]; then
                SWEEP_HITS=$(zgrep -HinE "${c_mon_day}[[:space:]]+${c_hr}:[0-9]{2}" "${LOG_NS[@]}" "${LOG_MSG[@]}" 2>/dev/null | grep -iE "APPFW_|BOT_|CMD_EXECUTED|signal|pitboss|STATECHANGE|Version Mismatch|PARTIAL_FAIL|core dumped" | tail -n 15)
            fi
            [ -n "$SWEEP_HITS" ] && echo "$SWEEP_HITS" || echo " -> No high-signal trigger lines matched in hour ${c_hr}:xx."
        fi

        # --- 2. L2/L3 NETWORK & ARP CHAOS ---
        _step "3/9" "Checking ARP & L2/L3 anomalies"
        echo -e "\n\e[1m[!] 2. NETWORK ANOMALIES (Duplicate IPs, MAC Flaps, ARP Overwrites)\e[0m"
        echo "-----------------------------------------------------------------------"
        local NET_ANOM=""
        [ ${#LOG_MSG[@]} -gt 0 ] && NET_ANOM=$(zgrep -HinE "duplicate IP|moved from|arp info overwritten|MAC address has changed" "${LOG_MSG[@]}" 2>/dev/null | tail -n 10)
        if [ -n "$NET_ANOM" ]; then
            echo "$NET_ANOM"
            SC_WARN+=("ARP/MAC flapping or duplicate IP detected in messages")
        else
            echo " -> ARP/MAC: No immediate network chaos detected."
        fi

        # NTP Sync & Hypervisor Clock-War Check (ntpq-npcrv.out + ntpd.log + vmtoolsd)
        local ntpq_f="" ntp_jumps="" ntp_peer_bad=0
        for ntpq_f in "$sroot/shell/ntpq-npcrv.out" "$sroot/shell/ntpq-pn.out" "$sroot/shell/ntpq-p.out"; do
            [ -s "$ntpq_f" ] && break
            ntpq_f=""
        done
        local ntp_logs=()
        while IFS= read -r lf; do [ -n "$lf" ] && ntp_logs+=("$lf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "ntpd.log" 2)

        if [ -n "$ntpq_f" ] || [ ${#ntp_logs[@]} -gt 0 ]; then
            echo -e "\n[NTP Sync & Clock-Jump Check]:"
            if [ -n "$ntpq_f" ]; then
                local ntpq_out
                ntpq_out=$(grep -E '^[*+]|no_sys_peer|offset=' "$ntpq_f" 2>/dev/null | head -n 10)
                if [ -n "$ntpq_out" ]; then
                    echo "$ntpq_out" | sed 's/^/  /'
                fi
                if grep -q "no_sys_peer" "$ntpq_f" 2>/dev/null; then
                    ntp_peer_bad=1
                    echo -e "\e[33m -> [WARNING]: NTP reports no_sys_peer in $(basename "$ntpq_f").\e[0m"
                    SC_WARN+=("NTP has no_sys_peer ($(basename "$ntpq_f"))")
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
                elif [ "$ntp_peer_bad" -eq 0 ]; then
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

            local LIC_MSG=""
            if [ ${#LOG_MSG[@]} -gt 0 ] || [ ${#LOG_NS[@]} -gt 0 ]; then
                LIC_MSG=$(zgrep -HinE "license.*expired|grace period|(^|[^a-zA-Z0-9_])las([^a-zA-Z0-9_]|$).*(fail|error|expired|denied)|las_activation" "${LOG_MSG[@]}" "${LOG_NS[@]}" "$_NS_ROOT/var/log/license.log" 2>/dev/null | grep -ivE "LOGIN_FAILED|CMD_EXECUTED|objectClass=" | tail -n 4)
            fi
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

            local HA_MSG=""
            [ ${#LOG_MSG[@]} -gt 0 ] && HA_MSG=$(zgrep -HinE "Version Mismatch|PARTIAL_FAIL|STAYSECONDARY|STAYPRIMARY|HA_STATE|failover" "${LOG_MSG[@]}" 2>/dev/null | tail -n 8)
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
                local exp_bound_cnt exp_unused_cnt
                exp_bound_cnt=$(echo "$EXP_OUT" | grep -cE "\[Bound To\]:[[:space:]]*(vserver|service|serviceGroup)" 2>/dev/null || echo 0)
                exp_unused_cnt=$(echo "$EXP_OUT" | grep -c "Unused (not bound in ns.conf)" 2>/dev/null || echo 0)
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
            local AAA_FAIL=""
            if [ ${#LOG_NS[@]} -gt 0 ]; then
                AAA_FAIL=$(zgrep -HinE "LOGIN_FAILED|SAML.*FAIL|LDAP.*FAIL|EPA_FAIL|([^a-zA-Z]|^)STA[[:space:]_-].*(FAIL|ERROR|TIMEOUT|INVALID)|local0\.(err|crit|alert|warning).*AAA" "${LOG_NS[@]}" 2>/dev/null | grep -v "CMD_EXECUTED" | tail -n 10)
            fi
            [ -n "$AAA_FAIL" ] && { echo -e "\e[33m[AAA/Gateway Failures]:\e[0m\n$AAA_FAIL"; SC_WARN+=("Gateway/AAA failures in ns.log* (run 'nsgw' for Gateway/CVAD boundary report)"); } || echo " -> AAA/Gateway: No errors/failures in recent ns.log*."
            if [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ] && [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null; then
                local sta_dn_cnt
                sta_dn_cnt=$(awk '
                    BEGIN { in_vpn=0 }
                    /^(>|exec:[ \t]*)?[ \t]*show vpn (vserver|sta)/ { in_vpn=1; next }
                    in_vpn && (/^exec:/ || /^>/) { in_vpn=0 }
                    in_vpn && /STA Server:.*DOWN|STA.*State:[ \t]*DOWN/ { c++ }
                    END { print c+0 }
                ' "$_NS_SHOWCMDS" 2>/dev/null)
                if [ "${sta_dn_cnt:-0}" -gt 0 ]; then
                    echo -e "\e[31m -> [CRITICAL]: $sta_dn_cnt Gateway STA Server(s) marked DOWN in showcmds.txt (run 'nsgw')!\e[0m"
                    SC_CRIT+=("$sta_dn_cnt Gateway STA Server(s) marked DOWN in showcmds.txt (run 'nsgw')")
                fi
            fi

            local WAF_DR=""
            if [ ${#LOG_NS[@]} -gt 0 ]; then
                WAF_DR=$(zgrep -HinE "APPFW_.*(BLOCKED|DROPPED|STARTURL|VIOLATION)|BOT_.*_BLOCKED" "${LOG_NS[@]}" 2>/dev/null | tail -n 10)
            fi
            [ -n "$WAF_DR" ] && { echo -e "\e[33m[WAF/Bot Blocks]:\e[0m\n$WAF_DR"; SC_WARN+=("AppFW/Bot blocks detected in ns.log*"); } || echo " -> WAF/Bot: No blocks in recent ns.log*."

            local MON_FAIL=""
            if [ ${#LOG_NOT[@]} -gt 0 ]; then
                MON_FAIL=$(LC_ALL=C zgrep -HinE "EVENT DEVICE(UP|DOWN)|MON_PROBE|MONITOR_FAILURE|EVENT.*(UP|DOWN)" "${LOG_NOT[@]}" 2>/dev/null | LC_ALL=C grep -viE "ns_cleanup|telemetry_orchestrator" | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 8)
            fi
            [ -n "$MON_FAIL" ] && echo -e "\e[33m[Monitor Flaps]:\e[0m\n$MON_FAIL" || echo " -> Monitors: No recent UP/DOWN flaps in notice.log*."

            if [ -n "$TELEM_STATS" ]; then
                local SSL_FAIL
                SSL_FAIL=$(echo "$TELEM_STATS" | grep -iE 'handshake_fail|cipher_mismatch|retransmit' | grep -v -w '0' | head -n 8)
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
        fi

        fi

        # --- EXECUTIVE SCORECARD ---
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m [EXECUTIVE SCORECARD] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        echo "  [TELEMETRY] ${SC_TELEM%%|*} -- ${SC_TELEM#*|}"
        if [ ${#SC_CRIT[@]} -eq 0 ] && [ ${#SC_WARN[@]} -eq 0 ]; then
            echo -e "\e[32m  [ALL CLEAR] No critical silent killers or warnings flagged in Phase 1.\e[0m"
        else
            local item
            for item in "${SC_CRIT[@]}"; do
                echo -e "\e[31m  [CRITICAL]  $item\e[0m"
            done
            for item in "${SC_WARN[@]}"; do
                echo -e "\e[33m  [WARNING]   $item\e[0m"
            done
        fi
        echo -e "\e[1m=======================================================================\e[0m"
    } > "$TMP_RPT"

    _ns_spin_stop

    if [ "$SILENT_END" -eq 0 ]; then
        cat "$TMP_RPT"
    fi

    _ns_strip_ansi < "$TMP_RPT" > "$REPORT"
    rm -f "$TMP_RPT"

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
    trap "_ns_spin_stop" EXIT INT
    local QUICK_MODE="$1"
    local TIME_SLICE="$2"
    local t0=$SECONDS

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
    nstriage -q --silent-end >/dev/null 2>&1
    _ns_spin_stop
    if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [1/%d] Generating 01_nstriage_report.txt (Phase 1 Scorecard)..." "$total_steps" >/dev/tty; } 2>/dev/null || true; fi
    printf " DONE (%ds)\n" "$((SECONDS - s1))"

    # --- STEP 2: 02_show_triage.txt (Skipped cleanly for Backups & standalone ns.conf) ---
    local step_inv=3 step_log=4 step_diff=5
    if [ "$is_static_only" -eq 1 ]; then
        step_inv=2; step_diff=3
    else
        local s2=$SECONDS
        printf "  [2/%d] Generating 02_show_triage.txt ('show' %s)..." "$total_steps" "$mode_lbl"
        if _have show; then
            _ns_spin_start "[2/$total_steps] Running 'show' suite ($BTYPE | $mode_lbl)"
            if [ "$QUICK_MODE" -eq 1 ]; then
                _NS_SHOW_QUIET=1 nsshow -f --noprompt >/dev/null 2>&1
            else
                _NS_SHOW_QUIET=1 nsshow --noprompt >/dev/null 2>&1
            fi
            _ns_spin_stop
            if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [2/%d] Generating 02_show_triage.txt ('show' %s)..." "$total_steps" "$mode_lbl" >/dev/tty; } 2>/dev/null || true; fi
            printf " DONE (%ds)\n" "$((SECONDS - s2))"
        else
            {
                echo "PHASE 2 SHOW TRIAGE SKIPPED: 'show' utility not installed on this host."
            } > "$OUTDIR/${_NS_FILE_PREFIX}_02_show_triage.txt"
            printf " SKIPPED (no 'show' binary)\n"
        fi
    fi

    # --- STEP 3: 03_system_inventory.txt (with exact line-numbered TOC) ---
    local s3=$SECONDS
    printf "  [%d/%d] Generating 03_system_inventory.txt (TOC + Overview Suite)..." "$step_inv" "$total_steps"
    local inv_meta inv_body inv_toc
    inv_meta=$(mktemp "/tmp/ns_inv_m.XXXXXX")
    inv_body=$(mktemp "/tmp/ns_inv_b.XXXXXX")
    inv_toc=$(mktemp "/tmp/ns_inv_t.XXXXXX")

    {
        echo "Bundle       : $BNAME ($BTYPE)"
        echo "Bundle Path  : $_NS_ROOT"
        echo "Mode         : $mode_lbl"
        echo "Generated At : $(date '+%Y-%m-%d %H:%M:%S %Z')"
    } > "$inv_meta"

    local inv_idx=0
    local inv_total=12
    [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ] && inv_total=13
    _inv_add() {
        local title="$1"
        shift
        inv_idx=$((inv_idx + 1))
        _ns_spin_start "[3/$total_steps] Inventory ($inv_idx/$inv_total): $title"
        local cur_line=$(( $(wc -l < "$inv_body" | tr -d ' ') + 1 ))
        printf '%d|%s\n' "$cur_line" "$title" >> "$inv_toc"
        {
            echo "================================================================================"
            echo ">>> SECTION: $title"
            echo "================================================================================"
            _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 "$@" 2>&1 | _ns_strip_ansi
            echo ""
        } >> "$inv_body"
        _ns_spin_stop
    }

    if [ "$BTYPE" = "BACKUP_FULL" ]; then
        inv_total=8
        _inv_add "SYSTEM & BACKUP DASHBOARD (sysinfo)" sysinfo
        _inv_add "STATIC CONFIG & BACKUP AUDIT (nsaudit)" nsaudit
        if [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1; then
            _inv_add "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" nsgw
        fi
        _inv_add "TOPOLOGY & IPs (nsips)" nsips
        _inv_add "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" nslist
        _inv_add "OFFLINE SSL CERTIFICATE AUDIT (nscerts)" nscerts
        _inv_add "SSL CHAINS & BINDINGS (nscerts -b)" nscerts -b
        _inv_add "LICENSE & LAS JSON AUDIT (nslic)" nslic
        _inv_add "CONFIG SECURITY, THEMES & PERSISTENCE (nssec)" nssec
    elif [ "$BTYPE" = "BACKUP_BASIC" ] || [ "$BTYPE" = "NSCONF" ]; then
        inv_total=6
        _inv_add "SYSTEM & CONFIG DASHBOARD (sysinfo)" sysinfo
        _inv_add "STATIC CONFIG & UPGRADE AUDIT (nsaudit)" nsaudit
        if [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1; then
            _inv_add "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" nsgw
        fi
        _inv_add "TOPOLOGY & IPs (nsips)" nsips
        _inv_add "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" nslist
        _inv_add "SSL CHAINS & BINDINGS (nscerts -b)" nscerts -b
        _inv_add "CONFIG SECURITY & PERSISTENCE (nssec)" nssec
    elif [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ]; then
        inv_total=15
        _inv_add "SYSTEM DASHBOARD (sysinfo)" sysinfo
        _inv_add "STATIC CONFIG & UPGRADE AUDIT (nsaudit)" nsaudit
        if [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1; then
            _inv_add "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" nsgw
        fi
        _inv_add "TOPOLOGY & IPs (nsips)" nsips
        _inv_add "VIRTUAL SERVERS, SERVICES & GROUPS (nslist)" nslist
        _inv_add "SSL CERTIFICATES STATUS (nscerts)" nscerts
        _inv_add "SSL CHAINS & BINDINGS (nscerts -b)" nscerts -b
        _inv_add "HA NODE STATE & SYNC (nsha)" nsha
        _inv_add "LICENSE & LAS JSON AUDIT (nslic)" nslic
        _inv_add "SECURITY & LOGIN SWEEP (nssec)" nssec
        _inv_add "ROUTING TABLE (nsroute)" nsroute
        _inv_add "PROCESS SNAPSHOT (nsps)" nsps
        _inv_add "CORE / CRASH DUMPS & UNO (nscrashes)" nscrashes
        _inv_add "REBOOTS & PANICS (nsboot)" nsboot
        _inv_add "OFFLINE NEWNSLOG EVENTS (nsoffline)" nsoffline
        if { [ -s "$_NS_ROOT/shell/gslb_running_config.conf" ] || { [ -n "$_NS_CONF" ] && grep -qiE '^add gslb (vserver|site) ' "$_NS_CONF" 2>/dev/null; }; } && type nsgslb >/dev/null 2>&1; then
            _inv_add "GSLB & MEP SYNC AUDIT (nsgslb)" nsgslb
        fi
        if [ -r "$_NS_ROOT/var/log/callhome.log" ] || [ -r "$_NS_ROOT/nsconfig/.callhome.conf" ] || [ -d "$_NS_ROOT/var/mastools/logs" ] || _ns_has_glob "$_NS_ROOT/var/log/mastools*.log*" || _ns_has_glob "$_NS_ROOT/var/log/admautoreg.log*"; then
            _inv_add "CALLHOME & BUILT-IN AGENT (mpstelem)" mpstelem
        fi
    else
        _inv_add "SYSTEM DASHBOARD (sysinfo)" sysinfo
        _inv_add "MPS / SDX HEALTH & DISK HOGS (mpshealth)" mpshealth
        _inv_add "TELEMETRY PIPELINE (mpstelem)" mpstelem
        _inv_add "LICENSING / LAS / CLOUD CONNECT (mpslic)" mpslic
        _inv_add "INVENTORY, EVENTS & SIBLINGS (mpsinv)" mpsinv
        if [ "$BTYPE" = "ADM_AGENT" ]; then
            _inv_add "AGENT TUNNEL, PROXY, TLS & SDC (mpsagent)" mpsagent
        else
            _inv_add "DATABASE / POSTGRES / PGXL (mpsdb)" mpsdb
        fi
        if [ "$BTYPE" = "ADM" ]; then
            _inv_add "CVE & STALE-INVENTORY AUDIT (mpscve)" mpscve
        fi
        _inv_add "SECURITY & LOGIN SWEEP (nssec)" nssec
        _inv_add "ROUTING TABLE (nsroute)" nsroute
        _inv_add "PROCESS SNAPSHOT (nsps)" nsps
        _inv_add "CORE / CRASH DUMPS (nscrashes)" nscrashes
        _inv_add "REBOOTS & PANICS (nsboot)" nsboot
    fi

    _ns_write_with_toc "$OUTDIR/${_NS_FILE_PREFIX}_03_system_inventory.txt" "03 SYSTEM INVENTORY ($BNAME | $BTYPE)" "$inv_meta" "$inv_body" "$inv_toc"
    rm -f "$inv_meta" "$inv_body" "$inv_toc"
    _ns_spin_stop
    if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [%d/%d] Generating 03_system_inventory.txt (TOC + Overview Suite)..." "$step_inv" "$total_steps" >/dev/tty; } 2>/dev/null || true; fi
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
        echo "Bundle       : $BNAME ($BTYPE)"
        echo "Bundle Path  : $_NS_ROOT"
        echo "Mode         : $mode_lbl (Max Rotated Files: $max_rot | Raw Ceiling: $max_raw | Timeline Cap: $max_out)"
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
    if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [4/%d] Generating 04_recent_logs.txt (Smart Dedup, max %d rot / %d raw)..." "$total_steps" "$max_rot" "$max_raw" >/dev/tty; } 2>/dev/null || true; fi
    printf " DONE (%ds)\n" "$((SECONDS - s4))"

    fi

    # --- STEP 5: 05_config_diff.txt (ADC / BLX Saved-vs-Running + BACKUP_FULL save/upgrade history) ---
    if [ "$BTYPE" = "ADC" ] || [ "$BTYPE" = "BLX" ] || [ "$BTYPE" = "BACKUP_FULL" ]; then
        local s5=$SECONDS
        local diff_lbl="Full Saved vs Running Diff"
        [ "$BTYPE" = "BACKUP_FULL" ] && diff_lbl="Backup Config History Diff (ns.conf.0 & NS*)"
        printf "  [%d/%d] Generating 05_config_diff.txt (%s)..." "$step_diff" "$total_steps" "$diff_lbl"
        _ns_spin_start "[$step_diff/$total_steps] Running nsdiff -f ($diff_lbl)"
        _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsdiff -f 2>&1 | _ns_strip_ansi > "$OUTDIR/${_NS_FILE_PREFIX}_05_config_diff.txt"
        _ns_spin_stop
        if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [%d/%d] Generating 05_config_diff.txt (%s)..." "$step_diff" "$total_steps" "$diff_lbl" >/dev/tty; } 2>/dev/null || true; fi
        printf " DONE (%ds)\n" "$((SECONDS - s5))"
    fi

    # --- BONUS AUTO-REPORT: 07_gw_cvad_report.txt (Auto-generated whenever Gateway VPN vServers exist) ---
    if [ -n "$_NS_CONF" ] && grep -qiE '^add vpn vserver ' "$_NS_CONF" 2>/dev/null && type nsgw >/dev/null 2>&1; then
        local sgw=$SECONDS
        printf "  [+] Generating 07_gw_cvad_report.txt (Gateway <-> CVAD Boundary Proof)..."
        _ns_spin_start "[+] Running nsgw -s (Gateway <-> CVAD Boundary Report)"
        _NS_REC_ACTIVE=1 _NS_SPIN_LOCK=1 nsgw -s >/dev/null 2>&1
        _ns_spin_stop
        if [ -t 1 ] && [ -c /dev/tty ]; then { printf "\r\033[K  [+] Generating 07_gw_cvad_report.txt (Gateway <-> CVAD Boundary Proof)..." >/dev/tty; } 2>/dev/null || true; fi
        printf " DONE (%ds)\n" "$((SECONDS - sgw))"
    fi

    unset -f _inv_add _log_dedup_section
    echo -e "  \e[32m[NODE COMPLETE]\e[0m Finished $BNAME in $((SECONDS - t0))s -> $OUTDIR"
}

# --------------------------------------------------------------------
# 4. CONTEXT-AWARE CASE DOSSIER GENERATOR (nsdeep)
# --------------------------------------------------------------------
nsdeep() {
    local QUICK_MODE=0
    local ALL_MODE=0
    local TIME_SLICE=""

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsdeep [-q] [-a] [-t \"<timestamp_pattern>\"]"
                echo ""
                echo "What it does:"
                echo "  One-command WinSCP-ready Case Dossier generator. Strictly read-only."
                echo "  Adapts automatically to where you run it:"
                echo "    - Inside a bundle : Runs immediately on that node with zero prompts."
                echo "    - At a case root  : Discovers all extracted bundles (ADC, BLX, SDX,"
                echo "                        Console, Agent), warns about unextracted archives,"
                echo "                        opens a multi-select picker (1, 1 3, or A), runs each"
                echo "                        in an isolated subshell, and auto-runs 'nsmatch -s'."
                echo ""
                echo "Files Created under <CASE_NUM>_triage/<Node>/:"
                echo "  00_cross_bundle_match.txt  (case root) Clock/TZ, build & two-way log match"
                echo "  01_nstriage_report.txt     Phase 1 Executive Scorecard & red flags"
                echo "  02_show_triage.txt         Context-aware 'show' suite (-f in -q mode)"
                echo "  03_system_inventory.txt    Exact line-numbered TOC + all overview tools"
                echo "  04_recent_logs.txt         Exact line-numbered TOC + Smart-Dedup logs + -t slice"
                echo "  05_config_diff.txt         (ADC/BLX) Complete Saved vs Running config diff"
                echo "  06_session_rec.txt         Created manually whenever you run 'rec'"
                echo ""
                echo "Options:"
                echo "  -q, --quick       Fast live-call mode (nsshow -f, active + .0 logs only)."
                echo "  -t \"<pattern>\"    Include a targeted cross-log incident time slice in 04_recent_logs.txt."
                echo "  -a, --all         Non-interactive: run on ALL discovered bundles at case root."
                echo ""
                echo "Examples:"
                echo "  nsdeep -q                       -> Fast dossier for active node (or case picker)"
                echo "  nsdeep -a -q                    -> Fast dossier for EVERY bundle in the case + nsmatch"
                echo "  nsdeep -t 'Dec 24 12:0[0-5]'    -> Full dossier + 5-minute incident log slice"
                return 0
                ;;
            -q|--quick) QUICK_MODE=1; shift ;;
            -a|--all)   ALL_MODE=1; shift ;;
            -t|--time)
                if [ -z "$2" ]; then echo "[ERROR] -t requires a timestamp pattern (e.g., -t 'Dec 24 12:00')"; return 1; fi
                TIME_SLICE="$2"; shift 2 ;;
            *)
                echo "[ERROR] Unknown option: $1 (run 'nsdeep -h' for usage)"
                return 1 ;;
        esac
    done

    local total_start=$SECONDS

    # Check if we are currently INSIDE a bundle (silent upward walk)
    local chk="$PWD" inside_root="" inside_type=""
    while [ -n "$chk" ] && [ "$chk" != "/" ]; do
        inside_type=$(_ns_detect_type "$chk")
        if [ -n "$inside_type" ]; then
            inside_root="$chk"
            break
        fi
        chk=$(dirname "$chk")
    done

    # --- MODE 1: INSIDE A BUNDLE (run immediately, zero prompts) ---
    if [ -n "$inside_root" ]; then
        ( cd "$inside_root" && _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
        local rc=$?
        local total_el=$((SECONDS - total_start))
        if [ $rc -eq 0 ]; then
            _ns_ctx >/dev/null 2>&1
            echo -e "\n\e[1;32m================================================================================\e[0m"
            printf '\a\033[1;32m[DONE]\033[0m nsdeep completed in %ss | WinSCP folder: %s\n' "$total_el" "$_NS_TRIAGE_BASE"
            echo -e "\e[1;33m  TIP:\e[0m Before starting manual deep-dive commands, type \e[1mrec\e[0m to record your session"
            echo -e "       cleanly into \e[36m06_session_rec.txt\e[0m inside the same triage folder."
            echo -e "\e[1;32m================================================================================\e[0m\n"
        fi
        return $rc
    fi

    # --- MODE 2: AT CASE ROOT (discover all bundles/backups/ns.conf, warn archives & Old/, picker) ---
    local old_dirs
    old_dirs=$(find "$PWD" -maxdepth 1 -type d \( -name "Old" -o -name "old" -o -name "OLD" -o -name "archive" -o -name "Archive" -o -name "backup_old" \) -exec basename {} \; 2>/dev/null | tr '\n' ' ')
    if [ -n "$old_dirs" ]; then
        echo -e "\n\e[90m[NOTE] Skipped archived folder(s): ${old_dirs}(cd into them directly if you want to scan old bundles)\e[0m"
    fi
    local archives
    archives=$(find "$PWD" -maxdepth 1 -type f \( -iname "*.tgz" -o -iname "*.tar.gz" -o -iname "*.tar.bz2" -o -iname "*.zip" -o -iname "*.tar" \) 2>/dev/null)
    if [ -n "$archives" ]; then
        echo -e "\n\e[33m[NOTE] Unextracted archive(s) detected in $PWD (not scanned until extracted):\e[0m"
        echo "$archives" | sed 's/^/  - /'
    fi

    local btypes=() bpaths=()
    local bt bp
    while IFS='|' read -r bt bp; do
        [ -z "$bp" ] && continue
        btypes+=("$bt")
        bpaths+=("$bp")
    done < <(_ns_discover_bundles "$PWD")

    local total_b=${#bpaths[@]}
    if [ "$total_b" -eq 0 ]; then
        echo -e "\e[31m[!] No extracted NetScaler bundles found in $PWD.\e[0m"
        return 1
    fi

    local selected_idx=()
    if [ "$ALL_MODE" -eq 1 ] || [ "$total_b" -eq 1 ]; then
        local idx
        for idx in "${!bpaths[@]}"; do selected_idx+=("$idx"); done
    else
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m [NSDEEP CASE-ROOT PICKER -- FOUND $total_b BUNDLES IN $(basename "$PWD")] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        local idx
        for idx in "${!bpaths[@]}"; do
            local rel="${bpaths[$idx]#$PWD/}"
            printf "  [%d] %-56s [%s]\n" "$((idx + 1))" "$rel" "${btypes[$idx]}"
        done
        echo ""
        local pick=""
        read -r -p "Select bundle(s) [e.g. '1', '1 3', 'A' for ALL, or 'q' to cancel]: " pick </dev/tty
        if [ -z "$pick" ] || [ "$pick" = "q" ] || [ "$pick" = "Q" ]; then
            echo "Cancelled."
            return 0
        fi
        if [ "$pick" = "a" ] || [ "$pick" = "A" ] || [ "$pick" = "all" ] || [ "$pick" = "ALL" ]; then
            for idx in "${!bpaths[@]}"; do selected_idx+=("$idx"); done
        else
            local tok
            for tok in $pick; do
                if [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "$total_b" ]; then
                    selected_idx+=("$((tok - 1))")
                else
                    echo "[WARN] Ignoring invalid selection token: $tok"
                fi
            done
        fi
        if [ ${#selected_idx[@]} -eq 0 ]; then
            echo "No valid bundles selected."
            return 1
        fi
    fi

    # Resolve numeric case ancestor (so running inside wrapper like NetScalerConsole/ still reports exact <CASE>_triage/)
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

    local run_cnt=0 sidx
    for sidx in "${selected_idx[@]}"; do
        local target_p="${bpaths[$sidx]}"
        local target_t="${btypes[$sidx]}"
        # Isolated subshell per target (handles both directory bundles and standalone NSCONF files)
        if [ -f "$target_p" ] && [ "$target_t" = "NSCONF" ]; then
            ( export _NS_FORCE_CASE_DIR="$force_case_root"; _NS_ROOT="$target_p"; _NS_TYPE="NSCONF"; _ns_populate_ctx_details; _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
        else
            ( export _NS_FORCE_CASE_DIR="$force_case_root"; cd "$target_p" && _nsdeep_run_node "$QUICK_MODE" "$TIME_SLICE" )
        fi
        run_cnt=$((run_cnt + 1))
    done

    # Auto-run nsmatch -s when multiple targets were processed
    if [ "$run_cnt" -ge 2 ]; then
        echo -e "\n\e[1;36m[*] Multiple targets processed ($run_cnt) -- running cross-bundle 'nsmatch -s'...\e[0m"
        nsmatch -s
    fi

    local cnum="${force_case_root##*/}"
    local triage_out="$force_case_root/${cnum}_triage"
    local total_el=$((SECONDS - total_start))
    echo -e "\n\e[1;32m================================================================================\e[0m"
    printf '\a\033[1;32m[DONE]\033[0m nsdeep processed %d bundle(s) in %ss | WinSCP folder: %s\n' "$run_cnt" "$total_el" "$triage_out"
    echo -e "\e[1;33m  TIP:\e[0m Enter any bundle and run \e[1mrec\e[0m to record your manual investigation into \e[36m06_session_rec.txt\e[0m."
    echo -e "\e[1;32m================================================================================\e[0m\n"
}
