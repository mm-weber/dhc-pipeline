
import json, glob, os, re, shutil, subprocess, sys
repo, work = sys.argv[1], sys.argv[2]
pat = re.compile(r"(?:triage/)?LOG\.md(?:#[A-Za-z0-9._-]+|\s+\d{4}-\d{2}-\d{2})")
def setup(name):
    root = os.path.join(work, name)
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(os.path.join(root, "triage"))
    shutil.copy(os.path.join(repo, "triage/LOG.md"), os.path.join(root, "triage/LOG.md"))
    shutil.copytree(os.path.join(repo, "triage/vex"), os.path.join(root, "triage/vex"))
    return root
def nie(root):
    out = []
    for p in sorted(glob.glob(os.path.join(root, "triage/vex/*.json"))):
        d = json.load(open(p))
        for k, s in enumerate(d.get("statements") or []):
            if s.get("justification") == "vulnerable_code_not_in_execute_path":
                out.append((p, k, s["vulnerability"]["name"], pat.findall(s.get("status_notes") or "")))
    return out
def lint(root, script):
    r = subprocess.run(["bash", script, "statements", root], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr
def retarget(root, mapping):  # mapping: name -> new citation (or callable on statement)
    for p in sorted(glob.glob(os.path.join(root, "triage/vex/*.json"))):
        d = json.load(open(p)); changed = False
        for s in d.get("statements") or []:
            n = s["vulnerability"]["name"]
            if s.get("justification") == "vulnerable_code_not_in_execute_path" and n in mapping:
                m = mapping[n]
                if callable(m): m(s)
                else: s["status_notes"] = pat.sub(lambda _: m, s.get("status_notes") or "")
                changed = True
        if changed: json.dump(d, open(p, "w"))
script = os.path.join(repo, "scripts/lint-log-anchors.sh")
mode = sys.argv[3]
if mode == "cross":
    base = nie(setup("x0"))
    names = [n for _, _, n, _ in base]; cites = {n: c[0].rstrip(".") for _, _, n, c in base}
    passed, refused = [], []
    for shift in range(1, len(names)):
        root = setup(f"x{shift}")
        mp = {names[i]: cites[names[(i + shift) % len(names)]] for i in range(len(names))}
        retarget(root, mp)
        rc, out = lint(root, script)
        for i, n in enumerate(names):
            donor = names[(i + shift) % len(names)]
            f66 = any(("statement " + n + " (") in l and "no cited section names its CVE id" in l for l in out.splitlines())
            (refused if f66 else passed).append(f"{n} <- citation of {donor} ({cites[donor][:60]})")
    print(f"PASSED F66 ({len(passed)}):"); print("\n".join("  " + x for x in passed))
    print(f"REFUSED ({len(refused)}):"); print("\n".join("  " + x for x in refused))
else:
    cases = {
      "h1": {n: "triage/LOG.md#triage-log" for n in ["CVE-2026-100349","CVE-2026-100351","CVE-2026-100352","CVE-2026-100353","CVE-2026-42151","CVE-2026-84445"]},
      "dated": {"CVE-2026-100352": "triage/LOG.md 2026-10-21"},
      "alias_str": {"CVE-2026-100352": lambda s: (s.__setitem__("status_notes", pat.sub("triage/LOG.md#2026-12-02-the-six-execute-path-statements-name-their-evidence-kind-f22", s["status_notes"])) if False else None, s["vulnerability"].__setitem__("aliases", "GHSA-4f8q-9m2v-c7xw"), s.__setitem__("status_notes", pat.sub(lambda _: "triage/LOG.md#2026-09-18-not-affected-cve-2026-84445-no-binary-in-the-grafana-image-builds-an-xds-server-186-225", s["status_notes"])))},
      "alias_word": {"CVE-2026-100352": lambda s: (s["vulnerability"].__setitem__("aliases", ["grafana"]), s.__setitem__("status_notes", pat.sub(lambda _: "triage/LOG.md#2026-09-18-not-affected-cve-2026-84445-no-binary-in-the-grafana-image-builds-an-xds-server-186-225", s["status_notes"])))},
      "control_unrelated": {"CVE-2026-100352": lambda s: s.__setitem__("status_notes", pat.sub(lambda _: "triage/LOG.md#2026-09-18-not-affected-cve-2026-84445-no-binary-in-the-grafana-image-builds-an-xds-server-186-225", s["status_notes"]))},
      "name_int": {"CVE-2026-100352": lambda s: s["vulnerability"].__setitem__("name", 100352)},
      "alias_upper_ghsa": {"CVE-2026-100352": lambda s: (s["vulnerability"].__setitem__("aliases", ["GHSA-4F8Q-9M2V-C7XW"]),)},
    }
    for name, mp in cases.items():
        root = setup("c_" + name)
        retarget(root, mp)
        rc, out = lint(root, script)
        print(f"== {name}: rc={rc}")
        print("   " + "\n   ".join(l[:330] for l in out.strip().splitlines()[-4:]))
