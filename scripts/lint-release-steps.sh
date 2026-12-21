#!/usr/bin/env bash
# lint-release-steps.sh [workflow]
#
# Req 2.26: in the build workflow's release job the rule is the opposite of the
# rescan workflow's (review disposition D1, scripts/lint-rescan-steps.sh). A
# pushed digest whose release-time scan produced no report, or left a platform
# manifest unscanned, is signed by nothing, attested by nothing and carries no
# tag. GitHub's default step condition is success(), which is false after any
# earlier failure, and that default is exactly the fail-closed behaviour the
# release wants: the fail-closed gate, the per-manifest report attestations,
# the OpenVEX compilation, the signing and the tagging are all stopped by a
# failed scan. The rule this lint holds: every step after the step whose id is
# `relscan` keeps that default, so none of them declares a condition
# containing `always()`, `failure()`, `!cancelled()` or `success() ||`, each of
# which would publish the digest anyway. Nor does any of them, or the scan
# step itself, carry `continue-on-error:` with a value other than a literal
# false (F48): GitHub counts such a step as passed when it fails, so success()
# stays true and the steps after a failed scan or a failed gate would publish
# the digest all the same. An expression is refused too, since its value is
# not known here. The scan step's own condition is not judged by the first
# rule. Steps before the scan are not judged by these two rules: most are the
# producers (metadata, build, manifest enumeration), and the start-up check
# `smokerel` has its own contract below, which refuses `continue-on-error:`
# there too (F48, Req 5.11).
#
# The same job, the release job that runs the definitions matrix, is held to
# two more rules. Req 2.33: no two runs tag one definition at once, so the job
# carries `concurrency:` as a mapping with cancel-in-progress false (a leg
# cancelled halfway through its tags would leave them split), queue: max
# (without it GitHub keeps one pending job per group, so a re-run of an older
# valkey leg cancels a newer valkey release waiting there, which never tags;
# with it up to 100 wait in order, github/docs
# data/reusables/actions/actions-group-concurrency.md; cluster 3.17b F1) and
# a group of the shape
# ${{ github.ref == 'refs/heads/main' && <main side> || <other side> }}: the
# main side contains matrix.name and not github.run_id, so the nightly, a
# merge to main, a dispatch and a re-run of one definition on main queue
# behind each other; the other side contains matrix.name and github.run_id,
# so a pull request's leg never waits in, cancels or is cancelled from a
# definition's release queue, and the legs of one pull request never share a
# group (cluster 3.17b F3). A concurrency written as a plain string, a job
# with no group, a group without matrix.name (on the whole or on either
# side), a group a pull request shares with the release (such as plain
# release-${{ matrix.name }}), a main side unique per run, an other side
# without github.run_id, cancel-in-progress true, a group without queue: max,
# or a workflow-level concurrency block (which queues or cancels whole runs,
# every definition with them) is refused by name. Req 2.34 to 2.36 wired: the step "apply definition-derived tags"
# exists, runs exactly `scripts/apply-tags.sh` (no expression spliced into
# the shell, no inline tagging), has in env IMAGE ${{ steps.meta.outputs.image }},
# DIGEST ${{ steps.build.outputs.digest }}, TAGS ${{ steps.meta.outputs.tags }},
# NAME ${{ matrix.name }} and RUN_SHA ${{ github.sha }} (an empty value or one
# from elsewhere is refused by its name), requires github.ref ==
# 'refs/heads/main' in its condition (one of the and-ed terms at the top
# level, with no top-level ||, so the condition is false whenever the ref is
# not main; cluster 3.17b F9), and comes after a step of the job that
# installs crane (`install-tool.sh crane`), which the script calls.
#
# Req 5.11, 5.12: on a pull request the same job starts the image its build
# loaded once, before the scans, through scripts/smoke.sh (task 17.5). A
# release job without the step whose id is `smoke` is refused by name: its
# pull requests would scan and pass an image nobody ever started. The step is
# held to its contract whole, one ::error per deviation: it stands after the
# step with id `build` (before it there is no image) and before the step with
# id `localreg` (after it the scans read an image nobody started); its
# condition is exactly github.event_name == 'pull_request' (the one event
# whose build loads the image, the default success() kept, so a failed build
# starts nothing); its env holds REF ${{ steps.build.outputs.imageid }}, the
# loaded image by its id, so docker can never pull a published image of the
# same tag instead, and NAME ${{ matrix.name }}, the definition whose check
# the start must print (Req 5.12); its run is exactly
# scripts/smoke.sh . "$NAME" "$REF" linux/amd64, no expression spliced into
# the shell, linux/amd64 the one platform a pull request builds and loads.
# On main the same job starts every platform the release pushed, through the
# step whose id is `smokerel`, held the same way: missing, it is refused by
# name; it stands after the step with id `manifests` (before it the release
# has not read the pushed index) and before the step with id `relscan` (after
# it the scan reads a digest nobody started); its condition is the manifests
# step's, compared without blanks, so it runs exactly when the release
# enumerates the manifests and a nightly the comparator discards starts
# nothing; its env holds REF
# ${{ steps.meta.outputs.image }}@${{ steps.build.outputs.digest }}, the
# pushed index by its digest, PLATFORMS ${{ steps.meta.outputs.platforms }},
# every platform the definition declares, and NAME ${{ matrix.name }}
# (Req 5.12); its run is exactly the three lines
#   rc=0
#   for p in ${PLATFORMS//,/ }; do scripts/smoke.sh . "$NAME" "$REF" "$p" || rc=1; done
#   exit "$rc"
# blanks around the whole stripped, so every platform is started, even after
# one fails (GitHub's default shell is bash -e), and the step fails if any
# did; and it carries no `continue-on-error:` with a value other than a
# literal false (F48), since GitHub would count the failed step as passed and
# the release would scan, sign and tag an image that did not start.
#
# Req 5.14: on a pull request a changed check builds its definition, as an
# accepted-risk file builds its image (Req 6.9). The job holding the step
# whose id is `detect` (the affected definitions) must have, each as one line
# of that step's run, blanks around it stripped, exactly
#   git show "origin/${BASE_REF}:catalogue-policy.yaml" > "${RUNNER_TEMP}/base-policy.yaml"
#   names="$names $(smoke_changed "${RUNNER_TEMP}/base-policy.yaml" catalogue-policy.yaml)"
# The first writes the base's policy file; the second adds the definitions
# whose check differs between it and the head's (scripts/definition-lib.sh).
# Without the second a pull request that only edits a check builds nothing,
# and a text the image never prints is found at that image's next build, on
# main; without the first smoke_changed reads a base file nobody wrote, so it
# fails, or one left there from elsewhere, and builds the wrong definitions.
# Each line is held whole, not as a substring, and each missing one is its
# own error, so a line commented out, or a call that compares the head with
# itself (smoke_changed "catalogue-policy.yaml" catalogue-policy.yaml), is
# refused by name. A workflow with no step `detect` is refused too.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); a
# missing `relscan` step or an unreadable file is a refusal, not a vacuous
# pass, because a lint that cannot find the boundary it measures from has
# judged no step at all.
# Exit 1 on any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/build.yml}"
[ -f "$WF" ] || { echo "::error::lint-release-steps: ${WF} does not exist; the rule needs the workflow it is measured in (Req 2.26)"; exit 1; }

python3 - "$WF" <<'PY'
import re, sys, yaml
path = sys.argv[1]
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-release-steps: not parseable YAML: {e} (Req 2.26)")
    sys.exit(1)
jobs = (wf or {}).get("jobs") or {}
scan_job = next((n for n, j in jobs.items() if any(s.get("id") == "relscan" for s in ((j or {}).get("steps") or []))), None)
if scan_job is None:
    print(f"::error file={path}::lint-release-steps: no step with `id: relscan` in any job; the rule needs the boundary it is measured from, so a workflow whose release job never scans the pushed digest is refused and no step count is reported (Req 2.26)")
    sys.exit(1)
steps = jobs[scan_job].get("steps") or []
scan = next(i for i, s in enumerate(steps) if s.get("id") == "relscan")
# Each of these escapes the default success() condition, so the step would run
# even though the release-time scan it depends on failed.
ESCAPES = ("always()", "failure()", "!cancelled()", "success() ||")
violations = 0
later = steps[scan + 1:]
for s in later:
    name = s.get("name") or s.get("uses") or "<unnamed>"
    cond = str(s.get("if") or "")
    compact = "".join(cond.split())
    hit = next((e for e in ESCAPES if e.replace(" ", "") in compact), None)
    if hit:
        print(f"::error file={path}::lint-release-steps: step '{name}' has if: '{cond}', whose {hit} escapes GitHub's default success() condition; every step after `relscan` stays stopped by a failed release-time scan, because a digest whose scan produced no report is signed by nothing, attested by nothing and carries no tag (Req 2.26)")
        violations += 1
# The scan step is judged here too: its failure is what stops the later steps.
for s in steps[scan:]:
    name = s.get("name") or s.get("uses") or "<unnamed>"
    coe = s.get("continue-on-error", False)
    if coe is not False and coe != "false":
        print(f"::error file={path}::lint-release-steps: step '{name}' has continue-on-error: '{coe}', so GitHub counts it as passed when it fails and success() stays true for every step after it; neither `relscan` nor any step after it carries the key with a value other than false, because a digest a failed step should have stopped would be signed, attested and tagged all the same (F48, Req 2.26)")
        violations += 1

def err(msg):
    global violations
    print(f"::error file={path}::lint-release-steps: {msg}")
    violations += 1

def compact(v):
    return "".join(str(v).split())

def top_split(expr, op):
    # Splits expr on op where it stands outside parentheses and quotes.
    parts, depth, quote, cur, i = [], 0, False, "", 0
    while i < len(expr):
        c = expr[i]
        if c == "'":
            quote = not quote
        elif not quote and c == "(":
            depth += 1
        elif not quote and c == ")":
            depth -= 1
        if not quote and depth == 0 and expr.startswith(op, i):
            parts.append(cur); cur = ""; i += len(op); continue
        cur += c; i += 1
    return parts + [cur]

def main_required(cond):
    # True when the condition is false whenever github.ref is not
    # refs/heads/main: no top-level ||, and the main test is one of the
    # top-level and-ed terms (&& binds tighter than ||).
    c = compact(cond)
    m = re.fullmatch(r"\$\{\{(.*)\}\}", c)
    if m:
        c = m.group(1)
    if len(top_split(c, "||")) > 1:
        return False
    return "github.ref=='refs/heads/main'" in top_split(c, "&&")

# Req 2.33: one release of a definition at a time.
if "concurrency" in (wf or {}):
    err("a workflow-level concurrency block queues or cancels whole runs, every definition with them; the group belongs on the release job, keyed by matrix.name (Req 2.33)")
conc = jobs[scan_job].get("concurrency")
if conc is not None and not isinstance(conc, dict):
    err(f"job '{scan_job}' has concurrency: '{conc}'; concurrency must be a mapping with group, cancel-in-progress and queue, since a plain string leaves cancel-in-progress and queue at GitHub's defaults (Req 2.33)")
elif not isinstance(conc, dict) or not conc.get("group"):
    err(f"job '{scan_job}' has no concurrency group, so two runs can tag one definition at once; it needs a concurrency mapping with group: ${{{{ github.ref == 'refs/heads/main' && format('release-{{0}}', matrix.name) || format('build-{{0}}-{{1}}', matrix.name, github.run_id) }}}}, cancel-in-progress: false and queue: max (Req 2.33)")
else:
    group = conc.get("group")
    split = re.fullmatch(r"\$\{\{github\.ref=='refs/heads/main'&&(.+?)\|\|(.+)\}\}", compact(group))
    if "matrix.name" not in compact(group):
        err(f"job '{scan_job}' concurrency group '{group}' does not contain matrix.name, so it does not key one queue per definition (Req 2.33)")
    elif split is None:
        err(f"job '{scan_job}' concurrency group '{group}' is the same for a pull request's leg as for a release on main, so a pull request's leg waits behind a running release of its definition and can cancel a waiting one or be cancelled by it; it needs group: ${{{{ github.ref == 'refs/heads/main' && format('release-{{0}}', matrix.name) || format('build-{{0}}-{{1}}', matrix.name, github.run_id) }}}} (Req 2.33)")
    else:
        main_side, other_side = split.groups()
        if "matrix.name" not in main_side:
            err(f"job '{scan_job}' concurrency group '{group}' leaves matrix.name out of its refs/heads/main side, so every definition on main waits in one queue (Req 2.33)")
        if "github.run_id" in main_side:
            err(f"job '{scan_job}' concurrency group '{group}' is unique per run on its refs/heads/main side, so the nightly and a merge to main can tag one definition at once (Req 2.33)")
        if "github.run_id" not in other_side:
            err(f"job '{scan_job}' concurrency group '{group}' lacks github.run_id on its side for runs off refs/heads/main, so a pull request's leg can share a definition's release queue, wait behind it and cancel or be cancelled from it (Req 2.33)")
        if "matrix.name" not in other_side:
            err(f"job '{scan_job}' concurrency group '{group}' leaves matrix.name out of its side for runs off refs/heads/main, so every leg of one pull request shares one group and they wait on or cancel each other (Req 2.33)")
    if conc.get("cancel-in-progress") not in (None, False, "false"):
        err(f"job '{scan_job}' has cancel-in-progress: {conc.get('cancel-in-progress')}; a leg cancelled halfway through its tags leaves them split, so it stays false (Req 2.33)")
    if str(conc.get("queue")) != "max":
        err(f"job '{scan_job}' concurrency has no queue: max, so GitHub keeps one pending job per group and a newer arrival cancels the one waiting (a re-run of an older valkey leg cancels a newer valkey release, which then never tags); it needs queue: max (Req 2.33)")

# Req 2.34 to 2.36: the tag step runs scripts/apply-tags.sh.
TAG = "apply definition-derived tags"
ti = next((i for i, s in enumerate(steps) if str(s.get("name") or "").startswith(TAG)), None)
if ti is None:
    err(f"job '{scan_job}' has no step '{TAG}', so nothing here holds how the tags move (Req 2.34 to 2.36)")
else:
    tag = steps[ti]
    tname = tag.get("name")
    if str(tag.get("run") or "").strip() != "scripts/apply-tags.sh":
        err(f"step '{tname}' must run exactly scripts/apply-tags.sh, with no expression in run: and no inline tagging (Req 2.34 to 2.36)")
    env = tag.get("env") or {}
    missing = [k for k in ("IMAGE", "DIGEST", "TAGS", "NAME", "RUN_SHA") if k not in env]
    if missing:
        err(f"step '{tname}' has no {', '.join(missing)} in env; scripts/apply-tags.sh reads them (Req 2.34)")
    if "RUN_SHA" in env and compact(env["RUN_SHA"]) != "${{github.sha}}":
        err(f"step '{tname}' sets RUN_SHA to '{env['RUN_SHA']}'; it is github.sha, the commit the leg was built from (Req 2.34)")
    # The values the release step's earlier steps produce (cluster 3.17b F9).
    WANT = {"IMAGE": "steps.meta.outputs.image", "DIGEST": "steps.build.outputs.digest",
            "TAGS": "steps.meta.outputs.tags", "NAME": "matrix.name"}
    for k, src in WANT.items():
        if k in env and compact(env[k] if env[k] is not None else "") != "${{" + src + "}}":
            err(f"step '{tname}' sets {k} to '{env[k] if env[k] is not None else ''}'; it is ${{{{ {src} }}}} (Req 2.34)")
    if not main_required(tag.get("if") or ""):
        err(f"step '{tname}' does not require the condition github.ref == 'refs/heads/main' (it must be one of the and-ed terms of its if:, with no top-level ||), so a run off main could move a tag (Req 2.34)")
    if not any(re.search(r"install-tool\.sh\s+crane\b", str(s.get("run") or "")) for s in steps[:ti]):
        err(f"no step before '{tname}' installs crane (install-tool.sh crane), which scripts/apply-tags.sh calls (Req 2.36)")

# Req 5.11, 5.12: the pull request's start, held to its contract whole.
def step_at(sid):
    return next((i for i, s in enumerate(steps) if s.get("id") == sid), None)
si, bi, li = step_at("smoke"), step_at("build"), step_at("localreg")
SMOKE_RUN = 'scripts/smoke.sh . "$NAME" "$REF" linux/amd64'
if si is None:
    err(f"job '{scan_job}' has no step with id: smoke, so a pull request scans and passes an image nobody started once; it needs the step that runs scripts/smoke.sh on the image the build loaded, before the scans (Req 5.11)")
else:
    smoke = steps[si]
    sname = smoke.get("name") or "<unnamed>"
    if bi is None or li is None or not bi < si < li:
        err(f"step '{sname}' (id: smoke) must stand after the step with id: build and before the step with id: localreg: before the build there is no image to start, after the local registry the scans read an image nobody started (Req 5.11)")
    if compact(smoke.get("if") or "") != "github.event_name=='pull_request'":
        err(f"step '{sname}' (id: smoke) has if: '{smoke.get('if') or ''}'; it is exactly github.event_name == 'pull_request', the one event whose build loads the image into the daemon, and keeps the default success(), so a failed build starts nothing (Req 5.11)")
    senv = smoke.get("env") or {}
    if compact(senv.get("REF") or "") != "${{steps.build.outputs.imageid}}":
        err(f"step '{sname}' (id: smoke) sets REF to '{senv.get('REF') or ''}'; it is ${{{{ steps.build.outputs.imageid }}}}, the image the build loaded, by its id, so docker can never pull a published image of the same tag instead (Req 5.11)")
    if compact(senv.get("NAME") or "") != "${{matrix.name}}":
        err(f"step '{sname}' (id: smoke) sets NAME to '{senv.get('NAME') or ''}'; it is ${{{{ matrix.name }}}}, the definition whose check the start must print and whose name its failure carries (Req 5.12)")
    if str(smoke.get("run") or "").strip() != SMOKE_RUN:
        err(f"step '{sname}' (id: smoke) must run exactly {SMOKE_RUN}, with no expression spliced into the shell and linux/amd64, the one platform a pull request builds and loads (Req 5.11)")

# Req 5.11, 5.12: the release's start, every platform, held to its contract whole.
ri, mi = step_at("smokerel"), step_at("manifests")
REL_RUN = 'rc=0\nfor p in ${PLATFORMS//,/ }; do scripts/smoke.sh . "$NAME" "$REF" "$p" || rc=1; done\nexit "$rc"'
if ri is None:
    err(f"job '{scan_job}' has no step with id: smokerel, so main scans, signs and tags platforms nobody started once; it needs the step that runs scripts/smoke.sh on every platform of the pushed digest, after the manifests and before the release-time scan (Req 5.11)")
else:
    rel = steps[ri]
    rname = rel.get("name") or "<unnamed>"
    if mi is None or not mi < ri < scan:
        err(f"step '{rname}' (id: smokerel) must stand after the step with id: manifests and before the step with id: relscan: before the manifests the release has not read the pushed index, after the scan a digest nobody started is scanned (Req 5.11)")
    if mi is not None and compact(rel.get("if") or "") != compact(steps[mi].get("if") or ""):
        err(f"step '{rname}' (id: smokerel) has if: '{rel.get('if') or ''}'; it is the manifests step's, '{steps[mi].get('if') or ''}', so it runs exactly when the release enumerates the manifests and a nightly the comparator discards starts nothing (Req 5.11)")
    renv = rel.get("env") or {}
    if compact(renv.get("REF") or "") != "${{steps.meta.outputs.image}}@${{steps.build.outputs.digest}}":
        err(f"step '{rname}' (id: smokerel) sets REF to '{renv.get('REF') or ''}'; it is ${{{{ steps.meta.outputs.image }}}}@${{{{ steps.build.outputs.digest }}}}, the pushed index by its digest, as the manifests step reads it, so docker never pulls an image this run did not build (Req 5.11)")
    if compact(renv.get("PLATFORMS") or "") != "${{steps.meta.outputs.platforms}}":
        err(f"step '{rname}' (id: smokerel) sets PLATFORMS to '{renv.get('PLATFORMS') or ''}'; it is ${{{{ steps.meta.outputs.platforms }}}}, every platform the definition declares, so none is published unstarted (Req 5.11)")
    if compact(renv.get("NAME") or "") != "${{matrix.name}}":
        err(f"step '{rname}' (id: smokerel) sets NAME to '{renv.get('NAME') or ''}'; it is ${{{{ matrix.name }}}}, the definition whose check the start must print and whose name its failure carries (Req 5.12)")
    if str(rel.get("run") or "").strip() != REL_RUN:
        err(f"step '{rname}' (id: smokerel) must run exactly the three lines {REL_RUN!r}, so every declared platform is started, even after one fails, and the step fails if any did (Req 5.11)")
    rcoe = rel.get("continue-on-error", False)
    if rcoe is not False and rcoe != "false":
        err(f"step '{rname}' (id: smokerel) has continue-on-error: '{rcoe}', so GitHub counts it as passed when a platform does not start, and the digest is scanned, signed, attested and tagged all the same; it does not carry the key with a value other than false (F48, Req 5.11)")

# Req 5.14: on a pull request a changed check builds its definition.
BASE_POLICY = 'git show "origin/${BASE_REF}:catalogue-policy.yaml" > "${RUNNER_TEMP}/base-policy.yaml"'
SMOKE_CHANGED = 'names="$names $(smoke_changed "${RUNNER_TEMP}/base-policy.yaml" catalogue-policy.yaml)"'
detect_job = next((n for n, j in jobs.items() if any(s.get("id") == "detect" for s in ((j or {}).get("steps") or []))), None)
if detect_job is None:
    err(f"no job has a step with id: detect, so nothing adds to a pull request's build the definitions whose smoke check it changed; the affected-definitions step needs the lines {BASE_POLICY} and {SMOKE_CHANGED} (Req 5.14)")
else:
    detect = next(s for s in jobs[detect_job].get("steps") if s.get("id") == "detect")
    run_lines = [line.strip() for line in str(detect.get("run") or "").splitlines()]
    if BASE_POLICY not in run_lines:
        err(f"step with id: detect in job '{detect_job}' has no line {BASE_POLICY}, so smoke_changed reads a base policy file nobody wrote, and fails, or one left there from elsewhere, and builds the wrong definitions (Req 5.14)")
    if SMOKE_CHANGED not in run_lines:
        err(f"step with id: detect in job '{detect_job}' has no line {SMOKE_CHANGED}, so a pull request that only edits a smoke check builds nothing and a text the image never prints is found at that image's next build, on main; it builds the definitions whose check changed, as an accepted-risk file builds its image (Req 5.14)")
if violations:
    print(f"lint-release-steps: {violations} violation(s)")
    sys.exit(1)
print(f"lint-release-steps: {len(later)} step(s) after the release-time scan keep the default success() condition, and neither they nor the scan step carry continue-on-error with a value other than false; a failed scan stops the gate, the attestations, the signing and the tag (Req 2.26)")
print(f"lint-release-steps: job '{scan_job}' releases one definition at a time on refs/heads/main, its concurrency group keyed by matrix.name there and by matrix.name and run elsewhere, so a pull request's leg never shares a release queue, with cancel-in-progress false and queue: max (Req 2.33)")
print(f"lint-release-steps: step '{steps[ti].get('name')}' runs scripts/apply-tags.sh only on main with IMAGE, DIGEST and TAGS from steps.meta and steps.build, NAME from matrix.name and RUN_SHA from github.sha, after crane is installed (Req 2.34 to 2.36)")
print(f"lint-release-steps: step '{steps[si].get('name')}' starts the image the build loaded, by its id, on a pull request alone, after the build and before the local registry, running scripts/smoke.sh with NAME from matrix.name on linux/amd64 (Req 5.11, 5.12)")
print(f"lint-release-steps: step '{steps[ri].get('name')}' starts every declared platform of the pushed digest on main, after the manifests and before the release-time scan, under the manifests step's condition, each platform tried and the step failing if any did (Req 5.11, 5.12)")
print(f"lint-release-steps: step with id: detect in job '{detect_job}' writes the base's policy file with git show and adds to a pull request's build the definitions whose smoke check differs from it, through smoke_changed, as an accepted-risk file adds its image (Req 5.14, 6.9)")
PY
