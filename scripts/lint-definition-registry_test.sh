#!/usr/bin/env bash
# Tests for scripts/lint-definition-registry.sh, the check that holds every
# definition's image to the declared registry namespace (Req 7.15; task 21.4).
# Contract: lint-definition-registry.sh [root] [name] reads the declared
# registry namespace, verification.registry in <root>/catalogue-policy.yaml,
# and the image: line of every <root>/image/*/image.yaml; with a name behind
# the root, of <root>/image/<name>/image.yaml alone. That is the call of a
# build job, which holds the one definition it builds: a fault in another
# definition is not that call's to report.
# A definition's repository is inside the namespace when it is the namespace,
# one slash and a name: one or more path segments, each not empty. So under
# ghcr.io/acme/dhc the repository ghcr.io/acme/dhc-other/app is outside (the
# namespace's text, and no slash behind it), and so are ghcr.io/acme/dhc/ (the
# slash, and no name) and ghcr.io/acme/dhc//beta (an empty segment); the
# nested ghcr.io/acme/dhc/team/beta is inside.
# Each definition is judged on its own: two that publish one repository, an
# image and its variant, are both inside.
#   Exit 0: every definition read is inside. One line that starts with
#     'lint-definition-registry: '. No ::error line.
#   Exit 1: one line per definition outside, on standard output, of the shape
#     ::error file=image/<name>/image.yaml::lint-definition-registry: <name>: image '<image>' is outside the declared registry namespace '<namespace>' (catalogue-policy.yaml verification.registry, Req 7.15)
#     <name> is the definition's directory under image/, which is not always
#     the last segment of its image. A definition inside is not named, and
#     with a name given, no other definition is.
#     A definition whose file holds no image: line has no image to judge and
#     is named all the same: one line of the same start, through the colon
#     behind its name, that says it has no image: line and cites Req 7.15.
#   Exit 2: nothing was judged. One line on standard error that starts with
#     '::error::lint-definition-registry: ', names the cause and cites
#     Req 7.15, and no line on standard output of the two shapes above: a
#     root the script cannot read is no verdict on its definitions. The
#     causes: verification.registry missing, empty or written with no value
#     (the line names the key and says that the script keeps no default of
#     its own), verification.registry a list, a map, a number (5 or 1.5) or
#     false (the line names the key and says it is no text), no
#     catalogue-policy.yaml under the root, one that does not parse as YAML
#     (the line names the file), one that parses but is no map, or whose
#     verification section is no map (the line names the file or the section
#     and says it is no map), no definition under image/, a name given whose
#     file image/<name>/image.yaml is not there (the line names that file).
#
# Every case builds its sandbox from nothing: a root that holds a fork's
# policy file, declaring ghcr.io/acme/dhc, and three definitions under image/,
# each cut down to what the script reads. The namespace is not this
# repository's, so a script that carries a namespace of its own fails here.
# A fault is one definition written again with another image or with none,
# the policy file written again, or a part of the root taken away, and the
# script runs with the sandbox's root as its root, and a definition's name
# behind it where the case asks for one definition.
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
# A fault is a second call for the same directory with another image, or with none for a file without its image: line, so no fault is an
# edit by a pattern that could stop matching
definition() { # the directory under image/, the image it publishes (none: the file holds no image: line)
  mkdir -p "$SB/root/image/$1"
  { printf '# a definition of the sandbox, cut down to what the lint reads\nname: %s\n' "$1"
    [ $# -lt 2 ] || printf 'image: %s\n' "$2"; } > "$SB/root/image/$1/image.yaml"
}
# policy: the sandbox's policy file, written new: its verification section holds the one line given. A fault in the key is a second call,
# as a fault in a definition is
policy() { # the one line of the verification section
  printf 'release:\n  public: true\nverification:\n  %s\n' "$1" > "$SB/root/catalogue-policy.yaml"
}
# fresh: a sandbox whose root is a fork's repository as far as the script reads it: the policy file declaring the fork's namespace, and three
# definitions inside it. beta-compat is beta's variant and publishes beta's repository, as valkey-compat publishes valkey's in this repository
fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/root"
  policy "registry: $NAMESPACE"
  definition alpha "$NAMESPACE/alpha"
  definition beta "$NAMESPACE/beta"
  definition beta-compat "$NAMESPACE/beta"
}
# run: the script on the sandbox's root, with the definition's name given behind it, if any. out is its standard output alone, where the
# contract puts every line asserted here. seen is that with standard error behind it, each of its lines marked, and is what a failure shows:
# a script that is not there says so on standard error alone
run() { # the definition's name, if the call asks for one definition
  out=$("$LINT" "$SB/root" "$@" 2>"$SB/stderr"); rc=$?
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
# cannot_judge: the shape of a root the script cannot judge, the fault made on a fresh sandbox before the call: exit 2, one line of
# standard error that starts with the refusal's start and holds every needle, and on standard output no line of either verdict's shape,
# the all-green line or an annotation naming a definition. Exit 2 alone is not enough: a script that falls over on the root it cannot
# read may exit 2 too, with a message that names no cause
cannot_judge() { # name, needles of the refusal's line...
  run
  refused "$@"
}
# refused: those checks on the run just made, for a case whose call gives the script more than its root
refused() { # name, needles of the refusal's line...
  local name="$1" start="::error::lint-definition-registry: " verdicts needles; shift
  needles=$(printf "'%s', " "$@")
  verdicts=$(grep -cE '^(::error file=image/|lint-definition-registry: )' <<<"$out")
  if ! one_line "$(<"$SB/stderr")" "$start" "$@"; then
    fail "$name" "exit=$rc; no line of standard error starts with '$start' and holds each of ${needles%, }" "$seen"
  elif [ "$verdicts" -ne 0 ]; then fail "$name" "exit=$rc; $verdicts lines of standard output read as a verdict, where nothing could be judged" "$seen"
  else expect "$name" 2 "$rc" "$seen"; fi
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
# what follows the namespace's slash is one or more path segments, each not empty, as the schema asks of the namespace's own path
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

# 3: a definition without its image: line fails by name (Req 7.15).
# its file is there and names no repository: there is no image to judge, and a script that judges the empty text as one calls it outside
# with '' and says nothing of the line that is missing. One line and no more: the two other definitions are inside and are not named
fresh; definition alpha
run
name="a definition without its image: line fails by name: one annotation with its file that says it has no image: line and cites Req 7.15, none for the two others"
start="::error file=image/alpha/image.yaml::lint-definition-registry: alpha: "
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "$start" "no image: line" "Req 7.15"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'no image: line' and 'Req 7.15'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one definition without its line, and the two others are not named" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 4: a root the script cannot judge gives exit 2 with its own refusal, and no verdict (Req 7.15).
# a lint that finds nothing to read says so and does not pass, nor does it name definitions it could not hold to anything
# the key not there: the section holds another key and not this one. A script that reads the missing key as empty text holds every
# definition to '' and names all three as outside
fresh; policy "rekor: https://rekor.sigstore.dev"
cannot_judge "no verification.registry in the policy file: exit 2, a refusal on standard error that names the key and says the script keeps no default of its own, no verdict" "verification.registry" "no default" "Req 7.15"
# the key there and empty: the same refusal, as for the addresses of task 21.3
fresh; policy 'registry: ""'
cannot_judge "an empty verification.registry: exit 2, a refusal on standard error that names the key and says the script keeps no default of its own, no verdict" "verification.registry" "no default" "Req 7.15"
# no policy file under the root: no namespace to read at all
fresh; rm "$SB/root/catalogue-policy.yaml"
cannot_judge "no catalogue-policy.yaml under the root: exit 2, a refusal on standard error that names the file, no verdict" "catalogue-policy.yaml" "Req 7.15"
# image/ there and empty: a script that only asks whether the folder is there takes this root for one it can judge
fresh; rm -r "$SB/root/image"; mkdir "$SB/root/image"
cannot_judge "no definition under image/: exit 2, a refusal on standard error that says no definition was found, no verdict" "no definition" "Req 7.15"

# 5: a key with no value and a policy file that does not parse are roots the script cannot judge too: exit 2, not the exit 1 of definitions named (Req 7.15).
# the build calls this script on main, where the schema lint does not run before it, so the script refuses these roots itself
# the key there with no value: YAML reads it as null, and a script that prints what it read holds every definition to 'None' and names all three as outside
fresh; policy "registry:"
cannot_judge "verification.registry written with no value: exit 2, the refusal of a missing or empty key, that names the key and says the script keeps no default of its own, no verdict" "verification.registry" "no default" "Req 7.15"
# a policy file that is not YAML, a bracket never closed: a script that reads it unguarded ends in the parser's trace and exit 1; the parser's own words are not pinned
fresh; printf 'verification: [\n' > "$SB/root/catalogue-policy.yaml"
cannot_judge "a catalogue-policy.yaml that does not parse as YAML: exit 2, a refusal on standard error that names the file and says it does not parse, no verdict" "catalogue-policy.yaml" "does not parse" "Req 7.15"

# 6: a policy file or a verification section that parses but is no map is a root the script cannot judge too: exit 2, not a Python trace with exit 1 (Req 7.15).
# the key is read through two maps, the file and its section: either one written as a list or as plain text holds no key to read
# the whole file a list, its one item the policy with the namespace in its place: a script that asks the list for a key ends in AttributeError and exit 1
fresh; printf -- '- verification:\n    registry: %s\n' "$NAMESPACE" > "$SB/root/catalogue-policy.yaml"
cannot_judge "a catalogue-policy.yaml that parses as YAML but is no map, a list: exit 2, a refusal on standard error that names the file and says it is no map, no verdict" "catalogue-policy.yaml" "no map" "Req 7.15"
# the verification section plain text, the key's name with no colon behind it: the same trace one level down, and a script that refuses only a list misses it
fresh; policy "registry"
cannot_judge "a verification section that is no map, plain text: exit 2, a refusal on standard error that says verification is no map, no verdict" "verification is no map" "Req 7.15"

# 7: a verification.registry that is no text is a root the script cannot judge too: exit 2, not the exit 1 of definitions named (Req 7.15).
# the namespace is one text; a list, a map, a number or false in its place is read as itself, and a script that prints what it read holds every definition to that print
# the namespace as a list of one item: a script that prints the list names all three as outside, and one that takes the item for the namespace passes the root
fresh; policy "registry: [$NAMESPACE]"
cannot_judge "a verification.registry that is a list: exit 2, a refusal on standard error that names the key and says it is no text, no verdict" "verification.registry is no text" "Req 7.15"
# the namespace as a map of its host and its path: printed in braces the same way, and a script that refuses only a list misses it
fresh; policy "registry: {host: ghcr.io, path: acme/dhc}"
cannot_judge "a verification.registry that is a map: exit 2, a refusal on standard error that names the key and says it is no text, no verdict" "verification.registry is no text" "Req 7.15"
# a number, which YAML reads as no text: printed as 5, no bracket in it, and a script that refuses only a list or a map misses it
fresh; policy "registry: 5"
cannot_judge "a verification.registry that is a number: exit 2, a refusal on standard error that names the key and says it is no text, no verdict" "verification.registry is no text" "Req 7.15"
# a decimal number, which YAML reads as a float and not as an int: a script that asks for a list, a map or an int, and not for text, misses it
fresh; policy "registry: 1.5"
cannot_judge "a verification.registry that is a decimal number: exit 2, a refusal on standard error that names the key and says it is no text, no verdict" "verification.registry is no text" "Req 7.15"
# false, which YAML reads as a boolean: a script that makes an empty value the empty text before it asks for text takes it for a missing key and names the wrong cause
fresh; policy "registry: false"
cannot_judge "a verification.registry that is false: exit 2, a refusal on standard error that names the key and says it is no text, not that it is missing or empty, no verdict" "verification.registry is no text" "Req 7.15"

# 8: with a definition's name behind the root, the script judges that one definition alone, as a build job asks for the one it builds (Req 7.15).
# a fault in another definition is not that call's to report, and a name with no file under image/ is no definition to judge
# beta outside, the call for alpha, which is inside: a script that judges every definition names beta and fails the build of alpha
fresh; definition beta ghcr.io/acme/elsewhere/beta
run alpha
name="a definition asked for by name and inside passes, with another definition outside: the all-green line, no ::error line, beta not named"
green=$(grep -c '^lint-definition-registry: ' <<<"$out")
if grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where the one definition asked for is inside" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-definition-registry: ', wanted 1" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi
# beta-compat and beta both outside, the call for beta-compat: its annotation alone, and a script that judges every definition names beta too
fresh; definition beta ghcr.io/acme/elsewhere/beta; definition beta-compat ghcr.io/acme/elsewhere/beta
run beta-compat
name="a definition asked for by name and outside fails by name alone, with another definition outside too: one annotation with its file, its image, the namespace and Req 7.15, beta not named"
start="::error file=image/beta-compat/image.yaml::lint-definition-registry: beta-compat: "
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "$start" "'ghcr.io/acme/elsewhere/beta'" "'$NAMESPACE'" "verification.registry" "Req 7.15"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'ghcr.io/acme/elsewhere/beta' and '$NAMESPACE', each in single quotes, 'verification.registry' and 'Req 7.15'" "$seen"
elif grep -qF -- "image/beta/image.yaml" <<<"$seen"; then fail "$name" "exit=$rc; beta, the definition not asked for, is named" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: the one definition asked for" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi
# gamma has no file under image/: a script that drops the name judges the three that are there and passes, a verdict on a definition it never read
fresh
run gamma
refused "a name with no definition file under image/: exit 2, a refusal on standard error that names image/gamma/image.yaml, no verdict" "image/gamma/image.yaml" "Req 7.15"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-definition-registry tests passed"
