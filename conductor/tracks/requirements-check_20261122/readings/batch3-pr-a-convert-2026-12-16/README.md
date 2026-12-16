# The conversion of a scan report measured, 2026-12-16, kept raw

`convert-probe.sh` is the probe the orchestrator ran on Trivy 0.77.0 (the official image, in a container without network, a copy of the local database dated 2026-10-15): it scans a `requirements.txt` holding Django 3.2.0 into a report of 22 findings, then converts that report with `trivy convert --format cosign-vuln` under each setting. `convert-probe-output.txt` is everything it printed, unedited, below a header saying what the columns count. Checksums in SHA256SUMS.

`convert-probe-2.sh` and `convert-probe-2-output.txt` (added by #536 after its third review): the four flags against each stray input, and against all of them at once, where the first probe paired one flag with one input. Plain, all inputs at once left 5 of the 22 findings; with the flags, every input and all at once kept 22.
