# Track specification: The five provenance values reach the policy and the recipe as declared, whatever characters they hold

## Overview

**Track ID:** provenance-value-escapes_20261217
**Type:** bug
**Priority:** low (no clock: today's five values are URLs, a path and a ref, and none holds such a character)
**Created:** 2026-12-17
**Author:** the owner, drafted by the agent
**Spec source:** the owner's answer of 2026-12-17 on point 2 of #551 (A: left as it was in the Kyverno track) and the owner's request of the same day to set it up as a track of its own; `.specs/dhc-catalogue-mvp/tasks.md` task 25.2

### Description

`catalogue-policy.yaml` declares five provenance expectations under `verification.provenance.expectations` (Req 2.28). `scripts/render-verification.sh` writes each value as a JSON string literal, `json.dumps(value, ensure_ascii=False)`, in two places: into the verification policy's CEL validation, inside a YAML block scalar, when `release.provenance` is `required`; and into the jq program of the recipe's provenance step, when it is not `off`.

With `ensure_ascii=False`, three characters pass unescaped: U+0085 (next line), U+2028 (line separator) and U+2029 (paragraph separator). PyYAML, which this repository's suite and YAML readers use, reads them as line breaks (YAML 1.1), so inside the block scalar a value holding one would not come back as declared. Found by the GREEN agent of task 22.6, slice 5.2, on 2026-12-16, read from PyYAML's rules and not run against a rendered file. The old kind's double-quoted scalar had the same edge.

A made-up example: an expectation declared as `refs/heads/main` followed by U+2028. PyYAML reads the rendered policy's comparison back with a line break where the character was, and nobody has measured what Kyverno's YAML reader, CEL and jq make of it.

## Functional requirements (EARS)

### FR-1: Measured first (Req 2.28, 7.8)

THE Repository SHALL measure, before any change and for each of the three characters, what each reader makes of a value holding it: the rendered policy read back by PyYAML and loaded by the pinned Kyverno, the CEL comparison on a payload holding that value, and the recipe's jq program on the same payload, each with the character written raw and written escaped (` `).

**Acceptance criteria:**

- [ ] A note under `data/` with every reading, the commands and the tool versions; nothing run against the registry

### FR-2: Refused or escaped (Req 2.28, 7.8)

IF a declared provenance expectation holds a character that the measurement shows cannot reach every reader as declared THEN THE renderer SHALL refuse the declaration with one line naming the key and the character, and SHALL write nothing (open question 1, drafted).

**Acceptance criteria:**

- [ ] The renderer's suite: one case per character, each seen failing first; the refusal in the form case 9d already holds for a faulty declaration
- [ ] A value of ordinary characters renders as today

### FR-3: What stays (Req 7.9, 9.13)

THE Repository SHALL keep this repository's rendered policy and recipe blocks byte for byte as they are.

**Acceptance criteria:**

- [ ] `scripts/render-verification.sh --check .` green with no re-render

### FR-4: The evidence (Req 7.11)

THE Repository SHALL record the measurement and the change in its ledger and LOG.

**Acceptance criteria:**

- [ ] Ledger row 2.28 or 7.8 names the note and the suite's cases; one LOG entry

## Scope

### In scope

- The five values' path through `scripts/render-verification.sh` into the policy and the recipe; its suite

### Out of scope

- Other declared values (registry, identities, issuer, log): they are held by the schema's patterns
- `scripts/check-provenance.sh`, which reads the five from the policy file itself, not from a rendering

## Dependencies

- None open. Task 22.6 (#551) is merged.

## Risks

| Risk | Mitigation |
| --- | --- |
| The measurement shows a reader that accepts the raw character, and the refusal then forbids a value that would have worked | Open question 1 is answered after the measurement; the drafted refusal is kept only if one reader fails |

## Open questions (the owner's calls)

1. **Refuse or escape.** Answered by the owner on 2026-12-18: A, refuse by name, after the measurement (`data/provenance-value-escapes-2026-12-17.md`: written raw, the character makes PyYAML and yamllint stop at a syntax error, Kyverno 1.20.0 drop the whole policy with 0 rules and exit 0, and the smoke test's parser split the provenance step in two; written escaped, every reader gets the value). Drafted: refuse by name, because a line separator in a URL, a path or a ref is a mistake, and a refusal holds in both renderings with one check. The other choice is to escape each value (`ensure_ascii=True`) in both renderings, if FR-1 shows that CEL and jq read ` ` as the character.

## References

- `scripts/render-verification.sh`, the provenance validation and the recipe's provenance step; `scripts/render-verification_test.sh` cases 9a, 9d and 10d
- LOG 2026-12-17, "verify-catalogue-images in the image kind"; the Kyverno track's deviations log, the row of 2026-12-17 on the two older gaps
