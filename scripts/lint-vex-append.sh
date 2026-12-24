#!/usr/bin/env bash
# lint-vex-append.sh <base-root> [root]
#
# A published VEX claim is never changed or dropped (Req 6.22; requirements
# check, finding F23, the strict rule of the owner's decision of 2026-12-01: VEX
# is additive, a version bump appends a claim and leaves the old one as it is).
# base-root holds triage/vex/ as the base of a pull request or of a push to main
# has it; root is the head, this repository by default. The files are the ones
# compile-vex.sh compiles: every *.json of the directory itself, dotfiles
# excluded.
#
# A claim is one (statement, product):
#   - the vulnerability, the status, the justification and every other field of
#     the statement and of the product, status_notes and impact_statement
#     included;
#   - the statement's own timestamp, present or absent, compared as an instant
#     (RFC 3339 with an upper-case T and Z; A1 compares any other as it is
#     written). The document's never counts, because compile-vex.sh discards it;
#   - the product's purl with its version. An empty version (app@) is none, as
#     compile-vex.sh reads it;
#   - the product's subcomponents, as a set.
#
#   A1. Every claim of the base is in the head's file of the same name, as
#       often as in the base.
#   A2. Every other claim of the head is new (a further copy of a base claim
#       too) and carries its own timestamp, later than every base claim, in any
#       file, about the same CVE (the vulnerability's name trimmed, else its
#       @id, in any case) and the same product, however the purl is spelled:
#       the type in any case and the name (the last path segment, as
#       lint-vex-product.sh reads it), without version, qualifiers or subpath,
#       because compile-vex.sh drops them. A1 compares the text. A new claim
#       whose timestamp is missing or not RFC 3339 is refused; a base claim
#       with such a timestamp has no place in time, so nothing is compared with
#       it. A new claim whose UTC day is later than tomorrow is refused too,
#       because it would lock its subject until that day; a base claim dated so
#       stays as it is. Today is DHC_TODAY (a plain YYYY-MM-DD, the test seam)
#       or, without it, the UTC day of the wall clock (scripts/days.py). A head
#       claim reported as changed under A1 is not reported again.
#   A3. A base claim about a removed repository may go, and a file with its last
#       claim: the product's repository_url (decoded; given once) is in the
#       head's removed list (definition-lib's removed_pairs) and no image: line
#       of the head (published_repository) names it. It may go, not change: a
#       claim in its place is new (A2).
#   A4. A new claim (A2) at a version names a published tag (Req 6.20): one, as
#       text, that the tags: list (published_tags) of some head definition has
#       whose image: ends in the product's name, variants included. A name no
#       definition of the head publishes is not A4's (lint-vex-product.sh
#       refuses it), nor is a claim without a version. A new claim may also be
#       at the version, as text, of any base claim, in any file, about the same
#       CVE and product (as A2 reads them), so a claim at an old tag can be
#       followed at that tag. A claim of the base stays, whatever is published
#       now. Nor is a new claim at a version, unless a base claim follows it so,
#       at a floating tag (the owner's decision of 2026-12-01): one that another
#       tag of the same definition extends, with the same text after the version
#       (the suffix) and a version whose dot-separated components continue it,
#       as 13.1.7-alpine3.23 extends 13-alpine3.23 and 13.1-alpine3.23. Such a
#       claim would cover the next release behind the tag unexamined; its line
#       names the exact tags behind it, those that float nowhere.
#
# A vulnerability name or @id, a product @id or a subcomponent @id of the head
# holds no control character (0 to 31, or 127): its file is refused whole, in
# one line, published claims included. The base is read as it is.
#
# Each violation is one '::error file=<path>::lint-vex-append: ...' line naming
# the CVE, the product and what changed, is missing, is not later or is not
# published (A2 and A4 each have their line). A deleted
# file is one line naming every claim it lost that A3 does not let go. Exit 0
# with one summary line (a base where triage or triage/vex is absent has no
# claim to lose); 1 on any violation, on a head triage or triage/vex that is
# there but is no readable directory, on a head file that cannot be read as an
# OpenVEX document with a statements list (a duplicate key, a statement
# without products or a control character in an identifier included), or, with nothing else checked, on a head removed
# list removed_pairs refuses (its refusal is printed) or a head image.yaml that
# is there and cannot be read; 2 when there is nothing to compare: a usage error, a base-root or root
# that is not a directory, a DHC_TODAY that is not a plain ISO date, a base
# file that cannot be read, or a base triage or triage/vex that is there but is
# no readable directory.
#
# LINT_VEX_APPEND_NEW, when it names a file, gets the new claims (A2), one JSON
# object per line with the keys file (the name below triage/vex), cve (as A2
# reads it, in its own case), product (the @id as written), type and name (as A2
# reads the purl, "" each for an @id that is no purl), version ("" for none),
# status and justification (the statement's own, null for none). It is written
# once, when A1 and A3 have said which claims are new, whatever the verdict then
# is. The read of the published images (Req 6.73) starts from it, so that new
# has one definition.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

if [ $# -lt 1 ] || [ $# -gt 2 ] || [ -z "$1" ]; then
  echo "::error::lint-vex-append: usage: lint-vex-append.sh <base-root> [root]" >&2
  exit 2
fi
if [ ! -d "$1" ]; then
  echo "::error::lint-vex-append: base-root $1 is not a directory, so there is nothing to compare against" >&2
  exit 2
fi

ROOT="${2:-$HERE/..}"
if [ ! -d "$ROOT" ]; then
  echo "::error::lint-vex-append: root $ROOT is not a directory, so there is nothing to compare" >&2
  exit 2
fi

# A3's two lists, and A4's tags: per definition its repository, its path and its
# tags, tab-separated. A list that cannot be read is judged below, after the base
# (exit 2 goes before exit 1).
unread=""
removed=$(removed_pairs "$ROOT") || unread="the removed list is malformed"
published=""
for f in "$ROOT"/image/*/image.yaml; do
  [ -e "$f" ] || [ -L "$f" ] || continue # absent; a dangling symlink is not
  # -f first: awk may skip a directory with only a warning
  if [ ! -f "$f" ] || ! repo=$(published_repository "$f") || ! tags=$(published_tags "$f" | paste -sd '\t' -); then
    echo "::error::lint-vex-append: $f cannot be read" >&2
    unread="${unread:-a definition cannot be read}"
    continue
  fi
  published+="$repo"$'\t'"${f#"$ROOT"/}"$'\t'"$tags"$'\n'
done

python3 - "$1" "$ROOT" "$removed" "$published" "$unread" "$HERE" <<'PY'
import datetime, decimal, json, os, re, sys
from urllib.parse import unquote

sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[6])
import days

base_root, head_root, removed, published_now, unread = sys.argv[1:6]
definitions = [line.split("\t") for line in published_now.split("\n") if line]  # repository, path, tag...
GONE = {line.split("\t")[1] for line in removed.splitlines()} - {repo for repo, *_ in definitions}  # A3
LANE = "triage/vex"
ADVICE = "a published claim stays as it is; append a new statement with a later timestamp instead"
TAG = re.compile(r"([0-9]+(?:\.[0-9]+)*)(.*)", re.S)  # a tag's version and its suffix
RFC3339 = re.compile(r"([0-9]{4}-[0-9]{2}-[0-9]{2})T([0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.([0-9]+))?(Z|[+-][0-9]{2}:[0-9]{2})")


def shown(value):
    """Text for one output line: control and non-ASCII characters escaped."""
    return json.dumps(str(value))[1:-1].replace(chr(127), "\\u007f")  # json.dumps leaves 127


try:
    today = days.today(os.environ)
except ValueError as e:
    print(f"::error::lint-vex-append: {shown(e)}", file=sys.stderr)
    sys.exit(2)


def canonical(value):
    return json.dumps(value, sort_keys=True)


def instant(stamp):
    """An RFC 3339 timestamp as a comparable point in time, to its last digit:
    (the second in UTC, the fraction of it). None for anything else."""
    m = RFC3339.fullmatch(stamp) if isinstance(stamp, str) else None
    if m:
        day, clock, fraction, zone = m.groups()
        try:
            when = datetime.datetime.fromisoformat(f"{day}T{clock}{'+00:00' if zone == 'Z' else zone}")
            return when.astimezone(datetime.timezone.utc), decimal.Decimal(f"0.{fraction or 0}")
        except (ValueError, OverflowError):
            pass
    return None


def split_version(pid):
    """(purl without its version, the version, "" for none). The version is peeled
    from the right, as lint-vex-product.sh does: '@' occurs in qualifiers too."""
    if not isinstance(pid, str) or not pid.startswith("pkg:"):
        return canonical(pid), ""
    path = re.split(r"[?#]", pid, maxsplit=1)[0]
    cut = path.rfind("@")
    if cut <= path.rfind("/"):  # no '@', or one in the namespace
        return pid, ""
    return path[:cut] + pid[len(path):], path[cut + 1:]


def qualifiers(purl):
    """The (key, value) pairs of a purl, the key lower case, the value decoded."""
    pairs = [q.partition("=") for q in purl.split("#")[0].partition("?")[2].split("&")]
    return [(k.lower(), unquote(v)) for k, _, v in pairs]


def repository(pid):
    """The repository_url of a purl, decoded, as lint-vex-product.sh reads it;
    None without exactly one."""
    if not isinstance(pid, str) or not pid.startswith("pkg:"):
        return None
    found = [v for k, v in qualifiers(pid) if k == "repository_url"]
    return found[0] if len(found) == 1 else None


def same_product(purl):
    """What every spelling of a versionless purl has in common: the type and
    the name."""
    if not purl.startswith("pkg:"):  # split_version's text for no purl
        return purl
    path = re.split(r"[?#]", purl[len("pkg:"):], maxsplit=1)[0]
    return path.split("/")[0].lower(), path.split("/")[-1]


def extends(other, tag):
    """Whether the tag other continues tag: the same suffix and more version
    components, the first ones those of tag."""
    a, b = TAG.fullmatch(tag), TAG.fullmatch(other)
    if not (a and b) or a[2] != b[2]:
        return False
    mine, theirs = a[1].split("."), b[1].split(".")
    return len(theirs) > len(mine) and theirs[:len(mine)] == mine


def cve_of(vuln):
    """The vulnerability's name, else its @id, trimmed; without either, the
    vulnerability as it is."""
    for text in (vuln.get("name"), vuln.get("@id")) if isinstance(vuln, dict) else (vuln,):
        if isinstance(text, str) and text.strip():
            return text.strip()
    return canonical(vuln)


class Claim:
    def __init__(self, st, product):
        self.cve = cve_of(st.get("vulnerability"))
        self.product = product.get("@id")
        purl, self.version = split_version(self.product)
        self.name = purl.split("?")[0]
        self.may_go = repository(self.product) in GONE  # A3
        self.stamp = st.get("timestamp")  # the document's never counts
        self.instant = instant(self.stamp)
        self.subject = (self.cve.casefold(), same_product(purl))  # what A2 compares claims about
        self.status, self.justification = st.get("status"), st.get("justification")  # for LINT_VEX_APPEND_NEW
        # keyed by (where, name), so a field never takes the place of a part named here
        self.parts = {("", k): canonical(v) for k, v in st.items() if k != "products"}
        self.parts["", "timestamp"] = self.instant or canonical(self.stamp)
        self.parts.update({("product ", k): canonical(v) for k, v in product.items()
                           if k not in ("@id", "subcomponents")})
        self.parts["lint", "product @id"] = purl
        self.parts["lint", "product version"] = self.version
        self.parts["lint", "subcomponents"] = canonical(sorted({canonical(s) for s in product.get("subcomponents") or []}))

    def __str__(self):
        return f"{shown(self.cve)} about {shown(self.product)}"

    def changes(self, other):
        return sorted(name if where == "lint" else where + name for where, name in self.parts.keys() | other.parts.keys()
                      if self.parts.get((where, name)) != other.parts.get((where, name)))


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


def refuse_control(st, products):
    """Raises on a control character in an identifier of a statement."""
    vuln = st.get("vulnerability")
    texts = [("vulnerability", k, vuln.get(k)) for k in ("name", "@id")] if isinstance(vuln, dict) else [("vulnerability", "name", vuln)]
    for product in products:
        texts.append(("product", "@id", product.get("@id")))
        texts += [("subcomponent", "@id", s.get("@id")) for s in product.get("subcomponents") or []]
    for what, key, text in texts:
        if isinstance(text, str) and re.search(r"[\x00-\x1f\x7f]", text):
            raise ValueError(f"a control character in the {what} {key} {text}")


def claims(path, strict):
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh, object_pairs_hook=unique)
    if not isinstance(doc, dict) or doc.get("statements") is None:
        raise ValueError("no statements list")
    found = []
    for st in maps(doc["statements"], "statements"):
        products = maps(st.get("products"), "products")
        if not products:  # no claim to hold it by
            raise ValueError("a statement without products")
        for product in products:
            maps(product.get("subcomponents"), "subcomponents")
            found.append(Claim(st, product))
        if strict:
            refuse_control(st, products)
    return found


def read(root, strict=False):
    """File name to its claims, and file name to why it cannot be read; strict
    refuses a control character in an identifier. Only an absent directory is
    empty; one that is there and cannot be listed raises."""
    lane = root
    good, bad = {}, {}
    for part in LANE.split("/"):
        if part not in os.listdir(lane):
            return good, bad
        lane = os.path.join(lane, part)
    for name in sorted(os.listdir(lane)):
        if name.startswith(".") or not name.endswith(".json"):
            continue
        try:
            good[name] = claims(os.path.join(lane, name), strict)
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
if unread:
    print(f"lint-vex-append: {unread}; nothing else checked")
    sys.exit(1)

violations = 0


def err(path, msg):
    global violations
    print(f"::error file={shown(path)}::lint-vex-append: {msg}")
    violations += 1


try:
    head, unreadable = read(head_root, strict=True)
except OSError as e:
    err(LANE, f"the directory cannot be read: {shown(e)}")
    sys.exit(1)
for name, why in unreadable.items():
    err(f"{LANE}/{name}", why)

# A1 and A3
gone = 0  # the claims A3 let go
new = {name: list(found) for name, found in head.items()}  # the claims no base claim takes
for name, published in base.items():
    path = f"{LANE}/{name}"
    if name in unreadable:
        continue
    if name not in head:
        kept = [c for c in published if not c.may_go]
        gone += len(published) - len(kept)
        if kept:
            err(path, f"the file is gone and with it {len(kept)} published claim(s): "
                      f"{'; '.join(map(str, kept))}; {ADVICE}")
        continue
    left = new[name]
    lost = []
    for claim in published:
        same = next((h for h in left if h.parts == claim.parts), None)
        if same is not None:
            left.remove(same)
        elif claim.may_go:
            gone += 1
        else:
            lost.append(claim)
    for claim in lost:
        near = [h for h in left if h.subject[0] == claim.subject[0] and h.name == claim.name]
        if not near:
            err(path, f"the claim {claim} is missing; {ADVICE}")
            continue
        nearest = min(near, key=lambda h: len(claim.changes(h)))
        left.remove(nearest)
        err(path, f"the claim {claim} is changed ({', '.join(map(shown, claim.changes(nearest)))}); {ADVICE}")

# The new claims are known here, so LINT_VEX_APPEND_NEW's file is written here,
# whatever A2 and A4 say of them below.
if os.environ.get("LINT_VEX_APPEND_NEW"):
    with open(os.environ["LINT_VEX_APPEND_NEW"], "w", encoding="utf-8") as fh:
        for name, added in new.items():
            for claim in added:
                # a purl's (type, name); same_product's plain text, for an @id that is no purl, is neither
                kind, image = claim.subject[1] if isinstance(claim.subject[1], tuple) else ("", "")
                print(json.dumps({"file": name, "cve": claim.cve, "product": claim.product, "type": kind, "name": image,
                                  "version": claim.version, "status": claim.status,
                                  "justification": claim.justification}), file=fh)

# A2
latest = {}  # vulnerability and product to the latest base claim about them
for claim in (c for published in base.values() for c in published if c.instant):
    if claim.subject not in latest or latest[claim.subject].instant < claim.instant:
        latest[claim.subject] = claim
for name, added in new.items():
    for claim in added:
        before = latest.get(claim.subject)
        if claim.stamp is None:
            err(f"{LANE}/{name}", f"the new claim {claim} has no timestamp of its own; {ADVICE}")
        elif claim.instant is None:
            err(f"{LANE}/{name}", f"the new claim {claim} has the timestamp {shown(claim.stamp)}, which is not RFC 3339; {ADVICE}")
        elif before and claim.instant <= before.instant:
            err(f"{LANE}/{name}", f"the new claim {claim} has the timestamp {shown(claim.stamp)}, not later than the "
                                  f"published {shown(before.stamp)} of {before}; {ADVICE}")
        elif (claim.instant[0].date() - today).days > 1:
            err(f"{LANE}/{name}", f"the new claim {claim} has the timestamp {shown(claim.stamp)}, a UTC day later than "
                                  f"tomorrow (today is {today}); {ADVICE}")

# A4
followed = {(c.subject, c.version) for published in base.values() for c in published}
for name, added in new.items():
    for claim in added:
        if not claim.version or (claim.subject, claim.version) in followed:
            continue
        image = claim.subject[1][1]  # a version comes with a purl's (type, name)
        publishers = [d for d in definitions if d[0] and d[0].split("/")[-1] == image]
        tags = list(dict.fromkeys(t for _, _, *listed in publishers for t in listed if t))
        if publishers and claim.version not in tags:
            paths = ", ".join(shown(path) for _, path, *_ in publishers)
            err(f"{LANE}/{name}", f"the new claim {claim} is at the version {shown(claim.version)}, not a tag published by {paths} "
                                  f"({'tags: ' + ', '.join(map(shown, tags)) if tags else 'no tags there'}); "
                                  f"a new claim names a published tag (Req 6.20) "
                                  f"or the version of a published claim about the same CVE and product")
            continue
        exact = []  # the tags floating nowhere that a definition holding the version moves it on to
        for _, _, *listed in publishers:
            if claim.version in listed:
                exact += [t for t in listed if extends(t, claim.version) and not any(extends(u, t) for u in listed)]
        if exact:
            err(f"{LANE}/{name}", f"the new claim {claim} is at the floating tag {shown(claim.version)}, which moves on to "
                                  f"{', '.join(map(shown, dict.fromkeys(exact)))}; a new claim names an exact tag, one of those, "
                                  f"and a claim that holds for every release is written versionless, with its reason")

if violations:
    print(f"lint-vex-append: {violations} violation(s)")
    sys.exit(1)
if not os.path.lexists(os.path.join(base_root, LANE)):
    print(f"lint-vex-append: the base has no {LANE}, so there is no published claim to keep")
else:
    print(f"lint-vex-append: {sum(map(len, base.values()))} published claim(s) in {len(base)} file(s) of the base, each still in the head"
          f"{f' but {gone} about a removed repository' if gone else ''}; "
          f"{sum(map(len, new.values()))} new claim(s), each later than those it follows")
PY
