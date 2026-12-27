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

// -----------------------------------------------------------------------------
// an open issue whose finding is reported is asked too (Req 6.79)
// -----------------------------------------------------------------------------

// entryOf is the entry of one issue on the record a decision returns.
func entryOf(t *testing.T, a LifecycleActions, number int) SeenEntry {
	t.Helper()
	if a.Seen == nil {
		t.Fatal("Seen is nil, want a record")
	}
	for _, e := range a.Seen.Entries {
		if e.Issue == number {
			return e
		}
	}
	t.Fatalf("no entry for #%d in %+v", number, a.Seen.Entries)
	return SeenEntry{}
}

// The issue is asked the very documents its close would be, and each version
// they report its finding on goes on its entry.
func TestLifecycle_AReportedIssueIsAskedAndRecorded(t *testing.T) {
	const (
		older      = "pkg:golang/stdlib@1.26.11"
		newer      = "pkg:golang/stdlib@1.27.3"
		cms        = "pkg:golang/stdlib@1.27.4" // cert-manager's
		before     = "2026-09-02T06:31:00Z"
		yesterday  = "2026-09-04T06:31:00Z"
		asked      = "2026-09-05T06:31:00Z"
		cmKey      = "90/42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa"
		grafanaKey = "90/cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
	)
	today := func() LifecycleInputs {
		in := reportedDay()
		in.Issues = []CVEIssue{issue90("2026-09-01T06:45:10Z")}
		in.Seen = recordBefore()
		return in
	}
	seenAt := func(purl, first, last string) SeenVersion { return SeenVersion{PURL: purl, First: first, Last: last} }
	stillOpen := func(name string, a LifecycleActions) {
		t.Helper()
		kept := []KeptIssue{{90, "CVE-2026-00090", "reported on ghcr.io/mm-weber/dhc/grafana@sha256:cc46dc5b6979… (HIGH)"}}
		if !reflect.DeepEqual(a.Kept, kept) || len(a.Close) != 0 || len(a.Held) != 0 {
			t.Errorf("%s: kept %+v, close %+v, held %+v, want only %+v", name, a.Kept, a.Close, a.Held, kept)
		}
	}
	versions := func(name string, a LifecycleActions, want ...SeenVersion) {
		t.Helper()
		if got := entryOf(t, a, 90).Versions; !reflect.DeepEqual(got, append([]SeenVersion{}, want...)) {
			t.Errorf("%s: versions %+v, want %+v", name, got, want)
		}
	}

	a := Lifecycle(today())
	stillOpen("no answer yet", a)
	var keys []string
	for _, c := range a.Checks {
		keys = append(keys, c.Key())
	}
	if want := []string{cmKey, grafanaKey}; !slices.Equal(keys, want) {
		t.Fatalf("checks %q, want %q", keys, want)
	}
	versions("no answer yet", a)
	want := `{
  "bomFormat": "CycloneDX",
  "specVersion": "1.5",
  "version": 1,
  "components": [
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@v1.27.4",
      "name": "stdlib",
      "version": "v1.27.4",
      "purl": "pkg:golang/stdlib@v1.27.4"
    },
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@1.26.11",
      "name": "stdlib",
      "version": "go1.26.11",
      "purl": "pkg:golang/stdlib@1.26.11"
    },
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@1.27.3",
      "name": "stdlib",
      "version": "go1.27.3",
      "purl": "pkg:golang/stdlib@1.27.3"
    }
  ]
}
`
	if got := string(a.Checks[1].Document); got != want {
		t.Errorf("document:\n%s\nwant:\n%s", got, want)
	}
	closing := today()
	closing.Digests = baseLifecycle().Digests
	if got := Lifecycle(closing).Checks; !reflect.DeepEqual(got, a.Checks) {
		t.Errorf("on the day it closes the checks are %+v, want %+v", got, a.Checks)
	}

	a = decide(today(), older, newer, cms)
	stillOpen("answered", a)
	entry := SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-05T06:20:00Z", Complete: false,
		Versions: []SeenVersion{seenAt(older, asked, asked), seenAt(newer, asked, asked), seenAt(cms, asked, asked)}}
	if got := entryOf(t, a, 90); !reflect.DeepEqual(got, entry) {
		t.Errorf("answered: entry %+v, want %+v", got, entry)
	}

	// An answer that is not the document's records nothing, and a reported
	// issue waits for none.
	for _, tc := range []struct {
		name  string
		spoil func(map[string]ControlAnswer)
	}{
		{"no answer on grafana", func(m map[string]ControlAnswer) { delete(m, grafanaKey) }},
		{"grafana's answer on another document", func(m map[string]ControlAnswer) {
			other := m[grafanaKey]
			other.DocumentSHA256 = strings.Repeat("0", 64)
			m[grafanaKey] = other
		}},
	} {
		in := answered(today(), older, newer, cms)
		tc.spoil(in.Control)
		a = Lifecycle(in)
		stillOpen(tc.name, a)
		versions(tc.name, a, seenAt(cms, asked, asked))
	}

	// A version reported again keeps its first time, and one not reported
	// today stays as it was.
	in := today()
	in.Seen = recordBefore(entry90())
	entry = SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{
		seenAt(older, before, asked),
		seenAt("pkg:golang/stdlib@1.26.9", before, "2026-09-03T06:31:00Z"),
		seenAt(newer, asked, asked),
	}}
	if got := entryOf(t, decide(in, older, newer), 90); !reflect.DeepEqual(got, entry) {
		t.Errorf("on the record before: entry %+v, want %+v", got, entry)
	}

	// A record is read with its versions in any order. One package URL given
	// twice would have the next run refuse the record.
	unsorted := entry90()
	unsorted.Versions = []SeenVersion{seenAt(newer, before, yesterday), seenAt(older, before, yesterday)}
	in = today()
	in.Seen = recordBefore(unsorted)
	versions("an unsorted record before", decide(in, older), seenAt(older, before, asked), seenAt(newer, before, yesterday))

	// An issue whose close would not ask the scanner gets an entry and no
	// document.
	cut, ok := ParseCVEIssue(91, "open", nil, cutBody("CVE-2026-00091", []string{grafanaRepo}, "3 of 10", "`stdlib` v1.27.4 → fixed in 1.26.12, 1.27.5"))
	if !ok {
		t.Fatal("the cut body is no issue of ours")
	}
	in = today()
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd,
		[]TrivyVuln{high("CVE-2026-00090"), high("CVE-2026-00091"), high("CVE-2026-00092"), high("CVE-2026-00093")})}
	in.Issues = append(in.Issues, cut,
		CVEIssue{Number: 92, ID: "CVE-2026-00092", State: "open", Images: []string{"ghcr.io/mm-weber/dhc/valkey"}, Packages: issue90("").Packages},
		CVEIssue{Number: 93, ID: "CVE-2026-00093", State: "open", Images: []string{grafanaRepo}})
	a = decide(in, older, newer, cms)
	if len(a.Kept) != 4 || len(a.Close) != 0 {
		t.Errorf("kept %+v, close %+v, want all four kept as reported", a.Kept, a.Close)
	}
	for _, number := range []int{91, 92, 93} {
		if got := entryOf(t, a, number).Versions; !reflect.DeepEqual(got, []SeenVersion{}) {
			t.Errorf("#%d: versions %+v, want an empty list", number, got)
		}
	}
	for _, c := range a.Checks {
		if c.Issue != 90 {
			t.Errorf("a document for #%d, whose close would not ask", c.Issue)
		}
	}
}

// -----------------------------------------------------------------------------
// when an entry is complete (Req 6.79)
// -----------------------------------------------------------------------------

// closeDay is a day on which no report names #90's finding: cert-manager holds
// go1.27.5 and grafana what the test gives it.
func closeDay(grafana ...SBOMComponent) LifecycleInputs {
	in := baseLifecycle()
	in.SBOMs[grafanaAmd] = grafana
	in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.5")}
	return in
}

// A complete entry covers the issue's whole open time. Only an issue filed
// after the record before was made can be shown to have no earlier one.
func TestLifecycle_AnEntryIsCompleteForAnIssueFiledAfterTheRecordBefore(t *testing.T) {
	const after = "2026-09-04T06:45:10Z"
	fixedDay := func() LifecycleInputs { return closeDay(comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")) }
	for _, tc := range []struct {
		name     string
		seen     SeenBefore
		filed    string
		day      func() LifecycleInputs
		complete bool
		label    string // of #90's close, where the row names one
	}{
		{"a first run", SeenBefore{State: SeenNone}, after, reportedDay, false, ""},
		{"filed after the record before", recordBefore(), after, reportedDay, true, ""},
		{"filed after it and closing", recordBefore(), after, fixedDay, true, "resolved:fixed"},
		{"filed long before it", recordBefore(), "2026-08-01T07:00:00Z", reportedDay, false, ""},
		{"filed in the record's own second", recordBefore(), "2026-09-04T06:20:00Z", reportedDay, false, ""},
		{"the filing time unknown", recordBefore(), "", reportedDay, false, ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := tc.day()
			in.Issues = []CVEIssue{issue90(tc.filed)}
			in.Seen = tc.seen
			a := decide(in, "pkg:golang/stdlib@1.26.11")
			e := entryOf(t, a, 90)
			if e.Complete != tc.complete {
				t.Errorf("complete = %t, want %t: %+v", e.Complete, tc.complete, e)
			}
			if e.Since != "2026-09-05T06:20:00Z" {
				t.Errorf("since = %q, want 2026-09-05T06:20:00Z", e.Since)
			}
			if tc.label != "" {
				if c := closeFor(t, a, 90); c.Label != tc.label {
					t.Errorf("label = %s, want %s:\n%s", c.Label, tc.label, c.Comment)
				}
			}
		})
	}
}

// A time no scan was made at would date the record before every issue, and each
// new entry would read complete.
func TestReportsAt_PassesOverWhatIsNoScanTime(t *testing.T) {
	at := func(times ...string) []SupportedDigest {
		var d SupportedDigest
		for _, created := range times {
			d.Reports = append(d.Reports, TrivyReport{CreatedAt: created})
		}
		return []SupportedDigest{d}
	}
	for _, tc := range []struct {
		digests []SupportedDigest
		want    string
	}{
		{at("0001-01-01T00:00:00Z"), ""},
		{at("", "yesterday", "2026-09-05"), ""},
		{at("2026-09-05T06:20:00Z", "2026-09-05T08:19:00.5+02:00", ""), "2026-09-05T06:20:00Z"},
		{at("2026-09-05T06:20:00Z", "2026-09-05T08:21:00.5+02:00"), "2026-09-05T06:21:00Z"},
	} {
		if got := reportsAt(tc.digests); got != tc.want {
			t.Errorf("reportsAt(%+v) = %q, want %q", tc.digests, got, tc.want)
		}
	}
}
