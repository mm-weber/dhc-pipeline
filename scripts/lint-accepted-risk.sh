#!/usr/bin/env bash
# lint-accepted-risk.sh [root] — enforce the risk-treatment lane (Req 6.11, 6.12).
#
# triage/accepted-risk/<image>.yaml is a native Trivy ignorefile: the only place
# in the repo where a real, reachable HIGH/CRITICAL is allowed to stop failing
# the gate. Trivy itself enforces exactly one thing about it: that an entry stops
# suppressing at midnight UTC at the start of its expired_at (verified, and
# silently: nothing is logged). expired_at is the first day without coverage
# (owner's decision of 2026-12-01): this lint reads it the same way, through
# expired() in scripts/days.py, so an entry is expired when today >= expired_at.
# Everything that makes such an entry *reviewable* is ours to enforce:
#
#   Req 6.7, 6.11 — every entry names a treatment, an owner, the reasoning it
#              came from, why avoidance and remediation were unavailable, the
#              date it was decided, and an expiry no later than that decision
#              date plus the policy file's largest ceiling (task 10.1: the
#              clock starts at decided_at, not at whatever day the lint runs;
#              the per-finding tier is check-exceptions.sh's job, Req 6.50).
#              decided_at and expired_at are calendar days: a plain ISO date
#              (YYYY-MM-DD); a datetime in their place is refused by name,
#              never truncated to its day.
#   Req 6.10 — entries lapsing within the policy's warning window are reported.
#   Req 6.12 — no Trivy ignore file lives anywhere else, because Trivy picks up
#              .trivyignore from the working directory by default and that path
#              has no owner, no expiry and no review trail.
#
# "Today" for the expiry checks is DHC_TODAY (a plain YYYY-MM-DD, the test
# seam) or, without it, the UTC day of the wall clock; a DHC_TODAY that is
# not a plain ISO date is refused by name with exit 2.
#
# Three outcomes (Req 6.10, review F20), so the daily rescan can tell a lane
# that was judged from one that was not: exit 0, the lane was read and holds
# no violation; exit 1, it was read and holds at least one. Both close with
# 'lint-accepted-risk: N exception(s) checked' as the last line, N the entries
# read across the lane. Exit 2, the lint could not evaluate (a policy value
# missing or malformed, PyYAML not importable, an exceptions file it cannot
# read, a bad DHC_TODAY): the cause is named and no closing line is printed.
#
# The reasoning stays in triage/LOG.md; this file carries only the fields the
# gate and a reviewer need. See triage/README.md.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
LANE="triage/accepted-risk"
HERE="$(cd "$(dirname "$0")" && pwd)"
# PyYAML reads the policy and every exceptions file: without it nothing can be
# judged, which is exit 2, not a violation.
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "::error::lint-accepted-risk: PyYAML is not importable, so neither the policy nor the accepted-risk lane can be read (a workflow installs it with scripts/setup-tools.sh; on your own machine: pip install -r .github/requirements-ci.txt)"
  exit 2
fi
# The clocks are declared, not constants (Req 6.49): the largest ceiling
# bounds every entry, the warning window is what the rescan reports in.
# A clock that cannot be read leaves nothing to judge: exit 2, the cause
# named by triage-policy.sh.
MAX_DAYS=$("$HERE/triage-policy.sh" "$ROOT" largest-ceiling) || exit 2
NOTICE_DAYS=$("$HERE/triage-policy.sh" "$ROOT" expiry-warning) || exit 2
violations=0
checked=0

# Today is a calendar day: DHC_TODAY (a plain YYYY-MM-DD, the test seam) or,
# without it, the UTC day of the wall clock. Anything else is refused by name.
# The reading is scripts/days.py, the one place the time rule is implemented.
TODAY=$(python3 - "$HERE" <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
try:
    print(days.today(os.environ))
except ValueError as e:
    sys.exit(f"::error::lint-accepted-risk: {e}")
PY
) || exit 2

# --- Req 6.12: no suppression channel outside the lane ----------------------
# Vendored trees are not ours to police; temp/ is gitignored scratch space.
while IFS= read -r -d '' f; do
  rel="${f#"$ROOT"/}"
  echo "::error file=${rel}::risk treatment (Req 6.12): Trivy ignore file outside ${LANE}/ — a finding is suppressed here with no owner, no expiry and no review trail. Move the decision into ${LANE}/<image>.yaml (see triage/README.md)"
  violations=$((violations + 1))
done < <(find "$ROOT" \
              \( -name .git -o -name node_modules -o -name temp -o -path "$ROOT/$LANE" \) -prune -o \
              -type f -name '.trivyignore*' -print0)

# --- Req 6.11: the lane's own entries ---------------------------------------
PYSRC=$(cat <<'PY'
import datetime
import re
import sys

path, rel, max_days, notice_days = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[6])
from days import as_day, expired

today = as_day(sys.argv[5])

try:
    import yaml
except ImportError:
    print(f"::error file={rel}::risk treatment (Req 6.11): PyYAML is required to lint the accepted-risk lane")
    sys.exit(2)

REQUIRED = ["id", "treatment", "owner", "ref", "blocked", "statement", "decided_at", "expired_at"]
TREATMENTS = ("accept", "transfer")
WHY = {
    "id": "the CVE or advisory this exception covers",
    "treatment": "accept or transfer",
    "owner": "who carries this risk",
    "ref": "the triage/LOG.md entry holding the reasoning",
    "blocked": "why avoidance and remediation were unavailable",
    "statement": "the one-line rationale Trivy renders in its report",
    "decided_at": "the date this decision was made, where its ceiling starts",
    "expired_at": "the date this decision stops applying",
}

# Exit 2: a file that cannot be read was never judged. Exit 0 or 1 end with
# the number of entries read on a line of its own, for the closing line.
try:
    text = open(path, encoding="utf-8").read()
except (OSError, UnicodeDecodeError) as exc:
    print(f"::error file={rel}::lint-accepted-risk: cannot read this exceptions file, so it was not checked ({exc})")
    sys.exit(2)
lines = text.splitlines()

try:
    doc = yaml.safe_load(text) or {}
except yaml.YAMLError as exc:
    print(f"::error file={rel}::risk treatment (Req 6.11): not valid YAML — {exc}")
    print(0)
    sys.exit(1)

if not isinstance(doc, dict):
    print(f"::error file={rel}::risk treatment (Req 6.11): expected a mapping with a 'vulnerabilities' list")
    print(0)
    sys.exit(1)

entries = doc.get("vulnerabilities") or []
errors = 0


def line_of(ident):
    """Anchor the annotation on the entry's own id line so review lands on it."""
    if ident:
        pattern = re.compile(r"id:\s*['\"]?" + re.escape(str(ident)))
        for number, line in enumerate(lines, 1):
            if pattern.search(line):
                return number
    return 1


def own_id_line(index):
    """The id line of entry index itself, read from the YAML nodes: line_of
    finds the first entry with that id, which for a repeated id is the other."""
    for key, value in yaml.compose(text).value:
        if key.value == "vulnerabilities":
            node = value.value[index]
            for k, _ in node.value:
                if k.value == "id":
                    return k.start_mark.line + 1
            return node.start_mark.line + 1
    return 1



# (id, path) already claimed, so Req 6.25 can name the entry that claimed it.
seen_scopes = {}
# (id, statement) already written, for the second rule of Req 6.25.
seen_statements = {}

for index, entry in enumerate(entries):
    if not isinstance(entry, dict):
        print(f"::error file={rel}::risk treatment (Req 6.11): entry {index} is not a mapping")
        errors += 1
        continue

    ident = entry.get("id")
    label = ident if ident else f"entry {index}"
    line = line_of(ident)

    for field in REQUIRED:
        value = entry.get(field)
        if value is None or (isinstance(value, str) and not value.strip()):
            print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} is missing '{field}' ({WHY[field]})")
            errors += 1

    # Req 6.7 and 6.11 (the retired 6.24 folded in). purls scope to a package, never to a binary, so an entry
    # without paths matches its package wherever it appears in the image.
    paths = entry.get("paths")
    clean_paths = [str(p).strip() for p in paths if str(p).strip()] if isinstance(paths, list) else []
    if not clean_paths:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.7, 6.11): {label} names no 'paths' — an entry keyed on id and purls alone matches its package in every binary of the image, so deciding one binary silently decides the rest")
        errors += 1

    # Req 6.25. Trivy applies one matching entry; a second claim on the same
    # binary is never reported, so the duplicate is unreviewable.
    for path in clean_paths:
        scope = (str(ident), path)
        if scope in seen_scopes:
            print(f"::error file={rel},line={line}::risk treatment (Req 6.25): {label} claims path '{path}', already claimed by entry {seen_scopes[scope]} — one decision written twice, and only one of them is ever applied")
            errors += 1
        else:
            seen_scopes[scope] = index

    # Req 6.25 as well: the report of Req 6.26 tells the entries of a file apart
    # by id and statement alone, so two entries sharing both cannot be told apart.
    # A missing or blank statement is the missing-field error's (Req 6.11).
    statement = entry.get("statement")
    if statement is not None and str(statement).strip():
        pair = (str(ident), str(statement))
        if pair in seen_statements:
            print(f"::error file={rel},line={own_id_line(index)}::risk treatment (Req 6.25): entry {index} repeats the id '{ident}' and the statement of entry {seen_statements[pair]}; the report of Req 6.26 tells a file's entries apart by id and statement alone, so these two cannot be told apart")
            errors += 1
        else:
            seen_statements[pair] = index

    treatment = entry.get("treatment")
    if treatment is not None and treatment not in TREATMENTS:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} has treatment '{treatment}' — must be accept or transfer. Avoiding the component is a definition change and fixing it is a bump PR (Req 6.5); neither belongs here")
        errors += 1
    if treatment == "transfer" and not entry.get("issue"):
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} is a transfer but names no 'issue' — a transfer is an acceptance with an external owner, so the tracker it waits on is what makes it one")
        errors += 1

    raw = entry.get("expired_at")
    if raw is None:
        continue
    expiry = as_day(raw)
    if expiry is None:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} has expired_at '{raw}' — not a YYYY-MM-DD date, so Trivy will never expire it")
        errors += 1
        continue

    raw_decided = entry.get("decided_at")
    decided = as_day(raw_decided) if raw_decided is not None else None
    if raw_decided is not None and decided is None:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.7): {label} has decided_at '{raw_decided}' — not a YYYY-MM-DD date, so its ceiling cannot be measured")
        errors += 1
        continue
    if decided is not None:
        span = (expiry - decided).days
        if span < 0:
            print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} expired_at {expiry} is before its decided_at {decided} — a clock running backwards")
            errors += 1
        elif span > max_days:
            print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} runs {span} days from its decided_at {decided} to {expiry} — more than the policy's largest ceiling of {max_days} days is an indefinite acceptance wearing a date")
            errors += 1

    days = (expiry - today).days
    if expired(expiry, today):
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} has lapsed: expired_at {expiry} is the first day without coverage, Trivy already counts this finding again, so re-decide the risk or drop the entry")
        errors += 1
    elif days <= notice_days:
        owner = entry.get("owner", "?")
        print(f"::warning file={rel},line={line}::risk treatment: {label} expires in {days} days ({expiry}) — owner {owner}")

print(len(entries) if isinstance(entries, list) else 0)
sys.exit(1 if errors else 0)
PY
)

if [ -d "$ROOT/$LANE" ]; then
  while IFS= read -r -d '' f; do
    rel="${f#"$ROOT"/}"

    # The filename is the scope: it names the image whose scan these exceptions
    # apply to. Per-image rather than one shared file, so accepting a finding for
    # grafana can never silently cover cert-manager, whose exposure to the same
    # module is a different question nobody answered.
    name="$(basename "$f")"; name="${name%.*}"
    if [ ! -f "$ROOT/image/$name/image.yaml" ]; then
      echo "::error file=${rel}::risk treatment (Req 6.11): no image definition 'image/${name}/image.yaml' — the filename names the image these exceptions apply to, so a typo suppresses nothing and says nothing"
      violations=$((violations + 1))
      continue
    fi

    rc=0
    out=$(python3 -c "$PYSRC" "$f" "$rel" "$MAX_DAYS" "$NOTICE_DAYS" "$TODAY" "$HERE") || rc=$?
    n="${out##*$'\n'}"
    if [ "$rc" -gt 1 ] || ! [[ "$n" =~ ^[0-9]+$ ]]; then
      [ -n "$out" ] && printf '%s\n' "$out"
      echo "::error file=${rel}::lint-accepted-risk: this exceptions file could not be evaluated (exit ${rc}), so the lane was not judged"
      exit 2
    fi
    checked=$((checked + n))
    out="${out%"$n"}"; out="${out%$'\n'}"
    if [ "$rc" -eq 1 ]; then
      violations=$((violations + 1))
    fi
    if [ -n "$out" ]; then
      printf '%s\n' "$out"
    fi
  done < <(find "$ROOT/$LANE" -type f \( -name '*.yaml' -o -name '*.yml' \) -print0)
fi

# Req 9.18 (task 13.6): every entry's `ref:` resolves to a real heading in
# triage/LOG.md, F13's mechanical link between the reasoning (prose) and the
# record the gate reads. One resolver for both halves: lint-log-anchors.sh.
if [ -d "$ROOT/$LANE" ] && [ -n "$(find "$ROOT/$LANE" -type f \( -name '*.yaml' -o -name '*.yml' \) -print -quit)" ]; then
  if ! "$(cd "$(dirname "$0")" && pwd)/lint-log-anchors.sh" refs "$ROOT"; then
    violations=$((violations + 1))
  fi
fi

if [ "$violations" -gt 0 ]; then
  echo "lint-accepted-risk: ${violations} violation(s) — see triage/README.md (risk treatment)"
  echo "lint-accepted-risk: ${checked} exception(s) checked"
  exit 1
fi
echo "lint-accepted-risk: risk-treatment lane satisfied"
echo "lint-accepted-risk: ${checked} exception(s) checked"
