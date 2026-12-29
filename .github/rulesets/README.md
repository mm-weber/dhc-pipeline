# Committed rulesets (Req 9.8, 9.9)

`main_sec.json` is the intended branch ruleset for `main`, in GitHub's
export format (Settings, Rules, the ruleset's "Export"), importable the same
way. It requires the build gate and the e2e gate (with the lint battery, the
two Go modules, the one image gate, the render and policy gate and `PR body`), one approving
review, linear history, signed commits and squash merges.

What the export must keep requiring is declared under `governance:` in
`catalogue-policy.yaml`: the eight check names (each a job `name:` in a
workflow), the seven rule types and, implied, two settings: the strict
up-to-date one and `dismiss_stale_reviews_on_push`, so that an approval ends
with the diff it was given for (Req 3.19).
Validate holds the export to it (`scripts/lint-governance-policy.sh`, Req
9.8, finding F32); extra checks or rules in the export are allowed. Example:
deleting `build gate` from `main_sec.json` turns validate red with
`main_sec.json does not require "build gate"`.

`status-data.json` is the ruleset for the branch `status-data`, which holds
the rescan's status data and, in its history, the log (Req 6.47). It refuses
deleting the branch and force pushes to it, with no bypass, so no commit there
can be changed or removed. `status-data-writer.json` refuses creating or
updating the branch to every writer but a deploy key, the one the rescan's job
`status-data` pushes with (Req 6.71). They are two because a bypass covers its
whole ruleset. The exception is for deploy keys as a kind, so the repository
has no other deploy key with write access (register row M36). Create each live
with `gh api --method POST repos/<owner>/<repo>/rulesets --input <file>`,
between the same two rescans as the merge of the file.

The daily rescan compares every file here against the live rulesets API
through anonymous reads (`scripts/check-governance.sh`, Req 9.9): by ruleset
name, over name, target, enforcement, conditions and rules, ignoring
server-assigned fields (`id`, `source`, `source_type`, `node_id`, `_links`,
timestamps) and ignoring order inside lists. It runs both directions: a
committed ruleset with no active live counterpart and an active live branch
ruleset with no committed counterpart are both failures, so a retired
ruleset that returns is caught.

`bypass_actors` is outside the compared set because anonymous reads withhold
it. It is carried here by the export (the repository administrator, bypass
mode `always`), stated in `SECURITY.md`, and recorded from the admin view in
`data/rulesets-admin-view-2026-09-07.json`.

The second-maintainer switch is `require_code_owner_review` in the
`pull_request` rule, `false` today: set it to `true` and add the second
maintainer to `CODEOWNERS`, then import the file, and the one-review rule is
enforced instead of bypassed.

To change the ruleset:

1. Edit `main_sec.json` and, when a required check or rule type is added or
   removed, the `governance:` declaration in `catalogue-policy.yaml`, in
   the same pull request; validate fails while the two disagree.
2. After the merge, apply the file live (the administrator's token; `<id>`
   from `gh api repos/<owner>/<repo>/rulesets`):
   `gh api --method PUT repos/<owner>/<repo>/rulesets/<id> --input .github/rulesets/main_sec.json`.
   Applying it before the merge instead, as was done for `PR body`, keeps
   the rescans between the merge and the apply from failing on the
   difference; the cost is that other open pull requests wait on the new
   check until their branches carry its job.
3. The next daily rescan compares the export with the live ruleset and fails
   by name on any difference.

An edit made in the UI and exported over this file goes through the same
pull request and the same lint.
