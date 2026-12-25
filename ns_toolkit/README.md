# `ns_toolkit/` — Modular FreeBSD NetScaler Analysis Toolkit (v3.0)

This directory contains the modular Bash implementation of the **NetScaler Analysis Toolkit**, designed specifically for FreeBSD analysis servers (and compatible with Linux).

---

## Module Architecture

Files are loaded in deterministic numerical order by `load_toolkit.sh`:

| File | Role | Key Commands / Responsibilities |
| :--- | :--- | :--- |
| **`bashrc_loader.sh`** | Entry point (`~/.bashrc`) | Interactive shell guard (safe for `scp`/`sftp`/WinSCP), FreeBSD shell tuning (`BLOCKSIZE=K`, `CLICOLOR`, `md5sum`→`md5 -r`, 50k synced history, readline prefix search), and sources `~/.ns_toolkit/load_toolkit.sh`. |
| **`load_toolkit.sh`** | Shareable loader & updater | Dynamically resolves `$_NS_TOOLKIT_DIR` so colleagues can source it directly; loads `[0-9][0-9]_*.sh`; provides `nsreload`, `nscheck`, `nsupdate`, and the startup banner. |
| **`00_core.sh`** | Core engine & utilities | 5-way detection (`_ns_detect_type`: `SDX`→`ADM_AGENT`→`ADM`→`BLX`→`ADC`), `_ns_ctx` cache & case-root picker, `_ns_case_triage_dir` WinSCP router, `_ns_get_tz` 3-tier TZ resolver, `_ns_list_rotated_logs` & `_ns_list_dated_logs`, `_ns_smart_dedup`, centralized `_ns_strip_ansi`, `_nspage`, `rec` session recorder, and `cs`/`ff`/`ft`/`json`/`alert`. |
| **`10_adc_tools.sh`** | ADC / BLX / MPX & PCAP | 5-way `sysinfo`, `nsips`, `nslist`, `nsha`, `nslic` (`.laslicinfo` JSON + `las_cert.pem`), `nsdiff` (structural vs default param classifier), quote-aware `nscerts`, `nssec`, `allnewnslog`, all raw log hunters (`nslg`, `nscfg`, `nstime`, `nswaf`, `nsauth`, `nsvpn`, `nshttp`, `nsapi`, `nsnotice`, `nsboot`, `nscrashes`, `nsoffline`, `nsps`, `nsroute`), and `pcap-*` tools. |
| **`20_mps_tools.sh`** | Console, Agent & SDX | `mpshealth` (incl. SDX SVM + Dom0 RAID/QAT/IPMI), `mpsagent`, `mpstelem` + `_ns_telemetry_verdict`, `mpsdb`, `mpslic`, `mpsinv`, `mpscve`, `mpslg`, and `nsmatch` cross-bundle correlator. |
| **`30_triage_engine.sh`** | Master triage & dossier engine | `nsshow` (context-aware `show` wrapper with skip key `s` & Console rename guard), `nstriage` (Phase 1 silent-killer audit + NTP clock-war check + Executive Scorecard), `nsdeep` (context-aware WinSCP dossier generator + line-numbered TOC builder). |
| **`90_help.sh`** | Built-in documentation | `nsusage [topic]` explanatory command guide and `lcsh` live appliance cheat sheet. |
| **`ns_dryrun_test.sh`** | 97-check regression harness | Automated 5-layout + Phase 9 adversarial regression suite validating static hygiene, detection, all commands, healthy MPX/SDX zero-false-positive gates, `nsdiff -q` parameter drift, `nscerts` unindented `Done`, `nsmatch` TZ isolation, paths with spaces, BLX `KiB` RAM, non-numeric case routing, dated/Python `.1.gz`/AppFlow logs, chronological dedup, non-TTY `_nspage`, and zero leaked inner helpers. |

---

## Installation & Updating

### Owner One-Time Install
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
nsupdate                   # Updates ~/.ns_toolkit/ modules, prunes retired modules, reloads & checks
nsupdate --with-bashrc     # Also backs up and updates ~/.bashrc
nsupdate -b <branch>       # Pull from a specific branch
```

### Colleague Access (Shared Host)
Colleagues do **not** need to copy files—they add one line to their own `~/.bashrc`:
```bash
source /home/<owner_username>/.ns_toolkit/load_toolkit.sh
```

---

## Running the 97-Check Verification Suite

Run this before pushing any edits to GitHub (or after running `nsupdate` on the FreeBSD server):
```bash
nscheck
bash ~/.ns_toolkit/ns_dryrun_test.sh ~/.ns_toolkit/load_toolkit.sh ~/ns_dryrun_report.txt
```
Expected result: `DRY-RUN SUMMARY: PASS=97 | FAIL=0 | SKIP=0`

---

## Contributor & FreeBSD Portability Rules

Every edit to `ns_toolkit/*.sh` **must** obey these rules (enforced automatically by `nscheck` and `nsupdate`):

1. **LF Line Endings Only:** Zero Windows CRLF (`\r`) bytes.
2. **FreeBSD `mktemp` Templates:** `XXXXXX` must **always** be at the very end of the template (e.g., `mktemp "/tmp/ns_foo.XXXXXX"`, **never** `mktemp "/tmp/ns_foo_XXXXXX.tmp"`).
3. **BSD `sed` & Portable `awk`:** Never use GNU `sed` BRE `\+` (use `sed -E` or `tr -s`), never use `{m,n}` intervals in `awk`, and run `LC_ALL=C` on heavy `sed`/`zgrep`/`awk` pipelines.
4. **Zero Trailing-Whitespace Backslash Continuations:** Avoid fragile `\` line continuations where trailing whitespace breaks FreeBSD Bash parsing.
5. **Strictly Read-Only on Customer Bundles:** Never extract `.gz`/`.tgz` or write temp files inside customer bundle directories. All temp files belong in `/tmp` via `mktemp` and must be cleaned up.
6. **Zero Global Function Leaks:** Any inner helper function defined inside a top-level command must be cleaned up with `unset -f` before returning.
