#!/usr/bin/env bash
# Tests for scripts/refresh-definition.sh — the postUpgradeTask that, after
# Renovate bumps a definition's source ref, recomputes the checksum and
# regenerates every version-derived field so the bumped definition is coherent
# (Req 3.2). Self-contained: SHA resolution is stubbed via REFRESH_SHA_OVERRIDE
# so no network is needed.
set -u
export DHC_RETRY_RESTS="0 0 0" # read_origin retries (definition-lib.sh); a suite does not rest
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/refresh-definition.sh"
FAILURES=0
OLD_SHA="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
NEW_SHA="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
TAG_SHA="cccccccccccccccccccccccccccccccccccccccc"   # the annotated tag object cert-manager signs
TODAY="2026-09-06"
SYNTAX="# syntax=dhi.io/build:2-alpine3.23@sha256:c95f20fcbd7f1dcff9661aa7122d811378aebd436c0927ffb73feca655d3c7bc"

# cert-manager-shaped definition at a given version/major.minor/major.
cert_def() { # ver majmin maj  -> stdout
  cat <<EOF
$SYNTAX
name: cert-manager controller $2.x
image: ghcr.io/mm-weber/dhc/cert-manager-controller
tags:
  - $3-alpine3.23
  - $2-alpine3.23
  - $1-alpine3.23
vars:
  COMMIT_SHA: $OLD_SHA
  SEMVER_MAJOR_MINOR_VERSION: "$2"
  SEMVER_MAJOR_VERSION: "$3"
  SEMVER_VERSION: $1
  VERSION: $1
contents:
  builds:
    - name: cert-manager-controller
      contents:
        files:
          - url: git+https://github.com/cert-manager/cert-manager.git#v$1
            # authenticity: signed-tag
            checksum: $OLD_SHA
      pipeline:
        # the fix lane ran from 2026-09-02 until v$1 carried both fixes
        - name: build
          uses: go/build@v1
          with:
            ldflags:
              - -w
              - -s
              - -X github.com/cert-manager/cert-manager/pkg/util.AppVersion=v$1
              - -X github.com/cert-manager/cert-manager/pkg/util.AppGitCommit=$OLD_SHA
EOF
}

# hardened-app-shaped definition (ldflags version has NO 'v' prefix).
hardened_def() { # ver majmin maj
  cat <<EOF
$SYNTAX
image: ghcr.io/mm-weber/dhc/hardened-app
tags:
  - $3-alpine3.23
  - $2-alpine3.23
  - $1-alpine3.23
vars:
  COMMIT_SHA: $OLD_SHA
  SEMVER_MAJOR_MINOR_VERSION: "$2"
  SEMVER_MAJOR_VERSION: "$3"
  SEMVER_VERSION: $1
  VERSION: $1
contents:
  builds:
    - name: hardened-app
      contents:
        files:
          - url: git+https://github.com/mm-weber/hardened-app.git#v$1
            # authenticity: signed-commit
            checksum: $OLD_SHA
      pipeline:
        - name: build
          uses: go/build@v1
          with:
            ldflags:
              - -w
              - -s
              - -X main.version=$1
EOF
}

# valkey-shaped: source ref has NO leading v (#9.0.5), C build so no ldflags.
valkey_def() { # ver majmin maj
  cat <<EOF
$SYNTAX
name: Valkey $2.x
image: ghcr.io/mm-weber/dhc/valkey
tags:
  - $3-alpine3.23
  - $2-alpine3.23
  - $1-alpine3.23
vars:
  COMMIT_SHA: $OLD_SHA
  SEMVER_MAJOR_MINOR_VERSION: "$2"
  SEMVER_MAJOR_VERSION: "$3"
  SEMVER_VERSION: $1
  VERSION: $1
contents:
  builds:
    - name: valkey
      contents:
        files:
          - url: git+https://github.com/valkey-io/valkey.git#$1
            # authenticity: signed-commit
            checksum: $OLD_SHA
EOF
}

assert() { # label file 'grep-pattern'
  if grep -qF -- "$3" "$2"; then echo "ok   $1"; else
    echo "FAIL $1: expected to find '$3' in $2"; sed 's/^/    /' "$2"; FAILURES=$((FAILURES+1)); fi
}
refute() { # label file 'grep-pattern'
  if grep -qF -- "$3" "$2"; then
    echo "FAIL $1: did NOT expect '$3' in $2"; FAILURES=$((FAILURES+1)); else echo "ok   $1"; fi
}
assert_line() { # label file 'exact-full-line' — substring matches don't count
  if grep -qxF -- "$3" "$2"; then echo "ok   $1"; else
    echo "FAIL $1: expected exact line '$3' in $2"; sed 's/^/    /' "$2"; FAILURES=$((FAILURES+1)); fi
}

# GitHub's verification statement, served from a file:// tree (Req 3.8): the
# tag object cert-manager signs, and the commits valkey and hardened-app tag.
verification_fixture() { # verified(true|false) reason [the name inside the tag object]
  mkdir -p "$SB/api/repos/cert-manager/cert-manager/git/tags" "$SB/api/repos/mm-weber/hardened-app/commits" "$SB/api/repos/valkey-io/valkey/commits"
  printf '{"tag":"%s","object":{"type":"commit","sha":"%s"},"verification":{"verified":%s,"reason":"%s"}}\n' "${3:-v1.21.0}" "$NEW_SHA" "$1" "$2" > "$SB/api/repos/cert-manager/cert-manager/git/tags/$TAG_SHA"
  for repo in mm-weber/hardened-app valkey-io/valkey; do
    printf '{"sha":"%s","commit":{"verification":{"verified":%s,"reason":"%s"}}}\n' "$NEW_SHA" "$1" "$2" > "$SB/api/repos/$repo/commits/$NEW_SHA"
  done
}

# run the refresh on a sandbox dir after simulating a Renovate ref bump to $newtag
run_bump() { # deffn old_ver newtag
  SB=$(mktemp -d); mkdir -p "$SB/image/x"
  verification_fixture true valid "$3"
  # cert-manager tags are annotated and signed; the others are lightweight tags
  # on signed commits.
  tagsha=""; [ "$1" = cert_def ] && tagsha="$TAG_SHA"
  export REFRESH_TAG_SHA_OVERRIDE="$tagsha" DHC_GITHUB_API="file://$SB/api" REFRESH_TODAY="$TODAY"
  "$1" "$2" "${2%.*}" "${2%%.*}" > "$SB/image/x/image.yaml"
  # Renovate changes only the url ref; every derived field still holds its old
  # value at the moment the postUpgradeTask runs. Swap just the #<ref> fragment.
  sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1${newtag}@" "$SB/image/x/image.yaml"
  REFRESH_SHA_OVERRIDE="$NEW_SHA" "$SCRIPT" "$SB/image/x"
  F="$SB/image/x/image.yaml"
}

# 1: cert-manager minor bump 1.20.3 -> 1.21.0
newtag="v1.21.0"; run_bump cert_def 1.20.3 "$newtag"
assert "cert minor: checksum recomputed"      "$F" "checksum: $NEW_SHA"
assert "cert minor: COMMIT_SHA recomputed"    "$F" "COMMIT_SHA: $NEW_SHA"
assert "cert minor: AppGitCommit recomputed"  "$F" "AppGitCommit=$NEW_SHA"
assert "cert minor: VERSION"                  "$F" "VERSION: 1.21.0"
assert "cert minor: SEMVER_VERSION"           "$F" "SEMVER_VERSION: 1.21.0"
assert "cert minor: SEMVER_MAJOR_MINOR"       "$F" 'SEMVER_MAJOR_MINOR_VERSION: "1.21"'
assert "cert minor: SEMVER_MAJOR"             "$F" 'SEMVER_MAJOR_VERSION: "1"'
assert "cert minor: full tag"                 "$F" "- 1.21.0-alpine3.23"
assert "cert minor: minor alias tag"          "$F" "- 1.21-alpine3.23"
assert "cert minor: major alias tag"          "$F" "- 1-alpine3.23"
assert "cert minor: ldflags AppVersion (v)"   "$F" "AppVersion=v1.21.0"
assert_line "cert minor: display name"        "$F" "name: cert-manager controller 1.21.x"
refute "cert minor: no stale 1.20.x name"     "$F" "1.20.x"
# the old version survives in a history comment by design (case 1b), so the
# refutation reads the FIELDS: the file with its comment lines taken out.
grep -v '^[[:space:]]*#' "$F" > "$SB/fields.yaml"
refute "cert minor: no stale 1.20.3 in any field" "$SB/fields.yaml" "1.20.3"
refute "cert minor: no stale old sha"         "$F" "$OLD_SHA"

# 1b: a comment that records history is not a version field: the refresh must
# leave its version alone. On 2026-11-10 it rewrote "until v1.21.2 carried both
# fixes" to v1.21.3 in three cert-manager definitions, a false statement.
newtag="v1.21.0"; run_bump cert_def 1.20.3 "$newtag"
assert_line "cert minor: a comment recording history keeps its version" "$F" "        # the fix lane ran from 2026-09-02 until v1.20.3 carried both fixes"

# 2: cert-manager patch bump 1.20.3 -> 1.20.4 (major.minor unchanged)
newtag="v1.20.4"; run_bump cert_def 1.20.3 "$newtag"
assert "cert patch: full tag"                 "$F" "- 1.20.4-alpine3.23"
assert "cert patch: minor alias unchanged"    "$F" "- 1.20-alpine3.23"
assert "cert patch: SEMVER_MAJOR_MINOR kept"  "$F" 'SEMVER_MAJOR_MINOR_VERSION: "1.20"'
assert_line "cert patch: display name unchanged" "$F" "name: cert-manager controller 1.20.x"

# 3: hardened-app minor bump 0.1.0 -> 0.2.0 (ldflags version has no 'v')
newtag="v0.2.0"; run_bump hardened_def 0.1.0 "$newtag"
assert "hardened: VERSION"                     "$F" "VERSION: 0.2.0"
assert "hardened: SEMVER_MAJOR_MINOR"          "$F" 'SEMVER_MAJOR_MINOR_VERSION: "0.2"'
assert "hardened: minor alias tag"             "$F" "- 0.2-alpine3.23"
assert "hardened: ldflags main.version (no v)" "$F" "main.version=0.2.0"
refute "hardened: no stray v0.2.0 in ldflags"  "$F" "main.version=v0.2.0"

# 4: cert-manager major bump 1.20.3 -> 2.0.0 (dashboard-gated, but refresh must still be correct)
newtag="v2.0.0"; run_bump cert_def 1.20.3 "$newtag"
assert "cert major: SEMVER_MAJOR"             "$F" 'SEMVER_MAJOR_VERSION: "2"'
assert "cert major: SEMVER_MAJOR_MINOR"       "$F" 'SEMVER_MAJOR_MINOR_VERSION: "2.0"'
assert "cert major: major alias tag"          "$F" "- 2-alpine3.23"
assert "cert major: full tag"                 "$F" "- 2.0.0-alpine3.23"

# 5: valkey-style no-v tag patch bump 9.0.5 -> 9.0.6 (ref extraction + rewrite)
newtag="9.0.6"; run_bump valkey_def 9.0.5 "$newtag"
assert "valkey: checksum recomputed"     "$F" "checksum: $NEW_SHA"
assert "valkey: COMMIT_SHA recomputed"   "$F" "COMMIT_SHA: $NEW_SHA"
assert "valkey: VERSION"                 "$F" "VERSION: 9.0.6"
assert "valkey: SEMVER_MAJOR_MINOR kept" "$F" 'SEMVER_MAJOR_MINOR_VERSION: "9.0"'
assert "valkey: no-v url ref bumped"     "$F" ".git#9.0.6"
refute "valkey: no stale 9.0.5"          "$F" "9.0.5"

# 6: valkey-style no-v MINOR bump — the name moves through the no-v ref path
# too (the live scenario: image/valkey went 9.0.x -> 9.1.x)
newtag="9.1.0"; run_bump valkey_def 9.0.5 "$newtag"
assert_line "valkey minor: display name"   "$F" "name: Valkey 9.1.x"
refute "valkey minor: no stale 9.0.x name" "$F" "9.0.x"

# 7: a name that had already drifted BEFORE the bump is healed, not skipped —
# the rule anchors on the version shape, not the previous major.minor
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture true valid
cert_def 1.20.3 1.20 1 > "$SB/image/x/image.yaml"
sed -i 's/^name: cert-manager controller 1.20.x$/name: cert-manager controller 1.19.x/' "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v1.21.0@" "$SB/image/x/image.yaml"
REFRESH_SHA_OVERRIDE="$NEW_SHA" REFRESH_TAG_SHA_OVERRIDE="$TAG_SHA" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x"
F="$SB/image/x/image.yaml"
assert_line "drifted name healed on bump" "$F" "name: cert-manager controller 1.21.x"

# --- Req 3.8 (task 11.2): the declared signal is verified before any write ---

# 8: the evidence is written beside the pin, dated, with GitHub's reason
newtag="v1.21.0"; run_bump cert_def 1.20.3 "$newtag"
assert_line "signed-tag: the stamp names what was verified and when" "$F" "            # authenticity: signed-tag, verified v1.21.0 (GitHub verification: valid), $TODAY"
newtag="9.0.6"; run_bump valkey_def 9.0.5 "$newtag"
assert "signed-commit: the stamp names the commit" "$F" "# authenticity: signed-commit, verified 9.0.6 at ${NEW_SHA:0:12} (GitHub verification: valid), $TODAY"

# 9: signed-tag declared, but the new tag is lightweight: refused by name, nothing written
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture true valid
cert_def 1.20.3 1.20 1 > "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v1.21.0@" "$SB/image/x/image.yaml"
out=$(REFRESH_SHA_OVERRIDE="$NEW_SHA" REFRESH_TAG_SHA_OVERRIDE="" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x" 2>&1); rc=$?
[ "$rc" -ne 0 ] && grep -q "signed-tag declared, but v1.21.0 is a lightweight tag" <<<"$out" && echo "ok   lightweight tag under signed-tag is refused by name" || { echo "FAIL lightweight refusal: rc=$rc"; echo "$out"; FAILURES=$((FAILURES+1)); }
assert "lightweight refusal: checksum untouched" "$SB/image/x/image.yaml" "checksum: $OLD_SHA"
assert "lightweight refusal: version untouched"  "$SB/image/x/image.yaml" "VERSION: 1.20.3"

# 10: GitHub reports the commit unsigned (hardened-app today): refused naming the signal and the reason
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture false unsigned
hardened_def 0.1.0 0.1 0 > "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v0.2.0@" "$SB/image/x/image.yaml"
out=$(REFRESH_SHA_OVERRIDE="$NEW_SHA" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x" 2>&1); rc=$?
[ "$rc" -ne 0 ] && grep -q "signed-commit declared, but GitHub reports commit ${NEW_SHA:0:12} (v0.2.0) as not verified (unsigned)" <<<"$out" && echo "ok   unsigned commit under signed-commit is refused, naming the reason" || { echo "FAIL unsigned refusal: rc=$rc"; echo "$out"; FAILURES=$((FAILURES+1)); }
refute "unsigned refusal: nothing written" "$SB/image/x/image.yaml" "$NEW_SHA"

# 11: no marker at all: refused, and the statement is not even fetched
SB=$(mktemp -d); mkdir -p "$SB/image/x"
cert_def 1.20.3 1.20 1 | grep -v '# authenticity:' > "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v1.21.0@" "$SB/image/x/image.yaml"
out=$(REFRESH_SHA_OVERRIDE="$NEW_SHA" REFRESH_TAG_SHA_OVERRIDE="$TAG_SHA" DHC_GITHUB_API="file://$SB/nowhere" "$SCRIPT" "$SB/image/x" 2>&1); rc=$?
[ "$rc" -ne 0 ] && grep -q "no authenticity signal declared" <<<"$out" && echo "ok   a missing marker is refused" || { echo "FAIL missing marker: rc=$rc"; echo "$out"; FAILURES=$((FAILURES+1)); }

# 12: the statement cannot be read (API down): refused, nothing written
SB=$(mktemp -d); mkdir -p "$SB/image/x"
cert_def 1.20.3 1.20 1 > "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v1.21.0@" "$SB/image/x/image.yaml"
out=$(REFRESH_SHA_OVERRIDE="$NEW_SHA" REFRESH_TAG_SHA_OVERRIDE="$TAG_SHA" DHC_GITHUB_API="file://$SB/nowhere" "$SCRIPT" "$SB/image/x" 2>&1); rc=$?
[ "$rc" -ne 0 ] && grep -q "could not be read" <<<"$out" && echo "ok   an unreadable statement is a refusal, not a pass" || { echo "FAIL unreadable statement: rc=$rc"; echo "$out"; FAILURES=$((FAILURES+1)); }
refute "unreadable statement: nothing written" "$SB/image/x/image.yaml" "$NEW_SHA"

# 13: the signed tag object is an old release's, hung under the new name: refused, nothing written
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture true valid v1.20.1
cert_def 1.20.3 1.20 1 > "$SB/image/x/image.yaml"
sed -i -E "s@(url: git\\+https://github.com/[^#]+#).*@\\1v1.21.0@" "$SB/image/x/image.yaml"
out=$(REFRESH_SHA_OVERRIDE="$NEW_SHA" REFRESH_TAG_SHA_OVERRIDE="$TAG_SHA" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x" 2>&1); rc=$?
[ "$rc" -ne 0 ] && grep -qF "authenticity signed-tag declared, but tag object ${TAG_SHA:0:12} is not v1.21.0's: it names tag v1.20.1 at commit ${NEW_SHA:0:12}" <<<"$out" && echo "ok   an old signed tag under a new name is refused, both names given" || { echo "FAIL old tag, new name: rc=$rc"; echo "$out"; FAILURES=$((FAILURES+1)); }
refute "old tag, new name: nothing written" "$SB/image/x/image.yaml" "$NEW_SHA"

# 14: git lists a branch named refs/tags/<tag> before the tag itself (a stub
#     answers as git does): the commit written is the tag's, annotated or not.
listing_stub() { # "<sha> <ref>" lines: what git answers when asked for the tag, peeled or not
  mkdir -p "$SB/bin"; printf '%s\n' "$@" > "$SB/refs"
  cat > "$SB/bin/git" <<STUB
#!/usr/bin/env bash
[ "\$1" = ls-remote ] || { echo "stub git: unexpected \$1" >&2; exit 2; }
while read -r sha ref; do [[ "/\$ref" != */"\$3" ]] || printf '%s\t%s\n' "\$sha" "\$ref"; done < "$SB/refs"
STUB
  chmod +x "$SB/bin/git"
}
BRANCH_SHA="dddddddddddddddddddddddddddddddddddddddd"
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture true valid
listing_stub "$BRANCH_SHA refs/heads/refs/tags/9.0.6" "$NEW_SHA refs/tags/9.0.6"
valkey_def 9.0.5 9.0 9 > "$SB/image/x/image.yaml"; sed -i 's/\.git#9\.0\.5/.git#9.0.6/' "$SB/image/x/image.yaml"
out=$(PATH="$SB/bin:$PATH" REFRESH_TAG_SHA_OVERRIDE="" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x" 2>&1)
assert "a branch before a lightweight tag: the tag's commit is written" "$SB/image/x/image.yaml" "checksum: $NEW_SHA"
SB=$(mktemp -d); mkdir -p "$SB/image/x"; verification_fixture true valid
listing_stub "$BRANCH_SHA refs/heads/refs/tags/v1.21.0" "$TAG_SHA refs/tags/v1.21.0" "$NEW_SHA refs/tags/v1.21.0^{}"
cert_def 1.20.3 1.20 1 > "$SB/image/x/image.yaml"; sed -i 's/\.git#v1\.20\.3/.git#v1.21.0/' "$SB/image/x/image.yaml"
out=$(PATH="$SB/bin:$PATH" REFRESH_TAG_SHA_OVERRIDE="" DHC_GITHUB_API="file://$SB/api" "$SCRIPT" "$SB/image/x" 2>&1)
assert "a branch before a signed tag: the tag's commit is written" "$SB/image/x/image.yaml" "checksum: $NEW_SHA"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all refresh-definition tests passed"
