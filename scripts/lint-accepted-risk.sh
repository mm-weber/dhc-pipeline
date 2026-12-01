#!/usr/bin/env bash
# lint-accepted-risk.sh [root] — enforce the risk-treatment lane (Req 6.11, 6.12).
#
# triage/accepted-risk/<image>.yaml is a native Trivy ignorefile: the only place
# in the repo where a real, reachable HIGH/CRITICAL is allowed to stop failing
# the gate. Trivy itself enforces exactly one thing about it — that an entry past
# its expired_at stops suppressing (verified, and silently: nothing is logged).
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
# The reasoning stays in triage/LOG.md; this file carries only the fields the
# gate and a reviewer need. See triage/README.md.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
LANE="triage/accepted-risk"
HERE="$(cd "$(dirname "$0")" && pwd)"
# The clocks are declared, not constants (Req 6.49): the largest ceiling
# bounds every entry, the warning window is what the rescan reports in.
MAX_DAYS=$("$HERE/triage-policy.sh" "$ROOT" largest-ceiling)
NOTICE_DAYS=$("$HERE/triage-policy.sh" "$ROOT" expiry-warning)
violations=0

# Today is a calendar day: DHC_TODAY (a plain YYYY-MM-DD, the test seam) or,
# without it, the UTC day of the wall clock. Anything else is refused by name.
TODAY="${DHC_TODAY:-$(date -u +%F)}"
if [[ ! "$TODAY" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || [ "$(date -u -d "$TODAY" +%F 2>/dev/null)" != "$TODAY" ]; then
  echo "::error::lint-accepted-risk: DHC_TODAY '$TODAY' is not a plain ISO date (YYYY-MM-DD), refusing rather than reading the wall clock instead" >&2
  exit 2
fi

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
today = datetime.date.fromisoformat(sys.argv[5])

try:
    import yaml
except ImportError:
    print(f"::error file={rel}::risk treatment (Req 6.11): PyYAML is required to lint the accepted-risk lane")
    sys.exit(1)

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

text = open(path, encoding="utf-8").read()
lines = text.splitlines()

try:
    doc = yaml.safe_load(text) or {}
except yaml.YAMLError as exc:
    print(f"::error file={rel}::risk treatment (Req 6.11): not valid YAML — {exc}")
    sys.exit(1)

if not isinstance(doc, dict):
    print(f"::error file={rel}::risk treatment (Req 6.11): expected a mapping with a 'vulnerabilities' list")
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


def as_date(value):
    # A calendar day: PyYAML resolves an unquoted YYYY-MM-DD to a date, and the
    # quoted string YYYY-MM-DD is read the same. A datetime (PyYAML resolves
    # 'YYYY-MM-DD hh:mm:ss' to one) is refused, never truncated to its day.
    if isinstance(value, datetime.datetime):
        return None
    if isinstance(value, datetime.date):
        return value
    text = str(value).strip()
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", text):
        return None
    try:
        return datetime.date.fromisoformat(text)
    except ValueError:
        return None


# (id, path) already claimed, so Req 6.25 can name the entry that claimed it.
seen_scopes = {}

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
    expiry = as_date(raw)
    if expiry is None:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} has expired_at '{raw}' — not a YYYY-MM-DD date, so Trivy will never expire it")
        errors += 1
        continue

    raw_decided = entry.get("decided_at")
    decided = as_date(raw_decided) if raw_decided is not None else None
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
    if days < 0:
        print(f"::error file={rel},line={line}::risk treatment (Req 6.11): {label} expired_at {expiry} is in the past — Trivy already counts this finding again, so re-decide the risk or drop the entry")
        errors += 1
    elif days <= notice_days:
        owner = entry.get("owner", "?")
        print(f"::warning file={rel},line={line}::risk treatment: {label} expires in {days} days ({expiry}) — owner {owner}")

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

    if out=$(python3 -c "$PYSRC" "$f" "$rel" "$MAX_DAYS" "$NOTICE_DAYS" "$TODAY" 2>&1); then
      :
    else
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
  exit 1
fi
echo "lint-accepted-risk: risk-treatment lane satisfied"
