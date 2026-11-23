# Refactor candidates

Changes the owner wants kept for later, out of phase 2's dispositions. None is
a fix: each finding's own fix is in review.md. Each entry names the finding it
came from, what the refactor is and why it was not taken now.

## R1. One component list for the e2e harness and the specs (from F2)

- **Today:** two hand-kept lists, the harness registry
  (test/harness/harness.go) and componentSpecs
  (test/e2e/components_test.go). F2's fix makes TestMain fail when a selected
  component has no spec, so the lists cannot silently diverge.
- **The refactor:** one list. The harness registry carries each component's
  spec settings, and the component and upgrade specs read them from there.
- **Why not now:** it touches the harness and every component and upgrade
  spec for protection F2's fix already gives. Worth doing with the next
  harness change.
- **Recorded:** owner, 2026-11-23.
