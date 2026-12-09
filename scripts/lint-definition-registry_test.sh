#!/usr/bin/env bash
# Tests for scripts/lint-definition-registry.sh, the check that holds every
# definition's image to the declared registry namespace (Req 7.15; task 21.4).
# Contract: lint-definition-registry.sh [root] reads the declared registry
# namespace, verification.registry in <root>/catalogue-policy.yaml, and the
# image: line of every <root>/image/*/image.yaml.
# A definition's repository is inside the namespace when it is the namespace,
# one slash and a name: one or more path segments, each not empty. So under
# ghcr.io/acme/dhc the repository ghcr.io/acme/dhc-other/app is outside (the
# namespace's text, and no slash behind it), and so are ghcr.io/acme/dhc/ (the
# slash, and no name) and ghcr.io/acme/dhc//beta (an empty segment); the
# nested ghcr.io/acme/dhc/team/beta is inside.
# Each definition is judged on its own: two that publish one repository, an
# image and its variant, are both inside.
#   Exit 0: every definition is inside. One line that starts with
#     'lint-definition-registry: '. No ::error line.
#   Exit 1: one line per definition outside, on standard output, of the shape
#     ::error file=image/<name>/image.yaml::lint-definition-registry: <name>: image '<image>' is outside the declared registry namespace '<namespace>' (catalogue-policy.yaml verification.registry, Req 7.15)
#     <name> is the definition's directory under image/, which is not always
#     the last segment of its image. A definition inside is not named.
#
# Every case builds its sandbox from nothing: a root that holds a fork's
# policy file, declaring ghcr.io/acme/dhc, and three definitions under image/,
# each cut down to what the script reads. The namespace is not this
# repository's, so a script that carries a namespace of its own fails here.
# A fault is one definition written again with another image, and the script
# runs with the sandbox's root as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-definition-registry.sh"
NAMESPACE=ghcr.io/acme/dhc
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}
# one_line: true when ONE line of the output starts with the given start and
# holds every needle. A definition on one line and its criterion on another is
# no annotation that names the definition, so needles spread over the output
# do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}

# definition: one definition of the sandbox, written new: its image: line and one key more, as a real definition holds other keys.
# A fault is a second call for the same directory with another image, so no fault is an edit by a pattern that could stop matching
definition() { # the directory under image/, the image it publishes
  mkdir -p "$SB/root/image/$1"
  printf '# a definition of the sandbox, cut down to what the lint reads\nname: %s\nimage: %s\n' "$1" "$2" > "$SB/root/image/$1/image.yaml"
}
# fresh: a sandbox whose root is a fork's repository as far as the script reads it: the policy file declaring the fork's namespace, and three
# definitions inside it. beta-compat is beta's variant and publishes beta's repository, as valkey-compat publishes valkey's in this repository
fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/root"
  cat > "$SB/root/catalogue-policy.yaml" <<EOF
release:
  public: true
verification:
  registry: $NAMESPACE
EOF
  definition alpha "$NAMESPACE/alpha"
  definition beta "$NAMESPACE/beta"
  definition beta-compat "$NAMESPACE/beta"
}
# run: the script on the sandbox's root. out is its standard output alone, where the contract puts every line asserted here. seen is that with
# standard error behind it, each of its lines marked, and is what a failure shows: a script that is not there says so on standard error alone
run() {
  out=$("$LINT" "$SB/root" 2>"$SB/stderr"); rc=$?
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# outside: the shape of one definition outside the namespace, the fault being that one definition of a fresh sandbox written again with the
# image given: exit 1 and exactly one ::error line on standard output, the annotation of that definition from its start through the colon
# behind its name, holding the image and the namespace, each in the quotes the message puts it in, the key's dotted path and Req 7.15.
# The quotes are part of the needles: an image that begins with the namespace's text holds that text, and would stand for it without them.
# One line and no more: the two other definitions are inside and are not named
outside() { # name, the definition's directory, the image written into it
  local name="$1" start="::error file=image/$2/image.yaml::lint-definition-registry: $2: " image="$3" errors
  fresh; definition "$2" "$image"
  run
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "$start" "'$image'" "'$NAMESPACE'" "verification.registry" "Req 7.15"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$image' and '$NAMESPACE', each in single quotes, 'verification.registry' and 'Req 7.15'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one definition outside, and the two inside are not named" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}

# 1: a definition outside the declared namespace fails by name, and a root whose definitions are all inside passes (Req 7.15).
# inside is the namespace, one slash and a name: the two near misses hold one part of that each and fail as any other outside does.
# the three as fresh writes them, two of them one repository: the variant case is no fault, and a lint that takes it for one fails here
fresh
run
name="three definitions inside the namespace pass, two of them publishing one repository: the all-green line, no ::error line"
green=$(grep -c '^lint-definition-registry: ' <<<"$out")
if grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every definition is inside" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-definition-registry: ', wanted 1" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi
# another place on the same host. The definition is the variant, whose directory is not the last segment of its image: the annotation names
# the directory, twice, and a script that takes the name from the image says beta, the definition that is inside
outside "a definition outside the namespace fails by name: one annotation with its file, its image, the namespace and Req 7.15, none for the two inside" beta-compat ghcr.io/acme/elsewhere/beta
# the namespace's text and no slash behind it: a script that asks only whether the image begins with the namespace takes this for inside
outside "a repository that begins with the namespace's text, but not at a slash, fails by name: ghcr.io/acme/dhc-other/beta is outside ghcr.io/acme/dhc" beta ghcr.io/acme/dhc-other/beta
# the namespace and the slash, and no name behind it: the check written into build.yml's step meta until this task asked for the slash alone
# and passed this one (measured in the track's spec)
outside "an image that is the namespace and a slash alone, with no name, fails by name: ghcr.io/acme/dhc/ is outside ghcr.io/acme/dhc" alpha ghcr.io/acme/dhc/

# 2: a name with an empty segment fails by name, and a nested name passes (Req 7.15).
# what follows the namespace's slash is one or more path segments, each not empty: the form the schema gives the namespace's own path
# a slash where the name should be: there is text behind the namespace's slash, so a script that asks only for text there passes it, but that text holds no segment
outside "an image that is the namespace and two slashes, with no name, fails by name: ghcr.io/acme/dhc// is outside ghcr.io/acme/dhc" alpha ghcr.io/acme/dhc//
# an empty segment before the name: the name is there, the segment between the namespace's slash and the name's is not
outside "an image with an empty segment between the namespace and its name fails by name: ghcr.io/acme/dhc//beta is outside ghcr.io/acme/dhc" beta-compat ghcr.io/acme/dhc//beta
# a closing slash behind the name: an empty last segment, the fault the schema refuses in the namespace's own path
outside "an image with a closing slash behind its name fails by name: ghcr.io/acme/dhc/beta/ is outside ghcr.io/acme/dhc" beta ghcr.io/acme/dhc/beta/
# the guard, inside today: a nested name, two segments and neither empty; a script that closes the holes above by refusing a second slash fails here
fresh; definition beta "$NAMESPACE/team/beta"
run
name="a nested name, two segments behind the namespace and neither empty, passes: ghcr.io/acme/dhc/team/beta is inside ghcr.io/acme/dhc, the all-green line, no ::error line"
green=$(grep -c '^lint-definition-registry: ' <<<"$out")
if grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every definition is inside" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-definition-registry: ', wanted 1" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-definition-registry tests passed"
