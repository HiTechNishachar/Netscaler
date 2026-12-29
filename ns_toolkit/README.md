# `ns_toolkit/` — NetScaler Analysis Toolkit (`v3.6`)

![Version](https://img.shields.io/badge/version-3.6--v5-0ea5e9?style=flat-square)
![Safety](https://img.shields.io/badge/customer%20files-100%25%20read--only-16a34a?style=flat-square)
![Platform](https://img.shields.io/badge/platform-FreeBSD%20%7C%20Linux-6366f1?style=flat-square)
![Tests](https://img.shields.io/badge/self--tests-160%2F160%20PASS-16a34a?style=flat-square)

**A beginner-friendly guide to every command in `ns_toolkit/` — told as one real case from start to finish.**

> **Golden Rule (100% Read-Only):** This toolkit **never** unzips `.gz`/`.tgz` files in place and **never** edits customer data. Compressed logs are read straight into RAM (`zgrep`/`zcat`), temporary files live in `/tmp`, and every saved report goes into one clean folder: `<CASE_NUM>_triage/`.

---

## New Here? Start With Just 4 Commands

If you have a live ticket open right now and want results in 60 seconds, skip the rest and run this:

```bash
# 1. Jump into your case folder on the analysis server
cs 101988420

# 2. Let the toolkit scan everything and build one WinSCP-ready folder
nsdeep -q

# 3. (Optional) Running manual checks next? Record your whole session to plain text
rec
#    ...run any follow-up commands you want; type 'rec stop' or 'exit' when done...

# 4. Download ONE folder over WinSCP:
#    /upload/ftp/101988420/101988420_triage/
```

**Three handy lifelines you can type anytime:**
* **`<command> -h`** — Instant plain-English help for any command (example: `nsdiff -h`, `nsgw -h`).
* **`nsusage [topic]`** — Built-in offline guide right in your terminal (`workflow`, `triage`, `adc`, `mps`, `logs`, `pcap`).
* **`lcsh [topic]`** — Copy-paste **live NetScaler 14.1** commands for customer bridge calls (`ports`, `base`, `gw`, `pipes`, `scripts`, `trace`, `qol`, `hw`).

---

## A Day in the Life: One Case, From Panic to Proof

Instead of handing you an alphabetical wall of commands, let's walk through **one realistic Friday P1 case** in 7 short chapters. By the end, you will know what every tool does — and then see how **`nsdeep`** runs the whole playbook for you in one shot.

> **The Ticket (`Case 101988420`):**
> *"After last week's maintenance, external users can't launch Citrix apps through NetScaler Gateway (internal users work fine!), our Billing VIP keeps resetting connections and throwing 503s, GSLB failed over weirdly, and NetScaler Console still shows an old CVE even though we upgraded. Also, we swear nothing changed!"*
>
> **What the customer uploaded to `/upload/ftp/101988420/`:**
> Two ADC HA bundles (`Primary` + `Secondary`), a NetScaler Console (`.mps`) bundle, a Console Agent bundle, an SDX bundle, a Full Backup from last month, and a packet capture (`nstrace1.cap` + `sslkeys.log`).

```text
  [1. Arrive] -> [2. Map It] -> [3. Usual Suspects] -> [4. GW vs CVAD]
                                                              |
  [WinSCP Folder] <- [Finale: nsdeep] <- [7. PCAPs] <- [6. Console/SDX] <- [5. Triage & Logs]
```

---

### Chapter 1: Walk Into the Case Folder
*You SSH into the analysis server. Before digging, you need to land in the right folder, safely unpack anything still zipped, and see what the toolkit detects.*

| Command | What It Does in Plain English |
| :--- | :--- |
| **`cs 101988420`** | Jumps straight to `/upload/ftp/101988420` (no typing long paths). |
| **`nsunpack <archive> [dest]`** | Safely extracts `.tgz`/`.tar.gz`/`.tar.bz2`/`.tar.xz`/`.tar`/`.zip` — blocks unsafe `..` or leading-`/` paths first and leaves the original archive untouched. |
| **`ll` / `lr` / `llr`** | Quick views: `ll` (`ls -lah`), `lr` (recursive list), `llr` (ASCII folder tree). *(Also adds `..` and `...` shortcuts to move up folders.)* |
| **`nsctx`** *(add `-r` to refresh)* | Shows what the **Smart File Detector** sees right now: bundle type, linked sibling folders, `ns.conf`/`showcmds.txt` paths, and where reports save. |
| **`nsroot`** | Deep inside `var/log/`? Jumps you straight back to the top of the bundle. |
| **`ff <name>`** | Finds files by name recursively (case-insensitive, e.g., `ff laslicinfo`). |
| **`ft <text>`** | Searches text inside files recursively (skips binary junk, e.g., `ft 10.20.1.50`). |
| **`json <file>`** *(alias: `jsonv`)* | Pretty-prints JSON files in color with `jq` (when installed). |
| **`nsredact <in> [out]`** | Makes a share-safe copy under `/tmp` with consistent placeholders (`<IP_1>`, `<IP_2>`) and `<REDACTED>` secrets/passwords/JWTs. Never overwrites the input or writes inside a customer bundle. |
| **`rec`** *(`status` / `stop`)* | Starts a clean plain-text session transcript saved to `06_session_rec.txt`. Disables the 500-line pager while recording and auto-stops after 2 hours idle or when you `cd` out. |
| **`<cmd>; alert`** | Rings the terminal bell and prints `[DONE]` or `[FAIL]` when a slow command finishes. |

---

### Chapter 2: Meet the Appliance & Catch "Nothing Changed"
*You `cd` into the Primary ADC folder. First ask three basic questions: What box is this? What IPs talk to each other? And did someone actually change something?*

> **One Shortcut to Remember:** Add **`-a`** to `nsips`, `nslist`, `nscerts`, `nstls`, `nsgslb`, `nsaudit`, or `nsgw` to compare **all** configs found in the bundle (Saved, Running, `.0`, pre-upgrade `NS*`, and Admin Partitions). Identical configs collapse automatically — add **`-A`** to print every single one, **`-c <file>`** for one file, **`-C`** for a picker, or **`-p <partition>`** for a specific Admin Partition.

* **`sysinfo`** — Prints the appliance's **ID card**: platform (`VPX`, `VPX-on-SDX`, `MPX`, `BLX`, `SDX`, `Console`, `Agent`, or `Backup`), firmware build, serial/Host ID, HA state, **FIPS / HSM status** (with safety reminder on FIPS boxes), Admin Partitions, clock/timezone + NTP servers, uptime, CPUs, and RAM.
* **`nsips`** — Maps NSIP/SNIPs, VIPs, and backend servers + ports straight from `ns.conf` (handles spaces in names and IPv6).
  * `nsips Billing` — Traces `CS -> LB -> ServiceGroup -> Backend IPs:Ports` and prints a ready-to-paste Wireshark filter.
  * `nsips -w Billing` — Prints **only** the Wireshark filter.
  * `nsips -v [filter]` — VIPs only. `nsips -s` — SNIPs, VLANs, NetProfiles, and static routes.
* **`nslist`** — Lists all Virtual Servers (`-v`), Services (`-s`), and ServiceGroups (`-g`) with member counts in auto-sized aligned tables.
  * `nslist <name>` *(or `-d <name>`)* — Zooms into one object: config, bindings, SSL, and live `State:` from `showcmds.txt`.
* **`nsdiff`** — The **"nothing changed" truth serum**. Ignores noisy implicit defaults in `ns_running_config.conf` and checks real Saved vs. Changed timestamps.
  * `nsdiff` — Interactive 2-step config picker.
  * `nsdiff -q` — 1-line unsaved-drift check.
  * `nsdiff -f` — Full diff (Saved vs. Running + `ns.conf.0` / pre-upgrade `NS*` history; also works on Full Backups).
  * `nsdiff <dirA/> <dirB/>` — Compares `ns.conf` across two different bundles.
* **`nscfg [pattern]`** — Steps through `nsconfig/ns.conf*` files one by one, or greps across all of them when given a search pattern.

*In our story:* `sysinfo` confirms `NS14.1` non-FIPS Primary in `CST`, `nsips Billing` maps the frontend VIP to its backend pool, and `nsdiff -q` catches an unsaved change the customer forgot to mention.

---

### Chapter 3: Check the Usual Suspects
*Before reading thousands of log lines, rule out the classic silent killers: expired certs, weak TLS, expiring licenses, broken HA, GSLB sync errors, or upgrade blockers.*

* **`nscerts`** — Audits SSL certificates, walks intermediate chains (even names with spaces), and separates **bound** expired certs (`[CRITICAL]`) from **unused** old ones (`[WARNING]`). On Full Backups, it automatically runs **offline `openssl`** to catch expired certs, SHA-1, missing files, and cert-to-key mismatches.
  * Flags: `-e` (expired only + where they're bound), `-b [name]` (all chains & bindings), `<name>` (one cert).
* **`nstls [filter]`** *(alias: `nscerts -t`)* — Shows the **real, effective TLS versions & ciphers** for every SSL object in an aligned table (live `showcmds.txt` → bound `-sslProfile` → default profile → legacy inline defaults).
* **`nslic`** — Audits live license status (`show ns license*` + `show ns laslicense` `DaysToExpiration`), decodes `.laslicinfo` JSON and LAS JWT expiry dates, checks `las_cert.pem` expiry, flags legacy `.lic` files, and catches LAS expiry auto-reboot messages.
* **`nsha`** — Checks HA node state, `syncFailures`, `sync_batch_status.log`, SSH key permissions (when key-auth is used), and distinguishes a real heartbeat/link drop from a pegged-PE recovery or peer re-init flood.
* **`nsgslb [filter]`** — Checks GSLB sites, vServers, services, `gslb_running_config.conf`, `show gslb site` (MEP `UP`/`DOWN`), and `show gslb syncStatus`.
* **`nsaudit [path/to/ns.conf]`** — Runs a deep static check on `ns.conf` or backups (no runtime logs required). Focus on one slice with `--upgrade`, `--bindings`, `--aaa`, or `--backup` *(alias: `--network`)*.

<details>
<summary><b>Click to see everything <code>nsaudit</code> checks under the hood</b></summary>

* **`--upgrade`:** Classic policy upgrade blockers, deprecated 14.1 commands, duplicate `af_collector_rest_` analytics-profile loops, empty `certKey ""` passphrases/KEK traps, legacy `.lic` blockers, and weak TLS flags.
* **`--bindings`:** Active SSL VIPs with no cert bound, `-SNICert` with no default fallback cert, missing `nsconfig/ssl/` files, empty LBs, broken CS action/default-LB targets, reuse killers (`-usip YES` + `-sp ON`), and redirect traps.
* **`--aaa`:** nFactor flows, dead-end empty `policylabel`s, plaintext LDAP (port 389), SAML missing signing cert or `relaystateRule`, missing STA servers, `LoginSchema` XML checks, DTLS, and Admin 2FA posture.
* **`--backup` / `--network`:** USIP without PBR, `STAYSECONDARY`/`STAYPRIMARY`, `haMonitor OFF`, `ZebOS.conf`, `ntp.conf`, KEK keys, and Full-Backup restore keys (`.F1.key`, `.F2.key`, `.skf`).
* **`--scorecard`:** Emits machine-readable `CRIT|`/`WARN|` lines (used internally by `nstriage`).

</details>

*In our story:* `nscerts -e` spots an unused old cert (`[WARNING]`), `nsgslb` catches a remote site MEP `DOWN`, and `nsaudit --upgrade` checks for leftover classic policies.

---

### Chapter 4: Stop the Gateway vs. Citrix Ping-Pong
*The ticket says internal Citrix launches work, but external Gateway launches fail. Time to prove which side owns the problem.*

* **`nsgw`** *(alias: `nscvad`)* — Runs an 8-section boundary check from user login all the way to the VDA:
  1. **Gateway config:** VIPs, Session Actions (`storefrontUrl`, `ssoDomain`, `SSO`, `ICAProxy`), StoreFront backends, SNIPs, `nextHopServer` traps, Backend DTLS 1.2, and Referer-only `sessionPolicy` gaps.
  2. **STA servers:** Configured `-staServer` bindings vs. live `UP`/`DOWN` status.
  3. **Certificates:** Gateway, AAA, StoreFront, and SAML certs + chains (live or offline `openssl` on Full Backups).
  4. **Auth & clock:** nFactor, LDAP, SAML, `LoginSchema` XMLs, and `ntpd.log*` clock jumps.
  5. **5-stage launch logs:** Auth → StoreFront SSO/5xx (separate from normal NTLM 401/403) → STA → ICA/VDA/EDT (separating real reconnect drops from harmless `Skip Code [143]`) → Monitor flaps *(plus `vpndebug.log*`, `portaltheme.log`, `ns-sftrust.cert`, and captured `aaad.debug`)*.
  6. **Clear Verdict:** Splits NetScaler-side blockers vs. CVAD/network indicators.
  7. **Proof Pack:** Pre-filled live 14.1 checks, `nstrace` command, and SNIP Wireshark filters.
  8. **Handoff Note:** Ready-to-paste summary for the CVAD team.

  *Common usage:* `nsgw -s` saves `07_gw_cvad_report.txt`. Add a username or IP (`nscvad alice`) to trace just one user.

---

### Chapter 5: Run the Auto-Detectors & Dig Into Logs
*Now you want two things: catch any known escalation trap in one second, and pull clean evidence from the logs.*

#### The Big Three Automated Checks
* **`nsfp`** *(`--scorecard` for machine-readable output)* — Fast, single-pass scanner for **known high-signal escalation fingerprints** (cached inside `nsdeep` so it only scans once).
* **`nstriage`** — Runs the full silent-killer health check (disk, cores, RAM sizing, IPMI/SMART, licensing, HA drift, SSL, DOWN entities, NTP blindness, `nsfp`, and telemetry verdict), prints an **Executive Scorecard** with `[COVERAGE]` and `[TELEMETRY]`, and saves `01_nstriage_report.txt`.
  * `nstriage -q` — Phase 1 only (~5 seconds).
  * `nstriage -f` — Phase 1 + fast `nsshow -f`.
  * `nstriage` — Phase 1 + full `nsshow`.
* **`nsshow`** *(`-f` fast | `--noprompt`)* — Safely runs the analysis server's built-in `show` script with the right flags for the detected bundle (blocks `-gz`/graphs, hides Python `SyntaxWarning` noise, auto-`cd`s for SDX, guards renamed Console folders, and lets you press `s` to skip a slow check) → saves `02_show_triage.txt`.

#### Security & Performance
* **`nssec`** — 7-part security and threat hunt tuned to avoid false alarms on stock NetScaler/Console files: suspicious processes & reverse shells, webshells/`LogonPoint/a`, cron/SSH persistence, local admins & weak TLS, SSH/GUI logins + risky CLI commands, Gateway brute-force/shell-injection/Citrix Bleed/WAF counts, and `bash.log*`/`sh.log*`, `signedexe.log` & `httpaccess*.log*`.
* **`nsperf [filter]`** *(or `nsperf --grafana`)* — Compact offline `newnslog` counter check (queries `.ppe.0` only on 14.1, runs `setime` first to confirm appliance clock, highlights licensing, Reset-9222 desync, GSLB RPC mismatch, port-alloc failures, L2 flaps, TCP retransmits, and SSL drops). `--grafana` prints a ready-to-paste `ns 2ts` import command.

<details>
<summary><b>Click to see all fingerprints inside <code>nsfp</code> (B1–B15 + extras)</b></summary>

* **Keys & Config Loops:** `B1` (0-byte `.nshostuuid`/`.F1.key`/`.F2.key`, empty `certKey ""`, KEK errors), `B3` (`>20 af_collector_rest_` / `-transport rest` loops).
* **Crashes, Resets & Daemons:** `B2` (loopback closed-port RST-199 storm), MPRD `nsconfigd` sig11 + `nsnetsvc` sig6 crash loop, `portAllocFailed` vs. harmless `PORT-ALLOC-EXCEED` spam.
* **Cloud & HA:** `B4` (Azure `mcevf` PCI bus swap + peer re-init flood), `B5` (AWS `cloud-ha-daemon` `PIP→ENI` flip & SigV4 `AuthFailure`), `B6` (ISSU `start ns migration` with no `-syncvlan`).
* **SDX & Console:** `B7` (factory `svm.conf` `ifconfi`/missing `169.254.0.10`), `B8` (1-Mbps LAS throttle: `New THPT Limit: 1` / `platformLicensedThroughput = 1`), `B9` (OOS Sig A real VPX vs. Sig B `127.0.0.1:5555` fake OOS + `force_stop`), `B10` (port-80 NITRO deadlock + `errorcode 1125`), `B11` (disabled `NSConsoleAssetDelivery.json`).
* **Gateway, Security & Time:** `B12` (`LOGIN_FAILED` shell-injection, `LogonPoint/a`, `INDEX:`), `B13` (GUI >8 MB backup HTTP 500), `B14` (OAuth state Base64 decode failure), `B15` (`APPFW_SCHEMA_VALUE_INCORRECT` + `wafProtection`), `C6` (NTP silent-blindness: `ntpd -c /etc/ntp.conf` / `reftime=(no time)`), LAS expiry auto-reboot, and SAML wrong `authnProfile` owner.

</details>

#### Raw Log & System Hunters *(100% unfiltered; auto-page if >500 lines)*
| Command | What It Pulls |
| :--- | :--- |
| **`nslg [pattern]`** | Step through `var/log/ns.log*` newest-first, or `zgrep` all of them. |
| **`nstime '<pattern>'`** | Search `ns.log*`, `messages*`, `notice.log*`, and `nitro.log*` at the same time. |
| **`nsnotice [filter]`** | Backend monitor `UP`/`DOWN` flaps (`notice.log*` + `nsumond.log`). |
| **`nshttp [filter]`** | HTTP 5xx errors from `httperror.log*` and `httperror-vpn.log*`. |
| **`nsauth [filter]`** | AAA, SAML, LDAP, OAuth/OIDC, `LOGIN`, and EPA events (`ns.log*`). |
| **`nsvpn [filter]`** | SSLVPN, STA, ICA, and `VPN_` lines (`ns.log*`, `nsvpn.log*`, newest `vpndebug.log*`). |
| **`nswaf [filter]`** | `APPFW_*` and `BOT_*` blocks (`ns.log*`). |
| **`nsapi [filter]`** | NITRO API logins and JSON `errorcode`/ERROR entries (`nitro.log*`). |
| **`nscrashes`** | Core/crash dumps (incl. nested MPX cores), `UNO_*.txt`, `core_not_uploaded.out`, `nsaaad` hang vs. crash, DIMM continuity, `fstat` top FDs, and RAID BBU. |
| **`nsboot`** | True kernel boot/upgrade/rollback timeline, dirty `fsck.log`, NMI/`savecore`, Pitboss watchdogs, and BLX `blx-boot.log`. |
| **`nsps [pattern]`** | View or search the process table (`ps-alux*` / `ps-aux*`). |
| **`nsroute [pattern]`** | View or search the routing table (`netstat-rn.out` or SDX Dom0 `ip-route.out`). |
| **`nsoffline`** | Dump pre-extracted HA/entity events from `offline_analysis/event_newnslog*`. |
| **`allnewnslog [mode] [T]`** | Run `nsconmsg -d <mode> [-T <sec>] -s disptime=1` across every `newnslog*` folder (default: `event`). |

---

### Chapter 6: Check the Other Appliances (Console, Agent & SDX)
*NetScaler Console still flags an old CVE, and you want to verify HA parity across Primary and Secondary — plus inspect Console, Agent, and SDX.*

* **`nsmatch [IP | CVE] [-s]`** — Puts **all** bundles in the case side by side. It aligns clocks/timezones, checks **HA Config Parity** (`IN SYNC`/`DRIFTED`) + RPC `-secure` mismatches, compares ADC actual build vs. Console `ns.csv` (proving stale CVEs!), summarizes API pollers, and correlates ADC `nitro.log*` ↔ Console/Agent logs. Add **`-s`** to save `00_cross_bundle_match.txt`.
* **`mpshealth`** — Disk partitions, Top 15 biggest PostgreSQL tables (or disk hogs), key daemons (idle Postgres collapsed), HA, cores, and `NSConsoleAssetDelivery.json`. On **SDX**, adds `svm.conf`, `xen.csv`/`xen_health`, IPMI/SEL, SR-IOV VFs, and Dom0 RAID/`df-alT`/QAT/`xensource`.
* **`mpsdb [filter]`** — PostgreSQL, PGXL, Redis, and `DbCorruptionCheck.log` audit.
* **`mpstelem [filter]`** — Telemetry/CallHome upload verdict, token, log size, proxy/TLS errors, and `lstream.log*`/`nsulfd.log*` (also checks ADC `.callhome.conf`, `callhome*.log*`, `admparam.conf`, and `var/mastools/logs/`).
* **`mpslic [filter]`** — License/LAS CSVs (human-readable `token_exp`, raw JWT blobs hidden), `lmstat.out`, Cloud Connect, `ProdlicSDK*.log*`, 1-Mbps SDX throttle, port-80 deadlock, and `errorcode 1125`.
* **`mpsinv [filter]`** — Inventory/NITRO polling errors, **OOS Classifier** (real VPX vs. fake `127.0.0.1:5555`), `action=force_stop` callers, AppFlow drops, and linked `.provisioning`/`.stylebooks` errors.
* **`mpscve [CVE | IP]`** — Checks `show --adm cve`, `cve_*.log*`, and `ns.csv` sync freshness to spot stale-inventory false positives.
* **`mpsagent [filter]`** — Agent DNS/NTP, Cloud tunnel & proxy (`407`/`502`/`503`/mTLS), `mps_cloudagent.log*`, self-healing/upgrade, and `sdc.log*`.
* **`mpslg <pattern>`** — Searches across **all** MPS, SDC, ULFD, sibling, and SDX Dom0 logs in one read-only `zgrep`.

---

### Chapter 7: Decode TCP Resets & Decrypt Packet Captures
*Finally, you grab `nstrace1.cap` and `sslkeys.log` to prove why the Billing VIP is resetting flows.*

* **`nsreset`** — Turns confusing TCP RST window numbers into plain English:
  * `nsreset 9222` — Looks up a NetScaler reset code (`8196–10062`), or search by keyword (`nsreset desync`).
  * `nsreset 2360832` — Auto-divides scaled Wireshark windows (e.g., `2360832 / 256 = 9222`)!
  * `nsreset -p nstrace1.cap [filter]` — Scans a capture via `tshark`, separates normal peer `Win=0`/OS windows from NetScaler codes, and tallies counts + sample flows.
  * `nsreset -l` — Lists the full reset code table.
* **`pcap-inject <keys> <in.pcap> [out.pcapng]`** — Embeds TLS master secrets into a `.pcapng` via `editcap` so Wireshark opens it pre-decrypted.
* **`pcap-sni <file>`** / **`pcap-http <file>`** — Exports TLS SNI hostnames or HTTP requests as CSV via `tshark`.
* **`pcap-conv <file>`** / **`pcap-endp <file>`** — Prints TCP conversation and IP endpoint summaries via `tshark`.
* **`pcapinfo`** / **`pcapmerge`** / **`pcap-ssl`** — Quick aliases for `capinfos`, `mergecap -w`, and `editcap --inject-secrets tls` (loaded when those tools exist).

---

## The Finale: Skip Chapters 2–6 With One Command (`nsdeep`)

Once you understand the pieces, you almost never have to run them manually. **`nsdeep` auto-detects what the customer uploaded, runs the right commands in the right order** (caching `nsfp` and `show --classic` once per node so nothing scans twice), and builds **one WinSCP-ready folder**:

| Command | When to Use It |
| :--- | :--- |
| **`nsdeep -q`** | **Everyday / live-call mode:** Runs `nstriage`, fast `nsshow -f`, inventory (`03_`), smart-deduped logs (`04_`, active + `.0`), config diff (`05_`), and auto-adds `07_` on Gateway bundles. |
| **`nsdeep`** | **Full deep dive:** Same clean layout, upgraded to full `nsshow`, 5 rotated logs, and 50k raw dedup ceiling. *(Re-running overwrites `01_`–`05_` safely and leaves your `06_session_rec.txt` untouched.)* |
| **`nsdeep -a -q`** | **Case-root batch mode:** Skips the picker, runs on **every** extracted bundle (ignoring `Old/`), and auto-creates `00_CASE_SUMMARY.txt` + `00_cross_bundle_match.txt`. |
| **`nsdeep -q -t 'Dec 24 12:0[0-5]'`** | Appends a targeted cross-log time slice right into `04_recent_logs.txt`. |

### Your WinSCP Folder (And Exact Reading Order)
```text
/upload/ftp/101988420/101988420_triage/
├── 101988420_00_CASE_SUMMARY.txt          # Read #1 (multi-node): 1-page combined Scorecards & HA/build digest
├── 101988420_00_cross_bundle_match.txt    # Read #2 (multi-node): Clocks, HA parity, RPC -secure & 2-way logs
└── P-10.10.1.10-24Dec2026_12_00/
    ├── ..._01_nstriage_report.txt         # Read #3: Jump straight to [EXECUTIVE SCORECARD] at the bottom
    ├── ..._07_gw_cvad_report.txt          # Read #4 (Gateway only): Verdict + ready-to-paste CVAD handoff
    ├── ..._03_system_inventory.txt        # Read #5: Line-numbered TOC -> nsaudit, cached nsfp, nsips, nstls...
    ├── ..._04_recent_logs.txt             # Read #6: Line-numbered TOC -> Smart-Dedup scorecards & timelines
    ├── ..._02_show_triage.txt             # Read #7: Raw server 'show' output (skipped on Backups/ns.conf)
    ├── ..._05_config_diff.txt             # Read #8: Saved vs. Running + ns.conf.0 / NS* upgrade history
    └── ..._06_session_rec.txt             # Your manual 'rec' transcript (never overwritten by nsdeep)
```

---

## What the Smart File Detector Recognizes

You never pass a `--type` flag — the detector checks in this exact order:

| Order | Type | Key Clues It Looks For | Files `nsdeep` Creates |
| :---: | :--- | :--- | :--- |
| **1** | **SDX** (`SDX`) | `SDX/Management_Service_*`, `initsvm.log`, `xen.csv`, `etc/sdx-inventory`, or isolated `bug-report-*` | `01`, `02`, `03`, `04` |
| **2** | **Console Agent** (`ADM_AGENT`) | `mpsconfig/.lmp/agent`, `mps_cloudagent.log*`, `agent_self_healing.log*`, `register_agent_cloud*` | `01`, `02`, `03`, `04` |
| **3** | **Console / ADM** (`ADM`) | `adm_db_schema_dump.sql`, `admsysinfo_console.log*`, or `var/mps/mpsdb/*.csv` *(auto-links `.provisioning` & `.stylebooks`)* | `01`, `02`, `03`, `04` |
| **4** | **BLX Linux** (`BLX`) | `etc/blx/blx.conf`, `root/.blx/blx-mode`, or `var/log/blx-boot.log` | `01`, `02`, `03`, `04`, `05` *(+ `07` if GW)* |
| **5** | **Full Backup** (`BACKUP_FULL`) | `nsbackup.txt` + `nsconfig/ns.conf` + (`ssl/` or `license/` or backup level `2`/`3`) | `01`, `03`, `05` *(+ `07` if GW)* |
| **6** | **Basic Backup** (`BACKUP_BASIC`) | `nsbackup.txt` + `nsconfig/ns.conf` (no `ssl/` or `license/`) | `01`, `03` *(+ `07` if GW)* |
| **7** | **ADC** (`ADC`) | `nsconfig/ns.conf` or `var/nslog/` *(labels `VPX`, `VPX-on-SDX`, or `MPX` in `sysinfo`)* | `01`, `02`, `03`, `04`, `05` *(+ `07` if GW)* |
| **8** | **Standalone `ns.conf`** (`NSCONF`) | Standalone `ns.conf` / `*.conf` with `#NS`/`#BLX` header or NetScaler commands | `01`, `03` *(+ `07` if GW)* |

---

## 10 Quick Recipes (Copy & Paste)

```bash
# 1. Gateway vs. CVAD ("works internally, fails externally"):
nsgw -s && nscvad <username_or_ip>

# 2. P1 crash, reboot, or HA failover (with 5-min log window):
nsdeep -a -q -t 'Dec 24 12:0[0-5]'
nsfp && nscrashes && nsboot && nsha && nsperf

# 3. "Nothing changed" or post-upgrade breakage:
nsmatch && nsdiff collector_P_old/ collector_P_new/
nsdiff -q && nsdiff -f && nsaudit --upgrade && nsfp

# 4. VIP / backend 503s and SSL/TLS audit:
nsips "Prod Portal" && nslist -d "Prod Portal" && nsnotice "Prod Portal"
nscerts -e && nstls && nsaudit --bindings

# 5. GSLB site or MEP down:
nsgslb && nsperf && nstriage -q

# 6. Console stale CVE, DB bloat, port-80 deadlock, or offline Agent:
nsmatch -s
nsfp && mpshealth && mpsdb && mpslic && mpsinv <adc_ip> && mpscve <CVE_or_IP>
mpsagent <adc_ip> && mpstelem

# 7. SDX hardware, svm.conf, 1-Mbps LAS throttle & XenServer Dom0:
nsfp && sysinfo && mpshealth && mpslic && mpsinv && nstriage -q

# 8. Backup-only or standalone ns.conf:
nsdeep -q && nsaudit && nsfp && nscerts && nstls && nslic && nsdiff -f

# 9. Security threat hunt:
nssec && nsfp

# 10. TCP reset decode & encrypted packet capture:
nsreset -p nstrace1.cap && nsips -w <vip> && pcap-inject sslkeys.log nstrace1.cap && pcap-http nstrace1.pcapng
```

---

## Install, Update, Team Sharing & Self-Tests

```bash
# Owner one-time install:
mkdir -p ~/.ns_toolkit
cp bashrc_loader.sh ~/.bashrc
cp load_toolkit.sh [0-9][0-9]_*.sh ns_dryrun_test.sh ~/.ns_toolkit/
chmod 711 ~ && chmod -R go-w,a+rX ~/.ns_toolkit && chmod 600 ~/.bashrc
source ~/.bashrc && nscheck

# Pull updates from GitHub (validates syntax/LF/mktemp + anti-lockout BEFORE replacing):
nsupdate                   # or: nsupdate --with-bashrc
nsreload -q                # reload modules in an open shell (alias: csh)

# Team sharing (default-restricted; owner authorizes first, colleague adds 1 line — zero files copied):
allow <colleague_username> 72h       # alias for: nsaccess allow <user> [perm|24h|72h|7d|<N>h|<N>m]
nsaccess status                      # also: nsaccess rm <user> | open [hrs] | close | log
# Colleague adds this single line to their ~/.bashrc:
source /home/<owner_username>/.ns_toolkit/load_toolkit.sh

# Clean up old toolkit backups & >24h /tmp/ns_* leftovers (dry-run by default; FreeBSD -mmin +1440 safe):
nsclean                    # add -f to delete, --prune-logs to drop rotated logs >30d

# Run the full 160-check self-test suite (quiet mode, safe on FreeBSD):
nscheck
timeout 180 bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt </dev/null >/dev/null 2>&1
echo "EXIT=$?"
grep -nE '^\[(FAIL|SKIP)\]|DRY-RUN SUMMARY' ~/ns_dryrun_report.txt
# Expected: EXIT=0 and DRY-RUN SUMMARY: PASS=160 | FAIL=0 | SKIP=0
```

---

## Which File Holds What?

`load_toolkit.sh` loads every `[0-9][0-9]_*.sh` file automatically in numeric order:

| File | What's Inside |
| :--- | :--- |
| **`bashrc_loader.sh`** | Personal `~/.bashrc` setup (colors, 50k history, safe `scp`/WinSCP guard, calls `load_toolkit.sh`). |
| **`load_toolkit.sh`** | Shareable default-restricted loader + `nsreload`, `nscheck`, `nsupdate`, `nsaccess`/`allow`, `nsclean` + rotating banner. |
| **`00_core.sh`** | Smart File Detector, WinSCP router, smart log deduplicator, 500-line pager, tab completion + `cs`, `ff`, `ft`, `json`, `alert`, `nsctx`, `nsroot`, `rec`, `nsredact`, `nsunpack`. |
| **`10_adc_tools.sh`** | `sysinfo`, `nsips`, `nslist`, `nsha`, `nsgslb`, `nslic`, `nsdiff`, `nscerts`, `nstls`, `nssec`, `nsreset`, `nsperf`, dynamic pipe-table formatter, raw log hunters, `allnewnslog`, and `pcap-*`. |
| **`15_config_audit.sh`** | `nsaudit` (static `ns.conf`, L2 & Backup auditor). |
| **`18_gw_cvad.sh`** | `nsgw` / `nscvad` (Gateway ↔ CVAD boundary investigator). |
| **`20_mps_tools.sh`** | `mpshealth`, `mpsagent`, `mpstelem`, `mpsdb`, `mpslic`, `mpsinv`, `mpscve`, `mpslg`, `nsmatch`. |
| **`30_triage_engine.sh`** | `nsshow`, `nsfp`, `nstriage`, `nsdeep` (with `_NS_NO_TTY=1` quiet hook for automated runs). |
| **`90_help.sh`** | `nsusage [topic]` (offline guide) & `lcsh [topic]` (live NetScaler 14.1 cheat sheet). |
| **`ns_dryrun_test.sh`** | Automated 16-phase (Phases 0–15), **160-check** self-test suite. |
| **`.gitignore`** | Excludes `.owners`, `.access_allow`, `.access_open_until`, `.usage_logs/`, `bin/`, and local test/backup files. |

<details>
<summary><b>Contributor Rules (FreeBSD Safety)</b></summary>

1. **Unix LF line endings only** (zero Windows `\r`).
2. **FreeBSD `mktemp`:** Keep `XXXXXX` at the very end (`mktemp "/tmp/ns_foo.XXXXXX"`).
3. **FreeBSD `find`:** Use `-mmin +1440` instead of `-mtime +0` (on FreeBSD, `-mtime +0` matches files older than **0 seconds**, not 24 hours).
4. **Portable `sed`/`awk`:** Use `sed -E` (no GNU `\+`), avoid `{m,n}` in `awk`, avoid GNU `awk` `/.../i`, and prefix heavy log pipelines with `LC_ALL=C`.
5. **Never break `nscheck`:** Avoid trailing `\` line continuations.
6. **Never touch customer files:** Read `.gz` in RAM and write temp files only to `/tmp`.
7. **Clean up helpers & spinners:** `unset -f` local helper functions and call `_ns_spin_stop` on `Ctrl+C`.
8. **Module naming:** Name new modules `[0-9][0-9]_<name>.sh` so `load_toolkit.sh`, `nscheck`, and `nsupdate` discover them automatically.

</details>
