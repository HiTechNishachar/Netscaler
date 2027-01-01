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
            echo "Displays the NetScaler Analysis Toolkit reference guide with workflows,"
            echo "WinSCP output layout, flags, and examples. Auto-pages if >500 lines."
            echo ""
            echo "Topics:"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage"          "Complete guide (all 7 sections)"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage workflow" "1-cmd nsgo pipeline, 5-step workflow & WinSCP/AI layout"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage triage"   "nsgo, nsunpack, nsdeep, nsmerge, nsnode, nstriage, nsfp & rec"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage adc"      "ADC / BLX / MPX topology, config, LAS, SSL, GW & HA"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage mps"      "Console (ADM), Agent, SDX, Telemetry, CVE & nsmatch"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage logs"     "Raw log hunters, time slicers & multi-folder newnslog"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage pcap"     "PCAP/TLS, nsreset (IPv6), nsperf, nsredact & shell tools"
            printf "  \e[1;32m%-18s\e[0m %s\n" "nsusage admin"    "Toolkit admin: nscheck, nsupdate, nsreload, nsaccess & nsclean"
            echo ""
            echo "Tips: Every command supports '<cmd> -h'. For live on-box 14.1 cmds, run 'lcsh'."
            return 0
            ;;
    esac

    local _HR="--------------------------------------------------------------------------------"

    _nsu_sec() {
        printf "\n\e[1;36m%s\e[0m\n\e[90m%s\e[0m\n" "$1" "$_HR"
    }
    _nsu_cmd() {
        local sig="$1"; shift
        printf "  \e[1;32m%s\e[0m\n" "$sig"
        local line
        for line in "$@"; do
            printf "      %s\n" "$line"
        done
    }
    _nsu_d() {
        printf "      %s\n" "$1"
    }
    _nsu_row() {
        printf "  %-26s : %s\n" "$1" "$2"
    }
    _nsu_arr() {
        printf "  %-32s -> %s\n" "$1" "$2"
    }

    _nsu_workflow() {
        printf "\n\e[1;33m[1. RECOMMENDED CASE WORKFLOW (START HERE)]\e[0m\n\e[90m%s\e[0m\n" "$_HR"
        echo "  One-Shot : Unpack latest + parallel fast triage + <=10-file AI pack in 1 command:"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsgo 101973297"   "cd + nsunpack -L + nsdeep -L -q -j 2 + nsmerge -L"
        echo ""
        echo "  Step 1 : Or step-by-step -- jump to case & unpack archives (2-layer SDX/VPX aware):"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "cs 101973297"     "cd /upload/ftp/101973297"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsunpack"         "Picker ('1-4', 'A -1', 'L'=Latest, 'N'=New) or 'nsunpack -L'"
        echo ""
        echo "  Step 2 : Generate WinSCP-ready dossiers (read-only; never modifies customer logs):"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsdeep -q"        "Fast dossier (picker badges [OLDER SNAPSHOT] & [ABBR-DUP])"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsdeep -L -q -j 2 -c" "Parallel fast dossier on latest/full nodes + consolidated/"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsdeep -t 'Dec 24 12:'" "Full dossier + targeted cross-log incident slice"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsfp"             "Standalone escalation-fingerprint scan (B1-B15 + gems)"
        echo ""
        echo "  Step 3 : Hop between deep SDX/VPX folders & record manual deep-dives:"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsnode"           "Numbered jumper (SDX-SVM, Dom0, VPXs, T=Triage, C=Consolidated)"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "rec"              "Saves commands + clean plain-text output into 06_"
        echo ""
        echo "  Step 4 : Consolidate reports into <=10 2-level TOC files for Gemini / AI:"
        printf "             \e[1;32m%-24s\e[0m -> %s\n" "nsmerge"          "2-step menu + AI Case Manifest + token badges (--slim, --redact)"
        echo ""
        echo "  Step 5 : Download ONE folder over WinSCP:  <CASE_NUM>_triage/"
        echo ""
        echo -e "  \e[1mWinSCP Output Layout\e[0m (bundle files prefixed <CASE>_<Node>_):"
        echo "    <CASE_NUM>_triage/"
        printf "      %-26s -> %s\n" "00_CASE_SUMMARY.txt"       "[Case root] Combined scorecards & HA/build digest"
        printf "      %-26s -> %s\n" "00_cross_bundle_match.txt" "[Case root] Clock/TZ, HA parity, build & log match"
        printf "      %-26s -> %s\n" "consolidated/"             "(Optional 'nsmerge' / 'nsdeep -c') <=10 TOC-indexed files:"
        printf "      %-26s    %s\n" ""                          "00_CASE_OVERVIEW.txt + 1 CONSOLIDATED file per bundle/group"
        echo ""
        echo "      <Role>-<IP>-<DateTime>[-abbr]/   (Roles: P-, S-, BLX-, SDX-, Console-, Agent-)"
        printf "        %-24s -> %s\n" "01_nstriage_report.txt"  "Phase 1 Executive Scorecard (incl. [TELEMETRY])"
        printf "        %-24s -> %s\n" "02_show_triage.txt"      "Context-aware server 'show' output (no -gz)"
        printf "        %-24s -> %s\n" "03_system_inventory.txt" "Line-numbered TOC + overview tools & full nsfp"
        printf "        %-24s -> %s\n" "04_recent_logs.txt"      "Line-numbered TOC + Smart-Dedup timeline"
        printf "        %-24s -> %s\n" "05_config_diff.txt"      "(ADC/BLX/Full Backup) Saved vs Running diff"
        printf "        %-24s -> %s\n" "06_session_rec.txt"      "Your manual 'rec' transcript (plain text)"
        printf "        %-24s -> %s\n" "07_gw_cvad_report.txt"   "(Gateway bundles) CVAD boundary proof report"
        echo ""
        echo "  Auto-Detect Order  : SDX (incl. Bigfoot depth-3 & hosted VPXs) -> Agent -> Console -> BLX -> Backups -> ADC -> ns.conf"
        echo "  Read-Only Guarantee: Customer outer archives & var/log/*.gz files are NEVER modified."
    }

    _nsu_triage() {
        _nsu_sec "[2. EXTRACTION, MASTER TRIAGE, CONSOLIDATION & NAVIGATION]"
        _nsu_cmd 'nsgo [case_num_or_dir] [-L | -a] [-f] [-j <N>] [--slim] [--redact] [--no-merge] [-t "<ts>"]'
        _nsu_d "One-command pipeline: cd /upload/ftp/<case> -> nsunpack (-L/-a) -> parallel nsdeep -> nsmerge."
        _nsu_d "Defaults to latest/full snapshots (-L), fast mode (-q), and 2 parallel workers (-j 2)."
        echo ""

        _nsu_cmd "nsunpack [-a | -L] [-f] [--keep-inner] [--no-nested] [archive ...]  (alias: nsextract)"
        _nsu_d "Collision-proof, Bigfoot-aware 2-layer extractor with picker ('1-4', 'A -1', 'L', 'N'),"
        _nsu_d "df -k disk pre-check, pv progress bar, Ctrl+C cleanup, and '../' traversal protection."
        echo ""

        _nsu_cmd 'nsdeep [-q] [-u] [-a | -L] [-j <N>] [-c] [-t "<ts>"]'
        _nsu_d "One-command dossier generator with [OLDER SNAPSHOT] & [ABBR-DUP] badges + incremental 00_ summary."
        _nsu_d "Flags: -q = fast | -u = unpack first | -L = latest/full only | -a = all | -j N = parallel workers"
        _nsu_d "       -c = auto-consolidate -> consolidated/ | -t '<ts>' = cross-log incident time slice"
        echo ""

        _nsu_cmd "nsmerge [-a | -L] [--per-bundle | --group | --single] [--slim] [--redact] [-c] [dir]"
        _nsu_d "2-step AI upload packer -> consolidated/ with 2-level exact TOC, AI Case Manifest & token badges."
        _nsu_d "Flags: --slim = omit bulky 02_show_triage.txt | --redact = stateful IP/secret pack in consolidated_redacted/"
        echo ""

        _nsu_cmd "nstriage [-q | -f]"
        _nsu_d "Phase 1 silent-killer audit tailored to ADC/BLX/MPX/SDX/Console/Agent."
        _nsu_d "Checks disk (LVM wrap + BLX /), nested MPX cores + UNO_*.txt + crash sweep,"
        _nsu_d "RAM sizing, MPX IPMI/SMART, LAS JSON + .lic, error_ns.conf, config drift,"
        _nsu_d "SSL certs, DOWN entities, single-pass messages* sweep, Guards A1/A3, C6 NTP"
        _nsu_d "blindness, B15 AppFW endpoint blocks, cached nsfp & [TELEMETRY] scorecard."
        _nsu_d "Flags: -q = Phase 1 only (~5s) | -f = + fast nsshow | (none) = + full nsshow"
        echo ""

        _nsu_cmd "nsfp [--scorecard]"
        _nsu_d "Single-pass escalation fingerprint scanner (cached in nsdeep 03_ report)."
        _nsu_d "Covers B1-B15 + gems: 0-byte .nshostuuid/KEK & certKey \"\", RST-199 storm,"
        _nsu_d "af_collector_rest_ loop, Azure mcevf swap, AWS cloud-ha PIP->ENI/SigV4,"
        _nsu_d "ISSU no-syncvlan, SDX svm.conf / 1-Mbps LAS throttle / OOS Sig A vs B,"
        _nsu_d "force_stop, port-80 deadlock, errorcode 1125, evergreen assets, LogonPoint/a,"
        _nsu_d "shell-injection, >8MB GUI backup 500, OAuth Base64, AppFW schema & blind NTP."
        _nsu_d "Flag : --scorecard = machine-readable CRIT|/WARN| lines for automation."
        echo ""

        _nsu_cmd "nsshow [-f | --noprompt]"
        _nsu_d "Context-aware wrapper around the server 'show' script -> 02_show_triage.txt."
        _nsu_d "Suppresses SyntaxWarning, auto-cd's into SDX Management_Service_*, guards"
        _nsu_d "renamed Console folders, and never runs -gz or graph flags."
        _nsu_d "Tip  : Press 's' during any slow check to skip it. Use -f for fast subset."
        echo ""

        _nsu_cmd "rec [stop | status]"
        _nsu_d "Records interactive commands & ANSI-stripped output into 06_session_rec.txt."
        _nsu_d "Disables pager while active; auto-stops on 2h idle or cd outside the bundle."
        echo ""

        _nsu_cmd "nsnode [N | R | T | C]  (alias: nsjump)  |  nsctx [-r]  |  nsroot"
        _nsu_d "nsnode : Numbered jumper across SDX-SVM, Dom0, VPXs, [R]oot, [T]riage & [C]onsolidated."
        _nsu_d "nsctx  : Shows cached root, bundle type, SDX/Console siblings & output dir."
        _nsu_d "nsroot : Jumps (cd) back to the active bundle root from deep inside logs."
    }

    _nsu_adc() {
        _nsu_sec "[3. ADC (VPX / MPX / BLX) TOPOLOGY, CONFIG, LICENSING, SSL & HA]"
        _nsu_cmd "sysinfo"
        _nsu_d "8-way dashboard: Platform, Firmware, Serial, Host ID, HA State, FIPS/HSM,"
        _nsu_d "Admin Partitions, Cluster, 3-Tier Clock/TZ + NTP, Kernel, Uptime, CPU & RAM."
        echo ""

        _nsu_cmd "nsips [-a|-A|-c <file>|-C|-p <part>] [name_or_ip | -v [q] | -s | -w <q>]"
        _nsu_d "Quote-aware IPv4/IPv6/GSLB topology from ns.conf. Traces CS -> LB/VPN ->"
        _nsu_d "Service/SG -> Backends and emits a copy-paste Wireshark filter."
        _nsu_d "Flags: -v = VIPs only | -s = SNIPs/VLANs/NetProfiles/routes | -w = filter only"
        echo ""

        _nsu_cmd "nslist [-a|-A|-c <file>|-C|-p <part>] [name | -v [q] | -s [q] | -g [q] | -d <name>]"
        _nsu_d "Lists Virtual Servers (-v), Services (-s), ServiceGroups (-g) with member"
        _nsu_d "counts, or full config, bindings, SSL & live showcmds status for <name>."
        echo ""

        _nsu_cmd "nsdiff [-q | -f | <fileOrDirA> <fileOrDirB>]"
        _nsu_d "Config comparer with Firmware Version, Timestamp & +added/-removed counts."
        _nsu_d "Modes: (none) = 2-step picker | -q = 1-line drift | -f = full diff | A B = pair"
        echo ""

        _nsu_cmd "nslic"
        _nsu_d "Licensing & LAS audit: live 'show ns license*', .laslicinfo JSON, Online JWT"
        _nsu_d "exp & las_cert.pem expiry, legacy .lic SA-Date vs Build Burn-In-Date checks,"
        _nsu_d "DaysToExpiration, LAS auto-reboot & SDX 1-Mbps throttle log warnings."
        echo ""

        _nsu_cmd "nscerts [-a|-A|-c <file>|-C|-p <part>] [name | -e | -b [name] | -t [q]]"
        _nsu_d "Quote-aware SSL audit (alias: nstls for -t). Live showcmds OR offline openssl"
        _nsu_d "on Full Backups (expiry, SHA-1, key-match). Flags: -e = expired | -b = chains"
        echo ""

        _nsu_cmd "nstls [-a|-A|-c <file>|-C|-p <part>] [filter]"
        _nsu_d "3-tier Effective TLS, Profile & Cipher matrix (Live -> Bound Profile ->"
        _nsu_d "Default Profile -> Legacy inline) with auto-sized aligned columns."
        echo ""

        _nsu_cmd "nsgw [-s] [-a|-A|-c <file>|-C|-p <part>] [filter]  (alias: nscvad)"
        _nsu_d "Gateway <-> CVAD boundary proof: VPN/SessionActions, STA UP/DOWN, certs,"
        _nsu_d "nFactor/NTP, Backend DTLS 1.2, Referer-only policy gap, OAuth state Base64,"
        _nsu_d "SAML owner mismatch, DHT drops vs Skip [143], Wireshark & handoff (-s -> 07_)."
        echo ""

        _nsu_cmd "nsaudit [-a|-A|-c <file>|-C|-p <part>] [--upgrade|--bindings|--aaa|--backup] [file]"
        _nsu_d "Static ns.conf, L2 & Backup auditor: active vs bypassed/orphaned classic & SAML"
        _nsu_d "reachability, mode-scoped summaries, legacy .lic, af_collector_rest_ loops, empty"
        _nsu_d "certKey \"\"/KEK, reuse killers, DTLS HVR, NSVLAN-scoped CTX214033, Admin 2FA & ZebOS."
        echo ""

        _nsu_cmd "nsgslb [-a|-A|-c <file>|-C|-p <part>] [filter]"
        _nsu_d "GSLB sites/vServers/services, site-IP -mgmtAccess, source-IP whitelist"
        _nsu_d "datasets, nsgslbautosync errors & live showcmds MEP/syncStatus audit."
        echo ""

        _nsu_cmd "nsha"
        _nsu_d "HA node state, syncFailures, CTX214822 SSH key-auth vs password-auth posture,"
        _nsu_d "and failover cause discriminator (link drop vs pegged-PE, ISSU, 1-Mbps, Azure)."
        echo ""

        _nsu_cmd "nssec"
        _nsu_d "7-part threat hunt: whitelisted procs & NOTROBIN UDP:18634 (no zombies),"
        _nsu_d "LogonPoint/a & webshells, cron/SSH persistence, local admins/weak TLS,"
        _nsu_d "auth logins, shell-injection/Bleed/WAF, bash/sh history, INDEX: & signedexe."
    }

    _nsu_mps() {
        _nsu_sec "[4. CONSOLE (ADM), AGENT, SDX, TELEMETRY, CVE & CROSS-BUNDLE]"
        _nsu_cmd "mpshealth"
        _nsu_d "Console/Agent/SDX health: /var usage, Top 15 hogs (disk_usage.txt), top-b.out,"
        _nsu_d "daemons, ha_info.csv, system_health/*, cores, disabled asset delivery JSON."
        _nsu_d "SDX adds xen.csv, IPMI/SEL, SR-IOV VFs, Dom0 RAID/df/QAT & svm.conf check."
        echo ""

        _nsu_cmd "mpsagent [filter]"
        _nsu_d "Agent deep-dive: DNS/NTP/time-sync, Cloud tunnel & proxy (407/502/503, mTLS),"
        _nsu_d "mps_cloudagent.log*, self-healing/diag/upgrade & var/sdc/log/sdc.log* errors."
        echo ""

        _nsu_cmd "mpstelem [--meta] [filter]"
        _nsu_d "Telemetry & CallHome pipeline: version, token, log size, last upload success"
        _nsu_d "vs proxy/TLS errors (nstelemetry/tlmy/lstream/nsulfd + ADC callhome.log)."
        echo ""

        _nsu_cmd "mpsdb [filter]"
        _nsu_d "PostgreSQL/PGXL/Redis audit: mpsdb/pg_catalog counts, db_distribution_mini,"
        _nsu_d "DbCorruptionCheck.log, postgresql-*.log*, pgxl_node_client*, purge & Redis."
        echo ""

        _nsu_cmd "mpslic [filter]"
        _nsu_d "Console/SDX licensing: las_license_*.csv (human token_exp), lmstat.out,"
        _nsu_d "cc_on_prem_las, ProdlicSDK*, 1-Mbps LAS throttle, port-80 deadlock & 1125."
        echo ""

        _nsu_cmd "mpsinv [--meta] [filter]"
        _nsu_d "Inventory/NITRO polling (401/403/TLS/timeout), mps_event/mps_service, AppFlow"
        _nsu_d "drops, .provisioning/.stylebooks, OOS Sig A vs B (127.0.0.1:5555) & force_stop."
        echo ""

        _nsu_cmd "mpscve [CVE_ID | ADC_IP]"
        _nsu_d "CVE checker: safe 'show --adm cve', cve_*.log* & MPS logs, cross-checking"
        _nsu_d "ns.csv + last sync + telemetry to spot stale-inventory false positives."
        echo ""

        _nsu_cmd "mpslg <pattern>"
        _nsu_d "Unified read-only zgrep across var/mps/log, var/sdc/log, var/ulflog,"
        _nsu_d "linked .provisioning/.stylebooks logs, and SDX Dom0 var/log."
        echo ""

        _nsu_cmd "nsmatch [IP_or_CVE] [-s]"
        _nsu_d "Cross-bundle correlator (auto-detects ADC+Console, HA pair, or snapshots):"
        _nsu_d "  1) Clock/TZ alignment table & HA normalized config parity + RPC -secure"
        _nsu_d "  2) ADC actual build vs Console polled build (ns.csv / managed_device.csv)"
        _nsu_d "  3) Two-way nitro.log/admautoreg.log <-> Console/Agent log correlation"
        _nsu_d "Flag: -s saves <CASE_NUM>_00_cross_bundle_match.txt."
    }

    _nsu_logs() {
        _nsu_sec "[5. RAW LOG HUNTERS & TELEMETRY (UNFILTERED, AUTO-PAGES >500 LINES)]"
        echo "  Note: Standalone hunters below return 100% raw lines (unlike nsdeep Smart Dedup)."
        echo ""
        _nsu_row "nslg [pattern]"        "Step var/log/ns.log* newest-first, or zgrep all"
        _nsu_row "nscfg [pattern]"       "Step nsconfig/ns.conf* backups, or grep all"
        _nsu_row "nstime <pattern>"      "Search ns.log*, messages*, notice.log* & nitro.log*"
        _nsu_row "nswaf [filter]"        "Raw APPFW_* & BOT_* events (ns.log*)"
        _nsu_row "nsauth [filter]"       "Raw AAA, SAML, LDAP, OAuth/OIDC, LOGIN & EPA (ns.log*)"
        _nsu_row "nsvpn [filter]"        "Raw SSLVPN, STA, ICA & vpndebug.log* events"
        _nsu_row "nsnotice [filter]"     "Raw monitor UP/DOWN flaps (notice.log* + nsumond.log)"
        _nsu_row "nshttp [filter]"       "Raw HTTP 5xx (httperror.log* + httperror-vpn.log*)"
        _nsu_row "nsapi [filter]"        "Raw NITRO logins & JSON errorcode/ERROR (nitro.log*)"
        _nsu_row "nsboot"                "Boot/rollback timeline, fsck.log, NMI & Pitboss"
        _nsu_row "nscrashes"             "Cores, UNO_*.txt, nsaaad hang/crash, DIMM, fstat, BBU"
        _nsu_row "nsoffline"             "Pre-extracted newnslog events (offline_analysis/)"
        _nsu_row "nsps [pattern]"        "View/grep ps-aluxHwr.out / ps-aluxwr.out / ps-aux.out"
        _nsu_row "nsroute [pattern]"     "View/grep netstat-rn.out (or SDX Dom0 ip-route.out)"
        _nsu_row "allnewnslog [mode] [T]" "Loop newnslog* with nsconmsg -d <mode> [-T sec]"
    }

    _nsu_pcap() {
        _nsu_sec "[6. PCAP / TLS, RESET CODES, PERF & SHELL UTILITIES]"
        echo -e "  \e[1mPCAP & TLS Decryption:\e[0m"
        _nsu_arr "pcap-inject <keys> <in> [out]" "Embed TLS secrets into .pcapng for Wireshark"
        _nsu_arr "pcap-sni <file>"                "Extract TLS SNI hostnames (CSV via tshark)"
        _nsu_arr "pcap-http <file>"               "Extract HTTP requests (CSV via tshark)"
        _nsu_arr "pcap-conv / pcap-endp <file>"   "TCP conversation & IP endpoint stats (tshark)"
        _nsu_arr "pcapinfo / pcapmerge / pcap-ssl" "capinfos / mergecap -w / editcap TLS aliases"
        echo ""
        echo -e "  \e[1mDiagnostics & Helpers:\e[0m"
        _nsu_row "nsreset <code|-l|-p cap>" "Decode NetScaler RST codes (IPv4/IPv6, sorted PCAP)"
        _nsu_row "nsperf [flt | --grafana]" "Offline .ppe.0 newnslog perf/drops & ns 2ts helper"
        _nsu_row "nsredact <in> <out>"      "Read-only IP/secret sanitizer (-passcrypt/JWT/KCD)"
        _nsu_row "nsgo [case] [-L|--slim]"  "1-cmd pipeline: cs + nsunpack + parallel nsdeep + nsmerge"
        _nsu_row "nsunpack [-a|-L|-f]"      "2-layer SDX/ADC picker & extractor (alias: nsextract)"
        _nsu_row "nsmerge [-L|--slim|--redact]" "2-step <=10-file 2-level TOC AI packer + batch redactor"
        _nsu_row "nsnode [N|R|T|C]"         "Quick node jumper (SDX-SVM, Dom0, VPXs, Triage, Consolidated)"
        _nsu_row "lcsh [topic]"             "Live NetScaler 14.1 cheat sheet (run 'lcsh -h')"
        echo ""
        echo -e "  \e[1mShell Utilities:\e[0m"
        _nsu_row "cs <case_num>"            "cd /upload/ftp/<case_num>"
        _nsu_row "ll / lr / llr"            "Directory listings & tree views (also '..' / '...')"
        _nsu_row "ff <name>  |  ft <text>"  "Recursive filename search | Binary-safe text search"
        _nsu_row "json <file> | alert"      "Colorized JSON viewer (jq) | Bell + [DONE]/[FAIL]"
    }

    _nsu_admin() {
        _nsu_sec "[7. TOOLKIT ADMIN, UPDATES, ACCESS CONTROL & HOUSEKEEPING]"
        _nsu_cmd "nscheck"
        _nsu_d "Validates bash -n syntax, zero CRLF, zero broken '\\' lines, and FreeBSD"
        _nsu_d "mktemp templates across load_toolkit.sh and all [0-9][0-9]_*.sh modules."
        echo ""

        _nsu_cmd "nsreload [-q]  (alias: csh)"
        _nsu_d "Reloads all toolkit modules from \$_NS_TOOLKIT_DIR in the current shell."
        _nsu_d "Flag : -q / --quiet suppresses the startup banner."
        echo ""

        _nsu_cmd "nsupdate [-b <branch>] [--with-bashrc]  (Owner-only)"
        _nsu_d "Pulls latest toolkit from GitHub, validates syntax/LF/mktemp + anti-lockout"
        _nsu_d "BEFORE replacing live files, preserves .access_allow/.owners/.usage_logs/,"
        _nsu_d "enforces safe permissions (go-w,a+rX + 1733), prunes old backups & reloads."
        echo ""

        _nsu_cmd "nsaccess <subcommand>  (alias: allow <user> [dur] | Owner-only)"
        _nsu_d "Default-restricted allowlist & 100 KB rotating usage audit log manager:"
        _nsu_d "  allow <user> [perm|24h|72h|7d|<N>h|<N>m]  Authorize colleague"
        _nsu_d "  rm <user>                                 Revoke immediately (live shells)"
        _nsu_d "  open [hours]  |  close                    Temp open window (default 24h)"
        _nsu_d "  status                                    Show mode, allowlist & last 5 runs"
        _nsu_d "  log [user|-n N|--denied|--all|--clear]    View or clear usage logs"
        echo ""

        _nsu_cmd "nsclean [-f|--force] [--prune-logs]  (Owner-only; DRY-RUN by default)"
        _nsu_d "Safely cleans stale toolkit artifacts ONLY (never touches customer cases!):"
        _nsu_d "  - Old ~/.bashrc.bak.* (keeps 2 newest) & stale ~/ns_dryrun_report*.txt"
        _nsu_d "  - Orphaned /tmp/ns_* >24h old (FreeBSD -mmin +1440 safe)"
        _nsu_d "  - Leftover *.bak/*.orig/*.tmp in \$_NS_TOOLKIT_DIR & rotated logs (.log.4+)"
        _nsu_d "  - --prune-logs also removes rotated usage logs older than 30 days."
        echo ""

        _nsu_cmd "Self-Test Harness (FreeBSD / Linux):"
        _nsu_d "timeout 180 bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt </dev/null >/dev/null 2>&1"
        _nsu_d "grep -nE '^\[(FAIL|SKIP)\]|DRY-RUN SUMMARY' ~/ns_dryrun_report.txt"
    }

    {
        echo -e "\n\e[1;36m================================================================================\e[0m"
        echo -e "\e[1m  NETSCALER ANALYSIS TOOLKIT v${_NS_TOOLKIT_VERSION:-3.6} -- COMMAND REFERENCE\e[0m"
        echo -e "\e[90m  Maintained by: Brahma Datt  |  Run '<command> -h' for full options\e[0m"
        echo -e "\e[1;36m================================================================================\e[0m"

        case "$topic" in
            workflow|start|flow)    _nsu_workflow ;;
            triage|deep|rec|unpack|merge|go|node|jump) _nsu_triage ;;
            adc|blx|ssl|lic|diff)   _nsu_adc ;;
            mps|adm|sdx|agent|cve)  _nsu_mps ;;
            logs|log|hunt)          _nsu_logs ;;
            pcap|util|utils)        _nsu_pcap ;;
            admin|owner|maint|update|access|clean) _nsu_admin ;;
            all|*)
                _nsu_workflow
                _nsu_triage
                _nsu_adc
                _nsu_mps
                _nsu_logs
                _nsu_pcap
                _nsu_admin
                ;;
        esac
        echo -e "\n\e[1;36m================================================================================\e[0m\n"
    } | _nspage
    unset -f _nsu_sec _nsu_cmd _nsu_d _nsu_row _nsu_arr _nsu_workflow _nsu_triage _nsu_adc _nsu_mps _nsu_logs _nsu_pcap _nsu_admin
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
            echo "Copy-paste reference of verified NetScaler 14.1 LIVE ON-BOX commands for"
            echo "customer bridge calls (ports, CLI validators, /tmp/*.debug pipes, scripts, HW)."
            echo ""
            echo "Topics:"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh"         "Full Live 14.1 Cheat Sheet (all 8 sections)"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh ports"   "Required ports matrix & live port-block tests"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh base"    "System, HA, NTP, LAS licensing & CLI validators"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh gw"      "Live Gateway <-> CVAD, ICA/EDT, StoreFront & Auth"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh pipes"   "All 5 /tmp/*.debug named pipes (incl. CTX223494)"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh scripts" "Built-in /netscaler/ & /var/mastools/ scripts"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh trace"   "nsconmsg, nstcpdump.sh & linked SSLKEYLOG tracing"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh qol"     "QoL one-liners (config grep, sessions, drill, logs)"
            printf "  \e[1;32m%-16s\e[0m %s\n" "lcsh hw"      "Cloud VPX vs MPX HW, Mellanox, BLX, SDX & Console"
            return 0
            ;;
    esac

    local _HR="--------------------------------------------------------------------------------"

    _lcsh_sec() {
        printf "\n\e[1;36m%s\e[0m\n\e[90m%s\e[0m\n" "$1" "$_HR"
    }
    _lcsh_cmd() {
        printf "  \e[1;32m%s\e[0m\n      -> %s\n" "$1" "$2"
        [ -n "${3:-}" ] && printf "         %s\n" "$3"
    }
    _lcsh_kv() {
        printf "  %-16s : %s\n" "$1" "$2"
    }

    _lcsh_ports() {
        _lcsh_sec "[1. REQUIRED PORTS MATRIX & LIVE PORT-BLOCK / FIREWALL TESTS]"
        echo -e "  \e[1mCore NetScaler Port Matrix:\e[0m"
        _lcsh_kv "HA (Pair)"      "UDP 3003 (HB) | TCP 3010 / 3008 SSL (sync/prop) | TCP 22 (files)"
        _lcsh_kv "GSLB & MEP"     "UDP/TCP 53 (DNS) | TCP 3011 / 3009 SSL (MEP) | TCP 3008 & 22 (sync)"
        _lcsh_kv "Gateway / CVAD" "TCP 443 (Client<->GW) | TCP 80/443 (SNIP<->SF & STA ctxsta.dll)"
        _lcsh_kv ""               "TCP 1494 (ICA) | TCP 2598 (CGP/SR) | UDP 443 (EDT/DTLS)"
        _lcsh_kv "Auth / AD"      "TCP 389 (LDAP) | TCP 636 (LDAPS) | UDP/TCP 88 (Krb) | TCP 464"
        _lcsh_kv ""               "UDP 1812/1813 (RADIUS) | TCP 49 (TACACS+)"
        _lcsh_kv "Mgmt / Infra"   "TCP 22 (SSH) | TCP 80/443 (GUI/NITRO) | UDP 123 (NTP)"
        _lcsh_kv ""               "UDP 514 / TCP 6514 (Syslog) | UDP 161/162 (SNMP) | UDP 4739"
        _lcsh_kv ""               "TCP 443 (LAS/Cloud/CallHome) | TCP 27000 (FlexLM)"
        _lcsh_kv "Console / ADM"  "TCP 443 (Agent<->Cloud/NITRO) | TCP 5563 (Logstream) | UDP 4739"
        _lcsh_kv "Cluster"        "UDP 3003 (HB) | TCP 3011/3009 (backplane) | UDP 4789 (L3 VXLAN)"
        echo ""
        echo -e "  \e[1mLive Port-Block Tests\e[0m \e[90m('nc'/'netcat' is NOT installed on NS 14.1):\e[0m"
        _lcsh_cmd "curl -v --connect-timeout 3 --interface <SNIP> telnet://<IP>:<PORT>" "Test ANY TCP port from a specific SNIP"
        _lcsh_cmd "telnet <IP> <PORT>" "Quick TCP connect test from NSIP"
        _lcsh_cmd "curl -vk --interface <SNIP> https://<IP>:<PORT>" "Test backend HTTPS / SNI / cert from SNIP"
        _lcsh_cmd "openssl s_client -connect <IP>:<PORT> -servername <FQDN> -showcerts" "Full backend TLS handshake & cert chain"
        _lcsh_cmd "ping -S <SNIP> -D -s 1472 <IP>" "SNIP routing + Path MTU / DF blackhole test (crucial for EDT)"
        _lcsh_cmd "traceroute -s <SNIP> <IP>" "L3 hop-by-hop path from SNIP"
        _lcsh_cmd "nstcpdump.sh -i <iface> host <IP> and port <PORT>" "Live dataplane sniffer (proves SYN w/ 0 SYN-ACK or RST)"
        echo ""
        echo -e "  \e[1mCheck If NetScaler Itself Is Blocking:\e[0m"
        _lcsh_cmd "show ns acl | show ns acl6 | show ns simpleacl | stat ns acl" "Check DENY ACL rules & live hit counters"
        _lcsh_cmd "show ns pbr | stat ns pbr" "Check Policy-Based Routing overrides/drops"
        _lcsh_cmd "show ns ip <NSIP_or_SNIP>" "Verify -mgmtAccess / -gui / -ssh / -dynamicRouting flags"
        _lcsh_cmd "nsconmsg -K /var/nslog/newnslog -d stats | grep -iE 'acl|deny|drop|rst|unreach'" "Check dataplane ACL/drop/reset counters"
    }

    _lcsh_base() {
        _lcsh_sec "[2. SYSTEM, HA, NTP, LAS LICENSING & BUILT-IN VALIDATORS (CLI)]"
        _lcsh_cmd "show version | show hardware | stat system -detail" "Build, platform, CPU/RAM & hardware health"
        _lcsh_cmd "show ha node | show ha syncFailures" "Primary/Secondary state, propagation & exact sync-failure cmd"
        _lcsh_cmd "diff ns config" "Unsaved running config drift check before reboot/upgrade"
        _lcsh_cmd "show ntp status | show ntp server" "NTP offset (clock skew breaks SAML, Kerberos & LAS JWT)"
        _lcsh_cmd "show ns license | show ns laslicense" "Active edition, limits & LAS license entitlement"
        _lcsh_cmd "show ns licenseparameters | show ns licenseactivationdata" "Pooled/LAS grace period & activation state"
        _lcsh_cmd "show ns licenseservers" "Reachability to Console/ADM or LAS endpoints"
        _lcsh_cmd "show ns partition | switch ns partition <name>" "Inspect or switch Admin Partitions"
        _lcsh_cmd "check system hwerror | show raid" "Built-in hardware & disk RAID health validators (MPX)"
        _lcsh_cmd "show gslb site | show gslb syncStatus" "GSLB remote site MEP state & auto-sync status"
    }

    _lcsh_gw() {
        _lcsh_sec "[3. LIVE GATEWAY <-> CVAD, ICA/EDT & AUTH INSPECTION (CLI & SHELL)]"
        _lcsh_cmd "check vpn vserver <gw_vs>" "Built-in NetScaler 14.1 Gateway config/binding validator"
        _lcsh_cmd "show vpn vserver <gw_vs>" "Verify every bound STA shows State: UP & matches StoreFront"
        _lcsh_cmd "show vpn sessionAction <sa> | show vpn sfconfig" "Verify storefrontUrl, ssoDomain, SSO=ON, ICAProxy=ON"
        _lcsh_cmd "show vpn storeinfo" "Verify Gateway-to-StoreFront store discovery"
        _lcsh_cmd "show vpn icaConnection | show vpn icaDtlsConnection" "Live active HDX TCP & EDT/DTLS user sessions"
        _lcsh_cmd "show vpn session | show aaa session" "Active Gateway & AAA/TM user sessions"
        _lcsh_cmd "check aaa kcdAccount <name>" "Built-in Kerberos KCD account validator"
        _lcsh_cmd "tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log | grep -iE 'LOGIN|SSO|STA|ICA|SSL_VPN'" "Live multi-log Gateway launch stream"
        _lcsh_cmd "cat /var/log/portaltheme.log" "RfWebUI / Gateway portal theme load errors"
    }

    _lcsh_pipes() {
        _lcsh_sec "[4. LIVE NAMED DEBUG PIPES IN /tmp/ (ZERO DISK OVERHEAD -- SHELL)]"
        _lcsh_cmd "cat /tmp/aaad.debug" "Live LDAP / RADIUS / SAML / TACACS / nFactor auth trace"
        _lcsh_cmd "cat /tmp/nskrb.debug" "Live Kerberos KCD/SSO debug (CTX223494: post-11.1 KCD caches in" "PE RAM after 1st logon; also check ns.log & 'nsconmsg -d stats | grep kcd')"
        _lcsh_cmd "cat /tmp/iked.debug" "Live IPsec / CloudBridge IKE tunnel negotiation debug"
        _lcsh_cmd "cat /tmp/auditlog.debug" "Live external syslog / auditlog delivery debug"
        _lcsh_cmd "cat /tmp/pitboss.debug" "Live daemon watchdog / crash-restart debug (nsppe/nsconfigd/nsaaad)"
    }

    _lcsh_scripts() {
        _lcsh_sec "[5. BUILT-IN LIVE NETSCALER 14.1 SCRIPTS (/netscaler/ & /var/mastools/)]"
        _lcsh_cmd "/netscaler/kerberos_check.sh" "Built-in Kerberos KCD & keytab validator"
        _lcsh_cmd "/netscaler/connectivity_test.py" "Outbound connectivity test (LAS / Cloud / CallHome / Proxy)"
        _lcsh_cmd "/netscaler/certificate_check.py" "Built-in SSL cert/key & digest verification tool"
        _lcsh_cmd "/netscaler/nspepi -c /nsconfig/ns.conf" "Classic-policy pre-upgrade checker (also: /netscaler/check_invalid_config)"
        _lcsh_cmd "/netscaler/nsconfigaudit" "Built-in NetScaler config audit tool"
        _lcsh_cmd "/netscaler/monitors/nsumon-debug.pl <script>" "Debug custom Perl monitors (nssf.pl, nsldap.pl, nswi.pl) live"
        _lcsh_cmd "/netscaler/nsdiskspace.sh | /netscaler/ns_cleanup.sh" "Disk space breakdown & safe cleanup when /var nears 100%"
        _lcsh_cmd "/netscaler/sslstats | /netscaler/icstats" "Live SSL & Integrated Caching shell counters"
        _lcsh_cmd "/var/mastools/scripts/mastools_diag" "Built-in Console Agent diagnostics (logs: /var/mastools/logs/)"
        _lcsh_cmd "/var/mastools/telemetry/forwarder/onprem_tlmy_diagnostics.py" "Built-in Telemetry forwarder diagnostics"
        echo ""
        echo -e "  \e[1;31m[!] SAFETY (CTX209146):\e[0m \e[33mNEVER run deprecated /netscaler/ns_hw_err.bash on a FIPS\e[0m"
        echo -e "      \e[33mappliance (can hang/crash). Use 'stat system -detail' instead.\e[0m"
    }

    _lcsh_trace() {
        _lcsh_sec "[6. LIVE TELEMETRY (nsconmsg), nstcpdump.sh & LINKED SSLKEYLOG TRACING]"
        _lcsh_cmd "nsconmsg -d event" "Live HA transitions, link flaps & entity UP/DOWN events"
        _lcsh_cmd "nsconmsg -d consmsg" "Live kernel/PE console warnings, memory & hardware faults"
        _lcsh_cmd "nsconmsg -K /var/nslog/newnslog -s totaled -d statns | grep -iE 'err|drop|fail|limit'" "Cumulative error/drop/limit counters"
        _lcsh_cmd "nsconmsg -K /var/nslog/newnslog -s ConLb=<IP> -d oldconmsg" "Exact probe reason why backend <IP> went DOWN"
        _lcsh_cmd "nstcpdump.sh -i <iface> host <IP>" "Live dataplane sniffer (sees VIP/SNIP; tcpdump sees NSIP only)"
        echo ""
        echo -e "  \e[1mCLI Trace (Client <-> VIP + SNIP <-> Backend linked in ONE capture):\e[0m"
        echo -e "    \e[1;32mset ns param -sslkey ALL\e[0m"
        echo -e "    \e[1;32mstart nstrace -size 0 -mode SSLKEYLOG -link ENABLED -filter \"CONNECTION.IP.EQ(<Client_IP>)\"\e[0m"
        echo "    (Reproduce -> stop nstrace | Shell: cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log)"
    }

    _lcsh_qol() {
        _lcsh_sec "[7. QUALITY-OF-LIFE LIVE ONE-LINERS (CONFIG, FLOWS, DNS 'drill' & LOGS)]"
        echo -e "  \e[1mCLI Speed Tricks:\e[0m"
        _lcsh_cmd "show ns runningConfig | grep -i <keyword>" "Instant live config search without leaving CLI"
        _lcsh_cmd 'show ns connectiontable "CONNECTION.IP.EQ(<IP>)" -detail full' "Active flows, SNIP NAT translation, TCP state & idle time"
        _lcsh_cmd "stat lb vserver <vs> | stat service <svc> | stat interface" "Live hit counts, surge queue, errors & NIC drops"
        _lcsh_cmd "show ns mode | show ns feature | show ns timeout | show ssl parameter" "Instant global mode/timeout/SSL posture check"
        _lcsh_cmd "show ssl certKey | grep -iE 'Name:|Status:|Days to'" "Fast CLI overview of all cert expirations"
        _lcsh_cmd "save ns config" "Save config cleanly after any change"
        echo ""
        echo -e "  \e[1mFreeBSD Shell QoL & Diagnostic Files:\e[0m"
        _lcsh_cmd "drill <fqdn> @<dns_ip>" "Native DNS lookup ('dig'/'nslookup' NOT installed on 14.1)"
        _lcsh_cmd "nsmap -d -t" "Interface-to-NIC mapping & dataplane link table"
        _lcsh_cmd "sockstat -4 -6 -l | lsof -i | monit summary" "Listening sockets, active conns & daemon supervisor"
        _lcsh_cmd "tail -n 50 /var/log/bash.log /var/log/sh.log" "Audit trail of FreeBSD shell commands run on box"
        _lcsh_cmd "cat /var/nslog/signedexe.log" "Veriexec / signed executable integrity alerts"
        _lcsh_cmd "cat /var/nslog/nsumond/nsumond.log" "Custom user-monitor (nssf.pl/nsldap.pl) probe failures"
        _lcsh_cmd "cat /var/netscaler/gslb/error /var/netscaler/gslb_sync/status" "Live GSLB auto-sync errors & status"
        _lcsh_cmd "cat /var/nsinstall/ns-installer.log /var/nsinstall/certkey_digestcheck_details.txt" "Live upgrade & cert-digest checks"
        _lcsh_cmd "cat /var/mastools/license/license_status.conf /var/mastools/telemetry/status/collection_status" "Built-in Agent license & telemetry status"
    }

    _lcsh_hw() {
        _lcsh_sec "[8. PLATFORM-SPECIFIC LIVE CHECKS (CLOUD VPX / MPX / BLX / SDX / CONSOLE)]"
        _lcsh_kv "OS Base"   "df -akin | top -b -n 1 | vmstat 1 5 | netstat -rn | ls -lah /var/core /var/crash"
        _lcsh_kv "Cloud VPX" "/etc/nsazureagent_ctl | /etc/gcpaccountsd_ctl | /etc/nscloudhaagent_ctl | xenstore-ls"
        _lcsh_kv "MPX Only"  "ipmitool sensor list | ipmicfg | smartctl -a /dev/ada0 | MegaCli64 -LDInfo -Lall -aALL"
        _lcsh_kv "MPX NICs"  "mstlink -d <dev> | mstmget_temp -d <dev> | mstflint -d <dev> q"
        _lcsh_kv "SDX Dom0"  "cat /proc/mdstat | xl list | xl dmesg | df -alT"
        _lcsh_kv "Console"   "ps auxw | grep -iE 'mas_|postgres|redis|nstelemetry|lstream'"
    }

    {
        echo -e "\n\e[1;36m================================================================================\e[0m"
        echo -e "\e[1m  LIVE NETSCALER 14.1 TROUBLESHOOTING CHEAT SHEET (ON-BOX CLI & SHELL)\e[0m"
        echo -e "\e[90m  Jump directly: lcsh ports | base | gw | pipes | scripts | trace | qol | hw\e[0m"
        echo -e "\e[1;36m================================================================================\e[0m"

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
        echo -e "\n\e[1;36m================================================================================\e[0m\n"
    } | _nspage
    unset -f _lcsh_sec _lcsh_cmd _lcsh_kv _lcsh_ports _lcsh_base _lcsh_gw _lcsh_pipes _lcsh_scripts _lcsh_trace _lcsh_qol _lcsh_hw
}
