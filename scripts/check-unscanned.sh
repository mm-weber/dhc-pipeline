#!/usr/bin/env bash
# check-unscanned.sh <record file>
#
# STUB (finding F9, cluster 3.3 "rescan reads fail closed"): the final step of
# the daily rescan. Reads the record the scan step writes, one line per
# platform manifest whose scan failed:
#   <repository>@<manifest digest> TAB <platform> TAB <index digest>
# Not implemented yet.
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: check-unscanned.sh <record file>" >&2; exit 2; }
exit 0
