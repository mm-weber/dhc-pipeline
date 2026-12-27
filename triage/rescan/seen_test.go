package rescan

import (
	"bytes"
	"encoding/json"
	"reflect"
	"slices"
	"strings"
	"testing"
)

// -----------------------------------------------------------------------------
// the record of the versions a finding was reported on (Req 6.79)
// -----------------------------------------------------------------------------

// A record that is not read right would hide a version from the close, which
// then reads fixed. So what is no record is refused, by name.
func TestParseSeenRecord_ReadsARecordAndRefusesWhatIsNone(t *testing.T) {
	const (
		head    = `{"schema_version":1,"reports_at":"2026-09-04T06:20:00Z","entries":[`
		version = `{"purl":"pkg:golang/stdlib@1.26.11","first":"2026-09-02T06:31:00Z","last":"2026-09-04T06:31:00Z"}`
		entry   = `{"issue":90,"id":"CVE-2026-00090","since":"2026-09-02T06:20:00Z","complete":true,"versions":[` + version + `]}`
		text    = head + entry + `]}`
	)
	// without is the text with one part of it written otherwise.
	without := func(old, new string) string {
		t.Helper()
		if strings.Count(text, old) != 1 {
			t.Fatalf("the text does not hold %q once", old)
		}
		return strings.Replace(text, old, new, 1)
	}
	want := SeenRecord{SchemaVersion: 1, ReportsAt: "2026-09-04T06:20:00Z", Entries: []SeenEntry{{
		Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true,
		Versions: []SeenVersion{{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}},
	}}}

	got, err := ParseSeenRecord([]byte(text))
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("record = %+v, want %+v", got, want)
	}

	const (
		noName = "an entry without its issue number or its finding id"
		noPURL = "#90: a version without its package URL, or one given twice"
		noSpan = "are not two times in UTC to the second, in that order"
	)
	for _, tc := range []struct {
		name, data, says string
	}{
		{"the empty text", ``, "unexpected end of JSON input"},
		{"a list", `[]`, "cannot unmarshal array"},
		{"an empty object", `{}`, "schema_version is 0, not 1"},
		{"another schema_version", without(`"schema_version":1`, `"schema_version":2`), "schema_version is 2, not 1"},
		{"reports_at is a day", without(`"reports_at":"2026-09-04T06:20:00Z"`, `"reports_at":"2026-09-04"`), `reports_at "2026-09-04" is no time in UTC to the second`},
		{"no entries", `{"schema_version":1,"reports_at":"2026-09-04T06:20:00Z"}`, "no entries list"},
		{"issue 0", without(`"issue":90`, `"issue":0`), noName},
		{"an empty id", without(`"id":"CVE-2026-00090"`, `"id":""`), noName},
		{"since is no time", without(`"since":"2026-09-02T06:20:00Z"`, `"since":"yesterday"`), `#90: since "yesterday" is no time in UTC to the second`},
		{"since with a fraction", without(`"since":"2026-09-02T06:20:00Z"`, `"since":"2026-09-02T06:20:00.5Z"`), `#90: since "2026-09-02T06:20:00.5Z" is no time in UTC to the second`},
		{"since with a one-digit hour", without(`"since":"2026-09-02T06:20:00Z"`, `"since":"2026-09-02T6:20:00Z"`), `#90: since "2026-09-02T6:20:00Z" is no time in UTC to the second`},
		{"no versions", without(`,"versions":[`+version+`]`, ``), "#90: no versions list"},
		{"an empty purl", without(`"purl":"pkg:golang/stdlib@1.26.11"`, `"purl":""`), noPURL},
		{"a version given twice", without(version, version+`,`+version), noPURL},
		{"first after last", without(`"first":"2026-09-02T06:31:00Z","last":"2026-09-04T06:31:00Z"`, `"first":"2026-09-04T06:31:00Z","last":"2026-09-02T06:31:00Z"`), noSpan},
		{"no last", without(`,"last":"2026-09-04T06:31:00Z"`, ``), noSpan},
		{"two entries of #90", head + entry + `,` + entry + `]}`, "two entries for #90"},
	} {
		got, err := ParseSeenRecord([]byte(tc.data))
		if err == nil {
			t.Errorf("%s: no error, got %+v", tc.name, got)
			continue
		}
		if !strings.Contains(err.Error(), tc.says) {
			t.Errorf("%s: error %q, want it to say %q", tc.name, err, tc.says)
		}
	}

	// An entry without "complete" is read as not complete: the side that shows
	// no fix.
	got, err = ParseSeenRecord([]byte(without(`"complete":true,`, ``)))
	if err != nil {
		t.Fatalf("without the key complete: %v", err)
	}
	want.Entries[0].Complete = false
	if !reflect.DeepEqual(got, want) {
		t.Errorf("without the key complete: record = %+v, want %+v", got, want)
	}
}

// -----------------------------------------------------------------------------
// the decision returns the record (Req 6.79)
// -----------------------------------------------------------------------------

// recordBefore is the record of the run before, as read from the status branch:
// its reports were made a day before today's.
func recordBefore(entries ...SeenEntry) SeenBefore {
	return SeenBefore{State: SeenRead, Record: SeenRecord{SchemaVersion: 1, ReportsAt: "2026-09-04T06:20:00Z", Entries: append([]SeenEntry{}, entries...)}}
}

// issue90 is #90 of lifecycle90, filed when the test says.
func issue90(filed string) CVEIssue {
	return CVEIssue{Number: 90, ID: "CVE-2026-00090", State: "open", Filed: filed, Images: []string{grafanaRepo, cmRepo},
		Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}
}

// reportedDay is a day on which grafana's report names #90's finding.
func reportedDay() LifecycleInputs {
	in := baseLifecycle()
	in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.11"), comp("stdlib", "go1.27.3")}
	in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.4")}
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{high("CVE-2026-00090")})}
	return in
}

// entry90 is #90's entry on the record before, with two versions on it.
func entry90() SeenEntry {
	return SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{
		{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"},
		{PURL: "pkg:golang/stdlib@1.26.9", First: "2026-09-02T06:31:00Z", Last: "2026-09-03T06:31:00Z"},
	}}
}

// One entry for each open issue, whichever way it is decided, carried from the
// record before. A closed issue's entry ends.
func TestLifecycle_TheRecordCarriesEachOpenIssuesEntry(t *testing.T) {
	in := reportedDay()
	in.Issues = []CVEIssue{
		issue90("2026-09-01T06:45:10Z"),
		{Number: 91, ID: "CVE-2026-00091", State: "closed"},
		{Number: 92, ID: "CVE-2026-00092", State: "open", Filed: "2026-09-01T06:45:10Z"},
	}
	in.Seen = recordBefore(entry90(),
		SeenEntry{Issue: 91, ID: "CVE-2026-00091", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{}})

	got := Lifecycle(in).Seen
	if got == nil {
		t.Fatal("Seen is nil, want a record")
	}
	want := SeenRecord{SchemaVersion: 1, ReportsAt: "2026-09-05T06:20:00Z", Entries: []SeenEntry{
		entry90(),
		{Issue: 92, ID: "CVE-2026-00092", Since: "2026-09-05T06:20:00Z", Complete: false, Versions: []SeenVersion{}},
	}}
	if !reflect.DeepEqual(*got, want) {
		t.Errorf("record = %+v, want %+v", *got, want)
	}

	data, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(data), "null") {
		t.Errorf("the record holds null: %s", data)
	}
	in.Issues = slices.Clone(in.Issues)
	slices.Reverse(in.Issues)
	other, err := json.Marshal(Lifecycle(in).Seen)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(other, data) {
		t.Errorf("with the issues in the other order:\n%s\nfirst:\n%s", other, data)
	}

	// A run that read no scan report writes no record.
	in.Digests = nil
	in.Seen = recordBefore()
	a := Lifecycle(in)
	if a.Seen != nil {
		t.Errorf("without a scan report: record %+v, want none", *a.Seen)
	}
	kept := KeptIssue{90, "CVE-2026-00090", "no supported digest examined today"}
	if !slices.Contains(a.Kept, kept) {
		t.Errorf("without a scan report: kept %+v, want %+v among them", a.Kept, kept)
	}
}
