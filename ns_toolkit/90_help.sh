# ====================================================================
# 90_help.sh - EXPLANATORY COMMAND GUIDE (nsusage) & LIVE CHEAT SHEET (lcsh)
# ====================================================================
# Install as: ~/.ns_toolkit/90_help.sh
# Requires  : 00_core.sh loaded first (handled automatically by load_toolkit.sh)

nsusage() {
    local topic="${1:-all}"
    case "$topic" in
        -h|--help)
            echo "Usage: nsusage [topic]"
            echo ""
            echo "What it does:"
            echo "  Displays the full, plain-English NetScaler Analysis Toolkit guide with"
            echo "  recommended case workflows, WinSCP output layout, flags, and real examples."
            echo "  You can also jump directly to a specific section using an optional topic:"
            echo ""
            echo "Available Topics:"
            echo "  nsusage            -> Complete guide (all sections; auto-pages if >500 lines)"
            echo "  nsusage workflow   -> Recommended step-by-step case workflow & WinSCP folder layout"
            echo "  nsusage triage     -> Master triage engines (nsdeep, nstriage, nsshow, rec, context)"
            echo "  nsusage adc        -> ADC / BLX / MPX config, topology, LAS licensing, SSL & HA tools"
            echo "  nsusage mps        -> Console (ADM), Agent, SDX, Telemetry, CVE & cross-bundle nsmatch"
            echo "  nsusage logs       -> Raw log hunters, timestamp slicers & multi-folder newnslog"
            echo "  nsusage pcap       -> PCAP tshark triage, TLS key injection & shell utilities"
            echo ""
            echo "Tip: EVERY single command in this toolkit also supports '<cmd> -h' for full details!"
            return 0
            ;;
    esac

    _nsu_workflow() {
        echo -e "\n\e[1;33m[1. RECOMMENDED CASE WORKFLOW (START HERE)]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  Step 1 : Jump to the case folder on the analysis server:"
        echo "             cs 101963844"
        echo "  Step 2 : Generate your WinSCP-ready dossier (strictly read-only, never modifies logs):"
        echo "             nsdeep -q              -> Fast live-call dossier (auto-detects node or opens"
        echo "                                       case-root picker for 1, multiple, or ALL bundles)"
        echo "             nsdeep -a -q           -> Fast dossier for EVERY bundle + auto 'nsmatch -s'"
        echo "             nsdeep -t 'Dec 24 12:' -> Full dossier + targeted cross-log incident slice"
        echo "  Step 3 : Before digging in manually, start the session recorder inside a bundle:"
        echo "             rec                    -> Records all commands & clean plain-text output into"
        echo "                                       06_session_rec.txt (auto-stops on 2h idle or cd out)"
        echo "  Step 4 : Download ONE folder over WinSCP: <CASE_NUM>_triage/"
        echo ""
        echo "  Unified WinSCP Output Layout (<CASE_NUM>_triage/):"
        echo "    <CASE>_00_cross_bundle_match.txt -> (Case root) Clock/TZ alignment, ADC vs Console build"
        echo "                                  mismatch check, and two-way nitro.log <-> MPS correlation"
        echo "    <Role>-<IP>-<DateTime>/    -> Role prefix: P-, S-, BLX-, SDX-, Console-, Agent-"
        echo "      <CASE>_<Node>_01_nstriage_report.txt -> Phase 1 Executive Scorecard (incl. [TELEMETRY]) & red flags"
        echo "      <CASE>_<Node>_02_show_triage.txt     -> Context-aware server 'show' output (zero -gz, zero warnings)"
        echo "      <CASE>_<Node>_03_system_inventory.txt-> Exact line-numbered TOC + all overview commands"
        echo "      <CASE>_<Node>_04_recent_logs.txt     -> Exact line-numbered TOC + Smart-Dedup Scorecard & timeline"
        echo "      <CASE>_<Node>_05_config_diff.txt     -> (ADC/BLX) Complete Saved ns.conf vs Running config diff"
        echo "      <CASE>_<Node>_06_session_rec.txt     -> Your manual 'rec' session transcript (clean plain text)"
        echo ""
        echo "  Automatic 8-Way Detection: SDX -> Agent -> Console -> BLX -> Backups -> ADC -> ns.conf"
        echo "  Read-Only Guarantee : Customer logs & .gz archives are NEVER extracted or modified."
    }

    _nsu_triage() {
        echo -e "\n\e[1;36m[2. MASTER TRIAGE, CONTEXT & SESSION RECORDING]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  nsdeep [-q] [-a] [-t \"<ts>\"]"
        echo "      One-command dossier generator. Runs immediately inside a bundle, or opens a"
        echo "      case-root picker across all extracted bundles (warns on unextracted archives)."
        echo "      -q = fast live-call mode (nsshow -f + active/.0 logs) | -a = all bundles"
        echo "      -t \"Dec 24 12:0[0-5]\" = appends cross-log incident slice to 04_recent_logs.txt."
        echo ""
        echo "  nstriage [-q | -f]"
        echo "      Phase 1 silent-killer audit tailored to ADC/BLX/MPX/SDX/Console/Agent."
        echo "      Checks disk (LVM wrap + BLX / fallback), nested MPX cores + UNO_*.txt +"
        echo "      core_not_uploaded.out, crash-anchored sweep, RAM sizing, MPX IPMI/SMART,"
        echo "      LAS JSON + legacy .lic, error_ns.conf, config drift, quote-aware SSL, DOWN"
        echo "      entities, DB/Agent/SDX RAID & [TELEMETRY] scorecard -> 01_nstriage_report.txt."
        echo "      -q = Phase 1 only (~5s) | -f = Phase 1 + fast nsshow | (none) = Phase 1 + full nsshow."
        echo ""
        echo "  nsshow [-f | --noprompt]"
        echo "      Context-aware wrapper around the server's 'show' script -> 02_show_triage.txt."
        echo "      Suppresses Python SyntaxWarning, auto-cd's into SDX Management_Service_*,"
        echo "      guards renamed Console folders, and NEVER runs -gz or graph flags."
        echo "      Press 's' during any slow check to skip just that check. Use -f for fast subset."
        echo ""
        echo "  rec [stop | status]"
        echo "      Records your interactive shell commands & clean ANSI-stripped output into"
        echo "      <CASE_NUM>_triage/<Node>/06_session_rec.txt. Disables pager while active."
        echo "      Auto-stops after 2 hours idle or if you cd outside the recorded bundle."
        echo ""
        echo "  nsctx [-r]  |  nsroot"
        echo "      nsctx displays cached bundle root, detected type, SDX SVM/Dom0 or Console"
        echo "      .provisioning/.stylebooks sibling links, and WinSCP output folder (-r resets)."
        echo "      nsroot jumps (cd) straight back to the active bundle root from deep inside logs."
        echo ""
        echo "  nsupdate [-b <branch>] [--with-bashrc]  |  nsreload [-q]  |  nscheck"
        echo "      nsupdate pulls the latest toolkit from GitHub, validates syntax/LF/mktemp, and reloads."
        echo "      nsreload reloads all toolkit modules from \$_NS_TOOLKIT_DIR (-q hides banner)."
        echo "      nscheck validates bash -n syntax, zero CRLF (\\r), and zero broken '\\' lines."
    }

    _nsu_adc() {
        echo -e "\n\e[1;36m[3. ADC (VPX / MPX / BLX) TOPOLOGY, CONFIG, LICENSING, SSL & HA]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  sysinfo"
        echo "      5-way dashboard: Platform (VPX / VPX-on-SDX / MPX / BLX / SDX / ADM / Agent),"
        echo "      Firmware, Serial, Host ID, HA State, Active Admin Partitions, 3-Tier Clock/TZ"
        echo "      (date.out -> showtech/showcmds -> ns.log local-vs-GMT offset + NTP), CPU & RAM."
        echo ""
        echo "  nsips [-p <part>] [name_or_ip | -v [q] | -s | -w <name_or_ip>]"
        echo "      Quote-aware IPv4/IPv6/GSLB topology from ns.conf (optional -p <partition>)."
        echo "      Traces CS -> LB/VPN -> Service/SG -> Backends + ip.addr/ipv6.addr Wireshark filter."
        echo "      -v = VIPs only | -s = SNIPs/VLANs/NetProfiles/routes | -w = Wireshark filter only."
        echo ""
        echo "  nslist [-p <part>] [name | -v [q] | -s [q] | -g [q] | -d <name>]"
        echo "      Lists Virtual Servers (-v), Services (-s), ServiceGroups (-g) with member counts,"
        echo "      or full definition, bindings, SSL config & live showcmds status for <name>."
        echo ""
        echo "  nsdiff [-q | -f | <fileOrDirA> <fileOrDirB>]"
        echo "      Compares NetScaler configs with Firmware Version, Timestamp & +added/-removed."
        echo "      (none) = Interactive 2-step picker (Saved & Running on top; UPGRADE/NEW/OLD tagged)"
        echo "      -q = 1-line unsaved drift | -f = Saved/Running (or Backup history) | dirA dirB = bundle diff."
        echo ""
        echo "  nslic"
        echo "      Full Licensing & LAS audit: live 'show ns license*' from showcmds.txt, decodes"
        echo "      nsconfig/license/.laslicinfo JSON (CCID, OrgID, PEM, lsbuild, activationtype),"
        echo "      identifies Online JWT vs Offline LAS blobs, checks las_cert.pem expiry via openssl,"
        echo "      flags conflicting legacy .lic files, and checks logs for expiry/grace warnings."
        echo ""
        echo "  nscerts [name | -e | -b [name]]"
        echo "      Quote-aware SSL certificate audit (handles space-separated cert names cleanly)."
        echo "      Runs live showcmds OR offline openssl (expiry, SHA-1, key-match) on Full Backups."
        echo "      (none) = all certs + chains/bindings for EXPIRED | -e = EXPIRED only | -b = all chains."
        echo ""
        echo "  nsaudit [--upgrade | --bindings | --aaa | --backup] [-p <part>] [file]"
        echo "      Static ns.conf & Backup auditor: classic policy upgrade blockers, legacy .lic,"
        echo "      SNI-no-fallback, dangling CS/LB/cert refs, nFactor/SAML/LDAP, ZebOS & restore keys."
        echo ""
        echo "  nsha   |  nssec"
        echo "      nsha  : HA node state, syncFailures, offline/newnslog HA events & nssynclog status."
        echo "      nssec : 6-part threat hunt (whitelisted processes, webshells/themes, cron/SSH"
        echo "              persistence, local admins/weak TLS, auth logins & Citrix-Bleed/WAF counts)."
    }

    _nsu_mps() {
        echo -e "\n\e[1;36m[4. CONSOLE (ADM), AGENT, SDX, TELEMETRY, CVE & CROSS-BUNDLE]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  mpshealth"
        echo "      Console/Agent/SDX resource & daemon health: /var usage, Top 15 space hogs from"
        echo "      shell/disk_usage.txt, top-b.out, daemons, ha_info.csv, system_health/*, cores."
        echo "      On SDX: adds SVM xen.csv, xen_health_*.csv, IPMI/SEL, SR-IOV VF counts, plus"
        echo "      Dom0 sdx-inventory, df-alT.out, mdstat.out (RAID), qat-all.txt & xensource/OVS."
        echo ""
        echo "  mpsagent [filter]"
        echo "      Console Agent deep-dive: DNS/NTP & time-sync errors, Cloud tunnel & proxy blockers"
        echo "      (407/502/503, mTLS/x509), mps_cloudagent.log*, agent_self_healing/diag/upgrade,"
        echo "      register_agent_cloud* & var/sdc/log/sdc.log* exceptions."
        echo ""
        echo "  mpstelem [filter]"
        echo "      Telemetry & CallHome pipeline audit: version, execution token, log size, last"
        echo "      upload success vs proxy/TLS/token failures across nstelemetry.log*, tlmy_*,"
        echo "      lstream.log*, nsulfd.log* (and ADC nsconfig/.callhome.conf + var/log/callhome.log)."
        echo ""
        echo "  mpsdb [filter]"
        echo "      PostgreSQL/PGXL/Redis audit: mpsdb/pg_catalog counts, db_distribution_mini.txt,"
        echo "      DbCorruptionCheck.log, postgresql-*.log*, pgxl_node_client*.log*, purge & Redis."
        echo ""
        echo "  mpslic [filter]"
        echo "      Console/SDX licensing & Cloud Connect: las_license_*.csv, lmstat.out,"
        echo "      cc_on_prem_las.log*, cloud_connect_diagnostics*, license*.log* & SDX ProdlicSDK*."
        echo ""
        echo "  mpsinv [filter]"
        echo "      Inventory & NITRO polling errors (401/403/TLS/timeout), mps_event/mps_service,"
        echo "      AppFlow decoder drops, plus linked .provisioning & .stylebooks sibling log errors."
        echo ""
        echo "  mpscve [CVE_ID | ADC_IP]"
        echo "      Security Advisory / CVE checker: runs 'show --adm cve' (safely), scans cve_*.log*"
        echo "      & MPS logs, and cross-checks ns.csv + last inventory sync + telemetry to prove"
        echo "      whether a flagged CVE is a stale-inventory false positive."
        echo ""
        echo "  mpslg <pattern>"
        echo "      Unified read-only zgrep across var/mps/log, var/sdc/log, var/ulflog, linked"
        echo "      .provisioning/.stylebooks logs, and SDX Dom0 var/log."
        echo ""
        echo "  nsmatch [IP_or_CVE] [-s]"
        echo "      Cross-bundle correlator across ALL bundles in a case folder:"
        echo "        1) Side-by-side Clock & Timezone alignment table"
        echo "        2) ADC actual build vs Console polled build (ns.csv / managed_device.csv)"
        echo "        3) Two-way ADC nitro.log/admautoreg.log <-> Console/Agent log correlation"
        echo "      Auto-detects pairing (ADC+Console, HA Pair, Same-Node Snapshots + firmware jumps),"
        echo "      summarizes API pollers, and saves <CASE_NUM>_00_cross_bundle_match.txt with -s."
    }

    _nsu_logs() {
        echo -e "\n\e[1;36m[5. RAW LOG HUNTERS & TELEMETRY (UNFILTERED, AUTO-PAGES >500 LINES)]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  Note: Standalone hunters below return 100% raw lines (unlike nsdeep's Smart Dedup)."
        echo ""
        echo "  nslg [pattern]         : Step through var/log/ns.log* newest-first, or zgrep all."
        echo "  nscfg [pattern]        : Step through nsconfig/ns.conf* backups, or grep all."
        echo "  nstime <pattern>       : Search ns.log*, messages*, notice.log* & nitro.log* at once."
        echo "  nswaf [filter]         : Extract raw APPFW_* and BOT_* blocks from ns.log*."
        echo "  nsauth [filter]        : Extract raw AAA, SAML, LDAP, LOGIN & EPA events from ns.log*."
        echo "  nsvpn [filter]         : Extract raw SSLVPN, STA ticket & ICA drops (ns.log* + nsvpn.log*)."
        echo "  nsnotice [filter]      : Extract raw monitor/service/server UP/DOWN flaps (notice.log*)."
        echo "  nshttp [filter]        : Extract raw HTTP 5xx errors from httperror.log* & httperror-vpn.log*."
        echo "  nsapi [filter]         : Extract raw NITRO API logins & JSON errorcode/ERROR (nitro.log*)."
        echo "  nsboot                 : Hunt reboots, panics, savecore.log* & BLX blx-boot.log."
        echo "  nscrashes              : List cores (incl. MPX var/core/<N>/), UNO_*.txt & core_not_uploaded.out."
        echo "  nsoffline              : Dump pre-extracted HA/entity events from offline_analysis/."
        echo "  nsps [pattern]         : View/grep ps-aluxHwr.out / ps-aluxwr.out / ps-aux.out."
        echo "  nsroute [pattern]      : View/grep netstat-rn.out (or SDX Dom0 ip-route.out)."
        echo "  allnewnslog [mode] [T] : Loop all var/nslog/newnslog* folders with nsconmsg -d <mode>"
        echo "                           (default: event; optional 2nd arg for -T interval, e.g. 'stats 300')."
    }

    _nsu_pcap() {
        echo -e "\n\e[1;36m[6. PCAP / TLS DECRYPTION & GENERAL SERVER UTILITIES]\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  pcap-inject <keys> <in.pcap> [out.pcapng] : Embed TLS secrets into .pcapng for Wireshark."
        echo "  pcap-sni / pcap-http <file>               : Extract TLS SNI hostnames or HTTP requests (CSV)."
        echo "  pcap-conv / pcap-endp <file>              : TCP conversation & IP endpoint stats (tshark)."
        echo "  pcapinfo / pcapmerge / pcap-ssl           : capinfos / mergecap -w / editcap TLS shorthand."
        echo ""
        echo "  cs <case_num>  : cd /upload/ftp/<case_num>         |  ll / lr / llr : Directory listings/tree"
        echo "  ff <name>      : Recursive filename search         |  ft <text>     : Binary-safe text search"
        echo "  json <file>    : Colorized JSON viewer (if jq)     |  alert         : Bell + [DONE]/[FAIL]"
        echo "  lcsh           : Live NetScaler CLI & FreeBSD shell troubleshooting command cheat sheet"
        echo ""
        echo "  Sharing with Colleagues on This Host:"
        echo "    source ${_NS_TOOLKIT_DIR:-/home/brahmadatt.mishra/.ns_toolkit}/load_toolkit.sh"
    }

    {
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  NETSCALER ANALYSIS TOOLKIT v${_NS_TOOLKIT_VERSION:-3.1} -- EXPLANATORY COMMAND REFERENCE\e[0m"
        echo -e "\e[1m  Crafted & Maintained by: Brahma Datt  |  Run '<command> -h' for full options\e[0m"
        echo -e "\e[1m================================================================================\e[0m"

        case "$topic" in
            workflow|start|flow)    _nsu_workflow ;;
            triage|deep|rec)        _nsu_triage ;;
            adc|blx|ssl|lic|diff)   _nsu_adc ;;
            mps|adm|sdx|agent|cve)  _nsu_mps ;;
            logs|log|hunt)          _nsu_logs ;;
            pcap|util|utils)        _nsu_pcap ;;
            all|*)
                _nsu_workflow
                _nsu_triage
                _nsu_adc
                _nsu_mps
                _nsu_logs
                _nsu_pcap
                ;;
        esac
        echo -e "\n\e[1m================================================================================\e[0m\n"
    } | _nspage
    unset -f _nsu_workflow _nsu_triage _nsu_adc _nsu_mps _nsu_logs _nsu_pcap
}

# --------------------------------------------------------------------
# LIVE APPLIANCE TROUBLESHOOTING CHEAT SHEET (lcsh)
# --------------------------------------------------------------------
lcsh() {
    case "$1" in
        -h|--help)
            echo "Usage: lcsh"
            echo ""
            echo "What it does:"
            echo "  Prints a copy-paste reference of high-value commands to run directly on a"
            echo "  LIVE NetScaler ADC, FreeBSD shell, or SDX/Console appliance during a customer call."
            return 0
            ;;
    esac

    {
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  LIVE NETSCALER TROUBLESHOOTING CHEAT SHEET (ON-BOX CLI & SHELL)\e[0m"
        echo -e "\e[1m================================================================================\e[0m"

        echo -e "\n\e[1;36m[1. System, HA, NTP & Licensing (NetScaler CLI)]\e[0m"
        echo "  show hardware              -> Platform (VPX/MPX), CPU cores, Serial Number & Host ID."
        echo "  show version               -> Exact running firmware build and compilation date."
        echo "  show ha node               -> Verify Primary/Secondary state, propagation & sync status."
        echo "  show ha syncFailures       -> Pinpoint exact command causing HA config sync failure."
        echo "  show ntp status            -> Check NTP offset (clock skew breaks SAML/Kerberos/LAS)."
        echo "  show ns license            -> Active edition, features & bandwidth/vCPU limits."
        echo "  show ns licenseparameters  -> Pooled/LAS allocation & grace period countdown."
        echo "  show ns licenseservers     -> Verify reachability to Console/ADM or LAS endpoint."
        echo "  show ns partition          -> List Admin Partitions (switch with 'switch ns partition <p>')."

        echo -e "\n\e[1;36m[2. Live Telemetry Counters (FreeBSD Shell -- /var/nslog/newnslog)]\e[0m"
        echo "  nsconmsg -d event          -> Watch HA transitions, link flaps & entity UP/DOWN live."
        echo "  nsconmsg -d consmsg        -> Watch live kernel/PE console warnings, memory & HW faults."
        echo "  nsconmsg -K newnslog -s totaled -d statns | grep -iE 'err|drop|fail'"
        echo "                             -> Total hardware/CPU/memory/NIC drops in current newnslog."
        echo "  nsconmsg -K newnslog -s ConLb=10.0.0.5 -d oldconmsg"
        echo "                             -> Exact probe reason why backend IP 10.0.0.5 was marked DOWN."

        echo -e "\n\e[1;36m[3. Live Log Tailing & Auth Debugging (FreeBSD Shell)]\e[0m"
        echo "  cat /tmp/aaad.debug                                           -> Live LDAP/RADIUS/SAML/KCD auth trace."
        echo "  tail -f /var/log/ns.log | grep -iE 'AAA|SAML|LOGIN|EPA|sslvpn' -> Live Gateway & AAA events."
        echo "  tail -f /var/log/ns.log | grep -iE 'APPFW|BOT'                 -> Live WAF & Bot blocks."
        echo "  tail -f /var/log/notice.log | grep -iE 'DOWN|UP'               -> Live backend monitor flaps."
        echo "  tail -f /var/log/nitro.log                                     -> Live Console/API NITRO calls."
        echo "  tail -f /var/log/auth.log                                      -> Live SSH/GUI management logins."

        echo -e "\n\e[1;36m[4. Packet Tracing & SSL Key Logging (CLI / FreeBSD Shell)]\e[0m"
        echo "  set ns param -sslkey ALL                                      -> Enable SSL master-key logging (CLI)."
        echo "  start nstrace -size 0 -mode SSLKEYLOG                         -> Capture full trace + TLS keys (CLI)."
        echo "  nstrace.sh -sz 0 -m LINK -f 'CONNECTION.IP.EQ(192.168.1.100)' -> Filtered client-IP capture (Shell)."
        echo "  (Stop with 'stop nstrace' or Ctrl+C; output lands under /var/nstrace/)"

        echo -e "\n\e[1;36m[5. GSLB, Console (ADM) & OS Quick Checks]\e[0m"
        echo "  show gslb site | show gslb service | show gslb monitor        -> Check GSLB & MEP health (CLI)."
        echo "  df -h | top -b | netstat -rn | ls -lah /var/core /var/crash   -> Disk, CPU, routes & cores (Shell)."
        echo "  ps auxw | grep -iE 'mps_|postgres|nstelemetry|lstream'        -> Console/Agent daemon check (Shell)."
        echo -e "\e[1m================================================================================\e[0m\n"
    } | _nspage
}
