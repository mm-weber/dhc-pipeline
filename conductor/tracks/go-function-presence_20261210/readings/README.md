# The two readings, raw

Each file is the output of one read-only reader agent, saved exactly as the agent wrote it, unedited (the owner's call of 2026-11-23: the readings are kept raw). Commit read: `c8c1290` (main after #507), on 2026-12-10. `SHA256SUMS` holds each file's checksum as saved. The two files are Markdown kept under `.txt`: each quotes one link that was relative to the file it quoted (`[checks/](checks/)` from `triage/upstream/README.md`, and a link shortened to `(...)`), and the link check reads every tracked `.md` file; the bytes are as the readers wrote them.

| File | Scope |
|---|---|
| [code-and-tests.txt](./code-and-tests.txt) | Every step, script, test and pin that runs govulncheck or reads its output, the evidence-kind lint, the hand-run readers under `triage/upstream/checks/`, how Go code is built and tested in CI, how third-party material is carried, and where a replacement step would stand in `build.yml` |
| [documents.txt](./documents.txt) | Every statement in the requirements, the design, the task list, the manual, the lane graphs, the ledger, the triage README and log, and the exception comments on what govulncheck measures, what its levels mean, what a stripped binary shows and which evidence a statement cites, each checked against the facts measured on 2026-12-10; and the conventions a track follows |

These are claims of one reader each. Neither ran a script, govulncheck or a binary; what was measured is in `../spec.md`, "The state on 2026-12-10". The documents reader was given the measured facts and checked each statement against them; the code reader was given only the planned change. `../spec.md` is the reviewed result: where it differs from a reading it says so. Each reading closes with its own "Unsure" list, and phase 1 of `../plan.md` takes the open points from there.
