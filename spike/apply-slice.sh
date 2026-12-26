#!/usr/bin/env bash
# apply-slice.sh <policy> <rows.tsv> <first> <last> <label>
#
# Scratch for task 1.7 of track kyverno-policy-kinds_20261209, on this branch
# that never merges. For rows <first> to <last> of <rows.tsv> (name, image
# reference, tags; tab-separated: the map scripts/verify-catalogue.sh builds)
# it does what that script does per row: one Pod of its shape, one call of
# its form,
#   kyverno apply <policy> --resource <pod> --registry -p --output-format json
# and reads the report the way it does (the worst result for that Pod). Each
# row is then said as one ::notice: the verdict and the exit status in the
# title, the reference, the tags, the report's message and the command's
# other output in the body, cut and made annotation-safe as this branch's
# earlier spike did. A refusal is a result here, not a failure: the script
# exits 0 whatever the verdicts and 2 only when it is called wrong.
#
# At most ten rows per call: GitHub keeps ten notice annotations per step
# (and fifty per job), so the workflow gives each step one slice.
set -uo pipefail

usage() { echo "::error::apply-slice: $1"; exit 2; }
[ "$#" -eq 5 ] || usage "usage: apply-slice.sh <policy> <rows.tsv> <first> <last> <label>"
POLICY=$1; ROWS=$2; FIRST=$3; LAST=$4; LABEL=$5
[ -f "$POLICY" ] || usage "no policy file ${POLICY}"
[ -f "$ROWS" ] || usage "no rows file ${ROWS}"
case "${FIRST}${LAST}" in *[!0-9]*) usage "first and last must be numbers, got ${FIRST} and ${LAST}" ;; esac
[ "$FIRST" -ge 1 ] && [ "$LAST" -ge "$FIRST" ] && [ $((LAST - FIRST)) -lt 10 ] \
  || usage "a slice is one to ten rows, got ${FIRST} to ${LAST}"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Workflow command escaping: a property (the title) also escapes : and ,
data_esc() { local s=$1; s=${s//'%'/%25}; s=${s//$'\r'/%0D}; s=${s//$'\n'/%0A}; printf '%s' "$s"; }
prop_esc() { local s; s=$(data_esc "$1"); s=${s//:/%3A}; s=${s//,/%2C}; printf '%s' "$s"; }
# The earlier spike's cut: the old kind's deprecation line out, printable
# ASCII only, at most <lines> lines of at most <width> characters.
cut_text() { # <lines> <width> < text
  grep -v 'is deprecated and will be removed' | LC_ALL=C tr -cd '\11\12\40-\176' | sed -n "1,${1}p" | cut -c"1-${2}"
}

n=0
said=0
while IFS=$'\t' read -r name ref tags || [ -n "${name:-}" ]; do
  n=$((n + 1))
  if [ "$n" -lt "$FIRST" ] || [ "$n" -gt "$LAST" ]; then name=""; continue; fi
  cat > "$WORK/pod.yaml" <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: $name
spec:
  containers:
    - name: c
      image: $ref
EOF
  kyverno apply "$POLICY" --resource "$WORK/pod.yaml" --registry -p --output-format json \
    < /dev/null > "$WORK/out" 2> "$WORK/err"
  rc=$?
  rm -f "$WORK/result" "$WORK/message" # no verdict of the row before carries over
  python3 - "$WORK/out" "$name" "$WORK/result" "$WORK/message" <<'PY'
import json, sys
raw = open(sys.argv[1], errors="replace").read()
result, message = "none", "no policy report on stdout"
starts = [k for k in (raw.find("{"), raw.find("[")) if k >= 0]
if starts:
    try:
        doc = json.loads(raw[min(starts):])
    except ValueError as e:
        message = f"the report does not parse as JSON: {e}"
    else:
        # As scripts/verify-catalogue.sh: the worst result for this Pod wins.
        rank = {"error": 3, "fail": 2, "pass": 1}
        message = "no result for this Pod in the report"
        for d in (doc if isinstance(doc, list) else [doc]):
            for r in d.get("results") or []:
                if any(res.get("name") == sys.argv[2] for res in r.get("resources") or []):
                    if rank.get(r.get("result"), 0) >= rank.get(result, 0):
                        result, message = r.get("result") or "none", r.get("message") or ""
open(sys.argv[3], "w").write(result)
open(sys.argv[4], "w").write(message)
PY
  result=$(cat "$WORK/result" 2> /dev/null || echo none)
  {
    printf 'verdict: %s, exit %s\n' "$result" "$rc"
    printf 'ref: %s\n' "$ref"
    printf 'tags: %s\n' "$tags"
    printf 'message: %s\n' "$(tr '\n' ' ' < "$WORK/message" 2> /dev/null | cut_text 1 4000)"
    if [ -s "$WORK/err" ]; then echo 'stderr:'; cut_text 15 600 < "$WORK/err"; fi
    if [ "$result" = none ]; then
      if [ -s "$WORK/out" ]; then echo 'stdout:'; cut_text 15 600 < "$WORK/out"; else echo 'stdout: (empty)'; fi
    fi
  } > "$WORK/body"
  body=$(LC_ALL=C tr -cd '\11\12\40-\176' < "$WORK/body")
  repo=${ref%%@*}
  digest=${ref#*@}
  title="${LABEL}: ${name} ${repo##*/}@${digest:0:19} ${result} (exit ${rc})"
  echo "::notice title=$(prop_esc "$title")::$(data_esc "$body")"
  said=$((said + 1))
  name=""
done < "$ROWS"
echo "apply-slice: rows ${FIRST} to ${LAST} of ${n}: ${said} applied and said"
