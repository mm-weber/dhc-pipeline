#!/usr/bin/env bash
# lint-catalogue-name.sh [root]
#
# The validate-side check for Req 7.18 (task 29.2), built one case at a time.
# As built so far it holds one kind of place to one declared name: every
# signer identity of <root>/catalogue-policy.yaml, which is every
# verification.roles.<role>.identity, is held to the source repository the
# same file declares as verification.provenance.expectations.source_repository.
# Root defaults to the repository this script sits in. An identity agrees when
# it is the source repository itself or starts with the source repository and
# one slash, so under https://github.com/acme/catalogue an identity under
# https://github.com/acme/catalogue-fork does not agree: the repository's text
# with no slash behind it is another repository. A role with no identity key
# is not judged, and no other key is a place yet: the builder identity, the
# control digest and the definitions under image/ are not read, so this script
# is not yet the whole check for validate.yml to run.
#
# The file is read with python3 + PyYAML, not yq: the runner and the
# devcontainer ship different yq dialects (check-visibility.sh precedent).
# yaml.compose gives the node of each value the line it starts on, which
# yaml.safe_load does not keep.
#
# Exit 0 with one line on standard output, naming how many signer identities
# were read and the declared source repository, when every identity read
# agrees. Exit 1 with one annotation per disagreeing identity on standard
# output, naming catalogue-policy.yaml, the line of the value, the key dotted,
# the value, the declared source repository and the criterion; an identity
# that agrees is not named, and no all-green line stands beside a fault.
# Exit 2 and its refusals are not built yet: with no catalogue-policy.yaml
# under the root, one that does not parse as one YAML document, one that
# declares no source repository as text, or an identity written as a list or a
# map, python3 stops with its own error on standard error and a status that is
# not 0, and prints no verdict line.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

exec python3 - "$ROOT" <<'PY'
import os, sys
import yaml

root = sys.argv[1]
POLICY = "catalogue-policy.yaml"
SOURCE_KEY = "verification.provenance.expectations.source_repository"

def child(node, key):
    # The value node under a key of a map node; None when the node is no map
    # or holds no such key. A key written twice gives its last value, the one
    # yaml.safe_load keeps too.
    if not isinstance(node, yaml.MappingNode):
        return None
    return {k.value: v for k, v in node.value if isinstance(k, yaml.ScalarNode)}.get(key)

def at(node, dotted):
    for key in dotted.split("."):
        node = child(node, key)
    return node

with open(os.path.join(root, POLICY), encoding="utf-8") as f:
    doc = yaml.compose(f, Loader=yaml.SafeLoader)

# Without a declared source repository there is no name to hold an identity
# to, and a verdict against an empty name or against a number read as text
# would be a guess. The refusal of the contract (exit 2) is not built yet, so
# the run stops here with no verdict line.
declared = at(doc, SOURCE_KEY)
if not (isinstance(declared, yaml.ScalarNode) and declared.tag == "tag:yaml.org,2002:str" and declared.value):
    sys.exit("lint-catalogue-name: %s declares no source repository as text (%s), so no place is judged and no verdict is given" % (POLICY, SOURCE_KEY))
source = declared.value

read = 0
faults = []
roles = at(doc, "verification.roles")
for role, body in roles.value if isinstance(roles, yaml.MappingNode) else []:
    identity = child(body, "identity")
    if identity is None:
        continue
    read += 1
    # The text as written. A list or a map has none: the comparison below
    # stops the run on it, before any line is printed.
    value = identity.value
    if not (value == source or value.startswith(source + "/")):
        faults.append("::error file=%s,line=%d::lint-catalogue-name: signer identity verification.roles.%s.identity '%s' names a repository other than the declared source repository '%s' (%s %s, Req 7.18)" % (POLICY, identity.start_mark.line + 1, role.value, value, source, POLICY, SOURCE_KEY))

if faults:
    print("\n".join(faults))
    sys.exit(1)
print("lint-catalogue-name: signer identities read in %s (verification.roles.<role>.identity): %d, none on a repository other than the declared source repository '%s' (%s, Req 7.18)" % (POLICY, read, source, SOURCE_KEY))
PY
