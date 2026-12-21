#!/usr/bin/env bash
# reattest.sh <root> <enumeration.tsv> <out-dir> [--dry-run]
#
# The rescan's re-attestation, replacing (task 10.3; Req 6.42, 6.43, 6.55,
# 6.58; ADR 0004). For every tag-referenced digest in the enumeration:
#
#   1. convert today's scan report of each platform manifest, taken with
#      --show-suppressed so covered findings stay visible (Req 6.55), and
#      attest it with `cosign attest --type vuln --replace` when it says
#      something new (Req 6.42 as amended 2026-12-21). The attested report is
#      read once, not retried, with `cosign verify-attestation --offline`
#      against one pattern of all the identities the policy file admits for
#      vuln: one read per identity would cost as much as signing. It is kept
#      and nothing is signed for the manifest only when exactly one verified
#      report comes back and scripts/compare-scan-reports.sh answers
#      "unchanged": the same findings, and younger than the policy file's
#      triage.report_max_age. A newer scanner or database version alone is no
#      change. Everything else signs, one line saying why: changed findings,
#      the age, no readable report, more than one, a comparison that failed.
#      A doubt never keeps. report_max_age: 0d signs on every rescan;
#   2. read the previously attested OpenVEX document(s) only through
#      `cosign verify-attestation` against the role identities the policy file
#      admits for openvex (Req 6.58); several are merged with vexctl into the
#      one carry-forward input (Req 6.43); an attestation the registry
#      shows on the digest that no attempt can read this way fails the digest
#      and nothing is replaced, because compiling without it would stamp today
#      as first seen for every statement (Req 6.40). Whether the digest
#      carries one is read from its .att tag with crane manifest: only the
#      registry's error code MANIFEST_UNKNOWN says the tag is not there (no
#      attestation, a new digest); any other failure of that read, and a
#      body that is not a manifest, leaves the count unknown, named with a
#      warning, and an unknown count is treated like a shown attestation:
#      nothing verified, the digest fails;
#   3. compile this digest's document from source, exceptions, today's reports,
#      the previous document and the open-issue map (Req 6.37);
#   4. when its statement set differs from the attested one, or the digest or
#      any platform manifest carries a number of OpenVEX attestations other
#      than one, `cosign attest --type openvex --replace` on the digest and on
#      each platform manifest (Req 6.43); otherwise touch nothing.
#
# The definition of a digest (the directory under image/ that built it) is
# asked of scripts/definition-of.sh <repository> <digest> <root>, never taken
# from the repository name: two definitions can publish to one repository
# (image/valkey-compat publishes to .../valkey; finding F25). It is the
# definition handed to the compiler in step 3, so the exceptions file is the
# one the scan step used. When the helper refuses, the digest fails before
# step 1: nothing is attested for it, the record says
# failed:"definition unreadable", and the run goes on to the next digest.
# The helper is asked only for a digest that has every platform report (see
# the next paragraph). REATTEST_DEFINITION_OF names another helper to run
# (the tests set it; the workflow never does, scripts/lint-rescan-reads.sh
# R9): a replaced helper is said once per run, one line on stderr,
# "::notice::reattest: REATTEST_DEFINITION_OF is set: ... replaced by <it>".
#
# A digest with a report missing (a scan that failed today) is skipped whole:
# a document compiled from incomplete inputs would state as uncovered what
# was simply not looked at. Skips are named and counted, never silent. Before
# the skip the digest's .att tag is read once, as step 2 reads it, and the
# skip line carries it as openvex_before.index (F69): openvex 1 or more,
# 0, or -1 when the registry could not say.
#
# Every step is recorded in <out-dir>/reattest.jsonl, one object per digest,
# with the .att layer lists and Rekor log indexes before and after: the first
# run in this repository is the measurement ADR 0004 left open (keyless
# --replace, Rekor retention), and the record is what makes it one.
# The log asked whether a replaced entry is still there is the one the
# policy file declares, verification.rekor (Req 7.13).
#
# Reports are read from <out-dir>/trivy and <out-dir>/trivy-superseded under
# the rescan's naming (<repository's short name>__<12 hex>__<platform>.json;
# the work directory <out-dir>/reattest/<repository's short name>__<12 hex>
# is keyed the same way, not by the definition). Tools come from
# PATH: cosign (v2, the line with --replace), trivy, crane, vexctl, curl.
# REATTEST_ISSUES names the open-issue map handed to the compiler; unset means
# no issue links. --dry-run runs everything but writes nothing to the registry.
#
# A failed attest is tried again, up to three attempts, each failure named as
# a warning; three failures are a failure. Measured 2026-09-04 (run
# 33854524508): Rekor answered "already exists" to an upload cosign's client
# had retried, then 404 for that entry by UUID from a lagging replica, and one
# write of ninety failed the day. A new attempt signs with fresh keys and lands
# a new entry, so trying again is the mitigation; the first entry stays in the
# log unused. REATTEST_RETRY_DELAY is the pause between attempts in seconds
# (default 15; the tests set 0).
#
# Exit codes: 0 when no digest failed (skips are named, not failures); 1 when
# any digest failed, which includes a definition the helper could not read
# and a previous document the registry shows,
# or could not say whether there is one, that could not be read through
# verification; 2 on unusable inputs (no
# enumeration, no policy file, no issuer, no role that attests openvex or
# none that attests vuln, no address of the log under verification.rekor, no
# usable triage.report_max_age).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DEFINITION_OF="${REATTEST_DEFINITION_OF:-$HERE/definition-of.sh}"
ROOT="${1:?usage: reattest.sh <root> <enumeration.tsv> <out-dir> [--dry-run]}"
TSV="${2:?usage: reattest.sh <root> <enumeration.tsv> <out-dir> [--dry-run]}"
OUT="${3:?usage: reattest.sh <root> <enumeration.tsv> <out-dir> [--dry-run]}"
DRY=""; [ "${4:-}" = "--dry-run" ] && DRY=1
OPENVEX="https://openvex.dev/ns"
[ -f "$TSV" ] || { echo "::error::reattest: enumeration '$TSV' does not exist — nothing was re-attested" >&2; exit 2; }
[ -f "$ROOT/catalogue-policy.yaml" ] || { echo "::error::reattest: no catalogue-policy.yaml under '$ROOT'" >&2; exit 2; }
mkdir -p "$OUT/reattest"
RECORD="$OUT/reattest.jsonl"; : > "$RECORD"
[ -z "${REATTEST_DEFINITION_OF:-}" ] || echo "::notice::reattest: REATTEST_DEFINITION_OF is set: the definition of each digest is not read by scripts/definition-of.sh, the helper is replaced by ${DEFINITION_OF}" >&2

# The identities allowed to have attested what we read (Req 2.23, 6.58): the
# policy file's roles whose `attests` lists the type. Read once.
ids_for() { # <type> -> identities, one per line
  python3 - "$ROOT/catalogue-policy.yaml" "$1" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
ver = doc.get("verification") or {}
for role in (ver.get("roles") or {}).values():
    if sys.argv[2] in (role.get("attests") or []) and role.get("identity"):
        print(role["identity"])
PY
}
ISSUER=$(python3 -c 'import sys,yaml; print((yaml.safe_load(open(sys.argv[1])) or {}).get("verification",{}).get("issuer",""))' "$ROOT/catalogue-policy.yaml")
REKOR=$(python3 -c 'import sys,yaml; print((yaml.safe_load(open(sys.argv[1])) or {}).get("verification",{}).get("rekor") or "")' "$ROOT/catalogue-policy.yaml")
mapfile -t OPENVEX_IDS < <(ids_for openvex)
[ -n "$ISSUER" ] && [ "${#OPENVEX_IDS[@]}" -gt 0 ] || { echo "::error::reattest: catalogue-policy.yaml names no issuer or no role that attests openvex — the previous document cannot be read through verification (Req 6.58)" >&2; exit 2; }
# The log's address is declared or the run ends here: no key, a key without a
# value (YAML null) and an empty string are one hole, read above as empty.
[ -n "$REKOR" ] || { echo "::error::reattest: catalogue-policy.yaml verification.rekor is missing or empty, and this script keeps no default of its own (Req 7.13)" >&2; exit 2; }
# One anchored pattern of the identities that attest vuln, each escaped, so one
# read covers them all. Empty when no role attests vuln.
VULN_IDENTITY=$(ids_for vuln | python3 -c 'import re,sys; ids = sys.stdin.read().splitlines(); print("^(" + "|".join(map(re.escape, ids)) + ")$" if ids else "")')
[ -n "$VULN_IDENTITY" ] || { echo "::error::reattest: catalogue-policy.yaml names no role that attests vuln: the attested scan reports cannot be read through verification (Req 6.42)" >&2; exit 2; }
# The age an attested report is signed again at; the helper names its refusal.
REPORT_MAX_AGE=$("$HERE/triage-policy.sh" "$ROOT" report-max-age) || exit 2

# <repo> <digest> -> JSON: {"openvex": n, "rekor": [logIndex...]} read from the
# .att tag. n is 0 only when the registry answers the read with its error code
# MANIFEST_UNKNOWN (the tag is not there: no attestation; the code decides, as
# in unpack-provenance.sh). Any other failure of the read, and a read that
# exits 0 with a body that is not a manifest (not readable JSON, or no
# "layers" array: an empty body, null, {}), is -1: the count is unknown, said
# with one warning line on stderr, and never "no attestation". 0 is said only
# by MANIFEST_UNKNOWN and by a manifest with no OpenVEX layer.
att_layers() {
  local repo="$1" digest="$2" manifest err
  err=$(mktemp)
  if ! manifest=$(crane manifest "${repo}:sha256-${digest#sha256:}.att" 2> "$err"); then
    if grep -Fq -- MANIFEST_UNKNOWN "$err"; then
      echo '{"openvex":0,"rekor":[]}'
    else
      echo "::warning::reattest: the .att tag of ${repo}@${digest} could not be read, its attestations are counted as unknown: $(grep . "$err" | tail -n 1)" >&2
      echo '{"openvex":-1,"rekor":[]}'
    fi
    rm -f "$err"; return
  fi
  rm -f "$err"
  # A body that is not one manifest is neither "no attestation" nor "one
  # attestation": it is unknown, which the caller treats as a wrong count (a
  # replace is idempotent and repairs it) and names. Slurped, so an empty
  # body is no value at all and fails here rather than printing nothing.
  printf '%s' "$manifest" | jq -sc --arg t "$OPENVEX" '
    if length == 1 and (.[0] | type == "object" and (.layers | type == "array")) then .[0]
    else error("not a manifest") end
    | [.layers[] | select(.annotations.predicateType == $t)]
    | {openvex: length,
       rekor: [ .[] | .annotations["dev.sigstore.cosign/bundle"] // "" | select(. != "")
                | (try (fromjson | .Payload.logIndex) catch empty) ]}' 2>/dev/null \
    || { echo "::warning::reattest: the .att manifest of ${repo}@${digest} is not a manifest (not readable JSON, or no layers array), its attestations are counted as unknown" >&2; echo '{"openvex":-1,"rekor":[]}'; }
}
registry_write() { # the one seam between "decided" and "pushed"
  if [ -n "$DRY" ]; then echo "reattest (dry-run): would run: $*"; return 0; fi
  "$@"
}
ATTEMPTS=3; RETRY_DELAY="${REATTEST_RETRY_DELAY:-15}"
READ_ATTEMPTS=3; READ_RETRY_DELAY="${REATTEST_READ_RETRY_DELAY:-10}"
attest() { # <vuln|openvex> <ref> <cosign attest args...>: up to ATTEMPTS attempts, each failure named
  local what="$1" ref="$2" attempt; shift 2
  for attempt in $(seq 1 "$ATTEMPTS"); do
    if registry_write cosign attest "$@"; then return 0; fi
    [ "$attempt" -lt "$ATTEMPTS" ] || return 1
    retries=$((retries + 1)); retried_total=$((retried_total + 1))
    echo "::warning::reattest: cosign attest --type ${what} --replace failed for ${ref} (attempt ${attempt} of ${ATTEMPTS}); trying again in ${RETRY_DELAY}s"
    sleep "$RETRY_DELAY"
  done
  return 1
}
# <repo@manifest> <today's predicate.json> <work file prefix>: exit 0 when the
# attested report is kept; otherwise exit 1, and the reason to sign on stdout.
keeps_attested_report() {
  local ref="$1" today="$2" prefix="$3" n answer rc
  if ! cosign verify-attestation --type vuln --offline --certificate-oidc-issuer "$ISSUER" --certificate-identity-regexp "$VULN_IDENTITY" \
         "$ref" < /dev/null > "$prefix-envelopes.jsonl" 2> "$prefix-read.err"; then
    echo "no readable attested report: $(grep . "$prefix-read.err" | tail -n 1)"; return 1
  fi
  if ! jq -c '.payload | @base64d | fromjson | select(.predicateType == "https://cosign.sigstore.dev/attestation/vuln/v1") | .predicate' \
         "$prefix-envelopes.jsonl" > "$prefix.json" 2> "$prefix-read.err"; then
    echo "no readable attested report: $(grep . "$prefix-read.err" | tail -n 1)"; return 1
  fi
  n=$(grep -c . "$prefix.json")
  [ "$n" != 0 ] || { echo "no readable attested report: none of the vuln type came back"; return 1; }
  [ "$n" = 1 ] || { echo "$n attested reports, not one"; return 1; }
  answer=$("$HERE/compare-scan-reports.sh" "$prefix.json" "$today" "$REPORT_MAX_AGE" 2>&1); rc=$?
  [ "$rc" -ne 0 ] || [ "$answer" != unchanged ] || return 0
  # The last line is the comparison's own reason; its error marker is dropped,
  # because a comparison that failed leads to a signature, not to a failure.
  answer="${answer##*$'\n'}"; echo "${answer#::error::} (comparison exit $rc)"; return 1
}

declare -A tags_of=() manifests_of=() platform_of=() status_of=()
while IFS=$'\t' read -r repo tag digest platform manifest status; do
  [ -n "$repo" ] || continue
  key="${repo}@${digest}"
  case " ${tags_of[$key]:-} " in *" ${tag} "*) ;; *) tags_of[$key]="${tags_of[$key]:-} ${tag}" ;; esac
  case " ${manifests_of[$key]:-} " in *" ${manifest} "*) ;; *) manifests_of[$key]="${manifests_of[$key]:-} ${manifest}" ;; esac
  platform_of["${repo}@${manifest}"]="$platform"
  [ "$status" = "supported" ] && status_of[$key]=supported
  : "${status_of[$key]:=superseded}"
done < "$TSV"

digests=0; reattested=0; skipped=0; failed=0; retried_total=0; kept_total=0; attested_total=0
for key in $(printf '%s\n' "${!tags_of[@]}" | sort); do
  repo="${key%@*}"; digest="${key#*@}"; name="${repo##*/}"
  read -r -a tags <<< "${tags_of[$key]}"
  read -r -a manifests <<< "${manifests_of[$key]}"
  hex="${digest#sha256:}"; d12="${hex:0:12}"
  work="$OUT/reattest/${name}__${d12}"; mkdir -p "$work/out"
  digests=$((digests + 1)); retries=0
  echo "::group::re-attest ${repo}@${digest} (${status_of[$key]}, tags:${tags_of[$key]})"

  # 0. every platform manifest needs today's report, or the digest is skipped whole
  reports=(); missing=()
  for m in "${manifests[@]}"; do
    p="${platform_of[${repo}@${m}]}"
    f="$OUT/trivy/${name}__${d12}__${p//\//-}.json"
    [ -f "$f" ] || f="$OUT/trivy-superseded/${name}__${d12}__${p//\//-}.json"
    if [ -f "$f" ]; then reports+=("$f"); else missing+=("$m ($p)"); fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "::warning::reattest: ${repo}@${digest} skipped — no scan report today for ${missing[*]}; a document compiled from incomplete inputs would state as uncovered what was not looked at"
    skipped=$((skipped + 1))
    # What the registry shows on the digest, read once as step 2 reads it
    # (F69), so the status can tell "attested earlier, not re-checked today"
    # (openvex 1 or more) from "not attested" (0) and "unknown" (-1).
    skip_index=$(att_layers "$repo" "$digest")
    jq -cn --arg repo "$repo" --arg digest "$digest" --arg reason "missing report: ${missing[*]}" --argjson index "$skip_index" \
      '{repository:$repo, digest:$digest, skipped:$reason, openvex_before:{index:$index}}' >> "$RECORD"
    echo "::endgroup::"; continue
  fi

  # The definition that built this digest, from its build record (F25). The
  # helper names its own refusal on stderr; without a definition nothing is
  # attested for the digest.
  if ! definition=$("$DEFINITION_OF" "$repo" "$digest" "$ROOT"); then
    echo "::error::reattest: ${repo}@${digest}: its definition could not be read (scripts/definition-of.sh refused); nothing was attested for it"
    failed=$((failed + 1))
    jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"definition unreadable", retries:$retries}' >> "$RECORD"
    echo "::endgroup::"; continue
  fi

  # 1. today's scan reports, attested with --replace unless the attested one
  #    says the same and is young enough (Req 6.42)
  reports_attested=0; reports_kept=0; ok=true
  for i in "${!manifests[@]}"; do
    m="${manifests[$i]}"; f="${reports[$i]}"
    if ! "$HERE/convert-vuln-report.sh" "$f" "$work/vuln-${m#sha256:}.json" "$ROOT"; then
      echo "::error::reattest: the conversion of ${f} through scripts/convert-vuln-report.sh failed; its own error line says why"; ok=false; break
    fi
    # Req 6.55: the conversion leaves scanner.db empty, so the database this
    # report matched against is written in beside the scanner, exactly as the
    # release path does between its convert and its attest. Guarded like the
    # conversion above because this script runs without -e: a predicate whose
    # database could not be named is never attested, and the digest is counted
    # as failed rather than silently attested with an unnamed database.
    if ! "$HERE/fill-scanner-db.sh" "$work/vuln-${m#sha256:}.json"; then
      echo "::error::reattest: fill-scanner-db failed for $work/vuln-${m#sha256:}.json"; ok=false; break
    fi
    if why=$(keeps_attested_report "${repo}@${m}" "$work/vuln-${m#sha256:}.json" "$work/attested-vuln-${m#sha256:}"); then
      echo "reattest: ${repo}@${m}: the attested scan report has today's findings and is younger than ${REPORT_MAX_AGE} day(s), kept (Req 6.42)"
      reports_kept=$((reports_kept + 1)); kept_total=$((kept_total + 1)); continue
    fi
    echo "reattest: ${repo}@${m}: attesting today's scan report: ${why}"
    if attest vuln "${repo}@${m}" --yes --type vuln --replace --predicate "$work/vuln-${m#sha256:}.json" "${repo}@${m}"; then
      reports_attested=$((reports_attested + 1)); attested_total=$((attested_total + 1))
    else
      echo "::error::reattest: cosign attest --type vuln --replace failed for ${repo}@${m}"; ok=false; break
    fi
  done
  if [ "$ok" != true ]; then
    failed=$((failed + 1))
    jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"scan report attestation", retries:$retries}' >> "$RECORD"
    echo "::endgroup::"; continue
  fi

  # 2. what the digest carries today, and the previous document read only
  #    through verification (Req 6.58)
  before_index=$(att_layers "$repo" "$digest")
  before_manifests="{}"
  for m in "${manifests[@]}"; do
    before_manifests=$(jq -c --arg m "$m" --argjson v "$(att_layers "$repo" "$m")" '. + {($m): $v}' <<<"$before_manifests")
  done
  #    The read is tried again, up to READ_ATTEMPTS attempts, only where it can
  #    matter: the registry shows an OpenVEX attestation on the digest, or
  #    could not say whether there is one (the count is -1), and no document
  #    verified. A digest that carries none is read once, no pause.
  for read_attempt in $(seq 1 "$READ_ATTEMPTS"); do
    : > "$work/envelopes.jsonl"
    for id in "${OPENVEX_IDS[@]}"; do
      cosign verify-attestation --type openvex --certificate-oidc-issuer "$ISSUER" --certificate-identity "$id" \
        "${repo}@${digest}" 2>/dev/null >> "$work/envelopes.jsonl" || true
    done
    jq -c '.payload | @base64d | fromjson | select(.predicateType == "https://openvex.dev/ns") | .predicate' \
      "$work/envelopes.jsonl" 2>/dev/null > "$work/previous-docs.jsonl" || : > "$work/previous-docs.jsonl"
    previous_n=$(grep -c . "$work/previous-docs.jsonl" || true)
    [ "$previous_n" -eq 0 ] && [ "$(jq '.openvex' <<<"$before_index")" -ne 0 ] && [ "$read_attempt" -lt "$READ_ATTEMPTS" ] || break
    echo "reattest: ${repo}@${digest}: the registry shows an OpenVEX attestation, or could not say whether there is one, and no document verified (attempt ${read_attempt} of ${READ_ATTEMPTS}); reading again in ${READ_RETRY_DELAY}s"
    sleep "$READ_RETRY_DELAY"
  done
  if [ "$previous_n" -eq 0 ] && [ "$(jq '.openvex' <<<"$before_index")" -ne 0 ]; then
    echo "::error::reattest: ${repo}@${digest}: an OpenVEX attestation that the registry shows, or could not say whether there is one, could not be read through verification after ${READ_ATTEMPTS} attempts; the document was not re-attested, because compiling without it would stamp today as first seen for every statement (Req 6.40)"
    failed=$((failed + 1))
    jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"previous document unreadable", retries:$retries}' >> "$RECORD"
    echo "::endgroup::"; continue
  fi
  previous=""
  if [ "$previous_n" -eq 1 ]; then
    previous="$work/previous.json"; jq . "$work/previous-docs.jsonl" > "$previous"
  elif [ "$previous_n" -gt 1 ]; then
    # Several documents verified on one digest: the count is wrong (ADR 0004)
    # and the carry-forward input is their field-preserving merge (ADR 0003).
    parts=(); n=0
    while IFS= read -r line; do n=$((n + 1)); printf '%s\n' "$line" > "$work/previous-$n.json"; parts+=("$work/previous-$n.json"); done < "$work/previous-docs.jsonl"
    previous="$work/previous.json"
    if ! vexctl merge "${parts[@]}" > "$previous"; then
      echo "::error::reattest: vexctl merge of ${previous_n} previously attested documents failed for ${repo}@${digest}"
      failed=$((failed + 1))
      jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"previous documents merge", retries:$retries}' >> "$RECORD"
      echo "::endgroup::"; continue
    fi
  fi

  # 3. compile from the named inputs (Req 6.37)
  export COMPILE_VEX_SCAN_REPORTS="${reports[*]}" COMPILE_VEX_MANIFEST_DIGESTS="${manifests[*]}" \
         COMPILE_VEX_REPORT="$work/compile-report.json" COMPILE_VEX_ROOT="$ROOT"
  if [ -n "$previous" ]; then export COMPILE_VEX_PREVIOUS="$previous"; else unset COMPILE_VEX_PREVIOUS; fi
  if [ -n "${REATTEST_ISSUES:-}" ]; then export COMPILE_VEX_ISSUES="$REATTEST_ISSUES"; else unset COMPILE_VEX_ISSUES; fi
  if ! "$HERE/compile-vex.sh" "$ROOT/triage/vex" "$work/out" "$definition" "$digest" "${tags[@]}"; then
    echo "::error::reattest: compile-vex failed for ${repo}@${digest}"
    failed=$((failed + 1))
    jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"compile", retries:$retries}' >> "$RECORD"
    echo "::endgroup::"; continue
  fi
  unset COMPILE_VEX_SCAN_REPORTS COMPILE_VEX_MANIFEST_DIGESTS COMPILE_VEX_REPORT COMPILE_VEX_ROOT COMPILE_VEX_PREVIOUS COMPILE_VEX_ISSUES
  doc=""; for doc in "$work"/out/*.openvex.json; do break; done

  # 4. differs? canonical statement sets; document @id, timestamp and version
  #    are compile artefacts, not content (independent review 1.4)
  differs=$(python3 - "$doc" "${previous:-}" <<'PY'
import json, sys
def canon(path):
    if not path:
        return None
    doc = json.load(open(path))
    return sorted(json.dumps(st, sort_keys=True) for st in (doc.get("statements") or []))
new, old = canon(sys.argv[1]), canon(sys.argv[2])
print("true" if old is None or new != old else "false")
PY
)
  wrong_count=false
  [ "$(jq '.openvex' <<<"$before_index")" -eq 1 ] || wrong_count=true
  jq -e '[.[] | .openvex] | all(. == 1)' <<<"$before_manifests" >/dev/null || wrong_count=true
  did=false
  if [ "$differs" = true ] || [ "$wrong_count" = true ]; then
    reason=$([ "$differs" = true ] && echo "statement set differs" || echo "attestation count is not one")
    [ "$previous_n" -eq 0 ] && reason="no previously attested document"
    echo "reattest: ${repo}@${digest}: ${reason} — attesting with --replace on the digest and ${#manifests[@]} platform manifest(s) (Req 6.43)"
    if attest openvex "${repo}@${digest}" --yes --type openvex --replace --predicate "$doc" "${repo}@${digest}"; then
      did=true
      for m in "${manifests[@]}"; do
        attest openvex "${repo}@${m}" --yes --type openvex --replace --predicate "$doc" "${repo}@${m}" || { echo "::error::reattest: cosign attest --type openvex --replace failed for ${repo}@${m}"; did=false; break; }
      done
    else
      echo "::error::reattest: cosign attest --type openvex --replace failed for ${repo}@${digest}"
    fi
    if [ "$did" = true ]; then
      reattested=$((reattested + 1))
    else
      failed=$((failed + 1))
      jq -cn --arg repo "$repo" --arg digest "$digest" --argjson retries "$retries" '{repository:$repo, digest:$digest, failed:"openvex attestation", retries:$retries}' >> "$RECORD"
      echo "::endgroup::"; continue
    fi
  else
    echo "reattest: ${repo}@${digest}: statement set unchanged and exactly one attestation everywhere — nothing to write"
  fi

  # 5. the record, with the after-state and the Rekor retention measurement
  after_index=$(att_layers "$repo" "$digest")
  retained="[]"
  if [ "$did" = true ] && [ -z "$DRY" ]; then
    for idx in $(jq -r '.rekor[]' <<<"$before_index"); do
      if curl -fsS --max-time 30 "${REKOR}/api/v1/log/entries?logIndex=${idx}" -o /dev/null; then
        retained=$(jq -c --argjson i "$idx" '. + [{logIndex:$i, retained:true}]' <<<"$retained")
      else
        retained=$(jq -c --argjson i "$idx" '. + [{logIndex:$i, retained:false}]' <<<"$retained")
      fi
    done
  fi
  jq -cn --arg repo "$repo" --arg digest "$digest" --arg status "${status_of[$key]}" \
     --argjson tags "$(printf '%s\n' "${tags[@]}" | jq -R . | jq -s -c .)" \
     --argjson manifests "$(printf '%s\n' "${manifests[@]}" | jq -R . | jq -s -c .)" \
     --argjson reports "$reports_attested" --argjson kept "$reports_kept" --argjson previous "$previous_n" \
     --argjson before_index "$before_index" --argjson before_manifests "$before_manifests" \
     --argjson differs "$differs" --argjson wrong_count "$wrong_count" --argjson reattested "$did" \
     --argjson after_index "$after_index" --argjson rekor_retained "$retained" --argjson dry "$([ -n "$DRY" ] && echo true || echo false)" \
     --argjson retries "$retries" --slurpfile compile "$work/compile-report.json" \
     '{repository:$repo, digest:$digest, status:$status, tags:$tags, manifests:$manifests,
       reports_attested:$reports, reports_kept:$kept, previous_documents:$previous, retries:$retries,
       openvex_before:{index:$before_index, manifests:$before_manifests},
       differs:$differs, wrong_count:$wrong_count, reattested:$reattested, dry_run:$dry,
       openvex_after:{index:$after_index}, rekor_retained:$rekor_retained,
       compiled:{statements:($compile[0].compiled), affected:($compile[0].affected), under_investigation:($compile[0].under_investigation), lapsed:($compile[0].lapsed)}}' >> "$RECORD"
  echo "::endgroup::"
done

echo "reattest: ${digests} tag-referenced digest(s): ${reattested} re-attested, $((digests - reattested - skipped - failed)) unchanged, ${skipped} skipped, ${failed} failed, ${retried_total} retried write(s); scan reports: ${kept_total} kept, ${attested_total} attested"
[ "$failed" -eq 0 ] || exit 1
