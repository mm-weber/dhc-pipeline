#!/usr/bin/env bash
# Tests for scripts/lint-vex-append.sh <base-root> [root]: a published VEX
# claim is never changed or dropped (Req 6.22, finding F23, the strict rule of
# the owner's decision of 2026-12-01: VEX is additive, a version bump appends a
# claim and leaves the old one as it is). The base-root holds triage/vex/ as the
# base of a pull request has it; root is the head. Both are built in a sandbox
# here.
#   A1 every claim of the base is in the head's file of the same name, as often
#      as in the base. A claim is one (statement, product): the vulnerability,
#      status, justification and own timestamp (as an instant, or that there
#      is none; the document's never counts), the
#      product with its version, its subcomponents as a set, and every other
#      field, status_notes and impact_statement included.
#   A2 a claim the base does not have carries an own timestamp later than those
#      it follows, its UTC day not later than tomorrow (DHC_TODAY is today).
#   A3 a claim about a repository the head's removed list names and no
#      definition of the head publishes may go.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-vex-append.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

export DHC_TODAY=2026-12-01 # today, for every case that does not set its own
VEX=triage/vex
ONE=one.openvex.json # two statements with their own timestamps, the first about two products
TWO=two.openvex.json # one statement about a versionless product, without its own timestamp (its document has one)
doc() { # <tree>: both files, the definitions and the policy
  local n
  mkdir -p "$SB/$1/$VEX"
  for n in app web; do
    mkdir -p "$SB/$1/image/$n"
    printf 'name: %s\nimage: ghcr.io/acme/imgs/%s\ntags:\n  - "1.0"\n  - "1.1"\n' "$n" "$n" > "$SB/$1/image/$n/image.yaml"
  done
  printf 'active_set:\n  - app\n  - web\n' > "$SB/$1/catalogue-policy.yaml"
  cat > "$SB/$1/$VEX/$ONE" <<'JSON'
{
  "@context": "https://openvex.dev/ns/v0.2.0", "@id": "https://openvex.dev/docs/one",
  "author": "triage", "version": 1, "timestamp": "2026-10-21T00:00:00Z",
  "statements": [
    {"vulnerability": {"name": "CVE-2026-1001"}, "status": "not_affected",
     "justification": "vulnerable_code_not_in_execute_path",
     "impact_statement": "not called", "status_notes": "measured on 1.0",
     "timestamp": "2026-10-21T00:00:00Z",
     "products": [
       {"@id": "pkg:oci/app@1.0?repository_url=ghcr.io%2Facme%2Fimgs%2Fapp",
        "subcomponents": [{"@id": "pkg:golang/example.com/a"}, {"@id": "pkg:golang/example.com/b"}]},
       {"@id": "pkg:oci/web@1.0?repository_url=ghcr.io%2Facme%2Fimgs%2Fweb",
        "subcomponents": [{"@id": "pkg:golang/example.com/a"}]}]},
    {"vulnerability": {"name": "CVE-2026-1002"}, "status": "fixed",
     "status_notes": "fixed in 1.0", "timestamp": "2026-11-02T00:00:00Z",
     "products": [
       {"@id": "pkg:oci/app@1.0?repository_url=ghcr.io%2Facme%2Fimgs%2Fapp",
        "subcomponents": [{"@id": "pkg:golang/example.com/a"}]}]}
  ]
}
JSON
  cat > "$SB/$1/$VEX/$TWO" <<'JSON'
{
  "@context": "https://openvex.dev/ns/v0.2.0", "@id": "https://openvex.dev/docs/two",
  "author": "triage", "version": 1, "timestamp": "2026-09-18T00:00:00Z",
  "statements": [
    {"vulnerability": {"name": "CVE-2026-2001"}, "status": "not_affected",
     "justification": "vulnerable_code_not_present", "status_notes": "holds at every version",
     "products": [
       {"@id": "pkg:oci/app?repository_url=ghcr.io%2Facme%2Fimgs%2Fapp",
        "subcomponents": [{"@id": "pkg:golang/example.com/c"}]}]}
  ]
}
JSON
}
fresh() { SB=$(mktemp -d); doc base; doc head; }
change() { # <tree> <file> <python>: run on the document d, its statements s and the first statement's first product p
  python3 - "$SB/$1/$VEX/$2" "$3" <<'PY'
import copy, json, sys
with open(sys.argv[1]) as f:
    d = json.load(f)
s = d["statements"]
p = s[0]["products"][0]
exec(sys.argv[2])
with open(sys.argv[1], "w") as f:
    json.dump(d, f, indent=1)
PY
}
run() { OUT=$("$LINT" "$SB/base" "$SB/head" 2>&1); RC=$?; }
passes() { # label; exit 0 and one summary line that is no error
  run
  [ "$RC" -eq 0 ] && [ -n "$OUT" ] && [ "$(wc -l <<<"$OUT")" -eq 1 ] && grep -q '^lint-vex-append: ' <<<"$OUT" && pass "$1" \
    || fail "$1" "want: exit 0 and one summary line of lint-vex-append" "exit=$RC" "got: $OUT"
}
refused() { # label, file, what, <CVE>=<product name>...
  # Exit 1; every ::error line is about the file and one of the claims, every
  # claim has a line naming its CVE, its product and what changed, and that
  # line says to append with a later timestamp. An empty <what> is a claim
  # that left: exactly one line per claim.
  # Names are looked for in the message, never in the file= part.
  local label="$1" file="$2" what="$3" c re all="" errors msgs mine; shift 3
  run
  if [ "$RC" -ne 1 ]; then fail "$label" "exit=$RC, want 1" "got: $OUT"; return; fi
  errors=$(grep '::error' <<<"$OUT")
  msgs=$(sed -n "s|^::error file=$VEX/$file::lint-vex-append: ||p" <<<"$errors")
  if [ -z "$msgs" ] || [ "$(wc -l <<<"$msgs")" -ne "$(wc -l <<<"$errors")" ]; then
    fail "$label" "want: every ::error line '::error file=$VEX/$file::lint-vex-append: ...'" "got: $OUT"; return
  fi
  if [ -z "$what" ] && [ "$(wc -l <<<"$msgs")" -ne $# ]; then fail "$label" "want: $# ::error line(s)" "got: $OUT"; return; fi
  for c in "$@"; do
    re="(^|[^0-9A-Z-])${c%%=*}([^0-9].*)?pkg:oci/${c#*=}([^a-z0-9-]|$)"
    all="$all${all:+|}$re"
    mine=$(grep -E -- "$re" <<<"$msgs" | grep -i 'append' | grep -i 'later timestamp')
    # the advice itself says timestamp, so it does not count as the named change
    if [ -z "$mine" ] || ! sed 's/later timestamp//g' <<<"$mine" | grep -qF -- "$what"; then
      fail "$label" "want: a line naming ${c%%=*}, pkg:oci/${c#*=} and '$what', saying to append a statement with a later timestamp" "got: $OUT"; return
    fi
  done
  if grep -qvE -- "$all" <<<"$msgs"; then fail "$label" "want: no line about another claim than $*" "got: $OUT"; return; fi
  pass "$label"
}
changed() { # label, file, "<what>...", <CVE>=<product name>...
  # Exit 1 and exactly one ::error line per claim, which says the claim is
  # changed and to append with a later timestamp. Of the four names below, the
  # list of what changed holds those of <what> and no other.
  local label="$1" file="$2" want="$3" c w line listed; shift 3
  run
  if [ "$RC" -ne 1 ] || [ "$(grep -c '::error' <<<"$OUT")" -ne $# ]; then fail "$label" "want: exit 1 and $# ::error line(s), naming $want" "exit=$RC" "got: $OUT"; return; fi
  for c in "$@"; do
    line=$(grep -E "^::error file=$VEX/$file::lint-vex-append: the claim ${c%%=*} about pkg:oci/${c#*=}[@?][^ ]* is changed \(" <<<"$OUT" | grep -i 'append' | grep -i 'later timestamp')
    listed="${line#* is changed (}"; listed="${listed%%);*}"
    if [ -z "$line" ]; then fail "$label" "want: a line '$VEX/$file ... the claim ${c%%=*} about pkg:oci/${c#*=}... is changed ($want)'" "got: $OUT"; return; fi
    for w in version status_notes impact_statement timestamp; do
      case " $want " in
        *" $w "*) grep -qF -- "$w" <<<"$listed" || { fail "$label" "want: $w named as changed" "got: $OUT"; return; } ;;
        *) ! grep -qF -- "$w" <<<"$listed" || { fail "$label" "want: $w not named as changed" "got: $OUT"; return; } ;;
      esac
    done
  done
  pass "$label"
}

# 1: A1, an unchanged tree passes, and so does one that only gained claims
#    with a later timestamp.
fresh; passes "unchanged tree"
fresh
change head "$ONE" 'n = copy.deepcopy(s[0]); n["status"] = "affected"; n.pop("justification"); n["timestamp"] = "2026-12-01T00:00:00Z"; s.append(n)'
passes "a statement appended with a later timestamp"
fresh; cp "$SB/head/$VEX/$ONE" "$SB/head/$VEX/three.openvex.json"
change head three.openvex.json 's[:] = s[:1]; s[0]["vulnerability"]["name"] = "CVE-2026-3001"; s[0]["timestamp"] = "2026-12-01T00:00:00Z"'
passes "a file added"

# 2: A1 is strict: the version value, status_notes and impact_statement are part
#    of the claim, of a statement about two products of both claims. A bump
#    appends a claim and leaves the old one as it is.
MOVE='p["@id"] = p["@id"].replace("@1.0", "@1.1")' # the version of the first claim on CVE-2026-1001
fresh; change head "$ONE" "$MOVE"; changed "version moved" "$ONE" version "CVE-2026-1001=app"
fresh; change head "$ONE" 'for q in s[0]["products"]: q["@id"] = q["@id"].replace("@1.0", "@1.1")'
changed "version of both products moved" "$ONE" version "CVE-2026-1001=app" "CVE-2026-1001=web"
for W in status_notes impact_statement; do
  fresh; change head "$ONE" "s[0]['$W'] = 'another text'"; changed "$W changed" "$ONE" "$W" "CVE-2026-1001=app" "CVE-2026-1001=web"
  fresh; change head "$ONE" "del s[0]['$W']"; changed "$W dropped" "$ONE" "$W" "CVE-2026-1001=app" "CVE-2026-1001=web"
done
fresh; change head "$ONE" 's[1]["impact_statement"] = "a text"'; changed "impact_statement added" "$ONE" impact_statement "CVE-2026-1002=app"
fresh; change head "$ONE" 's[0]["status_notes"] = "measured on 1.1"; del s[0]["impact_statement"], s[0]["products"][1]; '"$MOVE"
change base "$ONE" 'del s[0]["products"][1]'
changed "version moved, status_notes changed and impact_statement dropped" "$ONE" "version status_notes impact_statement" "CVE-2026-1001=app"
# a bump written over the old claim, with the timestamp of a new one
fresh; change head "$ONE" 's[1]["products"][0]["@id"] = s[1]["products"][0]["@id"].replace("@1.0", "@1.1"); s[1]["timestamp"] = "2026-12-01T00:00:00Z"'
changed "version and timestamp moved" "$ONE" "version timestamp" "CVE-2026-1002=app"
# the bump as it is written: the old statement stays, the new one has its own texts
BUMP='n = copy.deepcopy(s[0]); n["status_notes"] = "measured on 1.1"; n["impact_statement"] = "still not called"
for q in n["products"]: q["@id"] = q["@id"].replace("@1.0", "@1.1")
n["timestamp"] = "2026-12-01T00:00:00Z"'
fresh; change head "$ONE" "$BUMP
s.append(n)"; passes "a bump appended, the old claims unchanged"
change head "$ONE" "$MOVE"; changed "a bump appended, the version of an old claim moved as well" "$ONE" version "CVE-2026-1001=app"
fresh; change head "$ONE" "$BUMP
s.insert(0, n)"; passes "a bump in front of the old claims, unchanged"

# 3: A1, reordering, whitespace and another spelling of the same instant are
#    no change; neither is what the document's own dates say.
fresh
change head "$ONE" 's.reverse(); s[1]["products"].reverse(); s[1]["products"][1]["subcomponents"].reverse(); s[0] = dict(reversed(list(s[0].items())))'
passes "statements, products, subcomponents and keys reordered"
fresh; python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); open(sys.argv[1], "w").write(json.dumps(d, indent=7) + "\n\n")' "$SB/head/$VEX/$ONE"
passes "whitespace"
for T in 2026-10-21T02:00:00+02:00 2026-10-21T00:00:00.000000000Z 2026-10-21T00:00:00+00:00 2026-10-20T19:30:00-04:30; do
  fresh; change head "$ONE" "s[0]['timestamp'] = '$T'"; passes "the same instant written $T"
done
fresh; change head "$ONE" 'd["version"] = 2; d["last_updated"] = "2026-12-01T00:00:00Z"; d["timestamp"] = "2026-12-01T00:00:00Z"'
passes "the document's version and dates moved over statements with their own"

# 4: A1, a claim that leaves: a deleted file is one line naming every claim it
#    lost; a statement, or one product of two, is one line.
fresh; rm "$SB/head/$VEX/$ONE"; run
LINES=$(grep '::error' <<<"$OUT"); MSG="${LINES#"::error file=$VEX/$ONE::lint-vex-append: "}"
[ "$RC" -eq 1 ] && [ "$(wc -l <<<"$LINES")" -eq 1 ] && [ "$MSG" != "$LINES" ] \
  && grep -qE 'CVE-2026-1001([^0-9]|$)' <<<"$MSG" && grep -qE 'CVE-2026-1002([^0-9]|$)' <<<"$MSG" \
  && grep -qE 'pkg:oci/app([^a-z0-9-]|$)' <<<"$MSG" && grep -qE 'pkg:oci/web([^a-z0-9-]|$)' <<<"$MSG" \
  && pass "file deleted" \
  || fail "file deleted" "want: exit 1 and one line '::error file=$VEX/$ONE::lint-vex-append: ...' naming CVE-2026-1001, CVE-2026-1002, pkg:oci/app and pkg:oci/web" "exit=$RC" "got: $OUT"
fresh; rm -r "$SB/head/triage"; run
[ "$RC" -eq 1 ] && [ "$(grep -c '::error' <<<"$OUT")" -eq 2 ] \
  && grep -q "^::error file=$VEX/$ONE::lint-vex-append: " <<<"$OUT" && grep -q "^::error file=$VEX/$TWO::lint-vex-append: " <<<"$OUT" \
  && pass "the head has no triage/vex" \
  || fail "the head has no triage/vex" "want: exit 1 and one ::error line per file" "exit=$RC" "got: $OUT"
fresh; mv "$SB/head/$VEX/$TWO" "$SB/head/$VEX/renamed.openvex.json"; run
[ "$RC" -eq 1 ] && grep "^::error file=$VEX/$TWO::lint-vex-append: " <<<"$OUT" | grep -q 'CVE-2026-2001' && pass "file renamed" \
  || fail "file renamed" "want: exit 1 and a line for $VEX/$TWO naming CVE-2026-2001" "exit=$RC" "got: $OUT"
# compile-vex.sh compiles every *.json of the directory, whatever its ending
fresh; cp "$SB/base/$VEX/$TWO" "$SB/base/$VEX/plain.json"; run
[ "$RC" -eq 1 ] && grep "^::error file=$VEX/plain.json::lint-vex-append: " <<<"$OUT" | grep -q 'CVE-2026-2001' && pass "a plain .json file the compiler reads, deleted" \
  || fail "a plain .json file the compiler reads, deleted" "want: exit 1 and a line for $VEX/plain.json naming CVE-2026-2001" "exit=$RC" "got: $OUT"
fresh; change head "$ONE" 'del s[1]'; refused "statement removed" "$ONE" "" "CVE-2026-1002=app"
fresh; change head "$ONE" 'del s[0]'; refused "statement about two products removed" "$ONE" "" "CVE-2026-1001=app" "CVE-2026-1001=web"
fresh; change head "$ONE" 'del s[0]["products"][1]'; refused "one product of two removed" "$ONE" "" "CVE-2026-1001=web"

# 5: A1, a claim changed in place. The change is named.
fresh; change head "$ONE" 's[1]["status"] = "affected"'; refused "status flipped" "$ONE" status "CVE-2026-1002=app"
fresh; change head "$ONE" 's[0]["justification"] = "component_not_present"'
refused "justification changed" "$ONE" justification "CVE-2026-1001=app" "CVE-2026-1001=web"
fresh; change head "$ONE" 's[1]["timestamp"] = "2026-11-01T00:00:00Z"'; refused "timestamp changed" "$ONE" timestamp "CVE-2026-1002=app"
fresh; change head "$ONE" 's[1]["timestamp"] = "2026-11-02T00:00:00+02:00"'
refused "timestamp changed in its offset alone" "$ONE" timestamp "CVE-2026-1002=app"
fresh; change head "$ONE" 's[1]["vulnerability"]["name"] = "CVE-2026-9009"'; refused "vulnerability changed" "$ONE" "" "CVE-2026-1002=app"
fresh; change head "$ONE" 's[1]["vulnerability"]["aliases"] = ["GHSA-1"]'
refused "vulnerability alias added" "$ONE" vulnerability "CVE-2026-1002=app"
fresh; change head "$ONE" 'p["subcomponents"].append({"@id": "pkg:golang/example.com/z"})'
refused "subcomponent added" "$ONE" subcomponent "CVE-2026-1001=app"
fresh; change head "$ONE" 'del p["subcomponents"][1]'; refused "subcomponent removed" "$ONE" subcomponent "CVE-2026-1001=app"
fresh; change head "$ONE" 'p["@id"] = p["@id"].replace("@1.0", "")'; refused "version dropped" "$ONE" version "CVE-2026-1001=app"
fresh; change head "$TWO" 'p["@id"] = p["@id"].replace("app?", "app@1.0?")'; refused "version added" "$TWO" version "CVE-2026-2001=app"
fresh; change head "$ONE" 'p["@id"] = p["@id"].replace("imgs%2Fapp", "other%2Fapp")'; run
[ "$RC" -eq 1 ] && grep "^::error file=$VEX/$ONE::lint-vex-append: " <<<"$OUT" | grep 'CVE-2026-1001' | grep -qE 'imgs(%2F|/)app' && pass "repository_url changed" \
  || fail "repository_url changed" "want: exit 1 and a line for $VEX/$ONE naming CVE-2026-1001 and the product of imgs/app" "exit=$RC" "got: $OUT"
fresh; change head "$ONE" 's[1]["action_statement"] = "wait"'; refused "a statement field added" "$ONE" action_statement "CVE-2026-1002=app"
fresh; change head "$ONE" 'p["identifiers"] = {"cpe23": "cpe:2.3:a:x"}'; refused "a product field added" "$ONE" identifiers "CVE-2026-1001=app"

# 6: A1, as often as in the base: of two claims that differ in the version
#    alone, or in nothing, one may not go.
for V in 1.0 1.1; do
  fresh
  for T in base head; do change "$T" "$ONE" "n = copy.deepcopy(s[1]); n['products'][0]['@id'] = n['products'][0]['@id'].replace('@1.0', '@$V'); s.append(n)"; done
  passes "two identical claims kept, the second at $V"
  change head "$ONE" 'del s[2]'; refused "two identical claims, the second at $V, one gone" "$ONE" "" "CVE-2026-1002=app"
done
fresh; for T in base head; do change "$T" "$ONE" "n = copy.deepcopy(s[1]); n['products'][0]['@id'] = n['products'][0]['@id'].replace('@1.0', '@1.1'); s.append(n)"; done
change head "$ONE" 's[1], s[2] = s[2], s[1]'; passes "two claims that differ in the version alone, reordered"
change head "$ONE" 's[2]["products"][0]["@id"] = s[1]["products"][0]["@id"]'
changed "two claims that differ in the version alone end on one version" "$ONE" version "CVE-2026-1002=app"

# 7: a file that cannot be read as an OpenVEX document with a statements list
#    is never an empty one: exit 2 by name in the base, exit 1 by name in the
#    head, a new file included.
broken() { # <path> <kind>
  rm -f "$1"
  case "$2" in
    "not JSON") echo '{"statements": [' > "$1" ;;
    "a list") echo '[]' > "$1" ;;
    "no statements") echo '{"@id": "x"}' > "$1" ;;
    "statements no list") echo '{"statements": {}}' > "$1" ;;
    "a statement no map") echo '{"statements": ["x"]}' > "$1" ;;
    "a duplicate key") printf '{"statements": [%s], "statements": []}\n' '{"status": "fixed"}' > "$1" ;;
    "not UTF-8") printf '{"statements": [], "author": "\377"}\n' > "$1" ;;
    "a dangling symlink") ln -s nowhere.json "$1" ;;
  esac
}
for KIND in "not JSON" "a list" "no statements" "statements no list" "a statement no map" "a duplicate key" "not UTF-8" "a dangling symlink"; do
  fresh; broken "$SB/base/$VEX/$TWO" "$KIND"; run
  [ "$RC" -eq 2 ] && grep '^::error.*lint-vex-append' <<<"$OUT" | grep -qF "$VEX/$TWO" && ! grep -q Traceback <<<"$OUT" && pass "base file, $KIND: exit 2 by name" \
    || fail "base file, $KIND: exit 2 by name" "want: exit 2 and an ::error line of lint-vex-append naming $VEX/$TWO" "exit=$RC" "got: $OUT"
  for F in "$TWO" new.openvex.json; do
    fresh; broken "$SB/head/$VEX/$F" "$KIND"; run
    [ "$RC" -eq 1 ] && grep -q "^::error file=$VEX/$F::lint-vex-append: " <<<"$OUT" && ! grep -q Traceback <<<"$OUT" && pass "head file $F, $KIND: exit 1 by name" \
      || fail "head file $F, $KIND: exit 1 by name" "want: exit 1 and a line '::error file=$VEX/$F::lint-vex-append: ...'" "exit=$RC" "got: $OUT"
  done
done

# 8: the command line: no base-root, an empty one, one that does not exist and
#    a third argument are exit 2 by name; a base without triage/vex has no
#    claim to lose, which is one plain line and exit 0.
usage() { # label, arguments...
  local label="$1"; shift
  OUT=$("$LINT" "$@" 2>&1); RC=$?
  [ "$RC" -eq 2 ] && grep '^::error.*lint-vex-append' <<<"$OUT" | grep -q 'base-root' && pass "$label: exit 2 by name" \
    || fail "$label: exit 2 by name" "want: exit 2 and an ::error line of lint-vex-append naming base-root" "exit=$RC" "got: $OUT"
}
fresh
usage "no base-root argument"
usage "an empty base-root" ""
usage "three arguments" "$SB/base" "$SB/head" "$SB/head"
usage "a base-root that does not exist" "$SB/nowhere" "$SB/head"
fresh; rm -r "$SB/base/triage"; change head "$TWO" 's[0]["timestamp"] = d["timestamp"]'; passes "a base without triage/vex"

# 9: root is the repository the script lies in by default, whatever the
#    current directory.
own_root() { mkdir "$SB/head/scripts"; cp "$HERE/lint-vex-append.sh" "$HERE/definition-lib.sh" "$HERE/days.py" "$SB/head/scripts/"; }
fresh; own_root; change head "$ONE" 'del s[1]'
OUT=$(cd "$SB/base" && "$SB/head/scripts/lint-vex-append.sh" "$SB/base" 2>&1); RC=$?
[ "$RC" -eq 1 ] && grep "^::error file=$VEX/$ONE::lint-vex-append: " <<<"$OUT" | grep -q 'CVE-2026-1002' && pass "no root argument: the script's repository, not the current directory" \
  || fail "no root argument: the script's repository, not the current directory" "want: exit 1 and the line for CVE-2026-1002" "exit=$RC" "got: $OUT"
fresh; own_root
OUT=$(cd "$SB/base" && "$SB/head/scripts/lint-vex-append.sh" "$SB/base" 2>&1); RC=$?
[ "$RC" -eq 0 ] && grep -q '^lint-vex-append: ' <<<"$OUT" && pass "no root argument: the script's repository, unchanged" \
  || fail "no root argument: the script's repository, unchanged" "want: exit 0 and the summary line" "exit=$RC" "got: $OUT"

# 10: A2, a claim the base does not have carries a timestamp later than every
#    base claim about the same vulnerability name and the same product without
#    version, in any file. One that is missing or not RFC 3339 is refused.
add() { # <python>: run on n, a copy of the statement on CVE-2026-1002 (2026-11-02T00:00:00Z) with another status, appended to the head
  change head "$ONE" "n = copy.deepcopy(s[1]); n['status'] = 'affected'; $1; s.append(n)"
}
file_of() { # <python>: run on that statement as the only one of a new head file
  cp "$SB/base/$VEX/$ONE" "$SB/head/$VEX/three.openvex.json"
  change head three.openvex.json "s[:] = [s[1]]; n = s[0]; n['status'] = 'affected'; $1"
}
for T in 2026-11-02T00:00:01Z 2026-11-02T00:00:00.0000000001Z 2026-11-01T23:00:00-04:30; do
  fresh; add "n['timestamp'] = '$T'"; passes "a claim appended at the later $T"
done
for T in 2026-11-02T00:00:00Z 2026-11-02T00:00:00.000Z 2026-11-02T02:00:00+02:00 2026-11-01T23:59:59.9999999999Z 2026-11-02T01:00:00+02:00; do
  fresh; add "n['timestamp'] = '$T'"; refused "a claim appended at $T, not later" "$ONE" timestamp "CVE-2026-1002=app"
done
for T in '""' '"yesterday"' '"2026-12-01"' '"2026-12-01T00:00:00"' '"2026-13-01T00:00:00Z"' 1796083200; do
  fresh; add "n['timestamp'] = $T"; refused "a claim appended with the unparsable timestamp $T" "$ONE" timestamp "CVE-2026-1002=app"
done
fresh; add "del n['timestamp'], d['timestamp']"; refused "a claim appended without a timestamp" "$ONE" timestamp "CVE-2026-1002=app"
fresh; file_of "n['vulnerability']['name'] = 'CVE-2026-3001'; del n['timestamp'], d['timestamp']"
refused "a claim on a new CVE without a timestamp" three.openvex.json timestamp "CVE-2026-3001=app"
# the document dates no statement
for T in 2026-11-02T00:00:00Z 2026-11-03T00:00:00Z; do
  fresh; add "del n['timestamp']; d['timestamp'] = '$T'"
  refused "a claim appended without its own timestamp, the document's is $T" "$ONE" timestamp "CVE-2026-1002=app"
done
# any file
fresh; file_of "pass"; refused "a claim in another file, not later" three.openvex.json timestamp "CVE-2026-1002=app"
fresh; file_of "n['timestamp'] = '2026-11-03T00:00:00Z'"; passes "a claim in another file, later"
# the same vulnerability is the same name, the same product is the one without
# its version, whether it has one or not
fresh; add "n['vulnerability']['aliases'] = ['GHSA-1']"
refused "a claim appended with an alias, not later" "$ONE" timestamp "CVE-2026-1002=app"
for V in "" @1.1; do
  fresh; add "n['products'][0]['@id'] = n['products'][0]['@id'].replace('@1.0', '$V')"
  refused "a claim appended about app$V, not later" "$ONE" timestamp "CVE-2026-1002=app"
done
# what is not compared
fresh; add "n['vulnerability']['name'] = 'CVE-2026-3001'; n['timestamp'] = '2026-01-01T00:00:00Z'"; passes "a claim on a new CVE, earlier"
fresh; add "n['products'] = copy.deepcopy(s[0]['products'][1:]); n['timestamp'] = '2026-01-01T00:00:00Z'"
passes "a claim on the same CVE and another product, earlier"
fresh; add "n['products'] = copy.deepcopy(s[0]['products']); n['timestamp'] = '2026-01-01T00:00:00Z'"
refused "a claim on two products, one of them claimed later in the base" "$ONE" timestamp "CVE-2026-1002=app"
# a further claim that differs from a base claim in the version alone is new,
# wherever it stands, and the one that is named
for WHERE in "s.append(n)" "s.insert(0, n)"; do
  for T in 2026-11-02T00:00:00Z 2026-11-01T00:00:00Z 2026-11-03T00:00:00Z; do
    fresh; change head "$ONE" "n = copy.deepcopy(s[1]); n['products'][0]['@id'] = n['products'][0]['@id'].replace('@1.0', '@1.1'); n['timestamp'] = '$T'; $WHERE"
    if [ "$T" = 2026-11-03T00:00:00Z ]; then passes "a claim differing in the version, later ($WHERE)"; continue; fi
    run
    [ "$RC" -eq 1 ] && [ "$(grep -c '::error' <<<"$OUT")" -eq 1 ] && grep -qF "::error file=$VEX/$ONE::lint-vex-append: the new claim CVE-2026-1002 about pkg:oci/app@1.1?repository_url=ghcr.io%2Facme%2Fimgs%2Fapp has the timestamp $T, not later" <<<"$OUT" \
      && pass "a claim differing in the version, at $T not later ($WHERE)" \
      || fail "a claim differing in the version, at $T not later ($WHERE)" "want: exit 1 and one line, the new claim about app@1.1 not later" "exit=$RC" "got: $OUT"
  done
done
# of two base claims the later one counts, whichever comes first and in
# whichever file
for WHERE in "s.insert(0, n)" "s.append(n)"; do
  for T in base head; do
    [ "$T" = base ] && fresh
    change "$T" "$ONE" "n = copy.deepcopy(s[1]); n['status'] = 'under_investigation'; n['timestamp'] = '2026-11-20T00:00:00Z'; $WHERE"
  done
  OLD="n = copy.deepcopy(next(x for x in s if x['status'] == 'fixed')); n['status'] = 'affected'; s.append(n)"
  change head "$ONE" "$OLD; n['timestamp'] = '2026-11-10T00:00:00Z'"
  refused "a claim between two of the base ($WHERE)" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-21T00:00:00Z'"; passes "a claim later than both of the base ($WHERE)"
done
for NAME in a z; do
  fresh; file_of "n['status'] = 'under_investigation'; n['timestamp'] = '2026-11-20T00:00:00Z'"
  mv "$SB/head/$VEX/three.openvex.json" "$SB/head/$VEX/$NAME.openvex.json"; cp "$SB/head/$VEX/$NAME.openvex.json" "$SB/base/$VEX/"
  add "n['timestamp'] = '2026-11-10T00:00:00Z'"; refused "a claim between two of the base, the later one in $NAME.openvex.json" "$ONE" timestamp "CVE-2026-1002=app"
done

# 11: A3, a claim about a repository the head's removed list names and no
#    definition of the head publishes may go, and with the last claim its file.
#    The base publishes it in every case here.
listed() { # <tree> [<definition>=<repository>...]: appended to that tree's policy, one removed entry per pair
  local f="$SB/$1/catalogue-policy.yaml" p; shift
  [ $# -eq 0 ] && return 0
  echo 'removed:' >> "$f"
  for p in "$@"; do
    printf '  - definition: %s\n    repository: %s\n    date: 2026-11-24\n    reason: withdrawn\n' "${p%%=*}" "${p#*=}" >> "$f"
  done
}
retired() { # [<definition>=<repository>...]: the head lost image/app; its policy lists these as removed
  fresh; rm -r "$SB/head/image/app"; sed -i '/^  - app$/d' "$SB/head/catalogue-policy.yaml"
  listed head "$@"
}
publishes() { # <definition> <image: value, verbatim>: a definition of the head, named by no active set
  mkdir -p "$SB/head/image/$1"; printf 'name: %s\nimage: %s\ntags:\n  - "1.0"\n' "$1" "$2" > "$SB/head/image/$1/image.yaml"
}
APP=ghcr.io/acme/imgs/app
GONE="app=$APP"
retired "$GONE"; rm "$SB/head/$VEX/$TWO"; passes "A3 the file of a removed sole publisher deleted"
retired "$GONE"; change head "$TWO" 's.clear()'; passes "A3 the file of a removed sole publisher emptied"
retired "$GONE"; passes "A3 the claims of a removed sole publisher kept"
# one claim of the file exempt and one not: the exempt go, the other stays
retired "$GONE"; change head "$ONE" 'del s[0]["products"][0], s[1]'; passes "A3 the exempt claims gone, the other kept"
change head "$ONE" 's.clear()'; refused "A3 the exempt claims gone and the other too" "$ONE" "" "CVE-2026-1001=web"
retired "$GONE"; rm "$SB/head/$VEX/$ONE"; refused "A3 the file of exempt claims and another deleted" "$ONE" "" "CVE-2026-1001=web"
! grep '::error' <<<"$OUT" | grep -qE 'CVE-2026-1002|pkg:oci/app' && pass "A3 that line names no exempt claim" \
  || fail "A3 that line names no exempt claim" "want: no CVE-2026-1002 and no pkg:oci/app" "got: $OUT"
# the repository is moved away from: the directory stays, its image: line names another
fresh; publishes app "$APP-next"; listed head "$GONE"; rm "$SB/head/$VEX/$TWO"; passes "A3 image: line moved, the old repository removed"
# a repository a definition of the head still publishes, whoever it is and
# however its image: line is spelled
for IMAGE in "$APP" "\"$APP\" # the variant"; do
  retired "$GONE"; publishes app-compat "$IMAGE"; rm "$SB/head/$VEX/$TWO"
  refused "A3 a removed repository app-compat still publishes as $IMAGE" "$TWO" "" "CVE-2026-2001=app"
done
# no entry of the head for exactly that repository
retired; rm "$SB/head/$VEX/$TWO"; refused "A3 no entry" "$TWO" "" "CVE-2026-2001=app"
for OTHER in "web=ghcr.io/acme/imgs/web" "app=ghcr.io/other/imgs/app" "app=ghcr.io/acme/imgs/app2" "app=ghcr.io/acme/imgs/my-app"; do
  retired "$OTHER"; rm "$SB/head/$VEX/$TWO"; refused "A3 an entry for ${OTHER#*=} alone" "$TWO" "" "CVE-2026-2001=app"
done
retired; listed base "$GONE"; rm "$SB/head/$VEX/$TWO"; refused "A3 an entry in the base alone" "$TWO" "" "CVE-2026-2001=app"
# repository_url by key and decoded; a product without one is about no repository
for Q in repository_url=ghcr.io%2Facme%2Fimgs%2Fapp repository_url=ghcr.io%2facme%2fimgs%2fapp "repository_url=$APP" "arch=amd64&repository_url=$APP"; do
  retired "$GONE"; change base "$TWO" "p['@id'] = 'pkg:oci/app?$Q'"; rm "$SB/head/$VEX/$TWO"; passes "A3 spelled $Q"
  publishes app-compat "$APP"; refused "A3 spelled $Q, still published" "$TWO" "" "CVE-2026-2001=app"
done
retired "$GONE"; change base "$TWO" 'p["@id"] = "pkg:oci/app"'; rm "$SB/head/$VEX/$TWO"
refused "A3 a product without repository_url" "$TWO" "" "CVE-2026-2001=app"
# it may go, not change: what stands in its place is a new claim, held to A2
retired "$GONE"; change head "$TWO" 's[0]["status"] = "fixed"'; refused "A3 an exempt claim changed in place" "$TWO" "" "CVE-2026-2001=app"
retired "$GONE"; change head "$ONE" 's[1]["products"][0]["@id"] = s[1]["products"][0]["@id"].replace("@1.0", "@1.1")'
refused "A3 the version of an exempt claim moved" "$ONE" "not later" "CVE-2026-1002=app"
retired "$GONE"; change head "$ONE" 's[1]["status_notes"] = "another text"'; refused "A3 the status_notes of an exempt claim changed" "$ONE" "not later" "CVE-2026-1002=app"
# a malformed removed list is the reader's refusal (removed_pairs), shown,
# whether a claim left or not
for FILE in kept gone; do
  retired "$GONE"; sed -i '/reason:/d' "$SB/head/catalogue-policy.yaml"
  [ "$FILE" = gone ] && rm "$SB/head/$VEX/$TWO"
  # shellcheck source=scripts/definition-lib.sh
  REFUSAL=$(. "$HERE/definition-lib.sh"; removed_pairs "$SB/head" 2>&1); REFUSAL="${REFUSAL##*removed_pairs: }"
  run
  [ "$RC" -eq 1 ] && [ -n "$REFUSAL" ] && grep '^::error' <<<"$OUT" | grep -qF -- "$REFUSAL" && ! grep -q Traceback <<<"$OUT" && pass "A3 malformed removed list, file $FILE: exit 1, its refusal shown" \
    || fail "A3 malformed removed list, file $FILE: exit 1, its refusal shown" "want: exit 1 and an ::error line holding: $REFUSAL" "exit=$RC" "got: $OUT"
done

# 12: A2, the same product is the product, not its spelling: the type in any
#    case, no qualifiers (14), no subpath. A1 stays exact. The published claim is on CVE-2026-1002 about
#    app@1.0 (2026-11-02T00:00:00Z); in the second round the base is the one
#    spelled that way and the new claim is written plainly.
QUAL=repository_url=ghcr.io%2Facme%2Fimgs%2Fapp
for ID in "oci/app@1.0?repository_url=$APP" "oci/app@1.0?repository_url=ghcr.io%2facme%2fimgs%2Fapp" \
    "oci/app@1.0?REPOSITORY_URL=$APP" "OCI/app@1.0?$QUAL" "Oci/app@1.0?$QUAL" \
    "oci/app@1.0?$QUAL#usr/bin" "oci/app@1.0?$QUAL#usr/x@2?a=b" "OCI/app?repository_url=$APP#usr"; do
  fresh; add "n['products'][0]['@id'] = 'pkg:$ID'"
  refused "A2 a new claim spelled pkg:$ID, not later" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-03T00:00:00Z'"; passes "A2 a new claim spelled pkg:$ID, later"
  fresh; add "pass"; for T in base head; do change "$T" "$ONE" "s[1]['products'][0]['@id'] = 'pkg:$ID'"; done
  refused "A2 the published claim spelled pkg:$ID, the new one not later" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-03T00:00:00Z'"; passes "A2 the published claim spelled pkg:$ID, the new one later"
done
# qualifiers in another order
for ID in "oci/app@1.0?arch=amd64&$QUAL" "oci/app@1.1?repository_url=$APP&arch=amd64"; do
  fresh; for T in base head; do change "$T" "$ONE" "s[1]['products'][0]['@id'] = 'pkg:oci/app@1.0?$QUAL&arch=amd64'"; done
  add "n['products'][0]['@id'] = 'pkg:$ID'"
  refused "A2 a new claim with the qualifiers of pkg:$ID, not later" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-03T00:00:00Z'"; passes "A2 a new claim with the qualifiers of pkg:$ID, later"
done
# the spellings meet in another file as well
fresh; file_of "n['products'][0]['@id'] = 'pkg:OCI/app?repository_url=$APP'"
refused "A2 another spelling in another file, not later" three.openvex.json timestamp "CVE-2026-1002=app"
# another product stays one: another image name, another type
for ID in "oci/app2@1.0?$QUAL" "OCI/my-app@1.0?repository_url=$APP" "docker/app@1.0?$QUAL"; do
  fresh; add "n['products'][0]['@id'] = 'pkg:$ID'; n['timestamp'] = '2026-01-01T00:00:00Z'"; passes "A2 pkg:$ID is another product, earlier"
done
# A1 is exact: a published claim respelled in place is changed
for ID in "oci/app@1.0?repository_url=$APP" "OCI/app@1.0?$QUAL" "oci/app@1.0?$QUAL#usr"; do
  fresh; change head "$ONE" "s[1]['products'][0]['@id'] = 'pkg:$ID'"; run
  [ "$RC" -eq 1 ] && grep "^::error file=$VEX/$ONE::lint-vex-append: " <<<"$OUT" | grep -q 'CVE-2026-1002 about pkg:oci/app@1.0?repository_url=ghcr.io%2F' && pass "A1 a published claim respelled pkg:$ID" \
    || fail "A1 a published claim respelled pkg:$ID" "want: exit 1 and a line for $VEX/$ONE naming the published claim on CVE-2026-1002" "exit=$RC" "got: $OUT"
done

# 13: a claim's time is the statement's own timestamp; the document's never
#     counts, because compile-vex.sh discards it. A1: the own timestamp, present
#     or absent, is part of the claim. A2: a new claim's own timestamp lies on a
#     UTC day not later than tomorrow; a base claim dated later stays as it is
#     and passes only so.
fresh; change head "$ONE" 'del s[0]["timestamp"]'
refused "A1 an own timestamp equal to the document's deleted" "$ONE" timestamp "CVE-2026-1001=app" "CVE-2026-1001=web"
fresh; change head "$ONE" 'd["timestamp"] = s[1].pop("timestamp")'
refused "A1 an own timestamp moved to the document" "$ONE" timestamp "CVE-2026-1002=app"
fresh; change head "$TWO" 's[0]["timestamp"] = d["timestamp"]'
refused "A1 the document's timestamp written into its statement" "$TWO" timestamp "CVE-2026-2001=app"
for PY in 'd["timestamp"] = "2026-09-17T00:00:00Z"' 'd["timestamp"] = "9999-01-01T00:00:00Z"' 'd["timestamp"] = "yesterday"' 'del d["timestamp"]'; do
  fresh; change head "$TWO" "$PY"; passes "A1 a statement without its own timestamp kept, the document: $PY"
done
# a base claim without its own timestamp has no place in time
fresh; change head "$TWO" 'n = copy.deepcopy(s[0]); n["status"] = "fixed"; n["timestamp"] = "2026-09-17T00:00:00Z"; s.append(n)'
passes "A2 a claim earlier than the document of a base claim without its own timestamp"
# tomorrow is the last day, in UTC
for T in 2026-12-01T23:59:59Z 2026-12-02T00:00:00Z 2026-12-02T23:59:59.999999999Z 2026-12-03T01:00:00+02:00; do
  fresh; add "n['timestamp'] = '$T'"; passes "A2 a claim dated $T on 2026-12-01"
done
for T in 2026-12-03T00:00:00Z 2026-12-02T23:00:00-01:00 2027-01-01T00:00:00Z 9999-12-31T23:59:59Z; do
  fresh; add "n['timestamp'] = '$T'"; refused "A2 a claim dated $T on 2026-12-01" "$ONE" timestamp "CVE-2026-1002=app"
  fresh; file_of "n['vulnerability']['name'] = 'CVE-2026-3001'; n['timestamp'] = '$T'"
  refused "A2 a claim on a new CVE dated $T on 2026-12-01" three.openvex.json timestamp "CVE-2026-3001=app"
done
# today is DHC_TODAY, or without it the UTC day of the wall clock
fresh; add "n['timestamp'] = '2031-03-16T00:00:00Z'"; DHC_TODAY=2031-03-15 passes "A2 tomorrow on DHC_TODAY=2031-03-15"
DHC_TODAY=2031-03-14 refused "A2 the day after tomorrow on DHC_TODAY=2031-03-14" "$ONE" timestamp "CVE-2026-1002=app"
fresh; add "n['timestamp'] = '$(date -u +%F)T00:00:00Z'"; DHC_TODAY="" passes "A2 today on the wall clock"
change head "$ONE" "s[-1]['timestamp'] = '$(date -u -d '+3 days' +%F)T00:00:00Z'"
DHC_TODAY="" refused "A2 in three days on the wall clock" "$ONE" timestamp "CVE-2026-1002=app"
for DAY in tomorrow 20261201; do
  fresh; add "n['timestamp'] = '2026-12-01T00:00:00Z'"; DHC_TODAY="$DAY" run
  [ "$RC" -ne 0 ] && grep '^::error.*lint-vex-append' <<<"$OUT" | grep -q 'DHC_TODAY' && ! grep -q Traceback <<<"$OUT" && pass "DHC_TODAY=$DAY is refused by name" \
    || fail "DHC_TODAY=$DAY is refused by name" "want: not exit 0 and an ::error line of lint-vex-append naming DHC_TODAY" "exit=$RC" "got: $OUT"
done
# a base claim already dated in the future
FUTURE=9999-01-01T00:00:00Z
ahead() { local t; fresh; for t in base head; do change "$t" "$ONE" "s[1]['timestamp'] = '$FUTURE'"; done; }
ahead; passes "a base claim dated $FUTURE unchanged"
change head "$ONE" 's[1]["products"][0]["@id"] = s[1]["products"][0]["@id"].replace("@1.0", "@1.1")'; changed "a base claim dated $FUTURE, its version moved" "$ONE" version "CVE-2026-1002=app"
ahead; change head "$ONE" 's[1]["timestamp"] = "2026-12-01T00:00:00Z"'; refused "a base claim dated $FUTURE, its timestamp changed" "$ONE" timestamp "CVE-2026-1002=app"
ahead; change head "$ONE" 's[1]["status"] = "affected"'; refused "a base claim dated $FUTURE, its status changed" "$ONE" status "CVE-2026-1002=app"
for T in 2026-12-01T00:00:00Z "$FUTURE" 9999-01-02T00:00:00Z; do
  ahead; add "n['timestamp'] = '$T'"; refused "a claim dated $T after a base claim dated $FUTURE" "$ONE" timestamp "CVE-2026-1002=app"
done

# what cannot be read is never read as nothing
named() { # label, exit code, text: that exit code and an ::error line of lint-vex-append holding the text
  run
  [ "$RC" -eq "$2" ] && grep '^::error.*lint-vex-append' <<<"$OUT" | grep -qF -- "$3" && ! grep -q Traceback <<<"$OUT" && pass "$1: exit $2 by name" \
    || fail "$1: exit $2 by name" "want: exit $2 and an ::error line of lint-vex-append holding $3" "exit=$RC" "got: $OUT"
}
for KIND in "a dangling symlink" "a directory"; do
  fresh; rm "$SB/head/image/web/image.yaml"
  if [ "$KIND" = "a directory" ]; then mkdir "$SB/head/image/web/image.yaml"; else ln -s nowhere.yaml "$SB/head/image/web/image.yaml"; fi
  named "head image.yaml $KIND" 1 image/web/image.yaml
  echo '{' > "$SB/base/$VEX/$TWO"; named "head image.yaml $KIND and an unreadable base" 2 "$VEX/$TWO"
done
for P in absent null '[]' '{}' '"pkg:oci/app"' '["pkg:oci/app"]' '[None]' '[p, "pkg:oci/app"]'; do
  PY="s[0]['products'] = ${P/null/None}"; [ "$P" = absent ] && PY="del s[0]['products']"
  fresh; for T in base head; do change "$T" "$TWO" "$PY"; done; named "base statement with products $P" 2 "$VEX/$TWO"
  # the published claims are all there; the statement is one more
  fresh; add "n['timestamp'] = '2026-12-01T00:00:00Z'"; change head "$ONE" "s.insert(0, s.pop()); $PY"
  named "head statement with products $P" 1 "file=$VEX/$ONE::"
done
fresh; mv "$SB/head" "$SB/elsewhere"; named "a root that does not exist" 2 "$SB/head"
rm -r "$SB/base/triage"; named "a root that does not exist, a base without triage/vex" 2 "$SB/head"

# 14: what counts as the same subject and the same claim.
one_subject() { # label, <python>: run on a claim x on CVE-2026-1002 about app@1.0, its vulnerability v and its product q
  local t set="v = x['vulnerability']; q = x['products'][0]; $2"
  fresh; add "x = n; $set"; refused "A2 a new claim $1, not later" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-03T00:00:00Z'"; passes "A2 a new claim $1, later"
  fresh; add "pass"; for t in base head; do change "$t" "$ONE" "x = s[1]; $set"; done
  refused "A2 the published claim $1, the new one not later" "$ONE" timestamp "CVE-2026-1002=app"
  change head "$ONE" "s[-1]['timestamp'] = '2026-11-03T00:00:00Z'"; passes "A2 the published claim $1, the new one later"
}
# (a) the subject's product is the type and the last path segment, without
# qualifiers, because compile-vex.sh drops them
for ID in "oci/app@1.0?$QUAL&arch=amd64" "oci/app@1.0?$QUAL&$QUAL" "oci/app@1.0?$QUAL&repository_url=ghcr.io%2Fother%2Fimgs%2Fapp" \
    "oci/app@1.0?$QUAL%0A" "oci/app@1.0?$QUAL\\n" "oci/app@1.0?$QUAL&arch=" "oci/app@1.0?$QUAL&" "oci/app@1.0?" "oci/app@1.0" \
    "oci/app@1.0?repository_url=ghcr.io%2Fother%2Fimgs%2Fapp" "oci/app@1.0?repository_url=$APP@2" \
    "oci/app@1.0?repository_url=ghcr.io%252Facme%252Fimgs%252Fapp" "oci/acme/app@1.0?$QUAL"; do
  one_subject "(a) spelled pkg:$ID" "q['@id'] = 'pkg:$ID'"
done
# (b) its CVE is the name trimmed, else the @id, in any case
for V in "v['name'] = 'cve-2026-1002'" "v['name'] = ' CVE-2026-1002'" "v['name'] = 'Cve-2026-1002 \\n'" "x['vulnerability'] = 'cve-2026-1002 '" \
    "v['@id'] = v.pop('name')" "v.update({'name': None, '@id': 'cve-2026-1002'})" "v.update({'name': ' ', '@id': ' CVE-2026-1002\\n'})" \
    "v['@id'] = 'https://example.com/another'"; do
  one_subject "(b) with $V" "$V"
done
for V in "v['name'] = 'CVE-2026-10021'" "v.update({'name': 'CVE-2026-3001', '@id': 'CVE-2026-1002'})"; do
  fresh; add "v = n['vulnerability']; $V; n['timestamp'] = '2026-01-01T00:00:00Z'"; passes "A2 (b) with $V it is another CVE, earlier"
done
# A1 stays exact
fresh; change head "$ONE" "s[1]['vulnerability']['name'] = 'cve-2026-1002'"; refused "A1 (b) a published name respelled" "$ONE" "" "CVE-2026-1002=app"
# (c) no field of a statement (x) or product (q) collides with a part the lint
# names itself
for FIELD in "x subcomponents" "x product @id" "x product version, present or absent" "x product identifiers" "q version, present or absent" "x version" "x product version" "q version"; do
  AT="s[1]"; [ "${FIELD%% *}" = q ] && AT="s[1]['products'][0]"
  NAME="${FIELD#* }"
  fresh; change head "$ONE" "$AT['$NAME'] = 'a'"; refused "A1 (c) a field added: $FIELD" "$ONE" "$NAME" "CVE-2026-1002=app"
  fresh; for T in base head; do change "$T" "$ONE" "$AT['$NAME'] = 'a'"; done; passes "A1 (c) a field kept: $FIELD"
  change head "$ONE" "$AT['$NAME'] = 'b'"; refused "A1 (c) a field changed: $FIELD" "$ONE" "$NAME" "CVE-2026-1002=app"
  change head "$ONE" "del $AT['$NAME']"; refused "A1 (c) a field dropped: $FIELD" "$ONE" "$NAME" "CVE-2026-1002=app"
done
fresh; change base "$ONE" "s[1]['product identifiers'] = 'a'"; change head "$ONE" "s[1]['products'][0]['identifiers'] = 'a'"
refused "A1 (c) a statement's 'product identifiers' moved to the product's 'identifiers'" "$ONE" identifiers "CVE-2026-1002=app"
# (d) RFC 3339 is written with an upper-case T and Z
for Z in t00:00:00Z T00:00:00z t00:00:00z t00:00:00+00:00; do
  fresh; add "n['timestamp'] = '2026-11-03$Z'"; refused "A2 (d) a new claim at 2026-11-03$Z" "$ONE" "RFC 3339" "CVE-2026-1002=app"
  fresh; change head "$ONE" "s[1]['timestamp'] = '2026-11-02$Z'"; refused "A1 (d) a timestamp rewritten 2026-11-02$Z" "$ONE" timestamp "CVE-2026-1002=app"
  fresh; change base "$ONE" "s[1]['timestamp'] = '2026-11-02$Z'"; refused "A1 (d) a timestamp rewritten from 2026-11-02$Z" "$ONE" timestamp "CVE-2026-1002=app"
  # a base claim dated so is compared as written and has no place in time
  change head "$ONE" "s[1]['timestamp'] = '2026-11-02$Z'"; passes "A1 (d) a published 2026-11-02$Z kept"
  add "n['timestamp'] = '2026-01-01T00:00:00Z'"; passes "A2 (d) a new claim after a published 2026-11-02$Z"
done
# (e) only an absent triage or triage/vex of the base is no claim to lose
for P in triage "$VEX"; do
  for KIND in "a file" "a dangling symlink" "a symlink loop" "a directory without permissions"; do
    # root reads a directory whatever its mode
    [ "$KIND" = "a directory without permissions" ] && [ "$(id -u)" -eq 0 ] && continue
    fresh
    if [ "$KIND" = "a directory without permissions" ]; then chmod 000 "$SB/base/$P"; else rm -r "${SB:?}/base/$P"; fi
    case "$KIND" in
      "a file") echo x > "$SB/base/$P" ;;
      "a dangling symlink") ln -s nowhere "$SB/base/$P" ;;
      "a symlink loop") ln -s "${P##*/}" "$SB/base/$P" ;;
    esac
    # no head claim is new, so only the base can be the reason
    rm -r "$SB/head/triage"; named "(e) base $P $KIND" 2 "$P"
    [ "$KIND" = "a directory without permissions" ] && chmod 755 "$SB/base/$P"
  done
  fresh; mv "$SB/base/$P" "$SB/base/elsewhere"; ln -s "$SB/base/elsewhere" "$SB/base/$P"; passes "(e) base $P a symlink to a directory"
  fresh; rm -r "${SB:?}/base/$P" "$SB/head/triage"; passes "(e) base $P absent"
  grep -qF "no $VEX" <<<"$OUT" && pass "(e) base $P absent is the plain line" || fail "(e) base $P absent is the plain line" "want: 'no $VEX'" "got: $OUT"
done

# 15: cases a changed lint got past.
only() { # label, text: exit 1 and exactly one ::error line, which holds the text
  run
  [ "$RC" -eq 1 ] && [ "$(grep -c '::error' <<<"$OUT")" -eq 1 ] && grep '^::error file=' <<<"$OUT" | grep -qF -- "$2" && ! grep -q Traceback <<<"$OUT" && pass "$1" \
    || fail "$1" "want: exit 1 and one ::error line, holding $2" "exit=$RC" "got: $OUT"
}
summary() { # label, text: exit 0 and the summary line holds the text
  run
  [ "$RC" -eq 0 ] && grep -qF -- "$2" <<<"$OUT" && pass "$1" || fail "$1" "want: exit 0 and a summary line holding $2" "exit=$RC" "got: $OUT"
}
both() { local t; for t in base head; do change "$t" "$ONE" "$1"; done; }
# (a) the version of a product
fresh; change head "$TWO" 'p["@id"] = p["@id"].replace("app?", "app@?")'; passes "15 (a) an empty version is none"
fresh; change head "$ONE" 'p["@id"] = p["@id"].replace("@1.0", "@")'; refused "15 (a) a version emptied" "$ONE" version "CVE-2026-1001=app"
# an '@' in the namespace or in a subpath is no version, and a text that is no
# purl has none. The published @id, what becomes of it:
while read -r ID TO; do
  fresh; both "s[1]['products'][0]['@id'] = '$ID'"; passes "15 (a) $ID kept"
  change head "$ONE" "s[1]['products'][0]['@id'] = '$TO'"; named "15 (a) $ID become $TO" 1 "the claim CVE-2026-1002 about $ID is "
done <<'IDS'
pkg:oci/@acme/app?arch=amd64 pkg:oci/@acme/web?arch=amd64
pkg:oci/app#usr/x@2 pkg:oci/app#usr/x@3
https://example.com/app@1.0 https://example.com/app@1.1
IDS
fresh; both "s[1]['products'][0]['@id'] = 'pkg:oci/@acme/app@1.0?$QUAL'"
change head "$ONE" 's[1]["products"][0]["@id"] = s[1]["products"][0]["@id"].replace("@1.0", "@1.1")'
only "15 (a) a version moved behind an '@' in the namespace" "version"
# a purl with neither '/' nor '@' keeps its last character
fresh; both 's[1]["products"][0]["@id"] = "pkg:apple"'; change head "$ONE" 's[1]["products"][0]["@id"] = "pkg:applf"'
only "15 (a) pkg:apple become pkg:applf" "the claim CVE-2026-1002 about pkg:apple is missing;"
# (b) A3 needs repository_url given once
for Q in "repository_url=$APP&repository_url=ghcr.io/acme/imgs/web" "repository_url=ghcr.io/acme/imgs/web&repository_url=$APP" "repository_url=$APP&repository_url=$APP"; do
  retired "$GONE"; change base "$TWO" "p['@id'] = 'pkg:oci/app?$Q'"; rm "$SB/head/$VEX/$TWO"
  refused "15 (b) A3 spelled $Q" "$TWO" "" "CVE-2026-2001=app"
done
# (c) timestamps: RFC 3339 and nothing after it, in the years a time can have
for T in '2026-11-03T00:00:00Z and more' '2026-11-03T00:00:00Z\n' '2026-11-03 00:00:00Z' 0001-01-01T00:00:00+23:00 9999-12-31T23:59:59-23:00; do
  fresh; add "n['timestamp'] = '$T'"; refused "15 (c) a new claim at $T" "$ONE" "RFC 3339" "CVE-2026-1002=app"
done
for T in '' yesterday; do
  fresh; file_of "n['vulnerability']['name'] = 'CVE-2026-3001'; n['timestamp'] = '$T'"
  refused "15 (c) a claim on a new CVE at '$T'" three.openvex.json "RFC 3339" "CVE-2026-3001=app"
done
fresh; both "s[1]['timestamp'] = 'yesterday'"; passes "15 (c) a published timestamp that is no time kept"
change head "$ONE" "s[1]['timestamp'] = 'last week'"; refused "15 (c) a published timestamp that is no time changed to another" "$ONE" timestamp "CVE-2026-1002=app"
# to its last digit
fresh; both "s[1]['timestamp'] = '2026-11-02T00:00:00.1Z'"; add "n['timestamp'] = '2026-11-02T00:00:00.10000000000000000000001Z'"
passes "15 (c) a claim later in the 23rd digit"
fresh; both "s[1]['timestamp'] = '2026-11-02T00:00:00.1Z'"; change head "$ONE" "s[1]['timestamp'] = '2026-11-02T00:00:00.10000000000000000000001Z'"
refused "15 (c) a published timestamp changed in the 23rd digit" "$ONE" timestamp "CVE-2026-1002=app"
# (d) what is no change
fresh; both "s[1]['vulnerability'] = {'name': 'CVE-2026-1002', 'description': 'x'}; p['identifiers'] = {'cpe23': 'a', 'purl': 'b'}"
change head "$ONE" "s[1]['vulnerability'] = dict(reversed(list(s[1]['vulnerability'].items()))); p['identifiers'] = dict(reversed(list(p['identifiers'].items())))"
passes "15 (d) the keys of a vulnerability and of a product's field reordered"
fresh; change head "$ONE" 'p["subcomponents"].append(p["subcomponents"][0])'; passes "15 (d) a subcomponent repeated"
fresh; both "p['status_notes'] = 'a'; p['impact_statement'] = 'b'"; passes "15 (d) a product's status_notes and impact_statement kept"
change head "$ONE" "p['status_notes'] = 'c'; del p['impact_statement']"
changed "15 (d) a product's status_notes changed and impact_statement dropped" "$ONE" "status_notes impact_statement" "CVE-2026-1001=app"
fresh; for T in base head; do broken "$SB/$T/$VEX/.hidden.json" "not JSON"; done; passes "15 (d) an unreadable dotfile"
# (e) what cannot be read
for S in '"pkg:golang/example.com/c"' '["pkg:golang/example.com/c"]' '{"@id": "pkg:golang/example.com/c"}'; do
  fresh; for T in base head; do change "$T" "$TWO" "p['subcomponents'] = $S"; done; named "15 (e) base subcomponents $S" 2 "$VEX/$TWO"
  fresh; change head "$TWO" "p['subcomponents'] = $S"; only "15 (e) head subcomponents $S" "file=$VEX/$TWO::"
done
for T in base head; do
  fresh; python3 -c 'print("{\"statements\": " + "[" * 200000 + "]" * 200000 + "}")' > "$SB/$T/$VEX/$TWO"
  named "15 (e) $T file nested too deep" "$([ "$T" = base ] && echo 2 || echo 1)" "$VEX/$TWO"
done
fresh; rm "$SB/head/image/web/image.yaml"; ln -s /dev/null "$SB/head/image/web/image.yaml"; named "15 (e) head image.yaml no plain file" 1 image/web/image.yaml
fresh; rm -r "$SB/head/$VEX"; echo x > "$SB/head/$VEX"; only "15 (e) head $VEX a file" "file=$VEX::"
# (f) one line per violation, and it says which
fresh; broken "$SB/head/$VEX/$TWO" "not JSON"; only "15 (f) an unreadable head file is not a deleted one too" "file=$VEX/$TWO::"
fresh; change head "$ONE" 's[1]["status"] = "affected"'; only "15 (f) a changed claim is not a new one too" "is changed (status);"
fresh; add "n['action_statement'] = 'wait'; n['timestamp'] = '2026-11-03T00:00:00Z'"; change head "$ONE" 's[1]["status"] = "affected"; s.insert(0, s.pop())'
only "15 (f) a changed claim is compared with the nearest" "is changed (status);"
fresh; change head "$ONE" 's[1]["products"] = copy.deepcopy(s[0]["products"][1:]); s[1]["timestamp"] = "2026-11-03T00:00:00Z"'
only "15 (f) a claim is not changed into one about another product" "@1.0?$QUAL is missing;"
fresh; change head "$ONE" 's[1]["vulnerability"]["name"] = "CVE-2026-9009"; s[1]["timestamp"] = "2026-11-03T00:00:00Z"'
only "15 (f) a claim is not changed into one on another CVE" "the claim CVE-2026-1002 about pkg:oci/app@1.0?$QUAL is missing;"
fresh; add "n['timestamp'] = ''"; only "15 (f) an empty timestamp is there and not RFC 3339" "RFC 3339"
# a text of a claim never starts a line of its own
for WHERE in "n['products'][0]['@id']" "n['vulnerability']['name']" "n['timestamp']"; do
  fresh; add "del n['timestamp']; $WHERE = 'x\\n::error file=forged::forged\\n::warning::forged'"; only "15 (f) line breaks in $WHERE" "\\n::error file=forged"
  ! grep -qE '^::(error file=forged|warning)' <<<"$OUT" && pass "15 (f) line breaks in $WHERE forge no line" || fail "15 (f) line breaks in $WHERE forge no line" "got: $OUT"
done
# (g) the summary counts the claims A3 let go
retired "$GONE"; rm "$SB/head/$VEX/$TWO"; summary "15 (g) one claim gone with its file" "but 1 about a removed repository"
retired "$GONE"; change head "$ONE" 'del s[0]["products"][0], s[1]'; summary "15 (g) two claims gone from a file that stays" "but 2 about a removed repository"
retired "$GONE"; change head "$ONE" 'del s[1]'; rm "$SB/head/$VEX/$TWO"; summary "15 (g) one of each" "but 2 about a removed repository"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lint-vex-append tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
