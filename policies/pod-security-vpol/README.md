# pod-security-vpol: the restricted Pod Security Standard, carried

The nineteen policy files in this folder are Kyverno's published policies
for the restricted Pod Security Standard, twelve of its baseline level and
seven of its restricted level, carried from upstream unedited. The chart gate
(`.github/workflows/chart.yml`) and the policy self-test (`policies/tests/`)
apply the folder whole. Nothing of this repository's own is written here
(FR-7 of track kyverno-policy-kinds_20261209; ADR 0006, point (b)).

## Source

- Repository: https://github.com/kyverno/policies
- Commit: `16957b00faccdec146dc85a6c62a6b27799ba912`
- Upstream folder: `pod-security-vpol/`, the policy file of each
  `baseline/<name>/` and `restricted/<name>/` folder; the test files upstream
  keeps beside each policy are not carried
- Licence: Apache-2.0, upstream's `LICENSE` at that commit; the text is in
  `LICENSES/Apache-2.0.txt`

| File | Upstream path |
| --- | --- |
| `disallow-capabilities-strict.yaml` | `pod-security-vpol/restricted/disallow-capabilities-strict/disallow-capabilities-strict.yaml` |
| `disallow-capabilities.yaml` | `pod-security-vpol/baseline/disallow-capabilities/disallow-capabilities.yaml` |
| `disallow-host-namespaces.yaml` | `pod-security-vpol/baseline/disallow-host-namespaces/disallow-host-namespaces.yaml` |
| `disallow-host-path.yaml` | `pod-security-vpol/baseline/disallow-host-path/disallow-host-path.yaml` |
| `disallow-host-ports.yaml` | `pod-security-vpol/baseline/disallow-host-ports/disallow-host-ports.yaml` |
| `disallow-host-probes.yaml` | `pod-security-vpol/baseline/disallow-host-probes/disallow-host-probes.yaml` |
| `disallow-host-process.yaml` | `pod-security-vpol/baseline/disallow-host-process/disallow-host-process.yaml` |
| `disallow-privilege-escalation.yaml` | `pod-security-vpol/restricted/disallow-privilege-escalation/disallow-privilege-escalation.yaml` |
| `disallow-privileged-containers.yaml` | `pod-security-vpol/baseline/disallow-privileged-containers/disallow-privileged-containers.yaml` |
| `disallow-proc-mount-strict.yaml` | `pod-security-vpol/restricted/disallow-proc-mount-strict/disallow-proc-mount-strict.yaml` |
| `disallow-proc-mount.yaml` | `pod-security-vpol/baseline/disallow-proc-mount/disallow-proc-mount.yaml` |
| `disallow-selinux.yaml` | `pod-security-vpol/baseline/disallow-selinux/disallow-selinux.yaml` |
| `require-run-as-non-root-user.yaml` | `pod-security-vpol/restricted/require-run-as-non-root-user/require-run-as-non-root-user.yaml` |
| `require-run-as-nonroot.yaml` | `pod-security-vpol/restricted/require-run-as-nonroot/require-run-as-nonroot.yaml` |
| `restrict-apparmor-profiles.yaml` | `pod-security-vpol/baseline/restrict-apparmor-profiles/restrict-apparmor-profiles.yaml` |
| `restrict-seccomp-strict.yaml` | `pod-security-vpol/restricted/restrict-seccomp-strict/restrict-seccomp-strict.yaml` |
| `restrict-seccomp.yaml` | `pod-security-vpol/baseline/restrict-seccomp/restrict-seccomp.yaml` |
| `restrict-sysctls.yaml` | `pod-security-vpol/baseline/restrict-sysctls/restrict-sysctls.yaml` |
| `restrict-volume-types.yaml` | `pod-security-vpol/restricted/restrict-volume-types/restrict-volume-types.yaml` |

## Held unedited

Each file is upstream's text at the commit above, byte for byte. `SHA256SUMS`
holds one line per file, written by `sha256sum` inside this folder and sorted
by name. `scripts/lint-carried.sh` fails validation naming each file that
differs from its line, has no line, or is named by a line but is missing
(Req 7.14). A carried file changed here would be this repository's text under
upstream's name, so such a failure is mended by restoring upstream's file,
never by writing a new checksum.

## The action

Upstream's policies set `validationActions: [Audit]`, and the files keep it.
The gate reads the command line's result, which is a failure for a pod that
breaks a control whatever the action says. A cluster that is to refuse such a
pod at admission takes the set from upstream and sets the action there, for
example to `Deny`.

## Moving to a newer commit

A hand step, never automatic (register row M35 of `docs/CONVENTIONS.md`): take the folder at the new commit, copy its
policy files over these (a policy upstream adds comes along, one it removes
goes), write `SHA256SUMS` again with `sha256sum` inside this folder, update
the commit and the table above, and run the self-test and the chart gate
under the pin before the pull request.
