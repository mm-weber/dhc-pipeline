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

The stub crane of the suite serves these files by the digest asked, so the
digests in the index and the attestation manifest are the real ones while the
cut files' own checksums differ from them.
