# Track: Which vulnerable functions each Go binary contains, read from the binary itself

- [Specification](./spec.md): ten EARS requirements mapped to Req 6.13 to 6.16, 6.69 and 7.11; every Go binary read for the functions an advisory names, standalone or inlined, also when it is stripped: a step of this repository's own gives govulncheck back the one symbol it needs and govulncheck, unedited, reads; advisories missing from Go's database written by hand under `triage/go-advisories/`; a present function forbids "not affected, code never run" unless the log shows every call into it unrun
- [Plan](./plan.md): six phases, six pull requests (the track; the measurement and ADR 0007; the restore step; the hand-written advisories; the step's report in the build; the triage rules and the texts)
- [Readings](./readings/README.md): the two readings of 2026-12-10 over main c8c1290, raw, with checksums
- [Metadata](./metadata.json)

Spec source: low finding F67 of the requirements check, re-read on 2026-12-10; the owner's question of that day on the most precise measurement and the decision "A please!"; `.specs/dhc-catalogue-mvp/tasks.md` task group 23.
