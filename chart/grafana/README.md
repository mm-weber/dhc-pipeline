# grafana (hardened adaptation)

Upstream chart `grafana` from https://grafana-community.github.io/helm-charts, at the exact
version and archive sha256 [`chart.yaml`](chart.yaml) pins (Renovate moves both,
so they are not quoted here), consumed unmodified (Req 4.1; finding F15). All deltas live in
[`config/values-hardened.yaml`](config/values-hardened.yaml) and are applied
with `-f`; no upstream template is edited, forked, or patched.

Render: pull the pinned archive, check its sha256, render the checked file:

```bash
c=chart/grafana
d=$(mktemp -d)
helm pull grafana --repo https://grafana-community.github.io/helm-charts \
  --version "$(yq -r '.upstream.version' $c/chart.yaml)" --destination "$d"
tgz=$(ls "$d"/*.tgz)   # the single .tgz helm pull wrote
echo "$(yq -r '.upstream.sha256' $c/chart.yaml)  $tgz" | sha256sum -c -
helm template dhc-grafana "$tgz" -f $c/config/values-hardened.yaml
```

(`scripts/render-chart.sh chart/grafana` does the same, the way CI runs it;
the e2e installer installs the same checked file. The manual's "Bumping a chart
pin by hand" says how the version and the sha256 move together.)

**Where the chart lives:** Grafana's own repository, https://grafana.github.io/helm-charts,
handed the chart over to grafana-community on 2026-01-30. The old address ends at
10.5.15, marked deprecated, so Renovate had nothing to offer from there. This
catalogue's pin moved from there to 15.5.4 in pull request #594.

**Version note:** we pin the chart for its templates and override the image with
our hardened grafana build (the exact pin lives in
`config/values-hardened.yaml`, kept current by Renovate's chart-pin manager).
The chart's own default can be another grafana version (chart 15.5.4 brings
13.4.1, this catalogue deployed 13.1.7 on it); the e2e HTTP-health probe
validates our build on its templates.

**Upstream authenticity:** the image comes from `image/grafana/`, whose source
is declared `cross-origin-checksum`. Grafana publishes no signature for its
tarballs, so "verified" here means that the grafana.com versions API and the
`dl.grafana.com` sidecars state the same per-architecture checksum, checked
before any bump is written, at PR time and daily (Req 3.8 to 3.10). That is
agreement of independent origins, not a signature.

## Deviations from upstream defaults

| Change | Why | Requirement |
|---|---|---|
| `image` → the digest-pinned catalogue tag `config/values-hardened.yaml` carries (registry/repository/tag; the digest rides on `tag`; Renovate moves it) | Deploy the hardened catalogue build, not upstream `docker.io/grafana/grafana`; digest-pinned. The chart's bare-hex `sha:` field is deliberately unused: Renovate's chart-pin manager (task 8.7) writes digests as `sha256:<hex>`, and the chart strips a trailing `@sha…` from the tag for its version label (`_helpers.tpl`), so the tag carries the digest the same way valkey's does | Req 4.2 |
| `securityContext.runAsUser/runAsGroup/fsGroup: 65532` | The chart defaults to grafana's UID **472**; our runtime image runs as 65532 | Req 4.3 |
| `containerSecurityContext.readOnlyRootFilesystem: true` | The chart's default since 13.0.0, stated so a changed default cannot drop it; the rest (drop-ALL caps, `allowPrivilegeEscalation: false`, seccomp RuntimeDefault) are chart defaults and merge in | Req 4.3 |
| `initChownData.enabled: false` | It chowns the data dir via a **busybox shell** init container; with an emptyDir data volume + `fsGroup`, the kubelet sets ownership, so it's unnecessary — and our images ship no shell (see compat note) | Req 4.5, Req 4.6 |
| `testFramework.enabled: false` | Renders a Helm-test Pod from a non-catalogue `bats` image; disabled so the policy gate only sees catalogue images | Req 4.6 |
| `extraVolumes`/`extraVolumeMounts`: emptyDir at `/var/log/grafana` | Grafana's logs path (`GF_PATHS_LOGS`), from the definition's writable-path inventory: the chart logs to the console, the mount is there for a deployer who turns the file logger on. `/tmp` is the chart's own since 13.0.0 | Req 4.4 |

## Writable-path inventory → volumes (Req 4.4)

Under `readOnlyRootFilesystem: true`, every path the runtime writes to is backed
by a volume (verified in the rendered manifests):

| Path | Backed by |
|---|---|
| `/var/lib/grafana` (data, plugins) | chart `storage` emptyDir (persistence off) |
| `/var/lib/grafana-search` (search index) | chart `search` emptyDir |
| `/tmp` | chart `tmp` emptyDir |
| `/var/log/grafana` (only with the file logger on) | overlay emptyDir |
| `/etc/grafana/grafana.ini`, `provisioning/` | read-only config mounts / baked-in dirs — grafana reads, never writes |

## Compat-variant decision (Req 4.5)

**No `-compat` variant is needed.** The upstream chart's shell dependencies are
confined to *optional helper containers* — `initChownData` (busybox chown),
`testFramework` (bats), and `downloadDashboards` (curl/sh) — all of which this
overlay disables or leaves off. The **main grafana container runs our shell-less
image's entrypoint (`grafana server …`) directly**: the chart does not override
`command`/`args`, so it does not wrap grafana in `/run.sh` or a shell the way a
naive adaptation might assume. A shell-bearing `-compat` grafana image would only
be warranted if we needed those helpers (e.g. sidecar-provisioned dashboards),
which the hardened baseline does not.

Verified: `kyverno apply` with the digest, registry and restricted Pod Security
policies passes on the rendered manifests, with no non-catalogue images and no
shell init containers.
