#!/usr/bin/env bash
# lint-catalogue-name.sh [root]
#
# The validate-side check for Req 7.18 (task 29.2), built one case at a time.
# As built so far it holds five kinds of place to the two names
# <root>/catalogue-policy.yaml declares; root defaults to the repository this
# script sits in. Held to the source repository,
# verification.provenance.expectations.source_repository: in the policy file,
# every signer identity, which is every verification.roles.<role>.identity,
# and one provenance expectation,
# verification.provenance.expectations.builder_identity; in every
# <root>/image/*/image.yaml, a definition outside the active set too, the home
# address, os-release.home-url, and the bug-report address,
# os-release.bug-report-url. Such a place agrees when its value is the source
# repository itself or starts with the source repository and one slash, so
# under https://github.com/acme/catalogue a value under
# https://github.com/acme/catalogue-fork does not agree: the repository's text
# with no slash behind it is another repository. Held to the registry
# namespace, verification.registry: the unsigned control digest,
# verification.control, which is inside when it starts with the namespace and
# one slash; the namespace alone is no digest under it. A place whose key is
# not written is not judged, and no other key is a place yet: a definition's
# source annotation is not read, so this script is not yet the whole check for
# validate.yml to run.
#
# The files are read with python3 + PyYAML, not yq: the runner and the
# devcontainer ship different yq dialects (check-visibility.sh precedent).
# yaml.compose gives the node of each value the line it starts on, which
# yaml.safe_load does not keep.
#
# Exit 0 with one line on standard output, naming how many definitions and how
# many places of each kind were read and the two declared names, when every
# place read agrees. Exit 1 with one annotation per disagreeing place on
# standard output, the policy file's first and then the definitions' in the
# order of their names, naming the file (catalogue-policy.yaml, or
# image/<name>/image.yaml with <name> the definition's directory), the line of
# the value, the kind of place, the definition's name where the place is a
# definition's, the key dotted, the value, the declared name that place is
# held to (that one alone) and the criterion; a place that agrees is not
# named, and no all-green line stands beside a fault. Exit 2 and its refusals
# are not built yet: with no catalogue-policy.yaml under the root, a policy
# file or a definition that does not parse as one YAML document, a policy file
# that declares no source repository or no registry namespace as text, or a
# place written as a list or a map, python3 stops with its own error on
# standard error and a status that is not 0, and prints no verdict line.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

exec python3 - "$ROOT" <<'PY'
import glob, os, sys
import yaml

root = sys.argv[1]
POLICY = "catalogue-policy.yaml"
SOURCE_KEY = "verification.provenance.expectations.source_repository"
NAMESPACE_KEY = "verification.registry"
BUILDER_KEY = "verification.provenance.expectations.builder_identity"
CONTROL_KEY = "verification.control"
HOME_KEY = "os-release.home-url"
BUGS_KEY = "os-release.bug-report-url"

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

def compose(rel):
    with open(os.path.join(root, rel), encoding="utf-8") as f:
        return yaml.compose(f, Loader=yaml.SafeLoader)

doc = compose(POLICY)

def declared(key, what):
    # A declared name, as text. Without it there is no name to hold a place
    # to, and a verdict against an empty name or against a number read as
    # text would be a guess. The refusal of the contract (exit 2) is not built
    # yet, so the run stops here with no verdict line.
    node = at(doc, key)
    if not (isinstance(node, yaml.ScalarNode) and node.tag == "tag:yaml.org,2002:str" and node.value):
        sys.exit("lint-catalogue-name: %s declares no %s as text (%s), so no place is judged and no verdict is given" % (POLICY, what, key))
    return node.value

source = declared(SOURCE_KEY, "source repository")
namespace = declared(NAMESPACE_KEY, "registry namespace")

# The two rules, each with the words of its fault. A fault names the one
# declared name its place is held to, never the other.
def on_source(value):
    return value == source or value.startswith(source + "/")

def in_namespace(value):
    return value.startswith(namespace + "/")

OFF_SOURCE = "names a repository other than the declared source repository '%s' (%s %s, Req 7.18)" % (source, POLICY, SOURCE_KEY)
OFF_NAMESPACE = "lies outside the declared registry namespace '%s' (%s %s, Req 7.18)" % (namespace, POLICY, NAMESPACE_KEY)

# The places, each with the file it stands in, its kind, the words that name
# it (in the policy file its dotted key, in a definition the definition's name
# and its dotted key), the node of its value, the rule it is held to and the
# words of its fault. A key that is not written gives no node and is no place.
places = []
roles = at(doc, "verification.roles")
for role, body in roles.value if isinstance(roles, yaml.MappingNode) else []:
    places.append((POLICY, "signer identity", "verification.roles.%s.identity" % role.value, child(body, "identity"), on_source, OFF_SOURCE))
places.append((POLICY, "provenance expectation", BUILDER_KEY, at(doc, BUILDER_KEY), on_source, OFF_SOURCE))
places.append((POLICY, "unsigned control digest", CONTROL_KEY, at(doc, CONTROL_KEY), in_namespace, OFF_NAMESPACE))

# Every definition under image/, whatever the active set lists: its file names
# the places all the same. A definition's name is its directory's, and the
# definitions are read in the order of their names, each file once, so the
# output is the same on every run.
definitions = sorted(os.path.basename(os.path.dirname(p)) for p in glob.glob(os.path.join(glob.escape(root), "image", "*", "image.yaml")))
for name in definitions:
    rel = "image/%s/image.yaml" % name
    definition = compose(rel)
    for kind, key in (("home address", HOME_KEY), ("bug-report address", BUGS_KEY)):
        places.append((rel, kind, "%s: %s" % (name, key), at(definition, key), on_source, OFF_SOURCE))

read = {"signer identity": 0, "provenance expectation": 0, "unsigned control digest": 0, "home address": 0, "bug-report address": 0}
faults = []
for rel, kind, named, node, agrees, fault in places:
    if node is None:
        continue
    read[kind] += 1
    # The text as written. A list or a map has none: the rule stops the run
    # on it, before any line is printed.
    value = node.value
    if not agrees(value):
        faults.append("::error file=%s,line=%d::lint-catalogue-name: %s %s '%s' %s" % (rel, node.start_mark.line + 1, kind, named, value, fault))

if faults:
    print("\n".join(faults))
    sys.exit(1)
print("lint-catalogue-name: places read in %s: %d (signer identities under verification.roles: %d, the provenance expectation builder_identity: %d, the unsigned control digest: %d), definitions read under image/: %d (home addresses %s: %d, bug-report addresses %s: %d), no place on a repository other than the declared source repository '%s' (%s), none outside the declared registry namespace '%s' (%s, Req 7.18)" % (POLICY, read["signer identity"] + read["provenance expectation"] + read["unsigned control digest"], read["signer identity"], read["provenance expectation"], read["unsigned control digest"], len(definitions), HOME_KEY, read["home address"], BUGS_KEY, read["bug-report address"], source, SOURCE_KEY, namespace, NAMESPACE_KEY))
PY
