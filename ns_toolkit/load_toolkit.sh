# ====================================================================
# NETSCALER ANALYSIS TOOLKIT - SHAREABLE FULL-PATH LOADER
# ====================================================================
# Install as: ~/.ns_toolkit/load_toolkit.sh
#
# Friends on the same FreeBSD host can source this file directly:
#   source /home/brahmadatt.mishra/.ns_toolkit/load_toolkit.sh
#
# One-time host permission setup by owner:
#   chmod 711 ~ && chmod -R a+rX ~/.ns_toolkit
# ====================================================================

# Interactive shell guard (critical: never print output on scp/sftp/WinSCP)
case $- in *i*) ;; *) return 0 ;; esac

# Resolve the absolute path of this toolkit directory regardless of who sources it
_NS_TOOLKIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
export _NS_TOOLKIT_DIR
export _NS_TOOLKIT_VERSION="3.3-modular"

# Safe baseline aliases for colleagues who source this file without our ~/.bashrc
if ! command -v md5sum >/dev/null 2>&1 && command -v md5 >/dev/null 2>&1; then alias md5sum='md5 -r'; fi
if ! command -v sha1sum >/dev/null 2>&1 && command -v sha1 >/dev/null 2>&1; then alias sha1sum='sha1 -r'; fi
if ! command -v sha256sum >/dev/null 2>&1 && command -v sha256 >/dev/null 2>&1; then alias sha256sum='sha256 -r'; fi

# Auto-load numbered modules in deterministic order (00_core.sh -> 90_help.sh)
_ns_loaded_count=0
for _ns_mod in "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
    if [ -r "$_ns_mod" ]; then
        source "$_ns_mod"
        _ns_loaded_count=$((_ns_loaded_count + 1))
    fi
done
unset _ns_mod

nsreload() {
    case "$1" in
        -h|--help)
            echo "Usage: nsreload [-q]"
            echo ""
            echo "What it does:"
            echo "  Reloads all NetScaler Analysis Toolkit modules directly from:"
            echo "    $_NS_TOOLKIT_DIR"
            echo "  Works identically for both the owner and colleagues sharing the toolkit."
            echo ""
            echo "Options:"
            echo "  -q, --quiet   Reload modules silently without re-printing the ASCII banner."
            echo ""
            echo "Examples:"
            echo "  nsreload      -> Reload everything and display the banner."
            echo "  nsreload -q   -> Reload silently after a quick edit."
            return 0
            ;;
        -q|--quiet)
            _NS_QUIET_LOAD=1 source "$_NS_TOOLKIT_DIR/load_toolkit.sh"
            echo "[OK] Reloaded $_ns_loaded_count toolkit module(s) from $_NS_TOOLKIT_DIR"
            return 0
            ;;
    esac
    source "$_NS_TOOLKIT_DIR/load_toolkit.sh"
}

nscheck() {
    case "$1" in
        -h|--help)
            echo "Usage: nscheck"
            echo ""
            echo "What it does:"
            echo "  Runs four hygiene & syntax checks on load_toolkit.sh and every numbered"
            echo "  module inside $_NS_TOOLKIT_DIR:"
            echo "    1. bash -n syntax validation (catches typos/unclosed blocks)."
            echo "    2. Windows CRLF (\\r) byte scan (prevents FreeBSD parser failures)."
            echo "    3. Trailing-whitespace-after-backslash scan (prevents broken continuations)."
            echo "    4. FreeBSD mktemp template check (ensures XXXXXX is always at the end)."
            echo ""
            echo "Example:"
            echo "  nscheck       -> Verify all toolkit modules are clean before a shift."
            return 0
            ;;
    esac

    local f errors=0 checked=0
    echo -e "\n\e[1m=== [NETSCALER TOOLKIT HEALTH CHECK: $_NS_TOOLKIT_DIR] ===\e[0m"
    for f in "$_NS_TOOLKIT_DIR/load_toolkit.sh" "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$f" ] || continue
        checked=$((checked + 1))
        local name="${f##*/}"
        local issues=""
        if ! bash -n "$f" 2>/dev/null; then
            issues="${issues}[SYNTAX ERROR] "
        fi
        if grep -q $'\r' "$f" 2>/dev/null; then
            issues="${issues}[CRLF \\r FOUND] "
        fi
        if grep -qE '\\[[:space:]]+$' "$f" 2>/dev/null; then
            issues="${issues}[BROKEN \\ CONTINUATION] "
        fi
        if [ "$name" != "load_toolkit.sh" ] && grep -qE 'mktemp[[:space:]].*XXXXXX\.' "$f" 2>/dev/null; then
            issues="${issues}[FREEBSD MKTEMP SUFFIX] "
        fi
        if [ -z "$issues" ]; then
            printf "  \e[32m[OK]\e[0m   %s\n" "$name"
        else
            printf "  \e[31m[FAIL]\e[0m %-24s %s\n" "$name" "$issues"
            errors=$((errors + 1))
        fi
    done

    if [ "$checked" -eq 0 ]; then
        echo -e "  \e[31m[ERROR]\e[0m No toolkit modules found in $_NS_TOOLKIT_DIR"
        return 1
    elif [ "$errors" -eq 0 ]; then
        echo -e "\n\e[32m[PASS] All $checked file(s) passed syntax, LF line-ending, and parser checks.\e[0m\n"
        return 0
    else
        echo -e "\n\e[31m[FAIL] $errors of $checked file(s) need attention.\e[0m\n"
        return 1
    fi
}

nsupdate() {
    local repo="HiTechNishachar/Netscaler"
    local branch="main"
    local subdir="ns_toolkit"
    local update_bashrc=0

    while [ $# -gt 0 ]; do
        case "$1" in
            -h|--help)
                echo "Usage: nsupdate [-b <branch>] [--with-bashrc]"
                echo ""
                echo "What it does:"
                echo "  Pulls the latest NetScaler Analysis Toolkit directly from GitHub:"
                echo "    https://github.com/HiTechNishachar/Netscaler/tree/main/ns_toolkit"
                echo "  Supports BOTH loose .sh files in ns_toolkit/ AND ns_toolkit*.zip."
                echo "  Validates every downloaded script (bash -n, zero CRLF, zero broken \\, FreeBSD"
                echo "  mktemp safety) BEFORE replacing anything, prunes retired modules, and reloads."
                echo ""
                echo "Options:"
                echo "  -b <branch>     Pull from a specific GitHub branch (default: main)."
                echo "  --with-bashrc   Also back up and update ~/.bashrc from bashrc_loader.sh."
                echo ""
                echo "Examples:"
                echo "  nsupdate                 -> Pull latest main into $_NS_TOOLKIT_DIR & reload"
                echo "  nsupdate --with-bashrc   -> Update toolkit modules AND ~/.bashrc"
                return 0
                ;;
            -b|--branch)
                if [ -z "$2" ]; then echo "[ERROR] -b requires a branch name."; return 1; fi
                branch="$2"; shift 2 ;;
            --with-bashrc)
                update_bashrc=1; shift ;;
            *)
                echo "[ERROR] Unknown option: $1 (run 'nsupdate -h' for usage)"; return 1 ;;
        esac
    done

    if [ ! -w "$_NS_TOOLKIT_DIR" ]; then
        echo -e "\e[31m[ERROR] No write permission on $_NS_TOOLKIT_DIR (only the toolkit owner can run nsupdate).\e[0m"
        return 1
    fi

    local url="https://github.com/${repo}/archive/refs/heads/${branch}.tar.gz"
    local tmp_dir
    tmp_dir=$(mktemp -d "/tmp/ns_update.XXXXXX") || { echo "[ERROR] mktemp failed."; return 1; }
    local archive="$tmp_dir/repo.tar.gz"

    echo -e "\n\e[1;36m[*] Pulling latest toolkit from GitHub (${repo} @ ${branch})...\e[0m"
    local dl_rc=1
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$archive"
        dl_rc=$?
    elif command -v fetch >/dev/null 2>&1; then
        fetch -qo "$archive" "$url"
        dl_rc=$?
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$archive" "$url"
        dl_rc=$?
    else
        echo "[ERROR] Neither curl, fetch, nor wget is installed on this host."
        rm -rf "$tmp_dir"
        return 1
    fi

    if [ "$dl_rc" -ne 0 ] || [ ! -s "$archive" ]; then
        echo -e "\e[31m[ERROR] Download failed (rc=$dl_rc) from: $url\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    mkdir -p "$tmp_dir/ext"
    if ! tar -xf "$archive" -C "$tmp_dir/ext" 2>/dev/null; then
        echo -e "\e[31m[ERROR] Failed to extract downloaded GitHub archive.\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    local tk_src=""
    tk_src=$(find "$tmp_dir/ext" -maxdepth 3 -type d -name "$subdir" 2>/dev/null | head -n 1)
    [ -z "$tk_src" ] && tk_src="$tmp_dir/ext"

    local stage_dir="$tk_src"
    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        local zf
        zf=$(find "$tk_src" -maxdepth 2 -type f -name "ns_toolkit*.zip" 2>/dev/null | head -n 1)
        if [ -n "$zf" ]; then
            echo "[*] Found archive $(basename "$zf") inside ${subdir}/ -- extracting..."
            mkdir -p "$tmp_dir/zip_ext"
            if ! { unzip -qo -d "$tmp_dir/zip_ext" "$zf" 2>/dev/null || tar -xf "$zf" -C "$tmp_dir/zip_ext" 2>/dev/null; }; then
                echo -e "\e[31m[ERROR] Failed to extract $zf\e[0m"
                rm -rf "$tmp_dir"
                return 1
            fi
            local found_ld
            found_ld=$(find "$tmp_dir/zip_ext" -maxdepth 3 -type f -name "load_toolkit.sh" 2>/dev/null | head -n 1)
            [ -n "$found_ld" ] && stage_dir="$(dirname "$found_ld")"
        fi
    fi

    if [ ! -f "$stage_dir/load_toolkit.sh" ]; then
        echo -e "\e[31m[ERROR] Could not locate load_toolkit.sh in ${repo}/${subdir} (branch: ${branch}).\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    echo "[*] Running pre-install hygiene & syntax checks..."
    local f fn bad=0 mod_cnt=0
    for f in "$stage_dir/load_toolkit.sh" "$stage_dir"/[0-9][0-9]_*.sh; do
        [ -f "$f" ] || continue
        fn="${f##*/}"
        [ "$fn" != "load_toolkit.sh" ] && mod_cnt=$((mod_cnt + 1))
        if ! bash -n "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: bash -n syntax error"
            bad=$((bad + 1))
        elif grep -q $'\r' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: Windows CRLF (\\r) detected"
            bad=$((bad + 1))
        elif grep -qE '\\[[:space:]]+$' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: broken backslash continuation"
            bad=$((bad + 1))
        elif [ "$fn" != "load_toolkit.sh" ] && grep -qE 'mktemp[[:space:]].*XXXXXX\.' "$f" 2>/dev/null; then
            echo -e "  \e[31m[FAIL]\e[0m $fn: FreeBSD-incompatible mktemp suffix"
            bad=$((bad + 1))
        fi
    done

    if [ "$mod_cnt" -eq 0 ] || [ "$bad" -gt 0 ]; then
        echo -e "\e[31m[ABORT] Pre-install validation failed (modules=$mod_cnt, errors=$bad). Existing toolkit untouched.\e[0m"
        rm -rf "$tmp_dir"
        return 1
    fi

    local old_m old_bn
    for old_m in "$_NS_TOOLKIT_DIR"/[0-9][0-9]_*.sh; do
        [ -f "$old_m" ] || continue
        old_bn="${old_m##*/}"
        if [ ! -f "$stage_dir/$old_bn" ]; then
            echo "  [*] Pruning retired module: $old_bn"
            rm -f "$old_m"
        fi
    done

    cp "$stage_dir/load_toolkit.sh" "$_NS_TOOLKIT_DIR/"
    cp "$stage_dir"/[0-9][0-9]_*.sh "$_NS_TOOLKIT_DIR/"
    [ -f "$stage_dir/ns_dryrun_test.sh" ] && cp "$stage_dir/ns_dryrun_test.sh" "$_NS_TOOLKIT_DIR/"

    if [ "$update_bashrc" -eq 1 ] && [ -f "$stage_dir/bashrc_loader.sh" ]; then
        cp "$HOME/.bashrc" "$HOME/.bashrc.bak.$(date +%Y%m%d_%H%M%S)" 2>/dev/null || true
        cp "$stage_dir/bashrc_loader.sh" "$HOME/.bashrc"
        echo "[*] Updated ~/.bashrc (previous copy backed up)."
    fi

    chmod -R a+rX "$_NS_TOOLKIT_DIR" 2>/dev/null || true
    rm -rf "$tmp_dir"

    echo -e "\e[32m[OK] Updated $((mod_cnt + 1)) toolkit file(s) from GitHub (${repo} @ ${branch}).\e[0m"
    nsreload -q
    nscheck
}

# Print Option D Banner + Rotating Sassy NetScaler One-Liner (suppressed in 'rec' or quiet reloads)
if [ "${_NS_QUIET_LOAD:-0}" != "1" ] && [ "${_NS_REC_ACTIVE:-0}" != "1" ]; then
    _ns_quotes=(
        'Customer swears '"'"'nothing changed.'"'"' nsdiff says otherwise.'
        'Trust the logs, not the ticket description.'
        'Half of troubleshooting is proving it'"'"'s the backend server.'
        'Another day, another '"'"'worked fine before the firewall team touched nothing.'"'"''
        'Pro tip: A blurry screenshot of PuTTY is not a support bundle.'
        'If the cert expired 400 days ago, is it really an emergency?'
        '90% of outages: an expired cert, unsaved config, or '"'"'just a tiny change.'"'"''
        'Yes, STAYSECONDARY was left on. No, nobody knows who did it.'
        'Works on Primary. Fails on Secondary. Classic HA.'
        'Reminder: '"'"'save ns config'"'"' is not just a polite suggestion.'
        'Classic policies in 2026? Bold strategy -- let'"'"'s see how that upgrade goes.'
        'Clock skew: quietly breaking SAML, Kerberos, and LAS since forever.'
        'It'"'"'s not DNS. There'"'"'s no way it'"'"'s DNS. It was DNS.'
        'Reading 40MB logs manually is a choice. Just not a good one.'
        'No .gz archives were harmed in the making of this triage report.'
        'Saving your eyes from 10,000 lines of [Debug] spam, one bundle at a time.'
        'Bold of the customer to call a 2022 expired cert a P1 outage today.'
        ''"'"'We didn'"'"'t touch the NetScaler'"'"' -- famous last words before nsdiff -f.'
        'Somewhere out there, a VPX with 2GB RAM is fighting for its life.'
        'HA sync failed 6 months ago. Today is when everyone noticed.'
        'Yes, your vServer is DOWN. Yes, the backend is returning 503. No, it'"'"'s not a NetScaler bug.'
        'If a config isn'"'"'t saved, did the change even happen? Reboot to find out.'
        'One does not simply upgrade past 14.1-66.x with legacy .lic files still sitting in /nsconfig/license.'
        'nFactor: turning a 2-field login into a choose-your-own-adventure novel.'
        'Nothing bonds a war room faster than realizing someone bound the wrong intermediate cert.'
        'When in doubt, blame asymmetric routing. You'"'"'ll be right surprisingly often.'
        'USIP enabled with no PBR? Hope your backend enjoys talking to strangers.'
        'A packet capture doesn'"'"'t lie, even when three teams on the bridge call do.'
        'Customer uploaded 14 screenshots and zero logs. Classic Friday at 4:55 PM.'
        'If /var is at 100%, your NetScaler isn'"'"'t broken -- it'"'"'s just claustrophobic.'
        'Checking NTP offset before reading 500 lines of SAML errors is self-care.'
        'Plot twist: the '"'"'intermittent'"'"' issue happens every single time traffic hits Node 2.'
        'TLS 1.0 called from 2006. It wants its cipher suite back.'
        'There are two types of admins: those who back up ns.conf, and those who will start today.'
        'Your cert chain is missing an intermediate. Your curl works? Great, browsers still hate you.'
        'SNI cert bound, zero default cert bound. Monitors love a good mystery.'
        'Console says the ADC is vulnerable. ADC was upgraded last month. Check telemetry.'
        'The proxy team insists nothing is blocked. HTTP 407 disagrees.'
        'Yes, vmtoolsd and ntpd are fighting over the clock again. Grab popcorn.'
        'A 28MB ns_running_config.conf walks into a bar... nsdiff classifies it in 2 seconds.'
        'Never underestimate an admin who edited ns.conf directly in vi.'
        'If '"'"'rebooting fixed it'"'"', you didn'"'"'t fix it -- you just reset the timer.'
        'Show me a '"'"'random failover'"'"' and I'"'"'ll show you a missed heartbeat or an NSPPE core.'
        'Remember: AppFW is not '"'"'breaking the app'"'"' if the app looks like SQL injection.'
        'Someone bound a policy with GOTO END at priority 100. Everything below it is decorative.'
        'GSLB MEP is DOWN, and nobody checked TCP 3009 on the firewall.'
        'The customer'"'"'s '"'"'urgent P1'"'"' bundle is from 3 weeks ago and from the wrong node.'
        'Why read 900,000 lines of [Debug] when _ns_smart_dedup can judge them for you?'
        'That'"'"'s not a NetScaler memory leak; that'"'"'s 47 idle Postgres backends vibing.'
        'Nothing says '"'"'production readiness'"'"' like a self-signed cert expiring tomorrow.'
        'When the customer says '"'"'it worked in UAT'"'"', ask if UAT even has a firewall.'
        'Pro tip: Disabling health monitors does not actually make the backend healthy.'
        'Fun fact: Deleting ns.conf.0 does not erase what happened on Tuesday.'
        'A NetScaler never forgets. Unless you forgot to run '"'"'save ns config'"'"'.'
        'If the ticket says '"'"'urgent, please advise'"'"' with no context, open nstriage and pray.'
        'Somewhere a secondary node has been Primary since 2024 and nobody noticed.'
        'LDAP over port 389 in plaintext? Living dangerously, I see.'
        'Every SAML issue is either clock skew, wrong cert, or missing relaystateRule.'
        'The customer unzipped nothing, renamed the folder, and hopes for the best. We handle that.'
        'If your SDX Dom0 disk is at 97%, maybe stop storing 2019 ISOs on /.'
        'Core dump found. Ticket says '"'"'no crashes observed.'"'"' Interesting definition of no crashes.'
        'Yes, the VIP is UP. It'"'"'s also bound to zero services. Technically thriving.'
        'A clean packet capture is worth a thousand Slack messages.'
        'Wireshark filter generated. You'"'"'re welcome, future you.'
        'When the app team blames the load balancer, nsips -w brings receipts.'
        'No, '"'"'we rebooted the VIP'"'"' is not a thing, but let'"'"'s check notice.log anyway.'
        'Two bundles, two timezones, one incident. Thank goodness for nsmatch.'
        'Customer sent only ns.conf. Good news: nsaudit still finds half the story.'
        'Backup file instead of techsupport? Bold move, still auditable.'
        'Checking las_cert.pem expiry now so nobody gets surprised on a Sunday.'
        'Your cert and private key don'"'"'t match. OpenSSL does not negotiate.'
        'If a service is OUT OF SERVICE, yelling at the VIP won'"'"'t bring it back.'
        'Pro tip: '"'"'Everything is down'"'"' usually means one DNS record or one expired cert.'
        'You haven'"'"'t lived until you'"'"'ve traced a CS -> LB -> SG -> 12 backends on a live call.'
        'Yes, that'"'"'s a classic expression. No, 14.1 does not care about nostalgia.'
        'Keep calm and check var/core/1/.'
        'It'"'"'s always a good day when nstriage prints [ALL CLEAR]. Rare, but good.'
        'Every '"'"'quick 5-minute WebEx'"'"' starts with a 4GB support bundle.'
        'If the backend resets SYN packets, the NetScaler can'"'"'t manifest a webpage out of thin air.'
        'Logging in as nsroot with default password? nssec is silently judging you.'
        'An Admin Partition exists! Don'"'"'t forget to check it before declaring victory.'
        'Someone enabled SSLv3 '"'"'for testing'"'"' in 2018 and never turned it off.'
        'When in doubt, check if the monitor probe even has a SNIP in that subnet.'
        'The firewall team swears port 443 is open. TCP SYN retransmissions say '"'"'seen, ignored.'"'"''
        'Auto-detecting SDX vs Console vs Agent so you don'"'"'t have to squint at ls -la.'
        'Half of Console tickets are just an Agent that can'"'"'t reach the internet.'
        'If PostgreSQL says '"'"'remaining connection slots reserved'"'"', it'"'"'s not being dramatic.'
        'AppFlow decoder dropping packets? Your analytics dashboard isn'"'"'t haunted, it'"'"'s full.'
        'Nothing humbles an engineer faster than a space inside a certKey name.'
        'Quote-aware parsing: because someone named a VIP '"'"'Prod Portal VIP (NEW) 2'"'"'.'
        'IPv6 VIPs deserve valid Wireshark filters too.'
        'Remember when people ran gunzip directly inside customer bundles? We don'"'"'t do that here.'
        'WinSCP-ready folders: because dragging 18 scattered files is peak 2012.'
        'Live call mode (-q): fast enough to look like magic while screen-sharing.'
        'If you didn'"'"'t run '"'"'rec'"'"', did you really document your troubleshooting?'
        'Ctrl+C cleans up the spinner now. Your prompt is safe.'
        'Zero CRLF bytes. FreeBSD sed sleeps peacefully tonight.'
        'Reading raw Base64 JWT blobs in a CSV is not a personality trait. We hid them.'
        'A healthy SMART attribute with value 0 is NOT a disk failure. Fixed that for you.'
        'Not every line with '"'"'401'"'"' in a timestamp is an HTTP 401 Unauthorized.'
        'Just because a Postgres table has '"'"'error'"'"' in its name doesn'"'"'t mean it'"'"'s corrupted.'
        'Checking the newest log first -- revolutionary concept, we know.'
        'Old/ bundles stay in Old/ where they belong.'
        'If the customer sends two snapshots 9 days apart, nsmatch will spot the upgrade jump.'
        'Good engineers read logs. Great engineers let awk deduplicate 50,000 lines in 0.4s.'
        'Remember: '"'"'Works for me'"'"' does not close a P1 case.'
        'STA ticket failed. StoreFront and Gateway are currently not on speaking terms.'
        'Persistence set to COOKIEINSERT on a TCP vServer? Ambitious.'
        'When the bundle has no date.out, ns.log local-vs-GMT math saves the day.'
        'Your terminal deserves a clean TOC with exact line numbers.'
        'If the customer says '"'"'it'"'"'s urgent, can we jump on a call?'"'"' -- run nsdeep -q first.'
        'May your VIPs be UP, your certs be valid, and your configs be saved.'
        'Pro tip: '"'"'It works when we bypass the NetScaler'"'"' usually means you bypassed HTTPS too.'
        'Somewhere, a monitor is probing /healthz on a server that only answers /health.'
        'Yes, the license grace period countdown is real. No, ignoring it won'"'"'t pause it.'
        'Customer: '"'"'Can you join a quick bridge?'"'"' Narrator: It was not a quick bridge.'
        'When all else fails, check MTU -- because PMTUD is a fairy tale on enterprise networks.'
    )
    _ns_q="${_ns_quotes[$((RANDOM % ${#_ns_quotes[@]}))]}"
    echo -e "\e[1;36m"
    cat << 'EOF'
================================================================================
   _   _      _   ____            _             _____           _ _    _ _
  | \ | | ___| |_/ ___|  ___ __ _| | ___ _ __  |_   _|__   ___ | | | _(_) |_
  |  \| |/ _ \ __\___ \ / __/ _` | |/ _ \ '__|   | |/ _ \ / _ \| | |/ / | __|
  | |\  |  __/ |_ ___) | (_| (_| | |  __/ |      | | (_) | (_) | |   <| | |_
  |_| \_|\___|\__|____/ \___\__,_|_|\___|_|      |_|\___/ \___/|_|_|\_\_|\__|
                                                          -- by Brahma Datt --
EOF
    echo -e "\e[0m\e[1;33m  > \"${_ns_q}\"\e[0m"
    echo -e "\e[90m--------------------------------------------------------------------------------\e[0m"
    echo -e "\e[36m  Supported :\e[0m ADC (VPX/MPX) | BLX | SDX | Console | Agent | Backups | ns.conf"
    echo -e "\e[36m  Safeguard :\e[0m Strictly Read-Only (.gz archives & customer files never touched)"
    echo -e "\e[36m  Toolkit   :\e[0m $_NS_TOOLKIT_DIR ($_ns_loaded_count module(s) loaded | v${_NS_TOOLKIT_VERSION})"
    echo -e "\e[90m--------------------------------------------------------------------------------\e[0m"
    echo -e "\e[1;32m  nsdeep -q\e[0m   -> WinSCP-ready dossier     |  \e[1;32mnstriage -q\e[0m -> Rapid health audit"
    echo -e "\e[1;32m  nsaudit\e[0m     -> Static ns.conf/Backup    |  \e[1;32mnsgw\e[0m        -> Gateway/CVAD proof"
    echo -e "\e[1;32m  nsmatch\e[0m     -> Cross-bundle match       |  \e[1;32mrec\e[0m         -> Record | \e[1;32mnsusage\e[0m | \e[1;32mlcsh\e[0m"
    echo -e "\e[1;36m================================================================================\e[0m\n"
    unset _ns_quotes _ns_q
fi
unset _NS_QUIET_LOAD
