# Track specification: A record per product, its kind and its proof of origin, and each definition held to it

## Overview

**Track ID:** product-record_20261211
**Type:** feature
**Priority:** medium (the fifth of the small steps of RFC 0003 in this repository; nothing waits on a clock)
**Created:** 2026-12-11
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 21.6 (task group 21, the declared home finished); Req 7.7 amended and 7.16 added by this track's pull request, 7.11 (the ledger), 7.12 (the schema); [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md), section "Three levels: catalogue, kind and product", "A record per product"; [ADR 0002](../../../docs/decisions/0002-grafana-upstream-tracking.md), the incident this step guards against

### Description

Seven images are built here, and their software arrives in one of two ways, which the code calls archetypes and RFC 0003 calls kinds:

| Image | The software comes from | Kind |
| --- | --- | --- |
| cert-manager-controller, -webhook, -cainjector | `git+https://github.com/cert-manager/cert-manager.git#v1.21.3`, built from source | compile-from-source |
| hardened-app | `git+https://github.com/mm-weber/hardened-app.git#v0.1.1`, built from source | compile-from-source |
| valkey, valkey-compat | `git+https://github.com/valkey-io/valkey.git#9.2.1`, built from source | compile-from-source |
| grafana | `https://dl.grafana.com/grafana/release/13.1.11/...tar.gz` (13.1.7 until #514), Grafana's finished program from Grafana's own site | tarball-repackage |

Each kind brings three things of its own: the Renovate rule that notices a new version, the daily check that the software is genuine, and whether an update may merge without a person.

What goes wrong, as it happened. ADR 0002 (2026-07-26): Renovate had never opened an update for grafana. Its download address had a shape no Renovate rule matched, so the pin sat at 13.0.4 while 13.1.1 shipped, and nothing failed. It could happen because a kind is written nowhere: `scripts/lint-pins.sh` guesses it from the shape of the address (`:565-577`), and no check holds an image to a kind whose rules see it. The same silence awaits the next image that arrives a way the rules do not know.

This track declares each product's kind and its proof of origin in `catalogue-policy.yaml`, one record per active definition, and holds every active definition to its record in validation: a kind or a proof the code does not know, a source address that does not fit the record's kind, and a proof of origin the definition states other than its record's each fail naming the definition. Replayed on July's event: grafana's first pull request is red, naming a kind the code does not know, until its Renovate rule and its daily check are built.

The owner chose on 2026-12-11 what a record holds (option A): the kind and the proof of origin. The Renovate rules that say who approves an update stay in `renovate.json5`, held by `test/renovate/managers.test.mjs` as today (option B, generating them from the record, was not taken). The proof-of-origin comment in each definition stays where the update scripts write it, and is held equal to the record (option C, moving it into the record, was not taken).

Who gains on the day it merges: nobody's image changes; each of the seven gets a record that says what is already true. The gain is for the next image of a kind the code does not know, here or in a fork, and for a reviewer, who reads where a product comes from and how it is checked in one place.

### Background

The owner asked on 2026-12-07 a second question of RFC 0003: the catalogue divides into kinds of product, grafana's tarball against the rest. The RFC answered with three levels, catalogue, kind and product; the first step of its product level is this record. The owner placed it in this repository the same day (RFC 0003, question 1: "the small steps land here: steps 1 to 4 of the proposal, the product record and the `smoke` proof"). Steps 1 to 4 merged as tasks 21.2 to 21.5 (#494, #500, #507, #513).

### The state on 2026-12-11

Measured at main 05e9a82.

- `active_set`: the seven definitions above, `catalogue-policy.yaml:91-98`; `removed` holds drill-app; `proofs` is empty, so every definition's functional proof is its chart.
- The kind is written nowhere. `lint-pins.sh` infers it per definition from a count of `url: git+` lines and of `url: https?://` lines (`:506`, `:567`), the second also counting the `home-url:` and `bug-report-url:` lines every definition carries. It refuses a proof class that does not fit the shape (`:569-578`) and accepts a git source on any host (`:178`).
- The proof of origin is one comment per definition, `# authenticity: <class>, verified ...`, beside its source (for example `image/grafana/image.yaml:60`). The three classes are `scripts/definition-lib.sh:403`: `signed-tag`, `signed-commit`, `cross-origin-checksum`. Five scripts read the class (`lint-pins.sh:566`, `check-authenticity.sh:98`, `refresh-definition.sh:77`, `refresh-grafana.sh:208-209`, `verify-arch-pins.sh:62`); two write the comment after each update (`refresh-definition.sh:125`, `refresh-grafana.sh:272`, through `authenticity_stamp`, `definition-lib.sh:414-420`).
- Who notices a new version: Renovate's source manager for `git+https://github.com/` addresses only (`renovate.json5:81-87`), and the grafana manager for `dl.grafana.com` addresses only (`:114-147`). The daily check asks GitHub's verification service for a git source (`check-authenticity.sh:104`) and knows a version statement for `dl.grafana.com` only (`definition-lib.sh:537-543`).
- The schema, `catalogue-policy.schema.yaml`, has no key for a product.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The record declared (Req 7.7 as amended, 7.12)

THE Repository SHALL declare in `catalogue-policy.yaml` one product record for each active definition, naming its kind and its proof of origin.

Notes: a top-level map `products`, keyed by the definition's name, each entry `kind` and `origin_proof`. The seven records, as the code finds them today:

```yaml
products:
  cert-manager-cainjector: {kind: compile-from-source, origin_proof: signed-tag}
  cert-manager-controller: {kind: compile-from-source, origin_proof: signed-tag}
  cert-manager-webhook:    {kind: compile-from-source, origin_proof: signed-tag}
  grafana:                 {kind: tarball-repackage,   origin_proof: cross-origin-checksum}
  hardened-app:            {kind: compile-from-source, origin_proof: signed-commit}
  valkey:                  {kind: compile-from-source, origin_proof: signed-commit}
  valkey-compat:           {kind: compile-from-source, origin_proof: signed-commit}
```

The kind's names are the manual's archetype words (`docs/user-manual.md:3683-3686`, Req 1.3, 1.7, 1.17), the owner's answer of 2026-12-11 to open question 1. The schema requires `products`, admits the two kinds and the three proofs by name, and refuses any other word at its key.

### FR-2: Every active definition has its record, and every record an active definition (Req 7.16)

IF an active definition has no product record, or a product record names a definition outside the active set, THEN THE CI Pipeline SHALL fail validation naming that definition.

Notes: the record follows the active set, the rule Req 5.10 gives a functional proof (`definition-lib.sh:198-249`). The kind exists for tracking: it picks the Renovate rule and the daily origin check, and Req 1.13 and 1.14 give both to the active set alone; Renovate ignores an inactive definition's folder (`scripts/render-tracking.sh`) and the daily check reads active definitions only (`check-authenticity.sh:57`, `:97`). A record for an inactive definition would describe machinery nothing runs. A deactivation takes the record along, commented out and not deleted (the owner's answer of 2026-12-11), so the earlier record stays in the file to compare with the definition when it returns. Grafana's deactivation of 2026-10-19 (#290) under this rule: `- grafana` leaves `active_set`, and grafana's record becomes a comment with the date and the pull request,

```yaml
  # grafana: {kind: tarball-repackage, origin_proof: cross-origin-checksum}  inactive since 2026-10-19, #290
```

and its return of 2026-11-10 (#388) makes it a record again, compared with the definition as it is then and checked by the lint. A comment is no record to the lint, so it neither fails nor passes anything; that a deactivation keeps it is read at review, written in CONVENTIONS' deactivation rule. The proof stated in a definition's `# authenticity:` comment stays required of every definition, active or not, under Req 1.10 and 1.11, held by `lint-pins.sh` as today.

### FR-3: A kind or a proof the code does not know (Req 7.16)

IF a product record names a kind or a proof of origin that the CI Pipeline does not know THEN THE CI Pipeline SHALL fail validation naming that definition and that word.

Notes: "a kind not yet built is a refusal, never a silent pass" (design Decision 14, for `proofs`). The schema refuses it at the key, and the lint refuses it again by the definition's name, since the lint runs alone too. This is July's event: a record `kind: tarball-repackage` before that kind had its Renovate rule fails until the kind is built.

### FR-4: The source fits its kind (Req 7.16)

IF an active definition's source address does not fit its record's kind, or its record's kind does not admit its record's proof of origin, THEN THE CI Pipeline SHALL fail validation naming that definition and that address or that proof.

Notes: a source address is the `url:` of each file under the definition's `contents.builds[].contents.files`, not its `home-url:` or `bug-report-url:`. What each kind admits is what its Renovate rule and its daily check reach today:

| Kind | Every source address | Proofs it admits | New versions noticed by | Daily origin check |
| --- | --- | --- | --- | --- |
| compile-from-source | `git+https://github.com/<owner>/<repo>.git#<ref>` | signed-tag, signed-commit | `renovate.json5:81-87`, github.com only | GitHub's verification of the tag or commit, `check-authenticity.sh:104-119` |
| tarball-repackage | an `https://` address on `dl.grafana.com` | cross-origin-checksum | `renovate.json5:114-147`, dl.grafana.com only | the checksum sidecar and the version statement agree, `definition-lib.sh:537-543` |

So a git source on another host than github.com, which `lint-pins.sh` accepts today, fails here: Renovate would not see it and the daily check could not verify it. And a second vendor's finished program is a new kind, as ADR 0002 (`:113`) and RFC 0003 say: its addresses and its version statement are a kind's code, not a record's data. The kinds and what they admit are written in the lint, beside the lines they mirror.

### FR-5: The stated proof equals the record (Req 7.16)

IF an active definition states in its `# authenticity:` comment a proof of origin other than its record's THEN THE CI Pipeline SHALL fail validation naming that definition and both proofs.

Notes: the comment stays where the update scripts write it, with what was verified and when (the owner's choice A). The class is read with `authenticity_class` (`definition-lib.sh:405-412`), the reader the five scripts use. A definition without the comment is refused by `lint-pins.sh` today; here it is named as stating no proof.

### FR-6: The live exercise and its record (Req 7.11)

THE Repository SHALL record one live refusal on its task 21.6 pull request, restored by its next commit: one product record's kind changed in `catalogue-policy.yaml` alone and refused by validation naming that definition.

Notes: the precedent is 7.10's runner half, drilled on #513 by changing the policy file alone. Drafted: valkey's record becomes `kind: tarball-repackage`; validation names valkey, whose source `git+https://github.com/valkey-io/valkey.git#9.2.1` does not fit that kind, and whose `signed-commit` that kind does not admit. No definition changes, so no image is built differently. Rehearsed locally first. Ledger row 7.16 exercised; one LOG entry.

### FR-7: Named for a reader (Req 7.1, 7.4, 9.21)

THE Repository SHALL name the product record in `catalogue-policy.yaml`'s comment at its key, in `docs/user-manual.md`, in `docs/CONVENTIONS.md` and in `docs/lanes.md`.

Notes: the manual: the lint's row in the script table, a step of "Add an image definition" (its record in the same pull request), the glossary's "Archetype" pointing at the record, one troubleshooting row. CONVENTIONS: where it says one manager per archetype, and its rule "Deactivating a definition" (`:430`), whose exception for a `none` proof gains the record, commented out; the manual's "Deactivate a definition" and "Add an image definition" the same. `docs/lanes.md`: a row beside "Definition registry".

### FR-8: What stays as it is (Req 7.16)

THE Repository SHALL keep every definition file, `renovate.json5` and the policy file's `active_set` and `proofs` as they are on main.

Notes: no image is rebuilt; no Renovate rule moves; no script takes its behaviour from the record in this track, the readers of the class keep reading the comment, and the record holds it.

## Scope

### In scope

- `products` in the policy file and the schema (FR-1)
- One lint with a suite, run in validate: FR-2 to FR-5
- The live exercise, ledger row 7.16 and the LOG entry (FR-6); the documents (FR-7)

### Out of scope

- The update track in the record (option B) and the proof class moved out of the comment (option C), not taken on 2026-12-11
- A new kind: a git server other than GitHub, a second vendor's finished program (RFC 0003, "Two kinds an adopter will ask for first"; question 7)
- Tiers, kind folders and the substrate (RFC 0003 question 1: they wait for the successor unless the owner says otherwise)
- `active_set` and `proofs` moved into the record; the `smoke` proof (task 17.5)

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 7.7 amended, 7.16 added | spec | in this pull request | The criteria, ledger row 7.16 awaiting, the task entry |
| The schema of task 21.2 | code | merged (#494) | `products` is a key of it |
| `definition-lib.sh`'s readers | code | on main | `authenticity_class`; the definitions are the directories under `image/` |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| An update script writes another class into a definition's comment | low | that Renovate pull request fails validation naming the definition, until the record follows | Measured: both scripts read the class before they verify and write the same class back (`refresh-definition.sh:77`, `refresh-grafana.sh:208-209`); a class changes only by hand, and then the record changes beside it |
| A pull request open at the merge adds a definition | low | it fails naming the definition until its record is written | That is the check working; open pull requests that add a definition are listed in the second pull request's body |
| The other session's grafana update restamps grafana's comment | happened: #514, merged 2026-12-11, grafana 13.1.7 to 13.1.11 | none: `image/grafana/image.yaml:60` still says `cross-origin-checksum` | The record holds the class, not the verified version or date |

## Open questions (the owner's calls)

Each is put in the pull request that carries this spec, with its options and costs, drafted to its recommendation.

- [x] 1. The kinds' names: the manual's archetype words, `compile-from-source` and `tarball-repackage` (drafted), or RFC 0003's sketch, `git-tag` and `vendor-tarball`? The owner's answer on #515, 2026-12-11: the manual's words.
- [x] 2. Which definitions have a record: every definition directory under `image/`, active or not, or the active set only, as `proofs`? The owner's answer on #515, 2026-12-11: the active set only, and "in practical terms commenting out should be practiced to compare to later states": a deactivation comments the record out. The first draft was every directory, from CONVENTIONS' "removing its line, and only that"; Req 1.13, 1.14 and 5.10 point the other way, as FR-2's notes say.

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.7, 7.11, 7.12, 7.16; Req 1.3, 1.7, 1.10, 1.17; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file", Decision 8 (b), Decision 14
- `scripts/definition-lib.sh` (`authenticity_class`, `AUTHENTICITY_CLASSES`); `scripts/lint-pins.sh:506-669`; `scripts/check-authenticity.sh`
- `renovate.json5:81-87`, `:114-147`; `test/renovate/managers.test.mjs`
- `catalogue-policy.yaml`, `active_set`, `proofs`; `catalogue-policy.schema.yaml`
- [ADR 0002](../../../docs/decisions/0002-grafana-upstream-tracking.md); [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md)
