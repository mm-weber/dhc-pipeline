# valkey (hardened adaptation)

Upstream chart `valkey` from https://valkey-io.github.io/valkey-helm, at the exact
version and archive sha256 [`chart.yaml`](chart.yaml) pins (Renovate moves both,
so they are not quoted here), consumed unmodified (Req 4.1; finding F15). All deltas live in
[`config/values-hardened.yaml`](config/values-hardened.yaml) and are applied
with `-f`; no upstream template is edited, forked, or patched.

Render: pull the pinned archive, check its sha256, render the checked file:

```bash
c=chart/valkey
d=$(mktemp -d)
helm pull valkey --repo https://valkey-io.github.io/valkey-helm \
  --version "$(yq -r '.upstream.version' $c/chart.yaml)" --destination "$d"
tgz=$(ls "$d"/*.tgz)   # the single .tgz helm pull wrote
echo "$(yq -r '.upstream.sha256' $c/chart.yaml)  $tgz" | sha256sum -c -
helm template dhc-valkey "$tgz" -f $c/config/values-hardened.yaml
```

(`scripts/render-chart.sh chart/valkey` does the same, the way CI runs it;
the e2e installer installs the same checked file. The manual's "Bumping a chart
pin by hand" says how the version and the sha256 move together.)

**Version note:** this is the valkey project's own chart, so its appVersion
follows the server release (0.11.0 ships `9.1.1`, 0.12.0 ships `9.1.2`). The
image pin may run a patch ahead of it between a definition bump and the chart
bump that follows (Req 3.11); no structural skew, unlike
[`chart/grafana`](../grafana/README.md).

**Upstream authenticity:** the image comes from `image/valkey-compat/`, whose
source is declared `signed-commit` (a lightweight tag on a commit GitHub
verifies), checked before any bump is written and daily by the rescan
(Req 3.8, 3.10).

**Left to the deployer, on purpose:** ACL authentication (`auth.enabled` with
users or an existing secret), TLS (`tls.existingSecret`), replication mode,
persistence and the metrics exporter. Each needs a secret, a certificate, a
volume or a third-party image the catalogue cannot supply; the chart's install
notes say plainly when auth and persistence are off.

## Deviations from upstream defaults

| Change | Why | Requirement |
|---|---|---|
| `image` → digest-pinned `ghcr.io/mm-weber/dhc-copy/valkey:9.1.x-alpine3.23-compat@sha256:…` | Deploy the hardened catalogue build, not upstream `docker.io/valkey/valkey`; digest-pinned. The chart composes `registry/repository:tag` and strips a trailing `@sha` for its version label, so the digest rides on `tag` | Req 4.2 |
| `podSecurityContext.runAsUser/runAsGroup/fsGroup: 65532` | The chart defaults to **1000**, an account no catalogue image has | Req 4.3 |
| `podSecurityContext.runAsNonRoot: true` | Not a chart default at pod level. The container context already sets it, and the restricted Pod Security Standard of the policy gate (`policies/pod-security-vpol/` since 2026-12-16, task 22.5; `policies/require-nonroot.yaml` from 2026-12-02, finding F16) accepts it at either level as long as no container sets it false; stated at pod level so the pod says it once, as the gate before that date required | Req 4.3, Req 4.6 |
| `securityContext.runAsUser/runAsGroup: 65532` | Same UID move for the containers. The rest of the container-level restricted set (drop-ALL caps, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `runAsNonRoot: true`) is already upstream default and merges in — this chart arrives harder-by-default than grafana's. `seccompProfile: RuntimeDefault` is upstream default too, but at **pod** level only, and covers both containers from there | Req 4.3 |
| `readinessProbe.enabled: true` | Readiness is opt-in upstream (the container had none before 0.11.0), so the Service would route to a pod that has not answered yet. The handler is the chart's `valkey-cli ping` exec | Req 4.3 |
| `dataStorage.enabled: false` | Stated, not inherited — see below | Req 4.4 |

## Persistence off by default (Req 4.4)

`dataStorage.enabled: false` is also the upstream default; it is written down
anyway, for two reasons.

It **is** the writable-path answer. Under `readOnlyRootFilesystem: true` the one
path this workload writes — `/data`, holding the generated `valkey.conf`, the
init log, and any RDB/AOF — is backed by the chart's `valkey-data` volume, which
falls back to an `emptyDir` exactly when persistence is off. Turning persistence
on does not add a writable path; it changes what backs the same one.

And it is a decision, not an absence. A catalogue image ships the deployable
default, and durable storage is a deployment-time choice: a PVC binds the pod to
a node's storage class, changes the failure and upgrade story, and outlives
`helm uninstall` unless `keepPvc` says otherwise. A cache that survives eviction
is worth opting into deliberately. Stating the value means an upstream default
flip shows up as a diff here rather than as a silently provisioned volume.

| Path | Backed by |
|---|---|
| `/data` (generated config, init log, RDB/AOF) | chart `valkey-data` emptyDir (persistence off) |
| `/scripts` | init-scripts ConfigMap, read-only |

## Compat-variant decision (Req 4.5)

**This chart deploys the `-compat` variant, and that is the one place the
hardened baseline gives ground.** Measured, not assumed:

The chart renders an **unconditional** init container (`templates/deploy_valkey.yaml`)
whose image is the *same* `valkey.image` value as the main container, running:

```yaml
command: [ "/scripts/init.sh" ]
```

`init.sh` (`templates/init_config.yaml`) opens `#!/bin/sh` and calls `date`,
`tee`, `mkdir`, `rm` and `cat` to generate `/data/conf/valkey.conf` — the file
the main container is then started with (`valkey-server /data/conf/valkey.conf`).
`image/valkey/` ships `alpine-baselayout-data`, `ca-certificates-bundle` and
`libssl3`: no shell, no coreutils. The init container fails to exec, and the pod
never starts.

No value reaches it. `extraInitContainers` **appends** to the built-in one
rather than replacing it, and there is no flag to disable it. Overriding the
main container's `command` would not help either — the config it needs would
still be missing.

So the decision is `image/valkey-compat/`: byte-identical to the runtime
definition plus one package, `busybox` — `/bin/sh` and every applet the script
calls, in one binary of symlinks. Not `coreutils`, not `bash`: nothing in the
script needs more than busybox provides.

What it costs, stated plainly: the deployed valkey has a shell, so this
workload gives up the "no interactive shell for an attacker" property that the
rest of the catalogue keeps, and `busybox` joins its CVE surface (scanned and
triaged like any other package — `triage/accepted-risk/valkey-compat.yaml` when
it comes to that). The runtime image remains the published default and the one
to deploy anywhere this chart is not involved, per the taxonomy rule in
[the user manual](../../docs/user-manual.md#the-variant-taxonomy): *deploy the least capable variant
that works.*

The alternative — a fork of the chart with the init container removed — was
rejected because Req 4.1 is the stronger constraint: consuming upstream
unmodified is the property this repo is demonstrating, and a fork trades a
recurring merge burden for a one-package image.

The decision itself is recorded as structured metadata in
[`chart.yaml`](chart.yaml) under `compat:` (task 11.4, Req 4.5): the variant,
the reason above in one paragraph, the upstream ask it waits on, `decided_at`
and `review_by`. It is a transfer: the ask, an init-container image value
defaulting to the main image, is filed as [valkey-io/valkey-helm#247](https://github.com/valkey-io/valkey-helm/issues/247)
(drafted in
[`triage/upstream/2026-08-25-valkey-helm-init-container-image.md`](../../triage/upstream/2026-08-25-valkey-helm-init-container-image.md),
with the measurement re-runnable by
[`checks/valkey-helm-init-container.sh`](../../triage/upstream/checks/valkey-helm-init-container.sh));
once upstream ships it, the runtime image can carry this chart and the variant
retires. `scripts/lint-compat.sh` fails validate the day after `review_by`
(Req 4.8), and the daily rescan reports the lapse (Req 4.9), so the shell is
never simply forgotten. `review_by` is at most `compat_ceiling` days after
`decided_at` (`catalogue-policy.yaml`, 92 today) and `decided_at` is not
after today (finding F17): today's record, 2026-12-18 to 2027-03-20 (92
days, the ceiling), passes; moving `review_by` to 2027-03-25 without a new
`decided_at` fails, 97 days after the decision. Inside the ceiling a moved `review_by` needs a new decision too:
validate compares each pull request and each push to `main` with its base
(the owner's option B of 2026-12-02), so 2026-12-24 moved alone to
2027-02-23, `decided_at` still 2026-11-23, is refused with "review_by moved
from 2026-12-24 to 2027-02-23 but decided_at stayed 2026-11-23; record a new
decision"; a re-decision with `decided_at` 2026-12-20 and `review_by`
2027-03-20 passes.

**Re-decided 2026-11-23, for one month.** The first decision (2026-08-25)
ran to 2026-11-24. Measured again on the chart's 1.0.0 release (2026-11-13,
`checks/valkey-helm-init-container.sh`): `templates/_pod.tpl` still renders the
init container unconditionally, from the main container's image, running
`/scripts/init.sh`; the shell is still needed. Upstream agreed to the ask
(#247, 2026-09-22) and the pull request for it,
[valkey-io/valkey-helm#263](https://github.com/valkey-io/valkey-helm/pull/263),
waited for the 1.0 restructuring, which merged on 2026-10-20 without it; the pull
request now needs a rebase onto 1.0. The owner kept the variant and chose a short
date, 2026-12-24, so the rebase is made and the maintainer asked to take it
within the month; the next re-decision reads where #263 stands.

**Re-decided 2026-12-18, for 92 days, the ceiling.** Measured on the chart's
newest release, 1.1.1 (2026-12-09), with `helm pull` and `helm template` on its
default values: `templates/_pod.tpl` still renders the init container `init`
unconditionally, from the main container's image (both
`docker.io/valkey/valkey:9.2.2` in that render), running `/scripts/init.sh`,
which starts `#!/bin/sh`; the shell is still needed. The chart this catalogue
pins, 0.12.1, reads the same through
`checks/valkey-helm-init-container.sh 0.12.1`; that script reads the 0.x layout
only, and on 1.1.1 it finds the init container nowhere, so 1.1.1 was read by
hand. #263 was rebased onto chart 1.0 and marked ready for review on 2026-11-23;
the maintainer has not answered since, and 1.1.0 (2026-12-01) and 1.1.1 shipped
without it. With no release in sight that carries it, the owner renewed for the
longest period the policy allows.

## e2e probe (Req 5.5)

`probeValkey` (`test/e2e/probes_test.go`) runs a Job that writes a key and
asserts that reading it back returns what was written — a server that answers
`PING` but stores nothing fails it. The Job takes its image from the live
Deployment, so it can only ever exercise the image actually running, and it uses
`sh -c` so that `test` decides the exit code rather than `valkey-cli`'s exit
status for an error reply. The shell is free here for the same reason it is
required above.
