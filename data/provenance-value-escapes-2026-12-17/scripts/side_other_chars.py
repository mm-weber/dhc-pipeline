# side_other_chars.py: what ensure_ascii=True would do to other non-ASCII values: U+00E9
# (BMP) and U+1F600 (astral, which json.dumps escapes as a surrogate pair), each in the
# block-scalar tiny policy (literal vs UTF-8 bytes reference) and in a jq comparison.
import json, os
E = "/tmp/claude-1000/s/301672268675/scratchpad/escapes"
HEAD = open(f"{E}/kyverno/2028/p1-lit-vs-bytes-esc.yaml", encoding="utf-8").read().split("  validations:\n")[0]
for cp in ("00e9", "1f600"):
    ch = chr(int(cp, 16)); d = f"{E}/kyverno/side-{cp}"; os.makedirs(d, exist_ok=True)
    ref = '"refs/heads/main" + string(b"' + "".join(f"\\x{b:02x}" for b in ch.encode()) + '")'
    open(f"{d}/pod.yaml", "w", encoding="utf-8").write(open(f"{E}/kyverno/2028/pod.yaml", encoding="utf-8").read())
    for form, lit in (("raw", json.dumps("refs/heads/main" + ch, ensure_ascii=False)), ("esc", json.dumps("refs/heads/main" + ch))):
        name = f"side-{cp}-{form}"
        open(f"{d}/{form}.yaml", "w", encoding="utf-8").write(
            HEAD.replace("name: p1-lit-vs-bytes-esc", f"name: {name}") + "  validations:\n"
            + f"    - expression: >-\n        ({ref} == {lit})\n      message: >-\n        differs\n")
        open(f"{d}/jq-{form}.txt", "w", encoding="utf-8").write(lit)
        print(cp, form, lit)
