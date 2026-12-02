#!/usr/bin/env bash
# lint-compat.sh [root] [base-root]
#
# The compat decision and its clock (Req 4.5, 4.8; task 11.4, review D7). A
# chart that deploys a compat variant records the decision in
# chart/<name>/chart.yaml under `compat:` (reason, the upstream ask,
# decided_at, review_by). Its shape is yamale's job (chart/chart.schema.yaml);
# this lint asks the questions a static schema cannot:
# - Is the record bound to the trigger? A chart whose `deploys:` names a
#   definition declaring `variant: compat` must carry a `compat:` block
#   naming that variant, and a `compat:` block must name a compat variant
#   the chart deploys (Req 4.5). Before review D7 the schema marked the
#   block optional and nothing correlated the two, so a second compat
#   variant could have shipped undecided.
# - Has review_by passed? If it has, validate fails until a dated
#   re-decision lands, the same pattern as an accepted-risk entry's
#   expired_at (lint-accepted-risk.sh): a decision without a date it must be
#   revisited by is indistinguishable from a decision nobody is making. A
#   review_by before decided_at is a clock running backwards (Req 4.8).
# - Is review_by at most compat_ceiling days after decided_at, and is
#   decided_at not after today? The ceiling is catalogue-policy.yaml's
#   compat_ceiling (whole days written as <n>d), the pattern of an
#   accepted-risk entry's ceiling (F17, Req 4.8). Example: decided_at
#   2026-11-23 with review_by 2027-03-01 fails, 98 days. The ceiling bounds
#   the date, it does not by itself force a re-decision inside it: without
#   base-root a lapsed review_by can still be moved alone within
#   compat_ceiling days of decided_at, and after them only a new decided_at
#   clears the lapse; with base-root (the next question) a review_by moved
#   alone is refused at any distance. A missing policy file, a
#   missing compat_ceiling or one not written as <n>d is refused by name with
#   exit 2, never read as a default.
# - With base-root (the base of a pull request or of a push, as the F8 step
#   extracts it), was review_by moved alone? A decision
#   in both base and head (the same chart/<name>/chart.yaml) whose review_by
#   differs must carry a decided_at later than the base's, so inside the
#   ceiling a review date is never moved without a new decision (F17). A
#   decision new in the head, one removed, one unchanged, or one the base does
#   not hold with both dates readable is not compared; a base without chart/
#   (a fork, or the first change adding chart/) holds no decision, so it
#   compares nothing. A base-root that is not a directory, or a base
#   chart.yaml that is there and cannot be read, is refused by name with
#   exit 2. Without base-root this
#   question is not asked.
# "Today" is DHC_TODAY (a plain YYYY-MM-DD, the test seam) or, without it,
# the UTC day of the wall clock; a DHC_TODAY that is not a plain ISO date is
# refused by name with exit 2.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
BASE="${2:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"

python3 - "$ROOT" "$HERE" "$BASE" <<'PY'
import datetime, glob, os, re, sys, yaml

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[2])
import days
from days import as_day

root = sys.argv[1]
base = sys.argv[3]
if base and not os.path.isdir(base):
    print(f"::error::lint-compat: base-root {base} is not a directory, so nothing can be compared", file=sys.stderr)
    sys.exit(2)

def base_dates(rel):
    """(review_by, decided_at) of the base's decision in rel, or None."""
    path = os.path.join(base, rel)
    if not os.path.lexists(path):
        return None
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except (OSError, yaml.YAMLError) as exc:
        print(f"::error::lint-compat: base-root {rel} cannot be read ({exc}), so nothing can be compared", file=sys.stderr)
        sys.exit(2)
    compat = doc.get("compat") if isinstance(doc, dict) else None
    if not isinstance(compat, dict) or compat.get("review_by") is None or compat.get("decided_at") is None:
        return None
    review, decided = as_day(compat["review_by"]), as_day(compat["decided_at"])
    return None if review is None or decided is None else (review, decided)
try:
    today = days.today(os.environ)
except ValueError as e:
    print(f"::error::lint-compat: {e}", file=sys.stderr)
    sys.exit(2)

# F17: the ceiling is declared in catalogue-policy.yaml, never a constant.
policy_path = os.path.join(root, "catalogue-policy.yaml")
try:
    policy = yaml.safe_load(open(policy_path, encoding="utf-8")) or {}
except (OSError, yaml.YAMLError) as exc:
    print(f"::error::lint-compat: catalogue-policy.yaml cannot be read ({exc}), so the compat ceiling is unknown", file=sys.stderr)
    sys.exit(2)
raw_ceiling = policy.get("compat_ceiling") if isinstance(policy, dict) else None
m = re.fullmatch(r"([0-9]+)d", raw_ceiling) if isinstance(raw_ceiling, str) else None
if m is None:
    print(f"::error::lint-compat: catalogue-policy.yaml compat_ceiling is {raw_ceiling!r}; it is required, whole days written as <n>d", file=sys.stderr)
    sys.exit(2)
ceiling = int(m.group(1))

errors = 0
charts = 0

for path in sorted(glob.glob(os.path.join(root, "chart", "*", "chart.yaml"))):
    rel = os.path.relpath(path, root)
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except yaml.YAMLError as exc:
        print(f"::error file={rel}::compat decision (Req 4.8): not valid YAML: {exc}")
        errors += 1
        continue
    compat = doc.get("compat")
    # Req 4.5, the trigger: which of the definitions this chart deploys are
    # compat variants (image/<name>/image.yaml declares variant: compat).
    deploys = doc.get("deploys") if isinstance(doc.get("deploys"), list) else []
    variants = {}
    for name in deploys:
        image = os.path.join(root, "image", str(name), "image.yaml")
        if not os.path.isfile(image):
            print(f"::error file={rel}::compat decision (Req 4.5): deploys: names {name}, but image/{name}/image.yaml does not exist")
            errors += 1
            continue
        try:
            variants[str(name)] = str((yaml.safe_load(open(image, encoding="utf-8")) or {}).get("variant", ""))
        except yaml.YAMLError as exc:
            print(f"::error file=image/{name}/image.yaml::compat decision (Req 4.5): not valid YAML: {exc}")
            errors += 1
    compat_deployed = sorted(n for n, v in variants.items() if v == "compat")
    if compat is None:
        for name in compat_deployed:
            print(f"::error file={rel}::compat decision (Req 4.5): deploys: names the compat variant {name} but records no decision for it; add a compat: block (variant, reason, issue, decided_at, review_by)")
            errors += 1
        continue
    charts += 1
    if not isinstance(compat, dict):
        print(f"::error file={rel}::compat decision (Req 4.5): compat: must be a mapping")
        errors += 1
        continue
    named = str(compat.get("variant", ""))
    if named not in variants:
        print(f"::error file={rel}::compat decision (Req 4.5): compat.variant names {named or '(nothing)'}, which deploys: does not list")
        errors += 1
        continue
    if variants[named] != "compat":
        print(f"::error file={rel}::compat decision (Req 4.5): compat.variant names {named}, which is not a compat variant (image/{named}/image.yaml declares variant: {variants[named] or '(none)'})")
        errors += 1
        continue
    for name in compat_deployed:
        if name != named:
            print(f"::error file={rel}::compat decision (Req 4.5): deploys: names the compat variant {name} but the decision is about {named}; one block decides one variant")
            errors += 1
    review = as_day(compat.get("review_by")) if compat.get("review_by") is not None else None
    decided = as_day(compat.get("decided_at")) if compat.get("decided_at") is not None else None
    if review is None:
        print(f"::error file={rel}::compat decision (Req 4.8): review_by is missing or not a YYYY-MM-DD date, so the decision can never be revisited")
        errors += 1
        continue
    if decided is None:
        print(f"::error file={rel}::compat decision (Req 4.5): decided_at is missing or not a YYYY-MM-DD date, so the clock has no start")
        errors += 1
        continue
    if decided > today:
        print(f"::error file={rel}::compat decision (Req 4.8): decided_at {decided} is after today {today}; a decision is dated the day it is made")
        errors += 1
        continue
    if review < decided:
        print(f"::error file={rel}::compat decision (Req 4.8): review_by {review} is before decided_at {decided}, a clock running backwards")
        errors += 1
        continue
    if (review - decided).days > ceiling:
        print(f"::error file={rel}::compat decision (Req 4.8): review_by {review} is more than {ceiling} days after decided_at {decided} (compat_ceiling); a lapse clears only with a dated re-decision, a new decided_at")
        errors += 1
        continue
    was = base_dates(rel) if base else None
    if was is not None and review != was[0] and not decided > was[1]:
        how = f"stayed {decided}" if decided == was[1] else f"{decided} is not later than the base's {was[1]}"
        print(f"::error file={rel}::compat decision (Req 4.8): review_by moved from {was[0]} to {review} but decided_at {how}; record a new decision (a later decided_at)")
        errors += 1
        continue
    if review < today:
        print(f"::error file={rel}::compat decision (Req 4.8): review_by {review} has passed (today {today}); record a dated re-decision (a new decided_at and review_by) or retire the variant")
        errors += 1
        continue
    print(f"lint-compat: {rel}: compat decision decided {decided}, review by {review} ({(review - today).days} day(s) ahead)")

if errors:
    print(f"lint-compat: {errors} problem(s)")
    sys.exit(1)
print(f"lint-compat: {charts} compat decision(s), every review-by date ahead, every deployed compat variant decided")
PY
