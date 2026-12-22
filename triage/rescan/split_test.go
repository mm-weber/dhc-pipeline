package rescan

import (
	"slices"
	"testing"
)

// A definition's file holds only its own digests and the findings on them
// (Req 6.47; task 26.1). valkey and valkey-compat share one repository and
// are told apart by tag, so neither file may carry the other's digest or a
// finding on it. A finding that names no digest is the repository's: it is in
// the file of every definition of that repository, and in no other. Example:
// CVE-2026-5 is on the compat digest only, CVE-2026-7 on valkey's only, and
// CVE-2026-6 names no digest, so both files carry it.
func TestSplitStatus_ADefinitionsFileHoldsOnlyItsOwn(t *testing.T) {
	s := pageStatus()
	// the shared fixture has no finding on valkey's own digest
	s.Findings = append(s.Findings, FindingClock{Repository: pageValkey, ID: "CVE-2026-7", Severity: "HIGH", Digests: []string{valkeyIdx}, Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(8), CeilingDays: days(90)})

	want := []struct {
		definition, repository string
		digests, findings      []string
	}{
		{"grafana", grafanaRepo, []string{grafanaIdx}, []string{"CVE-2026-1", "CVE-2026-2", "CVE-2026-3", "CVE-2026-4"}},
		{"valkey", pageValkey, []string{valkeyIdx}, []string{"CVE-2026-6", "CVE-2026-7"}},
		{"valkey-compat", pageValkey, []string{compatIdx}, []string{"CVE-2026-5", "CVE-2026-6"}},
	}
	got := SplitStatus(s, pageDefinitions())
	if len(got) != len(want) {
		t.Fatalf("one file per definition: got %d, want %d", len(got), len(want))
	}
	for i, w := range want {
		g := got[i]
		if g.Definition != w.definition || g.Repository != w.repository {
			t.Errorf("file %d is the definition's, in the order given: got %q of %q, want %q of %q", i, g.Definition, g.Repository, w.definition, w.repository)
		}
		var digests, findings []string
		for _, dg := range g.Digests {
			digests = append(digests, dg.Digest)
		}
		for _, f := range g.Findings {
			findings = append(findings, f.ID)
		}
		if !slices.Equal(digests, w.digests) {
			t.Errorf("%s holds only its own digests: got %v, want %v", w.definition, digests, w.digests)
		}
		if !slices.Equal(findings, w.findings) {
			t.Errorf("%s holds only the findings on its digests and those naming none: got %v, want %v", w.definition, findings, w.findings)
		}
	}
}
