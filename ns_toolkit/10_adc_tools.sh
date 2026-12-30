# ====================================================================
# 10_adc_tools.sh - 5-WAY SYSINFO, TOPOLOGY, LAS, NSDIFF, CERTS, LOGS & PCAP
# ====================================================================
# Install as: ~/.ns_toolkit/10_adc_tools.sh
# Requires  : 00_core.sh loaded first (handled automatically by load_toolkit.sh)

# Internal helper: extract a single command block cleanly from showcmds.txt (stops at next exec:/prompt/Done)
_ns_showcmd_section() {
    local file="$1"
    local cmd="$2"
    [ -r "$file" ] || return 1
    awk -v target="$cmd" '
        BEGIN { tl = tolower(target); in_sec = 0 }
        {
            line = $0
            gsub(/\r/, "", line)
            low = tolower(line)
            if (!in_sec) {
                s = low
                sub(/^[ \t]*(>|exec:[ \t]*)[ \t]*/, "", s)
                sub(/[ \t]+$/, "", s)
                if (s == tl) { in_sec = 1; next }
            } else {
                if (line ~ /^exec:/ || line ~ /^>/ || line ~ /^[ \t]*Done[ \t]*$/) { exit }
                print line
            }
        }
    ' "$file" 2>/dev/null
}

# Internal helper: portable version sort (falls back to plain sort on older FreeBSD)
_ns_sort_v() {
    sort -V 2>/dev/null || sort
}

# Internal helper: dynamic pipe-table formatter (FreeBSD One True Awk safe)
# Usage: _ns_align_pipe ["COL1|COL2|..."]  (reads tab-delimited rows on stdin)
_ns_align_pipe() {
    local hdr="${1:-}"
    awk -F'\t' -v hdr="$hdr" '
        function dashes(n,    s, i) {
            s = ""; for (i = 0; i < n; i++) s = s "-"
            return s
        }
        BEGIN {
            ncols = 0; nrows = 0
            if (hdr != "") {
                ncols = split(hdr, h, "|")
                for (c = 1; c <= ncols; c++) w[c] = length(h[c])
            }
        }
        NF > 0 {
            nrows++
            if (NF > ncols) ncols = NF
            for (c = 1; c <= NF; c++) {
                cell[nrows, c] = $c
                if (length($c) > w[c]) w[c] = length($c)
            }
        }
        END {
            if (nrows == 0) exit 0
            if (hdr != "") {
                printf "  "
                for (c = 1; c <= ncols; c++) {
                    if (c < ncols) { f = sprintf("%%-%ds | ", w[c]); printf f, h[c] }
                    else printf "%s\n", h[c]
                }
                tot = (ncols - 1) * 3
                for (c = 1; c <= ncols; c++) tot += w[c]
                printf "  %s\n", dashes(tot)
            }
            for (r = 1; r <= nrows; r++) {
                printf "  "
                for (c = 1; c <= ncols; c++) {
                    if (c < ncols) { f = sprintf("%%-%ds | ", w[c]); printf f, cell[r, c] }
                    else printf "%s\n", cell[r, c]
                }
            }
        }
    '
}

# Internal helper: strict core/crash dump filter for directory_listing.txt (excludes newnslog/pitboss_policy/support.tgz)
_ns_filter_core_listing() {
    awk '
        /bounds|^total/ { next }
        /(newnslog|newproflog|support\.tgz|collector_|pitboss_policy|directory_listing\.txt|\.(out|txt|log|conf|sh|py|gdb)([ \t]|$))/ { next }
        /(^|[ \t\/])(NSPPE-[0-9]+|vmcore(\.[0-9]+)?|core\.[0-9]+|(ns[a-z0-9_]+|pitboss|sshd|httpd|snmpd|aslearn|iked|ntpd|zebra|bgpd|ospfd|monit)-[0-9]+|[^ \t\/]+\.core(\.gz)?)([ \t.-]|$)/ { print }
    '
}

# --------------------------------------------------------------------
# 1. 5-WAY SYSTEM INFORMATION DASHBOARD (sysinfo)
# --------------------------------------------------------------------
sysinfo() {
    case "$1" in
        -h|--help)
            echo "Usage: sysinfo"
            echo ""
            echo "What it does:"
            echo "  Prints an auto-adapted System Information Dashboard for all 5 bundle types:"
            echo "    - ADC (VPX / VPX-on-SDX / MPX): Platform, Firmware, Serial, Host ID, HA State,"
            echo "      Admin Partitions, Clock/TZ, Kernel, Uptime, CPU & RAM (with showcmds fallback)."
            echo "    - BLX (Linux) : OS Pretty Name, BLX mode, Worker processes, Hugepage & Linux RAM."
            echo "    - SDX         : SVM Firmware, XenServer version/BIOS/reachability (xen.csv),"
            echo "      Dom0 sdx-inventory, SR-IOV VF counts (show_summary.txt), CPU & RAM."
            echo "    - Console(ADM): Console version, deployment_info.json mode, HA state, fleet-size"
            echo "      badge (managed_device/ns/mps_agent CSV counts), linked siblings, CPU & RAM."
            echo "    - Agent       : Agent & telemetry version, Cloud Console URL, Clock/TZ, CPU & RAM."
            echo ""
            echo "Example:"
            echo "  sysinfo        -> Quick hardware, build, HA, and timezone check inside any bundle."
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local search_root="$_NS_ROOT"
    [ "$_NS_TYPE" = "SDX" ] && [ -n "$_NS_SVM_ROOT" ] && search_root="$_NS_SVM_ROOT"

    local ADM_VER AGENT_VER UNAME HW_TYPE PLATFORM SERIAL_NUM HOST_ID ADC_VER
    ADM_VER=$(find "$search_root" -maxdepth 3 -path "*/mps/version.conf" 2>/dev/null | head -n 1)
    AGENT_VER=$(find "$search_root" -maxdepth 4 -path "*/var/mps/nstelemetry/version.conf" 2>/dev/null | head -n 1)
    UNAME=$(find "$search_root" -maxdepth 3 -name "uname-a.out" 2>/dev/null | head -n 1)
    HW_TYPE="$_NS_TYPE"
    PLATFORM="Unknown Platform"
    SERIAL_NUM=""
    HOST_ID=""
    ADC_VER=""

    if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ] || [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ] || [ "$_NS_TYPE" = "NSCONF" ]; then
        local DMI
        DMI=$(find "$_NS_ROOT" -maxdepth 3 -name "dmidecode.out" 2>/dev/null | head -n 1)

        if [ "$_NS_TYPE" = "BLX" ]; then
            HW_TYPE="BLX"
            PLATFORM="Linux BareMetal"
            local OS_REL
            OS_REL=$(find "$_NS_ROOT" -maxdepth 3 -name "os-release.out" 2>/dev/null | head -n 1)
            if [ -n "$OS_REL" ]; then
                local PNAME
                PNAME=$(grep "^PRETTY_NAME=" "$OS_REL" 2>/dev/null | head -n 1 | cut -d '=' -f 2- | tr -d '"\r')
                [ -n "$PNAME" ] && PLATFORM="BLX on $PNAME"
            fi
            if [ -f "$_NS_ROOT/root/.blx/blx-mode" ]; then
                local bmode
                bmode=$(head -n 1 "$_NS_ROOT/root/.blx/blx-mode" 2>/dev/null | tr -d '\r' | xargs)
                [ -n "$bmode" ] && PLATFORM="$PLATFORM [Mode: $bmode]"
            fi
        else
            # Detect VPX-on-SDX or MPX hardware fingerprints first
            local is_vpx_sdx=0 is_mpx_hw=0
            if [ -f "$_NS_ROOT/shell/xenstore_info.out" ] || _ns_has_glob "$_NS_ROOT/etc/dh895xccvf_ns_dev*.conf"; then
                is_vpx_sdx=1
            fi
            if [ -f "$_NS_ROOT/shell/ipmitool_bmc_info.out" ] || [ -f "$_NS_ROOT/etc/dh895xcc_ns_dev0.conf" ]; then
                is_mpx_hw=1
            fi

            if [ -n "$DMI" ]; then
                local PROD_NAME MANUF
                PROD_NAME=$(grep -iA 4 "System Information" "$DMI" 2>/dev/null | grep -i "Product Name:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
                MANUF=$(grep -iA 4 "System Information" "$DMI" 2>/dev/null | grep -i "Manufacturer:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)

                if [ "$is_vpx_sdx" -eq 1 ]; then
                    HW_TYPE="VPX-on-SDX"
                elif [ "$is_mpx_hw" -eq 1 ] || echo "$PROD_NAME" | grep -qi "MPX"; then
                    HW_TYPE="MPX"
                elif echo "$PROD_NAME$MANUF" | grep -qiE "Amazon|Microsoft|VMware|Virtual|HVM|KVM|Xen|Nutanix|AHV"; then
                    HW_TYPE="VPX"
                elif echo "$PROD_NAME" | grep -qi "SDX"; then
                    HW_TYPE="SDX"
                elif [ -n "$PROD_NAME" ]; then
                    HW_TYPE="ADC Hardware"
                fi

                [ -n "$PROD_NAME" ] && PLATFORM="$PROD_NAME"
                [ -n "$MANUF" ] && PLATFORM="$PLATFORM ($MANUF)"
                SERIAL_NUM=$(grep -i "Serial Number" "$DMI" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
            elif [ -n "$_NS_SHOWCMDS" ]; then
                # Fallback when dmidecode.out is absent
                local SHW
                SHW=$(grep -iA 12 "show hardware" "$_NS_SHOWCMDS" 2>/dev/null)
                local SHW_PLAT SHW_SER SHW_HID
                SHW_PLAT=$(echo "$SHW" | grep -iE "^[[:space:]]*Platform:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
                SHW_SER=$(echo "$SHW" | grep -iE "^[[:space:]]*Serial no:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
                SHW_HID=$(echo "$SHW" | grep -iE "^[[:space:]]*Host Id:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
                if [ -n "$SHW_PLAT" ]; then
                    PLATFORM="$SHW_PLAT (from showcmds.txt)"
                    if [ "$is_vpx_sdx" -eq 1 ]; then HW_TYPE="VPX-on-SDX"
                    elif [ "$is_mpx_hw" -eq 1 ] || echo "$SHW_PLAT" | grep -qi "MPX"; then HW_TYPE="MPX"
                    elif echo "$SHW_PLAT" | grep -qi "VPX"; then HW_TYPE="VPX"
                    fi
                elif [ "$is_vpx_sdx" -eq 1 ]; then
                    HW_TYPE="VPX-on-SDX"; PLATFORM="VPX on SDX (xenstore/SSL-VF fingerprint)"
                elif [ "$is_mpx_hw" -eq 1 ]; then
                    HW_TYPE="MPX"; PLATFORM="MPX Hardware (IPMI/QAT fingerprint)"
                fi
                [ -n "$SHW_SER" ] && SERIAL_NUM="$SHW_SER"
                [ -n "$SHW_HID" ] && HOST_ID="$SHW_HID"
            else
                [ "$is_vpx_sdx" -eq 1 ] && { HW_TYPE="VPX-on-SDX"; PLATFORM="VPX on SDX"; }
                [ "$is_mpx_hw" -eq 1 ] && { HW_TYPE="MPX"; PLATFORM="MPX Hardware"; }
            fi
        fi

        if [ -z "$HOST_ID" ]; then
            local IFCONF
            IFCONF=$(find "$_NS_ROOT" -maxdepth 3 -name "ifconfig-a.out" 2>/dev/null | head -n 1)
            if [ -n "$IFCONF" ]; then
                HOST_ID=$(grep -i "ether" "$IFCONF" 2>/dev/null | head -n 1 | awk '{print $2}' | sed 's/://g' | xargs | tr 'a-z' 'A-Z')
            fi
        fi

        if [ -n "$_NS_CONF" ]; then
            ADC_VER=$(head -n 3 "$_NS_CONF" 2>/dev/null | grep -iE "^#.*(NS|BLX|NetScaler).*Build" | head -n 1 | tr -d '#\r' | xargs)
        fi
        if [ -z "$ADC_VER" ] && [ -n "$_NS_SHOWCMDS" ]; then
            ADC_VER=$(grep -iA 3 "show version" "$_NS_SHOWCMDS" 2>/dev/null | grep -iE "NetScaler|NS[0-9]|BLX" | head -n 1 | tr -d '\r' | xargs)
        fi
    fi

    echo -e "\n\e[1m=======================================================================\e[0m"
    echo -e "\e[1m  SYSTEM INFORMATION DASHBOARD [$HW_TYPE] \e[0m"
    echo -e "\e[1m=======================================================================\e[0m"

    if [ "$_NS_TYPE" = "ADM" ]; then
        echo "[Type]       : NetScaler Console (ADM)"
        [ -n "$ADM_VER" ] && echo "[Version]    : $(cat "$ADM_VER" 2>/dev/null | tr -d '\r' | xargs)"
        if [ -r "$_NS_ROOT/var/mps/log/deployment_info.json" ]; then
            local dmode=""
            if _have jq; then
                dmode=$(jq -r 'to_entries | map(select(.key | test("time|date|version|build"; "i") | not)) | map("\(.key)=\(.value)") | join(", ")' "$_NS_ROOT/var/mps/log/deployment_info.json" 2>/dev/null | cut -c1-240)
                [ -z "$dmode" ] && dmode=$(jq -r 'to_entries | map("\(.key)=\(.value)") | join(", ")' "$_NS_ROOT/var/mps/log/deployment_info.json" 2>/dev/null | cut -c1-240)
            else
                dmode=$(tr '\n' ' ' < "$_NS_ROOT/var/mps/log/deployment_info.json" 2>/dev/null | tr -s '[:space:]' ' ' | cut -c1-240)
            fi
            [ -n "$dmode" ] && echo "[Deployment] : $dmode"
        fi
        # Fleet-size badge from mpsdb CSV row counts
        local md_cnt=0 ns_cnt=0 ag_cnt=0
        [ -s "$_NS_ROOT/var/mps/mpsdb/managed_device.csv" ] && md_cnt=$(( $(wc -l < "$_NS_ROOT/var/mps/mpsdb/managed_device.csv" | tr -d ' ') - 1 ))
        [ -s "$_NS_ROOT/var/mps/mpsdb/ns.csv" ] && ns_cnt=$(( $(wc -l < "$_NS_ROOT/var/mps/mpsdb/ns.csv" | tr -d ' ') - 1 ))
        [ -s "$_NS_ROOT/var/mps/mpsdb/mps_agent.csv" ] && ag_cnt=$(( $(wc -l < "$_NS_ROOT/var/mps/mpsdb/mps_agent.csv" | tr -d ' ') - 1 ))
        [ "$md_cnt" -lt 0 ] && md_cnt=0
        [ "$ns_cnt" -lt 0 ] && ns_cnt=0
        [ "$ag_cnt" -lt 0 ] && ag_cnt=0
        if [ $((md_cnt + ns_cnt + ag_cnt)) -gt 0 ]; then
            echo "[Fleet Size] : Managed Devices: $md_cnt | ADCs (ns.csv): $ns_cnt | Agents: $ag_cnt"
        fi
        if [ -s "$_NS_ROOT/var/mps/mpsdb/ha_info.csv" ]; then
            local ha_row
            ha_row=$(sed -n '2p' "$_NS_ROOT/var/mps/mpsdb/ha_info.csv" 2>/dev/null | tr -d '\r' | cut -c1-100)
            [ -n "$ha_row" ] && echo "[HA Info]    : $ha_row"
        fi
        local sibs=""
        [ -n "$_NS_PROV_ROOT" ] && sibs="${sibs}.provisioning "
        [ -n "$_NS_SB_ROOT" ]   && sibs="${sibs}.stylebooks"
        [ -n "$sibs" ] && echo "[Siblings]   : Linked $sibs"

    elif [ "$_NS_TYPE" = "ADM_AGENT" ]; then
        echo "[Type]       : NetScaler Console Agent"
        [ -n "$ADM_VER" ] && echo "[Version]    : $(cat "$ADM_VER" 2>/dev/null | tr -d '\r' | xargs)"
        [ -n "$AGENT_VER" ] && echo "[Telemetry]  : $(cat "$AGENT_VER" 2>/dev/null | tr -d '\r' | xargs)"
        local cloud_url=""
        if [ -r "$_NS_ROOT/var/mps/log/register_agent_cloud.py.log" ]; then
            cloud_url=$(grep -oiE '[a-z0-9.-]+\.adm\.cloud\.com' "$_NS_ROOT/var/mps/log/register_agent_cloud.py.log" 2>/dev/null | head -n 1)
        fi
        if [ -z "$cloud_url" ] && [ -r "$_NS_ROOT/var/mps/log/mps_cloudagent.log" ]; then
            cloud_url=$(grep -oiE '[a-z0-9.-]+\.adm\.cloud\.com' "$_NS_ROOT/var/mps/log/mps_cloudagent.log" 2>/dev/null | head -n 1)
        fi
        [ -n "$cloud_url" ] && echo "[Cloud Addr] : $cloud_url"

    elif [ "$_NS_TYPE" = "SDX" ]; then
        echo "[Type]       : NetScaler SDX Appliance (SVM + XenServer Dom0)"
        [ -n "$_NS_SVM_ROOT" ]  && echo "[SVM Root]   : $(basename "$_NS_SVM_ROOT")"
        [ -n "$_NS_DOM0_ROOT" ] && echo "[Dom0 Root]  : $(basename "$_NS_DOM0_ROOT")"
        if [ -n "$_NS_SVM_ROOT" ] && [ -s "$_NS_SVM_ROOT/var/mps/mpsdb/xen.csv" ]; then
            local xinfo
            xinfo=$(awk -F',' '
                NR==1 { for(i=1;i<=NF;i++) col[$i]=i; next }
                NR==2 {
                    ed=(col["edition"]?$(col["edition"]):"");
                    vl=(col["version_long"]?$(col["version_long"]):"");
                    bn=(col["build_number"]?$(col["build_number"]):"");
                    bi=(col["bios_version"]?$(col["bios_version"]):"");
                    ip=(col["xen_mgmt_ip_address"]?$(col["xen_mgmt_ip_address"]):"");
                    rc=(col["is_xen_reachable"]?$(col["is_xen_reachable"]):"");
                    printf "Edition=%s | XenVer=%s (%s) | BIOS=%s | XenIP=%s | Reachable=%s", ed, vl, bn, bi, ip, rc
                }
            ' "$_NS_SVM_ROOT/var/mps/mpsdb/xen.csv" 2>/dev/null)
            [ -n "$xinfo" ] && echo "[Xen Info]   : $xinfo"
        fi
        if [ -n "$_NS_DOM0_ROOT" ] && [ -r "$_NS_DOM0_ROOT/etc/sdx-inventory" ]; then
            local sdx_inv
            sdx_inv=$(grep -E '^(PRODUCT_VERSION|BUILD_NUMBER|PLATFORM_VERSION|SDX_MODEL)=' "$_NS_DOM0_ROOT/etc/sdx-inventory" 2>/dev/null | tr '\n' ' ' | tr -d "'" | xargs)
            [ -n "$sdx_inv" ] && echo "[Dom0 Inv]   : $sdx_inv"
        fi
        if [ -n "$_NS_SVM_ROOT" ] && [ -r "$_NS_SVM_ROOT/var/mps/system_health/show_summary.txt" ]; then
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
                        out = total " total ("
                        first = 1
                        for (d in cnt) { out = out (first ? "" : ", ") d ":" cnt[d]; first = 0 }
                        print out ")"
                    }
                }
            ' "$_NS_SVM_ROOT/var/mps/system_health/show_summary.txt" 2>/dev/null)
            [ -n "$vf_sum" ] && echo "[SR-IOV VFs] : $vf_sum"
        fi

    elif [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ] || [ "$_NS_TYPE" = "NSCONF" ]; then
        local type_lbl="NetScaler Standalone ns.conf"
        [ "$_NS_TYPE" = "BACKUP_FULL" ]  && type_lbl="NetScaler Full Backup (nsbackup)"
        [ "$_NS_TYPE" = "BACKUP_BASIC" ] && type_lbl="NetScaler Basic Backup (nsbackup)"
        echo "[Type]       : $type_lbl"
        echo "[Version]    : ${ADC_VER:-Version not found in ns.conf}"
        if [ -r "$_NS_ROOT/nsbackup.txt" ]; then
            echo "[Backup Meta]: $(head -n 1 "$_NS_ROOT/nsbackup.txt" 2>/dev/null | tr -d '\r' | xargs)"
        fi
        if [ -r "$_NS_ROOT/nsconfig/license/.platformid" ]; then
            echo "[Platform ID]: $(head -n 1 "$_NS_ROOT/nsconfig/license/.platformid" 2>/dev/null | tr -d '\r' | xargs)"
        fi
        if [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
            local nsip_cfg last_mod
            nsip_cfg=$(awk '/^set ns config / { for(i=1;i<=NF;i++) if($i=="-IPAddress") { print $(i+1); exit } }' "$_NS_CONF" 2>/dev/null)
            last_mod=$(head -n 5 "$_NS_CONF" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r' | xargs)
            [ -n "$nsip_cfg" ] && echo "[NSIP]       : $nsip_cfg"
            [ -n "$last_mod" ] && echo "[Last Saved] : $last_mod"
        fi
        if [ "$_NS_TYPE" = "BACKUP_FULL" ] && [ -d "$_NS_ROOT/nsconfig/ssl" ]; then
            local ssl_cnt
            ssl_cnt=$(find "$_NS_ROOT/nsconfig/ssl" -maxdepth 2 -type f \( -name "*.cert" -o -name "*.crt" -o -name "*.pem" \) 2>/dev/null | wc -l | tr -d ' ')
            echo "[SSL Files]  : $ssl_cnt cert/PEM file(s) in nsconfig/ssl/ (offline openssl audit supported)"
        fi
        if [ -d "$_NS_ROOT/nsconfig/partitions" ]; then
            local part_list
            part_list=$(find "$_NS_ROOT/nsconfig/partitions" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed 's|.*/||' | tr '\n' ',' | sed 's/,$//')
            [ -n "$part_list" ] && echo "[Partitions] : ACTIVE ($part_list)"
        fi
    else
        echo "[Type]       : NetScaler $HW_TYPE"
        echo "[Version]    : ${ADC_VER:-Version not found in ns.conf/showcmds}"
        echo "[Platform]   : $PLATFORM"
        [ -n "$SERIAL_NUM" ] && echo "[Serial]     : $SERIAL_NUM"
        [ -n "$HOST_ID" ] && echo "[Host ID]    : $HOST_ID"

        # Flag active Admin Partitions
        if [ -d "$_NS_ROOT/nsconfig/partitions" ]; then
            local part_list
            part_list=$(find "$_NS_ROOT/nsconfig/partitions" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed 's|.*/||' | tr '\n' ',' | sed 's/,$//')
            [ -n "$part_list" ] && echo "[Partitions] : ACTIVE ($part_list) -- remember to check 'show -P'"
        fi
    fi

    # HA State (ADC / BLX)
    if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
        local HA_STATE=""
        if [ -n "$_NS_SHOWCMDS" ]; then
            HA_STATE=$(grep -iA 6 "show ha node" "$_NS_SHOWCMDS" 2>/dev/null | grep -i "Master State:" | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
        fi
        if [ -z "$HA_STATE" ]; then
            HA_STATE=$(find "$_NS_ROOT" -maxdepth 4 -type f -name "show_ha.txt" -exec grep -iE "^Node State" {} + 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
        fi
        [ -n "$HA_STATE" ] && echo "[HA State]   : $HA_STATE"
    fi

    # FIPS / HSM Detection (ADC / BLX / Backups / NSCONF -- calibrated against real 14.1 showcmds.txt)
    if [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ] || [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ] || [ "$_NS_TYPE" = "NSCONF" ]; then
        local fips_tags=() fips_warn=""
        if [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ]; then
            local sf_blk sf_st_blk shsm_blk
            sf_blk=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show ssl fips")
            if [ -n "$sf_blk" ] && ! echo "$sf_blk" | grep -qiE "ERROR:|not present|not initialized|not configured|not permitted"; then
                if echo "$sf_blk" | grep -qiE "FIPS HSM Info|HSM Label|HSM Model|FIPS-140|Initialization"; then
                    local hsm_lbl hsm_mod
                    hsm_lbl=$(echo "$sf_blk" | grep -i "HSM Label" | head -n 1 | cut -d ':' -f 2- | xargs)
                    hsm_mod=$(echo "$sf_blk" | grep -i "HSM Model" | head -n 1 | cut -d ':' -f 2- | xargs)
                    fips_tags+=("Hardware HSM${hsm_mod:+ ($hsm_mod)}${hsm_lbl:+ [Label: $hsm_lbl]}")
                fi
            fi
            sf_st_blk=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show system fipsStatus")
            [ -z "$sf_st_blk" ] && sf_st_blk=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show fipsStatus")
            if [ -n "$sf_st_blk" ] && ! echo "$sf_st_blk" | grep -qiE "ERROR:|not implemented|not permitted"; then
                if echo "$sf_st_blk" | grep -qi "operating in FIPS mode"; then
                    fips_tags+=("Software/Platform FIPS Mode ACTIVE")
                elif echo "$sf_st_blk" | grep -qi "non FIPS mode"; then
                    fips_tags+=("FIPS Build in NON-FIPS Mode")
                    fips_warn=" [WARNING: check POST/license]"
                fi
            fi
            shsm_blk=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show ssl hsmKey")
            if [ -n "$shsm_blk" ] && ! echo "$shsm_blk" | grep -qiE "^[[:space:]]*(ERROR:|Done|$)"; then
                local hsm_kcnt
                hsm_kcnt=$(echo "$shsm_blk" | grep -ciE "HSM Key|Key Name|^[[:space:]]*[0-9]+\)" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                [ "${hsm_kcnt:-0}" -gt 0 ] && fips_tags+=("External HSM ($hsm_kcnt key(s))")
            fi
            local shw_fips
            shw_fips=$(grep -iE "^[[:space:]]*Platform:.*FIPS" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
            [ -n "$shw_fips" ] && fips_tags+=("Platform: $shw_fips")
        fi

        if echo "$ADC_VER" | grep -qiE '\.fips\.nc|NS[0-9.]+-FIPS'; then
            fips_tags+=("FIPS Firmware Build")
        fi
        if [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
            local fkey_cnt
            fkey_cnt=$(grep -ciE '^(add|create) ssl (fipsKey|hsmKey) ' "$_NS_CONF" 2>/dev/null | awk '{s+=$1} END {print s+0}')
            [ "${fkey_cnt:-0}" -gt 0 ] && fips_tags+=("ns.conf: $fkey_cnt FIPS/HSM key(s)")
        fi
        [ -s "$_NS_ROOT/var/log/FIPS-post.log" ] && fips_tags+=("FIPS-post.log present")

        if [ ${#fips_tags[@]} -gt 0 ]; then
            local fips_joined
            fips_joined=$(printf '%s; ' "${fips_tags[@]}" | sed 's/; $//')
            echo -e "\e[33m[FIPS / HSM] : YES -- ${fips_joined}${fips_warn} ([!] CTX209146: NEVER run ns_hw_err.bash)\e[0m"
        elif [ "$_NS_TYPE" = "ADC" ] || [ "$_NS_TYPE" = "BLX" ]; then
            echo "[FIPS / HSM] : No (Standard non-FIPS appliance)"
        fi
    fi

    # Cluster role awareness (ADC / BLX / Backups / NSCONF)
    if [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ] && grep -qiE '^add cluster instance ' "$_NS_CONF" 2>/dev/null; then
        local cl_role="Cluster Member"
        if [ -n "$_NS_SHOWCMDS" ] && grep -qiE 'Configuration Coordinator|CCO' "$_NS_SHOWCMDS" 2>/dev/null; then
            cl_role="Cluster Node (CCO active in showcmds.txt)"
        fi
        echo "[Cluster]    : ACTIVE ($cl_role)"
    fi

    # 3-Tier Clock / Timezone + Stale-bundle age tag (>14 days)
    _ns_bundle_meta "$_NS_ROOT" "$_NS_TYPE" >/dev/null 2>&1 || true
    echo "[Time/TZ]    : ${_NS_META_TIME}${_NS_META_AGE_TAG}"

    local UPTIME
    UPTIME=$(find "$search_root" -maxdepth 3 -name "uptime.out" 2>/dev/null | head -n 1)
    [ -n "$UNAME" ] && echo "[Kernel]     : $(cat "$UNAME" 2>/dev/null | tr -d '\r' | xargs)"
    [ -n "$UPTIME" ] && echo "[Uptime]     : $(cat "$UPTIME" 2>/dev/null | tr -d '\r' | xargs)"
    echo "-----------------------------------------------------------------------"

    # CPU & Memory (FreeBSD sysctl + Linux BLX top-b.out/blx.conf fallbacks)
    local SYSCTL TOPF mem_str="" cpu_str=""
    SYSCTL=$(find "$search_root" -maxdepth 3 -name "sysctl-a.out" 2>/dev/null | head -n 1)
    TOPF=$(find "$search_root" -maxdepth 3 -name "top-b.out" 2>/dev/null | head -n 1)

    if [ -n "$SYSCTL" ]; then
        local mem_b ncpu
        mem_b=$(grep -i "^hw\.physmem" "$SYSCTL" 2>/dev/null | grep -oE '[0-9]+' | head -n 1)
        if [ -n "$mem_b" ] && [ "$mem_b" -gt 0 ]; then
            mem_str="~$(( mem_b / 1024 / 1024 / 1024 )) GB allocated (sysctl hw.physmem)"
        fi
        ncpu=$(grep -i "^hw\.ncpu" "$SYSCTL" 2>/dev/null | grep -oE '[0-9]+' | head -n 1)
        [ -n "$ncpu" ] && cpu_str="$ncpu allocated (sysctl hw.ncpu)"
    fi

    # Linux / BLX RAM & CPU fallback
    if [ -z "$mem_str" ] && [ -n "$TOPF" ]; then
        local lin_mem
        lin_mem=$(grep -iE '^(MiB|KiB|GiB)[[:space:]]+Mem' "$TOPF" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
        if [ -n "$lin_mem" ]; then
            mem_str="$lin_mem (top-b.out)"
        else
            local bsd_mem
            bsd_mem=$(grep -iE '^Mem:' "$TOPF" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
            [ -n "$bsd_mem" ] && mem_str="$bsd_mem (top-b.out)"
        fi
    fi
    if [ "$_NS_TYPE" = "BLX" ] && [ -r "$_NS_ROOT/etc/blx/blx.conf" ]; then
        local blx_wk blx_hp
        blx_wk=$(grep -iE '^[[:space:]]*worker-processes' "$_NS_ROOT/etc/blx/blx.conf" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
        blx_hp=$(grep -iE '^[[:space:]]*total-hugepage-mem' "$_NS_ROOT/etc/blx/blx.conf" 2>/dev/null | head -n 1 | tr -d '\r' | xargs)
        [ -n "$blx_wk" ] && cpu_str="${cpu_str:+$cpu_str | }blx.conf: $blx_wk"
        [ -n "$blx_hp" ] && mem_str="${mem_str:+$mem_str | }blx.conf: $blx_hp"
    fi

    [ -n "$mem_str" ] && echo "[Memory]     : $mem_str"
    [ -n "$cpu_str" ] && echo "[CPUs]       : $cpu_str"
    echo -e "\e[1m=======================================================================\e[0m"
}

# --------------------------------------------------------------------
# 2. TOPOLOGY, OBJECT INVENTORY & HA (nsips, nslist, nsha)
# --------------------------------------------------------------------
nsips() {
    local MODE="all"
    local FILTER=""
    local PART=""
    local CONF_OVERRIDE=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsips [-a|-A|-c <file>|-C|-p <partition>] [options | <name_or_ip>]"
                echo ""
                echo "What it does:"
                echo "  Maps NetScaler traffic topology directly from ns.conf (quote-aware for"
                echo "  space-containing names, IPv4 & IPv6, plus GSLB vServers & sites):"
                echo "  NSIP/SNIPs, Virtual Servers (LB/CS/VPN/AAA/GSLB), Backend Servers & Ports."
                echo "  When given a VIP name or IP, traces CS -> LB/VPN -> Service/SG -> Backends"
                echo "  and prints a copy-paste Wireshark filter (ip.addr / ipv6.addr)."
                echo ""
                echo "Options:"
                echo "  -a, --all-configs      Compare across ALL configs found (ns.conf, running, .0, NS*, partitions)."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Inspect a specific ns.conf / archived config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in the bundle."
                echo "  -p <partition>         Inspect nsconfig/partitions/<partition>/ns.conf."
                echo "  -v, --vips [filter]    List only Virtual Servers (optional substring filter)."
                echo "  -s, --snips            Show NSIP, SNIPs, VLAN bindings, NetProfiles & routes."
                echo "  -w, --wireshark <q>    Print ONLY the copy-paste Wireshark filter for <q>."
                echo "  <name_or_ip>           Trace full CS/LB/Service/Backend flow + Wireshark filter."
                return 0
                ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           CONF_OVERRIDE="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            -v|--vips)             MODE="vips"; PASS_ARGS+=("-v"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -s|--snips)            MODE="snips"; PASS_ARGS+=("-s"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -w|--wireshark)        MODE="wireshark"; PASS_ARGS+=("-w"); shift; [ $# -gt 0 ] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            *)                     MODE="trace"; FILTER="$1"; PASS_ARGS+=("$1"); shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nsips "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local CONF=""
    if [ -n "$CONF_OVERRIDE" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsips" || return 1; fi
        [ -r "$CONF_OVERRIDE" ] || { echo "[ERROR] Cannot read config file: $CONF_OVERRIDE"; return 1; }
        CONF="$CONF_OVERRIDE"
    else
        _ns_ctx || return 1
        if [ "$PICK_CONF" -eq 1 ]; then
            CONF=$(_ns_pick_config "$_NS_ROOT") || return 1
        else
            CONF="$_NS_CONF"
            if [ -n "$PART" ]; then
                local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
                [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
                CONF="$pconf"
            fi
        fi
    fi
    if [ -z "$CONF" ]; then
        echo " -> ns.conf not found. Falling back to raw ifconfig..."
        local IF_OUT
        IF_OUT=$(find "${_NS_SVM_ROOT:-$_NS_ROOT}" -maxdepth 3 -name "ifconfig-a.out" 2>/dev/null | head -n 1)
        [ -n "$IF_OUT" ] && grep -iE "inet " "$IF_OUT" 2>/dev/null | grep -v "127.0.0.1" || echo " -> No ifconfig data found."
        return 0
    fi

    if [ "$MODE" = "snips" ]; then
        echo -e "\n\e[1m=== [NSIP, SNIPs, VLANs, NETPROFILES & ROUTES${PART:+ (Partition: $PART)}] ===\e[0m"
        echo -e "\e[90m[NSIP & SNIPs]:\e[0m"
        awk '
            /^set ns config / {
                ip=""; mask="";
                for(i=1;i<=NF;i++) { if($i=="-IPAddress") ip=$(i+1); if($i=="-netmask") mask=$(i+1); }
                if(ip!="") printf "  - %-16s (Mask: %-15s) [NSIP]\n", ip, mask;
            }
            /^add ns ip /  { printf "  - %-16s (Mask: %-15s) [SNIP/VIP]\n", $4, $5; }
            /^add ns ip6 / { printf "  - %-38s [IPv6 SNIP/VIP]\n", $4; }
        ' "$CONF" | sort -u

        echo -e "\n\e[90m[VLAN Bindings]:\e[0m"
        local vl_out
        vl_out=$(grep -iE "^bind vlan " "$CONF" 2>/dev/null)
        [ -n "$vl_out" ] && echo "$vl_out" | sed 's/^/  - /' || echo "  -> None configured."

        echo -e "\n\e[90m[NetProfiles (Custom Source IPs)]:\e[0m"
        local np_out
        np_out=$(grep -iE "^add netProfile " "$CONF" 2>/dev/null)
        [ -n "$np_out" ] && echo "$np_out" | sed 's/^/  - /' || echo "  -> None configured."

        echo -e "\n\e[90m[Static Routes]:\e[0m"
        local rt_out
        rt_out=$(grep -iE "^add route " "$CONF" 2>/dev/null | awk '{printf "  - %-16s / %-15s -> GW: %s\n", $3, $4, $5}')
        [ -n "$rt_out" ] && echo "$rt_out" || echo "  -> None configured."
        return 0
    fi

    if [ "$MODE" = "vips" ]; then
        echo -e "\n\e[1m=== [VIRTUAL SERVERS / VIPs${PART:+ (Partition: $PART)}] ===\e[0m"
        awk '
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
            /^add (lb|cs|vpn|authentication|gslb) vserver / {
                gsub(/\r/, "")
                nt = parse_tokens($0, t)
                type = t[2]; name = t[4]; proto = t[5]
                ip = (nt >= 6 && t[6] !~ /^-/) ? t[6] : ""
                port = (nt >= 7 && t[7] ~ /^[0-9]+$/) ? t[7] : ""
                state = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""
                if (type == "gslb") target = "(GSLB DNS/Service)"
                else if (ip == "0.0.0.0" || ip == "") target = "0.0.0.0 (Non-Addressable)"
                else if (index(ip, ":") > 0 && port != "") target = "[" ip "]:" port
                else if (port != "") target = ip ":" port
                else target = ip
                printf "%s\t%s\t%s\t%s%s\n", name, type, proto, target, state
            }
        ' "$CONF" | sort -u | grep -i -- "${FILTER:-.}" | awk -F'\t' '
            NF >= 4 {
                n++
                r1[n]=$1; r2[n]=$2; r3[n]=$3; r4[n]=$4
                if (length($1) > w1) w1 = length($1)
                if (length($2) > w2) w2 = length($2)
                if (length($3) > w3) w3 = length($3)
            }
            END {
                if (n == 0) exit 0
                fmt = sprintf("  - %%-%ds [%%-%ds / %%-%ds] -> %%s\n", w1, w2, w3)
                for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r3[i], r4[i]
            }
        ' | _nspage
        return 0
    fi

    if [ "$MODE" = "trace" ] || [ "$MODE" = "wireshark" ]; then
        if [ -z "$FILTER" ]; then echo "Usage: nsips -w <vip_name_or_ip>"; return 1; fi
        awk -v q="$FILTER" -v mode="$MODE" '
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
        function is_ip(s) {
            return (s ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ || (index(s, ":") > 0 && s ~ /^[0-9a-fA-F:]+$/))
        }
        function fmt_ep(ip, pt) {
            if (pt == "") return ip
            if (index(ip, ":") > 0) return "[" ip "]:" pt
            return ip ":" pt
        }
        BEGIN { ql = tolower(q) }
        { gsub(/\r/, "") }
        /^add server / {
            nt = parse_tokens($0, t)
            if (nt >= 4) srv_ip[t[3]] = t[4]
        }
        /^add service / {
            nt = parse_tokens($0, t)
            if (nt >= 6) { svc_srv[t[3]] = t[4]; svc_proto[t[3]] = t[5]; svc_port[t[3]] = t[6] }
        }
        /^bind serviceGroup / {
            nt = parse_tokens($0, t)
            if (nt >= 5 && t[4] !~ /^-/ && t[5] ~ /^[0-9]+$/) {
                sg_mem[t[3]] = sg_mem[t[3]] (sg_mem[t[3]] ? SUBSEP : "") t[4] "|" t[5]
            }
        }
        /^add (lb|cs|vpn|authentication|gslb) vserver / {
            nt = parse_tokens($0, t)
            v = t[4]; vs_type[v] = t[2]; vs_proto[v] = t[5]
            vs_ip[v] = (nt >= 6 && t[6] !~ /^-/) ? t[6] : ""
            vs_port[v] = (nt >= 7 && t[7] ~ /^[0-9]+$/) ? t[7] : ""
            vs_state[v] = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""
            all_vs[v] = 1
        }
        /^bind lb vserver / {
            nt = parse_tokens($0, t)
            if (nt == 5 && t[5] !~ /^-/) {
                lb_bind[t[4]] = lb_bind[t[4]] (lb_bind[t[4]] ? SUBSEP : "") t[5]
            }
        }
        /^add cs action / {
            nt = parse_tokens($0, t)
            for (i=1; i<nt; i++) if (t[i]=="-targetLBVserver" || t[i]=="-targetVserver") csa_tgt[t[4]] = t[i+1]
        }
        /^add cs policy / {
            nt = parse_tokens($0, t)
            for (i=1; i<nt; i++) if (t[i]=="-action") csp_act[t[4]] = t[i+1]
        }
        /^bind cs vserver / && $0 ~ /-policyName / {
            nt = parse_tokens($0, t); pol = ""
            for (i=1; i<nt; i++) if (t[i]=="-policyName") pol = t[i+1]
            if (pol in csp_act && csp_act[pol] in csa_tgt) {
                tgt = csa_tgt[csp_act[pol]]
                tgt_cs[tgt] = tgt_cs[tgt] (tgt_cs[tgt] ? SUBSEP : "") t[4] "|" pol
            }
        }
        END {
            found = 0
            for (v in all_vs) {
                if (index(tolower(v), ql) || (vs_ip[v] != "" && index(tolower(vs_ip[v]), ql))) {
                    found = 1
                    vip_str = (vs_type[v]=="gslb") ? "(GSLB)" : ((vs_ip[v]=="" || vs_ip[v]=="0.0.0.0") ? "0.0.0.0 (Non-Addressable)" : fmt_ep(vs_ip[v], vs_port[v]))
                    if (is_ip(vs_ip[v]) && vs_ip[v] != "0.0.0.0") ws_ips[vs_ip[v]] = 1

                    if (mode == "trace") {
                        printf "\n\033[1m[%s vServer]\033[0m %s (%s) -> %s%s\n", toupper(vs_type[v]), v, vs_proto[v], vip_str, vs_state[v]
                    }

                    if (v in tgt_cs) {
                        n = split(tgt_cs[v], cs_arr, SUBSEP)
                        for (i=1; i<=n; i++) {
                            split(cs_arr[i], p, "|")
                            csv = p[1]; cpol = p[2]
                            cs_ip = (csv in vs_ip) ? fmt_ep(vs_ip[csv], vs_port[csv]) : "?"
                            if (csv in vs_ip && is_ip(vs_ip[csv]) && vs_ip[csv] != "0.0.0.0") ws_ips[vs_ip[csv]] = 1
                            if (mode == "trace") printf "  \033[36m[Frontend CS]\033[0m %s (%s) via %s\n", csv, cs_ip, cpol
                        }
                    }

                    if (v in lb_bind) {
                        m = split(lb_bind[v], b_arr, SUBSEP)
                        for (i=1; i<=m; i++) {
                            obj = b_arr[i]
                            if (obj in svc_srv) {
                                s = svc_srv[obj]
                                ip = (s in srv_ip) ? srv_ip[s] : s
                                if (is_ip(ip)) ws_ips[ip] = 1
                                if (mode == "trace") printf "  \033[32m[Service]\033[0m     %s -> %s (%s)\n", obj, s, fmt_ep(ip, svc_port[obj])
                            } else if (obj in sg_mem) {
                                if (mode == "trace") printf "  \033[32m[ServiceGrp]\033[0m  %s\n", obj
                                k = split(sg_mem[obj], m_arr, SUBSEP)
                                for (j=1; j<=k; j++) {
                                    split(m_arr[j], sp, "|")
                                    s = sp[1]; pt = sp[2]
                                    ip = (s in srv_ip) ? srv_ip[s] : s
                                    if (is_ip(ip)) ws_ips[ip] = 1
                                    if (mode == "trace") printf "    -> %s (%s)\n", s, fmt_ep(ip, pt)
                                }
                            }
                        }
                    }
                }
            }
            if (!found) {
                printf " -> No vServer matching \"%s\" found in ns.conf.\n", q
                exit 0
            }
            wf = ""
            for (ip in ws_ips) {
                expr = (index(ip, ":") > 0) ? ("ipv6.addr == " ip) : ("ip.addr == " ip)
                wf = wf (wf ? " || " : "") expr
            }
            if (wf != "") {
                if (mode == "wireshark") print wf
                else printf "\n\033[33m[Wireshark Filter]:\033[0m %s\n\n", wf
            }
        }
        ' "$CONF"
        return 0
    fi

    echo -e "\n\e[1m=== [NETSCALER TOPOLOGY & IPs${PART:+ (Partition: $PART)}] ===\e[0m"
    echo -e "\e[90m[NSIP & SNIPs (Management & Backend Routing)]:\e[0m"
    awk '
        /^set ns config / {
            ip=""; mask="";
            for(i=1;i<=NF;i++) { if($i=="-IPAddress") ip=$(i+1); if($i=="-netmask") mask=$(i+1); }
            if(ip!="") printf "  - %-16s (Mask: %-15s) [NSIP]\n", ip, mask;
        }
        /^add ns ip /  { printf "  - %-16s (Mask: %-15s) [SNIP/VIP]\n", $4, $5; }
        /^add ns ip6 / { printf "  - %-38s [IPv6 SNIP/VIP]\n", $4; }
    ' "$CONF" | sort -u

    echo -e "\n\e[90m[Virtual Servers / VIPs (Frontend)]:\e[0m"
    awk '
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
        /^add (lb|cs|vpn|authentication|gslb) vserver / {
            gsub(/\r/, "")
            nt = parse_tokens($0, t)
            type = t[2]; name = t[4]; proto = t[5]
            ip = (nt >= 6 && t[6] !~ /^-/) ? t[6] : ""
            port = (nt >= 7 && t[7] ~ /^[0-9]+$/) ? t[7] : ""
            if (type == "gslb") target = "(GSLB DNS/Service)"
            else if (ip == "0.0.0.0" || ip == "") target = "0.0.0.0 (Non-Addressable)"
            else if (index(ip, ":") > 0 && port != "") target = "[" ip "]:" port
            else if (port != "") target = ip ":" port
            else target = ip
            printf "%s\t%s\t%s\t%s\n", name, type, proto, target
        }
    ' "$CONF" | sort -u | awk -F'\t' '
        NF >= 4 {
            n++
            r1[n]=$1; r2[n]=$2; r3[n]=$3; r4[n]=$4
            if (length($1) > w1) w1 = length($1)
            if (length($2) > w2) w2 = length($2)
            if (length($3) > w3) w3 = length($3)
        }
        END {
            if (n == 0) exit 0
            fmt = sprintf("  - %%-%ds [%%-%ds / %%-%ds] -> %%s\n", w1, w2, w3)
            for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r3[i], r4[i]
        }
    '

    if [ -s "$_NS_ROOT/shell/gslb_running_config.conf" ]; then
        local gcnt
        gcnt=$(grep -ciE '^add gslb (vserver|service|site) ' "$_NS_ROOT/shell/gslb_running_config.conf" 2>/dev/null | awk '{s+=$1} END {print s+0}')
        [ "${gcnt:-0}" -gt 0 ] && echo -e "\n\e[90m[GSLB Note]:\e[0m shell/gslb_running_config.conf present ($gcnt GSLB vServer/service/site definitions)."
    fi

    echo -e "\n\e[90m[Backend Servers & Bound Ports]:\e[0m"
    awk '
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
        { gsub(/\r/, "") }
        /^add server / { nt = parse_tokens($0, t); if (nt >= 4) { srv_ip[t[3]] = t[4]; all_srv[t[3]] = 1 } }
        /^add service / { nt = parse_tokens($0, t); if (nt >= 6 && t[6] ~ /^[0-9]+$/) ports[t[4], t[6]] = 1 }
        /^bind serviceGroup / { nt = parse_tokens($0, t); if (nt >= 5 && t[4] !~ /^-/ && t[5] ~ /^[0-9]+$/) ports[t[4], t[5]] = 1 }
        END {
            for (s in all_srv) {
                plist = ""
                for (key in ports) {
                    split(key, k, SUBSEP)
                    if (k[1] == s) plist = plist (plist ? ", " : "") k[2]
                }
                if (plist == "") plist = "unused"
                printf "%s\t%s\t%s\n", s, srv_ip[s], plist
            }
        }
    ' "$CONF" | sort -u | awk -F'\t' '
        NF >= 3 {
            n++
            r1[n]=$1; r2[n]=$2; r3[n]=$3
            if (length($1) > w1) w1 = length($1)
            if (length($2) > w2) w2 = length($2)
        }
        END {
            if (n == 0) exit 0
            fmt = sprintf("  - %%-%ds -> %%-%ds [Ports: %%s]\n", w1, w2)
            for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r3[i]
        }
    ' | _nspage
}

nslist() {
    local MODE="all"
    local FILTER=""
    local PART=""
    local CONF_OVERRIDE=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nslist [-a|-A|-c <file>|-C|-p <partition>] [options | <object_name>]"
                echo ""
                echo "What it does:"
                echo "  Lists Virtual Servers (LB/CS/VPN/AAA/GSLB), Services, and ServiceGroups"
                echo "  from ns.conf (quote-aware for space-containing names), or dumps full"
                echo "  definitions, bindings, SSL config, and live showcmds status for one object."
                echo ""
                echo "Options:"
                echo "  -a, --all-configs      Compare across ALL configs found (ns.conf, running, .0, NS*, partitions)."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Inspect a specific ns.conf / archived config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in the bundle."
                echo "  -p <partition>         Inspect nsconfig/partitions/<partition>/ns.conf."
                echo "  -v, --vservers [q]     List only Virtual Servers (optional filter)."
                echo "  -s, --services [q]     List only Services (optional filter)."
                echo "  -g, --groups [q]       List only ServiceGroups with member counts."
                echo "  -d, --detail <name>    Full config, bindings, SSL & live status for <name>."
                echo "  <name>                 Shortcut for 'nslist -d <name>'."
                return 0
                ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           CONF_OVERRIDE="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            -v|--vservers)         MODE="vservers"; PASS_ARGS+=("-v"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -s|--services)         MODE="services"; PASS_ARGS+=("-s"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -g|--groups)           MODE="groups";   PASS_ARGS+=("-g"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -d|--detail)           MODE="detail";   PASS_ARGS+=("-d"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            *)                     MODE="detail";   FILTER="$1"; PASS_ARGS+=("$1"); shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nslist "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local CONF="" SHOWCMDS=""
    if [ -n "$CONF_OVERRIDE" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nslist" || return 1; fi
        [ -r "$CONF_OVERRIDE" ] || { echo "[ERROR] Cannot read config file: $CONF_OVERRIDE"; return 1; }
        CONF="$CONF_OVERRIDE"
        [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && SHOWCMDS="${_NS_SHOWCMDS:-}"
    else
        _ns_ctx || return 1
        SHOWCMDS="$_NS_SHOWCMDS"
        if [ "$PICK_CONF" -eq 1 ]; then
            CONF=$(_ns_pick_config "$_NS_ROOT") || return 1
        else
            CONF="$_NS_CONF"
            if [ -n "$PART" ]; then
                local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
                [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
                CONF="$pconf"
            fi
        fi
    fi
    if [ -z "$CONF" ]; then
        echo " -> ns.conf not found in current bundle."
        return 1
    fi

    if [ "$MODE" = "detail" ]; then
        if [ -z "$FILTER" ]; then echo "Usage: nslist -d <vserver_service_or_sg_name>"; return 1; fi
        echo -e "\n\e[1m=== [DETAILED CONFIG & BINDINGS FOR: $FILTER] ===\e[0m"
        echo -e "\e[90m[Source]: $CONF\e[0m"

        local d_def d_bnd d_ssl d_live
        echo -e "\n\e[1;36m[1. Definition (add / set)]:\e[0m"
        d_def=$(grep -iE -- "^(add|set) (lb vserver|cs vserver|vpn vserver|authentication vserver|gslb vserver|gslb service|service|serviceGroup) (\"[^\"]*${FILTER}[^\"]*\"|[^ ]*${FILTER})" "$CONF" 2>/dev/null)
        [ -n "$d_def" ] && echo "$d_def" | sed 's/^/  /' || echo "  -> No definition found."

        echo -e "\n\e[1;32m[2. Bindings (Members, Monitors, Policies)]:\e[0m"
        d_bnd=$(grep -iE -- "^bind (lb vserver|cs vserver|vpn vserver|authentication vserver|gslb vserver|gslb service|service|serviceGroup) (\"[^\"]*${FILTER}[^\"]*\"|[^ ]*${FILTER})" "$CONF" 2>/dev/null | grep -v "analyticsProfile")
        [ -n "$d_bnd" ] && echo "$d_bnd" | sed 's/^/  /' || echo "  -> No bindings found."

        echo -e "\n\e[1;33m[3. SSL Profile & Certificate Bindings]:\e[0m"
        d_ssl=$(grep -iE -- "^(set|bind) ssl (vserver|service|serviceGroup) (\"[^\"]*${FILTER}[^\"]*\"|[^ ]*${FILTER})" "$CONF" 2>/dev/null)
        [ -n "$d_ssl" ] && echo "$d_ssl" | sed 's/^/  /' || echo "  -> No SSL bindings found."
        local d_tls
        d_tls=$(_ns_ssl_tls_matrix "$FILTER" "$CONF" "$SHOWCMDS" | head -n 3)
        if [ -n "$d_tls" ]; then
            echo "$d_tls" | awk -F'|' '{ printf "  [Resolved] %s: Effective TLS=%s | Profile=%s | Ciphers=%s (%s)\n", $2, $4, $3, $5, $7 }'
        fi

        if [ -n "$SHOWCMDS" ]; then
            echo -e "\n\e[1;35m[4. Live Status from showcmds.txt]:\e[0m"
            d_live=$(grep -iE -- "(${FILTER}).*(State:|UP|DOWN|OUT OF SERVICE)" "$SHOWCMDS" 2>/dev/null | head -n 15)
            [ -n "$d_live" ] && echo "$d_live" | sed 's/^/  /' || echo "  -> No live status entries found."
        fi
        echo ""
        return 0
    fi

    if [ "$MODE" = "all" ] || [ "$MODE" = "vservers" ]; then
        echo -e "\n\e[1m=== [VIRTUAL SERVERS (LB / CS / VPN / AAA / GSLB)${PART:+ | Partition: $PART}] ===\e[0m"
        awk '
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
            /^add (lb|cs|vpn|authentication|gslb) vserver / {
                gsub(/\r/, "")
                nt = parse_tokens($0, t)
                type = toupper(t[2]); name = t[4]; proto = t[5]
                ip = (nt >= 6 && t[6] !~ /^-/) ? t[6] : ""
                port = (nt >= 7 && t[7] ~ /^[0-9]+$/) ? t[7] : ""
                state = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""
                if (type == "GSLB") target = "(GSLB)"
                else if (ip == "0.0.0.0" || ip == "") target = "0.0.0.0 (CS Target)"
                else if (index(ip, ":") > 0 && port != "") target = "[" ip "]:" port
                else if (port != "") target = ip ":" port
                else target = ip
                printf "%s\t%s\t%s\t%s%s\n", type, name, proto, target, state
            }
        ' "$CONF" | sort -u | grep -i -- "${FILTER:-.}" | _ns_align_pipe "TYPE|NAME|PROTO|TARGET" | _nspage
    fi

    if [ "$MODE" = "all" ] || [ "$MODE" = "services" ]; then
        echo -e "\n\e[1m=== [SERVICES & GSLB SERVICES${PART:+ | Partition: $PART}] ===\e[0m"
        awk '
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
            /^add service / {
                gsub(/\r/, ""); nt = parse_tokens($0, t)
                state = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""
                printf "%s\t%s\t%s:%s%s\n", t[3], t[5], t[4], t[6], state
            }
            /^add gslb service / {
                gsub(/\r/, ""); nt = parse_tokens($0, t)
                state = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""
                printf "%s\tGSLB/%s\t%s:%s%s\n", t[4], t[6], t[5], t[7], state
            }
        ' "$CONF" | sort -u | grep -i -- "${FILTER:-.}" | _ns_align_pipe "NAME|PROTO|TARGET" | _nspage
    fi

    if [ "$MODE" = "all" ] || [ "$MODE" = "groups" ]; then
        echo -e "\n\e[1m=== [SERVICE GROUPS${PART:+ | Partition: $PART}] ===\e[0m"
        awk '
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
            { gsub(/\r/, "") }
            /^add serviceGroup / { nt = parse_tokens($0, t); sg[t[3]] = t[4]; sg_state[t[3]] = ($0 ~ /-state DISABLED/) ? " [DISABLED]" : ""; all_sg[t[3]] = 1 }
            /^bind serviceGroup / { nt = parse_tokens($0, t); if (nt >= 5 && t[4] !~ /^-/ && t[5] ~ /^[0-9]+$/) { sg_cnt[t[3]]++; sg_ports[t[3]] = t[5] } }
            END {
                for (g in all_sg) {
                    cnt = (g in sg_cnt) ? sg_cnt[g] : 0
                    pt  = (g in sg_ports) ? ":" sg_ports[g] : ""
                    printf "%s\t%s\tMembers: %d (Port%s)%s\n", g, sg[g], cnt, pt, sg_state[g]
                }
            }
        ' "$CONF" | sort -u | grep -i -- "${FILTER:-.}" | _ns_align_pipe "NAME|PROTO|MEMBERS" | _nspage
    fi
    echo ""
}

nsha() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nsha"
            echo ""
            echo "What it does:"
            echo "  Inspects High Availability node status, sync posture, and failover root causes:"
            echo "    1. showcmds.txt ('show ha node' & 'show ha syncFailures') + newnslog/show_ha fallbacks."
            echo "    2. Recent HA sync batch errors from var/nssynclog/sync_batch_status.log."
            echo "    3. CTX214822 SSH private-key & directory permission audit (shell/ls_lRtrp_flash.out),"
            echo "       properly gated on key-auth (-internaluserlogin DISABLED or PasswordAuthentication no)."
            echo "    4. HA Failover Cause Discriminator: separates heartbeat/link loss (DOWN + No HA heartbeats)"
            echo "       from pegged-PE self-recovery (INIT + InitDueTo RECOVER + pitboss MISSED HEARTBEATS),"
            echo "       Console ISSU without -syncvlan, and mixed-build auto-disabled sync."
            return 0
            ;;
    esac

    _ns_ctx || return 1
    echo -e "\n\e[1m=== [HA NODE STATE, SYNC & FAILOVER DISCRIMINATOR] ===\e[0m"
    local SHOWCMDS="$_NS_SHOWCMDS"
    local CONF="$_NS_CONF"
    local ha_node_blk=""

    if [ -n "$SHOWCMDS" ] && grep -qi "show ha node" "$SHOWCMDS" 2>/dev/null; then
        echo -e "\e[90m[Parsed from 'show ha node']:\e[0m"
        ha_node_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ha node")
        [ -n "$ha_node_blk" ] && echo "$ha_node_blk" | head -n 40 || echo " -> Section empty."

        echo -e "\n\e[90m[Parsed from 'show ha syncFailures']:\e[0m"
        local ha_sync_blk
        ha_sync_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ha syncFailures")
        [ -n "$ha_sync_blk" ] && echo "$ha_sync_blk" | head -n 20 || echo " -> No HA syncFailures recorded."
    else
        echo -e "\e[90m[Checking 'show_ha.txt' fallback...]\e[0m"
        local HA_OUT
        HA_OUT=$(find "$_NS_ROOT" -maxdepth 4 -type f -name "show_ha.txt" 2>/dev/null | head -n 1)
        if [ -n "$HA_OUT" ] && [ -s "$HA_OUT" ]; then
            cat "$HA_OUT"
        elif [ -f "$_NS_ROOT/offline_analysis/event_newnslog" ]; then
            grep -iE "ha_state|remote node|master" "$_NS_ROOT/offline_analysis/event_newnslog" | tail -n 10
        elif _have nsconmsg && [ -e "$_NS_ROOT/var/nslog/newnslog" ]; then
            echo -e "\n[Proof Cmd]: nsconmsg -K var/nslog/newnslog -d event"
            local HA_EV
            HA_EV=$(nsconmsg -K "$_NS_ROOT/var/nslog/newnslog" -d event 2>/dev/null | grep -iE "ha_state|remote node|master" | tail -n 10)
            [ -n "$HA_EV" ] && echo "$HA_EV" || echo " -> No HA state transitions found in newnslog."
        else
            echo " -> No HA data found."
        fi
    fi

    if [ -s "$_NS_ROOT/var/nssynclog/sync_batch_status.log" ]; then
        echo -e "\n\e[90m[Recent HA Sync Batch Status (var/nssynclog/sync_batch_status.log)]:\e[0m"
        tail -n 6 "$_NS_ROOT/var/nssynclog/sync_batch_status.log" | sed 's/^/  /'
    fi

    # --- CTX214822 SSH Key-Auth vs Password-Auth Sync Posture ---
    local is_ha=0
    [ -n "$CONF" ] && [ -r "$CONF" ] && grep -qiE '^[[:space:]]*add[[:space:]]+ha[[:space:]]+node[[:space:]]' "$CONF" 2>/dev/null && is_ha=1
    [ "$is_ha" -eq 0 ] && [ -n "$ha_node_blk" ] && [ "$(echo "$ha_node_blk" | grep -ic 'IPAddress:')" -ge 2 ] && is_ha=1

    if [ "$is_ha" -eq 1 ]; then
        echo -e "\n\e[1;36m[HA Authentication & CTX214822 SSH Key Posture]:\e[0m"
        local iuli_dis=0 sshd_nopw=0 has_comm_key=0
        local sshd_f="" flash_ls="$_NS_ROOT/shell/ls_lRtrp_flash.out"
        [ -r "$_NS_ROOT/nsconfig/sshd_config" ] && sshd_f="$_NS_ROOT/nsconfig/sshd_config"
        [ -z "$sshd_f" ] && [ -r "$_NS_ROOT/etc/sshd_config" ] && sshd_f="$_NS_ROOT/etc/sshd_config"

        [ -n "$CONF" ] && [ -r "$CONF" ] && grep -qiE '\-internaluserlogin[[:space:]]+DISABLED' "$CONF" 2>/dev/null && iuli_dis=1
        [ "$iuli_dis" -eq 0 ] && [ -r "$_NS_ROOT/var/nssynclog/ns_com_cfg.conf" ] && grep -qiE 'internaluserlogin[[:space:]]+DISABLED' "$_NS_ROOT/var/nssynclog/ns_com_cfg.conf" 2>/dev/null && iuli_dis=1
        [ "$iuli_dis" -eq 0 ] && [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ] && grep -qiE 'internaluserlogin:[[:space:]]*DISABLED|internaluserlogin[[:space:]]+DISABLED' "$SHOWCMDS" 2>/dev/null && iuli_dis=1

        if [ -n "$sshd_f" ]; then
            awk '{ sub(/#.*/, ""); if (tolower($1)=="passwordauthentication" && tolower($2)=="no") found=1 } END { exit (found ? 0 : 1) }' "$sshd_f" 2>/dev/null && sshd_nopw=1
        fi
        [ -r "$flash_ls" ] && grep -q "ns_comm_key" "$flash_ls" 2>/dev/null && has_comm_key=1
        [ "$has_comm_key" -eq 0 ] && [ -f "$_NS_ROOT/nsconfig/ssh/ns_comm_key" ] && has_comm_key=1

        if [ "$sshd_nopw" -eq 1 ] || { [ "$iuli_dis" -eq 1 ] && [ "$has_comm_key" -eq 1 ]; }; then
            echo "  Auth Mode : SSH Private-Key HA Auth active (-internaluserlogin DISABLED is required here; do NOT enable it)."
            if [ "$sshd_nopw" -eq 1 ] && [ "$iuli_dis" -eq 0 ]; then
                echo -e "\e[33m  [WARNING] : sshd_config has 'PasswordAuthentication no' while ns.conf lacks 'set ns param -internaluserlogin DISABLED' (CTX214822).\e[0m"
            fi
            if [ -r "$flash_ls" ]; then
                local ctx_issues
                ctx_issues=$(awk '
                    { gsub(/\r/, "") }
                    /^\/flash:/ { sec="flash"; next }
                    /^\/flash\/nsconfig:/ { sec="nsconfig"; has_nsc=1; next }
                    /^\/flash\/nsconfig\/ssh:/ { sec="ssh"; has_ssh=1; next }
                    /^\/flash\// { sec="other"; next }
                    sec=="flash" && $NF ~ /^nsconfig\/?$/ { p_nsc=$1; has_nsc=1 }
                    sec=="nsconfig" && $NF ~ /^ssh\/?$/ { p_ssh=$1; has_ssh=1 }
                    sec=="ssh" && $NF == "authorized_keys" { p_ak=$1 }
                    sec=="ssh" && $NF == "ns_comm_key" { p_ck=$1 }
                    sec=="ssh" && $NF == "ns_comm_key.pub" { p_ckp=$1 }
                    END {
                        if (!has_nsc) print "Missing directory /flash/nsconfig"
                        else if (p_nsc != "" && substr(p_nsc,1,10) != "drwxr-xr-x") print "/flash/nsconfig permissions=" substr(p_nsc,1,10) " (expected drwxr-xr-x)"
                        if (!has_ssh) print "Missing directory /flash/nsconfig/ssh"
                        else if (p_ssh != "" && substr(p_ssh,1,10) != "drwxr-xr-x") print "/flash/nsconfig/ssh permissions=" substr(p_ssh,1,10) " (expected drwxr-xr-x)"
                        if (p_ak == "") print "Missing /flash/nsconfig/ssh/authorized_keys"
                        else if (substr(p_ak,1,10) != "-rw-r--r--") print "authorized_keys permissions=" substr(p_ak,1,10) " (expected -rw-r--r--)"
                        if (p_ck == "") print "Missing /flash/nsconfig/ssh/ns_comm_key"
                        else if (substr(p_ck,1,10) != "-rw-------") print "ns_comm_key permissions=" substr(p_ck,1,10) " (expected -rw-------)"
                        if (p_ckp == "") print "Missing /flash/nsconfig/ssh/ns_comm_key.pub"
                        else if (substr(p_ckp,1,10) != "-rw-r--r--") print "ns_comm_key.pub permissions=" substr(p_ckp,1,10) " (expected -rw-r--r--)"
                    }
                ' "$flash_ls" 2>/dev/null)
                if [ -n "$ctx_issues" ]; then
                    echo -e "\e[31m  [CRITICAL] CTX214822 SSH Key/Directory Findings:\e[0m"
                    echo "$ctx_issues" | sed 's/^/    - /'
                else
                    echo "  CTX214822 : Local key & directory permissions OK (verify keys match peer HA node)."
                fi
            else
                echo "  CTX214822 : shell/ls_lRtrp_flash.out not present to verify /flash/nsconfig/ssh modes."
            fi
        elif [ "$iuli_dis" -eq 1 ]; then
            echo -e "\e[33m  [WARNING] : -internaluserlogin DISABLED is set without SSH key-auth (ns_comm_key / PasswordAuthentication no).\e[0m"
            echo "              Under password-based HA auth this blocks HA sync; verify whether key-auth (CTX214822) was intended."
        else
            echo "  Auth Mode : Standard internal-user password HA auth (-internaluserlogin ENABLED)."
        fi
    fi

    # --- HA Failover Cause Discriminator (Single-Pass over newest ns.log* + messages*) ---
    if [ -d "$_NS_ROOT/var/log" ]; then
        local ha_nsl=() ha_msg=() f
        while IFS= read -r f; do [ -n "$f" ] && ha_nsl+=("$f"); done < <(_ns_collect_logs "$_NS_ROOT/var/log" 3 "ns.log")
        while IFS= read -r f; do [ -n "$f" ] && ha_msg+=("$f"); done < <(_ns_collect_logs "$_NS_ROOT/var/log" 3 "messages")
        if [ ${#ha_nsl[@]} -gt 0 ] || [ ${#ha_msg[@]} -gt 0 ]; then
            local has_syncvlan=0
            [ -n "$CONF" ] && [ -r "$CONF" ] && grep -qi -- "-syncvlan" "$CONF" 2>/dev/null && has_syncvlan=1
            local ha_diag
            ha_diag=$(LC_ALL=C zcat -f "${ha_nsl[@]}" "${ha_msg[@]}" 2>/dev/null | LC_ALL=C awk -v sv="$has_syncvlan" '
                {
                    gsub(/\r/, "")
                    if (index($0, "LOGIN_FAILED") > 0) next
                    is_cmd = (index($0, "CMD_EXECUTED") > 0)
                    if (is_cmd) {
                        if ($0 ~ /Command "start ns migration".*Status "Success"/) { issu++; issu_last = substr($0, 1, 240) }
                        if (tolower($0) ~ /command "force ha failover/) { ffo++; ffo_last = substr($0, 1, 240) }
                        next
                    }
                    if ($0 ~ /STATECHANGE.*remote node.*DOWN/) { r_down++; rd_last = substr($0, 1, 240) }
                    if ($0 ~ /No HA heartbeats|haNoHeartbeats/) { no_hb++; hb_last = substr($0, 1, 240) }
                    if ($0 ~ /STATECHANGE.*remote node.*INIT/ || $0 ~ /InitDueTo RECOVER/) { r_init++; ri_last = substr($0, 1, 240) }
                    if ($0 ~ /pitboss:.*MISSED HEARTBEATS/) { pe_spin++; ps_last = substr($0, 1, 240) }
                    if ($0 ~ /InitDueToRequestFrom HA peer node/) { peer_reinit++ }
                    if ($0 ~ /HA release version mismatch/) { ver_mis++ }
                    if ($0 ~ /platformLicensedThroughput[ \t]*=[ \t]*1([^0-9]|$)/) { thpt1++ }
                }
                END {
                    if (r_down + no_hb + r_init + pe_spin + peer_reinit + issu + ffo + ver_mis + thpt1 == 0) exit
                    if (thpt1 > 0) printf "CRIT|SDX LAS Invalid-Token Throttle: platformLicensedThroughput=1 (%d hit(s)) -- drops inbound HA heartbeats & triggers one-way takeover!\n", thpt1
                    if (issu > 0 && sv == 0) printf "CRIT|Console ISSU Dual-Primary Trap: \"start ns migration\" executed (%d hit(s)) with NO -syncvlan in ns.conf!\n", issu
                    if (r_init > 0 && pe_spin > 0) {
                        printf "WARN|Pegged-PE Self-Recovery (NOT an HA link drop): InitDueTo RECOVER / remote INIT (%d) + pitboss MISSED HEARTBEATS (%d)\n", r_init, pe_spin
                        printf "EVID|%s\n", ps_last
                    }
                    if (r_down > 0 || no_hb > 0) {
                        printf "WARN|Heartbeat / Network Path Loss: remote node DOWN (%d) | No HA heartbeats (%d)\n", r_down, no_hb
                        if (hb_last != "") printf "EVID|%s\n", hb_last
                        else if (rd_last != "") printf "EVID|%s\n", rd_last
                    }
                    if (peer_reinit >= 5) printf "WARN|Peer Re-Init Flood: InitDueToRequestFrom HA peer node (%d hits -- on Azure AN VPX check peer mcevf PCI bus swap!)\n", peer_reinit
                    if (ffo > 0) printf "INFO|Manual Forced Failover(s) logged: %d (%s)\n", ffo, ffo_last
                    if (ver_mis > 0) printf "INFO|Mixed-Build HA Sync Auto-Disabled (%d hit(s)) -- secondary vServers showing DOWN mid-upgrade is expected until builds match.\n", ver_mis
                }
            ')
            if [ -n "$ha_diag" ]; then
                echo -e "\n\e[1;36m[HA Failover Cause Discriminator (newest ns.log* / messages*)]:\e[0m"
                while IFS='|' read -r sev msg; do
                    case "$sev" in
                        CRIT) echo -e "\e[31m  [CRITICAL] $msg\e[0m" ;;
                        WARN) echo -e "\e[33m  [CAUSE]    $msg\e[0m" ;;
                        INFO) echo -e "  [NOTE]     $msg" ;;
                        EVID) echo "             Sample: $msg" ;;
                    esac
                done <<< "$ha_diag"
            fi
        fi
    fi
}

# --------------------------------------------------------------------
# 3. LICENSE AUDIT WITH .laslicinfo JSON DECODER & LAS CERT CHECK (nslic)
# --------------------------------------------------------------------

# --------------------------------------------------------------------
# 3b. GSLB & MEP SYNC AUDITOR (nsgslb)
# --------------------------------------------------------------------
nsgslb() {
    local filter=""
    local PART=""
    local CONF_OVERRIDE=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsgslb [-a|-A|-c <file>|-C|-p <partition>] [filter]"
                echo ""
                echo "What it does:"
                echo "  Audits GSLB Sites, vServers, Services, Site-IP -mgmtAccess posture, source-IP"
                echo "  whitelisting datasets, nsgslbautosync errors, and live MEP/sync status from"
                echo "  ns.conf, shell/gslb_running_config.conf, showcmds.txt, and var/netscaler/gslb*."
                echo ""
                echo "Options:"
                echo "  -a, --all-configs      Compare GSLB config across ALL configs found in bundle."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Inspect a specific ns.conf / archived config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in bundle."
                echo "  -p <partition>         Inspect nsconfig/partitions/<partition>/ns.conf."
                return 0
                ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           CONF_OVERRIDE="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            *)                     [ -z "$filter" ] && { filter="$1"; PASS_ARGS+=("$1"); }; shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nsgslb "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local gconf="" base_conf=""
    if [ -n "$CONF_OVERRIDE" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsgslb" || return 1; fi
        [ -r "$CONF_OVERRIDE" ] || { echo "[ERROR] Cannot read config file: $CONF_OVERRIDE"; return 1; }
        gconf="$CONF_OVERRIDE"
        base_conf="$CONF_OVERRIDE"
    else
        _ns_ctx || return 1
        base_conf="${_NS_CONF:-}"
        if [ "$PICK_CONF" -eq 1 ]; then
            gconf=$(_ns_pick_config "$_NS_ROOT") || return 1
            base_conf="$gconf"
        elif [ -n "$PART" ]; then
            gconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
            [ -r "$gconf" ] || { echo "[ERROR] Partition ns.conf not found: $gconf"; return 1; }
            base_conf="$gconf"
        elif [ -s "$_NS_ROOT/shell/gslb_running_config.conf" ]; then
            gconf="$_NS_ROOT/shell/gslb_running_config.conf"
        elif [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
            gconf="$_NS_CONF"
        fi
    fi

    {
        if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ]; then
            echo -e "\n\e[1m=======================================================================\e[0m"
            echo -e "\e[1m  GSLB & MEP SYNC AUDIT [${_NS_TYPE:-CONFIG}]\e[0m"
            echo -e "\e[1m=======================================================================\e[0m"
        fi

        echo -e "\n\e[1;36m[1. GSLB Config Summary]:\e[0m"
        if [ -n "$gconf" ] && [ -r "$gconf" ]; then
            echo "  [Source]: $gconf"
            local g_sites g_vs g_svc g_bind
            g_sites=$(grep -iE '^add gslb site ' "$gconf" 2>/dev/null | grep -i -- "${filter:-.}")
            g_vs=$(grep -iE '^add gslb vserver ' "$gconf" 2>/dev/null | grep -i -- "${filter:-.}")
            g_svc=$(grep -iE '^add gslb service ' "$gconf" 2>/dev/null | grep -i -- "${filter:-.}")
            g_bind=$(grep -iE '^bind gslb vserver ' "$gconf" 2>/dev/null | grep -i -- "${filter:-.}")
            if [ -z "$g_sites" ] && [ -z "$g_vs" ] && [ -z "$g_svc" ] && [ -z "$g_bind" ]; then
                echo "  -> No GSLB sites, vServers, or services configured."
            else
                [ -n "$g_sites" ] && { echo "  [Sites]:"; echo "$g_sites" | sed 's/^/    /'; }
                [ -n "$g_vs" ]    && { echo "  [vServers]:"; echo "$g_vs" | sed 's/^/    /'; }
                [ -n "$g_svc" ]   && { echo "  [Services]:"; echo "$g_svc" | head -n 25 | sed 's/^/    /'; }
                [ -n "$g_bind" ]  && { echo "  [Bindings]:"; echo "$g_bind" | head -n 25 | sed 's/^/    /'; }

                local ip_chk_f="${base_conf:-$gconf}"
                [ ! -r "$ip_chk_f" ] && ip_chk_f="$gconf"
                local gslb_posture
                gslb_posture=$(awk '
                    '"$_NS_AWK_PARSE_TOKENS"'
                    {
                        gsub(/\r/, ""); ln = $0
                        if (ln ~ /^[ \t]*(#|$)/) next
                        nt = parse_tokens(ln, t)
                        if (nt < 3) next
                        if (t[1]=="add" && t[2]=="ns" && t[3]=="ip" && nt >= 5) {
                            owned_ip[t[4]] = 1
                            if (tolower(ln) ~ /-mgmtaccess[ \t]+enabled/) mgmt_on[t[4]] = 1
                        }
                        if (t[1]=="set" && t[2]=="ns" && t[3]=="ip" && nt >= 4) {
                            if (tolower(ln) ~ /-mgmtaccess[ \t]+enabled/) mgmt_on[t[4]] = 1
                        }
                        if (t[1]=="add" && t[2]=="gslb" && t[3]=="site" && nt >= 5) {
                            site_ip[t[4]] = t[5]
                        }
                        if (t[1]=="set" && t[2]=="gslb" && t[3]=="parameter" && tolower(ln) ~ /-sourceipwhitelisting[ \t]+enabled/) {
                            wl_on = 1
                        }
                        if (t[1]=="bind" && t[2]=="policy" && t[3]=="dataset" && nt >= 5 && t[4] ~ /^gslbSourceIPWhitelistingV[46]$/) {
                            wl_cnt++
                        }
                        if (t[1]=="bind" && t[2]=="dataset" && nt >= 4 && t[3] ~ /^gslbSourceIPWhitelistingV[46]$/) {
                            wl_cnt++
                        }
                    }
                    END {
                        for (s in site_ip) {
                            ip = site_ip[s]
                            if ((ip in owned_ip) && !(ip in mgmt_on)) {
                                printf "WARN|Local GSLB site %s IP (%s) is missing -mgmtAccess ENABLED on add/set ns ip (blocks GSLB config sync; sync sources from NSIP over TCP 3008/3010/22)\n", s, ip
                            }
                        }
                        if (wl_on && wl_cnt + 0 == 0) {
                            printf "CRIT|GSLB -sourceIPWhitelisting ENABLED with 0 entries bound to gslbSourceIPWhitelistingV4/V6 (breaks both MEP and sync)!\n"
                        }
                    }
                ' "$ip_chk_f" "$gconf" 2>/dev/null)
                if [ -n "$gslb_posture" ]; then
                    echo "  [GSLB Sync & Whitelist Checks]:"
                    while IFS='|' read -r gsev gmsg; do
                        [ "$gsev" = "CRIT" ] && echo -e "\e[31m    [CRITICAL] $gmsg\e[0m" || echo -e "\e[33m    [WARNING]  $gmsg\e[0m"
                    done <<< "$gslb_posture"
                fi
            fi
        else
            echo "  -> No ns.conf or gslb_running_config.conf found."
        fi

        if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ]; then
            echo -e "\n\e[1;36m[2. Live GSLB & MEP State (showcmds.txt)]:\e[0m"
            if [ -n "${_NS_SHOWCMDS:-}" ] && [ -r "$_NS_SHOWCMDS" ]; then
                local gs_out gsync_out
                gs_out=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show gslb site" | head -n 40)
                [ -n "$gs_out" ] && echo "$gs_out" | sed 's/^/  /' || echo "  -> 'show gslb site' section not present in showcmds.txt."
                gsync_out=$(_ns_showcmd_section "$_NS_SHOWCMDS" "show gslb syncStatus" | head -n 25)
                [ -n "$gsync_out" ] && { echo "  [show gslb syncStatus]:"; echo "$gsync_out" | sed 's/^/    /'; }
            else
                echo "  -> showcmds.txt not found (static backup/ns.conf)."
            fi

            if [ -n "${_NS_ROOT:-}" ] && [ -d "$_NS_ROOT/var/log" ]; then
                local gslb_nsl=() gf
                while IFS= read -r gf; do [ -n "$gf" ] && gslb_nsl+=("$gf"); done < <(_ns_collect_logs "$_NS_ROOT/var/log" 3 "ns.log")
                if [ ${#gslb_nsl[@]} -gt 0 ]; then
                    local gsync_err
                    gsync_err=$(LC_ALL=C zgrep -HinE "nsgslbautosync.*(error|invalid|timeout|abort|unable|fail)" "${gslb_nsl[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 8)
                    if [ -n "$gsync_err" ]; then
                        echo -e "\n\e[33m  [nsgslbautosync Failures in ns.log* (Note: sync sources from NSIP->SiteIP TCP 3008/3010/22; MEP uses TCP 3009/3011)]:\e[0m"
                        echo "$gsync_err" | sed 's/^/    /'
                    fi
                fi
            fi

            if [ -n "${_NS_ROOT:-}" ] && { [ -s "$_NS_ROOT/var/netscaler/gslb/error" ] || [ -s "$_NS_ROOT/var/netscaler/gslb_sync/status" ] || [ -s "$_NS_ROOT/var/netscaler/gslb/periodic_sync.log" ]; }; then
                echo -e "\n\e[1;36m[3. Extra Collected GSLB Sync Files (var/netscaler/gslb*)]:\e[0m"
                [ -s "$_NS_ROOT/var/netscaler/gslb/error" ] && { echo -e "\e[31m  [var/netscaler/gslb/error]:\e[0m"; tail -n 20 "$_NS_ROOT/var/netscaler/gslb/error" 2>/dev/null | sed 's/^/    /'; }
                [ -s "$_NS_ROOT/var/netscaler/gslb_sync/status" ] && { echo "  [var/netscaler/gslb_sync/status]:"; tail -n 20 "$_NS_ROOT/var/netscaler/gslb_sync/status" 2>/dev/null | sed 's/^/    /'; }
                [ -s "$_NS_ROOT/var/netscaler/gslb/periodic_sync.log" ] && { echo "  [var/netscaler/gslb/periodic_sync.log (last 15 lines)]:"; tail -n 15 "$_NS_ROOT/var/netscaler/gslb/periodic_sync.log" 2>/dev/null | sed 's/^/    /'; }
            fi
        fi
        echo ""
    } | _nspage
}

_ns_parse_laslicinfo() {
    local f="$1"
    [ -r "$f" ] && [ -s "$f" ] || return 1

    if _have jq; then
        local ccid orgid
        ccid=$(jq -r '.customer.ccid // "N/A"' "$f" 2>/dev/null)
        orgid=$(jq -r '.customer.orgid // "N/A"' "$f" 2>/dev/null)
        echo "  Customer CCID : $ccid  |  Org ID: $orgid"
        jq -r '(.activation_info // [])[] | "  Activation    : PEM=\(.pem // "N/A") | Build=\(.lsbuild // "N/A") | Type=\(.activationtype // "N/A") | Host=\(.hostname // "N/A")\n                  ActivationID=\(.activationid // "N/A") | LSGUID=\(.lsguid // .lsid // "N/A")"' "$f" 2>/dev/null
    else
        # Pure-shell portable awk JSON extractor (handles multi-line & single-line JSON, zero jq needed)
        awk '
            function getk(s, key,    re, v) {
                re = "\"" key "\"[ \t]*:[ \t]*\"[^\"]*\""
                if (match(s, re)) {
                    v = substr(s, RSTART, RLENGTH)
                    sub(/^[^:]*:[ \t]*"/, "", v)
                    sub(/"$/, "", v)
                    return v
                }
                re = "\"" key "\"[ \t]*:[ \t]*[0-9A-Za-z._-]+"
                if (match(s, re)) {
                    v = substr(s, RSTART, RLENGTH)
                    sub(/^[^:]*:[ \t]*/, "", v)
                    return v
                }
                return ""
            }
            {
                gsub(/\r/, "")
                v = getk($0, "ccid"); if (v != "") ccid = v
                v = getk($0, "orgid"); if (v != "") orgid = v
                v = getk($0, "pem"); if (v != "") { n++; pem[n] = v }
                v = getk($0, "lsbuild"); if (v != "") { if (n==0) n=1; lsb[n] = v }
                v = getk($0, "activationtype"); if (v != "") { if (n==0) n=1; atype[n] = v }
                v = getk($0, "hostname"); if (v != "") { if (n==0) n=1; hname[n] = v }
                v = getk($0, "activationid"); if (v != "") { if (n==0) n=1; aid[n] = v }
                v = getk($0, "lsguid"); if (v != "") { if (n==0) n=1; lsg[n] = v }
                v = getk($0, "lsid"); if (v != "") { if (n==0) n=1; lsid[n] = v }
            }
            END {
                printf "  Customer CCID : %s  |  Org ID: %s\n", (ccid ? ccid : "N/A"), (orgid ? orgid : "N/A")
                for (i = 1; i <= n; i++) {
                    g = lsg[i] ? lsg[i] : (lsid[i] ? lsid[i] : "N/A")
                    printf "  Activation #%d : PEM=%s | Build=%s | Type=%s | Host=%s\n", i, (pem[i]?pem[i]:"N/A"), (lsb[i]?lsb[i]:"N/A"), (atype[i]?atype[i]:"N/A"), (hname[i]?hname[i]:"N/A")
                    printf "                  ActivationID=%s | LSGUID=%s\n", (aid[i]?aid[i]:"N/A"), g
                }
            }
        ' "$f" 2>/dev/null
    fi
}

nslic() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nslic"
            echo ""
            echo "What it does:"
            echo "  Performs a full Licensing & LAS (License Activation Service) audit:"
            echo "    1. Live status from showcmds.txt (license, licenseparameters, licenseservers, laslicense)."
            echo "    2. Decodes nsconfig/license/.laslicinfo JSON + JWT exp timestamps & las_cert.pem expiry."
            echo "    3. Flags legacy .lic files AND compares perpetual .lic SA Dates (YYYY.MMDD) against"
            echo "       13.1-60.x+ / 14.1-51.x+ / 13.1-FIPS-37.250+ Build Burn-In Dates (post-upgrade unlicensed tell)."
            echo "    4. Scans logs for expiry/grace, LAS auto-reboot (nscfe_licenseexp_timer_handler), and"
            echo "       SDX SVM invalid-token throttle (platformLicensedThroughput = 1)."
            return 0
            ;;
    esac

    _ns_ctx || return 1
    echo -e "\n\e[1m=== [LICENSE AUDIT (LAS JSON, SA-DATE vs BID & CERTS)] ===\e[0m"
    local SHOWCMDS="$_NS_SHOWCMDS"
    local lic_dir="$_NS_ROOT/nsconfig/license"

    if [ -n "$SHOWCMDS" ] && grep -qi "show ns license" "$SHOWCMDS" 2>/dev/null; then
        echo -e "\n\e[1;36m[1. Live License Output (showcmds.txt)]:\e[0m"
        echo "  [show ns license]:"
        local lic_blk
        lic_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ns license")
        [ -n "$lic_blk" ] && echo "$lic_blk" | head -n 35 | sed 's/^/    /' || echo "    -> Section empty."

        local lic_p_blk
        lic_p_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ns licenseparameters")
        if [ -n "$lic_p_blk" ]; then
            echo "  [show ns licenseparameters]:"
            echo "$lic_p_blk" | head -n 15 | sed 's/^/    /'
        fi

        local lic_s_blk
        lic_s_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ns licenseservers")
        [ -z "$lic_s_blk" ] && lic_s_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ns licenseserver")
        if [ -n "$lic_s_blk" ]; then
            echo "  [show ns licenseserver(s)]:"
            echo "$lic_s_blk" | head -n 15 | sed 's/^/    /'
        fi

        local lic_las_blk
        lic_las_blk=$(_ns_showcmd_section "$SHOWCMDS" "show ns laslicense")
        if [ -n "$lic_las_blk" ]; then
            echo "  [show ns laslicense]:"
            echo "$lic_las_blk" | head -n 15 | sed 's/^/    /'
            local dte
            dte=$(echo "$lic_las_blk" | awk -F':' 'tolower($1) ~ /daystoexpiration/ { gsub(/[^0-9-]/, "", $2); print $2; exit }')
            if [ -n "$dte" ] && [ "$dte" -le 30 ] 2>/dev/null; then
                echo -e "\e[31m    -> [CRITICAL] LAS DaysToExpiration is $dte day(s) (appliance reboots unlicensed on expiry)!\e[0m"
            fi
        fi
    else
        echo " -> No showcmds.txt found in bundle to extract live license status."
    fi

    echo -e "\n\e[1;36m[2. LAS Entitlement & Mode (nsconfig/license/)]:\e[0m"
    if [ -d "$lic_dir" ]; then
        local las_mode="Not detected"
        if [ -f "$lic_dir/adm_jwt" ] || [ -f "$lic_dir/comp_jwt" ] || [ -f "$lic_dir/ent_jwt" ]; then
            las_mode="Online LAS (JWT tokens present)"
        fi
        if [ -f "$lic_dir/offline_activation_blob" ] || [ -f "$lic_dir/offline_signdata" ]; then
            if [ "$las_mode" = "Not detected" ]; then
                las_mode="Offline LAS (offline_activation_blob / offline_signdata)"
            else
                las_mode="$las_mode + Offline LAS blobs present"
            fi
        fi
        echo "  LAS Mode      : $las_mode"

        if [ -r "$lic_dir/.laslicinfo" ]; then
            _ns_parse_laslicinfo "$lic_dir/.laslicinfo"
        else
            echo "  .laslicinfo   : Not found."
        fi

        local jwt_f
        for jwt_f in "$lic_dir"/*_jwt; do
            [ -s "$jwt_f" ] || continue
            local mid payload exp_val
            mid=$(awk -F'.' 'NF>=2 { gsub(/\r|\n| /, "", $2); print $2; exit }' "$jwt_f" 2>/dev/null)
            if [ -n "$mid" ] && _have openssl; then
                mid=$(echo "$mid" | tr '_-' '/+')
                case $(( ${#mid} % 4 )) in
                    2) mid="${mid}==" ;;
                    3) mid="${mid}=" ;;
                esac
                payload=$(printf '%s' "$mid" | openssl base64 -d -A 2>/dev/null)
                exp_val=$(echo "$payload" | grep -oE '"exp"[[:space:]]*:[[:space:]]*[0-9]{9,11}' | grep -oE '[0-9]+' | head -n 1)
                [ -n "$exp_val" ] && echo "  JWT Expiry    : $(basename "$jwt_f") -> $(_ns_epoch_to_date "$exp_val") (UTC)"
            fi
        done

        if [ -d "$lic_dir/las_key_pair" ]; then
            echo "  las_key_pair  : Present ($(ls -1 "$lic_dir/las_key_pair" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')) [Full Backup]"
        fi
        if [ -s "$lic_dir/xml/report.xml" ]; then
            local rpt_line
            rpt_line=$(grep -iEo '<(status|license|edition|expir|error|message)[^>]*>[^<]+' "$lic_dir/xml/report.xml" 2>/dev/null | head -n 4 | tr '\n' ' ')
            [ -n "$rpt_line" ] && echo "  xml/report    : $rpt_line [Full Backup]" || echo "  xml/report    : Present ($lic_dir/xml/report.xml)"
        fi

        if [ -s "$lic_dir/las_cert.pem" ]; then
            if _have openssl; then
                local cert_dates las_exp_tag=""
                cert_dates=$(openssl x509 -in "$lic_dir/las_cert.pem" -noout -dates -subject 2>/dev/null | tr '\n' ' ' | tr -s '[:space:]' ' ')
                if [ -n "$cert_dates" ]; then
                    if ! openssl x509 -in "$lic_dir/las_cert.pem" -noout -checkend 0 >/dev/null 2>&1; then
                        las_exp_tag=" [EXPIRED!]"
                    elif ! openssl x509 -in "$lic_dir/las_cert.pem" -noout -checkend 2592000 >/dev/null 2>&1; then
                        las_exp_tag=" [EXPIRING <30 DAYS]"
                    else
                        las_exp_tag=" [VALID]"
                    fi
                    echo "  las_cert.pem  :${las_exp_tag} $cert_dates"
                else
                    echo "  las_cert.pem  : Present (could not decode PEM with openssl)."
                fi
            else
                echo "  las_cert.pem  : Present (openssl not installed to decode expiry)."
            fi
        fi
    else
        echo " -> nsconfig/license/ directory not found."
    fi

    echo -e "\n\e[1;36m[3. Legacy .lic & Perpetual SA-Date vs Build Burn-In-Date Check]:\e[0m"
    local lic_list=() lf_item
    while IFS= read -r lf_item; do [ -n "$lf_item" ] && lic_list+=("$lf_item"); done < <(find "$_NS_ROOT" -maxdepth 4 -path "*/nsconfig/license/*" -name "*.lic" 2>/dev/null)
    if [ ${#lic_list[@]} -gt 0 ]; then
        echo -e "\e[33m  [WARNING]: Legacy .lic file(s) found in nsconfig/license/. Deprecated (file-based EOL April 15, 2026) and may conflict with LAS!\e[0m"
        ls -lah "${lic_list[@]}" 2>/dev/null | sed 's/^/    /'
        if type _ns_parse_ver_build >/dev/null 2>&1; then
            local vb_str br bmaj bmin bfips
            vb_str=$(_ns_parse_ver_build "" "${_NS_CONF:-}" "${SHOWCMDS:-}")
            if [ -n "$vb_str" ]; then
                IFS='|' read -r br bmaj bmin bfips _ <<< "$vb_str"
                local bid_num=0 bid_lbl=""
                if [ "$br" = "14.1" ]; then
                    if [ "$bmaj" -gt 60 ] || { [ "$bmaj" -eq 60 ] && [ "$bmin" -ge 52 ]; }; then bid_num=20251203; bid_lbl="2025.1203+"
                    elif [ "$bmaj" -gt 56 ] || { [ "$bmaj" -eq 56 ] && [ "$bmin" -ge 74 ]; }; then bid_num=20251109; bid_lbl="2025.1109"
                    elif [ "$bmaj" -gt 51 ] || { [ "$bmaj" -eq 51 ] && [ "$bmin" -ge 72 ]; }; then bid_num=20250902; bid_lbl="2025.0902"
                    fi
                elif [ "$br" = "13.1" ] && [ "${bfips:-0}" -eq 1 ]; then
                    if [ "$bmaj" -gt 37 ] || { [ "$bmaj" -eq 37 ] && [ "$bmin" -ge 255 ]; }; then bid_num=20251202; bid_lbl="2025.1202+"
                    elif [ "$bmaj" -eq 37 ] && [ "$bmin" -ge 250 ]; then bid_num=20251031; bid_lbl="2025.1031"
                    fi
                elif [ "$br" = "13.1" ]; then
                    if [ "$bmaj" -gt 61 ] || { [ "$bmaj" -eq 61 ] && [ "$bmin" -ge 25 ]; }; then bid_num=20251127; bid_lbl="2025.1127+"
                    elif [ "$bmaj" -gt 60 ] || { [ "$bmaj" -eq 60 ] && [ "$bmin" -ge 32 ]; }; then bid_num=20251031; bid_lbl="2025.1031"
                    fi
                fi
                local max_sa
                max_sa=$(awk '
                    /^(INCREMENT|FEATURE)[ \t]/ {
                        for (i=1; i<=NF; i++) {
                            if ($i ~ /^20[0-9][0-9]\.[0-1][0-9][0-3][0-9]$/) {
                                v = $i; sub(/\./, "", v); vn = v + 0
                                if (vn > mx) { mx = vn; mxs = $i }
                            }
                        }
                    }
                    END { if (mx > 0) printf "%d|%s\n", mx, mxs }
                ' "${lic_list[@]}" 2>/dev/null)
                if [ -n "$max_sa" ]; then
                    local sa_num="${max_sa%%|*}" sa_str="${max_sa#*|}"
                    echo "  Max .lic SA   : $sa_str${bid_lbl:+ | Build Burn-In Floor: >= $bid_lbl}"
                    if [ "$bid_num" -gt 0 ] && [ "$bid_num" -gt "$sa_num" ]; then
                        echo -e "\e[31m  [CRITICAL]    : Build Burn-In Date ($bid_lbl) exceeds perpetual .lic SA Date ($sa_str) -- appliance boots UNLICENSED until updated license/LAS is applied!\e[0m"
                    fi
                fi
            fi
        fi
    else
        echo " -> Clean (No legacy .lic files found)."
    fi

    echo -e "\n\e[1;36m[4. Log Warnings (Expiration / LAS Auto-Reboot / SDX 1-Mbps Throttle -- newest logs)]:\e[0m"
    if [ -d "$_NS_ROOT/var/log" ]; then
        _ns_spin_start "nslic: scanning newest messages/ns.log/license logs"
        local lic_files=() lcf
        while IFS= read -r lcf; do [ -n "$lcf" ] && lic_files+=("$lcf"); done < <(_ns_collect_logs "$_NS_ROOT/var/log" 3 "messages" "ns.log" "license.log" "ctxslsboc.log")
        local LIC_WARN=""
        if [ ${#lic_files[@]} -gt 0 ]; then
            LIC_WARN=$(LC_ALL=C zgrep -HinE "grace period|license.*expired|nscfe_licenseexp_timer_handler|platformLicensedThroughput[[:space:]]*=[[:space:]]*1([^0-9]|$)|maximum.*limit|(^|[^a-zA-Z0-9_])las([^a-zA-Z0-9_]|$).*(fail|error|expired|denied)|las_activation|activation.*fail" "${lic_files[@]}" 2>/dev/null | LC_ALL=C grep -ivE "LOGIN_FAILED|CMD_EXECUTED|objectClass=" | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 12)
        fi
        _ns_spin_stop
        if [ -n "$LIC_WARN" ]; then
            echo "$LIC_WARN" | sed 's/^/  /'
            echo "$LIC_WARN" | grep -qi "nscfe_licenseexp_timer_handler.*Rebooting" && echo -e "\e[31m  -> [CRITICAL] LAS blob/contract expiry triggered an automatic unlicensed system reboot!\e[0m"
            echo "$LIC_WARN" | grep -qiE "platformLicensedThroughput[[:space:]]*=[[:space:]]*1([^0-9]|$)" && echo -e "\e[31m  -> [CRITICAL] platformLicensedThroughput = 1 detected (host SDX SVM invalidated LAS token & throttled VPX to 1 Mbps)!\e[0m"
        else
            echo " -> No expiration/grace/LAS failure warnings found in logs."
        fi
    else
        echo " -> No var/log directory found."
    fi
}

# --------------------------------------------------------------------
# 4. 3-MODE CONFIG COMPARER (nsdiff -- ZERO BACKSLASH CONTINUATIONS)
# --------------------------------------------------------------------
nsdiff() {
    case "$1" in
        -h|--help)
            echo "Usage: nsdiff [-q | -f | <fileA> <fileB>]"
            echo ""
            echo "What it does:"
            echo "  Compares NetScaler configuration files with firmware version, saved/mtime"
            echo "  timestamps, and colorized unified diff totals (+added / -removed)."
            echo ""
            echo "Modes:"
            echo "  nsdiff                 Interactive 2-step config picker (Saved ns.conf &"
            echo "                         Running config pinned at top; UPGRADE/NEW/OLD tagged)."
            echo "  nsdiff -q, --quick     1-line non-interactive drift summary (Saved vs Running)."
            echo "  nsdiff -f, --full      Full non-interactive Saved vs Running diff (used by nsdeep)."
            echo "  nsdiff <fileA> <fileB> Direct colorized unified diff between any two files."
            echo ""
            echo "Examples:"
            echo "  nsdiff                 -> Pick any two ns.conf/running/upgrade backups to diff"
            echo "  nsdiff -q              -> Fast unsaved config drift check"
            echo "  nsdiff -f              -> Dump complete Saved vs Running diff without prompts"
            return 0
            ;;
    esac

    local root="."
    if [ -n "$1" ] && [ -n "$2" ] && [[ "$1" != -* ]] && [[ "$2" != -* ]]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsdiff" || return 1; fi
        root="$PWD"
    else
        _ns_ctx || return 1
        root="${_NS_ROOT:-.}"
    fi

    # Internal helper: classify Saved vs Running diff into Structural (+new/-removed commands) vs Param-only defaults
    _nsdiff_classify() {
        local base_f="$1" tgt_f="$2"
        awk '
            function cmd_key(line,    n, a, k) {
                gsub(/^[ \t]+|[ \t]+$/, "", line)
                if (line == "" || line ~ /^#/) return ""
                n = split(line, a, /[ \t]+/)
                if (n >= 4 && (a[1]=="add" || a[1]=="set" || a[1]=="bind" || a[1]=="unbind" || a[1]=="enable" || a[1]=="disable" || a[1]=="link") && (a[2]=="lb" || a[2]=="cs" || a[2]=="vpn" || a[2]=="ssl" || a[2]=="ns" || a[2]=="ha" || a[2]=="authentication" || a[2]=="gslb" || a[2]=="appfw" || a[2]=="rewrite" || a[2]=="responder" || a[2]=="system" || a[2]=="audit" || a[2]=="dns" || a[2]=="aaa")) {
                    k = a[1] " " a[2] " " a[3] " " a[4]
                } else if (n >= 3) {
                    k = a[1] " " a[2] " " a[3]
                } else {
                    k = line
                }
                return k
            }
            NR == FNR {
                gsub(/\r/, "")
                if ($0 ~ /^[ \t]*(#|$)/ || $0 ~ /^[ \t]*Done[ \t]*$/) next
                s_exact[$0] = 1
                k = cmd_key($0)
                if (k != "") s_key[k] = 1
                s_lines[++sn] = $0
                next
            }
            {
                gsub(/\r/, "")
                if ($0 ~ /^[ \t]*(#|$)/ || $0 ~ /^[ \t]*Done[ \t]*$/) next
                r_exact[$0] = 1
                k = cmd_key($0)
                if (k != "") r_key[k] = 1
                r_lines[++rn] = $0
            }
            END {
                s_add = 0; s_rem = 0; p_mod = 0
                for (i = 1; i <= rn; i++) {
                    ln = r_lines[i]
                    if (!(ln in s_exact)) {
                        k = cmd_key(ln)
                        if (k != "" && (k in s_key)) { p_mod++ }
                        else { s_add++; add_list[s_add] = ln }
                    }
                }
                for (i = 1; i <= sn; i++) {
                    ln = s_lines[i]
                    if (!(ln in r_exact)) {
                        k = cmd_key(ln)
                        if (k == "" || !(k in r_key)) { s_rem++; rem_list[s_rem] = ln }
                    }
                }
                printf "STATS|%d|%d|%d\n", s_add, s_rem, p_mod
                for (i = 1; i <= s_add; i++) printf "ADD|%s\n", add_list[i]
                for (i = 1; i <= s_rem; i++) printf "REM|%s\n", rem_list[i]
            }
        ' "$base_f" "$tgt_f" 2>/dev/null
    }

    # --- QUICK MODE (-q): Saved vs Running 1-line summary (filters ns_running_config explicit defaults) ---
    if [ "$1" = "-q" ] || [ "$1" = "--quick" ]; then
        local saved="${_NS_CONF:-}"
        [ -z "$saved" ] && saved=$(find "$root" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | head -n 1)
        local run
        run=$(find "$root" -maxdepth 3 -type f \( -iname "*ns_running_config.conf*" -o -iname "*runningconfig*.txt" \) 2>/dev/null | head -n 1)

        if [ -z "$saved" ] || [ -z "$run" ]; then
            echo "Skipped (could not find both saved ns.conf and running config)"
            return 1
        fi

        local ts_state="unknown"
        if [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ]; then
            local t_chg t_sav
            t_chg=$(grep -i "Last Config Changed Time" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
            t_sav=$(grep -i "Last Config Saved Time" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
            if [ -n "$t_chg" ] && [ -n "$t_sav" ]; then
                ts_state=$(_ns_time_compare "$t_chg" "$t_sav")
            fi
        fi

        local stats_line s_add s_rem p_mod
        stats_line=$(_nsdiff_classify "$saved" "$run" | grep "^STATS|" | head -n 1)
        unset -f _nsdiff_classify
        IFS='|' read -r _ s_add s_rem p_mod <<< "$stats_line"
        s_add=${s_add:-0}; s_rem=${s_rem:-0}; p_mod=${p_mod:-0}

        if [ "$s_add" -eq 0 ] && [ "$s_rem" -eq 0 ] && [ "$p_mod" -eq 0 ]; then
            echo "OK (Saved and running configs are identical)"
            return 0
        elif [ "$ts_state" = "saved" ]; then
            echo "OK (Last Config Saved >= Changed time in showcmds.txt; ${s_add}/${s_rem}/${p_mod} raw diffs are ns_running_config explicit defaults)"
            return 0
        elif [ "$ts_state" = "unsaved" ]; then
            echo "[WARNING] Unsaved config drift (Last Config Saved < Changed; +${s_add} new / -${s_rem} removed / ~${p_mod} modified parameter lines -- run 'nsdiff' to inspect)"
            return 2
        elif [ "$s_add" -eq 0 ] && [ "$s_rem" -eq 0 ]; then
            echo "OK / INFO (No added/removed commands; ${p_mod} existing object line(s) differ only in parameters -- likely ns_running_config explicit defaults)"
            return 0
        else
            echo "[WARNING] Unsaved config drift (+${s_add} new / -${s_rem} removed commands; ${p_mod} parameter-only diffs -- run 'nsdiff' to inspect)"
            return 2
        fi
    fi

    local f1="" f2=""
    local non_interactive=0
    local backup_hist_mode=0

    # --- FULL NON-INTERACTIVE MODE (-f): Saved vs Running (or Backup ns.conf.0 -> ns.conf) ---
    if [ "$1" = "-f" ] || [ "$1" = "--full" ]; then
        non_interactive=1
        f1="${_NS_CONF:-}"
        [ -z "$f1" ] && f1=$(find "$root" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | head -n 1)
        f2=$(find "$root" -maxdepth 3 -type f \( -iname "*ns_running_config.conf*" -o -iname "*runningconfig*.txt" \) 2>/dev/null | head -n 1)
        if [ -n "$f1" ] && [ -z "$f2" ]; then
            # Full Backup or config-history mode: diff ns.conf.0 (or latest ns.conf.NS*) -> ns.conf
            local cand_base=""
            [ -r "$(dirname "$f1")/ns.conf.0" ] && cand_base="$(dirname "$f1")/ns.conf.0"
            if [ -z "$cand_base" ]; then
                cand_base=$(find "$(dirname "$f1")" -maxdepth 1 -type f -name "ns.conf.NS*" 2>/dev/null | _ns_sort_v | tail -n 1)
            fi
            if [ -n "$cand_base" ]; then
                f2="$f1"
                f1="$cand_base"
                backup_hist_mode=1
            fi
        fi
        if [ -z "$f1" ] || [ -z "$f2" ]; then
            echo " -> Skipped: Could not find two comparable configs (Saved + Running, or ns.conf.0 + ns.conf) under $root."
            return 1
        fi
    elif [ -n "$1" ] && [ -n "$2" ]; then
        # Direct file-vs-file OR bundle-dir-vs-bundle-dir comparison (auto-resolves nsconfig/ns.conf)
        f1="$1"
        f2="$2"
        if [ -d "$f1" ]; then
            local r1
            r1=$(find "$f1" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | head -n 1)
            [ -n "$r1" ] && f1="$r1"
        fi
        if [ -d "$f2" ]; then
            local r2
            r2=$(find "$f2" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | head -n 1)
            [ -n "$r2" ] && f2="$r2"
        fi
        [ -r "$f1" ] || { echo "[ERROR] Cannot read: $f1"; return 1; }
        [ -r "$f2" ] || { echo "[ERROR] Cannot read: $f2"; return 1; }
    else
        # --- INTERACTIVE 2-STEP PICKER (SAVED & RUNNING PINNED TO TOP) ---
        local raw_ordered=()
        local f

        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f -path "*/nsconfig/ns.conf" 2>/dev/null | sort)
        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f \( -iname "*ns_running_config.conf*" -o -iname "*runningconfig*.txt" \) 2>/dev/null | sort)
        while IFS= read -r f; do [ -n "$f" ] && raw_ordered+=("$f"); done < <(find "$root" -maxdepth 3 -type f \( -path "*/nsconfig/ns.conf.*" -o -path "*/nsconfig/*unified*.conf*" \) 2>/dev/null | _ns_sort_v)

        local configs=() vers=() times=() sizes=() tags=() rels=()
        local seen="|"
        local c_ver c_ts c_sz c_tag
        for f in "${raw_ordered[@]}"; do
            [ -r "$f" ] || continue
            case "$seen" in *"|$f|"*) continue ;; esac
            seen="${seen}${f}|"
            configs+=("$f")

            c_ver=$(head -n 5 "$f" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r' | xargs)
            [ -z "$c_ver" ] && c_ver="Version N/A"
            vers+=("$c_ver")

            c_ts=$(head -n 5 "$f" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r' | xargs)
            if [ -n "$c_ts" ]; then
                c_ts="$c_ts (saved)"
            else
                c_ts=$(_ns_file_mtime "$f")
                c_ts="${c_ts:-Unknown time} (mtime)"
            fi
            times+=("$c_ts")

            c_sz=$(du -h "$f" 2>/dev/null | awk '{print $1}')
            sizes+=("${c_sz:-?}")

            case "${f##*/}" in
                *running*)    c_tag="RUNNING" ;;
                ns.conf)      c_tag="SAVED  " ;;
                ns.conf.NS*)  c_tag="UPGRADE" ;;
                ns.conf.new)  c_tag="NEW    " ;;
                ns.conf.old)  c_tag="OLD    " ;;
                *unified*)    c_tag="UNIFIED" ;;
                ns.conf.*)    c_tag="ARCHIVE" ;;
                *)            c_tag="BACKUP " ;;
            esac
            tags+=("$c_tag")
            rels+=("${f#$root/}")
        done

        local total=${#configs[@]}
        if [ "$total" -lt 2 ]; then
            echo " -> Found fewer than 2 config files in $root ($total found). Cannot compare."
            return 1
        fi

        echo -e "\n\e[1m=========================================================================================\e[0m"
        echo -e "\e[1m [NSDIFF: INTERACTIVE CONFIG COMPARER ($total configs found)] \e[0m"
        echo -e "\e[1m=========================================================================================\e[0m"
        printf "  \e[90m%-4s %-9s %-22s %-34s %-7s %s\e[0m\n" "#" "TYPE" "NS VERSION" "TIMESTAMP" "SIZE" "FILE"
        echo "  ---------------------------------------------------------------------------------------"

        local i
        for i in "${!configs[@]}"; do
            printf "  [%2d] %-9s %-22s %-34s %-7s %s\n" "$((i + 1))" "${tags[$i]}" "${vers[$i]}" "${times[$i]}" "${sizes[$i]}" "${rels[$i]}"
        done

        local pick1=""
        echo ""
        read -r -p "Step 1/2 - Select BASE config (FROM / '-') [1-$total, or 'q' to quit]: " pick1 </dev/tty
        if [ "$pick1" = "q" ] || [ "$pick1" = "Q" ] || [ -z "$pick1" ]; then return 0; fi
        if ! [[ "$pick1" =~ ^[0-9]+$ ]] || [ "$pick1" -lt 1 ] || [ "$pick1" -gt "$total" ]; then
            echo " -> Invalid selection."
            return 1
        fi
        local idx1=$((pick1 - 1))
        f1="${configs[$idx1]}"

        echo -e "\n\e[1mSelected BASE ('-'):\e[0m ${rels[$idx1]}  [${vers[$idx1]} | ${times[$idx1]}]"
        echo -e "\e[90mRemaining configs:\e[0m"
        for i in "${!configs[@]}"; do
            [ "$i" -eq "$idx1" ] && continue
            printf "  [%2d] %-9s %-22s %-34s %-7s %s\n" "$((i + 1))" "${tags[$i]}" "${vers[$i]}" "${times[$i]}" "${sizes[$i]}" "${rels[$i]}"
        done

        local pick2=""
        echo ""
        read -r -p "Step 2/2 - Select TARGET config (TO / '+') [or 'q' to quit]: " pick2 </dev/tty
        if [ "$pick2" = "q" ] || [ "$pick2" = "Q" ] || [ -z "$pick2" ]; then return 0; fi
        if ! [[ "$pick2" =~ ^[0-9]+$ ]] || [ "$pick2" -lt 1 ] || [ "$pick2" -gt "$total" ] || [ "$pick2" -eq "$pick1" ]; then
            echo " -> Invalid selection (must be a different config)."
            return 1
        fi
        local idx2=$((pick2 - 1))
        f2="${configs[$idx2]}"
    fi

    # Header metadata for chosen pair
    local v1 v2 t1 t2
    v1=$(head -n 5 "$f1" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r' | xargs)
    v2=$(head -n 5 "$f2" 2>/dev/null | grep -iE '^#.*(NS|BLX|NetScaler).*Build' | head -n 1 | tr -d '#\r' | xargs)
    t1=$(head -n 5 "$f1" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r' | xargs)
    t2=$(head -n 5 "$f2" 2>/dev/null | grep -i "Last modified" | head -n 1 | sed -E 's/^#[[:space:]]*Last modified[^,]*,[[:space:]]*//' | tr -d '\r' | xargs)
    [ -z "$t1" ] && t1="$(_ns_file_mtime "$f1") (mtime)"
    [ -z "$t2" ] && t2="$(_ns_file_mtime "$f2") (mtime)"

    # Compute unified diff ONCE into a temp file (fast on 28MB+ MPX configs)
    local diff_tmp="" p_tmp="" u_tmp=""
    diff_tmp=$(mktemp "/tmp/ns_diff.XXXXXX")
    trap 'rm -f "$diff_tmp" "$p_tmp" "$u_tmp"; unset -f _nsdiff_classify _nsdiff_color_file _nsdiff_render 2>/dev/null; trap - INT; return 130' INT
    diff -u -L "$f1" -L "$f2" <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$f1") <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$f2") > "$diff_tmp" 2>/dev/null
    local add_c rem_c
    add_c=$(grep -cE '^\+[^+]' "$diff_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')
    rem_c=$(grep -cE '^-[^-]' "$diff_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')

    local cls_out s_add s_rem p_mod
    cls_out=$(_nsdiff_classify "$f1" "$f2")
    IFS='|' read -r _ s_add s_rem p_mod <<< "$(echo "$cls_out" | grep "^STATS|" | head -n 1)"
    s_add=${s_add:-0}; s_rem=${s_rem:-0}; p_mod=${p_mod:-0}

    # Check if Last Config Saved < Changed so -f reveals real unsaved parameter changes
    local unsaved_ts=0
    if [ "$non_interactive" -eq 1 ] && [ "$backup_hist_mode" -eq 0 ] && [ -n "$_NS_SHOWCMDS" ] && [ -r "$_NS_SHOWCMDS" ]; then
        local tc ts
        tc=$(grep -i "Last Config Changed Time" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
        ts=$(grep -i "Last Config Saved Time" "$_NS_SHOWCMDS" 2>/dev/null | head -n 1 | cut -d ':' -f 2- | tr -d '\r' | xargs)
        if [ -n "$tc" ] && [ -n "$ts" ] && [ "$tc" != "$ts" ]; then
            [ "$(_ns_time_compare "$tc" "$ts")" = "unsaved" ] && unsaved_ts=1
        fi
    fi

    _nsdiff_color_file() {
        awk '
            /^---/ || /^\+\+\+/ { printf "\033[1;36m%s\033[0m\n", $0; next }
            /^@@/               { printf "\033[35m%s\033[0m\n", $0; next }
            /^-/                { printf "\033[31m%s\033[0m\n", $0; next }
            /^\+/               { printf "\033[32m%s\033[0m\n", $0; next }
            { print }
        ' "$1"
    }

    _nsdiff_render() {
        echo -e "\n\e[1m=========================================================================================\e[0m"
        echo -e "\e[31m  [-] BASE   :\e[0m $f1"
        echo -e "               Version: ${v1:-N/A}  |  Time: $t1"
        echo -e "\e[32m  [+] TARGET :\e[0m $f2"
        echo -e "               Version: ${v2:-N/A}  |  Time: $t2"
        echo -e "\e[33m  [RAW DIFF] :\e[0m +${add_c} / -${rem_c} lines (includes comments & implicit defaults)"
        echo -e "\e[36m  [STRUCTURAL]:\e[0m +${s_add} new commands / -${s_rem} removed commands / ~${p_mod} parameter-only diffs"
        echo -e "\e[1m=========================================================================================\e[0m\n"

        if [ "$s_add" -gt 0 ] || [ "$s_rem" -gt 0 ]; then
            echo -e "\e[1;36m--- [STRUCTURAL CHANGES ONLY (Real Added / Removed Commands)] ---\e[0m"
            echo "$cls_out" | awk -F'|' '$1=="ADD" { sub(/^ADD\|/, ""); printf "  + %s\n", $0 } $1=="REM" { sub(/^REM\|/, ""); printf "  - %s\n", $0 }'
            echo ""
        elif [ "$p_mod" -gt 0 ] && [ "$unsaved_ts" -eq 0 ] && [ "$backup_hist_mode" -eq 0 ]; then
            echo " -> Note: Zero added/removed commands. All ${p_mod} differing lines are parameter-only diffs"
            echo "    (typically ns_running_config.conf printing explicit defaults that ns.conf omits)."
            echo ""
        fi

        if [ "$non_interactive" -eq 1 ]; then
            if [ "$backup_hist_mode" -eq 1 ] || [ "$unsaved_ts" -eq 1 ]; then
                if [ "$unsaved_ts" -eq 1 ]; then
                    echo -e "\e[1;33m--- [UNSAVED PARAMETER/CONFIG DIFF (Last Config Saved < Changed)] ---\e[0m"
                else
                    echo -e "\e[1;36m--- [BACKUP CONFIG HISTORY DIFF] ---\e[0m"
                fi
                if [ "$add_c" -eq 0 ] && [ "$rem_c" -eq 0 ]; then
                    echo " -> Both configs are identical."
                else
                    _nsdiff_color_file "$diff_tmp" | head -n 2000
                    local dt_lines
                    dt_lines=$(wc -l < "$diff_tmp" | tr -d ' ')
                    [ "${dt_lines:-0}" -gt 2000 ] && echo "... [TRUNCATED at 2000 of ${dt_lines} diff lines -- run interactive 'nsdiff' to view full]"
                fi
                echo ""
            elif [ "$s_add" -eq 0 ] && [ "$s_rem" -eq 0 ] && [ "$p_mod" -gt 0 ]; then
                echo " -> Suppressed ${p_mod} raw ns_running_config.conf implicit-default lines (run interactive 'nsdiff' to view raw diff)."
                echo ""
            fi

            # Show recent saved history: ns.conf.0 -> ns.conf (when not already the primary pair)
            local cfg_dir cur_saved
            cur_saved=$([ "$backup_hist_mode" -eq 1 ] && echo "$f2" || echo "$f1")
            cfg_dir=$(dirname "$cur_saved")
            if [ "$backup_hist_mode" -eq 0 ] && [ -r "$cfg_dir/ns.conf.0" ]; then
                local p_add p_rem
                p_tmp=$(mktemp "/tmp/ns_diff_p.XXXXXX")
                diff -u -L "$cfg_dir/ns.conf.0" -L "$cur_saved" <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$cfg_dir/ns.conf.0") <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$cur_saved") > "$p_tmp" 2>/dev/null
                p_add=$(grep -cE '^\+[^+]' "$p_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                p_rem=$(grep -cE '^-[^-]' "$p_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                echo -e "\e[1;36m--- [RECENT SAVED CONFIG CHANGES: ns.conf.0 -> ns.conf] ---\e[0m"
                echo "  [SAVED DIFF]: +${p_add} / -${p_rem} lines between ns.conf.0 and current ns.conf"
                if [ "$p_add" -eq 0 ] && [ "$p_rem" -eq 0 ]; then
                    echo " -> ns.conf.0 and ns.conf are identical."
                else
                    _nsdiff_color_file "$p_tmp" | head -n 1500
                fi
                rm -f "$p_tmp"
                echo ""
            fi

            # Also show pre-upgrade snapshot diff (latest ns.conf.NS* -> ns.conf) when present
            local upg_snap
            upg_snap=$(find "$cfg_dir" -maxdepth 1 -type f -name "ns.conf.NS*" 2>/dev/null | _ns_sort_v | tail -n 1)
            if [ -n "$upg_snap" ] && [ "$upg_snap" != "$f1" ]; then
                local u_add u_rem
                u_tmp=$(mktemp "/tmp/ns_diff_u.XXXXXX")
                diff -u -L "$upg_snap" -L "$cur_saved" <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$upg_snap") <(sed '/^[[:space:]]*Done[[:space:]]*$/d' "$cur_saved") > "$u_tmp" 2>/dev/null
                u_add=$(grep -cE '^\+[^+]' "$u_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                u_rem=$(grep -cE '^-[^-]' "$u_tmp" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                echo -e "\e[1;36m--- [PRE-UPGRADE SNAPSHOT DIFF: $(basename "$upg_snap") -> ns.conf] ---\e[0m"
                echo "  [UPGRADE DIFF]: +${u_add} / -${u_rem} lines"
                if [ "$u_add" -eq 0 ] && [ "$u_rem" -eq 0 ]; then
                    echo " -> Identical to pre-upgrade snapshot."
                else
                    _nsdiff_color_file "$u_tmp" | head -n 1500
                fi
                rm -f "$u_tmp"
                echo ""
            fi
        else
            echo -e "\e[1m--- [FULL UNIFIED DIFF] ---\e[0m"
            if [ "$add_c" -eq 0 ] && [ "$rem_c" -eq 0 ]; then
                echo " -> Both configs are identical."
            else
                _nsdiff_color_file "$diff_tmp"
            fi
        fi
    }

    if [ "$non_interactive" -eq 1 ]; then
        _nsdiff_render
    else
        _nsdiff_render | _nspage
    fi
    rm -f "$diff_tmp" "$p_tmp" "$u_tmp"
    trap - INT
    unset -f _nsdiff_classify _nsdiff_color_file _nsdiff_render
}

# --------------------------------------------------------------------
# 5. QUOTE-AWARE SSL CERTIFICATE AUDIT & SECURITY (nscerts, nssec)
# --------------------------------------------------------------------
nscerts() {
    local MODE="summary"
    local FILTER=""
    local PART=""
    local CONF_OVERRIDE=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nscerts [-a|-A|-c <file>|-C|-p <partition>] [options | <cert_name>]"
                echo ""
                echo "What it does:"
                echo "  Audits SSL certificates from showcmds.txt ('show ssl certKey'), offline"
                echo "  openssl (on Full Backups), and ns.conf. Fully quote-aware for certKey names"
                echo "  containing spaces during chain-walking and vServer/Service binding checks."
                echo ""
                echo "Options:"
                echo "  (none)                 Status summary of all certs + chains/bindings for EXPIRED certs."
                echo "  <name>                 Detailed status, full cert chain, and bindings for <name>."
                echo "  -b, --bindings [name]  List all cert chains & vServer/Service SSL bindings (optional filter)."
                echo "  -e, --expired          Show ONLY expired certificates and where they are bound."
                echo "  -t, --tls [filter]     3-tier Effective TLS, Profile & Cipher fleet matrix (alias: nstls)."
                echo "  -a, --all-configs      Compare certKeys, chains & bindings across ALL configs found."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Inspect SSL certKeys/chains/bindings in a specific config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in the bundle."
                echo "  -p <partition>         Inspect nsconfig/partitions/<partition>/ns.conf."
                echo ""
                echo "Examples:"
                echo "  nscerts                -> Audit all certs (flags EXPIRED & <100d SOON)"
                echo "  nscerts -e             -> Show only expired certs + affected vServers"
                echo "  nscerts -a             -> Compare SSL certKeys, chains & bindings across all ns.conf files"
                echo "  nscerts -a 'Womans'    -> Track how 'Womans' cert/bindings changed across all configs"
                return 0
                ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           CONF_OVERRIDE="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            -b|--bindings)         MODE="bindings"; PASS_ARGS+=("-b"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -t|--tls)              MODE="tls";      PASS_ARGS+=("-t"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            -e|--expired)          MODE="expired";  PASS_ARGS+=("-e"); shift; [ $# -gt 0 ] && [[ "$1" != -* ]] && { FILTER="$1"; PASS_ARGS+=("$1"); shift; } ;;
            *)                     [ -z "$FILTER" ] && { FILTER="$1"; PASS_ARGS+=("$1"); }; shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nscerts "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local SHOWCMDS="" CONF=""
    if [ -n "$CONF_OVERRIDE" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nscerts" || return 1; fi
        [ -r "$CONF_OVERRIDE" ] || { echo "[ERROR] Cannot read config file: $CONF_OVERRIDE"; return 1; }
        CONF="$CONF_OVERRIDE"
        if [ "$MODE" = "summary" ]; then
            MODE="config_audit"
        elif [ "$MODE" = "expired" ]; then
            SHOWCMDS="${_NS_SHOWCMDS:-}"
        fi
    else
        _ns_ctx || return 1
        SHOWCMDS="$_NS_SHOWCMDS"
        if [ "$PICK_CONF" -eq 1 ]; then
            CONF=$(_ns_pick_config "$_NS_ROOT") || return 1
            [ "$MODE" = "summary" ] && MODE="config_audit"
        else
            CONF="$_NS_CONF"
            if [ -n "$PART" ]; then
                local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
                [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
                CONF="$pconf"
                [ "$MODE" = "summary" ] && MODE="config_audit"
            fi
        fi
    fi

    if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ]; then
        echo -e "\n\e[1m=== [SSL CERTIFICATE AUDIT (METADATA, CHAINS & BINDINGS)] ===\e[0m"
    fi
    # Quote-aware chain walker & binding lookup (handles spaces inside "certKey Name")
    _show_chain_and_bindings() {
        local cname="$1"
        [ -z "$CONF" ] && return

        local chain="$cname"
        local curr="$cname"
        local depth=0
        while [ $depth -lt 6 ]; do
            local next
            next=$(awk -v c="$curr" '
                function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                    n=0; tok=""; inq=0; len=length(line)
                    for (i=1; i<=len; i++) {
                        ch = substr(line, i, 1)
                        if (ch == "\"") { inq = !inq; continue }
                        if (!inq && (ch == " " || ch == "\t")) {
                            if (tok != "") { n++; out[n] = tok; tok = "" }
                        } else {
                            tok = tok ch
                        }
                    }
                    if (tok != "") { n++; out[n] = tok }
                    return n
                }
                /^link ssl certKey / {
                    gsub(/\r/, "")
                    nt = parse_tokens($0, t)
                    if (nt >= 5 && t[4] == c) { print t[5]; exit }
                }
            ' "$CONF" 2>/dev/null)
            [ -z "$next" ] && break
            chain="$chain -> $next"
            curr="$next"
            depth=$((depth + 1))
        done
        if [ "$chain" != "$cname" ]; then
            echo -e "    \e[36m[Chain]   :\e[0m $chain"
        else
            echo -e "    \e[90m[Chain]   : Not linked (standalone or root)\e[0m"
        fi

        local binds
        binds=$(awk -v c="$cname" '
            function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                n=0; tok=""; inq=0; len=length(line)
                for (i=1; i<=len; i++) {
                    ch = substr(line, i, 1)
                    if (ch == "\"") { inq = !inq; continue }
                    if (!inq && (ch == " " || ch == "\t")) {
                        if (tok != "") { n++; out[n] = tok; tok = "" }
                    } else {
                        tok = tok ch
                    }
                }
                if (tok != "") { n++; out[n] = tok }
                return n
            }
            /^bind ssl (vserver|service|serviceGroup) / {
                gsub(/\r/, "")
                nt = parse_tokens($0, t)
                for (i=1; i<nt; i++) {
                    if (t[i] == "-certkeyName" && t[i+1] == c) {
                        print t[3] " (" t[4] ")"
                    }
                }
            }
        ' "$CONF" 2>/dev/null)
        if [ -n "$binds" ]; then
            while IFS= read -r b; do
                [ -n "$b" ] && echo -e "    \e[32m[Bound To]:\e[0m $b"
            done <<< "$binds"
        else
            echo -e "    \e[90m[Bound To]: Unused (not bound in ns.conf)\e[0m"
        fi
    }

    if [ "$MODE" = "tls" ]; then
        echo -e "\e[90m[Source]: ${CONF:-N/A}${SHOWCMDS:+ + live showcmds.txt}\e[0m\n"
        local tm_out
        tm_out=$(_ns_ssl_tls_matrix "$FILTER" "$CONF" "$SHOWCMDS")
        if [ -n "$tm_out" ]; then
            echo "$tm_out" | awk -F'|' '
                function trunc(s, maxw) {
                    if (maxw > 0 && length(s) > maxw) return substr(s, 1, maxw - 2) ".."
                    return s
                }
                function short_role(r) {
                    if (r == "AUTHENTICATION_VS") return "AUTH_VS"
                    if (r == "SERVICE")           return "SVC"
                    if (r == "SERVICEGROUP")      return "SG"
                    return r
                }
                function dashes(n,    s, i) {
                    s = ""; for (i = 0; i < n; i++) s = s "-"
                    return s
                }
                BEGIN {
                    w1 = length("ROLE"); w2 = length("NAME"); w3 = length("PROFILE")
                    w4 = length("EFFECTIVE TLS"); w5 = length("CIPHERS"); w6 = length("SNI/HSTS")
                    w7 = length("SRC")
                    max_n = 36; max_p = 32; max_c = 24
                    nrows = 0
                }
                {
                    nrows++
                    r1[nrows] = short_role($1)
                    r2[nrows] = trunc($2, max_n)
                    r3[nrows] = trunc($3, max_p)
                    r4[nrows] = $4
                    r5[nrows] = trunc($5, max_c)
                    r6[nrows] = $6
                    r7[nrows] = $7
                    if (length(r1[nrows]) > w1) w1 = length(r1[nrows])
                    if (length(r2[nrows]) > w2) w2 = length(r2[nrows])
                    if (length(r3[nrows]) > w3) w3 = length(r3[nrows])
                    if (length(r4[nrows]) > w4) w4 = length(r4[nrows])
                    if (length(r5[nrows]) > w5) w5 = length(r5[nrows])
                    if (length(r6[nrows]) > w6) w6 = length(r6[nrows])
                    if (length(r7[nrows]) > w7) w7 = length(r7[nrows])
                }
                END {
                    fmt = sprintf("  %%-%ds | %%-%ds | %%-%ds | %%-%ds | %%-%ds | %%-%ds | %%s\n", w1, w2, w3, w4, w5, w6)
                    printf fmt, "ROLE", "NAME", "PROFILE", "EFFECTIVE TLS", "CIPHERS", "SNI/HSTS", "SRC"
                    tot = w1 + w2 + w3 + w4 + w5 + w6 + w7 + (6 * 3)
                    printf "  %s\n", dashes(tot)
                    for (i = 1; i <= nrows; i++) {
                        printf fmt, r1[i], r2[i], r3[i], r4[i], r5[i], r6[i], r7[i]
                    }
                }
            ' | _nspage
        else
            echo "  -> No SSL vServers, Services, or ServiceGroups matched."
        fi
        if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && [ -n "${_NS_ROOT:-}" ] && [ -s "$_NS_ROOT/offline_analysis/stats_newnslog" ]; then
            local neg_tls
            neg_tls=$(grep -iE 'ssl_tot_(sslv3|tlsv10|tlsv11|tlsv12|tlsv13)_sessions' "$_NS_ROOT/offline_analysis/stats_newnslog" 2>/dev/null | grep -v -w '0' | head -n 6)
            [ -n "$neg_tls" ] && { echo -e "\n  \e[1m[Live Negotiated TLS Session Totals (stats_newnslog)]:\e[0m"; echo "$neg_tls" | sed 's/^/    /'; }
        fi
        echo ""
        unset -f _show_chain_and_bindings
        return 0
    fi

    if [ "$MODE" = "config_audit" ]; then
        if [ -z "$CONF" ] || [ ! -r "$CONF" ]; then echo " -> ns.conf not found."; unset -f _show_chain_and_bindings; return 1; fi
        echo -e "\e[90m[Source]: $CONF\e[0m\n"

        echo -e "\e[1m[SSL CertKey Definitions (add ssl certKey)]:\e[0m"
        local CK_DEFS
        CK_DEFS=$(awk '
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
            /^add ssl certKey / {
                gsub(/\r/, ""); nt = parse_tokens($0, t)
                cn = t[4]; cf = "-"; kf = "-"; fm = ""
                for (i=5; i<nt; i++) {
                    if (t[i] == "-cert") cf = t[i+1]
                    else if (t[i] == "-key") kf = t[i+1]
                    else if (t[i] == "-inform") fm = " [" t[i+1] "]"
                }
                printf "%s\tcert=%s\tkey=%s%s\n", cn, cf, kf, fm
            }
        ' "$CONF" 2>/dev/null | grep -i -- "${FILTER:-.}" | _ns_align_pipe)
        [ -n "$CK_DEFS" ] && echo "$CK_DEFS" || echo "  -> None matched."

        echo -e "\n\e[1m[Certificate Chains (link ssl certKey)]:\e[0m"
        local C_LINKS
        C_LINKS=$(awk '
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
            /^link ssl certKey / { gsub(/\r/, ""); nt = parse_tokens($0, t); if (nt >= 5) printf "  %s -> %s\n", t[4], t[5] }
        ' "$CONF" 2>/dev/null | grep -i -- "${FILTER:-.}")
        [ -n "$C_LINKS" ] && echo "$C_LINKS" || echo "  -> None matched."

        echo -e "\n\e[1m[Active SSL Bindings (vServer / Service / ServiceGroup)]:\e[0m"
        local C_BINDS
        C_BINDS=$(awk '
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
            /^bind ssl (vserver|service|serviceGroup) / {
                gsub(/\r/, ""); nt = parse_tokens($0, t)
                extra = ""
                if ($0 ~ /-SNICert/) extra = extra " [SNICert]"
                if ($0 ~ /-CA/)      extra = extra " [CA]"
                for (i=1; i<nt; i++) {
                    if (t[i] == "-certkeyName") printf "[%s]\t%s\t%s%s\n", t[3], t[4], t[i+1], extra
                }
            }
        ' "$CONF" 2>/dev/null | grep -i -- "${FILTER:-.}" | awk -F'\t' '
            NF >= 3 {
                n++; r1[n]=$1; r2[n]=$2; r3[n]=$3
                if (length($1) > w1) w1 = length($1)
                if (length($2) > w2) w2 = length($2)
            }
            END {
                if (n == 0) exit 0
                fmt = sprintf("  %%-%ds %%-%ds -> %%s\n", w1, w2)
                for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r3[i]
            }
        ')
        [ -n "$C_BINDS" ] && echo "$C_BINDS" || echo "  -> None matched."

        unset -f _show_chain_and_bindings
        return 0
    fi

    if [ "$MODE" = "bindings" ]; then
        if [ -z "$CONF" ]; then echo " -> ns.conf not found."; return 1; fi
        echo -e "\e[90m[Source]: $CONF\e[0m\n"

        echo -e "\e[1m[Certificate Chains (link ssl certKey)]:\e[0m"
        local LINKS
        LINKS=$(awk '
            function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                n=0; tok=""; inq=0; len=length(line)
                for (i=1; i<=len; i++) {
                    ch = substr(line, i, 1)
                    if (ch == "\"") { inq = !inq; continue }
                    if (!inq && (ch == " " || ch == "\t")) {
                        if (tok != "") { n++; out[n] = tok; tok = "" }
                    } else { tok = tok ch }
                }
                if (tok != "") { n++; out[n] = tok }
                return n
            }
            /^link ssl certKey / { gsub(/\r/, ""); nt = parse_tokens($0, t); if (nt >= 5) printf "  %s -> %s\n", t[4], t[5] }
        ' "$CONF" 2>/dev/null | grep -i -- "${FILTER:-.}")
        [ -n "$LINKS" ] && echo "$LINKS" || echo "  -> None found."

        echo -e "\n\e[1m[Active SSL Bindings (vServer / Service)]:\e[0m"
        local BINDS
        BINDS=$(awk '
            function parse_tokens(line, out,    n, len, i, ch, inq, tok) {
                n=0; tok=""; inq=0; len=length(line)
                for (i=1; i<=len; i++) {
                    ch = substr(line, i, 1)
                    if (ch == "\"") { inq = !inq; continue }
                    if (!inq && (ch == " " || ch == "\t")) {
                        if (tok != "") { n++; out[n] = tok; tok = "" }
                    } else { tok = tok ch }
                }
                if (tok != "") { n++; out[n] = tok }
                return n
            }
            /^bind ssl (vserver|service|serviceGroup) / {
                gsub(/\r/, "")
                nt = parse_tokens($0, t)
                for (i=1; i<nt; i++) {
                    if (t[i] == "-certkeyName") printf "[%s]\t%s\t%s\n", t[3], t[4], t[i+1]
                }
            }
        ' "$CONF" 2>/dev/null | grep -i -- "${FILTER:-.}" | awk -F'\t' '
            NF >= 3 {
                n++; r1[n]=$1; r2[n]=$2; r3[n]=$3
                if (length($1) > w1) w1 = length($1)
                if (length($2) > w2) w2 = length($2)
            }
            END {
                if (n == 0) exit 0
                fmt = sprintf("  %%-%ds %%-%ds -> %%s\n", w1, w2)
                for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r3[i]
            }
        ')
        [ -n "$BINDS" ] && echo "$BINDS" || echo "  -> None found."
        return 0
    fi

    if [ -n "$SHOWCMDS" ] && grep -qi "show ssl certKey" "$SHOWCMDS" 2>/dev/null; then
        echo -e "\e[90m[Source]: $SHOWCMDS -> 'show ssl certKey'\e[0m\n"
        local CERT_BLOCK
        CERT_BLOCK=$(_ns_showcmd_section "$SHOWCMDS" "show ssl certKey")

        if [ -n "$FILTER" ]; then
            local MATCHED_NAMES
            MATCHED_NAMES=$(echo "$CERT_BLOCK" | grep -i "Name:" | grep -i -- "$FILTER" | sed -E 's/.*Name:[[:space:]]*//' | tr -d '\r')
            if [ -z "$MATCHED_NAMES" ]; then
                echo " -> No certKey matching '$FILTER'."
                return 0
            fi
            echo "$CERT_BLOCK" | grep -i -C 4 -- "$FILTER"
            echo -e "\n\e[1m[Chains & Bindings for Matched Certs]:\e[0m"
            while IFS= read -r cname; do
                [ -z "$cname" ] && continue
                echo -e "  \e[1m$cname\e[0m"
                _show_chain_and_bindings "$cname"
            done <<< "$MATCHED_NAMES"
            return 0
        fi

        local found_any=0
        while IFS='|' read -r cname status; do
            [ -z "$cname" ] && continue
            if [[ "$status" == *"Expired"* ]]; then
                found_any=1
                echo -e "\e[31m  [EXPIRED] $cname | $status\e[0m"
                _show_chain_and_bindings "$cname"
            elif [ "$MODE" != "expired" ]; then
                found_any=1
                if echo "$status" | grep -qE 'Days to expiration:[[:space:]]*[0-9]{1,2}([),]|$)'; then
                    echo -e "\e[33m  [SOON]    $cname | $status\e[0m"
                else
                    echo -e "  [VALID]   $cname | $status"
                fi
            fi
        done < <(echo "$CERT_BLOCK" | awk '
            /^[ \t]*([0-9]+\)[ \t]*)?Name:/ { gsub(/.*Name:[ \t]*/, ""); gsub(/\r/, ""); name=$0; next }
            /Ocsp Response Status:/         { next }
            /^[ \t]*Status:/                { gsub(/^[ \t]*/, ""); gsub(/\r/, ""); print name "|" $0 }
        ')
        if [ "$MODE" = "expired" ] && [ "$found_any" -eq 0 ]; then
            echo " -> Clean (No expired certificates found)."
        fi
    elif [ -n "$CONF" ] && [ -d "$_NS_ROOT/nsconfig/ssl" ] && _have openssl; then
        echo -e "\e[90m['show ssl certKey' absent -- running OFFLINE openssl audit on nsconfig/ssl/]\e[0m\n"
        local ssl_dir="$_NS_ROOT/nsconfig/ssl"
        local found_any=0
        while IFS='|' read -r cname cfile kfile; do
            [ -z "$cname" ] && continue
            if [ -n "$FILTER" ] && ! echo "$cname" | grep -qi -- "$FILTER"; then
                continue
            fi
            local cpath="$cfile"
            [[ "$cpath" != /* ]] && cpath="$ssl_dir/$cfile"
            [ ! -r "$cpath" ] && [ -r "$ssl_dir/$(basename "$cfile")" ] && cpath="$ssl_dir/$(basename "$cfile")"

            if [ ! -r "$cpath" ]; then
                found_any=1
                echo -e "\e[31m  [MISSING] $cname | Cert file not found: $cfile\e[0m"
                _show_chain_and_bindings "$cname"
                continue
            fi

            local endd sigalg subj status_tag="VALID"
            endd=$(openssl x509 -in "$cpath" -noout -enddate 2>/dev/null | cut -d= -f2)
            sigalg=$(openssl x509 -in "$cpath" -noout -text 2>/dev/null | grep -m1 "Signature Algorithm:" | awk -F: '{print $2}' | xargs)
            subj=$(openssl x509 -in "$cpath" -noout -subject 2>/dev/null | sed 's/^subject=//' | xargs)
            if [ -z "$endd" ]; then
                if [ "$MODE" != "expired" ]; then
                    found_any=1
                    echo -e "\e[33m  [UNREAD]  $cname | Could not decode X.509 PEM/DER ($cfile)\e[0m"
                fi
                continue
            fi

            if ! openssl x509 -in "$cpath" -noout -checkend 0 >/dev/null 2>&1; then
                status_tag="EXPIRED"
            elif ! openssl x509 -in "$cpath" -noout -checkend 2592000 >/dev/null 2>&1; then
                status_tag="SOON"
            fi

            local key_note=""
            if [ -n "$kfile" ]; then
                local kpath="$kfile"
                [[ "$kpath" != /* ]] && kpath="$ssl_dir/$kfile"
                [ ! -r "$kpath" ] && [ -r "$ssl_dir/$(basename "$kfile")" ] && kpath="$ssl_dir/$(basename "$kfile")"
                if [ ! -r "$kpath" ]; then
                    key_note=" | [KEY MISSING: $kfile]"
                else
                    local cpub kpub
                    cpub=$(openssl x509 -in "$cpath" -noout -pubkey 2>/dev/null | tr -d '\r\n')
                    kpub=$(openssl pkey -in "$kpath" -pubout 2>/dev/null | tr -d '\r\n')
                    if [ -n "$cpub" ] && [ -n "$kpub" ] && [ "$cpub" != "$kpub" ]; then
                        key_note=" | [KEY MISMATCH!]"
                    fi
                fi
            fi

            local sha_note=""
            echo "$sigalg" | grep -qi "sha1" && sha_note=" | [WEAK SHA-1]"

            if [ "$status_tag" = "EXPIRED" ]; then
                found_any=1
                echo -e "\e[31m  [EXPIRED] $cname | Expires: $endd${sha_note}${key_note}\e[0m"
                _show_chain_and_bindings "$cname"
            elif [ "$MODE" != "expired" ]; then
                found_any=1
                if [ "$status_tag" = "SOON" ] || [ -n "$key_note" ] || [ -n "$sha_note" ]; then
                    echo -e "\e[33m  [$status_tag]    $cname | Expires: $endd${sha_note}${key_note} | $subj\e[0m"
                    [ -n "$key_note" ] && _show_chain_and_bindings "$cname"
                else
                    echo -e "  [VALID]   $cname | Expires: $endd | $subj"
                fi
            fi
        done < <(awk '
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
            /^add ssl certKey / {
                gsub(/\r/, ""); nt = parse_tokens($0, t)
                cn = t[4]; cf = ""; kf = ""
                for (i=5; i<nt; i++) {
                    if (t[i] == "-cert") cf = t[i+1]
                    else if (t[i] == "-key") kf = t[i+1]
                }
                if (cn != "" && cf != "") print cn "|" cf "|" kf
            }
        ' "$CONF" 2>/dev/null)
        if [ "$MODE" = "expired" ] && [ "$found_any" -eq 0 ]; then
            echo " -> Clean (No expired or missing certificates found in nsconfig/ssl/)."
        elif [ "$found_any" -eq 0 ]; then
            echo " -> No add ssl certKey entries found in ns.conf."
        fi
    else
        echo -e "\e[90m['show ssl certKey' not found -- showing chains & bindings from ns.conf]\e[0m"
        nscerts -b "$FILTER"
    fi
    unset -f _show_chain_and_bindings
}

nssec() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nssec"
            echo ""
            echo "What it does:"
            echo "  High-signal NetScaler Threat Hunt & Security Posture Audit (ADC/BLX/Console/Agent/SDX):"
            echo "    1. Suspicious Processes, NOTROBIN nobody/UDP:18634 check (excluding <defunct>/Z zombies)"
            echo "       & Reverse Shells (whitelists stock NetScaler/Console/Agent daemons)."
            echo "    2. Webshell & File-Drop Hunt (LogonPoint/a nsconfig tarball, CVE-2019-19781 paths, PHP/JSP)."
            echo "    3. Persistence Audit (crontabs, rc.netscaler, rc.local, SSH authorized_keys)."
            echo "    4. Rogue Admin Accounts & Config Posture (system users, superusers, weak TLS, SNIP mgmt)."
            echo "    5. Management Logins (auth.log*) & High-Risk CLI Commands (ns.log* CMD_EXECUTED)."
            echo "    6. Gateway Username Shell-Injection (IFS/curl/fetch), Citrix-Bleed & WAF/Bot Signals."
            echo "    7. Shell History (bash.log*/sh.log*), MGMT HTTP (INDEX: / traversal) & signedexe.log."
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    local sec_flags=0

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  NETSCALER THREAT HUNT & SECURITY POSTURE AUDIT [$_NS_TYPE] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"

        # 1. Suspicious Processes & Reverse Shells (Guard A2: exclude <defunct> & Z-state collector zombies)
        echo -e "\n\e[1;36m[1. Suspicious Processes & Reverse Shells (Whitelisted, <defunct> Excluded)]:\e[0m"
        local ps_files=() psf
        while IFS= read -r psf; do [ -n "$psf" ] && ps_files+=("$psf"); done < <(find "$sroot" -maxdepth 3 -type f \( -name "ps-alux*" -o -name "ps-aux*" \) 2>/dev/null)
        local SUSP=""
        if [ "$_NS_TYPE" = "BACKUP_FULL" ] || [ "$_NS_TYPE" = "BACKUP_BASIC" ] || [ "$_NS_TYPE" = "NSCONF" ]; then
            echo "  -> N/A (process snapshot not included in $_NS_TYPE)."
        else
            if [ ${#ps_files[@]} -gt 0 ]; then
                local wl_proc='/netscaler/|/var/mastools/|/var/python/|/mps/|/usr/sbin/|/usr/libexec/|/sbin/|gunicorn|bufdaemon|mastools_monit\.sh|nsproflog\.sh|customsnmpd|nstelemetry|postgres|redis-server|monit|rsyslogd|ntpd|sshd:|pitboss|aslearn|nsnetsvc|mas_'
                local ioc_proc='nc[[:space:]]+-[a-z]*e|/dev/tcp/|base64[[:space:]]+-d|python[0-9.]*[[:space:]]+-c|perl[[:space:]]+-e|php[[:space:]]+-r|(curl|wget|fetch)[[:space:]].*(\|[[:space:]]*(sh|bash)|-O[[:space:]]*/tmp)|/tmp/\.|/var/tmp/\.|/var/nstmp/\.nscache|/dev/shm/|chmod[[:space:]]+\+x[[:space:]]+/tmp'
                SUSP=$(LC_ALL=C grep -HinE "$ioc_proc" "${ps_files[@]}" 2>/dev/null | LC_ALL=C grep -vi "<defunct>" | LC_ALL=C sed 's|^/[^:]*/||' | head -n 15)
                local non_wl=""
                non_wl=$(LC_ALL=C grep -HinE "(curl|wget|ncat|socat|nmap|chisel|frpc|xmrig|kdevtmpfsi)" "${ps_files[@]}" 2>/dev/null | LC_ALL=C grep -viE "$wl_proc|<defunct>" | LC_ALL=C sed 's|^/[^:]*/||' | head -n 10)
                [ -n "$non_wl" ] && SUSP="${SUSP}${SUSP:+$'\n'}${non_wl}"
                local nobody_susp=""
                nobody_susp=$(LC_ALL=C awk '
                    { gsub(/\r/, "") }
                    tolower($0) ~ /<defunct>/ { next }
                    $1 == "nobody" {
                        if ($8 ~ /^Z/ || $7 ~ /^Z/) next
                        if ($0 ~ /\/bin\/httpd|httpd([ \t]|$)/) next
                        fn = FILENAME; sub(/^.*\//, "", fn)
                        printf "%s:%d:%s\n", fn, FNR, $0
                    }
                ' "${ps_files[@]}" 2>/dev/null | head -n 10)
                [ -n "$nobody_susp" ] && SUSP="${SUSP}${SUSP:+$'\n'}${nobody_susp}"
            fi
            if [ -s "$sroot/shell/lsof_VlR.out" ]; then
                local nr_port
                nr_port=$(LC_ALL=C grep -Hin "UDP \*:18634" "$sroot/shell/lsof_VlR.out" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | head -n 5)
                [ -n "$nr_port" ] && SUSP="${SUSP}${SUSP:+$'\n'}${nr_port}"
            fi
            if [ -n "$SUSP" ]; then
                sec_flags=$((sec_flags + 1))
                echo -e "\e[31m  [SUSPICIOUS PROCESS / LISTENER IOCs]:\e[0m"
                echo "$SUSP" | sed 's/^/    /'
            else
                echo "  -> Clean (No reverse shells, live non-httpd nobody processes, or temp-path binaries)."
            fi
        fi

        # 2. Webshell, LogonPoint/a Archive & Tampered Web Root Audit
        echo -e "\n\e[1;36m[2. Webshell, LogonPoint/a Exfil & Tampered Web Root Hunt]:\e[0m"
        local ws_dirs=() wd
        for wd in "$sroot/netscaler/logon/LogonPoint" "$sroot/var/netscaler/logon/LogonPoint" "$sroot/var/netscaler/logon/themes" "$sroot/var/vpn/vpn" "$sroot/var/vpn/themes" "$sroot/netscaler/ns_gui" "$sroot/nsconfig/htmlinjection"; do
            [ -d "$wd" ] && ws_dirs+=("$wd")
        done
        local WS_HITS=""
        if [ ${#ws_dirs[@]} -gt 0 ]; then
            WS_HITS=$(find "${ws_dirs[@]}" -maxdepth 4 -type f \( -name "*.php" -o -name "*.jsp" -o -name "*.phtml" -o -name "*.py" -o -name "*.sh" -o -name "*.pl" \) 2>/dev/null | grep -viE '/(logout|index|login|epa|tmindex|receiver|resources)/|nstrace|logonpoint/custom/script\.js|themes/EULA/eula_upgrade\.pl' | head -n 20)
        fi
        local lp_a
        for lp_a in "$sroot/var/netscaler/logon/LogonPoint/a" "$sroot/netscaler/logon/LogonPoint/a"; do
            [ -f "$lp_a" ] && WS_HITS="${WS_HITS}${WS_HITS:+$'\n'}${lp_a} [CRITICAL: LogonPoint/a config-exfil archive]"
        done
        local ls_ioc_files=() lsf
        for lsf in "$sroot/shell/ls_lRtrp.out" "$sroot/shell/ls_lRtrp_var.out"; do
            [ -s "$lsf" ] && ls_ioc_files+=("$lsf")
        done
        if [ ${#ls_ioc_files[@]} -gt 0 ]; then
            local ls_hits
            ls_hits=$(LC_ALL=C awk '
                { gsub(/\r/, ""); fn = FILENAME; sub(/^.*\//, "", fn) }
                /^\/var\/netscaler\/logon\/LogonPoint:$/ { in_lp = 1; next }
                in_lp && /^$/ { in_lp = 0; next }
                in_lp && /^\/.*:$/ { in_lp = 0 }
                in_lp && $NF == "a" && $1 ~ /^-/ { printf "%s:%d:/var/netscaler/logon/LogonPoint/a (%s)\n", fn, FNR, $0 }
                /(PersonalBookmak\.pl|AJ3UBK2MP\.pl|\/netscaler\/portal\/scripts\/.*\.(xml|pl|sh|php)|\/var\/nstmp\/\.nscache|\/var\/tmp\/netscalerd|\/tmp\/\.init)/ {
                    printf "%s:%d:%s\n", fn, FNR, $0
                }
            ' "${ls_ioc_files[@]}" 2>/dev/null | head -n 15)
            [ -n "$ls_hits" ] && WS_HITS="${WS_HITS}${WS_HITS:+$'\n'}${ls_hits}"
        fi
        if [ -n "$WS_HITS" ]; then
            sec_flags=$((sec_flags + 1))
            echo -e "\e[31m  [REVIEW] Unexpected script/PHP/dropper files in web roots or file listings:\e[0m"
            echo "$WS_HITS" | sed "s|^$sroot/||; s/^/    /"
        else
            echo "  -> Clean (No LogonPoint/a archive or unexpected PHP/JSP/PY/SH files found)."
        fi

        # 3. Persistence Audit (Crontabs, rc.netscaler, rc.local, SSH authorized_keys)
        echo -e "\n\e[1;36m[3. Persistence Audit (Cron, rc.netscaler & SSH authorized_keys)]:\e[0m"
        local pers_found=0
        local pf
        local stock_cron_re='curl[[:space:]]+https?://(localhost|127\.0\.0\.1)(:[0-9]+)?/?[[:space:]]+-o[[:space:]]+/dev/null'
        for pf in "$sroot/nsconfig/rc.netscaler" "$sroot/etc/rc.local" "$sroot/etc/crontab"; do
            if [ -s "$pf" ]; then
                local p_bad
                p_bad=$(grep -inE 'curl|wget|fetch|(^|[[:space:];|&(])(nc|ncat)[[:space:]]|base64|/dev/tcp|python[0-9.]*[[:space:]]+-c|chmod[[:space:]]+\+x[[:space:]]+/tmp|/var/tmp/' "$pf" 2>/dev/null | grep -vE '^[0-9]+:[[:space:]]*#' | awk -v sre="$stock_cron_re" 'tolower($0) ~ sre && $0 !~ /(\|\||\||;|&&|`|\$\()/ { next } { print }' | head -n 8)
                if [ -n "$p_bad" ]; then
                    pers_found=1
                    sec_flags=$((sec_flags + 1))
                    echo -e "\e[31m  [SUSPICIOUS in ${pf#$sroot/}]:\e[0m"
                    echo "$p_bad" | sed 's/^/    /'
                fi
            fi
        done
        if [ -d "$sroot/var/cron/tabs" ]; then
            local cron_bad
            cron_bad=$(grep -HinE 'curl|wget|fetch|(^|[[:space:];|&(])(nc|ncat)[[:space:]]|base64|/dev/tcp|/tmp/|python[0-9.]*[[:space:]]+-c' "$sroot/var/cron/tabs"/* 2>/dev/null | sed 's|^/[^:]*/||' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | awk -v sre="$stock_cron_re" 'tolower($0) ~ sre && $0 !~ /(\|\||\||;|&&|`|\$\()/ { next } { print }' | head -n 8)
            if [ -n "$cron_bad" ]; then
                pers_found=1
                sec_flags=$((sec_flags + 1))
                echo -e "\e[31m  [SUSPICIOUS Cron Entries]:\e[0m"
                echo "$cron_bad" | sed 's/^/    /'
            fi
        fi
        local ak
        for ak in "$sroot/root/.ssh/authorized_keys" "$sroot/nsconfig/ssh/authorized_keys"; do
            if [ -s "$ak" ]; then
                local ak_cnt
                ak_cnt=$(grep -cvE '^[[:space:]]*(#|$)' "$ak" 2>/dev/null | awk '{s+=$1} END {print s+0}')
                if [ "$ak_cnt" -gt 0 ]; then
                    pers_found=1
                    echo "  [SSH Keys] ${ak#$sroot/}: $ak_cnt key(s) present (verify authorized):"
                    grep -vE '^[[:space:]]*(#|$)' "$ak" 2>/dev/null | awk '{ print "    - " $1 " ... " $NF }' | head -n 6
                fi
            fi
        done
        [ "$pers_found" -eq 0 ] && echo "  -> Clean (No suspicious cron/rc persistence or extra SSH keys found)."

        # 4. Rogue Admin Accounts & Config Security Posture (ADC/BLX ns.conf)
        if [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
            echo -e "\n\e[1;36m[4. Local Admin Accounts & Config Security Posture (ns.conf)]:\e[0m"
            local sys_users
            sys_users=$(awk '/^add system user / { gsub(/\r|"/, "", $4); print $4 }' "$_NS_CONF" 2>/dev/null | sort -u | awk '{ out = out (out ? ", " : "") $0 } END { print out }')
            [ -n "$sys_users" ] && echo "  Local System Users : $sys_users" || echo "  Local System Users : Default (nsroot only)"

            local super_binds
            super_binds=$(grep -iE '^bind system user .* superuser' "$_NS_CONF" 2>/dev/null | awk '{ gsub(/\r|"/, "", $4); print $4 }' | sort -u | awk '{ out = out (out ? ", " : "") $0 } END { print out }')
            [ -n "$super_binds" ] && echo "  Superuser Bindings : $super_binds"

            local weak_tls
            weak_tls=$(grep -iE '^(add|set) ssl (vserver|service|serviceGroup|profile) .*-(ssl3|tls1|tls11)[[:space:]]+ENABLED' "$_NS_CONF" 2>/dev/null | wc -l | tr -d ' ')
            if [ "${weak_tls:-0}" -gt 0 ]; then
                echo -e "\e[33m  [POSTURE] Legacy SSLv3/TLS1.0/TLS1.1 enabled on $weak_tls SSL object(s)\e[0m"
            else
                echo "  Legacy TLS Posture : Clean (No explicit SSLv3/TLS1.0/TLS1.1 ENABLED lines)"
            fi

            local mgmt_snip
            mgmt_snip=$(awk '
                { gsub(/\r/, "") }
                /^set ns ip / && $0 ~ /-mgmtAccess[[:space:]]+ENABLED/ { ma[$4] = 1 }
                /^add ns ip / {
                    ip = $4
                    if (ip == "127.0.0.1") next
                    if ($0 ~ /-mgmtAccess[[:space:]]+ENABLED/) ma[ip] = 1
                    if ($0 ~ /-(gui|ssh)[[:space:]]+ENABLED/) gs[ip] = $0
                }
                END {
                    for (ip in gs) if (ip in ma) printf "    - %s (%s)\n", ip, substr(gs[ip], 1, 100)
                }
            ' "$_NS_CONF" 2>/dev/null | head -n 6)
            if [ -n "$mgmt_snip" ]; then
                echo -e "\e[33m  [POSTURE] Management (GUI/SSH + -mgmtAccess ENABLED) exposed on SNIP/VIP:\e[0m"
                echo "$mgmt_snip"
            fi
        fi

        # 5. Management Logins (auth.log*) & High-Risk CLI Commands (ns.log*)
        echo -e "\n\e[1;36m[5. Management Logins (auth.log*) & High-Risk CLI Audit]:\e[0m"
        if [ -d "$sroot/var/log" ]; then
            _ns_spin_start "nssec: scanning newest auth.log* for SSH/GUI logins"
            local auth_files=() af
            while IFS= read -r af; do [ -n "$af" ] && auth_files+=("$af"); done < <(_ns_collect_logs "$sroot/var/log" 3 "auth.log")
            local FAIL_AUTH="" SUCC_AUTH=""
            if [ ${#auth_files[@]} -gt 0 ]; then
                FAIL_AUTH=$(LC_ALL=C zgrep -ihE "Failed password|authentication error" "${auth_files[@]}" 2>/dev/null | grep -oE "for [a-zA-Z0-9_-]+ from [0-9\.]+" | sort | uniq -c | sort -nr | head -n 10)
                SUCC_AUTH=$(LC_ALL=C zgrep -ihE "Accepted password|session opened|Accepted publickey" "${auth_files[@]}" 2>/dev/null | grep -oE "for [a-zA-Z0-9_-]+ from [0-9\.]+" | sort | uniq -c | sort -nr | head -n 10)
            fi
            _ns_spin_stop
            echo "  [FAILED SSH/GUI Attempts (Count | User/IP)]:"
            [ -n "$FAIL_AUTH" ] && echo "$FAIL_AUTH" | sed 's/^/    /' || echo "    -> No failures found."
            echo "  [SUCCESSFUL SSH/GUI Logins (Count | User/IP)]:"
            [ -n "$SUCC_AUTH" ] && echo "$SUCC_AUTH" | sed 's/^/    /' || echo "    -> No successful logins found."

            local nsl_files=() nf
            while IFS= read -r nf; do [ -n "$nf" ] && nsl_files+=("$nf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "ns.log")
            if [ ${#nsl_files[@]} -gt 0 ]; then
                _ns_spin_start "nssec: scanning newest ns.log* for risky CLI, AAA injection & exploit probes"
                local nsl_parsed
                nsl_parsed=$(LC_ALL=C zcat -f "${nsl_files[@]}" 2>/dev/null | LC_ALL=C awk '
                    BEGIN { bleed=0; waf=0; bot=0; rn=0; inj=0 }
                    {
                        if ($0 ~ /CMD_EXECUTED.*(add system user|set system user|bind system user|shell[ \t]|rm -rf)/) {
                            rn++; rbuf[(rn-1)%8+1] = substr($0, 1, 300)
                        }
                        if (index($0, "LOGIN_FAILED") > 0) {
                            if (index($0, "${IFS}") > 0 || $0 ~ /;(curl|fetch|wget|tar|sh|bash)/ || index($0, "LogonPoint/a") > 0 || $0 ~ /pitboss.*NSPPE/ || $0 ~ /\|[ \t]*(sh|bash)/) {
                                inj++
                                ibuf[(inj-1)%5+1] = substr($0, 1, 260)
                            }
                            if (match($0, /User [^ ]+ - Client_ip [0-9.]+/)) {
                                uip = substr($0, RSTART, RLENGTH)
                                lf[uip]++
                            }
                        }
                        if (index($0, "/oauth/idp/.well-known/openid-configuration") > 0) bleed++
                        if ($0 ~ /APPFW_.*(BLOCKED|DROPPED|VIOLATION|<blocked>)/) waf++
                        if ($0 ~ /BOT_.*_BLOCKED/) bot++
                    }
                    END {
                        printf "CNT|%d|%d|%d|%d\n", bleed, waf, bot, inj
                        start = (rn > 8) ? (rn - 8 + 1) : 1
                        for (i = start; i <= rn; i++) printf "RISKY|%s\n", rbuf[(i-1)%8+1]
                        ist = (inj > 5) ? (inj - 4) : 1
                        for (i = ist; i <= inj; i++) printf "INJ|%s\n", ibuf[(i-1)%5+1]
                        for (k in lf) printf "LFAIL|%d|%s\n", lf[k], k
                    }
                ')
                local risky_cli VPN_FAIL bleed_cnt waf_cnt bot_cnt inj_cnt
                IFS='|' read -r _ bleed_cnt waf_cnt bot_cnt inj_cnt <<< "$(echo "$nsl_parsed" | grep '^CNT|' | head -n 1)"
                bleed_cnt=${bleed_cnt:-0}; waf_cnt=${waf_cnt:-0}; bot_cnt=${bot_cnt:-0}; inj_cnt=${inj_cnt:-0}
                risky_cli=$(echo "$nsl_parsed" | awk -F'|' '$1=="RISKY" { sub(/^RISKY\|/, ""); print }')
                if [ -n "$risky_cli" ]; then
                    echo "  [High-Risk CLI Commands (CMD_EXECUTED)]:"
                    echo "$risky_cli" | sed 's/^/    /'
                fi

                echo -e "\n\e[1;36m[6. Gateway / AAA Brute-Force, Command-Injection & WAF Signals (newest ns.log*)]:\e[0m"
                VPN_FAIL=$(echo "$nsl_parsed" | awk -F'|' '$1=="LFAIL" { printf "%7d %s\n", $2, $3 }' | sort -nr | head -n 10)
                echo "  [Top 10 Gateway/AAA LOGIN_FAILED]:"
                [ -n "$VPN_FAIL" ] && echo "$VPN_FAIL" | sed 's/^/    /' || echo "    -> No Gateway login failures found."
                if [ "$inj_cnt" -gt 0 ]; then
                    sec_flags=$((sec_flags + 1))
                    echo -e "\e[31m  [ACTIVE ATTACK] Gateway Username Shell-Injection Payloads: $inj_cnt hit(s)!\e[0m"
                    echo "                  (Note: per-username maxLoginAttempts will not block rotating payloads; use CLIENT.IP.SRC rate-limiting / WAF / FW block)"
                    echo "$nsl_parsed" | awk -F'|' '$1=="INJ" { sub(/^INJ\|/, ""); print "    " $0 }'
                fi
                if [ "$bleed_cnt" -gt 0 ]; then
                    sec_flags=$((sec_flags + 1))
                    echo -e "\e[31m  [EXPLOIT PROBE] /oauth/idp/.well-known/openid-configuration hits: $bleed_cnt (check CVE-2023-4966)\e[0m"
                fi
                echo "  [WAF / Bot Attack Telemetry] AppFW blocks: $waf_cnt | Bot blocks: $bot_cnt"
                _ns_spin_stop
            fi
        else
            echo "  -> No var/log directory found."
        fi

        echo -e "\n\e[1;36m[7. Shell History Audit (bash.log*/sh.log*) & MGMT HTTP (httpaccess*.log*)]:\e[0m"
        if [ -d "$sroot/var/log" ]; then
            local sh_files=() shf
            while IFS= read -r shf; do [ -n "$shf" ] && sh_files+=("$shf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "bash.log" "sh.log")
            if [ ${#sh_files[@]} -gt 0 ]; then
                local risky_sh sh_ioc_re sh_wl_re
                sh_ioc_re='((curl|wget|fetch)[[:space:]][^"'"'"']*(\||(-o|-O|>)[[:space:]]*(/(var/)?tmp/|/dev/shm/|/var/netscaler/|/netscaler/|/var/vpn/)|\.(sh|py|pl|php|jsp|phtml)([[:space:]"'"'"']|$))|(^|[[:space:]"'"'"';|&(])(nc|ncat|socat)[[:space:]]|python[0-9.]*[[:space:]]+-c|perl[[:space:]]+-e|php[[:space:]]+-r|base64[[:space:]]+-d|/dev/tcp/|chmod[[:space:]]+[+]x|/var/netscaler/logon|/netscaler/portal|/etc/crontab|authorized_keys|rm[[:space:]]+-rf[[:space:]]+/)'
                sh_wl_re='ns_cleanup|mastools|telemetry_orchestrator|admautoreg|NS_PYSTACK_OK|hello NS Console'
                risky_sh=$(LC_ALL=C zgrep -HinE "$sh_ioc_re" "${sh_files[@]}" 2>/dev/null | LC_ALL=C grep -viE "$sh_wl_re" | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-280 | tail -n 10)
                if [ -n "$risky_sh" ]; then
                    sec_flags=$((sec_flags + 1))
                    echo -e "\e[31m  [SUSPICIOUS SHELL CMDS in bash.log*/sh.log*]:\e[0m"
                    echo "$risky_sh" | sed 's/^/    /'
                else
                    echo "  [Shell Audit (bash.log*/sh.log*)]: Checked ${#sh_files[@]} file(s) -- no high-risk shell commands."
                fi
            else
                echo "  [Shell Audit]: No bash.log* or sh.log* found."
            fi

            local ha_files=() haf
            while IFS= read -r haf; do [ -n "$haf" ] && ha_files+=("$haf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "httpaccess.log" "httpaccess-vpn.log")
            if [ ${#ha_files[@]} -gt 0 ]; then
                local ha_idx_rce
                ha_idx_rce=$(LC_ALL=C zgrep -HinE 'INDEX:|(/\.\./|%2e%2e).*HTTP/[0-2]\.[0-9]"[[:space:]]+200([[:space:]]|$)' "${ha_files[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-260 | tail -n 8)
                if [ -n "$ha_idx_rce" ]; then
                    sec_flags=$((sec_flags + 1))
                    echo -e "\e[31m  [CRITICAL HTTP IOC (INDEX: staging or HTTP 200 traversal in httpaccess*.log*)]:\e[0m"
                    echo "$ha_idx_rce" | sed 's/^/    /'
                fi
                local mgmt_ha=() mf
                while IFS= read -r mf; do [ -n "$mf" ] && mgmt_ha+=("$mf"); done < <(_ns_collect_logs "$sroot/var/log" 2 "httpaccess.log")
                if [ ${#mgmt_ha[@]} -gt 0 ]; then
                    local ha_susp
                    ha_susp=$(LC_ALL=C zgrep -HinE '(\.\./|%2e%2e|/vpns/portal/scripts/|/logon/LogonPoint/.*\.(php|jsp|phtml)|HTTP/[0-9.]+"[[:space:]]+(401|403)[[:space:]]+)' "${mgmt_ha[@]}" 2>/dev/null | LC_ALL=C grep -viE '"[A-Z]+[[:space:]]+/nitro/v1/[^"]*sessionid=[^"]*HTTP/[0-9.]+"[[:space:]]+(401|403)[[:space:]]+[0-9]+[[:space:]]+"-"[[:space:]]+"(CONSOLE_CLOUD_AGENT|MAS_AGENT|ADM_AGENT)"' | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-260 | tail -n 8)
                    if [ -n "$ha_susp" ]; then
                        echo -e "\e[33m  [MGMT HTTP Notable Hits (httpaccess.log*)]:\e[0m"
                        echo "$ha_susp" | sed 's/^/    /'
                    fi
                fi
            fi
        fi

        if [ -s "$sroot/var/nslog/signedexe.log" ]; then
            local se_bad
            se_bad=$(grep -iE 'unsigned|fail|mismatch|tamper|denied|violation|invalid|error' "$sroot/var/nslog/signedexe.log" 2>/dev/null | tail -n 8)
            if [ -n "$se_bad" ]; then
                sec_flags=$((sec_flags + 1))
                echo -e "\e[31m  [SIGNED-EXE INTEGRITY ALERT (var/nslog/signedexe.log)]:\e[0m"
                echo "$se_bad" | sed 's/^/    /'
            else
                echo "  [Signed-Exe Integrity (signedexe.log)]: Present -- no integrity violations."
            fi
        fi

        echo -e "\n-----------------------------------------------------------------------"
        if [ "$sec_flags" -eq 0 ]; then
            echo -e "\e[32m  [NSSEC VERDICT: ALL CLEAR] Zero high-confidence IOCs flagged.\e[0m"
        else
            echo -e "\e[31m  [NSSEC VERDICT: REVIEW REQUIRED] $sec_flags high-signal security finding(s) above.\e[0m"
        fi
        echo ""
    } | _nspage
}

# --------------------------------------------------------------------
# 6. MULTI-FOLDER TELEMETRY (allnewnslog -- FIXED -d MODE + OPTIONAL -T)
# --------------------------------------------------------------------
allnewnslog() {
    case "$1" in
        -h|--help)
            echo "Usage: allnewnslog [display_mode] [interval_sec]"
            echo ""
            echo "What it does:"
            echo "  Loops through all var/nslog/newnslog* folders in the bundle and runs"
            echo "  'nsconmsg -K <dir> -d <display_mode> [-T <interval_sec>] -s disptime=1'."
            echo ""
            echo "Parameters:"
            echo "  display_mode   nsconmsg -d mode (default: event)."
            echo "                 Common values: event | consmsg | stats | current | oldconmsg | statns"
            echo "  interval_sec   Optional -T sampling interval in seconds (e.g., 300)."
            echo ""
            echo "Examples:"
            echo "  allnewnslog                -> Dump HA/entity events across all newnslog* folders"
            echo "  allnewnslog consmsg        -> Dump console/panic messages across all newnslog* folders"
            echo "  allnewnslog stats 300      -> Dump 300s interval stats across all newnslog* folders"
            return 0
            ;;
    esac

    _ns_ctx || return 1
    _have nsconmsg || { echo "[ERROR] nsconmsg not in PATH"; return 1; }

    local mode="${1:-event}"
    local interval="${2:-}"
    local nslog_dir="$_NS_ROOT/var/nslog"
    [ -d "$nslog_dir" ] || { echo "[ERROR] no var/nslog under $_NS_ROOT"; return 1; }

    find "$nslog_dir" -maxdepth 1 -type d -name 'newnslog*' -print0 | while IFS= read -r -d '' i; do
        printf '\033[1;33m------------------------ %s (mode: %s%s) ------------------------\033[0m\n' "$i" "$mode" "${interval:+, -T $interval}"
        if [ -n "$interval" ]; then
            nsconmsg -K "$i" -d "$mode" -T "$interval" -s disptime=1
        else
            nsconmsg -K "$i" -d "$mode" -s disptime=1
        fi
    done | _nspage
}

# --------------------------------------------------------------------
# 7. RAW LOG EXTRACTORS & VIEWERS (UNFILTERED, SAFE GREP & ARRAYS)
# --------------------------------------------------------------------
nsps() {
    case "$1" in
        -h|--help)
            echo "Usage: nsps [pattern]"
            echo ""
            echo "What it does:"
            echo "  Views or searches the bundle's process snapshot automatically across"
            echo "  ps-aluxHwr.out (ADC), ps-aluxwr.out (Console/Agent/SDX/BLX), or ps-aux.out (BLX)."
            echo ""
            echo "Examples:"
            echo "  nsps           -> View full process table"
            echo "  nsps NSPPE     -> Filter for NetScaler Packet Engine processes"
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    echo -e "\n\e[1m[Hunting processes in ps-alux* / ps-aux*...]\e[0m"
    if [ -z "$1" ]; then
        local PS_FILE
        PS_FILE=$(find "$sroot" -maxdepth 3 \( -name "ps-aluxHwr.out" -o -name "ps-aluxwr.out" -o -name "ps-alux*" -o -name "ps-aux*" \) 2>/dev/null | head -n 1)
        [ -n "$PS_FILE" ] && cat "$PS_FILE" | _nspage || echo " -> No ps output file found in bundle."
    else
        find "$sroot" -maxdepth 3 \( -name "ps-alux*" -o -name "ps-aux*" \) -exec grep -HinE -- "$1" {} + 2>/dev/null | _nspage
    fi
}

nscrashes() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nscrashes"
            echo ""
            echo "What it does:"
            echo "  Comprehensive offline Crash, Watchdog, Memory & Hardware Fault analyzer:"
            echo "    1. Core/crash inventory (var/crash, var/core, directory_listing.txt, ls_lRtrp.out,"
            echo "       core_not_uploaded.out, UNO_*.txt & all-PE same-second aggregate-stats signature)."
            echo "    2. nsaaad Hang (SIGABRT + Missed 5 heartbeats -> LDAPS mgmt CPU) vs Crash (SIGSEGV/SIGBUS)."
            echo "    3. Offline Memory checks: Bad-RAM compare across dmesg.boot/.last/.prev (build+serial"
            echo "       guarded, non-VPX), swap zone exhausted, and shell/fstat.out top-10 open-FD census."
            echo "    4. Offline Hardware checks: MegaCli64 RAID BBU, Interrupt flood, and PHY_STATUS errors."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    echo -e "\n\e[1m[Hunting Core/Crash Dumps, nsaaad Hang/Crash, Memory & Hardware Faults...]\e[0m"
    {
        if [ -f "$_NS_ROOT/offline_analysis/core_not_uploaded.out" ]; then
            echo "[WARNING] offline_analysis/core_not_uploaded.out is present (cores existed on box but were NOT uploaded!):"
            head -n 20 "$_NS_ROOT/offline_analysis/core_not_uploaded.out" | sed 's/^/  /'
            echo ""
        fi
        local phys
        phys=$(find "$sroot/var" -maxdepth 4 -type f \( -path "*/var/crash/*" -o -path "*/var/core/*" \) ! -name "directory_listing.txt" ! -name "bounds" ! -name "UNO_*.txt" ! -name "*.gdb" ! -name "pitboss_policy*" ! -name "newnslog*" ! -name "newproflog*" ! -name "support*.tgz" ! -name "*.out" ! -name "*.log" -exec ls -lah {} + 2>/dev/null)
        [ -n "$phys" ] && { echo "[Physical Core/Crash Files]:"; echo "$phys" | sed 's/^/  /'; echo ""; }

        local inv
        inv=$(find "$sroot/var" -maxdepth 3 -type f \( -path "*/var/crash/directory_listing.txt" -o -path "*/var/core/directory_listing.txt" \) -exec cat {} + 2>/dev/null | _ns_filter_core_listing)
        if [ -z "$inv" ] && [ -s "$sroot/shell/ls_lRtrp.out" ]; then
            inv=$(awk '
                { gsub(/\r/, "") }
                /^\/var\/(core|crash)(\/[0-9]+)?:$/ { in_c = 1; dir = $0; sub(/:$/, "", dir); next }
                in_c && /^$/ { in_c = 0; next }
                in_c && /^\// { in_c = 0 }
                in_c && $1 ~ /^-/ { print dir "/" $NF " (" $5 "B, " $6 " " $7 " " $8 ")" }
            ' "$sroot/shell/ls_lRtrp.out" 2>/dev/null | _ns_filter_core_listing)
        fi
        [ -n "$inv" ] && { echo "[directory_listing.txt Inventory]:"; echo "$inv" | sed 's/^/  /'; echo ""; }

        local ppe_burst
        ppe_burst=$(printf '%s\n%s\n' "$phys" "$inv" | grep "NSPPE-" | grep -oE '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]+[[:space:]]+[0-9][0-9]:[0-9][0-9]' | sort | uniq -c | awk '$1 >= 2 { print $1 " NSPPE cores at " $2 " " $3 " " $4 }' | head -n 3)
        if [ -n "$ppe_burst" ]; then
            echo -e "\e[33m[Multi-PE Simultaneous NSPPE Core Signature]:\e[0m"
            echo "$ppe_burst" | sed 's/^/  - /'
            echo "    Hint: Simultaneous all-PE user-space NSPPE cores with empty /var/crash typically indicate an"
            echo "          aggregate-stats broadcast crash (check ns.log* for preceding runtime 'set ' commands)."
            echo ""
        fi

        local uno
        uno=$(find "$sroot/var" -maxdepth 4 -type f -name "UNO_*.txt" 2>/dev/null)
        if [ -n "$uno" ]; then
            echo "[UNO Crash Analysis Summaries]:"
            while IFS= read -r uf; do
                [ -z "$uf" ] && continue
                echo "  --- $uf ---"
                head -n 25 "$uf" | sed 's/^/    /'
            done <<< "$uno"
            echo ""
        fi

        if [ -d "$sroot/var/log" ]; then
            local cr_nsl=() cr_msg=() lf
            while IFS= read -r lf; do [ -n "$lf" ] && cr_nsl+=("$lf"); done < <(_ns_collect_logs "$sroot/var/log" 3 "ns.log")
            while IFS= read -r lf; do [ -n "$lf" ] && cr_msg+=("$lf"); done < <(_ns_collect_logs "$sroot/var/log" 3 "messages")
            local aaad_core_cnt
            aaad_core_cnt=$(printf '%s\n%s\n' "$phys" "$inv" | grep -ci "nsaaad" 2>/dev/null | awk '{s+=$1} END {print s+0}')
            local has_saml=0
            [ -n "${_NS_CONF:-}" ] && [ -r "$_NS_CONF" ] && grep -qiE 'add authentication saml(Action|IdPProfile)' "$_NS_CONF" 2>/dev/null && has_saml=1

            if [ ${#cr_nsl[@]} -gt 0 ] || [ ${#cr_msg[@]} -gt 0 ]; then
                local log_diag
                log_diag=$(LC_ALL=C zcat -f "${cr_nsl[@]}" "${cr_msg[@]}" 2>/dev/null | LC_ALL=C awk '
                    {
                        gsub(/\r/, "")
                        if (index($0, "LOGIN_FAILED") > 0 || index($0, "CMD_EXECUTED") > 0) next
                        low = tolower($0)
                        if (low ~ /sending sigabrt to nsaaad/ || (low ~ /nsaaad/ && low ~ /missed \([0-9]+\) heartbeats/)) aaad_abrt++
                        if (low ~ /nsaaad/ && (low ~ /signal (10|11)|segmentation fault|sigsegv|sigbus/)) aaad_segv++
                        if (low ~ /nsconfigd/ && low ~ /signal 11/) cfgd_segv++
                        if (low ~ /nsnetsvc/ && low ~ /signal 6/) netsvc_abrt++
                        if (low ~ /swap zone exhausted|swap_pager_getswapspace.*failed/) swap_ex++
                        if (low ~ /interrupt flood/) { iflood++; if_last = substr($0, 1, 220) }
                        if ($0 ~ /Unable to read reg PHY_STATUS/) phy_err++
                    }
                    END {
                        printf "CNT|%d|%d|%d|%d|%d|%d|%d\n", aaad_abrt, aaad_segv, cfgd_segv, netsvc_abrt, swap_ex, iflood, phy_err
                        if (if_last != "") printf "IFLOOD|%s\n", if_last
                    }
                ')
                local aaad_abrt aaad_segv cfgd_segv netsvc_abrt swap_ex iflood phy_err
                IFS='|' read -r _ aaad_abrt aaad_segv cfgd_segv netsvc_abrt swap_ex iflood phy_err <<< "$(echo "$log_diag" | grep '^CNT|' | head -n 1)"
                aaad_abrt=${aaad_abrt:-0}; aaad_segv=${aaad_segv:-0}; swap_ex=${swap_ex:-0}; iflood=${iflood:-0}; phy_err=${phy_err:-0}

                if [ "$aaad_abrt" -gt 0 ] || [ "$aaad_segv" -gt 0 ] || [ "${aaad_core_cnt:-0}" -gt 0 ]; then
                    echo -e "\e[1;36m[nsaaad Hang vs Crash Discriminator]:\e[0m"
                    if [ "$aaad_abrt" -gt 0 ] && [ "$aaad_segv" -eq 0 ]; then
                        echo -e "\e[33m  -> [HANG / WATCHDOG KILL] nsaaad SIGABRT / Missed Heartbeats=$aaad_abrt | Segfaults=0 (Cores=$aaad_core_cnt)\e[0m"
                        echo "     Root pattern: synchronous LDAPS/CRL stall on single management CPU (NOT a memory-corruption crash)."
                        echo "     Fix: offload LDAPS to an on-box TCP->SSL_TCP LB vServer and lower DEBUG syslog."
                    elif [ "$aaad_segv" -gt 0 ] || { [ "${aaad_core_cnt:-0}" -ge 10 ] && [ "$has_saml" -eq 1 ]; }; then
                        echo -e "\e[31m  -> [TRUE CRASH] nsaaad signal 10/11 crashes=$aaad_segv | nsaaad cores=$aaad_core_cnt | SAML=$has_saml\e[0m"
                        [ "$has_saml" -eq 1 ] && echo "     If SAML is active on 14.1 < 73.41, verify CTX697174 crafted SAML XML canonicalization DoS & run nssec."
                    else
                        echo "  -> nsaaad core(s) present ($aaad_core_cnt) without active log window match; inspect backtrace."
                    fi
                    echo ""
                fi
                if [ "${cfgd_segv:-0}" -gt 0 ] && [ "${netsvc_abrt:-0}" -gt 0 ]; then
                    echo -e "\e[33m[MPRD Mgmt-Daemon Crash Loop]: nsconfigd sig11 ($cfgd_segv) + nsnetsvc sig6 ($netsvc_abrt) -- data-plane PEs stay UP while mgmt plane loops.\e[0m\n"
                fi
                [ "$swap_ex" -gt 0 ] && echo -e "\e[31m[MEMORY ALERT] 'swap zone exhausted' / swap_pager failure logged $swap_ex time(s) in messages*!\e[0m\n"
                if [ "$iflood" -gt 0 ]; then
                    echo -e "\e[31m[HARDWARE ALERT] Interrupt flood logged $iflood time(s):\e[0m"
                    echo "$log_diag" | awk -F'|' '$1=="IFLOOD" { sub(/^IFLOOD\|/, ""); print "  " $0 }'
                    echo ""
                fi
                [ "$phy_err" -gt 0 ] && echo -e "\e[31m[HARDWARE ALERT] Management NIC PHY read failure ('Unable to read reg PHY_STATUS') logged $phy_err time(s) in messages*!\e[0m\n"
            fi
        fi

        if [ -r "$sroot/var/nslog/dmesg.boot" ]; then
            if ! grep -qiE "Virtual Platform|Virtual Appliance" "$sroot/var/nslog/dmesg.boot" 2>/dev/null; then
                local dmesg_list=("$sroot/var/nslog/dmesg.boot")
                [ -r "$sroot/var/nslog/dmesg.last" ] && dmesg_list+=("$sroot/var/nslog/dmesg.last")
                [ -r "$sroot/var/nslog/dmesg.prev" ] && dmesg_list+=("$sroot/var/nslog/dmesg.prev")
                if [ ${#dmesg_list[@]} -ge 2 ]; then
                    local ram_chk
                    ram_chk=$(awk '
                        FNR == 1 { idx++; files[idx] = FILENAME; sub(/^.*\//, "", files[idx]) }
                        { gsub(/\r/, "") }
                        /usr\.src/ { bld[idx] = $0 }
                        /^avail memory[ \t]*=/ { av[idx] = $4; av_line[idx] = $0 }
                        /platform:.*serial/ {
                            s = $0
                            if (match(s, /serial[ \t]+[^ \t]+/)) {
                                st = substr(s, RSTART, RLENGTH); sub(/^serial[ \t]+/, "", st); ser[idx] = st
                            }
                        }
                        END {
                            for (i = 1; i <= idx; i++) {
                                if (av_line[i] != "") printf "ROW|%s|avail=%s|serial=%s\n", files[i], av[i], (ser[i]?ser[i]:"?")
                            }
                            for (i = 1; i < idx; i++) {
                                if (av[i] != "" && av[i+1] != "" && bld[i] != "" && bld[i] == bld[i+1] && ser[i] != "" && ser[i] == ser[i+1] && av[i] != av[i+1]) {
                                    printf "ALERT|Available RAM changed between %s (%s) and %s (%s) on identical build & chassis serial (%s) -- suspect DIMM dropout / RMA candidate!\n", files[i], av[i], files[i+1], av[i+1], ser[i]
                                }
                            }
                        }
                    ' "${dmesg_list[@]}" 2>/dev/null)
                    if [ -n "$ram_chk" ]; then
                        echo -e "\e[1;36m[Physical RAM Continuity Across Reboots (dmesg.boot/.last/.prev)]:\e[0m"
                        echo "$ram_chk" | awk -F'|' '$1=="ROW" { print "  " $2 ": " $3 " (" $4 ")" }'
                        echo "$ram_chk" | grep -q "^ALERT|" && echo -e "\e[31m  [CRITICAL] $(echo "$ram_chk" | awk -F'|' '$1=="ALERT" {print $2; exit}')\e[0m"
                        echo ""
                    fi
                fi
            fi
        fi

        if [ -s "$sroot/shell/fstat.out" ]; then
            echo -e "\e[1;36m[Top 10 Open File-Descriptor Holders (shell/fstat.out)]:\e[0m"
            awk '$1 != "USER" && NF >= 2 { c[$2]++ } END { for (p in c) printf "%8d  %s\n", c[p], p }' "$sroot/shell/fstat.out" 2>/dev/null | sort -rn | head -n 10 | sed 's/^/  /'
            echo ""
        fi

        if [ -s "$sroot/shell/MegaCli64_AdpBbuCmd.out" ]; then
            echo -e "\e[1;36m[RAID Battery Backup Unit (shell/MegaCli64_AdpBbuCmd.out)]:\e[0m"
            local bbu_st bbu_cap
            bbu_st=$(awk -F':' 'tolower($1) ~ /battery state/ { gsub(/^[ \t]+|[ \t\r]+$/, "", $2); print $2; exit }' "$sroot/shell/MegaCli64_AdpBbuCmd.out" 2>/dev/null)
            bbu_cap=$(awk -F':' 'tolower($1) ~ /capacitance/ { gsub(/[^0-9]/, "", $2); print $2; exit }' "$sroot/shell/MegaCli64_AdpBbuCmd.out" 2>/dev/null)
            echo "  Battery State : ${bbu_st:-Not found} | Capacitance: ${bbu_cap:-N/A}%"
            if { [ -n "$bbu_st" ] && [ "$bbu_st" != "Optimal" ]; } || { [ -n "$bbu_cap" ] && [ "$bbu_cap" -lt 100 ] 2>/dev/null; }; then
                echo -e "\e[31m  [CRITICAL] RAID BBU degraded (expected State=Optimal, Capacitance>=100)!\e[0m"
            fi
            echo ""
        fi
    } | _nspage
}

nsboot() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nsboot"
            echo ""
            echo "What it does:"
            echo "  Reconstructs the true boot, rollback, dirty-fsck, NMI & Pitboss watchdog timeline:"
            echo "    1. True booted kernel timeline ('kernel boot file is /flash/ns-' & 'Starting NetScaler')"
            echo "       with automatic UPGRADE / ROLLBACK detection (never relies solely on installns_state)."
            echo "    2. Unclean/dirty reboot audit from var/log/fsck.log (TRUNCATED/SALVAGE/INCONSISTENCY/MODIFIED)."
            echo "    3. NMI hardware watchdog ('non-maskable') & savecore dump events."
            echo "    4. Pitboss watchdog timeline across messages* & ns.log* (LOGIN_FAILED payloads excluded)."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    echo -e "\n\e[1m[Hunting Boot/Rollback Timeline, Dirty fsck, NMI & Pitboss Watchdog Events...]\e[0m"
    {
        local msg_chron=() mf
        if [ -d "$sroot/var/log" ]; then
            while IFS= read -r mf; do [ -n "$mf" ] && msg_chron+=("$mf"); done < <(_ns_list_rotated_logs "$sroot/var/log" "messages" 25 | awk '{a[NR]=$0} END {for(i=NR;i>=1;i--) print a[i]}')
        fi
        if [ ${#msg_chron[@]} -gt 0 ]; then
            local k_tl
            k_tl=$(LC_ALL=C zcat -f "${msg_chron[@]}" 2>/dev/null | LC_ALL=C awk '
                function ver_cmp(a, b,    na, nb, pa, pb, ta, tb, i, n, va, vb) {
                    gsub(/[^0-9.]/, " ", a); gsub(/[^0-9.]/, " ", b)
                    sub(/^[ \t]+/, "", a); sub(/^[ \t]+/, "", b)
                    split(a, ta, /[ \t]+/); split(b, tb, /[ \t]+/)
                    na = split(ta[1] "." ta[2], pa, ".")
                    nb = split(tb[1] "." tb[2], pb, ".")
                    n = (na > nb) ? na : nb
                    for (i = 1; i <= n; i++) {
                        va = pa[i] + 0; vb = pb[i] + 0
                        if (va > vb) return 1
                        if (va < vb) return -1
                    }
                    return 0
                }
                { gsub(/\r/, "") }
                /kernel boot file is \/flash\/ns-|Starting NetScaler NS/ {
                    cur = ""
                    if (match($0, /\/flash\/ns-[0-9]+\.[0-9]+-[0-9]+\.[0-9]+/)) {
                        cur = substr($0, RSTART + 10, RLENGTH - 10)
                        sub(/-/, " ", cur)
                    } else if (match($0, /NS[0-9]+\.[0-9]+:[ \t]*Build[ \t]+[0-9]+\.[0-9]+/)) {
                        cur = substr($0, RSTART + 2, RLENGTH - 2)
                        gsub(/:[ \t]*Build[ \t]+/, " ", cur)
                    }
                    tag = ""
                    if (cur != "" && prev != "" && cur != prev) {
                        c = ver_cmp(cur, prev)
                        if (c > 0) tag = "  <-- [UPGRADE: " prev " -> " cur "]"
                        else if (c < 0) tag = "  <-- [ROLLBACK / DOWNGRADE: " prev " -> " cur "]"
                    }
                    if (cur != "") prev = cur
                    print "  " $0 tag
                }
            ')
            if [ -n "$k_tl" ]; then
                echo -e "\e[1;36m[1. True Kernel Boot & Upgrade/Rollback Timeline (messages*)]:\e[0m"
                echo "$k_tl"
                echo ""
            fi
        fi

        if [ -r "$sroot/var/log/fsck.log" ]; then
            local fsck_bad
            fsck_bad=$(grep -inE "TRUNCATED|SALVAGE|INCONSISTENCY|FILE SYSTEM WAS MODIFIED" "$sroot/var/log/fsck.log" 2>/dev/null | head -n 15)
            echo -e "\e[1;36m[2. Post-Boot Filesystem Integrity (var/log/fsck.log)]:\e[0m"
            if [ -n "$fsck_bad" ]; then
                echo -e "\e[31m  [ALERT] Unclean / uncontrolled reboot detected in fsck.log:\e[0m"
                echo "$fsck_bad" | sed 's/^/    /'
            else
                echo "  -> Clean (No TRUNCATED/SALVAGE/INCONSISTENCY/MODIFIED flags in fsck.log)."
            fi
            echo ""
        fi

        local nmi_hits=""
        nmi_hits=$(find "$sroot/var" -maxdepth 2 \( -path "*/var/log/ns.log*" -o -path "*/var/nslog/ns.log*" -o -path "*/var/log/messages*" -o -path "*/var/log/savecore.log*" \) -exec zgrep -HinE "non-maskable|savecore" {} + 2>/dev/null | grep -viE "check for kernel core dump on|panic_on_nmi|debugger_on_panic|LOGIN_FAILED|CMD_EXECUTED")
        if [ -n "$nmi_hits" ]; then
            echo -e "\e[31m[ALERT] NMI / Savecore Crash Event(s):\e[0m"
            echo "$nmi_hits" | sed 's/^/  /'
        fi
        find "$sroot/var" -maxdepth 2 \( -path "*/var/log/messages*" -o -path "*/var/nslog/dmesg*" -o -path "*/var/log/savecore.log*" \) -exec zgrep -HinE "booting|FreeBSD|panic|reboot|savecore|core dumped" {} + 2>/dev/null | grep -viE "debugger_on_panic|panic_on_nmi|initmas:.*(/sbin/reboot|reboot)|check for kernel core dump on"

        if [ -d "$sroot/var/log" ]; then
            local pb_hits
            pb_hits=$(find "$sroot/var/log" -maxdepth 1 \( -name "messages*" -o -name "ns.log*" \) -exec zgrep -HinE "All monitored processes have exited|Completed restart cmd|Sending SIGABRT to|There may be a delay while collecting core dump|initiating nCore NetScaler restart|Nsshutdown sysctl lock|Pitboss declaring system failure|died due to receiving signal|Pitboss itself appears hung|Restart failed with|exiting from SIGTERM|sending it a SIGKILL|seconds to finish exiting; rebooting|Modifying warm restart to reboot|Pitboss cannot continue|due to missing more than|Sending SIGTERM|maximum number of restarts|encountered a signal dump|MISSED HEARTBEATS" {} + 2>/dev/null | grep -i "pitboss" | grep -viE "LOGIN_FAILED|CMD_EXECUTED" | tail -n 30)
            if [ -n "$pb_hits" ]; then
                echo -e "\n\e[1;36m[Pitboss Watchdog Crash / Restart Timeline]:\e[0m"
                echo "$pb_hits" | sed 's/^/  /'
            fi
        fi

        if [ -f "$sroot/var/log/blx-boot.log" ]; then
            echo "--- [BLX Boot Log (var/log/blx-boot.log)] ---"
            cat "$sroot/var/log/blx-boot.log" 2>/dev/null
        fi
    } | _nspage
}

nsnotice() {
    case "$1" in
        -h|--help)
            echo "Usage: nsnotice [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts raw backend monitor/service/server UP & DOWN flaps from var/log/notice.log*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting Monitor UP/DOWN Flaps in notice.log* & Custom Monitor nsumond.log...]\e[0m"
    {
        find "$_NS_ROOT/var/log" -maxdepth 1 -name "notice.log*" -exec zgrep -HinE "EVENT DEVICE(UP|DOWN)|MON_PROBE|MONITOR_FAILURE|EVENT.*(UP|DOWN)" {} + 2>/dev/null | grep -viE "ns_cleanup|telemetry_orchestrator"
        local um_f
        for um_f in "$_NS_ROOT/var/nslog/nsumond/nsumond.log" "$_NS_ROOT/var/nslog/nsumond.log"; do
            [ -s "$um_f" ] && awk -v fn="$um_f" '{ print fn ":" NR ":" $0 }' "$um_f" 2>/dev/null
        done
    } | grep -i -- "${1:-.}" | _nspage
}

nswaf() {
    case "$1" in
        -h|--help)
            echo "Usage: nswaf [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts raw AppFW and Bot Management events (APPFW_* / BOT_*) from var/log/ns.log*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting AppFW & Bot Blocks in /var/log/ns.log*...]\e[0m"
    find "$_NS_ROOT/var/log" -maxdepth 1 -name "ns.log*" -exec zgrep -HnE "APPFW_[A-Z_]+|BOT_[A-Z_]+" {} + 2>/dev/null | grep -i -- "${1:-.}" | _nspage
}

nsauth() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nsauth [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts raw AAA, SAML, LDAP, OAuth/OIDC, RADIUS, TACACS, LOGIN, and EPA"
            echo "  authentication events from var/log/ns.log*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting AAA, SAML, OAuth, LDAP & RADIUS Logins in /var/log/ns.log*...]\e[0m"
    find "$_NS_ROOT/var/log" -maxdepth 1 -name "ns.log*" -exec zgrep -HinE "AAA|SAML|LDAP|OAUTH|OIDC|RADIUS|TACACS|LOGIN|EPA" {} + 2>/dev/null | grep -i -- "${1:-.}" | _nspage
}

nsvpn() {
    case "$1" in
        -h|--help)
            echo "Usage: nsvpn [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts raw SSLVPN, STA ticket, and ICA events from var/log/ns.log* & nsvpn.log*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting SSLVPN & ICA drops in /var/log/ns.log* & nsvpn.log*...]\e[0m"
    {
        find "$_NS_ROOT/var/log" -maxdepth 1 -name "ns.log*" -exec zgrep -HinE "sslvpn|STA ticket|ICA|VPN_" {} + 2>/dev/null | grep -v "CMD_EXECUTED"
        find "$_NS_ROOT/var/log" -maxdepth 1 -name "nsvpn.log*" -exec zgrep -HinE "sslvpn|STA ticket|ICA|vpn|error|fail" {} + 2>/dev/null
        find "$_NS_ROOT/var/log" -maxdepth 1 -name "vpndebug.log*" -size +0c -exec zgrep -HinE "." {} + 2>/dev/null | tail -n 100
    } | grep -i -- "${1:-.}" | _nspage
}

nshttp() {
    case "$1" in
        -h|--help)
            echo "Usage: nshttp [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts raw HTTP 5xx gateway errors from BOTH httperror.log* and httperror-vpn.log*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting HTTP 5xx Gateway Errors in httperror*.log*...]\e[0m"
    find "$_NS_ROOT/var/log" -maxdepth 1 -name "httperror*.log*" -exec zgrep -HinE " 5[0-9]{2} " {} + 2>/dev/null | grep -i -- "${1:-.}" | _nspage
}

nsapi() {
    case "$1" in
        -h|--help)
            echo "Usage: nsapi [filter]"
            echo ""
            echo "What it does:"
            echo "  Extracts NITRO API logins, ADM/Console calls, and JSON errorcode/severity failures"
            echo "  from var/log/nitro.log* (highlights Remote_ip, ADM_User, and errorcode)."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Hunting Nitro API Calls & Errors in nitro.log*...]\e[0m"
    find "$_NS_ROOT/var/log" -maxdepth 1 -name "nitro.log*" -exec zgrep -HinE '"severity":[[:space:]]*"ERROR"|"errorcode":|login|error|fail' {} + 2>/dev/null | grep -i -- "${1:-.}" | _nspage
}

nsoffline() {
    case "$1" in
        -h|--help)
            echo "Usage: nsoffline"
            echo ""
            echo "What it does:"
            echo "  Dumps pre-extracted HA and entity state transition events from offline_analysis/event_newnslog*."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    echo -e "\n\e[1m[Dumping pre-extracted newnslog events from offline_analysis...]\e[0m"
    find "$_NS_ROOT/offline_analysis" -maxdepth 1 -name "event_newnslog*" -exec cat {} + 2>/dev/null | _nspage
}

nscfg() {
    case "$1" in
        -h|--help)
            echo "Usage: nscfg [search_pattern]"
            echo ""
            echo "What it does:"
            echo "  - Without args : Steps through ns.conf and archived ns.conf.* files sequentially."
            echo "  - With pattern : Searches across ALL nsconfig/ns.conf* files safely (handles '-' patterns)."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    if [ -z "$1" ]; then
        local files=() f
        if [ -d "$_NS_ROOT/nsconfig" ]; then
            while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(find "$_NS_ROOT/nsconfig" -maxdepth 1 -name "ns.conf*" 2>/dev/null | _ns_sort_v)
        elif [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then
            files+=("$_NS_CONF")
        fi
        if [ ${#files[@]} -eq 0 ]; then echo "No ns.conf files found."; return 0; fi
        local i choice=""
        for i in "${!files[@]}"; do
            echo -e "\n\e[1m[FILE: ${files[$i]}]\e[0m"
            cat "${files[$i]}" | _nspage
            if [ $i -lt $(( ${#files[@]} - 1 )) ]; then
                read -r -p "Press [Enter] for next older file (${files[$((i+1))]}), or 'q' to quit: " choice </dev/tty
                if [ "$choice" = "q" ] || [ "$choice" = "Q" ]; then break; fi
            fi
        done
    else
        if [ -d "$_NS_ROOT/nsconfig" ]; then find "$_NS_ROOT/nsconfig" -maxdepth 1 -name "ns.conf*" -exec grep -HinE -- "$1" {} + 2>/dev/null | _nspage; elif [ -n "$_NS_CONF" ] && [ -r "$_NS_CONF" ]; then grep -HinE -- "$1" "$_NS_CONF" 2>/dev/null | _nspage; else echo "No ns.conf found."; fi
    fi
}

nslg() {
    case "$1" in
        -h|--help)
            echo "Usage: nslg [search_pattern]"
            echo ""
            echo "What it does:"
            echo "  - Without args : Steps through var/log/ns.log* newest-first (reads .gz in RAM)."
            echo "  - With pattern : zgreps across all rotated var/log/ns.log* files (read-only)."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    if [ -z "$1" ]; then
        local files=() f
        while IFS= read -r f; do [ -n "$f" ] && files+=("$f"); done < <(_ns_list_rotated_logs "$sroot/var/log" "ns.log" 25)
        if [ ${#files[@]} -eq 0 ]; then echo "No ns.log files found."; return 0; fi
        local i choice=""
        for i in "${!files[@]}"; do
            echo -e "\n\e[1m[LOG: ${files[$i]}]\e[0m"
            zcat -f "${files[$i]}" | _nspage
            if [ $i -lt $(( ${#files[@]} - 1 )) ]; then
                read -r -p "Press [Enter] for next older log (${files[$((i+1))]}), or 'q' to quit: " choice </dev/tty
                if [ "$choice" = "q" ] || [ "$choice" = "Q" ]; then break; fi
            fi
        done
    else
        find "$sroot/var/log" -maxdepth 1 -name "ns.log*" -exec zgrep -HinE -- "$1" {} + 2>/dev/null | _nspage
    fi
}

nsroute() {
    case "$1" in
        -h|--help)
            echo "Usage: nsroute [pattern]"
            echo ""
            echo "What it does:"
            echo "  Views or searches the routing table from shell/netstat-rn.out (falls back to"
            echo "  SDX Dom0 ip-route.out when inside an SDX bundle)."
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    local rfile
    rfile=$(find "$sroot" -maxdepth 3 -name "netstat-rn.out" 2>/dev/null | head -n 1)
    if [ -z "$rfile" ] && [ -n "$_NS_DOM0_ROOT" ]; then
        rfile=$(find "$_NS_DOM0_ROOT" -maxdepth 2 -name "ip-route.out" 2>/dev/null | head -n 1)
    fi
    if [ -z "$rfile" ]; then echo " -> No routing table output found."; return 0; fi
    if [ -z "$1" ]; then
        cat "$rfile" | _nspage
    else
        grep -HinE -- "$1" "$rfile" 2>/dev/null | _nspage
    fi
}

nstime() {
    case "$1" in
        -h|--help|"")
            echo "Usage: nstime <timestamp_pattern>"
            echo ""
            echo "What it does:"
            echo "  Searches var/log/{ns.log*,messages*,notice.log*,nitro.log*} simultaneously"
            echo "  for a timestamp string (e.g., 'Dec 24 12:00')."
            echo ""
            echo "Example:"
            echo "  nstime 'Dec 24 12:0[0-5]'  -> 5-minute window across all major ADC logs"
            return 0
            ;;
    esac
    _ns_ctx || return 1
    local sroot="${_NS_SVM_ROOT:-$_NS_ROOT}"
    find "$sroot/var/log" -maxdepth 1 \( -name "ns.log*" -o -name "messages*" -o -name "notice.log*" -o -name "nitro.log*" \) -exec zgrep -HinE -- "$1" {} + 2>/dev/null | _nspage
}

# --------------------------------------------------------------------
# 8. PCAP & SSL/TLS DECRYPTION TOOLING (ZERO BACKSLASH CONTINUATIONS)
# --------------------------------------------------------------------
_have capinfos && alias pcapinfo='capinfos'
_have mergecap && alias pcapmerge='mergecap -w'
_have editcap  && alias pcap-ssl='editcap --inject-secrets tls'

if _have tshark; then
    pcap-http() {
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "pcap-http" || return 1; fi
        case "$1" in
            -h|--help|"")
                echo "Usage: pcap-http <trace.pcap>"
                echo "Extracts HTTP request timestamps, src/dst IPs, method, Host, and URI as CSV."
                return 0
                ;;
        esac
        tshark -r "$1" -Y 'http.request' -T fields -E header=y -E separator=, -e frame.time -e ip.src -e ip.dst -e http.request.method -e http.host -e http.request.uri | _nspage
    }
    pcap-sni() {
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "pcap-sni" || return 1; fi
        case "$1" in
            -h|--help|"")
                echo "Usage: pcap-sni <trace.pcap>"
                echo "Extracts TLS ClientHello src/dst IPs, TLS version, and SNI server_name as CSV."
                return 0
                ;;
        esac
        tshark -r "$1" -Y 'tls.handshake.type==1' -T fields -E header=y -E separator=, -e ip.src -e ip.dst -e tls.handshake.version -e tls.handshake.extensions_server_name | _nspage
    }
    pcap-conv() {
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "pcap-conv" || return 1; fi
        case "$1" in
            -h|--help|"")
                echo "Usage: pcap-conv <trace.pcap>"
                echo "Prints the TCP conversation statistics summary table via tshark."
                return 0
                ;;
        esac
        tshark -r "$1" -q -z conv,tcp | _nspage
    }
    pcap-endp() {
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "pcap-endp" || return 1; fi
        case "$1" in
            -h|--help|"")
                echo "Usage: pcap-endp <trace.pcap>"
                echo "Prints the IP endpoint statistics summary table via tshark."
                return 0
                ;;
        esac
        tshark -r "$1" -q -z endpoints,ip | _nspage
    }
fi

pcap-inject() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "pcap-inject" || return 1; fi
    if [ "$1" = "-h" ] || [ "$1" = "--help" ] || { [ $# -ne 2 ] && [ $# -ne 3 ]; }; then
        echo "Usage: pcap-inject <ssl_keys_file> <input_pcap> [output_pcapng]"
        echo ""
        echo "What it does:"
        echo "  Embeds TLS master secrets directly into a .pcapng file using editcap so"
        echo "  Wireshark decrypts TLS traffic automatically without loading a separate key file."
        echo "  Omit the 3rd arg to write <input_basename>.pcapng in the same directory."
        return 0
    fi
    if ! _have editcap; then echo "[ERROR] editcap not found (install tshark/wireshark pkg)"; return 1; fi

    local ssl_keys="$1" input_pcap="$2" out="${3:-}"
    [ -r "$ssl_keys" ]   || { echo "[ERROR] SSL keys file not readable: $ssl_keys"; return 1; }
    [ -r "$input_pcap" ] || { echo "[ERROR] Input capture not readable: $input_pcap"; return 1; }

    if [ -z "$out" ]; then
        case "$input_pcap" in *.*) out="${input_pcap%.*}.pcapng" ;; *) out="${input_pcap}.pcapng" ;; esac
    fi
    if [ "$out" -ef "$input_pcap" ]; then echo "[ERROR] Output path would overwrite the input capture"; return 1; fi

    if [ -e "$out" ]; then
        local confirm=""
        printf '\033[33m[?] %s exists. Overwrite? (y/N) \033[0m' "$out"
        IFS= read -r confirm </dev/tty || return 1
        case "$confirm" in [yY]|[yY][eE][sS]) ;; *) echo "Aborted."; return 1 ;; esac
    fi

    editcap --inject-secrets "tls,$ssl_keys" "$input_pcap" "$out"
    local rc=$?
    if [ $rc -eq 0 ]; then
        printf '\n\033[32m[OK] created %s\033[0m\n' "$out"
        echo "   input : $input_pcap"
        echo "   keys  : $ssl_keys"
        echo "   size  : $(du -h "$out" 2>/dev/null | awk '{print $1}')"
        _have capinfos && echo "   verify: capinfos '$out'"
    else
        printf '\n\033[31m[FAIL] editcap exit %s\033[0m\n' "$rc"
    fi
    return $rc
}

_pcap_inject_complete() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    COMPREPLY=()
    compopt -o filenames 2>/dev/null
    case "$COMP_CWORD" in
        1) mapfile -t COMPREPLY < <(compgen -d -- "$cur"; compgen -f -X '!*.@(sslkeys|keys|log|txt)' -- "$cur") ;;
        2) mapfile -t COMPREPLY < <(compgen -d -- "$cur"; compgen -f -X '!*.@(pcap|pcapng|cap|trace|enc)' -- "$cur") ;;
        *) mapfile -t COMPREPLY < <(compgen -f -- "$cur") ;;
    esac
}
complete -F _pcap_inject_complete pcap-inject 2>/dev/null

# --------------------------------------------------------------------
# 5b. SHARED 3-TIER TLS VERSION, PROFILE & CIPHER RESOLVER (v3.5)
# --------------------------------------------------------------------
# Precedence: Live showcmds.txt -> Bound -sslProfile -> Global defaultProfile -> Legacy inline
# Usage: _ns_ssl_tls_matrix [filter] [conf_override] [showcmds_override] [--weak-only]
_ns_ssl_tls_matrix() {
    local flt="${1:-}" conf="${2:-$_NS_CONF}" sc="${3:-$_NS_SHOWCMDS}" weak_only=0
    [ "${4:-}" = "--weak-only" ] && weak_only=1
    [ -n "$conf" ] && [ -r "$conf" ] || return 1

    local live_tls_tmp
    live_tls_tmp=$(mktemp "/tmp/ns_ltls.XXXXXX")
    trap 'rm -f "$live_tls_tmp"; trap - INT; return 130' INT
    if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && [ -n "$sc" ] && [ -r "$sc" ]; then
        awk '
            BEGIN { in_s=0; role=""; obj="" }
            /^(>|exec:[ \t]*)[ \t]*show ssl (vserver|service|serviceGroup)[ \t]+/ {
                gsub(/\r/, ""); in_s=1; role=toupper($3)
                line=$0; sub(/^(>|exec:[ \t]*)[ \t]*show ssl (vserver|service|serviceGroup)[ \t]+/, "", line)
                gsub(/^"|"$/, "", line); obj=line; next
            }
            /^(>|exec:[ \t]*)[ \t]*show ssl (vserver|service|serviceGroup)[ \t]*$/ {
                gsub(/\r/, ""); in_s=1; role=toupper($3); obj=""; next
            }
            in_s && (/^exec:/ || /^>/ || /^[ \t]*Done[ \t]*$/) { in_s=0; obj=""; next }
            in_s && /^[ \t]*[0-9]+\)[ \t]*(VServer|Service|ServiceGroup) Name:/ {
                gsub(/\r/, ""); line=$0; sub(/^.*Name:[ \t]*/, "", line); sub(/[ \t]*$/, "", line); obj=line; next
            }
            in_s && /^[ \t]*Advanced SSL configuration for (VServer|Service|ServiceGroup)/ {
                gsub(/\r/, ""); line=$0; sub(/.*(VServer|ServiceGroup|Service)[ \t]+/, "", line); sub(/:[ \t]*$/, "", line); obj=line; next
            }
            in_s && obj != "" && /(SSLv3|TLSv1\.0|TLSv1\.1|TLSv1\.2|TLSv1\.3):/ {
                gsub(/\r/, ""); print role "|" obj "|" $0
            }
        ' "$sc" 2>/dev/null > "$live_tls_tmp"
    fi

    awk -v flt="$flt" -v weak_only="$weak_only" -v livef="$live_tls_tmp" '
        '"$_NS_AWK_PARSE_TOKENS"'
        function set_proto_flags(pfx, ln) {
            if (ln ~ /-ssl3[ \t]+ENABLED/)   p_ssl3[pfx]  = "ON"
            if (ln ~ /-ssl3[ \t]+DISABLED/)  p_ssl3[pfx]  = "OFF"
            if (ln ~ /-tls1[ \t]+ENABLED/)   p_tls10[pfx] = "ON"
            if (ln ~ /-tls1[ \t]+DISABLED/)  p_tls10[pfx] = "OFF"
            if (ln ~ /-tls11[ \t]+ENABLED/)  p_tls11[pfx] = "ON"
            if (ln ~ /-tls11[ \t]+DISABLED/) p_tls11[pfx] = "OFF"
            if (ln ~ /-tls12[ \t]+ENABLED/)  p_tls12[pfx] = "ON"
            if (ln ~ /-tls12[ \t]+DISABLED/) p_tls12[pfx] = "OFF"
            if (ln ~ /-tls13[ \t]+ENABLED/)  p_tls13[pfx] = "ON"
            if (ln ~ /-tls13[ \t]+DISABLED/) p_tls13[pfx] = "OFF"
            if (ln ~ /-hsts[ \t]+ENABLED/)   p_hsts[pfx]  = "HSTS"
            if (tolower(ln) ~ /-(snicert|snienable)[ \t]+enabled/) p_sni[pfx] = "SNI"
        }
        BEGIN {
            def_prof = 0
            p_ssl3["P:ns_default_ssl_profile_frontend"]="OFF"; p_tls10["P:ns_default_ssl_profile_frontend"]="OFF"
            p_tls11["P:ns_default_ssl_profile_frontend"]="OFF"; p_tls12["P:ns_default_ssl_profile_frontend"]="ON"
            p_tls13["P:ns_default_ssl_profile_frontend"]="OFF"
            p_ssl3["P:ns_default_ssl_profile_backend"]="OFF";  p_tls10["P:ns_default_ssl_profile_backend"]="OFF"
            p_tls11["P:ns_default_ssl_profile_backend"]="OFF"; p_tls12["P:ns_default_ssl_profile_backend"]="ON"
            p_tls13["P:ns_default_ssl_profile_backend"]="OFF"
            while ((getline lline < livef) > 0) {
                split(lline, lp, "|")
                lk = lp[2]
                if (lp[3] ~ /SSLv3:[ \t]*ENABLED/)   lv_s3[lk]="ON";  else if (lp[3] ~ /SSLv3:[ \t]*DISABLED/)   lv_s3[lk]="OFF"
                if (lp[3] ~ /TLSv1\.0:[ \t]*ENABLED/) lv_10[lk]="ON";  else if (lp[3] ~ /TLSv1\.0:[ \t]*DISABLED/) lv_10[lk]="OFF"
                if (lp[3] ~ /TLSv1\.1:[ \t]*ENABLED/) lv_11[lk]="ON";  else if (lp[3] ~ /TLSv1\.1:[ \t]*DISABLED/) lv_11[lk]="OFF"
                if (lp[3] ~ /TLSv1\.2:[ \t]*ENABLED/) lv_12[lk]="ON";  else if (lp[3] ~ /TLSv1\.2:[ \t]*DISABLED/) lv_12[lk]="OFF"
                if (lp[3] ~ /TLSv1\.3:[ \t]*ENABLED/) lv_13[lk]="ON";  else if (lp[3] ~ /TLSv1\.3:[ \t]*DISABLED/) lv_13[lk]="OFF"
                has_live[lk]=1
            }
            close(livef)
        }
        {
            gsub(/\r/, ""); ln = $0
            if (ln ~ /^[ \t]*(#|$)/) next
            nt = parse_tokens(ln, t)
            if (nt < 3) next
            if (t[1]=="set" && t[2]=="ssl" && t[3]=="parameter" && ln ~ /-defaultProfile[ \t]+ENABLED/) def_prof = 1
            if ((t[1]=="add" || t[1]=="set") && t[2]=="ssl" && t[3]=="profile" && nt >= 4) {
                pk = "P:" t[4]
                if (!(pk in p_seen)) {
                    p_seen[pk]=1
                    p_ssl3[pk]="OFF"; p_tls10[pk]="OFF"; p_tls11[pk]="OFF"; p_tls12[pk]="ON"; p_tls13[pk]="OFF"
                }
                set_proto_flags(pk, ln)
            }
            if (t[1]=="bind" && t[2]=="ssl" && (t[3]=="profile" || t[3]=="vserver" || t[3]=="service" || t[3]=="serviceGroup") && nt >= 5) {
                ck = (t[3]=="profile") ? ("P:" t[4]) : ("O:" t[4])
                for (i=5; i<nt; i++) if (t[i]=="-cipherName") ciphers[ck] = ciphers[ck] (ciphers[ck]?",":"") t[i+1]
            }
            if (t[1]=="add" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication") && t[3]=="vserver" && nt >= 5) {
                if (t[5]=="SSL" || t[5]=="SSL_BRIDGE" || t[5]=="SSL_TCP" || t[5]=="DTLS") {
                    obj[t[4]] = toupper(t[2]) "_VS"
                    if (ln ~ /-state[ \t]+DISABLED/) dis[t[4]] = 1
                }
            }
            if (t[1]=="disable" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication") && t[3]=="vserver" && nt >= 4) dis[t[4]] = 1
            if (t[1]=="add" && t[2]=="service" && nt >= 6 && (t[5]=="SSL" || t[5]=="SSL_BRIDGE")) obj[t[3]] = "SVC"
            if (t[1]=="add" && t[2]=="serviceGroup" && nt >= 4 && (t[4]=="SSL" || t[4]=="SSL_BRIDGE")) obj[t[3]] = "SG"
            if (t[1]=="set" && t[2]=="ssl" && (t[3]=="vserver" || t[3]=="service" || t[3]=="serviceGroup") && nt >= 4) {
                ok = t[4]
                if (!(ok in obj)) obj[ok] = toupper(t[3])
                for (i=5; i<nt; i++) if (t[i]=="-sslProfile") bound_prof[ok] = t[i+1]
                set_proto_flags("O:" ok, ln)
            }
        }
        END {
            for (o in obj) {
                if (flt != "" && index(tolower(o), tolower(flt)) == 0) continue
                if (o in dis && weak_only == 1) continue
                role = obj[o]
                is_be = (role=="SVC" || role=="SG" || role=="SERVICE" || role=="SERVICEGROUP")
                if (o in bound_prof) {
                    prof = bound_prof[o]; src = "profile"
                    pk = "P:" prof
                    s3  = (pk in p_ssl3)  ? p_ssl3[pk]  : "OFF"
                    t10 = (pk in p_tls10) ? p_tls10[pk] : "OFF"
                    t11 = (pk in p_tls11) ? p_tls11[pk] : "OFF"
                    t12 = (pk in p_tls12) ? p_tls12[pk] : "ON"
                    t13 = (pk in p_tls13) ? p_tls13[pk] : "OFF"
                    cip = (pk in ciphers) ? ciphers[pk] : (ciphers["O:" o] ? ciphers["O:" o] : "DEFAULT")
                } else if (def_prof == 1) {
                    prof = is_be ? "ns_default_ssl_profile_backend" : "ns_default_ssl_profile_frontend"
                    src = "defaultProfile"
                    pk = "P:" prof
                    s3  = (pk in p_ssl3)  ? p_ssl3[pk]  : "OFF"
                    t10 = (pk in p_tls10) ? p_tls10[pk] : "OFF"
                    t11 = (pk in p_tls11) ? p_tls11[pk] : "OFF"
                    t12 = (pk in p_tls12) ? p_tls12[pk] : "ON"
                    t13 = (pk in p_tls13) ? p_tls13[pk] : "OFF"
                    cip = (pk in ciphers) ? ciphers[pk] : (ciphers["O:" o] ? ciphers["O:" o] : "DEFAULT")
                } else {
                    prof = "(legacy inline)"; src = "legacy"
                    ok = "O:" o
                    s3  = (ok in p_ssl3)  ? p_ssl3[ok]  : "OFF"
                    t10 = (ok in p_tls10) ? p_tls10[ok] : "ON"
                    t11 = (ok in p_tls11) ? p_tls11[ok] : "ON"
                    t12 = (ok in p_tls12) ? p_tls12[ok] : "ON"
                    t13 = (ok in p_tls13) ? p_tls13[ok] : "OFF"
                    cip = ciphers[ok] ? ciphers[ok] : "DEFAULT"
                }
                if (o in has_live) {
                    if (o in lv_s3) s3=lv_s3[o]
                    if (o in lv_10) t10=lv_10[o]
                    if (o in lv_11) t11=lv_11[o]
                    if (o in lv_12) t12=lv_12[o]
                    if (o in lv_13) t13=lv_13[o]
                    src = "live"
                }
                eff = ""
                if (s3=="ON")  eff = eff (eff?",":"") "SSLv3"
                if (t10=="ON") eff = eff (eff?",":"") "TLS1.0"
                if (t11=="ON") eff = eff (eff?",":"") "TLS1.1"
                if (t12=="ON") eff = eff (eff?",":"") "TLS1.2"
                if (t13=="ON") eff = eff (eff?",":"") "TLS1.3"
                if (eff=="") eff = "NONE"
                weak = (s3=="ON" || t10=="ON" || t11=="ON") ? " [WEAK]" : ""
                if (weak_only == 1 && weak == "") continue
                flags = (p_sni["O:" o] ? p_sni["O:" o] : "") (p_hsts["O:" o] ? (p_sni["O:" o]?"/":"") p_hsts["O:" o] : "") (p_hsts["P:" prof] ? "/HSTS" : "")
                sub(/^\//, "", flags)
                if (flags=="") flags = "-"
                printf "%s|%s|%s|%s%s|%s|%s|%s\n", role, o, prof, eff, weak, cip, flags, src
            }
        }
    ' "$conf" 2>/dev/null | sort
    rm -f "$live_tls_tmp"
    trap - INT
}

nstls() {
    case "${1:-}" in
        -h|--help)
            echo "Usage: nstls [-a|-A|-c <file>|-C|-p <part>] [filter]"
            echo "Alias for: nscerts -t [options] [filter]"
            echo ""
            echo "What it does:"
            echo "  Resolves effective TLS versions using NetScaler's 3-tier precedence chain"
            echo "  (Live showcmds.txt -> Bound -sslProfile -> Global defaultProfile -> Legacy"
            echo "  inline defaults) and bound ciphers across all SSL vServers, Services & SGs."
            return 0
            ;;
    esac
    nscerts -t "$@"
}

# --------------------------------------------------------------------
# 9. NETSCALER TCP RESET CODE LOOKUP & PCAP RST DECODER (nsreset)
# --------------------------------------------------------------------
_ns_reset_table() {
    cat << 'EOF'
8196|SSL bad record.
8201|NSDBG_RST_SSTRAY: Packet received on an already-closed socket (follow-on stray-packet noise trailing an earlier RST; inspect the preceding RST on the 4-tuple).
8202|NSDBG_RST_CSTRAY: This code is triggered when the NetScaler appliance receives data through a connection, which does not have a PCB, and its SYN cookie has expired.
8204|Client retransmitted SYN with the wrong sequence number.
8205|ACK number in the final ACK from peer during connection establishment is wrong.
8206|Received a bad packet in TCPS_SYN_SENT state (non RST packet). Usually happens if the 4 tuples are reused and you receive packet from the old connection.
8207|Received SYN on established connection which is within the window. Protects from spoofing attacks.
8208|Resets the connection when you receive more than the configured value of duplicate retransmissions.
8209|Could not allocate memory for the packet, system out of memory.
8210|HTTP DoS protection feature error, bad client request.
8211|Cleanup of idle connections.
8212|NSDBG_RST_SSTRAY (SYN): Stray SYN packet (no listening service, SYN cookie mismatch, or no matching PCB).
8213|Sure Connect feature, bad client sending post on connection which is closing.
8214|MSS sent in SYN exceeded the MSS corresponding to NIC MTU and/or VLAN MTU.
9100|NSDBG_RST_ORP: This code refers to an orphan HTTP connection. Probably, a connection where data is initially seen either from the server or client, but stopped because of some reason, without closing the TCP session. It indicates that the client request was not properly terminated. Therefore, the NetScaler appliance waits for the request to be completed. After a timeout, the NetScaler appliance resets the connection with the code 9100.
9201|HTTP connection multiplexing error. Server sent response packets belonging to previous transaction.
9202|HTTP connection multiplexing error. Server sent response packets belonging to previous transaction. / NSDBG_RST_LERRCDM: CDM refers to Check Data Mixing. This reset code is set when there is a TCP sequence mismatch in the first data packet, arriving from a recently reused server connection.
9203|HTTP connection multiplexing error. Server sent response packets belonging to previous transaction. / NSDBG_RST_CLT_CHK_MIX: This code refers to the server sending a FIN for a previous client over a reused connection.
9204|HTTP connection multiplexing error. Server sent response packets belonging to previous transaction.
9205|NSDBG_RST_CHUNK_FAIL: This code indicates that the NetScaler appliance experienced issues with the chunked encoding in the HTTP response from the server.
9206|HTTP tracking failed due to invalid HTTP request/response header.
9207|Invalid header reassembly parsing.
9208|Incomplete response processing error, see incompHdrDelay setting httpprofiles.
9209|Chunk tracking failed.
9210|Corrupt packets.
9212|HTTP Invalid request.
9214|Cache res store failed.
9216|Cache async no memory.
9217|HTTP state machine error because of more than content length body.
9218|Terminated due to extra orphan data.
9219|NSB allocation failure.
9220|Cannot allocate new NSB and so many other reasons.
9221|vurl comes with a domain shard that's no longer valid.
9222|HTTP RFC 7230/9112 Desync Defense: Backend HTTP response carried BOTH Content-Length AND Transfer-Encoding (non-disableable smuggling defense, CTX693285; confirm via http_err_rfc7230_desync_ctlen_te and fix framing/compression on backend server).
9300|Cleanup of idle connections. / NSDBG_RST_ZSSSR: This code refers to an idle timeout or a zombie timeout. This code is set by the zombie connection cleanup routine, a connection has timed out. When the status of a service is down, existing TCP connections to that service are reset with this code (TCP window size 9300/9301, zombie timer). If the NetScaler appliance receives a segment from one of these connections, which is already reset, send another reset (TCP window size 8201, stray packet).
9301|Cleanup of idle connections. / NSDBG_RST_ZSSSR: This code refers to an idle timeout or a zombie timeout. This code is set by the zombie connection cleanup routine, a connection has timed out. When the status of a service is down, existing TCP connections to that service are reset with this code (TCP window size 9300/9301, zombie timer). If the NetScaler appliance receives a segment from one of these connections, which is already reset, send another reset (TCP window size 8201, stray packet).
9302|Cleanup of idle connections. / NSDBG_RST_ZSSSR: This code refers to an idle timeout or a zombie timeout. This code is set by the zombie connection cleanup routine, a connection has timed out. When the status of a service is down, existing TCP connections to that service are reset with this code (TCP window size 9300/9301, zombie timer). If the NetScaler appliance receives a segment from one of these connections, which is already reset, send another reset (TCP window size 8201, stray packet).
9303|Cleanup of idle connections. / NSDBG_RST_ZSSSR: This code refers to an idle timeout or a zombie timeout. This code is set by the zombie connection cleanup routine, a connection has timed out. When the status of a service is down, existing TCP connections to that service are reset with this code (TCP window size 9300/9301, zombie timer). If the NetScaler appliance receives a segment from one of these connections, which is already reset, send another reset (TCP window size 8201, stray packet).
9304|NSDBG_RST_LINK_GIVEUPS: This reset code might be part of a backend-persistence mechanism, which is used to free resources on the NetScaler. By default, the NetScaler uses a zero window probe 7 times before giving up and resetting the connection. By disabling this mechanism, the appliance holds the sessions without this limit. The following is the command to disable the persistence probe limit: root@ns# nsapimgr -ys limited_persistprobe=0 The default value is 1, which limits to 7 probes, which is around 2 minutes. Setting the value to zero disables it and keeps the session open as long as the server sends an ACK signal in response to the probes.
9305|Server sent back ACK to our SYN (ACK number did not match).
9306|TCP buffering is undone due to duplicate TCPB enablement.
9307|Small window protection feature resetting the connection.
9308|Small window protection feature resetting the connection.
9309|Small window protection feature resetting the connection.
9310|TCP KA probing failed.
9311|DHT retry failed.
9400|Reset server connection which are in reusepool and are not reusable because of TCP or Session level properties. Usually this is done when we need to open new connections but there is limit on connection we can open to the server and there are some already built up connections which are not reusable.
9401|When you reach maximum system capacity flushing existing connections based time order to accommodate new connections. Or when we remove an configured entity which as associated connections those connection will be reset.
9450|SQL HS failed.
9451|SQL response failed.
9452|SQL request list failed.
9453|SQL UNK not linked.
9454|SQL NSB hold failed
9455|SQL Server First Packet
9456|SQL Login response before request
9457|SQL server login failed
9458|SQL no memory
9459|SQL bad server
9460|SQL link failed
9600|Reset when Number of packets with Sequence ACK mismatch > nscfg_max_orphan_pkts
9601|Reset when Number of data packets with Sequence ACK mismatch > nscfg_max_orphan_pkts
9602|When SSL VPN CS probe limit exceeded
9700|NSDBG_RST_PASS: Forwarded TCP RST -- NetScaler received a RST from the backend server or client and relayed it (NetScaler did NOT originate the abort).
9701|NSBE_DBG_RST_ACK_PASS: Forwarded TCP RST+ACK -- NetScaler received a RST from the backend server or client and propagated it with ACK set (backend/peer reset, NOT a NetScaler-decided drop).
9702|The data received after FIN is received.
9704|Reset when NSB dropped due to hold limit or error in transaction etc.
9800|NSDBG_RST_PROBE: This connections used for monitoring the service are reset due to timeout.
9810|When responses match the configured NAI status code.
9811|NSBE_DBG_RST_ERRHANDLER: Generic SSL/Error Reset Handler (CAVEAT: public table states after sending a Fatal Alert, which is narrower than internal generic handler -- fires on generic SSL/probe close handling even with zero TLS fatal alerts; verify on real payload stream vs monitor probe).
9812|Connection flushing because existing IP address is removed from the configuration.
9813|Closing the SSF connection.
9814|NSDBG_RST_PETRIGGER: This reset code is used when a request or response matches a Policy Engine policy, whose action is RESET.
9816|Bad SSL record.
9817|SSL connection received at the time of bound certificate changing (configuration change).
9818|Bad SSL header value.
9819|Reset on failing to allocate memory for SPCB.
9820|SSL card operation failed.
9821|SSL feature disabled, reset the connection.
9822|SSL cipher changed, flush the connection created for old cipher.
9823|Reset when the NSC_AAAC cookie is malformed in a request or /vpn/apilogin.html request does not have a query part, memory allocation failures in certificate processing.
9824|Reset on AAA orphan connections.
9825|DBG_WRONG_GSLBRECDLEN: This code is an MEP error reset code, typically between mixed versions.
9826|Not enough memory for NET buffers
9827|Reset on SSL config change
9829|Reset on GSLB other site down or out of reach
9830|Reset on sessions matching ACL DENY rule
9831|Use it if no application data exist, but required
9832|Application error
9833|Fatal SSL error
9834|Reset while flushing all SPCB, during fips or hsm init
9835|DTLS record too large
9836|DTLS record zero length
9837|SSLV2 record too large
9838|NSBE_DBG_RST_SSL_BAD_RECORD: This code refers to error looking up SSL record when handling a request or a response.
9839|SSL MAX NSB hold limit reached
9841|SSL/DTLS split packet failure
9842|SSL NSB allocation failure
9843|Monitor wide IP probe
9844|SSL reneg max NSB limit reached or alloc failure
9845|Reset on Appsec policy
9846|Delta compression aborted or failed
9847|Delta compression aborted or failed
9848|Reset on connection accepted during configuration change(SSL)
9849|Reset on GSLB conflict due to mis configuration
9850|DNS TCP connection untrackable due to failure of compact NSB etc
9851|DNS TCP failure ( invalid payload len etc)
9852|RTSP (ALG) session handling error
9853|MSSQL Auth response error
9854|Indirect GSLB sites tried to establish connection
9855|For HTTP/SSL vservers, SO threshold has reached
9856|Reset on Appfw ASYNC failure
9857|Reset on Flushing HTTP waiting PCB
9858|Reset on Rechunk abort
9859|A new client connection request was made deferrable by server on the label
9860|The pcb->link of this connection was cleaned for some reason, so resetting this pcb
9861|Connection on a push vserver, when push disabled on client vserver
9862|Reset to Client as it resulted in duplicate server connection
9863|Reset to old connection when new connection is established and old one is still not freed
9864|CVPN HINFO restore failed
9865|CVPN MCMX error
9866|URL policy transform error
9868|MSSQL login errors
9870|SQL login parse error
9871|MSSQL memory allocation failure
9872|Websocket upgrade request dropped due to websocket disabled in http profile
9873|Agsvc MCMX failure
9874|NSB hold limit reached
9875|Client connection is closed, send RST to server
9876|One to many link failed.
9877|Reset for CEA on client PCB
9878|CEA untrackable, send RST to Client
9879|Parsing failed
9880|Memory alloc failure
9881|Reset on Diameter message without CE
9882|Reset to Client if no pending requests
9883|Link PCB fail reset to client on CEA
9884|Reset to Server PCB
9885|SIP Content header is missing / Diameter reset on bad ACK
9886|Reset on VPN ng binding miss
9887|Reset on failed to send a request to broker (VPN)
9888|Reset to AAA client if Cluster sync in progress
9889|Reset on missing dynamic processing context (LUA)
9890|Rewrite feature disabled when blocked on response side
9900|PI reset
9901|Cache buffer large data error
9902|HTML injection connection abort
9903|GSLB feature is disabled. Donot accept any connections and close any existing ones
9904|Reset on AAA error
9905|Database not responding
9906|Local GSLB sites have been removed, send RST
9911|HTTP incomplete due to no available memory
9912|HTTP link incomplete due to no available memory.
9913|Send RST for SPDY errors
9914|Cache Response error/AAA
9915|Speedy split packet at header failed
9951|SSL incomplete record
9952|Reset on SSL FATAL ALERT RCVD
9953|Reset on triggering of timeout action
9956|QOS incomplete POST handling error
9957|AppQoS Persistent sercvice is down
9958|Reserved / unused code.
9959|Reserved / unused code.
9960|MPTCP options error
9961|MP join SYN reset
9962|MP join FINAL ACK reset
9963|MPTCP checksum failure
9964|Invalid Client or NS key
9965|MPTCP, established SF replaced
9966|MPTCP RSSF filter failure
9967|MPTCP plain ACK fallback failure
9968|MPTCP fast close received
9969|MPTCP, if NS in fallback mode, DSS should only for infinite map.
9970|BW Connection Close
9971|MPTCP invalid/bad MAP
9972|MPTCP reset if multiple SFs are present
9973|Reset on rest of SF after fallback to infinite map as only one SF should be present
9974|RST terminated at TCP layer
9975|PCB waitQ insertion failed
9976|MPTCP MAX retries on KA probes has reached.
9977|MPTCP token collision is found
9978|MPTCP SYN retries reached MAXretries.
9979|MPTCP subflow FIN received or any other signals received on pre est SF
9980|Reset on MPTCP close
9981|Closing auditlog connection
9982|invalid syn/ack/seq is received for NS's SYN+TFOC+DATA
9983|MPTCP invalid payload size
10000|ICA parse error
10001|ICA link parse error
10002|ICA no available memory
10003|ICA link no available memory
10004|Kill an ICA connection
10005|MPTCP SYN retries reached MAXretries.
10006|Kill an RDP connection
10016|SMPP no memory available
10017|SMPP reset if no pending requests
10018|SMPP unknown error
10019|SMPP: Bind to client failed
10020|SMPP: NSB hold limit reached
10022|SMPP: Bind response on client
10023|SMPP: Parsing failed
10024|SMPP: link failed
10026|SMPP: MSG without bind or not request message after bind
10027|SSL: HSM operation failed
10028|SSL: HSM error client
10029|SSL: Hit the ratelimit
10030|Connection breached maximum packet credits configured
10032|SIPALG: Header parsing failed
10033|SIPALG: Body parsing failed
10034|SIPALG: SIP header failure
10035|SIPALG: SDP header failure
10036|SIPALG: Remaining IP replacement failure
10037|SIPALG: Length replacement failure
10038|SIPALG: BA insertion failed
10039|SIPALG: DHT failure
10040|SIPALG: Post translation ops failed
10042|SIPALG: Pre translation ops failed
10062|NSBE_DBG_RST_APPFW_PROF_NEXIST: Built-in AppFW endpoint protection (set aaa parameter -wafProtection, default-enabled for PORTAL/AUTH/VPN in 14.1-72.61+) referenced an unresolvable/missing AppFW profile and reset the connection (check show aaa parameter and ns.log for APPFW_SCHEMA_VALUE_INCORRECT).
EOF
}

nsreset() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsreset" || return 1; fi
    case "${1:-}" in
        -h|--help|"")
            echo "Usage:"
            echo "  nsreset <code | scaled_window | keyword>"
            echo "  nsreset -l | --list"
            echo "  nsreset -p | --pcap <trace.cap> [extra_wireshark_filter]"
            echo ""
            echo "What it does:"
            echo "  Decodes NetScaler TCP Reset Codes stamped into the RAW unscaled TCP window"
            echo "  field (tcp.window_size_value) of NetScaler-originated RST packets (8196-10062)."
            echo "  - Automatically detects scaled Wireshark windows (e.g. 'nsreset 2360832' -> /256 = 9222)."
            echo "  - With -p <cap>, extracts unscaled tcp.window_size_value across all RST packets"
            echo "    via tshark, separates peer Win=0 & standard OS receive windows from NetScaler"
            echo "    reset codes, tallies counts + top endpoints, and decodes inline."
            return 0
            ;;
        -l|--list)
            {
                echo -e "\n\e[1m=== [NETSCALER TCP RESET CODE TABLE (8196-10062)] ===\e[0m"
                _ns_reset_table | awk -F'|' '{ printf "  %-6s : %s\n", $1, $2 }'
                echo ""
            } | _nspage
            return 0
            ;;
        -p|--pcap)
            local pcap="${2:-}" extra_flt="${3:-}"
            [ -n "$pcap" ] && [ -r "$pcap" ] || { echo "[ERROR] Readable packet capture required: nsreset -p <trace.cap>"; return 1; }
            _have tshark || { echo "[ERROR] tshark is not installed on this host."; return 1; }
            local y_flt="tcp.flags.reset==1"
            [ -n "$extra_flt" ] && y_flt="(tcp.flags.reset==1) && ($extra_flt)"
            local tbl_tmp
            tbl_tmp=$(mktemp "/tmp/ns_rst_tbl.XXXXXX") || return 1
            trap 'rm -f "$tbl_tmp"; trap - INT; return 130' INT
            _ns_reset_table > "$tbl_tmp"
            {
                echo -e "\n\e[1m=======================================================================\e[0m"
                echo -e "\e[1m  PCAP TCP RESET WINDOW DECODER [nsreset -p $(basename "$pcap")]\e[0m"
                echo -e "\e[1m=======================================================================\e[0m"
                echo "  Filter : $y_flt  (reading raw unscaled tcp.window_size_value)"
                tshark -r "$pcap" -Y "$y_flt" -T fields -e ip.src -e ip.dst -e ipv6.src -e ipv6.dst -e tcp.srcport -e tcp.dstport -e tcp.window_size_value 2>/dev/null | awk -F'\t' -v tf="$tbl_tmp" '
                    BEGIN {
                        while ((getline line < tf) > 0) {
                            p = index(line, "|")
                            if (p > 0) desc[substr(line, 1, p-1)] = substr(line, p+1)
                        }
                        close(tf)
                    }
                    function fmt_ip(ip) {
                        return (index(ip, ":") > 0) ? ("[" ip "]") : ip
                    }
                    function sort_desc(cnt_arr, keys_out,    n, i, j, tmp, w) {
                        n = 0
                        for (w in cnt_arr) keys_out[++n] = w
                        for (i = 1; i <= n; i++) {
                            for (j = i + 1; j <= n; j++) {
                                if (cnt_arr[keys_out[j]] > cnt_arr[keys_out[i]] || (cnt_arr[keys_out[j]] == cnt_arr[keys_out[i]] && (keys_out[j] + 0) < (keys_out[i] + 0))) {
                                    tmp = keys_out[i]; keys_out[i] = keys_out[j]; keys_out[j] = tmp
                                }
                            }
                        }
                        return n
                    }
                    NF >= 7 && $7 != "" {
                        tot++
                        w = $7 + 0
                        src = ($1 != "") ? $1 : $3
                        dst = ($2 != "") ? $2 : $4
                        ep = fmt_ip(src) ":" $5 " -> " fmt_ip(dst) ":" $6
                        if (w == 0) {
                            z_cnt++
                        } else if ((w in desc) || (w >= 8196 && w <= 10099 && w != 8192)) {
                            ns_cnt[w]++
                            if (!(w in ns_ex)) ns_ex[w] = ep
                        } else {
                            peer_cnt[w]++
                            if (!(w in peer_ex)) peer_ex[w] = ep
                        }
                    }
                    END {
                        if (tot + 0 == 0) { print "\n  -> Zero TCP RST packets matched."; exit }
                        printf "  Total RST Packets : %d (Win=0 peer teardowns: %d)\n\n", tot, z_cnt+0
                        ns_n = sort_desc(ns_cnt, ns_keys)
                        if (ns_n > 0) {
                            print "  [NetScaler Reset Codes Decoded (unscaled tcp.window_size_value)]:"
                            for (i = 1; i <= ns_n; i++) {
                                w = ns_keys[i]
                                d = (w in desc) ? desc[w] : "Unlisted code in NetScaler 8196-10099 diagnostic range (check internal reset lookup)"
                                printf "    %6d x [Code %-5s] %s\n             Sample Flow: %s\n", ns_cnt[w], w, d, ns_ex[w]
                            }
                            print ""
                        } else {
                            print "  -> Zero NetScaler reset codes (8196-10062) detected on RST packets.\n"
                        }
                        peer_n = sort_desc(peer_cnt, peer_keys)
                        if (peer_n > 0) {
                            print "  [Non-NetScaler / Standard Peer TCP Receive Windows on RST]:"
                            for (i = 1; i <= peer_n; i++) {
                                w = peer_keys[i]
                                note = (w == 8192 || w == 5840 || w == 64240 || w == 65535) ? "standard OS TCP window" : "outside NS 8196-10099 range"
                                printf "    %6d x [Win=%-6s] (%s | Sample: %s)\n", peer_cnt[w], w, note, peer_ex[w]
                            }
                            print ""
                        }
                    }
                '
            } | _nspage
            rm -f "$tbl_tmp"
            trap - INT
            return 0
            ;;
    esac

    local q="$1"
    if [ "$q" = "0" ]; then
        echo -e "\n  \e[1m[Win = 0]\e[0m Ordinary client/peer socket teardown (not a NetScaler diagnostic reset code).\n"
        return 0
    fi

    local out
    out=$(_ns_reset_table | awk -F'|' -v q="$q" '
        BEGIN {
            lq = tolower(q)
            is_num = (q ~ /^[0-9]+$/) ? 1 : 0
            qn = is_num ? (q + 0) : -1
        }
        {
            code[$1 + 0] = $2
            if (is_num && ($1 + 0) == qn) {
                printf "EXACT|%s|%s\n", $1, $2
                found = 1
            } else if (!is_num && index(tolower($0), lq) > 0) {
                printf "MATCH|%s|%s\n", $1, $2
                found = 1
            }
        }
        END {
            if (!found && is_num && qn > 10099) {
                ws = 2
                while (ws <= 16384) {
                    if (qn % ws == 0) {
                        cand = qn / ws
                        if (cand in code) {
                            printf "SCALED|%d|%d|%s\n", ws, cand, code[cand]
                            found = 1
                        }
                    }
                    ws = ws * 2
                }
            }
            if (!found && is_num && qn >= 8196 && qn <= 10099) {
                printf "UNLISTED|%d|Code sits in NetScaler reset range (>10042 or undocumented) -- verify in internal reset lookup & check show aaa parameter / ns.log.\n", qn
            }
        }
    ')

    if [ -z "$out" ]; then
        echo " -> No NetScaler reset code matched '$q' (note: read unscaled 'tcp.window_size_value' in Wireshark/tshark, not scaled 'tcp.window_size')."
        return 1
    fi

    echo ""
    while IFS='|' read -r kind a b c; do
        case "$kind" in
            EXACT|MATCH)
                echo -e "  \e[1;36m[Reset Code $a]\e[0m $b"
                ;;
            SCALED)
                echo -e "  \e[1;33m[Scaled TCP Window Detected]\e[0m $q / WS $a = \e[1;36mReset Code $b\e[0m"
                echo "  -> $c"
                ;;
            UNLISTED)
                echo -e "  \e[1;33m[Reset Code $a]\e[0m $b"
                ;;
        esac
    done <<< "$out"
    echo ""
}

# --------------------------------------------------------------------
# 10. OFFLINE NEWNSLOG COUNTER TRIAGE & GRAFANA HELPER (nsperf)
# --------------------------------------------------------------------
nsperf() {
    case "${1:-}" in
        -h|--help)
            echo "Usage:"
            echo "  nsperf [filter]"
            echo "  nsperf --grafana [-g <substr> | -f <exact_counter> | -hc]"
            echo ""
            echo "What it does:"
            echo "  Offline newnslog performance, licensing, desync, port-alloc, L2 & SSL counter triage:"
            echo "    - Queries ONLY .ppe.0 per rotation on 14.1 (one .ppe.0 carries all PEs + Aggr)."
            echo "    - Runs 'nsconmsg -d setime' first (appliance clock is often UTC vs folder name)."
            echo "    - Never mixes '-s pedist=1' with string-device counters (prevents col-device abort),"
            echo "      and notes PE-0's expected nsaggregator baseline lead (CPU scale: 1000 = 100%)."
            echo "    - Highlights sys_licensed_throughput / sys_cur_pooled_licensed, Reset-9222 desync"
            echo "      (http_err_rfc7230_desync_ctlen_te), gslb_tot_mep_rpc_password_mismatch,"
            echo "      ip_err_portalloc_failed, nic_err_bdg_muted, nic_tot_bdg_mac_moved,"
            echo "      tcp_err_retransmit_giveups, and top ssl_err_* counters."
            echo "    - '--grafana' prints a pre-filled 'ns 2ts' time-series import one-liner from nsctx."
            return 0
            ;;
        --grafana)
            shift
            _ns_ctx || return 1
            _ns_bundle_meta "$_NS_ROOT" "$_NS_TYPE" >/dev/null 2>&1 || true
            local sel="-tprof"
            if [ "${1:-}" = "-hc" ]; then
                sel="-hc"
            elif [ "${1:-}" = "-g" ] && [ -n "${2:-}" ]; then
                sel="-g $2"
            elif [ "${1:-}" = "-f" ] && [ -n "${2:-}" ]; then
                sel="-f $2"
            fi
            local cnum="${_NS_CASE_NUM:-<CASE_ID>}"
            local bdir
            bdir=$(basename "$_NS_ROOT")
            local nsip="${_NS_META_NSIP:-}"
            { [ -z "$nsip" ] || [ "$nsip" = "N/A" ]; } && nsip="<NSIP>"
            local srv_path="/upload/ftp/${cnum}/${bdir}/var/nslog"
            [ -d "$_NS_ROOT/var/nslog" ] && case "$_NS_ROOT" in /upload/ftp/*) srv_path="$_NS_ROOT/var/nslog" ;; esac
            echo -e "\n\e[1m=== [GRAFANA TIME-SERIES IMPORT ONE-LINER (ns 2ts)] ===\e[0m"
            echo "cd $srv_path"
            echo "ns 2ts $sel -case $cnum -nsip $nsip newnslog*"
            echo ""
            return 0
            ;;
    esac

    _ns_ctx || return 1
    local flt="${1:-}"
    local stats_txt="" setime_out="" pe_out="" bin_target=""
    local ppe_rotations=()

    if [ -d "$_NS_ROOT/var/nslog" ]; then
        local rd
        for rd in "$_NS_ROOT/var/nslog/newnslog" "$_NS_ROOT"/var/nslog/newnslog.[0-9]*; do
            [ -e "$rd" ] || continue
            case "$rd" in *.gz|*.tgz|*.tar|*.bz2|*.zip) continue ;; esac
            if [ -d "$rd" ] && [ -r "$rd/newnslog.ppe.0" ]; then
                ppe_rotations+=("$rd/newnslog.ppe.0")
            elif [ -f "$rd" ] && [ -r "$rd" ]; then
                ppe_rotations+=("$rd")
            fi
        done
        [ ${#ppe_rotations[@]} -gt 0 ] && bin_target="${ppe_rotations[0]}"
    fi

    if [ -s "$_NS_ROOT/offline_analysis/stats_newnslog" ]; then
        stats_txt=$(cat "$_NS_ROOT/offline_analysis/stats_newnslog" 2>/dev/null)
    fi

    if _have nsconmsg && [ -n "$bin_target" ]; then
        setime_out=$(nsconmsg -K "$bin_target" -d setime 2>/dev/null)
        pe_out=$(nsconmsg -K "$bin_target" -g cpu_use -g tcp_cur_ClientConn -g tcp_cur_ServerConn -s pedist=1 -d statswt0 2>/dev/null)
        if [ -z "$stats_txt" ]; then
            stats_txt=$(nsconmsg -K "$bin_target" -g sys_licensed -g sys_cur_pooled_licensed -g cpu_use -g cc_cpu_use -g mem_err -g mbuf -g surgeq -g nic_err_ -g nic_tot_bdg_mac_moved -g ssl_err_ -g sslError -g tcp_err_ -g retransmit -g http_err_ -g gslb_tot_mep_rpc_password_mismatch -g gslb_err_ -g ip_err_portalloc -g limit_drop -g bw_limit -g rate_limit -d statswt0 2>/dev/null)
            [ -z "$stats_txt" ] && stats_txt=$(nsconmsg -K "$bin_target" -s totaled -d statns 2>/dev/null)
        fi
    fi

    if [ -z "$stats_txt" ] && [ -z "$setime_out" ]; then
        echo " -> No offline_analysis/stats_newnslog or nsconmsg/newnslog data available (try 'nsperf --grafana')."
        return 1
    fi

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  OFFLINE NEWNSLOG PERFORMANCE & ESCALATION COUNTER TRIAGE [nsperf]\e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        if [ ${#ppe_rotations[@]} -gt 0 ]; then
            echo "  Target Log(s) : ${#ppe_rotations[@]} rotation(s) (active: ${bin_target#$_NS_ROOT/} -- 14.1 queries .ppe.0 only)"
        fi
        if [ -n "$setime_out" ]; then
            echo -e "\n\e[1;36m[1. Appliance Binary Log Time Window (nsconmsg -d setime -- verify TZ vs folder name)]:\e[0m"
            echo "$setime_out" | grep -iE "NetScaler|start time|end[[:space:]]+time|total duration" | sed 's/^/  /'
        fi

        if [ -n "$pe_out" ]; then
            local pe_clean
            pe_clean=$(echo "$pe_out" | grep -vE "^(Displaying|Performance|reltime|Index|NetScaler|\[MOCK_NSCONMSG\]|$)" | grep -i -- "${flt:-.}" | head -n 20)
            if [ -n "$pe_clean" ]; then
                echo -e "\n\e[1;36m[2. Per-PE CPU & Connection Distribution (-s pedist=1; Note: PE-0 leads slightly via nsaggregator, 1000=100%)]:\e[0m"
                echo "$pe_clean" | sed 's/^/  /'
            fi
        fi

        echo -e "\n\e[1;36m[3. High-Signal Escalation, Licensing, L2, TCP, HTTP & SSL Error Counters]:\e[0m"
        local hi_re='sys_licensed_throughput|sys_licensed_pps|sys_cur_pooled_licensed|http_err_rfc7230_desync_ctlen_te|gslb_tot_mep_rpc_password_mismatch|ip_err_portalloc_failed|tcp_err_ip_portalloc_failed|ip_err_portalloc_exceed|nic_err_bdg_muted|nic_tot_bdg_mac_moved|nic_err_vlan_promisc_tag_drops|tcp_err_retransmit_giveups|nic_err_rl_|ha_err_master_dispute|arp_err_ipaddr_conflicts'
        local gen_re='cpu_use|cc_cpu_use|mem_err|mbuf|surgeq|nic_err_|ssl_err_|ssl_tot_sslError_FatalAlert|handshake_fail|cipher_mismatch|tcp_err_badchecksum|retransmit|http_err_server_busy|http_err_noreuse_|gslb_err_|limit_drop|bw_limit|max_clients|rate_limit'

        local hi_hits
        hi_hits=$(echo "$stats_txt" | grep -iE "$hi_re" | grep -i -- "${flt:-.}" | head -n 30)
        if [ -n "$hi_hits" ]; then
            echo -e "\e[33m  [Key Escalation Signatures & Licensing State]:\e[0m"
            echo "$hi_hits" | sed 's/^/    /'
        fi

        local hits
        hits=$(echo "$stats_txt" | grep -iE "$gen_re" | grep -viE "$hi_re" | grep -v -w '0' | grep -i -- "${flt:-.}" | head -n 50)
        if [ -n "$hits" ]; then
            echo "  [Non-Zero CPU / Memory / Queue / NIC / TCP / HTTP / Top SSL Error Counters]:"
            echo "$hits" | sed 's/^/    /'
        elif [ -z "$hi_hits" ]; then
            echo "  -> All tracked CPU/memory/NIC/SSL/TCP/HTTP/limit counters are 0."
        fi
        echo ""
    } | _nspage
}
