#!/usr/bin/env bash
# lint-vex-append.sh <base-root> [root]
#
# A published VEX claim is never changed or dropped (Req 6.22; requirements
# check, finding F23 as the owner amended it on 2026-12-01: the claim is
# frozen, the version may move). base-root holds triage/vex/ as the base of a
# pull request or of a push to main has it; root is the head, this repository
# by default. The files are the ones compile-vex.sh compiles: every *.json of
# the directory itself, dotfiles excluded.
#
# A claim is one (statement, product):
#   - the vulnerability, the status, the justification and every other field of
#     the statement and of the product, except status_notes and
#     impact_statement (free text, which may follow a version bump);
#   - the effective timestamp: the statement's, else the document's, compared
#     as an instant (one that is not RFC 3339 is compared as it is written);
#   - the product's purl without its version. Whether there is a version is
#     part of the claim, because dropping it widens the claim to every build;
#     which version is not (lint-vex-product.sh holds it to a published tag,
#     Req 6.20). An empty version (app@) is none, as compile-vex.sh reads it;
#   - the product's subcomponents, as a set.
#
#   A1. Every claim of the base is in the head's file of the same name, as
#       often as in the base.
#
# Each violation is one '::error file=<path>::lint-vex-append: ...' line naming
# the CVE, the product and what changed or is missing. A deleted file is one
# line naming every claim it lost. Exit 0 with one summary line (a base without
# triage/vex/ has no claim to lose); 1 on any violation, or on a head file that
# cannot be read as an OpenVEX document with a statements list (a duplicate key
# included); 2 when there is nothing to compare: a usage error, or a base
# triage/vex/ or a base file that cannot be read.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

if [ $# -lt 1 ] || [ $# -gt 2 ] || [ -z "$1" ]; then
  echo "::error::lint-vex-append: usage: lint-vex-append.sh <base-root> [root]" >&2
  exit 2
fi
if [ ! -d "$1" ]; then
  echo "::error::lint-vex-append: base-root $1 is not a directory, so there is nothing to compare against" >&2
  exit 2
fi

python3 - "$1" "${2:-$HERE/..}" <<'PY'
import datetime, json, os, re, sys

base_root, head_root = sys.argv[1:3]
LANE = "triage/vex"
FREE = ("status_notes", "impact_statement")
ADVICE = "a published claim stays as it is; append a new statement with a later timestamp instead"
RFC3339 = re.compile(r"([0-9]{4}-[0-9]{2}-[0-9]{2})[Tt]([0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.([0-9]+))?([Zz]|[+-][0-9]{2}:[0-9]{2})")


def shown(value):
    """Text for one output line: control and non-ASCII characters escaped."""
    return json.dumps(str(value))[1:-1]


def canonical(value):
    return json.dumps(value, sort_keys=True)


def instant(stamp):
    """A timestamp as a comparable text: the point in time to its last digit,
    or, if it is not RFC 3339, the value as written."""
    m = RFC3339.fullmatch(stamp) if isinstance(stamp, str) else None
    if m:
        day, clock, fraction, zone = m.groups()
        try:
            when = datetime.datetime.fromisoformat(f"{day}T{clock}{'+00:00' if zone in 'Zz' else zone}")
            return f"{when.astimezone(datetime.timezone.utc).isoformat()} .{(fraction or '').rstrip('0')}"
        except (ValueError, OverflowError):
            pass
    return canonical(stamp)


def without_version(pid):
    """(purl without its version, whether it has one). The version is peeled
    from the right, as lint-vex-product.sh does: '@' occurs in qualifiers too."""
    if not isinstance(pid, str) or not pid.startswith("pkg:"):
        return canonical(pid), False
    path = re.split(r"[?#]", pid, maxsplit=1)[0]
    cut = path.rfind("@")
    if cut < path.rfind("/"):  # no '@', or one in the namespace
        return pid, False
    return path[:cut] + pid[len(path):], cut + 1 < len(path)


class Claim:
    def __init__(self, doc, st, product):
        vuln = st.get("vulnerability")
        self.cve = vuln.get("name") if isinstance(vuln, dict) else vuln
        self.product = product.get("@id")
        purl, versioned = without_version(self.product)
        self.name = purl.split("?")[0]
        own = st.get("timestamp")
        self.parts = {k: canonical(v) for k, v in st.items() if k != "products" and k not in FREE}
        self.parts["timestamp"] = instant(doc.get("timestamp") if own is None else own)
        self.parts.update({f"product {k}": canonical(v) for k, v in product.items()
                           if k not in ("@id", "subcomponents") and k not in FREE})
        self.parts["product @id"] = purl
        self.parts["product version, present or absent"] = str(versioned)
        self.parts["subcomponents"] = canonical(sorted({canonical(s) for s in product.get("subcomponents") or []}))

    def __str__(self):
        return f"{shown(self.cve)} about {shown(self.product)}"

    def changes(self, other):
        return sorted(k for k in self.parts.keys() | other.parts.keys() if self.parts.get(k) != other.parts.get(k))


def unique(pairs):
    out = {}
    for k, v in pairs:
        if k in out:
            raise ValueError(f"duplicate key '{k}'")
        out[k] = v
    return out


def maps(value, what):
    """A list of maps; an absent one is empty."""
    if value is None:
        return []
    if not isinstance(value, list) or not all(isinstance(v, dict) for v in value):
        raise ValueError(f"{what} is not a list of maps")
    return value


def claims(path):
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh, object_pairs_hook=unique)
    if not isinstance(doc, dict) or doc.get("statements") is None:
        raise ValueError("no statements list")
    found = []
    for st in maps(doc["statements"], "statements"):
        for product in maps(st.get("products"), "products"):
            maps(product.get("subcomponents"), "subcomponents")
            found.append(Claim(doc, st, product))
    return found


def read(root):
    """File name to its claims, and file name to why it cannot be read."""
    lane = os.path.join(root, LANE)
    good, bad = {}, {}
    names = sorted(os.listdir(lane)) if os.path.lexists(lane) else []
    for name in names:
        if name.startswith(".") or not name.endswith(".json"):
            continue
        try:
            good[name] = claims(os.path.join(lane, name))
        except (OSError, ValueError, RecursionError) as e:
            bad[name] = f"cannot be read as an OpenVEX document with a statements list: {shown(e)}"
    return good, bad


try:
    base, unreadable = read(base_root)
except OSError as e:
    print(f"::error::lint-vex-append: {LANE} of base-root {shown(base_root)} cannot be read: {shown(e)}", file=sys.stderr)
    sys.exit(2)
for name, why in unreadable.items():
    print(f"::error::lint-vex-append: base-root {shown(base_root)}: {LANE}/{shown(name)} {why}", file=sys.stderr)
if unreadable:
    sys.exit(2)

violations = 0


def err(path, msg):
    global violations
    print(f"::error file={shown(path)}::lint-vex-append: {msg}")
    violations += 1


try:
    head, unreadable = read(head_root)
except OSError as e:
    err(LANE, f"the directory cannot be read: {shown(e)}")
    sys.exit(1)
for name, why in unreadable.items():
    err(f"{LANE}/{name}", why)

# A1
for name, published in base.items():
    path = f"{LANE}/{name}"
    if name in unreadable:
        continue
    if name not in head:
        if published:
            err(path, f"the file is gone and with it {len(published)} published claim(s): "
                      f"{'; '.join(map(str, published))}; {ADVICE}")
        continue
    left = list(head[name])  # the head's claims no base claim has taken yet
    lost = []
    for claim in published:
        same = next((h for h in left if h.parts == claim.parts), None)
        if same is None:
            lost.append(claim)
        else:
            left.remove(same)
    for claim in lost:
        near = [h for h in left if h.cve == claim.cve and h.name == claim.name]
        if not near:
            err(path, f"the claim {claim} is missing; {ADVICE}")
            continue
        nearest = min(near, key=lambda h: len(claim.changes(h)))
        left.remove(nearest)
        err(path, f"the claim {claim} is changed ({', '.join(map(shown, claim.changes(nearest)))}); {ADVICE}")

if violations:
    print(f"lint-vex-append: {violations} violation(s)")
    sys.exit(1)
if not os.path.lexists(os.path.join(base_root, LANE)):
    print(f"lint-vex-append: the base has no {LANE}, so there is no published claim to keep")
else:
    print(f"lint-vex-append: {sum(map(len, base.values()))} published claim(s) in {len(base)} file(s) of the base, each still in the head")
PY
