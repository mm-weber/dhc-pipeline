#!/usr/bin/env bash
# Tests for scripts/lint-conventions.sh [root] (finding F28, owner's
# disposition of 2026-11-28; Req 7.4): every rule in docs/CONVENTIONS.md names
# its check or says it is held at review, and this lint keeps that marking.
#
# The shape held here:
#   - A RULE is a top-level bullet: a line starting '- ' at column 0, after
#     the first '## ' heading and outside a fenced code block. The intro
#     (everything before the first '## '), paragraphs, tables, fenced code and
#     indented sub-bullets (examples, mechanisms under a rule) are not rules.
#   - A rule's text runs from its bullet line to the next non-blank line at
#     column 0 (the next bullet, a heading, a paragraph, a table); its
#     continuation lines, sub-bullets and indented code are part of it.
#   - Its marker is one of, anywhere in that text:
#       'Check: <path>' (one or more), each path relative to the root,
#         optionally in backticks, ending at a blank, ',', ';', ')' or a
#         sentence's closing '.', and naming an existing file inside the
#         repository (a script, a policy, a workflow);
#       'Held at review.' (capital H, with its period).
#     'checklist:' or a lower-case 'held at review' in prose is not a marker,
#     nor 'Held at review' without its period, nor a 'Check:' glued to a
#     longer word ('xCheck:', 'PreCheck:').
#   - A Check: path names a check: it lies under scripts/, policies/, test/
#     or .github/workflows/, or is chart/chart.schema.yaml or
#     catalogue-policy.yaml. Any other existing file (docs/CONVENTIONS.md,
#     README.md) is refused as 'Check: <path> is not a check (scripts/,
#     policies/, test/, .github/workflows/)', so a rule cannot name itself.
#   - Refused, each by file:line of the rule's bullet line (one line each,
#     exit 1): no marker; a Check: naming no file in the repository (missing,
#     a directory, outside the root, absolute, or no path at all); both
#     markers in one rule. A CONVENTIONS.md with no rules after the first
#     '## ' heading is refused too ('no rules found', exit 1).
#   - Exit 2 on usage: more than one argument, or a root without
#     docs/CONVENTIONS.md. With no argument the root is the script's parent.
#
# Every fixture is a sandbox root; the last case reads the real
# docs/CONVENTIONS.md, which is marked and must pass.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-conventions.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do grep -qF -- "$n" <<<"$out" || { fail "$name" "missing '$n'" "$out"; return; }; done
  pass "$name"; }
NONE='rule has neither Check: <path> nor Held at review (Req 7.4)'

# A fully marked CONVENTIONS.md in a sandbox repository, with the files its
# markers name. The repository is $SB/repo, so $SB/outside.sh lies outside it.
fresh() {
  SB=$(mktemp -d); R="$SB/repo"
  mkdir -p "$R/docs" "$R/scripts" "$R/policies" "$R/.github/workflows"
  : > "$R/scripts/lint-pins.sh"; : > "$R/scripts/check-pr-body.sh"
  : > "$R/policies/require-nonroot.yaml"; : > "$R/.github/workflows/validate.yml"
  : > "$SB/outside.sh"
  cat > "$R/docs/CONVENTIONS.md" <<'DOC'
# Conventions

Rules for every definition, chart, and PR. CI enforces what it can; reviewers
hold the rest, and a rule naming no check is held at review.

## Naming (Req 2.3)

- Images carry the upstream semver in their tag. Check: scripts/lint-pins.sh
  - Example: ghcr.io/acme/app:1.0.0-alpine3.23
  - The semver has no v prefix
- Charts live in chart/<name>/, with the release name dhc-<name>.
  Held at review.

## Policy gate (Req 4.6)

Rendered manifests of every chart are evaluated by the Kyverno policies.

- Pods run as non-root (Check: `policies/require-nonroot.yaml`).
- Writable paths get one emptyDir each, commented with why:

  ```yaml
  - name: tmp
  ```

  Check: .github/workflows/validate.yml.

## Pull requests (Req 7)

- One logical change per PR. Held at review.
- The PR body opens with a TL;DR. Check: scripts/check-pr-body.sh, Check: .github/workflows/validate.yml
DOC
}
doc() { echo "$R/docs/CONVENTIONS.md"; }
lineof() { grep -nF -- "$1" "$(doc)" | head -1 | cut -d: -f1; }
# swap <old> <new>: replace one literal text in the fixture (python, so no sed quoting)
swap() { python3 - "$(doc)" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1:]
s = open(p).read()
assert s.count(old) == 1, f"fixture text {old!r} found {s.count(old)} times"
open(p, "w").write(s.replace(old, new))
PY
}
run() { OUT=$(timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?; }
refused() { # name, bullet text, wanted substrings...: exit 1 and the rule named by file:line
  local name="$1" L; L=$(lineof "$2"); shift 2
  run; expect "$name" 1 "$RC" "$OUT" "docs/CONVENTIONS.md:$L: " "$@"
}

# 1: the fully marked fixture passes
fresh; run
expect "a fully marked CONVENTIONS.md passes" 0 "$RC" "$OUT"
grep -qE '::error|rule has' <<<"$OUT" && fail "a fully marked CONVENTIONS.md refuses nothing" "$OUT" \
  || pass "a fully marked CONVENTIONS.md refuses nothing"

# 2: with no argument the root is the script's parent
fresh; cp "$LINT" "$R/scripts/lint-conventions.sh"
OUT=$(cd "$SB" && timeout 30 "$R/scripts/lint-conventions.sh" </dev/null 2>&1); RC=$?
expect "no argument reads the script's own repository" 0 "$RC" "$OUT"
swap 'One logical change per PR. Held at review.' 'One logical change per PR.'
OUT=$(cd "$SB" && timeout 30 "$R/scripts/lint-conventions.sh" </dev/null 2>&1); RC=$?
expect "no argument reads the script's own repository, and refuses in it" 1 "$RC" "$OUT" \
  "docs/CONVENTIONS.md:$(lineof 'One logical change per PR.'): $NONE"

# 3: a rule with no marker
fresh; swap 'One logical change per PR. Held at review.' 'One logical change per PR.'
refused "a rule with no marker fails by file:line" 'One logical change per PR.' "$NONE"

# 4: 'checklist:' is not a Check: marker
fresh; swap 'One logical change per PR. Held at review.' 'Review checklist: pins intact, conventions above.'
refused "'Review checklist:' is not a marker" 'Review checklist:' "$NONE"

# 5: lower-case 'held at review' in prose is not the marker
fresh; swap 'One logical change per PR. Held at review.' 'One logical change per PR; this rule is held at review by the maintainer.'
refused "lower-case 'held at review' in prose is not the marker" 'One logical change per PR;' "$NONE"

# 6: a marker in the paragraph after a rule does not mark it
fresh; swap $'- Charts live in chart/<name>/, with the release name dhc-<name>.\n  Held at review.' \
            $'- Charts live in chart/<name>/, with the release name dhc-<name>.\n\nHeld at review.'
refused "a marker in the next column-0 paragraph does not mark the rule" '- Charts live in' "$NONE"

# 7: a marker naming a path that does not exist
fresh; swap 'Check: scripts/lint-pins.sh' 'Check: scripts/lint-nope.sh'
refused "a Check: naming a missing file fails naming the path" '- Images carry' 'scripts/lint-nope.sh'
grep -qF "$NONE" <<<"$OUT" && fail "a missing path is not reported as no marker" "$OUT" || pass "a missing path is not reported as no marker"

# 8: a directory is not a check
fresh; swap 'Check: scripts/lint-pins.sh' 'Check: scripts'
refused "a Check: naming a directory fails" '- Images carry' 'scripts'

# 9: a path outside the repository, relative or absolute, names no file in it
fresh; swap 'Check: scripts/lint-pins.sh' 'Check: ../outside.sh'
refused "a Check: path leaving the repository fails" '- Images carry' '../outside.sh'
fresh; swap 'Check: scripts/lint-pins.sh' "Check: $SB/outside.sh"
refused "an absolute Check: path fails" '- Images carry' "$SB/outside.sh"

# 10: a Check: with no path
fresh; swap 'Check: scripts/lint-pins.sh' 'Check:'
refused "a Check: with no path fails" '- Images carry'

# 11: one good and one missing Check: fails naming the missing one
fresh; swap 'Check: scripts/check-pr-body.sh, Check: .github/workflows/validate.yml' 'Check: scripts/check-pr-body.sh, Check: .github/workflows/nope.yml'
L=$(lineof 'The PR body opens'); run
expect "one good and one missing Check: fails naming the missing one" 1 "$RC" "$OUT" \
  "docs/CONVENTIONS.md:$L: " ".github/workflows/nope.yml"
grep -qF 'scripts/check-pr-body.sh' <<<"$OUT" && fail "the existing path is not refused" "$OUT" || pass "the existing path is not refused"

# 12: both markers in one rule
fresh; swap 'One logical change per PR. Held at review.' 'One logical change per PR. Held at review. Check: scripts/lint-pins.sh'
refused "a rule with both markers fails" 'One logical change per PR.' 'both'

# 13: every violation is reported, one line each, in one run
fresh
swap 'One logical change per PR. Held at review.' 'One logical change per PR.'
swap 'Check: scripts/lint-pins.sh' 'Check: scripts/lint-nope.sh'
swap $'with the release name dhc-<name>.\n  Held at review.' $'with the release name dhc-<name>.\n  Held at review. Check: .github/workflows/validate.yml'
run
expect "three violations in one run fail" 1 "$RC" "$OUT" \
  "docs/CONVENTIONS.md:$(lineof 'One logical change per PR.'): $NONE" \
  "docs/CONVENTIONS.md:$(lineof '- Images carry'): " \
  "docs/CONVENTIONS.md:$(lineof '- Charts live in'): "
[ "$(grep -c 'docs/CONVENTIONS.md:[0-9]*: ' <<<"$OUT")" -eq 3 ] && pass "three violations: exactly three file:line refusals" \
  || fail "three violations: exactly three file:line refusals" "$OUT"

# 14: what is not a rule is not judged: an intro bullet, a sub-bullet, a
# column-0 bullet inside a fenced block, a table row, a paragraph
fresh
swap $'hold the rest, and a rule naming no check is held at review.\n' \
     $'hold the rest, and a rule naming no check is held at review.\n\n- An intro bullet, before the first section, with no marker.\n'
swap $'Rendered manifests of every chart are evaluated by the Kyverno policies.\n' \
     $'Rendered manifests of every chart are evaluated by the Kyverno policies.\n\n```yaml\n- a: list item in a fenced block at column 0\n```\n\n| Id | Step |\n|---|---|\n| M1 | - a table cell |\n\nA paragraph with no marker either.\n'
run
expect "an intro bullet, sub-bullets, a fenced column-0 bullet, a table and a paragraph are not rules" 0 "$RC" "$OUT"

# 16: 'Held at review' without its period is no marker (survivor C10)
fresh; swap 'One logical change per PR. Held at review.' 'One logical change per PR. Held at review'
refused "'Held at review' without its period is no marker" 'One logical change per PR.' "$NONE"

# 17: 'Check:' glued to a longer word is no marker (survivor C1)
fresh; swap 'Check: scripts/lint-pins.sh' 'xCheck: scripts/lint-pins.sh'
refused "'xCheck: <path>' is no marker" '- Images carry' "$NONE"
fresh; swap 'Check: scripts/lint-pins.sh' 'PreCheck: scripts/lint-pins.sh'
refused "'PreCheck: <path>' is no marker" '- Images carry' "$NONE"

# 18: a Check: path must name a check, not any existing file
notcheck() { echo "Check: $1 is not a check (scripts/, policies/, test/, .github/workflows/)"; }
fresh; swap 'Check: scripts/lint-pins.sh' 'Check: docs/CONVENTIONS.md'
refused "a rule naming CONVENTIONS.md itself fails" '- Images carry' "$(notcheck docs/CONVENTIONS.md)"
fresh; : > "$R/README.md"; swap 'Check: scripts/lint-pins.sh' 'Check: README.md'
refused "a Check: naming README.md fails" '- Images carry' "$(notcheck README.md)"
fresh; : > "$R/README.md"
swap 'Check: scripts/check-pr-body.sh, Check: .github/workflows/validate.yml' 'Check: scripts/check-pr-body.sh, Check: README.md'
refused "one check and one non-check path fails naming the non-check" 'The PR body opens' "$(notcheck README.md)"
grep -qF 'scripts/check-pr-body.sh' <<<"$OUT" && fail "the check path beside a non-check is not refused" "$OUT" \
  || pass "the check path beside a non-check is not refused"
fresh; mkdir -p "$R/test/e2e" "$R/chart"; : > "$R/test/e2e/run.sh"; : > "$R/chart/chart.schema.yaml"; : > "$R/catalogue-policy.yaml"
swap 'Check: scripts/lint-pins.sh' 'Check: test/e2e/run.sh'
swap 'One logical change per PR. Held at review.' 'One logical change per PR. Check: chart/chart.schema.yaml'
swap 'Check: scripts/check-pr-body.sh, Check: .github/workflows/validate.yml' 'Check: catalogue-policy.yaml'
run
expect "test/, chart/chart.schema.yaml and catalogue-policy.yaml are checks" 0 "$RC" "$OUT"

# 19: a CONVENTIONS.md with no rules fails
fresh
printf '# Conventions\n\n- An intro bullet is not a rule.\n\n## Naming\n\nA paragraph, no bullet. Held at review.\n' > "$(doc)"
run
expect "a CONVENTIONS.md with no rules after the first ## heading fails" 1 "$RC" "$OUT" "no rules found"
printf '# Conventions\n\n- An intro bullet. Held at review.\n' > "$(doc)"
run
expect "a CONVENTIONS.md with no ## heading has no rules and fails" 1 "$RC" "$OUT" "no rules found"

# 20: the real docs/CONVENTIONS.md passes
OUT=$(timeout 30 "$LINT" "$(cd "$HERE/.." && pwd)" </dev/null 2>&1); RC=$?
expect "the real docs/CONVENTIONS.md passes" 0 "$RC" "$OUT"

# 15: usage errors exit 2
fresh
OUT=$(timeout 30 "$LINT" "$R" "$R" </dev/null 2>&1); RC=$?
expect "two arguments are a usage error" 2 "$RC" "$OUT"
rm "$(doc)"
OUT=$(timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?
expect "a root without docs/CONVENTIONS.md is a usage error" 2 "$RC" "$OUT" "docs/CONVENTIONS.md"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-conventions tests passed"
