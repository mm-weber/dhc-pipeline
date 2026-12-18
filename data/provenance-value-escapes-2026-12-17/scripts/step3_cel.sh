#!/usr/bin/env bash
# step3_cel.sh: every tiny policy, one kyverno apply each, against its character's Pod.
KV=/tmp/claude-1000/s/301672268675/scratchpad/escapes/scripts/kv
for cp in 0085 2028 2029; do
  for p in p3-payload-vs-bytes p5-cel-raw-char p1-lit-vs-bytes-raw p2-lit-vs-payload-raw p4-lit-shape-raw p1-lit-vs-bytes-esc p2-lit-vs-payload-esc p4-lit-shape-esc; do
    echo "== $cp $p :: kyverno apply /r/$cp/$p.yaml --resource /r/$cp/pod.yaml --detailed-results -t --remove-color"
    "$KV" apply /r/$cp/$p.yaml --resource /r/$cp/pod.yaml --detailed-results -t --remove-color 2>&1
    echo "rc=$?"
  done
done
