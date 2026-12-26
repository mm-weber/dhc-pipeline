#!/usr/bin/env bash
# Tests for scripts/rename-catalogue.sh, the command a copy of this repository
# runs once to take its own name (Req 7.19, 7.20; task 29.3).
# Contract, as far as the cases below test it. What a later case tests first
# is stated here together with that case:
#   rename-catalogue.sh <owner>/<repository> <registry namespace> [root]
# The two arguments are the copy's new names: its repository, such as
# globex/images, and its registry namespace, such as ghcr.io/globex/hardened.
# The command reads the two former names from <root>/catalogue-policy.yaml:
# the registry namespace from verification.registry, such as ghcr.io/acme/dhc,
# and the repository from
# verification.provenance.expectations.source_repository, an address such as
# https://github.com/acme/catalogue, so that the former repository is
# acme/catalogue, the owner and the repository. It writes each new name
# wherever the former one stands as a whole name in a file git tracks under
# the root (git -C <root> ls-files), in the policy file's two declaring lines
# too. The spellings it writes:
#   the namespace where it stands plain, that is with its host, as the policy
#     file declares it. So the policy file's control digest
#     ghcr.io/acme/dhc/alpha@sha256:... and a definition's image: line
#     ghcr.io/acme/dhc/alpha come to stand under ghcr.io/globex/hardened;
#   the namespace inside a regular expression, where the dot of its host
#     stands escaped and the plain text is not there: with one backslash, as
#     a shell script writes the expression, ghcr\.io/acme/dhc/[a-z0-9-]+, and
#     with two, as a JSON5 string writes it, ghcr\\.io/acme/dhc/[^\\s\"']+.
#     The new namespace is on the same host, so the escaped host keeps every
#     byte, its backslashes too, and the path behind it is written:
#     ghcr\.io/globex/hardened/[a-z0-9-]+;
#   the namespace without its host, where a file gives the host and the path
#     apart: a Helm values file with registry: ghcr.io on one line and
#     repository: acme/dhc/alpha on the next, and a pattern that reads such a
#     pair, (?<repository>acme/dhc/[^\\s\"']+). The path is written,
#     repository: globex/hardened/alpha, and the line that holds the host
#     alone keeps every byte;
#   the namespace percent-encoded, each slash written %2F, as a package URL
#     holds it in its repository_url. A VEX statement names its product so:
#     pkg:oci/alpha@1.2.3-alpine3.23?repository_url=ghcr.io%2Facme%2Fdhc%2Falpha
#     The path is written the same way, ghcr.io%2Fglobex%2Fhardened%2Falpha,
#     and the host and the %2F behind it stay as they stood;
#   the repository in three spellings: in an address,
#     https://github.com/acme/catalogue (a signer identity, the builder
#     identity, a definition's source annotation), in a Go module path, where
#     no scheme stands before it, github.com/acme/catalogue/test (a module
#     line, an import), and bare, "source": "acme/catalogue" (a ruleset
#     export). Each comes to name globex/images;
#   the repository in the address of its pages, where GitHub puts the owner
#     before the rest of the host and the repository's name behind the slash,
#     https://acme.github.io/catalogue/ (a README's link to the status site).
#     The text acme/catalogue does not stand there. The address comes to read
#     https://globex.github.io/images/.
# A whole name: the command writes a former name only where no other name
# holds it, and leaves every name that is not the catalogue's.
#   Behind the name stands nothing that goes on with a name. A letter, a
#     digit, a hyphen or an underscore goes on with it: ghcr.io/acme/dhc-other
#     and acme/catalogue-fork are longer names and are left, in every
#     spelling. A dot goes on with it only where a letter or a digit follows
#     the dot: acme/dhc.v2 and acme/catalogue.wiki are left, and a name before
#     the full stop of a sentence is written. One exception: .git behind the
#     repository at the end of a clone address,
#     https://github.com/acme/catalogue.git, is the repository itself, and is
#     written with .git kept; with a letter behind it, acme/catalogue.gitea,
#     it is another name. What else may stand behind .git no case decides.
#   Before the name stands no letter, digit, hyphen, underscore or dot:
#     ghcr.io/team-acme/dhc and github.com/xacme/catalogue are another
#     owner's and are left. The percent-encoded path stands behind %2F, whose
#     F is a letter: behind %2F it is the whole name, and behind another
#     letter it is not.
#   What holds the owner and no former name is left: another repository of
#     the same owner (github.com/acme/hardened-app, the upstream source of a
#     definition), another repository's pages and the owner's own site
#     (https://acme.github.io/other/, https://acme.github.io/), and the
#     owner's word alone (@acme, owner: acme).
# A file under the root that git does not track is never written, whatever it
# holds. A tracked file that holds neither name, or holds them only inside
# other names, is not written and not counted.
# The files the command leaves: <root>/records-and-fixtures.yaml, a file git
# tracks, is the one list of the records of past events and of the tests' own
# fixtures. Each entry is a path and the reason it is left:
#   leave:
#     - path: triage/LOG.md
#       reason: the dated record of what happened in this repository
#     - path: data/
#       reason: research notes, each a record of its day
#     - path: scripts/*_test.sh
#       reason: a suite states its own values and reads no file of the tree
# A path is of one of three kinds:
#   a file, by its whole path: triage/LOG.md names that file and does not
#     name triage/LOG.md.txt;
#   a directory, written with a closing slash: data/ names every tracked file
#     under it at any depth, data/note.md and data/research/2026/note.md, and
#     does not name database/note.md;
#   a pattern with *, where * stands for any run of characters that holds no
#     slash: scripts/*_test.sh names scripts/check_test.sh, and names neither
#     scripts/deep/check_test.sh nor scripts/check.sh.
# A tracked file an entry names is never written, whatever it holds, and is
# not counted. A list with no entry, leave: [], leaves no file. A root with
# no list, or with a file there that is no such list, is refused: Exit 2.
# The address of a past event: in a file the command writes, an address that
# names one past event of the former repository is left as it is written. The
# event happened there, and the copy never had it. Such an address is the
# former repository with one of these directly behind it:
#   /actions/runs/ and a digit, a run. What follows the number, such as
#     /attempts/2, belongs to the run;
#   /pull/ and a digit, a pull request;
#   /issues/ and a digit, an issue;
#   /commit/ and at least seven hex digits, a commit;
#   /security/advisories/GHSA-, an advisory.
# Everything else behind the repository is the copy's own and is written: a
# list (/issues, /pulls, /commits/main, /security/advisories, and
# /actions/runs/ with nothing behind the slash), a form (/issues/new), a
# query (/issues?q=), a format or a template, where no digit stands in the
# number's place (/issues/%d, /actions/runs/<run id>/attempts/<n>), a
# workflow, a file, and /commit/ with fewer than seven hex digits behind it.
# Where one line holds an event's address and another address, the first is
# left and the second is written.
# A name left behind (Req 7.20): the command writes a former name in the
# spellings stated above and in no other. A place that still names a former
# name at the run's end, in a file the command read, is a name left behind.
# It is the parts of the name in their order, the owner and the repository,
# or the parts of the namespace's path, whole by the boundaries stated above,
# with a joiner between them. A joiner is a run of percent escapes, or of
# characters that are no letter, no digit and no white space, and a letter is
# the same letter in either case. So these are left behind:
#   the slash escaped with a small f, where the command writes %2F alone;
#   the slash escaped twice, acme%252Fdhc;
#   the slash behind a backslash, as a JSON string may hold it,
#     https:\/\/github.com\/acme\/catalogue;
#   capitals, Acme/Catalogue: GitHub reads a name without regard to case.
# An escape before the name, as a package URL has one behind the host, is no
# letter of a longer name: ghcr.io%252Facme%252Fdhc holds a name left behind.
# Not left behind: the address of a past event, whatever a file the list
# names holds, a longer name, the owner alone (@acme), another repository of
# the owner, and the parts with white space or a word between them (owner:
# acme, repository: catalogue).
# A name that stays: where a new name is the very text the policy file
# declares, that name stays, and nothing of it is looked for. No place of it
# is written, no address of it is counted as a past event, and no spelling
# of it is a name left behind: a run that gives a new namespace and the
# declared repository does not fail on Acme/Catalogue. The other name is
# written and looked for as on any run.
# A place of a name that stays is that name's place, and never the other
# name's. A namespace may lie under its repository's name, as
# ghcr.io/acme/catalogue/images beside acme/catalogue: its path begins with
# the repository's text. Where that namespace stays and the repository is
# new, the repository is not found inside the namespace: every place of the
# namespace keeps its bytes, in each spelling the command writes, and none
# is named as the repository left behind. Where both are new, each place
# takes its own new name, the longer text's place the longer text's.
# A second run with the same two names, on a root where the first run's
# changes are committed, finds both names declared, so both stay: it ends
# with 0, says 'wrote 0 file(s)', and leaves every file and git status as
# they were. Where the first run's changes are not committed, the second
# run is refused as any run on such a tree is (Exit 2).
# The code owners file: a tracked file at one of the three places GitHub
# reads one, CODEOWNERS, .github/CODEOWNERS and docs/CODEOWNERS, is never
# written and keeps every byte. A handle there names a person or a team, and
# a team's handle has the shape of a repository: @acme/catalogue is the team
# catalogue of acme, and who reviews is a person's to set. The file is not
# one the list names, so it is not counted in <K>, and nothing in it is
# counted as a past event or named as left behind. A file of that name at
# another place, chart/CODEOWNERS, is read and written as any other file.
# Where the new repository's owner is not the declared one's and such a file
# holds a handle of the former owner, standard output holds one line for
# that file, on a run that ends with 0 or with 1, before the closing line
# where there is one. It starts with 'rename-catalogue: code owners: ', holds
# the file's path and the former owner's handle, '@acme', each in single
# quotes, and '<n> line(s)', the number of the file's lines that hold such a
# handle, and says that the file is left as written and that who reviews is
# a person's to set. A handle of the former owner is @acme alone or
# @acme/<team>, whole, a letter being the same letter in either case:
# @acme-org is another owner, an e-mail address is no handle, and a line
# that starts with # is a comment, in which GitHub reads no handle. Where
# the owner stays, or no line of the file holds such a handle, standard
# output holds no such line, and the file keeps every byte all the same.
# The removed list: under its top-level key removed the policy file lists
# the pairs a catalogue published and no longer does, each entry with the
# repository the pair was published at. Such a repository is a record of a
# past event inside the one file the command must write, so the list of
# files cannot name it. Where the namespace is new, the repository value of
# each entry that lies under the former namespace, ghcr.io/acme/dhc/drill-app,
# keeps its bytes, plain or in quotes, and is no name left behind. The rule
# is the entry's value and not the text: the same text in a comment of the
# policy file, or in another file, is written as any other place, and the
# rest of an entry is read as any other line. An entry under another
# namespace, ghcr.io/other/dhc/app or ghcr.io/acme/dhc-old/app, holds no
# former name and is not counted. The entries left are not counted as past
# events: standard output holds a line of their own, before the closing
# line, which reads, as one line,
#   rename-catalogue: removed list: <R> repository(ies) under 'removed' in
#   'catalogue-policy.yaml' left as written, each published under the former
#   registry namespace '<former namespace>' (Req 7.19)
# with <R> the number of entries left. Where no entry is left, or the
# namespace stays, standard output holds no such line.
#   Exit 0: the new names are written. Standard output ends with one line
#     that starts with 'rename-catalogue: wrote <N> file(s)', <N> the number
#     of files the run changed, which is not the number git tracks, holds the
#     two former and the two new names, each in single quotes, the repository
#     as <owner>/<repository> and not as its address, and cites Req 7.19. No
#     ::error line on either stream. On every run that ends with 0 or with 1,
#     standard output holds one line that starts with
#     'rename-catalogue: left as written: <K> file(s)' and names
#     records-and-fixtures.yaml, before the closing line where there is one.
#     <K> is the number of tracked files the list names: not the number of
#     its entries, no file git does not track, and 0 for a list with no entry.
#     Where the run left addresses of past events, standard output holds,
#     before the closing line too, one line that starts with
#     'rename-catalogue: past events: <P> address(es)' and names the former
#     repository in single quotes. <P> is the number of such addresses left
#     in the files the command read, each place counted: an address that
#     stands in two places is two. A run that left none, as one on which
#     the repository stays, says '0 address(es)'.
#   Exit 1: a name is left behind. Every place in a spelling the command
#     writes is written all the same, in the file that holds the name left
#     behind and in the others, the policy file's declaring lines too, and
#     what was written stays. Standard error holds one line for each line
#     that holds a name left behind, a line with two such places once. It
#     starts with '::error file=<path>,line=<n>::rename-catalogue: ', the
#     path as git gives it, holds in single quotes the former name the place
#     belongs to, the repository or the namespace as the policy file declared
#     it, and cites Req 7.20. No other line is named. The last line of
#     standard error starts with
#     '::error::rename-catalogue: <L> line(s) still', <L> the number of lines
#     named, holds '<N> file(s)', <N> the number of files the run wrote, and
#     cites Req 7.20. Standard output holds no line that starts with
#     'rename-catalogue: wrote': the names are not all written, and no line
#     says they are. Its lines about the list and about past events stand as
#     in a run that ends with 0.
#   Exit 2: the root is one the command cannot rename safely, and the run is
#     refused before anything is written. Standard output is empty. Standard
#     error is one line, which starts with '::error::rename-catalogue: ' and
#     says why. No file under the root is other than before, and git status
#     reads as before. The reasons:
#       a tracked file has a change that is not committed, staged or not.
#         The command writes into the work tree and git is its undo: git
#         restore . takes a run back whole only where no such change stood
#         in the tree before the run. The line names the file in single
#         quotes, and where several files have such a change it says how
#         many, as '<n> file(s)'. A file git does not track is no obstacle;
#       catalogue-policy.yaml is no file git tracks, whether it lies under
#         the root or not; or it declares no verification.registry; or its
#         verification.provenance.expectations.source_repository is not
#         there or does not start with https://github.com/. The line names
#         the file in single quotes and, where a key is at fault, the key;
#       records-and-fixtures.yaml is no file git tracks, whether it lies
#         under the root or not; or it is not YAML; or it holds no leave
#         list; or an entry of it has no path or no reason. The line names
#         the file in single quotes and says YAML, leave, path or reason,
#         and of an entry without a reason it gives the entry's path;
#       the call does not give the two new names. The line says how the
#         command is called, with <owner>/<repository> in it;
#       the new repository is no <owner>/<repository>: two parts around one
#         slash, each of letters, digits, hyphens, underscores and dots, and
#         no .git behind them. So globex, globex/images/extra, an address
#         (https://github.com/globex/images), globex/images.git, globex/,
#         /images, and a part with a space or a question mark are refused,
#         and Globex/images.v2, a capital letter and a dot, is written;
#       the new namespace is none the command can write. It has a scheme, a
#         closing slash, a tag or a digest. Or its host is not the former
#         one's: the command writes paths and never a host, and the line
#         names both hosts. Or its path has one part, which could not be
#         told from the owner's word alone, or it has no path. Or its path
#         holds a capital letter, where a registry path is lower case, or a
#         dot, where the path stands inside regular expressions and a dot
#         fits any character there. A path of three parts is written;
#       the former names, as the policy file declares them, cannot be told
#         apart: its verification.registry has a path of one part, or the
#         former repository is the same text as the former namespace's
#         path while the two new ones differ, so that one text would have to
#         become two. Where the two new ones are one text too, the root is
#         renamed.
#     Where a text is refused, the line holds it in single quotes, with a
#     word for the reason: <owner>/<repository>, scheme, slash, tag, digest,
#     path, lower case, dot, or the key verification.registry.
#
# Every case builds its sandbox from nothing: a root that is a git repository
# of its own and holds a fork's files, the policy file declaring
# https://github.com/acme/catalogue and ghcr.io/acme/dhc. Neither name is this
# repository's, so a command that carries a name of its own fails here, and
# the suite names this repository's owner nowhere: a rename of this repository
# finds nothing to write in its own suite. Each file is written from one fixed
# text, so every line a case asserts stands on a line that is known and stated
# at its writer. What is written before the sandbox's commit is what git
# tracks; what a case writes after it is a file git does not track. A case
# that runs the command twice commits a second time between the two runs,
# what the first run changed. Every sandbox starts with the list,
# records-and-fixtures.yaml with no entry, so each root tracks it unless its
# case gives another list or takes it away.
# The command writes files, and without a root it takes the repository the
# script sits in, which is this one. So the suite gives a root on every call,
# a sandbox's, and ends before a call it has no sandbox for. The one kind of
# call it makes without a root, to ask what the command says to too few
# words, is of a copy of the command that lies in a sandbox's root: that copy
# takes the sandbox. And every call is made from the sandbox's own directory,
# which is no repository, so no call stands in this repository's tree.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RENAME="$HERE/rename-catalogue.sh"
REPOSITORY=acme/catalogue
SOURCE=https://github.com/$REPOSITORY
NAMESPACE=ghcr.io/acme/dhc
NAMESPACE_PATH=${NAMESPACE#*/} # the namespace behind its host: acme/dhc
NAMESPACE_HOST=${NAMESPACE%%/*} # the namespace's host: ghcr.io
BEHIND_HOST=${NAMESPACE##*.} # the namespace from the last part of its host on, io/acme/dhc: every spelling with a host holds this text, however the dot before it is escaped
NEW_REPOSITORY=globex/images
NEW_SOURCE=https://github.com/$NEW_REPOSITORY
NEW_NAMESPACE=ghcr.io/globex/hardened
NEW_NAMESPACE_PATH=${NEW_NAMESPACE#*/} # globex/hardened
ENCODED=${NAMESPACE//\//%2F} # the namespace with each slash written %2F, as a package URL's repository_url holds it: ghcr.io%2Facme%2Fdhc
ENCODED_PATH=${NAMESPACE_PATH//\//%2F} # its path so: acme%2Fdhc
NEW_ENCODED=${NEW_NAMESPACE//\//%2F} # ghcr.io%2Fglobex%2Fhardened
PAGES_HOST=${REPOSITORY%%/*}.github.io # the host that serves the repository's pages, the owner before the host's rest: acme.github.io
PAGES=https://$PAGES_HOST/${REPOSITORY#*/}/ # the address of those pages, the repository's name behind the slash: https://acme.github.io/catalogue/
NEW_PAGES=https://${NEW_REPOSITORY%%/*}.github.io/${NEW_REPOSITORY#*/}/ # https://globex.github.io/images/
DIGEST=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
LIST=records-and-fixtures.yaml # the list of the files the command leaves, under the root
LOW=$(printf '%%2F' | tr F f) # a slash escaped with a small f, a spelling the command does not write. It is built here and stands written out nowhere in this suite
TAB=$'\t'
FAILURES=0
WHY=""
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
# stop: the suite ends here with one FAIL line. For a sandbox that could not be built and for a call that has no sandbox: neither is a
# verdict on the command, and going on would call the command on a root that is not what the case says
stop() { echo "FAIL $1: the suite ends here"; exit 1; }

# Every sandbox lives under this one directory, removed when the suite ends, however it ends
TOP=$(mktemp -d) || stop "the directory for the suite's sandboxes could not be made"
trap 'rm -rf "$TOP"' EXIT
# git works on the sandbox alone: no variable of the caller's points it at another repository (a git hook that runs the suite sets them),
# and neither the user's nor the system's configuration is read, so no ignore list, hook or template of theirs reaches a sandbox
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# put: one file of the sandbox, written new from the text on standard input, the directories above it made. One call is one file: before
# commit it is a file git tracks, after commit one git does not track
put() { # the file's path under the root; its text on standard input
  mkdir -p "$(dirname "$SB/root/$1")" && cat > "$SB/root/$1"
}
# policy: the sandbox's policy file, written from one fixed text of 26 lines, in the shape of a real one under verification:
#   line  7  verification.registry, the former namespace as declared: the namespace, plain
#   line 12  verification.roles.releaser.identity: the former repository, in an address
#   line 15  verification.roles.re-attester.identity: the former repository, in an address
#   line 20  verification.provenance.expectations.builder_identity: the former repository, in an address
#   line 22  verification.provenance.expectations.source_repository, the former repository as declared, an address
#   line 26  verification.control: the namespace, plain, with an image and a digest behind it
# No other line holds either name. The file holds what a real one holds around those keys: an issuer, a log address, a predicate type and
# a build type are addresses too and hold neither name
policy() {
  put catalogue-policy.yaml <<EOF
# a fork's policy file of the sandbox, cut down to the section the command reads and a little of what stands around it
active_set:
  - alpha

verification:
  # the registry namespace every definition publishes under
  registry: $NAMESPACE
  issuer: https://token.actions.githubusercontent.com
  rekor: https://rekor.sigstore.dev
  roles:
    releaser:
      identity: $SOURCE/.github/workflows/build.yml@refs/heads/main
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      identity: $SOURCE/.github/workflows/rescan.yml@refs/heads/main
      attests: [openvex, vuln]
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      builder_identity: $SOURCE/.github/workflows/build.yml@refs/heads/main
      build_type: https://actions.github.io/buildtypes/workflow/v1
      source_repository: $SOURCE
      workflow_path: .github/workflows/build.yml
      ref: refs/heads/main
  # the must-reject control of the daily proof: a digest under the namespace that carries no signature
  control: $NAMESPACE/alpha@$DIGEST
EOF
}
# definition: one definition of the sandbox, image/<name>/image.yaml, written from one fixed text of 11 lines:
#   line  3  image:, the namespace, plain, with the definition's name behind it
#   line 10  annotations."org.opencontainers.image.source": the repository, in an address
# No other line holds either name: the package repository on line 7 is an address and holds neither
definition() { # the definition's directory under image/
  put "image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down to the lines the command writes and a little of what stands around them
name: $1
image: $NAMESPACE/$1
variant: runtime
contents:
  repositories:
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
annotations:
  org.opencontainers.image.description: Minimal $1 image
  org.opencontainers.image.source: $SOURCE
  org.opencontainers.image.licenses: BSD-3-Clause
EOF
}
# go_module: the sandbox's Go module under test/, two files, each written from one fixed text:
#   test/go.mod, 5 lines              line 1  the module line: the repository, in a Go module path, no scheme before it
#   test/e2e/suite_test.go, 10 lines  line 9  an import of the module's own package: the repository, in a Go module path
# No other line of either file holds a name: the module go.mod requires on line 5 and the test file imports on line 7 is another owner's,
# and its path holds neither. A Go file indents with a tab, written here as $TAB so that no line depends on a character nobody sees
go_module() {
  put test/go.mod <<EOF
module github.com/$REPOSITORY/test

go 1.26.0

require github.com/onsi/gomega v1.44.0
EOF
  put test/e2e/suite_test.go <<EOF
// a test file of the sandbox's Go module, cut down to its imports
package e2e

import (
${TAB}"testing"

${TAB}"github.com/onsi/gomega"

${TAB}"github.com/$REPOSITORY/test/harness"
)
EOF
}
# ruleset: the sandbox's ruleset export, .github/rulesets/main.json, written from one fixed text of 7 lines:
#   line 5  "source": the repository, bare, the owner and the repository with a quote on either side
# No other line holds either name
ruleset() {
  put .github/rulesets/main.json <<EOF
{
  "name": "main",
  "target": "branch",
  "source_type": "Repository",
  "source": "$REPOSITORY",
  "enforcement": "active"
}
EOF
}
# licence: the sandbox's LICENSE, written from one fixed text of 6 lines. No line holds either name: it is the tracked file in which a run
# has nothing to write
licence() {
  put LICENSE <<EOF
MIT License

Copyright (c) 2026 the authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software, to deal in the software without restriction.
EOF
}
# renovate: the sandbox's Renovate configuration, renovate.json5, written from one fixed text of 31 lines:
#   line  9  a matchStrings pattern: the namespace inside a regular expression, the dot of its host escaped with two backslashes, as a
#            JSON5 string writes one
#   line 17  a matchStrings pattern for a registry and a repository on two keys: the namespace's path with no host before it
#   line 26  matchPackageNames: the namespace, plain
# No other line holds either name: lines 7 and 15 are regular expressions too, and their escaped dot stands before a file's ending and
# in no host. The here-document is quoted, so the shell reads nothing in it and every backslash, quote and dollar sign is written as it
# stands here. So the fork's namespace is written out in this text and is not taken from NAMESPACE
renovate() {
  put renovate.json5 <<'EOF'
{
  // a fork's Renovate configuration of the sandbox, cut down to two custom managers and one package rule
  $schema: "https://docs.renovatebot.com/renovate-schema.json",
  customManagers: [
    {
      customType: "regex",
      managerFilePatterns: ["/^chart/.+/(config/values-hardened|values)\\.yaml$/"],
      matchStrings: [
        "repository:\\s*(?<depName>ghcr\\.io/acme/dhc/[^\\s\"']+)\\s*\\n\\s*tag:\\s*\"?(?<currentValue>[^\\s\"'@]+)\"?\\s*\\n\\s*digest:\\s*\"?(?<currentDigest>sha256:[a-f0-9]{64})",
      ],
      datasourceTemplate: "docker",
    },
    {
      customType: "regex",
      managerFilePatterns: ["/^chart/.+/(config/values-hardened|values)\\.yaml$/"],
      matchStrings: [
        "registry:\\s*\"?(?<registry>[^\\s\"']+)\"?\\s*\\n\\s*repository:\\s*\"?(?<repository>acme/dhc/[^\\s\"']+)\"?\\s*\\n\\s*tag:\\s*\"?(?<currentValue>[^\\s\"'@]+)@(?<currentDigest>sha256:[a-f0-9]{64})",
      ],
      depNameTemplate: "{{{registry}}}/{{{repository}}}",
      datasourceTemplate: "docker",
    },
  ],
  packageRules: [
    {
      matchDatasources: ["docker"],
      matchPackageNames: ["ghcr.io/acme/dhc/**"],
      matchUpdateTypes: ["digest"],
      automerge: true,
    },
  ],
}
EOF
}
# grep_script: a script of the sandbox, scripts/check.sh, written from one fixed text of 3 lines:
#   line 3  a grep pattern: the namespace inside a regular expression, the dot of its host escaped with one backslash
# No other line holds either name, and no line holds the namespace plain. The here-document is quoted, as renovate's is
grep_script() {
  put scripts/check.sh <<'EOF'
#!/usr/bin/env bash
# a check of the sandbox, cut down to one line: a reference is held to the namespace by a regular expression
grep -E '^ghcr\.io/acme/dhc/[a-z0-9-]+$' "$1"
EOF
}
# values: the Helm values of one chart of the sandbox, chart/<name>/values.yaml, written from one fixed text of 5 lines:
#   line 3  image.registry: the namespace's host and nothing behind it
#   line 4  image.repository: the namespace's path with no host before it, and the image's name behind it
# No other line holds either name
values() { # the chart's directory under chart/
  put "chart/$1/values.yaml" <<EOF
# the values of a chart of the sandbox, cut down to the image it deploys: the registry and the repository stand on two keys
image:
  registry: $NAMESPACE_HOST
  repository: $NAMESPACE_PATH/$1
  tag: 1.0.0-alpine3.23@$DIGEST
EOF
}
# vex: a VEX statement file of the sandbox, triage/vex/CVE-2026-0001.openvex.json, written from one fixed text of 30 lines:
#   line 11  the first statement's product, a package URL: its repository_url is the namespace and the image's name, each slash written %2F
#   line 22  the second statement's product: the same image at another version
# No other line holds either name: line 4 names the file's author, a person, and lines 12 and 23 are package URLs too, of a Go module,
# with their slashes plain
vex() {
  put triage/vex/CVE-2026-0001.openvex.json <<EOF
{
  "@context": "https://openvex.dev/ns/v0.2.0",
  "@id": "https://openvex.dev/docs/public/vex-2026-0001-alpha",
  "author": "catalogue triage (a person)",
  "version": 2,
  "statements": [
    {
      "vulnerability": {"name": "CVE-2026-0001"},
      "products": [
        {
          "@id": "pkg:oci/alpha@1.2.3-alpine3.23?repository_url=$ENCODED%2Falpha",
          "subcomponents": [{"@id": "pkg:golang/github.com/example/library"}]
        }
      ],
      "status": "fixed",
      "timestamp": "2026-08-05T00:00:00Z"
    },
    {
      "vulnerability": {"name": "CVE-2026-0001"},
      "products": [
        {
          "@id": "pkg:oci/alpha@1.2.4-alpine3.23?repository_url=$ENCODED%2Falpha",
          "subcomponents": [{"@id": "pkg:golang/github.com/example/library"}]
        }
      ],
      "status": "fixed",
      "timestamp": "2026-12-10T23:00:00Z"
    }
  ]
}
EOF
}
# readme: the sandbox's README.md, written from one fixed text of 8 lines:
#   line 4  the address of the repository's pages in running text: the owner before the host's rest, the repository's name behind the
#           slash, words before the address and a full stop and words behind it
#   line 7  the address a fault is reported at: the repository, in an address
# No other line holds either name
readme() {
  put README.md <<EOF
# Hardened images

The catalogue's picture of itself is a small site, rendered by the daily
rescan and published at $PAGES. An index lists every
definition with its counts.

A fault in an image is reported at $SOURCE/issues with
the image's name and its digest.
EOF
}
# names_left: docs/names-left.md, the names of the sandbox that are not the catalogue's, written from one fixed text of 24 lines. Line 1
# is its title. Every other line holds one name the command leaves, and the whole file keeps every byte:
#   line  2  a longer namespace: a hyphen behind the name
#   line  3  a longer repository: a hyphen behind the name
#   line  4  a longer namespace through a dot: a letter behind the dot
#   line  5  a longer repository through a dot: a letter behind the dot, and no .git
#   line  6  a longer namespace, percent-encoded: a hyphen behind the name
#   line  7  a longer name in the address of pages: a hyphen behind the name
#   line  8  another repository of the same owner, the upstream source of a definition
#   line  9  that repository as a Go module path
#   line 10  another repository's pages
#   line 11  the owner's own site: nothing behind the host
#   line 12  the owner's word alone, a code owner
#   line 13  the owner's word alone, a risk owner
#   line 14  another owner's namespace: a hyphen before the name
#   line 15  another owner's repository: a letter before the name
# and one line for each clause of the rule that the lines above do not reach:
#   line 16  a letter behind the name
#   line 17  a digit behind the name
#   line 18  an underscore behind the name
#   line 19  a dot and a digit behind the name
#   line 20  .git and a letter behind the repository: no clone address
#   line 21  a digit before the name
#   line 22  an underscore before the name
#   line 23  a dot before the name: another host's pages
#   line 24  a letter before the percent-encoded path that is not the F of %2F
# Lines 8 to 13 hold the owner and no former name: they hold against a command that writes the owner wherever it stands.
# The here-document is quoted, so the names are written out in it and every sign is written as it stands here
names_left() {
  put docs/names-left.md <<'EOF'
# Names that are not the catalogue's
- a longer namespace: ghcr.io/acme/dhc-other/alpha
- a longer repository: https://github.com/acme/catalogue-fork
- a longer namespace through a dot: ghcr.io/acme/dhc.v2/alpha
- a longer repository through a dot: https://github.com/acme/catalogue.wiki
- a longer namespace, percent-encoded: pkg:oci/alpha@1.2.3?repository_url=ghcr.io%2Facme%2Fdhc-other%2Falpha
- a longer name in the address of pages: https://acme.github.io/catalogue-docs/
- the upstream source of a definition: git+https://github.com/acme/hardened-app.git#v0.1.1
- the same source as a Go module: github.com/acme/hardened-app
- another repository's pages: https://acme.github.io/other/
- the owner's own site: https://acme.github.io/
- a code owner: /triage/ @acme
- a risk owner: owner: acme
- another owner's namespace: ghcr.io/team-acme/dhc/alpha
- another owner's repository: https://github.com/xacme/catalogue
- a letter behind the name: ghcr.io/acme/dhcx/alpha
- a digit behind the name: ghcr.io/acme/dhc2/alpha
- an underscore behind the name: https://github.com/acme/catalogue_old
- a dot and a digit behind the name: ghcr.io/acme/dhc.2/alpha
- .git and a letter behind the repository: https://github.com/acme/catalogue.gitea
- a digit before the name: ghcr.io/9acme/dhc/alpha
- an underscore before the name: https://github.com/x_acme/catalogue
- a dot before the name: https://docs.acme.github.io/catalogue/
- a letter before the percent-encoded path: pkg:oci/alpha@1.2.3?repository_url=ghcr.io%2Fxacme%2Fdhc%2Falpha
EOF
}
# names_written: docs/names-written.md, the catalogue's names with what a text puts around them, written from one fixed text of 11 lines.
# Line 1 is its title. Every other line holds one whole name the command writes:
#   line  2  the namespace before the full stop of a sentence, at the line's end
#   line  3  the repository before the full stop of a sentence, a space and words behind it
#   line  4  the repository before a closing bracket
#   line  5  the repository between two backticks
#   line  6  the repository before a comma
#   line  7  the repository before a colon
#   line  8  the namespace before a slash, an image and a tag
#   line  9  the namespace before a slash, an image and a digest
#   line 10  the namespace before a slash and a glob
#   line 11  the repository in a clone address: .git behind it, at the line's end
# The here-document is quoted, as names_left's is: line 5 holds backticks
names_written() {
  put docs/names-written.md <<'EOF'
# Names of the catalogue, whatever stands around them
Images are published under ghcr.io/acme/dhc.
The source lies in acme/catalogue. It is public.
A fault is reported there (see acme/catalogue).
The repository is `acme/catalogue` on GitHub.
Both names, acme/catalogue, and the namespace, are declared in one file.
Rulesets of acme/catalogue: main.
An image by its tag: ghcr.io/acme/dhc/alpha:1.2.3
An image by its digest: ghcr.io/acme/dhc/alpha@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
Every image: ghcr.io/acme/dhc/**
git clone https://github.com/acme/catalogue.git
EOF
}
# namespace_file: docs/namespace.txt, the namespace and nothing more: the name is the file's last bytes, with no line end behind it
namespace_file() {
  printf '%s' "$NAMESPACE" | put docs/namespace.txt
}
# leave_list [<path> <reason> ...]: records-and-fixtures.yaml, the list of the files the command leaves, from the entries the case
# gives, a path and its reason each. Line 1 is leave:, and entry number i stands on two lines, its path on line 2i and its reason on line
# 2i+1. Both are written plain, with no quotes around them, so a case gives a path and a reason that YAML reads as they stand. With no
# entry the file is the one line leave: [], the list every sandbox starts with. The file holds neither name unless an entry brings one
leave_list() { # a path and a reason for each entry, or nothing
  [ $(($# % 2)) -eq 0 ] || stop "leave_list was given a path without a reason"
  if [ $# -eq 0 ]; then echo "leave: []" | put "$LIST"; return; fi
  { echo "leave:"
    while [ $# -gt 0 ]; do printf '  - path: %s\n    reason: %s\n' "$1" "$2"; shift 2; done
  } | put "$LIST"
}
# record <path>: a dated record at the path given, written from one fixed text of 4 lines that holds both former names in spellings the
# command writes:
#   line 3  the namespace plain, a slash and an image behind it
#   line 4  the repository in an address, the address of the repository itself and of no event in it
# A case writes this one text at a path the list names and at a path it does not name: the path alone says which of them is written
record() { # the file's path under the root
  put "$1" <<EOF
## 2026-03-02

The rescan found CVE-2026-0001 in $NAMESPACE/alpha. The image was built
anew from the source at $SOURCE and pushed.
EOF
}
# security: SECURITY.md, the addresses of the repository that name one past event and the addresses that name none, written from one
# fixed text of 21 lines, an address a line. Lines 1 to 8 each hold the address of one past event, which the command leaves:
#   line  1  a run, at the line's end
#   line  2  a run and an attempt of it: what follows the number belongs to the run
#   line  3  a pull request
#   line  4  an issue
#   line  5  a commit by eight hex digits, at the line's start
#   line  6  an advisory, as a Markdown link with a comma behind it
#   line  7  the issue of line 4 once more, and behind it on the same line the address of the list of issues, which is written
#   line  8  a commit by seven hex digits, the fewest that make a commit's address
# Lines 9 to 21 each hold an address that names no one event, which the command writes:
#   line  9  the list of issues
#   line 10  the form for a new issue: no digit behind /issues/
#   line 11  a query over the issues
#   line 12  a format: %d in the number's place
#   line 13  a template: <run id> in the number's place, and /attempts/<n> behind it
#   line 14  the list of runs: nothing behind the slash of /actions/runs/
#   line 15  a workflow
#   line 16  the list of pull requests: /pulls is not /pull/
#   line 17  the history of a branch: /commits/ is not /commit/
#   line 18  the list of advisories: no /GHSA- behind it
#   line 19  a file
#   line 20  /commit/ and five hex digits
#   line 21  /commit/ and six hex digits, one too few
# The here-document is quoted, so the names are written out in it and every sign is written as it stands here: line 13 holds backticks
security() {
  put SECURITY.md <<'EOF'
The image was first signed by the run https://github.com/acme/catalogue/actions/runs/7001234567
and signed anew by https://github.com/acme/catalogue/actions/runs/7001234567/attempts/2 after a time-out.
The policy came with https://github.com/acme/catalogue/pull/605 and the leak was
reported in https://github.com/acme/catalogue/issues/186 and closed by
https://github.com/acme/catalogue/commit/c45ec15e on the same day. The advisory is
[GHSA-mxcv-w9jx-vj6j](https://github.com/acme/catalogue/security/advisories/GHSA-mxcv-w9jx-vj6j),
see https://github.com/acme/catalogue/issues/186, filed at https://github.com/acme/catalogue/issues
The first signed build is https://github.com/acme/catalogue/commit/c45ec15 in the history.
A fault is reported at https://github.com/acme/catalogue/issues and
a new report is opened at https://github.com/acme/catalogue/issues/new, while
https://github.com/acme/catalogue/issues?q=label%3Astatus lists the open ones.
The status page links an issue by the format https://github.com/acme/catalogue/issues/%d and
an attempt of a run by its address (`https://github.com/acme/catalogue/actions/runs/<run id>/attempts/<n>`).
Every run is listed under https://github.com/acme/catalogue/actions/runs/ and
the build is https://github.com/acme/catalogue/actions/workflows/build.yml there.
Open pull requests: https://github.com/acme/catalogue/pulls
The history: https://github.com/acme/catalogue/commits/main
Every advisory: https://github.com/acme/catalogue/security/advisories
The triage log: https://github.com/acme/catalogue/blob/main/triage/LOG.md
Too short for a commit: https://github.com/acme/catalogue/commit/abc12
One digit too short: https://github.com/acme/catalogue/commit/abc123
EOF
}
# small_suite <path>: a suite of the sandbox at the path given, written from one fixed text of 4 lines. As this suite does, it states its
# own values and reads no file of the tree:
#   line 3  the repository bare
#   line 4  the namespace plain
small_suite() { # the file's path under the root
  put "$1" <<EOF
#!/usr/bin/env bash
# the values this suite builds its sandbox from: it reads no file of the tree
REPOSITORY=$REPOSITORY
NAMESPACE=$NAMESPACE
EOF
}
# sbom: sbom/alpha.json, what a tool wrote about one image, written from one fixed text of 8 lines:
#   line 3  the repository's address with each slash behind a backslash, as a JSON string may hold it: a name left behind
#   line 4  the repository in an address, plain: written
#   line 5  the namespace percent-encoded, each slash %2F: written
#   line 6  the address of line 5 as the value of another address, so that each of its escapes is escaped once more and its slash
#           stands as %252F: a name left behind
#   line 7  another repository of the same owner, the upstream source: not the catalogue's, and no name left behind
# The here-document is quoted, so every backslash and every sign is written as it stands here
sbom() {
  put sbom/alpha.json <<'EOF'
{
  "name": "alpha",
  "source": "https:\/\/github.com\/acme\/catalogue",
  "homepage": "https://github.com/acme/catalogue",
  "purl": "pkg:oci/alpha@1.2.3?repository_url=ghcr.io%2Facme%2Fdhc%2Falpha",
  "scan": "https://scan.example/report?purl=pkg%3Aoci%2Falpha%401.2.3%3Frepository_url%3Dghcr.io%252Facme%252Fdhc%252Falpha",
  "upstream": "https://github.com/acme/hardened-app"
}
EOF
}
# notes: docs/notes.md, running text about the names, written from one fixed text of 9 lines:
#   line 3  the repository in capitals, in two places: a name left behind, and one line
#   line 4  the repository in an address, plain: written
#   line 5  the namespace plain, before the full stop of a sentence: written
#   line 6  the namespace percent-encoded with the small f, behind its host: a name left behind
#   line 7  the address of a past event: left, counted, and no name left behind
#   line 8  a longer repository and a longer namespace: not the catalogue's, and no name left behind
#   line 9  the owner and the repository's name with white space and a word between them: no name
# The here-document is not quoted: line 6 takes the escape from LOW. No other line holds a sign the shell reads
notes() {
  put docs/notes.md <<EOF
# Notes on the names

The mirror was set up as https://github.com/Acme/Catalogue, in capitals, and some tools print ACME/CATALOGUE.
The source lies in https://github.com/acme/catalogue and
the images lie under ghcr.io/acme/dhc.
An older scanner wrote pkg:oci/alpha@1.2.3?repository_url=ghcr.io${LOW}acme${LOW}dhc${LOW}alpha for the first image.
The first build was the run https://github.com/acme/catalogue/actions/runs/7001234567 there.
Not this catalogue's: https://github.com/acme/catalogue-two and ghcr.io/acme/dhc-other/alpha.
The policy file gives the parts apart, owner: acme, repository: catalogue.
EOF
}
# codeowners: CODEOWNERS, written from one fixed text of 3 lines. Lines 2 and 3 hold the owner's word alone, a handle: it is a person's
# or a team's to set, no former name, and no name left behind
codeowners() {
  put CODEOWNERS <<'EOF'
# who reviews what
* @acme
/chart/ @acme
EOF
}
# old_purl <path>: one line at the path given, a package address as an older tool wrote it, the namespace percent-encoded with the small
# f. A case names the path in its list: the file is a fixture, and what it holds is not read
old_purl() { # the file's path under the root
  put "$1" <<EOF
pkg:oci/alpha@1.2.3?repository_url=ghcr.io${LOW}acme${LOW}dhc${LOW}alpha
EOF
}
# source_note: docs/source.md, running text about the repository alone, written from one fixed text of 8 lines:
#   line 3  the repository in an address: a spelling the command writes
#   line 4  the repository in a clone address, .git behind it: written
#   line 5  the repository in the address of its pages: written
#   line 6  the repository in capitals: a spelling the command does not write
#   line 7  the repository's address with each slash behind a backslash: not written either
#   line 8  the address of a past event of the repository
# No line holds the namespace. The here-document is quoted, so the backslashes of line 7 are written as they stand here
source_note() {
  put docs/source.md <<'EOF'
# Where the source lies

The source lies in https://github.com/acme/catalogue and is cloned with
git clone https://github.com/acme/catalogue.git into a new directory.
Its pages are served at https://acme.github.io/catalogue/ after every rescan.
Its mirror is spelled https://github.com/Acme/Catalogue by the host it lies on.
An export of the rulesets holds "source": "https:\/\/github.com\/acme\/catalogue" for it.
The first signed build was the run https://github.com/acme/catalogue/actions/runs/7001234567 there.
EOF
}
# mirror_note: docs/mirror.md, written from one fixed text of 2 lines, both about the copy's new repository and there before the copy
# takes that name:
#   line 1  the new repository in capitals
#   line 2  the address of a past event of the new repository, a run the copy made before it took the name
# Neither line holds a name of the fork the copy was made of
mirror_note() {
  put docs/mirror.md <<'EOF'
The copy's mirror will be spelled https://github.com/Globex/Images by the host it lies on.
The copy's first build was the run https://github.com/globex/images/actions/runs/7009876543 there.
EOF
}
# nested_check: scripts/check.sh of a sandbox whose namespace lies under its repository's name, ghcr.io/acme/catalogue/images beside
# acme/catalogue, written from one fixed text of 4 lines:
#   line 3  a grep pattern: that namespace inside a regular expression, the dot of its host escaped with one backslash
#   line 4  a jq filter: that namespace inside a regular expression, the dot escaped with two backslashes, as a string of jq writes one
# No other line holds a name, and no line holds the namespace plain. The here-document is quoted, as renovate's is, so the namespace is
# written out in this text and is not taken from NAMESPACE
nested_check() {
  put scripts/check.sh <<'EOF'
#!/usr/bin/env bash
# a check of the sandbox, cut down to two lines: a reference is held to the namespace by a regular expression
grep -E '^ghcr\.io/acme/catalogue/images/[a-z0-9-]+$' "$1"
jq -e '.image | test("^ghcr\\.io/acme/catalogue/images/")' "$2"
EOF
}
# owners_file <path>: a code owners file at the path given, written from one fixed text of 8 lines. A handle of the fork's owner is
# @acme alone or @acme/<team>, whole, a letter being the same letter in either case:
#   line 1  a comment: it holds @acme, which is no handle there, for GitHub reads none in a comment, and the address of a past event
#   line 2  the owner's handle alone
#   line 3  the owner's handle beside another owner's
#   line 4  a team of the owner whose handle has the shape of the fork's repository, @acme/catalogue: the text the command writes
#   line 5  another owner, whose name begins with the owner's: no handle of the owner
#   line 6  that team's handle in capitals: a handle of the owner, and the repository in a spelling the command does not write
#   line 7  an e-mail address at a host that begins with the owner's word: a letter stands before the @, and it is no handle
#   line 8  two teams of the owner on one line: one line
# So five lines hold a handle of the owner: 2, 3, 4, 6 and 8. The here-document is quoted, so the names are written out in it
owners_file() { # the file's path under the root
  put "$1" <<'EOF'
# who reviews what: set by @acme in https://github.com/acme/catalogue/pull/12
* @acme
/chart/ @acme @globex-bot
/docs/ @acme/catalogue
/ci/ @acme-org/build
/image/ @Acme/Catalogue
/legal/ counsel@acme.example
/test/ @acme/e2e @acme/release
EOF
}
# other_owners <path>: a code owners file at the path given with no handle of the fork's owner, written from one fixed text of 4 lines:
# line 1 is a comment that holds @acme, and lines 3 and 4 are lines 5 and 7 of owners_file. Neither name of the fork stands in it
other_owners() { # the file's path under the root
  put "$1" <<'EOF'
# who reviews what: @acme set no one of its own
* @globex-bot
/ci/ @acme-org/build
/legal/ counsel@acme.example
EOF
}
# stray_owners: chart/CODEOWNERS, a file of that name at a place GitHub reads no code owners file at, written from one fixed text of 2
# lines:
#   line 2  the handle of the team that has the repository's shape: here it is the repository's text in a file like any other
stray_owners() {
  put chart/CODEOWNERS <<'EOF'
# a note of the chart's authors, and no code owners file: GitHub reads none at this place
* @acme/catalogue
EOF
}
# removed_list: the removed list of the sandbox's policy file, one fixed text of 19 lines written behind the 26 lines of policy, which
# is called first. So the list is the file's lines 27 to 45, under a top-level key, four entries of four lines each:
#   line 28  a comment that holds the first entry's repository, the namespace plain with an image behind it: a place like any other
#   line 31  the first entry's repository value: under the fork's namespace, plain
#   line 33  the first entry's reason: it holds the address of a past event, a pull request of the fork's repository
#   line 35  the second entry's repository value: under the fork's namespace, in double quotes
#   line 39  the third entry's repository value: under another owner's namespace
#   line 43  the fourth entry's repository value: under a longer namespace, a hyphen behind the fork's
# No other line of the list holds either name. Two entries lie under the fork's namespace: the first and the second
removed_list() {
  [ -f "$SB/root/catalogue-policy.yaml" ] || stop "no removed list without the policy file: policy is called first"
  cat >> "$SB/root/catalogue-policy.yaml" <<EOF

# the pairs this catalogue published and no longer does: $NAMESPACE/drill-app was the first to leave
removed:
  - definition: drill-app
    repository: $NAMESPACE/drill-app
    date: 2026-11-08
    reason: the live-drill fixture, retired with $SOURCE/pull/378
  - definition: old-app
    repository: "$NAMESPACE/old-app"
    date: 2026-11-20
    reason: superseded by alpha
  - definition: app
    repository: ghcr.io/other/dhc/app
    date: 2026-12-01
    reason: another owner's image, carried for a week
  - definition: dhc-old-app
    repository: $NAMESPACE-old/app
    date: 2026-12-02
    reason: published under a namespace of its own
EOF
}
# removed_elsewhere: a removed list with no entry under the fork's namespace, one fixed text of 11 lines written behind policy's as
# removed_list's is: the file's lines 27 to 37, and its two entries are the third and the fourth of removed_list:
#   line 31  the first entry's repository value: under another owner's namespace
#   line 35  the second entry's repository value: under a longer namespace, a hyphen behind the fork's
# No line of the list holds either name
removed_elsewhere() {
  [ -f "$SB/root/catalogue-policy.yaml" ] || stop "no removed list without the policy file: policy is called first"
  cat >> "$SB/root/catalogue-policy.yaml" <<EOF

# the pairs this catalogue published and no longer does: none under a namespace of its own
removed:
  - definition: app
    repository: ghcr.io/other/dhc/app
    date: 2026-12-01
    reason: another owner's image, carried for a week
  - definition: dhc-old-app
    repository: $NAMESPACE-old/app
    date: 2026-12-02
    reason: published under a namespace of its own
EOF
}
# retired_note: docs/retired.md, running text about an image that left, written from one fixed text of 3 lines:
#   line 3  the repository of removed_list's first entry, the namespace plain with the image behind it: a place like any other
retired_note() {
  put docs/retired.md <<EOF
# Retired images

The live-drill fixture was published at $NAMESPACE/drill-app until 2026-11-08.
EOF
}
# fresh: a new sandbox whose root is a git repository that holds the list and nothing more, the list with no entry. The case writes its
# files into it, another list where it wants one, and then commits
fresh() {
  SB=$(mktemp -d "$TOP/sandbox.XXXXXX") || stop "a sandbox could not be made under $TOP"
  git init -q "$SB/root" || stop "the sandbox's root could not be made a git repository"
  leave_list
}
# strike and reline: a file of the root with one line taken out, or with one line given anew, for a case that wants a writer's text with
# one line of it missing or wrong. The line is given by its number, as the writer states it.
# change: one more line at the end of a file of the root. After the commit that is a change that is not committed. stage: git add of
# one file of the root, so that its change is staged and still not committed
strike() { # the file under the root, the line's number
  awk -v n="$2" 'NR != n' "$SB/root/$1" > "$SB/struck" && mv "$SB/struck" "$SB/root/$1"
}
reline() { # the file under the root, the line's number, the line's new text
  TEXT="$3" awk -v n="$2" 'NR == n { print ENVIRON["TEXT"]; next } { print }' "$SB/root/$1" > "$SB/relined" && mv "$SB/relined" "$SB/root/$1"
}
change() { # the file under the root
  echo "# a line added after the commit" >> "$SB/root/$1"
}
stage() { # the file under the root
  git -C "$SB/root" add -- "$1" || stop "$1 could not be staged in the sandbox"
}
# commit: everything written into the root so far, in the sandbox's commit. These are the files git tracks. A second call, behind a run,
# commits what that run changed, so that a second run finds a tree with no change
commit() {
  git -C "$SB/root" add -A &&
    git -C "$SB/root" -c commit.gpgsign=false -c user.name=suite -c user.email=suite@example.invalid commit -q -m sandbox ||
    stop "the sandbox's files could not be committed"
}
# run: the command on the sandbox's root, with the two new names. A root that is no git repository with a commit is no sandbox, and the
# suite ends before the call. Before the call the root is copied to before/, so that a case can ask whether a file holds what it held
# (kept). Standard output goes to a file, for its last line. seen is standard output with standard error behind it, each of its lines
# marked, and is what a failure shows: a script that is not there says so on standard error alone
run() {
  called "$RENAME" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root"
}
# rename_to: the command on the sandbox's root with two new names of the case's own, as run calls it with the usual two
rename_to() { # the new repository, the new namespace
  called "$RENAME" "$1" "$2" "$SB/root"
}
# called: one call, the command and its words as they are given, with all that run's comment says. It is made from the sandbox's own
# directory, which is no repository. The sandbox's root is the call's last word, or the command called is a copy that lies under that
# root and so takes it when no root is given: the suite ends before any other call
called() { # the command and its arguments
  local out
  { [ -n "${SB:-}" ] && [ -d "$SB/root/.git" ] && git -C "$SB/root" rev-parse -q --verify HEAD >/dev/null 2>&1; } ||
    stop "no call of the command without a sandbox's root: '${SB:-}/root' is no git repository with a commit"
  [ "${!#}" = "$SB/root" ] || [[ "$1" == "$SB/root/"* ]] ||
    stop "no call of the command without a sandbox's root: the root is not the call's last word, and the command called does not lie under it"
  rm -rf "$SB/before" && cp -R "$SB/root" "$SB/before" || stop "the sandbox's root could not be copied before the call"
  (cd "$SB" && "$@") >"$SB/stdout" 2>"$SB/stderr"; rc=$?
  out=$(<"$SB/stdout")
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# command_copy: a copy of the command in the root, scripts/rename-catalogue.sh, where a repository holds it. Called from there with no
# root, the command takes the repository it lies in, and that is the sandbox's root
command_copy() {
  mkdir -p "$SB/root/scripts" && cp "$RENAME" "$SB/root/scripts/rename-catalogue.sh" && chmod +x "$SB/root/scripts/rename-catalogue.sh" ||
    stop "the command could not be copied into the sandbox's root"
}
# The checks on the sandbox's files after a run. Each is true or false and prints nothing; one that is false leaves in WHY what it
# found, for the case's FAIL line.
# reads: one line of a file is the text given, byte for byte, its indent too
reads() { # the file under the root, the line's number, the line wanted
  local got; got=$(sed -n "${2}p" "$SB/root/$1" 2>&1)
  [ "$got" = "$3" ] || { WHY="$1 line $2 reads '$got', wanted '$3'"; return 1; }
}
# free_of: the file is there and no line of it holds the text given
free_of() { # the file under the root, the text
  local hit
  [ -f "$SB/root/$1" ] || { WHY="$1 is not there"; return 1; }
  hit=$(grep -nF -- "$2" "$SB/root/$1" | head -n 1)
  [ -z "$hit" ] || { WHY="$1 still holds '$2', first on line ${hit%%:*}: '${hit#*:}'"; return 1; }
}
# parted: where a file parts from what is wanted of it, in words for WHY: the first line that is not the same in both, as it reads and as
# it is wanted. Where one of the two only ends before the other, by a line end or by more, no such line is there, and the words give
# both sizes
parted() { # the file as wanted, the file as it is
  local n; n=$(LC_ALL=C cmp "$1" "$2" 2>/dev/null | sed -n 's/.* line \([0-9][0-9]*\)$/\1/p')
  if [ -n "$n" ]; then printf "line %s reads '%s', wanted '%s'" "$n" "$(sed -n "${n}p" "$2")" "$(sed -n "${n}p" "$1")"
  else printf "it holds %s bytes, wanted %s: one ends where the other goes on" "$(wc -c < "$2")" "$(wc -c < "$1")"; fi
}
# kept: a file holds, byte for byte, what it held before the run
kept() { # the file under the root
  [ -f "$SB/root/$1" ] || { WHY="$1 is not there"; return 1; }
  cmp -s "$SB/before/$1" "$SB/root/$1" || { WHY="$1 does not hold, byte for byte, what it held before the run: $(parted "$SB/before/$1" "$SB/root/$1")"; return 1; }
}
# want: the text a file of the sandbox is wanted to hold after the run, from standard input, laid down beside the root before the run.
# as_wanted: the file is that text and nothing more, byte for byte: a line end the text does not have is a byte too many
want() { # the file's path under the root; the text wanted on standard input
  mkdir -p "$(dirname "$SB/wanted/$1")" && cat > "$SB/wanted/$1"
}
as_wanted() { # the file under the root
  [ -f "$SB/wanted/$1" ] || { WHY="the case laid down no wanted text for $1"; return 1; }
  [ -f "$SB/root/$1" ] || { WHY="$1 is not there"; return 1; }
  cmp -s "$SB/wanted/$1" "$SB/root/$1" || { WHY="$1: $(parted "$SB/wanted/$1" "$SB/root/$1")"; return 1; }
}
# told: standard output holds one line, and no more than one, that starts with 'rename-catalogue: <what>:'. That line starts with
# 'rename-catalogue: <what>: <how many>' and holds the text given. Where it stands is not asked here: a run that wrote ends with its
# closing line, which wrote asks for as the last, so the line stands before it, and a run that left a name behind has no closing line.
# left_as_written: the line about the files the list names: 'rename-catalogue: left as written: <K> file(s)', and it names the list.
# past_events: the line about the addresses of past events the run left: 'rename-catalogue: past events: <P> address(es)', and it names
# the former repository in single quotes. On a run whose repository stays there is no former one: a case then gives the text the line
# is to hold in that name's place, which may be none
told() { # what the line is about, how many with their unit, a text the line holds
  local start="rename-catalogue: $1:" hits line
  hits=$(grep -- "^$start" "$SB/stdout")
  [ -n "$hits" ] || { WHY="standard output holds no line that starts with '$start'"; return 1; }
  [ "$(printf '%s\n' "$hits" | grep -c '')" -eq 1 ] || { WHY="standard output holds more than one line that starts with '$start'"; return 1; }
  line=$hits
  [[ "$line" == "$start $2"* ]] || { WHY="the line '$line' does not start with '$start $2'"; return 1; }
  [[ "$line" == *"$3"* ]] || { WHY="the line '$line' does not hold $3"; return 1; }
}
left_as_written() { told "left as written" "$1 file(s)" "$LIST"; } # the number of tracked files the list names
past_events() { told "past events" "$1 address(es)" "${2-'$REPOSITORY'}"; } # the number of addresses left; then the text held, where it is not the usual one
# owners_told: standard output holds one line, and no more than one, that starts with 'rename-catalogue: code owners: ' and holds the
# path given in single quotes. That line holds the former owner's handle in single quotes, '@acme', and '<n> line(s)' with no digit
# before <n>, and says with the words 'left as written' and 'person' that the file is left and that who reviews is a person's to set.
# owners_lines: how many lines of standard output start with 'rename-catalogue: code owners', one for each code owners file that
# holds a handle of the former owner, and none where there is no such file or the owner stays
owners_told() { # the code owners file under the root, the number of its lines that hold a handle of the former owner
  local start="rename-catalogue: code owners: " handle="'@${REPOSITORY%%/*}'" hits line word
  hits=$(grep -- "^$start" "$SB/stdout" | grep -F -- "'$1'")
  [ -n "$hits" ] || { WHY="standard output holds no line that starts with '$start' and holds '$1' in single quotes"; return 1; }
  [ "$(printf '%s\n' "$hits" | grep -c '')" -eq 1 ] || { WHY="standard output holds more than one line that starts with '$start' and holds '$1' in single quotes"; return 1; }
  line=$hits
  [[ "$line" == *"$handle"* ]] || { WHY="the line '$line' does not hold the former owner's handle, $handle, in single quotes"; return 1; }
  grep -qE "(^|[^0-9])$2 line\(s\)" <<<"$line" || { WHY="the line '$line' does not hold '$2 line(s)', the number of the file's lines that hold a handle of the former owner"; return 1; }
  for word in "left as written" "person"; do
    [[ "$line" == *"$word"* ]] || { WHY="the line '$line' does not hold '$word'"; return 1; }
  done
}
owners_lines() { # the number of such lines wanted
  local n; n=$(grep -c '^rename-catalogue: code owners' "$SB/stdout")
  [ "$n" -eq "$1" ] || { WHY="standard output holds $n line(s) that start with 'rename-catalogue: code owners', wanted $1"; return 1; }
}
# removed_told: standard output holds one line, and no more than one, that starts with 'rename-catalogue: removed list', and it is
# byte for byte the line the header states, with <R> the number given and the former namespace in single quotes.
# removed_lines: how many lines of standard output start with 'rename-catalogue: removed list', none where no entry is left
removed_told() { # the number of entries of the removed list the run left
  local want="rename-catalogue: removed list: $1 repository(ies) under 'removed' in 'catalogue-policy.yaml' left as written, each published under the former registry namespace '$NAMESPACE' (Req 7.19)" hits
  hits=$(grep -- '^rename-catalogue: removed list' "$SB/stdout")
  [ -n "$hits" ] || { WHY="standard output holds no line that starts with 'rename-catalogue: removed list', wanted '$want'"; return 1; }
  [ "$hits" = "$want" ] || { WHY="standard output says of the removed list '$hits', wanted the one line '$want'"; return 1; }
}
removed_lines() { # the number of such lines wanted
  local n; n=$(grep -c '^rename-catalogue: removed list' "$SB/stdout")
  [ "$n" -eq "$1" ] || { WHY="standard output holds $n line(s) that start with 'rename-catalogue: removed list', wanted $1"; return 1; }
}
# ends_with: the run's exit code is the one given. clean: git status of the root reports nothing, no change and no file git does not track
ends_with() { # the exit code wanted
  [ "$rc" -eq "$1" ] || { WHY="the run ended with $rc, wanted $1"; return 1; }
}
clean() {
  local status; status=$(git -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
  [ -z "$status" ] || { WHY="git status of the root is not empty: $(head -n 1 <<<"$status")"; return 1; }
}
# named: standard error holds one line, and no more than one, that starts with '::error file=<path>,line=<n>::rename-catalogue: '. That
# line holds in single quotes the former name the place left behind belongs to, and cites Req 7.20
named() { # the file under the root, the line's number, the former name
  local start="::error file=$1,line=$2::rename-catalogue: " hits
  hits=$(START="$start" awk 'index($0, ENVIRON["START"]) == 1' "$SB/stderr")
  [ -n "$hits" ] || { WHY="standard error holds no line that starts with '$start'"; return 1; }
  [ "$(printf '%s\n' "$hits" | grep -c '')" -eq 1 ] || { WHY="standard error names $1 line $2 more than once"; return 1; }
  [[ "$hits" == *"'$3'"* ]] || { WHY="the line '$hits' does not hold '$3' in single quotes"; return 1; }
  [[ "$hits" == *"Req 7.20"* ]] || { WHY="the line '$hits' does not cite 'Req 7.20'"; return 1; }
}
# left_behind: the shape of a run that left a name behind, the sandbox as the case left it: exit 1; standard error names <L> lines by
# file and line and no more, so that, with each of them asked for by named, the lines named are those and no other; the last line of
# standard error starts with '::error::rename-catalogue: <L> line(s) still', holds '<N> file(s)' with no digit before <N>, and cites
# Req 7.20, and no other line starts with '::error::'; standard output holds no line that starts with 'rename-catalogue: wrote'
# ended_behind says whether the run has that shape, true or false as the checks on the files do, and left_behind is a case's last word
# on it: ok where it has, FAIL with what was found where it has not
ended_behind() { # the number of lines named, the number of files the run wrote
  local start="::error::rename-catalogue: $1 line(s) still" last lines closing
  lines=$(grep -c '^::error file=' "$SB/stderr")
  last=$(tail -n 1 "$SB/stderr")
  closing=$(grep -m 1 '^rename-catalogue: wrote' "$SB/stdout")
  [ "$lines" -eq "$1" ] || { WHY="standard error names $lines line(s) by file and line, wanted $1 and no other"; return 1; }
  [[ "$last" == "$start"* ]] || { WHY="standard error does not end with a line that starts with '$start'"; return 1; }
  grep -qE "(^|[^0-9])$2 file\(s\)" <<<"$last" || { WHY="the last line of standard error does not hold '$2 file(s)', the number of files the run wrote"; return 1; }
  [[ "$last" == *"Req 7.20"* ]] || { WHY="the last line of standard error does not cite 'Req 7.20'"; return 1; }
  [ "$(grep -c '^::error::' "$SB/stderr")" -eq 1 ] || { WHY="standard error holds more than one line that starts with '::error::'"; return 1; }
  [ -z "$closing" ] || { WHY="standard output holds a closing line beside a name left behind: '$closing'"; return 1; }
  ends_with 1
}
left_behind() { # name, the number of lines named, the number of files the run wrote
  if ended_behind "$2" "$3"; then pass "$1"; else fail "$1" "exit=$rc; $WHY" "$seen"; fi
}
# wrote: the shape of a run that wrote, the sandbox as the case left it: exit 0, the last line of standard output starting with
# 'rename-catalogue: wrote <N> file(s)' and holding the two former and the two new names and Req 7.19, and no ::error line on either
# stream. The single quotes are part of the needles: the new namespace alone stands in every line the run wrote, and a line that prints a
# definition's image holds it without naming it. And they hold the repository to its own text, the owner and the repository: the declared
# address in quotes ends with that text and does not begin with it, so it is no line that names the repository
# ended_written says whether the run has that shape, true or false as the checks on the files do, and wrote is a case's last word on
# it: ok where it has, FAIL with what was found where it has not
ended_written() { # the number of files the run changed; then, where they are not the usual four, the four names the closing line holds
  local start="rename-catalogue: wrote $1 file(s)" last n
  shift; [ $# -gt 0 ] || set -- "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE" "$NEW_NAMESPACE"
  last=$(tail -n 1 "$SB/stdout")
  [[ "$last" == "$start"* ]] || { WHY="standard output does not end with a line that starts with '$start'"; return 1; }
  for n in "$@"; do
    [[ "$last" == *"'$n'"* ]] || { WHY="the last line of standard output does not hold '$n' in single quotes"; return 1; }
  done
  [[ "$last" == *"Req 7.19"* ]] || { WHY="the last line of standard output does not cite 'Req 7.19'"; return 1; }
  ! grep -qF -- "::error" <<<"$seen" || { WHY="an ::error line beside a run that wrote"; return 1; }
  [ "$rc" -eq 0 ] || { WHY="the run ended with $rc, wanted 0"; return 1; }
}
wrote() { # name, the number of files the run changed
  if ended_written "$2"; then pass "$1"; else fail "$1" "exit=$rc; $WHY" "$seen"; fi
}
# refused: the shape of a refusal: exit 2; standard output empty; standard error one line and no more, which starts with
# '::error::rename-catalogue: ' and holds every text given, the words for the reason; and the root untouched.
# untouched: no file under the root is other than before the run, tracked or not, none is gone and none is new, and git status reads
# as it read before: what was staged is staged still, and what was changed and not staged is so still
refused() { # the texts the line of standard error holds
  local line n
  [ "$rc" -eq 2 ] || { WHY="the run ended with $rc, wanted 2"; return 1; }
  [ ! -s "$SB/stdout" ] || { WHY="standard output is not empty beside a refusal"; return 1; }
  n=$(grep -c '' "$SB/stderr")
  [ "$n" -eq 1 ] || { WHY="standard error holds $n line(s), wanted one"; return 1; }
  line=$(<"$SB/stderr")
  [[ "$line" == "::error::rename-catalogue: "* ]] || { WHY="the line of standard error does not start with '::error::rename-catalogue: '"; return 1; }
  for n in "$@"; do
    [[ "$line" == *"$n"* ]] || { WHY="the line of standard error does not hold $n"; return 1; }
  done
  untouched
}
untouched() {
  local other
  other=$(diff -r -q -x .git "$SB/before" "$SB/root" 2>&1 | head -n 1)
  [ -z "$other" ] || { WHY="the root is not as it was before the run: ${other//$SB\//}"; return 1; }
  [ "$(git -C "$SB/before" status --porcelain --untracked-files=all 2>&1)" = "$(git -C "$SB/root" status --porcelain --untracked-files=all 2>&1)" ] ||
    { WHY="git status of the root does not read as it read before the run"; return 1; }
}

# 1: the registry namespace written plain is rewritten in every tracked file, and a file git does not track is not written (Req 7.19).
# plain is the namespace with its host, as the policy file declares it: the policy file's control digest holds it so, and a definition's
# image: line. Beside its list the sandbox tracks two files, the policy file and alpha's definition, and both hold it: the run writes 2.
# the policy file's registry line is where the command reads the former namespace, and it is written too: left as it was, the copy would
# go on declaring the former one. Lines 7 and 26 are the lines of that file that hold it, so after the run no line does.
# image/draft/image.yaml is written after the commit and never added: a definition begun as a copy of alpha's, with alpha's image: line.
# A command that walks the directories under the root, or takes every image/*/image.yaml, writes it too and counts 3 files
name="the namespace written plain is rewritten in every tracked file, and an untracked file is not written: exit 0, the policy file's registry line and control digest and alpha's image: line under the new namespace, no line of the policy file under the former one, the untracked definition byte for byte as it was, a closing line that starts with wrote 2 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
fresh; policy; definition alpha; commit
put image/draft/image.yaml <<EOF
# a definition begun as a copy of alpha's and never added to git
name: draft
image: $NAMESPACE/alpha
EOF
run
if ! { reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
       reads catalogue-policy.yaml 26 "  control: $NEW_NAMESPACE/alpha@$DIGEST" &&
       free_of catalogue-policy.yaml "$NAMESPACE" &&
       reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
       kept image/draft/image.yaml; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 2; fi

# 2: the repository is rewritten in every tracked file, in an address, in a Go module path and bare, and a tracked file that holds neither
# name is not written and not counted (Req 7.19).
# the policy file declares the former repository as an address, https://github.com/acme/catalogue, so the name itself is acme/catalogue,
# and that text is what stands in all three spellings.
# in an address: the two signer identities, the builder identity and the declared source repository of the policy file, lines 12, 15, 20
# and 22, and alpha's source annotation, line 10 of its definition. The declaring line is written too: left as it was, the copy would go
# on declaring the former repository. Those four are the lines of the policy file that hold it, so after the run no line does.
# in a Go module path: the module line of test/go.mod and an import in test/e2e/suite_test.go. No scheme stands before github.com there,
# so a command that writes the address alone, https:// and all, leaves both.
# bare: the "source" of the ruleset export, the owner and the repository with a quote on either side. A command that looks for
# github.com/ before the name leaves it.
# beside its list the sandbox tracks six files and five of them hold a name. LICENSE holds neither: it keeps every byte, and the closing
# line says 5
# files. A command that counts the files git tracks, or the files it opened, says 6
name="the repository is rewritten in every tracked file, in an address, in a Go module path and bare, and a tracked file that holds neither name is not written and not counted: exit 0, the policy file's two signer identities, builder identity and source repository and alpha's source annotation under the new repository's address, no line of the policy file under the former repository, the module line and an import under the new module path, the ruleset's source the new repository, LICENSE byte for byte as it was, a closing line that starts with wrote 5 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
fresh; policy; definition alpha; go_module; ruleset; licence; commit
run
if ! { reads catalogue-policy.yaml 12 "      identity: $NEW_SOURCE/.github/workflows/build.yml@refs/heads/main" &&
       reads catalogue-policy.yaml 15 "      identity: $NEW_SOURCE/.github/workflows/rescan.yml@refs/heads/main" &&
       reads catalogue-policy.yaml 20 "      builder_identity: $NEW_SOURCE/.github/workflows/build.yml@refs/heads/main" &&
       reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
       free_of catalogue-policy.yaml "$REPOSITORY" &&
       reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $NEW_SOURCE" &&
       reads test/go.mod 1 "module github.com/$NEW_REPOSITORY/test" &&
       reads test/e2e/suite_test.go 9 "$TAB\"github.com/$NEW_REPOSITORY/test/harness\"" &&
       reads .github/rulesets/main.json 5 "  \"source\": \"$NEW_REPOSITORY\"," &&
       kept LICENSE; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 5; fi

# 3: the namespace inside a regular expression is rewritten behind its escaped host, with one backslash and with two (Req 7.19).
# a regular expression that matches the namespace writes the dot of ghcr.io escaped, so the text ghcr.io/acme/dhc does not stand there, and
# a command that replaces that text alone leaves the line. How many backslashes stand before the dot is the file's matter: a JSON5 string
# writes two for one, renovate.json5 line 9, and a shell script writes one, scripts/check.sh line 3.
# both namespaces are on ghcr.io, so nothing of the host is written: each line keeps every byte up to the first slash, its backslashes
# too, and the path behind it becomes the new one. A command that writes the new namespace whole where the escaped one stood puts a plain
# dot where an escaped one was, and one that reads the JSON5 string and writes it again moves the backslashes.
# renovate.json5 holds the namespace plain too, on line 26, so that file is written either way and line 9 alone says whether the escaped
# spelling was seen. scripts/check.sh holds it escaped and in no other way, so that file is written, and counted, for the escaped
# spelling alone: beside its list the sandbox tracks three files and the run writes 3.
# line 17 of renovate.json5 holds the path with no host before it, and that spelling is case 4's. So of that file this case asks that no
# line holds the path behind its host any more: io/acme/dhc, the text every spelling with a host holds.
# the two lines wanted stand in quoted here-documents, as their files do: in double quotes the shell would take a backslash of each pair
name="the namespace inside a regular expression is rewritten behind its escaped host, with one backslash and with two: exit 0, the matchStrings line of renovate.json5 and the grep line of scripts/check.sh under the new namespace with every backslash as it was, the plain line of renovate.json5 under the new namespace, no line of renovate.json5 with the path behind its host and no line of scripts/check.sh with acme/dhc, a closing line that starts with wrote 3 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
IFS= read -r in_json5 <<'EOF'
        "repository:\\s*(?<depName>ghcr\\.io/globex/hardened/[^\\s\"']+)\\s*\\n\\s*tag:\\s*\"?(?<currentValue>[^\\s\"'@]+)\"?\\s*\\n\\s*digest:\\s*\"?(?<currentDigest>sha256:[a-f0-9]{64})",
EOF
IFS= read -r in_shell <<'EOF'
grep -E '^ghcr\.io/globex/hardened/[a-z0-9-]+$' "$1"
EOF
fresh; policy; renovate; grep_script; commit
run
if ! { reads renovate.json5 9 "$in_json5" &&
       reads scripts/check.sh 3 "$in_shell" &&
       reads renovate.json5 26 "      matchPackageNames: [\"$NEW_NAMESPACE/**\"]," &&
       free_of renovate.json5 "$BEHIND_HOST" &&
       free_of scripts/check.sh "$NAMESPACE_PATH"; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 3; fi

# 4: the namespace without its host is rewritten, where a file gives the host and the path apart (Req 7.19).
# a Helm values file gives an image as a registry and a repository on two keys, so the namespace's path stands there with no host before
# it: chart/alpha/values.yaml line 4, repository: acme/dhc/alpha, with registry: ghcr.io on line 3. A command that looks for the path
# behind its host alone leaves line 4, and the chart goes on deploying from the former namespace.
# line 3 holds the host and nothing of the path: both namespaces are on ghcr.io, so that line keeps every byte.
# renovate.json5 line 17 is the pattern that reads such a pair: the host is whatever its first group matches, and the path stands behind
# (?<repository with no host before it. That file holds the namespace behind its host too, on lines 9 and 26, so it is written either way
# and line 17 alone says whether the path alone was seen. chart/alpha/values.yaml holds the path in no other way, so that file is
# written, and counted, for this spelling alone: beside its list the sandbox tracks three files and the run writes 3.
# the wanted line of renovate.json5 stands in a quoted here-document, as in case 3
name="the namespace without its host is rewritten where a file gives the host and the path apart: exit 0, the repository line of chart/alpha/values.yaml under the new path and its registry line as it was, the registry and repository pattern of renovate.json5 under the new path with every backslash as it was, no line of either file with acme/dhc, a closing line that starts with wrote 3 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
IFS= read -r in_pattern <<'EOF'
        "registry:\\s*\"?(?<registry>[^\\s\"']+)\"?\\s*\\n\\s*repository:\\s*\"?(?<repository>globex/hardened/[^\\s\"']+)\"?\\s*\\n\\s*tag:\\s*\"?(?<currentValue>[^\\s\"'@]+)@(?<currentDigest>sha256:[a-f0-9]{64})",
EOF
fresh; policy; renovate; values alpha; commit
run
if ! { reads chart/alpha/values.yaml 4 "  repository: $NEW_NAMESPACE_PATH/alpha" &&
       reads chart/alpha/values.yaml 3 "  registry: $NAMESPACE_HOST" &&
       reads renovate.json5 17 "$in_pattern" &&
       free_of chart/alpha/values.yaml "$NAMESPACE_PATH" &&
       free_of renovate.json5 "$NAMESPACE_PATH"; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 3; fi

# 5: the namespace percent-encoded is rewritten, each slash staying %2F (Req 7.19).
# a package URL gives an image's registry and path as one value, repository_url, in which a slash is written %2F. A VEX statement names
# its product so, and neither the namespace nor its path stands there as text: a command that looks for acme/dhc leaves the line, and the
# statement goes on speaking for an image under the former namespace.
# both product lines of the statement file, lines 11 and 22, the same image at two versions: the host and the %2F behind it stay as they
# stood, the path comes to be globex%2Fhardened, and the %2F and the image's name behind it stay too.
# line 4 names the file's author and holds no name of the catalogue: it keeps every byte.
# the file holds the namespace in no other way, so it is written, and counted, for this spelling alone: beside its list the sandbox tracks
# two files, the policy file and the statement file, and the run writes 2
name="the namespace percent-encoded is rewritten, each slash staying %2F: exit 0, both product lines of the VEX statement file under the new namespace's path with the host and every %2F as they were, no line of the file with acme%2Fdhc, the author's line as it was, a closing line that starts with wrote 2 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
statements=triage/vex/CVE-2026-0001.openvex.json
fresh; policy; vex; commit
run
if ! { reads "$statements" 11 "          \"@id\": \"pkg:oci/alpha@1.2.3-alpine3.23?repository_url=$NEW_ENCODED%2Falpha\"," &&
       reads "$statements" 22 "          \"@id\": \"pkg:oci/alpha@1.2.4-alpine3.23?repository_url=$NEW_ENCODED%2Falpha\"," &&
       free_of "$statements" "$ENCODED_PATH" &&
       reads "$statements" 4 "  \"author\": \"catalogue triage (a person)\","; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 2; fi

# 6: the repository in the address of its pages is rewritten, the owner before the host's rest and the name behind the slash (Req 7.19).
# GitHub serves a repository's pages at https://<owner>.github.io/<repository>/. The owner and the repository's name stand apart there,
# with .github.io/ between them, so the text acme/catalogue does not stand there: a command that looks for that text leaves the address,
# and a reader of the copy's README is sent to the former repository's site.
# README.md line 4 holds the address in running text, words before it and a full stop and words behind it. The line is asserted whole, so
# nothing but the owner and the name moves: the scheme, the host's rest, both slashes and the full stop behind the last one stay.
# line 7 holds the repository in an address of github.com, which the command writes already. So the file is written either way, and
# line 4 alone says whether the address of the pages was seen: beside its list the sandbox tracks two files, the policy file and the
# README, and the run writes 2
name="the repository in the address of its pages is rewritten, the owner before the host's rest and the name behind the slash: exit 0, the README's line with the address of the pages under the new owner and the new name and every other byte as it was, its line with the issues address under the new repository, no line of the file with acme.github.io, a closing line that starts with wrote 2 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
fresh; policy; readme; commit
run
if ! { reads README.md 4 "rescan and published at $NEW_PAGES. An index lists every" &&
       reads README.md 7 "A fault in an image is reported at $NEW_SOURCE/issues with" &&
       free_of README.md "$PAGES_HOST"; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 2; fi

# 7: a former name is written only where it stands as a whole name, and a name that is not the catalogue's is left (Req 7.19).
# the former names are short texts, and other names hold them: another namespace of the same owner (ghcr.io/acme/dhc-other), a fork
# (acme/catalogue-fork), another owner whose name ends with the former owner's (team-acme/dhc). A command that writes a former text
# wherever its bytes stand renames those too, and the copy then points at namespaces and repositories that are not its own.
# docs/names-left.md holds one such name on each line from 2 on, and the whole file keeps every byte. It is asked first, so a name that
# was written and was to be left is the first thing a failure names. Lines 8 to 13 hold the owner and no former text: they hold against
# a command that writes the owner wherever it stands, and a command that looks for the four former texts does not fail on them.
# docs/names-written.md holds the catalogue's names with what a text puts behind them: the full stop of a sentence, a closing bracket,
# a backtick, a comma, a colon, and behind the namespace a slash with a tag, a digest or a glob. A command that takes every dot for the
# start of a longer name leaves lines 2 and 3. Line 11 is a clone address: .git behind the repository is no longer name, and it stays.
# docs/namespace.txt is the namespace with nothing behind it, no line end: a command that needs a character behind the name to judge
# it finds none there.
# beside its list the sandbox tracks four files and the run writes 3: docs/names-left.md is not written and not counted
name="a former name is written only where it stands as a whole name, and a name that is not the catalogue's is left: exit 0, docs/names-left.md byte for byte as it was (longer names in every spelling, other repositories and pages of the same owner, the owner's word alone, other owners), docs/names-written.md under the new names before a full stop, a bracket, a backtick, a comma, a colon, a tag, a digest and a glob and in a clone address with .git kept, docs/namespace.txt the new namespace with no line end behind it, a closing line that starts with wrote 3 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
fresh; policy; names_left; names_written; namespace_file; commit
want docs/names-written.md <<'EOF'
# Names of the catalogue, whatever stands around them
Images are published under ghcr.io/globex/hardened.
The source lies in globex/images. It is public.
A fault is reported there (see globex/images).
The repository is `globex/images` on GitHub.
Both names, globex/images, and the namespace, are declared in one file.
Rulesets of globex/images: main.
An image by its tag: ghcr.io/globex/hardened/alpha:1.2.3
An image by its digest: ghcr.io/globex/hardened/alpha@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
Every image: ghcr.io/globex/hardened/**
git clone https://github.com/globex/images.git
EOF
printf '%s' "$NEW_NAMESPACE" | want docs/namespace.txt
run
if ! { kept docs/names-left.md &&
       as_wanted docs/names-written.md &&
       as_wanted docs/namespace.txt; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 3; fi

# 8: a file the list names keeps every byte, and a file whose path only comes near an entry is written (Req 7.19).
# a repository holds records of past events, a triage log, research notes, and its tests' own fixtures. They name the repository and
# the namespace as they were on their day, and a rename that writes them makes a record say what did not happen. The list names them,
# each with its reason, and the command leaves what the list names.
# the sandbox holds the list with its three kinds of entry, and one fixed text, both former names in it, at paths the list names and at
# paths that only come near an entry. Left, asked first: triage/LOG.md (the file entry), data/note.md and data/research/2026/note.md
# (the directory entry, directly under it and two levels down), scripts/check_test.sh (the pattern). Written, each a near miss of one
# entry: triage/LOG.md.txt (a file entry is the whole path, not its start), database/note.md (a directory entry is a directory, not the
# start of a name), scripts/deep/check_test.sh (the star crosses no slash), scripts/check.sh (the pattern's ending is asked for too).
# the list names 4 tracked files with its 3 entries, so a count of the entries is not <K>. data/research/2026/draft.md is written after
# the commit: git does not track it, it stands under data/, and it is no file of the 4.
# the sandbox tracks ten files and the run writes 5: the policy file and the four near misses. The list holds no name and is not written
name="a file the list names keeps every byte, by its whole path, under a directory at any depth and by a pattern whose star crosses no slash, and a file whose path only comes near an entry is written: exit 0, triage/LOG.md, data/note.md, data/research/2026/note.md and scripts/check_test.sh byte for byte as they were, both former names in them, triage/LOG.md.txt, database/note.md, scripts/deep/check_test.sh and scripts/check.sh under the new names, the list byte for byte as it was, an untracked file under data/ as it was, one line that starts with left as written: 4 file(s) and names the list, a closing line that starts with wrote 5 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
IFS= read -r check_line <<'EOF'
grep -E '^ghcr\.io/globex/hardened/[a-z0-9-]+$' "$1"
EOF
fresh; policy
leave_list triage/LOG.md       "the dated record of what happened in this repository" \
           data/               "research notes, each a record of its day" \
           'scripts/*_test.sh' "a suite states its own values and reads no file of the tree"
record triage/LOG.md; record data/note.md; record data/research/2026/note.md; small_suite scripts/check_test.sh
record triage/LOG.md.txt; record database/note.md; small_suite scripts/deep/check_test.sh; grep_script
commit
record data/research/2026/draft.md
run
if ! { kept triage/LOG.md &&
       kept data/note.md &&
       kept data/research/2026/note.md &&
       kept scripts/check_test.sh &&
       reads triage/LOG.md.txt 4 "anew from the source at $NEW_SOURCE and pushed." &&
       reads database/note.md 3 "The rescan found CVE-2026-0001 in $NEW_NAMESPACE/alpha. The image was built" &&
       reads scripts/deep/check_test.sh 3 "REPOSITORY=$NEW_REPOSITORY" &&
       reads scripts/check.sh 3 "$check_line" &&
       kept "$LIST" &&
       kept data/research/2026/draft.md &&
       left_as_written 4; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 5; fi

# 9: the address of a past event keeps the former repository, in a file the command writes (Req 7.19).
# a run, a pull request, an issue, a commit, an advisory: each happened in the former repository and has its number there. The copy has
# no run 7001234567 and no issue 186, so an address of one that is written to the copy's name leads nowhere, or to another thing that
# bears the same number in the copy one day. What is no one event is the copy's own and is written: where to report a fault, the list
# of runs, a template that a reader fills in.
# SECURITY.md holds an address a line. Lines 1 to 8 are addresses of past events and keep every byte, and they stand first, so a past
# event that was written is the first thing a failure names. Line 7 holds two addresses: the issue's stays and the list's is written,
# so a command that leaves a whole line for one event's sake fails there. Lines 9 to 21 are written. Each comes near one kind of
# event: no digit behind /issues/ or /actions/runs/, /pulls and /commits/ for /pull/ and /commit/, no /GHSA- behind the advisories. Of
# the commits, eight and seven hex digits make an address (lines 5 and 8), five and six make none (lines 20 and 21).
# the run leaves 8 addresses: one each on lines 1 to 8. The issue of line 4 stands on line 7 again and is counted in both places.
# beside its list the sandbox tracks two files and the run writes 2: SECURITY.md is written for its lines 7 and 9 to 21
name="the address of a past event keeps the former repository in a file the command writes, and an address that names no one event is written: exit 0, SECURITY.md lines 1 to 8 byte for byte as they were (a run, a run's attempt, a pull request, an issue, a commit by eight and by seven hex digits, an advisory), line 7 with the list of issues behind the issue under the new name, lines 9 to 21 under the new name (lists, a form, a query, a format, a template, a workflow, a file, /commit/ with five and with six hex digits), one line that starts with past events: 8 address(es) and holds the former repository in single quotes, a closing line that starts with wrote 2 file(s) and holds the four names in single quotes and Req 7.19, no ::error line"
fresh; policy; security; commit
want SECURITY.md <<'EOF'
The image was first signed by the run https://github.com/acme/catalogue/actions/runs/7001234567
and signed anew by https://github.com/acme/catalogue/actions/runs/7001234567/attempts/2 after a time-out.
The policy came with https://github.com/acme/catalogue/pull/605 and the leak was
reported in https://github.com/acme/catalogue/issues/186 and closed by
https://github.com/acme/catalogue/commit/c45ec15e on the same day. The advisory is
[GHSA-mxcv-w9jx-vj6j](https://github.com/acme/catalogue/security/advisories/GHSA-mxcv-w9jx-vj6j),
see https://github.com/acme/catalogue/issues/186, filed at https://github.com/globex/images/issues
The first signed build is https://github.com/acme/catalogue/commit/c45ec15 in the history.
A fault is reported at https://github.com/globex/images/issues and
a new report is opened at https://github.com/globex/images/issues/new, while
https://github.com/globex/images/issues?q=label%3Astatus lists the open ones.
The status page links an issue by the format https://github.com/globex/images/issues/%d and
an attempt of a run by its address (`https://github.com/globex/images/actions/runs/<run id>/attempts/<n>`).
Every run is listed under https://github.com/globex/images/actions/runs/ and
the build is https://github.com/globex/images/actions/workflows/build.yml there.
Open pull requests: https://github.com/globex/images/pulls
The history: https://github.com/globex/images/commits/main
Every advisory: https://github.com/globex/images/security/advisories
The triage log: https://github.com/globex/images/blob/main/triage/LOG.md
Too short for a commit: https://github.com/globex/images/commit/abc12
One digit too short: https://github.com/globex/images/commit/abc123
EOF
run
if ! { as_wanted SECURITY.md &&
       past_events 8; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 2; fi

# 10: a former name left behind fails the run, and the run names it by file and line (Req 7.20).
# the command writes a name in the spellings it knows. A file may hold the name in another: the slash escaped another way, capitals. The
# command does not write there, for it cannot know what such a text is read by, and a copy that still names the former repository in
# one file is not renamed. So the run fails and says where, by file and line, and a person writes those lines.
# four lines hold a name left behind, two in each of two files. sbom/alpha.json: line 3, the repository with each slash behind a
# backslash, and line 6, the namespace with its slash escaped twice. docs/notes.md: line 3, the repository in capitals, in two places
# and named once, and line 6, the namespace with the small f in its escapes. On lines 6 the escape stands directly before the name, as
# a package address has it behind the host.
# the same two files hold the names in spellings the command writes, and they are written all the same: what the run can write it
# writes, and the policy file declares the new names at its end, so a second run reads them there.
# what must not be named stands beside them: the address of a past event (notes line 7), longer names (line 8), the owner and the
# repository's name with a word between (line 9), another repository of the owner (sbom line 7), the owner's handle in CODEOWNERS,
# and test/fixtures/purl.txt, which the list names and which holds the very text of notes line 6.
# the checks ask first for the four lines by file and line, so the first of them that standard error does not name is what a failure
# says. The run tracks six files and writes 3: the policy file and the two files with their written spellings
name="a former name left behind fails the run by file and line, and what the command can write is written all the same: exit 1, standard error names sbom/alpha.json lines 3 and 6 and docs/notes.md lines 3 and 6 and no other line (a slash behind a backslash, a slash escaped twice, capitals in two places of one line, the escape with the small f), each with the former name it belongs to in single quotes and Req 7.20, a last line of standard error that starts with ::error::rename-catalogue: 4 line(s) still and holds 3 file(s) and Req 7.20, both files and the policy file under the new names in every spelling the command writes, not named and byte for byte as they were the address of a past event, longer names, the parts with a word between, another repository of the owner, CODEOWNERS and the file the list names, one line left as written: 1 file(s), one line past events: 1 address(es), no closing line on standard output"
fresh; policy
leave_list test/fixtures/purl.txt "a fixture of the tests, a package address as an older tool wrote it"
sbom; notes; codeowners; old_purl test/fixtures/purl.txt
commit
want sbom/alpha.json <<'EOF'
{
  "name": "alpha",
  "source": "https:\/\/github.com\/acme\/catalogue",
  "homepage": "https://github.com/globex/images",
  "purl": "pkg:oci/alpha@1.2.3?repository_url=ghcr.io%2Fglobex%2Fhardened%2Falpha",
  "scan": "https://scan.example/report?purl=pkg%3Aoci%2Falpha%401.2.3%3Frepository_url%3Dghcr.io%252Facme%252Fdhc%252Falpha",
  "upstream": "https://github.com/acme/hardened-app"
}
EOF
want docs/notes.md <<EOF
# Notes on the names

The mirror was set up as https://github.com/Acme/Catalogue, in capitals, and some tools print ACME/CATALOGUE.
The source lies in https://github.com/globex/images and
the images lie under ghcr.io/globex/hardened.
An older scanner wrote pkg:oci/alpha@1.2.3?repository_url=ghcr.io${LOW}acme${LOW}dhc${LOW}alpha for the first image.
The first build was the run https://github.com/acme/catalogue/actions/runs/7001234567 there.
Not this catalogue's: https://github.com/acme/catalogue-two and ghcr.io/acme/dhc-other/alpha.
The policy file gives the parts apart, owner: acme, repository: catalogue.
EOF
run
if ! { named sbom/alpha.json 3 "$REPOSITORY" &&
       named sbom/alpha.json 6 "$NAMESPACE" &&
       named docs/notes.md 3 "$REPOSITORY" &&
       named docs/notes.md 6 "$NAMESPACE" &&
       as_wanted sbom/alpha.json &&
       as_wanted docs/notes.md &&
       reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
       reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
       kept CODEOWNERS &&
       kept test/fixtures/purl.txt &&
       kept "$LIST" &&
       left_as_written 1 &&
       past_events 1; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else left_behind "$name" 4 3; fi

# 11: a root the command cannot rename safely is refused before anything is written (Req 7.19).
# the command writes into a work tree, and git is its undo: git restore . takes a run back whole. That holds only where no change
# stood in the tree before the run, for git restore takes such a change away with the run's. So a root in which a tracked file has a
# change that is not committed is refused, staged or not, and a file git does not track is no obstacle.
# the policy file and the list are what the command goes by: the names it looks for and the files it leaves. Each is to be a file
# git tracks, and one that is missing, or does not say what the command reads from it, is refused and not read as saying nothing: a
# run without the list would write every record of a past event.
# every probe has a root of its own that the command would rename but for the one thing the probe is about: it holds the policy file
# and alpha's definition, and both hold a name. A refusal is the same for every reason: exit 2, nothing on standard output, one line
# on standard error, and the root with its git status as before the run. The probes stand in the order of the reasons, and the first
# that does not hold is the one a failure names, with its exit code first.
# probes 3 and 7 are controls and end with 0: a file git does not track beside a clean tree, and the list with no entry. The run
# writes 2 files there, the policy file and the definition
name="a root the command cannot rename safely is refused before anything is written: exit 2, standard output empty, standard error one line that starts with ::error::rename-catalogue: and says why, no file other than before and git status as before, for a tracked file with a change that is not committed (one file named, three counted, one staged), for a policy file git does not track (on disk, absent), without verification.registry or without a source_repository on github.com, and for a list git does not track (absent, on disk), that is no YAML, has no leave list, or has an entry without a path or without a reason; exit 0 and the tree renamed where a file git does not track lies beside a clean tree and where the list has no entry, with left as written: 0 file(s)"
PROBE=""
refusals() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  PROBE="1a, a tracked file with a change that is not committed"
  fresh; policy; definition alpha; commit
  change image/alpha/image.yaml
  run; refused "'image/alpha/image.yaml'" || return 1

  PROBE="1b, three tracked files with a change: one changed, one gone from the tree, one changed and staged"
  fresh; policy; definition alpha; licence; commit
  change image/alpha/image.yaml; rm -f "$SB/root/LICENSE"; change catalogue-policy.yaml; stage catalogue-policy.yaml
  run; refused "3 file(s)" || return 1

  PROBE="2, a tracked file with a change that is staged and not committed"
  fresh; policy; definition alpha; commit
  change image/alpha/image.yaml; stage image/alpha/image.yaml
  run; refused "'image/alpha/image.yaml'" || return 1

  PROBE="3, the control of 1 and 2: a file git does not track beside a clean tree"
  fresh; policy; definition alpha; commit
  definition draft
  run; { reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" && kept image/draft/image.yaml && ended_written 2; } || return 1

  PROBE="4a, the policy file on disk and not tracked"
  fresh; definition alpha; commit
  policy
  run; refused "'catalogue-policy.yaml'" || return 1

  PROBE="4b, no policy file"
  fresh; definition alpha; commit
  run; refused "'catalogue-policy.yaml'" || return 1

  PROBE="5a, a policy file that declares no verification.registry"
  fresh; policy; strike catalogue-policy.yaml 7; definition alpha; commit
  run; refused "'catalogue-policy.yaml'" "verification.registry" || return 1

  PROBE="5b, a policy file that declares no source_repository"
  fresh; policy; strike catalogue-policy.yaml 22; definition alpha; commit
  run; refused "'catalogue-policy.yaml'" "source_repository" || return 1

  PROBE="5c, a policy file whose source_repository does not start with https://github.com/"
  fresh; policy; reline catalogue-policy.yaml 22 "      source_repository: https://gitlab.example/$REPOSITORY"; definition alpha; commit
  run; refused "'catalogue-policy.yaml'" "source_repository" || return 1

  PROBE="6a, no list"
  fresh; rm -f "$SB/root/$LIST"; policy; definition alpha; commit
  run; refused "'$LIST'" || return 1

  PROBE="6b, the list on disk and not tracked"
  fresh; rm -f "$SB/root/$LIST"; policy; definition alpha; commit
  leave_list
  run; refused "'$LIST'" || return 1

  PROBE="6c, a list that is no YAML"
  fresh; policy; definition alpha
  put "$LIST" <<'EOF'
leave: [triage/LOG.md
EOF
  commit
  run; refused "'$LIST'" "YAML" || return 1

  PROBE="6d, a list without leave"
  fresh; policy; definition alpha; record triage/LOG.md
  put "$LIST" <<'EOF'
files:
  - path: triage/LOG.md
    reason: the dated record of what happened in this repository
EOF
  commit
  run; refused "'$LIST'" "leave" || return 1

  PROBE="6e, a list with an entry that has no path"
  fresh; policy; definition alpha; record triage/LOG.md
  put "$LIST" <<'EOF'
leave:
  - reason: the dated record of what happened in this repository
EOF
  commit
  run; refused "'$LIST'" "path" || return 1

  PROBE="6f, a list with an entry that has no reason"
  fresh; policy; definition alpha; record triage/LOG.md
  put "$LIST" <<'EOF'
leave:
  - path: triage/LOG.md
EOF
  commit
  run; refused "'$LIST'" "reason" "triage/LOG.md" || return 1

  PROBE="7, the control of 6: the list with no entry leaves no file"
  fresh; policy; definition alpha; commit
  run; { reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" && left_as_written 0 && ended_written 2; } || return 1
}
if refusals; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

# 12: names the command cannot write safely are refused before anything is written (Req 7.19).
# the command writes the two new names into every file, and it takes them as they are given. A new repository that is an address, or
# a new namespace with a tag behind it, would be written in the place of a name all the same, and every file would hold a text that
# names nothing. So the command asks first whether each is a name it can write, and whether the two former names, as the policy file
# declares them, can be told from each other and from the owner's word. Where one cannot, the run is refused as case 11's roots are:
# exit 2, nothing on standard output, one line on standard error, the root with its git status as before the run. The line holds the
# refused text in single quotes and a word for the reason.
# probes 1a and 1b call a copy of the command that lies in the sandbox's root, with no root given, so that the root it takes is the
# sandbox's. Probes 2 to 14 call the command on one root: a refusal leaves it as it was, which every probe asks, so the next probe
# finds it whole. That root holds renovate.json5, where the namespace's path stands inside regular expressions: what probe 14 is about.
# Probes 15 and 16 have a root each, for the reason lies in its policy file.
# probes 17 to 19 are controls and end with 0, the tree renamed: what is refused is refused for its reason, and not because any dot,
# any capital letter, any equal text or any longer path is. The first probe that does not hold is the one a failure names, with its
# exit code first
name="names the command cannot write safely are refused before anything is written: exit 2, standard output empty, standard error one line that starts with ::error::rename-catalogue: and holds the refused text in single quotes and a word for the reason, no file other than before and git status as before, for a call with no name or one name alone, for a new repository that is no <owner>/<repository> (one part, three parts, an address, .git behind it, an empty part, a space, a question mark), for a new namespace with a scheme, a closing slash, a tag or a digest, on another host than the former one, with a path of one part or none, with a capital letter or a dot in its path, and for a policy file whose registry has a path of one part or whose two former names are one text where the new ones differ; exit 0 and the tree renamed for a new repository with a capital letter and a dot, for former and new names that are one text each, and for a new namespace with a path of three parts"
no_repository() { # the probe, the text given as the new repository
  PROBE="$1"
  rename_to "$2" "$NEW_NAMESPACE"; refused "'$2'" "<owner>/<repository>"
}
no_namespace() { # the probe, the text given as the new namespace, the words for the reason
  PROBE="$1"; local text="$2"; shift 2
  rename_to "$NEW_REPOSITORY" "$text"; refused "'$text'" "$@"
}
refused_names() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  PROBE="1a, a call with no argument"
  fresh; policy; definition alpha; command_copy; commit
  called "$SB/root/scripts/rename-catalogue.sh"; refused "<owner>/<repository>" || return 1
  PROBE="1b, a call with one argument alone"
  called "$SB/root/scripts/rename-catalogue.sh" "$NEW_REPOSITORY"; refused "<owner>/<repository>" || return 1

  fresh; policy; definition alpha; renovate; commit
  no_repository "2, a new repository of one part" "globex" || return 1
  no_repository "3, a new repository of three parts" "globex/images/extra" || return 1
  no_repository "4, an address as the new repository" "https://github.com/globex/images" || return 1
  no_repository "5, a new repository with .git behind it" "globex/images.git" || return 1
  no_repository "6a, a new repository with no name behind the slash" "globex/" || return 1
  no_repository "6b, a new repository with no owner before the slash" "/images" || return 1
  no_repository "7a, a new repository with a space in a part" "globex/ima ges" || return 1
  no_repository "7b, a new repository with a question mark in a part" "globex/images?x" || return 1
  no_namespace "8, a new namespace with a scheme" "https://ghcr.io/globex/hardened" "scheme" || return 1
  no_namespace "9, a new namespace with a closing slash" "ghcr.io/globex/hardened/" "slash" || return 1
  no_namespace "10a, a new namespace with a tag" "ghcr.io/globex/hardened:1.0" "tag" || return 1
  no_namespace "10b, a new namespace with a digest" "ghcr.io/globex/hardened@$DIGEST" "digest" || return 1
  no_namespace "11, a new namespace on another host than the former one" "docker.io/globex/hardened" "$NAMESPACE_HOST" || return 1
  no_namespace "12a, a new namespace with a path of one part" "ghcr.io/globex" "path" || return 1
  no_namespace "12b, a new namespace with no path" "ghcr.io" "path" || return 1
  no_namespace "13, a new namespace with a capital letter in its path" "ghcr.io/Globex/hardened" "lower case" || return 1
  no_namespace "14, a new namespace with a dot in its path" "ghcr.io/globex/hard.ened" "dot" || return 1

  PROBE="15, a policy file whose registry has a path of one part"
  fresh; policy; reline catalogue-policy.yaml 7 "  registry: $NAMESPACE_HOST/acme"; definition alpha; commit
  run; refused "'catalogue-policy.yaml'" "verification.registry" "'$NAMESPACE_HOST/acme'" || return 1

  PROBE="16, a policy file whose former repository is the text of its namespace's path, called with new names that differ"
  fresh; policy; reline catalogue-policy.yaml 22 "      source_repository: https://github.com/$NAMESPACE_PATH"; definition alpha; commit
  run; refused "'$NAMESPACE_PATH'" "$NEW_REPOSITORY" "$NEW_NAMESPACE_PATH" || return 1

  PROBE="17, the control of 2 to 7: a new repository with a capital letter and a dot"
  fresh; policy; definition alpha; commit
  rename_to "Globex/images.v2" "$NEW_NAMESPACE"
  { reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: https://github.com/Globex/images.v2" &&
    reads catalogue-policy.yaml 22 "      source_repository: https://github.com/Globex/images.v2" &&
    ended_written 2 "$REPOSITORY" "Globex/images.v2" "$NAMESPACE" "$NEW_NAMESPACE"; } || return 1

  PROBE="18, the control of 16: the same root, called with new names that are one text too"
  fresh; policy; reline catalogue-policy.yaml 22 "      source_repository: https://github.com/$NAMESPACE_PATH"; definition alpha; commit
  rename_to "globex/dhc" "$NAMESPACE_HOST/globex/dhc"
  { reads catalogue-policy.yaml 7 "  registry: $NAMESPACE_HOST/globex/dhc" &&
    reads catalogue-policy.yaml 22 "      source_repository: https://github.com/globex/dhc" &&
    reads image/alpha/image.yaml 3 "image: $NAMESPACE_HOST/globex/dhc/alpha" &&
    ended_written 2 "$NAMESPACE_PATH" "globex/dhc" "$NAMESPACE" "$NAMESPACE_HOST/globex/dhc"; } || return 1

  PROBE="19, the control of 12 to 14: a new namespace with a path of three parts"
  fresh; policy; definition alpha; commit
  rename_to "$NEW_REPOSITORY" "$NAMESPACE_HOST/globex/team/hardened"
  { reads catalogue-policy.yaml 7 "  registry: $NAMESPACE_HOST/globex/team/hardened" &&
    reads image/alpha/image.yaml 3 "image: $NAMESPACE_HOST/globex/team/hardened/alpha" &&
    ended_written 2 "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE" "$NAMESPACE_HOST/globex/team/hardened"; } || return 1
}
if refused_names; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

# 13: a name that stays is no former name, and a second run with the same names changes nothing (Req 7.19, 7.20).
# a copy may change one of its two names alone: the registry namespace moves and the repository stays, or the other way round. And a
# person may run the command a second time. The name that stays is then given as the policy file declares it, and it is no former
# name: nothing was to be written of it, so nothing of it is left behind, and no address of it is one of a former repository.
# probe 1 gives a new namespace and the declared repository. docs/source.md holds the repository in three spellings the command
# writes, in two it does not write, and in the address of a past event: the file keeps every byte, the run names no line of it and
# counts no past event, and the namespace is written in the policy file and the definition. The exit code is asked first.
# probe 2 is the mirror: a new repository and the declared namespace. docs/purl.txt holds the namespace's path with the small f in its
# escapes, and the statement file holds it with %2F: both keep every byte and no line is named.
# probe 3 runs twice with both names new and commits between. docs/mirror.md holds the new repository from the start, in capitals and
# in the address of a past event: no former name in the first run, and in the second the declared name, which a command that still
# looks for a name that stays would name as left behind on line 1 and count as a past event on line 2. The second run writes nothing,
# counts no past event and leaves git status empty.
# probes 4 and 5 are controls. 4: the second run with no commit between is refused, for the first run's changes stand in the tree. 5:
# probe 2's root called with both names new: the line of docs/purl.txt is named and the run ends with 1, so the rule about a name left
# behind holds for a name that does change
name="a name that stays is no former name, and a second run with the same names changes nothing: exit 0 with the namespace written, every place of the repository byte for byte as it was, no line named and past events: 0 address(es) where the namespace alone is new, though the root holds the repository in capitals, behind backslashes and in the address of a past event; exit 0 with the repository written and every place of the namespace as it was where the repository alone is new, though the root holds the namespace's path with the small f in its escapes; a second run after a commit that ends with 0, says wrote 0 file(s) and past events: 0 address(es), names no line though the root holds the new repository in capitals and in the address of a past event, and leaves every file and an empty git status; the second run refused with exit 2 where nothing was committed between; and a line still named with exit 1 where both names are new"
stays() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  PROBE="1, the namespace alone is new, and the root holds the repository in spellings the command does not write"
  fresh; policy; definition alpha; source_note; commit
  rename_to "$REPOSITORY" "$NEW_NAMESPACE"
  { ends_with 0 &&
    kept docs/source.md &&
    reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
    reads catalogue-policy.yaml 12 "      identity: $SOURCE/.github/workflows/build.yml@refs/heads/main" &&
    reads catalogue-policy.yaml 22 "      source_repository: $SOURCE" &&
    reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $SOURCE" &&
    past_events 0 "" &&
    ended_written 2 "$REPOSITORY" "$NAMESPACE" "$NEW_NAMESPACE"; } || return 1

  PROBE="2, the repository alone is new, and the root holds the namespace in a spelling the command does not write"
  fresh; policy; definition alpha; vex; old_purl docs/purl.txt; commit
  rename_to "$NEW_REPOSITORY" "$NAMESPACE"
  { ends_with 0 &&
    kept docs/purl.txt &&
    kept triage/vex/CVE-2026-0001.openvex.json &&
    reads catalogue-policy.yaml 7 "  registry: $NAMESPACE" &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    reads catalogue-policy.yaml 26 "  control: $NAMESPACE/alpha@$DIGEST" &&
    reads image/alpha/image.yaml 3 "image: $NAMESPACE/alpha" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $NEW_SOURCE" &&
    past_events 0 &&
    ended_written 2 "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE"; } || return 1

  PROBE="3, the first of two runs with both names new, on a root that holds the new repository in capitals"
  fresh; policy; definition alpha; mirror_note; commit
  run
  { ends_with 0 && kept docs/mirror.md && ended_written 2; } || return 1
  PROBE="3, the second run with the same names, the first run's changes committed"
  commit
  run
  { ends_with 0 &&
    clean &&
    untouched &&
    past_events 0 "" &&
    ended_written 0 "$NEW_REPOSITORY" "$NEW_NAMESPACE"; } || return 1

  PROBE="4, the control of 3: the second run with no commit between"
  fresh; policy; definition alpha; mirror_note; commit
  run
  { ends_with 0 && ended_written 2; } || return 1
  run; refused "2 file(s)" || return 1

  PROBE="5, the control of 2: the same root with both names new"
  fresh; policy; definition alpha; vex; old_purl docs/purl.txt; commit
  run
  { named docs/purl.txt 1 "$NAMESPACE" &&
    reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
    ended_behind 1 3; } || return 1
}
if stays; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

# 14: a place of a name that stays is never written as the other name's (Req 7.19).
# GitHub's usual shape for a registry namespace is ghcr.io/<owner>/<repository>/..., so a copy may well declare a namespace that lies
# under its repository's name. Every root of this case does: the repository is acme/catalogue, as in every sandbox, and the namespace is
# ghcr.io/acme/catalogue/images, whose path begins with the repository's text. A command that looks for the repository alone, because
# the namespace stays, finds it inside every place of the namespace and writes ghcr.io/globex/store/images where nothing was to change.
# the writers take the names from the suite's variables at the time they are called. So the case's function gives NAMESPACE, and what
# is made of it, values of its own for as long as it runs, and policy, definition, values and vex write the namespace above; the new
# repository is the function's own too. scripts/check.sh has a writer of its own, nested_check, for its text is written out.
# one root for all three probes, each on a new copy of it: the namespace plain (the policy file's lines 7 and 26, the definition's line
# 3), behind an escaped host with one backslash and with two (scripts/check.sh lines 3 and 4), without its host (the values' line 4) and
# percent-encoded (the statement file's lines 11 and 22); the repository in an address (the policy file, the definition, the README's
# line 7), in a Go module path (test/go.mod and the test file), bare (the ruleset) and in the address of its pages (the README's line 4).
# probe 1 gives a new repository and the declared namespace. The namespace's places are asked first, the policy file's registry line
# before all, then the exit code: the percent-encoded place holds the repository's parts with %2F between them, which a command that
# looks for the repository alone names as the repository left behind. Then the repository's places, and the files written: 6, the
# policy file, the definition, the two files of the Go module, the ruleset and the README.
# probes 2 and 3 are controls. 2 is the mirror, a new namespace and the declared repository: 5 files, and the four that hold the
# repository alone keep every byte. 3 gives both names new, and its new namespace does not lie under its new repository's name: so a
# command that takes the shorter text first, and writes the new repository inside a place of the namespace, writes
# ghcr.io/globex/store/images there, which is not the namespace wanted. All 9 files are written.
# the wanted lines of scripts/check.sh stand in quoted here-documents, as in case 3
name="a place of a name that stays is never written as the other name's: on a root whose namespace lies under its repository's name, ghcr.io/acme/catalogue/images beside acme/catalogue, exit 0 with every place of the namespace as it was where the repository alone is new, plain, behind an escaped host, without its host and percent-encoded, no line named, the repository written in an address, a Go module path, bare and in the address of its pages, and wrote 6 file(s); the namespace's places written and the repository's as they were where the namespace alone is new; and each place under its own new name where both are new"
nested_root() { fresh; policy; definition alpha; values alpha; nested_check; vex; go_module; ruleset; readme; commit; }
nested() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  local NAMESPACE="ghcr.io/$REPOSITORY/images" # the namespace every root of this case declares: ghcr.io/acme/catalogue/images
  local NAMESPACE_PATH=${NAMESPACE#*/}
  local BEHIND_HOST=${NAMESPACE##*.}
  local ENCODED=${NAMESPACE//\//%2F}
  local ENCODED_PATH=${NAMESPACE_PATH//\//%2F}
  local NEW_REPOSITORY=globex/store
  local NEW_SOURCE=https://github.com/$NEW_REPOSITORY
  local NEW_PAGES=https://globex.github.io/store/
  local under="ghcr.io/$NEW_REPOSITORY/images" # probe 2's new namespace: it lies under the new repository's name, as the declared one does under the declared
  local statements=triage/vex/CVE-2026-0001.openvex.json
  local one_backslash two_backslashes

  PROBE="1, the repository alone is new"
  nested_root
  rename_to "$NEW_REPOSITORY" "$NAMESPACE"
  { reads catalogue-policy.yaml 7 "  registry: $NAMESPACE" &&
    reads catalogue-policy.yaml 26 "  control: $NAMESPACE/alpha@$DIGEST" &&
    reads image/alpha/image.yaml 3 "image: $NAMESPACE/alpha" &&
    kept scripts/check.sh &&
    kept chart/alpha/values.yaml &&
    kept "$statements" &&
    ends_with 0 &&
    reads catalogue-policy.yaml 12 "      identity: $NEW_SOURCE/.github/workflows/build.yml@refs/heads/main" &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $NEW_SOURCE" &&
    reads test/go.mod 1 "module github.com/$NEW_REPOSITORY/test" &&
    reads test/e2e/suite_test.go 9 "$TAB\"github.com/$NEW_REPOSITORY/test/harness\"" &&
    reads .github/rulesets/main.json 5 "  \"source\": \"$NEW_REPOSITORY\"," &&
    reads README.md 4 "rescan and published at $NEW_PAGES. An index lists every" &&
    reads README.md 7 "A fault in an image is reported at $NEW_SOURCE/issues with" &&
    past_events 0 &&
    ended_written 6 "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE"; } || return 1

  PROBE="2, the control of 1, the mirror: the namespace alone is new"
  IFS= read -r one_backslash <<'EOF'
grep -E '^ghcr\.io/globex/store/images/[a-z0-9-]+$' "$1"
EOF
  IFS= read -r two_backslashes <<'EOF'
jq -e '.image | test("^ghcr\\.io/globex/store/images/")' "$2"
EOF
  nested_root
  rename_to "$REPOSITORY" "$under"
  { reads catalogue-policy.yaml 7 "  registry: $under" &&
    reads catalogue-policy.yaml 26 "  control: $under/alpha@$DIGEST" &&
    reads image/alpha/image.yaml 3 "image: $under/alpha" &&
    reads scripts/check.sh 3 "$one_backslash" &&
    reads scripts/check.sh 4 "$two_backslashes" &&
    reads chart/alpha/values.yaml 4 "  repository: ${under#*/}/alpha" &&
    reads "$statements" 11 "          \"@id\": \"pkg:oci/alpha@1.2.3-alpine3.23?repository_url=${under//\//%2F}%2Falpha\"," &&
    reads "$statements" 22 "          \"@id\": \"pkg:oci/alpha@1.2.4-alpine3.23?repository_url=${under//\//%2F}%2Falpha\"," &&
    reads catalogue-policy.yaml 22 "      source_repository: $SOURCE" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $SOURCE" &&
    kept test/go.mod &&
    kept test/e2e/suite_test.go &&
    kept .github/rulesets/main.json &&
    kept README.md &&
    past_events 0 "" &&
    ended_written 5 "$REPOSITORY" "$NAMESPACE" "$under"; } || return 1

  PROBE="3, the control of 1: both names are new, and the new namespace does not lie under the new repository's name"
  IFS= read -r one_backslash <<'EOF'
grep -E '^ghcr\.io/globex/hardened/[a-z0-9-]+$' "$1"
EOF
  IFS= read -r two_backslashes <<'EOF'
jq -e '.image | test("^ghcr\\.io/globex/hardened/")' "$2"
EOF
  nested_root
  rename_to "$NEW_REPOSITORY" "$NEW_NAMESPACE"
  { reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
    reads catalogue-policy.yaml 26 "  control: $NEW_NAMESPACE/alpha@$DIGEST" &&
    reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
    reads scripts/check.sh 3 "$one_backslash" &&
    reads scripts/check.sh 4 "$two_backslashes" &&
    reads chart/alpha/values.yaml 4 "  repository: $NEW_NAMESPACE_PATH/alpha" &&
    reads "$statements" 11 "          \"@id\": \"pkg:oci/alpha@1.2.3-alpine3.23?repository_url=$NEW_ENCODED%2Falpha\"," &&
    reads "$statements" 22 "          \"@id\": \"pkg:oci/alpha@1.2.4-alpine3.23?repository_url=$NEW_ENCODED%2Falpha\"," &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $NEW_SOURCE" &&
    reads test/go.mod 1 "module github.com/$NEW_REPOSITORY/test" &&
    reads test/e2e/suite_test.go 9 "$TAB\"github.com/$NEW_REPOSITORY/test/harness\"" &&
    reads .github/rulesets/main.json 5 "  \"source\": \"$NEW_REPOSITORY\"," &&
    reads README.md 4 "rescan and published at $NEW_PAGES. An index lists every" &&
    reads README.md 7 "A fault in an image is reported at $NEW_SOURCE/issues with" &&
    past_events 0 &&
    ended_written 9 "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE" "$NEW_NAMESPACE"; } || return 1
}
if nested; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

# 15: the code owners file keeps its handles, and the command says that who reviews is a person's to set (Req 7.19).
# a code owners file names people and teams by their handles, and who reviews a copy's changes is a person's to set: the command does
# not know who in the new owner's organisation that is. A team's handle has the shape of a repository, the owner, a slash and a name, so
# the team catalogue of acme reads @acme/catalogue, and a command that writes the repository wherever its text stands turns that team
# into @globex/images, a team nobody made. So the file is never written, at any of the three places GitHub reads one. And a copy under
# another owner still asks the former owner's people for review: the command says so, by file, handle and number of lines, and leaves it.
# the file of probes 1, 2, 3 and 5 is owners_file's, 8 lines of which 5 hold a handle of the former owner. Its line 4 is the team's
# handle that the command writes today. Its line 6 is that handle in capitals, which a command that reads the file names as the
# repository left behind, and its line 1 holds the address of a past event, which such a command counts. So of every run the bytes are
# asked first, then the exit code, then the line on standard output, and with it that no past event is counted.
# what does not count as a handle is pinned by the number: a comment (line 1), another owner whose name begins with the owner's (line
# 5) and an e-mail address (line 7) are no handle of the owner, and two handles on one line are one line (line 8).
# probe 1 has the file at the root, probe 2 at the two other places on one root, with one line of output for each file. Probe 3 gives a
# new repository of the declared owner: the file keeps its bytes, the team's handle too, and nothing is said, for the handles still
# name the copy's owner. Probe 5 adds a file with a name left behind: the run ends with 1 and says the same line.
# probes 4 and 6 are controls. 4: chart/CODEOWNERS is no code owners file for GitHub, so it is written as any other file and no line
# names it. 6: a code owners file with no handle of the former owner keeps its bytes and gets no line, not one that says 0 line(s)
name="the code owners file keeps its handles, and the command says that who reviews is a person's to set: every byte of CODEOWNERS kept where the new repository is another owner's, the handle of the team that has the repository's shape too, exit 0 with no line named and no past event counted, and one line on standard output that starts with 'rename-catalogue: code owners: ' and holds 'CODEOWNERS', '@acme' and 5 line(s), a comment, another owner whose name begins with the owner's and an e-mail address not counted; the same for .github/CODEOWNERS and docs/CODEOWNERS, a line for each; every byte kept and no such line where the owner stays; a file of that name under chart/ written as any other, with no such line; the same line where the run ends with 1; and no such line for a file with no handle of the former owner"
owners() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  local same_owner="${REPOSITORY%%/*}/store" # a new repository of the declared owner: acme/store

  PROBE="1, CODEOWNERS at the root, and the new repository is another owner's"
  fresh; policy; definition alpha; owners_file CODEOWNERS; commit
  run
  { kept CODEOWNERS &&
    ends_with 0 &&
    owners_told CODEOWNERS 5 &&
    owners_lines 1 &&
    reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: $NEW_SOURCE" &&
    left_as_written 0 &&
    past_events 0 &&
    ended_written 2; } || return 1

  PROBE="2, .github/CODEOWNERS and docs/CODEOWNERS on one root, and the new repository is another owner's"
  fresh; policy; definition alpha; owners_file .github/CODEOWNERS; owners_file docs/CODEOWNERS; commit
  run
  { kept .github/CODEOWNERS &&
    kept docs/CODEOWNERS &&
    ends_with 0 &&
    owners_told .github/CODEOWNERS 5 &&
    owners_told docs/CODEOWNERS 5 &&
    owners_lines 2 &&
    left_as_written 0 &&
    past_events 0 &&
    ended_written 2; } || return 1

  PROBE="3, the owner stays: the new repository is another of the declared owner's"
  fresh; policy; definition alpha; owners_file CODEOWNERS; commit
  rename_to "$same_owner" "$NAMESPACE"
  { kept CODEOWNERS &&
    ends_with 0 &&
    owners_lines 0 &&
    reads catalogue-policy.yaml 22 "      source_repository: https://github.com/$same_owner" &&
    reads image/alpha/image.yaml 10 "  org.opencontainers.image.source: https://github.com/$same_owner" &&
    past_events 0 &&
    ended_written 2 "$REPOSITORY" "$same_owner" "$NAMESPACE"; } || return 1

  PROBE="4, the control: a file named CODEOWNERS at a place GitHub reads none at"
  fresh; policy; definition alpha; stray_owners; commit
  run
  { reads chart/CODEOWNERS 2 "* @$NEW_REPOSITORY" &&
    owners_lines 0 &&
    ended_written 3; } || return 1

  PROBE="5, a run that ends with 1: CODEOWNERS at the root and a name left behind in another file"
  fresh; policy; definition alpha; owners_file CODEOWNERS; old_purl docs/purl.txt; commit
  run
  { kept CODEOWNERS &&
    named docs/purl.txt 1 "$NAMESPACE" &&
    owners_told CODEOWNERS 5 &&
    owners_lines 1 &&
    reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
    past_events 0 &&
    ended_behind 1 2; } || return 1

  PROBE="6, the control: a code owners file with no handle of the former owner"
  fresh; policy; definition alpha; other_owners CODEOWNERS; commit
  run
  { kept CODEOWNERS &&
    owners_lines 0 &&
    ended_written 2; } || return 1
}
if owners; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

# 16: an entry of the policy file's removed list keeps the repository its pair was published at (Req 7.19).
# the policy file lists, under its top-level key removed, each pair a catalogue published and no longer does, with the repository the
# pair was published at. The daily check asks that repository whether it still serves a tag, and a pull request may not drop an entry.
# A copy that takes a new namespace never published there: an entry written to ghcr.io/globex/hardened/drill-app names a repository
# that never was, and the entry that was is gone. It is a record of a past event, and it stands in the one file the command must
# write, so the list of files cannot name it.
# probe 1 gives both names new. The list holds four entries: two under the former namespace, one plain (line 31) and one in double
# quotes (line 35), for the rule is the YAML value and not how a line looks; one under another owner's namespace (line 39) and one
# under a longer namespace (line 43), which hold no former name and are not counted. The entries' lines are asked first, line 31
# before all. Then what the rule does not reach: the same repository text in a comment of the policy file (line 28) and in another
# file (docs/retired.md line 3) is written, the address of a past event in the first entry's reason (line 33) is left and counted as
# any such address, 1, and the policy file's other lines are written as ever. Then the exit code, the line about the removed list
# with 2, and the files written: 2, the policy file and the note.
# probes 2 and 3 are controls. 2: the namespace stays and the repository alone is new, so no entry had to be left: the entries and
# the comment are as they were and no line speaks of the removed list. 3: a list with no entry under the former namespace gets no
# line, not one that says 0
name="an entry of the policy file's removed list keeps the repository its pair was published at: where both names are new, the repository value of each entry under the former namespace as it was, plain and in double quotes, an entry under another namespace as it was, the same text in a comment of the policy file and in another file written, the address of a past event in an entry's reason left and counted, exit 0 with no line named, and one line on standard output that reads 'rename-catalogue: removed list: 2 repository(ies) under 'removed' in 'catalogue-policy.yaml' left as written, each published under the former registry namespace 'ghcr.io/acme/dhc' (Req 7.19)'; no such line where the namespace stays; and none where no entry lies under the former namespace"
removed() { # the probes in their order: false at the first that does not hold, PROBE saying which it is and WHY what was found
  PROBE="1, both names are new, and two entries of the removed list lie under the former namespace"
  fresh; policy; removed_list; retired_note; commit
  run
  { reads catalogue-policy.yaml 31 "    repository: $NAMESPACE/drill-app" &&
    reads catalogue-policy.yaml 35 "    repository: \"$NAMESPACE/old-app\"" &&
    reads catalogue-policy.yaml 39 "    repository: ghcr.io/other/dhc/app" &&
    reads catalogue-policy.yaml 43 "    repository: $NAMESPACE-old/app" &&
    reads catalogue-policy.yaml 28 "# the pairs this catalogue published and no longer does: $NEW_NAMESPACE/drill-app was the first to leave" &&
    reads docs/retired.md 3 "The live-drill fixture was published at $NEW_NAMESPACE/drill-app until 2026-11-08." &&
    reads catalogue-policy.yaml 33 "    reason: the live-drill fixture, retired with $SOURCE/pull/378" &&
    reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
    reads catalogue-policy.yaml 12 "      identity: $NEW_SOURCE/.github/workflows/build.yml@refs/heads/main" &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    reads catalogue-policy.yaml 26 "  control: $NEW_NAMESPACE/alpha@$DIGEST" &&
    ends_with 0 &&
    removed_told 2 &&
    past_events 1 &&
    ended_written 2; } || return 1

  PROBE="2, the control: the namespace stays and the repository alone is new"
  fresh; policy; removed_list; retired_note; commit
  rename_to "$NEW_REPOSITORY" "$NAMESPACE"
  { reads catalogue-policy.yaml 31 "    repository: $NAMESPACE/drill-app" &&
    reads catalogue-policy.yaml 35 "    repository: \"$NAMESPACE/old-app\"" &&
    reads catalogue-policy.yaml 28 "# the pairs this catalogue published and no longer does: $NAMESPACE/drill-app was the first to leave" &&
    reads catalogue-policy.yaml 33 "    reason: the live-drill fixture, retired with $SOURCE/pull/378" &&
    reads catalogue-policy.yaml 22 "      source_repository: $NEW_SOURCE" &&
    kept docs/retired.md &&
    removed_lines 0 &&
    past_events 1 &&
    ended_written 1 "$REPOSITORY" "$NEW_REPOSITORY" "$NAMESPACE"; } || return 1

  PROBE="3, the control: both names are new, and no entry of the removed list lies under the former namespace"
  fresh; policy; removed_elsewhere; commit
  run
  { reads catalogue-policy.yaml 31 "    repository: ghcr.io/other/dhc/app" &&
    reads catalogue-policy.yaml 35 "    repository: $NAMESPACE-old/app" &&
    reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
    removed_lines 0 &&
    ended_written 1; } || return 1
}
if removed; then pass "$name"; else fail "$name" "probe $PROBE: exit=$rc; $WHY" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all rename-catalogue tests passed"
