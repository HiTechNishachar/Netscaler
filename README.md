# NetScaler Master Triage & Support Toolkit (v3.0 Modular)

A FreeBSD-native, strictly read-only modular Bash analysis toolkit paired with disciplined AI mentorship prompts for troubleshooting **every Citrix NetScaler platform**:

* **NetScaler ADC** (VPX, VPX-on-SDX, and MPX hardware)
* **NetScaler BLX** (Bare-Metal Linux)
* **NetScaler SDX** (FreeBSD SVM + XenServer Dom0 `bug-report-*`)
* **NetScaler Console (ADM)** (standalone & 3-sibling `.mps` / `.provisioning` / `.stylebooks` bundles)
* **NetScaler Console Agent** (Cloud & On-Prem Agents + SDC)

Built so that **any engineer**—whether on their first week or leading an escalation—can drop into a multi-gigabyte offline support bundle or a live customer call and isolate root causes in seconds without manually hunting through directories or risking modifications to customer evidence.

---

## Table of Contents

1. [Repository Layout](#repository-layout)
2. [Quick Start, Self-Update & Team Sharing](#quick-start-self-update--team-sharing)
3. [How It Works Under the Hood](#how-it-works-under-the-hood)
4. [Complete Command & Flag Reference (Beginner-Friendly)](#complete-command--flag-reference-beginner-friendly)
   * [A. Toolkit Lifecycle & Navigation](#a-toolkit-lifecycle--navigation)
   * [B. Master Triage, Dossier Engine & Session Recorder](#b-master-triage-dossier-engine--session-recorder)
   * [C. ADC / BLX / MPX Topology, Config, HA, Licensing & SSL](#c-adc--blx--mpx-topology-config-ha-licensing--ssl)
   * [D. Console (ADM), Agent, SDX, Telemetry, CVE & Cross-Bundle](#d-console-adm-agent-sdx-telemetry-cve--cross-bundle)
   * [E. Raw Log Hunters & Multi-Folder Telemetry](#e-raw-log-hunters--multi-folder-telemetry)
   * [F. PCAP & SSL/TLS Decryption Suite](#f-pcap--ssltls-decryption-suite)
5. [Recommended Case Workflows (By Issue Type)](#recommended-case-workflows-by-issue-type)
6. [AI Prompt Architecture](#ai-prompt-architecture)
7. [Ultimate Live Troubleshooting Cheat Sheet (All Platforms)](#ultimate-live-troubleshooting-cheat-sheet-all-platforms)

---

## Repository Layout

| Path | Purpose |
| :--- | :--- |
| **`ns_toolkit/`** | The v3.0 modular FreeBSD Bash toolkit (`bashrc_loader.sh`, `load_toolkit.sh`, `00_core.sh`, `10_adc_tools.sh`, `20_mps_tools.sh`, `30_triage_engine.sh`, `90_help.sh`, `ns_dryrun_test.sh`, and its own `ns_toolkit/README.md`). |
| **`BundleDropPrompt.md`** | Offline bundle handoff prompt for AI assistants—maps every v3.0 toolkit command alongside native raw fallbacks (`nsconmsg`, `zgrep`, `awk`, `tshark`) and explains the `00_`–`06_` dossier files. |
| **`NetscalerNewCasePrompt.md`** | Primary AI mentor prompt enforcing data-driven triage ("Probable Cause" over guesswork), corporate-safe plain-text customer drafts, log-collection hygiene, and state-based pacing. |
| **`sample_directory_structures/`** | Annotated sample directory trees for every NetScaler appliance type (`adc_vpx.txt`, `adc_mpx_and_vpx_on_sdx.txt`, `blx_linux.txt`, `sdx_svm_and_dom0.txt`, `console_adm.txt`, `console_agent.txt`, and `triage_output_layout.txt`). |
| **`LoginApps.bat`** | Optional Windows helper script for launching daily support tools. |

*(Legacy single-file `bashrcnetscaleranalysis` and `directorystructureoflogs.txt` have been superseded by `ns_toolkit/` and `sample_directory_structures/`.)*

---

## Quick Start, Self-Update & Team Sharing

### 1. First-Time Install on the FreeBSD Analysis Server
Run this one-liner in Terminal Emulator of choice / SSH to pull the latest toolkit directly from GitHub, install `~/.bashrc` and `~/.ns_toolkit/`, set colleague-shareable permissions, and verify health:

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

### 2. Future Updates (One Command)
Whenever new fixes or features are pushed to GitHub, simply run:
```bash
nsupdate                   # Pulls latest ns_toolkit/ from GitHub, validates syntax/LF/mktemp, prunes retired modules, reloads & runs nscheck
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc from bashrc_loader.sh
```

### 3. Sharing With Colleagues on the Same Server
Because the loader resolves its own path dynamically (`_NS_TOOLKIT_DIR`), teammates on the same FreeBSD host can use your toolkit immediately without copying anything—they just add one line to their own `~/.bashrc`:
```bash
source /home/CITRITE/brahmadatt.mishra/.ns_toolkit/load_toolkit.sh
```
*(Read-only for colleagues: `nsupdate` checks `[ -w "$_NS_TOOLKIT_DIR" ]` so only the toolkit owner can overwrite modules.)*

---

## How It Works Under the Hood

### 1. Automatic 5-Way Bundle Detection (`_ns_ctx`)
You never need to tell the toolkit what kind of bundle you opened or worry about being in the "right" subfolder:
* **Detection Priority:** `SDX` → `ADM_AGENT` → `ADM` (Console) → `BLX` (Linux) → `ADC` (VPX / VPX-on-SDX / MPX).
* **Works Deep Inside Logs (Upward Walk):** Run `nscerts`, `nsips`, or `nstriage` while sitting inside `var/nslog/newnslog/` and it automatically walks up to the bundle root.
* **Case-Root Picker (Downward Peek):** Run a command at `/upload/ftp/<case_num>/` and it automatically discovers all extracted bundles—entering directly if there is 1, or opening an interactive picker if there are multiple.
* **Sibling & Sub-Root Linking:** Automatically links SDX's `SDX/Management_Service_*` (SVM) + `bug-report-*` (Dom0), and links NetScaler Console's `.mps` + `.provisioning` + `.stylebooks` sibling directories.
* **Path-with-Spaces Safe:** Uses Bash's `compgen -G` internally so folder names with spaces never break detection.

### 2. Strictly Read-Only Guarantee
Customer `.gz`, `.tgz`, and log files are **never** extracted, modified, or written into inside the customer's bundle folder. Compressed logs are read strictly in RAM via `zgrep` / `zcat`, and `nsshow` actively blocks `-gz` and graph flags.

### 3. Unified WinSCP-Ready Case Output (`<CASE_NUM>_triage/`)
All generated reports route cleanly into a single folder at the case root so you only ever download **one folder** over WinSCP:
```text
/upload/ftp/<CASE_NUM>/<CASE_NUM>_triage/
├── 00_cross_bundle_match.txt        # Cross-bundle TZ/clock alignment, build mismatch & 2-way log match
├── P-10.10.1.10-25Dec2026_06_00/    # Normalized node tag: P-, S-, ADC-, BLX-, SDX-, Console-, Agent-
│   ├── 01_nstriage_report.txt       # Phase 1 Silent-Killer Audit + Executive Scorecard (incl. [TELEMETRY])
│   ├── 02_show_triage.txt           # Context-aware server 'show' output (ANSI-clean, zero SyntaxWarnings)
│   ├── 03_system_inventory.txt      # Exact line-numbered TOC + all overview tools
│   ├── 04_recent_logs.txt           # Exact line-numbered TOC + Chronological Smart-Dedup logs (+ -t slice)
│   ├── 05_config_diff.txt           # (ADC/BLX) Structural + Full Saved vs Running config diff
│   └── 06_session_rec.txt           # Clean plain-text manual session transcript created by 'rec'
```

### 4. Smart Log Deduplication & Performance
* **In-Memory Smart Dedup (`_ns_smart_dedup`):** Collapses 50,000+ noisy repeating log lines into a frequency-ranked **[EVENT SCORECARD]** (masking timestamps, IPs, ports, PIDs, UUIDs, cookies, and Agent `trace-id`/`span-id`) followed by a chronological **[SMART-CAPPED TIMELINE]** keeping the first 10 + last 10 of every repeating pattern and 100% of rare events.
* **FreeBSD Native & Fast:** Runs heavy `zgrep`/`awk` pipelines under `LC_ALL=C`, handles both FreeBSD `.0` and Python `.1.gz` log rotations plus dated `postgresql-YYYY-MM-DD_*.log.gz` / `cve_upgrade.log.YYYY-*`, uses trailing `XXXXXX` on all `mktemp` templates, and auto-bypasses `less` when output is piped (`! -t 1`) or recorded (`rec`).

---

## Complete Command & Flag Reference (Beginner-Friendly)

> **Tip:** Every single command supports `<command> -h` (or `--help`) for instant in-terminal usage, and `nsusage <topic>` displays a quick cheat sheet anytime.

### A. Toolkit Lifecycle & Navigation

| Command & Flags | Plain-English Explanation & Example |
| :--- | :--- |
| **`cs <case_num>`** | Jumps directly to `/upload/ftp/<case_num>`.<br>Example: `cs 101963844` |
| **`nsctx [-r]`** | Shows the currently detected bundle root, platform type (`ADC`/`BLX`/`SDX`/`ADM`/`ADM_AGENT`), linked sub-roots (SDX SVM/Dom0 or Console siblings), key files, and WinSCP output folder.<br>• `-r` / `--reset`: Clears the cache and forces fresh auto-detection from your current directory. |
| **`nsroot`** | Immediately `cd`s back to the active bundle root from anywhere deep inside logs. |
| **`nsupdate [-b <branch>] [--with-bashrc]`** | Pulls the latest toolkit from GitHub, validates every `.sh` file (`bash -n`, zero CRLF, zero broken `\`, FreeBSD `mktemp` safety) *before* overwriting, prunes retired modules, reloads, and runs `nscheck`.<br>• `-b <branch>`: Pull from a non-`main` branch.<br>• `--with-bashrc`: Also backs up and updates `~/.bashrc` from `bashrc_loader.sh`. |
| **`nsreload [-q]`** | Reloads all toolkit modules from `$_NS_TOOLKIT_DIR`.<br>• `-q` / `--quiet`: Reloads silently without re-printing the ASCII banner. |
| **`nscheck`** | Runs 4 static health checks across all toolkit scripts: `bash -n` syntax, zero Windows CRLF (`\r`), zero broken `\` continuations, and FreeBSD `mktemp` trailing-`XXXXXX` compliance. |
| **`nsusage [topic]`** | Displays the built-in command guide.<br>• Topics: `workflow`, `triage`, `adc`, `mps`, `logs`, `pcap`, or `all` (default). |
| **`lcsh`** | Displays the in-terminal **Live Appliance Troubleshooting Cheat Sheet** for live customer calls. |
| **`ff <name>`** | Case-insensitive recursive filename search from `.` (auto-pages if >500 lines). Example: `ff laslicinfo` |
| **`ft <text>`** | Binary-safe, colored recursive text search from `.` (safe for patterns starting with `-`). Example: `ft 'errorcode: 2138'` |
| **`json <file>`** | Pretty-prints a JSON file (like `.laslicinfo` or `deployment_info.json`) with color via `jq`. |
| **`ll` / `lr` / `llr`** | `ls -lah` / recursive `ls -lahR` / ASCII folder tree view. |
| **`alert`** | Rings the terminal bell and prints `[DONE]` or `[FAIL <rc>]` after a long command. Example: `nsdeep; alert` |

---

### B. Master Triage, Dossier Engine & Session Recorder

#### `nsdeep [-q] [-a] [-t "<timestamp>"]`
**Your #1 starting command for any case.** Generates the complete WinSCP-ready dossier (`01_` through `05_`) strictly read-only.
* **Where you run it matters:**
  * *Inside a bundle:* Runs immediately on that node with zero prompts.
  * *At a case root (`/upload/ftp/<case>/`):* Discovers all extracted bundles, warns about unextracted `.tgz`/`.zip` archives, opens a multi-select picker (`1`, `1 3`, or `A` for all), processes each node in an isolated subshell, and automatically runs `nsmatch -s` to generate `00_cross_bundle_match.txt`.
* **Flags:**
  * *(no flags)*: **Full Mode** — Full `nsshow`, scans up to 5 rotated log generations, 50,000 raw match ceiling, 1,000-line timeline cap.
  * `-q` / `--quick`: **Fast Live-Call Mode** — Runs `nsshow -f` (skips slow CPU/Mem/NIC graphs), scans active + 1 rotated generation, 20,000 raw ceiling, 500-line timeline cap.
  * `-a` / `--all`: **Non-Interactive All Bundles** — At a case root, skips the picker and runs on *every* extracted bundle automatically + `nsmatch -s`.
  * `-t "<pattern>"`: **Incident Time Slice** — Appends a targeted cross-log slice matching `<pattern>` (e.g., `-t 'Dec 24 12:0[0-5]'`) directly into `04_recent_logs.txt`.

#### `nstriage [-q | -f]`
Runs the Phase 1 Silent-Killer Audit tailored to your detected bundle type, prints the **Executive Scorecard** (including `[TELEMETRY]`), saves `01_nstriage_report.txt`, and optionally runs Phase 2 (`nsshow`).
* **What Phase 1 checks automatically:**
  * *All Bundles:* 5-way `sysinfo`, disk capacity (`>=90%` on `/var`, `/tmp`, `/flash`; excludes NetScaler's normal 95–98% FreeBSD RAM disk `/` while keeping `/` checks on Linux BLX), inode usage, core/crash dumps (physical + `directory_listing.txt` + `UNO_*.txt` + `core_not_uploaded.out` with full basenames), crash-anchored log sweep, boot/panic/RAID/savecore alerts, ARP/MAC flapping, **NTP clock-step / `no_sys_peer` / `vmtoolsd` clock-war detection**, and `[TELEMETRY]` status.
  * *ADC / BLX / MPX:* RAM-to-vCPU sizing (FreeBSD `sysctl` + Linux `KiB`/`MiB`/`GiB` `top-b.out`), `newnslog` CPU/mem/mbuf/limit drops, Bigfoot highlights, MPX IPMI/SEL/PSU/SMART hardware faults, `.laslicinfo` JSON + legacy `.lic` conflicts, HA transitions & `error_ns.conf`, unsaved config drift (`nsdiff -q`), quote-aware SSL audit (expired, unbound SSL vServers, unlinked chains), DOWN entities, AAA/WAF/monitor flaps.
  * *Console / Agent / SDX:* Top disk space hogs (`disk_usage.txt`), PostgreSQL/PGXL FATAL/corruption/connection-slot exhaustion, Cloud Agent tunnel/proxy/SDC errors, MPS service/inventory/LAS/CVE highlights, and SDX `xen.csv` (`is_xen_reachable`), `xen_health_*.csv`, IPMI sensors, and Dom0 RAID (`mdstat.out`) + disk.
* **Flags:**
  * *(no flags)*: Phase 1 + Scorecard + Full Phase 2 (`nsshow`).
  * `-q` / `--quick`: Phase 1 + Scorecard + save only (~5 seconds; skips Phase 2 `show` suite).
  * `-f` / `--fast`: Phase 1 + Fast Phase 2 (`nsshow -f`).

#### `nsshow [-f] [--noprompt]`
Context-aware wrapper around the analysis server's `show` binary, saving plain text to `02_show_triage.txt`. Suppresses Python `SyntaxWarning` noise, auto-`cd`s into SDX `Management_Service_*`, guards renamed Console folders, and **never** runs `-gz` or graph flags. Press **`s`** during any slow check to skip just that check.
* **Flags:**
  * *(no flags)*: Full `show` matrix for the detected bundle type.
  * `-f` / `--fast`: Fast subset (skips slow `--cpu`/`--mem`/`--nic`/`-imall` on ADC, heavy `md`/`apps`/`imall` on Console, and `xenport` on SDX).
  * `--noprompt`: Skips the "Open in `less`?" prompt at the end (used internally by `nsdeep`).

#### `rec [status | stop]`
Records your manual troubleshooting shell session into clean, ANSI-stripped plain text (`<CASE_NUM>_triage/<Node>/06_session_rec.txt` inside a bundle, or `./06_session_rec.txt` outside). Disables the 500-line pager while active so nothing gets cut off, and auto-stops after 2 hours idle or if you `cd` outside the recorded folder.
* **Subcommands:**
  * `rec`: Start recording (appends with a timestamp divider if the file already exists).
  * `rec status`: Show whether recording is active and the exact output file path.
  * `rec stop`: Stop recording and save (equivalent to typing `exit`).

---

### C. ADC / BLX / MPX Topology, Config, HA, Licensing & SSL

| Command & Flags | Plain-English Explanation & Examples |
| :--- | :--- |
| **`sysinfo`** | 5-way hardware/software dashboard: Platform (`VPX`, `VPX-on-SDX`, `MPX`, `BLX`, `SDX`, `ADM`, `ADM_AGENT`), Firmware Build, Serial, Host ID, HA State, Active Admin Partitions, **3-Tier Clock/TZ** (`date.out` → `showtech`/`showcmds` → `ns.log` local-vs-GMT offset + NTP), Kernel, Uptime, CPU, and RAM. |
| **`nsips`** *(no flags)* | Full topology map from `ns.conf`: NSIP/SNIPs, VIPs (`IP:Port`), and Backend Servers with bound ports. |
| **`nsips <name_or_ip>`** | Traces the full traffic path (`Frontend CS -> LB/VPN -> Service/ServiceGroup -> Backend Server IPs`) and prints a ready-to-paste Wireshark display filter. Example: `nsips vs_portal` |
| **`nsips -v [filter]`** | Lists Virtual Servers only (optional substring/IP filter). Example: `nsips -v 10.10.1` |
| **`nsips -s`** | Shows NSIP, SNIPs, VLAN bindings, NetProfiles (custom source IPs), and static routes. |
| **`nsips -w <name_or_ip>`** | Prints **only** the copy-paste Wireshark filter (`ip.addr == X \|\| ip.addr == Y`). |
| **`nslist`** *(no flags)* | Summary tables of all Virtual Servers, Services, and ServiceGroups in `ns.conf`. |
| **`nslist -v [q]` / `-s [q]` / `-g [q]`** | Lists only vServers (`-v`), Services (`-s`), or ServiceGroups with member counts (`-g`), with optional filter `q`. |
| **`nslist <name>`** *(or `-d <name>`)* | Deep inspection of one object: `add`/`set` definition, bindings/monitors/policies, SSL bindings, and live `UP`/`DOWN` status from `showcmds.txt`. |
| **`nsdiff`** *(no flags)* | Interactive 2-step config comparer across `ns.conf`, `ns_running_config.conf`, upgrade backups (`UPGRADE`), `.new`, `.old`, and `unified.conf`. Shows firmware version, saved/mtime timestamp, **[STRUCTURAL CHANGES ONLY]** (real added/removed commands separated from running-config explicit defaults), and a colorized unified diff. |
| **`nsdiff -q`** | 1-line non-interactive unsaved config drift check (Saved vs Running). Strips CLI `Done` lines, cross-checks `Last Config Changed Time` vs `Last Config Saved Time` in `showcmds.txt`, and exits `2` on real unsaved changes (including parameter-only edits when timestamps mismatch). |
| **`nsdiff -f`** | Non-interactive full Saved vs Running diff (used by `nsdeep` to build `05_config_diff.txt`). |
| **`nsdiff <fileA> <fileB>`** | Direct colorized structural + unified diff between any two config files. |
| **`nscerts`** *(no flags)* | Quote-aware SSL audit (handles certKey names with spaces cleanly). Lists all certs from `show ssl certKey` (flagging `[EXPIRED]` and `<100d` `[SOON]`) and auto-prints chains + vServer bindings for expired certs. |
| **`nscerts <name>`** | Full metadata, multi-level `link ssl certKey` chain, and vServer/Service bindings for matching cert(s). |
| **`nscerts -e`** | Shows **only** expired certificates and where they are bound. |
| **`nscerts -b [name]`** | Lists all certificate chains and active vServer/Service/ServiceGroup SSL bindings from `ns.conf`. |
| **`nsha`** | Parses `show ha node` and `show ha syncFailures` (cleanly stopping at section boundaries), with fallbacks to `show_ha.txt` / `newnslog` plus recent `var/nssynclog/sync_batch_status.log`. |
| **`nslic`** | Full Licensing & LAS audit: live `show ns license*`, decodes `nsconfig/license/.laslicinfo` JSON (`CCID`, `OrgID`, `PEM`, `lsbuild`, `activationtype`, `LSGUID`), identifies Online JWT vs Offline LAS blobs, checks `las_cert.pem` expiry via `openssl`, flags conflicting legacy `.lic` files, and scans logs for expiry/grace warnings. |
| **`nssec`** | Security & compromise sweep: checks `ps` for suspicious `curl`/`wget`/`python`/`bash`, inspects `LogonPoint` for web shells, and prints Top 10 Failed & Successful SSH (`auth.log*`) and Gateway AAA (`ns.log*`) logins. |

---

### D. Console (ADM), Agent, SDX, Telemetry, CVE & Cross-Bundle

| Command & Flags | Plain-English Explanation & Examples |
| :--- | :--- |
| **`mpshealth`** | Infrastructure & daemon health for Console, Agent, and SDX: disk partitions, **Top 15 disk space hogs** (`shell/disk_usage.txt`), `top-b.out`, key daemons (`mps_*`, `postgres`, `redis`, `nstelemetry`, `sdc`), `ha_info.csv`, `system_health/*`, and core dumps. On **SDX**, adds SVM `xen.csv`, `xen_health_*.csv`, `svm_memory.csv`, IPMI/SEL sensors, SR-IOV VF counts, plus Dom0 `sdx-inventory`, `df-alT.out`, `mdstat.out` (RAID), `qat-all.txt`, `list_domains.out`, `xl-dmesg.out`, and `xensource`/`SMlog`/`OVS` errors. |
| **`mpsagent [filter]`** | Deep-dive for Console Agents: DNS (`resolv.conf`) & NTP (`ntp.conf`) + time-sync errors, Cloud tunnel & proxy blockers (`407`/`502`/`503`, TLS/mTLS/x509), `mps_cloudagent.log*` (`AgentMsgRouterClient`, `errorcode:`), self-healing/diag/upgrade logs, and `var/sdc/log/sdc.log*` exceptions. |
| **`mpstelem [filter]`** | Audits Telemetry & CallHome pipelines: prints verdict (`OK` / `PROXY-TLS BLOCKED` / `FAILING` / `TOKEN MISSING`), checks version, execution token, log size, last upload success vs errors (`nstelemetry.log*`, `tlmy_*`), plus Logstream/ULFD (`lstream.log*`, `nsulfd.log*`). On ADC/BLX, audits `.callhome.conf` and `var/log/callhome*.log*`. |
| **`mpsdb [filter]`** | Audits Console/SDX databases: `mpsdb`/`pg_catalog` CSV counts, `db_distribution_mini.txt` table bloat, `DbCorruptionCheck.log`, `postgresql-*.log*` & `pgxl_node_client*.log*` (`FATAL`, connection slots, deadlocks, replication), `db_log_purge*`, and Redis errors. |
| **`mpslic [filter]`** | Audits Console/SDX Pooled & LAS licensing: `las_license_*.csv`, `lmstat.out`, `cc_on_prem_las.log*`, `*cloud_connect_diagnostics*`, `mps_cloudconnect.log*`, `license*.log*`, and SDX `ProdlicSDK*.log*`. |
| **`mpsinv [filter]`** | Hunts device discovery & NITRO polling failures (`401`/`403`/TLS/timeout in `mps_inventory.log*`), `mps_event`/`mps_service` errors, AppFlow decoder drops (`mps_afdecoder*`, `mps_afanalytics*`), and linked `.provisioning` & `.stylebooks` sibling errors. |
| **`mpscve [CVE_ID \| ADC_IP]`** | Security Advisory / CVE audit + **Stale-Inventory False-Positive Proof**: runs `show --adm cve` safely, scans `cve_version_check.log*` & `cve_upgrade*.log*`, and cross-checks `ns.csv` polled build + last successful inventory sync + telemetry status to prove whether an old CVE alert is stale. |
| **`mpslg <pattern>`** | Unified read-only `zgrep` across `var/mps/log`, `var/sdc/log`, `var/ulflog`, linked `.provisioning`/`.stylebooks` logs, and SDX Dom0 `var/log`. |
| **`nsmatch [IP \| CVE] [-s]`** | **Cross-Bundle Correlator** across all extracted bundles in a case folder:<br>1. Side-by-side Clock & Timezone alignment table (spots clock skew between ADC, Console & Agent).<br>2. ADC actual firmware (`ns.conf`) vs Console polled firmware (`ns.csv` / `managed_device.csv`).<br>3. Two-way log correlation (`nitro.log*` + `admautoreg.log*` on ADC ↔ `mps_inventory` / `mps_cloudagent` / `cve_version_check` on Console/Agent).<br>• `-s` / `--save`: Saves clean report to `<CASE_NUM>_triage/00_cross_bundle_match.txt`. |

---

### E. Raw Log Hunters & Multi-Folder Telemetry

*(Unlike `nsdeep`'s Smart Dedup, standalone log hunters below return **100% raw unfiltered lines** and auto-page via `less` only when output exceeds 500 lines on a TTY.)*

| Command & Flags | Target Files | What It Extracts |
| :--- | :--- | :--- |
| **`nslg [pattern]`** | `var/log/ns.log*` | Without args: steps through rotated `ns.log*` newest-first (reads `.gz` in RAM). With pattern: `zgrep`s all rotations. |
| **`nscfg [pattern]`** | `nsconfig/ns.conf*` | Without args: steps through `ns.conf` and archived backups. With pattern: `grep`s all configs. |
| **`nstime <pattern>`** | `ns.log*`, `messages*`, `notice.log*`, `nitro.log*` | Correlates all 4 major ADC logs for a timestamp window. Example: `nstime 'Dec 24 12:0[0-5]'` |
| **`nswaf [filter]`** | `var/log/ns.log*` | `APPFW_*` and `BOT_*` security blocks. |
| **`nsauth [filter]`** | `var/log/ns.log*` | `AAA`, `SAML`, `LDAP`, `LOGIN`, and `EPA` authentication events. |
| **`nsvpn [filter]`** | `var/log/ns.log*` + `nsvpn.log*` | `sslvpn`, `STA ticket`, `ICA`, and `VPN_` drops (excludes `CMD_EXECUTED` noise on `ns.log*`). |
| **`nsnotice [filter]`** | `var/log/notice.log*` | Backend monitor/service/server `UP` and `DOWN` flaps. |
| **`nshttp [filter]`** | `httperror.log*` + `httperror-vpn.log*` | HTTP `5xx` gateway and backend errors. |
| **`nsapi [filter]`** | `var/log/nitro.log*` | NITRO API calls, `ADM_User`, `Remote_ip`, and JSON `errorcode` / `"severity":"ERROR"`. |
| **`nsboot`** | `messages*`, `dmesg*`, `savecore.log*`, `blx-boot.log` | Reboots, FreeBSD/Linux boot lines, kernel panics, and savecore events. |
| **`nscrashes`** | `var/crash/*`, `var/core/*`, `offline_analysis/core_not_uploaded.out` | Physical core dumps (including MPX `var/core/<N>/`), filtered `directory_listing.txt`, `UNO_*.txt` crash summaries, and not-uploaded core warnings. |
| **`nsoffline`** | `offline_analysis/event_newnslog*` | Instant dump of pre-extracted HA & entity state events (no `nsconmsg` needed). |
| **`nsps [pattern]`** | `ps-aluxHwr.out`, `ps-aluxwr.out`, `ps-aux.out` | Views or searches the bundle's process table. |
| **`nsroute [pattern]`** | `netstat-rn.out` (or SDX Dom0 `ip-route.out`) | Views or searches the routing table. |
| **`allnewnslog [mode] [interval_sec]`** | `var/nslog/newnslog*` | Loops through every rotated `newnslog*` folder running `nsconmsg -K <dir> -d <mode> [-T <interval_sec>] -s disptime=1`.<br>• Default mode: `event` (other useful modes: `consmsg`, `stats`, `current`, `oldconmsg`, `statns`).<br>• Example: `allnewnslog stats 300` |

---

### F. PCAP & SSL/TLS Decryption Suite

| Command & Flags | Plain-English Explanation & Example |
| :--- | :--- |
| **`pcap-inject <keys> <in.pcap> [out.pcapng]`** | Embeds TLS master secrets directly into a `.pcapng` via `editcap` so Wireshark opens it **pre-decrypted** (with custom tab completion for key and capture files). Omit the 3rd arg to create `<input>.pcapng`. |
| **`pcap-sni <trace>`** | Extracts TLS ClientHello `ip.src`, `ip.dst`, TLS version, and SNI hostname as CSV. |
| **`pcap-http <trace>`** | Extracts HTTP requests (`frame.time`, `ip.src`, `ip.dst`, method, Host, URI) as CSV. |
| **`pcap-conv <trace>`** | Prints TCP conversation statistics table (`tshark -q -z conv,tcp`). |
| **`pcap-endp <trace>`** | Prints IP endpoint statistics table (`tshark -q -z endpoints,ip`). |
| **`pcapinfo <trace>`** | Alias for `capinfos` (packet count, duration, capture size, encapsulation). |
| **`pcapmerge <out> <in1> <in2>`** | Alias for `mergecap -w` (merges split packet captures). |
| **`pcap-ssl`** | Alias for `editcap --inject-secrets tls`. |

---

## Recommended Case Workflows (By Issue Type)

### Workflow 1: First 60 Seconds of ANY New Support Bundle
```bash
cs <CASE_NUM>          # Jump to the case folder
nsdeep -a -q           # Fast dossier for EVERY extracted bundle + auto nsmatch -s
```
1. Download `<CASE_NUM>_triage/` via WinSCP (or inspect `01_nstriage_report.txt` directly in MobaXterm).
2. Read the **Executive Scorecard** at the bottom of `01_nstriage_report.txt` first.
3. If you need to dig deeper manually, `cd` into the target bundle and start `rec` so everything you run lands cleanly in `06_session_rec.txt`.

### Workflow 2: Unexpected Reboot, HA Failover, or Core Dump (`NSPPE-*` / `vmcore`)
```bash
cs <CASE_NUM>
nsdeep -q              # Captures Scorecard, crash-anchored sweep, show -bt, UNO_*.txt & HA state
rec                    # Start recording manual deep dive
nscrashes              # Inspect exact core filenames, timestamps & UNO crash summaries
nsboot                 # Check panics, savecore.log, and reboot timestamps
nsha                   # Check HA node state, sync failures & nssynclog
allnewnslog event      # Trace exact HA state transition timeline across all newnslog* folders
allnewnslog consmsg    # Check PE/kernel console warnings right before the crash
rec stop
```

### Workflow 3: "Users Can't Reach `app.company.com`" (VIP / Backend / SSL Outage)
```bash
nsips app.company             # Trace CS -> LB -> ServiceGroup -> Backend IPs + Wireshark filter
nslist app.company            # Inspect definition, monitors, policies, SSL profile & live state
nscerts -e                    # Check if any expired cert is bound to the vServer
nscerts app.company           # Verify full intermediate chain (link ssl certKey) & bindings
nsnotice app.company          # Check if backend monitors were flapping UP/DOWN
nshttp                        # Check HTTP 5xx errors in httperror*.log*
```

### Workflow 4: Gateway / AAA / SAML / LDAP / VPN / ICA Launch Failures
```bash
sysinfo                       # Check appliance Clock/TZ & NTP (clock skew breaks SAML/Kerberos!)
nsauth <username_or_ip>       # Inspect AAA, SAML, LDAP, LOGIN_FAILED & EPA events
nsvpn <username_or_ip>        # Inspect SSLVPN, STA ticket & ICA drops
nsips <gateway_vip>           # Verify Gateway VIP, SNIPs, and StoreFront/DDC backend IPs
nstime "Dec 24 14:3"          # Correlate ns.log, messages, notice.log & nitro.log for the exact minute
```

### Workflow 5: "Nothing Changed, It Just Broke Yesterday" (Config Drift / Upgrade Regression)
```bash
nsdiff -q                     # Check if running config has unsaved changes vs saved ns.conf
nsdiff                        # Interactive picker: compare ns.conf vs ns.conf.NS13.1-* or ns_running_config.conf
nscfg <object_name>           # Search across all historical ns.conf* backups
```

### Workflow 6: NetScaler Console (ADM) Issues (DB Bloat, Inventory Fail, Stale CVE False Positive)
```bash
cs <CASE_NUM>
nsdeep -a -q                  # Generates Console + ADC dossiers AND 00_cross_bundle_match.txt
# Inside the Console (.mps) bundle:
mpshealth                     # Check /var usage & Top 15 disk space hogs (disk_usage.txt)
mpsdb                         # Check PostgreSQL/PGXL FATAL, connection slots & DbCorruptionCheck
mpsinv <adc_ip>               # Check NITRO 401/403/TLS/timeout polling errors & sibling logs
mpscve <CVE_ID_or_ADC_IP>     # Cross-check CVE findings against ns.csv & last inventory sync
nsmatch <adc_ip>              # Prove actual ADC build vs stale Console polled build + 2-way logs
```

### Workflow 7: Console Agent Disconnected / Telemetry Not Uploading
```bash
mpsagent                      # Check DNS, NTP/time-sync, proxy (407/502/503), mTLS & sdc.log
mpstelem                      # Check execution token, last upload success vs proxy/TLS blockers
mpslg <adc_ip_or_errorcode>   # Hunt across var/mps/log, var/sdc/log & var/ulflog
```

### Workflow 8: SDX Appliance / XenServer Dom0 / Hardware / SR-IOV Issues
```bash
nsdeep -q                     # Auto-runs show --sdx inside Management_Service_* + full SVM/Dom0 triage
mpshealth                     # Inspect xen.csv reachability, xen_health_*.csv, IPMI/SEL, SR-IOV VFs,
                              # plus Dom0 RAID (mdstat.out), QAT SSL VFs, xl-dmesg & xensource/SMlog
mpslic                        # Check SDX pooled licensing & ProdlicSDK*.log*
```

### Workflow 9: Encrypted `nstrace` + `sslkeys.log`
```bash
pcapinfo trace.cap                   # Check packet count, time range & capture size
pcap-sni trace.cap                   # Verify TLS version & SNI hostnames in 2 seconds
pcap-inject sslkeys.log trace.cap    # Produces trace.pcapng with TLS keys embedded
pcap-http trace.pcapng               # Inspect decrypted HTTP requests directly in CLI
```

---

## AI Prompt Architecture

This repository includes two structured prompts that turn an AI assistant into a disciplined **Senior NetScaler Escalation Engineer**:

1. **`NetscalerNewCasePrompt.md`** — For case kickoff, live customer chat, and case closure. Enforces "Probable Cause" over guesswork, clean plain-text customer drafts (zero Markdown), live-check-first log hygiene, and state-based pacing.
2. **`BundleDropPrompt.md`** — Drop this into your AI session the moment a bundle is extracted on the analysis server. It informs the AI of the exact v3.0 modular toolkit commands, the `00_`–`06_` WinSCP dossier files, and enforces providing both the toolkit command and the raw native fallback side by side.

---

## Ultimate Live Troubleshooting Cheat Sheet (All Platforms)

*(A compact version of this reference is built into the toolkit via **`lcsh`**.)*

### 1. Universal Baseline (Always Collect First)
* **ADC CLI:**
  * Appliance & Build: `show version` | `show hardware` | `show ns ip` | `show ns partition`
  * Health & Resources: `stat system` | `show cpu` | `show memory`
  * HA & Sync: `show ha node` | `show ha syncFailures`
  * Network & Routing: `show interface all` | `show route` | `show arp`
  * Licensing (LAS & Pooled): `show ns license` | `show ns licenseparameters` | `show ns licenseservers`
  * Time Sync (Critical for SAML/Kerberos/LAS): `show ntp status` | `show ntp server`
  * Unsaved Config Check: `diff ns config`
* **FreeBSD / Linux Shell:**
  * Disk, CPU & Processes: `df -h` (or `df -akin` on FreeBSD) | `top -b -n 1` | `ps auxw`
  * Cores & Panics: `ls -lah /var/core /var/crash` | `dmesg | tail -n 30`
  * NTP & Hypervisor Clock-War Check: `ntpq -npcrv` | `ps auxw | grep -iE 'ntpd|vmtoolsd'` | `grep -iE 'clock_step|no_sys_peer|spike_detect' /var/log/ntpd.log`

### 2. Issue-to-Log Cheat Code (Where to Look First)

| Symptom / Platform | Primary Live Command / Log Location |
| :--- | :--- |
| **Login / AAA / SAML / LDAP** | `cat /tmp/aaad.debug` (live during repro) + `/var/log/ns.log` |
| **App Launch / ICA / Gateway** | `nstrace` (with SSL keys) + `/var/log/ns.log` + `/var/log/nsvpn.log` |
| **SSL Handshake / Cert Chain** | `nstrace -mode SSLKEYLOG` + `show ssl certKey` + `show ssl vserver <name>` |
| **Backend Flaps / 5xx Errors** | `/var/log/notice.log` + `/var/log/httperror.log` + `/var/log/httperror-vpn.log` |
| **Slowness / Drops / High CPU** | `nsconmsg -K /var/nslog/newnslog -s totaled -d statns` + `nstrace` |
| **Crash / Core / Reboot** | `/var/core/` + `/var/crash/` + `/var/log/messages` + `/var/log/savecore.log` |
| **LAS / License Activation** | `/nsconfig/license/.laslicinfo` + `/var/log/license.log` + `/var/log/ctxslsboc.log` |
| **NITRO API / Console Polling** | `/var/log/nitro.log` + `/nsconfig/admautoreg.state` |
| **BLX (Linux NetScaler)** | `/etc/blx/blx.conf` + `/root/.blx/blx-mode` + `/var/log/blx-boot.log` + `systemctl status blx` |
| **SDX (SVM + XenServer Dom0)** | SVM: `/var/mps/log/initsvm.log`, `/var/mps/mpsdb/xen.csv`, `/var/log/ProdlicSDK*.log`<br>Dom0: `cat /proc/mdstat`, `xl list`, `xl dmesg`, `/var/log/xensource.log`, `/var/log/SMlog` |
| **Console (ADM) DB / CVE / Sync** | `/var/mps/log/postgresql-*.log`, `pgxl_node_client.py.log`, `DbCorruptionCheck.log`, `mps_inventory.log`, `cve_version_check.log`, `nstelemetry.log` |
| **Console Agent / Cloud Tunnel** | `/var/mps/log/mps_cloudagent.log`, `agent_self_healing.log`, `register_agent_cloud.py.log`, `/var/sdc/log/sdc.log`, `nstelemetry.log` |

### 3. Live `nsconmsg` Telemetry Power Commands (FreeBSD Shell)
```bash
# Watch live HA transitions, interface flaps, and entity UP/DOWN events
nsconmsg -d event

# Watch live kernel/PE console messages, memory exhaustion, and hardware warnings
nsconmsg -d consmsg

# Summarize all error/drop counters across the current newnslog
nsconmsg -K /var/nslog/newnslog -s totaled -d statns | grep -iE 'err|drop|fail|limit'

# Find the exact monitor probe reason why a backend server went DOWN
nsconmsg -K /var/nslog/newnslog -s ConLb=10.20.1.10 -d oldconmsg
```

### 4. SSL / TLS Tracing & Decryption (`nstrace` Golden Rule)
1. **Enable SSL key logging (NetScaler CLI):**
   ```text
   set ns param -sslkey ALL
   ```
2. **Start filtered trace with keys (NetScaler CLI):**
   ```text
   start nstrace -size 0 -mode SSLKEYLOG -filter "CONNECTION.IP.EQ(192.168.1.100)"
   ```
   *(Or from FreeBSD shell: `nstrace.sh -sz 0 -m LINK -f 'CONNECTION.IP.EQ(192.168.1.100)'`)*
3. **Reproduce the issue**, then stop: `stop nstrace`
4. **Extract keys (FreeBSD shell):** `cat /var/nstrace/ssl_key.log > /var/tmp/sslkeys.log`
5. **Decrypt in 1 command on the analysis server:**
   ```bash
   pcap-inject sslkeys.log nstrace1.cap
   ```
   *(Produces `nstrace1.pcapng` with keys embedded—opens pre-decrypted in Wireshark.)*

**Common SSL Failure Clues:**
* `SSL Alert - Handshake Failure`: TLS version or cipher suite mismatch between client and vServer (or SNIP and backend).
* `Certificate verify failed` / `Unknown CA`: Missing intermediate link (`link ssl certKey <leaf> <intermediate>`), wrong CN/SAN, or expired cert.
* `SSL_ERROR_RX_MALFORMED_HELLO`: Non-TLS traffic hitting an SSL vServer or mismatched protocol.

### 5. Load Balancing, Monitors & Performance Triage (CLI)
```text
show lb vserver <name>
show service <name> -detail          # Check State, Current Conns, Avg TTFB, and last monitor response
show serviceGroup <name>             # Verify member states & bound monitors
show lb monitor <name>               # Check interval, downTime, respCode, and secure flag
show persistence <policy>
stat ssl                             # High handshake latency = CPU choking on SSL offload
show system internal conns           # Connection table utilization
```

### 6. Citrix Gateway / ICA Proxy Packet Flow (Wireshark Checklist)
Follow the launch in exact order to pinpoint the failing hop:
1. **DNS Resolution:** `dns && udp.port == 53`
2. **Client → Gateway TCP/TLS:** `tcp.port == 443 || tls`
3. **Authentication (LDAP / Kerberos / SAML):** `cat /tmp/aaad.debug` | Wireshark: `ldap || tcp.port == 389 || tcp.port == 636 || kerberos`
4. **SSO to StoreFront:** `http contains "SAML" || http`
5. **Resource Enumeration (StoreFront ↔ DDC XML):** `xml || (http && ip.addr == <DDC_IP>)`
6. **ICA File Launch:** `http contains ".ica" || http.request.uri contains "launch"`
7. **HDX / EDT Session (Gateway SNIP → VDA):**
   * ICA: `tcp.port == 1494`
   * Session Reliability (CGP): `tcp.port == 2598`
   * EDT (DTLS/UDP): `udp.port == 443`

**Secure Access Client Log Paths:**
* **Windows:** `%ProgramData%\Citrix\Secure Access Client\Logs`
* **macOS:** `/Library/Logs/Citrix/Secure Access Client/`
* **Linux:** `/var/log/citrix/secure-access-client/`

### 7. GSLB Quick Triage (CLI & Wireshark)
* **Key Ports:** DNS (`UDP/TCP 53`), MEP (`TCP 3011` plaintext / `TCP 3009` SSL), Monitors (`TCP 80/443`).
* **CLI Checks:** `show gslb site` (verify MEP State `UP`) | `show gslb service` | `show gslb monitor` | `show gslb vserver`
* **Wireshark Filters:** `dns && ip.addr == <ADNS_IP>` | `tcp.port == 3011 || tcp.port == 3009`

### 8. Platform-Specific Live Checks (BLX, SDX, Console, Agent, MPX)
* **MPX Hardware (FreeBSD Shell):** `ipmitool sensor list` | `ipmitool sel elist | tail -n 20` | `smartctl -a /dev/ada0`
* **BLX (Linux Shell):** `systemctl status blx` | `cat /etc/blx/blx.conf` | `cat /root/.blx/blx-mode` | `tail -n 50 /var/log/blx-boot.log`
* **SDX (Dom0 Shell):** `cat /proc/mdstat` (RAID) | `xl list` (running VPXs) | `xl dmesg | grep -iE 'err|panic|mce'` | `df -alT`
* **Console / ADM (Shell):** `ps auxw | grep -iE 'mps_|postgres|redis|nstelemetry'` | `tail -n 30 /var/mps/log/mps_inventory.log` | `tail -n 30 /var/mps/log/nstelemetry.log`
* **Console Agent (Shell):** `tail -n 40 /var/mps/log/mps_cloudagent.log` | `tail -n 30 /var/sdc/log/sdc.log` | `cat /etc/ntp.conf /etc/resolv.conf`

---
*Crafted & Maintained by Brahma Datt — Built for NetScaler Frontline & Escalation Engineers.*
