#!/usr/bin/env bash
# Tests for scripts/lifecycle-apply.sh: applies the closes, reopens and
# relabels the issue lifecycle decided (Req 6.52, 6.53, 6.56, 6.57, 6.72).
# The logic lived as inline shell in rescan.yml's lifecycle_apply step.
#
# The script is given <dir> <commit>:
#   <dir>     holds actions.json (cmd/rescan-lifecycle) and labels.json
#             (scripts/triage-policy.sh resolved-labels);
#   <commit>  the full sha of the status branch commit that holds the
#             evidence files; empty when that commit failed.
# Its stdout is the three counts and nothing else: the workflow appends it to
# GITHUB_OUTPUT, which refuses other lines. Lines for a reader go to stderr.
#
# gh is stubbed on PATH. Every call is logged to $STUB_ARGV, one line per
# call, each argument shell-quoted (printf %q). The comment text an issue
# receives is written to $STUB_COMMENTS/<number>, whichever way it came:
# --comment on the close or reopen, or a 'gh issue comment' call with --body
# or --body-file. As with the real gh, close and reopen know no --body-file,
# and 'gh label create' fails on a label that exists ($STUB_LABEL_EXISTS)
# unless --force is given. A call that starts with a line of $STUB_FAILS fails
# with a message on stderr that names no issue, and has no effect.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
APPLY="$HERE/lifecycle-apply.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

COMMIT=0123456789abcdef0123456789abcdef01234567
SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
# A jq filter: gives each close and reopen its evidence file, named by its
# number and with the checksum $sha.
WITH_EVIDENCE='(.close[], .reopen[]) |= (.evidence_file = {path: "evidence/\(.number).json", sha256: $sha})'

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/comments" "$SB/lifecycle"
  cat > "$SB/bin/gh" <<'STUB'
#!/usr/bin/env bash
line=$(printf '%q ' "$@")
printf 'gh %s\n' "${line% }" >> "${STUB_ARGV}"
call="$1 ${2:-}"; subject=${3:-}
while IFS= read -r start; do
  if [[ "$* " == "$start "* ]]; then
    echo "HTTP 502: Bad Gateway (https://api.github.com/graphql)" >&2
    exit 1
  fi
done < "${STUB_FAILS}"
case "$call" in
  "label create")
    if [ "$subject" = "${STUB_LABEL_EXISTS}" ] && [[ " $* " != *" --force "* ]]; then
      echo "label with name \"$subject\" already exists; use --force to update its color and description" >&2
      exit 1
    fi ;;
  "issue close"|"issue reopen"|"issue comment")
    shift 3
    while [ $# -gt 0 ]; do
      case "$call $1" in
        "issue close --comment"|"issue reopen --comment"|"issue comment --body")
          printf '%s\n' "$2" >> "${STUB_COMMENTS}/$subject"; shift ;;
        "issue comment --body-file") cat -- "$2" >> "${STUB_COMMENTS}/$subject"; shift ;;
        *" --body-file") echo "unknown flag: --body-file" >&2; exit 1 ;;
      esac
      shift
    done ;;
esac
exit 0
STUB
  chmod +x "$SB/bin/gh"
  : > "$SB/argv"; : > "$SB/fails"
  DIR="$SB/lifecycle"
}
# run [<argument>...]: the script with these arguments, "$DIR" "$COMMIT" when
# none is given. VIA is an env command that changes the runner's variables.
VIA=(env)
run() {
  [ $# -gt 0 ] || set -- "$DIR" "$COMMIT"
  OUT=$(env -u GITHUB_OUTPUT PATH="$SB/bin:$PATH" STUB_ARGV="$SB/argv" STUB_COMMENTS="$SB/comments" \
    STUB_FAILS="$SB/fails" STUB_LABEL_EXISTS=resolved:fixed GH_TOKEN=test-token GITHUB_SERVER_URL=https://ghe.example \
    GITHUB_REPOSITORY=owner/repo \
    "${VIA[@]}" "$APPLY" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
# ops: the gh calls in order, one per line:
#   label NAME COLOR DESCRIPTION | close N | reopen N | edit N FLAG VALUE... |
#   other: <the call>
# A 'gh issue comment' call is left out: check_comment reads its text.
ops() {
  local line a i color desc
  while IFS= read -r line; do
    eval "a=($line)"
    case "${a[1]:-} ${a[2]:-}" in
      "label create")
        color=""; desc=""
        for ((i=4; i<${#a[@]}-1; i++)); do
          case "${a[i]}" in --color) color=${a[i+1]} ;; --description) desc=${a[i+1]} ;; esac
        done
        echo "label ${a[3]:-} $color $desc" ;;
      "issue close"|"issue reopen") echo "${a[2]} ${a[3]:-}" ;;
      "issue edit") echo "edit ${a[*]:3}" ;;
      "issue comment") ;;
      *) echo "other: $line" ;;
    esac
  done < "$SB/argv"
}
check_ops() { # <label> <want ops, one per line>
  local got; got=$(ops)
  [ "$got" = "$2" ] && pass "$1: gh calls in order" \
    || fail "$1: gh calls not as wanted" "want:" "$2" "got:" "$got" "rc=$RC" "stderr: $ERR"
}
check_no_gh() { # <label>: not even a call that ops leaves out
  [ ! -s "$SB/argv" ] && pass "$1: no gh call" || fail "$1: gh was called" "got:" "$(cat "$SB/argv")"
}
check_rc() { # <label> <want rc>
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "stdout: $OUT" "stderr: $ERR"
}
check_comment() { # <label> <issue> <want text>
  local got; got=$(cat "$SB/comments/$2" 2>/dev/null)
  [ "$got" = "$3" ] && pass "$1: the comment on #$2 reaches gh whole" \
    || fail "$1: the comment on #$2 is not the one wanted" "want:" "$3" "got:" "$got"
}
check_linked() { # <label> <issue> <the decided comment>: it ends with the link WITH_EVIDENCE leads to
  check_comment "$1" "$2" "$3"$'\n\n'"Whole evidence: [evidence/$2.json](https://ghe.example/owner/repo/blob/$COMMIT/evidence/$2.json), SHA-256 \`$SHA\`"
}
check_no_comment() { # <label> <issue>
  [ ! -e "$SB/comments/$2" ] && pass "$1: no comment on #$2" \
    || fail "$1: #$2 got a comment" "got:" "$(cat "$SB/comments/$2")"
}
check_prints() { # <label> <whole stderr line>
  grep -qxF -- "$2" <<<"$ERR" && pass "$1: stderr says '$2'" \
    || fail "$1: no line '$2' on stderr" "stdout: $OUT" "stderr: $ERR"
}
check_error() { # <label> <issue> <what failed, an extended regex>
  grep -E '^::error::lifecycle-apply: ' <<<"$ERR" | grep -w -- "$2" | grep -qE -- "$3" \
    && pass "$1: an error line names #$2 and what failed ($3)" \
    || fail "$1: no '::error::lifecycle-apply: ' line names #$2 and what failed ($3)" "stderr: $ERR"
}
check_not_applied() { # <label> <issue> <close|reopen|relabel>: one line holds all three
  grep -E '^::error::lifecycle-apply: ' <<<"$ERR" | grep -w -- "$2" | grep -w -- "$3" | grep -qF "not applied" \
    && pass "$1: an error line says the $3 of #$2 is not applied" \
    || fail "$1: no '::error::lifecycle-apply: ' line says the $3 of #$2 is not applied" "stderr: $ERR"
}
check_no_error() { # <label> <issue>
  ! grep '^::error::' <<<"$ERR" | grep -qw -- "$2" && pass "$1: no error line names #$2" \
    || fail "$1: an error line names #$2, on which nothing failed" "stderr: $ERR"
}
check_stdout() { # <label> <the whole stdout>
  [ "$OUT" = "$2" ] && pass "$1: stdout is exactly $(paste -sd, - <<<"$2")" \
    || fail "$1: stdout is not exactly the counts" "want:" "$2" "stdout: $OUT" "stderr: $ERR"
}

# 1: everything works: two closes (#547 sheds a stale label, #548 has none),
#    one reopen (#401), one relabel (#560), one kept (#570). The state changes
#    first and the label second; the reopen sheds its label first, so no open
#    issue wears a resolved label.
fresh
C547=$'Closing: \x60CVE-2026-1111\x60 is gone.\n\n- paid $5 for $HOME and $(id), "quoted", it\'s 100%s \\n\n- \x60sha256:aa\x60\n\nLabel: \x60resolved:fixed\x60'
C548=$'Closing: \x60CVE-2026-2222\x60 is covered.\n\nLabel: \x60resolved:not_affected\x60'
C401=$'Reopening: \x60CVE-2026-3333\x60 is back.\n\n- \x60$PATH\x60 in \x60sha256:bb\x60'
cat > "$DIR/labels.json" <<'JSON'
{"absent": {"color": "C5DEF5", "description": "in no report, no proof of a bump", "name": "resolved:absent"},
 "fixed": {"color": "0E8A16", "description": "the package version bumped", "name": "resolved:fixed"},
 "not_affected": {"color": "1D76DB", "description": "a statement covers it", "name": "resolved:not_affected"}}
JSON
jq -n --arg sha "$SHA" --arg c547 "$C547" --arg c548 "$C548" --arg c401 "$C401" '{
  close: [
    {number: 547, id: "CVE-2026-1111", label: "resolved:fixed", remove_labels: ["resolved:absent"], comment: $c547},
    {number: 548, id: "CVE-2026-2222", label: "resolved:not_affected", remove_labels: null, comment: $c548}],
  reopen: [{number: 401, id: "CVE-2026-3333", comment: $c401, remove_labels: ["resolved:absent"]}],
  relabel: [{number: 560, id: "CVE-2026-4444", remove_labels: ["resolved:fixed"], reason: "still reported"}],
  kept: [{number: 570, id: "CVE-2026-5555", reason: "reported in grafana"}],
  held: []} | '"$WITH_EVIDENCE" > "$DIR/actions.json"
run
check_rc "all works" 0
check_ops "all works" "label resolved:absent C5DEF5 in no report, no proof of a bump
label resolved:fixed 0E8A16 the package version bumped
label resolved:not_affected 1D76DB a statement covers it
close 547
edit 547 --remove-label resolved:absent
edit 547 --add-label resolved:fixed
close 548
edit 548 --add-label resolved:not_affected
edit 401 --remove-label resolved:absent
reopen 401
edit 560 --remove-label resolved:fixed"
check_linked "all works" 547 "$C547"
check_linked "all works" 548 "$C548"
check_linked "all works" 401 "$C401"
check_prints "all works" "kept open #570 CVE-2026-5555: reported in grafana"
check_stdout "all works" $'closed=2\nreopened=1\nrelabelled=1'

# 2: gh fails on some issues: each is named and the others are still applied.
#    #601 cannot be closed, so its labels stay as they are; #602 is closed but
#    gets no label; #611 keeps its label, so it is not reopened; #612 loses its
#    label but cannot be reopened; #621 keeps its label. #603, #613 and #622
#    come after a failure and are applied whole, so only they are counted.
fresh
echo '{}' > "$DIR/labels.json"
jq -n --arg sha "$SHA" '{
  close: [
    {number: 601, id: "CVE-2026-6001", label: "resolved:fixed", remove_labels: ["resolved:absent"], comment: "Closing 1"},
    {number: 602, id: "CVE-2026-6002", label: "resolved:fixed", remove_labels: null, comment: "Closing 2"},
    {number: 603, id: "CVE-2026-6003", label: "resolved:fixed", remove_labels: ["resolved:absent"], comment: "Closing 3"}],
  reopen: [
    {number: 611, id: "CVE-2026-6011", comment: "Reopening 1", remove_labels: ["resolved:absent"]},
    {number: 612, id: "CVE-2026-6012", comment: "Reopening 2", remove_labels: ["resolved:absent"]},
    {number: 613, id: "CVE-2026-6013", comment: "Reopening 3", remove_labels: ["resolved:absent"]}],
  relabel: [
    {number: 621, id: "CVE-2026-6021", remove_labels: ["resolved:fixed"], reason: "still reported"},
    {number: 622, id: "CVE-2026-6022", remove_labels: ["resolved:fixed"], reason: "still reported"}],
  kept: [], held: []} | '"$WITH_EVIDENCE" > "$DIR/actions.json"
cat > "$SB/fails" <<'FAILS'
issue close 601
issue edit 602 --add-label
issue edit 611 --remove-label
issue reopen 612
issue edit 621 --remove-label
FAILS
run
check_rc "gh fails on some" 1
check_ops "gh fails on some" "close 601
close 602
edit 602 --add-label resolved:fixed
close 603
edit 603 --remove-label resolved:absent
edit 603 --add-label resolved:fixed
edit 611 --remove-label resolved:absent
edit 612 --remove-label resolved:absent
reopen 612
edit 613 --remove-label resolved:absent
reopen 613
edit 621 --remove-label resolved:fixed
edit 622 --remove-label resolved:fixed"
check_error "gh fails on some" 601 "close"
check_error "gh fails on some" 602 "label"
check_error "gh fails on some" 611 "reopen|label"
check_error "gh fails on some" 612 "reopen"
check_error "gh fails on some" 621 "label"
for n in 603 613 622; do check_no_error "gh fails on some" "$n"; done
check_stdout "gh fails on some" $'closed=1\nreopened=1\nrelabelled=1'

# 3: a comment links its evidence file at the commit that holds it (Req 6.72):
#    the decided comment unchanged, a blank line, the link and the checksum. The
#    close's comment ends with a newline, as rescan-lifecycle writes it, the
#    reopen's does not: one blank line either way. An action whose evidence file
#    is missing (#701, #711) or has an empty path (#702, #712) or checksum
#    (#703, #713) is named and gh is not asked to change its issue; #547 and
#    #401 come after them and are applied.
fresh
echo '{}' > "$DIR/labels.json"
C547=$'Closing: \x60a & b\x60 costs $5, not $HOME && $(id).\n\nLabel: \x60resolved:fixed\x60'
C401=$'Reopening: \x60CVE-2026-3333\x60 & \x60$PATH\x60 are back.'
SHA547=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
SHA401=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210
jq -n --arg c547 "$C547"$'\n' --arg c401 "$C401" --arg s547 "$SHA547" --arg s401 "$SHA401" '
  def unlinked($n): {number: $n, id: "CVE-2026-7000", label: "resolved:fixed", remove_labels: ["resolved:absent"], comment: "Not linked"};
  def unlinkable($n): [unlinked($n),
    unlinked($n + 1) + {evidence_file: {path: "", sha256: $s547}},
    unlinked($n + 2) + {evidence_file: {path: "evidence/\($n + 2).json", sha256: ""}}];
  {close: (unlinkable(701) + [{number: 547, id: "CVE-2026-1111", label: "resolved:fixed", remove_labels: null, comment: $c547,
     evidence_file: {path: "evidence/547.json", sha256: $s547}}]),
   reopen: (unlinkable(711) + [{number: 401, id: "CVE-2026-3333", remove_labels: ["resolved:fixed"], comment: $c401,
     evidence_file: {path: "evidence/401.json", sha256: $s401}}]),
   relabel: [], kept: [], held: []}' > "$DIR/actions.json"
run
check_rc "evidence linked" 1
check_ops "evidence linked" "close 547
edit 547 --add-label resolved:fixed
edit 401 --remove-label resolved:fixed
reopen 401"
check_comment "evidence linked" 547 "$C547

Whole evidence: [evidence/547.json](https://ghe.example/owner/repo/blob/$COMMIT/evidence/547.json), SHA-256 \`$SHA547\`"
check_comment "evidence linked" 401 "$C401

Whole evidence: [evidence/401.json](https://ghe.example/owner/repo/blob/$COMMIT/evidence/401.json), SHA-256 \`$SHA401\`"
for n in 701 702 703 711 712 713; do
  check_error "evidence linked" "$n" "evidence"
  check_no_comment "evidence linked" "$n"
done
for n in 547 401; do check_no_error "evidence linked" "$n"; done
check_stdout "evidence linked" $'closed=1\nreopened=1\nrelabelled=0'

# decided: a label, two closes, two reopens, two relabels and a kept issue.
decided() {
  echo '{"fixed": {"color": "0E8A16", "description": "the package version bumped", "name": "resolved:fixed"}}' > "$DIR/labels.json"
  jq -n --arg sha "$SHA" '
    def issue($n): {number: $n, id: "CVE-2026-8000", remove_labels: ["resolved:absent"]};
    {close: [801, 802 | issue(.) + {label: "resolved:fixed", comment: "Gone"}],
     reopen: [811, 812 | issue(.) + {comment: "Back"}],
     relabel: [821, 822 | issue(.) + {reason: "still reported"}],
     kept: [{number: 830, id: "CVE-2026-8030", reason: "reported in grafana"}],
     held: []} | '"$WITH_EVIDENCE" > "$DIR/actions.json"
}

# 4: the commit of the status data failed, so <commit> is empty and there is
#    nothing to link (Req 6.72): gh is not called, not even for a label, and
#    each decided close, reopen and relabel is named as not applied. With
#    nothing decided there is nothing to name and the run passes: the failed
#    commit is already red in its own job.
fresh; decided
run "$DIR" ""
check_rc "no commit" 1
check_no_gh "no commit"
for n in 801 802; do check_not_applied "no commit" "$n" close; done
for n in 811 812; do check_not_applied "no commit" "$n" reopen; done
for n in 821 822; do check_not_applied "no commit" "$n" relabel; done
check_no_error "no commit" 830
check_prints "no commit" "kept open #830 CVE-2026-8030: reported in grafana"
check_stdout "no commit" $'closed=0\nreopened=0\nrelabelled=0'
jq '.close = [] | .reopen = [] | .relabel = []' "$DIR/actions.json" > "$SB/none.json"
mv "$SB/none.json" "$DIR/actions.json"; : > "$SB/argv"
run "$DIR" ""
check_rc "no commit, nothing decided" 0
check_no_gh "no commit, nothing decided"
check_prints "no commit, nothing decided" "kept open #830 CVE-2026-8030: reported in grafana"
check_stdout "no commit, nothing decided" $'closed=0\nreopened=0\nrelabelled=0'

# 5: what is refused before gh is asked: a commit that is not a full sha, a
#    runner variable that is unset or empty, and a missing second argument,
#    which is a wrong call and not a failed commit.
for bad in main "${COMMIT%?}" "${COMMIT}0" "${COMMIT%?}g" "${COMMIT^^}"; do
  fresh; decided
  run "$DIR" "$bad"
  check_rc "commit '$bad'" 2
  check_no_gh "commit '$bad'"
done
for var in GITHUB_SERVER_URL GITHUB_REPOSITORY; do
  fresh; decided
  VIA=(env -u "$var"); run
  check_rc "$var unset" 1
  check_no_gh "$var unset"
  fresh; decided
  VIA=(env "$var="); run
  check_rc "$var empty" 1
  check_no_gh "$var empty"
done
VIA=(env)
fresh; decided
run "$DIR"
check_rc "one argument" 2
check_no_gh "one argument"
check_prints "one argument" "::error::lifecycle-apply: usage: lifecycle-apply.sh <dir> <commit>"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lifecycle-apply tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
