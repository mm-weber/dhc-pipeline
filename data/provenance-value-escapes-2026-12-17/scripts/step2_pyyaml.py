# step2_pyyaml.py <policy.yaml>: yaml.safe_load the rendered policy and print the
# provenance validation's expression (the last validation) as repr, or the error.
import sys, yaml
p = sys.argv[1]
try:
    doc = yaml.safe_load(open(p, encoding="utf-8"))
except yaml.YAMLError as e:
    print("LOAD ERROR:", type(e).__name__, str(e).replace("\n", " | "))
    sys.exit(1)
vals = doc["spec"]["validations"]
expr = vals[-1]["expression"]
tail = expr[expr.index("workflow.ref"):]
print("validations:", len(vals), "| last expression tail repr:", repr(tail))
print("message of last:", repr(vals[-1].get("message")))
print("keys after spec.validations[-1]:", sorted(vals[-1].keys()), "| top keys:", sorted(doc.keys()))
