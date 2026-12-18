#!/usr/bin/env bash
# step4_jq.sh: the recipe's jq program, raw and escaped, on the payload holding the
# declared value (JSON escape) and on the control payload without the character.
J=/tmp/claude-1000/s/301672268675/scratchpad/escapes/jq
for cp in 0085 2028 2029; do
  cd "$J/$cp"
  echo "== $cp payload as jq reads it: jq -c '.predicate.buildDefinition.externalParameters.workflow.ref | [length, (explode | .[-1])]' payload.json"
  jq -c '.predicate.buildDefinition.externalParameters.workflow.ref | [length, (explode | .[-1])]' payload.json; echo "rc=$?"
  for form in raw esc; do
    echo "== $cp $form literal as jq reads it: jq -nc '<literal> | [length, (explode | .[-1])]'"
    lit=$(grep -o '"refs/heads/main[^"]*")$' prog-$form.jq); lit=${lit%)}
    jq -nc "$lit | [length, (explode | .[-1])]"; echo "rc=$?"
    for pl in payload payload-without-char; do
      echo "== $cp $form on $pl.json :: jq -es \"\$(cat prog-$form.jq)\" $pl.json"
      jq -es "$(cat prog-$form.jq)" $pl.json; echo "rc=$?"
      echo "== $cp $form on $pl-envelope.json :: bash tail-$form.sh $pl-envelope.json (the README's two jq lines verbatim)"
      bash tail-$form.sh $pl-envelope.json; echo "rc=$?"
    done
  done
done
