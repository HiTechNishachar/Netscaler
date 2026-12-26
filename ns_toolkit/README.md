# `ns_toolkit/` — Modular NetScaler Analysis Toolkit (`v3.3`)

![Version](https://img.shields.io/badge/version-3.3--modular-0ea5e9?style=flat-square)
![Platform](https://img.shields.io/badge/platform-FreeBSD%20%7C%20Linux-475569?style=flat-square)
![Safety](https://img.shields.io/badge/customer%20data-100%25%20read--only-16a34a?style=flat-square)
![Tests](https://img.shields.io/badge/regression%20suite-142%2F142%20PASS-16a34a?style=flat-square)

A strictly **read-only**, modular Bash forensics and triage toolkit built for FreeBSD NetScaler analysis servers (and Linux/WSL hosts). Drop into any case folder, run one command, and walk away with a clean, WinSCP-ready dossier—whether the customer uploaded a full multi-node techsupport case, an SDX bundle, a Console/Agent archive, a NetScaler Backup, or a single `ns.conf`.

> **Read-Only Guarantee:** Customer `.gz`/`.tgz` archives and bundle directories are **never** extracted in place or modified. All decompression happens in RAM, temporary files live in `/tmp` via FreeBSD-safe `mktemp`, and saved reports route cleanly into `<CASE_NUM>_triage/`.

---

## Quick Navigation

- [What's New in v3.3](#whats-new-in-v33)
- [New User Quick Start (5-Minute Survival Guide)](#new-user-quick-start-5-minute-survival-guide)
- [WinSCP Output Layout & Reading Order](#winscp-output-layout--reading-order)
- [Experienced Engineer Playbooks (10 Real-World Workflows)](#experienced-engineer-playbooks-10-real-world-workflows)
- [8-Way Auto-Detection Matrix](#8-way-auto-detection-matrix)
- [Module Architecture & Command Reference](#module-architecture--command-reference)
- [Installation, Sharing & Self-Update (`nsupdate`)](#installation-sharing--self-update-nsupdate)
- [Running the 142-Check Verification Suite](#running-the-142-check-verification-suite)
- [Contributor & FreeBSD Portability Rules](#contributor--freebsd-portability-rules)

---

## What's New in v3.3

- **Strict Live-Box vs. Offline-Bundle Separation (Audited Against Live NetScaler 14.1):** Every enhancement was verified against both a live NetScaler 14.1 (`14.1-73.49`) filesystem and real `show techsupport` / `backupfull.tgz` structures so offline bundle scripts never chase live-only paths (like `/var/nsinstall/` or `/tmp/*.debug`), while live-only diagnostics stay cleanly inside `lcsh` and `nsgw` Section 7.
- **New `nsgslb [filter]` Command (`10_adc_tools.sh`) + `nstriage`/`nsdeep` Integration:** Audits GSLB sites, vServers, and services from `ns.conf` and `shell/gslb_running_config.conf`, extracts live `show gslb site` MEP state and `show gslb syncStatus` from `showcmds.txt`, and flags GSLB remote site / MEP `DOWN` as `[CRITICAL]` in `nstriage` (and auto-includes `nsgslb` in `nsdeep` `03_system_inventory.txt`).
- **Deeper Real-Bundle Forensics (`nssec` v2.1, `nsnotice`, `nsvpn`, `nsgw`, `mpstelem`, `nslic`):**
  - `nssec` adds **Part 7**: audits `var/log/bash.log*` & `sh.log*` for high-risk shell commands, flags `var/nslog/signedexe.log` integrity alerts (also `[CRITICAL]` in `nstriage`), and surfaces suspicious `httpaccess.log*` probes.
  - `nsnotice` & `nstriage` now surface custom Perl user-monitor (`nssf.pl`, `nsldap.pl`, `nswi.pl`) errors from `var/nslog/nsumond/nsumond.log`.
  - `nsvpn` & `nsgw` now inspect `var/log/vpndebug.log*`, `httpaccess-vpn.log*`, `portaltheme.log` (RfWebUI theme failures), and Full-Backup `nsconfig/ssl/ns-sftrust.cert` expiry.
  - `mpstelem` (ADC/BLX) reads `nsconfig/admparam.conf`, `admautoreg.state`, `var/log/admautoreg.log*`, and built-in agent logs in both `var/log/` and `var/mastools/logs/`.
  - `nslic` surfaces Full-Backup `nsconfig/license/las_key_pair/` & `xml/report.xml` (tagged `[Full Backup]`).
- **Overhauled 7-Section NetScaler 14.1 Live Cheat Sheet (`lcsh` in `90_help.sh`):** Adds verified 14.1 live CLI validators (`check vpn vserver`, `show vpn icaConnection`/`icaDtlsConnection`, `show vpn sfconfig`, `show ns laslicense`, `check aaa kcdAccount`, `check system hwerror`), all 5 `/tmp/*.debug` named pipes (with `CTX223494` KCD note), built-in `/netscaler/` & `/var/mastools/` scripts, native **`drill`** DNS lookup (since `dig` is not installed on 14.1), Cloud VPX vs. MPX-only hardware separation (`MegaCli64`, Mellanox `mstlink`), and the **`CTX209146` FIPS safety warning** against deprecated `ns_hw_err.bash`.
- **Includes All v3.2 & v3.1 Foundations:** `18_gw_cvad.sh` (`nsgw` / `nscvad` + auto `07_gw_cvad_report.txt`), 8-way detection (`BACKUP_FULL`, `BACKUP_BASIC`, standalone `NSCONF`), `15_config_audit.sh` (`nsaudit`), offline `openssl` cert/key audit, quote-aware/IPv6/GSLB `nsips`/`nslist`, single-pass & 2-bundle `nsdiff`, accurate SMART/IPMI & Dom0 `df-alT.out` checks, quote-safe CSV + human `token_exp` dates, and Option D banner with 117 rotating quotes.

---

### Previous Highlights (v3.2)

- **New `18_gw_cvad.sh` (`nsgw` / `nscvad` — Gateway ↔ CVAD Boundary Investigator):** End-to-end auditor designed to settle "works internally, fails externally" ticket handoffs in one pass. Inspects Gateway vServers, Session Actions (`storefrontUrl`, `ssoDomain`, `SSO`, `ICAProxy`), StoreFront LB backends, `vpn nextHopServer` traps, live `showcmds.txt` STA `UP`/`DOWN` counts, Gateway/AAA/StoreFront/SAML certs (live OR offline `openssl` expiry/SHA-1/key-mismatch on Full Backups), nFactor/LDAP/SAML/`LoginSchema` XMLs & NTP skew, and 5-stage launch logs (Auth → StoreFront SSO/HTTP 401/403/5xx → STA → ICA/VDA/EDT → Backend Monitors). Outputs an automated Boundary Verdict, pre-filled `nstrace -link ENABLED` & SNIP Wireshark filters, and a ready-to-paste internal CVAD handoff note.
- **Auto-Generated `07_gw_cvad_report.txt` & STA `DOWN` Scorecard Alert:** Whenever a target contains `add vpn vserver`, `nsdeep` automatically includes `nsgw` inside `03_system_inventory.txt` and saves a standalone ANSI-clean `07_gw_cvad_report.txt` (non-Gateway bundles skip it automatically). `nstriage` also flags live STA `DOWN` entries as `[CRITICAL]` in the Executive Scorecard.
- **Includes All v3.1 Foundations:** 8-way detection (`BACKUP_FULL`, `BACKUP_BASIC`, standalone `NSCONF`), `15_config_audit.sh` (`nsaudit`), offline `openssl` cert/key audit, quote-aware/IPv6/GSLB `nsips`/`nslist`, single-pass & 2-bundle `nsdiff`, accurate SMART (`RAW > 0`)/IPMI & Dom0 `df-alT.out` checks, quote-safe CSV + human `token_exp` dates, real Console log names, `Old/` archive skip, Ctrl+C-safe spinners, and Option D banner with 117 rotating quotes.

---

## New User Quick Start (5-Minute Survival Guide)

If you are brand new to the toolkit, you only need **4 commands** to handle 90% of cases:

```bash
# 1. Jump into your case folder on the analysis server
cs 101999999

# 2. Generate the WinSCP-ready dossier (fast live-call mode)
nsdeep -q
#    - Inside a bundle? Runs immediately with zero prompts.
#    - At a case root?  Shows a numbered picker (pick '1', '1 3', or 'A' for ALL).
#    - Gateway bundle?  Auto-generates 07_gw_cvad_report.txt too!
#    - Need full deep logs + full 'show'? Run 'nsdeep' (without -q).

# 3. (Optional) Digging in manually? Record everything cleanly to plain text:
cd <bundle_folder>
rec
#    ...run any commands you want (nsgw, nsips, nsdiff, nscerts, nslg, etc.)...
#    Type 'rec stop' or 'exit' when done.

# 4. Download ONE folder over WinSCP:
#    /upload/ftp/101999999/101999999_triage/
```

> [!TIP]
> **Stuck on any command or flag?** Every command supports `-h` (e.g., `nsgw -h`, `nsdeep -h`, `nsaudit -h`, `nsips -h`), and `nsusage` opens the full interactive guide (`nsusage workflow`, `nsusage adc`, `nsusage mps`, `nsusage logs`, `nsusage pcap`). Need live CLI commands for a customer bridge? Run `lcsh`.

### First-Time Troubleshooting Cheat Sheet ("Which Command Should I Run?")

| I want to... | Run this |
| :--- | :--- |
| Get a complete case dossier to read locally in VS Code / Notepad++ | `nsdeep -q` (fast) or `nsdeep` (full) |
| Prove whether a Gateway/ICA issue is NetScaler vs. CVAD/StoreFront/VDA | `nsgw -s` (or `nscvad <user_or_ip>`) |
| Get a 5-second health check & Executive Scorecard right in the terminal | `nstriage -q` |
| See hardware, build, HA state, timezone & partitions | `sysinfo` |
| Trace a VIP to its backend servers and copy a Wireshark filter | `nsips <vip_name_or_ip>` |
| Check if the customer forgot to `save ns config` | `nsdiff -q` or `nsdiff` |
| Check expired SSL certs, chains, and which VIPs they affect | `nscerts` or `nscerts -e` |
| Audit a standalone `ns.conf` or Backup for upgrade/config issues | `nsaudit` |
| Compare ADC vs. Console/Agent clocks, builds & logs across a case | `nsmatch` |
| Audit GSLB sites, live MEP `DOWN` status & `syncStatus` | `nsgslb [filter]` |
| Check for webshells, `bash.log`, `signedexe`, brute-force & Citrix Bleed | `nssec` |
| Check where I am and which bundle is active | `nsctx` (or `nsroot` to jump back to bundle root) |

---

## WinSCP Output Layout & Reading Order

All outputs land in **one unified folder** at the numeric case root (`<CASE_NUM>_triage/`), with smart `<CASE>_<Node>_` filenames so files never collide when dragged into a local folder or attached to a ticket:

```text
/upload/ftp/101999999/101999999_triage/
├── 101999999_00_cross_bundle_match.txt                # Auto-created when 2+ targets run
├── P-10.10.1.10-24Dec2026_12_00/                      # Full ADC / MPX / BLX bundle
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_01_nstriage_report.txt
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_02_show_triage.txt
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_03_system_inventory.txt
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_04_recent_logs.txt
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_05_config_diff.txt
│   ├── 101999999_P-10.10.1.10-24Dec2026_12_00_06_session_rec.txt      # Created when you run 'rec'
│   └── 101999999_P-10.10.1.10-24Dec2026_12_00_07_gw_cvad_report.txt   # Auto-created on Gateway bundles (or via 'nsgw -s')
├── Console-10.10.1.40-24Dec2026/                      # Console / Agent / SDX (01, 02, 03, 04)
├── BackupFull-10.10.1.50-backupfull/                  # Full Backup (01, 03, 05, + 07 if Gateway)
├── BackupBasic-10.10.1.51-backupbasic/                # Basic Backup (01, 03, + 07 if Gateway)
└── Conf-10.10.1.52-customer_ns/                       # Standalone ns.conf (01, 03, + 07 if Gateway)
```

### Recommended Reading Order After Downloading `<CASE>_triage/`

| Priority | File | What to Look For |
| :---: | :--- | :--- |
| **1** | `*_00_cross_bundle_match.txt` | *(Multi-bundle cases)* Clock/TZ skew across nodes, firmware jump on before/after snapshots, ADC actual build vs. Console polled build, and API poller health. |
| **2** | `*_01_nstriage_report.txt` | Jump to **`[EXECUTIVE SCORECARD]`** at the bottom: disk/inode exhaustion, core dumps + `UNO` crash signature, NTP clock-war, SMART/IPMI hardware faults, LAS cert expiry, live STA `DOWN`, bound expired SSL certs, DOWN entities, and `nsaudit` blockers. |
| **3** | `*_07_gw_cvad_report.txt` | *(Gateway / CVAD cases)* Jump to **`[6. GATEWAY <-> CVAD BOUNDARY VERDICT]`** and **`[8. Ready-to-Paste Internal Handoff Note]`** for exact STA/cert/stage-by-stage log proof & pre-filled SNIP Wireshark filters. |
| **4** | `*_03_system_inventory.txt` | Use the **exact line-numbered Table of Contents** at the top to jump straight to `nsaudit`, `nsgw`, `nsips`, `nscerts`, `nslic`, `nssec`, `mpshealth`, `mpsdb`, or `mpscve`. |
| **5** | `*_04_recent_logs.txt` | Jump via TOC to deduplicated **Event Scorecards** (hit counts + chronological `first -> last` timestamps) and smart-capped timelines—plus your `-t` incident slice if used. |
| **6** | `*_02_show_triage.txt` & `*_05_config_diff.txt` | Deep server `show` outputs (CPU/Mem/NIC/entities) and real Saved-vs-Running or pre-upgrade (`ns.conf.0` / `ns.conf.NS*`) config changes. |

---

## Experienced Engineer Playbooks (10 Real-World Workflows)

### 1. Gateway ↔ CVAD Boundary Proof ("Works Internally, Fails Externally")
```bash
cs <case>
cd collector_P_<ip>_*
nsgw -s                             # Full 8-section Gateway/CVAD audit + saves 07_gw_cvad_report.txt
nscvad <username_or_ip>             # Filter Stage A-D logs (Auth -> SF SSO -> STA -> ICA/VDA) to one user
nsgw -p <partition> -s              # Audit Gateway vServers inside an Admin Partition
```

### 2. Live P1 Outage, Crash or Failover Investigation (`ADC` / `MPX` / `BLX`)
```bash
cs <case>
nsdeep -a -q -t 'Dec 24 12:0[0-5]'   # Fast dossier across HA pair + 5-min cross-log incident slice
cd collector_P_<ip>_*
nscrashes                           # Core files (incl. MPX var/core/1/), UNO_*.txt & core_not_uploaded.out
nsha                                # HA node state, syncFailures, newnslog HA events & nssynclog
nsboot                              # Reboots, kernel panics, savecore & BLX boot logs
allnewnslog event                   # HA/entity transitions across ALL var/nslog/newnslog* folders
allnewnslog consmsg                 # Console/kernel warnings across all newnslog* folders
```

### 3. "Nothing Changed" / Post-Upgrade Breakage & HA Config Drift
```bash
cs <case>
nsmatch                             # Spots firmware jumps (e.g., 73.49 -> 73.66) & clock alignment
nsdiff collector_P_old/ collector_P_new/

# Inside a single bundle:
nsdiff -q                           # 1-line check (filters ns_running_config implicit defaults)
nsdiff -f                           # Full structural + unsaved param diff + ns.conf.0 + ns.conf.NS*
nsdiff                              # Interactive 2-step picker across all saved/upgrade configs
nsaudit --upgrade                   # Classic policy blockers, deprecated commands & legacy .lic check
```

### 4. SSL/TLS Outage, Cert Chains & Admin Partitions
```bash
nscerts -e                          # Expired certs + full chain walk + exact vServers bound
nscerts 'Hospital'                  # Quote-aware lookup for certKey names containing spaces
nscerts -b                          # All link ssl certKey chains & SSL bindings
nsaudit --bindings                  # Flags unbound SSL VIPs & -SNICert VIPs missing a default fallback cert
nsips -p <partition_name> -v        # Inspect VIPs inside a specific Admin Partition
nsaudit -p <partition_name>         # Run full static config audit on a specific Admin Partition
```

### 5. Gateway, AAA, SAML, LDAP & nFactor Login Failures
```bash
nsgw <username_or_ip>               # Checks Gateway VIPs, STAs, certs, nFactor, NTP & Stage A-E logs together
nsaudit --aaa                       # Maps nFactor flow; flags plaintext LDAP 389, SAML gaps & missing LoginSchema XML
nsauth <username_or_ip>             # Raw AAA, SAML, LDAP, LOGIN & EPA events from ns.log*
nsvpn <username_or_ip>              # Raw SSLVPN, STA ticket & ICA events (excludes CMD_EXECUTED noise)
nshttp                              # Raw HTTP 5xx errors from httperror.log* & httperror-vpn.log*
nstime 'Dec 24 14:3[0-5]'           # Correlate ns.log*, messages*, notice.log* & nitro.log* simultaneously
```

### 6. NetScaler Console (ADM), Agent, Telemetry & Stale-CVE Audits
```bash
cs <case>
nsmatch -s                          # Proves stale inventory (ADC actual build vs. Console ns.csv build) + TZ skew
cd NetScaler_Console_*.mps
mpshealth                           # Partitions, top 15 largest Postgres tables, collapsed idle Postgres + mas_* daemons
mpsdb                               # Healthy table summary, real corruption hits, pgxl_node_client_handler & postgresql-*.log*
mpstelem                            # Token, last upload success, proxy/TLS 407 blockers, lstream.log* & onprem_tlmy_diagnostics
mpslic                              # Quote-safe las_license_*.csv (human token_exp dates, no raw JWT) + Cloud Connect diagnostics
mpsinv <adc_ip>                     # Inventory/NITRO 401/403 polling errors, AppFlow drops & .provisioning/.stylebooks logs
mpscve <CVE_ID_or_IP>               # CVE logs + ns.csv polled build + last successful inventory sync
```
*(For a **Console Agent** bundle, run `mpsagent <adc_ip>`; for an **ADC** with the built-in agent, run `mpstelem` to inspect `mastools_*.log*` & `callhome.log*`.)*

### 7. SDX Appliance (SVM + XenServer Dom0) Hardware & Virtualization Triage
```bash
sysinfo                             # SVM version, xen.csv reachability/BIOS, Dom0 sdx-inventory & SR-IOV VF counts
mpshealth                           # xen_health_*.csv, IPMI/SEL (both SVM & Dom0), Dom0 RAID (mdstat.out), QAT SSL & xensource/SMlog/OVS
nstriage -q                         # Flags Dom0 disk >=90%, degraded RAID, unreachable Xen & real IPMI faults
```

### 8. Backup-Only (`BACKUP_FULL` / `BACKUP_BASIC`) & Standalone `ns.conf` Cases
```bash
cs <case>
nsdeep -q                           # Auto-generates 01/03/(05)/(07) and cleanly skips 02_show & 04_logs
nsaudit                             # Full static audit (upgrade blockers, bindings, nFactor, ZebOS, restore keys)
nsgw                                # On Gateway backups: audits Gateway/STA/SAML + offline openssl Gateway cert/key mismatch!
nscerts                             # On BACKUP_FULL: runs offline openssl expiry, SHA-1 & cert/key mismatch check!
nslic                               # On BACKUP_FULL: decodes .laslicinfo, checks las_cert.pem expiry & legacy .lic
nsdiff -f                           # On BACKUP_FULL: diffs ns.conf.0 -> ns.conf and latest ns.conf.NS* -> ns.conf
```

### 9. Security Incident & Threat Hunt (`nssec` v2.1)
```bash
nssec                               # 6-section threat hunt: whitelisted processes, LogonPoint/vpn/themes webshells,
                                    # cron/rc.netscaler/SSH persistence, weak TLS, logins, Citrix Bleed & WAF/Bot counts
```

### 10. Packet Capture Triage & TLS Decryption (`pcap-*`)
```bash
nsips -w <vip_name_or_ip>           # Grab exact IPv4/IPv6 Wireshark filter from ns.conf
pcap-inject nstrace.sslkeys nstrace.cap decrypted.pcapng
pcap-sni nstrace.cap                # TLS ClientHello SNI & versions (CSV)
pcap-http decrypted.pcapng          # HTTP methods, Hosts & URIs (CSV)
pcap-conv nstrace.cap               # TCP conversation stats
pcap-endp nstrace.cap               # IP endpoint stats
```

---

## 8-Way Auto-Detection Matrix

`_ns_detect_type()` evaluates targets in strict priority order so nested or overlapping directory structures never misclassify:

| Priority | Detected Type | Fingerprint Markers | `nsdeep` Files Generated |
| :---: | :--- | :--- | :--- |
| **1** | `SDX` | `SDX/Management_Service_*`, `initsvm.log`, `xen.csv`, `etc/sdx-inventory`, `etc/xensource-inventory`, or isolated `bug-report-*` *(never hijacks numeric case roots)* | `01`, `02`, `03`, `04` |
| **2** | `ADM_AGENT` | `mpsconfig/.lmp/agent`, `mps_cloudagent.log*`, `agent_self_healing.log*`, `register_agent_cloud.py.log*`, or minimal `var/mps` without `mpsdb/*.csv` | `01`, `02`, `03`, `04` |
| **3** | `ADM` | `var/mps/adm_db_schema_dump.sql`, `admsysinfo_console.log*`, or `var/mps/mpsdb/*.csv` (auto-links `.provisioning` & `.stylebooks` siblings) | `01`, `02`, `03`, `04` |
| **4** | `BLX` | `etc/blx/blx.conf`, `root/.blx/blx-mode`, or `var/log/blx-boot.log` | `01`, `02`, `03`, `04`, `05` *(+ `07` if Gateway)* |
| **5** | `BACKUP_FULL` | `nsbackup.txt` + `nsconfig/ns.conf` + (`nsconfig/ssl/` or `nsconfig/license/` or backup level `2`/`3`) | `01`, `03`, `05` *(+ `07` if Gateway)* |
| **6** | `BACKUP_BASIC` | `nsbackup.txt` + `nsconfig/ns.conf` (without `ssl/` or `license/`) | `01`, `03` *(+ `07` if Gateway)* |
| **7** | `ADC` | `nsconfig/ns.conf` or `var/nslog/` (auto-distinguishes `VPX`, `VPX-on-SDX`, and `MPX` in `sysinfo`) | `01`, `02`, `03`, `04`, `05` *(+ `07` if Gateway)* |
| **8** | `NSCONF` | Standalone `ns.conf` / `*.conf` containing NetScaler `#NS`/`#BLX` build headers or `set ns config`/`add vserver` commands | `01`, `03` *(+ `07` if Gateway)* |

---

## Module Architecture & Command Reference

Files are auto-loaded in deterministic numerical order by `load_toolkit.sh` (`00` → `90`). Any new module matching `[0-9][0-9]_*.sh` is automatically picked up by `load_toolkit.sh`, `nscheck`, and `nsupdate`.

| File | Role | Public Commands |
| :--- | :--- | :--- |
| **`bashrc_loader.sh`** | Entry point (`~/.bashrc`) | Interactive shell guard (safe for `scp`/`sftp`/WinSCP), FreeBSD tuning (`BLOCKSIZE=K`, `CLICOLOR`, `md5sum`→`md5 -r`, 50k synced history, readline prefix search), sources `~/.ns_toolkit/load_toolkit.sh`. |
| **`load_toolkit.sh`** | Shareable loader & updater | `nsreload`, `nscheck`, `nsupdate` + Option D banner with 117 rotating quotes. |
| **`00_core.sh`** | Core engine & utilities | `cs`, `ff`, `ft`, `json`, `alert`, `nsctx`, `nsroot`, `rec` *(plus internal 8-way detection, WinSCP router, 3-tier TZ resolver, newest-first/dated log walkers, quote-aware CSV & epoch helpers, `_ns_smart_dedup`, `_ns_strip_ansi`, live spinner, `_nspage`)*. |
| **`10_adc_tools.sh`** | ADC / BLX / MPX & PCAP | `sysinfo`, `nsips`, `nslist`, `nsha`, **`nsgslb`**, `nslic`, `nsdiff`, `nscerts`, `nssec`, `allnewnslog`, `nsps`, `nscrashes`, `nsboot`, `nsnotice`, `nswaf`, `nsauth`, `nsvpn`, `nshttp`, `nsapi`, `nsoffline`, `nscfg`, `nslg`, `nsroute`, `nstime`, `pcap-inject`, `pcap-sni`, `pcap-http`, `pcap-conv`, `pcap-endp`. |
| **`15_config_audit.sh`** | Static `ns.conf` & Backup auditor | `nsaudit` (`--upgrade`, `--bindings`, `--aaa`, `--backup`, `--scorecard`, `-p <partition>`, or `[file]`). |
| **`18_gw_cvad.sh`** | **Gateway ↔ CVAD Boundary Investigator** | **`nsgw` / `nscvad`** (`-s`/`--save`, `-p <partition>`, `[user_vip_or_ip_filter]`). |
| **`20_mps_tools.sh`** | Console, Agent & SDX | `mpshealth`, `mpsagent`, `mpstelem`, `mpsdb`, `mpslic`, `mpsinv`, `mpscve`, `mpslg`, `nsmatch`. |
| **`30_triage_engine.sh`** | Master triage & dossier engine | `nsshow`, `nstriage`, `nsdeep`. |
| **`90_help.sh`** | Built-in documentation | `nsusage [topic]`, `lcsh`. |
| **`ns_dryrun_test.sh`** | 142-check regression harness | Automated 12-phase suite covering static hygiene, all 8 layouts, negative zero-false-positive hardware/DB/CSV gates, Backup/offline-SSL checks, Phase 11 Gateway ↔ CVAD boundary tests, and Phase 12 real-bundle `v3.3` forensics (`nsgslb`, `bash.log`/`signedexe`, `nsumond`, `vpndebug`, `portaltheme`, `mastools`, `lcsh`). |

<details>
<summary><strong>Click to expand: Full Command Flag Quick-Reference</strong></summary>

| Command | Common Flags & Usage |
| :--- | :--- |
| **`nsdeep`** | `nsdeep [-q] [-a] [-t "<timestamp>"]` — `-q` fast live-call mode, `-a` all bundles at case root, `-t` cross-log incident time slice |
| **`nstriage`** | `nstriage [-q \| -f]` — `-q` Phase 1 only (~5s), `-f` Phase 1 + fast `nsshow`, *(none)* Phase 1 + full `nsshow` |
| **`nsshow`** | `nsshow [-f \| --noprompt]` — Press `s` mid-check to skip slow checks; `NS_SHOW_TIMEOUT=<sec>` sets hard per-check timeout |
| **`nsgw` / `nscvad`** | `nsgw [-s] [-p <part>] [user_vip_or_ip]` — Gateway ↔ CVAD boundary report, pre-filled Wireshark filters & CVAD handoff note (`-s` saves `07_gw_cvad_report.txt`) |
| **`nsgslb`** | `nsgslb [filter]` — GSLB sites/vServers/services (`ns.conf` + `gslb_running_config.conf`) & live `showcmds.txt` MEP/`syncStatus` audit |
| **`nsaudit`** | `nsaudit [--upgrade \| --bindings \| --aaa \| --backup] [-p <part>] [file]` — Static `ns.conf`/Backup audit |
| **`nsips`** | `nsips [-p <part>] [<vip_or_ip> \| -v [q] \| -s \| -w <vip_or_ip>]` — Topology, backend trace & IPv4/IPv6 Wireshark filter |
| **`nslist`** | `nslist [-p <part>] [<name> \| -v [q] \| -s [q] \| -g [q] \| -d <name>]` — vServers, Services, ServiceGroups & detail view |
| **`nsdiff`** | `nsdiff [-q \| -f \| <fileOrDirA> <fileOrDirB>]` — Interactive picker, 1-line drift check, full diff, or direct 2-bundle diff |
| **`nscerts`** | `nscerts [<name> \| -e \| -b [name]]` — Live `showcmds`, offline `openssl` on Full Backups, or chain/binding list |
| **`nsmatch`** | `nsmatch [IP_or_CVE] [-s]` — Cross-bundle clock, build & two-way log correlator (`-s` saves `00_cross_bundle_match.txt`) |
| **`rec`** | `rec [status \| stop]` — Clean ANSI-stripped session transcript to `06_session_rec.txt` (auto-stops on 2h idle or `cd` out) |
| **`nsctx`** | `nsctx [-r]` — Show active bundle context, sibling links & output path (`-r` clears cache & re-detects) |
| **`nsupdate`** | `nsupdate [-b <branch>] [--with-bashrc]` — Self-update from GitHub with pre-install validation & retired-module pruning |

</details>

---

## Installation, Sharing & Self-Update (`nsupdate`)

### Owner One-Time Install (FreeBSD / Linux)
```bash
mkdir -p ~/.ns_toolkit
cp bashrc_loader.sh ~/.bashrc
cp load_toolkit.sh [0-9][0-9]_*.sh ns_dryrun_test.sh ~/.ns_toolkit/
chmod 711 ~ && chmod -R a+rX ~/.ns_toolkit
source ~/.bashrc
nscheck
```

### One-Command Self-Update from GitHub
```bash
nsupdate                   # Pulls latest main, validates all scripts, prunes retired modules, reloads & runs nscheck
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc from bashrc_loader.sh
nsupdate -b <branch>       # Pull from a specific GitHub branch
```

> [!IMPORTANT]
> `nsupdate` validates every downloaded script (`bash -n`, zero CRLF, zero broken `\`, FreeBSD `mktemp` safety) in `/tmp` **before** touching `~/.ns_toolkit/`. If validation fails, your working install is left completely untouched.

### Colleague Access (Shared Analysis Server)
Colleagues do **not** need to copy or maintain any files—they add one line to their own `~/.bashrc`:
```bash
source /home/<owner_username>/.ns_toolkit/load_toolkit.sh
```
They automatically get every update the moment the owner runs `nsupdate`.

---

## Running the 142-Check Verification Suite

Run this before pushing edits to GitHub (or right after running `nsupdate` on the FreeBSD host):

```bash
nscheck
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
```

**Expected result:**
```text
DRY-RUN SUMMARY: PASS=142 | FAIL=0 | SKIP=0
```

The harness covers **Phases 0–12**: static hygiene gates, friend-home loading, all 8 detection types, every ADC/BLX/SDX/Console/Agent command, case-root multi-bundle `nsdeep`/`nsmatch`, read-only `.gz` and zero-ANSI verification, Phase 9 adversarial regression tests, Phase 10 v3.1 production/Backup/`ns.conf` assertions, Phase 11 v3.2 Gateway ↔ CVAD (`nsgw`/`nscvad`) boundary assertions, and Phase 12 v3.3 real-bundle forensics (`nsgslb`, `bash.log`/`signedexe`, `nsumond`, `vpndebug`, `portaltheme`, `mastools`, `lcsh`).

---

## Contributor & FreeBSD Portability Rules

Every edit to `ns_toolkit/*.sh` **must** obey these rules (enforced automatically by `nscheck`, `nsupdate`, and Phase 0 of `ns_dryrun_test.sh`):

1. **Unix LF Line Endings Only:** Zero Windows CRLF (`\r`) bytes.
2. **FreeBSD `mktemp` Templates:** `XXXXXX` must **always** be at the very end (e.g., `mktemp "/tmp/ns_foo.XXXXXX"`, **never** `mktemp "/tmp/ns_foo_XXXXXX.tmp"`).
3. **BSD `sed` & Portable `awk`:** Never use GNU `sed` BRE `\+` (use `sed -E` or `tr -s`), never use `{m,n}` intervals in `awk`, and prefix heavy `sed`/`zgrep`/`awk` pipelines with `LC_ALL=C`.
4. **Zero Trailing-Whitespace Backslash Continuations:** Avoid fragile `\` continuations where trailing whitespace breaks FreeBSD Bash parsing.
5. **Strictly Read-Only on Customer Data:** Never extract `.gz`/`.tgz` or write temp files inside customer bundle directories. Always use `/tmp` via `mktemp` and remove temp files before returning.
6. **Zero Global Function Leaks & Clean Signals:** Clean up any inner helper function with `unset -f` before returning, and ensure spinners/temp files clean up on `INT` (`Ctrl+C`).
7. **Naming Rule for New Modules:** Name any new module `[0-9][0-9]_<name>.sh` (e.g., `15_config_audit.sh`, `18_gw_cvad.sh`) so `load_toolkit.sh`, `nscheck`, and `nsupdate` pick it up automatically.
