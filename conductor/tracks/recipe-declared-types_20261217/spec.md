# Track specification: The consumer recipe verifies every declared attestation type, and no other

## Overview

**Track ID:** recipe-declared-types_20261217
**Type:** bug
**Priority:** low (no clock: this repository declares the SPDX SBOM and the OpenVEX, and its recipe is right for them; a fork that declares otherwise gets a recipe that does not match its policy)
**Created:** 2026-12-17
**Author:** the owner, drafted by the agent
**Spec source:** the owner's answer of 2026-12-17 on point 1 of #551 (A: left as it was in the Kyverno track) and the owner's request of the same day to set it up as a track of its own; `.specs/dhc-catalogue-mvp/tasks.md` task 25.1

### Description

The consumer recipe is the block of `cosign` commands that `scripts/render-verification.sh` writes into README.md and the manual between their markers, from `catalogue-policy.yaml`'s verification section (Req 7.8). Req 2.25 asks it to state the identities the verification policy admits for the signature and for each attestation type, and the daily smoke test runs it unchanged against a published digest (Req 9.13).

The policy follows the declaration: since task 22.6 it demands each type under `verification.required.attestations` from that type's roles, and no type that is not declared. The recipe does not. It always writes the SPDX SBOM step from the releaser, and the OpenVEX step from the declared OpenVEX roles, or from the releaser when none are declared; it never writes a step for `cyclonedx` or `vuln`.

Measured on 2026-12-16 by the test agent of task 22.6 (slice 5.1c2), on copies of this repository's policy file:

- **`attestations: {}`:** the policy demands no attestation; the recipe still verifies the SPDX SBOM and the OpenVEX. On a fork whose images carry neither, the recipe fails on every image its policy admits.
- **`cyclonedx: [releaser]` declared beside today's two:** the policy demands a CycloneDX attestation from the releaser; the recipe says nothing of it, which Req 2.25's "for each attestation type" does not allow.

## Functional requirements (EARS)

### FR-1: One step per declared type (Req 2.25, 7.8)

WHEN the renderer writes the consumer verification instructions THE renderer SHALL write one verification step for each attestation type declared under `verification.required.attestations`, naming that type and admitting the identities of its declared roles, and SHALL write no step for a type that is not declared.

**Acceptance criteria:**

- [ ] The renderer's suite: an empty map renders no attestation step; `cyclonedx: [releaser]` renders its step from the releaser alone; `vuln: [releaser, re-attester]` renders its step admitting either role, as the OpenVEX step does today; each case seen failing first
- [ ] For a type of two roles, the step's grouping is the OpenVEX step's (`{ a || b; } | jq`, measured 2026-09-08 by the consumer smoke test)

### FR-2: What stays (Req 9.13, 7.9)

THE Repository SHALL keep the recipe blocks of README.md and the manual byte for byte as they are for today's declaration (the SPDX SBOM from the releaser, the OpenVEX from either role), so that the daily smoke test runs the same commands.

**Acceptance criteria:**

- [ ] `scripts/render-verification.sh --check .` green on this repository with no re-render
- [ ] A suite case renders today's declaration in a sandbox and holds both blocks byte for byte (plan task 1.4)

### FR-3: The evidence (Req 7.11)

THE Repository SHALL record this track's change in its ledger and LOG.

**Acceptance criteria:**

- [ ] Ledger row 7.8 names the suite's cases; one LOG entry

## Scope

### In scope

- The recipe part of `scripts/render-verification.sh` and its suite; the manual's description of the recipe

### Out of scope

- The verification policy (it follows the declaration since task 22.6)
- The consumer smoke test's own logic, the provenance step (Req 2.25's second half, which follows `release.provenance`), cosign v3 (register row M5)

## Dependencies

- None open. Task 22.6 (#551) is merged.

## Risks

| Risk | Mitigation |
| --- | --- |
| A change to the shared template alters this repository's blocks, and the daily smoke test then runs other commands | FR-2's byte-for-byte check, held by the drift check on the pull request |

## Open questions (the owner's calls)

1. **What a `cyclonedx` or `vuln` step prints.** Drafted: the predicate, as the SBOM step does (`jq -r '.payload | @base64d | fromjson | .predicate'`). The other choice is the verification alone, with no output.

## References

- `scripts/render-verification.sh` (the snippet part); `scripts/render-verification_test.sh` case 13 (the policy's demands per declared type, task 22.6)
- LOG 2026-12-17, "verify-catalogue-images in the image kind"; the Kyverno track's deviations log, the row of 2026-12-17 on the two older gaps
