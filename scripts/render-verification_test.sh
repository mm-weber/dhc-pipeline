#!/usr/bin/env bash
# Tests for scripts/render-verification.sh: sandboxed repo, no fixture files.
# Contract under test (Req 7.8, 7.9): the verification section of
# catalogue-policy.yaml is the single source; the script renders
# policies/verify-catalogue-images.yaml and the fenced snippets between
# render-verification markers in README.md and docs/user-manual.md; --check
# re-renders and fails naming any artifact that differs from the committed copy.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RENDER="$HERE/render-verification.sh"
FAILURES=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

BEGIN='<!-- render-verification:begin -->'
END='<!-- render-verification:end -->'

fresh() { # sandbox repo with policy file + marker-bearing docs
  SB=$(mktemp -d)
  mkdir -p "$SB/policies" "$SB/docs"
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
release:
  public: true
  fail_closed: false
  publish_policy: on-change
  platforms: [linux/amd64]
verification:
  registry: ghcr.io/acme/imgs
  issuer: https://issuer.example/oidc
  rekor: https://rekor.sigstore.dev
  roles:
    releaser:
      identity: https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      identity: https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main
      attests: [openvex, vuln]
  required:
    signature: releaser
    attestations:
      spdxjson: [releaser]
      openvex: [releaser, re-attester]
triage:
  aperture: [CRITICAL, HIGH]
consumers:
  list:
    - name: trivy
      authoritative: true
    - name: grype
      authoritative: false
  gating: false
EOF
  printf 'intro\n%s\nstale snippet\n%s\noutro\n' "$BEGIN" "$END" > "$SB/README.md"
  printf 'manual\n%s\nstale snippet\n%s\ntail\n' "$BEGIN" "$END" > "$SB/docs/user-manual.md"
}

snippet() { sed -n "/$1/,/$2/p" "$3"; } # begin-regex end-regex file

# 1 (in the image kind since task 22.6, slice 5.1a; Req 2.23, 7.8; spec FR-8;
#    ADR 0006): render writes the verification policy from the policy file's
#    values, a policies.kyverno.io/v1 ImageValidatingPolicy named
#    verify-catalogue-images. It matches image references on the declared
#    registry alone, and it demands of every image the pod names, in its three
#    container lists, a signature from one attestor alone: keyless, under the
#    declared issuer and the releaser's identity. The demand is read in the
#    form task 1.6 measured, `<images>.all(i, verifyImageSignatures(i,
#    [attestors.<one>]) > 0)`. Its attestations name the SPDX SBOM (since
#    slice 5.1b) and the OpenVEX document (since slice 5.1c) by their
#    predicate types, and its attestors declare the re-attester's identity
#    once, keyless under the declared issuer (slice 5.1c); case 2 holds who
#    must sign which. The structure is read from the parsed YAML, the
#    hardcode as text, as case 1b does for the registry policy.
ivp_parsed() { # question rendered-policy: exit 0 when the parsed structure answers yes
  python3 - "$@" <<'PY'
import re, sys, yaml
question, rendered = sys.argv[1:3]
ns = "ghcr.io/acme/imgs"
issuer = "https://issuer.example/oidc"
releaser = "https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main"
reattester = "https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main"
SPDX = "https://spdx.dev/Document"
OPENVEX = "https://openvex.dev/ns"
CYCLONEDX = "https://cyclonedx.org/bom"
VULN = "https://cosign.sigstore.dev/attestation/vuln/v1"
log = "https://rekor.example.org" # the log case 11's sandbox declares in place of the public one
NAME = r"[A-Za-z_]\w*" # a CEL identifier: an attestor or attestation name with a hyphen is not one (task 1.7)
def no(why):
    print(why); sys.exit(1)
def flat(text): # an expression with its whitespace taken out
    return "".join(str(text).split())
try:
    doc = yaml.safe_load(open(rendered))
    spec, meta = doc["spec"], doc.get("metadata") or {}
except Exception as e:
    no(f"not a policy with a spec: {e}")
kind = f"{doc.get('apiVersion')} {doc.get('kind')}"
if question == "kind":
    if kind != "policies.kyverno.io/v1 ImageValidatingPolicy":
        no(f"a {kind}, not a policies.kyverno.io/v1 ImageValidatingPolicy")
    sys.exit(0)
if question == "name":
    if meta.get("name") != "verify-catalogue-images":
        no(f"metadata.name {meta.get('name')!r}")
    sys.exit(0)
if question == "match":
    got = spec.get("matchImageReferences")
    if got != [{"glob": f"{ns}/*"}]:
        no(f"a {kind} with spec.matchImageReferences {got!r}: wanted the one glob {ns}/*")
    sys.exit(0)
if question == "log": # case 11 (slice 5.1d): every attestor's cosign.ctlog is the declared log's url alone, the shape task 1.7 ran in Actions
    attestors = spec.get("attestors")
    if not isinstance(attestors, list) or not attestors:
        no(f"a {kind} with spec.attestors {attestors!r}: wanted at least one attestor")
    whys = []
    for a in attestors:
        cosign = a.get("cosign") if isinstance(a, dict) else None
        ctlog = cosign.get("ctlog") if isinstance(cosign, dict) else None
        if ctlog != {"url": log}:
            whys.append(f"attestor {a.get('name') if isinstance(a, dict) else a!r} has cosign.ctlog {ctlog!r}: "
                        f"wanted {{'url': '{log}'}} alone, no insecureIgnoreTlog, no insecureIgnoreSCT")
    if whys:
        no("; ".join(whys))
    sys.exit(0)
vals = spec.get("validations")
def not_role(name, identity): # why attestor `name` is not that identity alone, keyless under the declared issuer; None when it is
    named = [a for a in (spec.get("attestors") or []) if isinstance(a, dict) and a.get("name") == name]
    if len(named) != 1:
        return f"attestor {name!r} is declared {len(named)} time(s), spec.attestors {spec.get('attestors')!r}"
    cosign, want = named[0].get("cosign"), [{"subject": identity, "issuer": issuer}]
    if (not isinstance(cosign, dict) or any(k in cosign for k in ("key", "certificate"))
            or not isinstance(cosign.get("keyless"), dict) or cosign["keyless"].get("identities") != want):
        return f"attestor {name!r} is {named[0]!r}: wanted cosign.keyless.identities {want!r}, no key and no certificate"
    return None
def not_releaser(name):
    return not_role(name, releaser)
def unread(over): # the images a demand is made over, and which of the three container lists they do not read
    ref = re.fullmatch(rf"variables\.({NAME})", over)
    if ref:
        defs = [flat(v.get("expression")) for v in (spec.get("variables") or []) if isinstance(v, dict) and v.get("name") == ref[1]]
        if len(defs) != 1:
            no(f"variable {ref[1]!r} is declared {len(defs)} time(s), spec.variables {spec.get('variables')!r}")
        over = defs[0]
    return over, [w for w in ("images.containers", "initContainers", "ephemeralContainers") if w not in over]
if question in ("signature", "reach"):
    calls = [v for v in (vals or []) if isinstance(v, dict) and "verifyImageSignatures" in str(v.get("expression"))]
    if len(calls) != 1:
        no(f"a {kind} with {len(calls)} validation(s) calling verifyImageSignatures, spec.validations {vals!r}: wanted one")
    form = re.fullmatch(rf"(?P<over>.+?)\.all\((?P<v>{NAME}),verifyImageSignatures\((?P=v),\[attestors\.(?P<a>{NAME})\]\)>0\)",
                        flat(calls[0].get("expression")))
    if not form:
        no(f"the signature's validation is {calls[0].get('expression')!r}: wanted <images>.all(i, verifyImageSignatures(i, [attestors.<one>]) > 0)")
    if question == "signature":
        why = not_releaser(form["a"])
        if why:
            no(why)
        sys.exit(0)
    over, missing = unread(form["over"])
    if missing:
        no(f"the signature is demanded over {over!r}, which does not read {' and '.join(missing)}")
    sys.exit(0)
# the attestations (slices 5.1b, 5.1c): each declared in spec.attestations by
# its predicate type, each demanded by one validation in the form tasks 1.6
# and 1.7 measured, `<images>.all(i, verifyAttestationSignatures(i,
# attestations.<type>, [attestors.<role>, ...]) > 0)`: one attestation
# verified from any one attestor of the call suffices
atts = spec.get("attestations")
DEMANDS = { # question: predicate type, its label, the form wanted, the identities of the roles its call lists
    "sbom": (SPDX, "SBOM", "attestations.<spdx>, [attestors.<one>]", [releaser]),
    "vex": (OPENVEX, "OpenVEX", "attestations.<openvex>, [attestors.<releaser>, attestors.<re-attester>]", [releaser, reattester]),
    # declared by case 13's sandbox alone (slice 5.1c2)
    "cdx": (CYCLONEDX, "CycloneDX SBOM", "attestations.<cyclonedx>, [attestors.<releaser>]", [releaser]),
    "vuln": (VULN, "vulnerability report", "attestations.<vuln>, [attestors.<releaser>, attestors.<re-attester>]", [releaser, reattester]),
}
def declared(t): # the entries of spec.attestations of predicate type t
    return [a for a in (atts or []) if isinstance(a, dict) and isinstance(a.get("intoto"), dict) and a["intoto"].get("type") == t]
def demand(which): # the one validation demanding that attestation: its flat expression and its form
    t, label, want, _ = DEMANDS[which]
    names = [a["name"] for a in declared(t) if isinstance(a.get("name"), str)]
    demands = [v for v in (vals or []) if isinstance(v, dict)
               and any(re.search(rf"attestations\.{re.escape(n)}(?!\w)", flat(v.get("expression"))) for n in names)]
    if len(demands) != 1:
        no(f"a {kind} with {len(demands)} validation(s) verifying an attestation of type {t}, spec.attestations {atts!r}: wanted one")
    expr = flat(demands[0].get("expression"))
    form = re.fullmatch(rf"(?P<over>.+?)\.all\((?P<v>{NAME}),verifyAttestationSignatures\((?P=v),attestations\.(?P<t>{NAME}),"
                        rf"\[(?P<list>attestors\.{NAME}(?:,attestors\.{NAME})*)\]\)>0\)", expr)
    if not form or form["t"] not in names:
        no(f"the {label}'s validation is {demands[0].get('expression')!r}: wanted <images>.all(i, verifyAttestationSignatures(i, {want}) > 0)")
    return expr, form
def the_reattester(): # the name of the one attestor that carries the re-attester's identity
    carrying = [a for a in (spec.get("attestors") or []) if isinstance(a, dict) and reattester in repr(a)]
    if len(carrying) != 1:
        no(f"a {kind} with {len(carrying)} attestor(s) carrying the re-attester's identity {reattester}, spec.attestors {spec.get('attestors')!r}: wanted one")
    return carrying[0].get("name")
if question.endswith("-type") and question[:-len("-type")] in DEMANDS:
    t = DEMANDS[question[:-len("-type")]][0]
    got = declared(t)
    if len(got) != 1 or got[0] != {"name": got[0].get("name"), "intoto": {"type": t}}:
        no(f"a {kind} with spec.attestations {atts!r}: wanted one entry of intoto.type {t}, holding its name and that type alone")
    sys.exit(0)
if question in DEMANDS:
    expr, form = demand(question)
    over, missing = unread(form["over"])
    if missing:
        no(f"the {DEMANDS[question][1]} is demanded over {over!r}, which does not read {' and '.join(missing)}")
    sys.exit(0)
if question.endswith("-roles") and question[:-len("-roles")] in DEMANDS:
    which = question[:-len("-roles")]
    label, wanted = DEMANDS[which][1], DEMANDS[which][3]
    expr, form = demand(which)
    listed = [x.split(".", 1)[1] for x in form["list"].split(",")]
    matched = [[n for n in listed if not_role(n, who) is None] for who in wanted]
    if len(listed) != len(wanted) or [len(m) for m in matched] != [1] * len(wanted):
        no(f"the {label}'s call lists {listed}: wanted {len(wanted)} attestor(s), one per declared role ({', '.join(wanted)}), each keyless under the declared issuer")
    sys.exit(0)
if question == "each-once": # every type of DEMANDS declared: one entry and one validation per type, beside the signature's
    want_types = sorted(d[0] for d in DEMANDS.values())
    got_types = sorted(str(a["intoto"].get("type")) if isinstance(a, dict) and isinstance(a.get("intoto"), dict) else repr(a) for a in (atts or []))
    if got_types != want_types or len(vals or []) != len(want_types) + 1:
        no(f"a {kind} with attestations of types {got_types} and {len(vals or [])} validation(s): "
           f"wanted one entry of each of {want_types} and {len(want_types) + 1} validations, the signature's and one per type")
    sys.exit(0)
if question == "no-attestations": # an empty attestations map declared
    if "attestations" in spec and atts != []:
        no(f"a {kind} with spec.attestations {atts!r}: wanted no attestations key or an empty list")
    sys.exit(0)
if question == "no-attestation-demand": # an empty attestations map declared
    naming = [v.get("expression") for v in (vals or []) if isinstance(v, dict)
              and ("verifyAttestationSignatures" in str(v.get("expression")) or "attestations." in flat(v.get("expression")))]
    if naming:
        no(f"validations that demand an attestation: {naming}")
    sys.exit(0)
if question == "sbom-one":
    expr, form = demand("sbom")
    listed = form["list"].split(",")
    if len(listed) != 1:
        no(f"the SBOM's call lists {len(listed)} attestors, {listed}: wanted one")
    sys.exit(0)
if question == "sbom-releaser":
    expr, form = demand("sbom")
    whys = [w for w in (not_releaser(n) for n in dict.fromkeys(re.findall(rf"attestors\.({NAME})", expr))) if w]
    if whys:
        no("; ".join(whys))
    sys.exit(0)
if question == "reattester":
    why = not_role(the_reattester(), reattester)
    if why:
        no(why)
    sys.exit(0)
if question == "vex-both":
    expr, form = demand("vex")
    listed = [x.split(".", 1)[1] for x in form["list"].split(",")]
    either = [[n for n in listed if not_role(n, who) is None] for who in (releaser, reattester)]
    if len(listed) != 2 or [len(e) for e in either] != [1, 1]:
        no(f"the OpenVEX's call lists {listed}: wanted two attestors, the releaser's and the re-attester's, each keyless under the declared issuer")
    sys.exit(0)
if question == "reattester-alone":
    name = the_reattester()
    vex_expr, _ = demand("vex")
    named = rf"attestors\.{re.escape(str(name))}(?!\w)"
    naming = [flat(e.get("expression")) for e in (spec.get("variables") or []) + (vals or [])
              if isinstance(e, dict) and re.search(named, flat(e.get("expression")))]
    if naming != [vex_expr] or len(re.findall(named, vex_expr)) != 1:
        no(f"the re-attester's attestor {name!r} is named in {naming}: wanted in the OpenVEX validation alone, once")
    sys.exit(0)
no(f"unknown question {question}")
PY
}
fresh
out=$("$RENDER" "$SB" 2>&1); rc=$?
POL="$SB/policies/verify-catalogue-images.yaml"
if [ "$rc" -ne 0 ]; then fail "render exits 0" "$out"
elif [ ! -f "$POL" ]; then fail "renders policies/verify-catalogue-images.yaml"
else pass "render exits 0 and writes the policy artifact"; fi
while IFS='|' read -r question name; do
  if why=$(ivp_parsed "$question" "$POL" 2>&1); then pass "verification policy $name"; else fail "verification policy $name" "$why"; fi
done <<'EOF'
kind|is a policies.kyverno.io/v1 ImageValidatingPolicy
name|is named verify-catalogue-images
match|matches image references on ghcr.io/acme/imgs/* alone
signature|demands the signature from one attestor alone, keyless, under the declared issuer and the releaser's identity
reach|demands the signature of every image in containers, initContainers and ephemeralContainers
sbom-type|declares the SPDX SBOM attestation by its predicate type https://spdx.dev/Document
vex-type|declares the OpenVEX attestation by its predicate type https://openvex.dev/ns
reattester|declares the re-attester's identity in one attestor, keyless under the declared issuer
EOF
grep -qF "mm-weber" "$POL" && fail "policy artifact has no out-of-band hardcode" || pass "policy artifact has no out-of-band hardcode"

# 1b (task 14.1, in the new kind since task 22.4; Req 2.2, 7.8, 7.9): the
#    registry gate policy is the second rendered Kyverno artifact, a
#    policies.kyverno.io/v1 ValidatingPolicy. Its one validation is a prefix
#    test on `registry:` and a slash, so a fork's chart gate admits the fork's
#    namespace rather than this instance's; it reads containers and
#    initContainers, the description keeps its wording, and no hardcode
#    survives. The structure is read from the parsed YAML, the header comment
#    and the hardcode as text.
rr_parsed() { # question rendered-policy: exit 0 when the parsed structure answers yes
  python3 - "$@" <<'PY'
import sys, yaml
question, rendered = sys.argv[1:3]
ns = "ghcr.io/acme/imgs"
def no(why):
    print(why); sys.exit(1)
try:
    doc = yaml.safe_load(open(rendered))
    spec, meta = doc["spec"], doc.get("metadata") or {}
except Exception as e:
    no(f"not a policy with a spec: {e}")
kind = f"{doc.get('apiVersion')} {doc.get('kind')}"
vals = spec.get("validations")
cel = [str(e.get("expression")) for e in (spec.get("variables") or []) + (vals or []) if isinstance(e, dict)]
if question == "kind":
    if kind != "policies.kyverno.io/v1 ValidatingPolicy":
        no(f"a {kind}, not a policies.kyverno.io/v1 ValidatingPolicy")
    sys.exit(0)
if question == "name":
    if meta.get("name") != "restrict-registries":
        no(f"metadata.name {meta.get('name')!r}")
    sys.exit(0)
if question == "prefix":
    if not isinstance(vals, list) or len(vals) != 1 or not isinstance(vals[0], dict):
        no(f"a {kind} with spec.validations {vals!r}: wanted one validation")
    if f"image.startsWith('{ns}/')" not in str(vals[0].get("expression")):
        no(f"the validation's expression is {vals[0].get('expression')!r}")
    sys.exit(0)
if question == "lists":
    missing = [w for w in ("object.spec.containers", "initContainers") if not any(w in e for e in cel)]
    if missing:
        no(f"a {kind} whose spec.variables and spec.validations do not read {' and '.join(missing)}")
    sys.exit(0)
if question == "description":
    want = (f"Workloads run only images from this catalogue's declared registry namespace {ns} (Req 4.2). "
            "Anything else (upstream defaults, docker.io, unqualified references) is rejected at the gate.")
    got = (meta.get("annotations") or {}).get("policies.kyverno.io/description")
    if got != want:
        no(f"the description is {got!r}")
    sys.exit(0)
no(f"unknown question {question}")
PY
}
RR="$SB/policies/restrict-registries.yaml"
if [ ! -f "$RR" ]; then fail "renders policies/restrict-registries.yaml"
else
  pass "renders policies/restrict-registries.yaml"
  while IFS='|' read -r question name; do
    if why=$(rr_parsed "$question" "$RR" 2>&1); then pass "registry policy $name"; else fail "registry policy $name" "$why"; fi
  done <<'EOF'
kind|is a policies.kyverno.io/v1 ValidatingPolicy
name|is named restrict-registries
prefix|has one validation, a prefix test on ghcr.io/acme/imgs/
lists|reads containers and initContainers
description|description names ghcr.io/acme/imgs in its standing wording
EOF
  grep -qF "mm-weber" "$RR" && fail "registry policy has no out-of-band hardcode" || pass "registry policy has no out-of-band hardcode"
  grep -q "render-verification" "$RR" && pass "registry policy says it is rendered" || fail "registry policy says it is rendered"
fi

# 2 (in the image kind since task 22.6, slices 5.1b and 5.1c; Req 2.23; spec
#    FR-8): role separation in the verification policy. The SPDX SBOM is
#    demanded of every image by one validation, and every attestor that
#    validation names is the releaser's keyless identity under the declared
#    issuer: the re-attester's attestor is named nowhere in it. The OpenVEX
#    document is demanded of every image by one validation; with this
#    declaration the re-attester's attestor is named in that validation
#    alone, once, and in no other validation or variable.
# 2b: "either role" is any one of them. In the old kind a single role was a
#    set without `count` and several roles a set with `count: 1`
#    (RequiredCount is the number of entries, measured 2026-09-03: a
#    single-role-signed OpenVEX document failed "requiredCount: 2"). In the
#    image kind each is one call listing its roles' attestors, and `> 0` asks
#    for one verified attestation from any one of them (ADR 0006): the SBOM's
#    call lists one attestor, the OpenVEX's call two, the releaser's and the
#    re-attester's.
while IFS='|' read -r question name; do
  if why=$(ivp_parsed "$question" "$POL" 2>&1); then pass "verification policy $name"; else fail "verification policy $name" "$why"; fi
done <<'EOF'
sbom|demands the SPDX SBOM attestation of every image in containers, initContainers and ephemeralContainers, in one validation
sbom-releaser|demands the SPDX SBOM from the releaser's keyless identity under the declared issuer alone, the re-attester's attestor named nowhere in it
vex|demands the OpenVEX attestation of every image in containers, initContainers and ephemeralContainers, in one validation
reattester-alone|names the re-attester's attestor in the OpenVEX validation alone, once
sbom-one|demands the single-role SPDX SBOM from one attestor in the call
vex-both|demands the two-role OpenVEX from the releaser's or the re-attester's attestor, both in one call, any one sufficing
EOF

# 3: snippets rendered between markers in both docs, from policy values
for doc in "$SB/README.md" "$SB/docs/user-manual.md"; do
  body=$(snippet "render-verification:begin" "render-verification:end" "$doc")
  grep -qF "stale snippet" <<<"$body" && fail "$(basename "$doc") snippet replaced" || pass "$(basename "$doc") snippet replaced"
  for want in \
    "--certificate-oidc-issuer https://issuer.example/oidc" \
    "--certificate-identity https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main" \
    "ghcr.io/acme/imgs" \
    "--type spdxjson" \
    "--type openvex"; do
    grep -qF -- "$want" <<<"$body" && pass "$(basename "$doc") snippet carries $want" || fail "$(basename "$doc") snippet carries $want"
  done
  # 3a (task 13.4, Req 9.11, 9.13): one scan step per declared consumer, the
  # authoritative one first and marked, the aperture from the policy, the
  # extracted document written to a file both steps read; no vexctl merge
  # (ADR 0003 retired it). This is the recipe the daily smoke test runs:
  # the commands unchanged, one step per shell, REF set to one supported digest.
  for want in \
    "> openvex.json" \
    'trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH "$REF"   # authoritative consumer' \
    'grype "$REF" --vex openvex.json                                                    # declared consumer, informational'; do
    grep -qF -- "$want" <<<"$body" && pass "$(basename "$doc") snippet carries $want" || fail "$(basename "$doc") snippet carries $want" "$body"
  done
  grep -q 'vexctl' <<<"$body" && fail "$(basename "$doc") snippet has no vexctl merge step" || pass "$(basename "$doc") snippet has no vexctl merge step"
  authline=$(grep -n 'authoritative consumer' <<<"$body" | cut -d: -f1); otherline=$(grep -n 'declared consumer, informational' <<<"$body" | cut -d: -f1)
  [ -n "$authline" ] && [ -n "$otherline" ] && [ "$authline" -lt "$otherline" ] && pass "$(basename "$doc") authoritative consumer step comes first" || fail "$(basename "$doc") step order"
  grep -qF "intro" "$doc" >/dev/null 2>&1 || true
done
grep -qF "intro" "$SB/README.md" && pass "text outside markers untouched" || fail "text outside markers untouched"

# 3b: every rendered file ends with a newline. yamllint's
# new-line-at-end-of-file rule is an error in this repo, so an artifact
# without one fails the validate gate (measured on PR #106, run 33110774290).
for f in "$POL" "$SB/policies/restrict-registries.yaml" "$SB/README.md" "$SB/docs/user-manual.md"; do
  if [ -n "$(tail -c 1 "$f")" ]; then
    fail "$(basename "$f") ends with a newline"
  else
    pass "$(basename "$f") ends with a newline"
  fi
done

# 3c (finding F11, Req 7.8): the recipe opens with 'set -euo pipefail', the
# line directly after the 'rendered by' comment and so before REF=. Without it
# 'cosign verify-attestation ... | jq ...' takes jq's exit status, and a failed
# SBOM or OpenVEX check exits 0 for a consumer who runs the recipe as published.
for doc in "$SB/README.md" "$SB/docs/user-manual.md"; do
  body=$(snippet "render-verification:begin" "render-verification:end" "$doc")
  opener=$(awk '/^# rendered by scripts\/render-verification\.sh .*; do not edit$/{getline; print; exit}' <<<"$body")
  if [ "$opener" = "set -euo pipefail" ]; then
    pass "$(basename "$doc") recipe opens with set -euo pipefail"
  else
    fail "$(basename "$doc") recipe opens with set -euo pipefail" "line after the 'rendered by' comment: $opener"
  fi
done

# 3d (finding F11, review of the opening line): the recipe says how to run it.
# Directly after 'set -euo pipefail' stands a comment, an unbroken run of '#'
# lines, telling the reader to save the block as a file and run it with bash,
# and that pasted into a terminal a failed check would end that shell session
# (the opening line stays in force there; and sh on Debian or Ubuntu, dash,
# refuses '-o pipefail'). The first line after that comment is REF=.
for doc in "$SB/README.md" "$SB/docs/user-manual.md"; do
  body=$(snippet "render-verification:begin" "render-verification:end" "$doc")
  after=$(awk 'f{print} /^set -euo pipefail$/{f=1}' <<<"$body")
  first=$(head -n 1 <<<"$after")
  howto=$(awk '!/^#/{exit} {print}' <<<"$after")
  next=$(awk '!/^#/{print; exit}' <<<"$after")
  wrong=()
  case "$first" in
    '# '*) ;;
    *) wrong+=("the line directly after 'set -euo pipefail' is not a comment: $first") ;;
  esac
  grep -qF 'run it with bash' <<<"$howto" || wrong+=("the comment after 'set -euo pipefail' does not say 'run it with bash'")
  grep -qF 'terminal' <<<"$howto" || wrong+=("the comment after 'set -euo pipefail' does not name the terminal")
  case "$next" in
    'REF='*) ;;
    *) wrong+=("the first line after that comment is not the REF= assignment: $next") ;;
  esac
  if [ "${#wrong[@]}" -eq 0 ]; then
    pass "$(basename "$doc") recipe says after set -euo pipefail how to run it: saved as a file, with bash, not pasted into a terminal"
  else
    fail "$(basename "$doc") recipe says after set -euo pipefail how to run it: saved as a file, with bash, not pasted into a terminal" "${wrong[@]}"
  fi
done

# 4: idempotent: a second render changes nothing
cp "$POL" "$POL.first"; cp "$SB/README.md" "$SB/README.md.first"
"$RENDER" "$SB" >/dev/null 2>&1
if diff -q "$POL" "$POL.first" >/dev/null && diff -q "$SB/README.md" "$SB/README.md.first" >/dev/null; then
  pass "render is idempotent"
else
  fail "render is idempotent"
fi
rm -f "$POL.first" "$SB/README.md.first"

# 5: --check on a freshly rendered tree exits 0
out=$("$RENDER" --check "$SB" 2>&1); rc=$?
[ "$rc" -eq 0 ] && pass "--check clean tree exits 0" || fail "--check clean tree exits 0" "$out"

# 6: --check names a tampered policy artifact and fails (Req 7.9)
echo "# drift" >> "$POL"
out=$("$RENDER" --check "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "policies/verify-catalogue-images.yaml" <<<"$out"; then
  pass "--check fails naming the drifted policy artifact"
else
  fail "--check fails naming the drifted policy artifact" "exit=$rc" "$out"
fi
"$RENDER" "$SB" >/dev/null 2>&1 # restore

# 6b: and a tampered registry policy, by its own name (Req 7.9)
#    edited on "<registry>/", which the old glob and the new prefix test share
cp "$RR" "$RR.rendered"
sed -i 's#ghcr.io/acme/imgs/#docker.io/#' "$RR"
cmp -s "$RR" "$RR.rendered" && edited=no || edited=yes
rm -f "$RR.rendered"
out=$("$RENDER" --check "$SB" 2>&1); rc=$?
if [ "$edited" = no ]; then
  fail "--check fails naming the drifted registry policy" "the hand edit changed nothing in policies/restrict-registries.yaml"
elif [ "$rc" -eq 1 ] && grep -qF "policies/restrict-registries.yaml" <<<"$out"; then
  pass "--check fails naming the drifted registry policy"
else
  fail "--check fails naming the drifted registry policy" "exit=$rc" "$out"
fi
"$RENDER" "$SB" >/dev/null 2>&1 # restore

# 7: --check names a tampered snippet and fails
sed -i 's/--type openvex/--type tampered/' "$SB/README.md"
out=$("$RENDER" --check "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "README.md" <<<"$out"; then
  pass "--check fails naming the drifted README snippet"
else
  fail "--check fails naming the drifted README snippet" "exit=$rc" "$out"
fi

# 7b: rendering must not depend on the local awk's escape handling. GitHub's
# runners ship gawk, which strips a backslash before a newline in a -v
# assignment, while this devcontainer ships mawk, which keeps it: the shell
# line continuations in the snippet therefore rendered clean locally and
# drifted in CI (PR #106, run 33110992171). A stub awk mimicking gawk
# reproduces that here.
fresh
STUB=$(mktemp -d)
cat > "$STUB/awk" <<'STUBEOF'
#!/usr/bin/env python3
import os, sys
argv, out, i = sys.argv[1:], [], 0
while i < len(argv):
    if argv[i] == "-v" and i + 1 < len(argv):
        out += ["-v", argv[i + 1].replace("\\\n", "\n")]  # gawk eats it
        i += 2
    else:
        out.append(argv[i]); i += 1
os.execv("/usr/bin/mawk", ["/usr/bin/mawk"] + out)
STUBEOF
chmod +x "$STUB/awk"
PATH="$STUB:$PATH" "$RENDER" "$SB" >/dev/null 2>&1
body=$(snippet "render-verification:begin" "render-verification:end" "$SB/README.md")
if grep -qF '"$REF" \' <<<"$body"; then
  pass "rendering survives a gawk-style awk (line continuations preserved)"
else
  fail "rendering survives a gawk-style awk (line continuations preserved)" "$body"
fi

# 8: a target without markers fails naming the file and the marker
fresh
printf 'no markers here\n' > "$SB/README.md"
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "README.md" <<<"$out" && grep -qF "render-verification:begin" <<<"$out"; then
  pass "missing markers fail naming file and marker"
else
  fail "missing markers fail naming file and marker" "exit=$rc" "$out"
fi

# 9 (task 18.5, slice 4.2.1; Req 2.28, 2.30, 7.9; ADR 0005 as amended
#    2026-11-13; in the image kind since task 22.6, slice 5.1a): the
#    provenance mode decides what the verification policy holds. Each mode
#    renders, --check passes a tree rendered under its own mode, a
#    declaration that cannot serve is refused, and under off a declaration
#    changes nothing in the policy. With report and off the policy is byte
#    for byte one expected text, PROV_GOLD below (in the image kind since
#    slice 5.1e; until slice 5.1a the old kind's text of before the track):
#    the renderer's header, then the policy phase 1 applied in run
#    49596694605 (task 1.7) with the sandbox's values. With required the
#    policy holds exactly one demand more (case 9a, in the image kind since
#    slice 5.2), and a policy rendered under one mode is drift under another
#    (case 9c, in the image kind since slice 5.3). The declared values below
#    differ from every part of the releaser's identity, so a render that
#    derives them from the identity fails.
PROV_GOLD=$(mktemp)
cat > "$PROV_GOLD" <<'GOLD'
# Rendered by scripts/render-verification.sh from catalogue-policy.yaml's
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
      Admits an image from ghcr.io/acme/imgs solely on a cosign keyless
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
    - glob: "ghcr.io/acme/imgs/*"
  attestors:
    - name: releaser
      cosign:
        keyless:
          identities:
            - subject: https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main
              issuer: https://issuer.example/oidc
        ctlog:
          url: https://rekor.sigstore.dev
    - name: reattester
      cosign:
        keyless:
          identities:
            - subject: https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main
              issuer: https://issuer.example/oidc
        ctlog:
          url: https://rekor.sigstore.dev
  attestations:
    - name: spdxjson
      intoto:
        type: https://spdx.dev/Document
    - name: openvex
      intoto:
        type: https://openvex.dev/ns
  variables:
    - name: refs
      expression: >-
        images.containers + images.?initContainers.orValue([]) + images.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.refs.all(image, verifyImageSignatures(image, [attestors.releaser]) > 0)
      message: >-
        the image carries no signature from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.spdxjson, [attestors.releaser]) > 0)
      message: >-
        no SPDX SBOM attestation from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.openvex, [attestors.releaser, attestors.reattester]) > 0)
      message: >-
        no OpenVEX attestation from the releaser or the re-attester (Req 2.23)
GOLD

prov_root() { # mode [fault]: a fresh sandbox in that mode, the declaration whole or faulty
  fresh
  POL="$SB/policies/verify-catalogue-images.yaml"
  sed -i "s/^  publish_policy: on-change\$/&\n  provenance: $1/" "$SB/catalogue-policy.yaml"
  [ "${2:-}" = "absent" ] && return 0
  cat > "$SB/.declaration" <<'EOF'
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      builder_identity: https://github.com/acme/builders/.github/workflows/release.yml@refs/tags/v7
      build_type: https://buildtypes.example/workflow/v9
      source_repository: https://github.com/acme/source
      workflow_path: .github/workflows/release.yml
      ref: refs/heads/stable
EOF
  case "${2:-}" in
    missing:*) sed -i "/^      ${2#missing:}: /d" "$SB/.declaration" ;;
    number) sed -i 's#^      build_type: .*#      build_type: 42#' "$SB/.declaration" ;;
    empty) sed -i 's#^      workflow_path: .*#      workflow_path: ""#' "$SB/.declaration" ;;
    predicate) sed -i 's#^    predicate_type: .*#    predicate_type: https://slsa.dev/provenance/v0.2#' "$SB/.declaration" ;;
  esac
  sed -i "/^      openvex: \[releaser, re-attester\]\$/r $SB/.declaration" "$SB/catalogue-policy.yaml"
  rm -f "$SB/.declaration"
}

# 9a (in the image kind since task 22.6, slice 5.2; Req 2.28; spec FR-9;
#     ADR 0005 decision 5): required renders the expected text with exactly
#     one demand more, in the shape phase 1 applied in run 49596694605 (task
#     1.7, its required rendering over the pair): one attestation more, after
#     the others, of the predicate type https://slsa.dev/provenance/v1 alone;
#     one validation more, after the others, which verifies that attestation
#     of every image in the three container lists from the releaser's
#     attestor alone and compares the five declared values on the payload's
#     predicate, `extractPayload(i, attestations.<t>).predicate.<field> ==
#     "<value>"`, in the declared order and nothing more; outside these two
#     the policy is the expected text. Read from the parsed YAML against
#     PROV_GOLD.
prov_parsed() { # question rendered-policy expected-text: exit 0 when the parsed structure answers yes
  python3 - "$@" <<'PY'
import copy, difflib, json, re, sys, yaml
question, rendered, expected = sys.argv[1:4]
SLSA_V1 = "https://slsa.dev/provenance/v1"
releaser = "https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main"
FIVE = [ # prov_root's declared values, by the predicate field each is compared on (ADR 0005, decision 5)
    ("runDetails.builder.id", "https://github.com/acme/builders/.github/workflows/release.yml@refs/tags/v7"),
    ("buildDefinition.buildType", "https://buildtypes.example/workflow/v9"),
    ("buildDefinition.externalParameters.workflow.repository", "https://github.com/acme/source"),
    ("buildDefinition.externalParameters.workflow.path", ".github/workflows/release.yml"),
    ("buildDefinition.externalParameters.workflow.ref", "refs/heads/stable"),
]
MESSAGE = "no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)"
NAME = r"[A-Za-z_]\w*" # a CEL identifier
def no(why):
    print(why); sys.exit(1)
def flat(text): # an expression with its whitespace taken out
    return "".join(str(text).split())
try:
    doc = yaml.safe_load(open(rendered))
    spec = doc["spec"]
except Exception as e:
    no(f"not a policy with a spec: {e}")
gold = yaml.safe_load(open(expected))
gold_atts, gold_vals = gold["spec"]["attestations"], gold["spec"]["validations"]
atts, vals = spec.get("attestations") or [], spec.get("validations") or []
if question == "rest-unchanged":
    cut = copy.deepcopy(doc)
    cut["spec"]["attestations"], cut["spec"]["validations"] = atts[:len(gold_atts)], vals[:len(gold_vals)]
    if cut != gold:
        no("outside the added attestation and validation the policy differs from the expected text:\n" + "".join(
            difflib.unified_diff(yaml.safe_dump(gold, width=400).splitlines(True), yaml.safe_dump(cut, width=400).splitlines(True), "expected", "rendered")))
    sys.exit(0)
def types(entries):
    return [a["intoto"].get("type") if isinstance(a, dict) and isinstance(a.get("intoto"), dict) else a for a in entries]
def one_more_attestation():
    if len(atts) != len(gold_atts) + 1 or atts[:len(gold_atts)] != gold_atts:
        no(f"attestations of types {types(atts)}: wanted the expected text's {types(gold_atts)} and one more after them")
    return atts[-1]
def one_more_validation():
    if len(vals) != len(gold_vals) + 1 or vals[:len(gold_vals)] != gold_vals:
        no(f"{len(vals)} validation(s), {[flat(v.get('expression') if isinstance(v, dict) else v)[:60] for v in vals]}: "
           f"wanted the expected text's {len(gold_vals)} and one more after them")
    return vals[-1]
if question == "one-more-attestation":
    one_more_attestation(); sys.exit(0)
if question == "type":
    added = one_more_attestation()
    if added != {"name": "provenance", "intoto": {"type": SLSA_V1}}: # the name phase 1 ran against the pair (run 49596694605)
        no(f"the added attestation is {added!r}: wanted the name provenance and intoto.type {SLSA_V1}, nothing else")
    sys.exit(0)
if question == "one-more-validation":
    one_more_validation(); sys.exit(0)
added, demand = one_more_attestation(), one_more_validation()
expr = flat(demand.get("expression") if isinstance(demand, dict) else demand)
form = re.fullmatch(rf"(?P<over>.+?)\.all\((?P<v>{NAME}),verifyAttestationSignatures\((?P=v),attestations\.(?P<t>{NAME}),"
                    rf"\[(?P<list>[^\]]*)\]\)>0(?P<rest>.*)\)", expr)
if not form or form["t"] != added.get("name"):
    no(f"the added validation is {demand!r}: wanted <images>.all(i, verifyAttestationSignatures(i, attestations.{added.get('name')}, "
       "[attestors.<releaser>]) > 0 && <the five comparisons>)")
if question == "releaser":
    named = [a.get("name") for a in gold["spec"]["attestors"] if releaser in repr(a)]
    if len(named) != 1 or form["list"] != f"attestors.{named[0]}":
        no(f"the provenance's call lists [{form['list']}]: wanted the releaser's attestor alone, [attestors.{named[0] if named else '?'}]")
    sys.exit(0)
if question == "reach":
    over = form["over"]
    ref = re.fullmatch(rf"variables\.({NAME})", over)
    if ref:
        defs = [flat(v.get("expression")) for v in (spec.get("variables") or []) if isinstance(v, dict) and v.get("name") == ref[1]]
        over = defs[0] if len(defs) == 1 else over
    missing = [w for w in ("images.containers", "initContainers", "ephemeralContainers") if w not in over]
    if missing:
        no(f"the provenance is demanded over {over!r}, which does not read {' and '.join(missing)}")
    sys.exit(0)
if question == "five":
    v, t = form["v"], form["t"]
    want = [f"extractPayload({v},attestations.{t}).predicate.{field}=={json.dumps(value)}" for field, value in FIVE]
    got = form["rest"].split("&&")
    if got[0] != "" or got[1:] != want:
        no("the comparisons after the call are\n  " + "\n  ".join(got[1:] or [repr(form["rest"])]) + "\nwanted, in this order and nothing more\n  " + "\n  ".join(want))
    sys.exit(0)
if question == "message":
    if not isinstance(demand, dict) or sorted(demand) != ["expression", "message"] or demand["message"] != MESSAGE:
        no(f"the added validation is {demand!r}: wanted an expression and the message {MESSAGE!r}")
    sys.exit(0)
no(f"unknown question {question}")
PY
}
prov_root required
out=$("$RENDER" "$SB" 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ -f "$POL" ] && pass "provenance required: render exits 0 and writes the policy" || fail "provenance required: render exits 0 and writes the policy" "exit=$rc" "$out"
while IFS='|' read -r question name; do
  if why=$(prov_parsed "$question" "$POL" "$PROV_GOLD" 2>&1); then pass "provenance required: $name"; else fail "provenance required: $name" "$why"; fi
done <<'EOF'
one-more-attestation|the policy holds the expected text's attestations and one more after them
type|the added attestation is named provenance, of the predicate type https://slsa.dev/provenance/v1, holding that name and type alone
one-more-validation|the policy holds the expected text's validations and one more after them
reach|the added validation demands the provenance of every image in containers, initContainers and ephemeralContainers
releaser|the added validation verifies the added attestation from the releaser's attestor alone
five|the added validation compares the five declared values on the payload's predicate, in the declared order and nothing more
message|the added validation's message names the provenance from the releaser with the five declared values (Req 2.28)
rest-unchanged|outside the added attestation and validation the policy is the expected text
EOF

# 9b: report and off render the expected text, byte for byte (since slice
#     5.1e), and --check passes a tree rendered under its own mode, in all three
for m in report off required; do
  prov_root "$m"
  out=$("$RENDER" "$SB" 2>&1); rc=$?
  if [ "$m" != required ]; then
    if [ "$rc" -eq 0 ] && cmp -s "$POL" "$PROV_GOLD"; then
      pass "provenance $m: the policy is byte for byte the expected text"
    else
      fail "provenance $m: the policy is byte for byte the expected text" "exit=$rc" "$out" "$(diff "$PROV_GOLD" "$POL" 2>&1)"
    fi
  fi
  out=$("$RENDER" --check "$SB" 2>&1); rc=$?
  [ "$rc" -eq 0 ] && pass "provenance $m: --check passes the tree rendered under it" || fail "provenance $m: --check passes the tree rendered under it" "exit=$rc" "$out"
done

# 9c (in the image kind since task 22.6, slice 5.3; Req 7.9; spec FR-10): a
#     committed policy rendered under another mode is drift. The tree is
#     rendered under the first mode, the policy file then declares the second
#     (that edit checked before the verdict is judged), and --check fails
#     naming policies/verify-catalogue-images.yaml: report and required each
#     against the other, and off against required.
while read -r committed declared; do
  prov_root "$committed"
  "$RENDER" "$SB" >/dev/null 2>&1
  sed -i "s/^  provenance: $committed\$/  provenance: $declared/" "$SB/catalogue-policy.yaml"
  out=$("$RENDER" --check "$SB" 2>&1); rc=$?
  name="provenance $declared: --check fails naming the policy rendered under $committed"
  if ! grep -qx "  provenance: $declared" "$SB/catalogue-policy.yaml"; then
    fail "$name" "the policy file does not declare provenance: $declared"
  elif [ "$rc" -eq 1 ] && grep -qF "policies/verify-catalogue-images.yaml" <<<"$out"; then
    pass "$name"
  else
    fail "$name" "exit=$rc" "$out"
  fi
done <<'EOF'
report required
required report
off required
EOF

# 9d: a declaration that cannot serve ends the render: one error line naming
#     the dotted key, nothing written. Under required since slice 4.2.1 (the
#     policy rule needs the five values); under report since slice 4.3.1 (the
#     instruction block's provenance step needs them too), which turned the
#     nine report lines that wanted exit 0 here into nine refusals. Under off
#     the same declaration is no error for this file: nothing of it is
#     rendered, so the policy is the one rendered under off with no
#     declaration at all (until slice 5.1a: the old kind's text of before the
#     track).
prov_root off absent
"$RENDER" "$SB" >/dev/null 2>&1
OFF_REF=$(mktemp); cp "$POL" "$OFF_REF" 2>/dev/null
while read -r fault key; do
  for m in required report; do
    prov_root "$m" "$fault"
    out=$("$RENDER" "$SB" 2>&1); rc=$?
    errs=$(grep '^::error::render-verification: ' <<<"$out")
    if [ "$rc" -ne 0 ] && [ "$(grep -c . <<<"$errs")" = "1" ] && grep -qE "(^|[^A-Za-z0-9_.])$(sed 's/\./\\./g' <<<"$key")([^A-Za-z0-9_.]|\.?\$)" <<<"$errs" \
       && [ ! -e "$POL" ] && [ ! -e "$SB/policies/restrict-registries.yaml" ] && grep -qF "stale snippet" "$SB/README.md" && grep -qF "stale snippet" "$SB/docs/user-manual.md"; then
      pass "provenance $m: a declaration with $fault is refused naming $key, nothing written"
    else
      fail "provenance $m: a declaration with $fault is refused naming $key, nothing written" "exit=$rc" "$out" "$(ls "$SB/policies")"
    fi
  done
  prov_root off "$fault"
  out=$("$RENDER" "$SB" 2>&1); rc=$?
  if [ "$rc" -eq 0 ] && [ -s "$OFF_REF" ] && cmp -s "$POL" "$OFF_REF"; then
    pass "provenance off: a declaration with $fault is no error, the policy the one rendered under off without a declaration"
  else
    fail "provenance off: a declaration with $fault is no error, the policy the one rendered under off without a declaration" "exit=$rc" "$out" "$(diff "$OFF_REF" "$POL" 2>&1)"
  fi
done <<'EOF'
absent verification.provenance
missing:builder_identity verification.provenance.expectations.builder_identity
missing:build_type verification.provenance.expectations.build_type
missing:source_repository verification.provenance.expectations.source_repository
missing:workflow_path verification.provenance.expectations.workflow_path
missing:ref verification.provenance.expectations.ref
number verification.provenance.expectations.build_type
empty verification.provenance.expectations.workflow_path
predicate verification.provenance.predicate_type
EOF
rm -f "$OFF_REF"

# 9e (task 25.2, slice 1.3; Req 2.28, 7.8; spec FR-2, open question 1
#     answered A, refuse by name): a declared expectation holding a character
#     that YAML 1.1 reads as a line break is refused in the form case 9d holds
#     for a faulty declaration. Written raw into the policy's block scalar and
#     the recipe's jq line, the character makes PyYAML and yamllint stop at a
#     syntax error, Kyverno 1.20.0 drop the whole policy with 0 rules and exit
#     0, and the smoke test's parser split the provenance step in two
#     (measured 2026-12-17, data/provenance-value-escapes-2026-12-17.md). The
#     ref is declared as refs/heads/main followed by the character, through
#     YAML's \u escape in a double-quoted scalar, the one way the measurement
#     found every such character declared as written; the declaration is read
#     back before the verdict is judged. Under required and under report: exit
#     2, one error line naming the dotted key and the character by its code
#     point (U+XXXX), the character itself nowhere in the output (raw, it cuts
#     that line in two for str.splitlines), no traceback, policies/ empty and
#     both documents keeping their stale snippet. Under off the renderer reads
#     no expectation, so, as in case 9d, the declaration is no error: the
#     policy is the one rendered under off with no declaration, and no
#     rendered file holds the character.
prov_root off absent
"$RENDER" "$SB" >/dev/null 2>&1
CHAR_OFF_REF=$(mktemp); cp "$POL" "$CHAR_OFF_REF" 2>/dev/null
key=verification.provenance.expectations.ref
while read -r point; do
  char=$(python3 -c 'import sys; sys.stdout.buffer.write(chr(int(sys.argv[1], 16)).encode("utf-8"))' "$point")
  for m in required report off; do
    prov_root "$m"
    sed -i "s#^      ref: refs/heads/stable\$#      ref: \"refs/heads/main\\\\u$point\"#" "$SB/catalogue-policy.yaml"
    declared=$(python3 -c 'import sys, yaml; v = yaml.safe_load(open(sys.argv[1]))["verification"]["provenance"]["expectations"]["ref"]; print(len(v), "U+%04X" % ord(v[-1]), v[:-1])' "$SB/catalogue-policy.yaml" 2>&1)
    if [ "$declared" != "16 U+$point refs/heads/main" ]; then
      fail "provenance $m: the policy file declares the ref as refs/heads/main followed by U+$point" "read back: $declared"
      continue
    fi
    out=$("$RENDER" "$SB" 2>&1); rc=$?
    wrong=()
    if [ "$m" = off ]; then
      [ "$rc" -eq 0 ] || wrong+=("exit=$rc, wanted 0")
      { [ -s "$CHAR_OFF_REF" ] && cmp -s "$POL" "$CHAR_OFF_REF"; } || wrong+=("the policy is not the one rendered under off without a declaration" "$(diff "$CHAR_OFF_REF" "$POL" 2>&1)")
      hits=$(LC_ALL=C grep -lF "$char" "$POL" "$SB/policies/restrict-registries.yaml" "$SB/README.md" "$SB/docs/user-manual.md" 2>/dev/null)
      [ -z "$hits" ] || wrong+=("rendered files holding the character: $(tr '\n' ' ' <<<"$hits")")
      name="provenance off: a ref holding U+$point is no error, the policy the one rendered under off without a declaration, the character in no rendered file"
      if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "$out"; fi
      continue
    fi
    errs=$(grep '^::error::render-verification: ' <<<"$out")
    [ "$rc" -eq 2 ] || wrong+=("exit=$rc, wanted 2")
    [ "$(grep -c . <<<"$errs")" = "1" ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
    grep -E "(^|[^A-Za-z0-9_.])$(sed 's/\./\\./g' <<<"$key")([^A-Za-z0-9_.]|\.?\$)" <<<"$errs" | grep -qF "U+$point" || wrong+=("no error line names both $key and U+$point")
    LC_ALL=C grep -qF "$char" <<<"$out" && wrong+=("the output holds the character raw")
    grep -qF "Traceback" <<<"$out" && wrong+=("the output holds a Python traceback")
    name="provenance $m: a ref holding U+$point is refused with exit 2, one error line naming $key and U+$point, the character not raw, no traceback"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "$out"; fi
    wrong=()
    [ -z "$(ls -A "$SB/policies")" ] || wrong+=("policies/ holds: $(ls -A "$SB/policies" | tr '\n' ' ')")
    for f in README.md docs/user-manual.md; do grep -qF "stale snippet" "$SB/$f" || wrong+=("$f lost its stale snippet"); done
    name="provenance $m: a ref holding U+$point writes nothing, policies/ empty and both documents keeping their stale snippet"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
done <<'EOF'
2028
0085
2029
EOF
rm -f "$CHAR_OFF_REF"
# 9e, another key: the refusal covers all five expectations, not the ref
#     alone. U+2028 declared at the end of builder_identity, through the same
#     escape and read back first, is refused under required in the same form,
#     naming that key.
prov_root required
sed -i 's#^      builder_identity: \(.*\)$#      builder_identity: "\1\\u2028"#' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; v = yaml.safe_load(open(sys.argv[1]))["verification"]["provenance"]["expectations"]["builder_identity"]; print("U+%04X" % ord(v[-1]), v[:-1])' "$SB/catalogue-policy.yaml" 2>&1)
other_key=verification.provenance.expectations.builder_identity
name="provenance required: a builder identity holding U+2028 is refused with exit 2, one error line naming $other_key and U+2028, the character not raw, no traceback, nothing written"
if [ "$declared" != "U+2028 https://github.com/acme/builders/.github/workflows/release.yml@refs/tags/v7" ]; then
  fail "$name" "the policy file does not declare builder_identity followed by U+2028; read back: $declared"
else
  out=$("$RENDER" "$SB" 2>&1); rc=$?
  errs=$(grep '^::error::render-verification: ' <<<"$out")
  wrong=()
  [ "$rc" -eq 2 ] || wrong+=("exit=$rc, wanted 2")
  [ "$(grep -c . <<<"$errs")" = "1" ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
  grep -E "(^|[^A-Za-z0-9_.])$(sed 's/\./\\./g' <<<"$other_key")([^A-Za-z0-9_.]|\.?\$)" <<<"$errs" | grep -qF "U+2028" || wrong+=("no error line names both $other_key and U+2028")
  LC_ALL=C grep -qF $'\xe2\x80\xa8' <<<"$out" && wrong+=("the output holds the character raw")
  grep -qF "Traceback" <<<"$out" && wrong+=("the output holds a Python traceback")
  [ -z "$(ls -A "$SB/policies")" ] || wrong+=("policies/ holds: $(ls -A "$SB/policies" | tr '\n' ' ')")
  for f in README.md docs/user-manual.md; do grep -qF "stale snippet" "$SB/$f" || wrong+=("$f lost its stale snippet"); done
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "$out"; fi
fi

# 10 (task 18.5, slice 4.3.1; Req 2.25, 2.30, 7.9; spec FR-4; ADR 0005
#    decision 2): the provenance mode decides what the instruction block holds.
#    With report and required: as the last thing in the block, after the scan
#    steps and BuildKit's inspect line (case 10e), the sentence saying which
#    digests carry provenance and the consumer step, cosign and then jq over
#    the five DECLARED values.
#    With off, and with no release.provenance key at all (the sandboxes of
#    cases 1 to 8; read here as off), one sentence that releases attest none,
#    and no step. BuildKit's inspect line stays in every mode, labelled
#    supplementary. Both documents get the same block.
prov_block() { # mode: the block that mode renders for prov_root's sandbox, fence to fence
  cat <<'EOF'
```sh
# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit
set -euo pipefail
# Save this block as a file and run it with bash: the line above stops the run at the first failed check.
# Pasted into a terminal instead, a failed check would end that shell session.
REF=ghcr.io/acme/imgs/IMAGE:TAG        # any catalogue tag, e.g. grafana:13.1.3-alpine3.23
ISSUER='--certificate-oidc-issuer https://issuer.example/oidc'
BUILD='--certificate-identity https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main'
RESCAN='--certificate-identity https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main'

cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main
cosign verify-attestation $ISSUER $BUILD --type spdxjson "$REF" \
  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM
{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $RESCAN --type openvex "$REF"; } \
  | jq -r '.payload | @base64d | fromjson | .predicate' > openvex.json   # VEX: releaser or re-attester
EOF
  cat <<'EOF'
trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH "$REF"   # authoritative consumer
grype "$REF" --vex openvex.json                                                    # declared consumer, informational
# BuildKit provenance is attached at build time as supplementary detail; no policy verifies it
# (Req 2.25). Inspect it with the buildx CLI plugin:
docker buildx imagetools inspect "$REF" --format '{{ json .Provenance }}'
EOF
  if [ "$1" = off ]; then
    echo '# Releases attest no SLSA provenance while release.provenance is off (Req 2.30); there is no step to run.'
  else
    echo '# SLSA provenance (Req 2.25): every digest released while the provenance mode is not off carries it. A digest'
    if [ "$1" = required ]; then
      echo '# released before that carries none until its definition is released again, and the verification policy above'
      echo '# admits no image without it.'
    else
      echo '# released before that carries none until its definition is released again; the catalogue status issue names'
      echo '# the supported digests that lack it.'
    fi
    cat <<'EOF'
# For a digest that carries none, the recipe stops at this step, the last one.
cosign verify-attestation $ISSUER $BUILD --type slsaprovenance1 "$REF" \
  | jq -r '.payload | @base64d' \
  | jq -es 'any(.[]; .predicate.runDetails.builder.id == "https://github.com/acme/builders/.github/workflows/release.yml@refs/tags/v7" and .predicate.buildDefinition.buildType == "https://buildtypes.example/workflow/v9" and .predicate.buildDefinition.externalParameters.workflow.repository == "https://github.com/acme/source" and .predicate.buildDefinition.externalParameters.workflow.path == ".github/workflows/release.yml" and .predicate.buildDefinition.externalParameters.workflow.ref == "refs/heads/stable")'   # SLSA provenance: signed by the release workflow, and built from this repository, workflow file and ref
EOF
  fi
  echo '```'
}

prov_block_is() { # mode name: both documents hold exactly that mode's block between their markers
  local doc want
  want=$(prov_block "$1")
  for doc in README.md docs/user-manual.md; do
    if [ "$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')" = "$want" ]; then
      pass "$2: $doc holds the block of mode $1"
    else
      fail "$2: $doc holds the block of mode $1" "$(diff <(echo "$want") <(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d') 2>&1)"
    fi
  done
}

# 10a: the block of each mode, in both documents; off and a policy file
#      without the key give no cosign step of the provenance type anywhere
for m in report required off; do
  prov_root "$m"
  "$RENDER" "$SB" >/dev/null 2>&1
  prov_block_is "$m" "provenance $m"
done
fresh
"$RENDER" "$SB" >/dev/null 2>&1
prov_block_is off "no release.provenance key (read as off)"
for m in off none; do
  if [ "$m" = off ]; then prov_root off; label="provenance off"; else fresh; label="no release.provenance key (read as off)"; fi
  "$RENDER" "$SB" >/dev/null 2>&1
  if grep -qF "slsaprovenance1" "$SB/README.md" "$SB/docs/user-manual.md"; then
    fail "$label: no document holds a step of type slsaprovenance1" "$(grep -F slsaprovenance1 "$SB/README.md" "$SB/docs/user-manual.md")"
  elif grep -qF "Releases attest no SLSA provenance" "$SB/README.md" && grep -qF "Releases attest no SLSA provenance" "$SB/docs/user-manual.md"; then
    pass "$label: no document holds a step of type slsaprovenance1, both say that releases attest none"
  else
    fail "$label: no document holds a step of type slsaprovenance1, both say that releases attest none"
  fi
done

# 10b: a block rendered under another mode is drift in both documents (Req 7.9)
while read -r committed declared; do
  prov_root "$committed"
  "$RENDER" "$SB" >/dev/null 2>&1
  sed -i "s/^  provenance: $committed\$/  provenance: $declared/" "$SB/catalogue-policy.yaml"
  out=$("$RENDER" --check "$SB" 2>&1); rc=$?
  if [ "$rc" -eq 1 ] && grep -qF "file=README.md::" <<<"$out" && grep -qF "file=docs/user-manual.md::" <<<"$out"; then
    pass "provenance $declared: --check fails naming both documents rendered under $committed"
  else
    fail "provenance $declared: --check fails naming both documents rendered under $committed" "exit=$rc" "$out"
  fi
done <<'EOF'
off report
report off
report required
required report
off required
required off
EOF

# 10c: the step WORKS. It is taken out of the rendered block (from the line
#      naming the provenance type through the first line that does not end in
#      a backslash), put behind the block's own REF, ISSUER and BUILD lines and
#      run by sh, with the real jq and a stand-in cosign that logs its
#      arguments and prints the envelopes laid down, one JSON line per
#      statement, the way cosign does. A text comparison cannot hold this.
STEPDIR=$(mktemp -d); mkdir "$STEPDIR/bin"
cat > "$STEPDIR/bin/cosign" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$COSIGN_LOG"
cat "$COSIGN_OUT"
exit "$COSIGN_RC"
EOF
chmod +x "$STEPDIR/bin/cosign"
PROV_B='https://github.com/acme/builders/.github/workflows/release.yml@refs/tags/v7'
PROV_T='https://buildtypes.example/workflow/v9'
PROV_R='https://github.com/acme/source'
PROV_P='.github/workflows/release.yml'
PROV_F='refs/heads/stable'

prov_wrap() { # a statement on stdin: the envelope line cosign prints for it
  base64 -w0 | jq -Rc '{payloadType: "application/vnd.in-toto+json", payload: ., signatures: [{keyid: "", sig: "MEUCIQ"}]}'
}
prov_envelope() { # builder buildType repository path ref: the envelope of a statement carrying them
  jq -cn --arg b "$1" --arg t "$2" --arg r "$3" --arg p "$4" --arg f "$5" '{
    _type: "https://in-toto.io/Statement/v1",
    subject: [{name: "ghcr.io/acme/imgs/IMAGE", digest: {sha256: "00"}}],
    predicateType: "https://slsa.dev/provenance/v1",
    predicate: {
      buildDefinition: {buildType: $t, externalParameters: {workflow: {ref: $f, repository: $r, path: $p}}},
      runDetails: {builder: {id: $b}}}}' | prov_wrap
}
prov_step_of() { # doc: the step of that document's block as $STEPDIR/step.sh; HAVE_STEP says whether there is one
  HAVE_STEP=no
  awk '/--type slsaprovenance1/{f=1} f{print} f&&!/\\$/{exit}' "$1" > "$STEPDIR/step"
  [ -s "$STEPDIR/step" ] || return 0
  { grep -E '^(REF|ISSUER|BUILD)=' "$1"; cat "$STEPDIR/step"; } > "$STEPDIR/step.sh"
  HAVE_STEP=yes
}
prov_want() { # zero|nonzero name [cosign-exit], the envelopes on stdin: run the step, judge its exit status
  local rc
  cat > "$STEPDIR/envelopes"; : > "$STEPDIR/log"
  if [ "$HAVE_STEP" != yes ]; then fail "$2" "the block holds no step of type slsaprovenance1"; return; fi
  ( cd "$STEPDIR" && COSIGN_OUT="$STEPDIR/envelopes" COSIGN_LOG="$STEPDIR/log" COSIGN_RC="${3:-0}" PATH="$STEPDIR/bin:$PATH" sh ./step.sh > "$STEPDIR/stdout" 2>&1 ); rc=$?
  if { [ "$1" = zero ] && [ "$rc" -eq 0 ]; } || { [ "$1" = nonzero ] && [ "$rc" -ne 0 ]; }; then
    pass "$2"
  else
    fail "$2" "exit=$rc, wanted $1" "$(cat "$STEPDIR/stdout")"
  fi
}

for m in report required; do
  prov_root "$m"
  "$RENDER" "$SB" >/dev/null 2>&1
  prov_step_of "$SB/docs/user-manual.md"
  prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F" | prov_want zero "provenance $m: the step exits 0 on a statement carrying the five declared values"
  asked='verify-attestation --certificate-oidc-issuer https://issuer.example/oidc --certificate-identity https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main --type slsaprovenance1 ghcr.io/acme/imgs/IMAGE:TAG'
  if [ "$HAVE_STEP" = yes ] && [ "$(cat "$STEPDIR/log")" = "$asked" ]; then
    pass "provenance $m: the step asks cosign once, under the declared issuer and the releaser's identity"
  else
    fail "provenance $m: the step asks cosign once, under the declared issuer and the releaser's identity" "$(cat "$STEPDIR/log" 2>/dev/null)"
  fi
  prov_envelope "$PROV_B.x" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F" | prov_want nonzero "provenance $m: the step refuses a statement with another builder identity"
  prov_envelope "$PROV_B" "$PROV_T.x" "$PROV_R" "$PROV_P" "$PROV_F" | prov_want nonzero "provenance $m: the step refuses a statement with another build type"
  prov_envelope "$PROV_B" "$PROV_T" "$PROV_R.x" "$PROV_P" "$PROV_F" | prov_want nonzero "provenance $m: the step refuses a statement with another source repository"
  prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P.x" "$PROV_F" | prov_want nonzero "provenance $m: the step refuses a statement with another workflow path"
  prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F.x" | prov_want nonzero "provenance $m: the step refuses a statement with another ref"
  prov_want nonzero "provenance $m: the step refuses when cosign prints no statement and exits 0" </dev/null
  prov_want nonzero "provenance $m: the step refuses when cosign prints no statement and exits 1" 1 </dev/null
  { prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F.x"; prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F"; } \
    | prov_want zero "provenance $m: the step exits 0 on a statement meeting the five after one that does not"
  { prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F"; prov_envelope "$PROV_B.x" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F"; } \
    | prov_want zero "provenance $m: the step exits 0 on a statement meeting the five before one that does not"
  { prov_envelope "$PROV_B.x" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F"; prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F.x"; } \
    | prov_want nonzero "provenance $m: the step refuses two statements that meet the five only between them"
  printf 'null' | prov_wrap | prov_want nonzero "provenance $m: the step refuses a payload of JSON null"
done

# 10d: the five values stand in the jq program as JSON string literals: a
#      declared value holding a double quote and a backslash is compared as
#      it is declared
prov_root report
sed -i 's#^      ref: refs/heads/stable$#      ref: refs/heads/sta"b\\le#' "$SB/catalogue-policy.yaml"
"$RENDER" "$SB" >/dev/null 2>&1
prov_step_of "$SB/README.md"
prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" 'refs/heads/sta"b\le' | prov_want zero "provenance report: the step exits 0 on a declared ref holding a double quote and a backslash"
prov_envelope "$PROV_B" "$PROV_T" "$PROV_R" "$PROV_P" "$PROV_F" | prov_want nonzero "provenance report: the step refuses another ref than the declared one holding a double quote and a backslash"
rm -rf "$STEPDIR"

# 10e (finding F11): the signed-provenance step is the LAST command of the
#      block. The block opens with set -euo pipefail, and under report a digest
#      released before provenance was attested carries no signed statement, so
#      the step exits 1 there: it has to come after the scan lines and after
#      BuildKit's inspect line, or the recipe ends before them. Its comment
#      lines stay directly above it and say that the recipe stops at this
#      step. With off the one sentence that releases attest none is the last
#      line. Held by line number inside the block, in both documents.
prov_line() { # fixed-text: the number of the first line of $STEPDIR/block holding it, 0 when none does
  local n
  n=$(grep -nF -- "$1" "$STEPDIR/block" | head -n 1 | cut -d: -f1)
  echo "${n:-0}"
}
STEPDIR=$(mktemp -d)
for m in report required off; do
  prov_root "$m"
  "$RENDER" "$SB" >/dev/null 2>&1
  wrong=()
  for doc in README.md docs/user-manual.md; do
    snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d' | sed '1d;$d' > "$STEPDIR/block"
    last=$(grep -v '^[[:space:]]*$' "$STEPDIR/block" | tail -n 1)
    if [ "$m" = off ]; then
      case "$last" in
        '# Releases attest no SLSA provenance'*) ;;
        *) wrong+=("$doc: the last line of the block is not the sentence that releases attest none: $last") ;;
      esac
      continue
    fi
    trivy_n=$(prov_line 'trivy image '); grype_n=$(prov_line 'grype "$REF"')
    inspect_n=$(prov_line 'docker buildx imagetools inspect'); step_n=$(prov_line '--type slsaprovenance1')
    if [ "$trivy_n" -gt 0 ] && [ "$trivy_n" -lt "$grype_n" ] && [ "$grype_n" -lt "$inspect_n" ] && [ "$inspect_n" -lt "$step_n" ]; then :; else
      wrong+=("$doc: wanted trivy < grype < imagetools inspect < slsaprovenance1 step, got lines $trivy_n, $grype_n, $inspect_n, $step_n")
    fi
    case "$last" in
      "  | jq -es 'any(.[]; "*) ;;
      *) wrong+=("$doc: the last line of the block is not the step's jq -es line: $last") ;;
    esac
    # the comment lines directly above the step: the unbroken run of # lines ending on the line before it
    above=$(head -n "$((step_n > 0 ? step_n - 1 : 0))" "$STEPDIR/block" | tac | awk '!/^#/{exit} {print}')
    grep -qF 'SLSA provenance (Req 2.25)' <<<"$above" || wrong+=("$doc: the comment lines directly above the step do not open with the SLSA provenance sentence")
    grep -qF 'the recipe stops at this step' <<<"$above" || wrong+=("$doc: no comment line directly above the step says 'the recipe stops at this step'")
  done
  if [ "$m" = off ]; then name="provenance off: the sentence that releases attest none is the last line of the block"
  else name="provenance $m: the provenance step is the last command of the block, after the scans and the inspect line, its comment saying the recipe stops there"; fi
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
done
rm -rf "$STEPDIR"

# 11 (task 21.3, slice 1.2; Req 7.13, 7.8; spec FR-2): the log's address in
#    the verification policy is the declared one, verification.rekor. The
#    sandbox declares another log than the public one, so a render that holds
#    the address as text of its own fails here, under off and under required.
#    Every attestor names it (in the image kind since slice 5.1d; until slice
#    5.1a counted on the old kind's keyless entries): read from the parsed
#    YAML, each attestor's cosign.ctlog is the declared log's url exactly and
#    nothing else, the shape task 1.7 ran keyless in Actions (task 1.6's
#    offline insecureIgnoreTlog and insecureIgnoreSCT would turn the log
#    check off), and no attestor lacks it. The public log's host stands
#    nowhere in the policy.
for m in off required; do
  prov_root "$m"
  sed -i 's#^  rekor: https://rekor.sigstore.dev$#  rekor: https://rekor.example.org#' "$SB/catalogue-policy.yaml"
  out=$("$RENDER" "$SB" 2>&1); rc=$?
  if why=$(ivp_parsed log "$POL" 2>&1); then
    pass "another log declared (provenance $m): every attestor's log address is verification.rekor, cosign.ctlog holding that url alone"
  else
    fail "another log declared (provenance $m): every attestor's log address is verification.rekor, cosign.ctlog holding that url alone" "exit=$rc" "$out" "$why"
  fi
  if [ -f "$POL" ] && ! grep -qF "rekor.sigstore.dev" "$POL"; then
    pass "another log declared (provenance $m): the public log's host stands nowhere in the policy"
  else
    fail "another log declared (provenance $m): the public log's host stands nowhere in the policy" "exit=$rc" "$(grep -nF "rekor.sigstore.dev" "$POL" 2>&1)"
  fi
done

# 12 (task 21.3, slice 1.3; Req 7.13; spec FR-5): no default. A policy file
#    that declares no address under verification.rekor ends the run with exit
#    2 and one error line naming that key and the criterion, before any
#    artifact is written. A key without a value and an empty string are the
#    same hole as no key. Each hole is put into a tree an earlier render left
#    with the key present, where every artifact stays byte for byte what it
#    was, and into a tree never rendered, where policies/ stays empty and both
#    documents keep their stale snippet. The refusal is by name: a Python
#    traceback is not one. --check ends the same way, because its exit 1 is
#    the verdict of drift and its exit 0 the verdict of none, and a check that
#    cannot render has neither to give.
rekor_refused() { # name exit output: exit 2 and one error line holding the key and the criterion, no traceback, no drift verdict
  local errs wrong=()
  errs=$(grep '^::error::render-verification: ' <<<"$3")
  [ "$2" -eq 2 ] || wrong+=("exit=$2, wanted 2")
  [ "$(grep -c . <<<"$errs")" = "1" ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
  grep -F "verification.rekor" <<<"$errs" | grep -qF "Req 7.13" || wrong+=("no error line holds both verification.rekor and Req 7.13")
  grep -qF "Traceback" <<<"$3" && wrong+=("the output holds a Python traceback")
  grep -qF "differs from its rendered form" <<<"$3" && wrong+=("the output holds a verdict of drift")
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$1"; else fail "$1" "${wrong[@]}" "$3"; fi
}
while IFS='|' read -r hole edit; do
  for tree in "rendered before" "never rendered"; do
    fresh
    [ "$tree" = "rendered before" ] && "$RENDER" "$SB" >/dev/null 2>&1
    sed -i "$edit" "$SB/catalogue-policy.yaml"
    BEFORE=$(mktemp -d); cp -a "$SB/." "$BEFORE"
    if [ "$tree" = "rendered before" ]; then
      out=$("$RENDER" --check "$SB" 2>&1); rc=$?
      rekor_refused "$hole, tree $tree: --check is refused with exit 2 naming the key and Req 7.13" "$rc" "$out"
    fi
    out=$("$RENDER" "$SB" 2>&1); rc=$?
    rekor_refused "$hole, tree $tree: the render is refused with exit 2 naming the key and Req 7.13" "$rc" "$out"
    wrong=()
    if [ "$tree" = "rendered before" ]; then
      name="every rendered artifact is byte for byte what it was"
      for f in policies/verify-catalogue-images.yaml policies/restrict-registries.yaml README.md docs/user-manual.md; do
        cmp -s "$BEFORE/$f" "$SB/$f" || wrong+=("$f is not what the earlier render left")
      done
    else
      name="no file under policies/, both documents keep their stale snippet"
      [ -z "$(ls -A "$SB/policies")" ] || wrong+=("policies/ holds: $(ls -A "$SB/policies" | tr '\n' ' ')")
      for f in README.md docs/user-manual.md; do grep -qF "stale snippet" "$SB/$f" || wrong+=("$f lost its stale snippet"); done
    fi
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$hole, tree $tree: $name"; else fail "$hole, tree $tree: $name" "${wrong[@]}"; fi
    rm -rf "$BEFORE"
  done
done <<'EOF'
no verification.rekor key|/^  rekor: /d
verification.rekor without a value|s/^  rekor: .*$/  rekor:/
verification.rekor an empty string|s/^  rekor: .*$/  rekor: ""/
EOF

# 13 (task 22.6, slice 5.1c2; Req 2.23, 7.8; spec FR-8): the attestations
#    the verification policy demands are the declared ones, of every type
#    the schema admits as a key of verification.required.attestations
#    (spdxjson, cyclonedx, vuln, openvex; catalogue-policy.schema.yaml), as
#    the old kind's template rendered each type declared. Two sandboxes of
#    their own:
#    - one declares all four types, cyclonedx from the releaser and vuln from
#      either role beside today's two: one attestation entry and one
#      validation per type, by the predicate types of the renderer's
#      PREDICATE table, each call listing the attestors of that type's
#      declared roles and no other, and nothing more;
#    - one declares an empty map, which the schema and the renderer's reader
#      both accept (measured on slice 5.1c's head): no attestation entry and
#      no attestation demand, spec.attestations absent or an empty list
#      rather than a key without a value, and the signature demand stands.
#    Each sandbox's edit is checked before its render is judged.
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      cyclonedx: [releaser]\n      vuln: [releaser, re-attester]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
POL="$SB/policies/verify-catalogue-images.yaml"
if [ "$declared" != "[('cyclonedx', ['releaser']), ('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['releaser', 're-attester'])]" ]; then
  fail "four types declared: the sandbox declares them" "$declared"
elif [ "$rc" -ne 0 ] || [ ! -f "$POL" ]; then
  fail "four types declared: render exits 0 and writes the policy" "exit=$rc" "$out"
else
  pass "four types declared: render exits 0 and writes the policy"
  while IFS='|' read -r question name; do
    if why=$(ivp_parsed "$question" "$POL" 2>&1); then pass "four types declared: verification policy $name"; else fail "four types declared: verification policy $name" "$why"; fi
  done <<'EOF'
each-once|holds one attestation entry and one validation per declared type beside the signature's, and nothing more
sbom-type|declares the SPDX SBOM by its predicate type https://spdx.dev/Document
sbom|demands the SPDX SBOM of every image in the three container lists, in one validation
sbom-roles|demands the SPDX SBOM from its declared role alone, the releaser's attestor
vex-type|declares the OpenVEX document by its predicate type https://openvex.dev/ns
vex|demands the OpenVEX document of every image in the three container lists, in one validation
vex-roles|demands the OpenVEX document from either declared role, the releaser's and the re-attester's attestors in one call
cdx-type|declares the CycloneDX SBOM by its predicate type https://cyclonedx.org/bom
cdx|demands the CycloneDX SBOM of every image in the three container lists, in one validation
cdx-roles|demands the CycloneDX SBOM from its declared role alone, the releaser's attestor
vuln-type|declares the vulnerability report by its predicate type https://cosign.sigstore.dev/attestation/vuln/v1
vuln|demands the vulnerability report of every image in the three container lists, in one validation
vuln-roles|demands the vulnerability report from either declared role, the releaser's and the re-attester's attestors in one call
EOF
fi
fresh
sed -i -e 's/^    attestations:$/    attestations: {}/' -e '/^      spdxjson: \[releaser\]$/d' -e '/^      openvex: \[releaser, re-attester\]$/d' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(repr(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"]))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
POL="$SB/policies/verify-catalogue-images.yaml"
if [ "$declared" != "{}" ]; then
  fail "an empty attestations map declared: the sandbox declares it" "$declared"
elif [ "$rc" -ne 0 ] || [ ! -f "$POL" ]; then
  fail "an empty attestations map declared: render exits 0 and writes the policy" "exit=$rc" "$out"
else
  pass "an empty attestations map declared: render exits 0 and writes the policy"
  while IFS='|' read -r question name; do
    if why=$(ivp_parsed "$question" "$POL" 2>&1); then pass "an empty attestations map declared: verification policy $name"; else fail "an empty attestations map declared: verification policy $name" "$why"; fi
  done <<'EOF'
no-attestations|holds no attestations key or an empty list, not a key without a value
no-attestation-demand|holds no validation that demands an attestation
signature|still demands the signature from one attestor alone, keyless, under the declared issuer and the releaser's identity
reach|still demands the signature of every image in containers, initContainers and ephemeralContainers
EOF
fi

# 14 (task 25.1, slice 1.1a; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1): the consumer recipe verifies the declared attestation types and
#    no other, as the verification policy does since task 22.6 (case 13). A
#    sandbox whose verification.required.attestations declares the OpenVEX
#    document alone, from either role, and no SPDX SBOM renders in both
#    documents a recipe with no SBOM step: no line holds `--type spdxjson`
#    and no line the `# SBOM` comment. The signature step and the two-role
#    OpenVEX step stay as they are rendered today, line for line. The schema
#    admits the declaration: scripts/lint-policy-schema.sh is green on a
#    copy of this repository's catalogue-policy.yaml with the same one-line
#    edit, and on this sandbox's file it names the same 22 missing keys of
#    other sections with the edit and without it, none under
#    verification.required (measured on slice 1.1a's head). The edit is
#    checked before the render is judged.
fresh
sed -i '/^      spdxjson: \[releaser\]$/d' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('openvex', ['releaser', 're-attester'])]" ]; then
  fail "the OpenVEX alone declared: the sandbox declares it" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "the OpenVEX alone declared: render exits 0" "exit=$rc" "$out"
else
  pass "the OpenVEX alone declared: render exits 0"
  sig='cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main'
  vex=$(cat <<'EOF'
{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $RESCAN --type openvex "$REF"; } \
  | jq -r '.payload | @base64d | fromjson | .predicate' > openvex.json   # VEX: releaser or re-attester
EOF
)
  for doc in README.md docs/user-manual.md; do
    body=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc")
    wrong=()
    hits=$(grep -nF -- '--type spdxjson' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line holds --type spdxjson:" "$hits")
    hits=$(grep -nF -- '# SBOM' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line holds the # SBOM comment:" "$hits")
    name="the OpenVEX alone declared: $doc holds no SBOM step, no line with --type spdxjson and no # SBOM comment"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    grep -qxF -- "$sig" <<<"$body" || wrong+=("no line is the signature step: $sig")
    [[ "$body" == *"$vex"* ]] || wrong+=("the three lines of the OpenVEX step from either role do not stand in it, one after the other")
    name="the OpenVEX alone declared: $doc keeps the signature step and the OpenVEX step from either role"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "$body"; fi
  done
fi

# 15 (task 25.1, slice 1.1b; Req 2.25, 7.8, 9.11; track recipe-declared-types,
#    FR-1): with no OpenVEX declared there is no OpenVEX step and nothing
#    reads the file it would write. A sandbox whose
#    verification.required.attestations declares the SPDX SBOM alone, from
#    the releaser, renders in both documents a recipe with no OpenVEX step:
#    no line holds `--type openvex`, no line writes openvex.json and no line
#    sets RESCAN. One scan step per declared consumer stays, trivy's first
#    and marked authoritative, over the declared aperture, grype's marked
#    informational, and no line holds `--vex`: under `set -euo pipefail` a
#    scan reading a file no step wrote would end the recipe there. The
#    signature step and the SBOM step stay as they are rendered today, line
#    for line. The schema admits the declaration:
#    scripts/lint-policy-schema.sh is green on a copy of this repository's
#    catalogue-policy.yaml with the same one-line edit, and on this
#    sandbox's file it names the same 22 missing keys of other sections
#    with the edit and without it, none under verification.required
#    (measured on slice 1.1b's head). The edit is checked before the render
#    is judged.
fresh
sed -i '/^      openvex: \[releaser, re-attester\]$/d' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('spdxjson', ['releaser'])]" ]; then
  fail "the SBOM alone declared: the sandbox declares it" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "the SBOM alone declared: render exits 0" "exit=$rc" "$out"
else
  pass "the SBOM alone declared: render exits 0"
  sig='cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main'
  sbom=$(cat <<'EOF'
cosign verify-attestation $ISSUER $BUILD --type spdxjson "$REF" \
  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM
EOF
)
  for doc in README.md docs/user-manual.md; do
    body=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc")
    wrong=()
    hits=$(grep -nF -- '--type openvex' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line holds --type openvex:" "$hits")
    hits=$(grep -nE '>[[:space:]]*openvex\.json' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line writes openvex.json:" "$hits")
    hits=$(grep -n '^RESCAN=' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line sets RESCAN:" "$hits")
    name="the SBOM alone declared: $doc holds no OpenVEX step, no line with --type openvex, none writing openvex.json, no RESCAN= line"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    trivy=$(grep -n '^trivy image ' <<<"$body"); grype=$(grep -n '^grype ' <<<"$body")
    if [ "$(grep -c . <<<"$trivy")" != 1 ] || [ "$(grep -c . <<<"$grype")" != 1 ]; then
      wrong+=("wanted one trivy image step and one grype step, got:" "${trivy:-no trivy image step}" "${grype:-no grype step}")
    else
      case "$trivy" in
        *' --severity CRITICAL,HIGH '*'"$REF"'*' # authoritative consumer') ;;
        *) wrong+=("the trivy step does not scan \"\$REF\" over --severity CRITICAL,HIGH, marked authoritative: $trivy") ;;
      esac
      case "$grype" in
        *':grype "$REF"'*' # declared consumer, informational') ;;
        *) wrong+=("the grype step does not scan \"\$REF\", marked informational: $grype") ;;
      esac
      [ "${trivy%%:*}" -lt "${grype%%:*}" ] || wrong+=("the trivy step does not come before the grype step")
    fi
    hits=$(grep -nF -- '--vex' <<<"$body")
    [ -z "$hits" ] || wrong+=("a line holds --vex:" "$hits")
    name="the SBOM alone declared: $doc runs one scan step per declared consumer, trivy's first, and no line holds --vex"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    grep -qxF -- "$sig" <<<"$body" || wrong+=("no line is the signature step: $sig")
    [[ "$body" == *"$sbom"* ]] || wrong+=("the two lines of the SBOM step do not stand in it, one after the other")
    name="the SBOM alone declared: $doc keeps the signature step and the SBOM step"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "$body"; fi
  done
fi

# 16 (task 25.1, slice 1.2; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1): a declared CycloneDX SBOM has its step. A sandbox that declares
#    `cyclonedx: [releaser]` beside today's two renders in both documents
#    one CycloneDX step from the releaser, two lines: cosign over the type
#    cyclonedx under $ISSUER and $BUILD, then the predicate printed as the
#    SBOM step prints it (the track's open question, as drafted), its
#    comment `# CycloneDX SBOM`. Its place: directly after the SBOM step and
#    directly before the OpenVEX step, so that the OpenVEX step stays
#    directly above the scan steps that read the file it writes. The
#    declaration stands after openvex in the file, so a render in the file's
#    order fails here. With the two lines taken out, the block is the one
#    today's declaration renders (prov_block off, held by case 10a) byte for
#    byte. The schema admits the declaration: scripts/lint-policy-schema.sh
#    is green on a copy of this repository's catalogue-policy.yaml with the
#    same one-line edit, and on this sandbox's file it names the same 22
#    missing keys of other sections with the edit and without it, none under
#    verification.required (measured on slice 1.2's head). The edit is
#    checked before the render is judged.
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      cyclonedx: [releaser]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('cyclonedx', ['releaser']), ('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser'])]" ]; then
  fail "a declared cyclonedx: the sandbox declares it beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a declared cyclonedx: render exits 0" "exit=$rc" "$out"
else
  pass "a declared cyclonedx: render exits 0"
  cdx_cmd='cosign verify-attestation $ISSUER $BUILD --type cyclonedx "$REF" \'
  cdx_print="  | jq -r '.payload | @base64d | fromjson | .predicate'"
  sbom_print="  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type cyclonedx' <<<"$block")
    n=$(cut -d: -f1 <<<"$hits")
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("wanted one line with --type cyclonedx, got:" "${hits:-none}")
    else
      line1=$(sed -n "${n}p" <<<"$block"); line2=$(sed -n "$((n + 1))p" <<<"$block")
      [ "$line1" = "$cdx_cmd" ] || wrong+=("the step's first line is not $cdx_cmd: $line1")
      rest=${line2#"$cdx_print"}
      if [ "$rest" = "$line2" ] || ! grep -qE '^[[:space:]]+# CycloneDX SBOM$' <<<"$rest"; then
        wrong+=("the step's second line is not the predicate print followed by # CycloneDX SBOM: $line2")
      fi
    fi
    name="a declared cyclonedx: $doc holds one CycloneDX step from the releaser, the predicate printed, its comment # CycloneDX SBOM"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("no one CycloneDX step to place")
    else
      before=$(sed -n "$((n - 1))p" <<<"$block"); after=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$before" = "$sbom_print" ] || wrong+=("the line before the step is not the SBOM step's last line: $before")
      case "$after" in
        '{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF"'*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $after") ;;
      esac
      left=$(sed "${n},$((n + 1))d" <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the step's two lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a declared cyclonedx: $doc places the step after the SBOM step and before the OpenVEX step, today's block around it byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

# 17 (task 25.1, slice 1.3; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1): a declared two-role vulnerability report has its step, admitting
#    either role, grouped as the OpenVEX step is (braces, measured
#    2026-09-08 by the consumer smoke test: `a || b | jq` groups as
#    `a || (b | jq)`). Two sandboxes of their own:
#    - one declares `vuln: [releaser, re-attester]` beside today's two and
#      renders in both documents one step of three lines: cosign over the
#      type vuln under $BUILD with its errors silenced, or else under
#      $RESCAN, in braces, then the predicate printed as the SBOM step
#      prints it, its comment `# vulnerability report: releaser or
#      re-attester`. RESCAN= stands once. Its place: directly after the
#      SBOM step and directly before the OpenVEX step. With its three lines
#      taken out, the block is the one today's declaration renders
#      (prov_block off, held by case 10a) byte for byte;
#    - one declares all four types, vuln and then cyclonedx written after
#      openvex, so the file's order is none of the recipe's: the steps
#      stand one after the other as SBOM, CycloneDX, vulnerability report,
#      OpenVEX, the OpenVEX step directly above the scan steps that read
#      its file (case 16's rule), RESCAN= once, and with the CycloneDX and
#      vulnerability-report steps taken out the block is today's byte for
#      byte. The step's text is judged in the first sandbox, its order here.
#    The schema admits both declarations: scripts/lint-policy-schema.sh is
#    green on copies of this repository's catalogue-policy.yaml with the
#    same edits, and on each sandbox's file it names the same 22 missing
#    keys of other sections with the edit and without it, none under
#    verification.required (measured on slice 1.3's head). Each edit is
#    checked before its render is judged.
vuln_open='{ cosign verify-attestation $ISSUER $BUILD --type vuln "$REF" 2>/dev/null \'
vuln_or='  || cosign verify-attestation $ISSUER $RESCAN --type vuln "$REF"; } \'
vuln_print="  | jq -r '.payload | @base64d | fromjson | .predicate'"
sbom_print="  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM"
vex_open='{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF"'
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [releaser, re-attester]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['releaser', 're-attester'])]" ]; then
  fail "a declared two-role vuln: the sandbox declares it beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a declared two-role vuln: render exits 0" "exit=$rc" "$out"
else
  pass "a declared two-role vuln: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type vuln' <<<"$block")
    n=$(head -n 1 <<<"$hits" | cut -d: -f1)
    wrong=()
    if [ "$(grep -c . <<<"$hits")" != 2 ]; then
      wrong+=("wanted two lines with --type vuln, one step of either role, got:" "${hits:-none}")
    else
      l1=$(sed -n "${n}p" <<<"$block"); l2=$(sed -n "$((n + 1))p" <<<"$block"); l3=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$l1" = "$vuln_open" ] || wrong+=("the step's first line is not $vuln_open: $l1")
      [ "$l2" = "$vuln_or" ] || wrong+=("the step's second line is not $vuln_or: $l2")
      rest=${l3#"$vuln_print"}
      if [ "$rest" = "$l3" ] || ! grep -qE '^[[:space:]]+# vulnerability report: releaser or re-attester$' <<<"$rest"; then
        wrong+=("the step's third line is not the predicate print followed by # vulnerability report: releaser or re-attester: $l3")
      fi
    fi
    name="a declared two-role vuln: $doc holds one vulnerability-report step admitting the releaser or the re-attester, in braces, the predicate printed, its comment naming it"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    rescan=$(grep -n '^RESCAN=' <<<"$block")
    [ "$(grep -c . <<<"$rescan")" = 1 ] || wrong+=("wanted one RESCAN= line, got:" "${rescan:-none}")
    if [ "$(grep -c . <<<"$hits")" != 2 ]; then
      wrong+=("no one vulnerability-report step to place")
    else
      before=$(sed -n "$((n - 1))p" <<<"$block"); after=$(sed -n "$((n + 3))p" <<<"$block")
      [ "$before" = "$sbom_print" ] || wrong+=("the line before the step is not the SBOM step's last line: $before")
      case "$after" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $after") ;;
      esac
      left=$(sed "${n},$((n + 2))d" <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the step's three lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a declared two-role vuln: $doc writes RESCAN= once and places the step after the SBOM step and before the OpenVEX step, today's block around it byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [releaser, re-attester]\n      cyclonedx: [releaser]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(list(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('spdxjson', ['releaser']), ('openvex', ['releaser', 're-attester']), ('vuln', ['releaser', 're-attester']), ('cyclonedx', ['releaser'])]" ]; then
  fail "all four types declared, in the file's order spdxjson, openvex, vuln, cyclonedx: the sandbox declares them" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "all four types declared: render exits 0" "exit=$rc" "$out"
else
  pass "all four types declared: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    first() { grep -nF -- "$1" <<<"$block" | head -n 1 | cut -d: -f1; }
    s=$(first '--type spdxjson'); c=$(first '--type cyclonedx'); v=$(first '--type vuln'); x=$(first '--type openvex'); t=$(first 'trivy image ')
    wrong=()
    rescan=$(grep -n '^RESCAN=' <<<"$block")
    [ "$(grep -c . <<<"$rescan")" = 1 ] || wrong+=("wanted one RESCAN= line, got:" "${rescan:-none}")
    if [ -z "$s" ] || [ -z "$c" ] || [ -z "$v" ] || [ -z "$x" ] || [ -z "$t" ]; then
      wrong+=("wanted a line each with --type spdxjson, --type cyclonedx, --type vuln, --type openvex and trivy image, got lines ${s:-none}, ${c:-none}, ${v:-none}, ${x:-none}, ${t:-none}")
    else
      [ "$(sed -n "$((c - 1))p" <<<"$block")" = "$sbom_print" ] || wrong+=("the line before the CycloneDX step is not the SBOM step's last line: $(sed -n "$((c - 1))p" <<<"$block")")
      [ "$v" -eq "$((c + 2))" ] || wrong+=("the vulnerability-report step does not begin directly after the CycloneDX step's two lines: CycloneDX at line $c, vulnerability report at line $v")
      case "$(sed -n "$((v + 3))p" <<<"$block")" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the vulnerability-report step's three lines is not the OpenVEX step's first line: $(sed -n "$((v + 3))p" <<<"$block")") ;;
      esac
      if [ "$v" -eq "$((c + 2))" ]; then
        left=$(sed "${c},$((c + 4))d" <<<"$block")
        [ "$left" = "$(prov_block off)" ] || wrong+=("with the CycloneDX and vulnerability-report steps taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
      fi
    fi
    name="all four types declared: $doc renders the steps SBOM, CycloneDX, vulnerability report, OpenVEX, one after the other, RESCAN= once, today's block around them byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

# 18 (task 25.1, slice 1.3b; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1): a step's form follows its type's declared roles. A sandbox that
#    declares `vuln: [releaser]`, one role, beside today's two renders in
#    both documents the one-role form of the vulnerability-report step, two
#    lines: cosign over the type vuln under $ISSUER and $BUILD, then the
#    predicate printed as the SBOM step prints it, its comment
#    `# vulnerability report`; no braces, no `||` and no $RESCAN in it.
#    Its place is case 17's: directly after the SBOM step and directly
#    before the OpenVEX step. With its two lines taken out, the block is the
#    one today's declaration renders (prov_block off, held by case 10a) byte
#    for byte. The schema admits the declaration:
#    scripts/lint-policy-schema.sh is green on a copy of this repository's
#    catalogue-policy.yaml with the same one-line edit, and on this
#    sandbox's file it names the same 22 missing keys of other sections
#    with the edit and without it, none under verification.required
#    (measured on slice 1.3b's head). The edit is checked before the render
#    is judged.
vuln_cmd='cosign verify-attestation $ISSUER $BUILD --type vuln "$REF" \'
vuln_print="  | jq -r '.payload | @base64d | fromjson | .predicate'"
sbom_print="  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM"
vex_open='{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF"'
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [releaser]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['releaser'])]" ]; then
  fail "a declared one-role vuln: the sandbox declares it beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a declared one-role vuln: render exits 0" "exit=$rc" "$out"
else
  pass "a declared one-role vuln: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type vuln' <<<"$block")
    n=$(cut -d: -f1 <<<"$hits")
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("wanted one line with --type vuln, the one-role form, got:" "${hits:-none}")
    else
      line1=$(sed -n "${n}p" <<<"$block"); line2=$(sed -n "$((n + 1))p" <<<"$block")
      [ "$line1" = "$vuln_cmd" ] || wrong+=("the step's first line is not $vuln_cmd: $line1")
      rest=${line2#"$vuln_print"}
      if [ "$rest" = "$line2" ] || ! grep -qE '^[[:space:]]+# vulnerability report$' <<<"$rest"; then
        wrong+=("the step's second line is not the predicate print followed by # vulnerability report: $line2")
      fi
    fi
    name="a declared one-role vuln: $doc holds the one-role vulnerability-report step from the releaser, no braces, no || and no \$RESCAN, the predicate printed, its comment # vulnerability report"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("no one one-role vulnerability-report step to place")
    else
      before=$(sed -n "$((n - 1))p" <<<"$block"); after=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$before" = "$sbom_print" ] || wrong+=("the line before the step is not the SBOM step's last line: $before")
      case "$after" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $after") ;;
      esac
      left=$(sed "${n},$((n + 1))d" <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the step's two lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a declared one-role vuln: $doc places the step after the SBOM step and before the OpenVEX step, today's block around it byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

# 19 (task 25.1, slice 1.3c; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1 and the deviations log's naming rule): a step names the variable
#    of its declared role, BUILD for the signing role and RESCAN for
#    re-attester, and the block writes a role's variable once whenever any
#    step names it, whichever type that step is. Two sandboxes of their own:
#    - one declares `cyclonedx: [re-attester]` beside today's two and
#      renders in both documents the one-role CycloneDX step under $RESCAN,
#      not $BUILD: cosign over the type cyclonedx under $ISSUER and
#      $RESCAN, then the predicate printed as the SBOM step prints it, its
#      comment `# CycloneDX SBOM`. RESCAN= stands once, the re-attester's
#      identity, today's OpenVEX step naming it too. Its place is case 16's,
#      and with its two lines taken out the block is the one today's
#      declaration renders (prov_block off, held by case 10a) byte for byte;
#    - one declares `vuln: [releaser, re-attester]` in place of the OpenVEX,
#      so that no OpenVEX step names $RESCAN and the vulnerability-report
#      step alone does: that step is case 17's three lines, and RESCAN=
#      stands once, the re-attester's identity. Under the block's own
#      `set -euo pipefail` a step naming a variable no line sets stops the
#      recipe at `RESCAN: unbound variable` once the releaser's attestation
#      is not found; `bash -n` parses and never expands, so it cannot show
#      that. The step is run instead, as case 10c runs the provenance step:
#      taken out of the block, put behind the block's own set and variable
#      lines and run by bash, with the real jq and a stand-in cosign that
#      logs its arguments, refuses the releaser's identity and prints one
#      envelope for any other. It exits 0, having asked cosign under the
#      releaser's identity and then under the re-attester's, and prints the
#      predicate laid down.
#    The schema admits both declarations: scripts/lint-policy-schema.sh is
#    green on copies of this repository's catalogue-policy.yaml with the
#    same edits, and on each sandbox's file it names the same 22 missing
#    keys of other sections with the edit and without it, none under
#    verification.required (measured on slice 1.3c's head). Each edit is
#    checked before its render is judged.
cdx_rescan='cosign verify-attestation $ISSUER $RESCAN --type cyclonedx "$REF" \'
cdx_print="  | jq -r '.payload | @base64d | fromjson | .predicate'"
sbom_print="  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM"
vex_open='{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF"'
rescan_line="RESCAN='--certificate-identity https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main'"
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      cyclonedx: [re-attester]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('cyclonedx', ['re-attester']), ('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser'])]" ]; then
  fail "a re-attester cyclonedx: the sandbox declares it beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a re-attester cyclonedx: render exits 0" "exit=$rc" "$out"
else
  pass "a re-attester cyclonedx: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type cyclonedx' <<<"$block")
    n=$(cut -d: -f1 <<<"$hits")
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("wanted one line with --type cyclonedx, got:" "${hits:-none}")
    else
      line1=$(sed -n "${n}p" <<<"$block"); line2=$(sed -n "$((n + 1))p" <<<"$block")
      [ "$line1" = "$cdx_rescan" ] || wrong+=("the step's first line is not $cdx_rescan: $line1")
      rest=${line2#"$cdx_print"}
      if [ "$rest" = "$line2" ] || ! grep -qE '^[[:space:]]+# CycloneDX SBOM$' <<<"$rest"; then
        wrong+=("the step's second line is not the predicate print followed by # CycloneDX SBOM: $line2")
      fi
    fi
    name="a re-attester cyclonedx: $doc holds the one-role CycloneDX step under \$RESCAN, not \$BUILD, the predicate printed, its comment # CycloneDX SBOM"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    rescan=$(grep -n '^RESCAN=' <<<"$block")
    if [ "$(grep -c . <<<"$rescan")" != 1 ] || [ "${rescan#*:}" != "$rescan_line" ]; then
      wrong+=("wanted one RESCAN= line, $rescan_line, got:" "${rescan:-none}")
    fi
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("no one CycloneDX step to place")
    else
      before=$(sed -n "$((n - 1))p" <<<"$block"); after=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$before" = "$sbom_print" ] || wrong+=("the line before the step is not the SBOM step's last line: $before")
      case "$after" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $after") ;;
      esac
      left=$(sed "${n},$((n + 1))d" <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the step's two lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a re-attester cyclonedx: $doc writes RESCAN= once, the re-attester's identity, and places the step after the SBOM step and before the OpenVEX step, today's block around it byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi
vuln_open='{ cosign verify-attestation $ISSUER $BUILD --type vuln "$REF" 2>/dev/null \'
vuln_or='  || cosign verify-attestation $ISSUER $RESCAN --type vuln "$REF"; } \'
vuln_print="  | jq -r '.payload | @base64d | fromjson | .predicate'"
vuln_pred='{"scanner":{"uri":"pkg:github/aquasecurity/trivy"}}'
vuln_asked=$(printf '%s\n' \
  'verify-attestation --certificate-oidc-issuer https://issuer.example/oidc --certificate-identity https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main --type vuln ghcr.io/acme/imgs/IMAGE:TAG' \
  'verify-attestation --certificate-oidc-issuer https://issuer.example/oidc --certificate-identity https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main --type vuln ghcr.io/acme/imgs/IMAGE:TAG')
fresh
sed -i 's/^      openvex: \[releaser, re-attester\]$/      vuln: [releaser, re-attester]/' "$SB/catalogue-policy.yaml"
declared=$(python3 -c 'import sys, yaml; print(sorted(yaml.safe_load(open(sys.argv[1]))["verification"]["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('spdxjson', ['releaser']), ('vuln', ['releaser', 're-attester'])]" ]; then
  fail "a two-role vuln and no OpenVEX: the sandbox declares them" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a two-role vuln and no OpenVEX: render exits 0" "exit=$rc" "$out"
else
  pass "a two-role vuln and no OpenVEX: render exits 0"
  RUN="$SB/run"; mkdir -p "$RUN/bin"
  cat > "$RUN/bin/cosign" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$COSIGN_LOG"
case "$*" in *"$COSIGN_REFUSE"*) exit 1 ;; esac
cat "$COSIGN_OUT"
EOF
  chmod +x "$RUN/bin/cosign"
  jq -cn --argjson p "$vuln_pred" '{_type: "https://in-toto.io/Statement/v1", predicateType: "https://cosign.sigstore.dev/attestation/vuln/v1", predicate: $p}' | prov_wrap > "$RUN/envelopes"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type vuln' <<<"$block")
    n=$(head -n 1 <<<"$hits" | cut -d: -f1)
    wrong=()
    if [ "$(grep -c . <<<"$hits")" != 2 ]; then
      wrong+=("wanted two lines with --type vuln, one step of either role, got:" "${hits:-none}")
    else
      l1=$(sed -n "${n}p" <<<"$block"); l2=$(sed -n "$((n + 1))p" <<<"$block"); l3=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$l1" = "$vuln_open" ] || wrong+=("the step's first line is not $vuln_open: $l1")
      [ "$l2" = "$vuln_or" ] || wrong+=("the step's second line is not $vuln_or: $l2")
      rest=${l3#"$vuln_print"}
      if [ "$rest" = "$l3" ] || ! grep -qE '^[[:space:]]+# vulnerability report: releaser or re-attester$' <<<"$rest"; then
        wrong+=("the step's third line is not the predicate print followed by # vulnerability report: releaser or re-attester: $l3")
      fi
    fi
    name="a two-role vuln and no OpenVEX: $doc holds one vulnerability-report step, in braces, under \$BUILD and then \$RESCAN, the predicate printed, its comment naming both roles"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    rescan=$(grep -n '^RESCAN=' <<<"$block")
    if [ "$(grep -c . <<<"$rescan")" != 1 ] || [ "${rescan#*:}" != "$rescan_line" ]; then
      wrong+=("wanted one RESCAN= line, $rescan_line, got:" "${rescan:-none}")
    fi
    name="a two-role vuln and no OpenVEX: $doc writes RESCAN= once, the re-attester's identity, for the vulnerability-report step that names it"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    { grep -E '^(set -euo pipefail$|[A-Z_]+=)' <<<"$block"; awk '/--type vuln/{f=1} f{print} f&&!/\\$/{exit}' <<<"$block"; } > "$RUN/step.sh"
    : > "$RUN/log"
    ( cd "$RUN" && COSIGN_OUT="$RUN/envelopes" COSIGN_LOG="$RUN/log" COSIGN_REFUSE='https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main' PATH="$RUN/bin:$PATH" bash ./step.sh > "$RUN/stdout" 2>&1 ); rc=$?
    [ "$rc" -eq 0 ] || wrong+=("exit=$rc, wanted 0")
    [ "$(cat "$RUN/log")" = "$vuln_asked" ] || wrong+=("cosign was not asked under the releaser's identity and then under the re-attester's; it was asked:" "$(cat "$RUN/log")")
    [ "$(jq -c . "$RUN/stdout" 2>/dev/null)" = "$vuln_pred" ] || wrong+=("the step did not print the predicate laid down")
    name="a two-role vuln and no OpenVEX: $doc's step, run by bash behind the block's own set and variable lines, cosign refusing the releaser, asks the releaser and then the re-attester, exits 0 and prints the predicate"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "output:" "$(cat "$RUN/stdout")" "ran:" "$(cat "$RUN/step.sh")"; fi
  done
fi

# 20 (task 25.1, slice 1.3d; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1 and the deviations log's naming rule): every role a step names has
#    a variable of its own. The signing role's is BUILD and re-attester's
#    RESCAN, today's names, so this repository's recipe stays as it is; any
#    other role's is its name upper-cased with `-` as `_`. The block writes
#    one `NAME='--certificate-identity <identity>'` line per role a step
#    names, once each, directly after BUILD= in the order the roles are
#    declared under verification.roles. A type of two or more roles chains
#    all of them in the braces form, each cosign call but the last with its
#    errors silenced, its comment `<label>: <role> or <role> [or <role>]`;
#    today's two-role comments are that rule's output and stay byte for
#    byte. Each sandbox adds a made-up role under roles after the
#    re-attester, so that the order of roles is not the order of the steps:
#    - made up: a role `auditor` and `vuln: [auditor]` beside today's two.
#      Today the vulnerability-report step names $RESCAN and RESCAN= takes
#      the auditor's identity, so the OpenVEX step's second call would admit
#      the auditor. Wanted: the step names $AUDITOR; the lines between
#      ISSUER= and the first empty line are BUILD=, RESCAN= with the
#      re-attester's identity and AUDITOR= with the auditor's; with the
#      AUDITOR= line and the step's two lines taken out, the block is the one
#      today's declaration renders (prov_block off, held by case 10a) byte
#      for byte, its OpenVEX step under $BUILD or $RESCAN;
#    - made up: `vuln: [releaser, re-attester, auditor]` beside today's two:
#      one step of four lines, the three calls in their declared order in
#      the braces, its comment `# vulnerability report: releaser or
#      re-attester or auditor`, the variables as above, case 17's place, and
#      with AUDITOR= and the step taken out the block is today's. Run as
#      case 19 runs one (the block's own set and variable lines, then the
#      step, by bash with the real jq) behind a stand-in cosign that logs
#      its arguments and admits the auditor's identity alone, it asks the
#      three roles in their order, exits 0 and prints the predicate laid
#      down. Today the auditor is dropped and the run exits 1;
#    - made up: `spdxjson: [releaser, auditor]`: the SBOM step takes the
#      braces form too, its comment `# SBOM: releaser or auditor` (its label
#      the step's one-role comment, as `vulnerability report` is the
#      vulnerability-report step's), between the signature step and the
#      OpenVEX step; today it is the one-role step whatever its roles;
#    - made up: a role `security-auditor` and `cyclonedx:
#      [security-auditor]` beside today's two: the step names
#      $SECURITY_AUDITOR and SECURITY_AUDITOR= stands after RESCAN=, the `-`
#      as `_` (bash takes no `SECURITY-AUDITOR=` as an assignment).
#    The schema admits all four declarations: scripts/lint-policy-schema.sh
#    is green on copies of this repository's catalogue-policy.yaml with the
#    same edits, and on each sandbox's file it names the same 22 missing
#    keys of other sections with the edits and without them, none under
#    verification.roles or verification.required (measured on slice 1.3d's
#    head). Each sandbox's edits are read back before its render is judged.
role_add() { # name identity type: a role of that name under $SB's verification.roles, after the re-attester, attesting that type
  sed -i "s#^      attests: \[openvex, vuln\]\$#&\n    $1:\n      identity: $2\n      attests: [$3]#" "$SB/catalogue-policy.yaml"
}
roles_read() { # $SB's roles in their order, each with its workflow file, then its declared attestations, sorted
  python3 -c 'import sys, yaml; v = yaml.safe_load(open(sys.argv[1]))["verification"]; print([(r, v["roles"][r]["identity"].split("/workflows/")[-1]) for r in v["roles"]], sorted(v["required"]["attestations"].items()))' "$SB/catalogue-policy.yaml" 2>&1
}
vars_of() { # block: its lines between ISSUER= and the first empty line
  sed -n '/^ISSUER=/,/^$/p' <<<"$1" | sed '1d;$d'
}
aud='https://github.com/acme/repo/.github/workflows/audit.yml@refs/heads/main'
roles3="[('releaser', 'build.yml@refs/heads/main'), ('re-attester', 'rescan.yml@refs/heads/main'), ('auditor', 'audit.yml@refs/heads/main')]"
vars3=$(printf '%s\n' \
  "BUILD='--certificate-identity https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main'" \
  "RESCAN='--certificate-identity https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main'" \
  "AUDITOR='--certificate-identity $aud'")
print_pre="  | jq -r '.payload | @base64d | fromjson | .predicate'"
sbom_print="$print_pre      # SBOM"
sig='cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main'
vex_open='{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF"'

fresh
role_add auditor "$aud" vuln
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [auditor]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles3 [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['auditor'])]" ]; then
  fail "a made-up auditor's vuln: the sandbox declares the role after the re-attester and vuln: [auditor] beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a made-up auditor's vuln: render exits 0" "exit=$rc" "$out"
else
  pass "a made-up auditor's vuln: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type vuln' <<<"$block")
    n=$(cut -d: -f1 <<<"$hits")
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("wanted one line with --type vuln, the one-role form, got:" "${hits:-none}")
    else
      line1=$(sed -n "${n}p" <<<"$block"); line2=$(sed -n "$((n + 1))p" <<<"$block")
      [ "$line1" = 'cosign verify-attestation $ISSUER $AUDITOR --type vuln "$REF" \' ] || wrong+=("the step's first line does not name \$AUDITOR: $line1")
      rest=${line2#"$print_pre"}
      if [ "$rest" = "$line2" ] || ! grep -qE '^[[:space:]]+# vulnerability report$' <<<"$rest"; then
        wrong+=("the step's second line is not the predicate print followed by # vulnerability report: $line2")
      fi
    fi
    name="a made-up auditor's vuln: $doc holds the one-role vulnerability-report step under \$AUDITOR, the predicate printed, its comment # vulnerability report"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    vars=$(vars_of "$block")
    [ "$vars" = "$vars3" ] || wrong+=("the lines between ISSUER= and the first empty line are not BUILD=, RESCAN= with the re-attester's identity and AUDITOR= with the auditor's, in that order:" "$(diff <(echo "$vars3") <(echo "$vars") 2>&1)")
    name="a made-up auditor's vuln: $doc writes BUILD=, RESCAN= with the re-attester's identity and AUDITOR= with the auditor's, once each, in the order of roles"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    if [ -z "$hits" ] || [ "$(grep -c . <<<"$hits")" != 1 ]; then
      wrong+=("no one vulnerability-report step to take out")
    else
      left=$(sed -e "${n},$((n + 1))d" -e '/^AUDITOR=/d' <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the AUDITOR= line and the step's two lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a made-up auditor's vuln: $doc keeps the OpenVEX step under \$BUILD or \$RESCAN and every other line: with the AUDITOR= line and the step taken out, the block is today's byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

vuln3=$(cat <<'EOF'
{ cosign verify-attestation $ISSUER $BUILD --type vuln "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $RESCAN --type vuln "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $AUDITOR --type vuln "$REF"; } \
EOF
)
pred3='{"scanner":{"uri":"pkg:github/anchore/grype"}}'
asked3=$(printf 'verify-attestation --certificate-oidc-issuer https://issuer.example/oidc --certificate-identity %s --type vuln ghcr.io/acme/imgs/IMAGE:TAG\n' \
  'https://github.com/acme/repo/.github/workflows/build.yml@refs/heads/main' \
  'https://github.com/acme/repo/.github/workflows/rescan.yml@refs/heads/main' \
  "$aud")
fresh
role_add auditor "$aud" vuln
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [releaser, re-attester, auditor]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles3 [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['releaser', 're-attester', 'auditor'])]" ]; then
  fail "a made-up three-role vuln: the sandbox declares the auditor after the re-attester and vuln: [releaser, re-attester, auditor] beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a made-up three-role vuln: render exits 0" "exit=$rc" "$out"
else
  pass "a made-up three-role vuln: render exits 0"
  RUN="$SB/run"; mkdir -p "$RUN/bin"
  cat > "$RUN/bin/cosign" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$COSIGN_LOG"
case "$*" in *"--certificate-identity $COSIGN_ADMIT "*) cat "$COSIGN_OUT" ;; *) exit 1 ;; esac
EOF
  chmod +x "$RUN/bin/cosign"
  jq -cn --argjson p "$pred3" '{_type: "https://in-toto.io/Statement/v1", predicateType: "https://cosign.sigstore.dev/attestation/vuln/v1", predicate: $p}' | prov_wrap > "$RUN/envelopes"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type vuln' <<<"$block")
    n=$(head -n 1 <<<"$hits" | cut -d: -f1)
    wrong=()
    if [ "$(grep -c . <<<"$hits")" != 3 ]; then
      wrong+=("wanted three lines with --type vuln, one step of the three roles, got:" "${hits:-none}")
    else
      calls=$(sed -n "${n},$((n + 2))p" <<<"$block"); l4=$(sed -n "$((n + 3))p" <<<"$block")
      [ "$calls" = "$vuln3" ] || wrong+=("the step's three calls are not the braces chain of \$BUILD, \$RESCAN and \$AUDITOR, each but the last silenced:" "$(diff <(echo "$vuln3") <(echo "$calls") 2>&1)")
      rest=${l4#"$print_pre"}
      if [ "$rest" = "$l4" ] || ! grep -qE '^[[:space:]]+# vulnerability report: releaser or re-attester or auditor$' <<<"$rest"; then
        wrong+=("the step's fourth line is not the predicate print followed by # vulnerability report: releaser or re-attester or auditor: $l4")
      fi
    fi
    name="a made-up three-role vuln: $doc holds one vulnerability-report step chaining \$BUILD, \$RESCAN and \$AUDITOR in braces, the predicate printed, its comment naming the three roles"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    vars=$(vars_of "$block")
    [ "$vars" = "$vars3" ] || wrong+=("the lines between ISSUER= and the first empty line are not BUILD=, RESCAN= with the re-attester's identity and AUDITOR= with the auditor's, in that order:" "$(diff <(echo "$vars3") <(echo "$vars") 2>&1)")
    if [ "$(grep -c . <<<"$hits")" != 3 ]; then
      wrong+=("no one three-role step to place")
    else
      [ "$(sed -n "$((n - 1))p" <<<"$block")" = "$sbom_print" ] || wrong+=("the line before the step is not the SBOM step's last line: $(sed -n "$((n - 1))p" <<<"$block")")
      case "$(sed -n "$((n + 4))p" <<<"$block")" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $(sed -n "$((n + 4))p" <<<"$block")") ;;
      esac
      left=$(sed -e "${n},$((n + 3))d" -e '/^AUDITOR=/d' <<<"$block")
      [ "$left" = "$(prov_block off)" ] || wrong+=("with the AUDITOR= line and the step's four lines taken out, the block is not today's:" "$(diff <(prov_block off) <(echo "$left") 2>&1)")
    fi
    name="a made-up three-role vuln: $doc writes BUILD=, RESCAN= and AUDITOR= once each in the order of roles, the step after the SBOM step and before the OpenVEX step, today's block around them byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    { grep -E '^(set -euo pipefail$|[A-Z_]+=)' <<<"$block"; awk '/--type vuln/{f=1} f{print} f&&!/\\$/{exit}' <<<"$block"; } > "$RUN/step.sh"
    : > "$RUN/log"
    ( cd "$RUN" && COSIGN_OUT="$RUN/envelopes" COSIGN_LOG="$RUN/log" COSIGN_ADMIT="$aud" PATH="$RUN/bin:$PATH" bash ./step.sh > "$RUN/stdout" 2>&1 ); rc=$?
    [ "$rc" -eq 0 ] || wrong+=("exit=$rc, wanted 0")
    [ "$(cat "$RUN/log")" = "$asked3" ] || wrong+=("cosign was not asked under the releaser's, the re-attester's and the auditor's identities, in that order; it was asked:" "$(cat "$RUN/log")")
    [ "$(jq -c . "$RUN/stdout" 2>/dev/null)" = "$pred3" ] || wrong+=("the step did not print the predicate laid down")
    name="a made-up three-role vuln: $doc's step, run by bash behind the block's own set and variable lines, cosign admitting the auditor alone, asks the three roles in order, exits 0 and prints the predicate"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "output:" "$(cat "$RUN/stdout")" "ran:" "$(cat "$RUN/step.sh")"; fi
  done
fi

sbom2=$(cat <<'EOF'
{ cosign verify-attestation $ISSUER $BUILD --type spdxjson "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $AUDITOR --type spdxjson "$REF"; } \
EOF
)
fresh
role_add auditor "$aud" spdxjson
sed -i 's/^      spdxjson: \[releaser\]$/      spdxjson: [releaser, auditor]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles3 [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser', 'auditor'])]" ]; then
  fail "a made-up two-role spdxjson: the sandbox declares the auditor after the re-attester and spdxjson: [releaser, auditor] beside today's OpenVEX" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a made-up two-role spdxjson: render exits 0" "exit=$rc" "$out"
else
  pass "a made-up two-role spdxjson: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    hits=$(grep -nF -- '--type spdxjson' <<<"$block")
    n=$(head -n 1 <<<"$hits" | cut -d: -f1)
    wrong=()
    if [ "$(grep -c . <<<"$hits")" != 2 ]; then
      wrong+=("wanted two lines with --type spdxjson, one step of either role, got:" "${hits:-none}")
    else
      calls=$(sed -n "${n},$((n + 1))p" <<<"$block"); l3=$(sed -n "$((n + 2))p" <<<"$block")
      [ "$calls" = "$sbom2" ] || wrong+=("the step's two calls are not the braces of \$BUILD, silenced, or else \$AUDITOR:" "$(diff <(echo "$sbom2") <(echo "$calls") 2>&1)")
      rest=${l3#"$print_pre"}
      if [ "$rest" = "$l3" ] || ! grep -qE '^[[:space:]]+# SBOM: releaser or auditor$' <<<"$rest"; then
        wrong+=("the step's third line is not the predicate print followed by # SBOM: releaser or auditor: $l3")
      fi
    fi
    name="a made-up two-role spdxjson: $doc holds one SBOM step admitting the releaser or the auditor, in braces, the predicate printed, its comment # SBOM: releaser or auditor"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
    wrong=()
    vars=$(vars_of "$block")
    [ "$vars" = "$vars3" ] || wrong+=("the lines between ISSUER= and the first empty line are not BUILD=, RESCAN= with the re-attester's identity and AUDITOR= with the auditor's, in that order:" "$(diff <(echo "$vars3") <(echo "$vars") 2>&1)")
    if [ "$(grep -c . <<<"$hits")" != 2 ]; then
      wrong+=("no one two-role SBOM step to place")
    else
      [ "$(sed -n "$((n - 1))p" <<<"$block")" = "$sig" ] || wrong+=("the line before the step is not the signature step: $(sed -n "$((n - 1))p" <<<"$block")")
      case "$(sed -n "$((n + 3))p" <<<"$block")" in
        "$vex_open"*) ;;
        *) wrong+=("the line after the step is not the OpenVEX step's first line: $(sed -n "$((n + 3))p" <<<"$block")") ;;
      esac
      left=$(sed -e "${n},$((n + 2))d" -e '/^AUDITOR=/d' <<<"$block")
      want=$(prov_block off | sed '/--type spdxjson/,+1d')
      [ "$left" = "$want" ] || wrong+=("with the AUDITOR= line and the step's three lines taken out, the block is not today's without its SBOM step:" "$(diff <(echo "$want") <(echo "$left") 2>&1)")
    fi
    name="a made-up two-role spdxjson: $doc writes BUILD=, RESCAN= and AUDITOR= once each in the order of roles, the step between the signature step and the OpenVEX step, today's block around them byte for byte"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

sec='https://github.com/acme/repo/.github/workflows/security-audit.yml@refs/heads/main'
fresh
role_add security-auditor "$sec" cyclonedx
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      cyclonedx: [security-auditor]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "[('releaser', 'build.yml@refs/heads/main'), ('re-attester', 'rescan.yml@refs/heads/main'), ('security-auditor', 'security-audit.yml@refs/heads/main')] [('cyclonedx', ['security-auditor']), ('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser'])]" ]; then
  fail "a made-up security-auditor's cyclonedx: the sandbox declares the role after the re-attester and cyclonedx: [security-auditor] beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "a made-up security-auditor's cyclonedx: render exits 0" "exit=$rc" "$out"
else
  pass "a made-up security-auditor's cyclonedx: render exits 0"
  want_vars=$(printf '%s\n' "$(head -n 2 <<<"$vars3")" "SECURITY_AUDITOR='--certificate-identity $sec'")
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    wrong=()
    hits=$(grep -nF -- '--type cyclonedx' <<<"$block")
    [ "${hits#*:}" = 'cosign verify-attestation $ISSUER $SECURITY_AUDITOR --type cyclonedx "$REF" \' ] || wrong+=("wanted one line with --type cyclonedx naming \$SECURITY_AUDITOR, got:" "${hits:-none}")
    vars=$(vars_of "$block")
    [ "$vars" = "$want_vars" ] || wrong+=("the lines between ISSUER= and the first empty line are not BUILD=, RESCAN= and SECURITY_AUDITOR= with the security-auditor's identity, in that order:" "$(diff <(echo "$want_vars") <(echo "$vars") 2>&1)")
    name="a made-up security-auditor's cyclonedx: $doc's step names \$SECURITY_AUDITOR and SECURITY_AUDITOR= stands once after RESCAN=, the role's name upper-cased with - as _"
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
  done
fi

# 21 (task 25.1, slice 1.3e; Req 2.25, 7.8; track recipe-declared-types,
#    FR-1 and the deviations log's naming rule): a role whose variable cannot
#    serve is refused by name. The schema takes any text as a role's name
#    (catalogue-policy.schema.yaml, `roles: map(include('role'), key=str())`),
#    and case 20's rule maps it to a variable, so two cases need a refusal
#    when a step names the role (the signature step names the signing role):
#    - its variable is one that another named role maps to as well, or one
#      of the block's own, REF and ISSUER, taken like any role's (the block
#      assigns no other variable). Today the block writes both lines and the
#      second overrides the first, so a step of the first role admits the
#      second role's identity, or every call gets an identity for its image
#      reference or none of the issuer;
#    - its variable is no name bash takes for a variable (letters, digits
#      and `_`, not starting with a digit). Today the block writes the line,
#      bash runs it as a command and stops there under `set -e`.
#    The refusal is the form cases 9d and 12 hold: exit 2, one error line of
#    the script's own naming the role or roles and the variable, no Python
#    traceback, and nothing written: in a tree never rendered, policies/
#    stays empty and both documents keep their stale snippet. A role that no
#    step names writes no line, so it is not refused. Each sandbox adds made-
#    up roles under roles, after the re-attester:
#    - made up: a role `rescan` and `vuln: [rescan]` beside today's two, so
#      that rescan and the re-attester both map to RESCAN: refused, naming
#      re-attester, rescan and RESCAN;
#    - made up: a role `build` and `vuln: [build]` in place of today's two,
#      so that the signing role is named by the signature step alone and
#      build maps to its BUILD (today the signature step would verify under
#      the build role's identity): refused, naming releaser, build and BUILD;
#    - made up: a role `audit.v2` and `vuln: [audit.v2]` beside today's two
#      (AUDIT.V2), and a role `2nd-auditor` and `vuln: [2nd-auditor]` beside
#      them (2ND_AUDITOR): each refused, naming the role and the variable;
#    - made up: a role `ref` and `vuln: [ref]` beside today's two (REF), and
#      a role `issuer` and `vuln: [issuer]` beside them (ISSUER): each
#      refused, naming the role and the variable;
#    - made up: the six roles above declared under roles and named by no
#      step, beside today's two: render exits 0 and both documents hold the
#      block today's declaration renders (prov_block off, held by case 10a)
#      byte for byte.
#    The schema admits all seven declarations: scripts/lint-policy-schema.sh
#    is green on copies of this repository's catalogue-policy.yaml with the
#    same edits, and on each sandbox's file it names the same 22 missing
#    keys of other sections with the edits and without them, none under
#    verification.roles or verification.required (measured on slice 1.3e's
#    head). Each sandbox's edits are read back before its render is judged.
role_refused() { # label output exit name...: refused by name (exit 2, one error line naming each name as a word, no traceback), nothing written
  # A name stands as a word when no letter, digit, `_` or `-` touches it, so
  # `verification.roles.audit.v2` names audit.v2 and a workflow file such as
  # rescan.yml or build-nightly.yml names neither rescan nor build.
  local label=$1 out=$2 rc=$3 errs n wrong=()
  shift 3
  errs=$(grep '^::error::render-verification: ' <<<"$out")
  [ "$rc" -eq 2 ] || wrong+=("exit=$rc, wanted 2")
  [ "$(grep -c . <<<"$errs")" = 1 ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
  for n in "$@"; do
    grep -qE "(^|[^A-Za-z0-9_-])$(sed 's/[.]/\\./g' <<<"$n")\.?([^A-Za-z0-9_.-]|\$)" <<<"$errs" || wrong+=("the error line does not name $n")
  done
  grep -qF "Traceback" <<<"$out" && wrong+=("the output holds a Python traceback")
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$label: the render is refused with exit 2 and one error line naming $*"; else fail "$label: the render is refused with exit 2 and one error line naming $*" "${wrong[@]}" "$out"; fi
  wrong=()
  [ -z "$(ls -A "$SB/policies")" ] || wrong+=("policies/ holds: $(ls -A "$SB/policies" | tr '\n' ' ')")
  for n in README.md docs/user-manual.md; do grep -qF "stale snippet" "$SB/$n" || wrong+=("$n lost its stale snippet"); done
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$label: nothing written, policies/ empty and both documents keep their stale snippet"; else fail "$label: nothing written, policies/ empty and both documents keep their stale snippet" "${wrong[@]}"; fi
}
wf='https://github.com/acme/repo/.github/workflows'
roles2="[('releaser', 'build.yml@refs/heads/main'), ('re-attester', 'rescan.yml@refs/heads/main')"

fresh
role_add rescan "$wf/rescan-nightly.yml@refs/heads/main" vuln
sed -i 's/^      openvex: \[releaser, re-attester\]$/&\n      vuln: [rescan]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles2, ('rescan', 'rescan-nightly.yml@refs/heads/main')] [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['rescan'])]" ]; then
  fail "a made-up role rescan beside the re-attester, both named: the sandbox declares it and vuln: [rescan] beside today's two" "$declared"
else
  role_refused "a made-up role rescan beside the re-attester, both named" "$out" "$rc" re-attester rescan RESCAN
fi

fresh
role_add build "$wf/build-nightly.yml@refs/heads/main" vuln
sed -i -e '/^      spdxjson: \[releaser\]$/d' -e 's/^      openvex: \[releaser, re-attester\]$/      vuln: [build]/' "$SB/catalogue-policy.yaml"
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles2, ('build', 'build-nightly.yml@refs/heads/main')] [('vuln', ['build'])]" ]; then
  fail "a made-up role build beside the signing role, both named: the sandbox declares it and vuln: [build] alone" "$declared"
else
  role_refused "a made-up role build beside the signing role, both named" "$out" "$rc" releaser build BUILD
fi

while IFS='|' read -r role file var why; do
  fresh
  role_add "$role" "$wf/$file.yml@refs/heads/main" vuln
  sed -i "s/^      openvex: \[releaser, re-attester\]\$/&\n      vuln: [$role]/" "$SB/catalogue-policy.yaml"
  declared=$(roles_read)
  out=$("$RENDER" "$SB" 2>&1); rc=$?
  if [ "$declared" != "$roles2, ('$role', '$file.yml@refs/heads/main')] [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser']), ('vuln', ['$role'])]" ]; then
    fail "a made-up role $role, named: the sandbox declares it and vuln: [$role] beside today's two" "$declared"
  else
    role_refused "a made-up role $role, named, its variable $var $why" "$out" "$rc" "$role" "$var"
  fi
done <<'EOF'
audit.v2|audit-v2|AUDIT.V2|no name bash takes
2nd-auditor|second-audit|2ND_AUDITOR|no name bash takes
ref|ref-audit|REF|the block's own image reference
issuer|issuer-audit|ISSUER|the block's own issuer
EOF

fresh
for r in issuer:issuer-audit ref:ref-audit 2nd-auditor:second-audit audit.v2:audit-v2 build:build-nightly rescan:rescan-nightly; do
  role_add "${r%%:*}" "$wf/${r#*:}.yml@refs/heads/main" vuln
done
declared=$(roles_read)
out=$("$RENDER" "$SB" 2>&1); rc=$?
if [ "$declared" != "$roles2, ('rescan', 'rescan-nightly.yml@refs/heads/main'), ('build', 'build-nightly.yml@refs/heads/main'), ('audit.v2', 'audit-v2.yml@refs/heads/main'), ('2nd-auditor', 'second-audit.yml@refs/heads/main'), ('ref', 'ref-audit.yml@refs/heads/main'), ('issuer', 'issuer-audit.yml@refs/heads/main')] [('openvex', ['releaser', 're-attester']), ('spdxjson', ['releaser'])]" ]; then
  fail "six made-up roles no step names: the sandbox declares them beside today's two" "$declared"
elif [ "$rc" -ne 0 ]; then
  fail "six made-up roles no step names: render exits 0" "exit=$rc" "$out"
else
  pass "six made-up roles no step names: render exits 0"
  for doc in README.md docs/user-manual.md; do
    block=$(snippet "render-verification:begin" "render-verification:end" "$SB/$doc" | sed '1d;$d')
    name="six made-up roles no step names: $doc holds today's block byte for byte, no line for a role no step names"
    if [ "$block" = "$(prov_block off)" ]; then pass "$name"; else fail "$name" "$(diff <(prov_block off) <(echo "$block") 2>&1)"; fi
  done
fi

# 2026-12-26 (Req 2.25, 6.49; LOG of that day): a longer aperture used up the
# column the comment stands in, and the step read `"$REF"# authoritative
# consumer`. A shell takes a # inside a word as text, so trivy was handed
# `<ref>#` and three more words. The step is run here with a stub trivy: its
# last argument is the reference and nothing follows it.
fresh
sed -i 's/^  aperture: \[CRITICAL, HIGH\]$/  aperture: [CRITICAL, HIGH, MEDIUM, LOW]/' "$SB/catalogue-policy.yaml"
out=$("$RENDER" "$SB" 2>&1); rc=$?
for doc in README.md docs/user-manual.md; do
  step=$(grep '^trivy image ' "$SB/$doc")
  got=$(REF=registry.example/img@sha256:abc bash -c 'trivy() { printf "%s|" "$@"; }; eval "$1"' _ "$step" 2>&1)
  want='image|--vex|openvex.json|--show-suppressed|--severity|CRITICAL,HIGH,MEDIUM,LOW|registry.example/img@sha256:abc|'
  name="four severities declared: $doc's trivy step scans the reference, its comment no part of the command"
  if [ "$rc" -eq 0 ] && [ "$got" = "$want" ]; then pass "$name"; else fail "$name" "exit=$rc" "want $want" "got  $got" "$out"; fi
done

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all render-verification tests passed"
