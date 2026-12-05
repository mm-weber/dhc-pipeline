#!/usr/bin/env bash
# actions-alerts.sh <owner/repo> <out.md>
#
# The daily rescan's report of the open Dependabot alerts in the actions
# ecosystem (requirements check, finding F14, Req 3.14). Renovate maps no
# alert of the actions ecosystem to a package manager, so such an alert opens
# no fix pull request; this script makes each one visible instead. Alerts of
# the other ecosystems are left out: Renovate opens their fixes.
#
# The alerts: GET https://api.github.com/repos/<owner/repo>/dependabot/alerts?state=open&ecosystem=actions&per_page=100
# with ALERTS_TOKEN as a bearer token (not RENOVATE_TOKEN, GH_TOKEN or
# GITHUB_TOKEN: the rescan's own workflow token when it holds
# 'vulnerability-alerts: read', else a PAT holding 'Dependabot alerts: read';
# F14 review); it never appears in curl's arguments or in the output,
# a process list on the runner shows those: the Authorization header goes to
# curl on stdin (-H @-), written by printf, a shell builtin), every page, following the Link
# header's rel="next" (a cursor on the same list). A next link is followed
# only on the first url's scheme and host, at the first url's path or at
# /repositories/<id>/dependabot/alerts, the form GitHub's Link uses for this
# list (rescan 47359767343, 2026-12-04), where <id> is GITHUB_REPOSITORY_ID
# (a runner default; unset, only the /repos/ form is followed and the refusal
# says so): another repository, id, host or endpoint, or http, is refused by
# name, the refused url in the message (only if it is printable ASCII, else
# '<unprintable link>'; no other part of the header is printed). The ecosystem is asked of GitHub and checked again here. A page
# that does not answer HTTP 200 with a JSON list (a failed connection, any other status, 401 and
# 403 among them, a body that is no list, a Link that leaves the alert list or
# returns to a page already read) is tried again, resting as definition-lib.sh
# sets it (retry_total, retry_rest; DHC_RETRY_RESTS), each retry one line on
# stderr; a Retry-After header sets the rest. When no attempt is left the read
# fails by name: one ::error line with the status or the curl error and the
# number of attempts, exit 1, and nothing is written to <out.md>. A failed
# read is never "no alerts". A 403 or 429 carrying x-ratelimit-remaining: 0 or
# a Retry-After header is GitHub's rate limit, named as such, not a missing
# permission; a 401, 404 or other 403 names both permissions that answer it:
# 'vulnerability-alerts: read' (the workflow token) and 'Dependabot alerts:
# read' (a PAT).
#
# Dependabot opens one alert per workflow file (its manifest_path), so one
# advisory on an action pinned in several workflows is several alerts: the
# open alerts whose package ecosystem is actions are grouped by (package,
# GHSA id), and for each group:
#   - the open issue titled exactly 'actions alert: <package> <GHSA id>' is
#     found in the open issues of <owner/repo> (gh issue list, its titles
#     compared as text, not a search) and its body is replaced by the group's
#     (gh issue edit), which lists every alert of the group (its url and its
#     manifest_path); with no such issue one is filed (gh issue create),
#     labelled security and actions-alert (not cve: the cve issues are the
#     rescan's findings), the two labels created first if missing;
#   - one markdown line in <out.md> names the package, the GHSA id, the
#     severity, each alert's url and file, and the issue.
# No open actions alert: <out.md> is one line saying so, and no issue is read.
# The open issues are read as open-cve-issues.sh reads them: retried, and a
# list as long as the limit is no answer. An unread list, or an issue that
# cannot be filed or edited, fails by name (exit 1) and nothing is written
# to <out.md> (a report would read as every alert handled): an unread list
# would file a duplicate.
#
# Exit codes: 0 every open actions alert is reported (or there is none); 1 the
# alerts or the issues could not be read, an issue could not be filed or
# edited, or no temporary directory could be created; 2 usage (not two
# arguments, or ALERTS_TOKEN unset or empty).
#
# Seams for the tests: a curl and a gh on PATH, DHC_RETRY_RESTS.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

err() { printf '::error::actions-alerts: %s\n' "$1" >&2; }

if [ $# -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  err "usage: actions-alerts.sh <owner/repo> <out.md>"
  exit 2
fi
REPO="$1" REPORT="$2"
if [ -z "${ALERTS_TOKEN:-}" ]; then
  err "ALERTS_TOKEN is unset or empty; the Dependabot alerts are not asked without it"
  exit 2
fi

# A refusal names both ways out: the workflow token's permission, a PAT's.
REFUSED="(does ALERTS_TOKEN hold 'vulnerability-alerts: read' (the workflow token) or 'Dependabot alerts: read' (a PAT)?)"

# The most issues one read asks for; a list of this length is not an answer.
LIMIT=1000

if ! WORK=$(mktemp -d); then
  err "a temporary directory could not be created (TMPDIR=${TMPDIR:-/tmp})"
  exit 1
fi
trap 'rm -rf "$WORK"' EXIT
: > "$WORK/alerts"

# read_page <url> <first url>: judges the page in $WORK/body and $WORK/headers. A list:
# its alerts are appended to $WORK/alerts (one JSON line each), its url to
# $WORK/seen, and the next page's url (empty on the last page) is on stdout.
# Anything else: the problem on stdout, exit 1, and no file is written.
read_page() {
  python3 - "$1" "$2" "$WORK" <<'PY'
import json, os, re, sys
from urllib.parse import urljoin, urlsplit
url, first, work = sys.argv[1:]
def refuse(msg):
    print(msg)
    sys.exit(1)
def named(u):
    # the refused url, so the log shows which link GitHub sent; only printable
    # ASCII reaches the log (no escape sequence, no other byte of the header)
    return u if re.fullmatch(r"[ -~]+", u) else "<unprintable link>"
try:
    with open(os.path.join(work, "body"), "rb") as f:
        doc = json.load(f)
except (OSError, ValueError, RecursionError):
    refuse("HTTP 200 that is not JSON")
if not isinstance(doc, list) or not all(isinstance(a, dict) for a in doc):
    refuse("HTTP 200 whose JSON is not a list of alerts")
links = []
with open(os.path.join(work, "headers"), encoding="latin-1") as f:
    for line in f:
        if line.startswith("HTTP/"):
            links = []  # a proxy's response precedes GitHub's
        elif line.lower().startswith("link:"):
            links.append(line.split(":", 1)[1].strip())
link = ", ".join(links)
found = re.search(r'<([^<>]*)>[^<>]*?;\s*rel\s*=\s*"?next\b', link, re.I)
if link and not found and re.search(r"\bnext\b", link, re.I):
    refuse("a Link header that cannot be read")
following = ""
seen_file = os.path.join(work, "seen")
if found:
    following = urljoin(url, found.group(1))
    # GitHub names the next page by the repository's numeric id
    # (/repositories/<id>/dependabot/alerts), taken only for this repository's id.
    base, nxt = urlsplit(first), urlsplit(following)
    repo_id = os.environ.get("GITHUB_REPOSITORY_ID", "")
    paths = [base.path]
    if re.fullmatch(r"[0-9]+", repo_id):
        paths.append("/repositories/" + repo_id + "/dependabot/alerts")
    if ((nxt.scheme, nxt.netloc) != (base.scheme, base.netloc) or nxt.path not in paths
            or "?" not in following or not re.fullmatch(r"[!-~]+", following)):
        if len(paths) == 1 and re.fullmatch(r"/repositories/[0-9]+/dependabot/alerts", nxt.path):
            refuse("a Link header that leaves the alert list (a /repositories/<id>/ link is followed only for GITHUB_REPOSITORY_ID, which is unset): " + named(following))
        refuse("a Link header that leaves the alert list: " + named(following))
    seen = [url]
    if os.path.exists(seen_file):
        with open(seen_file, encoding="utf-8") as f:
            seen += f.read().splitlines()
    if following in seen:
        refuse("a Link header to a page already read: " + named(following))
with open(seen_file, "a", encoding="utf-8") as f:
    f.write(url + "\n")
with open(os.path.join(work, "alerts"), "a", encoding="utf-8") as f:
    f.writelines(json.dumps(a) + "\n" for a in doc)
print(following)
PY
}

# The alerts, every page, each page retried on its own.
url="https://api.github.com/repos/${REPO}/dependabot/alerts?state=open&ecosystem=actions&per_page=100"
first="$url"
total=$(retry_total)
while [ -n "$url" ]; do
  attempt=1
  while :; do
    rm -f "$WORK/body" "$WORK/headers"
    after=""
    if ! code=$(curl -q -sS -g --max-time 60 -o "$WORK/body" -D "$WORK/headers" -w '%{http_code}' \
        -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
        -H @- "$url" 2>"$WORK/err" < <(printf 'Authorization: Bearer %s\n' "$ALERTS_TOKEN")); then
      reason=$(tr -d '\r' < "$WORK/err" | grep . | tail -n 1)
      reason="${reason:-curl failed without a message}"
    elif [ "$code" = 200 ]; then
      if next_url=$(read_page "$url" "$first"); then url="$next_url"; continue 2; fi
      reason="${next_url:-the answer could not be read}"
    else
      remaining=""
      if [ -f "$WORK/headers" ]; then
        after=$(header_value retry-after "$WORK/headers")
        remaining=$(header_value x-ratelimit-remaining "$WORK/headers")
      fi
      reason="HTTP ${code}"
      case "$code" in
        403 | 429) if [ -n "$after" ] || [ "$remaining" = 0 ]; then reason="${reason}, GitHub's rate limit"
          elif [ "$code" = 403 ]; then reason="${reason} ${REFUSED}"; fi ;;
        401 | 404) reason="${reason} ${REFUSED}" ;;
      esac
    fi
    if ! rest=$(retry_rest "$attempt" "$after"); then
      err "${REPO}: the open Dependabot alerts could not be read after ${attempt} attempts: ${reason}"
      exit 1
    fi
    attempt=$((attempt + 1))
    echo "retrying ${url} in ${rest%%|*}s${rest#*|} (attempt ${attempt} of ${total}): ${reason}" >&2
    sleep "${rest%%|*}"
  done
done

# The open alerts of the actions ecosystem, grouped by (package, GHSA id):
# one compact JSON line per group, its alerts' url and manifest in .alerts.
# shellcheck disable=SC2016  # a jq expression, not shell expansion
if ! jq -c 'select((.state // "open") == "open")
    | select(((.dependency.package.ecosystem // .security_vulnerability.package.ecosystem // "") | ascii_downcase) == "actions")
    | {package: (.dependency.package.name // .security_vulnerability.package.name),
       ghsa: .security_advisory.ghsa_id,
       cve: (.security_advisory.cve_id // ""),
       severity: (.security_vulnerability.severity // .security_advisory.severity // "unknown"),
       summary: (.security_advisory.summary // ""),
       patched: (.security_vulnerability.first_patched_version.identifier // "none"),
       manifest: (.dependency.manifest_path // ""),
       url: .html_url}' "$WORK/alerts" \
    | jq -c -s 'group_by([.package, .ghsa])[]
        | .[0] + {alerts: map({url, manifest})} | del(.url, .manifest)' > "$WORK/actions"; then
  err "${REPO}: the alerts that were read could not be judged"
  exit 1
fi

mkdir -p "$(dirname "$REPORT")"
if [ ! -s "$WORK/actions" ]; then
  echo "- no open actions alert in ${REPO}" > "$REPORT"
  echo "actions-alerts: no open actions alert in ${REPO}"
  exit 0
fi

# The open issues, number and title, read as open-cve-issues.sh reads them.
attempt=1
while :; do
  if out=$(gh issue list --repo "$REPO" --state open --limit "$LIMIT" --json number,title 2>"$WORK/err"); then
    if count=$(jq -s 'if length == 1 and (.[0] | type) == "array" then .[0] | length else error("not one array") end' 2>/dev/null <<<"$out") \
      && [[ "$count" =~ ^[0-9]+$ ]]; then
      if [ "$count" -ge "$LIMIT" ]; then
        err "${count} open issues came back, the limit of the read; the list may be cut, so no issue is filed (raise the limit in scripts/actions-alerts.sh)"
        exit 1
      fi
      printf '%s\n' "$out" > "$WORK/issues"
      break
    fi
    reason="the answer is not a JSON array"
  else
    reason=$(grep -v '^[[:space:]]*$' "$WORK/err" | tail -n 1)
    reason="${reason:-gh exited without an error message}"
  fi
  if ! rest=$(retry_rest "$attempt"); then
    err "${REPO}: the open issues could not be read after ${attempt} attempts: ${reason}"
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying gh issue list (open) in ${rest%%|*}s (attempt ${attempt} of ${total}): ${reason}" >&2
  sleep "${rest%%|*}"
done

# Labels must exist before use; created idempotently, as rescan.yml does.
gh label create security --repo "$REPO" --color D93F0B --description "Security finding" 2>/dev/null || true
gh label create actions-alert --repo "$REPO" --color D93F0B --description "Dependabot alert on a GitHub Action, fixed by hand (Req 3.14)" 2>/dev/null || true

failed=0
: > "$WORK/report"
while IFS= read -r alert; do
  package=$(jq -r .package <<<"$alert"); ghsa=$(jq -r .ghsa <<<"$alert")
  severity=$(jq -r .severity <<<"$alert")
  listed=$(jq -r '[.alerts[] | "\(.url) (\(.manifest))"] | join(", ")' <<<"$alert")
  title="actions alert: ${package} ${ghsa}"
  # shellcheck disable=SC2016  # a jq expression, not shell expansion
  body=$(jq -r '"Open Dependabot alerts on the GitHub Action `\(.package)`, one per workflow file:\n\n"
    + ([.alerts[] | "- \(.url): `\(.manifest)`\n"] | join(""))
    + "\n- advisory: \(.ghsa)\(if .cve != "" then " (\(.cve))" else "" end): \(.summary)\n"
    + "- severity: \(.severity)\n"
    + "- first patched version: \(.patched)\n\n"
    + "Renovate opens no fix pull request for an alert of the actions ecosystem (Req 3.14, finding F14): "
    + "update the pin by hand. The daily rescan updates this issue while the alert is open."' <<<"$alert")
  number=$(jq -r --arg t "$title" '[.[] | select(.title == $t) | .number] | first // empty' "$WORK/issues")
  if [ -n "$number" ]; then
    if ! gh issue edit "$number" --repo "$REPO" --body "$body" >/dev/null 2>"$WORK/err"; then
      err "${title}: issue #${number} could not be updated: $(grep . "$WORK/err" | tail -n 1)"
      failed=1; continue
    fi
    echo "updated #${number}: ${title}"
  else
    if ! created=$(gh issue create --repo "$REPO" --title "$title" --body "$body" --label security --label actions-alert 2>"$WORK/err"); then
      err "${title}: the issue could not be filed: $(grep . "$WORK/err" | tail -n 1)"
      failed=1; continue
    fi
    number="${created##*/}"
    echo "filed #${number}: ${title}"
  fi
  printf -- '- %s %s (%s): %s, issue #%s\n' "$package" "$ghsa" "$severity" "$listed" "$number" >> "$WORK/report"
done < "$WORK/actions"

[ "$failed" -eq 0 ] || exit 1
cp "$WORK/report" "$REPORT"
