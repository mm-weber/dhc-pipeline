#!/usr/bin/env bash
# Tests for scripts/render-chart.sh: the one command the policy gate renders a
# chart through (Req 4.6). A stub helm records its argv; the real yq reads
# the pin so the quote-stripping that keeps both yq dialects equal is under
# test. Added by review D7: the one script without a suite.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RENDER="$HERE/render-chart.sh"
FAILURES=0
SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/bin"
# helm pull: records its argv in $STUB_ARGV.pull and, like the real one,
# writes <name>-<version>.tgz into --destination with the bytes the "repo"
# serves today ($STUB_CHART_BYTES), or fails with $STUB_PULL_EXIT. When
# $STUB_PULL_NAMES is set it writes one file per name in it instead (empty:
# none), the archive names a repository other than the default could hand back. Any other
# subcommand (template): records its argv in $STUB_ARGV and, for a .tgz
# argument, the sha256 of the file it was handed in $STUB_ARGV.tgz-sha.
cat > "$SB/bin/helm" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = pull ]; then
  printf '%s\n' "$@" > "${STUB_ARGV:?}.pull"
  [ "${STUB_PULL_EXIT:-0}" -eq 0 ] || exit "$STUB_PULL_EXIT"
  name="$2" ver="" dest="."
  shift 2
  while [ $# -gt 0 ]; do
    case "$1" in --version) ver="$2"; shift ;; --destination|-d) dest="$2"; shift ;; esac
    shift
  done
  if [ "${STUB_PULL_NAMES+set}" = set ]; then
    for f in $STUB_PULL_NAMES; do printf '%s' "${STUB_CHART_BYTES:-chart}" > "$dest/$f"; done
  else
    printf '%s' "${STUB_CHART_BYTES:-chart}" > "$dest/$name-$ver.tgz"
  fi
  exit 0
fi
printf '%s\n' "$@" > "${STUB_ARGV:?}"
for a in "$@"; do
  case "$a" in *.tgz) [ -f "$a" ] && sha256sum "$a" | cut -d' ' -f1 > "$STUB_ARGV.tgz-sha" ;; esac
done
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$SB/bin/helm"
export PATH="$SB/bin:$PATH" STUB_ARGV="$SB/argv"
sha_of() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }

run_case() { # name expected_exit dir [substring]
  local name="$1" expected="$2" dir="$3" substr="${4:-}" out rc
  : > "$STUB_ARGV"; rm -f "$STUB_ARGV.pull" "$STUB_ARGV.tgz-sha"
  out=$("$RENDER" "$dir" 2>&1); rc=$?
  if [ "$rc" -ne "$expected" ]; then echo "FAIL $name: exit $rc, expected $expected"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  if [ -n "$substr" ] && ! grep -qF "$substr" <<<"$out"; then echo "FAIL $name: output missing '$substr'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $name"
}
argv_is() { # name expected-argv-lines
  if [ "$(cat "$STUB_ARGV")" != "$2" ]; then echo "FAIL $1: helm argv was"; sed 's/^/    /' "$STUB_ARGV"; echo "  expected"; sed 's/^/    /' <<<"$2"; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $1"
}

contains_all() { # name output substrings...
  local name="$1" out="$2" s; shift 2
  for s in "$@"; do
    if ! grep -qF -- "$s" <<<"$out"; then echo "FAIL $name: output missing '$s'"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); return; fi
  done
  echo "ok   $name"
}
flag_is() { # name file flag expected-value: the line after <flag> in an argv file
  local got; got=$(awk -v f="$3" 'p{print; exit} $0==f{p=1}' "$2" 2>/dev/null)
  if [ "$got" != "$4" ]; then echo "FAIL $1: $3 was '$got', expected '$4'"; FAILURES=$((FAILURES+1)); return; fi
  echo "ok   $1"
}
template_not_run() { # name
  [ ! -s "$STUB_ARGV" ] && echo "ok   $1: helm template was not invoked" || { echo "FAIL $1: helm template was invoked"; sed 's/^/    /' "$STUB_ARGV"; FAILURES=$((FAILURES+1)); }
}

# 1: an owned chart (Chart.yaml) renders from its directory under its own name
mkdir -p "$SB/chart/hardened-app"; printf 'apiVersion: v2\nname: hardened-app\nversion: 0.1.0\n' > "$SB/chart/hardened-app/Chart.yaml"
run_case "owned chart: helm template <name> <dir>" 0 "$SB/chart/hardened-app"
argv_is "owned chart: the argv" "$(printf 'template\nhardened-app\n%s/chart/hardened-app' "$SB")"

# 2: an adapted chart (chart.yaml pin) is pulled at the exact pinned
#    version into a temporary directory, its archive's sha256 checked against
#    upstream.sha256, and rendered from that checked local .tgz only (F15,
#    option 2): under the dhc- prefix with the hardened overlay, no --repo or
#    --version reaching helm template, quotes stripped whatever yq dialect
#    printed them. (Replaces the earlier case that pinned rendering straight
#    from the repo with --repo/--version.)
VALKEY_SHA=$(sha_of "valkey-0.12.0-bytes")
mkdir -p "$SB/chart/valkey/config"
printf 'upstream:\n  name: "valkey"\n  repository: https://valkey-io.github.io/valkey-helm\n  version: "0.12.0"\n  sha256: "%s"\ndeploys: [valkey]\n' "$VALKEY_SHA" > "$SB/chart/valkey/chart.yaml"
: > "$SB/chart/valkey/config/values-hardened.yaml"
STUB_CHART_BYTES="valkey-0.12.0-bytes" run_case "adapted chart: pull, check sha256, render the local .tgz" 0 "$SB/chart/valkey/"
[ "$(head -2 "$STUB_ARGV.pull" 2>/dev/null)" = "$(printf 'pull\nvalkey')" ] && echo "ok   adapted chart: helm pull <upstream>" || { echo "FAIL adapted chart: helm pull <upstream> not run; pull argv:"; sed 's/^/    /' "$STUB_ARGV.pull" 2>/dev/null; FAILURES=$((FAILURES+1)); }
flag_is "adapted chart: pull --repo from the pin" "$STUB_ARGV.pull" --repo "https://valkey-io.github.io/valkey-helm"
flag_is "adapted chart: pull --version is the exact pin, quotes stripped" "$STUB_ARGV.pull" --version "0.12.0"
DEST=$(awk 'p{print; exit} $0=="--destination"{p=1}' "$STUB_ARGV.pull" 2>/dev/null)
TGZ=$(sed -n 3p "$STUB_ARGV")
argv_is "adapted chart: template argv renders the pulled .tgz with the overlay, trailing slash dropped" "$(printf 'template\ndhc-valkey\n%s\n-f\n%s/chart/valkey/config/values-hardened.yaml' "${DEST:-<no --destination>}/valkey-0.12.0.tgz" "$SB")"
case "$TGZ" in *.tgz) echo "ok   adapted chart: the chart argument is a local .tgz" ;; *) echo "FAIL adapted chart: chart argument '$TGZ' is not a local .tgz"; FAILURES=$((FAILURES+1)) ;; esac
[ "$(cat "$STUB_ARGV.tgz-sha" 2>/dev/null)" = "$VALKEY_SHA" ] && echo "ok   adapted chart: the rendered archive is the checked one" || { echo "FAIL adapted chart: helm template was not handed an archive with the pinned sha256"; FAILURES=$((FAILURES+1)); }
[ -n "$DEST" ] && [ ! -e "$DEST" ] && echo "ok   adapted chart: the temporary directory is removed" || { echo "FAIL adapted chart: temporary directory '$DEST' missing from pull or left behind"; FAILURES=$((FAILURES+1)); }

# 2b: grafana 10.5.15 republished with other bytes: the render fails naming
#     chart, version and both digests, and renders nothing
GRAFANA_PINNED=$(sha_of "grafana-10.5.15-original")
GRAFANA_SERVED=$(sha_of "grafana-10.5.15-republished")
mkdir -p "$SB/chart/grafana/config"
printf 'upstream:\n  name: grafana\n  repository: https://grafana.github.io/helm-charts\n  version: 10.5.15\n  sha256: %s\ndeploys: [grafana]\n' "$GRAFANA_PINNED" > "$SB/chart/grafana/chart.yaml"
: > "$SB/chart/grafana/config/values-hardened.yaml"
STUB_CHART_BYTES="grafana-10.5.15-republished" run_case "sha256 mismatch: refused" 1 "$SB/chart/grafana"
out=$(STUB_CHART_BYTES="grafana-10.5.15-republished" "$RENDER" "$SB/chart/grafana" 2>&1)
contains_all "sha256 mismatch: names chart, version, expected and actual digest" "$out" "::error::render-chart:" grafana 10.5.15 "$GRAFANA_PINNED" "$GRAFANA_SERVED"
template_not_run "sha256 mismatch"

# 2c: a pin without upstream.sha256 is refused by name, renders nothing
mkdir -p "$SB/chart/nosha/config"
printf 'upstream:\n  name: grafana\n  repository: https://grafana.github.io/helm-charts\n  version: 10.5.15\ndeploys: [grafana]\n' > "$SB/chart/nosha/chart.yaml"
: > "$SB/chart/nosha/config/values-hardened.yaml"
: > "$STUB_ARGV"
out=$(STUB_CHART_BYTES="grafana-10.5.15-original" "$RENDER" "$SB/chart/nosha" 2>&1); rc=$?
[ "$rc" -eq 1 ] && echo "ok   missing sha256: exit 1" || { echo "FAIL missing sha256: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
contains_all "missing sha256: names chart, version and the missing field" "$out" "::error::render-chart:" grafana 10.5.15 sha256
template_not_run "missing sha256"
# the exact message names the field by its path, and the check comes before
# any download: helm pull never runs
rm -f "$STUB_ARGV.pull"
out=$(STUB_CHART_BYTES="grafana-10.5.15-original" "$RENDER" "$SB/chart/nosha" 2>&1)
[ "$out" = "::error::render-chart: grafana 10.5.15: chart.yaml has no upstream.sha256" ] && echo "ok   missing sha256: the exact message names upstream.sha256" || { echo "FAIL missing sha256: output was not the exact message"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
[ ! -e "$STUB_ARGV.pull" ] && echo "ok   missing sha256: helm pull was not invoked" || { echo "FAIL missing sha256: helm pull ran before the sha256 check"; sed 's/^/    /' "$STUB_ARGV.pull"; FAILURES=$((FAILURES+1)); }

# 2e: the archive is the one .tgz helm pull wrote, whatever its name (a
#     repository can serve an archive not named <name>-<version>.tgz)
STUB_PULL_NAMES="chart.tgz" STUB_CHART_BYTES="valkey-0.12.0-bytes" run_case "archive named chart.tgz: pulled, checked and rendered" 0 "$SB/chart/valkey"
DEST=$(awk 'p{print; exit} $0=="--destination"{p=1}' "$STUB_ARGV.pull" 2>/dev/null)
[ "$(sed -n 3p "$STUB_ARGV")" = "${DEST:-<no --destination>}/chart.tgz" ] && echo "ok   archive named chart.tgz: helm template renders that file" || { echo "FAIL archive named chart.tgz: helm template was not handed $DEST/chart.tgz; argv:"; sed 's/^/    /' "$STUB_ARGV"; FAILURES=$((FAILURES+1)); }
[ "$(cat "$STUB_ARGV.tgz-sha" 2>/dev/null)" = "$VALKEY_SHA" ] && echo "ok   archive named chart.tgz: the rendered archive is the checked one" || { echo "FAIL archive named chart.tgz: helm template was not handed an archive with the pinned sha256"; FAILURES=$((FAILURES+1)); }

# 2f: zero or two .tgz files after the pull: no single archive to check, the
#     render fails naming the chart and renders nothing
: > "$STUB_ARGV"
out=$(STUB_PULL_NAMES="" STUB_CHART_BYTES="valkey-0.12.0-bytes" "$RENDER" "$SB/chart/valkey" 2>&1); rc=$?
[ "$rc" -eq 1 ] && echo "ok   no archive after pull: exit 1" || { echo "FAIL no archive after pull: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
contains_all "no archive after pull: names the chart" "$out" "::error::render-chart:" valkey 0.12.0
template_not_run "no archive after pull"
: > "$STUB_ARGV"
out=$(STUB_PULL_NAMES="valkey-0.12.0.tgz extra.tgz" STUB_CHART_BYTES="valkey-0.12.0-bytes" "$RENDER" "$SB/chart/valkey" 2>&1); rc=$?
[ "$rc" -eq 1 ] && echo "ok   two archives after pull: exit 1" || { echo "FAIL two archives after pull: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
contains_all "two archives after pull: names the chart" "$out" "::error::render-chart:" valkey 0.12.0
template_not_run "two archives after pull"

# 2d: a failed pull fails by name with exit 1, renders nothing
: > "$STUB_ARGV"
out=$(STUB_PULL_EXIT=4 "$RENDER" "$SB/chart/grafana" 2>&1); rc=$?
[ "$rc" -eq 1 ] && echo "ok   failed pull: exit 1" || { echo "FAIL failed pull: exit $rc, expected 1"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
contains_all "failed pull: names chart and version" "$out" "::error::render-chart:" grafana 10.5.15
template_not_run "failed pull"

# 3: a directory with neither file is refused by name, helm never runs
mkdir -p "$SB/chart/empty"
run_case "neither Chart.yaml nor chart.yaml: refused, naming the directory" 1 "$SB/chart/empty" "render-chart: $SB/chart/empty has neither Chart.yaml (owned) nor chart.yaml (adapted pin)"
[ ! -s "$STUB_ARGV" ] && echo "ok   neither: helm was not invoked" || { echo "FAIL neither: helm was invoked"; FAILURES=$((FAILURES+1)); }

# 4: helm's failure is the script's failure
STUB_EXIT=3 run_case "helm failing propagates its exit code" 3 "$SB/chart/hardened-app"

# 5: no argument is a usage error
out=$("$RENDER" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && grep -q "usage: render-chart.sh <chart-dir>" <<<"$out"; then echo "ok   no argument: usage, non-zero"; else echo "FAIL no argument: exit $rc: $out"; FAILURES=$((FAILURES+1)); fi

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all render-chart tests passed"
