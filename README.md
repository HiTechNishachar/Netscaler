# NetScaler Master Triage & Support Toolkit

A FreeBSD-optimized `.bashrc` analysis suite paired with disciplined AI mentorship prompts for troubleshooting **Citrix NetScaler (ADC, VPX, MPX, SDX, BLX, Console/ADM, and Console Agent)**.

This repository is built so that **any engineer** can drop into a 5GB offline support bundle—or a live customer troubleshooting session—and isolate root causes in seconds rather than spending 30 minutes manually hunting through directories and grepping rotated logs.

---

## Repository Contents

| File | Purpose |
| :--- | :--- |
| **`bashrcnetscaleranalysis`** | The FreeBSD-compatible `.bashrc` toolkit. Provides automatic bundle discovery, one-command master triage, SSL/config auditing, interactive config diffing, pager-safe log extractors, and CLI PCAP/TLS decryption. |
| **`NetscalerNewCasePrompt.md`** | The primary AI mentor prompt. Enforces data-driven triage ("Probable Cause" over guesswork), corporate-safe plain-text customer drafts, strict log-collection hygiene, and state-based pacing (Initial Triage, Active Live Chat, and Case Closure). |
| **`BundleDropPrompt.md`** | The offline bundle handoff prompt. Tells your AI assistant that a bundle is extracted and maps every `.bashrc` toolkit command alongside native raw fallbacks. |
| **`directorystructureoflogs.txt`** | Sanitized directory trees for ADC, ADM Console, ADM Agent, and BLX support bundles—useful both as a quick reference and for grounding AI assistants on exact file paths. |

---

## Quick Start (Installation on FreeBSD Analysis Server)

1. Copy `bashrcnetscaleranalysis` to your home directory on the FreeBSD analysis server:
   ```bash
   cp bashrcnetscaleranalysis ~/.bashrc
   source ~/.bashrc
   ```
2. Verify it loaded cleanly—you will see the compact **Quick Index** (`nsusage`).
3. Jump to any case folder and run your first triage:
   ```bash
   cs 83012345
   nstriage -q
   ```

> **Note on `scp` / `sftp` / `rsync`:** Line 1 of the `.bashrc` includes an interactive shell guard (`case $- in *i*) ;; *) return 0 ;; esac`). Non-interactive file transfers exit silently so startup output never breaks downloads.

---

## How It Works Under the Hood

### 1. The Shared Bundle Context Engine (`_ns_ctx`)
In traditional scripts, every command runs `find .` from your current directory—meaning commands break the moment you `cd` deep into `var/log/` or forget to `cd` into the extracted bundle from `/upload/ftp/<case>/`.

This toolkit solves that with a single shared context engine (`_ns_ctx`):
* **Detect Once, Cache Automatically:** Detects the bundle root (`_NS_ROOT`), bundle type (`ADC`, `BLX`, `ADM`, `ADM_AGENT`, or `SDX`), `ns.conf`, and `showcmds.txt` **once** and caches them in shell memory. As long as you stay inside that bundle, subsequent commands reuse the cache with zero repeated scanning. The moment you `cd` into a different bundle, the cache refreshes automatically.
* **Works Deep Inside Logs (Upward Walk):** If you are deep inside `.../var/nslog/newnslog/` and run `nscerts`, `nsips`, or `nstriage`, `_ns_ctx` walks upward directory by directory until it finds the bundle root and executes cleanly against it.
* **Smart Case-Root Picker (Downward Peek):** If you run a command while sitting in `/upload/ftp/<case_id>/` before entering a bundle:
  * **1 bundle found:** Automatically enters it, caches it, and runs your command.
  * **Multiple bundles found** (e.g., Primary + Secondary HA pair, or ADC + ADM): Displays a numbered menu so you can pick which bundle to enter and run against.
  * **0 extracted bundles found:** Checks for unextracted `.tgz`/`.tar.gz`/`.zip` files and alerts you.
* **Manual Controls:** Run `nsctx` to inspect the active cached bundle, `nsctx -r` to force a refresh, or `nsroot` to jump back to the bundle root from anywhere.

### 2. FreeBSD-Native Shell & Safety Tuning (Automatic)
* **BSD Fixes:** Sets `BLOCKSIZE=K` (stops BSD `du`/`df` from defaulting to 512-byte blocks), enables BSD colors (`CLICOLOR=1`, `LSCOLORS`), and maps Linux checksum names (`md5sum`, `sha1sum`, `sha256sum`) to FreeBSD's `md5 -r`, `sha1 -r`, and `sha256 -r`.
* **Smart History & Readline:** Keeps 50,000 timestamped, deduplicated commands, syncs history live across parallel SSH tabs (`history -a`), frees `Ctrl+S` (`stty -ixon`), enables case-insensitive tab completion, and binds **Up/Down arrows** to prefix-search history (type `nscon` + Up Arrow to cycle only through past `nsconmsg` commands).
* **Pager-Safe Output (`_nspage`):** Every log extractor streams through `less -SRFX` so a 200,000-line match never floods or freezes your SSH session, while short outputs exit cleanly to the screen.

---

## Part 1: The `.bashrc` Toolkit Reference

Every major command supports `-h` / `--help`, and `nsusage` supports topic filtering:
```bash
nsusage            # Compact 8-line Quick Index
nsusage triage     # Triage & Context commands
nsusage config     # Topology, Config, HA & Licensing
nsusage ssl        # SSL Certificates & Security
nsusage logs       # Log Extractors & Utilities
nsusage pcap       # PCAP & TLS Decryption
nsusage all        # Complete reference (paged)
```

### A. Master Triage & System Discovery

#### `nstriage` / `nstriage -q` (The One-Command Health Hunter)
Automates the entire initial investigation in two phases and saves clean, color-stripped reports to `<bundle_root>/triage_output/`.
* **What Phase 1 checks:**
  1. **System Dashboard (`sysinfo`):** Hardware platform, firmware version, serial, Host ID, HA state, kernel, uptime, CPU, and RAM.
  2. **Storage & System Panics:** Flags `/var`, `/tmp`, `/flash` >90%, warns if `/var` has `< 7GB` free, lists physical core/crash dumps, and checks `messages*`/`dmesg*` for panics.
  3. **L2/L3 Network Anomalies:** Hunts `messages*` for duplicate IPs, ARP overwrites, and MAC flaps.
  4. **CPU, Memory & Bigfoot Peek:** Checks `newnslog` (`mem_err`, `mbuf`, `cpu_err`) and peeks into pre-computed `bigfoot_analysis/` reports (`failover_analysis`, `ns_memleak`, `highpecpu`).
  5. **Licensing & Rate Limits:** Checks `newnslog` for bandwidth/client/rate limit drops, flags deprecated `.lic` files in `nsconfig/license/` that conflict with LAS, and checks logs for grace-period warnings.
  6. **HA State & Unsaved Config Drift:** Checks `newnslog` for `ha_state` transitions, flags `STAYPRIMARY`/`STAYSECONDARY`/`SYNC FAILED`, and runs `nsdiff -q` to flag unsaved changes.
  7. **Deep SSL Audit:** Flags **expired certificates** (and where they are bound), flags **active SSL/VPN vServers with no certificate bound**, and notes bound certs lacking a `link ssl certKey` chain.
  8. **DOWN Entities Snapshot:** Extracts `DOWN` / `OUT OF SERVICE` vServers and Services from `showcmds.txt` (ignoring intentionally `DISABLED` ones).
  9. **Gateway/AAA, WAF/Bot & Monitors:** Surfaces recent `LOGIN_FAILED`/SAML/LDAP/STA errors, `APPFW`/`BOT` blocks, `notice.log` monitor flaps, and SSL handshake failure counters.
  10. **Executive Scorecard:** Summarizes every `[CRITICAL]` and `[WARNING]` finding in a compact block at the end.
* **What Phase 2 (`nsshow`) does:** Auto-detects `ADC`, `ADM`, or `SDX` and runs the host's `show` suite with a live spinner/timer into `triage_output/show_triage.txt` (press `s` to skip any slow check).
* **Completion Alert:** Rings the terminal bell and prints total elapsed time + saved report paths.
* **Usage:**
  ```bash
  nstriage        # Full Phase 1 + Scorecard + Phase 2 + auto-save + alert
  nstriage -q     # Quick 5-second mode: Phase 1 + Scorecard + auto-save (skips Phase 2)
  nstriage -gz    # Full mode + decompresses archived logs in Phase 2
  ```

#### `sysinfo`, `nsshow`, and `allnewnslog`
* `sysinfo` — Standalone hardware/version/HA/CPU/RAM dashboard.
* `nsshow [-gz]` — Run Phase 2 `show` suite standalone.
* `allnewnslog [sec]` — Loops through every rotated `var/nslog/newnslog*` directory and runs `nsconmsg -d <sec> -s disptime=1` (defaults to `300` seconds) with yellow headers separating each rotation.

---

### B. Topology, Object Inventory, Config Diff, HA & Licensing

#### `nsips` (Topology & Traffic-Flow Tracer)
Parses `ns.conf` to map frontend VIPs to backend servers and generate ready-to-paste Wireshark filters.
```bash
nsips                     # Full topology: NSIP/SNIPs, VIPs (IP:Port), Backend Servers + bound ports
nsips portal.corp         # Trace full flow: Frontend CS -> LB/VPN -> Service/SG -> Backend IPs + Wireshark filter
nsips -w portal.corp      # Print ONLY the copy-paste Wireshark filter (ip.addr == X || ip.addr == Y)
nsips -v [filter]         # List Virtual Servers only (optional keyword/IP filter)
nsips -s                  # Show NSIP, SNIPs, VLAN bindings, netProfiles, and static routes
```

#### `nslist` (vServer, Service & ServiceGroup Inspector)
```bash
nslist                    # Summary tables of all vServers, Services, and ServiceGroups
nslist -v [filter]        # vServers only
nslist -s [filter]        # Services only
nslist -g [filter]        # ServiceGroups with member counts and ports
nslist <name>             # Detailed view: add/set definition, bindings, monitors, SSL bindings, and live status
```

#### `nsdiff` (Interactive 2-Step Config Comparer)
Discovers every config snapshot in the bundle (`nsconfig/ns.conf`, `.0`, `.1`, `.bak`, `.old`, `.new`, `unified.conf`, and `shell/ns_running_config.conf`).
```bash
nsdiff                    # Step 1: pick BASE config -> Step 2: pick TARGET config (BASE removed) -> colored diff in less
nsdiff -q                 # Quick 1-line check comparing saved ns.conf vs ns_running_config.conf
```

#### `nsha`, `nslic`, `nscfg`, `nsroute`
* `nsha` — Parses `show ha node` and `show ha syncFailures` (falls back to `show_ha.txt` or `newnslog` events).
* `nslic` — Parses `show ns license*`, flags deprecated `.lic` files, and greps logs for expiration/grace-period warnings.
* `nscfg [text]` — Without arguments, opens `ns.conf*` files sequentially in `less`; with `<text>`, greps across all archived `ns.conf*` files.
* `nsroute [text]` — Views or searches `netstat-rn.out`.

---

### C. SSL Certificates & Security Auditing

#### `nscerts` (Metadata, Chains & Bindings)
Reads `show ssl certKey` from `showcmds.txt` and cross-references `link ssl certKey` and `bind ssl` in `ns.conf`.
```bash
nscerts                   # Status summary of all certs + automatically prints chains/bindings for EXPIRED certs
nscerts wildcard_2026     # Full metadata, multi-level cert chain, and vServer/Service bindings for matching cert
nscerts -e                # Show ONLY expired certs and where they are bound
nscerts -b [filter]       # Show all cert chains and active SSL bindings from ns.conf
```

#### `nssec` (Security & Login Audit)
Checks `ps-aux*` for suspicious shells/commands (`curl`, `wget`, `python`, `bash`), inspects `/netscaler/logon/LogonPoint/a*` for dropped web shells, and prints Top 10 Failed/Successful management logins (`auth.log*`) and Gateway AAA failures (`ns.log*`).

---

### D. Smart Log Extractors & Utilities (All Pager-Safe)

| Command | Target Files | What It Extracts |
| :--- | :--- | :--- |
| `nslg [text]` | `var/log/ns.log*` | Interactive `less` pager (auto-unzips `.gz`) or `zgrep` across all rotated logs |
| `nstime <pattern>` | `ns.log*` + `messages*` | Correlates events across both logs for a specific timestamp |
| `nswaf [filter]` | `var/log/ns.log*` | `APPFW_*` and `BOT_*` security blocks |
| `nsauth [filter]` | `var/log/ns.log*` | `AAA`, `SAML`, `LDAP`, `LOGIN`, and `EPA` authentication events |
| `nsvpn [filter]` | `var/log/ns.log*` | `sslvpn`, `STA ticket`, and `ICA` session drops |
| `nshttp [filter]` | `var/log/httperror.log*` | HTTP `5xx` gateway/backend errors |
| `nsapi [filter]` | `var/log/nitro.log*` | Nitro API login/error/fail entries |
| `nsnotice` | `var/log/notice.log*` | Backend monitor `UP`/`DOWN` state flaps |
| `nsboot` | `messages*` + `dmesg*` | Reboots, FreeBSD boot lines, and kernel panics |
| `nscrashes` | `var/crash/*`, `var/core/*` | Lists physical core and crash dump files |
| `nsoffline` | `offline_analysis/event_newnslog*` | Pre-extracted HA/entity events (instant, no `nsconmsg` needed) |
| `mpslg <pattern>` | `var/mps/log/*`, `var/sdc/log/*` | Searches NetScaler Console (ADM) and Agent logs |
| `nsps [text]` | `ps-alux*`, `ps-aux*` | Views or searches process snapshots |
| `cs <case>` | `/upload/ftp/<case>` | Jumps straight into a case directory |
| `ff <name>` / `ft <text>` | Current directory | Case-insensitive filename search / binary-safe colored recursive text search |
| `json <file>` | Any `.json` file | Pretty-prints minified JSON with color via `jq` into `less` |
| `alert` | Any command | Rings terminal bell and prints `[DONE]`/`[FAIL]` (e.g., `nstriage -q; alert`) |

---

### E. PCAP & SSL/TLS Decryption Suite (`tshark` / `editcap`)
Triage and decrypt packet captures directly on the FreeBSD server before downloading them to your laptop:
```bash
pcap-inject sslkeys.log trace.cap                 # Embeds TLS keys into trace.pcapng (opens pre-decrypted in Wireshark)
pcap-inject sslkeys.log trace.cap decrypted.pcapng
pcap-sni trace.cap                                # Lists TLS ClientHello versions and SNI hostnames
pcap-http trace.cap                               # Lists HTTP requests (time, src/dst, method, host, URI)
pcap-conv trace.cap                               # TCP conversation summary
pcap-endp trace.cap                               # Top IP endpoints
pcapinfo trace.cap                                # Packet count, duration, and capture metadata (capinfos)
pcapmerge combined.pcap part1.cap part2.cap       # Merges split traces (mergecap)
```
*(Includes custom tab-completion for `pcap-inject`: arg 1 completes `.log`/`.keys`/`.sslkeys`/`.txt`; arg 2 completes `.pcap`/`.pcapng`/`.cap`/`.trace`.)*

---

## Real-World Workflow Playbooks

### Playbook 1: First 30 Seconds of a New Support Bundle
```bash
cs 83012345       # Enter case folder
nstriage -q       # Auto-picks bundle, runs Phase 1 + Executive Scorecard, saves report
```
Check the **Executive Scorecard** at the bottom. If Phase 2 `show` outputs are needed, run `nstriage` (full) or `nsshow`.

### Playbook 2: "Users Can't Connect to `app.company.com`" (VIP-to-Backend + SSL Check)
```bash
nsips app.company             # See full CS -> LB -> ServiceGroup -> Backend IPs + Wireshark filter
nslist app.company            # Inspect monitors, policies, SSL profile, and live UP/DOWN state
nscerts app.company           # Verify cert expiry, intermediate chain, and binding
nsnotice                      # Check if backend monitors were flapping
```

### Playbook 3: "Nothing Changed, It Just Broke Yesterday"
```bash
nsdiff                        # Compare ns.conf vs ns.conf.0 or ns_running_config.conf
nstime "Nov 14 10:1"          # Correlate ns.log and messages around the exact failure minute
```

### Playbook 4: Customer Uploaded an Encrypted `nstrace` + `sslkeys.log`
```bash
pcap-sni trace.cap                          # Verify client TLS version & SNI hostname in 2 seconds
pcap-inject sslkeys.log trace.cap           # Produces trace.pcapng with keys embedded
pcap-http trace.pcapng                      # Inspect decrypted HTTP requests directly in CLI
```

---

## Part 2: The AI Prompt Architecture

This repository includes two specialized prompts designed to turn any LLM into a disciplined **Senior NetScaler Escalation Engineer** mentoring frontline support:

1. **`NetscalerNewCasePrompt.md` (Case Start, Live Chat & Closure):**
   * **Data-Driven Discipline:** Uses "Probable Cause" instead of "Root Cause" until proven by logs or packet captures.
   * **Strict Customer-Facing Formatting:** Generates pure, copy-pasteable plain text (zero Markdown artifacts) for customer emails and live chat.
   * **Log-Collection Hygiene:** Exhausts live CLI/GUI checks before requesting a bundle; enforces `set audit syslogParams -logLevel DEBUG` before reproduction; requires SSL Master Keys for `nstrace` and HAR files for browser/StoreFront issues.
   * **State-Based Pacing:** Automatically adapts between **State 1 (Initial Triage / Email)**, **State 2 (Rapid-Fire Live Chat)**, and **State 3 (Case Closure, Mentorship Lesson & Cross-Geo Handover)**.
2. **`BundleDropPrompt.md` (Offline Bundle Handoff):**
   * Drop this into your active AI thread the moment a customer uploads a support bundle. It hands the AI your exact `.bashrc` command reference so it guides you step-by-step with both your toolkit commands and native raw fallbacks.

---

## Part 3: The Ultimate Live Troubleshooting Cheat Sheet

This cheat sheet is designed for live troubleshooting, rapid log collection, and surgical isolation of NetScaler issues spanning ADC, Gateway, SSL, and GSLB. *(Also available directly in your terminal via `lcsh`.)*

### 1. BASELINE & QUICK TRIAGE (Always Collect First)
Before diving into traces, establish the state of the appliance.

-   **Appliance Info:** `show version` | `show ns ip` | `show system` | `show hardware`
-   **Health & CPU:** `stat system` | `show cpu` | `show memory` | `top -b -n 1` (FreeBSD shell)
-   **HA State:** `show ha node` | `show ha syncFailures`
-   **Network/Routing:** `show interface all` | `show route` | `show arp`
-   **Licensing:** `show ns license` | `show ns licenseparameters` | `show ns licenseservers`
-   **Time Sync (Critical for SAML/Kerberos/Logs):** `show ntp status` | `show ntp server`
-   **Save Config (Diff Check):** `save config` then compare with running.

### 2. TSE CHEAT CODE (Issue -> Log Mapping)
Use this memory trick to immediately jump to the right log based on the symptom.

| Symptom / Issue Type | Primary Log / Action to Collect |
| :--- | :--- |
| **Login / Auth Failure** | `/tmp/aaad.debug` + `/var/log/ns.log` |
| **App Launch / ICA Failure** | `nstrace` + `/var/log/ns.log` |
| **SSL Handshake Failure** | `nstrace -mode SSLPLAIN` + `sslkey` |
| **Performance / Slowness** | `newnslog` + `nstrace` |
| **Disconnects / Drops** | `nstrace` + `/var/log/ns.log` |
| **Crash / Hang** | `/var/crash` + `show techsupport` |
| **Unknown / Routing** | `nstrace` + `netstat -rn` (topology) |

### 3. CRITICAL LOG LOCATIONS
Run these paths from the FreeBSD `shell`.

-   **Customer Traffic (VPN, AppFW, AAA):** `/var/log/ns.log`
-   **System/OS Traffic (Hardware, Routing, L2):** `/var/log/messages`
-   **Monitor State Changes:** `/var/log/notice.log`
-   **Binary Telemetry/Performance:** `/var/nslog/newnslog`
-   **Live Authentication Debug:** `/tmp/aaad.debug` (Must run `cat /tmp/aaad.debug` *during* the issue)
-   **Packet Traces:** `/var/nstrace/`
-   **Core Dumps:** `/var/core/` and `/var/crash/`
-   **Configuration File:** `/nsconfig/ns.conf`

### 4. SSL / TLS & NSTRACE DECRYPTION
When troubleshooting SSL handshake failures, cipher mismatches, or collecting decrypted payloads.

**Golden Rule for SSL Tracing:**
1. Enable SSL Keys: `set ns param -sslkey ALL` (NetScaler CLI)
2. Start Trace: `start nstrace -size 0 -mode SSLKEYLOG` (NetScaler CLI)
3. *Reproduce the issue.*
4. Stop Trace: `stop nstrace`
5. Extract Keys: `cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log` (FreeBSD Shell)
6. **Wireshark Analysis:**
   * *Fastest (on analysis server):* `pcap-inject sslkeys.log <trace.cap>` -> open `.pcapng` in Wireshark already decrypted.
   * *Manual (in Wireshark):* Edit -> Preferences -> Protocols -> TLS -> (Pre)-Master-Secret log filename -> Browse to `sslkeys.log`.

**Common SSL Errors:**
-   `SSL_ERROR_RX_MALFORMED_HELLO`: Client/Protocol mismatch.
-   `SSL Alert - Handshake Failure`: Cipher/Protocol mismatch.
-   `ERR_SSL_PROTOCOL_ERROR`: TLS version/cipher not supported.
-   `Certificate verify failed`: Cert chain / CN / Expired cert.

### 5. LOAD BALANCING & SLOWNESS TRIAGE

**Load Balancing Config & Health:**
-   `show lb vserver <name>`
-   `show service <name> -detail` (Check state, current connections, response time)
-   `show serviceGroup <name>` (Check member states and monitors)
-   `show lb monitor <name>`
-   `show lb monitor binding <vserver>`
-   `show persistence <policy>`

**Performance & Slowness:**
-   **End-to-End Latency Check:** `nstrace` + review `stat system`
-   **Connection Limits:** `show system internal conns` | `show system limits`
-   **Historical Telemetry:** `nsconmsg -K /var/nslog/newnslog -s totaled -d statns`
-   **Live Events / Drops:** `nsconmsg -d event` | `nsconmsg -d consmsg`
-   **High CPU w/ SSL:** Check `stat ssl`. If handshake times are high, CPU is likely choking on SSL offload.

### 6. CITRIX GATEWAY & SECURE ACCESS (ICA PROXY FLOW)
Follow this exact Wireshark / Packet flow to isolate exactly where a Gateway launch fails.

**Packet Flow & Wireshark Filters:**
1.  **DNS Resolution:** `dns && udp.port == 53`
2.  **TCP & TLS Handshake (to Gateway):** `tcp.port == 443 || tls`
3.  **Authentication (LDAP/Kerberos):**
    *   Check `/tmp/aaad.debug`
    *   Wireshark: `ldap || tcp.port == 389 || tcp.port == 636` OR `kerberos`
4.  **SSO to StoreFront (Token/Cookie):**
    *   Wireshark: `http contains "SAML" || http`
5.  **Resource Enumeration (XML Broker):**
    *   Wireshark: `xml || http && ip.addr == <DDC_IP>`
6.  **Desktop Launch (ICA File Generation):**
    *   Wireshark: `http contains ".ica" || http.request.uri contains "launch"`
7.  **HDX Session Establish (Connecting to VDA):**
    *   ICA (TCP): `tcp.port == 1494`
    *   Session Reliability/CGP (TCP): `tcp.port == 2598`
    *   EDT/DTLS (UDP): `udp.port == 443`

**Common Gateway Failure Points:**
-   **Auth Fails:** Invalid credentials, AD connection blocked (Port 389/636).
-   **No SSO Cookie:** StoreFront to DDC communication broken.
-   **No ICA File:** Broker/Assignment problem (Check StoreFront event logs).
-   **SYN Retries to VDA:** Firewall blocking Ports 1494/2598 from NetScaler SNIP to VDA IP.

**Secure Access Client Log Locations (EPA / VPN):**
-   **Windows:** `%ProgramData%\Citrix\Secure Access Client\Logs`
-   **macOS:** `/Library/Logs/Citrix/Secure Access Client/`
-   **Linux:** `/var/log/citrix/secure-access-client/`

### 7. GSLB (GLOBAL SERVER LOAD BALANCING) PACKET FLOW
Troubleshooting multi-site GSLB configurations.

**GSLB Key Ports (Default):**
-   **DNS:** `UDP/TCP 53`
-   **MEP (Metrics Exchange):** `TCP 3011` (Plaintext) or `TCP 3009` (SSL)
-   **Monitors:** `TCP 80` (HTTP) or `TCP 443` (HTTPS)

**GSLB Wireshark Filters:**
-   **DNS to/from GSLB:** `dns && ip.addr == <GSLB_IP>`
-   **MEP Between Sites:** `tcp.port == 3011 || tcp.port == 3009`
-   **Monitor Traffic:** `ip.addr == <Monitor_IP>`

**GSLB Troubleshooting Guide:**

| Symptom | Wireshark Clue | Possible Cause | How to Fix |
| :--- | :--- | :--- | :--- |
| **No GSLB Response** | No DNS response or SERVFAIL/NXDOMAIN | ADNS down, VIP not reachable, DNS misconfig | Check ADNS service, NSIP/Service IP reachability |
| **Wrong Site Returned** | DNS response with sub-optimal IP | MEP down between sites (metrics not shared) | Check TCP 3011/3009, firewalls, MEP state |
| **MEP Down** | No packets on 3011/3009 or TCP RST | Firewall blocking, routing issue, SNIP missing | Allow TCP 3011/3009, verify SNIP/VIP routing |
| **Monitor Down** | Probe fails (TCP RST / Timeout) | Backend service down or port blocked | Check server health, port bindings |

**CLI Commands for GSLB:**
-   `show gslb site` (Check MEP State: UP/DOWN)
-   `show gslb service`
-   `show gslb monitor`
-   `show gslb vserver`

---
*Built for NetScaler Frontline & Escalation Engineers.*
