#!/usr/bin/env bash
# Tests for scripts/lint-trust-table.sh (requirements check, cluster 3.14,
# finding F36, the owner's option 2 of 2026-11-29): every dependency the
# repository declares has a row in the trust-boundary table of
# docs/user-manual.md (the markdown table under the heading "Trust boundary:
# who owns what, and where the seams are").
#
# The lint collects, from their declarations:
#   D1 every 'uses: owner/repo@...' in .github/workflows/*.yml, as owner/repo
#      (a subpath such as github/codeql-action/init is the repository
#      github/codeql-action; a local './' action is skipped);
#   D2 every container image a workflow names: a string 'image:' value (a
#      job container, a service, an action's 'with: image'), a line
#      'image=...' of 'with: driver-opts', and the bot image of
#      renovatebot/github-action ('with: renovate-image', by default
#      ghcr.io/renovatebot/renovate), each as its name without tag or digest;
#      an 'image:' key whose value is a mapping (a workflow_dispatch input
#      named image) is not an image;
#   D3 every tool scripts/install-tool.sh installs;
#   D4 every package of .github/requirements-ci.txt;
#   D5 every feed under the top-level 'feeds:' key of catalogue-policy.yaml.
# It passes when each collected name stands in the first or second cell of
# some row of that table, as a whole name (a longer word containing it does
# not count), alone or in a grouped row that lists several. Otherwise it
# fails with one line per missing dependency:
#   <file>:<line>: <name> has no row in the trust-boundary table (docs/user-manual.md)
# A missing manual, heading or table fails by name; a wrong invocation exits 2.
#
# Sandboxes only: the real tree is not made to pass in this slice.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-trust-table.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}
refute() { # name, output, needle: the needle must NOT be in the output
  local name="$1" out="$2" n="$3"
  if grep -qF -- "$n" <<<"$out"; then fail "$name" "unexpected '$n'" "$out"; return; fi
  pass "$name"
}
run_lint() { OUT=$("$LINT" "$SB" 2>&1); RC=$?; }

HEADING='### Trust boundary: who owns what, and where the seams are'
SUFFIX='has no row in the trust-boundary table (docs/user-manual.md)'
SHA=0123456789abcdef0123456789abcdef01234567
DIGEST=sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa

# The rows that cover every dependency the fresh sandbox declares; a case
# leaves one out with manual_without, or adds rows to manual.
ROWS_GOOD=(
  '| actions/checkout | upstream-inherited | pinned by commit | none |'
  '| Third-party Actions: docker/login-action, docker/setup-buildx-action | upstream-inherited | pinned by commit | none |'
  '| BuildKit moby/buildkit | upstream-inherited | digest | none |'
  '| CI tools (lychee, vexctl) | upstream-inherited | sha256 | none |'
  '| yamllint | upstream-inherited | hash | none |'
  '| CISA KEV feed (`cisa-kev`) | upstream-inherited, service | https | none |'
)
manual() { # writes docs/user-manual.md: a table under another heading, then the trust table with the rows given
  mkdir -p "$SB/docs"
  {
    printf '# Manual\n\n### Scripts\n\n| Script | Role |\n|---|---|\n| `x.sh` | nothing |\n\n'
    printf '%s\n\nEvery component the catalogue depends on.\n\n' "$HEADING"
    printf '| Component | Owner class | Authenticity or pin | Declared seam alternative |\n|---|---|---|---|\n'
    printf '%s\n' "$@"
    printf '\n### Scripts again\n\nText.\n'
  } > "$SB/docs/user-manual.md"
}
workflow() { # name, then the lines of its single job's steps
  local name="$1"; shift
  { printf 'name: %s\non:\n  push:\njobs:\n  j:\n    runs-on: ubuntu-latest\n    steps:\n' "$name"; printf '%s\n' "$@"; } > "$SB/.github/workflows/$name.yml"
}
# Line 8 of a workflow() file is its first step line.
fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/.github/workflows" "$SB/scripts"
  workflow build \
    "      - uses: actions/checkout@$SHA" \
    "      - uses: docker/login-action@$SHA" \
    "      - uses: docker/setup-buildx-action@$SHA" \
    "        with:" \
    "          driver-opts: image=moby/buildkit:v0.35.1@$DIGEST" \
    "      - uses: ./.github/actions/local-thing"
  # install-tool.sh shaped like the real one: a renovate comment above each
  # *_VERSION= line, a case arm per tool, the usage line listing them.
  cat > "$SB/scripts/install-tool.sh" <<'EOF'
#!/usr/bin/env bash
# install-tool.sh <lychee|vexctl> [<destdir>]
set -euo pipefail
TOOL="${1:-}"

# renovate: datasource=github-releases depName=lycheeverse/lychee
LYCHEE_VERSION="0.24.2"
LYCHEE_SHA256="73657a111819a30c47c08352896796f23d64e4eb2b3ed39b6d32149241566fc5"

# renovate: datasource=github-releases depName=openvex/vexctl
VEXCTL_VERSION="0.4.4"
VEXCTL_SHA256="d315e2778af88b999ad4bba30a08aa2677ed701638e16c341b6d57b43c1e064d"

case "$TOOL" in
  lychee)
    version="$LYCHEE_VERSION"
    ;;
  vexctl)
    version="$VEXCTL_VERSION"
    ;;
  *)
    echo "usage: install-tool.sh <lychee|vexctl> [<destdir>], got '${TOOL}'" >&2
    exit 1
    ;;
esac
EOF
  cat > "$SB/.github/requirements-ci.txt" <<'EOF'
# Python packages CI installs, exact-pinned and hash-verified.

# renovate: datasource=pypi depName=yamllint
yamllint==1.38.0 \
    --hash=sha256:fc394a5b3be980a4062607b8fdddc0843f4fa394152b6da21722f5d59013c220
EOF
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
# catalogue-policy.yaml (sandbox)
release:
  public: true
feeds:
  cisa-kev: https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json
EOF
  manual "${ROWS_GOOD[@]}"
}
manual_without() { # $1: drop the ROWS_GOOD rows containing it; further args: rows to add
  local drop="$1" r rows=(); shift
  for r in "${ROWS_GOOD[@]}"; do [[ "$r" == *"$drop"* ]] || rows+=("$r"); done
  manual "${rows[@]}" "$@"
}

# 1: every declared dependency has a row: passes
fresh; run_lint
expect "every dependency covered passes" 0 "$RC" "$OUT"

# 2: a workflow action with no row fails by file:line of its uses:
fresh; manual_without 'actions/checkout'; run_lint
expect "uncovered action fails by file:line" 1 "$RC" "$OUT" \
  ".github/workflows/build.yml:8: actions/checkout $SUFFIX"

# 3: case 1 covers both actions by one grouped row; without that row each
#    of its actions is missing, by its own line
fresh; manual_without 'Third-party Actions'; run_lint
expect "grouped row missing fails each member" 1 "$RC" "$OUT" \
  ".github/workflows/build.yml:9: docker/login-action $SUFFIX" \
  ".github/workflows/build.yml:10: docker/setup-buildx-action $SUFFIX"

# 4: a local ./ action needs no row (case 1 has none for it); a subpath
#    action counts as its repository, a reusable workflow too
fresh
workflow scan \
  "      - uses: github/codeql-action/init@$SHA" \
  "      - uses: octo/reuse/.github/workflows/x.yml@$SHA"
run_lint
expect "subpath action reads as owner/repo" 1 "$RC" "$OUT" \
  ".github/workflows/scan.yml:8: github/codeql-action $SUFFIX" \
  ".github/workflows/scan.yml:9: octo/reuse $SUFFIX"
refute "subpath not reported with its path" "$OUT" "github/codeql-action/init"
refute "local action never reported" "$OUT" "local-thing"
manual "${ROWS_GOOD[@]}" '| Analysis actions github/codeql-action, octo/reuse | upstream-inherited | commit | none |'
run_lint
expect "subpath actions covered by their repository pass" 0 "$RC" "$OUT"

# 5: a driver-opts image with no row fails by its name without tag or digest
fresh; manual_without 'moby/buildkit'; run_lint
expect "uncovered driver-opts image fails" 1 "$RC" "$OUT" "moby/buildkit $SUFFIX" ".github/workflows/build.yml"
refute "image named without tag" "$OUT" "moby/buildkit:v0.35.1"

# 6: a 'with: image' (setup-qemu-action), a job container and a service image
fresh
workflow qemu \
  "      - uses: docker/setup-qemu-action@$SHA" \
  "        with:" \
  "          image: tonistiigi/binfmt:qemu-v10.2.3@$DIGEST"
cat > "$SB/.github/workflows/ctr.yml" <<EOF
name: ctr
on:
  push:
jobs:
  j:
    runs-on: ubuntu-latest
    container:
      image: docker.io/library/alpine:3.23@$DIGEST
    services:
      cache:
        image: valkey/valkey:8
    steps:
      - run: true
EOF
manual "${ROWS_GOOD[@]}" '| docker/setup-qemu-action | upstream-inherited | commit | none |'
run_lint
expect "workflow images fail by file:line" 1 "$RC" "$OUT" \
  ".github/workflows/qemu.yml:10: tonistiigi/binfmt $SUFFIX" \
  ".github/workflows/ctr.yml:8: docker.io/library/alpine $SUFFIX" \
  ".github/workflows/ctr.yml:11: valkey/valkey $SUFFIX"

# 7: an 'image:' whose value is a mapping (a workflow_dispatch input) is no image
fresh
cat > "$SB/.github/workflows/disp.yml" <<'EOF'
name: disp
on:
  workflow_dispatch:
    inputs:
      image:
        description: "Single image name to build"
        required: false
        type: string
jobs:
  j:
    runs-on: ubuntu-latest
    steps:
      - run: true
EOF
run_lint
expect "dispatch input named image is not an image" 0 "$RC" "$OUT"

# 8: the Renovate bot image: by default ghcr.io/renovatebot/renovate, else
#    the renovate-image given
fresh
workflow renovate \
  "      - uses: renovatebot/github-action@$SHA" \
  "        with:" \
  "          renovate-version: 41.173.1@$DIGEST"
manual "${ROWS_GOOD[@]}" '| renovatebot/github-action | upstream-inherited | commit | none |'
run_lint
expect "default renovate bot image needs a row" 1 "$RC" "$OUT" "ghcr.io/renovatebot/renovate $SUFFIX" ".github/workflows/renovate.yml"
manual "${ROWS_GOOD[@]}" '| renovatebot/github-action and its bot image ghcr.io/renovatebot/renovate | upstream-inherited | commit, digest | none |'
run_lint
expect "renovate bot image covered passes" 0 "$RC" "$OUT"
workflow renovate \
  "      - uses: renovatebot/github-action@$SHA" \
  "        with:" \
  "          renovate-image: ghcr.io/example/renovate-fork" \
  "          renovate-version: 41.173.1@$DIGEST"
run_lint
expect "renovate-image given is the bot image" 1 "$RC" "$OUT" "ghcr.io/example/renovate-fork $SUFFIX"

# 9: an install-tool.sh tool with no row fails naming the script
fresh; manual_without 'CI tools' '| CI tools (lychee) | upstream-inherited | sha256 | none |'; run_lint
expect "uncovered install-tool tool fails" 1 "$RC" "$OUT" "scripts/install-tool.sh:" "vexctl $SUFFIX"
refute "covered tool not reported" "$OUT" "lychee $SUFFIX"

# 10: a requirements-ci package with no row fails by its line
fresh; manual_without 'yamllint'; run_lint
expect "uncovered CI package fails by line" 1 "$RC" "$OUT" ".github/requirements-ci.txt:4: yamllint $SUFFIX"

# 11: a pip name is case-insensitive (PEP 503): pyyaml is covered by PyYAML
fresh
printf '\n# renovate: datasource=pypi depName=pyyaml\npyyaml==6.0.3 \\\n    --hash=sha256:9c7708761fccb9397fe64bbc0395abcae8c4bf7b0eac081e12b809bf47700d0b\n' >> "$SB/.github/requirements-ci.txt"
run_lint
expect "uncovered pyyaml fails by line" 1 "$RC" "$OUT" ".github/requirements-ci.txt:8: pyyaml $SUFFIX"
manual "${ROWS_GOOD[@]}" '| PyYAML | upstream-inherited | hash | none |'
run_lint
expect "pyyaml covered by a PyYAML row" 0 "$RC" "$OUT"

# 12: a feed under feeds: with no row fails by its line in the policy file
fresh
printf '  first-epss: https://api.first.org/data/v1/epss\n' >> "$SB/catalogue-policy.yaml"
run_lint
expect "uncovered feed fails by line" 1 "$RC" "$OUT" "catalogue-policy.yaml:6: first-epss $SUFFIX"
refute "covered feed not reported" "$OUT" "cisa-kev $SUFFIX"

# 13: a name only in the third or fourth cell does not count
fresh; manual_without 'yamllint' '| Linting | own | yamllint pinned by hash | yamllint |'; run_lint
expect "name outside the first two cells fails" 1 "$RC" "$OUT" "yamllint $SUFFIX"

# 14: a name inside a longer word does not count (vexctl is not in vexctl2)
fresh; manual_without 'CI tools' '| CI tools (lychee, vexctl2) | upstream-inherited | sha256 | none |'; run_lint
expect "name inside a longer word fails" 1 "$RC" "$OUT" "vexctl $SUFFIX"

# 15: a row in another table of the manual does not count
fresh; manual_without 'yamllint'
sed -i 's/^| `x.sh` | nothing |$/| yamllint | lints |/' "$SB/docs/user-manual.md"
run_lint
expect "row under another heading fails" 1 "$RC" "$OUT" "yamllint $SUFFIX"

# 16: every missing dependency is listed, not only the first
fresh; manual '| nothing | own | none | none |'; run_lint
expect "all missing listed" 1 "$RC" "$OUT" \
  "actions/checkout $SUFFIX" "docker/login-action $SUFFIX" "moby/buildkit $SUFFIX" \
  "lychee $SUFFIX" "vexctl $SUFFIX" "yamllint $SUFFIX" "cisa-kev $SUFFIX"

# 17: the manual, the heading or the table missing fails by name
fresh; rm "$SB/docs/user-manual.md"; run_lint
expect "missing manual fails by name" 1 "$RC" "$OUT" "docs/user-manual.md"
fresh; sed -i 's/^### Trust boundary.*$/### Something else/' "$SB/docs/user-manual.md"; run_lint
expect "missing heading fails by name" 1 "$RC" "$OUT" "Trust boundary: who owns what, and where the seams are"
fresh
printf '# Manual\n\n%s\n\nNo table here.\n\n### Next\n\n| a | b |\n|---|---|\n| yamllint | x |\n' "$HEADING" > "$SB/docs/user-manual.md"
run_lint
expect "heading without a table fails" 1 "$RC" "$OUT" "Trust boundary: who owns what, and where the seams are"
refute "no table is not read as rows" "$OUT" "has no row"

# 18: usage: more than one argument, or a root that is not a directory, exit 2
fresh
OUT=$("$LINT" "$SB" extra 2>&1); RC=$?
expect "two arguments exit 2" 2 "$RC" "$OUT" "usage"
OUT=$("$LINT" "$SB/nope" 2>&1); RC=$?
expect "missing root exit 2" 2 "$RC" "$OUT"

# 19: a workflow named *.yaml is read like a *.yml one
fresh
workflow x "      - uses: evil/action@$SHA"
mv "$SB/.github/workflows/x.yml" "$SB/.github/workflows/x.yaml"
run_lint
expect "a .yaml workflow is read" 1 "$RC" "$OUT" ".github/workflows/x.yaml:8: evil/action $SUFFIX"

# 20: a workflow or the policy file that is not exactly one YAML document
#     fails by its name and the line YAML stops at, never with a traceback
fresh
printf 'name: multi\non:\n  push:\n---\nname: second\n' > "$SB/.github/workflows/multi.yaml"
run_lint
expect "two documents in a workflow fail by name and line" 1 "$RC" "$OUT" \
  ".github/workflows/multi.yaml:4: not one YAML document (lint-trust-table cannot check it)"
refute "two documents give no traceback" "$OUT" "Traceback"
fresh
printf 'name: broken\non:\n  push:\njobs:\n  j:\n    runs-on: [ubuntu-latest\n  k: 1\n' > "$SB/.github/workflows/broken.yml"
run_lint
expect "a workflow YAML cannot parse fails by name" 1 "$RC" "$OUT" \
  ".github/workflows/broken.yml:" "not one YAML document (lint-trust-table cannot check it)"
refute "a parse error gives no traceback" "$OUT" "Traceback"
fresh
printf 'release:\n  public: true\n---\nfeeds:\n  cisa-kev: https://example.invalid/kev.json\n' > "$SB/catalogue-policy.yaml"
run_lint
expect "two documents in the policy file fail by name and line" 1 "$RC" "$OUT" \
  "catalogue-policy.yaml:3: not one YAML document (lint-trust-table cannot check it)"
refute "policy file gives no traceback" "$OUT" "Traceback"

# 21: images a job names elsewhere: an env value whose key ends in _IMAGE,
#     a job container given as a string, and the image of a 'docker run'
#     line pinned by digest, at the line it stands on; an env key not ending
#     in _IMAGE is not an image, and a value holding an expression is
#     skipped alone (its sibling is still read)
fresh
cat > "$SB/.github/workflows/e2e.yml" <<EOF
name: e2e
on:
  push:
jobs:
  j:
    runs-on: ubuntu-latest
    container: docker.io/library/busybox:1.37@$DIGEST
    env:
      PROBE_IMAGE: ghcr.io/curl/curl-container/curl-multi:8.11.1@$DIGEST
      DISPATCH_IMAGE: \${{ github.event.inputs.image }}
      PROBE_TAG: example/not-an-image:1
    steps:
      - run: |
          set -euo pipefail
          docker run -d --rm -p 5000:5000 --name reg \\
            registry:2@$DIGEST >/dev/null
      - run: docker run --rm alpine/git:v2.47.2@$DIGEST version
EOF
run_lint
expect "env, string container and docker run images fail by file:line" 1 "$RC" "$OUT" \
  ".github/workflows/e2e.yml:7: docker.io/library/busybox $SUFFIX" \
  ".github/workflows/e2e.yml:9: ghcr.io/curl/curl-container/curl-multi $SUFFIX" \
  ".github/workflows/e2e.yml:16: registry $SUFFIX" \
  ".github/workflows/e2e.yml:17: alpine/git $SUFFIX"
refute "an env key not ending in _IMAGE is no image" "$OUT" "example/not-an-image"
refute "an expression value is skipped" "$OUT" '${{'
manual "${ROWS_GOOD[@]}" '| Test images: ghcr.io/curl/curl-container/curl-multi, docker.io/library/busybox, registry, alpine/git | upstream-inherited | digest | none |'
run_lint
expect "those images covered pass" 0 "$RC" "$OUT"

# 22: 'uses: docker://image:tag' is an image, named without tag or digest
fresh
workflow dock "      - uses: docker://alpine/helm:3.19.0@$DIGEST"
run_lint
expect "a docker:// action is an image" 1 "$RC" "$OUT" ".github/workflows/dock.yml:8: alpine/helm $SUFFIX"
refute "docker:// not reported with its scheme" "$OUT" "docker://"

# 23: an install-tool.sh arm naming several tools yields each one
fresh
sed -i 's/^  \*)$/  crane|cosign)\n    version=x\n    ;;\n  *)/' "$SB/scripts/install-tool.sh"
run_lint
expect "a grouped case arm yields each tool" 1 "$RC" "$OUT" \
  "scripts/install-tool.sh:" "crane $SUFFIX" "cosign $SUFFIX"
refute "the arm is not reported whole" "$OUT" "crane|cosign"

# 24: a name after a word character does not count (vexctl is not in xvexctl)
fresh; manual_without 'CI tools' '| CI tools (lychee, xvexctl) | upstream-inherited | sha256 | none |'; run_lint
expect "name at the end of a longer word fails" 1 "$RC" "$OUT" "vexctl $SUFFIX"

echo
if [ "$FAILURES" -gt 0 ]; then echo "lint-trust-table_test: $FAILURES failure(s)"; exit 1; fi
echo "lint-trust-table_test: all passed"
