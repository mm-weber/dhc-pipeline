QUESTION
A one-maintainer hardened-image pipeline is about to be cut into a copyable template; this repo is then archived. Which image or images (at most two) should be ADDED to its reference set first, and in what order? Goals: fix ships BEFORE the official image has it; hugely popular; maximum utility; severity range widened to include MEDIUM and LOW; small set.

THE PRODUCT
Per image: compiled from pinned source on Docker Hardened Images (DHI) tooling, Alpine, nonroot, no shell, signed, SBOM, OpenVEX, daily rescan, chart + cluster test. Value in the owner's words: "safely able to say we CAN or CANNOT trust image A at time X and this is WHY." Current set: own demo Go service, cert-manager (3 images), valkey (2), grafana (repackaged download, cannot be fixed by us). Each new image costs a definition, chart, cluster test, update rule and daily triage.

MEASURED 2026-12-26 (Trivy, all severities; DISTINCT advisories with a fix already available; H/M/L, U=unknown). Go 1.27.5 / 1.26.12 security releases: 2026-12-08.
Round 1
- coredns 1.15.0 (release binary, Go 1.27.3, 2026-10-21): 12 distinct, plus 14 scanner false alarms from a misread version. Cluster DNS, 14.5k stars. Releases 4-9 weeks apart. Passes the repo's strict pod rules (19 of 19, run).
- prometheus (2026-12-11): 6 distinct. 68k stars. Has a web UI.
- node-exporter 1.13.1: 7 distinct, but its chart FAILS 3 of the 19 rules (host network, host paths).
- redis_exporter, otel-collector-contrib, upstream valkey: 0.
Round 2 (new)
- oauth2-proxy 7.15.6 (release binary, Go 1.26.10, 2026-11-05): 7 distinct (4H 2M 1U). Login gate in front of web apps, usually internet-facing. 15.5k stars, MIT. Last releases: Mar, Apr, Jun, Aug, Oct, Nov. No dependency commit seen on main since 2026-11-08. Chart passes 19 of 19 (run). REBUILT here with Go 1.27.5 and two library bumps, no source change: 7 -> 0 findings, and it runs (health, allow, deny, login redirect all correct).
- jaeger 2.23.0 (2026-11-05): 13 distinct (7H 5M 1U), web UI, 23.6k stars.
- kyverno 1.20.0 (2026-11-02): 12 distinct (7H 4M 1U), 8.5k stars, several images in one chart; the repo already uses kyverno as its own gate.
- pushgateway 1.11.4: 24 distinct, 3.4k stars. loki 3.6.24: 6, AGPL, 29.7k stars. reloader: 6. blackbox: 6. trivy image: 16.
- argocd 3.6.7: 4 distinct (1H 2M 1U), 24.9k stars, web UI, bundles git, helm, kustomize. gitea: 5 (2H 2M 1U), 59.9k stars, web UI, needs git.
- vaultwarden alpine (Rust, 73k stars): 7, all from Alpine's busybox and zlib, none in the program.
- etcd, nats-server, opa, cloudflared, external-secrets: 0.
- ingress-nginx: ARCHIVED upstream since March 2026, so any fix would be ours forever. 19.4k stars. Not scanned.
NOT MEASURED: Docker Hub pull counts; official redis, nginx, postgres, memcached Hub images (firewall). coredns rebuild still compiling.
AWKWARD: Docker's own free DHI catalogue already carries oauth2-proxy, coredns, argocd, kyverno, jaeger, memcached and rebuilds within days.
