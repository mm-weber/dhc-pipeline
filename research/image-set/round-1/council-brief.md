QUESTION
Which images (named, and what "shape" of image) should dhc-pipeline carry as its reference set when it is cut into a copyable successor and this repo is archived? Goals of the owner: (1) images where the fix ships BEFORE the official upstream image has it, (2) hugely popular images, (3) maximum utility, (4) the severity aperture widened from CRITICAL+HIGH to include MEDIUM and LOW, (5) therefore a SMALL set.

WHAT IT IS
A one-maintainer hardened-image pipeline: definitions built from pinned source on Docker Hardened Images (DHI) build tooling, Alpine 3.23, nonroot, no shell; signed, SBOM, OpenVEX, SLSA provenance; PR scan gate; daily rescan that opens an issue per CVE; Renovate; charts + kind e2e tests per image. Product value in the owner's words: "safely able to say we CAN or CANNOT trust image A at time X and this is WHY." The successor is a new repo seeded from the cleaned tree, meant to be copied; each copier picks the definitions they want. This repo stops publishing once archived. Remaining work before the cut: a few triage/notice tasks (26.7, 26.8, 30.x), nothing about images.
Current set: hardened-app (own demo Go service), cert-manager controller/webhook/cainjector (Go, compiled from source), valkey + valkey-compat (C, from source), grafana (REPACKAGED official tarball, not compiled).
Every image added needs: definition, product record, smoke check, chart with probe, e2e, Renovate rule, and daily triage. A chart can deploy several images.

HOW IT FIXES BEFORE UPSTREAM TODAY
Compile from source with a newer Go toolchain, and/or a tracked "go/bump" step that lifts one vulnerable module between upstream releases, with a logged exit condition. cert-manager carries three such bumps now. For grafana this is impossible (prebuilt binary).

MEASURED 2026-12-26 (Trivy, all severities, amd64; findings that ALREADY have a fix available; H=HIGH M=MED L=LOW)
Go 1.27.5 (security release) came out 2026-12-08. This repo shipped it for cert-manager on 2026-12-17.
- node-exporter 1.13.1 (built Go 1.27.4): 6H 2M 1 unknown; 7 distinct advisories
- prometheus :latest, released 2026-12-11, still Go 1.27.4: 6H 2M; 6 distinct
- alertmanager 0.35.1: 7H 3M 1 unknown; 9 distinct
- postgres-exporter 0.21.1: 6H 2M 1 unknown
- coredns 1.15.0 release binary (Go 1.27.3, released 2026-10-21): about 14 real fixable; PLUS 14 false positives because the scanner misreads the binary's own version
- gosu 1.20, the helper binary the official postgres:18 alpine image downloads: 66 fixable (1C 29H 32M 4L), built with Go 1.24.6. Its SECURITY.md says it does not rebuild for CVEs in code it never calls. A nonroot postgres image does not need gosu at all.
- configmap-reload 0.15.0 (last release 2025-04): 77 fixable (1C 30H 37M 4L)
- traefik 3.8.3 and docker distribution 3.1.5: 0 in the Go binary; 3H 6M 3L all from Alpine busybox
- nginx-unprivileged stable-alpine: 9H 7M 3L, busybox + zlib
- redis_exporter, otel-collector-contrib, k8s-sidecar, upstream valkey 9.2.2-alpine: 0
- minio (abandoned upstream since 2025-10; module list only): 103 fixable
- CloudNativePG postgres 18 on DEBIAN trixie: 442 findings, 193 distinct, 0 with a fix available, 154 of them LOW
- OURS at all severities: valkey 0; cert-manager-controller 1 distinct MEDIUM (otel, fix published 2026-11, invisible today because the aperture is HIGH+); grafana 8H 2M 1 unknown distinct, none of which we can fix ourselves
Not measured: Docker Hub pull counts, official redis/nginx/postgres Hub images (firewall). kube-state-metrics and metrics-server: module list only (18 and 4).

AWKWARD FACT
Docker's own free DHI catalogue already has 945 images including every candidate here, and rebuilds them within days (e.g. node-exporter 1.13.1 rebuild r6 on 2026-12-19).
