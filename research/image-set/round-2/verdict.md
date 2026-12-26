# Round 2, 2026-12-26

Recommendation: add oauth2-proxy first; coredns as an optional second.

| Rebuild | Upstream binary | Go 1.27.5 only | Go + library bumps | Checked |
|---|---|---|---|---|
| oauth2-proxy 7.15.6 | 7 | 3 | 0 (x/net, x/crypto) | own test suite, health, allow, deny, login redirect |
| coredns 1.15.0 | 12, plus 14 false alarms | 7 | 0 (x/net, x/crypto, compress, otel) | answers one DNS query; own test suite not run |

Distinct advisories with a fix available, Trivy, all severities, amd64 binaries (not finished images).

- Correction to round 1: the 14 coredns false alarms come from upstream's release build, which reports version v0.0.0-...; a build from the tag reports v1.15.0 and they are gone. They are not a VEX showcase for our image.
- Chart rules, run with kyverno and the repo's 19 pod security policies: oauth2-proxy and coredns pass all, node-exporter fails 3.
- Council: Skeptic, Pragmatist and Critic all put oauth2-proxy first and coredns second only if proven. They answered before the coredns rebuild finished and before the false alarm correction.
- Not done: no DHI definition, no Alpine image, no cluster test, no arm64, no real identity provider.
- Scripts point at session folders that may be gone.
