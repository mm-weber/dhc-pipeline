# side_declaration.py: how PyYAML reads the declaration itself, the character written
# into catalogue-policy.yaml's ref in five ways (the renderer reads the file with PyYAML).
import yaml
for cp, named in (("0085", "N"), ("2028", "L"), ("2029", "P")):
    ch = chr(int(cp, 16))
    for label, text in (("plain, raw", f"ref: refs/heads/main{ch}\nnext: x\n"),
                        ("double-quoted, raw", f'ref: "refs/heads/main{ch}"\nnext: x\n'),
                        ("single-quoted, raw", f"ref: 'refs/heads/main{ch}'\nnext: x\n"),
                        ("double-quoted, \\u escape", f'ref: "refs/heads/main\\u{cp}"\nnext: x\n'),
                        (f"double-quoted, \\{named} escape", f'ref: "refs/heads/main\\{named}"\nnext: x\n')):
        try:
            v = repr(yaml.safe_load(text)["ref"])
        except yaml.YAMLError as e:
            v = "LOAD ERROR " + str(e).splitlines()[0]
        print(f"{cp} {label:28} -> {v}")
