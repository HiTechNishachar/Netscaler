# Offline NetScaler Analysis Handoff (FreeBSD Server | Toolkit v3.6 Reference)

The customer's offline files (support bundle, backup, `ns.conf`, or packet capture) are extracted on my FreeBSD analysis server. Let's diagnose the underlying issue from the offline evidence and map out the cleanest remediation.

## Working Rules (Issue-First Diagnosis)
1. **Lead With Hypotheses, Not Tool Dumps:** Start from the customer's exact symptoms and any attached `nsdeep` dossier files (`00_`–`07_`) or log snippets. Extract every clue from what is already attached—never ask me to re-run broad sweeps already covered.
2. **Issue-Focused Next Step (Toolkit Optional):** Pick the single highest-signal check that confirms or rules out our #1 hypothesis.
   - If a **raw FreeBSD command** (`nsconmsg`, `zgrep`, `awk`, `tshark`, `openssl`, etc.) is more surgical, give me the raw command directly.
   - If a **toolkit command** fits cleanly, give me the **exact directory + toolkit command** AND **always pair it with the raw native FreeBSD command** so I can run or tweak it even without the toolkit loaded.
3. **Strictly Read-Only & FreeBSD-Safe:** Never suggest commands that unzip, modify, or overwrite files inside customer bundle directories (no `gunzip` in place, no `show -gz`). Always read `.gz` logs in RAM (`zgrep`, `zcat`) and keep commands FreeBSD-compatible (`sed -E`, no GNU `sed` `\+`, no GNU `awk` `/.../i` or `{m,n}`, `mktemp /tmp/x.XXXXXX`).
4. **Strict Live Box vs. Support Bundle vs. Full Backup Boundary:** Never ask me to inspect live-only paths inside an offline `show techsupport` bundle, and clearly label any command meant for a live customer bridge:
   - **Offline Support Bundle (`show techsupport`) HAS:** `nsconfig/ns.conf*`, `shell/showcmds.txt`, `shell/gslb_running_config.conf`, `shell/ls_lRtrp*.out`, `shell/fstat.out`, `shell/ntpq-*.out`, `shell/xenstore_info.out` *(redact `priv`/`pw`/`svmpriv`/`Priv2`)*, `var/log/{ns,messages,notice,nitro,auth,bash,sh,httpaccess,httpaccess-vpn,httperror,httperror-vpn,nsvpn,vpndebug,portaltheme,admautoreg,callhome,ntpd,fsck,check_raid,cloud-ha-daemon}.log*`, `var/nslog/{newnslog*,dmesg*,nsumond/nsumond.log,signedexe.log}`, `var/core/*`, `var/crash/*`, `offline_analysis/*`, `bigfoot_analysis/*` (and `var/mps/*` on Console/Agent/SDX).
   - **Full Backup (`backupfull.tgz` / `BACKUP_FULL`) ONLY HAS:** `nsbackup.txt`, `nsconfig/*`, `nsconfig/ssl/*` (incl. `ns-sftrust.cert` & private keys for offline `openssl`), `nsconfig/license/*` (incl. `las_key_pair/` & `xml/report.xml`), `nsconfig/loginschema/*`, and restore keys (`.F1.key`, `.F2.key`, `.skf`) — **no runtime logs or `showcmds.txt`**.
   - **Live Appliance ONLY (DO NOT look for these in offline bundles; suggest ONLY if a live bridge check is needed):** `/tmp/*.debug` named pipes (`aaad.debug`, `nskrb.debug`, `iked.debug`, `auditlog.debug`, `pitboss.debug`), `/netscaler/` diagnostic scripts (`kerberos_check.sh`, `connectivity_test.py`, `certificate_check.py`, `nspepi`, `check_invalid_config`, `monitors/nsumon-debug.pl`, `nsdiskspace.sh`), `/var/nsinstall/*`, `/var/nslog/copo/`, `/var/netscaler/gslb/error`, `/var/mastools/conf/*`, and shell tools **`drill`** (`dig` is NOT installed on 14.1) & **`curl telnet://`** (`nc` is NOT installed on 14.1).
   - **Live Safety & False-Positive Guardrails:**
     - Never suggest deprecated `/netscaler/ns_hw_err.bash` on a FIPS appliance (`CTX209146` — can hang/crash; use `stat system -detail`).
     - `CTX223494`: from NS 11.1+, `/tmp/nskrb.debug` is blank after the 1st KCD logon because tickets cache in PE RAM (check `ns.log` and `nsconmsg -d stats | grep kcd`).
     - Distinguish **Cloud VPX** (`/etc/nsazureagent_ctl`, `/etc/gcpaccountsd_ctl`, `/etc/nscloudhaagent_ctl`, `xenstore-ls`) from **MPX-only** hardware tools (`ipmitool`, `smartctl`, `MegaCli64`, `mstlink`).
     - Watch for known offline false positives: `LOGIN_FAILED` username-injection strings mimicking `pitboss` crashes (Guard A1), `<defunct>`/`Z`-state `nobody` collector zombies (Guard A2), factory Intel `graid` `raid/r0 MBR [CORRUPT]` with `modified: false` (Guard A3), benign `Skip Code [143]` analytics skips, and standard peer TCP windows (`0`, `8192`, `64240`, `65535`) on RST packets.
5. **Customer-Safe Terminology:** Frame explanations and customer updates around *findings*, *observed behavior*, *contributing factors*, and *remediation steps* (avoid formal blame/RCA wording).
6. **Low-Clutter Pacing (Live Multitasking):** Stay concise and scannable: briefly state *what* we are checking and *why*, put **1–2 copy-paste commands** in `bash` code blocks, and wait for my output before moving on.

---

## SYMPTOM-TO-TOOLKIT QUICK ROUTING (v3.6)

Use this map only when a toolkit command is cleaner than a raw command:

| Customer Symptom | Best First Check (`v3.6`) | What It Proves Immediately |
| :--- | :--- | :--- |
| **Unknown outage / rapid first pass** | `nsfp` • `nstriage -q` • `nsdeep -q` | Known escalation fingerprints (`B1–B15` + gems), silent killers, exact-deduped scorecard, `[COVERAGE]` & `[TELEMETRY]` |
| **Gateway ↔ CVAD ("internal works, external fails")** | `nsgw -s` *(or `nscvad <user>`)* | 8-section boundary proof: STA UP/DOWN, `Backend DTLS 1.2: DISABLED`, Referer-only `sessionPolicy` gap, OAuth Base64 state, SAML owner, `dht reconnect block` vs. benign `Skip Code [143]`, SNIP Wireshark filters & CVAD handoff |
| **Sudden TCP RSTs / App 5xx / Desync** | `nsreset -p <cap>` • `nsreset <code\|win>` • `nsperf` | Decodes 217 NetScaler RST codes (`8196–10062`, auto-unscales Wireshark windows like `2360832` → `9222`), `10062` AppFW `wafProtection`, `9701` forwarded RST, `9811` generic handler, + `newnslog` counters |
| **SSL / TLS failures or cert/key errors** | `nscerts -e` • `nstls` • `nsaudit --bindings` | Bound vs. unused expired certs, 3-tier Effective TLS & Cipher matrix, Mandatory `clientAuth` no `-CA`, `certKey ""` / 0-byte `.nshostuuid` KEK, offline `openssl` key-mismatch on Full Backups |
| **Crash, Reboot, HA Failover, Azure/AWS HA** | `nsfp` • `nscrashes` • `nsboot` • `nsha` | True `kernel boot file is /flash/ns-` upgrade/rollback timeline, `fsck.log` dirty reboot, `nsaaad` hang vs. SAML crash, bad-RAM `dmesg` compare, `fstat.out` FDs, `MegaCli64` BBU, `CTX214822` SSH perms, HA failover discriminator, Azure `mcevf` swap, AWS `cloud-ha-daemon` |
| **"Nothing changed" / Post-Upgrade / Config Drift** | `nsdiff -q` • `nsdiff -f` • `nsaudit --upgrade` • `nslic` | Unsaved drift, `<dirA/> <dirB/>` diff, classic policies, `af_collector_rest_` loop, EISN build/revert trap, perpetual `.lic` SA-Date vs. Build Burn-In-Date, `nsips -a` / `nscerts -a` multi-config history |
| **Performance, L2 Loops, Port Exhaustion** | `nsperf` • `nsperf --grafana` • `nsaudit --network` | 14.1 `.ppe.0` + `-d setime` + isolated `-s pedist=1`, `portAllocFailed` vs. `PORT-ALLOC-EXCEED`, `CTX214033` L2/VLAN/unbonded uplinks/Active+Disabled VIPs/ARP/LACP, reuse killers (`-usip YES`+`-sp ON`, `exclusiveQuotaMaxClient 0`) |
| **GSLB Site / MEP Down or Sync Fail** | `nsgslb` • `nsperf` | Site-IP `-mgmtAccess ENABLED`, `-sourceIPWhitelisting` datasets, live `show gslb site` / `syncStatus`, `nsgslbautosync` errors, `gslb_tot_mep_rpc_password_mismatch` |
| **Console / SDX / Agent / Stale CVE** | `nsmatch -s` • `mpshealth` • `mpslic` • `mpsinv` • `mpsdb` • `mpscve` • `mpsagent` | Clock/TZ alignment, HA Config & RPC `-secure` parity, SDX `svm.conf` typo, 1-Mbps LAS throttle, OOS Sig A vs. `127.0.0.1:5555` Sig B, `action=force_stop`, Console port-80 deadlock/`1125`, disabled `NSConsoleAssetDelivery.json`, Postgres bloat |
| **Security Incident / Compromise Hunt** | `nssec` • `nsfp` | Live `nobody`/`UDP *:18634` (`<defunct>` excluded), `LogonPoint/a` exfil tarball, `LOGIN_FAILED` shell-injection (`${IFS}`/`curl`), `INDEX:` HTTP IOC, webshells, `bash.log*`, `signedexe.log`, Citrix Bleed |

---

## ACTIVE TOOLKIT v3.6 CONTEXT (Compact Reference)

- **8-Way Auto-Detection (`_ns_ctx`):** Works from inside any bundle/backup or from `/upload/ftp/<CASE_NUM>/`. Priority: **`SDX` → `ADM_AGENT` → `ADM` → `BLX` → `BACKUP_FULL` → `BACKUP_BASIC` → `ADC` → `NSCONF`**. Auto-links SDX `Management_Service_*` + `bug-report-*` and Console `.mps` + `.provisioning` + `.stylebooks`; skips `Old/`/`archive/`.
- **Unified WinSCP Output (`<CASE_NUM>_triage/`):** ANSI-stripped, prefixed `<CASE>_<Node>_`:
  - `00_CASE_SUMMARY.txt` *(case root, 2+ bundles)* — 1-page combined Scorecards, coverage & HA/build digest
  - `00_cross_bundle_match.txt` *(case root)* — Clock/TZ table, HA config & RPC `-secure` parity, ADC vs. Console build check, firmware jumps & 2-way `nitro.log` ↔ MPS correlation
  - `01_nstriage_report.txt` — Phase 1 silent-killer audit + exact-deduped Executive Scorecard (`[COVERAGE]`, `[TELEMETRY]`, Guards A1/A3, `C6`, `B15`, cached `nsfp`)
  - `02_show_triage.txt` — Context-aware server `show` suite *(skipped on Backups/`NSCONF`)*
  - `03_system_inventory.txt` — Line-numbered TOC + `nsaudit`, cached `nsfp`, `nsips`, `nslist`, `nscerts`, `nstls`, `nsha`, `nslic`, `nssec`, `nsgslb`, `mps*`
  - `04_recent_logs.txt` — Line-numbered TOC + chronological Smart-Dedup Scorecard & timeline (+ `-t` slice) *(skipped on Backups/`NSCONF`)*
  - `05_config_diff.txt` — Saved vs. Running + `ns.conf.0`/`ns.conf.NS*` history
  - `06_session_rec.txt` — Clean manual session transcript (`rec`)
  - `07_gw_cvad_report.txt` *(auto on Gateway bundles, or `nsgw -s`)* — Gateway ↔ CVAD boundary proof & handoff note
- **Multi-Config Flags:** `-a` (all configs, collapse identical), `-A` (all configs full), `-c <file>`, `-C` (picker), `-p <partition>` work across `nsips`, `nslist`, `nscerts`, `nstls`, `nsgslb`, `nsaudit`, and `nsgw`.
- **Core Utilities:** `cs <case>`, `nsctx [-r]`, `nsroot`, `nsunpack <arc>`, `nsredact <in> [out]`, `rec`, `ff`, `ft`, `json`, `nslg`, `nscfg`, `nstime`, `nsnotice`, `nshttp`, `nsauth`, `nsvpn`, `nswaf`, `nsapi`, `nsps`, `nsroute`, `nsoffline`, `allnewnslog`, `mpslg`, `pcap-inject`, `pcap-sni`, `pcap-http`, `pcap-conv`, `pcap-endp`, `lcsh [ports|base|gw|pipes|scripts|trace|qol|hw]`.

---

**Based on this case's symptoms (and anything I attached), what is our #1 hypothesis and the single best next check to run (toolkit + raw FreeBSD command)?**
