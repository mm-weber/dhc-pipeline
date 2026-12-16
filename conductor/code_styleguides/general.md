# General style

The rulebook the lints enforce is `docs/CONVENTIONS.md`; corrections and the rules they produced are in `tasks/lessons.md`. This guide is what holds across languages.

- **Fail by name.** A check reports every failure, each with the file, the problem, the way out and the criterion number. Never only the first failure; never a silent pass.
- **Refusal versus violation.** Exit 2 when the input cannot be read as what it claims (missing file, wrong shape, missing tool); exit 1 when it was read and found wrong. A refusal is never "nothing to do".
- **One reader per declared value.** A value in `catalogue-policy.yaml` has exactly one reader in `scripts/definition-lib.sh`, `release-policy.sh` or `triage-policy.sh`; every consumer goes through it. No local re-parse.
- **No placeholders.** A field either carries a real value or is absent; the check decides what absence means.
- **Pin everything.** Tools by version and checksum, images by digest, sources by commit.
- **Comments say why,** cite the criterion and the task, and record what was measured and when. A comment never claims more than the code does.
- **Structured files are edited by hand or by a parser,** never by a blind pattern replacement (lesson of 2026-08-26).
- **No em-dashes** in code comments, docs, messages.
- **Time** follows one rule (decided 2026-12-01; `scripts/days.py` states it):
  - An **instant** is written as an RFC 3339 UTC timestamp to the second (`2026-12-01T09:30:00Z`).
  - A **calendar day** (`decided_at`, `expired_at`, `review_by`, a revocation date) is a plain ISO date (`YYYY-MM-DD`). The scripts that judge a day read it through `as_day` in `scripts/days.py`; a value with a time of day is refused by name, never cut to its day.
  - **`expired_at` is the first day without coverage** (Trivy's reading, decided 2026-12-01): live while today < `expired_at`, expired when today >= `expired_at`, compared only through `expired()` in `scripts/days.py`. A chart's `review_by` is a deadline that still passes on its own day.
  - **Every clock has a test seam:** `DHC_TODAY`, a plain ISO date, stands in for the UTC day of the wall clock. A `DHC_TODAY` that is not one is refused (exit 2), never answered with the wall clock.
  - **Timestamps are compared after parsing,** never as text.
  - **Unix time** appears only where an outside party hands it to us: GitHub's rate-limit header (`x-ratelimit-reset`) and the transparency log's entry time (`integratedTime`).
  - `scripts/lint-time.sh` holds the checkable part, reading the scripts, their suites and the workflows as text: every call of the `date` command carries `-u` (T1), Python reads no naive clock (T2), only `scripts/days.py` defines a day reader (T3), and no newest timestamp is taken as text in the shape `max(...stamps)` (T4). It does not hold the format of a written value, the seam of a clock, a clock read through another API, or a text comparison in another shape; those rest on the suites of the scripts that write and read them.
