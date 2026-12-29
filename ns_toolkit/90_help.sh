# ====================================================================
# 90_help.sh - EXPLANATORY COMMAND GUIDE (nsusage) & LIVE CHEAT SHEET (lcsh)
# ====================================================================
# Install as: ~/.ns_toolkit/90_help.sh
# Requires  : 00_core.sh loaded first (handled automatically by load_toolkit.sh)

nsusage() {
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsusage" || return 1; fi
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
            echo "  nsusage triage     -> Master triage engines (nsdeep, nstriage, nsfp, nsshow, rec, context)"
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
        echo "             nsfp                   -> Standalone fast escalation-fingerprint scanner (B1-B15 + gems)"
        echo "  Step 3 : Before digging in manually, start the session recorder inside a bundle:"
        echo "             rec                    -> Records all commands & clean plain-text output into"
        echo "                                       <CASE>_<Node>_06_session_rec.txt (auto-stops on 2h idle or cd out)"
        echo "  Step 4 : Download ONE folder over WinSCP: <CASE_NUM>_triage/"
        echo ""
        echo "  Unified WinSCP Output Layout (<CASE_NUM>_triage/):"
        echo "    <CASE>_00_CASE_SUMMARY.txt       -> (Case root) 1-page combined Scorecards & HA/build digest"
        echo "    <CASE>_00_cross_bundle_match.txt -> (Case root) Clock/TZ alignment, HA parity, ADC vs Console build"
        echo "                                  mismatch check, and two-way nitro.log <-> MPS correlation"
        echo "    <Role>-<IP>-<DateTime>/    -> Role prefix: P-, S-, BLX-, SDX-, Console-, Agent-"
        echo "      <CASE>_<Node>_01_nstriage_report.txt -> Phase 1 Executive Scorecard (incl. [TELEMETRY]) & red flags"
        echo "      <CASE>_<Node>_02_show_triage.txt     -> Context-aware server 'show' output (zero -gz, zero warnings)"
        echo "      <CASE>_<Node>_03_system_inventory.txt-> Exact line-numbered TOC + all overview commands"
        echo "      <CASE>_<Node>_04_recent_logs.txt     -> Exact line-numbered TOC + Smart-Dedup Scorecard & timeline"
        echo "      <CASE>_<Node>_05_config_diff.txt     -> (ADC/BLX) Complete Saved ns.conf vs Running config diff"
        echo "      <CASE>_<Node>_06_session_rec.txt     -> Your manual 'rec' session transcript (clean plain text)"
        echo "      <CASE>_<Node>_07_gw_cvad_report.txt  -> (Gateway bundles) Auto-generated CVAD boundary proof report"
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
        echo "      entities, single-pass messages* sweep, Guards A1/A3 (LOGIN_FAILED & raid/r0 MBR),"
        echo "      C6 NTP silent-blindness, B15 AppFW endpoint blocks, cached nsfp & [TELEMETRY]"
        echo "      scorecard (exact-deduped) -> <CASE>_<Node>_01_nstriage_report.txt."
        echo "      -q = Phase 1 only (~5s) | -f = Phase 1 + fast nsshow | (none) = Phase 1 + full nsshow."
        echo ""
        echo "  nsfp [--scorecard]"
        echo "      Single-pass escalation fingerprint scanner (cached in nsdeep 03_system_inventory.txt)."
        echo "      Checks B1-B15 + gems: 0-byte .nshostuuid/KEK & certKey \"\", RST-199 storm,"
        echo "      af_collector_rest_ loop, Azure mcevf PCI swap, AWS cloud-ha-daemon PIP->ENI/SigV4,"
        echo "      ISSU no-syncvlan, SDX svm.conf/1-Mbps LAS throttle/OOS Sig A vs B/force_stop,"
        echo "      Console port-80 deadlock/1125/evergreen assets, LogonPoint/a & shell-injection,"
        echo "      GUI >8MB backup 500, OAuth state Base64, AppFW schema block & NTP blind daemon."
        echo "      --scorecard emits machine-readable CRIT|/WARN| lines."
        echo ""
        echo "  nsshow [-f | --noprompt]"
        echo "      Context-aware wrapper around the server's 'show' script -> 02_show_triage.txt."
        echo "      Suppresses Python SyntaxWarning, auto-cd's into SDX Management_Service_*,"
        echo "      guards renamed Console folders, and NEVER runs -gz or graph flags."
        echo "      Press 's' during any slow check to skip just that check. Use -f for fast subset."
        echo ""
        echo "  rec [stop | status]"
        echo "      Records your interactive shell commands & clean ANSI-stripped output into"
        echo "      <CASE_NUM>_triage/<Node>/<CASE>_<Node>_06_session_rec.txt. Disables pager while active."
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
        echo "  nsips [-a|-A|-c <file>|-C|-p <part>] [name_or_ip | -v [q] | -s | -w <name_or_ip>]"
        echo "      Quote-aware IPv4/IPv6/GSLB topology from ns.conf (optional -p <partition>)."
        echo "      Traces CS -> LB/VPN -> Service/SG -> Backends + ip.addr/ipv6.addr Wireshark filter."
        echo "      -v = VIPs only | -s = SNIPs/VLANs/NetProfiles/routes | -w = Wireshark filter only."
        echo ""
        echo "  nslist [-a|-A|-c <file>|-C|-p <part>] [name | -v [q] | -s [q] | -g [q] | -d <name>]"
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
        echo "  nscerts [-a|-A|-c <file>|-C|-p <part>] [name | -e | -b [name] | -t [q]]  (alias: nstls)"
        echo "      Quote-aware SSL certificate audit (handles space-separated cert names cleanly)."
        echo "      Runs live showcmds OR offline openssl (expiry, SHA-1, key-match) on Full Backups."
        echo "      (none) = all certs + chains/bindings for EXPIRED | -e = EXPIRED only | -b = all chains."
        echo ""
        echo "  nsgw [-s] [-a|-A|-c <file>|-C|-p <part>] [filter]  (alias: nscvad)"
        echo "      Gateway <-> CVAD boundary auditor: VPN/SessionActions, live STA UP/DOWN,"
        echo "      Gateway/StoreFront/SAML certs, nFactor/NTP, Backend DTLS 1.2, Referer-only"
        echo "      sessionPolicy gap, OAuth state Base64, SAML authnProfile owner, DHT reconnect"
        echo "      drops vs benign Skip Code [143], Wireshark proof & CVAD handoff (-s saves 07_)."
        echo ""
        echo "  nsaudit [-a|-A|-c <file>|-C|-p <part>] [--upgrade|--bindings|--aaa|--backup] [file]"
        echo "      Static ns.conf & Backup auditor: classic policy upgrade blockers, legacy .lic,"
        echo "      SNI-no-fallback, af_collector_rest_ loops, empty certKey \"\"/KEK, dangling refs,"
        echo "      nFactor/SAML/LDAP, ZebOS & restore keys."
        echo ""
        echo "  nsgslb [-a|-A|-c <file>|-C|-p <part>] [filter]"
        echo "      GSLB sites/vServers/services, live showcmds MEP & syncStatus audit."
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
        echo "      Flags SDX factory var/mps/svm.conf defects & disabled NSConsoleAssetDelivery.json."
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
        echo "      Scans mps_config.log* for 1-Mbps LAS throttle, port-80 deadlock & errorcode 1125."
        echo ""
        echo "  mpsinv [filter]"
        echo "      Inventory & NITRO polling errors (401/403/TLS/timeout), mps_event/mps_service,"
        echo "      AppFlow decoder drops, linked .provisioning/.stylebooks errors, OOS Sig A (real"
        echo "      VPX) vs Sig B (127.0.0.1:5555 fake OOS) classifier & action=force_stop callers."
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
        echo "  nstls / nsperf : 3-Tier Effective TLS & Cipher Matrix / Compact newnslog perf & drops"
        echo "  nsredact / nsunpack : Read-only IP/secret sanitizer / Traversal-safe archive extractor"
        echo "  nsaccess / nsclean  : (Owner) Timed allowlist & 100KB audit logs / Stale-file cleaner"
        echo "  lcsh [topic]   : Live NetScaler 14.1 cheat sheet (ports | base | gw | pipes | scripts | trace | qol | hw)"
        echo ""
        echo "  Sharing with Colleagues on This Host:"
        echo "    Owner-controlled via: nsaccess allow <colleague_username> [perm|24h|72h|7d]"
    }

    {
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  NETSCALER ANALYSIS TOOLKIT v${_NS_TOOLKIT_VERSION:-3.6} -- EXPLANATORY COMMAND REFERENCE\e[0m"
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
    if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "lcsh" || return 1; fi
    local topic="${1:-all}"
    case "$topic" in
        -h|--help)
            echo "Usage: lcsh [topic]"
            echo ""
            echo "What it does:"
            echo "  Prints a copy-paste reference of verified NetScaler 14.1 LIVE ON-BOX commands"
            echo "  (Port Matrix & port-block tests, CLI validators, /tmp/*.debug named pipes,"
            echo "  built-in /netscaler/ scripts, QoL one-liners, and platform hardware checks)"
            echo "  to run directly on a LIVE NetScaler during a customer bridge call."
            echo ""
            echo "Available Topics (instant jump during live calls):"
            echo "  lcsh           -> Full Live 14.1 Cheat Sheet (all 8 sections)"
            echo "  lcsh ports     -> Required Ports Matrix & Live Port-Block / Firewall / ACL Tests"
            echo "  lcsh base      -> System, HA, NTP, LAS Licensing & Built-In CLI Validators"
            echo "  lcsh gw        -> Live Gateway <-> CVAD, ICA/EDT, StoreFront & Auth Inspection"
            echo "  lcsh pipes     -> All 5 Live /tmp/*.debug Named Pipes (incl. CTX223494 KCD note)"
            echo "  lcsh scripts   -> Built-In /netscaler/ & /var/mastools/ Scripts (incl. CTX209146 FIPS safety)"
            echo "  lcsh trace     -> Live nsconmsg Telemetry, nstcpdump.sh & Linked SSLKEYLOG Tracing"
            echo "  lcsh qol       -> Quality-of-Life Live One-Liners (config grep, sessions, drill, audit logs)"
            echo "  lcsh hw        -> Platform Checks (Cloud VPX vs. MPX-Only HW, Mellanox, BLX, SDX, Console)"
            return 0
            ;;
    esac

    _lcsh_ports() {
        echo -e "\n\e[1;36m[1. Required Ports Matrix & Live Port-Block / Firewall / ACL Diagnostics]\e[0m"
        echo "  [Core NetScaler Port Matrix]:"
        echo "    HA (Pair)      : UDP 3003 (heartbeats) | TCP 3010 / 3008 SSL (sync/prop) | TCP 22 (file sync)"
        echo "    GSLB & MEP     : UDP/TCP 53 (DNS/ADNS) | TCP 3011 / 3009 SSL (MEP) | TCP 3008 & 22 (auto-sync)"
        echo "    Gateway / CVAD : TCP 443 (Client<->GW) | TCP 80/443 (SNIP<->SF & STA ctxsta.dll)"
        echo "                     TCP 1494 (ICA) | TCP 2598 (CGP/Session Reliability) | UDP 443 (EDT/DTLS)"
        echo "    Auth / AD      : TCP 389 (LDAP) | TCP 636 (LDAPS) | UDP/TCP 88 (Kerberos) | TCP 464 (Kpasswd)"
        echo "                     UDP 1812/1813 (RADIUS) | TCP 49 (TACACS+)"
        echo "    Mgmt / Infra   : TCP 22 (SSH) | TCP 80/443 (GUI/NITRO) | UDP 123 (NTP) | UDP 514 / TCP 6514 (Syslog)"
        echo "                     UDP 161/162 (SNMP) | UDP 4739 (AppFlow) | TCP 443 (LAS/Cloud/CallHome) | TCP 27000 (FlexLM)"
        echo "    Console / ADM  : TCP 443 (Agent<->Cloud/NITRO) | TCP 5563 (Logstream) | UDP 4739 (AppFlow)"
        echo "    Cluster        : UDP 3003 (HB) | TCP 3011/3009 (backplane) | UDP 4789 (L3 VXLAN)"
        echo ""
        echo "  [Live Port-Block & Reachability Tests (NOTE: 'nc'/'netcat' is NOT installed on NS 14.1!)]:"
        echo "    curl -v --connect-timeout 3 --interface <SNIP> telnet://<IP>:<PORT> -> Test ANY TCP port from a specific SNIP!"
        echo "    telnet <IP> <PORT>                                                  -> Quick TCP connect test from NSIP."
        echo "    curl -vk --interface <SNIP> https://<IP>:<PORT>                     -> Test backend HTTPS/SNI/cert from SNIP."
        echo "    openssl s_client -connect <IP>:<PORT> -servername <FQDN> -showcerts -> Full backend TLS handshake & chain."
        echo "    ping -S <SNIP> -D -s 1472 <IP>                                      -> SNIP routing + Path MTU / DF blackhole test (EDT!)."
        echo "    traceroute -s <SNIP> <IP>                                           -> L3 hop-by-hop path from SNIP."
        echo "    nstcpdump.sh -i <iface> host <IP> and port <PORT>                   -> Live dataplane sniffer (proves SYN w/ 0 SYN-ACK or RST!)."
        echo ""
        echo "  [Check If NetScaler Itself Is Blocking the Port (CLI & Shell)]:"
        echo "    show ns acl | show ns acl6 | show ns simpleacl | stat ns acl        -> Check DENY ACL rules & live hit counters!"
        echo "    show ns pbr | stat ns pbr                                           -> Check Policy-Based Routing overrides/drops."
        echo "    show ns ip <NSIP_or_SNIP>                                           -> Verify -mgmtAccess/-gui/-ssh/-dynamicRouting flags."
        echo "    nsconmsg -K /var/nslog/newnslog -d stats | grep -iE 'acl|deny|drop|rst|unreach'"
    }

    _lcsh_base() {
        echo -e "\n\e[1;36m[2. System, HA, NTP, LAS Licensing & Built-In Validators (NetScaler CLI)]\e[0m"
        echo "  show version | show hardware | stat system -detail -> Build, platform, CPU/RAM & HW health."
        echo "  show ha node | show ha syncFailures                -> Primary/Secondary state, propagation & exact sync-failure command."
        echo "  diff ns config                                     -> Unsaved running config drift check before reboot/upgrade."
        echo "  show ntp status | show ntp server                  -> NTP offset (clock skew breaks SAML, Kerberos & LAS JWT)."
        echo "  show ns license | show ns laslicense               -> Active edition, limits & LAS license entitlement."
        echo "  show ns licenseparameters | show ns licenseactivationdata -> Pooled/LAS grace period & activation state."
        echo "  show ns licenseservers                             -> Reachability to Console/ADM or LAS endpoints."
        echo "  show ns partition | switch ns partition <name>     -> Inspect or switch Admin Partitions."
        echo "  check system hwerror | show raid                   -> Built-in hardware & disk RAID health validators (MPX)."
        echo "  show gslb site | show gslb syncStatus              -> GSLB remote site MEP state & auto-sync status."
    }

    _lcsh_gw() {
        echo -e "\n\e[1;36m[3. Live Gateway <-> CVAD, ICA/EDT & Auth Inspection (CLI & Shell)]\e[0m"
        echo "  check vpn vserver <gw_vs>                          -> Built-in NetScaler 14.1 Gateway config/binding validator!"
        echo "  show vpn vserver <gw_vs>                           -> Verify every bound STA shows State: UP & matches StoreFront."
        echo "  show vpn sessionAction <sa> | show vpn sfconfig    -> Verify storefrontUrl, ssoDomain, SSO=ON, ICAProxy=ON."
        echo "  show vpn storeinfo                                 -> Verify Gateway-to-StoreFront store discovery."
        echo "  show vpn icaConnection | show vpn icaDtlsConnection -> Live active HDX TCP & EDT/DTLS user sessions."
        echo "  show vpn session | show aaa session                -> Active Gateway & AAA/TM user sessions."
        echo "  check aaa kcdAccount <name>                        -> Built-in Kerberos KCD account validator."
        echo "  tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log | grep -iE 'LOGIN|SSO|STA|ICA|SSL_VPN'"
        echo "  cat /var/log/portaltheme.log                       -> RfWebUI / Gateway portal theme load errors."
    }

    _lcsh_pipes() {
        echo -e "\n\e[1;36m[4. Live Named Debug Pipes in /tmp/ (Zero Disk Overhead -- FreeBSD Shell)]\e[0m"
        echo "  cat /tmp/aaad.debug                                -> Live LDAP / RADIUS / SAML / TACACS / nFactor auth trace."
        echo "  cat /tmp/nskrb.debug                               -> Live Kerberos KCD/SSO debug (CTX223494: post-11.1 KCD caches"
        echo "                                                        in PE RAM after 1st logon; also check ns.log & 'nsconmsg -d stats | grep kcd')."
        echo "  cat /tmp/iked.debug                                -> Live IPsec / CloudBridge IKE tunnel negotiation debug."
        echo "  cat /tmp/auditlog.debug                            -> Live external syslog / auditlog delivery debug."
        echo "  cat /tmp/pitboss.debug                             -> Live daemon watchdog / crash-restart debug (nsppe/nsconfigd/nsaaad)."
    }

    _lcsh_scripts() {
        echo -e "\n\e[1;36m[5. Built-In Live NetScaler 14.1 Scripts (/netscaler/ & /var/mastools/)]\e[0m"
        echo "  /netscaler/kerberos_check.sh                       -> Built-in Kerberos KCD & keytab configuration validator."
        echo "  /netscaler/connectivity_test.py                    -> Outbound connectivity test (LAS / Cloud / CallHome / Proxy)."
        echo "  /netscaler/certificate_check.py                    -> Built-in SSL cert/key & digest verification tool."
        echo "  /netscaler/nspepi -c /nsconfig/ns.conf             -> Classic-policy pre-upgrade checker (also: /netscaler/check_invalid_config)."
        echo "  /netscaler/nsconfigaudit                           -> Built-in NetScaler config audit tool."
        echo "  /netscaler/monitors/nsumon-debug.pl <script>       -> Debug custom Perl monitors (nssf.pl, nsldap.pl, nswi.pl) live."
        echo "  /netscaler/nsdiskspace.sh | /netscaler/ns_cleanup.sh -> Disk space breakdown & safe cleanup when /var is near 100%."
        echo "  /netscaler/sslstats | /netscaler/icstats           -> Live SSL & Integrated Caching shell counters."
        echo "  /var/mastools/scripts/mastools_diag                -> Live built-in Console Agent diagnostics (logs: /var/mastools/logs/)."
        echo "  /var/mastools/telemetry/forwarder/onprem_tlmy_diagnostics.py -> Live built-in Telemetry forwarder diagnostics."
        echo "  [!] SAFETY (CTX209146): NEVER run deprecated /netscaler/ns_hw_err.bash on a FIPS appliance (can hang/crash!). Use 'stat system -detail'."
    }

    _lcsh_trace() {
        echo -e "\n\e[1;36m[6. Live Telemetry (nsconmsg), nstcpdump.sh & Linked SSLKEYLOG Tracing]\e[0m"
        echo "  nsconmsg -d event                                  -> Live HA transitions, link flaps & entity UP/DOWN events."
        echo "  nsconmsg -d consmsg                                -> Live kernel/PE console warnings, memory & hardware faults."
        echo "  nsconmsg -K /var/nslog/newnslog -s totaled -d statns | grep -iE 'err|drop|fail|limit'"
        echo "  nsconmsg -K /var/nslog/newnslog -s ConLb=<IP> -d oldconmsg  -> Exact probe reason why backend <IP> went DOWN."
        echo "  nstcpdump.sh -i <iface> host <IP>                  -> Quick live dataplane sniffer (sees VIP/SNIP traffic; tcpdump sees NSIP only)."
        echo "  CLI Trace (Client <-> VIP + SNIP <-> Backend linked in ONE capture):"
        echo '    set ns param -sslkey ALL'
        echo '    start nstrace -size 0 -mode SSLKEYLOG -link ENABLED -filter "CONNECTION.IP.EQ(<Client_IP>)"'
        echo '    (Reproduce -> stop nstrace | Shell: cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log)'
    }

    _lcsh_qol() {
        echo -e "\n\e[1;36m[7. Quality-of-Life Live One-Liners (Config Grep, Flows, DNS 'drill' & Audit Logs)]\e[0m"
        echo "  [CLI Speed Tricks]:"
        echo "    show ns runningConfig | grep -i <keyword>                    -> Instant live config search without leaving CLI."
        echo "    show ns connectiontable \"CONNECTION.IP.EQ(<IP>)\" -detail full -> Active flows, SNIP NAT translation, TCP state & idle time."
        echo "    stat lb vserver <vs> | stat service <svc> | stat interface   -> Live hit counts, surge queue, errors & NIC drops."
        echo "    show ns mode | show ns feature | show ns timeout | show ssl parameter -> Instant global mode/timeout/SSL posture check."
        echo "    show ssl certKey | grep -iE 'Name:|Status:|Days to'          -> Fast CLI overview of all cert expirations."
        echo "    save ns config                                               -> Save config cleanly after any fix."
        echo ""
        echo "  [FreeBSD Shell QoL & On-Box Diagnostic Files]:"
        echo "    drill <fqdn> @<dns_ip>                                       -> Native DNS lookup ('dig'/'nslookup' NOT installed on 14.1!)."
        echo "    nsmap -d -t                                                  -> Interface-to-NIC mapping & dataplane link table."
        echo "    sockstat -4 -6 -l | lsof -i | monit summary                  -> Listening sockets, active connections & daemon supervisor."
        echo "    tail -n 50 /var/log/bash.log /var/log/sh.log                 -> Audit trail of all FreeBSD shell commands run on the box."
        echo "    cat /var/nslog/signedexe.log                                 -> Veriexec / Signed executable integrity alerts."
        echo "    cat /var/nslog/nsumond/nsumond.log                           -> Custom user-monitor (nssf.pl/nsldap.pl) probe failures."
        echo "    cat /var/netscaler/gslb/error /var/netscaler/gslb_sync/status -> Live GSLB auto-sync errors & status."
        echo "    cat /var/nsinstall/ns-installer.log /var/nsinstall/certkey_digestcheck_details.txt -> Live upgrade & cert-digest checks."
        echo "    cat /var/mastools/license/license_status.conf /var/mastools/telemetry/status/collection_status"
    }

    _lcsh_hw() {
        echo -e "\n\e[1;36m[8. Platform-Specific Live Checks (Cloud VPX / MPX / BLX / SDX / Console)]\e[0m"
        echo "  OS Base   : df -akin | top -b -n 1 | vmstat 1 5 | netstat -rn | ls -lah /var/core /var/crash"
        echo "  Cloud VPX : /etc/nsazureagent_ctl | /etc/gcpaccountsd_ctl | /etc/nscloudhaagent_ctl | xenstore-ls (Xen/AWS)"
        echo "  MPX Only  : ipmitool sensor list | ipmicfg | smartctl -a /dev/ada0 | MegaCli64 -LDInfo -Lall -aALL"
        echo "  MPX NICs  : mstlink -d <dev> | mstmget_temp -d <dev> | mstflint -d <dev> q  (Mellanox NIC link/temp/FW)"
        echo "  SDX Dom0  : cat /proc/mdstat | xl list | xl dmesg | df -alT"
        echo "  Console   : ps auxw | grep -iE 'mas_|postgres|redis|nstelemetry|lstream'"
    }

    {
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  LIVE NETSCALER 14.1 TROUBLESHOOTING CHEAT SHEET (ON-BOX CLI & SHELL ONLY)\e[0m"
        echo -e "\e[1m  Tip: Jump directly with 'lcsh ports | base | gw | pipes | scripts | trace | qol | hw'\e[0m"
        echo -e "\e[1m================================================================================\e[0m"

        case "$topic" in
            port|ports|fw|acl|block)    _lcsh_ports ;;
            base|cli|sys|ha|lic|gslb)   _lcsh_base ;;
            gw|cvad|vpn|ica|auth)       _lcsh_gw ;;
            pipe|pipes|debug|tmp)       _lcsh_pipes ;;
            script|scripts|tools)       _lcsh_scripts ;;
            trace|pcap|conmsg|tcpdump)  _lcsh_trace ;;
            qol|tips|dns|drill|audit)   _lcsh_qol ;;
            hw|mpx|vpx|sdx|blx|adm)     _lcsh_hw ;;
            all|*)
                _lcsh_ports
                _lcsh_base
                _lcsh_gw
                _lcsh_pipes
                _lcsh_scripts
                _lcsh_trace
                _lcsh_qol
                _lcsh_hw
                ;;
        esac
        echo -e "\n\e[1m================================================================================\e[0m\n"
    } | _nspage
    unset -f _lcsh_ports _lcsh_base _lcsh_gw _lcsh_pipes _lcsh_scripts _lcsh_trace _lcsh_qol _lcsh_hw
}
