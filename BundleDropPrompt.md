# Offline NetScaler Analysis Handoff (FreeBSD Server | Toolkit v3.1 Reference)

The customer's offline files (support bundle, backup, or `ns.conf`) are extracted on my FreeBSD analysis server. Let's analyze this offline evidence to identify the underlying issue and resolution.

## Working Rules
1. **Use Attached Evidence First:** If I attached or pasted `nsdeep` dossier files (`00_`–`05_`) or log snippets, extract every relevant clue from them first. Never ask me to re-run broad checks already covered in attached files. If nothing is attached yet, start straight from the case symptoms.
2. **Solve the Issue First — Toolkit Is Optional:** Base every next step on the customer's symptoms and technical hypotheses, not on using my toolkit.
   - If a **raw FreeBSD command** (`nsconmsg`, `zgrep`, `awk`, `tshark`, `openssl`, etc.) is more targeted or surgical for the exact symptom, give me the raw command directly.
   - If a **toolkit command** fits cleanly, give me **exact directory/where to run it + the toolkit command** AND **always include the raw native FreeBSD command right alongside it** (so I can still run/tweak it if I don't have the toolkit loaded).
3. **Strictly Read-Only & FreeBSD-Safe:** Never suggest commands that unzip, modify, or overwrite files inside customer bundle directories (no `gunzip` in place, no `show -gz`). Always read `.gz` logs in RAM (`zgrep`, `zcat`) and keep commands FreeBSD-compatible (`sed -E`, no GNU `sed` `\+`, `mktemp /tmp/x.XXXXXX`).
4. **Customer-Safe Terminology:** Keep explanations and any suggested customer updates focused on *findings*, *observed behavior*, *contributing factors*, and *remediation steps* (avoid formal blame/RCA wording that cannot be used in customer-facing communications).
5. **Low-Clutter Pacing (Live Multitasking):** I am actively managing infra, case notes, and team updates. Stay concise and scannable: briefly state *what* we are checking and *why*, put **1–2 copy-paste commands** in `bash` code blocks, and wait for my output before moving on.

---

## MY ACTIVE TOOLKIT v3.1 CONTEXT (Where & What Each Tool Does)

**8-Way Auto-Detection (`_ns_ctx`):** Works from anywhere inside a bundle/backup OR from the case root `/upload/ftp/<CASE_NUM>/` (auto-detects single targets or shows a picker). Priority order:
**`SDX` → `ADM_AGENT` → `ADM` (Console) → `BLX` (Linux) → `BACKUP_FULL` → `BACKUP_BASIC` → `ADC` (VPX / VPX-on-SDX / MPX) → `NSCONF` (standalone `ns.conf`)**.
- Automatically links SDX `Management_Service_*` + `bug-report-*` (standalone `bug-report-*` stays isolated from numeric case roots) and Console `.mps` + `.provisioning` + `.stylebooks`.
- Automatically skips `Old/` / `archive/` folders at case root.

**Unified WinSCP Output (`<CASE_NUM>_triage/`):** All saved reports are ANSI-stripped and prefixed `<CASE>_<Node>_`:
- `00_cross_bundle_match.txt` *(case root)* — Clock/TZ table, ADC vs Console build check, firmware jumps, API poller summary & 2-way `nitro.log` ↔ MPS correlation
- `01_nstriage_report.txt` — Phase 1 silent-killer audit + Executive Scorecard (incl. `[TELEMETRY]`, NTP clock-war & `nsaudit` flags)
- `02_show_triage.txt` — Context-aware server `show` suite *(skipped on Backups/`NSCONF`)*
- `03_system_inventory.txt` — Exact line-numbered TOC + all overview/inventory tools (incl. `nsaudit`)
- `04_recent_logs.txt` — Exact line-numbered TOC + chronological Smart-Dedup Scorecard & timeline (+ optional `-t` slice) *(skipped on Backups/`NSCONF`)*
- `05_config_diff.txt` — ADC/BLX Saved vs Running + `ns.conf.0`/`ns.conf.NS*`; Full Backup save/upgrade history
- `06_session_rec.txt` — Clean plain-text manual session transcript created when I run `rec`

### 1. Triage, Dossier & Navigation *(Run from Case Root or Inside Any Bundle)*
- `cs <case>` / `nsctx [-r]` / `nsroot` — Jump to `/upload/ftp/<case>` | Show/reset active target & output path | Jump to bundle root.
- `nsdeep [-q] [-a] [-t "<ts>"]` — One-command WinSCP dossier (`01`–`05`). Inside a bundle runs immediately; at case root opens a picker and auto-runs `nsmatch -s`. `-q` = fast live-call mode, `-a` = all targets, `-t 'Dec 24 12:0[0-5]'` = cross-log incident slice.
- `nstriage [-q | -f]` — Phase 1 silent-killer audit → `01_nstriage_report.txt` (`-q` skips Phase 2 `show`; `-f` runs fast `nsshow -f`). Checks disk/inodes (excludes FreeBSD RAM disk `/` on ADC, keeps `/` on BLX), nested MPX cores + `UNO_*.txt` crash signature + `core_not_uploaded.out`, crash-anchored log sweep, ARP/MAC, NTP clock-steps + `vmtoolsd`, RAM sizing (FreeBSD + Linux `KiB`/`MiB`/`GiB`), accurate MPX/SDX IPMI & SMART (`RAW > 0`), `.laslicinfo` + `las_cert.pem` active expiry + legacy `.lic`, HA & `error_ns.conf`, unsaved config drift, bound vs unused expired SSL certs, `disable vserver`, DOWN entities, `bigfoot` `system_limits`, Dom0 RAID & `df-alT.out`, `[TELEMETRY]`, and `nsaudit` static checks. On Backups/`NSCONF`, runs static/offline audit cleanly.
- `nsshow [-f] [--noprompt]` — Runs context-aware server `show` suite (handles SDX CWD & Console rename guard; zero `-gz`; press `s` to skip slow checks) → `02_show_triage.txt`.
- `rec [status | stop]` — Records manual shell commands & clean output → `06_session_rec.txt` (auto-stops on 2h idle or leaving folder).

### 2. Static Config, Backups, ADC / BLX / MPX & SSL *(Run Inside Bundle/Backup, or Pass Path Where Noted)*
- `nsaudit [--upgrade | --bindings | --aaa | --backup] [-p <part>] [file_or_dir]` — Static `ns.conf` & Backup auditor (works on `ADC`, `BLX`, `BACKUP_FULL`, `BACKUP_BASIC`, or any standalone `ns.conf`). Checks classic policy / 14.1 upgrade blockers, legacy `.lic` 14.1-66.x+ blocker, dangling SSL/CS/LB bindings, `-SNICert` without default fallback cert, missing `nsconfig/ssl/` files, nFactor/SAML/LDAP/STA/LoginSchema XML issues, USIP without PBR, `STAYSECONDARY`/`STAYPRIMARY`, `ZebOS.conf`, `ntp.conf`, KEK keys & Full-Backup restore keys (`.F1.key`, `.F2.key`, `.skf`, `.nscfg_hostuid`).
- `sysinfo` — 8-way dashboard: Platform, Firmware, Serial, Host ID, HA State, Admin Partitions, Backup metadata, 3-Tier Clock/TZ (incl. Dom0 `curtime.out` & `ns.log` local-vs-GMT math) + NTP, Kernel, Uptime, CPU & RAM.
- `nsips [-p <part>] [<name_or_ip> | -v [q] | -s | -w <name_or_ip>]` — Quote-aware IPv4/IPv6/GSLB topology from `ns.conf` (optional `-p` partition). Traces CS → LB/VPN → Service/SG → Backends + generates valid `ip.addr` / `ipv6.addr` Wireshark filter (`-w` prints filter only; `-s` shows NSIP/SNIP/VLAN/NetProfiles/routes; `-v` lists VIPs).
- `nslist [-p <part>] [<name> | -v [q] | -s [q] | -g [q] | -d <name>]` — Quote-aware vServer (LB/CS/VPN/AAA/GSLB), Service & ServiceGroup tables, or full config + bindings + SSL + live `showcmds` status for `<name>`.
- `nsdiff [-q | -f | <fileOrDirA> <fileOrDirB>]` — Interactive 2-step config picker (`nsdiff`), 1-line unsaved drift check (`-q`, timestamp-aware + filters running-config implicit defaults), non-interactive full diff (`-f`, reveals unsaved param drift when `Saved < Changed`, plus `ns.conf.0` & `ns.conf.NS*` history), OR direct 2-bundle/2-file diff from case root (`nsdiff dirA/ dirB/`).
- `nscerts [<name> | -e | -b [name]]` — Quote-aware SSL audit (handles spaces in certKey names). Uses `showcmds.txt` on full bundles, OR automatically runs **offline `openssl`** on `BACKUP_FULL` `nsconfig/ssl/` (expiry, weak SHA-1, missing files, cert-to-private-key mismatch). `-e` = expired only + chains/bindings; `-b` = all chains & bindings.
- `nsha` — Parses `show ha node`, `show ha syncFailures`, fallback `show_ha.txt`/`newnslog`, and `var/nssynclog/sync_batch_status.log`.
- `nslic` — Live `show ns license*`, decodes `.laslicinfo` JSON, detects Online JWT vs Offline LAS blobs, checks active `las_cert.pem` expiry via `openssl`, flags legacy `.lic` files, and scans newest logs for expiry/grace warnings.
- `nssec` — 6-part security & threat hunt: whitelisted suspicious processes/reverse shells, LogonPoint/vpn/themes/htmlinjection webshells, cron/`rc.netscaler`/SSH persistence, local admins/weak TLS/SNIP mgmt, SSH/GUI logins + risky `CMD_EXECUTED`, and multi-file Gateway brute-force, Citrix Bleed & WAF/Bot counts.

### 3. Console (ADM), Agent, SDX & Multi-Bundle Correlation
- `nsmatch [IP | CVE] [-s]` *(Run from Case Root or Inside Any Bundle)* — Auto-detects pairing (ADC+Console/Agent, HA Pair, or Same-Node Snapshots + firmware jumps), aligns Clock/TZ, compares ADC actual vs Console polled build (`ns.csv`/`managed_device.csv`), summarizes ADC NITRO API pollers, and correlates newest `nitro.log*`/`admautoreg.log*`/`mastools*` ↔ MPS logs (`-s` saves `00_cross_bundle_match.txt`).
- `mpshealth` — Disk partitions, sorted Top 15 PostgreSQL table sizes (`disk_usage.txt`), collapsed idle Postgres + `mas_*` daemons, HA/system health, cores; on **SDX**, adds `xen.csv`, `xen_health_*.csv`, SVM & Dom0 IPMI/SEL, SR-IOV VFs, Dom0 `mdstat.out` (RAID), `df-alT.out`, `qat-all.txt`, `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS`.
- `mpsagent [q]` — Console Agent DNS/NTP/time-sync, Cloud tunnel & proxy (`407`/`502`/`503`)/mTLS blockers, `mps_cloudagent.log*`, self-healing/diag/upgrade, and `var/sdc/log/sdc.log*`.
- `mpstelem [q]` — Telemetry/CallHome verdict, token, log size, upload success vs proxy/TLS errors, `onprem_tlmy_diagnostics`, `lstream.log*`/`nsulfd.log*`; on **ADC/BLX**, inspects `.callhome.conf`, `callhome*.log*` & built-in agent `mastools_*.log*`.
- `mpsdb [q]` — PostgreSQL/PGXL/Redis audit (`DbCorruptionCheck.log`, dated `postgresql-*.log*`, `pgxl_node_client_handler*.log*`, `pg_ctl.log`, `redis_handler.py.log`).
- `mpslic [q]` — Quote-safe `las_license_*.csv` (with human-readable `token_exp` dates, no raw JWT blobs), `lmstat.out`, `cc_on_prem_las`, `*cloud_connect_diagnostics*`, `ProdlicSDK*.log*`.
- `mpsinv [q]` — Inventory/NITRO polling errors (`401`/`403`/TLS/timeout), `mps_event`/`mps_service`, AppFlow (`mps_afdecoder*`/`mps_afanalytics*`), and linked `.provisioning`/`.stylebooks` logs.
- `mpscve [CVE | IP]` — CVE logs (`cve_version_check.log*`, active + dated `cve_upgrade.log*`), `show --adm cve`, and stale-inventory verification against `ns.csv` & telemetry.
- `mpslg <pattern>` — Unified read-only `zgrep` across `var/mps/log`, `var/sdc/log`, `var/ulflog`, sibling logs, and SDX Dom0 `var/log`.

### 4. Raw Log Hunters, Telemetry & PCAP *(Run Inside Bundle)*
- `nslg [q]` / `nscfg [q]` / `nstime <ts>` — Step/search `ns.log*` | Step/search `ns.conf*` | Cross-log timestamp search (`ns.log*`, `messages*`, `notice.log*`, `nitro.log*`).
- `nswaf [q]` / `nsauth [q]` / `nsvpn [q]` / `nsnotice [q]` / `nshttp [q]` / `nsapi [q]` — Unfiltered extractors for AppFW/Bot, AAA/SAML/LDAP/EPA, SSLVPN/STA/ICA, monitor flaps (incl. `MONITOR_FAILURE`), HTTP 5xx (`httperror*.log*`), and NITRO API JSON errors.
- `nscrashes` / `nsboot` / `nsoffline` / `nsps [q]` / `nsroute [q]` — Cores + `UNO_*.txt` + `core_not_uploaded.out` | Reboots/panics/`blx-boot.log` | `offline_analysis/event_newnslog*` | Process table | Routing table.
- `allnewnslog [mode] [interval_sec]` — Loops all `var/nslog/newnslog*` folders with `nsconmsg -d <mode> [-T <sec>] -s disptime=1` (default: `event`).
- `ff <name>` / `ft <text>` / `json <file>` — Recursive filename search | Binary-safe text search | Colorized JSON viewer.
- `pcap-inject <keys> <in.pcap> [out.pcapng]` / `pcap-sni` / `pcap-http` / `pcap-conv` / `pcap-endp` / `pcapinfo` / `pcapmerge`.

---

**Based on this case's symptoms (and anything I attached), what is our #1 hypothesis and the single best next check to run (toolkit + raw FreeBSD command)?**
