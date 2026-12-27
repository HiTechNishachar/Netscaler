<div align="center">

# NetScaler Support & Analysis Toolkit (`v3.3`)

**Open any NetScaler support bundle, backup, or `ns.conf` on your FreeBSD analysis server and know what broke in 60 seconds—without digging through 50 folders by hand.**

![Version](https://img.shields.io/badge/version-3.3-0ea5e9?style=for-the-badge)
![Safety](https://img.shields.io/badge/customer%20files-100%25%20Read--Only-16a34a?style=for-the-badge)
![Auto-Detect](https://img.shields.io/badge/smart%20detector-Bundles%20%7C%20Backups%20%7C%20ns.conf-6366f1?style=for-the-badge)
![Tests](https://img.shields.io/badge/self--tests-142%2F142%20PASS-16a34a?style=for-the-badge)

<br>

[What Is This?](#-what-is-this-in-30-seconds) •
[Install & Share](#-quick-install--team-sharing) •
[The Story: Every Command Explained](#-a-day-in-the-life-how-every-command-works-a-real-case-story) •
[The Finale: `nsdeep`](#-the-finale-how-one-command-nsdeep-ties-the-whole-story-together) •
[Common Issue Playbooks](#-real-world-issue-playbooks-the-8020-field-guide) •
[Live Bridge Cheat Sheet](#-live-customer-bridge-cheat-sheet-netscaler-141-on-box-only) •
[Repo Guide](#-repository-layout--toolkit-maintenance)

</div>

---

## 👋 What Is This? (In 30 Seconds)

When a customer uploads a NetScaler support bundle (or two HA nodes + Console + Agent + a backup) to `/upload/ftp/<CASE>/`, you normally spend 30–45 minutes doing repetitive chores: finding `ns.conf`, checking `df` for full disks, unzipping or `zgrep`ping `.gz` logs, checking `showcmds.txt` for expired certs or DOWN VIPs, and tracing which backend IP belongs to which vServer.

**This toolkit turns those 30–45 minutes of manual hunting into simple, memorable Bash commands.**

Three things you should know right away:
1. **100% Read-Only on Customer Data:** It **never** unzips `.gz` files in place, never edits customer files, and never runs destructive flags like `show -gz`. Compressed logs are read straight into RAM (`zgrep`/`zcat`), and any saved reports go into one clean folder: `<CASE_NUM>_triage/`.
2. **Smart File Detector (No Need to Tell It What You Uploaded):** You don't need different commands for different NetScaler products. Run a command from anywhere—deep inside `var/log/`, at a bundle root, or at the case folder—and the toolkit automatically figures out what the customer uploaded:
   - **NetScaler ADC** (`VPX`, `VPX-on-SDX`, or physical `MPX`)
   - **NetScaler BLX** (Linux software appliance)
   - **NetScaler SDX** (Management Service SVM + XenServer Dom0 `bug-report-*`)
   - **NetScaler Console (ADM)** (`.mps` + automatically links `.provisioning` & `.stylebooks` siblings)
   - **NetScaler Console Agent** (Cloud or On-Prem + SDC)
   - **Full Backup (`backupfull.tgz`)** or **Basic Backup (`backupbasic.tgz`)**
   - **Standalone `ns.conf` file**
3. **You Only Have to Memorize 4 Commands to Start:**
   ```bash
   cs 101988420   # 1. Jump into /upload/ftp/101988420
   nsdeep -q      # 2. Run the automated triage & build ONE WinSCP-ready folder (101988420_triage/)
   rec            # 3. (Optional) Record your manual commands cleanly to plain text
   lcsh           # 4. On a live customer call? Prints copy-paste NetScaler 14.1 CLI/shell commands
   ```
   *(Every single command in this toolkit also accepts `-h` for instant plain-English help, e.g. `nsgw -h` or `nsdiff -h`.)*

---

## ⚡ Quick Install & Team Sharing

### 1. First-Time Install (Your FreeBSD Analysis Server / Linux)
Paste this one-liner once into MobaXterm / PuTTY / Windows Terminal:

```bash
T=$(mktemp -d /tmp/ns_init.XXXXXX) && \
curl -fsSL https://github.com/HiTechNishachar/Netscaler/archive/refs/heads/main.tar.gz -o "$T/r.tar.gz" && \
tar -xf "$T/r.tar.gz" -C "$T" && \
mkdir -p ~/.ns_toolkit && \
cp "$T"/Netscaler-main/ns_toolkit/bashrc_loader.sh ~/.bashrc && \
cp "$T"/Netscaler-main/ns_toolkit/load_toolkit.sh "$T"/Netscaler-main/ns_toolkit/[0-9][0-9]_*.sh "$T"/Netscaler-main/ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/ && \
chmod 711 ~ && chmod -R a+rX ~/.ns_toolkit && \
rm -rf "$T" && source ~/.bashrc && nscheck
```

### 2. Stay Updated in One Command
```bash
nsupdate                   # Pulls latest scripts from GitHub, validates syntax/LF before replacing, and reloads
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc
```

### 3. Share With Colleagues (Zero Maintenance for Them)
Colleagues on the same analysis server do **not** copy any files—they add **one line** to their own `~/.bashrc`:
```bash
source /home/CITRITE/brahmadatt.mishra/.ns_toolkit/load_toolkit.sh
```
Every time you run `nsupdate`, your whole team gets the update automatically on their next login (or by typing `nsreload`).

---

## 📖 A Day in the Life: How Every Command Works (A Real Case Story)

Instead of throwing a giant alphabetical glossary at you, let's follow **one realistic Friday afternoon P1 case** from start to finish. By the end of this story, you will know **what every single command does, what happens behind the scenes when you press Enter, what flags exist, and how everything comes together under `nsdeep`.**

> **The Ticket (`Case 101988420`):**
> *"After last week's maintenance, external users can't launch Citrix apps through NetScaler Gateway (internal users work fine!), our Billing VIP is intermittently throwing 503s, GSLB failed over weirdly, and NetScaler Console is still alerting on an old CVE even though we upgraded. Also, we swear nothing changed!"*
>
> **What the customer uploaded to `/upload/ftp/101988420/`:**
> Two ADC HA bundles (`Primary` + `Secondary`), a NetScaler Console bundle (`.mps`), a Console Agent bundle, an SDX bundle, a Full Backup from last month, and a packet capture (`nstrace1.cap` + `sslkeys.log`).

---

### Chapter 1: Arriving at the Case Folder (Navigation, Search & Recording)

You open SSH to the FreeBSD analysis server. First, you need to get to the case folder, see what's inside, and make sure you don't lose your work.

| Command & Flags | What Happens When You Run It (Story & Under the Hood) |
| :--- | :--- |
| **`cs 101988420`** | **Jumps straight to `/upload/ftp/101988420`.** Saves you typing `/upload/ftp/...` twenty times a day. |
| **`ll`** / **`lr`** / **`llr`** | Quick directory views: `ll` runs `ls -lah` (human sizes + hidden files), `lr` runs recursive `ls -lahR`, and `llr` draws a clean ASCII folder tree so you can see how the customer extracted the archive. |
| **`nsctx`**<br>Flag: **`-r`** (reset cache) | **Tells you what the Smart File Detector sees right now.** Run it inside any folder (or at the case root) and it prints: which bundle root is active, what type it detected (`ADC`, `BLX`, `SDX`, `ADM`, `ADM_AGENT`, `BACKUP_FULL`, `BACKUP_BASIC`, or `NSCONF`), whether it auto-linked SDX Dom0 or Console `.provisioning`/`.stylebooks` folders, where `ns.conf` and `showcmds.txt` are, and where saved reports will land. Use `nsctx -r` if you just extracted a new bundle and want a fresh scan. |
| **`nsroot`** | Deep inside `var/log/` or `nsconfig/ssl/` and want to jump back? `nsroot` `cd`s you straight back to the top of the active bundle. |
| **`ff <name>`** | **Find files by name** (case-insensitive recursive search). Example: `ff laslicinfo` or `ff '*.csv'`. Auto-opens in `less` only if output exceeds 500 lines. |
| **`ft <text>`** | **Find text inside files** (`grep -iIHrn`, skips binary garbage, safely handles text starting with `-`). Example: `ft 10.20.1.50` or `ft 'errorcode: 2138'`. |
| **`json <file>`**<br>Alias: **`jsonv`** | **Pretty-prints a JSON file in color** using `jq` (great for `.laslicinfo` or `deployment_info.json`). |
| **`rec`**<br>Subcommands: **`rec status`**, **`rec stop`** | **Starts your flight recorder.** Before running manual commands, type `rec`. Behind the scenes it starts FreeBSD `script`, turns off the 500-line pager so nothing pauses, and when you type `rec stop` (or `exit`), it strips all ugly terminal color codes and saves a spotless plain-text transcript to `<CASE>_triage/<Node>/<CASE>_<Node>_06_session_rec.txt`. Safety net: it auto-stops if you leave the folder or sit idle for 2 hours. |
| **`<command>; alert`** | Rings the terminal bell and prints green `[DONE]` or red `[FAIL]` when a slow command finishes (also fires automatically when `nstriage` and `nsdeep` complete). |

---

### Chapter 2: Meeting the Appliance & Mapping the Traffic

You step into the Primary ADC bundle (`cd collector_P_10.10.1.10_*`). Before reading a single log line, you want the basics: *What box is this? What build? What timezone? What VIPs talk to what backend servers? And did someone really "change nothing"?*

#### `sysinfo` — Your 5-Second Appliance ID Card
* **What happens when you run it:** Reads `dmidecode.out` (falling back to `show hardware` if absent), `ns.conf`, `showcmds.txt`, `sysctl-a.out` / `top-b.out`, `uname-a.out`, `uptime.out`, and checks appliance time using a 3-step fallback (`shell/date.out` or Dom0 `curtime.out` → `showtech_info.out`/`showcmds.txt` → calculating local-vs-GMT offset right out of `var/log/ns.log` + showing configured NTP servers).
* **What you see:** Hardware type (`VPX`, `VPX-on-SDX`, `MPX`, `BLX`, `SDX`, `Console`, `Agent`, or `Backup`), exact firmware build, serial/Host ID, HA Primary/Secondary state, whether **Admin Partitions** are active (reminding you not to miss them!), exact clock/timezone, uptime, CPU count, and RAM.
* *In our story:* You immediately see it's an `NS14.1 Build 73.49` Primary node, running in `CST`, with 4 vCPUs and 8 GB RAM.

#### `nsips` — The Traffic Map & Wireshark Filter Generator
* **What happens when you run it:** Parses `ns.conf` (even when object names have spaces like `"Billing Prod VIP"` or use IPv6!) and links Frontend Content Switching VIPs → LB/VPN VIPs → Services/ServiceGroups → Backend Server IPs & Ports.
* **Flags & uses:**
  * `nsips` — Prints all NSIPs, SNIPs, Virtual Servers, and Backend Servers with their bound ports.
  * `nsips Billing` *(or any VIP name / IP)* — **Traces the entire path** for that app (`CS -> LB -> ServiceGroup -> Backend IPs:Ports`) and prints a ready-to-copy Wireshark filter (`ip.addr == ...` or `ipv6.addr == ...`).
  * `nsips -w Billing` — Prints **only** the copy-paste Wireshark filter (zero extra text).
  * `nsips -v [filter]` — Lists Virtual Servers only.
  * `nsips -s` — Shows NSIP, SNIPs, VLAN bindings, NetProfiles (custom source IPs), and static routes.
  * `nsips -p <partition>` — Inspects a specific Admin Partition's `ns.conf` instead of the default partition.

#### `nslist` — Inspecting Any vServer, Service, or ServiceGroup Up Close
* **What happens when you run it:** Shows clean tables of all configured objects, OR zooms into a single object and pulls its definition, bindings (members, monitors, policies), SSL profile/cert bindings, AND live `State:` from `showcmds.txt` all in one screen.
* **Flags & uses:**
  * `nslist` — Lists all Virtual Servers, Services, and ServiceGroups.
  * `nslist -v [filter]` / `-s [filter]` / `-g [filter]` — Lists only vServers / Services / ServiceGroups (with member counts).
  * `nslist <name>` *(same as `nslist -d <name>`)* — Dumps everything about that one object (add/set, bindings, SSL, live status).
  * `nslist -p <partition>` — Inspects objects inside a specific Admin Partition.

#### `nsdiff` — Catching "Nothing Changed" Red-Handed
* **What happens when you run it:** Compares saved `ns.conf`, `shell/ns_running_config.conf`, older `ns.conf.0`, pre-upgrade snapshots (`ns.conf.NS*`), or even two different bundles. It is smart enough to filter out noisy implicit defaults that `ns_running_config.conf` prints—and checks `Last Config Saved Time` vs `Last Config Changed Time` in `showcmds.txt` so it only flags real unsaved changes.
* **Flags & uses:**
  * `nsdiff` — Opens an **interactive 2-step menu** listing every config file in the bundle with its firmware version, saved timestamp, and size, so you can pick Base (`-`) and Target (`+`).
  * `nsdiff -q` — Instant 1-line check: did someone forget `save ns config`?
  * `nsdiff -f` — Non-interactive full diff (structural added/removed commands + unsaved parameter changes if `Saved < Changed` + `ns.conf.0` and pre-upgrade `ns.conf.NS*` history). Also works on Full Backups!
  * `nsdiff <dirA/> <dirB/>` *(or `<fileA> <fileB>`)* — Directly diffs `ns.conf` between two bundles (e.g., Primary vs Secondary, or Before vs After upgrade).
* *In our story:* Running `nsdiff -q` catches 3 unsaved commands in running config, and `nsdiff -f` shows someone edited a backend monitor right after the upgrade!

#### `nscfg` — Searching Across Current & Historical Configs
* `nscfg` (no args) — Steps through `ns.conf`, `ns.conf.0`, `ns.conf.1`, etc. one by one.
* `nscfg <pattern>` — Greps across **every** `nsconfig/ns.conf*` file at once (great for proving when an IP or policy disappeared).

---

### Chapter 3: Checking the Usual Suspects (SSL, Licensing, HA, GSLB & Static Audits)

Now you check the silent killers that cause 70% of escalations.

#### `nscerts` — SSL Certificate, Chain & Key-Match Auditor
* **What happens when you run it:**
  * On a **full support bundle:** Reads `show ssl certKey` from `showcmds.txt`, flags `[EXPIRED]` and `[SOON]` (<100 days), walks the entire `link ssl certKey` intermediate chain (even when cert names have spaces!), and tells you the exact vServers/Services using each expired cert.
  * On a **Full Backup (`BACKUP_FULL`)** where `showcmds.txt` doesn't exist: Automatically runs **offline `openssl`** directly against the `.crt`/`.key` files in `nsconfig/ssl/` to catch expired certs, weak SHA-1 certs, missing files, AND **cert-to-private-key mismatches**!
* **Flags & uses:**
  * `nscerts` — Summary of all certs + chains & bindings for any expired certs.
  * `nscerts -e` — Show **only** expired certs and exactly where they are bound.
  * `nscerts -b [filter]` — List all cert chains (`link ssl certKey`) and all SSL vServer/Service bindings.
  * `nscerts <name>` — Deep dive on one cert (or partial name match).

#### `nslic` — Licensing & LAS (License Activation Service) Auditor
* **What happens when you run it:** Extracts `show ns license`, `licenseparameters`, and `licenseservers` from `showcmds.txt`; decodes `nsconfig/license/.laslicinfo` JSON (showing Customer CCID, OrgID, PEM, build, activation type); detects Online JWT vs. Offline LAS blobs; checks `las_cert.pem` active expiry with `openssl`; surfaces Full-Backup `las_key_pair/` & `xml/report.xml`; flags deprecated legacy `.lic` files that conflict with LAS on 14.1-66.x+; and scans newest logs for grace-period or expiration warnings.

#### `nsha` — High Availability State & Sync Failures
* **What happens when you run it:** Pulls `show ha node` and `show ha syncFailures` from `showcmds.txt` (falling back to `show_ha.txt` or `newnslog` HA events if needed), and tails `var/nssynclog/sync_batch_status.log` so you immediately see `STAYSECONDARY`, propagation issues, or the exact command breaking HA sync.

#### `nsgslb` — GSLB & MEP Sync Auditor *(New in v3.3)*
* **What happens when you run it:** Reads GSLB sites, vServers, and services from `shell/gslb_running_config.conf` or `ns.conf`, then pulls live `show gslb site` (MEP UP/DOWN) and `show gslb syncStatus` from `showcmds.txt` (plus `var/netscaler/gslb/*` if manually collected).
* **Flags & uses:** `nsgslb` (all GSLB) or `nsgslb <site_or_app>` (filtered).
* *In our story:* `nsgslb` immediately shows Remote Site EU is `DOWN (MEP connection failed)`!

#### `nsaudit` — Static Config & Upgrade Blocker Inspector
* **What happens when you run it:** Performs a deep static health check of `ns.conf` (and backup files)—**zero runtime logs required**, so it works identically on full bundles, Full/Basic Backups, and standalone `ns.conf` files!
* **Flags & uses:**
  * `nsaudit` — Runs all 4 sections below and prints a Critical/Warning summary.
  * `nsaudit --upgrade` — Finds **classic policies** (`ns_true`, `REQ.HTTP.*`, classic AAA/Filter/VPN), deprecated 14.1 commands, legacy `.lic` files, SSL `defaultProfile` status, and weak TLS (`SSLv3`/`TLS1.0`/`TLS1.1`).
  * `nsaudit --bindings` — Finds active SSL/VPN vServers with **no cert bound** (smart enough to ignore disabled vServers), `-SNICert` VIPs missing a default fallback cert, missing cert files in `nsconfig/ssl/`, empty LB vServers, CS actions pointing to missing/disabled LBs, and configured features that were never enabled.
  * `nsaudit --aaa` — Maps the nFactor policy flow, flags plaintext LDAP (port 389), SAML actions missing `-samlSigningCertName` or `-relaystateRule`, Gateway VIPs missing STA servers, and missing `LoginSchema` XML files.
  * `nsaudit --backup` — Checks USIP without PBR (asymmetric routing trap), missing default route, `STAYSECONDARY`/`STAYPRIMARY`, `haMonitor OFF`, `ZebOS.conf` (BGP/OSPF), `ntp.conf`, `rc.netscaler`, AppFW/Bot signatures, KEK keys, and Full-Backup restore keys (`.F1.key`, `.F2.key`, `.skf`, `.nscfg_hostuid`).
  * `nsaudit -p <partition>` or `nsaudit /path/to/any_ns.conf` — Audits a specific partition or standalone file.

---

### Chapter 4: Ending the "Works Internally, Fails Externally" Ping-Pong

Now for the biggest complaint in the ticket: *"Internal CVAD launches work, so it MUST be NetScaler Gateway!"*

#### `nsgw` *(alias: `nscvad`)* — The Gateway ↔ CVAD Boundary Investigator
* **What happens when you run it:** Builds an **8-section proof report** in one pass:
  1. Lists every Gateway VPN vServer, Session Policy/Action (`storefrontUrl`, `ssoDomain`, `SSO`, `ICAProxy`), StoreFront/Callback LB VIPs, SNIPs, and warns if `vpn nextHopServer` is lingering on a single-hop setup.
  2. Lists every configured `-staServer` binding and parses live `showcmds.txt` STA `UP`/`DOWN` status & Auth IDs.
  3. Audits every Gateway, AAA, StoreFront, and SAML certificate (live `showcmds` OR offline `openssl` on Full Backups) + intermediate chains + SNI fallback.
  4. Audits nFactor, LDAP, SAML, `LoginSchema` XMLs, and `ntpd.log*` clock skew.
  5. Breaks newest logs into **5 Launch Stages**: **(A)** Auth → **(B)** StoreFront SSO & HTTP 401/403/5xx (incl. `httpaccess-vpn.log*`) → **(C)** STA Ticket Validation → **(D)** ICA/HDX/EDT/VDA Tunnel → **(E)** StoreFront/DDC Monitor Flaps — plus `vpndebug.log*`, `portaltheme.log` (broken RfWebUI themes), Full-Backup `ns-sftrust.cert`, and captured `aaad.debug`.
  6. Prints an automated **Boundary Verdict** separating NetScaler-side fixes from CVAD/StoreFront/Firewall indicators.
  7. Prints **pre-filled live 14.1 CLI/shell checks**, linked `nstrace -mode SSLKEYLOG -link ENABLED` commands, and **exact Wireshark display filters** already filled with this appliance's SNIPs.
  8. Prints a **ready-to-paste internal handoff note** for the CVAD team with exact VIPs, SNIPs, STA counts, and log evidence.
* **Flags & uses:**
  * `nsgw` / `nscvad` — Prints the full report in terminal (auto-pages if >500 lines).
  * `nsgw -s` — Saves a clean plain-text copy to `<CASE>_triage/<Node>/<CASE>_<Node>_07_gw_cvad_report.txt`.
  * `nscvad jdoe` *(or a client IP)* — Filters all 5 launch stages to just that failing user or IP.
  * `nsgw -p <partition>` — Audits Gateway inside an Admin Partition.
* *In our story:* `nsgw -s` proves `ddc2.corp.local` STA is `DOWN`, user `jdoe` logged in cleanly, and the ICA tunnel to VDA `10.70.3.50:2598` timed out past the SNIP—ending the ping-pong in 10 seconds.

---

### Chapter 5: Checking Overall Health, Security & Raw Logs

Now you want to sweep for hidden crashes, disk issues, monitor flaps, security indicators, and raw log lines.

#### `nstriage` — The 5-Second Master Health Audit & Executive Scorecard
* **What happens when you run it:** Runs a complete, bundle-aware silent-killer sweep and saves plain-text output to `01_nstriage_report.txt`:
  * On **ADC / BLX / MPX:** Checks disk & inode usage (smart enough to ignore FreeBSD's read-only RAM root `/` while checking `/` on Linux BLX), core/crash dumps (including MPX `var/core/1/`, `UNO_*.txt` crash signatures, and `core_not_uploaded.out`), crash-anchored log sweep around the crash hour, ARP/MAC flapping, NTP clock steps + `vmtoolsd` clock-war, RAM-to-vCPU sizing, accurate MPX IPMI & SMART (`RAW > 0`), LAS/legacy `.lic`, HA & `error_ns.conf`, unsaved config drift, bound vs. unused expired SSL certs, live Gateway STA `DOWN`, live GSLB MEP `DOWN`, custom monitor `nsumond.log`, `signedexe.log` tampering, DOWN entities, AAA/WAF/monitor flaps, `[TELEMETRY]`, and `nsaudit` blockers.
  * On **Console / Agent / SDX:** Checks disk & top PostgreSQL table hogs, `[TELEMETRY]` verdict, PostgreSQL/PGXL/corruption logs, Agent cloud tunnel/SDC errors, LAS/CVE/Inventory errors, and on SDX: `xen.csv` reachability, `xen_health_*.csv`, IPMI, Dom0 RAID (`mdstat.out`), and Dom0 `df-alT.out`.
  * On **Backups / Standalone `ns.conf`:** Automatically switches to static/offline `nsaudit` + offline `openssl` SSL/LAS checks and skips live-only steps cleanly.
* **Flags & uses:**
  * `nstriage -q` — Quick mode (~5 sec): Phase 1 Scorecard only (skips server `show` script).
  * `nstriage -f` — Phase 1 Scorecard + fast server `show` subset (`nsshow -f`).
  * `nstriage` — Phase 1 Scorecard + full server `show` suite (`nsshow`).

#### `nsshow` — Safe Wrapper Around the Analysis Server's Built-In `show` Tool
* **What happens when you run it:** Runs the analysis server's `/netscaler/deva-tools/show` tool with the right flags for the detected bundle (`ADC`/`BLX`, `ADM`, `ADM_AGENT`, or auto-`cd`ing into SDX `Management_Service_*`), silences noisy Python `SyntaxWarning`s, blocks `-gz`/graph flags so customer files stay untouched, catches upstream `show` crashes cleanly, and saves to `02_show_triage.txt`.
* **Flags & interactive tip:**
  * `nsshow -f` — Fast subset (skips slow CPU/Mem/NIC and heavy ADM/SDX checks).
  * `nsshow --noprompt` — Skips the "Open in less?" prompt at the end.
  * **Pro tip:** Press **`s`** while any slow `show` check is running to skip just that one check!

#### `nssec` — The 7-Part Security & Threat Hunt
* **What happens when you run it:** Runs a high-signal compromise & security posture sweep and ends with `ALL CLEAR` or `REVIEW REQUIRED`:
  1. Suspicious processes / reverse shells (whitelists legitimate NetScaler/Agent daemons like `gunicorn`, `mastools_monit.sh`, `postgres`, `pitboss`).
  2. Unexpected `.php`/`.jsp`/`.py`/`.sh` webshells in `LogonPoint`, `var/vpn`, `ns_gui`, `themes`, `htmlinjection`.
  3. Persistence in `rc.netscaler`, `rc.local`, crontabs, and SSH `authorized_keys`.
  4. Local admin users, superuser bindings, weak TLS (`SSLv3`/`TLS1.0`/`TLS1.1`), and GUI/SSH enabled on SNIPs.
  5. Top failed & successful SSH/GUI logins (`auth.log*`) + risky CLI commands (`CMD_EXECUTED`).
  6. Top Gateway `LOGIN_FAILED` brute-force pairs, Citrix Bleed (`/oauth/idp/.well-known/openid-configuration`) probe counts, and AppFW/Bot block totals.
  7. *(New in v3.3)* Root shell command audit (`var/log/bash.log*` & `sh.log*`), Veriexec signed-executable alerts (`var/nslog/signedexe.log`), and notable MGMT HTTP hits (`httpaccess.log*`).

#### Raw Unfiltered Log Hunters, Crashes, Routing & `nsconmsg`
*(Unlike `nsdeep`'s deduplicated summary, every command below returns **100% raw lines** straight from the bundle and auto-pages in `less` only when output exceeds 500 lines.)*

| Command & Flags | What Happens When You Run It |
| :--- | :--- |
| **`nsnotice [filter]`** | Hunts backend monitor/service `UP`/`DOWN` flaps in `var/log/notice.log*` **plus** custom Perl user-monitor (`nssf.pl`, `nsldap.pl`) errors in `var/nslog/nsumond/nsumond.log`. |
| **`nshttp [filter]`** | Hunts HTTP `5xx` errors across **both** `httperror.log*` and `httperror-vpn.log*`. |
| **`nsauth [filter]`** | Pulls raw `AAA`, `SAML`, `LDAP`, `LOGIN`, and `EPA` events from `var/log/ns.log*`. |
| **`nsvpn [filter]`** | Pulls raw `sslvpn`, `STA ticket`, `ICA`, and `VPN_` lines from `ns.log*`, `nsvpn.log*`, and non-empty `vpndebug.log*` (excluding admin `CMD_EXECUTED` chatter). |
| **`nswaf [filter]`** | Pulls raw AppFW (`APPFW_*`) and Bot (`BOT_*`) blocks from `var/log/ns.log*`. |
| **`nsapi [filter]`** | Pulls NITRO API logins and JSON `errorcode`/`"severity": "ERROR"` lines from `var/log/nitro.log*`. |
| **`nslg [pattern]`** | No args: steps through `var/log/ns.log*` newest-first (reads `.gz` in RAM). With pattern: `zgrep`s all `ns.log*`. |
| **`nstime '<pattern>'`** | Searches `ns.log*`, `messages*`, `notice.log*`, and `nitro.log*` **simultaneously** for a timestamp window (e.g., `nstime 'Dec 24 12:0[0-5]'`). |
| **`nscrashes`** | Lists physical core/crash files (including MPX `var/core/1/`), `directory_listing.txt` inventory, pre-generated `UNO_*.txt` crash summaries, and warns if `offline_analysis/core_not_uploaded.out` exists. |
| **`nsboot`** | Hunts reboots, kernel panics, `savecore.log*`, `dmesg*`, and Linux `blx-boot.log` (filters out benign `debugger_on_panic` noise). |
| **`nsps [pattern]`** | Views or searches the process snapshot (`ps-aluxHwr.out` / `ps-aluxwr.out` / `ps-aux.out`). |
| **`nsroute [pattern]`** | Views or searches the routing table (`shell/netstat-rn.out`, or Dom0 `ip-route.out` on SDX). |
| **`nsoffline`** | Dumps pre-extracted HA/entity transition events from `offline_analysis/event_newnslog*`. |
| **`allnewnslog [mode] [interval]`** | Loops through **every** `var/nslog/newnslog*` folder running `nsconmsg -K <dir> -d <mode> [-T <sec>] -s disptime=1`. Default mode: `event`. Examples: `allnewnslog consmsg`, `allnewnslog stats 300`. |

---

### Chapter 6: The Other Side of the Fence (Console, Agent, SDX & Cross-Bundle Proof)

Now you want to solve the last mystery in the ticket: *"Why is NetScaler Console still showing an old CVE after we upgraded the ADC?"* — and check the Console Agent and SDX bundles too.

#### `nsmatch` — Comparing All Bundles in the Case Side by Side
* **What happens when you run it (from Case Root or inside any bundle):**
  1. Finds every extracted bundle in the case folder and automatically recognizes what kind of multi-bundle set you have (**ADC + Console/Agent**, **HA Pair**, or **Same-Node Before/After Snapshots** with automatic firmware jump callouts!).
  2. Prints a **Clock & Timezone Alignment Table** across every bundle so clock skew jumps off the page.
  3. Compares each **ADC's actual build** (`ns.conf`) against **what Console thinks it is running** (`var/mps/mpsdb/ns.csv` / `managed_device.csv`).
  4. Summarizes ADC NITRO API pollers (`ADM_User @ IP | Last OK`) and correlates newest `nitro.log*` / `admautoreg.log*` against Console/Agent logs.
* **Flags & uses:**
  * `nsmatch` — Auto-correlates everything in the case.
  * `nsmatch 10.10.1.10` or `nsmatch CVE-2025-9999` — Filters correlation to one IP or CVE.
  * `nsmatch -s` — Saves plain-text report to `<CASE>_triage/<CASE>_00_cross_bundle_match.txt`.
* *In our story:* `nsmatch` proves the ADC is on `14.1-73.49`, while Console's `ns.csv` still says `13.1-49.15` because `mps_inventory.log` is getting `HTTP 401 Unauthorized`! Instant stale-inventory CVE proof.

#### Dedicated Console (ADM), Console Agent & SDX Commands
| Command & Flags | What Happens When You Run It |
| :--- | :--- |
| **`mpshealth`** | Checks `/var` disk usage, **sorts Top 15 largest PostgreSQL tables** from `shell/disk_usage.txt`, collapses idle Postgres worker spam while keeping real `mas_*` daemons visible, shows HA/system health & cores. On **SDX**, also inspects SVM `xen.csv`, `xen_health_*.csv`, SVM & Dom0 IPMI/SEL, SR-IOV VF counts, Dom0 `df-alT.out`, software RAID (`mdstat.out`), QAT SSL (`qat-all.txt`), `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS` errors. |
| **`mpsdb [filter]`** | Audits PostgreSQL, PGXL, and Redis: `mpsdb`/`pg_catalog` counts, `db_distribution_mini.txt`, `DbCorruptionCheck.log` (counts healthy tables separately from real corruption), dated `postgresql-*.log*`, `pgxl_node_client_handler*.log*`, `pg_ctl.log`, DB purge, and Redis errors. |
| **`mpstelem [filter]`** | Audits Telemetry, CallHome, Logstream & ULFD: prints `[Verdict]` (`OK` / `FAILING` / `PROXY-TLS BLOCKED` / `TOKEN MISSING`), execution token, log size, last upload success vs. proxy/TLS errors (`nstelemetry.log*`, `tlmy_*`, `onprem_tlmy_diagnostics.py.log`, `lstream.log*`, `nsulfd.log*`). On **ADC/BLX**, checks `.callhome.conf`, `callhome*.log*`, `admparam.conf`, `admautoreg.state`, `admautoreg.log*`, and built-in agent logs in `var/log/` and `var/mastools/logs/`. |
| **`mpslic [filter]`** | Audits Console/SDX pooled & LAS licensing: parses `las_license_*.csv` cleanly (hiding giant raw JWT blobs and converting `token_exp` Unix timestamps into readable `YYYY-MM-DD [EXPIRED]`), `lmstat.out`, `cc_on_prem_las.log*`, `*cloud_connect_diagnostics*`, `mps_cloudconnect.log*`, and SDX `ProdlicSDK*.log*`. |
| **`mpsinv [filter]`** | Hunts NITRO/Inventory polling failures (`401`/`403`/TLS/timeout), `mps_event`/`mps_service` errors, AppFlow decoder drops (`mps_afdecoder*`), and errors inside linked `.provisioning` & `.stylebooks` sibling bundles. |
| **`mpscve [CVE \| IP]`** | Checks Security Advisory / CVE scans (`show --adm cve`, `cve_version_check.log*`, active + dated `cve_upgrade.log*`) and cross-checks `ns.csv` + last successful inventory sync + telemetry to prove stale-inventory false positives. |
| **`mpsagent [filter]`** | Deep-dives Console Agent health: DNS (`resolv.conf`), NTP/time-sync errors, Cloud tunnel & proxy (`407`/`502`/`503`)/mTLS blockers, `mps_cloudagent.log*`, self-healing/diag/upgrade logs, and `var/sdc/log/sdc.log*`. |
| **`mpslg <pattern>`** | One-command read-only `zgrep` across **every** Console/Agent/SDX log folder (`var/mps/log`, `var/sdc/log`, `var/ulflog`, linked `.provisioning`/`.stylebooks`, and SDX Dom0 `var/log`). |

---

### Chapter 7: Decrypting & Inspecting the Packet Capture (PCAP Tools)

The customer also uploaded `nstrace1.cap` and `sslkeys.log`. Instead of manually loading key logs in Wireshark every time you share the trace:

| Command | What Happens When You Run It |
| :--- | :--- |
| **`pcap-inject <keys> <in.pcap> [out.pcapng]`** | Uses `editcap` to embed the TLS master secrets directly inside a new `.pcapng` file (tab-completes key and capture filenames, never overwrites your original `.cap`). Anyone who opens the `.pcapng` in Wireshark sees decrypted HTTP/TLS immediately! |
| **`pcap-sni <trace>`** | Extracts TLS ClientHello source/dest IPs, TLS version, and SNI hostname as CSV via `tshark`. |
| **`pcap-http <trace>`** | Extracts HTTP request timestamps, IPs, method, Host, and URI as CSV via `tshark`. |
| **`pcap-conv <trace>`** / **`pcap-endp <trace>`** | Prints TCP conversation or IP endpoint summary tables via `tshark`. |
| **`pcapinfo`** / **`pcapmerge`** / **`pcap-ssl`** | Convenient shortcuts for `capinfos`, `mergecap -w`, and `editcap --inject-secrets tls`. |

---

## 🏆 The Finale: How One Command (`nsdeep`) Ties the Whole Story Together

Reading Chapters 1 through 7, you might be thinking:
> *"Wait—do I really have to remember and type 25 different commands on every single case?"*

**No! That is the whole point of `nsdeep`.**

Every single tool you just read about in Chapters 2–6 is an individual building block—great when you want to zoom in on one specific thing. **`nsdeep` is the automated director that runs the exact right building blocks in the right order, deduplicates noisy logs, adds clickable line-numbered Tables of Contents, correlates multi-node cases, and hands you ONE tidy folder to download over WinSCP.**

### What Actually Happens When You Run `nsdeep`

```bash
cs 101988420
nsdeep -q      # Fast live-call mode (~20–40 sec per node)
# OR:
nsdeep         # Full deep mode (5 rotated logs, full 'show', deeper dedup caps)
# OR:
nsdeep -a -q -t 'Dec 24 12:0[0-5]'   # Run on ALL bundles at once + extract a 5-min incident slice!
```

1. **Where you run it determines how it behaves:**
   - **Inside a bundle/backup:** Runs immediately on that node with zero prompts.
   - **At a case root (`/upload/ftp/101988420/`):** Automatically finds every extracted bundle, backup, and standalone `ns.conf` (skipping `Old/` folders and warning if any `.tgz`/`.zip` hasn't been extracted yet), shows a numbered picker (`1`, `1 3`, or `A` for ALL), runs each target cleanly in isolation, and **automatically runs `nsmatch -s`** whenever 2+ targets are processed.
2. **Every output lands in ONE unified WinSCP folder (`101988420_triage/`) — numbered in the exact order you should read them:**

```text
/upload/ftp/101988420/101988420_triage/
├── 101988420_00_cross_bundle_match.txt              <-- Read #1 (Multi-node): Clocks, build mismatch, firmware jumps & 2-way logs
├── P-10.10.1.10-24Dec2026_12_00/
│   ├── ..._01_nstriage_report.txt                   <-- Read #2: Executive Scorecard & all silent killers (from nstriage)
│   ├── ..._02_show_triage.txt                       <-- Read #6: Server 'show' suite output (from nsshow; skipped on Backups)
│   ├── ..._03_system_inventory.txt                  <-- Read #4: Line-numbered TOC + sysinfo, nsaudit, nsgw, nsgslb, nsips, nslist, nscerts, nsha, nslic, nssec, nsroute, nsps, nscrashes, nsboot, mpstelem
│   ├── ..._04_recent_logs.txt                       <-- Read #5: Line-numbered TOC + deduplicated Event Scorecards & timelines (+ -t slice; skipped on Backups)
│   ├── ..._05_config_diff.txt                       <-- Read #7: Saved vs Running + ns.conf.0 + ns.conf.NS* history (from nsdiff -f)
│   ├── ..._06_session_rec.txt                       <-- Your manual 'rec' transcript (never overwritten by nsdeep!)
│   └── ..._07_gw_cvad_report.txt                    <-- Read #3 (Auto on Gateway bundles): Gateway <-> CVAD proof & CVAD handoff note (from nsgw -s)
├── Console-10.10.1.40-24Dec2026/                    <-- Console gets 01, 02, 03 (mpshealth/db/telem/lic/inv/cve), 04
├── Agent-10.10.1.50-24Dec2026/                      <-- Agent gets 01, 02, 03 (mpshealth/agent/telem/lic/inv), 04
├── BackupFull-10.10.1.10-backupfull/                <-- Full Backup gets 01, 03 (with offline openssl SSL!), 05 (+ 07 if Gateway)
└── Conf-10.10.1.10-customer_ns/                     <-- Standalone ns.conf gets 01, 03 (+ 07 if Gateway)
```

> [!TIP]
> **Can I run `nsdeep -q` during a live call and then full `nsdeep` later?**
> Yes! Re-running `nsdeep` cleanly overwrites `00_`–`05_` and `07_` with deeper full-mode data (zero prompts, zero duplicates) while keeping your manual `06_session_rec.txt` transcript completely untouched.

### All `nsdeep` Flags at a Glance
| Flag | What It Does | When to Use It |
| :--- | :--- | :--- |
| **`-q`** *(quick)* | Fast `nsshow -f`, active + `.0` log only, 20k raw cap | Live customer calls or rapid first pass (under 30–60 sec) |
| *(no flags)* | Full `nsshow`, active + 5 rotated logs, 50k raw cap | Deep offline investigation after the call |
| **`-a`** *(all)* | Skips the case-root picker and processes **every** extracted bundle | Multi-node cases (HA pair + Console + Agent) |
| **`-t "<pattern>"`** | Appends a cross-log incident slice matching `<pattern>` to `04_recent_logs.txt` | When the customer gives an exact outage window (e.g., `-t 'Dec 24 12:0[0-5]'`) |

---

## 🎯 Real-World Issue Playbooks (The 80/20 Field Guide)

*80% of NetScaler escalations come down to the same repeat culprits. Match the customer's symptom below to jump straight to the right Live Box check OR Offline Bundle command.*

| Symptom / Case Type | Most Likely Culprits | Live Box Check (CLI / Shell) | Offline Bundle / Backup Command |
| :--- | :--- | :--- | :--- |
| **1. "Works Internally, Fails Externally" (Gateway ↔ CVAD)** | StoreFront Callback/Beacon/STA mismatch; Studio Access Control blocking Gateway; DDC STA `DOWN`; DMZ SNIP blocked to VDA (`TCP 1494/2598`, `UDP 443`); `vpn nextHopServer` trap; unlinked Gateway cert | `check vpn vserver <gw>` • `show vpn vserver <gw>`<br>`show vpn sfconfig` • `show vpn icaConnection` • `show vpn icaDtlsConnection`<br>`tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log` | **`nsgw -s`** *(or `nscvad <user>`)* — generates full 8-section boundary proof, pre-filled Wireshark filters & CVAD handoff note |
| **2. App / VIP Unreachable or HTTP 502 / 503 / 504** | Backend monitor marked service `DOWN` (bad `respCode`, expired backend cert, custom Perl monitor failing); LB has 0 members or CS targets a `DISABLED` LB; `USIP` without PBR | `show lb vserver <vs>` • `show service <svc> -detail`<br>`nsconmsg -K /var/nslog/newnslog -s ConLb=<IP> -d oldconmsg`<br>`/netscaler/monitors/nsumon-debug.pl <script>` • `curl -vk --interface <SNIP> https://<IP>` | `nsips <vip>` • `nslist <vip>` • `nsnotice <vip>` *(incl. `nsumond.log`)* • `nshttp` • `nsaudit --bindings` |
| **3. SSL / TLS Handshake Failures & Cert Errors** | Bound cert expired; missing intermediate (`link ssl certKey`); `-SNICert` bound with **no default fallback cert**; TLS/cipher mismatch; cert/private-key mismatch | `show ssl vserver <vs>` • `show ssl certKey <ck>` • `stat ssl`<br>`start nstrace -size 0 -mode SSLKEYLOG -link ENABLED` | `nscerts -e` • `nscerts <name>` *(runs offline `openssl` on Full Backups!)* • `nsaudit --bindings` |
| **4. Gateway / AAA / SAML / LDAP / nFactor Login Fail** | Clock skew (`ntpd` vs `vmtoolsd`) breaking SAML/Kerberos; missing SAML `-relaystateRule`/`-samlSigningCertName`; plaintext LDAP (389); missing `LoginSchema` XML | `cat /tmp/aaad.debug` • `cat /tmp/nskrb.debug` *(1st KCD logon; CTX223494)*<br>`/netscaler/kerberos_check.sh` • `check aaa kcdAccount <name>` • `show ntp status` | `sysinfo` (TZ/NTP) • `nsgw <user>` • `nsaudit --aaa` • `nsauth <user_or_ip>` |
| **5. Unexpected Reboot, Crash or HA Failover** | `NSPPE-*` or `vmcore` panic (`UNO_*.txt`); heartbeat loss; `/var` or `/flash` 100% full; undersized VPX RAM (<4 GB or <2 GB/vCPU) | `ls -lah /var/core /var/crash` • `df -akin` • `show ha node`<br>`nsconmsg -d event` • `nsconmsg -d consmsg` | `nstriage -q` • `nscrashes` • `nsboot` • `nsha` • `allnewnslog event` • `allnewnslog consmsg` |
| **6. HA Out-of-Sync / "Works on Primary, Fails on Secondary"** | `STAYSECONDARY`/`STAYPRIMARY` left on; firmware `Version Mismatch`; admin forgot `save ns config`; `PARTIAL_FAIL` missing file on Secondary | `show ha node` • `show ha syncFailures` • `diff ns config` | `nsmatch` • `nsdiff nodeA/ nodeB/` • `nsdiff -q` / `nsdiff -f` • `nsha` • `nsaudit --backup` |
| **7. Upgrade Failure or Post-Upgrade Breakage** | Classic policies (`ns_true`, `REQ.HTTP.*`) rejected in 13.1/14.1; legacy `.lic` files blocking 14.1-66.x+ LAS migration; `nsconfig/error_ns.conf` load errors | `/netscaler/nspepi -c /nsconfig/ns.conf` • `/netscaler/check_invalid_config`<br>`cat /var/nsinstall/certkey_digestcheck_details.txt` | `nsaudit --upgrade` • `nsdiff -f` *(diffs `ns.conf.NS*` → current)* • `nstriage -q` |
| **8. Licensing, LAS Activation & Throttling** | Expired/<30d `las_cert.pem`; proxy (`HTTP 407`) blocking LAS/Cloud Connect; clock skew breaking JWT; legacy `.lic` conflict; bandwidth cap hit | `show ns license` • `show ns laslicense` • `show ns licenseactivationdata`<br>`/netscaler/connectivity_test.py` • `cat /var/mastools/license/license_status.conf` | `nslic` • `mpslic` • `mpstelem` |
| **9. GSLB Site / MEP Down & Sync Failures** | Firewall blocking MEP (`TCP 3009` SSL / `TCP 3011`); RPC password mismatch; expired site cert; ADNS listener down | `show gslb site` • `show gslb syncStatus`<br>`drill <fqdn> @<adns_ip>` *(no `dig` on 14.1!)*<br>`cat /var/netscaler/gslb/error /var/netscaler/gslb_sync/status` | **`nsgslb [filter]`** • `nstriage -q` *(flags live MEP `DOWN` as `[CRITICAL]`)* |
| **10. Slowness, High CPU / Memory & Hardware Faults** | SSL CPU saturation; NIC/mbuf drops; ARP/MAC flapping; MPX PSU/fan/ECC/failing SSD (`SMART RAW > 0`); connection limits exceeded | `stat system -detail` *(NEVER `ns_hw_err.bash` on FIPS!)*<br>`nsconmsg -K /var/nslog/newnslog -s totaled -d statns \| grep -iE 'err\|drop\|fail'`<br>*MPX Only:* `ipmitool sensor list` • `smartctl -a /dev/ada0` • `mstlink` | `nstriage -q` • `allnewnslog stats 300` • `nsps` • `pcap-conv` / `pcap-endp` |
| **11. Console (ADM) DB Bloat, Stale CVEs & Agent Offline** | Stale CVE because Console `ns.csv` still shows pre-upgrade build (`401`/`403` NITRO poll failure); Postgres table bloat / `connection slots`; proxy `HTTP 407` blocking Agent/Telemetry | `ps auxw \| grep -iE 'mas_\|postgres\|redis'`<br>`tail -n 40 /var/mps/log/mps_cloudagent.log /var/mps/log/mps_inventory.log` | `nsmatch -s` • `mpshealth` • `mpsdb` • `mpsinv <ip>` • `mpscve <CVE_or_IP>` • `mpsagent` • `mpstelem` |
| **12. SDX Hardware, XenServer Dom0 & SR-IOV Issues** | Dom0 `/` or `/var` `>=90%` full (`df-alT.out`); degraded Dom0 RAID (`mdstat.out`); `is_xen_reachable=false`; IPMI fault or QAT VF issue | *Dom0:* `df -alT` • `cat /proc/mdstat` • `xl list` • `xl dmesg`<br>*SVM:* `ipmitool sensor list` | `sysinfo` • `mpshealth` • `nstriage -q` |
| **13. Security Incident / Possible Compromise** | Webshell in `LogonPoint`/`var/vpn`; reverse shell process; suspicious root shell commands in `bash.log*`; `signedexe.log` tampering; Citrix Bleed probes | `tail -n 50 /var/log/bash.log /var/log/sh.log`<br>`cat /var/nslog/signedexe.log` • `ps auxw` | **`nssec`** *(7-part threat hunt)* • `nstriage -q` |

---

## 🔥 Live Customer Bridge Cheat Sheet (NetScaler 14.1 On-Box Only)

*(Type **`lcsh`** anytime on the analysis server to view this exact cheat sheet right in your terminal.)*

> [!WARNING]
> **Live Box vs. Offline Support Bundle:** Commands in this section run **directly on a live NetScaler appliance** (CLI or FreeBSD `shell`). Live-only items like `/tmp/*.debug` named pipes, `/netscaler/*.py`/`.sh` scripts, `/var/nsinstall/`, and `/var/netscaler/gslb/error` do **not** exist inside standard offline `show techsupport` bundles.

<details open>
<summary><strong>1. Live Gateway ↔ CVAD Boundary Proof (5-Minute Bridge Sequence)</strong></summary>

1. **NetScaler 14.1 CLI Validators (30 sec):**
   ```text
   check vpn vserver <gw_vserver_name>     # Built-in 14.1 Gateway config/binding validator!
   show vpn vserver <gw_vserver_name>      # Confirm every STA shows State: UP & matches StoreFront
   show vpn sessionAction <session_action> # Confirm storefrontUrl, ssoDomain, SSO=ON, ICAProxy=ON
   show vpn sfconfig | show vpn storeinfo  # Verify StoreFront config & store discovery
   show vpn icaConnection                  # Live active HDX/ICA TCP user sessions
   show vpn icaDtlsConnection              # Live active EDT/DTLS UDP-443 user sessions
   ```
2. **Check the Client's `.ica` File (Browser DevTools → Network → `launch.ica`):**
   Look for `SSLProxyHost=<gateway_fqdn>:443` and `Address=;<STA_ID>;<ticket>`. If `Address=` shows a raw internal VDA IP instead of `;STA`, **StoreFront** misclassified the launch as internal (check External Beacon & Gateway binding on StoreFront).
3. **Watch Live Auth & Gateway Logs During Repro (ADC FreeBSD Shell):**
   ```bash
   cat /tmp/aaad.debug                                           # Live LDAP/RADIUS/SAML/nFactor trace
   cat /tmp/nskrb.debug                                          # Live KCD trace (1st logon only; see CTX223494)
   /netscaler/kerberos_check.sh                                  # Built-in KCD & keytab validator
   tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log | grep -iE 'LOGIN|SSO|STA|ICA|SSL_VPN'
   cat /var/log/portaltheme.log                                  # RfWebUI / custom theme load errors
   ```
4. **Capture ONE Linked `SSLKEYLOG` Trace (NetScaler CLI — Captures Client↔VIP AND SNIP↔Backend Together):**
   ```text
   set ns param -sslkey ALL
   start nstrace -size 0 -mode SSLKEYLOG -link ENABLED -filter "CONNECTION.IP.EQ(<Client_Public_IP>)"
   # Reproduce once -> stop nstrace -> Shell: cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log
   ```
   Embed keys on the analysis server (`pcap-inject sslkeys.log nstrace1.cap`) and check 3 Wireshark filters:
   - StoreFront Auth/Enum: `http.request.uri contains "Citrix"`
   - DDC STA Redemption: `http.request.uri contains "ctxsta.dll"`
   - SNIP → VDA HDX/EDT: `ip.addr == <VDA_IP> && (tcp.port == 2598 || tcp.port == 1494 || udp.port == 443)`

</details>

<details open>
<summary><strong>2. Live Named Debug Pipes (<code>/tmp/*.debug</code>) & Built-In NetScaler 14.1 Scripts</strong></summary>

| Live Pipe (FreeBSD Shell) | What It Streams Live (Zero Disk Overhead) |
| :--- | :--- |
| **`cat /tmp/aaad.debug`** | Live LDAP, RADIUS, SAML, TACACS & nFactor authentication trace (`Ctrl+C` stops cleanly). |
| **`cat /tmp/nskrb.debug`** | Live Kerberos KCD/SSO trace. **Gotcha (`CTX223494`):** From NS 11.1+, KCD caches tickets in PE RAM after the **first logon**, so later logons won't appear here—also check `/var/log/ns.log` and `nsconmsg -d stats \| grep kcd`. |
| **`cat /tmp/iked.debug`** | Live IPsec / CloudBridge IKE tunnel negotiation debug. |
| **`cat /tmp/auditlog.debug`** | Live external syslog / auditlog delivery debug. |
| **`cat /tmp/pitboss.debug`** | Live daemon watchdog & crash-restart debug (`nsppe`, `nsconfigd`, `nsaaad`, `aslearn`). |

**Built-In NetScaler 14.1 On-Box Diagnostic Scripts:**
```bash
/netscaler/kerberos_check.sh                      # Kerberos KCD & keytab configuration validator
/netscaler/connectivity_test.py                   # Outbound test for LAS / Cloud / CallHome / Proxy
/netscaler/certificate_check.py                   # SSL cert/key & digest validation
/netscaler/nspepi -c /nsconfig/ns.conf            # Classic-policy pre-upgrade checker
/netscaler/check_invalid_config                   # Invalid/deprecated config syntax checker
/netscaler/nsconfigaudit                          # Built-in NetScaler config audit tool
/netscaler/monitors/nsumon-debug.pl <script>      # Debug custom Perl monitors (nssf.pl, nsldap.pl, nswi.pl) live
/netscaler/nsdiskspace.sh                         # Disk usage breakdown (/netscaler/ns_cleanup.sh for safe cleanup)
/netscaler/sslstats && /netscaler/icstats         # Live SSL & Integrated Caching shell counters
/var/mastools/scripts/mastools_diag               # Live built-in Console Agent diagnostics (logs: /var/mastools/logs/)
/var/mastools/telemetry/forwarder/onprem_tlmy_diagnostics.py
```

> [!CAUTION]
> **FIPS Appliance Safety (`CTX209146`):** **NEVER** run the deprecated `/netscaler/ns_hw_err.bash` script on a **FIPS** NetScaler—it can hang or crash the appliance, requiring a power cycle. Always use CLI **`stat system -detail`** (or **`check system hwerror`**) instead.

</details>

<details>
<summary><strong>3. Live CLI Baseline, FreeBSD Shell Power Tools (<code>drill</code>!) & Platform Checks</strong></summary>

**NetScaler 14.1 CLI Baseline:**
```text
show version | show hardware | stat system -detail | check system hwerror | show raid
show ns ip | show ns partition | show interface all | show route | show arp
show ha node | show ha syncFailures | diff ns config | show ntp status
show ns license | show ns laslicense | show ns licenseparameters | show ns licenseactivationdata | show ns licenseservers
show gslb site | show gslb syncStatus | check aaa kcdAccount <name>
show ns connectiontable "CONNECTION.IP.EQ(<Client_or_Backend_IP>)"
```

**FreeBSD Shell Network, DNS & Telemetry Checks:**
```bash
# NOTE: 'dig' is NOT installed on NetScaler 14.1 — use 'drill'!
drill <fqdn> @<dns_ip>                                          # Native DNS lookup
curl -vk --interface <SNIP_IP> https://<backend_ip_or_fqdn>     # Test backend HTTPS/SNI directly from a SNIP
openssl s_client -connect <IP>:443 -servername <FQDN> -showcerts # Inspect backend TLS handshake & full cert chain
sockstat -4 -6 -l && lsof -i && monit summary                   # Sockets, connections & daemon supervisor
tail -n 50 /var/log/bash.log /var/log/sh.log                    # FreeBSD shell command audit trail
cat /var/nslog/signedexe.log /var/nslog/nsumond/nsumond.log     # Veriexec & custom monitor logs
cat /var/netscaler/gslb/error /var/netscaler/gslb_sync/status   # Live GSLB sync errors/status
cat /var/nsinstall/ns-installer.log /var/nsinstall/certkey_digestcheck_details.txt
cat /var/mastools/license/license_status.conf /var/mastools/telemetry/status/collection_status

# Live nsconmsg telemetry:
nsconmsg -d event                                               # Live HA transitions, link flaps & entity UP/DOWN
nsconmsg -d consmsg                                             # Live PE/kernel warnings & hardware faults
nsconmsg -K /var/nslog/newnslog -s totaled -d statns | grep -iE 'err|drop|fail|limit'
nsconmsg -K /var/nslog/newnslog -s ConLb=10.20.1.10 -d oldconmsg # Exact reason backend IP went DOWN
```

**Platform-Specific Live Checks (Cloud VPX vs. Physical MPX vs. BLX / SDX / Console):**
| Platform | Live Shell Commands |
| :--- | :--- |
| **Cloud VPX (Azure / GCP / AWS)** | `/etc/nsazureagent_ctl` • `/etc/gcpaccountsd_ctl` • `/etc/nscloudhaagent_ctl` • `xenstore-ls` *(Xen/AWS)* |
| **Physical MPX Only** | `ipmitool sensor list` • `ipmitool sel elist \| tail -n 20` • `ipmicfg` • `smartctl -a /dev/ada0` • `MegaCli64 -LDInfo -Lall -aALL`<br>*Mellanox NICs:* `mstlink -d <dev>` • `mstmget_temp -d <dev>` • `mstflint -d <dev> q` *(binaries exist on VPX images too, but only return hardware data on physical MPX)* |
| **BLX (Linux)** | `systemctl status blx` • `cat /etc/blx/blx.conf` • `cat /root/.blx/blx-mode` • `tail -n 50 /var/log/blx-boot.log` |
| **SDX (Dom0)** | `cat /proc/mdstat` (RAID) • `xl list` (VPXs) • `xl dmesg \| grep -iE 'err\|panic\|mce'` • `df -alT` |
| **Console (ADM) / Agent** | `ps auxw \| grep -iE 'mas_\|postgres\|redis\|nstelemetry'` • `tail -n 30 /var/mps/log/mps_inventory.log /var/mps/log/mps_cloudagent.log /var/sdc/log/sdc.log` |

</details>

---

## 📁 Repository Layout & Toolkit Maintenance

### Toolkit Help & Maintenance Commands
| Command | What It Does |
| :--- | :--- |
| **`nsusage [topic]`** | Built-in plain-English command guide right in your terminal. Topics: `workflow`, `triage`, `adc`, `mps`, `logs`, `pcap` (or no args for all). |
| **`lcsh`** | Prints the Live NetScaler 14.1 On-Box Cheat Sheet during customer calls. |
| **`nsreload [-q]`** | Reloads all toolkit scripts from `~/.ns_toolkit/` (`-q` hides the banner). |
| **`nscheck`** | Runs syntax (`bash -n`), zero-CRLF, backslash, and FreeBSD `mktemp` health checks across every toolkit script. |
| **`nsupdate [-b <branch>] [--with-bashrc]`** | Pulls the latest release from GitHub, validates every script before replacing anything, removes retired modules, and reloads. |

### What's Inside This Repository
| Path | What It Is |
| :--- | :--- |
| **`ns_toolkit/`** | All `v3.3` modular Bash scripts (`load_toolkit.sh`, `00_core.sh` → `90_help.sh`, `bashrc_loader.sh`, `ns_dryrun_test.sh` — **142 automated self-tests**) plus the focused **`ns_toolkit/README.md`** handbook. |
| **`BundleDropPrompt.md`** | AI handoff prompt (`v3.3`) for offline bundle/backup analysis—keeps diagnosis hypothesis-driven, pairs every toolkit shortcut with raw FreeBSD commands, and enforces the strict Live vs. Support Bundle vs. Full Backup boundary. |
| **`NetscalerNewCasePrompt.md`** | AI mentor prompt for case kickoff, live calls, and customer-safe updates. |
| **`sample_directory_structures/`** | Real directory trees for every NetScaler appliance & backup layout (`adc_vpx.txt`, `adc_mpx_and_vpx_on_sdx.txt`, `blx_linux.txt`, `sdx_svm_and_dom0.txt`, `console_adm.txt`, `console_agent.txt`, `netscaler_backup_basic.txt`, `netscaler_backup_full.txt`, `triage_output_layout.txt`). |

### Running the Self-Test Suite
```bash
nscheck
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
# Expected: DRY-RUN SUMMARY: PASS=142 | FAIL=0 | SKIP=0
```

---

<div align="center">
  <em>Crafted &amp; Maintained by <strong>Brahma Datt</strong> — Built for NetScaler Support &amp; Escalation Engineers.</em>
</div>
