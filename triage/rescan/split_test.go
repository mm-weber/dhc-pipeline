package rescan

import (
	"encoding/json"
	"reflect"
	"slices"
	"strings"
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

// Splitting loses nothing (Req 6.47; task 26.1): a digest or a finding that
// no definition's file holds goes in its repository's own file, after the
// definitions' files, repositories in name order. Example: no definition
// publishes to drill-app, so its removed CVE-2025-30204 is in
// unowned/drill-app.json; no definition's tags name valkey's 8-alpine3.23
// digest, so that digest and CVE-2026-8 on it are in unowned/valkey.json.
// What a definition's file holds is not repeated there, and with nothing
// left over there is no such file.
func TestSplitStatus_WhatNoDefinitionHoldsIsInItsRepositorysOwnFile(t *testing.T) {
	const drill = "ghcr.io/mm-weber/dhc-copy/drill-app"
	oldIdx := "sha256:" + strings.Repeat("d", 64)
	defs := pageDefinitions()

	if got := SplitStatus(pageStatus(), defs); len(got) != len(defs) {
		t.Errorf("nothing left over, so only the definitions' files: got %d files, want %d", len(got), len(defs))
	}

	s := pageStatus()
	s.Repositories[1].Digests = append(s.Repositories[1].Digests, DigestStatus{Digest: oldIdx, Tags: []string{"8-alpine3.23"}, Platforms: []string{"linux/amd64"}, Scanned: true, Document: true})
	// valkey's row before drill-app's, so the name order is not the input's
	s.Findings = append(s.Findings,
		FindingClock{Repository: pageValkey, ID: "CVE-2026-8", Severity: "HIGH", Digests: []string{oldIdx}, Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(8), CeilingDays: days(90)},
		FindingClock{Repository: drill, ID: "CVE-2025-30204", Severity: "HIGH", Status: "removed", FirstSeen: "2026-08-01T00:00:00Z"},
	)

	type held struct {
		File, Definition, Repository string
		SchemaVersion                int
		GeneratedAt                  string
		Digests, Findings            []string
	}
	want := []held{
		{File: "definitions/grafana.json", Definition: "grafana", Repository: grafanaRepo, SchemaVersion: 1, GeneratedAt: "2026-09-09",
			Digests: []string{grafanaIdx}, Findings: []string{"CVE-2026-1", "CVE-2026-2", "CVE-2026-3", "CVE-2026-4"}},
		{File: "definitions/valkey.json", Definition: "valkey", Repository: pageValkey, SchemaVersion: 1, GeneratedAt: "2026-09-09",
			Digests: []string{valkeyIdx}, Findings: []string{"CVE-2026-6"}},
		{File: "definitions/valkey-compat.json", Definition: "valkey-compat", Repository: pageValkey, SchemaVersion: 1, GeneratedAt: "2026-09-09",
			Digests: []string{compatIdx}, Findings: []string{"CVE-2026-5", "CVE-2026-6"}},
		{File: "unowned/drill-app.json", Repository: drill, SchemaVersion: 1, GeneratedAt: "2026-09-09",
			Findings: []string{"CVE-2025-30204"}},
		{File: "unowned/valkey.json", Repository: pageValkey, SchemaVersion: 1, GeneratedAt: "2026-09-09",
			Digests: []string{oldIdx}, Findings: []string{"CVE-2026-8"}},
	}
	files := SplitStatus(s, defs)
	idx := IndexStatus(s, files)
	if len(idx.Files) != len(files) {
		t.Fatalf("one index entry per file: got %d, want %d", len(idx.Files), len(files))
	}
	var got []held
	for i, f := range files {
		h := held{File: idx.Files[i].File, Definition: f.Definition, Repository: f.Repository, SchemaVersion: f.SchemaVersion, GeneratedAt: f.GeneratedAt}
		for _, dg := range f.Digests {
			h.Digests = append(h.Digests, dg.Digest)
		}
		for _, c := range f.Findings {
			h.Findings = append(h.Findings, c.ID)
		}
		got = append(got, h)
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("what no definition's file holds is in its repository's own file, after the definitions', in name order:\n got %+v\nwant %+v", got, want)
	}
}

// Joining what was split gives back the same status data (Req 6.47; task
// 26.1), so nothing is lost or doubled by keeping it in files. Index and
// files go through JSON first, since that is how they are kept. Example:
// CVE-2026-6 names no digest and is in both valkey files, and is one row
// again; CVE-2026-1 is on two packages of valkey and stays two rows, beside
// grafana's row of the same ID. The definitions are not in name order, so
// the order of the joined rows cannot come from the order of the files.
func TestJoinStatus_GivesBackWhatWasSplit(t *testing.T) {
	const drill = "ghcr.io/mm-weber/dhc-copy/drill-app"
	bothIdx := "sha256:" + strings.Repeat("e", 64)
	oldIdx := "sha256:" + strings.Repeat("d", 64)
	one, ten := 1.0, 10.0

	s := pageStatus()
	// the shared fixture leaves these unset
	s.Month = "2026-09"
	s.Provenance = &ProvenanceStatus{Mode: "report", Covered: 2, Total: 3, Uncovered: []string{pageValkey + "@" + compatIdx}}
	s.PreviousIssue = 151
	s.EarlierIssues = []EarlierIssue{{Number: 151, Month: "2026-08"}, {Number: 120, Month: "2026-07"}}
	s.Aggregates = StatusAggregates{Findings: 9, Undecided: 5, OverCeiling: 1, Decided: 3, Fixed: 1, OldestUndecidedDays: days(39), MedianDaysToDecision: &one, MedianDaysToFix: &ten}
	// one digest with a tag of both valkey definitions, one with a tag of none
	valkey := s.Repositories[1].Digests
	s.Repositories[1].Digests = []DigestStatus{
		valkey[0],
		{Digest: bothIdx, Tags: []string{"9-alpine3.23", "9.1-alpine3.23-compat"}, Platforms: []string{"linux/amd64"}, Scanned: true, Document: true},
		valkey[1],
		{Digest: oldIdx, Tags: []string{"8-alpine3.23"}, Platforms: []string{"linux/amd64"}, Scanned: true, Document: true},
	}
	// in BuildStatus's order: repository, ID, package
	open := FindingClock{Repository: pageValkey, Severity: "HIGH", Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(8), CeilingDays: days(90)}
	openssl, stdlib, old := open, open, open
	openssl.ID, openssl.Package = "CVE-2026-1", "pkg:apk/alpine/openssl"
	stdlib.ID, stdlib.Package = "CVE-2026-1", "pkg:golang/stdlib"
	old.ID, old.Digests = "CVE-2026-51", []string{oldIdx}
	page := s.Findings // grafana's four, then CVE-2026-5 and CVE-2026-6 of valkey
	s.Findings = slices.Concat(
		[]FindingClock{{Repository: drill, ID: "CVE-2025-30204", Severity: "HIGH", Status: "removed", FirstSeen: "2026-08-01T00:00:00Z"}},
		page[:4],
		[]FindingClock{openssl, stdlib, page[4], old, page[5]},
	)

	roundTrip := func(from, to any) {
		t.Helper()
		b, err := json.Marshal(from)
		if err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(b, to); err != nil {
			t.Fatal(err)
		}
	}
	defs := pageDefinitions()
	split := SplitStatus(s, []Definition{defs[1], defs[2], defs[0]}) // valkey, valkey-compat, grafana
	index := IndexStatus(s, split)
	var idx StatusIndex
	roundTrip(index, &idx)
	files := map[string]DefinitionStatus{}
	for i, f := range split {
		var kept DefinitionStatus
		roundTrip(f, &kept)
		files[index.Files[i].File] = kept
	}

	got, err := JoinStatus(idx, files)
	if err != nil {
		t.Fatalf("every file the index names is there, so joining succeeds: %v", err)
	}
	if !reflect.DeepEqual(got, s) {
		asJSON := func(v StatusData) string {
			b, err := json.MarshalIndent(v, "", " ")
			if err != nil {
				t.Fatal(err)
			}
			return string(b)
		}
		t.Errorf("joining what was split gives back the same status data:\n got %s\nwant %s", asJSON(got), asJSON(s))
	}
}

// An index that names a file which is not there is refused, and the error
// names every such file (Req 6.67; task 26.1). Joining what is left would
// drop those findings, and the next run would start their clocks again.
// Example: grafana's and valkey-compat's files are gone, so both are named,
// valkey's is not, and no status data comes back. The other way round is no
// error: a retired definition's file, kept but not in the index, is ignored.
func TestJoinStatus_AMissingFileIsRefusedByName(t *testing.T) {
	split := SplitStatus(pageStatus(), pageDefinitions())
	idx := IndexStatus(pageStatus(), split)
	files := map[string]DefinitionStatus{}
	for i, f := range split {
		files[idx.Files[i].File] = f
	}
	complete, err := JoinStatus(idx, files)
	if err != nil {
		t.Fatalf("every file the index names is there, so joining succeeds: %v", err)
	}

	const retired = "definitions/retired.json"
	files[retired] = DefinitionStatus{SchemaVersion: 1, GeneratedAt: "2026-08-01", Definition: "retired", Repository: grafanaRepo,
		Findings: []FindingClock{{Repository: grafanaRepo, ID: "CVE-2025-1", Severity: "HIGH", Status: "undecided", FirstSeen: "2025-01-01T00:00:00Z"}}}
	got, err := JoinStatus(idx, files)
	if err != nil {
		t.Errorf("a file the index does not name is ignored, not an error: %v", err)
	}
	if !reflect.DeepEqual(got, complete) {
		t.Errorf("a file the index does not name adds nothing:\n got %+v\nwant %+v", got, complete)
	}

	missing := []string{"definitions/grafana.json", "definitions/valkey-compat.json"}
	for _, name := range missing {
		delete(files, name)
	}
	got, err = JoinStatus(idx, files)
	if !reflect.DeepEqual(got, StatusData{}) {
		t.Errorf("no status data from half the files: got %d findings of %d repositories, want the zero value", len(got.Findings), len(got.Repositories))
	}
	if err == nil {
		t.Fatalf("an index whose files are missing is refused: got no error, want one naming %v", missing)
	}
	for _, name := range missing {
		if !strings.Contains(err.Error(), name) {
			t.Errorf("the error names every missing file: got %q, want it to name %q", err, name)
		}
	}
	for _, name := range []string{"definitions/valkey.json", retired} {
		if strings.Contains(err.Error(), name) {
			t.Errorf("the error names only missing files: got %q, which names %q", err, name)
		}
	}
}
