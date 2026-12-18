# make_jq.py: for each character and form, cut the jq program and the recipe's last two
# pipeline lines from the rendered README.md, and write the payloads: one in-toto
# statement whose predicate holds the five declared values, the ref written with the
# JSON escape \uXXXX, and the same wrapped as cosign prints it ({"payload": base64}).
import base64, json, os, re
E = "/tmp/claude-1000/s/301672268675/scratchpad/escapes"
EXP = {"builder_identity": "https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main",
       "build_type": "https://actions.github.io/buildtypes/workflow/v1",
       "source_repository": "https://github.com/mm-weber/dhc-pipeline",
       "workflow_path": ".github/workflows/build.yml"}
for cp in ("0085", "2028", "2029"):
    d = f"{E}/jq/{cp}"
    os.makedirs(d, exist_ok=True)
    for name, ref in (("payload", "refs/heads/main\\u" + cp), ("payload-without-char", "refs/heads/main")):
        stmt = ('{"_type":"https://in-toto.io/Statement/v1","predicateType":"https://slsa.dev/provenance/v1",'
                '"predicate":{"buildDefinition":{"buildType":"%s","externalParameters":{"workflow":'
                '{"ref":"%s","repository":"%s","path":"%s"}}},"runDetails":{"builder":{"id":"%s"}}}}\n'
                % (EXP["build_type"], ref, EXP["source_repository"], EXP["workflow_path"], EXP["builder_identity"]))
        assert json.loads(stmt)
        open(f"{d}/{name}.json", "w", encoding="ascii").write(stmt)
        open(f"{d}/{name}-envelope.json", "w", encoding="ascii").write(
            json.dumps({"payloadType": "application/vnd.in-toto+json", "payload": base64.b64encode(stmt.encode()).decode(), "signatures": []}) + "\n")
    for form in ("raw", "esc"):
        lines = open(f"{E}/out/{cp}/{form}/README.md", encoding="utf-8").read().split("\n")
        i = [k for k, l in enumerate(lines) if "jq -es 'any(.[]; " in l]
        assert len(i) == 1, i
        jl = lines[i[0]]
        prog = re.search(r"jq -es '(any\(\.\[\]; .*\))'   # ", jl).group(1)
        open(f"{d}/prog-{form}.jq", "w", encoding="utf-8").write(prog)
        # the recipe's last two pipeline lines, fed by the envelope instead of cosign
        assert lines[i[0] - 1] == "  | jq -r '.payload | @base64d' \\"
        open(f"{d}/tail-{form}.sh", "w", encoding="utf-8").write(
            "set -euo pipefail\ncat \"$1\" \\\n" + lines[i[0] - 1] + "\n" + jl + "\n")
    print(cp, "ok")
