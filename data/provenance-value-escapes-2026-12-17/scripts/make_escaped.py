# make_escaped.py <outdir> <cp>: the escaped form, a second copy of each rendered file
# with the one raw character replaced by its JSON escape, as ensure_ascii=True writes it.
import json, sys
o, cp = sys.argv[1], sys.argv[2]
ch = chr(int(cp, 16))
esc = json.dumps(ch)[1:-1]
assert json.dumps("refs/heads/main" + ch) == '"refs/heads/main' + esc + '"'
assert json.dumps("refs/heads/main" + ch, ensure_ascii=False) == '"refs/heads/main' + ch + '"'
for f in ("verify-catalogue-images.yaml", "README.md", "user-manual.md"):
    s = open(f"{o}/raw/{f}", encoding="utf-8").read()
    n = s.count(ch)
    open(f"{o}/esc/{f}", "w", encoding="utf-8").write(s.replace(ch, esc))
    print(f, "replaced", n, "x", repr(ch), "by", esc)
