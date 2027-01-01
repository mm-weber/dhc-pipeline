#!/usr/bin/env bash
# Tests for scripts/lint-pins.sh — self-contained sandbox, no fixture files.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-pins.sh"
FAILURES=0

# Every definition declares an authenticity class (Req 1.10, task 11.2). The
# fixtures predate that and are line-anchored, so a fixture without a marker
# gets one appended, fitting its archetype; the cases about the marker itself
# write their own.
mark_fixtures() {
  local f cls
  [ -e "$SB/.no-mark" ] && return 0
  for f in "$SB"/image/*/image.yaml; do
    [ -f "$f" ] || continue
    grep -q '# authenticity:' "$f" && continue
    if grep -qE 'url:[[:space:]]*["'\'']?git\+' "$f"; then cls=signed-tag
    elif grep -qE 'url:[[:space:]]*["'\'']?https?://' "$f"; then cls=cross-origin-checksum
    else cls=signed-tag; fi
    printf '# authenticity: %s\n' "$cls" >> "$f"
  done
}
run_case() { # name, expected_exit, expect_substring(optional) — sandbox in $SB
  local name="$1" expected="$2" substr="${3:-}"
  local out rc
  mark_fixtures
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

# A case that reads a shipped example runs where that example is, and prints a
# skip line where it was removed. The example's directory decides: with it
# there, or with image/ itself not found, the case runs and fails on its own.
in_tree() { # example directory (image/<name>), case name
  [ -d "$HERE/../$1" ] || [ ! -d "$HERE/../${1%/*}" ] && return 0
  echo "skip $2: $1 is not in this tree"; return 1
}

fresh() { SB=$(mktemp -d); mkdir -p "$SB/image/app" "$SB/chart/app/config" "$SB/policies/tests"; }
DIGEST="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
SYNTAX="# syntax=dhi.io/build:2-alpine3.22@${DIGEST}"
# per-arch tarball pins (grafana 13.1.7's, amd64 and arm64)
SHA64_AMD=7c168c1fe147e5f3550fa15e5f59362bde5719ab98c905a91a37aa969203c92f
SHA64_ARM=25a9f6d3eb090c6520a76fae2b20a2574e115b1faa40da8b0747e7b7211f6536

# 1: digest-pinned definition + chart values pass
fresh
printf '%s\nbase: ghcr.io/mm-weber/dhc/base@%s\n' "$SYNTAX" "$DIGEST" > "$SB/image/app/image.yaml"
printf 'image: ghcr.io/mm-weber/dhc/app@%s\n' "$DIGEST" > "$SB/chart/app/config/values.yaml"
run_case "digest-pinned passes" 0

# 2: tag-only reference fails, names the ref and the file
fresh
printf 'image: ghcr.io/mm-weber/dhc/app:1.0.0\n' > "$SB/chart/app/config/values.yaml"
run_case "tag-only fails naming ref" 1 "ghcr.io/mm-weber/dhc/app:1.0.0"
run_case "tag-only fails naming file" 1 "chart/app/config/values.yaml"
run_case "failure cites convention" 1 "CONVENTIONS.md"

# 3: :latest fails
fresh
printf 'image: ghcr.io/mm-weber/dhc/app:latest\n' > "$SB/chart/app/config/values.yaml"
run_case ":latest fails" 1 ":latest"

# 4: tag plus digest passes
fresh
printf 'image: ghcr.io/mm-weber/dhc/app:1.0.0@%s\n' "$DIGEST" > "$SB/chart/app/config/values.yaml"
run_case "tag+digest passes" 0

# 5: bare reference without tag or digest fails (implicit latest)
fresh
printf 'image: ghcr.io/mm-weber/dhc/app\n' > "$SB/chart/app/config/values.yaml"
run_case "bare ref fails" 1 "ghcr.io/mm-weber/dhc/app"

# 6: only image/ and chart/ are scanned (policy fixtures may hold bad refs)
fresh
printf 'image: ghcr.io/mm-weber/dhc/app:1.0.0\n' > "$SB/policies/tests/resources.yaml"
run_case "policies/ not scanned" 0

# 7: nested keys with indentation are caught
fresh
printf 'spec:\n  template:\n    image: docker.io/library/nginx:1.27\n' > "$SB/chart/app/config/values.yaml"
run_case "indented key caught" 1 "nginx:1.27"

# --- definition rules (decision A, ADR 0001) ---

# 8: full valid definition passes (pinned syntax, pinned uses, git+checksum)
fresh
cat > "$SB/image/app/image.yaml" <<EOF
$SYNTAX
vars:
  VERSION: 1.0.0
contents:
  builds:
    - name: app
      uses: dhi.io/golang:1.26.4-alpine3.23-dev@$DIGEST
      contents:
        files:
          - url: git+https://github.com/mm-weber/app.git#v1.0.0
            checksum: 73f83dfd5f84221455606ad7c3813d4f0ec1330d
      pipeline:
        - name: build
          uses: go/build@v1
EOF
run_case "valid definition passes" 0

# 9: syntax line without digest fails
fresh
printf '# syntax=dhi.io/build:2-alpine3.22\nvars:\n  VERSION: 1.0.0\n' > "$SB/image/app/image.yaml"
run_case "unpinned syntax line fails" 1 "syntax"

# 10: definition file without any syntax line fails
fresh
printf 'vars:\n  VERSION: 1.0.0\n' > "$SB/image/app/image.yaml"
run_case "missing syntax line fails" 1 "syntax"

# 11: uses with registry host but no digest fails
fresh
printf '%s\ncontents:\n  builds:\n    - uses: dhi.io/golang:1.26-alpine3.23-dev\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "unpinned builder uses fails" 1 "dhi.io/golang:1.26-alpine3.23-dev"

# 12: action uses (no registry host) is NOT an image ref, passes
fresh
printf '%s\ncontents:\n  builds:\n    - pipeline:\n        - uses: go/bump@v2\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "action uses not flagged" 0

# 13: git+ source without checksum fails
fresh
printf '%s\nfiles:\n  - url: git+https://github.com/x/y.git#v1\n    path: /src\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "git source without checksum fails" 1 "checksum"

# 14: definition top-level image: is the PUBLISH name — bare ref passes
#     (it declares the VERSION its tags are compared with, review F28 point 5)
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ntags:\n  - 1-alpine3.23\n  - 1.0-alpine3.23\n  - 1.0.0-alpine3.23\nvars:\n  VERSION: 1.0.0\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "definition publish name passes" 0

# 15: definition publish name must NOT carry a tag (tags live under tags:)
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app:1.0.0\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "tagged publish name fails" 1 "publish name"

# 16: indented image: inside a definition still needs a digest
fresh
printf '%s\nspec:\n  image: docker.io/library/nginx:1.27\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "indented image in definition caught" 1 "nginx:1.27"

# 17: Helm-template image ref in an owned chart is not a literal pin — passes
# (the digest lives in values.yaml; kyverno gates the rendered manifests)
fresh
mkdir -p "$SB/chart/app/templates"
printf 'image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}@{{ .Values.image.digest }}"\n' > "$SB/chart/app/templates/deployment.yaml"
run_case "helm-template image ref not flagged" 0

# 18: release tags must be valid OCI references. An upstream that versions with
# semver build metadata (grafana ships v13.0.1+security-01) yields a tag docker
# refuses with "invalid reference format" — the build separator has to be '_'.
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ntags:\n  - 13.0.1+security-01-alpine3.23\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "tag with '+' fails" 1 "13.0.1+security-01-alpine3.23"
run_case "tag with '+' cites OCI validity" 1 "not a valid OCI tag"

# 19: the '_' form of the same tag is valid and passes (at the VERSION it
#     states, review F28 point 5)
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ntags:\n  - 13-alpine3.23\n  - 13.0-alpine3.23\n  - 13.0.1_security-01-alpine3.23\nvars:\n  VERSION: 13.0.1+security-01\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "tag with '_' passes" 0

# 20: a tag may not start with '.' or '-' (OCI: first char is alnum or '_')
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ntags:\n  - .1.0.0-alpine3.23\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "tag starting with '.' fails" 1 "not a valid OCI tag"

# 21: the tag check is scoped to the definition's own top-level tags: block —
# a nested tags: (e.g. chart values) is not a release tag list
fresh
printf 'tags:\n  - not+a+release+tag\n' > "$SB/chart/app/config/values.yaml"
run_case "chart-side tags: not treated as OCI tags" 0

# --- version coherence (docs/CONVENTIONS.md "A bump PR must leave the
#     definition coherent", Req 7.4) ---
#
# Incident and mechanism live in docs/CONVENTIONS.md (Upstream tracking):
# Renovate's regex manager turns ONE of the up-to-a-dozen places a definition
# states its version; a refresh postUpgradeTask that refuses still lets the
# PR open half-edited (PR #36: the url path moved to 13.1.3, every other
# field still 13.1.2 — caught one paid image build later as a checksum
# mismatch). So: every version a definition states must be the version its
# vars: VERSION declares.

# A definition coherent at $1 — every version-bearing field agreeing. The cases
# below each break exactly one, so a failure names the field that drifted. Its
# tarball download carries a path: and a sha256sum -c step on it (review F6,
# cluster 3.12): a cross-origin-checksum definition without them is refused.
coherent_defn() { # version -> definition on stdout
  local v="$1" tag="${1//+/_}" major minor
  major="${v%%.*}"; minor="$(printf '%s' "$v" | cut -d. -f1,2)"
  cat <<EOF
$SYNTAX
image: ghcr.io/mm-weber/dhc/app
tags:
  - ${major}-alpine3.23
  - $(printf '%s' "$tag" | cut -d. -f1,2)-alpine3.23
  - ${tag}-alpine3.23
vars:
  SEMVER_MAJOR_VERSION: "${major}"
  SEMVER_MAJOR_MINOR_VERSION: "${minor}"
  SEMVER_VERSION: ${v}
  VERSION: ${v}
  APP_SHA256: '#{ target.arch == "amd64" ? "${SHA64_AMD}" : "${SHA64_ARM}" }'
contents:
  builds:
    - name: app
      contents:
        files:
          - url: https://dl.example.com/app/release/${v}/app_${v}_30900078095_linux_\${target.arch}.tar.gz
            path: \${source.dir}/app.tar.gz
            spdx:
              name: app
              version: ${v}
              packages:
                - name: app
                  purl: pkg:generic/app@${v}
      pipeline:
        - name: verify checksum
          runs: |
            echo "\${APP_SHA256}  \${source.dir}/app.tar.gz" | sha256sum -c -
environment:
  APP_VERSION: ${v}
EOF
}

# 22: a coherent definition passes — including SEMVER_MAJOR_* truncations
# ("13", "13.1" under 13.1.2): derivations, not disagreements
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
run_case "coherent definition passes" 0

# 23: PR #36 exactly — the url path moved, its filename did not
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#release/13.1.2/#release/13.1.3/#' "$SB/image/app/image.yaml"
run_case "partial url bump fails" 1 "13.1.3"
run_case "partial url bump names the declared version" 1 "13.1.2"
run_case "partial url bump cites the convention" 1 "CONVENTIONS.md"
run_case "partial url bump names the file" 1 "image/app/image.yaml"

# 24: the inverse — filename moved, path did not. Same defect, other half.
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#app_13.1.2_#app_13.1.3_#' "$SB/image/app/image.yaml"
run_case "partial url filename bump fails" 1 "13.1.3"

# 25: a release tag left behind
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  - 13.1.2-alpine3.23#  - 13.1.1-alpine3.23#' "$SB/image/app/image.yaml"
run_case "stale release tag fails" 1 "13.1.1"

# 26: SEMVER_VERSION left behind
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  SEMVER_VERSION: 13.1.2#  SEMVER_VERSION: 13.1.1#' "$SB/image/app/image.yaml"
run_case "stale SEMVER_VERSION fails" 1 "SEMVER_VERSION"
run_case "stale SEMVER_VERSION emits a line-anchored annotation" 1 "::error file=image/app/image.yaml,line=10::"

# 27: the SPDX version — what lands in the SBOM of a published image
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^              version: 13.1.2#              version: 13.1.1#' "$SB/image/app/image.yaml"
run_case "stale spdx version fails" 1 "13.1.1"

# 28: the purl — the package identity the published SBOM asserts; a stale one
# ships an SBOM misidentifying the artifact. (Current VEX triage matches
# Trivy-built pkg:oci product purls and go-module subcomponents, not this
# field — see triage/vex/)
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#pkg:generic/app@13.1.2#pkg:generic/app@13.1.1#' "$SB/image/app/image.yaml"
run_case "stale purl fails" 1 "13.1.1"

# 29: an environment version var (grafana ships GRAFANA_VERSION)
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  APP_VERSION: 13.1.2#  APP_VERSION: 13.1.1#' "$SB/image/app/image.yaml"
run_case "stale environment version fails" 1 "APP_VERSION"

# 31: a truncation that is genuinely wrong is still caught
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  SEMVER_MAJOR_MINOR_VERSION: "13.1"#  SEMVER_MAJOR_MINOR_VERSION: "13.0"#' "$SB/image/app/image.yaml"
run_case "wrong SEMVER_MAJOR_MINOR fails" 1 "SEMVER_MAJOR_MINOR_VERSION"

# 32: the variant segment is not a version. Every tag carries alpine3.23 and
# every definition names v3.23 apk repositories; reading those as versions
# would fail the whole catalogue.
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
cat >> "$SB/image/app/image.yaml" <<'EOF'
  repositories:
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
os-release:
  version-id: "3.23"
ports:
  - 3000/tcp
EOF
run_case "variant and unrelated numbers not flagged" 0

# 33: a git+ source pins the declared version as its ref — the leading 'v' is
# the git-ref spelling (cert-manager pins '#v1.21.1'; the bare valkey spelling
# runs the identical token path). The grep proves the sed applied: this is the
# suite's only mutate-then-expect-0 case, and a silently no-op'd sed would
# leave it green while testing nothing.
fresh
coherent_defn 1.21.1 > "$SB/image/app/image.yaml"
sed -i 's#^          - url: https://.*#          - url: git+https://github.com/x/app.git\#v1.21.1\n            checksum: 24e33194fb39488eff2bbf10c6dc640f407cad44#' "$SB/image/app/image.yaml"
grep -q 'git+' "$SB/image/app/image.yaml" || { echo "FAIL case 33 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "git+ source with 'v' prefix passes" 0

# 34: a git+ source pinning a version we do not declare is the same defect
fresh
coherent_defn 1.21.1 > "$SB/image/app/image.yaml"
sed -i 's#^          - url: https://.*#          - url: git+https://github.com/x/app.git\#v1.21.0\n            checksum: 24e33194fb39488eff2bbf10c6dc640f407cad44#' "$SB/image/app/image.yaml"
run_case "git+ source on another version fails" 1 "1.21.0"

# 35: semver build metadata. grafana ships 13.0.1+security-01; the release tag
# spells it 13.0.1_security-01 (case 18), the url keeps the '+'. Both state the
# declared version, and the tag transform is not a disagreement.
fresh
coherent_defn '13.0.1+security-01' > "$SB/image/app/image.yaml"
run_case "'+security' build metadata passes" 0

# 35b: the closing summary counts violations of several conventions, so it may
# not describe them all as floating references — a coherence failure sends the
# reader looking for an unpinned digest that is not there.
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#release/13.1.2/#release/13.1.3/#' "$SB/image/app/image.yaml"
run_case "summary does not call a coherence failure a floating reference" 1 "1 violation"

# 36: only definitions are checked. Chart values carry their own versions
# (appVersion, dependency pins) and answer to their chart, not to a definition.
fresh
printf 'appVersion: 9.9.9\nversion: 1.2.3\n' > "$SB/chart/app/config/values.yaml"
run_case "chart values not version-checked" 0

# 37: a definition with no VERSION declared has nothing to be coherent with —
# skipped rather than failed, so the rule cannot block an archetype that does
# not version this way. The fixture carries version-shaped tags and urls so
# this case alone fails if the skip guard is ever lost (empty-anchor compares).
# Since review F28 point 5 its tags are refused by the release tag shape (no
# VERSION to compare), and those are the only violations: the coherence check
# still skips.
fresh
cat > "$SB/image/app/image.yaml" <<EOF
$SYNTAX
image: ghcr.io/mm-weber/dhc/app
tags:
  - 9-alpine3.23
  - 9.9-alpine3.23
  - 9.9.9-alpine3.23
vars:
  APP_SHA256: '#{ target.arch == "amd64" ? "${SHA64_AMD}" : "${SHA64_ARM}" }'
contents:
  builds:
    - contents:
        files:
          - url: https://dl.example.com/app/9.9.9/app_9.9.9_linux_\${target.arch}.tar.gz
            path: \${source.dir}/app.tar.gz
      pipeline:
        - name: verify checksum
          runs: |
            echo "\${APP_SHA256}  \${source.dir}/app.tar.gz" | sha256sum -c -
EOF
run_case "definition without VERSION: its tags are refused by the release tag shape" 1 "no VERSION to compare"
run_case "definition without VERSION: coherence skipped, the three tags are the only violations" 1 "lint-pins: 3 violation(s)"

# --- review fixes (PR #46 review comment): anchor scoping, flow style,
#     purl grammar, tag wording, mutation killers ---

# 38: flow-style vars: is invisible to a line-oriented parser — fail loudly
# rather than silently skip the whole check (yamllint's default allows flow)
fresh
printf '%s\nvars: {VERSION: 1.0.0}\ntags:\n  - 1.0.0-alpine3.23\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "flow-style vars fails loudly" 1 "flow style"

# 39: flow-style tags: likewise — it blinds the coherence and OCI tag checks
fresh
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ntags: [1.0.0-alpine3.23]\nvars:\n  VERSION: 1.0.0\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "flow-style tags fails loudly" 1 "flow style"

# 40: the anchor is vars: VERSION specifically — an earlier VERSION: under any
# other block neither shadows the declaration nor escapes checking
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^vars:#alien:\n  VERSION: 9.9.9\nvars:#' "$SB/image/app/image.yaml"
run_case "non-vars VERSION does not shadow the anchor" 1 "declares VERSION 13.1.2"
run_case "non-vars VERSION is itself checked" 1 "VERSION is 9.9.9"

# 41: a second VERSION: that agrees is coherent, not exempt-by-name
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  APP_VERSION: 13.1.2#  VERSION: 13.1.2#' "$SB/image/app/image.yaml"
run_case "agreeing environment VERSION passes" 0

# 42: VERSION declared but empty is a bad edit, not an unversioned archetype —
# the skip is only for a missing key (case 37)
fresh
printf '%s\nvars:\n  VERSION:\ntags:\n  - 1.0.0-alpine3.23\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "empty VERSION fails, not skips" 1 "declared but empty"

# 43: the coherence check runs for '+' build-metadata versions — a drifted
# field under one still fails (guards the anchor accepting such versions)
fresh
coherent_defn '13.0.1+security-01' > "$SB/image/app/image.yaml"
sed -i 's#^  SEMVER_VERSION: 13.0.1+security-01#  SEMVER_VERSION: 13.0.1#' "$SB/image/app/image.yaml"
run_case "drifted field under '+' version fails" 1 "SEMVER_VERSION"

# 44: anchor extraction survives quoting and a trailing comment
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's|^  VERSION: 13.1.2$|  VERSION: "13.1.2"  # renovate-managed|' "$SB/image/app/image.yaml"
run_case "quoted VERSION with trailing comment passes" 0

# 45: a two-part version is a supported shape end to end (url comparison is
# three-part only — see the ceiling note in lint-pins.sh)
fresh
coherent_defn 1.29 > "$SB/image/app/image.yaml"
run_case "two-part VERSION passes" 0

# 46: a tag exactly equal to the (transformed) version states the declared
# version, so coherence alone let it pass; since review F28 a release tag
# carries the full Naming shape, and a bare version tag is refused by it
# (cases 199-204)
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  - 13.1.2-alpine3.23#  - 13.1.2#' "$SB/image/app/image.yaml"
run_case "bare exact-version tag is refused by the release tag shape" 1 "release tag shape"

# 47: 'latest' states no version — the message says what is missing instead
# of claiming the tag "states another version"
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  - 13.1.2-alpine3.23#  - latest#' "$SB/image/app/image.yaml"
run_case "latest tag fails with truthful wording" 1 "does not state the declared version"

# 48: purl qualifiers/subpath are not part of the version (purl grammar)
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#pkg:generic/app@13.1.2#pkg:generic/app@13.1.2?arch=amd64#' "$SB/image/app/image.yaml"
run_case "purl with qualifiers passes" 0

# 49: pkg:golang's canonical v-prefix agrees with the declared version,
# matching the url branch's git-ref tolerance
fresh
coherent_defn 1.21.1 > "$SB/image/app/image.yaml"
sed -i 's#pkg:generic/app@1.21.1#pkg:golang/github.com/x/app@v1.21.1#' "$SB/image/app/image.yaml"
run_case "purl with v-prefixed version passes" 0

# 50: the display name's version suffix answers to the declared version —
# stale display names shipped four times before anything checked (PR #47)
fresh
printf '%s\nname: app 1.0.x\nimage: ghcr.io/mm-weber/dhc/app\nvars:\n  VERSION: 1.1.0\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "drifted display name fails" 1 "display name"

# 51: a matching display name passes, and nested name: keys (builds, spdx,
# accounts) are never read as display names even with a version-shaped tail
fresh
printf '%s\nname: app 1.1.x\nimage: ghcr.io/mm-weber/dhc/app\nvars:\n  VERSION: 1.1.0\ncontents:\n  builds:\n    - name: app-build 9.9.x\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "matching display name passes, nested names ignored" 0

# 52: a display name without a version suffix states nothing — skipped
fresh
printf '%s\nname: app\nimage: ghcr.io/mm-weber/dhc/app\nvars:\n  VERSION: 1.1.0\n' "$SYNTAX" > "$SB/image/app/image.yaml"
run_case "unversioned display name skipped" 0

# --- variant parity (docs/CONVENTIONS.md, Naming) ---------------------------
#
# A variant is its runtime sibling plus a package, and the two publish to one
# repository as different tags. So they have to build the same source: a drifted
# `vars:` or checksum means the compat image is no longer the runtime image plus
# a shell, and nothing anywhere would say so. image/valkey-compat/image.yaml's
# own header promises this parity in prose; 180 of its 209 lines are byte-equal
# to its sibling and nothing was checking that they stayed that way.

# pair() writes a runtime/variant pair sharing one published repository.
pair() { # $1 = runtime vars/source body, $2 = variant vars/source body
  mkdir -p "$SB/image/app" "$SB/image/app-compat"
  printf '%s\nimage: ghcr.io/mm-weber/dhc/app\n%s' "$SYNTAX" "$1" > "$SB/image/app/image.yaml"
  printf '%s\nimage: ghcr.io/mm-weber/dhc/app\n%s' "$SYNTAX" "$2" > "$SB/image/app-compat/image.yaml"
}
BODY='vars:
  VERSION: 1.1.0
contents:
  packages:
    - libssl3
  builds:
    - name: app
      contents:
        files:
          - url: git+https://github.com/o/app.git#1.1.0
            checksum: d27f9ba65a04e80d9c417112a7621fc98a56f70d
'
# The variant body: byte-equal source pins, one extra package. Every fixture
# below stays internally coherent (VERSION agrees with the url), so a failure
# here is the parity rule and never the pre-existing coherence rule.
VARIANT_BODY="${BODY/    - libssl3/    - busybox
    - libssl3}"

# 53: the shape the repo actually ships — same source pins, one extra package
fresh
pair "$BODY" "$VARIANT_BODY"
run_case "a variant differing only by a package passes" 0

# 54: a drifted version is the whole failure mode. Two images built from
#     different releases, published as tags of one repository, both claiming to
#     be 1.1.0's runtime and compat.
fresh
pair "$BODY" "${VARIANT_BODY//1.1.0/1.1.1}"
run_case "a variant whose source pin drifted fails" 1
run_case "the drift names the definition" 1 "image/app-compat/image.yaml"

# 55: same for the content pin. A matching version with a different commit is
#     the harder case to see by eye and the one Renovate's postUpgradeTasks
#     could produce by refreshing only one of the pair.
fresh
pair "$BODY" "${VARIANT_BODY//d27f9ba65a04e80d9c417112a7621fc98a56f70d/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}"
run_case "a variant whose checksum drifted fails" 1 "checksum"

# 56: definitions publishing different repositories are not a pair — the three
#     cert-manager definitions share a monorepo but not a repository, and
#     nothing about them is byte-equal by this rule.
fresh
mkdir -p "$SB/image/app" "$SB/image/other"
printf '%s\nimage: ghcr.io/mm-weber/dhc/app\n%s' "$SYNTAX" "$BODY" > "$SB/image/app/image.yaml"
printf '%s\nimage: ghcr.io/mm-weber/dhc/other\n%s' "$SYNTAX" "${BODY//1.1.0/2.0.0}" > "$SB/image/other/image.yaml"
run_case "different repositories are not a pair" 0

# 57: the frontend pin is compared under every spelling the pinning rule above
#     accepts. `#syntax=` with no space is a valid digest-pinned frontend by that
#     rule, so a pair whose frontends drifted has to fail on it too. Matched with
#     exactly one space, the line dropped out of both sides of the comparison and
#     two different frontend digests compared equal — a check that reports clean
#     on the drift it exists to catch.
fresh
mkdir -p "$SB/image/app" "$SB/image/app-compat"
DIGEST_B="sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
printf '#syntax=dhi.io/build:2-alpine3.22@%s\nimage: ghcr.io/mm-weber/dhc/app\n%s' \
  "$DIGEST" "$BODY" > "$SB/image/app/image.yaml"
printf '#syntax=dhi.io/build:2-alpine3.22@%s\nimage: ghcr.io/mm-weber/dhc/app\n%s' \
  "$DIGEST_B" "$BODY" > "$SB/image/app-compat/image.yaml"
run_case "a drifted frontend pin fails under the unspaced spelling too" 1 "syntax="

# 58: a digest-shaped placeholder is not a pin. Same hole the kyverno policy
#     carried (task 8.4): a substring test reads the '@sha256:' separator, not
#     the 64 hex characters that name content, so '@sha256:PENDING' passes it
#     while resolving to nothing.
fresh
printf 'image: ghcr.io/mm-weber/dhc/app:1.0.0@sha256:PENDING-FIRST-MAIN-BUILD\n' > "$SB/chart/app/config/values.yaml"
run_case "placeholder digest fails" 1 "PENDING-FIRST-MAIN-BUILD"

# 59: hex but truncated — a hand-copied digest that lost characters.
fresh
printf 'image: ghcr.io/mm-weber/dhc/app@sha256:abcdef0123456789\n' > "$SB/chart/app/config/values.yaml"
run_case "truncated digest fails" 1 "abcdef0123456789"

# 60: the frontend pin gets the same reading.
fresh
printf '# syntax=dhi.io/build:2-alpine3.22@sha256:TODO\nbase: ghcr.io/mm-weber/dhc/base@%s\n' \
  "$DIGEST" > "$SB/image/app/image.yaml"
run_case "placeholder frontend digest fails" 1 "syntax="

# 242: the frontend is dhi.io/build (ADR 0001). A digest pins whatever the line
#      names, so another frontend under a valid one is refused by file:line,
#      naming the frontend found and the one required.
fresh
printf '# syntax=ghcr.io/example/lookalike:2-alpine3.23@%s\nbase: ghcr.io/mm-weber/dhc/base@%s\n' \
  "$DIGEST" "$DIGEST" > "$SB/image/app/image.yaml"
AT="::error file=image/app/image.yaml,line=1::pinning convention (docs/CONVENTIONS.md): "
before=$FAILURES
run_case "another frontend under a valid digest fails, naming file:line" 1 "$AT"
if [ "$FAILURES" -eq "$before" ]; then
  out=$("$LINT" "$SB" 2>&1)
  if grep -F "$AT" <<<"$out" | grep -F 'ghcr.io/example/lookalike' | grep -qF 'dhi.io/build'; then
    echo "ok   another frontend under a valid digest, naming it and dhi.io/build"
  else
    echo "FAIL another frontend: no line names 'ghcr.io/example/lookalike' and 'dhi.io/build'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  fi
fi

# 246: the build tool reads the first word of the line only, so the digest
#      stands at the end of that word. In a second word it pins nothing and the
#      frontend floats (Req 1.6).
for word in "@${DIGEST}" "x@${DIGEST}"; do
  fresh
  printf '# syntax=dhi.io/build:2-alpine3.23 %s\nbase: ghcr.io/mm-weber/dhc/base@%s\n' \
    "$word" "$DIGEST" > "$SB/image/app/image.yaml"
  run_case "a frontend digest in a second word (${word%%:*}) fails" 1 "$AT'# syntax=' must pin the frontend by @sha256 digest"
done

# 247: the name is compared whole (case 242): dhi.io/build as the end or the
#      start of a longer name, or another name on dhi.io, is refused
for other in ghcr.io/x/dhi.io/build dhi.io/other dhi.io/build-other dhi.io/build/x; do
  fresh
  printf '# syntax=%s:2-alpine3.23@%s\nbase: ghcr.io/mm-weber/dhc/base@%s\n' \
    "$other" "$DIGEST" "$DIGEST" > "$SB/image/app/image.yaml"
  run_case "the frontend $other under a valid digest fails" 1 "$AT'# syntax=' names the frontend '$other'"
done

# --- authenticity (Req 1.10 to 1.12; task 11.2) -----------------------------

auth_def() { # source-url-line [marker-line] -> a definition around one source
  cat <<EOF
$SYNTAX
vars:
  VERSION: 1.0.0
contents:
  repositories:
    - https://dhi.io/apk/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
  builds:
    - name: app
      contents:
        files:
          - $1
${2:-}
            checksum: 73f83dfd5f84221455606ad7c3813d4f0ec1330d
EOF
}

# A cross-origin-checksum definition in grafana's shape (image/grafana/image.yaml):
# the url carries the target architecture and a per-arch sha256 var pins both
# arches, amd64 first. Since review F6 (tarball class) a tarball without those
# no longer passes, so case 71's tarball control is written in this shape.
tar_def() { # [url-line] [pin-var-line] -> a cross-origin-checksum tarball definition
  local arch_url='url: https://dl.example.com/app/release/1.0.0/app_1.0.0_linux_${target.arch}.tar.gz'
  local both_pins="  APP_SHA256: '#{ target.arch == \"amd64\" ? \"${SHA64_AMD}\" : \"${SHA64_ARM}\" }'"
  local url="${1:-$arch_url}" pin="${2-$both_pins}"
  cat <<EOF
$SYNTAX
vars:
$pin
  VERSION: 1.0.0
contents:
  repositories:
    - https://dhi.io/apk/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
  builds:
    - name: app
      contents:
        files:
          - $url
            # authenticity: cross-origin-checksum
            path: \${source.dir}/app.tar.gz
      pipeline:
        - name: verify checksum
          runs: |
            echo "\${APP_SHA256}  \${source.dir}/app.tar.gz" | sha256sum -c -
EOF
}

# 71: a git source under signed-tag or signed-commit passes; a tarball under cross-origin-checksum passes
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
run_case "authenticity: signed-tag on a git source passes" 0
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-commit" > "$SB/image/app/image.yaml"
run_case "authenticity: signed-commit on a git source passes" 0
fresh; tar_def > "$SB/image/app/image.yaml"
run_case "authenticity: cross-origin-checksum on a tarball passes" 0

# 72: a missing marker, none, and an unknown class fail naming the definition
fresh; touch "$SB/.no-mark"; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # a comment that is not the marker" > "$SB/image/app/image.yaml"
run_case "authenticity: a missing marker fails" 1 "no '# authenticity: <class>' marker"
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: none" > "$SB/image/app/image.yaml"
run_case "authenticity: none fails (Req 1.11)" 1 "class 'none' declares that nothing verifies"
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: pinky-promise" > "$SB/image/app/image.yaml"
run_case "authenticity: an unknown class fails" 1 "unknown authenticity class 'pinky-promise'"

# 73: the class fits the archetype
fresh; auth_def "url: https://dl.example.com/app_1.0.0_linux_amd64.tar.gz" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
run_case "authenticity: a git signal on a tarball fails" 1 "names a git signal, but the definition's source is a tarball"
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: cross-origin-checksum" > "$SB/image/app/image.yaml"
run_case "authenticity: cross-origin-checksum on a git source fails" 1 "belongs to a repackaged tarball"

# 74: the stamp a refresh writes after the class is still the class
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag, verified v1.0.0 (GitHub verification: valid), 2026-09-06" > "$SB/image/app/image.yaml"
run_case "authenticity: a dated verification stamp still reads as its class" 0

# 75: dhi.io package repositories are the /main lines (Req 1.12)
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
sed -i 's|https://dhi.io/apk/alpine/v3.23/main|https://dhi.io/apk/alpine/v3.23/security|' "$SB/image/app/image.yaml"
run_case "dhi.io: an entitlement-gated line fails, naming it" 1 "dhi.io package repository 'https://dhi.io/apk/alpine/v3.23/security' is not of shape"
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
sed -i 's|https://dhi.io/apk/alpine/v3.23/main|https://dhi.io/deb/debian/main|' "$SB/image/app/image.yaml"
# The deb main line has the Req 1.12 shape, but since review F28 a definition
# is alpine only (ADR 0001, case 191): it is refused as no alpine repository,
# not as a repository of the wrong shape.
run_case "dhi.io: the deb main line is refused as no alpine repository, not by shape" 1 "https://dhi.io/deb/debian/main is not an alpine repository"
if "$LINT" "$SB" 2>&1 | grep -qF "is not of shape"; then
  echo "FAIL dhi.io: the deb main line is refused by the Req 1.12 shape check"; FAILURES=$((FAILURES+1))
else
  echo "ok   dhi.io: the deb main line keeps the Req 1.12 shape"
fi
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
sed -i 's|https://dhi.io/apk/alpine/v3.23/main|https://dhi.io/apk/alpine/main|' "$SB/image/app/image.yaml"
run_case "dhi.io: an apk line without a release fails" 1 "Req 1.12"
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
sed -i 's|https://dl-cdn.alpinelinux.org/alpine/v3.23/main|https://dhi.io/keyring/x.rsa.pub|' "$SB/image/app/image.yaml"
run_case "dhi.io: a non-package dhi.io url listed under repositories: fails (a keyring is not a package line)" 1 "Req 1.12"
# 76: the same keyring url under keyring:, where apko expects it, is outside
# repositories: and is not judged (review D7: the case above was mislabelled
# as this one and this behaviour had no test)
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
sed -i 's|^  builds:|  keyring:\n    - https://dhi.io/keyring/dhi-apk@docker-0F81AD7700D99184.rsa.pub\n  builds:|' "$SB/image/app/image.yaml"
run_case "dhi.io: a keyring url under keyring: is outside repositories: and is not judged" 0

# --- every uses: value is pinned (review F5, part 1; Req 1.2, 1.6) -----------
# The lint read uses: only in block style and only when its first segment held
# a registry dot, so a Docker Hub short name, a library/ path and any flow-style
# step passed unpinned. The one exemption is the frontend's action form, the
# name/name@vN the definitions under image/ use (go/build@v1, go/bump@v2).

uses_def() { # builds-body -> a definition around one builds: list
  printf '%s\nimage: ghcr.io/mm-weber/dhc/app\ncontents:\n  builds:\n%s\n' "$SYNTAX" "$1"
}

# 77: a Docker Hub short name is a floating builder, refused by name
fresh; uses_def "    - name: build
      uses: golang:1.25-alpine" > "$SB/image/app/image.yaml"
run_case "uses: a Docker Hub short name fails, naming it" 1 "'golang:1.25-alpine'"

# 78: a library/ path has no dot in its first segment and is still an image
fresh; uses_def "    - name: build
      uses: library/golang:1.25-alpine" > "$SB/image/app/image.yaml"
run_case "uses: a library/ path fails, naming it" 1 "'library/golang:1.25-alpine'"

# 79: flow style is read as YAML, not skipped
fresh; uses_def '    - {name: build, uses: "dhi.io/golang:1.27"}' > "$SB/image/app/image.yaml"
run_case "uses: a flow-style floating reference fails, naming it" 1 "'dhi.io/golang:1.27'"

# 80: controls. Block style unpinned is refused as before; pinned passes in
#     either style, beside the action forms the shipped definitions use.
fresh; uses_def "    - name: build
      uses: dhi.io/golang:1.27" > "$SB/image/app/image.yaml"
run_case "uses: block-style unpinned dhi.io still fails" 1 "'dhi.io/golang:1.27'"
fresh; uses_def "    - name: build
      uses: dhi.io/golang:1.27@$DIGEST
      pipeline:
        - uses: go/bump@v2
        - uses: go/build@v1
    - {name: other, uses: \"dhi.io/golang:1.27@$DIGEST\"}" > "$SB/image/app/image.yaml"
run_case "uses: digest-pinned (block and flow) and action forms pass" 0

# --- vars: values that name an image are pinned (review F5, part 2) ----------
# A definition hands a builder image to its steps through vars: (the shipped
# GOLANG_REFERENCE), where no image:/base:/uses: key reads it, so a floating
# tag there reached the build unchecked. A value is an image reference when it
# has a registry host with a dot, a path, and a tag or digest; plain versions,
# tarball urls (https://...), commit shas and checksums are not and pass.

vars_def() { # vars-body -> a definition around one vars: block
  printf '%s\nimage: ghcr.io/mm-weber/dhc/app\nvars:\n%s\n' "$SYNTAX" "$1"
}

# 81: a tag-only image reference in vars: is refused, naming the var and the ref
fresh; vars_def "  VERSION: 1.0.0
  GOLANG_REFERENCE: dhi.io/golang:1.27" > "$SB/image/app/image.yaml"
run_case "vars: a floating image reference fails, naming it" 1 "'dhi.io/golang:1.27'"
run_case "vars: a floating image reference fails, naming the var" 1 "GOLANG_REFERENCE"

# 82: controls, the shapes the shipped definitions carry: a pinned reference,
#     versions, a commit sha, a tarball url and a checksum expression pass.
fresh; vars_def "  VERSION: 1.0.0
  SEMVER_MAJOR_MINOR_VERSION: \"1.0\"
  SEMVER_MAJOR_VERSION: \"1\"
  SEMVER_VERSION: 1.0.0
  COMMIT_SHA: 925c22283de556172d48d96a165dc2fa27f7a6ff
  GOLANG_REFERENCE: dhi.io/golang:1.27.4-alpine3.23-dev@$DIGEST
  SOURCE_TARBALL: https://dl.example.com/app/release/1.0.0/app_1.0.0_linux_amd64.tar.gz
  APP_SHA256: '#{ target.arch == \"amd64\" ? \"7c168c1fe147e5f3550fa15e5f59362bde5719ab98c905a91a37aa969203c92f\" : \"25a9f6d3eb090c6520a76fae2b20a2574e115b1faa40da8b0747e7b7211f6536\" }'" > "$SB/image/app/image.yaml"
run_case "vars: pinned reference, versions, sha, tarball url and checksum pass" 0

# --- repositories: read as YAML, either style (review F7; Req 1.12) ----------
# The /main check read repositories only under a line that was exactly
# `repositories:`, so a flow-style list (the style of the manual's anatomy
# sketch) let an entitlement-gated line through unchecked. Read as parsed YAML,
# a flow list is held to /main exactly as the block list in case 75 is.

flow_repos() { # flow-list-body -> the auth_def fixture with repositories: in flow style
  auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" \
    | sed "/^  repositories:$/,/dl-cdn/c\\  repositories: [$1]"
}

# 83: a flow-style list holding the /security line is refused, naming it
fresh; flow_repos "https://dhi.io/apk/alpine/v3.23/security, https://dhi.io/apk/alpine/v3.23/main" > "$SB/image/app/image.yaml"
run_case "dhi.io: a flow-style list with an entitlement-gated line fails, naming it" 1 "dhi.io package repository 'https://dhi.io/apk/alpine/v3.23/security' is not of shape"

# 84: control, a flow-style list holding only /main beside a non-dhi.io line passes
fresh; flow_repos "https://dhi.io/apk/alpine/v3.23/main, https://dl-cdn.alpinelinux.org/alpine/v3.23/main" > "$SB/image/app/image.yaml"
run_case "dhi.io: a flow-style list of the /main line passes" 0

# --- the shape of a git source pin (review F6, git classes; Req 1.3) --------
# The rule read only counts: as many checksum: lines as git+ urls. A url with
# no ref or a branch ref, and a checksum that is no commit hash, passed and were
# caught only by the daily authenticity re-check, after main had built and
# signed. Each git+ url now carries a version ref, judged as
# check-authenticity.sh judges it (#v?[0-9]...), and its checksum: is a 40-hex
# lower-case commit hash. The count rule (case 13) stays.

git_pin() { # url-line checksum -> the auth_def fixture (signed-tag) with that url and checksum
  auth_def "url: $1" "            # authenticity: signed-tag" \
    | sed "s|^            checksum: .*|            checksum: $2|"
}
SHA40=73f83dfd5f84221455606ad7c3813d4f0ec1330d

# 85: a git+ url with no ref, or a branch ref, is refused, naming the url
fresh; git_pin "git+https://github.com/mm-weber/app.git" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a url with no #ref fails, naming it" 1 "'git+https://github.com/mm-weber/app.git'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#main" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a #main ref fails, naming it" 1 "'git+https://github.com/mm-weber/app.git#main'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#master" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a #master ref fails, naming it" 1 "'git+https://github.com/mm-weber/app.git#master'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#release-1.0" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a branch-name ref fails, naming it" 1 "'git+https://github.com/mm-weber/app.git#release-1.0'"

# 86: a checksum: that is not a 40-hex lower-case commit hash is refused, naming it
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "main" > "$SB/image/app/image.yaml"
run_case "git pin: checksum 'main' fails, naming it" 1 "'main'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "abc" > "$SB/image/app/image.yaml"
run_case "git pin: checksum 'abc' fails, naming it" 1 "'abc'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "${SHA40:0:39}" > "$SB/image/app/image.yaml"
run_case "git pin: a 39-hex checksum fails, naming it" 1 "'${SHA40:0:39}'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "${SHA40^^}" > "$SB/image/app/image.yaml"
run_case "git pin: an upper-case checksum fails, naming it" 1 "'${SHA40^^}'"

# 87: every git+ source is held, not only the first: a second source with a
#     branch ref and a non-hash checksum is refused beside a good first one
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "$SHA40" > "$SB/image/app/image.yaml"
cat >> "$SB/image/app/image.yaml" <<EOF
          - url: git+https://github.com/mm-weber/lib.git#develop
            checksum: abc
EOF
run_case "git pin: a second source's branch ref fails, naming it" 1 "'git+https://github.com/mm-weber/lib.git#develop'"
run_case "git pin: a second source's non-hash checksum fails, naming it" 1 "'abc'"

# 88: controls, the shapes the shipped definitions carry: a v-prefixed tag
#     (cert-manager #v1.21.3, hardened-app #v0.1.1) and a bare version tag
#     (valkey #9.1.3), each with a 40-hex commit hash, pass under either git class
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a v-prefixed version ref with a commit hash passes" 0
fresh; git_pin "git+https://github.com/mm-weber/app.git#1.0.0" "$SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a bare version ref with a commit hash passes" 0
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "$SHA40" | sed 's/authenticity: signed-tag/authenticity: signed-commit/' > "$SB/image/app/image.yaml"
run_case "git pin: signed-commit with a version ref and commit hash passes" 0

# 89: the real definitions under image/ keep passing with their git pins
fresh; cp -r "$HERE/../image/." "$SB/image/"; rm -rf "$SB/image/app"
run_case "git pin: the shipped definitions pass" 0

# --- the shape of a tarball pin (review F6, tarball class; Req 1.3) ----------
# A cross-origin-checksum definition was held only to its class marker: a url
# naming one architecture, a pin var removed, or a pin that is no sha256 passed,
# and verify-arch-pins.sh then said "nothing to verify". The shape grafana
# carries is the rule: the url names the target architecture (${target.arch}
# or an expression on it), and both per-arch pins, amd64 and arm64, are 64
# lower-case hex. Each refusal names what is wrong.

# 90: a url without the target architecture is refused, naming the url
fresh; tar_def "url: https://dl.example.com/app/release/1.0.0/app_1.0.0_linux_amd64.tar.gz" > "$SB/image/app/image.yaml"
run_case "tarball pin: a url without the target arch fails, naming it" 1 "'https://dl.example.com/app/release/1.0.0/app_1.0.0_linux_amd64.tar.gz'"

# 91: no per-arch pin at all is refused, naming both missing arches
fresh; tar_def "" "  OTHER: x" > "$SB/image/app/image.yaml"
run_case "tarball pin: no pin var fails, naming amd64" 1 "amd64"
run_case "tarball pin: no pin var fails, naming arm64" 1 "arm64"

# 92: one plain pin for both arches leaves arm64 unpinned; refused, naming it
fresh; tar_def "" "  APP_SHA256: $SHA64_AMD" > "$SB/image/app/image.yaml"
run_case "tarball pin: a single unconditional pin fails, naming arm64" 1 "arm64"

# 93: a pin that is not 64 lower-case hex is refused, naming the value
fresh; tar_def "" "  APP_SHA256: '#{ target.arch == \"amd64\" ? \"${SHA64_AMD:0:63}\" : \"$SHA64_ARM\" }'" > "$SB/image/app/image.yaml"
run_case "tarball pin: a 63-hex amd64 pin fails, naming it" 1 "'${SHA64_AMD:0:63}'"
fresh; tar_def "" "  APP_SHA256: '#{ target.arch == \"amd64\" ? \"$SHA64_AMD\" : \"${SHA64_ARM^^}\" }'" > "$SB/image/app/image.yaml"
run_case "tarball pin: an upper-case arm64 pin fails, naming it" 1 "'${SHA64_ARM^^}'"
fresh; tar_def "" "  APP_SHA256: '#{ target.arch == \"amd64\" ? \"PENDING\" : \"$SHA64_ARM\" }'" > "$SB/image/app/image.yaml"
run_case "tarball pin: a placeholder pin fails, naming it" 1 "'PENDING'"

# 94: controls: the grafana shape passes, and so does a url naming the arch
#     by an expression on target.arch
fresh; tar_def > "$SB/image/app/image.yaml"
run_case "tarball pin: arch url and both 64-hex pins pass" 0
fresh; tar_def "url: 'https://dl.example.com/app/1.0.0/app-1.0.0-#{ target.arch == \"amd64\" ? \"x86_64\" : \"aarch64\" }.tar.gz'" > "$SB/image/app/image.yaml"
run_case "tarball pin: a url naming the arch by expression passes" 0

# 95: the real grafana definition passes
if in_tree image/grafana "tarball pin: the shipped grafana definition passes"; then
  fresh; rm -rf "$SB/image/app"; cp -r "$HERE/../image/grafana" "$SB/image/"
  run_case "tarball pin: the shipped grafana definition passes" 0
fi

# --- git sources read from the parsed YAML (review F6, cluster 3.12) --------
# The shape check paired each git+ url with the NEXT checksum: line in the
# file. A checksum written above its url in the same entry was never judged,
# and a git source with no checksum borrowed the checksum of a later file. Each
# mapping whose url: starts with git+ is now judged with its own sibling
# checksum:, refused by name when it is missing or no commit hash.

git_files() { # files-block -> a signed-tag definition holding those file entries
  cat <<EOF
$SYNTAX
vars:
  VERSION: 1.0.0
contents:
  repositories:
    - https://dhi.io/apk/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
  builds:
    - name: app
      contents:
        files:
$1
EOF
}

# 96: a checksum written above its url in the same entry is still that
#     source's checksum: 'main' there is refused, naming it
fresh; git_files "          - path: /src
            checksum: main
            url: git+https://github.com/mm-weber/app.git#v1.0.0
            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
run_case "git pin: checksum 'main' above its url fails, naming it" 1 "'main'"
# control: a commit hash above its url passes
fresh; git_files "          - path: /src
            checksum: $SHA40
            url: git+https://github.com/mm-weber/app.git#v1.0.0
            # authenticity: signed-tag" > "$SB/image/app/image.yaml"
run_case "git pin: a commit hash above its url passes" 0

# 97: a git source without a checksum does not borrow the checksum of the
#     file after it; refused, naming the url
fresh; git_files "          - url: git+https://github.com/mm-weber/app.git#v1.0.0
            # authenticity: signed-tag
            path: /src
          - url: https://dl.example.com/app/extra.tar.gz
            checksum: $SHA40" > "$SB/image/app/image.yaml"
run_case "git pin: a git source without its own checksum fails, naming it" 1 "'git+https://github.com/mm-weber/app.git#v1.0.0'"

# 98: the checksum is exactly 40 hex: a commit hash with characters after it
#     is refused, naming it
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "${SHA40}xyz" > "$SB/image/app/image.yaml"
run_case "git pin: a commit hash with trailing characters fails, naming it" 1 "'${SHA40}xyz'"
fresh; git_pin "git+https://github.com/mm-weber/app.git#v1.0.0" "${SHA40}0" > "$SB/image/app/image.yaml"
run_case "git pin: a 41-hex checksum fails, naming it" 1 "'${SHA40}0'"

# --- review bypasses (review F5, F7, cluster 3.12) ---------------------------
# The F5 and F7 reads left ways round them. A vars: value was judged an image
# reference by its shape, so a Docker Hub short name, a reference without a tag,
# a localhost registry or an upper-case host passed, and vars under a build were
# never read. The /main check matched the dhi.io host exactly as written, so an
# upper-case host or a port slipped past it, and a repositories: value that is
# one string was skipped. A uses: digest was anchored at its end only, and a
# per-arch pin written arm64 first was ignored beside a good one.

# 99: a var whose name ends in _REFERENCE or _IMAGE carries the digest, whatever
#     its value looks like; each refused, naming the value and the var
for ref in 'golang:1.25-alpine' 'dhi.io/golang' 'localhost:5000/golang:1.25' 'Dhi.io/golang:1.27' 'dhi.io/golang@sha256:abc'; do
  fresh; vars_def "  VERSION: 1.0.0
  GOLANG_REFERENCE: \"$ref\"" > "$SB/image/app/image.yaml"
  run_case "vars: _REFERENCE '$ref' fails, naming it" 1 "'$ref'"
  run_case "vars: _REFERENCE '$ref' fails, naming the var" 1 "GOLANG_REFERENCE"
done
fresh; vars_def "  VERSION: 1.0.0
  BUILDER_IMAGE: golang:1.25-alpine" > "$SB/image/app/image.yaml"
run_case "vars: an _IMAGE var with a short name fails, naming the var" 1 "BUILDER_IMAGE"

# 100: vars nested under a build count too
fresh; uses_def "    - name: app
      vars:
        GOLANG_REFERENCE: golang:1.25-alpine
      pipeline:
        - uses: go/build@v1" > "$SB/image/app/image.yaml"
run_case "vars: a _REFERENCE under a build fails, naming it" 1 "'golang:1.25-alpine'"
run_case "vars: a _REFERENCE under a build fails, naming the var" 1 "GOLANG_REFERENCE"
fresh; uses_def "    - name: app
      vars:
        GOLANG_REFERENCE: dhi.io/golang:1.27@$DIGEST
      pipeline:
        - uses: go/build@v1" > "$SB/image/app/image.yaml"
run_case "vars: a pinned _REFERENCE under a build passes" 0

# 101: the /main check matches the dhi.io host case-insensitively, with an
#      optional port, over http as well as https
dhi_repo() { # repo-url -> the auth_def fixture with that url in place of the /main line
  auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" \
    | sed "s|https://dhi.io/apk/alpine/v3.23/main|$1|"
}
for u in 'https://DHI.io/apk/alpine/v3.23/security' 'https://dhi.io:443/apk/alpine/v3.23/security' 'http://dhi.io/apk/alpine/v3.23/security'; do
  fresh; dhi_repo "$u" > "$SB/image/app/image.yaml"
  run_case "dhi.io: '$u' fails, naming it" 1 "dhi.io package repository '$u' is not of shape"
done

# 102: a repositories: value that is a single string is read as one entry
fresh; auth_def "url: git+https://github.com/mm-weber/app.git#v1.0.0" "            # authenticity: signed-tag" \
  | sed "/^  repositories:$/,/dl-cdn/c\\  repositories: https://dhi.io/apk/alpine/v3.23/security" > "$SB/image/app/image.yaml"
grep -q '^  repositories: https://dhi.io/apk/alpine/v3.23/security$' "$SB/image/app/image.yaml" || { echo "FAIL case 102 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "dhi.io: a single-string repositories: value fails, naming it" 1 "dhi.io package repository 'https://dhi.io/apk/alpine/v3.23/security' is not of shape"

# 103: the action form. CONVENTIONS.md (Definitions) and user-manual.md (the
#      troubleshooting row for this lint) define an action as <name>/<name>@v<N>,
#      a named template inside the pinned frontend; '@v1' is no digest, so
#      'library/golang@v1' is not an image reference either. It has the action
#      form and keeps passing (case 12 unchanged).
fresh; uses_def "    - name: build
      pipeline:
        - uses: library/golang@v1" > "$SB/image/app/image.yaml"
run_case "uses: 'library/golang@v1' has the action form and passes" 0

# 104: a uses: digest is exactly 64 hex; characters after it are refused
fresh; uses_def "    - name: build
      uses: dhi.io/golang:1.27@${DIGEST}abc" > "$SB/image/app/image.yaml"
run_case "uses: a digest with trailing hex fails, naming it" 1 "'dhi.io/golang:1.27@${DIGEST}abc'"
fresh; uses_def "    - name: build
      uses: dhi.io/golang:1.27@${DIGEST}0" > "$SB/image/app/image.yaml"
run_case "uses: a 65-hex digest fails, naming it" 1 "'dhi.io/golang:1.27@${DIGEST}0'"

# 105: per-arch pins written arm64 first are not read by verify-arch-pins.sh;
#      refused alone, and beside a good pin, naming the var
fresh; tar_def "" "  APP_SHA256: '#{ target.arch == \"arm64\" ? \"$SHA64_ARM\" : \"$SHA64_AMD\" }'" > "$SB/image/app/image.yaml"
run_case "tarball pin: arm64-first pins alone fail" 1
fresh; tar_def "" "  APP_SHA256: '#{ target.arch == \"amd64\" ? \"$SHA64_AMD\" : \"$SHA64_ARM\" }'
  LIB_SHA256: '#{ target.arch == \"arm64\" ? \"$SHA64_ARM\" : \"$SHA64_AMD\" }'" > "$SB/image/app/image.yaml"
run_case "tarball pin: arm64-first pins beside a good pin fail, naming the var" 1 "LIB_SHA256"

# --- the checksum step of a tarball pin (review F6, cluster 3.12) -----------
# The tarball shape check reads the url and the per-arch pin var, not the step
# that uses them: grafana keeping GRAFANA_SHA256 and losing its 'sha256sum -c'
# step passed, so the build would stop checking the download it fetches. A
# cross-origin-checksum definition has a build step that runs 'sha256sum -c'
# (or --check) on the downloaded file (the files: path) and references the
# per-arch pin var; refused by name otherwise.

# 106: no checksum step at all is refused, naming the pin var and the command
fresh; tar_def | sed '/- name: verify checksum/,$d' > "$SB/image/app/image.yaml"
grep -q 'sha256sum' "$SB/image/app/image.yaml" && { echo "FAIL case 106 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "checksum step: a tarball without a sha256sum -c step fails, naming the var" 1 "APP_SHA256"
run_case "checksum step: a tarball without a sha256sum -c step fails, naming the command" 1 "sha256sum -c"

# 107: a step that names the pin var but does not check it is refused
fresh; tar_def | sed 's/| sha256sum -c -/> \/dev\/null/' > "$SB/image/app/image.yaml"
grep -q 'sha256sum' "$SB/image/app/image.yaml" && { echo "FAIL case 107 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "checksum step: the pin var echoed without sha256sum -c fails, naming the var" 1 "APP_SHA256"

# 108: a sha256sum -c step that does not reference the pin var is refused
fresh; tar_def | sed "s/\\\${APP_SHA256}/$SHA64_AMD/" > "$SB/image/app/image.yaml"
grep -q '{APP_SHA256}' "$SB/image/app/image.yaml" && { echo "FAIL case 108 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "checksum step: sha256sum -c without the pin var fails, naming the var" 1 "APP_SHA256"

# 109: a sha256sum -c step on another file than the download is refused,
#      naming the downloaded file
fresh; tar_def | sed 's#/app.tar.gz" | sha256sum#/other.tar.gz" | sha256sum#' > "$SB/image/app/image.yaml"
grep -q 'other.tar.gz" | sha256sum -c' "$SB/image/app/image.yaml" || { echo "FAIL case 109 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "checksum step: sha256sum -c on another file fails, naming the download" 1 "app.tar.gz"

# 110: controls: the long option passes, and so does the short one
fresh; tar_def | sed 's/sha256sum -c -/sha256sum --check -/' > "$SB/image/app/image.yaml"
grep -q 'sha256sum --check' "$SB/image/app/image.yaml" || { echo "FAIL case 110 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "checksum step: sha256sum --check on the download with the pin var passes" 0
fresh; tar_def > "$SB/image/app/image.yaml"
run_case "checksum step: sha256sum -c on the download with the pin var passes" 0

# 111: the real grafana without its verify step is refused, naming
#      GRAFANA_SHA256 and the file; as shipped it passes (case 95)
if in_tree image/grafana "checksum step: grafana without its sha256sum -c step fails"; then
  fresh; rm -rf "$SB/image/app"; cp -r "$HERE/../image/grafana" "$SB/image/"
  sed -i '/- name: verify checksum/,/sha256sum -c -/d' "$SB/image/grafana/image.yaml"
  grep -q 'sha256sum' "$SB/image/grafana/image.yaml" && { echo "FAIL case 111 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
  run_case "checksum step: grafana without its sha256sum -c step fails, naming GRAFANA_SHA256" 1 "GRAFANA_SHA256"
  run_case "checksum step: grafana without its sha256sum -c step fails, naming the file" 1 "image/grafana/image.yaml"
fi

# --- every tarball download names its file (review F6, cluster 3.12) ---------
# The checksum-step rule (cases 106 to 111) ran only when the https download had
# a files: path, so a cross-origin-checksum definition that dropped both its
# path: and its 'sha256sum -c' step still passed: no named file, nothing to hold
# a step to. Every https url: in such a definition carries a path: (the file the
# checksum step checks), refused by name otherwise, and the checksum-step rule
# applies whether or not a path: is there.
TAR_URL='https://dl.example.com/app/release/1.0.0/app_1.0.0_linux_${target.arch}.tar.gz'

# 112: neither path: nor a checksum step is refused, naming the url, the
#      missing path: and the pin var no step checks
fresh; tar_def | sed -e '/^            path: /d' -e '/^      pipeline:/,$d' > "$SB/image/app/image.yaml"
grep -qE 'path:|sha256sum' "$SB/image/app/image.yaml" && { echo "FAIL case 112 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "download path: a tarball without path: or checksum step fails, naming the url" 1 "'$TAR_URL'"
run_case "download path: a tarball without path: or checksum step fails, naming path:" 1 "path:"
run_case "download path: a tarball without path: or checksum step fails, naming the var" 1 "APP_SHA256"

# 113: a dropped path: is refused on its own, the checksum step kept
fresh; tar_def | sed '/^            path: /d' > "$SB/image/app/image.yaml"
grep -q 'path:' "$SB/image/app/image.yaml" && { echo "FAIL case 113 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "download path: a tarball without path: fails, naming the url" 1 "'$TAR_URL'"

# 114: the real grafana without its path: and its verify step is refused,
#      naming its url and GRAFANA_SHA256; as shipped it passes (case 95). The
#      url expected is the one the shipped definition declares, read when the
#      case copies it, so a version bump (a new url) does not break a case
#      about the missing path:. It is the file's one https url: line, at any
#      depth, quoted or not; exactly one such line is what makes it the files:
#      download, and none or several is a fixture failure, never a check
#      against an empty url. The url is the text from https:// up to the first
#      whitespace or closing quote (a trailing comment is not part of it), as
#      the lint names it, without quotes, in its path: message: '<url>' has
#      no path:
if in_tree image/grafana "download path: grafana without path: or checksum step fails"; then
  fresh; rm -rf "$SB/image/app"; cp -r "$HERE/../image/grafana" "$SB/image/"
  GRAFANA_URL_RE='^[[:space:]]*(-[[:space:]]+)?url:[[:space:]]*["'\'']?https://'
  GRAFANA_URLS=$(grep -cE "$GRAFANA_URL_RE" "$HERE/../image/grafana/image.yaml")
  GRAFANA_URL=$(grep -E "$GRAFANA_URL_RE" "$HERE/../image/grafana/image.yaml" | sed -E 's#^[[:space:]]*(-[[:space:]]+)?url:[[:space:]]*["'\'']?(https://[^[:space:]"'\'']*).*$#\2#')
  sed -i -e '/^            path: \${source.dir}\/grafana.tar.gz/d' -e '/- name: verify checksum/,/sha256sum -c -/d' "$SB/image/grafana/image.yaml"
  grep -qE 'path: .*grafana.tar.gz|sha256sum' "$SB/image/grafana/image.yaml" && { echo "FAIL case 114 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
  if [ "$GRAFANA_URLS" = 1 ]; then
    run_case "download path: grafana without path: or checksum step fails, naming the url" 1 "'$GRAFANA_URL' has no path:"
  else
    echo "FAIL case 114 fixture: image/grafana/image.yaml has ${GRAFANA_URLS:-no} https url: lines, expected exactly one (its files: download)"; FAILURES=$((FAILURES+1))
  fi
  run_case "download path: grafana without path: or checksum step fails, naming GRAFANA_SHA256" 1 "GRAFANA_SHA256"
fi

# --- npm trees are installed from a committed lockfile (review F29; Req 7.5) -
# validate.yml installed the Renovate validator with 'npm install' and no
# lockfile, so the tree of about 830 packages resolved at install time. A
# workflow step that runs 'npm install' (or its alias 'npm i') or 'npx' is
# refused by file:line; 'npm ci' is allowed only where its working directory
# holds a package-lock.json beside a package.json, and a later step of the same
# job runs 'npm audit signatures' in that directory.
wf() { mkdir -p "$SB/.github/workflows"; cat > "$SB/.github/workflows/ci.yml"; }
npm_dir() { # dir [lock] -> a package.json there, and a package-lock.json with lock
  mkdir -p "$SB/$1"
  printf '{"name":"v","private":true,"dependencies":{"renovate":"41.173.1"}}\n' > "$SB/$1/package.json"
  [ "${2:-}" = lock ] && printf '{"name":"v","lockfileVersion":3,"requires":true,"packages":{}}\n' > "$SB/$1/package-lock.json"
  return 0
}
WF=.github/workflows/ci.yml
CI_STEPS='      - name: install
        working-directory: test/renovate
        run: npm ci --ignore-scripts --no-audit --no-fund'
AUDIT_STEP='      - name: signatures
        working-directory: test/renovate
        run: npm audit signatures'
wf_head() { printf 'name: ci\non: push\njobs:\n  check:\n    runs-on: ubuntu-latest\n    steps:\n'; }

# 115: npm install in a run block is refused, naming file:line and Req 7.5
fresh; { wf_head; cat <<'EOF'
      - name: renovate config
        run: |
          npm install --no-save renovate@41.173.1 json5@2.2.3
          ./node_modules/.bin/renovate-config-validator --strict renovate.json5
EOF
} | wf
run_case "npm lockfile: npm install fails, naming file:line" 1 "$WF:9"
run_case "npm lockfile: npm install fails, naming npm install" 1 "npm install"
run_case "npm lockfile: npm install fails, citing Req 7.5" 1 "Req 7.5"

# 116: the alias 'npm i' on a one-line run: is refused like npm install
fresh; { wf_head; printf '      - run: npm i renovate@41.173.1\n'; } | wf
run_case "npm lockfile: npm i fails, naming file:line" 1 "$WF:7"

# 117: npx fetching a package is refused, naming file:line and npx
fresh; { wf_head; printf '      - name: validate\n        run: npx --yes renovate@41.173.1 --version\n'; } | wf
run_case "npm lockfile: npx fails, naming file:line" 1 "$WF:8"
run_case "npm lockfile: npx fails, naming npx" 1 "npx"

# 118: npm ci where no package-lock.json sits beside the package.json is
#      refused, naming the missing lockfile; the signature step is there
fresh; npm_dir test/renovate; { wf_head; printf '%s\n%s\n' "$CI_STEPS" "$AUDIT_STEP"; } | wf
run_case "npm lockfile: npm ci without a lockfile fails, naming file:line" 1 "$WF:9"
run_case "npm lockfile: npm ci without a lockfile fails, naming package-lock.json" 1 "package-lock.json"

# 119: npm ci with its lockfile, but no npm audit signatures after it, is
#      refused, naming the missing check
fresh; npm_dir test/renovate lock; { wf_head; printf '%s\n' "$CI_STEPS"; } | wf
run_case "npm lockfile: npm ci without audit signatures fails, naming file:line" 1 "$WF:9"
run_case "npm lockfile: npm ci without audit signatures fails, naming the check" 1 "npm audit signatures"

# 120: lockfile, npm ci, then npm audit signatures in that directory passes
fresh; npm_dir test/renovate lock; { wf_head; printf '%s\n%s\n' "$CI_STEPS" "$AUDIT_STEP"; } | wf
run_case "npm lockfile: npm ci with lockfile and audit signatures passes" 0

# 121: npm audit signatures in another directory does not count
fresh; npm_dir test/renovate lock
{ wf_head; printf '%s\n      - name: signatures\n        run: npm audit signatures\n' "$CI_STEPS"; } | wf
run_case "npm lockfile: audit signatures in another directory fails" 1 "npm audit signatures"

# 122: npm audit signatures in another job does not count
fresh; npm_dir test/renovate lock
{ wf_head; printf '%s\n  verify:\n    runs-on: ubuntu-latest\n    steps:\n%s\n' "$CI_STEPS" "$AUDIT_STEP"; } | wf
run_case "npm lockfile: audit signatures in another job fails" 1 "npm audit signatures"

# 123: npm audit signatures before the npm ci does not count
fresh; npm_dir test/renovate lock; { wf_head; printf '%s\n%s\n' "$AUDIT_STEP" "$CI_STEPS"; } | wf
run_case "npm lockfile: audit signatures before npm ci fails" 1 "npm audit signatures"

# 124: the real workflows with test/renovate/'s package.json and lockfile pass
fresh; mkdir -p "$SB/.github" "$SB/test/renovate" "$SB/triage/rescan"; cp -r "$HERE/../.github/workflows" "$SB/.github/"
for f in package.json package-lock.json; do
  cp "$HERE/../test/renovate/$f" "$SB/test/renovate/" 2>/dev/null \
    || { echo "FAIL case 124 fixture: test/renovate/$f is not committed"; FAILURES=$((FAILURES+1)); }
done
# the go.mod files the setup-go jobs build
cp "$HERE/../test/go.mod" "$SB/test/"; cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
run_case "npm lockfile: the real workflows with test/renovate's lockfile pass" 0

# 125: the real workflows without test/renovate/package-lock.json are refused,
#      naming validate.yml and the missing lockfile
rm -f "$SB/test/renovate/package-lock.json"
run_case "npm lockfile: the real validate.yml without the lockfile fails, naming the file" 1 ".github/workflows/validate.yml:"
run_case "npm lockfile: the real validate.yml without the lockfile fails, naming package-lock.json" 1 "package-lock.json"

# --- workflow rules read every workflow (review findings 3 and 4, 3.14) -----
# The workflow rules above read each workflow as one parsed YAML document. A
# file that is not exactly one document (two documents, a YAML error, no
# document at all) was skipped by every rule with no word, so a step in it went
# unchecked. It now fails by name and line, once.
wfn() { mkdir -p "$SB/.github/workflows"; cat > "$SB/.github/workflows/$1"; }

# 171: a workflow of two documents fails by name and the second one's line
fresh; printf 'name: a\non: push\njobs: {}\n---\nname: b\n' | wfn build.yml
run_case "workflow yaml: two documents fail, naming file and line" 1 "::error file=.github/workflows/build.yml,line=4::"
run_case "workflow yaml: two documents fail, saying lint-pins cannot check it" 1 ".github/workflows/build.yml: not one YAML document (lint-pins cannot check it)"
run_case "workflow yaml: two documents are reported once" 1 "lint-pins: 1 violation(s)"

# 172: a .yaml workflow with a YAML error fails by name and the error's line
fresh; printf 'name: a\non: push\njobs:\n  check:\n    runs-on: ubuntu-latest\n    steps: run: x\n' | wfn build.yaml
run_case "workflow yaml: a YAML error fails, naming file and line" 1 "::error file=.github/workflows/build.yaml,line=6::"
run_case "workflow yaml: a YAML error fails, saying lint-pins cannot check it" 1 ".github/workflows/build.yaml: not one YAML document (lint-pins cannot check it)"

# 173: an empty workflow (no document) fails by name, line 1
fresh; printf '' | wfn build.yml
run_case "workflow yaml: an empty workflow fails, naming file and line" 1 "::error file=.github/workflows/build.yml,line=1::"
run_case "workflow yaml: an empty workflow fails, saying lint-pins cannot check it" 1 ".github/workflows/build.yml: not one YAML document (lint-pins cannot check it)"

# --- every npm subcommand but ci and audit, and every other package runner ---
# The npm rule matched 'npm install', 'npm i', 'npm add', 'npm exec' and 'npx'
# right behind the word npm. An option before the subcommand, a backslash line
# break, another subcommand that resolves packages, or another runner (yarn,
# pnpm, npx, bunx, corepack) went through. Only 'npm ci' and 'npm audit' pass;
# a '#' comment on a shell line is not a command.

# 174: options before the subcommand are skipped: npm --prefix dir install
fresh; { wf_head; printf '      - run: npm --prefix test/renovate install renovate@41.173.1\n'; } | wf
run_case "npm runner: npm --prefix dir install fails, naming file:line" 1 "$WF:7"
run_case "npm runner: npm --prefix dir install fails, citing Req 7.5" 1 "Req 7.5"

# 175: npm -C dir i
fresh; { wf_head; printf '      - run: npm -C test/renovate i renovate@41.173.1\n'; } | wf
run_case "npm runner: npm -C dir i fails, naming file:line" 1 "$WF:7"

# 176: npm continued over a backslash line break, named by the npm line
fresh; { wf_head; cat <<'EOF'
      - name: renovate config
        run: |
          npm \
            install renovate@41.173.1
EOF
} | wf
run_case "npm runner: npm \\ newline install fails, naming file:line" 1 "$WF:9"

# 177: another npm subcommand that resolves packages (npm update)
fresh; { wf_head; printf '      - run: npm update renovate\n'; } | wf
run_case "npm runner: npm update fails, naming file:line" 1 "$WF:7"

# 178: yarn, pnpm, bunx and corepack, each on its own (a frozen lockfile too)
for cmd in 'yarn install --frozen-lockfile' 'pnpm install --frozen-lockfile' 'bunx renovate@41.173.1' 'corepack enable'; do
  fresh; { wf_head; printf '      - run: %s\n' "$cmd"; } | wf
  run_case "npm runner: '$cmd' fails, naming file:line" 1 "$WF:7"
done

# 179: yarn after && in a block run, named by its line
fresh; { wf_head; cat <<'EOF'
      - name: deps
        run: |
          echo deps
          cd test/renovate && yarn add renovate@41.173.1
EOF
} | wf
run_case "npm runner: yarn after && fails, naming file:line" 1 "$WF:10"

# 180: control: npm install inside a comment, whole-line and trailing, passes
fresh; { wf_head; cat <<'EOF'
      - name: note
        run: |
          # npm install renovate@41.173.1 would resolve at run time
          echo ok # npm install renovate@41.173.1
EOF
} | wf
run_case "npm runner: npm install in a comment passes" 0

# --- the working directory of npm ci and npm audit signatures --------------
# It comes from the step's working-directory, the job's or the workflow's
# defaults: run: working-directory, and a leading 'cd <dir> &&' in the same
# run line.

# 181: control: the job's defaults: run: working-directory places both
fresh; npm_dir test/renovate lock; cat <<'EOF' | wf
name: ci
on: push
jobs:
  check:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: test/renovate
    steps:
      - run: npm ci --ignore-scripts --no-audit --no-fund
      - run: npm audit signatures
EOF
run_case "npm dir: job defaults working-directory with lockfile and audit passes" 0

# 182: cd dir && npm ci && npm audit signatures in one step passes
fresh; npm_dir test/renovate lock
{ wf_head; printf '      - run: cd test/renovate && npm ci --ignore-scripts --no-audit --no-fund && npm audit signatures\n'; } | wf
run_case "npm dir: cd test/renovate && npm ci && npm audit signatures passes" 0

# 183: cd dir && npm ci, then an audit step with that working-directory, passes
fresh; npm_dir test/renovate lock
{ wf_head; printf '      - run: cd test/renovate && npm ci --ignore-scripts --no-audit --no-fund\n%s\n' "$AUDIT_STEP"; } | wf
run_case "npm dir: cd test/renovate && npm ci with a later audit step there passes" 0

# 184: cd dir && npm ci where dir has no lockfile fails, though the
#      workflow's root has one and an audit there
fresh; npm_dir . lock; mkdir -p "$SB/sub"
{ wf_head; printf '      - run: cd sub && npm ci --ignore-scripts\n      - run: npm audit signatures\n'; } | wf
run_case "npm dir: cd sub && npm ci without a lockfile in sub fails, naming file:line" 1 "$WF:7"
run_case "npm dir: cd sub && npm ci without a lockfile in sub fails, naming sub/" 1 "npm ci in sub/"

# 185: cd dir && npm ci with no audit in dir fails, naming dir
fresh; npm_dir test/renovate lock
{ wf_head; printf '      - run: cd test/renovate && npm ci --ignore-scripts\n'; } | wf
run_case "npm dir: cd test/renovate && npm ci without audit fails, naming the directory" 1 "npm ci in test/renovate/ is not followed"

# --- the audit step can fail the job ---------------------------------------
# npm audit signatures only guards the tree when its failure fails the job.

audit_wf() { # run-lines (each '        key: value' after the step name) -> CI_STEPS, then the audit step
  { wf_head; printf '%s\n      - name: signatures\n        working-directory: test/renovate\n%s\n' "$CI_STEPS" "$1"; } | wf
}

# 186: || true after the audit is refused
fresh; npm_dir test/renovate lock; audit_wf '        run: npm audit signatures || true'
run_case "npm audit: npm audit signatures || true fails" 1 "npm audit signatures"

# 187: || : after the audit is refused
fresh; npm_dir test/renovate lock; audit_wf "        run: 'npm audit signatures || :'"
run_case "npm audit: npm audit signatures || : fails" 1 "npm audit signatures"

# 188: continue-on-error: true on the audit step is refused
fresh; npm_dir test/renovate lock
audit_wf '        continue-on-error: true
        run: npm audit signatures'
run_case "npm audit: continue-on-error: true on the audit step fails" 1 "npm audit signatures"

# 189: set +e before the audit in its run block is refused
fresh; npm_dir test/renovate lock
audit_wf '        run: |
          set +e
          npm audit signatures'
run_case "npm audit: set +e before the audit fails" 1 "npm audit signatures"

# 190: control: if: always() on the audit step passes
fresh; npm_dir test/renovate lock
audit_wf '        if: always()
        run: npm audit signatures'
run_case "npm audit: if: always() on the audit step passes" 0

# --- the signature script counts as the audit of its directory (PR I) -------
# validate's step "renovate validator signatures" failed on 2026-12-07 when the
# registry answered an attestation read with "OK" where JSON belongs. The step
# calls scripts/npm-audit-signatures.sh <dir>, which runs 'npm audit
# signatures' in <dir> and retries a registry read failure (spec items 48 to
# 51, Req 7.5). The call counts as the audit of <dir>, the argument resolved
# against the step's working directory, under the bare command's conditions:
# later in the same job than the npm ci, and able to fail the job.
OTHER_CI='      - name: install other
        working-directory: test/other
        run: npm ci --ignore-scripts --no-audit --no-fund'
call_step() { printf '      - name: signatures\n        run: scripts/npm-audit-signatures.sh %s\n' "$1"; }
call_wf() { # lines after the step name -> CI_STEPS, then the step 'signatures' holding them
  { wf_head; printf '%s\n      - name: signatures\n%s\n' "$CI_STEPS" "$1"; } | wf
}
call_refused() { # name, line -> the lint fails, one line naming $WF:<line> and that the call cannot fail the job
  local name="$1" ln="$2" out before=$FAILURES
  run_case "$name, naming file:line" 1 "$WF:$ln: "
  [ "$FAILURES" -eq "$before" ] || return
  out=$("$LINT" "$SB" 2>&1)
  if grep -F "$WF:$ln: " <<<"$out" | grep -qF "cannot fail the job"; then
    echo "ok   $name, saying it cannot fail the job"
  else
    echo "FAIL $name: no line names $WF:$ln and 'cannot fail the job'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  fi
}

# 232: npm ci in test/renovate, then the script naming test/renovate in a later
#      step with no working-directory, passes
fresh; npm_dir test/renovate lock; { wf_head; printf '%s\n' "$CI_STEPS"; call_step test/renovate; } | wf
run_case "npm script: npm ci, then scripts/npm-audit-signatures.sh test/renovate passes" 0

# 233: the directory is the argument resolved against the step's
#      working-directory: '.' in test/renovate, 'renovate' in test, and
#      test/renovate at the root through ./scripts/
fresh; npm_dir test/renovate lock
call_wf '        working-directory: test/renovate
        run: ../../scripts/npm-audit-signatures.sh .'
run_case "npm script: ../../scripts/npm-audit-signatures.sh . in working-directory test/renovate passes" 0
fresh; npm_dir test/renovate lock
call_wf '        working-directory: test
        run: ../scripts/npm-audit-signatures.sh renovate'
run_case "npm script: ../scripts/npm-audit-signatures.sh renovate in working-directory test passes" 0
fresh; npm_dir test/renovate lock
call_wf '        run: ./scripts/npm-audit-signatures.sh test/renovate'
run_case "npm script: ./scripts/npm-audit-signatures.sh test/renovate passes" 0

# 234: the script naming test/other is test/other's audit, after its own npm
#      ci, and not test/renovate's: the npm ci in test/renovate is the one
#      violation, by file:line
fresh; npm_dir test/renovate lock; npm_dir test/other lock
{ wf_head; printf '%s\n%s\n' "$CI_STEPS" "$OTHER_CI"; call_step test/other; } | wf
run_case "npm script: scripts/npm-audit-signatures.sh test/other leaves npm ci in test/renovate unaudited, naming file:line" 1 "$WF:9: npm ci in test/renovate/ is not followed"
run_case "npm script: scripts/npm-audit-signatures.sh test/other counts for test/other only, one violation" 1 "lint-pins: 1 violation(s)"

# 235: a call that cannot fail the job is refused by file:line and does not
#      count: || true after it, set +e before it, continue-on-error on its step
fresh; npm_dir test/renovate lock
call_wf '        run: scripts/npm-audit-signatures.sh test/renovate || true'
call_refused "npm script: scripts/npm-audit-signatures.sh test/renovate || true fails" 11
run_case "npm script: scripts/npm-audit-signatures.sh test/renovate || true does not count" 1 "$WF:9: npm ci in test/renovate/ is not followed"
fresh; npm_dir test/renovate lock
call_wf '        run: |
          set +e
          scripts/npm-audit-signatures.sh test/renovate'
call_refused "npm script: set +e before scripts/npm-audit-signatures.sh fails" 13
run_case "npm script: set +e before scripts/npm-audit-signatures.sh does not count" 1 "$WF:9: npm ci in test/renovate/ is not followed"
fresh; npm_dir test/renovate lock
call_wf '        continue-on-error: true
        run: scripts/npm-audit-signatures.sh test/renovate'
call_refused "npm script: continue-on-error: true on the scripts/npm-audit-signatures.sh step fails" 12
run_case "npm script: continue-on-error: true on the scripts/npm-audit-signatures.sh step does not count" 1 "$WF:9: npm ci in test/renovate/ is not followed"

# 236: a call before the npm ci of its directory does not count: the call
#      naming test/other comes before test/other's npm ci, the call naming
#      test/renovate after test/renovate's, so the npm ci in test/other is the
#      one violation, by file:line
fresh; npm_dir test/renovate lock; npm_dir test/other lock
{ wf_head; call_step test/other; printf '%s\n%s\n' "$CI_STEPS" "$OTHER_CI"; call_step test/renovate; } | wf
run_case "npm script: scripts/npm-audit-signatures.sh test/other before its npm ci leaves it unaudited, naming file:line" 1 "$WF:14: npm ci in test/other/ is not followed"
run_case "npm script: scripts/npm-audit-signatures.sh test/renovate after its npm ci counts, one violation" 1 "lint-pins: 1 violation(s)"

# 237: only the repository's own script counts (review of PR I, finding 6):
#      the script path, joined to the step's working directory and
#      normalised, is scripts/npm-audit-signatures.sh at the root. An absolute
#      path, another script of that name (a package's under node_modules, a
#      vendored copy) and a path that leaves the repository do not count, so
#      the npm ci in test/renovate is the one violation, by file:line; the
#      call naming test/other beside it counts, so a lint that counts no call
#      fails as well as one that counts every call. The spellings that count
#      are cases 232 and 233.
not_counted() { # lines after the step name, case name -> CI_STEPS, OTHER_CI, the step 'suspect' holding the lines, then the script naming test/other
  fresh; npm_dir test/renovate lock; npm_dir test/other lock
  { wf_head; printf '%s\n%s\n      - name: suspect\n%s\n' "$CI_STEPS" "$OTHER_CI" "$1"; call_step test/other; } | wf
  run_case "$2 leaves npm ci in test/renovate unaudited, naming file:line" 1 "$WF:9: npm ci in test/renovate/ is not followed"
  run_case "$2 does not count, one violation" 1 "lint-pins: 1 violation(s)"
}
not_counted '        run: /tmp/x/scripts/npm-audit-signatures.sh test/renovate' \
  'npm script: /tmp/x/scripts/npm-audit-signatures.sh test/renovate (an absolute path)'
not_counted '        working-directory: test/renovate
        run: node_modules/evil/scripts/npm-audit-signatures.sh .' \
  'npm script: node_modules/evil/scripts/npm-audit-signatures.sh . in working-directory test/renovate (another script of that name)'
not_counted '        run: vendor/scripts/npm-audit-signatures.sh test/renovate' \
  'npm script: vendor/scripts/npm-audit-signatures.sh test/renovate (another script of that name)'
not_counted '        run: ../scripts/npm-audit-signatures.sh test/renovate' \
  'npm script: ../scripts/npm-audit-signatures.sh test/renovate at the root (leaves the repository)'

# 238: an argument holding a '$' does not count: the lint cannot know what a
#      variable or a command substitution holds, so $X/../test/renovate does
#      not count for test/renovate although it normalises to it
not_counted '        run: scripts/npm-audit-signatures.sh $X/../test/renovate' \
  'npm script: scripts/npm-audit-signatures.sh $X/../test/renovate'
not_counted '        run: scripts/npm-audit-signatures.sh "${DIR}"' \
  'npm script: scripts/npm-audit-signatures.sh "${DIR}"'
not_counted '        run: scripts/npm-audit-signatures.sh $(pwd)/test/renovate' \
  'npm script: scripts/npm-audit-signatures.sh $(pwd)/test/renovate'

# 239: a script path holding a '$' does not count either (Req 7.5): at run
#      time the variable decides which file runs, so
#      $X/../scripts/npm-audit-signatures.sh does not count although it
#      normalises to scripts/npm-audit-signatures.sh, and
#      "${GITHUB_WORKSPACE}/scripts/..." (in a block scalar, as a run: value
#      opening with a quote would not be YAML) and $PWD/scripts/... do not
#      count although on a runner they name the repository's script
not_counted '        run: $X/../scripts/npm-audit-signatures.sh test/renovate' \
  'npm script: $X/../scripts/npm-audit-signatures.sh test/renovate'
not_counted '        run: |
          "${GITHUB_WORKSPACE}/scripts/npm-audit-signatures.sh" test/renovate' \
  'npm script: "${GITHUB_WORKSPACE}/scripts/npm-audit-signatures.sh" test/renovate'
not_counted '        run: $PWD/scripts/npm-audit-signatures.sh test/renovate' \
  'npm script: $PWD/scripts/npm-audit-signatures.sh test/renovate'

# --- BuildKit and binfmt pinned by digest (review F30, Req 7.5) ------------
# docker/setup-buildx-action and docker/setup-qemu-action pick their images by
# moving tags when no 'with:' names one (moby/buildkit:buildx-stable-1 and
# tonistiigi/binfmt:latest), so the BuildKit that builds what gets signed could
# change under the pinned action SHA. A use of setup-buildx-action fails by
# file:line unless its 'with: driver-opts' holds
# image=moby/buildkit:<version>@sha256:<64 hex>; a use of setup-qemu-action
# fails unless its 'with: image' is tonistiigi/binfmt:<version>@sha256:<64 hex>.
BUILDX_USES='docker/setup-buildx-action@e468171a9de216ec08956ac3ada2f0791b6bd435 # v3.11.1'
QEMU_USES='docker/setup-qemu-action@29109295f81e9208d7d86ff1c6c12d2833863392 # v3.6.0'
BK_PIN="moby/buildkit:v0.26.2@$DIGEST"
BINFMT_PIN="tonistiigi/binfmt:qemu-v10.0.4@$DIGEST"

# 126: setup-buildx-action with no with: is refused, naming file:line and the
#      missing BuildKit digest
fresh; { wf_head; printf '      - uses: %s\n' "$BUILDX_USES"; } | wf
run_case "buildkit pin: setup-buildx-action without with: fails, naming file:line" 1 "$WF:7"
run_case "buildkit pin: setup-buildx-action without with: fails, naming the input" 1 "setup-buildx-action without a BuildKit digest (driver-opts image=moby/buildkit:"

# 127: driver-opts naming BuildKit by tag only is refused
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: image=moby/buildkit:v0.26.2\n' "$BUILDX_USES"; } | wf
run_case "buildkit pin: driver-opts with a tag-only image fails, naming file:line" 1 "$WF:7"
run_case "buildkit pin: driver-opts with a tag-only image fails, naming driver-opts" 1 "driver-opts"

# 128: a digest that is not 64 hex does not count
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: image=moby/buildkit:v0.26.2@sha256:PENDING\n' "$BUILDX_USES"; } | wf
run_case "buildkit pin: driver-opts with a placeholder digest fails" 1 "setup-buildx-action"

# 129: driver-opts with other options but no image= is refused
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: network=host\n' "$BUILDX_USES"; } | wf
run_case "buildkit pin: driver-opts without image= fails" 1 "$WF:7"

# 130: another image digest-pinned in driver-opts is not BuildKit
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: image=ghcr.io/x/buildkit:v0.26.2@%s\n' "$BUILDX_USES" "$DIGEST"; } | wf
run_case "buildkit pin: driver-opts with a non-moby image fails" 1 "$WF:7"

# 131: controls: the BuildKit digest passes, on one line and as one line of a
#      multi-line driver-opts block
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: image=%s\n' "$BUILDX_USES" "$BK_PIN"; } | wf
run_case "buildkit pin: driver-opts image=moby/buildkit:<version>@sha256 passes" 0
fresh; { wf_head; printf '      - uses: %s\n        with:\n          driver-opts: |\n            network=host\n            image=%s\n' "$BUILDX_USES" "$BK_PIN"; } | wf
run_case "buildkit pin: a multi-line driver-opts holding the pin passes" 0

# 132: setup-qemu-action with no with: is refused, naming file:line and the
#      missing binfmt digest
fresh; { wf_head; printf '      - uses: %s\n' "$QEMU_USES"; } | wf
run_case "binfmt pin: setup-qemu-action without with: fails, naming file:line" 1 "$WF:7"
run_case "binfmt pin: setup-qemu-action without with: fails, naming the action" 1 "setup-qemu-action"
run_case "binfmt pin: setup-qemu-action without with: fails, naming tonistiigi/binfmt" 1 "tonistiigi/binfmt"

# 133: with: image naming binfmt by tag only is refused
fresh; { wf_head; printf '      - uses: %s\n        with:\n          image: tonistiigi/binfmt:qemu-v10.0.4\n' "$QEMU_USES"; } | wf
run_case "binfmt pin: image with a tag only fails, naming file:line" 1 "$WF:7"

# 134: another image digest-pinned is not binfmt
fresh; { wf_head; printf '      - uses: %s\n        with:\n          image: docker.io/x/binfmt:qemu-v10.0.4@%s\n' "$QEMU_USES" "$DIGEST"; } | wf
run_case "binfmt pin: a non-tonistiigi image fails" 1 "$WF:7"

# 135: control: the binfmt digest passes
fresh; { wf_head; printf '      - uses: %s\n        with:\n          image: %s\n' "$QEMU_USES" "$BINFMT_PIN"; } | wf
run_case "binfmt pin: image tonistiigi/binfmt:<version>@sha256 passes" 0

# 136: both actions in one job, each pinned, pass; the real build.yml is held
#      to the same rule by case 124
fresh; { wf_head; printf '      - uses: %s\n        with:\n          image: %s\n      - uses: %s\n        with:\n          driver-opts: image=%s\n' "$QEMU_USES" "$BINFMT_PIN" "$BUILDX_USES" "$BK_PIN"; } | wf
run_case "buildkit and binfmt pins: both pinned in one job pass" 0

# --- the Go toolchain comes through the module proxy (review F30, Req 7.5) --
# actions/setup-go installs a Go from its own download, outside any checksum
# here. Each go.mod carries a 'toolchain go1.x.y' line, and every job using
# setup-go sets GOTOOLCHAIN (step, job or workflow env) to exactly that
# version, so the go command fetches the toolchain through the module proxy,
# checked against the checksum database; setup-go only bootstraps. A go.mod
# without the line fails by file:line; a setup-go job whose GOTOOLCHAIN is
# missing or differs from the toolchain line of the go.mod its go-version-file
# names (or, without one, of a go.mod the job builds) fails naming the step;
# 'local', 'auto', 'path' and '+auto' are refused.
# setup-go only bootstraps (review F30 part 2b, GREEN-73: setup-go reads a
# go.mod's toolchain line through go-version-file and installs that exact
# toolchain from its own download, so GOTOOLCHAIN finds it present and never
# fetches it through the proxy). A setup-go step gives 'go-version' equal to the
# 'go' line of the go.mod its job builds; go-version-file naming a go.mod with a
# toolchain line, a go-version other than that go line, and a go-version equal
# to the GOTOOLCHAIN in force are refused by the step's file:line.
SETUP_GO_USES='actions/setup-go@b7ad1dad31e06c5925ef5d2fc7ad053ef454303e # v7.0.0'
gomod() { # dir [toolchain] -> dir/go.mod with a go line on line 3 and the toolchain line on line 5
  mkdir -p "$SB/$1"
  printf 'module example.com/%s\n\ngo 1.26.0\n' "$1" > "$SB/$1/go.mod"
  [ -n "${2:-}" ] && printf '\ntoolchain %s\n' "$2" >> "$SB/$1/go.mod"
  return 0
}
gowf() { # GOTOOLCHAIN at: none|step|job|workflow, value, [with-line], [GITHUB_ENV value] -> setup-go (go-version '1.26.0' by default), [the GITHUB_ENV write], then go build in test/
  local at="$1" v="${2:-}" with="${3:-go-version: '1.26.0'}" write="${4:-}"
  # the comment the pin check wants (case 249), unless the case gives one
  [[ "$with" == "go-version: "* && "$with" != *"#"* ]] && with="$with # go line of test/go.mod"
  printf 'name: ci\non: push\n'
  [ "$at" = workflow ] && printf 'env:\n  GOTOOLCHAIN: %s\n' "$v"
  printf 'jobs:\n  check:\n    runs-on: ubuntu-latest\n'
  [ "$at" = job ] && printf '    env:\n      GOTOOLCHAIN: %s\n' "$v"
  printf '    steps:\n      - uses: %s\n        with:\n          %s\n' "$SETUP_GO_USES" "$with"
  [ "$at" = step ] && printf '        env:\n          GOTOOLCHAIN: %s\n' "$v"
  [ -n "$write" ] && goenv_step "$write"
  printf '      - name: build\n        working-directory: test\n        run: go build ./...\n'
}
# the step that undoes setup-go's GOTOOLCHAIN=local (review blocker 1, 3.14)
goenv_step() { printf '      - name: GOTOOLCHAIN after setup-go\n        run: echo "GOTOOLCHAIN=%s" >> "$GITHUB_ENV"\n' "$1"; }
setup_go_line() { grep -n 'actions/setup-go@' "$SB/$WF" | cut -d: -f1; }

# 137: a go.mod without a toolchain line is refused by file:line, naming
#      the missing line; no workflow needed
fresh; gomod test
run_case "go toolchain: a go.mod without a toolchain line fails, naming file:line" 1 "test/go.mod:3"
run_case "go toolchain: a go.mod without a toolchain line fails, naming toolchain" 1 "toolchain go1."
fresh; gomod triage/rescan
run_case "go toolchain: triage/rescan/go.mod without a toolchain line fails, naming the file" 1 "triage/rescan/go.mod:"

# 138: a toolchain line that is not go1.x.y is refused
fresh; gomod test go1.26
run_case "go toolchain: 'toolchain go1.26' (no patch) fails, naming the file" 1 "test/go.mod:5"
fresh; gomod test default
run_case "go toolchain: 'toolchain default' fails, naming the file" 1 "test/go.mod:5"

# 139: control: a go.mod with 'toolchain go1.26.3' passes
fresh; gomod test go1.26.3
run_case "go toolchain: a go.mod with toolchain go1.26.3 passes" 0

# 140: setup-go without GOTOOLCHAIN is refused, naming the step's file:line,
#      the expected value and the go.mod it comes from
fresh; gomod test go1.26.3; gowf none | wf
run_case "go toolchain: setup-go without GOTOOLCHAIN fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain: setup-go without GOTOOLCHAIN fails, naming the value" 1 "GOTOOLCHAIN=go1.26.3"
run_case "go toolchain: setup-go without GOTOOLCHAIN fails, naming the go.mod" 1 "test/go.mod"

# 141: controls: GOTOOLCHAIN equal to the toolchain line passes, set on the
#      step, the job or the workflow (with the GITHUB_ENV write after setup-go,
#      3.14: the env key alone no longer passes)
for at in step job workflow; do
  fresh; gomod test go1.26.3; gowf "$at" go1.26.3 "go-version: '1.26.0'" go1.26.3 | wf
  run_case "go toolchain: GOTOOLCHAIN=go1.26.3 in $at env passes" 0
done

# 142: a GOTOOLCHAIN that differs from the toolchain line is refused
fresh; gomod test go1.26.3; gowf job go1.26.2 | wf
run_case "go toolchain: GOTOOLCHAIN=go1.26.2 against toolchain go1.26.3 fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain: GOTOOLCHAIN=go1.26.2 against toolchain go1.26.3 fails, naming the value" 1 "GOTOOLCHAIN=go1.26.3"

# 143: 'local', 'auto', 'path' and a '+auto' or '+path' suffix are refused,
#      even when the version agrees with the toolchain line
for v in local auto path go1.26.3+auto go1.26.3+path; do
  fresh; gomod test go1.26.3; gowf job "$v" | wf
  run_case "go toolchain: GOTOOLCHAIN=$v fails, naming file:line" 1 "$WF:$(setup_go_line)"
done

# 144: the go.mod the setup-go job builds, without a toolchain line, fails by
#      its file:line, whatever GOTOOLCHAIN says
fresh; gomod test; gowf job go1.26.3 | wf
run_case "go toolchain: the built go.mod without toolchain fails, naming it" 1 "test/go.mod:3"

# 145: the go.mod the job builds decides, not another one: the job env agrees
#      with triage/rescan/go.mod but the job builds in test/
fresh; gomod test go1.26.3; gomod triage/rescan go1.25.14; gowf job go1.25.14 | wf
run_case "go toolchain: GOTOOLCHAIN of another go.mod than the built one fails" 1 "GOTOOLCHAIN=go1.26.3"

# 146: without go-version-file, the go.mod of the directory the job builds in
#      decides; with no go.mod to read, the step is refused by file:line
fresh; gomod test go1.26.3; gowf job go1.26.3 "go-version: '1.26.0'" go1.26.3 | wf
run_case "go toolchain: go-version with GOTOOLCHAIN equal to the built go.mod passes" 0
fresh; gomod test go1.26.3; gowf job go1.26.2 | wf
run_case "go toolchain: go-version with GOTOOLCHAIN differing from the built go.mod fails" 1 "$WF:$(setup_go_line)"
fresh; gowf job go1.26.3 | sed -e '/working-directory: test/d' | wf
grep -q 'working-directory' "$SB/$WF" && { echo "FAIL case 146 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "go toolchain: setup-go with no go.mod to read fails, naming the step" 1 "$WF:$(setup_go_line)"

# 147: the real e2e.yml without its GITHUB_ENV write of GOTOOLCHAIN is refused,
#      naming the file and the value; as shipped it passes (case 124). Since
#      3.14 the env key is optional, so the write is what is taken out. The
#      value is the toolchain line of the shipped test/go.mod, the go.mod the
#      e2e job builds, read when the case copies it, so a toolchain bump
#      (Renovate moves that line and the workflows' GOTOOLCHAIN in one pull
#      request) does not break the case. It is read by fields, as the lint
#      reads it: the one line whose first field is toolchain, its second field
#      goN.N.N; none or several such lines, or another value, is a fixture
#      failure, never a check against it. In e2e.yml it is matched with its
#      dots escaped and neither a digit nor a dot after it (so go1.26.1 does
#      not match go1.26.11)
fresh; mkdir -p "$SB/.github" "$SB/test/renovate" "$SB/triage/rescan"; cp -r "$HERE/../.github/workflows" "$SB/.github/"
cp "$HERE/../test/renovate/package.json" "$HERE/../test/renovate/package-lock.json" "$SB/test/renovate/" 2>/dev/null
cp "$HERE/../test/go.mod" "$SB/test/"; cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
GO_TOOLCHAINS=$(grep -cE '^[[:space:]]*toolchain([[:space:]]|$)' "$HERE/../test/go.mod")
GO_TOOLCHAIN=$(sed -nE 's/^[[:space:]]*toolchain[[:space:]]+(go[0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*$/\1/p' "$HERE/../test/go.mod")
if [ "$GO_TOOLCHAINS" != 1 ]; then
  echo "FAIL case 147 fixture: test/go.mod has ${GO_TOOLCHAINS:-no} toolchain lines, the case needs exactly one"; FAILURES=$((FAILURES+1))
elif [ -z "$GO_TOOLCHAIN" ]; then
  echo "FAIL case 147 fixture: test/go.mod's toolchain line is not 'toolchain goN.N.N', no value the case can use"; FAILURES=$((FAILURES+1))
else
  grep -q "GOTOOLCHAIN=${GO_TOOLCHAIN//./\\.}[^0-9.].*GITHUB_ENV" "$SB/.github/workflows/e2e.yml" || { echo "FAIL case 147 fixture: e2e.yml writes no GOTOOLCHAIN=$GO_TOOLCHAIN to GITHUB_ENV to remove"; FAILURES=$((FAILURES+1)); }
  sed -i "/GOTOOLCHAIN=${GO_TOOLCHAIN//./\\.}[^0-9.].*GITHUB_ENV/d" "$SB/.github/workflows/e2e.yml"
  run_case "go toolchain: the real e2e.yml without its GITHUB_ENV write fails, naming the file" 1 ".github/workflows/e2e.yml:"
  run_case "go toolchain: the real e2e.yml without its GITHUB_ENV write fails, naming the value" 1 "not followed by a step writing GOTOOLCHAIN=$GO_TOOLCHAIN to GITHUB_ENV"
fi

# 148: go-version-file naming a go.mod with a toolchain line is refused by the
#      step's file:line, even with GOTOOLCHAIN equal to that line: setup-go
#      would install the toolchain itself, so the proxy never serves it
fresh; gomod test go1.26.3; gowf job go1.26.3 "go-version-file: test/go.mod" | wf
run_case "go bootstrap: go-version-file on a go.mod with toolchain fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go bootstrap: go-version-file on a go.mod with toolchain fails, naming why" 1 "setup-go installs the toolchain itself"
run_case "go bootstrap: go-version-file on a go.mod with toolchain fails, naming the go.mod and its toolchain" 1 "go-version-file test/go.mod has toolchain go1.26.3"
run_case "go bootstrap: go-version-file on a go.mod with toolchain fails, naming the go-version to give" 1 "give go-version 1.26.0"

# 240: the go-version to give is the go line of the go.mod go-version-file
#      names: a go line other than gomod()'s 1.26.0 and other than the
#      toolchain version is the one named
fresh; mkdir -p "$SB/test"; printf 'module example.com/test\n\ngo 1.26.1\n\ntoolchain go1.26.3\n' > "$SB/test/go.mod"
gowf job go1.26.3 "go-version-file: test/go.mod" | wf
run_case "go bootstrap: go-version-file on a go.mod with go 1.26.1 fails, naming the go-version to give" 1 "give go-version 1.26.1 so"

# 149: a go-version equal to the GOTOOLCHAIN in force is refused: the bootstrap
#      would be the toolchain itself (a go.mod whose go line equals its
#      toolchain line, so the go-version agrees with the go line)
fresh; mkdir -p "$SB/test"; printf 'module example.com/test\n\ngo 1.26.3\n\ntoolchain go1.26.3\n' > "$SB/test/go.mod"
gowf job go1.26.3 "go-version: '1.26.3'" | wf
run_case "go bootstrap: go-version equal to GOTOOLCHAIN fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go bootstrap: go-version equal to GOTOOLCHAIN fails, naming why" 1 "toolchain itself"

# 150: a go-version other than the go line of the built go.mod is refused,
#      naming the go-version to give: a minor-only, a patch other than the go
#      line, and the GOTOOLCHAIN version itself
for gv in "'1.26'" "'1.26.1'" "'1.26.3'" "'1.27.0'"; do
  fresh; gomod test go1.26.3; gowf job go1.26.3 "go-version: $gv" | wf
  run_case "go bootstrap: go-version $gv against go 1.26.0 fails, naming file:line" 1 "$WF:$(setup_go_line)"
  run_case "go bootstrap: go-version $gv against go 1.26.0 fails, naming the go line" 1 "go-version 1.26.0"
done

# 241: the go line named is the built go.mod's own: a go line other than
#      gomod()'s 1.26.0 and other than the toolchain version, against a
#      go-version that differs from it
fresh; mkdir -p "$SB/test"; printf 'module example.com/test\n\ngo 1.26.1\n\ntoolchain go1.26.3\n' > "$SB/test/go.mod"
gowf job go1.26.3 "go-version: '1.26.2'" | wf
run_case "go bootstrap: go-version '1.26.2' against go 1.26.1 fails, naming the go line" 1 "not go-version 1.26.1 ("

# 151: control: go-version equal to the go line, unquoted too, passes
fresh; gomod test go1.26.3; gowf job go1.26.3 "go-version: 1.26.0" go1.26.3 | wf
run_case "go bootstrap: unquoted go-version 1.26.0 equal to the go line passes" 0

# 152: the real workflows hold no go-version-file on a setup-go step, and the
#      real e2e.yml switched back to go-version-file is refused (as shipped
#      they pass, case 124). The go-version switched, and the one the lint
#      names to give, is the go line of the shipped test/go.mod (the lint holds
#      e2e.yml's go-version equal to it), read when the case copies it, so a
#      raised go line (a module bump can raise it) does not break the case. It
#      is read by fields, as the lint reads it: the one line whose first field
#      is go, its second field numbers separated by dots (1.26.0, 1.27); none
#      or several such lines, or another value, is a fixture failure, never a
#      check against it. In e2e.yml it is matched with its dots escaped
fresh; mkdir -p "$SB/.github" "$SB/test/renovate" "$SB/triage/rescan"; cp -r "$HERE/../.github/workflows" "$SB/.github/"
cp "$HERE/../test/renovate/package.json" "$HERE/../test/renovate/package-lock.json" "$SB/test/renovate/" 2>/dev/null
cp "$HERE/../test/go.mod" "$SB/test/"; cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
GO_LINES=$(grep -cE '^[[:space:]]*go([[:space:]]|$)' "$HERE/../test/go.mod")
GO_LINE=$(sed -nE 's/^[[:space:]]*go[[:space:]]+([0-9]+(\.[0-9]+)+)[[:space:]]*$/\1/p' "$HERE/../test/go.mod")
if grep -n 'go-version-file:' "$SB"/.github/workflows/*.yml; then
  echo "FAIL real workflows: a setup-go step still names go-version-file"; FAILURES=$((FAILURES+1))
else
  echo "ok   go bootstrap: the real workflows name no go-version-file"
fi
if [ "$GO_LINES" != 1 ]; then
  echo "FAIL case 152 fixture: test/go.mod has ${GO_LINES:-no} go lines, the case needs exactly one"; FAILURES=$((FAILURES+1))
elif [ -z "$GO_LINE" ]; then
  echo "FAIL case 152 fixture: test/go.mod's go line is not 'go' and numbers separated by dots, no value the case can use"; FAILURES=$((FAILURES+1))
else
  grep -q "go-version: '${GO_LINE//./\\.}'" "$SB/.github/workflows/e2e.yml" || { echo "FAIL case 152 fixture: e2e.yml gives no go-version '$GO_LINE' (the go line of test/go.mod) to switch"; FAILURES=$((FAILURES+1)); }
  sed -i "s#go-version: '${GO_LINE//./\\.}'#go-version-file: test/go.mod#" "$SB/.github/workflows/e2e.yml"
  run_case "go bootstrap: the real e2e.yml back on go-version-file fails, naming the file" 1 ".github/workflows/e2e.yml:"
  run_case "go bootstrap: the real e2e.yml back on go-version-file fails, naming the go-version to give" 1 "give go-version $GO_LINE so"
fi

# --- setup-go writes GOTOOLCHAIN=local to GITHUB_ENV (review blocker 1, 3.14)
# The pinned actions/setup-go v7.0.0 (b7ad1dad, src/main.ts:181-195) always
# writes GOTOOLCHAIN=local to GITHUB_ENV, and on the runner a GITHUB_ENV write
# overrides the job's env (actions/runner JobExtension.cs:245): after setup-go
# every step sees GOTOOLCHAIN=local and runs the bootstrap Go. So the step
# right after each setup-go step writes exactly 'GOTOOLCHAIN=go1.x.y' (the
# toolchain line of the go.mod the job builds) to "$GITHUB_ENV". The env keys
# become optional; when present they agree. Any later GOTOOLCHAIN of another
# value (a step's env, a later GITHUB_ENV write) is refused, as is a job whose
# go commands build go.mod files with different toolchain lines ('go -C dir'
# builds dir).
gojob() { # job-env-GOTOOLCHAIN (or ''), then the steps after setup-go on stdin -> one setup-go job
  printf 'name: ci\non: push\njobs:\n  check:\n    runs-on: ubuntu-latest\n'
  [ -n "$1" ] && printf '    env:\n      GOTOOLCHAIN: %s\n' "$1"
  printf "    steps:\n      - uses: %s\n        with:\n          go-version: '1.26.0' # go line of test/go.mod\n" "$SETUP_GO_USES"
  cat
}
BUILD_TEST='      - name: build
        working-directory: test
        run: go build ./...'

# 161: setup-go with GOTOOLCHAIN in the job env but no GITHUB_ENV write after
#      it is refused by the step's file:line, naming the write to add
fresh; gomod test go1.26.3; gowf job go1.26.3 | wf
run_case "go toolchain after setup-go: job env without the GITHUB_ENV write fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain after setup-go: job env without the GITHUB_ENV write fails, naming the write" 1 "setup-go not followed by a step writing GOTOOLCHAIN=go1.26.3 to GITHUB_ENV (setup-go writes GOTOOLCHAIN=local there)"

# 162: GOTOOLCHAIN set only on the setup-go step is refused: setup-go's own
#      GITHUB_ENV write outlives the step
fresh; gomod test go1.26.3; gowf step go1.26.3 | wf
run_case "go toolchain after setup-go: GOTOOLCHAIN only on the setup-go step fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain after setup-go: GOTOOLCHAIN only on the setup-go step fails, naming the write" 1 "not followed by a step writing GOTOOLCHAIN=go1.26.3 to GITHUB_ENV"

# 163: control: the GITHUB_ENV write right after setup-go, no env key anywhere,
#      passes (the env keys are optional)
fresh; gomod test go1.26.3; gowf none "" "go-version: '1.26.0'" go1.26.3 | wf
run_case "go toolchain after setup-go: the GITHUB_ENV write alone passes" 0

# 164: the write not right after setup-go (a go step runs between) is refused
fresh; gomod test go1.26.3
{ printf '%s\n' "$BUILD_TEST"; goenv_step go1.26.3; } | gojob go1.26.3 | wf
run_case "go toolchain after setup-go: the write after another step fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain after setup-go: the write after another step fails, naming the write" 1 "not followed by a step writing GOTOOLCHAIN=go1.26.3 to GITHUB_ENV"

# 165: the write of another value, or not exactly GOTOOLCHAIN=go1.x.y, or to
#      another file, is refused
fresh; gomod test go1.26.3; gowf none "" "go-version: '1.26.0'" go1.26.2 | wf
run_case "go toolchain after setup-go: a GITHUB_ENV write of go1.26.2 against toolchain go1.26.3 fails" 1 "GOTOOLCHAIN=go1.26.3"
for v in local go1.26.3+auto auto; do
  fresh; gomod test go1.26.3; gowf none "" "go-version: '1.26.0'" "$v" | wf
  run_case "go toolchain after setup-go: a GITHUB_ENV write of GOTOOLCHAIN=$v fails, naming the write" 1 "not followed by a step writing GOTOOLCHAIN=go1.26.3 to GITHUB_ENV"
done
fresh; gomod test go1.26.3; gowf none "" "go-version: '1.26.0'" go1.26.3 | sed 's/GITHUB_ENV/GITHUB_OUTPUT/' | wf
grep -q GITHUB_OUTPUT "$SB/$WF" || { echo "FAIL case 165 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "go toolchain after setup-go: the write to GITHUB_OUTPUT fails, naming the write" 1 "not followed by a step writing GOTOOLCHAIN=go1.26.3 to GITHUB_ENV"

# 166: an env key present beside the write must agree with it
fresh; gomod test go1.26.3; gowf job go1.26.2 "go-version: '1.26.0'" go1.26.3 | wf
run_case "go toolchain after setup-go: a job env of go1.26.2 beside the write fails, naming the value" 1 "GOTOOLCHAIN=go1.26.2"

# 167: after the write, a later step setting GOTOOLCHAIN to anything else is
#      refused: a step env 'GOTOOLCHAIN: local', a later GITHUB_ENV write of
#      local; a later step env equal to the toolchain line passes
fresh; gomod test go1.26.3
{ goenv_step go1.26.3; printf '%s\n        env:\n          GOTOOLCHAIN: local\n' "$BUILD_TEST"; } | gojob "" | wf
run_case "go toolchain after setup-go: a later step env GOTOOLCHAIN: local fails, naming the file" 1 "$WF:"
run_case "go toolchain after setup-go: a later step env GOTOOLCHAIN: local fails, naming local" 1 "local"
fresh; gomod test go1.26.3
{ goenv_step go1.26.3; printf '%s\n' "$BUILD_TEST"; printf '      - name: back to local\n        run: echo "GOTOOLCHAIN=local" >> "$GITHUB_ENV"\n'; } | gojob "" | wf
run_case "go toolchain after setup-go: a later GITHUB_ENV write of local fails, naming the file" 1 "$WF:"
run_case "go toolchain after setup-go: a later GITHUB_ENV write of local fails, naming local" 1 "local"
fresh; gomod test go1.26.3
{ goenv_step go1.26.3; printf '%s\n        env:\n          GOTOOLCHAIN: go1.26.3\n' "$BUILD_TEST"; } | gojob go1.26.3 | wf
run_case "go toolchain after setup-go: later env keys equal to the write pass" 0

# 168: a job whose go commands build go.mod files with different toolchain
#      lines is refused (survivor: several toolchains in one job was
#      accepted), by working-directory and by 'go -C dir'
fresh; gomod test go1.26.3; gomod triage/rescan go1.25.14
{ goenv_step go1.26.3; printf '%s\n      - name: rescan\n        working-directory: triage/rescan\n        run: go build ./...\n' "$BUILD_TEST"; } | gojob "" | wf
run_case "go toolchain after setup-go: two working-directories with different toolchains fail, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain after setup-go: two working-directories with different toolchains fail, naming why" 1 "different toolchain lines"
fresh; gomod test go1.26.3; gomod triage/rescan go1.25.14
{ goenv_step go1.26.3; printf '%s\n      - name: rescan\n        run: go -C triage/rescan build ./...\n' "$BUILD_TEST"; } | gojob "" | wf
run_case "go toolchain after setup-go: go -C a dir of another toolchain fails, naming file:line" 1 "$WF:$(setup_go_line)"
run_case "go toolchain after setup-go: go -C a dir of another toolchain fails, naming why" 1 "different toolchain lines"

# 169: 'go -C dir' counts as building dir (survivor): the toolchain line of the
#      -C directory decides, from the repository root
fresh; gomod triage/rescan go1.25.14
{ goenv_step go1.25.14; printf '      - name: rescan\n        run: go -C triage/rescan build ./...\n'; } | gojob "" | sed 's|# go line of test/|# go line of triage/rescan/|' | wf
run_case "go toolchain after setup-go: go -C triage/rescan with its toolchain written passes" 0
fresh; gomod triage/rescan go1.25.14
{ goenv_step go1.26.3; printf '      - name: rescan\n        run: go -C triage/rescan build ./...\n'; } | gojob "" | wf
run_case "go toolchain after setup-go: go -C triage/rescan with another toolchain written fails, naming the value" 1 "GOTOOLCHAIN=go1.25.14"

# 170: the real workflows: every setup-go step (validate.yml's two Go jobs,
#      e2e.yml, rescan.yml and build.yml's two reads of a published manifest,
#      the jobs function-read-amd64 and function-read-arm64, Req 6.73) is
#      followed by the step 'GOTOOLCHAIN after setup-go', commented with the
#      setup-go source line, then by the kept 'go version is the GOTOOLCHAIN
#      version' check; they pass without their job env GOTOOLCHAIN and fail
#      with a later step env GOTOOLCHAIN: local
real_out=$(python3 - "$HERE/.." <<'PY'
import glob, os, re, sys
import yaml
root = sys.argv[1]
write = re.compile(r'GOTOOLCHAIN=go1\.\d+\.\d+"?\s*>>\s*"?\$GITHUB_ENV')
def scalar(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
def text(node):
    return node.value.strip() if isinstance(node, yaml.ScalarNode) else ""
seen = []
for path in sorted(glob.glob(os.path.join(root, ".github/workflows/*.yml"))):
    rel = os.path.relpath(path, root)
    lines = open(path).read().splitlines()
    doc = yaml.compose(open(path))
    for jk, job in scalar(doc, "jobs").value:
        steps = scalar(job, "steps")
        if not isinstance(steps, yaml.SequenceNode):
            continue
        for i, step in enumerate(steps.value):
            if not text(scalar(step, "uses")).startswith("actions/setup-go@"):
                continue
            seen.append(f"{rel}:{jk.value}")
            nxt = steps.value[i + 1:i + 3]
            names = [text(scalar(s, "name")) for s in nxt]
            if names != ["GOTOOLCHAIN after setup-go", "go version is the GOTOOLCHAIN version"]:
                print(f"FAIL {rel} job {jk.value}: the steps after setup-go are {names}, not 'GOTOOLCHAIN after setup-go' then 'go version is the GOTOOLCHAIN version'")
                continue
            if not write.search(text(scalar(nxt[0], "run"))):
                print(f"FAIL {rel} job {jk.value}: 'GOTOOLCHAIN after setup-go' does not write GOTOOLCHAIN=go1.x.y to GITHUB_ENV")
            n = nxt[0].start_mark.line - 1
            comment = []
            while n >= 0 and lines[n].strip().startswith("#"):
                comment.append(lines[n]); n -= 1
            if not any("src/main.ts" in l for l in comment):
                print(f"FAIL {rel} job {jk.value}: 'GOTOOLCHAIN after setup-go' carries no comment citing the setup-go source line (src/main.ts)")
want = ["build.yml", "build.yml", "e2e.yml", "rescan.yml", "validate.yml", "validate.yml"]
got = sorted(os.path.basename(s.split(":")[0]) for s in seen)
if got != want:
    print(f"FAIL real workflows: setup-go jobs {seen}, expected validate.yml's two, e2e.yml, rescan.yml and build.yml's two reads of a published manifest")
PY
)
if [ -n "$real_out" ]; then
  printf '%s\n' "$real_out"; FAILURES=$((FAILURES + $(printf '%s\n' "$real_out" | wc -l)))
else
  echo "ok   go toolchain after setup-go: the real workflows write GOTOOLCHAIN right after setup-go, before the go version check"
fi
fresh; mkdir -p "$SB/.github" "$SB/test/renovate" "$SB/triage/rescan"; cp -r "$HERE/../.github/workflows" "$SB/.github/"
cp "$HERE/../test/renovate/package.json" "$HERE/../test/renovate/package-lock.json" "$SB/test/renovate/" 2>/dev/null
cp "$HERE/../test/go.mod" "$SB/test/"; cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
sed -i '/^ *GOTOOLCHAIN: go1\./d' "$SB"/.github/workflows/{validate,e2e,rescan,build}.yml
grep -q '^ *GOTOOLCHAIN: go1\.' "$SB"/.github/workflows/*.yml && { echo "FAIL case 170 fixture: a GOTOOLCHAIN env key is left"; FAILURES=$((FAILURES+1)); }
run_case "go toolchain after setup-go: the real workflows without their GOTOOLCHAIN env keys pass" 0
grep -q -- '- name: release switches (Req 7.7)' "$SB/.github/workflows/rescan.yml" || { echo "FAIL case 170 fixture: rescan.yml has no 'release switches' step to put a step before"; FAILURES=$((FAILURES+1)); }
sed -i '/- name: release switches (Req 7.7)/i\
      - name: back to local\
        env:\
          GOTOOLCHAIN: local\
        run: go version' "$SB/.github/workflows/rescan.yml"
grep -q 'name: back to local' "$SB/.github/workflows/rescan.yml" || { echo "FAIL case 170 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "go toolchain after setup-go: the real rescan.yml with a later step env GOTOOLCHAIN: local fails, naming the file" 1 ".github/workflows/rescan.yml:"

# --- the Renovate bot image pinned by digest (review F30 part 3, Req 7.5) ---
# renovatebot/github-action runs 'docker run' on '<renovate-image>:<renovate-version>'
# (src/docker.ts at the pinned SHA a447f091, v43.0.9: image() joins the two
# inputs with ':', defaults ghcr.io/renovatebot/renovate and '41'), so without
# inputs the bot image is a moving major tag under the pinned action SHA. The
# only input shape that names a digest is renovate-version '<version>@sha256:<64 hex>'
# with renovate-image absent or ghcr.io/renovatebot/renovate; a digest put in
# renovate-image would get ':<version>' appended after it. A use of the action
# fails by file:line unless its image is ghcr.io/renovatebot/renovate:<version>@sha256:<64 hex>,
# and fails when that <version> differs from the renovate version the validator's
# lockfile holds (test/renovate/package-lock.json, packages["node_modules/renovate"].version).
RENOVATE_USES='renovatebot/github-action@a447f09147d00e00ae2a82ad5ef51ca89352da80 # v43.0.9'
renovate_lock() { # version -> test/renovate/package-lock.json holding renovate at that version
  mkdir -p "$SB/test/renovate"
  printf '{"name":"v","lockfileVersion":3,"requires":true,"packages":{"":{"name":"v"},"node_modules/renovate":{"version":"%s"}}}\n' "$1" > "$SB/test/renovate/package-lock.json"
}
renovate_wf() { # with-lines (each '          key: value') -> the action step on line 7
  wf_head; printf '      - uses: %s\n        with:\n          token: x\n' "$RENOVATE_USES"
  [ -n "${1:-}" ] && printf '%s\n' "$1"
  return 0
}

# 153: the action with no image inputs is refused, naming file:line and the
#      digest to give at the lockfile's version
fresh; renovate_lock 41.173.1; renovate_wf | wf
run_case "renovate image: github-action without image inputs fails, naming file:line" 1 "$WF:7"
run_case "renovate image: github-action without image inputs fails, naming the input" 1 "renovatebot/github-action without a bot image digest (renovate-version 41.173.1@sha256:"

# 154: a tag-only version, the moving major and a placeholder digest are refused
for v in 41.173.1 41 "'41.173.1'" 41.173.1@sha256:PENDING; do
  fresh; renovate_lock 41.173.1; renovate_wf "          renovate-version: $v" | wf
  run_case "renovate image: renovate-version $v fails, naming file:line" 1 "$WF:7"
  run_case "renovate image: renovate-version $v fails, naming the missing digest" 1 "without a bot image digest"
done

# 155: the digest in renovate-image does not count: the action appends
#      ':<renovate-version>' (default '41') after it
fresh; renovate_lock 41.173.1
renovate_wf "          renovate-image: ghcr.io/renovatebot/renovate:41.173.1@$DIGEST" | wf
run_case "renovate image: a digest in renovate-image fails, naming file:line" 1 "$WF:7"

# 156: another image, digest-pinned, is not the Renovate bot image
fresh; renovate_lock 41.173.1
renovate_wf "          renovate-image: ghcr.io/x/renovate
          renovate-version: 41.173.1@$DIGEST" | wf
run_case "renovate image: a renovate-image other than ghcr.io/renovatebot/renovate fails" 1 "$WF:7"

# 157: a pinned image at another version than the validator's lockfile is
#      refused, naming both versions
fresh; renovate_lock 41.173.1; renovate_wf "          renovate-version: 41.170.0@$DIGEST" | wf
run_case "renovate image: a version other than the lockfile's fails, naming file:line" 1 "$WF:7"
run_case "renovate image: a version other than the lockfile's fails, naming both" 1 "bot image 41.170.0 differs from the validator lockfile renovate 41.173.1"

# 158: a pinned image with no validator lockfile to compare is refused,
#      naming the lockfile
fresh; renovate_wf "          renovate-version: 41.173.1@$DIGEST" | wf
run_case "renovate image: no validator lockfile fails, naming file:line" 1 "$WF:7"
run_case "renovate image: no validator lockfile fails, naming the lockfile" 1 "test/renovate/package-lock.json"

# 159: controls: the digest at the lockfile's version passes, with
#      renovate-image absent, given as the default, and quoted
fresh; renovate_lock 41.173.1; renovate_wf "          renovate-version: 41.173.1@$DIGEST" | wf
run_case "renovate image: renovate-version 41.173.1@sha256 at the lockfile's version passes" 0
fresh; renovate_lock 41.173.1
renovate_wf "          renovate-image: ghcr.io/renovatebot/renovate
          renovate-version: '41.173.1@$DIGEST'" | wf
run_case "renovate image: the default renovate-image named, version quoted, passes" 0

# 160: the real renovate.yml pins the index digest of
#      ghcr.io/renovatebot/renovate:45.57.0 measured on 2026-12-31, passes with
#      the real lockfile, and is refused with that digest taken out
RENOVATE_INDEX=sha256:bd340e80c21aa82141ee3d6c5514ab161cb373caa92e38dde32cf4268a26a392
fresh; mkdir -p "$SB/.github/workflows" "$SB/test/renovate"
cp "$HERE/../.github/workflows/renovate.yml" "$SB/.github/workflows/"
cp "$HERE/../test/renovate/package-lock.json" "$SB/test/renovate/"
if grep -qE "renovate-version: [\"']?45\.57\.0@$RENOVATE_INDEX[\"']?([[:space:]]|$)" "$SB/.github/workflows/renovate.yml"; then
  echo "ok   renovate image: the real renovate.yml pins 45.57.0@$RENOVATE_INDEX"
else
  echo "FAIL renovate image: the real renovate.yml does not pin renovate-version 45.57.0@$RENOVATE_INDEX"; FAILURES=$((FAILURES+1))
fi
grep -q '2026-12-31' "$SB/.github/workflows/renovate.yml" \
  || { echo "FAIL renovate image: the real renovate.yml gives no measuring date 2026-12-31"; FAILURES=$((FAILURES+1)); }
run_case "renovate image: the real renovate.yml with the real lockfile passes" 0
RENOVATE_LINE=$(grep -n 'renovatebot/github-action@' "$SB/.github/workflows/renovate.yml" | cut -d: -f1)
sed -i "s#@$RENOVATE_INDEX##" "$SB/.github/workflows/renovate.yml"
run_case "renovate image: the real renovate.yml without the digest fails, naming file:line" 1 ".github/workflows/renovate.yml:$RENOVATE_LINE"

# --- alpine-only base (review F28, ADR 0001) ---------------------------------
# docs/CONVENTIONS.md (Naming, Definitions) says definitions are alpine only
# for now (ADR 0001: the deb path is unverified on this tier), and no CI step
# checked it. A definition's base OS is where its packages come from: every
# repositories: entry (the top-level contents: or a build's), read from the
# parsed YAML, names an alpine release by the path segment /alpine/v<M>.<m>/;
# any other entry is refused by file:line as '<entry> is not an alpine
# repository (CONVENTIONS alpine-only, ADR 0001)' (an allowlist since review
# F28 point 5, cluster 3.15: a blocklist of distro words let any unnamed
# source through). os-release: id:, when given, is alpine in any case; a
# base: key does not name a distroless image, refused naming the base, the
# convention and ADR 0001. The frontend tag (dhi.io/build:2-alpine3.23) is the
# build tool's own OS, not the image's, and is not read; a definition naming
# no repositories and no os-release (most fixtures above) has no base to judge.

base_def() { # repositories-block [os-release-id] -> a signed-tag definition
  cat <<EOF
$SYNTAX
vars:
  VERSION: 1.0.0
contents:
  repositories:
$1
  keyring:
    - https://dhi.io/keyring/dhi-apk@docker-0F81AD7700D99184.rsa.pub
  builds:
    - name: app
      contents:
        files:
          - url: git+https://github.com/mm-weber/app.git#v1.0.0
            # authenticity: signed-tag
            checksum: 73f83dfd5f84221455606ad7c3813d4f0ec1330d
os-release:
  id: ${2:-alpine}
  version-id: "3.23"
EOF
}
ALPINE_REPOS="    - https://dhi.io/apk/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/community"
base_line() { # fixed string -> the line of its first match in the fixture
  grep -nF -- "$1" "$SB/image/app/image.yaml" | head -1 | cut -d: -f1
}

# 191: the dhi.io deb line (Req 1.12 shape) is a debian base, refused by
#      file:line in the example's words
fresh; base_def "    - https://dhi.io/deb/debian/main" > "$SB/image/app/image.yaml"
LN=$(base_line "dhi.io/deb/debian/main")
run_case "alpine only: a dhi.io deb repository fails, naming file:line and the entry" 1 "image/app/image.yaml:$LN: https://dhi.io/deb/debian/main is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)"

# 192: the public Debian, Ubuntu and Wolfi package repositories, each refused
#      by its line, naming the entry
for url in https://deb.debian.org/debian http://archive.ubuntu.com/ubuntu https://packages.wolfi.dev/os; do
  fresh; base_def "    - $url" > "$SB/image/app/image.yaml"
  LN=$(base_line "$url")
  run_case "alpine only: repository $url fails, naming file:line" 1 "image/app/image.yaml:$LN: $url is not an alpine repository"
  run_case "alpine only: repository $url fails, naming the convention and ADR 0001" 1 "(CONVENTIONS alpine-only, ADR 0001)"
done

# 193: one debian line among the alpine ones is refused by its own line
fresh; base_def "$ALPINE_REPOS
    - https://deb.debian.org/debian" > "$SB/image/app/image.yaml"
LN=$(base_line "deb.debian.org")
run_case "alpine only: a debian line after alpine lines fails, naming its line" 1 "image/app/image.yaml:$LN: https://deb.debian.org/debian is not an alpine repository"

# 194: a flow-style list and a build's own repositories: are read like the
#      top-level block list
fresh; base_def "$ALPINE_REPOS" | sed 's|^  repositories:$|  repositories: [https://dl-cdn.alpinelinux.org/alpine/v3.23/main, https://deb.debian.org/debian]|; /^    - https:\/\/\(dhi\.io\/apk\|dl-cdn\)/d' > "$SB/image/app/image.yaml"
grep -q '^  repositories: \[' "$SB/image/app/image.yaml" || { echo "FAIL case 194 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
LN=$(base_line "deb.debian.org")
run_case "alpine only: a debian line in a flow-style list fails, naming its line" 1 "image/app/image.yaml:$LN: https://deb.debian.org/debian is not an alpine repository"
fresh; base_def "$ALPINE_REPOS" | sed 's|^      contents:$|      contents:\n        repositories:\n          - http://archive.ubuntu.com/ubuntu|' > "$SB/image/app/image.yaml"
grep -q '^          - http://archive.ubuntu.com/ubuntu$' "$SB/image/app/image.yaml" || { echo "FAIL case 194 fixture: build sed did not apply"; FAILURES=$((FAILURES+1)); }
LN=$(base_line "archive.ubuntu.com")
run_case "alpine only: an ubuntu line under a build's contents: fails, naming its line" 1 "image/app/image.yaml:$LN: http://archive.ubuntu.com/ubuntu is not an alpine repository"

# 195: os-release: id: names the base the image says it is; anything but
#      alpine is refused by the id line, the alpine repositories notwithstanding
for os in debian ubuntu wolfi; do
  fresh; base_def "$ALPINE_REPOS" "$os" > "$SB/image/app/image.yaml"
  LN=$(base_line "  id: $os")
  run_case "alpine only: os-release id $os fails, naming file:line" 1 "image/app/image.yaml:$LN: base is $os, not alpine"
done

# 196: a base: naming a distroless image is refused by its line, digest-pinned
#      or not (the pin is a different rule)
fresh; { base_def "$ALPINE_REPOS"; printf 'base: gcr.io/distroless/static-debian12@%s\n' "$DIGEST"; } > "$SB/image/app/image.yaml"
LN=$(base_line "base: gcr.io/distroless")
run_case "alpine only: a distroless base: fails, naming file:line" 1 "image/app/image.yaml:$LN: base is distroless, not alpine"

# 197: controls: the alpine shape of the shipped definitions passes; so does a
#      neutral base: (case 1), a debian frontend tag (the build tool's OS, not
#      the image's) and a definition naming no repositories and no os-release
fresh; base_def "$ALPINE_REPOS" > "$SB/image/app/image.yaml"
run_case "alpine only: alpine repositories and os-release id alpine pass" 0
fresh; base_def "$ALPINE_REPOS" | sed "1s|.*|# syntax=dhi.io/build:2-debian13@${DIGEST}|" > "$SB/image/app/image.yaml"
run_case "alpine only: a debian frontend tag is not the image's base, passes" 0
fresh; { base_def "$ALPINE_REPOS"; printf 'base: ghcr.io/mm-weber/dhc/base@%s\n' "$DIGEST"; } > "$SB/image/app/image.yaml"
run_case "alpine only: a base: naming no other OS passes" 0
fresh; base_def "$ALPINE_REPOS" | sed '/^  repositories:$/,/community$/d; /^os-release:$/,$d' > "$SB/image/app/image.yaml"
grep -qE 'repositories|os-release' "$SB/image/app/image.yaml" && { echo "FAIL case 197 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "alpine only: a definition naming no repositories and no os-release passes" 0

# 198: every shipped definition passes, each on its own so a refusal names it
for d in "$HERE"/../image/*/; do
  n=$(basename "$d")
  fresh; rm -rf "$SB/image/app"; cp -r "$d" "$SB/image/$n"
  run_case "alpine only: the shipped definition $n passes" 0
done

# --- release tag shape (review F28, docs/CONVENTIONS.md Naming) ---------------
# CONVENTIONS.md Naming says an image is tagged <semver>-<os><osver>[-<variant>]:
# the upstream version without a 'v', the alpine release in the catalog's
# dotted form (alpine3.23), a -dev or -compat suffix for those variants and
# none for runtime, plus the major and major.minor aliases (0-alpine3.23,
# 0.1-alpine3.23). The lint read only the OCI form and the version (cases
# 18-21, 25). Every tag under a definition's top-level tags: is now one of
#   <version>-alpine<M>.<m>[<suffix>]
#   <major>-alpine<M>.<m>[<suffix>]
#   <major>.<minor>-alpine<M>.<m>[<suffix>]
# where <version> is vars: VERSION (a '+' build separator spelled '_', case
# 35), <M>.<m> is the alpine release the definition's repositories name
# (.../alpine/v3.23/... -> alpine3.23), and <suffix> follows the top-level
# variant: key (runtime or no key: none; dev: -dev; compat: -compat). Any
# other tag fails by file:line, naming the release tag shape and CONVENTIONS
# Naming. With no repositories named the release is not compared, but it is
# still the dotted alpine<M>.<m>; with no vars: VERSION the version is not
# compared (the case 37 skip).

tag_def() { # version variant alpine-release tag... -> a definition declaring those tags
  local v="$1" variant="$2" rel="$3" t; shift 3
  printf '%s\nimage: ghcr.io/mm-weber/dhc/app\nvariant: %s\ntags:\n' "$SYNTAX" "$variant"
  for t in "$@"; do printf '  - %s\n' "$t"; done
  cat <<EOF
vars:
  VERSION: $v
contents:
  repositories:
    - https://dhi.io/apk/alpine/v$rel/main
    - https://dl-cdn.alpinelinux.org/alpine/v$rel/main
    - https://dl-cdn.alpinelinux.org/alpine/v$rel/community
  keyring:
    - https://dhi.io/keyring/dhi-apk@docker-0F81AD7700D99184.rsa.pub
  builds:
    - name: app
      contents:
        files:
          - url: git+https://github.com/mm-weber/app.git#v$v
            # authenticity: signed-tag
            checksum: 73f83dfd5f84221455606ad7c3813d4f0ec1330d
os-release:
  id: alpine
  version-id: "$rel"
EOF
}
tag_line() { # tag -> the line of the tags: entry declaring it
  grep -nxF -- "  - $1" "$SB/image/app/image.yaml" | head -1 | cut -d: -f1
}
# shape_refused name tag: the lint fails, and one output line names the
# tag's file:line, the release tag shape, the tag itself and CONVENTIONS Naming
shape_refused() {
  local name="$1" t="$2" LN out
  LN=$(tag_line "$t")
  [ -n "$LN" ] || { echo "FAIL $name fixture: tag $t not declared"; FAILURES=$((FAILURES+1)); return; }
  run_case "$name, naming file:line and the release tag shape" 1 "image/app/image.yaml:$LN: release tag shape"
  out=$("$LINT" "$SB" 2>&1)
  if grep -F "image/app/image.yaml:$LN: release tag shape" <<<"$out" | grep -F -- "$t" | grep -qF "CONVENTIONS Naming"; then
    echo "ok   $name, naming the tag and CONVENTIONS Naming"
  else
    echo "FAIL $name: no line names file:line, the release tag shape, '$t' and CONVENTIONS Naming"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  fi
}

# 199: controls: the full shape with both aliases passes for each variant,
#      and the alpine release is read from the repositories, not fixed at 3.23
fresh; tag_def 0.1.0 runtime 3.23 0-alpine3.23 0.1-alpine3.23 0.1.0-alpine3.23 > "$SB/image/app/image.yaml"
run_case "release tag shape: runtime tags with both aliases pass" 0
fresh; tag_def 0.1.0 compat 3.23 0-alpine3.23-compat 0.1-alpine3.23-compat 0.1.0-alpine3.23-compat > "$SB/image/app/image.yaml"
run_case "release tag shape: compat tags with the -compat suffix pass" 0
fresh; tag_def 0.1.0 dev 3.23 0-alpine3.23-dev 0.1-alpine3.23-dev 0.1.0-alpine3.23-dev > "$SB/image/app/image.yaml"
run_case "release tag shape: dev tags with the -dev suffix pass" 0
fresh; tag_def 0.1.0 runtime 3.22 0-alpine3.22 0.1-alpine3.22 0.1.0-alpine3.22 > "$SB/image/app/image.yaml"
run_case "release tag shape: tags on the release the repositories name (v3.22) pass" 0
fresh; tag_def 13.0.1+security-01 runtime 3.23 13-alpine3.23 13.0-alpine3.23 13.0.1_security-01-alpine3.23 > "$SB/image/app/image.yaml"
run_case "release tag shape: '+' build metadata spelled '_' passes" 0

# 200: the owner's examples, each refused by its own line
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 v0.1.0-alpine3.23 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a 'v' prefix fails" v0.1.0-alpine3.23
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0-alpine323 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: an undotted alpine release fails" 0.1.0-alpine323
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0-alpine3.22 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: alpine3.22 on v3.23 repositories fails" 0.1.0-alpine3.22
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0-alpine3.23-debug > "$SB/image/app/image.yaml"
shape_refused "release tag shape: an unknown variant suffix fails" 0.1.0-alpine3.23-debug
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.2-alpine3.23 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a major.minor alias of another version fails" 0.2-alpine3.23

# 201: the aliases and the full tag are exact: a wrong major alias, a bare
#      version (case 46) and a tag missing the alpine segment are refused
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 1-alpine3.23 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a major alias of another version fails" 1-alpine3.23
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a bare version fails" 0.1.0
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0-compat > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a tag without the alpine release fails" 0.1.0-compat

# 202: the suffix follows the variant: key
fresh; tag_def 0.1.0 runtime 3.23 0.1.0-alpine3.23 0.1.0-alpine3.23-compat > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a -compat suffix on a runtime definition fails" 0.1.0-alpine3.23-compat
fresh; tag_def 0.1.0 compat 3.23 0.1.0-alpine3.23-compat 0.1-alpine3.23 > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a compat definition's tag without -compat fails" 0.1-alpine3.23
fresh; tag_def 0.1.0 dev 3.23 0.1.0-alpine3.23-dev 0.1.0-alpine3.23-compat > "$SB/image/app/image.yaml"
shape_refused "release tag shape: a -compat suffix on a dev definition fails" 0.1.0-alpine3.23-compat

# 203: a definition naming no repositories still needs the dotted release
fresh
coherent_defn 13.1.2 > "$SB/image/app/image.yaml"
sed -i 's#^  - 13.1.2-alpine3.23#  - 13.1.2-alpine323#' "$SB/image/app/image.yaml"
grep -q '^  - 13.1.2-alpine323$' "$SB/image/app/image.yaml" || { echo "FAIL case 203 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
shape_refused "release tag shape: an undotted release with no repositories named fails" 13.1.2-alpine323

# 204: every shipped definition passes the shape, side by side as in the repo
fresh; rm -rf "$SB/image/app"; cp -r "$HERE"/../image/. "$SB/image/"
run_case "release tag shape: the shipped definitions pass" 0

# --- three release tags in order (docs/CONVENTIONS.md Naming) ----------------
# A definition's tags: holds three entries, major, major.minor, full, in that
# order (requirements.md, Terms: the full release tag is the third), and
# build.yml reads the last one as the full release tag.

# tags_refused name pattern...: the lint fails, and one annotation on the
# definition matches every pattern given
tags_refused() {
  local name="$1" out hit p before=$FAILURES; shift
  run_case "$name, naming the file" 1 "::error file=image/app/image.yaml"
  [ "$FAILURES" -eq "$before" ] || return
  out=$("$LINT" "$SB" 2>&1)
  hit=$(grep -E '^::error file=image/app/image\.yaml(,line=[0-9]+)?::' <<<"$out")
  for p in "$@"; do hit=$(grep -E -- "$p" <<<"$hit"); done
  if [ -n "$hit" ]; then
    echo "ok   $name, saying what is expected"
  else
    echo "FAIL $name: no annotation on the definition matches: $*"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  fi
}
found() { # number -> a pattern for that number on its own, not part of 0.1.1 or 2.3
  printf '(^|[^0-9.])%s($|[^0-9.]|\\.($|[^0-9]))' "$1"
}

# 243: not exactly three tags is refused by file, with the number found
fresh; tag_def 0.1.1 runtime 3.23 0-alpine3.23 0.1.1-alpine3.23 > "$SB/image/app/image.yaml"
tags_refused "release tags: two tags, the major.minor alias missing, fail" "tags" "$(found 2)"
fresh; tag_def 0.1.1 runtime 3.23 0-alpine3.23 0.1-alpine3.23 0.1.1-alpine3.23 0.1.1-alpine3.23 > "$SB/image/app/image.yaml"
tags_refused "release tags: four tags fail" "tags" "$(found 4)"

# 244: the three right tags in another order are refused by file, naming the
#      order: reversed, the last line is the major alias, not the full release
#      tag; with only the aliases swapped the last line is still the full one
fresh; tag_def 0.1.1 runtime 3.23 0.1.1-alpine3.23 0.1-alpine3.23 0-alpine3.23 > "$SB/image/app/image.yaml"
tags_refused "release tags: hardened-app's three reversed fail" 'major.*major\.minor.*full'
fresh; tag_def 0.1.1 runtime 3.23 0.1-alpine3.23 0-alpine3.23 0.1.1-alpine3.23 > "$SB/image/app/image.yaml"
tags_refused "release tags: the two aliases swapped fail" 'major.*major\.minor.*full'

# 245: controls: three tags in order pass, with and without a variant suffix
fresh; tag_def 0.1.1 runtime 3.23 0-alpine3.23 0.1-alpine3.23 0.1.1-alpine3.23 > "$SB/image/app/image.yaml"
run_case "release tags: major, major.minor, full in order pass" 0
fresh; tag_def 9.2.2 compat 3.23 9-alpine3.23-compat 9.2-alpine3.23-compat 9.2.2-alpine3.23-compat > "$SB/image/app/image.yaml"
run_case "release tags: the same order with a -compat suffix passes" 0

# 248: a tags: left empty, or holding one string and no list, is not three tags
fresh; tag_def 1.0.0 runtime 3.23 > "$SB/image/app/image.yaml"
tags_refused "release tags: an empty tags: fails" "tags" "$(found 0)"
fresh; tag_def 1.0.0 runtime 3.23 | sed 's/^tags:$/tags: 1.0.0-alpine3.23/' > "$SB/image/app/image.yaml"
grep -q '^tags: 1.0.0-alpine3.23$' "$SB/image/app/image.yaml" || { echo "FAIL case 248 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
tags_refused "release tags: tags: holding one string and no list fails" "tags" "$(found 0)"

# --- ldflags version stamp and dotted annotation keys (review F28) ------------
# docs/CONVENTIONS.md, Upstream tracking: a bump PR leaves the definition
# coherent, the postUpgradeTask regenerating every version-derived field from
# the one value Renovate changed, and "The ldflags version stamp and dotted
# annotation keys stay with the reviewer": the two version-bearing fields the
# line reader above cannot see. A '- -X pkg.Var=value' item has no key for it,
# and a key with dots (org.opencontainers.image.version) is not a key to it.
# Owner's disposition 2026-11-28: CI checks them. So, read from the parsed
# YAML:
#   - in every ldflags: value of a build step (block list, flow list or one
#     string), each '-X <import path>.<var>=<value>' whose var is the version
#     stamp (AppVersion, version: the forms refresh-definition.sh writes)
#     states vars: VERSION, with or without a leading 'v' (cert-manager stamps
#     AppVersion=v1.21.3, hardened-app main.version=0.1.1); the commit stamp
#     (AppGitCommit) is not a version and is not read here;
#   - a top-level annotations: key whose last dotted part is 'version'
#     (org.opencontainers.image.version) states vars: VERSION.
# A stale value fails by file:line, naming the field, the value it states,
# the declared VERSION and CONVENTIONS Upstream tracking. Today four
# definitions build Go (cert-manager-cainjector, -controller, -webhook:
# AppVersion=v1.21.3 and AppGitCommit; hardened-app: main.version=0.1.1);
# none carries a version annotation (description, source, licenses only).

go_def() { # version stamp... -> a signed-tag Go definition whose build passes these -X stamps
  local v="$1" s; shift
  cat <<EOF
$SYNTAX
image: ghcr.io/mm-weber/dhc/app
tags:
  - ${v%%.*}-alpine3.23
  - $(printf '%s' "$v" | cut -d. -f1,2)-alpine3.23
  - ${v}-alpine3.23
vars:
  VERSION: $v
contents:
  repositories:
$ALPINE_REPOS
  keyring:
    - https://dhi.io/keyring/dhi-apk@docker-0F81AD7700D99184.rsa.pub
  builds:
    - name: app
      contents:
        files:
          - url: git+https://github.com/mm-weber/app.git#v$v
            # authenticity: signed-tag
            checksum: 73f83dfd5f84221455606ad7c3813d4f0ec1330d
      pipeline:
        - name: build
          uses: go/build@v1
          with:
            ldflags:
              - -w
              - -s
EOF
  for s in "$@"; do printf '              - %s\n' "$s"; done
  printf '            output: ${target.dir}/usr/local/bin/app\n            packages: .\n'
  printf 'annotations:\n  org.opencontainers.image.source: https://github.com/mm-weber/dhc-pipeline\n'
}
CM_COMMIT="-X github.com/cert-manager/cert-manager/pkg/util.AppGitCommit=925c22283de556172d48d96a165dc2fa27f7a6ff"
# version_refused name needle field words...: the lint fails, and one output
# line names the needle's file:line and the field, and holds every word given
version_refused() {
  local name="$1" needle="$2" field="$3" LN out hit w; shift 3
  LN=$(base_line "$needle")
  [ -n "$LN" ] || { echo "FAIL $name fixture: '$needle' not in the definition"; FAILURES=$((FAILURES+1)); return; }
  run_case "$name, naming file:line and the $field" 1 "image/app/image.yaml:$LN: $field"
  out=$("$LINT" "$SB" 2>&1)
  hit=$(grep -F "image/app/image.yaml:$LN: $field" <<<"$out")
  for w in "$@" "(CONVENTIONS Upstream tracking)"; do
    if ! grep -qF -- "$w" <<<"$hit"; then
      echo "FAIL $name: no line names file:line, the $field and '$w'"; echo "$out" | sed 's/^/    /'
      FAILURES=$((FAILURES+1)); return
    fi
  done
  echo "ok   $name, naming the stated value, the declared VERSION and the convention"
}

# 205: controls: the shipped shapes pass. cert-manager's two stamps (version
#      with its 'v', the commit not read as a version), hardened-app's
#      main.version without one, the drill's flow list, and a version
#      annotation that states VERSION
fresh; go_def 1.21.3 "-X github.com/cert-manager/cert-manager/pkg/util.AppVersion=v1.21.3" "$CM_COMMIT" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: cert-manager's AppVersion=v1.21.3 and AppGitCommit at VERSION 1.21.3 pass" 0
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: hardened-app's main.version=0.1.1 at VERSION 0.1.1 passes" 0
fresh; go_def 0.1.0 | sed '/^            ldflags:$/,/^              - -s$/c\            ldflags: [-w, -X main.version=0.1.0]' > "$SB/image/app/image.yaml"
grep -q '^            ldflags: \[-w, -X main.version=0.1.0\]$' "$SB/image/app/image.yaml" || { echo "FAIL case 205 fixture: flow sed did not apply"; FAILURES=$((FAILURES+1)); }
run_case "ldflags stamp: the drill's flow list [-w, -X main.version=0.1.0] at VERSION 0.1.0 passes" 0
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
printf '  org.opencontainers.image.version: 0.1.1\n' >> "$SB/image/app/image.yaml"
run_case "dotted annotation: org.opencontainers.image.version stating VERSION passes" 0

# 206: a stale stamp, the half-edited bump the convention names, refused by
#      its own line
fresh; go_def 0.1.1 "-X main.version=0.1.0" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: main.version=0.1.0 at VERSION 0.1.1 fails" "-X main.version=0.1.0" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"
fresh; go_def 1.21.3 "-X github.com/cert-manager/cert-manager/pkg/util.AppVersion=v1.21.2" "$CM_COMMIT" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: cert-manager's AppVersion=v1.21.2 at VERSION 1.21.3 fails" "AppVersion=v1.21.2" "ldflags version stamp" "AppVersion=v1.21.2" "VERSION 1.21.3"

# 207: the stamp is read wherever ldflags: is spelled: a flow list and a
#      single string, each refused by the ldflags: line
fresh; go_def 0.1.1 | sed '/^            ldflags:$/,/^              - -s$/c\            ldflags: [-w, -X main.version=0.1.0]' > "$SB/image/app/image.yaml"
grep -q '^            ldflags: \[-w, -X main.version=0.1.0\]$' "$SB/image/app/image.yaml" || { echo "FAIL case 207 fixture: flow sed did not apply"; FAILURES=$((FAILURES+1)); }
version_refused "ldflags stamp: a stale stamp in a flow list fails" "ldflags: [" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"
fresh; go_def 0.1.1 | sed '/^            ldflags:$/,/^              - -s$/c\            ldflags: -w -s -X main.version=0.1.0' > "$SB/image/app/image.yaml"
grep -q '^            ldflags: -w -s -X main.version=0.1.0$' "$SB/image/app/image.yaml" || { echo "FAIL case 207 fixture: string sed did not apply"; FAILURES=$((FAILURES+1)); }
version_refused "ldflags stamp: a stale stamp in a single string fails" "ldflags: -w" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"

# 208: a dotted version annotation that drifted is refused by its line
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
printf '  org.opencontainers.image.version: 0.1.0\n' >> "$SB/image/app/image.yaml"
version_refused "dotted annotation: org.opencontainers.image.version 0.1.0 at VERSION 0.1.1 fails" "org.opencontainers.image.version" "annotation org.opencontainers.image.version" "0.1.0" "VERSION 0.1.1"

# 209: every shipped definition passes, side by side as in the repo
fresh; rm -rf "$SB/image/app"; cp -r "$HERE"/../image/. "$SB/image/"
run_case "ldflags stamp and dotted annotation keys: the shipped definitions pass" 0

# --- chart directories hold only their allowed files (review F28) -------------
# docs/CONVENTIONS.md, Chart override style: "Upstream chart templates are
# never edited, forked, or patched (Req 4.1)" and "All deltas live in
# chart/<name>/config/values-hardened.yaml"; the pin is chart/<name>/chart.yaml
# and every deviation is told in chart/<name>/README.md (the manual's layout
# table: "chart.yaml pin manifest + config/values-hardened.yaml overlay +
# README"). The upstream chart is pulled and checked against upstream.sha256
# at render time (cluster 3.11), never vendored. Owner's disposition
# 2026-11-28: CI checks that chart directories are limited to their allowed
# files. So an adapted chart directory (its chart.yaml carries an upstream:
# pin) holds exactly chart.yaml, README.md and config/values-hardened.yaml;
# any other file in it, a template, a second values file, a Helm Chart.yaml,
# a text file, fails by path, naming the allowed set and the convention. The
# owned chart (chart/hardened-app: a Helm Chart.yaml and no upstream: pin) is
# the catalogue's own and keeps its templates. Files directly under chart/
# (chart.schema.yaml, .gitkeep) belong to no chart directory.

CHART_ALLOWED="chart directories hold only chart.yaml, README.md and config/values-hardened.yaml; upstream templates are never edited (CONVENTIONS Chart override style)"
real_charts() { # the shipped chart/ tree, side by side as in the repo
  rm -rf "$SB/chart"; mkdir -p "$SB/chart"; cp -r "$HERE"/../chart/. "$SB/chart/"
}
adapted_chart() { # chart/app as an adapted chart: its upstream: pin and the allowed files alone
  printf 'upstream:\n  name: app\n  repository: https://charts.example.com\n  version: 1.0.0\n  sha256: %s\ndeploys:\n  - app\n' "${DIGEST#sha256:}" > "$SB/chart/app/chart.yaml"
  printf '# app\n' > "$SB/chart/app/README.md"
  printf 'image: ghcr.io/mm-weber/dhc/app@%s\n' "$DIGEST" > "$SB/chart/app/config/values-hardened.yaml"
}
# chart_refused name path: the lint fails, and one output line names the
# path, the allowed set and the convention, as a GitHub annotation on the file
chart_refused() {
  local name="$1" path="$2" out
  run_case "$name, naming the path, the allowed files and the convention" 1 "$path: $CHART_ALLOWED"
  out=$("$LINT" "$SB" 2>&1)
  if ! grep -F "::error file=$path::" <<<"$out" | grep -qF "$path: $CHART_ALLOWED"; then
    echo "FAIL $name: no '::error file=$path::' annotation carries the message"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1)); return
  fi
  echo "ok   $name, as an annotation on $path"
}

# 210: controls: every shipped chart directory passes, adapted (here
#      cert-manager, grafana, valkey) or owned (hardened-app with its
#      templates, values.yaml and .helmignore), and so does the adapted chart
#      the cases below plant their faults in
fresh; real_charts
run_case "chart directories: the shipped chart/ tree passes" 0
fresh; adapted_chart
run_case "chart directories: an adapted chart with only its allowed files passes" 0

# 211: the owner's example, a template added by hand to an adapted chart
fresh; adapted_chart
mkdir -p "$SB/chart/app/templates"
printf 'apiVersion: apps/v1\nkind: StatefulSet\nmetadata:\n  name: dhc-app\n' > "$SB/chart/app/templates/statefulset.yaml"
chart_refused "chart directories: chart/app/templates/statefulset.yaml fails" "chart/app/templates/statefulset.yaml"

# 212: a delta outside values-hardened.yaml, a second values file, fails
fresh; adapted_chart
printf 'replicaCount: 2\n' > "$SB/chart/app/config/values-extra.yaml"
chart_refused "chart directories: chart/app/config/values-extra.yaml fails" "chart/app/config/values-extra.yaml"
fresh; adapted_chart
printf 'replicaCount: 2\n' > "$SB/chart/app/values.yaml"
chart_refused "chart directories: chart/app/values.yaml fails" "chart/app/values.yaml"

# 213: a Helm Chart.yaml in an adapted chart (a fork that looks owned) fails,
#      and a file that is not YAML is read too
fresh; adapted_chart
printf 'apiVersion: v2\nname: app\nversion: 1.0.0\n' > "$SB/chart/app/Chart.yaml"
chart_refused "chart directories: chart/app/Chart.yaml beside an upstream: pin fails" "chart/app/Chart.yaml"
fresh; adapted_chart
printf 'patched by hand\n' > "$SB/chart/app/NOTES.txt"
chart_refused "chart directories: chart/app/NOTES.txt fails" "chart/app/NOTES.txt"

# --- alpine-only as an allowlist, the release one, the variant and the tag
#     VERSION (review F28 point 5 and the tag minors, cluster 3.15) ----------
# Measured: the alpine-only rule was a blocklist of distro words, so a deb
# suite (bookworm, trixie, noble), a bare IP pool and the Chainguard and Wolfi
# hosts under another name all passed, while an alpine mirror whose host holds
# the word ubuntu was refused; the os-release id was compared case-sensitively.
# Now: every repositories: entry (top-level contents: and each build's; block,
# flow or string form) holds the path segment /alpine/v<M>.<m>/, any other
# fails by its line as '<entry> is not an alpine repository (CONVENTIONS
# alpine-only, ADR 0001)'; all entries of one definition name the same alpine
# release, else it fails naming both ('v3.22 and v3.23 mixed'); the os-release
# id is compared case-insensitively; an unknown variant: value fails by its
# own line, with or without tags (survivor M10); and with no vars: VERSION
# every tag is refused by the release tag shape as 'no VERSION to compare'.

# line_refused name needle words...: the lint fails, and one output line names
# the needle's file:line and holds every word given
line_refused() {
  local name="$1" needle="$2" LN out hit w; shift 2
  LN=$(base_line "$needle")
  [ -n "$LN" ] || { echo "FAIL $name fixture: '$needle' not in the definition"; FAILURES=$((FAILURES+1)); return; }
  run_case "$name, naming file:line" 1 "image/app/image.yaml:$LN: "
  out=$("$LINT" "$SB" 2>&1)
  hit=$(grep -F "image/app/image.yaml:$LN: " <<<"$out")
  for w in "$@"; do
    if ! grep -qF -- "$w" <<<"$hit"; then
      echo "FAIL $name: no line names file:line and '$w'"; echo "$out" | sed 's/^/    /'
      FAILURES=$((FAILURES+1)); return
    fi
  done
  echo "ok   $name, naming what is wrong"
}

# 214: the measured passes, each refused by its own line as no alpine
#      repository: deb suites without a distro word, a bare IP pool, the
#      Chainguard hosts, and an alpine path without a release (edge)
for url in https://dhi.io/deb/bookworm/main https://mirror.example/trixie/main https://mirror.example/noble/main http://10.0.0.5/pool/main https://apk.cgr.dev/chainguard https://packages.cgr.dev/os https://dl-cdn.alpinelinux.org/alpine/edge/main; do
  fresh; base_def "$ALPINE_REPOS
    - $url" > "$SB/image/app/image.yaml"
  line_refused "alpine only: repository $url fails" "$url" "$url is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)"
done

# 215: the allowlist reads every form: a flow list, a single string and a
#      build's own contents: repositories
fresh; base_def "$ALPINE_REPOS" | sed 's|^  repositories:$|  repositories: [https://dl-cdn.alpinelinux.org/alpine/v3.23/main, https://apk.cgr.dev/chainguard]|; /^    - https:\/\/\(dhi\.io\/apk\|dl-cdn\)/d' > "$SB/image/app/image.yaml"
grep -q '^  repositories: \[' "$SB/image/app/image.yaml" || { echo "FAIL case 215 fixture: flow sed did not apply"; FAILURES=$((FAILURES+1)); }
line_refused "alpine only: a Chainguard line in a flow-style list fails" "repositories: [" "https://apk.cgr.dev/chainguard is not an alpine repository"
fresh; base_def "$ALPINE_REPOS" | sed '/^  repositories:$/,/community$/c\  repositories: http://10.0.0.5/pool/main' > "$SB/image/app/image.yaml"
grep -q '^  repositories: http://10.0.0.5/pool/main$' "$SB/image/app/image.yaml" || { echo "FAIL case 215 fixture: string sed did not apply"; FAILURES=$((FAILURES+1)); }
line_refused "alpine only: a single-string repositories: value fails" "repositories: http://10.0.0.5" "http://10.0.0.5/pool/main is not an alpine repository"
fresh; base_def "$ALPINE_REPOS" | sed 's|^      contents:$|      contents:\n        repositories:\n          - https://dhi.io/deb/bookworm/main|' > "$SB/image/app/image.yaml"
grep -q '^          - https://dhi.io/deb/bookworm/main$' "$SB/image/app/image.yaml" || { echo "FAIL case 215 fixture: build sed did not apply"; FAILURES=$((FAILURES+1)); }
line_refused "alpine only: a bookworm line under a build's contents: fails" "dhi.io/deb/bookworm" "https://dhi.io/deb/bookworm/main is not an alpine repository"

# 216: control: an alpine mirror whose host holds a distro word passes, the
#      release path segment is what counts
fresh; base_def "$ALPINE_REPOS
    - https://mirror.ubuntu-tools.example/alpine/v3.23/community" > "$SB/image/app/image.yaml"
run_case "alpine only: https://mirror.ubuntu-tools.example/alpine/v3.23/community passes" 0

# 217: one definition, one alpine release: v3.22 beside v3.23 fails naming
#      both, at the top level and between the top level and a build
alpine_mixed() { # name: the lint fails, and one line names the file and both releases
  local name="$1" out
  run_case "$name" 1 "v3.22 and v3.23 mixed"
  out=$("$LINT" "$SB" 2>&1)
  if grep -F "image/app/image.yaml" <<<"$out" | grep -qF "v3.22 and v3.23 mixed"; then
    echo "ok   $name, naming the definition"
  else
    echo "FAIL $name: no line names image/app/image.yaml and 'v3.22 and v3.23 mixed'"; echo "$out" | sed 's/^/    /'
    FAILURES=$((FAILURES+1))
  fi
}
fresh; base_def "$ALPINE_REPOS
    - https://dl-cdn.alpinelinux.org/alpine/v3.22/community" > "$SB/image/app/image.yaml"
alpine_mixed "alpine only: v3.22 and v3.23 repositories in one list fail"
fresh; base_def "$ALPINE_REPOS" | sed 's|^      contents:$|      contents:\n        repositories:\n          - https://dl-cdn.alpinelinux.org/alpine/v3.22/main|' > "$SB/image/app/image.yaml"
grep -q '^          - https://dl-cdn.alpinelinux.org/alpine/v3.22/main$' "$SB/image/app/image.yaml" || { echo "FAIL case 217 fixture: build sed did not apply"; FAILURES=$((FAILURES+1)); }
alpine_mixed "alpine only: a build's v3.22 repository beside top-level v3.23 fails"

# 218: os-release id is compared case-insensitively: Alpine passes, Debian
#      fails by its line
fresh; base_def "$ALPINE_REPOS" Alpine > "$SB/image/app/image.yaml"
run_case "alpine only: os-release id Alpine passes" 0
fresh; base_def "$ALPINE_REPOS" Debian > "$SB/image/app/image.yaml"
line_refused "alpine only: os-release id Debian fails" "  id: Debian" "not alpine (CONVENTIONS alpine-only, ADR 0001)"

# 219: an unknown variant: value fails by its own line, not silently: with no
#      tags (passed before) and with tags (refused only by the tag lines)
fresh; tag_def 0.1.0 debug 3.23 | sed '/^tags:$/d' > "$SB/image/app/image.yaml"
grep -q '^tags:' "$SB/image/app/image.yaml" && { echo "FAIL case 219 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
line_refused "variant: an unknown value 'debug' with no tags fails" "variant: debug" "variant" "'debug'"
fresh; tag_def 0.1.0 debug 3.23 0.1.0-alpine3.23-debug > "$SB/image/app/image.yaml"
line_refused "variant: an unknown value 'debug' with tags fails" "variant: debug" "variant" "'debug'"

# 220: a definition with no vars: VERSION has every tag refused by the release
#      tag shape as 'no VERSION to compare', the measured 9-dev-alpine3.23 on a
#      runtime definition and a well-shaped tag alike
fresh; tag_def 9.1.3 runtime 3.23 9-dev-alpine3.23 9.1.3-alpine3.23 | sed '/^vars:$/d; /^  VERSION: /d' > "$SB/image/app/image.yaml"
grep -q 'VERSION' "$SB/image/app/image.yaml" && { echo "FAIL case 220 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
for t in 9-dev-alpine3.23 9.1.3-alpine3.23; do
  line_refused "release tag shape: '$t' with no VERSION fails" "  - $t" "release tag shape" "'$t'" "no VERSION to compare" "CONVENTIONS Naming"
done

# 221: the shipped definitions pass every rule above, side by side
fresh; rm -rf "$SB/image/app"; cp -r "$HERE"/../image/. "$SB/image/"
run_case "alpine only, variant and tag VERSION: the shipped definitions pass" 0

# --- ldflags stamp read as Go reads it, chart directories by their manifest
#     (review F28 point 6 and the chart minors, cluster 3.15) ------------------
# Measured: the stamp reader matched '-X\s*(\S+?)=(\S*)' item by item and took
# any var ending in 'version' (case-insensitive). So quotes stayed in the value
# (-X main.version='0.1.1' and -X 'main.version=0.1.1' were refused at VERSION
# 0.1.1, the value read as 0.1.1'), a '-X' and its argument written as two list
# items were never read, and -X main.goVersion=1.22 (the Go release, not the
# app's) was refused; '-Xmain.version=' (no blank, which Go accepts) and a
# non-OCI dotted annotation (io.dhc.version) were read but untested (survivors
# M22, M14). The chart read took a directory as adapted when its chart.yaml
# held the key upstream:, so deleting the key made an adapted chart owned
# (render-chart.sh decides by which manifest exists, Chart.yaml or chart.yaml),
# an empty upstream: passed untested (M16), os.walk did not report a
# symlinked directory (templates -> elsewhere) and a symlinked file under an
# allowed name passed, and a dotfile was refused but untested (M18).
# Now: quotes around the target or value are stripped before comparing; list
# items are joined with spaces, so a split '-X' is read; the stamp is the app
# version when the var's last name part is exactly 'version', 'Version' or
# 'AppVersion' (goVersion, GoVersion are not); every annotation key whose last
# dotted part is 'version' is compared. A chart directory with a lowercase
# chart.yaml and no Helm Chart.yaml is adapted: its upstream: missing or empty
# fails as 'adapted chart without an upstream pin', and every symlink in it,
# file or directory, fails by path.

# 222: controls: quoted stamps that state VERSION pass, and a Go release stamp
#      (goVersion, GoVersion) is not the app version
fresh; go_def 0.1.1 "-X main.version='0.1.1'" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: -X main.version='0.1.1' at VERSION 0.1.1 passes" 0
fresh; go_def 0.1.1 "-X 'main.version=0.1.1'" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: -X 'main.version=0.1.1' at VERSION 0.1.1 passes" 0
fresh; go_def 0.1.1 "-X main.version=0.1.1" "-X main.goVersion=1.22" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: -X main.goVersion=1.22 at VERSION 0.1.1 is not the app version, passes" 0
fresh; go_def 0.1.1 "-X main.version=0.1.1" "-X main.GoVersion=1.22" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: -X main.GoVersion=1.22 at VERSION 0.1.1 is not the app version, passes" 0

# 223: stale quoted stamps are refused, the value compared without its quotes
fresh; go_def 0.1.1 "-X main.version='0.1.0'" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: -X main.version='0.1.0' at VERSION 0.1.1 fails" "main.version='0.1.0'" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"
fresh; go_def 0.1.1 "-X 'main.version=0.1.0'" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: -X 'main.version=0.1.0' at VERSION 0.1.1 fails" "'main.version=0.1.0'" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"

# 224: a '-X' and its argument as two list items are read as one stamp,
#      refused by the line of the '-X' item; a correct split stamp passes
fresh; go_def 0.1.1 "-X" "main.version=0.1.0" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: '- -X' and '- main.version=0.1.0' at VERSION 0.1.1 fail" "- -X" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"
fresh; go_def 0.1.1 "-X" "main.version=0.1.1" > "$SB/image/app/image.yaml"
run_case "ldflags stamp: '- -X' and '- main.version=0.1.1' at VERSION 0.1.1 pass" 0

# 225: survivor M22: '-Xmain.version=' (no blank after -X) is read
fresh; go_def 0.1.1 "-Xmain.version=0.1.0" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: -Xmain.version=0.1.0 at VERSION 0.1.1 fails" "-Xmain.version=0.1.0" "ldflags version stamp" "main.version=0.1.0" "VERSION 0.1.1"

# 226: the stamp var is case-sensitive: Version and AppVersion are read
fresh; go_def 0.1.1 "-X main.Version=0.1.0" > "$SB/image/app/image.yaml"
version_refused "ldflags stamp: -X main.Version=0.1.0 at VERSION 0.1.1 fails" "main.Version=0.1.0" "ldflags version stamp" "main.Version=0.1.0" "VERSION 0.1.1"

# 227: survivor M14: any annotation key whose last dotted part is 'version',
#      a non-OCI one (io.dhc.version) and a bare 'version', is compared
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
printf '  io.dhc.version: 0.1.0\n' >> "$SB/image/app/image.yaml"
version_refused "dotted annotation: io.dhc.version 0.1.0 at VERSION 0.1.1 fails" "io.dhc.version" "annotation io.dhc.version" "0.1.0" "VERSION 0.1.1"
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
printf '  version: 0.1.0\n' >> "$SB/image/app/image.yaml"
version_refused "annotation: a bare version key 0.1.0 at VERSION 0.1.1 fails" "  version: 0.1.0" "annotation version" "0.1.0" "VERSION 0.1.1"
fresh; go_def 0.1.1 "-X main.version=0.1.1" > "$SB/image/app/image.yaml"
printf '  io.dhc.version: 0.1.1\n' >> "$SB/image/app/image.yaml"
run_case "dotted annotation: io.dhc.version stating VERSION passes" 0

# chart_path_refused name path words...: the lint fails, and one
# '::error file=<path>::' annotation holds every word given
chart_path_refused() {
  local name="$1" path="$2" out hit w before=$FAILURES; shift 2
  run_case "$name, naming the path" 1 "::error file=$path::"
  [ "$FAILURES" -eq "$before" ] || return
  out=$("$LINT" "$SB" 2>&1)
  hit=$(grep -F "::error file=$path::" <<<"$out")
  for w in "$@"; do
    if ! grep -qF -- "$w" <<<"$hit"; then
      echo "FAIL $name: no '::error file=$path::' annotation holds '$w'"; echo "$out" | sed 's/^/    /'
      FAILURES=$((FAILURES+1)); return
    fi
  done
  echo "ok   $name, as an annotation on $path"
}
NO_PIN="adapted chart without an upstream pin (CONVENTIONS Chart override style)"

# 228: an adapted chart's upstream: missing or empty fails by its chart.yaml
#      (survivor M16); deleting the key no longer makes the chart owned
fresh; adapted_chart
sed -i '/^upstream:$/,/^  sha256: /d' "$SB/chart/app/chart.yaml"
grep -q '^upstream:' "$SB/chart/app/chart.yaml" && { echo "FAIL case 228 fixture: sed did not apply"; FAILURES=$((FAILURES+1)); }
chart_path_refused "chart directories: chart/app/chart.yaml with upstream: deleted fails" "chart/app/chart.yaml" "chart/app/chart.yaml: $NO_PIN"
fresh; adapted_chart
sed -i '/^upstream:$/,/^  sha256: /c\upstream:' "$SB/chart/app/chart.yaml"
grep -q '^upstream:$' "$SB/chart/app/chart.yaml" && ! grep -q '^  repository:' "$SB/chart/app/chart.yaml" || { echo "FAIL case 228 fixture: empty sed did not apply"; FAILURES=$((FAILURES+1)); }
chart_path_refused "chart directories: chart/app/chart.yaml with an empty upstream: fails" "chart/app/chart.yaml" "chart/app/chart.yaml: $NO_PIN"

# 229: a symlink in an adapted chart fails by its path: a templates directory
#      pointing elsewhere, and an allowed file name that is a link
fresh; adapted_chart
mkdir -p "$SB/elsewhere/templates"; printf 'kind: Service\n' > "$SB/elsewhere/templates/service.yaml"
ln -s ../../elsewhere/templates "$SB/chart/app/templates"
[ -L "$SB/chart/app/templates" ] && [ -f "$SB/chart/app/templates/service.yaml" ] || { echo "FAIL case 229 fixture: directory link did not resolve"; FAILURES=$((FAILURES+1)); }
chart_path_refused "chart directories: a symlinked chart/app/templates directory fails" "chart/app/templates"
fresh; adapted_chart
mv "$SB/chart/app/config/values-hardened.yaml" "$SB/chart/app/config/elsewhere.txt.orig"
mkdir -p "$SB/elsewhere"; mv "$SB/chart/app/config/elsewhere.txt.orig" "$SB/elsewhere/values-hardened.yaml"
ln -s ../../../elsewhere/values-hardened.yaml "$SB/chart/app/config/values-hardened.yaml"
[ -L "$SB/chart/app/config/values-hardened.yaml" ] && [ -f "$SB/chart/app/config/values-hardened.yaml" ] || { echo "FAIL case 229 fixture: link did not resolve"; FAILURES=$((FAILURES+1)); }
chart_path_refused "chart directories: a symlinked chart/app/config/values-hardened.yaml fails" "chart/app/config/values-hardened.yaml"

# 230: survivor M18: a dotfile in an adapted chart fails by its path
fresh; adapted_chart
printf '.git\n' > "$SB/chart/app/.helmignore"
chart_refused "chart directories: chart/app/.helmignore fails" "chart/app/.helmignore"

# 231: the shipped tree passes every rule above, definitions and charts
fresh; rm -rf "$SB/image/app"; cp -r "$HERE"/../image/. "$SB/image/"; real_charts
run_case "ldflags stamp, annotations and chart directories: the shipped tree passes" 0

# 249: a go-version line ends with a comment naming the go.mod it follows, by
#      which scripts/sync-go-version.sh finds it in the bot image, where no
#      Python can work it out (Req 3.20; task 36.3). Which go.mod that is comes
#      from the job, never from the comment: none, another module's, a path
#      that only ends alike, text behind it, and a flow-style line the script
#      could not rewrite are refused by file:line with the line to write
gv_line() { grep -n 'go-version:' "$SB/$WF" | cut -d: -f1; }
MARKED="go-version: '1.26.0' # go line of test/go.mod"
for with in "go-version: '1.26.0' # bootstrap" "go-version: '1.26.0' # go line of triage/rescan/go.mod" \
  "go-version: '1.26.0' # go line of latest/go.mod" "$MARKED, see below" "{ go-version: '1.26.0' } # go line of test/go.mod"; do
  fresh; gomod test go1.26.3; gomod triage/rescan go1.26.3; gowf none "" "$with" go1.26.3 | wf
  run_case "go version comment: [$with] fails, naming file:line and the line to write" 1 "$WF:$(gv_line): has to read \"$MARKED\""
done
fresh; gomod test go1.26.3; gowf none "" "$MARKED" go1.26.3 | wf
run_case "go version comment: [$MARKED] passes" 0

# 250: the comment anywhere else in a workflow is refused: the script would
#      take that line for a go-version
fresh; gomod test go1.26.3; { gowf none "" "$MARKED" go1.26.3; echo '      # go line of test/go.mod'; } | wf
run_case "go version comment: on a line that is no setup-go go-version it fails, naming file:line" 1 "$WF:$(wc -l < "$SB/$WF"): no setup-go go-version"

# 251: each go-version line of the real workflows, its comment taken away, is
#      refused by its own file:line, so a seventh without one is too
REAL_GV=$(cd "$HERE/.." && grep -nE '^ *go-version:' .github/workflows/*.yml | cut -d: -f1,2)
[ "$(grep -c . <<<"$REAL_GV")" -eq 6 ] || { echo "FAIL case 251 fixture: not six go-version lines in the workflows:"; echo "$REAL_GV"; FAILURES=$((FAILURES+1)); }
fresh; mkdir -p "$SB/.github" "$SB/test/renovate" "$SB/triage/rescan"; cp -r "$HERE/../.github/workflows" "$SB/.github/"
cp "$HERE/../test/renovate/package.json" "$HERE/../test/renovate/package-lock.json" "$SB/test/renovate/"
cp "$HERE/../test/go.mod" "$SB/test/"; cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
for at in $REAL_GV; do
  f=${at%:*}
  sed -i "${at##*:}s/ #.*//" "$SB/$f"
  run_case "go version comment: $at without it fails, naming that line" 1 "$at: has to read"
  cp "$HERE/../$f" "$SB/$f"
done

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
