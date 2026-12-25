# Sample NetScaler Support Bundle Directory Structures

Sanitized, annotated directory layouts for every NetScaler appliance and bundle format supported by the **NetScaler Analysis Toolkit v3.0**.

Use these files to:
* Quickly find exact log and config paths during manual troubleshooting.
* Ground AI assistants on real-world NetScaler bundle layouts (including FreeBSD vs. Linux BLX, MPX nested cores, SDX dual-layer SVM + Dom0, and NetScaler Console 3-sibling bundles).

## Platform Index & Detection Fingerprints

| File | Appliance / Bundle Type | Toolkit Type (`_NS_TYPE`) | Primary Detection Markers |
| :--- | :--- | :--- | :--- |
| **[`adc_vpx.txt`](adc_vpx.txt)** | NetScaler ADC VPX (VMware / Azure / AWS / AHV) | `ADC` | `nsconfig/ns.conf` or `var/nslog/` |
| **[`adc_mpx_and_vpx_on_sdx.txt`](adc_mpx_and_vpx_on_sdx.txt)** | NetScaler MPX Hardware & VPX-on-SDX | `ADC` (`MPX` / `VPX-on-SDX` in `sysinfo`) | MPX: `shell/ipmitool_*.out`, `etc/dh895xcc_ns_dev0.conf`, `var/core/<N>/`<br>VPX-on-SDX: `shell/xenstore_info.out`, `etc/dh895xccvf_ns_dev*.conf` |
| **[`blx_linux.txt`](blx_linux.txt)** | NetScaler BLX (Bare-Metal Linux) | `BLX` | `etc/blx/blx.conf`, `root/.blx/blx-mode`, `var/log/blx-boot.log` |
| **[`sdx_svm_and_dom0.txt`](sdx_svm_and_dom0.txt)** | NetScaler SDX (SVM + XenServer Dom0) | `SDX` | `SDX/Management_Service_*`, `bug-report-*`, `var/mps/log/initsvm.log`, `var/mps/mpsdb/xen.csv`, `etc/sdx-inventory` |
| **[`console_adm.txt`](console_adm.txt)** | NetScaler Console (ADM) + 3 Siblings | `ADM` | `var/mps/adm_db_schema_dump.sql`, `var/mps/log/admsysinfo_console.log*`, `var/mps/mpsdb/*.csv` |
| **[`console_agent.txt`](console_agent.txt)** | NetScaler Console Agent (Cloud / On-Prem) | `ADM_AGENT` | `mpsconfig/.lmp/agent`, `var/mps/log/mps_cloudagent.log*`, `var/mps/log/agent_self_healing.log*` |
| **[`triage_output_layout.txt`](triage_output_layout.txt)** | Generated WinSCP Triage Dossier | N/A (Output) | `<CASE_NUM>_triage/` created by `nsdeep` / `nstriage` / `nsshow` / `nsmatch` / `rec` |
