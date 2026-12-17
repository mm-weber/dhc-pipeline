# The second review of batch 3's pull request A (2026-12-15), kept raw

A read-only reviewer read F66 and the owner's decision B as built on #536 and ran `scripts/scan-image.sh` and `scripts/vex-consumer.sh` against Trivy 0.77.0 in containers without network. Kept unedited, with their checksums in SHA256SUMS:

- `review-report.md`: the reviewer's final message.
- `review-results.txt`: what its probes printed. Cases E and F: an exported function `BASH_FUNC_compgen%%` and a `BASH_ENV` file (`bashenv.sh`) each switched the refusal of `TRIVY_` settings off, and `TRIVY_SKIP_DIRS` then emptied the report; case H: `XDG_CACHE_HOME` pointing at an empty database (built by `mkbolt.py`) gave 0 findings, the control G 22. These are the measurements Req 7.10's steering amendment of 2026-12-16 rests on.
- `probe.sh`, `xcopy.py`, `bashenv.sh`, `mkbolt.py` and `trivy-wrapper.sh` (the stand-in that ran the real Trivy image offline): the probes as they ran, naming the reviewer's scratch folder outside the repository.
