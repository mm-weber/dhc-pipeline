# step5_md.py: the recipe block between the markers, read back three ways: text split
# on "\n" alone, str.splitlines(), and io readlines() (what the renderer splices with).
import io, sys
E = "/tmp/claude-1000/s/301672268675/scratchpad/escapes"
B, N = "<!-- render-verification:begin -->", "<!-- render-verification:end -->"
def block(lines):
    b = [i for i, l in enumerate(lines) if B in l][0]
    e = [i for i, l in enumerate(lines) if N in l][0]
    return lines[b + 1:e]
def verdict(lines):
    jq = [l for l in lines if "jq -es 'any(.[]; " in l]
    whole = [l for l in jq if l.rstrip("\n").endswith("built from this repository, workflow file and ref")]
    return f"{len(lines)} lines in the block; jq line pieces={len(jq)}, intact on one line={'yes' if len(whole) == 1 else 'no'}"
for cp in ("plain", "0085", "2028", "2029"):
    for form in ("raw", "esc"):
        for f in ("README.md", "user-manual.md"):
            p = f"{E}/out/{cp}/{form}/{f}"
            try:
                text = open(p, encoding="utf-8", newline="").read()
            except FileNotFoundError:
                continue
            with open(p, encoding="utf-8") as fh:
                rl = fh.readlines()
            print(f"{cp} {form} {f}")
            print("   split('\\n'):  ", verdict(block(text.split("\n"))))
            print("   splitlines():  ", verdict(block(text.splitlines())))
            print("   readlines():   ", verdict(block(rl)))
