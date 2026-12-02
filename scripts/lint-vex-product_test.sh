#!/usr/bin/env bash
# Tests for scripts/lint-vex-product.sh — self-contained sandbox, no network.
#
# A VEX statement whose product identifier is wrong raises no error anywhere. It
# simply never matches: the finding stays, the statement is inert, and nothing
# says why. This repo spent a full day on exactly that — two not_affected
# statements that had never suppressed anything on the PR gate.
#
# The gate cannot close that gap by itself. It infers coverage from "did a
# finding disappear", which cannot tell a correct statement from an inert one,
# and it strips the repository_url qualifier before scanning because the
# throwaway local registry it pushes to has a different host. With that
# qualifier stripped the gate still catches a wrong image name, a near-miss
# name, a wrong purl type and a wrong subcomponent — and nothing whatsoever
# about the registry host. This lint is the only check left on it, by exact
# string comparison rather than inference.
#
# Exit contract, pinned exactly — an absent implementation exits 127, so no
# error-case assertion here may be satisfied by "command not found":
#   0 — every product identifier checks out, and the run names what it checked
#       (a lint that globs nothing must not be indistinguishable from a pass)
#   1 — at least one violation, each emitted as a
#       ::error file=<repo-relative path>:: annotation, quoting both the value
#       found and the value expected
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-vex-product.sh"
FAILURES=0

# shellcheck disable=SC2001  # sed indents every line of the captured output;
# the parameter-expansion form shellcheck suggests replaces one substring, not
# every line start.
run_case() { # name, expected_exit, expect_substring(optional) — sandbox in $SB
  local name="$1" expected="$2" substr="${3:-}"
  local out rc
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

# shellcheck disable=SC2001  # as above
refute_case() { # name, expected_exit, forbidden_substring
  local name="$1" expected="$2" substr="$3"
  local out rc
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then
    echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if grep -qF "$substr" <<<"$out"; then
    echo "FAIL $name: output should not contain '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

# Two definitions, so a statement can name the wrong one of a pair that both
# exist — the copy-paste that no "does this image exist" check would catch.
NOTES=""   # per-case override for status_notes; see stmt_status
STAMP=""   # per-case override for a statement's own timestamp; see stmt_status

fresh() {
  NOTES=""
  STAMP=""
  SB=$(mktemp -d)
  mkdir -p "$SB/image/grafana" "$SB/image/valkey" "$SB/triage/vex"
  # The tags are what a definition publishes today. This lint does not compare
  # a claim against them: a bump appends a claim, so an older one keeps a tag
  # that is gone from here. lint-vex-append.sh holds new claims to this list.
  printf 'name: Grafana 13.1.x\nimage: ghcr.io/mm-weber/dhc/grafana\ntags:\n  - 13-alpine3.23\n  - 13.1-alpine3.23\n  - 13.1.1-alpine3.23\n' > "$SB/image/grafana/image.yaml"
  printf 'name: Valkey 9.0.x\nimage: ghcr.io/mm-weber/dhc/valkey\ntags:\n  - 9-alpine3.23\n' > "$SB/image/valkey/image.yaml"
}

# --- fixture builders -------------------------------------------------------
# Documents are assembled from parts so a case can corrupt exactly one
# identifier and leave everything else alone; a failure then names the rule
# under test and nothing else. Shapes follow triage/vex/CVE-2026-28377.openvex.json.

prod() { # product purl, [subcomponent purls…]
  # With no subcomponent argument the product carries no subcomponents key at
  # all — a whole-image claim, which is a different and much broader statement
  # than any of the recipes in triage/README.md produce.
  local purl="$1"; shift
  local subs="" s
  if [ "$#" -eq 0 ]; then printf '{"@id": "%s"}' "$purl"; return; fi
  for s in "$@"; do
    [ -z "$subs" ] || subs="$subs,"
    subs="$subs$(printf '{"@id": "%s"}' "$s")"
  done
  printf '{"@id": "%s", "subcomponents": [%s]}' "$purl" "$subs"
}

# The status decides whether the product purl must carry a version (Req 6.20 /
# 6.21), so it is a fixture parameter rather than a constant. It is spliced in
# as raw JSON — a case needs to write a status that is not a string at all —
# and an empty argument omits the key entirely.
stmt_status() { # status JSON (empty omits the key), CVE, [product JSON blobs…]
  local cve="$2" status="$1"; shift 2
  local products="" p line extra
  for p in "$@"; do
    [ -z "$products" ] || products="$products,"
    products="$products$p"
  done
  line=""
  [ -z "$status" ] || line="  \"status\": $status,"
  # justification and impact_statement belong to not_affected, action_statement
  # to affected (OpenVEX §Status Justifications). Branching keeps every fixture
  # a document a VEX consumer would accept, so a case that passes here is not
  # passing on a shape only this lint tolerates.
  # Req 6.20 (formerly 6.31): a versionless product has to say why its claim survives a version
  # change, and most fixtures here are versionless, so the default notes carry
  # that token. $NOTES replaces them for the cases that test the rule itself.
  local notes="${NOTES:-}"
  case "$status" in
    '"not_affected"')
      [ -n "$notes" ] || notes="version-independent: this image never starts the vulnerable server, which is a property of what it runs rather than of a release. Architectural analysis; see triage/LOG.md 2026-07-26."
      extra="  \"status_notes\": \"$notes\",
  \"justification\": \"vulnerable_code_not_in_execute_path\",
  \"impact_statement\": \"This image does not start the vulnerable server, so the disclosing handler is never routed or invoked.\"," ;;
    '"affected"')
      [ -n "$notes" ] || notes="version-independent: reachable from the shipped entrypoint in every release. See triage/LOG.md 2026-07-26."
      extra="  \"status_notes\": \"$notes\",
  \"action_statement\": \"Upgrade to grafana 13.1.1-alpine3.23 or later.\"," ;;
    *)
      [ -n "$notes" ] || notes="version-independent: see triage/LOG.md 2026-07-26."
      extra="  \"status_notes\": \"$notes\"," ;;
  esac
  cat <<EOF
{
  "vulnerability": { "name": "$cve" },
  "products": [$products],
$line
$extra
  "timestamp": "${STAMP:-2026-07-26T00:00:00Z}"
}
EOF
}

stmt() { # CVE, [product JSON blobs…] — the not_affected common case
  stmt_status '"not_affected"' "$@"
}

write_doc() { # file, [statement JSON blobs…]
  local f="$1"; shift
  local body="" s
  for s in "$@"; do
    [ -z "$body" ] || body="$body,"
    body="$body$s"
  done
  cat > "$f" <<EOF
{
  "@context": "https://openvex.dev/ns/v0.2.0",
  "@id": "https://openvex.dev/docs/public/vex-829bf58050a8e341525e85d8b0a36c8380434aa8295ec2951f2cc46800357863",
  "author": "dhc-pipeline triage (mm-weber)",
  "version": 1,
  "statements": [$body],
  "timestamp": "2026-07-26T00:00:00Z"
}
EOF
}

vex_status() { # status JSON, CVE, product purl, [subcomponent purls…] — the
               # one-statement, one-product case at a chosen status
  local status="$1" cve="$2" purl="$3"; shift 3
  write_doc "$SB/triage/vex/${cve}.openvex.json" \
    "$(stmt_status "$status" "$cve" "$(prod "$purl" "$@")")"
}

vex() { # CVE, product purl, [subcomponent purls…] — the one-statement,
        # one-product common case, written to triage/vex/<CVE>.openvex.json
  vex_status '"not_affected"' "$@"
}

GRAFANA_PRODUCT="pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
VALKEY_PRODUCT="pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey"
TEMPO="pkg:golang/github.com/grafana/tempo"
PROM="pkg:golang/github.com/prometheus/prometheus"
DIGEST="sha256:829bf58050a8e341525e85d8b0a36c8380434aa8295ec2951f2cc46800357863"
# The same product, versioned the two ways a real one can be: the published tag
# and the RepoDigest Trivy puts in its root component purl.
GRAFANA_TAGGED="pkg:oci/grafana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
GRAFANA_PINNED="pkg:oci/grafana@$DIGEST?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
CVE1=CVE-2026-28377
CVE2=CVE-2026-42151
CVE3=CVE-2026-59371

# --- the shapes that must pass ----------------------------------------------

# 1: the statement this repo actually ships
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "the repo's own statement shape passes" 0
# A lint whose glob is wrong passes vacuously and looks identical to a clean
# run. Naming the file it validated is what tells those two apart.
run_case "a passing run names the file it checked" 0 "triage/vex/$CVE1.openvex.json"
refute_case "a passing run emits no annotation" 0 "::error"

# 2: the lane starts empty — nothing is excused until a decision is made
fresh
run_case "empty vex lane passes" 0

# 3: and it may not exist at all yet
fresh; rmdir "$SB/triage/vex"
run_case "absent vex lane passes" 0

# 4: a root that is not there is not a clean tree. Reporting success on a path
# that holds nothing is the same invisible failure one level up.
SB="$(mktemp -d)/no-such-root"
run_case "nonexistent root fails" 1

# 5: prose in the lane is documentation, not a statement
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
printf '# how to author a statement\n' > "$SB/triage/vex/README.md"
run_case "non-json file in the lane is ignored" 0

# 6: several statements per file, several products per statement, several
# subcomponents per product — all legal OpenVEX, none of it exotic
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_PRODUCT" "$TEMPO" "$PROM")" "$(prod "$VALKEY_PRODUCT" "$TEMPO")")" \
  "$(stmt "$CVE2" "$(prod "$GRAFANA_PRODUCT" "$PROM")")"
run_case "several statements, products and subcomponents pass" 0

# --- rule 3: the registry host, the whole reason this lint exists -----------

# 7: THE case. The gate strips repository_url before scanning, so this is
# invisible everywhere else: the statement parses, names a real image, carries a
# clean subcomponent, and suppresses nothing on any registry we publish to.
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=docker.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
run_case "wrong registry host fails" 1
run_case "wrong host names the file" 1 "triage/vex/$CVE1.openvex.json"
# Both values are quoted decoded: comparing an encoded string against a decoded
# one is what makes these mismatches hard to see in the first place.
run_case "wrong host quotes the value found" 1 "docker.io/mm-weber/dhc/grafana"
run_case "wrong host quotes the value expected" 1 "ghcr.io/mm-weber/dhc/grafana"
run_case "wrong host is a GitHub annotation" 1 "::error file=triage/vex/$CVE1.openvex.json"

# 8: right host, wrong path — the org/namespace segment dropped
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fgrafana" "$TEMPO"
run_case "right host with wrong path fails" 1 "ghcr.io/mm-weber/grafana"
run_case "wrong path quotes the value expected" 1 "ghcr.io/mm-weber/dhc/grafana"

# 9: no qualifier at all. Trivy's root component purl carries one, so a product
# without it matches nothing — and the author gets no hint of that.
fresh; vex "$CVE1" "pkg:oci/grafana" "$TEMPO"
run_case "product without repository_url fails" 1 "repository_url"
run_case "missing qualifier says which value it wanted" 1 "ghcr.io/mm-weber/dhc/grafana"

# 10: present but empty is not present
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=" "$TEMPO"
run_case "empty repository_url fails" 1 "ghcr.io/mm-weber/dhc/grafana"

# 11: double-encoded — the shape you get from pasting an already-encoded value
# through a second encoder. Decodes to a literal '%2F' string, matches nothing.
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io%252Fmm-weber%252Fdhc%252Fgrafana" "$TEMPO"
run_case "double-encoded repository_url fails" 1 "ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"

# 12: percent-encoding hex is case-insensitive (RFC 3986 §6.2.2.1), so this is
# byte-for-byte the same URL and must not be flagged
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io%2fmm-weber%2fdhc%2fgrafana" "$TEMPO"
run_case "lowercase percent-encoding passes" 0

# 13: a qualifier value is percent-decoded on parse and '/' is not a delimiter
# inside one, so an unencoded value decodes to the identical URL. Non-canonical,
# not wrong — and failing it would reject statements that do suppress.
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io/mm-weber/dhc/grafana" "$TEMPO"
run_case "unencoded slashes in the qualifier pass" 0

# 14: purl qualifiers are an unordered set and repository_url is not required to
# come first or alone — a lint that string-matches '?repository_url=' breaks here
fresh; vex "$CVE1" "pkg:oci/grafana?arch=amd64&repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana&tag=13.1.1" "$TEMPO"
run_case "extra qualifiers in unexpected order pass" 0

# 15: the copy-paste between two images that both exist. Nothing about this
# statement is malformed; it is simply about a different image than it says.
fresh; vex "$CVE1" "pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
run_case "product carrying another image's repository_url fails" 1 "ghcr.io/mm-weber/dhc/valkey"
run_case "cross-image paste quotes what the statement says" 1 "ghcr.io/mm-weber/dhc/grafana"

# --- rules 1 and 2: the product purl itself ---------------------------------

# 16: a name with no definition behind it. The near-miss spelling is the point:
# it reads correct and suppresses nothing.
fresh; vex "$CVE1" "pkg:oci/graphana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgraphana" "$TEMPO"
run_case "product naming no image definition fails" 1 "image/graphana/image.yaml"

# 17: pkg:docker is a real purl type and an inert one here
fresh; vex "$CVE1" "pkg:docker/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
run_case "non-oci purl type fails" 1 "pkg:docker/grafana"
run_case "wrong type names the type required" 1 "oci"

# 18: a bare image reference where a purl belongs — the most natural thing to
# write by hand, and completely inert
fresh; vex "$CVE1" "ghcr.io/mm-weber/dhc/grafana" "$TEMPO"
run_case "a bare image reference is not a purl and fails" 1 "ghcr.io/mm-weber/dhc/grafana"
run_case "non-purl product says a purl was expected" 1 "pkg:oci/"

# 19: a digest pins this not_affected statement to one build (triage/README.md:
# "No digest in the product purl"). It suppresses until the next rebuild and
# then stops, silently — the same failure as a wrong host, just deferred.
# Whether that holds depends on the status; the status matrix is Req 6.20/6.21
# below, and this same purl under `fixed` is case 34.
fresh; vex "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "product purl carrying a digest fails" 1 "$DIGEST"

# --- rule 4: versionless subcomponents --------------------------------------

# 20: Go module versions move on every upstream rebuild, so a versioned
# subcomponent stops matching at the next bump and says nothing when it does
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO@v1.5.1-0.20260114120000-abcdef012345"
run_case "versioned subcomponent fails" 1 "$TEMPO@v1.5.1-0.20260114120000-abcdef012345"
run_case "versioned subcomponent says the version is the defect" 1 "version"
run_case "versioned subcomponent names the file" 1 "triage/vex/$CVE1.openvex.json"

# 21: a module path is not a purl
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "github.com/grafana/tempo"
run_case "subcomponent that is not a purl fails" 1 "github.com/grafana/tempo"

# 22: no subcomponents at all is a whole-image not_affected claim. Every recipe
# in triage/README.md scopes the suppression to one package; an unscoped one
# excuses the CVE everywhere in the image, which is the VEX-washing shape.
fresh; vex "$CVE1" "$GRAFANA_PRODUCT"
run_case "product with no subcomponents fails" 1 "subcomponent"

# 23: and the empty-list spelling of the same thing
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt "$CVE1" "$(printf '{"@id": "%s", "subcomponents": []}' "$GRAFANA_PRODUCT")")"
run_case "empty subcomponents list fails" 1 "subcomponent"

# --- documents that are not statements --------------------------------------

# 24: a statement with no products names nothing and suppresses nothing
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" "$(stmt "$CVE1")"
run_case "statement with no products fails" 1 "$CVE1"

# 25: a document with no statements is committed weight that excuses nothing
fresh; write_doc "$SB/triage/vex/$CVE1.openvex.json"
run_case "document with no statements fails" 1 "triage/vex/$CVE1.openvex.json"

# 26: valid json that is not OpenVEX — e.g. a Trivy report parked in the lane
fresh; printf '{"SchemaVersion": 2, "Results": []}\n' > "$SB/triage/vex/$CVE1.openvex.json"
run_case "json that is not a VEX document fails" 1 "statements"

# 27: unparseable json must be loud. Skipping it would let a statement stop
# being checked by breaking it — the one thing this lint cannot allow.
fresh; vex "$CVE2" "$GRAFANA_PRODUCT" "$PROM"
printf '{ "statements": [ \n' > "$SB/triage/vex/broken.openvex.json"
run_case "unparseable json fails" 1 "triage/vex/broken.openvex.json"
run_case "unparseable json does not stop the other files being checked" 1 "triage/vex/$CVE2.openvex.json"

# --- everything is reported, not just the first thing found -----------------

# 28: a bad product beside a good one in the same statement
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_PRODUCT" "$TEMPO")" \
                  "$(prod "pkg:oci/valkey?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fvalkey" "$TEMPO")")"
run_case "one bad product beside a good one is caught" 1 "quay.io/mm-weber/dhc/valkey"

# 29: a bad statement beside a good one in the same file. With several
# statements per file, naming only the file leaves the reader to guess which.
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_PRODUCT" "$TEMPO")")" \
  "$(stmt "$CVE2" "$(prod "pkg:oci/grafana?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM")")"
run_case "the offending statement is named by its CVE" 1 "$CVE2"

# 30: a bad file beside a good one
fresh
vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
vex "$CVE2" "pkg:oci/grafana?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM"
run_case "a bad file beside a good one fails" 1 "triage/vex/$CVE2.openvex.json"

# 31: two different defects in one product — an implementation that stops at the
# first sends the author round the loop twice
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO@v1.5.1"
run_case "the product defect is reported" 1 "quay.io/mm-weber/dhc/grafana"
run_case "the subcomponent defect is reported in the same run" 1 "$TEMPO@v1.5.1"

# --- Req 6.20 / 6.21: a source version is a tag ------------------------------
#
# Source is not what a scanner sees. scripts/compile-vex.sh renders these
# documents per build, replacing the product version with the digest of the
# image being scanned (6.29) and dropping any statement whose tag is not a tag
# of that build (6.30). So in source the version is a *scope*, not an
# identifier, and only a published tag can be one:
#
#   a tag            the claim is about that release. fixed must carry one
#                    (6.21), since a remedy is always about particular versions.
#                    Any tag-shaped version passes here: VEX is additive, a bump
#                    appends a claim and leaves the old one at its own tag, so
#                    the tree alone cannot say whether a tag was published.
#                    scripts/lint-vex-append.sh asks that of new claims, against
#                    the base (owner's decision of 2026-12-01, finding F23).
#   no version       the claim holds for every build of that image.
#   a digest         rejected (6.20). It is unreviewable, and it goes stale at
#                    the next rebuild of the same release.
#   no possible tag  rejected (6.20). No release can ever be published under it.
#
# Measured, and the reason the rule changed: a tag-versioned product suppresses
# nothing at all when handed to Trivy directly, because Trivy builds the product
# identifier from the RepoDigest. Compilation is what closes that, and it can
# only look up a tag.
#
# The version is what follows '@' before any '?qualifiers' or '#subpath'.

# 32: the new rule. A fixed statement with no version excuses the finding on
# images that do not have the fix.
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_PRODUCT" "$PROM"
run_case "fixed with a versionless product fails" 1
run_case "versionless fixed product is reported under Req 6.20" 1 "Req 6.20"
run_case "versionless fixed product quotes the product" 1 "$GRAFANA_PRODUCT"
run_case "versionless fixed product names the status that requires a version" 1 "fixed"
run_case "versionless fixed product says a version is what is missing" 1 "version"
# The author needs the reason, not the rule: what is still pullable is what
# makes a versionless fixed claim false.
run_case "versionless fixed product says why: an older tag stays pullable" 1 "registry"
run_case "versionless fixed product names the file" 1 "triage/vex/$CVE1.openvex.json"
run_case "versionless fixed product is a GitHub annotation" 1 "::error file=triage/vex/$CVE1.openvex.json"

# 33: with the published tag it is exactly the claim the author means to make
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_TAGGED" "$PROM"
run_case "fixed with a tag-shaped version passes" 0
refute_case "a versioned fixed product emits no annotation" 0 "::error"
run_case "a passing fixed run names the file it checked" 0 "triage/vex/$CVE1.openvex.json"

# 34: a digest in source is now the defect. The compiler puts the digest in;
# an author writing one by hand pins a build nobody can look up and that is
# stale the next time the same release is rebuilt.
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "fixed with a digest-shaped version fails" 1
run_case "a digest in source is reported under Req 6.20" 1 "Req 6.20"
run_case "the digest defect quotes the version found" 1 "$DIGEST"
run_case "the digest defect says a tag is expected" 1 "tag"
run_case "the digest defect says where a digest belongs" 1 "A digest belongs in compiler output"

# 35: the inverse of the old rule. Scoping a not_affected to the release it was
# argued about is now the point — it is what stops the claim outliving that
# release (review finding 2.4), and the compiler drops it on any other build.
fresh; vex "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
run_case "not_affected scoped to a published tag passes" 0
refute_case "a tag-scoped not_affected emits no annotation" 0 "::error"

# 35b: a tag this definition no longer publishes. A published claim stays as it
# is when the version moves on, and this lint sees only the tree, so it cannot
# tell an old release from one that never was. lint-vex-append.sh refuses the
# second on a new claim, against the base.
GRAFANA_OLD="pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
fresh; vex "$CVE1" "$GRAFANA_OLD" "$TEMPO"
run_case "a not_affected claim at a tag no longer published passes" 0
refute_case "a tag no longer published emits no annotation" 0 "::error"
run_case "the run still names the file with the older tag" 0 "triage/vex/$CVE1.openvex.json"
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_OLD" "$PROM"
run_case "a fixed claim at a tag no longer published passes" 0

# 35c: the same for a definition that declares no tags at all
fresh
printf 'name: Grafana\nimage: ghcr.io/mm-weber/dhc/grafana\n' > "$SB/image/grafana/image.yaml"
vex "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
run_case "a tag against a definition with no tags passes" 0
refute_case "a tag against a definition with no tags emits no annotation" 0 "::error"
# a digest is no better for that, and gets the diagnosis of a digest
vex "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "a digest against a definition with no tags still fails" 1 "Req 6.20"
run_case "and is told where a digest belongs" 1 "A digest belongs in compiler output"

# 35d: the shape a bump leaves behind: the old claim untouched, the new one
# appended beside it, same CVE, same document.
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_OLD" "$TEMPO")")" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO")")"
run_case "an old claim with the bump's claim appended passes" 0
refute_case "the appended shape emits no annotation" 0 "::error"

# 35e: an older tag excuses nothing but itself; the other rules still run
fresh; vex "$CVE1" "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
run_case "an older tag's repository_url is still checked" 1 "quay.io/mm-weber/dhc/grafana"
refute_case "an older tag with a wrong host is not a version defect" 1 "Req 6.20"
fresh; vex "$CVE1" "$GRAFANA_OLD"
run_case "an older tag with no subcomponents still fails" 1 "Req 6.19"
refute_case "an older tag with no subcomponents is not a version defect" 1 "Req 6.20"
fresh; vex_status '"affected"' "$CVE1" "$GRAFANA_OLD" "$TEMPO"
run_case "an older tag on a hand-authored affected still fails" 1 "Req 6.39"
refute_case "an older tag on an affected is not a version defect" 1 "Req 6.20"

# 35f: the whole grammar of a tag passes: [A-Za-z0-9_][A-Za-z0-9_.-]{0,127}
TAG128="$(printf 'a%.0s' {1..128})"
for tag in 0 _ _13.0.4 V13.0.4_RC-1 13.0.4--alpine..3 "$TAG128"; do
  fresh; vex "$CVE1" "pkg:oci/grafana@$tag?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
  run_case "a tag-shaped version passes (${tag:0:24}, ${#tag} characters)" 0
done

# 35g: a version no registry would take as a tag can never have been published,
# and that much the tree alone does say. Req 6.20, and the message says what a
# source version is.
for tag in 13.1.1:alpine3.23 13.1.1/alpine3.23 13.1.1%3Aalpine3.23 13.1.1+alpine3.23 \
           .13.1.1 -13.1.1 "13.1.1 alpine3.23" "${TAG128}a"; do
  fresh; vex "$CVE1" "pkg:oci/grafana@$tag?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
  run_case "no possible tag fails (${tag:0:24}, ${#tag} characters)" 1 "Req 6.20"
  run_case "it is quoted (${tag:0:24}, ${#tag} characters)" 1 "pins version '$tag'"
  run_case "and told what a version is (${tag:0:24}, ${#tag} characters)" 1 "a source version is a tag"
done
# an encoded digest is a digest, whatever its spelling
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/grafana@${DIGEST/:/%3A}?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM"
run_case "a percent-encoded digest fails" 1 "Req 6.20"

# 36: and versionless it is the shape this repo ships
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
refute_case "not_affected with a versionless product is not reported" 0 "::error"

# --- Req 6.20 (formerly 6.31): versionless is an argument, not a default ------
#
# Compilation made scope meaningful and immediately made the default wrong.
# A versionless product claims every build of the image, forever, so a
# structural argument written about 13.0.4 keeps excusing the CVE on a 14.0
# nobody examined — demonstrated on the live lane, where compiling for a
# hypothetical 14.0.0 kept a statement argued in July 2026.
#
# Neither scope is right for both kinds of not_affected. "This image never
# starts a Prometheus server" is as true of 14.0 as of 13.0.4; "this build does
# not reach the symbol" rests on what this release links. Left to a default
# every statement drifts versionless, since that suppresses most and costs
# least to write, so the note is what turns it back into a decision.

# 38: versionless with notes that argue nothing about versions
fresh; NOTES="Architectural analysis of the shipped entrypoint; see triage/LOG.md 2026-07-26."
vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "versionless without a version-independence note fails" 1
run_case "it is reported under Req 6.20" 1 "Req 6.20"
run_case "the message quotes the product" 1 "$GRAFANA_PRODUCT"
run_case "the message says what to write" 1 "version-independent:"
# The author needs the reason, not the rule: what a versionless claim covers is
# every future release, which is what makes an undefended one dangerous.
run_case "the message says why: it covers releases nobody examined" 1 "every"
run_case "the message names the file" 1 "triage/vex/$CVE1.openvex.json"

# 39: with the note it is the claim the author means to make
fresh; vex "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "versionless with a version-independence note passes" 0
refute_case "a defended versionless claim emits no annotation" 0 "::error"

# 40: a tag-scoped claim needs no note — its scope already says what it covers,
#     and requiring one would be busywork on the safer of the two forms.
fresh; NOTES="Architectural analysis of the shipped entrypoint; see triage/LOG.md 2026-07-26."
vex "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
run_case "a tag-scoped claim needs no note" 0

# 41: no status_notes key at all is the same defect, not a different one
fresh
write_doc "$SB/triage/vex/$CVE1.openvex.json" "$(cat <<EOF
{
  "vulnerability": { "name": "$CVE1" },
  "products": [$(prod "$GRAFANA_PRODUCT" "$TEMPO")],
  "status": "not_affected",
  "justification": "vulnerable_code_not_in_execute_path",
  "timestamp": "2026-07-26T00:00:00Z"
}
EOF
)"
run_case "versionless with no status_notes at all fails" 1 "Req 6.20"

# 37: the version rule no longer depends on the status at all. What a version
# may be is a property of the source format — compilation looks a tag up
# against the build regardless of what the statement claims. Only 6.21's
# "fixed must carry one" is status-dependent.
fresh; vex_status '"under_investigation"' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "a digest fails on a status other than fixed too" 1 "Req 6.20"
# Since task 10.2 the hand-authored lane holds only not_affected and fixed
# (Req 6.39): accepted risk and transfers are exceptions under
# triage/accepted-risk/ and compile to affected; under_investigation is what
# the compiler derives from the attested report. Any other source status is a
# decision written in the wrong lane, and the lint names the statement.
fresh; vex_status '"affected"' "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
run_case "a hand-authored affected fails, naming the statement" 1 "Req 6.39"
run_case "and names the CVE"                                   1 "$CVE1"
fresh; vex_status '"affected"' "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "affected with a versionless product fails too" 1 "Req 6.39"
fresh; vex_status '"under_investigation"' "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
run_case "a hand-authored under_investigation fails" 1 "Req 6.39"
fresh; vex_status '"not_affected"' "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
refute_case "not_affected is still the hand-authored lane" 0 "Req 6.39"

# 38: OpenVEX makes status required, so a statement without one is already
# broken — it must not be broken into a free pass for a pinned product
fresh; vex_status "" "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "a statement with no status fails on a versioned product" 1 "Req 6.20"
fresh; vex_status "" "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "a statement with no status is not in the hand-authored lane either" 1 "Req 6.39"

# 39: present but empty is not present
fresh; vex_status '""' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "an empty status fails on a versioned product" 1 "Req 6.20"
fresh; vex_status '""' "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "an empty status fails the same way" 1 "Req 6.39"

# 40: and neither is a status that is not a string. jq hands a stringified
# array or object to any comparison that assumed one, and an object whose
# rendering merely contains the word is not the fixed label.
fresh; vex_status '["fixed"]' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "an array status is not the fixed label" 1 "Req 6.20"
fresh; vex_status '{"label": "fixed"}' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "an object status that merely contains fixed is not the fixed label" 1 "Req 6.20"
fresh; vex_status 'null' "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "a null status is not in the hand-authored lane" 1 "Req 6.39"

# 41: OpenVEX status labels are a closed set of lower-case strings (spec,
# Status Labels), so "Fixed" is not the fixed label: no consumer reads it as
# one, and a lint that did would bless a document that suppresses nothing.
# Compared case-sensitively — unlike the purl type above, which purl itself
# declares case-insensitive.
fresh; vex_status '"Fixed"' "$CVE1" "$GRAFANA_PINNED" "$TEMPO"
run_case "a status differing only in case is not the fixed label" 1 "Req 6.20"
fresh; vex_status '"FIXED"' "$CVE1" "$GRAFANA_PRODUCT" "$TEMPO"
run_case "an upper-case status is not a hand-authored label either" 1 "Req 6.39"

# 42: '@' delimits the version only before the qualifiers; inside a qualifier
# value it is an ordinary character. A fixed product whose only '@' sits there
# is still versionless, and a not_affected one still clean.
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana&tag=13.1.1@sha256" "$PROM"
run_case "an '@' inside a qualifier value is not a product version" 1 "Req 6.20"
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana&tag=13.1.1@sha256" "$TEMPO"
run_case "an '@' inside a qualifier leaves a not_affected product clean" 0

# 43: an empty version component is no version — purl reads 'name@' unversioned
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/grafana@?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM"
run_case "a fixed product with an empty version component fails" 1 "Req 6.20"

# --- making one rule conditional must not make the others conditional -------

# 44: a fixed statement is checked exactly as hard as any other
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/grafana@13.1.1-alpine3.23?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM"
run_case "a fixed statement's repository_url is still checked" 1 "quay.io/mm-weber/dhc/grafana"
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_TAGGED" "$TEMPO@v1.5.1"
run_case "a fixed statement's subcomponent version is still checked" 1 "$TEMPO@v1.5.1"
fresh; vex_status '"fixed"' "$CVE1" "pkg:docker/grafana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" "$PROM"
run_case "a fixed statement with a non-oci purl type still fails" 1 "pkg:docker/grafana"
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/graphana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgraphana" "$PROM"
run_case "a fixed statement naming no image definition still fails" 1 "image/graphana/image.yaml"
fresh; vex_status '"fixed"' "$CVE1" "$GRAFANA_TAGGED"
run_case "a fixed statement with no subcomponents still fails" 1 "subcomponent"

# 45: the missing version and the missing definition are both the author's to
# fix; stopping at the first sends them round the loop twice
fresh; vex_status '"fixed"' "$CVE1" "pkg:oci/graphana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgraphana" "$PROM"
run_case "a versionless fixed product with no definition reports the version" 1 "Req 6.20"
run_case "a versionless fixed product with no definition reports both defects" 1 "image/graphana/image.yaml"

# 46: but an identifier that is not a purl at all gets one diagnosis, not two.
# "Add a version" is noise when the whole shape is wrong.
fresh; vex_status '"fixed"' "$CVE1" "ghcr.io/mm-weber/dhc/grafana:13.1.1-alpine3.23" "$PROM"
run_case "a fixed statement with a bare image reference fails" 1 "not a package URL"
refute_case "a non-purl fixed product is not also reported as versionless" 1 "Req 6.20"

# --- mixed statuses in one document -----------------------------------------

# 47: both rules fire in one run, each naming its own statement, and the clean
# statement beside them is left alone
fresh
write_doc "$SB/triage/vex/mixed.openvex.json" \
  "$(stmt_status '"fixed"' "$CVE1" "$(prod "$GRAFANA_TAGGED" "$PROM")")" \
  "$(stmt_status '"fixed"' "$CVE2" "$(prod "$GRAFANA_PRODUCT" "$PROM")")" \
  "$(stmt_status '"not_affected"' "$CVE3" "$(prod "$GRAFANA_PINNED" "$TEMPO")")"
run_case "the versionless fixed statement in a mixed file is named by its CVE" 1 "$CVE2"
run_case "the versioned not_affected statement is named in the same run" 1 "$CVE3"
run_case "a mixed-status file reports Req 6.20" 1 "Req 6.20"
run_case "a mixed-status file reports Req 6.20 in the same run" 1 "Req 6.20"
refute_case "the clean fixed statement beside them is not reported" 1 "$CVE1"

# 48: the shape Req 6.22 produces, and the reason one rule for both statuses
# cannot work. CVE-2026-42151 was not_affected against grafana 13.0.4 until the
# 13.1.1 bump moved prometheus past the fix; the earlier claim is retained
# rather than deleted, and a later fixed statement supersedes it. The retained
# claim must stay versionless and the superseding one must carry a version, in
# the same document, for the same CVE and the same image.
fresh
write_doc "$SB/triage/vex/$CVE2.openvex.json" \
  "$(stmt_status '"not_affected"' "$CVE2" "$(prod "$GRAFANA_PRODUCT" "$PROM")")" \
  "$(stmt_status '"fixed"' "$CVE2" "$(prod "$GRAFANA_TAGGED" "$PROM")")"
run_case "a superseded statement retained beside its replacement passes" 0
refute_case "the supersession shape emits no annotation" 0 "::error"
run_case "the supersession run names the file it checked" 0 "triage/vex/$CVE2.openvex.json"

# 49: a variant definition publishes under its sibling's name. image/valkey-compat/
# emits to ghcr.io/mm-weber/dhc/valkey as a `-compat` tag (docs/CONVENTIONS.md,
# "Naming"), so Trivy reads the product as `valkey` on either build and the tag
# is the only thing separating them. Resolving the purl name through the
# directory made the compat tags unwritable: the only spelling Trivy matches
# scored a Req 6.20 violation, and the spelling that satisfied the lint —
# `pkg:oci/valkey-compat` — is one compilation stamps into a product that
# matches nothing.
compat() { # add the variant definition beside the runtime one
  mkdir -p "$SB/image/valkey-compat"
  printf 'name: Valkey compat 9.1.x\nimage: ghcr.io/mm-weber/dhc/valkey\ntags:\n  - 9-alpine3.23-compat\n  - 9.1.1-alpine3.23-compat\n' > "$SB/image/valkey-compat/image.yaml"
}
VALKEY_COMPAT_TAGGED="pkg:oci/valkey@9.1.1-alpine3.23-compat?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey"

fresh; compat
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt_status '"fixed"' "$CVE1" "$(prod "$VALKEY_COMPAT_TAGGED" "$PROM")")"
run_case "a variant's published tag is a valid scope" 0
refute_case "the variant tag emits no annotation" 0 "::error"

# 50: the runtime sibling's tags stay valid under the same name — resolving to
# every definition that publishes the repository is a union, not a swap.
fresh; compat
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt_status '"fixed"' "$CVE1" "$(prod "pkg:oci/valkey@9-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" "$PROM")")"
run_case "the runtime sibling's tag still passes" 0

# 51: and a tag neither of them publishes today passes as well: whether it was
# ever published is asked of new claims by lint-vex-append.sh, not here.
fresh; compat
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt_status '"fixed"' "$CVE1" "$(prod "pkg:oci/valkey@9.9.9-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" "$PROM")")"
run_case "a tag no definition publishes passes here" 0
refute_case "a tag no definition publishes emits no annotation" 0 "::error"
fresh; compat
vex "$CVE1" "pkg:oci/valkey@$DIGEST?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" "$PROM"
run_case "a digest on a name two definitions publish still fails" 1 "Req 6.20"

# 52: the directory name is not a product identifier. It names a real directory,
# which is exactly why the old resolution accepted it, and Trivy never produces
# it — the statement would pass review and suppress nothing.
fresh; compat
write_doc "$SB/triage/vex/$CVE1.openvex.json" \
  "$(stmt_status '"not_affected"' "$CVE1" "$(prod "pkg:oci/valkey-compat?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" "$PROM")")"
run_case "a variant's directory name is not a product" 1 "valkey-compat"

# 53: two defects in one product identifier are two lines. Stopping at the
# version would hide the host, and the other way round.
fresh; vex "$CVE1" "pkg:oci/grafana@13.1.1:alpine3.23?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
run_case "a bad version beside a wrong host is reported" 1 "pins version '13.1.1:alpine3.23'"
run_case "a wrong host beside a bad version is reported" 1 "declares repository 'quay.io/mm-weber/dhc/grafana'"
n="$("$LINT" "$SB" 2>&1 | grep -c '^::error ')"
if [ "$n" -eq 2 ]; then echo "ok   a bad version and a wrong host are two lines"
else echo "FAIL a bad version and a wrong host are two lines: $n"; FAILURES=$((FAILURES+1)); fi

# --- Req 6.17: a control character in an identifier --------------------------
#
# No CVE name and no purl holds one (code points 0 to 31, or 127), and the lint
# cannot read one safely: code point 31 separates the fields of its records, a
# newline ends a record, and bash drops a NUL. Such a document was judged on
# strings it does not contain. It is refused whole, like an unreadable one: one
# line for the document, naming what holds the character and showing it as the
# JSON escape, never raw.
#
# The fixtures write the JSON escape ($U and four hex digits); jq decodes it.
U='\u'

refused_case() { # name, document path under $SB, holder (vulnerability, product or
                 # subcomponent), code point as four hex digits
  local name="$1" rel="$2" holder="$3" code="$4"
  local raw rc line msg n why=""
  raw=$(mktemp)
  "$LINT" "$SB" > "$raw" 2>&1; rc=$?
  line="$(LC_ALL=C grep -aF "::error file=$rel::" "$raw" | tr -d '\000')"
  n="$(LC_ALL=C grep -acF "::error" "$raw")"
  # The prefix says "VEX product identifier", so the holder is looked for after it.
  msg="${line#*(Req 6.17): }"
  if [ "$rc" -ne 1 ]; then why="exit $rc, expected 1"
  elif [ "$n" -ne 1 ]; then why="$n ::error lines, expected 1"
  elif [[ "$line" != "::error file=$rel::VEX product identifier (Req 6.17): "* ]]; then
    why="no Req 6.17 line for $rel"
  elif ! grep -qiF "control character" <<<"$msg"; then why="message does not say 'control character'"
  elif ! grep -qiF "$holder" <<<"$msg"; then why="message does not name the $holder"
  elif ! shown_escaped "$code" "$msg"; then why="message does not show the character as $U$code"
  elif [ "$(LC_ALL=C tr -dc '\000-\011\013-\037\177' < "$raw" | wc -c)" -ne 0 ]; then
    why="output holds a raw control character"
  elif LC_ALL=C grep -aqvE '^(::error |lint-vex-product: )' "$raw"; then
    why="output holds a line that is neither an annotation nor the lint's own"
  fi
  if [ -n "$why" ]; then
    echo "FAIL $name: $why"; tr -d '\000' < "$raw" | cat -v | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  else
    echo "ok   $name"
  fi
  rm -f "$raw"
}

shown_escaped() { # code point as four hex digits, text: the JSON escape, long or short
  grep -qiF "$U$1" <<<"$2" && return 0
  case "$1" in
    0009) grep -qF '\t' <<<"$2" ;;
    000a) grep -qF '\n' <<<"$2" ;;
    000d) grep -qF '\r' <<<"$2" ;;
    *) return 1 ;;
  esac
}

vuln_stmt() { # vulnerability JSON: a statement about it, everything else clean
  local s
  s="$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO")")"
  jq --argjson v "$1" '.vulnerability = $v' <<<"$s"
}

CTL="triage/vex/control.openvex.json"
REPO_Q="repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"

# 54: the documents that passed. A NUL inside the image name: bash dropped it and
# judged 'grafana', at a tag nothing publishes.
fresh
write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "pkg:oci/graf${U}0000ana@99-x?$REPO_Q" "$TEMPO")")"
refused_case "a NUL inside the image name is refused" "$CTL" product 0000

# 55: code point 31 after repository_url, so the rest of the identifier is read as
# the subcomponent count, the status and the note. A versionless not_affected
# without note and without subcomponents:
fresh; NOTES="Architectural analysis; see triage/LOG.md 2026-07-26."
write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_PRODUCT${U}001f1${U}001fnot_affected${U}001fversion-independent: no")")"
refused_case "a separator in the product hiding a missing note and subcomponents is refused" "$CTL" product 001f
# 56: and a status the lane does not hold
fresh
write_doc "$SB/$CTL" "$(stmt_status '"affected"' "$CVE1" "$(prod "$GRAFANA_TAGGED${U}001f1${U}001fnot_affected")")"
refused_case "a separator in the product hiding the status affected is refused" "$CTL" product 001f

# 57: code point 31 in the CVE name, which puts a good product where the unknown
# one belongs
fresh
write_doc "$SB/$CTL" "$(stmt "$CVE1${U}001f$GRAFANA_TAGGED${U}001f1${U}001fnot_affected" \
  "$(prod "pkg:oci/graphana@1.0?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgraphana")")"
refused_case "a separator in the CVE name hiding an unknown product is refused" "$CTL" vulnerability 001f

# 58: both ends of the range, some between, and DEL, in every identifier
for c in 0000 0001 0009 000a 000d 001b 001f 007f; do
  fresh
  write_doc "$SB/$CTL" "$(stmt "$CVE1$U$c" "$(prod "$GRAFANA_TAGGED" "$TEMPO")")"
  refused_case "$U$c in a vulnerability name is refused" "$CTL" vulnerability "$c"
  fresh
  write_doc "$SB/$CTL" "$(vuln_stmt "{\"@id\": \"$CVE1$U$c\"}")"
  refused_case "$U$c in a vulnerability @id is refused" "$CTL" vulnerability "$c"
  fresh
  write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "pkg:oci/grafana@13.1.1-alpine3.23$U$c?$REPO_Q" "$TEMPO")")"
  refused_case "$U$c in a product @id is refused" "$CTL" product "$c"
  fresh
  write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$PROM" "$TEMPO$U$c")")"
  refused_case "$U$c in a subcomponent @id is refused" "$CTL" subcomponent "$c"
done

# 59: at the very end and the very start of a string as well, where command
# substitution and a line-based reader lose a newline
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED${U}000a" "$TEMPO")")"
refused_case "a newline at the end of a product @id is refused" "$CTL" product 000a
fresh; write_doc "$SB/$CTL" "$(stmt "${U}000a$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO")")"
refused_case "a newline at the start of a vulnerability name is refused" "$CTL" vulnerability 000a
# a raw DEL byte is legal JSON
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO"$'\x7f')")"
refused_case "a DEL written raw in a subcomponent is refused" "$CTL" subcomponent 007f

# 60: the other spellings of the same identifiers: the plain strings, and an @id
# beside a clean name, which is the one the lint does not print
fresh; write_doc "$SB/$CTL" "$(vuln_stmt "\"$CVE1${U}001f\"")"
refused_case "a separator in a vulnerability given as a string is refused" "$CTL" vulnerability 001f
fresh; write_doc "$SB/$CTL" "$(vuln_stmt "{\"name\": \"$CVE1\", \"@id\": \"urn:x${U}001f\"}")"
refused_case "a separator in an @id beside a clean name is refused" "$CTL" vulnerability 001f
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "\"$GRAFANA_TAGGED${U}001f1${U}001fnot_affected\"")"
refused_case "a separator in a product given as a string is refused" "$CTL" product 001f
fresh
write_doc "$SB/$CTL" "$(stmt "$CVE1" "{\"@id\": \"$GRAFANA_TAGGED\", \"subcomponents\": [\"$TEMPO${U}001f\"]}")"
refused_case "a separator in a subcomponent given as a string is refused" "$CTL" subcomponent 001f
# a statement without products has only its vulnerability to hold one
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1${U}001f")"
refused_case "a separator in the CVE name of a statement with no products is refused" "$CTL" vulnerability 001f

# 61: one line for the document, whatever else is wrong in it: the second
# statement is read as well as the first, two offenders are still one line, and
# no other rule is judged on a document that cannot be read safely
fresh
write_doc "$SB/$CTL" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO")")" \
  "$(stmt "$CVE2" "$(prod "$GRAFANA_TAGGED" "$PROM${U}0009")")"
refused_case "a tab in the second statement is refused" "$CTL" subcomponent 0009
fresh
write_doc "$SB/$CTL" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED${U}001f" "$TEMPO")")" \
  "$(stmt "$CVE2" "$(prod "$GRAFANA_TAGGED${U}001f" "$PROM")")"
refused_case "two products with a separator are one line" "$CTL" product 001f
fresh
write_doc "$SB/$CTL" \
  "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED${U}001f" "$TEMPO")")" \
  "$(stmt "$CVE2" "$(prod "pkg:oci/grafana?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana")")"
refused_case "a separator beside other defects is one line" "$CTL" product 001f

# 62: the other files of the tree are still checked, the good and the bad
fresh; vex "$CVE1" "$GRAFANA_TAGGED" "$TEMPO"
write_doc "$SB/triage/vex/A.openvex.json" "$(stmt "$CVE2" "$(prod "$GRAFANA_TAGGED" "$PROM${U}0009")")"
refused_case "a control character beside a good file is refused" triage/vex/A.openvex.json subcomponent 0009
run_case "the good file beside it is still checked" 1 "lint-vex-product: triage/vex/$CVE1.openvex.json"
fresh; vex "$CVE1" "pkg:oci/grafana?repository_url=quay.io%2Fmm-weber%2Fdhc%2Fgrafana" "$TEMPO"
write_doc "$SB/triage/vex/A.openvex.json" "$(stmt "$CVE2" "$(prod "pkg:oci/graf${U}0000ana@99-x?$REPO_Q" "$TEMPO")")"
run_case "a control character beside a bad file is refused" 1 "::error file=triage/vex/A.openvex.json::VEX product identifier (Req 6.17)"
run_case "the bad file beside it is still reported" 1 "quay.io/mm-weber/dhc/grafana"

# 63: what is not one. Notes are prose and may span lines; an escape spelled out
# as text holds a backslash, not the character; and the neighbours of the range
# (a space, '~', U+0080) are not in it.
fresh; NOTES='version-independent: it never starts the server.\nSecond line.\r\nThird.'
write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_PRODUCT" "$TEMPO")")"
run_case "status_notes with newlines still pass" 0
refute_case "status_notes with newlines emit no annotation" 0 "::error"
for s in 'a b' 'a~b' "a${U}0080b" "a\\${U}001fb" "a\\${U}0000b" 'a\\nb'; do
  fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "$(prod "$GRAFANA_TAGGED" "$TEMPO/$s")")"
  run_case "a subcomponent spelled $s still passes" 0
  refute_case "a subcomponent spelled $s emits no annotation" 0 "::error"
done

# --- a control character in a status, in the notes, in a non-string ----------
#
# The status travels through the same records as the identifiers, so the same
# characters changed what was read: code point 31 ended the status and began the
# note, a newline ended the record, and bash dropped a NUL. A status holding one
# is no label of the lane (Req 6.39) and is shown as its JSON escape.

status_case() { # name, code point as four hex digits: the document is $SB/$CTL
  local name="$1" code="$2" raw rc line why="" pre
  pre="::error file=$CTL::VEX product identifier (Req"
  raw=$(mktemp)
  "$LINT" "$SB" > "$raw" 2>&1; rc=$?
  line="$(LC_ALL=C grep -aF "$pre 6.39): " "$raw" | tr -d '\000')"
  if [ "$rc" -ne 1 ]; then why="exit $rc, expected 1"
  elif [ -z "$line" ]; then why="no Req 6.39 line for $CTL"
  elif ! shown_escaped "$code" "$line"; then why="message does not show the character as $U$code"
  elif [ "$(LC_ALL=C tr -dc '\000-\011\013-\037\177' < "$raw" | wc -c)" -ne 0 ]; then
    why="output holds a raw control character"
  elif LC_ALL=C grep -aqvE '^(::error |lint-vex-product: )' "$raw"; then
    why="output holds a line that is neither an annotation nor the lint's own"
  elif LC_ALL=C grep -aF '::error' "$raw" | grep -qvF -e "$pre 6.39): " -e "$pre 6.20): "; then
    # 6.20 may join it: a versionless product is asked for its note either way
    why="output holds an annotation about neither the status nor the note"
  fi
  if [ -n "$why" ]; then
    echo "FAIL $name: $why"; tr -d '\000' < "$raw" | cat -v | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  else
    echo "ok   $name"
  fi
  rm -f "$raw"
}

# 64: the statuses that passed. Code point 31 forging the note of a versionless
# claim that has none, and the labels a dropped character completed:
fresh; NOTES="Architectural analysis; see triage/LOG.md 2026-07-26."
vex_status "\"not_affected${U}001fversion-independent: x\"" control "$GRAFANA_PRODUCT" "$TEMPO"
status_case "a separator in the status forging the note is refused" 001f
for c in 0000 0001 0009 000a 000d 001b 001f 007f; do
  for s in "fix$U${c}ed" "fixed$U$c" "$U${c}fixed" \
           "not_$U${c}affected" "not_affected$U$c" "$U${c}not_affected"; do
    fresh; vex_status "\"$s\"" control "$GRAFANA_TAGGED" "$TEMPO"
    status_case "status $s is refused" "$c"
  done
done
# a raw DEL byte is legal JSON
fresh; vex_status "\"fixed"$'\x7f'"\"" control "$GRAFANA_TAGGED" "$TEMPO"
status_case "a DEL written raw in a status is refused" 007f
# a whole record behind the newline is not read as one
fresh; vex_status "\"fixed${U}000aS${U}001f$CVE2${U}001f$GRAFANA_TAGGED${U}001fforged\"" control "$GRAFANA_TAGGED" "$TEMPO"
status_case "a newline in the status forges no record" 000a
fresh; vex_status "\"affected${U}000a::error file=x::forged\"" control "$GRAFANA_TAGGED" "$TEMPO"
status_case "a newline in the status forges no annotation" 000a
# a status that is not a string is shown by the same rule
for c in 0000 000a 001f 007f; do
  fresh; vex_status "[\"fixed$U$c\"]" control "$GRAFANA_TAGGED" "$TEMPO"
  status_case "a list status holding $U$c is refused" "$c"
done

# 65: the notes. The token is the token only when it stands there whole: bash
# dropped the NUL inside it and read the two halves as the word.
for n in "version-indep${U}0000endent: x" "version-independent${U}0000: x" "version${U}0000-independent: x" \
         "version-indep${U}001fendent: x" 'version-indep\nendent: x'; do
  fresh; NOTES="$n"; vex control "$GRAFANA_PRODUCT" "$TEMPO"
  run_case "notes spelled $n do not satisfy the note rule" 1 "Req 6.20"
  refute_case "notes spelled $n leave no shell warning" 1 "null byte"
done
# a separator in the notes shifts no field: it neither supplies nor hides one
fresh; NOTES="See the log.${U}001fversion-independent: it never starts the server.${U}001f"
vex control "$GRAFANA_PRODUCT" "$TEMPO"
run_case "a whole token after a separator in the notes is still read" 0
refute_case "a separator in the notes emits no annotation" 0 "::error"
fresh; NOTES="See the log.${U}001f1${U}001fnot_affected"
vex_status '"affected"' control "$GRAFANA_TAGGED" "$TEMPO"
run_case "a separator in the notes does not replace the status" 1 "records status 'affected'"
fresh; NOTES="${U}001f${U}001fSee the log."
vex control "$GRAFANA_PRODUCT" "$TEMPO"
run_case "separators in the notes do not supply the token" 1 "Req 6.20"
# (newlines in the notes stay allowed: case 63)

# 66: an identifier that is not a string, holding one anywhere: in an element, a
# value, a key, at any depth. Its JSON text is neither a name nor a purl, and no
# CVE name was asked of it, so a vulnerability like that passed.
for c in 0000 000a 001f 007f; do
  for v in "[\"$CVE1$U$c\"]" "{\"a\": \"$CVE1$U$c\"}" "{\"a$U$c\": \"$CVE1\"}" "[1, {\"a\": [\"x$U$c\"]}]"; do
    for spelling in "{\"name\": $v}" "{\"name\": \"$CVE1\", \"@id\": $v}"; do
      fresh; write_doc "$SB/$CTL" "$(vuln_stmt "$spelling")"
      refused_case "vulnerability $spelling is refused" "$CTL" vulnerability "$c"
    done
    fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "{\"@id\": $v, \"subcomponents\": [{\"@id\": \"$TEMPO\"}]}")"
    refused_case "product @id $v is refused" "$CTL" product "$c"
    fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "{\"@id\": \"$GRAFANA_TAGGED\", \"subcomponents\": [{\"@id\": $v}]}")"
    refused_case "subcomponent @id $v is refused" "$CTL" subcomponent "$c"
  done
  # the vulnerability and the product themselves as lists
  fresh; write_doc "$SB/$CTL" "$(vuln_stmt "[\"$CVE1$U$c\"]")"
  refused_case "a vulnerability that is a list holding $U$c is refused" "$CTL" vulnerability "$c"
  fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "[\"$GRAFANA_TAGGED$U$c\"]")"
  refused_case "a product that is a list holding $U$c is refused" "$CTL" product "$c"
done
# it forges no line either, in the one place its text was printed
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "{\"@id\": [\"pkg:${U}000a::error file=x::forged\"]}")"
refused_case "a newline in a list product forges no line" "$CTL" product 000a
# a number has no room for one, and stays what it was: not a purl
fresh; write_doc "$SB/$CTL" "$(stmt "$CVE1" "{\"@id\": 5, \"subcomponents\": [{\"@id\": \"$TEMPO\"}]}")"
run_case "a number as product @id is not a purl" 1 "product '5' is not a package URL"

# --- Req 6.39 amended: under_investigation as a correction --------------------
#
# VEX is additive (owner's decision of 2026-12-01, finding F23): a published
# claim is never removed, and a wrong one is corrected by a LATER statement. So
# a source statement may record under_investigation, and only as that: there
# is, in triage/vex (any file), a statement strictly earlier by its own
# timestamp, compared as instants, recording not_affected or fixed for the same
# vulnerability and a product with the identical @id (version included) and the
# identical set of subcomponents. At the same time Trivy decides by array order
# (measured), so that is refused as well. affected stays refused: exceptions are
# its lane, and they carry the expiry. A correction carries no justification,
# impact_statement or action_statement (OpenVEX's own validation), and says in
# status_notes why the claim no longer holds.

CVEX=CVE-2026-100349
G7="pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
KIN="pkg:golang/github.com/getkin/kin-openapi"
WHY='"status_notes": "The not_affected claim of 2026-10-21 rested on the server linking no openapi3filter; a plugin was found that links it, so the claim no longer holds."'

claim() { # status JSON, CVE, own timestamp, product JSON
  STAMP="$3" stmt_status "$1" "$2" "$4"
}

correction() { # CVE, own timestamp, product JSON, [member lines...]: an
               # under_investigation statement written whole, so a case can
               # leave out or add exactly one member
  local cve="$1" ts="$2" p="$3" m extra=""; shift 3
  for m in "$@"; do extra="$extra
  $m,"; done
  cat <<EOF
{
  "vulnerability": { "name": "$cve" },
  "products": [$p],
  "status": "under_investigation",$extra
  "timestamp": "$ts"
}
EOF
}

# shellcheck disable=SC2001  # as above
refusal_case() { # name, requirement, substring: exit 1, and one line under
                 # that requirement says it
  local name="$1" req="$2" substr="$3" out rc
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -ne 1 ]; then
    echo "FAIL $name: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  if ! grep -F "(Req $req): " <<<"$out" | grep -qF "$substr"; then
    echo "FAIL $name: no Req $req line saying '$substr'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name"
}

CORR="triage/vex/$CVEX.openvex.json"

# 67: the example. not_affected at grafana 13.1.7-alpine3.23 on 2026-10-21,
# corrected at the same product and subcomponent on 2026-12-01.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
run_case "a correction of an earlier not_affected passes" 0 "$CORR"
refute_case "a correction emits no annotation" 0 "::error"

# 68: the earlier claim may stand in any file of the lane
fresh
write_doc "$SB/triage/vex/A.openvex.json" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")"
write_doc "$SB/triage/vex/B.openvex.json" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
run_case "a correction of a claim in another file passes" 0
refute_case "a correction across files emits no annotation" 0 "::error"

# 69: a fixed claim is corrected the same way
fresh
write_doc "$SB/$CORR" \
  "$(claim '"fixed"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
run_case "a correction of an earlier fixed passes" 0
refute_case "a correction of a fixed emits no annotation" 0 "::error"

# 70: the timestamps decide, not where the statements stand in the array
fresh
write_doc "$SB/$CORR" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")"
run_case "a correction written above its claim passes" 0
refute_case "a correction above its claim emits no annotation" 0 "::error"

# 71: subcomponents are a set: the same set in another order is identical
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN" "$TEMPO")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$TEMPO" "$KIN")" "$WHY")"
run_case "the same subcomponents in another order pass" 0
refute_case "the same subcomponents in another order emit no annotation" 0 "::error"

# 72: compared as instants, not as text. 01:00 at +02:00 is 23:00 UTC the day
# before, so this claim is earlier although its text sorts later.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-12-01T01:00:00+02:00 "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
run_case "an earlier instant written with an offset passes" 0
refute_case "an earlier instant with an offset emits no annotation" 0 "::error"

# 73: no earlier claim, in each of its shapes
fresh
write_doc "$SB/$CORR" "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a correction with no claim at all is refused" 6.39 "no earlier claim"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-12-02T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a correction before its claim is refused" 6.39 "no earlier claim"
# 23:30 at -02:00 is 01:30 UTC on 2026-12-01: later, although its text sorts earlier
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-11-30T23:30:00-02:00 "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim later as an instant is no earlier claim" 6.39 "no earlier claim"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVE1" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim about another vulnerability is no earlier claim" 6.39 "no earlier claim"
# an earlier under_investigation is itself no claim to correct
fresh
write_doc "$SB/$CORR" \
  "$(correction "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "an earlier under_investigation is no earlier claim" 6.39 "no earlier claim"

# 74: the same time. Trivy then decides by array order (measured), so the
# correction would hold or not depending on where it was written.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a correction at the same time as its claim is refused" 6.39 "same time"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-12-01T02:00:00+02:00 "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "the same instant spelled with an offset is the same time" 6.39 "same time"

# 75: another version is another product
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$GRAFANA_TAGGED" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim at another tag is refused as another version" 6.39 "other version"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$GRAFANA_PRODUCT" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a versionless claim is another version" 6.39 "other version"

# 76: other subcomponents, a superset as well as a subset
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN" "$TEMPO")" "$WHY")"
refusal_case "a correction adding a subcomponent is refused" 6.39 "other subcomponents"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN" "$TEMPO")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a correction dropping a subcomponent is refused" 6.39 "other subcomponents"

# 77: affected stays refused, an earlier claim or not
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(claim '"affected"' "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")")"
refusal_case "affected after an earlier claim is still refused" 6.39 "records status 'affected'"

# 78: what a correction may not carry, each refused by name
for key in justification impact_statement action_statement; do
  fresh
  write_doc "$SB/$CORR" \
    "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
    "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY" "\"$key\": \"vulnerable_code_not_in_execute_path\"")"
  refusal_case "a correction carrying $key is refused" 6.39 "$key"
done

# 79: and what it must: why the claim no longer holds. The product is tagged,
# so the note rule of Req 6.20 has nothing to say here.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")")"
refusal_case "a correction without status_notes is refused" 6.39 "status_notes"
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" '"status_notes": ""')"
refusal_case "a correction with empty status_notes is refused" 6.39 "status_notes"

# 80: a correction of a versionless claim needs no 'version-independent:'. The
# note rule of Req 6.20 is about claims that hide a finding on every release; a
# correction hides nothing, so the note is not asked of it. The example is
# CVE-2026-84445: its versionless not_affected (notes 'version-independent: ...'),
# then a later under_investigation on the same versionless product and
# subcomponents saying why the claim fell.
CV84=CVE-2026-84445
GRPC="pkg:golang/google.golang.org/grpc"
CORR84="triage/vex/$CV84.openvex.json"
WHY84='"status_notes": "the claim no longer holds: the xDS server is started since 13.2"'
fresh
write_doc "$SB/$CORR84" \
  "$(claim '"not_affected"' "$CV84" 2026-09-18T00:00:00Z "$(prod "$GRAFANA_PRODUCT" "$GRPC")")" \
  "$(correction "$CV84" 2026-12-01T00:00:00Z "$(prod "$GRAFANA_PRODUCT" "$GRPC")" "$WHY84")"
run_case "a correction of a versionless claim passes without a version-independence note" 0 "$CORR84"
refute_case "a correction of a versionless claim emits no Req 6.20 annotation" 0 "Req 6.20"
# a versionless under_investigation that corrects nothing stays refused (6.39)
fresh
write_doc "$SB/$CORR84" \
  "$(correction "$CV84" 2026-12-01T00:00:00Z "$(prod "$GRAFANA_PRODUCT" "$GRPC")" "$WHY84")"
refusal_case "a versionless under_investigation with no claim is still refused" 6.39 "no earlier claim"
# and a versionless not_affected without the reason stays refused (6.20)
fresh; NOTES="the claim no longer holds: the xDS server is started since 13.2"
write_doc "$SB/$CORR84" \
  "$(claim '"not_affected"' "$CV84" 2026-09-18T00:00:00Z "$(prod "$GRAFANA_PRODUCT" "$GRPC")")"
refusal_case "a versionless not_affected without the reason is still refused" 6.20 "version-independent:"

# 81: the earlier claim is looked for only where compile-vex.sh reads it, and
# only by the claim's own timestamp. compile-vex.sh takes the top-level *.json
# of triage/vex (no subfolders, no dotfiles) and keeps each statement's own
# timestamp, discarding the document's; a claim it never reads, or reads with no
# time, cannot be what a correction corrects, so the correction would stand
# alone in the published document.
fresh
mkdir -p "$SB/triage/vex/sub"
write_doc "$SB/triage/vex/sub/claim.json" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")"
write_doc "$SB/$CORR" "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim in a subfolder of the lane is no earlier claim" 6.39 "no earlier claim"
fresh
write_doc "$SB/triage/vex/.old.json" \
  "$(claim '"not_affected"' "$CVEX" 2026-10-21T00:00:00Z "$(prod "$G7" "$KIN")")"
write_doc "$SB/$CORR" "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim in a dotfile of the lane is no earlier claim" 6.39 "no earlier claim"
# A claim without its own timestamp: the document's (2026-07-26, write_doc) is
# earlier than the correction, and still not the claim's.
fresh
write_doc "$SB/$CORR" \
  "{ \"vulnerability\": { \"name\": \"$CVEX\" }, \"products\": [$(prod "$G7" "$KIN")], \"status\": \"not_affected\", \"status_notes\": \"reachable from no entrypoint\", \"justification\": \"vulnerable_code_not_in_execute_path\" }" \
  "$(correction "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")" "$WHY")"
refusal_case "a claim without its own timestamp is no earlier claim" 6.39 "no earlier claim"
# A correction without its own timestamp, after a claim earlier than the
# document's 2026-07-26: by the document's time it would be later, but the
# compiler keeps no time for it, so it is refused by name.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-07-01T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "{ \"vulnerability\": { \"name\": \"$CVEX\" }, \"products\": [$(prod "$G7" "$KIN")], \"status\": \"under_investigation\", $WHY }"
refusal_case "a correction without its own timestamp is refused by name" 6.39 "carries no timestamp"
# Fractions count: half a second later is later.
fresh
write_doc "$SB/$CORR" \
  "$(claim '"not_affected"' "$CVEX" 2026-12-01T00:00:00Z "$(prod "$G7" "$KIN")")" \
  "$(correction "$CVEX" 2026-12-01T00:00:00.5Z "$(prod "$G7" "$KIN")" "$WHY")"
run_case "a correction a fraction of a second later passes" 0 "$CORR"
refute_case "a correction a fraction later emits no annotation" 0 "::error"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lint-vex-product tests passed"; else echo "$FAILURES failing assertion(s)"; fi
exit $((FAILURES > 0))
