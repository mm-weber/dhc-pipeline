# Spike M5: cosign v3 bundles against today's consumers (2026-12-05)

> **What this file is.** The raw notes of the spike run on 2026-12-05 for
> register row M5 (`docs/CONVENTIONS.md`), copied in as they were written:
> the setup, the results table and the full command log with its output. The
> only change is that the absolute paths of the spike's scratch directory now
> read `spike-m5/`, a throwaway directory outside the repository that was not
> kept (keys, fixtures, the kyverno binary). The decision these notes fed is in
> `triage/LOG.md`, entry 2026-12-05 "cosign v3 re-measured for register row
> M5". A dated record, not kept current.

Register row M5 (docs/CONVENTIONS.md, found at line 476, not 805 as the task said) keeps cosign on v2 because
"cosign v3 writes a bundle layout Kyverno 1.18.2 and Trivy 0.72.0 could not find (measured 2026-08-22)".
The 2026-08-22 measurement lives in ADR 0003 ("Spike evidence"); triage/LOG.md has no 2026-08-22 entry about cosign
(its only mention of that date, line 1174, is the legacy-tag decision). This spike repeats ADR 0003's method:
local registry, key-based signing with no transparency log, `kyverno apply <policy> --resource <pod> --registry`
one pod per apply (as scripts/verify-catalogue.sh does), key attestor with rekor.ignoreTlog and ctlog.ignoreSCT,
and `trivy image --vex oci` (the repo's VEX consumer reading, scripts/vex-consumer.sh --vex-oci), plus
`--sbom-sources oci` as asked. Nothing in any worktree was changed; nothing was written to ghcr.io or any real registry.

## Tools and digests

| Tool | Reference | How run |
|---|---|---|
| cosign v3.1.6 (newest v3, released 2026-11-25) | ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 | container |
| cosign v2.6.5 (repo pin, control) | ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca | container |
| kyverno CLI 1.19.2 (repo pin) | scripts/install-tool.sh kyverno, "sha256 verified" (357eaf1d...) | host binary in spike-m5/bin |
| trivy 0.76.1 (repo pin) | ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c | container |
| CONTROL kyverno CLI 1.18.2 | ghcr.io/kyverno/kyverno-cli@sha256:7224ed05508c24419c3df98114c28ba682ad0a940dcdb7b9fdba0a4b6bf943cf | container |
| CONTROL trivy 0.72.0 | ghcr.io/aquasecurity/trivy@sha256:cffe3f5161a47a6823fbd23d985795b3ed72a4c806da4c4df16266c02accdd6f | container |
| registry | ghcr.io/distribution/distribution:3.0.0 (sha256:4ba3adf47f5c866e9a29288c758c5328ef03396cb8f5f6454463655fa8bc83e2) on 127.0.0.1:5055 | container |
| test image | ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 (pulled, read only) re-pushed as localhost:5055/spike/app-{v3,v2,vex-v3,vex-v2}@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 | |

registry:2 from Docker Hub could not be pulled: the blob CDN production.cloudfront.docker.com gives "no route to host"
(same as on 2026-08-22), so the same distribution 3.0.0 image as the ADR was used. Trivy DB from ghcr.io/aquasecurity/trivy-db:2,
with ghcr.io pinned to 140.82.121.33 via --add-host (stale DNS snapshot). Keys: throwaway pair in spike-m5/keys (empty password).
Fixtures in spike-m5/fx: sbom.spdx.json (trivy spdx-json of the image), empty.openvex.json (ADR 0003 fixture shape),
vex-app-vex-*.json (one not_affected statement for CVE-2026-78667 on pkg:golang/stdlib@v1.27.0, to prove the VEX is applied, not just found),
signing-config.json (no CA, no tlog, no TSA), trusted_root-empty.json, policies (repo shape = verify-catalogue-images.yaml
with keyless swapped for the key attestor).

## Results

| # | Question | Result |
|---|---|---|
| 1 | v3 layout on the registry | No referrers API on distribution 3.0.0 (404), so v3 writes the fallback tag `sha256-<digest>` (no .sig/.att), an OCI index of three `application/vnd.dev.sigstore.bundle.v0.3+json` manifests (signature, spdx, openvex). v2 writes `.sig` and `.att` as before. Same layout as 2026-08-22. |
| 2 | Kyverno 1.19.2, repo policy shape (verifyImages default type Cosign), v3 image | **NOT READ**: `.attestors[0].entries[0].keys: no signatures found` (fails already at the signature, before attestations) |
| 3 | same, v2 image (control) | pass 2, fail 0 |
| 4 | Kyverno 1.19.2, same policy with `type: SigstoreBundle` on the verifyImages entry, v3 image | **READ**: pass 2, fail 0 (signature + spdx + openvex) |
| 5 | same SigstoreBundle policy, live checks on v3 | requiring https://slsa.dev/provenance/v1: fail, "image attestations verification failed, verifiedCount: 0, requiredCount: 1"; wrong public key: fail, "sigstore bundle verification failed: no matching signatures found" |
| 6 | SigstoreBundle policy, v2 image | **fail**: "sigstore bundle verification failed: no matching signatures found" |
| 7 | One policy with both entries (Cosign + SigstoreBundle) | rejects both v2 and v3 (entries are AND-ed): no single policy of this shape admits a mixed fleet |
| 8 | CONTROL Kyverno 1.18.2 Cosign type on v3 | "no signatures found" (reproduces 2026-08-22); SigstoreBundle on 1.18.2 could not be measured here: it insists on TUF (tuf-repo-cdn.sigstore.dev blocked) |
| 9 | Trivy 0.76.1 `--vex oci` on v3 | **READ**: "[vex] VEX attestation found"; with the one-statement document CVE-2026-78667 suppressed (not_affected, source "VEX attestation in OCI registry"), 3 of 4 findings left; identical to the v2 control |
| 10 | CONTROL Trivy 0.72.0 `--vex oci` on v3 | "[vex] No VEX attestations found" (reproduces 2026-08-22); on v2: "VEX attestation found, taking the first one" |
| 11 | Trivy 0.76.1 `--sbom-sources oci` on v3 | **READ**: "Found SBOM in the OCI referrers type=spdx", format sigstore-bundle-spdx-json, scan ran on the SBOM (ArtifactType spdx), 4 findings = baseline; one warning for the signature bundle ("unknown scanning is not yet supported"), harmless |
| 12 | Trivy 0.76.1 `--sbom-sources oci` on v2 | "No SBOM found in the source source=oci" (falls back to scanning the image); the repo does not read SBOMs this way (it uses cosign verify-attestation) |
| 13 | CONTROL Trivy 0.72.0 `--sbom-sources oci` on v3 | also READ: this path is not new, it was simply not the reading the ADR measured |
| 14 | cosign v3.1.6 verify / verify-attestation on v3 | pass (signature, spdx, openvex) |
| 15 | cosign v2.6.5 verify on v3 (mixed fleet) | without a trusted root: **fail**, "trusted root is required when using new bundle format" (TUF CDN blocked here); with `--trusted-root` (an empty one is enough for key-based): **pass** for verify and verify-attestation spdx and openvex, with or without `--new-bundle-format` |
| 16 | cosign v3.1.6 verify on v2 output | pass (verify and verify-attestation) |
| 17 | `cosign attest --replace` in v3.1.6 | **absent** (not in `attest --help`); present in v2.6.5 (`--replace=false`). scripts/reattest.sh and ADR 0004 depend on it |

## What changed since 2026-08-22

- Trivy: 0.72.0 did not find v3 bundles via `--vex oci`, 0.76.1 does and applies them (controls 10 vs 9, same registry, same cosign output).
- Kyverno: the default (Cosign) verifyImages type still does not read v3 bundles in 1.19.2. The `type: SigstoreBundle` path reads them, offline, with a key attestor; on 1.18.2 that path needed TUF and could not be measured here, so whether this is new in 1.19 is not known.
- cosign v2.6.5 reads v3 bundles if it has a trusted root (online TUF in CI; blocked here).
- Unchanged: v3 still has no `attest --replace`.

## Not measured

- Keyless signing and the keyless attestor with the real build.yml / rescan.yml identity and Rekor (needs OIDC); the SigstoreBundle keyless path needs TUF and Rekor, both blocked here.
- ghcr.io itself (referrers API vs fallback tag): only distribution 3.0.0 was measured.
- Multi-arch indexes and `cosign sign --recursive` with v3; the daily verify-catalogue per-index admission.
- Kyverno ImageValidatingPolicy (the CEL successor the 1.19.2 deprecation warning points to); `kyverno test` (policies/tests covers only the shape policies, not verify-catalogue-images).
- Dual signing (v2 and v3 on the same digest) against the two-entry policy.
- Several OpenVEX attestations on one v3 digest (ADR 0004's nondeterminism) and how v3 replaces without `--replace`.
- grype (its DB host is not allowlisted).
- cosign v2.6.6 (released 2026-12-03, newer than the 2.6.5 pin).

## Setup commands (outside the logged runner)

```
docker pull ghcr.io/sigstore/cosign/cosign:v3.1.6 ghcr.io/sigstore/cosign/cosign:v2.6.5 ghcr.io/aquasecurity/trivy:0.76.1 registry:2 (failed: CDN) ghcr.io/distribution/distribution:3.0.0 ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 ghcr.io/aquasecurity/trivy:0.72.0 ghcr.io/kyverno/kyverno-cli:v1.18.2
bash scripts/install-tool.sh kyverno spike-m5/bin   # run from the main checkout
docker run -d --name spike-m5-reg -p 127.0.0.1:5055:5000 ghcr.io/distribution/distribution:3.0.0
curl -sS https://api.github.com/repos/sigstore/cosign/releases   # newest v3: v3.1.6 (2026-11-25); v2.6.6 (2026-12-03)
```
Helpers: cos(img,args) = docker run --rm --network host -u uid:gid -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w <img> <args>; tv/tvh = same for trivy (tvh adds --add-host ghcr.io:140.82.121.33, TRIVY_CACHE_DIR=/w/trivy-cache).

## Command log (in order)

### 1. push image

exit: 0

```
docker tag ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 localhost:5055/spike/app-v3:t && docker tag ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 localhost:5055/spike/app-v2:t && docker push localhost:5055/spike/app-v3:t && docker push localhost:5055/spike/app-v2:t
```

```
The push refers to repository [localhost:5055/spike/app-v3]
5a17035f7c48: Pushed
51fc64837ea4: Pushed
486960a8d6a1: Pushed
822faa1e3fc6: Pushed
7210d17a3d3e: Pushed
t: digest: sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 size: 2493

 Info -> Not all multiplatform-content is present and only the available single-platform image was pushed
         sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10 -> sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
The push refers to repository [localhost:5055/spike/app-v2]
7210d17a3d3e: Mounted from spike/app-v3
5a17035f7c48: Mounted from spike/app-v3
486960a8d6a1: Mounted from spike/app-v3
51fc64837ea4: Mounted from spike/app-v3
822faa1e3fc6: Mounted from spike/app-v3
t: digest: sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 size: 2493

 Info -> Not all multiplatform-content is present and only the available single-platform image was pushed
         sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10 -> sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

### 2. gen key

exit: 0

```
cd spike-m5/keys && docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w/keys ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 generate-key-pair
```

```
Private key written to cosign.key
Public key written to cosign.pub
```

### 3. v3 version

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 version
```

```
  ______   ______        _______. __    _______ .__   __.
 /      | /  __  \      /       ||  |  /  _____||  \ |  |
|  ,----'|  |  |  |    |   (----`|  | |  |  __  |   \|  |
|  |     |  |  |  |     \   \    |  | |  | |_ | |  . `  |
|  `----.|  `--'  | .----)   |   |  | |  |__| | |  |\   |
 \______| \______/  |_______/    |__|  \______| |__| \__|
cosign: A tool for Container Signing, Verification and Storage in an OCI registry

GitVersion:    v3.1.6
GitCommit:     252f10a80ba871152a12e5ee324ad1e02c85d079
GitTreeState:  clean
BuildDate:     2026-11-25T21:32:12Z
GoVersion:     go1.27.4
Compiler:      gc
Platform:      linux/amd64
```

### 4. v2 version

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca version
```

```
  ______   ______        _______. __    _______ .__   __.
 /      | /  __  \      /       ||  |  /  _____||  \ |  |
|  ,----'|  |  |  |    |   (----`|  | |  |  __  |   \|  |
|  |     |  |  |  |     \   \    |  | |  | |_ | |  . `  |
|  `----.|  `--'  | .----)   |   |  | |  |__| | |  |\   |
 \______| \______/  |_______/    |__|  \______| |__| \__|
cosign: A tool for Container Signing, Verification and Storage in an OCI registry.

GitVersion:    v2.6.5
GitCommit:     3e82f50a2839855693aacf7b3d0e7e2f30774cb4
GitTreeState:  clean
BuildDate:     2026-08-05T23:44:20Z
GoVersion:     go1.26.4
Compiler:      gc
Platform:      linux/amd64
```

### 5. sbom fixture

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --format spdx-json --output /w/fx/sbom.spdx.json --image-src remote --insecure localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
2026-12-05T10:08:49Z	INFO	"--format spdx-json" disables security scanning. Specify "--scanners vuln" explicitly if you want to include vulnerabilities in the "spdx-json" report.
2026-12-05T10:08:49Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:08:49Z	INFO	Number of language-specific files	num=1
```

### 6. v3 sign

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 sign --yes --key /w/keys/cosign.key --signing-config /w/fx/signing-config.json --allow-insecure-registry localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Signing artifact...
Pushing signature to: localhost:5055/spike/app-v3
```

### 7. v3 attest spdx

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 attest --yes --key /w/keys/cosign.key --signing-config /w/fx/signing-config.json --allow-insecure-registry --type spdxjson --predicate /w/fx/sbom.spdx.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/sbom.spdx.json
Signing artifact...
```

### 8. v3 attest openvex

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 attest --yes --key /w/keys/cosign.key --signing-config /w/fx/signing-config.json --allow-insecure-registry --type openvex --predicate /w/fx/empty.openvex.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/empty.openvex.json
Signing artifact...
```

### 9. v2 sign

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca sign --yes --key /w/keys/cosign.key --tlog-upload=false --allow-insecure-registry localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Pushing signature to: localhost:5055/spike/app-v2
```

### 10. v2 attest spdx

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca attest --yes --key /w/keys/cosign.key --tlog-upload=false --allow-insecure-registry --type spdxjson --predicate /w/fx/sbom.spdx.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/sbom.spdx.json
```

### 11. v2 attest openvex

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca attest --yes --key /w/keys/cosign.key --tlog-upload=false --allow-insecure-registry --type openvex --predicate /w/fx/empty.openvex.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/empty.openvex.json
```

### 12. tags v3

exit: 0

```
curl -sS http://127.0.0.1:5055/v2/spike/app-v3/tags/list
```

```
{"name":"spike/app-v3","tags":["sha256-3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914","t"]}
```

### 13. tags v2

exit: 0

```
curl -sS http://127.0.0.1:5055/v2/spike/app-v2/tags/list
```

```
{"name":"spike/app-v2","tags":["sha256-3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914.att","sha256-3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914.sig","t"]}
```

### 14. referrers v3

exit: 0

```
curl -sS http://127.0.0.1:5055/v2/spike/app-v3/referrers/sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
404 page not found
```

### 15. referrers v2

exit: 0

```
curl -sS http://127.0.0.1:5055/v2/spike/app-v2/referrers/sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
404 page not found
```

### 16. v3 fallback index

exit: 0

```
curl -sS -H 'Accept: application/vnd.oci.image.index.v1+json' http://127.0.0.1:5055/v2/spike/app-v3/manifests/sha256-3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
{"schemaVersion":2,"mediaType":"application/vnd.oci.image.index.v1+json","manifests":[{"mediaType":"application/vnd.oci.image.manifest.v1+json","size":1015,"digest":"sha256:0789e8864493f8e1970235cd2e9bcaf75a442369b91bd3fc692cc4d1c74b865f","annotations":{"dev.sigstore.bundle.content":"dsse-envelope","dev.sigstore.bundle.predicateType":"https://sigstore.dev/cosign/sign/v1","org.opencontainers.image.created":"2026-12-05T10:08:49Z"},"artifactType":"application/vnd.dev.sigstore.bundle.v0.3+json"},{"mediaType":"application/vnd.oci.image.manifest.v1+json","size":1007,"digest":"sha256:3a0f6aab35f741819521fb9039cc53a9a55e1a47672a3af595a733bb50068c2f","annotations":{"dev.sigstore.bundle.content":"dsse-envelope","dev.sigstore.bundle.predicateType":"https://spdx.dev/Document","org.opencontainers.image.created":"2026-12-05T10:08:57Z"},"artifactType":"application/vnd.dev.sigstore.bundle.v0.3+json"},{"mediaType":"application/vnd.oci.image.manifest.v1+json","size":1002,"digest":"sha256:4cbd5907aac8df68f5df2b4602276d1d040946fdfdf050702a81bf188977ee79","annotations":{"dev.sigstore.bundle.content":"dsse-envelope","dev.sigstore.bundle.predicateType":"https://openvex.dev/ns","org.opencontainers.image.created":"2026-12-05T10:08:57Z"},"artifactType":"application/vnd.dev.sigstore.bundle.v0.3+json"}]}
```

### 17. v3 verify v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.

[{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://sigstore.dev/cosign/sign/v1"},"optional":{}}]

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key
```

### 18. v3 verify-att spdx v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --type spdxjson localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
U4YTlhZmQ3YzI3MDBhYiIsInJlbGF0aW9uc2hpcFR5cGUiOiJERVNDUklCRVMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1ET0NVTUVOVCJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLTJjZDJmNTBkYTRiYzdiNzkiLCJyZWxhdGlvbnNoaXBUeXBlIjoiQ09OVEFJTlMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1PcGVyYXRpbmdTeXN0ZW0tYzI1OTQ5MDE1MTkxNDFiMyJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLTNmNDAxYTBkNDQwNzdlZTQiLCJyZWxhdGlvbnNoaXBUeXBlIjoiQ09OVEFJTlMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1PcGVyYXRpbmdTeXN0ZW0tYzI1OTQ5MDE1MTkxNDFiMyJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLWJiODg0MGRkYzk0Yjc1YmQiLCJyZWxhdGlvbnNoaXBUeXBlIjoiREVQRU5EU19PTiIsInNwZHhFbGVtZW50SWQiOiJTUERYUmVmLVBhY2thZ2UtYzQwZDhiYzZjMjJlNzRjOSJ9XSwic3BkeFZlcnNpb24iOiJTUERYLTIuMyJ9fQ==","payloadType":"application/vnd.in-toto+json","signatures":[{"sig":"MEYCIQDceznWcL95kN9hPcBAUWsJpk4VzXqXSdryOGQA8TQN+wIhAPZAteioVhP20cnyNUkDK6H3O41tW2pBcf5KbR5tQWSY"}]}
```

### 19. v3 verify-att openvex v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --type openvex localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
e cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key
{"payload":"eyJfdHlwZSI6Imh0dHBzOi8vaW4tdG90by5pby9TdGF0ZW1lbnQvdjAuMSIsInN1YmplY3QiOlt7Im5hbWUiOiJsb2NhbGhvc3Q6NTA1NS9zcGlrZS9hcHAtdjMiLCJkaWdlc3QiOnsic2hhMjU2IjoiMzc3OWExYTBkMDYxYjVjNGJlMzFmOGM4OGI5Yzg2NTAzYmMyN2UxMDc3ZTQ3NWY3YzgxNjY3MjUwYTBhODkxNCJ9fV0sInByZWRpY2F0ZVR5cGUiOiJodHRwczovL29wZW52ZXguZGV2L25zIiwicHJlZGljYXRlIjp7IkBjb250ZXh0IjoiaHR0cHM6Ly9vcGVudmV4LmRldi9ucy92MC4yLjAiLCJAaWQiOiJodHRwczovL2V4YW1wbGUuaW52YWxpZC9zcGlrZS1tNS92ZXgiLCJhdXRob3IiOiJzcGlrZS1tNSIsInN0YXRlbWVudHMiOltdLCJ0aW1lc3RhbXAiOiIyMDI2LTEyLTA1VDEwOjAwOjAwWiIsInZlcnNpb24iOjF9fQ==","payloadType":"application/vnd.in-toto+json","signatures":[{"sig":"MEYCIQDGQbSJEm08Fose6Sjqpf5SLnd2YAEH4dyicsnGLSkyHQIhAP/Ffnae+oxh9GE2+37bgOqv9NNscnNCaHQ7CtGJ2DRH"}]}
```

### 20. v2 verify v3 (default)

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host
Error: trusted root is required when using new bundle format
error during command execution: trusted root is required when using new bundle format
```

### 21. v2 verify v3 --new-bundle-format

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --new-bundle-format localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host
Error: trusted root is required when using new bundle format
error during command execution: trusted root is required when using new bundle format
```

### 22. v2 verify-att spdx v3 (default)

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --type spdxjson localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host
Error: trusted root is required when using new bundle format
error during command execution: trusted root is required when using new bundle format
```

### 23. v2 verify-att spdx v3 --new-bundle-format

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --new-bundle-format --type spdxjson localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host
Error: trusted root is required when using new bundle format
error during command execution: trusted root is required when using new bundle format
```

### 24. v2 verify v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
erification for the signature.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host

Verification for localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - The signatures were verified against the specified public key

[{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v2"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"cosign container image signature"},"optional":null}]
```

### 25. v2 verify-att openvex v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --type openvex localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host

Verification for localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - The signatures were verified against the specified public key
```

### 26. v3 verify v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.

Verification for localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - The signatures were verified against the specified public key

[{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v2"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"cosign container image signature"},"optional":null}]
```

### 27. v3 verify-att spdx v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --type spdxjson localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -v "^{\"payloadType\|^{\"critical" | tail -c 900; exit ${PIPESTATUS[0]}
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.

Verification for localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - The signatures were verified against the specified public key
```

### 28. v2 verify v3 (rerun, exit code)

exit: 1

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.
WARNING: Could not fetch trusted_root.json from the TUF repository. Continuing with individual targets. Error from TUF: error getting live trusted root: failed to create TUF client failed to load metadata: tuf refresh failed: Get "https://tuf-repo-cdn.sigstore.dev/14.root.json": dial tcp 34.117.62.14:443: connect: no route to host
Error: trusted root is required when using new bundle format
error during command execution: trusted root is required when using new bundle format
```

### 29. v2 verify v3 --trusted-root empty

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --trusted-root /w/fx/trusted_root-empty.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key

[{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://sigstore.dev/cosign/sign/v1"},"optional":null},{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://spdx.dev/Document"},"optional":null},{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://openvex.dev/ns"},"optional":null}]
```

### 30. v2 verify v3 --new-bundle-format --trusted-root empty

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --new-bundle-format --trusted-root /w/fx/trusted_root-empty.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the signature.

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key

[{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://sigstore.dev/cosign/sign/v1"},"optional":null},{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://spdx.dev/Document"},"optional":null},{"critical":{"identity":{"docker-reference":"localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"image":{"docker-manifest-digest":"sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914"},"type":"https://openvex.dev/ns"},"optional":null}]
```

### 31. v2 verify-att spdx v3 --new-bundle-format --trusted-root empty

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --new-bundle-format --trusted-root /w/fx/trusted_root-empty.json --type spdxjson localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
xMDowODo0OVoiLCJhbm5vdGF0aW9uVHlwZSI6Ik9USEVSIiwiYW5ub3RhdG9yIjoiVG9vbDogdHJpdnktMC43Ni4xIiwiY29tbWVudCI6IkNsYXNzOiBvcy1wa2dzIn0seyJhbm5vdGF0aW9uRGF0ZSI6IjIwMjYtMTItMDVUMTA6MDg6NDlaIiwiYW5ub3RhdGlvblR5cGUiOiJPVEhFUiIsImFubm90YXRvciI6IlRvb2w6IHRyaXZ5LTAuNzYuMSIsImNvbW1lbnQiOiJUeXBlOiBhbHBpbmUifV0sImRvd25sb2FkTG9jYXRpb24iOiJOT05FIiwiZmlsZXNBbmFseXplZCI6ZmFsc2UsImxpY2Vuc2VDb25jbHVkZWQiOiJOT0FTU0VSVElPTiIsImxpY2Vuc2VEZWNsYXJlZCI6Ik5PQVNTRVJUSU9OIiwibmFtZSI6ImFscGluZSIsInByaW1hcnlQYWNrYWdlUHVycG9zZSI6Ik9QRVJBVElORy1TWVNURU0iLCJ2ZXJzaW9uSW5mbyI6IjMuMjMifV0sInJlbGF0aW9uc2hpcHMiOlt7InJlbGF0ZWRTcGR4RWxlbWVudCI6IlNQRFhSZWYtUGFja2FnZS1jNDBkOGJjNmMyMmU3NGM5IiwicmVsYXRpb25zaGlwVHlwZSI6IkNPTlRBSU5TIiwic3BkeEVsZW1lbnRJZCI6IlNQRFhSZWYtQXBwbGljYXRpb24tMmVjNzEzNDRhNzEyMjM4MSJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1BcHBsaWNhdGlvbi0yZWM3MTM0NGE3MTIyMzgxIiwicmVsYXRpb25zaGlwVHlwZSI6IkNPTlRBSU5TIiwic3BkeEVsZW1lbnRJZCI6IlNQRFhSZWYtQ29udGFpbmVySW1hZ2UtZTU4YTlhZmQ3YzI3MDBhYiJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1PcGVyYXRpbmdTeXN0ZW0tYzI1OTQ5MDE1MTkxNDFiMyIsInJlbGF0aW9uc2hpcFR5cGUiOiJDT05UQUlOUyIsInNwZHhFbGVtZW50SWQiOiJTUERYUmVmLUNvbnRhaW5lckltYWdlLWU1OGE5YWZkN2MyNzAwYWIifSx7InJlbGF0ZWRTcGR4RWxlbWVudCI6IlNQRFhSZWYtQ29udGFpbmVySW1hZ2UtZTU4YTlhZmQ3YzI3MDBhYiIsInJlbGF0aW9uc2hpcFR5cGUiOiJERVNDUklCRVMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1ET0NVTUVOVCJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLTJjZDJmNTBkYTRiYzdiNzkiLCJyZWxhdGlvbnNoaXBUeXBlIjoiQ09OVEFJTlMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1PcGVyYXRpbmdTeXN0ZW0tYzI1OTQ5MDE1MTkxNDFiMyJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLTNmNDAxYTBkNDQwNzdlZTQiLCJyZWxhdGlvbnNoaXBUeXBlIjoiQ09OVEFJTlMiLCJzcGR4RWxlbWVudElkIjoiU1BEWFJlZi1PcGVyYXRpbmdTeXN0ZW0tYzI1OTQ5MDE1MTkxNDFiMyJ9LHsicmVsYXRlZFNwZHhFbGVtZW50IjoiU1BEWFJlZi1QYWNrYWdlLWJiODg0MGRkYzk0Yjc1YmQiLCJyZWxhdGlvbnNoaXBUeXBlIjoiREVQRU5EU19PTiIsInNwZHhFbGVtZW50SWQiOiJTUERYUmVmLVBhY2thZ2UtYzQwZDhiYzZjMjJlNzRjOSJ9XSwic3BkeFZlcnNpb24iOiJTUERYLTIuMyJ9fQ==","payloadType":"application/vnd.in-toto+json","signatures":[{"sig":"MEYCIQDceznWcL95kN9hPcBAUWsJpk4VzXqXSdryOGQA8TQN+wIhAPZAteioVhP20cnyNUkDK6H3O41tW2pBcf5KbR5tQWSY"}]}

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key
```

### 32. v2 verify-att openvex v3 --new-bundle-format --trusted-root empty

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --new-bundle-format --trusted-root /w/fx/trusted_root-empty.json --type openvex localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key
{"payload":"eyJfdHlwZSI6Imh0dHBzOi8vaW4tdG90by5pby9TdGF0ZW1lbnQvdjAuMSIsInN1YmplY3QiOlt7Im5hbWUiOiJsb2NhbGhvc3Q6NTA1NS9zcGlrZS9hcHAtdjMiLCJkaWdlc3QiOnsic2hhMjU2IjoiMzc3OWExYTBkMDYxYjVjNGJlMzFmOGM4OGI5Yzg2NTAzYmMyN2UxMDc3ZTQ3NWY3YzgxNjY3MjUwYTBhODkxNCJ9fV0sInByZWRpY2F0ZVR5cGUiOiJodHRwczovL29wZW52ZXguZGV2L25zIiwicHJlZGljYXRlIjp7IkBjb250ZXh0IjoiaHR0cHM6Ly9vcGVudmV4LmRldi9ucy92MC4yLjAiLCJAaWQiOiJodHRwczovL2V4YW1wbGUuaW52YWxpZC9zcGlrZS1tNS92ZXgiLCJhdXRob3IiOiJzcGlrZS1tNSIsInN0YXRlbWVudHMiOltdLCJ0aW1lc3RhbXAiOiIyMDI2LTEyLTA1VDEwOjAwOjAwWiIsInZlcnNpb24iOjF9fQ==","payloadType":"application/vnd.in-toto+json","signatures":[{"sig":"MEYCIQDGQbSJEm08Fose6Sjqpf5SLnd2YAEH4dyicsnGLSkyHQIhAP/Ffnae+oxh9GE2+37bgOqv9NNscnNCaHQ7CtGJ2DRH"}]}
```

### 33. v2 verify-att openvex v3 (no new-bundle flag) --trusted-root empty

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca verify-attestation --key /w/keys/cosign.pub --insecure-ignore-tlog=true --allow-insecure-registry --trusted-root /w/fx/trusted_root-empty.json --type openvex localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
WARNING: Skipping tlog verification is an insecure practice that lacks transparency and auditability verification for the attestation.

Verification for localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 --
The following checks were performed on each of these signatures:
  - The cosign claims were validated
  - Existence of the claims in the transparency log was verified offline
  - The signatures were verified against the specified public key
{"payload":"eyJfdHlwZSI6Imh0dHBzOi8vaW4tdG90by5pby9TdGF0ZW1lbnQvdjAuMSIsInN1YmplY3QiOlt7Im5hbWUiOiJsb2NhbGhvc3Q6NTA1NS9zcGlrZS9hcHAtdjMiLCJkaWdlc3QiOnsic2hhMjU2IjoiMzc3OWExYTBkMDYxYjVjNGJlMzFmOGM4OGI5Yzg2NTAzYmMyN2UxMDc3ZTQ3NWY3YzgxNjY3MjUwYTBhODkxNCJ9fV0sInByZWRpY2F0ZVR5cGUiOiJodHRwczovL29wZW52ZXguZGV2L25zIiwicHJlZGljYXRlIjp7IkBjb250ZXh0IjoiaHR0cHM6Ly9vcGVudmV4LmRldi9ucy92MC4yLjAiLCJAaWQiOiJodHRwczovL2V4YW1wbGUuaW52YWxpZC9zcGlrZS1tNS92ZXgiLCJhdXRob3IiOiJzcGlrZS1tNSIsInN0YXRlbWVudHMiOltdLCJ0aW1lc3RhbXAiOiIyMDI2LTEyLTA1VDEwOjAwOjAwWiIsInZlcnNpb24iOjF9fQ==","payloadType":"application/vnd.in-toto+json","signatures":[{"sig":"MEYCIQDGQbSJEm08Fose6Sjqpf5SLnd2YAEH4dyicsnGLSkyHQIhAP/Ffnae+oxh9GE2+37bgOqv9NNscnNCaHQ7CtGJ2DRH"}]}
```

### 34. kyverno 1.19.2 policy-sig-only pod-v2

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-sig-only.yaml --resource fx/pod-v2.yaml --registry
```

```
Warning: fx/policy-sig-only.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...

pass: 2, fail: 0, warn: 0, error: 0, skip: 0
```

### 35. kyverno 1.19.2 policy-sig-only pod-v3

exit: 1

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-sig-only.yaml --resource fx/pod-v3.yaml --registry
```

```
Warning: fx/policy-sig-only.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...
policy spike-sig-only -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
policy spike-sig-only -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 36. kyverno 1.19.2 policy-repo-shape pod-v2

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-repo-shape.yaml --resource fx/pod-v2.yaml --registry
```

```
Warning: fx/policy-repo-shape.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...

pass: 2, fail: 0, warn: 0, error: 0, skip: 0
```

### 37. kyverno 1.19.2 policy-repo-shape pod-v3

exit: 1

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-repo-shape.yaml --resource fx/pod-v3.yaml --registry
```

```
Warning: fx/policy-repo-shape.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...
policy spike-verify -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
policy spike-verify -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 38. kyverno 1.19.2 policy-negative pod-v2

exit: 1

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-negative.yaml --resource fx/pod-v2.yaml --registry
```

```
Warning: fx/policy-negative.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...
policy spike-negative -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations image attestations verification failed, verifiedCount: 0, requiredCount: 1, error: .attestations[0].attestors[0].entries[0].keys: attestions not found for predicate type https://slsa.dev/provenance/v1
policy spike-negative -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: image attestations verification failed, verifiedCount: 0, requiredCount: 1, error: .attestations[0].attestors[0].entries[0].keys: attestions not found for predicate type https://slsa.dev/provenance/v1

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 39. kyverno 1.19.2 policy-negative pod-v3

exit: 1

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-negative.yaml --resource fx/pod-v3.yaml --registry
```

```
Warning: fx/policy-negative.yaml: kyverno.io/v1 ClusterPolicy is deprecated and will be removed in a future release; migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io), see https://kyverno.io/docs/guides/migration-to-cel/

Applying 3 policy rule(s) to 1 resource(s)...
policy spike-negative -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
policy spike-negative -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 40. kyverno 1.19.2 policy-sig-only-sigstorebundle pod-v2

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-sig-only-sigstorebundle.yaml --resource fx/pod-v2.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-sig-only-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found
policy spike-sig-only-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 41. kyverno 1.19.2 policy-sig-only-sigstorebundle pod-v3

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-sig-only-sigstorebundle.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...

pass: 2, fail: 0, warn: 0, error: 0, skip: 0
```

### 42. kyverno 1.19.2 policy-repo-shape-sigstorebundle pod-v2

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-repo-shape-sigstorebundle.yaml --resource fx/pod-v2.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-verify-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found
policy spike-verify-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 43. kyverno 1.19.2 policy-repo-shape-sigstorebundle pod-v3

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-repo-shape-sigstorebundle.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...

pass: 2, fail: 0, warn: 0, error: 0, skip: 0
```

### 44. gen other key

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w/keys-other ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 generate-key-pair
```

```
Private key written to cosign.key
Public key written to cosign.pub
```

### 45. kyverno 1.19.2 policy-negative-sigstorebundle pod-v3

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-negative-sigstorebundle.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-negative-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations image attestations verification failed, verifiedCount: 0, requiredCount: 1, error: sigstore bundle verification failed: no matching signatures found
policy spike-negative-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: image attestations verification failed, verifiedCount: 0, requiredCount: 1, error: sigstore bundle verification failed: no matching signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 46. kyverno 1.19.2 policy-wrongkey-sigstorebundle pod-v3

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-wrongkey-sigstorebundle.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-wrongkey-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found
policy spike-wrongkey-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 47. trivy db download

exit: 1

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --download-db-only --db-repository ghcr.io/aquasecurity/trivy-db:2 --java-db-repository ghcr.io/aquasecurity/trivy-java-db:1
```

```
2026-12-05T10:10:08Z	INFO	[vulndb] Need to update DB
2026-12-05T10:10:08Z	INFO	[vulndb] Downloading vulnerability DB...
2026-12-05T10:10:08Z	INFO	[vulndb] Downloading artifact...	repo="ghcr.io/aquasecurity/trivy-db:2"
2026-12-05T10:10:08Z	FATAL	Fatal error	run error: init error: DB error: failed to download vulnerability DB: OCI artifact error: failed to download vulnerability DB: failed to download artifact from ghcr.io/aquasecurity/trivy-db:2: OCI repository error: 1 error occurred:
	* Get "https://ghcr.io/v2/": dial tcp 20.250.119.73:443: connect: no route to host
```

### 48. trivy 0.76.1 sbom-sources oci on v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --sbom-sources oci --format json --output /w/trivy-v3-sbom-sources_oci.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn" | grep -v "^\s*$" | head -30
```

```
2026-12-05T10:10:08Z	DEBUG	[vulndb] There is no valid metadata file	err.message="file open error" err.err="file open error: open /w/trivy-cache/db/metadata.json: no such file or directory" err.time=2026-12-05T10:10:08.982404049Z err.trace="01M92TXEYPCR7BXTS7CGTF0AJK" err.context.file_path="/w/trivy-cache/db/metadata.json" err.stacktrace="Oops: file open error\n  --- at /home/runner/go/pkg/mod/github.com/aquasecurity/trivy-db@v0.0.0-20261012084708-cbebf2ecd6df/pkg/metadata/metadata.go:43 Client.Get()\n  --- at /home/runner/work/trivy/trivy/pkg/db/db.go:111 Client.NeedsUpdate()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/operation/operation.go:33 DownloadDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:337 runner.initDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:146 NewRunner()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:426 run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:409 Run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/app.go:337 NewImageCommand.func2()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1015 Command.execute()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1148 Command.ExecuteC()"
2026-12-05T10:10:08Z	ERROR	[vulndb] The first run cannot skip downloading DB
2026-12-05T10:10:08Z	FATAL	Fatal error
  - run error:
  - init error:
  - DB error:
  - database error:
```

### 49. trivy 0.76.1 vex oci on v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --vex oci --show-suppressed --format json --output /w/trivy-v3-vex_oci.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn" | grep -v "^\s*$" | head -30
```

```
2026-12-05T10:10:09Z	DEBUG	[vulndb] There is no valid metadata file	err.message="file open error" err.err="file open error: open /w/trivy-cache/db/metadata.json: no such file or directory" err.time=2026-12-05T10:10:09.324389967Z err.trace="01M92TXF9CM5NMMWZA19FFDAQW" err.context.file_path="/w/trivy-cache/db/metadata.json" err.stacktrace="Oops: file open error\n  --- at /home/runner/go/pkg/mod/github.com/aquasecurity/trivy-db@v0.0.0-20261012084708-cbebf2ecd6df/pkg/metadata/metadata.go:43 Client.Get()\n  --- at /home/runner/work/trivy/trivy/pkg/db/db.go:111 Client.NeedsUpdate()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/operation/operation.go:33 DownloadDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:337 runner.initDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:146 NewRunner()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:426 run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:409 Run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/app.go:337 NewImageCommand.func2()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1015 Command.execute()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1148 Command.ExecuteC()"
2026-12-05T10:10:09Z	ERROR	[vulndb] The first run cannot skip downloading DB
2026-12-05T10:10:09Z	FATAL	Fatal error
  - run error:
  - init error:
  - DB error:
  - database error:
```

### 50. trivy 0.76.1 sbom-sources oci on v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --sbom-sources oci --format json --output /w/trivy-v2-sbom-sources_oci.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn" | grep -v "^\s*$" | head -30
```

```
2026-12-05T10:10:09Z	DEBUG	[vulndb] There is no valid metadata file	err.message="file open error" err.err="file open error: open /w/trivy-cache/db/metadata.json: no such file or directory" err.time=2026-12-05T10:10:09.660978599Z err.trace="01M92TXFKXQSTRCZV8ZC1DP3QG" err.context.file_path="/w/trivy-cache/db/metadata.json" err.stacktrace="Oops: file open error\n  --- at /home/runner/go/pkg/mod/github.com/aquasecurity/trivy-db@v0.0.0-20261012084708-cbebf2ecd6df/pkg/metadata/metadata.go:43 Client.Get()\n  --- at /home/runner/work/trivy/trivy/pkg/db/db.go:111 Client.NeedsUpdate()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/operation/operation.go:33 DownloadDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:337 runner.initDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:146 NewRunner()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:426 run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:409 Run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/app.go:337 NewImageCommand.func2()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1015 Command.execute()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1148 Command.ExecuteC()"
2026-12-05T10:10:09Z	ERROR	[vulndb] The first run cannot skip downloading DB
2026-12-05T10:10:09Z	FATAL	Fatal error
  - run error:
  - init error:
  - DB error:
  - database error:
```

### 51. trivy 0.76.1 vex oci on v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --vex oci --show-suppressed --format json --output /w/trivy-v2-vex_oci.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn" | grep -v "^\s*$" | head -30
```

```
2026-12-05T10:10:09Z	DEBUG	[vulndb] There is no valid metadata file	err.message="file open error" err.err="file open error: open /w/trivy-cache/db/metadata.json: no such file or directory" err.time=2026-12-05T10:10:09.997209966Z err.trace="01M92TXFYDBMX852K9JK0KS754" err.context.file_path="/w/trivy-cache/db/metadata.json" err.stacktrace="Oops: file open error\n  --- at /home/runner/go/pkg/mod/github.com/aquasecurity/trivy-db@v0.0.0-20261012084708-cbebf2ecd6df/pkg/metadata/metadata.go:43 Client.Get()\n  --- at /home/runner/work/trivy/trivy/pkg/db/db.go:111 Client.NeedsUpdate()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/operation/operation.go:33 DownloadDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:337 runner.initDB()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:146 NewRunner()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:426 run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/artifact/run.go:409 Run()\n  --- at /home/runner/work/trivy/trivy/pkg/commands/app.go:337 NewImageCommand.func2()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1015 Command.execute()\n  --- at /home/runner/go/pkg/mod/github.com/spf13/cobra@v1.10.2/command.go:1148 Command.ExecuteC()"
2026-12-05T10:10:09Z	ERROR	[vulndb] The first run cannot skip downloading DB
2026-12-05T10:10:09Z	FATAL	Fatal error
  - run error:
  - init error:
  - DB error:
  - database error:
```

### 52. trivy db download (ghcr pinned to 140.82.121.33)

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --download-db-only --db-repository ghcr.io/aquasecurity/trivy-db:2
```

```

```

### 53. trivy 0.76.1 baseline on v3

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln  --format json --output /w/trivy-v3-baseline.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:38Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:38Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:38Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:38Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:38Z	DEBUG	[vex] VEX filtering is disabled
```

### 54. trivy 0.76.1 baseline on v3 (counts)

exit: 0

```
python3 count /w/trivy-v3-baseline.json
```

```
vulns 4 suppressed 0 artifactType container_image
```

### 55. trivy 0.76.1 sbom-sources oci on v3

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --sbom-sources oci --format json --output /w/trivy-v3-sbom-sources_oci.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:38Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:38Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:38Z	INFO	Detected SBOM format	format="unknown"
2026-12-05T10:10:38Z	WARN	[image] Error with SBOM via OCI referrers	digest="sha256:0789e8864493f8e1970235cd2e9bcaf75a442369b91bd3fc692cc4d1c74b865f" err="SBOM error: failed to inspect: SBOM decode error: unknown scanning is not yet supported"
2026-12-05T10:10:38Z	INFO	Detected SBOM format	format="sigstore-bundle-spdx-json"
2026-12-05T10:10:38Z	DEBUG	[sbom] Skipping a component with an unsupported type	file_path="/tmp/trivy-3977148415/sbom-referrer-1984958298/referrer.sbom" name="localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" version="" type="oci"
2026-12-05T10:10:38Z	INFO	[image] Found SBOM in the OCI referrers	type="spdx"
2026-12-05T10:10:38Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:38Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:38Z	DEBUG	[vex] VEX filtering is disabled
```

### 56. trivy 0.76.1 sbom-sources oci on v3 (counts)

exit: 0

```
python3 count /w/trivy-v3-sbom-sources_oci.json
```

```
vulns 4 suppressed 0 artifactType spdx
```

### 57. trivy 0.76.1 vex oci on v3

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy-v3-vex_oci.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:39Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:39Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:39Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:39Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:39Z	DEBUG	[vex] VEX attestation found	type="oci" purl="pkg:oci/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-v3"
```

### 58. trivy 0.76.1 vex oci on v3 (counts)

exit: 0

```
python3 count /w/trivy-v3-vex_oci.json
```

```
vulns 4 suppressed 0 artifactType container_image
```

### 59. trivy 0.76.1 baseline on v2

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln  --format json --output /w/trivy-v2-baseline.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:39Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:39Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:39Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:39Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:39Z	DEBUG	[vex] VEX filtering is disabled
```

### 60. trivy 0.76.1 baseline on v2 (counts)

exit: 0

```
python3 count /w/trivy-v2-baseline.json
```

```
vulns 4 suppressed 0 artifactType container_image
```

### 61. trivy 0.76.1 sbom-sources oci on v2

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --sbom-sources oci --format json --output /w/trivy-v2-sbom-sources_oci.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:40Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:40Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:40Z	DEBUG	[image] No SBOM found in the source	source="oci"
2026-12-05T10:10:40Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:40Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:40Z	DEBUG	[vex] VEX filtering is disabled
```

### 62. trivy 0.76.1 sbom-sources oci on v2 (counts)

exit: 0

```
python3 count /w/trivy-v2-sbom-sources_oci.json
```

```
vulns 4 suppressed 0 artifactType container_image
```

### 63. trivy 0.76.1 vex oci on v2

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy-v2-vex_oci.json localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|vex|attest|referrer|rekor|error|fatal|warn|detected os|found" | grep -v "metadata file" | head -30
```

```
2026-12-05T10:10:40Z	DEBUG	Default config file "file_path=trivy.yaml" not found, using built in values
2026-12-05T10:10:40Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:10:40Z	INFO	Detected OS	family="alpine" version="3.23"
2026-12-05T10:10:40Z	WARN	Using severities from other vendors for some vulnerabilities. Read https://trivy.dev/docs/v0.76/guide/scanner/vulnerability#severity-selection for details.
2026-12-05T10:10:40Z	DEBUG	[vex] VEX attestation found	type="oci" purl="pkg:oci/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-v2"
```

### 64. trivy 0.76.1 vex oci on v2 (counts)

exit: 0

```
python3 count /w/trivy-v2-vex_oci.json
```

```
vulns 4 suppressed 0 artifactType container_image
```

### 65. v2 attest --help replace

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca attest --help | grep -i -A1 replace
```

```
    --replace=false:
```

### 66. v3 attest --help replace

exit: 1

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 attest --help | grep -i -A1 replace
```

```

```

### 67. v3 attest --help (full)

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 attest --help
```

```

	Specify the provider to get the OIDC token from (Optional). If unset, all options will be tried. Options include: [spiffe, google, github-actions, filesystem, buildkite-agent]

    --oidc-redirect-url='':
	OIDC redirect URL (Optional). The default oidc-redirect-url is 'http://localhost:0/auth/callback'.

    --predicate='':
	path to the predicate file.

    --registry-cacert='':
	path to the X.509 CA certificate file in PEM format to be used for the connection to the registry

    --registry-client-cert='':
	path to the X.509 certificate file in PEM format to be used for the connection to the registry

    --registry-client-key='':
	path to the X.509 private key file in PEM format to be used, together with the 'registry-client-cert' value, for the connection to the registry

    --registry-password='':
	registry basic auth password

    --registry-server-name='':
	SAN name to use as the 'ServerName' tls.Config field to verify the mTLS connection to the registry

    --registry-token='':
	registry bearer auth token

    --registry-username='':
	registry basic auth username

    --signing-config='':
	path to a signing config file

    --sk=false:
	whether to use a hardware security key

    --slot='':
	security key slot to use for generated key (default: signature) (authentication|signature|card-authentication|key-management)

    --statement='':
	path to the statement file.

    --timestamp-client-cacert='':
	path to the X.509 CA certificate file in PEM format to be used for the connection to the TSA Server

    --timestamp-client-cert='':
	path to the X.509 certificate file in PEM format to be used for the connection to the TSA Server

    --timestamp-client-key='':
	path to the X.509 private key file in PEM format to be used, together with the 'timestamp-client-cert' value, for the connection to the TSA Server

    --timestamp-server-name='':
	SAN name to use as the 'ServerName' tls.Config field to verify the mTLS connection to the TSA Server

    --trusted-root='':
	optional path to a TrustedRoot JSON file to verify a signature after signing

    --type='custom':
	specify a predicate type (slsaprovenance|slsaprovenance02|slsaprovenance1|link|spdx|spdxjson|cyclonedx|vuln|openvex|custom) or an URI

    -y, --yes=false:
	skip confirmation prompts for non-destructive operations

Global Flags:
      --output-file string     log output to a file
  -t, --timeout duration       timeout for commands (default 3m0s)
  -d, --verbose[=true|false]   log debug output
```

### 68. push vex repos

exit: 0

```
docker tag ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 localhost:5055/spike/app-vex-v3:t && docker tag ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23 localhost:5055/spike/app-vex-v2:t && docker push -q localhost:5055/spike/app-vex-v3:t && docker push -q localhost:5055/spike/app-vex-v2:t
```

```
localhost:5055/spike/app-vex-v3:t

 Info -> Not all multiplatform-content is present and only the available single-platform image was pushed
         sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10 -> sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
localhost:5055/spike/app-vex-v2:t

 Info -> Not all multiplatform-content is present and only the available single-platform image was pushed
         sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10 -> sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

### 69. v3 attest openvex (1 statement)

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:7d08ec40d6f6fd9ced81a498c367ee6d4dd90d73218f58a791f78661bdbef769 attest --yes --key /w/keys/cosign.key --signing-config /w/fx/signing-config.json --allow-insecure-registry --type openvex --predicate /w/fx/vex-app-vex-v3.json localhost:5055/spike/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/vex-app-vex-v3.json
Signing artifact...
```

### 70. v2 attest openvex (1 statement)

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e COSIGN_PASSWORD= -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/sigstore/cosign/cosign@sha256:ad281047f85c5e1fc6ffbc30c2b55be3b07b4032bef715a12122ce5829619aca attest --yes --key /w/keys/cosign.key --tlog-upload=false --allow-insecure-registry --type openvex --predicate /w/fx/vex-app-vex-v2.json localhost:5055/spike/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914
```

```
Using payload from: /w/fx/vex-app-vex-v2.json
```

### 71. trivy 0.76.1 vex oci on v3 (1 not_affected statement)

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy-vex1-v3.json localhost:5055/spike/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "vex|error|fatal" | head
```

```
2026-12-05T10:11:06Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:11:06Z	DEBUG	[vex] VEX attestation found	type="oci" purl="pkg:oci/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v3"
```

### 72. trivy 0.76.1 vex oci on v3 (1 not_affected statement) (counts)

exit: 0

```
count /w/trivy-vex1-v3.json
```

```
vulns 3 suppressed [('CVE-2026-78667', 'not_affected', 'VEX attestation in OCI registry (pkg:oci/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v3)')]
```

### 73. trivy 0.76.1 vex oci on v2 (1 not_affected statement)

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:790fd66d1697395d8693d1acaa1ea702406a20f109b6fc7bac8db623eca6c06c image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy-vex1-v2.json localhost:5055/spike/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "vex|error|fatal" | head
```

```
2026-12-05T10:11:06Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:11:06Z	DEBUG	[vex] VEX attestation found	type="oci" purl="pkg:oci/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v2"
```

### 74. trivy 0.76.1 vex oci on v2 (1 not_affected statement) (counts)

exit: 0

```
count /w/trivy-vex1-v2.json
```

```
vulns 3 suppressed [('CVE-2026-78667', 'not_affected', 'VEX attestation in OCI registry (pkg:oci/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v2)')]
```

### 75. CONTROL trivy 0.72.0 vex oci on v3 (1 statement)

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:cffe3f5161a47a6823fbd23d985795b3ed72a4c806da4c4df16266c02accdd6f image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy72-vex1-v3.json localhost:5055/spike/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "vex|error|fatal" | head
```

```
2026-12-05T10:11:30Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:11:30Z	DEBUG	[analyzer] Analysis error	err="mixing different distributions in etc/apk/repositories: apk != alpine"
2026-12-05T10:11:30Z	INFO	[vex] No VEX attestations found	type="oci" purl="pkg:oci/app-vex-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v3"
2026-12-05T10:11:30Z	DEBUG	[vex] VEX filtering is disabled
```

### 76. CONTROL trivy 0.72.0 vex oci on v2 (1 statement)

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:cffe3f5161a47a6823fbd23d985795b3ed72a4c806da4c4df16266c02accdd6f image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --vex oci --show-suppressed --format json --output /w/trivy72-vex1-v2.json localhost:5055/spike/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "vex|error|fatal" | head
```

```
2026-12-05T10:11:31Z	DEBUG	[image] Image found	image="localhost:5055/spike/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" source="remote"
2026-12-05T10:11:31Z	DEBUG	[vex] VEX attestation found, taking the first one	type="oci" purl="pkg:oci/app-vex-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914?arch=amd64&repository_url=localhost:5055%2Fspike%2Fapp-vex-v2"
```

### 77. CONTROL trivy 0.72.0 sbom-sources oci on v3

exit: 0

```
docker run --rm --network host --add-host ghcr.io:140.82.121.33 -u $(id -u):$(id -g) -e HOME=/w/home -e TRIVY_CACHE_DIR=/w/trivy-cache -v spike-m5:/w -w /w ghcr.io/aquasecurity/trivy@sha256:cffe3f5161a47a6823fbd23d985795b3ed72a4c806da4c4df16266c02accdd6f image --debug --skip-db-update --skip-java-db-update --insecure --image-src remote --severity HIGH,CRITICAL --scanners vuln --sbom-sources oci --format json --output /w/trivy72-sbom-v3.json localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914 2>&1 | grep -i -E "sbom|error|fatal" | head
```

```
2026-12-05T10:11:31Z	INFO	Detected SBOM format	format="unknown"
2026-12-05T10:11:31Z	WARN	[image] Error with SBOM via OCI referrers	digest="sha256:0789e8864493f8e1970235cd2e9bcaf75a442369b91bd3fc692cc4d1c74b865f" err="SBOM error: failed to inspect: SBOM decode error: unknown scanning is not yet supported"
2026-12-05T10:11:31Z	INFO	Detected SBOM format	format="sigstore-bundle-spdx-json"
2026-12-05T10:11:31Z	DEBUG	[sbom] Skipping a component with an unsupported type	file_path="/tmp/trivy-2037391888/sbom-referrer-3094872130/referrer.sbom" name="localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914" version="" type="oci"
2026-12-05T10:11:31Z	INFO	[image] Found SBOM in the OCI referrers	type="spdx"
```

### 78. CONTROL kyverno 1.18.2 policy-repo-shape pod-v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/kyverno/kyverno-cli@sha256:7224ed05508c24419c3df98114c28ba682ad0a940dcdb7b9fdba0a4b6bf943cf apply fx/policy-repo-shape.yaml --resource fx/pod-v2.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...

pass: 2, fail: 0, warn: 0, error: 0, skip: 0
```

### 79. CONTROL kyverno 1.18.2 policy-repo-shape pod-v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/kyverno/kyverno-cli@sha256:7224ed05508c24419c3df98114c28ba682ad0a940dcdb7b9fdba0a4b6bf943cf apply fx/policy-repo-shape.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-verify -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
policy spike-verify -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 80. CONTROL kyverno 1.18.2 policy-repo-shape-sigstorebundle pod-v2

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/kyverno/kyverno-cli@sha256:7224ed05508c24419c3df98114c28ba682ad0a940dcdb7b9fdba0a4b6bf943cf apply fx/policy-repo-shape-sigstorebundle.yaml --resource fx/pod-v2.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-verify-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: failed to get trusted root: localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: initializing tuf: updating local metadata and targets: error updating to TUF remote mirror: tuf: failed to download 13.root.json: Get "https://tuf-repo-cdn.sigstore.dev/13.root.json": dial tcp 34.117.62.14:443: connect: no route to host
policy spike-verify-sb -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 81. CONTROL kyverno 1.18.2 policy-repo-shape-sigstorebundle pod-v3

exit: 0

```
docker run --rm --network host -u $(id -u):$(id -g) -e HOME=/w/home -v spike-m5:/w -w /w ghcr.io/kyverno/kyverno-cli@sha256:7224ed05508c24419c3df98114c28ba682ad0a940dcdb7b9fdba0a4b6bf943cf apply fx/policy-repo-shape-sigstorebundle.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-verify-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: failed to get trusted root: localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: initializing tuf: updating local metadata and targets: error updating to TUF remote mirror: tuf: failed to download 13.root.json: Get "https://tuf-repo-cdn.sigstore.dev/13.root.json": dial tcp 34.117.62.14:443: connect: no route to host
policy spike-verify-sb -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914

pass: 0, fail: 2, warn: 0, error: 0, skip: 0
```

### 82. kyverno 1.19.2 policy-two-entries (Cosign + SigstoreBundle) pod-v2

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-two-entries.yaml --resource fx/pod-v2.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-both -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found
2 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found
policy spike-both -> resource default/Pod/pod-v2 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v2@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: sigstore bundle verification failed: no matching signatures found

pass: 2, fail: 3, warn: 0, error: 0, skip: 0
```

### 83. kyverno 1.19.2 policy-two-entries (Cosign + SigstoreBundle) pod-v3

exit: 0

```
cd spike-m5 && HOME=spike-m5/home ./bin/kyverno apply fx/policy-two-entries.yaml --resource fx/pod-v3.yaml --registry 2>&1 | grep -v deprecated
```

```
Applying 3 policy rule(s) to 1 resource(s)...
policy spike-both -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
2 - require-signature-and-attestations failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found
policy spike-both -> resource default/Pod/pod-v3 failed:
1 - require-signature-and-attestations unverified image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: failed to verify image localhost:5055/spike/app-v3@sha256:3779a1a0d061b5c4be31f8c88b9c86503bc27e1077e475f7c81667250a0a8914: .attestors[0].entries[0].keys: no signatures found

pass: 2, fail: 3, warn: 0, error: 0, skip: 0
```
