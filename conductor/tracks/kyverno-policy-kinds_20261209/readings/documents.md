# Kyverno kind migration: change surface in documents and specifications

**What was read, and how.** Worktree `/workspace/repos/dhc-pipeline/kyverno-track` at commit `00ca296856636e62888a0c634a06c432a1237f5a`; all paths below are relative to it. Read-only: no file changed, no network, no repository script run. The reading was keyword-led (kyverno, ClusterPolicy, admission, admit, verification policy, policy gate, chart gate, rendered, podSecurity, restricted, verifyImages, autogen, must-reject, control digest, `policies/`, the four policy names, render-verification, verify-catalogue), then each hit passage was read in context. Read in full: requirements.md Req 2, 4, 5, 7, 9, lines 258-270 and the amendment notes; ADR 0003; ADR 0005. Everything else was read by hit passage. Classes: **(a)** names the legacy kind or a legacy-only feature and becomes wrong; **(b)** states a Kyverno version as a fact; **(c)** behaviour that must stay true; **(d)** an owner decision the migration reopens; **mention** = names the topic, binds nothing.

## Short answers to the three questions

**1. Does any EARS criterion name the policy kind, a rule name or a Kyverno version?** No.
- One criterion names the tool: Req 4.6 says "Kyverno policies" (requirements.md:182).
- The kind, a rule name and a Kyverno version appear in no criterion.
- The nearest text is a dated amendment note, not a criterion (requirements.md:48): "The standard is pinned at a Kubernetes version, v1.32 today, so a Kyverno upgrade cannot change it unseen." That sentence describes the legacy `validate.podSecurity` version pin.
- One closed track's own EARS clause does name the legacy shape: conductor/tracks/slsa-build-l2_20261028/spec.md:80 ("one more attestation of the existing image entry", and the rendered policy "SHALL equal the one rendered before this track").

**2. Which criteria must be amended, and which only need ledger or design text?**
- **By wording, none must change.** Req 2.10, 2.20, 2.23, 2.24, 2.25, 2.28, 2.29, 4.6, 6.58, 6.61, 7.7, 7.8, 7.9, 7.13 and 9.19 are kind-neutral promises the new policies must still meet.
- **Conditional (see "Unsure"):** Req 4.6 only if the new policy cannot hold the whole restricted standard; Req 2.23 and 2.28 only if the new image kind cannot express the admission condition as written.
- **The requirements file still needs text:** a new dated amendment note (every change has one), and the line-48 sentence on the version pin becomes wrong.
- **Ledger rows to touch** (docs/live-evidence.md): 2.10, 2.20, 2.23, 2.24, 2.28, 4.2, 4.3, 4.6, 7.8, 7.9, 7.13; 7.6 lists the Kyverno bump pull request. Row 2.28's evidence names "Kyverno 1.19.2" and "that rendered shape".
- **Design text to touch:** design.md items 3, 6, 7, 9, 17, 25, 27, 28, 29 and 36 below, plus ADR 0003 (note of 2026-12-05) and ADR 0005 (decision 1, the amendment, the deprecation consequence).
- **Procedural criteria that bind the migration pull request:** Req 7.5 and 7.6 (the pin and its checksum), 7.11 (a live exercise with ledger row and LOG entry), 9.15 (trust-boundary row), 9.21 ("SHALL change a lane's diagram in the pull request that changes the lane").

**3. Is there a statement of which Kyverno versions a consumer needs?** No, nowhere.
- No document tells a consumer how to install or apply the policies. The published recipe in README.md:80-110 and docs/user-manual.md:163-193 is cosign, trivy and grype only.
- The only "install" statement is docs/lanes.md:1108: "The consumer then runs the recipe by hand, or installs the policy in a cluster; nothing in this repository installs it in one."
- Version statements exist only as measurement facts: 1.18, 1.18.2, 1.19.0, 1.19.1 and 1.19.2, all about the pinned CLI.
- docs/lanes.md:1183 says "this repository applies it only through the CLI", and data/cosign-bundle-coexistence-2026-11-11.md:316 and :469 say admission in a cluster was never measured.

**Owner decisions the inventory shows as reopened (class d):**
- **F16, 2026-11-24:** "option 2 [...] its rule becomes Kyverno's built-in `validate.podSecurity` at level `restricted`, with a pinned Kubernetes version (not `latest`)"; "Option 1 not taken: a subset of restricted" (review.md:263).
- **cosign stays on v2, 2026-08-22, re-decided 2026-12-05:** its second condition is written in legacy terms, "the admission policy moves to `type: SigstoreBundle` with a plan for the digests signed with v2" (CONVENTIONS.md:819, ADR 0003:144-153, LOG 2026-12-05).
- **Provenance storage, 2026-11-13:** stored in cosign's attestation layout, "no second `verifyImages` entry; the existing one gains the provenance attestation" (design.md:1245-1295, ADR 0005 amendment).
- **The open decision itself:** "when to migrate, and whether the 2.28 rule of task 18.5 is written in the old kind or the new one" (tasks/todo.md:93-102). Task 18.5 was built in the old kind.
- **Recorded decision, undated in the documents read:** one `kyverno apply` per digest "because a batch verdict was measured wrong on 2026-09-03" (lanes.md:1211), a legacy-kind measurement.

---

## Inventory by file

### .specs/dhc-catalogue-mvp/requirements.md (32)

Amendment notes:
1. :22, :26 (mention) "Cluster A [...] added Req 1.9, Req 2.7 to 2.26, Req 6.35 to 6.37 and Req 7.7 to 7.10". Origin of 2.23, 2.24, 7.8, 7.9; the final cleanup amended 2.23. No kind named.
2. :33 (c) "A provenance amendment (2026-10-28 [...]) amended 2.9, 2.10, 2.23, 2.25 and 7.7 and added 2.27 to 2.29 and 9.19". The 2.28 rule belongs to this history; a new note has to sit beside it.
3. :38 (c) "Build L2 and above are claimed only where the verification policy demands them, the provenance mode `required`". The claim hangs on what the rendered policy demands.
4. :48 (a)(d) Chart-gate amendment, "the owner's decision of 2026-11-24": "The standard is pinned at a Kubernetes version, v1.32 today, so a Kyverno upgrade cannot change it unseen." Wrong once no `validate.podSecurity` exists. The same note fixes the split (c): "What the standard does not check, the exact UID and GID 65532 and a read-only root filesystem (4.3), stays with the live assertions of 5.4."
5. :78 (c) Addresses amendment: the log's address stood "as text in `scripts/render-verification.sh`"; 7.13 has it taken from the file "in every artifact rendered with that address".
6. :80 (c) "Criterion numbers are stable identifiers: a removed number is retired, never reused". Any new criterion takes a new number; `scripts/lint-live-evidence.sh` then wants a ledger row.

Criteria (quoted in full where they name the policy, the gate, the rendered policy or pod security):
7. :124 Req 2.10 (c) "WHILE a digest is referenced by a catalogue tag and carries a cosign keyless signature, an SPDX SBOM attestation, an OpenVEX attestation and BuildKit provenance, and, where its catalogue policy file's provenance mode is required, a SLSA provenance attestation that criterion 2.28 admits, THE Catalogue SHALL treat that digest as published."
8. :132 Req 2.20 (c) "THE Catalogue SHALL count toward criterion 2.10 only a signature and only attestations whose certificate identities criterion 2.23 admits for that signature or for that attestation type."
9. :134 Req 2.22 (c, clause) "[...] and SHALL apply criteria 2.21 and 2.24 to that enumeration." The proof's input is the daily enumeration.
10. :135 Req 2.23 (c) "THE Repository SHALL publish under policies/ a verification policy that admits an image from its declared registry namespace solely on a cosign keyless signature whose certificate issuer is https://token.actions.githubusercontent.com and whose certificate identity is exactly this repository's build workflow at refs/heads/main, together with an SPDX SBOM attestation from that same identity and an OpenVEX attestation from either that identity or this repository's rescan workflow at refs/heads/main, and, where its catalogue policy file's provenance mode is required, the SLSA provenance attestation criterion 2.28 describes." Binds the directory `policies/`, "solely", exact identity, and "either" identity for OpenVEX.
11. :136 Req 2.24 (c) "WHEN a scheduled rescan runs THE Scan Pipeline SHALL apply that verification policy to every digest a catalogue tag references and to one unsigned control digest held under a catalogue repository, and SHALL report any tag-referenced digest that policy rejects or a control digest that policy admits as a failure of that run."
12. :137 Req 2.25 (c) "THE Repository SHALL state in its consumer verification instructions which certificate issuer and which exact certificate identities its verification policy admits for the signature and for each attestation type, each identity anchored to its workflow file and ref, SHALL, unless its catalogue policy file's provenance mode is off, state which digests carry a SLSA provenance attestation and give one step verifying it against that issuer, the build workflow's identity and the expectations criterion 2.28 names, SHALL, where that mode is off, state that its releases attest none, and SHALL state that BuildKit provenance is attached at build time as supplementary detail that no policy verifies."
13. :140 Req 2.28 (c) "WHERE its catalogue policy file's provenance mode is required THE verification policy SHALL admit an image only with a SLSA provenance attestation signed under this repository's build workflow identity at refs/heads/main whose builder identity, build type, source repository, workflow path and ref equal the expectations that file declares." Measured in the legacy kind only (ADR 0005:130-133).
14. :141 Req 2.29 (c) "WHILE its catalogue policy file's provenance mode is report THE Scan Pipeline SHALL report at least once per day, for every supported digest, whether it carries a SLSA provenance attestation that criterion 2.28 would admit, and SHALL not fail that run on an absent one." Held by cosign and jq, worded against what the policy "would admit".
15. :179 Req 4.3 (c) "THE Chart Adaptation SHALL enforce restricted Pod Security Standard settings: runAsNonRoot true, UID and GID 65532, readOnlyRootFilesystem true, allowPrivilegeEscalation false, all capabilities dropped, and seccompProfile RuntimeDefault."
16. :182 Req 4.6 (c) "WHEN a chart renders in CI THE Policy Gate SHALL evaluate rendered manifests against Kyverno policies requiring digest pinning, allowed registries, and the restricted Pod Security Standard for each pod and every one of its containers, init containers and ephemeral containers." Names the tool, not the kind. Binds the three subjects, "each pod and every one of its containers, init containers and ephemeral containers", and "rendered manifests" (charts render Deployments, so the policies must reach pod templates).
17. :197 Req 5.4 (c) "WHEN pods are Ready THE Test Suite SHALL assert live pod securityContext matches restricted profile settings, including UID 65532 and read-only root filesystem."
18. :260 Req 6.58 (c) "THE Scan Pipeline SHALL read a previously attested OpenVEX document and attested scan reports only through a verification admitting those identities criterion 2.23 admits for each attestation type."
19. :263 Req 6.61 (c) "WHERE that catalogue policy file enables its catalogue page WHEN a scheduled rescan completes THE Scan Pipeline SHALL render from that run's status data, enumeration, admission proof and exception report one static page showing, per definition, its declared tags, each digest they reference with its platforms, whether that digest was scanned, attested and admitted by that verification policy that day, [...]". The page needs a per-digest verdict from the proof.
20. :281 Req 7.4 (c, clause) "IF a pull request violates a convention whose rule in CONVENTIONS.md names a check THEN THE CI Pipeline SHALL fail with a message identifying that convention." Three CONVENTIONS rules name policy files as their check.
21. :282 Req 7.5 (c, clause) "SHALL pin that executable to an exact version and SHALL verify its download against a checksum recorded in this repository". Applies to the Kyverno CLI bump.
22. :283 Req 7.6 (c) "IF a pinned third-party executable has a newer released version THEN THE Renovate Automation SHALL open a pull request updating that pin."
23. :284 Req 7.7 (c) "THE Repository SHALL declare in one committed catalogue policy file [...] every verification input that criteria 2.23 and 2.28 name, its registry namespace, [...] its transparency log's address, and every address its scripts and workflows fetch a feed from."
24. :285 Req 7.8 (c) "THE CI Pipeline SHALL render that verification policy under policies/ and those consumer verification instructions from that catalogue policy file's verification section." Names only "that verification policy"; restrict-registries rides the "Req 7.9 pattern" by design text.
25. :286 Req 7.9 (c) "IF a rendered verification artifact differs from its committed copy THEN THE CI Pipeline SHALL fail validation naming that artifact."
26. :288 Req 7.11 (c, clause) "SHALL record for every mechanism these criteria name one live exercise, natural or induced, with its evidence [...] in a ledger under docs/ and in triage/LOG.md". The exercised rows for 2.23, 2.24, 4.6, 7.8, 7.9 are evidence of the legacy mechanism.
27. :290 Req 7.13 (c) "THE Repository SHALL take that transparency log's address and each feed address from that catalogue policy file in every script that asks that log or that feed and in every artifact rendered with that address, and SHALL keep no such address as a default of a script's own."
28. :311 Req 9.10 (c) "[...] a CODEOWNERS file naming a maintainer for each lane: triage/, image/, chart/, policies/ and .github/." Binds the directory name.
29. :314 Req 9.13 (c, clause) "SHALL run at least once per day its published consumer verification instructions, the published commands, unchanged". The recipe comes from the same renderer as the policy.
30. :316 Req 9.15 (c) "THE Repository SHALL publish a trust-boundary table listing every component with its owner class [...] and any declared seam alternative." The table has a kyverno row.
31. :320 Req 9.19 (c) "[...] SHALL claim Build L2 or any level above it only where its verification policy demands what that level requires, its catalogue policy file's provenance mode being required."
32. :322 Req 9.21 (c) "[...] one diagram per lane of its pipeline whose every step names the criterion it rests on [...] and SHALL change a lane's diagram in the pull request that changes the lane."

### .specs/dhc-catalogue-mvp/design.md (38)

1. :32 (mention) Non-Goals: "mongodb / kyverno / istio images or charts". Kyverno as an image.
2. :55, :61 (c) High-Level Architecture: `POL[policies/ Kyverno]`; `CI[PR gates: schema, build, ct, kind e2e, trivy+VEX, kyverno]`.
3. :90 (a)(c) Technology Stack: "| Policy gate | Kyverno CLI against rendered charts | Reuses owner's lab policies; admission-shaped CI gate |". "Reuses owner's lab policies" stops being true once rewritten.
4. :95 (b) "The table names no tool versions: each is declared once, in [...] `scripts/install-tool.sh`". The rule on where a version fact may live.
5. :137-138 Decision 4 (mention) "Pin the upstream chart at one exact version [...]". lanes.md cites "Req 4.6 · Decision 4" for the Kyverno gate, yet Decision 4 holds no sentence on the gate. Outside the stack row, no key decision records the gate's tool or kind.
6. :162-164 Decision 6 (b)(d) "(ADR 0003, measured 2026-08-22 against vexctl, Trivy, cosign v2 and v3, and Kyverno; cosign stays pinned on the v2 line because v3's bundle layout is invisible to Kyverno 1.18 and Trivy 0.72)".
7. :189-199 Decision 6 (a)(c) "Each role is one attestor list in the Kyverno `verifyImages` rendering (signature attestors, then per-predicate-type attestors), proven daily over every tag-referenced digest and one unsigned control (Req 2.20, 2.23 to 2.25)." Must stay: the role model, "A fork adds roles as lines [...] never by widening an existing role".
8. :259-262 Decision 6 (c) "the Kyverno policy and the README and manual verification snippets are rendered from the `verification` section by a tested script [...] so the consumer instructions cannot drift from the policy (Req 7.8, 7.9)."
9. :286-290 Decision 6 (a)(c) "`render-verification.sh` writes it for every attestor of the admission policy and `reattest.sh` asks it [...] None keeps a default". "every attestor" is the legacy structure.
10. :304-317, :331-343 Decision 6 (c) "the verification proof over every tag-referenced digest plus the control digest, Req 2.24"; "the four assertions inside `invariants` run independently and fail the step together".
11. :356-358 (c) "Equality must be proven, and now by the same identities admission is."
12. :421-422 Decision 7 (c) "superseded tag-referenced digests keep every knowledge artifact, daily scans, attested reports, the re-attested VEX document and the verification proof". The new policy must still admit every superseded and legacy digest.
13. :432-436 Decision 7 (c) "the compensating controls are the role split (it cannot mint a signed digest, Req 2.23) and the daily invariants over every tag-referenced digest in the same run (Req 2.24, 6.45)."
14. :698-700 Decision 9 (c) "Req 2.24's must-reject control is minted fresh in the successor (an unsigned manifest pushed by digest, untagged so it is frozen under Req 2.11)".
15. :734-738 Decision 10 (c) "the README's consumer recipe (rendered with the manual's from one source, held equal by render-verification.sh --check) runs daily".
16. :846-850, :913-914 Decision 11 (c)(d) "the render-and-policy chart gate keeps checking every chart directory as validation, so the reference tree cannot rot [...] (the recorded every-chart decision of task 5.5 stands)".
17. :869-874 Decision 11 (a)(c) "the second Kyverno policy, `restrict-registries`, hand-written with the namespace in three places, now rendered by `render-verification.sh` and drift-checked by the same validate step". "three places" is the legacy pattern shape.
18. :884-886, :952-953 Decision 11 (c) "One fixture literal remains by design: `policies/tests/resources.yaml` names the reference namespace, the one file a fork edits with the value"; "the Kyverno fixture's, are register rows M21 and M22". Wrong if the new fixtures put the namespace in more than one file.
19. :960-975, :1002 Decision 12 (c) "the admission proof's per-digest verdicts"; "Platforms and the admission verdict join the status JSON per digest (additive, schema version unchanged)".
20. :1052-1054 Decision 13 (c) "(its re-attestations would carry an identity the policy does not admit)".
21. :1068-1070 Decision 14 (c) "Kyverno's require-image-digest checks only that the reference is a digest, the e2e pull is what demands it exist".
22. :1150-1152 Decision 15 (c) "the verification policy admits only the build workflow's identity on main, so nothing built elsewhere is admitted". The L2 "hosted build platform" reading rests on it.
23. :1156-1159 Decision 15 (c) "which no verifier (cosign `verify-attestation`, Kyverno, slsa-verifier) reads, and the policy never asks (Req 2.25 says so)".
24. :1197-1203 Decision 15 (c) "the rendered policy demands it where required (2.23, 2.28) [...] and never claims above what the policy demands (9.19)".
25. :1213-1216 Decision 15 (b)(d) "what verifies it (the pinned Kyverno for 2.28, a consumer command for 2.25, the smoke test for 9.13) is measured first (task 18.2, ADR 0005); if only cosign v3 reads it, ADR 0003's major gate is the owner's call".
26. :1228-1230 Decision 15 (c) "`required`, the successor's position from its seed (task 12.1): attested, and the rendered policy demands it (2.23, 2.28)."
27. :1245-1262, :1288-1294 Decision 15, amendment of 2026-11-13 "(the owner's call)" (d): "the provenance is stored in cosign's attestation layout, and no bundle sits beside the digest"; "moving every signature and attestation to bundles is the path, behind ADR 0003's gate". The verifier half was measured for the legacy `Cosign` entry only.
28. :1273-1276 Decision 15 (a)(b) "Kyverno 1.19.2 admits it through the existing `Cosign` entry with the five expectations and refuses a wrong ref and a wrong identity, and needs the chain annotation to do so". The unpack's chain annotation exists for this verifier.
29. :1294-1295 Decision 15 (a)(d) "ADR 0005 is amended the same day: no second `verifyImages` entry; the existing one gains the provenance attestation where the mode is `required`."
30. :1716 Onboarding (c) "chart gate: render + Kyverno (the reference is a digest; the registry is not consulted)".
31. :1736-1738, :2194 (c) "Consumed by: ct, kind e2e, kyverno gate."; "`chart.yml` (ct lint + kyverno over rendered charts)".
32. :2253, :2262-2265 (c) "`install-tool.sh <kind|kyverno|helm|ct|syft|crane|vexctl|cosign|lychee>` installs exactly one tool per call"; "a bump PR fails its own install until the new digests are recorded".
33. :2377 Error Handling (c) "| Tag-referenced digest rejected by the verification policy, or the control digest admitted | daily invariants step fails the rescan run | 2.24 |".
34. :2378 Error Handling (c) "| Rendered verification artifact, workflow cron, job permissions, dispatch inputs [...] drift from `catalogue-policy.yaml` | validate.yml fails naming the artifact or value | 7.9, 7.10 |".
35. :2419 Testing Strategy (c) "kyverno CLI over every chart's rendered manifests (digest, registry, the restricted Pod Security Standard on the pod and every container) on each PR".
36. :2427 Security Considerations (a)(c) "restricted PSS enforced twice (chart overrides + kyverno gate). The gate (`policies/require-nonroot.yaml`, Kyverno's `validate.podSecurity` at level restricted, version v1.32) reads the pod and every container, init and ephemeral container included (finding F16)".
37. :2443 (c) "Build L2 and above only where the verification policy demands them (Req 9.19 as reworded 2026-11-30)".
38. :2466 (mention, historical plan) "cert-manager + grafana chart adaptations + kyverno gate."

### .specs/dhc-catalogue-mvp/tasks.md (24)

No task entry names the ClusterPolicy migration. Open group boxes: 12, 15, 16, 17, 20, 21.

1. :6-10 task 1.1 [x] (a, history) "Port lab Kyverno policies into `policies/` (require-image-digest, restrict-registries → `ghcr.io/mm-weber/dhc`, require-nonroot)"; Req 7.1, 4.6.
2. :80-83 task 5.5 [x] (c) "`ct lint` + kyverno CLI over rendered manifests (digest, registry, nonroot), every chart on every PR"; Req 4.6. The every-chart decision.
3. :161 task 8.1 [x] (c) "states `runAsNonRoot` at **pod** level where `require-nonroot.yaml` then read it (since 2026-12-02 it holds the restricted Pod Security Standard on the pod and every container, finding F16)".
4. :163 task 8.1 [x] (a) "the chart gate failed on `require-image-digest` [...] the gate renders all four charts at `fail: 0`". `fail: 0` is the legacy CLI's summary wording.
5. :180-188 task 8.4 [x] (a)(c) :181 "rendered **pass 3, fail 0** across all three policies"; :182 "Kyverno `pattern:` has no character classes, so this wants a `foreach` + `deny` on `regex_match('^[^@]+@sha256:[a-f0-9]{64}$', …)`"; :184 "`request.object.spec.[containers, initContainers, ephemeralContainers][]`"; :185 "Charts render Deployments, so `autogen-check-image-digest` is the rule the gate actually runs [...] 13/13 in `kyverno test`". Must stay: a full 64-hex digest on all three container lists, a placeholder fails, a failing Deployment fixture.
6. :196-201 task 8.6 [x] (c) "kind and kyverno pinned by version + sha256 in `scripts/install-tool.sh` [...] Deduplicates the twice-declared `KYVERNO_VERSION` (chart.yml + validate.yml) into the one script."
7. :207 task 8.7 [x] (mention) "verified by local render + kyverno gate at `fail: 0`".
8. :213-214 task 9.1 [x] (b) "cosign v2.6.0/v3.1.2 and Kyverno 1.18.2 all accept the empty list"; "cosign v3's bundle layout is invisible to Kyverno 1.18.2 and Trivy 0.72.0 (measured, ADR 0003)".
9. :240-244 task 9.6 [x] done 2026-09-02 (a)(c) "The policy's admission condition stays signature plus SPDX plus OpenVEX; CycloneDX and the scan report are attested for consumers and for the comparator, not required for admission"; "each role an attestor list"; "a `policy-controller` `ClusterImagePolicy` rendering is a fork's addition, not shipped"; :242 "it lives under a catalogue repository so the policy's `imageReferences` match it, carries no signature [...] The proof lives in the cron rather than in `kyverno test` fixtures because the set of digests it must admit changes daily (the CLI can reach a registry with `--registry`)". Req 2.20, 2.23, 2.24, 2.25.
10. :248-252 task 9.8 [x] done 2026-08-26 (c) "`scripts/render-verification.sh` (+ `_test.sh`) renders `policies/verify-catalogue-images.yaml` and the fenced verification snippets [...] `validate.yml` re-renders and fails on any diff against the committed copies, naming the artifact (Req 7.8, 7.9)".
11. :333-342 task 12.1 [ ] open (c) :336 "Req 2.24's must-reject control is minted in the successor's registry"; :340 "the rendered policy demands it (Req 2.28) and the first daily proof applies it [...] ledger row 2.28 is exercised by that first proof".
12. :354 task 13.2 [x] (c) "`CODEOWNERS` naming the maintainer per lane: triage/, image/, chart/, policies/, .github/ (Req 9.10)".
13. :372 task 13.5 [x] (b) "cosign 2026-10-22 (kyverno 1.19.0 and trivy 0.74.0 both pinned now, newer than ADR 0003's measurement)".
14. :381-383 task 14.1 [x] (a)(c) "so task 9.8's rendering source claim (Req 7.8) holds for the imageReferences glob"; "`policies/restrict-registries.yaml` joins the rendered, drift-checked artifacts (Req 7.9 pattern): its allowed-registries glob renders from `registry:`, so a fork's chart gate admits the fork's namespace"; "second Kyverno artifact of `render-verification.sh`, same drift step".
15. :386 task 14.2 [x] (c)(d) "the render-and-policy gate in `chart.yml` deliberately keeps looping every chart directory as validation [...] task 5.5's recorded every-chart decision stands (review 4.4)".
16. :395-396 task 14.4 [x] (c) "register rows M21 (renovate.json5 namespace literals) and M22 (the Kyverno fixture)".
17. :429 task 15.8 [x] (c) "`Platforms` and `Admitted` per digest (from the enumeration and `verify-catalogue.json`) [...] `--admission`".
18. :495-498 task 16.15 [x] done 2026-10-26 (c, legacy evidence) "a root securityContext (require-nonroot), a registry outside the declared namespace (restrict-registries)"; "(the kyverno rules and 7.9 re-observed although exercised)"; "the chart gate's three policies (4.2, 4.3, 4.6, in the log only)".
19. :524 task 18.1 [x] (a) "ADR 0005's amendment (no second policy entry)".
20. :526-528 task 18.2 [x] (b) "Kyverno 1.19.1 (`kyverno apply`, the 2.28 rule) [...] ADR 0005 names the verifier for 2.28".
21. :535-537 task 18.5 [x] (a)(c) "the mode `required` renders the 2.28 rule into `policies/verify-catalogue-images.yaml` as one more attestation of the existing entry (ADR 0005 as amended 2026-11-13; absent under this repository's `report`, present in the successor's seed), the drift check covering every shape".
22. :541-543 task 18.7 [x] (c) "an offline must-reject: the rendered policy with provenance required, applied locally (`kyverno apply`) to one pre-18.3 supported digest, rejecting it by name, and to one post-18.3 digest, admitting it [...] 2.28 left to the successor's first proof (12.1)".
23. :585-586 task 21.3 [x] (a)(c) "`scripts/render-verification.sh` writes it for every attestor of the admission policy (the rendering stays byte for byte)"; "red at the drift check alone naming `policies/verify-catalogue-images.yaml` (run 48110855962)".
24. :597-625 traceability (c) "| Req 4: Helm Chart Adaptation | 1.1, 5.3, 5.4, 5.5, 8.1, 8.4, 8.7, 11.3, 11.4, 14.4 |"; :615 "so 2.28's ledger row waits for task 12.1". A migration task group would have to enter this table.

### tasks/todo.md (5)

1. :93-102 open (a)(b)(d), in full: "Kyverno's `kyverno.io/v1` ClusterPolicy is deprecated (seen by 18.2, 2026-11-11): Kyverno 1.19.2 prints on every `kyverno apply` that the kind "will be removed in a future release" in favour of its newer policy kinds (ImageValidatingPolicy for image verification). The four published policies, the rendered verification policy among them, are of that kind, and ADR 0005 measured the 2.28 rule in that kind only. No removal version is named; the day a Kyverno bump drops it, the render, the drift check and the daily must-reject proof all change. One decision: when to migrate, and whether the 2.28 rule of task 18.5 is written in the old kind or the new one." "No removal version is named" is now out of date.
2. :377-382 open (a)(b) "Raise the Pod Security Standard version in `policies/require-nonroot.yaml` from v1.32 to v1.37, the Kubernetes version the kind e2e runs, once the pinned Kyverno accepts v1.37 (cluster 3.10, finding F16; on 2026-12-02 v1.32 is the newest Kyverno 1.18 and 1.19 accept). Re-run `kyverno test policies/tests/` and the four rendered charts against the new version before the bump merges." Loses its object without `validate.podSecurity`.
3. :186-190 open (c) "Req 7.4 messages in the log only (found by 16.15, 2026-10-26): the revocation record's schema check (yamale) and the chart gate (kyverno apply) fail their step and print what they refused to the log, with no GitHub annotation; wrap their output in `::error::` lines naming the entry, the field or the policy."
4. :18-23 carried (b) "Its condition, Kyverno's read of the first released digest through the spike workflow, is met (spike run 44411812054)." Branch `slsa-spike` and #401 are where every keyless Kyverno measurement ran; the item asks to delete them.
5. :392-396 calendar (d) "2026-10-22: register row M5, re-measure cosign v3 with the current kyverno and trivy. Done 2026-12-05 (LOG 2026-12-05, stay on v2); the next date, 2027-03-01, is in the row".

### docs/user-manual.md (46)

1. :30-32, :58 (mention) "deploy them under a restricted Pod Security profile"; "add a definition, adapt a chart, extend a policy".
2. :69 (c) "| `policies/` | Kyverno policies: digest pins, allowed registry, the restricted Pod Security Standard; `tests/` holds their fixtures |".
3. :153-154 (c) "the index is what a tag resolves to, so admission is checked there".
4. :163-193 (c) The rendered recipe between `<!-- render-verification:begin -->` and `:end`, "# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit". cosign, trivy, grype only. Held byte-equal with README's block by the renderer that writes the two policies.
5. :271-272 (c) "an image this catalogue does not build, which the registry policy forbids".
6. :337, :339, :342 (c) "policy self-tests"; "Render *every* chart, evaluate with the Kyverno policies; `ct lint` on owned charts"; "visibility invariant, the tags left in removed repositories and admission proof".
7. :409-410 (c) "the Kyverno policy self-tests;".
8. :517 and :2961 headings (c) Link targets `#chart--render--policy-gate` and `#policies`, used by lanes.md :235, :282, :442, :443, :849, :1138, :1140. A renamed heading fails the link check (Req 9.20).
9. :523-529 (a)(c) "the manifests are evaluated by all three Kyverno policies: `require-image-digest` (a real 64-hex digest; placeholders fail), `restrict-registries` (only the declared registry namespace, rendered from `catalogue-policy.yaml`), and `require-nonroot` (Req 4.6): Kyverno's built-in `validate.podSecurity` at level restricted, version v1.32, which reads the pod and every container, init container and ephemeral container (finding F16)."
10. :529-533 (c) "a pod with `runAsNonRoot: true` whose container sets `runAsUser: 0` fails it, and so does a non-root pod with no seccomp profile. Restricted does not check the exact UID and GID 65532 or a read-only root filesystem: the e2e asserts those on live pods (Req 5.4)."
11. :533-535 (a)(b)(d) "The version is pinned, not `latest`, so a Kyverno upgrade cannot change the standard unseen; v1.32 is the newest Kyverno 1.18 and 1.19 accept, while the kind e2e runs Kubernetes v1.37."
12. :904-905 (c) "no longer suspends the visibility invariant, the admission proof, the posture checks, the smoke test or the status issue".
13. :1049 (c) "Require the fan-in jobs plus `validate`'s three jobs, `chart`'s gate and the `PR body` job".
14. :1089 (c) "the visibility invariant, the tags left in removed repositories and the admission proof (Req 2.21, 2.32, 2.24)".
15. :1147 (c) "`... is not one the catalogue's verification policy would admit: <field> is <found>, expected <expected>`". The cosign self-check words its verdict against the policy; both must keep judging the same five fields.
16. :1249-1264 (c) "| **Tool pin bump** (trivy/grype/kind/kyverno/helm/ct) | Bumped the `_VERSION` in the install script [...] | No | Complete the pin by hand"; "the hash refresh is deliberately human (Req 7.5)".
17. :1248, :1311-1312 (c) "the chart gate and the e2e check the pulled archive against it"; "The pull request then runs the chart gate and the e2e upgrade path".
18. :1575-1579 (c) "the rendered admission policy takes its OpenVEX signers from `verification.required.attestations.openvex`, not from the roles. A role under `roles` alone leaves the rendered policy as it is".
19. :1589-1593 (c) "Read from the code, not measured on the registry: the rendered admission policy demands the SPDX SBOM from the releaser, and the daily admission proof applies it to every tag-referenced digest, so that digest would fail the proof every day".
20. :2076-2087 (a)(c) "and the Kyverno rule. That rule is rendered into `policies/verify-catalogue-images.yaml` only where `release.provenance` is `required`: one more attestation of the image entry, admitted from the releaser alone, with the five as conditions. Under `report`, this repository's mode, the cluster policy asks for no provenance".
21. :2091-2094 (c) "does it carry a SLSA provenance attestation the verification policy would admit (task 18.4; Req 2.29)?".
22. :2123-2128, :2147 (c) "the day's admission proof (`verify-catalogue.json`: admitted or not, per digest)"; "today: scanned, attested, admitted by the verification policy".
23. :2695, :2777-2778 (c) "No chart, so the chart gate and the e2e have nothing new"; "re-attestation, the admission proof, the visibility invariant".
24. :2915-2920 (c) "`require-nonroot` holds the pod and every container, init and ephemeral container to the restricted standard (finding F16), so a container value that undoes the pod's (`runAsNonRoot: false`, `runAsUser: 0`) fails the gate".
25. :2945 (a) "`render-chart.sh` + `kyverno apply` must come back `fail: 0`".
26. :2963-2971 (a)(c) "Three Kyverno policies gate every rendered chart: `require-image-digest` (foreach + regex over containers, initContainers, *and* ephemeralContainers: a full 64-hex digest, so `@sha256:PENDING` fails), `restrict-registries`, `require-nonroot` (Kyverno's `validate.podSecurity`, level restricted, version v1.32: the pod and every container; finding F16). Fixtures live in `policies/tests/` and run via `kyverno test` in validate. `restrict-registries` is rendered, not edited: its allowed-image glob is `verification.registry`".
27. :2973-2979 (a) "for Deployment-shaped workloads that means a failing fixture against the **autogen** rule (charts render Deployments, so `autogen-*` is what the gate actually runs). [...] This is how a placeholder digest passed the old pattern-based rule".
28. :2987 (c) "| Lints, script unit tests, Go unit tests, chart render + policy | ✓ | ✓ | ✓ authoritative |". Claims the gate runs in the devcontainer.
29. :3015-3020 (a)(c) "scripts/install-tool.sh kyverno ~/.local/bin"; "kyverno apply policies/require-image-digest.yaml policies/restrict-registries.yaml \ policies/require-nonroot.yaml --resource /tmp/rendered.yaml"; "kyverno test policies/tests/". File names and command form.
30. :3063-3073 (c) "the rendered artifacts follow them by re-running `scripts/render-verification.sh`"; "Two files carry the namespace as literals a fork edits once by hand: [...] and the Kyverno fixture `policies/tests/resources.yaml` (register rows M21, M22)".
31. :3182-3184 (c) "The level claimed stays L1 while the verification policy does not demand it (`release.provenance: report`)".
32. :3242-3243 (c) "the admission proof verifies the signature and attestations".
33. :3270 (c) "| Definitions, overlays, Kyverno policies, triage records [...] | own |".
34. :3272 (c) "| Grype, syft, kind, kyverno, helm, ct, crane, cosign, vexctl, lychee [...] | each is a rendering of a declared value: cosign to notation and Kyverno to policy-controller are declared renderings, not built |". `lint-trust-table.sh` wants a row per tool.
35. :3283 (a)(c) "identities pinned in the verification policy; keyless signing. The log's address is declared as `verification.rekor`: the rendered admission policy names it for every attestor".
36. :3305 (c) "| `install-tool.sh` | `<kind\|kyverno\|helm\|ct\|syft\|crane\|vexctl\|cosign\|lychee> [destdir]` |".
37. :3311 (c) "| `verify-catalogue.sh` | `<root> <enumeration.tsv> <report.json>` | Daily admission proof: the rendered policy through the kyverno CLI against the live registry over every tag-referenced digest (must admit) and the declared control (must reject) (Req 2.24) |".
38. :3312 (c) "Render either chart shape to stdout for the policy gate".
39. :3325, :3445 (c) "`Check: <path>` (one or more, each an existing file inside the repository that is a check: under `scripts/`, `policies/`, `test/` or `.github/workflows/` [...])". CONVENTIONS names three policy files as checks; a renamed file fails `lint-conventions.sh`.
40. :3340 (a)(c) "| `render-verification.sh` | `[--check] [root]` | Renders the two Kyverno policies and the consumer recipe from the policy file, the provenance rule where `release.provenance` is `required` [...]; every attestor's log address is `verification.rekor` [...] `--check` fails on drift (Req 7.8, 7.9, 7.13, 2.25, 2.28) |".
41. :3377 (c) "| Tool pins | `*_VERSION=` blocks in the two install scripts (trivy, grype; kind, kyverno, helm, ct, [...]) | github-releases | none: the sha256 refresh is human |".
42. :3407, :3411 (c) "chart.yml render + Kyverno gate"; "`verify-catalogue.sh` in the rescan".
43. :3616 (c) "| Kyverno gate fails `require-image-digest` on a new chart | Tag-only or placeholder image reference | Pin the real digest; [...] |".
44. :3623 (a) "Kyverno gate fails `require-nonroot`: *"Validation rule 'autogen-check-run-as-nonroot' failed. It violates PodSecurity "restricted:v1.32": (Forbidden reason: runAsNonRoot != true, field error list: [spec.template.spec.containers[0].securityContext.runAsNonRoot is forbidden, forbidden values found: false])"*". Autogen rule name, PodSecurity message format and version, all legacy.
45. :3643 (c) "`validate`, step "verification renderings drift check (Req 7.8, 7.9)" [...] `::error::render-verification: catalogue-policy.yaml verification.rekor is missing or empty [...]`".
46. Absence (c): the manual has no recipe for installing or applying the policies in a cluster and no Kyverno version for consumers.

### docs/lanes.md (29)

1. :21 (c) `C(["Consumer: verify recipe,<br/>Kyverno policy · Req 2.23, 2.25"])`.
2. :156 (c) "`chart` renders every chart and checks it against the Kyverno policies".
3. :166 (c) `C["chart.yml<br/>every chart rendered and checked by Kyverno<br/>Req 4.6 · Decision 4"]`. See design.md item 5.
4. :168, :180 (c) "the job names "yamllint, pin lint, policy tests", [...] "render + policy gate", "e2e gate"". Required checks; a renamed job touches the ruleset, `governance.required_checks` and register row M28.
5. :201 (c) `VR["The Kyverno policies and README block<br/>equal a fresh render<br/>Req 7.8, 7.9 · Decision 6"]`.
6. :235 (c) "| Verification renderings | `validate.yml`, step "verification renderings drift check (Req 7.8, 7.9)"; `render-verification.sh --check` |".
7. :248, :253, :282 (c) `KT["Kyverno policy self-tests · Req 4.6"]`; "| Kyverno self-tests | `validate.yml`, step "kyverno policy tests (Req 4.6 gate self-test)" |". Step name quoted.
8. :421 (c) `NS[/"verification.registry<br/>rendered into restrict-registries · Req 7.8"/]`.
9. :423, :441 (c) "Install helm, ct and kyverno, each pinned and checksum-verified · Req 7.5"; step "install helm + ct + kyverno".
10. :425 (c) "Kyverno: digest pinned, allowed registry, restricted Pod Security Standard on the pod and every container · Req 4.6 · Decision 4".
11. :429, :435 (a) `RED(["render + policy gate red,<br/>the chart and the rule named"])`; "a policy rejects". "the rule named" has no object when results carry no rule name.
12. :442 (a)(c) "`chart.yml`, step "render every chart and gate with kyverno (Req 4.6)"; `render-chart.sh`, the three policies `require-image-digest`, `restrict-registries`, `require-nonroot` under `policies/` [...] `require-nonroot` is Kyverno's `validate.podSecurity` at level restricted, version v1.32 (finding F16): a root container in a pod that says `runAsNonRoot: true` fails".
13. :721-723 (c) `RULE(["Kyverno admits no image without it<br/>Req 2.28 · the successor"])`; `NORULE(["The policy asks for no provenance<br/>this repository, mode report"])`.
14. :740 (a)(d) "| The Kyverno rule | `policies/verify-catalogue-images.yaml`, rendered only under `required` | [...] | Req 2.28; ADR 0005, amendment: one more attestation of the existing entry |".
15. :827 (c) `ADM["The admission policy admits every<br/>tagged digest, rejects the unsigned control<br/>Req 2.24 · Decision 6"]`.
16. :849 (c) "`rescan.yml`, step "invariants (Req 2.21, 2.24, 6.44, 6.51)"; [...] `verify-catalogue.sh` [...]; the four run independently and fail the step together".
17. :992 (c) "it needs the KEV file, the revocation record, the admission proof, the expiry report and the re-attestation record".
18. :1108 (c) "a Kyverno admission policy (a rule a Kubernetes cluster applies before it runs a Pod) in `policies/verify-catalogue-images.yaml`. [...] The consumer then runs the recipe by hand, or installs the policy in a cluster; nothing in this repository installs it in one. Once a day the rescan does both itself, against the live registry". The only consumer-facing "install" statement; no version.
19. :1119-1121 (c) "The admission policy: signature and SPDX SBOM from the release workflow, OpenVEX from it or the rescan workflow · Req 2.23"; "The chart gate's registry rule, the same namespace · Req 4.6 · Decision 11".
20. :1139 (a)(c) "| The admission policy | `policies/verify-catalogue-images.yaml`: one keyless signature entry, one attestor set per required type; the OpenVEX set takes either role (`count: 1`) | [...] The provenance rule is added only under `required`".
21. :1140 (c) "| The registry rule | `policies/restrict-registries.yaml`, rendered by the same script for the pull-request gate | [...] Decision 11 (task 14.1): one namespace for both policies |".
22. :1142 (c) "step "verification renderings drift check (Req 7.8, 7.9)": `render-verification.sh --check`; its tests: step "render-verification unit tests (Req 7.8, 7.9)"".
23. :1146 (c) "The recipe asks the same questions as the policy, one command at a time, and adds the scans."
24. :1161-1171 (c) `KYV["Kyverno, the published policy installed<br/>by the consumer: signature, SPDX SBOM, OpenVEX<br/>from the declared identities · Req 2.23"]`; "any one missing or from another identity" leads to "The Pod is refused". Promises an enforcing policy on Pods.
25. :1183 (c) "| Kyverno | `policies/verify-catalogue-images.yaml` in the consumer's cluster; this repository applies it only through the CLI, below |".
26. :1187 (c) "The first applies the policy the way a cluster would."
27. :1193-1206 (a)(c) "kyverno apply with the rendered policy, one call per tag-referenced digest and one for the control · Req 2.24 · Decision 6"; "A cosign second opinion on each refused digest and its platform manifests, to name why"; "The step's log: n admitted, control refused; the verdicts reach the status and the page"; "kyverno could not verify: not verified is not admitted"; "Refused by name: no enumeration, or no control declared".
28. :1211 (b)(d) "`verify-catalogue.sh`, the verdicts in `verify-catalogue.json`; its tests: `validate.yml`, step "admission proof unit tests (Req 2.24)" | [...] | Req 2.24; Decision 6: one `kyverno apply` per digest, because a batch verdict was measured wrong on 2026-09-03".
29. :1212 (c) "| The control | `catalogue-policy.yaml`, `verification.control` | [...] | Req 2.24: a policy that admits everything looks like one that works, until the control gets through |".

### docs/CONVENTIONS.md (14)

1. :3-13 (c) "`Check: <path>` names the file that fails CI on a violation (a script, a policy, a schema, a fixture or a workflow; Req 7.4)"; a `Check:` outside "`scripts/`, `policies/`, `test/` and `.github/workflows/`" fails by line.
2. :130-131 (c) "the rendered manifests go through `policies/require-image-digest.yaml`."
3. :133-138 (c) "A digest is 64 lowercase hex characters, and both gates read them: `scripts/lint-pins.sh` over the sources and `policies/require-image-digest.yaml` over rendered manifests. [...] Check: `scripts/lint-pins.sh`; Check: `policies/require-image-digest.yaml`."
4. :139-143 (c) "every third-party executable a workflow installs is pinned to an exact version and verified against a checksum recorded here (Req 7.5). Trivy and grype (`scripts/install-scanners.sh`) and kind, kyverno, helm, ct, [...]".
5. :441-444 (c) "the daily enumeration, the scans of every platform manifest, the re-attested OpenVEX, the admission proof, the visibility invariant".
6. :452-453 (c) "the chart gate still renders its chart, so the reference tree cannot rot."
7. :660-662 (c) "Check: `policies/require-nonroot.yaml` (the restricted standard, on the rendered manifests); Check: `test/checks/securitycontext.go` (UID and GID 65532 and the read-only root filesystem, on live pods in the e2e)."
8. :686-698 "Policy gate (Req 4.6)" (a)(c) "Rendered manifests of every chart are evaluated by the Kyverno policies in `policies/`: images referenced by digest, only from the declared registry namespace (`catalogue-policy.yaml` `verification.registry`), and every pod meeting the restricted Pod Security Standard (`require-nonroot.yaml`, Kyverno's `validate.podSecurity` at level restricted, version v1.32; finding F16): the pod and every container, init container and ephemeral container. EXAMPLE: a pod with `runAsNonRoot: true` whose container sets `runAsUser: 0` fails, and so does a non-root pod with no seccomp profile. [...] Check: `policies/require-image-digest.yaml`; Check: `policies/restrict-registries.yaml`; Check: `policies/require-nonroot.yaml`."
9. :699-704 (c) "The registry policy is rendered from that value by `scripts/render-verification.sh` and drift-checked like the verification policy (Req 7.8, 7.9; task 14.1), so a fork's gate admits the fork's namespace by editing one line; `policies/tests/resources.yaml` names the reference namespace literally and is the one fixture that edit touches."
10. :705-709 (c) "Policy fixtures live in `policies/tests/` and run via `kyverno test` in CI (no kyverno binary in the devcontainer: an operating convention [...]). Check: `.github/workflows/validate.yml` (the kyverno policy tests step)." The parenthesis is open low finding F59.
11. :815 register M1 (c) "Complete a tool-pin bump: record the new sha256 [...] after comparing the release's checksums with a second source (Req 7.5)"; "(measured 2026-09-08: trivy, grype, kyverno and crane sign or attest, kind does not [...])". Review by: none.
12. :819 register M5 (a)(b)(d) "Re-measured on 2026-12-05 against the pins, kyverno 1.19.2 and trivy 0.76.1, with cosign v3.1.6 [...] Kyverno 1.19.2 reads v3 only with `type: SigstoreBundle` on the verifyImages entry, which refuses the v2 signatures, and a policy with both entries refuses both, so no single policy admits the v2 digests already published and new v3 ones; [...] The owner's decision of 2026-12-05: stay on v2." Review by: "2027-03-01: re-measure; a move to v3 needs all three: [...] the admission policy moves to `type: SigstoreBundle` with a plan for the digests signed with v2; [...]". The date is held by `scripts/lint-register-dates.sh` (:801-811).
13. :836 register M22 (c) "When forking, edit the reference namespace in the Kyverno fixture `policies/tests/resources.yaml` | deliberate | A fixture states its expected values as literals; one that read the value under test would prove nothing. The policy itself renders from the policy file (task 14.1)". Review by: none.
14. :842 register M28 (c) "when a gate job is added, renamed or retired, change `required_status_checks` in `.github/rulesets/main_sec.json` and `governance.required_checks` in `catalogue-policy.yaml` in that pull request, then apply the export to the live ruleset with the administrator's token".

### docs/live-evidence.md (13)

1. :33-39 (c) "every criterion number has exactly one row [...] Every `exercised` or `defect` row cites at least one `LOG <date>` heading".
2. :77 row 2.10, exercised 2026-09-04 (c) "The rescan's admission proof applies the verification policy to every tag-referenced digest daily (first clean run 33867898868, LOG 2026-09-04). [...] demanded where the mode is `required`."
3. :85 row 2.20, exercised 2026-09-03 (c) "The admission proof refused legacy digests whose attestations were unverified (run 33803244102: NOT ADMITTED, three digests named)." Quotes the script's output word.
4. :88 row 2.23, exercised 2026-09-03 (c) "`policies/` rendered from the policy file; applied daily by 2.24."
5. :89 row 2.24, exercised 2026-09-03 (c) "Run 33803244102 refused three digests; run 33867898868 was the first clean day; the control image is rejected daily; an offline re-run on 2026-09-27 rejected the declared control."
6. :93 row 2.28, unexercised (b)(c) "awaiting: the successor's first daily proof applying the rendered rule under `required` (task 12.1). Rendered by task 18.5 (#422) [...] Kyverno 1.19.2 applied that rendered shape on 2026-11-20 (spike run 44749286832 on #401, read-only): hardened-app's digest with provenance admitted, its 0.1.0 digest released before the provenance steps rejected for the missing `https://slsa.dev/provenance/v1` attestation, both admitted under the shape for `report`."
7. :127 row 4.2, exercised 2026-09-06 (c) "chart gate run 40334006281 red (kyverno require-image-digest, its lines in the log); [...] run 40334200141 red (restrict-registries)".
8. :128 row 4.3, exercised 2026-07-22 (c) "The kyverno gate (4.6) on every render; [...] chart gate run 40334100881 red (kyverno require-nonroot, its line in the log)."
9. :131 row 4.6, exercised 2026-08-11 (c) "Rendered manifests gated by Kyverno policies, the restricted Pod Security Standard held on each pod and every one of its containers [...] This evidence predates the wording: require-nonroot read the pod-level runAsNonRoot only until it became the restricted standard on 2026-12-02 (finding F16)." Already marked as evidence of an earlier mechanism.
10. :225 row 7.6, exercised 2026-08-11 (c) "#44 (trivy), #45 (grype), #94 (kyverno), #110 (kind), [...]".
11. :227 row 7.8, exercised 2026-08-27 (c) "`render-verification.sh` writes `policies/` and the README recipe; the drift check on every validate run."
12. :228 row 7.9, exercised 2026-08-27 (c) "commit f070e46 edited `policies/restrict-registries.yaml` by hand, validate run 40333716431 red with `render-verification: policies/restrict-registries.yaml differs from its rendered form (Req 7.9); [...]`".
13. :232 row 7.13, exercised 2026-12-08 (c) "the annotation of the rendered admission policy, `render-verification: policies/verify-catalogue-images.yaml differs from its rendered form (Req 7.9); [...]` [...] Only the rendered half has a live run."

### docs/decisions/0003-one-openvex-document-per-digest.md (8)

Measured: the empty OpenVEX document and the cosign v3 bundle against each consumer. Decided: one document per digest, cosign pinned on v2.

1. :7-9 (c) "makes an OpenVEX attestation a condition of a digest being published (Req 2.10) and of admission by the verification policy (Req 2.23, proven daily by Req 2.24)".
2. :27-29 (b) "Tool versions: trivy 0.72.0 [...], vexctl v0.4.4, kyverno 1.18.2, cosign v3.1.2 (the local install) and cosign v2.6.0".
3. :55 (a)(b) "| Does Kyverno find the cosign v3 bundle? | `kyverno apply policy-openvex.yaml --resource pod-control.yaml --registry` | **fail**: "no matching attestations" |".
4. :58-59 (a)(c) "| Does Kyverno admit on an empty OpenVEX attestation? | policy requiring `attestations[].type: https://openvex.dev/ns`, key attestor with `rekor.ignoreTlog` and `ctlog.ignoreSCT` | **pass 2, fail 0** |"; negative control "**fail**: "unverified image"". Must stay: an empty OpenVEX document is admitted.
5. :64-70 (b) "cosign v3's default bundle layout is invisible to both consumers we ship for. Kyverno 1.18.2 and Trivy 0.72.0 found nothing until the same predicate was attested with cosign v2.6.0 in the legacy `.att` layout."
6. :95-100 decision 4, 2026-08-22 (d) "cosign stays on the v2 line, pinned explicitly [...] A move to v3 bundles happens only when Kyverno and Trivy are measured to consume them, and the daily consumer smoke test (review F7) is the control that would catch an unmeasured move."
7. :120-124 (a) "Unmeasured locally [...]: the Kyverno keyless attestor against the real `build.yml` identity (no OIDC locally; the key attestor measured above exercises the same predicate-type match)."
8. :144-153 note of 2026-12-05 (a)(b)(d) "measured again [...] against the pins of the day, kyverno 1.19.2 and trivy 0.76.1, and cosign v3.1.6 [...] Kyverno reads them only with `type: SigstoreBundle`, which refuses v2 signatures, so no one policy admits both. [...] The owner decided to stay on v2; register row M5 carries the next date, 2027-03-01, and the three conditions for a move."

### docs/decisions/0004-re-attestation-replaces.md (2)

Decided in the legacy kind: nothing; it measures cosign and Trivy.

1. :63 (b) "| Does cosign v3.1.2 offer `--replace`? | No flag in `attest --help`; v3 writes bundles that neither Trivy 0.72 nor Kyverno 1.18 read (ADR 0003) |".
2. :94-96 (c) "with the daily verification proof over every tag-referenced". The replace rests on the daily proof as its control.

### docs/decisions/0005-slsa-provenance-verifier.md (17)

Measured: which pinned tool verifies GitHub's provenance, in the legacy kind only. Decided: Kyverno for 2.28, cosign plus jq everywhere else; amended 2026-11-13 to one more attestation of the existing `Cosign` entry.

1. :3 (b) "Status: **accepted** (spike measured 2026-11-11, runs 43025700201 to 43033859220), **amended 2026-11-13** [...] Requirements: Req 2.25, 2.27, 2.28, 2.29, 9.13".
2. :12-17 (d) "which pinned tool verifies that bundle, for the policy rule of criterion 2.28, for the consumer step of 2.25, [...]".
3. :35 (a)(b) "| Kyverno 1.19.2, `verifyImages` entry of `type: SigstoreBundle` | Admits with the exact signer and the five expectations as conditions; refuses a ref that was not built; refuses an identity that did not sign |".
4. :36 (a)(b) "| Kyverno 1.19.2, `type: Cosign` (the published policy's shape) | `no matching attestations`: it does not find the bundle |".
5. :40-43 (a)(b) "(no transparency log named, a wildcard where Kyverno matches exactly, a `predicate.` prefix on the condition keys). Each was traced to Kyverno's source at v1.19.2".
6. :47-56 decision 1, superseded (a)(d) "The policy verifier for criterion 2.28 is the pinned Kyverno, through a second `verifyImages` entry of `type: SigstoreBundle`. [...] the five expectations as `Equals` conditions whose keys start inside the predicate (`{{ runDetails.builder.id }}`, not `{{ predicate.runDetails.builder.id }}`)."
7. :57-72 decision 2 (c) "The verifying command everywhere else is cosign 2.6.5 followed by one `jq -e` step. [...] A step without the `jq` half verifies the signer only". Untouched by the kind; the policy rule must keep judging the same five fields.
8. :80-94 decision 5 (c) The five expectations and their predicate paths, for instance "`runDetails.builder.id`" equal to "`https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main`".
9. :95-98 decision 6 (b)(c) "Kyverno resolved the Pod's image to the index and admitted on the index's attestation".
10. :102-107 (a) "The rendering gains an entry, not a row. [...] phase 4 renders a second `verifyImages` entry". Reversed by the amendment.
11. :108-112 (a) "`subject` is exact for the bundle type. [...] A fork that wants a pattern uses `subjectRegExp`; a wildcard in `subject`, which the cosign type accepts, refuses everything here".
12. :126-129 (b)(c) "The behaviour is measured at Kyverno 1.19.2 and cosign 2.6.5. Phase 4's offline `kyverno apply` (must admit a post-track digest, must reject a pre-track one) and the release's self-check keep holding it when Renovate moves either pin."
13. :130-133 (a)(d) "Kyverno prints that `kyverno.io/v1` ClusterPolicy is deprecated. That is true of the four published policies today, and the 2.28 rule was measured in that kind only. When to migrate is not this decision's to settle; it is an open item in `tasks/todo.md`."
14. :152 amendment 2026-11-13 (a)(d) "Superseded. The existing `Cosign` entry reads the unpacked layer: where the mode is `required` it gains a third attestation, type `https://slsa.dev/provenance/v1`, with the build workflow's identity and the five expectations as conditions (the same keys). Measured: admitted alone and in the catalogue-shaped policy; a ref that was not built and an identity that did not sign are refused".
15. :157-158 (a) "Reversed: a row in the existing entry's attestations, rendered when the mode is `required`"; "Moot: the `Cosign` type is used. The declared identity stays exact".
16. :162-169 (a)(b) "Kyverno 1.19.2 takes the certificates between the signing certificate and the root only from the layer's `dev.sigstore.cosign/chain` annotation [...] Without the annotation it reports the attestation as not found; with it, it admits. cosign 2.6.5 on the command line does not need it. The unpack therefore writes it".
17. :186-195 (b) "pull request #401 and branch `slsa-spike` [...] #401 stays open, never merged". The vehicle of every keyless Kyverno read.

### docs/decisions/rfc-0001-modularity.md (1)

1. :121-123, :138-139 (c) "the Kyverno policies, each in its own repository"; "the Kyverno policies (`policies/`, four policies and their tests)". A count of four.

### docs/decisions/rfc-0002-substrate-choice.md (2)

1. :73 (mention) "| Charts and deploy proof | `chart/`, `test/`, `policies/` | no: charts pin registry digests | no |".
2. :178-181 (c) "both digests pass the same scan gate, the same package comparison and the same admission proof."

### docs/decisions/rfc-0003-configuration.md (7)

1. :81 (c) "| Rendered into a committed file | the `verification` section into `policies/verify-catalogue-images.yaml` and the README block | `render-verification.sh --check` (Req 7.9) | read |".
2. :103 (b, measured count) "Kyverno policies with their fixture 23 (3)". Lines naming the owner; goes stale when the files change.
3. :107 (c) "M22 (the Kyverno fixture)".
4. :200-202 (c) "The non-root user id 65532. It is written in the definitions, the charts, one Kyverno policy, `lint-accounts.sh:48` and `test/checks/securitycontext.go`."
5. :233-235 (c) "GitHub Actions, Renovate, Helm and Kyverno read only their own files. The central file is the source; their files are copies that a render or a lint holds equal."
6. :273-275 (c) "the drift check of Req 7.9 holds the rendered policy."
7. :655-658 (mention, open question) "so that a consumer's admission policy can admit by tier?"

ADR 0001 and ADR 0002: no hit.

### README.md (6)

1. :21-22 (a) "a one-image supply-chain lab (a hardened Go service plus Kyverno admission policies [...] both carried over)". The policies stop being the lab's once rewritten.
2. :36-37 (c) "whether each digest was scanned, attested and admitted by the verification policy that day".
3. :52 (c) "| `policies/` | Kyverno: the chart gate (digest pins, allowed registry, non-root) and the admission policy the daily proof applies (signature, SBOM and OpenVEX from the declared identities); two of the four are rendered from the policy file |". Counts; "non-root" predates F16.
4. :60, :67-70 (c) "A signed, admitted digest is one this repository built, scanned and attested"; "The admission policy checks that the signature and the attestations exist and come from the pinned identities, not what the OpenVEX says."
5. :72-78 (c) "the daily admission proof holds it to that (Req 2.24) [...] One digest under a catalogue repository is deliberately unsigned, the must-reject control the proof tests itself against, and the legacy stratum SECURITY.md describes is signed at the index only". The new policy must still admit index-only-signed digests.
6. :80-110 (c) The rendered recipe block, "# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit". No Kyverno step, no version.

### SECURITY.md (6)

1. :18-22 (c) "The identities live in `catalogue-policy.yaml` (`verification`) and are rendered, unedited, into the verification policy under `policies/` and the consumer recipe in the README".
2. :35-37 (c) "the daily admission proof checks that the signature and the attestations exist from the pinned identities, not what they say (Req 2.24)."
3. :58-62 (c) "it also carries a SLSA provenance attestation the verification policy admits (Req 2.10)".
4. :101 (c) "(BuildKit provenance is attached, not verified by the policy)".
5. :130-139 (c) "Build L2 and above are claimed only where the verification policy demands what the level requires. [...] the policy under `policies/` admits an image without it. [...] where the mode is `required` and the rendered policy admits no image without a statement that meets the expectations (Req 2.28)."
6. :180-182 (c) "the lint battery `yamllint, pin lint, policy tests`, [...] `render + policy gate`, `build gate`, `e2e gate` and `PR body`". Job names.

### conductor/product.md (2)

1. :51 (mention) "Real tools only (BuildKit and the DHI frontend, Renovate, Ginkgo and kind, Trivy, Grype, Syft, cosign, Kyverno, OpenVEX)".
2. :80 (mention) "Images beyond the reference set (mongodb, kyverno, istio)".

### conductor/tech-stack.md (4)

1. :23 (b) "Each version and its sha256 are declared once: Trivy and Grype in `scripts/install-scanners.sh`, the others in `scripts/install-tool.sh`".
2. :34 (c) "| Kyverno CLI | the policy gate on rendered charts |". Incomplete today: the CLI also runs the policy tests and the daily proof.
3. :41 (c) "`chart.yml` (render and policy gate)".
4. :52 (c) "| Policy | `kyverno test` fixtures | validate |".

### conductor/workflow.md (1)

1. :30-40 (c) "scripts/lint-live-evidence.sh . # after a requirements change". No Kyverno command and no policy sentence in the file.

### conductor/tracks.md (2)

1. :155 (record) "the rendering drift check, the workflow policy, the revocation schema, the kyverno gate; fifteen ledger rows filled, four re-observed (Req 7.4, 7.11; task 16.15)".
2. :13 (c) "declared as `verification.rekor` and read by the verification renderer and by the re-attestation's retention lookup".

### conductor/tracks/requirements-check_20261122/review.md (19)

1. :254-264 F16, medium (a)(b)(d). Finding: "policies/require-nonroot.yaml:16-28 checks only `spec.securityContext.runAsNonRoot: true`. Probe (kyverno 1.18.2, both readers)". Disposition (owner, 2026-11-24): "option 2. require-nonroot.yaml keeps its name and its CI step, its rule becomes Kyverno's built-in `validate.podSecurity` at level `restricted`, with a pinned Kubernetes version (not `latest`), so it covers the pod and every container, init and ephemeral container. Measured 2026-11-24 (kyverno 1.18.2, the four charts rendered as CI renders them): all six Deployments pass restricted today [...] Option 1 not taken: a subset of restricted." Done 2026-12-02: "version v1.32, the newest Kyverno 1.18 and 1.19 accept". The disposition rests on a built-in the new kinds lack.
2. :735-743 F59, low, no disposition (b) "/usr/local/bin/kyverno exists (1.18.2, not the pinned 1.19.2, install-tool.sh:62), installed by the devcontainer Dockerfile (:141-152)".
3. :199-203 F11, fixed (c) "The rendered recipe opens with `set -euo pipefail` (render-verification.sh), README.md and the manual re-rendered". The renderer is shared with the policies.
4. :508-517 F37 (c)(d) "The policy (policies/verify-catalogue-images.yaml:36-45) demands only signature, SPDX and OpenVEX under `release.provenance: report`"; owner 2026-11-29: "No I want the mode to be variable. SLSA L2 is the goal but not required".
5. :1109-1110 (c) "REFUTED for the chart gate (r4: chart.yml:8-11 has no paths filter)". The gate runs on every pull request.
6. :1134 held out, unconfirmed (c) "lanes.md:190 names "the Kyverno policies and README block" while the drift check also covers the manual's block (render-verification.sh:50)".
7. :1157 appendix 1.14 HELD (c) "chart.yml:45-57 renders and gates every chart/*/ including a chart deploying only inactive definitions. That is a policy gate rather than a matrix".
8. :1176 appendix 2.10 HELD (c) "verify-catalogue.sh holds signature, SPDX, OpenVEX daily".
9. :1184 appendix 2.20 HELD (c) "policies/verify-catalogue-images.yaml:29-58 (signature, SPDX, OpenVEX by declared identities)".
10. :1187 appendix 2.23 HELD (a) "releaser identity exact as keyless `subject`, SPDX from releaser, OpenVEX `count: 1` of releaser or re-attester".
11. :1188 appendix 2.24 PARTIAL (a)(c) "one `kyverno apply` per tag-referenced digest plus the declared control, catalogue-policy.yaml:161; control admitted or any digest not admitted fails the run".
12. :1192 appendix 2.28 HELD (a) "a provenance attestation with the releaser keyless entry and five Equals conditions from `verification.provenance.expectations`".
13. :1220 appendix 4.2 HELD (a)(c) "policies/require-image-digest.yaml:34-41 (64-hex digest, containers, initContainers, ephemeralContainers); policies/restrict-registries.yaml:28-33 (ghcr.io/mm-weber/dhc/*, rendered from catalogue-policy.yaml)".
14. :1224 appendix 4.6 PARTIAL (a)(c) "`kyverno apply` with the three policies, rc=1 on a render failure or a policy failure, exit $rc; kyverno apply exits 1 on a failed rule (probed); self-tests validate.yml:69-72 (kyverno test policies/tests/)". The gate rests on the CLI's exit code.
15. :1314 appendix 7.4 PARTIAL (c) Lists "Kyverno tests" among the checks that name a convention.
16. :1318 appendix 7.8 HELD (c) "render-verification.sh:123-180 (verify-catalogue-images.yaml), :289-323 (restrict-registries.yaml), :184-262 (the consumer recipe [...])".
17. :1319 appendix 7.9 HELD (c) "compare each artifact and fail naming it (`::error file=<path>`)".
18. :1336 appendix 9.10 HELD (c) "CODEOWNERS:6-10 (triage/, image/, chart/, policies/, .github/)".
19. :1345 appendix 9.19 PARTIAL (c) "(policies/verify-catalogue-images.yaml:36-45 demand SPDX and OpenVEX only)".

### conductor/tracks/requirements-check_20261122/low-findings.md (5)

1. :635-654 F59, open, undecided ("**Decision:** [ ] 1 [ ] 2 [ ] 3") (b) "/workspace/.devcontainer/Dockerfile:141 `ARG KYVERNO_VERSION=1.18.2`"; "scripts/install-tool.sh:62: `KYVERNO_VERSION="1.19.2"`"; option 1: "policy tests run in CI with the pinned kyverno (install-tool.sh), and can be run locally with `scripts/install-tool.sh kyverno`".
2. :592-611 F57, open, undecided (c) Option 1 risk: "the rendered output now includes CRD objects for the Kyverno gate (chart.yml); not measured whether any policy objects to them."
3. :287-307 F43, open, undecided (c) "docs/user-manual.md:360-405: "runs, in order": yamllint, lint-pins.sh, lint-trust-table.sh, the link check, Kyverno, [...]".
4. :264-285 F42, open, undecided (mention) Rewrites the manual paragraph that holds "the admission proof verifies the signature and attestations".
5. :77-88 batch 5 (state) "| F59 | CONVENTIONS.md says there is no kyverno binary in the devcontainer | open |".

### Other files of the requirements-check track (4)

1. low-findings-suggestions.md:127 (c) "render the chart with the setting and run the Kyverno policies on it (`scripts/render-chart.sh` and the chart gate) before the slice. If a policy refuses the CRDs, fall back to option 2."
2. low-findings-suggestions.md:135-139 (b) "pointing at install-tool.sh gives contributors CI's exact version, which matters because local measurements (F16's) were taken on a different one."
3. plan.md:113-114 (a) "`validate.podSecurity` restricted at a pinned version (merged, #464)"; "require-nonroot at restricted v1.32; Req 4.6 reworded".
4. readings/r4.md:3, :27 (b, raw record under SHA256SUMS) "kyverno 1.18.2 (the devcontainer's; CI pins 1.19.2, install-tool.sh:62)"; "pass 3, fail 0, exit 0".

### conductor/tracks/slsa-build-l2_20261028/spec.md (12)

Promised about the Kyverno rule for provenance:
- rendered only under `required`, as one more attestation of the existing entry, with the releaser's identity and five equality conditions;
- under `report` and `off` the rendered policy equals the one before the track;
- the drift check holds every shape;
- measured once, offline, in Actions;
- requiring it in this repository is out of scope and ledger row 2.28 waits for the successor.

1. :14 (c) "the verification policy never asks for them, and the consumer instructions say so (Req 2.25)."
2. :31 (c) "| Consumer validates authenticity and expectations [...] | L2 | not met (no policy rule, no instruction) | 2.25, 2.28 |".
3. :68-70 FR-2 (c) "WHERE that file's provenance mode is required THE verification policy SHALL admit an image only with that attestation from the build workflow's identity whose fields equal the expectations."
4. :80 FR-2 (a)(c) "WHERE the policy file's provenance mode is required THE Repository SHALL render into the verification policy one more attestation of the existing image entry: the declared predicate type, the releaser's identity under the declared issuer, and the five declared values as conditions of equality on the statement's fields; WHERE the mode is report or off THE Repository SHALL render no such attestation, and the rendered policy SHALL equal the one rendered before this track."
5. :82 FR-2 (c) "IF the committed policy or a committed instruction block differs from what the policy file renders, in any of the three modes, THEN the drift check SHALL fail naming the file (Req 7.9)."
6. :86-87 acceptance, both ticked (c) "`render-verification.sh --check` green in every shape (mode `off` or `report`: no rule; `required`: the rule), each shape covered by a suite case"; "An offline `kyverno apply` of the required shape rejecting a pre-track supported digest by name and admitting a post-track digest".
7. :121 (c) "SHALL claim no level above the one its verification policy demands".
8. :129 (c) "leave 2.28 to the successor's first proof".
9. :156 out of scope (d) "Requiring provenance in this repository's verification policy: the successor's first release does that (task 12.1)".
10. :166 (b) "cosign 2.6.5 and Kyverno 1.19.2 verify the provenance once it is unpacked into the `.att` layout; ADR 0003's major gate is not triggered".
11. :174 (b) "The pinned cosign v2 or Kyverno 1.19.1 cannot read the service's Sigstore bundle | happened in another shape".
12. :177 (c) "a policy that admits too much or rejects every release | 18.2 records the emitted values; 2.28 fixes the five fields v1.2's step 2 names".

### conductor/tracks/slsa-build-l2_20261028/plan.md (11)

1. :33 (b) "verification by Kyverno 1.19.1, cosign 2.6.5, [...] (measured at the pins of the day, Kyverno 1.19.2 and Trivy 0.76.1 [...])".
2. :53 (b) "the first real verifier to read a layer written by the production script would have been a release on main. Now: the real-tool suite above, and Kyverno 1.19.2 on the first release".
3. :76, :79 (a)(b) "Kyverno 1.19.2 `kyverno apply` through the `Cosign` entry with the five expectations"; "Kyverno 1.19.2 pass on both, and in the catalogue-shaped policy on the index, each control exit 1".
4. :120 (b) "Kyverno 1.19.2 reads the intermediate from this annotation and from nowhere else (run 43404580566)."
5. :296 (mention) "Not rehearsed here: the kyverno policy tests and the Go job (neither touched by this branch; kyverno is a downloaded binary)".
6. :303 ticked (a)(b)(c) "Kyverno 1.19.2 `kyverno apply` through the `Cosign` entry with the five expectations admits that released digest, index and platform manifest (in Actions, where Sigstore's trust root is reachable: one run of the spike workflow pointed at the released digest, read-only on the catalogue's package, the owner's go)."
7. :305 (a)(d) "Kyverno warns that the `ClusterPolicy` kind is deprecated (the open decision in `tasks/todo.md`, for phase 4)."
8. :354-355 (a) "**4.2 The rule**: the mode `required` renders the 2.28 rule as one more attestation of the existing `Cosign` entry (ADR 0005 as amended 2026-11-13); `report` and `off` render none"; "with `report` and `off` it is byte for byte the policy rendered before".
9. :366 (c) "`policies/verify-catalogue-images.yaml` is unchanged, the rule being rendered under `required` alone".
10. :371-372 (b)(c) "Kyverno needs Sigstore's trust root, so this is a run in Actions on the owner's go"; "spike run 44749286832 on #401 (read-only). Kyverno 1.19.2 applied the policy as `render-verification.sh` renders it from main's policy file (7420bb7): under `required` hardened-app's digest de937d87086d (with provenance) was admitted and its 0.1.0 digest c559928e156c (released before the provenance steps) rejected, "attestations not found for predicate type https://slsa.dev/provenance/v1"; under `report` both were admitted".
11. :395-396 (c) "2.28 left to 12.1"; "2.28 unexercised with the Kyverno read in its evidence".

### chart/*/README.md (6)

1. chart/cert-manager/README.md:36 (c) "Disabling the optional API-readiness check is preferable to pulling a non-catalogue image, which the registry policy forbids | Req 4.2, Req 4.6".
2. chart/cert-manager/README.md:53 (c) "so it does not appear in the policy-gated manifests".
3. chart/grafana/README.md:48 (c) "disabled so the policy gate only sees catalogue images | Req 4.6".
4. chart/grafana/README.md:76-77 (a, a measurement in the legacy CLI's result count) "Verified: `kyverno apply` over the rendered manifests passes 3/3 (digest, registry, nonroot), with no non-catalogue images and no shell init containers."
5. chart/hardened-app/README.md:30-31 (c) "The chart gate (`.github/workflows/chart.yml`) renders this alongside the adapted charts and runs the Kyverno policies over the manifests (Req 4.6)".
6. chart/valkey/README.md:48 (c) "`policies/require-nonroot.yaml` (the restricted Pod Security Standard since 2026-12-02, finding F16) accepts it at either level as long as no container sets it false; stated at pod level so the pod says it once, as the gate before that date required".

### triage/LOG.md (10, heading and binding sentence)

1. :1308 "### The mechanism: why 13.1.5 arrived a day late" (under "## 2026-09-03"), :1316 (mention) "a kyverno rebase ran `refresh-grafana.sh` against `scripts/`". A Kyverno tool-pin pull request once triggered a post-upgrade task; fixed in #131.
2. :2196 "## 2026-10-19: grafana deactivated, the switch exercised live; twelve moot exceptions retired", :2231 (c) "re-attestation, admission proof and visibility invariant keep running over it".
3. :3019 "## 2026-10-23: the KEV feed outage drill, both arms fail closed by name (task 16.8)", :3095-3096 (c) "`verify-catalogue: 26 admitted, control rejected; the admission policy holds over every tag-referenced digest (Req 2.24)`". The script's log line as evidence.
4. :3251 "## 2026-10-26: deliberate violations, every lint refuses by name (task 16.15)", :3284-3287, :3310-3322 (c, legacy evidence) "the chart gate (kyverno apply) fail the step and print what they refused to the job's log, with no GitHub annotation"; rows 19 to 21: "chart gate 40334006281 (require-image-digest)", "chart gate 40334100881 (require-nonroot)", "chart gate 40334200141 (restrict-registries)"; row 16: "`policies/restrict-registries.yaml` edited by hand".
5. :4046 "## 2026-11-05: a report through the private channel, handled and closed as a drill (task 16.14)", :4086 (c) "the admission clause of 2026-10-28 (README "What a signature means here", SECURITY.md "What a signature does not say")".
6. :4599 "## 2026-11-20: SLSA provenance on every release, the evidence of task group 18 [...]", :4620, :4622, :4632 (b) "| Kyverno over the released digest | spike 44411812054 on #401 | admitted with the five expectations, index and both platforms; a ref that was not built refused |"; "| The rendered `required` rule | spike 44749286832 on #401 | the digest with provenance admitted, hardened-app 0.1.0 (released before) rejected for the missing provenance attestation; under `report` both admitted |"; "ledger row 2.28 waits for that first daily proof."
7. :4793 "## 2026-12-03: the ledger's evidence re-read through GitHub's API (F31)", :4816, :4838 (c) "a line the ledger quotes from a log (`NOT ADMITTED`, [...]) is not re-observed here"; "job `render + policy gate` success".
8. :4895 "## 2026-12-05: cosign v3 re-measured for register row M5", :4924-4931, :4937-4941, :4943-4950 (a)(b)(d) "Kyverno 1.19.2 (the pin) reads v3 only with `type: SigstoreBundle`. The repository's policy shape (the default type, Cosign) refuses the v3 copy with "no signatures found", as 1.18.2 did, and admits the v2 copy. [...] A policy holding both entries refuses both copies (the entries must all pass)"; "**Not measured.** [...] Kyverno's ImageValidatingPolicy"; "**The decision.** The owner's, 2026-12-05: stay on cosign v2. [...] the admission policy moves to `type: SigstoreBundle` with a plan for the digests signed with v2".
9. :5080 "## 2026-12-08: the policy file's schema refuses a misspelled key by name (task 21.2)", :5134-5136 (c) "`spdxjsn` for `spdxjson` under `verification.required.attestations` took the SBOM requirement out of the rendered admission policy without a word".
10. :5146 "## 2026-12-08: the declared addresses, a changed feed and a changed log refused by name (task 21.3)", :5161-5162, :5186 (a)(c) "`scripts/render-verification.sh` writes it for every attestor of the admission policy"; "the annotation of `policies/verify-catalogue-images.yaml`: `render-verification: policies/verify-catalogue-images.yaml differs from its rendered form (Req 7.9); [...]`".

### data/*.md (6, one line each)

1. data/spike-cosign-v3-2026-12-05.md (:13, :47-53, :67, :76) Measured Kyverno 1.19.2 and 1.18.2 `verifyImages` on cosign v2 and v3 copies, key attestor, one pod per apply; :76 "Kyverno ImageValidatingPolicy (the CEL successor the 1.19.2 deprecation warning points to); `kyverno test` (policies/tests covers only the shape policies, not verify-catalogue-images)" under not measured; :640 holds the deprecation warning verbatim.
2. data/slsa-provenance-spike-2026-11-11.md (:28, :206-260) Measured Kyverno 1.19.2 `kyverno.io/v1` ClusterPolicy `verifyImages` on GitHub's bundle: `SigstoreBundle` reads it, `Cosign` does not; exact `subject`, condition keys without `predicate.`; :260 every read printed the deprecation notice.
3. data/cosign-bundle-coexistence-2026-11-11.md (:73, :162, :212-225, :254-283, :316, :425-426, :469) Measured Kyverno 1.19.2 `Cosign` entry on the unpacked `.att` layer and the chain annotation it needs; :316 and :469 say admission in a cluster was not measured.
4. data/supply-chain-lab-readme.md (:182-189, :214) The lab the policies were ported from: "make policy-test # helm template | kyverno apply policies/ --resource -" and "`verify-images.yaml` is what checks it at admission time".
5. data/image-onboarding-practices-2026-10-15.md (:20, :178, :183) Records the gate's behaviour as an input to Decision 14: "A chart pins its image by digest (Kyverno `require-image-digest`, no placeholder)"; option F would touch "Kyverno restrict-registries".
6. data/docker_internal_build.md (:31, :38, :43-44) No measurement; names kyverno as a DHI chart and "the Kyverno restricted policy" upstream charts moved to pass.

### Other documents in the part, outside the "at least" list (11)

1. .github/PULL_REQUEST_TEMPLATE.md:27 (c) "Runtime workloads meet the restricted Pod Security Standard on the pod and every container (the Kyverno gate) and run as 65532 (the e2e)".
2. .github/rulesets/README.md:6 (c) "the render and policy gate and `PR body`".
3. triage/README.md:290-292 (c) "**Invariants** (Req 2.21, 2.24, 6.44, 6.45, 6.51): visibility, the admission proof, exactly one OpenVEX attestation everywhere".
4. CLAUDE.md:31 (b) "Tools like kyverno/kind/trivy install fine from GitHub releases."
5. conductor/tracks/policy-addresses_20261208/spec.md:30 (a)(c) "**It sets** the log address of every attestor in the rendered admission policy".
6. conductor/tracks/policy-addresses_20261208/spec.md:61 (mention) "Kyverno and cosign both call the service by this name."
7. conductor/tracks/policy-addresses_20261208/spec.md:67-76, :214 (a)(c) "WHEN `scripts/render-verification.sh` renders `policies/verify-catalogue-images.yaml` THE Repository SHALL write `verification.rekor` as every attestor's log address."; acceptance: "renders that address for every attestor and the public one nowhere". A second track-level EARS clause in legacy terms.
8. conductor/tracks/policy-schema_20261207/plan.md:80-81 (b)(c) "`render-verification.sh` walks four attestation types and drops any other key without a word"; "for `spdxjson: []` the renderer writes an attestor set without an entry and Kyverno 1.18.2's CLI does not apply that policy".
9. conductor/tracks/deliberate-violations_20261025/spec.md:40 and plan.md:61 (c) "the chart gate (`render every chart and gate with kyverno`, `require-image-digest`)"; "yamale and kyverno apply print to the log only".
10. conductor/tracks/docs-consolidation_20261120/plan.md:21 (c) "the consumer side (the recipe step, the Kyverno rule under `required`)".
11. conductor/tracks/fail-closed-release_20261027/spec.md:101 (c) "the admission proof reads tag-referenced digests and the declared control digest".

---

## Unsure

1. **Req 4.6, whether the sentence itself needs an amendment.** It is kind-neutral. It needs one only if the new policy cannot hold "the restricted Pod Security Standard" whole, or if the version pin has no counterpart. No document measures either.
2. **Req 2.23 and 2.28 in the new image kind.** "solely on", "either that identity or", an SPDX attestation plus OpenVEX plus five equality conditions, read from cosign's `.att` layout with the chain annotation: none of this is measured for ImageValidatingPolicy anywhere in the repository (LOG.md:4939-4940).
3. **The legacy stratum "signed at the index only"** (README.md:77-78) and the superseded digests (design.md:421-422). Admitted today at the index digest; unmeasured for the new kind.
4. **lanes.md:1211, "a batch verdict was measured wrong on 2026-09-03".** No record of that measurement was found in LOG.md, design.md, the ADRs or data/. It may live in a script comment or the archive. It is unknown whether it holds for the new kinds.
5. **ADR 0005:126-129, "keep holding it when Renovate moves either pin".** The only `kyverno apply` of the `required` shape found in the documents is the one-off spike on #401. Whether a standing check exists is in the other reader's part.
6. **RFC 0003:200-202, "one Kyverno policy" carries 65532.** A comment-only grep shows `policies/require-nonroot.yaml:20` naming 65532 in a comment. Whether the sentence binds after the migration depends on the new file.
7. **user-manual.md:2084, "the cluster policy asks for no provenance".** It may be read as the kind name or as "the policy for a cluster".
8. **Job and step names.** "render + policy gate", "yamllint, pin lint, policy tests", "kyverno policy tests (Req 4.6 gate self-test)", "render every chart and gate with kyverno (Req 4.6)", "admission proof unit tests (Req 2.24)" bind only if the migration renames them.
9. **Output wording.** `fail: 0`, "pass 3, fail 0", "13/13 in `kyverno test`", "passes 3/3" and `NOT ADMITTED` are quoted as evidence or instruction. Whether the new CLI path prints the same is not in the documents.
10. **Low finding F85** (low-findings.md:1193-1211, majors wait for dashboard approval). 1.19 to 1.20 is not a major, so probably no bearing.
11. **Low finding F57, option 1.** It would put CRD objects in front of the gate; whether a policy objects depends on what the new policies match.
12. **Closed tracks' EARS clauses in legacy terms** (slsa spec.md:80, policy-addresses spec.md:69). Whether a closed track's spec is amended or left as history is a convention I did not find stated.
13. **requirements-check readings/** are raw records under SHA256SUMS. I assume they are never edited.
14. **catalogue-policy.yaml:155-167, comments.** "the two Kyverno policies (verify-catalogue-images, restrict-registries) render their image globs from it", "the imageReferences glob", "every attestor's log address in the rendered admission policy". Legacy wording in a configuration file that may fall between the two readers' parts.
15. **The devcontainer's Kyverno 1.18.2** (review.md:740, low-findings.md:643) sits in the workspace Dockerfile, outside this repository. user-manual.md:2987 says the gate runs in the devcontainer; whether that binary can run the new kinds is not stated.
16. **README.md:52 and tasks.md:81 say "non-root" / "nonroot"** where 4.6 now says the restricted standard. Stale since F16, independent of the kind.

## Not read

- `docs/archive/**`: counted only (14 files name Kyverno; `docs/archive/todo-until-2026-11-21.md` has 19 such lines). No item taken.
- Scripts, workflows and `policies/*.yaml`: the other reader's part. Exceptions: a comment-only grep of `policies/` and `catalogue-policy.yaml:150-172`, for question 3.
- design.md, user-manual.md, lanes.md, CONVENTIONS.md, tasks.md, tasks/todo.md, SECURITY.md, README.md: hit passages with context, not line by line. A passage on the topic that uses none of the search words is missed.
- requirements.md: Req 1, 3 and 6 outside lines 258-270, by grep only.
- triage/LOG.md (5,244 lines): by keyword only; ten entries read at the hit.
- requirements-check `review.md` and `low-findings.md`: hit lines and F16, F37, F42, F43, F57, F59, F85 in full; the other findings not read. `spec.md`, `plan.md`, `kept-for-later.md`, `readings/*`: grep only.
- slsa-build-l2 `spec.md` and `plan.md`: hit lines; FR-2, dependencies and risks in full.
- ADR 0004: hit lines only. ADR 0001, ADR 0002: grep only, no hit. RFCs: hit passages only.
- data/*.md: the Kyverno lines only, as asked.
- Other conductor tracks: grep only; five gave the hit lines listed above.
- `conductor/index.md`, `conductor/product-guidelines.md`, `tasks/lessons.md`: grep only, no relevant hit.
- `chart/*/README.md`: hit lines only.

## Count of items per document

| Document | Items |
|---|---|
| .specs/dhc-catalogue-mvp/requirements.md | 32 |
| .specs/dhc-catalogue-mvp/design.md | 38 |
| .specs/dhc-catalogue-mvp/tasks.md | 24 |
| tasks/todo.md | 5 |
| docs/user-manual.md | 46 |
| docs/lanes.md | 29 |
| docs/CONVENTIONS.md | 14 |
| docs/live-evidence.md | 13 |
| docs/decisions/0003-one-openvex-document-per-digest.md | 8 |
| docs/decisions/0004-re-attestation-replaces.md | 2 |
| docs/decisions/0005-slsa-provenance-verifier.md | 17 |
| docs/decisions/rfc-0001-modularity.md | 1 |
| docs/decisions/rfc-0002-substrate-choice.md | 2 |
| docs/decisions/rfc-0003-configuration.md | 7 |
| README.md | 6 |
| SECURITY.md | 6 |
| conductor/product.md | 2 |
| conductor/tech-stack.md | 4 |
| conductor/workflow.md | 1 |
| conductor/tracks.md | 2 |
| conductor/tracks/requirements-check_20261122/review.md | 19 |
| conductor/tracks/requirements-check_20261122/low-findings.md | 5 |
| requirements-check, other files (suggestions, plan, readings) | 4 |
| conductor/tracks/slsa-build-l2_20261028/spec.md | 12 |
| conductor/tracks/slsa-build-l2_20261028/plan.md | 11 |
| chart/*/README.md (four files) | 6 |
| triage/LOG.md | 10 |
| data/*.md (six files) | 6 |
| Other documents (PR template, rulesets README, triage README, CLAUDE.md, four other tracks) | 11 |
| **Total** | **343** |

Unsure: 16 entries.