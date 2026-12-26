#!/usr/bin/env bash
# rename-catalogue.sh <owner>/<repository> <registry namespace> [root]
#
# The command a copy of this repository runs once to take its own name
# (Req 7.19; task 29.3). The two arguments are the copy's new names: its
# repository, such as globex/images, and its registry namespace, such as
# ghcr.io/globex/hardened. Root defaults to the repository this script sits
# in, so a call without a root rewrites that repository.
#
# The two former names are read from <root>/catalogue-policy.yaml, with
# python3 + PyYAML as lint-catalogue-name.sh reads it: the namespace from
# verification.registry, and the repository from
# verification.provenance.expectations.source_repository, an address such as
# https://github.com/acme/catalogue, of which the text behind
# https://github.com/ is the repository, acme/catalogue. In every file git
# tracks under the root (git -C <root> ls-files) each former name is replaced
# with the new one wherever it stands, in the policy file's two declaring
# lines too:
#   the repository where its text stands: in an address, in a Go module path
#     such as github.com/acme/catalogue/test, and bare;
#   the namespace where it stands with its host plain, as the policy file
#     declares it, and where backslashes stand before the dots of its host,
#     as a regular expression writes it: ghcr\.io/acme/dhc in a shell script,
#     ghcr\\.io/acme/dhc in a JSON5 string.
# Of the namespace only the path behind its host is written. The host keeps
# every byte it stood with, its backslashes too: the new namespace is taken to
# stand on the former one's host, and that is not checked yet. Both names are
# replaced in one pass over a file's bytes, so what one replacement wrote is
# never read as the other name. The files are read and written as bytes, not
# as text, and a file is written only when its bytes change. A file git does
# not track is never opened.
#
# Exit 0 with a last line on standard output that starts with
# 'rename-catalogue: wrote <N> file(s)', <N> the number of files written, and
# holds the two former and the two new names, each in single quotes, the
# repository as <owner>/<repository>, and the criterion. No argument, no
# declared name and no file is checked yet: a call that cannot be carried out
# ends in bash's, git's or python3's own error and a status that is not 0, and
# a file written before the error stays written.
set -euo pipefail

ROOT="${3:-$(cd "$(dirname "$0")/.." && pwd)}"

exec python3 - "$1" "$2" "$ROOT" <<'PY'
import os, re, subprocess, sys
import yaml

new_repository, new_namespace, root = sys.argv[1:4]

with open(os.path.join(root, "catalogue-policy.yaml"), "rb") as f:
    verification = yaml.safe_load(f)["verification"]
namespace = verification["registry"]
# The repository is declared as an address. Its name is the address without
# the host, the text that stands in a Go module path and bare too.
repository = verification["provenance"]["expectations"]["source_repository"].removeprefix("https://github.com/")

# A namespace is a host and, behind the host's slash, a path. The path alone
# is written: the new namespace is taken to stand on the former one's host.
host, former_path = namespace.encode().split(b"/", 1)
new_path = new_namespace.encode().split(b"/", 1)[1]

# One pattern, an alternative per former name, replaces both in one pass over
# a file's bytes: what one replacement wrote is never read as the other name.
# The repository is found as its text. The namespace is found with any number
# of backslashes before a dot of its host, none too: a regular expression
# writes the dot escaped, and how many backslashes that takes is its file's
# matter.
former = re.compile(b"%s|(?P<host>%s)/%s" % (
    re.escape(repository.encode()),
    rb"\\*\.".join(re.escape(part) for part in host.split(b".")),
    re.escape(former_path),
))

def new(found):
    # No host was found with the repository. The namespace's host is written
    # back as it stood, every backslash kept, with the new path behind it.
    stood = found.group("host")
    return new_repository.encode() if stood is None else stood + b"/" + new_path

# git names the files, so a file it does not track is never opened. The names
# and the files' contents stay bytes: neither has to be UTF-8 text.
wrote = 0
for name in subprocess.check_output(["git", "-C", root, "ls-files", "-z"]).split(b"\0"):
    if not name:
        continue
    path = os.path.join(os.fsencode(root), name)
    with open(path, "rb") as f:
        held = f.read()
    renamed = former.sub(new, held)
    if renamed != held:
        with open(path, "wb") as f:
            f.write(renamed)
        wrote += 1

print("rename-catalogue: wrote %d file(s), the repository '%s' is now '%s' and the registry namespace '%s' is now '%s' in every file git tracks (Req 7.19)" % (wrote, repository, new_repository, namespace, new_namespace))
PY
