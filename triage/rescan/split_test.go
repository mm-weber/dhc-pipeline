package rescan

import (
	"encoding/json"
	"reflect"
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

// The index carries everything of the status data except the digests and the
// findings, and names every definition's file with that file's counts (Req
// 6.47; task 26.1). The aggregates are the catalogue's, not the sum of the
// files: CVE-2026-6 names no digest, so both valkey files count it as
// decided (1 + 1 + 2 = 4 over the files), and the aggregates count it once
// (3).
func TestIndexStatus_NamesEveryFileWithItsCounts(t *testing.T) {
	s := pageStatus()
	// the shared fixture leaves these unset, and its aggregates miss a row
	s.Month = "2026-09"
	s.Provenance = &ProvenanceStatus{Mode: "report", Covered: 2, Total: 3, Uncovered: []string{pageValkey + "@" + compatIdx}}
	s.PreviousIssue = 151
	s.EarlierIssues = []EarlierIssue{{Number: 151, Month: "2026-08"}}
	s.Aggregates = StatusAggregates{Findings: 6, Undecided: 2, OverCeiling: 1, Decided: 3, Fixed: 1, OldestUndecidedDays: days(39)}

	idx := IndexStatus(s, SplitStatus(s, pageDefinitions()))

	want := []IndexEntry{
		{Definition: "grafana", Repository: grafanaRepo, File: "definitions/grafana.json", Undecided: 2, OverCeiling: 1, Decided: 1, Fixed: 1},
		{Definition: "valkey", Repository: pageValkey, File: "definitions/valkey.json", Decided: 1},
		{Definition: "valkey-compat", Repository: pageValkey, File: "definitions/valkey-compat.json", Decided: 2},
	}
	if !slices.Equal(idx.Files, want) {
		t.Errorf("one entry per file, in order, with the file's own counts:\n got %+v\nwant %+v", idx.Files, want)
	}

	// read as published, so a field left out or renamed shows
	asJSON := func(v any) map[string]any {
		t.Helper()
		b, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		var m map[string]any
		if err := json.Unmarshal(b, &m); err != nil {
			t.Fatal(err)
		}
		return m
	}
	got, status := asJSON(idx), asJSON(s)
	for _, key := range []string{"findings", "repositories"} {
		if _, ok := got[key]; ok {
			t.Errorf("the index has no %q at top level: they are in the definitions' files", key)
		}
		delete(status, key)
	}
	if _, ok := got["files"]; !ok {
		t.Errorf("the index lists its files under \"files\"")
	}
	for key, w := range status {
		if !reflect.DeepEqual(got[key], w) {
			t.Errorf("%q is the status data's, unchanged: got %v, want %v", key, got[key], w)
		}
	}
}
