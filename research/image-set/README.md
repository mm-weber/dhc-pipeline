# Which images should the reference set carry? (temporary research branch)

Not meant to merge. Trivy, all severities, linux/amd64, 2026-12-26.

- `round-1/verdict.md`: the recommendation as given to the owner
- `round-1/council-brief.md`: what the three outside voices were given
- `round-1/summary.psv`: one line per scanned image
- `round-1/reports/`: the full Trivy reports, gzipped
- `round-1/scan.sh`, `one.sh`, `sum.py`, `list.txt`, `l2.txt`: how it was run (paths point at a session folder in /tmp)

Read with care:
- coredns shows 28 fixable findings; 14 are false alarms (the scanner misreads the binary's own version).
- external-dns, kube-state-metrics, metrics-server and minio were scanned from their module lists only, which can overstate.
- Docker Hub image downloads were blocked by the firewall, so the official Hub images are missing.
