import re, sys
readme, ref, out = sys.argv[1:4]
text = open(readme).read()
m = re.search(r"<!-- render-verification:begin -->\n```sh\n(.*?)```\n<!-- render-verification:end -->", text, re.S)
if not m:
    print("::error::consumer-smoke: no rendered recipe between the render-verification markers in " + readme, file=sys.stderr)
    sys.exit(2)
lines = m.group(1).splitlines()
# assignments stay as they are (with REF replaced), and so does a 'set ...' line that opens the recipe:
# both are the prelude every step's shell starts with; commands are grouped with their continuation lines
prelude, steps, cur = [], [], []
for line in lines:
    if re.match(r"^\s*#", line) or not line.strip():
        if cur: cur.append(line)
        continue
    if re.match(r"^[A-Z_]+=", line) and not cur:
        if line.startswith("REF="):
            line = f"REF={ref}"
        prelude.append(line); continue
    if re.match(r"^set\s", line) and not cur and not steps:
        prelude.append(line); continue
    cur.append(line)
    if not line.rstrip().endswith("\\"):
        steps.append("\n".join(cur)); cur = []
if cur: steps.append("\n".join(cur))
with open(out + ".prelude", "w") as f:
    f.write("\n".join(prelude) + "\n")
with open(out, "w") as f:
    f.write("\x1e".join(steps))
with open(out + ".sets", "w") as f:
    f.write(str(sum(1 for l in lines if re.match(r"^set\s", l))) + "\n")
print(len(steps))
