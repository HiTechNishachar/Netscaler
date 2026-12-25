# Offline Support Bundle Analysis Strategy (Toolkit v3.0 Modular)

The customer just uploaded the offline support bundle and it is extracted on my FreeBSD analysis server. Let's switch from live troubleshooting to analyzing these offline files locally.

As my mentor, please guide me through this investigation using these rules:

1. **Toolkit Command + Raw Native Fallback:** I have the **NetScaler Modular Analysis Toolkit v3.0** loaded on my FreeBSD analysis server (reference below). Whenever a toolkit command fits, give me the exact toolkit command and flags. **Always provide the raw native command (`nsconmsg`, `zgrep`, `awk`, `tshark`, etc.) right alongside it** so I learn the underlying mechanics and can tweak queries if needed.
2. **Strictly Read-Only Discipline:** Never suggest commands that unzip, modify, or overwrite files inside the customer's extracted bundle directory (e.g., no `gunzip` in place, no `show -gz`). Always read compressed logs in RAM (`zgrep`, `zcat`).
3. **Freedom to Go Beyond the Toolkit:** If we need a custom `nsconmsg`, `zgrep`, `awk`, or `tshark` one-liner that isn't covered by a toolkit function, generate the full FreeBSD-compatible native command for me.
4. **Click-to-Copy Code Blocks:** Put every command (both the toolkit command and the raw fallback) inside a `code block` for one-click copy.
5. **Pacing:** Briefly explain *what* we are checking and *why* (ELI5), give me just **1 or 2 commands** to run, and wait for me to paste the output before moving to the next step.

---

## MY ACTIVE TOOLKIT v3.0 REFERENCE

**Automatic 5-Way Detection (`_ns_ctx`):** Works from anywhere deep inside a bundle OR from the case root `/upload/ftp/<CASE_NUM>/`. Auto-detects in priority order: **`SDX` → `ADM_AGENT` → `ADM` (Console) → `BLX` (Linux) → `ADC` (VPX / VPX-on-SDX / MPX)**, and automatically links SDX `Management_Service_*` + `bug-report-*` and Console `.mps` + `.provisioning` + `.stylebooks`.

**Unified WinSCP Output Folder:** All reports save cleanly (ANSI-stripped, read-only) into `/upload/ftp/<CASE_NUM>/<CASE_NUM>_triage/<Role>-<IP>-<DateTime>/`:
* `00_cross_bundle_match.txt` — Cross-bundle Clock/TZ table, ADC actual vs Console polled build, and 2-way `nitro.log` ↔ MPS log correlation
* `01_nstriage_report.txt` — Phase 1 Silent-Killer Audit + Executive Scorecard (incl. `[TELEMETRY]` & NTP clock-war check)
* `02_show_triage.txt` — Context-aware server `show` suite output (zero `-gz`, zero `SyntaxWarning`)
* `03_system_inventory.txt` — Exact line-numbered TOC + all overview tools
* `04_recent_logs.txt` — Exact line-numbered TOC + Chronological Smart-Dedup Scorecard & timeline (+ optional `-t` time slice)
* `05_config_diff.txt` — (ADC/BLX) Structural + full Saved `ns.conf` vs Running config diff
* `06_session_rec.txt` — Clean plain-text manual session transcript created whenever I run `rec`

### 1. Master Triage, Dossier & Session Recording
* `nsdeep [-q] [-a] [-t "<pattern>"]` — One-command WinSCP dossier generator (`01_`–`05_`). Inside a bundle runs immediately; at case root opens a multi-select picker and auto-runs `nsmatch -s`. Use `-q` for fast live-call mode, `-a` for all bundles, `-t 'Dec 24 12:0[0-5]'` for a cross-log incident time slice.
* `nstriage [-q | -f]` — Phase 1 silent-killer audit + Executive Scorecard → `01_nstriage_report.txt` (`-q` skips Phase 2 `show`; `-f` runs fast `nsshow -f`). Checks disk (excludes FreeBSD RAM disk `/` on ADC, keeps `/` on BLX), nested MPX cores + `UNO_*.txt` + `core_not_uploaded.out`, crash-anchored sweep, ARP/MAC, NTP clock-steps + `vmtoolsd`, RAM sizing (FreeBSD + Linux `KiB`/`MiB`/`GiB`), MPX IPMI/SMART, `.laslicinfo` JSON + legacy `.lic`, HA & `error_ns.conf`, unsaved config drift (`nsdiff -q`), quote-aware SSL, DOWN entities, AAA/WAF/monitors, DB/Agent/SDX RAID & `[TELEMETRY]`.
* `nsshow [-f] [--noprompt]` — Runs context-aware server `show` suite → `02_show_triage.txt` (press `s` to skip slow checks).
* `rec [status | stop]` — Records my manual commands & clean output into `06_session_rec.txt` (auto-disables pager; auto-stops on 2h idle or leaving folder).
* `nsctx [-r]` / `nsroot` / `cs <case>` — Show/reset cached bundle context | Jump back to bundle root | Jump to `/upload/ftp/<case>`.

### 2. ADC / BLX / MPX Topology, Config, HA, Licensing & SSL
* `sysinfo` — 5-way dashboard: Platform (`VPX`/`VPX-on-SDX`/`MPX`/`BLX`/`SDX`/`ADM`/`ADM_AGENT`), Firmware, Serial, Host ID, HA State, Active Partitions, 3-Tier Clock/TZ + NTP, Kernel, Uptime, CPU, RAM.
* `nsips [name_or_ip | -v [q] | -s | -w <name_or_ip>]` — Full topology (`nsips`), trace CS → LB/VPN → Service/SG → Backend IPs + Wireshark filter (`nsips <q>`), VIPs only (`-v`), NSIP/SNIP/VLAN/NetProfile/routes (`-s`), or Wireshark filter only (`-w`).
* `nslist [name | -v [q] | -s [q] | -g [q] | -d <name>]` — Summary tables of vServers/Services/ServiceGroups, or full definition + bindings + SSL + live status for `<name>`.
* `nsdiff [-q | -f | <fileA> <fileB>]` — Interactive 2-step config comparer (`nsdiff`), 1-line unsaved drift check (`-q`, timestamp-aware + strips CLI `Done`), or non-interactive full Saved vs Running diff (`-f`). Separates `[STRUCTURAL CHANGES ONLY]` from running-config explicit defaults.
* `nscerts [name | -e | -b [name]]` — Quote-aware SSL audit (handles spaces in certKey names). Summary + expired chains/bindings (`nscerts`), expired only (`-e`), or all chains & bindings (`-b`).
* `nsha` — Parses `show ha node`, `show ha syncFailures`, fallback `show_ha.txt`/`newnslog`, and `var/nssynclog/sync_batch_status.log`.
* `nslic` — Live `show ns license*`, decodes `nsconfig/license/.laslicinfo` JSON, detects Online JWT vs Offline LAS blobs, checks `las_cert.pem` expiry, flags legacy `.lic` conflicts, and scans logs for expiry/grace warnings.
* `nssec` — Suspicious processes, `LogonPoint` web shells, Top 10 Failed/Success SSH (`auth.log*`) & Gateway AAA (`ns.log*`) logins.

### 3. Console (ADM), Agent, SDX, Telemetry, CVE & Cross-Bundle
* `mpshealth` — Disk partitions + Top 15 space hogs (`disk_usage.txt`), daemons, `ha_info.csv`, `system_health/*`, cores; on **SDX**, adds `xen.csv`, `xen_health_*.csv`, IPMI/SEL, SR-IOV VFs, and Dom0 `mdstat.out` (RAID), `df-alT.out`, `qat-all.txt`, `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS`.
* `mpsagent [filter]` — Console Agent DNS/NTP/time-sync, Cloud tunnel & proxy (`407`/`502`/`503`)/mTLS blockers, `mps_cloudagent.log*`, self-healing/diag/upgrade, and `var/sdc/log/sdc.log*`.
* `mpstelem [filter]` — Telemetry / CallHome pipeline verdict, token, log size, last upload success vs proxy/TLS errors, and Logstream/ULFD logs.
* `mpsdb [filter]` — PostgreSQL/PGXL/Redis audit (`DbCorruptionCheck.log`, dated `postgresql-*.log*`, `pgxl_node_client*`, connection slots, `db_distribution_mini.txt`).
* `mpslic [filter]` — Console/SDX pooled & LAS licensing (`las_license_*.csv`, `lmstat.out`, `cc_on_prem_las.log*`, `ProdlicSDK*.log*`).
* `mpsinv [filter]` — Device inventory/NITRO polling errors (`401`/`403`/TLS/timeout), `mps_event`/`mps_service`, AppFlow (`mps_afdecoder*`, `mps_afanalytics*`), and linked `.provisioning`/`.stylebooks` errors.
* `mpscve [CVE_ID | ADC_IP]` — Security Advisory / CVE audit + stale-inventory false-positive check against `ns.csv` & telemetry.
* `mpslg <pattern>` — Unified read-only `zgrep` across `var/mps/log`, `var/sdc/log`, `var/ulflog`, sibling logs, and SDX Dom0 `var/log`.
* `nsmatch [IP | CVE] [-s]` — Cross-bundle Clock/TZ table, ADC actual vs Console polled build check, and 2-way `nitro.log` ↔ MPS log correlation (`-s` saves `00_cross_bundle_match.txt`).

### 4. Raw Log Hunters, Multi-Folder Telemetry & Utilities
* `nslg [q]` / `nscfg [q]` / `nstime <ts>` — Step/search `ns.log*` | Step/search `ns.conf*` | Cross-log timestamp search (`ns.log*`, `messages*`, `notice.log*`, `nitro.log*`).
* `nswaf [q]` / `nsauth [q]` / `nsvpn [q]` / `nsnotice [q]` / `nshttp [q]` / `nsapi [q]` — Raw unfiltered extractors for AppFW/Bot, AAA/SAML/LDAP, SSLVPN/STA/ICA, monitor flaps, HTTP 5xx (`httperror*.log*`), and NITRO API JSON errors.
* `nscrashes` / `nsboot` / `nsoffline` / `nsps [q]` / `nsroute [q]` — Cores + `UNO_*.txt` + `core_not_uploaded.out` | Reboots/panics/`blx-boot.log` | `offline_analysis/event_newnslog*` | Process table | Routing table.
* `allnewnslog [mode] [interval_sec]` — Loops all `var/nslog/newnslog*` folders with `nsconmsg -d <mode> [-T <sec>] -s disptime=1` (default mode: `event`).
* `ff <name>` / `ft <text>` / `json <file>` — Filename search | Binary-safe text search | Colorized JSON viewer.

### 5. PCAP & SSL/TLS Decryption (`tshark` / `editcap`)
* `pcap-inject <keys> <in.pcap> [out.pcapng]` — Embeds TLS keys directly into `.pcapng` for instant Wireshark decryption.
* `pcap-sni <trace>` / `pcap-http <trace>` / `pcap-conv <trace>` / `pcap-endp <trace>` / `pcapinfo` / `pcapmerge`.

---

**Based on the context of this case, what is the very first thing we should run or inspect in this bundle?**
