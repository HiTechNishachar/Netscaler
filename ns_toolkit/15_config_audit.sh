# ====================================================================
# 15_config_audit.sh - STATIC NS.CONF, L2 & BACKUP AUDITOR (nsaudit)
# ====================================================================
# Install as: ~/.ns_toolkit/15_config_audit.sh
# Requires  : 00_core.sh & 10_adc_tools.sh loaded first

nsaudit() {
    local MODE="all"
    local PART=""
    local EXPLICIT_CONF=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsaudit [-a|-A|-c <file>|-C|-p <partition>] [options] [path/to/ns.conf]"
                echo ""
                echo "What it does:"
                echo "  Deep static configuration, L2/network, VPX/SDX provisioning & Backup auditor."
                echo "  Works on ADC/BLX bundles, Full/Basic Backups, and standalone ns.conf files."
                echo ""
                echo "What it checks:"
                echo "  1. Upgrade Readiness, Classic Policy & Config-Loop Blockers (--upgrade)"
                echo "     - Classic policies (active/bound vs bypassed/orphaned), deprecated cmds, .lic, weak TLS"
                echo "     - Analytics-profile af_collector_rest_ loop (>20 dupes / -transport rest)"
                echo "     - EISN (-enhancedISNgeneration) vulnerable-build & post-upgrade revert checks"
                echo "  2. Bindings, Reuse Killers, SSL/TLS, HTTP/2 & Redirect Traps (--bindings)"
                echo "     - Unbound/SNI-only SSL vServers, missing cert files, empty LBs, broken CS targets"
                echo "     - Connection-reuse killers: -usip YES + -sp ON (CTX121974), exclusiveQuotaMaxClient 0"
                echo "     - SSL_TCP + -cip ENABLED, Mandatory clientAuth missing -CA, SSL_BRIDGE + secure monitor"
                echo "     - Redirect-only HTTP LBs lacking -dropInvalidRequests ENABLED, HTTP/2 Extended CONNECT"
                echo "     - Targeted Content-Disposition case-sensitivity check (SET_TEXT_MODE(IGNORECASE))"
                echo "  3. Gateway, AAA, nFactor, DTLS & Admin 2FA Audit (--aaa)"
                echo "     - Plaintext LDAP, SAML signing/relaystateRule, missing STA/LoginSchema, nFactor dead-ends"
                echo "     - securePrivateAccess ENABLED, Backend DTLS 1.2 DISABLED, DTLS HVR off (CTX289674)"
                echo "     - Admin RADIUS 2FA: bind system global missing -nextFactor or non-RBA_REQ policylabel"
                echo "  4. Routing, L2/Network, Customizations, VPX/SDX & Backup Audit (--backup | --network)"
                echo "     - USIP without PBR, HA STAY states, secondary -timeseriesovernsip SNIP conflict"
                echo "     - Custom audit messageaction missing -userDefinedAuditlog YES & custom SNMP traps"
                echo "     - CTX214033 L2/VLAN (>1 UP intf, unbonded uplinks, missing subnet), Active+Disabled VIPs,"
                echo "       critical interfaces missing ARP, and LACP key mismatch (from showcmds.txt)"
                echo "     - Startup/cron/-UITHEME CUSTOM customizations, VPX Cpuyield/vmxnet3/nsvpxparam.yaml,"
                echo "       redacted SDX xenstore_info.out, ZebOS.conf, KEK & restore keys"
                echo ""
                echo "Options:"
                echo "  -a, --all-configs      Run audit across ALL configs found in bundle/backup."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Audit a specific ns.conf / archived config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in bundle."
                echo "  -p <partition>         Audit nsconfig/partitions/<partition>/ns.conf"
                echo "  --upgrade              Show only Upgrade Readiness & Config-Loop Blockers"
                echo "  --bindings             Show only Bindings, Reuse Killers & SSL/HTTP/2 Traps"
                echo "  --aaa                  Show only Gateway / AAA / DTLS / Admin 2FA Audit"
                echo "  --backup | --network   Show only Routing, L2/Network, Customizations & Provisioning"
                echo "  --scorecard            Machine-readable CRIT|/WARN| lines (used by nstriage)"
                return 0
                ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           EXPLICIT_CONF="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            --upgrade)             MODE="upgrade";   PASS_ARGS+=("--upgrade");   shift ;;
            --bindings)            MODE="bindings";  PASS_ARGS+=("--bindings");  shift ;;
            --aaa)                 MODE="aaa";       PASS_ARGS+=("--aaa");       shift ;;
            --backup|--network)    MODE="backup";    PASS_ARGS+=("--backup");    shift ;;
            --scorecard)           MODE="scorecard"; PASS_ARGS+=("--scorecard"); shift ;;
            *)                     EXPLICIT_CONF="$1"; shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nsaudit "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local CONF="" BROOT="" BTYPE="" SHOWCMDS=""
    if [ -n "$EXPLICIT_CONF" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsaudit" || return 1; fi
        if [ -f "$EXPLICIT_CONF" ] && [ -r "$EXPLICIT_CONF" ]; then
            CONF="$EXPLICIT_CONF"
            BROOT=$(dirname "$EXPLICIT_CONF")
            BTYPE="NSCONF"
        elif [ -d "$EXPLICIT_CONF" ] && [ -r "$EXPLICIT_CONF/nsconfig/ns.conf" ]; then
            CONF="$EXPLICIT_CONF/nsconfig/ns.conf"
            BROOT="$EXPLICIT_CONF"
            BTYPE=$(_ns_detect_type "$EXPLICIT_CONF")
            SHOWCMDS=$(find "$EXPLICIT_CONF" -maxdepth 3 -type f \( -name "showcmds.txt" -o -name "nsout" \) 2>/dev/null | head -n 1)
        else
            echo "[ERROR] Cannot read config file or bundle: $EXPLICIT_CONF"
            return 1
        fi
    else
        _ns_ctx || return 1
        BROOT="$_NS_ROOT"
        BTYPE="$_NS_TYPE"
        [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && SHOWCMDS="${_NS_SHOWCMDS:-}"
        if [ "$PICK_CONF" -eq 1 ]; then
            CONF=$(_ns_pick_config "$_NS_ROOT") || return 1
        else
            CONF="$_NS_CONF"
        fi
        if [ -n "$PART" ]; then
            local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
            [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
            CONF="$pconf"
        fi
    fi

    if [ "$MODE" = "scorecard" ] && [ -z "$EXPLICIT_CONF" ] && [ -z "$PART" ] && [ "$PICK_CONF" -eq 0 ] && [ -n "${_NS_CACHE_DIR:-}" ] && [ -f "$_NS_CACHE_DIR/nsaudit_sc" ]; then
        cat "$_NS_CACHE_DIR/nsaudit_sc"
        return 0
    fi
    if [ -z "$CONF" ] || [ ! -r "$CONF" ]; then
        [ "$MODE" = "scorecard" ] && return 0
        echo " -> No readable ns.conf found for static config audit."
        return 1
    fi

    local cfg_dir=""
    if [ -d "$BROOT/nsconfig" ]; then
        cfg_dir="$BROOT/nsconfig"
    elif [ "$(basename "$(dirname "$CONF")")" = "nsconfig" ]; then
        cfg_dir=$(dirname "$CONF")
    fi

    local sc_crit=() sc_warn=()

    # Single-pass pure-FreeBSD awk static analyzer over ns.conf
    local awk_out
    awk_out=$(awk '
        function parse_tokens(line, out,    n, len, i, ch, nx, inq, tok) {
            n=0; tok=""; inq=0; len=length(line)
            for (i=1; i<=len; i++) {
                ch = substr(line, i, 1)
                if (inq && ch == "\\" && i < len) {
                    nx = substr(line, i + 1, 1)
                    if (nx == "\"" || nx == "\\") { tok = tok ch nx; i++; continue }
                }
                if (ch == "\"") { inq = !inq; continue }
                if (!inq && (ch == " " || ch == "\t")) { if (tok != "") { n++; out[n]=tok; tok="" } }
                else { tok = tok ch }
            }
            if (tok != "") { n++; out[n]=tok }
            return n
        }
        function add_csv(arr, k, v) {
            if (v == "") return
            if (!(k in arr)) arr[k] = v
            else if (index("," arr[k] ",", "," v ",") == 0) arr[k] = arr[k] "," v
        }
        function state_rank(st) {
            if (st == "ACTIVE") return 4
            if (st == "BYPASSED") return 3
            if (st == "DISABLED") return 2
            return 1
        }
        function classify_pol(p, is_auth,    best, ctx, arr, n, i, nm) {
            best = "UNBOUND"; ctx = "unbound/orphaned"
            if (p == "") return "ACTIVE|expression/non-add line"
            if (p in pol_bind_sys) return "ACTIVE|system global"
            if (p in pol_bind_glob) return "ACTIVE|" pol_bind_glob[p]
            if (p in pol_bind_vs) {
                n = split(pol_bind_vs[p], arr, ",")
                for (i=1; i<=n; i++) {
                    nm = arr[i]
                    if (!(nm in vs_dis)) return "ACTIVE|vserver:" nm
                    else if (state_rank("DISABLED") > state_rank(best)) { best = "DISABLED"; ctx = "disabled vserver:" nm }
                }
            }
            if (p in pol_bind_aaavs) {
                n = split(pol_bind_aaavs[p], arr, ",")
                for (i=1; i<=n; i++) {
                    nm = arr[i]
                    if (aaa_state[nm] == "ACTIVE") return "ACTIVE|aaa:" nm
                    else if (aaa_state[nm] == "DISABLED" && state_rank("DISABLED") > state_rank(best)) { best = "DISABLED"; ctx = "disabled aaa:" nm }
                }
            }
            if (p in pol_bind_lbl) {
                n = split(pol_bind_lbl[p], arr, ",")
                for (i=1; i<=n; i++) {
                    nm = arr[i]
                    if (lbl_state[nm] == "ACTIVE") return "ACTIVE|label:" nm
                    else if (lbl_state[nm] == "DISABLED" && state_rank("DISABLED") > state_rank(best)) { best = "DISABLED"; ctx = "disabled label:" nm }
                }
            }
            if (p in pol_bind_vpnglob) {
                if (is_auth && all_vpn_have_ap) {
                    if (state_rank("BYPASSED") > state_rank(best)) { best = "BYPASSED"; ctx = "vpn global (bypassed by -authnProfile)" }
                } else {
                    return "ACTIVE|vpn global"
                }
            }
            return best "|" ctx
        }
        function classify_action(act,    best, ctx, p, res, bar, st, cx) {
            best = ""; ctx = ""
            for (p in pol_to_act) {
                if (pol_to_act[p] == act) {
                    res = classify_pol(p, 1)
                    bar = index(res, "|")
                    st = substr(res, 1, bar - 1)
                    cx = substr(res, bar + 1)
                    if (best == "" || state_rank(st) > state_rank(best)) {
                        best = st; ctx = cx " via " p
                    }
                }
            }
            if (best == "") return "UNBOUND|no referencing policy"
            return best "|" ctx
        }
        {
            gsub(/\r/, "")
            ln = $0
            if (ln ~ /^[ \t]*$/) next
            if (NR <= 5 && ln ~ /^#.*(NS|BLX|NetScaler).*Build/) { ver = ln; sub(/^#[ \t]*/, "", ver); next }
            if (ln ~ /^[ \t]*#/) next

            nt = parse_tokens(ln, t)
            if (nt < 2) next
            low = tolower(ln)

            # Enabled features & modes
            if (t[1] == "enable" && t[2] == "ns" && t[3] == "feature") {
                for (i=4; i<=nt; i++) feat_on[toupper(t[i])] = 1
            }
            if (t[1] == "enable" && t[2] == "ns" && t[3] == "mode") {
                for (i=4; i<=nt; i++) mode_on[toupper(t[i])] = 1
            }

            # NSIP, netmask & NSVLAN
            if (t[1] == "set" && t[2] == "ns" && t[3] == "config") {
                for (i=4; i<nt; i++) {
                    if (t[i] == "-IPAddress") nsip = t[i+1]
                    if (t[i] == "-netmask") nsmask = t[i+1]
                    if (tolower(t[i]) == "-nsvlan") nsvlan = t[i+1]
                }
            }

            # Analytics-profile config loop (deprecated REST collector & af_collector_rest_ duplicates)
            if (t[1] == "add" && t[2] == "analytics" && t[3] == "profile" && nt >= 4 && t[4] ~ /^af_collector_rest_/) {
                af_rest_dupes++
            }
            if (t[1] == "add" && t[2] == "appflow" && t[3] == "collector" && low ~ /-transport[ \t]+rest/) {
                af_rest_coll++
            }
            if (t[1] == "set" && t[2] == "appflow" && t[3] == "param" && low ~ /-timeseriesovernsip[ \t]+enabled/) {
                ts_over_nsip = 1
            }

            # EISN (-enhancedISNgeneration)
            if (t[1] == "set" && t[2] == "ns" && t[3] == "tcpParam") {
                if (low ~ /-enhancedisngeneration[ \t]+enabled/) eisn_cfg = "ENABLED"
                else if (low ~ /-enhancedisngeneration[ \t]+disabled/) eisn_cfg = "DISABLED"
            }

            # Reuse killers: exclusiveQuotaMaxClient 0
            if (low ~ /exclusivequotamaxclient[ \t]+0([^0-9]|$)/) {
                excl_quota0++
            }

            # Global HTTP param dropInvalidRequests
            if (t[1] == "set" && t[2] == "ns" && t[3] == "httpParam" && low ~ /-dropinvalreqs[ \t]+enabled|-dropinvalidrequests[ \t]+enabled/) {
                glob_drop_inval = 1
            }

            # HTTP profiles (http2, webSocket, http2ExtendedConnect, dropInvalReqs)
            if ((t[1] == "add" || t[1] == "set") && t[2] == "ns" && t[3] == "httpProfile" && nt >= 4) {
                hp = t[4]
                if (low ~ /-http2[ \t]+enabled/) hp_h2[hp] = 1
                if (low ~ /-websocket[ \t]+enabled/) hp_ws[hp] = 1
                if (low ~ /-http2extendedconnect[ \t]+disabled/) hp_h2ec_off[hp] = 1
                if (low ~ /-dropinvalreqs[ \t]+enabled|-dropinvalidrequests[ \t]+enabled/) hp_drop_inval[hp] = 1
            }

            # SSL defaultProfile & custom SSL profiles (Mandatory clientAuth)
            if (t[1] == "set" && t[2] == "ssl" && t[3] == "parameter" && ln ~ /-defaultProfile[ \t]+ENABLED/) {
                ssl_def_prof = 1
            }
            if ((t[1] == "add" || t[1] == "set") && t[2] == "ssl" && t[3] == "profile" && nt >= 4) {
                spn = t[4]
                if (low ~ /-clientauth[ \t]+enabled/ && low ~ /-clientcert[ \t]+mandatory/) sslp_mand_ca[spn] = 1
                if (low ~ /-clientauth[ \t]+disabled/) delete sslp_mand_ca[spn]
            }

            # UI theme customization & securePrivateAccess
            if (low ~ /-uitheme[ \t]+custom/) uitheme_custom++
            if (t[1] == "set" && t[2] == "vpn" && t[3] == "parameter" && low ~ /-secureprivateaccess[ \t]+enabled/) {
                spa_enabled = 1
            }

            # Classic policy / upgrade blockers (FP-02 fixed: positional vpn sessionPolicy is valid in Advanced!)
            is_cl = 0
            if (ln ~ /ns_true|ns_false|REQ\.HTTP\.|REQ\.IP\.|REQ\.TCP\.|REQ\.UDP\.|REQ\.SSL\.|RES\.HTTP\.|SYS\.EVAL_CLASSIC_EXPR|-BypassSafetyCheck/) {
                is_cl = 1
            } else if (t[1] == "add" && t[2] == "filter" && t[3] == "policy") {
                is_cl = 1
            } else if (t[1] == "add" && t[2] == "authentication" && t[3] ~ /^(ldapPolicy|radiusPolicy|samlPolicy|tacacsPolicy|certPolicy|negotiatePolicy)$/) {
                is_cl = 1
            } else if (t[1] == "add" && t[2] == "cs" && t[3] == "policy" && ln ~ /-(url|domain)[ \t]+/) {
                is_cl = 1
            }
            if (is_cl) {
                classic_cnt++
                c_name = ""; c_auth = 0
                if (t[1] == "add" && nt >= 4 && (tolower(t[3]) == "policy" || t[3] ~ /(Policy|policy)$/)) {
                    c_name = t[4]
                    if (t[2] == "authentication") c_auth = 1
                }
                classic_name[classic_cnt] = c_name
                classic_auth[classic_cnt] = c_auth
                classic_line[classic_cnt] = ln
            } else if (t[1] == "add" && t[2] == "policy" && t[3] == "patclass") {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            } else if (t[1] == "add" && (t[2] == "lsn" || t[2] == "urlfiltering")) {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            } else if (ln ~ /HTTP\.REQ\.BODY\(\)/) {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            }

            # Weak TLS
            if ((t[1] == "set" || t[1] == "add") && t[2] == "ssl" && (t[3] == "vserver" || t[3] == "service" || t[3] == "profile") && ln ~ /-(ssl3|tls1|tls11)[ \t]+ENABLED/) {
                weak_tls_cnt++
            }

            # Cert definitions & chains (also catch literal empty passphrase "")
            if (t[1] == "add" && t[2] == "ssl" && t[3] == "certKey" && nt >= 4) {
                cert_def[t[4]] = 1
                for (i=5; i<nt; i++) {
                    if (t[i] == "-cert") cert_file[t[4]] = t[i+1]
                    if (t[i] == "-key")  key_file[t[4]]  = t[i+1]
                }
                if (ln ~ /[ \t]+""([ \t]|$)/ && ln !~ /-passcrypt|-encrypted|-kek/) {
                    empty_pass_ck[++empty_pass_cnt] = t[4]
                }
            }
            if (t[1] == "link" && t[2] == "ssl" && t[3] == "certKey" && nt >= 5) {
                cert_linked[t[4]] = t[5]
            }

            # Monitors (track secure monitors for SSL_BRIDGE check)
            if (t[1] == "add" && t[2] == "lb" && t[3] == "monitor" && nt >= 5) {
                mn = t[4]; mt = toupper(t[5])
                if (low ~ /-secure[ \t]+yes/ || mt == "HTTPS" || mt == "HTTPS-ECV" || mt == "TCPS" || mt == "TCPS-ECV") {
                    sec_mon[mn] = 1
                }
            }

            # Services & ServiceGroups
            if (t[1] == "add" && t[2] == "service" && nt >= 6) {
                sn = t[3]; sproto = toupper(t[5])
                svc_proto[sn] = sproto
                if (low ~ /-usip[ \t]+yes/) {
                    usip_cnt++
                    if (low ~ /-sp[ \t]+on/) usip_sp_list[++usip_sp_cnt] = sn
                }
                if (sproto == "SSL_TCP" && low ~ /-cip[ \t]+enabled/) ssl_tcp_cip[++ssl_tcp_cip_cnt] = "service:" sn
                if (sproto == "SSL_BRIDGE") ssl_bridge_obj[sn] = "service"
                if (tolower(sn) ~ /dummy|redir|down|blackhole/ || t[4] ~ /^(127\.0\.0\.1|192\.0\.2\.|169\.254\.)/) dummy_svc[sn] = 1
                if (low ~ /-state[ \t]+disabled/) svc_dis[sn] = 1
            }
            if (t[1] == "add" && t[2] == "serviceGroup" && nt >= 4) {
                sgn = t[3]; sgproto = toupper(t[4])
                if (low ~ /-usip[ \t]+yes/) {
                    usip_cnt++
                    if (low ~ /-sp[ \t]+on/) usip_sp_list[++usip_sp_cnt] = sgn
                }
                if (sgproto == "SSL_TCP" && low ~ /-cip[ \t]+enabled/) ssl_tcp_cip[++ssl_tcp_cip_cnt] = "serviceGroup:" sgn
                if (sgproto == "SSL_BRIDGE") ssl_bridge_obj[sgn] = "serviceGroup"
            }
            if (t[1] == "bind" && (t[2] == "service" || t[2] == "serviceGroup") && nt >= 5) {
                oname = t[3]
                for (i=4; i<nt; i++) {
                    if (t[i] == "-monitorName") {
                        mname = t[i+1]
                        if ((oname in ssl_bridge_obj) && ((mname in sec_mon) || tolower(mname) ~ /^(https|tcps)/)) {
                            ssl_br_smon[++ssl_br_smon_cnt] = oname " -> " mname
                        }
                    }
                }
            }

            # vServers & disable lines
            if (t[1] == "add" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication" || t[2]=="gslb") && t[3]=="vserver" && nt >= 5) {
                vn = t[4]; vt = t[2]; vp = toupper(t[5])
                vs_type[vn] = vt; vs_proto[vn] = vp
                if (ln ~ /-state[ \t]+DISABLED/) vs_dis[vn] = 1
                if (vt == "cs") used_feat["CS"] = 1
                if (vt == "vpn") { used_feat["SSLVPN"] = 1; vpn_vs[vn] = 1 }
                if (vt == "authentication") { used_feat["AAA"] = 1; aaa_vs[vn] = 1 }
                if (vt == "gslb") used_feat["GSLB"] = 1
                if (vt == "lb") {
                    lb_vs[vn] = 1
                    if (low ~ /-m[ \t]+mac/) dsr_cnt++
                }
                if (vp == "SSL" || vp == "SSL_BRIDGE" || vp == "SSL_TCP" || vp == "DTLS" || vt == "vpn") ssl_vs[vn] = 1
                if (vp == "SSL_TCP" && low ~ /-cip[ \t]+enabled/) ssl_tcp_cip[++ssl_tcp_cip_cnt] = "vserver:" vn
                for (i=5; i<nt; i++) {
                    if (t[i] == "-httpProfileName") vs_hp[vn] = t[i+1]
                    if (t[i] == "-redirURL") vs_has_redir[vn] = 1
                    if (vt == "vpn" && t[i] == "-authnProfile") vs_authn_prof[vn] = t[i+1]
                    if ((vt == "lb" || vt == "cs") && t[i] == "-authnVsName") nonvpn_aaa_vs[t[i+1]] = 1
                }
            }
            if (t[1] == "set" && t[2] == "vpn" && t[3] == "vserver" && nt >= 5) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-authnProfile") vs_authn_prof[t[4]] = t[i+1]
                }
            }
            if (t[1] == "set" && (t[2] == "lb" || t[2] == "cs") && t[3] == "vserver" && nt >= 5) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-authnVsName") nonvpn_aaa_vs[t[i+1]] = 1
                }
            }
            if ((t[1] == "add" || t[1] == "set") && t[2] == "authentication" && t[3] == "authnProfile" && nt >= 5) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-authnVsName") authn_prof_vs[t[4]] = t[i+1]
                }
            }
            if (t[1] == "disable" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication" || t[2]=="gslb") && t[3]=="vserver" && nt >= 4) {
                vs_dis[t[4]] = 1
            }

            # Responder / Rewrite actions & policies (redirect-only LB, Content-Disposition case-sensitivity, -logAction)
            if (t[1] == "add" && t[2] == "appfw" && t[3] == "profile") used_feat["APPFW"] = 1
            if (t[1] == "add" && t[2] == "responder" && t[3] == "action" && nt >= 5) {
                if (tolower(t[5]) == "redirect") resp_redir_act[t[4]] = 1
            }
            if (t[1] == "add" && (t[2] == "responder" || t[2] == "rewrite") && t[3] == "policy" && nt >= 5) {
                used_feat[toupper(t[2])] = 1
                if (t[2] == "responder" && nt >= 6 && (t[6] in resp_redir_act)) resp_redir_pol[t[4]] = 1
                if (low ~ /-logaction[ \t]+/) logaction_used++
                if (low ~ /content-disposition/ && low ~ /\.(contains|eq|startswith|endswith)\(/ && low !~ /set_text_mode[ \t]*\([ \t]*ignorecase[ \t]*\)/) {
                    case_sens[++case_sens_cnt] = t[2] ":" t[4]
                }
            }
            if ((t[1] == "add" || t[1] == "set") && t[2] == "audit" && (t[3] == "syslogAction" || t[3] == "syslogParams") && low ~ /-userdefinedauditlog[ \t]+yes/) {
                userdef_syslog = 1
            }

            # SSL vServer set & bind (track -sslProfile, -CA, -SNICert, default cert)
            if (t[1] == "set" && t[2] == "ssl" && t[3] == "vserver" && nt >= 5) {
                vn = t[4]
                for (i=5; i<nt; i++) if (t[i] == "-sslProfile") vs_sslp[vn] = t[i+1]
                if (low ~ /-clientauth[ \t]+enabled/ && low ~ /-clientcert[ \t]+mandatory/) vs_mand_ca[vn] = 1
            }
            if (t[1] == "bind" && t[2] == "ssl" && t[3] == "vserver" && nt >= 5) {
                vn = t[4]; ck = ""; is_sni = 0; is_ca = 0
                for (i=5; i<=nt; i++) {
                    if (t[i] == "-certkeyName" && i < nt) ck = t[i+1]
                    if (t[i] == "-SNICert") is_sni = 1
                    if (t[i] == "-CA") is_ca = 1
                }
                if (is_ca) {
                    vs_has_ca[vn] = 1
                } else if (ck != "") {
                    vs_has_cert[vn] = 1
                    bound_certs[ck] = 1
                    if (is_sni) vs_has_sni[vn] = 1
                    else vs_has_def_cert[vn] = 1
                }
            }

            # LB -> service/SG & responder policy bindings
            if (t[1] == "bind" && t[2] == "lb" && t[3] == "vserver" && nt >= 5) {
                vn = t[4]
                if (t[5] !~ /^-/) {
                    lb_has_mem[vn] = 1
                    lb_mem_cnt[vn]++
                    if ((t[5] in dummy_svc) || (t[5] in svc_dis)) lb_dummy_cnt[vn]++
                }
                for (i=5; i<nt; i++) {
                    if (t[i] == "-policyName" && (t[i+1] in resp_redir_pol)) vs_has_redir[vn] = 1
                }
            }
            if (t[1] == "add" && t[2] == "cs" && t[3] == "action" && nt >= 4) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-targetLBVserver" || t[i] == "-targetVserver") cs_act_tgt[t[4]] = t[i+1]
                }
            }

            # Routes / PBR / HA / Channels / LACP
            if (t[1] == "add" && t[2] == "ns" && t[3] == "pbr") pbr_cnt++
            if (t[1] == "add" && t[2] == "route" && t[3] == "0.0.0.0" && t[4] == "0.0.0.0") has_def_rt = 1
            if (t[1] == "add" && t[2] == "ha" && t[3] == "node") {
                ha_pair = 1
                if (low ~ /-inc[ \t]+enabled/) ha_inc = 1
            }
            if (t[1] == "set" && t[2] == "ha" && t[3] == "node") {
                if (ln ~ /-haStatus[ \t]+STAYSECONDARY/) ha_stay = "STAYSECONDARY"
                if (ln ~ /-haStatus[ \t]+STAYPRIMARY/)   ha_stay = "STAYPRIMARY"
                if (low ~ /-inc[ \t]+enabled/) ha_inc = 1
            }
            if (t[1] == "set" && t[2] == "interface" && ln ~ /-haMonitor[ \t]+OFF/) {
                hamon_off[++hamon_cnt] = t[3]
            }
            if ((t[1] == "add" && (t[2] == "channel" || t[2] == "linkset")) || (t[1] == "set" && t[2] == "interface" && low ~ /-lacpkey[ \t]+[1-9]/)) {
                has_agg = 1
            }

            # AAA / Gateway / nFactor / Admin RADIUS 2FA + policy->action mapping
            if (t[1] == "add" && t[2] == "authentication" && tolower(t[3]) == "policy" && nt >= 6) {
                for (i=5; i<nt; i++) {
                    if (tolower(t[i]) == "-action") { pol_to_act[t[4]] = t[i+1]; break }
                }
            }
            if (t[1] == "add" && t[2] == "authentication" && t[3] ~ /^(ldapPolicy|radiusPolicy|samlPolicy|tacacsPolicy|certPolicy|negotiatePolicy)$/ && nt >= 6) {
                pol_to_act[t[4]] = t[6]
            }
            if (t[1] == "bind" && nt >= 4) {
                if (t[2] == "system" && t[3] == "global") {
                    bpol = (t[4] !~ /^-/) ? t[4] : ""
                    bnf = ""
                    for (i=4; i<nt; i++) {
                        if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                        if (t[i] == "-nextFactor") bnf = t[i+1]
                    }
                    if (bpol != "") pol_bind_sys[bpol] = 1
                    if (bnf != "" && toupper(bnf) != "END") sys_nf_seed[bnf] = 1
                } else if (t[2] == "vpn" && t[3] == "global") {
                    bpol = (t[4] !~ /^-/) ? t[4] : ""
                    for (i=4; i<nt; i++) if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                    if (bpol != "") pol_bind_vpnglob[bpol] = 1
                } else if ((t[2] == "lb" || t[2] == "cs" || t[2] == "gslb" || t[2] == "appfw" || t[2] == "responder" || t[2] == "rewrite" || t[2] == "audit" || t[2] == "cache" || t[2] == "cmp" || t[2] == "filter") && t[3] == "global") {
                    bpol = (t[4] !~ /^-/) ? t[4] : ""
                    for (i=4; i<nt; i++) if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                    if (bpol != "") pol_bind_glob[bpol] = t[2] " global"
                } else if ((t[2] == "lb" || t[2] == "cs" || t[2] == "vpn" || t[2] == "gslb") && t[3] == "vserver" && nt >= 5) {
                    bpol = ""
                    for (i=5; i<nt; i++) if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                    if (bpol != "") add_csv(pol_bind_vs, bpol, t[4])
                } else if (t[2] == "authentication" && t[3] == "vserver" && nt >= 5) {
                    bpol = ""
                    for (i=5; i<nt; i++) if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                    if (bpol != "") add_csv(pol_bind_aaavs, bpol, t[4])
                } else if (t[3] == "policylabel" && nt >= 5) {
                    bpol = ""; bnf = ""
                    for (i=5; i<nt; i++) {
                        if (t[i] == "-policyName" || t[i] == "-policy") bpol = t[i+1]
                        if (t[i] == "-nextFactor") bnf = t[i+1]
                    }
                    if (bpol != "") add_csv(pol_bind_lbl, bpol, t[4])
                    if (t[2] == "authentication" && bnf != "" && toupper(bnf) != "END") add_csv(lbl_next_lbl, t[4], bnf)
                }
            }
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "ldapAction" && nt >= 4) {
                ldap_cnt++
                if (ln ~ /-secType[ \t]+PLAINTEXT/ || (ln !~ /-secType[ \t]+(SSL|TLS)/ && ln !~ /-serverPort[ \t]+636/)) {
                    ldap_plain[++ldap_plain_cnt] = t[4]
                }
            }
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "samlAction" && nt >= 4) {
                saml_cnt++
                if (ln !~ /-samlSigningCertName[ \t]+/) saml_nosign[++saml_nosign_cnt] = t[4]
                if (ln !~ /-relaystateRule[ \t]+/)      saml_norelay[++saml_norelay_cnt] = t[4]
            }
            if (t[1] == "add" && t[2] == "cluster" && t[3] == "instance") cluster_cnt++
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "radiusAction" && nt >= 4) rad_cnt++
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "OAuthAction" && nt >= 4) oauth_cnt++
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "policylabel" && nt >= 4) {
                plabel_def[t[4]] = 1
                plabel_type[t[4]] = "STANDARD"
                for (i=5; i<nt; i++) if (t[i] == "-type") plabel_type[t[4]] = toupper(t[i+1])
            }
            if (t[1] == "bind" && t[2] == "system" && t[3] == "global" && nt >= 4) {
                sys_glob_cnt++
                sys_pol = t[4]; sys_nf = ""
                for (i=5; i<nt; i++) {
                    if (t[i] == "-policyName") sys_pol = t[i+1]
                    if (t[i] == "-nextFactor") sys_nf = t[i+1]
                }
                sys_glob_pol[sys_glob_cnt] = sys_pol
                sys_glob_nf[sys_glob_cnt] = sys_nf
            }
            if (t[1] == "bind" && t[2] == "cs" && t[3] == "vserver" && nt >= 5) {
                for (i=5; i<nt; i++) if (t[i] == "-lbvserver") cs_def_lb[t[4]] = t[i+1]
            }
            if (t[1] == "add" && t[2] == "authentication" && t[3] == "loginSchema" && nt >= 4) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-authenticationSchema" && t[i+1] != "noschema") lschema_xml[t[4]] = t[i+1]
                }
            }
            if (t[1] == "bind" && t[2] == "vpn" && t[3] == "vserver" && nt >= 5) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-staServer") vpn_has_sta[t[4]] = 1
                    if (t[i] == "-policy" || t[i] == "-policyName") {
                        pol = t[i+1]
                        nf = ""
                        for (j=5; j<nt; j++) if (t[j] == "-nextFactor") nf = t[j+1]
                        if (nf != "" && toupper(nf) != "END") { nf_targets[nf] = "VPN:" t[4] "->" pol; add_csv(vs_nf_seed, t[4], nf) }
                        nfac_edges[++nfac_n] = "VPN:" t[4] " -> " pol (nf ? " [nextFactor: " nf "]" : "")
                    }
                }
            }
            if (t[1] == "bind" && t[2] == "authentication" && (t[3] == "vserver" || t[3] == "policylabel") && nt >= 5) {
                pol = ""; nf = ""
                for (i=5; i<nt; i++) {
                    if (t[i] == "-policyName" || t[i] == "-policy") pol = t[i+1]
                    if (t[i] == "-nextFactor") nf = t[i+1]
                }
                if (pol != "") {
                    tag = (t[3] == "vserver") ? "AAA" : "LABEL"
                    if (t[3] == "policylabel") plabel_has_pol[t[4]] = 1
                    if (nf != "" && toupper(nf) != "END") { nf_targets[nf] = tag ":" t[4] "->" pol; if (t[3] == "vserver") add_csv(aaa_nf_seed, t[4], nf) }
                    nfac_edges[++nfac_n] = tag ":" t[4] " -> " pol (nf ? " [nextFactor: " nf "]" : "")
                }
            }
        }
        END {
            printf "META|VER|%s\n", (ver ? ver : "Unknown")
            printf "META|NSIP|%s|%s|%s\n", (nsip ? nsip : ""), (nsmask ? nsmask : ""), (nsvlan ? nsvlan : "")
            printf "META|MODES|%d|%d|%d|%d|%d\n", (mode_on["L2"]+0), (mode_on["MBF"]+0), (dsr_cnt+0), (has_agg+0), (ha_pair+0)
            printf "META|HA_TS|%d|%d\n", (ha_inc+0), (ts_over_nsip+0)
            printf "META|EISN|%s\n", (eisn_cfg ? eisn_cfg : "DEFAULT")
            printf "META|AF_LOOP|%d|%d\n", (af_rest_dupes+0), (af_rest_coll+0)
            printf "META|UITHEME|%d\n", (uitheme_custom+0)
            printf "META|SPA|%d\n", (spa_enabled+0)
            printf "META|LOGACT|%d|%d\n", (logaction_used+0), (userdef_syslog+0)

            # Compute active VPN -authnProfile coverage, AAA vServer state & nFactor policylabel reachability
            act_vpn_tot = 0; act_vpn_ap = 0
            for (vv in vpn_vs) {
                if (!(vv in vs_dis)) {
                    act_vpn_tot++
                    if (vv in vs_authn_prof) act_vpn_ap++
                }
                if (vv in vs_authn_prof) {
                    av = authn_prof_vs[vs_authn_prof[vv]]
                    if (av != "") {
                        if (!(vv in vs_dis)) aaa_act_ref[av] = 1
                        else aaa_dis_ref[av] = 1
                    }
                }
            }
            all_vpn_have_ap = (act_vpn_tot > 0 && act_vpn_tot == act_vpn_ap) ? 1 : 0
            for (av in nonvpn_aaa_vs) aaa_act_ref[av] = 1
            for (av in aaa_vs) {
                if (av in vs_dis) aaa_state[av] = "DISABLED"
                else if (av in aaa_act_ref) aaa_state[av] = "ACTIVE"
                else if (av in aaa_dis_ref) aaa_state[av] = "DISABLED"
                else aaa_state[av] = "ACTIVE"
            }
            for (av in aaa_act_ref) if (!(av in aaa_state)) aaa_state[av] = "ACTIVE"
            for (av in aaa_dis_ref) if (!(av in aaa_state)) aaa_state[av] = "DISABLED"

            for (pl in sys_nf_seed) lbl_state[pl] = "ACTIVE"
            for (vv in vs_nf_seed) {
                nsn = split(vs_nf_seed[vv], nsa, ",")
                vst = (vv in vs_dis) ? "DISABLED" : "ACTIVE"
                for (si=1; si<=nsn; si++) {
                    pl = nsa[si]
                    if (!(pl in lbl_state) || state_rank(vst) > state_rank(lbl_state[pl])) lbl_state[pl] = vst
                }
            }
            for (av in aaa_nf_seed) {
                nsn = split(aaa_nf_seed[av], nsa, ",")
                ast = (av in aaa_state) ? aaa_state[av] : "ACTIVE"
                for (si=1; si<=nsn; si++) {
                    pl = nsa[si]
                    if (!(pl in lbl_state) || state_rank(ast) > state_rank(lbl_state[pl])) lbl_state[pl] = ast
                }
            }
            for (pass=1; pass<=20; pass++) {
                changed = 0
                for (p1 in lbl_next_lbl) {
                    if (!(p1 in lbl_state)) continue
                    nsn = split(lbl_next_lbl[p1], nsa, ",")
                    for (si=1; si<=nsn; si++) {
                        p2 = nsa[si]
                        if (!(p2 in lbl_state) || state_rank(lbl_state[p1]) > state_rank(lbl_state[p2])) {
                            lbl_state[p2] = lbl_state[p1]
                            changed = 1
                        }
                    }
                }
                if (!changed) break
            }

            cl_act = 0; cl_byp = 0; cl_dis = 0; cl_unb = 0; cl_shown = 0
            for (i=1; i<=classic_cnt; i++) {
                cres = classify_pol(classic_name[i], classic_auth[i])
                cbar = index(cres, "|")
                cst = substr(cres, 1, cbar - 1)
                ccx = substr(cres, cbar + 1)
                if (cst == "ACTIVE") cl_act++
                else if (cst == "BYPASSED") cl_byp++
                else if (cst == "DISABLED") cl_dis++
                else cl_unb++
                if (++cl_shown <= 12) cl_rec[cl_shown] = cst "|" ccx "|" classic_line[i]
            }
            printf "UPG|CLASSIC|%d|%d|%d|%d|%d\n", classic_cnt+0, cl_act+0, cl_byp+0, cl_dis+0, cl_unb+0
            for (i=1; i<=cl_shown; i++) printf "UPG_EX|CLASSIC|%s\n", cl_rec[i]
            printf "UPG|DEP|%d\n", dep_cnt+0
            for (i=1; i<=dep_cnt && i<=6; i++) printf "UPG_EX|DEP|%s\n", dep_ex[i]
            printf "UPG|SSL_DEF_PROF|%d\n", ssl_def_prof+0
            printf "UPG|WEAK_TLS|%d\n", weak_tls_cnt+0

            for (v in ssl_vs) {
                if (!(v in vs_dis) && !(v in vs_has_cert)) printf "BND|UNBOUND_SSL|%s\n", v
                if (!(v in vs_dis) && (v in vs_has_sni) && !(v in vs_has_def_cert)) printf "BND|SNI_NO_DEFAULT|%s\n", v
                if (!(v in vs_dis)) {
                    sp = (v in vs_sslp) ? vs_sslp[v] : ""
                    if (((v in vs_mand_ca) || (sp != "" && (sp in sslp_mand_ca))) && !(v in vs_has_ca)) {
                        printf "BND|MAND_CA_NOCA|%s (profile=%s)\n", v, (sp ? sp : "inline")
                    }
                }
            }
            for (c in bound_certs) {
                if (!(c in cert_def)) printf "BND|UNDEF_CERT|%s\n", c
                if (!(c in cert_linked)) printf "BND|UNLINKED_CERT|%s\n", c
            }
            for (i=1; i<=empty_pass_cnt; i++) printf "BND|EMPTY_PASS_CK|%s\n", empty_pass_ck[i]
            for (c in cert_file) printf "CERTFILE|%s|%s|%s\n", c, cert_file[c], key_file[c]

            for (v in lb_vs) {
                if (!(v in vs_dis) && !(v in lb_has_mem)) printf "BND|EMPTY_LB|%s\n", v
                if (!(v in vs_dis) && vs_proto[v] == "HTTP" && ((v in vs_has_redir) || (lb_mem_cnt[v]+0 > 0 && lb_mem_cnt[v]+0 == lb_dummy_cnt[v]+0))) {
                    hp = (v in vs_hp) ? vs_hp[v] : ""
                    if (!glob_drop_inval && (hp == "" || !(hp in hp_drop_inval))) {
                        printf "BND|REDIR_NO_DROPINVAL|%s (httpProfile=%s)\n", v, (hp ? hp : "default")
                    }
                }
            }
            for (v in vs_hp) {
                if (!(v in vs_dis)) {
                    hp = vs_hp[v]
                    if ((hp in hp_h2) && (hp in hp_ws) && !(hp in hp_h2ec_off)) {
                        printf "BND|H2_WS_EXTCONN|%s (httpProfile=%s)\n", v, hp
                    }
                }
            }
            for (i=1; i<=usip_sp_cnt; i++) printf "BND|USIP_SP|%s\n", usip_sp_list[i]
            if (excl_quota0 > 0) printf "BND|EXCL_QUOTA0|%d\n", excl_quota0
            for (i=1; i<=ssl_tcp_cip_cnt; i++) printf "BND|SSL_TCP_CIP|%s\n", ssl_tcp_cip[i]
            for (i=1; i<=ssl_br_smon_cnt; i++) printf "BND|SSL_BR_SMON|%s\n", ssl_br_smon[i]
            for (i=1; i<=case_sens_cnt; i++) printf "BND|CASE_SENS|%s\n", case_sens[i]

            for (a in cs_act_tgt) {
                tgt = cs_act_tgt[a]
                if (!(tgt in vs_type)) printf "BND|CS_MISSING_TGT|%s -> %s\n", a, tgt
                else if (tgt in vs_dis) printf "BND|CS_DIS_TGT|%s -> %s (DISABLED)\n", a, tgt
            }
            for (csn in cs_def_lb) {
                tlb = cs_def_lb[csn]
                if (!(tlb in lb_vs)) printf "BND|CS_MISSING_TGT|%s -> (default LB) %s (undefined)\n", csn, tlb
                else if (tlb in vs_dis) printf "BND|CS_DIS_TGT|%s -> (default LB) %s (DISABLED)\n", csn, tlb
            }
            for (f in used_feat) {
                if (!(f in feat_on)) printf "BND|FEAT_OFF|%s\n", f
            }

            printf "AAA|LDAP_CNT|%d\n", ldap_cnt+0
            for (i=1; i<=ldap_plain_cnt; i++) {
                ares = classify_action(ldap_plain[i])
                printf "AAA|LDAP_PLAIN|%s|%s\n", ares, ldap_plain[i]
            }
            printf "AAA|SAML_CNT|%d\n", saml_cnt+0
            for (i=1; i<=saml_nosign_cnt; i++) {
                ares = classify_action(saml_nosign[i])
                printf "AAA|SAML_NOSIGN|%s|%s\n", ares, saml_nosign[i]
            }
            for (i=1; i<=saml_norelay_cnt; i++) {
                ares = classify_action(saml_norelay[i])
                printf "AAA|SAML_NORELAY|%s|%s\n", ares, saml_norelay[i]
            }
            for (v in vpn_vs) {
                if (!(v in vs_dis)) vpn_act_cnt++
                if (!(v in vs_dis) && !(v in vpn_has_sta)) printf "AAA|VPN_NO_STA|%s\n", v
            }
            printf "AAA|VPN_ACT|%d\n", vpn_act_cnt+0
            for (ls in lschema_xml) printf "LSCHEMA|%s|%s\n", ls, lschema_xml[ls]
            for (i=1; i<=nfac_n && i<=25; i++) printf "NFAC|%s\n", nfac_edges[i]
            for (ntgt in nf_targets) {
                if (!(ntgt in plabel_def)) printf "AAA|NF_DEADEND|%s (referenced by %s, undefined policylabel)\n", ntgt, nf_targets[ntgt]
                else if (!(ntgt in plabel_has_pol)) printf "AAA|NF_DEADEND|%s (referenced by %s, empty policylabel)\n", ntgt, nf_targets[ntgt]
            }
            # Admin RADIUS 2FA checks (bind system global)
            if (sys_glob_cnt > 0) {
                has_sys_nf = 0
                for (i=1; i<=sys_glob_cnt; i++) {
                    snf = sys_glob_nf[i]
                    if (snf != "" && toupper(snf) != "END") {
                        has_sys_nf = 1
                        if (!(snf in plabel_def)) printf "AAA|ADMIN_2FA_BAD|%s -> -nextFactor %s (policylabel undefined)\n", sys_glob_pol[i], snf
                        else if (plabel_type[snf] != "RBA_REQ") printf "AAA|ADMIN_2FA_BAD|%s -> -nextFactor %s (type=%s, MUST be RBA_REQ for admin GUI/SSH 2FA)\n", sys_glob_pol[i], snf, plabel_type[snf]
                    }
                }
                if (rad_cnt > 0 && !has_sys_nf) {
                    has_rba_lbl = 0
                    for (pl in plabel_type) if (plabel_type[pl] == "RBA_REQ") has_rba_lbl = 1
                    if (has_rba_lbl) printf "AAA|ADMIN_2FA_NO_NF|RBA_REQ policylabel & RADIUS exist, but bind system global (%s) has no -nextFactor\n", sys_glob_pol[1]
                }
            }
            printf "AAA|EXTRA_CNT|%d|%d|%d\n", rad_cnt+0, oauth_cnt+0, cluster_cnt+0

            printf "NET|USIP_NO_PBR|%d|%d\n", usip_cnt+0, pbr_cnt+0
            printf "NET|HAS_DEF_RT|%d\n", has_def_rt+0
            if (ha_stay != "") printf "NET|HA_STAY|%s\n", ha_stay
            for (i=1; i<=hamon_cnt; i++) printf "NET|HAMON_OFF|%s\n", hamon_off[i]
        }
    ' "$CONF" 2>/dev/null)

    local ver_hdr classic_cnt=0 cl_act=0 cl_byp=0 cl_dis=0 cl_unb=0 dep_cnt ssl_dp weak_tls
    ver_hdr=$(echo "$awk_out"     | awk -F'|' '$1=="META" && $2=="VER" {print $3; exit}')
    IFS='|' read -r _ _ classic_cnt cl_act cl_byp cl_dis cl_unb <<< "$(echo "$awk_out" | grep '^UPG|CLASSIC|' | head -n 1)"
    dep_cnt=$(echo "$awk_out"     | awk -F'|' '$1=="UPG" && $2=="DEP" {print $3; exit}')
    ssl_dp=$(echo "$awk_out"      | awk -F'|' '$1=="UPG" && $2=="SSL_DEF_PROF" {print $3; exit}')
    weak_tls=$(echo "$awk_out"    | awk -F'|' '$1=="UPG" && $2=="WEAK_TLS" {print $3; exit}')
    classic_cnt=${classic_cnt:-0}; cl_act=${cl_act:-0}; cl_byp=${cl_byp:-0}; cl_dis=${cl_dis:-0}; cl_unb=${cl_unb:-0}
    dep_cnt=${dep_cnt:-0}; ssl_dp=${ssl_dp:-0}; weak_tls=${weak_tls:-0}

    local mode_l2=0 mode_mbf=0 dsr_cnt=0 has_agg=0 ha_pair=0 ha_inc=0 ts_over_nsip=0
    local eisn_cfg="DEFAULT" af_dupes=0 af_coll=0 uitheme_c=0 spa_on=0 logact_c=0 udef_sys=0 nsip_val="" nsmask_val="" nsvlan_val=""
    IFS='|' read -r _ _ nsip_val nsmask_val nsvlan_val <<< "$(echo "$awk_out" | grep '^META|NSIP|' | head -n 1)"
    IFS='|' read -r _ _ mode_l2 mode_mbf dsr_cnt has_agg ha_pair <<< "$(echo "$awk_out" | grep '^META|MODES|' | head -n 1)"
    IFS='|' read -r _ _ ha_inc ts_over_nsip <<< "$(echo "$awk_out" | grep '^META|HA_TS|' | head -n 1)"
    IFS='|' read -r _ _ af_dupes af_coll <<< "$(echo "$awk_out" | grep '^META|AF_LOOP|' | head -n 1)"
    IFS='|' read -r _ _ logact_c udef_sys <<< "$(echo "$awk_out" | grep '^META|LOGACT|' | head -n 1)"
    eisn_cfg=$(echo "$awk_out" | awk -F'|' '$1=="META" && $2=="EISN" {print $3; exit}')
    uitheme_c=$(echo "$awk_out" | awk -F'|' '$1=="META" && $2=="UITHEME" {print $3; exit}')
    spa_on=$(echo "$awk_out" | awk -F'|' '$1=="META" && $2=="SPA" {print $3; exit}')
    mode_l2=${mode_l2:-0}; mode_mbf=${mode_mbf:-0}; dsr_cnt=${dsr_cnt:-0}; has_agg=${has_agg:-0}; ha_pair=${ha_pair:-0}
    ha_inc=${ha_inc:-0}; ts_over_nsip=${ts_over_nsip:-0}; af_dupes=${af_dupes:-0}; af_coll=${af_coll:-0}
    uitheme_c=${uitheme_c:-0}; spa_on=${spa_on:-0}; logact_c=${logact_c:-0}; udef_sys=${udef_sys:-0}

    local legacy_lics=""
    if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/license" ]; then
        legacy_lics=$(find "$cfg_dir/license" -maxdepth 2 -type f -name "*.lic" 2>/dev/null)
    fi

    # EISN build-trap & post-upgrade revert check
    local eisn_warn="" eisn_live="$eisn_cfg"
    if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
        local eisn_sc
        eisn_sc=$(grep -iE "Enhanced ISN Generation[[:space:]]*:" "$SHOWCMDS" 2>/dev/null | head -n 1)
        echo "$eisn_sc" | grep -qi "ENABLED"  && eisn_live="ENABLED"
        echo "$eisn_sc" | grep -qi "DISABLED" && eisn_live="DISABLED"
    fi
    if type _ns_parse_ver_build >/dev/null 2>&1; then
        local vb_out br bmaj bmin bfips
        vb_out=$(_ns_parse_ver_build "$ver_hdr" "$CONF" "$SHOWCMDS")
        if [ -n "$vb_out" ]; then
            IFS='|' read -r br bmaj bmin bfips _ <<< "$vb_out"
            if [ "$br" = "14.1" ] && [ "$bmaj" -eq 72 ] && [ "$bmin" -eq 47 ]; then
                eisn_warn="Build 14.1-72.47 sits in the EISN trap (EISN=$eisn_live: ON triggers out-of-order RSTs; OFF leaves linear ISN exposure -- upgrade)"
            elif [ "$eisn_live" = "ENABLED" ] && [ "$br" = "13.1" ] && [ "${bfips:-0}" -eq 0 ] && { [ "$bmaj" -lt 64 ] || { [ "$bmaj" -eq 64 ] && [ "$bmin" -lt 24 ]; }; }; then
                eisn_warn="EISN ENABLED on 13.1-${bmaj}.${bmin} (< 13.1-64.24 fix for out-of-order stray TCP RSTs)"
            fi
        fi
    fi
    if [ "$eisn_live" != "ENABLED" ] && [ -n "$cfg_dir" ]; then
        local eisn_prev
        eisn_prev=$(find "$cfg_dir" -maxdepth 1 -type f -name "ns.conf.NS*" -exec grep -liE '\-enhancedISNgeneration[[:space:]]+ENABLED' {} + 2>/dev/null | head -n 1)
        if [ -n "$eisn_prev" ]; then
            eisn_warn="${eisn_warn:+${eisn_warn}; }EISN was ENABLED in pre-upgrade $(basename "$eisn_prev") but is now $eisn_live (post-upgrade silent revert)"
        fi
    fi

    local unbound_ssl sni_nodef undef_cert empty_lb cs_miss feat_off mand_ca_noca empty_pass_ck
    local usip_sp excl_q0 ssl_tcp_cip ssl_br_smon redir_nodrop h2_ws_ec case_sens
    unbound_ssl=$(echo "$awk_out"   | awk -F'|' '$1=="BND" && $2=="UNBOUND_SSL" {print $3}')
    sni_nodef=$(echo "$awk_out"     | awk -F'|' '$1=="BND" && $2=="SNI_NO_DEFAULT" {print $3}')
    mand_ca_noca=$(echo "$awk_out"  | awk -F'|' '$1=="BND" && $2=="MAND_CA_NOCA" {print $3}')
    undef_cert=$(echo "$awk_out"    | awk -F'|' '$1=="BND" && $2=="UNDEF_CERT" {print $3}')
    empty_pass_ck=$(echo "$awk_out" | awk -F'|' '$1=="BND" && $2=="EMPTY_PASS_CK" {print $3}')
    empty_lb=$(echo "$awk_out"      | awk -F'|' '$1=="BND" && $2=="EMPTY_LB" {print $3}')
    cs_miss=$(echo "$awk_out"       | awk -F'|' '$1=="BND" && ($2=="CS_MISSING_TGT" || $2=="CS_DIS_TGT") {print $3}')
    feat_off=$(echo "$awk_out"      | awk -F'|' '$1=="BND" && $2=="FEAT_OFF" {print $3}')
    usip_sp=$(echo "$awk_out"       | awk -F'|' '$1=="BND" && $2=="USIP_SP" {print $3}')
    excl_q0=$(echo "$awk_out"       | awk -F'|' '$1=="BND" && $2=="EXCL_QUOTA0" {print $3; exit}')
    ssl_tcp_cip=$(echo "$awk_out"   | awk -F'|' '$1=="BND" && $2=="SSL_TCP_CIP" {print $3}')
    ssl_br_smon=$(echo "$awk_out"   | awk -F'|' '$1=="BND" && $2=="SSL_BR_SMON" {print $3}')
    redir_nodrop=$(echo "$awk_out"  | awk -F'|' '$1=="BND" && $2=="REDIR_NO_DROPINVAL" {print $3}')
    h2_ws_ec=$(echo "$awk_out"      | awk -F'|' '$1=="BND" && $2=="H2_WS_EXTCONN" {print $3}')
    case_sens=$(echo "$awk_out"     | awk -F'|' '$1=="BND" && $2=="CASE_SENS" {print $3}')
    excl_q0=${excl_q0:-0}

    # Gate HTTP/2 Extended CONNECT info hint against showcmds.txt when present
    if [ -n "$h2_ws_ec" ] && [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
        if grep -qi "HTTP/2 Extended CONNECT mechanism" "$SHOWCMDS" 2>/dev/null && ! grep -qiE "HTTP/2 Extended CONNECT mechanism:[[:space:]]*ENABLED" "$SHOWCMDS" 2>/dev/null; then
            h2_ws_ec=""
        fi
    fi

    local missing_ssl_files=""
    if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/ssl" ]; then
        local ssl_has_files=0
        [ "$BTYPE" = "BACKUP_FULL" ] && ssl_has_files=1
        [ "$ssl_has_files" -eq 0 ] && find "$cfg_dir/ssl" -maxdepth 2 -type f 2>/dev/null | grep -q . && ssl_has_files=1
        if [ "$ssl_has_files" -eq 1 ]; then
            while IFS='|' read -r _ cn cf kf; do
                [ -z "$cn" ] && continue
                if [ -n "$cf" ] && [ ! -r "$cfg_dir/ssl/$cf" ] && [ ! -r "$cfg_dir/ssl/$(basename "$cf")" ] && [ ! -r "$cf" ]; then
                    missing_ssl_files="${missing_ssl_files}${missing_ssl_files:+$'\n'}${cn} -> missing cert: ${cf}"
                fi
                if [ "$BTYPE" = "BACKUP_FULL" ] && [ -n "$kf" ] && [ ! -r "$cfg_dir/ssl/$kf" ] && [ ! -r "$cfg_dir/ssl/$(basename "$kf")" ] && [ ! -r "$kf" ]; then
                    missing_ssl_files="${missing_ssl_files}${missing_ssl_files:+$'\n'}${cn} -> missing key: ${kf}"
                fi
            done < <(echo "$awk_out" | grep "^CERTFILE|")
        fi
    fi

    local vpn_nosta nf_deadend missing_lschema="" rad_cnt=0 oauth_cnt=0 cluster_cnt=0 vpn_act_cnt=0
    local admin_2fa_bad admin_2fa_nonf
    nf_deadend=$(echo "$awk_out"    | awk -F'|' '$1=="AAA" && $2=="NF_DEADEND" {print $3}')
    admin_2fa_bad=$(echo "$awk_out" | awk -F'|' '$1=="AAA" && $2=="ADMIN_2FA_BAD" {print $3}')
    admin_2fa_nonf=$(echo "$awk_out"| awk -F'|' '$1=="AAA" && $2=="ADMIN_2FA_NO_NF" {print $3}')
    vpn_act_cnt=$(echo "$awk_out"   | awk -F'|' '$1=="AAA" && $2=="VPN_ACT" {print $3; exit}')
    IFS='|' read -r _ _ rad_cnt oauth_cnt cluster_cnt <<< "$(echo "$awk_out" | grep '^AAA|EXTRA_CNT|' | head -n 1)"
    rad_cnt=${rad_cnt:-0}; oauth_cnt=${oauth_cnt:-0}; cluster_cnt=${cluster_cnt:-0}; vpn_act_cnt=${vpn_act_cnt:-0}

    local sc_for_tls=""
    [ -z "$EXPLICIT_CONF" ] && [ -z "$PART" ] && [ "$PICK_CONF" -eq 0 ] && sc_for_tls="$SHOWCMDS"
    if type _ns_ssl_tls_matrix >/dev/null 2>&1; then
        local tls_weak_rows
        tls_weak_rows=$(_ns_ssl_tls_matrix "" "$CONF" "$sc_for_tls" --weak-only 2>/dev/null)
        if [ -n "$tls_weak_rows" ]; then
            local twr_c
            twr_c=$(echo "$tls_weak_rows" | wc -l | tr -d ' ')
            [ "${twr_c:-0}" -gt "$weak_tls" ] && weak_tls="$twr_c"
        fi
    fi
    local auth_classic_note=""
    if [ -z "$EXPLICIT_CONF" ] && [ -z "$PART" ] && [ "$PICK_CONF" -eq 0 ] && [ -n "${_NS_CACHE_DIR:-}" ] && [ -s "$_NS_CACHE_DIR/show_classic.out" ]; then
        auth_classic_note=" (cached 'show --classic' in 02_show_triage.txt is heuristic only; rely on nsaudit above)"
    fi
    local ldap_plain_act ldap_plain_inact saml_nosign_act saml_nosign_inact saml_norelay_act saml_norelay_inact
    ldap_plain_act=$(echo "$awk_out"     | awk -F'|' '$1=="AAA" && $2=="LDAP_PLAIN" && $3=="ACTIVE" { printf "%s [ACTIVE: %s]\n", $5, $4 }')
    ldap_plain_inact=$(echo "$awk_out"   | awk -F'|' '$1=="AAA" && $2=="LDAP_PLAIN" && $3!="ACTIVE" { lbl=($3=="DISABLED"?"DISABLED VS":($3=="BYPASSED"?"BYPASSED":"UNBOUND/ORPHANED")); printf "%s [%s: %s]\n", $5, lbl, $4 }')
    saml_nosign_act=$(echo "$awk_out"    | awk -F'|' '$1=="AAA" && $2=="SAML_NOSIGN" && $3=="ACTIVE" { printf "%s [ACTIVE: %s]\n", $5, $4 }')
    saml_nosign_inact=$(echo "$awk_out"  | awk -F'|' '$1=="AAA" && $2=="SAML_NOSIGN" && $3!="ACTIVE" { lbl=($3=="DISABLED"?"DISABLED VS":($3=="BYPASSED"?"BYPASSED":"UNBOUND/ORPHANED")); printf "%s [%s: %s]\n", $5, lbl, $4 }')
    saml_norelay_act=$(echo "$awk_out"   | awk -F'|' '$1=="AAA" && $2=="SAML_NORELAY" && $3=="ACTIVE" { printf "%s [ACTIVE: %s]\n", $5, $4 }')
    saml_norelay_inact=$(echo "$awk_out" | awk -F'|' '$1=="AAA" && $2=="SAML_NORELAY" && $3!="ACTIVE" { lbl=($3=="DISABLED"?"DISABLED VS":($3=="BYPASSED"?"BYPASSED":"UNBOUND/ORPHANED")); printf "%s [%s: %s]\n", $5, lbl, $4 }')
    vpn_nosta=$(echo "$awk_out"    | awk -F'|' '$1=="AAA" && $2=="VPN_NO_STA" {print $3}')
    if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/loginschema" ]; then
        while IFS='|' read -r _ lsn lsf; do
            [ -z "$lsf" ] && continue
            local bxml="${lsf##*/}"
            if ! find "$cfg_dir/loginschema" -maxdepth 3 -type f -name "$bxml" 2>/dev/null | grep -q .; then
                missing_lschema="${missing_lschema}${missing_lschema:+$'\n'}${lsn} -> missing XML: ${lsf}"
            fi
        done < <(echo "$awk_out" | grep "^LSCHEMA|")
    fi

    # Gateway DTLS posture from showcmds.txt (Backend DTLS 1.2 + DTLS DDoS HVR CTX289674)
    local be_dtls12_off=0 dtls_hvr_bad=0
    if [ "$vpn_act_cnt" -gt 0 ] && [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
        grep -qiE "Backend DTLS 1\.2:[[:space:]]*DISABLED" "$SHOWCMDS" 2>/dev/null && be_dtls12_off=1
        if grep -qiE "Dtls[[:space:]]*:[[:space:]]*ON" "$SHOWCMDS" 2>/dev/null && grep -qiE "Hello Verify Request:[[:space:]]*disabled" "$SHOWCMDS" 2>/dev/null; then
            dtls_hvr_bad=1
        fi
    fi

    local usip_c pbr_c has_def_rt ha_stay hamon_off
    IFS='|' read -r _ _ usip_c pbr_c <<< "$(echo "$awk_out" | grep "^NET|USIP_NO_PBR|" | head -n 1)"
    has_def_rt=$(echo "$awk_out" | awk -F'|' '$1=="NET" && $2=="HAS_DEF_RT" {print $3; exit}')
    ha_stay=$(echo "$awk_out"    | awk -F'|' '$1=="NET" && $2=="HA_STAY" {print $3; exit}')
    hamon_off=$(echo "$awk_out"  | awk -F'|' '$1=="NET" && $2=="HAMON_OFF" {print $3}')
    usip_c=${usip_c:-0}; pbr_c=${pbr_c:-0}; has_def_rt=${has_def_rt:-0}

    # --- L2 / Network Checks from showcmds.txt (CTX214033, Unbonded Uplinks, Active+Disabled VIPs, ARP, LACP) ---
    local l2_findings=""
    if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
        l2_findings=$(awk -v m_l2="$mode_l2" -v has_agg="$has_agg" -v nsip="$nsip_val" -v nsmask="$nsmask_val" -v nsvlan="$nsvlan_val" '
            function same_net(ip1, ip2, mask,    b, p1, p2, pm, step) {
                if (ip1 == "" || ip2 == "" || mask == "") return 0
                if (split(ip1, p1, ".") != 4 || split(ip2, p2, ".") != 4 || split(mask, pm, ".") != 4) return 0
                for (b=1; b<=4; b++) {
                    step = 256 - (pm[b] + 0)
                    if (step <= 0) step = 1
                    if (int((p1[b]+0)/step) != int((p2[b]+0)/step)) return 0
                }
                return 1
            }
            {
                gsub(/\r/, "")
                line = $0
                low = tolower(line)
                if (line ~ /^(>|exec:[ \t]*)[ \t]*show /) {
                    sec = low
                    sub(/^[ \t]*(>|exec:[ \t]*)[ \t]*/, "", sec)
                    sub(/[ \t]+$/, "", sec)
                    if (sec == "show vlan") in_sec = "vlan"
                    else if (sec == "show interface") in_sec = "intf"
                    else if (sec == "show ns ip") in_sec = "nsip"
                    else if (sec == "show arp") in_sec = "arp"
                    else if (sec == "show lacp") in_sec = "lacp"
                    else if (sec == "show ha node") in_sec = "hanode"
                    else in_sec = ""
                    next
                }
                if (line ~ /^[ \t]*Done[ \t]*$/) { in_sec = ""; cur_if = ""; cur_vl = ""; next }

                # show interface: track UP interfaces & Muted(N)
                if (in_sec == "intf") {
                    if (match(line, /Interface[ \t]+([0-9]+\/[0-9]+|LA\/[0-9]+|LR\/[0-9]+)/)) {
                        cur_if = substr(line, RSTART, RLENGTH)
                        sub(/^Interface[ \t]+/, "", cur_if)
                        if (line ~ /ENABLED,[ \t]*UP/) {
                            up_if[cur_if] = 1
                            if (cur_if ~ /^[0-9]+\/[0-9]+$/ && cur_if !~ /^0\//) up_data_if[cur_if] = 1
                        }
                    }
                    if (cur_if != "" && line ~ /ENABLED,[ \t]*UP/) {
                        up_if[cur_if] = 1
                        if (cur_if ~ /^[0-9]+\/[0-9]+$/ && cur_if !~ /^0\//) up_data_if[cur_if] = 1
                    }
                    if (cur_if != "" && match(line, /Muted\([1-9][0-9]*\)/)) {
                        muted_if[cur_if] = substr(line, RSTART, RLENGTH)
                    }
                }

                # show vlan: track bound interfaces, untagged VLAN 1 & subnet bindings
                if (in_sec == "vlan") {
                    if (match(line, /VLAN ID:[ \t]*[0-9]+/)) {
                        cur_vl = substr(line, RSTART, RLENGTH)
                        sub(/^VLAN ID:[ \t]*/, "", cur_vl)
                        vl_seen[cur_vl] = 1
                    } else if (cur_vl != "" && line ~ /Interfaces[ \t]*:/) {
                        s = line; sub(/^.*Interfaces[ \t]*:[ \t]*/, "", s)
                        n = split(s, a, /[ \t,]+/)
                        for (i=1; i<=n; i++) {
                            if (a[i] ~ /^([0-9]+\/[0-9]+|LA\/[0-9]+|LR\/[0-9]+)$/) {
                                vl_ifs[cur_vl] = vl_ifs[cur_vl] (vl_ifs[cur_vl] ? "," : "") a[i]
                                if (cur_vl == "1" && line !~ /Tag/) vl1_untag[a[i]] = 1
                            }
                        }
                    } else if (cur_vl != "" && line ~ /IPs[ \t]*:/) {
                        s = line; sub(/^.*IPs[ \t]*:[ \t]*/, "", s)
                        if (s ~ /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+|:[0-9a-fA-F]/) vl_has_ip[cur_vl] = 1
                    }
                }

                # show ns ip: Active + Disabled VIPs & NSIP-subnet SNIP check (CTX123172 exemption)
                if (in_sec == "nsip") {
                    if ($4 == "VIP" && $5 == "Active" && $9 == "Disabled") {
                        dis_vip[++dis_vip_cnt] = $2 " (Type=VIP, Mode=Active, State=Disabled)"
                    } else if ($3 == "VIP" && $4 == "Active" && $8 == "Disabled") {
                        dis_vip[++dis_vip_cnt] = $1 " (Type=VIP, Mode=Active, State=Disabled)"
                    }
                    if ($4 == "SNIP" && same_net($2, nsip, nsmask)) snip_in_nsip_net = 1
                    else if ($3 == "SNIP" && same_net($1, nsip, nsmask)) snip_in_nsip_net = 1
                }

                # show arp: interfaces present in ARP table
                if (in_sec == "arp") {
                    for (i=1; i<=NF; i++) {
                        if ($i ~ /^([0-9]+\/[0-9]+|LA\/[0-9]+|LR\/[0-9]+)$/) arp_if[$i] = 1
                    }
                    arp_rows++
                }

                # show ha node: Critical Interfaces
                if (in_sec == "hanode" && line ~ /Critical Interfaces:/) {
                    s = line; sub(/^.*Critical Interfaces:[ \t]*/, "", s)
                    n = split(s, a, /[ \t,]+/)
                    for (i=1; i<=n; i++) if (a[i] ~ /^([0-9]+\/[0-9]+|LA\/[0-9]+|LR\/[0-9]+)$/) crit_if[a[i]] = 1
                }

                # show lacp: Key: vs Key= mismatch heuristic
                if (in_sec == "lacp") {
                    lacp_seen = 1
                    if (line ~ /Key:[ \t]*[0-9]+/) lacp_cfg++
                    if (match(line, /Key=[0-9]+/)) {
                        kv = substr(line, RSTART+4, RLENGTH-4)
                        lacp_found[kv] = 1
                    }
                }
            }
            END {
                ctx_hit = 0
                for (v in vl_seen) {
                    up_cnt = 0; up_list = ""
                    n = split(vl_ifs[v], a, ",")
                    for (i=1; i<=n; i++) {
                        if (a[i] in up_if) { up_cnt++; up_list = up_list (up_list ? ", " : "") a[i] }
                    }
                    if (up_cnt > 1) {
                        ctx_hit = 1
                        printf "WARN|CTX214033: VLAN %s is bound to %d UP interfaces (%s) -- use LACP/channel to avoid MAC moves & bridge muting\n", v, up_cnt, up_list
                    }
                    if (v != "1" && !(v in vl_has_ip) && up_cnt > 0 && !(snip_in_nsip_net && nsvlan != "" && v == nsvlan)) {
                        printf "WARN|CTX214033: Non-VLAN-1 VLAN %s has UP interface(s) (%s) with no IP/subnet binding (GARP/egress risk)\n", v, up_list
                    }
                }
                if (ctx_hit && m_l2 == 1) {
                    printf "CRIT|L2 Mode is ENABLED alongside multi-UP-interface VLAN binding(s) (high L2 bridging-loop risk -- CTX214033)!\n"
                }

                ud_cnt = 0; ud_list = ""; vl1_ud = 0; mut_list = ""
                for (u in up_data_if) {
                    ud_cnt++; ud_list = ud_list (ud_list ? ", " : "") u
                    if (u in vl1_untag) vl1_ud++
                    if (u in muted_if) mut_list = mut_list (mut_list ? ", " : "") u "=" muted_if[u]
                }
                if (ud_cnt >= 2 && has_agg == 0) {
                    printf "WARN|Unbonded Uplinks: %d UP data interfaces (%s) with 0 channels/LACP/linksets%s%s -- all routed egress pins to 1 link\n", ud_cnt, ud_list, (vl1_ud>=2 ? " (both untagged VLAN 1)" : ""), (mut_list!="" ? " [" mut_list "]" : "")
                }

                if (dis_vip_cnt > 0) {
                    ex = ""
                    for (i=1; i<=dis_vip_cnt && i<=5; i++) ex = ex (ex ? "; " : "") dis_vip[i]
                    printf "CRIT|Found %d Active+Disabled VIP(s) in show ns ip (causes bound vServers to report DOWN while services are UP): %s\n", dis_vip_cnt, ex
                }

                if (arp_rows > 0) {
                    for (ci in crit_if) {
                        if (!(ci in arp_if)) printf "WARN|Critical HA interface %s has ZERO entries in show arp (verify cabling/VLAN/L2 reachability)\n", ci
                    }
                }

                if (lacp_seen && lacp_cfg > 0) {
                    lf_cnt = 0; lf_vals = ""
                    for (kv in lacp_found) { lf_cnt++; lf_vals = lf_vals (lf_vals ? "," : "") kv }
                    if (lf_cnt > 0 && lacp_cfg != lf_cnt) {
                        printf "WARN|Possible LACP key mismatch in show lacp (configured Key: blocks=%d vs distinct Key= values=%d [%s])\n", lacp_cfg, lf_cnt, lf_vals
                    }
                }
            }
        ' "$SHOWCMDS" 2>/dev/null)
    fi

    # --- Customizations (rc.*, nsbefore/nsafter, crontab), VPX params & Redacted SDX xenstore_info.out ---
    local custom_hits="" vpx_notes="" xen_summary="" snmp_yaml_warn=""
    local cf_item
    for cf_item in "$BROOT/nsconfig/rc.netscaler" "$BROOT/nsconfig/rc.local" "$BROOT/nsconfig/nsbefore.sh" "$BROOT/nsconfig/nsafter.sh"; do
        if [ -s "$cf_item" ]; then
            local clines
            clines=$(awk '/^[ \t]*(#|$)/ { next } { gsub(/\r/, ""); print }' "$cf_item" 2>/dev/null | head -n 4)
            if [ -n "$clines" ]; then
                custom_hits="${custom_hits}${custom_hits:+$'\n'}${cf_item#$BROOT/}: $(echo "$clines" | tr '\n' '; ' | cut -c1-120)"
            fi
        fi
    done
    if [ -s "$BROOT/etc/crontab" ]; then
        local c_cron
        c_cron=$(awk '
            /^[ \t]*(#|$)/ { next }
            /^(PATH|SHELL|HOME|MAILTO)=/ { next }
            /newsyslog|adjkerntz|nsfsyncd|nslog\.sh|atrun|save-entropy|curl[ \t]+https?:\/\/(localhost|127\.0\.0\.1)/ { next }
            { gsub(/\r/, ""); print }
        ' "$BROOT/etc/crontab" 2>/dev/null | head -n 4)
        [ -n "$c_cron" ] && custom_hits="${custom_hits}${custom_hits:+$'\n'}etc/crontab: $(echo "$c_cron" | tr '\n' '; ' | cut -c1-120)"
    fi

    # Custom SNMP traps YAML version gate (requires 14.1-34.x+) & parse errors
    if [ -n "$cfg_dir" ] && [ -s "$cfg_dir/snmpd_user_input.yaml" ]; then
        if echo "$ver_hdr" | grep -qE 'NS13\.1|13\.1'; then
            snmp_yaml_warn="nsconfig/snmpd_user_input.yaml present on 13.1 (counter-based custom SNMP traps require 14.1-34.x+)"
        fi
        if [ -s "$BROOT/var/log/csnmpd.log" ] && grep -qiE 'error|fail|invalid|parse' "$BROOT/var/log/csnmpd.log" 2>/dev/null; then
            snmp_yaml_warn="${snmp_yaml_warn:+${snmp_yaml_warn}; }csnmpd.log reports custom SNMP YAML parse errors"
        fi
    fi

    # VPX Cpuyield, vmxnet3 & world-writable nsvpxparam.yaml + Redacted SDX xenstore_info.out
    if [ -s "$BROOT/shell/xenstore_info.out" ]; then
        local xs_safe
        if type _ns_xenstore_safe >/dev/null 2>&1; then
            xs_safe=$(_ns_xenstore_safe "$BROOT/shell/xenstore_info.out")
        else
            xs_safe=$(awk '{ eq=index($0,"="); if (eq>0) { k=substr($0,1,eq-1); gsub(/^[ \t]+|[ \t]+$/,"",k); lk=tolower(k); if (lk=="priv"||lk=="pw"||lk=="svmpriv"||lk=="priv2") next } print }' "$BROOT/shell/xenstore_info.out" 2>/dev/null)
        fi
        xen_summary=$(echo "$xs_safe" | awk '
            {
                eq = index($0, "=")
                if (eq > 0) {
                    k = substr($0, 1, eq - 1); v = substr($0, eq + 1)
                    gsub(/^[ \t]+|[ \t]+$/, "", k); gsub(/^[ \t]+|[ \t\r]+$/, "", v)
                    if (k == "int_intf" || k == "nsvlan_id" || k == "vlan_id" || k == "dedicated" || k == "L2mode" || k == "extra_mgmt_cpu") {
                        out = out (out ? " | " : "") k "=" v
                    }
                }
            }
            END { print out }
        ')
    fi

    local cy_val="" vmx_cnt="" vpx_yaml_777=0
    if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
        cy_val=$(awk '/Cpuyield:/ { for(i=1;i<=NF;i++) if($i=="Cpuyield:") { print $(i+1); exit } }' "$SHOWCMDS" 2>/dev/null | tr -d '\r')
    fi
    if [ -s "$BROOT/shell/sysctl-a.out" ]; then
        vmx_cnt=$(awk '/^netscaler\.num_vmxnet3_intf:|num_vmxnet3_intf:/ { print $2; exit }' "$BROOT/shell/sysctl-a.out" 2>/dev/null | tr -d '\r')
    fi
    if [ -s "$BROOT/shell/ls_lRtrp.out" ] && grep "nsvpxparam\.yaml" "$BROOT/shell/ls_lRtrp.out" 2>/dev/null | grep -q "rwxrwxrwx"; then
        vpx_yaml_777=1
    fi
    if [ -n "$cy_val" ] || [ -n "$vmx_cnt" ] || [ "$vpx_yaml_777" -eq 1 ]; then
        vpx_notes="Cpuyield=${cy_val:-N/A}${vmx_cnt:+ | vmxnet3_intf=${vmx_cnt}}$([ "$vpx_yaml_777" -eq 1 ] && echo ' | [WARN: world-writable nsvpxparam.yaml]')"
    fi

    # Build readable classic policy status breakdown
    local cl_parts=""
    [ "$cl_act" -gt 0 ] && cl_parts="active/bound: $cl_act"
    [ "$cl_byp" -gt 0 ] && cl_parts="${cl_parts:+${cl_parts} | }bypassed: $cl_byp"
    [ "$cl_dis" -gt 0 ] && cl_parts="${cl_parts:+${cl_parts} | }disabled vServer: $cl_dis"
    [ "$cl_unb" -gt 0 ] && cl_parts="${cl_parts:+${cl_parts} | }unbound/orphaned: $cl_unb"

    # Populate scorecard findings scoped to active MODE (--upgrade/--bindings/--aaa/--backup)
    _sc_add() {
        local sev="$1" sec="$2" msg="$3"
        if [ "$MODE" = "all" ] || [ "$MODE" = "scorecard" ] || [ "$MODE" = "$sec" ]; then
            [ "$sev" = "CRIT" ] && sc_crit+=("$msg") || sc_warn+=("$msg")
        fi
    }

    if [ "$classic_cnt" -gt 0 ]; then
        if [ "$cl_act" -gt 0 ]; then
            _sc_add WARN upgrade "Upgrade Blocker: $classic_cnt classic policy expression(s) in ns.conf ($cl_parts -- run 'nsaudit --upgrade')"
        else
            _sc_add WARN upgrade "Cleanup: $classic_cnt classic policy expression(s) in ns.conf (0 active/bound | $cl_parts -- run 'nsaudit --upgrade')"
        fi
    fi
    [ -n "$legacy_lics" ]         && _sc_add WARN upgrade "Upgrade Blocker: legacy .lic file(s) present (blocks 14.1-66.x+ LAS migration)"
    [ "$af_dupes" -gt 20 ]        && _sc_add CRIT upgrade "Analytics-Profile Config Loop: $af_dupes duplicate af_collector_rest_ lines in ns.conf (/var full & reboot-loop risk)"
    [ "$af_coll" -gt 0 ] && [ "$af_dupes" -le 20 ] && _sc_add WARN upgrade "Deprecated 'add appflow collector -transport rest' present (analytics-profile config-loop trigger)"
    [ -n "$eisn_warn" ]           && _sc_add WARN upgrade "$eisn_warn"
    [ "$weak_tls" -gt 0 ]         && _sc_add WARN upgrade "$weak_tls active SSL object(s)/profile(s) permit SSLv3/TLS1.0/TLS1.1 (run 'nstls')"

    [ -n "$unbound_ssl" ]         && _sc_add CRIT bindings "Active SSL/VPN vServer(s) missing certificate binding (run 'nsaudit --bindings')"
    [ -n "$mand_ca_noca" ]        && _sc_add CRIT bindings "Active SSL vServer(s) have Mandatory clientAuth with NO -CA bound (all handshakes fail with RST 9811)"
    [ -n "$sni_nodef" ]           && _sc_add WARN bindings "SSL vServer(s) have -SNICert with NO default fallback cert"
    [ -n "$undef_cert" ]          && _sc_add CRIT bindings "Bound certKey(s) not defined in ns.conf"
    [ -n "$empty_pass_ck" ]       && _sc_add CRIT bindings "certKey(s) saved with literal empty passphrase \"\" (check 0-byte .nshostuuid / KEK fragments)"
    [ -n "$missing_ssl_files" ]   && _sc_add CRIT bindings "Cert/key file(s) referenced in ns.conf missing from nsconfig/ssl/"
    [ -n "$usip_sp" ]             && _sc_add WARN bindings "Connection-reuse killer (CTX121974): -usip YES + -sp ON on service/serviceGroup"
    [ "$excl_q0" -gt 0 ]          && _sc_add WARN bindings "Connection-reuse killer: exclusiveQuotaMaxClient 0 configured in ns.conf"
    [ -n "$ssl_tcp_cip" ]         && _sc_add WARN bindings "SSL_TCP object(s) have -cip ENABLED (silently ignored on non-HTTP-aware SSL_TCP)"
    [ -n "$ssl_br_smon" ]         && _sc_add WARN bindings "SSL_BRIDGE service/group bound to -secure YES / HTTPS monitor (handshake flap risk)"
    [ -n "$redir_nodrop" ]        && _sc_add WARN bindings "HTTP redirect-only LB(s) lack -dropInvalidRequests ENABLED (non-HTTP PCB-pin NSB exhaustion risk)"
    [ -n "$cs_miss" ]             && _sc_add WARN bindings "CS action(s) target missing/disabled LB vServer"

    [ -n "$nf_deadend" ]          && _sc_add WARN aaa "nFactor dead-end: -nextFactor targets missing/empty policylabel (run 'nsaudit --aaa')"
    [ -n "$admin_2fa_bad" ]       && _sc_add WARN aaa "Admin 2FA misconfiguration on bind system global (policylabel must be type RBA_REQ)"
    [ -n "$admin_2fa_nonf" ]      && _sc_add WARN aaa "Admin RADIUS 2FA: RBA_REQ policylabel exists but bind system global has no -nextFactor"
    [ "$spa_on" -eq 1 ]           && _sc_add WARN aaa "vpn parameter -securePrivateAccess ENABLED (causes 'Cannot complete your request' on 14.1 > 47.48 without SPA server)"
    [ "$dtls_hvr_bad" -eq 1 ]     && _sc_add CRIT aaa "DTLS DDoS Exposure (CTX289674): Dtls : ON with Hello Verify Request: disabled"
    [ "$be_dtls12_off" -eq 1 ]    && _sc_add WARN aaa "Gateway Backend DTLS 1.2 is DISABLED in showcmds.txt (external HDX EDT falls back to TCP on modern SSL VDAs)"
    [ -n "$saml_norelay_act" ]    && _sc_add WARN aaa "Active SAML action(s) missing -relaystateRule (post-CVE SAML break risk)"
    [ -n "$missing_lschema" ]     && _sc_add WARN aaa "LoginSchema XML file(s) referenced in ns.conf missing from nsconfig/loginschema/"

    [ -n "$ha_stay" ]             && _sc_add WARN backup "HA node pinned to $ha_stay in ns.conf"
    [ "$ha_pair" -eq 1 ] && [ "$ha_inc" -eq 0 ] && [ "$ts_over_nsip" -eq 1 ] && _sc_add WARN backup "Secondary AppFlow export (-timeseriesovernsip ENABLED) on non-INC HA pair: verify collector is reachable over NSIP route (avoids SNIP ARP conflict)"
    [ "$logact_c" -gt 0 ] && [ "$udef_sys" -eq 0 ] && _sc_add WARN backup "Responder/Rewrite -logAction configured without -userDefinedAuditlog YES (custom syslog messages will not ship)"
    [ -n "$snmp_yaml_warn" ]      && _sc_add WARN backup "$snmp_yaml_warn"
    [ "$usip_c" -gt 0 ] && [ "$pbr_c" -eq 0 ] && _sc_add WARN backup "USIP enabled on $usip_c service(s) with 0 PBR rules (asymmetric routing risk)"
    [ "$dsr_cnt" -gt 0 ] && [ "$mode_mbf" -eq 0 ] && _sc_add WARN backup "DSR mode (-m mac) configured without MBF mode enabled"
    [ "$cy_val" = "NO" ]          && _sc_add WARN backup "VPX Cpuyield is set to NO (review hypervisor vCPU contention; consider -cpuyield YES)"
    [ "$vpx_yaml_777" -eq 1 ]     && _sc_add WARN backup "World-writable nsvpxparam.yaml (-rwxrwxrwx) detected in shell/ls_lRtrp.out"

    if [ -n "$l2_findings" ]; then
        local lsev lmsg
        while IFS='|' read -r lsev lmsg; do
            [ -z "$lmsg" ] && continue
            _sc_add "$lsev" backup "$lmsg"
        done <<< "$l2_findings"
    fi
    unset -f _sc_add

    # --- SCORECARD MODE (machine-readable for nstriage) ---
    if [ "$MODE" = "scorecard" ]; then
        local item sc_buf=""
        for item in "${sc_crit[@]}"; do sc_buf="${sc_buf}CRIT|${item}"$'\n'; done
        for item in "${sc_warn[@]}"; do sc_buf="${sc_buf}WARN|${item}"$'\n'; done
        if [ -z "$EXPLICIT_CONF" ] && [ -z "$PART" ] && [ "$PICK_CONF" -eq 0 ] && [ -n "${_NS_CACHE_DIR:-}" ] && [ -d "$_NS_CACHE_DIR" ]; then
            printf '%s' "$sc_buf" > "$_NS_CACHE_DIR/nsaudit_sc"
        fi
        printf '%s' "$sc_buf"
        return 0
    fi

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  STATIC CONFIG, L2 & BACKUP AUDIT [nsaudit | $BTYPE] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        echo "  Config Source : $CONF"
        echo "  Build Header  : $ver_hdr"

        if [ "$MODE" = "all" ] || [ "$MODE" = "upgrade" ]; then
            echo -e "\n\e[1;36m[1. Upgrade Readiness, Classic Policy & Config-Loop Blockers]:\e[0m"
            if [ "$classic_cnt" -gt 0 ]; then
                echo -e "\e[33m  [WARNING] $classic_cnt classic policy expression(s)/command(s) found ($cl_parts -- convert active ones via NSPEPI):\e[0m"
                echo "$awk_out" | awk -F'|' '
                    $1=="UPG_EX" && $2=="CLASSIC" {
                        st = $3; cx = $4
                        line = $0; sub(/^UPG_EX\|CLASSIC\|[^|]*\|[^|]*\|/, "", line)
                        lbl = (st == "ACTIVE") ? "ACTIVE: " cx : ((st == "BYPASSED") ? "BYPASSED: " cx : ((st == "DISABLED") ? "DISABLED VS: " cx : "UNBOUND/ORPHANED"))
                        printf "    - [%s] %s\n", lbl, substr(line, 1, 130)
                    }
                '
                [ "$classic_cnt" -gt 12 ] && echo "    ... ($((classic_cnt - 12)) additional classic policy line(s) omitted)"
            else
                echo "  -> Classic Policies : Clean (0 classic policy blockers matched)."
            fi
            if [ "$dep_cnt" -gt 0 ]; then
                echo -e "\e[33m  [WARNING] $dep_cnt deprecated command(s) (LSN/patclass/urlfiltering/empty BODY()):\e[0m"
                echo "$awk_out" | awk -F'|' '$1=="UPG_EX" && $2=="DEP" { sub(/^UPG_EX\|DEP\|/, ""); printf "    - %s\n", substr($0, 1, 140) }'
            fi
            if [ "$af_dupes" -gt 20 ] || [ "$af_coll" -gt 0 ]; then
                echo -e "\e[31m  [CRITICAL] Analytics-Profile Config Loop Risk: af_collector_rest_ lines=$af_dupes | -transport rest collectors=$af_coll\e[0m"
            fi
            if [ -n "$legacy_lics" ]; then
                echo -e "\e[33m  [WARNING] Legacy .lic file(s) found -- 14.1-66.x+ aborts upgrades until migrated to LAS:\e[0m"
                echo "$legacy_lics" | sed 's/^/    - /'
            fi
            [ "$ssl_dp" -eq 1 ] && echo "  -> SSL Default Prof : ENABLED" || echo "  -> SSL Default Prof : Not explicitly enabled (legacy SSL defaults active)"
            [ "$weak_tls" -gt 0 ] && echo -e "\e[33m  -> Legacy TLS       : $weak_tls active SSL object(s)/profile(s) permit SSLv3/TLS1.0/TLS1.1 (run 'nstls')\e[0m" || echo "  -> Legacy TLS       : Clean"
            [ -n "$eisn_warn" ] && echo -e "\e[33m  -> [WARNING] EISN   : $eisn_warn\e[0m"
            [ -n "$auth_classic_note" ] && echo "  -> Show Classic     : Cached${auth_classic_note}"
            [ "$cluster_cnt" -gt 0 ] && echo "  -> Cluster          : ACTIVE ($cluster_cnt instance line(s))"
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "bindings" ]; then
            echo -e "\n\e[1;36m[2. Dangling Objects, Reuse Killers & SSL/HTTP/2 Traps]:\e[0m"
            [ -n "$unbound_ssl" ] && { echo -e "\e[31m  [CRITICAL] Active SSL/VPN vServers with NO cert bound:\e[0m"; echo "$unbound_ssl" | sed 's/^/    - /'; } || echo "  -> SSL vServer Certs : All active SSL/VPN vServers have certs bound."
            [ -n "$mand_ca_noca" ] && { echo -e "\e[31m  [CRITICAL] Active SSL vServers with Mandatory clientAuth & NO -CA bound (RST 9811):\e[0m"; echo "$mand_ca_noca" | sed 's/^/    - /'; }
            [ -n "$sni_nodef" ]   && { echo -e "\e[33m  [WARNING] SSL vServers with -SNICert ONLY (no default fallback cert):\e[0m"; echo "$sni_nodef" | sed 's/^/    - /'; }
            [ -n "$undef_cert" ]  && { echo -e "\e[31m  [CRITICAL] Bound certKeys missing 'add ssl certKey':\e[0m"; echo "$undef_cert" | sed 's/^/    - /'; }
            [ -n "$empty_pass_ck" ] && { echo -e "\e[31m  [CRITICAL] certKeys saved with empty passphrase \"\" (check 0-byte .nshostuuid / KEK):\e[0m"; echo "$empty_pass_ck" | sed 's/^/    - /'; }
            [ -n "$missing_ssl_files" ] && { echo -e "\e[31m  [CRITICAL] Missing cert/key files in nsconfig/ssl/:\e[0m"; echo "$missing_ssl_files" | sed 's/^/    - /'; }
            [ -n "$usip_sp" ]     && { echo -e "\e[33m  [WARNING] Connection-reuse killer (-usip YES + -sp ON, CTX121974):\e[0m"; echo "$usip_sp" | head -n 10 | sed 's/^/    - /'; }
            [ "$excl_q0" -gt 0 ]  && echo -e "\e[33m  [WARNING] Connection-reuse killer: exclusiveQuotaMaxClient 0 found ($excl_q0 line(s))\e[0m"
            [ -n "$ssl_tcp_cip" ] && { echo -e "\e[33m  [WARNING] SSL_TCP with -cip ENABLED (silently ignored -- not HTTP-aware):\e[0m"; echo "$ssl_tcp_cip" | head -n 10 | sed 's/^/    - /'; }
            [ -n "$ssl_br_smon" ] && { echo -e "\e[33m  [WARNING] SSL_BRIDGE bound to secure HTTPS/TCPS monitor (service flap risk):\e[0m"; echo "$ssl_br_smon" | head -n 10 | sed 's/^/    - /'; }
            [ -n "$redir_nodrop" ] && { echo -e "\e[33m  [WARNING] HTTP redirect-only LB(s) missing -dropInvalidRequests ENABLED (PCB-pin risk):\e[0m"; echo "$redir_nodrop" | head -n 10 | sed 's/^/    - /'; }
            [ -n "$h2_ws_ec" ]    && { echo "  [INFO] HTTP/2 + WebSocket with Extended CONNECT active (if ERR_HTTP2_PROTOCOL_ERROR hits API bursts, test -http2ExtendedConnect DISABLED):"; echo "$h2_ws_ec" | head -n 8 | sed 's/^/    - /'; }
            [ -n "$case_sens" ]   && { echo "  [HINT] Content-Disposition policy lacks SET_TEXT_MODE(IGNORECASE) (zero-hit risk vs capitalized headers):"; echo "$case_sens" | head -n 8 | sed 's/^/    - /'; }
            [ -n "$empty_lb" ]    && { echo -e "\e[33m  [NOTE] Active LB vServers with 0 bound services/groups:\e[0m"; echo "$empty_lb" | head -n 12 | sed 's/^/    - /'; }
            [ -n "$cs_miss" ]     && { echo -e "\e[33m  [WARNING] CS actions pointing to missing/disabled LB vServers:\e[0m"; echo "$cs_miss" | sed 's/^/    - /'; }
            [ -n "$feat_off" ]    && { echo -e "\e[33m  [NOTE] Configured feature(s) missing 'enable ns feature':\e[0m"; echo "$feat_off" | sed 's/^/    - /'; }
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "aaa" ]; then
            echo -e "\n\e[1;36m[3. Gateway, AAA, DTLS, nFactor & Admin 2FA Audit]:\e[0m"
            local nfac_out
            nfac_out=$(echo "$awk_out" | awk -F'|' '$1=="NFAC" { sub(/^NFAC\|/, ""); print "    " $0 }')
            if [ -n "$nfac_out" ]; then
                echo "  [nFactor / VPN / AAA Policy Flow]:"
                echo "$nfac_out"
            else
                echo "  -> No VPN/AAA policy bindings found in ns.conf."
            fi
            [ -n "$ldap_plain_act" ]     && { echo -e "\e[33m  [WARNING] Plaintext LDAP action(s) (no SSL/TLS or port 636):\e[0m"; echo "$ldap_plain_act" | sed 's/^/    - /'; }
            [ -n "$ldap_plain_inact" ]   && { echo "  [INFO] Plaintext LDAP action(s) (no active binding -- cleanup only):"; echo "$ldap_plain_inact" | sed 's/^/    - /'; }
            [ -n "$saml_nosign_act" ]    && { echo -e "\e[33m  [WARNING] SAML action(s) missing -samlSigningCertName:\e[0m"; echo "$saml_nosign_act" | sed 's/^/    - /'; }
            [ -n "$saml_nosign_inact" ]  && { echo "  [INFO] SAML action(s) missing -samlSigningCertName (no active binding -- cleanup only):"; echo "$saml_nosign_inact" | sed 's/^/    - /'; }
            [ -n "$saml_norelay_act" ]   && { echo -e "\e[33m  [WARNING] SAML action(s) missing -relaystateRule:\e[0m"; echo "$saml_norelay_act" | sed 's/^/    - /'; }
            [ -n "$saml_norelay_inact" ] && { echo "  [INFO] SAML action(s) missing -relaystateRule (no active binding -- cleanup only):"; echo "$saml_norelay_inact" | sed 's/^/    - /'; }
            [ -n "$vpn_nosta" ]       && { echo -e "\e[33m  [NOTE] Active VPN vServer(s) with no -staServer bound:\e[0m"; echo "$vpn_nosta" | sed 's/^/    - /'; }
            [ -n "$missing_lschema" ] && { echo -e "\e[33m  [WARNING] Missing LoginSchema XML file(s):\e[0m"; echo "$missing_lschema" | sed 's/^/    - /'; }
            [ -n "$nf_deadend" ]      && { echo -e "\e[33m  [WARNING] nFactor dead-end policylabel(s):\e[0m"; echo "$nf_deadend" | sed 's/^/    - /'; }
            [ -n "$admin_2fa_bad" ]   && { echo -e "\e[33m  [WARNING] Admin 2FA bind system global issue:\e[0m"; echo "$admin_2fa_bad" | sed 's/^/    - /'; }
            [ -n "$admin_2fa_nonf" ]  && { echo -e "\e[33m  [WARNING] Admin RADIUS 2FA:\e[0m $admin_2fa_nonf"; }
            [ "$spa_on" -eq 1 ]       && echo -e "\e[33m  [WARNING] vpn parameter -securePrivateAccess ENABLED (enforced on 14.1 > 47.48; breaks ICA if no SPA server)\e[0m"
            [ "$dtls_hvr_bad" -eq 1 ] && echo -e "\e[31m  [CRITICAL] DTLS DDoS Exposure (CTX289674): Dtls : ON with Hello Verify Request: disabled!\e[0m"
            [ "$be_dtls12_off" -eq 1 ] && echo -e "\e[33m  [WARNING] Backend DTLS 1.2: DISABLED in showcmds.txt (external HDX EDT falls back to TCP on modern SSL VDAs)\e[0m"
            [ "$rad_cnt" -gt 0 -o "$oauth_cnt" -gt 0 ] && echo "  [INFO] Additional Auth Actions: RADIUS=$rad_cnt | OAuth/OIDC=$oauth_cnt"
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "backup" ]; then
            echo -e "\n\e[1;36m[4. Routing, L2/Network, Customizations, VPX/SDX & Backup Audit]:\e[0m"
            if [ "$usip_c" -gt 0 ] && [ "$pbr_c" -eq 0 ]; then
                echo -e "\e[33m  [WARNING] USIP enabled on $usip_c service(s)/group(s) with 0 PBR rules (verify return routing!)\e[0m"
            else
                echo "  -> USIP / PBR      : OK (USIP objects: $usip_c | PBR rules: $pbr_c)"
            fi
            [ "$has_def_rt" -eq 1 ] && echo "  -> Default Route   : Present (0.0.0.0/0)" || echo "  -> Default Route   : Not in ns.conf (verify dynamic routing / ZebOS.conf)"
            [ -n "$ha_stay" ] && echo -e "\e[33m  [WARNING] HA State : Pinned to $ha_stay!\e[0m"
            [ -n "$hamon_off" ] && { echo -e "\e[33m  [NOTE] haMonitor OFF on interface(s):\e[0m $(echo "$hamon_off" | tr '\n' ' ')"; }
            if [ "$ha_pair" -eq 1 ] && [ "$ha_inc" -eq 0 ] && [ "$ts_over_nsip" -eq 1 ]; then
                echo -e "\e[33m  [WARNING] AppFlow  : -timeseriesovernsip ENABLED on non-INC HA pair (if collector is unreachable via NSIP route, secondary activates a primary SNIP -> ARP conflict)\e[0m"
            fi
            if [ "$logact_c" -gt 0 ] && [ "$udef_sys" -eq 0 ]; then
                echo -e "\e[33m  [WARNING] Syslog   : $logact_c policy -logAction binding(s) without -userDefinedAuditlog YES (custom syslog messages dropped)\e[0m"
            fi
            [ -n "$snmp_yaml_warn" ] && echo -e "\e[33m  [WARNING] SNMP YAML: $snmp_yaml_warn\e[0m"

            if [ -n "$l2_findings" ]; then
                echo "  [L2 / VLAN / ARP / VIP / LACP Checks (showcmds.txt)]:"
                local lsev lmsg
                while IFS='|' read -r lsev lmsg; do
                    [ -z "$lmsg" ] && continue
                    [ "$lsev" = "CRIT" ] && echo -e "\e[31m    [CRITICAL] $lmsg\e[0m" || echo -e "\e[33m    [WARNING]  $lmsg\e[0m"
                done <<< "$l2_findings"
            elif [ -n "$SHOWCMDS" ]; then
                echo "  -> L2 / VLAN / VIP : Clean (0 multi-UP-intf VLANs, Active+Disabled VIPs, ARP gaps, or LACP mismatches)."
            fi

            if [ -n "$custom_hits" ] || [ "$uitheme_c" -gt 0 ]; then
                echo "  [Customizations (Survive Upgrades)]:"
                [ "$uitheme_c" -gt 0 ] && echo -e "\e[33m    - -UITHEME CUSTOM configured ($uitheme_c hit(s) -- verify rebuilt for current firmware)\e[0m"
                [ -n "$custom_hits" ] && echo "$custom_hits" | sed 's/^/    - /'
            fi
            if [ -n "$vpx_notes" ]; then
                echo "  -> VPX Settings    : $vpx_notes"
                if [ "$cy_val" = "DEFAULT" ]; then
                    echo "     [INFO] Cpuyield=DEFAULT (on dedicated vCPUs consider -cpuyield YES; on shared SDX/ESXi dedicated=0 leave DEFAULT)."
                fi
            fi
            if [ -n "$xen_summary" ]; then
                echo "  -> SDX XenStore    : $xen_summary (secrets redacted)"
            fi

            if [ -n "$cfg_dir" ]; then
                if [ -s "$cfg_dir/ZebOS.conf" ]; then
                    local zb_sum
                    zb_sum=$(grep -iE '^(router |neighbor |network |redistribute |route-map )' "$cfg_dir/ZebOS.conf" 2>/dev/null | head -n 12)
                    if [ -n "$zb_sum" ]; then
                        echo "  [Dynamic Routing (nsconfig/ZebOS.conf)]:"
                        echo "$zb_sum" | sed 's/^/    /'
                    else
                        echo "  -> ZebOS.conf      : Default/empty (no BGP/OSPF peers)."
                    fi
                fi
                if [ -s "$cfg_dir/ntp.conf" ]; then
                    echo "  -> NTP Servers     : $(awk '/^[[:space:]]*(server|pool)[[:space:]]+/ {print $2}' "$cfg_dir/ntp.conf" 2>/dev/null | tr '\n' ' ')"
                fi
                if [ -s "$cfg_dir/rc.netscaler" ]; then
                    echo "  -> rc.netscaler    : $(tr '\n' '; ' < "$cfg_dir/rc.netscaler" 2>/dev/null | cut -c1-120)"
                fi
                if [ -s "$cfg_dir/updated_signatures.xml" ]; then
                    echo "  -> AppFW Sigs XML  : Present ($(du -h "$cfg_dir/updated_signatures.xml" 2>/dev/null | awk '{print $1}'))"
                fi
                if [ -s "$cfg_dir/updated_bot_signatures.json" ]; then
                    echo "  -> Bot Sigs JSON   : Present ($(du -h "$cfg_dir/updated_bot_signatures.json" 2>/dev/null | awk '{print $1}'))"
                fi
                if [ -d "$cfg_dir/keys/updated" ]; then
                    local klist
                    klist=$(ls -1 "$cfg_dir/keys/updated" 2>/dev/null | tr '\n' ' ')
                    [ -n "$klist" ] && echo "  -> KEK Rotations   : $klist"
                fi
                if [ "$BTYPE" = "BACKUP_FULL" ] || [ -f "$cfg_dir/.F1.key" ] || [ -f "$cfg_dir/.skf" ]; then
                    local rk_ok="" rk_miss="" rkf
                    for rkf in .F1.key .F2.key .skf .nscfg_hostuid; do
                        [ -f "$cfg_dir/$rkf" ] && rk_ok="${rk_ok}${rkf} " || rk_miss="${rk_miss}${rkf} "
                    done
                    echo "  -> Restore Keys    : Present=[${rk_ok% }]${rk_miss:+ | Missing=[${rk_miss% }]}"
                fi
            fi
        fi

        echo -e "\n-----------------------------------------------------------------------"
        local sum_scope=""
        [ "$MODE" != "all" ] && sum_scope=" (--$MODE)"
        if [ ${#sc_crit[@]} -eq 0 ] && [ ${#sc_warn[@]} -eq 0 ]; then
            echo -e "\e[32m  [NSAUDIT SUMMARY${sum_scope}: ALL CLEAR] Zero static config blockers flagged.\e[0m"
        else
            [ -n "$sum_scope" ] && echo "  [NSAUDIT SUMMARY${sum_scope}]:"
            local item
            for item in "${sc_crit[@]}"; do echo -e "\e[31m  [CRITICAL] $item\e[0m"; done
            for item in "${sc_warn[@]}"; do echo -e "\e[33m  [WARNING]  $item\e[0m"; done
        fi
        [ -n "$sum_scope" ] && echo "  [NOTE] Summary scoped to --$MODE only (run 'nsaudit' for all 4 sections)."
        echo ""
    } | _nspage
}
