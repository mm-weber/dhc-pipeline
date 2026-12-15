#!/usr/bin/env bash
# go-function-report.sh <label>=<directory> [<label>=<directory> ...]
#
# Writes the govulncheck step's table for the pull request's job summary (Req 6.13; FR-4, FR-5):
# one markdown section per Go binary, in argument order, opened by a line that carries the label
# (the binary's path inside the image), then a table with one row per advisory that has at least
# one finding in that binary's scan. <directory> holds, for that one binary:
#   extract.json  what govulncheck -mode=extract writes: a header, then a body whose pkgSymbols
#                 [{pkg, name}] is every function the binary holds, inlined copies included
#   scan.json     what govulncheck -mode=binary -format json writes for extract.json: a stream of
#                 {config}, {SBOM}, {progress}, {osv} and {finding} values, maybe several streams
#   refused, unverified  only when the step wrote them
#
# The scan decides which advisories get a row: a finding at any level means the advisory's
# affected range holds the binary's module version. The answer is computed here, from the
# extract and the advisory's OSV entry (affected[].ecosystem_specific.imports), not from
# govulncheck's findings: those hide the unexported functions of a package where an exported
# one is found. Only the parts (affected[]) whose module has a finding count, and an import limited
# to another goos or goarch than the binary's does not count. A listed function of a go. package
# that the extract names only without its package is not measured: its presence cannot be read.
# Nor is a go. package listed whole that has no function with its package in an extract holding
# items without one.
# A row's answer is one of four:
#   listed functions present             some listed function is in the extract under its
#                                        package; the row names every one held, sorted
#   package present, no listed function  no listed function is held, a listed package is
#   no listed package present            none of the listed packages is held
#   not measured, with its reason        a part that counts, or the advisory, names no function;
#                                        the step refused the binary (Req 6.16: what was not
#                                        read proves nothing); the advisory's names are in
#                                        unverified
# Presence is not a call: a function held says the code is in the binary, not that it runs.
# Each row names its source, Go's database or triage/go-advisories for an id starting x_
# (Req 6.69). Go's entry and an x_ entry sharing an id or alias make one row: the x_ entry's while
# Go's names no function; Go's once it names some, its source cell naming the x_ file to delete.
# A reporter, not a gate: findings leave the exit status at 0. Input it cannot read is named in
# that binary's section and on stderr, the other binaries are still reported, and the exit is 1.
set -euo pipefail

# An empty report would read as a step that found nothing, so no argument is a usage error.
if [ "$#" -eq 0 ]; then
  echo "usage: go-function-report.sh <label>=<directory> [<label>=<directory> ...]" >&2
  exit 2
fi

# One jq run per binary. --slurpfile reads a stream of bare JSON values, which is what both files
# are, also when scan.json holds several streams one after the other.
JQ=$(cat <<'JQ'
# An import that gives goos or goarch counts only where the list holds the binary's; an empty or
# missing list holds every one, as govulncheck reads it.
def for_binary($b):
  def fits($list; $v): ($list // []) | length == 0 or any(.[]; . == $v);
  fits(.goos; $b.goos) and fits(.goarch; $b.goarch);
# Two rows are one advisory when they share an id or an alias.
def shares($r): any(.names[]; . as $n | $r.names | any(.[]; . == $n));
def is_x: .id | startswith("x_");
# The extract is a header, then the body. Without the body's functions every advisory would read
# as no listed package present, unmeasured, so a missing or partial body is an input error.
$ex[1] as $body
| if ($body | type) != "object" or ($body.pkgSymbols | type) != "array"
     or ($body.goos | type) != "string" or ($body.goarch | type) != "string"
  then error("extract.json: no body with pkgSymbols, goos and goarch after its header") else . end
| ([$scan[] | .osv? // empty | {key: .id, value: .}] | from_entries) as $osv
# unverified: lines <advisory id><TAB><reason>, the hand-written entries the step could not check.
| ($unverified | split("\n") | map(select(length > 0) | split("\t") | {key: .[0], value: (.[1:] | join("\t"))})
   | from_entries) as $unv
# One row per advisory with a finding. It names every module its findings name, each once with its
# version: one advisory can affect a dependency and the standard library at once. Only the parts
# (affected[]) whose module has a finding apply: another module's functions say nothing about the
# code of the module found, and a part that applies but lists no function leaves it unmeasured.
| [ $scan[] | .finding? // empty ]
| group_by(.osv)
| map(([ .[].trace[0].module // empty ] | unique) as $found
      | [ $osv[.[0].osv].affected[]? | select(.package.name as $m | any($found[]; . == $m)) ] as $parts
      | { id: .[0].osv, modules: ([ .[].trace[0] | (.module // "") + " " + (.version // "") ] | unique),
          imports: [ $parts[].ecosystem_specific.imports[]? | select(for_binary($body)) ],
          bare: ([ $parts[] | select(((.ecosystem_specific.imports // []) | length) == 0) | .package.name ]
                 | unique),
          names: ([.[0].osv] + ($osv[.[0].osv].aliases // [])) })
# The folder's entry exists only while Go's names no function (Req 6.69). Where both have a finding
# and are one advisory, one row: the folder's while Go's names none; once Go's names functions,
# Go's, saying which file of the folder can be deleted.
| . as $all
| [ .[] | select(is_x) ] as $x
| map(. as $r
      | if is_x then select(any($all[]; (is_x | not) and (.imports | length) > 0 and shares($r)) | not)
        else select((.imports | length) > 0 or (any($x[]; shares($r)) | not))
             | .delete = (if (.imports | length) > 0 then [ $x[] | select(shares($r)) | .id ] else [] end)
        end)
| . as $rows
# The extract can hold hundreds of thousands of functions, so it is walked once, keeping only
# the packages some advisory lists. An item without pkg is never an error.
| ([ $rows[].imports[].path ] | map({key: ., value: true}) | from_entries) as $listed
# govulncheck's extract reads "go." at the start of a symbol as a compiler prefix, so a function of
# a package whose path starts with go. can come without its package (Req 6.16). Such items are kept
# under "", which no package path is, when a go. import lists their name.
| ([ $rows[].imports[] | select(.path | startswith("go.")) | .symbols[]? ] | map({key: ., value: true})
   | from_entries) as $go_names
| (reduce ($body.pkgSymbols[] | select((.pkg // "") as $p
       | if $p == "" then (.name // "") as $n | $go_names | has($n) else $listed | has($p) end))
     as $s ({}; .[$s.pkg // ""][$s.name // ""] = true)) as $held
# An item without its package may then be any function of a go. package listed whole.
| (any($rows[].imports[]; (.path | startswith("go.")) and ((.symbols // []) | length) == 0)
   and any($body.pkgSymbols[]; (.pkg // "") == "")) as $nameless
| $rows[]
| $unv[.id] as $why
# Named under its full package path, which says the module a name belongs to. An
# import without symbols lists the whole package, as govulncheck reads it: every function held.
| ([ .imports[] | .path as $p
     | if ((.symbols // []) | length) == 0
       then (($held[$p] // {}) | keys) | select(length > 0) | "all of " + $p + ": " + join(", ")
       else .symbols[] | . as $n | select($held[$p][$n] == true) | $p + "." + $n end ] | unique) as $present
# A listed name of a go. package not held under it, but held without a package: whether it is held
# cannot be read, so it is not counted as absent.
| [ .imports[] | select(.path | startswith("go.")) | .path as $p | .symbols[]? | . as $n
    | select($held[$p][$n] != true and $held[""][$n] == true) | {p: $p, n: $n} ] as $unread
| [ .imports[] | select($nameless and (.path | startswith("go.")) and ((.symbols // []) | length) == 0)
    | .path | select(($held[.] // {}) | length == 0) ] as $unread_pkgs
# A name the step could not find in the module's source makes the whole list untrusted (Req 6.69),
# so the row is not measured and names no function, whatever the extract holds.
| (if $why != null then "not measured: " + $why
   elif (.bare | length) > 0 then "not measured: the part for " + (.bare | join(", ")) + " names no function"
   elif ($present | length) > 0 then "listed functions present"
   elif ($unread | length) > 0 then "not measured: the extract names " + ($unread | map(.n) | join(", "))
     + " without its package, so whether " + ($unread | map(.p + "." + .n) | join(", "))
     + " is held cannot be read"
   elif ($unread_pkgs | length) > 0 then "not measured: the extract names functions without their package, so"
     + " whether " + ($unread_pkgs | join(", ")) + " is held cannot be read"
   elif any(.imports[].path; . as $p | $held | has($p)) then "package present, no listed function"
   elif (.imports | length) > 0 then "no listed package present"
   else "not measured: the advisory names no function" end) as $answer
| [ $answer, .id, (($osv[.id].aliases // []) | join(", ")),
    (if is_x then "triage/go-advisories"
     else "Go's database" + ((.delete // []) | map("; delete triage/go-advisories/" + . + ".json") | join("")) end),
    (.modules | join(", ")), (if $why != null then "" else $present | join(", ") end) ]
| "| " + join(" | ") + " |"
JQ
)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rc=0

# Input errors go to both streams: stdout is the job summary, where the message stands where the
# table would have been, and stderr carries the ::error:: annotation on the step. One broken input
# never stops the walk: the other binaries were measured, and their rows are why the step ran.
report_error() { # label, message
  rc=1
  printf '> **input error**: %s\n\n' "$2"
  printf '::error::go-function-report: %s: %s\n' "$1" "$2" >&2
}

# input_fault: why a file the step wrote cannot be read, nothing when it can. Both files open with a
# header or config value, so an empty one means its command never ran; a stream cut short parses in
# part, and taking that part would drop every finding after the cut.
input_fault() { # file
  if [ ! -e "$1" ]; then echo "no file \`$1\`: never written, so nothing here says this binary is clean"
  elif [ ! -r "$1" ]; then echo "cannot read \`$1\`"
  elif [ ! -s "$1" ]; then echo "\`$1\` is empty: govulncheck wrote nothing to it, so it did not run"
  elif ! jq empty "$1" >/dev/null 2>"$tmp/err"; then echo "\`$1\` is not a JSON stream: $(head -n1 "$tmp/err")"
  fi
}

for arg in "$@"; do
  # An argument that names no binary is not read: its files would be reported under a name nobody
  # gave, or under none. It is named as given, where its section would stand.
  case "$arg" in
    *=*) ;;
    *) report_error "$arg" "argument \`$arg\` is not \`<label>=<directory>\`, so nothing was read for it"
       continue ;;
  esac
  # Split on the first '=', so the directory may hold one; the label may not.
  label=${arg%%=*}
  dir=${arg#*=}
  if [ -z "$label" ]; then
    report_error "$arg" "argument \`$arg\` has an empty label, the binary's path inside the image, so nothing was read for it"
    continue
  fi
  printf '#### `%s`\n\n' "$label"
  # A binary the step could not read precisely proves nothing either way (FR-3, Req 6.16): its
  # section is the reason alone, and nothing else in its directory is read.
  if [ -e "$dir/refused" ]; then
    printf 'not measured: %s\n\n' "$(head -n1 "$dir/refused")"
    continue
  fi
  fault=""
  for f in extract.json scan.json; do
    fault=$(input_fault "$dir/$f")
    if [ -n "$fault" ]; then break; fi
  done
  if [ -n "$fault" ]; then
    report_error "$label" "$fault"
    continue
  fi
  unverified=""
  if [ -e "$dir/unverified" ]; then unverified=$(cat "$dir/unverified"); fi
  # Input that parses but has another shape fails here; it is named like any input error, and the
  # walk goes on.
  if ! jq -nr --slurpfile ex "$dir/extract.json" --slurpfile scan "$dir/scan.json" \
      --arg unverified "$unverified" "$JQ" >"$tmp/rows" 2>"$tmp/err"; then
    report_error "$label" "\`$dir\` cannot be read as the step's output: $(head -n1 "$tmp/err")"
    continue
  fi
  # Looked and found nothing is evidence, never looked is not: a binary no advisory affects says
  # so in words, where an empty table would read like either.
  if [ ! -s "$tmp/rows" ]; then
    printf "_no advisory affects the versions of this binary's modules._\n\n"
    continue
  fi
  printf '| Answer | Advisory | Aliases | Source | Modules | Functions |\n'
  printf '| --- | --- | --- | --- | --- | --- |\n'
  cat "$tmp/rows"
  printf '\n'
done

exit "$rc"
