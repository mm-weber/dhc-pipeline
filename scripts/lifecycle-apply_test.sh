#!/usr/bin/env bash
# Tests for scripts/lifecycle-apply.sh: applies the closes, reopens and
# relabels the issue lifecycle decided (Req 6.52, 6.53, 6.56, 6.57, 6.72).
# The logic lived as inline shell in rescan.yml's lifecycle_apply step.
#
# The script is given <dir> <commit>:
#   <dir>     holds actions.json (cmd/rescan-lifecycle) and labels.json
#             (scripts/triage-policy.sh resolved-labels);
#   <commit>  the full sha of the status branch commit that holds the
#             evidence files.
# Its stdout is the three counts and nothing else: the workflow appends it to
# GITHUB_OUTPUT, which refuses other lines. Lines for a reader go to stderr.
#
# gh is stubbed on PATH. Every call is logged to $STUB_ARGV, one line per
# call, each argument shell-quoted (printf %q). The comment text an issue
# receives is written to $STUB_COMMENTS/<number>, whichever way it came:
# --comment on the close or reopen, or a 'gh issue comment' call with --body
# or --body-file. As with the real gh, close and reopen know no --body-file,
# and 'gh label create' fails on a label that exists ($STUB_LABEL_EXISTS)
# unless --force is given.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
APPLY="$HERE/lifecycle-apply.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

COMMIT=0123456789abcdef0123456789abcdef01234567

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/comments" "$SB/lifecycle"
  cat > "$SB/bin/gh" <<'STUB'
#!/usr/bin/env bash
line=$(printf '%q ' "$@")
printf 'gh %s\n' "${line% }" >> "${STUB_ARGV}"
call="$1 ${2:-}"; subject=${3:-}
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
  : > "$SB/argv"
  DIR="$SB/lifecycle"
}
run() {
  OUT=$(env -u GITHUB_OUTPUT PATH="$SB/bin:$PATH" STUB_ARGV="$SB/argv" STUB_COMMENTS="$SB/comments" \
    STUB_LABEL_EXISTS=resolved:fixed GH_TOKEN=test-token GITHUB_SERVER_URL=https://github.com \
    GITHUB_REPOSITORY=mm-weber/dhc-pipeline \
    "$APPLY" "$DIR" "$COMMIT" 2>"$SB/stderr"); RC=$?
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
check_rc() { # <label> <want rc>
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "stdout: $OUT" "stderr: $ERR"
}
check_comment() { # <label> <issue> <want text>
  local got; got=$(cat "$SB/comments/$2" 2>/dev/null)
  [ "$got" = "$3" ] && pass "$1: the comment on #$2 reaches gh whole" \
    || fail "$1: the comment on #$2 is not the decided one" "want:" "$3" "got:" "$got"
}
check_prints() { # <label> <whole stderr line>
  grep -qxF -- "$2" <<<"$ERR" && pass "$1: stderr says '$2'" \
    || fail "$1: no line '$2' on stderr" "stdout: $OUT" "stderr: $ERR"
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
jq -n --arg c547 "$C547" --arg c548 "$C548" --arg c401 "$C401" '{
  close: [
    {number: 547, id: "CVE-2026-1111", label: "resolved:fixed", remove_labels: ["resolved:absent"], comment: $c547},
    {number: 548, id: "CVE-2026-2222", label: "resolved:not_affected", remove_labels: null, comment: $c548}],
  reopen: [{number: 401, id: "CVE-2026-3333", comment: $c401, remove_labels: ["resolved:absent"]}],
  relabel: [{number: 560, id: "CVE-2026-4444", remove_labels: ["resolved:fixed"], reason: "still reported"}],
  kept: [{number: 570, id: "CVE-2026-5555", reason: "reported in grafana"}],
  held: []}' > "$DIR/actions.json"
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
check_comment "all works" 547 "$C547"
check_comment "all works" 548 "$C548"
check_comment "all works" 401 "$C401"
check_prints "all works" "kept open #570 CVE-2026-5555: reported in grafana"
check_stdout "all works" $'closed=2\nreopened=1\nrelabelled=1'

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lifecycle-apply tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
