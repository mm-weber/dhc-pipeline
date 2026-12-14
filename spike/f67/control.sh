#!/usr/bin/env bash
# One small program per Go release (task 1.4): built by that release with its
# symbol table and with -s -w, and an objcopy --strip-all copy of the first.
# The probe on each: the address the symbol table names (route A) against the
# address the stripped route finds (route B).
set -uo pipefail
. spike/f67/lib.sh
w="$RUNNER_TEMP/f67/control"; mkdir -p "$w"; : > "$w/control.jsonl"
for v in go1.20.14 go1.21.13 go1.22.12 go1.23.12 go1.24.13 go1.25.14 go1.26.11 go1.27.5; do
  t0=$(now); GOTOOLCHAIN=$v go version > "$w/$v.version" 2>&1; drc=$?; t1=$(now)
  ( cd spike/f67/ctl && GOTOOLCHAIN=$v CGO_ENABLED=0 go build -trimpath -o "$w/$v-full" . \
    && GOTOOLCHAIN=$v CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o "$w/$v-sw" . ) > "$w/$v.build" 2>&1; brc=$?
  cp "$w/$v-full" "$w/$v-stripcopy" 2>/dev/null && objcopy --strip-all "$w/$v-stripcopy"
  for k in full sw stripcopy; do "$RUNNER_TEMP/f67probe" "$w/$v-$k" > "$w/$v-$k.probe" 2>&1; done
  a=$(sed -n 's/^route A: go:func\.\* = \(0x[0-9a-f]*\), at moduledata+\([0-9]*\)$/\1 \2/p' "$w/$v-full.probe" | head -1)
  bf=$(sed -n 's/^route B: moduledata at [^,]*, go:func\.\* = \(0x[0-9a-f]*\)$/\1/p' "$w/$v-full.probe" | head -1)
  bs=$(sed -n 's/^route B: moduledata at [^,]*, go:func\.\* = \(0x[0-9a-f]*\)$/\1/p' "$w/$v-stripcopy.probe" | head -1)
  bw=$(sed -n 's/^route B: moduledata at [^,]*, go:func\.\* = \(0x[0-9a-f]*\)$/\1/p' "$w/$v-sw.probe" | head -1)
  jq -n --arg v "$v" --arg ver "$(cat "$w/$v.version")" --argjson dl_ms "$(ms "$t0" "$t1")" --argjson drc "$drc" --argjson brc "$brc" \
    --arg a "$a" --arg bf "$bf" --arg bs "$bs" --arg bw "$bw" \
    --rawfile full "$w/$v-full.probe" --rawfile sw "$w/$v-sw.probe" --rawfile sc "$w/$v-stripcopy.probe" --rawfile build "$w/$v.build" \
    '{release: $v, go_version: $ver, toolchain_ms: $dl_ms, download_rc: $drc, build_rc: $brc,
      routeA_full: $a, routeB_full: $bf, routeB_stripcopy: $bs, routeB_sw: $bw,
      agree_stripcopy: (($a | split(" ")[0]) == $bs and $bs != ""), agree_full: (($a | split(" ")[0]) == $bf and $bf != ""),
      build_log: ($build | .[0:300]),
      probe_full: ($full | split("\n") | map(select(startswith("route") or startswith("functions") or startswith("symbol") or startswith("no prog") or startswith("InlineTree")))),
      probe_sw: ($sw | split("\n") | map(select(startswith("route") or startswith("functions") or startswith("no prog") or startswith("InlineTree")))),
      probe_stripcopy: ($sc | split("\n") | map(select(startswith("route") or startswith("functions") or startswith("no prog") or startswith("InlineTree"))))}' >> "$w/control.jsonl"
done
post_check "f67 control" "one program per Go release, kept and stripped" "$w/control.jsonl"
