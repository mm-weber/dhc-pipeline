#!/usr/bin/env bash
# compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>
#
# Decides whether today's scan report of a platform manifest has to be
# attested, or the attested one is kept (Req 6.42 as amended 2026-12-21; track
# attest-on-change_20261218, FR-2). Both files are bare vuln predicates
# (https://cosign.sigstore.dev/attestation/vuln/v1). A newer scanner or
# database version alone is no change (the owner's answer of 2026-12-21), so
# an ordinary day signs nothing again.
# The findings, reported and suppressed, are compared whole; their order is no
# change.
# With equal findings the age decides: today's UTC day minus the UTC day of the
# attested .metadata.scanFinishedOn, in whole calendar days. At or above the
# maximum age is a change; so is a scan time that is in the future, missing or
# no RFC 3339 time with an offset. Today is DHC_TODAY (a plain YYYY-MM-DD, the
# test seam) or, without it, the UTC day of the wall clock (scripts/days.py).
# Exit 0: unchanged, prints "unchanged". Exit 1: changed, prints
# "changed: <reason>". Exit 2: usage, a missing argument or file, a maximum age
# that is not digits only, a predicate that cannot be read or has no scan
# result, a DHC_TODAY that is not a plain ISO date, an age that could not be
# computed.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ "$#" -eq 3 ] || { echo "::error::compare-scan-reports: usage: compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>" >&2; exit 2; }
[[ "$3" =~ ^[0-9]+$ ]] || { echo "::error::compare-scan-reports: maximum age '$3' is not a whole number of days" >&2; exit 2; }
for file in "$1" "$2"; do
  [ -f "$file" ] || { echo "::error::compare-scan-reports: predicate '$file' does not exist" >&2; exit 2; }
done

# findings <predicate.json>: one line per finding, sorted, duplicates kept.
# Slurped, because jq answers an empty file with no output and exit 0.
findings() {
  jq -cs '
    def fields: [.VulnerabilityID, .PkgName, .PkgIdentifier.PURL, .InstalledVersion, .FixedVersion, .Severity];
    # Trivy omits an empty list; any other type is damage, not "no findings".
    def items: if . == null then empty elif type == "array" then .[] else error("a \(type) where a list belongs") end;
    if length == 1 and (.[0].scanner.result | type) == "object" then .[0].scanner.result
    else error("no single predicate with an object at .scanner.result") end
    | .Results | items
    | .Target as $target
    | (.Vulnerabilities | items | [$target, "reported"] + fields),
      (.ExperimentalModifiedFindings | items
        | [$target, "suppressed"] + (.Finding | fields) + [.Status, .Source, .Statement])
  ' < "$1" | LC_ALL=C sort \
    || { echo "::error::compare-scan-reports: predicate '$1' cannot be read as a scan report" >&2; return 2; }
}
attested=$(findings "$1") || exit 2
today=$(findings "$2") || exit 2

if [ "$attested" != "$today" ]; then
  # grep counts the findings only: an empty list still is one empty line.
  new=$(LC_ALL=C comm -13 <(printf '%s\n' "$attested") <(printf '%s\n' "$today") | grep -c .)
  gone=$(LC_ALL=C comm -23 <(printf '%s\n' "$attested") <(printf '%s\n' "$today") | grep -c .)
  echo "changed: findings, $new new and $gone gone"
  exit 1
fi

# Prints the reason the age is a change, or "kept".
age=$(python3 - "$HERE" "$1" "$3" <<'PY'
import datetime, json, os, re, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days

RFC3339 = re.compile(r"([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})")


def utc_day(stamp):
    """The UTC day of an RFC 3339 time, or None when it is not one."""
    match = RFC3339.fullmatch(stamp) if isinstance(stamp, str) else None
    if not match:
        return None
    # The fraction is cut: not every Python parses nine digits.
    try:
        instant = datetime.datetime.fromisoformat(match[1] + match[2].replace("Z", "+00:00"))
        return instant.astimezone(datetime.timezone.utc).date()
    except (ValueError, OverflowError):
        return None


try:
    today = days.today(os.environ)
except ValueError as e:
    print(f"::error::compare-scan-reports: {e}", file=sys.stderr)
    sys.exit(2)
maximum = int(sys.argv[3])
with open(sys.argv[2], encoding="utf-8") as f:
    metadata = json.load(f).get("metadata")
stamp = metadata.get("scanFinishedOn") if isinstance(metadata, dict) else None
day = utc_day(stamp)
if stamp is None:
    print("the attested report has no scan time")
elif day is None:
    print(f"the attested scan time {json.dumps(stamp)} is no RFC 3339 time with an offset")
elif day > today:
    print(f"the attested scan day {day} is in the future, today is {today}")
elif (today - day).days >= maximum:
    print(f"attested {(today - day).days} day(s) ago on {day}, the maximum is {maximum}")
else:
    print("kept")
PY
) && [ -n "$age" ] || { echo "::error::compare-scan-reports: the age of '$1' could not be computed" >&2; exit 2; }
if [ "$age" != kept ]; then
  echo "changed: age, $age"
  exit 1
fi
echo "unchanged"
