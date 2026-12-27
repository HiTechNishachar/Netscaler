# `ns_toolkit/` — NetScaler Analysis Toolkit Handbook (`v3.3`)

![Version](https://img.shields.io/badge/version-3.3-0ea5e9?style=flat-square)
![Safety](https://img.shields.io/badge/customer%20files-100%25%20read--only-16a34a?style=flat-square)
![Tests](https://img.shields.io/badge/self--tests-142%2F142%20PASS-16a34a?style=flat-square)

**A plain-English guide to every command inside `ns_toolkit/`—what happens when you run it, when to use it, and how `nsdeep` brings them all together.**

> **Golden Rule (100% Read-Only):** This toolkit **never** extracts `.gz`/`.tgz` archives in place or edits customer files. Everything decompresses in RAM (`zgrep`/`zcat`), temporary files live in `/tmp`, and saved reports always land in one clean folder: `<CASE_NUM>_triage/`.

---

## ⏱️ Start Here: The 60-Second Survival Guide

If you are opening a case right now and don't want to read the whole page yet, you only need **4 commands**:

```bash
# 1. Jump into your case folder on the analysis server
cs 101988420

# 2. Generate the WinSCP-ready dossier (fast live-call mode)
nsdeep -q
#    - Inside a bundle? Runs immediately with zero prompts.
#    - At a case root?  Shows a numbered picker ('1', '1 3', or 'A' for ALL) + auto-correlates multiple bundles!
#    - Gateway bundle?  Automatically builds 07_gw_cvad_report.txt too!

# 3. (Optional) Running manual follow-up commands? Record everything cleanly to plain text:
cd <bundle_folder>
rec
#    ...run any commands you want (nsgw, nsips, nsdiff, nscerts, nslg, etc.)...
#    Type 'rec stop' or 'exit' when done -> saves clean 06_session_rec.txt

# 4. Download ONE folder over WinSCP:
#    /upload/ftp/101988420/101988420_triage/
```

*(Need help on any single command? Run `<cmd> -h`. Need the built-in guide? Run `nsusage`. On a live customer bridge? Run `lcsh`.)*

---

## 📖 How Every Command Works (Told as One Case Story)

Rather than memorizing a wall of command names, follow how one engineer investigates a single P1 ticket (**Case `101988420`**) from start to finish—and watch how every tool plays its part before **`nsdeep`** automates the whole thing at the end.

### Step 1: Getting Around & Recording Your Session (`00_core.sh`)
You log into the FreeBSD analysis server where the customer's extracted files live.
* **`cs <case_num>`** — Runs `cd /upload/ftp/<case_num>` so you don't type the full path.
* **`ll` / `lr` / `llr`** — Quick directory views (`ls -lah`, recursive `ls -lahR`, and an ASCII directory tree).
* **`nsctx` (`-r` to reset)** — Shows what the **Smart File Detector** sees right now: the active bundle/backup root, detected appliance type, auto-linked sibling folders (SDX Dom0 or Console `.provisioning`/`.stylebooks`), `ns.conf`/`showcmds.txt` paths, and where reports will save.
* **`nsroot`** — Deep inside `var/log/`? Jumps you straight back to the top of the active bundle.
* **`ff <name>`** / **`ft <text>`** / **`json <file>`** — Recursive filename finder / binary-safe recursive text search / colorized `jq` JSON viewer.
* **`rec` (`rec status` / `rec stop`)** — Records every command you run and saves a clean, color-stripped plain-text transcript to `<CASE>_triage/<Node>/<CASE>_<Node>_06_session_rec.txt`. Disables the 500-line pager while active and auto-stops after 2 hours idle or if you `cd` outside the bundle.
* **`alert`** — Chain after any long command (`...; alert`) for a terminal bell + `[DONE]`/`[FAIL]`.

---

### Step 2: Understanding the Appliance & Mapping Its Traffic (`10_adc_tools.sh`)
You enter the Primary ADC folder to learn *what box this is, what talks to what, and what changed*.
* **`sysinfo`** — Prints the appliance's ID card: hardware (`VPX`, `VPX-on-SDX`, `MPX`, `BLX`, `SDX`, `Console`, `Agent`, or `Backup`), firmware build, serial/Host ID, HA Primary/Secondary state, active **Admin Partitions**, exact clock/timezone (with 3-step fallback + NTP servers), uptime, CPUs, and RAM.
* **`nsips`** — Reads `ns.conf` (even with quoted spaces or IPv6!) and maps NSIP/SNIPs, VIPs, and Backend Servers + Ports.
  * `nsips <vip_or_ip>` traces `CS -> LB/VPN -> Service/SG -> Backends` and prints a copy-paste Wireshark filter.
  * `-w <vip_or_ip>` prints **only** the Wireshark filter; `-v [q]` lists VIPs; `-s` shows SNIPs/VLANs/NetProfiles/routes; `-p <part>` switches to an Admin Partition.
* **`nslist`** — Lists all Virtual Servers (`-v`), Services (`-s`), and ServiceGroups (`-g`) with member counts.
  * `nslist <name>` *(or `-d <name>`)* zooms into one object: definition, bindings/monitors/policies, SSL bindings, and live `showcmds.txt` status (`-p <part>` for Admin Partitions).
* **`nsdiff`** — Catches unsaved changes and "nothing changed" mysteries while filtering out noisy `ns_running_config.conf` defaults:
  * `nsdiff` opens an interactive 2-step config picker (Saved, Running, `ns.conf.0`, pre-upgrade `ns.conf.NS*`).
  * `nsdiff -q` gives a 1-line unsaved-drift check.
  * `nsdiff -f` outputs the full structural diff + unsaved parameter changes (if `Saved < Changed`) + `ns.conf.0`/`NS*` history (also works on Full Backups!).
  * `nsdiff <dirA/> <dirB/>` compares `ns.conf` directly across two different bundles.
* **`nscfg [pattern]`** — Steps through `nsconfig/ns.conf*` files one by one, or greps across all of them when given a pattern.

---

### Step 3: Checking SSL, Licensing, HA, GSLB & Upgrade Blockers (`10_adc_tools.sh`, `15_config_audit.sh`)
Next you check the repeat offenders that silently break production traffic.
* **`nscerts`** — Audits SSL certs, walks `link ssl certKey` chains (handling spaces in names), and shows which vServers use each expired cert. On a **Full Backup** (no `showcmds.txt`), it automatically runs **offline `openssl`** on `nsconfig/ssl/` to catch expired certs, weak SHA-1, missing files, and **cert-to-private-key mismatches**!
  * Flags: `-e` (expired only + bindings), `-b [q]` (all chains & bindings), or `<name>` (one cert).
* **`nslic`** — Pulls live `show ns license*` from `showcmds.txt`, decodes `.laslicinfo` JSON (CCID, OrgID, PEM, build), identifies Online JWT vs. Offline LAS blobs, checks `las_cert.pem` expiry via `openssl`, surfaces Full-Backup `las_key_pair/` & `xml/report.xml`, flags legacy `.lic` files, and scans logs for grace/expiry warnings.
* **`nsha`** — Pulls `show ha node` and `show ha syncFailures` (with `show_ha.txt`/`newnslog` fallback) plus `var/nssynclog/sync_batch_status.log`.
* **`nsgslb [filter]`** *(new in v3.3)* — Audits GSLB sites, vServers & services from `ns.conf` / `shell/gslb_running_config.conf` plus live `show gslb site` (MEP UP/DOWN) and `show gslb syncStatus` from `showcmds.txt`.
* **`nsaudit`** — Deep static audit of `ns.conf` & Backups (zero runtime logs needed):
  * `--upgrade` (classic policies, deprecated 14.1 cmds, legacy `.lic` 14.1-66.x+ blocker, weak TLS)
  * `--bindings` (unbound active SSL VIPs, `-SNICert` without default fallback cert, missing `nsconfig/ssl/` files, empty LBs, broken CS targets)
  * `--aaa` (nFactor flow, plaintext LDAP 389, SAML missing signing cert/`relaystateRule`, missing STA servers & `LoginSchema` XMLs)
  * `--backup` (USIP without PBR, `STAYSECONDARY`/`STAYPRIMARY`, `haMonitor OFF`, `ZebOS.conf`, `ntp.conf`, KEK keys & Full-Backup restore keys `.F1.key`/`.F2.key`/`.skf`)
  * `-p <part>` or `[path/to/ns.conf]` to audit a specific partition or standalone file.

---

### Step 4: Proving Gateway vs. CVAD Ownership (`18_gw_cvad.sh`)
When the ticket says *"Internal Citrix launches work, external Gateway launches fail!"*:
* **`nsgw` *(alias: `nscvad`)*** — Runs an 8-section boundary investigation:
  1. Gateway VIPs, Session Actions (`storefrontUrl`, `ssoDomain`, `SSO`, `ICAProxy`), StoreFront LB backends, SNIPs & `vpn nextHopServer` traps.
  2. Configured `-staServer` bindings + live `showcmds.txt` STA `UP`/`DOWN` status.
  3. Gateway/AAA/StoreFront/SAML certs (live OR offline `openssl` on Full Backups) + chains.
  4. nFactor, LDAP, SAML, `LoginSchema` XMLs & `ntpd.log*` clock steps.
  5. Launch logs split into **5 Stages**: Auth → StoreFront SSO/HTTP 401/403/5xx (incl. `httpaccess-vpn.log*`) → STA → ICA/VDA/EDT → Monitor Flaps (+ `vpndebug.log*`, `portaltheme.log`, Full-Backup `ns-sftrust.cert`, captured `aaad.debug`).
  6. Automated **Boundary Verdict** (NetScaler-Side vs. CVAD/Network indicators).
  7. Pre-filled live 14.1 CLI/shell checks, `nstrace -mode SSLKEYLOG -link ENABLED`, and SNIP Wireshark filters.
  8. Ready-to-paste internal CVAD handoff note.
  * Flags: `-s` saves `07_gw_cvad_report.txt`; `-p <part>` audits a partition; `[user_or_ip]` filters logs to one user/IP.

---

### Step 5: Master Health Audit, Security Sweep & Raw Logs (`10_adc_tools.sh`, `30_triage_engine.sh`)
* **`nstriage` (`-q` quick | `-f` fast `show` | no flags = full `show`)** — Runs the complete silent-killer sweep for the detected appliance type and prints an `[EXECUTIVE SCORECARD]` (disk/inodes, cores + `UNO` + `core_not_uploaded.out`, crash-hour sweep, ARP, NTP clock-war, RAM sizing, MPX SMART/IPMI, LAS, HA & `error_ns.conf`, config drift, SSL, live STA `DOWN`, live GSLB MEP `DOWN`, custom monitor `nsumond.log`, `signedexe.log`, DOWN entities, Dom0 RAID/disk, `[TELEMETRY]`, and `nsaudit` flags) → saves `01_nstriage_report.txt`.
* **`nsshow` (`-f` fast | `--noprompt`)** — Safely runs the analysis server's built-in `show` script with bundle-appropriate flags (auto-`cd`s for SDX, guards renamed Console folders, suppresses `SyntaxWarning`, blocks `-gz`/graphs, press `s` to skip slow checks) → saves `02_show_triage.txt`.
* **`nssec`** — 7-part threat hunt: whitelisted processes/reverse shells, LogonPoint/vpn/themes webshells, cron/`rc.netscaler`/SSH persistence, local admins/weak TLS, SSH/GUI logins + risky `CMD_EXECUTED`, Gateway brute-force/Citrix Bleed/WAF counts, and *(new in v3.3)* `bash.log*`/`sh.log*` root shell audit, `signedexe.log` integrity alerts & `httpaccess.log*` probes.
* **Raw Unfiltered Log & System Hunters** *(always return 100% raw lines; auto-page if >500 lines)*:
  * `nsnotice [q]` — Monitor `UP`/`DOWN` flaps (`notice.log*`) + custom Perl monitor `var/nslog/nsumond/nsumond.log`.
  * `nshttp [q]` — HTTP 5xx from `httperror.log*` & `httperror-vpn.log*`.
  * `nsauth [q]` — AAA, SAML, LDAP, LOGIN & EPA lines from `ns.log*`.
  * `nsvpn [q]` — SSLVPN, STA, ICA & `VPN_` lines from `ns.log*`, `nsvpn.log*` & `vpndebug.log*`.
  * `nswaf [q]` — `APPFW_*` & `BOT_*` blocks from `ns.log*`.
  * `nsapi [q]` — NITRO API logins & JSON errors from `nitro.log*`.
  * `nslg [q]` — Step through `var/log/ns.log*` newest-first or `zgrep` all.
  * `nstime '<pattern>'` — Search `ns.log*`, `messages*`, `notice.log*`, and `nitro.log*` simultaneously.
  * `nscrashes` / `nsboot` / `nsps [q]` / `nsroute [q]` / `nsoffline` — Cores + `UNO` / Reboots & panics / Process table / Routing table / `offline_analysis/event_newnslog*`.
  * `allnewnslog [mode] [interval]` — Runs `nsconmsg -d <mode> [-T <sec>] -s disptime=1` across every `var/nslog/newnslog*` folder (default: `event`).

---

### Step 6: Console (ADM), Agent, SDX & Multi-Bundle Correlation (`20_mps_tools.sh`)
* **`nsmatch [IP | CVE] [-s]`** — Compares **all** bundles in the case folder: detects pairing (ADC+Console/Agent, HA Pair, or Same-Node Snapshots + firmware jumps), aligns Clocks/Timezones, proves stale inventory (ADC actual build vs. Console `ns.csv`), summarizes ADC NITRO API pollers, and correlates newest `nitro.log*`/`admautoreg.log*` ↔ Console/Agent logs (`-s` saves `00_cross_bundle_match.txt`).
* **`mpshealth`** — Partitions, sorted Top 15 largest PostgreSQL tables (`disk_usage.txt`), collapsed idle Postgres + `mas_*` daemons, HA, cores; on **SDX**, adds SVM `xen.csv`/`xen_health`/`IPMI`/SR-IOV VFs + Dom0 `df-alT.out`/`mdstat.out` RAID/`qat-all.txt`/`xensource`/`SMlog`/`OVS`.
* **`mpsdb [q]`** — PostgreSQL/PGXL/Redis audit (`DbCorruptionCheck.log`, dated `postgresql-*.log*`, `pgxl_node_client_handler*.log*`, `pg_ctl.log`).
* **`mpstelem [q]`** — Telemetry/CallHome verdict, token, log size, upload success vs. proxy/TLS errors, `lstream.log*`/`nsulfd.log*`; on **ADC/BLX**, checks `.callhome.conf`, `callhome*.log*`, `admparam.conf`, `admautoreg.state`, `admautoreg.log*`, and `var/mastools/logs/`.
* **`mpslic [q]`** — Quote-safe `las_license_*.csv` (human `token_exp` dates, no raw JWT blobs), `lmstat.out`, `cc_on_prem_las`, `*cloud_connect_diagnostics*`, `ProdlicSDK*.log*`.
* **`mpsinv [q]`** — NITRO/Inventory `401`/`403`/timeout errors, AppFlow drops & linked `.provisioning`/`.stylebooks` logs.
* **`mpscve [CVE | IP]`** — CVE logs (`cve_version_check.log*`, active + dated `cve_upgrade.log*`), `show --adm cve`, and stale-inventory verification against `ns.csv`.
* **`mpsagent [q]`** — Console Agent DNS/NTP, Cloud tunnel & `407`/`502`/`503` proxy/mTLS blockers, `mps_cloudagent.log*`, self-healing/upgrade & `sdc.log*`.
* **`mpslg <pattern>`** — Unified read-only `zgrep` across all MPS, SDC, ULFD, sibling, and SDX Dom0 logs.

---

### Step 7: Decrypting & Triaging Packet Captures (`10_adc_tools.sh`)
* **`pcap-inject <keys> <in.pcap> [out.pcapng]`** — Embeds TLS master secrets directly into a `.pcapng` via `editcap` so it opens pre-decrypted in Wireshark.
* **`pcap-sni <file>`** / **`pcap-http <file>`** / **`pcap-conv <file>`** / **`pcap-endp <file>`** — CLI `tshark` extractors for TLS SNI (CSV), HTTP requests (CSV), TCP conversations, and IP endpoints (`pcapinfo`, `pcapmerge`, `pcap-ssl` aliases included).

---

### 🏆 The Finale: Putting It All Together with `nsdeep` (`30_triage_engine.sh`)

You don't need to run Steps 2–6 by hand on every case—**`nsdeep` runs the right sequence automatically** and saves everything into **one WinSCP-ready folder** at `<CASE_NUM>_triage/`:

| Command | What It Does |
| :--- | :--- |
| **`nsdeep -q`** | **Live-call / fast mode:** Runs `nstriage`, fast `nsshow -f`, builds `03_system_inventory.txt` (with exact line-numbered TOC), builds `04_recent_logs.txt` (smart-deduplicated Event Scorecards + timelines from active + `.0` logs), builds `05_config_diff.txt`, and auto-builds `07_gw_cvad_report.txt` on Gateway bundles. |
| **`nsdeep`** | **Full deep mode:** Same structure, upgraded to full `nsshow` + 5 rotated logs + 50k raw dedup ceiling. *(Safely overwrites an earlier `nsdeep -q` in place while keeping your `06_session_rec.txt` untouched!)* |
| **`nsdeep -a -q`** | **Case-root batch mode:** Skips the picker, runs on **every** extracted bundle/backup/ns.conf (ignoring `Old/`), and auto-runs `nsmatch -s` to generate `00_cross_bundle_match.txt`. |
| **`nsdeep -q -t 'Dec 24 12:0[0-5]'`** | Appends a targeted cross-log incident time slice into `04_recent_logs.txt`. |

#### WinSCP Output Layout & Exact Reading Order
```text
/upload/ftp/101988420/101988420_triage/
├── 101988420_00_cross_bundle_match.txt      # 1. Start here on multi-node cases (clocks, builds, firmware jumps)
├── P-10.10.1.10-24Dec2026_12_00/
│   ├── ..._01_nstriage_report.txt           # 2. Jump to [EXECUTIVE SCORECARD] at bottom
│   ├── ..._02_show_triage.txt               # 6. Full server 'show' outputs (skipped on Backups/ns.conf)
│   ├── ..._03_system_inventory.txt          # 4. Line-numbered TOC -> sysinfo, nsaudit, nsgw, nsgslb, nsips, nscerts, nslic, nssec...
│   ├── ..._04_recent_logs.txt               # 5. Line-numbered TOC -> Smart-Dedup Event Scorecards & timelines (skipped on Backups/ns.conf)
│   ├── ..._05_config_diff.txt               # 7. Saved vs Running + ns.conf.0 / NS* upgrade history
│   ├── ..._06_session_rec.txt               # Manual 'rec' transcript (preserved across nsdeep re-runs)
│   └── ..._07_gw_cvad_report.txt            # 3. (Auto on Gateway bundles) Gateway <-> CVAD verdict & CVAD handoff note
```

---

## 🔍 What the Smart File Detector Recognizes Automatically

You never have to tell the toolkit what the customer uploaded—it checks in this exact order so nested folders never confuse it:

| Order | What It Recognizes | How It Recognizes It | `nsdeep` Files Created |
| :---: | :--- | :--- | :--- |
| **1** | **SDX** (`SDX`) | `SDX/Management_Service_*`, `initsvm.log`, `xen.csv`, `etc/sdx-inventory`, or isolated `bug-report-*` | `01`, `02`, `03`, `04` |
| **2** | **Console Agent** (`ADM_AGENT`) | `mpsconfig/.lmp/agent`, `mps_cloudagent.log*`, `agent_self_healing.log*`, `register_agent_cloud*` | `01`, `02`, `03`, `04` |
| **3** | **Console / ADM** (`ADM`) | `adm_db_schema_dump.sql`, `admsysinfo_console.log*`, or `var/mps/mpsdb/*.csv` *(auto-links `.provisioning` & `.stylebooks`)* | `01`, `02`, `03`, `04` |
| **4** | **BLX Linux** (`BLX`) | `etc/blx/blx.conf`, `root/.blx/blx-mode`, or `var/log/blx-boot.log` | `01`, `02`, `03`, `04`, `05` *(+ `07` if Gateway)* |
| **5** | **Full Backup** (`BACKUP_FULL`) | `nsbackup.txt` + `nsconfig/ns.conf` + (`nsconfig/ssl/` or `nsconfig/license/` or backup level `2`/`3`) | `01`, `03`, `05` *(+ `07` if Gateway)* |
| **6** | **Basic Backup** (`BACKUP_BASIC`) | `nsbackup.txt` + `nsconfig/ns.conf` (without `ssl/` or `license/`) | `01`, `03` *(+ `07` if Gateway)* |
| **7** | **ADC** (`ADC`) | `nsconfig/ns.conf` or `var/nslog/` *(auto-labels `VPX`, `VPX-on-SDX`, or `MPX` in `sysinfo`)* | `01`, `02`, `03`, `04`, `05` *(+ `07` if Gateway)* |
| **8** | **Standalone `ns.conf`** (`NSCONF`) | Standalone `ns.conf` / `*.conf` with `#NS`/`#BLX` headers or NetScaler commands | `01`, `03` *(+ `07` if Gateway)* |

---

## 🛠️ 10 Copy-Paste Real-World Recipes

```bash
# 1. Gateway <-> CVAD ("works internally, fails externally"):
nsgw -s && nscvad <username_or_ip>

# 2. P1 Crash, Reboot or HA Failover (across HA pair + 5-min window):
nsdeep -a -q -t 'Dec 24 12:0[0-5]'
nscrashes && nsboot && nsha && allnewnslog event

# 3. "Nothing Changed" / Post-Upgrade Breakage:
nsmatch && nsdiff collector_P_old/ collector_P_new/
nsdiff -q && nsdiff -f && nsaudit --upgrade

# 4. VIP / Backend 503 & SSL Cert Issues:
nsips "Prod Portal" && nslist -d "Prod Portal" && nsnotice "Prod Portal"
nscerts -e && nsaudit --bindings

# 5. GSLB Site / MEP Down:
nsgslb && nstriage -q

# 6. Console Stale CVE / Postgres Bloat / Agent Offline:
nsmatch -s
mpshealth && mpsdb && mpsinv <adc_ip> && mpscve <CVE_or_IP>
mpsagent <adc_ip> && mpstelem

# 7. SDX Hardware, RAID & XenServer Dom0:
sysinfo && mpshealth && nstriage -q

# 8. Backup-Only (Full / Basic Backup) or Standalone ns.conf:
nsdeep -q && nsaudit && nscerts && nslic && nsdiff -f

# 9. Security Threat Hunt (webshells, bash.log, signedexe, Citrix Bleed):
nssec

# 10. Encrypted Packet Capture Triage:
nsips -w <vip> && pcap-inject sslkeys.log nstrace1.cap && pcap-http nstrace1.pcapng
```

---

## 🧩 Which `.sh` File Holds What?

`load_toolkit.sh` automatically loads every `[0-9][0-9]_*.sh` file in order:

| File | What's Inside |
| :--- | :--- |
| **`bashrc_loader.sh`** | Personal `~/.bashrc` setup (FreeBSD colors, 50k history, safe `scp`/WinSCP guard, calls `load_toolkit.sh`). |
| **`load_toolkit.sh`** | Shareable loader + `nsreload`, `nscheck`, `nsupdate` + rotating banner. |
| **`00_core.sh`** | Smart File Detector, WinSCP output router, smart log deduplicator, 500-line pager + `cs`, `ff`, `ft`, `json`, `alert`, `nsctx`, `nsroot`, `rec`. |
| **`10_adc_tools.sh`** | `sysinfo`, `nsips`, `nslist`, `nsha`, `nsgslb`, `nslic`, `nsdiff`, `nscerts`, `nssec`, all raw log hunters, `allnewnslog`, and `pcap-*`. |
| **`15_config_audit.sh`** | `nsaudit` (static `ns.conf` & Backup upgrade/binding/AAA/backup auditor). |
| **`18_gw_cvad.sh`** | `nsgw` / `nscvad` (Gateway ↔ CVAD Boundary Investigator). |
| **`20_mps_tools.sh`** | `mpshealth`, `mpsagent`, `mpstelem`, `mpsdb`, `mpslic`, `mpsinv`, `mpscve`, `mpslg`, `nsmatch`. |
| **`30_triage_engine.sh`** | `nsshow`, `nstriage`, `nsdeep`. |
| **`90_help.sh`** | `nsusage [topic]` (offline toolkit guide) & `lcsh` (verified NetScaler 14.1 **Live On-Box** cheat sheet). |
| **`ns_dryrun_test.sh`** | Automated 12-phase, 142-check self-test suite. |

---

## 🚀 Install, Self-Update (`nsupdate`), Sharing & Self-Tests

```bash
# Owner one-time install:
mkdir -p ~/.ns_toolkit
cp bashrc_loader.sh ~/.bashrc
cp load_toolkit.sh [0-9][0-9]_*.sh ns_dryrun_test.sh ~/.ns_toolkit/
chmod 711 ~ && chmod -R a+rX ~/.ns_toolkit && source ~/.bashrc && nscheck

# Self-update from GitHub anytime (validates syntax/LF/mktemp BEFORE replacing):
nsupdate                   # or: nsupdate --with-bashrc

# Colleague sharing (1 line in their ~/.bashrc — zero files copied):
source /home/<owner_username>/.ns_toolkit/load_toolkit.sh

# Run full 142-check verification suite:
nscheck
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
# Expected: DRY-RUN SUMMARY: PASS=142 | FAIL=0 | SKIP=0
```

### Contributor Rules (FreeBSD Safety)
1. **Unix LF line endings only** (zero Windows `\r`).
2. **FreeBSD `mktemp`:** `XXXXXX` must always be at the very end (`mktemp "/tmp/ns_foo.XXXXXX"`).
3. **Portable `sed`/`awk`:** Use `sed -E` (no GNU `\+`), avoid `{m,n}` in `awk`, and prefix heavy pipelines with `LC_ALL=C`.
4. **Never modify customer bundles:** Read `.gz` in RAM and write temp files only to `/tmp`.
5. **Clean up inner helpers & signals:** `unset -f` local helper functions and stop spinners on `Ctrl+C`.
6. **Module naming:** Name new modules `[0-9][0-9]_<name>.sh` so `load_toolkit.sh`, `nscheck`, and `nsupdate` auto-discover them.
