#!/usr/bin/env bash
# step1_render.sh <cp>: declare ref = "refs/heads/main" + U+<cp> (YAML escape in the
# declaration so PyYAML loads the character), release.provenance: required, render,
# record status and output, keep the rendered files, then restore the tree.
set -u
CP="$1"
E=/tmp/claude-1000/s/301672268675/scratchpad/escapes
T=$E/tree
O=$E/out/$CP
mkdir -p "$O/raw" "$O/esc"
git -C "$T" checkout -q -- .
python3 - "$T/catalogue-policy.yaml" "$CP" <<'PY'
import sys
p, cp = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()
a = s.replace("\n  provenance: report\n", "\n  provenance: required\n", 1)
b = a.replace("\n      ref: refs/heads/main\n", '\n      ref: "refs/heads/main\\u%s"\n' % cp, 1)
assert s.count("\n  provenance: report\n") == 1 and a != s and b != a
open(p, "w", encoding="utf-8").write(b)
PY
git -C "$T" diff -U0 -- catalogue-policy.yaml | grep '^[-+] ' > "$O/declaration.diff"
python3 -c 'import sys,yaml; v=yaml.safe_load(open(sys.argv[1]))["verification"]["provenance"]["expectations"]["ref"]; print(repr(v), [hex(ord(c)) for c in v[-2:]], len(v))' "$T/catalogue-policy.yaml" > "$O/declared.txt" 2>&1
( cd "$T" && bash scripts/render-verification.sh "$T" ) > "$O/render.out" 2>&1; echo $? > "$O/render.rc"
( cd "$T" && bash scripts/render-verification.sh --check "$T" ) > "$O/check.out" 2>&1; echo $? > "$O/check.rc"
cp "$T/policies/verify-catalogue-images.yaml" "$O/raw/verify-catalogue-images.yaml"
cp "$T/README.md" "$O/raw/README.md"
cp "$T/docs/user-manual.md" "$O/raw/user-manual.md"
git -C "$T" diff --stat > "$O/render.diffstat"
git -C "$T" checkout -q -- .
