# ====================================================================
# 15_config_audit.sh - STATIC NS.CONF & BACKUP AUDITOR (nsaudit)
# ====================================================================
# Install as: ~/.ns_toolkit/15_config_audit.sh
# Requires  : 00_core.sh & 10_adc_tools.sh loaded first

nsaudit() {
    local MODE="all"
    local PART=""
    local EXPLICIT_CONF=""

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsaudit [options] [path/to/ns.conf]"
                echo ""
                echo "What it does:"
                echo "  Deep static configuration & NetScaler Backup auditor. Works on full ADC/BLX"
                echo "  bundles, Full Backups (BACKUP_FULL), Basic Backups (BACKUP_BASIC), and"
                echo "  standalone ns.conf files (NSCONF) with zero live logs required."
                echo ""
                echo "What it checks:"
                echo "  1. Upgrade Readiness & Classic Policy Blockers (--upgrade)"
                echo "     - Classic expressions (ns_true, REQ.HTTP.*, classic AAA/VPN/Filter/CS)"
                echo "     - Deprecated 14.1 commands (LSN, urlfiltering, patclass, -BypassSafetyCheck)"
                echo "     - Legacy .lic file presence (blocks 14.1-66.x+ upgrades post-April 2026)"
                echo "     - SSL defaultProfile status & weak TLS (SSLv3/TLS1.0/TLS1.1)"
                echo "  2. Dangling References & Broken Bindings (--bindings)"
                echo "     - Active SSL/VPN vServers missing certs (honors separate 'disable vserver')"
                echo "     - SNI-only SSL vServers with no default fallback certificate"
                echo "     - Bound certs missing add ssl certKey or missing files in nsconfig/ssl/"
                echo "     - Active LB vServers with 0 members & CS actions targeting missing/disabled LBs"
                echo "     - Configured features (CS/AAA/AppFW/GSLB/Rewrite/Responder) not enabled"
                echo "  3. Gateway, AAA & nFactor Flow Audit (--aaa)"
                echo "     - Traces VPN/AAA vServers -> Policies -> PolicyLabels -> LoginSchemas -> Actions"
                echo "     - Flags plaintext LDAP (389), SAML missing signing cert / relaystateRule,"
                echo "       Gateway missing STA servers & missing LoginSchema XML files"
                echo "  4. Routing, USIP, HA & Backup Integrity (--backup)"
                echo "     - USIP without PBR, missing default route, STAYSECONDARY/PRIMARY, haMonitor OFF"
                echo "     - ZebOS.conf (BGP/OSPF), ntp.conf, snmpd.conf, rc.netscaler, AppFW/Bot sigs,"
                echo "       KEK rotation keys & Full-Backup restore keys (.F1.key/.F2.key/.skf)"
                echo ""
                echo "Options:"
                echo "  -p <partition>   Audit nsconfig/partitions/<partition>/ns.conf"
                echo "  --upgrade        Show only Upgrade Readiness & Classic Policy Blockers"
                echo "  --bindings       Show only Dangling Objects & Broken Bindings"
                echo "  --aaa            Show only Gateway / AAA / nFactor Flow Audit"
                echo "  --backup         Show only Routing, HA, ZebOS & Backup Integrity"
                echo "  --scorecard      Machine-readable CRIT|/WARN| lines (used by nstriage)"
                return 0
                ;;
            -p|--partition) PART="$2"; shift 2 ;;
            --upgrade)      MODE="upgrade";   shift ;;
            --bindings)     MODE="bindings";  shift ;;
            --aaa)          MODE="aaa";       shift ;;
            --backup)       MODE="backup";    shift ;;
            --scorecard)    MODE="scorecard"; shift ;;
            *)              EXPLICIT_CONF="$1"; shift ;;
        esac
    done

    local CONF="" BROOT="" BTYPE=""
    if [ -n "$EXPLICIT_CONF" ]; then
        if [ -f "$EXPLICIT_CONF" ] && [ -r "$EXPLICIT_CONF" ]; then
            CONF="$EXPLICIT_CONF"
            BROOT=$(dirname "$EXPLICIT_CONF")
            BTYPE="NSCONF"
        elif [ -d "$EXPLICIT_CONF" ] && [ -r "$EXPLICIT_CONF/nsconfig/ns.conf" ]; then
            CONF="$EXPLICIT_CONF/nsconfig/ns.conf"
            BROOT="$EXPLICIT_CONF"
            BTYPE=$(_ns_detect_type "$EXPLICIT_CONF")
        else
            echo "[ERROR] Cannot read config file or bundle: $EXPLICIT_CONF"
            return 1
        fi
    else
        _ns_ctx || return 1
        CONF="$_NS_CONF"
        BROOT="$_NS_ROOT"
        BTYPE="$_NS_TYPE"
        if [ -n "$PART" ]; then
            local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
            [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
            CONF="$pconf"
        fi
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

    # Single-pass awk static analyzer for Upgrade, Bindings, AAA/nFactor, Routing & HA
    local awk_out
    awk_out=$(awk '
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
        {
            gsub(/\r/, "")
            ln = $0
            if (ln ~ /^[ \t]*$/) next
            if (NR <= 5 && ln ~ /^#.*(NS|BLX|NetScaler).*Build/) { ver = ln; sub(/^#[ \t]*/, "", ver); next }
            if (ln ~ /^[ \t]*#/) next

            nt = parse_tokens(ln, t)
            if (nt < 2) next

            # Enabled features
            if (t[1] == "enable" && t[2] == "ns" && t[3] == "feature") {
                for (i=4; i<=nt; i++) feat_on[toupper(t[i])] = 1
            }

            # SSL defaultProfile
            if (t[1] == "set" && t[2] == "ssl" && t[3] == "parameter" && ln ~ /-defaultProfile[ \t]+ENABLED/) {
                ssl_def_prof = 1
            }

            # Classic policy / upgrade blockers
            if (ln ~ /ns_true|REQ\.HTTP\.|REQ\.IP\.|REQ\.TCP\.|REQ\.SSL\.|SYS\.EVAL_CLASSIC_EXPR|-BypassSafetyCheck/) {
                classic_cnt++
                if (classic_cnt <= 8) classic_ex[classic_cnt] = ln
            } else if (t[1] == "add" && t[2] == "filter" && t[3] == "policy") {
                classic_cnt++
                if (classic_cnt <= 8) classic_ex[classic_cnt] = ln
            } else if (t[1] == "add" && t[2] == "authentication" && t[3] ~ /^(ldapPolicy|radiusPolicy|samlPolicy|tacacsPolicy|certPolicy|negotiatePolicy)$/) {
                classic_cnt++
                if (classic_cnt <= 8) classic_ex[classic_cnt] = ln
            } else if (t[1] == "add" && t[2] == "vpn" && t[3] == "sessionPolicy" && ln !~ / -rule /) {
                classic_cnt++
                if (classic_cnt <= 8) classic_ex[classic_cnt] = ln
            } else if (t[1] == "add" && t[2] == "policy" && t[3] == "patclass") {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            } else if (t[1] == "add" && (t[2] == "lsn" || t[2] == "urlfiltering")) {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            } else if (ln ~ /HTTP\.REQ\.BODY\(\)/) {
                dep_cnt++; if (dep_cnt <= 6) dep_ex[dep_cnt] = ln
            }

            # Weak TLS
            if (t[1] == "set" && t[2] == "ssl" && (t[3] == "vserver" || t[3] == "service" || t[3] == "profile") && ln ~ /-(ssl3|tls1|tls11)[ \t]+ENABLED/) {
                weak_tls_cnt++
            }

            # Cert definitions & chains
            if (t[1] == "add" && t[2] == "ssl" && t[3] == "certKey" && nt >= 4) {
                cert_def[t[4]] = 1
                for (i=5; i<nt; i++) {
                    if (t[i] == "-cert") cert_file[t[4]] = t[i+1]
                    if (t[i] == "-key")  key_file[t[4]]  = t[i+1]
                }
            }
            if (t[1] == "link" && t[2] == "ssl" && t[3] == "certKey" && nt >= 5) {
                cert_linked[t[4]] = t[5]
            }

            # vServers & disable lines
            if (t[1] == "add" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication" || t[2]=="gslb") && t[3]=="vserver" && nt >= 5) {
                vn = t[4]; vt = t[2]; vp = t[5]
                vs_type[vn] = vt; vs_proto[vn] = vp
                if (ln ~ /-state[ \t]+DISABLED/) vs_dis[vn] = 1
                if (vt == "cs") used_feat["CS"] = 1
                if (vt == "vpn") { used_feat["SSLVPN"] = 1; vpn_vs[vn] = 1 }
                if (vt == "authentication") { used_feat["AAA"] = 1; aaa_vs[vn] = 1 }
                if (vt == "gslb") used_feat["GSLB"] = 1
                if (vt == "lb") lb_vs[vn] = 1
                if (vp == "SSL" || vp == "SSL_BRIDGE" || vp == "DTLS" || vt == "vpn") ssl_vs[vn] = 1
            }
            if (t[1] == "disable" && (t[2]=="lb" || t[2]=="cs" || t[2]=="vpn" || t[2]=="authentication" || t[2]=="gslb") && t[3]=="vserver" && nt >= 4) {
                vs_dis[t[4]] = 1
            }
            if (t[1] == "add" && t[2] == "appfw" && t[3] == "profile") used_feat["APPFW"] = 1
            if (t[1] == "add" && t[2] == "rewrite" && t[3] == "policy") used_feat["REWRITE"] = 1
            if (t[1] == "add" && t[2] == "responder" && t[3] == "policy") used_feat["RESPONDER"] = 1

            # SSL vServer bindings (distinguish default cert vs -SNICert)
            if (t[1] == "bind" && t[2] == "ssl" && t[3] == "vserver" && nt >= 5) {
                vn = t[4]; ck = ""; is_sni = 0; is_ca = 0
                for (i=5; i<=nt; i++) {
                    if (t[i] == "-certkeyName" && i < nt) ck = t[i+1]
                    if (t[i] == "-SNICert") is_sni = 1
                    if (t[i] == "-CA") is_ca = 1
                }
                if (ck != "" && !is_ca) {
                    vs_has_cert[vn] = 1
                    bound_certs[ck] = 1
                    if (is_sni) vs_has_sni[vn] = 1
                    else vs_has_def_cert[vn] = 1
                }
            }

            # LB -> service/SG bindings & CS -> LB targets
            if (t[1] == "bind" && t[2] == "lb" && t[3] == "vserver" && nt >= 5 && t[5] !~ /^-/) {
                lb_has_mem[t[4]] = 1
            }
            if (t[1] == "add" && t[2] == "cs" && t[3] == "action" && nt >= 4) {
                for (i=5; i<nt; i++) {
                    if (t[i] == "-targetLBVserver" || t[i] == "-targetVserver") cs_act_tgt[t[4]] = t[i+1]
                }
            }

            # Services / USIP / PBR / Routes / HA
            if (t[1] == "add" && (t[2] == "service" || t[2] == "serviceGroup") && ln ~ /-usip[ \t]+YES/) {
                usip_cnt++
            }
            if (t[1] == "add" && t[2] == "ns" && t[3] == "pbr") pbr_cnt++
            if (t[1] == "add" && t[2] == "route" && t[3] == "0.0.0.0" && t[4] == "0.0.0.0") has_def_rt = 1
            if (t[1] == "set" && t[2] == "ha" && t[3] == "node") {
                if (ln ~ /-haStatus[ \t]+STAYSECONDARY/) ha_stay = "STAYSECONDARY"
                if (ln ~ /-haStatus[ \t]+STAYPRIMARY/)   ha_stay = "STAYPRIMARY"
            }
            if (t[1] == "set" && t[2] == "interface" && ln ~ /-haMonitor[ \t]+OFF/) {
                hamon_off[++hamon_cnt] = t[3]
            }

            # AAA / Gateway / nFactor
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
                    nfac_edges[++nfac_n] = tag ":" t[4] " -> " pol (nf ? " [nextFactor: " nf "]" : "")
                }
            }
        }
        END {
            printf "META|VER|%s\n", (ver ? ver : "Unknown")
            printf "UPG|CLASSIC|%d\n", classic_cnt+0
            for (i=1; i<=classic_cnt && i<=8; i++) printf "UPG_EX|CLASSIC|%s\n", classic_ex[i]
            printf "UPG|DEP|%d\n", dep_cnt+0
            for (i=1; i<=dep_cnt && i<=6; i++) printf "UPG_EX|DEP|%s\n", dep_ex[i]
            printf "UPG|SSL_DEF_PROF|%d\n", ssl_def_prof+0
            printf "UPG|WEAK_TLS|%d\n", weak_tls_cnt+0

            for (v in ssl_vs) {
                if (!(v in vs_dis) && !(v in vs_has_cert)) printf "BND|UNBOUND_SSL|%s\n", v
                if (!(v in vs_dis) && (v in vs_has_sni) && !(v in vs_has_def_cert)) printf "BND|SNI_NO_DEFAULT|%s\n", v
            }
            for (c in bound_certs) {
                if (!(c in cert_def)) printf "BND|UNDEF_CERT|%s\n", c
                if (!(c in cert_linked)) printf "BND|UNLINKED_CERT|%s\n", c
            }
            for (c in cert_file) printf "CERTFILE|%s|%s|%s\n", c, cert_file[c], key_file[c]

            for (v in lb_vs) {
                if (!(v in vs_dis) && !(v in lb_has_mem)) printf "BND|EMPTY_LB|%s\n", v
            }
            for (a in cs_act_tgt) {
                tgt = cs_act_tgt[a]
                if (!(tgt in vs_type)) printf "BND|CS_MISSING_TGT|%s -> %s\n", a, tgt
                else if (tgt in vs_dis) printf "BND|CS_DIS_TGT|%s -> %s (DISABLED)\n", a, tgt
            }
            for (f in used_feat) {
                if (!(f in feat_on)) printf "BND|FEAT_OFF|%s\n", f
            }

            printf "AAA|LDAP_CNT|%d\n", ldap_cnt+0
            for (i=1; i<=ldap_plain_cnt; i++) printf "AAA|LDAP_PLAIN|%s\n", ldap_plain[i]
            printf "AAA|SAML_CNT|%d\n", saml_cnt+0
            for (i=1; i<=saml_nosign_cnt; i++) printf "AAA|SAML_NOSIGN|%s\n", saml_nosign[i]
            for (i=1; i<=saml_norelay_cnt; i++) printf "AAA|SAML_NORELAY|%s\n", saml_norelay[i]
            for (v in vpn_vs) {
                if (!(v in vs_dis) && !(v in vpn_has_sta)) printf "AAA|VPN_NO_STA|%s\n", v
            }
            for (ls in lschema_xml) printf "LSCHEMA|%s|%s\n", ls, lschema_xml[ls]
            for (i=1; i<=nfac_n && i<=25; i++) printf "NFAC|%s\n", nfac_edges[i]

            printf "NET|USIP_NO_PBR|%d|%d\n", usip_cnt+0, pbr_cnt+0
            printf "NET|HAS_DEF_RT|%d\n", has_def_rt+0
            if (ha_stay != "") printf "NET|HA_STAY|%s\n", ha_stay
            for (i=1; i<=hamon_cnt; i++) printf "NET|HAMON_OFF|%s\n", hamon_off[i]
        }
    ' "$CONF" 2>/dev/null)

    local classic_cnt dep_cnt ssl_dp weak_tls
    classic_cnt=$(echo "$awk_out" | awk -F'|' '$1=="UPG" && $2=="CLASSIC" {print $3; exit}')
    dep_cnt=$(echo "$awk_out"     | awk -F'|' '$1=="UPG" && $2=="DEP" {print $3; exit}')
    ssl_dp=$(echo "$awk_out"      | awk -F'|' '$1=="UPG" && $2=="SSL_DEF_PROF" {print $3; exit}')
    weak_tls=$(echo "$awk_out"    | awk -F'|' '$1=="UPG" && $2=="WEAK_TLS" {print $3; exit}')
    classic_cnt=${classic_cnt:-0}; dep_cnt=${dep_cnt:-0}; ssl_dp=${ssl_dp:-0}; weak_tls=${weak_tls:-0}

    local legacy_lics=""
    if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/license" ]; then
        legacy_lics=$(find "$cfg_dir/license" -maxdepth 2 -type f -name "*.lic" 2>/dev/null)
    fi

    local unbound_ssl sni_nodef undef_cert empty_lb cs_miss feat_off
    unbound_ssl=$(echo "$awk_out" | awk -F'|' '$1=="BND" && $2=="UNBOUND_SSL" {print $3}')
    sni_nodef=$(echo "$awk_out"   | awk -F'|' '$1=="BND" && $2=="SNI_NO_DEFAULT" {print $3}')
    undef_cert=$(echo "$awk_out"  | awk -F'|' '$1=="BND" && $2=="UNDEF_CERT" {print $3}')
    empty_lb=$(echo "$awk_out"    | awk -F'|' '$1=="BND" && $2=="EMPTY_LB" {print $3}')
    cs_miss=$(echo "$awk_out"     | awk -F'|' '$1=="BND" && ($2=="CS_MISSING_TGT" || $2=="CS_DIS_TGT") {print $3}')
    feat_off=$(echo "$awk_out"    | awk -F'|' '$1=="BND" && $2=="FEAT_OFF" {print $3}')

    local missing_ssl_files=""
    if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/ssl" ]; then
        while IFS='|' read -r _ cn cf kf; do
            [ -z "$cn" ] && continue
            if [ -n "$cf" ] && [ ! -r "$cfg_dir/ssl/$cf" ] && [ ! -r "$cfg_dir/ssl/$(basename "$cf")" ] && [ ! -r "$cf" ]; then
                missing_ssl_files="${missing_ssl_files}${missing_ssl_files:+$'\n'}${cn} -> missing cert: ${cf}"
            fi
            if [ -n "$kf" ] && [ ! -r "$cfg_dir/ssl/$kf" ] && [ ! -r "$cfg_dir/ssl/$(basename "$kf")" ] && [ ! -r "$kf" ]; then
                missing_ssl_files="${missing_ssl_files}${missing_ssl_files:+$'\n'}${cn} -> missing key: ${kf}"
            fi
        done < <(echo "$awk_out" | grep "^CERTFILE|")
    fi

    local ldap_plain saml_nosign saml_norelay vpn_nosta missing_lschema=""
    ldap_plain=$(echo "$awk_out"   | awk -F'|' '$1=="AAA" && $2=="LDAP_PLAIN" {print $3}')
    saml_nosign=$(echo "$awk_out"  | awk -F'|' '$1=="AAA" && $2=="SAML_NOSIGN" {print $3}')
    saml_norelay=$(echo "$awk_out" | awk -F'|' '$1=="AAA" && $2=="SAML_NORELAY" {print $3}')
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

    local usip_c pbr_c has_def_rt ha_stay hamon_off
    IFS='|' read -r _ _ usip_c pbr_c <<< "$(echo "$awk_out" | grep "^NET|USIP_NO_PBR|" | head -n 1)"
    has_def_rt=$(echo "$awk_out" | awk -F'|' '$1=="NET" && $2=="HAS_DEF_RT" {print $3; exit}')
    ha_stay=$(echo "$awk_out"    | awk -F'|' '$1=="NET" && $2=="HA_STAY" {print $3; exit}')
    hamon_off=$(echo "$awk_out"  | awk -F'|' '$1=="NET" && $2=="HAMON_OFF" {print $3}')
    usip_c=${usip_c:-0}; pbr_c=${pbr_c:-0}; has_def_rt=${has_def_rt:-0}

    # Populate scorecard findings
    [ "$classic_cnt" -gt 0 ]      && sc_warn+=("Upgrade Blocker: $classic_cnt classic policy expression(s) in ns.conf (run 'nsaudit --upgrade')")
    [ -n "$legacy_lics" ]         && sc_warn+=("Upgrade Blocker: legacy .lic file(s) present (blocks 14.1-66.x+ LAS migration)")
    [ -n "$unbound_ssl" ]         && sc_crit+=("Active SSL/VPN vServer(s) missing certificate binding (run 'nsaudit --bindings')")
    [ -n "$sni_nodef" ]           && sc_warn+=("SSL vServer(s) have -SNICert with NO default fallback cert")
    [ -n "$undef_cert" ]          && sc_crit+=("Bound certKey(s) not defined in ns.conf")
    [ -n "$missing_ssl_files" ]   && sc_crit+=("Cert/key file(s) referenced in ns.conf missing from nsconfig/ssl/")
    [ -n "$cs_miss" ]             && sc_warn+=("CS action(s) target missing/disabled LB vServer")
    [ -n "$ha_stay" ]             && sc_warn+=("HA node pinned to $ha_stay in ns.conf")
    [ "$usip_c" -gt 0 ] && [ "$pbr_c" -eq 0 ] && sc_warn+=("USIP enabled on $usip_c service(s) with 0 PBR rules (asymmetric routing risk)")
    [ -n "$saml_norelay" ]        && sc_warn+=("SAML action(s) missing -relaystateRule (post-CVE SAML break risk)")
    [ -n "$missing_lschema" ]     && sc_warn+=("LoginSchema XML file(s) referenced in ns.conf missing from nsconfig/loginschema/")

    # --- SCORECARD MODE (machine-readable for nstriage) ---
    if [ "$MODE" = "scorecard" ]; then
        local item
        for item in "${sc_crit[@]}"; do printf 'CRIT|%s\n' "$item"; done
        for item in "${sc_warn[@]}"; do printf 'WARN|%s\n' "$item"; done
        return 0
    fi

    {
        echo -e "\n\e[1m=======================================================================\e[0m"
        echo -e "\e[1m  STATIC CONFIG & BACKUP AUDIT [nsaudit | $BTYPE] \e[0m"
        echo -e "\e[1m=======================================================================\e[0m"
        echo "  Config Source : $CONF"
        echo "  Build Header  : $(echo "$awk_out" | awk -F'|' '$1=="META" && $2=="VER" {print $3; exit}')"

        if [ "$MODE" = "all" ] || [ "$MODE" = "upgrade" ]; then
            echo -e "\n\e[1;36m[1. Upgrade Readiness & Classic Policy Blockers]:\e[0m"
            if [ "$classic_cnt" -gt 0 ]; then
                echo -e "\e[33m  [WARNING] $classic_cnt classic policy expression(s)/command(s) found (deprecated/removed in 13.1/14.1 -- convert via NSPEPI):\e[0m"
                echo "$awk_out" | awk -F'|' '$1=="UPG_EX" && $2=="CLASSIC" { sub(/^UPG_EX\|CLASSIC\|/, ""); printf "    - %s\n", substr($0, 1, 140) }'
            else
                echo "  -> Classic Policies : Clean (0 classic policy blockers matched)."
            fi
            if [ "$dep_cnt" -gt 0 ]; then
                echo -e "\e[33m  [WARNING] $dep_cnt deprecated command(s) (LSN/patclass/urlfiltering/empty BODY()):\e[0m"
                echo "$awk_out" | awk -F'|' '$1=="UPG_EX" && $2=="DEP" { sub(/^UPG_EX\|DEP\|/, ""); printf "    - %s\n", substr($0, 1, 140) }'
            fi
            if [ -n "$legacy_lics" ]; then
                echo -e "\e[33m  [WARNING] Legacy .lic file(s) found -- 14.1-66.x+ aborts upgrades until migrated to LAS:\e[0m"
                echo "$legacy_lics" | sed 's/^/    - /'
            fi
            [ "$ssl_dp" -eq 1 ] && echo "  -> SSL Default Prof : ENABLED" || echo "  -> SSL Default Prof : Not explicitly enabled (legacy SSL defaults active)"
            [ "$weak_tls" -gt 0 ] && echo -e "\e[33m  -> Legacy TLS       : $weak_tls SSL object(s) have SSLv3/TLS1.0/TLS1.1 ENABLED\e[0m" || echo "  -> Legacy TLS       : Clean"
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "bindings" ]; then
            echo -e "\n\e[1;36m[2. Dangling Objects & Broken Bindings]:\e[0m"
            [ -n "$unbound_ssl" ] && { echo -e "\e[31m  [CRITICAL] Active SSL/VPN vServers with NO cert bound:\e[0m"; echo "$unbound_ssl" | sed 's/^/    - /'; } || echo "  -> SSL vServer Certs : All active SSL/VPN vServers have certs bound."
            [ -n "$sni_nodef" ]   && { echo -e "\e[33m  [WARNING] SSL vServers with -SNICert ONLY (no default fallback cert):\e[0m"; echo "$sni_nodef" | sed 's/^/    - /'; }
            [ -n "$undef_cert" ]  && { echo -e "\e[31m  [CRITICAL] Bound certKeys missing 'add ssl certKey':\e[0m"; echo "$undef_cert" | sed 's/^/    - /'; }
            [ -n "$missing_ssl_files" ] && { echo -e "\e[31m  [CRITICAL] Missing cert/key files in nsconfig/ssl/:\e[0m"; echo "$missing_ssl_files" | sed 's/^/    - /'; }
            [ -n "$empty_lb" ]    && { echo -e "\e[33m  [NOTE] Active LB vServers with 0 bound services/groups:\e[0m"; echo "$empty_lb" | head -n 12 | sed 's/^/    - /'; }
            [ -n "$cs_miss" ]     && { echo -e "\e[33m  [WARNING] CS actions pointing to missing/disabled LB vServers:\e[0m"; echo "$cs_miss" | sed 's/^/    - /'; }
            [ -n "$feat_off" ]    && { echo -e "\e[33m  [NOTE] Configured feature(s) missing 'enable ns feature':\e[0m"; echo "$feat_off" | sed 's/^/    - /'; }
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "aaa" ]; then
            echo -e "\n\e[1;36m[3. Gateway, AAA & nFactor Flow Audit]:\e[0m"
            local nfac_out
            nfac_out=$(echo "$awk_out" | awk -F'|' '$1=="NFAC" { sub(/^NFAC\|/, ""); print "    " $0 }')
            if [ -n "$nfac_out" ]; then
                echo "  [nFactor / VPN / AAA Policy Flow]:"
                echo "$nfac_out"
            else
                echo "  -> No VPN/AAA policy bindings found in ns.conf."
            fi
            [ -n "$ldap_plain" ]      && { echo -e "\e[33m  [WARNING] Plaintext LDAP action(s) (no SSL/TLS or port 636):\e[0m"; echo "$ldap_plain" | sed 's/^/    - /'; }
            [ -n "$saml_nosign" ]     && { echo -e "\e[33m  [WARNING] SAML action(s) missing -samlSigningCertName:\e[0m"; echo "$saml_nosign" | sed 's/^/    - /'; }
            [ -n "$saml_norelay" ]    && { echo -e "\e[33m  [WARNING] SAML action(s) missing -relaystateRule:\e[0m"; echo "$saml_norelay" | sed 's/^/    - /'; }
            [ -n "$vpn_nosta" ]       && { echo -e "\e[33m  [NOTE] Active VPN vServer(s) with no -staServer bound:\e[0m"; echo "$vpn_nosta" | sed 's/^/    - /'; }
            [ -n "$missing_lschema" ] && { echo -e "\e[33m  [WARNING] Missing LoginSchema XML file(s):\e[0m"; echo "$missing_lschema" | sed 's/^/    - /'; }
        fi

        if [ "$MODE" = "all" ] || [ "$MODE" = "backup" ]; then
            echo -e "\n\e[1;36m[4. Routing, USIP, HA & Backup File Audit]:\e[0m"
            if [ "$usip_c" -gt 0 ] && [ "$pbr_c" -eq 0 ]; then
                echo -e "\e[33m  [WARNING] USIP enabled on $usip_c service(s)/group(s) with 0 PBR rules (verify return routing!)\e[0m"
            else
                echo "  -> USIP / PBR      : OK (USIP objects: $usip_c | PBR rules: $pbr_c)"
            fi
            [ "$has_def_rt" -eq 1 ] && echo "  -> Default Route   : Present (0.0.0.0/0)" || echo "  -> Default Route   : Not in ns.conf (verify dynamic routing / ZebOS.conf)"
            [ -n "$ha_stay" ] && echo -e "\e[33m  [WARNING] HA State : Pinned to $ha_stay!\e[0m"
            [ -n "$hamon_off" ] && { echo -e "\e[33m  [NOTE] haMonitor OFF on interface(s):\e[0m $(echo "$hamon_off" | tr '\n' ' ')"; }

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
        if [ ${#sc_crit[@]} -eq 0 ] && [ ${#sc_warn[@]} -eq 0 ]; then
            echo -e "\e[32m  [NSAUDIT SUMMARY: ALL CLEAR] Zero static config blockers flagged.\e[0m"
        else
            local item
            for item in "${sc_crit[@]}"; do echo -e "\e[31m  [CRITICAL] $item\e[0m"; done
            for item in "${sc_warn[@]}"; do echo -e "\e[33m  [WARNING]  $item\e[0m"; done
        fi
        echo ""
    } | _nspage
}
