# Track: The published policies in the policy kinds Kyverno 1.20 runs

- [Specification](./spec.md): seventeen EARS requirements mapped to Req 4.6, 4.2, 4.3, 2.23, 2.24, 2.28, 7.5 to 7.9, 7.11, 7.13 and 7.14; the policies under `policies/` moved from `kyverno.io/v1` `ClusterPolicy`, which Kyverno 1.20 no longer runs, to `policies.kyverno.io/v1`, three keeping their file and name and every fixture its verdict; the restricted standard as Kyverno's own published policies, carried unedited; the pin moved last
- [Plan](./plan.md): seven phases, seven pull requests (the track; the measurement and ADR 0006; one policy each, test first; the pin)
- [Readings](./readings/README.md): the two readings of 2026-12-09 over main 00ca296, raw, with checksums
- [Metadata](./metadata.json)

Spec source: `.specs/dhc-catalogue-mvp/tasks.md` task group 22; the open item of `tasks/todo.md` since task 18.2; the owner's decision of 2026-12-09 to migrate now.
