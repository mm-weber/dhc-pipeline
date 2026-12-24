#!/usr/bin/env bash
# Tests for scripts/definition-lib.sh — the directory-to-published-name mapping.
#
# Worth its own suite because four readers share it and the failure mode is
# silent: a spelling this misses resolves to the directory name, which Trivy
# never produces, so the statement suppresses nothing and the compile reports
# clean. Each caller's own suite covers what it does with the answer; this covers
# the answer.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"
FAILURES=0
SB=""

check() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1"
  else echo "FAIL $1: expected '$2', got '$3'"; FAILURES=$((FAILURES+1)); fi
}
fresh() { SB=$(mktemp -d); }
def() { # $1 = directory under image/, $2.. = image.yaml lines
  mkdir -p "$SB/image/$1"
  local d="$1"; shift
  printf '%s\n' "$@" > "$SB/image/$d/image.yaml"
}

# --- published_repository ---------------------------------------------------

# 1: the shape every definition in the catalogue actually uses
fresh
def app 'image: ghcr.io/mm-weber/dhc/app' 'tags:' '  - 1.0.0-alpine3.23'
check "bare publish name" "ghcr.io/mm-weber/dhc/app" "$(published_repository "$SB/image/app/image.yaml")"

# 2: a trailing comment is annotation, not part of the name. Silent truncation
#    here would compare against a repository carrying '# note' and never match.
fresh
def app 'image: ghcr.io/mm-weber/dhc/app  # published private'
check "trailing comment stripped" "ghcr.io/mm-weber/dhc/app" "$(published_repository "$SB/image/app/image.yaml")"

# 3: quotes are YAML syntax, and Trivy's repository_url carries neither
fresh
def app "image: 'ghcr.io/mm-weber/dhc/app'"
check "single quotes stripped" "ghcr.io/mm-weber/dhc/app" "$(published_repository "$SB/image/app/image.yaml")"
fresh
def app 'image: "ghcr.io/mm-weber/dhc/app"'
check "double quotes stripped" "ghcr.io/mm-weber/dhc/app" "$(published_repository "$SB/image/app/image.yaml")"

# 4: `image:` is top-level. An indented one belongs to a build stage or a
#    container spec and is a different image entirely — matching it would resolve
#    a definition to something it merely consumes.
fresh
def app 'contents:' '  image: ghcr.io/other/thing' 'image: ghcr.io/mm-weber/dhc/app'
check "indented image: is not the publish name" "ghcr.io/mm-weber/dhc/app" "$(published_repository "$SB/image/app/image.yaml")"

# 5: no `image:` at all yields empty, so a caller can tell "nothing declared"
#    from a name. Every caller branches on that.
fresh
def app 'name: App 1.x'
check "no image: yields empty" "" "$(published_repository "$SB/image/app/image.yaml")"

# --- definitions_publishing ------------------------------------------------

# 6: one definition, one repository — the pre-variant case
fresh
def app 'image: ghcr.io/mm-weber/dhc/app'
def other 'image: ghcr.io/mm-weber/dhc/other'
check "resolves to the one definition" "image/app/image.yaml" "$(definitions_publishing "$SB" app)"

# 7: the runtime/variant pair. Both publish one repository, so the name resolves
#    to both and the tag is what separates them (Req 6.30).
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
def valkey-compat 'image: ghcr.io/mm-weber/dhc/valkey'
check "a variant pair resolves to both" \
  "image/valkey-compat/image.yaml
image/valkey/image.yaml" "$(definitions_publishing "$SB" valkey)"

# 8: and the variant's DIRECTORY name resolves to nothing. It names a real
#    directory, which is why keying on directories accepted it, and Trivy never
#    produces it — the statement would pass review and suppress nothing.
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
def valkey-compat 'image: ghcr.io/mm-weber/dhc/valkey'
check "a directory name is not a published name" "" "$(definitions_publishing "$SB" valkey-compat)"

# 9: keyed on the repository, not on a `-<variant>` suffix — the three
#    cert-manager definitions are one monorepo and three repositories, so they
#    are correctly not a set.
fresh
def cert-manager-controller 'image: ghcr.io/mm-weber/dhc/cert-manager-controller'
def cert-manager-webhook 'image: ghcr.io/mm-weber/dhc/cert-manager-webhook'
check "monorepo siblings are not a set" \
  "image/cert-manager-controller/image.yaml" "$(definitions_publishing "$SB" cert-manager-controller)"

# 10: a repository that ends in the name but under a different registry path is
#     still a match — the purl name is the last segment, which is all Trivy has.
fresh
def app 'image: ghcr.io/somebody/else/app'
check "match is on the last segment" "image/app/image.yaml" "$(definitions_publishing "$SB" app)"

# 11: no image/ tree is not an error. lint-vex-product.sh turns the empty result
#     into its Req 6.17 violation; a non-zero exit here would abort the caller
#     under `set -e` before it could say which statement was wrong.
fresh
definitions_publishing "$SB" app >/dev/null; rc=$?
check "no image tree exits 0" "0" "$rc"
check "no image tree yields nothing" "" "$(definitions_publishing "$SB" app)"

# 12: nor is a name nothing publishes, for the same reason — and this is the
#     path every Req 6.17 violation arrives through.
fresh
def app 'image: ghcr.io/mm-weber/dhc/app'
definitions_publishing "$SB" nope >/dev/null; rc=$?
check "unknown name exits 0" "0" "$rc"

# --- the cross-origin checksum helpers (Req 3.8 to 3.10; task 11.3) ----------

A=$(printf 'a%.0s' $(seq 64)); B=$(printf 'b%.0s' $(seq 64))
check "shas_agree: three equal digests agree" "0" "$(shas_agree x "pinned=$A" "served=$A" "statement=$A" >/dev/null; echo $?)"
check "shas_agree: a differing value is named" "grafana arm64: pinned ${A:0:12}…, served ${B:0:12}… do not agree" "$(shas_agree "grafana arm64" "pinned=$A" "served=$B"; true)"
check "shas_agree: a missing value is named as none" "x: pinned ${A:0:12}…, statement none do not agree" "$(shas_agree x "pinned=$A" "statement="; true)"
check "shas_agree: a non-digest is not a match" "1" "$(shas_agree x "pinned=$A" "served=oops" >/dev/null; echo $?)"
stmt='{"packages":[{"os":"linux","arch":"amd64","url":"https://dl.grafana.com/grafana/release/13.1.5/grafana_13.1.5_1_linux_amd64.tar.gz","sha256":"'"$A"'","links":[{"rel":"self"}]},{"arch":"arm64","url":"https://dl.grafana.com/grafana/release/13.1.5/grafana_13.1.5_1_linux_arm64.tar.gz","sha256":"'"$B"'"}]}'
check "versions_api_sha: the linux amd64 tarball's sha256" "$A" "$(versions_api_sha "$stmt" amd64)"
check "versions_api_sha: arm64" "$B" "$(versions_api_sha "$stmt" arm64)"
check "versions_api_sha: no such package yields empty" "" "$(versions_api_sha "$stmt" riscv64)"
check "versions_api_sha: not JSON yields empty" "" "$(versions_api_sha "<html>" amd64)"
check "version_statement_url: grafana's known origin" "https://grafana.com/api/grafana/versions/13.1.5" "$(version_statement_url dl.grafana.com 13.1.5)"
check "version_statement_url: unknown host, no override: empty" "" "$(version_statement_url dl.example.com 1.0)"
check "version_statement_url: the override serves any host" "file:///tmp/api/1.0" "$(DHC_VERSIONS_API=file:///tmp/api version_statement_url dl.example.com 1.0)"

# --- the active set (Req 1.13, 1.19; task 14.1) ------------------------------
# catalogue-policy.yaml's `active_set:` names each definition the catalogue
# builds, tracks, tests and publishes; this is its one reader. Malformed input
# is a refusal by name rather than an empty answer, because an empty matrix
# looks exactly like a catalogue with nothing to do.
policy() { printf '%s\n' "$@" > "$SB/catalogue-policy.yaml"; }

# 13: the declared list, in declared order, one per line
fresh
def app 'image: ghcr.io/acme/imgs/app'
def db 'image: ghcr.io/acme/imgs/db'
def db-compat 'image: ghcr.io/acme/imgs/db'
policy 'release:' '  public: true' 'active_set:' '  - db' '  - app' '  - db-compat'
check "active_definitions: the declared names in declared order" "$(printf 'db\napp\ndb-compat')" "$(active_definitions "$SB")"
check "active_definitions: exit 0 on a well-formed set" "0" "$(active_definitions "$SB" >/dev/null 2>&1; echo $?)"

# 14: a definition directory the set does not name is simply not active;
#     the reader neither adds it nor complains (deactivation is the switch)
fresh
def app 'image: ghcr.io/acme/imgs/app'
def old 'image: ghcr.io/acme/imgs/old'
policy 'active_set:' '  - app'
check "active_definitions: an unlisted directory is inactive, not an error" "app" "$(active_definitions "$SB" 2>/dev/null)"

# 15: an entry with no image/<name>/image.yaml is refused naming the entry
#     (Req 1.19), not passed on as a matrix row that fails somewhere else
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set:' '  - app' '  - typo'
out=$(active_definitions "$SB" 2>&1); rc=$?
check "active_definitions: a name with no definition directory is refused (exit 2)" "2" "$rc"
case "$out" in *"typo"*"image/typo/image.yaml"*) check "active_definitions: the refusal names the entry and the missing file" "ok" "ok" ;;
  *) check "active_definitions: the refusal names the entry and the missing file" "names typo and image/typo/image.yaml" "$out" ;; esac

# 16: a duplicate entry is refused, so a matrix never builds one twice
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set:' '  - app' '  - app'
out=$(active_definitions "$SB" 2>&1); rc=$?
check "active_definitions: a duplicate entry is refused (exit 2)" "2" "$rc"
case "$out" in *"app"*"twice"*|*"app"*"duplicate"*) check "active_definitions: the refusal names the duplicate" "ok" "ok" ;;
  *) check "active_definitions: the refusal names the duplicate" "names app as duplicate" "$out" ;; esac

# 17: no active_set, or an empty one, is a refusal: Req 1.14 makes the set the
#     SOLE source of candidates, so "nothing declared" must not read as
#     "nothing to build" (the schedule branch would silently rebuild nothing,
#     the review 1.10 failure shape again)
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'release:' '  public: true'
out=$(active_definitions "$SB" 2>&1); rc=$?
check "active_definitions: a policy file without active_set is refused (exit 2)" "2" "$rc"
case "$out" in *active_set*) check "active_definitions: the refusal names active_set" "ok" "ok" ;;
  *) check "active_definitions: the refusal names active_set" "names active_set" "$out" ;; esac
policy 'active_set: []'
check "active_definitions: an empty active_set is refused (exit 2)" "2" "$(active_definitions "$SB" >/dev/null 2>&1; echo $?)"
policy 'active_set: grafana'
check "active_definitions: a scalar active_set is refused (exit 2)" "2" "$(active_definitions "$SB" >/dev/null 2>&1; echo $?)"

# 18: no policy file at all is a refusal too, by path
fresh
def app 'image: ghcr.io/acme/imgs/app'
out=$(active_definitions "$SB" 2>&1); rc=$?
check "active_definitions: no catalogue-policy.yaml is refused (exit 2)" "2" "$rc"
case "$out" in *catalogue-policy.yaml*) check "active_definitions: the refusal names the policy file" "ok" "ok" ;;
  *) check "active_definitions: the refusal names the policy file" "names catalogue-policy.yaml" "$out" ;; esac

# --- the mapping the matrices need (Req 1.14, 1.18, 5.2; task 14.2) ----------

# 19: source_repository: the GitHub owner/repo of the first git+ source, the
#     name Renovate groups bumps under (Req 3.3); a tarball has none
fresh
def cm 'image: ghcr.io/acme/imgs/cm' 'contents:' '  builds:' '    - contents:' '        files:' '          - url: git+https://github.com/cert-manager/cert-manager.git#v1.21.1' '            checksum: abc'
def app 'image: ghcr.io/acme/imgs/app' '          - url: "git+https://github.com/acme/app#v0.1.0"'
def tarball 'image: ghcr.io/acme/imgs/tarball' '          - url: https://dl.example.com/release/1.0/app_linux_amd64.tar.gz'
check "source_repository: .git suffix and ref stripped" "cert-manager/cert-manager" "$(source_repository "$SB/image/cm/image.yaml")"
check "source_repository: quoted url without .git" "acme/app" "$(source_repository "$SB/image/app/image.yaml")"
check "source_repository: a tarball has no source repository" "" "$(source_repository "$SB/image/tarball/image.yaml")"

# 20: chart_deploys: the definitions a chart's chart.yaml declares it deploys,
#     in declared order; a chart.yaml without the list yields nothing
fresh
mkdir -p "$SB/chart/cm" "$SB/chart/bare"
printf 'upstream:\n  name: cert-manager\n  repository: https://charts.example\n  version: v1\ndeploys:\n  - cm-controller\n  - cm-webhook\n' > "$SB/chart/cm/chart.yaml"
printf 'upstream:\n  name: x\n  repository: https://charts.example\n  version: v1\n' > "$SB/chart/bare/chart.yaml"
check "chart_deploys: the declared list in order" "$(printf 'cm-controller\ncm-webhook')" "$(chart_deploys "$SB/chart/cm/chart.yaml")"
check "chart_deploys: no deploys list yields nothing" "" "$(chart_deploys "$SB/chart/bare/chart.yaml")"

# 21: active_components: each chart directory whose deploys list meets the
#     active set, as "<chart>\t<active definitions it deploys>"; a chart
#     deploying only inactive definitions is not a component today, and one
#     deploying a mix keeps only its active definitions
fresh
def app 'image: ghcr.io/acme/imgs/app'
def cm-a 'image: ghcr.io/acme/imgs/cm-a'
def cm-b 'image: ghcr.io/acme/imgs/cm-b'
def old 'image: ghcr.io/acme/imgs/old'
mkdir -p "$SB/chart/app" "$SB/chart/cm" "$SB/chart/old"
printf 'deploys: [app]\n' > "$SB/chart/app/chart.yaml"
printf 'deploys: [cm-b, cm-a, old]\n' > "$SB/chart/cm/chart.yaml"
printf 'deploys: [old]\n' > "$SB/chart/old/chart.yaml"
policy 'active_set: [app, cm-a, cm-b]'
check "active_components: charts meeting the active set, with their active definitions" "$(printf 'app\tapp\ncm\tcm-b cm-a')" "$(active_components "$SB")"
check "active_components: exit 0" "0" "$(active_components "$SB" >/dev/null 2>&1; echo $?)"
policy 'active_set: [app, typo]'
check "active_components: a malformed active set is the reader's refusal (exit 2)" "2" "$(active_components "$SB" >/dev/null 2>&1; echo $?)"

# --- the declared tags (Req 6.61; task 15.8) --------------------------------
# definition_tags <image.yaml> -> the tags: list, one per line, declared
# order; nothing without the key. The same reading the enumeration makes
# (supported = a current definition lists the tag), shared since D8 so the
# page's definitions list and the enumeration cannot read differently.
fresh; def app 'image: ghcr.io/mm-weber/dhc/app' 'tags:' '  - 1-alpine3.23' '  - "1.2-alpine3.23"' "  - '1.2.3-alpine3.23' # full" 'variant: runtime'
check "definition_tags: declared order, quotes and comments dropped" "1-alpine3.23,1.2-alpine3.23,1.2.3-alpine3.23" "$(definition_tags "$SB/image/app/image.yaml" | paste -sd,)"
fresh; def app 'image: ghcr.io/mm-weber/dhc/app' 'variant: runtime'
check "definition_tags: no tags key, nothing" "" "$(definition_tags "$SB/image/app/image.yaml")"
fresh; def app 'image: ghcr.io/mm-weber/dhc/app' 'tags: [1-alpine3.23, 1.2-alpine3.23]'
check "definition_tags: flow style reads the same" "1-alpine3.23,1.2-alpine3.23" "$(definition_tags "$SB/image/app/image.yaml" | paste -sd,)"

# --- the functional proof per definition (Req 5.8 to 5.10; task 17.2) --------
# catalogue-policy.yaml's `proofs:` map names, per definition, how it is proven:
# kind chart or none; a none entry carries its reason and nothing else.

# 22: a none entry for an active definition prints its line: name, kind, reason, tab-separated
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none' '    reason: drill fixture'
check "proof_entries: a none entry prints name, kind and reason" "$(printf 'app\tnone\tdrill fixture')" "$(proof_entries "$SB")"
check "proof_entries: exit 0 on a well-formed map" "0" "$(proof_entries "$SB" >/dev/null 2>&1; echo $?)"

# 23: nothing declared is nothing printed: no proofs: key, or an empty map, both exit 0 with no output
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]'
check "proof_entries: no proofs key prints nothing" "" "$(proof_entries "$SB" 2>/dev/null)"
check "proof_entries: no proofs key exits 0" "0" "$(proof_entries "$SB" >/dev/null 2>&1; echo $?)"
policy 'active_set: [app]' 'proofs: {}'
check "proof_entries: an empty proofs map prints nothing" "" "$(proof_entries "$SB" 2>/dev/null)"
check "proof_entries: an empty proofs map exits 0" "0" "$(proof_entries "$SB" >/dev/null 2>&1; echo $?)"

# 24: an entry of kind chart prints the name and the kind with an empty reason
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: chart'
check "proof_entries: a chart entry prints name, chart and an empty reason" "$(printf 'app\tchart\t')" "$(proof_entries "$SB")"

# 25: a kind the catalogue does not implement is refused by name (Req 5.10): exit 2, the entry named, nothing printed
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: smoke'
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: an unknown kind is refused (exit 2)" "2" "$rc"
case "$out" in *"app"*"smoke"*"Req 5.10"*) check "proof_entries: the refusal names the entry, the kind and Req 5.10" "ok" "ok" ;;
  *) check "proof_entries: the refusal names the entry, the kind and Req 5.10" "names app, smoke and Req 5.10" "$out" ;; esac
check "proof_entries: a refused map prints no entry line" "" "$(proof_entries "$SB" 2>/dev/null)"
#     since the amendment of 2026-12-15 (design Decision 14; Req 5.13) a smoke check is no kind of proof: every active definition declares
#     one under the smoke: map, beside its proof. kind smoke stays refused (Req 5.10), and the refusal says where a check is declared and
#     no longer names smoke as the next kind
if grep '^::error' <<<"$out" | grep -qF -- "declared under smoke:" && ! grep -qF -- "names smoke as the next" <<<"$out"; then check "proof_entries: the refusal of kind smoke points to the smoke: map, not to a next kind" "ok" "ok"
else check "proof_entries: the refusal of kind smoke points to the smoke: map, not to a next kind" "an ::error line holding 'declared under smoke:', and nothing holding 'names smoke as the next'" "$out"; fi

# 26: a none entry without a reason is refused by name (Req 5.10): absent, or an empty string
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none'
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: a none entry without reason is refused (exit 2)" "2" "$rc"
case "$out" in *"app"*"reason"*"Req 5.10"*) check "proof_entries: the refusal names the entry, reason and Req 5.10" "ok" "ok" ;;
  *) check "proof_entries: the refusal names the entry, reason and Req 5.10" "names app, reason and Req 5.10" "$out" ;; esac
check "proof_entries: a none without reason prints no entry line" "" "$(proof_entries "$SB" 2>/dev/null)"
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none' '    reason: ""'
check "proof_entries: an empty reason is refused (exit 2)" "2" "$(proof_entries "$SB" >/dev/null 2>&1; echo $?)"

# 27: an entry naming a definition outside the active set is refused by name (Req 5.10): a declaration for nothing is a stale record
fresh
def app 'image: ghcr.io/acme/imgs/app'
def old 'image: ghcr.io/acme/imgs/old'
policy 'active_set: [app]' 'proofs:' '  old:' '    kind: none' '    reason: retired fixture'
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: an entry for an inactive definition is refused (exit 2)" "2" "$rc"
case "$out" in *"old"*"active"*"Req 5.10"*) check "proof_entries: the refusal names the entry, the active set and Req 5.10" "ok" "ok" ;;
  *) check "proof_entries: the refusal names the entry, the active set and Req 5.10" "names old, active and Req 5.10" "$out" ;; esac
check "proof_entries: an inactive entry prints no entry line" "" "$(proof_entries "$SB" 2>/dev/null)"

# 28: a proofs: that is not a map, or an entry that is not a map, is refused by name (Req 5.10), never a traceback
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  - app'
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: a proofs list is refused (exit 2)" "2" "$rc"
case "$out" in *"proofs"*"map"*"Req 5.10"*) check "proof_entries: the refusal names proofs, the map shape and Req 5.10" "ok" "ok" ;;
  *) check "proof_entries: the refusal names proofs, the map shape and Req 5.10" "names proofs, map and Req 5.10" "$out" ;; esac
check "proof_entries: a proofs list prints no entry line" "" "$(proof_entries "$SB" 2>/dev/null)"
policy 'active_set: [app]' 'proofs:' '  app: none'
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: a scalar entry is refused (exit 2)" "2" "$rc"
case "$out" in *"app"*"Req 5.10"*) check "proof_entries: the refusal names the scalar entry and Req 5.10" "ok" "ok" ;;
  *) check "proof_entries: the refusal names the scalar entry and Req 5.10" "names app and Req 5.10" "$out" ;; esac

# 28a: a none reason of more than one line is refused by name (Req 5.10): each entry is printed as one tab-separated line, so
#      everything after the first line would be lost. Newlines at the ends alone do not count: a block of one line is one line
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none' '    reason: |' '      the chart follows the first publish' '      second line, it will never get a chart'
out=$(proof_entries "$SB" 2>"$SB/stderr"); rc=$?; err=$(cat "$SB/stderr")
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none' '    reason: |' '      drill fixture'
one="$(proof_entries "$SB") lines=$(proof_entries "$SB" | wc -l | tr -d ' ')"
if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qE "^::error.*proof_entries: proofs entry 'app'.*one line.*Req 5\.10" <<<"$err" && [ "$one" = "$(printf 'app\tnone\tdrill fixture lines=1')" ]; then
  check "proof_entries: a reason of more than one line is refused, a one-line block prints as one line" "ok" "ok"
else check "proof_entries: a reason of more than one line is refused, a one-line block prints as one line" \
  "two lines: rc=2, no entry line, an ::error naming app, one line and Req 5.10; one-line block: app<tab>none<tab>drill fixture lines=1" \
  "two lines: rc=$rc stdout=$out stderr=$err; one-line block: $one"; fi

# 28b: the one-line rule holds for the reason of every entry, not only of kind none (Req 5.10): a chart entry's reason is printed too,
#      so a line break in it writes a second line, which here reads as a none proof of 'other'
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: chart' '    reason: "x\nother\tnone\tsmuggled"'
out=$(proof_entries "$SB" 2>"$SB/stderr"); rc=$?; err=$(cat "$SB/stderr")
if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qE "^::error.*proof_entries: proofs entry 'app'.*one line.*Req 5\.10" <<<"$err"; then
  check "proof_entries: a chart entry's reason of more than one line is refused" "ok" "ok"
else check "proof_entries: a chart entry's reason of more than one line is refused" \
  "rc=2, no entry line, an ::error naming app, one line and Req 5.10" "rc=$rc stdout=$out stderr=$err"; fi

# 28c: the rule counts the reason with the whitespace at its ends stripped: blank lines before and after its one line are accepted
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: none' '    reason: |+' '' '      drill fixture' '' ''
out=$(proof_entries "$SB" 2>&1); rc=$?
check "proof_entries: a none reason with blank lines around its one line prints as one line" \
  "$(printf 'app\tnone\tdrill fixture') rc=0 lines=1" "$out rc=$rc lines=$(proof_entries "$SB" 2>/dev/null | wc -l | tr -d ' ')"

# 29: proof_of: an active definition no entry names is proved by a chart, the default
fresh
def app 'image: ghcr.io/acme/imgs/app'
def db 'image: ghcr.io/acme/imgs/db'
policy 'active_set: [app, db]' 'proofs:' '  db:' '    kind: none' '    reason: drill fixture'
check "proof_of: an undeclared active definition is chart" "chart" "$(proof_of "$SB" app)"
check "proof_of: exit 0 for an undeclared definition" "0" "$(proof_of "$SB" app >/dev/null 2>&1; echo $?)"

# 30: proof_of: a declared definition answers with its entry's line
fresh
def app 'image: ghcr.io/acme/imgs/app'
def db 'image: ghcr.io/acme/imgs/db'
policy 'active_set: [app, db]' 'proofs:' '  db:' '    kind: none' '    reason: drill fixture'
check "proof_of: a declared definition prints its entry line" "$(printf 'db\tnone\tdrill fixture')" "$(proof_of "$SB" db)"

# 31: proof_of: a refused map is that refusal, never a default answer
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' 'proofs:' '  app:' '    kind: smoke'
out=$(proof_of "$SB" app 2>&1); rc=$?
check "proof_of: a refused map exits 2" "2" "$rc"
case "$out" in *"app"*"smoke"*"Req 5.10"*) check "proof_of: the refusal is the reader's, naming the entry" "ok" "ok" ;;
  *) check "proof_of: the refusal is the reader's, naming the entry" "names app, smoke and Req 5.10" "$out" ;; esac
check "proof_of: a refused map prints no answer" "" "$(proof_of "$SB" app 2>/dev/null)"

# --- the removed list (requirements check, finding F8) -----------------------
# catalogue-policy.yaml's `removed:` list records each published pair
# (definition directory, repository) that left the tree; removed_pairs is its
# one reader. A list it cannot read is a refusal by name, never an empty
# answer: an empty answer drops the repository out of the daily checks, which
# is the finding itself.

# 32: removed_pairs: two entries print definition and repository, tab-separated,
#     in declared order (a date quoted or not; one definition may have left two
#     repositories); no section, or an empty list, prints nothing; a malformed
#     section is refused: exit 2, nothing on stdout (not even the well-formed
#     first entry), one ::error line on stderr and no other, naming the entry's
#     number and the problem
REMOVED_1=('removed:' '  - definition: db' '    repository: ghcr.io/acme/imgs/zeta' '    date: 2026-11-24' '    reason: renamed')
removed_refused() { # label, what the ::error line names (a regular expression), policy lines
  local label="$1" names="$2" out err rc; shift 2
  policy 'active_set: [app]' "$@"
  out=$(removed_pairs "$SB" 2>"$SB/stderr"); rc=$?; err=$(cat "$SB/stderr")
  check "removed_pairs: $label: exit 2, nothing on stdout, one line on stderr" "rc=2 stdout= lines=1" "rc=$rc stdout=$out lines=$(wc -l < "$SB/stderr" | tr -d ' ')"
  if grep -qE "^::error.*($names)" <<<"$err"; then check "removed_pairs: $label: the ::error line names it" "ok" "ok"
  else check "removed_pairs: $label: the ::error line names it" "::error naming $names" "$err"; fi
}
removed_second() { # label, what the line names after the entry's number, the second entry's lines
  local label="$1" names="$2"; shift 2
  removed_refused "$label" "entry #?2[^0-9].*($names)" "${REMOVED_1[@]}" "$@"
}
E_DEF='  - definition: app'; E_REPO='    repository: ghcr.io/acme/imgs/app'; E_DATE='    date: 2026-12-01'; E_REASON='    reason: retired'
fresh
def app 'image: ghcr.io/acme/imgs/app'
policy 'active_set: [app]' "${REMOVED_1[@]}" '  - definition: db' '    repository: ghcr.io/acme/imgs/alpha' '    date: "2026-12-01"' '    reason: retired'
check "removed_pairs: two entries in declared order, exit 0" "$(printf 'db\tghcr.io/acme/imgs/zeta\ndb\tghcr.io/acme/imgs/alpha\nrc=0')" "$(removed_pairs "$SB" 2>/dev/null; echo "rc=$?")"
policy 'active_set: [app]'
check "removed_pairs: no section prints nothing, exit 0" "rc=0" "$(removed_pairs "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [app]' 'removed: []'
check "removed_pairs: an empty list prints nothing, exit 0" "rc=0" "$(removed_pairs "$SB" 2>&1; echo "rc=$?")"
removed_refused "a section that is not a list" "removed.*list" 'removed:' '  db: ghcr.io/acme/imgs/db'
removed_second "an entry that is not a map" "map" '  - ghcr.io/acme/imgs/app'
removed_second "no definition" "definition" "  - repository: ghcr.io/acme/imgs/app" "$E_DATE" "$E_REASON"
removed_second "no repository" "repository" "$E_DEF" "$E_DATE" "$E_REASON"
removed_second "no date" "date" "$E_DEF" "$E_REPO" "$E_REASON"
removed_second "no reason" "reason" "$E_DEF" "$E_REPO" "$E_DATE"
removed_second "an extra key" "successor" "$E_DEF" "$E_REPO" "$E_DATE" "$E_REASON" '    successor: other'
removed_second "a definition that is a path" "definition" '  - definition: image/app' "$E_REPO" "$E_DATE" "$E_REASON"
removed_second "the definition .." "definition" '  - definition: ..' "$E_REPO" "$E_DATE" "$E_REASON"
removed_second "a repository with a tag" "repository" "$E_DEF" '    repository: ghcr.io/acme/imgs/app:1.0.0' "$E_DATE" "$E_REASON"
removed_second "a repository with a digest" "repository" "$E_DEF" "    repository: ghcr.io/acme/imgs/app@sha256:$A" "$E_DATE" "$E_REASON"
removed_second "a repository without a host" "repository" "$E_DEF" '    repository: app' "$E_DATE" "$E_REASON"
removed_second "a date with a time" "date" "$E_DEF" "$E_REPO" '    date: 2026-12-01T10:00:00Z' "$E_REASON"
removed_second "a quoted date with a time" "date" "$E_DEF" "$E_REPO" '    date: "2026-12-01T10:00:00Z"' "$E_REASON"
removed_second "an empty reason" "reason" "$E_DEF" "$E_REPO" "$E_DATE" '    reason: ""'
removed_second "a blank reason" "reason" "$E_DEF" "$E_REPO" "$E_DATE" '    reason: "  "'
removed_second "a duplicate pair" "twice|duplicate" '  - definition: db' '    repository: ghcr.io/acme/imgs/zeta' "$E_DATE" "$E_REASON"

# 33: removed_pairs: a key written twice is refused, for PyYAML keeps the last
#     value silently: a second top-level section hides the first one's entries,
#     a repeated key in an entry hides the repository it names. Nor is a missing
#     policy file, a section without a value or the definition . an empty answer
TWICE='twice|duplicate|repeat|more than once'
removed_refused "two removed sections, the second empty" "removed_pairs: .*removed.*($TWICE)|removed_pairs: .*($TWICE).*removed" "${REMOVED_1[@]}" 'removed: []'
removed_refused "two removed sections, the first empty" "removed_pairs: .*removed.*($TWICE)|removed_pairs: .*($TWICE).*removed" 'removed: []' "${REMOVED_1[@]}"
removed_second "an entry with two repositories" "repository.*($TWICE)|($TWICE).*repository" "$E_DEF" "$E_REPO" '    repository: ghcr.io/acme/imgs/other' "$E_DATE" "$E_REASON"
removed_second "an entry with two definitions" "definition.*($TWICE)|($TWICE).*definition" "$E_DEF" '    definition: other' "$E_REPO" "$E_DATE" "$E_REASON"
removed_refused "a section without a value" "removed_pairs: .*removed.*list" 'removed:'
removed_second "the definition ." "definition" '  - definition: .' "$E_REPO" "$E_DATE" "$E_REASON"
rm "$SB/catalogue-policy.yaml"
out=$(removed_pairs "$SB" 2>"$SB/stderr"); rc=$?
check "removed_pairs: no policy file: exit 2, nothing on stdout, one ::error line naming it" "rc=2 stdout= lines=1 named=1" "rc=$rc stdout=$out lines=$(wc -l < "$SB/stderr" | tr -d ' ') named=$(grep -c '^::error.*catalogue-policy\.yaml' "$SB/stderr")"

# 34: removed_pairs: what a repository's host is (a dot, a port or localhost) and
#     what its path is; a value of another type; a file that is no policy. An
#     impossible date is the YAML reader's own error and is refused like one.
removed_second "a repository that is only a host" "repository" "$E_DEF" '    repository: ghcr.io' "$E_DATE" "$E_REASON"
removed_second "a host without dot, port or localhost" "repository" "$E_DEF" '    repository: app/x' "$E_DATE" "$E_REASON"
removed_second "upper case in a repository's path" "repository" "$E_DEF" '    repository: ghcr.io/acme/Imgs/app' "$E_DATE" "$E_REASON"
removed_second "a reason that is a number" "reason" "$E_DEF" "$E_REPO" "$E_DATE" '    reason: 5'
removed_second "a definition that is a number" "definition" '  - definition: 5' "$E_REPO" "$E_DATE" "$E_REASON"
removed_refused "an impossible date, unquoted" "removed_pairs: .*(month|calendar day)" "${REMOVED_1[@]}" "$E_DEF" "$E_REPO" '    date: 2026-13-45' "$E_REASON"
removed_refused "broken YAML" "removed_pairs: .*YAML" "${REMOVED_1[@]}" '  - definition: [app'
policy '- active_set' '- removed'
out=$(removed_pairs "$SB" 2>"$SB/stderr"); rc=$?
check "removed_pairs: a policy that is a list: exit 2, nothing on stdout, one ::error line naming it" "rc=2 stdout= lines=1 named=1" "rc=$rc stdout=$out lines=$(wc -l < "$SB/stderr" | tr -d ' ') named=$(grep -c '^::error.*removed_pairs: .*map' "$SB/stderr")"
for R in registry.acme.io:5000/imgs/app registry:5000/app localhost:5000/app localhost/app; do
  policy 'active_set: [app]' 'removed:' "$E_DEF" "    repository: $R" "$E_DATE" "$E_REASON"
  check "removed_pairs: the repository $R is accepted" "$(printf 'app\t%s\nrc=0' "$R")" "$(removed_pairs "$SB" 2>&1; echo "rc=$?")"
done

# 35: an entry may carry served_by, whose one value is the string upstream (a
#     fork's record of upstream's repository): removed_pairs prints a marked
#     entry like any other, removed_upstream prints the marked ones alone, in
#     the same form. Any other value, or the key twice, is refused by both, as
#     is every other malformed list: removed_upstream has no validation of its own
E_UP='    served_by: upstream'
policy 'active_set: [app]' "${REMOVED_1[@]}" "$E_DEF" "$E_REPO" "$E_DATE" "$E_REASON" "$E_UP" \
  '  - served_by: "upstream"' '    definition: db' '    repository: ghcr.io/acme/imgs/alpha' "$E_DATE" "$E_REASON"
check "removed_pairs: marked entries print like the others" "$(printf 'db\tghcr.io/acme/imgs/zeta\napp\tghcr.io/acme/imgs/app\ndb\tghcr.io/acme/imgs/alpha\nrc=0')" "$(removed_pairs "$SB" 2>&1; echo "rc=$?")"
check "removed_upstream: the marked entries alone, declared order" "$(printf 'app\tghcr.io/acme/imgs/app\ndb\tghcr.io/acme/imgs/alpha\nrc=0')" "$(removed_upstream "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [app]' "${REMOVED_1[@]}"
check "removed_upstream: no marked entry prints nothing, exit 0" "rc=0" "$(removed_upstream "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [app]'
check "removed_upstream: no section prints nothing, exit 0" "rc=0" "$(removed_upstream "$SB" 2>&1; echo "rc=$?")"
upstream_refused() { # label, the policy just refused by removed_pairs: removed_upstream's refusal is the same one
  local out rc
  out=$(removed_upstream "$SB" 2>"$SB/stderr2"); rc=$?
  check "removed_upstream: $1: exit 2, nothing on stdout, removed_pairs' line" "rc=2 stdout= $(cat "$SB/stderr")" "rc=$rc stdout=$out $(cat "$SB/stderr2")"
}
marked() { printf '%s\n' "${REMOVED_1[@]}" "$E_UP" "$E_DEF" "$E_REPO" "$E_DATE" "$E_REASON" "$@"; } # further lines of the second entry
for V in mirror Upstream '"upstream "' '"upstream\n"' '""' null '' true '[upstream]' '{upstream: true}'; do
  removed_refused "served_by: $V" "entry #?2[^0-9].*served_by" "$(marked "    served_by: $V")"
  upstream_refused "served_by: $V"
done
removed_refused "served_by twice" "entry #?2[^0-9].*(served_by.*($TWICE)|($TWICE).*served_by)" "$(marked "$E_UP" "$E_UP")"
upstream_refused "served_by twice"
removed_refused "served_by twice, the first another value" "entry #?2[^0-9].*served_by" "$(marked '    served_by: mirror' "$E_UP")"
upstream_refused "served_by twice, the first another value"
removed_refused "an extra key beside served_by" "entry #?2[^0-9].*successor" "$(marked "$E_UP" '    successor: other')"
upstream_refused "an extra key beside served_by"
removed_refused "an unmarked entry without a reason after a marked one" "entry #?2[^0-9].*reason" "${REMOVED_1[@]}" "$E_UP" "$E_DEF" "$E_REPO" "$E_DATE"
upstream_refused "an unmarked entry without a reason after a marked one"
removed_refused "a pair declared twice, marked once" "entry #?2[^0-9].*(twice|duplicate)" "${REMOVED_1[@]}" '  - definition: db' '    repository: ghcr.io/acme/imgs/zeta' "$E_DATE" "$E_REASON" "$E_UP"
upstream_refused "a pair declared twice, marked once"
rm "$SB/catalogue-policy.yaml"
out=$(removed_upstream "$SB" 2>"$SB/stderr"); rc=$?
check "removed_upstream: no policy file: exit 2, nothing on stdout, one ::error line naming it" "rc=2 stdout= lines=1 named=1" "rc=$rc stdout=$out lines=$(wc -l < "$SB/stderr" | tr -d ' ') named=$(grep -c '^::error.*catalogue-policy\.yaml' "$SB/stderr")"

# --- push_selection -----------------------------------------------------------

# 36: push_selection: the push-time selection build.yml's affected-definitions
#     job and apply-tags.sh share. A changed path picks a definition on a push
#     to main when it is image/<name>/image.yaml and nothing else: no README
#     beside it, no image.yaml one directory deeper, nothing outside image/.
#     Several definitions print one line each in input order; no input is no
#     output and exit 0
check "push_selection: image/valkey/image.yaml picks valkey" "$(printf 'valkey\timage/valkey/image.yaml\nrc=0')" "$(printf '%s\n' image/valkey/image.yaml | push_selection; echo "rc=$?")"
for P in image/valkey/README.md image/valkey/sub/image.yaml docs/x.md .github/workflows/build.yml chart/valkey/chart.yaml; do
  check "push_selection: $P picks nothing" "rc=0" "$(printf '%s\n' "$P" | push_selection; echo "rc=$?")"
done
check "push_selection: several definitions, one line each, input order" \
  "$(printf 'valkey\timage/valkey/image.yaml\napp\timage/app/image.yaml\nvalkey-compat\timage/valkey-compat/image.yaml\nrc=0')" \
  "$(printf '%s\n' image/valkey/image.yaml image/valkey/README.md image/app/image.yaml docs/x.md image/valkey-compat/image.yaml | push_selection; echo "rc=$?")"
check "push_selection: empty input prints nothing, exit 0" "rc=0" "$(push_selection </dev/null; echo "rc=$?")"

# --- the removed repositories no definition publishes (Req 6.68) ---------------
# removed_unpublished is the one reader of which repositories of the removed
# list no current definition publishes to (spec item 40, RED/GREEN-167): the
# status tool reads their open rows as removed (Req 6.68), so a repository
# printed here by mistake drops live findings out of the numbers, and one
# missed is carried open for ever. Keyed on the repository an image.yaml
# publishes to, never on the entry's directory.

# 37: removed_unpublished: each repository of the removed list that no
#     image/*/image.yaml publishes to, once, sorted (LC_ALL=C), one per line,
#     exit 0, nothing on stderr. A served_by: upstream entry counts like any
#     other. A repository a definition in the tree publishes to is not printed,
#     whichever directory publishes it, active or not. No section, or an empty
#     list, prints nothing. A list removed_pairs refuses is that refusal: its
#     ::error line, nothing on stdout, exit 2. An image.yaml that cannot be
#     read is an ::error line naming it, nothing on stdout, a non-zero exit
DRILL=('  - definition: drill-app' '    repository: ghcr.io/mm-weber/dhc/drill-app' '    date: 2026-11-08' '    reason: the live-drill fixture, retired with pull request 378 (task 16.16)')
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
def valkey-compat 'image: ghcr.io/mm-weber/dhc/valkey'
policy 'active_set: [valkey, valkey-compat]' 'removed:' "${DRILL[@]}"
check "removed_unpublished: drill-app's entry, no image/drill-app: its repository, exit 0" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [valkey, valkey-compat]' 'removed:' "${DRILL[@]}" \
  '  - definition: valkey-alpine' '    repository: ghcr.io/mm-weber/dhc/valkey' '    date: 2026-10-02' '    reason: folded into valkey'
check "removed_unpublished: an old pair of the repository valkey and valkey-compat publish to is not printed" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
fresh
def valkey-compat 'name: Valkey, compat' 'image: "ghcr.io/mm-weber/dhc/valkey"  # a -compat tag of the runtime repository'
policy 'active_set: [valkey-compat]' 'removed:' "${DRILL[@]}" \
  '  - definition: valkey' '    repository: ghcr.io/mm-weber/dhc/valkey' '    date: 2026-12-01' '    reason: the runtime retired, the compat variant kept'
check "removed_unpublished: valkey's entry while image/valkey-compat still publishes to its repository: not printed" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
def drill-app-v2 'image: ghcr.io/mm-weber/dhc/drill-app'
policy 'active_set: [valkey-compat, drill-app-v2]' 'removed:' "${DRILL[@]}"
check "removed_unpublished: a second definition still publishing to drill-app's repository: nothing, exit 0" \
  "rc=0" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
def grafana 'image: ghcr.io/mm-weber/dhc/grafana'
policy 'active_set: [valkey]' 'removed:' "${DRILL[@]}" \
  '  - definition: grafana-oss' '    repository: ghcr.io/mm-weber/dhc/grafana' '    date: 2026-09-30' '    reason: renamed to grafana'
check "removed_unpublished: a definition outside the active set still publishes, its repository is not printed" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [valkey]' 'removed:' \
  '  - definition: valkey' '    repository: ghcr.io/mm-weber/dhc/valkey-server' '    date: 2026-10-15' '    reason: the repository renamed to valkey'
check "removed_unpublished: an entry whose directory is still there, publishing elsewhere: its repository" \
  "$(printf 'ghcr.io/mm-weber/dhc/valkey-server\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [valkey]' 'removed:' "${DRILL[@]}" \
  '  - definition: drill-app-compat' '    repository: ghcr.io/mm-weber/dhc/drill-app' '    date: 2026-11-08' '    reason: retired with drill-app'
check "removed_unpublished: two entries naming one repository print it once" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [valkey]' 'removed:' "${DRILL[@]}" \
  '  - definition: hardened-app-legacy' '    repository: ghcr.io/mm-weber/dhc/hardened-app-legacy' '    date: 2026-10-20' '    reason: replaced by hardened-app' \
  '  - definition: cert-manager-acmesolver' '    repository: ghcr.io/mm-weber/dhc/cert-manager-acmesolver' '    date: 2026-11-02' '    reason: no chart deploys it'
check "removed_unpublished: sorted, not in declared order" \
  "$(printf 'ghcr.io/mm-weber/dhc/cert-manager-acmesolver\nghcr.io/mm-weber/dhc/drill-app\nghcr.io/mm-weber/dhc/hardened-app-legacy\nrc=0')" \
  "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
fresh
def grafana 'image: ghcr.io/example/dhc/grafana'
def valkey 'image: ghcr.io/example/dhc/valkey'
policy 'active_set: [grafana, valkey]' 'removed:' \
  '  - definition: grafana' '    repository: ghcr.io/mm-weber/dhc/grafana' '    date: 2026-12-01' '    reason: the repository of upstream, this fork publishes its own' '    served_by: upstream' \
  '  - definition: valkey' '    repository: ghcr.io/mm-weber/dhc/valkey' '    date: 2026-12-01' '    reason: the repository of upstream, this fork publishes its own' '    served_by: upstream' \
  "${DRILL[@]}"
check "removed_unpublished: served_by: upstream entries print like any other (a fork that moved its image: lines)" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nghcr.io/mm-weber/dhc/grafana\nghcr.io/mm-weber/dhc/valkey\nrc=0')" \
  "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [grafana, valkey]'
check "removed_unpublished: no removed section prints nothing, exit 0" "rc=0" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
policy 'active_set: [grafana, valkey]' 'removed: []'
check "removed_unpublished: an empty list prints nothing, exit 0" "rc=0" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
fresh
policy 'removed:' "${DRILL[@]}"
check "removed_unpublished: no image tree: every repository of the list, exit 0" \
  "$(printf 'ghcr.io/mm-weber/dhc/drill-app\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"
unpublished_refused() { # label, policy lines: removed_unpublished's refusal is removed_pairs' own
  local label="$1" out rc; shift
  policy 'active_set: [valkey]' "$@"
  removed_pairs "$SB" >/dev/null 2>"$SB/want"
  out=$(removed_unpublished "$SB" 2>"$SB/stderr"); rc=$?
  check "removed_unpublished: $label: exit 2, nothing on stdout, removed_pairs' line" "rc=2 stdout= $(cat "$SB/want")" "rc=$rc stdout=$out $(cat "$SB/stderr")"
}
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
unpublished_refused "an entry without a reason after drill-app's" 'removed:' "${DRILL[@]}" \
  '  - definition: hardened-app-legacy' '    repository: ghcr.io/mm-weber/dhc/hardened-app-legacy' '    date: 2026-10-20'
unpublished_refused "served_by: mirror" 'removed:' "${DRILL[@]}" '    served_by: mirror'
unpublished_refused "a section that is not a list" 'removed:' '  drill-app: ghcr.io/mm-weber/dhc/drill-app'
rm "$SB/catalogue-policy.yaml"
removed_pairs "$SB" >/dev/null 2>"$SB/want"
out=$(removed_unpublished "$SB" 2>"$SB/stderr"); rc=$?
check "removed_unpublished: no policy file: exit 2, nothing on stdout, removed_pairs' line" "rc=2 stdout= $(cat "$SB/want")" "rc=$rc stdout=$out $(cat "$SB/stderr")"
fresh
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
mkdir -p "$SB/image/valkey-compat"
ln -sf /proc/self/mem "$SB/image/valkey-compat/image.yaml" # every reader, root too, gets an I/O error (check-removed_test.sh)
policy 'active_set: [valkey, valkey-compat]' 'removed:' "${DRILL[@]}"
out=$(removed_unpublished "$SB" 2>"$SB/stderr"); rc=$?
check "removed_unpublished: an image.yaml that cannot be read: a non-zero exit, nothing on stdout, an ::error line naming it" \
  "failed=1 stdout= named=1" \
  "failed=$((rc != 0)) stdout=$out named=$(grep -q '^::error.*image/valkey-compat/image\.yaml' "$SB/stderr" && echo 1 || echo 0)"

# 38: removed_unpublished: a repository counts as published only when a
#     definition publishes to exactly that name, the whole line, never to a
#     name it is the beginning of (review of PR G, finding 3). A repository
#     hidden by a longer published name keeps its rows open without a word.
#     Example: image/cert-manager-controller publishes to
#     ghcr.io/mm-weber/dhc/cert-manager-controller; a removed
#     ghcr.io/mm-weber/dhc/cert-manager is still printed. The other way
#     round too: image/valkey publishes to ghcr.io/mm-weber/dhc/valkey, a
#     removed ghcr.io/mm-weber/dhc/valkey-bundle is printed
fresh
def cert-manager-controller 'image: ghcr.io/mm-weber/dhc/cert-manager-controller'
def valkey 'image: ghcr.io/mm-weber/dhc/valkey'
policy 'active_set: [cert-manager-controller, valkey]' 'removed:' \
  '  - definition: cert-manager' '    repository: ghcr.io/mm-weber/dhc/cert-manager' '    date: 2026-11-02' '    reason: split into the controller, cainjector and webhook images' \
  '  - definition: valkey-bundle' '    repository: ghcr.io/mm-weber/dhc/valkey-bundle' '    date: 2026-11-02' '    reason: folded into valkey'
check "removed_unpublished: a removed name that begins a published one, and a published name that begins a removed one: both printed" \
  "$(printf 'ghcr.io/mm-weber/dhc/cert-manager\nghcr.io/mm-weber/dhc/valkey-bundle\nrc=0')" "$(removed_unpublished "$SB" 2>&1; echo "rc=$?")"

# --- the smoke check per definition (Req 5.13; task 17.5) --------------------
# catalogue-policy.yaml's `smoke:` map holds, per active definition, how its
# image is started once before it is published: the text the start must print,
# its arguments, and its entrypoint where the image's own must be replaced.
# smoke_check <root> <definition> is the map's one reader: one line per field,
# key and value separated by a tab, the text first, then each argument, then
# each part of the entrypoint, in declared order. The text is printed as
# written: ${VERSION} is the start's to replace, not the reader's.

# 39: valkey's real check prints its text and its one argument, the text exactly as written:
#     ${VERSION} literal, and the trailing blank kept, which keeps v=9.2.2 from matching v=9.2.20
fresh
def valkey 'image: ghcr.io/acme/imgs/valkey'
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
check "smoke_check: the text as written, its trailing blank kept, then the argument" "$(printf "text\tv=\${VERSION} \narg\t--version")" "$(smoke_check "$SB" valkey)"
check "smoke_check: exit 0 on a declared check" "0" "$(smoke_check "$SB" valkey >/dev/null 2>&1; echo $?)"

# 40: grafana's real check replaces the image's entrypoint, grafana server, with grafana, to which --version prints the version and
#     starts no server: the entrypoint's part comes last, after the text and the argument. The keys are written in the spec table's
#     order, entrypoint first, so the order printed is the reader's and not the file's
fresh
def grafana 'image: ghcr.io/acme/imgs/grafana'
policy 'active_set: [grafana]' 'smoke:' '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'"
check "smoke_check: the text, the argument, then the entrypoint's part" "$(printf "text\tgrafana version \${VERSION}\narg\t--version\nentrypoint\tgrafana")" "$(smoke_check "$SB" grafana)"
check "smoke_check: exit 0 on a check that replaces the entrypoint" "0" "$(smoke_check "$SB" grafana >/dev/null 2>&1; echo $?)"

# 41: an active definition the map does not name is refused by name (Req 5.13): exit 2, nothing on stdout, and on stderr one ::error
#     line naming it, never a trace. The start of an image without a check must stop the build with a reason the log's reader can act on.
#     The line is matched as a line, from its start, so the name and the criterion spread over a trace's lines do not count
fresh
def grafana 'image: ghcr.io/acme/imgs/grafana'
def valkey 'image: ghcr.io/acme/imgs/valkey'
policy 'active_set: [grafana, valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
err=$(smoke_check "$SB" grafana 2>&1 >/dev/null); rc=$?
check "smoke_check: a definition without a check is refused (exit 2)" "2" "$rc"
check "smoke_check: a definition without a check prints no check line" "" "$(smoke_check "$SB" grafana 2>/dev/null)"
if [ "$(grep -c '^::error file=catalogue-policy\.yaml::smoke_check: .*grafana.*Req 5\.13' <<<"$err")" -eq 1 ]; then check "smoke_check: the refusal is one ::error line naming grafana and Req 5.13" "ok" "ok"
else check "smoke_check: the refusal is one ::error line naming grafana and Req 5.13" "one line starting '::error file=catalogue-policy.yaml::smoke_check: ' naming grafana and Req 5.13" "$err"; fi
if ! grep -q '^Traceback' <<<"$err"; then check "smoke_check: the refusal is no Python trace" "ok" "ok"
else check "smoke_check: the refusal is no Python trace" "no line starting 'Traceback'" "$err"; fi

# 42: a text holding a line break is refused by name (Req 5.13): the output is one line per field, so a start reading it would take the
#     text's first line for the whole and drop the rest, a check asking less than it says, without a word. The YAML is double-quoted, so
#     its \n is a real line break in the parsed text. Exit 2, nothing on stdout, one ::error line naming valkey, no trace, matched as in 41
fresh
def valkey 'image: ghcr.io/acme/imgs/valkey'
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: \"v=\${VERSION}\\nmore\""
err=$(smoke_check "$SB" valkey 2>&1 >/dev/null); rc=$?
check "smoke_check: a text holding a line break is refused (exit 2)" "2" "$rc"
check "smoke_check: a text holding a line break prints no check line" "" "$(smoke_check "$SB" valkey 2>/dev/null)"
if [ "$(grep -c '^::error file=catalogue-policy\.yaml::smoke_check: .*valkey.*Req 5\.13' <<<"$err")" -eq 1 ]; then check "smoke_check: the line break's refusal is one ::error line naming valkey and Req 5.13" "ok" "ok"
else check "smoke_check: the line break's refusal is one ::error line naming valkey and Req 5.13" "one line starting '::error file=catalogue-policy.yaml::smoke_check: ' naming valkey and Req 5.13" "$err"; fi
if ! grep -q '^Traceback' <<<"$err"; then check "smoke_check: the line break's refusal is no Python trace" "ok" "ok"
else check "smoke_check: the line break's refusal is no Python trace" "no line starting 'Traceback'" "$err"; fi

# 43: an argument holding a line break is refused by name (Req 5.13), as the text is in 42: the start reads one argument per line, so this
#     one would be cut in two and the image started with arguments nobody declared. The text is sound; the YAML is double-quoted, so the
#     argument's \n is a real line break. Exit 2, nothing on stdout, one ::error line naming valkey, no trace, matched as in 41
fresh
def valkey 'image: ghcr.io/acme/imgs/valkey'
policy 'active_set: [valkey]' 'smoke:' '  valkey:' "    args: [\"--version\\nmore\"]" "    text: 'v=\${VERSION} '"
err=$(smoke_check "$SB" valkey 2>&1 >/dev/null); rc=$?
check "smoke_check: an argument holding a line break is refused (exit 2)" "2" "$rc"
check "smoke_check: an argument holding a line break prints no check line" "" "$(smoke_check "$SB" valkey 2>/dev/null)"
if [ "$(grep -c '^::error file=catalogue-policy\.yaml::smoke_check: .*valkey.*Req 5\.13' <<<"$err")" -eq 1 ]; then check "smoke_check: the argument's refusal is one ::error line naming valkey and Req 5.13" "ok" "ok"
else check "smoke_check: the argument's refusal is one ::error line naming valkey and Req 5.13" "one line starting '::error file=catalogue-policy.yaml::smoke_check: ' naming valkey and Req 5.13" "$err"; fi
if ! grep -q '^Traceback' <<<"$err"; then check "smoke_check: the argument's refusal is no Python trace" "ok" "ok"
else check "smoke_check: the argument's refusal is no Python trace" "no line starting 'Traceback'" "$err"; fi

# 44: an entrypoint part holding a line break is refused by name (Req 5.13), as an argument is in 43: the start reads one part per line, so
#     this one would be cut in two and the image started with a program nobody declared. The text and the argument are sound; the YAML is
#     double-quoted, so the part's \n is a real line break. Exit 2, nothing on stdout, one ::error line naming grafana, no trace, matched as in 41
fresh
def grafana 'image: ghcr.io/acme/imgs/grafana'
policy 'active_set: [grafana]' 'smoke:' '  grafana:' "    entrypoint: [\"grafana\\nserver\"]" '    args: [--version]' "    text: 'grafana version \${VERSION}'"
err=$(smoke_check "$SB" grafana 2>&1 >/dev/null); rc=$?
check "smoke_check: an entrypoint part holding a line break is refused (exit 2)" "2" "$rc"
check "smoke_check: an entrypoint part holding a line break prints no check line" "" "$(smoke_check "$SB" grafana 2>/dev/null)"
if [ "$(grep -c '^::error file=catalogue-policy\.yaml::smoke_check: .*grafana.*Req 5\.13' <<<"$err")" -eq 1 ]; then check "smoke_check: the entrypoint's refusal is one ::error line naming grafana and Req 5.13" "ok" "ok"
else check "smoke_check: the entrypoint's refusal is one ::error line naming grafana and Req 5.13" "one line starting '::error file=catalogue-policy.yaml::smoke_check: ' naming grafana and Req 5.13" "$err"; fi
if ! grep -q '^Traceback' <<<"$err"; then check "smoke_check: the entrypoint's refusal is no Python trace" "ok" "ok"
else check "smoke_check: the entrypoint's refusal is no Python trace" "no line starting 'Traceback'" "$err"; fi

# --- the definitions whose smoke check changed (Req 5.14; task 17.5) ---------
# smoke_changed <base policy file> <head policy file> names, one per line,
# sorted, each definition whose smoke check differs between the two files:
# added in the head, removed from it, or edited in any of its text, arguments
# and entrypoint. build.yml's affected-definitions step builds them on a pull
# request, as it builds the image an accepted-risk file names (Req 6.9). It
# takes two files, not a root: the build hands it the base's text through
# `git show` into a file.

# 45: valkey's text edited and hardened-app's check added are named, sorted, though the head declares hardened-app after valkey;
#     grafana's real check, the same in both files, is not. Exit 0, compared whole
fresh
printf '%s\n' 'active_set: [grafana, valkey]' 'smoke:' \
  '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '" \
  '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'" > "$SB/base.yaml"
printf '%s\n' 'active_set: [grafana, hardened-app, valkey]' 'smoke:' \
  '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'" \
  '  valkey:' '    args: [--version]' "    text: 'Valkey server v=\${VERSION} '" \
  '  hardened-app:' "    text: 'hardened-app \${VERSION} listening on :8080'" > "$SB/head.yaml"
check "smoke_changed: an edited text and an added check are named, sorted; an unchanged check is not" \
  "$(printf 'hardened-app\nvalkey\nrc=0')" "$(smoke_changed "$SB/base.yaml" "$SB/head.yaml" 2>&1; echo "rc=$?")"

# 46: a check removed, an argument edited and an entrypoint edited are each named, though no text changed: hardened-app's check is gone
#     from the head while hardened-app stays active, valkey is started with --help, grafana with grafana-server. A comparison of the text
#     alone names hardened-app only; a walk over the head's names alone misses hardened-app. Exit 0, compared whole
fresh
printf '%s\n' 'active_set: [grafana, hardened-app, valkey]' 'smoke:' \
  '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'" \
  '  hardened-app:' "    text: 'hardened-app \${VERSION} listening on :8080'" \
  '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '" > "$SB/base.yaml"
printf '%s\n' 'active_set: [grafana, hardened-app, valkey]' 'smoke:' \
  '  grafana:' '    entrypoint: [grafana-server]' '    args: [--version]' "    text: 'grafana version \${VERSION}'" \
  '  valkey:' '    args: [--help]' "    text: 'v=\${VERSION} '" > "$SB/head.yaml"
check "smoke_changed: a removed check, an edited argument and an edited entrypoint are each named" \
  "$(printf 'grafana\nhardened-app\nvalkey\nrc=0')" "$(smoke_changed "$SB/base.yaml" "$SB/head.yaml" 2>&1; echo "rc=$?")"

# 47: the pull request that adds the map: its base has no smoke: key at all, as main has before this track's pull request, and its head
#     holds two checks, valkey declared first. Both are named, sorted. This is how the pull request that brings the seven checks builds
#     and starts all seven. Exit 0, compared whole: a base read as doc["smoke"] stops on the missing key and prints no name
fresh
printf '%s\n' 'active_set: [grafana, valkey]' > "$SB/base.yaml"
printf '%s\n' 'active_set: [grafana, valkey]' 'smoke:' \
  '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '" \
  '  grafana:' '    entrypoint: [grafana]' '    args: [--version]' "    text: 'grafana version \${VERSION}'" > "$SB/head.yaml"
check "smoke_changed: a base without a smoke: key names every check of the head" \
  "$(printf 'grafana\nvalkey\nrc=0')" "$(smoke_changed "$SB/base.yaml" "$SB/head.yaml" 2>&1; echo "rc=$?")"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
