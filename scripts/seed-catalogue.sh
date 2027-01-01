#!/usr/bin/env bash
# seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root]
#
# Writes a seed into <new directory>: the tree a new catalogue starts from
# (Req 7.38, 7.39; task 35.3). A seed is root's files without the records of
# past events its list says a seed leaves out, with a log, a ledger, a
# revocation record, two track registries and a removed list that start anew,
# under the new catalogue's two names. A link to what it leaves out leads to
# the source. The seed is a git repository with one commit. root is the
# repository the seed is made from, the source, and it is only read. The two
# words between them are the new names: the repository, such as globex/images,
# and the registry namespace, such as ghcr.io/globex/hardened.
#
# Without a fourth word, or with an empty one, root is the repository this
# script sits in: the directory above the script's own. The script's own
# directory is that of the path it was called by. Called through a link that
# lies elsewhere, the command looks for the commands beside the link and for
# its root above the link, so it is to be called by its own path.
#
# The words are counted first, before anything is read or looked at
# (Req 7.40). Fewer than three, more than four, or a <new directory> that is
# the empty word once a closing slash is taken off are refused: exit 2,
# nothing on standard output, and the last line on standard error is this
# one, folded here:
#   ::error::seed-catalogue: usage: seed-catalogue.sh <new directory>
#   <owner>/<repository> <registry namespace> [root] (Req 7.40)
#
# Three things are read before anything is written. The day is DHC_TODAY, a
# plain YYYY-MM-DD, or without it the UTC day of the wall clock, read through
# the days.py beside this script. The source repository is what root's
# catalogue-policy.yaml declares under
# verification.provenance.expectations.source_repository, without
# https://github.com/ before it. The source commit is root's HEAD, all 40 hex
# digits, as git rev-parse gives it.
#
# A <new directory> that is already there is refused (Req 7.40), when the day
# is read and before anything else is done. The name is taken as the caller
# wrote it, a closing slash taken off. Where a directory, a file or a link
# stands there, a link that leads nowhere too, the run ends with exit 2 and
# nothing on standard output, and the last line on standard error is this
# one, folded here:
#   ::error::seed-catalogue: '<new directory>' is already there, and a seed
#   is written to a new directory only: nothing was written (Req 7.40)
# What stands there stays as it is. The command looks a second time right
# before it moves the seed there, since the place can be taken while the run
# works, and refuses in the same way. Standard output may hold the lines of
# rename-catalogue.sh by then, never the closing line.
#
# A <new directory> inside root is refused too (Req 7.40), when the place was
# found free and before root's policy file is read or git is asked: root is
# only read, and a seed written into it would stand there as a directory git
# does not track. Both paths are judged by where they lead, with realpath -m,
# so a path through .., a relative one and one through a link are seen, and a
# root given through a link is judged rightly. A sibling whose name begins
# with root's, such as <root>-seed, is not inside it. The run ends with exit
# 2 and nothing on standard output, and the last line on standard error is
# this one, folded here:
#   ::error::seed-catalogue: '<new directory>' lies inside '<root>', the
#   repository it would be a seed of: nothing was written (Req 7.40)
# Both names read as the caller wrote them, and root as the command took it
# where none was given.
#
# What a seed does with each record is the list's to say, in the record's
# word under seed. So when those refusals are passed, and before root's policy
# file is read, the command runs the lint-seed-treatments.sh beside it once,
# with root as its one word. Where the lint passes, its line is not shown.
# Where it does not, whatever its exit code, everything it said goes to
# standard error, what it printed on its standard output too, and the run is
# refused (Req 7.40): exit 2, nothing on standard output, and the last line on
# standard error is this one, folded here:
#   ::error::seed-catalogue: scripts/lint-seed-treatments.sh does not pass on
#   '<root>', so what a seed does with each record is not declared: nothing
#   was written (Req 7.40)
# A root that holds no records-and-fixtures.yaml is refused this way, one that
# is not there too.
#
# A record that is to start empty needs an empty form, and the command has
# one for five paths, named below. It guesses none. So after the lint and
# before the copy it holds every entry of root's list with seed: start-empty
# against the five, by the path as the list writes it. For the first in the
# list's order that is none of them the run is refused (Req 7.40): exit 2,
# nothing on standard output, and the last line on standard error is this
# one, folded here:
#   ::error::seed-catalogue: '<path>' is to start empty in a seed, and this
#   command knows no empty form of it: nothing was written (Req 7.40)
# The five paths are written in one place, the python3 block that holds the
# forms. It is asked twice: for this check, and after the copy for the work.
#
# Two entries of the list can name one file, and where their treatments
# differ the list does not say what a seed does with that file. So in the
# same check the files git tracks in root are held, in git's order, against
# the entries, by the path rule given below, which the deletions use too. An
# entry of kind fixture counts as keep. For the first file that two entries
# name with two treatments the run is refused (Req 7.40): exit 2, nothing on
# standard output, and the last line on standard error is this one, folded
# here:
#   ::error::seed-catalogue: '<file>' is named by two entries with two
#   treatments, '<entry a>' with <word a> and '<entry b>' with <word b>:
#   nothing was written (Req 7.40)
# The two entries stand in the list's order, each by its path as the list
# writes it: the first that names the file, and the first later one with
# another word. Two entries that name a file with the same treatment are no
# fault.
#
# A seed names the commit of the source it is made of: in its log, in its
# ledger, in its commit message and in the links it writes anew. The copy,
# though, takes root's files as they stand on disk, every file git does not
# ignore, tracked or not. So root is to stand as its commit. When the list is
# found sound, and before root's policy file is read, the command asks git
# for root's status, in the porcelain form and with --untracked-files=normal
# written out, so the caller's own status.showUntrackedFiles changes nothing.
# Where git names anything, a tracked file edited, staged or deleted, or a
# file git neither tracks nor ignores, the run is refused (Req 7.40): exit 2,
# nothing on standard output, and the last line on standard error is this
# one, folded here:
#   ::error::seed-catalogue: '<root>' differs from its own commit in
#   '<path>', which git status names first: a seed is made of a commit, so
#   commit it, restore it or take it away first; nothing was written
#   (Req 7.40)
# <root> reads as the caller wrote it, and as the command took it where none
# was given. <path> is what the first line git prints holds behind its two
# status letters, as git writes it: a directory of files git does not track
# stands there by its name with a closing slash. A file git ignores is no
# obstacle, and the copy does not take it. The command restores, stages and
# cleans nothing in root. It asks with --no-optional-locks, so git does not
# write root's index anew for the question either.
#
# The seed is built in a directory of the script's own, <work>, which a plain
# mktemp -d makes, under TMPDIR where that is set. Every step below works on
# <work>/seed, and the last step moves that directory to <new directory>. So
# <new directory> is a whole seed, or the run wrote nothing there. <work> is
# removed on every exit, with all it holds. A run that TERM ends removes it
# too, but the step that is running then is not stopped with the script, and
# what that step makes afterwards stays.
#
# It builds on the two commands beside it, each called with an explicit root.
# one-image-copy.sh off writes a copy of root into <work>/seed: one active
# definition, the first of root's active_set, and the others switched off. The
# copy is a git repository of its own, with one commit. Its line on standard
# output is held back, as the closing paragraphs say.
#
# Either of the two can refuse what it is given, with exit 2 and a line of
# its own on standard error: one-image-copy.sh a root that is a directory
# inside a repository and not its top, for one, and rename-catalogue.sh, which
# runs later, a registry namespace on another host than the declared one or a
# repository word with no slash. Where one of the two exits 2, this command
# refuses too (Req 7.40). What the other command said stays as it said it, and
# the run ends with exit 2 and, as the last line on standard error, this one,
# folded here:
#   ::error::seed-catalogue: one-image-copy.sh refused: nothing was written
#   (Req 7.40)
# or the same line with rename-catalogue.sh in the place of one-image-copy.sh.
# Standard output holds nothing then: neither of the two prints there before
# it refuses. Only an exit 2 of these two is read so. Any other exit of them
# is a failed step: the run ends with that exit code and the command's own
# lines, and this command adds no line.
#
# Each record is then treated as the copy's records-and-fixtures.yaml
# declares, read with python3 + PyYAML. Under its key leave stand the entries,
# and an entry's path is read as rename-catalogue.sh reads it: a whole path
# names that file alone, a path with a closing slash names every file under
# that directory at any depth, and in a pattern * stands for any run of
# characters that holds no slash. The paths are held against the names git
# gives in the copy. Every file that an entry with seed: leave-out names is
# deleted with git rm, which takes a directory left with nothing in it too.
# The names of the deleted files are kept for the links, in a file in <work>,
# beside the seed.
#
# A record with seed: start-empty is written anew, by the form the command has
# for it: an entry whose path is the very text triage/LOG.md,
# docs/live-evidence.md, triage/revocations.yaml, conductor/tracks.md or
# conductor/index.md. The file is read and written as UTF-8 text, its line
# ends as they are. Every other file stays as the copy holds it.
#
# An entry that names no file git tracks in the copy is no fault, whatever
# its word: nothing is deleted for it and nothing is written. So a record
# that is to start empty and is not in the copy is not made from its form,
# and where the leave-out entries together name no file, git rm is not
# called, since it fails when it is given no name. A seed is such a tree: its
# list still holds the leave-out entries, and their files are gone.
#
# triage/LOG.md, the log. Its opening text stays byte for byte: every line
# before the first dated entry, a line that starts with '## ' and a day,
# YYYY-MM-DD. A heading of level two without a day belongs to the opening
# text, and a log with no dated entry is all opening text. Behind it stands
# one entry, dated with the day: it names the source repository and the source
# commit, says that the source's records stay in that repository, and lists
# the four things a first release still has to make. The source's own entries
# are not written.
#
# docs/live-evidence.md, the ledger. A row is a line that starts with
# '| N.M |', a criterion's number, and it is read as lint-live-evidence.sh
# reads it: six cells, the criterion, the mechanism, the status, the first
# live exercise, the evidence and who induces it. No mechanism has run in the
# new catalogue, so every row is written as
#   | <criterion> | <mechanism> | unexercised | | <evidence> | <induced by> |
# with the criterion, the mechanism and who induces it as they stood and the
# day taken out. The evidence says what the row waits for:
#   a row that read exercised: 'awaiting: its first exercise in this
#     catalogue; exercised in <source repository> on <the row's day>.';
#   a row that read defect: 'awaiting: its first exercise in this catalogue;
#     in <source repository> the exercise of <the row's day> showed a defect.';
#   a row that read unexercised keeps its reason, and only
#     'carried to the successor:' at its start comes to read 'awaiting:', for
#     the seed is that successor;
#   a row of any other status, a drill: 'awaiting: its first exercise in this
#     catalogue; not exercised in <source repository>.'.
# The paragraph that starts with 'Seeded on ', up to the next line that holds
# nothing but white space, is replaced by one that names the day, the source
# repository and the source commit and says how to read the rows. Every other
# line stays byte for byte. A row with more or fewer than six cells ends the
# run in python3's own error.
#
# triage/revocations.yaml, the revocation record. Every line before the
# top-level key revocations stays byte for byte. The key is found by its place
# in the YAML, as PyYAML's composer gives it, so the word in a comment is not
# taken for it. Behind those lines stands 'revocations: []' and a block of
# comment lines: two examples of an entry, made up and marked so, one for each
# shape, a digest that was replaced and one that was withdrawn. The examples
# are written under the two new names, the registry namespace before the
# image's name and the repository in the advisory's address: the list names
# the file, so the rename does not write there. None of the source's entries
# is written, and nothing stands behind the examples. A record without the
# key ends the run in python3's own error.
#
# conductor/tracks.md, the register of the work tracks. Every track is a
# record of work done in the source, so none stays. Every line before the
# first heading of level two, a line that starts with '## ', stays byte for
# byte. Every such heading stays, and under it only the head of a table where
# a table opens the section: where the first line under the heading that is
# not empty starts with '|', the lines from that one to the rule line, which
# starts with '| --- |'. Below the heading '## Active tracks' stands one
# example of an entry inside a comment, made up and marked so, before the
# table's head where that section has one. One empty line stands before every
# later heading and before what stands under a heading, a section with
# nothing left is its heading alone, and the file ends with one newline. A
# register without a heading of level two is left as it is.
#
# conductor/index.md, the index of the tracks. Under the headings
# '## Active tracks' and '## Recent activity' a table keeps its head, the
# lines that start with '|' down to the rule line, and loses every row behind
# it. Behind the rule line under '## Active tracks' stands one example of a
# row inside a comment, made up and marked so, one empty line between them.
# Where the file holds that example already, since root is a seed, it goes
# with the rows, whole: the very lines this command writes, the comment's
# opening line, the row and its closing line, with the empty line before
# them, are taken out first, wherever they stand. So the example stands once.
# Every other line stays byte for byte, the other sections with their links
# to the documents a seed keeps among them.
#
# The two examples link to a made-up track's folder, which no tree holds.
#
# One record of past events is no file of its own and no entry of the list:
# the removed list, the pairs the source once published and then took out of
# its tree, under the top-level key removed of catalogue-policy.yaml. So the
# command empties it by its own rule, in two steps. Before the rename, in the
# copy's policy file the key's line and its whole value are replaced by the
# one line 'removed: []', so the rename finds no pair in the list. The key and
# the last line of its value are found by their place in the YAML, as
# one-image-copy.sh finds an entry. Comment lines that stand right behind the
# value, with no empty line between, belong to it and give way with it: that
# is where the command puts its example, so where root is a seed its example
# goes with the list. From the first line behind them that is no comment on,
# an empty line too, every line stays. After the rename a block of comment
# lines is put below that line: one example of an entry, made up and marked
# so, under the new registry namespace. So the example stands once, under the
# newest names. The example waits for the rename because the rename writes
# every file the list does not name: a new namespace that lies under the
# former one, ghcr.io/acme/dhc/next made from ghcr.io/acme/dhc, it would
# write over the example a second time. Every other line of the file stays
# byte for byte, and a policy file without the key is left as it is.
#
# The provenance mode is the command's own rule too: a new catalogue has
# released no digest without a provenance statement, so it starts with
# required. In the copy's policy file the value of release.provenance is
# written required. Only the value's own text gives way, found by its place in
# the YAML. Two comment lines are put directly above the key's line, set in as
# it is: they say that this command set the value, and that what the lines
# above say of this repository's mode they say of the source. A value that
# reads required already stays as it is, and no line is added. Then the seed's
# own scripts/render-verification.sh runs once on the seed, as
# one-image-copy.sh runs the copy's own render-tracking.sh, so the
# verification policy and the consumer recipe follow the mode. Its line on
# standard output is held back too, and a failure of it ends the run with its
# exit code.
#
# The deletions and what was written into tracked files by then, the records
# written anew, the policy file and the rendered files, are committed,
# unsigned and under a made-up identity: rename-catalogue.sh refuses a tree
# with a change that is not committed. Given the copy as its root, it then
# writes the two new names into every file it does not leave as written, the
# rendered files among them. It leaves the files the list names, so a record
# with seed: keep and a fixture are byte for byte root's, and the log and the
# ledger still name the source repository. The example of the removed list is
# written after it.
#
# Last come the links, in every Markdown file git tracks in the seed, a name
# that ends with .md, a kept record too. A file the seed keeps may link to
# what the seed leaves out, and in the seed such a link leads nowhere. What it
# meant is still in the source, at the commit the seed was made from. So an
# inline link, '](target)', whose target is a relative path that leads, from
# the file's own directory, to a file the command deleted is written as
#   https://github.com/<source repository>/blob/<source commit>/<path>
# and one that leads to a directory of which the command deleted every file,
# so that git tracks no file under it in the seed, with /tree/ in the place
# of /blob/. <path> is the path from the top of the tree, with no ./ or ../
# in it and no closing slash, and a fragment, '#' and what follows, stays
# behind it. A target with a scheme and one that is a fragment alone are no
# paths. Every other link stays, the link's text stays, and so does every
# other byte. The links wait for the rename because the rename writes the new
# repository into such an address. Inline links of the plain shape are what
# is read: a link with a title, a target in angle brackets, a reference-style
# link and a link in a code block are not told apart from it or not found.
#
# Then the seed's repository is made anew, because a left-out file could
# otherwise be read from the copy's first commit. The copy's .git is deleted,
# with the two commits made so far, and git init makes a repository in its
# place. Every file the seed holds on disk is added, one that a
# .gitignore names too, and committed once, so the commit holds what the
# rename, the example and the links wrote. Its author and its committer are
# seed-catalogue <seed-catalogue@example.invalid>, and its message is the
# one line
#   a seed of <source repository> at commit <source commit>
# Three things of the caller's git configuration are set aside for it: the
# branch is main whatever init.defaultBranch says, the commit is not signed
# though commit.gpgsign is true, and no hook of core.hooksPath runs.
#
# The move comes last, when that commit is made and the second look found the
# place free: nothing is written in <new directory> after it stands. It is
# mv -T, which does not enter a directory that appeared at the place since
# the second look: the move fails where that directory holds something, and
# an empty one gives way to the seed. The command deletes nothing at
# <new directory>, because it cannot tell its own half from what another put
# there. So a move that fails halfway, such as one onto another filesystem
# that is full, leaves what it wrote, and the run ends with mv's exit code
# and no closing line.
#
# Exit 0: the seed is written at <new directory>, a git repository with that
# one commit and nothing uncommitted. Standard output then holds the lines of
# rename-catalogue.sh as it printed them, and one closing line, the last. It
# is one line, folded here:
#   seed-catalogue: wrote <new directory>, a seed of '<source repository>' at
#   commit <first 8 hex> as '<owner>/<repository>' under '<registry
#   namespace>': one active definition, <its name>, <n> other(s) switched off;
#   of <R> record(s) of past events <K> kept as written, <E> started empty,
#   <L> left out (<F> file(s)); <X> link(s) to what was left out now lead to
#   the source; README.md and SECURITY.md are still the source's own (Req 7.38)
# <new directory> reads as the caller wrote it, a closing slash taken off. The
# active definition is the one the seed's policy file names under active_set,
# and n counts the other directories under the seed's image/ that hold an
# image.yaml. R counts the list's entries of kind record, and K, E and L those
# of them with seed: keep, start-empty and leave-out, an entry that names no
# file too. F is the number of files the leave-out entries name, the names
# given to git rm, and 0 where it was not called. X is the number of links
# written anew, to files and to directories. Each number is taken where the
# command read or did the thing, none is counted a second time for the line.
#
# What one-image-copy.sh and the seed's render-verification.sh say on standard
# output is held back. Where one of the two fails, what it had said there is
# printed after all. But for the line of a refusal, the command writes nothing
# of its own to standard error, and what a step writes there is passed on as
# it is written.
#
# Exit 2 with one of the eight lines above is a refusal. Any other exit is the
# exit of the command that failed, and an exit 2 of a step that is neither
# one-image-copy.sh nor rename-catalogue.sh, the seed's render-verification.sh
# for one, stays that step's own, with no line of this command. <work> is
# gone either way and the closing line is not printed. Nothing was written at
# <new directory> then, unless it was the move that failed halfway, or the
# run was killed while mv copied the seed onto another filesystem.
#
# Three mistakes are no refusals of this command: each ends in the words of
# the command that finds it, with that command's exit code and nothing
# written. A DHC_TODAY that is no plain day ends in python3's error, whose
# last line is the words of days.py, with exit 1, when the words are counted
# and before anything else is read. A root that holds the list and is no git
# repository ends in git's own words, with exit 128, where git is asked for
# the files it tracks there, before <work> is made. One that is a directory
# inside a repository and not its top is another matter, and is refused. git
# answers there for the repository around it: where its status names
# anything in that repository, the line on the commit says so, with the path
# as that repository has it. Else one-image-copy.sh refuses the root, and so
# does this command, as said above. And where the directory that would hold
# <new directory> is not there, the move fails in mv's own words, with
# exit 1, after all the work.
#
# Other failures end the same way. A root without a catalogue-policy.yaml, and
# one whose policy file declares no source repository, end in python3's own
# error before <work> is made. A leave-out entry that names
# catalogue-policy.yaml ends in git's, with exit 1: the command has written
# to that file by the time it deletes, and git rm does not delete a file with
# a change of its own. A file that is to be written anew and is no UTF-8 text
# ends in python3's own error.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

# refuse: a refusal. What is wrong goes to standard error as one line, and the
# run ends with 2.
refuse() {
  echo "::error::seed-catalogue: $1 (Req 7.40)" >&2
  exit 2
}

# The words are counted before anything is read or looked at. A new directory
# that is the empty word once a closing slash is off names no place.
if [ "$#" -lt 3 ] || [ "$#" -gt 4 ] || [ -z "${1%/}" ]; then
  refuse "usage: seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> [root]"
fi

# The reading is scripts/days.py, the one place the time rule is implemented.
TODAY=$(python3 - "$HERE" <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
print(days.today(os.environ))
PY
)

# The new directory as the caller wrote it, a closing slash taken off.
NEW="${1%/}"
# free: refuses where something stands at the new directory's place.
# -L: a link that leads nowhere stands there too
free() {
  if [ -e "$NEW" ] || [ -L "$NEW" ]; then
    refuse "'$NEW' is already there, and a seed is written to a new directory only: nothing was written"
  fi
}
# the first look, before anything is done
free

# The root: the fourth word, or without one the repository this script sits in
ROOT="${4:-$(cd "$HERE/.." && pwd)}"
# Both paths are judged by where they lead, and the slash keeps a sibling such
# as root-seed allowed.
real_root=$(realpath -m -- "$ROOT")
if [[ "$(realpath -m -- "$NEW")" == "${real_root%/}"/* ]]; then
  refuse "'$NEW' lies inside '$ROOT', the repository it would be a seed of: nothing was written"
fi

# What a seed does with each record is the list's to say, and the lint beside
# this script holds that every record says it. 2>&1: the lint prints a fault
# of the list on its standard output, and everything it said goes to standard
# error where it does not pass.
if ! said=$("$HERE/lint-seed-treatments.sh" "$ROOT" 2>&1); then
  [ -z "$said" ] || printf '%s\n' "$said" >&2
  refuse "scripts/lint-seed-treatments.sh does not pass on '$ROOT', so what a seed does with each record is not declared: nothing was written"
fi

# records: the python3 block that holds the forms, asked twice, so that the
# paths with a form are written in one place.
#   records check <root> prints what is wrong with root's list for a seed,
#   in the words of a refusal: the first record that is to start empty and
#   has no form here, or else the first tracked file that two entries name
#   with two treatments. It prints nothing where the list is sound.
#   records write <seed> <day> <source repository> <source commit>
#   <owner>/<repository> <registry namespace> <file> writes the records that
#   start empty and the policy file in place in the seed, prints the names of
#   the files to delete, and writes what the closing line says of the records
#   to <file>.
records() {
  python3 - "$@" <<'PY'
import os, re, subprocess, sys
import yaml

# check and the root, or write, the seed and the six words the work needs
mode, top, *words = sys.argv[1:]
with open(os.path.join(top, "records-and-fixtures.yaml"), "rb") as f:
    entries = yaml.safe_load(f)["leave"]

# The forms of the records that start empty: each takes the file's text as
# the copy holds it and gives the text a seed starts with.

def log(text):
    # triage/LOG.md: the opening text, every line before the first dated entry, then the seed's one entry
    dated = re.search(r"^## [0-9]{4}-[0-9]{2}-[0-9]{2}", text, re.MULTILINE)
    return text[:dated.start() if dated else len(text)] + f"""\
## {day}: this catalogue starts as a seed of {source}

*Images: none. Req 7.38 and 7.39.*

**The source.** `scripts/seed-catalogue.sh` wrote this tree on {day} from
`{source}` at commit {commit}. The log, the evidence of the ledger,
the triage decisions and the tracks of that catalogue stay in that repository.

**What a first release still has to make.** Four things stay a person's:

- the control digest of the first release (`verification.control` in
  `catalogue-policy.yaml`, Req 2.24): the one written there is the source's
- the chart pins: they name tags and digests the source published
- who reviews (`CODEOWNERS`)
- the secrets and settings GitHub keeps, which `scripts/preflight.sh` reads
"""

def ledger(text):
    # docs/live-evidence.md: every row unexercised with what it waits for, and the paragraph that says where the ledger was seeded from
    awaits = "awaiting: its first exercise in this catalogue;"
    carried = "carried to the successor:"
    lines, seeded = [], False
    for line in text.split("\n"):
        if seeded and line.strip():
            continue  # the rest of the paragraph that started with 'Seeded on '
        seeded = line.startswith("Seeded on ")
        if seeded:
            line = f"""\
Seeded on {day} by `scripts/seed-catalogue.sh` from `{source}` at commit
{commit}. No mechanism has run in this catalogue yet, so every row reads
`unexercised`; a row that was exercised in the source names the day. A run, an issue, a
pull request or a LOG entry a row still names is the source's."""
        elif re.match(r"\| \d+\.\d+ \|", line):
            # a row and its six cells, as lint-live-evidence.sh reads them
            cells = line.strip().removeprefix("|").removesuffix("|").split("|")
            criterion, mechanism, status, exercised, evidence, induced = (cell.strip() for cell in cells)
            if status == "exercised":
                evidence = f"{awaits} exercised in {source} on {exercised}."
            elif status == "defect":
                evidence = f"{awaits} in {source} the exercise of {exercised} showed a defect."
            elif status != "unexercised":
                evidence = f"{awaits} not exercised in {source}."
            elif evidence.startswith(carried):
                evidence = "awaiting:" + evidence.removeprefix(carried)
            line = f"| {criterion} | {mechanism} | unexercised | | {evidence} | {induced} |"
        lines.append(line)
    return "\n".join(lines)

def revocations(text):
    # triage/revocations.yaml: every line before the top-level key revocations, then an empty list and two examples of an entry
    key = next(key for key, _ in yaml.compose(text, Loader=yaml.SafeLoader).value if key.value == "revocations")
    return text[:key.start_mark.index] + f"""\
revocations: []
# Two examples of an entry, made up, one for each shape. A real entry stands
# under `revocations:` without the comment marks, and `[]` goes.
#
#  - image: {namespace}/hardened-app
#    digest: sha256:1111111111111111111111111111111111111111111111111111111111111111
#    reason: "example: built with a leaked key, the fix published through the release path"
#    replacement: sha256:2222222222222222222222222222222222222222222222222222222222222222
#    advisory: https://github.com/{repository}/security/advisories/GHSA-xxxx-xxxx-xxxx
#    date: 2027-01-15
#
#  - image: {namespace}/hardened-app
#    digest: sha256:3333333333333333333333333333333333333333333333333333333333333333
#    reason: "example: published by mistake, nothing replaces it"
#    replacement: none
#    withdrawal: delete-version
#    advisory: https://github.com/{repository}/security/advisories/GHSA-yyyy-yyyy-yyyy
#    date: 2027-02-03
"""

def removed(text):
    # catalogue-policy.yaml: the top-level key removed and its whole value give way to an empty list
    lines = text.split("\n")

    def last_line(node):
        # As one-image-copy.sh finds the end of an entry. A block collection's
        # end_mark sits at the next token, past the comments and blank lines
        # behind it, so its last line is that of its parts. The key's own line
        # counts too: an alias has the position of its anchor.
        if isinstance(node, yaml.CollectionNode) and not node.flow_style:
            parts = node.value
            if isinstance(node, yaml.MappingNode):
                parts = [n for pair in parts for n in pair]
            return max([node.start_mark.line] + [last_line(n) for n in parts])
        end = node.end_mark
        if end.column > 0:
            return end.line
        # a block scalar ends at the start of a line, past any blank lines
        line = end.line - 1
        while not lines[line].strip():
            line -= 1
        return line

    for key, value in yaml.compose(text, Loader=yaml.SafeLoader).value:
        if key.value == "removed":
            last = max(last_line(key), last_line(value))
            # Comment lines right behind the value, no empty line between,
            # belong to it and give way with it. There the command puts its
            # example, so the example of an earlier seed does not stay.
            while last + 1 < len(lines) and lines[last + 1].lstrip().startswith("#"):
                last += 1
            lines[key.start_mark.line:last + 1] = ["removed: []"]
            break
    return "\n".join(lines)

def provenance(text):
    # catalogue-policy.yaml: release.provenance reads required, and two comment lines above the key say who set it
    for section, body in yaml.compose(text, Loader=yaml.SafeLoader).value:
        if section.value == "release" and isinstance(body, yaml.MappingNode):
            for key, value in body.value:
                if key.value == "provenance" and value.value != "required":
                    # Only the value's own text gives way. The two lines
                    # stand above the key's line, set in as it is.
                    indent = " " * key.start_mark.column
                    line = key.start_mark.index - key.start_mark.column
                    return (text[:line]
                        + f"{indent}# Set to required by scripts/seed-catalogue.sh: what the lines above say of this\n"
                        + f"{indent}# repository's mode, they say of the catalogue this seed was made from.\n"
                        + text[line:value.start_mark.index] + "required" + text[value.end_mark.index:])
    return text

def tracks(text):
    # conductor/tracks.md: the lines before the first heading of level two, then each such heading, the head of a table that opens its section, and one example of an entry
    first = re.search(r"^## ", text, re.MULTILINE)
    if not first:
        return text
    sections, opens, head = [], False, False
    for line in text[first.start():].split("\n"):
        if line.startswith("## "):
            sections.append([line])
            if line == "## Active tracks":
                sections[-1] += ["", """\
<!-- An example of an entry, made up. A real entry stands here without the comment marks.

### [ ] example-track_20270115: an example of a track

**Description:** made up, to show the shape of an entry.
**Priority:** low
**Folder:** [./tracks/example-track_20270115/](./tracks/example-track_20270115/)
-->"""]
            opens, head = True, False
        elif opens and line.strip():
            # the first line under the heading that is not empty: where it
            # starts with | a table opens the section, and its head stays
            opens, head = False, line.startswith("|")
            if head:
                sections[-1].append("")
        if head:
            sections[-1].append(line)
            head = not line.startswith("| --- |")
    # one empty line before every later heading, one newline at the end
    return text[:first.start()] + "\n\n".join("\n".join(section) for section in sections) + "\n"

def index(text):
    # conductor/index.md: the tables under Active tracks and Recent activity keep their head and lose every row, and one example of a row
    shown = """

<!-- An example of a row, made up. A real row stands in the table above without the comment marks.
| example-track_20270115 | pending | low | [spec](./tracks/example-track_20270115/spec.md) | [plan](./tracks/example-track_20270115/plan.md) |
-->"""
    lines, active, emptied, head = [], False, False, False
    # The example an earlier seed shows goes with the rows, whole: the very
    # lines written below, with the empty line before them.
    for line in text.replace(shown, "").split("\n"):
        if line.startswith("## "):
            active = line == "## Active tracks"
            emptied = head = active or line == "## Recent activity"
        if emptied and line.startswith("|"):
            if not head:
                continue  # a row of one of the two tables
            if line.startswith("| --- |"):
                head = False
                if active:
                    line += shown
        lines.append(line)
    return "\n".join(lines)

def rewrite(path, form):
    # A file of the seed, read as UTF-8 text and written as the form gives it.
    # newline="": the line ends stay as they are, read and written.
    with open(os.path.join(seed, path), encoding="utf-8", newline="") as f:
        text = f.read()
    with open(os.path.join(seed, path), "w", encoding="utf-8", newline="") as f:
        f.write(form(text))

def names(path):
    # An entry's path as rename-catalogue.sh reads it, held against the start
    # of a tracked file's name: a star is any run of characters that holds no
    # slash, a path with a closing slash names every file under it, and any
    # other path is the whole name.
    pattern = re.escape(path.encode()).replace(rb"\*", b"[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + rb"\Z")

def tracked():
    # The names of the files git tracks in the tree, in git's order and as
    # bytes: a name does not have to be UTF-8 text. Where git fails, its own
    # words stand and the run ends with its exit code.
    listed = subprocess.run(["git", "-C", top, "ls-files", "-z"], stdout=subprocess.PIPE)
    if listed.returncode:
        sys.exit(listed.returncode)
    return [name for name in listed.stdout.split(b"\0") if name]

FORMS = {
    "triage/LOG.md": log,
    "docs/live-evidence.md": ledger,
    "triage/revocations.yaml": revocations,
    "conductor/tracks.md": tracks,
    "conductor/index.md": index,
}
if mode == "check":
    # The first record that is to start empty under a path with no form, by
    # the path as the list writes it.
    for entry in entries:
        if entry.get("seed") == "start-empty" and entry["path"] not in FORMS:
            print(f"'{entry['path']}' is to start empty in a seed, and this command knows no"
                  " empty form of it: nothing was written")
            sys.exit()
    # The first tracked file that two entries name with two treatments: the
    # first entry that names it, and the first later one with another word. A
    # seed keeps every fixture, so an entry of that kind counts as keep.
    rules = [(names(entry["path"]), entry["path"], entry["seed"] if entry["kind"] == "record" else "keep")
             for entry in entries]
    for name in tracked():
        named = [(path, word) for rule, path, word in rules if rule.match(name)]
        for path, word in named[1:]:
            if word != named[0][1]:
                print(f"'{os.fsdecode(name)}' is named by two entries with two treatments, '{named[0][0]}'"
                      f" with {named[0][1]} and '{path}' with {word}: nothing was written")
                sys.exit()
    sys.exit()

seed = top
day, source, commit, repository, namespace, told = words
# The check came before the copy, so every such record has its form. It is
# written where git tracks the file: no file is made where none was.
held = tracked()
for entry in entries:
    if entry.get("seed") == "start-empty" and os.fsencode(entry["path"]) in held:
        rewrite(entry["path"], FORMS[entry["path"]])
# The removed list lies inside the policy file and is no entry of the list, so
# this is the command's own rule. Its example is written after the rename.
rewrite("catalogue-policy.yaml", removed)
rewrite("catalogue-policy.yaml", provenance)

left_out = [names(entry["path"]) for entry in entries if entry.get("seed") == "leave-out"]
deleted = 0
for name in held:
    if any(entry.match(name) for entry in left_out):
        sys.stdout.buffer.write(name + b"\0")
        deleted += 1

# For the closing line: the list's entries of kind record, counted by their
# word under seed, and the number of names just printed.
records = [entry.get("seed") for entry in entries if entry.get("kind") == "record"]
with open(told, "w", encoding="utf-8") as f:
    f.write(f"of {len(records)} record(s) of past events {records.count('keep')} kept as written,"
            f" {records.count('start-empty')} started empty, {records.count('leave-out')} left out"
            f" ({deleted} file(s))")
PY
}

# A record that is to start empty needs its form, and a file that two entries
# name needs one treatment: nothing is guessed.
unsound=$(records check "$ROOT")
[ -z "$unsound" ] || refuse "$unsound"

# A seed names the commit it is made of, and the copy takes root's files as
# they stand on disk, so root is to stand as its commit. Nothing is put right
# here: the caller is told the first path git names.
# --no-optional-locks: the question writes nothing into root's repository.
# --untracked-files=normal: whatever the caller's status.showUntrackedFiles is
differs=$(git --no-optional-locks -C "$ROOT" status --porcelain --untracked-files=normal)
first=${differs%%$'\n'*}
# the path stands behind the two status letters and one blank
[ -z "$differs" ] || refuse "'$ROOT' differs from its own commit in '${first:3}', which git status names first: a seed is made of a commit, so commit it, restore it or take it away first; nothing was written"

SOURCE=$(python3 - "$ROOT/catalogue-policy.yaml" <<'PY'
import sys, yaml
with open(sys.argv[1], "rb") as f:
    declared = yaml.safe_load(f)["verification"]["provenance"]["expectations"]["source_repository"]
print(declared.removeprefix("https://github.com/"))
PY
)
COMMIT=$(git -C "$ROOT" rev-parse HEAD)

# The script's own directory, which goes on every exit with all it holds. The
# seed is built in it, and the last step moves it to the new directory.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SEED="$WORK/seed"
# The names of the files the seed leaves out, each with a NUL behind it. The
# step that writes the links reads them again.
LEFT_OUT="$WORK/left-out"

# quiet: a command whose lines on standard output are not shown on a run that
# succeeds. They are held back, and printed where the command fails, so
# nothing the command said is lost. The exit status is the command's own.
quiet() {
  local said status=0
  said=$("$@") || status=$?
  [ "$status" -eq 0 ] || [ -z "$said" ] || printf '%s\n' "$said"
  return "$status"
}

# ended: what follows where one of the two commands beside this one fails,
# given its name and its exit status. An exit 2 of it is a refusal: its line
# stands on standard error by then, and this command's own follows. Any other
# exit is a failed step and stays the command's own.
ended() {
  [ "$2" -ne 2 ] || refuse "$1 refused: nothing was written"
  exit "$2"
}

quiet "$HERE/one-image-copy.sh" off "$SEED" "$ROOT" || ended one-image-copy.sh "$?"

records write "$SEED" "$TODAY" "$SOURCE" "$COMMIT" "$2" "$3" "$WORK/records" > "$LEFT_OUT"
# git rm takes each name as it is written, no sign in it read as a pattern.
# It is called where there is a name: given none it fails, and entries that
# name no file are no fault. A failure of it on a name ends the run.
[ ! -s "$LEFT_OUT" ] \
  || git -C "$SEED" --literal-pathspecs rm -q --pathspec-from-file="$LEFT_OUT" --pathspec-file-nul
# The seed's own script renders the verification policy and the consumer
# recipe from the mode just written.
quiet "$SEED/scripts/render-verification.sh" "$SEED"
# -a: the files written in place are tracked files with a change
git -C "$SEED" -c user.name=seed-catalogue -c user.email=seed-catalogue@example.invalid \
  -c commit.gpgsign=false commit -q -a -m "the records of past events as a seed starts with them"

"$HERE/rename-catalogue.sh" "$2" "$3" "$SEED" || ended rename-catalogue.sh "$?"

# What is written after the rename, because the rename would write over it:
# the example of the removed list, where a new namespace that lies under the
# former one would be written a second time, and the links to what the seed
# leaves out, whose addresses name the source repository. The block prints the
# middle of the closing line, which is kept in the script's own directory
# until the seed stands.
python3 - "$SEED" "$3" "$SOURCE" "$COMMIT" "$LEFT_OUT" "$WORK/records" > "$WORK/told" <<'PY'
import glob, os, re, subprocess, sys
import yaml

seed, namespace, source, commit, left_out, records = sys.argv[1:]

def rewrite(path, form):
    # A file of the seed, read as UTF-8 text and written as the form gives it,
    # where that is another text. newline="": the line ends stay as they are.
    with open(os.path.join(seed, path), encoding="utf-8", newline="") as f:
        text = f.read()
    new = form(text)
    if new != text:
        with open(os.path.join(seed, path), "w", encoding="utf-8", newline="") as f:
            f.write(new)

def example(text):
    # catalogue-policy.yaml: the example of an entry below the line 'removed: []'
    lines = text.split("\n")
    for key, value in yaml.compose(text, Loader=yaml.SafeLoader).value:
        if key.value == "removed":
            # the value is [] by now, and a value in brackets ends on its own last line
            below = value.end_mark.line + 1
            lines[below:below] = f"""\
# An example of an entry, made up. A real entry stands under `removed:`
# without the comment marks, and `[]` goes.
#
#  - definition: example-app
#    repository: {namespace}/example-app
#    date: 2027-01-15
#    reason: replaced by example-service, pull request 12""".split("\n")
            break
    return "\n".join(lines)

rewrite("catalogue-policy.yaml", example)

def listed(names):
    # The names of a list that holds a NUL behind each, as text.
    return [os.fsdecode(name) for name in names.split(b"\0") if name]

def above(names):
    # Every directory that holds one of the files, at any depth.
    return {name[:at] for name in names for at, sign in enumerate(name) if sign == "/"}

# What the seed left out: the files the command deleted, and the directories
# of which it deleted every file, so that git tracks no file under them now.
tracked = listed(subprocess.run(["git", "-C", seed, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout)
with open(left_out, "rb") as f:
    files = set(listed(f.read()))
directories = above(files) - above(tracked)

def links(name):
    # A Markdown file: each inline link to what the seed left out leads to that path in the source, at the source commit
    def address(link):
        # The target is a path where it has no scheme and is no fragment
        # alone. It is read from the file's own directory, and a fragment
        # stays behind the address.
        path, mark, fragment = link.group(1).partition("#")
        if not path or re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", path):
            return link.group()
        path = os.path.normpath(os.path.join(os.path.dirname(name), path))
        kind = "blob" if path in files else "tree" if path in directories else None
        if not kind:
            return link.group()
        anew.append(path)
        return f"](https://github.com/{source}/{kind}/{commit}/{path}{mark}{fragment})"
    return lambda text: re.sub(r"\]\(([^)\s]+)\)", address, text)

anew = []  # the links written anew, one entry for each
for name in tracked:
    if name.endswith(".md"):
        rewrite(name, links(name))

# The middle of the closing line. The one active definition is the one the
# seed's policy file names, and the others are the definitions its tree holds
# beside it: a directory under image/ with an image.yaml.
with open(os.path.join(seed, "catalogue-policy.yaml"), "rb") as f:
    kept, = yaml.safe_load(f)["active_set"]
others = [path for path in glob.glob(os.path.join(glob.escape(seed), "image", "*", "image.yaml"))
          if os.path.basename(os.path.dirname(path)) != kept]
with open(records, encoding="utf-8") as f:
    of_records = f.read()
print(f"one active definition, {kept}, {len(others)} other(s) switched off; {of_records};"
      f" {len(anew)} link(s) to what was left out now lead to the source")
PY

# The seed's repository is made anew: a left-out file could otherwise be read
# from the copy's first commit. The branch is named here, so init.defaultBranch
# of the caller's git configuration is not asked.
rm -rf -- "$SEED/.git"
git -C "$SEED" init -q --initial-branch=main
# -f: a file on disk that a .gitignore names is a file of the seed too
git -C "$SEED" add -A -f
# core.hooksPath=/dev/null: no hook is found there, so none runs
git -C "$SEED" -c user.name=seed-catalogue -c user.email=seed-catalogue@example.invalid \
  -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "a seed of $SOURCE at commit $COMMIT"

# The second look: the place may have been taken while the run worked. What
# stands there now is not the run's own and stays as it is.
free
# The move comes last: nothing is written in the new directory after it
# stands. -T: a directory that appears at the place after the second look is
# not entered. Nothing is deleted there where the move fails: the command
# cannot tell its own half from what another put there.
mv -T -- "$SEED" "$NEW"

# The closing line, the last on standard output.
echo "seed-catalogue: wrote $NEW, a seed of '$SOURCE' at commit ${COMMIT:0:8} as '$2' under '$3': $(cat "$WORK/told"); README.md and SECURITY.md are still the source's own (Req 7.38)"
