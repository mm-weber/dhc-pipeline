Fixtures of scripts/definition-of_test.sh, cut down from real registry answers
fetched on 2026-12-01 from ghcr.io/mm-weber/dhc/valkey, tag 9-alpine3.23-compat
(definition image/valkey-compat). The shapes and the field path are the real
ones; nothing is invented.

index-compat-amd64.json      the tag's index, cut to ONE platform: the
                             linux/amd64 manifest and its attestation manifest
                             entry (the linux/arm64 pair is removed).
attman-compat-amd64.json     the attestation manifest sha256:fd2a5032f81d...
                             of that platform, as fetched (uncut).
statement-compat-amd64.json  its in-toto SLSA provenance statement (layer
                             sha256:cd43127161cd...), cut: internalParameters,
                             resolvedDependencies and runDetails are removed.
                             predicate.buildDefinition.externalParameters is
                             whole.

index-compat.json            the tag's index, as fetched (uncut): two image
                             manifests (linux/amd64, linux/arm64) and their
                             two attestation manifest entries.
attman-compat-arm64.json     the attestation manifest sha256:83f98072c53f...
                             of the linux/arm64 platform, as fetched (uncut).
statement-compat-arm64.json  its in-toto SLSA provenance statement (layer
                             sha256:a68827e9b1a0...), cut the same way as the
                             amd64 one.
statement-valkey-amd64.json  the linux/amd64 provenance statement of the OTHER
                             tag of the repository, 9-alpine3.23 (definition
                             image/valkey; layer sha256:ae30f540e87d...), cut
                             the same way. The suite serves it in the place of
                             the compat tag's amd64 statement to make an index
                             whose platforms disagree; no real index does.

The stub crane of the suite serves these files by the digest asked, so the
digests in the index and the attestation manifest are the real ones while the
cut files' own checksums differ from them.
