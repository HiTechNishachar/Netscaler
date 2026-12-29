<div align="center">

# NetScaler Support & Analysis Toolkit (`v3.6`)

**Open any NetScaler support bundle, backup, or `ns.conf` on your FreeBSD analysis server and know what broke in 60 seconds—without digging through 50 folders by hand.**

![Version](https://img.shields.io/badge/version-3.6-0ea5e9?style=for-the-badge)
![Safety](https://img.shields.io/badge/customer%20files-100%25%20Read--Only-16a34a?style=for-the-badge)
![Auto-Detect](https://img.shields.io/badge/smart%20detector-Bundles%20%7C%20Backups%20%7C%20ns.conf-6366f1?style=for-the-badge)
![Tests](https://img.shields.io/badge/self--tests-160%2F160%20PASS-16a34a?style=for-the-badge)

<br>

[What Is This?](#-what-is-this-in-30-seconds) •
[Install & Access](#-quick-install--team-sharing) •
[The Story: Every Command Explained](#-a-day-in-the-life-how-every-command-works-a-real-case-story) •
[The Finale: `nsdeep`](#-the-finale-how-one-command-nsdeep-ties-the-whole-story-together) •
[Common Issue Playbooks](#-real-world-issue-playbooks-the-8020-field-guide) •
[Live Bridge Cheat Sheet](#-live-customer-bridge-cheat-sheet-netscaler-141-on-box-only) •
[Repo Guide](#-repository-layout--toolkit-maintenance)

</div>

---

## 👋 What Is This? (In 30 Seconds)

When a customer uploads a NetScaler support bundle (or two HA nodes + Console + Agent + a backup) to `/upload/ftp/<CASE>/`, you normally spend 30–45 minutes doing repetitive chores: finding `ns.conf`, checking `df` for full disks, unzipping or `zgrep`ping `.gz` logs, checking `showcmds.txt` for expired certs or DOWN VIPs, hunting escalation fingerprints, and tracing which backend IP belongs to which vServer.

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
3. **You Only Have to Memorize 5 Commands to Start:**
   ```bash
   cs 101988420   # 1. Jump into /upload/ftp/101988420
   nsdeep -q      # 2. Run the automated triage & build ONE WinSCP-ready folder (101988420_triage/)
   nsfp           # 3. Single-pass scan for high-signal escalation fingerprints (B1–B15 + gems)
   rec            # 4. (Optional) Record your manual commands cleanly to plain text
   lcsh ports     # 5. On a live customer call? Prints copy-paste NetScaler 14.1 CLI/shell commands
   ```
   *(Every single command in this toolkit also accepts `-h` for instant plain-English help, e.g. `nsgw -h`, `nsfp -h`, or `nsreset -h`.)*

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
chmod 711 ~ && chmod -R go-w,a+rX ~/.ns_toolkit && chmod 600 ~/.bashrc && \
rm -rf "$T" && source ~/.bashrc && nscheck
```

### 2. Stay Updated in One Command (Pull-Only, Zero Tokens)
```bash
nsupdate                   # Pulls latest scripts from GitHub, validates syntax/LF/mktemp + anti-lockout before replacing, and reloads
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc (chmod 600)
```

### 3. Share With Colleagues (Default-Restricted Allowlist Gate)
As of `v3.5+`, the loader is **default-restricted**—only the toolkit owner and explicitly allowlisted colleagues can load or run commands, with automatic 100 KB rotating usage logs in `.usage_logs/`.
1. **Owner authorizes a colleague** (permanent or timed):
   ```bash
   allow <colleague_username> 72h       # shortcut for: nsaccess allow <user> [perm|24h|72h|7d|<N>h|<N>m]
   nsaccess status                      # check active allowlist & last 5 runs
   nsaccess rm <colleague_username>     # revoke immediately (blocks even open shells!)
   ```
2. **Colleague adds one line** to their own `~/.bashrc` (zero files copied):
   ```bash
   source /home/CITRITE/<owner_username>/.ns_toolkit/load_toolkit.sh
   ```
Every time you run `nsupdate`, your allowlisted colleagues get the update automatically on their next login (or via `nsreload`) while `.access_allow` and `.usage_logs/` stay preserved.

---

## 📖 A Day in the Life: How Every Command Works (A Real Case Story)

Instead of throwing a giant alphabetical glossary at you, let's follow **one realistic Friday afternoon P1 case** from start to finish. By the end of this story, you will know **what every single command does, what happens behind the scenes when you press Enter, what flags exist, and how everything comes together under `nsdeep`.**

> **The Ticket (`Case 101988420`):**
> *"After last week's maintenance, external users can't launch Citrix apps through NetScaler Gateway (internal users work fine!), our Billing VIP is intermittently resetting connections and throwing 503s, GSLB failed over weirdly, and NetScaler Console is still alerting on an old CVE even though we upgraded. Also, we swear nothing changed!"*
>
> **What the customer uploaded to `/upload/ftp/101988420/`:**
> Two ADC HA bundles (`Primary` + `Secondary`), a NetScaler Console bundle (`.mps`), a Console Agent bundle, an SDX bundle, a Full Backup from last month, and a packet capture (`nstrace1.cap` + `sslkeys.log`).

---

### Chapter 1: Arriving at the Case Folder (Navigation, Safe Unpack, Sanitization & Recording)

You open SSH to the FreeBSD analysis server. First, you need to get to the case folder, safely unpack anything still archived, see what's inside, and make sure you don't lose your work.

| Command & Flags | What Happens When You Run It (Story & Under the Hood) |
| :--- | :--- |
| **`cs 101988420`** | **Jumps straight to `/upload/ftp/101988420`.** Saves you typing `/upload/ftp/...` twenty times a day. |
| **`nsunpack <archive> [dest]`** | **Traversal-safe archive extractor.** Inspects `.tgz`/`.tar.gz`/`.tar.bz2`/`.tar.xz`/`.tar`/`.zip` entries first (rejecting `..` path traversal and leading `/`), then extracts cleanly into `dest` or a sibling folder while leaving the original archive untouched. |
| **`ll`** / **`lr`** / **`llr`** | Quick directory views: `ll` runs `ls -lah` (human sizes + hidden files), `lr` runs recursive `ls -lahR`, and `llr` draws a clean ASCII folder tree so you can see how the customer extracted the archive. |
| **`nsctx`**<br>Flag: **`-r`** (reset cache) | **Tells you what the Smart File Detector sees right now.** Run it inside any folder (or at the case root) and it prints: which bundle root is active, what type it detected (`ADC`, `BLX`, `SDX`, `ADM`, `ADM_AGENT`, `BACKUP_FULL`, `BACKUP_BASIC`, or `NSCONF`), whether it auto-linked SDX Dom0 or Console `.provisioning`/`.stylebooks` folders, where `ns.conf` and `showcmds.txt` are, and where saved reports will land. Use `nsctx -r` if you just extracted a new bundle and want a fresh scan. |
| **`nsroot`** | Deep inside `var/log/` or `nsconfig/ssl/` and want to jump back? `nsroot` `cd`s you straight back to the top of the active bundle. |
| **`ff <name>`** | **Find files by name** (case-insensitive recursive search). Example: `ff laslicinfo` or `ff '*.csv'`. Auto-opens in `less` only if output exceeds 500 lines. |
| **`ft <text>`** | **Find text inside files** (`grep -iIHrn`, skips binary garbage, safely handles text starting with `-`). Example: `ft 10.20.1.50` or `ft 'errorcode: 2138'`. |
| **`json <file>`**<br>Alias: **`jsonv`** | **Pretty-prints a JSON file in color** using `jq` (great for `.laslicinfo` or `NSConsoleAssetDelivery.json`). |
| **`nsredact <in> [out]`** | **Read-only IP & secret sanitizer.** Creates a share-safe copy under `/tmp` (or `[out]`) with stateful `<IP_1>`, `<IP_2>` mapping (so flow topology stays readable) and `<REDACTED>` passwords, bindpws, SNMP strings, and JWTs. Refuses to overwrite the input or write inside customer bundle folders. |
| **`rec`**<br>Subcommands: **`rec status`**, **`rec stop`** | **Starts your flight recorder.** Before running manual commands, type `rec`. Behind the scenes it starts FreeBSD `script`, turns off the 500-line pager so nothing pauses, and when you type `rec stop` (or `exit`), it strips all ugly terminal color codes and saves a spotless plain-text transcript to `<CASE>_triage/<Node>/<CASE>_<Node>_06_session_rec.txt`. Safety net: it auto-stops if you leave the folder or sit idle for 2 hours. |
| **`<command>; alert`** | Rings the terminal bell and prints green `[DONE]` or red `[FAIL]` when a slow command finishes (also fires automatically when `nstriage` and `nsdeep` complete). |

---

### Chapter 2: Meeting the Appliance & Mapping the Traffic

You step into the Primary ADC bundle (`cd collector_P_10.10.1.10_*`). Before reading a single log line, you want the basics: *What box is this? What build? Is it FIPS? What timezone? What VIPs talk to what backend servers? And did someone really "change nothing"?*

> **Multi-Config Superpower (Shared Across `nsips`, `nslist`, `nscerts`, `nstls`, `nsgslb`, `nsaudit`, `nsgw`):**
> Add **`-a`** to compare across **all** configs found in the bundle (Saved, Running, `.0`, pre-upgrade `NS*`, Admin Partitions—collapsing identical ones), **`-A`** for all configs uncollapsed, **`-c <file>`** to target one specific config, **`-C`** for an interactive picker, or **`-p <partition>`** to switch into an Admin Partition.

#### `sysinfo` — Your 5-Second Appliance ID Card
* **What happens when you run it:** Reads `dmidecode.out` (falling back to `show hardware` if absent), `ns.conf`, `showcmds.txt`, `sysctl-a.out` / `top-b.out`, `uname-a.out`, `uptime.out`, and checks appliance time using a 3-step fallback (`shell/date.out` or Dom0 `curtime.out` → `showtech_info.out`/`showcmds.txt` → calculating local-vs-GMT offset right out of `var/log/ns.log` + showing configured NTP servers).
* **What you see:** Hardware type (`VPX`, `VPX-on-SDX`, `MPX`, `BLX`, `SDX`, `Console`, `Agent`, or `Backup`), exact firmware build, serial/Host ID, HA Primary/Secondary state, **FIPS / HSM status** (`show ssl fips`, `show system fipsStatus`, `show ssl hsmKey`, `.fips.nc` build, or `ns.conf` keys — with automatic `CTX209146` safety warning on FIPS boxes and zero false positives on regular Intel QAT VPX-on-SDX!), active **Admin Partitions**, exact clock/timezone, uptime, CPU count, and RAM.
* *In our story:* You immediately see it's an `NS14.1 Build 73.49` Primary non-FIPS node, running in `CST`, with 4 vCPUs and 8 GB RAM.

#### `nsips` — The Traffic Map & Wireshark Filter Generator
* **What happens when you run it:** Parses `ns.conf` (even when object names have spaces like `"Billing Prod VIP"` or use IPv6!) and links Frontend Content Switching VIPs → LB/VPN VIPs → Services/ServiceGroups → Backend Server IPs & Ports.
* **Flags & uses:**
  * `nsips` — Prints all NSIPs, SNIPs, Virtual Servers, and Backend Servers with their bound ports.
  * `nsips Billing` *(or any VIP name / IP)* — **Traces the entire path** for that app (`CS -> LB -> ServiceGroup -> Backend IPs:Ports`) and prints a ready-to-copy Wireshark filter (`ip.addr == ...` or `ipv6.addr == ...`).
  * `nsips -w Billing` — Prints **only** the copy-paste Wireshark filter (zero extra text).
  * `nsips -v [filter]` — Lists Virtual Servers only.
  * `nsips -s` — Shows NSIP, SNIPs, VLAN bindings, NetProfiles (custom source IPs), and static routes.
  * `nsips -a Billing` — Compares the `Billing` topology across Saved, Running, `.0`, pre-upgrade `NS*`, and Admin Partitions.

#### `nslist` — Inspecting Any vServer, Service, or ServiceGroup Up Close
* **What happens when you run it:** Shows clean tables of all configured objects, OR zooms into a single object and pulls its definition, bindings (members, monitors, policies), SSL profile/cert bindings, AND live `State:` from `showcmds.txt` all in one screen.
* **Flags & uses:**
  * `nslist` — Lists all Virtual Servers, Services, and ServiceGroups.
  * `nslist -v [filter]` / `-s [filter]` / `-g [filter]` — Lists only vServers / Services / ServiceGroups (with member counts).
  * `nslist <name>` *(same as `nslist -d <name>`)* — Dumps everything about that one object (add/set, bindings, SSL, live status).
  * Supports `-a` / `-A` / `-c <file>` / `-C` / `-p <partition>`.

#### `nsdiff` — Catching "Nothing Changed" Red-Handed
* **What happens when you run it:** Compares saved `ns.conf`, `shell/ns_running_config.conf`, older `ns.conf.0`, pre-upgrade snapshots (`ns.conf.NS*`), or even two different bundles. It filters out noisy implicit defaults from `ns_running_config.conf`—and checks `Last Config Saved Time` vs `Last Config Changed Time` in `showcmds.txt` so it only flags real unsaved changes.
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

### Chapter 3: Checking the Usual Suspects (SSL/3-Tier TLS, Licensing, HA, GSLB & Static Audits)

Now you check the silent killers that cause 70% of escalations.

#### `nscerts` & `nstls` — SSL Certificate, Chain, Key-Match & 3-Tier Effective TLS Matrix
* **What happens when you run it:**
  * On a **full support bundle:** Reads `show ssl certKey` from `showcmds.txt`, flags `[EXPIRED]` and `[SOON]` (<100 days), walks the entire `link ssl certKey` intermediate chain (even when cert names have spaces!), and tells you the exact vServers/Services using each expired cert (distinguishing **bound** expired certs as `[CRITICAL]` from **unused** expired certs as `[WARNING]`).
  * On a **Full Backup (`BACKUP_FULL`)** where `showcmds.txt` doesn't exist: Automatically runs **offline `openssl`** directly against the `.crt`/`.key` files in `nsconfig/ssl/` to catch expired certs, weak SHA-1 certs, missing files, AND **cert-to-private-key mismatches**!
  * **`nstls`** *(alias for `nscerts -t`)* resolves **Effective TLS Versions & Ciphers** across all SSL vServers, Services, and ServiceGroups using NetScaler's exact **3-tier precedence chain** (`showcmds.txt` → bound `-sslProfile` → global `defaultProfile` → legacy inline defaults), highlighting weak `TLS1.0`/`TLS1.1`/`SSLv3` exposures cleanly.
* **Flags & uses:**
  * `nscerts` — Summary of all certs + chains & bindings for any expired certs.
  * `nscerts -e` — Show **only** expired certs and exactly where they are bound.
  * `nscerts -b [filter]` — List all cert chains (`link ssl certKey`) and all SSL vServer/Service bindings.
  * `nstls [filter]` — Full 3-tier effective TLS & cipher matrix.
  * Supports `-a` / `-A` / `-c <file>` / `-C` / `-p <partition>`.

#### `nslic` — Licensing & LAS (License Activation Service) Auditor
* **What happens when you run it:** Extracts `show ns license*`, `licenseserver(s)`, and 14.1 `show ns laslicense` (`DaysToExpiration`) from `showcmds.txt`; decodes `nsconfig/license/.laslicinfo` JSON (CCID, OrgID, PEM, build, activation type); decodes **Online LAS JWT `exp` claims** into readable dates; checks `las_cert.pem` active expiry with `openssl`; surfaces Full-Backup `las_key_pair/` & `xml/report.xml`; flags deprecated legacy `.lic` files; and catches `nscfe_licenseexp_timer_handler` LAS expiry auto-reboots in logs.

#### `nsha` — High Availability State, Sync Failures, SSH Perms & Azure VF Tells
* **What happens when you run it:** Pulls `show ha node` and `show ha syncFailures` from `showcmds.txt` (falling back to `show_ha.txt` or `newnslog` HA events if needed), tails `var/nssynclog/sync_batch_status.log`, runs a **CTX214822 SSH private-key & directory permission audit** (`shell/ls_lRtrp_flash.out`), and distinguishes peer re-init floods (`InitDueToRequestFrom HA peer node` — Azure `mcevf` PCI bus swap tell) from pegged-PE self-recovery (`pitboss MISSED HEARTBEATS`).

#### `nsgslb` — GSLB & MEP Sync Auditor
* **What happens when you run it:** Reads GSLB sites, vServers, and services from `shell/gslb_running_config.conf` or `ns.conf`, then pulls live `show gslb site` (MEP UP/DOWN) and `show gslb syncStatus` from `showcmds.txt` (plus `var/netscaler/gslb/*` if collected). Supports `-a` / `-A` / `-c <file>` / `-C` / `-p <partition>`.
* *In our story:* `nsgslb` immediately shows Remote Site EU is `DOWN (MEP connection failed)`!

#### `nsaudit` — Static Config, L2 & Upgrade Blocker Inspector
* **What happens when you run it:** Performs a deep static health check of `ns.conf` (and backup files)—**zero runtime logs required**, so it works identically on full bundles, Full/Basic Backups, and standalone `ns.conf` files!
* **Flags & uses:**
  * `nsaudit` — Runs all 4 sections below and prints a Critical/Warning summary (`--scorecard` emits machine-readable lines).
  * `nsaudit --upgrade` — Finds **classic policies** (`ns_true`, `REQ.HTTP.*`, classic AAA/Filter/VPN), deprecated 14.1 commands, **analytics-profile `af_collector_rest_` config loops** (`>20` dupes / `-transport rest`), **certKeys saved with literal empty passphrase `""`** (0-byte `.nshostuuid`/KEK tell), legacy `.lic` files, SSL `defaultProfile` status, and weak TLS.
  * `nsaudit --bindings` — Finds active SSL/VPN vServers with **no cert bound** (ignoring disabled vServers), `-SNICert` VIPs missing a default fallback cert, missing cert files in `nsconfig/ssl/`, empty LB vServers, broken CS action/default-LB targets, and configured features never enabled.
  * `nsaudit --aaa` — Maps the nFactor policy flow (flagging **empty `policylabel` dead-ends**), plaintext LDAP (port 389), SAML actions missing `-samlSigningCertName` or `-relaystateRule`, Gateway VIPs missing STA servers, and missing `LoginSchema` XML files.
  * `nsaudit --backup` — Checks USIP without PBR, missing default route, `STAYSECONDARY`/`STAYPRIMARY`, `haMonitor OFF`, `ZebOS.conf` (BGP/OSPF), `ntp.conf`, `rc.netscaler`, AppFW/Bot signatures, KEK keys, and Full-Backup restore keys (`.F1.key`, `.F2.key`, `.skf`, `.nscfg_hostuid`).
  * Supports `-a` / `-A` / `-c <file>` / `-C` / `-p <partition>` or `[path/to/any_ns.conf]`.

---

### Chapter 4: Ending the "Works Internally, Fails Externally" Ping-Pong

Now for the biggest complaint in the ticket: *"Internal CVAD launches work, so it MUST be NetScaler Gateway!"*

#### `nsgw` *(alias: `nscvad`)* — The Gateway ↔ CVAD Boundary Investigator
* **What happens when you run it:** Builds an **8-section proof report** in one pass:
  1. Lists every Gateway VPN vServer, Session Policy/Action (`storefrontUrl`, `ssoDomain`, `SSO`, `ICAProxy`, including bind-before-add policies), StoreFront/Callback LB VIPs, IPv4/IPv6 SNIPs, `vpn nextHopServer` traps, **Backend DTLS 1.2: DISABLED** checks (external HDX EDT fallback on modern SSL VDAs), and **nFactor Referer-only `sessionPolicy` gaps** (no catch-all policy).
  2. Lists every configured `-staServer` binding and parses live `showcmds.txt` STA `UP`/`DOWN` status & Auth IDs.
  3. Audits every Gateway, AAA, StoreFront, and SAML certificate (live `showcmds` OR offline `openssl` on Full Backups) + intermediate chains + SNI fallback.
  4. Audits nFactor, LDAP, SAML, `LoginSchema` XMLs, and `ntpd.log*` clock skew.
  5. Breaks newest logs into **5 Launch Stages**: **(A)** Auth (plus **OAuth state Base64 decode interop** and **SAML wrong `authnProfile` owner**) → **(B)** StoreFront SSO & HTTP 5xx vs. normal NTLM 401/403 (incl. `httpaccess-vpn.log*`) → **(C)** STA Ticket Validation → **(D)** ICA/HDX/EDT/VDA Tunnel (`Ica mode status is not okay`, **DHT Reconnect Drops**, while cleanly isolating **benign `Skip Code [143]`** analytics skips) → **(E)** StoreFront/DDC Monitor Flaps — plus newest `vpndebug.log*`, `portaltheme.log`, Full-Backup `ns-sftrust.cert`, and captured `aaad.debug`.
  6. Prints an automated **Boundary Verdict** separating NetScaler-side fixes from CVAD/StoreFront/Firewall indicators.
  7. Prints **pre-filled live 14.1 CLI/shell checks**, linked `nstrace -mode SSLKEYLOG -link ENABLED` commands, and **exact IPv4/IPv6 Wireshark display filters** already filled with this appliance's SNIPs.
  8. Prints a **ready-to-paste internal handoff note** for the CVAD team with exact VIPs, SNIPs, STA counts, and log evidence.
* **Flags & uses:**
  * `nsgw` / `nscvad` — Prints the full report in terminal (auto-pages if >500 lines).
  * `nsgw -s` — Saves a clean plain-text copy to `<CASE>_triage/<Node>/<CASE>_<Node>_07_gw_cvad_report.txt`.
  * `nscvad jdoe` *(or a client IP)* — Filters all 5 launch stages to just that failing user or IP.
  * Supports `-a` / `-A` / `-c <file>` / `-C` / `-p <partition>`.
* *In our story:* `nsgw -s` proves `ddc2.corp.local` STA is `DOWN`, user `jdoe` logged in cleanly, and the ICA tunnel to VDA `10.70.3.50:2598` timed out past the SNIP—ending the ping-pong in 10 seconds.

---

### Chapter 5: Escalation Fingerprints, Master Health Audit, Security, Counters & Raw Logs

Now you sweep for known escalation traps, hidden crashes, disk issues, counter drops, security indicators, and raw log lines.

#### `nsfp` — Single-Pass Escalation Fingerprint Scanner *(New in v3.6)*
* **What happens when you run it:** Runs a fast, single-pass offline scan across `ns.conf`, `shell/ls_lRtrp*.out`, `showcmds.txt`, and newest logs for **15 high-signal escalation fingerprints (`B1`–`B15`) plus operational gems** (cached once inside `nsdeep` so `01_nstriage_report.txt` and `03_system_inventory.txt` share results with zero duplicate scans):
  * **Config & Crypto (`B1`, `B3`, `B6`):** 0-byte `.nshostuuid`/`.F1.key`/`.F2.key` + `certKey ""` + `ns_get_kek_fragments` errors; analytics-profile `af_collector_rest_` loop; Console ISSU `start ns migration` with no `-syncvlan` (dual-primary trap).
  * **Kernel & Cloud (`B2`, `B4`, `B5`, `C6`):** MPRD loopback closed-port RST storm (`Limiting closed port RST response from ... to 199`); Azure VPX `mcevfN` `pciX` bus swap across `messages*` (+ peer re-init flood); AWS VPX `cloud-ha-daemon.log*` `PIP→ENI` flip & SigV4 `AuthFailure`; **NTP silent-blindness** (`ntpd -c /etc/ntp.conf` ignoring `nsconfig/ntp.conf` / `reftime=(no time)`).
  * **SDX & Console (`B7`–`B11`):** SDX factory `var/mps/svm.conf` truncated `ifconfi`/missing `169.254.0.10`; SDX LAS invalid-token 1-Mbps throttle (`New THPT Limit: 1` / `platformLicensedThroughput = 1`); SDX OOS Classifier (Sig A real VPX vs. Sig B `127.0.0.1:5555` fake OOS) & `action=force_stop`; Console port-80 NITRO licence deadlock + `errorcode 1125`; disabled `NSConsoleAssetDelivery.json`.
  * **Gateway, GUI & AppFW (`B12`–`B15`):** Gateway `LOGIN_FAILED` username shell-injection (`${IFS}`/`curl`/`LogonPoint/a`/`INDEX:`); GUI >8 MB backup download HTTP 500 (`filedownload/ns_sys_backup`); OAuth state Base64 interop; built-in AppFW endpoint blocks (`APPFW_SCHEMA_VALUE_INCORRECT` + `wafProtection`).
  * **Operational Gems:** LAS expiry auto-reboot (`nscfe_licenseexp_timer_handler` + `DaysToExpiration <= 30`), SAML wrong `authnProfile` owner, real `portAllocFailed` vs. benign `PORT-ALLOC-EXCEED` trap spam, and MPRD `nsconfigd` sig11 + `nsnetsvc` sig6 crash loops.
* **Flags:** `nsfp` (human report) or `nsfp --scorecard` (machine-readable `CRIT|`/`WARN|` lines).

#### `nstriage` — The 5-Second Master Health Audit & Executive Scorecard
* **What happens when you run it:** Runs a complete, bundle-aware silent-killer sweep (now using single-pass `messages*` scanning, cached `nsfp`, exact-deduplicated `[EXECUTIVE SCORECARD]`, and `[COVERAGE]` completeness badges) and saves plain-text output to `01_nstriage_report.txt`:
  * On **ADC / BLX / MPX:** Checks disk & inode usage (ignoring FreeBSD's read-only RAM root `/` while checking `/` on Linux BLX), core/crash dumps (MPX `var/core/1/`, `UNO_*.txt`, `core_not_uploaded.out`), crash-anchored log sweep (**Guard A1:** excludes `LOGIN_FAILED` username-injection payloads from Pitboss & crash sweeps), OS/RAID logs (**Guard A3:** suppresses factory Intel graid `raid/r0 MBR [CORRUPT]` when `modified: false` is confirmed, while still alerting on `modified: true` or any other geom!), ARP/MAC flapping, NTP clock steps + `C6` NTP silent-blindness + `vmtoolsd` clock-war, RAM-to-vCPU sizing, accurate MPX IPMI & SMART (`RAW > 0`), LAS/legacy `.lic`, HA & `error_ns.conf`, unsaved config drift, bound vs. unused expired SSL certs, live Gateway STA `DOWN`, live GSLB MEP `DOWN`, `B15` AppFW endpoint blocks (`wafProtection`), `nsumond.log`, `signedexe.log`, DOWN entities, `[TELEMETRY]`, `nsaudit`, and `nsfp`.
  * On **Console / Agent / SDX:** Checks disk & top PostgreSQL table hogs, `[TELEMETRY]` verdict, PostgreSQL/PGXL/corruption logs, Agent cloud tunnel/SDC errors, LAS/CVE/Inventory errors, `nsfp` (SDX/ADM fingerprints), and on SDX: `xen.csv` reachability, `xen_health_*.csv`, IPMI, Dom0 RAID (`mdstat.out`), and Dom0 `df-alT.out`.
  * On **Backups / Standalone `ns.conf`:** Automatically switches to static/offline `nsaudit`, `nsfp`, and offline `openssl` SSL/LAS checks and skips live-only steps cleanly.
* **Flags & uses:** `nstriage -q` (Phase 1 only, ~5s) | `nstriage -f` (Phase 1 + `nsshow -f`) | `nstriage` (Phase 1 + full `nsshow`).

#### `nsshow` — Safe Wrapper Around the Analysis Server's Built-In `show` Tool
* **What happens when you run it:** Runs the analysis server's `show` tool with the right flags for the detected bundle (`ADC`/`BLX`, `ADM`, `ADM_AGENT`, or auto-`cd`ing into SDX `Management_Service_*`), reuses cached `show --classic` inside `nsdeep`, silences Python `SyntaxWarning`s, blocks `-gz`/graph flags, catches upstream `show` crashes cleanly, and saves to `02_show_triage.txt`.
* **Flags & interactive tip:** `nsshow -f` (fast subset) | `nsshow --noprompt` | Press **`s`** while any slow `show` check is running to skip just that one check!

#### `nssec` — The 7-Part Security & Threat Hunt
* **What happens when you run it:** Runs a production-tuned compromise & security posture sweep (with zero false positives on stock `/etc/crontab` localhost curl, Console `NS_PYSTACK_OK` probes, diagnostic `curl -iv`, HTTP 200 byte-size collisions, or `CONSOLE_CLOUD_AGENT` NITRO 401s) and ends with `ALL CLEAR` or `REVIEW REQUIRED`:
  1. Suspicious processes / reverse shells (whitelists legitimate NetScaler/Agent daemons like `gunicorn`, `mastools_monit.sh`, `postgres`, `pitboss`).
  2. Extensionless `LogonPoint/a` nsconfig tarball staging & unexpected `.php`/`.jsp`/`.py`/`.sh` webshells in `LogonPoint`, `var/vpn`, `ns_gui`, `themes`, `htmlinjection`.
  3. Persistence in `rc.netscaler`, `rc.local`, crontabs (catches chained commands), and SSH `authorized_keys`.
  4. Local admin users, superuser bindings, weak TLS (`SSLv3`/`TLS1.0`/`TLS1.1`), and active GUI/SSH enabled on SNIPs (respecting `-mgmtAccess DISABLED`).
  5. Top failed & successful SSH/GUI logins (`auth.log*`) + risky CLI commands (`CMD_EXECUTED`).
  6. Top Gateway `LOGIN_FAILED` brute-force pairs, username shell-injection payloads, Citrix Bleed (`/oauth/idp/.well-known/openid-configuration`) probes, and AppFW/Bot block totals.
  7. Root shell command audit (`var/log/bash.log*` & `sh.log*`), Veriexec signed-executable alerts (`var/nslog/signedexe.log`), and MGMT HTTP IOCs (`INDEX:` staging, HTTP 200 traversal, external 401s in `httpaccess*.log*`).

#### `nsperf` — Compact Offline `newnslog` Performance & Drop Triage *(New in v3.5/v3.6)*
* **What happens when you run it:** Queries **only `.ppe.0`** per rotation on 14.1 (one `.ppe.0` carries all PEs + Aggr), runs `nsconmsg -d setime` first (catching UTC-vs-folder clock shifts), never mixes `-s pedist=1` with string-device counters, and highlights throughput/pooled licensing (`sys_licensed_throughput`), Reset-9222 desync (`http_err_rfc7230_desync_ctlen_te`), GSLB MEP RPC password mismatches, `ip_err_portalloc_failed`, L2 `nic_err_bdg_muted` / `nic_tot_bdg_mac_moved`, `tcp_err_retransmit_giveups`, and top `ssl_err_*` counters.
* **Flags:** `nsperf [filter]` | `nsperf --grafana [-g <substr> | -f <exact_counter> | -hc]` (prints a pre-filled `ns 2ts` time-series import one-liner).

#### Raw Unfiltered Log Hunters, Crashes, Routing & `nsconmsg`
*(Unlike `nsdeep`'s deduplicated summary, every command below returns **100% raw lines** straight from the bundle and auto-pages in `less` only when output exceeds 500 lines.)*

| Command & Flags | What Happens When You Run It |
| :--- | :--- |
| **`nsnotice [filter]`** | Hunts backend monitor/service `UP`/`DOWN` flaps in `var/log/notice.log*` **plus** custom Perl user-monitor (`nssf.pl`, `nsldap.pl`) errors in `var/nslog/nsumond/nsumond.log`. |
| **`nshttp [filter]`** | Hunts HTTP `5xx` errors across **both** `httperror.log*` and `httperror-vpn.log*`. |
| **`nsauth [filter]`** | Pulls raw `AAA`, `SAML`, `LDAP`, `LOGIN`, and `EPA` events from `var/log/ns.log*`. |
| **`nsvpn [filter]`** | Pulls raw `sslvpn`, `STA ticket`, `ICA`, and `VPN_` lines from `ns.log*`, `nsvpn.log*`, and newest `vpndebug.log*` (excluding admin `CMD_EXECUTED` chatter). |
| **`nswaf [filter]`** | Pulls raw AppFW (`APPFW_*`) and Bot (`BOT_*`) blocks from `var/log/ns.log*`. |
| **`nsapi [filter]`** | Pulls NITRO API logins and JSON `errorcode`/`"severity": "ERROR"` lines from `var/log/nitro.log*`. |
| **`nslg [pattern]`** | No args: steps through `var/log/ns.log*` newest-first (reads `.gz` in RAM). With pattern: `zgrep`s all `ns.log*`. |
| **`nstime '<pattern>'`** | Searches `ns.log*`, `messages*`, `notice.log*`, and `nitro.log*` **simultaneously** for a timestamp window (e.g., `nstime 'Dec 24 12:0[0-5]'`). |
| **`nscrashes`** | Lists physical core/crash files (including MPX `var/core/1/`), `directory_listing.txt` & `ls_lRtrp.out` inventory, pre-generated `UNO_*.txt` crash summaries, and warns if `offline_analysis/core_not_uploaded.out` exists. |
| **`nsboot`** | Hunts reboots, kernel panics, `savecore.log*`, `dmesg*`, and Linux `blx-boot.log` (filters out benign `debugger_on_panic` noise). |
| **`nsps [pattern]`** | Views or searches the process snapshot (`ps-aluxHwr.out` / `ps-aluxwr.out` / `ps-aux.out`). |
| **`nsroute [pattern]`** | Views or searches the routing table (`shell/netstat-rn.out`, or Dom0 `ip-route.out` on SDX). |
| **`nsoffline`** | Dumps pre-extracted HA/entity transition events from `offline_analysis/event_newnslog*`. |
| **`allnewnslog [mode] [interval]`** | Loops through **every** `var/nslog/newnslog*` folder running `nsconmsg -K <dir> -d <mode> [-T <sec>] -s disptime=1`. Default mode: `event`. Examples: `allnewnslog consmsg`, `allnewnslog stats 300`. |

---

### Chapter 6: The Other Side of the Fence (Console, Agent, SDX & Cross-Bundle Proof)

Now you want to solve the last mystery in the ticket: *"Why is NetScaler Console still showing an old CVE after we upgraded the ADC?"* — and check HA parity, the Console Agent, and SDX bundles too.

#### `nsmatch` — Comparing All Bundles in the Case Side by Side
* **What happens when you run it (from Case Root or inside any bundle):**
  1. Finds every extracted bundle in the case folder and automatically recognizes the pairing (**ADC + Console/Agent**, **HA Pair**, or **Same-Node Before/After Snapshots** with automatic firmware jump callouts!).
  2. Prints a **Clock & Timezone Alignment Table** across every bundle so clock skew jumps off the page.
  3. On HA pairs, runs an automated **HA Config Parity** check (`IN SYNC` / `DRIFTED`) and flags **RPC Node `-secure` mismatches** (`YES` vs. `NO`) as `[CRITICAL]`.
  4. Compares each **ADC's actual build** (`ns.conf`) against **what Console thinks it is running** (`var/mps/mpsdb/ns.csv` / `managed_device.csv`).
  5. Summarizes ADC NITRO API pollers (`ADM_User @ IP | Last OK`) and correlates newest `nitro.log*` / `admautoreg.log*` against Console/Agent logs.
* **Flags & uses:**
  * `nsmatch` — Auto-correlates everything in the case.
  * `nsmatch 10.10.1.10` or `nsmatch CVE-2025-9999` — Filters correlation to one IP or CVE.
  * `nsmatch -s` — Saves plain-text report to `<CASE>_triage/<CASE>_00_cross_bundle_match.txt`.
* *In our story:* `nsmatch` proves the ADC is on `14.1-73.49`, while Console's `ns.csv` still says `13.1-49.15` because `mps_inventory.log` is getting `HTTP 401 Unauthorized`! Instant stale-inventory CVE proof.

#### Dedicated Console (ADM), Console Agent & SDX Commands
| Command & Flags | What Happens When You Run It |
| :--- | :--- |
| **`mpshealth`** | Checks `/var` disk usage, **sorts Top 15 largest PostgreSQL tables** from `shell/disk_usage.txt`, collapses idle Postgres worker spam while keeping real `mas_*` daemons visible, shows HA/system health & cores, and checks Console **Evergreen Asset Delivery (`NSConsoleAssetDelivery.json`)**. On **SDX**, also checks factory **`var/mps/svm.conf`** (`ifconfi`/missing `169.254.0.10`), SVM `xen.csv`, `xen_health_*.csv`, SVM & Dom0 IPMI/SEL, SR-IOV VF counts, Dom0 `df-alT.out`, software RAID (`mdstat.out`), QAT SSL (`qat-all.txt`), `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS` errors. |
| **`mpsdb [filter]`** | Audits PostgreSQL, PGXL, and Redis: `mpsdb`/`pg_catalog` counts, `db_distribution_mini.txt`, `DbCorruptionCheck.log` (counts healthy tables separately from real corruption), dated `postgresql-*.log*`, `pgxl_node_client_handler*.log*`, `pg_ctl.log`, DB purge, and Redis errors. |
| **`mpstelem [filter]`** | Audits Telemetry, CallHome, Logstream & ULFD: prints `[Verdict]` (`OK` / `FAILING` / `PROXY-TLS BLOCKED` / `TOKEN MISSING`), execution token, log size, last upload success vs. proxy/TLS errors (`nstelemetry.log*`, `tlmy_*`, `onprem_tlmy_diagnostics.py.log`, `lstream.log*`, `nsulfd.log*`). On **ADC/BLX**, checks `.callhome.conf`, `callhome*.log*`, `admparam.conf`, `admautoreg.state`, `admautoreg.log*`, and built-in agent logs in `var/log/` and `var/mastools/logs/`. |
| **`mpslic [filter]`** | Audits Console/SDX pooled & LAS licensing: parses `las_license_*.csv` cleanly (hiding raw JWT blobs and converting `token_exp` Unix timestamps into readable `YYYY-MM-DD [EXPIRED]`), `lmstat.out`, `cc_on_prem_las.log*`, `*cloud_connect_diagnostics*`, `mps_cloudconnect.log*`, SDX `ProdlicSDK*.log*`, and scans `mps_config.log*` for **SDX 1-Mbps LAS throttle (`New THPT Limit: 1`)**, **Console port-80 NITRO licence deadlock**, and **`errorcode 1125`**. |
| **`mpsinv [filter]`** | Hunts NITRO/Inventory polling failures (`401`/`403`/TLS/timeout), runs the **SDX/Console OOS Classifier** (**Signature A** real VPX OOS vs. **Signature B** fake localhost `127.0.0.1:5555` OOS), flags **`action=(force_stop|stop)`** callers in `mps_service.log*`, checks AppFlow decoder drops (`mps_afdecoder*`), and inspects linked `.provisioning` & `.stylebooks` sibling bundles. |
| **`mpscve [CVE \| IP]`** | Checks Security Advisory / CVE scans (`show --adm cve`, `cve_version_check.log*`, active + dated `cve_upgrade.log*`) and cross-checks `ns.csv` + last successful inventory sync + telemetry to prove stale-inventory false positives. |
| **`mpsagent [filter]`** | Deep-dives Console Agent health: DNS (`resolv.conf`), NTP/time-sync errors, Cloud tunnel & proxy (`407`/`502`/`503`)/mTLS blockers, `mps_cloudagent.log*`, self-healing/diag/upgrade logs, and `var/sdc/log/sdc.log*`. |
| **`mpslg <pattern>`** | One-command read-only `zgrep` across **every** Console/Agent/SDX log folder (`var/mps/log`, `var/sdc/log`, `var/ulflog`, linked `.provisioning`/`.stylebooks`, and SDX Dom0 `var/log`). |

---

### Chapter 7: Decoding TCP Resets & Decrypting the Packet Capture (`nsreset` & PCAP Tools)

The customer also uploaded `nstrace1.cap` and `sslkeys.log`, and Billing VIP users reported sudden connection resets.

| Command | What Happens When You Run It |
| :--- | :--- |
| **`nsreset <code \| scaled_win \| keyword>`**<br>Flags: **`-l`**, **`-p <trace.cap> [filter]`** | **NetScaler TCP Reset Code decoder *(New in v3.6)*.** Decodes NetScaler-originated RST codes (`8196`–`10062`) stamped in `tcp.window_size_value`. Auto-detects Wireshark scaled windows (e.g., `nsreset 2360832` → `/256 = 9222` HTTP desync!). With **`-p <trace.cap>`**, extracts unscaled `tcp.window_size_value` via `tshark`, separates peer `Win=0` & OS windows from NetScaler codes, tallies top endpoints, and decodes inline. |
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

Every single tool you just read about in Chapters 2–6 is an individual building block—great when you want to zoom in on one specific thing. **`nsdeep` is the automated director that runs the exact right building blocks in the right order, caches `nsfp` and `show --classic` so nothing scans twice, deduplicates noisy logs, adds clickable line-numbered Tables of Contents, correlates multi-node cases into a 1-page Executive Case Summary, and hands you ONE tidy folder to download over WinSCP.**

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
   - **At a case root (`/upload/ftp/101988420/`):** Automatically finds every extracted bundle, backup, and standalone `ns.conf` (skipping `Old/` folders and warning if any `.tgz`/`.zip` hasn't been extracted yet), shows a numbered picker (`1`, `1 3`, or `A` for ALL), runs each target cleanly in isolation, and **automatically generates `00_CASE_SUMMARY.txt` + `00_cross_bundle_match.txt`** whenever 2+ targets are processed.
2. **Every output lands in ONE unified WinSCP folder (`101988420_triage/`) — numbered in the exact order you should read them:**

```text
/upload/ftp/101988420/101988420_triage/
├── 101988420_00_CASE_SUMMARY.txt                    <-- Read #1 (Multi-node): 1-page combined Scorecards, coverage & HA/build digest
├── 101988420_00_cross_bundle_match.txt              <-- Read #2 (Multi-node): Clocks, HA parity, RPC -secure, build mismatch & 2-way logs
├── P-10.10.1.10-24Dec2026_12_00/
│   ├── ..._01_nstriage_report.txt                   <-- Read #3: Executive Scorecard (deduped), Guards A1/A3, nsfp & [COVERAGE]/[TELEMETRY]
│   ├── ..._02_show_triage.txt                       <-- Read #7: Server 'show' suite output (from nsshow; skipped on Backups)
│   ├── ..._03_system_inventory.txt                  <-- Read #5: Line-numbered TOC + nsaudit, cached nsfp, nsgw ptr, nsips, nslist, nscerts, nstls, nsha, nslic, nssec, nsoffline, nsgslb, mpstelem
│   ├── ..._04_recent_logs.txt                       <-- Read #6: Line-numbered TOC + deduplicated Event Scorecards & timelines (+ -t slice; skipped on Backups)
│   ├── ..._05_config_diff.txt                       <-- Read #8: Saved vs Running + ns.conf.0 + ns.conf.NS* history (from nsdiff -f)
│   ├── ..._06_session_rec.txt                       <-- Your manual 'rec' transcript (never overwritten by nsdeep!)
│   └── ..._07_gw_cvad_report.txt                    <-- Read #4 (Auto on Gateway bundles): Gateway <-> CVAD proof & CVAD handoff note (from nsgw -s)
├── Console-10.10.1.40-24Dec2026/                    <-- Console gets 01, 02, 03 (cached nsfp + mpshealth/telem/lic/inv/db/cve/nssec), 04
├── Agent-10.10.1.50-24Dec2026/                      <-- Agent gets 01, 02, 03 (cached nsfp + mpshealth/telem/lic/inv/agent/nssec), 04
├── BackupFull-10.10.1.10-backupfull/                <-- Full Backup gets 01, 03 (cached nsfp + offline openssl SSL + nstls!), 05 (+ 07 if Gateway)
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
| **1. "Works Internally, Fails Externally" (Gateway ↔ CVAD)** | StoreFront Callback/Beacon/STA mismatch; DDC STA `DOWN`; Backend DTLS 1.2 `DISABLED`; Referer-only nFactor `sessionPolicy` gap; OAuth state Base64 or SAML owner mismatch; `vpn nextHopServer` trap; unlinked cert | `check vpn vserver <gw>` • `show vpn vserver <gw>` • `show vpn parameter`<br>`show vpn sfconfig` • `show vpn icaConnection` • `show vpn icaDtlsConnection`<br>`tail -f /var/log/ns.log /var/log/nsvpn.log /var/log/vpndebug.log` | **`nsgw -s`** *(or `nscvad <user>`)* — generates full 8-section boundary proof, pre-filled Wireshark filters & CVAD handoff note |
| **2. App / VIP Unreachable, Resets or HTTP 502 / 503 / 504** | Backend monitor `DOWN`; LB has 0 members or CS targets `DISABLED` LB; `USIP` without PBR; HTTP desync (Reset `9222`); built-in AppFW schema block (`APPFW_SCHEMA_VALUE_INCORRECT`); `portAllocFailed` | `show lb vserver <vs>` • `show service <svc> -detail` • `show aaa parameter`<br>`nsconmsg -K /var/nslog/newnslog -s ConLb=<IP> -d oldconmsg`<br>`curl -vk --interface <SNIP> https://<IP>` • `show portallocation -protocol 0` | `nsfp` • `nsips <vip>` • `nslist <vip>` • `nsnotice <vip>` • `nshttp` • `nsreset -p <cap>` • `nsperf` |
| **3. SSL / TLS Handshake Failures & Cert Errors** | Bound cert expired; missing intermediate (`link ssl certKey`); `-SNICert` without default fallback cert; weak TLS / profile mismatch; cert/private-key mismatch; 0-byte `.nshostuuid` / `certKey ""` KEK failure | `show ssl vserver <vs>` • `show ssl certKey <ck>` • `stat ssl`<br>`start nstrace -size 0 -mode SSLKEYLOG -link ENABLED` | `nscerts -e` • `nstls` • `nsfp` • `nscerts <name>` *(runs offline `openssl` on Full Backups!)* • `nsaudit --bindings` |
| **4. Gateway / AAA / SAML / LDAP / nFactor Login Fail** | Clock skew (`ntpd -c /etc/ntp.conf` blind daemon or `vmtoolsd` clock-war); missing SAML `-relaystateRule`/`-samlSigningCertName`; empty nFactor `policylabel`; OAuth Base64 state decode; plaintext LDAP (389) | `cat /tmp/aaad.debug` • `cat /tmp/nskrb.debug` *(1st KCD logon; CTX223494)*<br>`/netscaler/kerberos_check.sh` • `check aaa kcdAccount <name>` • `show ntp status` | `sysinfo` (TZ/NTP) • `nsfp` • `nsgw <user>` • `nsaudit --aaa` • `nsauth <user_or_ip>` |
| **5. Unexpected Reboot, Crash or HA Failover** | `NSPPE-*` or `vmcore` panic (`UNO_*.txt`); LAS expiry auto-reboot (`nscfe_licenseexp_timer_handler`); Azure `mcevf` PCI bus swap; AWS `cloud-ha-daemon` SigV4 clock skew; MPRD RST-199 storm; `/var` 100% full | `ls -lah /var/core /var/crash` • `df -akin` • `show ha node`<br>`nsconmsg -d event` • `nsconmsg -d consmsg` | `nsfp` • `nstriage -q` • `nscrashes` • `nsboot` • `nsha` • `nsperf` • `allnewnslog event` |
| **6. HA Out-of-Sync / "Works on Primary, Fails on Secondary"** | `STAYSECONDARY`/`STAYPRIMARY`; Console ISSU `start ns migration` with no `-syncvlan`; RPC Node `-secure` mismatch; firmware `Version Mismatch`; unsaved config; CTX214822 SSH perms | `show ha node` • `show ha syncFailures` • `diff ns config` | `nsmatch` • `nsfp` • `nsdiff nodeA/ nodeB/` • `nsdiff -q` / `-f` • `nsha` • `nsaudit --backup` |
| **7. Upgrade Failure or Post-Upgrade Breakage** | Classic policies (`ns_true`, `REQ.HTTP.*`) rejected in 13.1/14.1; analytics-profile `af_collector_rest_` loop; legacy `.lic` blocking 14.1-66.x+; 0-byte `.nshostuuid` KEK failure; `error_ns.conf` | `/netscaler/nspepi -c /nsconfig/ns.conf` • `/netscaler/check_invalid_config`<br>`cat /var/nsinstall/certkey_digestcheck_details.txt` | `nsaudit --upgrade` • `nsfp` • `nsdiff -f` *(diffs `ns.conf.NS*` → current)* • `nstriage -q` |
| **8. Licensing, LAS Activation & Throttling** | Expired/<30d `las_cert.pem` or `DaysToExpiration <= 30`; SDX 1-Mbps LAS invalid-token throttle; Console port-80 deadlock / `errorcode 1125`; proxy `HTTP 407`; clock skew breaking JWT; legacy `.lic` | `show ns license` • `show ns laslicense` • `show ns licenseactivationdata`<br>`/netscaler/connectivity_test.py` • `cat /var/mastools/license/license_status.conf` | `nsfp` • `nslic` • `mpslic` • `mpstelem` • `nsperf` |
| **9. GSLB Site / MEP Down & Sync Failures** | Firewall blocking MEP (`TCP 3009` SSL / `TCP 3011`); RPC password / `-secure` mismatch; expired site cert; ADNS listener down | `show gslb site` • `show gslb syncStatus`<br>`drill <fqdn> @<adns_ip>` *(no `dig` on 14.1!)*<br>`cat /var/netscaler/gslb/error /var/netscaler/gslb_sync/status` | **`nsgslb [filter]`** • `nsperf` • `nstriage -q` *(flags live MEP `DOWN` as `[CRITICAL]`)* |
| **10. Slowness, High CPU / Memory & Hardware Faults** | SSL CPU saturation; NIC/mbuf drops; ARP/MAC flapping; MPX PSU/fan/ECC/failing SSD (`SMART RAW > 0`); connection limits exceeded | `stat system -detail` *(NEVER `ns_hw_err.bash` on FIPS!)*<br>`nsconmsg -K /var/nslog/newnslog -s totaled -d statns \| grep -iE 'err\|drop\|fail'`<br>*MPX Only:* `ipmitool sensor list` • `smartctl -a /dev/ada0` • `mstlink` | `nstriage -q` • `nsperf` • `allnewnslog stats 300` • `nsps` • `pcap-conv` / `pcap-endp` |
| **11. Console (ADM) DB Bloat, Stale CVEs & Agent Offline** | Stale CVE (`ns.csv` pre-upgrade build due to `401`/`403` poll); Postgres bloat / `connection slots`; proxy `HTTP 407`; evergreen assets disabled (`NSConsoleAssetDelivery.json`); port-80 deadlock | `ps auxw \| grep -iE 'mas_\|postgres\|redis'`<br>`tail -n 40 /var/mps/log/mps_cloudagent.log /var/mps/log/mps_inventory.log` | `nsmatch -s` • `nsfp` • `mpshealth` • `mpsdb` • `mpsinv <ip>` • `mpslic` • `mpscve <CVE_or_IP>` • `mpsagent` • `mpstelem` |
| **12. SDX Hardware, XenServer Dom0, SVM & SR-IOV Issues** | Factory `var/mps/svm.conf` truncated `ifconfi`/missing `169.254.0.10`; 1-Mbps LAS throttle; OOS Sig A vs. fake `127.0.0.1:5555` Sig B; `action=force_stop`; Dom0 disk `>=90%` or RAID degraded | *Dom0:* `df -alT` • `cat /proc/mdstat` • `xl list` • `xl dmesg`<br>*SVM:* `ipmitool sensor list` • `cat /var/mps/svm.conf` | `nsfp` • `sysinfo` • `mpshealth` • `mpslic` • `mpsinv` • `nstriage -q` |
| **13. Security Incident / Possible Compromise** | `LogonPoint/a` tarball staging; `LOGIN_FAILED` shell-injection (`${IFS}`/`curl`); `INDEX:` HTTP IOC; webshell in `LogonPoint`/`var/vpn`; reverse shell; `bash.log*` or `signedexe.log` tampering; Citrix Bleed | `tail -n 50 /var/log/bash.log /var/log/sh.log`<br>`cat /var/nslog/signedexe.log` • `ls -la /var/netscaler/logon/LogonPoint/a` • `ps auxw` | **`nssec`** *(7-part threat hunt)* • **`nsfp`** • `nstriage -q` |

---

## 🔥 Live Customer Bridge Cheat Sheet (NetScaler 14.1 On-Box Only)

*(Type **`lcsh`** — or jump directly with **`lcsh ports | base | gw | pipes | scripts | trace | qol | hw`** — anytime on the analysis server to view this exact cheat sheet right in your terminal.)*

> [!WARNING]
> **Live Box vs. Offline Support Bundle:** Commands in this section run **directly on a live NetScaler appliance** (CLI or FreeBSD `shell`). Live-only items like `/tmp/*.debug` named pipes, `/netscaler/*.py`/`.sh` scripts, `/var/nsinstall/`, and `/var/netscaler/gslb/error` do **not** exist inside standard offline `show techsupport` bundles.

<details open>
<summary><strong>1. Required Ports Matrix & Live Port-Block / Firewall Diagnostics (<code>lcsh ports</code>)</strong></summary>

| Function | Required Ports |
| :--- | :--- |
| **HA (Pair)** | `UDP 3003` (heartbeats) • `TCP 3010` / `3008` SSL (sync/prop) • `TCP 22` (file sync) |
| **GSLB & MEP** | `UDP/TCP 53` (DNS/ADNS) • `TCP 3011` / `3009` SSL (MEP) • `TCP 3008` & `22` (auto-sync) |
| **Gateway / CVAD** | `TCP 443` (Client↔GW) • `TCP 80/443` (SNIP↔SF & STA `ctxsta.dll`) • `TCP 1494` (ICA) • `TCP 2598` (CGP) • `UDP 443` (EDT/DTLS) |
| **Auth / AD** | `TCP 389/636` (LDAP/S) • `UDP/TCP 88` (Kerberos) • `TCP 464` (Kpasswd) • `UDP 1812/1813` (RADIUS) • `TCP 49` (TACACS+) |
| **Mgmt / Console / Cluster** | `TCP 22/80/443` • `UDP 123` (NTP) • `UDP 514 / TCP 6514` (Syslog) • `TCP 5563` (Logstream) • `UDP 4739` (AppFlow) • `UDP 4789` (Cluster VXLAN) |

```bash
# NOTE: 'nc'/'netcat' is NOT installed on NetScaler 14.1 — use 'curl telnet://' from a specific SNIP!
curl -v --connect-timeout 3 --interface <SNIP> telnet://<IP>:<PORT>  # Proves firewall allow vs drop from SNIP
curl -vk --interface <SNIP> https://<IP>:<PORT>                      # Backend HTTPS/SNI/cert test from SNIP
ping -S <SNIP> -D -s 1472 <IP>                                       # SNIP routing + Path MTU / DF blackhole test (EDT!)
nstcpdump.sh -i <iface> host <IP> and port <PORT>                    # Live dataplane sniffer (proves SYN w/ 0 SYN-ACK or RST)
# CLI ACL/PBR check: show ns acl | show ns acl6 | show ns simpleacl | stat ns acl | show ns pbr
```

</details>

<details open>
<summary><strong>2. Live Gateway ↔ CVAD Boundary Proof (5-Minute Bridge Sequence)</strong></summary>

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
<summary><strong>3. Live Named Debug Pipes (<code>/tmp/*.debug</code>) & Built-In NetScaler 14.1 Scripts</strong></summary>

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
<summary><strong>4. Live CLI Baseline, FreeBSD Shell Power Tools (<code>drill</code>!) & Platform Checks</strong></summary>

**NetScaler 14.1 CLI Baseline:**
```text
show version | show hardware | stat system -detail | check system hwerror | show raid
show ns ip | show ns partition | show interface all | show route | show arp
show ha node | show ha syncFailures | diff ns config | show ntp status
show ns license | show ns laslicense | show ns licenseparameters | show ns licenseactivationdata | show ns licenseservers
show gslb site | show gslb syncStatus | check aaa kcdAccount <name>
show ns connectiontable "CONNECTION.IP.EQ(<Client_or_Backend_IP>)" -detail full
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

### Toolkit Help, Access & Maintenance Commands
| Command | What It Does |
| :--- | :--- |
| **`nsusage [topic]`** | Built-in plain-English command guide right in your terminal. Topics: `workflow`, `triage`, `adc`, `mps`, `logs`, `pcap` (or no args for all). |
| **`lcsh [topic]`** | Prints the Live NetScaler 14.1 On-Box Cheat Sheet (`ports`, `base`, `gw`, `pipes`, `scripts`, `trace`, `qol`, `hw`). |
| **`nsaccess` / `allow`** | *(Owner-only)* Default-restricted timed allowlist (`allow`, `rm`, `open`, `close`, `status`, `log`) with 100 KB rotating usage logs. |
| **`nsclean [-f] [--prune-logs]`** | *(Owner-only, dry-run default)* Safely cleans stale `~/.bashrc.bak.*`, orphaned `/tmp/ns_*`, stale dry-run logs & old rotated audit logs (never touches customer cases). |
| **`nsreload [-q]`** | Reloads all toolkit scripts from `~/.ns_toolkit/` (`-q` hides the banner). |
| **`nscheck`** | Runs syntax (`bash -n`), zero-CRLF, backslash, and FreeBSD `mktemp` health checks across every toolkit script. |
| **`nsupdate [-b <branch>] [--with-bashrc]`** | Pulls the latest release from GitHub, validates every script + anti-lockout before replacing anything, preserves `.access_allow`/`.usage_logs/`, removes retired modules, and reloads. |

### What's Inside This Repository
| Path | What It Is |
| :--- | :--- |
| **`ns_toolkit/`** | All `v3.6` modular Bash scripts (`load_toolkit.sh`, `00_core.sh` → `90_help.sh`, `bashrc_loader.sh`, `.gitignore`, `ns_dryrun_test.sh` — **16-phase, 160 automated self-tests**) plus the focused **`ns_toolkit/README.md`** handbook. |
| **`sample_directory_structures/`** | Real directory trees for every NetScaler appliance & backup layout (`adc_vpx.txt`, `adc_mpx_and_vpx_on_sdx.txt`, `blx_linux.txt`, `sdx_svm_and_dom0.txt`, `console_adm.txt`, `console_agent.txt`, `netscaler_backup_basic.txt`, `netscaler_backup_full.txt`, `triage_output_layout.txt`). |
| **`BundleDropPrompt.md`** | AI handoff prompt for offline bundle/backup analysis—keeps diagnosis hypothesis-driven, pairs every toolkit shortcut with raw FreeBSD commands, and enforces the strict Live vs. Support Bundle vs. Full Backup boundary. |
| **`NetscalerNewCasePrompt.md`** | AI mentor prompt for case kickoff, live calls, and customer-safe updates. |
| **`LoginApps.bat`** | Local workstation quick-launch helper script. |

### Running the Self-Test Suite
```bash
nscheck
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
# Expected: DRY-RUN SUMMARY: PASS=160 | FAIL=0 | SKIP=0
```

---

<div align="center">
  <em>Crafted &amp; Maintained by <strong>Brahma Datt</strong> — Built for NetScaler Support &amp; Escalation Engineers.</em>
</div>
