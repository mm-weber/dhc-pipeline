# GitHub's answers on file for `scripts/preflight_test.sh`

One JSON file per answer: `path` (under the API, without its query), `status`,
`headers` and `body`. A `body` of `null` is no body at all. The suite's
stand-in for GitHub serves them from a copy in its sandbox, so a case changes
its copy and never a file here.

- `<read>.anon.json` is the answer to a request without an `Authorization`
  header, `<read>.token.json` the answer to one that carries the token.
- Together the files are the suite's base state, "GitHub holds everything",
  for the repository `acme/cat`.
- A file with a third word in its name, `<read>.<anon|token>.<variant>.json`,
  is not loaded into the base state. A case puts it in the place of the base
  answer to that read with the suite's `variant`. The four files named
  `<read>.token.refused.json` are such answers, and so is
  `ruleset-status-data.token.third.json`.

The answers have two sources, and no third.

## Source 1: measured on 2026-12-28 against this repository

Read once without a token and once with the token `gh` uses in the
devcontainer; a ruleset's detail without a token alone. In every file:

- the owner and the repository are renamed to `acme/cat`, in the path and in
  every address inside the body;
- the status and the headers are as saved with the measurement
  (`content-type`, `x-ratelimit-limit`, `x-ratelimit-remaining`, and with the
  token `x-accepted-github-permissions`, which GitHub sent on answers of 200
  too; for a ruleset's detail `x-ratelimit-remaining` alone was saved);
- the body is cut to the fields the command reads plus a few neighbours.
  `node_id` is cut everywhere: it encodes the real repository's number and
  nothing reads it.

| File | Path under `repos/acme/cat` | Status | What was cut or changed |
| --- | --- | --- | --- |
| `repo.anon.json`, `repo.token.json` | (the repository itself) | 200 | 15 of the 84 fields kept, among them `private`, `has_issues`, `has_pages`, `default_branch`; `owner` cut to its `login`; of the 95 fields with the token the same 15 and `permissions` |
| `environments.anon.json`, `environments.token.json` | `environments` | 200 | both environments kept, `github-pages` and `status-data`; `node_id` cut |
| `env-pages-policies.anon.json`, `env-pages-policies.token.json` | `environments/github-pages/deployment-branch-policies` | 200 | `node_id` cut |
| `env-status-policies.anon.json`, `env-status-policies.token.json` | `environments/status-data/deployment-branch-policies` | 200 | `node_id` cut |
| `reporting.anon.json`, `reporting.token.json` | `private-vulnerability-reporting` | 200 | nothing |
| `rulesets.anon.json`, `rulesets.token.json` | `rulesets` | 200 | two of the three entries kept, `main_sec` and `status-data-writer`, the two rulesets the sandbox commits; a third would be a live ruleset without a committed file; `node_id` cut |
| `ruleset-main_sec.anon.json` | `rulesets/20716271` | 200 | `node_id` cut and nothing else: `scripts/check-governance.sh` compares all of `conditions` and `rules`, so all seven rules and all seven required checks stay |
| `ruleset-status-data-writer.anon.json` | `rulesets/30314617` | 200 | `node_id` cut and nothing else |
| `pages.token.json` | `pages` | 200 | nothing but the rename |
| `pages.anon.json` | `pages` | 404 | nothing: without a token GitHub shows no page |
| `secrets.anon.json` | `actions/secrets` | 401 | nothing: the refusal without a token |
| `env-status-secrets.anon.json` | `environments/status-data/secrets` | 401 | nothing: the refusal without a token |
| `keys.anon.json` | `keys` | 401 | nothing: the refusal without a token |
| `alerts.anon.json` | `vulnerability-alerts` | 401 | nothing: the refusal without a token |
| `secrets.token.refused.json` | `actions/secrets` | 403 | nothing but the rename: the refusal of the token `gh` uses, with `x-accepted-github-permissions: secrets=read` |
| `env-status-secrets.token.refused.json` | `environments/status-data/secrets` | 403 | nothing but the rename: the same refusal, with `environments=read` |
| `keys.token.refused.json` | `keys` | 403 | nothing but the rename: the same refusal, with `administration=read` |
| `alerts.token.refused.json` | `vulnerability-alerts` | 403 | nothing but the rename: the same refusal, with `administration=read` |

The four refusals carry one body, `message` "Resource not accessible by
personal access token" with the documentation address of their read and
`status` "403", and `x-ratelimit-remaining` far above 0: they are refusals
of a permission, not a spent rate limit. They are the state measured against
the real repository, all four at once, and no part of the base state.

A ruleset's detail without a token carries no `bypass_actors`, as measured:
GitHub withholds it from a read without a token. The two rulesets the suite
commits in its sandbox are this repository's own files of these names, the
source renamed; their `conditions` and `rules` equal the two details here,
which is what the base state says: GitHub holds them as committed.

### Measured on 2026-12-30 by the orchestrator, with the token

The detail of each of this repository's three rulesets, read once more, this
time with a token (2026-12-30T09:17:44Z). GitHub answered each with 200.
Renamed as above, and:

- of the headers one is kept, `x-accepted-github-permissions`
  (`metadata=read; rulesets=read`). Every other is left out; one of them
  names when the token ends.
- the body is whole but for `node_id`.

| File | Path under `repos/acme/cat` | Status | `bypass_actors` as measured |
| --- | --- | --- | --- |
| `ruleset-main_sec.token.json` | `rulesets/20716271` | 200 | one entry: `RepositoryRole`, `actor_id` 5, `always` |
| `ruleset-status-data-writer.token.json` | `rulesets/30314617` | 200 | one entry: `DeployKey`, `actor_id` null, `always` |
| `ruleset-status-data.token.third.json` | `rulesets/30314586` | 200 | none: an empty list |

What an answer with the token holds that the one without does not:
`bypass_actors` and `current_user_can_bypass`. Its `created_at` and
`updated_at` are written with an offset (`-08:00`, `-07:00`) where the answer
without a token writes them in UTC (`Z`). For `status-data-writer` nothing
else differs between the two answers on file.

The first two are part of the base state. Their bypass lists are those of
the two files the sandbox commits, which is what the base state says of
them: GitHub holds each as committed. The third is a variant, since the
sandbox commits two rulesets; run 3 of case 81 of the suite loads it.

`main_sec` was changed at GitHub between the two measurements (its
`updated_at` is of 2026-12-29): the answer with the token holds one required
check more, `one image gate`, and `dismiss_stale_reviews_on_push` true. The
answer without a token on file and the sandbox's committed file hold the
rules of 2026-12-28, and those two are what is compared, by the governance
script, which reads without a token. From the answer with the token the
bypass list alone is taken, so the two sets of rules never meet.

## Source 2: GitHub's published description of its API, version 1.1.4

The answers of 200 and 204 that the token above cannot get (GitHub refused it
each of these four reads with 403; those refusals are the four files
`<read>.token.refused.json` of source 1). Each is the description's own example
for that operation, with the names the sandbox's policy file declares. The
only header is the content type the description names.

| File | Operation in the description | Status | What was changed |
| --- | --- | --- | --- |
| `secrets.token.json` | `actions/list-repo-secrets` | 200 | the example's first entry three times, named `DHI_USERNAME`, `DHI_TOKEN` and `RENOVATE_TOKEN`; its second entry, `GIST_ID`, stays as a secret GitHub holds and no workflow declares |
| `env-status-secrets.token.json` | `actions/list-environment-secrets` | 200 | the example's first entry, named `STATUS_DATA_DEPLOY_KEY` |
| `keys.token.json` | `repos/list-deploy-keys` | 200 | the example is one read-only key and stays as key 1; key 2 is the same entry with `read_only` false and the title `status-data writer`, the one key with write access the repository asks for |
| `alerts.token.json` | `repos/check-vulnerability-alerts` | 204 | nothing: no body and no header, as described |

## Not on file

- The stand-in's own three answers are written in the suite and are no
  answers of GitHub on file: 404 `Not Found` for a path with no answer here,
  405 for any method other than GET, 401 `Bad credentials` for an
  `Authorization` header that is not the suite's token.
- The third ruleset, `status-data`, as a reader without a token sees it:
  its detail was measured on 2026-12-28 and not kept, and its entry was cut
  from GitHub's list of rulesets on file, since the sandbox commits two
  rulesets. Run 3 of case 81 of the suite commits that ruleset too, this
  repository's own `status-data.json`, and puts both together: the detail
  from the measured answer with the token
  (`ruleset-status-data.token.third.json`) less `bypass_actors` and
  `current_user_can_bypass`, its two timestamps left as that answer writes
  them; the list's entry as case 22 makes one, the first entry on file
  under that name and id.
- A ruleset GitHub holds under another id than its committed file names:
  none was measured, `main_sec.json` names the id GitHub holds it under. Run
  2 of case 81 of the suite makes one up: the id 40716271, in GitHub's list
  and as the path and the `id` of both answers on file for that detail.
- A bypass list GitHub holds otherwise than measured: none was measured.
  Case 16 of the suite takes the `DeployKey` entry out of the measured list
  of `status-data-writer`, as it takes it out of the committed file; case 72
  adds that entry to the measured list of `main_sec`, as it adds it to the
  committed file. In both GitHub's list stays the committed one.
- A bypass list GitHub holds otherwise than the committed file: none was
  measured, the three lists GitHub holds are the committed ones. Case 82 of
  the suite makes every such list up from the two measured answers with the
  token, changing `bypass_actors` alone: the list of `status-data-writer`
  emptied (the state the line is there for, a copy whose ruleset lets no
  deploy key through), its one entry twice, and five entries in no order; the
  list of `main_sec` with one entry more, with its one entry in another
  `bypass_mode`, and held against a committed file whose list is empty or
  holds two entries in another order. The entries beyond the two measured
  ones are made up whole: an `Integration` with the `actor_id` 12345, and
  four entries of a `Team`, with the ids 99 (in two modes) and 12345 and one
  without an id. GitHub would hardly hold a team without an id; the suite
  needs an entry without an id beside entries with ids of one `actor_type`
  to hold the order the entries are worded in. `Integration`, `Team` and
  `pull_request` are values no answer on file holds: they are written as
  GitHub's description of this read names them, from memory, neither looked
  up nor measured for this suite. The `actor_type` that holds a line feed is
  no answer of GitHub at all: it stands for any text of an answer that
  reaches a printed line, as the texts of case 57.
- A read of a ruleset's detail with the token that gives no bypass list:
  none was measured, the token `gh` uses is given all three lists. Case 83
  of the suite makes each such answer up.
  - A 200 without `bypass_actors`: the measured answer with the token less
    `bypass_actors` and `current_user_can_bypass`, status and headers as
    measured. Its body then has the keys of the answer measured without a
    token, so what such a body looks like is measured. That GitHub answers
    a token so, one that may read the ruleset and not its bypass list, is
    not measured: no such token was at hand.
  - A refusal: put together as the page's in case 35, from the status, the
    message and the headers of the four refusals on file and the permission
    the measured 200 of this read names (`metadata=read; rulesets=read`).
    Its documentation address,
    `https://docs.github.com/rest/repos/rules#get-a-repository-ruleset`, is
    written from memory, as are those of the 500 and the 404.
  - A 500 and a 404 with a message, in the shape of the measured errors on
    file; a 301 with a `Location`, as case 44 makes its redirects; a 403
    that says the rate limit is spent and names no reset, as case 40 makes
    it; and no answer at all.
  - A ruleset of the name `main_sec` taken out of GitHub's list, or held
    there twice, as case 21 does it.
- A bypass list of another shape, in GitHub's answer or in a committed
  file: none was measured, and the files of this repository hold none. Case
  84 of the suite makes each up from the two measured answers with the token
  and from the sandbox's two files, changing `bypass_actors` alone: the list
  null, a text or an object; an entry that is a text, a number or null; an
  entry without one of its three keys, or with one of another kind (an
  `actor_type` 7, an `actor_id` "5", 5.0 or true, a `bypass_mode` null or
  true). The answer with the `actor_id` 5.0 is the measured body with that
  one number rewritten, sent as a text: jq 1.6 writes 5.0 as 5. A committed
  file without `bypass_actors` is what a file would be that somebody wrote
  from GitHub's answer without a token, which has no such key.
- `repos/acme/cat/environments/github-pages/secrets`: the sandbox declares no
  secret for that environment, so no line needs the read.
- A refusal of the page read: none was measured, the token `gh` uses may read
  the page. Case 35 of the suite puts one together from measured parts: the
  status, the message and the headers of the four refusals on file, the
  permission the page's 200 names (`pages=read`) and the documentation
  address of the page's 404 without a token.
- A read that fails otherwise (a 500, a 502, a 401 to the token, no answer
  at all): none was measured, and the description names none for the reads
  of this command; for other reads it has an `internal_error` (500), a basic
  error of `message`, `documentation_url`, `url` and `status`, without an
  example. Case 38 of the suite writes these answers itself, in the shape of
  the measured errors on file, and says there which of their texts are made
  up.
- A failure of the read of the repository's environments (a 500, a 404, no
  answer): none was measured, and the description names the 200 alone for
  that read. Case 42 of the suite writes these answers itself: the 500's
  text is made up, as in case 38; the 404 has the body's shape of the
  measured 404 on file (`pages.anon.json`: `message`, `documentation_url`,
  `status`) with the documentation address the description names for this
  read.
- A repository read that gives no repository (a 404, a 500, no answer) and
  one that says `private` true: none was measured, the repository is public
  and the read is sent without a token. The description names a 404 for
  that read, a basic error without an example. Case 24 of the suite writes
  these answers itself: the 404 has the body's shape of the measured 404 on
  file (`pages.anon.json`) with the documentation address the description
  names for this read; the 500's text is made up, as in case 38; the
  private repository is the measured answer on file (`repo.anon.json`) with
  `private` turned to true and `visibility` to `private`.
- An answer that has not the awaited shape: none was measured and the
  description names none, GitHub sends no such answer today. Every answer
  of case 53 of the suite is made up there: an answer on file with a field
  taken out or turned to another value (`secrets`, `environments`,
  `branch_policies`, `default_branch`, `source`, an entry's `name` or
  `read_only`, an environment's `deployment_branch_policy` or
  `protection_rules`; `private` "yes", `has_issues` null, `has_pages` 1,
  `build_type` null or "static", `read_only` null), a body of the other
  kind (the keys as an object, an environment's secrets as a list), a body
  that is no JSON (a JSON text cut off, a page of HTML, under 200 and under
  202), a 500 whose message holds a lone surrogate, a 204 where a 200 is
  awaited, and errors whose body is a JSON object without a `message` or a
  JSON list.
- A rate-limited answer: none was measured for this command. Case 39 of
  the suite writes them itself: a 403 that says `x-ratelimit-remaining: 0`
  with a reset some seconds ahead, a 429 with `retry-after: 7`, and such a
  403 that also carries `x-accepted-github-permissions`; both bodies are
  made up, the headers are those the rate-limited answers of
  `check-governance_test.sh` carry. What it holds as not waited is the
  measured refusal of the keys read on file (`keys.token.refused.json`, 4895
  remaining, no `retry-after`) and the repository's measured 200 on file
  (`repo.anon.json`) with its `x-ratelimit-remaining` turned to 0.
- A rate limit that cannot be waited out: none was measured either. Case 40
  of the suite writes its answers itself, with the two made-up bodies of
  case 39: a 429 with a `retry-after` of 1, 2, 3, 7 or 60 seconds, given
  once, twice or three times to one read; a 403 that says
  `x-ratelimit-remaining: 0` with a reset 5000 seconds ahead, with no
  `x-ratelimit-reset` at all, and with the reset `soon`; and a 429 whose
  `retry-after` is a date, which HTTP allows in that header.
- The governance script's record: none is on file, the footing of the suite
  has the real script write one for the base state. Case 41 makes up the
  rest: a 500 to that script's reporting read, to its read of the list of
  rulesets and to one ruleset's detail, as in case 38; and, written by a
  stand-in script, that record with one entry taken out, cut off after 40
  bytes, without its `reporting` part, with `reporting.enabled` "yes", with
  `rulesets` as an object, with an entry that is ok while its `live_id` is
  null, and with a `live_only` entry named old. The `::warning::` line the
  stand-in prints is worded as the real script words its own.
- An answer that points elsewhere: no redirect was measured. Case 44 of
  the suite writes them itself: a 301, 302, 303, 307 and 308 with a
  `Location` on 127.0.0.1 (another path of the stand-in, or the port of a
  second listener the case starts and ends), one with a `Location` that
  names a path and no host, and one that also carries
  `x-accepted-github-permissions`. The body, a `message`, the address as
  `url` and a `documentation_url`, is made up after the kind GitHub sends
  with a redirect; the paths under `repositories/1296269` are made up too.
- An environment GitHub holds in another case than the policy file declares
  it: none was measured, the two on file are held as the sandbox declares
  them. Run 1 of case 48 of the suite makes one up from the answers on file:
  the entry `status-data` of the list of environments renamed to
  `Status-Data`, and that environment's branch list and its secrets,
  unchanged, under the paths with that name alone. That GitHub takes such
  names without regard to case is the brief's word; no answer on file shows
  it.
- An environment whose name holds more than letters, digits and a hyphen:
  none was measured, the two on file are `github-pages` and `status-data`.
  Case 50 of the suite makes six up from the answers on file, as run 1 of
  case 48 does: the entry `status-data` of the list of environments renamed
  to `status/data`, `status data`, `st`, a with two dots, `tus`,
  `status%2Fdata`, `status?data` or `status#data`, and that environment's
  branch list and its secrets, unchanged, under the paths with the
  percent-encoded name alone. That a slash in the name goes into the path as
  `%2F` is the description's word for these two reads; that GitHub holds an
  environment under each of these names, and answers under the other encoded
  names, is shown by no answer on file. The address `https://a..b` of that
  case's last run is no answer either: no request can be built for it.
- An environment whose name is one half of a surrogate pair: none was
  measured, and whether GitHub can hold such a name is not known here. Run 2
  of case 60 of the suite makes it up from the list of environments on
  file: the entry `status-data` renamed to the JSON escape `\ud83d`, the
  body given as text so that the escape reaches the command as its six
  characters. Run 3 of that case answers the read of the repository's
  secrets once with the made-up 429 of case 39 and a `retry-after` of 30
  seconds, which was not measured either. The proxy setting and the address
  of its run 1 are no answers: nothing is sent in that run.
- A private repository met with a token: none was measured, the repository
  on file is public. Run 1 of case 58 of the suite puts it together from
  made-up answers: the 404 of the repository read of case 24, the 404 of the
  environments read of case 42, and a 404 to each of the two reads of
  `check-governance.sh` (reporting, the list of rulesets) with the body's
  shape of the measured 404 on file and `https://docs.github.com/rest` as
  its `documentation_url`, which is made up for these two; the reads with
  the token are answered as on file. That GitHub answers these reads
  with 404 for a repository it does not show is the brief's word. The 500s
  of its run 3 are those of cases 24 and 42, and the 404 of an environment's
  list of branches in run 4 has that same made-up body.
- The alerts read for a repository the token does not see: no such answer
  is on file. That it is a 404, as for alerts that are off, is the brief's
  word (slice 62, from a run of 2026-12-29 for a name GitHub does not
  hold). Case 62 of the suite puts the state together from answers written
  before: the 404 of the repository read of case 24, the 404 of the alerts
  read of case 33, the 500 of case 24, and the measured refusal on file
  (`alerts.token.refused.json`).
- An entry of an environment's list of branches whose `type` is neither
  `branch` nor `tag`: none was measured, and the description names these
  two values and no third. Case 66 of the suite makes three up from the
  list on file for `status-data`: its one entry, the branch `main`, with
  the `type` `"Tag"`, then `null`, then the number 5.
- A secret whose name holds a letter outside ASCII: none was measured, and
  whether GitHub can hold such a name is not known here. Case 71 of the
  suite makes two up, in the shape of the first entry of the repository's
  secrets on file: one named a with two dots and `_KEY`, one named
  `STRASSE_SS`. The two names the policy file declares against them there
  (A with two dots and `_KEY`; `STRASSE_` and a sharp s) are made up too.
- The secrets of `github-pages` where its job declares one: case 72 of the
  suite declares `PAGES_TOKEN`, a made-up name, and writes the answer
  itself: that of `status-data` on file (`env-status-secrets.token.json`)
  under the path of `github-pages`, its one entry under that name. The
  deploy key that `main_sec.json` lets through in that case is the
  sandbox's own change to its committed file, and to the measured bypass
  list of that ruleset (see above); no other answer is new for it.
- An alerts 404 that carries `x-accepted-github-permissions`: none was
  measured; the header is on file on the refusal of that read
  (`alerts.token.refused.json`, a 403) and on the page's 200. Case 74 of the
  suite makes it up: the 404 of case 33 with that refusal's header,
  `administration=read`.
- A rate-limited answer that names its wait twice, and one whose reset is
  gone: none was measured. Case 75 of the suite makes both up from the two
  answers of case 39: its 429 with `retry-after: 7` and on it an
  `x-ratelimit-reset` 300 seconds ahead, and its 403 with
  `x-ratelimit-remaining: 0` and a reset 100 seconds in the past.
- An answer that breaks off: none was measured. Case 76 of the suite makes
  it up: the keys answer on file (`keys.token.json`) under a
  `content-length` of 100000, which the stand-in sends in place of the
  body's own length before it closes the connection.
- Answers over https: none is on file as such, and none is new. Case 79 of
  the suite starts a second listener of the stand-in that speaks TLS and
  serves the same answers; its 301 is that of case 44 and its 404 that of
  case 33. The listener's certificate and key are made up: the case makes
  them with `openssl` for 127.0.0.1, valid one day, keeps them in the
  sandbox and removes them with it. Neither is ever on file here.
- The other measured answer (the absent environment) and the description's
  other shapes (an environment's reviewers and wait timer, a page built from
  a branch) belong to no part of the base state. The case that needs one
  writes it in the suite or puts it on file here.
