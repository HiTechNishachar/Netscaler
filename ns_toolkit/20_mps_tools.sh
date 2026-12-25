# ====================================================================
# 20_mps_tools.sh - CONSOLE (ADM), AGENT, SDX, TELEMETRY, CVE & NSMATCH
# ====================================================================
# Install as: ~/.ns_toolkit/20_mps_tools.sh
# Requires  : 00_core.sh & 10_adc_tools.sh loaded first (handled by load_toolkit.sh)

# Internal helper: resolve the active MPS/SVM root (SDX uses _NS_SVM_ROOT)
_ns_mps_root() {
    if [ "$_NS_TYPE" = "SDX" ] && [ -n "$_NS_SVM_ROOT" ]; then
        echo "$_NS_SVM_ROOT"
    else
        echo "$_NS_ROOT"
    fi
}

# Internal helper: telemetry verdict string for nstriage Executive Scorecard
# Output: "<STATUS>|<DETAIL>"
_ns_telemetry_verdict() {
    local root="${1:-$(_ns_mps_root)}"
    local tdir="$root/var/mps/nstelemetry"
    local logdir="$root/var/mps/log"

    # ADC/BLX CallHome check if not MPS
    if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
        if [ -r "$root/var/log/callhome.log" ]; then
            if grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|error_code:[[:space:]]*0' "$root/var/log/callhome.log" 2>/dev/null | grep -qiE "(^|[^0-9])407([^0-9]|$)|proxy|ssl.*err|tls.*err|certificate|handshake"; then
                echo "PROXY-TLS BLOCKED|CallHome proxy/TLS error in var/log/callhome.log"
            elif grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|error_code:[[:space:]]*0' "$root/var/log/callhome.log" 2>/dev/null | grep -qiE "error|fail|timeout|refused"; then
                echo "FAILING|CallHome upload/connection errors in var/log/callhome.log"
            else
                echo "OK|No CallHome errors in var/log/callhome.log"
            fi
        else
            echo "N/A|No callhome.log present"
        fi
        return 0
    fi

    if [ ! -d "$logdir" ] && [ ! -d "$tdir" ]; then
        echo "N/A|No MPS telemetry directory found"
        return 0
    fi

    # Check execution token on Console (Agent may not always hold one)
    if [ "$_NS_TYPE" = "ADM" ] && [ -d "$tdir" ] && [ ! -s "$tdir/telemetry_execution_token.txt" ]; then
        echo "TOKEN MISSING|var/mps/nstelemetry/telemetry_execution_token.txt missing or empty"
        return 0
    fi

    local tlogs=() f
    for f in "$logdir/nstelemetry.log" "$logdir/nstelemetry.log.0" "$logdir/nstelemetry.log.0.gz" "$logdir/tlmy_forwarder.py.log" "$logdir/console_tlmy_download.py.log" "$logdir/service_tlmy_diagnostics.py.log"; do
        [ -f "$f" ] && tlogs+=("$f")
    done

    if [ ${#tlogs[@]} -eq 0 ]; then
        echo "N/A|No telemetry logs found under var/mps/log/"
        return 0
    fi

    local tv_noise='\[Debug\]|NITRORESP.*"errorcode":[[:space:]]*0|"severity":[[:space:]]*"NONE"|event_failureobj|error_code:[[:space:]]*0|isSSLError[[:space:]]*:[[:space:]]*false'
    if LC_ALL=C zgrep -hiE "(^|[^0-9])407([^0-9]|$)|proxy authentication|proxy.*error|502 Bad Gateway|503 Service|ssl.*error|certificate verify failed|tls.*handshake|x509" "${tlogs[@]}" 2>/dev/null | LC_ALL=C grep -viE "$tv_noise" | grep -q .; then
        echo "PROXY-TLS BLOCKED|Proxy/TLS/cert failure detected in telemetry logs (run 'mpstelem')"
    elif LC_ALL=C zgrep -hiE "ERROR|FATAL|Traceback|upload.*fail|connection refused|timed out|token.*invalid|(^|[^0-9])(401|403)([^0-9]|$)" "${tlogs[@]}" 2>/dev/null | LC_ALL=C grep -viE "$tv_noise" | grep -q .; then
        echo "FAILING|Errors/upload failures found in telemetry logs (run 'mpstelem')"
    else
        echo "OK|No telemetry errors detected in recent logs"
    fi
}

# --------------------------------------------------------------------
# 1. MPS / SDX SYSTEM HEALTH, DISK HOGS & DOM0 CHECK (mpshealth)
# --------------------------------------------------------------------
mpshealth() {
    case "$1" in
        -h|--help)
            echo "Usage: mpshealth"
            echo ""
            echo "What it does:"
            echo "  Runs a targeted infrastructure & daemon health check for Console (ADM),"
            echo "  Console Agent, and SDX (both FreeBSD SVM and XenServer Dom0):"
            echo "    - Key daemons snapshot (shell/ps-aluxwr.out) & load/CPU/RAM (top-b.out)"
            echo "    - Disk usage (/var & partitions from df-akin.out) + Top 15 space hogs"
            echo "      from shell/disk_usage.txt (catches DB/log bloat instantly)"
            echo "    - HA / Cluster status (var/mps/mpsdb/ha_info.csv) & var/mps/system_health/*"
            echo "    - Core/Crash dumps in var/core/ and var/crash/"
            echo "    - On SDX: SVM xen.csv, xen_health_*.csv, svm_memory.csv, IPMI/SEL sensors,"
            echo "      SR-IOV VF counts, plus Dom0 df-alT.out, mdstat.out (RAID), qat-all.txt"
            echo "      (SSL VFs), list_domains.out, xl-dmesg.out & xensource/SMlog/OVS errors."
            echo ""
            echo "Example:"
            echo "  mpshealth      -> Check daemons, disk hogs, HA, and SDX XenServer/RAID health"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot
    mroot=$(_ns_mps_root)

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  MPS / SDX HEALTH & RESOURCE AUDIT [$_NS_TYPE] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        # 1. Disk Partitions & Top Space Hogs
        echo -e "\n\e[1;36m[1. Disk Partitions & Top Space Hogs]:\e[0m"
        local df_f
        df_f=$(find "$mroot" -maxdepth 3 -type f \( -name "df-akin.out" -o -name "df-kh.out" -o -name "df-h.out" \) 2>/dev/null | head -n 1)
        if [ -n "$df_f" ]; then
            echo "  [Partitions ($df_f)]:"
            grep -ivE '^(devfs|procfs|fdescfs|linprocfs)' "$df_f" 2>/dev/null | sed 's/^/    /'
        else
            echo "  -> df output not found."
        fi

        local du_f="$mroot/shell/disk_usage.txt"
        if [ -s "$du_f" ]; then
            if grep -qiE "Total DB Size| size:[[:space:]]*[0-9]+" "$du_f" 2>/dev/null; then
                echo -e "\n  [Top 15 Largest PostgreSQL Tables (shell/disk_usage.txt)]:"
            else
                echo -e "\n  [Top 15 Disk Space Hogs (shell/disk_usage.txt)]:"
            fi
            _ns_top_disk_usage "$du_f" 15 "    "
        fi

        # 2. Load, CPU, RAM & Key Daemons
        echo -e "\n\e[1;36m[2. CPU, Memory & Key MPS Daemons]:\e[0m"
        if [ -s "$mroot/shell/top-b.out" ]; then
            head -n 12 "$mroot/shell/top-b.out" | tr -d '\r' | sed 's/^/  /'
        fi
        local ps_f
        ps_f=$(find "$mroot" -maxdepth 3 -type f \( -name "ps-aluxwr.out" -o -name "ps-alux*" -o -name "ps-aux*" \) 2>/dev/null | head -n 1)
        if [ -n "$ps_f" ]; then
            echo -e "\n  [Key MPS/DB/Agent Daemons]:"
            local pg_idle_cnt
            pg_idle_cnt=$(grep -icE 'postgres:.*idle' "$ps_f" 2>/dev/null || echo 0)
            [ "${pg_idle_cnt:-0}" -gt 0 ] && echo "    [Summary] Postgres idle backends: $pg_idle_cnt (collapsed)"
            grep -iE 'mps_|postgres|redis|nstelemetry|lstream|nsulfd|sdc|gunicorn|mas_' "$ps_f" 2>/dev/null | grep -viE 'postgres:.*idle' | head -n 30 | sed 's/^/    /' || echo "    -> No matching daemons found."
        fi

        # 3. HA State, Upgrade & System Health Reports
        echo -e "\n\e[1;36m[3. HA State & System Health Snapshots]:\e[0m"
        if [ -s "$mroot/var/mps/mpsdb/ha_info.csv" ]; then
            echo "  [ha_info.csv]:"
            head -n 5 "$mroot/var/mps/mpsdb/ha_info.csv" | sed 's/^/    /'
        fi
        if [ -d "$mroot/var/mps/system_health" ]; then
            local sh_f
            for sh_f in db_distribution_mini.txt disk_speed.txt disk_status_get.txt; do
                if [ -s "$mroot/var/mps/system_health/$sh_f" ]; then
                    echo "  [system_health/$sh_f]:"
                    head -n 20 "$mroot/var/mps/system_health/$sh_f" | tr -d '\r' | awk '{ print "    " $0 }'
                fi
            done
        fi
        if [ -s "$mroot/var/mps/log/mas_hb_monit.py.log" ]; then
            local hb_err
            hb_err=$(grep -iE 'error|fail|down|split|timeout' "$mroot/var/mps/log/mas_hb_monit"*.log 2>/dev/null | grep -viE '\[DEBUG\]' | cut -c1-300 | tail -n 8)
            [ -n "$hb_err" ] && { echo "  [HA Heartbeat Monitor Alerts]:"; echo "$hb_err" | sed 's/^/    /'; }
        fi

        # 4. Core / Crash Dumps
        echo -e "\n\e[1;36m[4. Core & Crash Dumps]:\e[0m"
        local cores
        cores=$(find "$mroot/var" -maxdepth 4 -type f \( -path "*/var/core/*" -o -path "*/var/crash/*" \) ! -name "bounds" ! -name "directory_listing.txt" -exec ls -lah {} + 2>/dev/null)
        [ -n "$cores" ] && echo "$cores" | sed 's/^/  /' || echo "  -> Clean (No physical core/crash files found)."

        # 5. SDX-Specific SVM & XenServer Dom0 Deep Health
        if [ "$_NS_TYPE" = "SDX" ]; then
            echo -e "\n\e[1;33m[5. SDX SVM Hardware, Xen Health & IPMI]:\e[0m"
            if [ -s "$mroot/var/mps/mpsdb/xen.csv" ]; then
                echo "  [xen.csv]:"
                awk -F',' '
                    NR==1 { for(i=1;i<=NF;i++) col[$i]=i; next }
                    {
                        printf "    Edition=%s | Version=%s (%s) | BIOS=%s | XenIP=%s | Reachable=%s\n",
                            (col["edition"]?$(col["edition"]):"N/A"),
                            (col["version_long"]?$(col["version_long"]):"N/A"),
                            (col["build_number"]?$(col["build_number"]):"N/A"),
                            (col["bios_version"]?$(col["bios_version"]):"N/A"),
                            (col["xen_mgmt_ip_address"]?$(col["xen_mgmt_ip_address"]):"N/A"),
                            (col["is_xen_reachable"]?$(col["is_xen_reachable"]):"N/A")
                    }
                ' "$mroot/var/mps/mpsdb/xen.csv" 2>/dev/null
            fi
            if [ -s "$mroot/var/mps/mpsdb/svm_memory.csv" ]; then
                echo "  [svm_memory.csv]:"
                head -n 5 "$mroot/var/mps/mpsdb/svm_memory.csv" | sed 's/^/    /'
            fi
            local xh
            for xh in "$mroot"/var/mps/mpsdb/xen_health_*.csv; do
                [ -s "$xh" ] || continue
                local xh_bad
                xh_bad=$(awk 'NR>1' "$xh" 2>/dev/null | grep -iE 'fail|down|crit|warn|degraded|error' | head -n 5)
                if [ -n "$xh_bad" ]; then
                    echo "  [ALERT in $(basename "$xh")]:"
                    echo "$xh_bad" | sed 's/^/    /'
                fi
            done
            if [ -s "$mroot/var/mps/system_health/ipmi_sensor_list.txt" ]; then
                local ipmi_bad
                ipmi_bad=$(grep -iE '\|[[:space:]]*(cr|nc|nr)[[:space:]]*\||fail|fault|degraded|critical|non-recoverable' "$mroot/var/mps/system_health/ipmi_sensor_list.txt" 2>/dev/null | head -n 10)
                if [ -n "$ipmi_bad" ]; then
                    echo "  [IPMI Sensor Alerts]:"
                    echo "$ipmi_bad" | sed 's/^/    /'
                else
                    echo "  [IPMI Sensors]: OK (no critical/fault rows)."
                fi
            fi
            if [ -s "$mroot/var/mps/system_health/ipmitool_sel_elist.txt" ]; then
                local sel_bad
                sel_bad=$(grep -iE 'fail|fault|ecc|uncorrectable|critical|power supply|redundancy lost|overheat' "$mroot/var/mps/system_health/ipmitool_sel_elist.txt" 2>/dev/null | tail -n 8)
                [ -n "$sel_bad" ] && { echo "  [IPMI SEL Hardware Events]:"; echo "$sel_bad" | sed 's/^/    /'; }
            fi
            if [ -s "$mroot/var/mps/system_health/show_summary.txt" ]; then
                local vf_sum
                vf_sum=$(awk '
                    /<device>/ {
                        s = $0
                        while (match(s, /<device>[^<]+<\/device>/)) {
                            dev = substr(s, RSTART + 8, RLENGTH - 17)
                            gsub(/^[ \t]+|[ \t]+$/, "", dev)
                            if (dev != "") { cnt[dev]++; total++ }
                            s = substr(s, RSTART + RLENGTH)
                        }
                    }
                    END {
                        if (total > 0) {
                            out = total " VFs ("
                            first = 1
                            for (d in cnt) { out = out (first ? "" : ", ") d ":" cnt[d]; first = 0 }
                            print out ")"
                        }
                    }
                ' "$mroot/var/mps/system_health/show_summary.txt" 2>/dev/null)
                [ -n "$vf_sum" ] && echo "  [SR-IOV VF Allocation]: $vf_sum"
            fi

            if [ -n "$_NS_DOM0_ROOT" ] && [ -d "$_NS_DOM0_ROOT" ]; then
                echo -e "\n\e[1;33m[6. SDX XenServer Dom0 (bug-report) Health]:\e[0m"
                [ -s "$_NS_DOM0_ROOT/etc/sdx-inventory" ] && { echo "  [sdx-inventory]:"; head -n 10 "$_NS_DOM0_ROOT/etc/sdx-inventory" | sed 's/^/    /'; }
                [ -s "$_NS_DOM0_ROOT/df-alT.out" ] && { echo "  [Dom0 Disk (df-alT.out)]:"; grep -E 'Filesystem|/$|/var|/boot|9[0-9]%|100%' "$_NS_DOM0_ROOT/df-alT.out" 2>/dev/null | head -n 12 | sed 's/^/    /'; }
                [ -s "$_NS_DOM0_ROOT/mdstat.out" ] && { echo "  [Dom0 Software RAID (mdstat.out)]:"; cat "$_NS_DOM0_ROOT/mdstat.out" | sed 's/^/    /'; }
                [ -s "$_NS_DOM0_ROOT/qat-all.txt" ] && { echo "  [Dom0 QAT / SSL Hardware (qat-all.txt)]:"; head -n 15 "$_NS_DOM0_ROOT/qat-all.txt" | sed 's/^/    /'; }
                [ -s "$_NS_DOM0_ROOT/list_domains.out" ] && { echo "  [Running Xen Domains (list_domains.out)]:"; head -n 20 "$_NS_DOM0_ROOT/list_domains.out" | sed 's/^/    /'; }
                if [ -s "$_NS_DOM0_ROOT/xl-dmesg.out" ]; then
                    local xl_err
                    xl_err=$(grep -iE 'error|panic|fault|crash|mce|iommu' "$_NS_DOM0_ROOT/xl-dmesg.out" 2>/dev/null | tail -n 8)
                    [ -n "$xl_err" ] && { echo "  [Xen Hypervisor dmesg Alerts]:"; echo "$xl_err" | sed 's/^/    /'; }
                fi
                local d0_files=() d0f
                while IFS= read -r d0f; do [ -n "$d0f" ] && d0_files+=("$d0f"); done < <(_ns_collect_logs "$_NS_DOM0_ROOT/var/log" 2 "xensource.log" "SMlog" "hypervisor.log" "lom_update-*")
                while IFS= read -r d0f; do [ -n "$d0f" ] && d0_files+=("$d0f"); done < <(_ns_collect_logs "$_NS_DOM0_ROOT/var/log/openvswitch" 2 "ovs-vswitchd.log")
                local dom0_errs=""
                if [ ${#d0_files[@]} -gt 0 ]; then
                    dom0_errs=$(LC_ALL=C zgrep -HinE "error|fatal|exception|crash|failed|timeout" "${d0_files[@]}" 2>/dev/null | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 12)
                fi
                [ -n "$dom0_errs" ] && { echo "  [Recent Dom0 Log Errors (xensource/SMlog/OVS/Xen/LOM)]:"; echo "$dom0_errs" | sed 's/^/    /'; }
            fi
        fi
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 2. CONSOLE AGENT TUNNEL, PROXY, TLS & SDC DIAGNOSTICS (mpsagent)
# --------------------------------------------------------------------
mpsagent() {
    case "$1" in
        -h|--help)
            echo "Usage: mpsagent [filter]"
            echo ""
            echo "What it does:"
            echo "  Deep-dives NetScaler Console Agent connectivity, cloud tunnel, proxy, mTLS,"
            echo "  self-healing, time-sync, and SDC health across:"
            echo "    - var/mps/log/mps_cloudagent.log* (tunnel drops, AgentMsgRouterClient, errorcodes)"
            echo "    - var/mps/log/agent_self_healing.log*, agent_diag*.log*, agent_upgrade.log*"
            echo "    - var/mps/log/register_agent_cloud.py.log*, agent_time_sync*.log*, timesync.py.log*"
            echo "    - var/sdc/log/sdc.log* ([ERROR], Exception, mgmt-monit failures)"
            echo "    - etc/ntp.conf & etc/resolv.conf (clock skew & DNS configuration)"
            echo ""
            echo "Options:"
            echo "  [filter]       Optional substring filter (e.g., an ADC IP or errorcode)."
            echo ""
            echo "Examples:"
            echo "  mpsagent              -> Full Agent tunnel, proxy, TLS & SDC audit"
            echo "  mpsagent 10.248.65.32 -> Filter Agent errors for a specific managed ADC IP"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)
    local logdir="$mroot/var/mps/log"

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  CONSOLE AGENT CONNECTIVITY, PROXY, TLS & SDC AUDIT \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        # 1. NTP & DNS sanity
        echo -e "\n\e[1;36m[1. Agent DNS & Time Sync Config]:\e[0m"
        if [ -r "$mroot/etc/resolv.conf" ]; then
            echo "  [etc/resolv.conf]: $(grep -vE '^[[:space:]]*(#|$)' "$mroot/etc/resolv.conf" | tr '\n' ' ')"
        fi
        if [ -r "$mroot/etc/ntp.conf" ]; then
            echo "  [etc/ntp.conf]   : $(grep -E '^[[:space:]]*(server|pool)' "$mroot/etc/ntp.conf" | tr '\n' ' ')"
        fi
        _ns_spin_start "mpsagent: scanning time-sync logs"
        local ts_files=() tsf
        while IFS= read -r tsf; do [ -n "$tsf" ] && ts_files+=("$tsf"); done < <(_ns_collect_logs "$logdir" 2 "agent_time_sync*.log*" "timesync.py.log")
        local ts_err=""
        if [ ${#ts_files[@]} -gt 0 ]; then
            ts_err=$(LC_ALL=C zgrep -HinE "error|fail|skew|drift|refused|timeout" "${ts_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 6)
        fi
        _ns_spin_stop
        [ -n "$ts_err" ] && { echo "  [Time Sync Errors]:"; echo "$ts_err" | sed 's/^/    /'; }

        # 2. Proxy / TLS / mTLS / Tunnel Blockers
        echo -e "\n\e[1;36m[2. Cloud Tunnel, Proxy (407/502/503) & TLS/mTLS Blockers (newest logs)]:\e[0m"
        _ns_spin_start "mpsagent: scanning newest cloudagent/register/sdc/messages for proxy & TLS"
        local pfiles=() pf
        while IFS= read -r pf; do [ -n "$pf" ] && pfiles+=("$pf"); done < <(_ns_collect_logs "$logdir" 2 "mps_cloudagent.log" "register_agent_cloud.py.log")
        while IFS= read -r pf; do [ -n "$pf" ] && pfiles+=("$pf"); done < <(_ns_collect_logs "$mroot/var/sdc/log" 2 "sdc.log")
        while IFS= read -r pf; do [ -n "$pf" ] && pfiles+=("$pf"); done < <(_ns_collect_logs "$mroot/var/log" 2 "messages")
        local proxy_hits=""
        if [ ${#pfiles[@]} -gt 0 ]; then
            proxy_hits=$(LC_ALL=C zgrep -HinE "(^|[^0-9])407([^0-9]|$)|502 Bad|503 Service|proxy|ssl|tls|x509|certificate|handshake|disconnect|tunnel|Message Router URL is empty|heartbeat.*fail" "${pfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|isSSLError[[:space:]]*:[[:space:]]*false|error_code:[[:space:]]*0' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 25)
        fi
        _ns_spin_stop
        [ -n "$proxy_hits" ] && echo "$proxy_hits" | sed 's/^/  /' || echo "  -> No proxy/TLS/tunnel blockers matched."

        # 3. mps_cloudagent.log Errors & NITRO errorcodes
        echo -e "\n\e[1;36m[3. mps_cloudagent.log Errors & Retries (newest logs)]:\e[0m"
        _ns_spin_start "mpsagent: scanning newest mps_cloudagent.log*"
        local cafiles=() caf
        while IFS= read -r caf; do [ -n "$caf" ] && cafiles+=("$caf"); done < <(_ns_collect_logs "$logdir" 2 "mps_cloudagent.log")
        local ca_hits=""
        if [ ${#cafiles[@]} -gt 0 ]; then
            ca_hits=$(LC_ALL=C zgrep -HinE "\[Error\]|\[FATAL\]|errorcode:|AgentMsgRouterClient|Empty value for Tenant" "${cafiles[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 25)
        fi
        _ns_spin_stop
        [ -n "$ca_hits" ] && echo "$ca_hits" | sed 's/^/  /' || echo "  -> No errors found in mps_cloudagent.log*."

        # 4. Self-Healing, Diagnostics & Auto-Upgrade Logs
        echo -e "\n\e[1;36m[4. Self-Healing, Diagnostics & Upgrade Logs (newest logs)]:\e[0m"
        _ns_spin_start "mpsagent: scanning self-healing, diag & upgrade logs"
        local aux_files=() axf
        while IFS= read -r axf; do [ -n "$axf" ] && aux_files+=("$axf"); done < <(_ns_collect_logs "$logdir" 2 "agent_self_healing.log" "agent_diag*.log*" "agent_upgrade.log")
        local aux_hits=""
        if [ ${#aux_files[@]} -gt 0 ]; then
            aux_hits=$(LC_ALL=C zgrep -HinE "error|fail|restart|crash|timeout|exception|upgrade" "${aux_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
        fi
        _ns_spin_stop
        [ -n "$aux_hits" ] && echo "$aux_hits" | sed 's/^/  /' || echo "  -> No self-healing/diag/upgrade errors found."

        # 5. SDC (Service Delivery Controller) Log Errors
        echo -e "\n\e[1;36m[5. SDC Errors (newest var/sdc/log/sdc.log*)]:\e[0m"
        if [ -d "$mroot/var/sdc/log" ]; then
            _ns_spin_start "mpsagent: scanning newest sdc.log*"
            local sdc_files=() sdf
            while IFS= read -r sdf; do [ -n "$sdf" ] && sdc_files+=("$sdf"); done < <(_ns_collect_logs "$mroot/var/sdc/log" 2 "sdc.log")
            local sdc_hits=""
            if [ ${#sdc_files[@]} -gt 0 ]; then
                sdc_hits=$(LC_ALL=C zgrep -HinE "\[ERROR\]|\[CRITICAL\]|Exception|Traceback|fail" "${sdc_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
            fi
            _ns_spin_stop
            [ -n "$sdc_hits" ] && echo "$sdc_hits" | sed 's/^/  /' || echo "  -> No errors found in sdc.log*."
        else
            echo "  -> var/sdc/log not found."
        fi
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 3. TELEMETRY, LOGSTREAM, ULFD & CALLHOME AUDIT (mpstelem)
# --------------------------------------------------------------------
mpstelem() {
    case "$1" in
        -h|--help)
            echo "Usage: mpstelem [filter]"
            echo ""
            echo "What it does:"
            echo "  Audits NetScaler Telemetry, CallHome, Logstream, and ULFD upload pipelines:"
            echo "    - On Console / Agent:"
            echo "      * Telemetry version & execution token (var/mps/nstelemetry/)"
            echo "      * Last successful upload vs. failure timeline across nstelemetry.log*,"
            echo "        console_tlmy_*.log*, tlmy_forwarder*.log*, service_tlmy_diagnostics*.log*"
            echo "      * Proxy/TLS/Token blockers, collection failures & log bloat size check"
            echo "      * Logstream / ULFD errors & core rotation logs (lstream.log*, nsulfd.log*)"
            echo "    - On ADC / BLX:"
            echo "      * nsconfig/.callhome.conf + var/log/callhome.log* & callhomedebug.log*"
            echo ""
            echo "Example:"
            echo "  mpstelem       -> Full telemetry/callhome upload & proxy-blocker check"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  TELEMETRY / CALLHOME PIPELINE AUDIT [$_NS_TYPE] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        local tv
        tv=$(_ns_telemetry_verdict "$mroot")
        echo "  [Verdict] : ${tv%%|*} -- ${tv#*|}"

        if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
            echo -e "\n\e[1;36m[1. ADC CallHome Config (nsconfig/.callhome.conf)]:\e[0m"
            [ -r "$mroot/nsconfig/.callhome.conf" ] && cat "$mroot/nsconfig/.callhome.conf" | sed 's/^/  /' || echo "  -> .callhome.conf not found."

            echo -e "\n\e[1;36m[2. CallHome Logs (var/log/callhome*.log*)]:\e[0m"
            local ch_files=() chf
            while IFS= read -r chf; do [ -n "$chf" ] && ch_files+=("$chf"); done < <(_ns_collect_logs "$mroot/var/log" 2 "callhome.log" "callhomedebug.log")
            local ch_hits=""
            if [ ${#ch_files[@]} -gt 0 ]; then
                ch_hits=$(LC_ALL=C zgrep -HinE "error|fail|success|upload|proxy|ssl|tls|timeout|(^|[^0-9])(407|50[0-9])([^0-9]|$)" "${ch_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 30)
            fi
            [ -n "$ch_hits" ] && echo "$ch_hits" | sed 's/^/  /' || echo "  -> No callhome log entries matched."
            echo ""
            return 0
        fi

        local tdir="$mroot/var/mps/nstelemetry"
        local logdir="$mroot/var/mps/log"

        echo -e "\n\e[1;36m[1. Telemetry Metadata & Token]:\e[0m"
        [ -r "$tdir/version.conf" ] && echo "  Version : $(cat "$tdir/version.conf" 2>/dev/null | tr -d '\r' | xargs)" || echo "  Version : Not found"
        if [ -s "$tdir/telemetry_execution_token.txt" ]; then
            echo "  Token   : Present ($(wc -c < "$tdir/telemetry_execution_token.txt" | tr -d ' ') bytes)"
        else
            echo "  Token   : Missing or empty (expected on Console; optional on Agent)"
        fi
        if [ -f "$logdir/nstelemetry.log" ]; then
            echo "  LogSize : $(du -h "$logdir/nstelemetry.log" 2>/dev/null | awk '{print $1}') ($logdir/nstelemetry.log)"
        fi

        local tfiles=() tf
        while IFS= read -r tf; do [ -n "$tf" ] && tfiles+=("$tf"); done < <(_ns_collect_logs "$logdir" 2 "nstelemetry.log" "console_tlmy_download.py.log" "tlmy_forwarder.py.log" "tlmy_insights_forwarder.py.log" "service_tlmy_diagnostics.py.log")

        echo -e "\n\e[1;36m[2. Last Success Events (newest logs)]:\e[0m"
        local succ_hits=""
        if [ ${#tfiles[@]} -gt 0 ]; then
            succ_hits=$(LC_ALL=C zgrep -HinE "success|uploaded|completed|200 OK" "${tfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE 'NITRORESP|\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 10)
        fi
        [ -n "$succ_hits" ] && echo "$succ_hits" | sed 's/^/  /' || echo "  -> No recent upload success lines found."

        echo -e "\n\e[1;36m[3. Telemetry Errors, Proxy/TLS Blockers & Collection Failures]:\e[0m"
        local err_hits=""
        if [ ${#tfiles[@]} -gt 0 ]; then
            err_hits=$(LC_ALL=C zgrep -HinE "ERROR|FATAL|Traceback|fail|(^|[^0-9])(401|403|407|502|503)([^0-9]|$)|proxy|ssl|tls|certificate|timeout|refused|exception" "${tfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|NITRORESP.*"errorcode":[[:space:]]*0|"severity":[[:space:]]*"NONE"|event_failureobj|error_code:[[:space:]]*0|isSSLError[[:space:]]*:[[:space:]]*false' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 30)
        fi
        [ -n "$err_hits" ] && echo "$err_hits" | sed 's/^/  /' || echo "  -> No telemetry errors found."

        echo -e "\n\e[1;36m[4. Logstream, ULFD & Core Rotation Logs]:\e[0m"
        local ls_files=() lsf
        while IFS= read -r lsf; do [ -n "$lsf" ] && ls_files+=("$lsf"); done < <(_ns_collect_logs "$mroot/var/log" 2 "lstream.log" "nsulfd.log" "zipped_*_core_file_rotation.log*")
        while IFS= read -r lsf; do [ -n "$lsf" ] && ls_files+=("$lsf"); done < <(_ns_collect_logs "$mroot/var/ulflog" 2 "libulfd.log" "loggateway.log")
        local ls_hits=""
        if [ ${#ls_files[@]} -gt 0 ]; then
            ls_hits=$(LC_ALL=C zgrep -HinE "error|fatal|crash|drop|fail|disconnect|overflow|queue full" "${ls_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|\[nsulf_fill_http_af_object\]|\[nsaf_add_summarized_data\]|servererrorpage\.aspx|AuthenticationServicesCore|error_code:[[:space:]]*0|vpn_ica_app_launch_failure_appflow' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 15)
        fi
        [ -n "$ls_hits" ] && echo "$ls_hits" | sed 's/^/  /' || echo "  -> No Logstream/ULFD errors found."
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 4. CONSOLE / SDX DATABASE & REDIS AUDIT (mpsdb)
# --------------------------------------------------------------------
mpsdb() {
    case "$1" in
        -h|--help)
            echo "Usage: mpsdb [filter]"
            echo ""
            echo "What it does:"
            echo "  Audits PostgreSQL, PGXL, Redis, and DB purge/corruption logs on Console/SDX:"
            echo "    - var/mps/log/DbCorruptionCheck.log*, pg_ctl.log*, pgsql_cmd.py.log*"
            echo "    - var/mps/log/postgresql-*.log* & pgxl_node_client*.log*"
            echo "    - var/mps/log/db_log_purge.py.log* & redis_handler.py.log*"
            echo "    - CSV dump inventory counts in var/mps/mpsdb/ & var/mps/pg_catalog/"
            echo "    - Table bloat summary from var/mps/system_health/db_distribution*.txt"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)
    local logdir="$mroot/var/mps/log"

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  MPS DATABASE (POSTGRES / PGXL / REDIS) AUDIT \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        echo -e "\n\e[1;36m[1. Database Dumps & Table Distribution]:\e[0m"
        local mpsdb_n=0 pgcat_n=0
        [ -d "$mroot/var/mps/mpsdb" ] && mpsdb_n=$(find "$mroot/var/mps/mpsdb" -maxdepth 1 -type f -name "*.csv" 2>/dev/null | wc -l | tr -d ' ')
        [ -d "$mroot/var/mps/pg_catalog" ] && pgcat_n=$(find "$mroot/var/mps/pg_catalog" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')
        echo "  var/mps/mpsdb CSV files      : $mpsdb_n"
        echo "  var/mps/pg_catalog files     : $pgcat_n"
        [ -f "$mroot/var/mps/adm_db_schema_dump.sql" ] && echo "  adm_db_schema_dump.sql       : $(du -h "$mroot/var/mps/adm_db_schema_dump.sql" 2>/dev/null | awk '{print $1}')"
        if [ -s "$mroot/var/mps/system_health/db_distribution_mini.txt" ]; then
            echo "  [db_distribution_mini.txt]:"
            head -n 20 "$mroot/var/mps/system_health/db_distribution_mini.txt" | sed 's/^/    /'
        fi

        echo -e "\n\e[1;36m[2. DB Corruption Check (DbCorruptionCheck.log)]:\e[0m"
        if [ -s "$logdir/DbCorruptionCheck.log" ]; then
            local ok_tbls
            ok_tbls=$(grep -ic "Table is healthy" "$logdir/DbCorruptionCheck.log" 2>/dev/null || echo 0)
            [ "${ok_tbls:-0}" -gt 0 ] && echo "  -> Healthy tables verified: $ok_tbls"
            local corr_hits
            corr_hits=$(grep -iE 'corrupt|error|fail|invalid|panic|damaged' "$logdir/DbCorruptionCheck.log" 2>/dev/null | grep -viE 'Table is healthy|Verifying table' | tail -n 15)
            [ -n "$corr_hits" ] && echo "$corr_hits" | sed 's/^/  /' || echo "  -> No corruption errors found in DbCorruptionCheck.log."
        else
            echo "  -> DbCorruptionCheck.log not present."
        fi

        echo -e "\n\e[1;36m[3. PostgreSQL / PGXL Errors (Connection Slots, Locks, WAL, Replication)]:\e[0m"
        local pg_files=() pf
        while IFS= read -r pf; do [ -n "$pf" ] && pg_files+=("$pf"); done < <(_ns_collect_logs "$logdir" 2 "postgresql-*.log*" "pgxl_node_client.py.log" "pg_ctl.log" "pgsql_cmd.py.log")
        local pg_hits=""
        if [ ${#pg_files[@]} -gt 0 ]; then
            pg_hits=$(LC_ALL=C zgrep -HinE "FATAL|PANIC|ERROR|connection slots|too many clients|deadlock|out of memory|could not extend|replication|corrupt|No space left" "${pg_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 30)
        fi
        [ -n "$pg_hits" ] && echo "$pg_hits" | sed 's/^/  /' || echo "  -> No PostgreSQL/PGXL errors found."

        echo -e "\n\e[1;36m[4. DB Purge & Redis Handler Errors]:\e[0m"
        local r_files=() rf
        while IFS= read -r rf; do [ -n "$rf" ] && r_files+=("$rf"); done < <(_ns_collect_logs "$logdir" 2 "db_log_purge.py.log" "redis_handler.py.log")
        local r_hits=""
        if [ ${#r_files[@]} -gt 0 ]; then
            r_hits=$(LC_ALL=C zgrep -HinE "ERROR|FATAL|Exception|Traceback|fail|timeout|refused" "${r_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 15)
        fi
        [ -n "$r_hits" ] && echo "$r_hits" | sed 's/^/  /' || echo "  -> No DB purge or Redis errors found."
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 5. CONSOLE / SDX POOLED & LAS LICENSING AUDIT (mpslic)
# --------------------------------------------------------------------
mpslic() {
    case "$1" in
        -h|--help)
            echo "Usage: mpslic [filter]"
            echo ""
            echo "What it does:"
            echo "  Audits Console / SDX Pooled Licensing, On-Prem LAS, Cloud Connect, and"
            echo "  flexlm/lmstat status across:"
            echo "    - shell/lmstat.out & var/mps/mpsdb/las_license_*.csv"
            echo "    - var/mps/log/cc_on_prem_las.log*, cloud_connect_diagnostics*.log*,"
            echo "      onprem_cloud_connect_diagnostics.log*, mps_cloudconnect.log*, license*.log*"
            echo "    - var/log/license.log*, ctxslsboc.log*, and SDX var/log/ProdlicSDK*.log*"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)
    local logdir="$mroot/var/mps/log"

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  MPS / SDX LICENSING, LAS & CLOUD CONNECT AUDIT \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        echo -e "\n\e[1;36m[1. LAS Database Tables (var/mps/mpsdb/las_license_*.csv)]:\e[0m"
        local las_csvs=0 f
        for f in "$mroot"/var/mps/mpsdb/las_license_*.csv; do
            [ -s "$f" ] || continue
            las_csvs=1
            echo "  --- $(basename "$f") ---"
            awk -F',' '
                NR==1 {
                    n = 0
                    want = ",nsip,ip_address,hostname,nstype,type,plt_bw_total,activation_status,status,failure_reason,token_exp,expiry_date,license_type,"
                    for (i = 1; i <= NF; i++) {
                        h = $i; gsub(/\r|"/, "", h)
                        if (tolower(h) ~ /token$/ && tolower(h) !~ /exp/) continue
                        if (tolower(h) ~ /signed_token|jwt|blob|cert|password/) continue
                        if (index(want, "," tolower(h) ",") > 0) { n++; cols[n] = i; hdrs[n] = h }
                    }
                    if (n == 0) {
                        for (i = 1; i <= NF && n < 8; i++) {
                            h = $i; gsub(/\r|"/, "", h)
                            if (tolower(h) ~ /signed_token|jwt|blob|cert|password/) continue
                            n++; cols[n] = i; hdrs[n] = h
                        }
                    }
                    out = ""
                    for (k = 1; k <= n; k++) out = out (k > 1 ? " | " : "") hdrs[k]
                    print "    " out
                    next
                }
                NR <= 12 {
                    out = ""
                    for (k = 1; k <= n; k++) {
                        v = $(cols[k]); gsub(/\r|"/, "", v)
                        if (length(v) > 60) v = substr(v, 1, 57) "..."
                        out = out (k > 1 ? " | " : "") v
                    }
                    print "    " out
                }
            ' "$f" 2>/dev/null
        done
        [ "$las_csvs" -eq 0 ] && echo "  -> No las_license_*.csv dumps found."

        echo -e "\n\e[1;36m[2. FlexLM / License Server Status (shell/lmstat.out)]:\e[0m"
        if [ -s "$mroot/shell/lmstat.out" ]; then
            head -n 25 "$mroot/shell/lmstat.out" | tr -d '\r' | sed 's/^/  /'
        else
            echo "  -> shell/lmstat.out not found or empty."
        fi

        echo -e "\n\e[1;36m[3. On-Prem LAS, Cloud Connect & License Log Errors (newest logs)]:\e[0m"
        local lfiles=() lf
        while IFS= read -r lf; do [ -n "$lf" ] && lfiles+=("$lf"); done < <(_ns_collect_logs "$logdir" 2 "cc_on_prem_las.log" "*cloud_connect_diagnostics*.log*" "mps_cloudconnect.log" "license*.log*")
        while IFS= read -r lf; do [ -n "$lf" ] && lfiles+=("$lf"); done < <(_ns_collect_logs "$mroot/var/log" 2 "license.log" "ProdlicSDK*.log*" "ctxslsboc.log")
        local lic_hits=""
        if [ ${#lfiles[@]} -gt 0 ]; then
            lic_hits=$(LC_ALL=C zgrep -HinE "error|fail|grace|expired|denied|entitlement|capacity|threshold|proxy|ssl|tls|(^|[^0-9])(401|403|407)([^0-9]|$)|timeout" "${lfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|event_failureobj' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 30)
        fi
        [ -n "$lic_hits" ] && echo "$lic_hits" | sed 's/^/  /' || echo "  -> No license/LAS/Cloud Connect errors found."
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 6. INVENTORY, NITRO POLLING, APPFLOW & SIBLINGS AUDIT (mpsinv)
# --------------------------------------------------------------------
mpsinv() {
    case "$1" in
        -h|--help)
            echo "Usage: mpsinv [filter]"
            echo ""
            echo "What it does:"
            echo "  Hunts device discovery/inventory polling failures, NITRO 401/403/TLS/timeout"
            echo "  errors, AppFlow decoder drops, and sibling .provisioning / .stylebooks errors:"
            echo "    - mps_inventory.log*, mps_event.log*, mps_service.log*"
            echo "    - mps_afdecoder.log*, mps_afanalytics.log*"
            echo "    - Linked sibling .provisioning/var/provisioning/log/* & .stylebooks/var/stylebooks/log/*"
            echo ""
            echo "Example:"
            echo "  mpsinv 10.10.1.10   -> Trace all inventory/NITRO polling errors for ADC 10.10.1.10"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)
    local logdir="$mroot/var/mps/log"

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  MPS INVENTORY, NITRO POLLING, APPFLOW & SIBLINGS AUDIT \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        echo -e "\n\e[1;36m[1. Inventory & NITRO Polling Errors (newest mps_inventory.log*)]:\e[0m"
        local inv_files=() ivf
        while IFS= read -r ivf; do [ -n "$ivf" ] && inv_files+=("$ivf"); done < <(_ns_collect_logs "$logdir" 2 "mps_inventory.log")
        local inv_hits=""
        if [ ${#inv_files[@]} -gt 0 ]; then
            inv_hits=$(LC_ALL=C zgrep -HinE "\[Error\]|\[Fatal\]|ERROR|FATAL|(^|[^0-9])(401|403)([^0-9]|$)|unauthorized|timeout|refused|inventory.*fail|nitro.*fail" "${inv_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|failed condition check' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 25)
        fi
        [ -n "$inv_hits" ] && echo "$inv_hits" | sed 's/^/  /' || echo "  -> No inventory polling errors found."

        echo -e "\n\e[1;36m[2. Event & Core Service Errors (newest mps_event.log*, mps_service.log*)]:\e[0m"
        local ev_files=() evf
        while IFS= read -r evf; do [ -n "$evf" ] && ev_files+=("$evf"); done < <(_ns_collect_logs "$logdir" 2 "mps_event.log" "mps_service.log")
        local ev_hits=""
        if [ ${#ev_files[@]} -gt 0 ]; then
            ev_hits=$(LC_ALL=C zgrep -HinE "\[Error\]|\[Fatal\]|ERROR|FATAL|Exception|Traceback|timeout" "${ev_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|failed condition check' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
        fi
        [ -n "$ev_hits" ] && echo "$ev_hits" | sed 's/^/  /' || echo "  -> No mps_event/mps_service errors found."

        echo -e "\n\e[1;36m[3. AppFlow Decoder & Analytics Drops (newest mps_afdecoder*, mps_afanalytics*)]:\e[0m"
        local af_files=() aff
        while IFS= read -r aff; do [ -n "$aff" ] && af_files+=("$aff"); done < <(_ns_collect_logs "$logdir" 2 "mps_afdecoder.log" "mps_afanalytics.log")
        local af_hits=""
        if [ ${#af_files[@]} -gt 0 ]; then
            af_hits=$(LC_ALL=C zgrep -HinE "\[Error\]|\[Fatal\]|ERROR|FATAL|Exception|overflow|queue full|drop(ped|ping)?" "${af_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|failed condition check' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 15)
        fi
        [ -n "$af_hits" ] && echo "$af_hits" | sed 's/^/  /' || echo "  -> No AppFlow decoder/analytics errors found."

        if [ -n "$_NS_PROV_ROOT" ] && [ -d "$_NS_PROV_ROOT/var/provisioning/log" ]; then
            echo -e "\n\e[1;36m[4. Linked Sibling Provisioning Errors (.provisioning)]:\e[0m"
            local prov_hits
            prov_hits=$(find "$_NS_PROV_ROOT/var/provisioning/log" -maxdepth 1 -type f -exec zgrep -HinE "ERROR|FATAL|Exception|Traceback|fail" {} + 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 15)
            [ -n "$prov_hits" ] && echo "$prov_hits" | sed 's/^/  /' || echo "  -> Clean."
        fi

        if [ -n "$_NS_SB_ROOT" ] && [ -d "$_NS_SB_ROOT/var/stylebooks/log" ]; then
            echo -e "\n\e[1;36m[5. Linked Sibling StyleBooks Errors (.stylebooks)]:\e[0m"
            local sb_hits
            sb_hits=$(find "$_NS_SB_ROOT/var/stylebooks/log" -maxdepth 1 -type f -exec zgrep -HinE "ERROR|FATAL|Exception|Traceback|fail" {} + 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|"errorcode":[[:space:]]*0' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 15)
            [ -n "$sb_hits" ] && echo "$sb_hits" | sed 's/^/  /' || echo "  -> Clean."
        fi
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 7. SECURITY ADVISORY / CVE FALSE-POSITIVE CHECKER (mpscve)
# --------------------------------------------------------------------
mpscve() {
    case "$1" in
        -h|--help)
            echo "Usage: mpscve [CVE_ID | ADC_IP]"
            echo ""
            echo "What it does:"
            echo "  Audits NetScaler Console Security Advisory / CVE scans AND checks for"
            echo "  stale-inventory false positives (where an ADC was upgraded, but Console"
            echo "  still flags an old CVE because inventory or telemetry sync is broken):"
            echo "    1. Runs 'show --adm cve' safely (if on Console & show is installed)."
            echo "    2. Scans cve_version_check.log*, cve_upgrade*.log*, mps_inventory.log*,"
            echo "       mps_service.log*, and mps_cloudagent.log* for CVE hits."
            echo "    3. Shows the last successful inventory sync & telemetry verdict to"
            echo "       verify whether CVE data is fresh or stale."
            echo ""
            echo "Examples:"
            echo "  mpscve                   -> Full CVE advisory & inventory-freshness audit"
            echo "  mpscve CVE-2025-6543     -> Filter all CVE logs for a specific advisory"
            echo "  mpscve 10.10.1.10        -> Check CVE findings & sync status for one ADC IP"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot filter="${1:-}"
    mroot=$(_ns_mps_root)
    local logdir="$mroot/var/mps/log"

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  SECURITY ADVISORY / CVE & STALE-INVENTORY AUDIT ${filter:+[Filter: $filter]} \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        # 1. show --adm cve (Console only, SyntaxWarning suppressed, rename-guarded)
        if [ "$_NS_TYPE" = "ADM" ] && _have show; then
            echo -e "\n\e[1;36m[1. Server 'show --adm cve' Output]:\e[0m"
            local cve_show
            cve_show=$(cd "$_NS_ROOT" && PYTHONWARNINGS="ignore::SyntaxWarning" show --adm cve 2>&1)
            if echo "$cve_show" | grep -qi "Pattern not found"; then
                echo "  -> Skipped ('show --adm' does not recognize renamed folder; using native log checks below)."
            elif [ -n "$cve_show" ]; then
                echo "$cve_show" | grep -i -- "${filter:-.}" | head -n 40 | sed 's/^/  /'
            else
                echo "  -> No output returned."
            fi
        fi

        # 2. CVE Version Check & Upgrade Logs (newest logs, skip routine [INFO] no upgrade required spam)
        echo -e "\n\e[1;36m[2. CVE Advisory Logs (newest cve_version_check*, cve_upgrade*)]:\e[0m"
        local cve_files=() cvf
        while IFS= read -r cvf; do [ -n "$cvf" ] && cve_files+=("$cvf"); done < <(_ns_collect_logs "$logdir" 2 "cve_version_check.log*" "cve_upgrade*.log*")
        local cve_hits="" cve_latest=""
        if [ ${#cve_files[@]} -gt 0 ]; then
            cve_latest=$(LC_ALL=C zgrep -HinE "version|upgrade" "${cve_files[@]}" 2>/dev/null | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | tail -n 1)
            [ -n "$cve_latest" ] && echo "  [Latest Check] $cve_latest"
            cve_hits=$(LC_ALL=C zgrep -HinE "CVE-|vulnerable|affected|error|fail|exception" "${cve_files[@]}" 2>/dev/null | LC_ALL=C grep -viE 'no upgrade required|\[Debug\]' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 25)
        fi
        [ -n "$cve_hits" ] && echo "$cve_hits" | sed 's/^/  /' || echo "  -> No CVE alerts/errors matched in recent cve_* logs."

        # 3. Secondary CVE mentions in inventory / service / cloudagent logs (exclude 200 OK [Debug] UI fetches)
        echo -e "\n\e[1;36m[3. CVE Mentions in Inventory / Service / Agent Logs]:\e[0m"
        local sec_files=() scf
        while IFS= read -r scf; do [ -n "$scf" ] && sec_files+=("$scf"); done < <(_ns_collect_logs "$logdir" 2 "mps_inventory.log" "mps_service.log" "mps_cloudagent.log")
        local sec_hits=""
        if [ ${#sec_files[@]} -gt 0 ]; then
            sec_hits=$(LC_ALL=C zgrep -HinE "CVE-[0-9]{4}-[0-9]+|security.?advisory" "${sec_files[@]}" 2>/dev/null | LC_ALL=C grep -viE '\[Debug\]|200[[:space:]]*OK' | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
        fi
        [ -n "$sec_hits" ] && echo "$sec_hits" | sed 's/^/  /' || echo "  -> None found."

        # 4. Stale-Inventory False-Positive Check (extract exact CSV columns by header name, never exposing passwords)
        echo -e "\n\e[1;36m[4. Stale-Inventory False-Positive Verification]:\e[0m"
        local tv
        tv=$(_ns_telemetry_verdict "$mroot")
        echo "  Telemetry Status  : ${tv%%|*} (${tv#*|})"
        local dev_csv=""
        [ -s "$mroot/var/mps/mpsdb/ns.csv" ] && dev_csv="$mroot/var/mps/mpsdb/ns.csv"
        [ -z "$dev_csv" ] && [ -s "$mroot/var/mps/mpsdb/managed_device.csv" ] && dev_csv="$mroot/var/mps/mpsdb/managed_device.csv"
        if [ -n "$dev_csv" ]; then
            echo "  Polled ADC Builds ($(basename "$dev_csv")):"
            awk -F',' -v flt="$filter" '
                NR==1 {
                    for (i = 1; i <= NF; i++) {
                        h = $i; gsub(/\r|"/, "", h); lh = tolower(h)
                        if (lh == "ip_address" || lh == "ip" || lh == "nsip") c_ip = i
                        else if (lh == "hostname" || lh == "display_name") c_hn = i
                        else if (lh == "version" || lh == "ver") c_ver = i
                        else if (lh == "instance_state" || lh == "status") c_st = i
                    }
                    printf "    %-16s | %-24s | %-28s | %s\n", "IP_ADDRESS", "HOSTNAME", "VERSION", "STATE"
                    next
                }
                {
                    if (flt != "" && index(tolower($0), tolower(flt)) == 0) next
                    ip = (c_ip ? $(c_ip) : "N/A"); gsub(/\r|"/, "", ip)
                    hn = (c_hn ? $(c_hn) : "N/A"); gsub(/\r|"/, "", hn)
                    vr = (c_ver ? $(c_ver) : "N/A"); gsub(/\r|"/, "", vr)
                    st = (c_st ? $(c_st) : "N/A"); gsub(/\r|"/, "", st)
                    printf "    %-16s | %-24s | %-28s | %s\n", ip, substr(hn, 1, 24), substr(vr, 1, 28), st
                    if (++shown >= 15) exit
                }
            ' "$dev_csv" 2>/dev/null
        fi
        local inv_sfiles=() isf
        while IFS= read -r isf; do [ -n "$isf" ] && inv_sfiles+=("$isf"); done < <(_ns_collect_logs "$logdir" 2 "mps_inventory.log")
        local last_inv=""
        if [ ${#inv_sfiles[@]} -gt 0 ]; then
            last_inv=$(LC_ALL=C zgrep -HinE "inventory.*(completed|success)|poll.*success" "${inv_sfiles[@]}" 2>/dev/null | LC_ALL=C grep -i -- "${filter:-.}" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | tail -n 5)
        fi
        if [ -n "$last_inv" ]; then
            echo "  Last Successful Inventory Sync:"
            echo "$last_inv" | sed 's/^/    /'
        else
            echo "  Last Successful Inventory Sync: Not found (if ADC was upgraded recently, check 'mpsinv' & 'nsmatch' for stale-inventory false positives!)."
        fi
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 8. UNIFIED MPS LOG HUNTER (mpslg)
# --------------------------------------------------------------------
mpslg() {
    case "$1" in
        -h|--help|"")
            echo "Usage: mpslg <pattern>"
            echo ""
            echo "What it does:"
            echo "  Searches across ALL Console/Agent/SDX-SVM logs (var/mps/log, var/sdc/log,"
            echo "  var/ulflog, linked .provisioning & .stylebooks logs, and SDX Dom0 var/log)."
            echo "  Safely handles patterns starting with '-' via '--' and reads .gz in RAM."
            echo ""
            echo "Examples:"
            echo "  mpslg 10.10.1.10        -> Find every mention of an ADC IP across MPS logs"
            echo "  mpslg 'errorcode: 2138' -> Hunt specific NITRO/CloudAgent error codes"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local mroot
    mroot=$(_ns_mps_root)
    local dirs=()
    [ -d "$mroot/var/mps/log" ] && dirs+=("$mroot/var/mps/log")
    [ -d "$mroot/var/sdc/log" ] && dirs+=("$mroot/var/sdc/log")
    [ -d "$mroot/var/ulflog" ]  && dirs+=("$mroot/var/ulflog")
    [ -n "$_NS_PROV_ROOT" ] && [ -d "$_NS_PROV_ROOT/var/provisioning/log" ] && dirs+=("$_NS_PROV_ROOT/var/provisioning/log")
    [ -n "$_NS_SB_ROOT" ]   && [ -d "$_NS_SB_ROOT/var/stylebooks/log" ]     && dirs+=("$_NS_SB_ROOT/var/stylebooks/log")
    [ -n "$_NS_DOM0_ROOT" ] && [ -d "$_NS_DOM0_ROOT/var/log" ]              && dirs+=("$_NS_DOM0_ROOT/var/log")

    if [ ${#dirs[@]} -eq 0 ]; then
        echo " -> No MPS/SDC/Dom0 log directories found under $mroot."
        return 1
    fi

    find "${dirs[@]}" -maxdepth 2 -type f -exec zgrep -HinE -- "$1" {} + 2>/dev/null | _nspage
}

# --------------------------------------------------------------------
# 9. CROSS-BUNDLE CORRELATOR (nsmatch [IP|CVE] [-s])
# --------------------------------------------------------------------
nsmatch() {
    local save_mode=0
    local filter=""
    local arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help)
                echo "Usage: nsmatch [IP_or_CVE] [-s|--save]"
                echo ""
                echo "What it does:"
                echo "  Correlates ALL extracted bundles in the current case folder side by side:"
                echo "    1. Clock & Timezone Alignment Table (spots clock skew between ADC, Console & Agent)."
                echo "    2. ADC Actual Firmware Build vs. Console Polled Build Check (proves stale inventory)."
                echo "    3. Two-Way Log Correlation:"
                echo "       - ADC side : var/log/nitro.log* (Remote_ip, ADM_User, errorcode, ERROR)"
                echo "                    + var/log/admautoreg.log* / ns.log* (matching filter/Console IP)"
                echo "       - MPS side : mps_inventory.log*, mps_event.log*, mps_cloudagent.log*,"
                echo "                    mps_service.log*, cve_version_check.log* (matching filter/ADC IPs)"
                echo ""
                echo "Options:"
                echo "  [IP_or_CVE]   Optional target ADC IP, Console IP, or CVE ID to correlate."
                echo "                (If omitted, auto-extracts ADC NSIPs from discovered ADC bundles.)"
                echo "  -s, --save    Save plain-text report to <CASE_NUM>_triage/00_cross_bundle_match.txt"
                echo ""
                echo "Examples:"
                echo "  nsmatch                   -> Auto-correlate all bundles in the case folder"
                echo "  nsmatch 10.10.1.10        -> Correlate ADC 10.10.1.10 across nitro.log & MPS logs"
                echo "  nsmatch CVE-2025-9999 -s  -> Correlate a CVE & save 00_cross_bundle_match.txt"
                return 0
                ;;
            -s|--save) save_mode=1 ;;
            *)         [ -z "$filter" ] && filter="$arg" ;;
        esac
    done

    # Determine case root (works from case root OR from inside any bundle)
    local case_root="$PWD"
    local cur="$PWD"
    while [ -n "$cur" ] && [ "$cur" != "/" ]; do
        local seg="${cur##*/}"
        if [[ "$seg" =~ ^[0-9]{6,12}$ ]]; then
            case_root="$cur"
            break
        fi
        cur=$(dirname "$cur")
    done
    # If inside a bundle without a numeric case folder, step up one level from bundle root
    if [ "$case_root" = "$PWD" ] && [ -n "$(_ns_detect_type "$PWD")" ]; then
        case_root=$(dirname "$PWD")
    fi

    local btypes=() bpaths=()
    local bt bp
    while IFS='|' read -r bt bp; do
        [ -z "$bp" ] && continue
        btypes+=("$bt")
        bpaths+=("$bp")
    done < <(_ns_discover_bundles "$case_root")

    if [ ${#bpaths[@]} -lt 2 ]; then
        echo " -> nsmatch requires at least 2 extracted bundles under $case_root (found ${#bpaths[@]})."
        return 1
    fi

    # Resolve case_num for -s save path
    local cnum="${case_root##*/}"
    local out_base="$case_root/${cnum}_triage"
    local out_file="$out_base/00_cross_bundle_match.txt"

    _nsmatch_render() {
        # Helper: collect active + newest max_rot files per base, ordered oldest->newest so tail shows newest events
        _nsm_collect_logs() {
            local ldir="$1" max_r="$2"
            shift 2
            local b f seen="|"
            for b in "$@"; do
                local batch=()
                while IFS= read -r f; do [ -n "$f" ] && batch+=("$f"); done < <(_ns_list_rotated_logs "$ldir" "$b" "$max_r")
                local bi=$(( ${#batch[@]} - 1 ))
                while [ "$bi" -ge 0 ]; do
                    f="${batch[$bi]}"
                    case "$seen" in *"|$f|"*) ;; *) seen="${seen}${f}|"; printf '%s\n' "$f" ;; esac
                    bi=$((bi - 1))
                done
            done
        }

        # Pre-classify bundles to detect pairing type (ADC+Console/Agent vs HA Pair vs Same-Node Snapshots)
        local i adc_ips=() adc_builds=() adm_roots=() agt_roots=() adc_roots=() sdx_roots=()
        for i in "${!bpaths[@]}"; do
            local t="${btypes[$i]}" p="${bpaths[$i]}"
            local bn
            bn=$(basename "$p")
            if [ "$t" = "ADC" ] || [ "$t" = "BLX" ]; then
                adc_roots+=("$p")
                local aip="" aver=""
                local aconf="$p/nsconfig/ns.conf"
                if [ -r "$aconf" ]; then
                    aip=$(awk '/^set ns config / { for(k=1;k<=NF;k++) if($k=="-IPAddress") { print $(k+1); exit } }' "$aconf" 2>/dev/null)
                    aver=$(head -n 3 "$aconf" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r' | xargs)
                fi
                [ -z "$aip" ] && aip=$(echo "$bn" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1)
                [ -n "$aip" ] && adc_ips+=("$aip")
                adc_builds+=("${aip:-unknown}|${aver:-Version N/A}|$bn")
            elif [ "$t" = "ADM" ]; then
                adm_roots+=("$p")
            elif [ "$t" = "ADM_AGENT" ]; then
                agt_roots+=("$p")
            elif [ "$t" = "SDX" ]; then
                sdx_roots+=("$p")
            fi
        done

        local mps_cnt=$(( ${#adm_roots[@]} + ${#agt_roots[@]} ))
        local adc_cnt=${#adc_roots[@]}
        local uniq_ip_cnt=0 first_ip=""
        if [ ${#adc_ips[@]} -gt 0 ]; then
            uniq_ip_cnt=$(printf '%s\n' "${adc_ips[@]}" | sort -u | wc -l | tr -d ' ')
            first_ip=$(printf '%s\n' "${adc_ips[@]}" | sort -u | head -n 1)
        fi

        local pair_label="Multi-Bundle (${#bpaths[@]} nodes)"
        if [ "$adc_cnt" -gt 0 ] && [ "$mps_cnt" -gt 0 ]; then
            pair_label="ADC + Console/Agent ($adc_cnt ADC/BLX, ${#adm_roots[@]} Console, ${#agt_roots[@]} Agent)"
        elif [ "$adc_cnt" -ge 2 ] && [ "$mps_cnt" -eq 0 ] && [ ${#sdx_roots[@]} -eq 0 ]; then
            if [ "$uniq_ip_cnt" -eq 1 ]; then
                pair_label="Same-Node Snapshots (Before/After -- NSIP: $first_ip)"
            elif [ "$uniq_ip_cnt" -ge 2 ]; then
                pair_label="HA Pair / Multi-ADC ($uniq_ip_cnt distinct NSIPs)"
            fi
        elif [ "$adc_cnt" -eq 0 ] && [ "$mps_cnt" -gt 0 ]; then
            pair_label="Console / Agent Multi-Bundle (${#adm_roots[@]} Console, ${#agt_roots[@]} Agent)"
        fi

        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  CROSS-BUNDLE CORRELATION REPORT (${#bpaths[@]} BUNDLES) ${filter:+| Filter: $filter}\e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        echo "  Case Root    : $case_root"
        echo "  Pairing      : $pair_label"
        echo "  Generated At : $(date '+%Y-%m-%d %H:%M:%S %Z')"

        # --- 1. Clock & Timezone Alignment ---
        echo -e "\n\e[1;36m[1. Clock & Timezone Alignment Across All Bundles]:\e[0m"
        echo "  ------------------------------------------------------------------------------"
        for i in "${!bpaths[@]}"; do
            local t="${btypes[$i]}"
            local p="${bpaths[$i]}"
            local bn
            bn=$(basename "$p")
            local search_p="$p"
            if [ "$t" = "SDX" ]; then
                local sv
                sv=$(find "$p" -maxdepth 2 -type d -name "Management_Service_*" 2>/dev/null | head -n 1)
                [ -n "$sv" ] && search_p="$sv"
            fi
            local tz
            tz=$(_ns_get_tz "$search_p")
            printf "  [%-9s] %-42s\n              TZ: %s\n" "$t" "$bn" "$tz"
        done

        # --- 2. Firmware / Build Comparison ---
        if [ "$mps_cnt" -gt 0 ]; then
            echo -e "\n\e[1;36m[2. ADC Actual Build vs. Console Polled Inventory Check]:\e[0m"
        else
            echo -e "\n\e[1;36m[2. ADC Firmware Build Comparison]:\e[0m"
        fi
        echo "  ------------------------------------------------------------------------------"
        if [ ${#adc_builds[@]} -eq 0 ]; then
            echo "  -> No ADC/BLX bundles found in this case."
        else
            local rec_b aip aver abn
            for rec_b in "${adc_builds[@]}"; do
                IFS='|' read -r aip aver abn <<< "$rec_b"
                echo "  [ADC Actual]  IP: $aip | Build: $aver ($abn)"
                if [ ${#adm_roots[@]} -gt 0 ] && [ "$aip" != "unknown" ]; then
                    local mr
                    for mr in "${adm_roots[@]}"; do
                        local found_csv=0 csvf
                        for csvf in "$mr/var/mps/mpsdb/ns.csv" "$mr/var/mps/mpsdb/managed_device.csv"; do
                            if [ -s "$csvf" ]; then
                                local mline
                                mline=$(awk -F',' -v ip="$aip" '
                                    NR==1 {
                                        for (i = 1; i <= NF; i++) {
                                            h = $i; gsub(/\r|"/, "", h); lh = tolower(h)
                                            if (lh == "ip_address" || lh == "ip" || lh == "nsip") c_ip = i
                                            else if (lh == "hostname" || lh == "display_name") c_hn = i
                                            else if (lh == "version" || lh == "ver") c_ver = i
                                            else if (lh == "instance_state" || lh == "status") c_st = i
                                        }
                                        next
                                    }
                                    index($0, ip) > 0 {
                                        v_ip = (c_ip ? $(c_ip) : ip); gsub(/\r|"/, "", v_ip)
                                        v_hn = (c_hn ? $(c_hn) : "N/A"); gsub(/\r|"/, "", v_hn)
                                        v_vr = (c_ver ? $(c_ver) : "N/A"); gsub(/\r|"/, "", v_vr)
                                        v_st = (c_st ? $(c_st) : "N/A"); gsub(/\r|"/, "", v_st)
                                        printf "IP=%s | Host=%s | Build=%s | State=%s\n", v_ip, v_hn, v_vr, v_st
                                        if (++n >= 2) exit
                                    }
                                ' "$csvf" 2>/dev/null)
                                if [ -n "$mline" ]; then
                                    found_csv=1
                                    echo "  [ADM Polled]  ($(basename "$mr")/$(basename "$csvf")):"
                                    echo "$mline" | sed 's/^/                /'
                                fi
                            fi
                        done
                        [ "$found_csv" -eq 0 ] && echo "  [ADM Polled]  IP $aip NOT found in $(basename "$mr")/var/mps/mpsdb/{ns,managed_device}.csv"
                    done
                fi
            done

            # Auto-highlight firmware jump on Same-Node Snapshots (same NSIP, differing builds)
            if [ "$adc_cnt" -ge 2 ]; then
                local fw_jumps
                fw_jumps=$(printf '%s\n' "${adc_builds[@]}" | awk -F'|' '
                    {
                        ip = $1; ver = $2
                        if (ip == "unknown" || ver == "Version N/A") next
                        if (!(ip in first_v)) {
                            first_v[ip] = ver
                            seq[ip] = ver
                        } else if (last_v[ip] != ver) {
                            seq[ip] = seq[ip] " -> " ver
                            changed[ip] = 1
                        }
                        last_v[ip] = ver
                    }
                    END {
                        for (ip in changed) {
                            printf "  [FIRMWARE JUMP] NSIP %s: %s\n", ip, seq[ip]
                        }
                    }
                ')
                if [ -n "$fw_jumps" ]; then
                    echo -e "\e[33m$fw_jumps\e[0m"
                fi
            fi
        fi

        # Build effective correlation pattern for MPS side
        local corr_pat="$filter"
        if [ -z "$corr_pat" ] && [ ${#adc_ips[@]} -gt 0 ]; then
            corr_pat=$(printf '%s\n' "${adc_ips[@]}" | sort -u | tr '\n' '|' | sed 's/|$//')
        fi

        # --- 3. Log Correlation (Newest-First Rotated Walk + API Poll Summary + Strict Error Filter) ---
        if [ -n "$filter" ]; then
            echo -e "\n\e[1;36m[3. Cross-Bundle Log Correlation (Filter: $filter)]:\e[0m"
        elif [ "$mps_cnt" -gt 0 ]; then
            echo -e "\n\e[1;36m[3. Two-Way Log Correlation (ADC Errors & Pollers <-> MPS Pattern: ${corr_pat:-ERROR/FAIL})]:\e[0m"
        else
            echo -e "\n\e[1;36m[3. ADC Console/API Poll Summary & Recent NITRO / AutoReg Errors]:\e[0m"
        fi
        echo "  ------------------------------------------------------------------------------"

        if [ "$adc_cnt" -gt 0 ]; then
            echo "  --- [ADC Side: newest nitro.log* & admautoreg.log*] ---"
            local adc_any=0 ap
            for ap in "${adc_roots[@]}"; do
                local bn
                bn=$(basename "$ap")
                _ns_spin_start "nsmatch: scanning ADC $bn (nitro.log* & admautoreg.log*)"
                local nitro_files=() adc_err_files=() f
                while IFS= read -r f; do [ -n "$f" ] && nitro_files+=("$f"); done < <(_nsm_collect_logs "$ap/var/log" 3 "nitro.log")
                if [ -n "$filter" ]; then
                    while IFS= read -r f; do [ -n "$f" ] && adc_err_files+=("$f"); done < <(_nsm_collect_logs "$ap/var/log" 3 "nitro.log" "admautoreg.log" "ns.log")
                else
                    while IFS= read -r f; do [ -n "$f" ] && adc_err_files+=("$f"); done < <(_nsm_collect_logs "$ap/var/log" 3 "nitro.log" "admautoreg.log")
                fi

                # 1-line Console/API Poll Summary per ADC (from newest nitro.log* chronological stream)
                local poll_sum=""
                if [ ${#nitro_files[@]} -gt 0 ]; then
                    poll_sum=$(LC_ALL=C zcat -f "${nitro_files[@]}" 2>/dev/null | LC_ALL=C awk '
                        /Status "Success"/ {
                            ts = $1 " " $2 " " $3
                            adm = ""; usr = ""; rip = ""
                            for (i = 1; i < NF; i++) {
                                if ($i == "ADM_User") adm = $(i + 1)
                                else if ($i == "User") usr = $(i + 1)
                                else if ($i == "Remote_ip") rip = $(i + 1)
                            }
                            if (rip == "") rip = "unknown"
                            if (adm != "" && adm != "NONE") {
                                key = adm " @ " rip
                                has_real = 1
                                real_ok[key] = ts
                                real_cnt[key]++
                            } else if (usr != "") {
                                key = usr " @ " rip " (direct)"
                                dir_ok[key] = ts
                                dir_cnt[key]++
                            }
                        }
                        END {
                            n = 0
                            if (has_real) {
                                for (k in real_ok) {
                                    printf "    [API Poller] %s | Last OK: %s (%d OK)\n", k, real_ok[k], real_cnt[k]
                                    if (++n >= 4) break
                                }
                            } else {
                                for (k in dir_ok) {
                                    printf "    [API Poller] %s | Last OK: %s (%d OK)\n", k, dir_ok[k], dir_cnt[k]
                                    if (++n >= 4) break
                                }
                            }
                        }
                    ')
                fi

                local ahits=""
                if [ ${#adc_err_files[@]} -gt 0 ]; then
                    if [ -n "$filter" ]; then
                        ahits=$(LC_ALL=C zgrep -HinE -- "$filter" "${adc_err_files[@]}" 2>/dev/null | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | tail -n 15)
                    else
                        ahits=$(LC_ALL=C zgrep -HinE '"severity":[[:space:]]*"ERROR"|"errorcode":|fail|error' "${adc_err_files[@]}" 2>/dev/null | LC_ALL=C grep -v 'Status "Success"' | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | tail -n 15)
                    fi
                fi

                _ns_spin_stop
                if [ -n "$poll_sum" ] || [ -n "$ahits" ]; then
                    adc_any=1
                    echo "  [$bn]:"
                    [ -n "$poll_sum" ] && echo "$poll_sum"
                    if [ -n "$ahits" ]; then
                        echo "$ahits" | sed 's/^/    /'
                    else
                        echo "    -> No NITRO/AutoReg error entries in recent logs."
                    fi
                fi
            done
            [ "$adc_any" -eq 0 ] && echo "    -> No matching ADC nitro/autoreg log entries."
        fi

        if [ "$mps_cnt" -gt 0 ]; then
            echo -e "\n  --- [Console & Agent Side: newest mps_inventory / mps_cloudagent / cve_version_check] ---"
            local mps_any=0 mp
            for mp in "${adm_roots[@]}" "${agt_roots[@]}"; do
                _ns_spin_start "nsmatch: scanning MPS $(basename "$mp") logs"
                local mfiles=() mf
                if [ -n "$corr_pat" ]; then
                    while IFS= read -r mf; do [ -n "$mf" ] && mfiles+=("$mf"); done < <(_nsm_collect_logs "$mp/var/mps/log" 3 "mps_inventory.log" "mps_event.log" "mps_cloudagent.log" "mps_service.log" "cve_version_check.log" "nstelemetry.log")
                else
                    while IFS= read -r mf; do [ -n "$mf" ] && mfiles+=("$mf"); done < <(_nsm_collect_logs "$mp/var/mps/log" 3 "mps_inventory.log" "mps_cloudagent.log" "cve_version_check.log")
                fi

                local mhits=""
                if [ ${#mfiles[@]} -gt 0 ]; then
                    local nsm_noise='\[Debug\]|NITRORESP.*"errorcode":[[:space:]]*0|"severity":[[:space:]]*"NONE"|event_failureobj|client_error_count|isSSLError[[:space:]]*:[[:space:]]*false|error_code:[[:space:]]*0'
                    if [ -n "$corr_pat" ]; then
                        mhits=$(LC_ALL=C zgrep -HinE -- "$corr_pat" "${mfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE "$nsm_noise" | LC_ALL=C grep -iE "error|fail|warn|cve|(^|[^0-9])(401|403|407)([^0-9]|$)|timeout|retry|errorcode|AgentMsgRouter" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
                    else
                        mhits=$(LC_ALL=C zgrep -HinE "ERROR|FATAL|errorcode:|CVE-" "${mfiles[@]}" 2>/dev/null | LC_ALL=C grep -viE "$nsm_noise" | LC_ALL=C sed -E 's|^/.*/([^/]+:[0-9]+:)|\1|' | cut -c1-350 | tail -n 20)
                    fi
                fi
                _ns_spin_stop
                if [ -n "$mhits" ]; then
                    mps_any=1
                    echo "  [$(basename "$mp")]:"
                    echo "$mhits" | sed 's/^/    /'
                fi
            done
            [ "$mps_any" -eq 0 ] && echo "    -> No matching Console/Agent log entries."
        fi
        echo ""
        unset -f _nsm_collect_logs
    }

    if [ "$save_mode" -eq 1 ]; then
        mkdir -p "$out_base" 2>/dev/null || { echo "[ERROR] Could not create $out_base"; return 1; }
        local tmp_m
        tmp_m=$(mktemp "/tmp/ns_match.XXXXXX")
        _nsmatch_render > "$tmp_m"
        _ns_strip_ansi < "$tmp_m" > "$out_file"
        rm -f "$tmp_m"
        echo -e "\e[32m[OK] Cross-bundle correlation saved to: $out_file\e[0m"
    else
        _nsmatch_render | _nspage
    fi
    unset -f _nsmatch_render
}
