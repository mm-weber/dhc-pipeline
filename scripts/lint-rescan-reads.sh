#!/usr/bin/env bash
# lint-rescan-reads.sh [workflow]
#
# Findings F9 and F24 of the requirements check (cluster 3.3, "rescan reads
# fail closed") and F4 (cluster 3.4, "status issue and page"): the rescan
# workflow reads the open cve issues, once as the finding to issue map before
# the re-attestation (step id issues_map) and once as the id list before the
# reporter (step id dedup). Both reads used to
# turn a failed read into an empty answer and carry on green, so an API
# outage looked like "no open issues": the re-attestation ran without the
# map and the reporter filed every finding again. The same workflow writes
# the record of the failed scans (unscanned.tsv) in the scan step and reads
# it back in its last step (F9); a record never written, or never read back,
# is a failed scan that ends green. A third read came with cluster 3.6
# (findings F18 and F19): step id refresh reads the bodies of the open cve
# issues to fill in their EPSS and CISA KEV cells, and is held like the other
# two, so a failed read is never "no open issue to bring up to date". The
# rules this lint holds:
#   R1 step issues_map runs scripts/open-cve-issues.sh map, step dedup
#      runs scripts/open-cve-issues.sh filed (the ids of every cve issue,
#      open or closed; F76, Req 6.65) and step refresh runs
#      scripts/open-cve-issues.sh bodies (the script is the tested read
#      that refuses on a failed read). Example for filed: CVE-2026-100349
#      on kin-openapi in grafana, its issue closed, reported again on a day
#      the lifecycle withholds reopens; read with mode ids (open issues
#      only) a second issue is filed, read with mode filed none is;
#   R2 no line of those run blocks that calls scripts/open-cve-issues.sh
#      carries a fallback (a "||" anywhere on that line);
#   R3 the consumer of each read runs only when its read succeeded: step
#      reattest's if: names steps.issues_map.outcome == 'success' and step
#      report's if: names steps.dedup.outcome == 'success';
#   R4 the run block of step scan creates the record (a line truncating
#      "$OUT/unscanned.tsv") and appends to it (a line with
#      >> "$OUT/unscanned.tsv");
#   R5 the LAST step of the job that holds step scan runs
#      scripts/check-unscanned.sh "$OUT/unscanned.tsv" with no fallback (no
#      "||" on that line). The always() of that step's if: is held by
#      scripts/lint-rescan-steps.sh, not here;
#   R6 step status_previous runs
#      scripts/status-issue.sh "$OUT/status/previous.md" (the tested lookup
#      of the month's status issue, which retries, fails by name and
#      refuses what it cannot judge; F4, F72), that command carries no
#      fallback (no "||" anywhere in it) and, stripped, is exactly
#      answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")
#      (the one-argument call of before F72 is a usage error, exit 2; inside a
#      list such as '... && echo x', or as an argument, a failed call does
#      not fail the step), the run block has a line 'set -e...' (set -e or
#      set -euo pipefail) before the call (the job's shell is 'bash {0}',
#      so only that line makes a failed lookup fail the step), it holds no
#      'gh issue list' and no 'gh issue view' of its own, and step status's
#      if: names steps.status_previous.outcome == 'success'. And (F72, Req
#      6.47, 6.66, 6.67; review of PR B, finding 3) the publish is the tested
#      scripts/status-publish.sh, never inline shell: step status_previous
#      hands the lookup's whole answer on in a file, a line that is exactly
#      printf '%s\n' "$answer" > "$OUT/status/answer.txt", and step
#      status_publish has a command that, stripped, is exactly
#      scripts/status-publish.sh "$OUT/status/answer.txt"
#      "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md"
#      >> "$GITHUB_OUTPUT" (no fallback, nothing around it), a 'set -e...'
#      line before it, and no 'gh ' call of its own. Example: the first
#      December run answers 'rollover 151'; the script creates "Catalogue
#      status 2026-12" first, then #151 gets the note, the legacy title and
#      is closed, so a failed create changes nothing and the next run rolls
#      over again. Inline, all nine workflow mutants of that order survived
#      (dropping --rollover, not closing #151, new=${url}). And (F71, Req
#      6.63) the status is built after a failed re-attestation, from its
#      record: in the run block of step status a command calls
#      cmd/rescan-status and every such command carries
#      --reattest-record "$OUT/reattest.jsonl"; a line before the first such
#      command tests [ -s "$OUT/reattest.jsonl" ] and prints an '::error::'
#      (scripts/reattest.sh's exit 2, unusable inputs, writes no line, and a
#      missing or empty record is refused by name, never read as every
#      digest missing; '[ -e' would let an empty record through); that
#      line, read as shell words, is the test and its '|| { ...; }' group
#      alone (leading indentation aside, nothing before the test and
#      nothing after the group's closing '}'), and the group holds both the
#      command printing that '::error::' and, right after it, 'exit N' with
#      N non-zero ('[ -s "$OUT/reattest.jsonl" ] || { echo "::error::...";
#      exit 1; }'; a ';' inside the quoted message is no separator; a bare
#      'exit' exits with the echo's status, 0, and with no exit the step
#      prints the refusal and goes on to the build; a '!' before the test
#      runs the group when the record is there, and an exit outside the
#      group, as in '|| echo "::error::..."; exit 1', '|| echo
#      "::error::..." && exit 1', '|| { echo "::error::..."; }; exit 1' or
#      '|| { echo "::error::..."; exit 1; }; exit 1', runs on every run;
#      either way the step exits on a day the record is there, so the status
#      is never built). Those lines are also run, not only read: the step's
#      lines from its first through that test line (and the lines its
#      trailing backslashes continue onto), then an echo of a marker word,
#      are run under bash in a temporary folder whose OUT holds made-up
#      copies of the inputs the lines above the test ask for (GUARD_INPUTS),
#      the env: names of the workflow, the job and the step set to a fixed
#      word, three times: without reattest.jsonl and with an empty one they
#      must exit non-zero and print a line starting '::error::' that names
#      reattest.jsonl, and with a record of one line they must exit 0 and
#      print the marker (not ending within 20 seconds is a refusal too).
#      Example: '[ -s "$OUT/reattest.jsonl" ] || { : "::error::...";
#      exit 1; }', a ':' where the echo stood, reads right but prints
#      nothing, so the step goes red without saying why; its run without a
#      record is refused. Step summary prints 'not re-attested today'.
#      Example: valkey@sha256:1a2b...
#      failed with "compile"; the status is still built, its rows keep their
#      last known clocks, and the summary reads "1 digest(s) not re-attested
#      today: valkey@sha256:1a2b...". The if: of step status_previous (it
#      runs after a successful or failed re-attestation) is held by
#      scripts/lint-rescan-steps.sh;
#   R7 the fill-in is handed the ids the EPSS lookup asked for (cluster
#      3.6, second review): step enrich runs scripts/epss-lookup.sh
#      "$OUT/cves.txt" "$OUT/epss.json", and in the run block of step
#      refresh a command sets --epss "$OUT/epss.json" and every command
#      that does carries --asked "$OUT/cves.txt" too. Without --asked no
#      EPSS cell of an open issue is ever filled in;
#   R8 (time rule review of 2026-12-01, finding 5) the run block of step
#      scan calls scripts/compile-vex.sh, that command carries no fallback
#      (no "||" anywhere in it) and it starts with 'if ! ' (env assignments
#      are allowed before the script path): a failed VEX compile is a branch
#      the step takes by name, never an empty VEX directory that the scan
#      reads as "nothing to say", which would show every finding decided
#      not_affected as open again;
#   R9 (finding F25, cluster 3.7) the definition of a digest is read, never
#      taken from the repository's name (two definitions can publish to one
#      repository): in the run block of step scan a command calls
#      scripts/definition-of.sh, each such command starts with 'if ! ',
#      carries no fallback (no "||" anywhere in it) and, stripped, is exactly
#      if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then
#      (the two arguments and no third, nothing appended inside the command
#      substitution); every command calling
#      scripts/compile-vex.sh carries "$definition" "$digest" and not
#      "$name" "$digest"; a command calls scripts/scan-image.sh and every
#      such command carries "$ref" "$definition" and not "$ref" "$name". The
#      repository's short name stays the key of the files only. And the
#      workflow file never holds the text REATTEST_DEFINITION_OF, in a
#      comment either: scripts/reattest.sh asks the same helper as step
#      scan, and a replaced helper there would make the two disagree.
#   R10 (finding F58, Req 4.10) the rescan summary never prints 0 for a
#      compat check not made: in the run block of step authenticity a
#      command calls scripts/check-authenticity.sh and every such command
#      keeps its output with | tee "$OUT/authenticity.txt"; a command writes
#      lapsed= and every such command greps the script's closing line
#      ('^check-authenticity: ... lapsed compat review-by date') in
#      "$OUT/authenticity.txt", so lapsed stays empty when the script exited
#      before it (the active-set read refused, say); a command writes
#      compat_unevaluated= as the count of the compat records with
#      ok == null. In the run block of step summary no line naming
#      steps.authenticity.outputs.lapsed carries a fallback ("||"), the text
#      'compat review-by dates: not evaluated' is there and
#      steps.authenticity.outputs.compat_unevaluated is named. Example: a
#      run whose active-set read refused printed "0 lapsed"; it reads "not
#      evaluated".
# A call and its backslash-continued lines are one command, so "that line" in
# R2, R5, R6, R7, R8, R9 and R10 is the whole command and a "||" counts wherever it sits
# in it.
# Comment lines are dropped before the joining, so a comment is never a call.
#
# What this lint does not hold: it reads text, not shell, except the lines
# of step status up to its guard (R6, F71), which it runs.
#   For R1 to R5: a fallback written as 'if ! ...; then', or a ';' followed
#   by a second command, is not found. (R6's exact-command check does refuse
#   both for the status read.)
#   For every rule: continue-on-error on a step, a shell: override on the
#   step, and an if: that names the right step inside a larger expression
#   (one that is true without it) are not found.
#   For R6 also: a 'set +e' between the set -e line and the call, the call
#   inside a function that is invoked with a fallback, the variable
#   overwritten after the call, a gh call of the step's own other than
#   'gh issue list' and 'gh issue view' (gh api, for example), and the
#   conditions of steps other than 'status' (inactive, status_publish) are
#   not found. For the F71 part: the guard is found by its text (the first
#   line before the call that holds the test) and that line is read whole,
#   as the test and its group alone (a '!' before the test and an exit
#   after the '}' are refused); the lines from the step's first through it
#   are run with inputs the lint makes up in a temporary folder, not on a
#   runner with the day's files, so a guard inside an 'if' that is never
#   taken is refused (the run without a record reaches its end), while what
#   the step does after the guard is not run (that the build reads the
#   record is read from its --reattest-record). That the summary's words
#   are built from the record's failed lines (only the words are read) and
#   that the record handed on is the one step reattest wrote are not found.
#   In step status_publish the order is the order of the lines, not of
#   execution (a close inside a function defined above the create
#   and called after it would be refused; one defined below and called
#   before it is not found); that each closed issue first gets its comment,
#   that only the legacy issue is retitled, and what the branches taken
#   on a failed comment, retitle or close do are not read.
#   For R7 also: it holds that the two file names sit on the lines named,
#   not that the reporter is then called with that argument.
#   For R8 also: what the 'if ! ' branch does (the ::error:: line, the
#   append of each platform manifest to the record, the counter, the
#   'continue') is not read, so a branch that names nothing and scans on is
#   not found; neither is a ';' followed by a second command inside the
#   condition.
#   For R9 also: what the 'if ! ' branch of the definition read does is not
#   read, as for R8; that the read comes before the compile and the scan,
#   and that nothing overwrites the variable between them are not found.
#   For R10 also: that the grep sits in the condition of the lapsed write
#   (and not beside it), that the summary's branches are in the right order
#   and print the right outputs, and that rc is taken from the pipeline are
#   not found; the closing line's wording is held by
#   scripts/check-authenticity_test.sh, not here.
# The always() of the last step's if: is held by scripts/lint-rescan-steps.sh.
#
# Why a lint: the workflow itself is not run by any test, so nothing else
# would notice a fallback put back or a consumer keyed on another step.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); an
# unreadable file or a missing step id the rules need is a refusal by name,
# not a vacuous pass. Exit 1 on any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/rescan.yml}"
[ -f "$WF" ] || { echo "::error::lint-rescan-reads: ${WF} does not exist"; exit 1; }

python3 - "$WF" <<'PY'
import os, re, shlex, subprocess, sys, tempfile, yaml
path = sys.argv[1]
SCRIPT = "scripts/open-cve-issues.sh"
READS = {"issues_map": "map", "dedup": "filed", "refresh": "bodies"}  # step id -> mode (R1, R2)
CONSUMERS = {"reattest": "issues_map", "report": "dedup"}  # step id -> its read (R3)
SCAN = "scan"                                          # step id writing the record (R4)
RECORD = '"$OUT/unscanned.tsv"'
CHECK = "scripts/check-unscanned.sh"                   # the read back of the record (R5)
ENRICH, FILL = "enrich", "refresh"                     # the EPSS lookup and the fill-in (R7)
LOOKUP = 'scripts/epss-lookup.sh "$OUT/cves.txt" "$OUT/epss.json"'
EPSS_ARG, ASKED_ARG = '--epss "$OUT/epss.json"', '--asked "$OUT/cves.txt"'
STATUS_READ = "status_previous"                        # step id reading the status issue (R6)
STATUS = "status"                                      # step id consuming that read (R6)
STATUS_SCRIPT = "scripts/status-issue.sh"
STATUS_CALL = 'answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")'  # the whole command (R6, F72)
PUBLISH = "status_publish"                             # step id creating, editing and closing the status issues (R6, F72)
PUBLISH_SCRIPT = "scripts/status-publish.sh"
PUBLISH_CALL = 'scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"'  # the whole command (R6, F72)
ANSWER_WRITE = 'printf \'%s\\n\' "$answer" > "$OUT/status/answer.txt"'  # status_previous hands the answer on (R6, F72)
STATUS_TOOL = "cmd/rescan-status"                      # the status build of step status (R6, F71)
RECORD_ARG = '--reattest-record "$OUT/reattest.jsonl"'  # the re-attestation record handed to it (R6, F71)
RECORD_TEST = '[ -s "$OUT/reattest.jsonl" ]'           # the refusal of a missing or empty record before it (R6, F71)
# The inputs under OUT that the lines of step status above its guard ask
# for in the real workflow (.github/workflows/rescan.yml, step id status:
# the files its loop tests with '[ -e' and the folder it tests with '[ -d');
# the run of those lines gets a made-up copy of each, a name ending in '/'
# being a folder. A new check above the guard that asks for another input
# fails this rule until the input is added here (R6, F71).
GUARD_INPUTS = ("enumeration.tsv", "kev.json", "revocations.json", "status/previous.md", "reattest/")
GUARD_RECORD = '{"repository": "ghcr.io/example/valkey", "digest": "sha256:1a2b"}\n'  # a re-attestation record of one line (R6, F71)
GUARD_MARKER = "lint-rescan-reads-reached-the-end"     # echoed after the guard: the lines ran through it (R6, F71)
GUARD_WORD = "lint-rescan-reads"                       # the value of every env: name but OUT in that run (R6, F71)
GUARD_TIMEOUT = 20                                     # seconds; a run that does not end is refused (R6, F71)
NOT_REATTESTED = "not re-attested today"               # the summary's words for the digests whose re-attestation failed (R6, F71)
COMPILE = "scripts/compile-vex.sh"                     # the VEX compile of step scan (R8)
DEFINITION = "scripts/definition-of.sh"                # the definition of a digest in step scan (R9)
IMAGE_SCAN = "scripts/scan-image.sh"
COMPILE_ARGS, COMPILE_GUESS = '"$definition" "$digest"', '"$name" "$digest"'
SCAN_ARGS, SCAN_GUESS = '"$ref" "$definition"', '"$ref" "$name"'
DEFINITION_CALL = 'if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then'  # the whole command (R9)
OVERRIDE = "REATTEST_DEFINITION_OF"                    # the re-attestation's helper seam, the tests' only (R9)
AUTH, SUMMARY = "authenticity", "summary"              # the compat check and the summary line it feeds (R10)
AUTH_SCRIPT = "scripts/check-authenticity.sh"
AUTH_TEE = '| tee "$OUT/authenticity.txt"'
AUTH_TXT = '"$OUT/authenticity.txt"'
CLOSING = "lapsed compat review-by date"               # the script's closing line, which the lapsed write greps (R10)
UNEVAL_COUNT = 'select(.class == "compat" and .ok == null)'
LAPSED_OUT = "steps.authenticity.outputs.lapsed"
UNEVAL_OUT = "steps.authenticity.outputs.compat_unevaluated"
NOT_EVALUATED = "compat review-by dates: not evaluated"
# 'if ! ', then any env assignments, then the script path (R8)
COMPILE_IF = re.compile(r'''\s*if ! (?:[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|'[^']*'|[^\s"'])*\s+)*''' + re.escape(COMPILE) + r'(?:\s|;|$)')
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-rescan-reads: not parseable YAML: {e}")
    sys.exit(1)
by_id = {}
steps_of = {}  # step id -> the steps of the job that holds it
job_of = {}    # step id -> the job that holds it
for job in ((wf or {}).get("jobs") or {}).values():
    for s in ((job or {}).get("steps") or []):
        if s.get("id"):
            by_id[s["id"]] = s
            steps_of[s["id"]] = job["steps"]
            job_of[s["id"]] = job
def run_lines(step):
    # comment lines dropped first, then a line ending in a backslash is joined
    # with the next: a call and its continuation lines are one command
    out, cur = [], ""
    for l in str(step.get("run") or "").splitlines():
        if l.lstrip().startswith("#"):
            continue
        l = cur + (l.lstrip() if cur else l)
        if l.rstrip().endswith("\\"):
            cur = l.rstrip()[:-1].rstrip() + " "
            continue
        out.append(l)
        cur = ""
    if cur:
        out.append(cur)
    return out
def shell_words(line):
    # the line read as shell words: a quoted message stays one word, so a ';'
    # inside it is no separator; None for an unclosed quote
    lex = shlex.shlex(line, posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    try:
        return list(lex)
    except ValueError:
        return None
def exits_inside_group(line):
    # the line is the test and its '|| {' group alone (leading indentation
    # aside): nothing before the test (a '!' there runs the group when the
    # record is there) and nothing after the group's closing '}' (an exit
    # there, or with no braces, runs on every run); inside the group the
    # command right after the one printing '::error::' is 'exit N', N a
    # non-zero literal (exit 256 exits 0) (R6, F71)
    words, test = shell_words(line), shell_words(RECORD_TEST)
    if words is None or words[:len(test)] != test or words[len(test):len(test) + 2] != ["||", "{"]:
        return False
    start = end = len(test) + 2
    depth = 1
    while end < len(words):  # the '}' closing the group
        depth += {"{": 1, "}": -1}.get(words[end], 0)
        if depth == 0:
            break
        end += 1
    if end != len(words) - 1:  # no closing '}', or words after it
        return False
    group = words[start:end]
    i = next((i for i, w in enumerate(group) if "::error::" in w), len(group))
    while i < len(group) and group[i] not in (";", "&&"):
        if group[i] in ("}", "||", "|", "&", ")"):
            return False
        i += 1
    nxt = group[i + 1:i + 3]
    return len(nxt) == 2 and nxt[0] == "exit" and re.fullmatch(r"[0-9]+", nxt[1]) is not None and int(nxt[1]) % 256 != 0
def guard_prefix(step):
    # the step's run block as written, from its first line through the first
    # line holding RECORD_TEST before the first line calling STATUS_TOOL, with
    # the lines its trailing backslashes continue onto; comment lines are
    # neither the test nor the call. Returns (those lines, the guard as one
    # line for the messages), or None when there is no such line (R6, F71)
    raw = str(step.get("run") or "").splitlines()
    def code(l):
        return not l.lstrip().startswith("#")
    call = next((i for i, l in enumerate(raw) if code(l) and STATUS_TOOL in l), len(raw))
    test = next((i for i, l in enumerate(raw[:call]) if code(l) and RECORD_TEST in l), None)
    if test is None:
        return None
    end = test
    while end + 1 < len(raw) and raw[end].rstrip().endswith("\\"):
        end += 1
    return raw[:end + 1], " ".join(l.strip() for l in raw[test:end + 1])
def run_guard(lines, record, env):
    # runs the lines, then an echo of GUARD_MARKER, as 'bash <file>' in a
    # fresh temporary folder (the cwd and HOME) whose OUT holds a made-up
    # copy of each of GUARD_INPUTS and, unless record is None, reattest.jsonl
    # holding record; env holds the workflow's env: names, PATH is kept,
    # stdin is closed. Returns (exit code, stdout and stderr together), the
    # exit code None when the run did not end within GUARD_TIMEOUT (R6, F71)
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "OUT")
        for name in GUARD_INPUTS:
            p = os.path.join(out, name)
            if name.endswith("/"):
                os.makedirs(p, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w") as f:
                f.write("made up by lint-rescan-reads\n")
        if record is not None:
            with open(os.path.join(out, "reattest.jsonl"), "w") as f:
                f.write(record)
        script = os.path.join(tmp, "guard.sh")
        with open(script, "w") as f:
            f.write("\n".join(lines + [f"echo {GUARD_MARKER}"]) + "\n")
        env = dict(env, PATH=os.environ.get("PATH", os.defpath), HOME=tmp, OUT=out)
        try:
            p = subprocess.run(["bash", script], cwd=tmp, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, errors="replace", timeout=GUARD_TIMEOUT)
        except subprocess.TimeoutExpired:
            return None, ""
        return p.returncode, p.stdout
violations = 0
def err(msg):
    global violations
    print(f"::error file={path}::lint-rescan-reads: {msg}")
    violations += 1
for sid in list(READS) + list(CONSUMERS) + [SCAN, ENRICH, STATUS_READ, STATUS, PUBLISH, AUTH, SUMMARY]:
    if sid not in by_id:
        err(f"no step with `id: {sid}` in any job; the rules are measured on it")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
for sid, mode in READS.items():
    calls = [l for l in run_lines(by_id[sid]) if SCRIPT in l]
    want = f"{SCRIPT} {mode}"
    if not any(want in l for l in calls):
        err(f"step '{sid}' does not run '{want}'; the read of the cve issues goes through the tested script, which refuses on a failed read (F24, R1), and step 'dedup' reads every filed issue, open or closed, so a finding whose issue was closed is not filed again (F76, Req 6.65)")
    for l in calls:
        if "||" in l:
            err(f"step '{sid}' calls {SCRIPT} with a fallback ('||') on the line '{l.strip()}'; a failed read fails the step, it is never an empty answer (F24, R2)")
for sid, read in CONSUMERS.items():
    want = f"steps.{read}.outcome == 'success'"
    cond = str(by_id[sid].get("if") or "")
    if want not in cond:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"step '{sid}' {what}, which does not name {want}; it consumes that read and runs only when the read succeeded (F24, R3)")
scan_lines = run_lines(by_id[SCAN])
if not any(re.search(r'(?<!>)>\s*' + re.escape(RECORD), l) for l in scan_lines):
    err(f"step '{SCAN}' has no line truncating {RECORD} ('> {RECORD}'); the record of the failed scans starts empty on every run (F9, R4)")
if not any(f">> {RECORD}" in l for l in scan_lines):
    err(f"step '{SCAN}' has no line appending to the record ('>> {RECORD}'); a failed scan that is not recorded is not seen by the job's last step (F9, R4)")
compiles = [l for l in scan_lines if COMPILE in l]
if not compiles:
    err(f"step '{SCAN}' does not call {COMPILE}; the VEX of each digest is compiled before its platform manifests are scanned (time rule review, finding 5, R8)")
for l in compiles:
    if "||" in l:
        err(f"step '{SCAN}' calls {COMPILE} with a fallback ('||') in the command '{l.strip()}'; a failed compile is named and its platform manifests are not scanned, it is never an empty VEX directory (time rule review, finding 5, R8)")
    elif not COMPILE_IF.match(l):
        err(f"step '{SCAN}' calls {COMPILE} in the command '{l.strip()}', which does not start with 'if ! ' (env assignments allowed before the script path); a failed compile is a branch the step takes by name, the run block has no 'set -e' (time rule review, finding 5, R8)")
definitions = [l for l in scan_lines if DEFINITION in l]
if not definitions:
    err(f"step '{SCAN}' does not call {DEFINITION}; the definition of a digest is read from its build record, never taken from the repository's name (F25, R9)")
for l in definitions:
    if "||" in l:
        err(f"step '{SCAN}' calls {DEFINITION} with a fallback ('||') in the command '{l.strip()}'; a definition that cannot be read is named and the digest is not compiled or scanned, it is never a guessed name (F25, R9)")
    elif not l.lstrip().startswith("if ! "):
        err(f"step '{SCAN}' calls {DEFINITION} in the command '{l.strip()}', which does not start with 'if ! '; a failed read is a branch the step takes by name, the run block has no 'set -e' (F25, R9)")
    elif l.strip() != DEFINITION_CALL:
        err(f"step '{SCAN}' calls {DEFINITION} in the command '{l.strip()}', which is not exactly '{DEFINITION_CALL}'; the helper is asked with \"$repo\" \"$digest\" and nothing else, and nothing is appended inside the command substitution (F25, R9)")
if not any(IMAGE_SCAN in l for l in scan_lines):
    err(f"step '{SCAN}' does not call {IMAGE_SCAN}; the scan of each platform manifest is handed the definition {DEFINITION} read ({SCAN_ARGS}) (F25, R9)")
if OVERRIDE in open(path).read():
    err(f"the workflow names {OVERRIDE}; it replaces the helper of scripts/reattest.sh, which then no longer asks {DEFINITION} as step '{SCAN}' does, so the two could compile for different definitions (F25, R9)")
for script, want, guess in ((COMPILE, COMPILE_ARGS, COMPILE_GUESS), (IMAGE_SCAN, SCAN_ARGS, SCAN_GUESS)):
    for l in (l for l in scan_lines if script in l):
        if want not in l or guess in l:
            err(f"step '{SCAN}' calls {script} in the command '{l.strip()}', which does not carry {want} (or carries {guess}); the script is handed the definition {DEFINITION} read, the repository's name is the key of the files only (F25, R9)")
last = steps_of[SCAN][-1]
last_name = last.get("name") or last.get("id") or "(unnamed)"
checks = [l for l in run_lines(last) if CHECK in l]
want = f"{CHECK} {RECORD}"
if not any(want in l for l in checks):
    err(f"the last step of the job that holds step '{SCAN}', '{last_name}', does not run '{want}'; the record of the failed scans is read back last, after everything else has run (F9, R5)")
for l in checks:
    if "||" in l:
        err(f"step '{last_name}' calls {CHECK} with a fallback ('||') on the line '{l.strip()}'; a recorded failed scan fails the run (F9, R5)")
status_lines = run_lines(by_id[STATUS_READ])
status_calls = [l for l in status_lines if STATUS_SCRIPT in l]
want = f'{STATUS_SCRIPT} "$OUT/status/previous.md"'
if not any(want in l for l in status_calls):
    err(f"step '{STATUS_READ}' does not run '{want}'; the read of the one open status issue goes through the tested script, which retries, fails by name and refuses more than one marked issue (F4, R6)")
for l in status_calls:
    if "||" in l:
        err(f"step '{STATUS_READ}' calls {STATUS_SCRIPT} with a fallback ('||') on the line '{l.strip()}'; a failed lookup fails the step, it is never \"no status issue yet\" (F4, R6)")
    elif l.strip() != STATUS_CALL:
        err(f"step '{STATUS_READ}' calls {STATUS_SCRIPT} in the command '{l.strip()}', which is not exactly '{STATUS_CALL}'; inside a list or as an argument a failed lookup does not fail the step (F4, R6)")
first_call = next((i for i, l in enumerate(status_lines) if STATUS_SCRIPT in l), len(status_lines))
if not any(re.match(r'\s*set\s+-[A-Za-z]*e', l) for l in status_lines[:first_call]):
    err(f"step '{STATUS_READ}' has no line 'set -e...' (set -e or set -euo pipefail) before the call of {STATUS_SCRIPT}; the job's shell is 'bash {{0}}', so only that line makes a failed lookup fail the step (F4, R6)")
for own in ("gh issue list", "gh issue view"):
    if any(own in l for l in status_lines):
        err(f"step '{STATUS_READ}' holds a '{own}' of its own; the status issue is read by {STATUS_SCRIPT} alone (F4, R6)")
want = f"steps.{STATUS_READ}.outcome == 'success'"
cond = str(by_id[STATUS].get("if") or "")
if want not in cond:
    what = "declares no if:" if not cond else f"has if: '{cond}'"
    err(f"step '{STATUS}' {what}, which does not name {want}; it consumes the status issue read and runs only when the read succeeded (F4, R6)")
build_lines = run_lines(by_id[STATUS])
builds = [i for i, l in enumerate(build_lines) if STATUS_TOOL in l]
if not builds:
    err(f"step '{STATUS}' does not call {STATUS_TOOL}; the status is built by the tested tool, handed the re-attestation record as {RECORD_ARG} (F71, Req 6.63, R6)")
for i in builds:
    if RECORD_ARG not in build_lines[i]:
        err(f"step '{STATUS}' calls {STATUS_TOOL} in the command '{build_lines[i].strip()}' without {RECORD_ARG}; each digest's attestation, and the last known clocks of a digest not re-attested today, are read from that record (F71, Req 6.63, R6)")
first_build = builds[0] if builds else len(build_lines)
guards = [l for l in build_lines[:first_build] if RECORD_TEST in l]
found = guard_prefix(by_id[STATUS])
if found is None:
    err(f"step '{STATUS}' has no line testing {RECORD_TEST} before its call of {STATUS_TOOL}; scripts/reattest.sh's exit 2 (unusable inputs) writes no line, so a missing or empty record is refused by name, never read as every digest missing ('[ -e' lets an empty record through) (F71, Req 6.63, R6)")
elif not any("::error::" in l for l in guards):
    err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{guards[0].strip()}', which prints no '::error::' line; a missing or empty record is refused by name (F71, Req 6.63, R6)")
for l in (l for l in guards if "::error::" in l and not exits_inside_group(l)):
    err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{l.strip()}', which is not the test and its '|| {{ ...; }}' group alone with the '::error::' followed by 'exit N', N non-zero, inside the group; the line must be exactly '{RECORD_TEST} || {{ echo \"::error::...\"; exit 1; }}', leading indentation aside, nothing before the test and nothing after the group's closing '}}'. With no exit the step prints the refusal and goes on, and {STATUS_TOOL} then fails on the missing record without the guard's name ('exit 0' and a bare 'exit', the echo's status, go on too); a '!' before the test runs the group when the record is there; and an exit outside the group ('|| echo \"::error::...\"; exit 1', '... && exit 1' or '...; exit 1; }}; exit 1') runs on every run, also on a day the record is there, so the status is never built (F71, Req 6.63, R6)")
if found is not None:
    # the guard is run, not only read: the lines from the step's first
    # through the guard, without a record, with an empty one and with one of
    # one line (R6, F71)
    lines, guard = found
    holders = (wf, job_of[STATUS], by_id[STATUS])
    env = {str(k): GUARD_WORD for h in holders if isinstance(h.get("env"), dict) for k in h["env"] if str(k) != "OUT"}
    inputs = ", ".join(GUARD_INPUTS)
    def ran(what):
        return f"the step's lines from its first through this test, run under bash {what} in a temporary folder whose OUT holds made-up copies of {inputs},"
    for what, record in (("without a re-attestation record", None), ("with an empty re-attestation record", "")):
        rc, out = run_guard(lines, record, env)
        named = any(l.startswith("::error::") and "reattest.jsonl" in l for l in out.splitlines())
        if rc is None:
            happened = f"do not end within {GUARD_TIMEOUT} seconds"
        elif rc == 0:
            happened = "exit 0" + ("" if named else " and print no line starting '::error::' that names reattest.jsonl")
        elif not named:
            happened = f"exit {rc} and print no line starting '::error::' that names reattest.jsonl"
        else:
            continue
        err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{guard}'; {ran(what)} {happened}; a missing or empty record fails the step and is named in an '::error::' line that names reattest.jsonl, since scripts/reattest.sh's exit 2 (unusable inputs) writes no line and a red step that does not say why is not a refusal by name (F71, Req 6.63, R6)")
    rc, out = run_guard(lines, GUARD_RECORD, env)
    if rc != 0 or GUARD_MARKER not in out.splitlines():
        last_out = (out.strip().splitlines() or [""])[-1]
        if rc is None:
            happened = f"do not end within {GUARD_TIMEOUT} seconds"
        else:
            happened = f"exit {rc} without reaching their end" + (f", their last line of output '{last_out}'" if last_out else "")
        err(f"step '{STATUS}' tests {RECORD_TEST} before its call of {STATUS_TOOL} in '{guard}'; {ran('with a re-attestation record of one line')} {happened}; on a day the record is there the guard lets the step go on to the build, else the status is never built (a check above the guard that asks for an input the lint does not make up is added to GUARD_INPUTS in this lint) (F71, Req 6.63, R6)")
prev_lines = run_lines(by_id[STATUS_READ])
if not any(l.strip() == ANSWER_WRITE for l in prev_lines):
    err(f"step '{STATUS_READ}' has no line '{ANSWER_WRITE}'; the publish step reads the lookup's whole answer (its close and legacy lines) from that file (F72, R6)")
pub_lines = run_lines(by_id[PUBLISH])
pub_calls = [i for i, l in enumerate(pub_lines) if PUBLISH_SCRIPT in l]
if not pub_calls:
    err(f"step '{PUBLISH}' does not run '{PUBLISH_CALL}'; the publish (create first, then note, legacy title and close) is the tested script, never inline shell (F72, review of PR B finding 3, R6)")
for i in pub_calls:
    l = pub_lines[i]
    if "||" in l:
        err(f"step '{PUBLISH}' calls {PUBLISH_SCRIPT} with a fallback ('||') in the command '{l.strip()}'; a failed publish fails the step by name (F72, R6)")
    elif l.strip() != PUBLISH_CALL:
        err(f"step '{PUBLISH}' calls {PUBLISH_SCRIPT} in the command '{l.strip()}', which is not exactly '{PUBLISH_CALL}'; the script is handed the answer file, the new body, the month and the previous body, and its url= line goes to GITHUB_OUTPUT (F72, R6)")
if pub_calls:
    first = pub_calls[0]
    if not any(re.match(r'\s*set\s+-[A-Za-z]*e', l) for l in pub_lines[:first]):
        err(f"step '{PUBLISH}' has no line 'set -e...' before its call of {PUBLISH_SCRIPT}; the job's shell is 'bash {{0}}', so only that line makes a failed publish fail the step (F72, R6)")
for l in pub_lines:
    if re.search(r'(^|[\s;|&(])gh\s', l):
        err(f"step '{PUBLISH}' runs '{l.strip()}', a gh call of its own; every create, edit, note and close of the status issues is made by {PUBLISH_SCRIPT}, where its order is tested (F72, review of PR B finding 3, R6)")
if not any(LOOKUP in l for l in run_lines(by_id[ENRICH])):
    err(f"step '{ENRICH}' does not run '{LOOKUP}'; the list the EPSS lookup asks is the one step '{FILL}' hands the reporter as {ASKED_ARG} (F18, R7)")
epss_lines = [l for l in run_lines(by_id[FILL]) if EPSS_ARG in l]
if not epss_lines:
    err(f"step '{FILL}' has no line setting {EPSS_ARG} together with {ASKED_ARG}; without the asked ids no EPSS cell of an open issue is filled in (F18, R7)")
for l in epss_lines:
    if ASKED_ARG not in l:
        err(f"step '{FILL}' sets {EPSS_ARG} without {ASKED_ARG} on the line '{l.strip()}'; the reporter fills in an EPSS cell only for an id the lookup asked, and that list is cves.txt (F18, R7)")
auth_lines = run_lines(by_id[AUTH])
auth_calls = [l for l in auth_lines if AUTH_SCRIPT in l]
if not auth_calls:
    err(f"step '{AUTH}' does not call {AUTH_SCRIPT}; the compat review-by dates are read from its records and its closing line (F58, Req 4.10, R10)")
for l in auth_calls:
    if AUTH_TEE not in l:
        err(f"step '{AUTH}' calls {AUTH_SCRIPT} in the command '{l.strip()}' without '{AUTH_TEE}'; the script's output is kept so the lapsed write can grep its closing line (F58, Req 4.10, R10)")
lapsed_writes = [l for l in auth_lines if re.search(r'(?<![A-Za-z_])lapsed=', l)]
if not lapsed_writes:
    err(f"step '{AUTH}' writes no lapsed= output; the summary reads it (F58, Req 4.10, R10)")
for l in lapsed_writes:
    if not ("grep" in l and "^check-authenticity: " in l and CLOSING in l and AUTH_TXT in l):
        err(f"step '{AUTH}' writes lapsed= in the command '{l.strip()}', which does not grep the script's closing line ('^check-authenticity: ... {CLOSING}(s)') in {AUTH_TXT}; written unguarded, a script that exited before its compat loop reads as 0 lapsed (F58, Req 4.10, R10)")
if not any("compat_unevaluated=" in l and UNEVAL_COUNT in l for l in auth_lines):
    err(f"step '{AUTH}' writes no compat_unevaluated= output counting the compat records not evaluated ({UNEVAL_COUNT}); a chart.yaml that does not parse would read as 0 lapsed (F58, Req 4.10, R10)")
summary_lines = run_lines(by_id[SUMMARY])
for l in summary_lines:
    if LAPSED_OUT in l and "||" in l:
        err(f"step '{SUMMARY}' names {LAPSED_OUT} with a fallback ('||') on the line '{l.strip()}'; an empty lapsed is a compat check not made, never 0 lapsed (F58, Req 4.10, R10)")
if not any(NOT_EVALUATED in l for l in summary_lines):
    err(f"step '{SUMMARY}' never prints '{NOT_EVALUATED}'; a compat check not made is said by name (F58, Req 4.10, R10)")
if not any(UNEVAL_OUT in l for l in summary_lines):
    err(f"step '{SUMMARY}' does not name {UNEVAL_OUT}; the charts whose compat review-by date was not evaluated are counted, never 0 lapsed (F58, Req 4.10, R10)")
if not any(NOT_REATTESTED in l for l in summary_lines):
    err(f"step '{SUMMARY}' never prints '{NOT_REATTESTED}'; the summary's status line names the digests whose re-attestation failed, read from the record's failed lines (F71, Req 6.63, R6)")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
print(f"lint-rescan-reads: {len(READS)} read(s) of the cve issues go through {SCRIPT} with no fallback, {len(CONSUMERS)} consumer(s) are keyed on their read's success, the record of the failed scans is held (written by step '{SCAN}', read back by the job's last step through {CHECK}), the status issue is read by step '{STATUS_READ}' through {STATUS_SCRIPT} with no fallback, as the exact assignment after a 'set -e...' line, step '{STATUS}' keyed on its success and refusing a missing or empty re-attestation record by name (a line that is {RECORD_TEST} and its '|| {{ ...; }}' group alone, its '::error::' and a non-zero exit inside the group; the lines through it, run under bash, exit non-zero with an '::error::' line naming reattest.jsonl without a record and with an empty one, and run to their end with a record of one line) before it calls {STATUS_TOOL} with {RECORD_ARG}, step '{STATUS_READ}' hands the answer on in a file and step '{PUBLISH}' runs exactly '{PUBLISH_CALL}' with no gh call of its own, step '{FILL}' hands the reporter the ids step '{ENRICH}' asked ({ASKED_ARG} beside {EPSS_ARG}), and step '{SCAN}' calls {COMPILE} with no fallback inside 'if ! ', reads the definition of a digest through {DEFINITION} as the exact command '{DEFINITION_CALL}' and hands it to {COMPILE} ({COMPILE_ARGS}) and {IMAGE_SCAN} ({SCAN_ARGS}), the workflow never names {OVERRIDE}, and step '{SUMMARY}' says '{NOT_EVALUATED}' for a compat check step '{AUTH}' did not finish or count (no fallback on {LAPSED_OUT}) and '{NOT_REATTESTED}' for the digests whose re-attestation failed")
PY
