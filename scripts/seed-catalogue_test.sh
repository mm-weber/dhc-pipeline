#!/usr/bin/env bash
# Tests for scripts/seed-catalogue.sh, which writes a seed: the tree a new
# catalogue starts from (Req 7.38 to 7.40; task 35.3). A seed is the source
# repository's files without the source catalogue's own records, under the new
# catalogue's two names.
# Contract: seed-catalogue.sh <new directory> <owner>/<repository>
# <registry namespace> [root] reads root and writes the seed into
# <new directory>, which must not be there yet. root defaults to the repository
# the script sits in. The command builds on the commands beside it, each called
# with an explicit root: lint-seed-treatments.sh, one-image-copy.sh off and
# rename-catalogue.sh. It also runs the seed's own
# scripts/render-verification.sh.
#   Exit 0: the seed is written at <new directory>.
#   Exit 2, a refusal: nothing is written, and the last line on standard error
#   has the shape
#     ::error::seed-catalogue: <what> (Req 7.40)
# The behaviours arrive one slice at a time, each with its numbered case.
# Case 1 holds that a seed is written: the root's files are in the new
# directory, under the two new names, with one active definition. Case 2 holds
# each record as the list declares: a file a leave-out entry names is not in
# the seed, be the entry a directory, a pattern or a whole path, a neighbour no
# entry names stays, and a kept record and a fixture are byte for byte the
# root's. Case 3 holds the seed's log: the root's opening text, then one entry
# that says where the seed comes from, and none of the source's own entries.
# Case 4 holds the seed's ledger: every row reads unexercised, with the
# evidence the contract gives its kind, the paragraph that says where the
# ledger was seeded from is the seed's, every other line is the root's, and the
# ledger's own check passes on the seed. Case 5 holds the seed's revocation
# record: the root's lines before the key revocations, then an empty list and
# two examples of an entry, commented out and marked as made up, under the two
# new names. The file passes its own schema as written, and it passes again
# with the comment marks taken away. Case 6 holds the removed list of the
# seed's policy file: an empty list and one example of an entry, commented out
# and marked as made up, under the new namespace, and every other line of the
# file as copy and rename leave it. The list's own reader finds no pair in it,
# and the example's pair alone with the comment marks taken away. Case 7 holds
# a new namespace that lies under the former one, ghcr.io/acme/dhc/next: the
# seed declares it, the examples name it once and not twice over, and the text
# next/next stands in no tracked file of the seed. Case 8 holds the provenance
# mode: the seed's policy file says required where the root's says report,
# with two comment lines above the key that say who set it, and the seed's own
# scripts/render-verification.sh ran once, on the seed, after the value was
# written. Case 9 holds the two track registries, conductor/tracks.md and
# conductor/index.md: no track of the root is left in them, what is no track
# stays, and each shows one example of an entry, commented out and marked as
# made up, that has the shape of a real one. Case 10 holds the links of the
# seed's Markdown files: a link that led into what the seed leaves out now
# leads to that path in the source repository at the source commit, every
# other link reads as it did, and no relative link leads nowhere. Case 11
# holds the seed's repository: it is one of its own, with nothing uncommitted
# and with one commit in all, on the branch main, unsigned, by the command's
# own made-up identity, whatever the caller's git configuration says. That
# commit holds the seed as it stands on disk, and no file the seed left out
# can be read from the repository. Case 12 holds that a failed write leaves
# nothing behind: when a step fails on the way, the command exits with that
# step's own status, the new directory is not there, the directory given as
# TMPDIR is empty and the root is as it was. A run that succeeds leaves
# TMPDIR empty too. Both runs build the seed in a directory under TMPDIR and
# not in the new directory. Case 13 holds what a run that succeeds prints:
# nothing on standard error, and on standard output the rename's lines as the
# rename printed them and then one closing line, which names the new directory
# as the caller wrote it, the source and its commit, the two new names, and
# counts the definitions, the records by their treatment, the files left out
# and the links written anew. Case 14 holds the first refusal: a new directory
# that is already there, be it a directory, a file or a link, is refused
# before anything is done, with exit 2, one line that names it, and what was
# there left as it was. The frame every refusal has is held by two helpers,
# before_refusal and refused, which the later refusals use too. Case 15 holds
# the same refusal where the place is taken only while the run works: the
# command looks again before it moves the seed there, refuses with the same
# line, and what appeared stays as it is. Case 16 holds the refusal of the
# arguments: fewer than three words, more than four, or a new directory that
# is the empty word are refused before anything is done, with exit 2 and the
# usage line, and the count is looked at before the place. Case 17 holds the
# default root: called with three words, the command writes a seed of the
# repository it sits in, the same seed, file for file, as where that root is
# given as the fourth word, and the root is only read. Case 18 holds the
# refusal of a new directory inside the root: judged by where its path leads,
# through .., a relative path or a link too, it is refused before anything is
# done, and a sibling whose name begins with the root's is not. Case 19 holds
# the refusal of a record without a declared treatment: the command calls
# lint-seed-treatments.sh beside it on the root before anything is done, and
# where that does not pass, it hands the lint's lines on to standard error and
# refuses. Case 20 holds the refusal of a record that is to start empty under
# a path the command has no empty form for, be it a file, a directory, a
# pattern or one of the five paths in another spelling: the line names the
# first such path in the list's order. Case 21 holds the refusal of a list
# in which two entries name one tracked file with two treatments: the line
# names the first such file in git's order and the two entries in the list's
# order, a fixture counts as kept, and two entries with the same treatment
# are no fault. Case 22 holds what a run does where a command it builds on
# ends it: where the rename or the copy refuses with exit 2, that command's
# own line is passed on and the last line is the seed command's, which names
# it, and where the rename ends with 1 the run is a failed write with that
# exit status and no line of the seed command's. Case 23 holds the refusal
# of a root that differs from its own commit: a tracked file edited, staged
# or deleted, and a file git neither tracks nor ignores, are refused after
# the lint and before the copy, the line names the first path git status
# names, and the root stands untouched. A file the root's .gitignore names is
# no obstacle, and it does not reach the seed. Case 24 holds an entry of the
# list that names no tracked file: it deletes nothing and writes nothing, be
# it leave-out, start-empty, keep or a fixture, so a root in which entries
# name nothing, as a seed is one, gives a whole seed. And a leave-out entry
# whose file git will not delete still ends the run. Case 25 holds a seed of
# a seed: given a first seed as its root and two more new names, the command
# writes a whole seed again, each example the command puts below an emptied
# list stands there once, under the newest names, with the first seed's
# example gone, and the log's one entry and the closing line name the first
# seed and its commit as the source.
#
# Every case builds its sandbox from nothing: a git repository with one commit,
# in the shape of this repository, cut down. It has three made-up definitions,
# alpha, beta and gamma, alpha first in the active set and so the kept one. Its
# two names are acme/catalogue and ghcr.io/acme/dhc. The new ones are
# globex/images and ghcr.io/globex/hardened, on the same host, since the rename
# refuses another host. Its list, records-and-fixtures.yaml, has records of
# each of the three treatments and one fixture kind, with the files they name
# and some neighbours they do not name. Of the records a seed leaves out, two
# are named by a directory, one by a pattern and one by its whole path. Its
# ledger, docs/live-evidence.md, has a row of every kind, and
# .specs/dhc-catalogue-mvp/requirements.md names the criteria of those rows.
# Its revocation record, triage/revocations.yaml, has one entry under the
# former namespace, and triage/revocations.schema.yaml beside it is the real
# schema, copied in. The record is held to it by yamale, as validate.yml does.
# Its policy file has a removed list with one pair under the former namespace.
# Its two track registries name four tracks between them, and every link in
# them leads to a file the root holds. Three more Markdown files hold links
# into what a seed leaves out, beside links to what it keeps: README.md at the
# top and docs/guide.md one level down, which no entry of the list names, and
# a second decision record, which a seed keeps.
# scripts/render-tracking.sh, scripts/definition-lib.sh and scripts/days.py are
# the real ones, copied in: the library has the reader of the removed list, and
# the reader reads an entry's date through days.py.
# scripts/render-verification.sh is a stand-in: the real one needs
# far more of the policy file than a sandbox should carry. The stand-in renders
# nothing and adds one line to a file outside the tree: the directory it ran
# from, the root it was given and the release.provenance it read there. So a
# case can tell whose copy of the script ran, on which tree, and whether the
# mode was written by then. It also says one line on standard output, as the
# real one does. One case builds a root whose stand-in fails where
# a seed is made: when the mode it reads is required, it adds its line, writes
# one more to standard error and exits 3. Another case builds a root whose
# stand-in puts something at the place of the new directory at that moment.
# One more builds a root that holds the real seed command too, with the real
# commands beside it that it builds on, and calls that copy: the command is
# part of the tree it makes a seed of. That root has two names of its own,
# initech/catalogue and ghcr.io/initech/dhc. One case makes a seed of a seed,
# and gives that second seed two more names, hooli/wares and
# ghcr.io/hooli/sealed.
# The command runs with the sandbox's root as its root, and with TMPDIR inside
# the sandbox, so a file it leaves behind goes when the sandbox goes. It runs
# with DHC_TODAY set to a made-up day, 2027-01-09, so the day it writes is not
# the wall clock's. One case gives the run a git configuration of the
# sandbox's own in the place of the caller's, by GIT_CONFIG_GLOBAL: another
# default branch, every commit signed, by a stand-in for gpg that needs no
# key, and a hook that adds a line to every commit's message. One case calls
# the command as a caller standing in the sandbox would, with the new
# directory written as a relative path, and through a directory of the
# sandbox's own in which every command beside the real one is linked and
# rename-catalogue.sh is wrapped, so that what the rename printed in that very
# run is kept. The sandbox is
# read back before the command is judged, and
# the commands it builds on are run on the sandbox first, so a failure says
# whether the sandbox or the script is at fault. That trial run also gives the
# policy file as copy and rename leave it, which the wanted policy file is
# built from.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SEED="$HERE/seed-catalogue.sh"
FORMER_REPOSITORY=acme/catalogue
FORMER_NAMESPACE=ghcr.io/acme/dhc
NEW_REPOSITORY=globex/images
NEW_NAMESPACE=ghcr.io/globex/hardened
TODAY=2027-01-09 # the day every run is given as DHC_TODAY
DATED='^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' # how a dated entry of a log starts: "## " and a day
REVOKED=a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4 # the digest the sandbox's revocation record holds, 64 hex digits, made up
HOOK_LINE="a hook of the git configuration wrote this line" # what the sandbox's hook adds to a commit's message
FAILED_LINE="render-verification: this stand-in fails where the mode reads required" # what the stand-in that fails writes to standard error
FORMS="triage/LOG.md docs/live-evidence.md triage/revocations.yaml conductor/tracks.md conductor/index.md" # the five paths the command has an empty form for, as the list writes them
COMMANDS="seed-catalogue.sh lint-seed-treatments.sh one-image-copy.sh rename-catalogue.sh" # the real commands one case puts into the root's scripts directory: the seed command and the ones beside it that it builds on
NL=$'\n'
TAB=$'\t'
SB=$(mktemp -d) || exit 1
trap 'rm -rf "$SB"' EXIT
CASES=0
FAILURES=0
pass() { echo "ok   $1"; CASES=$((CASES+1)); }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; CASES=$((CASES+1)); FAILURES=$((FAILURES+1)); }

# put: one file of the sandbox's root, written new from the text on standard
# input, the directories above it made
put() { # the file's path under the root
  mkdir -p "$(dirname "$SB/root/$1")" && cat > "$SB/root/$1"
}
# definition: one definition of the sandbox, its image: line under the former
# registry namespace
definition() { # the directory under image/
  put "image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down
name: ${1^} 1.x
image: $FORMER_NAMESPACE/$1
tags:
  - 1.0.0
EOF
}
# policy: the sandbox's policy file in the shape of the real one, cut down: the
# release switches, the active set, the removed list with one pair that was
# published under the former namespace, the three sections keyed by definition,
# and the two keys that declare the former names. The removed list stands as in
# the real file: comment lines directly above its key, the entry on four lines,
# then an empty line and the next section's comment. The pair's repository
# stands nowhere else in the file
policy() {
  put catalogue-policy.yaml <<EOF
# a policy file of the sandbox, cut down

release:
  # whether the images are public
  public: true
  # the provenance mode, one of off, report and required. A new catalogue
  # starts with required. This repository stands at report: the digests it
  # released first carry no provenance statement, so required would refuse them
  provenance: report

# the definitions the catalogue builds
active_set:
  - alpha
  # beta and gamma came later
  - beta
  - gamma

# the published pairs that left the tree, one entry for each pair. The daily
# check asks every repository listed here for the tags it still serves
removed:
  - definition: drill-app
    repository: $FORMER_NAMESPACE/drill-app
    date: 2026-11-08
    reason: a made-up fixture, retired with pull request 7

# how each definition is proved to work
proofs:
  alpha: {kind: chart}
  gamma: {kind: none, reason: a made-up gap}

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  beta: {kind: compile-from-source, origin_proof: signed-commit}
  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}

# the smoke check of each definition
smoke:
  alpha: {args: [], text: alpha is ready}
  beta: {args: [--version], text: beta is ready}
  gamma: {entrypoint: [gamma], args: [--version], text: gamma is ready}

verification:
  # the registry namespace every definition publishes under
  registry: $FORMER_NAMESPACE
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      # the repository a provenance statement has to name
      source_repository: https://github.com/$FORMER_REPOSITORY
EOF
}
# log_opening: the opening text of the sandbox's log, every line before its
# first dated entry. As in the real log, it holds a heading of level two that
# has no day, and it ends with a rule and a blank line
log_opening() {
  cat <<'EOF'
# Triage log

Dated triage decisions, one entry for each pass.

## Rules this log holds itself to

Only a finding that cannot apply here is written down as not affected.
A risk that is taken is written down as taken, with the person who takes it.

---

EOF
}
# records: the sandbox's list of what the rename leaves as written and of what
# a seed does with each record, and the files its entries name, all made up.
# The list has five records that start empty, two that are kept, four that are
# left out and one fixture kind. The four are named in the three ways a path is
# written: two directories, one pattern and one whole path. Beside the last two
# stand files that no entry names: under triage/accepted-risk/ a README.md and
# a .yaml file one directory deeper, and beside notes/old.md a file whose name
# only starts with it. Those three hold neither former name, so no command
# changes them. The records and the fixture hold the former names, as a record
# of past events does
records() {
  put records-and-fixtures.yaml <<'EOF' || return 1
# the list of the sandbox, cut down
leave:
  - path: triage/LOG.md
    kind: record
    seed: start-empty
    reason: the dated record of what happened here
  - path: docs/live-evidence.md
    kind: record
    seed: start-empty
    reason: the ledger of live exercises, each row about the repository it happened in
  - path: triage/revocations.yaml
    kind: record
    seed: start-empty
    reason: the revoked digests, each an event in the registry of the repository it names
  - path: .specs/
    kind: record
    seed: keep
    reason: the specification, with the criteria the ledger's rows name
  - path: docs/decisions/
    kind: record
    seed: keep
    reason: decision records, each written on its day
  - path: docs/archive/
    kind: record
    seed: leave-out
    reason: documents that are no longer current
  - path: conductor/tracks/
    kind: record
    seed: leave-out
    reason: the tracks' specifications and plans, records of work done here
  - path: conductor/tracks.md
    kind: record
    seed: start-empty
    reason: the register of those tracks, each a record of work done here
  - path: conductor/index.md
    kind: record
    seed: start-empty
    reason: the index of those tracks and the dated list of what was done to them
  - path: triage/accepted-risk/*.yaml
    kind: record
    seed: leave-out
    reason: time-boxed risk decisions, each about an image under the name it holds
  - path: notes/old.md
    kind: record
    seed: leave-out
    reason: a working note of its day
  - path: scripts/*_test.sh
    kind: fixture
    reason: a suite states its own values
EOF
  # three dated entries behind the opening text, the second with no colon
  # behind its day. Each holds a phrase no other file of the sandbox holds: "A
  # quiet first scan", "the drill fixture goes" and "beta waits for its fix"
  {
    log_opening
    cat <<EOF
## 2026-11-01: the first triage pass

*Images: alpha.* A quiet first scan: https://github.com/$FORMER_REPOSITORY/actions/runs/101 left nothing to decide.

## 2026-11-08 the drill fixture goes

*Images: drill-app.* $FORMER_NAMESPACE/drill-app left the tree with pull request 7.

## 2026-11-15: beta waits for its fix

*Images: beta.* CVE-0000-0002 is real and can be reached. The fix is expected with the next release.
EOF
  } | put triage/LOG.md || return 1
  # the ledger, in the shape of the real one, cut down: a title, a paragraph,
  # the paragraph that starts "Seeded on ", how to read a row, and two sections
  # with a table each. The six rows show every kind: exercised and defect, each
  # with its day, unexercised for each of its three reasons, and a drill. The
  # first three cite a dated entry of the log above, as the ledger's check asks
  put docs/live-evidence.md <<EOF || return 1
# Live evidence: every mechanism, exercised once on the real catalogue

One row for each criterion the requirements name (\`.specs/dhc-catalogue-mvp/requirements.md\`),
saying when the mechanism behind it first ran for real and what proves it.

Seeded on 2026-10-08 from an audit, made up: the run histories of the workflows
of $FORMER_REPOSITORY and its issue and pull request history.

How to read a row:

- **Status** is one of four words: \`exercised\`, \`defect\`, \`drill 16.N\` and \`unexercised\`.
- **First live exercise** is the day of the earliest evidence.
- \`LOG <date>\` is a heading in \`triage/LOG.md\`.

## Requirement 1: One

| Criterion | Mechanism | Status | First live exercise | Evidence | Induced by |
|---|---|---|---|---|---|
| 1.1 | Definitions build from \`image/\` | exercised | 2026-11-01 | Run https://github.com/$FORMER_REPOSITORY/actions/runs/101 built alpha; LOG 2026-11-01. | nature |
| 1.2 | A finding stops a release | defect | 2026-11-08 | Run 102 released with a finding still open (#7); LOG 2026-11-08. | pull request |
| 1.3 | The rendered rule demands provenance | unexercised | | carried to the successor: the first daily proof under \`required\` (LOG 2026-11-15). | nature |

## Requirement 2: Two

| Criterion | Mechanism | Status | First live exercise | Evidence | Induced by |
|---|---|---|---|---|---|
| 2.1 | A revoked digest is refused | unexercised | | awaiting: the first revocation | owner |
| 2.3 | A registry outage is survived | unexercised | | harms consumers: the exercise takes the registry away from them | nature |
| 2.4 | A stale pin is found | drill 16.4 | | The lint ran in validate; the drill adds a live stale pin. | drill input |
EOF
  # the criteria of those six rows. 2.2 is a number no longer in use
  put .specs/dhc-catalogue-mvp/requirements.md <<'EOF' || return 1
# Requirements

## Requirements

### Requirement 1: One

1. THE Catalogue SHALL do the first thing.
2. THE Catalogue SHALL do the second thing.
3. THE Catalogue SHALL do the third thing.

### Requirement 2: Two

1. WHEN something happens THE CI Pipeline SHALL react.
3. IF a thing is wrong THEN THE CI Pipeline SHALL fail validation naming it.
4. WHILE a drill is declared THE CI Pipeline SHALL run it.
EOF
  # the revocation record, in the shape of the real one, cut down: a head
  # comment of several lines, three of them set in by more than one space,
  # then the key revocations with a comment under it and one entry. The entry
  # is under the former namespace, and its digest stands nowhere else in the
  # root
  put triage/revocations.yaml <<EOF || return 1
# triage/revocations.yaml: the revocation record of the sandbox, cut down.
#
# One entry per revoked digest. validate checks each entry's shape against
# triage/revocations.schema.yaml. Two shapes:
#
#   replaced   the fix was published; the tags moved to \`replacement\`
#   withdrawn  nothing replaces it (\`replacement: none\`); \`withdrawal\`
#              records the move taken
#
# Nothing is ever removed from this list.
revocations:
  # A drill: the digest of the drill fixture, withdrawn by its own maintainer
  # to walk through the runbook. Nothing was compromised.
  - image: $FORMER_NAMESPACE/drill-app
    digest: sha256:$REVOKED
    reason: "drill: the runbook walked through on the drill fixture; nothing was compromised"
    replacement: none
    withdrawal: delete-version
    advisory: https://github.com/$FORMER_REPOSITORY/security/advisories/GHSA-abcd-ef01-2345
    date: 2026-11-08
EOF
  # the record's schema is the real one, the file validate.yml holds this
  # repository's record to, copied in
  cp "$HERE/../triage/revocations.schema.yaml" "$SB/root/triage/" || return 1
  put docs/decisions/0001-one-namespace.md <<EOF || return 1
# 0001: one registry namespace

Decided on 2026-10-01 for $FORMER_REPOSITORY: every image is published under $FORMER_NAMESPACE.
EOF
  # a second kept record. It links to a file a seed leaves out and to the
  # record beside it, and it holds both former names
  put docs/decisions/0002-after-the-first-plan.md <<EOF || return 1
# 0002: what replaced the first plan

Decided on 2026-10-05 for $FORMER_REPOSITORY: [the first plan](../archive/first-plan.md) gives way to one definition at a time, each published under $FORMER_NAMESPACE. [Decision 0001](0001-one-namespace.md) stays.
EOF
  put docs/archive/first-plan.md <<EOF || return 1
# The first plan

No longer current. It was written for $FORMER_REPOSITORY before its first release.

## Scope

One image, made up.
EOF
  put conductor/tracks/first-track_20261101/spec.md <<EOF || return 1
# Specification: the first track

Made up. The work was done in $FORMER_REPOSITORY.
EOF
  put conductor/tracks/first-track_20261101/notes/review.md <<'EOF' || return 1
# Review notes of the first track

Made up. This file lies one directory deeper than the specification.
EOF
  # the two track registries, each in the shape of the real file of its name,
  # cut down. They name four tracks: two that are under way, one that is
  # completed and one that is archived. tracks.md has the table of symbols
  # before its first heading of level two, an entry for each of the first
  # three, with a rule between entries, and a table with one row for the
  # fourth. index.md has a title and a paragraph, two sections with links to
  # documents a seed keeps, a table with a row for each track under way, and a
  # table with three rows of what was done and when
  put conductor/tracks.md <<'EOF' || return 1
# Track registry

| Symbol | Status |
| --- | --- |
| `[ ]` | pending |
| `[~]` | in progress |
| `[x]` | completed |

## Active tracks

### [~] third-track_20261115: The third track, made up

**Description:** Made up. Work that is under way, measured on a commit of its day.
**Priority:** high (a made-up clock)
**Folder:** [./tracks/third-track_20261115/](./tracks/third-track_20261115/)

---

### [~] second-track_20261108: The second track, made up

**Description:** Made up. Work that is under way too.
**Priority:** medium
**Folder:** [./tracks/second-track_20261108/](./tracks/second-track_20261108/)

---

## Completed tracks

### [x] first-track_20261101: The first track, made up

**Description:** Made up. Work that was done and merged with pull request 7.
**Priority:** high
**Folder:** [./tracks/first-track_20261101/](./tracks/first-track_20261101/)

---

## Archived tracks

| Track ID | Type | Reason | Archived | Folder |
| --- | --- | --- | --- | --- |
| old-track_20261020 | feature | given up for the first track | 2026-10-25 | [./tracks/_archive/old-track_20261020/](./tracks/_archive/old-track_20261020/) |
EOF
  put conductor/index.md <<'EOF' || return 1
# Conductor hub: the sandbox

Navigation for the project context and the work tracks, made up. Context first, then spec and plan.

## Core documents

| Document | Purpose |
| --- | --- |
| [Product](./product.md) | What the catalogue is and for whom |
| [Tracks](./tracks.md) | The registry of work tracks |

## Style guides

| Guide | Scope |
| --- | --- |
| [Shell](./code_styleguides/shell.md) | The scripts and their suites |

## Active tracks

| Track | Status | Priority | Spec | Plan |
| --- | --- | --- | --- | --- |
| third-track_20261115 | in progress | high | [spec](./tracks/third-track_20261115/spec.md) | [plan](./tracks/third-track_20261115/plan.md) |
| second-track_20261108 | in progress | medium | [spec](./tracks/second-track_20261108/spec.md) | [plan](./tracks/second-track_20261108/plan.md) |

## Recent activity

| Date | Track | Action |
| --- | --- | --- |
| 2026-11-01 | first-track_20261101 | Track created, made up |
| 2026-11-08 | first-track_20261101 | Track completed: merged with pull request 7 |
| 2026-11-15 | third-track_20261115 | Track created, made up |
EOF
  # the files the links of the two registries lead to: two documents a seed
  # keeps, and under conductor/tracks/ the specification and the plan of each
  # track under way and the folder of the archived one
  printf '# Product\n\nWhat the catalogue is and for whom, made up.\n' | put conductor/product.md || return 1
  printf '# Shell\n\nHow the scripts are written, made up.\n' | put conductor/code_styleguides/shell.md || return 1
  local track file
  for track in third-track_20261115 second-track_20261108; do
    for file in spec plan; do
      printf '# The %s of %s\n\nMade up.\n' "$file" "$track" | put "conductor/tracks/$track/$file.md" || return 1
    done
  done
  printf '# The spec of old-track_20261020\n\nMade up. Given up for the first track.\n' | put conductor/tracks/_archive/old-track_20261020/spec.md || return 1
  put triage/accepted-risk/alpha.yaml <<EOF || return 1
# the exceptions of alpha, made up
exceptions:
  - image: $FORMER_NAMESPACE/alpha
    finding: CVE-0000-0001
    expired_at: 2027-01-31
EOF
  put triage/accepted-risk/README.md <<'EOF' || return 1
# Accepted risk

One file for each definition, named after it. No entry of the list names this file.
EOF
  put triage/accepted-risk/old/alpha.yaml <<'EOF' || return 1
# one directory deeper than the pattern reaches, made up
exceptions: []
EOF
  put notes/old.md <<EOF || return 1
# An old note

A working note of its day about $FORMER_NAMESPACE.
EOF
  put notes/old.md.txt <<'EOF' || return 1
A text file beside the old note. Its name only starts with the note's.
EOF
  put scripts/hello_test.sh <<EOF || return 1
#!/bin/sh
# a suite of the sandbox: it states its own values, the name $FORMER_REPOSITORY among them
test "\$(scripts/hello.sh)" = hello
EOF
  chmod 755 "$SB/root/scripts/hello_test.sh"
}
# pages: two Markdown files of the machine, which no entry of the list names,
# with the links they hold: README.md at the top and docs/guide.md one level
# down. Each holds the former registry namespace, so the rename writes it.
# Some links lead into what a seed leaves out: to a file, with and without a
# fragment, to a folder of which every file is left out, with and without a
# closing slash, by a path written with ./ or ../ or from the file's own
# directory, in a table, in a heading, with the path itself as the link's
# text, and two on one line. The other links lead to what a seed keeps: a
# file, a folder of which only some files are left out, a heading of the file
# itself, and an address with a scheme. Every link leads somewhere in the root
pages() {
  put README.md <<EOF || return 1
# The sandbox's catalogue

Made up. Images are published under $FORMER_NAMESPACE, one for each definition in \`image/\`.

## The records

| Path | Holds |
| --- | --- |
| \`docs/\` | [The guide](docs/guide.md), [decision 0001](docs/decisions/0001-one-namespace.md) and [the archive](docs/archive/) |
| \`conductor/\` | [The tracks](conductor/tracks), each a record of work done |
| \`triage/\` | [The accepted risks](triage/accepted-risk/), among them [the one of alpha](triage/accepted-risk/alpha.yaml) |

The plan this began with is [\`docs/archive/first-plan.md\`](docs/archive/first-plan.md), and [what it left out](docs/archive/first-plan.md#scope) is said there.
How the first track went: [its specification](conductor/tracks/first-track_20261101/spec.md) and [its review](./conductor/tracks/first-track_20261101/notes/review.md).
See [the records](#the-records) above, and [the format of a definition](https://example.invalid/docs/archive/first-plan.md).
EOF
  put docs/guide.md <<EOF || return 1
# How to work here

Made up. Every image goes to $FORMER_NAMESPACE under its definition's name.

## Where things came from

### [The first plan](archive/first-plan.md)

The plan this began with. How the first track went: [its specification](../conductor/tracks/first-track_20261101/spec.md), one of [the tracks](../conductor/tracks/).
An old note on the namespace: [the note](../notes/old.md#an-old-note).

## What holds today

[One namespace](decisions/0001-one-namespace.md), [the README](../README.md) and [how a risk is accepted](../triage/accepted-risk/README.md).
EOF
}
# links_out: the table of the sandbox's links that lead into what a seed
# leaves out, the ones a seed writes anew. One row for each link: the file
# that holds it, the target as the root writes it, blob for a file or tree for
# a directory, and the path from the top of the tree. Eleven stand in the two
# files pages writes and one in the second kept decision record
links_out() {
  cat <<'EOF'
README.md docs/archive/ tree docs/archive
README.md conductor/tracks tree conductor/tracks
README.md triage/accepted-risk/alpha.yaml blob triage/accepted-risk/alpha.yaml
README.md docs/archive/first-plan.md blob docs/archive/first-plan.md
README.md docs/archive/first-plan.md#scope blob docs/archive/first-plan.md#scope
README.md conductor/tracks/first-track_20261101/spec.md blob conductor/tracks/first-track_20261101/spec.md
README.md ./conductor/tracks/first-track_20261101/notes/review.md blob conductor/tracks/first-track_20261101/notes/review.md
docs/guide.md archive/first-plan.md blob docs/archive/first-plan.md
docs/guide.md ../conductor/tracks/first-track_20261101/spec.md blob conductor/tracks/first-track_20261101/spec.md
docs/guide.md ../conductor/tracks/ tree conductor/tracks
docs/guide.md ../notes/old.md#an-old-note blob notes/old.md#an-old-note
docs/decisions/0002-after-the-first-plan.md ../archive/first-plan.md blob docs/archive/first-plan.md
EOF
}
# tools: the scripts that run in a copy of the root. render-tracking.sh,
# definition-lib.sh and days.py are the real ones, with the renovate.json5 the
# first one renders into. render-verification.sh is the stand-in, which says
# one line on standard output as the real one does. hello.sh is a
# plain script with its executable bit, which no command changes. Given the
# word fails, the stand-in is one that fails where a seed is made: when the
# mode it reads is required, it adds its line as always, then writes
# $FAILED_LINE to standard error and exits 3. On the root itself, whose mode
# is report, it runs as the usual one. Given the word takes, the stand-in is
# one that takes the place of the new directory while a seed is made: when the
# mode it reads is required, it puts at $SB/seed what the environment variable
# SEED_TEST_APPEARS names, a file with some bytes, a directory that holds one
# file, or a link that leads nowhere, and goes on as the usual one. Given the
# word commands, the root's scripts directory holds the real seed command as
# well, and the real commands beside it that it builds on, the ones $COMMANDS
# names. The command can then be called as the root's own copy. The stand-in
# is the usual one there. A command the seed command comes to build on later
# is added to $COMMANDS
tools() { # fails, for the stand-in that fails where a seed is made; takes, for the one that takes the new directory's place; commands, for a root that holds the real seed command and the real ones it builds on
  put renovate.json5 <<'EOF' || return 1
{
  // the tracking scope, rendered
  // render-tracking:begin
  ignorePaths: [],
  // render-tracking:end
  customManagers: [],
}
EOF
  { mkdir -p "$SB/root/scripts" && cp "$HERE/render-tracking.sh" "$HERE/definition-lib.sh" "$HERE/days.py" "$SB/root/scripts/"; } || return 1
  if [ "${1:-}" = commands ]; then
    local file
    for file in $COMMANDS; do cp "$HERE/$file" "$SB/root/scripts/" 2> /dev/null || return 1; done
  fi
  # the file the stand-in adds its line to is named in its second line
  {
    printf '#!/usr/bin/env bash\nran=%q\n' "$SB/verification-ran"
    cat <<'EOF'
# the sandbox's stand-in for scripts/render-verification.sh [root]. It renders
# nothing and adds one line to the file above: the directory it ran from, the
# root it was given, both with every link followed, and the
# release.provenance it read there. Like the real one it says one line on
# standard output
set -euo pipefail
root="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
mode=$(python3 -c 'import sys, yaml
with open(sys.argv[1], encoding="utf-8") as f:
    print((yaml.safe_load(f).get("release") or {}).get("provenance"))' "$root/catalogue-policy.yaml")
printf '%s\t%s\t%s\n' "$(cd "$(dirname "$0")" && pwd -P)" "$(cd "$root" && pwd -P)" "$mode" >> "$ran"
echo "render-verification: the stand-in rendered nothing, at the mode $mode"
EOF
    [ "${1:-}" != fails ] || cat <<EOF
# this root's copy fails where a seed is made: there the mode reads required
if [ "\$mode" = required ]; then
  echo "$FAILED_LINE" >&2
  exit 3
fi
EOF
    [ "${1:-}" != takes ] || {
      printf 'place=%q\nnowhere=%q\n' "$SB/seed" "$SB/nowhere"
      cat <<'EOF'
# this root's copy takes the place above while a seed is made: there the mode
# reads required, and what appears is what SEED_TEST_APPEARS names
if [ "$mode" = required ]; then
  case "${SEED_TEST_APPEARS:-}" in
    file) echo "a file that appeared while the run worked" > "$place" ;;
    directory) mkdir "$place" && echo "a file in the directory that appeared" > "$place/appeared.txt" ;;
    link) ln -s "$nowhere" "$place" ;;
  esac
fi
EOF
    }
  } | put scripts/render-verification.sh || return 1
  printf '#!/bin/sh\necho hello\n' | put scripts/hello.sh || return 1
  chmod 755 "$SB/root/scripts/render-verification.sh" "$SB/root/scripts/hello.sh"
}
# fresh: the sandbox written new and committed. $SB/root is the repository.
# $SB/seed, where the seed goes, is not there yet, and $SB/tmp, which a run
# gets as TMPDIR, is empty. Given the word fails, the root's stand-in is the
# one that fails where a seed is made, and given the word takes, the one that
# takes the place of the new directory there. Given the word commands, the
# root holds the real seed command and the real commands it builds on
fresh() { # fails, takes or commands, for a root as tools makes it with that word
  rm -rf "$SB/root" "$SB/seed" "$SB/trial" "$SB/trial-md" "$SB/tmp" "$SB/verification-ran"
  mkdir -p "$SB/root" "$SB/tmp" || return 1
  { definition alpha && definition beta && definition gamma && policy && records && pages && tools "${1:-}"; } || return 1
  git -C "$SB/root" init -q \
    && git -C "$SB/root" add -A \
    && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "the sandbox"
}
# declared: what a tree says of its two names and of its active set, read as
# YAML: four lines, the same four for the sandbox's root and for a seed
declared() { # the tree's top directory
  python3 - "$1" 2>&1 <<'PY'
import os, sys, yaml
def read(path):
    with open(os.path.join(sys.argv[1], path), encoding="utf-8") as f:
        return yaml.safe_load(f)
try:
    policy = read("catalogue-policy.yaml")
    print("verification.registry:", policy["verification"]["registry"])
    print("verification.provenance.expectations.source_repository:", policy["verification"]["provenance"]["expectations"]["source_repository"])
    print("active_set:", " ".join(policy["active_set"]))
    print("image/alpha/image.yaml, image:", read("image/alpha/image.yaml")["image"])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# names: the four lines declared prints for a tree with these two names and
# this active set
names() { # the repository, the registry namespace, the active definitions
  printf '%s\n' "verification.registry: $2" \
    "verification.provenance.expectations.source_repository: https://github.com/$1" \
    "active_set: $3" \
    "image/alpha/image.yaml, image: $2/alpha"
}
# treatments: what the root's list says of each file given, one line each: a
# word, a space and the file. The word is a record's seed word, fixture for a
# fixture, none for a file no entry names, and untracked for a file git does
# not track in the root. A path of the list is read as the rename reads it: a
# whole path, a directory with a closing slash at any depth, or a pattern whose
# star crosses no slash
treatments() { # the files, as paths under the root
  python3 - "$SB/root" "$@" 2>&1 <<'PY'
import os, re, subprocess, sys, yaml
root, files = sys.argv[1], sys.argv[2:]
def rule(path):
    pattern = re.escape(path).replace(r"\*", "[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + r"\Z")
try:
    with open(os.path.join(root, "records-and-fixtures.yaml"), encoding="utf-8") as f:
        entries = yaml.safe_load(f)["leave"]
    rules = [(rule(e["path"]), e["seed"] if e["kind"] == "record" else e["kind"]) for e in entries]
    tracked = subprocess.run(["git", "-C", root, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout.decode().split("\0")
    for name in files:
        words = [word for found, word in rules if found.match(name)]
        print(" ".join(words) or "none" if name in tracked else "untracked", name)
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# opening: the opening text of a log as it stands in a file, every line before
# the first dated entry
opening() { # the log's file
  awk -v dated="$DATED" '$0 ~ dated { exit } { print }' "$1"
}
# listed: what a list of a file holds, read as YAML: a first line that counts
# the entries under a top-level key, then one field of each entry on a line of
# its own. The revocation record is read so, by its key revocations and each
# entry's image, and the policy file by its key removed and each entry's
# repository
listed() { # the file, the key, the field
  python3 - "$@" 2>&1 <<'PY'
import sys, yaml
path, key, field = sys.argv[1:]
try:
    with open(path, encoding="utf-8") as f:
        entries = yaml.safe_load(f)[key]
    if not isinstance(entries, list):
        raise ValueError("%s is no list: %r" % (key, entries))
    print("entries:", len(entries))
    for entry in entries:
        print(field + ":", entry[field])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# pairs: what the reader of the removed list says of a tree's policy file. The
# reader is removed_pairs of scripts/definition-lib.sh, and the library is
# sourced from a tree's own copy. For each entry it prints the definition and
# its repository with a tab between them, for an empty list nothing. A list it
# cannot read it refuses with one ::error line and exit 2
pairs() { # the tree whose library is sourced, the tree whose policy file is read
  (. "$1/scripts/definition-lib.sh" && removed_pairs "$2") 2>&1
}
# want_policy: the policy file a seed is wanted to hold, written to
# $SB/want-policy. It starts from $SB/trial-policy, the policy file of the
# trial copy that sound made: what one-image-copy.sh off and
# rename-catalogue.sh make of the root's file, with nothing of the seed
# command in it. Into it goes what the seed command writes by its own rule, in
# the contract's wording, in two places. The key removed and its whole value,
# every line set in behind the key's line, are replaced by an empty list and
# one example of an entry, commented out, under the new registry namespace.
# And under the key release the value of provenance, report in the sandbox,
# reads required: only the value's own text changes, and two comment lines
# that say who set it stand directly above the key's line, set in as it is
want_policy() {
  sed -e "s|<registry namespace>|$NEW_NAMESPACE|g" > "$SB/want-removed" <<'EOF' || return 1
removed: []
# An example of an entry, made up. A real entry stands under `removed:`
# without the comment marks, and `[]` goes.
#
#  - definition: example-app
#    repository: <registry namespace>/example-app
#    date: 2027-01-15
#    reason: replaced by example-service, pull request 12
EOF
  cat > "$SB/want-mode" <<'EOF' || return 1
# Set to required by scripts/seed-catalogue.sh: what the lines above say of this
# repository's mode, they say of the catalogue this seed was made from.
EOF
  awk -v block="$SB/want-removed" -v note="$SB/want-mode" '
    /^[^ #]/ { top = $1 }
    /^removed:/ { while ((getline line < block) > 0) print line; value = 1; next }
    value && /^ / { next }
    top == "release:" && /^ +provenance: report$/ {
      match($0, /^ +/)
      while ((getline line < note) > 0) print substr($0, 1, RLENGTH) line
      sub(/report$/, "required")
    }
    { value = 0; print }
  ' "$SB/trial-policy" > "$SB/want-policy"
}
# mode: the provenance mode a policy file declares under release.provenance,
# read as YAML
mode() { # the policy file
  python3 - "$1" 2>&1 <<'PY'
import sys, yaml
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        print(yaml.safe_load(f)["release"]["provenance"])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# marks_away: the seed's policy file with the comment marks of the example
# under removed taken away, as a person does who writes the first real entry.
# "removed: []" becomes "removed:", and behind that line every line that
# starts with "#" and two spaces loses its "#", up to the first line that is
# no comment. The reader reads the policy file of a tree, so the result is
# written as the policy file of a tree of its own, $SB/marks-taken-away,
# outside the seed
marks_away() {
  mkdir -p "$SB/marks-taken-away" && awk '
    /^removed: \[\]$/ { print "removed:"; behind = 1; next }
    behind && !/^#/ { behind = 0 }
    behind && /^#  / { sub(/^#/, "") }
    { print }
  ' "$SB/seed/catalogue-policy.yaml" > "$SB/marks-taken-away/catalogue-policy.yaml"
}
# dangling: the relative links of a tree's Markdown files that lead nowhere,
# one line each: the file, a colon and the link's target. Read are the inline
# links, "](target)", of every .md file git tracks in the tree, outside HTML
# comments. A target with a scheme and one that is a fragment alone are no
# paths. A path is read from the file's own directory with its fragment left
# off, and it leads somewhere when the tree holds a file or a directory there
dangling() { # the tree's top directory
  python3 - "$1" 2>&1 <<'PY'
import os, re, subprocess, sys
tree = sys.argv[1]
try:
    names = subprocess.run(["git", "-C", tree, "ls-files", "-z", "--", "*.md"], stdout=subprocess.PIPE, check=True).stdout.decode().split("\0")
    for name in filter(None, names):
        with open(os.path.join(tree, name), encoding="utf-8") as f:
            text = re.sub(r"<!--.*?-->", "", f.read(), flags=re.DOTALL)
        for target in re.findall(r"\]\(([^)\s]+)\)", text):
            path = target.split("#", 1)[0]
            if not path or re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", path):
                continue
            if not os.path.exists(os.path.join(tree, os.path.dirname(name), path)):
                print(name + ": " + target)
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# entries: the entries of a track registry in the shape of conductor/tracks.md,
# one line each: the mark in its brackets and the track's id. An entry is a
# heading "### [mark] <id>: <title>", an empty line, and the three lines
# Description, Priority and Folder, the Folder a link to the track's folder
# under ./tracks/. A heading of level three that is no such entry gets a line
# that starts "no entry:"
entries() { # the registry's file
  awk '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) if (line[i] ~ /^### /) {
        if (line[i] !~ /^### \[[ ~x]\] [a-z0-9-]+_[0-9]+: [^ ]/) { print "no entry: " line[i]; continue }
        id = substr(line[i], 9); sub(/: .*/, "", id)
        folder = "**Folder:** [./tracks/" id "/](./tracks/" id "/)"
        if (line[i + 1] != "" || line[i + 2] !~ /^\*\*Description:\*\* [^ ]/ || line[i + 3] !~ /^\*\*Priority:\*\* [^ ]/ || line[i + 4] != folder)
          print "no entry: " id ": its heading is not followed by an empty line and the lines Description, Priority and Folder"
        else print substr(line[i], 5, 3) " " id
      }
    }
  ' "$1"
}
# rows: the table under one heading of level two, in a file in the shape of
# the track registries: a first line that counts the cells of the table's
# head, then for each row behind the head a line that counts its cells and
# gives its first cell
rows() { # the file, the heading
  awk -v heading="$2" '
    /^## / { here = ($0 == heading); head = 0; next }
    here && /^\|/ {
      cells = gsub(/\|/, "|") - 1
      if (!head) { print "head: " cells " cells"; head = 1 }
      else if ($0 !~ /^\| --- \|/) { split($0, cell, / *\| */); print cells " cells: " cell[2] }
    }
  ' "$1"
}
# checked: a revocation record held to its schema by yamale, run from a tree's
# top directory as validate.yml runs it. The exit status is yamale's. What it
# says is passed on, but for the lines of a Python traceback: yamale ends in
# one when the file is no YAML, and the error's own lines behind it say why
checked() { # the tree's top directory, the schema, the record
  (cd "$1" && yamale -s "$2" "$3" 2>&1) | grep -v -e '^Traceback' -e '^  File ' -e '^    '
  return "${PIPESTATUS[0]}"
}
# sums: what a tree holds on disk, .git aside, one line each, in the order of
# the paths: for a file its checksum and its path, for anything else its kind
# in one letter and its path. Two such lists are the same when no file was
# added, taken away or written
sums() { # the tree's top directory
  (cd "$1" && find . -name .git -prune -o -type f -exec sha256sum {} + -o -printf '%y  %p\n' | LC_ALL=C sort -k 2) 2>&1
}
# left_in_tmp: what the directory a run gets as TMPDIR holds, one path a line,
# and nothing when it is empty. fresh makes that directory new, so a run that
# removes what it made there leaves it empty
left_in_tmp() {
  if [ ! -d "$SB/tmp" ]; then echo "the directory itself is gone"
  else (cd "$SB/tmp" && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort) 2>&1; fi
}
# apart: whether a run built the seed apart from the new directory, read from
# the line the stand-in added: the seed's own script ran once, from a scripts
# directory that lay under the run's TMPDIR. Prints nothing when that holds,
# and what does not hold otherwise
apart() {
  local ran_from tmp
  tmp=$(cd "$SB/tmp" 2> /dev/null && pwd -P)
  if [ ! -f "$SB/verification-ran" ]; then
    echo "the seed's scripts/render-verification.sh did not run: the stand-in added no line"
  elif [ "$(wc -l < "$SB/verification-ran")" != 1 ]; then
    echo "the seed's scripts/render-verification.sh ran $(wc -l < "$SB/verification-ran") times, wanted once"
  else
    # the line's first part is the directory the script ran from, every link followed
    IFS=$TAB read -r ran_from _ < "$SB/verification-ran"
    case "$ran_from" in
      "$tmp"/*/scripts) ;;
      *) echo "the seed's scripts/render-verification.sh ran from $ran_from, wanted a scripts directory under the run's TMPDIR, $tmp: the seed is to be built in a directory of the command's own there and moved to the new directory as the last step" ;;
    esac
  fi
}
# sound: the commands the seed command builds on, run on the sandbox before the
# command is judged. The lint passes on the root. one-image-copy.sh off writes
# a trial copy of it, and rename-catalogue.sh, given that copy as its root,
# writes the two new names into it. The stand-in render-verification.sh runs on
# the root and adds its one line. The trial copy and that line are then
# deleted. Of the trial copy its policy file is kept, as $SB/trial-policy, and
# the Markdown files git tracks in it, under $SB/trial-md by their paths:
# what copy and rename make of each, with nothing of the seed command in it.
# What the rename printed on standard output there is kept as
# $SB/trial-renamed: the shape of its lines, not their counts, for a seed has
# fewer files than the trial copy by the time it is renamed.
# trial_declares says what the renamed copy declares, in the four lines of
# declared. The new registry namespace is $NEW_NAMESPACE, or the one given.
# unsound is empty, or it says what did not hold
sound() { # the new registry namespace, when it is another one
  local said namespace=${1:-$NEW_NAMESPACE}
  unsound=""
  said=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1) \
    || unsound+="lint-seed-treatments.sh does not pass on the root:$NL$said$NL"
  rm -rf "$SB/trial" "$SB/trial-policy" "$SB/trial-md" "$SB/trial-renamed"
  if ! said=$("$HERE/one-image-copy.sh" off "$SB/trial" "$SB/root" 2>&1); then
    unsound+="one-image-copy.sh off writes no copy of the root:$NL$said$NL"
  elif ! said=$("$HERE/rename-catalogue.sh" "$NEW_REPOSITORY" "$namespace" "$SB/trial" 2>&1 > "$SB/trial-renamed"); then
    unsound+="rename-catalogue.sh does not write $NEW_REPOSITORY and $namespace into a copy of the root:$NL$(cat "$SB/trial-renamed" 2> /dev/null)$NL$said$NL"
  elif ! said=$(cp "$SB/trial/catalogue-policy.yaml" "$SB/trial-policy" 2>&1); then
    unsound+="the policy file of the trial copy cannot be kept:$NL$said$NL"
  elif ! said=$(mkdir "$SB/trial-md" && cd "$SB/trial" && git ls-files -z -- '*.md' | xargs -0 cp --parents -t "$SB/trial-md" 2>&1); then
    unsound+="the Markdown files of the trial copy cannot be kept:$NL$said$NL"
  fi
  trial_declares=$(declared "$SB/trial")
  rm -rf "$SB/trial"
  rm -f "$SB/verification-ran"
  said=$("$SB/root/scripts/render-verification.sh" "$SB/root" 2>&1) \
    || unsound+="the stand-in scripts/render-verification.sh does not run on the root:$NL$said$NL"
  { [ -f "$SB/verification-ran" ] && [ "$(wc -l < "$SB/verification-ran")" = 1 ]; } \
    || unsound+="the stand-in scripts/render-verification.sh did not add its one line$NL"
  rm -f "$SB/verification-ran"
  unsound=${unsound%"$NL"}
}
# caller_config: a git configuration for the caller of a run, written to
# $SB/gitconfig. A case gives it to a run as GIT_CONFIG_GLOBAL, in the place
# of the real caller's own. It says three things a seed's commit must not
# follow. The default branch is trunk. Every commit is signed: the signer,
# $SB/signer, stands in for gpg and signs whatever it is given with made-up
# text, so no key is needed and a commit made with signing on carries a
# signature on any machine. And hooks are read from $SB/hooks, whose one hook,
# prepare-commit-msg, adds $HOOK_LINE to the message of every commit. All of
# it lies beside the root, so no run copies it
caller_config() {
  rm -rf "$SB/gitconfig" "$SB/signer" "$SB/hooks"
  mkdir "$SB/hooks" || return 1
  cat > "$SB/signer" <<'EOF' || return 1
#!/usr/bin/env bash
# Stands in for gpg as git calls it to sign a commit. It reads what is to be
# signed, says on standard error that a signature was made, in the words git
# looks for, and prints a signature that is made up
cat > /dev/null
printf '%s\n' '[GNUPG:] BEGIN_SIGNING' '[GNUPG:] SIG_CREATED D 1 8 00 0 made-up' >&2
printf '%s\n' '-----BEGIN PGP SIGNATURE-----' '' 'made up' '-----END PGP SIGNATURE-----'
EOF
  cat > "$SB/hooks/prepare-commit-msg" <<EOF || return 1
#!/usr/bin/env bash
# git gives the file that holds the commit's message as the first argument
echo "$HOOK_LINE" >> "\$1"
EOF
  chmod +x "$SB/signer" "$SB/hooks/prepare-commit-msg" || return 1
  git config --file "$SB/gitconfig" init.defaultBranch trunk \
    && git config --file "$SB/gitconfig" commit.gpgsign true \
    && git config --file "$SB/gitconfig" gpg.program "$SB/signer" \
    && git config --file "$SB/gitconfig" core.hooksPath "$SB/hooks"
}
# formless: the records of the root's list that are to start empty and whose
# path, as the list writes it, is none of the five in $FORMS, one path a line,
# in the list's order. Read as YAML. It prints nothing where every such
# record has a form
formless() {
  # shellcheck disable=SC2086  # the five paths, one word each
  python3 - "$SB/root/records-and-fixtures.yaml" $FORMS 2>&1 <<'PY'
import sys, yaml
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        for entry in yaml.safe_load(f)["leave"]:
            if entry.get("kind") == "record" and entry.get("seed") == "start-empty" and entry["path"] not in sys.argv[2:]:
                print(entry["path"])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# named_twice: the files git tracks in the root that two entries of the list
# name with two treatments, one line each, in the order git lists the files.
# A line holds the file, then the first entry that names it and the first
# later one with another treatment, each by its path as the list writes it
# and its word, all parted by tabs. The word is a record's seed word, and
# keep for a fixture, which a seed keeps. A path is read as treatments reads
# it. It prints nothing where no file is named so
named_twice() {
  python3 - "$SB/root" 2>&1 <<'PY'
import os, re, subprocess, sys, yaml
root = sys.argv[1]
def rule(path):
    pattern = re.escape(path).replace(r"\*", "[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + r"\Z")
try:
    with open(os.path.join(root, "records-and-fixtures.yaml"), encoding="utf-8") as f:
        entries = yaml.safe_load(f)["leave"]
    rules = [(rule(e["path"]), e["path"], e["seed"] if e["kind"] == "record" else "keep") for e in entries]
    tracked = subprocess.run(["git", "-C", root, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout.decode().split("\0")
    for name in tracked:
        named = [(path, word) for found, path, word in rules if name and found.match(name)]
        for path, word in named[1:]:
            if word != named[0][1]:
                print(name, named[0][0], named[0][1], path, word, sep="\t")
                break
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# record_entry: one more entry for a list, as the text of its four lines: a
# record with the path and the seed word given
record_entry() { # the path; the seed word
  printf '  - path: %s\n    kind: record\n    seed: %s\n    reason: written for one run of the suite\n' "$1" "$2"
}
# named_files: what each entry of the root's list names in the root, one line
# an entry, in the list's order: the number of files git tracks there that
# the entry names, its word, and its path, parted by single spaces. The word
# is a record's seed word, and fixture for a fixture. A path is read as
# treatments reads it. So a line that starts with 0 is an entry that names no
# tracked file
named_files() {
  python3 - "$SB/root" 2>&1 <<'PY'
import os, re, subprocess, sys, yaml
root = sys.argv[1]
def rule(path):
    pattern = re.escape(path).replace(r"\*", "[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + r"\Z")
try:
    with open(os.path.join(root, "records-and-fixtures.yaml"), encoding="utf-8") as f:
        entries = yaml.safe_load(f)["leave"]
    tracked = subprocess.run(["git", "-C", root, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout.decode().split("\0")
    for e in entries:
        found = rule(e["path"])
        print(sum(1 for name in tracked if name and found.match(name)), e["seed"] if e["kind"] == "record" else e["kind"], e["path"])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# tally: the records of the root's list counted, read as YAML, on one line:
# the entries of kind record, then those of them whose seed word is keep,
# start-empty and leave-out
tally() {
  python3 - "$SB/root/records-and-fixtures.yaml" 2>&1 <<'PY'
import sys, yaml
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        records = [entry for entry in yaml.safe_load(f)["leave"] if entry["kind"] == "record"]
    print(len(records), *(sum(1 for entry in records if entry["seed"] == word) for word in ("keep", "start-empty", "leave-out")))
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# beside: a directory of the sandbox's own, $SB/beside, that stands in for the
# directory the command sits in. Every file beside the real command is linked
# there, the command itself too, so the command called through it finds the
# commands it builds on as it does at home. Three are not linked but wrapped.
# rename-catalogue.sh there calls the real one with what it was given, passes
# on what that prints and its exit status, and adds its standard output to
# $SB/rename-said as well. So a case can hold what the command prints against
# the rename's own lines of that very run. one-image-copy.sh there adds a line
# to $SB/copy-called and then is the real one. Each of the two files is there
# only when its command was called, so a case can tell that a run did no work.
# lint-seed-treatments.sh there adds a line to $SB/lint-called and then is the
# real one. The line says whether the copy had been called by then, and behind
# a tab the words the lint was given. So a case can tell that the lint was
# called, how often, on which root, and that it came before the copy
beside() {
  rm -rf "$SB/beside" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
  { mkdir "$SB/beside" && ln -s "$HERE"/* "$SB/beside/" && rm -f "$SB/beside/rename-catalogue.sh" "$SB/beside/one-image-copy.sh" "$SB/beside/lint-seed-treatments.sh"; } || return 1
  {
    printf '#!/usr/bin/env bash\nreal=%q\ncalled=%q\ncopied=%q\n' "$HERE/lint-seed-treatments.sh" "$SB/lint-called" "$SB/copy-called"
    cat <<'EOF'
# Stands in the place of lint-seed-treatments.sh beside the seed command: it
# says in the first file above that it was called, before or after the copy,
# and with which words, and then it is the real one, with the same words
if [ -e "$copied" ]; then when="after the copy"; else when="before the copy"; fi
printf '%s\t%s\n' "$when" "$*" >> "$called"
exec "$real" "$@"
EOF
  } > "$SB/beside/lint-seed-treatments.sh" || return 1
  {
    printf '#!/usr/bin/env bash\nreal=%q\ncalled=%q\n' "$HERE/one-image-copy.sh" "$SB/copy-called"
    cat <<'EOF'
# Stands in the place of one-image-copy.sh beside the seed command: it says
# in the file above that it was called, and then it is the real one, with the
# same arguments
echo "one-image-copy.sh $*" >> "$called"
exec "$real" "$@"
EOF
  } > "$SB/beside/one-image-copy.sh" || return 1
  {
    printf '#!/usr/bin/env bash\nreal=%q\nsaid=%q\n' "$HERE/rename-catalogue.sh" "$SB/rename-said"
    cat <<'EOF'
# Stands in the place of rename-catalogue.sh beside the seed command: the
# real one runs with the same arguments, and its standard output goes on to
# the caller and into the file above. pipefail: the exit status is the real
# one's
set -o pipefail
"$real" "$@" | tee -a "$said"
EOF
  } > "$SB/beside/rename-catalogue.sh" || return 1
  chmod +x "$SB/beside/rename-catalogue.sh" "$SB/beside/one-image-copy.sh" "$SB/beside/lint-seed-treatments.sh"
}
# run: the command on the sandbox, with the two new names and the made-up day.
# The new registry namespace is $NEW_NAMESPACE, or the one given. The new
# directory is given by its whole path, $SB/seed. With a second word it is
# given as that word, as a caller standing in $SB writes it, and the run
# starts in $SB. rc is its exit status, $SB/out its standard output, $SB/err
# its standard error, seen both
run() { # the new registry namespace, when it is another one; the new directory as a caller in $SB writes it
  (
    if [ -n "${2:-}" ]; then cd "$SB" || exit 1; fi
    TMPDIR="$SB/tmp" DHC_TODAY="$TODAY" "$SEED" "${2:-$SB/seed}" "$NEW_REPOSITORY" "${1:-$NEW_NAMESPACE}" "$SB/root"
  ) > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
}
# spied: run, with the command called through the directory beside wrote. The
# words are run's. SEED names the real command again right after
spied() { # as run
  local real=$SEED
  SEED="$SB/beside/seed-catalogue.sh"
  run "$@"
  SEED=$real
}
# with_words: the command called through the directory beside wrote, with the
# words given and no other, each as it is, an empty one too. The caller stands
# in $SB/stand, so a name that is no whole path is read from there. The day
# and TMPDIR are run's, and so are rc, $SB/out, $SB/err and seen. Where
# CALLED_AS is set for the call, the command is called by the path it names
# and not through the directory of beside. Where STANDS_IN is set for the
# call, the caller stands in the directory it names and not in $SB/stand
with_words() { # the words for the command, as the caller writes them
  (
    cd "${STANDS_IN:-$SB/stand}" || exit 1
    TMPDIR="$SB/tmp" DHC_TODAY="$TODAY" "${CALLED_AS:-$SB/beside/seed-catalogue.sh}" "$@"
  ) > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
}
# there: what stands at a path, said so that two sayings are the same only
# when the thing is of the same kind and holds the same bytes. A file is said
# by its checksum. A directory is said by every path under it, .git too, a
# file with its checksum and anything else with its kind in one letter. A
# link is said by the text it holds, and below that by what it leads to, or
# that it leads nowhere. A path with nothing at it is said so
there() { # the path
  if [ -L "$1" ]; then
    echo "a link that holds the text $(readlink "$1")"
    if [ -e "$1" ]; then there "$(realpath "$1")" | sed 's/^/  /'; else echo "  which leads nowhere"; fi
  elif [ -d "$1" ]; then
    echo "a directory, and under it:"
    (cd "$1" && find . -mindepth 1 \( -type f -exec sha256sum {} + \) -o -printf '%y  %p\n' | LC_ALL=C sort -k 2) 2>&1
  elif [ -f "$1" ]; then echo "a file with the checksum $(sha256sum < "$1" 2>&1)"
  elif [ -e "$1" ]; then echo "neither a file, a directory nor a link"
  else echo "nothing"; fi
}
# before_refusal and refused: the frame every refusal has, held around one
# run. A case calls before_refusal with the place of the new directory right
# before the run, then makes the run, then calls refused with a word for the
# run and the refusal's line, whole:
#   before_refusal "$SB/seed"; run; refused "the word" "::error::seed-catalogue: ... (Req 7.40)"
# before_refusal notes the root's commit, what git status says there, the
# checksums of its files, and what stands at the place. refused holds the run
# just made against the frame: exit 2, standard output empty, the last line
# of standard error is the line given, the place holds what it held, be that
# something or nothing, the directory the run had as TMPDIR is empty, and the
# root is as it was in its commit, its git status and its files. As it was
# means as it stood right before the run: a change there that is not
# committed is noted with the rest and is to stand untouched. What does not
# hold is added to wrong, each line led by the word. Two things can be said
# differently, for a refusal that comes after work was done because something
# appeared at the place meanwhile. before_refusal takes a second word, a file
# with what there is to say of the place after the run, in the place of what
# stands there before it. And refused takes the third word late: standard
# output may then hold lines, the rename's, and is held only not to hold the
# closing line
before_refusal() { # the place of the new directory; a file with what there says of the place after the run, when that is not what stands there now
  place=$1
  noted=$(git -C "$SB/root" rev-parse HEAD 2>&1)
  # --no-optional-locks: the question writes nothing into the repository it asks
  git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all > "$SB/noted-status" 2>&1
  sums "$SB/root" > "$SB/noted-root"
  if [ -n "${2:-}" ]; then cat "$2" > "$SB/noted-place"; else there "$place" > "$SB/noted-place"; fi
}
refused() { # a word for the run; the refusal's line, whole; late, for a refusal that comes after work was done
  local said
  [ "$rc" -eq 2 ] || wrong+=("$1: exit=$rc, wanted 2, a refusal")
  if [ "${3:-}" = late ]; then
    said=$(grep '^seed-catalogue: wrote ' "$SB/out")
    [ -z "$said" ] || wrong+=("$1: standard output holds the closing line, which says that a seed was written:" "$said")
  else
    [ ! -s "$SB/out" ] || wrong+=("$1: standard output is not empty, $(wc -l < "$SB/out") line(s), the first of them:" "$(head -n 2 "$SB/out")")
  fi
  said=$(tail -n 1 "$SB/err")
  [ "$said" = "$2" ] || wrong+=("$1: the last line of standard error is not the refusal's line (wanted, then printed):" "$2" "$said")
  nothing_left "$1"
}
# nothing_left: what holds after every run that wrote no seed, a refusal and
# a failed write alike. The place holds what before_refusal noted, the
# directory the run had as TMPDIR is empty, and the root is as it was in its
# commit, its git status and its files. refused ends with it, and a case
# calls it by itself after a run whose exit status is not 2. What does not
# hold is added to wrong, led by the word
nothing_left() { # a word for the run
  local said
  said=$(there "$place" | diff "$SB/noted-place" - 2>&1) \
    || wrong+=("$1: the place of the new directory does not hold what it is to hold after the run, $(grep -c '^[<>]' <<< "$said") line(s) differ, the first of them (< wanted, > there):" "$(grep '^[<>]' <<< "$said" | head -n 6)")
  said=$(left_in_tmp)
  [ -z "$said" ] || wrong+=("$1: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$said") path(s), the first of them:" "$(head -n 6 <<< "$said")")
  root_kept "$1"
}
# root_kept: the root is as before_refusal noted it right before the run. It
# has the same commit. git status says the same lines, so a change that was
# not committed stands as it stood, staged or not, and a file git does not
# track is still named. And it holds the same files with the same bytes.
# nothing_left ends with it, and a case calls it by itself after a run that
# wrote a seed. What does not hold is added to wrong, led by the word
root_kept() { # a word for the run
  local said
  said=$(git -C "$SB/root" rev-parse HEAD 2>&1)
  [ "$said" = "$noted" ] || wrong+=("$1: the root's commit is $said afterwards, it was $noted")
  # --no-optional-locks: the question writes nothing into the repository it asks
  said=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1 | diff "$SB/noted-status" - 2>&1) \
    || wrong+=("$1: git status in the root does not say what it said before the run, $(grep -c '^[<>]' <<< "$said") line(s) differ, the first of them (< before, > after):" "$(grep '^[<>]' <<< "$said" | head -n 6)")
  said=$(sums "$SB/root" | diff "$SB/noted-root" - 2>&1) \
    || wrong+=("$1: the root's files are not as they were, by checksum and path, $(grep -c '^[<>]' <<< "$said") line(s) differ, the first of them (< before, > after):" "$(grep '^[<>]' <<< "$said" | head -n 6)")
}
# nothing_done: a refusal that comes before anything is written did no work.
# Held on a run made by spied, on a root with the usual stand-in: the copy was
# not made, the rename was not called, and the seed's
# scripts/render-verification.sh added no line. What does not hold is added to
# wrong, led by the word
nothing_done() { # a word for the run
  [ ! -e "$SB/copy-called" ] || wrong+=("$1: one-image-copy.sh was called before the refusal: $(cat "$SB/copy-called")")
  [ ! -e "$SB/rename-said" ] || wrong+=("$1: rename-catalogue.sh was called before the refusal")
  [ ! -e "$SB/verification-ran" ] || wrong+=("$1: the seed's scripts/render-verification.sh ran before the refusal")
}
# linted: the run called lint-seed-treatments.sh beside the command once,
# before the copy, with the root as its one word. Held on a run made by spied.
# What does not hold is added to wrong, led by the word
linted() { # a word for the run
  local said
  said=$(cat "$SB/lint-called" 2> /dev/null)
  [ "$said" = "before the copy$TAB$SB/root" ] \
    || wrong+=("$1: lint-seed-treatments.sh beside the command was not called once, before the copy, with the root as its one word. Its calls, each with when it came and its words:" "${said:-none}")
}
# not_run: says in plain words that the script was never there to judge
not_run() { # case name -> true, the case failed, when the script could not run
  if [ ! -e "$SEED" ]; then fail "$1" "the script is missing: no $SEED (exit=$rc)"
  elif [ "$rc" -eq 127 ]; then fail "$1" "exit=127: the script, or a command it calls, was not found" "$seen"
  else return 1; fi
}

# 1: a seed is written (Req 7.38). The command copies the root, switches off
# every definition but the first, and writes the two new names. So the new
# directory holds the root's files: a plain script arrives byte for byte, with
# its executable bit. The seed's policy file declares the new registry
# namespace and the new repository's address, and its active set is alpha
# alone. Both are read as YAML and not by a search for text, which a comment
# would satisfy. A definition's image: line is under the new namespace too: the
# names are written in every file, not only where they are declared. What
# becomes of the records and the lists, and what the run prints, is held by
# later cases.
name="1: a seed is written: exit 0, a plain script of the root byte for byte with its mode, the two new names declared in the seed's policy file, alpha alone active, a definition's image: line under the new namespace"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
have=$(declared "$SB/root")
mode=$(stat -c %a "$SB/root/scripts/hello.sh" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ "$mode" != 755 ] || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" "commits: $commits" \
    "scripts/hello.sh: mode $mode" "the root declares:" "$have" ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -d "$SB/seed" ] || [ -L "$SB/seed" ]; then fail "$name" "exit=0, but the new directory $SB/seed is no directory" "$seen"
  else
    wrong=()
    cmp -s "$SB/root/scripts/hello.sh" "$SB/seed/scripts/hello.sh" || wrong+=("scripts/hello.sh: missing from the seed or its content differs")
    mode=$(stat -c %a "$SB/seed/scripts/hello.sh" 2>&1)
    [ "$mode" = 755 ] || wrong+=("scripts/hello.sh: mode $mode in the seed, wanted 755")
    differs=$(diff <(names "$NEW_REPOSITORY" "$NEW_NAMESPACE" alpha) <(declared "$SB/seed")) \
      || wrong+=("the seed does not declare the two new names with alpha alone active (< wanted, > in the seed)" "$differs")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 2: each record is treated as the list declares (Req 7.38). The seed's list is
# the copy's records-and-fixtures.yaml, and a path there is read as the rename
# reads it, against the names git gives. A record with seed: leave-out is not
# in the seed: its file is gone from the disk, and git no longer names it
# there. The three ways to write a path are run. A directory with a closing
# slash names every file under it at any depth: docs/archive/ with one file,
# and conductor/tracks/ with one file in a track's directory and one a
# directory deeper. A pattern's star crosses no slash:
# triage/accepted-risk/*.yaml takes alpha.yaml, and leaves README.md beside it
# and old/alpha.yaml one directory deeper. A whole path names that file alone:
# notes/old.md goes and notes/old.md.txt stays. A record with seed: keep and a
# fixture are byte for byte the root's. Each of those two holds the former
# repository's name, so the case also shows that the rename left them as
# written: a file it wrote would differ. The table below names every file the
# case judges with what the list says of it, and the sandbox is held against
# the table before the command runs. What becomes of a record that starts
# empty, what the run prints and what the seed's history holds is held by later
# cases.
name="2: each record as the list declares: a leave-out file is gone from the seed's disk and from its git ls-files, named by a directory at any depth, by a pattern or by its whole path; a neighbour no entry names stays; a kept record and a fixture are byte for byte the root's, the former repository's name in them"
table='leave-out docs/archive/first-plan.md
leave-out conductor/tracks/first-track_20261101/spec.md
leave-out conductor/tracks/first-track_20261101/notes/review.md
leave-out triage/accepted-risk/alpha.yaml
none triage/accepted-risk/README.md
none triage/accepted-risk/old/alpha.yaml
leave-out notes/old.md
none notes/old.md.txt
keep docs/decisions/0001-one-namespace.md
fixture scripts/hello_test.sh'
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
files=()
while read -r _ file; do files+=("$file"); done <<< "$table"
have=$(treatments "${files[@]}")
unnamed=""
for file in docs/decisions/0001-one-namespace.md scripts/hello_test.sh; do
  grep -qF -- "$FORMER_REPOSITORY" "$SB/root/$file" 2> /dev/null || unnamed+="$file does not hold the former repository's name, $FORMER_REPOSITORY$NL"
done
unnamed=${unnamed%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ "$have" != "$table" ] || [ -n "$unnamed" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  differs=$(diff <(echo "$table") <(echo "$have"))
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "what the root's list says of the case's files, against the case's table (< the table, > the list):" "${differs:-the same}" \
    ${unnamed:+"$unnamed"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    listed=$(git -C "$SB/seed" ls-files 2>&1) || wrong+=("git ls-files does not run in the seed:" "$listed")
    while read -r word file; do
      case "$word" in
        leave-out)
          where=""
          if [ -e "$SB/seed/$file" ] || [ -L "$SB/seed/$file" ]; then where="on its disk"; fi
          if grep -qxF -- "$file" <<< "$listed"; then where="${where:+$where and }in its git ls-files"; fi
          [ -z "$where" ] || wrong+=("$file: listed as leave-out, but the seed holds it, $where") ;;
        none)
          cmp -s "$SB/root/$file" "$SB/seed/$file" || wrong+=("$file: no entry names it, but it is missing from the seed or its content differs") ;;
        keep | fixture)
          if [ ! -f "$SB/seed/$file" ]; then wrong+=("$file: listed as $word, but it is not in the seed")
          elif ! cmp -s "$SB/root/$file" "$SB/seed/$file"; then
            wrong+=("$file: listed as $word, but it is not byte for byte the root's (< root, > seed)" "$(diff "$SB/root/$file" "$SB/seed/$file" 2>&1)")
          fi ;;
      esac
    done <<< "$table"
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 3: the seed's log starts with one entry (Req 7.38, 7.39). The source's
# entries tell what happened to the source's images, and a new catalogue has
# published none, so its log holds none of them. It keeps the opening text,
# every line before the first dated entry: the rules a log holds itself to
# are no event. That text holds a heading of level two with no day, which
# stays, so a log cut at its first "## " line would lose the rules. Behind the
# opening text stands one entry, the contract's, word for word. It says where
# the tree comes from: the day, the source repository and the source commit.
# The day is DHC_TODAY and not the wall clock's. The repository is the former
# name, acme/catalogue: the log is in the list, so the rename leaves it as
# written. The commit is the root's HEAD, all 40 hex digits. The root has no
# change that is not committed, so the sentence ends behind the commit. The
# wanted file is built here from the sandbox's opening text and the contract's
# wording, and held against the seed's file whole, so a difference shows as a
# diff. Three more checks say plainly what a diff would leave to be worked
# out: the opening text is the root's, there is one dated entry, and no phrase
# of the source's three entries is left. What becomes of the ledger and of the
# lists, and what the run prints, is held by later cases.
name="3: the seed's log: the root's opening text with its heading without a day, then exactly one dated entry, the contract's, with the day, the source repository and the source commit, and no phrase of the source's own entries"
phrases=("A quiet first scan" "the drill fixture goes" "beta waits for its fix")
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
said=$(treatments triage/LOG.md)
unfit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
[ "$said" = "start-empty triage/LOG.md" ] || unfit+="the root's list does not say start-empty of triage/LOG.md: $said$NL"
differs=$(diff <(log_opening) <(opening "$SB/root/triage/LOG.md" 2>&1)) \
  || unfit+="the root's log does not open with the text the sandbox writes (< written, > read back):$NL$differs$NL"
log_opening | grep -qxF -- '## Rules this log holds itself to' || unfit+="the opening text holds no heading of level two without a day$NL"
entries=$(grep -c -- "$DATED" "$SB/root/triage/LOG.md" 2>&1)
[ "$entries" = 3 ] || unfit+="the root's log has $entries dated entries, wanted 3$NL"
for phrase in "${phrases[@]}"; do
  holders=$(git -C "$SB/root" grep -lF -e "$phrase" 2>&1 | paste -sd ' ' -)
  [ "$holders" = triage/LOG.md ] || unfit+="'$phrase' is not held by the root's triage/LOG.md alone, but by: ${holders:-no file}$NL"
done
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  # the wanted file: the opening text, then the contract's entry with its
  # three values written in
  {
    log_opening
    sed -e "s|<day>|$TODAY|g" -e "s|<source repository>|$FORMER_REPOSITORY|g" -e "s|<source commit>|$commit|g" <<'EOF'
## <day>: this catalogue starts as a seed of <source repository>

*Images: none. Req 7.38 and 7.39.*

**The source.** `scripts/seed-catalogue.sh` wrote this tree on <day> from
`<source repository>` at commit <source commit>. The log, the evidence of the ledger,
the triage decisions and the tracks of that catalogue stay in that repository.

**What a first release still has to make.** Four things stay a person's:

- the control digest of the first release (`verification.control` in
  `catalogue-policy.yaml`, Req 2.24): the one written there is the source's
- the chart pins: they name tags and digests the source published
- who reviews (`CODEOWNERS`)
- the secrets and settings GitHub keeps, which `scripts/preflight.sh` reads
EOF
  } > "$SB/want-log"
  run
  log="$SB/seed/triage/LOG.md"
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$log" ]; then fail "$name" "the seed has no triage/LOG.md" "$seen"
  else
    wrong=()
    differs=$(diff <(opening "$SB/root/triage/LOG.md") <(opening "$log")) \
      || wrong+=("triage/LOG.md: the lines before the first dated entry, the heading without a day among them, are not the root's (< root, > seed)" "$differs")
    entries=$(grep -c -- "$DATED" "$log")
    [ "$entries" = 1 ] || wrong+=("triage/LOG.md: $entries dated entries, wanted 1")
    differs=$(diff "$SB/want-log" "$log") \
      || wrong+=("triage/LOG.md: the file is not the opening text and then the seed's one entry (< wanted, > in the seed)" "$differs")
    for phrase in "${phrases[@]}"; do
      if grep -qF -e "$phrase" "$log"; then wrong+=("triage/LOG.md: still holds '$phrase', a phrase of the source's own entries"); fi
    done
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 4: the seed's ledger starts with no mechanism exercised (Req 7.38, 7.39). The
# ledger says for every criterion when its mechanism first ran live in this
# catalogue, and in a new catalogue none has. So every row reads unexercised,
# its day is taken out, and its evidence says what it waits for. The criterion,
# the mechanism and who induces the exercise stay as they stood. The six rows
# of the sandbox show every kind the contract names:
#   1.1 exercised: it awaits its first exercise here, and names the source and
#       the day it was exercised there
#   1.2 defect: the same, and says that the exercise there showed a defect
#   1.3 unexercised, carried to the successor: the seed is that successor, so
#       the reason reads awaiting, with the rest of it as written
#   2.1 unexercised, awaiting: as written
#   2.3 unexercised, harms consumers: as written
#   2.4 a drill: it awaits its first exercise here, not exercised in the source
# The paragraph that starts "Seeded on " tells where the source's ledger came
# from. It is replaced by the contract's, with the day, the source repository
# and the source commit. Every other line is the root's. The wanted file is
# built here from the root's file: that paragraph and the six rows are taken
# from the contract's wording, written out below, and the whole is held against
# the seed's file, so a difference shows as a diff. The ledger's own check then
# runs on the seed. It passed on the root because three rows cite a dated entry
# of the root's log. The seed's log has none of those entries, and no row needs
# one any more: the check passes and counts six rows unexercised. A ledger with
# no "Seeded on " paragraph, the lists and what the run prints are held by
# later cases.
name="4: the seed's ledger: every row reads unexercised with no day and the evidence the contract gives its kind, the paragraph that starts 'Seeded on' is the seed's, every other line is the root's, and lint-live-evidence.sh passes on the seed with all 6 rows unexercised"
ledger=docs/live-evidence.md
counted="lint-live-evidence: 6 criteria, one ledger row each"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
said=$(treatments "$ledger")
unfit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
[ "$said" = "start-empty $ledger" ] || unfit+="the root's list does not say start-empty of $ledger: $said$NL"
linted=$("$HERE/lint-live-evidence.sh" "$SB/root" 2>&1); lint_rc=$?
if [ "$lint_rc" -ne 0 ] || [ "$(tail -n 1 <<< "$linted")" != "$counted (1 exercised, 1 defect, 1 drill, 3 unexercised)" ]; then
  unfit+="lint-live-evidence.sh on the root: exit=$lint_rc, wanted 0 and a last line that counts 1 exercised, 1 defect, 1 drill, 3 unexercised:$NL$linted$NL"
fi
seeded=$(grep -c '^Seeded on ' "$SB/root/$ledger" 2>&1)
[ "$seeded" = 1 ] || unfit+="the root's ledger has $seeded line(s) that start 'Seeded on ', wanted 1$NL"
# the contract's paragraph, with its three values written in
sed -e "s|<day>|$TODAY|g" -e "s|<source repository>|$FORMER_REPOSITORY|g" -e "s|<source commit>|$commit|g" > "$SB/want-seeded" <<'EOF'
Seeded on <day> by `scripts/seed-catalogue.sh` from `<source repository>` at commit
<source commit>. No mechanism has run in this catalogue yet, so every row reads
`unexercised`; a row that was exercised in the source names the day. A run, an issue, a
pull request or a LOG entry a row still names is the source's.
EOF
# the six rows as the contract writes each kind
sed -e "s|<source repository>|$FORMER_REPOSITORY|g" > "$SB/want-rows" <<'EOF'
| 1.1 | Definitions build from `image/` | unexercised | | awaiting: its first exercise in this catalogue; exercised in <source repository> on 2026-11-01. | nature |
| 1.2 | A finding stops a release | unexercised | | awaiting: its first exercise in this catalogue; in <source repository> the exercise of 2026-11-08 showed a defect. | pull request |
| 1.3 | The rendered rule demands provenance | unexercised | | awaiting: the first daily proof under `required` (LOG 2026-11-15). | nature |
| 2.1 | A revoked digest is refused | unexercised | | awaiting: the first revocation | owner |
| 2.3 | A registry outage is survived | unexercised | | harms consumers: the exercise takes the registry away from them | nature |
| 2.4 | A stale pin is found | unexercised | | awaiting: its first exercise in this catalogue; not exercised in <source repository>. | drill input |
EOF
# the wanted file: the root's, with the paragraph that starts "Seeded on ", up
# to the next empty line, replaced by the one above, and each row replaced by
# the row above that has its criterion
if ! awk -v paragraph="$SB/want-seeded" -v rows="$SB/want-rows" '
  BEGIN { while ((getline row < rows) > 0) { split(row, cell, " "); want[cell[2]] = row } }
  /^Seeded on / { while ((getline line < paragraph) > 0) print line; skip = 1; next }
  skip && /^$/ { skip = 0 }
  skip { next }
  /^\| [0-9]+\.[0-9]+ \|/ { split($0, cell, " "); if (!(cell[2] in want)) exit 1; print want[cell[2]]; next }
  { print }
' "$SB/root/$ledger" > "$SB/want-ledger" 2> /dev/null; then
  unfit+="the root's ledger has a row the case holds no wanted row for$NL"
fi
rows=$(grep -c '^| [0-9.]* | .* | unexercised | | .* | .* |$' "$SB/want-ledger" 2>&1)
[ "$rows" = 6 ] || unfit+="the wanted ledger has $rows row(s) that read unexercised with no day, wanted 6$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$ledger" ]; then fail "$name" "the seed has no $ledger" "$seen"
  else
    wrong=()
    differs=$(diff "$SB/want-ledger" "$SB/seed/$ledger") \
      || wrong+=("$ledger: the file is not the wanted one (< wanted, > in the seed)" "$differs")
    linted=$("$HERE/lint-live-evidence.sh" "$SB/seed" 2>&1); lint_rc=$?
    if [ "$lint_rc" -ne 0 ] || [ "$(tail -n 1 <<< "$linted")" != "$counted (0 exercised, 0 defect, 0 drill, 6 unexercised)" ]; then
      wrong+=("lint-live-evidence.sh on the seed: exit=$lint_rc, wanted 0 and a last line that counts 0 exercised, 0 defect, 0 drill, 6 unexercised" "$linted")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 5: the seed's revocation record starts empty and shows its shape (Req 7.38,
# 7.39). The record lists the digests the source revoked in its own registry,
# and a new catalogue has revoked none. So the list is empty: the head comment,
# every line before the key revocations, stays the root's, and behind
# "revocations: []" stands nothing of the source. An empty list does not show
# what an entry looks like, so the command writes two examples behind it, one
# for each shape of an entry, commented out and marked as made up, under the
# two new names. The wanted file is built here: the head comment from the
# root's file, the rest from the contract's wording, written out below. The
# whole is held against the seed's file, so a difference shows as a diff.
# The checks behind it say in plain words what a diff only shows. Read as
# YAML, the list is empty, and the digest the root's record holds is nowhere
# in the file. The file as written passes the seed's own schema, which is the
# root's byte for byte. That is held first: a schema yamale does not find
# where it is named, it looks for in the directories above the record, so a
# seed without its schema could pass by one that is not its own. Two examples
# stand in the file, no more, and a comment line above them says they are made
# up. And an example has to be an entry the schema takes, or it teaches a
# wrong shape. So the comment marks are taken away on a scratch copy, as a
# person does who writes the first real entry, and the copy must pass the
# schema and hold two entries, both under the new namespace. The marks are
# taken away by rule:
# "revocations: []" becomes "revocations:", and behind that line every line
# that starts with "#" and two spaces loses its "#". The lines that explain
# start with "# " and a letter and stay comments. The head comment is not
# touched: as in the real record, it has lines set in by more than one space,
# and without their "#" the file would no longer be YAML. The removed list of
# the policy file and what the run prints are held by later cases.
name="5: the seed's revocation record: the root's lines before the key revocations, then an empty list and two examples of an entry, commented out and marked as made up, under the two new names; the file passes its own schema as written and with the comment marks taken away"
record=triage/revocations.yaml
schema=triage/revocations.schema.yaml
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
said=$(treatments "$record")
unfit=""
[ "$said" = "start-empty $record" ] || unfit+="the root's list does not say start-empty of $record: $said$NL"
cmp -s "$HERE/../$schema" "$SB/root/$schema" || unfit+="the root's $schema is not this repository's, byte for byte$NL"
if ! command -v yamale > /dev/null 2>&1; then
  unfit+="yamale is not on PATH, so the record cannot be held to its schema (validate.yml installs it before the suites run)$NL"
elif ! said=$(checked "$SB/root" "$schema" "$record"); then
  unfit+="yamale -s $schema $record does not pass on the root:$NL$said$NL"
fi
held=$(listed "$SB/root/$record" revocations image)
[ "$held" = "entries: 1${NL}image: $FORMER_NAMESPACE/drill-app" ] \
  || unfit+="the root's record does not hold one entry under the former namespace:$NL$held$NL"
keys=$(grep -c '^revocations:$' "$SB/root/$record" 2>&1)
[ "$keys" = 1 ] || unfit+="the root's record has $keys line(s) that read 'revocations:', wanted 1$NL"
set_in=$(awk '/^revocations:/ { exit } /^#  / { n++ } END { print n + 0 }' "$SB/root/$record" 2>&1)
[ "$set_in" = 3 ] || unfit+="the head comment of the root's record has $set_in line(s) that start with '#' and two spaces, wanted 3$NL"
holders=$(git -C "$SB/root" grep -lF -e "$REVOKED" 2>&1 | paste -sd ' ' -)
[ "$holders" = "$record" ] || unfit+="the digest of the root's record is held by: ${holders:-no file}, wanted $record alone$NL"
unfit=${unfit%"$NL"}
# the wanted file: the root's lines before the key, then the contract's text
# with the two new names written in
{
  awk '/^revocations:/ { exit } { print }' "$SB/root/$record"
  sed -e "s|<registry namespace>|$NEW_NAMESPACE|g" -e "s|<owner>/<repository>|$NEW_REPOSITORY|g" <<'EOF'
revocations: []
# Two examples of an entry, made up, one for each shape. A real entry stands
# under `revocations:` without the comment marks, and `[]` goes.
#
#  - image: <registry namespace>/hardened-app
#    digest: sha256:1111111111111111111111111111111111111111111111111111111111111111
#    reason: "example: built with a leaked key, the fix published through the release path"
#    replacement: sha256:2222222222222222222222222222222222222222222222222222222222222222
#    advisory: https://github.com/<owner>/<repository>/security/advisories/GHSA-xxxx-xxxx-xxxx
#    date: 2027-01-15
#
#  - image: <registry namespace>/hardened-app
#    digest: sha256:3333333333333333333333333333333333333333333333333333333333333333
#    reason: "example: published by mistake, nothing replaces it"
#    replacement: none
#    withdrawal: delete-version
#    advisory: https://github.com/<owner>/<repository>/security/advisories/GHSA-yyyy-yyyy-yyyy
#    date: 2027-02-03
EOF
} > "$SB/want-record" 2> /dev/null
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$record" ]; then fail "$name" "the seed has no $record" "$seen"
  else
    wrong=()
    differs=$(diff "$SB/want-record" "$SB/seed/$record") \
      || wrong+=("$record: the file is not the wanted one (< wanted, > in the seed)" "$differs")
    held=$(listed "$SB/seed/$record" revocations image)
    [ "$held" = "entries: 0" ] || wrong+=("$record: read as YAML, revocations is not an empty list:" "$held")
    if grep -qF -e "$REVOKED" "$SB/seed/$record"; then wrong+=("$record: still holds the digest the source revoked, sha256:$REVOKED"); fi
    cmp -s "$SB/root/$schema" "$SB/seed/$schema" \
      || wrong+=("$schema: the seed's schema is not the root's, byte for byte, or the seed has none")
    said=$(checked "$SB/seed" "$schema" "$record") \
      || wrong+=("$record: yamale with the seed's own $schema refuses the file as written" "$said")
    examples=$(grep -c '^#  - image:' "$SB/seed/$record")
    [ "$examples" = 2 ] || wrong+=("$record: $examples example(s) of an entry (lines that start '#  - image:'), wanted 2")
    # the line that marks the examples as made up is looked for where a reader
    # meets it: behind the key's line and before the first example
    if [ "$examples" -gt 0 ] && ! awk '
      /^revocations:/ { behind = 1; next }
      /^#  - image:/ { exit }
      behind && /^#/ && /made up/ { found = 1 }
      END { exit !found }
    ' "$SB/seed/$record"; then
      wrong+=("$record: no comment line between the key revocations and the first example says that the examples are made up")
    fi
    # the comment marks taken away, on a copy outside the seed
    awk '
      /^revocations: \[\]$/ { print "revocations:"; behind = 1; next }
      behind && /^#  / { sub(/^#/, "") }
      { print }
    ' "$SB/seed/$record" > "$SB/marks-taken-away.yaml"
    said=$(checked "$SB/seed" "$schema" "$SB/marks-taken-away.yaml") \
      || wrong+=("$record: with the comment marks taken away, yamale with the seed's own $schema refuses the file" "$said")
    held=$(listed "$SB/marks-taken-away.yaml" revocations image)
    elsewhere=$(awk -v under="image: $NEW_NAMESPACE/" 'NR > 1 && index($0, under) != 1 { n++ } END { print n + 0 }' <<< "$held")
    if [ "$(head -n 1 <<< "$held")" != "entries: 2" ] || [ "$elsewhere" != 0 ]; then
      wrong+=("$record: with the comment marks taken away, the file does not hold 2 entries, both under $NEW_NAMESPACE:" "$held")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 6: the removed list of the seed's policy file starts empty and shows its
# shape (Req 7.38, 7.39). The list names the pairs of a definition and a
# repository that the source once published and then took out of its tree, and
# the daily check asks each of those repositories for the tags it still serves.
# A new catalogue has published nothing, so it has taken nothing out. The list
# is no file of its own and no entry of records-and-fixtures.yaml: it lies
# inside catalogue-policy.yaml under the key removed, and the rename leaves a
# pair's repository as written. So the seed command empties it by its own rule:
# the key's line and its whole value are replaced by an empty list and one
# example of an entry, commented out and marked as made up, under the new
# namespace. Every other line of the file stays as copy and rename leave it:
# the wanted file is the trial copy's policy file with that one block written
# in, and it is held against the seed's file, so a difference shows as a diff.
# The checks behind it say in plain words what a diff only shows. Read as
# YAML, the list is empty, and the repository of the source's pair is nowhere
# in the file. The list's own reader, run from the seed's own copy of the
# library, finds no pair. One example stands below the key, no more, and a
# comment line between the key and the example says it is made up. The
# contract writes one example for this list, so exactly one is held, and a
# second one fails the case. And the example has to be an entry the reader
# takes, or it teaches a wrong shape. So the comment marks are taken away on a scratch
# copy, as a person does who writes the first real entry, and the reader must
# then find the example's pair and no other. The marks are taken away by
# rule: "removed: []" becomes "removed:", and behind that line every line that
# starts with "#" and two spaces loses its "#", up to the first line that is
# no comment. The lines that explain start with "# " and a letter and stay
# comments. What becomes of release.provenance in the same file and what the
# run prints are held by later cases.
name="6: the seed's removed list: in the policy file the key removed holds an empty list and one example of an entry, commented out and marked as made up, under the new namespace; every other line is as copy and rename leave it; the list's own reader finds no pair, and the example's pair alone with the comment marks taken away"
policy_file=catalogue-policy.yaml
pair="drill-app$TAB$FORMER_NAMESPACE/drill-app" # what the reader prints for the root's one entry
example="example-app$TAB$NEW_NAMESPACE/example-app" # and for the example, once it is an entry
sandbox_ok=1
fresh || sandbox_ok=0
sound
have=$(declared "$SB/root")
unfit=""
shape=$(awk '
  /^removed:$/ { key = NR }
  { line[NR] = $0 }
  END {
    if (!key) { print "no line reads removed:"; exit }
    if (line[key - 2] !~ /^# / || line[key - 1] !~ /^# /) print "no two comment lines directly above the key"
    if (line[key + 1] !~ /^  - definition: / || line[key + 2] !~ /^    repository: / || line[key + 3] !~ /^    date: / || line[key + 4] !~ /^    reason: /)
      print "the entry is not written on four lines"
    if (line[key + 5] != "" || line[key + 6] !~ /^# /) print "no empty line and then a comment behind the entry"
  }
' "$SB/root/$policy_file" 2>&1)
[ -z "$shape" ] || unfit+="the removed list of the root's policy file is not in the shape of the real one:$NL$shape$NL"
lines=$(grep -cF -e "$FORMER_NAMESPACE/drill-app" "$SB/root/$policy_file" 2>&1)
[ "$lines" = 1 ] || unfit+="the root's policy file holds $FORMER_NAMESPACE/drill-app on $lines line(s), wanted 1$NL"
found=$(pairs "$SB/root" "$SB/root"); found_rc=$?
if [ "$found_rc" -ne 0 ] || [ "$found" != "$pair" ]; then
  unfit+="the reader of the removed list, run from the root's own library, does not return the root's one pair (exit=$found_rc):$NL$found$NL"
fi
# the wanted file, and what it is built from: the trial copy's policy file
# still holds the pair, for neither the copy nor the rename empties the list
if [ ! -f "$SB/trial-policy" ]; then
  unfit+="no policy file of a trial copy to build the wanted file from$NL"
else
  lines=$(grep -cF -e "$FORMER_NAMESPACE/drill-app" "$SB/trial-policy" 2>&1)
  [ "$lines" = 1 ] || unfit+="the trial copy's policy file holds $FORMER_NAMESPACE/drill-app on $lines line(s), wanted 1$NL"
  want_policy || unfit+="the wanted policy file cannot be written$NL"
  held=$(listed "$SB/want-policy" removed repository)
  [ "$held" = "entries: 0" ] || unfit+="the wanted policy file does not hold an empty removed list:$NL$held$NL"
  if grep -qF -e "drill-app" "$SB/want-policy"; then unfit+="the wanted policy file still names drill-app$NL"; fi
fi
unfit=${unfit%"$NL"}
state=$(git -C "$SB/root" status --porcelain 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$policy_file" ]; then fail "$name" "the seed has no $policy_file" "$seen"
  else
    wrong=()
    differs=$(diff "$SB/want-policy" "$SB/seed/$policy_file") \
      || wrong+=("$policy_file: the file is not the wanted one (< wanted, > in the seed)" "$differs")
    held=$(listed "$SB/seed/$policy_file" removed repository)
    [ "$held" = "entries: 0" ] || wrong+=("$policy_file: read as YAML, removed is not an empty list:" "$held")
    if grep -qF -e "$FORMER_NAMESPACE/drill-app" "$SB/seed/$policy_file"; then
      wrong+=("$policy_file: still holds $FORMER_NAMESPACE/drill-app, the repository of the source's pair")
    fi
    found=$(pairs "$SB/seed" "$SB/seed"); found_rc=$?
    if [ "$found_rc" -ne 0 ] || [ -n "$found" ]; then
      wrong+=("$policy_file: the reader of the removed list, run from the seed's own library, finds a pair or refuses the list (exit=$found_rc, wanted 0 and no line):" "$found")
    fi
    # an example is looked for where it belongs: in the comment lines that
    # stand directly behind the key's line
    examples=$(awk '
      /^removed:/ { behind = 1; next }
      behind && !/^#/ { exit }
      behind && /^#  - definition:/ { n++ }
      END { print n + 0 }
    ' "$SB/seed/$policy_file")
    [ "$examples" = 1 ] || wrong+=("$policy_file: $examples example(s) of an entry below the key removed (lines that start '#  - definition:'), wanted 1")
    if [ "$examples" -gt 0 ] && ! awk '
      /^removed:/ { behind = 1; next }
      behind && (!/^#/ || /^#  - definition:/) { exit }
      behind && /made up/ { found = 1 }
      END { exit !found }
    ' "$SB/seed/$policy_file"; then
      wrong+=("$policy_file: no comment line between the key removed and the example says that the example is made up")
    fi
    # the comment marks taken away, on a copy outside the seed
    marks_away
    found=$(pairs "$SB/seed" "$SB/marks-taken-away"); found_rc=$?
    if [ "$found_rc" -ne 0 ] || [ "$found" != "$example" ]; then
      wrong+=("$policy_file: with the comment marks taken away, the reader does not return the example's pair alone, example-app and $NEW_NAMESPACE/example-app (exit=$found_rc):" "$found")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 7: a new registry namespace that lies under the former one (Req 7.38, 7.39).
# A successor often takes a namespace under its source's: ghcr.io/acme/dhc/next
# made from ghcr.io/acme/dhc. The rename writes the new namespace wherever the
# former one stands as a whole name, in every file the list does not name, and
# the policy file is such a file. An example of the removed list that is
# written before the rename already stands under the new namespace, and the
# rename finds the former one at its start and writes the new one over it once
# more: ghcr.io/acme/dhc/next/next/example-app, with exit 0 and no warning. So
# the contract takes two steps: the list is emptied before the rename, and the
# example is put below it after the rename. The case runs the command once
# with ghcr.io/acme/dhc/next. The seed's policy file declares that namespace.
# The example names ghcr.io/acme/dhc/next/example-app on one line, and with
# the comment marks taken away the list's reader returns that pair. The text
# next/next stands in no file the seed's git tracks, so no other file was
# written twice either. The two examples of the revocation record name
# ghcr.io/acme/dhc/next/hardened-app: the list names that file and the rename
# does not open it, so this half held before the two steps and stays as a
# guard. The sandbox is held sound for these names first: the trial copy,
# renamed once by rename-catalogue.sh with them, declares them, and the root
# holds the text next/next nowhere.
under="$FORMER_NAMESPACE/next"
name="7: a new namespace under the former one: with $under the seed's policy file declares it, the example under removed names $under/example-app on one line and is that pair for the list's reader, the text next/next stands in no tracked file of the seed, and the two examples of the revocation record name $under/hardened-app"
policy_file=catalogue-policy.yaml
record=triage/revocations.yaml
example="example-app$TAB$under/example-app" # what the reader prints for the example, once it is an entry
sandbox_ok=1
fresh || sandbox_ok=0
sound "$under"
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
[ "$trial_declares" = "$(names "$NEW_REPOSITORY" "$under" alpha)" ] \
  || unfit+="a trial copy renamed with $NEW_REPOSITORY and $under does not declare them:$NL$trial_declares$NL"
doubled=$(git -C "$SB/root" grep -nF -e next/next 2>&1)
[ -z "$doubled" ] || unfit+="the root holds the text next/next before any run:$NL$doubled$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run "$under"
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$policy_file" ]; then fail "$name" "the seed has no $policy_file" "$seen"
  else
    wrong=()
    have=$(declared "$SB/seed")
    [ "$have" = "$(names "$NEW_REPOSITORY" "$under" alpha)" ] \
      || wrong+=("the seed does not declare $NEW_REPOSITORY and $under with alpha alone active, it declares:" "$have")
    lines=$(grep -cxF -e "#    repository: $under/example-app" "$SB/seed/$policy_file")
    [ "$lines" = 1 ] || wrong+=("$policy_file: $lines line(s) read '#    repository: $under/example-app', wanted 1. The example's repository reads:" \
      "$(grep -n '^#    repository:' "$SB/seed/$policy_file")")
    doubled=$(git -C "$SB/seed" grep -nF -e next/next 2>&1)
    [ -z "$doubled" ] || wrong+=("the text next/next stands in a tracked file of the seed, the new namespace was written over itself:" "$doubled")
    # the comment marks taken away, on a copy outside the seed
    marks_away
    found=$(pairs "$SB/seed" "$SB/marks-taken-away"); found_rc=$?
    if [ "$found_rc" -ne 0 ] || [ "$found" != "$example" ]; then
      wrong+=("$policy_file: with the comment marks taken away, the reader does not return the example's pair alone, example-app and $under/example-app (exit=$found_rc):" "$found")
    fi
    lines=$(grep -cxF -e "#  - image: $under/hardened-app" "$SB/seed/$record" 2>&1)
    [ "$lines" = 2 ] || wrong+=("$record: $lines line(s) read '#  - image: $under/hardened-app', wanted 2. The examples' images read:" \
      "$(grep -n '^#  - image:' "$SB/seed/$record" 2>&1)")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 8: the seed's provenance mode is required (Req 7.38, 7.39). The mode stands
# in the policy file under release.provenance, one of off, report and
# required. A source may stand at report for a reason of its own past: digests
# it released before it could attest provenance. A new catalogue has no such
# past. Every digest it releases carries provenance from its first release on,
# so it starts with required. The command writes the value: report becomes
# required, and nothing else of that line changes. The comment above the key
# still speaks of "this repository" and its reason, which is the source's, so
# two comment lines go directly above the key's line, set in as it is, and say
# who set the value and whom the lines above speak of. The whole file is held
# against the wanted one, the same file case 6 holds, so a difference shows as
# a diff, and the mode is read as YAML too. The verification policy and the
# consumer recipe are rendered from this value, so after it is written the
# seed's own scripts/render-verification.sh has to run, once, on the seed. The
# stand-in says so in the one line it adds: it ran from a scripts directory
# that is not the root's, the root it was given is the directory above that
# one, and the mode it read there is required. A script that ran before the
# value was written would have read report. Where that directory lies is not
# held: the command may build the seed elsewhere and move it to the new
# directory at the end. A root that already says required and what the run
# prints are held by later cases.
name="8: the seed's provenance mode: release.provenance reads required where the root's reads report, only the value's own text changes and two comment lines above the key say who set it, and the seed's own scripts/render-verification.sh ran once, on the seed, after the value was written"
policy_file=catalogue-policy.yaml
ran="$SB/verification-ran"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
said=$(mode "$SB/root/$policy_file")
[ "$said" = report ] || unfit+="the root's release.provenance does not read report: $said$NL"
lines=$(grep -c '^  # .*This repository stands at report' "$SB/root/$policy_file" 2>&1)
[ "$lines" = 1 ] || unfit+="the root's policy file has $lines comment line(s) that say 'This repository stands at report', wanted 1$NL"
if [ ! -f "$SB/trial-policy" ]; then
  unfit+="no policy file of a trial copy to build the wanted file from$NL"
else
  lines=$(grep -cx -e '  provenance: report' "$SB/trial-policy" 2>&1)
  [ "$lines" = 1 ] || unfit+="the trial copy's policy file has $lines line(s) that read '  provenance: report', wanted 1$NL"
  want_policy || unfit+="the wanted policy file cannot be written$NL"
  said=$(mode "$SB/want-policy")
  [ "$said" = required ] || unfit+="the wanted policy file's release.provenance does not read required: $said$NL"
  lines=$(grep -c '^  # Set to required by scripts/seed-catalogue.sh' "$SB/want-policy" 2>&1)
  [ "$lines" = 1 ] || unfit+="the wanted policy file has $lines line(s) that start '  # Set to required by scripts/seed-catalogue.sh', wanted 1$NL"
fi
if [ -e "$ran" ]; then unfit+="the stand-in's line of the sandbox's own run is still there$NL"; fi
root_scripts=$(cd "$SB/root/scripts" && pwd -P) || unfit+="the root has no scripts directory$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$policy_file" ]; then fail "$name" "the seed has no $policy_file" "$seen"
  else
    wrong=()
    said=$(mode "$SB/seed/$policy_file")
    [ "$said" = required ] || wrong+=("$policy_file: read as YAML, release.provenance is $said, wanted required")
    differs=$(diff "$SB/want-policy" "$SB/seed/$policy_file") \
      || wrong+=("$policy_file: the file is not the wanted one (< wanted, > in the seed)" "$differs")
    # the stand-in's line: where it ran from, the root it was given, the mode it read
    if [ ! -f "$ran" ]; then
      wrong+=("scripts/render-verification.sh did not run: the stand-in added no line")
    elif [ "$(wc -l < "$ran")" != 1 ]; then
      wrong+=("scripts/render-verification.sh ran $(wc -l < "$ran") times, wanted once. From where, on which root, and the mode it read:" "$(cat "$ran")")
    else
      IFS=$TAB read -r ran_from given read_there < "$ran"
      if [ "$(basename "$ran_from")" != scripts ] || [ "$ran_from" = "$root_scripts" ]; then
        wrong+=("scripts/render-verification.sh ran from $ran_from, wanted the seed's own scripts directory and not the root's")
      fi
      [ "$given" = "$(dirname "$ran_from")" ] \
        || wrong+=("scripts/render-verification.sh was given the root $given, wanted the directory above the one it ran from, $(dirname "$ran_from")")
      [ "$read_there" = required ] \
        || wrong+=("scripts/render-verification.sh read release.provenance $read_there, wanted required: it has to run after the value is written")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 9: the seed's two track registries start with no track (Req 7.38, 7.39).
# conductor/tracks.md is the register of the work tracks, an entry for each,
# and conductor/index.md links to the tracks under way and lists by day what
# was done to them. Every track is a record of work done in the source, and
# the folders the entries link to, under conductor/tracks/, are left out of a
# seed. So no track stays, and what is no track stays. In tracks.md every line
# before the first heading of level two stays, the table of symbols among
# them. Every heading of level two stays, and under it only the head of a
# table, where a table opens the section. In index.md the sections "Active
# tracks" and "Recent activity" keep the head of their table and lose every
# row, and every other line stays byte for byte: the links to the documents a
# seed keeps are still true. An empty registry does not show what an entry
# looks like, so each file shows one example, commented out and marked as made
# up: in tracks.md an entry below the heading "Active tracks", in index.md a
# row below the head of the table under "Active tracks". The empty lines are
# set as the real files set them: one behind a heading, one between two
# blocks, and one newline at the end of the file. Each wanted file is built
# here from the root's file and the contract's wording, written out below, and
# held against the seed's file as a whole, so a difference shows as a diff.
# The checks behind it say in plain words what a diff only shows. No id of a
# track of the root stands in either file. Each file holds one example, one
# "<!--" and one "-->", and the line that opens it says it is made up. And an
# example has to have the shape of a real entry, or it teaches a wrong one.
# So the comment marks are taken away on a scratch copy: the line that starts
# with "<!--" goes, and the line "-->" goes. What is left in tracks.md is then
# read as every entry of the root's file is read: a heading "### [ ] <id>:
# <title>", an empty line and the three lines Description, Priority and
# Folder. What is left in index.md is a row with as many cells as the head of
# its table. The shape is all the case can hold: no check of this repository
# reads these two files but the link check, which the sandbox does not run.
name="9: the seed's track registries: conductor/tracks.md keeps the lines before its first heading of level two, each such heading and the head of a table that opens a section; conductor/index.md loses only the rows under 'Active tracks' and 'Recent activity'; no track of the root is named; each file shows one example, commented out and marked as made up, in the shape of a real entry"
tracks=conductor/tracks.md
index=conductor/index.md
ids="third-track_20261115 second-track_20261108 first-track_20261101 old-track_20261020" # the tracks the root's registries name
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
said=$(treatments "$tracks" "$index")
[ "$said" = "start-empty $tracks${NL}start-empty $index" ] || unfit+="the root's list does not say start-empty of the two registries:$NL$said$NL"
held=$(entries "$SB/root/$tracks" 2>&1)
[ "$held" = "[~] third-track_20261115${NL}[~] second-track_20261108${NL}[x] first-track_20261101" ] \
  || unfit+="the root's $tracks does not hold three entries, two under way and one completed:$NL$held$NL"
held=$(rows "$SB/root/$tracks" "## Archived tracks" 2>&1)
[ "$held" = "head: 5 cells${NL}5 cells: old-track_20261020" ] \
  || unfit+="the root's $tracks does not hold a table with one row under '## Archived tracks':$NL$held$NL"
held=$(rows "$SB/root/$index" "## Active tracks" 2>&1)
[ "$held" = "head: 5 cells${NL}5 cells: third-track_20261115${NL}5 cells: second-track_20261108" ] \
  || unfit+="the root's $index does not hold a table with two rows under '## Active tracks':$NL$held$NL"
held=$(rows "$SB/root/$index" "## Recent activity" 2>&1)
[ "$held" = "head: 3 cells${NL}3 cells: 2026-11-01${NL}3 cells: 2026-11-08${NL}3 cells: 2026-11-15" ] \
  || unfit+="the root's $index does not hold a table with three rows under '## Recent activity':$NL$held$NL"
for file in "$tracks" "$index"; do
  if grep -q -e '<!--' -e '-->' "$SB/root/$file" 2> /dev/null; then unfit+="the root's $file holds a comment mark before any run$NL"; fi
  # every link of the root's file leads to a file or a folder the root holds
  while IFS= read -r target; do
    [ -e "$SB/root/conductor/$target" ] || unfit+="the root's $file links to ./$target, which the root does not hold$NL"
  done < <(grep -o '](\./[^)]*)' "$SB/root/$file" 2> /dev/null | sed -e 's|^](\./||' -e 's|)$||' | sort -u)
done
# the wanted tracks.md: the root's lines before its first heading of level
# two, then each such heading with one empty line before the next. Below the
# heading "Active tracks" stands the contract's example, below a heading whose
# section opens with a table the head of that table, each behind an empty line
cat > "$SB/want-entry" <<'EOF'
<!-- An example of an entry, made up. A real entry stands here without the comment marks.

### [ ] example-track_20270115: an example of a track

**Description:** made up, to show the shape of an entry.
**Priority:** low
**Folder:** [./tracks/example-track_20270115/](./tracks/example-track_20270115/)
-->
EOF
awk -v example="$SB/want-entry" '
  BEGIN { while ((getline line < example) > 0) block = block line "\n" }
  !sections && !/^## / { print; next }
  /^## / {
    if (sections++) print ""
    print
    if ($0 == "## Active tracks") printf "\n%s", block
    opens = 1; head = 0; next
  }
  opens && /^$/ { next }
  opens { opens = 0; if (/^\|/) { head = 1; print "" } }
  head { print; if (/^\| --- \|/) head = 0 }
' "$SB/root/$tracks" > "$SB/want-tracks" 2> /dev/null
# the wanted index.md: the root's file without the rows of the tables under
# "Active tracks" and "Recent activity". Below the head of the first of the
# two stands the contract's example, behind an empty line
cat > "$SB/want-row" <<'EOF'
<!-- An example of a row, made up. A real row stands in the table above without the comment marks.
| example-track_20270115 | pending | low | [spec](./tracks/example-track_20270115/spec.md) | [plan](./tracks/example-track_20270115/plan.md) |
-->
EOF
awk -v example="$SB/want-row" '
  BEGIN { while ((getline line < example) > 0) block = block line "\n" }
  /^## / { active = ($0 == "## Active tracks"); emptied = (active || $0 == "## Recent activity"); head = 1 }
  emptied && /^\|/ {
    if (!head) next
    print
    if (/^\| --- \|/) { head = 0; if (active) printf "\n%s", block }
    next
  }
  { print }
' "$SB/root/$index" > "$SB/want-index" 2> /dev/null
for file in "$SB/want-tracks" "$SB/want-index"; do
  for id in $ids; do
    if grep -qF -e "$id" "$file" 2> /dev/null; then unfit+="the wanted ${file##*/} still names $id$NL"; fi
  done
  [ "$(grep -c -e '<!--' "$file" 2>&1)" = 1 ] || unfit+="the wanted ${file##*/} does not hold one example$NL"
done
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/$tracks" ] || [ ! -f "$SB/seed/$index" ]; then fail "$name" "the seed does not have both $tracks and $index" "$seen"
  else
    wrong=()
    for file in "$tracks" "$index"; do
      short=$(basename "$file" .md)
      differs=$(diff "$SB/want-$short" "$SB/seed/$file") \
        || wrong+=("$file: the file is not the wanted one (< wanted, > in the seed)" "$differs")
      for id in $ids; do
        if grep -qF -e "$id" "$SB/seed/$file"; then wrong+=("$file: still names $id, a track of the root"); fi
      done
      opened=$(grep -c -e '<!--' "$SB/seed/$file")
      closed=$(grep -c -e '-->' "$SB/seed/$file")
      if [ "$opened" != 1 ] || [ "$closed" != 1 ]; then
        wrong+=("$file: $opened line(s) with '<!--' and $closed with '-->', wanted one example, so one of each")
      elif ! grep -q '^<!-- .*made up' "$SB/seed/$file"; then
        wrong+=("$file: the line that opens the example does not say that it is made up")
      fi
      # the comment marks taken away, on a copy outside the seed
      sed -e '/^<!--/d' -e '/^-->$/d' "$SB/seed/$file" > "$SB/$short-marks-away"
    done
    held=$(entries "$SB/tracks-marks-away"; grep -n -e '<!--' -e '-->' "$SB/tracks-marks-away")
    [ "$held" = "[ ] example-track_20270115" ] \
      || wrong+=("$tracks: with the comment marks taken away, the file does not hold one entry, pending, in the shape of a real one. Its entries, and what is left of the marks:" "$held")
    held=$(rows "$SB/index-marks-away" "## Active tracks"; grep -n -e '<!--' -e '-->' "$SB/index-marks-away")
    [ "$held" = "head: 5 cells${NL}5 cells: example-track_20270115" ] \
      || wrong+=("$index: with the comment marks taken away, the table under '## Active tracks' does not hold one row with as many cells as its head. The table, and what is left of the marks:" "$held")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 10: links to what the seed leaves out lead to the source (Req 7.38, 7.39). A
# file the seed keeps may link into a folder the seed leaves out, and in the
# seed that link leads nowhere: the link check of validation would name it.
# What the link meant is still there, in the source repository, at the commit
# the seed was made from. So in every Markdown file git tracks in the seed, an
# inline link "](target)" whose target is a relative path to a file the seed
# left out, or to a directory of which it left out every file, is written as
# that path's address in the source at the source commit:
#   https://github.com/<source repository>/blob/<source commit>/<path>  a file
#   https://github.com/<source repository>/tree/<source commit>/<path>  a directory
# <path> is the path from the top of the tree, with no ./ or ../ in it and no
# closing slash, and a fragment stays behind it. Every other link stays: to a
# file the seed keeps, to a directory of which only some files are left out,
# to a heading of the file itself, and to an address with a scheme. The link's
# text stays too, also where it is the path itself. This happens after the
# rename, which writes the new repository into such an address. The table
# below names every link of the sandbox that is written anew, and what it
# becomes. Each wanted file is what copy and rename alone make of the file,
# taken from the trial copy, with those targets replaced, and it is held
# against the seed's file as a whole, so a difference shows as a diff. One of
# the three files is a record the list keeps: its link is written anew and
# every other byte of it stays, both former names among them. A kept record
# without such a link is byte for byte the root's, which case 2 holds. Two
# checks go over every Markdown file of the seed. The addresses written are
# twelve, one for each row of the table, and each names the source repository
# and the root's commit, none the new repository. And a walk of this suite's
# own finds no relative link, outside an HTML comment, that leads to a path
# the seed does not hold. The two examples of case 9 link to a made-up track's
# folder inside an HTML comment. Those links lead to no file of the source, so
# they stay as written: case 9 holds both files byte for byte and guards that.
name="10: links to what the seed leaves out: in a Markdown file the seed keeps, a relative link to a left-out file or to a wholly left-out directory reads as that path's address in the source repository at the root's commit, a fragment kept; every other link and every other byte stays, in a kept record too; no relative link of the seed leads nowhere"
holders="README.md docs/guide.md docs/decisions/0002-after-the-first-plan.md" # the three files with links into what the seed leaves out
address='https://github\.com/[^) ]+/(blob|tree)/[^) ]*' # how an address of a file or a folder at a commit reads
# the links written anew, as the table of links_out names them
links=$(links_out)
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
unfit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
# shellcheck disable=SC2086  # the three names hold no space
said=$(treatments $holders)
[ "$said" = "none README.md${NL}none docs/guide.md${NL}keep docs/decisions/0002-after-the-first-plan.md" ] \
  || unfit+="the root's list does not name the third of the three files alone, as a kept record:$NL$said$NL"
lost=$(dangling "$SB/root")
[ -z "$lost" ] || unfit+="a relative link of the root's Markdown files leads nowhere before any run:$NL$lost$NL"
written=$(git -C "$SB/root" grep -nE -e "$address" -- '*.md' 2>&1)
[ -z "$written" ] || unfit+="the root's Markdown files hold an address of a file or a folder at a commit before any run:$NL$written$NL"
# each row of the table: the root's file holds the link, and the list leaves
# out the file it leads to, or every file under the directory it leads to
while read -r file target kind path; do
  grep -qF -e "]($target)" "$SB/root/$file" 2> /dev/null || unfit+="the root's $file holds no link to $target$NL"
  if [ "$kind" = tree ]; then under=$(git -C "$SB/root" ls-files -- "${path%%#*}/" 2>&1); else under=${path%%#*}; fi
  # shellcheck disable=SC2086  # one name on each line, none with a space
  said=$(treatments $under | grep -v '^leave-out ')
  { [ -n "$under" ] && [ -z "$said" ]; } || unfit+="${path%%#*} is not left out whole by the root's list:$NL$said$NL"
done <<< "$links"
# the wanted files: what copy and rename make of each, with the targets of
# the table replaced by their addresses
rm -rf "$SB/want-md"
printf '%s\n' "$links" > "$SB/want-links"
for file in $holders; do
  if [ ! -f "$SB/trial-md/$file" ]; then unfit+="no $file of a trial copy to build the wanted file from$NL"; continue; fi
  mkdir -p "$(dirname "$SB/want-md/$file")"
  awk -v rows="$SB/want-links" -v name="$file" -v source="https://github.com/$FORMER_REPOSITORY" -v commit="$commit" '
    function replaced(text, from, to,    out, at) {
      out = ""
      while ((at = index(text, from)) > 0) { out = out substr(text, 1, at - 1) to; text = substr(text, at + length(from)) }
      return out text
    }
    BEGIN {
      while ((getline row < rows) > 0) {
        split(row, word, " ")
        if (word[1] == name) { n++; from[n] = "](" word[2] ")"; to[n] = "](" source "/" word[3] "/" commit "/" word[4] ")" }
      }
    }
    { text = $0; for (i = 1; i <= n; i++) text = replaced(text, from[i], to[i]); print text }
  ' "$SB/trial-md/$file" > "$SB/want-md/$file"
done
cmp -s "$SB/root/README.md" "$SB/trial-md/README.md" 2> /dev/null && unfit+="the rename did not write the trial copy's README.md: it is the root's byte for byte$NL"
cmp -s "$SB/root/docs/decisions/0002-after-the-first-plan.md" "$SB/trial-md/docs/decisions/0002-after-the-first-plan.md" 2> /dev/null \
  || unfit+="the trial copy's kept record is not the root's byte for byte$NL"
count=$(cat "$SB/want-md/README.md" "$SB/want-md/docs/guide.md" "$SB/want-md/docs/decisions/0002-after-the-first-plan.md" 2> /dev/null | grep -oE -e "$address" | grep -c .)
[ "$count" = 12 ] || unfit+="the wanted files hold $count address(es), wanted 12, one for each row of the table$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    for file in $holders; do
      differs=$(diff "$SB/want-md/$file" "$SB/seed/$file" 2>&1) \
        || wrong+=("$file: the file is not what copy and rename make of it with the links into what the seed leaves out written anew (< wanted, > in the seed)" "$differs")
    done
    written=$(git -C "$SB/seed" grep -ohE -e "$address" -- '*.md' 2>&1)
    count=$(grep -c . <<< "$written")
    [ "$count" = 12 ] || wrong+=("the seed's Markdown files hold $count address(es) of a file or a folder at a commit (/blob/ or /tree/), wanted 12, one for each link into what the seed leaves out")
    foreign=$(grep -vE -e "^https://github\.com/$FORMER_REPOSITORY/(blob|tree)/$commit/" <<< "$written")
    [ -z "$foreign" ] || wrong+=("an address does not name $FORMER_REPOSITORY at the root's commit, $commit:" "$foreign")
    if grep -qF -e "github.com/$NEW_REPOSITORY/" <<< "$written"; then
      wrong+=("an address names $NEW_REPOSITORY, the new repository: the file it leads to is the source's")
    fi
    lost=$(dangling "$SB/seed")
    [ -z "$lost" ] || wrong+=("a relative link of the seed's Markdown files leads to a path the seed does not hold:" "$lost")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 11: a seed is a repository with exactly one commit (Req 7.38). The seed is
# built on a copy that is a repository already, and the copy's commit holds
# every file the copy took from the source, the ones a seed leaves out among
# them. Were that commit kept, anyone with the seed could read the source's
# records back out of its history. So the seed's repository is made anew: a
# git repository of its own, with one commit, and that commit holds the seed
# as it stands at the end, with what the rename, the example under removed and
# the links wrote. git status there says nothing, files git does not track
# included. The commit is on the branch main, it is not signed, its author and
# its committer are seed-catalogue <seed-catalogue@example.invalid>, it names
# no parent, and its message is one line:
#   a seed of <source repository> at commit <source commit, 40 hex>
# None of that follows the caller's git configuration. The run of this case is
# given the configuration caller_config writes, in the place of the caller's
# own: trunk as the default branch, every commit signed, and a hook that adds
# a line to every commit's message. That configuration is read back first: a
# repository made under it stands on trunk, and a commit made there is signed
# and carries the hook's line. The commit is held against the disk by the
# names of its blobs: each file on disk, .git aside, is in the commit with its
# bytes, and the commit holds no other file. Two files are read from the
# commit itself: its policy file is the wanted one of case 8, and its
# README.md links to the source as case 10 has it. What the seed left out must
# be gone from the object store, not only from the history. For every file
# the list leaves out, and for the six files a seed holds with other content
# than the root's, the name of the root's blob is asked of the seed's
# repository, and git cat-file -e must not find it. A record the seed keeps
# byte for byte is asked the same way and must be found, or the check would
# show nothing. Beyond those blobs, git fsck finds no object in the store that
# the commit does not reach. There is no reference but refs/heads/main, and no
# reflog names another commit.
name="11: one commit: the seed is a git repository of its own, git status there is empty, and it holds one commit in all, on the branch main, unsigned, by seed-catalogue, with a one-line message that names the source and its commit, whatever the caller's git configuration says of the default branch, of signing and of hooks; the commit holds the files on disk with their bytes and no other; no blob of a file the seed left out is in its object store, nor any object the commit does not reach; no reference but refs/heads/main"
identity="seed-catalogue <seed-catalogue@example.invalid>"
kept=docs/decisions/0001-one-namespace.md # a record the seed keeps byte for byte, as case 2 holds
other="triage/LOG.md docs/live-evidence.md triage/revocations.yaml conductor/tracks.md conductor/index.md catalogue-policy.yaml" # the six files a seed holds with other content than the root's
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
unfit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
# the git configuration for the run, read back on a repository of its own
caller_config || unfit+="the git configuration for the run cannot be written$NL"
rm -rf "$SB/probe"
said=$(GIT_CONFIG_GLOBAL="$SB/gitconfig" git init -q "$SB/probe" 2>&1 \
  && GIT_CONFIG_GLOBAL="$SB/gitconfig" git -C "$SB/probe" -c user.name=probe -c user.email=probe@example.invalid \
    commit -q --allow-empty -m "a probe" 2>&1) \
  || unfit+="under the git configuration for the run no commit can be made:$NL$said$NL"
said=$(git -C "$SB/probe" symbolic-ref HEAD 2>&1)
[ "$said" = refs/heads/trunk ] || unfit+="under the git configuration for the run a new repository does not stand on trunk: $said$NL"
said=$(git -C "$SB/probe" cat-file -p HEAD 2>&1)
grep -q '^gpgsig ' <<< "$said" || unfit+="under the git configuration for the run a commit is not signed$NL"
grep -qxF -e "$HOOK_LINE" <<< "$said" || unfit+="under the git configuration for the run the hook does not add its line to a commit's message$NL"
# the root's blobs: the name git gives a file's bytes, a space and the path
git -C "$SB/root" ls-tree -r HEAD 2> /dev/null | sed "s/^[0-9]* blob \([0-9a-f]*\)$TAB/\1 /" > "$SB/root-blobs"
# shellcheck disable=SC2046  # one name on each line, none with a space
words=$(treatments $(git -C "$SB/root" ls-files 2>&1))
left=$(sed -n 's/^leave-out //p' <<< "$words")
[ -n "$left" ] || unfit+="the root's list leaves out no file:$NL$words$NL"
grep -qxF -e "keep $kept" <<< "$words" || unfit+="the root's list does not keep $kept$NL"
# gone: the blobs a seed's repository must not hold, each with its path in the
# root: the files the list leaves out, and the six as the root holds them
awk -v names="$left$NL${other// /$NL}" '
  BEGIN { n = split(names, name, "\n"); for (i = 1; i <= n; i++) wanted[name[i]] = 1 }
  ($2 in wanted)' "$SB/root-blobs" > "$SB/gone-blobs" 2> /dev/null
gone=$(cat "$SB/gone-blobs" 2>&1)
count=$(grep -cE '^[0-9a-f]{40} [^ ]+$' <<< "$gone")
[ "$count" = "$(( $(grep -c . <<< "$left") + 6 ))" ] \
  || unfit+="the root holds $count blob(s) of the files the list leaves out and of the six a seed holds with other content, wanted one for each:$NL$gone$NL"
shared=$(awk 'NR == FNR { gone[$1] = $2; line[$0] = 1; next } !($0 in line) && ($1 in gone) { print gone[$1] " and " $2 }' "$SB/gone-blobs" "$SB/root-blobs" 2>&1)
[ -z "$shared" ] || unfit+="a file a seed must not hold has the bytes of a file it may hold, so its blob shows nothing:$NL$shared$NL"
# read back on the root, where each of these blobs is: the question finds it
while read -r blob path; do
  git -C "$SB/root" cat-file -e "$blob" 2> /dev/null || unfit+="git cat-file -e does not find the blob of $path in the root's own repository$NL"
done <<< "$gone"
kept_blob=$(awk -v path="$kept" '$2 == path { print $1 }' "$SB/root-blobs" 2>&1)
[[ "$kept_blob" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root holds no blob of $kept: $kept_blob$NL"
if [ ! -f "$SB/trial-policy" ]; then unfit+="no policy file of a trial copy to build the wanted file from$NL"
else want_policy || unfit+="the wanted policy file cannot be written$NL"; fi
grep -qF -e "](docs/archive/first-plan.md)" "$SB/root/README.md" 2> /dev/null || unfit+="the root's README.md holds no link to docs/archive/first-plan.md$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  # the assignment holds for this one run: every git the command starts reads
  # the sandbox's configuration, and the checks below read the caller's again
  GIT_CONFIG_GLOBAL="$SB/gitconfig" run
  seed="$SB/seed"
  top=$(git -C "$seed" rev-parse --show-toplevel 2>&1)
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -d "$seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$seed" 2> /dev/null && pwd -P)" ]; then
    fail "$name" "the seed is no git repository of its own: it has no directory .git, or git names another top of its working tree than the new directory: $top" "$seen"
  else
    wrong=()
    # --no-optional-locks: the question writes nothing into the repository it asks
    open=$(git --no-optional-locks -C "$seed" status --porcelain --untracked-files=all 2>&1)
    [ -z "$open" ] || wrong+=("git status in the seed is not empty: $(grep -c . <<< "$open") line(s), the first of them:" "$(head -n 6 <<< "$open")")
    count=$(git -C "$seed" rev-list --all --count 2>&1)
    [ "$count" = 1 ] || wrong+=("the seed's repository holds $count commit(s) in all (git rev-list --all --count), wanted 1:" "$(git -C "$seed" log --all --format='%h %an: %s' 2>&1)")
    parents=$(git -C "$seed" log -1 --format=%P 2>&1)
    [ -z "$parents" ] || wrong+=("the seed's commit names a parent: $parents")
    branch=$(git -C "$seed" symbolic-ref HEAD 2>&1)
    [ "$branch" = refs/heads/main ] || wrong+=("HEAD of the seed is not on the branch main: $branch")
    refs=$(git -C "$seed" for-each-ref --format='%(refname)' 2>&1)
    [ "$refs" = refs/heads/main ] || wrong+=("the seed's repository does not hold the one reference refs/heads/main and no other:" "$refs")
    head=$(git -C "$seed" rev-parse HEAD 2>&1)
    logged=$(find "$seed/.git/logs" -type f -exec cat {} + 2> /dev/null | awk '{ print $1; print $2 }' | sort -u | grep -v -e '^0*$' -e "^$head\$")
    [ -z "$logged" ] || wrong+=("a reflog of the seed names another commit than the seed's one, $head:" "$logged")
    who=$(git -C "$seed" log -1 --format='%an <%ae>%n%cn <%ce>' 2>&1)
    [ "$who" = "$identity$NL$identity" ] || wrong+=("the commit's author and its committer, in that order, are not both $identity:" "$who")
    signed=$(git -C "$seed" cat-file -p HEAD 2>&1 | sed '/^$/q' | grep '^gpgsig')
    [ -z "$signed" ] || wrong+=("the commit carries a signature, it followed commit.gpgsign of the caller's git configuration:" "$signed")
    message=$(git -C "$seed" log -1 --format=%B 2>&1)
    [ "$message" = "a seed of $FORMER_REPOSITORY at commit $commit" ] \
      || wrong+=("the commit's message is not the one line 'a seed of $FORMER_REPOSITORY at commit $commit':" "$message")
    # the commit against the disk: a blob's name and the path, for every file
    git -C "$seed" ls-tree -r HEAD 2>&1 | sed "s/^[0-9]* blob \([0-9a-f]*\)$TAB/\1 /" > "$SB/in-commit"
    (cd "$seed" && find . -name .git -prune -o ! -type d -print | sed 's|^\./||' | LC_ALL=C sort > "$SB/on-disk-names" \
      && git hash-object --no-filters --stdin-paths < "$SB/on-disk-names" | paste -d' ' - "$SB/on-disk-names") > "$SB/on-disk" 2>&1
    differs=$(awk '
      NR == FNR { held[$2] = $1; next }
      { found[$2] = 1 }
      !($2 in held) { print "on disk, not in the commit: " $2; next }
      held[$2] != $1 { print "other bytes on disk than in the commit: " $2 }
      END { for (path in held) if (!(path in found)) print "in the commit, not on disk: " path }' "$SB/in-commit" "$SB/on-disk" 2>&1 | LC_ALL=C sort)
    [ -z "$differs" ] || wrong+=("the commit does not hold the seed's files as they stand on disk, $(grep -c . <<< "$differs") file(s) differ:" "$differs")
    differs=$(git -C "$seed" show HEAD:catalogue-policy.yaml 2>&1 | diff "$SB/want-policy" - 2>&1) \
      || wrong+=("the policy file the commit holds is not the seed's final one, with the new names, the mode and the example under removed (< wanted, > in the commit)" "$differs")
    link="https://github.com/$FORMER_REPOSITORY/blob/$commit/docs/archive/first-plan.md"
    git -C "$seed" show HEAD:README.md 2> /dev/null | grep -qF -e "]($link)" \
      || wrong+=("README.md as the commit holds it has no link to $link: what was written after the rename is not in the commit")
    found=""
    while read -r blob path; do
      git -C "$seed" cat-file -e "$blob" 2> /dev/null && found+="$path$NL"
    done <<< "$gone"
    [ -z "$found" ] || wrong+=("the seed's repository still holds the bytes of $(grep -c . <<< "$found") file(s) a seed must not hold, as the root holds them (git cat-file -e finds the root's blob):" "${found%"$NL"}")
    git -C "$seed" cat-file -e "$kept_blob" 2> /dev/null \
      || wrong+=("the check of those blobs shows nothing: the blob of $kept, which a seed keeps byte for byte, is not found in the seed's repository either")
    loose=$(git -C "$seed" fsck --unreachable --no-reflogs --no-progress 2>&1)
    [ -z "$loose" ] || wrong+=("the seed's object store holds what its commit does not reach, $(grep -c . <<< "$loose") line(s) of git fsck --unreachable --no-reflogs, the first of them:" "$(head -n 6 <<< "$loose")")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 12: a failed write leaves nothing behind (Req 7.38). The seed is built whole
# in a directory of the command's own, which a plain mktemp -d makes under
# TMPDIR, and it is moved to the new directory as the last step. So the new
# directory is a whole seed or it is not there, and the command's own
# directory is gone on every exit. The case has two runs, each on a sandbox
# built from nothing. The first run fails on the way. Its root is the usual
# one but for the stand-in scripts/render-verification.sh, which fails where a
# seed is made: when the mode it reads is required, it adds its line as
# always, writes one line to standard error and exits 3. The command runs the
# seed's own copy of it after the mode is written, so the run fails late, when
# the copy of the root is on disk with every file a seed leaves out. The run's
# exit status is the failing script's own, 3: not 0, and not 2, which would
# say a refusal. The script's line is on standard error. The new directory is
# not there. The directory the run had as TMPDIR holds nothing at all. The
# root is as it was: the same commit, nothing in git status, and the same
# files with the same bytes, by a list of checksums taken before and after.
# The second run succeeds, on the usual root. TMPDIR holds nothing after it
# either, and the seed at the new directory is whole: a repository of its own
# with one commit and nothing in git status, which is as much of case 11 as
# shows that the move came last. In both runs the stand-in's line says where
# the seed was built: its script ran from a scripts directory that lay under
# the run's TMPDIR. A command that builds the seed in the new directory and
# deletes it when a step fails would pass every other check of the first run,
# and yet a run that is killed would leave half a seed there.
name="12: a failed write leaves nothing behind: when the seed's own scripts/render-verification.sh exits 3, the command exits 3 with that script's line on standard error, the new directory is not there, the directory given as TMPDIR is empty, and the root is as it was in its commit, its git status and every file's bytes; a run that succeeds leaves TMPDIR empty too and a whole seed, one commit and an empty git status; in both runs the seed was built in a directory under TMPDIR and not in the new directory"
# the run that fails
sandbox_ok=1
fresh fails || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
# read back on a tree whose mode reads required: there the root's stand-in fails
rm -rf "$SB/probe"
{ mkdir "$SB/probe" && sed 's/^\(  provenance:\) report$/\1 required/' "$SB/root/catalogue-policy.yaml" > "$SB/probe/catalogue-policy.yaml"; } 2> /dev/null
said=$("$SB/root/scripts/render-verification.sh" "$SB/probe" 2>&1 > /dev/null); probed=$?
{ [ "$probed" -eq 3 ] && [ "$said" = "$FAILED_LINE" ]; } \
  || unfit+="on a tree whose mode reads required the root's stand-in does not exit 3 with its one line on standard error: exit=$probed, it wrote: $said$NL"
rm -rf "$SB/probe" "$SB/verification-ran"
left=$(left_in_tmp)
[ -z "$left" ] || unfit+="the directory the run gets as TMPDIR is not empty before the run:$NL$left$NL"
before=$(git -C "$SB/root" rev-parse HEAD 2>&1)
sums "$SB/root" > "$SB/root-sums"
grep -q ' \./catalogue-policy.yaml$' "$SB/root-sums" || unfit+="the list of the root's checksums does not name its policy file$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the run that fails needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  else
    wrong=()
    failed=$seen
    [ "$rc" -eq 3 ] || wrong+=("the run that fails: exit=$rc, wanted 3, the exit status of the script that failed")
    grep -qxF -e "$FAILED_LINE" "$SB/err" || wrong+=("the run that fails: standard error does not hold the line of the script that failed, '$FAILED_LINE'")
    if [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
      held="$(find "$SB/seed" -mindepth 1 -maxdepth 1 2> /dev/null | wc -l) entries at its top"
      [ ! -d "$SB/seed/.git" ] || held+=", and a repository with $(git -C "$SB/seed" rev-list --all --count 2>&1) commit(s)"
      wrong+=("the run that fails: the new directory is there afterwards, with $held")
    fi
    left=$(left_in_tmp)
    [ -z "$left" ] || wrong+=("the run that fails: the directory it had as TMPDIR is not empty afterwards, $(grep -c . <<< "$left") path(s), the first of them:" "$(head -n 6 <<< "$left")")
    said=$(apart)
    [ -z "$said" ] || wrong+=("the run that fails: $said")
    after=$(git -C "$SB/root" rev-parse HEAD 2>&1)
    [ "$after" = "$before" ] || wrong+=("the run that fails: the root's commit is $after afterwards, it was $before")
    # --no-optional-locks: the question writes nothing into the repository it asks
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    [ -z "$state" ] || wrong+=("the run that fails: git status in the root is not empty afterwards:" "$state")
    differs=$(sums "$SB/root" | diff "$SB/root-sums" - 2>&1) \
      || wrong+=("the run that fails: the root's files are not as they were, by checksum and path (< before, > after)" "$differs")
    # the run that succeeds
    sandbox_ok=1
    fresh || sandbox_ok=0
    sound
    state=$(git -C "$SB/root" status --porcelain 2>&1)
    have=$(declared "$SB/root")
    left=$(left_in_tmp)
    if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$left" ] \
      || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
      || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
      fail "$name" "the sandbox is not as the run that succeeds needs it, the script was not run a second time" "git status: $state" \
        "the root declares:" "$have" ${left:+"the directory the run gets as TMPDIR is not empty before the run:" "$left"} ${unsound:+"$unsound"}
    else
      run
      if [ "$rc" -ne 0 ]; then
        wrong+=("the run that succeeds: exit=$rc, wanted 0")
      else
        left=$(left_in_tmp)
        [ -z "$left" ] || wrong+=("the run that succeeds: the directory it had as TMPDIR is not empty afterwards, $(grep -c . <<< "$left") path(s), the first of them:" "$(head -n 6 <<< "$left")")
        said=$(apart)
        [ -z "$said" ] || wrong+=("the run that succeeds: $said")
        # the seed is whole: as much of case 11 as shows that the move came last
        top=$(git -C "$SB/seed" rev-parse --show-toplevel 2>&1)
        if [ ! -d "$SB/seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$SB/seed" 2> /dev/null && pwd -P)" ]; then
          wrong+=("the run that succeeds: the seed at the new directory is no git repository of its own: $top")
        else
          open=$(git --no-optional-locks -C "$SB/seed" status --porcelain --untracked-files=all 2>&1)
          count=$(git -C "$SB/seed" rev-list --all --count 2>&1)
          { [ -z "$open" ] && [ "$count" = 1 ]; } \
            || wrong+=("the run that succeeds: the seed at the new directory is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
        fi
      fi
      if [ "${#wrong[@]}" -gt 0 ]; then
        fail "$name" "${wrong[@]}" "what the run that fails printed:" "$failed" "what the run that succeeds printed:" "$seen"
      else pass "$name"; fi
    fi
  fi
fi

# 13: what the command prints (Req 7.38). A run that succeeds says nothing on
# standard error. On standard output it passes on the lines of
# rename-catalogue.sh, as the rename printed them and in their order, and then
# says one line of its own, the last. It is one line, folded here:
#   seed-catalogue: wrote <new directory>, a seed of '<source repository>' at
#   commit <first 8 hex> as '<owner>/<repository>' under '<registry
#   namespace>': one active definition, <its name>, <n> other(s) switched off;
#   of <R> record(s) of past events <K> kept as written, <E> started empty,
#   <L> left out (<F> file(s)); <X> link(s) to what was left out now lead to
#   the source; README.md and SECURITY.md are still the source's own (Req 7.38)
# Nothing else is printed. The lines of lint-seed-treatments.sh, of
# one-image-copy.sh and of the seed's render-verification.sh are not shown,
# and no line names a path under the run's TMPDIR, where the seed was built
# and which holds nothing by then. The new directory reads as the caller wrote
# it. So this run is made as a caller standing in the sandbox would make it,
# with the new directory written as the one word seed, and the seed has to
# lie where that word leads from there. The rename's lines are taken from the
# run itself: the command is called through the directory beside writes, in
# which rename-catalogue.sh is wrapped and its standard output is kept. The
# trial rename of sound cannot give them: it renames a copy that still holds
# the files a seed leaves out and the root's removed list, so it counts more
# files and says one line more. It does show that the rename names no tree in
# its lines. The closing line is built here from the sandbox's own truth, and
# no number in it is taken from the command. The commit is the root's. The
# active definition is read from the seed's policy file, and n is the number
# of the other definitions under the seed's image directory. R, K, E and L are
# counted in the root's list: its entries of kind record, and those of them
# by their seed word. F is the number of files git tracks in the root that a
# leave-out entry names, and X the number of rows in the table of links_out.
# As the sandbox stands, K, E, L, F and X are 2, 5, 4, 10 and 12: all
# different, which is checked, so two of them swapped show. n is 2, as K is.
name="13: what the command prints: on a run that succeeds standard error is empty, and standard output is the rename's lines as the rename printed them, then one closing line, the last, which names the new directory as the caller wrote it, the source and the first 8 hex of its commit, the two new names, the one active definition and the count of the others, the records by their treatment, the files left out and the links written anew; no line of lint-seed-treatments.sh, one-image-copy.sh or render-verification.sh, and no path under the run's TMPDIR"
written=seed # the new directory as the caller writes it, standing in $SB
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
unfit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
# the rename names no tree in its lines: read on the trial rename of sound
{ [ -s "$SB/trial-renamed" ] && ! grep -qF -e "$SB" "$SB/trial-renamed"; } \
  || unfit+="the trial rename printed nothing, or a line of it names a path of the sandbox:$NL$(cat "$SB/trial-renamed" 2>&1)$NL"
grep -q '^echo "render-verification: ' "$SB/root/scripts/render-verification.sh" 2> /dev/null \
  || unfit+="the root's stand-in scripts/render-verification.sh says no line on standard output$NL"
# the numbers of the closing line, each counted in the sandbox
read -r R K E L <<< "$(tally)"
# shellcheck disable=SC2046  # one name on each line, none with a space
F=$(treatments $(git -C "$SB/root" ls-files 2>&1) | grep -c '^leave-out ')
X=$(links_out | grep -c .)
if [[ "$R $K $E $L $F $X" =~ ^[0-9]+(\ [0-9]+){5}$ ]]; then
  [ "$((K + E + L))" -eq "$R" ] || unfit+="the root's list has $R record(s), and $K kept, $E started empty and $L left out do not add up to that$NL"
  [ "$(printf '%s\n' "$K" "$E" "$L" "$F" "$X" | sort -u | grep -c .)" = 5 ] \
    || unfit+="K, E, L, F and X are not all different, so two of them swapped would not show: $K, $E, $L, $F and $X$NL"
else
  unfit+="the sandbox's numbers cannot be counted: R, K, E and L of the list read '$(tally)', F '$F', X '$X'$NL"
fi
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  # the command is called through $SB/beside, from $SB, with the new directory
  # as the one word
  spied "$NEW_NAMESPACE" "$written"
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -f "$SB/seed/catalogue-policy.yaml" ]; then
    fail "$name" "there is no seed at $SB/seed, where the word '$written' leads from the directory the run started in" "$seen"
  else
    wrong=()
    [ ! -s "$SB/err" ] || wrong+=("standard error is not empty:" "$(cat "$SB/err")")
    [ -s "$SB/rename-said" ] \
      || wrong+=("the rename-catalogue.sh beside the command printed nothing in this run: the command did not call the one beside it, or the rename said no line")
    active=$(declared "$SB/seed" | sed -n 's/^active_set: //p')
    [[ "$active" =~ ^[a-z0-9-]+$ ]] || wrong+=("the seed's policy file does not name one active definition: '$active'")
    others=$(find "$SB/seed/image" -mindepth 2 -maxdepth 2 -name image.yaml 2> /dev/null | grep -cvF -e "/image/$active/image.yaml")
    closing="seed-catalogue: wrote $written, a seed of '$FORMER_REPOSITORY' at commit ${commit:0:8} as '$NEW_REPOSITORY' under '$NEW_NAMESPACE': one active definition, $active, $others other(s) switched off; of $R record(s) of past events $K kept as written, $E started empty, $L left out ($F file(s)); $X link(s) to what was left out now lead to the source; README.md and SECURITY.md are still the source's own (Req 7.38)"
    { cat "$SB/rename-said" 2> /dev/null; printf '%s\n' "$closing"; } > "$SB/want-out"
    differs=$(diff "$SB/want-out" "$SB/out" 2>&1) \
      || wrong+=("standard output is not the rename's lines as the rename printed them and then the closing line, the last (< wanted, > printed)" "$differs")
    shown=$(grep -E '^(lint-seed-treatments|one-image-copy|render-verification):' "$SB/out")
    [ -z "$shown" ] || wrong+=("standard output holds a line of a command whose lines are not shown on a run that succeeds:" "$shown")
    tmp=$(cd "$SB/tmp" 2> /dev/null && pwd -P)
    named=$(cat "$SB/out" "$SB/err" | grep -F -e "$SB/tmp" -e "${tmp:-$SB/tmp}")
    [ -z "$named" ] || wrong+=("a line names a path under the run's TMPDIR, which holds nothing by then:" "$named")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 14: a new directory that is already there is refused (Req 7.40). A seed is
# written to a new directory only. Where the name the caller gives is taken,
# by a directory, by a file or by a link, the command writes nothing and says
# so in one line, the last on standard error, whole:
#   ::error::seed-catalogue: '<new directory>' is already there, and a seed is written to a new directory only: nothing was written (Req 7.40)
# <new directory> reads as the caller wrote it, a closing slash taken off. The
# run has the frame of every refusal, which before_refusal and refused hold:
# exit 2, nothing on standard output, what stood at the place still there, of
# the same kind and with the same bytes, nothing under TMPDIR, and the root as
# it was. And it comes before anything is done: the copy is not made, the
# rename is not called and the seed's scripts/render-verification.sh adds no
# line, which nothing_done holds on a run made through the directory of
# beside. The case makes six runs on one sandbox. A refusal leaves the root as
# it was, and that is held after each run, so the next one starts from the
# same root. The place is made new before each: a directory that holds one
# file; an empty directory; a file; a link to a directory elsewhere, where the
# link itself stays and the directory it leads to gets no new entry; a link
# that leads nowhere, where nothing appears at the path it names; and a
# directory again, named as a caller standing in the sandbox writes it, with a
# closing slash, seed/, where the line names it as seed. A command that does
# not look first moves the seed into a directory that is there, through a
# link too, and fails late on a file, with the whole seed built by then.
name="14: a new directory that is already there: be it a directory with a file in it, an empty directory, a file, a link to a directory elsewhere, a link that leads nowhere, or a directory named with a closing slash, the command exits 2 before anything is done, standard output is empty, the last line of standard error names it as the caller wrote it, without the slash, what was there is there still, of the same kind and byte for byte, TMPDIR is empty and the root is as it was"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for taken in "a directory that holds one file" "an empty directory" "a file" "a link to a directory elsewhere" "a link that leads nowhere" "a directory, named with a closing slash"; do
    # the place made new: what takes the name, the first line there says of
    # it, and the name as the caller writes it where that is not the whole path
    rm -rf "$SB/seed" "$SB/elsewhere" "$SB/nowhere" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called"
    mkdir "$SB/tmp"
    given=""
    case "$taken" in
      "a directory that holds one file")
        mkdir "$SB/seed" && echo "a file that was there" > "$SB/seed/kept.txt"
        first="a directory, and under it:" ;;
      "an empty directory")
        mkdir "$SB/seed"
        first="a directory, and under it:" ;;
      "a file")
        echo "a file that was there" > "$SB/seed"
        first="a file with the checksum "* ;;
      "a link to a directory elsewhere")
        mkdir "$SB/elsewhere" && echo "a file that was there" > "$SB/elsewhere/kept.txt" && ln -s "$SB/elsewhere" "$SB/seed"
        first="a link that holds the text $SB/elsewhere" ;;
      "a link that leads nowhere")
        ln -s "$SB/nowhere" "$SB/seed"
        first="a link that holds the text $SB/nowhere" ;;
      "a directory, named with a closing slash")
        mkdir "$SB/seed" && echo "a file that was there" > "$SB/seed/kept.txt"
        first="a directory, and under it:"
        given=seed/ ;;
    esac
    before_refusal "$SB/seed"
    # shellcheck disable=SC2053  # the right side is a pattern where it ends in a star
    if [[ "$(head -n 1 "$SB/noted-place")" != $first ]] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$taken: the place could not be made as the run needs it, the script was not run:" "$(cat "$SB/noted-place")")
      continue
    fi
    if [ -n "$given" ]; then spied "$NEW_NAMESPACE" "$given"; else spied; fi
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    written=${given:-$SB/seed}
    refused "$taken" "::error::seed-catalogue: '${written%/}' is already there, and a seed is written to a new directory only: nothing was written (Req 7.40)"
    nothing_done "$taken"
  done
  rm -rf "$SB/seed" "$SB/elsewhere" "$SB/nowhere"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 15: the place of the new directory taken while the run works is refused too
# (Req 7.40). The command looks at the place when it starts, and the seed is
# moved there as the last step, some time later. Something can appear there
# in between. So the command looks again right before the move, and where
# something stands there by then it refuses as case 14 has it: exit 2 and the
# same line, the last on standard error. What appeared is not the command's:
# it stays as it is, of the same kind and byte for byte, and the command never
# deletes at the place of the new directory what it did not put there. The
# thing is made to appear from inside the run. The root's stand-in
# scripts/render-verification.sh is the one that takes the place: the command
# runs the seed's own copy of it after the mode is written, and there it puts
# at $SB/seed what the environment variable SEED_TEST_APPEARS names. The case
# makes three runs on one sandbox, the place cleared before each: a file with
# some bytes appears, a directory that holds one file appears, and a link that
# leads nowhere appears. Before each run the stand-in is run once on a tree
# whose mode reads required, so that there can say what the thing is as the
# stand-in makes it, and the thing is taken away again. After the run the
# place holds exactly that: the file with its bytes, the directory with its
# one file and no new entry, the link with its text and still leading
# nowhere. The rest is the frame of every refusal, which refused holds:
# nothing under TMPDIR, the root as it was. This refusal comes after work was
# done, so nothing_done does not apply, and standard output may hold lines,
# the rename's. Of standard output the case holds only that it does not hold
# the closing line, which would say that a seed was written. A command that
# looks only once fails on the file and on the link when it moves the seed,
# and a cleanup that deletes what stands at the place then deletes what was
# never its own. Into the directory it moves the seed and says all went well.
name="15: the place taken while the run works: when a file, a directory that holds one file, or a link that leads nowhere appears at the place of the new directory during the run, the command exits 2 with the line of a new directory that is already there as the last on standard error, says no closing line, leaves what appeared exactly as it appeared, of the same kind and byte for byte, with no entry added, leaves TMPDIR empty and the root as it was"
sandbox_ok=1
fresh takes || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
# a tree whose mode reads required, on which the stand-in shows what it makes
rm -rf "$SB/probe"
{ mkdir "$SB/probe" && sed 's/^\(  provenance:\) report$/\1 required/' "$SB/root/catalogue-policy.yaml" > "$SB/probe/catalogue-policy.yaml"; } 2> /dev/null
said=$(mode "$SB/probe/catalogue-policy.yaml")
[ "$said" = required ] || unfit+="no tree whose mode reads required could be made for the read-back of the stand-in: $said$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for appears in file directory link; do
    # what the run is called in a line, and the first line there says of the thing
    case "$appears" in
      file) word="a file appears"; first="a file with the checksum "* ;;
      directory) word="a directory that holds one file appears"; first="a directory, and under it:" ;;
      link) word="a link that leads nowhere appears"; first="a link that holds the text $SB/nowhere" ;;
    esac
    # read back: the stand-in makes the thing on the tree whose mode reads
    # required. What there says of it is kept, and the thing is taken away
    rm -rf "$SB/seed" "$SB/nowhere" "$SB/tmp" "$SB/verification-ran"
    mkdir "$SB/tmp"
    SEED_TEST_APPEARS=$appears "$SB/root/scripts/render-verification.sh" "$SB/probe" > /dev/null 2>&1
    there "$SB/seed" > "$SB/made"
    rm -rf "$SB/seed" "$SB/nowhere" "$SB/verification-ran"
    # shellcheck disable=SC2053  # the right side is a pattern where it ends in a star
    if [[ "$(head -n 1 "$SB/made")" != $first ]] || [ "$(there "$SB/seed")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$word: the root's stand-in does not make it at the place on a tree whose mode reads required, or the place could not be cleared, the script was not run. What it made:" "$(cat "$SB/made")")
      continue
    fi
    before_refusal "$SB/seed" "$SB/made"
    # the assignment holds for this one run: the seed's stand-in reads it
    SEED_TEST_APPEARS=$appears run
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    refused "$word" "::error::seed-catalogue: '$SB/seed' is already there, and a seed is written to a new directory only: nothing was written (Req 7.40)" late
  done
  rm -rf "$SB/seed" "$SB/nowhere" "$SB/probe"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 16: the arguments are refused where they cannot be right (Req 7.40). The
# command takes three words or four: the new directory, the new repository,
# the new registry namespace, and the root where that is not the repository
# the command sits in. With fewer than three words or more than four, or with
# a new directory that is the empty word, it writes nothing and says how it is
# called, in one line, the last on standard error, whole:
#   ::error::seed-catalogue: usage: seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root] (Req 7.40)
# The run has the frame of every refusal, which before_refusal and refused
# hold, and it comes before anything is done, which nothing_done holds. The
# case makes six runs on one sandbox, each by with_words, from the directory
# the caller stands in, $SB/stand, made new before the run. No argument at
# all. Two arguments, one too few. Five arguments, one too many: the first
# four are right and the new directory, seed, is free, so nothing but the
# count is wrong, and no seed stands there afterwards. An empty word as the
# new directory, with the other three right. A slash alone as the new
# directory, which is the empty word once the closing slash is off. And two
# arguments again where the first names a directory that is there: the count
# is looked at before the place, so the line is this one and not case 14's,
# and the directory stays as it was. The frame is given the directory the
# caller stands in as the place, whole. A run that names no new directory has
# no other place, and a seed written there under any name shows. What stands
# at /, the top of the file system, is not read: it is not the sandbox's.
# Three arguments are not judged here: they are right by count, the root is
# then the repository the command sits in, and a later case holds that. A
# command that reads its words without counting them ends in bash's own words
# where one is missing, writes a seed where there is one too many, and does
# all the work for an empty name before the move fails.
name="16: the arguments: with no argument, with two, with five where the new directory is free, with an empty word or a slash alone as the new directory, and with two where the first names a directory that is there, the command exits 2 before anything is done, standard output is empty, the last line of standard error is the usage line, whole, the directory the caller stands in holds what it held, so no seed stands there, TMPDIR is empty and the root is as it was"
usage="::error::seed-catalogue: usage: seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root] (Req 7.40)"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "no argument" "two arguments" "five arguments" "an empty word as the new directory" "a slash alone as the new directory" "two arguments, and the first names a directory that is there"; do
    # the directory the caller stands in made new: empty, but for the last
    # run. Then the words of the run, and how many lines there says of the
    # directory
    rm -rf "$SB/stand" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called"
    mkdir "$SB/tmp" "$SB/stand"
    lines=1
    case "$given" in
      "no argument") words=() ;;
      "two arguments") words=(seed "$NEW_REPOSITORY") ;;
      "five arguments") words=(seed "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root" more) ;;
      "an empty word as the new directory") words=("" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root") ;;
      "a slash alone as the new directory") words=(/ "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root") ;;
      "two arguments, and the first names a directory that is there")
        mkdir "$SB/stand/seed" && echo "a file that was there" > "$SB/stand/seed/kept.txt"
        words=(seed "$NEW_REPOSITORY")
        lines=3 ;;
    esac
    before_refusal "$SB/stand"
    if [ "$(head -n 1 "$SB/noted-place")" != "a directory, and under it:" ] || [ "$(wc -l < "$SB/noted-place")" -ne "$lines" ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the directory the caller stands in could not be made as the run needs it, the script was not run:" "$(cat "$SB/noted-place")")
      continue
    fi
    with_words "${words[@]}"
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    refused "$given" "$usage"
    nothing_done "$given"
  done
  rm -rf "$SB/stand"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 17: the root defaults to the repository the command sits in (Req 7.38). The
# command is part of the tree it makes a seed of: it sits in the root's
# scripts directory, with the commands it builds on beside it. Called with
# three words, it takes as its root the directory above the one it sits in.
# So this case builds a root that holds the real command, tracked and
# committed like every other file, and beside it the real commands it builds
# on. The root's scripts/render-verification.sh stays the stand-in. This root
# has two names of its own, initech/catalogue and ghcr.io/initech/dhc. The
# real rename-catalogue.sh explains itself with the usual two, acme/catalogue
# and ghcr.io/acme/dhc, some of them in spellings it refuses to write, so a
# root under those names that holds it cannot be renamed. The case
# calls that copy, $SB/root/scripts/seed-catalogue.sh, by its whole path, and
# the caller stands in $SB/stand, which is neither the root nor inside it: a
# default taken from where the caller stands finds no repository there. Two
# runs are made. The first gives the root as the fourth word and writes its
# seed to $SB/seed. It shows that the copy works where it sits, and its seed
# is what the second is held against. The second gives three words, with the
# new directory as the one word seed, which leads to $SB/stand/seed. Each run
# exits 0 and says nothing on standard error. Its seed is whole, a repository
# of its own with one commit and nothing uncommitted, under the two new
# names. It is a seed of that root: the entry of its log and the message of
# its commit name the root's repository and the root's commit, all 40 hex
# digits, and the closing line names them too, the commit by its first 8. The
# root is only read: after each run its commit, its git status and the
# checksums of its files are what they were, though the command and the
# commands beside it run from inside it. TMPDIR is empty after each run. Then
# the two seeds are held against each other. They are the same file for file,
# by checksum and path, .git aside, and the two commits hold the same tree.
# The commits themselves may differ, for each carries the time it was made.
# Standard output is the same too, but for the new directory's name in the
# closing line. And the directory the caller stands in holds the seed and
# nothing else. A command called by a link that leads to the root's copy from
# elsewhere is not judged here. A command that reads a fourth word without
# asking whether one was given ends in bash's own words there.
name="17: the default root: called as the root's own copy, scripts/seed-catalogue.sh in the root, with three words from a directory outside the root, the command exits 0 and writes a whole seed of that root: the log's entry, the commit's message and the closing line name the root's repository and the root's commit; the seed is file for file the one the same copy writes where the root is given as the fourth word, with the same tree in its commit and the same standard output but for the new directory's name; after each run the root is as it was in its commit, its git status and every file's bytes, and TMPDIR is empty; the directory the caller stands in holds the seed and nothing else"
copy="$SB/root/scripts/seed-catalogue.sh" # the root's own copy of the command
former_repository=initech/catalogue # the two names of this case's root
former_namespace=ghcr.io/initech/dhc
sandbox_ok=1
# the two assignments hold for this one call: the builders write these names
FORMER_REPOSITORY=$former_repository FORMER_NAMESPACE=$former_namespace fresh commands || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
have=$(declared "$SB/root")
unfit=""
[ -e "$SEED" ] || unfit+="the script is missing: no $SEED$NL"
[ "$FORMER_REPOSITORY" != "$former_repository" ] || unfit+="the suite's usual former names did not come back after the root was built: FORMER_REPOSITORY reads $FORMER_REPOSITORY$NL"
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || unfit+="the root's commit is no 40 hex digits: $commit$NL"
for file in $COMMANDS; do
  { cmp -s "$HERE/$file" "$SB/root/scripts/$file" && [ -x "$SB/root/scripts/$file" ] \
    && git -C "$SB/root" ls-files --error-unmatch "scripts/$file" > /dev/null 2>&1; } \
    || unfit+="the root does not hold scripts/$file as the real one: byte for byte, executable and tracked$NL"
done
rm -rf "$SB/stand"
mkdir "$SB/stand" 2> /dev/null
said=$(there "$SB/stand")
[ "$said" = "a directory, and under it:" ] || unfit+="the directory the caller stands in is not new and empty:$NL$said$NL"
left=$(left_in_tmp)
[ -z "$left" ] || unfit+="the directory the runs get as TMPDIR is not empty before them:$NL$left$NL"
sums "$SB/root" > "$SB/root-sums"
grep -q ' \./scripts/seed-catalogue.sh$' "$SB/root-sums" || unfit+="the list of the root's checksums does not name the root's copy of the command$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$former_repository" "$former_namespace" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  printed=()
  missing=0
  for given in "with the root as the fourth word" "with three words"; do
    # the words of the run, where its seed lies, and the file its standard
    # output is kept in
    case "$given" in
      "with the root as the fourth word") words=("$SB/seed" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root"); seed="$SB/seed"; kept="$SB/out-given" ;;
      "with three words") words=(seed "$NEW_REPOSITORY" "$NEW_NAMESPACE"); seed="$SB/stand/seed"; kept="$SB/out-default" ;;
    esac
    # the assignment holds for this one call: the root's own copy is called
    CALLED_AS="$copy" with_words "${words[@]}"
    if [ "$rc" -eq 127 ]; then missing=1; break; fi
    cp "$SB/out" "$kept"
    printed+=("what the run $given printed:" "$seen")
    [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0")
    [ ! -s "$SB/err" ] || wrong+=("$given: standard error is not empty:" "$(cat "$SB/err")")
    top=$(git -C "$seed" rev-parse --show-toplevel 2>&1)
    if [ ! -f "$seed/catalogue-policy.yaml" ]; then
      wrong+=("$given: there is no seed at $seed")
    elif [ ! -d "$seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$seed" 2> /dev/null && pwd -P)" ]; then
      wrong+=("$given: the seed at $seed is no git repository of its own: $top")
    else
      # --no-optional-locks: the question writes nothing into the repository it asks
      open=$(git --no-optional-locks -C "$seed" status --porcelain --untracked-files=all 2>&1)
      count=$(git -C "$seed" rev-list --all --count 2>&1)
      { [ -z "$open" ] && [ "$count" = 1 ]; } \
        || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
      differs=$(diff <(names "$NEW_REPOSITORY" "$NEW_NAMESPACE" alpha) <(declared "$seed")) \
        || wrong+=("$given: the seed does not declare the two new names with alpha alone active (< wanted, > in the seed)" "$differs")
      { grep -qxF -e "## $TODAY: this catalogue starts as a seed of $former_repository" "$seed/triage/LOG.md" \
        && grep -qF -e "\`$former_repository\` at commit $commit." "$seed/triage/LOG.md"; } 2> /dev/null \
        || wrong+=("$given: the entry of the seed's log does not name the root's repository, $former_repository, and the root's commit, $commit. The entry starts:" "$(grep -A 5 -- "$DATED" "$seed/triage/LOG.md" 2>&1 | head -n 6)")
      message=$(git -C "$seed" log -1 --format=%B 2>&1)
      [ "$message" = "a seed of $former_repository at commit $commit" ] \
        || wrong+=("$given: the commit's message is not the one line 'a seed of $former_repository at commit $commit':" "$message")
      start="seed-catalogue: wrote ${words[0]}, a seed of '$former_repository' at commit ${commit:0:8} as '$NEW_REPOSITORY' under '$NEW_NAMESPACE': "
      closing=$(tail -n 1 "$SB/out")
      [[ "$closing" == "$start"* ]] \
        || wrong+=("$given: the closing line does not start with the new directory as the caller wrote it, the root's repository and the first 8 hex of the root's commit (the start wanted, then the line printed):" "$start" "$closing")
    fi
    after=$(git -C "$SB/root" rev-parse HEAD 2>&1)
    [ "$after" = "$commit" ] || wrong+=("$given: the root's commit is $after afterwards, it was $commit")
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    [ -z "$state" ] || wrong+=("$given: git status in the root is not empty afterwards:" "$state")
    differs=$(sums "$SB/root" | diff "$SB/root-sums" - 2>&1) \
      || wrong+=("$given: the root's files are not as they were, by checksum and path (< before, > after)" "$differs")
    left=$(left_in_tmp)
    if [ -n "$left" ]; then
      wrong+=("$given: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$left") path(s), the first of them:" "$(head -n 6 <<< "$left")")
      # made new, so that the next run is judged by what it leaves itself
      rm -rf "$SB/tmp"
      mkdir "$SB/tmp"
    fi
  done
  # the two seeds against each other, where both are there
  if [ "$missing" -eq 0 ] && [ -f "$SB/seed/catalogue-policy.yaml" ] && [ -f "$SB/stand/seed/catalogue-policy.yaml" ]; then
    differs=$(diff <(sums "$SB/seed") <(sums "$SB/stand/seed") 2>&1) \
      || wrong+=("the seed written with three words is not, file for file, the seed written with the root as the fourth word, by checksum and path, .git aside: $(grep -c '^[<>]' <<< "$differs") line(s) differ, the first of them (< the root as the fourth word, > three words):" "$(grep '^[<>]' <<< "$differs" | head -n 6)")
    given_tree=$(git -C "$SB/seed" rev-parse 'HEAD^{tree}' 2>&1)
    default_tree=$(git -C "$SB/stand/seed" rev-parse 'HEAD^{tree}' 2>&1)
    { [[ "$given_tree" =~ ^[0-9a-f]{40}$ ]] && [ "$default_tree" = "$given_tree" ]; } \
      || wrong+=("the commits of the two seeds do not hold the same tree (git rev-parse HEAD^{tree}): $given_tree with the root as the fourth word, $default_tree with three words")
    # standard output wanted: the first run's, its closing line with the new
    # directory as the second run's caller wrote it
    closing=$(tail -n 1 "$SB/out-given")
    { sed '$d' "$SB/out-given"; printf '%s\n' "seed-catalogue: wrote seed, ${closing#"seed-catalogue: wrote $SB/seed, "}"; } > "$SB/want-out"
    differs=$(diff "$SB/want-out" "$SB/out-default" 2>&1) \
      || wrong+=("standard output with three words is not that of the run with the root as the fourth word, but for the new directory's name in the closing line (< wanted, > printed)" "$differs")
  fi
  extra=$(ls -A "$SB/stand" 2>&1 | grep -vxF -e seed)
  [ -z "$extra" ] || wrong+=("the directory the caller stands in holds more than the seed:" "$extra")
  rm -rf "$SB/seed" "$SB/stand"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "${printed[@]}"
  else pass "$name"; fi
fi

# 18: a new directory inside the root is refused (Req 7.40). The root is only
# read, and a seed is a tree of its own: written into the root it would stand
# there as a directory git does not track, with a repository in it. So where
# the new directory would lie inside the root, the command writes nothing and
# says so in one line, the last on standard error, whole:
#   ::error::seed-catalogue: '<new directory>' lies inside '<root>', the repository it would be a seed of: nothing was written (Req 7.40)
# Both names read as the caller wrote them, and where no root was given, the
# root reads as the command took it. What counts is where the path leads, not
# how it is written. The case makes seven runs that are refused, on one
# sandbox, each held by before_refusal, refused and nothing_done. The whole
# path, $SB/root/seed. A place deeper in the root, $SB/root/docs/seed. A path
# that is outside the root by its text and leads into it through ..,
# $SB/stand/../root/seed. The one word seed, and the relative path
# ./docs/seed, each from a caller who stands in the root. A path through a
# link: $SB/door lies outside the root and leads to the root's docs directory,
# and the new directory is named below it, $SB/door/seed. And the whole path
# again where the command is the root's own copy and no root is given. For
# that run the root holds the real command and the real ones it builds on, as
# in case 17, and it has that case's two names. The six runs before it call
# the command through the directory of beside, with this root given. Before
# each run the case reads back that the path as written leads to the place it
# means, that the place lies under the root and holds nothing, and that git
# status in the root is empty. The frame's root as it was is the point here:
# after a refusal the root has no new entry anywhere, which refused holds by
# git status and by the checksum and path of every file. In the run of the
# root's own copy the wrapped copy and rename of beside are not called, so of
# nothing_done only the stand-in's line can tell there. One more run is not
# refused: $SB/root-seed, a sibling of the root whose name begins with the
# root's. It lies outside the root, so the command exits 0, a whole seed
# stands there and the root is as it was. A check of the path's text by its
# start alone would refuse the sibling, and would let the path through .., the
# two relative ones and the one through the link pass. A command that does not
# look writes the seed into the root and says all went well.
name="18: a new directory inside the root: named by its whole path, deeper in the root, through .., by one word or by a relative path from a caller who stands in the root, through a link that lies outside the root, or by its whole path where the root is the default, the command exits 2 before anything is done, standard output is empty, the last line of standard error names the new directory and the root as the caller wrote them, nothing stands at the place, TMPDIR is empty and the root is as it was, with no new entry; a sibling whose name begins with the root's is not refused and gets a whole seed"
former_repository=initech/catalogue # the two names of this case's root, as in case 17
former_namespace=ghcr.io/initech/dhc
sandbox_ok=1
# the two assignments hold for this one call: the builders write these names
FORMER_REPOSITORY=$former_repository FORMER_NAMESPACE=$former_namespace fresh commands || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
[ -e "$SEED" ] || unfit+="the script is missing: no $SEED$NL"
[ "$FORMER_REPOSITORY" != "$former_repository" ] || unfit+="the suite's usual former names did not come back after the root was built: FORMER_REPOSITORY reads $FORMER_REPOSITORY$NL"
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
cmp -s "$SEED" "$SB/root/scripts/seed-catalogue.sh" || unfit+="the root does not hold the real command as scripts/seed-catalogue.sh$NL"
[ -d "$SB/root/docs" ] || unfit+="the root has no directory docs$NL"
rm -rf "$SB/root-seed" "$SB/door"
# the root's path with every link followed: what lies inside the root lies under it
top=$(realpath -- "$SB/root" 2>&1)
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$former_repository" "$former_namespace" "alpha beta gamma")" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "the whole path" "a place deeper in the root" "a path through .." "one word from a caller who stands in the root" "a relative path from a caller who stands in the root" "a path through a link outside the root" "the whole path, the root's own copy with no root given"; do
    # the run made ready: the new directory as the caller writes it, the place
    # it means, and what is not as usual: where the caller stands, the path
    # the command is called by, the root as a word
    rm -rf "$SB/root/seed" "$SB/root/docs/seed" "$SB/door" "$SB/stand" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called"
    mkdir "$SB/tmp" "$SB/stand"
    stands=""
    as=""
    root=("$SB/root")
    case "$given" in
      "the whole path") written="$SB/root/seed"; place="$SB/root/seed" ;;
      "a place deeper in the root") written="$SB/root/docs/seed"; place="$SB/root/docs/seed" ;;
      "a path through ..") written="$SB/stand/../root/seed"; place="$SB/root/seed" ;;
      "one word from a caller who stands in the root") written=seed; stands="$SB/root"; place="$SB/root/seed" ;;
      "a relative path from a caller who stands in the root") written=./docs/seed; stands="$SB/root"; place="$SB/root/docs/seed" ;;
      "a path through a link outside the root")
        ln -s "$SB/root/docs" "$SB/door"
        written="$SB/door/seed"; place="$SB/root/docs/seed" ;;
      "the whole path, the root's own copy with no root given")
        written="$SB/root/seed"; place="$SB/root/seed"
        as="$SB/root/scripts/seed-catalogue.sh"; root=() ;;
    esac
    before_refusal "$place"
    leads=$(cd "${stands:-$SB/stand}" 2> /dev/null && realpath -m -- "$written" 2>&1)
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    if [ "$(cat "$SB/noted-place")" != nothing ] || [ "$leads" != "$(realpath -m -- "$place" 2>&1)" ] || [[ "$leads" != "$top"/* ]] \
      || [ -n "$state" ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the run could not be made ready, the script was not run: '$written' leads to $leads, the place meant is $place, under the root $top, and holds: $(head -n 1 "$SB/noted-place"). git status in the root says: ${state:-nothing}")
      continue
    fi
    # the two assignments hold for this one call, and an empty one changes nothing
    CALLED_AS=$as STANDS_IN=$stands with_words "$written" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "${root[@]}"
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    refused "$given" "::error::seed-catalogue: '$written' lies inside '$SB/root', the repository it would be a seed of: nothing was written (Req 7.40)"
    nothing_done "$given"
  done
  rm -rf "$SB/root/seed" "$SB/root/docs/seed" "$SB/door"
  # the run that is not refused
  if [ "$missing" -eq 0 ]; then
    given="a sibling whose name begins with the root's"
    seed="$SB/root-seed"
    rm -rf "$SB/stand" "$SB/tmp" "$seed"
    mkdir "$SB/tmp" "$SB/stand"
    leads=$(realpath -m -- "$seed" 2>&1)
    commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    sums "$SB/root" > "$SB/root-sums"
    if [[ "$leads" != "$top"* ]] || [[ "$leads" == "$top"/* ]] || [ -n "$state" ] || [ -e "$seed" ] || [ -L "$seed" ]; then
      wrong+=("$given: the run could not be made ready, the script was not run: '$seed' leads to $leads, which is to begin with the root's path, $top, and not to lie under it. git status in the root says: ${state:-nothing}")
    else
      with_words "$seed" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root"
      [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0, for the place lies outside the root. The last line of standard error:" "$(tail -n 1 "$SB/err")")
      top_of=$(git -C "$seed" rev-parse --show-toplevel 2>&1)
      if [ ! -f "$seed/catalogue-policy.yaml" ]; then
        wrong+=("$given: there is no seed at $seed")
      elif [ ! -d "$seed/.git" ] || [ "$(cd "$top_of" 2> /dev/null && pwd -P)" != "$(cd "$seed" 2> /dev/null && pwd -P)" ]; then
        wrong+=("$given: the seed at $seed is no git repository of its own: $top_of")
      else
        # --no-optional-locks: the question writes nothing into the repository it asks
        open=$(git --no-optional-locks -C "$seed" status --porcelain --untracked-files=all 2>&1)
        count=$(git -C "$seed" rev-list --all --count 2>&1)
        { [ -z "$open" ] && [ "$count" = 1 ]; } \
          || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
        differs=$(diff <(names "$NEW_REPOSITORY" "$NEW_NAMESPACE" alpha) <(declared "$seed")) \
          || wrong+=("$given: the seed does not declare the two new names with alpha alone active (< wanted, > in the seed)" "$differs")
      fi
      after=$(git -C "$SB/root" rev-parse HEAD 2>&1)
      [ "$after" = "$commit" ] || wrong+=("$given: the root's commit is $after afterwards, it was $commit")
      state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
      [ -z "$state" ] || wrong+=("$given: git status in the root is not empty afterwards:" "$state")
      differs=$(sums "$SB/root" | diff "$SB/root-sums" - 2>&1) \
        || wrong+=("$given: the root's files are not as they were, by checksum and path (< before, > after)" "$differs")
      left=$(left_in_tmp)
      [ -z "$left" ] || wrong+=("$given: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$left") path(s), the first of them:" "$(head -n 6 <<< "$left")")
    fi
  fi
  rm -rf "$SB/root-seed" "$SB/stand"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 19: a record without a declared treatment is refused (Req 7.40). What a seed
# does with a record of past events is the list's to say, in the record's seed
# word, and scripts/lint-seed-treatments.sh holds that every record says one
# of the three. The command does not judge the list itself. Before anything is
# done it calls the lint beside it with the root, and where the lint does not
# exit 0 it writes nothing. The lint's own lines are handed on to standard
# error as the lint printed them, and the line behind them, the last, is whole:
#   ::error::seed-catalogue: scripts/lint-seed-treatments.sh does not pass on '<root>', so what a seed does with each record is not declared: nothing was written (Req 7.40)
# <root> reads as the caller wrote it. The lint prints a fault of the list on
# its standard output, and the command's standard output stays empty on a
# refusal, so the lines change sides. The case makes four runs on one sandbox,
# each through the directory of beside, whose wrapped lint notes every call.
# The first is on the root as fresh wrote it and succeeds. linted holds that
# the lint was called once, before the copy, with the root as its one word.
# That the lint's line is not printed on a run that succeeds is held by case
# 13. The three others are refused, each on a root whose list is faulty in one
# way. The record notes/old.md says no seed word. The record triage/LOG.md
# says reset, which is none of the three. And the key leave is written left,
# so the file holds no list under leave and the lint can judge no record: it
# exits 2 there, and 1 in the two runs before. sound holds the lint green, so
# it is run on the root as fresh wrote it. Each faulty list is then written
# from that root's list by one change and taken into the root's one commit.
# The read-back for such a root is the real lint, run on it: its exit status
# and its one line are what the run names, and git status in the root is
# empty. Each refused run has the frame of before_refusal and refused, did no
# work by nothing_done, and called the lint as linted says. Standard error is
# held whole: the lint's lines of the read-back, then the refusal's line. A
# command that never asks the lint takes a record without a word, or with a
# word it does not know, for one to keep, writes the seed and says all went
# well. On a file without a list under leave it ends in python3's own error
# after the copy was made.
name="19: a record without a declared treatment: on a root whose list names a record with no seed word, a record whose word is none of the three, or holds no list under leave, the command calls lint-seed-treatments.sh beside it once, before the copy, with the root, hands the lint's own lines on to standard error and refuses: exit 2 before anything is done, standard output empty, the refusal's line the last on standard error, nothing at the place, TMPDIR empty and the root as it was; on the usual root the lint is called the same way and the run succeeds"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
cp "$SB/root/records-and-fixtures.yaml" "$SB/list-as-written" 2> /dev/null || unfit+="the root's list cannot be kept for the faulty ones to be written from$NL"
# read back: the wrapped lint is the real one, and it notes its call
said=$("$SB/beside/lint-seed-treatments.sh" "$SB/root" 2>&1); probed=$?
{ [ "$probed" -eq 0 ] && [ "$(cat "$SB/lint-called" 2> /dev/null)" = "before the copy$TAB$SB/root" ]; } \
  || unfit+="the lint in the directory that stands in for the command's own does not pass on the root and note its one call: exit=$probed, it said: $said$NL"
rm -f "$SB/lint-called"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  # the run that succeeds, on the root as fresh wrote it
  given="the usual root"
  spied
  if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1
  else
    [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0. The last line of standard error:" "$(tail -n 1 "$SB/err")")
    linted "$given"
  fi
  refusal="::error::seed-catalogue: scripts/lint-seed-treatments.sh does not pass on '$SB/root', so what a seed does with each record is not declared: nothing was written (Req 7.40)"
  for given in "a record with no seed word" "a record whose word is none of the three" "no list under leave"; do
    [ "$missing" -eq 0 ] || break
    # the one change that makes the list faulty, the exit status of the lint
    # on such a list, and the lint's one line
    case "$given" in
      "a record with no seed word")
        change='/^  - path: notes\/old\.md$/,/^    seed: /{/^    seed: /d}'
        lint_exit=1
        line="::error file=records-and-fixtures.yaml::lint-seed-treatments: notes/old.md: a record of past events with no treatment in a seed: seed is one of keep, start-empty, leave-out (Req 7.37)" ;;
      "a record whose word is none of the three")
        change='/^  - path: triage\/LOG\.md$/,/^    seed: /s/^    seed: .*/    seed: reset/'
        lint_exit=1
        line="::error file=records-and-fixtures.yaml::lint-seed-treatments: triage/LOG.md: seed 'reset' is none of keep, start-empty, leave-out (Req 7.37)" ;;
      "no list under leave")
        change='s/^leave:$/left:/'
        lint_exit=2
        line="::error file=records-and-fixtures.yaml::lint-seed-treatments: no list under leave, so no record was judged" ;;
    esac
    rm -rf "$SB/seed" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    mkdir "$SB/tmp"
    # the list written that way, from the one fresh wrote, and taken into the
    # root's one commit
    { sed -e "$change" "$SB/list-as-written" > "$SB/root/records-and-fixtures.yaml" \
      && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -a --amend -m "the sandbox"; } > /dev/null 2>&1
    # read back: the real lint on this root, its exit status and its lines
    "$HERE/lint-seed-treatments.sh" "$SB/root" > "$SB/lint-said" 2>&1; lint_rc=$?
    before_refusal "$SB/seed"
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    if [ "$lint_rc" -ne "$lint_exit" ] || [ "$(cat "$SB/lint-said")" != "$line" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the root could not be made as the run needs it, the script was not run: the lint exits $lint_rc on it, wanted $lint_exit, with the one line '$line'. It said:" "$(cat "$SB/lint-said")" "commits in the root: $commits, and git status there says: ${state:-nothing}")
      continue
    fi
    spied
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    refused "$given" "$refusal"
    nothing_done "$given"
    linted "$given"
    differs=$({ cat "$SB/lint-said"; printf '%s\n' "$refusal"; } | diff - "$SB/err" 2>&1) \
      || wrong+=("$given: standard error is not the lint's own lines and then the refusal's line, $(grep -c '^[<>]' <<< "$differs") line(s) differ, the first of them (< wanted, > printed):" "$(grep '^[<>]' <<< "$differs" | head -n 6)")
  done
  rm -rf "$SB/seed"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 20: a record that is to start empty and has no empty form is refused
# (Req 7.40). A record with the seed word start-empty is not carried into a
# seed as the root holds it, and it is not left out: the seed holds it in an
# empty form, which the command writes. The command has such a form for five
# paths, triage/LOG.md, docs/live-evidence.md, triage/revocations.yaml,
# conductor/tracks.md and conductor/index.md, and cases 3, 4, 5 and 9 hold on
# the usual root what each form is. For any other path it has none, and it
# guesses none. So before anything is done, after the lint and before the
# copy, it holds every start-empty record of the root's list against the
# five, by the path as the list writes it. For the first in the list's order
# that is none of them it writes nothing and says so in one line, the last on
# standard error, whole:
#   ::error::seed-catalogue: '<path>' is to start empty in a seed, and this command knows no empty form of it: nothing was written (Req 7.40)
# <path> reads as the list writes it. The lint passes on such a list, for
# start-empty is one of the three words. The case makes five runs on one
# sandbox, each on a root whose list differs from the one fresh wrote by one
# change, taken into the root's one commit, as in case 19. A file of its own:
# notes/old.md says start-empty. A directory: docs/decisions/ says it. A
# pattern: triage/accepted-risk/*.yaml says it. One of the five in another
# spelling: the log's entry is written ./triage/LOG.md, which is not the path
# its form goes by. And two entries at once, docs/decisions/ and
# conductor/tracks/: the line names docs/decisions/, the first in the list's
# order, which is neither the last of the two nor the first by the alphabet.
# Before each run the case reads back that the real lint passes on the root,
# that formless, which reads the list as YAML, names exactly the paths the
# run means, in the list's order, and that git status in the root is empty.
# On the root as fresh wrote it formless names no path. Each run has the
# frame of before_refusal and refused, did no work by nothing_done, and
# called the lint first, as linted says. A command that looks a path up among
# its forms and goes on where it finds none carries the record whole into the
# seed, counts it as started empty and says all went well.
name="20: a record to start empty with no empty form: on a root whose list says start-empty of a file of its own, of a directory, of a pattern, of one of the five paths in another spelling, or of two entries at once, the command exits 2 after the lint and before anything is done, standard output is empty, the last line of standard error names the path as the list writes it, the first in the list's order where there are two, nothing stands at the place, TMPDIR is empty and the root is as it was"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
cp "$SB/root/records-and-fixtures.yaml" "$SB/list-as-written" 2> /dev/null || unfit+="the root's list cannot be kept for the changed ones to be written from$NL"
said=$(formless)
[ -z "$said" ] || unfit+="on the root as it was written a record that is to start empty has a path that is none of the five:$NL$said$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  # what sed writes in the place of an entry's seed line
  word='s/^    seed: .*/    seed: start-empty/'
  for given in "a file of its own" "a directory" "a pattern" "one of the five in another spelling" "two entries at once"; do
    # the change that makes the list say it, and the paths formless is to
    # name then, the first of them the one the refusal's line names
    case "$given" in
      "a file of its own")
        changes=(-e "/^  - path: notes\\/old\\.md\$/,/^    seed: /$word")
        want=notes/old.md ;;
      "a directory")
        changes=(-e "/^  - path: docs\\/decisions\\/\$/,/^    seed: /$word")
        want=docs/decisions/ ;;
      "a pattern")
        changes=(-e "/^  - path: triage\\/accepted-risk\\/\\*\\.yaml\$/,/^    seed: /$word")
        want='triage/accepted-risk/*.yaml' ;;
      "one of the five in another spelling")
        changes=(-e 's|^  - path: triage/LOG\.md$|  - path: ./triage/LOG.md|')
        want=./triage/LOG.md ;;
      "two entries at once")
        changes=(-e "/^  - path: docs\\/decisions\\/\$/,/^    seed: /$word" -e "/^  - path: conductor\\/tracks\\/\$/,/^    seed: /$word")
        want="docs/decisions/${NL}conductor/tracks/" ;;
    esac
    rm -rf "$SB/seed" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    mkdir "$SB/tmp"
    # the list written that way, from the one fresh wrote, and taken into the
    # root's one commit
    { sed "${changes[@]}" "$SB/list-as-written" > "$SB/root/records-and-fixtures.yaml" \
      && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -a --amend -m "the sandbox"; } > /dev/null 2>&1
    # read back: the real lint passes on this root, and the list says
    # start-empty of the paths the run means and of no other without a form
    said=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1); lint_rc=$?
    named=$(formless)
    before_refusal "$SB/seed"
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    if [ "$lint_rc" -ne 0 ] || [ "$named" != "$want" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the root could not be made as the run needs it, the script was not run: the lint exits $lint_rc on it, wanted 0, and says:" "$said" "the list says start-empty, with no form, of:" "${named:-no path}" "wanted:" "$want" "commits in the root: $commits, and git status there says: ${state:-nothing}")
      continue
    fi
    spied
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    refused "$given" "::error::seed-catalogue: '${want%%"$NL"*}' is to start empty in a seed, and this command knows no empty form of it: nothing was written (Req 7.40)"
    nothing_done "$given"
    linted "$given"
  done
  rm -rf "$SB/seed"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 21: one file that two entries of the list treat differently is refused
# (Req 7.40). An entry names files by its path: a whole name, a directory
# with a closing slash and everything under it, or a pattern whose star
# crosses no slash. So two entries can name one tracked file, and where one
# says keep and the other leave-out, the list does not say what a seed does
# with that file. The lint does not hold this, and the command does not
# guess. After the lint and the look at the forms, before the copy, it holds
# the files git tracks in the root against the list's entries. An entry of
# kind fixture counts as keep, for a seed keeps every fixture. For the first
# file in git's order that two entries name with two treatments it writes
# nothing and says so in one line, the last on standard error, whole:
#   ::error::seed-catalogue: '<file>' is named by two entries with two treatments, '<entry a>' with <word a> and '<entry b>' with <word b>: nothing was written (Req 7.40)
# The two entries stand in the list's order, each by its path as the list
# writes it, and a word is keep, start-empty or leave-out. The case makes
# five refused runs on one sandbox. For each the list is the one fresh wrote
# with one or two entries more, put first or last in it, and it is taken into
# the root's one commit. A directory kept and a file in it left out by a
# pattern: docs/decisions/0002-*.md says leave-out, last in the list. A
# directory left out and one file in it kept by its whole path:
# docs/archive/first-plan.md says keep, first in the list, so the file's own
# entry is the one named first. Files that start empty under a directory
# left out: triage/ says leave-out, and the log and the revocation record lie
# under it. The line names the log, the first of the two in git's order. A
# fixture's file that a record leaves out: scripts/hello* says leave-out,
# last in the list, and scripts/hello_test.sh is a fixture by
# scripts/*_test.sh, named with keep. Two patterns meet in that one file.
# And two files at once: docs/archive/first-plan.md and triage/LOG.md each
# say keep, last in the list. The line names docs/archive/first-plan.md, the
# first in git's order, though the log's own entry is the first of the list.
# Before each run the case reads back that the real lint passes on the root,
# that named_twice, which reads the list and git's names for itself, says
# exactly the lines the run means, and that git status in the root is empty.
# On the root as fresh wrote it named_twice says nothing. Each refused run
# has the frame of before_refusal and refused, did no work by nothing_done,
# and called the lint first, as linted says. A sixth run is not refused:
# docs/archive/*.md says leave-out under docs/archive/, which says leave-out
# too. One file is named twice there, with one treatment, so the list says
# what a seed does with it: exit 0, a whole seed, and the file is not in it.
# A command that applies each entry by itself deletes a file one entry
# keeps, or writes a record anew and deletes it, and says all went well.
name="21: one file, two treatments: on a root whose list names one tracked file by two entries with two treatments, be it a kept directory and a pattern left out, a directory left out and a whole path kept, a file that starts empty under a directory left out, or a fixture's file that a record leaves out, the command exits 2 after the lint and before anything is done, standard output is empty, the last line of standard error names the file, the first in git's order where there are two, and the two entries in the list's order with their words, nothing stands at the place, TMPDIR is empty and the root is as it was; two entries that name one file with the same treatment are not refused"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
cp "$SB/root/records-and-fixtures.yaml" "$SB/list-as-written" 2> /dev/null || unfit+="the root's list cannot be kept for the changed ones to be written from$NL"
said=$(named_twice)
[ -z "$said" ] || unfit+="on the root as it was written a file is named by two entries with two treatments:$NL$said$NL"
said=$(treatments scripts/hello_test.sh docs/archive/first-plan.md)
[ "$said" = "fixture scripts/hello_test.sh${NL}leave-out docs/archive/first-plan.md" ] \
  || unfit+="the root's list does not name scripts/hello_test.sh as a fixture and docs/archive/first-plan.md once, with leave-out:$NL$said$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "a directory kept and a file in it left out by a pattern" "a directory left out and one file in it kept by its whole path" "files that start empty under a directory left out" "a fixture's file that a record leaves out" "two files at once" "one file named twice with the same treatment"; do
    # the entries the run puts first or last in the list, and the lines
    # named_twice is to say then: the first is the one the refusal's line
    # names. The last run has no such line and is not refused
    first=""
    last=""
    case "$given" in
      "a directory kept and a file in it left out by a pattern")
        last=$(record_entry 'docs/decisions/0002-*.md' leave-out)
        want="docs/decisions/0002-after-the-first-plan.md${TAB}docs/decisions/${TAB}keep${TAB}docs/decisions/0002-*.md${TAB}leave-out" ;;
      "a directory left out and one file in it kept by its whole path")
        first=$(record_entry docs/archive/first-plan.md keep)
        want="docs/archive/first-plan.md${TAB}docs/archive/first-plan.md${TAB}keep${TAB}docs/archive/${TAB}leave-out" ;;
      "files that start empty under a directory left out")
        last=$(record_entry triage/ leave-out)
        want="triage/LOG.md${TAB}triage/LOG.md${TAB}start-empty${TAB}triage/${TAB}leave-out${NL}triage/revocations.yaml${TAB}triage/revocations.yaml${TAB}start-empty${TAB}triage/${TAB}leave-out" ;;
      "a fixture's file that a record leaves out")
        last=$(record_entry 'scripts/hello*' leave-out)
        want="scripts/hello_test.sh${TAB}scripts/*_test.sh${TAB}keep${TAB}scripts/hello*${TAB}leave-out" ;;
      "two files at once")
        last="$(record_entry docs/archive/first-plan.md keep)$NL$(record_entry triage/LOG.md keep)"
        want="docs/archive/first-plan.md${TAB}docs/archive/${TAB}leave-out${TAB}docs/archive/first-plan.md${TAB}keep${NL}triage/LOG.md${TAB}triage/LOG.md${TAB}start-empty${TAB}triage/LOG.md${TAB}keep" ;;
      "one file named twice with the same treatment")
        last=$(record_entry 'docs/archive/*.md' leave-out)
        want="" ;;
    esac
    rm -rf "$SB/seed" "$SB/tmp" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    mkdir "$SB/tmp"
    # the list written that way: the lines of the one fresh wrote up to the
    # key leave, the entries put first, its own entries, the entries put
    # last. Then it is taken into the root's one commit
    {
      {
        sed -n '1,/^leave:$/p' "$SB/list-as-written"
        [ -z "$first" ] || printf '%s\n' "$first"
        sed '1,/^leave:$/d' "$SB/list-as-written"
        [ -z "$last" ] || printf '%s\n' "$last"
      } > "$SB/root/records-and-fixtures.yaml" \
        && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
          -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -a --amend -m "the sandbox"
    } > /dev/null 2>&1
    # read back: the real lint passes on this root, and two entries name one
    # file with two treatments exactly where the run means it
    said=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1); lint_rc=$?
    named=$(named_twice)
    before_refusal "$SB/seed"
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    twice=$(treatments docs/archive/first-plan.md)
    if [ "$lint_rc" -ne 0 ] || [ "$named" != "$want" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ] \
      || { [ -z "$want" ] && [ "$twice" != "leave-out leave-out docs/archive/first-plan.md" ]; }; then
      wrong+=("$given: the root could not be made as the run needs it, the script was not run: the lint exits $lint_rc on it, wanted 0, and says:" "$said" "the files two entries name with two treatments, each with the two entries and their words:" "${named:-no file}" "wanted:" "${want:-no file}" "the list says of docs/archive/first-plan.md: $twice" "commits in the root: $commits, and git status there says: ${state:-nothing}")
      continue
    fi
    spied
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    if [ -n "$want" ]; then
      IFS=$TAB read -r file entry_a word_a entry_b word_b <<< "${want%%"$NL"*}"
      refused "$given" "::error::seed-catalogue: '$file' is named by two entries with two treatments, '$entry_a' with $word_a and '$entry_b' with $word_b: nothing was written (Req 7.40)"
      nothing_done "$given"
      linted "$given"
    else
      # not refused: a whole seed, and the file both entries leave out is not in it
      [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0, for the list says one thing of the file. The last line of standard error:" "$(tail -n 1 "$SB/err")")
      top=$(git -C "$SB/seed" rev-parse --show-toplevel 2>&1)
      if [ ! -f "$SB/seed/catalogue-policy.yaml" ]; then
        wrong+=("$given: there is no seed at $SB/seed")
      elif [ ! -d "$SB/seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$SB/seed" 2> /dev/null && pwd -P)" ]; then
        wrong+=("$given: the seed at $SB/seed is no git repository of its own: $top")
      else
        # --no-optional-locks: the question writes nothing into the repository it asks
        open=$(git --no-optional-locks -C "$SB/seed" status --porcelain --untracked-files=all 2>&1)
        count=$(git -C "$SB/seed" rev-list --all --count 2>&1)
        { [ -z "$open" ] && [ "$count" = 1 ]; } \
          || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
        [ ! -e "$SB/seed/docs/archive/first-plan.md" ] || wrong+=("$given: docs/archive/first-plan.md, which both entries leave out, is in the seed")
      fi
    fi
  done
  rm -rf "$SB/seed"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 22: a command the seed command builds on refuses (Req 7.40). The command
# does its work through two others, one-image-copy.sh and rename-catalogue.sh,
# and each of them refuses what it cannot do safely: exit 2, and one line of
# its own on standard error. Nothing is written then, so the run is a refusal
# of the seed command too. What the other command said is passed on as it
# said it, and the last line on standard error is the seed command's own,
# whole, with the name of the command that refused:
#   ::error::seed-catalogue: rename-catalogue.sh refused: nothing was written (Req 7.40)
#   ::error::seed-catalogue: one-image-copy.sh refused: nothing was written (Req 7.40)
# So every refusal of a run ends in a line of one shape, and it says in the
# command's own words that nothing was written. The case makes three refused
# runs on one sandbox. A registry namespace on another host than the root's,
# docker.io where the root declares ghcr.io: the rename writes paths and never
# a host, and refuses. A repository word with no slash, the owner alone: the
# rename refuses it as no <owner>/<repository>. And a root that is a directory
# inside a repository and not its top, $SB/around/part, which holds a copy of
# the usual root's list and of its policy file: the lint and the checks of the
# list pass there, and the copy refuses a root that is no git repository of
# its own. Before each run the case reads back what the other command does
# for itself: the real one, called as the seed command calls it, ends with 2,
# says nothing on standard output, and says one line on standard error that
# names what it refuses. The rename is called on a trial copy of the root.
# After the run, standard error holds that very line and then the seed
# command's line, and nothing else. Each run has the frame of before_refusal
# and refused: exit 2, standard output empty, nothing at the place, TMPDIR
# empty, the root as it was. On the third run the repository around the root
# is held as the root is: the same commit, an empty git status, the same
# files. A fourth run is no refusal. The rename ends with 1 where a name is
# left behind, a place that still names a former name in a spelling the
# rename does not write. For that run the root holds one more tracked file,
# docs/package.md, with the former namespace in a package URL whose slashes
# are written %2f, in lower case. The rename writes what it can, names the
# line on standard error and ends with 1, which the case reads back on a trial
# copy too. That is a failed write: the run ends with 1, standard error holds
# the rename's line about the file and ends with the rename's own last line,
# no line there is the seed command's, standard output is the rename's own
# lines of that run with no closing line, and nothing_left holds. A command
# that passes the other one's exit on and adds nothing leaves the caller with
# a last line in another command's words, and one that says its line after
# every failure calls a failed write a refusal.
name="22: a command it builds on refuses: where rename-catalogue.sh refuses a registry namespace on another host or a repository word with no slash, and where one-image-copy.sh refuses a root that is a directory inside a repository, the command exits 2, standard output is empty, standard error holds that command's own line and then, as its last line, the seed command's line that names the command, nothing stands at the place, TMPDIR is empty and the root is as it was; where the rename ends with 1 for a name left behind, the command ends with 1, with the rename's lines and no line of its own, and nothing is written either"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
# the new namespace on another host, and the owner alone as the repository word
other_host="docker.io/${NEW_NAMESPACE#*/}"
owner_alone=${NEW_REPOSITORY%%/*}
[ "${FORMER_NAMESPACE%%/*}" != docker.io ] || unfit+="the root's namespace stands on docker.io itself, so $other_host is on no other host$NL"
# the third run's root: a directory inside a repository of one commit, with
# the usual root's list and policy file. And the directory the caller stands in
rm -rf "$SB/around" "$SB/stand"
{
  mkdir -p "$SB/around/part" "$SB/stand" \
    && cp "$SB/root/catalogue-policy.yaml" "$SB/root/records-and-fixtures.yaml" "$SB/around/part/" \
    && git -C "$SB/around" init -q \
    && git -C "$SB/around" add -A \
    && git -C "$SB/around" -c user.name=sandbox -c user.email=sandbox@example.invalid \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "a repository around the root"
} > /dev/null 2>&1 || unfit+="the repository around the third run's root cannot be written$NL"
around_commit=$(git -C "$SB/around" rev-parse HEAD 2>&1)
said=$(git -C "$SB/around/part" rev-parse --show-toplevel 2>&1)
[ "$(cd "$said" 2> /dev/null && pwd -P)" = "$(cd "$SB/around" 2> /dev/null && pwd -P)" ] \
  || unfit+="$SB/around/part does not lie inside the repository at $SB/around: git names $said as its top$NL"
said=$("$HERE/lint-seed-treatments.sh" "$SB/around/part" 2>&1) \
  || unfit+="lint-seed-treatments.sh does not pass on $SB/around/part:$NL$said$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "a registry namespace on another host" "a repository word with no slash" "a root that is a directory inside a repository" "a name the rename leaves behind"; do
    # the run's words behind the new directory, the command that ends the run,
    # the exit status it ends with, and a text its own words hold
    repository=$NEW_REPOSITORY
    namespace=$NEW_NAMESPACE
    root="$SB/root"
    ends=rename-catalogue.sh
    ends_with=2
    case "$given" in
      "a registry namespace on another host")
        namespace=$other_host
        telling="the new registry namespace '$other_host' stands on the host docker.io" ;;
      "a repository word with no slash")
        repository=$owner_alone
        telling="the new repository '$owner_alone'" ;;
      "a root that is a directory inside a repository")
        root="$SB/around/part"
        ends=one-image-copy.sh
        telling="the root '$SB/around/part'" ;;
      "a name the rename leaves behind")
        ends_with=1
        telling="::error file=docs/package.md,line=5::rename-catalogue: "
        # one more tracked file in the root, taken into its one commit: the
        # former namespace with its slashes written %2f, on the fifth line
        {
          printf '%s\n' "# The first image as a package URL" "" "A scanner names the image so, each slash of its address escaped in lower case:" "" \
            "    pkg:oci/alpha?repository_url=${FORMER_NAMESPACE//\//%2f}%2falpha" > "$SB/root/docs/package.md" \
            && git -C "$SB/root" add docs/package.md \
            && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
              -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q --amend -m "the sandbox"
        } > /dev/null 2>&1 ;;
    esac
    rm -rf "$SB/seed" "$SB/tmp" "$SB/trial" "$SB/sub-out" "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    mkdir "$SB/tmp"
    # read back: the real command, called for itself as the seed command
    # calls it, ends the way the run means. The rename is called on a trial
    # copy of the root, and only where that copy is a repository
    sub_rc="no exit status, for it was not called"
    sub_said=""
    if [ "$ends" = one-image-copy.sh ]; then
      sub_said=$("$HERE/one-image-copy.sh" off "$SB/trial" "$root" 2>&1 > "$SB/sub-out"); sub_rc=$?
    elif "$HERE/one-image-copy.sh" off "$SB/trial" "$root" > /dev/null 2>&1 && [ -d "$SB/trial/.git" ]; then
      sub_said=$("$HERE/rename-catalogue.sh" "$repository" "$namespace" "$SB/trial" 2>&1 > "$SB/sub-out"); sub_rc=$?
    fi
    sub_out=$(cat "$SB/sub-out" 2> /dev/null)
    rm -rf "$SB/trial" "$SB/sub-out"
    fit=1
    if [ "$ends_with" -eq 2 ]; then
      { [ "$sub_rc" = 2 ] && [ -z "$sub_out" ] && [ "$(grep -c . <<< "$sub_said")" = 1 ] \
        && [[ "$sub_said" == "::error::${ends%.sh}: "*"$telling"* ]]; } || fit=0
    else
      { [ "$sub_rc" = 1 ] && [ "$(grep -c '^::error file=' <<< "$sub_said")" = 1 ] \
        && [ "$(grep -c -F -e "$telling" <<< "$sub_said")" = 1 ] \
        && [[ "$(tail -n 1 <<< "$sub_said")" == "::error::rename-catalogue: 1 line(s) still "* ]]; } || fit=0
    fi
    before_refusal "$SB/seed"
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    around=$(git --no-optional-locks -C "$SB/around" status --porcelain --untracked-files=all 2>&1)
    sums "$SB/around" > "$SB/noted-around"
    if [ "$fit" -ne 1 ] || [ -n "$state" ] || [ "$commits" != 1 ] || [ -n "$around" ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the sandbox could not be made as the run needs it, the script was not run: $ends, called for itself as the command calls it, ends with $sub_rc, wanted $ends_with, prints $(grep -c . <<< "$sub_out") line(s) on standard output, where a refusal prints none, and says on standard error, where the text \"$telling\" is to stand:" "${sub_said:-nothing}" "commits in the root: $commits, git status there says: ${state:-nothing}, and in the repository around the third run's root: ${around:-nothing}")
      continue
    fi
    with_words "$SB/seed" "$repository" "$namespace" "$root"
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    if [ "$ends_with" -eq 2 ]; then
      line="::error::seed-catalogue: $ends refused: nothing was written (Req 7.40)"
      refused "$given" "$line"
      # standard error but for that line: what the other command said, as it says it for itself
      said=$(grep -v -x -F -e "$line" "$SB/err")
      [ "$said" = "$sub_said" ] \
        || wrong+=("$given: beside the refusal's line, standard error does not hold the line of $ends as it says it for itself, and nothing else (wanted, then printed):" "$sub_said" "$said")
    else
      [ "$rc" -eq 1 ] || wrong+=("$given: exit=$rc, wanted 1, the rename's own exit status: a failed write and no refusal")
      said=$(grep -e '^::error::seed-catalogue' -e '^seed-catalogue: ' "$SB/err")
      [ -z "$said" ] || wrong+=("$given: standard error holds a line of the seed command's own, and a failed write has none:" "$said")
      said=$(grep '^::error file=' "$SB/err")
      [ "$said" = "$(grep '^::error file=' <<< "$sub_said")" ] \
        || wrong+=("$given: standard error does not hold the rename's line about the file as the rename says it for itself (wanted, then printed):" "$(grep '^::error file=' <<< "$sub_said")" "$said")
      said=$(tail -n 1 "$SB/err")
      [[ "$said" == "::error::rename-catalogue: 1 line(s) still "* ]] \
        || wrong+=("$given: the last line of standard error is not the rename's own last line, which starts with '::error::rename-catalogue: 1 line(s) still':" "$said")
      said=$(grep '^seed-catalogue: wrote ' "$SB/out")
      [ -z "$said" ] || wrong+=("$given: standard output holds the closing line, which says that a seed was written:" "$said")
      { [ -s "$SB/rename-said" ] && cmp -s "$SB/out" "$SB/rename-said"; } \
        || wrong+=("$given: standard output is not the rename's own lines of that run (printed, then the rename's):" "$(cat "$SB/out")" "$(cat "$SB/rename-said" 2>&1)")
      nothing_left "$given"
    fi
    if [ "$root" != "$SB/root" ]; then
      # the repository around this run's root is held as the root is
      said=$(git -C "$SB/around" rev-parse HEAD 2>&1)
      [ "$said" = "$around_commit" ] || wrong+=("$given: the commit of the repository around the root is $said afterwards, it was $around_commit")
      said=$(git --no-optional-locks -C "$SB/around" status --porcelain --untracked-files=all 2>&1)
      [ -z "$said" ] || wrong+=("$given: git status in the repository around the root is not empty afterwards:" "$said")
      said=$(sums "$SB/around" | diff "$SB/noted-around" - 2>&1) \
        || wrong+=("$given: the files of the repository around the root are not as they were, by checksum and path, $(grep -c '^[<>]' <<< "$said") line(s) differ, the first of them (< before, > after):" "$(grep '^[<>]' <<< "$said" | head -n 6)")
    fi
  done
  rm -rf "$SB/seed" "$SB/around" "$SB/stand" "$SB/noted-around"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 23: a root that differs from its own commit is refused (Req 7.40). A seed
# says three times which commit of the source it was made of: in its log's
# one entry, in its commit message, and in every link it writes anew to what
# it left out. That is true only where the root's files are that commit's.
# The copy takes every file of the root that git does not ignore, as it
# stands on disk. So a tracked file with a change that is not committed would
# reach the seed with bytes the named commit does not hold, and a file git
# does not track would reach it though the commit does not hold it at all.
# The command does not guess and does not tidy up: after the lint and the
# checks of the list, before the copy, it asks git for the root's status, and
# where git names anything it writes nothing and says so in one line, the
# last on standard error, whole:
#   ::error::seed-catalogue: '<root>' differs from its own commit in '<path>', which git status names first: a seed is made of a commit, so commit it, restore it or take it away first; nothing was written (Req 7.40)
# <root> reads as the caller wrote it. <path> is the path of the first line
# that git -C <root> status --porcelain prints, as git writes it. Files git
# does not track are named there, behind the tracked ones, a directory of
# them by its name with a closing slash. Files git ignores are not named.
# The case makes five refused runs, each on a root built from nothing and
# then changed. A tracked file edited and not staged: docs/guide.md has one
# more line. A tracked file edited and staged: scripts/hello.sh has one more
# line and is given to git add. A tracked file deleted from disk: README.md.
# Two files changed: docs/guide.md is edited first and staged, README.md is
# edited after it and not staged, and the line names README.md, which git
# names first, a capital letter coming before a small one. And only files
# git does not track: a file python3 left in scripts/__pycache__, and notes
# of the caller's, todo.md, at the top. The line names scripts/__pycache__/,
# the directory as git writes it, which comes before todo.md. Before each run
# the case reads back that the root's commit holds the tree sound judged,
# that the lint passes on the root, that git status says exactly the lines
# the run means, and that the path of its first line is the one the line is
# to name. Each refused run has the frame of before_refusal and refused, did
# no work by nothing_done, and called the lint first, as linted says. The
# root as it was is the root right before the run: the same commit, the same
# lines of git status, the same bytes. So a change stands, staged where it
# was staged, and a file git does not track is still there. A command that
# restores a file, stages it or cleans the root has written into the root.
# A sixth run is not refused. The root's one commit holds a .gitignore more,
# which names scratch.txt and cache/, and both lie in the root, the directory
# with one file in it. git status says nothing of them, and the copy does not
# take what git ignores: exit 0, a whole seed, neither of the two in it,
# TMPDIR empty, and the root as it was, both still there. A command that does
# not look writes a seed from the changed tree and names a commit that does
# not hold those bytes.
name="23: a root that differs from its own commit: where a tracked file of the root is edited and not staged, edited and staged, or deleted from disk, where two are changed, and where the root holds files git neither tracks nor ignores, the command exits 2 after the lint and before anything is done, standard output is empty, the last line of standard error names the root and the path of the first line git status prints, nothing stands at the place, TMPDIR is empty and the root is as it stood right before the run, untouched; a root whose only other files are ones its .gitignore names is not refused, and none of them is in the seed"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
# the tree of the root sound judged: every run's root is to be that one
judged=$(git -C "$SB/root" rev-parse 'HEAD^{tree}' 2>&1)
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "a tracked file edited and not staged" "a tracked file edited and staged" "a tracked file deleted from disk" "two files changed" "only files git does not track" "only files git ignores"; do
    # the root built from nothing, then its change. want is what git status
    # is to say of it then, every line, ignored files too. path is the one
    # the refusal's line names: none on the last run, which is not refused.
    # more is what the root's commit holds beyond the tree sound judged
    rm -rf "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    made=1
    fresh || made=0
    path=""
    more=""
    case "$given" in
      "a tracked file edited and not staged")
        echo "One more line, which is not committed." >> "$SB/root/docs/guide.md"
        want=" M docs/guide.md"
        path=docs/guide.md ;;
      "a tracked file edited and staged")
        echo "# one more line, staged and not committed" >> "$SB/root/scripts/hello.sh"
        git -C "$SB/root" add scripts/hello.sh > /dev/null 2>&1
        want="M  scripts/hello.sh"
        path=scripts/hello.sh ;;
      "a tracked file deleted from disk")
        rm -f "$SB/root/README.md"
        want=" D README.md"
        path=README.md ;;
      "two files changed")
        # the name git puts second is changed first, and staged
        echo "One more line, staged and not committed." >> "$SB/root/docs/guide.md"
        git -C "$SB/root" add docs/guide.md > /dev/null 2>&1
        echo "One more line, which is not committed." >> "$SB/root/README.md"
        want=" M README.md${NL}M  docs/guide.md"
        path=README.md ;;
      "only files git does not track")
        mkdir "$SB/root/scripts/__pycache__" 2> /dev/null \
          && echo "what a run of python3 left" > "$SB/root/scripts/__pycache__/days.cpython-312.pyc"
        echo "Notes of the caller's own, which git does not track." > "$SB/root/todo.md"
        want="?? scripts/__pycache__/days.cpython-312.pyc${NL}?? todo.md"
        path=scripts/__pycache__/ ;;
      "only files git ignores")
        # a .gitignore taken into the root's one commit, then what it names
        {
          printf '%s\n' scratch.txt cache/ > "$SB/root/.gitignore" \
            && git -C "$SB/root" add .gitignore \
            && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
              -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q --amend -m "the sandbox" \
            && echo "A scratch file of the caller's, which git ignores." > "$SB/root/scratch.txt" \
            && mkdir "$SB/root/cache" \
            && echo "what a tool keeps between two runs" > "$SB/root/cache/kept.bin"
        } > /dev/null 2>&1
        want="!! cache/kept.bin${NL}!! scratch.txt"
        more="A$TAB.gitignore" ;;
    esac
    # read back: the tree sound judged in the root's one commit, with no more
    # than the run means, exactly this change, and the lint passes on it
    said=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1); lint_rc=$?
    added=$(git -C "$SB/root" diff --name-status "$judged" 'HEAD^{tree}' 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    # --no-optional-locks: the question writes nothing into the repository it asks
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all --ignored 2>&1)
    first=$(git --no-optional-locks -C "$SB/root" status --porcelain 2>&1 | head -n 1)
    before_refusal "$SB/seed"
    if [ "$made" -ne 1 ] || [ "$lint_rc" -ne 0 ] || [ "$added" != "$more" ] || [ "$commits" != 1 ] \
      || [ "$state" != "$want" ] || [ "${first:3}" != "$path" ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the root could not be made as the run needs it, the script was not run: the lint exits $lint_rc on it, wanted 0, and says:" "$said" "its $commits commit(s) differ from the tree sound judged in: ${added:-nothing}, wanted: ${more:-nothing}. git status says there, ignored files too:" "${state:-nothing}" "wanted:" "$want" "and its first line as git status prints it by itself, which is to name '$path':" "${first:-none}")
      continue
    fi
    spied
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    if [ -n "$path" ]; then
      refused "$given" "::error::seed-catalogue: '$SB/root' differs from its own commit in '$path', which git status names first: a seed is made of a commit, so commit it, restore it or take it away first; nothing was written (Req 7.40)"
      nothing_done "$given"
      linted "$given"
    else
      # not refused: a whole seed of the commit, with nothing in it that git ignores in the root
      [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0, for git status names nothing in the root. The last line of standard error:" "$(tail -n 1 "$SB/err")")
      top=$(git -C "$SB/seed" rev-parse --show-toplevel 2>&1)
      if [ ! -f "$SB/seed/catalogue-policy.yaml" ]; then
        wrong+=("$given: there is no seed at $SB/seed")
      elif [ ! -d "$SB/seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$SB/seed" 2> /dev/null && pwd -P)" ]; then
        wrong+=("$given: the seed at $SB/seed is no git repository of its own: $top")
      else
        open=$(git --no-optional-locks -C "$SB/seed" status --porcelain --untracked-files=all 2>&1)
        count=$(git -C "$SB/seed" rev-list --all --count 2>&1)
        { [ -z "$open" ] && [ "$count" = 1 ]; } \
          || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
        said=$(cd "$SB/seed" && find . -name .git -prune -o \( -name scratch.txt -o -name cache \) -print 2>&1)
        [ -z "$said" ] || wrong+=("$given: the seed holds what git ignores in the root:" "$said")
      fi
      said=$(left_in_tmp)
      [ -z "$said" ] || wrong+=("$given: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$said") path(s), the first of them:" "$(head -n 6 <<< "$said")")
      root_kept "$given"
    fi
  done
  rm -rf "$SB/seed"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 24: an entry of the list that names no tracked file (Req 7.38). The list
# says what a seed does with the files an entry names. Where an entry names
# no file git tracks in the root, there is nothing to do for it: nothing is
# deleted, nothing is written, and nothing is made up where nothing was. That
# is no fault of the list. A seed is itself a tree with the list, and in a
# seed the leave-out entries name no file any more, so a catalogue that
# started as a seed must give a seed in its turn. The case makes three runs
# that succeed, each on a root built from nothing, changed, and committed
# that way. Every leave-out entry names nothing: the root's commit holds
# none of docs/archive/, conductor/tracks/, triage/accepted-risk/alpha.yaml
# and notes/old.md, and the four entries stand in the list as before. A
# start-empty entry names nothing: the root's commit holds no
# conductor/index.md, and its entry stands in the list. And a keep entry and
# a fixture entry name nothing: the list has two entries more, docs/minutes/
# to keep and scripts/testdata/ as a fixture, and the root holds neither.
# Before each run the case reads back, with named_files, that exactly these
# entries name no tracked file, that git status in the root is empty, and,
# with sound, that the lint, the copy and the rename pass on the root. Each
# of the three runs ends with exit 0 and nothing on standard error. The seed
# is whole by the marks of case 11: a repository of its own, one commit,
# nothing in git status. The other records are treated as usual, held by one
# spot: the seed's log has exactly one dated entry, the seed's own. TMPDIR is
# empty and the root is as it was. On the first run the closing line says
# that the list's four entries left out 0 file(s). On the second the seed
# holds no conductor/index.md: the command has an empty form of that file,
# and does not write it where the root has no such file. On the third the
# seed holds neither docs/minutes nor scripts/testdata. A fourth run is to
# fail. Its list has one entry more, which leaves out catalogue-policy.yaml,
# a file the command has written to by the time it deletes. git does not
# delete a file with a change of its own, so the seed cannot be made as the
# list says: the run does not end with 0, standard output holds no closing
# line, nothing stands at the place, TMPDIR is empty and the root is as it
# was. That run is there for the first one: a command that lets every
# failure of git rm pass would write a seed where no file was named, and
# would write one here too, with every left-out file still in it.
name="24: an entry that names no tracked file: on a root whose leave-out entries name no tracked file, on one that has no file for a start-empty entry, and on one whose list holds a keep entry and a fixture entry that name nothing, the command exits 0 with nothing on standard error and writes a whole seed, one commit and an empty git status, with the log's one entry, in which nothing is made up: the closing line says 0 file(s) left out, the start-empty file that was not there is not there, and neither are the two directories; TMPDIR is empty and the root is as it was; and where a leave-out entry names the policy file, which git will not delete, the run does not end with 0 and nothing is written"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
said=$(named_files | grep -v '^[1-9][0-9]* ')
[ -z "$said" ] || unfit+="on the root as it was written these entries name no tracked file, or the list cannot be read:$NL$said$NL"
read -r R K E L <<< "$(tally)"
[ "$L" = 4 ] || unfit+="the root's list has '$L' leave-out entries, wanted 4: $(tally)$NL"
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"} ${unsound:+"$unsound"}
else
  wrong=()
  missing=0
  for given in "every leave-out entry names no tracked file" "a start-empty entry names no tracked file" "a keep entry and a fixture entry name no tracked file" "a leave-out entry names the policy file"; do
    # the root built from nothing, then changed, and the change taken into
    # its one commit. want is what named_files is to say of the entries
    # that name no tracked file, every line. succeeds is 0 on the last run
    rm -rf "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    made=1
    fresh || made=0
    succeeds=1
    {
      case "$given" in
        "every leave-out entry names no tracked file")
          git -C "$SB/root" rm -r -q docs/archive conductor/tracks triage/accepted-risk/alpha.yaml notes/old.md ;;
        "a start-empty entry names no tracked file")
          git -C "$SB/root" rm -q conductor/index.md ;;
        "a keep entry and a fixture entry name no tracked file")
          {
            record_entry docs/minutes/ keep
            printf '  - path: scripts/testdata/\n    kind: fixture\n    reason: written for one run of the suite\n'
          } >> "$SB/root/records-and-fixtures.yaml" ;;
        "a leave-out entry names the policy file")
          record_entry catalogue-policy.yaml leave-out >> "$SB/root/records-and-fixtures.yaml" ;;
      esac \
        && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
          -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -a --amend -m "the sandbox"
    } > /dev/null 2>&1 || made=0
    case "$given" in
      "every leave-out entry names no tracked file")
        want="0 leave-out docs/archive/${NL}0 leave-out conductor/tracks/${NL}0 leave-out triage/accepted-risk/*.yaml${NL}0 leave-out notes/old.md" ;;
      "a start-empty entry names no tracked file")
        want="0 start-empty conductor/index.md" ;;
      "a keep entry and a fixture entry name no tracked file")
        want="0 keep docs/minutes/${NL}0 fixture scripts/testdata/" ;;
      "a leave-out entry names the policy file")
        want=""
        succeeds=0 ;;
    esac
    # read back: exactly these entries name no tracked file, and the commands
    # the seed command builds on pass on this root. On the last run the lint
    # alone is asked, and that the new entry names the policy file
    named=$(named_files)
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    if [ "$succeeds" -eq 1 ]; then
      sound
    else
      unsound=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1) && unsound=""
      grep -qxF -e "1 leave-out catalogue-policy.yaml" <<< "$named" || unsound+="${unsound:+$NL}no entry of the list leaves out the policy file"
    fi
    before_refusal "$SB/seed"
    if [ "$made" -ne 1 ] || [ -n "$unsound" ] || [ "$(grep -v '^[1-9][0-9]* ' <<< "$named")" != "$want" ] \
      || [ -n "$state" ] || [ "$commits" != 1 ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the root could not be made as the run needs it, the script was not run: $commits commit(s), git status says: ${state:-nothing}. What each entry names there, the number of tracked files first:" "$named" "wanted, of the entries that name none:" "${want:-no such entry}" ${unsound:+"$unsound"})
      continue
    fi
    spied
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    if [ "$succeeds" -eq 0 ]; then
      # git will not delete the file: no seed is said to be written, and none is
      [ "$rc" -ne 0 ] || wrong+=("$given: exit=0, though git does not delete a file with a change of its own, so no seed can be made as the list says")
      said=$(grep '^seed-catalogue: wrote ' "$SB/out")
      [ -z "$said" ] || wrong+=("$given: standard output holds the closing line, which says that a seed was written:" "$said")
      nothing_left "$given"
      continue
    fi
    [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0, for an entry that names no tracked file is no fault. The last lines of standard error:" "$(tail -n 3 "$SB/err")")
    [ ! -s "$SB/err" ] || [ "$rc" -ne 0 ] || wrong+=("$given: standard error is not empty, $(wc -l < "$SB/err") line(s), the first of them:" "$(head -n 2 "$SB/err")")
    top=$(git -C "$SB/seed" rev-parse --show-toplevel 2>&1)
    if [ ! -f "$SB/seed/catalogue-policy.yaml" ]; then
      wrong+=("$given: there is no seed at $SB/seed")
    elif [ ! -d "$SB/seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$SB/seed" 2> /dev/null && pwd -P)" ]; then
      wrong+=("$given: the seed at $SB/seed is no git repository of its own: $top")
    else
      # --no-optional-locks: the question writes nothing into the repository it asks
      open=$(git --no-optional-locks -C "$SB/seed" status --porcelain --untracked-files=all 2>&1)
      count=$(git -C "$SB/seed" rev-list --all --count 2>&1)
      { [ -z "$open" ] && [ "$count" = 1 ]; } \
        || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
      # the other records as usual, by one spot: the log's one entry is the seed's own
      said=$(grep -- "$DATED" "$SB/seed/triage/LOG.md" 2>&1)
      [ "$said" = "## $TODAY: this catalogue starts as a seed of $FORMER_REPOSITORY" ] \
        || wrong+=("$given: the seed's log does not hold exactly one dated entry, the seed's own. Its dated headings:" "${said:-none}")
      case "$given" in
        "every leave-out entry names no tracked file")
          said=$(tail -n 1 "$SB/out")
          [[ "$said" == "seed-catalogue: wrote "*", $L left out (0 file(s));"* ]] \
            || wrong+=("$given: the closing line does not say '$L left out (0 file(s))', the list's leave-out entries and the files they name:" "$said") ;;
        "a start-empty entry names no tracked file")
          [ ! -e "$SB/seed/conductor/index.md" ] && [ ! -L "$SB/seed/conductor/index.md" ] \
            || wrong+=("$given: the seed holds conductor/index.md, which the root does not hold: $(wc -c < "$SB/seed/conductor/index.md" 2>&1) byte(s), the first line: $(head -n 1 "$SB/seed/conductor/index.md" 2>&1)") ;;
        "a keep entry and a fixture entry name no tracked file")
          said=$(cd "$SB/seed" && find docs/minutes scripts/testdata 2> /dev/null)
          [ -z "$said" ] || wrong+=("$given: the seed holds what the root does not hold:" "$said") ;;
      esac
    fi
    said=$(left_in_tmp)
    [ -z "$said" ] || wrong+=("$given: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$said") path(s), the first of them:" "$(head -n 6 <<< "$said")")
    root_kept "$given"
  done
  rm -rf "$SB/seed"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

# 25: a seed of a seed (Req 7.38, 7.39). A catalogue that started as a seed is
# a source in its turn: the command is to run on it as on any root, and task
# 35.5 will do so on every pull request of such a catalogue. The case makes
# two runs. The first writes a seed of the usual root under globex/images and
# ghcr.io/globex/hardened. Then the usual root is moved aside, to $SB/aside,
# and the first seed is moved to its place, $SB/root: the helpers of the
# frame read the root there, and a git repository does not mind where it
# lies. The second run is given that root as its fourth word, and two more
# made-up names, hooli/wares and ghcr.io/hooli/sealed, on the same host
# again. Before each run the case reads back that the root declares the
# names it is to have, that it has one commit and nothing in git status,
# and, with sound, that the lint, the copy and the rename pass on it under
# the run's new names. Before the second run it also reads back that there
# is something a second run could double or leave behind: the first seed
# shows one example in each of four files, names its own two names in the
# examples of the policy file and of the revocation record, and names the
# usual root and its commit in its log. Both runs are held to the frame of a
# run that writes a seed: exit 0, nothing on standard error, a seed that
# declares the run's new names and is a repository of its own with one
# commit and nothing in git status, TMPDIR empty, and the root as it was,
# which on the second run is the first seed. Both say where the seed comes
# from: the log has one dated entry, which names the root's repository, and
# the closing line names that repository, the first 8 hex of the root's
# commit and the run's new names. The second run is held further. A list
# the command empties shows its example once: the first seed's example
# gives way with the list and does not stay beside the new one. So in each
# of the four files one line opens an example. The policy file is the one a
# first seed holds under the second names. The wanted file is built as case
# 6 builds it, with nothing of the seed command in it: a trial copy of the
# usual root, renamed to the second names, with the contract's block under
# the key removed and the mode required. The file holds "removed: []" once
# and no line under the first seed's namespace. The two track registries
# are the first seed's byte for byte: the list names them, so the rename
# does not open them, and their examples name no catalogue. The revocation
# record is the first seed's with the second names in the place of the
# first's. And the log is the first seed's opening text, byte for byte, and
# then the one entry as the first seed holds it, with globex/images and the
# first seed's commit, all 40 hex digits, in the place of the usual root's.
name="25: a seed of a seed: given a first seed as its root and two more new names, the command exits 0 with nothing on standard error and writes a whole seed under those names, one commit and an empty git status, with TMPDIR empty and the first seed as it was; each of the four files that show an example shows one; the policy file is the one a first seed holds under the second names, with 'removed: []' once and no line under the first seed's namespace; the two track registries are the first seed's byte for byte; the revocation record is the first seed's under the second names; the log is the first seed's opening text and one entry; and that entry and the closing line name the first seed and its commit as the source"
second=hooli/wares # the two names of the seed of the seed, made up. The rename refuses another host, so ghcr.io again
second_ns=ghcr.io/hooli/sealed
policy_file=catalogue-policy.yaml
record=triage/revocations.yaml
tracks=conductor/tracks.md
index=conductor/index.md
log=triage/LOG.md
opens='(An example|Two examples) of an? (entry|row), made up' # how the line reads that opens an example, in each of the four files
rm -rf "$SB/aside"
sandbox_ok=1
fresh || sandbox_ok=0
state=$(git -C "$SB/root" status --porcelain 2>&1)
have=$(declared "$SB/root")
unfit=""
beside || unfit+="the directory that stands in for the command's own cannot be written$NL"
said=$(git -C "$SB/root" grep -l -F -e "$second" -e "$second_ns" 2>&1)
[ -z "$said" ] || unfit+="the usual root names $second or $second_ns before any run, so the second names are not new to it:$NL$said$NL"
# the wanted policy file of the seed of the seed, written to $SB/want-policy:
# sound gives the policy file of a trial copy of the usual root under the
# second names, and want_policy writes the contract's two places into it
NEW_REPOSITORY=$second sound "$second_ns"
if [ -n "$unsound" ]; then
  unfit+="$unsound$NL"
elif [ "$trial_declares" != "$(names "$second" "$second_ns" alpha)" ]; then
  unfit+="a trial copy of the usual root, renamed, does not declare $second and $second_ns:$NL$trial_declares$NL"
elif ! NEW_NAMESPACE=$second_ns want_policy; then
  unfit+="the wanted policy file cannot be written$NL"
else
  held=$(listed "$SB/want-policy" removed repository)
  shown=$(grep -c -F -e "$second_ns/example-app" "$SB/want-policy" 2>&1)
  if [ "$held" != "entries: 0" ] || [ "$shown" != 1 ] || [ "$(mode "$SB/want-policy")" != required ]; then
    unfit+="the wanted policy file does not hold an empty removed list, one line with $second_ns/example-app and the mode required: $held, $shown line(s), the mode $(mode "$SB/want-policy")$NL"
  fi
fi
unfit=${unfit%"$NL"}
if [ "$sandbox_ok" -ne 1 ] || [ -n "$state" ] || [ -n "$unfit" ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" \
    "the root declares:" "$have" ${unfit:+"$unfit"}
else
  wrong=()
  missing=0
  commit=""
  for given in "the first seed" "the seed of the seed"; do
    # from and from_ns are the two names the root of this run is to declare,
    # active is its active set, and new and new_ns are the names the run is
    # given. earlier is the commit of the root of the run before
    earlier=$commit
    moved=1
    case "$given" in
      "the first seed")
        from=$FORMER_REPOSITORY; from_ns=$FORMER_NAMESPACE; active="alpha beta gamma"
        new=$NEW_REPOSITORY; new_ns=$NEW_NAMESPACE ;;
      "the seed of the seed")
        # the usual root goes aside, and the first seed takes its place
        { mv "$SB/root" "$SB/aside" && mv "$SB/seed" "$SB/root"; } > /dev/null 2>&1 || moved=0
        from=$NEW_REPOSITORY; from_ns=$NEW_NAMESPACE; active=alpha
        new=$second; new_ns=$second_ns ;;
    esac
    rm -rf "$SB/verification-ran" "$SB/rename-said" "$SB/copy-called" "$SB/lint-called"
    # read back: the root is as this run needs it, and the commands the seed
    # command builds on pass on it under the run's new names
    NEW_REPOSITORY=$new sound "$new_ns"
    state=$(git --no-optional-locks -C "$SB/root" status --porcelain --untracked-files=all 2>&1)
    commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
    commit=$(git -C "$SB/root" rev-parse HEAD 2>&1)
    have=$(declared "$SB/root")
    lacks=""
    [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || lacks+="the root's commit is no 40 hex digits: $commit$NL"
    if [ "$given" = "the seed of the seed" ]; then
      for file in "$policy_file" "$record" "$tracks" "$index"; do
        shown=$(grep -c -E -e "$opens" "$SB/root/$file" 2>&1)
        [ "$shown" = 1 ] || lacks+="in the first seed's $file $shown line(s) open an example, wanted 1$NL"
      done
      shown=$(grep -c -F -e "$from_ns/example-app" "$SB/root/$policy_file" 2>&1)
      [ "$shown" = 1 ] || lacks+="the first seed's $policy_file names $from_ns/example-app on $shown line(s), wanted 1$NL"
      shown=$(grep -c -F -e "$from_ns/hardened-app" -e "https://github.com/$from/" "$SB/root/$record" 2>&1)
      [ "$shown" = 4 ] || lacks+="the first seed's $record names $from_ns/hardened-app or https://github.com/$from/ on $shown line(s), wanted 4$NL"
      shown=$(grep -c -F -e "\`$FORMER_REPOSITORY\` at commit $earlier" "$SB/root/$log" 2>&1)
      [ "$shown" = 1 ] || lacks+="the first seed's $log names $FORMER_REPOSITORY at commit $earlier on $shown line(s), wanted 1$NL"
    fi
    before_refusal "$SB/seed"
    if [ "$moved" -ne 1 ] || [ -n "$unsound" ] || [ -n "$lacks" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
      || [ "$have" != "$(names "$from" "$from_ns" "$active")" ] \
      || [ "$(cat "$SB/noted-place")" != nothing ] || [ -n "$(left_in_tmp)" ]; then
      wrong+=("$given: the root is not as the run needs it, the script was not run: $commits commit(s), git status says: ${state:-nothing}. The root declares:" "$have" ${lacks:+"${lacks%"$NL"}"} ${unsound:+"$unsound"})
      break
    fi
    NEW_REPOSITORY=$new spied "$new_ns"
    if [ ! -e "$SEED" ] || [ "$rc" -eq 127 ]; then missing=1; break; fi
    # the frame of a run that writes a seed
    [ "$rc" -eq 0 ] || wrong+=("$given: exit=$rc, wanted 0. The last lines of standard error:" "$(tail -n 3 "$SB/err")")
    [ ! -s "$SB/err" ] || [ "$rc" -ne 0 ] || wrong+=("$given: standard error is not empty, $(wc -l < "$SB/err") line(s), the first of them:" "$(head -n 2 "$SB/err")")
    top=$(git -C "$SB/seed" rev-parse --show-toplevel 2>&1)
    whole=0
    if [ ! -f "$SB/seed/$policy_file" ]; then
      wrong+=("$given: there is no seed at $SB/seed")
    elif [ ! -d "$SB/seed/.git" ] || [ "$(cd "$top" 2> /dev/null && pwd -P)" != "$(cd "$SB/seed" 2> /dev/null && pwd -P)" ]; then
      wrong+=("$given: the seed at $SB/seed is no git repository of its own: $top")
    else
      whole=1
      # --no-optional-locks: the question writes nothing into the repository it asks
      open=$(git --no-optional-locks -C "$SB/seed" status --porcelain --untracked-files=all 2>&1)
      count=$(git -C "$SB/seed" rev-list --all --count 2>&1)
      { [ -z "$open" ] && [ "$count" = 1 ]; } \
        || wrong+=("$given: the seed is not whole: $count commit(s), wanted 1, and git status there says:" "$open")
      said=$(declared "$SB/seed")
      [ "$said" = "$(names "$new" "$new_ns" alpha)" ] \
        || wrong+=("$given: the seed does not declare $new and $new_ns with alpha as its one active definition. It declares:" "$said")
      # where the seed comes from: the log's one entry and the closing line
      said=$(grep -- "$DATED" "$SB/seed/$log" 2>&1)
      [ "$said" = "## $TODAY: this catalogue starts as a seed of $from" ] \
        || wrong+=("$given: the seed's log does not hold exactly one dated entry, which names $from. Its dated headings:" "${said:-none}")
      said=$(tail -n 1 "$SB/out")
      [[ "$said" == "seed-catalogue: wrote $SB/seed, a seed of '$from' at commit ${commit:0:8} as '$new' under '$new_ns': "* ]] \
        || wrong+=("$given: the closing line does not name $from at commit ${commit:0:8} as the source, and $new and $new_ns as the new names:" "$said")
    fi
    said=$(left_in_tmp)
    [ -z "$said" ] || wrong+=("$given: the directory the run had as TMPDIR is not empty afterwards, $(grep -c . <<< "$said") path(s), the first of them:" "$(head -n 6 <<< "$said")")
    root_kept "$given"
    if [ "$given" = "the first seed" ]; then
      # a first seed that does not hold is nothing to make a seed of
      if [ "${#wrong[@]}" -gt 0 ]; then wrong+=("the seed of the seed: the run was not made, for the first seed does not hold"); break; fi
      continue
    fi
    [ "$whole" -eq 1 ] || continue
    # the seed of the seed, held further. $SB/root is the first seed
    for file in "$policy_file" "$record" "$tracks" "$index"; do
      shown=$(grep -c -E -e "$opens" "$SB/seed/$file" 2>&1)
      [ "$shown" = 1 ] || wrong+=("$given: in $file $shown line(s) open an example, wanted 1: each emptied list shows its example once. The lines:" "$(grep -n -E -e "$opens" "$SB/seed/$file" 2>&1)")
    done
    differs=$(diff "$SB/want-policy" "$SB/seed/$policy_file" 2>&1) \
      || wrong+=("$given: $policy_file is not the file a first seed holds under $new and $new_ns (< wanted, > in the seed of the seed)" "$differs")
    shown=$(grep -c -x -F -e 'removed: []' "$SB/seed/$policy_file" 2>&1)
    [ "$shown" = 1 ] || wrong+=("$given: $policy_file holds the line 'removed: []' $shown time(s), wanted once")
    said=$(grep -n -F -e "$from_ns" "$SB/seed/$policy_file" 2>&1)
    [ -z "$said" ] || wrong+=("$given: $policy_file still names $from_ns, the first seed's namespace:" "$said")
    for file in "$tracks" "$index"; do
      differs=$(diff "$SB/root/$file" "$SB/seed/$file" 2>&1) \
        || wrong+=("$given: $file is not the first seed's, byte for byte (< in the first seed, > in the seed of the seed)" "$differs")
    done
    # the wanted record: the first seed's, its two names given way to the second
    sed -e "s|$from_ns|$new_ns|g" -e "s|$from|$new|g" "$SB/root/$record" > "$SB/want-record" 2> /dev/null
    differs=$(diff "$SB/want-record" "$SB/seed/$record" 2>&1) \
      || wrong+=("$given: $record is not the first seed's with $new and $new_ns in the place of $from and $from_ns (< wanted, > in the seed of the seed)" "$differs")
    differs=$(diff <(opening "$SB/root/$log" 2>&1) <(opening "$SB/seed/$log" 2>&1)) \
      || wrong+=("$given: $log: the lines before the first dated entry are not the first seed's, byte for byte (< in the first seed, > in the seed of the seed)" "$differs")
    # the wanted log: the first seed's, and in its one entry the first seed's
    # name and commit in the place of the usual root's
    awk -v dated="$DATED" -v repo_was="$FORMER_REPOSITORY" -v repo_is="$from" -v commit_was="$earlier" -v commit_is="$commit" '
      $0 ~ dated { entry = 1 }
      entry { gsub(repo_was, repo_is); gsub(commit_was, commit_is) }
      { print }
    ' "$SB/root/$log" > "$SB/want-log" 2> /dev/null
    differs=$(diff "$SB/want-log" "$SB/seed/$log" 2>&1) \
      || wrong+=("$given: $log is not the first seed's opening text and then the one entry, which names $from at commit $commit (< wanted, > in the seed of the seed)" "$differs")
  done
  rm -rf "$SB/seed" "$SB/aside"
  if [ "$missing" -eq 1 ] && not_run "$name"; then :
  elif [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"
  else pass "$name"; fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $CASES case(s) failed"; exit 1; fi
echo "all $CASES case(s) passed"
