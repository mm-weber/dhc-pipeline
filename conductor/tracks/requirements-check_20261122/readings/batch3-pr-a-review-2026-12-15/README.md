# The review of batch 3's pull request A (2026-12-15), kept raw

A read-only reviewer read pull request #536 at c3a2e32 and ran `scripts/scan-image.sh` and `scripts/vex-consumer.sh`, old code (94f63b7) against new, on Trivy 0.77.0 in containers without network. Kept unedited, with their checksums in SHA256SUMS:

- `review-report.md`: the reviewer's final message, nine findings and what it checked.
- `review-results.txt`: everything its probes printed. The environment routes that decision B of 2026-12-15 closes are cases S, SC, SF and SD (each 22 findings to 0 with the three flags given) and V (`TRIVY_VEX` with no compiled document).
- `cases.sh`, `plan1.sh` to `plan5.sh`: the probes; `trivy-wrapper.sh`: the stand-in on PATH that ran the real Trivy image offline in place of a registry, scanning a docker-save tarball.

The scripts name the reviewer's scratch folder outside the repository; they are kept as they ran, not as a tool to run again from here.
