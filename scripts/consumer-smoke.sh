#!/usr/bin/env bash
# consumer-smoke.sh --root <dir> --readme <README.md> --ref <image@sha256:...> \
#                   --out <smoke.md> --json <smoke.json>
#
# The daily consumer smoke test (task 13.4, Req 9.13): the verification
# recipe README.md publishes between the render-verification markers: its
# published commands run unchanged, one step per shell, against one supported
# digest (REF set to it), each step reported ok or failed with a failed step's
# exit code, so the README's verify section is a tested contract rather than
# prose. Three parts:
#
#   1. The recipe, step by step. The fenced block is extracted, its REF=
#      line replaced by the smoke digest, and each step (a command with its
#      continuation lines) run in a scratch directory, in its own plain
#      'bash -c' shell that starts with the recipe's opening 'set' line and
#      its variables: the only shell options in force are the ones the
#      published recipe sets, this script adds none. A step that exits
#      non-zero fails the run naming the step. A recipe that does not open
#      with exactly 'set -euo pipefail' fails the run too (its steps still
#      run and are reported): without that line a failed check piped into
#      jq exits 0 for a consumer. A recipe that holds more than one 'set'
#      line fails the run as well: a later one can undo the opening one.
#      Both reports name every step that ran with its result (ok or failed),
#      in run order: one line each in the markdown, `.recipe.steps` in the JSON.
#   2. The authoritative consumer's suppressions, from the same extracted
#      document (openvex.json, which the recipe wrote). Every not_affected or
#      fixed statement is counted into one of three buckets: it SUPPRESSED a
#      finding the consumer reported and hid; it had NOTHING TO SUPPRESS,
#      because the consumer does not report that finding at all (a toolchain
#      bump removed it, or the database never had it); or it is MISSING, the
#      finding still reported. Only missing fails the run, naming the
#      statement. A statement is matched to a finding by OpenVEX's own rule
#      (go-vex v0.2.9 PurlMatches; owner's decision of 2026-12-02): purl
#      type, namespace and name equal; a version compared only when the
#      statement carries one (a leading v ignored); every qualifier of the
#      statement present and equal on the finding (golang and apk namespace
#      and name compared without case, as go-vex does); a statement without a
#      subcomponent matches every package of its CVE. Not vex-consumer.sh's
#      key for comparing scanners: our subcomponents carry no version (Req
#      6.19), Trivy's findings do. Of the statements matching one finding the
#      newest by its own timestamp decides (a later statement corrects an
#      earlier claim, which stays published), at one instant the one earlier
#      in the list; a corrected claim is not expected to suppress.
#      The first real run (2026-09-08, cert-manager-cainjector)
#      counted the middle bucket as "landed" beside "0 suppressions" and read
#      as a contradiction; the buckets are told apart since. An affected
#      statement suppresses nothing by design.
#   3. ADR 0004's regression check: trivy reading `--vex oci` (the attestation
#      itself, exactly one per digest, Req 6.44) must suppress what the
#      extracted document suppresses; suppressing less is the authoritative
#      consumer missing suppressions for anyone who follows that reading, and
#      fails the run naming the statements. Suppressing more is reported.
#
# Every other declared consumer's result goes into the VEX portability block
# (vex-portability.sh), informational (Req 9.12, 9.13) unless
# catalogue-policy.yaml sets consumers.gating true: then a divergence it
# reports (its exit 1) fails the run naming it, and its lines are printed on
# stdout; an exit 1 that names no divergence (a crash) fails the run saying
# so. A block it does not write (its exit 2, a refusal) fails the run in
# either case. cosign, jq, trivy,
# grype and docker come from PATH; the tests stub them.
#
# Exit 0: recipe ran, suppressions landed. Exit 1: a failed step, a recipe
# without its opening 'set -euo pipefail', a recipe with more than one 'set'
# line, a missing suppression, a divergence under consumers.gating, or no
# portability block written.
# Exit 2: no recipe to run.
set -uo pipefail
ROOT=. README="" REF="" OUT="" JSON=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="$2"; shift 2 ;;
    --readme) README="$2"; shift 2 ;;
    --ref) REF="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --json) JSON="$2"; shift 2 ;;
    *) echo "::error::consumer-smoke: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
[ -n "$README" ] && [ -n "$REF" ] && [ -n "$OUT" ] && [ -n "$JSON" ] || { echo "::error::consumer-smoke: usage: --root <dir> --readme <README.md> --ref <image@digest> --out <smoke.md> --json <smoke.json>" >&2; exit 2; }
err() { printf '::error::consumer-smoke: %s\n' "$1" >&2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$ROOT" && pwd)"
AUTH=$("$HERE/triage-policy.sh" "$ROOT" authoritative-consumer) || exit 2
mapfile -t OTHERS < <("$HERE/triage-policy.sh" "$ROOT" other-consumers)

# The recipe already runs in an empty folder, so no file of the repository
# reaches it; only the step's environment does (Req 6.70).
# A recipe not run still gets both reports, saying so and why: without them the
# rescan's summary read zeros, as for a clean run, and a check not made is
# named, never counted as 0 (rule R10; review of #545, finding 4).
not_run() {
  jq -n --arg reason "$1" '{ran: false, reason: $reason}' > "$JSON"
  printf '#### Consumer smoke test (Req 9.13)\n\n- digest: `%s`\n- recipe: not run, because %s\n\n' "$REF" "$1" > "$OUT"
}
env_rc=0; env_reason=$("$HERE/trivy-env-check.sh" "$ROOT") || env_rc=$?
case "$env_rc" in
  0) ;;
  1) err "${env_reason}, so the published recipe was not run against ${REF} (Req 6.70)"; not_run "${env_reason} (Req 6.70)"; exit 1 ;;
  *) not_run "the check of Trivy's environment could not read the policy file; the run's log names the cause (Req 6.70, 7.13)"; exit 2 ;;
esac

# 1. the recipe, extracted; its published commands run unchanged, one step per
#    shell, with REF set to one supported digest; each step is ok or failed,
#    and a failed step reports its exit code
WORK=$(mktemp -d)
trap '[ -n "${SMOKE_KEEP_WORK:-}" ] || rm -rf "$WORK"' EXIT
python3 - "$README" "$REF" "$WORK/steps" <<'PY'
import re, sys
readme, ref, out = sys.argv[1:4]
text = open(readme).read()
m = re.search(r"<!-- render-verification:begin -->\n```sh\n(.*?)```\n<!-- render-verification:end -->", text, re.S)
if not m:
    print("::error::consumer-smoke: no rendered recipe between the render-verification markers in " + readme, file=sys.stderr)
    sys.exit(2)
lines = m.group(1).splitlines()
# assignments stay as they are (with REF replaced), and so does a 'set ...' line that opens the recipe:
# both are the prelude every step's shell starts with; commands are grouped with their continuation lines
prelude, steps, cur = [], [], []
for line in lines:
    if re.match(r"^\s*#", line) or not line.strip():
        if cur: cur.append(line)
        continue
    if re.match(r"^[A-Z_]+=", line) and not cur:
        if line.startswith("REF="):
            line = f"REF={ref}"
        prelude.append(line); continue
    if re.match(r"^set\s", line) and not cur and not steps:
        prelude.append(line); continue
    cur.append(line)
    if not line.rstrip().endswith("\\"):
        steps.append("\n".join(cur)); cur = []
if cur: steps.append("\n".join(cur))
with open(out + ".prelude", "w") as f:
    f.write("\n".join(prelude) + "\n")
with open(out, "w") as f:
    f.write("\x1e".join(steps))
with open(out + ".sets", "w") as f:
    f.write(str(sum(1 for l in lines if re.match(r"^set\s", l))) + "\n")
print(len(steps))
PY
rc=$?; [ "$rc" -eq 0 ] || exit "$rc"
prelude=$(cat "$WORK/steps.prelude")
mapfile -d $'\x1e' -t STEPS < "$WORK/steps"
mkdir -p "$WORK/run"
opening=1
if [ "$(head -n 1 "$WORK/steps.prelude")" != 'set -euo pipefail' ]; then
  opening=0
  err "the published recipe does not open with set -euo pipefail: a failed SBOM or OpenVEX check would exit 0 for a consumer who runs it; scripts/render-verification.sh renders that line (Req 9.13)"
fi
one_set=1
set_lines=$(cat "$WORK/steps.sets")
if [ "$set_lines" -gt 1 ]; then
  one_set=0
  err "the published recipe holds more than one set line: a later set line can undo the opening one for a consumer who runs the block in one shell; scripts/render-verification.sh renders exactly one (Req 9.13)"
fi
ran=0; failed=0; failed_names=(); step_names=(); step_results=()
for step in "${STEPS[@]}"; do
  [ -n "${step//[[:space:]]/}" ] || continue
  ran=$((ran + 1))
  name=$(printf '%s\n' "$step" | grep -v -E '^\s*#' | head -1 | sed 's/#.*//; s/[[:space:]]*\\$//; s/^[[:space:]]*[{]*[[:space:]]*//' | cut -c1-60)
  (cd "$WORK/run" && bash -c "$prelude"$'\n'"$step" > "$WORK/step-${ran}.out" 2>&1); rc=$?
  step_names+=("$name"); step_results+=("$([ "$rc" -eq 0 ] && echo ok || echo failed)")
  if [ "$rc" -ne 0 ]; then
    failed=$((failed + 1)); failed_names+=("$name")
    err "recipe step ${ran} failed (exit ${rc}): ${name}"
    sed 's/^/    /' "$WORK/step-${ran}.out" | tail -5 >&2
  fi
done

# 2. the authoritative consumer's suppressions, from the document the recipe extracted
doc="$WORK/run/openvex.json"
suppressing=0; affected=0; landed=0; unneeded=0; missing=0; missing_names=(); measured=""
oci_note="not measured"; oci_agrees=null; oci_missing=()
mkdir -p "$WORK/vex"; cp "$doc" "$WORK/vex/openvex.json" 2>/dev/null || true
if [ -s "$doc" ] && "$HERE/vex-consumer.sh" "$AUTH" "$WORK/auth.jsonl" --root "$ROOT" --scan "$REF" --vex-dir "$WORK/vex" --remote >/dev/null 2>"$WORK/auth.err"; then
  measured=1
  python3 - "$doc" "$WORK/auth.jsonl" "$WORK/verdict" <<'PY'
import json, sys
from datetime import datetime
from urllib.parse import unquote
doc, rec, out = sys.argv[1:4]
d = json.load(open(doc))
def parse(purl):
    # pkg:type/namespace/name@version?qualifiers#subpath, split the way go-vex v0.2.9 PurlMatches reads it
    p = (purl or "").split("#")[0]
    p, _, q = p.partition("?")
    p = p[4:] if p.startswith("pkg:") else p
    version = None
    if "@" in p:
        p, _, version = p.rpartition("@")
        if version.startswith("v") and len(version) > 1 and version[1].isdigit(): version = version[1:]
    typ, _, path = p.partition("/")
    namespace, _, name = path.rpartition("/")
    if typ.lower() in ("golang", "apk"):  # go-vex compares these without case
        namespace, name = namespace.lower(), name.lower()
    quals = dict((unquote(k), unquote(v)) for k, _, v in (x.partition("=") for x in q.split("&") if x))
    return typ.lower(), namespace, name, version or None, quals
def matches(stmt_purl, finding_purl):
    # OpenVEX's rule: type, namespace, name equal; the version only when the statement has one;
    # every qualifier of the statement present and equal on the finding
    st, sn, sname, sv, sq = parse(stmt_purl)
    ft, fn, fname, fv, fq = parse(finding_purl)
    return (st, sn, sname) == (ft, fn, fname) and (sv is None or sv == fv) and all(fq.get(k) == v for k, v in sq.items())
def when(s):
    t = s.get("timestamp") or d.get("timestamp") or ""
    try: return datetime.fromisoformat(t.replace("Z", "+00:00")).timestamp()
    except ValueError: return float("-inf")
entries = []  # (index, vuln, subcomponent or None, status, time): one per statement and subcomponent
affected = 0
for i, s in enumerate(d.get("statements") or []):
    vuln = (s.get("vulnerability") or {}).get("name") or (s.get("vulnerability") or {}).get("@id") or ""
    status = s.get("status") or ""
    # one product per digest, each with the same subcomponents: a subcomponent counts once per statement
    subs = list(dict.fromkeys(sub.get("@id") for p in (s.get("products") or []) for sub in (p.get("subcomponents") or []) if sub.get("@id")))
    for sub in subs or [None]:
        entries.append((len(entries), vuln, sub, status, when(s)))
    if status == "affected":
        affected += 1
rows = [json.loads(l) for l in open(rec) if l.strip()]
# of the statements matching one finding, the newest by its own timestamp decides (a later statement corrects
# an earlier claim); at one and the same instant the one earlier in the list
outcome = {}  # entry index -> "missing" | "suppressed"
for r in rows:
    if r["suppressed"] and r["by"] != "vex":
        continue
    hits = [e for e in entries if e[1] == r["vulnerability"] and (e[2] is None or matches(e[2], r["purl"]))]
    if not hits:
        continue
    decider = max(hits, key=lambda e: (e[4], -e[0]))
    if decider[3] not in ("not_affected", "fixed"):
        continue
    if not r["suppressed"]:
        outcome[decider[0]] = "missing"
    else:
        outcome.setdefault(decider[0], "suppressed")
statements = [e for e in entries if e[3] in ("not_affected", "fixed")]
missing = [(e[1], e[2] or "", e[3]) for e in statements if outcome.get(e[0]) == "missing"]
suppressed = [e for e in statements if outcome.get(e[0]) == "suppressed"]
unneeded = [e for e in statements if e[0] not in outcome]
suppressed_set = {(r["vulnerability"], r["key"]) for r in rows if r["suppressed"] and r["by"] == "vex"}
json.dump({"suppressing": len(statements), "affected": affected, "suppressed_count": len(suppressed),
           "unneeded": len(unneeded), "missing": missing, "suppressed": sorted(suppressed_set)}, open(out, "w"))
PY
  suppressing=$(jq '.suppressing' "$WORK/verdict"); affected=$(jq '.affected' "$WORK/verdict"); landed=$(jq '.suppressed_count' "$WORK/verdict"); unneeded=$(jq '.unneeded' "$WORK/verdict"); missing=$(jq '.missing | length' "$WORK/verdict")
  mapfile -t missing_names < <(jq -r '.missing[] | "\(.[0]) (\(.[1]), \(.[2]))"' "$WORK/verdict")
  for m in "${missing_names[@]}"; do
    err "${m} is still reported by ${AUTH}: the published statement did not land in the authoritative consumer (Req 9.13)"
  done
  # 3. the --vex oci reading (ADR 0004): the attestation itself, one per digest
  if [ "$AUTH" = trivy ] && "$HERE/vex-consumer.sh" trivy "$WORK/oci.jsonl" --root "$ROOT" --scan "$REF" --vex-oci --remote >/dev/null 2>"$WORK/oci.err"; then
    python3 - "$WORK/verdict" "$WORK/oci.jsonl" "$WORK/oci-verdict" <<'PY'
import json, sys
verdict, rec, out = sys.argv[1:4]
v = json.load(open(verdict))
file_set = {tuple(x) for x in v["suppressed"]}
oci_set = {(r["vulnerability"], r["key"]) for r in (json.loads(l) for l in open(rec) if l.strip()) if r["suppressed"] and r["by"] == "vex"}
json.dump({"file": len(file_set), "oci": len(oci_set), "missing_in_oci": sorted(file_set - oci_set), "extra_in_oci": sorted(oci_set - file_set)}, open(out, "w"))
PY
    f=$(jq '.file' "$WORK/oci-verdict"); o=$(jq '.oci' "$WORK/oci-verdict")
    mapfile -t oci_missing < <(jq -r '.missing_in_oci[] | .[0]' "$WORK/oci-verdict")
    if [ "${#oci_missing[@]}" -gt 0 ]; then
      oci_agrees=false; oci_note="--vex oci suppresses ${o} statement(s), the extracted document ${f}: ${oci_missing[*]} missing (ADR 0004)"
      err "trivy --vex oci suppresses ${o} statement(s), the extracted document ${f}: ${oci_missing[*]}"
    elif [ "$(jq '.extra_in_oci | length' "$WORK/oci-verdict")" -gt 0 ]; then
      oci_agrees=false; oci_note="--vex oci suppresses ${o} statement(s), the extracted document ${f}: more in the attestation than the extracted document reads (reported, not gated)"
    else
      oci_agrees=true; oci_note="--vex oci: same ${f} suppression(s) as the extracted document"
      [ "$f" -eq 0 ] && oci_note="--vex oci: no suppression either way (nothing reported to suppress), the two readings agree"
    fi
  else
    oci_note="--vex oci: not measured ($(tr -d '\n' < "$WORK/oci.err" 2>/dev/null | cut -c1-160))"
  fi
else
  err "the authoritative consumer (${AUTH}) could not be run on ${REF}: $(tr -d '\n' < "$WORK/auth.err" 2>/dev/null | cut -c1-200)"
fi

# the other consumers, into the portability block (informational)
{
  echo "#### Consumer smoke test (Req 9.13)"
  echo
  echo "- digest: \`${REF}\`"
  echo "- recipe: ${ran} step(s) ran, ${failed} failed${failed_names:+ (${failed_names[*]})}"
  for i in "${!step_names[@]}"; do echo "  - step $((i + 1)): \`${step_names[$i]}\`: ${step_results[$i]}"; done
  [ "$opening" -eq 1 ] || echo "- recipe opening line: missing. The published recipe does not open with \`set -euo pipefail\`, so a failed SBOM or OpenVEX check would exit 0 for a consumer who runs it; scripts/render-verification.sh renders that line"
  [ "$one_set" -eq 1 ] || echo "- recipe set lines: more than one (${set_lines}). A later set line can undo the opening \`set -euo pipefail\`, so a failed SBOM or OpenVEX check could exit 0 for a consumer who runs the block in one shell; scripts/render-verification.sh renders exactly one"
  if [ -n "$measured" ]; then
    echo "- statements in the attested document: ${suppressing} suppressing (not_affected or fixed), ${affected} affected"
    echo "- ${AUTH} (authoritative): ${suppressing} suppressing statement(s): ${landed} suppressed a reported finding, ${unneeded} had nothing to suppress (finding not reported), ${missing} missing${missing_names:+: ${missing_names[*]}}"
    echo "- ${oci_note}"
  else
    echo "- ${AUTH} (authoritative): not measured"
  fi
  echo
} > "$OUT"
records=("$WORK/auth.jsonl")
for o in "${OTHERS[@]}"; do
  if [ -n "$measured" ] && "$HERE/vex-consumer.sh" "$o" "$WORK/${o}.jsonl" --root "$ROOT" --scan "$REF" --vex-dir "$WORK/vex" --remote >/dev/null 2>"$WORK/${o}.err"; then
    records+=("$WORK/${o}.jsonl")
  else
    records+=("$WORK/${o}.missing.jsonl")
  fi
done
port_ok=1
if [ -n "$measured" ]; then
  "$HERE/vex-portability.sh" --root "$ROOT" --label "smoke ${REF}" --out "$OUT" --append --json "$WORK/portability.json" "${records[@]}" >"$WORK/portability.out"; port_rc=$?
  cat "$WORK/portability.out"
  if [ "$port_rc" -eq 1 ]; then
    # consumers.gating true and a divergence: each one named on its ::error:: line;
    # an exit 1 with no such line (a crash) names no divergence and fails by name as well
    port_ok=0
    named=0
    while IFS= read -r m; do
      named=1
      err "VEX portability (consumers.gating true): ${m#::error::vex-portability: }"
    done < <(grep '^::error::' "$WORK/portability.out")
    [ "$named" -eq 1 ] || err "vex-portability.sh exited 1 without naming a divergence: no VEX portability result to read (Req 9.12, 9.13)"
  elif [ "$port_rc" -ne 0 ]; then
    port_ok=0
    err "no VEX portability block written: vex-portability.sh exited ${port_rc} (Req 9.12, 9.13)"
  fi
fi

for i in "${!step_names[@]}"; do printf '%s\t%s\n' "${step_results[$i]}" "${step_names[$i]}"; done > "$WORK/steps.tsv"
python3 - "$JSON" "$REF" "$ran" "$failed" "$suppressing" "$affected" "$landed" "$unneeded" "$missing" "$oci_agrees" "$oci_note" "$WORK/portability.json" "$WORK/steps.tsv" "$opening" "$set_lines" <<'PY'
import json, os, sys
out, ref, ran, failed, supp, aff, landed, unneeded, missing, oci_agrees, oci_note, port, steps, opening, set_lines = sys.argv[1:16]
p = json.load(open(port)) if os.path.exists(port) else None
json.dump({"ref": ref, "recipe": {"ran": int(ran), "failed": int(failed), "opens_with_pipefail": opening == "1", "set_lines": int(set_lines),
                      "steps": [dict(zip(("result", "name"), l.rstrip("\n").split("\t", 1))) for l in open(steps)]},
           "authoritative": {"suppressing": int(supp), "affected": int(aff), "suppressed": int(landed), "unneeded": int(unneeded), "missing": int(missing)},
           "oci": {"agrees": None if oci_agrees == "null" else oci_agrees == "true", "note": oci_note},
           "portability": p}, open(out, "w"), indent=1)
PY
echo "consumer-smoke: ${REF}: recipe ${ran} step(s) (${failed} failed), ${AUTH}: ${suppressing} suppressing statement(s), ${landed} suppressed, ${unneeded} nothing to suppress, ${missing} missing; ${oci_note}"
[ "$failed" -eq 0 ] && [ "$opening" -eq 1 ] && [ "$one_set" -eq 1 ] && [ "$missing" -eq 0 ] && [ -n "$measured" ] && [ "${#oci_missing[@]}" -eq 0 ] && [ "$port_ok" -eq 1 ] || exit 1
