# NetScaler Offline Analysis & Triage Toolkit (`v3.6-v9`)

> **Welcome!** If you have ever stared at `/upload/ftp/<case_number>` filled with six 500 MB `.tar.gz` archives, nested SDX folders inside SDX folders, cryptic `newnslog` counters, and an urgent customer waiting on a bridge—this toolkit was built for you.

It is a **100% read-only, collision-proof** diagnostic and AI-ready reporting suite built for **FreeBSD 12.2+** and **Linux** support analysis servers. Whether today is your very first week in NetScaler Support or you are a seasoned Escalation Engineer, this guide walks you through everything step by step—like a teammate sitting right next to you.

---

## Table of Contents

1. [The Story: 2:00 AM on a Sev-1 Bridge (Why This Exists)](#1-the-story-200-am-on-a-sev-1-bridge-why-this-exists)
2. [First-Time Setup (3 Minutes, Copy-Paste)](#2-first-time-setup-3-minutes-copy-paste)
3. [Your First 60 Seconds on Any Case (The Beginner's Golden Path)](#3-your-first-60-seconds-on-any-case-the-beginners-golden-path)
4. [Understanding the Universal Picker (How Menus Work)](#4-understanding-the-universal-picker-how-menus-work)
5. [Real-World Scenario Playbooks (Step-by-Step Use Cases)](#5-real-world-scenario-playbooks-step-by-step-use-cases)
   * [Scenario A: The Multi-SDX + Hosted VPX Monster Case](#scenario-a-the-multi-sdx--hosted-vpx-monster-case)
   * [Scenario B: "Everything Failed Over at 14:02!" (HA Split-Brain / Crash)](#scenario-b-everything-failed-over-at-1402-ha-split-brain--crash)
   * [Scenario C: "Users Can't Launch Citrix Desktops!" (Gateway / StoreFront / STA / nFactor)](#scenario-c-users-cant-launch-citrix-desktops-gateway--storefront--sta--nfactor)
   * [Scenario D: Pre-Upgrade Health Check or Standalone `ns.conf` Review](#scenario-d-pre-upgrade-health-check-or-standalone-nsconf-review)
   * [Scenario E: NetScaler Console (ADM) or Agent Telemetry / DB Issues](#scenario-e-netscaler-console-adm-or-agent-telemetry--db-issues)
   * [Scenario F: "Why Did NetScaler Reset My TCP Connection?" (PCAP & RST Codes)](#scenario-f-why-did-netscaler-reset-my-tcp-connection-pcap--rst-codes)
   * [Scenario G: Preparing Reports for Gemini / AI (Under the 10-File Limit & Redacted)](#scenario-g-preparing-reports-for-gemini--ai-under-the-10-file-limit--redacted)
6. [Complete Command & Every-Flag Dictionary (Explained Simply)](#6-complete-command--every-flag-dictionary-explained-simply)
   * [6.1 Case Navigation, Extraction, Master Triage & AI Consolidation](#61-case-navigation-extraction-master-triage--ai-consolidation)
   * [6.2 NetScaler ADC, BLX, Config Audit & Gateway Commands](#62-netscaler-adc-blx-config-audit--gateway-commands)
   * [6.3 SDX (SVM + XenServer Dom0) & NetScaler Console / Agent Commands](#63-sdx-svm--xenserver-dom0--netscaler-console--agent-commands)
   * [6.4 PCAP, Log Search, Redaction & Shell Helpers](#64-pcap-log-search-redaction--shell-helpers)
   * [6.5 Toolkit Admin, Self-Checks & Shared-Server Access Control](#65-toolkit-admin-self-checks--shared-server-access-control)
7. [What Gets Created? (Tour of the `<CASE>_triage/` Folder)](#7-what-gets-created-tour-of-the-case_triage-folder)
8. [Safety Net: Why You Cannot Break Customer Data](#8-safety-net-why-you-cannot-break-customer-data)
9. [Repository File Map & Running the 166-Check Self-Test](#9-repository-file-map--running-the-166-check-self-test)

---

## 1. The Story: 2:00 AM on a Sev-1 Bridge (Why This Exists)

Picture a classic Friday night case—let's call it **Case `101973297`**.

A banking customer uploads **six** support bundles totaling **2.6 GB**:
* Two older SDX appliance snapshots taken at `19:17` (`SDX_10.200.150.14_...` and `SDX_10.200.150.16_...`)
* Two newer SDX appliance snapshots taken at `19:24` and `19:33`
* Two standalone VPX HA pair bundles (`support_primary.tgz` for `.65` and `support_secondary.tgz` for `.66`)

### What used to go wrong (the old manual way):
1. **The Extraction Trap:** You ran a standard `tar -xzf` or server `extract` on the two SDX files. Because *every* SDX bundle unpacks into a folder literally named `SDX/`, the second archive overwrote and mixed its files straight into the first one!
2. **The Russian-Doll Problem:** Opening `SDX/` didn't even give you logs—it gave you *more* compressed files: `Management_Service_*.tar.gz` (the SVM), `xen_*.tar.bz2` (XenServer Dom0), and `ns_*.tgz` (abbreviated hosted VPX bundles).
3. **The Bigfoot Ghost:** Meanwhile, the analysis server's background **Bigfoot** auto-extractor woke up and started unpacking those inner files on its own—creating bizarre double-nested `SDX/SDX/Management_Service_*` folders while you were still typing.
4. **The Manual Slog:** You had to `cd` into 8 different folders, decompress `.gz` and `.bz2` logs by hand, grep for HA failovers, check SSL expiry, run `nsconmsg` commands against `newnslog`, diff two 40,000-line `ns.conf` files, and copy-paste outputs into Notepad.
5. **The AI Upload Wall:** When you finally generated clean text reports for every node, you ended up with **28 separate `.txt` files**—and Gemini / AI tools refused to accept more than **10 files at once**.

### What happens now with `v3.6-v9`:
You log into the server and type **one command**:

```bash
nsgo 101973297
```

Here is what the toolkit quietly does for you over the next ~60 seconds:
1. **Jumps** straight into `/upload/ftp/101973297`.
2. **Checks free disk space** and inspects every archive for unsafe paths.
3. **Smart-extracts** each outer archive into its own isolated folder, sees which inner archives Bigfoot already unpacked (and skips them so zero work is duplicated!), unwraps any remaining inner SVM, XenServer Dom0, and hosted VPX archives cleanly without `SDX/SDX/` double-nesting, and **automatically skips the two older `19:17` snapshots** so you only analyze fresh data.
4. **Detects all 8 bundle types automatically** (SDX, ADC, BLX, Console, Console Agent, Full Backup, Basic Backup, or raw `ns.conf`).
5. **Deduplicates redundant bundles:** It notices `.65` and `.66` exist *both* as abbreviated VPXs inside the SDX archive and as full `support_primary`/`support_secondary` bundles—so it skips the abbreviated duplicates while keeping unique hosted VPXs (`.63` and `.64`)!
6. **Runs parallel triage workers** across all latest/unique nodes, scanning for **15+ known escalation bug fingerprints**, HA drift, crashes, hardware/Dom0 errors, SSL issues, and config anomalies.
7. **Pairs true HA peers** (`.65 <-> .66` and `.63 <-> .64`) via `add ha node` in `ns.conf`—never accidentally diffing `.63` against `.65`.
8. **Consolidates everything** into `<CASE>_triage/consolidated/`—producing **7 neat, Table-of-Contents-indexed files** (well under Gemini's 10-file limit!) ready for a single drag-and-drop in WinSCP.

Customer archives touched or modified? **Zero.** Stress level? **Zero.**

---

## 2. First-Time Setup (3 Minutes, Copy-Paste)

Log into your FreeBSD or Linux analysis server over SSH and run these four steps once:

```bash
# Step 1: Create your toolkit directory and shared audit-log folder
mkdir -p ~/.ns_toolkit ~/.ns_toolkit/.usage_logs

# Step 2: Extract the toolkit zip into ~/.ns_toolkit
unzip -o ns_toolkit_complete_v3.6-v9.zip -d ~/.ns_toolkit

# Step 3: Lock down safe permissions (required on shared servers)
chmod -R go-w,a+rX ~/.ns_toolkit
chmod 1733 ~/.ns_toolkit/.usage_logs

# Step 4: Load it now (and optionally auto-load it every time you SSH in)
source ~/.ns_toolkit/load_toolkit.sh
nscheck
```

If you want the toolkit to load automatically every time you open an SSH session, run this **once**:

```bash
grep -q "ns_toolkit/load_toolkit.sh" ~/.bashrc 2>/dev/null || cat ~/.ns_toolkit/bashrc_loader.sh >> ~/.bashrc
```

> **How do I know it worked?**
> Right after `source ~/.ns_toolkit/load_toolkit.sh`, you will see a clean startup banner showing the quick-command grid, and `nscheck` will print green `[OK]` checks across all 8 modules.

---

## 3. Your First 60 Seconds on Any Case (The Beginner's Golden Path)

You only ever need to remember **two ways** to work a case: **Express Mode** (1 command) or **Interactive Mode** (you pick step-by-step from menus).

### Way 1: Express Mode ("Do Everything Smartly for Me")

```bash
nsgo 101973297
```

Use this 90% of the time when a new case lands. It jumps to the case, extracts the latest archives, runs fast triage in parallel, and builds the `consolidated/` folder for WinSCP and AI analysis.

### Way 2: Interactive Mode ("Let Me Pick From Menus at Each Step")

```bash
cs 101973297        # 1. Jump to /upload/ftp/101973297
nsunpack            # 2. Popup menu: choose which archives to unpack (with progress bar)
nsdeep -q           # 3. Popup menu: choose which bundles to triage in Quick mode
nsnode              # 4. Popup menu: hop inside any bundle folder to poke around manually
rec                 # 5. (Optional) Record your manual commands cleanly into 06_session_rec.txt
nsmerge             # 6. Popup menu: pack reports into <=10 files inside consolidated/
```

> **Newbie Tip — Forgot a command?**
> * Type `nsusage` for the built-in interactive guidebook.
> * Add `-h` to **any** command (for example `nsdeep -h`, `nsunpack -h`, `nsaudit -h`, `nsgo -h`) to see plain-English examples right in your terminal.
> * Press **`Tab` twice** after any toolkit command—Bash tab-completion knows every flag and topic!

---

## 4. Understanding the Universal Picker (How Menus Work)

Whenever you run `nsunpack`, `nsdeep`, or `nsmerge` without telling it which specific bundle to use, the toolkit shows a numbered popup menu like this:

```text
================================================================================
 [NSDEEP CASE-ROOT PICKER -- FOUND 8 BUNDLES IN 101973297]
================================================================================
  [1] SDX_10.200.150.14_31Dec2026_19_17_16                         [SDX] [OLDER SNAPSHOT]
  [2] SDX_10.200.150.14_31Dec2026_19_24_09                         [SDX]
  [3] SDX_10.200.150.14_.../SDX/collector_abbr_S_10.200.150.63...  [ADC] [ADC-ABBR]
  [4] SDX_10.200.150.14_.../SDX/collector_abbr_S_10.200.150.65...  [ADC] [ABBR-DUP of 10.200.150.65]
  [5] SDX_10.200.150.16_31Dec2026_19_17_29                         [SDX] [OLDER SNAPSHOT]
  [6] SDX_10.200.150.16_31Dec2026_19_33_33                         [SDX]
  [7] support_primary/collector_P_10.200.150.65_31Dec2026_22_43    [ADC]
  [8] support_secondary/collector_S_10.200.150.66_31Dec2026_22_43  [ADC]
```

### What Do Those Badges Mean?
* **`[OLDER SNAPSHOT]`:** The customer uploaded two bundles from the *same* appliance IP at different times. This one is older.
* **`[ADC-ABBR]`:** An abbreviated VPX support bundle found *inside* an SDX bundle, and there is **no** separate full bundle for this IP—so you probably **do** want to scan it!
* **`[ABBR-DUP of <IP>]`:** An abbreviated VPX bundle inside an SDX archive, **but** the customer *also* uploaded a full `support_*` bundle for that exact same IP (`[7]`). Scanning both would be redundant!
* **`[NEW]` / `[INNER PENDING]` / `[EXTRACTED]`** *(shown in `nsunpack`)*:
  * `[NEW]` = Outer archive has not been extracted yet.
  * `[INNER PENDING]` = Outer folder exists, but inner Layer-2 SDX/VPX archives inside it still need unwrapping.
  * `[EXTRACTED]` = Already completely unpacked (by you or Bigfoot).

### Every Shortcut You Can Type at Any Picker Prompt

| What You Type | What It Selects | When to Use It |
| :--- | :--- | :--- |
| **`L`** | **Latest & Unique Full Bundles Only** (in the example above, automatically selects `2 3 6 7 8` and skips `1`, `4`, `5`!) | **Best choice** for messy multi-upload cases. |
| **`A`** | **All** listed items (`1` through `8`). | When you explicitly want before-and-after snapshots compared. |
| **`2 6 7 8`** *(or `2,6,7,8`)* | Only those exact item numbers. | Picking specific nodes. |
| **`2-4 7-8`** | Ranges! Selects `2, 3, 4` and `7, 8`. | Fast selection on large cases. |
| **`A -1 -5`** *(or just `-1 -5`)* | **Everything EXCEPT `1` and `5`**. | Much faster than typing 10 numbers when you only want to skip two! |
| **`N`** *(in `nsunpack`)* | All `[NEW]` and `[INNER PENDING]` archives (skips `[EXTRACTED]`). | Resuming extraction when a customer uploads one new file to an existing case. |
| **`q`** | Quit / cancel cleanly without running anything. | Changed your mind. |

---

## 5. Real-World Scenario Playbooks (Step-by-Step Use Cases)

### Scenario A: The Multi-SDX + Hosted VPX Monster Case
**Situation:** Customer uploaded two SDX `.tar.gz` bundles and two standalone VPX `.tgz` bundles. Bigfoot already partially unpacked one of the SDX folders into `SDX/SDX/Management_Service_*`.

```bash
# 1. Jump to the case and unpack only what Bigfoot hasn't finished yet (latest snapshots only)
cs 101973297
nsunpack -L

# 2. Run fast triage across all latest SDX + unique VPXs using 2 parallel CPU workers, plus consolidate
nsdeep -L -q -j 2 -c

# 3. Want to jump straight into SDX .14's SVM folder to check mpshealth or logs manually?
nsnode
# -> Pick the [SDX-SVM] number from the popup menu!

# 4. Run live SDX SVM + XenServer Dom0 checks inside that node
mpshealth           # Checks SVM processes, DB, disk, AND XenServer Dom0 (.bz2/.gz) logs
mpsinv              # Lists physical hardware, XenServer Dom0 version, and all hosted VPX VMs
mpslg "error|fail"  # Searches across both SVM and Dom0 logs in one sweep
```

---

### Scenario B: "Everything Failed Over at 14:02!" (HA Split-Brain / Crash)
**Situation:** Customer had an unexpected HA failover on Dec 24 around `14:02` and uploaded Primary (`collector_P_*`) and Secondary (`collector_S_*`) ADC bundles.

```bash
# 1. Unpack both bundles and run full triage WITH a targeted 10-minute cross-log time slice!
cs 102004411
nsunpack -a
nsdeep -a -t "Dec 24 14:0" -c
```
Now check `00_cross_bundle_match.txt` (or `00_CASE_OVERVIEW.txt` in `consolidated/`) first—it immediately tells you if clocks were skewed between Primary and Secondary, if `ns.conf` drifted, or if RPC `-secure` settings mismatched.

Want to investigate interactively inside Primary?
```bash
nsnode 1            # Hop into Primary ADC bundle
rec                 # Start recording everything you find into 06_session_rec.txt!
nsha                # Full HA state transition history, heartbeat drops, sync failures
nscrashes           # Core dumps, NSPPE crashes, kernel panics, signal 11/6 traces
nsboot              # Reboot timeline & unexpected power/watchdog resets
nsperf              # Offline newnslog CPU, memory, packet drops & counter spikes
nsdiff              # Side-by-side interactive diff between Primary and Secondary ns.conf
stoprec             # Stop recording
nsmerge -c          # Re-pack consolidated/ so your new 06_session_rec.txt is included!
```

---

### Scenario C: "Users Can't Launch Citrix Desktops!" (Gateway / StoreFront / STA / nFactor)
**Situation:** Users authenticate to NetScaler Gateway, see their icons (or fail mid-login), and ICA/HDX launches fail.

```bash
cs 102008899
nsunpack -L
nsnode 1            # Jump into the Gateway ADC bundle

# 1. Run the dedicated Gateway & CVAD analyzer
nsgw
```
`nsgw` automatically maps every `vpn vserver`, authentication/nFactor flow, SAML/LDAP/RADIUS server, StoreFront receiver profile, STA server health/ticket failure, session policy expression, and HDX/EDT drop counter!

```bash
# 2. Check AAA / SAML / LDAP / KCD bindings and active vs. orphaned policies
nsaudit --aaa

# 3. Inspect live auth/AAA reject events and SSL certificate chains
nssec               # aaad.debug / ns.log auth failures, EPA, SAML, LDAP errors
nsssl               # Expired certs, broken intermediate chains, weak TLS bindings
```

---

### Scenario D: Pre-Upgrade Health Check or Standalone `ns.conf` Review
**Situation:** Customer didn't even upload a full collector bundle—they just attached `ns.conf` (or a `BACKUP_FULL.tgz`) and asked: *"Are we safe to upgrade from 13.1 to 14.1?"*

Yes! The toolkit detects standalone `ns.conf` files (`NSCONF`) and backup archives (`BACKUP_FULL` / `BACKUP_BASIC`) natively:

```bash
cs 102009900
# Run upgrade-blocker & deprecated-syntax audit directly!
nsaudit --upgrade

# Check broken bindings, dangling server/service refs, and CTX214033 NSVLAN issues
nsaudit --bindings

# Or generate a clean downloadable dossier from just the ns.conf file
nsdeep -q -c
```

---

### Scenario E: NetScaler Console (ADM) or Agent Telemetry / DB Issues
**Situation:** Customer uploaded a `NetScaler_Console_*.tar.gz` bundle (which contains `.mps`, `.provisioning`, and `.stylebooks` sibling folders) or an Agent bundle.

```bash
cs 102011223
nsunpack -a         # Smart Layer-1 peek keeps NetScalerConsole/*.mps cleanly discoverable!
nsnode 1            # Automatically links sibling .provisioning and .stylebooks folders!
nsctx               # Verify linked Console roots

mpshealth           # Postgres DB health, queue backlogs, self-healing, disk & memory
mpsinv --meta       # Full inventory of managed ADCs, Agents, versions & reachability
mpstelem --meta     # Cloud agent registration, telemetry upload status & callhome logs
mpsdb               # Inspect offline MPS database CSV tables and schema errors
```

---

### Scenario F: "Why Did NetScaler Reset My TCP Connection?" (PCAP & RST Codes)
**Situation:** You see a mysterious NetScaler TCP `RST` packet in Wireshark with Window Size `9807` (or `0x264f`), or you have a `.cap` trace inside `var/nstrace/`.

```bash
# 1. Decode a single RST window code (accepts decimal or hex!)
nsreset 9807
nsreset 0x264f

# 2. Scan an entire packet capture and rank EVERY NetScaler RST code inside it!
nsreset -p var/nstrace/nstrace1.cap

# 3. Other built-in PCAP one-liners (powered by tshark / capinfos):
pcapinfo var/nstrace/nstrace1.cap       # Capture duration, packet count, throughput
pcap-conv var/nstrace/nstrace1.cap      # Top TCP conversations
pcap-http var/nstrace/nstrace1.cap      # Extract HTTP requests as clean CSV
```

---

### Scenario G: Preparing Reports for Gemini / AI (Under the 10-File Limit & Redacted)
**Situation:** You scanned 12 bundles in a mega-case (producing ~55 `.txt` files), some logs are huge, and you also need a **customer-redacted** copy (no real IPs, passwords, or JWTs) to share externally.

```bash
# Run nsmerge with Latest filter, Slim mode (skips raw 02_show_triage dumps), and Redaction:
nsmerge -L --slim --redact
```
* If `<= 9` latest nodes remain, `nsmerge` creates **1 file per bundle + `00_CASE_OVERVIEW.txt`** (`<= 10` files total).
* If `>= 10` nodes remain, `nsmerge -a` / `-L` **automatically switches to Role-Grouped mode** (`00_CASE_OVERVIEW.txt` + `ALL_SDX.txt` + `ALL_ADC.txt` + `ALL_MPS.txt` = **4 files total**!) so you *never* exceed the 10-file upload cap.
* Every file in `consolidated/` gets a **2-level exact line-numbered Table of Contents** (so Gemini can jump straight to `Line 4120 | >>> SECTION: KNOWN ESCALATION FINGERPRINTS`) plus an **AI Case Manifest** at the top of `00_CASE_OVERVIEW.txt`.
* `consolidated_redacted/` gets a parallel set of files where every secret, `-passcrypt`, `NSC_` cookie, JWT, and IP address is masked consistently across *all* files (`10.200.150.65` becomes `<IP_1>` in every single file and filename!).

---

## 6. Complete Command & Every-Flag Dictionary (Explained Simply)

> **Convention:** Brackets `[like this]` mean optional. `<like this>` means replace with your own value (like a case number or filename).

---

### 6.1 Case Navigation, Extraction, Master Triage & AI Consolidation

#### `cs <case_number>`
Jumps straight to `/upload/ftp/<case_number>`.
* Example: `cs 101973297`

---

#### `nsgo [case_num_or_dir] [flags]`
**The 1-Command Express Pipeline.** Jumps to the case folder, unpacks archives, runs parallel `nsdeep` triage, and runs `nsmerge` consolidation.

| Flag | Plain-English Meaning |
| :--- | :--- |
| *(no flags)* | Uses smart defaults: `nsunpack -L` (latest archives) -> `nsdeep -L -q -j 2` (latest/unique nodes, quick mode, 2 parallel workers) -> `nsmerge -c -L`. |
| `-L`, `--latest` | **(Default)** Skip older duplicate timestamp archives and skip redundant SDX-embedded `collector_abbr_*` VPXs when a full bundle for that IP exists. |
| `-a`, `--all` | Process **every** archive and **every** bundle (including older snapshots and abbreviated duplicates). |
| `-f`, `--full` | Run **Full** deep `nsdeep` mode instead of `-q` Quick mode (scans up to 5 rotated logs and runs heavy `newnslog` counter checks). |
| `-j <N>`, `--jobs <N>` | Run `<N>` bundles in parallel during triage (default is `2`; try `-j 4` on big 8+ bundle cases). |
| `-t "<pattern>"`, `--time "<pattern>"` | Extract a targeted cross-log incident time slice matching `<pattern>` (e.g., `-t "Dec 31 19:2"`) into `04_recent_logs.txt`. |
| `--slim` | Pass `--slim` to `nsmerge` (omits bulky raw `02_show_triage.txt` from consolidated AI files while keeping `01_` scorecards and `03_`–`07_` reports). |
| `--redact` | Also generate IP- and secret-sanitized copies in `<CASE>_triage/consolidated_redacted/`. |
| `--no-merge` | Skip the final `nsmerge` step (only unpack and run `nsdeep`). |
| `-h`, `--help` | Show usage help and examples. |

---

#### `nsunpack [archive] [dest_dir] [flags]` *(Alias: `nsextract`)*
**Collision-Proof, Bigfoot-Aware 2-Layer Archive Extractor.** Checks disk space, rejects path traversal (`../`), shows a live `pv` progress bar, unwraps inner SDX/VPX tarballs without `SDX/SDX/` double-nesting, and skips inner folders Bigfoot already extracted.

| Flag | Plain-English Meaning |
| :--- | :--- |
| *(no arguments)* | Scans `$PWD`, labels archives `[NEW]`, `[INNER PENDING]`, `[EXTRACTED]`, or `[OLDER SNAPSHOT]`, and opens the interactive picker. |
| `<archive> [dest_dir]` | Unpack one specific `.tar.gz`, `.tgz`, `.tar.bz2`, `.tar.xz`, `.tar`, or `.zip` file (into `dest_dir` if given, or a safe `<stem>/` folder). |
| `-a`, `--all` | Non-interactive: unpack **all** `[NEW]` and `[INNER PENDING]` archives in the current directory. |
| `-L`, `--latest` | Non-interactive: unpack only the **latest** `[NEW]` / `[INNER PENDING]` snapshot per appliance IP (skips `[OLDER SNAPSHOT]`). |
| `-f`, `--force` | Force re-extraction even if the destination folder already looks `[EXTRACTED]`. |
| `--keep-inner` | Keep the duplicate inner Layer-2 `.tar.gz`/`.tar.bz2`/`.tgz` archive copy inside `SDX/` after unwrapping it (your outer customer archive is *always* kept untouched either way!). |
| `--no-nested` | Layer-1 only: extract the outer archive, do **not** unwrap inner SDX SVM / Dom0 / hosted VPX archives. |
| `-h`, `--help` | Show usage help and examples. |

---

#### `nsdeep [flags]`
**Master WinSCP Dossier Engine.** Works in two places:
* **Inside a bundle folder:** Runs immediately on that single bundle with zero prompts.
* **At a case root (`/upload/ftp/<case>`):** Discovers all extracted bundles (including Bigfoot depth-3 SDX SVMs, hosted `SDX/collector_*` VPXs, backups, and standalone `ns.conf` files) and opens the interactive picker (unless `-a` or `-L` is passed).

| Flag | Plain-English Meaning |
| :--- | :--- |
| *(no flags)* | Full deep dossier mode (interactive picker if at case root; immediate run if inside a bundle). During slow checks, press **`s`** to skip that single check without aborting! |
| `-q`, `--quick` | **Fast live-call mode (~15–30s per node):** Uses fast `nsshow -f` and scans active + `.0` logs only instead of 5 rotated generations. Start every live bridge call with `-q`! |
| `-L`, `--latest` | Non-interactive at case root: run on all **latest & unique full** bundles (skips `[OLDER SNAPSHOT]` and redundant `[ABBR-DUP]` VPXs). |
| `-a`, `--all` | Non-interactive at case root: run on **every** discovered bundle, then auto-run `nsmatch` and build `00_CASE_SUMMARY.txt`. |
| `-u`, `--unpack` | Auto-run `nsunpack` first before discovering bundles (combines cleanly with `-L`, e.g., `nsdeep -u -L -q -c`). |
| `-j <N>`, `--jobs <N>` | Run `<N>` nodes concurrently in parallel background workers (supports `-j 2` or `-j2`) with non-interleaved output. |
| `-c`, `--consolidate` | Automatically run `nsmerge` at the end to populate `<CASE>_triage/consolidated/`. |
| `-t "<pattern>"`, `--time "<pattern>"` | Append a cross-log incident time slice matching `<pattern>` (regex/timestamp like `'Dec 24 12:0[0-5]'`) to `04_recent_logs.txt`. |
| `-h`, `--help` | Show usage help and examples. |

---

#### `nsmerge [triage_dir] [flags]`
**AI & Gemini Report Consolidator.** Merges per-bundle `01_`..`07_` files into `<CASE>_triage/consolidated/` with an **AI Case Manifest**, **2-level exact line-numbered TOC**, and token estimates—leaving original files 100% untouched.

| Flag | Plain-English Meaning |
| :--- | :--- |
| *(no flags)* | Opens the **2-Step Interactive Menu**: Step 1 picks bundles (`1-4`, `A -1`, `L`, `Enter=ALL`); Step 2 picks layout (`[1] Per-Bundle`, `[2] Role-Grouped`, or `[3] Single-File`). |
| `-a`, `--all` | Non-interactive: merge all scanned bundles (uses Per-Bundle layout up to 9 nodes = `<=10` files; automatically switches to Role-Grouped at `>=10` nodes!). |
| `-L`, `--latest` | Non-interactive: merge only latest/unique node folders (skips older snapshots and redundant `-abbr` duplicates when full node exists). |
| `--per-bundle` | Force Layout `[1]`: `00_CASE_OVERVIEW.txt` + 1 `<NODE>_CONSOLIDATED.txt` per bundle. |
| `--group` | Force Layout `[2]`: `00_CASE_OVERVIEW.txt` + grouped `ALL_SDX`, `ALL_ADC`, `ALL_MPS`, `ALL_BACKUP` files (great for 10+ node cases). |
| `--single` | Force Layout `[3]`: 1 single `<CASE>_ALL_IN_ONE_CONSOLIDATED.txt` containing the entire case. |
| `--slim` | Omit bulky raw `02_show_triage.txt` dumps from consolidated outputs to save LLM context tokens (`01_` scorecard + `03_`–`07_` stay intact). |
| `--redact` | Also write stateful cross-file sanitized copies (masking all IPs, passwords, `-passcrypt`, JWTs, and `NSC_` cookies consistently across files and filenames) into `consolidated_redacted/`. |
| `-c`, `--clean` | Remove any older `*.txt` files inside `consolidated/` before writing fresh ones (automatic with `-a` and `-L`). |
| `-h`, `--help` | Show usage help and examples. |

---

#### `nsnode [target]` *(Alias: `nsjump`)*
**2-Keystroke Folder Jumper.** Stop typing `cd SDX_10.200.150.14_.../SDX/SDX/Management_Service_...`!

| Argument | Plain-English Meaning |
| :--- | :--- |
| *(no arguments)* | Opens a numbered popup listing `[R]` Case Root, `[T]` `<CASE>_triage/`, `[C]` `consolidated/`, and every bundle (splitting SDX bundles into direct `[SDX-SVM]` and `[SDX-DOM0]` jump targets!). Marks your current folder with `*`. |
| `<1..N>` | Jump straight to item `<N>` without opening the menu (e.g., `nsnode 2`). |
| `R` / `T` / `C` | Jump straight to **R**oot (`nsnode R`), **T**riage folder (`nsnode T`), or **C**onsolidated folder (`nsnode C`). |
| `-h`, `--help` | Show usage help. |

---

#### `nsctx` / `rec` / `stoprec`
* **`nsctx`**: Prints what bundle you are currently standing inside (`ADC`, `SDX`, `ADM`, `ADM_AGENT`, `BLX`, `BACKUP_FULL`, `BACKUP_BASIC`, or `NSCONF`), its linked SVM/Dom0 or Console sibling paths, `ns.conf` location, and triage output path.
* **`rec`**: Starts recording every manual command you type and its clean, ANSI-stripped output into `06_session_rec.txt` inside the active bundle's triage folder. Automatically stops after 2 hours of inactivity, or when you `cd` out of that bundle (even if you `cd` from an SDX parent into a nested VPX!).
* **`stoprec`**: Stops an active `rec` session immediately.

---

### 6.2 NetScaler ADC, BLX, Config Audit & Gateway Commands

#### `nstriage [-q]` & `nsfp [--scorecard]`
* **`nstriage`**: Runs the single-node executive health report right in your terminal (paged automatically if longer than 500 lines). Add **`-q`** / **`--quick`** for fast mode (active + `.0` logs only).
* **`nsfp`**: Scans the active bundle for **known escalation bug fingerprints (`B1`–`B15`)** and hidden diagnostic gems. Add **`--scorecard`** for a compact pass/hit summary table.

---

#### `nsaudit [flags]`
**Deep `ns.conf` Configuration Auditor.** Works inside ADC, BLX, Backups, or on a standalone `ns.conf` file. Distinguishes **active/reachable** policies from orphaned/bypassed policies so you don't chase false alarms!

| Flag | Plain-English Meaning |
| :--- | :--- |
| *(no flags)* | Run the standard high-signal configuration audit on the active `ns.conf`. |
| `-a`, `-A` | Run **ALL** audit modules (standard + upgrade blockers + bindings + AAA/KCD + backup checks). |
| `-c <file>`, `-C <file>` | Audit a specific custom `ns.conf` file path instead of the active bundle's default `ns.conf`. |
| `-p <partition>` | Audit a specific Admin Partition's `ns.conf` under `nsconfig/partitions/<partition>/`. |
| `--upgrade` | Check specifically for **firmware upgrade blockers**, deprecated Classic policy expressions (pe/pi), and syntax risks. |
| `--bindings` | Audit broken vserver/service/server bindings, missing monitors, orphan certs, and NSVLAN CTX214033 risks. |
| `--aaa` | Audit Authentication, AAA vservers, nFactor schemas, SAML IdP/SP settings, LDAP/RADIUS timeouts, and KCD delegation. |
| `--backup` | Validate backup archive completeness (`nsbackup.txt`, SSL keys/certs presence, license files). |
| `-h`, `--help` | Show usage help. |

---

#### `nsgw`
**NetScaler Gateway, StoreFront, STA, AAA & CVAD Triage.** No flags required (supports `-h`). Maps Gateway vservers, session policies, STA ticket errors, StoreFront probes, nFactor auth chains, and HDX/ICA drops.

---

#### `nsshow [filter | flags]`
**Offline `showcmds.txt` & Heavy Diagnostics Reader.**

| Argument / Flag | Plain-English Meaning |
| :--- | :--- |
| *(no arguments)* | Prints key `show` command summaries from `showcmds.txt`. |
| `"<filter>"` | Search and extract specific `show` command blocks matching `<filter>` (e.g., `nsshow "show ha node"` or `nsshow "vserver"`). |
| `-f` | **Fast summary mode:** skips slow offline `nsconmsg` processing over large `newnslog` archives. |
| `--cpu` | Run offline `newnslog` Packet Engine (PPE) & management CPU utilization analysis. |
| `--mem` | Run offline `newnslog` memory pool allocation & leak/exhaustion analysis. |
| `--nic` | Inspect NIC/interface stats, LACPD, CRC drops, link flaps, and throughput errors. |
| `-imall` | Deep hardware/interface/media diagnostics summary. |
| `-h`, `--help` | Show usage help. |

---

#### `nsperf [filter | flags]`
**Offline `newnslog` (`nsconmsg`) Performance & Drop Analyzer.**

| Argument / Flag | Plain-English Meaning |
| :--- | :--- |
| *(no arguments)* | Runs core offline `newnslog` performance, CPU, memory, SSL, and packet-drop rate checks (`-d stats` / `-d current` equivalents). |
| `"<filter>"` | Filter specific counter names (e.g., `nsperf "err_pkt"` or `nsperf "ssl_tot"`). |
| `-g`, `--grafana` | Dump time-series metrics / counter hints formatted for timeline plotting & `ns 2ts` correlation. |
| `-f` | Fast/light scan over the primary active `newnslog.ppe.0` only. |
| `-hc` | Focus strictly on high-signal nonzero **error / drop / failure** health counters (`err_*`, `*drop*`, `*fail*`). |
| `-h`, `--help` | Show usage help. |

---

#### Focused Single-Domain ADC Commands
* **`nsha`**: HA state history, heartbeat loss on interfaces, config sync failures, propagation timeouts.
* **`nsboot`**: Appliance boot history, FreeBSD/kernel messages, watchdog resets, unexpected power cycles.
* **`nscrashes`**: Scans `var/core/`, `var/crash/`, `ns.log*`, and `messages*` for `NSPPE` core dumps, stack traces, and crash timestamps.
* **`nssec`**: Authentication/AAA rejects (`aaad.debug`, `ns.log`), SAML assertion errors, EPA failures, IP reputation/WAF blocks.
* **`nsssl`**: Certificate expiry dates, missing intermediate CA links, SSL profile/cipher mismatches, hardware SSL card status.
* **`nslic`**: License files, Pooled/LAS (`.laslicinfo`) status, grace-period warnings, feature flags, throughput allocation.
* **`nsnet`**: NSIP/SNIP/VIP table, VLANs, NSVLAN, PBRs, routes, ARP/ND, LACP channels, and LLDP neighbors.
* **`nsdiff`**: Interactive popup menu to diff two `ns.conf` files (Saved vs. Running inside one bundle, or Node A vs. Node B across two bundles in a case).

---

#### `lcsh [topic]`
**Live NetScaler 14.1 Troubleshooting Cheat Sheet.** Need a command to paste into a customer's live SSH session during a call?

| Topic | What Cheat-Sheet Commands It Prints |
| :--- | :--- |
| `ports` | Required firewall ports for HA, RPC, MEP/GSLB, STA, LDAP, RADIUS, Console/ADM, LAS licensing. |
| `base` | Live `nsconmsg` real-time CPU, drops, HA, memory, and counter commands. |
| `gw` | Live `aaad.debug`, nFactor policy hits (`nsconmsg -d current -g pcb_hits`), STA & Gateway trace commands. |
| `pipes` | Shell `grep`/`awk` pipelines for live NetScaler `/var/log/ns.log` and `newnslog`. |
| `scripts` | Handy one-liner diagnostic loops for intermittent live issues. |
| `trace` | Safe `nstrace.sh` packet capture expressions (with SSL plain-text / capsslkeys options). |
| `qol` | Useful NetScaler CLI & FreeBSD shell tricks. |
| `hw` | MPX/SDX transceivers, SFP DOM levels, RAID/SSD, and NIC ring checks. |
| `all` | Print the entire cheat sheet. |

---

### 6.3 SDX (SVM + XenServer Dom0) & NetScaler Console / Agent Commands

| Command & Flags | Plain-English Meaning |
| :--- | :--- |
| **`mpshealth`** | Full health check for SDX (both SVM **and** linked XenServer Dom0, decompressing `.gz`/`.bz2`/`.xz` Dom0 logs automatically!) or NetScaler Console / Agent (Postgres DB, processes, disk, memory, self-healing). |
| **`mpsinv [--meta]`** | Inventory of physical SDX hardware, XenServer Dom0 host build, hosted VPX VMs (vCPU/RAM/NICs), or Console managed instances. Add **`--meta`** to include extended deployment/instance metadata tables. |
| **`mpsdb`** | Offline viewer for dumped `var/mps/mpsdb/*.csv` database tables and SQL/schema error logs. |
| **`mpstelem [--meta]`** | Cloud agent registration, LAS/telemetry connectivity, callhome status, and self-healing diagnostics. Add **`--meta`** for detailed registration & endpoint metadata. |
| **`mpslic`** | SDX / Console instance capacity, pooled license checkouts, LAS status, and expiration warnings. |
| **`mpslg [pattern]`** | Unified multi-generation log search across `var/mps/log/*` **and** XenServer Dom0 `var/log/*` (`.gz`/`.bz2`/`.xz`-aware). |
| **`nsmatch [-s]`** | Cross-bundle correlator across all bundles in a case: matches true HA peers via `add ha node`, checks HA config & RPC `-secure` parity, and checks clock/timezone skew across SDX SVM, Dom0, VPXs, and Console. Pass **`-s`** for a compact summary block. |

---

### 6.4 PCAP, Log Search, Redaction & Shell Helpers

| Command & Flags | Plain-English Meaning |
| :--- | :--- |
| **`nslg [pattern]`** | Searches active and rotated (`.gz`, `.bz2`, `.xz`) ADC logs (`ns.log`, `messages`, `boot.log`, `httpaccess`, etc.) safely without modifying files. |
| **`nsreset <code>`** | Decodes a NetScaler TCP RST window code (decimal like `9807` or hex like `0x264f`) into its exact internal cause. |
| **`nsreset -l`** | Lists the full table of known NetScaler RST codes and descriptions. |
| **`nsreset -p <file.cap>`** | Scans a PCAP file with `tshark`, extracts all NetScaler RST codes (IPv4 & IPv6), and prints a ranked frequency table with decoded meanings! |
| **`pcapinfo <file>`** | Wrapper for `capinfos` (capture start/end timestamps, packet count, file size, data rate). |
| **`pcap-conv <file>`** / **`pcap-endp <file>`** | Prints top TCP conversations (`pcap-conv`) or IP endpoint statistics (`pcap-endp`) via `tshark`. |
| **`pcap-http <file>`** | Extracts HTTP requests (timestamp, client, host, URI, status) from a PCAP as clean CSV. |
| **`pcapmerge <out.cap> <in1> <in2>...`** | Merges multiple trace files chronologically (`mergecap -w`). |
| **`pcap-ssl <in.cap> <out.cap>`** | Slices or filters TLS/SSL handshake frames via `tshark`/`editcap`. |
| **`nsredact <in_file> <out_file>`** | Creates a sanitized copy of `<in_file>` at `<out_file>`, masking `-passcrypt`, secrets, JWTs, `NSC_` cookies, and IPv4/IPv6 addresses (`<IP_1>`, `<IP_2>`, ...). Never modifies `<in_file>`. |
| **`json <file.json>`** | Pretty-prints and colorizes JSON files (like `.laslicinfo` or `deployment_info.json`) through `jq` and the smart 500-line pager. |
| **`ff <name>`** / **`ft <text>`** | `ff`: Fast recursive filename search. `ft`: Binary-safe recursive text search. |
| **`ll` / `lr` / `llr` / `..` / `...`** | Quick directory listings, tree views (`llr`), `cd ..` (`..`), and `cd ../..` (`...`). |
| **`<long_cmd>; alert`** | Rings your terminal bell and prints green `[DONE]` or red `[FAIL <rc>]` when a long command finishes (also runs automatically at the end of `nsdeep`). |

---

### 6.5 Toolkit Admin, Self-Checks & Shared-Server Access Control

| Command & Flags | Plain-English Meaning |
| :--- | :--- |
| **`nsusage [topic]`** | Interactive manual. Topics: `workflow`, `triage` (aliases: `unpack`, `merge`, `go`, `node`, `jump`), `adc`, `mps`, `logs`, `pcap`, `admin`, `all`, `-h`. |
| **`nscheck`** | Validates `bash -n` syntax, LF-only endings, **zero raw control bytes (`0x07`/`0x1b`/`0x0d`)**, zero broken `\` lines, and FreeBSD-safe `mktemp` templates across all toolkit scripts. |
| **`nsreload [-q]`** *(Alias: `csh`)* | Reloads all toolkit scripts in your current shell. Pass **`-q`** / **`--quiet`** to hide the startup banner. |
| **`nsupdate [-b <branch>] [--with-bashrc]`** | *(Owner-only)* Pulls updates from GitHub, runs `nscheck` + anti-lockout verification *before* swapping files, preserves `.access_allow`/`.owners`/`.usage_logs/`, fixes permissions, and reloads. `-b` picks a Git branch; `--with-bashrc` refreshes `~/.bashrc`. |
| **`nsaccess <action>`** | *(Owner-only)* Shared-server access gate: `allow <user>`, `rm <user>`, `open` (allow all server users), `close` (allowlist only), `status`, `log` (view audit trail). |
| **`nsclean [-f] [--prune-logs]`** | Safely cleans old toolkit update backups and scratch files (never touches customer case files!). `-f` skips confirmation; `--prune-logs` trims old `.usage_logs` entries. |

---

## 7. What Gets Created? (Tour of the `<CASE>_triage/` Folder)

Everything the toolkit generates goes into **one single folder** inside your case directory—`<CASE_NUM>_triage/`—so you only drag **one folder** across WinSCP:

```text
/upload/ftp/101973297/
└── 101973297_triage/
    ├── 101973297_00_CASE_SUMMARY.txt               # Start here! Multi-node health table & top critical hits
    ├── 101973297_00_cross_bundle_match.txt         # True HA peer diff, RPC parity & SDX/Dom0/VPX clock skew
    │
    ├── SDX-10.200.150.14-31Dec2026_19_24_09/       # SDX Node Folder (SVM + Dom0 paired automatically)
    │   ├── ..._01_nstriage_report.txt              # Executive health, SVM + Dom0 checks & bug fingerprints
    │   ├── ..._02_show_triage.txt                  # Offline SDX/Xen/MPS command outputs
    │   ├── ..._03_system_inventory.txt             # Hardware, XenServer Dom0, SVM DB & hosted VPX table
    │   └── ..._04_recent_logs.txt                  # Deduplicated SVM + Dom0 (.gz/.bz2) error/event timeline
    │
    ├── P-10.200.150.65-31Dec2026_22_43/            # Primary ADC Node Folder
    │   ├── ..._01_nstriage_report.txt              # ADC scorecard + B1-B15 escalation bug fingerprints
    │   ├── ..._02_show_triage.txt                  # Parsed showcmds + newnslog CPU/mem/drop counters
    │   ├── ..._03_system_inventory.txt             # NSIP/SNIP/VIPs, SSL certs, licenses, HA & hardware
    │   ├── ..._04_recent_logs.txt                  # Correlated ns.log, messages, boot, crash & auth slice
    │   ├── ..._05_config_diff.txt                  # nsaudit report + Saved vs. Running ns.conf drift
    │   ├── ..._06_session_rec.txt                  # (Created when you run 'rec' for manual commands)
    │   └── ..._07_gw_cvad_report.txt               # (Created automatically if Gateway/AAA/CVAD is configured)
    │
    ├── S-10.200.150.63-31Dec2026_19_28-abbr/       # Hosted VPX from inside SDX ('-abbr' prevents IP clash!)
    │   └── ...
    │
    ├── consolidated/                               # <-- DRAG THESE INTO GEMINI / AI (Always <= 10 files!)
    │   ├── 101973297_00_CASE_OVERVIEW.txt          # AI Case Manifest + 00_CASE_SUMMARY + 00_cross_bundle_match
    │   ├── 101973297_SDX-10.200.150.14-..._CONSOLIDATED.txt   # 2-Level Exact Line-Numbered TOC + 01_..04_
    │   └── 101973297_P-10.200.150.65-..._CONSOLIDATED.txt     # 2-Level Exact Line-Numbered TOC + 01_..07_
    │
    └── consolidated_redacted/                      # <-- Created when '--redact' is used (Safe external sharing)
        └── 101973297_00_CASE_OVERVIEW.txt          # All IPs -> <IP_1>..<IP_N> & secrets masked consistently
```

---

## 8. Safety Net: Why You Cannot Break Customer Data

When you are brand new on a shared production analysis server, your biggest fear is accidentally overwriting or deleting customer evidence. Here are the **four hard guardrails** built into every function:

1. **Strictly Read-Only on Customer Evidence:** No command ever modifies, truncates, re-zips, or deletes customer outer archives (`.tar.gz`, `.tgz`, `.tar.bz2`, `.zip`) or extracted bundle logs (`var/log/*`, `var/nslog/*`, `var/core/*`, `nsconfig/*`).
2. **Collision & Bigfoot Peacekeeping:** `nsunpack` isolates outer archives into `<archive_stem>/` (peeking the first entry so single-folder ADC/Console archives don't double-nest), flattens inner `SDX/` prefixes so `SDX/SDX/` never happens, and checks before every Layer-2 extraction whether Bigfoot already unpacked that folder.
3. **Path-Traversal Armor & Disk Pre-Flight:** `nsunpack` scans archive headers first (aborting immediately on `../` or leading `/` entries), extracts without `tar -P`, and checks `df -Pk` free disk space before unpacking huge multi-gigabyte bundles.
4. **Clean `Ctrl+C` Interrupts:** Changed your mind mid-run? Pressing `Ctrl+C` during `nsunpack`, `nsdeep -j`, or `nsmerge` cleanly stops background spinners and worker subshells, removes `/tmp/ns_*` scratch files, and cleans up internal helper functions before returning your prompt.

---

## 9. Repository File Map & Running the 166-Check Self-Test

### Architecture at a Glance

| File | What Lives Inside |
| :--- | :--- |
| `load_toolkit.sh` | Entry loader, startup banner, `nscheck` byte/syntax validator, `nsreload` (`csh`), `nsupdate`, and multi-user access gate. |
| `bashrc_loader.sh` | Lightweight snippet for `~/.bashrc` to auto-load the toolkit on interactive SSH login. |
| `00_core.sh` | 8-way bundle detector, Bigfoot depth-3 SDX/VPX discovery, universal picker (`_ns_parse_pick`), snapshot classifier, `nsunpack`, `nsnode`, `_ns_zcat` (`.gz`/`.bz2`/`.xz`), `rec`, `nsredact` / `_ns_redact_batch`, `nsclean`, `nsaccess`, and tab completions. |
| `10_adc_tools.sh` | ADC/BLX tools (`nsha`, `nsboot`, `nscrashes`, `nssec`, `nsssl`, `nslic`, `nsnet`, `nslg`, `nsshow`, `nsperf`, `nsreset`, `nsdiff`, PCAP helpers, and `lcsh` 14.1 cheat sheet). |
| `15_config_audit.sh` | `nsaudit` deep `ns.conf` analyzer (active vs. bypassed policies, partitions, `--upgrade`, `--bindings`, `--aaa`, `--backup`, CTX214033 checks). |
| `18_gw_cvad.sh` | `nsgw` Gateway, StoreFront, STA, AAA, nFactor, and CVAD/HDX offline triage engine. |
| `20_mps_tools.sh` | SDX (SVM + Dom0) & NetScaler Console/Agent tools (`mpshealth`, `mpsinv`, `mpsdb`, `mpstelem`, `mpslic`, `mpslg`, and `nsmatch` true HA-peer & clock correlator). |
| `30_triage_engine.sh` | `nstriage`, `nsfp`, `nsdeep` (parallel `-j`, `-L`, `-u`, incremental `00_CASE_SUMMARY`), `nsmerge` (2-level TOC, AI Manifest, `--slim`, `--redact`), and `nsgo`. |
| `90_help.sh` | Interactive topic-indexed manual (`nsusage`). |
| `ns_dryrun_test.sh` | Self-contained **166-assertion** offline regression suite building synthetic ADC, SDX, Dom0, Bigfoot, Console, Agent, BLX, Backup, and `ns.conf` fixtures in `/tmp`. |
| `.gitignore` | Keeps `.access_allow`, `.owners`, `.usage_logs/`, backups, and `ns_dryrun_*.txt` out of Git commits. |

### Run the Full 166-Check Verification Suite Anytime

After deploying or updating the toolkit on FreeBSD 12.2 or Linux, you can verify every single feature end-to-end in ~2 minutes:

```bash
timeout 240 bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt </dev/null >/dev/null 2>&1
echo "EXIT=$?"
grep -nE '^\[(FAIL|SKIP)\]|DRY-RUN SUMMARY' ~/ns_dryrun_report.txt
```

Expected output:
```text
EXIT=0
DRY-RUN SUMMARY: PASS=166 | FAIL=0 | SKIP=0
```