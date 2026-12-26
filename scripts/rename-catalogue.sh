#!/usr/bin/env bash
# rename-catalogue.sh <owner>/<repository> <registry namespace> [root]
#
# The command a copy of this repository runs once to take its own name
# (Req 7.19; task 29.3). Today it writes one of the copy's two names, its
# registry namespace. The first argument, the copy's repository, is taken and
# not used yet. Root defaults to the repository this script sits in, so a call
# without a root rewrites that repository.
#
# The former namespace is read from <root>/catalogue-policy.yaml,
# verification.registry, with python3 + PyYAML as lint-catalogue-name.sh reads
# it. In every file git tracks under the root (git -C <root> ls-files) the
# former namespace, as the policy file declares it, is replaced with the new
# one, the policy file's own registry line too. The files are read and written
# as bytes, not as text, and a file is written only when its bytes change. A
# file git does not track is never opened.
#
# Exit 0 with a last line on standard output that starts with
# 'rename-catalogue: wrote <N> file(s)', <N> the number of files written, and
# holds the former and the new namespace, each in single quotes, and the
# criterion. No argument and no file is checked yet: a call that cannot be
# carried out ends in bash's, git's or python3's own error and a status that
# is not 0, and a file written before the error stays written.
set -euo pipefail

ROOT="${3:-$(cd "$(dirname "$0")/.." && pwd)}"

exec python3 - "$1" "$2" "$ROOT" <<'PY'
import os, subprocess, sys
import yaml

# sys.argv[1], the copy's repository, is not read yet.
new, root = sys.argv[2], sys.argv[3]

with open(os.path.join(root, "catalogue-policy.yaml"), "rb") as f:
    former = yaml.safe_load(f)["verification"]["registry"]

# git names the files, so a file it does not track is never opened. The names
# and the files' contents stay bytes: neither has to be UTF-8 text.
wrote = 0
for name in subprocess.check_output(["git", "-C", root, "ls-files", "-z"]).split(b"\0"):
    if not name:
        continue
    path = os.path.join(os.fsencode(root), name)
    with open(path, "rb") as f:
        held = f.read()
    renamed = held.replace(former.encode(), new.encode())
    if renamed != held:
        with open(path, "wb") as f:
            f.write(renamed)
        wrote += 1

print("rename-catalogue: wrote %d file(s), the registry namespace '%s' is now '%s' in every file git tracks under %s (Req 7.19)" % (wrote, former, new, root))
PY
