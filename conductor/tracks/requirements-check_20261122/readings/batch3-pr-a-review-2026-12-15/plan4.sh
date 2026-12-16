#!/usr/bin/env bash
RV=/workspace/tmp/dhc-lows-batch3-a-20261215/review; T=$1
source "$RV/cases.sh" "$T" true
tv() { local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f out.json; local rc=0
  env "${envs[@]}" PATH="$RV/bin:$PATH" trivy image --config "" --ignore-policy "" --ignorefile "" --vex vexp/a.json "$@" --severity CRITICAL,HIGH --pkg-types os,library --show-suppressed --format json --output out.json --no-progress --exit-code 0 probe/x > "$RV/last-tv.log" 2>&1 || rc=$?
  report "$label" "$rc"; [ "$rc" = 0 ] || grep -E "FATAL|ERROR" "$RV/last-tv.log" | head -2; }
reset; vexdoc CVE-2099-0001 vexp/a.json
tv "K1 TRIVY_SCANNERS=secret + --scanners vuln" TRIVY_SCANNERS=secret -- --scanners vuln
tv "K2 TRIVY_IGNORE_STATUS=fixed + --ignore-status ''" TRIVY_IGNORE_STATUS=fixed -- --ignore-status ""
tv "K3 TRIVY_SKIP_DIRS + --skip-dirs ''" TRIVY_SKIP_DIRS=/usr/lib/python3 -- --skip-dirs ""
tv "K4 TRIVY_SKIP_FILES + --skip-files ''" TRIVY_SKIP_FILES=/usr/lib/python3/site-packages/Django-3.2.0.dist-info/METADATA -- --skip-files ""
tv "K5 TRIVY_IGNORE_STATUS=fixed, no flag (control)" TRIVY_IGNORE_STATUS=fixed --
reset
