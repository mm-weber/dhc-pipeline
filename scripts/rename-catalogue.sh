#!/usr/bin/env bash
# rename-catalogue.sh <owner>/<repository> <registry namespace> [root]
#
# The command a copy of this repository runs once to take its own name
# (Req 7.19, 7.20; task 29.3). The two arguments are the copy's new names: its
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
# with the new one wherever it stands as a whole name, in the policy file's
# two declaring lines too. The texts looked for:
#   the repository where its text stands: in an address, in a Go module path
#     such as github.com/acme/catalogue/test, and bare;
#   the repository in the address of its pages, where the owner stands before
#     the rest of the host and the repository's name behind the slash:
#     https://acme.github.io/catalogue/ comes to read
#     https://globex.github.io/images/. The owner and the name are the two
#     parts of a repository around its slash;
#   the namespace where its path stands, the text behind the first slash of
#     the declared namespace, acme/dhc of ghcr.io/acme/dhc: behind its host
#     plain, as the policy file declares it, behind its host with backslashes
#     before the dots, as a regular expression writes it (ghcr\.io/acme/dhc in
#     a shell script, ghcr\\.io/acme/dhc in a JSON5 string), and with no host
#     before it, as a Helm values file gives it (registry: ghcr.io on one
#     line, repository: acme/dhc/alpha on the next);
#   the namespace where its path stands percent-encoded, each slash written
#     %2F, as a package URL holds it in its repository_url: a VEX statement
#     names its product with repository_url=ghcr.io%2Facme%2Fdhc%2Falpha. The
#     new path is written the same way, globex%2Fhardened. The escape in lower
#     case, %2f, is not written: it is a name left behind, as told below.
# Of the namespace the path alone is looked for, in these two spellings, and
# the new namespace's path is written in its place. No host is asked for
# before the path and none is written, so a host keeps every byte it stood
# with, its backslashes too: a new namespace on another host than the former
# one's is refused.
#
# A text is replaced only where it stands as a whole name, so a name that
# only holds it is left: a longer namespace (ghcr.io/acme/dhc-other), a fork
# (acme/catalogue-fork), another owner whose name ends with this one's
# (ghcr.io/team-acme/dhc).
#   Before the text stands no letter, digit, hyphen, underscore or dot. One
#     more place is a whole name: the percent-encoded path behind %2F, whose F
#     is a letter.
#   Behind the text stands no letter, digit, hyphen or underscore, and no dot
#     that a letter or a digit follows: acme/dhc.v2 is another name, and a
#     name before the full stop of a sentence is written. One more place is a
#     whole name: the repository before .git, as a clone address ends,
#     https://github.com/acme/catalogue.git, where no letter, digit, hyphen or
#     underscore stands behind .git. There .git is kept.
# What stands around a text is looked at and never written, and a text at the
# very start or the very end of a file is found. All the texts are replaced in
# one pass over a file's bytes, so what one replacement wrote is never read as
# another former text, and where one former text is the start of another, the
# longer one is taken. The files are read and written as bytes, not as text,
# and a file is written only when its bytes change. No file is opened that git
# does not track.
#
# The files that are left: <root>/records-and-fixtures.yaml is the list of
# the records of past events and of the tests' own fixtures, read with PyYAML
# too. Under its key leave stand entries with a path and a reason each, and
# the path is what the command goes by. A path is of one of three kinds:
#   a file, by its whole path: triage/LOG.md names that file and not
#     triage/LOG.md.txt;
#   a directory, written with a closing slash: data/ names every tracked file
#     under it at any depth, and not database/note.md;
#   a pattern with *, where * stands for any run of characters that holds no
#     slash: scripts/*_test.sh names scripts/check_test.sh and not
#     scripts/deep/check_test.sh. No other sign has a meaning.
# The paths are held against the names git gives, never against a walk of the
# directories. A tracked file an entry names is not opened, whatever it holds,
# and is not counted as written. A list with no entry, leave: [], names no
# file.
#
# The code owners file is left too, at each of the three places GitHub reads
# one: CODEOWNERS, .github/CODEOWNERS and docs/CODEOWNERS. A handle there
# names a person or a team, and a team's handle has the shape of a
# repository: @acme/catalogue is the team catalogue of acme, and who reviews
# a copy's changes is a person's to set. So such a file, where git tracks it,
# is never written, and nothing in it is counted as a past event or named as
# left behind. It is no file the list names, so it is not counted in <K>
# below. Where an entry of the list names it too, it is counted as any listed
# file, and what follows holds for it all the same. A file of that name at
# another place, chart/CODEOWNERS, is read and written as any other file.
# Where the new repository's owner is not the declared one's, each such file
# is read, and for a file with a line that holds a handle of the former owner
# standard output holds one line, on a run that ends with 0 or with 1 alike,
# before the closing line where there is one. It starts with
# 'rename-catalogue: code owners: ', holds the file's path and the former
# owner's handle, '@acme', each in single quotes, and '<n> line(s)', the
# number of the file's lines that hold such a handle, and says that the file
# is left as written and that who reviews is a person's to set. In a line of
# the file, what stands from the first # on is a comment, at the line's start
# or behind a rule. Of the rest the first word is the rule's path and the
# words behind it are its owners. A handle of the former owner is such a word
# that is @acme alone or @acme/<team>, a letter being the same letter in
# either case: @Acme/Catalogue is one, @acme-org is another owner, and an
# e-mail address, counsel@acme.example, is no handle. The two owners are
# compared the same way: Acme/images after acme/catalogue has the same owner.
# Where the owner stays, or no line of a file holds such a handle, there is
# no such line, and where the owner stays the file is not opened.
#
# The removed list is left too, inside the policy file. Under its top-level
# key removed the policy file lists the pairs a catalogue published and no
# longer does, each entry with the repository the pair was published at. Such
# a repository is a record of a past event in the one file the command must
# write, so the list of files cannot name it. Where the namespace is new, the
# repository value of each entry that lies under the former namespace, the
# namespace and a slash before the rest, as ghcr.io/acme/dhc/drill-app, keeps
# every byte, plain or in quotes, and nothing in it is counted as a past
# event or named as left behind. The values are found by their place in the
# YAML, the start and the end PyYAML gives of each value, and not by how a
# line looks: an entry written in braces on one line is found, and a key
# removed below another key is no removed list. Only the value is left: the
# same text in a comment of the policy file or in another file is written as
# any other place, and the rest of an entry is read as any other line, so the
# address of a past event in a reason is left and counted. A value that is
# not the former namespace and a slash before the rest is read as any other
# place too: under another namespace, ghcr.io/other/dhc/app or
# ghcr.io/acme/dhc-old/app, it holds no former name; the namespace alone, or
# its path with no host, is written; and in capitals it is a name left behind.
# Where at least one value is left, standard output holds one line, on a run
# that ends with 0 or with 1 alike, before the closing line where there is
# one. It reads, as one line,
#   rename-catalogue: removed list: <R> repository(ies) under 'removed' in
#   'catalogue-policy.yaml' left as written, each published under the former
#   registry namespace '<former namespace>' (Req 7.19)
# with <R> the number of values left. Where none is left, or the namespace
# stays, there is no such line.
#
# The address of a past event is left too, in a file the command writes. The
# event happened in the former repository and the copy never had it. Such an
# address is the repository's text, as a whole name, with one of these
# directly behind it:
#   /actions/runs/ and a digit, a run;
#   /pull/ and a digit, a pull request;
#   /issues/ and a digit, an issue;
#   /commit/ and at least seven hex digits, a commit;
#   /security/advisories/GHSA-, an advisory.
# There the repository keeps every byte, and the place is counted. Everything
# else behind the repository is written as before: a list (/issues, /pulls,
# /actions/runs/ with nothing behind the slash), a form (/issues/new), a
# template (/issues/%d), a workflow, a file, /commit/ with fewer than seven
# hex digits behind it.
#
# A name left behind (Req 7.20) is a place that still names a former name at
# the run's end, in a file the command read, in a spelling the command does
# not write. The command does not write there: it cannot know what reads such
# a text. The place is the parts of the name in their order, the owner and the
# repository, or the parts of the namespace's path, with a joiner between
# them, a letter standing in either case. A joiner is a run of percent
# escapes, each as it is or escaped once more (%2f, %252F), or a run of
# characters that are no letter, digit, hyphen, underscore, dot or white
# space. So acme\/catalogue, acme%2fdhc, acme%252Fdhc and Acme/Catalogue are
# left behind, and acme-dhc, acme_catalogue, acme.dhc and "owner: acme,
# repository: catalogue" are other texts. The place is a whole name by the
# boundaries above, .git behind the repository too, and by one more: a percent
# escape directly before it, as it is or escaped once more, is no letter of a
# longer name (ghcr.io%252Facme%252Fdhc). A place the command writes and the
# address of a past event are found first and are never a name left behind,
# and nothing in a file the list names is read.
#
# A name that stays: where a new name is the very text the policy file
# declares, that name stays. No place of it is written, no address of it is
# counted as a past event, and no spelling of it is a name left behind: a run
# that gives a new namespace and the declared repository does not fail on
# Acme/Catalogue. The other name is written and looked for as on any run, so
# a copy may take one new name alone.
# A place of a name that stays is that name's place, and never the other
# name's. A namespace may lie under its repository's name, as
# ghcr.io/acme/catalogue/images beside acme/catalogue: its path begins with
# the repository's text. Where that namespace stays and the repository is
# new, a place of the namespace in a spelling the command writes is found as
# the namespace's, the longer text before the shorter one, and keeps its
# bytes: the repository is not written inside it, and it is not named as the
# repository left behind. A file that holds no other place is not counted as
# written. The longer text is taken on every run, so on such a root the
# repository before the rest of the namespace's path, as in
# https://github.com/acme/catalogue/images/logo.png, is read as the
# namespace. And the namespace in a spelling the command does not write, as
# ghcr.io/Acme/Catalogue/Images, holds the repository's parts: where the
# repository is new, it is named as the repository left behind.
# Where both names stay, nothing is looked for: no file is opened beyond the
# policy file and the list, and the run ends with 0 and says
# 'wrote 0 file(s)'. That is a second run with the same two names on a root
# where the first run's changes are committed: it finds both names declared.
# Where those changes are not committed, the second run is refused as any run
# on such a tree is (Exit 2).
#
# On every run that ends with 0 or with 1 standard output holds two lines.
# One starts with 'rename-catalogue: left as written: <K> file(s)', <K> the
# number of tracked files the list names, 0 for a list with no entry, and
# names the list. The next starts with
# 'rename-catalogue: past events: <P> address(es)', <P> the number of places
# left as the address of a past event in the files the command read, 0 where
# there is none, and names the former repository in single quotes. Where the
# repository stays the line says '0 address(es)' and, with the repository in
# single quotes, that it stays and no address of it is counted. Behind the
# two stand the line about the removed list and the lines about the code
# owners files, where there are any.
#
# Exit 0 when no name is left behind, with a last line on standard output
# that starts with 'rename-catalogue: wrote <N> file(s)', <N> the number of
# files written, and holds the two former and the two new names, each in
# single quotes, the repository as <owner>/<repository>, and Req 7.19. A name
# that stays is one text: the line holds it once and says that it stays.
#
# Exit 1 when a name is left behind. Everything the command writes is written
# all the same and stays written, the policy file's two declaring lines too.
# Standard error holds one line for each line that holds a name left behind,
# a line with several such places once. It starts with
# '::error file=<path>,line=<n>::rename-catalogue: ', the path as git gives
# it, and holds the former name the place belongs to as the policy file
# declared it, the new name to write on that line by hand, each in single
# quotes, and Req 7.20. The last line of standard error starts with
# '::error::rename-catalogue: <L> line(s) still', <L> the number of lines
# named, and holds the number of files written and Req 7.20. Standard output
# holds no closing line: the names are not all written.
#
# Exit 2 when the call, the root or a name is one the command cannot rename
# safely by. The run is refused before a file is written: standard output is
# empty, and standard error is one line that starts with
# '::error::rename-catalogue: ' and says why, with the refused text in single
# quotes where there is one. The reasons, asked in this order, the first that
# holds being the one line:
#   the call gives fewer than the two new names, more than three words, or an
#     empty word. The line says how the command is called;
#   the root is no git repository;
#   a tracked file under the root has a change that is not committed, staged
#     or not. The command writes into the work tree and git is its undo: git
#     restore . takes a run back whole, and takes with it any change that
#     stood in the tree before. One such file is named in single quotes,
#     several are counted as '<n> file(s)', and the line says to commit or
#     restore, then run again. A file git does not track is no obstacle;
#   catalogue-policy.yaml is no file git tracks, lying under the root or not;
#     or it is no YAML; or it declares no verification.registry or no
#     verification.provenance.expectations.source_repository, where a key
#     that holds no text or an empty one declares nothing; or its source
#     repository does not start with https://github.com/. The line names the
#     file in single quotes and the key at fault;
#   records-and-fixtures.yaml is no file git tracks, lying under the root or
#     not; or it is no YAML; or it holds no list under leave, where leave with
#     nothing behind it is no list; or an entry has no path or no reason,
#     where one that holds no text or an empty one is none. The line names
#     the file in single quotes, and of an entry without a reason its path;
#   the new repository is no <owner>/<repository>: two parts around one
#     slash, each of letters, digits, hyphens, underscores and dots and
#     beginning with a letter or a digit, and no .git behind them. So globex,
#     globex/images/extra, an address and globex/images.git are refused, and
#     Globex/images.v2 is written;
#   the new namespace is none the command can write, a host and a path behind
#     its first slash: it has a scheme; or a closing slash; or a digest or a
#     tag behind its path; or a path of fewer than two parts or with an empty
#     part, where one part could not be told from the owner's name alone; or
#     a capital letter in its path, where a registry path is lower case; or a
#     dot in its path, which stands inside regular expressions, where a dot
#     fits any character; or a part of its path that is not lower-case
#     letters, digits, hyphens and underscores with a letter or a digit at
#     either end;
#   the policy file's verification.registry has a path of fewer than two
#     parts, or its source repository is no <owner>/<repository> behind
#     https://github.com/. The line names the file and the key;
#   the new namespace's host, its text before the first slash, is not the
#     declared one's. The command writes paths and never a host, and where a
#     registry is logged in to is set by hand. The line holds both hosts;
#   the declared repository is the same text as the declared namespace's path
#     while the new repository and the new path differ: one text cannot be
#     written as two. Where the two new ones are one text too, the root is
#     renamed. So on such a root neither name can be new alone.
#
# A file that cannot be read or written ends the run in python3's own error
# with no line of the command's, and a file written before that error stays
# written. A policy file that PyYAML reads and that is not UTF-8, as one in
# UTF-16, ends a run with a new namespace the same way, before any file is
# written: the values of the removed list are found in its text as UTF-8.
set -euo pipefail

# The repository this script sits in, then the call's own words. ${1+"$@"} is
# "$@" for a bash that takes "$@" of a call with no word as a name not set.
exec python3 - "$(cd "$(dirname "$0")/.." && pwd)" ${1+"$@"} <<'PY'
import os, re, subprocess, sys
import yaml

POLICY = "catalogue-policy.yaml"
REGISTRY = "verification.registry"
SOURCE = "verification.provenance.expectations.source_repository"
GITHUB = "https://github.com/"
LIST = "records-and-fixtures.yaml"
# The three places GitHub reads a code owners file at, in the order it looks.
OWNERS = (b".github/CODEOWNERS", b"CODEOWNERS", b"docs/CODEOWNERS")

def refuse(why):
    # The call, the root or a name is one the command cannot rename safely
    # by. Every refusal stands before the first file is written: one line on
    # standard error, nothing on standard output, exit 2.
    print("::error::rename-catalogue: %s (Req 7.19)" % why, file=sys.stderr)
    sys.exit(2)

# The call's words are the two new names and, where a third is given, the
# root. Without it the root is the repository the script sits in.
here, *words = sys.argv[1:]
if not 2 <= len(words) <= 3 or "" in words:
    refuse("the command is called as rename-catalogue.sh <owner>/<repository> <registry namespace> [root], with the copy's two new names and no empty word, and this call gives %d word(s), %d of them empty" % (len(words), words.count("")))
new_repository, new_namespace, root = (words + [here])[:3]

def git(*arguments):
    # What git says about the root, as bytes. git's own words on standard
    # error are not passed on, for a refusal is one line, and git is asked to
    # write nothing of its own: without the option a status may write the
    # index anew.
    said = subprocess.run(["git", "--no-optional-locks", "-C", root, *arguments], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if said.returncode:
        refuse("'%s' is no git repository the command can rename: git %s ended with %d there" % (root, arguments[0], said.returncode))
    return said.stdout

# git is the undo of a run: git restore . takes it back whole, and takes with
# it any change that stood in the tree before. So a tracked file with a change
# that is not committed, staged or not, refuses the run. A file git does not
# track is not asked about: the command does not open it.
changed = os.fsdecode(git("status", "--porcelain", "--untracked-files=no", "--", ".")).splitlines()
if changed:
    refuse("a change that is not committed stands in %s; git restore . takes a run back whole only from a tree with no such change, so commit or restore, then run again" % ("the tracked file '%s'" % changed[0][3:] if len(changed) == 1 else "%d file(s) git tracks" % len(changed)))

# The names of the files git tracks under the root, as bytes: a name does not
# have to be UTF-8 text.
tracked = [name for name in git("ls-files", "-z").split(b"\0") if name]

def load(path):
    # The policy file or the list, read as YAML. Each is what the command
    # goes by, so each is to be a file git tracks, and one that is not there,
    # or lies under the root and was never added, is not read as saying
    # nothing.
    if path.encode() not in tracked:
        refuse("'%s' is no file git tracks under the root, and the command goes by what is committed there" % path)
    try:
        with open(os.path.join(root, path), "rb") as f:
            return yaml.safe_load(f)
    except yaml.YAMLError:
        refuse("'%s' is no YAML: it does not parse as one document" % path)

def declares(document, dotted):
    # The text a document declares under a key, a dotted one read as a path
    # of keys. None where a key is not there or holds no text or an empty one.
    for key in dotted.split("."):
        document = document.get(key) if isinstance(document, dict) else None
    return document if isinstance(document, str) and document else None

policy = load(POLICY)
namespace = declares(policy, REGISTRY)
if not namespace:
    refuse("'%s' declares no %s as text, so there is no former registry namespace to look for" % (POLICY, REGISTRY))
source = declares(policy, SOURCE)
if not source:
    refuse("'%s' declares no %s as text, so there is no former repository to look for" % (POLICY, SOURCE))
if not source.startswith(GITHUB):
    refuse("'%s' declares the %s '%s', which does not start with %s, so it names no repository the command can look for" % (POLICY, SOURCE, source, GITHUB))
# The repository is declared as an address. Its name is the address without
# the host, the text that stands in a Go module path and bare too.
repository = source.removeprefix(GITHUB)

# The list of the files that are left as they are written, records of past
# events and the tests' own fixtures: under leave, entries with a path and a
# reason each.
def names(path):
    # An entry's path as a pattern held against the start of a tracked file's
    # name. A star is any run of characters that holds no slash, and no other
    # sign has a meaning. A path with a closing slash is a directory and names
    # every file under it, at any depth. Any other path is the whole name.
    pattern = re.escape(path.encode()).replace(rb"\*", b"[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + rb"\Z")

entries = load(LIST)
entries = entries.get("leave") if isinstance(entries, dict) else None
if not isinstance(entries, list):
    refuse("'%s' holds no list under leave, and a root with no list of what to leave would have every record of a past event written" % LIST)
leave = []
for number, entry in enumerate(entries, 1):
    path = declares(entry, "path")
    if not path:
        refuse("entry %d under leave in '%s' has no path as text, so it names no file to leave" % (number, LIST))
    if not declares(entry, "reason"):
        refuse("the entry for %s in '%s' has no reason as text: a file is left for a stated reason" % (path, LIST))
    leave.append(names(path))

# The names the command writes are asked next, each alone: a text that is no
# name would be written in a name's place all the same, and every file would
# hold a text that names nothing.
OWNER_AND_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*")
NO_REPOSITORY = "is no <owner>/<repository>: two parts around one slash, each of letters, digits, hyphens, underscores and dots and beginning with a letter or a digit, and no .git behind them"

def is_repository(text):
    return bool(OWNER_AND_NAME.fullmatch(text)) and not text.endswith(".git")

if not is_repository(new_repository):
    refuse("the new repository '%s' %s" % (new_repository, NO_REPOSITORY))

# A namespace is a host and, behind the host's first slash, a path. The path
# alone is looked for and written, so a host before it, plain or escaped,
# keeps every byte. The faults of a new namespace are asked in this order: a
# digest holds a colon too, and is no tag.
new_host, _, new_path = new_namespace.partition("/")
new_parts = new_path.split("/")
for fault, why in (
    ("://" in new_namespace, "has a scheme: a namespace is a host and a path, and no address"),
    (new_namespace.endswith("/"), "ends with a slash"),
    ("@" in new_path, "has a digest behind its path: a namespace is no one image"),
    (":" in new_path, "has a tag behind its path: a namespace is no one image"),
    (len(new_parts) < 2 or "" in new_parts, "has no path of at least two parts behind its host: a path of one part could not be told from the owner's name alone"),
    (new_path != new_path.lower(), "has a capital letter in its path: a registry path is lower case"),
    ("." in new_path, "has a dot in its path: the path stands inside regular expressions, where a dot fits any character"),
    (not all(re.fullmatch(r"[a-z0-9](?:[a-z0-9_-]*[a-z0-9])?", part) for part in new_parts), "has a part of its path that is not lower-case letters, digits, hyphens and underscores with a letter or a digit at either end"),
):
    if fault:
        refuse("the new registry namespace '%s' %s" % (new_namespace, why))

# Then the declared names, and last what takes a declared name and a new one
# together.
host, _, former_path = namespace.partition("/")
former_parts = former_path.split("/")
if len(former_parts) < 2 or "" in former_parts:
    refuse("'%s' declares the %s '%s', which has no path of at least two parts behind its host: a path of one part cannot be told from the owner's name alone" % (POLICY, REGISTRY, namespace))
if not is_repository(repository):
    refuse("'%s' declares the %s '%s', and what stands behind %s there %s" % (POLICY, SOURCE, source, GITHUB, NO_REPOSITORY))
if new_host != host:
    refuse("the new registry namespace '%s' stands on the host %s and the declared one, '%s', on the host %s: the command writes paths and never a host, and where a registry is logged in to is set by hand" % (new_namespace, new_host, namespace, host))
if repository == former_path and new_repository != new_path:
    refuse("the declared repository and the declared namespace's path are one text, '%s', and the new ones are two, '%s' and '%s': one text cannot be written as two" % (repository, new_repository, new_path))

# A text is replaced only where it stands as a whole name. BEFORE it stands no
# letter, digit, underscore, hyphen or dot. BEHIND it stands none of the first
# four, and no dot that a letter or a digit follows: a dot before anything
# else ends a sentence and goes on with no name. In a pattern of bytes \w is a
# letter of ASCII, a digit or an underscore. Both only look: what stands
# around a text is no part of what is found, so it is never written, and a
# text at the very start or end of a file is found.
BEFORE = rb"(?<![\w.-])"
BEHIND = rb"(?![\w-]|\.[A-Za-z0-9])"
# The repository before .git, as a clone address ends, where nothing behind
# .git goes on with a name.
GIT = rb"(?=\.git(?![\w-]))"
# The address of a past event: the repository directly before one run, pull
# request, issue, commit or advisory. It only looks, as BEHIND does, and the
# group around it takes nothing: it is there to say which place was found.
PAST = rb"(?P<past>(?=/(?:actions/runs/\d|pull/\d|issues/\d|commit/[0-9A-Fa-f]{7}|security/advisories/GHSA-)))"

# A name left behind (Req 7.20): a former name in a spelling the command does
# not write. HEX is the two digits of a percent escape, and an ESCAPE stands as
# it is or escaped once more: %2f, %252F. A JOINER is what may stand between
# two parts of a name: a run of escapes, or a run of characters that are no
# name character and no white space. LOOSE_BEFORE is BEFORE, and one more: an
# escape directly before the name is no letter of a longer name.
HEX = rb"[0-9A-Fa-f]{2}"
ESCAPE = rb"%(?:25)?" + HEX
JOINER = rb"(?:(?:" + ESCAPE + rb")+|[^\w.\s-]+)"
LOOSE_BEFORE = rb"(?:" + BEFORE + rb"|(?<=%" + HEX + rb")|(?<=%25" + HEX + rb"))"

def loose(which, name, behind):
    # The parts of a former name in their order, a joiner between them and a
    # letter in either case, as a whole name. The group around it says which
    # former name was found.
    parts = JOINER.join(re.escape(part.encode()) for part in name.split("/"))
    return rb"(?P<" + which + rb">" + LOOSE_BEFORE + rb"(?i:" + parts + rb")" + behind + rb")"

# The bytes of each former text with the bytes written in their place. The
# repository stands twice: as it is, and as the address of its pages, the
# owner before .github.io and the repository's name behind the slash. The
# path stands twice: with each slash written %2F, as a package URL's
# repository_url holds it, and as it is. Where the repository is the same text
# as the path, the two keys are one, and so are the two new texts: a run with
# two was refused above.
# A name whose new text is the very text the policy file declares stays, and
# its texts stand here with the same bytes: a place of it is found as its own
# and written back as it was found, so the other name is not found inside it.
former_repository = repository.encode()
former_encoded = former_path.replace("/", "%2F").encode()
new = {
    former_repository: new_repository.encode(),
    repository.replace("/", ".github.io/", 1).encode(): new_repository.replace("/", ".github.io/", 1).encode(),
    former_encoded: new_path.replace("/", "%2F").encode(),
    former_path.encode(): new_path.encode(),
}
# The places a text is looked for, each with what stands before and behind it:
# every text under the rule, and the two places that are whole names beside
# it.
places = [(BEFORE, text, BEHIND) for text in new] + [
    # The percent-encoded path behind %2F, whose F is a letter.
    (rb"(?<=%2F)", former_encoded, BEHIND),
    (BEFORE, former_repository, GIT),
]
# Two more things are looked for, and only of a name that changes: the address
# of a past event, which stands before the repository's own place, and the
# name left behind. Of a name that stays no address is a past event and no
# spelling is a name left behind.
repository_stays = new_repository == repository
namespace_stays = new_namespace == namespace
left_behind = []
if not repository_stays:
    places.insert(0, (BEFORE, former_repository, PAST))
    left_behind.append(loose(b"repository", repository, rb"(?:" + BEHIND + rb"|" + GIT + rb")"))
if not namespace_stays:
    left_behind.append(loose(b"namespace", former_path, BEHIND))

# One pattern, an alternative per place, replaces all in one pass over a
# file's bytes: what one replacement wrote is never read as another text.
# Of the alternatives the first that fits is taken, not the longest, so the
# longer text stands first: where one former text is the start of another,
# the shorter one standing first would be taken in a place the longer one
# stands in. The places of one text keep the order they are written in, so
# the address of a past event is tried before the repository's own place,
# which fits there too. The loose alternatives stand last: a place the
# command writes and the address of a past event are found first and are
# never read as a name left behind. Where both names stay there is nothing to
# look for and no pattern.
former = None if repository_stays and namespace_stays else re.compile(b"|".join([
    before + re.escape(text) + behind
    for before, text, behind in sorted(places, key=lambda place: len(place[1]), reverse=True)
] + left_behind))

def pairs(node):
    # The keys of a mapping with their values, as the nodes PyYAML's composer
    # gives them. Any other node has none.
    return node.value if isinstance(node, yaml.MappingNode) else []

# The removed list: under the policy file's top-level key removed each entry
# holds the repository a pair was published at, a record of a past event in
# the one file the command must write. Where the namespace is new, the
# repository value of each entry under the former namespace keeps its bytes.
# The values are found by their place in the YAML and not by how a line
# looks: the composer gives each value's start and end, counted in
# characters, and removed holds them counted in bytes, as the file is read.
removed = []
if not namespace_stays:
    with open(os.path.join(root, POLICY), "rb") as f:
        text = f.read().decode()
    for key, entries in pairs(yaml.compose(text, Loader=yaml.SafeLoader)):
        if key.value == "removed" and isinstance(entries, yaml.SequenceNode):
            for entry in entries.value:
                for field, value in pairs(entry):
                    if field.value == "repository" and isinstance(value, yaml.ScalarNode) and value.value.startswith(namespace + "/"):
                        removed.append([len(text[:mark.index].encode()) for mark in (value.start_mark, value.end_mark)])

past = 0
# The lines that hold a name left behind: a file's name and a line's number,
# with the former name its first such place belongs to.
still = {}

def written(found):
    # What comes to stand in a found text's place. A text the command writes
    # gives way to the new one, which of a name that stays is the same bytes.
    # The address of a past event keeps its bytes and is counted: the event
    # happened in the former repository. A name left behind keeps its bytes
    # too, and its line is kept for the run's end: name is the file the loop
    # below is at. Before all of these, a text that begins inside a value the
    # removed list keeps is written back as it was found and is none of them.
    global past
    if name == POLICY.encode() and any(start <= found.start() < end for start, end in removed):
        return found.group()
    if found.lastgroup is None:
        return new[found.group()]
    if found.lastgroup == "past":
        past += 1
    else:
        still.setdefault((name, found.string.count(b"\n", 0, found.start()) + 1), found.lastgroup)
    return found.group()

# git names the files, so a file it does not track is never opened. The files'
# contents stay bytes, as their names do. A file the list names is counted and
# not opened, and where both names stay no file is. A code owners file is not
# opened here either: a team's handle there has the shape of a repository.
wrote = left = 0
for name in tracked:
    if any(entry.match(name) for entry in leave):
        left += 1
        continue
    if not former or name in OWNERS:
        continue
    path = os.path.join(os.fsencode(root), name)
    with open(path, "rb") as f:
        held = f.read()
    renamed = former.sub(written, held)
    if renamed != held:
        with open(path, "wb") as f:
            f.write(renamed)
        wrote += 1

print("rename-catalogue: left as written: %d file(s) git tracks and %s names, records of past events and fixtures (Req 7.19)" % (left, LIST))
if repository_stays:
    print("rename-catalogue: past events: 0 address(es), for the repository '%s' stays and no address of it is counted (Req 7.19)" % repository)
else:
    print("rename-catalogue: past events: %d address(es) of a run, a pull request, an issue, a commit or an advisory of '%s' left as written (Req 7.19)" % (past, repository))
if removed:
    print("rename-catalogue: removed list: %d repository(ies) under 'removed' in '%s' left as written, each published under the former registry namespace '%s' (Req 7.19)" % (len(removed), POLICY, namespace))

# A code owners file names people and teams, and who reviews a copy's changes
# is a person's to set, so the file is never written. Where the copy has
# another owner, a letter being the same letter in either case, each such
# file is read for the lines that still ask the former owner or a team of it,
# and the run says so. In a line, what stands from the first # on is a
# comment, the first word is the rule's path and the words behind it are its
# owners. A handle of the former owner is such a word that is @<owner> or
# @<owner>/<team>, in either case.
owner, new_owner = repository.split("/")[0], new_repository.split("/")[0]
if new_owner.lower() != owner.lower():
    asked = re.compile(rb"@" + re.escape(owner.encode()) + rb"(?:/.+)?", re.IGNORECASE)
    for name in OWNERS:
        if name in tracked:
            with open(os.path.join(os.fsencode(root), name), "rb") as f:
                lines = sum(any(asked.fullmatch(word) for word in line.split(b"#", 1)[0].split()[1:]) for line in f)
            if lines:
                print("rename-catalogue: code owners: '%s' is left as written, and %d line(s) of it ask the former owner, '@%s', or a team of it for review: who reviews is a person's to set (Req 7.19)" % (os.fsdecode(name), lines, owner))

if still:
    # The run fails by file and line. What it wrote stays written, and no
    # closing line says that the names are all written.
    declared = {"repository": ("repository", repository, new_repository), "namespace": ("registry namespace", namespace, new_namespace)}
    for (name, line), which in still.items():
        print("::error file=%s,line=%d::rename-catalogue: this line still names the former %s '%s' in a spelling the command does not write: write the new one, '%s', on this line by hand (Req 7.20)" % ((os.fsdecode(name), line) + declared[which]), file=sys.stderr)
    print("::error::rename-catalogue: %d line(s) still name a former name, each named above, and the %d file(s) the run wrote stay written (Req 7.20)" % (len(still), wrote), file=sys.stderr)
    sys.exit(1)

def now(declared, given):
    # A name's words in the closing line: one that stays is held once.
    return "'%s' stays" % declared if given == declared else "'%s' is now '%s'" % (declared, given)

print("rename-catalogue: wrote %d file(s), the repository %s and the registry namespace %s (Req 7.19)" % (wrote, now(repository, new_repository), now(namespace, new_namespace)))
PY
