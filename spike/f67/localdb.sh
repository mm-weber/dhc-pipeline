#!/usr/bin/env bash
# The local database (task 1.5): the four kin-openapi advisories written as OSV
# records from their fixes, read by govulncheck as a database of their own and
# merged into Go's database, on the grafana 13.1.7 server the statements
# measured and on the 13.1.11 server of today.
set -uo pipefail
. spike/f67/lib.sh
w="$RUNNER_TEMP/f67/localdb"; mkdir -p "$w/db/ID" "$w/db/index"; : > "$w/localdb.jsonl"
cp spike/f67/osv/*.json "$w/db/ID/"
M="2026-12-11T00:00:00Z"
echo "{\"modified\":\"$M\"}" > "$w/db/index/db.json"
jq -s '[{path: "github.com/getkin/kin-openapi", vulns: [ .[] | {id, modified, fixed: (.affected[0].ranges[0].events | map(.fixed // empty) | .[0])} ]}]' spike/f67/osv/*.json > "$w/db/index/modules.json"
jq -s '[ .[] | {id, modified, aliases} ]' spike/f67/osv/*.json > "$w/db/index/vulns.json"
# Go's database as a zip, merged with the four
t0=$(now); curl -fsSL -o "$w/vulndb.zip" https://vuln.go.dev/vulndb.zip; zrc=$?; t1=$(now)
mrc=1
if [ "$zrc" -eq 0 ]; then
  mkdir -p "$w/merged" && unzip -q "$w/vulndb.zip" -d "$w/merged" && mrc=0
  if [ "$mrc" -eq 0 ]; then
    cp spike/f67/osv/*.json "$w/merged/ID/"
    jq -s '.[0] as $go | .[1][0] as $ours
      | if any($go[]; .path == $ours.path)
        then $go | map(if .path == $ours.path then .vulns += $ours.vulns else . end)
        else $go + [$ours] end' "$w/merged/index/modules.json" "$w/db/index/modules.json" > "$w/m.json" && mv "$w/m.json" "$w/merged/index/modules.json"
    jq -s '.[0] + .[1]' "$w/merged/index/vulns.json" "$w/db/index/vulns.json" > "$w/v.json" && mv "$w/v.json" "$w/merged/index/vulns.json"
    ls "$w/merged/index" > "$w/merged.ls"
  fi
fi
for label in grafana-1317 grafana; do
  bin="$RUNNER_TEMP/f67/rootfs/$label/usr/share/grafana/bin/grafana"
  t2=$(now); govulncheck -mode=binary -db "file://$w/db" -format json "$bin" > "$w/$label-local.json" 2> "$w/$label-local.err"; lrc=$?; t3=$(now)
  if [ "$mrc" -eq 0 ]; then
    t4=$(now); govulncheck -mode=binary -db "file://$w/merged" -format json "$bin" > "$w/$label-merged.json" 2> "$w/$label-merged.err"; grc=$?; t5=$(now)
  else grc=-1; t4=0; t5=0; echo '' > "$w/$label-merged.json"; : > "$w/$label-merged.err"; fi
  jq -s "$LEVELS" "$w/$label-local.json" > "$w/l.lv" 2>/dev/null || echo '{}' > "$w/l.lv"
  jq -s "$LEVELS" "$w/$label-merged.json" > "$w/m.lv" 2>/dev/null || echo '{}' > "$w/m.lv"
  jq -n --arg lbl "$label" --argjson zrc "$zrc" --argjson zip_ms "$(ms "$t0" "$t1")" --argjson mrc "$mrc" \
    --argjson lrc "$lrc" --argjson local_ms "$(ms "$t2" "$t3")" --argjson grc "$grc" --argjson merged_ms "$(ms "$t4" "$t5")" \
    --rawfile lerr "$w/$label-local.err" --rawfile gerr "$w/$label-merged.err" \
    --slurpfile l "$w/l.lv" --slurpfile m "$w/m.lv" \
    '{label: $lbl, zip_rc: $zrc, zip_ms: $zip_ms, merge_rc: $mrc, local_rc: $lrc, local_ms: $local_ms, merged_rc: $grc, merged_ms: $merged_ms,
      local_err: ($lerr | .[0:500]), merged_err: ($gerr | .[0:500]),
      local: $l[0], merged_dhc: ($m[0] | with_entries(select(.key | startswith("DHC-")))), merged_count: ($m[0] | length)}' >> "$w/localdb.jsonl"
done
post_check "f67 localdb" "the four kin-openapi records, alone and merged" "$w/localdb.jsonl"
