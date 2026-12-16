#!/usr/bin/env bash
# Tests for scripts/status-publish.sh: the rescan's publish of the
# "Catalogue status" issue (F72, Req 6.47, 6.66, 6.67; review of PR B,
# finding 3). The logic lived as inline shell in rescan.yml's status_publish
# step, held only by a shape lint, and every workflow mutant survived (for
# example: not closing the rolled-over issue left #151 open a day; new=${url}
# commented "continued in #https://..." after the create).
#
# The script is given <answer-file> <body-file> <month> <previous-body-file>:
#   <answer-file>         the lookup's whole output (scripts/status-issue.sh):
#                         first line 'current N', 'rollover M' or 'none', then
#                         'close K' and 'legacy K' lines;
#   <body-file>           the new status body (rescan-status's issue.md);
#   <month>               YYYY-MM, the month of the run;
#   <previous-body-file>  the body the lookup wrote for N or M (previous.md):
#                         on 'rollover M', M is the legacy issue when this
#                         body carries no month marker.
# (The fourth argument is this suite's reading of "M has no month marker in
# the body file of the previous status"; the task named three arguments.)
#
# gh is stubbed on PATH. Every call is logged to $STUB_ARGV, one line per
# call, each argument shell-quoted (printf %q). 'gh issue create' prints
# $STUB_CREATE_OUT (a new issue's URL by default), 'gh issue edit' prints the
# issue's URL, as gh does. A call whose logged line matches the extended
# regex $STUB_FAIL_ON fails (exit 1, an HTTP error on stderr). The label
# call ('gh label create status ...') may or may not be made; the order checks
# read only the 'gh issue' calls.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PUBLISH="$HERE/status-publish.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

REPO_URL="https://github.com/mm-weber/dhc-pipeline"
MONTH=2026-12
TODAY=2026-12-05
LEGACY_TITLE="Catalogue status (legacy, to $TODAY)"
MARKED_LEGACY=$'<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-01 |'
MARKED_NOV=$'<!-- catalogue-status -->\n<!-- catalogue-status-month: 2026-11 -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-29 |'

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin"
  cat > "$SB/bin/gh" <<'STUB'
#!/usr/bin/env bash
line=$(printf '%q ' "$@")
printf 'gh %s\n' "${line% }" >> "${STUB_ARGV}"
if [ -n "${STUB_FAIL_ON:-}" ] && grep -Eq -- "$STUB_FAIL_ON" <<<"gh ${line% }"; then
  echo "HTTP 502: Bad Gateway" >&2
  exit 1
fi
case "$1 ${2:-}" in
  "issue create") printf '%s\n' "${STUB_CREATE_OUT}" ;;
  "issue edit") printf '%s/issues/%s\n' "${STUB_REPO_URL}" "$3" ;;
esac
exit 0
STUB
  chmod +x "$SB/bin/gh"
  : > "$SB/argv"
  ANSWER="$SB/answer"
  BODY="$SB/issue.md"
  PREV="$SB/previous.md"
  printf '%s\n' '<!-- catalogue-status -->' '<!-- catalogue-status-month: 2026-12 -->' '## Catalogue status' > "$BODY"
  : > "$PREV"
  CREATE_OUT="$REPO_URL/issues/478"
  FAIL_ON=""
}
answer() { printf '%s\n' "$@" > "$ANSWER"; }
run() { # [args...]; default: the four files and $MONTH
  [ $# -gt 0 ] || set -- "$ANSWER" "$BODY" "$MONTH" "$PREV"
  OUT=$(env -u GITHUB_OUTPUT PATH="$SB/bin:$PATH" STUB_ARGV="$SB/argv" STUB_REPO_URL="$REPO_URL" \
    STUB_CREATE_OUT="$CREATE_OUT" STUB_FAIL_ON="$FAIL_ON" DHC_TODAY="$TODAY" GH_TOKEN=test-token \
    GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=mm-weber/dhc-pipeline \
    "$PUBLISH" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }
# ops: the 'gh issue' calls as one word sequence, one call per line:
#   create | edit N (a --body-file edit) | retitle N (a --title edit) |
#   comment N | close N | other: <the call>
ops() {
  local line a i n kind
  while IFS= read -r line; do
    eval "a=($line)"
    [ "${a[1]:-}" = issue ] || continue
    n=""; for ((i=3; i<${#a[@]}; i++)); do [[ "${a[i]}" =~ ^[0-9]+$ ]] && { n=${a[i]}; break; }; done
    [[ "${a[3]:-}" =~ ^[0-9]+$ ]] && n=${a[3]}
    case "${a[2]:-}" in
      create) echo create ;;
      edit)
        kind=edit
        for ((i=3; i<${#a[@]}; i++)); do [ "${a[i]}" = --title ] && kind=retitle; done
        echo "$kind $n" ;;
      comment|close) echo "${a[2]} $n" ;;
      *) echo "other: $line" ;;
    esac
  done < "$SB/argv"
}
# argof <op word> <number or ''> <flag>: the value of <flag> in the first
# matching 'gh issue' call (create takes no number)
argof() {
  local line a i
  while IFS= read -r line; do
    eval "a=($line)"
    [ "${a[1]:-}" = issue ] && [ "${a[2]:-}" = "$1" ] || continue
    [ -z "$2" ] || [ "${a[3]:-}" = "$2" ] || continue
    for ((i=3; i<${#a[@]}-1; i++)); do [ "${a[i]}" = "$3" ] && { printf '%s' "${a[i+1]}"; return 0; }; done
  done < "$SB/argv"
  return 1
}
check_ops() { # <label> <want ops, one per line>
  local got; got=$(ops)
  [ "$got" = "$2" ] && pass "$1: gh issue calls in order: $(paste -sd, - <<<"$2")" \
    || fail "$1: gh issue calls not as wanted" "want:" "$2" "got:" "$got" "rc=$RC" "stderr: $ERR"
}
check_rc() { # <label> <want rc>
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "stdout: $OUT" "stderr: $ERR"
}
check_url() { # <label> <issue number>
  grep -qxF "url=$REPO_URL/issues/$2" <<<"$OUT" && pass "$1: prints url=$REPO_URL/issues/$2" \
    || fail "$1: no line url=$REPO_URL/issues/$2 on stdout" "stdout: $OUT" "stderr: $ERR"
}
check_comment() { # <label> <issue> <new>
  local got; got=$(argof comment "$2" --body)
  [ "$got" = "Closed at the monthly rollover; continued in #$3" ] \
    && pass "$1: the note on #$2 says it continues in #$3" \
    || fail "$1: the note on #$2 is not the rollover note" "want: Closed at the monthly rollover; continued in #$3" "got: $got"
}
check_retitle() { # <label> <issue>
  local got; got=$(argof edit "$2" --title)
  [ "$got" = "$LEGACY_TITLE" ] && pass "$1: #$2 retitled '$LEGACY_TITLE'" \
    || fail "$1: #$2 not retitled '$LEGACY_TITLE'" "got: $got"
}
check_names() { # <label> <fixed text the stderr must hold>
  grep -qF -- "$2" <<<"$ERR" && pass "$1: stderr names $2" \
    || fail "$1: stderr does not name $2" "stderr: $ERR"
}

# 1: day 1 of a month, rolling over from the legacy issue (#151, its body has
#    no month marker; the lookup gives no legacy line for the answer itself):
#    'rollover 151'. The month's issue is created first, titled 'Catalogue
#    status 2026-12', label status, the new body; gh prints its URL
#    (.../issues/478). Then #151 gets the note 'continued in #478', the legacy
#    title, and is closed, in that order. url= names #478.
fresh
answer "rollover 151"
printf '%s\n' "$MARKED_LEGACY" > "$PREV"
run
check_rc "day 1, rollover from the legacy issue" 0
check_ops "day 1, rollover from the legacy issue" $'create\ncomment 151\nretitle 151\nclose 151'
[ "$(argof create "" --title)" = "Catalogue status 2026-12" ] && [ "$(argof create "" --label)" = status ] \
  && [ "$(argof create "" --body-file)" = "$BODY" ] \
  && pass "day 1, rollover from the legacy issue: created as 'Catalogue status 2026-12', label status, the new body" \
  || fail "day 1, rollover from the legacy issue: the create call is not titled, labelled and bodied as wanted" "$(cat "$SB/argv")"
check_comment "day 1, rollover from the legacy issue" 151 478
check_retitle "day 1, rollover from the legacy issue" 151
check_url "day 1, rollover from the legacy issue" 478

# 2: day 2 after a failed retitle on day 1 (the partial-failure repair): #477
#    is December's issue, #151 still open under its old title. The lookup
#    answers 'current 477', 'close 151', 'legacy 151'. #477's body is edited,
#    then #151 gets the note 'continued in #477', the legacy title, and is
#    closed. Nothing is created. url= names #477.
fresh
answer "current 477" "close 151" "legacy 151"
printf '%s\n' '<!-- catalogue-status -->' '<!-- catalogue-status-month: 2026-12 -->' > "$PREV"
run
check_rc "day 2, repair after a failed retitle" 0
check_ops "day 2, repair after a failed retitle" $'edit 477\ncomment 151\nretitle 151\nclose 151'
[ "$(argof edit 477 --body-file)" = "$BODY" ] && pass "day 2, repair after a failed retitle: #477 edited with the new body" \
  || fail "day 2, repair after a failed retitle: #477 not edited with --body-file $BODY" "$(cat "$SB/argv")"
check_comment "day 2, repair after a failed retitle" 151 477
check_retitle "day 2, repair after a failed retitle" 151
check_url "day 2, repair after a failed retitle" 477

# 3: a failed create changes nothing else: exit 1, stderr names the issue
#    'Catalogue status 2026-12', no comment, no retitle, no close, so the next
#    run rolls over again.
fresh
answer "rollover 151"
printf '%s\n' "$MARKED_LEGACY" > "$PREV"
FAIL_ON='^gh issue create '
run
check_rc "failed create" 1
check_ops "failed create" "create"
check_names "failed create" "Catalogue status 2026-12"

# 4: rollover from November's issue (#160, its body carries a month marker)
#    with the legacy #151 still open: 'rollover 160', 'close 151',
#    'legacy 151'. #160 gets the note and is closed under its own title (no
#    retitle); #151 gets the note, the legacy title, and is closed.
fresh
answer "rollover 160" "close 151" "legacy 151"
printf '%s\n' "$MARKED_NOV" > "$PREV"
run
check_rc "rollover from November with the legacy issue open" 0
check_ops "rollover from November with the legacy issue open" $'create\ncomment 160\nclose 160\ncomment 151\nretitle 151\nclose 151'
check_comment "rollover from November with the legacy issue open" 160 478
check_comment "rollover from November with the legacy issue open" 151 478

# 5: 'current N' with other month issues to close and no legacy line: each
#    is noted and closed, none retitled (#160 keeps 'Catalogue status 2026-11').
fresh
answer "current 477" "close 160"
printf '%s\n' '<!-- catalogue-status -->' '<!-- catalogue-status-month: 2026-12 -->' > "$PREV"
run
check_rc "current with November's issue to close" 0
check_ops "current with November's issue to close" $'edit 477\ncomment 160\nclose 160'

# 6: 'none', no status issue yet: the month's issue is created and nothing
#    else; url= names it.
fresh
answer "none"
run
check_rc "none" 0
check_ops "none" "create"
check_url "none" 478

# 7: 'current N' alone: the body is edited and nothing else.
fresh
answer "current 477"
printf '%s\n' '<!-- catalogue-status -->' '<!-- catalogue-status-month: 2026-12 -->' > "$PREV"
run
check_rc "current alone" 0
check_ops "current alone" "edit 477"
check_url "current alone" 477

# 8: every failure after the create exits 1 naming the issue, and the steps
#    after it on that issue are not taken (the next run's lookup lists it
#    again to close). Day 1 as in case 1, with (a) the note, (b) the retitle,
#    (c) the close on #151 failing.
fresh; answer "rollover 151"; printf '%s\n' "$MARKED_LEGACY" > "$PREV"
FAIL_ON='^gh issue comment 151 '
run
check_rc "the note on #151 fails" 1
check_ops "the note on #151 fails" $'create\ncomment 151'
check_names "the note on #151 fails" "#151"
fresh; answer "rollover 151"; printf '%s\n' "$MARKED_LEGACY" > "$PREV"
FAIL_ON='^gh issue edit 151 .*--title'
run
check_rc "the retitle of #151 fails" 1
check_ops "the retitle of #151 fails" $'create\ncomment 151\nretitle 151'
check_names "the retitle of #151 fails" "#151"
fresh; answer "rollover 151"; printf '%s\n' "$MARKED_LEGACY" > "$PREV"
FAIL_ON='^gh issue close 151'
run
check_rc "the close of #151 fails" 1
check_ops "the close of #151 fails" $'create\ncomment 151\nretitle 151\nclose 151'
check_names "the close of #151 fails" "#151"

# 9: a failed edit of 'current N' exits 1 naming #477 and closes nothing.
fresh
answer "current 477" "close 151" "legacy 151"
FAIL_ON='^gh issue edit 477 '
run
check_rc "the edit of #477 fails" 1
check_ops "the edit of #477 fails" "edit 477"
check_names "the edit of #477 fails" "#477"

# 10: the URL gh printed for the created issue ends in no number: exit 1
#     naming the URL, and no issue is noted, retitled or closed (a note
#     'continued in #https://...' is never written).
fresh
answer "rollover 151"
printf '%s\n' "$MARKED_LEGACY" > "$PREV"
CREATE_OUT="$REPO_URL/issues/"
run
check_rc "created issue URL without a number" 1
check_ops "created issue URL without a number" "create"

# 11: the month must be YYYY-MM (month 01 to 12): any other value fails by
#     name before gh is asked. Examples: 2026-1, 202612, 2026-12-05, 2026-13,
#     an empty string.
for bad in 2026-1 202612 2026-12-05 2026-13 ""; do
  fresh
  answer "none"
  run "$ANSWER" "$BODY" "$bad" "$PREV"
  [ "$RC" -ne 0 ] && [ "$(calls)" -eq 0 ] && grep -qF -- "'$bad'" <<<"$ERR" \
    && pass "month '$bad': refused naming it, gh not asked" \
    || fail "month '$bad': want a non-zero exit, '$bad' in quotes on stderr, no gh call" "rc=$RC" "stderr: $ERR" "gh calls: $(calls)"
done

# 12: an answer whose first line is none of 'current N', 'rollover M',
#     'none' publishes nothing on a guess: exit 1, gh not asked. Examples:
#     'current' without a number, 'curent 477', an empty answer file.
for bad in "current" "curent 477" ""; do
  fresh
  if [ -n "$bad" ]; then answer "$bad"; else : > "$ANSWER"; fi
  run
  [ "$RC" -eq 1 ] && [ "$(calls)" -eq 0 ] \
    && pass "answer '$bad': exit 1, gh not asked" \
    || fail "answer '$bad': want exit 1 and no gh call" "rc=$RC" "stderr: $ERR" "gh calls: $(cat "$SB/argv")"
done

# 13: gh reads its token from the environment only: no call passes a token
#     or logs in.
fresh
answer "rollover 151"
printf '%s\n' "$MARKED_LEGACY" > "$PREV"
run
! grep -Eq -- '(^gh auth |--token|test-token)' "$SB/argv" \
  && pass "token: no gh call carries a token or logs in" \
  || fail "token: a gh call carries a token or logs in" "$(cat "$SB/argv")"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all status-publish tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
