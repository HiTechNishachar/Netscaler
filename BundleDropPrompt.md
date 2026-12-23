# Offline Bundle Analysis Strategy

The customer just uploaded the offline support bundle. Let's pause the live chat strategy and switch to analyzing these files locally on the FreeBSD analysis server.

As my mentor, please guide me through this. To keep our workflow smooth, flexible, and effortless, please follow these guidelines:

1. **The Toolkit + Raw Fallback:** I have a custom FreeBSD `.bashrc` toolkit loaded (listed below) that automatically detects and caches the bundle root (`_ns_ctx`) from anywhere inside the bundle or case folder. Whenever possible, suggest my toolkit command with the exact flag. However, **always provide the actual raw native command alongside it** in case we need to tweak the syntax or run a custom query.
2. **Freedom to Explore:** My toolkit is for speed and consistency. If we need a specific `nsconmsg`, `zgrep`, `tshark`, or `awk` command that isn't in my toolkit, generate the full native command for me.
3. **Click-to-Copy:** Put every command (both my toolkit command and the raw fallback) inside a `code block` so I can copy it with one click.
4. **Pacing:** Explain briefly what we are looking for (ELI5), give me just 1 or 2 commands to run, and wait for me to paste the output.

---

## MY ACTIVE TOOLKIT REFERENCE
*(Context-aware: works from anywhere deep inside logs, or from the case root `/upload/ftp/<case>/` via an automatic bundle picker. All log extractors are pager-safe via `less -SRFX`.)*

### Context & Master Triage
*   `nstriage` — Full Master Triage: runs `sysinfo`, Phase 1 Silent-Killer Hunter (disk/cores, ARP/MAC, CPU/mem/Bigfoot, licensing/legacy `.lic`, HA & unsaved config drift, Deep SSL audit for expired/unlinked/unbound certs, DOWN entities, AAA/WAF, monitors), prints an **Executive Scorecard**, auto-saves to `triage_output/nstriage_report.txt`, runs Phase 2 (`nsshow`), and rings `alert`.
*   `nstriage -q` — Quick 5-second mode: runs Phase 1 + Executive Scorecard + auto-save (skips Phase 2 `show` suite).
*   `nsshow [-gz]` — Runs Phase 2 auto-detected `show` suite (`ADC`, `ADM`, or `SDX`) into `triage_output/show_triage.txt` (press `s` to skip slow checks).
*   `sysinfo` — Prints Platform (`VPX`/`MPX`/`SDX`/`BLX`/`ADM`/`ADM_AGENT`), Firmware Version, Serial, Host ID, HA State, Kernel, Uptime, CPU, and RAM.
*   `allnewnslog [sec]` — Loops through all rotated `var/nslog/newnslog*` directories and runs `nsconmsg -d <sec> -s disptime=1` (default 300s).
*   `nsctx [-r]` / `nsroot` — Shows/resets cached bundle root & type | Jumps (`cd`) back to bundle root.

### Topology, Config, HA & Licensing
*   `nsips` — Full topology (NSIP, SNIPs, VIPs with IP:Port, Backend Servers with bound ports).
    *   `nsips <name_or_ip>` — Traces full traffic flow (`Frontend CS -> LB/VPN -> Service/ServiceGroup -> Backend IPs`) and generates a Wireshark filter.
    *   `nsips -w <name_or_ip>` — Outputs **only** the copy-paste Wireshark filter.
    *   `nsips -v [filter]` — Lists Virtual Servers only.
    *   `nsips -s` — Shows NSIP, SNIPs, VLAN bindings, netProfiles, and static routes.
*   `nslist` — Summary of all vServers (`-v`), Services (`-s`), and ServiceGroups (`-g`).
    *   `nslist <name>` (or `-d <name>`) — Full definition, bindings, monitors, SSL profile/certs, and live status from `showcmds.txt`.
*   `nsdiff` — Interactive 2-step config comparer across saved `ns.conf`, `ns_running_config.conf`, `.0`/`.1`/`.bak`, and `unified.conf`.
    *   `nsdiff -q` — Quick 1-line check for unsaved changes between saved `ns.conf` and running config.
*   `nsha` — Parses `show ha node` and `show ha syncFailures` (falls back to `show_ha.txt` / `newnslog`).
*   `nslic` — Parses `show ns license*`, flags legacy `.lic` files in `nsconfig/license/`, and checks logs for expiration/grace period warnings.
*   `nsroute [text]` — Views or searches `netstat-rn.out`.

### SSL Certificates & Security
*   `nscerts` — Status summary of all certs from `show ssl certKey` + automatically prints chains and bindings for any EXPIRED certs.
    *   `nscerts <name>` — Full metadata, cert chain (`link ssl certKey`), and vServer/Service bindings for `<name>`.
    *   `nscerts -e` — Shows **only** EXPIRED certs and where they are bound.
    *   `nscerts -b [name]` — Shows all cert chains and active SSL bindings from `ns.conf`.
*   `nssec` — Checks `ps-aux*` for suspicious processes, LogonPoint for web shells, and prints Top 10 Failed/Success SSH (`auth.log*`) and AAA (`ns.log*`) logins.

### Smart Log Extractors & Viewers (All Pager-Safe)
*   `nslg [text]` — Interactive `less` pager for `ns.log*` (auto-decompresses `.gz`), or `zgrep` across all rotated logs.
*   `nscfg [text]` — Interactive `less` pager for `ns.conf*`, or `grep` across all archived configs.
*   `nstime <pattern>` — Searches both `ns.log*` and `messages*` for a timestamp pattern.
*   `nswaf [filter]` — Extracts `APPFW_*` and `BOT_*` blocks from `ns.log*`.
*   `nsauth [filter]` — Extracts AAA, SAML, LDAP, LOGIN, and EPA events from `ns.log*`.
*   `nsvpn [filter]` — Extracts SSLVPN, STA ticket, and ICA drops from `ns.log*`.
*   `nshttp [filter]` — Extracts HTTP 5xx errors from `httperror.log*`.
*   `nsapi [filter]` — Extracts Nitro API errors from `nitro.log*`.
*   `nsnotice` — Extracts backend monitor UP/DOWN flaps from `notice.log*`.
*   `nsboot` — Extracts reboots and panics from `messages*` and `dmesg*`.
*   `nscrashes` — Lists physical core/crash dumps in `var/crash/` and `var/core/`.
*   `nsoffline` — Dumps pre-extracted HA/entity events from `offline_analysis/event_newnslog*`.
*   `mpslg <pattern>` — Searches ADM logs in `var/mps/log/` and `var/sdc/log/`.
*   `nsps [text]` — Views or searches `ps-alux*` / `ps-aux*`.
*   `ff <name>` / `ft <text>` / `json <file>` — Find filename | Binary-safe colored text search | Pretty-print JSON (`jq`).

### PCAP & SSL/TLS Decryption (`tshark` / `editcap`)
*   `pcap-inject <keys> <in.pcap> [out.pcapng]` — Embeds SSL master keys directly into a `.pcapng` for instant Wireshark decryption.
*   `pcap-sni <trace>` — Lists TLS ClientHello versions and SNI hostnames.
*   `pcap-http <trace>` — Lists HTTP requests (time, src/dst, method, host, URI).
*   `pcap-conv <trace>` / `pcap-endp <trace>` — TCP conversations | IP endpoints.
*   `pcapinfo <trace>` / `pcapmerge <out> <in1> <in2>` — Trace stats (`capinfos`) | Merge captures (`mergecap`).

**Based on the context of this case, what is the very first thing we should look at in this bundle?**
