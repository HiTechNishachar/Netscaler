# ====================================================================
# 18_gw_cvad.sh - NETSCALER GATEWAY <-> CVAD BOUNDARY INVESTIGATOR (nsgw)
# ====================================================================
# Install as: ~/.ns_toolkit/18_gw_cvad.sh
# Requires  : 00_core.sh, 10_adc_tools.sh, 15_config_audit.sh loaded first

nscvad() { nsgw "$@"; }

nsgw() {
    local SAVE_MODE=0
    local PART=""
    local FILTER=""
    local CONF_OVERRIDE=""
    local PICK_CONF=0
    local ALL_CONFS=0
    local ALL_FULL=0
    local PASS_ARGS=()

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsgw [-s|--save] [-a|-A|-c <file>|-C|-p <partition>] [user_vip_or_ip_filter]"
                echo "Alias: nscvad"
                echo ""
                echo "What it does:"
                echo "  End-to-end NetScaler Gateway <-> CVAD (StoreFront / DDC STA / VDA) boundary"
                echo "  auditor. Inspects configs, STA health, Gateway/StoreFront/SAML certs, nFactor"
                echo "  & clock sync, and newest Gateway/CVAD logs to pinpoint whether a failure sits"
                echo "  on the NetScaler side or past the SNIP boundary (StoreFront / STA / VDA / FW)."
                echo ""
                echo "Options:"
                echo "  -s, --save             Save clean plain-text report to 07_gw_cvad_report.txt"
                echo "  -a, --all-configs      Compare Gateway/Session/STA/Cert/nFactor config across ALL configs."
                echo "  -A, --all-configs-full Same as -a, printing full output even for identical configs."
                echo "  -c, --config <file>    Inspect Gateway config in a specific ns.conf / archived config file."
                echo "  -C, --pick-config      Interactive numbered picker to choose any config in bundle."
                echo "  -p <partition>         Audit nsconfig/partitions/<partition>/ns.conf"
                echo "  [filter]               Optional username, client IP, or Gateway VIP filter for logs."
                echo ""
                echo "Examples:"
                echo "  nsgw                    -> Full Gateway vs CVAD boundary audit on active bundle"
                echo "  nsgw -s                 -> Generate & save 07_gw_cvad_report.txt for WinSCP/ticket"
                echo "  nsgw -a                 -> Compare Gateway/STA/SessionAction configs across all ns.conf files"
                echo "  nscvad jdoe             -> Focus auth/SSO/STA/ICA log evidence on user 'jdoe'"
                return 0
                ;;
            -s|--save)             SAVE_MODE=1; shift ;;
            -a|--all-configs)      ALL_CONFS=1; shift ;;
            -A|--all-configs-full) ALL_CONFS=1; ALL_FULL=1; shift ;;
            -c|--config)           CONF_OVERRIDE="$2"; shift 2 ;;
            -C|--pick-config)      PICK_CONF=1; shift ;;
            -p|--partition)        PART="$2"; shift 2 ;;
            *)                     [ -z "$FILTER" ] && { FILTER="$1"; PASS_ARGS+=("$1"); }; shift ;;
        esac
    done

    if [ "$ALL_CONFS" -eq 1 ]; then
        _ns_run_all_configs nsgw "$ALL_FULL" "${PASS_ARGS[@]}"
        return $?
    fi

    local CONF="" BROOT="" BTYPE="" SHOWCMDS=""
    if [ -n "$CONF_OVERRIDE" ]; then
        if type _ns_enforce_access >/dev/null 2>&1; then _ns_enforce_access "nsgw" || return 1; fi
        [ -r "$CONF_OVERRIDE" ] || { echo "[ERROR] Cannot read config file: $CONF_OVERRIDE"; return 1; }
        CONF="$CONF_OVERRIDE"
        if [ -n "${_NS_ROOT:-}" ] && [ -e "$_NS_ROOT" ]; then
            BROOT="$_NS_ROOT"; BTYPE="${_NS_TYPE:-NSCONF}"
            [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && SHOWCMDS="${_NS_SHOWCMDS:-}"
        else
            BROOT=$(dirname "$CONF_OVERRIDE"); BTYPE="NSCONF"
        fi
    else
        _ns_ctx || return 1
        BROOT="$_NS_ROOT"; BTYPE="$_NS_TYPE"; SHOWCMDS="$_NS_SHOWCMDS"; CONF="$_NS_CONF"
        if [ "$PICK_CONF" -eq 1 ]; then
            CONF=$(_ns_pick_config "$_NS_ROOT") || return 1
        elif [ -n "$PART" ]; then
            local pconf="$_NS_ROOT/nsconfig/partitions/$PART/ns.conf"
            [ -r "$pconf" ] || { echo "[ERROR] Partition ns.conf not found: $pconf"; return 1; }
            CONF="$pconf"
        fi
    fi
    if [ -z "$CONF" ] || [ ! -r "$CONF" ]; then
        echo " -> No readable ns.conf found in active target ($BTYPE). nsgw applies to ADC/BLX/Backups/ns.conf."
        return 1
    fi
    local BNAME
    BNAME=$(basename "$BROOT")
    local cfg_dir=""
    if [ -d "$BROOT/nsconfig" ]; then
        cfg_dir="$BROOT/nsconfig"
    elif [ "$(basename "$(dirname "$CONF")")" = "nsconfig" ]; then
        cfg_dir=$(dirname "$CONF")
    fi

    _nsgw_render() {
        local ns_issues=()
        local cvad_signals=()

        # --- Parse Gateway, Session, STA, AAA, StoreFront & SSL config in one quote-aware awk pass ---
        local parsed
        parsed=$(awk '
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
                if (NR <= 5 && ln ~ /^#.*(NS|BLX|NetScaler).*Build/) { ver = ln; sub(/^#[ \t]*/, "", ver); next }
                if (ln ~ /^[ \t]*(#|$)/) next
                nt = parse_tokens(ln, t)
                if (nt < 2) next

                # NSIP & SNIPs
                if (t[1]=="set" && t[2]=="ns" && t[3]=="config") {
                    for (i=4; i<nt; i++) if (t[i]=="-IPAddress") nsip = t[i+1]
                }
                if (t[1]=="add" && t[2]=="ns" && t[3]=="ip6" && nt >= 4) {
                    if (ln ~ /-type[ \t]+SNIP/ || ln !~ /-type[ \t]+/) {
                        ip6 = t[4]; sub(/\/[0-9]+$/, "", ip6); snips[ip6] = 1
                    }
                }
                if (t[1]=="add" && t[2]=="ns" && t[3]=="ip" && nt >= 5) {
                    if (ln ~ /-type[ \t]+SNIP/ || ln !~ /-type[ \t]+/) snips[t[4]] = 1
                }

                # Servers, Services, ServiceGroups & LB vServers (for StoreFront/DDC/Callback resolution)
                if (t[1]=="add" && t[2]=="server" && nt >= 4) srv_ip[t[3]] = t[4]
                if (t[1]=="add" && t[2]=="service" && nt >= 6) { svc_srv[t[3]]=t[4]; svc_proto[t[3]]=t[5]; svc_port[t[3]]=t[6] }
                if (t[1]=="bind" && t[2]=="serviceGroup" && nt >= 5 && t[4] !~ /^-/ && t[5] ~ /^[0-9]+$/) {
                    sg_mem[t[3]] = sg_mem[t[3]] (sg_mem[t[3]] ? "," : "") t[4] ":" t[5]
                }
                if (t[1]=="add" && t[2]=="lb" && t[3]=="vserver" && nt >= 6) {
                    lb_proto[t[4]]=t[5]; lb_ip[t[4]]=t[6]; lb_port[t[4]]=(nt>=7 && t[7] ~ /^[0-9]+$/)?t[7]:""
                    all_lb[t[4]]=1
                }
                if (t[1]=="bind" && t[2]=="lb" && t[3]=="vserver" && nt == 5 && t[5] !~ /^-/) {
                    lb_mem[t[4]] = lb_mem[t[4]] (lb_mem[t[4]] ? "," : "") t[5]
                }

                # Gateway VPN vServers
                if (t[1]=="add" && t[2]=="vpn" && t[3]=="vserver" && nt >= 6) {
                    vn = t[4]; vpn_vs[vn]=1; vpn_proto[vn]=t[5]; vpn_ip[vn]=t[6]
                    vpn_port[vn] = (nt>=7 && t[7] ~ /^[0-9]+$/) ? t[7] : "443"
                    vpn_ica[vn] = (ln ~ /-icaOnly[ \t]+ON/) ? "ON" : "OFF"
                    vpn_dtls[vn] = (ln ~ /-dtls[ \t]+ON/) ? "ON" : "OFF"
                    vpn_state[vn] = (ln ~ /-state[ \t]+DISABLED/) ? "DISABLED" : "ENABLED"
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-authnProfile") vpn_authp[vn] = t[i+1]
                        if (t[i]=="-Listenpolicy") vpn_lp[vn] = t[i+1]
                    }
                }
                if (t[1]=="disable" && t[2]=="vpn" && t[3]=="vserver" && nt >= 4) vpn_state[t[4]] = "DISABLED"

                # AuthnProfile -> AAA vServer
                if (t[1]=="add" && t[2]=="authentication" && t[3]=="authnProfile" && nt >= 4) {
                    for (i=5; i<nt; i++) if (t[i]=="-authnVsName") authp_vs[t[4]] = t[i+1]
                }

                # VPN nextHopServer (CTX132334 trap if not double-hop)
                if (t[1]=="add" && t[2]=="vpn" && t[3]=="nextHopServer" && nt >= 5) {
                    nexthop[++nh_n] = t[4] " (" t[5] ":" (nt>=6 ? t[6] : "?") ")"
                }

                # VPN Session Actions & Policies
                if (t[1]=="add" && t[2]=="vpn" && t[3]=="sessionAction" && nt >= 4) {
                    an = t[4]; sa_all[an]=1
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-wihome") sa_wi[an] = t[i+1]
                        else if (t[i]=="-ntDomain") sa_dom[an] = t[i+1]
                        else if (t[i]=="-SSO") sa_sso[an] = t[i+1]
                        else if (t[i]=="-ICAProxy") sa_ica[an] = t[i+1]
                        else if (t[i]=="-defaultAuthorizationAction") sa_auth[an] = t[i+1]
                        else if (t[i]=="-clientlessVpnMode") sa_cvpn[an] = t[i+1]
                    }
                }
                if (t[1]=="add" && t[2]=="vpn" && t[3]=="sessionPolicy" && nt >= 5) {
                    # Handles both classic (add vpn sessionPolicy name rule action) and advanced (-rule ... -action ...)
                    pn = t[4]; act = ""; rul = ""
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-action") act = t[i+1]
                        else if (t[i]=="-rule") rul = t[i+1]
                    }
                    if (rul == "" && nt >= 5 && t[5] !~ /^-/) rul = t[5]
                    if (act == "" && nt >= 6 && t[6] !~ /^-/) act = t[6]
                    sp_act[pn] = act
                    sp_rule[pn] = rul
                }

                # Bind VPN vServer (STA, Session Policy, PortalTheme, Auth Policy)
                if (t[1]=="bind" && t[2]=="vpn" && t[3]=="vserver" && nt >= 5) {
                    vn = t[4]
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-staServer") {
                            sta_n++; sta_vs[sta_n]=vn; sta_url[sta_n]=t[i+1]; vpn_sta_cnt[vn]++
                        } else if (t[i]=="-policy" || t[i]=="-policyName") {
                            pol = t[i+1]
                            nf = ""
                            for (j=5; j<nt; j++) if (t[j]=="-nextFactor") nf = t[j+1]
                            vpol_raw_n++; vpol_vn[vpol_raw_n]=vn; vpol_nm[vpol_raw_n]=pol; vpol_nf[vpol_raw_n]=nf
                        } else if (t[i]=="-portaltheme") {
                            vpn_theme[vn] = t[i+1]
                        }
                    }
                }

                # AAA / nFactor / LDAP / SAML / LoginSchema
                if (t[1]=="bind" && t[2]=="authentication" && (t[3]=="vserver" || t[3]=="policylabel") && nt >= 5) {
                    pol = ""; nf = ""
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-policyName" || t[i]=="-policy") pol = t[i+1]
                        if (t[i]=="-nextFactor") nf = t[i+1]
                    }
                    if (pol != "") {
                        tag = (t[3]=="vserver") ? "AAA" : "LABEL"
                        nfac[++nf_n] = tag ":" t[4] " -> " pol (nf ? " [nextFactor: " nf "]" : "")
                    }
                }
                if (t[1]=="add" && t[2]=="authentication" && t[3]=="ldapAction" && nt >= 4) {
                    ip=""; pt=""; st=""
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-serverIP" || t[i]=="-serverName") ip=t[i+1]
                        if (t[i]=="-serverPort") pt=t[i+1]
                        if (t[i]=="-secType") st=t[i+1]
                    }
                    ldap_act[++la_n] = t[4] "|" ip ":" (pt?pt:"389") "|" (st?st:"PLAINTEXT")
                }
                if (t[1]=="add" && t[2]=="authentication" && t[3]=="samlAction" && nt >= 4) {
                    sc=""; ic=""; rl=""
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-samlSigningCertName") { sc=t[i+1]; gw_certs[sc]="samlAction:" t[4] }
                        if (t[i]=="-samlIdPCertName")     { ic=t[i+1]; gw_certs[ic]="samlIdP:" t[4] }
                        if (t[i]=="-relaystateRule")      rl=t[i+1]
                    }
                    saml_act[++sm_n] = t[4] "|" sc "|" ic "|" (rl ? "SET" : "MISSING")
                }
                if (t[1]=="add" && t[2]=="authentication" && t[3]=="loginSchema" && nt >= 4) {
                    for (i=5; i<nt; i++) if (t[i]=="-authenticationSchema" && t[i+1] != "noschema") lsch[t[4]] = t[i+1]
                }

                # SSL certKey definitions, chains & bindings
                if (t[1]=="add" && t[2]=="ssl" && t[3]=="certKey" && nt >= 4) {
                    ck_def[t[4]] = 1
                    for (i=5; i<nt; i++) {
                        if (t[i]=="-cert") ck_file[t[4]] = t[i+1]
                        if (t[i]=="-key")  ck_key[t[4]]  = t[i+1]
                    }
                }
                if (t[1]=="link" && t[2]=="ssl" && t[3]=="certKey" && nt >= 5) ck_link[t[4]] = t[5]
                if (t[1]=="bind" && t[2]=="ssl" && t[3]=="vserver" && nt >= 5) {
                    vn = t[4]; ck = ""; is_sni = 0; is_ca = 0
                    for (i=5; i<=nt; i++) {
                        if (t[i]=="-certkeyName" && i < nt) ck = t[i+1]
                        if (t[i]=="-SNICert") is_sni = 1
                        if (t[i]=="-CA") is_ca = 1
                    }
                    if (ck != "" && !is_ca) {
                        vs_cert[vn] = vs_cert[vn] (vs_cert[vn] ? "," : "") ck (is_sni ? " [SNI]" : "")
                        vs_has_cert[vn] = 1
                        if (is_sni) vs_has_sni[vn] = 1
                        else vs_has_def[vn] = 1
                    }
                }
            }
            END {
                for (vi=1; vi<=vpol_raw_n; vi++) {
                    vn = vpol_vn[vi]; pol = vpol_nm[vi]; nf = vpol_nf[vi]
                    if (pol in sp_act) {
                        vpn_sp[vn] = vpn_sp[vn] (vpn_sp[vn] ? SUBSEP : "") pol " -> " sp_act[pol]
                        vpn_sp_tot[vn]++
                        if (tolower(sp_rule[pol]) ~ /referer/) vpn_sp_ref[vn]++
                        else vpn_sp_nonref[vn]++
                    } else {
                        nfac[++nf_n] = "VPN:" vn " -> " pol (nf ? " [nextFactor: " nf "]" : "")
                    }
                }
                printf "META|VER|%s\n", (ver ? ver : "Unknown")
                printf "META|NSIP|%s\n", (nsip ? nsip : "Unknown")
                for (s in snips) printf "SNIP|%s\n", s

                vc = 0
                for (v in vpn_vs) {
                    vc++
                    ap = (v in vpn_authp) ? vpn_authp[v] : ""
                    avs = (ap != "" && ap in authp_vs) ? authp_vs[ap] : ""
                    printf "VPN|%s|%s|%s:%s|%s|%s|%s|%s|%s|%d\n", v, vpn_state[v], vpn_ip[v], vpn_port[v], vpn_ica[v], vpn_dtls[v], (vpn_theme[v]?vpn_theme[v]:"Default"), avs, (vs_cert[v]?vs_cert[v]:"NONE"), vpn_sta_cnt[v]+0
                    if (vpn_state[v] != "DISABLED" && !(v in vs_has_cert)) printf "ISSUE_NS|Gateway vServer %s has NO SSL certificate bound\n", v
                    if (vpn_state[v] != "DISABLED" && (v in vs_has_sni) && !(v in vs_has_def)) printf "ISSUE_NS|Gateway vServer %s has -SNICert ONLY with no default fallback cert\n", v
                    if (vpn_state[v] != "DISABLED" && vpn_sta_cnt[v]+0 == 0) printf "ISSUE_NS|Active Gateway vServer %s has ZERO STA servers bound\n", v
                    if (vpn_state[v] != "DISABLED" && ap != "" && vpn_sp_tot[v]+0 > 0 && vpn_sp_ref[v]+0 == vpn_sp_tot[v]+0 && vpn_sp_nonref[v]+0 == 0) {
                        printf "ISSUE_NS|nFactor Session-Policy Gap on %s: uses -authnProfile (%s) with Referer-only sessionPolicy rules and NO catch-all fallback (causes post-auth Ica mode status is not okay)\n", v, ap
                    }
                    if (v in vs_cert) {
                        n = split(vs_cert[v], carr, ",")
                        for (i=1; i<=n; i++) {
                            c = carr[i]; sub(/ \[SNI\]$/, "", c)
                            gw_certs[c] = "vpn:" v
                        }
                    }
                    if (avs != "" && avs in vs_cert) {
                        n = split(vs_cert[avs], carr, ",")
                        for (i=1; i<=n; i++) {
                            c = carr[i]; sub(/ \[SNI\]$/, "", c)
                            gw_certs[c] = "aaa:" avs
                        }
                    }
                    if (v in vpn_sp) {
                        n = split(vpn_sp[v], sarr, SUBSEP)
                        for (i=1; i<=n; i++) printf "VPN_SP|%s|%s\n", v, sarr[i]
                    }
                }
                printf "META|VPN_CNT|%d\n", vc

                for (a in sa_all) {
                    printf "SA|%s|%s|%s|%s|%s|%s\n", a, (sa_wi[a]?sa_wi[a]:"-"), (sa_dom[a]?sa_dom[a]:"-"), (sa_sso[a]?sa_sso[a]:"OFF"), (sa_ica[a]?sa_ica[a]:"-"), (sa_auth[a]?sa_auth[a]:"-")
                }
                for (i=1; i<=sta_n; i++) printf "STA|%s|%s\n", sta_vs[i], sta_url[i]
                for (i=1; i<=nh_n; i++)  printf "NEXTHOP|%s\n", nexthop[i]

                # Find StoreFront / Callback / DDC / XML LB vServers & their backends
                for (l in all_lb) {
                    ll = tolower(l)
                    if (ll ~ /storefront|sf[_-]|^sf|callback|ddc|sta|xml|citrix|fas/) {
                        ep = lb_ip[l] (lb_port[l] ? ":" lb_port[l] : "")
                        bstr = ""
                        if (l in lb_mem) {
                            nm = split(lb_mem[l], marr, ",")
                            for (i=1; i<=nm; i++) {
                                obj = marr[i]
                                if (obj in svc_srv) {
                                    sip = (svc_srv[obj] in srv_ip) ? srv_ip[svc_srv[obj]] : svc_srv[obj]
                                    bstr = bstr (bstr ? ", " : "") sip ":" svc_port[obj]
                                } else if (obj in sg_mem) {
                                    nsg = split(sg_mem[obj], sgarr, ",")
                                    for (j=1; j<=nsg; j++) {
                                        split(sgarr[j], sp2, ":")
                                        sip = (sp2[1] in srv_ip) ? srv_ip[sp2[1]] : sp2[1]
                                        bstr = bstr (bstr ? ", " : "") sip ":" sp2[2]
                                    }
                                }
                            }
                        }
                        printf "SFLB|%s|%s|%s|%s|%s\n", l, lb_proto[l], ep, (bstr?bstr:"(no members)"), (vs_cert[l]?vs_cert[l]:"-")
                        if (l in vs_cert) {
                            n = split(vs_cert[l], carr, ",")
                            for (i=1; i<=n; i++) { c = carr[i]; sub(/ \[SNI\]$/, "", c); gw_certs[c] = "sf_lb:" l }
                        }
                    }
                }

                # Relevant Gateway/AAA/StoreFront/SAML certs + chain walk
                for (c in gw_certs) {
                    chain = c; cur = c; depth = 0
                    while ((cur in ck_link) && depth < 6) { cur = ck_link[cur]; chain = chain " -> " cur; depth++ }
                    linked = (chain != c) ? chain : "UNLINKED"
                    printf "GWCERT|%s|%s|%s|%s|%s\n", c, gw_certs[c], (ck_file[c]?ck_file[c]:""), (ck_key[c]?ck_key[c]:""), linked
                }

                for (i=1; i<=la_n; i++) printf "LDAP|%s\n", ldap_act[i]
                for (i=1; i<=sm_n; i++) printf "SAML|%s\n", saml_act[i]
                for (ls in lsch)        printf "LSCH|%s|%s\n", ls, lsch[ls]
                for (i=1; i<=nf_n && i<=25; i++) printf "NFAC|%s\n", nfac[i]
            }
        ' "$CONF" 2>/dev/null)

        local ns_ver nsip vpn_cnt
        ns_ver=$(echo "$parsed"  | awk -F'|' '$1=="META" && $2=="VER" {print $3; exit}')
        nsip=$(echo "$parsed"    | awk -F'|' '$1=="META" && $2=="NSIP" {print $3; exit}')
        vpn_cnt=$(echo "$parsed" | awk -F'|' '$1=="META" && $2=="VPN_CNT" {print $3; exit}')
        vpn_cnt=${vpn_cnt:-0}

        local snips_list
        snips_list=$(echo "$parsed" | awk -F'|' '$1=="SNIP" {print $2}' | sort -u | tr '\n' ',' | sed 's/,$//')

        if [ "${_NS_MULTI_CONF_MODE:-0}" != "1" ] && type _ns_report_header >/dev/null 2>&1; then
            echo ""
            _ns_report_header "07 GATEWAY <-> CVAD BOUNDARY PROOF (nsgw / nscvad)" "${FILTER:+FILTER=$FILTER}${FILTER:-STANDARD}"
        fi
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  NETSCALER GATEWAY <-> CVAD BOUNDARY AUDIT REPORT [$BTYPE]${FILTER:+ | Filter: $FILTER}\e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        echo "  Bundle / Target : $BNAME"
        echo "  Config Source   : $CONF"
        echo "  Firmware Build  : $ns_ver"
        echo "  NSIP / SNIPs    : NSIP=$nsip | SNIPs=${snips_list:-None in ns.conf}"
        echo "  Appliance Time  : $(_ns_get_tz "$BROOT")"
        echo "  Generated At    : $(date '+%Y-%m-%d %H:%M:%S %Z')"

        # Collect static NS-side issues from awk
        while IFS='|' read -r _ imsg; do
            [ -n "$imsg" ] && ns_issues+=("$imsg")
        done < <(echo "$parsed" | grep "^ISSUE_NS|")

        # ====================================================================
        # SECTION 1: GATEWAY VSERVERS, SESSION ACTIONS & STOREFRONT FLOWS
        # ====================================================================
        echo -e "\n\e[1;36m[1. Gateway vServers, Session Actions & StoreFront Backends]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        if [ "$vpn_cnt" -eq 0 ]; then
            echo " -> No 'add vpn vserver' definitions found in $CONF."
        else
            local gw_vips_csv=""
            while IFS='|' read -r _ vn vst vep vica vdtls vth vavs vcerts vstac; do
                [ -z "$vn" ] && continue
                gw_vips_csv="${gw_vips_csv}${gw_vips_csv:+, }${vn} (${vep})"
                echo -e "  \e[1m[VPN vServer]\e[0m $vn ($vep) | State=$vst | ICAOnly=$vica | DTLS(EDT)=$vdtls | STAs=$vstac"
                echo "                Theme=$vth | AuthnVS=${vavs:-Direct/Classic} | Certs=$vcerts"
                local sp_lines
                sp_lines=$(echo "$parsed" | awk -F'|' -v v="$vn" '$1=="VPN_SP" && $2==v {print "                SessionPol: " $3}')
                [ -n "$sp_lines" ] && echo "$sp_lines"
            done < <(echo "$parsed" | grep "^VPN|")

            local sa_lines
            sa_lines=$(echo "$parsed" | grep "^SA|")
            if [ -n "$sa_lines" ]; then
                echo -e "\n  [VPN Session Actions (StoreFront URL, SSO Domain & ICAProxy)]:"
                while IFS='|' read -r _ san swi sdom ssso sica sauth; do
                    [ -z "$san" ] && continue
                    echo "    - $san | SSO=$ssso | Domain=$sdom | ICAProxy=$sica | Auth=$sauth"
                    echo "      StoreFront/WIHome: $swi"
                    if [ "$ssso" != "ON" ] && [ "$swi" != "-" ]; then
                        ns_issues+=("SessionAction '$san' has SSO=$ssso with StoreFront URL configured")
                    fi
                done <<< "$sa_lines"
            fi

            local nh_lines
            nh_lines=$(echo "$parsed" | awk -F'|' '$1=="NEXTHOP" {print $2}')
            if [ -n "$nh_lines" ]; then
                echo -e "\n  \e[33m[WARNING] vpn nextHopServer configured (verify double-hop; breaks STA on single-hop per CTX132334):\e[0m"
                echo "$nh_lines" | sed 's/^/    - /'
                ns_issues+=("vpn nextHopServer configured -- can mark STAs DOWN if not a double-hop deployment")
            fi
            if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ] && grep -qiE "Backend DTLS 1\.2:[[:space:]]*DISABLED" "$SHOWCMDS" 2>/dev/null; then
                echo -e "\n  \e[33m[WARNING] Backend DTLS 1.2: DISABLED in showcmds.txt (external HDX EDT falls back to TCP on modern SSL VDAs)\e[0m"
                ns_issues+=("Backend DTLS 1.2 is DISABLED in showcmds.txt (external HDX EDT falls back to TCP on modern SSL VDAs)")
            fi
        fi

        local sflb_lines
        sflb_lines=$(echo "$parsed" | grep "^SFLB|")
        if [ -n "$sflb_lines" ]; then
            echo -e "\n  [StoreFront / Callback / DDC / XML Load Balancing VIPs]:"
            while IFS='|' read -r _ ln lpr lep lmem lcert; do
                echo "    - $ln [$lpr] ($lep) -> Backends: $lmem | Cert: $lcert"
            done <<< "$sflb_lines"
        fi

        # ====================================================================
        # SECTION 2: STA (SECURE TICKET AUTHORITY) BINDINGS & LIVE STATUS
        # ====================================================================
        echo -e "\n\e[1;36m[2. STA (Secure Ticket Authority) Bindings & Live UP/DOWN Health]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        local sta_cfg_lines
        sta_cfg_lines=$(echo "$parsed" | grep "^STA|")
        if [ -n "$sta_cfg_lines" ]; then
            echo "  [Configured STA Bindings (ns.conf -- must match StoreFront character-for-character)]:"
            while IFS='|' read -r _ sv surl; do
                [ -z "$surl" ] && continue
                local sta_note=""
                echo "$surl" | grep -qiE '^http://' && sta_note=" [HTTP/80]"
                echo "$surl" | grep -qiE '^https://' && sta_note=" [HTTPS/443]"
                echo "    - [$sv] $surl$sta_note"
            done <<< "$sta_cfg_lines"
        else
            echo "  -> No -staServer bindings found in ns.conf."
        fi

        local live_sta_up=0 live_sta_down=0
        if [ -n "$SHOWCMDS" ] && [ -r "$SHOWCMDS" ]; then
            echo -e "\n  [Live STA Status from showcmds.txt]:"
            local sta_live
            sta_live=$(awk '
                BEGIN { in_vpn=0 }
                /^(>|exec:[ \t]*)?[ \t]*show vpn (vserver|sta)/ { in_vpn=1; next }
                in_vpn && (/^exec:/ || /^>/) { in_vpn=0 }
                in_vpn && tolower($0) ~ /sta server:|sta.*(up|down)|auth id:/ { gsub(/\r/, ""); print }
            ' "$SHOWCMDS" 2>/dev/null)
            if [ -n "$sta_live" ]; then
                echo "$sta_live" | head -n 30 | sed 's/^/    /'
                live_sta_up=$(echo "$sta_live" | grep -icE 'STA Server:.*UP|State:[[:space:]]*UP|[[:space:]]UP([[:space:]]|$)' 2>/dev/null | awk '{s+=$1} END {print s+0}')
                live_sta_down=$(echo "$sta_live" | grep -icE 'STA Server:.*DOWN|State:[[:space:]]*DOWN|[[:space:]]DOWN([[:space:]]|$)' 2>/dev/null | awk '{s+=$1} END {print s+0}')
                if [ "${live_sta_down:-0}" -gt 0 ]; then
                    echo -e "\e[31m  -> [CRITICAL] $live_sta_down STA Server entry(ies) marked DOWN in showcmds.txt!\e[0m"
                    cvad_signals+=("$live_sta_down STA Server(s) marked DOWN in showcmds.txt (check DDC Broker/XML service, port 80/443 firewall, DNS & cert)")
                elif [ "${live_sta_up:-0}" -gt 0 ]; then
                    echo -e "\e[32m  -> Live STA Check: $live_sta_up STA Server(s) UP, 0 DOWN.\e[0m"
                fi
            else
                echo "    -> No 'show vpn vserver' / 'show vpn sta' STA lines found in showcmds.txt."
            fi
        fi

        # ====================================================================
        # SECTION 3: GATEWAY, AAA, STOREFRONT & SAML CERTIFICATES
        # ====================================================================
        echo -e "\n\e[1;36m[3. Gateway, AAA, StoreFront & SAML SSL Certificates]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        local gwcert_lines
        gwcert_lines=$(echo "$parsed" | grep "^GWCERT|")
        local cert_block=""
        if [ -n "$SHOWCMDS" ] && grep -qi "show ssl certKey" "$SHOWCMDS" 2>/dev/null; then
            cert_block=$(_ns_showcmd_section "$SHOWCMDS" "show ssl certKey")
        fi

        if [ -z "$gwcert_lines" ]; then
            echo "  -> No Gateway/AAA/StoreFront/SAML certificates found in ns.conf."
        else
            local cert_ok_cnt=0 cert_bad_cnt=0
            while IFS='|' read -r _ cn cuse cfile kfile cchain; do
                [ -z "$cn" ] && continue
                local cstat="Config-only (no showcmds/ssl dir)"
                local is_bad=0

                if [ -n "$cert_block" ]; then
                    local live_st
                    live_st=$(echo "$cert_block" | awk -v tgt="$cn" '
                        /^[ \t]*([0-9]+\)[ \t]*)?Name:/ { gsub(/.*Name:[ \t]*/, ""); gsub(/\r/, ""); cur=$0; next }
                        /Ocsp Response Status:/ { next }
                        /^[ \t]*Status:/ && cur == tgt { gsub(/^[ \t]*/, ""); gsub(/\r/, ""); print $0; exit }
                    ')
                    if [ -n "$live_st" ]; then
                        cstat="$live_st"
                        if echo "$live_st" | grep -qi "Expired"; then
                            is_bad=1
                            ns_issues+=("EXPIRED Gateway/CVAD certKey '$cn' (used by $cuse): $live_st")
                        fi
                    fi
                elif [ -n "$cfg_dir" ] && [ -d "$cfg_dir/ssl" ] && _have openssl && [ -n "$cfile" ]; then
                    local cpath="$cfile"
                    [[ "$cpath" != /* ]] && cpath="$cfg_dir/ssl/$cfile"
                    [ ! -r "$cpath" ] && [ -r "$cfg_dir/ssl/$(basename "$cfile")" ] && cpath="$cfg_dir/ssl/$(basename "$cfile")"
                    if [ ! -r "$cpath" ]; then
                        cstat="MISSING FILE ($cfile)"
                        is_bad=1
                        ns_issues+=("Missing cert file '$cfile' for certKey '$cn' ($cuse)")
                    else
                        local endd
                        endd=$(openssl x509 -in "$cpath" -noout -enddate 2>/dev/null | cut -d= -f2)
                        if ! openssl x509 -in "$cpath" -noout -checkend 0 >/dev/null 2>&1; then
                            cstat="EXPIRED ($endd)"
                            is_bad=1
                            ns_issues+=("EXPIRED certKey '$cn' ($cuse) verified via openssl: $endd")
                        elif ! openssl x509 -in "$cpath" -noout -checkend 2592000 >/dev/null 2>&1; then
                            cstat="EXPIRING <30d ($endd)"
                        else
                            cstat="VALID (Expires: $endd)"
                        fi
                        if [ -n "$kfile" ]; then
                            local kpath="$kfile"
                            [[ "$kpath" != /* ]] && kpath="$cfg_dir/ssl/$kfile"
                            [ ! -r "$kpath" ] && [ -r "$cfg_dir/ssl/$(basename "$kfile")" ] && kpath="$cfg_dir/ssl/$(basename "$kfile")"
                            if [ -r "$kpath" ]; then
                                local cp kp
                                cp=$(openssl x509 -in "$cpath" -noout -pubkey 2>/dev/null | tr -d '\r\n')
                                kp=$(openssl pkey -in "$kpath" -pubout 2>/dev/null | tr -d '\r\n')
                                if [ -n "$cp" ] && [ -n "$kp" ] && [ "$cp" != "$kp" ]; then
                                    cstat="$cstat | [KEY MISMATCH!]"
                                    is_bad=1
                                    ns_issues+=("Cert/key mismatch on '$cn' ($cuse) verified via openssl")
                                fi
                            fi
                        fi
                    fi
                fi

                if [ "$is_bad" -eq 1 ]; then
                    cert_bad_cnt=$((cert_bad_cnt + 1))
                    echo -e "\e[31m  [FAIL] $cn ($cuse) -> $cstat\e[0m"
                else
                    cert_ok_cnt=$((cert_ok_cnt + 1))
                    echo -e "  [OK]   $cn ($cuse) -> $cstat"
                fi
                if [ "$cchain" = "UNLINKED" ]; then
                    echo -e "\e[33m         Chain: NOT LINKED (verify intermediate cert -- breaks browsers, Workspace App & StoreFront Callback!)\e[0m"
                    ns_issues+=("CertKey '$cn' ($cuse) has no 'link ssl certKey' intermediate chain")
                else
                    echo "         Chain: $cchain"
                fi
            done <<< "$gwcert_lines"
        fi

        if type _ns_ssl_tls_matrix >/dev/null 2>&1; then
            local gw_tls_rows
            gw_tls_rows=$(_ns_ssl_tls_matrix "" "$CONF" "$SHOWCMDS" 2>/dev/null | grep -E '^(VPN_VS|AUTHENTICATION_VS|LB_VS|SVC|SG)\|' | head -n 12)
            if [ -n "$gw_tls_rows" ]; then
                echo -e "\n  [Effective TLS Versions (3-Tier Resolver: Live -> Profile -> Default -> Legacy)]:"
                echo "$gw_tls_rows" | awk -F'|' '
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
                    BEGIN { w1=0; w2=0; w4=0; n=0 }
                    {
                        n++
                        r1[n] = short_role($1); r2[n] = trunc($2, 32); r3[n] = trunc($3, 32); r4[n] = $4; r7[n] = $7
                        if (length(r1[n]) > w1) w1 = length(r1[n])
                        if (length(r2[n]) > w2) w2 = length(r2[n])
                        if (length(r4[n]) > w4) w4 = length(r4[n])
                    }
                    END {
                        fmt = sprintf("    %%-%ds  %%-%ds | TLS=%%-%ds | Profile=%%s (%%s)\n", w1, w2, w4)
                        for (i = 1; i <= n; i++) printf fmt, r1[i], r2[i], r4[i], r3[i], r7[i]
                    }
                '
            fi
        fi

        # ====================================================================
        # SECTION 4: AAA / NFACTOR / SAML / LDAP & CLOCK SYNC
        # ====================================================================
        echo -e "\n\e[1;36m[4. AAA / nFactor / SAML / LDAP & Clock Sync Readiness]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        local ldap_l saml_l nfac_l
        ldap_l=$(echo "$parsed" | grep "^LDAP|")
        saml_l=$(echo "$parsed" | grep "^SAML|")
        nfac_l=$(echo "$parsed" | awk -F'|' '$1=="NFAC" {print $2}')

        if [ -n "$ldap_l" ]; then
            echo "  [LDAP Actions]:"
            while IFS='|' read -r _ ln lep lsec; do
                echo "    - $ln -> $lep (secType=$lsec)"
                if [ "$lsec" = "PLAINTEXT" ] && ! echo "$lep" | grep -q ":636$"; then
                    ns_issues+=("LDAP action '$ln' uses PLAINTEXT ($lep) instead of LDAPS/TLS")
                fi
            done <<< "$ldap_l"
        fi
        if [ -n "$saml_l" ]; then
            echo "  [SAML Actions]:"
            while IFS='|' read -r _ sn ssc sic srl; do
                echo "    - $sn | SigningCert=${ssc:-MISSING} | IdPCert=${sic:-MISSING} | relaystateRule=$srl"
                [ -z "$ssc" ] && ns_issues+=("SAML action '$sn' missing -samlSigningCertName")
                [ "$srl" = "MISSING" ] && ns_issues+=("SAML action '$sn' missing -relaystateRule (breaks SAML post-CVE hardening)")
            done <<< "$saml_l"
        fi
        if [ -n "$nfac_l" ]; then
            echo "  [nFactor Policy Bindings]:"
            echo "$nfac_l" | sed 's/^/    /'
        fi
        if [ -n "$cfg_dir" ] && [ -d "$cfg_dir/loginschema" ]; then
            while IFS='|' read -r _ lsn lsf; do
                [ -z "$lsf" ] && continue
                local bxml="${lsf##*/}"
                if ! find "$cfg_dir/loginschema" -maxdepth 3 -type f -name "$bxml" 2>/dev/null | grep -q .; then
                    echo -e "\e[31m  [MISSING XML] LoginSchema '$lsn' references missing file: $lsf\e[0m"
                    ns_issues+=("Missing LoginSchema XML '$lsf' referenced by '$lsn'")
                fi
            done < <(echo "$parsed" | grep "^LSCH|")
        fi

        # NTP clock-step check (clock skew breaks SAML/Kerberos/STA tickets)
        if [ -d "$BROOT/var/log" ]; then
            local ntp_f=() nf
            while IFS= read -r nf; do [ -n "$nf" ] && ntp_f+=("$nf"); done < <(_ns_collect_logs "$BROOT/var/log" 2 "ntpd.log")
            if [ ${#ntp_f[@]} -gt 0 ]; then
                local ntp_bad
                ntp_bad=$(LC_ALL=C zgrep -HinE "clock_step|no_sys_peer|spike_detect" "${ntp_f[@]}" 2>/dev/null | LC_ALL=C sed 's|^/[^:]*/||' | tail -n 5)
                if [ -n "$ntp_bad" ]; then
                    echo -e "\e[33m  [Clock Skew / NTP Alerts (breaks SAML/Kerberos/STA)]:\e[0m"
                    echo "$ntp_bad" | sed 's/^/    /'
                    ns_issues+=("NTP clock_step / no_sys_peer detected in ntpd.log* (can break SAML/STA)")
                fi
            fi
        fi

        if [ "${_NS_MULTI_CONF_MODE:-0}" = "1" ]; then
            echo ""
            return 0
        fi

        # ====================================================================
        # SECTION 5: LAUNCH-STAGE LOG FORENSICS (NEWEST LOGS, CHRONOLOGICAL)
        # ====================================================================
        echo -e "\n\e[1;36m[5. Gateway & CVAD Launch-Stage Log Forensics]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        local auth_ok_cnt=0 auth_fail_cnt=0 sf_http_cnt=0 sf_5xx_cnt=0 sta_err_cnt=0 ica_start_cnt=0 ica_err_cnt=0 mon_flap_cnt=0

        if [ ! -d "$BROOT/var/log" ]; then
            echo " -> No var/log directory present ($BTYPE -- static config/backup mode)."
        else
            _ns_spin_start "nsgw: scanning newest ns.log*, nsvpn.log*, httperror-vpn.log* & notice.log*"
            local nsl_f=() vpn_f=() http_f=() not_f=() f
            while IFS= read -r f; do [ -n "$f" ] && nsl_f+=("$f"); done  < <(_ns_collect_logs "$BROOT/var/log" 3 "ns.log")
            while IFS= read -r f; do [ -n "$f" ] && vpn_f+=("$f"); done  < <(_ns_collect_logs "$BROOT/var/log" 3 "ns.log" "nsvpn.log")
            while IFS= read -r f; do [ -n "$f" ] && http_f+=("$f"); done < <(_ns_collect_logs "$BROOT/var/log" 3 "httperror-vpn.log" "httperror.log" "httpaccess-vpn.log")
            while IFS= read -r f; do [ -n "$f" ] && not_f+=("$f"); done  < <(_ns_collect_logs "$BROOT/var/log" 3 "notice.log")

            # Single-pass awk across ns.log* / nsvpn.log* (Stages A, B reqs, C, D + Escalation Signatures)
            local http_401_cnt=0 oauth_b64_cnt=0 saml_own_cnt=0 ica_gap_cnt=0 dht_drop_cnt=0 skip143_cnt=0
            if [ ${#vpn_f[@]} -gt 0 ]; then
                local st_parsed
                st_parsed=$(LC_ALL=C zcat -f "${vpn_f[@]}" 2>/dev/null | LC_ALL=C cut -c1-450 | LC_ALL=C awk -v flt="$FILTER" '
                    BEGIN { ok=0; fail=0; sfreq=0; stac=0; icas=0; icac=0; ob64=0; sown=0; igap=0; dhtd=0; s143=0; lflt=tolower(flt) }
                    {
                        low = tolower($0)
                        if (lflt != "" && index(low, lflt) == 0) next
                        is_cmd = (index($0, "CMD_EXECUTED") > 0)
                        if ($0 ~ /SSLVPN LOGIN|Succeeded policy|AAA LOGIN /) ok++
                        if (!is_cmd && $0 ~ /LOGIN_FAILED|SAML.*FAIL|LDAP.*FAIL|EPA_FAIL/) {
                            fail++; fbuf[(fail-1)%8+1] = substr($0, 1, 280)
                        }
                        if (!is_cmd && low ~ /oauth:[ \t]*base64 decode of state failed/) {
                            ob64++; obuf[(ob64-1)%4+1] = substr($0, 1, 280)
                        }
                        if (!is_cmd && low ~ /not authorized to access session created by/) {
                            sown++; ownbuf[(sown-1)%4+1] = substr($0, 1, 280)
                        }
                        if (!is_cmd && (low ~ /ica mode status is not okay/ || low ~ /wi_server is either down/)) {
                            igap++; gbuf[(igap-1)%4+1] = substr($0, 1, 280)
                        }
                        if ($0 ~ /SSLVPN HTTPREQUEST.*(\/Citrix\/|SSO is ON)/) sfreq++
                        if (!is_cmd && low ~ /sta[ _-].*(fail|error|invalid|timeout|timed out|down|unable|not found|mismatch|reject|could not)|ticket.*(fail|invalid|expired|error)|ctxsta/) {
                            stac++; sbuf[(stac-1)%12+1] = substr($0, 1, 280)
                        }
                        if ($0 ~ /ICASTART|ICA_START/ || low ~ /ica.*(established|connected)/) icas++
                        if (!is_cmd && low ~ /skip code \[143\]/) {
                            s143++
                            next
                        }
                        if (!is_cmd && low ~ /dropping connection .* for dht reconnect block/) {
                            dhtd++; icac++; ibuf[(icac-1)%10+1] = substr($0, 1, 280)
                            next
                        }
                        if (!is_cmd && low ~ /(ica|cgp|edt|dtls|vda|2598|1494).*(fail|error|reset|timeout|timed out|drop|refused|abort|disconnect)/) {
                            icac++; ibuf[(icac-1)%10+1] = substr($0, 1, 280)
                        }
                    }
                    END {
                        printf "CNT|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d\n", ok, fail, sfreq, stac, icas, icac, ob64, sown, igap, dhtd, s143
                        st = (fail>8) ? fail-7 : 1; for (i=st; i<=fail; i++) printf "A|%s\n", fbuf[(i-1)%8+1]
                        st = (ob64>4) ? ob64-3 : 1; for (i=st; i<=ob64; i++) printf "OB64|%s\n", obuf[(i-1)%4+1]
                        st = (sown>4) ? sown-3 : 1; for (i=st; i<=sown; i++) printf "SOWN|%s\n", ownbuf[(i-1)%4+1]
                        st = (igap>4) ? igap-3 : 1; for (i=st; i<=igap; i++) printf "IGAP|%s\n", gbuf[(i-1)%4+1]
                        st = (stac>12) ? stac-11 : 1; for (i=st; i<=stac; i++) printf "C|%s\n", sbuf[(i-1)%12+1]
                        st = (icac>10) ? icac-9 : 1; for (i=st; i<=icac; i++) printf "D|%s\n", ibuf[(i-1)%10+1]
                    }
                ')
                IFS='|' read -r _ auth_ok_cnt auth_fail_cnt sf_http_cnt sta_err_cnt ica_start_cnt ica_err_cnt oauth_b64_cnt saml_own_cnt ica_gap_cnt dht_drop_cnt skip143_cnt <<< "$(echo "$st_parsed" | grep '^CNT|' | head -n 1)"
                auth_ok_cnt=${auth_ok_cnt:-0}; auth_fail_cnt=${auth_fail_cnt:-0}; sf_http_cnt=${sf_http_cnt:-0}
                sta_err_cnt=${sta_err_cnt:-0}; ica_start_cnt=${ica_start_cnt:-0}; ica_err_cnt=${ica_err_cnt:-0}
                oauth_b64_cnt=${oauth_b64_cnt:-0}; saml_own_cnt=${saml_own_cnt:-0}; ica_gap_cnt=${ica_gap_cnt:-0}
                dht_drop_cnt=${dht_drop_cnt:-0}; skip143_cnt=${skip143_cnt:-0}

                echo "  [Stage A: Authentication]  Successes: $auth_ok_cnt | Failures: $auth_fail_cnt"
                if [ "$auth_fail_cnt" -gt 0 ]; then
                    echo "$st_parsed" | awk -F'|' '$1=="A" { sub(/^A\|/, ""); print "    " $0 }'
                    ns_issues+=("$auth_fail_cnt AAA/Gateway authentication failure(s) in recent ns.log*")
                fi
                if [ "$oauth_b64_cnt" -gt 0 ]; then
                    echo -e "\e[31m  [OAuth State Interop]      OAUTH: base64 decode of state failed ($oauth_b64_cnt hit(s) -- IdP URL-safe vs standard Base64 state padding mismatch)\e[0m"
                    echo "$st_parsed" | awk -F'|' '$1=="OB64" { sub(/^OB64\|/, ""); print "    " $0 }'
                    ns_issues+=("OAuth state Base64 decode failure ($oauth_b64_cnt hit(s) -- IdP state URL-encoding / padding interop)")
                fi
                if [ "$saml_own_cnt" -gt 0 ]; then
                    echo -e "\e[31m  [SAML authnProfile Owner]  Session owner mismatch ($saml_own_cnt hit(s) -- verify -authnProfile / -authnVsName binding)\e[0m"
                    echo "$st_parsed" | awk -F'|' '$1=="SOWN" { sub(/^SOWN\|/, ""); print "    " $0 }'
                    ns_issues+=("SAML wrong authnProfile owner: 'not authorized to access session created by' ($saml_own_cnt hit(s))")
                fi
                if [ "$ica_gap_cnt" -gt 0 ]; then
                    echo -e "\e[33m  [nFactor Session Gap]      'Ica mode status is not okay' / 'wi_server is either down' ($ica_gap_cnt hit(s) -- check post-auth sessionPolicy match)\e[0m"
                    echo "$st_parsed" | awk -F'|' '$1=="IGAP" { sub(/^IGAP\|/, ""); print "    " $0 }'
                    ns_issues+=("Post-auth sessionPolicy / WIHome failure ($ica_gap_cnt hit(s): 'Ica mode status is not okay' / wi_server down)")
                fi
            fi

            # Stage B: StoreFront SSO & HTTP 5xx separated from normal NTLM/Negotiate 401/403 (FP-06)
            local http_5xx=""
            if [ ${#http_f[@]} -gt 0 ]; then
                http_5xx=$(LC_ALL=C zcat -f "${http_f[@]}" 2>/dev/null | LC_ALL=C cut -c1-450 | LC_ALL=C grep -iE ' 50[0-9] ' | LC_ALL=C grep -i -- "${FILTER:-.}" | tail -n 10)
                [ -n "$http_5xx" ] && sf_5xx_cnt=$(echo "$http_5xx" | wc -l | tr -d ' ')
                http_401_cnt=$(LC_ALL=C zcat -f "${http_f[@]}" 2>/dev/null | LC_ALL=C cut -c1-450 | LC_ALL=C grep -i -- "${FILTER:-.}" | LC_ALL=C grep -cE ' (401|403) ' 2>/dev/null | awk '{s+=$1} END {print s+0}')
            fi
            echo "  [Stage B: StoreFront SSO]  Gateway->SF Requests Logged: $sf_http_cnt | HTTP 5xx: $sf_5xx_cnt | HTTP 401/403 (incl. normal NTLM/Auth): $http_401_cnt"
            if [ -n "$http_5xx" ]; then
                echo "$http_5xx" | sed 's/^/    /'
                cvad_signals+=("StoreFront/HTTP 5xx errors logged in httperror*.log* ($sf_5xx_cnt recent line(s))")
            fi

            echo "  [Stage C: STA Validation]  STA Ticket Errors/Failures: $sta_err_cnt"
            if [ "$sta_err_cnt" -gt 0 ]; then
                echo "$st_parsed" | awk -F'|' '$1=="C" { sub(/^C\|/, ""); print "    " $0 }'
                cvad_signals+=("STA ticket validation/communication errors detected in ns.log*/nsvpn.log* (check StoreFront vs Gateway STA list & DDC Broker/XML)")
            fi

            local d_extra=""
            [ "$dht_drop_cnt" -gt 0 ] && d_extra="${d_extra} (DHT Reconnect Drops: $dht_drop_cnt)"
            [ "$skip143_cnt" -gt 0 ]  && d_extra="${d_extra} | Benign Skip Code [143]: $skip143_cnt"
            echo "  [Stage D: ICA / VDA Path]  ICA Starts Logged: $ica_start_cnt | ICA/VDA/EDT Failure Lines: ${ica_err_cnt}${d_extra}"
            if [ "$dht_drop_cnt" -gt 0 ]; then
                echo -e "\e[31m    -> [HDX Reconnect Drop] $dht_drop_cnt 'Dropping Connection ... for dht reconnect block' hit(s) (real HDX session-reliability reconnect drop!)\e[0m"
                ns_issues+=("HDX DHT reconnect block drops detected ($dht_drop_cnt hit(s) in ns.log*/nsvpn.log*)")
            fi
            if [ "$skip143_cnt" -gt 0 ] && [ "$ica_err_cnt" -eq 0 ]; then
                echo "    -> [INFO] Skip Code [143] ($skip143_cnt hit(s)) is a benign analytics skip (NOT a traffic/HDX drop)."
            fi
            if [ "$ica_err_cnt" -gt 0 ]; then
                echo "$st_parsed" | awk -F'|' '$1=="D" { sub(/^D\|/, ""); print "    " $0 }'
                cvad_signals+=("ICA/HDX/VDA connection failures logged past Gateway (check SNIP->VDA firewall TCP 1494/2598, UDP 443 & VDA PortICA)")
            fi

            # Stage E: StoreFront / DDC / STA Monitor Flaps
            local mon_hits=""
            if [ ${#not_f[@]} -gt 0 ]; then
                mon_hits=$(LC_ALL=C zgrep -HinE 'EVENT DEVICE(UP|DOWN)|MON_PROBE|MONITOR_FAILURE' "${not_f[@]}" 2>/dev/null | LC_ALL=C grep -iE 'storefront|sf|ddc|sta|xml|callback|citrix|vda|fas' | LC_ALL=C sed 's|^/[^:]*/||' | cut -c1-300 | tail -n 8)
                [ -n "$mon_hits" ] && mon_flap_cnt=$(echo "$mon_hits" | wc -l | tr -d ' ')
            fi
            echo "  [Stage E: Backend Probes]  StoreFront/DDC/STA Monitor Flaps: $mon_flap_cnt"
            if [ -n "$mon_hits" ]; then
                echo "$mon_hits" | sed 's/^/    /'
                cvad_signals+=("Backend StoreFront/DDC/STA monitor flaps observed in notice.log*")
            fi

            # Bonus: vpndebug.log*, portaltheme.log (in support bundles) & ns-sftrust.cert (in Full Backups)
            local vpndbg_f="" vf_cand
            while IFS= read -r vf_cand; do
                if [ -n "$vf_cand" ] && [ -s "$vf_cand" ]; then vpndbg_f="$vf_cand"; break; fi
            done < <(_ns_list_rotated_logs "$BROOT/var/log" "vpndebug.log" 2)
            if [ -n "$vpndbg_f" ]; then
                echo -e "\n  [Bonus: Deep Gateway Debug ($vpndbg_f)]:"
                LC_ALL=C zgrep -ihE 'error|fail|sta|ica|sso|storefront|ticket|timeout|reset' "$vpndbg_f" 2>/dev/null | LC_ALL=C grep -i -- "${FILTER:-.}" | tail -n 8 | sed 's/^/    /'
            fi
            if [ -s "$BROOT/var/log/portaltheme.log" ]; then
                local pt_err
                pt_err=$(grep -iE 'error|fail|missing|corrupt|unable' "$BROOT/var/log/portaltheme.log" 2>/dev/null | tail -n 5)
                if [ -n "$pt_err" ]; then
                    echo -e "\n  [Bonus: RfWebUI / Portal Theme Errors (var/log/portaltheme.log)]:"
                    echo "$pt_err" | sed 's/^/    /'
                    ns_issues+=("Portal theme / RfWebUI errors logged in var/log/portaltheme.log")
                fi
            fi
            if [ -s "$BROOT/nsconfig/ssl/ns-sftrust.cert" ] && _have openssl; then
                if ! openssl x509 -in "$BROOT/nsconfig/ssl/ns-sftrust.cert" -noout -checkend 0 >/dev/null 2>&1; then
                    echo -e "\e[31m  [CRITICAL] Built-in StoreFront trust cert nsconfig/ssl/ns-sftrust.cert is EXPIRED! [Full Backup]\e[0m"
                    ns_issues+=("Built-in StoreFront trust cert ns-sftrust.cert is EXPIRED")
                fi
            fi
            # Bonus: check if aaad.debug was captured in bundle
            local aaad_f
            aaad_f=$(find "$BROOT" -maxdepth 3 -type f -name "aaad.debug*" 2>/dev/null | head -n 1)
            if [ -n "$aaad_f" ] && [ -s "$aaad_f" ]; then
                echo -e "\n  [Bonus: Captured aaad.debug Highlights ($aaad_f)]:"
                grep -iE 'accept|reject|fail|error|bind|ldap|saml|radius' "$aaad_f" 2>/dev/null | grep -i -- "${FILTER:-.}" | tail -n 10 | sed 's/^/    /'
            fi
            _ns_spin_stop
        fi

        # If auth succeeded & zero NetScaler-side config/cert bugs exist, highlight boundary clean
        if [ ${#ns_issues[@]} -eq 0 ] && [ "$vpn_cnt" -gt 0 ] && [ "${auth_ok_cnt:-0}" -gt 0 ]; then
            cvad_signals+=("Gateway login succeeded ($auth_ok_cnt hit(s)) with zero NetScaler cert/config defects -- focus next on StoreFront Delivery Services log, Studio Access Control, STA & SNIP->VDA firewall")
        fi

        # ====================================================================
        # SECTION 6: AUTOMATED BOUNDARY VERDICT
        # ====================================================================
        echo -e "\n\e[1m================================================================================\e[0m"
        echo -e "\e[1m  [6. GATEWAY <-> CVAD BOUNDARY VERDICT] \e[0m"
        echo -e "\e[1m================================================================================\e[0m"
        if [ ${#ns_issues[@]} -eq 0 ]; then
            echo -e "\e[32m  [NETSCALER GATEWAY SIDE: CLEAN] Zero Gateway config, STA-binding, cert, or AAA posture blockers found.\e[0m"
        else
            echo -e "\e[31m  [NETSCALER-SIDE ITEMS TO RESOLVE / VERIFY FIRST (${#ns_issues[@]})]:\e[0m"
            local it
            for it in "${ns_issues[@]}"; do echo "    - $it"; done
        fi

        if [ ${#cvad_signals[@]} -gt 0 ]; then
            echo -e "\n\e[33m  [CVAD / STOREFRONT / NETWORK BOUNDARY INDICATORS (${#cvad_signals[@]})]:\e[0m"
            local cs
            for cs in "${cvad_signals[@]}"; do echo "    - $cs"; done
        fi

        # ====================================================================
        # SECTION 7: PRE-FILLED LIVE NSTRACE & WIRESHARK PROOF PACK
        # ====================================================================
        echo -e "\n\e[1;36m[7. Pre-Filled Live Capture & Wireshark Proof Pack]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "  # 0. Instant NetScaler 14.1 LIVE On-Box CLI & Shell Checks (30 sec):"
        echo "  #    CLI   : check vpn vserver <GW_VS>  |  show vpn icaConnection  |  show vpn icaDtlsConnection  |  show vpn sfconfig"
        echo "  #    Shell : cat /tmp/aaad.debug  |  cat /tmp/nskrb.debug (1st KCD logon)  |  /netscaler/kerberos_check.sh"
        echo "  #    Logs  : tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log"
        echo ""
        echo "  # 1. Capture linked Client <-> Gateway VIP <-> SNIP <-> StoreFront/STA/VDA trace (NetScaler CLI):"
        echo '  set ns param -sslkey ALL'
        echo '  start nstrace -size 0 -mode SSLKEYLOG -link ENABLED -filter "CONNECTION.IP.EQ(<CLIENT_PUBLIC_IP>)"'
        echo "  #    (Reproduce once, then: stop nstrace | Shell: cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log)"
        echo "  # 2. Embed TLS keys on analysis server:"
        echo '  pcap-inject sslkeys.log nstrace1.cap'
        echo ""
        echo "  # 3. Exact Wireshark Display Filters for This Appliance:"
        echo '  - StoreFront Auth/Enum : http.request.uri contains "Citrix"'
        echo '  - STA Redemption       : http.request.uri contains "ctxsta.dll"'
        echo '  - SNIP -> VDA HDX/EDT  : (tcp.port == 2598 || tcp.port == 1494 || udp.port == 443)'
        if [ -n "$snips_list" ]; then
            local snip_wf
            snip_wf=$(echo "$snips_list" | tr ',' '\n' | awk 'NF { op = ($0 ~ /:/) ? "ipv6.addr" : "ip.addr"; printf "%s%s == %s", (n++ ? " || " : ""), op, $0 }')
            echo "  - All SNIP Traffic     : ($snip_wf) && (http || tcp.port == 2598 || tcp.port == 1494 || udp.port == 443)"
        fi

        # ====================================================================
        # SECTION 8: COPY-PASTE INTERNAL CVAD HANDOFF NOTE
        # ====================================================================
        echo -e "\n\e[1;36m[8. Ready-to-Paste Internal Handoff Note (CVAD Team)]:\e[0m"
        echo "--------------------------------------------------------------------------------"
        echo "NetScaler Gateway boundary verification completed for $BNAME ($ns_ver, NSIP: $nsip):"
        echo "  - Gateway VIP(s)   : ${gw_vips_csv:-See ns.conf}"
        echo "  - Gateway SNIP(s)  : ${snips_list:-See ns.conf}"
        echo "  - Live STA Status  : UP=$live_sta_up | DOWN=$live_sta_down (verified against ns.conf bindings)"
        echo "  - SSL Cert Posture : Checked Gateway/AAA/StoreFront/SAML certs & intermediate chains (${#ns_issues[@]} NetScaler-side item(s) noted)"
        echo "  - Log Evidence     : Auth OK=$auth_ok_cnt / Auth Fail=$auth_fail_cnt | SF HTTP 5xx=$sf_5xx_cnt (401/403=${http_401_cnt:-0}) | STA Errors=$sta_err_cnt | ICA Starts=$ica_start_cnt / ICA Errors=$ica_err_cnt"
        echo ""
        echo "Note: Internal CVAD launches bypass StoreFront Gateway/Callback/Beacon bindings, Studio Access Control (SmartAccess), DDC STA ticket redemption, and DMZ SNIP-to-VDA firewall rules."
        echo "Please verify on the CVAD/Network side for timestamp <HH:MM TZ>:"
        echo "  1. StoreFront Event Viewer -> Citrix Delivery Services log (Event IDs 7, 10, 28, 4001, 4012) & verify STA list matches Gateway character-for-character."
        echo "  2. Studio Delivery Group -> Access Control (allow external NetScaler Gateway connections) & Citrix Director launch failure code."
        echo "  3. VDA Event Viewer (Citrix Desktop Service / PortICA / FAS) & firewall ACLs allowing NetScaler SNIP(s) [${snips_list:-<SNIP>}] on TCP 1494, TCP 2598 & UDP 443."
        echo "================================================================================"
        echo ""
    }

    if [ "$SAVE_MODE" -eq 1 ]; then
        local OUTDIR
        OUTDIR=$(_ns_case_triage_dir --mkdir)
        local OUTFILE="$OUTDIR/${_NS_FILE_PREFIX}_07_gw_cvad_report.txt"
        local tmp_gw="" tmp_gwc=""
        tmp_gw=$(mktemp "/tmp/ns_gw.XXXXXX")
        tmp_gwc=$(mktemp "/tmp/ns_gwc.XXXXXX")
        trap 'rm -f "$tmp_gw" "$tmp_gwc"; unset -f _nsgw_render 2>/dev/null; trap - INT; return 130' INT
        _nsgw_render > "$tmp_gw"
        _ns_strip_ansi < "$tmp_gw" > "$tmp_gwc"
        rm -f "$tmp_gw"
        _ns_write_atomic "$OUTFILE" "$tmp_gwc"
        trap - INT
        echo -e "\e[32m[OK] Gateway <-> CVAD Boundary Report saved to: $OUTFILE\e[0m"
    else
        _nsgw_render | _nspage
    fi
    unset -f _nsgw_render
}
