#!/usr/bin/env bash
# preflight.sh <owner>/<repository> [root]
#
# One read-only run that asks GitHub whether it holds what a copy of this
# repository needs outside its files (task 32.3). It serves three criteria.
# Req 7.21: one run that changes nothing at GitHub prints one line for each
# thing, saying whether GitHub holds it as this repository asks. Req 7.22: a
# thing GitHub does not hold so is `missing` and fails the run, its line
# naming it, what GitHub holds instead and where a person sets it. Req 7.23:
# where GitHub refuses or fails a read, each line that read serves is
# `not read`, none of them counted as held, and a run that nothing else fails
# ends with a result of its own.
#
# Without a root it reads the repository it sits in: the directory above its
# own `scripts/` directory, as the other scripts here find theirs, no link
# resolved, whatever the working directory is. A root given wins. It reads
# <root>/catalogue-policy.yaml and the committed rulesets,
# <root>/.github/rulesets/*.json, the root's path taken as it is written:
# `[`, `]`, `*` and `?` in it are no pattern, and the folder is handed to
# `check-governance.sh`, which takes it the same way. It prints one line per
# thing on standard output: the secrets of the repository first, then the
# environments, each with its rules, then the secrets of the environments,
# then the deploy keys, then private vulnerability reporting, then the
# committed rulesets, each with its bypass list, then the live rulesets
# without a committed file, then public, then issues, then the page's source,
# then Dependabot alerts, and last the closing line. The state is padded to 8
# characters and followed by two spaces. Every control character in a line
# (all below U+0020, U+007F, U+0085, U+2028 and U+2029) is printed as one
# space each, so no text from an answer or from the policy file ends a line
# early and starts one of its own. A lone surrogate, one half of a pair,
# which no output can hold, is printed as one `?`. Every thing the command
# judges from an answer of GitHub or from the governance script's record has
# exactly one line in every run that reaches the closing line; the results
# say which runs do not.
#
# Names. The name of a secret and the name of an environment are compared
# without regard to case, as GitHub takes them: a secret declared `Dhi_Token`
# that GitHub holds as `DHI_TOKEN` is held. A line prints the name as the
# policy file declares it; what is read for an environment, its list of
# branches and its secrets, is asked under the name as GitHub holds it. Two
# declarations that differ in case alone are one thing: one line under the
# spelling that comes first in the policy file's order, workflow by workflow
# and in each its `secrets` before its jobs, naming every workflow or job
# that declares it; an environment's rules line and the lines of its secrets
# follow its first spelling. Only the letters A to Z are folded: what GitHub
# does with letters outside ASCII is not known here, so a sharp s is not `SS`
# and a dotted capital I is not `i`, and such a name is held only in its
# exact letters. The names of rulesets are compared exactly, as
# `check-governance.sh` compares them.
#
# The secrets of the repository, declared under `workflows.<file>.secrets`:
# one line per distinct name, in the order of first appearance, with the
# workflows that declare it in the policy file's order. `ok` when GitHub
# holds a secret of that name, `missing` when it holds none, and then the
# line ends with the place where a person sets it (each is one line; the
# second is wrapped here, and <web> is
# https://github.com/<owner>/<repository>):
#
#   ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it
#   missing   secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds no
#             secret of this name; set it at <web>/settings/secrets/actions
#
# A secret the repository gets from its organization is not read. Read are
# the repository's own secrets, `actions/secrets`, and each environment's
# list (below), so a secret that only the organization holds is `missing`
# here, and among an environment's secrets too.
#
# The environments, declared under `workflows.<file>.jobs.<job>.environment`:
# one line per distinct name, with the workflow and job that name it, several
# joined with `, `. `ok` when GitHub holds an environment of that name,
# `missing` when it holds none, and then the line ends with the place where
# a person creates it (the second is again one line, wrapped here):
#
#   ok        environment github-pages (rescan.yml job page): GitHub holds it
#   missing   environment github-pages (rescan.yml job page): GitHub holds no
#             environment of this name; create it at <web>/settings/environments
#
# What hangs on an environment GitHub does not hold is `missing` in the same
# words, `GitHub holds no environment of this name; create it at
# <web>/settings/environments`: its rules line and the line of each secret
# its jobs declare. Nothing is read for it, neither its list of branches nor
# the names of its secrets.
#
# Which environments GitHub holds is known from one read, the list of the
# repository's environments. When that read gives no verdict (see `not read`
# below), nothing is known about any of them: every declared environment's
# line, its rules line and the line of each secret its jobs declare are
# `not read` with that read's reason, and no list of branches and no
# environment's secrets are read. A 404 there is such a failed read, never an
# absence: GitHub answers it without a token when it shows no such
# repository, and the reason says so in plain words, in place of the status
# (one line, wrapped here):
#
#   not read  rules of environment github-pages (register rows M23 and M36):
#             GitHub shows no repository <owner>/<repository> without a
#             token, so it is private or the name is wrong
#
# The rules of each environment, directly after that environment's line; of
# one GitHub holds they are judged. Asked (register rows M23 and M36): it
# serves the repository's default branch alone, has no reviewer and no wait
# timer. `ok` when it serves the default branch alone, as GitHub answers it,
# and has neither; otherwise `missing`, naming what it holds, its parts
# joined with `, ` in this order: what it serves, its reviewers, its wait
# timer; then what is asked and the place where a person changes it (each is
# one line, wrapped here):
#
#   ok        rules of environment github-pages (register rows M23 and M36):
#             it serves main alone, without reviewers or a wait timer
#   missing   rules of environment github-pages (register rows M23 and M36):
#             it serves main and release/*, asked is main alone without
#             reviewers or a wait timer; change it at
#             <web>/settings/environments
#   missing   rules of environment github-pages (register rows M23 and M36):
#             it serves staging, has 1 reviewer, has a wait timer of 30
#             minutes, asked is main alone without reviewers or a wait timer;
#             change it at <web>/settings/environments
#
# What it serves stands in its entry of the environments answer:
# `every branch` (`deployment_branch_policy` null), `protected branches`
# (`protected_branches` true), or a list of its own, and that list is read
# then and only then. The list holds branches and tags alike: its names are
# joined with ` and `, an entry of `type` `tag` is printed as `tag <name>`
# and is no branch, whatever its name, an entry of `type` `branch` or without
# a `type` is a branch, and an empty list is `no branch`. A `type` of any
# other value, as `"Tag"` or null, is an answer that has not the awaited
# shape (see `not read`), so the rules are not read. Its reviewers are the
# `reviewers` entries of the rule of type `required_reviewers` among the
# entry's `protection_rules`: `has 1 reviewer`, `has 2 reviewers`. Its wait
# timer is the value of the rule of type `wait_timer` there, in minutes:
# `has a wait timer of 1 minute`, `of 30 minutes`; a value of 0 is no wait
# timer.
#
# The secrets of the environments, after all environments and their rules.
# A secret that a job declares under `workflows.<file>.jobs.<job>.secrets`
# is a secret of the environment that job names: one line per name, with the
# workflow and job that declare it. `ok` when GitHub holds a secret of that
# name in that environment; `missing` when that environment holds none, also
# when the repository's own secrets hold the name, and then the line ends
# with the place where a person sets it (each is one line, wrapped here):
#
#   ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data
#             (rescan.yml job status-data): GitHub holds it
#   missing   secret STATUS_DATA_DEPLOY_KEY of environment status-data
#             (rescan.yml job status-data): GitHub holds no secret of this
#             name in that environment; set it at <web>/settings/environments
#
# The deploy keys, only when a committed ruleset lets a deploy key through:
# it has a bypass actor of `actor_type` `DeployKey`. The line names those
# rulesets by the `name` their files hold, in the order of the file names,
# joined with `, `, a name once however many files hold it. Asked is exactly
# one key with write access; a key with `read_only` true does not count. `ok`
# when GitHub holds exactly one; `missing` when it holds none, and then the
# line ends with the place where a person adds it; `missing` too when it
# holds two or more, naming the count, and then the line tells a person to
# delete all but one (each is one line, wrapped here):
#
#   ok        deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds one with write access
#   missing   deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds none with write access, asked is one;
#             add it at <web>/settings/keys
#   missing   deploy keys (ruleset status-data-writer; Req 6.71, register
#             row M36): GitHub holds 2 with write access, asked is one;
#             delete all but one at <web>/settings/keys
#
# Private vulnerability reporting. The command does not read it itself: it
# runs `check-governance.sh`, the script beside itself, once, as
# `check-governance.sh <root>/.github/rulesets <owner>/<repository> <file>`,
# and takes `reporting.enabled` from the record that script writes to that
# file. The file lies in a temporary directory, removed when the record is
# read. The record decides, not that script's result (it ends with a failure
# when reporting is off). What the record says is that script's reading of
# GitHub's answer: it takes the answer's `enabled` through Python's
# `bool(...)`, so an `enabled` that is absent, null, 0 or an empty text is
# off there and any other value is on, the text `"false"` too. The command's
# line rests on that reading. Of the script's own lines, one on its standard
# output that starts with `::warning::` (it prints one before it waits out a
# rate limit of its own) is written to the command's standard error as it
# comes, while the script still runs; its other lines are printed nowhere, on
# neither stream. `ok` when the record says `true`; `missing` when it says
# `false`, and then the line ends with the place where a person switches it
# on; `not read` when it says null, which is how the script begins its record
# and leaves it where its read of reporting fails (each is one line, wrapped
# here):
#
#   ok        private vulnerability reporting (Req 9.2, register row M15):
#             it is on
#   missing   private vulnerability reporting (Req 9.2, register row M15):
#             it is off; switch it on at <web>/settings/security_analysis
#   not read  private vulnerability reporting (Req 9.2, register row M15):
#             scripts/check-governance.sh could not read it without a token;
#             run it for the cause
#
# The committed rulesets, one line each in the order of the file names, from
# the same record: its `rulesets` entry of the `name` the file holds. The
# line names the ruleset by that name and the file by its path under the
# root. It covers what the governance script compares, all of it read without
# a token: the ruleset's name, target, enforcement, conditions and rules. Who
# may push past the ruleset, its bypass list, it does not cover: that has the
# line after it (below). `ok` when the entry is `ok`, has a `live_id` and no
# difference. `missing` when the entry is not `ok`, has a `live_id` and holds
# differences: the line counts them and names each as the record holds it,
# `<path>: committed <value>, live <value>`, joined with `; ` in the record's
# order, and ends with the place where a person edits the ruleset. A value
# that is null prints `absent`, a text as it is, a list of required checks
# (not empty, each entry with a text as its `context`) as those contexts
# joined with `, `, which is how `check-governance.sh` words it in its own
# lines, and anything else as compact JSON, an empty list as `[]`. `missing`
# too when the entry is not `ok`, holds no difference and has no `live_id`:
# no live ruleset carries the name, or several do. The record has one entry
# for both, so the line names both states and both ways out, importing the
# file or deleting all but one. `not read` when the entry is not `ok`, has a
# `live_id` and holds no difference: the script found the ruleset and could
# not read its detail. `not read` too when the record has no entry of that
# name: the script could not read the list of rulesets. Both carry the reason
# that reporting's `not read` carries (each is one line, wrapped here):
#
#   ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds it as committed
#   missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds it with 3 differences:
#             enforcement: committed active, live disabled;
#             rules.pull_request.allowed_merge_methods: committed ["squash"],
#             live ["merge","squash"]; rules.required_signatures: committed
#             present, live absent; edit it at <web>/settings/rules
#   missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): GitHub holds none or several active rulesets
#             of this name; import the file or delete all but one at
#             <web>/settings/rules
#   not read  ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): scripts/check-governance.sh could not read
#             it without a token; run it for the cause
#
# The bypass list of each committed ruleset, one line directly after that
# ruleset's own: who may push past the ruleset, its `bypass_actors`. The
# governance script does not compare that list, since GitHub shows it to no
# reader without a token; so a ruleset's own line can be `ok` while the live
# ruleset lacks, say, the deploy key the committed one lets through. The
# command therefore reads the ruleset once more, `rulesets/<id>` with the
# token, by the id the record names for it, its entry's `live_id`, and never
# by an id the committed file holds: in a copy of a repository the files
# still hold the ids of the original. It is read wherever the record names
# the one live ruleset of the name, so also where the ruleset's own line is
# `missing` with differences. The line names the thing
# `bypass list of ruleset <name>` and, as what needs it, what the ruleset's
# own line names. Compared are the entries of the file's list and those of
# GitHub's, each by its `actor_type`, a text, its `actor_id`, a whole number
# or null, and its `bypass_mode`, a text, whatever the order of the entries;
# no other key of an entry is compared. `ok` when both lists hold the same
# entries, two empty lists too: a list that is there and empty was read.
# `missing` when both lists were taken and differ, an entry that stands twice
# in one and once in the other too: the line words both,
# `committed <list>, live <list>`, and ends with the place where a person
# edits the ruleset. A list is worded as its entries, each `<actor_type>`,
# then ` <actor_id>` where the id is not null, then ` (<bypass_mode>)`,
# joined with `, `; they stand sorted by `actor_type`, then by `actor_id`
# with null first and the ids as numbers, then by `bypass_mode`, whatever
# their order in the file or in the answer; an entry that stands twice is
# worded twice, and a list without an entry is `none`. In every other state
# the line is `not read`, with its reason and no place, never `ok` and never
# `missing`: no token is given, and the read is not sent; the read gives no
# awaited answer, or an answer whose list has not the awaited shape (see
# `not read`); GitHub answers 200 with a body that has no `bypass_actors`,
# which is how it answers a reader it does not show the list to, one without
# a token too: it withholds the list from this token, the line says so, also
# where the committed list is empty, and names no permission, since which
# right GitHub asks for the list is not measured; the file has no
# `bypass_actors`, so it holds no list to compare, or an entry of its list
# lacks one of the three or holds it as another kind, said as a file that has
# not the awaited shape, and in both no read is sent; the ruleset's own line
# is `not read`, and the bypass list's line carries that line's reason;
# GitHub holds none or several active rulesets of the name. For the last two
# no read is sent (each is one line, wrapped here):
#
#   ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): GitHub holds it as committed
#   missing   bypass list of ruleset status-data-writer
#             (.github/rulesets/status-data-writer.json; Req 9.8, register row
#             M15): committed DeployKey (always), live none; edit it at
#             <web>/settings/rules
#   missing   bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): committed RepositoryRole 5 (always),
#             live Integration 12345 (always), RepositoryRole 5 (always); edit
#             it at <web>/settings/rules
#   not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): no token given (GH_TOKEN or
#             GITHUB_TOKEN) and GitHub asks for one here
#   not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): GitHub answered without the bypass
#             list (no bypass_actors), so it withholds the list from this token
#   not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): the committed file holds no bypass
#             list (no bypass_actors), so none was read
#   not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): GitHub holds none or several active
#             rulesets of this name, so no bypass list was read
#   not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): scripts/check-governance.sh could not
#             read it without a token; run it for the cause
#
# Committed files that hold one `name`. The governance check keeps its
# committed files by name, so of several files with one name it compares one,
# and its record has one entry for them all, which does not say which file it
# speaks of. So the line of each such file is `not read`, whatever the record
# says of that name, never `ok` and never `missing`, and so is the line of
# its bypass list, with the same reason and without a read; the reason names
# the other files of that name by their paths under the root, in the order of
# the file names, joined with ` and `. This is a fact of the committed files,
# so it stands for those files also where no record can be read. The gap is
# the governance check's own, it compares one file for each name, and it is
# not closed here: the command only says that it did not learn what GitHub
# holds for these files (each is one line, wrapped here):
#
#   not read  ruleset main_sec (.github/rulesets/branch-rules.json; Req 9.8,
#             register row M15): .github/rulesets/main_sec.json holds the
#             same name, and the governance check compares one file for each
#             name
#   not read  ruleset status-data-writer (.github/rulesets/old-writer.json;
#             Req 9.8, register row M15): .github/rulesets/spare-writer.json
#             and .github/rulesets/status-data-writer.json hold the same
#             name, and the governance check compares one file for each name
#
# Then the live rulesets without a committed file, one `missing` line for
# each entry of the record's `live_only`, in the record's order, with its
# name and id and the two ways out. Such a ruleset has no line for a bypass
# list: no file is committed to hold it against. The governance script lists
# there what is active and targets branches, nothing else (one line, wrapped
# here):
#
#   missing   ruleset old (live, id 19534405; Req 9.8, register row M15):
#             .github/rulesets/ holds no file for it; commit its export or
#             delete it at <web>/settings/rules
#
# Where no ruleset file is committed and the governance script could not read
# GitHub's list of rulesets, no line says so. The record then holds an empty
# `rulesets` and an empty `live_only`, as it does where the list was read and
# names no active ruleset for branches, and the command cannot tell the two
# apart: a live ruleset without a committed file goes unnamed in that run,
# and the result does not show it.
#
# No record that can be read. The whole record is judged before any of its
# lines is printed. Where the script cannot be run or leaves no file, where
# the file is no JSON, and where it has another shape than the script writes,
# reporting, every committed ruleset and its bypass list are `not read` with
# a reason of their own, a file whose name another holds too keeping the
# reason above, no read for a bypass list is sent, and no line is printed for
# a live ruleset without a committed file. Another shape is a part the
# command takes that is absent or of another kind: `reporting.enabled`
# neither true, false nor null; `rulesets`, `live_only` or an entry's
# `differences` no list; an entry of one of those lists no object; a `name`
# or a difference's `path` no text; an `ok` neither true nor false; a
# `live_id` neither a whole number nor null; the `id` of a `live_only` entry
# no whole number. It is also the entry of a committed file, one whose name
# is its alone, in none of the four states above, as one that is `ok` without
# a `live_id` (one line, wrapped here):
#
#   not read  ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8,
#             register row M15): scripts/check-governance.sh left no record
#             that can be read; run it for the cause
#
# Public, only while `release.public` is true. The switch is asked of
# `release-policy.sh`, the script beside the command, once, as
# `release-policy.sh <root> public`; it prints `true` or `false`, and the
# command never reads the key from the policy file itself. The repository is
# the read sent anyway, without a token: `ok` when its `private` is false;
# `missing` when it is true, and `missing` when the read is answered 404,
# which is what GitHub answers without a token for a repository it does not
# show. Both end with the place where a person changes it. While the switch
# is `false` there is no line (each is one line, wrapped here):
#
#   ok        public (release.public: true; Req 2.21): the repository is public
#   missing   public (release.public: true; Req 2.21): GitHub says the
#             repository is private; change it at <web>/settings
#   missing   public (release.public: true; Req 2.21): GitHub shows no
#             repository <owner>/<repository> without a token, so it is
#             private or the name is wrong; change it at <web>/settings
#
# The read of the repository serves more than that line: each environment's
# rules need its default branch, issues its `has_issues`, the page's source
# its `has_pages`. When it gives no repository (a 404, any other answer than
# the awaited 200, or no answer; see `not read` below), those lines are
# `not read` with that read's reason, each in its own place, and neither a
# list of branches nor the page is read. Public is `not read` with them,
# except on the 404, which is its verdict; the other lines say on a 404 what
# public says, that GitHub shows no such repository without a token, in place
# of the status. An environment's own line and the lines of its secrets do
# not need this read and stay as they are. The line of the Dependabot alerts
# takes this read's status and no field: it decides what a 404 on the alerts
# read says (see there). Each line takes its own field of the answer, so a
# field that is off (see `not read`) hits the lines that take it and no other
# (one line, wrapped here):
#
#   not read  issues (Req 6.3: the rescan files each finding as an issue):
#             GitHub shows no repository <owner>/<repository> without a
#             token, so it is private or the name is wrong
#
# Issues, always, whatever the switches say, from `has_issues` of the same
# read of the repository: `ok` when it is true; `missing` when it is false,
# and then the line ends with the place where a person switches them on
# (each is one line, wrapped here):
#
#   ok        issues (Req 6.3: the rescan files each finding as an issue):
#             they are on
#   missing   issues (Req 6.3: the rescan files each finding as an issue):
#             they are off; switch them on at <web>/settings
#
# The page's source, only while `release.page` is true; the switch is asked
# of `release-policy.sh` as `public` is, as `release-policy.sh <root> page`.
# While it says `true`: when `has_pages` of the repository read is false
# there is no page, so the line is `missing`, ends with the place where a
# person sets it, and the page is not read. When it is true the page is
# read, with the token: `ok` when its `build_type` is `workflow`, which
# GitHub's settings call "GitHub Actions"; `missing` when it is `legacy`,
# a page built from a branch, and the line names the branch of the answer's
# `source` and ends with the same place. Any other `build_type` is an answer
# that has not the awaited shape (see `not read`). While the switch is
# `false` there is no line and no read (each is one line, wrapped here):
#
#   ok        the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub Actions
#   missing   the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub holds no page, asked is "GitHub Actions"; set it
#             at <web>/settings/pages
#   missing   the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub builds it from the branch gh-pages, asked is
#             "GitHub Actions"; set it at <web>/settings/pages
#
# Dependabot alerts, always, whatever the switches say: GitHub answers the
# read `vulnerability-alerts` with a status. `ok` is the status 204, which
# says they are on; `missing` is the status 404 for a repository GitHub shows
# to anyone (below), which says they are off, whatever its headers say, and
# then the line ends with the place where a person switches them on (each is
# one line, wrapped here):
#
#   ok        Dependabot alerts (Req 3.14): they are on
#   missing   Dependabot alerts (Req 3.14): they are off; switch them on at
#             <web>/settings/security_analysis
#
# GitHub answers that read with 404 also for a repository the token does not
# see. So a 404 here is `missing` only where the read of the repository, sent
# without a token, was answered 200: that repository GitHub shows to anyone,
# the token's holder too, so the 404 says the alerts are off. The status of
# that read alone is taken for this, nothing of its body. Where that read was
# answered 404, a 404 here is no verdict and the line is `not read`, with no
# place after it. Where that read gave no verdict of either kind (any other
# status, as a 500, no answer, or a rate limit that could not be waited out),
# a 404 here is no verdict either, in words of its own. A 204 is `ok`
# whatever the read of the repository said (each is one line, wrapped here):
#
#   not read  Dependabot alerts (Req 3.14): GitHub answered 404 for a
#             repository it does not show without a token: alerts are off,
#             or the token does not see the repository
#   not read  Dependabot alerts (Req 3.14): GitHub answered 404, and whether
#             it shows the repository without a token was not read: alerts
#             are off, or the token does not see the repository
#
# `not read`: a line is `ok` or `missing` only on an answer that says so.
# Otherwise every line a read serves is `not read`, in its own place, with
# the reason and no place after it, and the run goes on. This holds for
# every read the command sends: the reads with the token, an environment's
# list of branches, which serves its rules line, the read of the
# environments, which serves the lines of every environment, and the read of
# the repository, which serves each environment's rules, public, issues and
# the page's source. What the governance script reads has its two reasons
# with its lines above. The reasons of the command's own reads:
#
# - No token is given, GH_TOKEN and GITHUB_TOKEN both absent or empty: none
#   of the reads with the token is sent, and no request carries an
#   `Authorization` header.
# - GitHub answers with a status of the redirects' class, 300 to 399; a 301,
#   302, 303, 307 or 308 names another address in its `Location` header. No
#   redirect is followed, on no read, with or without the token: nothing is
#   sent to the address named, and the read is not sent again. The line says
#   `GitHub answered <status> and no redirect is followed`, whatever the
#   headers say, the permission header too, and nothing of the body's
#   `message` stands behind it. A 300, a 304, a 305 and such an answer
#   without `Location` are worded the same.
# - GitHub answers with any other status than awaited and the answer carries
#   `X-Accepted-GitHub-Permissions`: the status and the header's value as
#   answered. The status decides, never a header: the awaited answer is 200,
#   and for the alerts 204 or 404; GitHub sends that header on answers that
#   are fine too, so alone it says nothing.
# - GitHub answers with any other status than awaited without that header:
#   the status, and in parentheses the `message` of the body where the body
#   is a JSON object that holds one as a text; any other body gives the
#   status alone. On the two reads sent without a token, the repository and
#   the list of its environments, a 404 says in place of this that GitHub
#   shows no such repository without a token (see there).
# - No answer: the connection refused, closed or timed out, or a request
#   Python cannot build at all, as for a host it cannot encode
#   (`https://a..b`). Python's text of the error stands in parentheses. The
#   read is not sent again.
# - GitHub answers with the awaited status and the answer does not hold what
#   a line takes from it: `GitHub's answer has not the awaited shape (...)`.
#   In the parentheses: `the body is no JSON`; `the body is no JSON object`
#   or `the body is no JSON list` where it parses and is the other kind;
#   `<path> is absent`, the whole path the line takes, as in the answer:
#   `secrets`, `source.branch`, in a list `secrets[0].name`, in an answer
#   that is itself a list `[0].read_only`; `<path> is <value>`, the value as
#   compact JSON, where it is of another kind than awaited or none of the
#   awaited values: `has_issues is null`, `build_type is "static"`. Only the
#   lines that take that part of the answer are hit.
#
# (each is one line, wrapped here)
#
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): no token given
#             (GH_TOKEN or GITHUB_TOKEN) and GitHub asks for one here
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): GitHub answered 301
#             and no redirect is followed
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): GitHub answered 403
#             and asks for the permission secrets=read
#   not read  deploy keys (ruleset status-data-writer; Req 6.71, register row
#             M36): GitHub answered 500 (Server Error)
#   not read  the page's source (release.page: true; Req 6.61, register row
#             M23): GitHub answered 502
#   not read  secret RENOVATE_TOKEN (renovate.yml): no answer from GitHub
#             (<urlopen error [Errno 111] Connection refused>)
#   not read  issues (Req 6.3: the rescan files each finding as an issue):
#             GitHub's answer has not the awaited shape (has_issues is null)
#
# The closing line, last: the lines above it counted by their state. A run
# that an error of the command's own ends (see below, after the results) has
# no closing line:
#
#   preflight: 16 ok, 0 missing, 0 not read
#
# The rate limit on the command's own reads, as the governance script does
# it for its reads: an answer 403 or 429 that says `x-ratelimit-remaining: 0`
# or carries a `retry-after` header is no verdict and no refusal. The
# command writes one line to standard error, runs the external command
# `sleep` with those seconds, and sends the same read again, with the token
# where the first went with one; that answer counts. The seconds are those
# of `retry-after` plus 5 where the answer has one, else `x-ratelimit-reset`
# less the clock's seconds, plus 5. It is judged after the status, so a 200
# that says `x-ratelimit-remaining: 0` is taken as it is, and before the
# permission header. Nothing of the wait reaches standard output (one line,
# wrapped here):
#
#   preflight: repos/<owner>/<repository>/actions/secrets?per_page=100:
#   GitHub's rate limit is spent, waiting 45 seconds for its reset
#
# A read is waited for at most twice, each read on its own count, and only
# while the wait lies inside the bound, the whole seconds of
# DHC_GOVERNANCE_MAX_WAIT (default 3900), which is the governance script's
# bound for its reads too; a wait of exactly the bound is made. Where the
# limit cannot be waited out, the lines that read serves are `not read` and
# name the cause, no line goes to standard error for it, and the read is not
# sent again. The causes, the seconds with their 5 in them:
#
#   GitHub's rate limit is spent, its reset 5005 seconds away, beyond the
#   bound of 3900 seconds
#   GitHub's rate limit is spent and the answer names no reset
#   GitHub's rate limit is still spent after two waits
#   GitHub's rate limit is spent and the wait for its reset failed (sleep
#   ended with 3)
#
# The second is an answer without `x-ratelimit-reset`, or whose reset or
# `retry-after` is no whole number. The last is `sleep` ending with a status
# other than 0, or not to be run at all, and then Python's text of the error
# stands in the parentheses; the wait's line is on standard error by then.
# A later spent answer of the same read is judged as the first.
#
# Results: 0 when every line is `ok`, 1 when at least one is `missing`, 2
# when none is `missing` and at least one is `not read`, 3 when there is no
# verdict: the command could not start, or it stopped on an error of its own
# (both below). No answer GitHub gives to a read, whatever its status and its
# shape, no read left without an answer, and nothing the governance script
# does or leaves as its record ends the run or drops a line: every thing
# judged from them has its one line.
#
# The command cannot start: where it is not told a repository it can ask for,
# or cannot take from its own files what it would ask about, it gives no
# verdict. It writes one line to standard error, control characters and lone
# surrogates printed as in the lines above, nothing to standard output, and
# ends with 3. All of it is judged before the first request is sent and
# before `check-governance.sh` is started, in this order, and the first state
# that holds ends the run:
#
# - Python's `yaml` module (PyYAML) is not there for `python3`: the policy
#   file cannot be read without it. Only the module's own absence is this
#   state; any other error while it is imported is an error of the command's
#   own (below).
# - The arguments are not one or two: the usage line.
# - The name is no `<owner>/<repository>`: exactly one slash, both parts of
#   the letters a to z in either case, digits, `.`, `_` and `-`, neither
#   empty.
# - DHC_GOVERNANCE_MAX_WAIT is no whole number of seconds: digits alone; a
#   sign, a point or a word makes it none.
# - DHC_GITHUB_API is neither `https://` with something behind it nor
#   `http://127.0.0.1` or `http://localhost`, each with or without `:<port>`
#   and with nothing behind that, capitals read as small letters. Over plain
#   http the token would travel unprotected, and a proxy the environment
#   names would get it.
# - No policy file: `<root>/catalogue-policy.yaml` is not there, which is
#   also so where the root is itself a file.
# - The policy file is there and cannot be read: the system does not let the
#   command open or read it, as a folder of that name or a file without the
#   permission to read. The line names the file and gives the system's own
#   reason between brackets, as `Is a directory`, and nothing else of the
#   error: no number and no path a second time.
# - The policy file has not the awaited shape, said as for an answer (see
#   `not read`): `it is no YAML`, `it is no YAML object`, or the path and
#   what is off there. Taken are `workflows`, an object by file name, each
#   entry an object; of a workflow its `secrets`, a list of texts, and its
#   `jobs`, an object by job name, each entry an object; of a job its
#   `environment`, a text that is neither `.` nor `..`, which no encoding
#   lets stand in a path as that environment, and where it has one its
#   `secrets`, a list of texts. `secrets`, `jobs` and `environment` may be
#   absent. A value JSON has no word for is named by its kind, as
#   `"date 2024-01-01"`, and so is a key that is such a value, as in
#   `{"date 2024-01-01":"x"}` for a key written `2024-01-01`; a key that is a
#   number, true, false or null stands as JSON words it. A value that cannot
#   be put into words at all is said to be one, behind its path.
# - A switch: `release-policy.sh` cannot be run or prints neither `true` nor
#   `false`; `release.public` is asked first, then `release.page`, both after
#   the policy file is taken. The script's own line on its standard error is
#   not passed on.
# - A committed ruleset file cannot be read: said in the same words, the file
#   named by its path under the root. A link among those files that points
#   nowhere is such a file, with the reason `No such file or directory`. The
#   files are taken in the order of their names, and the first that cannot be
#   read or has not the awaited shape ends the run.
# - A committed ruleset file has not the awaited shape, the file named by its
#   path under the root: `it is no JSON`, `it is no JSON object`, or the path
#   and what is off there. Taken are `name`, a text, and `bypass_actors`,
#   which may be absent: a list of objects, each with an `actor_type` that is
#   a text.
# - The token holds a character no token holds: any outside U+0021 to U+007E,
#   as a carriage return that a file with Windows line ends left at its end,
#   a line feed, a space, a tab or a letter outside ASCII. Python refuses
#   such a text as the value of a header, and its error names the value.
#   Judged is the variable the token is taken from alone, GH_TOKEN where it
#   is not empty, else GITHUB_TOKEN: the other is not looked at, and a
#   GH_TOKEN that cannot be sent does not fall back to it. The line names
#   that variable and nothing of its value, no piece of it, not its length
#   and not the character's place. No token at all still starts.
#
# (each is one line, wrapped here)
#
#   preflight: Python's yaml module (PyYAML) is not installed for python3, and
#   the policy file cannot be read without it; install it, for example with
#   pip install pyyaml
#   preflight: usage: preflight.sh <owner>/<repository> [root]
#   preflight: 'acme/my cat' is no <owner>/<repository>
#   preflight: DHC_GOVERNANCE_MAX_WAIT is 'soon', which is no whole number of
#   seconds
#   preflight: DHC_GITHUB_API is 'http://example.invalid', which is neither
#   https nor this machine, so the token would travel unprotected
#   preflight: no policy file at <root>/catalogue-policy.yaml
#   preflight: <root>/catalogue-policy.yaml cannot be read (Is a directory)
#   preflight: <root>/catalogue-policy.yaml has not the awaited shape
#   (workflows.rescan.yml.jobs.page.environment is 5)
#   preflight: scripts/release-policy.sh says neither true nor false for
#   release.public; run it for the cause
#   preflight: .github/rulesets/main_sec.json cannot be read (Permission
#   denied)
#   preflight: .github/rulesets/main_sec.json has not the awaited shape (name
#   is absent)
#   preflight: the token in GH_TOKEN holds a character no token holds (a line
#   end, a space or a character outside ASCII), so nothing was sent; give it
#   as one line of plain characters
#
# An error of the command's own. A Python error that is caught nowhere ends
# the run in one place, the last resort of the whole Python part: one line on
# standard error with the error's kind, its class name alone, and the line
# where it arose, counted from the first line of the Python part, the
# innermost one of that part; the result is 3. No traceback is printed and
# nothing of the error's text: it could hold the token or what a proxy
# setting holds. Lines already printed stay printed and no closing line
# follows, so none of them is a verdict. An interrupt by the person stays an
# interrupt, ended as Python ends on one. Known ways in: a proxy setting
# `urllib` cannot use, as `https_proxy=http:/x`, and a declared environment
# whose name is one half of a surrogate pair where GitHub's answer holds the
# same name. Where a stream is closed nothing is said on it; and where the
# reader of standard output is gone before a run without an error writes its
# lines, Python itself ends the run, with its `BrokenPipeError` message and
# the result 120 (one line, wrapped here):
#
#   preflight: stopped by an error of its own (ValueError, line 204 of its
#   Python part); its text is withheld, since it could hold the token, and no
#   line above is a verdict
#
# The reads, under `repos/<owner>/<repository>`, each sent once, and once
# more where the rate limit was waited out: `actions/secrets?per_page=100`,
# the repository itself (its `default_branch`, `private`, `has_issues` and
# `has_pages`), `environments?per_page=100`, for each environment GitHub
# holds with a list of branches of its own
# `environments/<name>/deployment-branch-policies?per_page=100`, for each
# environment GitHub holds with a declared secret
# `environments/<name>/secrets?per_page=100`, when a committed ruleset lets a
# deploy key through `keys?per_page=100`, for each committed ruleset the
# governance script's record names one live ruleset for `rulesets/<id>`,
# while `release.page` is true and the repository has a page `pages`, and
# `vulnerability-alerts`. Of a list the first 100 entries are read. An
# environment's name stands in its two paths as GitHub holds it and
# percent-encoded, once: every character outside letters, digits, `-`, `.`,
# `_` and `~` as its UTF-8 bytes in `%XX`. So `status/data` is asked as
# `status%2Fdata`, and a space, a `?`, a `#` or a `%` in a name stays part of
# the name; the lines print the name as declared. Each read is a GET with
# `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28`
# and `User-Agent: dhc-pipeline preflight`. GitHub shows the names of
# secrets, the repository's and an environment's, the deploy keys, a
# ruleset's bypass list, the page and whether Dependabot alerts are on to no
# reader without a token, so those reads carry the token as
# `Authorization: Bearer <token>` and are not sent without one. The token is
# that of GH_TOKEN; where that name is absent or empty it is that of
# GITHUB_TOKEN, and where both are set GH_TOKEN wins and the other's text
# goes on no request. The others it answers to anyone for a public
# repository, so they carry none, whether or not the run has one. The token
# is never printed. GitHub shows names and never values, so the command
# cannot say whether a credential works.
#
# What stands against the token reaching another address. No answer decides
# where a request goes: all requests are sent in one place, through one
# opener that hands every answer back as it is, whatever its status, each to
# the address DHC_GITHUB_API names, on a path the command builds itself.
# Python's `urllib` would otherwise act on a redirect by sending the request
# again, its `Authorization` header with it, to the address in `Location`;
# here nothing of `urllib` acts on a status, and the status is judged by the
# command (see `not read`). A proxy the environment names (`http_proxy`,
# `https_proxy`) is still used as `urllib` uses one. Plain http is taken for
# this machine alone (see where the command cannot start), and there too the
# requests go to a proxy named for http, the token on them. The governance
# script sends its own reads, all without a token; its header says which. It
# follows a redirect on those reads: that is that script's own, and no token
# goes along, for both scripts are run with the command's environment less
# GH_TOKEN and GITHUB_TOKEN. They get no token, so the reads they send stay
# without one, whatever such a script does one day with a token it finds.
# `release-policy.sh` sends no request: it reads the policy file.
#
# Nothing in the folder the command is called from is run. Python looks a
# module up first in the folder it is started from where its program comes on
# standard input, and so come the Python part of this command and those of
# the two scripts beside it: a `json.py` lying in that folder would be run in
# the module's place, in the command's own part with the token in its
# environment. The command takes that folder off its module search path
# before it imports anything but `sys`, which is part of the interpreter and
# looked up in no folder. `release-policy.sh` and `check-governance.sh` it
# starts from `/`, the root folder, where only the system's owner can put a
# file; its own `scripts/` directory is not taken, since Python files of the
# repository lie there and one named as a module would be imported. Each path
# it hands them is made absolute first, the caller's folder put in front and
# nothing of the path resolved, so it names the same file from there. A
# relative path in a setting of the environment that the scripts read, as
# `SSL_CERT_FILE`, a relative entry of `PATH` too, is read by them from `/`.
# What stays open: called directly, the two scripts look modules up in the
# folder they are called from. And a `PYTHONPATH` in the caller's environment
# is read by Python itself, before the first line of the command's Python
# part runs: an entry of it that is empty or relative names the folder Python
# is started in, and the command does not undo that.
#
# Seam for the tests: DHC_GITHUB_API (default https://api.github.com); which
# addresses are taken is said where the command cannot start. The scripts get
# the rest of the environment as it is, so the same address reaches the
# governance script, and so does DHC_GOVERNANCE_MAX_WAIT.
set -uo pipefail
API="${DHC_GITHUB_API:-https://api.github.com}"
MAX_WAIT="${DHC_GOVERNANCE_MAX_WAIT:-3900}"
HERE="$(cd "$(dirname "$0")" && pwd)"
SITS_IN="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$API" "$HERE" "$MAX_WAIT" "$SITS_IN" "$@" <<'PY'
import sys
# Nothing in the folder the command is called from is imported. Python puts
# that folder on its module search path, first and as the empty text, where
# its program comes on standard input, as this part does. It is taken off
# before anything but `sys` is imported, and `sys` is part of the interpreter
# itself: Python looks it up in no folder.
sys.path[:] = [folder for folder in sys.path if folder != ""]
import collections, functools, glob, http.client, json, os, re, subprocess, tempfile, time, traceback
import urllib.parse, urllib.request

def last_resort(kind, error, trace):
    """The one last resort of the whole Python part, for an error that is
    caught nowhere: one line on standard error with the error's kind and the
    line of this part where it arose, the innermost one, and the result 3.
    No traceback and nothing of the error's text: it could hold the token or
    what a proxy setting holds. The lines printed so far stay printed, and no
    closing line follows. An interrupt by the person stays an interrupt, as
    Python ends on one."""
    if issubclass(kind, KeyboardInterrupt):
        return sys.__excepthook__(kind, error, trace)
    here_at = [number for frame, number in traceback.walk_tb(trace) if frame.f_code.co_filename == "<stdin>"]
    said = (f"preflight: stopped by an error of its own ({kind.__name__}, line {here_at[-1] if here_at else 0} of its "
            "Python part); its text is withheld, since it could hold the token, and no line above is a verdict\n")
    # First what standard output still holds, then the line. A stream that is
    # closed takes nothing, and this function must not fail over it: Python
    # would print the error it was called for, text and all.
    for stream, text in ((sys.stdout, ""), (sys.stderr, said)):
        try:
            stream.write(text)
            stream.flush()
        except Exception:
            pass
    os._exit(3)

sys.excepthook = last_resort

# The address, the bound, the repository the command sits in and the
# command's arguments as given; whether the command can start with them is
# judged further down, before anything is sent.
api, here, bound, sits_in, *arguments = sys.argv[1:]
states = []  # the state of every line printed, in order
# The environment of the scripts this command runs: its own, the token's two
# names taken out, so the reads they send stay without one. It is a copy and
# never one built anew: everything else must reach them, DHC_GITHUB_API
# first of all, or the governance script would read from its default address.
scripts_env = {k: v for k, v in os.environ.items() if k not in ("GH_TOKEN", "GITHUB_TOKEN")}
# The folder the two scripts beside this one are started in: the root folder,
# where only the system's owner can put a file (see `from_anywhere`).
scripts_folder = "/"

class Unread(Exception):
    """Why the lines an answer serves are not read; its text is the reason on
    those lines. It is raised in the one place that takes something out of an
    answer, class Part: with the read's own reason where the read gave no
    awaited answer, and with what is off where an awaited answer does not hold
    what is taken."""

UNPARSED = object()  # in place of what does not parse: an answer's body, a file

def kind_and_value(other):
    """The words for a value JSON has no word for, which a YAML file can
    hold: its kind and its value, as `date 2024-01-01`."""
    return f"{type(other).__name__} {other}"

def keys_worded(value):
    """`value` with every key JSON cannot word put into those words, in the
    objects and lists below it too. JSON words a key that is a text, a
    number, true, false or null itself; any other, as the date YAML reads
    from a key written `2024-01-01`, it refuses, the whole value with it."""
    if isinstance(value, dict):
        return {key if isinstance(key, (str, int, float, type(None))) else kind_and_value(key): keys_worded(inner)
                for key, inner in value.items()}
    if isinstance(value, (list, tuple)):
        return [keys_worded(inner) for inner in value]
    return value

class Part:
    """A part of an answer's body and its path in the answer, as `secrets[0]`;
    the body itself has the empty path. Whatever a line needs comes out of an
    answer through `field`, `entries` and `of`, which raise Unread and never
    hand back what is not there or is of another kind than awaited. A Part
    made with `unread` stands for a read that gave no awaited answer: taking
    anything out of it raises that reason."""

    def __init__(self, value=None, path="", unread=None, source="GitHub's answer", unparsed="the body is no JSON"):
        self.value, self.path, self.unread, self.source, self.unparsed = value, path, unread, source, unparsed

    def below(self, value, path):
        """A part of this one, of the same source."""
        return Part(value, path, source=self.source, unparsed=self.unparsed)

    def off(self, what=None):
        """Unread, for a source that has not the awaited shape: `what`, or
        without it this part's path and its value as compact JSON. A YAML
        file can hold what JSON has no word for: a date, say, is named by its
        kind, where it is a value and where it is a key, and a value that
        holds itself, built with an anchor, as such. Whatever else stands in
        the way of wording a value, the line still names the path: this must
        never end in an error of the command's own."""
        if what is None:
            try:
                value = json.dumps(keys_worded(self.value), separators=(",", ":"), default=kind_and_value)
            except (ValueError, RecursionError):
                value = "a value that holds itself"
            except Exception:
                value = "a value that cannot be put into words"
            what = f"{self.path} is {value}"
        return Unread(f"{self.source} has not the awaited shape ({what})")

    def held(self, kind, called):
        """This part's value, which is awaited to be a JSON object (dict) or a
        JSON list."""
        if self.unread:
            raise Unread(self.unread)
        if self.value is UNPARSED:
            raise self.off(self.unparsed)
        if type(self.value) is not kind:
            raise self.off(None if self.path else f"{self.unparsed} {called}")
        return self.value

    def field(self, names):
        """The part some names below this one, as `source.branch`. Where a
        name on the way is absent, the whole path is said to be."""
        whole = f"{self.path}.{names}" if self.path else names
        part = self
        for name in names.split("."):
            value = part.held(dict, "object")
            if name not in value:
                raise self.off(f"{whole} is absent")
            part = part.below(value[name], f"{part.path}.{name}" if part.path else name)
        return part

    def entries(self):
        """The parts of this one, which is awaited to be a list."""
        return [self.below(value, f"{self.path}[{i}]") for i, value in enumerate(self.held(list, "list"))]

    def items(self):
        """The names in this one, which is awaited to be an object, each with
        its part. A name with a dot in it, as a workflow's file name, is one
        name here. A name that is no text, which YAML can hold, is off, said
        behind this part's path; a file itself, which has none, is asked for
        its names only where it is JSON, and JSON holds no such name."""
        named = []
        for name, value in self.held(dict, "object").items():
            if type(name) is not str:
                raise self.off(f"{self.path} holds the name {name!r}, which is no text")
            named.append((name, self.below(value, f"{self.path}.{name}" if self.path else name)))
        return named

    def of(self, *awaited):
        """This part's value, where it is of an awaited kind (a type, exactly:
        true is no number) or is itself one of the awaited values."""
        for a in awaited:
            if type(self.value) is a or (type(self.value) is type(a) and self.value == a):
                return self.value
        raise self.off()

def taken(take):
    """What `take` takes out of answers, and None; or None and why it is not
    read."""
    try:
        return take(), None
    except Unread as why:
        return None, str(why)

def parsed(answer):
    """The body of an answer as JSON, or UNPARSED where it does not parse; a
    body that is not there does not."""
    try:
        return json.load(answer)
    except (ValueError, RecursionError):
        return UNPARSED

class AsAnswered(urllib.request.HTTPErrorProcessor):
    """In place of urllib's own processor of answers. That one passes every
    answer outside 2xx on to handlers, and one of them follows a redirect: it
    sends a new request, with the headers of the first, the token among them,
    to the address the answer names. This one hands every answer back as it
    is, whatever its status: no handler acts on any, nothing is sent to an
    address an answer names, and the status is judged in ask()."""

    def http_response(self, request, response):
        return response

    https_response = http_response

# The one opener of the command: read() is the only place that sends a
# request, and it sends through this one.
opener = urllib.request.build_opener(AsAnswered())

def read(path, token=None):
    """One read: the answer's status, its headers and its body parsed, UNPARSED
    where it does not parse, whatever the status: the opener hands every
    answer back as it is and follows no redirect. A token goes along only
    where one is handed in."""
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "dhc-pipeline preflight",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(f"{api}/{path}", headers=headers)
    with opener.open(req, timeout=60) as r:
        return r.status, r.headers, parsed(r)

def spent(status, headers):
    """Whether an answer says GitHub's rate limit is spent: a 403 or 429 with
    `x-ratelimit-remaining: 0` or a `retry-after` header, as
    check-governance.sh takes it."""
    return status in (403, 429) and (headers.get("x-ratelimit-remaining") == "0" or bool(headers.get("retry-after")))

def wait_named(headers):
    """The seconds a spent answer asks to wait: those of `retry-after`, which
    wins, or the reset less the clock's seconds, plus 5. None where it names
    none: no reset, or one that is no whole number."""
    try:
        if headers.get("retry-after"):
            return int(headers["retry-after"]) + 5
        return max(0, int(headers.get("x-ratelimit-reset")) - int(time.time())) + 5
    except (TypeError, ValueError):
        return None

def ask(path, awaited, token=None):
    """One read and what it gave: the answer's status, None where no answer
    came, and a Part to take from. For an awaited answer that is its body;
    where GitHub answered otherwise or not at all, the Part holds why the
    lines this read serves are not read. The status decides first: the
    permission header alone says nothing, answers that are fine carry it too,
    and the shape of a body is judged only behind an awaited status. A status
    of the redirects' class, 300 to 399, is a failed read with words of its
    own, before the permission header and without the body's message. An
    answer that says the rate limit is spent is waited out before the
    permission header is looked at: a line on standard error, the external
    command `sleep`, the same read again, and that answer counts. A read is
    waited for at most twice and only inside the bound; where the limit
    cannot be waited out, the cause is the reason and the read is not sent
    again."""
    for waited in range(3):
        try:
            status, headers, body = read(path, token)
        except (OSError, http.client.HTTPException, UnicodeError) as e:
            # No answer: the connection refused, closed or timed out, or a
            # request Python cannot build, as for a host it cannot encode.
            return None, Part(unread=f"no answer from GitHub ({e})")
        if not spent(status, headers):
            break
        seconds = wait_named(headers)
        if seconds is None:
            return status, Part(unread="GitHub's rate limit is spent and the answer names no reset")
        if seconds > max_wait:
            return status, Part(unread=f"GitHub's rate limit is spent, its reset {seconds} seconds away, "
                                       f"beyond the bound of {max_wait} seconds")
        if waited == 2:
            return status, Part(unread="GitHub's rate limit is still spent after two waits")
        print(f"preflight: {path}: GitHub's rate limit is spent, waiting {seconds} seconds for its reset",
              file=sys.stderr, flush=True)
        try:
            ended = subprocess.run(["sleep", str(seconds)], env=scripts_env, stdin=subprocess.DEVNULL).returncode
            failed = f"sleep ended with {ended}" if ended else None
        except OSError as e:
            failed = str(e)
        if failed:
            return status, Part(unread=f"GitHub's rate limit is spent and the wait for its reset failed ({failed})")
    if status in awaited:
        return status, Part(body)
    if 300 <= status < 400:
        return status, Part(unread=f"GitHub answered {status} and no redirect is followed")
    permission = headers.get("X-Accepted-GitHub-Permissions")
    if permission:
        return status, Part(unread=f"GitHub answered {status} and asks for the permission {permission}")
    # The message only from a body that is a JSON object and holds one as a
    # text; any other body gives the status alone.
    message = body.get("message") if isinstance(body, dict) else None
    if isinstance(message, str):
        return status, Part(unread=f"GitHub answered {status} ({message})")
    return status, Part(unread=f"GitHub answered {status}")

def ask_as_anyone(path):
    """One of the two reads that go without a token, the repository and the
    list of its environments, as `ask` hands it back. GitHub answers them
    with a 404 for a repository it does not show, a private one or a name
    that is wrong, so on a 404 the reason says that in plain words."""
    status, part = ask(path, (200,))
    return status, Part(unread=not_shown) if status == 404 else part

def read_with_token(path, awaited):
    """One read with the token, in the one place that sends such a read, and
    what it gave, as `ask` hands it back. The token is taken once, where the
    command starts; where there is none, no request is sent."""
    if not token:
        return None, Part(unread="no token given (GH_TOKEN or GITHUB_TOKEN) and GitHub asks for one here")
    return ask(path, awaited, token)

def get_with_token(path):
    """One read with the token whose awaited answer is a 200: the Part to take
    from."""
    return read_with_token(path, (200,))[1]

def printable(text):
    """A text as the command prints it: every control character in it as one
    space, so no text from an answer, from a file or from an argument ends a
    line early and starts its own; a lone surrogate, which no output can hold,
    as one `?`."""
    return "".join(" " if ord(c) < 0x20 or ord(c) in (0x7F, 0x85, 0x2028, 0x2029)
                   else "?" if 0xD800 <= ord(c) <= 0xDFFF else c for c in text)

def cannot_start(why):
    """Ends the run where the command cannot start, in this one place: one
    line on standard error, nothing on standard output, the result 3. It is
    called before anything is sent and before any line is printed."""
    print(f"preflight: {printable(why)}", file=sys.stderr)
    sys.exit(3)

def line(state, thing, needs, holds, place=None):
    """One line; a missing thing's ends with the place where a person sets it."""
    states.append(state)
    print(printable(f"{state:<8}  {thing} ({needs}): {holds}" + (f"; {place}" if place else "")))

def worded(value):
    """One side of a ruleset's difference: nothing there as absent, a text as it is, a list of
    required checks as their contexts (as check-governance.sh words it), the rest as compact JSON."""
    if value is None:
        return "absent"
    if isinstance(value, str):
        return value
    if isinstance(value, list) and value and all(isinstance(x, dict) and isinstance(x.get("context"), str) for x in value):
        return ", ".join(x["context"] for x in value)
    return json.dumps(value, separators=(",", ":"))

def from_anywhere(path):
    """A path as a script beside this one is handed it. Both scripts have a
    Python part that looks modules up in the folder it is started from, so
    they are started from `scripts_folder`, never from the folder the command
    is called from, and not from the command's own `scripts/` either, where
    Python files of the repository come to lie. A path written from the
    caller's folder gets that folder in front, and nothing of the path is
    resolved or shortened: it names the very file the command opens under
    `path`."""
    return path if os.path.isabs(path) else os.path.join(os.getcwd(), path)

def switch(name):
    """A release switch, true or false, as release-policy.sh beside this script
    prints it; the key is never read here. Where the script cannot be run or
    prints neither word, the command cannot start. The script's own line on
    its standard error is dropped: the command's line says to run it."""
    try:
        said = subprocess.run([os.path.join(here, "release-policy.sh"), from_anywhere(root), name],
                              env=scripts_env, cwd=scripts_folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL).stdout.strip()
    except OSError:
        said = None
    if said not in (b"true", b"false"):
        cannot_start(f"scripts/release-policy.sh says neither true nor false for release.{name}; run it for the cause")
    return said == b"true"

def in_path(name):
    """An environment's name as it stands in the path of a read: every
    character outside letters, digits, `-`, `.`, `_` and `~` as its UTF-8
    bytes in `%XX`. A slash, a `?`, a `#` or a `%` in it stays part of the
    name so, and the read asks about that environment and nothing else."""
    return urllib.parse.quote(name, safe="")

def folded(name):
    """The name of a secret or of an environment as it is compared: the
    letters A to Z as a to z, every other character as it is. GitHub takes
    these names without regard to case; what it does with letters outside
    ASCII is not known here, so none of them is folded: a wider folding could
    call a name held that GitHub keeps apart from the one declared."""
    return name.translate(str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz"))

def first_spelling(names, name):
    """The spelling under which `names` holds this name already, case aside,
    else the name itself: two declarations that differ in case alone are one
    thing, under the spelling that comes first."""
    return next((held for held in names if folded(held) == folded(name)), name)

def declared_in(policy):
    """What the command takes from the policy file: each secret of the
    repository with the workflows that declare it; each declared environment
    with the workflow and job that name it; and the secrets such a job
    declares, which are secrets of its environment (environment -> secret ->
    the jobs that declare it). `secrets`, `jobs` and a job's `environment`
    may be absent; what is there must be of its kind."""
    secrets, environments, environment_secrets = {}, {}, {}
    for file, workflow in policy.field("workflows").items():
        workflow = dict(workflow.items())
        if "secrets" in workflow:
            for secret in workflow["secrets"].entries():
                secrets.setdefault(first_spelling(secrets, secret.of(str)), []).append(file)
        if "jobs" in workflow:
            for job, entry in workflow["jobs"].items():
                entry = dict(entry.items())
                if "environment" in entry:
                    environment = entry["environment"].of(str)
                    if environment in (".", ".."):
                        # No encoding lets it stand in a path as that environment.
                        raise entry["environment"].off()
                    environment = first_spelling(environments, environment)
                    environments.setdefault(environment, []).append(f"{file} job {job}")
                    if "secrets" in entry:
                        its = environment_secrets.setdefault(environment, {})
                        for secret in entry["secrets"].entries():
                            its.setdefault(first_spelling(its, secret.of(str)), []).append(f"{file} job {job}")
    return secrets, environments, environment_secrets

def cannot_be_read(file, error):
    """The words for a file the system does not let the command open or
    read: the file as the command names it and the system's own reason, the
    error's `strerror`, as `Is a directory`. Never the error's whole text,
    which holds a number and the path once more."""
    return f"{file} cannot be read ({error.strerror})"

def ruleset_in(file):
    """What the command takes from a committed ruleset file: its path under
    the root, its `name`, whether it lets a deploy key through, which is a
    bypass actor of `actor_type` `DeployKey`, and its `bypass_actors` as a
    Part to hold GitHub's list against, None where the file has none: the
    key may be absent. A file that cannot be opened or read is Unread in the
    words for that, and nothing is said of its shape, which nobody saw."""
    path = os.path.relpath(file, root)
    try:
        with open(file) as f:
            content = parsed(f)
    except OSError as e:
        raise Unread(cannot_be_read(path, e))
    ruleset = Part(content, source=path, unparsed="it is no JSON")
    name = ruleset.field("name").of(str)
    actors = dict(ruleset.items()).get("bypass_actors")
    return path, name, actors is not None and "DeployKey" in [actor.field("actor_type").of(str)
                                                              for actor in actors.entries()], actors

# Whether the command can start, judged before anything is sent and before
# check-governance.sh is started, in this order: the arguments, the name, the
# bound, the address, the policy file, both switches, the committed rulesets.
# Before them all: the module the policy file is read with. Only its own
# absence is a state of its own; any other error while it is imported is
# the last resort's.
try:
    import yaml
except ModuleNotFoundError as absent:
    if absent.name != "yaml":
        raise
    cannot_start("Python's yaml module (PyYAML) is not installed for python3, and the policy file cannot be read "
                 "without it; install it, for example with pip install pyyaml")
if len(arguments) not in (1, 2):
    cannot_start("usage: preflight.sh <owner>/<repository> [root]")
repo = arguments[0]
root = arguments[1] if len(arguments) == 2 else sits_in  # no root given: the repository the command sits in
if not re.fullmatch(r"[A-Za-z0-9._-]+/[A-Za-z0-9._-]+", repo):
    cannot_start(f"'{repo}' is no <owner>/<repository>")
web = f"https://github.com/{repo}"
not_shown = f"GitHub shows no repository {repo} without a token, so it is private or the name is wrong"
if not re.fullmatch(r"[0-9]+", bound):
    cannot_start(f"DHC_GOVERNANCE_MAX_WAIT is '{bound}', which is no whole number of seconds")
max_wait = int(bound)  # the bound of one wait for the rate limit, in seconds
# The address: https, or plain http to this machine alone, by name or by
# number, with or without a port. Over plain http the token would travel
# unprotected, and a proxy the environment names would get it.
if not re.fullmatch(r"(?i)https://.+|http://(127\.0\.0\.1|localhost)(:[0-9]+)?", api):
    cannot_start(f"DHC_GITHUB_API is '{api}', which is neither https nor this machine, "
                 "so the token would travel unprotected")
policy_file = os.path.join(root, "catalogue-policy.yaml")
try:
    with open(policy_file) as f:
        policy = yaml.safe_load(f)
except (FileNotFoundError, NotADirectoryError):
    # It is not there: no file of that name, or the root is no folder.
    cannot_start(f"no policy file at {policy_file}")
except OSError as e:
    # It is there and the system does not let the command open or read it.
    cannot_start(cannot_be_read(policy_file, e))
except (yaml.YAMLError, ValueError, RecursionError):
    policy = UNPARSED
try:
    # declared: each secret of the repository, with the workflows that declare it.
    declared, environments, environment_secrets = declared_in(
        Part(policy, source=policy_file, unparsed="it is no YAML"))
    public, page = switch("public"), switch("page")
    # The committed rulesets, in the order of their file names: they say
    # whether a deploy key is let through, and each has a line further down.
    # The root's path is taken as it is written: `[`, `]`, `*` and `?` in it
    # are no pattern, only `*.json` is one.
    committed = [ruleset_in(file) for file in sorted(glob.glob(
        os.path.join(glob.escape(root), ".github", "rulesets", "*.json")))]
except Unread as why:
    cannot_start(str(why))
# The token, judged last: that of GH_TOKEN, and where that name is absent or
# empty that of GITHUB_TOKEN; both absent or empty is none. Only the variable
# taken is judged. Every character of a token lies in U+0021 to U+007E; one
# that holds another cannot go into a header, and what Python says of that
# holds the token, so the line names the variable and nothing of its value.
token_from = next((name for name in ("GH_TOKEN", "GITHUB_TOKEN") if os.environ.get(name)), None)
token = os.environ[token_from] if token_from else None
if token and not all(0x21 <= ord(c) <= 0x7E for c in token):
    cannot_start(f"the token in {token_from} holds a character no token holds (a line end, a space or a character "
                 "outside ASCII), so nothing was sent; give it as one line of plain characters")

def secret_names(under):
    """The names of the secrets GitHub holds under `actions`, the
    repository's own, or under an environment, each as it is compared, and
    None; or None and why they are not read. One read with the token."""
    answer = get_with_token(f"repos/{repo}/{under}/secrets?per_page=100")
    return taken(lambda: {folded(s.field("name").of(str)) for s in answer.field("secrets").entries()})

# Each secret of the repository: one read of the names GitHub holds.
held, unread = secret_names("actions")
for name, files in declared.items():
    thing, needs = f"secret {name}", ", ".join(files)
    if unread:
        line("not read", thing, needs, unread)
    elif folded(name) in held:
        line("ok", thing, needs, "GitHub holds it")
    else:
        line("missing", thing, needs, "GitHub holds no secret of this name",
             f"set it at {web}/settings/secrets/actions")

# The repository, read without a token: public, each environment's rules
# (the default branch), issues and the page's source need something from it.
# When it gives no repository its reason is theirs, and neither a list of
# branches nor the page is read; public alone has a verdict on a 404. Each
# line takes its own field, so a field that is off hits that line alone. The
# alerts line, last, takes this read's status: what a 404 there says.
shown, repository = ask_as_anyone(f"repos/{repo}")
# Which environments GitHub holds is known from one read. When it gives no
# verdict nothing is known about any of them: its reason is every
# environment's, on its own line, its rules line and the lines of its
# secrets, and nothing more is read for any of them. A 404 here is such a
# failed read, never an absence.
_, answer = ask_as_anyone(f"repos/{repo}/environments?per_page=100")
there, unknown = taken(lambda: {folded(held): (held, e) for e in answer.field("environments").entries()
                                for held in [e.field("name").of(str)]})
# What an environment GitHub does not hold gives: its own line, its rules
# line and the lines of its secrets all say this, and nothing is read for it.
absent = ("GitHub holds no environment of this name", f"create it at {web}/settings/environments")
for name, jobs in environments.items():
    thing, needs = f"environment {name}", ", ".join(jobs)
    rules, rows = f"rules of environment {name}", "register rows M23 and M36"
    if unknown:
        line("not read", thing, needs, unknown)
        line("not read", rules, rows, unknown)
    elif folded(name) in there:
        line("ok", thing, needs, "GitHub holds it")
        # Its rules: what it serves, compared with the default branch alone,
        # its reviewers and its wait timer. Its entry says every branch,
        # protected branches or a list of its own; that list is read only
        # where the entry names one, and after everything else is taken, so
        # nothing is read for rules that cannot be judged.
        try:
            default = repository.field("default_branch").of(str)
            held, entry = there[folded(name)]  # what is read for it is asked under the name as GitHub holds it
            branch_policy = entry.field("deployment_branch_policy")
            rule_list = entry.field("protection_rules").entries()
            reviewers = sum(len(rule.field("reviewers").entries()) for rule in rule_list
                            if rule.field("type").of(str) == "required_reviewers")
            minutes = sum(rule.field("wait_timer").of(int) for rule in rule_list
                          if rule.field("type").of(str) == "wait_timer")
            listed = None
            if branch_policy.value is None:
                serves = "every branch"
            elif branch_policy.field("protected_branches").of(bool):
                serves = "protected branches"
            else:
                # The list holds branches and tags alike, told apart by `type`
                # alone: `branch` or `tag`, and any other value there is off.
                # An entry without one is a branch.
                _, answer = ask(f"repos/{repo}/environments/{in_path(held)}/deployment-branch-policies?per_page=100",
                                (200,))
                listed = []
                for policy_entry in answer.field("branch_policies").entries():
                    branch = policy_entry.field("name").of(str)
                    tag = "type" in policy_entry.value and policy_entry.field("type").of("branch", "tag") == "tag"
                    listed.append(f"tag {branch}" if tag else branch)
                serves = " and ".join(listed) or "no branch"
        except Unread as why:
            # Something the rules need was not read, so they are not judged.
            line("not read", rules, rows, str(why))
            continue
        alone = listed == [default]
        holds = [f"it serves {default} alone" if alone else f"it serves {serves}"]
        if reviewers:
            holds.append(f"has {reviewers} reviewer{'s' if reviewers > 1 else ''}")
        if minutes:
            holds.append(f"has a wait timer of {minutes} minute{'s' if minutes > 1 else ''}")
        if alone and not reviewers and not minutes:
            line("ok", rules, rows, f"it serves {default} alone, without reviewers or a wait timer")
        else:
            line("missing", rules, rows,
                 f"{', '.join(holds)}, asked is {default} alone without reviewers or a wait timer",
                 f"change it at {web}/settings/environments")
    else:
        line("missing", thing, needs, *absent)
        line("missing", rules, rows, *absent)

# Each declared secret of an environment, after all environments: one read
# of the names per environment GitHub holds that has one declared.
for environment, secrets in environment_secrets.items():
    exists = not unknown and folded(environment) in there
    unread = unknown
    if exists:
        held = there[folded(environment)][0]  # asked under the name as GitHub holds it
        names, unread = secret_names(f"environments/{in_path(held)}")
    for secret, jobs in secrets.items():
        thing, needs = f"secret {secret} of environment {environment}", ", ".join(jobs)
        if unread:
            line("not read", thing, needs, unread)
        elif not exists:
            line("missing", thing, needs, *absent)
        elif folded(secret) in names:
            line("ok", thing, needs, "GitHub holds it")
        else:
            line("missing", thing, needs, "GitHub holds no secret of this name in that environment",
                 f"set it at {web}/settings/environments")

# The deploy keys, only when a committed ruleset lets a deploy key through:
# asked is exactly one key with write access.
through = list(dict.fromkeys(name for _, name, key, _ in committed if key))  # each name once
if through:
    answer = get_with_token(f"repos/{repo}/keys?per_page=100")
    writing, unread = taken(lambda: [key for key in answer.entries() if not key.field("read_only").of(bool)])
    thing, needs = "deploy keys", f"ruleset {', '.join(through)}; Req 6.71, register row M36"
    if unread:
        line("not read", thing, needs, unread)
    elif len(writing) == 1:
        line("ok", thing, needs, "GitHub holds one with write access")
    elif not writing:
        line("missing", thing, needs, "GitHub holds none with write access, asked is one",
             f"add it at {web}/settings/keys")
    else:
        line("missing", thing, needs, f"GitHub holds {len(writing)} with write access, asked is one",
             f"delete all but one at {web}/settings/keys")

# What the record of check-governance.sh, the script beside this one, gives:
# private vulnerability reporting, each committed ruleset and each live
# ruleset without a committed file. The script is run once. The record also
# names the live ruleset to read a committed ruleset's bypass list from,
# which the script does not compare: GitHub shows it only to a token.
BY_SCRIPT = "scripts/check-governance.sh could not read it without a token; run it for the cause"
NO_RECORD = "scripts/check-governance.sh left no record that can be read; run it for the cause"

def governance_record():
    """The record check-governance.sh writes, as a Part; one that is unread
    where the script cannot be run or leaves no file. Of the script's own
    lines, one on its standard output that starts with `::warning::` goes to
    standard error as it comes, while the script runs; the others are dropped,
    on both of its streams."""
    with tempfile.TemporaryDirectory() as tmp:
        record_file = os.path.join(tmp, "governance.json")
        try:
            script = subprocess.Popen([os.path.join(here, "check-governance.sh"),
                                       from_anywhere(os.path.join(root, ".github", "rulesets")), repo,
                                       from_anywhere(record_file)], env=scripts_env, cwd=scripts_folder,
                                      stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            return Part(unread=NO_RECORD)
        with script:
            for said in script.stdout:
                if said.startswith(b"::warning::"):
                    sys.stderr.buffer.write(said)
                    sys.stderr.buffer.flush()
        try:
            with open(record_file) as f:
                return Part(parsed(f))
        except OSError:
            return Part(unread=NO_RECORD)

reporting = ("private vulnerability reporting", "Req 9.2, register row M15")
# Each committed ruleset: its name, its thing, what needs it, why it is not
# read whatever the record says where other committed files hold its name
# too, and the bypass list its file holds. check-governance.sh keeps its
# committed files by name, so it compares one file for each name, and its
# record does not say which.
rulesets = []
for path, name, _, actors in committed:
    others = [other for other, twin, *_ in committed if twin == name and other != path]
    shared = (f"{' and '.join(others)} hold{'' if len(others) > 1 else 's'} the same name, "
              "and the governance check compares one file for each name") if others else None
    rulesets.append((name, f"ruleset {name}", f"{path}; Req 9.8, register row M15", shared, actors))

def bypass_entries(listed):
    """The entries of a bypass list, counted, each as its `actor_type`, a
    text, its `actor_id`, a whole number or null, and its `bypass_mode`, a
    text. No other key of an entry is compared, and the order of the entries
    says nothing."""
    return collections.Counter((entry.field("actor_type").of(str), entry.field("actor_id").of(int, None),
                                entry.field("bypass_mode").of(str)) for entry in listed.entries())

def bypass_worded(counted):
    """A bypass list in words: its entries sorted by `actor_type`, then by
    `actor_id` with null first and the ids as numbers, then by `bypass_mode`,
    each as `<actor_type>`, then ` <actor_id>` where it is not null, then
    ` (<bypass_mode>)`, joined with `, `. An entry that stands twice is
    worded twice, and a list without an entry is `none`."""
    entries = sorted(counted.elements(), key=lambda entry: (entry[0], entry[1] is not None, entry[1] or 0, entry[2]))
    return ", ".join(f"{kind}{'' if actor is None else f' {actor}'} ({mode})" for kind, actor, mode in entries) or "none"

def bypass_held(live_id):
    """The entries of the bypass list GitHub holds for the live ruleset of
    that id, read with the token. A 200 whose body is an object without
    `bypass_actors` is how GitHub answers a reader it does not show the list
    to, one without a token too: the list is withheld from this token, and
    that is the reason. No permission is named, since which right GitHub
    asks for the list is not measured. A key that is there with another
    value than a list is a shape, not a list withheld."""
    answer = get_with_token(f"repos/{repo}/rulesets/{live_id}")
    if "bypass_actors" not in answer.held(dict, "object"):
        raise Unread("GitHub answered without the bypass list (no bypass_actors), "
                     "so it withholds the list from this token")
    return bypass_entries(answer.field("bypass_actors"))

def bypass_line(thing, needs, actors, live_id):
    """The line of a committed ruleset's bypass list, as the arguments of
    `line`: the list its file holds against the list GitHub holds for the
    live ruleset of that id, which is the id the governance script's record
    names and never one from the committed file. The read goes with the
    token, once; GitHub answers the same path without one, as the governance
    script reads it, with no bypass list. The file's list is taken first, so
    nothing is read for a list that cannot be held against, as that of a
    file without `bypass_actors`. Only where both lists were taken is there a
    verdict: `ok` where they are equal, `missing` where they differ, with
    both in words and the place where a person edits the ruleset. Whatever
    else is `not read` with its reason."""
    if actors is None:
        return "not read", thing, needs, "the committed file holds no bypass list (no bypass_actors), so none was read"
    lists, unread = taken(lambda: (bypass_entries(actors), bypass_held(live_id)))
    if unread:
        return "not read", thing, needs, unread
    asked, held = lists
    if asked == held:
        return "ok", thing, needs, "GitHub holds it as committed"
    # Both lists were taken and they differ.
    return ("missing", thing, needs, f"committed {bypass_worded(asked)}, live {bypass_worded(held)}",
            f"edit it at {web}/settings/rules")

def governed(record):
    """The lines the record gives, each as the arguments of `line`. The whole
    record is judged here, before any of its lines is printed; Unread where it
    is not there or has not the shape the script writes. Directly after each
    committed ruleset's line stands the line of its bypass list. Where the
    record names the one live ruleset of that name, that line is still to be
    read, a call of `bypass_line` made when the line is printed, so no read
    goes out on a record that is then judged unreadable. Where it names
    none, no read is sent and the line is `not read`: with the reason of the
    ruleset's own line where that is not read."""
    lines = []
    enabled = record.field("reporting.enabled").of(bool, None)
    if enabled is True:
        lines.append(("ok", *reporting, "it is on"))
    elif enabled is False:
        lines.append(("missing", *reporting, "it is off", f"switch it on at {web}/settings/security_analysis"))
    else:
        # Null, the one value left of the three taken, as the script begins
        # its record: it could not read reporting.
        lines.append(("not read", *reporting, BY_SCRIPT))
    # Each committed ruleset: its entry in the record, by name.
    entries = {entry.field("name").of(str): entry for entry in record.field("rulesets").entries()}
    for name, thing, needs, shared, actors in rulesets:
        bypass = f"bypass list of {thing}"
        if shared:
            lines += [("not read", thing, needs, shared), ("not read", bypass, needs, shared)]
            continue
        if name not in entries:
            # The script could not read the list of rulesets.
            lines += [("not read", thing, needs, BY_SCRIPT), ("not read", bypass, needs, BY_SCRIPT)]
            continue
        entry = entries[name]
        ok = entry.field("ok").of(bool)
        live_id = entry.field("live_id").of(int, None)
        found = live_id is not None
        to_read = functools.partial(bypass_line, bypass, needs, actors, live_id)
        differences = [(d.field("path").of(str), d.field("committed").value, d.field("live").value)
                       for d in entry.field("differences").entries()]
        if ok and found and not differences:
            lines += [("ok", thing, needs, "GitHub holds it as committed"), to_read]
        elif not ok and found and differences:
            # The rules differ; the bypass list is read and judged all the same.
            count = len(differences)
            named = "; ".join(f"{path}: committed {worded(committed_value)}, live {worded(live_value)}"
                              for path, committed_value, live_value in differences)
            lines += [("missing", thing, needs,
                       f"GitHub holds it with {count} difference{'s' if count > 1 else ''}: {named}",
                       f"edit it at {web}/settings/rules"), to_read]
        elif not ok and not found and not differences:
            # No live ruleset carries the name, or several do: none was compared,
            # and there is no one ruleset to read a bypass list from.
            lines += [("missing", thing, needs, "GitHub holds none or several active rulesets of this name",
                       f"import the file or delete all but one at {web}/settings/rules"),
                      ("not read", bypass, needs,
                       "GitHub holds none or several active rulesets of this name, so no bypass list was read")]
        elif not ok and found and not differences:
            # The script found the ruleset and could not read its detail.
            lines += [("not read", thing, needs, BY_SCRIPT), ("not read", bypass, needs, BY_SCRIPT)]
        else:
            raise entry.off()  # none of the states the script writes
    # Each live ruleset the record lists as having no committed file.
    for live in record.field("live_only").entries():
        lines.append(("missing", f"ruleset {live.field('name').of(str)}",
                      f"live, id {live.field('id').of(int)}; Req 9.8, register row M15",
                      ".github/rulesets/ holds no file for it",
                      f"commit its export or delete it at {web}/settings/rules"))
    return lines

try:
    lines = governed(governance_record())
except Unread:
    lines = [("not read", *reporting, NO_RECORD)]
    for _, thing, needs, shared, _ in rulesets:
        lines += [("not read", thing, needs, shared or NO_RECORD),
                  ("not read", f"bypass list of {thing}", needs, shared or NO_RECORD)]
for args in lines:
    # A bypass list still to be read is read here, directly before its line.
    line(*(args() if callable(args) else args))

# Public, only while release.public is true; the repository is the read
# sent above without a token. A 404 is what GitHub answers there for a
# repository it does not show, so it is a verdict for this line alone.
if public:
    thing, needs = "public", "release.public: true; Req 2.21"
    private, unread = taken(lambda: repository.field("private").of(bool))
    if shown == 404:
        line("missing", thing, needs, not_shown, f"change it at {web}/settings")
    elif unread:
        line("not read", thing, needs, unread)
    elif private is False:
        line("ok", thing, needs, "the repository is public")
    else:  # true: it was taken as true or false, and false stands above
        line("missing", thing, needs, "GitHub says the repository is private", f"change it at {web}/settings")

# Issues, always, from the same read of the repository.
thing, needs = "issues", "Req 6.3: the rescan files each finding as an issue"
has_issues, unread = taken(lambda: repository.field("has_issues").of(bool))
if unread:
    line("not read", thing, needs, unread)
elif has_issues is True:
    line("ok", thing, needs, "they are on")
else:  # false: it was taken as true or false, and true stands above
    line("missing", thing, needs, "they are off", f"switch them on at {web}/settings")

# The page's source, only while release.page is true: asked is that GitHub
# builds the page from a workflow.
if page:
    thing, needs = "the page's source", "release.page: true; Req 6.61, register row M23"
    has_pages, unread = taken(lambda: repository.field("has_pages").of(bool))
    if unread:
        line("not read", thing, needs, unread)
    elif has_pages is False:
        # No page whose source could be asked: the page read is not sent.
        line("missing", thing, needs, 'GitHub holds no page, asked is "GitHub Actions"',
             f"set it at {web}/settings/pages")
    else:  # true: it was taken as true or false, and false stands above
        answer = get_with_token(f"repos/{repo}/pages")
        build, unread = taken(lambda: answer.field("build_type").of("workflow", "legacy"))
        if build == "legacy":
            # Built from a branch: the line names the branch of the answer.
            branch, unread = taken(lambda: answer.field("source.branch").of(str))
        if unread:
            line("not read", thing, needs, unread)
        elif build == "workflow":
            line("ok", thing, needs, "GitHub Actions")
        else:  # legacy: it was taken as one of the two, and workflow stands above
            line("missing", thing, needs, f'GitHub builds it from the branch {branch}, asked is "GitHub Actions"',
                 f"set it at {web}/settings/pages")

# Dependabot alerts, always: GitHub answers this read with a status, 204
# while they are on and 404 while they are off, whatever the headers say.
# Any other answer is not the awaited one. It answers 404 also for a
# repository the token does not see, so a 404 says they are off only where
# the repository read, sent above without a token, was answered 200: that
# repository GitHub shows to anyone. Its status alone is taken for that.
# Where it was a 404 too, or anything else, a 404 here is no verdict.
thing, needs = "Dependabot alerts", "Req 3.14"
status, answer = read_with_token(f"repos/{repo}/vulnerability-alerts", (204, 404))
if answer.unread:
    line("not read", thing, needs, answer.unread)
elif status == 204:
    line("ok", thing, needs, "they are on")
elif status == 404 and shown == 200:
    line("missing", thing, needs, "they are off", f"switch them on at {web}/settings/security_analysis")
elif status == 404 and shown == 404:
    line("not read", thing, needs,
         "GitHub answered 404 for a repository it does not show without a token: "
         "alerts are off, or the token does not see the repository")
else:  # a 404, the one awaited status left, where the repository read gave neither a 200 nor a 404
    line("not read", thing, needs,
         "GitHub answered 404, and whether it shows the repository without a token was not read: "
         "alerts are off, or the token does not see the repository")

# The closing line, last: the lines above it counted by their state.
print("preflight: " + ", ".join(f"{states.count(state)} {state}" for state in ("ok", "missing", "not read")))

sys.exit(1 if "missing" in states else 2 if "not read" in states else 0)
PY
