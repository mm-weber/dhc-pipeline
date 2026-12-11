#!/usr/bin/env bash
# Scratch helpers of the F67 phase 1 spike (track go-function-presence_20261210,
# task 23.2). Never merged; quoted in the phase's note under data/.
now() { date +%s%N; }
ms() { echo $(( ($2 - $1) / 1000000 )); }
LEVELS='[ .[] | .finding? // empty | {id: .osv, t: .trace[0]} ]
  | group_by(.id)
  | map({key: .[0].id, value: {
      level: (if any(.[]; (.t.function // "") != "") then "symbol"
              elif any(.[]; (.t.package // "") != "") then "package" else "module" end),
      fns: ([ .[] | select((.t.function // "") != "") | ((.t.receiver // "") | ltrimstr("*")) as $r
              | if $r == "" then {c: (.t.package + "." + .t.function), v: [.t.package + "." + .t.function]}
                else {c: (.t.package + "." + $r + "." + .t.function),
                      v: [.t.package + ".(*" + $r + ")." + .t.function, .t.package + "." + $r + "." + .t.function]} end ] | unique_by(.c)) }})
  | from_entries'

JOIN='($t | split("\n") | map(select(. != "") | split("\t") | {(.[0]): .[1]}) | add // {}) as $s
  | [ $lv[0] | to_entries[] | select($sel == "changed" and .value.level != ($a[0][.key].level // "none") or $sel == "symbol" and .value.level == "symbol") | .value.fns[] ]
  | unique_by(.c)
  | map({fn: .c, table: (if (.c | test("\\[")) then "generic, not compared"
                         else ([.v[] | $s[.] // "absent"] | if any(. == "standalone") then "standalone" elif any(. == "inlined only") then "inlined only" else "absent" end) end)})'

post_check() { # name title file
  local body="$RUNNER_TEMP/check.json" size
  size=$(wc -c < "$3")
  jq -n --arg name "$1" --arg sha "$GITHUB_SHA" --arg title "$2" \
    --arg summary "$(wc -l < "$3") line(s), $size bytes$( [ "$size" -gt 60000 ] && echo ', TRUNCATED to 60000')" \
    --rawfile text <(head -c 60000 "$3") \
    '{name: $name, head_sha: $sha, status: "completed", conclusion: "neutral",
      output: {title: $title, summary: $summary, text: $text}}' > "$body"
  gh api "repos/$GITHUB_REPOSITORY/check-runs" --method POST --input "$body" --jq .id \
    || echo "::warning::f67: check run '$1' not posted"
}

measure_bin() { # binary label out-file
  local bin="$1" label="$2" out="$3" work="$RUNNER_TEMP/f67/work/$2"
  mkdir -p "$work"
  local gover symtab t0 t1 t2 t3 t4 t5 t6 t7 t8 t9 prc gb ga orc irc addr_a addr_b off size rsize
  gover=$(go version "$bin" | awk '{print $NF}')
  if readelf -S "$bin" | grep -q ' \.symtab'; then symtab=true; else symtab=false; fi
  t0=$(now); "$RUNNER_TEMP/f67probe" "$bin" > "$work/probe.txt" 2>&1; prc=$?; t1=$(now)
  addr_b=$(sed -n 's/^route B: moduledata at [^,]*, go:func\.\* = \(0x[0-9a-f]*\)$/\1/p' "$work/probe.txt" | head -1)
  addr_a=$(sed -n 's/^route A: go:func\.\* = \(0x[0-9a-f]*\), at moduledata+\([0-9]*\)$/\1/p' "$work/probe.txt" | head -1)
  off=$(sed -n 's/^route A: go:func\.\* = 0x[0-9a-f]*, at moduledata+\([0-9]*\)$/\1/p' "$work/probe.txt" | head -1)
  t2=$(now); govulncheck -mode=binary -format json "$bin" > "$work/before.json" 2> "$work/before.err"; gb=$?; t3=$(now)
  size=$(stat -c %s "$bin"); rsize=""; orc=""; irc=""; ga=0; t4=0; t5=0; t6=0; t7=0; t8=0; t9=0
  if [ "$symtab" = false ] && [ -n "$addr_b" ]; then
    t4=$(now); objcopy --add-symbol "go:func.*=${addr_b},global" "$bin" "$work/restored"; orc=$?; t5=$(now)
    cp "$bin" "$work/inplace"
    t6=$(now); objcopy --add-symbol "go:func.*=${addr_b},global" "$work/inplace"; irc=$?; t7=$(now)
    rsize=$(stat -c %s "$work/restored"); rm -f "$work/inplace"
    t8=$(now); govulncheck -mode=binary -format json "$work/restored" > "$work/after.json" 2> "$work/after.err"; ga=$?; t9=$(now)
  else
    cp "$work/before.json" "$work/after.json"; : > "$work/after.err"; ga=$gb
  fi
  jq -s "$LEVELS" "$work/before.json" > "$work/before.lv" 2>/dev/null || echo '{}' > "$work/before.lv"
  jq -s "$LEVELS" "$work/after.json" > "$work/after.lv" 2>/dev/null || echo '{}' > "$work/after.lv"
  jq -r --slurpfile a "$work/after.lv" 'to_entries[] | select(.value.level != ($a[0][.key].level // "none")) | .value.fns[].v[]' "$work/before.lv" | sort -u > "$work/names.txt"
  : > "$work/table.tsv"
  if [ -s "$work/names.txt" ]; then
    "$RUNNER_TEMP/f67probe" "$bin" "$work/names.txt" 2>/dev/null | sed -n 's/^  \(\S*\) *\(standalone\|absent\|inlined only\)$/\1\t\2/p' > "$work/table.tsv"
  fi
  # every row reported at symbol level after (or as shipped, with a symbol table): its functions and what the table says
  jq -r 'to_entries[] | select(.value.level == "symbol") | .value.fns[].v[]' "$work/after.lv" | sort -u > "$work/names-after.txt"
  : > "$work/table-after.tsv"
  if [ -s "$work/names-after.txt" ]; then
    "$RUNNER_TEMP/f67probe" "$bin" "$work/names-after.txt" 2>/dev/null | sed -n 's/^  \(\S*\) *\(standalone\|absent\|inlined only\)$/\1\t\2/p' > "$work/table-after.tsv"
  fi
  jq -n --rawfile t "$work/table.tsv" --slurpfile lv "$work/before.lv" --slurpfile a "$work/after.lv" --arg sel changed "$JOIN" > "$work/joined-changed.json"
  jq -n --rawfile t "$work/table-after.tsv" --slurpfile lv "$work/after.lv" --slurpfile a "$work/after.lv" --arg sel symbol "$JOIN" > "$work/joined-after.json"
  jq -n --arg lbl "$label" --arg gov "$gover" --argjson symtab "$symtab" \
    --arg addr_found "$addr_b" --arg addr_symtab "$addr_a" --arg offset "$off" \
    --argjson probe_rc "$prc" --argjson probe_ms "$(ms "$t0" "$t1")" \
    --argjson gv_before_rc "$gb" --argjson gv_before_ms "$(ms "$t2" "$t3")" \
    --argjson gv_after_rc "$ga" --argjson gv_after_ms "$(ms "$t8" "$t9")" \
    --arg restore_rc "$orc" --argjson restore_ms "$(ms "$t4" "$t5")" \
    --arg inplace_rc "$irc" --argjson inplace_ms "$(ms "$t6" "$t7")" \
    --argjson size "$size" --arg restored_size "$rsize" \
    --rawfile probe "$work/probe.txt" --rawfile berr "$work/before.err" --rawfile aerr "$work/after.err" \
    --slurpfile before "$work/before.lv" --slurpfile after "$work/after.lv" \
    --slurpfile jc "$work/joined-changed.json" --slurpfile ja "$work/joined-after.json" \
    '{label: $lbl, go: $gov, symtab: $symtab, addr_found: $addr_found, addr_symtab: $addr_symtab,
      offset_symtab: $offset, probe_rc: $probe_rc, probe_ms: $probe_ms,
      gv_before_rc: $gv_before_rc, gv_before_ms: $gv_before_ms, gv_after_rc: $gv_after_rc, gv_after_ms: $gv_after_ms,
      restore_rc: $restore_rc, restore_ms: $restore_ms, inplace_rc: $inplace_rc, inplace_ms: $inplace_ms,
      size: $size, restored_size: $restored_size,
      probe: ($probe | split("\n") | map(select(startswith("route") or startswith("functions") or startswith("go version") or startswith("symbol")))),
      gv_before_err: ($berr | .[0:400]), gv_after_err: ($aerr | .[0:400]),
      before: ($before[0] | map_values(.level)), after: ($after[0] | map_values(.level)),
      changed: [ $before[0] | to_entries[] | select(.value.level != ($after[0][.key].level // "none"))
                 | {osv: .key, before: .value.level, after: ($after[0][.key].level // "none"), n_functions: (.value.fns | length)} ],
      changed_functions: ($jc[0] | group_by(.table) | map({key: .[0].table, value: length}) | from_entries),
      changed_not_present: [ $jc[0][] | select(.table == "absent") | .fn ],
      symbol_functions: ($ja[0] | group_by(.table) | map({key: .[0].table, value: length}) | from_entries),
      symbol_not_present: [ $ja[0][] | select(.table == "absent") | .fn ] }' > "$work/row.json"
  cat "$work/row.json" >> "$out"
  post_check "f67 bin $label" "$label ($gover, symbol table $symtab)" "$work/row.json"
}
