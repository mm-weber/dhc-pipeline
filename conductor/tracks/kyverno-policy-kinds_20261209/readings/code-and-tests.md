# Kyverno migration change surface: code, tests, workflows and data files

**What was read, and at which commit.** Worktree `/workspace/repos/dhc-pipeline/kyverno-track` at `00ca296856636e62888a0c634a06c432a1237f5a` (subject: "feat: the log and feed addresses taken from the policy file (Req 7.13, 7.10; task 21.3) (#500)"). Every path below is relative to that root. Read with `cat`, `sed`, `rg` and one `git log -1`; nothing was written, no script or test was run, no network was used. Read in full: all six files under `policies/`, `scripts/render-verification.sh` and its test, `scripts/verify-catalogue.sh` and its test, `.github/workflows/chart.yml`, `scripts/render-chart.sh`. Every other file was read at its grep hits with surrounding lines. No Kyverno binary was run, so nothing here is a measurement of Kyverno 1.19.2 or 1.20; such questions are under "Unsure".

## 1. `policies/`

### `policies/require-image-digest.yaml` (hand-written)
- `:1-2` `apiVersion: kyverno.io/v1` / `kind: ClusterPolicy`: the kind itself.
- `:4` `name: require-image-digest`: referenced by `policies/tests/kyverno-test.yaml:13,26,44,49,53`; the file name by `.github/workflows/chart.yml:49`.
- `:6-8` annotations `policies.kyverno.io/title`, `/category: dhc-supply-chain`, `/description`: annotation keys on the old kind.
- `:17` `validationFailureAction: Enforce` and `:18` `background: false`: fields of the old spec.
- `:20` `- name: check-image-digest`: per-rule name, used by `kyverno-test.yaml:14,27,45` and as `autogen-check-image-digest` at `:50,54`.
- `:21-25` `match: any: - resources: kinds: - Pod`: Pod only; controllers are reached through autogen.
- `:27-30` `message:` "Image references require a resolved sha256 digest".
- `:31-33` comment "`pattern:` has no character classes, hence foreach + regex. The multi-select then flatten is Kyverno's idiom": becomes wrong.
- `:34-35` `foreach: - list: "request.object.spec.[containers, initContainers, ephemeralContainers][]"`: JMESPath over three container lists.
- `:36-41` `key: "{{ regex_match('^[^@]+@sha256:[a-f0-9]{64}$', element.image) }}"`, `operator: Equals`, `value: false`: a `{{ }}` expression. The regex (anchored, 64 lower-case hex) is what five fixtures hold.

### `policies/require-nonroot.yaml` (hand-written)
- `:1-2` kind; `:4` `name: require-nonroot`; `:6-8` annotations; `:23-24` `validationFailureAction`, `background`.
- `:9-21` description, tied to the built-in: "Kyverno's built-in podSecurity check reads the pod and every container, init container and ephemeral container"; "v1.32 is the newest version Kyverno 1.18 and 1.19 accept here, so the pin is v1.32"; "The version is pinned, not latest, so a Kyverno upgrade cannot change the standard unseen".
- `:26` `- name: check-run-as-nonroot`: used by `kyverno-test.yaml:22,35,40` and as `autogen-check-run-as-nonroot` at `:62`.
- `:36-38` `podSecurity:` / `level: restricted` / `version: v1.32`: the whole check is the built-in that the new kinds do not have.

### `policies/restrict-registries.yaml` (rendered by `render-verification.sh:303-336`)
- `:1-3` "Rendered by scripts/render-verification.sh ... do not edit".
- `:4-5` kind; `:7` `name: restrict-registries`; `:16-17` failure action and background.
- `:19` `- name: check-registry`: used by `kyverno-test.yaml:18,31` and as `autogen-check-registry` at `:58`.
- `:28-33` `pattern:` with `=(initContainers):` and `- image: "ghcr.io/mm-weber/dhc/*"` twice: `pattern:`, the conditional anchor and the glob are legacy. It covers `containers` and `initContainers`, not `ephemeralContainers`.

### `policies/verify-catalogue-images.yaml` (rendered by `render-verification.sh:130-186`)
- `:4-5` kind; `:7` `name: verify-catalogue-images`; `:16-18` `validationFailureAction: Enforce`, `background: false`, `webhookTimeoutSeconds: 30`.
- `:20` `- name: require-signature-and-attestations` (also in `verify-catalogue_test.sh:99` and the render test's expected text at `:308`).
- `:26-28` `verifyImages:` / `- imageReferences:` / `- "ghcr.io/mm-weber/dhc/*"`.
- `:29-35` `attestors: - entries: - keyless:` with `subject`, `issuer`, `rekor: url:`.
- `:36-58` `attestations:` with `- type: https://spdx.dev/Document` (releaser only) and `- type: https://openvex.dev/ns` with `- count: 1` (`:47`) over two keyless entries.
- No provenance entry at this commit: `catalogue-policy.yaml:58` says `provenance: report`.
- This policy is not in `kyverno-test.yaml` (`:5-8` lists three). Its only execution is `verify-catalogue.sh` in `rescan.yml`.

### `policies/tests/kyverno-test.yaml`
`:1-4` `apiVersion: cli.kyverno.io/v1alpha1`, `kind: Test`, `name: dhc-policy-gate`. `:5-8` three policies by relative path. `:9-10` `resources.yaml`. No row has `kind:` or `isValidatingPolicy`; every row has `rule:`.

| Lines | policy | rule | resources | result |
|---|---|---|---|---|
| 13-16 | require-image-digest | check-image-digest | good-pod | pass |
| 17-20 | restrict-registries | check-registry | good-pod | pass |
| 21-24 | require-nonroot | check-run-as-nonroot | good-pod | pass |
| 26-29 | require-image-digest | check-image-digest | tag-pod | fail |
| 30-33 | restrict-registries | check-registry | foreign-registry-pod | fail |
| 34-37 | require-nonroot | check-run-as-nonroot | root-pod | fail |
| 39-42 | require-nonroot | check-run-as-nonroot | container-root-pod, escalation-pod | fail |
| 44-47 | require-image-digest | check-image-digest | placeholder-digest-pod, placeholder-init-pod, short-digest-pod | fail |
| 49-52 | require-image-digest | autogen-check-image-digest | good-deployment | pass |
| 53-56 | require-image-digest | autogen-check-image-digest | placeholder-deployment | fail |
| 57-60 | restrict-registries | autogen-check-registry | good-deployment | pass |
| 61-64 | require-nonroot | autogen-check-run-as-nonroot | good-deployment | pass |

- All twelve `rule:` values bind; the four `autogen-` rows (`:50,54,58,62`) name rules that do not exist in that form.
- Not asserted today: a failing Deployment for restrict-registries or require-nonroot.

### `policies/tests/resources.yaml` (11 resources: 9 Pods, 2 Deployments)

| Name | Kind | Lines | Meant to violate |
|---|---|---|---|
| good-pod | Pod | 4-20 | nothing |
| tag-pod | Pod | 22-31 | require-image-digest (`hardened-app:1.0.0`, tag only) |
| foreign-registry-pod | Pod | 33-42 | restrict-registries (`docker.io/library/nginx@sha256:bbb…`) |
| root-pod | Pod | 44-51 | require-nonroot (no securityContext at all) |
| good-deployment | Deployment | 53-82 | nothing; one init container, one container |
| placeholder-digest-pod | Pod | 86-95 | require-image-digest (`@sha256:PENDING-FIRST-MAIN-BUILD`) |
| placeholder-init-pod | Pod | 99-111 | require-image-digest on the initContainers path (`@sha256:TODO`) |
| short-digest-pod | Pod | 115-124 | require-image-digest (`@sha256:abcdef0123456789`) |
| placeholder-deployment | Deployment | 129-148 | require-image-digest through the pod template, placeholder in initContainers |
| container-root-pod | Pod | 153-170 | require-nonroot (container `runAsNonRoot: false`, `runAsUser: 0`) |
| escalation-pod | Pod | 174-187 | require-nonroot (`allowPrivilegeEscalation` unset, no seccompProfile) |

- The resources are plain Kubernetes objects and stay valid.
- Legacy wording in comments: `:126-128` "so the autogen rule is the one the gate actually runs" and "a rewritten foreach list"; `:84-85` "the shape the old glob matched".
- The namespace `ghcr.io/mm-weber/dhc` is a literal here on purpose (`catalogue-policy.yaml:161-162`).

## 2. `scripts/render-verification.sh`

**Outputs.** `:49` `KYVERNO_REL = "policies/verify-catalogue-images.yaml"`, `:50` `REGISTRY_REL = "policies/restrict-registries.yaml"`, `:51` `DOC_RELS = ["README.md", "docs/user-manual.md"]`.

**Lines that emit policy text.**
- `:117-125` `keyless(role, indent)`: emits `- keyless:` / `subject:` / `issuer:` / `rekor:` / `url:`.
- `:130-161` head of `verify-catalogue-images.yaml`: `:133-134` kind, `:136` name, `:138-143` annotations, `:145-147` `validationFailureAction`, `background`, `webhookTimeoutSeconds: 30`, `:149` rule name, `:150-154` match Pod, `:155-157` `verifyImages` and `"{registry}/*"`, `:158-160` signature attestor.
- `:162-174` one attestation block per declared type, fixed order `["spdxjson", "openvex", "cyclonedx", "vuln"]`. `:110-115` maps cosign aliases to predicate URLs. `:171` writes `- count: 1` when a type has more than one role. `:172` writes `- type: ...` / `attestors:`.
- `:175-186` the provenance block, only when `prov_mode == "required"`.
- `:303-336` whole text of `restrict-registries.yaml`: `:306-307` kind, `:309` name, `:321` `check-registry`, `:330-335` `pattern:` with `=(initContainers):` and two `"{registry}/*"`.
- `:296`, `:337` `emit(...)` calls.

**Declared values substituted.**
- `verification.registry` (`:66`): `:141`, `:157`, `:315`, `:329`, `:333`, `:335`.
- `verification.issuer`: `:122`. `verification.rekor`: `:124`; missing or empty ends the run with exit 2 (`:70-72`).
- `verification.roles.<role>.identity`: `:121`. The `attests` lists are not read.
- `verification.required.signature` (`:127`): `:160`, `:179`. `verification.required.attestations` (`:128`): `:162-174`.
- `release.provenance` (`:93`) and `verification.provenance.expectations.*` (`:185`).

**What `--check` compares.** `emit()` at `:287-294`: reads the committed file and compares its whole text to the rendered text; a missing file counts as different. Each difference prints `::error file=<path>::render-verification: <path> differs from its rendered form (Req 7.9); edit catalogue-policy.yaml and re-run scripts/render-verification.sh` (`:280-285`); exit 1 at `:353-354`. For the two documents the whole file is compared after splicing the block between the markers (`:339-351`).

**What the provenance mode adds.**
- `off`, no key, or any other word: nothing in the policy.
- `report`: nothing in the policy; only the consumer block gains a step (`:252-273`).
- `required`: one more attestation after the others. Exact shape from `:178-186`:

```yaml
            - type: https://slsa.dev/provenance/v1
              attestors:
                - entries:
                    - keyless:
                        subject: <roles[required.signature].identity>
                        issuer: <verification.issuer>
                        rekor:
                          url: <verification.rekor>
              conditions:
                - all:
                    - key: "{{ runDetails.builder.id }}"
                      operator: Equals
                      value: "<expectations.builder_identity>"
                    - key: "{{ buildDefinition.buildType }}"
                      operator: Equals
                      value: "<expectations.build_type>"
                    - key: "{{ buildDefinition.externalParameters.workflow.repository }}"
                      operator: Equals
                      value: "<expectations.source_repository>"
                    - key: "{{ buildDefinition.externalParameters.workflow.path }}"
                      operator: Equals
                      value: "<expectations.workflow_path>"
                    - key: "{{ buildDefinition.externalParameters.workflow.ref }}"
                      operator: Equals
                      value: "<expectations.ref>"
```

- The five paths are at `:85-91`; values are written with `json.dumps` (`:185`). The `{{ }}` keys, `operator: Equals` and `conditions: - all:` are legacy.
- Under `report` or `required` a faulty declaration is refused with exit 2 before anything is written (`:94-107`).

**Comments that describe the legacy shape.** `:9` "(Kyverno verifyImages, Req 2.23;"; `:109`; `:165-170` (the `count` reasoning, "RequiredCount in api/kyverno/v1/image_verification_types.go"); `:298-302` "pattern over containers and initContainers, Pod-matched, with kyverno's autogen covering Deployment templates".

**Consumer block (`:191-277`).** Holds no policy syntax. Two sentences speak of the policy: `:241` "no policy verifies it" and `:260-261` "and the verification policy above admits no image without it."

## 3. `scripts/render-verification_test.sh`: assertions bound to the legacy shape

- **Case 1** (`:60-77`): `:68` greps the literal `"verifyImages"`; `:69` `"ghcr.io/acme/imgs/*"`; `:70-74` issuer, both identities, both predicate URLs must stand in the policy text.
- **Case 1b** (`:79-93`): `:87` wants `"name: restrict-registries"`, `"name: check-registry"`, `"ghcr.io/acme/imgs/*"`, `"=(initContainers):"`; `:90` wants exactly two lines `image: "ghcr.io/acme/imgs/*"`.
- **Case 2** (`:95-102`): `:97` cuts text from `spdx.dev/Document` to `openvex.dev/ns` with awk; `:98` asserts `rescan.yml` is absent there. Binds to per-type inline attestors and to SPDX standing before OpenVEX.
- **Case 2b** (`:104-109`): `:108` wants `^\s+- count: 1$` in the OpenVEX block; `:109` wants no `- count:` in the SPDX block.
- **Case 6** (`:210-217`): `--check` must name `policies/verify-catalogue-images.yaml`.
- **Case 6b** (`:220-227`): `:221` `sed -i 's#ghcr.io/acme/imgs/\*#docker.io/*#'`; if the glob text is absent the sed changes nothing and the case fails.
- **Case 9 expected text** (`:287-347`): the whole legacy policy, including `:292-293` kind, `:304-306`, `:308` rule name, `:314-316` `verifyImages` / `imageReferences`, `:317-323` attestors, `:324-346` attestations with `:335` `- count: 1`.
- **`prov_parsed`** (`:374-435`):
  - `:382-383` `doc["spec"]["rules"]`, `rules[0]["verifyImages"]`; `:385` "not a policy with a verifyImages rule".
  - `:387-388` `["verifyImages"][0]["attestations"]`.
  - `:390-393` `want_attestors = [{"entries": [{"keyless": {"subject", "issuer", "rekor": {"url"}}}]}]`.
  - `:394-405` `want_conditions = [{"all": [...]}]` with five `{"key": "{{ ... }}", "operator": "Equals", "value": ...}`.
  - `:407` one rule and one `verifyImages` entry; `:412-413` rest unchanged; `:416` exactly one more attestation.
  - `:422` `sorted(added) != ["attestors", "conditions", "type"]`; `:426`; `:430`.
- **Case 9a** (`:437-450`): six named assertions: one-entry, one-more, type, attestor, conditions, rest-unchanged.
- **Case 9b** (`:452-466`): `:458` under `report` and `off` the policy is `cmp -s` equal to the expected text.
- **Case 9c** (`:468-482`): drift must name `policies/verify-catalogue-images.yaml` (`:474`).
- **Case 9d** (`:484-519`): `:496` neither policy file exists after a refusal; `:504` under `off` byte equality again.
- **Case 11** (`:770-794`): `:781` counts `'^ +- keyless:$'`; `:782` counts `'^ +url: https://rekor\.example\.org$'`; `:783` wants the counts equal; `:789` wants no `rekor.sigstore.dev`. Binds to one `url:` line per keyless entry.
- **Case 12** (`:796-847`): `:832` lists both policy file names; `:837` wants `policies/` empty in a never-rendered tree.
- **File paths**: `:63`, `:83`, `:144`, `:351`.
- **Not bound to the kind**: cases 3, 3a, 3b, 3c, 3d, 4, 5, 7, 7b, 8, 10a to 10e (the consumer block). `:563-564` hold the sentence of `render-verification.sh:260-261`.

## 4. `scripts/verify-catalogue.sh`

- **Policy file**: `:50` `POLICY="$ROOT/policies/verify-catalogue-images.yaml"`; `:53` missing gives exit 2.
- **Pod per digest**: `:76-78` reduces enumeration columns 1 to 3 to unique `repository@index-digest` with tags joined. `:82-95` `pod_file()` writes one `v1` Pod: `metadata.name`, one container `c`, `image: <ref>`; no namespace, no securityContext. Names are `admit-%03d` (`:98`).
- **Control**: `:55-64` reads `verification.control`; empty gives exit 2. `:102-103` writes it as Pod `control-must-reject`.
- **Command line** (`:109-110`), once per Pod: `kyverno apply "$POLICY" --resource "$WORK/pod-$name.yaml" --registry -p --output-format json > "$WORK/raw-$name" 2>>"$WORK/kyverno.err" || true`. The exit status is discarded on purpose (`:105-106`).
- **Report parsing** (`:115-135`):
  - `:118-121` takes stdout from the first `{` or `[` and parses it as JSON.
  - Fields read: `results` (`:124`), `resources[].name` (`:125-126`), `result` (`:129,134`), `message` cut to 4000 characters (`:134`).
  - Fields not read: `policy`, `rule`, `kind`, `summary`. The script binds to no rule or policy name.
  - `:127` ranks `error` 3, `fail` 2, `pass` 1; any other word ranks 0.
  - `:141-143` no JSON at all: `kyverno produced no policy report for <name>`, exit 1.
  - `:195` a Pod without a row reads as `missing`.
- **"Must be rejected" in code** (`:197-203`): for a name starting with `control`, only `result == "fail"` is a rejection. `pass` gives "the CONTROL was ADMITTED"; anything else gives "not a rejection".
- **Catalogue digests** (`:204-215`): `pass` counts as admitted; `fail` gives `NOT ADMITTED: tag-referenced digest ...`; anything else gives `<RESULT> on ...; not verified is not admitted`.
- **Cosign second opinion** (`:145-190`, called at `:207-208`): only for a catalogue digest that did not pass. It reads issuer, roles and required from `catalogue-policy.yaml`, not from the rendered policy. It runs `cosign verify` (`:177`) and `cosign verify-attestation --type <alias>` per role (`:180-181`), on the index and on each platform manifest. It is recorded under `cosign` and printed as `::notice::`; it never changes the verdict and does not ask for provenance. Independent of the kind.
- **Output**: `:217-218` JSON `{control, resources: [{name, ref, tags, result, message, cosign?}], failures, warnings}`. `:228` success line "verify-catalogue: N admitted, control rejected; the admission policy holds over every tag-referenced digest (Req 2.24)".
- **Exit codes**: 2 for usage (`:45-48`), missing enumeration (`:52`), missing policy (`:53`), no control (`:61-64`), empty enumeration (`:79`); 1 for no report (`:143`) or any failure (`:225-227`); 0 otherwise.
- **Comments that state legacy measurements**: `:23-25` "a ClusterReport with one result per resource; measured on kyverno 1.18.2, which prints a text preamble first"; `:27-33` "RequiredCount in image_verification_types.go"; `:210-212`.

### `scripts/verify-catalogue_test.sh`
- **One kyverno stub** (`:79-104`): `:81` logs its arguments; `:86` prints `Applying 1 policy rule(s) to N resource(s)...`; `:99-100` emits `{"result": r, "policy": "verify-catalogue-images", "rule": "require-signature-and-attestations", "resources": [{"kind": "Pod", "name": n}], "message": ...}`; `:102` wraps it as `{"kind": "ClusterReport", "summary": {}, "results": results}`.
- **Policy fixture**: `:69` `apiVersion: kyverno.io/v1\nkind: ClusterPolicy\nmetadata: {name: verify-catalogue-images}`. Only its existence is used.
- **Assertions on rule or policy names in the output**: none.
- **Assertions on the invocation**: `:117` four `^kyverno apply` lines; `:127` `kyverno apply .*policies/verify-catalogue-images.yaml .*--resource .*--registry`; `:129` `-p .*--output-format json|--policy-report .*--output-format json`.
- Everything else is neutral to the kind.

## 5. The three workflow call sites

### `.github/workflows/validate.yml`
- `:101-104`, in the job named `yamllint, pin lint, policy tests` (`:13`):
  ```
  - name: kyverno policy tests (Req 4.6 gate self-test)
    run: |
      scripts/install-tool.sh kyverno "${RUNNER_TEMP}/bin"
      "${RUNNER_TEMP}/bin/kyverno" test policies/tests/
  ```
- **Failure**: a non-zero exit of `kyverno test` fails the step and the job. The later steps of the job have no `if:` and do not run, among them the drift check (`:121-122`). An install failure prints `::error::install-tool: kyverno: checksum MISMATCH ...` (`install-tool.sh:253`).
- `:121-122` `scripts/render-verification.sh --check`: fails with one `::error file=...` line per drifted artifact.
- Test steps that run the files above: `:324-325`, `:394-395`, `:344-345`, `:303-304`, `:565-568`.
- `:22-25` `yamllint .` reads `policies/`. `.yamllint.yaml:7-9` keeps line length a warning.
- `:85-91` the lychee step checks relative links in every Markdown file; `docs/lanes.md` links to two policy files (section 9).

### `.github/workflows/chart.yml`
- `:32-37` installs helm, ct and kyverno.
- `:41-58`, in the job named `render + policy gate` (`:18`):
  ```
  for d in chart/*/; do
    echo "::group::$d"
    if scripts/render-chart.sh "$d" > /tmp/rendered.yaml; then
      kyverno apply \
        policies/require-image-digest.yaml \
        policies/restrict-registries.yaml \
        policies/require-nonroot.yaml \
        --resource /tmp/rendered.yaml || rc=1
  ```
- **Failure**: a non-zero exit sets `rc=1`, the loop goes on, the step ends with `exit $rc`. The exit status is the only signal; no report is parsed.
- Binds to the three file names (`:49-51`) and to the CLI's exit status.
- Four chart directories are gated: cert-manager, grafana, hardened-app, valkey.

### `.github/workflows/rescan.yml`
- `:174-186` installs kyverno; `:163-168` the ghcr.io login that `--registry` relies on.
- `:509-560` step `invariants`; `:522` `scripts/verify-catalogue.sh . "$OUT/enumeration.tsv" "$OUT/verify-catalogue.json" || rc=1`.
- **Failure**: `rc=1`, the other invariants still run, `exit "$rc"` at `:560`. The annotations are the script's `::error::verify-catalogue: ...` lines.
- Downstream: `:1143` refuses the catalogue page when `verify-catalogue.json` is missing or empty; `:1204` hands it to the status tool as `--admission`.
- Comments only: `:171`, `:178-179`, `:517-521`.

### `.github/workflows/build.yml`
No Kyverno step. Comments only: `:361-362` "cosign v3 writes a bundle layout Kyverno 1.18.2 and Trivy 0.72.0 cannot find"; `:1303`.

## 6. The pin and its tests

- `scripts/install-tool.sh`: `:61-63` `KYVERNO_VERSION="1.19.2"` and its `KYVERNO_SHA256`; `:129-137` asset `kyverno-cli_v${KYVERNO_VERSION}_linux_x86_64.tar.gz`, member `kyverno` at the archive root (`:258`). Comments: `:13-14`, `:85-86`.
- `scripts/install-tool_test.sh`: `:29` `KYVERNO_VER=1.19.2`, `:35` `KYVERNO_PIN=357eaf1d...`, `:31`, `:33`; `:490` "the shipped kyverno pin is the documented digest"; `:571` `assert_pin_block kyverno ...`. Lines `:29` and `:35` repeat the shipped pin and move with it.
- `scripts/lint-pins.sh`: comments only (`:171`, `:202`). `scripts/lint-pins_test.sh`: `:40` creates `policies/tests`; `:75-78` case 6 "policies/ not scanned"; comments `:149`, `:552`.
- `renovate.json5`: `:15` `enabledManagers: ["custom.regex", "github-actions", "gomod", "npm"]`; no manager reads `policies/`. `:148-188` the pin-script manager, `:164` `/^scripts/install-(scanners|tool)\\.sh$/`. No package rule names kyverno. Comments: `:152-153`, `:159-160`, `:513`.
- `test/renovate/managers.test.mjs`: `:621`, `:638` "install-tool.sh yields exactly nine deps", `:642` `["kyverno", "kyverno/kyverno"]`.
- `scripts/lint-trust-table.sh:22-23` requires a trust-table row in `docs/user-manual.md` for each tool `install-tool.sh` installs; by tool name, no version.

## 7. `catalogue-policy.yaml` and `catalogue-policy.schema.yaml`

**Declared values the renderer turns into policy text** (`catalogue-policy.yaml`):
- `:163` `registry: ghcr.io/mm-weber/dhc`; `:164` `issuer:`; `:174` `rekor: https://rekor.sigstore.dev`.
- `:176-182` roles `releaser` (build.yml@refs/heads/main) and `re-attester` (rescan.yml@refs/heads/main).
- `:185-189` `required:` with `signature: releaser`, `spdxjson: [releaser]`, `openvex: [releaser, re-attester]`.
- `:199-206` `provenance:` with `predicate_type: https://slsa.dev/provenance/v1` and the five expectations: `builder_identity`, `build_type: https://actions.github.io/buildtypes/workflow/v1`, `source_repository`, `workflow_path: .github/workflows/build.yml`, `ref: refs/heads/main`.
- `:58` `provenance: report`: the mode. `:38-57` describe the three modes.
- `:212` `control: ghcr.io/mm-weber/dhc/grafana@sha256:4660...`: not rendered; read by `verify-catalogue.sh:55-59`.

**Comments that name legacy syntax**: `:157-160` "the two Kyverno policies (verify-catalogue-images, restrict-registries) render their image globs from it" and "needs it for the imageReferences glob"; `:207-208` "(so imageReferences match it)". Neutral: `:3-4`, `:166-167`, `:183`, `:195`.

**Job names declared as required checks**: `:428` `"yamllint, pin lint, policy tests"`, `:431` `render + policy gate`. Also in `.github/rulesets/main_sec.json:45,57`, `scripts/lint-governance-policy_test.sh:74,77,96,114,152,155`, `scripts/check-pr-body_test.sh:469-470`. They bind only if a job is renamed.

**Schema** (`catalogue-policy.schema.yaml`): `:37` mode enum; `:70-116` the `verification` shape; `:99` the four attestation types; `:105-112` the provenance block; `:116` the control regex. No key is bound to the kind. Comments describing today's renderer: `:61`, `:73`, `:81`, `:96-98` "for an empty list it writes an attestor set without an entry".

## 8. Provenance scripts

- `scripts/check-provenance.sh` runs cosign and jq, never Kyverno. It states that it mirrors the policy rule: `:9-10`; `:202`; `:429-430`; `:569-572` "the policy's rule admits on any statement that meets the conditions, wherever it stands among the others, and the self-check is neither stricter nor laxer than the rule"; error texts `:594-595`. What binds is the meaning (five equalities, one statement meeting all five), not the syntax.
- `scripts/check-provenance_test.sh`: comments only (`:5`, `:873`, `:1107`, `:1233`, `:1275`, `:1360`, `:1480`, `:1627-1629`).
- `scripts/unpack-provenance.sh:120-125`: "Kyverno reads the intermediate from there and nowhere else". The script copies the `dev.sigstore.cosign/chain` annotation because of how the legacy `verifyImages` path reads it.
- `scripts/unpack-provenance_test.sh`: `:254-257` "Kyverno 1.19.2 reads the intermediate certificate from dev.sigstore.cosign/chain and from nowhere else"; `:553-554`; `:587`.
- `scripts/reattest.sh`: mentions neither Kyverno nor the admission policy; it reads the policy file only (`:108-114`).

## 9. Everything else found by grep

**Inside my part, no kind-specific syntax:**
- `CODEOWNERS:9` `/policies/  @mm-weber`.
- `.github/PULL_REQUEST_TEMPLATE.md:27` "(the Kyverno gate)".
- `scripts/lint-conventions.sh:94` `CHECK_DIRS = ("scripts/", "policies/", "test/", ".github/workflows/")`; `:88-92` a `Check:` path must be an existing file. Its test uses `policies/require-nonroot.yaml` in a sandbox (`:57`, `:77`).
- `scripts/lint-policy-schema_test.sh:290`, `:300`, `:302-306`, `:310-311`: comments.
- `scripts/lint-register-dates_test.sh:82`, `:102`: sandbox text "re-measure with kyverno 1.19.0".
- `scripts/check-pr-body_test.sh:165-178`, `:331-332`: the opening of pull request #411's body ("`1.19.2` → `1.20.0`"), a historical record.
- `scripts/compile-vex.sh:544` and `scripts/compile-vex_test.sh:112`: "vexctl, Trivy, cosign and Kyverno all accept an empty statement list".
- `scripts/lint-rescan-steps.sh:10`; `scripts/lint-rescan-reads_test.sh:1357`, `:1365`, `:1600`, `:1608`, `:1612`.
- `scripts/consumer-smoke.sh:6`, `:96-98`, `:133`, `:139`, `:269-270` and `scripts/consumer-smoke_test.sh:4`, `:30-53`, `:168`: the rendered recipe only.
- `scripts/render-chart.sh:2-3`, `scripts/render-chart_test.sh:2`: "policy gate".
- Rescan tool, reading the script's own record:
  - `triage/rescan/cmd/internal/inputs/inputs.go:223-251` (`control`, `resources[].name`, `ref`, `result`; `pass` is admitted), with its test at `inputs_test.go:229-259`.
  - `triage/rescan/cmd/rescan-status/main.go:13,35,95,241-244`.
  - `triage/rescan/status.go:290-293`.
  - `triage/rescan/page.go:200-208`, `page_test.go:61,80,106`, `page.html.tmpl:56`.
- `chart/valkey/config/values-hardened.yaml:16-21`, `:33-34`; `chart/grafana/config/values-hardened.yaml:36`; `chart/grafana/README.md:48`, `:76` "`kyverno apply` over the rendered manifests passes 3/3"; `chart/valkey/README.md:48`; `chart/hardened-app/README.md:30-31`.
- `data/` (research records):
  - `data/spike-cosign-v3-2026-12-05.md`: 61 hits. `:640` quotes 1.19.2's warning "kyverno.io/v1 ClusterPolicy is deprecated ... migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy". `:76` says ImageValidatingPolicy and `kyverno test` were not measured.
  - `data/slsa-provenance-spike-2026-11-11.md:208-216,249-260,271`.
  - `data/cosign-bundle-coexistence-2026-11-11.md:26,316,425`.
  - `data/image-onboarding-practices-2026-10-15.md:20,183`.
  - `data/supply-chain-lab-readme.md:189,194-196`.
  - `data/docker_internal_build.md:31,44,92`.
- No `.devcontainer` directory exists in this checkout; `.claude/` has no hit.

**False positives of the grep**: `scripts/package-set-diff_test.sh:236`; `triage/upstream/checks/trivy-vex-oci-multiple-attestations.sh:24` (`vexoci-check-registry`); `chart/hardened-app/templates/deployment.yaml:18` and `chart/hardened-app/values.yaml:25` (`podSecurityContext`).

**Outside my part, but held by a check in my part:**
- `README.md:80-110` and `docs/user-manual.md:163-193`: the rendered block; `--check` compares the whole file.
- `docs/CONVENTIONS.md:138`, `:660`, `:696-698`: `Check:` paths naming the three shape policies; `lint-conventions.sh` fails if a named file does not exist. `:709` names the validate step.
- `docs/lanes.md:442`, `:740`, `:1139`, `:1140`, `:1183`: Markdown links to `../policies/`, `../policies/verify-catalogue-images.yaml`, `../policies/restrict-registries.yaml`; the lychee step fails if a target is gone.
- `docs/user-manual.md:3272`: the trust-table row naming kyverno.
- `docs/CONVENTIONS.md:819` (register row M5): "the admission policy moves to `type: SigstoreBundle`"; its review date is held by `scripts/lint-register-dates.sh`.

**Outside my part, hits listed by line and not read beyond them:**
- `docs/user-manual.md:69,339,409,524-534,1249,2080-2081,2917,2945,2963-2976,3015-3020,3072-3073,3270,3305,3311,3340,3377,3407,3616,3623`. `:3623` quotes "Validation rule 'autogen-check-run-as-nonroot' failed. It violates PodSecurity "restricted:v1.32"".
- `docs/CONVENTIONS.md:11,131,134,142,686-690,702,705-706,815,836`.
- `docs/lanes.md:421,1108,1194,1211`; `docs/live-evidence.md:93,127,128,131,225,228,232`.
- `docs/decisions/0003-...md:55,150`; `0004-...md:63`; `0005-slsa-provenance-verifier.md:35,48,104,127,130,152`; `rfc-0001-modularity.md:122,138`; `rfc-0002-substrate-choice.md:73`; `rfc-0003-configuration.md:81`.
- `README.md:21-22,52,67`; `SECURITY.md:21,133,181-182`; `CLAUDE.md:31`; `triage/README.md:290`; `.github/rulesets/README.md:6`.
- `.specs/dhc-catalogue-mvp/design.md:194,872,884,1069,1294,2427`; `tasks.md:9,161,163,181,185,241,242,250,381-383,496,527,536,542,586`; `requirements.md:48`.
- `conductor/tech-stack.md:34,52`; `product.md:51,80`; `tracks.md:155`.
- `conductor/tracks/`:
  - `deliberate-violations_20261025/plan.md:61`, `spec.md:37,40-42`
  - `policy-addresses_20261208/plan.md:53`, `spec.md:18,69`
  - `policy-schema_20261207/plan.md:81`
  - `requirements-check_20261122/plan.md:113-114`, `review.md:259,263-264,513,1184,1187-1188,1220,1224,1318,1345`
  - `requirements-check_20261122/readings/`: `r2.md:25,28,29`; `r4.md:10,14,27,39`; `r5.md:38`; `r7.md:16`; `r9.md:27,73`; `recheck-r1-r4-r5.md:22`; `recheck-r3-r7.md:29`; `recheck-r9.md:16`
  - `slsa-build-l2_20261028/plan.md:76,303,305,366,371`, `spec.md:87`
- `tasks/todo.md:21,93-99,187,378-381,392`; `tasks/lessons.md:61`. `todo.md:93-99` is the open item on the deprecation.
- `triage/LOG.md:1316,2231,3095-3096,3285,3310,3313-3315,4086,4114,4620,4911-4949,5136,5161-5162,5186,5214`.
- `docs/archive/` (9 files) and `docs/archive/todo-until-2026-11-21.md:372,593-596,1488-1500`: historical.

## Unsure

1. **Does the pinned 1.19.2 already execute the new kinds in `kyverno test` and `kyverno apply`?** This decides whether `install-tool.sh` must change in the same change as the policies. The repo only shows 1.19.2 naming the new kinds in a warning (`data/spike-cosign-v3-2026-12-05.md:640`) and says they were not measured (`:76`).
2. **Report shape and flags for the new image kind.** `verify-catalogue.sh:109-135` needs `--registry`, `-p`, `--output-format json`, a JSON document with `results[].resources[].name`, and the words `pass`, `fail`, `error`. If any differs, the script and its stub (`verify-catalogue_test.sh:86-102`) move to "must change".
3. **Exit status of `kyverno apply` for the new kinds, and for a file it does not execute.** `chart.yml:48-52` reads the exit status only. If the CLI exits 0 after evaluating nothing, the chart gate passes green. `verify-catalogue.sh` fails closed in that case (`:141-143`, `:195-203`).
4. **Text before the JSON.** `verify-catalogue.sh:118` cuts at the first `{` or `[` in stdout; a new warning line holding either character breaks the parse.
5. **Autogen for the new kind.** Rows `kyverno-test.yaml:49-64` and every chart render depend on controllers being evaluated (`resources.yaml:126-127`). Whether the CLI does that by default was not measured.
6. **How the new image kind reads cosign v2 attestations.** The catalogue stores cosign v2 layouts with a `dev.sigstore.cosign/chain` annotation (`unpack-provenance.sh:120-125`), and register row M5 records that 1.19.2 reads v3 only with `type: SigstoreBundle`. Not measured for the new kind.
7. **"Any one of several roles" and the log address.** `render-verification.sh:165-171` and test cases 2b and 11 hold `count: 1` and one `rekor.url` per keyless entry. Whether the new kind expresses both was not checked.
8. **Fields without a stated counterpart**: `webhookTimeoutSeconds: 30`, `background: false`, the `policies.kyverno.io/*` annotations, the `{registry}/*` glob.
9. **Implicit defaults of the legacy `verifyImages` entry** (digest required, tag mutated to digest). They are not written in the rendered file; this is from my knowledge of Kyverno, not from the repository.
10. **`restrict-registries` does not cover `ephemeralContainers` today**, while `require-image-digest` does (`:35`). Listed as a fact for whoever writes the new expressions.
11. **`require-nonroot` after the built-in.** The three failing fixtures and the two passing ones are the only executable statement of what "restricted" must mean here. The `v1.32` pin and its reasoning (`:14-18`) lose their object.
12. **`kyverno test` manifest**: whether rows without `kind:` and the `cli.kyverno.io/v1alpha1` Test schema still work once rows carry `isValidatingPolicy: true`.
13. **Asset name and archive layout of the 1.20.x release** (`install-tool.sh:132`, `:258`).
14. **`compile-vex.sh:544`**: the claim that Kyverno accepts an OpenVEX document with no statements was made about the legacy path.
15. **`chart/grafana/README.md:76` "passes 3/3"**: I do not know whether the output keeps that count.
16. **"Data" in my assignment**: read as data files (policy file, schema, Renovate config). The `data/` directory is listed by hit lines only.

## Not read

- Read only at grep hits with context, not in full: `scripts/check-provenance.sh` and its test, `scripts/unpack-provenance.sh` and its test, `scripts/reattest.sh`, `scripts/lint-pins.sh` and its test, `scripts/install-tool_test.sh`, `scripts/lint-conventions.sh` and its test, `renovate.json5`, `test/renovate/managers.test.mjs`, `build.yml`, `rescan.yml`, `validate.yml`, `catalogue-policy.yaml` outside `:1-12`, `:36-60`, `:152-217`, `:340-348`, `:419-442`, the schema outside `:20-40`, `:58-118`, `:230-244`, and the `triage/rescan` Go files.
- Everything under `docs/`, `conductor/`, `.specs/`, `tasks/`, `data/`, plus `README.md`, `SECURITY.md`, `triage/LOG.md`: hit lines only.
- `scripts/provenance-real_test.sh`, `scripts/release-policy.sh`, `scripts/testdata/`, `.github/workflows/e2e.yml`, `renovate.yml`, `pr-body.yml`, `image/`: grep only, no hit on the topic.
- No chart was rendered, so the kinds each chart emits were not seen.
- Nothing was executed.

## Count (my part: code, tests, workflows, data files)

**Must change: 9 files.**
- Because of the kind (7): `policies/require-image-digest.yaml`, `policies/require-nonroot.yaml`, `policies/restrict-registries.yaml`, `policies/verify-catalogue-images.yaml`, `policies/tests/kyverno-test.yaml`, `scripts/render-verification.sh`, `scripts/render-verification_test.sh`.
- With the pin moving to 1.20.x (2): `scripts/install-tool.sh`, `scripts/install-tool_test.sh`.

**Nothing fails, but text or a fixture describes the legacy shape and becomes wrong: 5 files.** `scripts/verify-catalogue.sh`, `scripts/verify-catalogue_test.sh`, `policies/tests/resources.yaml`, `catalogue-policy.yaml`, `catalogue-policy.schema.yaml`. The first two move to "must change" if unsure item 2 or 4 turns out against them.

**Mention the topic, need no change: 48 files.**
- Workflows and repository files (7): `.github/workflows/validate.yml`, `chart.yml`, `rescan.yml`, `build.yml`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/rulesets/main_sec.json`, `CODEOWNERS`.
- Renovate (2): `renovate.json5`, `test/renovate/managers.test.mjs`.
- Scripts (21): `lint-pins.sh`, `lint-pins_test.sh`, `lint-conventions.sh`, `lint-conventions_test.sh`, `lint-policy-schema_test.sh`, `lint-register-dates_test.sh`, `check-pr-body_test.sh`, `check-provenance.sh`, `check-provenance_test.sh`, `unpack-provenance.sh`, `unpack-provenance_test.sh`, `compile-vex.sh`, `compile-vex_test.sh`, `lint-rescan-steps.sh`, `lint-rescan-reads_test.sh`, `consumer-smoke.sh`, `consumer-smoke_test.sh`, `render-chart.sh`, `render-chart_test.sh`, `lint-trust-table.sh`, `lint-governance-policy_test.sh`.
- Rescan tool (7): `triage/rescan/cmd/internal/inputs/inputs.go`, `inputs_test.go`, `triage/rescan/cmd/rescan-status/main.go`, `triage/rescan/status.go`, `page.go`, `page_test.go`, `page.html.tmpl`.
- Charts (5): `chart/valkey/config/values-hardened.yaml`, `chart/grafana/config/values-hardened.yaml`, `chart/grafana/README.md`, `chart/valkey/README.md`, `chart/hardened-app/README.md`.
- `data/` (6): `cosign-bundle-coexistence-2026-11-11.md`, `image-onboarding-practices-2026-10-15.md`, `slsa-provenance-spike-2026-11-11.md`, `spike-cosign-v3-2026-12-05.md`, `supply-chain-lab-readme.md`, `docker_internal_build.md`.

Conditions on the 48:
- The three workflow steps and `CODEOWNERS` need no change only while the four file names and the `policies/tests/` directory stay.
- `chart.yml` depends on unsure item 3.
- The two `unpack-provenance` files depend on unsure item 6.

**Not counted:** 4 false-positive files (section 9), and the documentation outside my part.