# The two readings, raw

Each file is the output of one read-only reader agent, saved exactly as the agent wrote it, unedited (the owner's call of 2026-11-23: the readings are kept raw). Commit read: `00ca296856636e62888a0c634a06c432a1237f5a` (main after #500), on 2026-12-09. `SHA256SUMS` holds each file's checksum as saved.

| File | Scope |
|---|---|
| [code-and-tests.md](./code-and-tests.md) | The four policies and their fixtures, the renderer and the admission proof with their suites, the three workflow call sites, the pin, the policy file and its schema: every line that binds to the old policy kind or to the CLI's output for it |
| [documents.md](./documents.md) | The requirements, the design, the task list, the manual, the lane graphs, the conventions and their register, the ledger, the decision records, the README, SECURITY.md, the conductor files, the triage log: every statement the change of kind makes wrong, dates as a measurement, or has to keep true |

These are claims of one reader each. Neither ran a script or a Kyverno binary; what was measured is in `../spec.md`, "The state on 2026-12-09". `../spec.md` is the reviewed result: where it differs from a reading it says so. Each reading closes with its own "Unsure" and "Not read" lists, and phase 1 of `../plan.md` takes the open points from there.
