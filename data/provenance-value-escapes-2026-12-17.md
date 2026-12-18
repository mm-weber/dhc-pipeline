# FR-1 measurement: U+0085, U+2028 and U+2029 in the five provenance values

Track `provenance-value-escapes_20261217`, FR-1. Measured 2026-12-17 (UTC 23:00 to 23:25)
on a detached worktree of `origin/main` at `7452e8a61ce90f49f719500ada06a288bd5a4afe` (#556),
in the devcontainer. The scripts and the Kyverno, jq and smoke-parser outputs are kept beside this
note in `data/provenance-value-escapes-2026-12-17/` with a `SHA256SUMS`; the paths below
under `$E` name where they were made. The rendered trees (`$E/out`, 3 MB of copies of
README.md and the manual) are not kept: `scripts/` renders them again. Nothing was run against the registry: every Kyverno run was
`docker run --rm --network none` on the local `alpine:latest`; the one registry call
the rendered image policy attempts by itself failed with `network is unreachable`.

## Tool versions

| Tool | Version | Note |
| --- | --- | --- |
| python3 | 3.11.2, UTF-8 mode on | runs the renderer |
| PyYAML | 6.0 (pure-Python `SafeLoader` via `yaml.safe_load`) | CI pins 6.0.4 (`.github/requirements-ci.txt`); 6.0.4 not measured |
| yamllint | 1.38.0, repo config `.yamllint.yaml` | the same version CI pins |
| jq | jq-1.6 (`/usr/bin/jq`) | the runner's jq not measured |
| kyverno | v1.20.0, commit f666af06e9bd, binary sha256 `26054ccd42f4f1ed0b0cc3187c0907148884f2f30b93e69849a782e6714ef488` | `/workspace/tmp/dhc-kyverno-phase1-20261215/bin/k1.20.0/kyverno` |
| alpine | 3.23.4, `sha256:5b10f432ef3d...` | container for kyverno only |
| bash | 5.2.15 | runs the recipe's jq lines |

## How each reading was taken

Paths: `E=/tmp/claude-1000/s/301672268675/scratchpad/escapes`, tree `$E/tree`, scripts in
`$E/scripts/`, outputs in `$E/out/`, `$E/kyverno/`, `$E/jq/`, `$E/smoke/`.

- **C0 worktree.** `git -C /workspace/repos/dhc-pipeline/main worktree add --detach $E/tree origin/main`;
  baseline `bash scripts/render-verification.sh --check $E/tree` exit 0.
- **C1 declaration and render** (`scripts/step1_render.sh <cp>`): `release.provenance: report`
  becomes `required`, and `ref: refs/heads/main` becomes `ref: "refs/heads/main\u2028"` (the YAML
  escape, so PyYAML loads the character; read back as `'refs/heads/main\u2028'`, 16 code points).
  Then `bash scripts/render-verification.sh $E/tree` and `bash scripts/render-verification.sh --check $E/tree`.
  A control rendering with `required` and the ordinary ref is kept in `out/plain/`.
- **C2 escaped copy** (`scripts/make_escaped.py`): a second copy of the rendered policy, README.md
  and user-manual.md with the one raw character replaced by `\u0085` / `\u2028` / `\u2029`, asserted
  equal to what `json.dumps(value)` (ensure_ascii=True) writes.
- **C3 PyYAML**: `python3 scripts/step2_pyyaml.py <policy>`: `yaml.safe_load`, then the repr of the
  last validation's expression from `workflow.ref` on.
- **C4 yamllint** (validate.yml's gate): `yamllint -c tree/.yamllint.yaml -f parsable <policy>`; and once
  `yamllint .` in the tree with the raw rendering in place.
- **C5 Kyverno, rendered policy** (`scripts/kv` = the docker wrapper):
  `kyverno apply /o/<cp>/<form>/verify-catalogue-images.yaml --resource /r/pod-image.yaml --detailed-results -t --remove-color`,
  the Pod's image being the catalogue's control digest `ghcr.io/mm-weber/dhc/grafana@sha256:46607ae2...`;
  the same with `-v 6` to see the loader's log. Sensitivity control: the ordinary rendering with its
  ref literal broken to `"refs/heads/main\u20"` (`out/broken/`).
- **C6 Kyverno, CEL comparison** (`scripts/make_cel.py`, `scripts/step3_cel.sh`): tiny ValidatingPolicies,
  no images, written in the rendered block-scalar style (`- expression: >-`), the literal cut byte for byte
  from the rendered (raw) or hand-escaped (esc) policy; one `kyverno apply <policy> --resource /r/<cp>/pod.yaml --detailed-results -t --remove-color` each.
  The Pod carries the declared value in an annotation, `dhc-ref: "refs/heads/main\u2028"`. The reference
  for the declared value is built from the character's UTF-8 bytes, `"refs/heads/main" + string(b"\xe2\x80\xa8")`,
  so it does not go through string-literal escapes.
  - P1 `(<bytes reference> == <literal>)`
  - P2 `(object.metadata.annotations["dhc-ref"] == <literal>)`, the payload comparison
  - P3 `(object.metadata.annotations["dhc-ref"] == <bytes reference>)`, control: the Pod holds the declared value
  - P4 `(false && <literal> == <literal>)` with `messageExpression` `"size=" + string(size(<literal>)) + " bytes=" + string(size(bytes(<literal>)))`, always fails, prints the literal's shape
  - P5 isolating reading: the expression as a YAML double-quoted scalar whose CEL literal holds the raw
    character through YAML's own `\u` escape, so CEL is handed the raw character
  - P1n negative control: P1 with the literal `"refs/heads/main"` (no character); its message comes from the unchanged messageExpression
- **C7 jq** (`scripts/make_jq.py`, `scripts/step4_jq.sh`): the program cut from the rendered README line
  (`jq -es '<program>'`), run as `jq -es "$(cat prog-<form>.jq)" payload.json` on an in-toto statement
  whose predicate holds the five declared values, the ref written `"refs/heads/main\u2028"` (JSON escape);
  and the README's two jq lines verbatim in bash (`bash tail-<form>.sh payload-envelope.json`, the statement
  base64-wrapped as cosign prints it). Control payload without the character. The literal itself:
  `jq -nc '<literal> | [length, (explode | .[-1])]'`.
- **C8 Markdown** (`scripts/step5_md.py`): the block between the markers in README.md and user-manual.md,
  read as text split on `"\n"` alone, by `str.splitlines()`, and by `io` `readlines()` (the renderer's own splice).
- **C9 consumer-smoke's parser**: the python block of `scripts/consumer-smoke.sh` (lines 108 to 141,
  which reads the recipe with `m.group(1).splitlines()`), cut verbatim to `$E/smoke/extract.py`, run as
  `python3 extract.py <README.md> <ref> <steps>`, then `bash -n` on the last two steps.

## U+0085 (next line)

| Reader | Written raw (as rendered today) | Written escaped (`\u0085`) |
| --- | --- | --- |
| C1 render | exit 0, `render-verification: rendered policies/verify-catalogue-images.yaml, policies/restrict-registries.yaml and 2 snippet(s) from catalogue-policy.yaml`; `--check` exit 0. The line reads `...workflow.ref == "refs/heads/main` + bytes `c2 85` + `")` | not produced by the renderer (hand copy, C2) |
| C3 PyYAML `safe_load` | `ScannerError while scanning a quoted scalar in line 82, column 1: found unexpected end of stream in line 85, column 1` (the character ends the block scalar, `")` starts a quoted scalar at column 1) | loads; `'workflow.ref == "refs/heads/main\\u0085")'` (the six ASCII characters, the CEL text as meant) |
| C4 yamllint | exit 1, `85:1: [error] syntax error: found unexpected end of stream (syntax)` | exit 0 |
| C5 Kyverno, rendered policy | exit 0, `Applying 0 policy rule(s) to 1 resource(s)...`, nothing else at default verbosity; `-v 6`: `Non-fatal parsing error for single document error="failed to parse document (failed to parse yaml: error converting YAML to JSON: yaml: line 85: found unexpected end of stream)"` | exit 1, 1 rule, `Error ... failed to evaluate policy: failed to get imagedata: Get "https://ghcr.io/v2/": ... network is unreachable`, the same as the ordinary rendering; loaded and compiled (the broken-literal control gives `failed to compile ... Syntax error` instead) |
| C6 P1 literal vs bytes | not loaded: exit 0, `Applying 0 policy rule(s)`; `-v 6`: `yaml: line 23: could not find expected ':'` | Pass |
| C6 P2 payload vs literal | not loaded (exit 0, 0 rules) | Pass |
| C6 P4 literal shape | not loaded (exit 0, 0 rules) | Fail as designed, `size=16 bytes=17` (the declared value: 16 code points, 17 UTF-8 bytes) |
| C6 controls | P3 payload vs bytes: Pass. P5 CEL handed the raw character: Pass. P1n literal without the character: Fail | (same) |
| C7 jq literal | `[16,133]` | `[16,133]` |
| C7 jq program on payload | `true`, exit 0 (control without the character: `false`, exit 1) | `true`, exit 0 (control: `false`, exit 1) |
| C7 README's jq lines in bash | `true`, exit 0 (control: `false`, exit 1) | `true`, exit 0 (control: `false`, exit 1) |
| C8 split on `\n` | 29 lines, the jq line whole | 29 lines, whole |
| C8 `str.splitlines()` | 30 lines, the jq line cut at the character | 29 lines, whole |
| C8 `readlines()` | 29 lines, whole | 29 lines, whole |
| C9 consumer-smoke's parser | 8 steps (7 with the ordinary ref); step 7 ends `...workflow.ref == "refs/heads/main`, `bash -n` exit 2 ``unexpected EOF while looking for matching `''``; step 8 (`")'   # SLSA provenance...`) `bash -n` exit 2 | 7 steps, `bash -n` exit 0 |

## U+2028 (line separator)

| Reader | Written raw (as rendered today) | Written escaped (`\u2028`) |
| --- | --- | --- |
| C1 render | exit 0, same message; `--check` exit 0. Bytes `e2 80 a8` before `")` | not produced by the renderer (hand copy, C2) |
| C3 PyYAML `safe_load` | `ScannerError while scanning a quoted scalar in line 82, column 1: found unexpected end of stream in line 85, column 1` | loads; `'workflow.ref == "refs/heads/main\\u2028")'` |
| C4 yamllint | exit 1, `85:1: [error] syntax error: found unexpected end of stream (syntax)`; `yamllint .` in the tree with this file in place: exit 1, same error (untouched tree: exit 0) | exit 0 |
| C5 Kyverno, rendered policy | exit 0, `Applying 0 policy rule(s) to 1 resource(s)...`; `-v 6`: `... yaml: line 85: found unexpected end of stream` | exit 1, 1 rule, registry error `network is unreachable`; loaded and compiled |
| C6 P1 literal vs bytes | not loaded (exit 0, 0 rules); `-v 6`: `yaml: line 23: could not find expected ':'` | Pass |
| C6 P2 payload vs literal | not loaded (exit 0, 0 rules) | Pass |
| C6 P4 literal shape | not loaded (exit 0, 0 rules) | Fail as designed, `size=16 bytes=18` |
| C6 controls | P3: Pass. P5: Pass. P1n: Fail | (same) |
| C7 jq literal | `[16,8232]` | `[16,8232]` |
| C7 jq program on payload | `true`, exit 0 (control `false`, exit 1) | `true`, exit 0 (control `false`, exit 1) |
| C7 README's jq lines in bash | `true`, exit 0 (control `false`, exit 1) | `true`, exit 0 (control `false`, exit 1) |
| C8 split on `\n` | 29 lines, whole | 29 lines, whole |
| C8 `str.splitlines()` | 30 lines, cut at the character | 29 lines, whole |
| C8 `readlines()` | 29 lines, whole | 29 lines, whole |
| C9 consumer-smoke's parser | 8 steps; steps 7 and 8 `bash -n` exit 2 (unmatched `'`, unmatched `"`) | 7 steps, `bash -n` exit 0 |

## U+2029 (paragraph separator)

| Reader | Written raw (as rendered today) | Written escaped (`\u2029`) |
| --- | --- | --- |
| C1 render | exit 0, same message; `--check` exit 0. Bytes `e2 80 a9` before `")` | not produced by the renderer (hand copy, C2) |
| C3 PyYAML `safe_load` | `ScannerError while scanning a quoted scalar in line 82, column 1: found unexpected end of stream in line 85, column 1` | loads; `'workflow.ref == "refs/heads/main\\u2029")'` |
| C4 yamllint | exit 1, `85:1: [error] syntax error: found unexpected end of stream (syntax)` | exit 0 |
| C5 Kyverno, rendered policy | exit 0, `Applying 0 policy rule(s) to 1 resource(s)...`; `-v 6`: `... yaml: line 85: found unexpected end of stream` | exit 1, 1 rule, registry error `network is unreachable`; loaded and compiled |
| C6 P1 literal vs bytes | not loaded (exit 0, 0 rules); `-v 6`: `yaml: line 23: could not find expected ':'` | Pass |
| C6 P2 payload vs literal | not loaded (exit 0, 0 rules) | Pass |
| C6 P4 literal shape | not loaded (exit 0, 0 rules) | Fail as designed, `size=16 bytes=18` |
| C6 controls | P3: Pass. P5: Pass. P1n: Fail | (same) |
| C7 jq literal | `[16,8233]` | `[16,8233]` |
| C7 jq program on payload | `true`, exit 0 (control `false`, exit 1) | `true`, exit 0 (control `false`, exit 1) |
| C7 README's jq lines in bash | `true`, exit 0 (control `false`, exit 1) | `true`, exit 0 (control `false`, exit 1) |
| C8 split on `\n` | 29 lines, whole | 29 lines, whole |
| C8 `str.splitlines()` | 30 lines, cut at the character | 29 lines, whole |
| C8 `readlines()` | 29 lines, whole | 29 lines, whole |
| C9 consumer-smoke's parser | 8 steps; steps 7 and 8 `bash -n` exit 2 | 7 steps, `bash -n` exit 0 |

## Side readings

- **Position does not help.** U+2028 in `builder_identity` (the first comparison, followed by `" &&`):
  render exit 0; PyYAML `ScannerError while scanning a simple key ... line 78, column 1: could not find expected ':' ... line 79, column 98`;
  Kyverno `-v 6` `yaml: line 79: could not find expected ':'`, `Applying 0 policy rule(s)`.
- **The declaration itself** (`scripts/side_declaration.py`, PyYAML on `ref: <value>`):

  | Written in catalogue-policy.yaml | U+0085 | U+2028 | U+2029 |
  | --- | --- | --- | --- |
  | plain, raw | `'refs/heads/main'` (dropped) | `'refs/heads/main'` (dropped) | `'refs/heads/main'` (dropped) |
  | double-quoted, raw | `'refs/heads/main '` (a space) | `'refs/heads/main\u2028'` | `'refs/heads/main\u2029'` |
  | single-quoted, raw | `'refs/heads/main '` (a space) | `'refs/heads/main\u2028'` | `'refs/heads/main\u2029'` |
  | double-quoted, `\u` escape | `'refs/heads/main\x85'` | `'refs/heads/main\u2028'` | `'refs/heads/main\u2029'` |
  | double-quoted, `\N` / `\L` / `\P` | `'refs/heads/main\x85'` | `'refs/heads/main\u2028'` | `'refs/heads/main\u2029'` |

- **What ensure_ascii=True does to other characters** (`scripts/side_other_chars.py`, block-scalar
  tiny policy, literal vs UTF-8 bytes reference, and jq):

  | Value ends in | Raw (today) | ensure_ascii=True |
  | --- | --- | --- |
  | U+00E9 `é` | Kyverno Pass, jq `true` | `\u00e9`: Kyverno Pass, jq `true` |
  | U+1F600 (outside the BMP) | Kyverno Pass, jq `true` | `\ud83d\ude00` (surrogate pair): Kyverno exit 1, `failed to compile policy side-1f600-esc ... ERROR: <input>:1:53` at the escape; jq `true` |

- **This repository's five values are ASCII**: `json.dumps(v) == json.dumps(v, ensure_ascii=False)` for all
  five on `origin/main`, so either change leaves today's rendered policy and recipe byte for byte as they are (FR-3).
- **Read, not run**: `policies/tests/kyverno-test.yaml` does not load `verify-catalogue-images`; `scripts/verify-catalogue.sh`
  (the daily proof) runs `kyverno apply` on the rendered policy and reads its report, so a policy dropped at load
  would leave the control without a result ("missing"), which that script counts as a failure. Not run here (it needs the registry).

## Not measured

GitHub's own Markdown rendering and copying the recipe from a browser; PyYAML 6.0.4 and the runner's jq;
the real admission of a real provenance attestation (needs the registry; P2 stands in for it).
