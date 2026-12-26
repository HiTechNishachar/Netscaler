<div align="center">

# NetScaler Master Triage & Support Toolkit (`v3.1-modular`)

**Turn any engineer into an escalation specialist—on a live customer bridge or inside a multi-GB offline bundle.**

![Version](https://img.shields.io/badge/version-3.1--modular-0ea5e9?style=for-the-badge)
![Detection](https://img.shields.io/badge/auto--detect-8--Way%20Engine-6366f1?style=for-the-badge)
![Safety](https://img.shields.io/badge/customer%20data-100%25%20Read--Only-16a34a?style=for-the-badge)
![Tests](https://img.shields.io/badge/verification-130%2F130%20PASS-16a34a?style=for-the-badge)
![Host](https://img.shields.io/badge/host-FreeBSD%20%7C%20Linux-475569?style=for-the-badge)

<br>

[Quick Start](#-quick-start-self-update--team-sharing) •
[80/20 Common Issues Guide](#-the-8020-field-guide-most-common-issues--exact-culprits) •
[How It Works](#-how-it-works-under-the-hood) •
[Command Reference](#-command--flag-reference) •
[Case Workflows](#-step-by-step-case-workflows) •
[Live Cheat Sheet](#-ultimate-live-troubleshooting-cheat-sheet) •
[AI Prompts](#-repository-layout--ai-prompt-architecture)

</div>

---

### One Toolkit for Every NetScaler Artifact

| Supported Targets | What You Get in Under 60 Seconds |
| :--- | :--- |
| **ADC** (`VPX`, `VPX-on-SDX`, `MPX`) • **BLX** (Linux)<br>**SDX** (SVM + XenServer Dom0 `bug-report-*`)<br>**Console (ADM)** (`.mps` + `.provisioning` + `.stylebooks`)<br>**Console Agent** (Cloud / On-Prem + SDC)<br>**Full & Basic Backups** (`nsbackup.txt`) • **Standalone `ns.conf`** | **1.** One WinSCP-ready folder (`<CASE>_triage/`) with exact line-numbered TOCs<br>**2.** Zero-false-positive Executive Scorecard (disk, cores + `UNO`, SMART/IPMI, SSL, LAS, NTP, Dom0 RAID)<br>**3.** Static upgrade/config blocker audit (`nsaudit`) + offline `openssl` cert/key verification<br>**4.** Cross-bundle clock, build & 2-way log correlation (`nsmatch`) + built-in live CLI guide (`lcsh`) |

> [!IMPORTANT]
> **100% Read-Only Safeguard:** Customer `.gz`/`.tgz` archives and bundle directories are **never** extracted in place, overwritten, or modified. All decompression happens in RAM (`zgrep`/`zcat`), `nsshow` blocks `-gz`/graph flags, temp files live in `/tmp` via FreeBSD-safe `mktemp`, and outputs save strictly under `<CASE_NUM>_triage/`.

---

## ⚡ Quick Start, Self-Update & Team Sharing

### 1. First-Time Install (FreeBSD Analysis Server / Linux)
Paste this one-liner in your terminal (MobaXterm / Windows Terminal / PuTTY) to pull `v3.1` from GitHub, install `~/.bashrc` and `~/.ns_toolkit/`, set colleague-shareable permissions, and verify health:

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

### 2. One-Command Self-Update
```bash
nsupdate                   # Pulls latest modules (incl. 15_config_audit.sh), validates, prunes retired files, reloads & runs nscheck
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc
nsupdate -b <branch>       # Pull from a specific branch
```

### 3. Share With Your Team (Zero Maintenance for Colleagues)
Colleagues on the same server do **not** copy any files—they add **one line** to their `~/.bashrc` and automatically receive every update when you run `nsupdate`:
```bash
source /home/CITRITE/brahmadatt.mishra/.ns_toolkit/load_toolkit.sh
```

### 4. New-User 60-Second Flow (Memorize Just 4 Commands)
```bash
cs 101999999       # 1. Jump into /upload/ftp/101999999
nsdeep -q          # 2. Generate WinSCP dossier (auto-detects node or opens case-root picker)
rec                # 3. (Optional) Record manual deep-dive commands cleanly to 06_session_rec.txt
lcsh               # 4. Need on-box CLI commands during a live bridge? Opens the live cheat sheet
```

> [!TIP]
> Every command supports `<cmd> -h` for instant usage help, and `nsusage [topic]` opens the built-in guide (`workflow`, `triage`, `adc`, `mps`, `logs`, `pcap`).

---

## 🎯 The 80/20 Field Guide: Most Common Issues & Exact Culprits

*80% of NetScaler escalations come down to the same repeat culprits. Use this table on live calls or offline bundles to look like a seasoned lead in the first 2 minutes.*

| Issue Category | Top Real-World Culprits (Check These First!) | Live Box Check (CLI / Shell) | Offline Check (Toolkit + Raw File) |
| :--- | :--- | :--- | :--- |
| **1. App / VIP Unreachable or 502 / 503 / 504** | • Backend monitor marked service `DOWN` (wrong `respCode`, expired backend cert, missing SNIP in subnet)<br>• Active LB vServer has 0 members or CS action points to a `DISABLED` LB<br>• `USIP` enabled without PBR (asymmetric return traffic)<br>• Higher-priority policy with `GOTO END` short-circuiting traffic | `show lb vserver <vs>`<br>`show service <svc> -detail`<br>`nsconmsg -K /var/nslog/newnslog -s ConLb=<IP> -d oldconmsg`<br>`show route` / `show ns ip` | `nsips <vip>` (trace + Wireshark filter)<br>`nslist <vip>` • `nsnotice <vip>` • `nshttp`<br>`nsaudit --bindings` (`USIP`/dangling CS/LB)<br>*Raw:* `shell/showcmds.txt`, `var/log/notice.log*`, `httperror*.log*` |
| **2. SSL / TLS Handshake Failures & Cert Errors** | • Bound certificate expired (or bound to a different vServer than expected)<br>• Missing intermediate chain (`link ssl certKey`)<br>• `-SNICert` bound with **no default fallback cert** (breaks monitors & non-SNI clients)<br>• TLS version / cipher mismatch (SSLv3/TLS1.0/1.1 disabled or missing `defaultProfile`)<br>• Cert-to-private-key mismatch after renewal | `show ssl vserver <vs>`<br>`show ssl certKey <ck>`<br>`stat ssl`<br>`start nstrace -size 0 -mode SSLKEYLOG` | `nscerts -e` (bound vs unused expired)<br>`nscerts <name>` (offline `openssl` on Full Backups catches key mismatch & SHA-1!)<br>`nsaudit --bindings` (SNI-no-default)<br>*Raw:* `showcmds.txt`, `nsconfig/ns.conf`, `nsconfig/ssl/` |
| **3. Gateway / AAA / SAML / LDAP / nFactor Login Fail** | • **Clock skew** breaking SAML assertions or Kerberos tickets (`ntpd` vs `vmtoolsd`)<br>• Missing SAML `-relaystateRule` or `-samlSigningCertName`<br>• Plaintext LDAP (389) blocked or bind DN/password expired<br>• Broken nFactor `nextFactor` loop or missing/invalid `LoginSchema` XML<br>• `CMD_EXECUTED` vs actual `LOGIN_FAILED` / `EPA_FAIL` | `cat /tmp/aaad.debug` *(live during repro!)*<br>`show ntp status` / `ntpq -npcrv`<br>`tail -f /var/log/ns.log \| grep -iE 'AAA\|SAML\|LDAP\|LOGIN'` | `sysinfo` (3-tier TZ + NTP check)<br>`nsaudit --aaa` (nFactor flow, LDAP 389, SAML, LoginSchema XML)<br>`nsauth <user_or_ip>`<br>*Raw:* `var/log/ns.log*`, `var/log/ntpd.log*`, `nsconfig/loginschema/` |
| **4. Citrix ICA / HDX App Launch Fails** | • STA server unreachable or mismatched STA ID between Gateway & StoreFront<br>• Wrong `storefrontUrl`, `ssoDomain`, or `ICAOnly` in `vpn sessionAction`<br>• Firewall blocking SNIP → VDA (`TCP 1494` ICA, `TCP 2598` CGP, `UDP 443` EDT)<br>• Gateway VIP missing `-staServer` binding | `show vpn vserver <gw>`<br>`show vpn sessionAction`<br>`tail -f /var/log/ns.log /var/log/nsvpn.log` | `nsvpn <user_or_ip>` • `nsaudit --aaa`<br>`nsips <gw_vip>` (VIP + SNIPs + StoreFront)<br>`pcap-inject` + Wireshark hop checklist<br>*Raw:* `var/log/ns.log*`, `var/log/nsvpn.log*` |
| **5. Unexpected Reboot, Crash or HA Failover** | • `NSPPE-*` or `vmcore` kernel panic (check `UNO_*.txt` faulting function)<br>• Heartbeat loss (L2/MTU/switch flap, overloaded CPU, or `haMonitor` interface down)<br>• `/var` or `/flash` 100% full (or inode exhaustion)<br>• Undersized VPX RAM (<4 GB or <2 GB/vCPU) or `vmtoolsd` clock jump | `ls -lah /var/core /var/crash`<br>`df -h` • `show ha node`<br>`nsconmsg -d event`<br>`nsconmsg -d consmsg` | `nstriage -q` (Scorecard + crash-anchored sweep + `UNO` top-of-stack)<br>`nscrashes` • `nsboot` • `nsha`<br>`allnewnslog event` • `allnewnslog consmsg`<br>*Raw:* `var/core/*`, `var/log/messages*`, `bigfoot_analysis/` |
| **6. HA Out-of-Sync / "Works on Primary, Fails on Secondary"** | • `STAYSECONDARY` or `STAYPRIMARY` left enabled after maintenance<br>• Firmware `Version Mismatch` between nodes<br>• Admin forgot `save ns config` (unsaved running drift lost on reboot)<br>• Missing cert/file on Secondary causing `PARTIAL_FAIL` during sync | `show ha node`<br>`show ha syncFailures`<br>`diff ns config` | `nsmatch` (compares both nodes' builds & clocks)<br>`nsdiff nodeA/ nodeB/` (direct 2-bundle diff)<br>`nsdiff -q` / `nsdiff -f` • `nsha` • `nsaudit --backup`<br>*Raw:* `var/nssynclog/sync_batch_status.log`, `showcmds.txt` |
| **7. Upgrade Failure or Post-Upgrade Breakage** | • **Classic policies** (`ns_true`, `REQ.HTTP.*`, classic AAA/Filter/VPN) rejected on 13.1/14.1<br>• **Legacy `.lic` files** still in `/nsconfig/license/` (14.1-66.x+ blocks file-based licensing post-April 2026)<br>• Partial config load errors logged in `nsconfig/error_ns.conf`<br>• Deprecated commands (`patclass`, `lsn`, empty `HTTP.REQ.BODY()`) | `show --classic` *(or check `nsconfig/error_ns.conf`)*<br>`ls -la /nsconfig/license/`<br>`show ns version` | `nsaudit --upgrade` (classic policies + `.lic` + deprecated cmds)<br>`nsdiff -f` (diffs `ns.conf.NS*` pre-upgrade snapshot → current)<br>`nstriage -q` (flags non-empty `error_ns.conf`)<br>*Raw:* `nsconfig/error_ns.conf`, `nsconfig/ns.conf.NS*` |
| **8. Licensing, LAS Activation & Throttling** | • Expired or <30d expiring `las_cert.pem` client certificate<br>• Proxy (`HTTP 407`) or firewall blocking LAS/Cloud Connect endpoints<br>• Clock skew breaking LAS JWT (`nbf`/`exp`) validation<br>• Legacy `.lic` conflicting with Online JWT / Offline LAS blobs<br>• Bandwidth/vCPU cap reached (`bw_limit` / `rate_limit` drops) | `show ns license`<br>`show ns licenseparameters`<br>`show ns licenseservers`<br>`cat /nsconfig/license/.laslicinfo` | `nslic` (`.laslicinfo` JSON + `las_cert.pem` active expiry + `.lic`)<br>`mpslic` (Console `las_license_*.csv` with readable `token_exp` dates + Cloud Connect logs)<br>*Raw:* `nsconfig/license/`, `var/log/license.log`, `onprem_cloud_connect_diagnostics.log` |
| **9. Slowness, High CPU / Memory & Packet Drops** | • SSL handshake CPU saturation or high management CPU<br>• NIC/mbuf drops, TCP retransmits, or ARP/MAC flapping (`duplicate IP`)<br>• Hardware fault on MPX (PSU, fan, ECC, failing SSD with SMART `RAW > 0`)<br>• System connection/table limits exceeded | `stat system` • `show cpu` • `show memory`<br>`nsconmsg -K /var/nslog/newnslog -s totaled -d statns \| grep -iE 'err\|drop\|fail'`<br>`ipmitool sensor list` • `smartctl -a /dev/ada0` | `nstriage -q` (RAM sizing, `statns`, `bigfoot` `system_limits`, SMART/IPMI, ARP)<br>`allnewnslog stats 300` • `nsps`<br>`pcap-conv` / `pcap-endp`<br>*Raw:* `offline_analysis/stats_newnslog`, `bigfoot_analysis/`, `shell/smartctl_*.out` |
| **10. Console (ADM) DB Bloat, Stale CVEs & Polling Fails** | • Stale CVE false positive: ADC was upgraded, but Console `ns.csv` still shows old build because inventory/NITRO polling (`401`/`403`) or telemetry is broken<br>• PostgreSQL table bloat (`disk_usage.txt`) or `remaining connection slots reserved`<br>• AppFlow `mas_afdecoder` queue overflow / drops | `ps auxw \| grep -iE 'mas_\|postgres\|redis'`<br>`df -h` • `tail -n 30 /var/mps/log/mps_inventory.log` | `nsmatch -s` (proves ADC actual vs Console polled build + API pollers)<br>`mpshealth` (sorted PG table sizes + collapsed idle Postgres)<br>`mpsdb` • `mpsinv <ip>` • `mpscve <CVE_or_IP>`<br>*Raw:* `var/mps/mpsdb/ns.csv`, `postgresql-*.log*`, `pgxl_node_client_handler.py.log` |
| **11. Console Agent Offline / Telemetry Not Uploading** | • Corporate proxy blocking cloud tunnel (`HTTP 407`/`502`/`503`) or TLS/mTLS inspection breaking cert pin<br>• Missing `telemetry_execution_token.txt` on Console<br>• DNS/NTP misconfig in `etc/resolv.conf` or `etc/ntp.conf`<br>• Built-in ADC agent (`mastools`) registration/proxy failure | `tail -n 40 /var/mps/log/mps_cloudagent.log`<br>`tail -n 30 /var/sdc/log/sdc.log`<br>`cat /etc/resolv.conf /etc/ntp.conf` | `mpsagent [ip]` • `mpstelem` (Console/Agent + ADC `mastools`/`callhome`)<br>`nstriage -q` (`[TELEMETRY]` verdict)<br>*Raw:* `mps_cloudagent.log*`, `onprem_tlmy_diagnostics.py.log`, `lstream.log*`, `mastools_*.log*` |
| **12. SDX Hardware, XenServer Dom0 & SR-IOV Issues** | • Dom0 `/` or `/var` disk `>=90%` full (`df-alT.out`)<br>• Degraded Dom0 software RAID (`mdstat.out` `[U_]`/`(F)`)<br>• SVM cannot reach XenServer (`xen.csv` `is_xen_reachable=false`)<br>• IPMI PSU/fan/thermal fault or QAT SSL VF allocation failure | *Dom0:* `df -alT` • `cat /proc/mdstat` • `xl list` • `xl dmesg`<br>*SVM:* `ipmitool sensor list` | `sysinfo` (Xen version/BIOS/VFs) • `mpshealth` (SVM + Dom0 RAID/QAT/IPMI/OVS)<br>`nstriage -q` (accurate Dom0 `df-alT.out` + RAID + IPMI)<br>*Raw:* `bug-report-*/df-alT.out`, `mdstat.out`, `xen.csv`, `xensource.log` |

---

## 🧠 How It Works Under the Hood

### 1. Automatic 8-Way Detection Engine (`_ns_ctx`)
Run commands from **anywhere**—deep inside `var/nslog/`, at the bundle root, inside an SDX SVM/Dom0 subfolder, or at the case root `/upload/ftp/<CASE>/`:

| Priority | Detected Type | Detection Fingerprints | `nsdeep` Files Generated |
| :---: | :--- | :--- | :--- |
| **1** | **`SDX`** | `SDX/Management_Service_*`, `initsvm.log`, `xen.csv`, `etc/sdx-inventory`, `etc/xensource-inventory`, or isolated `bug-report-*` *(never hijacks numeric case roots)* | `01`, `02`, `03`, `04` |
| **2** | **`ADM_AGENT`** | `mpsconfig/.lmp/agent`, `mps_cloudagent.log*`, `agent_self_healing.log*`, `register_agent_cloud.py.log*`, or minimal `var/mps` without `mpsdb/*.csv` | `01`, `02`, `03`, `04` |
| **3** | **`ADM`** *(Console)* | `var/mps/adm_db_schema_dump.sql`, `admsysinfo_console.log*`, or `var/mps/mpsdb/*.csv` *(auto-links `.provisioning` & `.stylebooks` siblings)* | `01`, `02`, `03`, `04` |
| **4** | **`BLX`** *(Linux)* | `etc/blx/blx.conf`, `root/.blx/blx-mode`, or `var/log/blx-boot.log` | `01`, `02`, `03`, `04`, `05` |
| **5** | **`BACKUP_FULL`** | `nsbackup.txt` + `nsconfig/ns.conf` + (`nsconfig/ssl/` or `nsconfig/license/` or backup level `2`/`3`) | `01`, `03`, `05` |
| **6** | **`BACKUP_BASIC`** | `nsbackup.txt` + `nsconfig/ns.conf` (without `ssl/` or `license/`) | `01`, `03` |
| **7** | **`ADC`** | `nsconfig/ns.conf` or `var/nslog/` *(auto-classifies `VPX`, `VPX-on-SDX`, or `MPX` in `sysinfo`)* | `01`, `02`, `03`, `04`, `05` |
| **8** | **`NSCONF`** | Standalone `ns.conf` / `*.conf` with NetScaler `#NS`/`#BLX` build headers or `set ns config`/`add vserver` | `01`, `03` |

> [!NOTE]
> Case-root discovery automatically skips `Old/`, `old/`, `archive/`, and `backup_old/` folders so stale archives aren't swept by mistake (`nsdeep` prints a note when skipped; `cd` into them directly anytime).

### 2. Unified WinSCP Output Folder & Reading Order
Every target routes into **one** folder at the numeric case root with collision-safe `<CASE>_<Node>_` filenames:

```text
/upload/ftp/101999999/101999999_triage/
├── 101999999_00_cross_bundle_match.txt                # (Multi-bundle) Clock/TZ, build mismatch, firmware jumps & 2-way logs
├── P-10.10.1.10-24Dec2026_12_00/                      # Normalized prefix: P-, S-, BLX-, SDX-, Console-, Agent-, BackupFull-, BackupBasic-, Conf-
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_01_nstriage_report.txt   # Start here: Executive Scorecard & silent killers
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_02_show_triage.txt       # Context-aware server 'show' suite
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_03_system_inventory.txt  # Line-numbered TOC + all overview tools (incl. nsaudit)
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_04_recent_logs.txt       # Line-numbered TOC + chronological Smart-Dedup logs (+ -t slice)
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_05_config_diff.txt       # Structural + unsaved param diff + ns.conf.0 / NS* history
│   └── 101999999_P-10.10.1.10-24Dec2026_12_00_06_session_rec.txt       # Clean ANSI-free manual session log created by 'rec'
```

### 3. Smart Log Deduplication & FreeBSD Performance
- **In-Memory Smart Dedup (`_ns_smart_dedup`):** Collapses 50,000+ noisy lines into a frequency-ranked `[EVENT SCORECARD]` (masking ISO-8601, syslog, embedded GMT, and Console `DD Mon YY` timestamps, `[#PID]` threads, IPs, UUIDs, cookies, and Agent `trace-id`/`span-id`, and slicing multi-MB single-line payloads at 600 chars) + a chronological `[SMART-CAPPED TIMELINE]` keeping the first 10 + last 10 of repeating patterns and 100% of rare events.
- **FreeBSD Native:** Runs heavy pipelines under `LC_ALL=C`, handles BSD `.0`, Python `.1.gz`, dated `postgresql-*.log*`, `cve_upgrade.log*` (active `.log` always prioritized), and `lstream.log*`, uses Ctrl+C-safe spinners (`${BASHPID:-$$}`), and auto-bypasses `less` on pipes (`! -t 1`) or `rec`.

---

## 📖 Command & Flag Reference

### Top 12 Everyday Commands (At a Glance)

| Command | Purpose | Most-Used Invocation |
| :--- | :--- | :--- |
| **`nsdeep`** | Complete WinSCP dossier (`00_`–`05_`) | `nsdeep -q` or `nsdeep -a -q -t 'Dec 24 12:'` |
| **`nstriage`** | Phase 1 Silent-Killer Audit + Scorecard | `nstriage -q` (~5s) or `nstriage -f` |
| **`nsaudit`** | Static `ns.conf` & Backup upgrade/config auditor | `nsaudit` / `nsaudit --upgrade` / `nsaudit --aaa` |
| **`sysinfo`** | 8-way hardware, build, HA, TZ/NTP & backup dashboard | `sysinfo` |
| **`nsips`** | Quote-aware IPv4/IPv6/GSLB topology + Wireshark filter | `nsips <vip_or_ip>` or `nsips -w <vip>` |
| **`nslist`** | vServers, Services, ServiceGroups & object detail | `nslist -d <name>` or `nslist -p <part> -v` |
| **`nsdiff`** | Config comparer (Saved/Running, Backups, or 2 bundles) | `nsdiff -q` / `nsdiff -f` / `nsdiff dirA/ dirB/` |
| **`nscerts`** | Quote-aware SSL audit (live OR offline `openssl` on Backups) | `nscerts -e` or `nscerts <name>` |
| **`nsmatch`** | Cross-bundle TZ, build, firmware jump & 2-way log correlator | `nsmatch -s` or `nsmatch <IP_or_CVE>` |
| **`nssec`** | 6-part security & threat hunt (webshells, logins, Bleed, WAF) | `nssec` |
| **`rec`** | Record manual session to clean plain-text `06_session_rec.txt` | `rec` → *(work)* → `rec stop` |
| **`lcsh` / `nsusage`** | On-box live CLI cheat sheet / in-terminal command guide | `lcsh` • `nsusage workflow` |

<details>
<summary><strong>A. Toolkit Lifecycle & Navigation (click to expand)</strong></summary>

| Command & Flags | Plain-English Explanation & Example |
| :--- | :--- |
| **`cs <case_num>`** | Jumps directly to `/upload/ftp/<case_num>`. Example: `cs 101963844` |
| **`nsctx [-r]`** | Shows active target root, detected type (`ADC`/`BLX`/`SDX`/`ADM`/`ADM_AGENT`/`BACKUP_FULL`/`BACKUP_BASIC`/`NSCONF`), linked sub-roots, key files, and WinSCP output folder (`-r` resets cache). |
| **`nsroot`** | Immediately `cd`s back to the active bundle root from anywhere deep inside logs. |
| **`nsupdate [-b <branch>] [--with-bashrc]`** | Pulls latest `ns_toolkit/` from GitHub, validates every `.sh` (`bash -n`, zero CRLF, zero broken `\`, FreeBSD `mktemp`), prunes retired modules, reloads, and runs `nscheck`. |
| **`nsreload [-q]`** | Reloads all toolkit modules from `$_NS_TOOLKIT_DIR` (`-q` suppresses banner). |
| **`nscheck`** | Runs static hygiene & syntax gates on `load_toolkit.sh` and all `[0-9][0-9]_*.sh` modules. |
| **`nsusage [topic]`** | Built-in guide (`workflow`, `triage`, `adc`, `mps`, `logs`, `pcap`, or `all`). |
| **`lcsh`** | Prints the live NetScaler CLI & FreeBSD shell cheat sheet for customer bridge calls. |
| **`ff <name>` / `ft <text>` / `json <file>`** | Recursive filename search / binary-safe colored text search / colorized `jq` JSON viewer. |
| **`ll` / `lr` / `llr` / `alert`** | `ls -lah` / `ls -lahR` / ASCII directory tree / completion bell + `[DONE]`/`[FAIL]`. |

</details>

<details>
<summary><strong>B. Master Triage, Dossier Engine & Session Recorder (click to expand)</strong></summary>

| Command & Flags | What It Does |
| :--- | :--- |
| **`nsdeep [-q] [-a] [-t "<ts>"]`** | Context-aware WinSCP dossier generator (`01_`–`05_`). Inside a bundle/backup runs immediately; at a case root opens a multi-select picker, skips `Old/`, and auto-runs `nsmatch -s` when 2+ targets run.<br>• `-q`: Fast live-call mode (`nsshow -f`, 1 rotated log, 20k raw cap).<br>• `-a`: Non-interactive all targets at case root.<br>• `-t "<pattern>"`: Appends a fast, path-shortened cross-log incident time slice to `04_recent_logs.txt`. |
| **`nstriage [-q \| -f]`** | Phase 1 Silent-Killer Audit + Executive Scorecard → `01_nstriage_report.txt` (`-q` skips Phase 2; `-f` runs fast `nsshow -f`). Covers disk/inodes, nested MPX cores + `UNO` crash signature + `core_not_uploaded.out`, crash-anchored sweep, NTP clock-war, RAM sizing, accurate SMART (`RAW > 0`) & IPMI status-column checks, `las_cert.pem` expiry + `.laslicinfo` + legacy `.lic`, HA & `error_ns.conf`, unsaved config drift, bound vs unused expired SSL certs, `disable vserver`, DOWN entities, `bigfoot` `system_limits`, Dom0 `df-alT.out` + RAID, `[TELEMETRY]`, and `nsaudit` static flags. On Backups/`NSCONF`, runs dedicated static/offline audit cleanly. |
| **`nsshow [-f] [--noprompt]`** | Context-aware wrapper around the server's `show` script → `02_show_triage.txt`. Suppresses `SyntaxWarning`, auto-`cd`s into SDX `Management_Service_*`, guards renamed Console folders, catches upstream `show` tracebacks cleanly, blocks `-gz`/graphs, and supports pressing `s` to skip slow checks. |
| **`rec [status \| stop]`** | Records manual troubleshooting into ANSI-clean `06_session_rec.txt` (auto-disables pager; auto-stops on 2h idle or leaving the recorded folder). |

</details>

<details>
<summary><strong>C. Static Config Audit, Backups, ADC / BLX / MPX, HA, Licensing & SSL (click to expand)</strong></summary>

| Command & Flags | Plain-English Explanation & Examples |
| :--- | :--- |
| **`nsaudit [options] [file_or_dir]`** | Static `ns.conf` & Backup auditor (`ADC`, `BLX`, `BACKUP_FULL`, `BACKUP_BASIC`, `NSCONF`):<br>• `--upgrade`: Classic policy blockers, deprecated 14.1 cmds, legacy `.lic` 14.1-66.x+ blocker, SSL `defaultProfile` & weak TLS.<br>• `--bindings`: Unbound SSL VIPs (honors `disable vserver`), `-SNICert` without default fallback cert, undefined certs, missing `nsconfig/ssl/` files, empty LBs, broken CS targets, unenabled features.<br>• `--aaa`: nFactor policy graph, plaintext LDAP (389), SAML missing signing cert / `relaystateRule`, missing STA servers, missing LoginSchema XMLs.<br>• `--backup`: USIP without PBR, default route, `STAYSECONDARY`/`STAYPRIMARY`, `haMonitor OFF`, `ZebOS.conf`, `ntp.conf`, `rc.netscaler`, AppFW/Bot sigs, KEK rotations & Full-Backup restore keys (`.F1.key`, `.F2.key`, `.skf`, `.nscfg_hostuid`).<br>• `-p <partition>`: Audit a specific Admin Partition. |
| **`sysinfo`** | 8-way dashboard: Platform, Firmware, Serial, Host ID, HA State, Active Partitions, Backup metadata/SSL file count, 3-Tier Clock/TZ (incl. Dom0 `curtime.out` & `ns.log` local-vs-GMT) + NTP, Kernel, Uptime, CPU & RAM. |
| **`nsips [-p <part>] [<q> \| -v [q] \| -s \| -w <q>]`** | Quote-aware IPv4/IPv6/GSLB topology from `ns.conf`. Passing a VIP name or IP traces `CS -> LB/VPN -> Service/SG -> Backends` and emits valid `ip.addr ==` / `ipv6.addr ==` Wireshark filters (`-w` = filter only, `-v` = VIPs, `-s` = NSIP/SNIP/VLAN/NetProfiles/routes). |
| **`nslist [-p <part>] [<name> \| -v \| -s \| -g \| -d <name>]`** | Quote-aware Virtual Server (LB/CS/VPN/AAA/GSLB), Service & ServiceGroup tables, or full config + bindings + SSL + live `showcmds` status for `<name>`. |
| **`nsdiff [-q \| -f \| <fileOrDirA> <fileOrDirB>]`** | Single-pass config comparer (fast on 28 MB+ configs):<br>• *(no flags)*: Interactive 2-step picker across saved, running, upgrade (`NS*`), and backup configs.<br>• `-q`: 1-line timestamp-aware unsaved drift check (filters running-config explicit defaults).<br>• `-f`: Full structural diff + unsaved parameter diff when `Saved < Changed` + `ns.conf.0` & `ns.conf.NS*` history (also works on `BACKUP_FULL`!).<br>• `<dirA> <dirB>`: Direct comparison of two bundles' `ns.conf` files from the case root. |
| **`nscerts [<name> \| -e \| -b [name]]`** | Quote-aware SSL audit. Uses `showcmds.txt` on full bundles, OR automatically runs **offline `openssl`** on `BACKUP_FULL` `nsconfig/ssl/` (expiry, `<30d` SOON, weak SHA-1, missing files, and **cert-to-private-key mismatch**). `-e` = expired only + chains/bindings; `-b` = all chains & bindings. |
| **`nsha`** | Parses `show ha node`, `show ha syncFailures`, fallback `show_ha.txt`/`newnslog`, and `var/nssynclog/sync_batch_status.log`. |
| **`nslic`** | Live `show ns license*`, decodes `.laslicinfo` JSON, detects Online JWT vs Offline LAS blobs, checks **active `las_cert.pem` expiry** via `openssl`, flags legacy `.lic` files, and scans newest logs. |
| **`nssec`** | 6-part security & threat hunt: (1) whitelisted suspicious processes/reverse shells, (2) LogonPoint/vpn/themes/htmlinjection webshells, (3) cron/`rc.netscaler`/SSH persistence, (4) local admins/superusers/weak TLS/SNIP mgmt, (5) SSH/GUI logins + risky `CMD_EXECUTED`, (6) multi-file Gateway brute-force, Citrix Bleed & WAF/Bot counts. |

</details>

<details>
<summary><strong>D. Console (ADM), Agent, SDX, Telemetry, CVE & Cross-Bundle (click to expand)</strong></summary>

| Command & Flags | Plain-English Explanation & Examples |
| :--- | :--- |
| **`nsmatch [IP \| CVE] [-s]`** | **Cross-Bundle Correlator** across all targets in a case folder:<br>1. Auto-detects pairing (**ADC+Console/Agent**, **HA Pair**, or **Same-Node Snapshots** with automatic firmware jump callouts).<br>2. Side-by-side Clock & Timezone alignment table.<br>3. ADC actual build vs Console polled build (`ns.csv` / `managed_device.csv`, quote-safe).<br>4. 1-line ADC NITRO API poller summary + 2-way newest-first log correlation (`nitro.log*`/`admautoreg.log*`/`mastools*` ↔ MPS logs).<br>• `-s`: Saves `<CASE>_00_cross_bundle_match.txt`. |
| **`mpshealth`** | Disk partitions, **sorted Top 15 PostgreSQL table sizes** (`disk_usage.txt`), collapsed idle Postgres + `mas_*` daemons, `ha_info.csv`, `system_health/*`, cores. On **SDX**: SVM `xen.csv`, `xen_health_*.csv`, SVM & Dom0 IPMI/SEL, SR-IOV VFs, Dom0 `df-alT.out`, `mdstat.out` (RAID), `qat-all.txt`, `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS`. |
| **`mpsagent [filter]`** | Console Agent DNS/NTP/time-sync, Cloud tunnel & proxy (`407`/`502`/`503`)/mTLS blockers, `mps_cloudagent.log*`, self-healing/diag/upgrade, and `var/sdc/log/sdc.log*`. |
| **`mpstelem [filter]`** | Telemetry/CallHome verdict, token, log size, upload success vs proxy/TLS errors (`nstelemetry.log*`, `tlmy_*`, `onprem_tlmy_diagnostics.py.log`), `lstream.log*`/`nsulfd.log*`; on **ADC/BLX**, audits `.callhome.conf`, `callhome*.log*`, and built-in agent **`mastools_*.log*`**. |
| **`mpsdb [filter]`** | PostgreSQL/PGXL/Redis audit: `DbCorruptionCheck.log` (healthy table summary + real corruption hits), dated `postgresql-*.log*`, `pgxl_node_client_handler*.log*`, `pg_ctl.log`, `db_log_purge*`, and Redis. |
| **`mpslic [filter]`** | Quote-safe `las_license_*.csv` (omits raw Base64 JWT blobs, converts `token_exp` epochs to `YYYY-MM-DD [EXPIRED]`), `lmstat.out`, `cc_on_prem_las`, `*cloud_connect_diagnostics*`, `mps_cloudconnect.log*`, `ProdlicSDK*.log*`. |
| **`mpsinv [filter]`** | Inventory/NITRO polling errors (`401`/`403`/TLS/timeout), `mps_event`/`mps_service`, AppFlow (`mps_afdecoder*`/`mps_afanalytics*`), and linked `.provisioning`/`.stylebooks` logs. |
| **`mpscve [CVE \| IP]`** | Security Advisory / CVE audit + stale-inventory verification (`show --adm cve`, `cve_version_check.log*`, active + dated `cve_upgrade.log*`, quote-safe `ns.csv` polled builds & last inventory sync). |
| **`mpslg <pattern>`** | Unified read-only `zgrep` across `var/mps/log`, `var/sdc/log`, `var/ulflog`, linked `.provisioning`/`.stylebooks`, and SDX Dom0 `var/log`. |

</details>

<details>
<summary><strong>E. Raw Log Hunters, Multi-Folder Telemetry & PCAP Suite (click to expand)</strong></summary>

*(Standalone hunters return **100% raw unfiltered lines** and auto-page via `less` only when output exceeds 500 lines on a TTY.)*

| Command & Flags | Target / What It Does |
| :--- | :--- |
| **`nslg [q]`** / **`nscfg [q]`** | Step through rotated `var/log/ns.log*` newest-first or `zgrep` all / Step through or grep `nsconfig/ns.conf*`. |
| **`nstime <pattern>`** | Correlates `ns.log*`, `messages*`, `notice.log*`, and `nitro.log*` simultaneously for a timestamp window. |
| **`nswaf [q]`** / **`nsauth [q]`** / **`nsvpn [q]`** | Raw `APPFW_*`/`BOT_*` / `AAA`/`SAML`/`LDAP`/`LOGIN`/`EPA` / `sslvpn`/`STA`/`ICA`/`VPN_` (excludes `CMD_EXECUTED`). |
| **`nsnotice [q]`** / **`nshttp [q]`** / **`nsapi [q]`** | Monitor `UP`/`DOWN` & `MONITOR_FAILURE` / HTTP 5xx (`httperror*.log*`) / NITRO API calls & JSON errors. |
| **`nscrashes`** / **`nsboot`** / **`nsoffline`** | Cores (incl. MPX `var/core/<N>/`) + `UNO_*.txt` + `core_not_uploaded.out` / Reboots & panics / `offline_analysis/event_newnslog*`. |
| **`nsps [q]`** / **`nsroute [q]`** | Process snapshot (`ps-aluxHwr`/`ps-aluxwr`/`ps-aux`) / Routing table (`netstat-rn.out` or Dom0 `ip-route.out`). |
| **`allnewnslog [mode] [interval]`** | Loops all `var/nslog/newnslog*` folders running `nsconmsg -K <dir> -d <mode> [-T <sec>] -s disptime=1` (default: `event`). |
| **`pcap-inject <keys> <in.pcap> [out.pcapng]`** | Embeds TLS master secrets into a portable `.pcapng` via `editcap` (opens pre-decrypted in Wireshark; tab-completes keys & captures). |
| **`pcap-sni` / `pcap-http` / `pcap-conv` / `pcap-endp`** | CLI `tshark` extractors for TLS SNI (CSV), HTTP requests (CSV), TCP conversations, and IP endpoints (`pcapinfo`/`pcapmerge`/`pcap-ssl` aliases included). |

</details>

---

## 🛠️ Step-by-Step Case Workflows

<details open>
<summary><strong>1. First 60 Seconds of Any New Case (Bundle, Multi-Node, Backup, or Standalone ns.conf)</strong></summary>

```bash
cs <CASE_NUM>          # Jump to the case folder
nsdeep -a -q           # Fast dossier for EVERY extracted target + auto nsmatch -s (skips Old/)
```
1. Download **one** folder via WinSCP: `<CASE_NUM>_triage/`.
2. Open `*_01_nstriage_report.txt` and jump straight to **`[EXECUTIVE SCORECARD]`**.
3. Use the exact line-numbered TOCs in `*_03_system_inventory.txt` and `*_04_recent_logs.txt` to inspect details.
4. Before running manual deep-dive commands on the server, `cd` into the target bundle and type `rec` so everything saves cleanly to `*_06_session_rec.txt`.

</details>

<details>
<summary><strong>2. Crash, Unexpected Reboot, or HA Failover Investigation</strong></summary>

```bash
cs <CASE_NUM>
nsdeep -a -q -t 'Dec 24 12:0[0-5]'   # Fast dossier + 5-min incident slice across both HA nodes
cd collector_P_<ip>_* && rec
nscrashes                           # Core files (incl. MPX var/core/1/), UNO_*.txt & core_not_uploaded.out
nsboot                              # Panics, savecore.log & reboot timestamps
nsha                                # HA node state, syncFailures & nssynclog
allnewnslog event                   # Exact HA/entity transition timeline across all newnslog* folders
allnewnslog consmsg                 # PE/kernel console warnings right before the crash
rec stop
```

</details>

<details>
<summary><strong>3. "Nothing Changed" / Post-Upgrade Regression & Two-Bundle Comparison</strong></summary>

```bash
cs <CASE_NUM>
nsmatch                             # Highlights firmware jumps (e.g., 73.49 -> 73.66) & clock skew
nsdiff collector_P_old/ collector_P_new/   # Direct structural + unified diff between 2 bundles
# Inside a bundle:
nsdiff -q                           # 1-line unsaved drift check (filters running-config defaults)
nsdiff -f                           # Unsaved param changes (when Saved < Changed) + ns.conf.0 + ns.conf.NS*
nsaudit --upgrade                   # Classic policy blockers, deprecated 14.1 cmds & legacy .lic check
```

</details>

<details>
<summary><strong>4. VIP / Backend / SSL / Admin Partition Outage</strong></summary>

```bash
nsips "Prod Portal"                 # Quote-aware CS -> LB -> ServiceGroup -> Backend trace + Wireshark filter
nslist -d "Prod Portal"             # Definition, monitors, policies, SSL profile & live showcmds status
nscerts -e                          # Expired certs + chain walk + exact vServers bound
nsaudit --bindings                  # Unbound SSL VIPs & -SNICert VIPs missing a default fallback cert
nsnotice "Prod Portal"              # Backend monitor flaps & MONITOR_FAILURE events
nsips -p <partition> -v             # Inspect VIPs inside a specific Admin Partition
```

</details>

<details>
<summary><strong>5. Backup-Only (Full / Basic Backup) & Standalone ns.conf Cases</strong></summary>

```bash
cs <CASE_NUM>
nsdeep -q                           # Auto-generates 01/03/(05) and skips 02_show & 04_logs cleanly
nsaudit                             # Full static audit (upgrade blockers, bindings, nFactor, ZebOS, restore keys)
nscerts                             # On BACKUP_FULL: runs offline openssl expiry, SHA-1 & cert/key mismatch audit!
nslic                               # On BACKUP_FULL: decodes .laslicinfo, checks las_cert.pem expiry & legacy .lic
nsdiff -f                           # On BACKUP_FULL: diffs ns.conf.0 -> ns.conf and latest ns.conf.NS* -> ns.conf
```

</details>

<details>
<summary><strong>6. Console (ADM), Agent, Telemetry, Stale CVE & SDX Triage</strong></summary>

```bash
# Multi-bundle ADC + Console/Agent correlation:
cs <CASE_NUM> && nsdeep -a -q       # Generates all node dossiers + 00_cross_bundle_match.txt

# Console (.mps):
mpshealth                           # Sorted Top 15 Postgres table sizes + collapsed idle Postgres
mpsdb                               # Healthy table count, real corruption hits, pgxl_node_client_handler & postgresql-*
mpslic                              # Quote-safe las_license_*.csv (human token_exp dates) + Cloud Connect diagnostics
mpsinv <adc_ip>                     # NITRO 401/403 polling errors, AppFlow drops & .provisioning/.stylebooks
mpscve <CVE_or_IP>                  # Proves stale-inventory CVE false positives against ns.csv & sync logs

# Console Agent (or ADC built-in mastools):
mpsagent <adc_ip>                   # DNS/NTP, 407/502/503 proxy, mTLS, mps_cloudagent & sdc.log
mpstelem                            # Telemetry verdict + onprem_tlmy_diagnostics + lstream.log* (or ADC mastools)

# SDX (works from SDX_*, Management_Service_*, or standalone bug-report-*):
sysinfo && mpshealth                # XenServer reachability, SR-IOV VFs, IPMI, Dom0 RAID/QAT/df-alT.out
```

</details>

<details>
<summary><strong>7. Security Threat Hunt (`nssec` v2) & Encrypted PCAP Decryption (`pcap-*`)</strong></summary>

```bash
# Security Threat Hunt:
nssec                               # Whitelisted processes, webshells/themes, cron/SSH persistence, weak TLS,
                                    # SSH/GUI logins, risky CMD_EXECUTED, Citrix Bleed & WAF/Bot counts

# Encrypted nstrace + sslkeys.log:
nsips -w <vip_name_or_ip>           # Copy exact IPv4 or IPv6 Wireshark filter from ns.conf
pcapinfo trace.cap                  # Packet count, time range & capture size
pcap-sni trace.cap                  # TLS versions & SNI hostnames (CSV)
pcap-inject sslkeys.log trace.cap   # Embeds TLS keys -> trace.pcapng (opens pre-decrypted in Wireshark)
pcap-http trace.pcapng              # Inspect decrypted HTTP requests in CLI
```

</details>

---

## 🔥 Ultimate Live Troubleshooting Cheat Sheet

*(Built directly into the toolkit via **`lcsh`** for instant access during customer bridges.)*

<details open>
<summary><strong>1. Universal Live Baseline & <code>nsconmsg</code> Power Commands</strong></summary>

**ADC CLI Baseline:**
```text
show version | show hardware | show ns ip | show ns partition
stat system  | show cpu      | show memory
show ha node | show ha syncFailures | diff ns config
show interface all | show route | show arp
show ns license | show ns licenseparameters | show ns licenseservers
show ntp status | show ntp server
```

**FreeBSD Shell Baseline & `nsconmsg` Telemetry:**
```bash
df -akin | head -n 15                          # Disk + inode usage (use df -h on BLX Linux)
top -b -n 1 && ls -lah /var/core /var/crash    # CPU/RAM & core dumps
ntpq -npcrv && ps auxw | grep -iE 'ntpd|vmtoolsd'

# Live HA transitions, link flaps & entity UP/DOWN events:
nsconmsg -d event
# Live PE/kernel console warnings & memory/hardware faults:
nsconmsg -d consmsg
# Total error/drop/limit counters in current newnslog:
nsconmsg -K /var/nslog/newnslog -s totaled -d statns | grep -iE 'err|drop|fail|limit'
# Exact probe reason why backend IP 10.20.1.10 went DOWN:
nsconmsg -K /var/nslog/newnslog -s ConLb=10.20.1.10 -d oldconmsg
```

</details>

<details>
<summary><strong>2. SSL / TLS Packet Capture Golden Rule (<code>nstrace</code> + <code>SSLKEYLOG</code>)</strong></summary>

```text
# 1. NetScaler CLI — Enable SSL master-key logging & start filtered trace:
set ns param -sslkey ALL
start nstrace -size 0 -mode SSLKEYLOG -filter "CONNECTION.IP.EQ(192.168.1.100)"
# (Reproduce the issue, then run: stop nstrace)
```
```bash
# 2. FreeBSD Shell — Copy key log alongside the trace:
cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log

# 3. Analysis Server — Embed keys in 1 command (opens pre-decrypted in Wireshark):
pcap-inject sslkeys.log nstrace1.cap
```
- **`SSL Alert - Handshake Failure`**: TLS version or cipher suite mismatch between client ↔ VIP or SNIP ↔ backend.
- **`Certificate verify failed` / `Unknown CA`**: Missing intermediate (`link ssl certKey`), wrong CN/SAN, or expired cert.
- **`SSL_ERROR_RX_MALFORMED_HELLO`**: Plaintext HTTP hitting an SSL port or protocol mismatch.

</details>

<details>
<summary><strong>3. Citrix Gateway / ICA Proxy Hop-by-Hop Packet Flow & GSLB Checks</strong></summary>

Follow the session in order to isolate the exact failing hop:
1. **DNS Resolution:** `dns && udp.port == 53`
2. **Client → Gateway TCP/TLS:** `tcp.port == 443 || tls`
3. **Auth (LDAP / Kerberos / SAML):** `cat /tmp/aaad.debug` *(live!)* | `ldap || tcp.port == 389 || tcp.port == 636 || kerberos`
4. **SSO to StoreFront:** `http contains "SAML" || http`
5. **Resource Enumeration (StoreFront ↔ DDC XML):** `xml || (http && ip.addr == <DDC_IP>)`
6. **ICA File Launch:** `http contains ".ica" || http.request.uri contains "launch"`
7. **HDX / EDT Session (SNIP → VDA):** `tcp.port == 1494` (ICA) • `tcp.port == 2598` (CGP) • `udp.port == 443` (EDT/DTLS)

**GSLB Quick Checks:**
- **Ports:** DNS (`UDP/TCP 53`), MEP (`TCP 3011` plaintext / `TCP 3009` SSL), Monitors (`TCP 80/443`).
- **CLI:** `show gslb site` *(verify MEP `UP`)* | `show gslb service` | `show gslb monitor` | `show gslb vserver`

**Secure Access Client Log Paths:**
- **Windows:** `%ProgramData%\Citrix\Secure Access Client\Logs`
- **macOS:** `/Library/Logs/Citrix/Secure Access Client/`
- **Linux:** `/var/log/citrix/secure-access-client/`

</details>

<details>
<summary><strong>4. Platform-Specific Live Checks (MPX, BLX, SDX, Console, Agent)</strong></summary>

| Platform | Live Shell Commands |
| :--- | :--- |
| **MPX Hardware** | `ipmitool sensor list` • `ipmitool sel elist \| tail -n 20` • `smartctl -a /dev/ada0` |
| **BLX (Linux)** | `systemctl status blx` • `cat /etc/blx/blx.conf` • `cat /root/.blx/blx-mode` • `tail -n 50 /var/log/blx-boot.log` |
| **SDX (Dom0)** | `cat /proc/mdstat` (RAID) • `xl list` (VPXs) • `xl dmesg \| grep -iE 'err\|panic\|mce'` • `df -alT` |
| **Console (ADM)** | `ps auxw \| grep -iE 'mas_\|postgres\|redis\|nstelemetry'` • `tail -n 30 /var/mps/log/mps_inventory.log /var/mps/log/nstelemetry.log` |
| **Console Agent** | `tail -n 40 /var/mps/log/mps_cloudagent.log` • `tail -n 30 /var/sdc/log/sdc.log` • `cat /etc/ntp.conf /etc/resolv.conf` |

</details>

---

## 📁 Repository Layout & AI Prompt Architecture

| Path | Role |
| :--- | :--- |
| **`ns_toolkit/`** | The `v3.1-modular` FreeBSD Bash toolkit: `bashrc_loader.sh`, `load_toolkit.sh`, `00_core.sh`, `10_adc_tools.sh`, **`15_config_audit.sh`** *(new)*, `20_mps_tools.sh`, `30_triage_engine.sh`, `90_help.sh`, `ns_dryrun_test.sh` (**130-check verification harness**), and `ns_toolkit/README.md`. |
| **`BundleDropPrompt.md`** | Self-adapting offline handoff prompt for AI assistants (`v3.1`): keeps diagnosis hypothesis-driven (tools optional, never pigeonholed), pairs every toolkit shortcut with raw native FreeBSD commands, handles both cold starts and attached `nsdeep` dossiers, and enforces customer-safe phrasing. |
| **`NetscalerNewCasePrompt.md`** | Primary AI mentor prompt for case kickoff, live calls, and customer updates—enforcing evidence-backed "Probable Cause" analysis, plain-text corporate-safe customer drafts, and tight pacing. |
| **`sample_directory_structures/`** | Annotated sample directory trees for every NetScaler appliance & backup type: `adc_vpx.txt`, `adc_mpx_and_vpx_on_sdx.txt`, `blx_linux.txt`, `sdx_svm_and_dom0.txt`, `console_adm.txt`, `console_agent.txt`, **`netscaler_backup_basic.txt`**, **`netscaler_backup_full.txt`**, and `triage_output_layout.txt`. |
| **`LoginApps.bat`** | Optional Windows helper script for launching daily support tools. |

### Verification Status
Every release is validated with `nscheck` and the automated 10-phase harness before push:
```bash
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
# Expected: DRY-RUN SUMMARY: PASS=130 | FAIL=0 | SKIP=0
```

---

<div align="center">
  <em>Crafted &amp; Maintained by <strong>Brahma Datt</strong> — Built for NetScaler Frontline &amp; Escalation Engineers.</em>
</div>
