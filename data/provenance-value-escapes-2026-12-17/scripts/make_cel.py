# make_cel.py: the tiny ValidatingPolicies (no images) and the Pods for step 3.
# The literal under test is cut, byte for byte, from the rendered policy (raw) and
# from its hand-escaped copy (esc). The reference for the declared value is built
# from the character's UTF-8 bytes, so it does not go through string-literal escapes.
import os, re
E = "/tmp/claude-1000/s/301672268675/scratchpad/escapes"
HEAD = """apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: {name}
spec:
  validationActions: [Deny]
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  validations:
"""
def block(expr, msg, msgexpr=None):
    s = f"    - expression: >-\n        {expr}\n      message: >-\n        {msg}\n"
    if msgexpr:
        s += f"      messageExpression: >-\n        {msgexpr}\n"
    return s
for cp in ("0085", "2028", "2029"):
    ch = chr(int(cp, 16))
    ref = '"refs/heads/main" + string(b"' + "".join(f"\\x{b:02x}" for b in ch.encode()) + '")'
    d = f"{E}/kyverno/{cp}"
    os.makedirs(d, exist_ok=True)
    open(f"{d}/pod.yaml", "w", encoding="utf-8").write(
        "apiVersion: v1\nkind: Pod\nmetadata:\n  name: payload-pod\n  namespace: default\n"
        f'  annotations:\n    dhc-ref: "refs/heads/main\\u{cp}"\nspec:\n  containers:\n'
        "    - name: app\n      image: ghcr.io/mm-weber/dhc/grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01\n")
    # control: the Pod carries the declared value (no literal under test)
    open(f"{d}/p3-payload-vs-bytes.yaml", "w", encoding="utf-8").write(
        HEAD.format(name="p3-payload-vs-bytes")
        + block(f'(object.metadata.annotations["dhc-ref"] == {ref})', "the payload does not hold the declared value"))
    # isolating reading: CEL handed the raw character, YAML delivering it through its own \\u escape
    open(f"{d}/p5-cel-raw-char.yaml", "w", encoding="utf-8").write(
        HEAD.format(name="p5-cel-raw-char")
        + f'    - expression: "({ref.replace(chr(92), chr(92) * 2).replace(chr(34), chr(92) + chr(34))} == \\"refs/heads/main\\u{cp}\\")"\n'
        + "      message: CEL does not read the raw character as the declared value\n")
    for form in ("raw", "esc"):
        txt = open(f"{E}/out/{cp}/{form}/verify-catalogue-images.yaml", encoding="utf-8").read()
        m = re.search(r'workflow\.ref == ("refs/heads/main[^"]*")\)\n', txt)
        lit = m.group(1)
        assert (ch in lit) == (form == "raw")
        open(f"{d}/literal-{form}.txt", "w", encoding="utf-8").write(lit)
        shape = f'"size=" + string(size({lit})) + " bytes=" + string(size(bytes({lit})))'
        open(f"{d}/p1-lit-vs-bytes-{form}.yaml", "w", encoding="utf-8").write(
            HEAD.format(name=f"p1-lit-vs-bytes-{form}")
            + block(f"({ref} == {lit})", "the rendered literal is not the declared value", shape))
        open(f"{d}/p2-lit-vs-payload-{form}.yaml", "w", encoding="utf-8").write(
            HEAD.format(name=f"p2-lit-vs-payload-{form}")
            + block(f'(object.metadata.annotations["dhc-ref"] == {lit})', "the rendered literal is not the payload's value", shape))
        open(f"{d}/p4-lit-shape-{form}.yaml", "w", encoding="utf-8").write(
            HEAD.format(name=f"p4-lit-shape-{form}")
            + block(f"(false && {lit} == {lit})", "always fails, to print the literal's shape", shape))
    print(cp, "ok")
