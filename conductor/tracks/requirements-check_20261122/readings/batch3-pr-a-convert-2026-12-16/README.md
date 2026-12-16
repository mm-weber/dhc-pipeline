# The conversion of a scan report measured, 2026-12-16, kept raw

`convert-probe.sh` is the probe the orchestrator ran on Trivy 0.77.0 (the official image, in a container without network, a copy of the local database dated 2026-10-15): it scans a `requirements.txt` holding Django 3.2.0 into a report of 22 findings, then converts that report with `trivy convert --format cosign-vuln` under each setting. `convert-probe-output.txt` is everything it printed, unedited, below a header saying what the columns count. Checksums in SHA256SUMS.
