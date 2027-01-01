#!/usr/bin/env bash
# lint-pins.sh [root] — enforce the pinning convention (docs/CONVENTIONS.md):
# every `image:` / `base:` reference under image/ and chart/ carries an
# @sha256 digest. Tag-only, :latest, and bare (implicit latest) references
# fail with a GitHub error annotation naming the reference (Req 1.6, 7.4).
# Definitions additionally get a version-coherence check: every version a
# definition states must be the one its `vars: VERSION` declares (Req 7.4,
# docs/CONVENTIONS.md "Upstream tracking").
# Each git+ source url carries a version ref and its own sibling checksum: is
# a 40-hex commit hash, both read from the parsed YAML (Req 1.3, review F6). A cross-origin-checksum (tarball)
# definition's url names the target architecture and a vars: value pins both
# arches, amd64 and arm64, as 64 lower-case hex (review F6, tarball class),
# and a build step runs 'sha256sum -c' (or --check) on the downloaded file
# (its files: path, which every https download must carry) with that pin
# var, so the build checks what it fetches.
#
# In a definition (image/*/image.yaml) every `uses:` value is read from the
# parsed YAML (python3 with PyYAML, flow style included): it carries the
# digest unless it has the frontend's action form, name/name@vN (review F5).
# A `vars:` value, top-level or under a build, that is an image reference (a
# registry host with a dot, a path, and a tag or digest) carries the digest
# too, and so does every var whose name ends in _REFERENCE or _IMAGE (as
# GOLANG_REFERENCE), whatever its value looks like; versions, shas, tarball
# urls and checksums are not references (F5).
#
# Every workflow (*.yml, *.yaml) parses as exactly one YAML document; one that
# does not (two documents, a YAML error, no document) fails by name and line,
# once, since the workflow rules below cannot read it (review findings 3, 4).
#
# npm trees in workflows come from a committed lockfile (review F29, Req 7.5):
# an npm invocation whose subcommand is not 'ci' or 'audit' (options before
# the subcommand skipped, as 'npm --prefix dir install'; a backslash line
# break joined), and any yarn, pnpm, npx, bunx or corepack invocation,
# resolves packages at run time and fails by file:line; text after a '#'
# comment is not a command. 'npm ci' passes only where its working directory
# holds a package-lock.json, and 'npm audit signatures' runs after it in that
# directory (a later step of the same job, or later in the same step). An
# audit that cannot fail the job (its step has continue-on-error, 'set +e'
# precedes it in the run, or '||' follows it) is refused by file:line and does
# not count. A call of the repository's scripts/npm-audit-signatures.sh with
# one argument (the script runs 'npm audit signatures' there and retries a
# registry read failure; spec PR I) counts as that audit in the argument's
# directory, resolved against the working directory below, under the same
# conditions; the script itself is not looked for in the tree linted. It
# counts only when its path, joined to that working directory and
# normalised, is exactly scripts/npm-audit-signatures.sh at the root (an
# absolute path, another script of that name deeper in the tree or a path
# leaving the repository does not) and neither its path nor its argument
# holds a '$' (what a variable or a command substitution holds is unknown
# here); any other call
# is not an audit (review of PR I, finding 6). Read
# from the parsed workflow YAML; the working directory is the
# step's, the job's or the workflow's defaults.run.working-directory, joined
# with a leading 'cd <dir> &&' of the same run line; any other 'cd' is not
# followed.
#
# BuildKit and binfmt in workflows are pinned by digest (review F30, Req 7.5):
# docker/setup-buildx-action and docker/setup-qemu-action otherwise pull
# moving tags (moby/buildkit:buildx-stable-1, tonistiigi/binfmt:latest), so
# what builds the signed image could change under the pinned action SHA. A
# step using setup-buildx-action fails by file:line unless one line of its
# 'with: driver-opts' is image=moby/buildkit:<version>@sha256:<64 hex>; a step
# using setup-qemu-action fails unless its 'with: image' is
# tonistiigi/binfmt:<version>@sha256:<64 hex>. Read from the parsed workflow
# YAML; the line named is the step's uses:.
#
# The Go toolchain comes through the module proxy (review F30, Req 7.5):
# actions/setup-go installs a Go from its own download, outside any checksum
# here. Every go.mod carries a 'toolchain go1.x.y' line (missing or of another
# shape fails by file:line). The pinned setup-go (v7.0.0, src/main.ts:181-195)
# always writes GOTOOLCHAIN=local to GITHUB_ENV, which overrides every env key
# for the later steps (actions/runner JobExtension.cs:245; review blocker 1,
# 3.14), so the step right after each setup-go step writes exactly
# 'GOTOOLCHAIN=go1.x.y' to "$GITHUB_ENV", go1.x.y being the toolchain line of
# the go.mod its go-version-file names, or without one of the go.mod beside
# the job's go commands (their working-directory, and 'go -C dir'); go.mod
# files with different toolchain lines in one job, no such write, or a step
# with no go.mod to read fail by the setup-go step's file:line. A GOTOOLCHAIN
# env key (the setup-go step's, the job's or the workflow's) is optional;
# when present, a different value, 'local', 'auto', 'path' or a '+' suffix
# fails by that file:line, and so does any later step's env GOTOOLCHAIN or
# GITHUB_ENV write of GOTOOLCHAIN that differs. setup-go only bootstraps
# (review F30 part 2b): given a go.mod with a toolchain line through
# go-version-file it installs that toolchain from its own download, so the go
# command never fetches it through the proxy. A setup-go step gives
# 'go-version' equal to the 'go' line of that go.mod; go-version-file on a
# go.mod with a toolchain line, a go-version other than the go line, and a
# go-version equal to the GOTOOLCHAIN in force fail by the step's file:line.
# Read from the parsed workflow YAML.
#
# That go-version line ends with a comment naming the go.mod it follows, as
# "go-version: '1.26.0' # go line of test/go.mod". scripts/sync-go-version.sh
# finds the line by it in the bot image, where no Python can work the go.mod
# out (Req 3.20). Here it is worked out from the job: a line whose comment is
# missing or names another go.mod fails by file:line with the line to write,
# and so does such a comment on any other line.
#
# The Renovate bot image is pinned by digest (review F30 part 3, Req 7.5):
# renovatebot/github-action runs 'docker run <renovate-image>:<renovate-version>'
# (defaults ghcr.io/renovatebot/renovate and the moving major '41'), so the
# bot could change under the pinned action SHA. A step using the action fails
# by file:line unless its 'with: renovate-version' is <version>@sha256:<64 hex>
# and renovate-image is absent or ghcr.io/renovatebot/renovate (a digest in
# renovate-image would get ':<version>' appended after it), and fails when
# that <version> differs from the renovate the validator's lockfile holds
# (test/renovate/package-lock.json, packages["node_modules/renovate"].version)
# or that lockfile is missing. Read from the parsed workflow YAML.
#
# Definitions are alpine only for now (review F28, ADR 0001; docs/CONVENTIONS.md
# Naming and Definitions): a definition's base OS is where its packages come
# from, so every repositories: entry (top-level contents: or a build's; block
# list, flow list or one string), read from the parsed YAML, holds the path
# segment /alpine/v<M>.<m>/ (an allowlist, review F28 point 5); any other entry
# fails by file:line as '<entry> is not an alpine repository'. All entries of
# one definition name the same alpine release, else it fails naming both
# ('v3.22 and v3.23 mixed'). An os-release: id: other than alpine (compared
# case-insensitively) and a base: naming a distroless (or debian, ubuntu,
# wolfi) image fail by file:line, naming the base. Each names the convention
# and ADR 0001. The '# syntax=' frontend tag is the build tool's OS, not the
# image's, and is not read. The frontend's repository name is: every
# '# syntax=' line of a definition names dhi.io/build (ADR 0001), compared
# whole, so another frontend fails by file:line even under a valid digest.
# Every '# syntax=' line carries its digest at the end of its first word, the
# only word the build tool reads (Req 1.6).
#
# Release tags have the full Naming shape (review F28, docs/CONVENTIONS.md
# Naming): every entry of a definition's top-level tags:, read from the parsed
# YAML, is <version>-alpine<M>.<m>[-dev|-compat] or its major or major.minor
# alias, where <version> is vars: VERSION without a 'v' ('+' spelled '_'),
# <M>.<m> is the alpine release its repositories: name (v3.23 -> alpine3.23),
# and the suffix follows the top-level variant: key (runtime or none: no
# suffix). Any other tag fails by file:line, naming the release tag shape and
# CONVENTIONS Naming; with no vars: VERSION every tag fails as 'no VERSION to
# compare'. A variant: value other than runtime, dev or compat fails by its
# own line, tags or not (review F28, survivor M10). A definition with a tags:
# key holds exactly three, in the order major, major.minor, full (as
# 0-alpine3.23, 0.1-alpine3.23, 0.1.1-alpine3.23): the last is read as the full
# release tag.
#
# The ldflags version stamp and dotted annotation keys state the version too
# (review F28, docs/CONVENTIONS.md Upstream tracking), read from the parsed
# YAML since the line reader cannot see them: in every ldflags: value (block
# list, flow list or one string; list items joined with blanks as the go
# command reads them, so a '-X' and its argument may be two items) each
# '-X <path>.<var>=<value>' (the blank after -X optional, quotes around the
# target or value stripped) whose var is exactly 'version', 'Version' or
# 'AppVersion' (main.version, AppVersion; goVersion, the Go release, is not
# read) states vars: VERSION, a leading 'v' on either side ignored; a commit
# stamp (AppGitCommit) is not read. A top-level annotations: key whose last
# dotted part is 'version' (org.opencontainers.image.version, io.dhc.version)
# states VERSION the same way.
# A stale value fails by file:line, naming the field, its value, the declared
# VERSION and CONVENTIONS Upstream tracking.
#
# Chart directories hold only their allowed files (review F28, owner
# 2026-11-28; docs/CONVENTIONS.md Chart override style): upstream templates
# are never edited and every delta lives in config/values-hardened.yaml, the
# pin in chart.yaml and the deviations told in README.md. A directory is
# adapted when it holds a lowercase chart.yaml and no Helm Chart.yaml, and
# owned when it holds a Chart.yaml, as render-chart.sh decides (every chart
# directory holds a chart.yaml, an owned one for its deploys: declaration); a
# Chart.yaml beside an upstream: key is both at once and fails, read as an
# adapted chart holding a file outside its allowed set. An adapted chart
# directory holds exactly chart.yaml, README.md and config/values-hardened.yaml;
# any other file in it (dotfiles included) fails by path, naming the allowed
# set and the convention, and so does any symlink in it, file or directory
# (os.walk would not descend one). Its chart.yaml, read from the parsed YAML,
# carries a non-empty upstream: pin, else it fails as 'adapted chart without
# an upstream pin'. An owned chart keeps its templates; files directly under
# chart/ belong to no chart.
#
# Scope note: only whole-reference keys are checked. Split repository/tag/
# digest keys in chart values are validated by their chart's own config
# conventions once definitions exist; extend here when that lands.
set -euo pipefail

# shellcheck source=scripts/definition-lib.sh
. "$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
violations=0

# A pin names content: '@sha256:' followed by exactly 64 hex characters. A
# substring test reads the separator instead, so '@sha256:PENDING' satisfies it
# while resolving to nothing — the same hole the kyverno digest policy carried
# (task 8.4).
DIGEST_RE='@sha256:[a-f0-9]{64}'

# A git source ref that is a version: the pattern check-authenticity.sh
# (signed-tag, signed-commit) reads the pinned tag with, so the lint and the
# daily re-check judge one shape (review F6).
GIT_REF_RE='git\+https://[^#"]+#v?[0-9][^ "'"'"']*'

# The Go toolchain rule (review F30, Req 7.5), and the comment each go-version
# line ends with (Req 3.20)
go_toolchain_rule() {
  python3 - "$ROOT" <<'PY'
import os, re, sys, glob
import yaml
root = sys.argv[1]
version = re.compile(r'go1\.\d+\.\d+')
gocmd = re.compile(r'(?:^|[\s;&|(])go\s+(?:-C\s+(\S+))?')
# a GOTOOLCHAIN value written to GITHUB_ENV by a step's run
envwrite = re.compile(r'GOTOOLCHAIN=([^\s"\']*)["\']?\s*>>\s*["\']?\$\{?GITHUB_ENV\}?')
# the comment sync-go-version.sh finds a go-version line by (Req 3.20)
follows = re.compile(r' # go line of \S*go\.mod$')
def scalar(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
def text(node):
    return node.value.strip() if isinstance(node, yaml.ScalarNode) else ""
def wdir(node):
    return text(scalar(scalar(scalar(node, "defaults"), "run"), "working-directory")) or None
# every go.mod: its toolchain line, or None when it has none fit to pin;
# and its go line, or None
toolchain, goline = {}, {}
for dirpath, dirs, files in os.walk(root):
    dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d != "node_modules")
    if "go.mod" not in files:
        continue
    path = os.path.join(dirpath, "go.mod")
    rel = os.path.relpath(path, root)
    lines = open(path).read().splitlines()
    tc = [(n + 1, l.split()) for n, l in enumerate(lines) if re.match(r'\s*toolchain(\s|$)', l)]
    toolchain[rel] = None
    gl = [l.split() for l in lines if re.match(r'\s*go\s', l)]
    goline[rel] = gl[0][1] if gl and len(gl[0]) == 2 else None
    if not tc:
        ln = next((n + 1 for n, l in enumerate(lines) if re.match(r'\s*go\s', l)), 1)
        print(f"::error file={rel},line={ln}::{rel}:{ln}: no 'toolchain go1.x.y' line (Req 7.5): the go command fetches that toolchain through the module proxy, checked by the checksum database")
    elif len(tc[0][1]) != 2 or not version.fullmatch(tc[0][1][1]):
        ln = tc[0][0]
        print(f"::error file={rel},line={ln}::{rel}:{ln}: toolchain line is not 'toolchain go1.x.y' (Req 7.5)")
    else:
        toolchain[rel] = tc[0][1][1]
for path in sorted(glob.glob(os.path.join(root, ".github/workflows/*.y*ml"))):
    rel = os.path.relpath(path, root)
    with open(path) as f:
        raw = f.read()
    try:
        doc = yaml.compose(raw)
    except yaml.YAMLError:
        continue  # yamllint and actionlint report an unreadable workflow
    jobs = scalar(doc, "jobs")
    if not isinstance(jobs, yaml.MappingNode):
        continue
    raw = raw.splitlines()
    gv_lines = set()  # the go-version lines of this file's setup-go steps
    wf_env, wf_dir = text(scalar(scalar(doc, "env"), "GOTOOLCHAIN")), wdir(doc)
    for _, job in jobs.value:
        steps = scalar(job, "steps")
        if not isinstance(steps, yaml.SequenceNode):
            continue
        job_env, job_dir = text(scalar(scalar(job, "env"), "GOTOOLCHAIN")), wdir(job) or wf_dir
        # the go.mod files the job's go commands run beside (or name by -C)
        built = set()
        for step in steps.value:
            for m in gocmd.finditer(text(scalar(step, "run"))):
                d = os.path.normpath(text(scalar(step, "working-directory")) or job_dir or ".")
                built.add(os.path.normpath(os.path.join(d, m.group(1) or ".", "go.mod")))
        for i, step in enumerate(steps.value):
            uses = scalar(step, "uses")
            if not text(uses).startswith("actions/setup-go@"):
                continue
            gv_node = scalar(scalar(step, "with"), "go-version")
            if gv_node is not None:
                gv_lines.add(gv_node.start_mark.line + 1)
            where = f"{rel}:{uses.start_mark.line + 1}"
            err = f"::error file={rel},line={uses.start_mark.line + 1}::{where}: setup-go"
            vf = text(scalar(scalar(step, "with"), "go-version-file"))
            mods = [os.path.normpath(vf)] if vf else sorted(m for m in built if m in toolchain)
            if not mods or any(m not in toolchain for m in mods):
                print(f"{err} with no go.mod to read the toolchain line from (go-version-file, or a go.mod the job builds) (Req 7.5)")
                continue
            if any(toolchain[m] is None for m in mods):
                continue  # the go.mod is reported above by its file:line
            want = {toolchain[m] for m in mods}
            if len(want) > 1:
                print(f"{err} builds go.mod files with different toolchain lines ({', '.join(mods)}): one GOTOOLCHAIN cannot match them (Req 7.5)")
                continue
            want = want.pop()
            src = f"({', '.join(mods)} toolchain line)"
            # setup-go writes GOTOOLCHAIN=local to GITHUB_ENV (src/main.ts:181-195),
            # which overrides every env key for the later steps, so the next
            # step writes the toolchain line back there
            later = steps.value[i + 1:]
            nxt = text(scalar(later[0], "run")) if later else ""
            if want not in [w.group(1) for w in envwrite.finditer(nxt)]:
                print(f"{err} not followed by a step writing GOTOOLCHAIN={want} to GITHUB_ENV (setup-go writes GOTOOLCHAIN=local there) {src} (Req 7.5)")
            # after setup-go, no step sets GOTOOLCHAIN to anything else
            for s in later:
                e = scalar(scalar(s, "env"), "GOTOOLCHAIN")
                if isinstance(e, yaml.ScalarNode) and text(e) != want:
                    print(f"::error file={rel},line={e.start_mark.line + 1}::{rel}:{e.start_mark.line + 1}: step env GOTOOLCHAIN={text(e)} after setup-go, not GOTOOLCHAIN={want} {src} (Req 7.5)")
                r = scalar(s, "run")
                for w in envwrite.finditer(text(r)):
                    if w.group(1) != want:
                        print(f"::error file={rel},line={r.start_mark.line + 1}::{rel}:{r.start_mark.line + 1}: GITHUB_ENV write of GOTOOLCHAIN={w.group(1)} after setup-go, not GOTOOLCHAIN={want} {src} (Req 7.5)")
            # the env keys are optional; when present they agree
            got = text(scalar(scalar(step, "env"), "GOTOOLCHAIN")) or job_env or wf_env
            if not got:
                pass
            elif got in ("local", "auto", "path") or "+" in got:
                print(f"{err} with GOTOOLCHAIN={got}, refused: it lets a toolchain the proxy did not serve run; set GOTOOLCHAIN={want} {src} (Req 7.5)")
            elif got != want:
                print(f"{err} with GOTOOLCHAIN={got}, not GOTOOLCHAIN={want} {src} (Req 7.5)")
            # setup-go only bootstraps: the go line, never the toolchain itself
            gos = {goline[m] for m in mods}
            give = gos.pop() if len(gos) == 1 and None not in gos else None
            give_s = f"go-version {give}" if give else "go-version equal to the go line"
            if vf:
                print(f"{err} installs the toolchain itself (go-version-file {mods[0]} has toolchain {want}): give {give_s} so GOTOOLCHAIN fetches {want} through the proxy (Req 7.5)")
                continue
            gv = text(gv_node)
            if gv and give:
                ln, owner = gv_node.start_mark.line + 1, f"# go line of {', '.join(mods)}"
                if not re.fullmatch(r"\s*go-version:\s*(['\"]?)" + re.escape(gv) + r"\1 " + re.escape(owner), raw[ln - 1]):
                    print(f"::error file={rel},line={ln}::{rel}:{ln}: has to read \"go-version: '{give}' {owner}\": scripts/sync-go-version.sh finds the line by that comment (Req 3.20)")
            if not give:
                print(f"{err} builds go.mod files without one go line ({', '.join(mods)}): one go-version cannot match them (Req 7.5)")
            elif gv != give:
                print(f"{err} with go-version {gv or '(none)'}, not go-version {give} ({', '.join(mods)} go line): setup-go only bootstraps, GOTOOLCHAIN fetches {want} through the proxy (Req 7.5)")
            if gv and "go" + gv == (got or want):
                print(f"{err} with go-version {gv} equal to GOTOOLCHAIN={got or want}: the bootstrap would be the toolchain itself, so the proxy never serves it (Req 7.5)")
    for ln, l in enumerate(raw, 1):
        if follows.search(l) and ln not in gv_lines:
            print(f"::error file={rel},line={ln}::{rel}:{ln}: no setup-go go-version, yet it ends with the comment scripts/sync-go-version.sh finds one by: reword it (Req 3.20)")
PY
}

scan_dirs=()
[ -d "$ROOT/image" ] && scan_dirs+=("$ROOT/image")
[ -d "$ROOT/chart" ] && scan_dirs+=("$ROOT/chart")
[ ${#scan_dirs[@]} -eq 0 ] && [ ! -d "$ROOT/.github/workflows" ] && { echo "lint-pins: nothing to scan"; exit 0; }

while IFS= read -r -d '' file; do
  rel="${file#"$ROOT"/}"

  # Keyed references: image:/base: always need a digest. Outside definitions,
  # uses: only when it names a registry image (first path segment contains a
  # dot); in a definition uses: is judged from the parsed YAML below. Bare actions
  # like go/build@v1 resolve inside the pinned frontend — nothing to fetch,
  # nothing to pin (see docs/user-manual.md, "The frontend and its actions").
  while IFS=$'\t' read -r key line_no top ref; do
    # strip surrounding quotes and trailing comments
    ref="${ref%%[[:space:]]#*}"
    ref="${ref%\"}"; ref="${ref#\"}"
    ref="${ref%\'}"; ref="${ref#\'}"
    # trailing whitespace: harmless to a substring test, fatal to an anchored one
    ref="${ref%"${ref##*[![:space:]]}"}"
    [ -z "$ref" ] && continue
    # Helm-template refs (chart templates) render to a digest at deploy time and
    # are gated by kyverno over the rendered manifests — the literal pin lives in
    # the chart's values, not here.
    [[ "$ref" == *'{{'* ]] && continue
    # In a definition, top-level image: is the PUBLISH name (what we build):
    # a bare repository reference — its digest cannot exist before the build,
    # and release tags live under tags:.
    if [ "$key" = "image" ] && [ "$top" = "1" ] && [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
      if [[ "$ref" == *:* ]]; then
        echo "::error file=${rel},line=${line_no}::pinning convention (docs/CONVENTIONS.md): definition 'image:' is the publish name — bare reference only, got '${ref}' (tags live under 'tags:')"
        violations=$((violations + 1))
      fi
      continue
    fi
    if [ "$key" = "uses" ]; then
      [[ "$file" == "$ROOT"/image/*/image.yaml ]] && continue
      [[ "$ref" != */* ]] && continue
      first="${ref%%/*}"
      [[ "$first" != *.* ]] && continue
    fi
    if ! [[ "$ref" =~ ${DIGEST_RE}$ ]]; then
      echo "::error file=${rel},line=${line_no}::pinning convention (docs/CONVENTIONS.md): floating reference '${ref}' — pin by @sha256 digest (64 hex)"
      violations=$((violations + 1))
    fi
  done < <(awk 'match($0, /^[[:space:]]*(-[[:space:]]+)?(image|base|uses):[[:space:]]*/) {
                  key = substr($0, RSTART, RLENGTH)
                  gsub(/[^a-z]/, "", key)
                  top = ($0 ~ /^image:/) ? 1 : 0
                  val = substr($0, RSTART + RLENGTH)
                  if (val != "") printf "%s\t%d\t%d\t%s\n", key, NR, top, val
                }' "$file")

  # Every uses: value anywhere in a definition, read as YAML so a flow-style
  # step ({name: build, uses: ...}) is seen like a block one. The one exemption
  # is the frontend's action form (go/build@v1): no registry dot, resolved
  # inside the pinned frontend. A Docker Hub short name (golang:1.25) or a
  # library/ path is an image and needs its digest like any other (Req 1.2, 1.6).
  # The same read covers every vars: block (top-level or under a build), where
  # a builder image is handed to the steps by name and no image:/base:/uses:
  # key would see it.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    uses_out=$(python3 - "$file" "$rel" "$DIGEST_RE" <<'PY'
import re, sys
import yaml
path, rel, digest_re = sys.argv[1:4]
action = re.compile(r'^[a-z0-9][a-z0-9_-]*/[a-z0-9][a-z0-9_-]*@v[0-9]+$')
pinned = re.compile(digest_re + r'$')
conv = "pinning convention (docs/CONVENTIONS.md)"
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError as e:
    print(f"::error file={rel}::{conv}: definition is not readable YAML, so its uses: values cannot be checked ({str(e).splitlines()[0]})")
    sys.exit(0)
def walk(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "uses":
                line = v.start_mark.line + 1
                if not isinstance(v, yaml.ScalarNode):
                    print(f"::error file={rel},line={line}::{conv}: uses: holds no reference string")
                else:
                    ref = v.value.strip()
                    if not action.match(ref) and not pinned.search(ref):
                        print(f"::error file={rel},line={line}::{conv}: floating reference '{ref}', pin by @sha256 digest (64 hex); only the frontend action form name/name@vN goes without one")
            walk(k); walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
if root is not None:
    walk(root)
# host with a dot (optional port), a path, then a tag and/or a digest; a url
# (https://...) has a scheme and never matches
image_ref = re.compile(r'^[a-z0-9-]+(\.[a-z0-9-]+)+(:[0-9]+)?(/[a-z0-9._-]+)+(:[A-Za-z0-9_][A-Za-z0-9._-]{0,127})?(@sha256:[A-Za-z0-9]+)?$')
# A var named as a reference is judged by its name, not its value's shape: a
# Docker Hub short name, a tagless or localhost reference is still an image.
ref_name = re.compile(r'_(REFERENCE|IMAGE)$')
def check_vars(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "vars" and isinstance(v, yaml.MappingNode):
                for vk, vv in v.value:
                    if not isinstance(vv, yaml.ScalarNode):
                        continue
                    ref = vv.value.strip()
                    m = image_ref.match(ref)
                    named = isinstance(vk, yaml.ScalarNode) and ref_name.search(vk.value)
                    if (named or (m and (m.group(4) or m.group(5)))) and not pinned.search(ref):
                        print(f"::error file={rel},line={vv.start_mark.line + 1}::{conv}: vars: {vk.value} holds the floating image reference '{ref}', pin by @sha256 digest (64 hex)")
            check_vars(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            check_vars(item)
if root is not None:
    check_vars(root)
PY
)
    if [ -n "$uses_out" ]; then
      printf '%s\n' "$uses_out"
      violations=$((violations + $(printf '%s\n' "$uses_out" | wc -l)))
    fi
  fi

  # Frontend pin (ADR 0001): any '# syntax=' line carries a digest, and in a
  # definition it names dhi.io/build
  while IFS=: read -r line_no rest; do
    # the build tool reads the first word after '=' only
    IFS=$' \t\r' read -r frontend _ <<<"${rest#*=}"
    if ! [[ "$frontend" =~ ${DIGEST_RE}$ ]]; then
      echo "::error file=${rel},line=${line_no}::pinning convention (docs/CONVENTIONS.md): '# syntax=' must pin the frontend by @sha256 digest (64 hex)"
      violations=$((violations + 1))
    fi
    if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
      # the repository name: that word without digest and tag
      frontend="${frontend%%@*}"
      [[ "$frontend" =~ ^(.*):[^/]*$ ]] && frontend="${BASH_REMATCH[1]}"
      if [ "$frontend" != dhi.io/build ]; then
        echo "::error file=${rel},line=${line_no}::pinning convention (docs/CONVENTIONS.md): '# syntax=' names the frontend '${frontend}', a definition must name dhi.io/build"
        violations=$((violations + 1))
      fi
    fi
  done < <(grep -n '^#[[:space:]]*syntax=' "$file" || true)

  # Definitions declare the frontend on line 1
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    if ! head -1 "$file" | grep -q '^#[[:space:]]*syntax='; then
      echo "::error file=${rel},line=1::pinning convention (docs/CONVENTIONS.md): definition missing digest-pinned '# syntax=' frontend line"
      violations=$((violations + 1))
    fi
  fi

  # Release tags must be valid OCI references: [a-zA-Z0-9_][a-zA-Z0-9._-]{0,127}.
  # An upstream that versions with semver build metadata (grafana ships
  # v13.0.1+security-01) otherwise yields a tag the daemon rejects outright —
  # "invalid reference format" — at push time rather than at review time. The
  # build separator becomes '_' (docs/CONVENTIONS.md, Upstream tracking).
  # Scoped to a definition's own top-level tags: block; a nested tags: elsewhere
  # is not a release tag list.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    while IFS=$'\t' read -r line_no tag; do
      if ! [[ "$tag" =~ ^[a-zA-Z0-9_][a-zA-Z0-9._-]{0,127}$ ]]; then
        echo "::error file=${rel},line=${line_no}::pinning convention (docs/CONVENTIONS.md): release tag '${tag}' is not a valid OCI tag — must match [a-zA-Z0-9_][a-zA-Z0-9._-]{0,127} (a semver '+' build separator becomes '_')"
        violations=$((violations + 1))
      fi
    done < <(awk '/^tags:/ { intags = 1; next }
                  intags && /^[^[:space:]]/ { intags = 0 }
                  intags && match($0, /^[[:space:]]*-[[:space:]]*/) {
                    val = substr($0, RSTART + RLENGTH)
                    sub(/[[:space:]]*#.*$/, "", val); sub(/[[:space:]]+$/, "", val)
                    gsub(/^["'\'']|["'\'']$/, "", val)
                    if (val != "") printf "%d\t%s\n", NR, val
                  }' "$file")
  fi

  # The full release tag shape (review F28, docs/CONVENTIONS.md Naming): every
  # entry of the top-level tags: list, read from the parsed YAML, is
  # <version>-alpine<M>.<m><suffix>, or its major or major.minor alias
  # (0-alpine3.23, 0.1-alpine3.23). <version> is vars: VERSION without a 'v'
  # and with a '+' build separator spelled '_'; with no VERSION every tag is
  # refused as 'no VERSION to compare'. <M>.<m> is the alpine release the
  # repositories: lines name (.../alpine/v3.23/... -> alpine3.23); with none
  # named, any dotted release is taken. <suffix> follows the top-level
  # variant: key (runtime or no key: none, dev: -dev, compat: -compat); any
  # other variant: value fails by its own line. Any other tag fails by
  # file:line, naming the release tag shape and CONVENTIONS Naming. The list
  # holds exactly three, in the order major, major.minor, full.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    shape_out=$(python3 - "$file" "$rel" <<'PY'
import re, sys
import yaml
path, rel = sys.argv[1:3]
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)  # reported by the uses: read above
if not isinstance(root, yaml.MappingNode):
    sys.exit(0)
def get(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
releases = set()
def walk(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "repositories" and isinstance(v, yaml.SequenceNode):
                for item in v.value:
                    if isinstance(item, yaml.ScalarNode):
                        m = re.search(r'/alpine/v([0-9]+\.[0-9]+)/', item.value)
                        if m:
                            releases.add(m.group(1))
            walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
walk(root)
rel_re = "|".join(re.escape(r) for r in sorted(releases)) or r'[0-9]+\.[0-9]+'
vnode = get(root, "variant")
variant = vnode.value.strip() if isinstance(vnode, yaml.ScalarNode) else "runtime"
suffixes = {"runtime": "", "dev": "-dev", "compat": "-compat"}
suffix = suffixes.get(variant)
if suffix is None and vnode is not None:
    ln = vnode.start_mark.line + 1
    print(f"::error file={rel},line={ln}::{rel}:{ln}: variant '{variant}' is not runtime, dev or compat (CONVENTIONS Naming)")
ver = get(get(root, "vars"), "VERSION")
ver = ver.value.strip() if isinstance(ver, yaml.ScalarNode) else ""
if ver:
    full = ver[1:] if ver.startswith("v") else ver
    full = full.replace("+", "_")
    major = full.split(".")[0]
    minor = ".".join(full.split(".")[:2])
    ver_re = "|".join(re.escape(x) for x in sorted({full, major, minor}))
else:
    ver_re = r'[0-9][A-Za-z0-9._-]*?'
want = (f"{full if ver else '<version>'}-alpine{'|'.join(sorted(releases)) or '<M>.<m>'}{suffix or ''}"
        f" or its major or major.minor alias ({major + '-, ' + minor + '-' if ver else '<major>-, <major>.<minor>-'})")
shape = re.compile(rf'^({ver_re})-alpine({rel_re})' + re.escape(suffix or "") + '$')
tags = get(root, "tags")
if tags is None:
    sys.exit(0)
entries = tags.value if isinstance(tags, yaml.SequenceNode) else []
at = tags.start_mark.line + 1
if len(entries) != 3:
    print(f"::error file={rel},line={at}::{rel}:{at}: release tags: tags: holds {len(entries)} tags, not the three major, major.minor, full (CONVENTIONS Naming)")
found = []  # the version each well-shaped tag states, in list order
for t in entries:
    if not isinstance(t, yaml.ScalarNode):
        continue
    ln = t.start_mark.line + 1
    tag = t.value.strip()
    if suffix is None:
        print(f"::error file={rel},line={ln}::{rel}:{ln}: release tag shape: '{tag}' cannot be judged, variant '{variant}' is not runtime, dev or compat (CONVENTIONS Naming)")
    elif not ver:
        print(f"::error file={rel},line={ln}::{rel}:{ln}: release tag shape: '{tag}' cannot be judged, no VERSION to compare (vars: VERSION missing) (CONVENTIONS Naming)")
    elif not shape.match(tag):
        print(f"::error file={rel},line={ln}::{rel}:{ln}: release tag shape: '{tag}' is not {want} (CONVENTIONS Naming)")
    else:
        found.append(shape.match(tag).group(1))
# judged only on three well-shaped tags: anything else is reported above
if len(entries) == len(found) == 3 and found != [major, minor, full]:
    print(f"::error file={rel},line={at}::{rel}:{at}: release tags: tags: is not in the order major, major.minor, full ({major}, {minor}, {full}), got {', '.join(found)} (CONVENTIONS Naming)")
PY
)
    if [ -n "$shape_out" ]; then
      printf '%s\n' "$shape_out"
      violations=$((violations + $(printf '%s\n' "$shape_out" | wc -l)))
    fi
  fi

  # The ldflags version stamp and dotted version annotation (review F28,
  # docs/CONVENTIONS.md Upstream tracking): each '-X <path>.<var>=<value>' in
  # an ldflags: value whose var is version, Version or AppVersion, and each
  # top-level annotations: key whose last dotted part is 'version', states
  # vars: VERSION ('v' prefix ignored). A commit stamp (AppGitCommit) is not a
  # version.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    stamp_out=$(python3 - "$file" "$rel" <<'PY'
import re, sys
import yaml
path, rel = sys.argv[1:3]
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)  # reported by the uses: read above
if not isinstance(root, yaml.MappingNode):
    sys.exit(0)
def get(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
ver = get(get(root, "vars"), "VERSION")
ver = ver.value.strip() if isinstance(ver, yaml.ScalarNode) else ""
if not ver:
    sys.exit(0)  # an empty or missing VERSION is reported by the coherence read
bare = lambda s: s[1:] if s.startswith("v") else s
tail = "(CONVENTIONS Upstream tracking)"
# '-X' then the target, a blank between them optional (Go accepts -Xpkg.var=v);
# a quote before the target or around the value is stripped
stamp = re.compile(r'-X\s*[\'"]?([^\s=\'"]+)=(\S*)')
app_var = ("version", "Version", "AppVersion")
def check_ldflags(node):
    items = node.value if isinstance(node, yaml.SequenceNode) else [node]
    items = [i for i in items if isinstance(i, yaml.ScalarNode)]
    # the items joined with blanks, as the go command sees them, so a '-X'
    # and its argument in two items are read; each item's start offset gives
    # the line of a match
    joined, starts = "", []
    for item in items:
        starts.append((len(joined), item.start_mark.line + 1))
        joined += item.value + " "
    for m in stamp.finditer(joined):
        target, val = m.group(1), m.group(2).strip("'\"")
        ln = [l for off, l in starts if off <= m.start()][-1]
        if target.rsplit(".", 1)[-1] in app_var and bare(val) != bare(ver):
            print(f"::error file={rel},line={ln}::{rel}:{ln}: ldflags version stamp {target}={val} states {val}, the definition declares VERSION {ver} {tail}")
def walk(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "ldflags":
                check_ldflags(v)
            else:
                walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
walk(root)
ann = get(root, "annotations")
if isinstance(ann, yaml.MappingNode):
    for k, v in ann.value:
        if isinstance(k, yaml.ScalarNode) and k.value.rsplit(".", 1)[-1] == "version" and isinstance(v, yaml.ScalarNode):
            if bare(v.value.strip()) != bare(ver):
                ln = k.start_mark.line + 1
                print(f"::error file={rel},line={ln}::{rel}:{ln}: annotation {k.value} states {v.value.strip()}, the definition declares VERSION {ver} {tail}")
PY
)
    if [ -n "$stamp_out" ]; then
      printf '%s\n' "$stamp_out"
      violations=$((violations + $(printf '%s\n' "$stamp_out" | wc -l)))
    fi
  fi

  # How many git+ sources the file names, for the authenticity check below
  c_git=$(grep -cE 'url:[[:space:]]*["'\'']?git\+' "$file" || true)

  # The shape of each git+ pin (review F6, git classes; Req 1.3), read from
  # the parsed YAML: every mapping whose url: starts with git+ is one source,
  # judged with its own sibling checksum:, wherever that key sits in the entry
  # (above or below the url). The url carries a version ref, judged by the
  # pattern check-authenticity.sh reads the ref with (GIT_REF_RE), so no ref,
  # #main or a branch name is refused; the checksum: is exactly 40 lower-case
  # hex, and a source without one is refused by its url (review F6, 3.12).
  git_out=$(python3 - "$file" "$rel" "$GIT_REF_RE" <<'PY'
import re, sys
import yaml
path, rel, git_ref_re = sys.argv[1:4]
conv = "pinning convention (docs/CONVENTIONS.md)"
ref = re.compile(git_ref_re)
commit = re.compile(r'[0-9a-f]{40}')
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)  # a definition's unreadable YAML is reported by the uses: check
def scalar(node, key):
    for k, v in node.value:
        if isinstance(k, yaml.ScalarNode) and k.value == key:
            return v
    return None
def walk(node):
    if isinstance(node, yaml.MappingNode):
        url = scalar(node, "url")
        if isinstance(url, yaml.ScalarNode) and url.value.strip().startswith("git+"):
            u = url.value.strip()
            line = url.start_mark.line + 1
            if not ref.fullmatch(u):
                print(f"::error file={rel},line={line}::{conv}: git source '{u}' carries no version ref (#v1.2.3 or #1.2.3); a branch or a missing ref is not a pin")
            sum_node = scalar(node, "checksum")
            if not isinstance(sum_node, yaml.ScalarNode) or sum_node.value.strip() == "":
                print(f"::error file={rel},line={line}::{conv}: git source '{u}' has no checksum: of its own; every git source pins a commit checksum (40 lower-case hex)")
            elif not commit.fullmatch(sum_node.value):
                print(f"::error file={rel},line={sum_node.start_mark.line + 1}::{conv}: git source checksum '{sum_node.value}' is not a commit hash (40 lower-case hex)")
        for k, v in node.value:
            walk(k); walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
if root is not None:
    walk(root)
PY
)
  if [ -n "$git_out" ]; then
    printf '%s\n' "$git_out"
    violations=$((violations + $(printf '%s\n' "$git_out" | wc -l)))
  fi

  # Req 1.10, 1.11 (task 11.2): every definition declares how its upstream's
  # authenticity is established, and the class fits the archetype: a git
  # source is verified by GitHub's statement on its tag or commit, a
  # repackaged tarball by two origins agreeing on its checksum. `none` is a
  # declaration that nothing is verified, which is the one thing the
  # catalogue does not ship.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    class=$(authenticity_class "$file")
    c_tar=$(grep -cE 'url:[[:space:]]*["'\'']?https?://' "$file" || true)
    case "$class" in
      signed-tag|signed-commit)
        if [ "$c_git" -eq 0 ] && [ "$c_tar" -gt 0 ]; then
          echo "::error file=${rel}::authenticity convention (docs/CONVENTIONS.md): class '${class}' names a git signal, but the definition's source is a tarball (Req 1.10)"
          violations=$((violations + 1))
        fi ;;
      cross-origin-checksum)
        if [ "$c_git" -gt 0 ]; then
          echo "::error file=${rel}::authenticity convention (docs/CONVENTIONS.md): class 'cross-origin-checksum' belongs to a repackaged tarball, but the definition's source is git+ (Req 1.10)"
          violations=$((violations + 1))
        fi
        # The shape of the tarball pin (review F6, tarball class; Req 1.3),
        # grafana's: every https url: names the target architecture
        # (${target.arch} or a #{ } expression on it), and a vars: value
        # holds the per-arch idiom verify-arch-pins.sh reads, both halves 64
        # lower-case hex. Without them that script finds nothing to verify.
        # Each pin var is used by a runs: line that pipes it with the
        # downloaded file's path (its files: path) into 'sha256sum -c' (or
        # --check); a pin no step checks leaves the build trusting whatever
        # the url serves. Every https url: carries a path: (the file the
        # step checks), refused by its url otherwise.
        tar_out=$(python3 - "$file" "$rel" <<'PY'
import re, sys
import yaml
path, rel = sys.argv[1:3]
conv = "pinning convention (docs/CONVENTIONS.md)"
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)  # already reported by the uses: check
arch_url = re.compile(r'\$\{target\.arch\}|#\{[^}]*target\.arch[^}]*\}')
per_arch = re.compile(r'target\.arch\s*==\s*"amd64"\s*\?\s*"([^"]*)"\s*:\s*"([^"]*)"')
# arm64 first is a pin verify-arch-pins.sh does not read; refused by name
swapped = re.compile(r'target\.arch\s*==\s*"arm64"\s*\?')
sha = re.compile(r'^[0-9a-f]{64}$')
check_cmd = re.compile(r'\bsha256sum\s+(-c|--check)\b')
downloads = []  # files: path of every https url, the file a check must name
runs_lines = []
def walk(node):
    if isinstance(node, yaml.MappingNode):
        url_v = next((v for k, v in node.value if isinstance(k, yaml.ScalarNode) and k.value == "url"), None)
        path_v = next((v for k, v in node.value if isinstance(k, yaml.ScalarNode) and k.value == "path"), None)
        if isinstance(url_v, yaml.ScalarNode) and re.match(r'^https?://', url_v.value.strip()):
            if isinstance(path_v, yaml.ScalarNode) and path_v.value.strip():
                downloads.append(path_v.value.strip())
            else:
                print(f"::error file={rel},line={url_v.start_mark.line + 1}::{conv}: tarball url '{url_v.value.strip()}' has no path:; every download lands at a named file, the one its 'sha256sum -c' step checks")
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "runs" and isinstance(v, yaml.ScalarNode):
                runs_lines.extend(v.value.splitlines())
            if isinstance(k, yaml.ScalarNode) and k.value == "url" and isinstance(v, yaml.ScalarNode):
                u = v.value.strip()
                if re.match(r'^https?://', u) and not arch_url.search(u):
                    print(f"::error file={rel},line={v.start_mark.line + 1}::{conv}: tarball url '{u}' does not name the target architecture; use ${{target.arch}} so each arch fetches its own pinned artifact")
            walk(k); walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
if root is None:
    sys.exit(0)
walk(root)
pins = []
if isinstance(root, yaml.MappingNode):
    for k, v in root.value:
        if isinstance(k, yaml.ScalarNode) and k.value == "vars" and isinstance(v, yaml.MappingNode):
            for vk, vv in v.value:
                if isinstance(vv, yaml.ScalarNode):
                    if swapped.search(vv.value):
                        print(f"::error file={rel},line={vv.start_mark.line + 1}::{conv}: vars: {vk.value} pins arm64 first; write '#{{ target.arch == \"amd64\" ? \"<64 hex>\" : \"<64 hex>\" }}', the order verify-arch-pins.sh reads")
                    m = per_arch.search(vv.value)
                    if m:
                        pins.append((vk.value, vv.start_mark.line + 1, m.group(1), m.group(2)))
if not pins:
    print(f"::error file={rel}::{conv}: no per-arch sha256 pin; a vars: value must pin amd64 and arm64 as '#{{ target.arch == \"amd64\" ? \"<64 hex>\" : \"<64 hex>\" }}'")
for name, line, amd, arm in pins:
    for arch, val in (("amd64", amd), ("arm64", arm)):
        if not sha.match(val):
            print(f"::error file={rel},line={line}::{conv}: vars: {name} pins {arch} as '{val}', not a sha256 (64 lower-case hex)")
# Every pin is checked by a step, path: or not (a download without one is
# refused above); with paths, the check line names one of them.
for name, line, _, _ in pins:
    var = "${" + name + "}"
    ok = any(check_cmd.search(l) and var in l and (not downloads or any(d in l for d in downloads)) for l in runs_lines)
    if not ok:
        files = ", ".join(f"'{d}'" for d in downloads) or "it fetches"
        print(f"::error file={rel},line={line}::{conv}: vars: {name} is checked by no build step; a runs: line must pipe '{var}' and the download {files} into 'sha256sum -c' (or --check)")
PY
)
        if [ -n "$tar_out" ]; then
          printf '%s\n' "$tar_out"
          violations=$((violations + $(printf '%s\n' "$tar_out" | wc -l)))
        fi ;;
      none)
        echo "::error file=${rel}::authenticity convention (docs/CONVENTIONS.md): class 'none' declares that nothing verifies this upstream; declare signed-tag, signed-commit or cross-origin-checksum (Req 1.11)"
        violations=$((violations + 1)) ;;
      "")
        echo "::error file=${rel}::authenticity convention (docs/CONVENTIONS.md): no '# authenticity: <class>' marker beside the source url; declare signed-tag, signed-commit or cross-origin-checksum (Req 1.10, 1.11)"
        violations=$((violations + 1)) ;;
      *)
        echo "::error file=${rel}::authenticity convention (docs/CONVENTIONS.md): unknown authenticity class '${class}'; declare one of ${AUTHENTICITY_CLASSES// /, } (Req 1.10)"
        violations=$((violations + 1)) ;;
    esac

    # Req 1.12: dhi.io package repositories are the /main lines only. The
    # security and els lines are entitlement-gated (the DHI terms memo, Q4);
    # a definition naming one builds for whoever holds the entitlement and
    # nobody else. Every repositories: list is read from the parsed YAML, so
    # block and flow style are checked alike, and a single string is one
    # entry; the dhi.io host is matched in any case, with any port, over http
    # or https, and only the exact https://dhi.io form passes (review F7).
    while IFS=$'\t' read -r line_no repo_url; do
      if ! [[ "$repo_url" =~ ^https://dhi\.io/(apk/[^/]+/[^/]+|deb/[^/]+)/main/?$ ]]; then
        echo "::error file=${rel},line=${line_no}::authenticity convention (docs/CONVENTIONS.md): dhi.io package repository '${repo_url}' is not of shape dhi.io/apk/<distro>/<release>/main or dhi.io/deb/<distro>/main (Req 1.12)"
        violations=$((violations + 1))
      fi
    done < <(python3 - "$file" <<'PY'
import re, sys
import yaml
# A repositories: list read as parsed YAML, so a flow-style list
# ([a, b]) is held to /main like a block one (review F7). A definition
# that is not readable YAML is already reported by the uses: check above.
try:
    with open(sys.argv[1]) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)
dhi = re.compile(r'^https?://dhi\.io(:[0-9]+)?/', re.I)
def walk(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == "repositories" and isinstance(v, (yaml.SequenceNode, yaml.ScalarNode)):
                for item in (v.value if isinstance(v, yaml.SequenceNode) else [v]):
                    if isinstance(item, yaml.ScalarNode) and dhi.match(item.value.strip()):
                        print(f"{item.start_mark.line + 1}\t{item.value.strip()}")
            walk(k); walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
if root is not None:
    walk(root)
PY
)
  fi

  # A bump PR must leave the definition coherent (docs/CONVENTIONS.md
  # "Upstream tracking", Req 7.4): Renovate turns one version field and the
  # refresh postUpgradeTask regenerates the rest — but a task that refuses
  # still lets the PR open half-edited (grafana 13.1.3, PR #36, found as a
  # checksum mismatch one paid image build later). One comparison here names
  # the drifted field in validate instead.
  #
  # Scope note: the declared version is `vars: VERSION`, and a definition
  # without one is skipped rather than failed — an archetype that does not
  # version this way has nothing to be incoherent with. Numbers outside the
  # version-bearing keys below are not read as versions (v3.23 apk
  # repositories, 3000/tcp), and tags are compared against the declared
  # forms, which is what keeps the -alpine3.23 variant suffix out of it.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    # Flow-style vars:/tags: would be invisible to this line-oriented parser
    # and silently skip the checks below — fail loudly instead (yamllint's
    # default config allows flow style, so nothing upstream blocks it).
    while IFS=: read -r line_no rest; do
      echo "::error file=${rel},line=${line_no}::coherence convention (docs/CONVENTIONS.md): ${rest%%:*}: uses flow style — this lint reads block style only"
      violations=$((violations + 1))
    done < <(grep -nE '^(vars:[[:space:]]*\{|tags:[[:space:]]*\[)' "$file" || true)

    decl=$(awk '
      invars && /^[^[:space:]]/ { invars = 0 }
      /^vars:/ { invars = 1; next }
      invars && match($0, /^[[:space:]]+VERSION:[[:space:]]*/) {
        v = substr($0, RSTART + RLENGTH)
        sub(/[[:space:]]*#.*$/, "", v); sub(/[[:space:]]+$/, "", v)
        gsub(/^["'\'']|["'\'']$/, "", v)
        printf "%d\t%s\n", NR, v
        exit
      }' "$file")
    declared=""
    if [ -n "$decl" ]; then
      dline="${decl%%$'\t'*}"
      declared="${decl#*$'\t'}"
      if [ -z "$declared" ]; then
        # Key present with an empty value is a bad edit, not an unversioned
        # archetype — only a missing key takes the documented skip.
        echo "::error file=${rel},line=${dline}::coherence convention (docs/CONVENTIONS.md): vars: VERSION is declared but empty"
        violations=$((violations + 1))
      fi
    fi
    if [ -n "$declared" ]; then
      incoherent=$(awk -v want="$declared" -v rel="$rel" -v dline="$dline" '
        function report(line, msg) {
          printf "::error file=%s,line=%d::coherence convention (docs/CONVENTIONS.md): %s — the definition declares VERSION %s\n", rel, line, msg, want
        }
        # A YAML comment needs whitespace before its "#". Stripping on a bare
        # "#" would eat the ref off every git+ source we have —
        # git+https://…/cert-manager.git#v1.21.1 would arrive here as a url
        # stating no version at all, and the check would pass by finding
        # nothing to compare.
        function clean(s) {
          sub(/[[:space:]]+#.*$/, "", s); sub(/[[:space:]]+$/, "", s)
          gsub(/^["'\'']|["'\'']$/, "", s)
          return s
        }
        BEGIN {
          # A release tag spells semver build metadata with "_" (the OCI tag
          # rule above; test cases 18-19), so tag comparisons use the
          # transformed form. Its truncations equal major/minor unchanged —
          # build metadata only ever follows the patch component.
          tagfull = want; gsub(/\+/, "_", tagfull)
          split(want, p, "."); major = p[1]; minor = p[1] "." p[2]
        }
        /^tags:/ { intags = 1; next }
        intags && /^[^[:space:]]/ { intags = 0 }
        intags && match($0, /^[[:space:]]*-[[:space:]]*/) {
          t = clean(substr($0, RSTART + RLENGTH))
          if (t != "" && t != major && t != minor && t != tagfull \
              && index(t, major "-") != 1 \
              && index(t, minor "-") != 1 \
              && index(t, tagfull "-") != 1)
            report(NR, sprintf("release tag \"%s\" does not state the declared version", t))
          next
        }
        match($0, /^[[:space:]]*(-[[:space:]]+)?[A-Za-z_][A-Za-z0-9_-]*:[[:space:]]*/) {
          head = substr($0, RSTART, RLENGTH)
          key = head; gsub(/[^A-Za-z0-9_]/, "", key)
          val = clean(substr($0, RSTART + RLENGTH))
          if (val == "") next

          if (key == "VERSION") {
            # Only the declaring line is the anchor; any other VERSION: is a
            # version-bearing field like the rest and must agree.
            if (NR != dline && val != want) report(NR, sprintf("VERSION is %s", val))
          } else if (key == "SEMVER_MAJOR_VERSION") {
            if (val != major) report(NR, sprintf("SEMVER_MAJOR_VERSION is %s, not %s", val, major))
          } else if (key == "SEMVER_MAJOR_MINOR_VERSION") {
            if (val != minor) report(NR, sprintf("SEMVER_MAJOR_MINOR_VERSION is %s, not %s", val, minor))
          } else if (key ~ /_VERSION$/) {
            # SEMVER_VERSION lands here — same comparison, same message.
            # ponytail: this reserves every *_VERSION var for the app version;
            # a second component pin is spelled *_REFERENCE today (see
            # GOLANG_REFERENCE) — split this branch if that ever changes.
            if (val != want) report(NR, sprintf("%s is %s", key, val))
          } else if (key == "version") {
            # The SPDX version — what lands in the SBOM of a published image.
            # ponytail: reads ANY version: key as the document version; a
            # bundled second component under packages: needs indent scoping
            # here when one lands.
            if (val != want) report(NR, sprintf("SPDX version is %s", val))
          } else if (key == "name" && $0 ~ /^name:/) {
            # The display name (top-level only — builds, spdx packages and
            # accounts carry their own name: keys). When it ends in the
            # <major>.<minor>.x convention, that suffix answers to the
            # declared version; refresh-{definition,grafana}.sh regenerate it
            # (PR #47 — four shipped names had drifted with nothing checking).
            if (match(val, /[0-9]+\.[0-9]+\.x$/)) {
              nv = substr(val, RSTART, RLENGTH - 2)
              if (nv != minor)
                report(NR, sprintf("display name \"%s\" states %s, not %s", val, nv, minor))
            }
          } else if (key == "purl") {
            if (match(val, /@[^@[:space:]]+$/)) {
              pv = substr(val, RSTART + 1, RLENGTH - 1)
              # purl grammar: qualifiers (?...) and subpath (#...) are not
              # part of the version, and a leading v is canonical for
              # pkg:golang — the same tolerance the url branch gives git refs.
              sub(/[?#].*$/, "", pv)
              if (pv != want && pv != ("v" want))
                report(NR, sprintf("purl \"%s\" states %s", val, pv))
            }
          } else if (key == "url") {
            # Every full semver the url states, wherever it sits in the path —
            # the repackage archetype names the version twice (directory and
            # filename) and PR #36 moved only the first. A leading "v" is the
            # git-ref spelling and not a disagreement.
            # ponytail: three-part tokens only, matched even mid-word — a
            # 13.1.2-rc1 url passes as 13.1.2, and a two-part upstream (2.44)
            # is never url-compared; tighten when either shape lands.
            s = val
            while (match(s, /[0-9]+\.[0-9]+\.[0-9]+(\+[A-Za-z0-9.-]+)?/)) {
              tok = substr(s, RSTART, RLENGTH)
              s = substr(s, RSTART + RLENGTH)
              if (tok != want) report(NR, sprintf("source url states %s", tok))
            }
          }
        }' "$file")
      if [ -n "$incoherent" ]; then
        printf '%s\n' "$incoherent"
        violations=$((violations + $(printf '%s\n' "$incoherent" | wc -l)))
      fi
    fi
  fi

  # Definitions are alpine only for now (review F28, docs/CONVENTIONS.md
  # Naming and Definitions, ADR 0001: the deb path is unverified). Read from
  # the parsed YAML: every repositories: entry (the top-level contents: or a
  # build's, block or flow list or a single string) holds /alpine/v<M>.<m>/,
  # any other is refused by file:line (an allowlist: a blocklist of distro
  # words let unnamed sources through); all entries name one release, else the
  # second release's first line fails naming both. A top-level os-release: id:
  # other than alpine (any case) and a base: naming a debian, ubuntu, wolfi or
  # distroless image are refused by file:line. The frontend tag on the
  # '# syntax=' line is the build tool's OS, not read.
  if [[ "$file" == "$ROOT"/image/*/image.yaml ]]; then
    os_out=$(python3 - "$file" "$rel" <<'PY'
import re, sys
import yaml
path, rel = sys.argv[1:3]
try:
    with open(path) as f:
        root = yaml.compose(f)
except yaml.YAMLError:
    sys.exit(0)  # already reported by the uses: check
# distroless first: its image names carry the debian they build on
bases = [(b, re.compile(b, re.I)) for b in ("distroless", "wolfi", "ubuntu", "debian")]
def named(value):
    for b, pat in bases:
        if pat.search(value):
            return b
    return None
conv = "(CONVENTIONS alpine-only, ADR 0001)"
def refuse(node, base):
    ln = node.start_mark.line + 1
    print(f"::error file={rel},line={ln}::{rel}:{ln}: base is {base}, not alpine {conv}")
alpine_repo = re.compile(r'/alpine/v([0-9]+\.[0-9]+)/')
releases = {}  # release -> line of its first entry
def walk(node):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            key = k.value if isinstance(k, yaml.ScalarNode) else None
            items = v.value if isinstance(v, yaml.SequenceNode) else [v]
            if key == "repositories":
                for item in items:
                    if isinstance(item, yaml.ScalarNode) and item.tag.endswith(":null"):
                        continue  # no entry
                    ln = item.start_mark.line + 1
                    entry = item.value.strip() if isinstance(item, yaml.ScalarNode) else "a non-string entry"
                    m = alpine_repo.search(entry)
                    if not m:
                        print(f"::error file={rel},line={ln}::{rel}:{ln}: {entry} is not an alpine repository {conv}")
                    else:
                        releases.setdefault("v" + m.group(1), ln)
            if key == "base":
                for item in items:
                    if isinstance(item, yaml.ScalarNode) and named(item.value):
                        refuse(item, named(item.value))
            walk(v)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            walk(item)
if isinstance(root, yaml.MappingNode):
    walk(root)
    if len(releases) > 1:
        order = sorted(releases, key=lambda r: tuple(int(x) for x in r[1:].split(".")))
        ln = max(releases.values())
        print(f"::error file={rel},line={ln}::{rel}:{ln}: alpine releases {' and '.join(order)} mixed in one definition's repositories: {conv}")
    for k, v in root.value:
        if isinstance(k, yaml.ScalarNode) and k.value == "os-release" and isinstance(v, yaml.MappingNode):
            for ik, iv in v.value:
                if isinstance(ik, yaml.ScalarNode) and ik.value == "id" and isinstance(iv, yaml.ScalarNode) and iv.value.strip().lower() != "alpine":
                    refuse(iv, iv.value.strip())
PY
)
    if [ -n "$os_out" ]; then
      printf '%s\n' "$os_out"
      violations=$((violations + $(printf '%s\n' "$os_out" | wc -l)))
    fi
  fi
done < <([ ${#scan_dirs[@]} -gt 0 ] && find "${scan_dirs[@]}" -type f -name '*.yaml' -print0)

# --- variant parity (docs/CONVENTIONS.md, "Naming") -------------------------
#
# Two definitions publishing ONE repository are a runtime/variant pair: the
# variant is its sibling plus a package, shipped as a different tag. So both
# have to build the same source — the frontend pin, `vars:`, and every
# url:/checksum: line byte-equal. A drifted pin means the compat image quietly
# stopped being the runtime image plus a shell, which is exactly the claim
# image/valkey-compat/image.yaml makes in prose and nothing was checking.
#
# Keyed on the published repository rather than on a `-<variant>` name suffix,
# so the three cert-manager definitions (one monorepo, three repositories) are
# correctly not a pair.
source_pins() { # definition path — the fields a pair must agree on
  # The frontend pattern is the lenient one the pinning check above uses. Keyed
  # on exactly one space, a `#syntax=` line — valid and digest-pinned by that
  # check — dropped out of both sides here and a drifted frontend compared equal.
  awk '/^#[[:space:]]*syntax=/ { print; next }
       /^vars:[[:space:]]*$/ { invars = 1; print; next }
       invars && /^[^[:space:]#]/ { invars = 0 }
       invars { print; next }
       /^[[:space:]]*-?[[:space:]]*(url|checksum):[[:space:]]/ {
         sub(/^[[:space:]]*-?[[:space:]]*/, ""); print
       }' "$1"
}

if [ -d "$ROOT/image" ]; then
  declare -A first_def=()
  while IFS= read -r def; do
    [ -f "$def" ] || continue
    rel="${def#"$ROOT"/}"
    repo="$(published_repository "$def")"
    [ -n "$repo" ] || continue
    if [ -z "${first_def[$repo]:-}" ]; then
      first_def[$repo]="$def"
      continue
    fi
    sibling="${first_def[$repo]}"
    if ! diff=$(diff <(source_pins "$sibling") <(source_pins "$def")); then
      echo "::error file=${rel}::variant parity (docs/CONVENTIONS.md, Naming): this definition publishes '${repo}', the same repository as '${sibling#"$ROOT"/}', so the two are a runtime/variant pair and must build byte-equal source (frontend pin, vars:, url:, checksum:). They differ:"
      printf '%s\n' "$diff" | sed 's/^/  /'
      violations=$((violations + 1))
    fi
  done < <(find "$ROOT/image" -mindepth 2 -maxdepth 2 -type f -name 'image.yaml' | sort)
fi

# --- every workflow is one YAML document (review findings 3 and 4, 3.14) ----
# The workflow rules below read each workflow as one parsed YAML document and
# would pass over a file that is not one (two documents, a YAML error, no
# document at all) without a word. Such a file fails here, once, by name and
# line.
if [ -d "$ROOT/.github/workflows" ]; then
  parse_out=$(python3 - "$ROOT" <<'PY'
import os, sys, glob
import yaml
root = sys.argv[1]
paths = glob.glob(os.path.join(root, ".github/workflows/*.yml")) + glob.glob(os.path.join(root, ".github/workflows/*.yaml"))
for path in sorted(paths):
    rel = os.path.relpath(path, root)
    ln, why = 1, "no document"
    try:
        with open(path) as f:
            doc = yaml.compose(f)
        if doc is not None:
            continue
    except yaml.YAMLError as e:
        mark = getattr(e, "problem_mark", None)
        ln, why = (mark.line + 1 if mark else 1), str(e).splitlines()[0]
    print(f"::error file={rel},line={ln}::{rel}: not one YAML document (lint-pins cannot check it): {why}")
PY
)
  if [ -n "$parse_out" ]; then
    printf '%s\n' "$parse_out"
    violations=$((violations + $(printf '%s\n' "$parse_out" | wc -l)))
  fi
fi

# --- npm installs from a committed lockfile (review F29, Req 7.5) -----------
if [ -d "$ROOT/.github/workflows" ]; then
  npm_out=$(python3 - "$ROOT" <<'PY'
import os, re, sys, glob
import yaml
root = sys.argv[1]
# a command word starts the text or follows a blank or a shell operator
word = re.compile(r'(?:^|(?<=[\s;&|(`"\']))(npm|yarn|pnpm|npx|bunx|corepack)(?=$|[\s;&|)`"\'])')
runners = ("yarn", "pnpm", "npx", "bunx", "corepack")
# npm options that take the next word as their value
valued = ("--prefix", "-C", "-w", "--workspace", "--userconfig", "--cache", "--registry", "--loglevel")
audit = re.compile(r'(?:^|(?<=[\s;&|(`"\']))npm\s+audit\s+signatures(?=$|[\s;&|)`"\'])')
# the signature script's path and its one argument, the directory (spec PR I)
audit_script = re.compile(r'(?:^|(?<=[\s;&|(`"\']))((?:[^\s;&|()`"\']*/)?scripts/npm-audit-signatures\.sh)\s+([^\s;&|()`"\'<>]+)(?=\s*(?:$|[;&|)`]))')
swallow = re.compile(r'\s*\|\|')
errexit_off = re.compile(r'(?:^|[\s;&|(])set\s+(?:\+[a-zA-Z]*e|\+o\s+errexit)')
lead_cd = re.compile(r'\s*cd\s+([^\s;&|]+)\s*&&')
def scalar(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
def wdir(node):
    run = scalar(scalar(node, "defaults"), "run")
    v = scalar(run, "working-directory")
    return v.value if isinstance(v, yaml.ScalarNode) else None
def norm(d):
    return os.path.normpath(d or ".")
def subcommand(rest):
    # the first word after npm that is neither an option nor an option's value
    words = rest.split()
    k = 0
    while k < len(words) and words[k].startswith("-"):
        k += 2 if words[k] in valued else 1
    return words[k] if k < len(words) else None
for path in sorted(glob.glob(os.path.join(root, ".github/workflows/*.y*ml"))):
    rel = os.path.relpath(path, root)
    with open(path) as f:
        text = f.read()
    raw = text.splitlines()
    try:
        doc = yaml.compose(text)
    except yaml.YAMLError:
        continue  # reported above as not one YAML document
    jobs = scalar(doc, "jobs")
    if not isinstance(jobs, yaml.MappingNode):
        continue
    wf_dir = wdir(doc)
    for jk, job in jobs.value:
        steps = scalar(job, "steps")
        if not isinstance(steps, yaml.SequenceNode):
            continue
        job_dir = wdir(job) or wf_dir
        cis, audits = [], []   # (order in the job, dir, line)
        order = 0
        for i, step in enumerate(steps.value):
            run = scalar(step, "run")
            if not isinstance(run, yaml.ScalarNode):
                continue
            wd = scalar(step, "working-directory")
            d = norm(wd.value if isinstance(wd, yaml.ScalarNode) else job_dir)
            coe = scalar(step, "continue-on-error")
            can_fail = not (isinstance(coe, yaml.ScalarNode) and coe.value.strip() != "false")
            # each command is found on its raw lines, comments left out and a
            # backslash line break joined, so the report names the line a
            # reader sees; a block scalar ends on the line before its end mark
            last = run.end_mark.line if run.end_mark.column > 0 else run.end_mark.line - 1
            logical, start = "", None
            lines = []
            for n in range(run.start_mark.line, min(last + 1, len(raw))):
                line = re.sub(r'(^|\s)#.*$', '', raw[n])
                if n == run.start_mark.line:
                    line = line.split("run:", 1)[-1]
                if start is None:
                    start = n
                if line.rstrip().endswith("\\"):
                    logical += line.rstrip()[:-1] + " "
                    continue
                lines.append((start, logical + line))
                logical, start = "", None
            if start is not None:
                lines.append((start, logical))
            errexit = True
            for n, line in lines:
                ld = d
                m = lead_cd.match(line)
                if m:
                    ld = norm(os.path.join(d, m.group(1)))
                for w in word.finditer(line):
                    tool = w.group(1)
                    if tool in runners:
                        what = tool
                    else:
                        sub = subcommand(line[w.end():])
                        if sub in (None, "ci", "audit"):
                            if sub == "ci":
                                order += 1
                                cis.append((order, ld, n + 1))
                            continue
                        what = f"npm {sub}"
                    print(f"::error file={rel},line={n + 1}::{rel}:{n + 1}: {what} without a lockfile (Req 7.5): use npm ci in a directory that commits package.json and package-lock.json (as test/renovate/)")
                found = [(a.start(), a.end(), ld) for a in audit.finditer(line)]
                # only the repository's own script, written out, with a
                # written-out directory is an audit (review of PR I, finding 6)
                found += [(a.start(), a.end(), norm(os.path.join(ld, a.group(2)))) for a in audit_script.finditer(line)
                          if norm(os.path.join(ld, a.group(1))) == "scripts/npm-audit-signatures.sh" and "$" not in a.group(1) + a.group(2)]
                for a_start, a_end, ad in sorted(found):
                    off = errexit_off.search(line, 0, a_start)
                    if off:
                        errexit = False
                    if not can_fail or not errexit or swallow.match(line, a_end):
                        print(f"::error file={rel},line={n + 1}::{rel}:{n + 1}: npm audit signatures cannot fail the job (continue-on-error, set +e before it, or || after it) (Req 7.5)")
                        continue
                    order += 1
                    audits.append((order, ad))
                if errexit_off.search(line):
                    errexit = False
        for k, d, ln in cis:
            if not os.path.isfile(os.path.join(root, d, "package-lock.json")):
                print(f"::error file={rel},line={ln}::{rel}:{ln}: npm ci in {d}/ has no package-lock.json committed beside a package.json (Req 7.5)")
            elif not any(j > k and ad == d for j, ad in audits):
                print(f"::error file={rel},line={ln}::{rel}:{ln}: npm ci in {d}/ is not followed in job '{jk.value}' by npm audit signatures in that directory (Req 7.5)")
PY
)
  if [ -n "$npm_out" ]; then
    printf '%s\n' "$npm_out"
    violations=$((violations + $(printf '%s\n' "$npm_out" | wc -l)))
  fi
fi

# --- BuildKit and binfmt pinned by digest (review F30, Req 7.5) -------------
if [ -d "$ROOT/.github/workflows" ]; then
  bk_out=$(python3 - "$ROOT" <<'PY'
import os, re, sys, glob
import yaml
root = sys.argv[1]
tag = r':[A-Za-z0-9_][A-Za-z0-9._-]{0,127}@sha256:[a-f0-9]{64}'
buildkit = re.compile(r'image=moby/buildkit' + tag)
binfmt = re.compile(r'tonistiigi/binfmt' + tag)
def scalar(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
def text(node):
    return node.value.strip() if isinstance(node, yaml.ScalarNode) else ""
for path in sorted(glob.glob(os.path.join(root, ".github/workflows/*.y*ml"))):
    rel = os.path.relpath(path, root)
    try:
        with open(path) as f:
            doc = yaml.compose(f)
    except yaml.YAMLError:
        continue  # yamllint and actionlint report an unreadable workflow
    jobs = scalar(doc, "jobs")
    if not isinstance(jobs, yaml.MappingNode):
        continue
    for _, job in jobs.value:
        steps = scalar(job, "steps")
        if not isinstance(steps, yaml.SequenceNode):
            continue
        for step in steps.value:
            uses = scalar(step, "uses")
            u = text(uses)
            if not u:
                continue
            ln = uses.start_mark.line + 1
            with_ = scalar(step, "with")
            if u.startswith("docker/setup-buildx-action@"):
                opts = [l.strip() for l in text(scalar(with_, "driver-opts")).splitlines()]
                if not any(buildkit.fullmatch(l) for l in opts):
                    print(f"::error file={rel},line={ln}::{rel}:{ln}: setup-buildx-action without a BuildKit digest (driver-opts image=moby/buildkit:vX.Y.Z@sha256:...) (Req 7.5)")
            elif u.startswith("docker/setup-qemu-action@"):
                if not binfmt.fullmatch(text(scalar(with_, "image"))):
                    print(f"::error file={rel},line={ln}::{rel}:{ln}: setup-qemu-action without a binfmt digest (image: tonistiigi/binfmt:qemu-vX.Y.Z@sha256:...) (Req 7.5)")
PY
)
  if [ -n "$bk_out" ]; then
    printf '%s\n' "$bk_out"
    violations=$((violations + $(printf '%s\n' "$bk_out" | wc -l)))
  fi
fi

# --- the Renovate bot image pinned by digest (review F30 part 3, Req 7.5) ---
if [ -d "$ROOT/.github/workflows" ]; then
  rb_out=$(python3 - "$ROOT" <<'PY'
import os, re, sys, glob, json
import yaml
root = sys.argv[1]
default_image = "ghcr.io/renovatebot/renovate"
pinned = re.compile(r'([A-Za-z0-9_][A-Za-z0-9._-]{0,127})@sha256:[a-f0-9]{64}')
lock_rel = "test/renovate/package-lock.json"
def scalar(node, key):
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None
def text(node):
    return node.value.strip() if isinstance(node, yaml.ScalarNode) else ""
try:
    with open(os.path.join(root, lock_rel)) as f:
        locked = json.load(f)["packages"]["node_modules/renovate"]["version"]
except (OSError, ValueError, KeyError, TypeError):
    locked = None
for path in sorted(glob.glob(os.path.join(root, ".github/workflows/*.y*ml"))):
    rel = os.path.relpath(path, root)
    try:
        with open(path) as f:
            doc = yaml.compose(f)
    except yaml.YAMLError:
        continue  # yamllint and actionlint report an unreadable workflow
    jobs = scalar(doc, "jobs")
    if not isinstance(jobs, yaml.MappingNode):
        continue
    for _, job in jobs.value:
        steps = scalar(job, "steps")
        if not isinstance(steps, yaml.SequenceNode):
            continue
        for step in steps.value:
            uses = scalar(step, "uses")
            if not text(uses).startswith("renovatebot/github-action@"):
                continue
            ln = uses.start_mark.line + 1
            err = f"::error file={rel},line={ln}::{rel}:{ln}:"
            with_ = scalar(step, "with")
            image = text(scalar(with_, "renovate-image"))
            m = pinned.fullmatch(text(scalar(with_, "renovate-version")))
            if image not in ("", default_image) or not m:
                print(f"{err} renovatebot/github-action without a bot image digest (renovate-version {locked or '<version>'}@sha256:<64 hex>, renovate-image absent or {default_image}); the action runs <renovate-image>:<renovate-version> (Req 7.5)")
            elif locked is None:
                print(f"{err} bot image {m.group(1)} has no validator lockfile renovate version to match ({lock_rel}, packages[\"node_modules/renovate\"].version) (Req 7.5)")
            elif m.group(1) != locked:
                print(f"{err} bot image {m.group(1)} differs from the validator lockfile renovate {locked} ({lock_rel}) (Req 7.5)")
PY
)
  if [ -n "$rb_out" ]; then
    printf '%s\n' "$rb_out"
    violations=$((violations + $(printf '%s\n' "$rb_out" | wc -l)))
  fi
fi

# --- the Go toolchain comes through the module proxy (review F30, Req 7.5) --
gt_out=$(go_toolchain_rule)
if [ -n "$gt_out" ]; then
  printf '%s\n' "$gt_out"
  violations=$((violations + $(printf '%s\n' "$gt_out" | wc -l)))
fi

# Chart directories hold only their allowed files (see the header)
ch_out=$(python3 - "$ROOT" <<'PY'
import os, sys
import yaml
root = sys.argv[1]
allowed = ("chart.yaml", "README.md", "config/values-hardened.yaml")
msg = ("chart directories hold only chart.yaml, README.md and config/values-hardened.yaml; "
       "upstream templates are never edited (CONVENTIONS Chart override style)")
chart = os.path.join(root, "chart")
style = "(CONVENTIONS Chart override style)"
for name in sorted(os.listdir(chart)) if os.path.isdir(chart) else []:
    d = os.path.join(chart, name)
    if not os.path.isdir(d):
        continue
    # adapted or owned by which manifest exists, as render-chart.sh decides:
    # a lowercase chart.yaml without a Helm Chart.yaml is adapted; a
    # Chart.yaml beside an upstream: key is both, read as adapted so the
    # Chart.yaml fails as a file outside the allowed set
    entries = os.listdir(d)
    if "chart.yaml" not in entries:
        continue  # an owned chart, or no chart
    try:
        with open(os.path.join(d, "chart.yaml")) as f:
            pin = yaml.safe_load(f)
    except (OSError, yaml.YAMLError):
        pin = None  # no readable pin manifest: validate reports it against the schema
    has_key = isinstance(pin, dict) and "upstream" in pin
    if "Chart.yaml" in entries and not has_key:
        continue  # an owned chart
    if isinstance(pin, dict) and not pin.get("upstream"):
        path = f"chart/{name}/chart.yaml"
        print(f"::error file={path}::{path}: adapted chart without an upstream pin {style}")
    for top, dirs, files in os.walk(d):
        for dn in sorted(dirs):
            if os.path.islink(os.path.join(top, dn)):
                path = f"chart/{name}/{os.path.relpath(os.path.join(top, dn), d)}"
                print(f"::error file={path}::{path}: a symlinked directory in an adapted chart; {msg}")
        dirs[:] = sorted(dn for dn in dirs if not os.path.islink(os.path.join(top, dn)))
        for fn in sorted(files):
            rel = os.path.relpath(os.path.join(top, fn), d)
            path = f"chart/{name}/{rel}"
            if os.path.islink(os.path.join(top, fn)):
                print(f"::error file={path}::{path}: a symlink in an adapted chart; {msg}")
            elif rel not in allowed:
                print(f"::error file={path}::{path}: {msg}")
PY
)
if [ -n "$ch_out" ]; then
  printf '%s\n' "$ch_out"
  violations=$((violations + $(printf '%s\n' "$ch_out" | wc -l)))
fi

if [ "$violations" -gt 0 ]; then
  echo "lint-pins: ${violations} violation(s) — see docs/CONVENTIONS.md (Pinning, Upstream tracking, Naming)"
  exit 1
fi
echo "lint-pins: all pinning conventions satisfied"
