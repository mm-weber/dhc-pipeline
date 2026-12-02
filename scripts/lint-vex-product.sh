#!/usr/bin/env bash
# lint-vex-product.sh [root] — check the product identifiers of every OpenVEX
# statement under triage/vex/ (Req 6.17, 6.19, 6.20; the retired 6.18, 6.21 and 6.31 folded into 6.17 and 6.20 on 2026-08-26).
#
#   Req 6.17 — the product is an OCI purl naming an image this repo defines
#   Req 6.17 — its repository_url is that definition's published repository
#   Req 6.17: no vulnerability, product or subcomponent identifier holds a control
#              character (code points 0 to 31, or 127); one that is not a string
#              holds it in any string or key inside it. Such a document is refused
#              whole, on one line, and nothing else in it is judged
#   Req 6.19 — the suppression is scoped by versionless subcomponent purls
#   Req 6.20: a product version is tag-shaped. Whether the tag was published is
#              not asked here: VEX is additive, so a claim keeps its tag when a
#              version bump appends a new one (finding F23, 2026-12-01), and the
#              tree alone cannot tell an old release from one that never was.
#              That a new claim names a published tag is held by
#              lint-vex-append.sh (A4), which has the base to tell new from old.
#   Req 6.20 — a 'fixed' statement carries a version
#   Req 6.39: a source statement records not_affected or fixed, or, as a
#              correction only, under_investigation (a status holding a control
#              character is none of them, and is shown as its JSON text). VEX is
#              additive (finding F23, 2026-12-01): a wrong claim is never removed
#              but corrected by a LATER statement. A correction needs, in a file
#              compile-vex.sh reads (a top-level *.json of the lane, no dotfile),
#              a not_affected or fixed claim on the same vulnerability, the
#              identical product @id (version included) and the identical set of
#              subcomponents, strictly earlier by its own timestamp, compared as
#              instants. Only a statement's own timestamp counts, because the
#              compiler discards the document's: a claim without one is no
#              earlier claim, and a correction without one is refused by name.
#              The same instant is refused, because Trivy then decides by array
#              order. It carries no justification, impact_statement or
#              action_statement, and says in status_notes why the claim fell
#   Req 6.20: a versionless product says why its claim survives a bump; a
#              correction (under_investigation) claims nothing, so it is not asked
#
# A wrong product identifier produces no error of any kind. Trivy suppresses a
# finding only when the product AND the subcomponent match, and a statement that
# matches nothing is simply inert: the finding stays, and nothing anywhere says
# why. This repo lost a full day to exactly that.
#
# Nothing downstream closes the gap. The scan gate infers coverage from "did a
# finding disappear", which cannot tell a correct statement from an inert one,
# and scripts/compile-vex.sh strips the purl qualifiers while stamping in the
# build digest — the gate scans an image pushed to a throwaway local registry,
# because Trivy cannot build an OCI product purl without a RepoDigest (upstream
# #9399), and that registry's host is not ours. Measured: with the qualifiers
# stripped the gate still catches a wrong image name, a near-miss name, a wrong
# purl type and a wrong subcomponent — and nothing whatsoever about the registry
# host. This lint is the only check left on it, and it pays for that trade by
# comparing strings exactly rather than inferring from a disappearance.
#
# The recipes these rules enforce, and the Trivy behaviour behind them, are in
# triage/README.md (Authoring a statement).
set -euo pipefail

# published_repository() and definitions_publishing() — the directory-to-published-
# name mapping this shares with compile-vex.sh, lint-pins.sh and build.yml.
# shellcheck source=scripts/definition-lib.sh
. "$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
LANE="triage/vex"
violations=0
files=0
products=0
subcomponents=0

# A root that is not there is not a clean tree: reporting success for a path
# that holds nothing is the same invisible failure this lint exists to prevent,
# one level up.
if [ ! -d "$ROOT" ]; then
  echo "::error::VEX product identifier (Req 6.17): root '$ROOT' does not exist — no statement was checked"
  exit 1
fi

report() { # rel, requirement, message
  echo "::error file=$1::VEX product identifier (Req $2): $3"
  violations=$((violations + 1))
}

urldecode() { # percent-decode one purl qualifier value
  # Hex digits are case-insensitive (RFC 3986 §6.2.2.1), which %b honours, and
  # it stops after two of them — so a double-encoded value decodes to the
  # literal '%2F' text it really is rather than to a slash. Backslashes are
  # doubled first so %b cannot reinterpret one that was already in the value.
  local s="${1//\\/\\\\}"
  printf '%b' "${s//%/\\x}"
}

check_product() { # rel, cve, product purl, subcomponent count, status, correction verdict, status_notes
  local rel="$1" cve="$2" purl="$3" nsubs="$4" status="$5" corr="${6:-}" notes="${7:-}"
  local c
  local rest type name version quals qrest q k v repo expected shown_defs
  local -a defs

  # Rule 4 first, so a defect in the identifier cannot mask it: every recipe in
  # triage/README.md scopes the suppression to the one package that was
  # analysed, and an unscoped claim is a different, far broader statement.
  if [ "$nsubs" -eq 0 ]; then
    report "$rel" 6.19 "$cve product '$purl' lists no subcomponents — that excuses this CVE everywhere in the image rather than in the package actually analysed. Scope it with a versionless subcomponent purl (triage/README.md)"
  fi

  if [ -z "$purl" ]; then
    report "$rel" 6.17 "$cve carries a product with no '@id' — it names nothing and suppresses nothing"
    return
  fi
  if [ "${purl:0:4}" != "pkg:" ]; then
    report "$rel" 6.17 "$cve product '$purl' is not a package URL — Trivy matches its root component by purl, so a bare image reference matches nothing. Expected 'pkg:oci/<image>?repository_url=<published repository>'"
    return
  fi

  # purl grammar: pkg:type/namespace/name@version?qualifiers#subpath. Peel from
  # the right, because '/' and '@' both occur inside qualifier values (see the
  # unencoded repository_url below) and would otherwise be read as delimiters.
  rest="${purl#pkg:}"
  rest="${rest%%#*}"
  quals=""
  if [[ "$rest" == *\?* ]]; then
    quals="${rest#*\?}"
    rest="${rest%%\?*}"
  fi
  version=""
  if [[ "$rest" == *@* ]]; then
    version="${rest##*@}"
    rest="${rest%@*}"
  fi
  type="${rest%%/*}"; type="${type,,}"   # purl types are case-insensitive
  name="${rest##*/}"

  if [ "$type" != "oci" ]; then
    report "$rel" 6.17 "$cve product '$purl' has purl type '$type' — Trivy's root component for a container image is a 'pkg:oci/…' purl, so a '$type' purl is a valid identifier for something this scan never contains"
    return
  fi

  # Req 6.39. The hand-authored lane holds two answers to "does this apply?":
  # not_affected and fixed. Accepted risk and transfers are exceptions under
  # triage/accepted-risk/ (Req 6.8) that compile-vex.sh publishes as affected,
  # and under_investigation is what it derives from the attested report. Any
  # other status here is a decision written in the wrong lane, where nothing
  # time-boxes it and nothing publishes it with its reasoning, so it is named.
  # The one exception is a correction (see the header): under_investigation
  # written later than the claim it withdraws, which stays published beside it.
  # jq judged it against every claim of the lane; corr holds what it found.
  case "$status" in
    not_affected|fixed) ;;
    under_investigation)
      for c in $corr; do
        case "$c" in
          none) report "$rel" 6.39 "$cve product '$purl' records under_investigation, which a source statement may only record as a correction, and there is no earlier claim: no not_affected or fixed statement in a top-level triage/vex/*.json on $cve, this product and these subcomponents, strictly earlier by its own timestamp" ;;
          stamp) report "$rel" 6.39 "$cve product '$purl' records under_investigation but carries no timestamp of its own: compile-vex.sh keeps only a statement's own timestamp, so nothing says the correction is later than the claim. Give it one" ;;
          same) report "$rel" 6.39 "$cve product '$purl' records under_investigation at the same time as the claim it corrects: Trivy then decides by array order, so the correction holds or not depending on where it was written. Give it a later timestamp" ;;
          version) report "$rel" 6.39 "$cve product '$purl' records under_investigation, but the earlier claim on $cve is at another version of this image: another version is another product, so there is nothing here to correct. Name the claim's product @id exactly" ;;
          subs) report "$rel" 6.39 "$cve product '$purl' records under_investigation, but the earlier claim on this product lists other subcomponents: a correction names exactly the set the claim names" ;;
          notes) report "$rel" 6.39 "$cve product '$purl' records under_investigation without status_notes: a correction says why the earlier claim no longer holds" ;;
          key:*) report "$rel" 6.39 "$cve product '$purl' records under_investigation and carries ${c#key:}, which OpenVEX allows on not_affected and affected only; a correction carries none of justification, impact_statement or action_statement" ;;
        esac
      done ;;
    *) report "$rel" 6.39 "$cve product '$purl' records status '${status:-<none>}': a source statement may only record not_affected or fixed. Accepted risk and transfers belong in triage/accepted-risk/ (Req 6.8) and are published as affected by the compiler; under_investigation is derived from the attested scan report" ;;
  esac
  # A remedy is always about particular versions, so a fixed claim has to name
  # one. Compared case-sensitively: OpenVEX status labels are a closed set of
  # lower-case strings, so no consumer reads 'Fixed' as the fixed label.
  if [ "$status" = "fixed" ] && [ -z "$version" ]; then
    report "$rel" 6.20 "$cve product '$purl' records status 'fixed' but carries no version — a fixed claim is about the versions that carry the remedy, and stated versionless it excuses this CVE on every image ever published under that name, including the older tag still pullable from the registry. Name the published tag the fix shipped in"
  fi

  # Req 6.20. Versionless claims every build of this image, including releases
  # nobody has examined yet, so a structural argument written about one release
  # keeps excusing the finding after a bump that changed what it links. Left to
  # a default every statement drifts here, because versionless suppresses most
  # and costs least to write — the note is what turns it back into a decision.
  # A correction hides no finding on any release, so the note is not asked of
  # it; whether it corrects anything is Req 6.39's question above.
  if [ -z "$version" ] && [ "$status" != "under_investigation" ] \
     && [[ "$notes" != *"version-independent:"* ]]; then
    report "$rel" 6.20 "$cve product '$purl' carries no version, so it claims every build of this image — including releases nobody has examined yet — and its 'status_notes' does not say why the claim survives a version change. Either scope it to the published tag it was argued about, or write 'version-independent: <why>' into status_notes (triage/README.md)"
  fi

  # The purl name is the image; there is no "does this image exist" check
  # anywhere else, and a near-miss spelling reads correct while suppressing
  # nothing.
  mapfile -t defs < <(definitions_publishing "$ROOT" "$name")
  if [ "${#defs[@]}" -eq 0 ]; then
    report "$rel" 6.17 "$cve product '$purl' names image '$name', but no definition under image/ publishes a repository named '$name' — there is no 'image/$name/image.yaml', and no other definition's 'image:' ends in it. A variant publishes under its runtime sibling's name, so a definition's directory is never the product name"
    return
  fi
  shown_defs="$(printf '%s, ' "${defs[@]}")"; shown_defs="${shown_defs%, }"

  # A version in source is a scope, not an identifier: compile-vex.sh replaces
  # it with the digest of the image being scanned (6.29) and drops the statement
  # when the tag is not one of that build's (6.30). Only a tag can be looked up,
  # so a version no registry takes as a tag is inert on every build. A tag no
  # definition publishes now may be an older release's, and stays.
  if [ -n "$version" ] && ! LC_ALL=C grep -qxE '[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}' <<<"$version"; then
    report "$rel" 6.20 "$cve product '$purl' pins version '$version', which cannot be a tag: a source version is a tag ([A-Za-z0-9_][A-Za-z0-9_.-]{0,127}), and compilation looks it up against the build. A digest belongs in compiler output, never in source: it is unreviewable and goes stale at the next rebuild of the same release"
  fi

  # Every definition in defs publishes the same repository by construction, so
  # the first is the comparison for all of them.
  expected="$(published_repository "$ROOT/${defs[0]}")"
  if [ -z "$expected" ]; then
    report "$rel" 6.17 "$cve product '$purl' resolves to '$shown_defs', which declares no 'image:' — there is no published repository to compare against"
    return
  fi

  # Qualifiers are an unordered set, so find repository_url by key rather than
  # by position, and compare decoded: an encoded value read against a decoded
  # one is what makes these mismatches hard to see by eye in the first place.
  repo=""
  qrest="$quals"
  while [ -n "$qrest" ]; do
    q="${qrest%%&*}"
    if [ "$q" = "$qrest" ]; then qrest=""; else qrest="${qrest#*&}"; fi
    case "$q" in
      *=*) k="${q%%=*}"; v="${q#*=}" ;;
      *) continue ;;
    esac
    if [ "${k,,}" = "repository_url" ]; then repo="$(urldecode "$v")"; fi
  done

  if [ -z "$repo" ]; then
    report "$rel" 6.17 "$cve product '$purl' carries no 'repository_url' value — Trivy's root component purl always has one, so a product without it matches nothing and the author gets no hint of that. Expected the repository '$shown_defs' publishes: '$expected' (slashes percent-encoded)"
  elif [ "$repo" != "$expected" ]; then
    report "$rel" 6.17 "$cve product '$purl' declares repository '$repo', but '$shown_defs' publishes '$expected' — Trivy compares this string exactly, so the statement is inert: the finding stays and nothing says why"
  fi
}

check_subcomponent() { # rel, cve, product purl, subcomponent purl
  local rel="$1" cve="$2" purl="$3" sub="$4" rest
  if [ "${sub:0:4}" != "pkg:" ]; then
    report "$rel" 6.19 "$cve subcomponent '$sub' of product '$purl' is not a package URL — Trivy matches subcomponents by purl, so a bare module path matches nothing. Expected 'pkg:golang/<module>'"
    return
  fi
  rest="${sub%%#*}"
  rest="${rest%%\?*}"
  if [[ "$rest" == *@* ]]; then
    report "$rel" 6.19 "$cve subcomponent '$sub' carries version '${rest##*@}' — module versions move on every upstream rebuild, so this stops matching at the next bump and says nothing when it does. A versionless purl still scopes the suppression to that one package (triage/README.md)"
  fi
}

# One \x1f-separated record per thing worth checking, so bash never parses JSON
# and an empty field stays an empty field (tab would collapse). Kinds:
#   C: an identifier holds a control character, with what holds it and its JSON
#      text (escaped); the only record of its document, because the separator or a
#      newline in an identifier would shift the fields and bash drops a NUL
#   D — the document declares no statements
#   N — a statement declares no products
#   P: a product, with its subcomponent count, its statement's status, the
#       correction verdict (empty unless the status is under_investigation:
#       ok, stamp, none, same, version or subs for the earlier claim, then notes and
#       key:<member> for what the statement lacks or carries) and its notes
#   S — one subcomponent of a product
# shellcheck disable=SC2016  # $e/$cve/$p/$subs/$st are jq bindings, not shell vars
JQ_DEFS='
def vulnid:
  if (.vulnerability | type) == "string" then .vulnerability
  elif (.vulnerability | type) == "object" then (.vulnerability.name // .vulnerability["@id"] // "")
  else "" end;
def identvalue: if type == "object" then .["@id"] else . end;
def ident: if type == "object" then (identvalue // "") else tostring end;
# A control character in any string or object key of a value, at any depth.
def control: any(.. | strings, (objects | keys[]); any(explode[]; . < 32 or . == 127));
# The status decides the product-version rule, and only the literal string
# "fixed" is that label: a missing status arrives as the empty string, and any
# other type arrives as its JSON rendering, which no shell comparison can
# mistake for a label the way a bare tostring of ["fixed"] might. So does a
# string holding a control character, which would break the record or be dropped
# by bash: escaped, it is no label, and the notes token is not whole with the
# character inside it.
def plaintext: if . == null then "" elif type == "string" and (control | not) then . else tojson end;
def rec: map(tostring) | join("\u001f");

# An RFC 3339 timestamp as seconds since the epoch, offset applied, so that
# instants compare as instants; null when it is not one.
def instant:
  ([strings | capture("^(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(?<f>[.][0-9]+)?(?<z>Z|[+-][0-9]{2}:[0-9]{2})$")] | first) as $m
  | if $m == null then null
    else try (($m.d + "Z" | fromdateiso8601) + ("0" + ($m.f // "") | tonumber)
              - (if $m.z == "Z" then 0
                 else ($m.z[0:1] | if . == "+" then 1 else -1 end)
                      * (($m.z[1:3] | tonumber) * 3600 + ($m.z[4:6] | tonumber) * 60) end))
         catch null end;
def subids: (if type == "object" then (.subcomponents // []) else [] end)
  | if type == "array" then . else [] end | map(ident) | unique;
# A product @id without its version, so a claim at another tag can be named.
def versionless: split("?") as $q | ($q[0] | sub("@[^/@]*$"; ""))
  + (if ($q | length) > 1 then "?" + ($q[1:] | join("?")) else "" end);
'
# The claims of one document: every not_affected or fixed product, with its
# vulnerability, @id, subcomponent set and the instant of the statement's own
# timestamp (null without one), for a correction to find.
# shellcheck disable=SC2016  # jq bindings, not shell vars
CLAIMS='
.statements[]? | objects
| select(.status == "not_affected" or .status == "fixed")
| vulnid as $v | (.timestamp | instant) as $t
| .products[]? | {v: $v, id: ident, subs: subids, t: $t}
'
# shellcheck disable=SC2016  # as above
JQ='
def identifiers:
  .statements[]? | objects
  | (.vulnerability | if type == "object" then .name, .["@id"] else . end | ["vulnerability", .]),
    (.products[]?
     | ["product", identvalue],
       (objects | .subcomponents[]? | ["subcomponent", identvalue]));

. as $doc
| ([identifiers | select(.[1] | control)] | first) as $held
| if $held then
  ["C", $held[0], ($held[1] | tojson)] | rec
elif (.statements | type) != "array" or (.statements | length) == 0 then
  ["D", "", "", ""] | rec
else
  (.statements | to_entries[]) as $e
  | (if ($e.value | type) == "object" then ($e.value | vulnid) else "" end) as $v
  | (if $v == "" then "statement \($e.key)" else $v end) as $cve
  | if ($e.value | type) != "object"
       or ($e.value.products | type) != "array"
       or ($e.value.products | length) == 0 then
      ["N", $cve, "", ""] | rec
    else
      ($e.value.status | plaintext) as $st
      | ($e.value.status_notes // "" | plaintext) as $notes
      | ($e.value.products[]) as $p
      | ($p | ident) as $pid
      | (($p | if type == "object" then (.subcomponents // []) else [] end)
         | if type == "array" then . else [] end) as $subs
      | (if $e.value.status != "under_investigation" then ""
         else
           (($e.value.timestamp | instant) as $t
            | ($p | subids) as $ps
            | [$claims[] | select(.v == $v and .t != null)] as $c
            | [ (if $e.value.timestamp == null then "stamp"
                 elif $t == null then "none"
                 elif any($c[]; .id == $pid and .subs == $ps and .t == $t) then "same"
                 elif any($c[]; .id == $pid and .subs == $ps and .t < $t) then "ok"
                 elif any($c[]; .id == $pid and .t < $t) then "subs"
                 elif any($c[]; (.id | versionless) == ($pid | versionless) and .t < $t) then "version"
                 else "none" end),
                (if (($e.value.status_notes // "") == "") then "notes" else empty end),
                ("justification", "impact_statement", "action_statement"
                 | select(. as $k | $e.value | has($k)) | "key:" + .) ]
            | join(" "))
         end) as $corr
      | (["P", $cve, $pid, ($subs | length), $st, $corr, $notes] | rec),
        ($subs[] | ["S", $cve, $pid, ident] | rec)
    end
end
'

# Every claim of the lane, first: a correction may stand in another file than
# the claim it corrects. Only the files compile-vex.sh reads hold a claim (its
# glob is the top-level *.json, which skips dotfiles): a claim it never reads
# is not published beside the correction. A file jq cannot read holds no claim
# here, and is reported below.
claims='[]'
if [ -d "$ROOT/$LANE" ]; then
  claims="$(find "$ROOT/$LANE" -maxdepth 1 -type f -name '*.json' ! -name '.*' -exec jq -c "$JQ_DEFS$CLAIMS" {} \; 2>/dev/null | jq -cs . || true)"
  [ -n "$claims" ] || claims='[]'
fi

if [ -d "$ROOT/$LANE" ]; then
  while IFS= read -r -d '' f; do
    rel="${f#"$ROOT"/}"
    files=$((files + 1))

    # Unparseable JSON is loud, never skipped: skipping it would let a statement
    # stop being checked by breaking it, which is the one thing this lint cannot
    # allow. The other files are still checked.
    if ! records=$(jq -r --argjson claims "$claims" "$JQ_DEFS$JQ" "$f" 2>&1); then
      report "$rel" 6.17 "not readable as an OpenVEX document — $(printf '%s' "$records" | tr '\n\r\t' '   ')"
      continue
    fi

    file_products=0
    file_subs=0
    while IFS=$'\x1f' read -r kind cve pid sub status corr notes; do
      case "$kind" in
        C) report "$rel" 6.17 "$cve identifier $pid holds a control character, which no CVE name and no purl does. The document is refused whole and nothing else in it was checked" ;;
        D) report "$rel" 6.17 "document declares no 'statements' — committed weight that excuses nothing" ;;
        N) report "$rel" 6.17 "$cve declares no products — it names nothing, so it suppresses nothing" ;;
        P) file_products=$((file_products + 1)); check_product "$rel" "$cve" "$pid" "$sub" "$status" "$corr" "$notes" ;;
        S) file_subs=$((file_subs + 1)); check_subcomponent "$rel" "$cve" "$pid" "$sub" ;;
      esac
    done <<<"$records"

    products=$((products + file_products))
    subcomponents=$((subcomponents + file_subs))
    # Name every file validated: a lint whose glob is wrong passes vacuously and
    # otherwise looks identical to a clean run.
    echo "lint-vex-product: $rel — $file_products product identifier(s), $file_subs subcomponent(s)"
  done < <(find "$ROOT/$LANE" -type f -name '*.json' -print0 | LC_ALL=C sort -z)
fi

if [ "$violations" -gt 0 ]; then
  echo "lint-vex-product: ${violations} violation(s) — see triage/README.md (Authoring a statement)"
  exit 1
fi
if [ "$files" -eq 0 ]; then
  echo "lint-vex-product: no statements under ${LANE}/ — nothing is excused yet"
  exit 0
fi
echo "lint-vex-product: ${products} product identifier(s) and ${subcomponents} subcomponent(s) in ${files} file(s) check out"
