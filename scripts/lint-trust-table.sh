#!/usr/bin/env bash
# lint-trust-table.sh [root]: every dependency the repository declares has a
# row in the trust-boundary table of docs/user-manual.md (requirements check,
# cluster 3.14, finding F36, the owner's option 2 of 2026-11-29). The table is
# the markdown table under the heading "Trust boundary: who owns what, and
# where the seams are".
#
# Collected from their declarations:
#   D1 every 'uses: owner/repo@...' in .github/workflows/*.yml and *.yaml,
#      as owner/repo (a subpath action or a reusable workflow counts as its
#      repository; a local './' action is skipped);
#   D2 every container image a workflow names, as its name without tag or
#      digest: a string 'image:' value (job container, service, an action's
#      'with: image'; an 'image:' whose value is a mapping is not an image),
#      a job 'container:' or a service given as a string, an 'env:' value
#      whose key ends in _IMAGE, a 'uses: docker://...' action, an image
#      pinned by digest ('<image>@sha256:...') in a 'run:' command of the
#      form 'docker run ...' (backslash continuation lines included, at the
#      line the image stands on), an 'image=...' line of 'with: driver-opts',
#      and the bot image of renovatebot/github-action ('with:
#      renovate-image', by default ghcr.io/renovatebot/renovate);
#   D3 every tool scripts/install-tool.sh installs: the arms of its
#      'case "$TOOL" in' block, each name of an arm such as 'crane|cosign)';
#   D4 every package of .github/requirements-ci.txt (compared by its PEP 503
#      name: case and the separators - _ . do not matter);
#   D5 every feed under the top-level 'feeds:' key of catalogue-policy.yaml.
# Workflows and the policy file are read as YAML (python3 with PyYAML) for
# their line numbers; a value holding a GitHub expression is skipped (that
# value alone). A workflow or the policy file that is not exactly one YAML
# document (none, several, or one YAML cannot parse) fails by name, at the
# line YAML stops at:
#   <file>:<line>: not one YAML document (lint-trust-table cannot check it)
#
# It passes when each collected name stands, as a whole name (not inside a
# longer word), in the first or second cell of some row of that table, alone
# or in a grouped row that lists several. Otherwise it fails (exit 1) with one
# line per missing name, at its first declaration:
#   <file>:<line>: <name> has no row in the trust-boundary table (docs/user-manual.md)
# A missing manual, heading or table fails by name. Exit 2 on usage.
set -euo pipefail

if [ $# -gt 1 ]; then
  echo "usage: lint-trust-table.sh [root]" >&2
  exit 2
fi
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ ! -d "$ROOT" ]; then
  echo "usage: lint-trust-table.sh [root]: '$ROOT' is not a directory" >&2
  exit 2
fi

exec python3 - "$ROOT" <<'PY'
import glob, os, re, sys
import yaml

root = sys.argv[1]
MANUAL = "docs/user-manual.md"
HEADING = "Trust boundary: who owns what, and where the seams are"

def die(msg):
    print("lint-trust-table: " + msg)
    sys.exit(1)

# The table: the first markdown table after the heading, before any other heading.
manual = os.path.join(root, MANUAL)
if not os.path.isfile(manual):
    die("%s is missing: the trust-boundary table lives there" % MANUAL)
with open(manual, encoding="utf-8") as f:
    mlines = f.read().splitlines()
start = None
for i, l in enumerate(mlines):
    if re.match(r"^#+\s+" + re.escape(HEADING) + r"\s*$", l):
        start = i
        break
if start is None:
    die("%s: no heading '%s'" % (MANUAL, HEADING))
rows = []
i = start + 1
while i < len(mlines) and not mlines[i].lstrip().startswith("|"):
    if mlines[i].startswith("#"):
        break
    i += 1
while i < len(mlines) and mlines[i].lstrip().startswith("|"):
    rows.append(mlines[i])
    i += 1
if len(rows) < 2:
    die("%s: no table under the heading '%s'" % (MANUAL, HEADING))
cells = []
for r in rows[2:]:  # past the header row and its separator
    parts = r.strip().strip("|").split("|")
    cells.append(" ".join(parts[:2]))

def covered(name, pip=False):
    if pip:
        body = "[-_.]+".join(re.escape(p) for p in re.split(r"[-_.]+", name))
        flags = re.IGNORECASE
    else:
        body, flags = re.escape(name), 0
    pat = re.compile(r"(?<![\w./-])" + body + r"(?![\w/-])(?!\.\w)", flags)
    return any(pat.search(c) for c in cells)

found = []  # (name, file, line, pip)

def add(name, rel, line, pip=False):
    found.append((name, rel, line, pip))

def image_name(ref):
    ref = ref.strip()
    if ref.startswith("docker://"):
        ref = ref[len("docker://"):]
    ref = ref.split("@", 1)[0]
    last = ref.rsplit("/", 1)
    if ":" in last[-1]:
        last[-1] = last[-1].split(":", 1)[0]
    return "/".join(last)

def scalar(node):
    return isinstance(node, yaml.ScalarNode) and isinstance(node.value, str) and "${{" not in node.value

def block_line(v, line, off):
    # the file line of line off of a scalar's value: a block scalar starts
    # on the line after its '|' or '>' indicator
    return line + (off + 1 if v.style in ("|", ">") else off)

def docker_run_images(v, rel, line):
    inside = False
    for off, rl in enumerate(v.value.splitlines()):
        if re.search(r"\bdocker\s+run\b", rl):
            inside = True
        if inside:
            for m in re.finditer(r"(?<![\w./:@$}-])([A-Za-z0-9][\w./:-]*)@sha256:", rl):
                add(image_name(m.group(1)), rel, block_line(v, line, off))
        inside = inside and rl.rstrip().endswith("\\")

def walk(node, rel):
    if isinstance(node, yaml.SequenceNode):
        for n in node.value:
            walk(n, rel)
        return
    if not isinstance(node, yaml.MappingNode):
        return
    pairs = {k.value: v for k, v in node.value if isinstance(k, yaml.ScalarNode)}
    for k, v in node.value:
        key = k.value if isinstance(k, yaml.ScalarNode) else None
        line = v.start_mark.line + 1
        if key == "uses" and scalar(v):
            ref = v.value.strip()
            if ref.startswith("./"):
                pass
            elif ref.startswith("docker://"):
                add(image_name(ref), rel, line)
            else:
                parts = ref.split("@", 1)[0].split("/")
                if len(parts) >= 2:
                    add("/".join(parts[:2]), rel, line)
                if parts[:2] == ["renovatebot", "github-action"]:
                    w = pairs.get("with")
                    bot = "ghcr.io/renovatebot/renovate"
                    if isinstance(w, yaml.MappingNode):
                        for wk, wv in w.value:
                            if wk.value == "renovate-image" and scalar(wv) and wv.value.strip():
                                bot = wv.value
                    add(image_name(bot), rel, line)
        elif key in ("image", "container") and scalar(v) and v.value.strip():
            add(image_name(v.value), rel, line)
        elif key == "services" and isinstance(v, yaml.MappingNode):
            for _, sv in v.value:
                if scalar(sv) and sv.value.strip():
                    add(image_name(sv.value), rel, sv.start_mark.line + 1)
        elif key == "env" and isinstance(v, yaml.MappingNode):
            for ek, ev in v.value:
                if isinstance(ek, yaml.ScalarNode) and str(ek.value).endswith("_IMAGE") and scalar(ev) and ev.value.strip():
                    add(image_name(ev.value), rel, ev.start_mark.line + 1)
        elif key == "run" and isinstance(v, yaml.ScalarNode) and isinstance(v.value, str):
            docker_run_images(v, rel, line)
        elif key == "driver-opts" and scalar(v):
            for off, dl in enumerate(v.value.splitlines()):
                m = re.match(r"^\s*image=(\S+)", dl)
                if m:
                    add(image_name(m.group(1)), rel, line + (off + 1 if v.style == "|" else 0))
        walk(v, rel)

broken = []  # files that are not exactly one YAML document

def compose_one(path, rel):
    # the single document of a YAML file, or None after recording it as broken
    with open(path, encoding="utf-8") as f:
        text = f.read()
    try:
        doc = yaml.compose(text)
    except yaml.YAMLError as e:
        mark = getattr(e, "problem_mark", None) or getattr(e, "context_mark", None)
        broken.append((rel, mark.line + 1 if mark else 1))
        return None
    if doc is None:
        broken.append((rel, 1))
    return doc

# D1, D2: workflows
wf = glob.glob(os.path.join(root, ".github/workflows/*.yml")) + glob.glob(os.path.join(root, ".github/workflows/*.yaml"))
for path in sorted(wf):
    rel = os.path.relpath(path, root)
    doc = compose_one(path, rel)
    if doc is not None:
        walk(doc, rel)

# D3: install-tool.sh, the arms of its case "$TOOL" block
rel = "scripts/install-tool.sh"
path = os.path.join(root, rel)
if os.path.isfile(path):
    inside = False
    with open(path, encoding="utf-8") as f:
        for n, l in enumerate(f, 1):
            if re.match(r'^\s*case\s+"?\$\{?TOOL\}?"?\s+in\b', l):
                inside = True
            elif inside and re.match(r"^\s*esac\b", l):
                inside = False
            elif inside:
                m = re.match(r"^\s*([A-Za-z0-9_.-]+(?:\s*\|\s*[A-Za-z0-9_.-]+)*)\s*\)", l)
                if m:
                    for t in m.group(1).split("|"):
                        add(t.strip(), rel, n)

# D4: requirements-ci.txt
rel = ".github/requirements-ci.txt"
path = os.path.join(root, rel)
if os.path.isfile(path):
    with open(path, encoding="utf-8") as f:
        for n, l in enumerate(f, 1):
            m = re.match(r"^([A-Za-z0-9][A-Za-z0-9._-]*)\s*(?:\[[^]]*\])?\s*(?:[=<>!~;@\\]|$)", l)
            if m:
                add(m.group(1), rel, n, pip=True)

# D5: feeds of catalogue-policy.yaml
rel = "catalogue-policy.yaml"
path = os.path.join(root, rel)
if os.path.isfile(path):
    doc = compose_one(path, rel)
    if isinstance(doc, yaml.MappingNode):
        for k, v in doc.value:
            if k.value == "feeds" and isinstance(v, yaml.MappingNode):
                for fk, fv in v.value:
                    add(fk.value, rel, fk.start_mark.line + 1)

missing, seen = [], set()
for name, rel, line, pip in found:
    if name in seen:
        continue
    seen.add(name)
    if not covered(name, pip):
        missing.append("%s:%d: %s has no row in the trust-boundary table (%s)" % (rel, line, name, MANUAL))
for rel, line in broken:
    print("%s:%d: not one YAML document (lint-trust-table cannot check it)" % (rel, line))
for m in missing:
    print(m)
sys.exit(1 if missing or broken else 0)
PY
