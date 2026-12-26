## Council: which images to ship before archiving

**Your idea holds, with one limit:** "fixed before the official image" is achievable, but only for images we compile ourselves. "Fixed before anyone" is not: Docker's free hardened catalogue has 945 images, including every candidate I looked up. It rebuilt `node-exporter` on 2026-12-19. What sets this repo apart is the dated verdict with its evidence, plus a method people can copy.

**My recommendation: keep today's seven images, add only `coredns`, and widen the severity range first.**

### The right shape
- **Compiled from source, usually Go.** Go 1.27.5, a security release, came out on 2026-12-08. We shipped it in cert-manager on 2026-12-17. Prometheus released on 2026-12-11, still on 1.27.4.
- **Alpine, with few packages.** This keeps LOW manageable. A Debian-based Postgres 18 image shows 442 findings, 154 of them LOW, and none has a fix.
- **Slow upstream releases,** so our lead lasts.

### What I measured today
These findings already have a fix, but the upstream build doesn't include it:

| Image | HIGH | MEDIUM | LOW | Verdict |
|---|---|---|---|---|
| **coredns 1.15.0** | 8 | 5 | 0 | **Add** |
| prometheus (latest) | 6 | 2 | 0 | Next, if you want a second |
| node-exporter 1.13.1 | 6 | 2 | 0 | Blocked by our own chart rules |
| alertmanager 0.35.1 | 7 | 3 | 0 | Same lesson as prometheus |
| traefik 3.8.3 | 3 | 6 | 3 | All from Alpine's busybox, none in traefik |
| redis_exporter, valkey | 0 | 0 | 0 | Nothing to beat |

- **coredns:** I scanned the release binary, not its Docker Hub image. I left out 14 more findings that are false alarms, because the scanner misreads the binary's version.
- **Not measured:** Docker Hub pull counts and the official redis, nginx and postgres images, because the firewall blocks them. "Popular" rests on general knowledge: `coredns` is the standard DNS server in Kubernetes.

### The four voices
- **Architect (me, at first):** add `node-exporter`, `coredns` and `postgres`; drop `grafana`.
- **Skeptic:** add only `node-exporter`; drop `grafana` and `valkey-compat`.
- **Pragmatist:** add `node-exporter`, then `prometheus`; keep `grafana`.
- **Critic:** add only `node-exporter`; keep `grafana`.

**They changed my mind twice:**
- **Postgres is out.** The official image bundles a helper, `gosu`, with 66 fixable findings. Our image wouldn't need `gosu`, so we'd be removing it, not fixing faster. Postgres would also be the most expensive image to run.
- **Grafana stays** as the "cannot trust, and here is why" example. It is a prebuilt download, so we can't fix its 8 HIGH findings (raw scan, before our VEX statements).

**I overrule all three on `node-exporter`.** I checked its chart after they voted: by default it uses the host's network, processes and root disk, which our chart gate forbids. The `coredns` chart says its defaults meet those same strict rules.

### What your yes covers

**1. Widen the range to MEDIUM and LOW, before adding any image**
- **Today:** `CVE-2026-128085` (MEDIUM, in cert-manager-controller) has had a fix since November. Our pipeline doesn't report it, because it only looks at CRITICAL and HIGH.
- **You get:** it is reported and fixed. In the three images of ours I scanned, the wider range adds 1 MEDIUM in cert-manager-controller, 2 in grafana and none in valkey. There are no LOWs.
- **You give up:** a MEDIUM or LOW without a decision will now block a pull request. Grafana's two need a written decision, because we can't fix them.
- **Other choice:** stay at HIGH. That means no extra work, but this CVE stays invisible.

**2. Add `coredns` here, before the cut**
- **Today:** `CVE-2026-78661` (HIGH) was published on 2026-10-27. The latest `coredns` release, from 2026-10-21, still has it. Its recent releases came about 4 to 9 weeks apart.
- **You get:** a build with that fix before upstream has one, and the 14 false alarms as a real test of explaining a verdict.
- **You give up:** the archive date moves back by one onboarding (definition, chart, cluster test, daily triage). The lead also ends with the next `coredns` release, so we should claim it with a date. I haven't tried the build, or running it on port 53 without root.
- **Other choice:** `prometheus` is the better-known name, but it was released two weeks ago with a shorter list. It also has a web interface to build or take prebuilt.

I haven't changed the repo. The scan files are in `/tmp/claude-1000/s/522508479229/scratchpad/scan` and `/home/node/.cache/dhc-image-scan`, and can be deleted; `/tmp` is 94% full.

Shall I write the spec and plan for these two steps in dhc-pipeline, first widening the severity range to MEDIUM and LOW, then adding `coredns`?
