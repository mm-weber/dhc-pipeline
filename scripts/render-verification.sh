#!/usr/bin/env bash
# render-verification.sh [--check] [root]: render the verification artifacts
# from catalogue-policy.yaml's `verification` section (Req 7.8), the single
# committed home of the issuer, role identities, registry namespace and
# required predicate types (Req 7.7) and of the transparency log's address,
# written as every attestor's log address (Req 7.13).
#
# Renders:
#   - policies/verify-catalogue-images.yaml   (Kyverno image policy, Req 2.23;
#     with `release.provenance: required` it also demands the provenance
#     attestation with the declared expectations on its predicate, Req 2.28)
#   - policies/restrict-registries.yaml       (Kyverno registry gate, Req 4.2;
#     its allowed-image prefix test is on `registry:` and a slash, so a
#     fork's chart gate admits the fork's namespace; task 14.1)
#   - the fenced consumer snippet between
#       <!-- render-verification:begin --> / <!-- render-verification:end -->
#     in README.md and docs/user-manual.md   (Req 2.25); with
#     `release.provenance` report or required it holds the provenance step
#     over the declared expectations, otherwise one line saying that
#     releases attest none (Req 2.30)
#
# --check re-renders and fails naming each committed artifact that differs
# (Req 7.9): validate.yml runs this on every PR, so a hand edit to a rendered
# artifact goes red instead of silently forking the declared values.
#
# Rendering and splicing happen in python3 (PyYAML, the dependency
# lint-accepted-risk.sh already leans on; installed by validate.yml's yamllint
# step). Deliberately no awk and no command substitution on the rendered text:
# the snippet carries shell line continuations, gawk strips a backslash before
# a newline in a -v assignment while mawk keeps it, and command substitution
# eats trailing newlines. Text handling stays in one implementation that does
# no escape processing at all (PR #106, run 33110992171).
set -euo pipefail

MODE=render
if [ "${1:-}" = "--check" ]; then MODE=check; shift; fi
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"
POLICY_FILE="$ROOT/catalogue-policy.yaml"
[ -f "$POLICY_FILE" ] || { echo "render-verification: no catalogue-policy.yaml under $ROOT" >&2; exit 1; }

python3 - "$MODE" "$ROOT" "$POLICY_FILE" <<'PY'
import json, os, re, sys, yaml

mode, root, policy_path = sys.argv[1], sys.argv[2], sys.argv[3]

BEGIN = "<!-- render-verification:begin -->"
END = "<!-- render-verification:end -->"
KYVERNO_REL = "policies/verify-catalogue-images.yaml"
REGISTRY_REL = "policies/restrict-registries.yaml"
DOC_RELS = ["README.md", "docs/user-manual.md"]

whole = yaml.safe_load(open(policy_path))
pol = whole["verification"]
# task 13.4 (Req 9.11, 9.13): the consumer scan steps are rendered from the
# declared list and the declared aperture, so the recipe whose commands the
# smoke test runs unchanged and the list it asserts against cannot drift.
consumers = (whole.get("consumers") or {}).get("list") or []
if not consumers or sum(1 for c in consumers if c.get("authoritative")) != 1:
    print("::error::render-verification: catalogue-policy.yaml consumers.list needs exactly one authoritative consumer (Req 9.11)", file=sys.stderr)
    sys.exit(2)
aperture = ",".join((whole.get("triage") or {}).get("aperture") or [])
if not aperture:
    print("::error::render-verification: catalogue-policy.yaml triage.aperture is missing (Req 6.49)", file=sys.stderr)
    sys.exit(2)
registry, issuer, rekor = pol["registry"], pol["issuer"], pol.get("rekor")
# Req 7.13: no default. No key, a key without a value and an empty string are
# the same hole: the log's address is declared or the run ends here, before
# any artifact is written and before --check gives a verdict.
if not rekor:
    print("::error::render-verification: catalogue-policy.yaml verification.rekor is missing or empty, and this script keeps no default of its own (Req 7.13)", file=sys.stderr)
    sys.exit(2)
roles, required = pol["roles"], pol["required"]

# Req 2.28, ADR 0005 decision 5 as amended 2026-11-13: only the required mode
# puts provenance into the admission policy, and then from the declared
# expectations alone, never derived from the releaser's identity. The order is
# the order of the rendered comparisons; each field is a path inside the
# predicate. The consumer snippet's provenance step compares the same five
# under report and required (Req 2.25, ADR 0005 decision 2); a mode that is
# neither, or no key at all, reads as off. A declaration that cannot serve
# ends the run here, before any artifact is written, so no half-rendered tree
# can be committed.
SLSA_V1 = "https://slsa.dev/provenance/v1"
EXPECTATIONS = [
    ("builder_identity", "runDetails.builder.id"),
    ("build_type", "buildDefinition.buildType"),
    ("source_repository", "buildDefinition.externalParameters.workflow.repository"),
    ("workflow_path", "buildDefinition.externalParameters.workflow.path"),
    ("ref", "buildDefinition.externalParameters.workflow.ref"),
]
provenance = None
prov_mode = (whole.get("release") or {}).get("provenance")
if prov_mode in ("report", "required"):
    def refuse(key, why):
        print(f"::error::render-verification: catalogue-policy.yaml {key} {why} (Req 2.25, 2.28)", file=sys.stderr)
        sys.exit(2)
    provenance = pol.get("provenance")
    if not isinstance(provenance, dict):
        refuse("verification.provenance", f"is missing, and release.provenance is {prov_mode}")
    if provenance.get("predicate_type") != SLSA_V1:
        refuse("verification.provenance.predicate_type", f"must be {SLSA_V1}")
    expectations = provenance.get("expectations")
    for name, _ in EXPECTATIONS:
        value = expectations.get(name) if isinstance(expectations, dict) else None
        if not isinstance(value, str) or not value:
            refuse(f"verification.provenance.expectations.{name}", "must be a non-empty string")
        # Task 25.2 (open question 1 answered A, refuse by name): YAML readers
        # take U+0085, U+2028 and U+2029 for a line break, so written raw any
        # of them breaks the rendered policy and Kyverno drops the whole policy
        # (measured 2026-12-17, data/provenance-value-escapes-2026-12-17.md).
        # Named by code point: the character itself would cut the error line
        # in two.
        for char in "\u0085\u2028\u2029":
            if char in value:
                refuse(f"verification.provenance.expectations.{name}", f"holds U+{ord(char):04X}, which YAML readers take for a line break, and Kyverno then drops the whole policy")

# cosign --type aliases to the predicateType URLs Kyverno matches on.
PREDICATE = {
    "spdxjson": "https://spdx.dev/Document",
    "cyclonedx": "https://cyclonedx.org/bom",
    "openvex": "https://openvex.dev/ns",
    "vuln": "https://cosign.sigstore.dev/attestation/vuln/v1",
}

sig_role = required["signature"]
att = required["attestations"]

# In Kyverno's current kind, a policies.kyverno.io/v1 ImageValidatingPolicy,
# since phase 5 of track kyverno-policy-kinds_20261209 (task 22.6, FR-8;
# ADR 0006): Kyverno 1.20 refuses a kyverno.io/v1 ClusterPolicy at load. The
# shape is the one phase 1 measured, offline with keys (task 1.6) and keyless
# on the catalogue's own digests in spike run 49596694605 (task 1.7). A role
# the policy names is one named attestor; its name is the role's with the
# hyphen taken out, since CEL reads `attestors.re-attester` as a subtraction
# (task 1.7). The old fields map as `webhookTimeoutSeconds` to
# `webhookConfiguration.timeoutSeconds`, `background` to
# `evaluation.background.enabled`, the `imageReferences` glob to
# `matchImageReferences[].glob` and each entry's `rekor.url` to its
# attestor's `cosign.ctlog.url` (Req 7.13), with no `insecureIgnoreTlog` or
# `insecureIgnoreSCT`, as task 1.7 ran it. The demand reads the three
# container lists in one, as restrict-registries reads them.
def attestor(role):
    return role.replace("-", "")

# The attestations demanded of every image (Req 2.23), each named by its
# cosign alias (task 1.7) and demanded by one validation over the attestors
# of its declared roles: one call over that list with `> 0` is one verified
# attestation from any of them (ADR 0006).
LABEL = {"spdxjson": "SPDX SBOM", "openvex": "OpenVEX", "cyclonedx": "CycloneDX SBOM", "vuln": "vulnerability report"}
demanded = [alias for alias in LABEL if alias in att]
named = list(dict.fromkeys([sig_role] + [r for alias in demanded for r in att[alias]]))
attestors_text = "".join(
    f"    - name: {attestor(r)}\n"
    f"      cosign:\n"
    f"        keyless:\n"
    f"          identities:\n"
    f"            - subject: {roles[r]['identity']}\n"
    f"              issuer: {issuer}\n"
    f"        ctlog:\n"
    f"          url: {rekor}\n"
    for r in named
)
attest = [(alias, PREDICATE[alias]) for alias in demanded]
if prov_mode == "required":
    attest.append(("provenance", SLSA_V1))
attestations_text = ("  attestations:\n" if attest else "") + "".join(
    f"    - name: {name}\n      intoto:\n        type: {ptype}\n" for name, ptype in attest
)
demands_text = "".join(
    f"    - expression: >-\n"
    f"        variables.refs.all(image, verifyAttestationSignatures(image, attestations.{alias}, "
    f"[{', '.join('attestors.' + attestor(r) for r in att[alias])}]) > 0)\n"
    f"      message: >-\n"
    f"        no {LABEL[alias]} attestation from {' or '.join('the ' + r for r in att[alias])} (Req 2.23)\n"
    for alias in demanded
)
if prov_mode == "required":
    # The releaser alone attests provenance (ADR 0005); the five declared
    # values are compared on its payload's predicate, in the shape phase 1
    # ran in Actions on the pair of run 49596694605 (task 1.7). Values are
    # written as JSON string literals, whose escapes CEL's string literals
    # share, inside a block scalar, which YAML leaves as written.
    payload = "extractPayload(image, attestations.provenance).predicate"
    demands_text += (
        "    - expression: >-\n"
        "        variables.refs.all(image,\n"
        f"          verifyAttestationSignatures(image, attestations.provenance, [attestors.{attestor(sig_role)}]) > 0 &&\n"
        + " &&\n".join(
            f"          {payload}.{field} == {json.dumps(provenance['expectations'][name], ensure_ascii=False)}"
            for name, field in EXPECTATIONS
        )
        + ")\n"
        "      message: >-\n"
        "        no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)\n"
    )

kyverno_text = f"""# Rendered by scripts/render-verification.sh from catalogue-policy.yaml's
# verification section (Req 7.8); do not edit: edit the policy file and
# re-render. validate.yml fails on any drift (Req 7.9).
apiVersion: policies.kyverno.io/v1
kind: ImageValidatingPolicy
metadata:
  name: verify-catalogue-images
  annotations:
    policies.kyverno.io/title: Verify Catalogue Images
    policies.kyverno.io/category: dhc-supply-chain
    policies.kyverno.io/description: >-
      Admits an image from {registry} solely on a cosign keyless
      signature from the declared releaser identity, with the required
      attestations present from their declared roles (Req 2.23).
spec:
  validationActions: [Deny]
  webhookConfiguration:
    timeoutSeconds: 30
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  matchImageReferences:
    - glob: "{registry}/*"
  attestors:
{attestors_text}{attestations_text}  variables:
    - name: refs
      expression: >-
        images.containers + images.?initContainers.orValue([]) + images.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.refs.all(image, verifyImageSignatures(image, [attestors.{attestor(sig_role)}]) > 0)
      message: >-
        the image carries no signature from the releaser (Req 2.23)
{demands_text}"""

rel = roles[sig_role]["identity"]
vex_roles = att.get("openvex", [])
# One step per declared type (Req 2.25, 7.8), in this order whatever the
# file's, so that the OpenVEX step stands directly above the scan steps that
# read the file it writes. Per type: its comment for one role, its label
# before the roles of a step of several, and where its predicate goes:
# printed, or written to the file the scan steps read.
STEP = {
    "spdxjson": ("SBOM", "SBOM", "      "),
    "cyclonedx": ("CycloneDX SBOM", "CycloneDX SBOM", "      "),
    "vuln": ("vulnerability report", "vulnerability report", "      "),
    "openvex": ("VEX, compiled per digest", "VEX", " > openvex.json   "),
}
# A step names the variable of each of its roles: BUILD for the signing role,
# RESCAN for re-attester, any other role its name upper-cased with `-` as `_`
# (bash takes no `-` in a variable's name). Each role a step names gets its
# line once, after BUILD=, in the order of verification.roles.
def variable(role):
    if role == sig_role:
        return "BUILD"
    return "RESCAN" if role == "re-attester" else role.upper().replace("-", "_")
steps, in_steps = [], set()
for kind, (one, label, out) in STEP.items():
    if kind not in att:
        continue
    who = att[kind]
    in_steps.update(who)
    show = f"  | jq -r '.payload | @base64d | fromjson | .predicate'{out}# "
    if len(who) > 1:
        # Braces, deliberately: `a || b | jq` groups as `a || (b | jq)`, so the
        # first role's success would print the raw envelope and write nothing.
        # Measured 2026-09-08 by the consumer smoke test on its first run. Every
        # call but the last is silenced; the last one's error is the step's.
        calls = [f'cosign verify-attestation $ISSUER ${variable(r)} --type {kind} "$REF"' for r in who]
        steps += [f"{{ {calls[0]} 2>/dev/null \\"]
        steps += [f"  || {c} 2>/dev/null \\" for c in calls[1:-1]]
        steps += [f"  || {calls[-1]}; }} \\", show + label + ": " + " or ".join(who)]
    else:
        steps += [f'cosign verify-attestation $ISSUER ${variable(who[0])} --type {kind} "$REF" \\', show + one]
# A named role's variable must serve (slice 1.3e): a name bash takes, not the
# block's own REF or ISSUER, and no other named role's. The signature step
# names the signing role; a role no step names writes no line and is not
# judged. Refused here, before anything is written.
own = {"REF": "the block's image reference", "ISSUER": "the block's issuer"}
holder = {}
for r in roles:
    if r != sig_role and r not in in_steps:
        continue
    v = variable(r)
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", v):
        why = f"role {r} maps to the recipe variable {v}, which is no name bash takes for a variable"
    elif v in own:
        why = f"role {r} maps to the recipe variable {v}, which holds {own[v]}"
    elif v in holder:
        why = f"roles {holder[v]} and {r} both map to the recipe variable {v}"
    else:
        holder[v] = r
        continue
    print(f"::error::render-verification: catalogue-policy.yaml verification.roles: {why}; rename the role (Req 2.25, 7.8)", file=sys.stderr)
    sys.exit(2)
snip = [
    "```sh",
    "# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit",
    "set -euo pipefail",
    "# Save this block as a file and run it with bash: the line above stops the run at the first failed check.",
    "# Pasted into a terminal instead, a failed check would end that shell session.",
    f"REF={registry}/IMAGE:TAG        # any catalogue tag, e.g. grafana:13.1.3-alpine3.23",
    f"ISSUER='--certificate-oidc-issuer {issuer}'",
    f"BUILD='--certificate-identity {rel}'",
]
snip += [f"{variable(r)}='--certificate-identity {roles[r]['identity']}'" for r in roles if r in in_steps and r != sig_role]
snip += [
    "",
    'cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main',
]
snip += steps
# One scan step per declared consumer, the authoritative one first (Req 9.11).
# The scanners suppress a not_affected or fixed statement and show it as such;
# an affected statement (an accepted risk) suppresses nothing, by design.
scan_step = {
    "trivy": 'trivy image{vex} --show-suppressed --severity {ap} "$REF"',
    "grype": 'grype "$REF"{vex}',
}
ordered = [c for c in consumers if c.get("authoritative")] + [c for c in consumers if not c.get("authoritative")]
for c in ordered:
    name = str(c.get("name"))
    if name not in scan_step:
        print(f"::error::render-verification: no recipe step for consumer {name}; add one beside its adapter (Req 9.11)", file=sys.stderr)
        sys.exit(2)
    cmd = scan_step[name].format(ap=aperture, vex=" --vex openvex.json" if vex_roles else "")
    tag = "# authoritative consumer" if c.get("authoritative") else "# declared consumer, informational"
    snip.append(f"{cmd:<82} {tag}")  # the blank stands however long cmd is: a # inside a word is no comment
snip += [
    "# BuildKit provenance is attached at build time as supplementary detail; no policy verifies it",
    "# (Req 2.25). Inspect it with the buildx CLI plugin:",
    "docker buildx imagetools inspect \"$REF\" --format '{{ json .Provenance }}'",
]
# The provenance step (Req 2.25, 2.30): cosign holds the signer to the releaser,
# jq holds one statement to all five declared values. `-s` with `any` so that
# several statements pass on one that meets the five and no statement at all
# fails; the values are JSON string literals, which jq reads as written. It is
# the LAST thing in the block (finding F11): the recipe opens with set -euo
# pipefail, and a digest released before provenance was attested fails here,
# so anything rendered after this step would not run for such a digest.
if provenance:
    wanted = " and ".join(
        f".predicate.{field} == {json.dumps(provenance['expectations'][name], ensure_ascii=False)}"
        for name, field in EXPECTATIONS
    )
    snip.append("# SLSA provenance (Req 2.25): every digest released while the provenance mode is not off carries it. A digest")
    if prov_mode == "required":
        snip += [
            "# released before that carries none until its definition is released again, and the verification policy above",
            "# admits no image without it.",
        ]
    else:
        snip += [
            "# released before that carries none until its definition is released again; the catalogue status issue names",
            "# the supported digests that lack it.",
        ]
    snip += [
        "# For a digest that carries none, the recipe stops at this step, the last one.",
        'cosign verify-attestation $ISSUER $BUILD --type slsaprovenance1 "$REF" \\',
        "  | jq -r '.payload | @base64d' \\",
        f"  | jq -es 'any(.[]; {wanted})'   # SLSA provenance: signed by the release workflow, and built from this repository, workflow file and ref",
    ]
else:
    snip.append("# Releases attest no SLSA provenance while release.provenance is off (Req 2.30); there is no step to run.")
snip.append("```")
snippet_lines = [line + "\n" for line in snip]

failures = 0
def drift(rel_path):
    global failures
    print(f"::error file={rel_path}::render-verification: {rel_path} differs from its "
          f"rendered form (Req 7.9); edit catalogue-policy.yaml and re-run "
          f"scripts/render-verification.sh")
    failures += 1

def emit(rel_path, text):
    path = os.path.join(root, rel_path)
    if mode == "check":
        current = open(path).read() if os.path.isfile(path) else None
        if current != text:
            drift(rel_path)
    else:
        open(path, "w").write(text)

emit(KYVERNO_REL, kyverno_text)

# The registry gate (Req 4.2): workloads run only images under the declared
# namespace. Rendered so the prefix and the namespace can never disagree.
# In Kyverno's current kind, a policies.kyverno.io/v1 ValidatingPolicy, since
# phase 3 of track kyverno-policy-kinds_20261209 (task 22.4): Kyverno 1.20
# runs only the new kinds and refuses a kyverno.io/v1 ClusterPolicy at load.
# The old glob `{registry}/*` is now a prefix test on `{registry}/`, over the
# three container lists in one, as require-image-digest reads them. The
# third, ephemeralContainers, is new (task 22.4, slice 3.4; FR-6, open
# question 3): the old pattern read containers and initContainers only, so a
# `kubectl debug` container from outside the namespace passed.
# `?list.orValue([])` drops an absent list rather than erroring on it, as the
# old pattern's `=(initContainers)` anchor did. Pods only, and no autogen
# field: Kyverno generates the same check for a Deployment's pod template (and
# the other pod controllers) by default, in 1.19.2 and 1.20.0 alike (task
# 1.2). policies/tests/ keeps proving it.
registry_text = f"""# Rendered by scripts/render-verification.sh from catalogue-policy.yaml's
# verification section (Req 7.8); do not edit: edit the policy file and
# re-render. validate.yml fails on any drift (Req 7.9).
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: restrict-registries
  annotations:
    policies.kyverno.io/title: Restrict Registries
    policies.kyverno.io/category: dhc-supply-chain
    policies.kyverno.io/description: >-
      Workloads run only images from this catalogue's declared registry
      namespace {registry} (Req 4.2). Anything else (upstream defaults,
      docker.io, unqualified references) is rejected at the gate.
spec:
  validationActions: [Deny]
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  variables:
    - name: containers
      expression: >-
        object.spec.containers +
        object.spec.?initContainers.orValue([]) +
        object.spec.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.containers.all(c, c.image.startsWith('{registry}/'))
      message: >-
        Only images from {registry} are allowed (Req 4.2).
"""
emit(REGISTRY_REL, registry_text)

for rel_path in DOC_RELS:
    path = os.path.join(root, rel_path)
    if not os.path.isfile(path):
        print(f"render-verification: missing target {rel_path}", file=sys.stderr)
        sys.exit(1)
    lines = open(path).readlines()
    begins = [i for i, l in enumerate(lines) if BEGIN in l]
    ends = [i for i, l in enumerate(lines) if END in l]
    if not begins or not ends:
        print(f"render-verification: {rel_path} lacks the {BEGIN} / {END} markers", file=sys.stderr)
        sys.exit(1)
    rebuilt = "".join(lines[: begins[0] + 1] + snippet_lines + lines[ends[0] :])
    emit(rel_path, rebuilt)

if failures:
    sys.exit(1)
if mode != "check":
    print(f"render-verification: rendered {KYVERNO_REL}, {REGISTRY_REL} and "
          f"{len(DOC_RELS)} snippet(s) from catalogue-policy.yaml")
PY
