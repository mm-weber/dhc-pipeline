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
		entry   = `{"issue":90,"id":"CVE-2026-00090","since":"2026-09-02T06:20:00Z","complete":true,"asked":"2026-09-04T06:20:00Z","versions":[` + version + `]}`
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
		Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z",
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
	return SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z", Versions: []SeenVersion{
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
		SeenEntry{Issue: 91, ID: "CVE-2026-00091", Since: "2026-09-02T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z", Versions: []SeenVersion{}})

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
	entry = SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Asked: "2026-09-05T06:20:00Z", Versions: []SeenVersion{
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

// -----------------------------------------------------------------------------
// a version on record and no longer reported (Req 6.79)
// -----------------------------------------------------------------------------

// onRecord is a record before with #90's complete entry: both versions grafana
// held were reported until yesterday.
func onRecord() SeenBefore {
	return recordBefore(SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z", Versions: []SeenVersion{
		{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"},
		{PURL: "pkg:golang/stdlib@1.27.3", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"},
	}})
}

// askedToday is the entry of onRecord after a day on which the scanner was fully
// asked.
func askedToday() SeenEntry {
	e := onRecord().Record.Entries[0]
	e.Asked = "2026-09-05T06:20:00Z"
	return e
}

// closing90 is a close day of #90, filed long before the record before.
func closing90(seen SeenBefore, grafana ...SBOMComponent) LifecycleInputs {
	in := closeDay(grafana...)
	in.Issues = []CVEIssue{issue90("2026-09-01T06:45:10Z")}
	in.Seen = seen
	return in
}

// closesWith holds #90's close to its label and to the line of its package.
func closesWith(t *testing.T, a LifecycleActions, label, line string) CloseAction {
	t.Helper()
	const head = "- `stdlib` recorded v1.27.4 when filed; "
	c := closeFor(t, a, 90)
	if c.Label != label {
		t.Errorf("label = %s, want %s:\n%s", c.Label, label, c.Comment)
	}
	if !slices.Contains(strings.Split(c.Comment, "\n"), head+line) {
		t.Errorf("the comment lacks the line %q:\n%s", head+line, c.Comment)
	}
	return c
}

// reportsNothing is a scanner that no longer knows the finding.
func reportsNothing(ControlCheck, string) (ControlFinding, bool) { return ControlFinding{}, false }

// A version the scanner listed and lists no more, still held, reads like a
// repaired one. The record is what tells them apart.
func TestLifecycle_AVersionOnRecordAndNoLongerReportedShowsNoFix(t *testing.T) {
	const older = "pkg:golang/stdlib@1.26.11"
	day := func(versions ...string) LifecycleInputs {
		var held []SBOMComponent
		for _, v := range versions {
			held = append(held, comp("stdlib", v))
		}
		return closing90(onRecord(), held...)
	}

	t.Run("on record and no longer reported", func(t *testing.T) {
		a := decide(day("go1.26.11", "go1.27.5"))
		closesWith(t, a, "resolved:absent", "no fix shown: the scanner reported CVE-2026-00090 on a version found now and no longer lists it: go1.26.11 (sha256:cc46dc5b6979…; reported until 2026-09-04)")
		if got, want := entryOf(t, a, 90), askedToday(); !reflect.DeepEqual(got, want) {
			t.Errorf("entry %+v, want it as on record, asked today: %+v", got, want)
		}
	})
	t.Run("another version in its place", func(t *testing.T) {
		a := decide(day("go1.26.12", "go1.27.5"))
		closesWith(t, a, "resolved:fixed", "the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)")
		if got, want := entryOf(t, a, 90), askedToday(); !reflect.DeepEqual(got, want) {
			t.Errorf("entry %+v, want it as on record, asked today: %+v", got, want)
		}
	})
	t.Run("still reported", func(t *testing.T) {
		a := decide(day("go1.26.11", "go1.27.5"), older)
		closesWith(t, a, "resolved:absent", "no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)")
		want := SeenVersion{PURL: older, First: "2026-09-02T06:31:00Z", Last: "2026-09-05T06:31:00Z"}
		if got := entryOf(t, a, 90).Versions; !slices.Contains(got, want) {
			t.Errorf("versions %+v, want %+v among them", got, want)
		}
	})
	t.Run("beside a version not read", func(t *testing.T) {
		closesWith(t, decide(day("go1.26.11", "go1.28rc1")), "resolved:absent",
			"no fix shown: the scanner is not known to read go1.28rc1 (sha256:cc46dc5b6979…)")
	})
	t.Run("the control silent", func(t *testing.T) {
		closesWith(t, decideWith(day("go1.26.11"), reportsNothing), "resolved:absent",
			"no fix shown: the scanner no longer reports CVE-2026-00090 on that version itself, so its silence shows nothing on go1.27.5 (sha256:42a9c93208a9…), go1.26.11 (sha256:cc46dc5b6979…)")
	})
	t.Run("the package gone", func(t *testing.T) {
		in := closing90(onRecord(), comp("google.golang.org/grpc", "v1.83.1"))
		in.SBOMs[cmAmd] = []SBOMComponent{comp("golang.org/x/crypto", "v0.54.0")}
		closesWith(t, decide(in), "resolved:removed", "in no supported manifest's SBOM now; fixed in 1.26.12, 1.27.5")
	})
}

// A rebuild on a newer base changes what stands behind the version in a package
// URL and not the version. Read as another version, it would hide the silence.
func TestSeenEntry_HoldsAVersionWhateverItsQualifiers(t *testing.T) {
	const apk = "pkg:apk/alpine/libcrypto3@3.1.4-r0"
	older := SeenVersion{PURL: apk + "?arch=aarch64&distro=alpine-3.18.3", First: "2026-09-02T06:31:00Z", Last: "2026-09-02T06:31:00Z"}
	later := SeenVersion{PURL: apk + "?arch=x86_64&distro=alpine-3.18.3&upstream=openssl", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}
	e := SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Versions: []SeenVersion{older, later}}
	for _, purl := range []string{later.PURL, apk + "?arch=x86_64&distro=alpine-3.18.4&upstream=openssl", apk} {
		if got, ok := e.holds(purl); !ok || got != later {
			t.Errorf("holds(%q) = %+v, %t, want the one reported last, %+v", purl, got, ok, later)
		}
	}
	for _, purl := range []string{
		"pkg:apk/alpine/libcrypto3@3.1.4-r1?arch=x86_64&distro=alpine-3.18.3&upstream=openssl",
		"pkg:apk/alpine/libcrypto3@3.1.4-r?arch=x86_64",
		"pkg:apk/alpine/libssl3@3.1.4-r0?arch=x86_64",
		"",
	} {
		if got, ok := e.holds(purl); ok {
			t.Errorf("holds(%q) = %+v, want nothing", purl, got)
		}
	}
}

// -----------------------------------------------------------------------------
// an entry stays complete only while the scanner is fully asked (Req 6.79)
// -----------------------------------------------------------------------------

// madeAt is the same day's inputs with its scan reports made at another time.
func madeAt(in LifecycleInputs, made string) LifecycleInputs {
	in.Digests = slices.Clone(in.Digests)
	for i := range in.Digests {
		in.Digests[i].Reports = slices.Clone(in.Digests[i].Reports)
		for j := range in.Digests[i].Reports {
			in.Digests[i].Reports[j].CreatedAt = made
		}
	}
	return in
}

// recordAt is recordBefore with its scan reports made at another time.
func recordAt(made string, entries ...SeenEntry) SeenBefore {
	b := recordBefore(entries...)
	b.Record.ReportsAt = made
	return b
}

// lastAsked is #90's entry, last asked in full when the test says.
func lastAsked(complete bool, asked string) SeenEntry {
	return SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: complete, Asked: asked, Versions: []SeenVersion{}}
}

// Two of the ways a day leaves the scanner not fully asked about #90.
func grafanaNotAttested(in *LifecycleInputs) {
	in.Digests[0].Attestation, in.Digests[0].AttestationFailed = DigestNotReattestedToday, "scan report attestation"
}
func cmWithoutSBOM(in *LifecycleInputs) { delete(in.SBOMs, cmAmd) }

// everyVersion is what the scanner reports of the versions found on reportedDay.
var everyVersion = []string{"pkg:golang/stdlib@1.26.11", "pkg:golang/stdlib@1.27.3", "pkg:golang/stdlib@1.27.4"}

// threeDays runs three days on which #90 is reported and spoil keeps the scanner
// from being fully asked. It returns the record of each.
func threeDays(t *testing.T, spoil func(*LifecycleInputs)) (records []SeenRecord) {
	t.Helper()
	before := recordBefore()
	for _, made := range []string{"2026-09-05T06:20:00Z", "2026-09-06T06:20:00Z", "2026-09-07T06:20:00Z"} {
		in := reportedDay()
		in.Issues, in.Seen = []CVEIssue{issue90("2026-09-04T06:45:10Z")}, before
		spoil(&in)
		a := decide(madeAt(in, made), everyVersion...)
		if a.Seen == nil {
			t.Fatalf("%s: Seen is nil, want a record", made)
		}
		records = append(records, *a.Seen)
		before = SeenBefore{State: SeenRead, Record: *a.Seen}
	}
	return records
}

// fourthDay is the close after them: everything at hand, and grafana still holds
// go1.26.11, which is listed no more.
func fourthDay(before SeenRecord) LifecycleInputs {
	in := closing90(SeenBefore{State: SeenRead, Record: before}, comp("stdlib", "go1.26.11"), comp("stdlib", "go1.27.5"))
	in.Issues = []CVEIssue{issue90("2026-09-04T06:45:10Z")}
	return madeAt(in, "2026-09-08T06:20:00Z")
}

// A version reported while the scanner is not asked is not on record. One run
// may be missed, two in a row may not: 60 hours from the last full one.
func TestLifecycle_AnEntryStaysCompleteOnlyWhileTheScannerIsFullyAsked(t *testing.T) {
	const (
		filed     = "2026-09-04T06:45:10Z"
		today     = "2026-09-05T06:20:00Z" // the reports of the day
		yesterday = "2026-09-04T06:20:00Z"
		atLimit   = "2026-09-02T18:20:00Z" // 60 hours before today
		pastLimit = "2026-09-02T18:19:59Z"
	)
	day := func(before SeenBefore, filed string) LifecycleInputs {
		in := reportedDay()
		in.Issues, in.Seen = []CVEIssue{issue90(filed)}, before
		return in
	}
	// run decides a reported day, with the scanner's answers or without.
	run := func(in LifecycleInputs, answeredToo bool) LifecycleActions {
		if !answeredToo {
			return Lifecycle(in)
		}
		return decide(in, everyVersion...)
	}
	holds := func(t *testing.T, a LifecycleActions, complete bool, asked string) {
		t.Helper()
		if e := entryOf(t, a, 90); e.Complete != complete || e.Asked != asked {
			t.Errorf("complete = %t, asked = %q, want %t and %q", e.Complete, e.Asked, complete, asked)
		}
	}

	for _, tc := range []struct {
		name     string
		before   SeenBefore
		filed    string
		answered bool
		complete bool
		asked    string
	}{
		{"new, fully asked", recordBefore(), filed, true, true, today},
		{"new, no answer", recordBefore(), filed, false, true, filed},
		{"new, the filing time in another zone", recordBefore(), "2026-09-04T08:45:10+02:00", false, true, filed},
		{"new, filed 60 hours ago", recordAt("2026-09-01T06:20:00Z"), atLimit, false, true, atLimit},
		{"new, filed 60 hours and a second ago", recordAt("2026-09-01T06:20:00Z"), pastLimit, true, false, ""},
		{"carried, one day missed", recordBefore(lastAsked(true, "2026-09-03T06:20:00Z")), filed, true, true, today},
		{"carried, 60 hours, fully asked", recordBefore(lastAsked(true, atLimit)), filed, true, true, today},
		{"carried, 60 hours, no answer", recordBefore(lastAsked(true, atLimit)), filed, false, true, atLimit},
		{"carried, 60 hours and a second", recordBefore(lastAsked(true, pastLimit)), filed, true, false, pastLimit},
		{"not complete stays so", recordBefore(lastAsked(false, yesterday)), filed, true, false, yesterday},
		{"not complete, never asked in full", recordBefore(lastAsked(false, "")), filed, true, false, ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			holds(t, run(day(tc.before, tc.filed), tc.answered), tc.complete, tc.asked)
		})
	}

	// Anything short of every supported digest of the issue's images, every SBOM
	// and every answer leaves the time of the last full run where it was.
	for _, tc := range []struct {
		name  string
		spoil func(*LifecycleInputs)
	}{
		{"a digest not examined", grafanaNotAttested},
		{"an SBOM missing", cmWithoutSBOM},
		{"an SBOM without components", func(in *LifecycleInputs) { in.SBOMs[cmAmd] = []SBOMComponent{} }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := day(recordBefore(lastAsked(true, yesterday)), filed)
			tc.spoil(&in)
			holds(t, decide(in, everyVersion...), true, yesterday)
		})
	}
	t.Run("one answer of two missing", func(t *testing.T) {
		in := answered(day(recordBefore(lastAsked(true, yesterday)), filed), everyVersion...)
		delete(in.Control, "90/cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170")
		holds(t, Lifecycle(in), true, yesterday)
	})
	t.Run("a digest of an image the issue does not name", func(t *testing.T) {
		in := day(recordBefore(lastAsked(true, yesterday)), filed)
		in.Issues[0].Images = []string{cmRepo}
		grafanaNotAttested(&in)
		holds(t, decide(in, everyVersion...), true, today)
	})

	closing := func(asked string) LifecycleInputs {
		return closing90(recordBefore(lastAsked(true, asked)), comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5"))
	}
	t.Run("a close fully asked", func(t *testing.T) {
		holds(t, decide(closing(yesterday)), true, today)
	})
	t.Run("a close held for its answers", func(t *testing.T) {
		in := closing(yesterday)
		in.Seen.Record.Entries[0].Asked = yesterday
		a := Lifecycle(in)
		if len(a.Held) != 1 {
			t.Fatalf("held %+v, want #90", a.Held)
		}
		holds(t, a, true, yesterday)
	})
	t.Run("nothing asked on an incomplete day", func(t *testing.T) {
		in := closing(yesterday)
		in.Digests[1].Reports = nil
		holds(t, decide(in), true, yesterday)
	})
	t.Run("a gap found on the closing day", func(t *testing.T) {
		holds(t, decide(closing("2026-09-02T06:20:00Z")), false, "2026-09-02T06:20:00Z")
	})

	// Three days of one of these, then a close with everything at hand.
	for _, tc := range []struct {
		name     string
		spoil    func(*LifecycleInputs)
		versions int // on record after the three days
	}{
		{"three days with a digest not examined", grafanaNotAttested, 1}, // cert-manager's alone
		{"three days with an SBOM missing", cmWithoutSBOM, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			records := threeDays(t, tc.spoil)
			for i, complete := range []bool{true, true, false} {
				e := records[i].Entries[0]
				if e.Complete != complete || e.Asked != filed || len(e.Versions) != tc.versions {
					t.Errorf("day %d: entry %+v, want complete %t, asked %s, %d versions", i+1, e, complete, filed, tc.versions)
				}
			}
			holds(t, decide(fourthDay(records[2])), false, filed)
		})
	}

	// A record put back from weeks ago: the issue was open all that time with
	// nothing recorded.
	t.Run("filed long after a stale record", func(t *testing.T) {
		in := closing90(recordAt("2026-08-10T06:20:00Z"), comp("stdlib", "go1.26.11"), comp("stdlib", "go1.27.5"))
		in.Issues = []CVEIssue{issue90("2026-08-11T06:45:10Z")}
		a := decide(in)
		holds(t, a, false, "")
		data, err := json.Marshal(entryOf(t, a, 90))
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(data), "asked") {
			t.Errorf("an entry never asked in full holds no asked: %s", data)
		}
	})
}

// A complete entry without the time of its last full run could not be held to
// the 60 hours.
func TestParseSeenRecord_HoldsAskedToARecordsTime(t *testing.T) {
	entry := func(fields string) []byte {
		return []byte(`{"schema_version":1,"reports_at":"2026-09-04T06:20:00Z","entries":[{"issue":90,"id":"CVE-2026-00090","since":"2026-09-02T06:20:00Z",` + fields + `"versions":[]}]}`)
	}
	for _, tc := range []struct {
		name, fields, says string
	}{
		{"complete without asked", `"complete":true,`, "#90: complete without the time it was last asked in full"},
		{"asked is a day", `"complete":true,"asked":"2026-09-04",`, `#90: asked "2026-09-04" is no time in UTC to the second`},
		{"asked with a fraction, not complete", `"complete":false,"asked":"2026-09-04T06:20:00.5Z",`, `#90: asked "2026-09-04T06:20:00.5Z" is no time in UTC to the second`},
	} {
		got, err := ParseSeenRecord(entry(tc.fields))
		if err == nil {
			t.Errorf("%s: no error, got %+v", tc.name, got)
			continue
		}
		if !strings.Contains(err.Error(), tc.says) {
			t.Errorf("%s: error %q, want it to say %q", tc.name, err, tc.says)
		}
	}
	for _, tc := range []struct {
		name, fields, asked string
	}{
		{"not complete without asked", `"complete":false,`, ""},
		{"not complete with asked", `"complete":false,"asked":"2026-09-04T06:20:00Z",`, "2026-09-04T06:20:00Z"},
		{"complete with asked", `"complete":true,"asked":"2026-09-04T06:20:00Z",`, "2026-09-04T06:20:00Z"},
	} {
		got, err := ParseSeenRecord(entry(tc.fields))
		if err != nil || len(got.Entries) != 1 || got.Entries[0].Asked != tc.asked {
			t.Errorf("%s: %v %+v, want one entry asked %q", tc.name, err, got, tc.asked)
		}
	}
}

// -----------------------------------------------------------------------------
// an entry that is not complete (Req 6.79)
// -----------------------------------------------------------------------------

// incomplete is a record before whose entry of #90 began after the issue was
// filed, and holds what is given.
func incomplete(versions ...SeenVersion) SeenBefore {
	return recordBefore(SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-03T06:20:00Z", Complete: false, Versions: append([]SeenVersion{}, versions...)})
}

// What was reported before the entry began is unknown, so a version listed then
// and not now would pass for repaired.
func TestLifecycle_AnEntryThatIsNotCompleteShowsNoFix(t *testing.T) {
	const (
		notSince = "no fix shown: the versions CVE-2026-00090 was reported on are on record since "
		notSeen  = " only and this issue was filed 2026-09-01, so a version reported before and no longer listed would not be seen"
		gap      = "no fix shown: the record of the versions CVE-2026-00090 was reported on is complete until 2026-09-02 only, after that the scanner was not asked about every image of this issue for more than two days, so a version reported then and no longer listed would not be seen"
	)
	day := func(seen SeenBefore, lower string) LifecycleInputs {
		return closing90(seen, comp("stdlib", lower), comp("stdlib", "go1.27.5"))
	}

	t.Run("the record does not reach back", func(t *testing.T) {
		closesWith(t, decide(day(incomplete(), "go1.26.12")), "resolved:absent", notSince+"2026-09-03"+notSeen)
	})
	t.Run("a first run", func(t *testing.T) {
		closesWith(t, decide(day(SeenBefore{State: SeenNone}, "go1.26.12")), "resolved:absent", notSince+"2026-09-05"+notSeen)
	})
	t.Run("not asked for more than two days", func(t *testing.T) {
		seen := recordBefore(SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-01T06:20:00Z", Complete: false, Asked: "2026-09-02T06:20:00Z", Versions: []SeenVersion{}})
		closesWith(t, decide(day(seen, "go1.26.12")), "resolved:absent", gap)
	})
	t.Run("a gap found on the closing day", func(t *testing.T) {
		seen := onRecord()
		seen.Record.Entries[0].Asked = "2026-09-02T06:20:00Z"
		closesWith(t, decide(day(seen, "go1.26.12")), "resolved:absent", gap)
	})
	// Each of these closed resolved:fixed while grafana still held a version
	// listed no more.
	for _, tc := range []struct {
		name  string
		spoil func(*LifecycleInputs)
	}{
		{"after three days with a digest not examined", grafanaNotAttested},
		{"after three days with an SBOM missing", cmWithoutSBOM},
	} {
		t.Run(tc.name, func(t *testing.T) {
			records := threeDays(t, tc.spoil)
			if c := closeFor(t, decide(fourthDay(records[2])), 90); c.Label != "resolved:absent" {
				t.Errorf("label = %s, want resolved:absent:\n%s", c.Label, c.Comment)
			}
		})
	}
	t.Run("filed long after a stale record", func(t *testing.T) {
		in := day(recordAt("2026-08-10T06:20:00Z"), "go1.26.11")
		in.Issues = []CVEIssue{issue90("2026-08-11T06:45:10Z")}
		if c := closeFor(t, decide(in), 90); c.Label != "resolved:absent" {
			t.Errorf("label = %s, want resolved:absent:\n%s", c.Label, c.Comment)
		}
	})
	t.Run("a version on record says more", func(t *testing.T) {
		seen := incomplete(SeenVersion{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-03T06:31:00Z", Last: "2026-09-04T06:31:00Z"})
		closesWith(t, decide(day(seen, "go1.26.11")), "resolved:absent",
			"no fix shown: the scanner reported CVE-2026-00090 on a version found now and no longer lists it: go1.26.11 (sha256:cc46dc5b6979…; reported until 2026-09-04)")
	})
	t.Run("a version still reported says more", func(t *testing.T) {
		closesWith(t, decide(day(incomplete(), "go1.26.12"), "pkg:golang/stdlib@1.26.12"), "resolved:absent",
			"no fix shown: the scanner still reports CVE-2026-00090 on go1.26.12 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)")
	})
}

// -----------------------------------------------------------------------------
// a record that was not read (Req 6.79)
// -----------------------------------------------------------------------------

// coveredAndReopened adds to a close day an issue that closes as covered, as in
// TestLifecycle_CoveredWhereverListed, and one that reopens, as in
// TestLifecycle_Reopen.
func coveredAndReopened(in *LifecycleInputs) {
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Issues = append(in.Issues,
		CVEIssue{Number: 26, ID: "CVE-2026-39822", State: "open", Images: []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"},
			Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
		CVEIssue{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"cve", "resolved:fixed"}})
}

// evidenceFile is the evidence as the command writes it, and the record part of
// its sbom, nil where the file has none.
func evidenceFile(t *testing.T, e Evidence) (string, json.RawMessage) {
	t.Helper()
	data, err := json.Marshal(e)
	if err != nil {
		t.Fatal(err)
	}
	var file struct {
		SBOM struct {
			Record json.RawMessage `json:"record"`
		} `json:"sbom"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		t.Fatalf("%v:\n%s", err, data)
	}
	return string(data), file.SBOM.Record
}

// Without the record a version no longer listed cannot be told from a fix, and
// a closed issue is not graded again: so the close waits.
func TestLifecycle_ARecordNotReadHoldsTheClose(t *testing.T) {
	const notFetched = "the status branch was not fetched"
	unread := func(why, lower string) LifecycleInputs {
		return closing90(SeenBefore{Why: why}, comp("stdlib", lower), comp("stdlib", "go1.27.5"))
	}
	heldFor := func(t *testing.T, a LifecycleActions, why string) {
		t.Helper()
		want := []KeptIssue{{90, "CVE-2026-00090", "the record of the versions CVE-2026-00090 was reported on was not read (" + why +
			"), so a version no longer listed cannot be told from a fix and the close waits for the next run (Req 6.79)"}}
		if len(a.Close) != 0 {
			t.Errorf("closed: %+v", a.Close)
		}
		if !reflect.DeepEqual(a.Held, want) || !reflect.DeepEqual(a.Kept, want) {
			t.Errorf("held %+v, kept %+v, want both %+v", a.Held, a.Kept, want)
		}
		if a.Seen != nil {
			t.Errorf("record %+v, want none written", *a.Seen)
		}
	}

	t.Run("not fetched", func(t *testing.T) {
		heldFor(t, decide(unread(notFetched, "go1.26.12")), notFetched)
	})
	t.Run("no record", func(t *testing.T) {
		const why = "seen-versions.json: schema_version is 2, not 1"
		heldFor(t, decide(unread(why, "go1.26.12")), why)
	})
	t.Run("none handed over", func(t *testing.T) {
		in := answered(unread(notFetched, "go1.26.12"))
		in.Seen = SeenBefore{} // the helper would fill it
		heldFor(t, Lifecycle(in), "none was handed over")
	})
	t.Run("no fix either way", func(t *testing.T) {
		a := decide(unread(notFetched, "go1.26.11"), "pkg:golang/stdlib@1.26.11")
		c := closesWith(t, a, "resolved:absent", "no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)")
		if len(a.Held) != 0 {
			t.Errorf("held %+v, want nothing", a.Held)
		}
		if file, record := evidenceFile(t, c.Evidence); record != nil {
			t.Errorf("the evidence file holds a record that was not read:\n%s", file)
		}
		if a.Seen != nil {
			t.Errorf("record %+v, want none written", *a.Seen)
		}
	})
	t.Run("what asks no version", func(t *testing.T) {
		in := unread(notFetched, "go1.26.12")
		coveredAndReopened(&in)
		a := decide(in)
		if len(a.Held) != 1 || a.Held[0].Number != 90 {
			t.Errorf("held %+v, want #90 alone", a.Held)
		}
		c := closeFor(t, a, 26)
		if c.Label != "resolved:accepted" {
			t.Errorf("an exception is the covering artifact: accepted; got %+v", c)
		}
		for _, want := range []string{"Req 6.53", "triage/accepted-risk/grafana.yaml", "transfer: waiting on a grafana release", grafanaAmd[:19], "cert-manager-controller"} {
			if !strings.Contains(c.Comment, want) {
				t.Errorf("comment lacks %q:\n%s", want, c.Comment)
			}
		}
		if len(a.Reopen) != 1 || a.Reopen[0].Number != 39 || !reflect.DeepEqual(a.Reopen[0].RemoveLabels, []string{"resolved:fixed"}) {
			t.Fatalf("want #39 reopened, its resolved label removed; got %+v", a.Reopen)
		}
		for _, want := range []string{"Req 6.57", cmIdx[:19], cmAmd[:19], "HIGH", "trivy 0.72.0"} {
			if !strings.Contains(a.Reopen[0].Comment, want) {
				t.Errorf("reopen comment lacks %q:\n%s", want, a.Reopen[0].Comment)
			}
		}
	})
	t.Run("a reported day", func(t *testing.T) {
		in := reportedDay()
		in.Issues = []CVEIssue{issue90("2026-09-01T06:45:10Z")}
		in.Seen = SeenBefore{}
		a := Lifecycle(in) // not decide, which would hand over a record
		kept := []KeptIssue{{90, "CVE-2026-00090", "reported on ghcr.io/mm-weber/dhc/grafana@sha256:cc46dc5b6979… (HIGH)"}}
		if !reflect.DeepEqual(a.Kept, kept) || len(a.Held) != 0 || len(a.Close) != 0 {
			t.Errorf("kept %+v, held %+v, close %+v, want only %+v", a.Kept, a.Held, a.Close, kept)
		}
		if len(a.Checks) != 2 {
			t.Errorf("checks %+v, want the two documents", a.Checks)
		}
		if a.Seen != nil {
			t.Errorf("record %+v, want none written", *a.Seen)
		}
	})
}

// -----------------------------------------------------------------------------
// the evidence file says what the record held (Req 6.79, 6.72)
// -----------------------------------------------------------------------------

// A reader of the file must see what the record held when the label was chosen.
func TestLifecycle_ACloseCarriesWhatTheRecordHeld(t *testing.T) {
	const (
		kept   = `{"since":"2026-09-02T06:20:00Z","complete":true,"asked":"2026-09-04T06:20:00Z","versions":2}`
		onCM   = `{"manifest":"sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa",`
		onGraf = `{"manifest":"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170",`
		found  = `[` + onCM + `"version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"},` +
			onGraf + `"version":"go1.26.11","purl":"pkg:golang/stdlib@1.26.11","answer":"not reported","reported_until":"2026-09-04T06:31:00Z"},` +
			onGraf + `"version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]`
	)
	day := func(seen SeenBefore, lower string) LifecycleInputs {
		return closing90(seen, comp("stdlib", lower), comp("stdlib", "go1.27.5"))
	}
	// file is #90's evidence file and its record part, held to schema 3 and to
	// no null.
	file := func(t *testing.T, a LifecycleActions) (string, json.RawMessage) {
		t.Helper()
		e := closeFor(t, a, 90).Evidence
		data, record := evidenceFile(t, e)
		if e.SchemaVersion != 3 {
			t.Errorf("schema_version = %d, want 3", e.SchemaVersion)
		}
		if strings.Contains(data, "null") {
			t.Errorf("the evidence file holds null:\n%s", data)
		}
		return data, record
	}
	// written holds the record to its text: its keys in order, asked left out
	// where empty.
	written := func(t *testing.T, got json.RawMessage, want string) {
		t.Helper()
		if string(got) != want {
			t.Errorf("record %s\nwant %s", got, want)
		}
	}
	same := func(t *testing.T, got json.RawMessage, want string) {
		t.Helper()
		if got == nil {
			t.Fatalf("the evidence file lacks %s", want)
		}
		if !reflect.DeepEqual(parsedJSON(t, got), parsedJSON(t, []byte(want))) {
			t.Errorf("got  %s\nwant %s", got, want)
		}
	}

	t.Run("a version on record", func(t *testing.T) {
		data, record := file(t, decide(day(onRecord(), "go1.26.11")))
		written(t, record, kept)
		var e struct {
			SBOM struct {
				Packages []struct {
					Found json.RawMessage `json:"found"`
				} `json:"packages"`
			} `json:"sbom"`
		}
		if err := json.Unmarshal([]byte(data), &e); err != nil || len(e.SBOM.Packages) != 1 {
			t.Fatalf("%v: want one package under sbom.packages:\n%s", err, data)
		}
		same(t, e.SBOM.Packages[0].Found, found)
	})
	t.Run("a fixed close", func(t *testing.T) {
		data, record := file(t, decide(day(onRecord(), "go1.26.12")))
		written(t, record, kept)
		if strings.Contains(data, "reported_until") {
			t.Errorf("reported_until on a version not on record:\n%s", data)
		}
	})
	t.Run("an entry not complete", func(t *testing.T) {
		_, record := file(t, decide(day(incomplete(), "go1.26.12")))
		written(t, record, `{"since":"2026-09-03T06:20:00Z","complete":false,"versions":0}`)
	})
	t.Run("the scanner not asked", func(t *testing.T) {
		in := closing90(onRecord(), comp("google.golang.org/grpc", "v1.83.1"))
		in.SBOMs[cmAmd] = []SBOMComponent{comp("golang.org/x/crypto", "v0.54.0")}
		a := decide(in)
		if c := closeFor(t, a, 90); c.Label != "resolved:removed" {
			t.Errorf("label = %s, want resolved:removed", c.Label)
		}
		if data, record := file(t, a); record != nil {
			t.Errorf("a record on a close graded without the scanner:\n%s", data)
		}
	})
	t.Run("coverage and reopen", func(t *testing.T) {
		in := day(onRecord(), "go1.26.12")
		coveredAndReopened(&in)
		a := decide(in)
		if len(a.Reopen) != 1 {
			t.Fatalf("want one reopen, got %+v", a.Reopen)
		}
		for _, e := range []Evidence{closeFor(t, a, 26).Evidence, a.Reopen[0].Evidence} {
			data, _ := evidenceFile(t, e)
			if strings.Contains(data, `"record"`) || strings.Contains(data, "null") {
				t.Errorf("#%d: the evidence file holds a record or null:\n%s", e.Issue, data)
			}
		}
	})
}

// -----------------------------------------------------------------------------
// every open issue is asked at every run (Req 6.79)
// -----------------------------------------------------------------------------

// cmOnlyDay is closeDay's day for #90 naming cert-manager alone, its entry
// complete and last asked in full the day before.
func cmOnlyDay() LifecycleInputs {
	in := closeDay(comp("stdlib", "go1.26.11"))
	in.Issues = []CVEIssue{issue90("2026-09-01T06:45:10Z")}
	in.Issues[0].Images = []string{cmRepo}
	in.Seen = recordBefore(lastAsked(true, "2026-09-04T06:20:00Z"))
	return in
}

func grafanaUnscanned(in *LifecycleInputs) { in.Digests[0].Reports = nil }
func cmNotAttested(in *LifecycleInputs) {
	in.Digests[1].Attestation, in.Digests[1].AttestationFailed = DigestNotReattestedToday, "scan report attestation"
}

// cmEarlier keeps cert-manager's digest examined on the scan report attested
// before today: what that one names, and the day of its database.
func cmEarlier(in *LifecycleInputs, db string, named ...TrivyVuln) {
	cmNotAttested(in)
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, named), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: db}}}
}

// keptIs holds #90 to the one reason it is kept for, held under it or not.
func keptIs(t *testing.T, a LifecycleActions, reason string, held bool) {
	t.Helper()
	kept, wantHeld := []KeptIssue{{90, "CVE-2026-00090", reason}}, []KeptIssue{}
	if held {
		wantHeld = kept
	}
	if !reflect.DeepEqual(a.Kept, kept) || !reflect.DeepEqual(a.Held, wantHeld) || len(a.Close) != 0 {
		t.Errorf("kept %+v\nheld %+v\nclose %+v\nwant kept %+v\nheld %+v", a.Kept, a.Held, a.Close, kept, wantHeld)
	}
}

// documentsFor is the manifests #90's documents are about.
func documentsFor(a LifecycleActions) []string {
	manifests := []string{}
	for _, c := range a.Checks {
		manifests = append(manifests, c.Manifest)
	}
	return manifests
}

// An issue whose finding is gone waits while any supported digest is unscanned,
// also another image's. Asked only when reported or closing, two such runs would
// leave its entry not complete for good although its own images could be asked.
func TestLifecycle_EveryOpenIssueIsAskedAtEveryRun(t *testing.T) {
	const (
		yesterday = "2026-09-04T06:20:00Z" // the entry's asked
		today     = "2026-09-05T06:20:00Z" // the reports of the day
		listed    = "pkg:golang/stdlib@1.27.5"
		answered  = "2026-09-05T06:31:00Z"
	)
	var (
		grafana = refOf(grafanaRepo, grafanaIdx)
		absent  = "; absence cannot be read"
		both    = "incomplete evidence today: " + refOf(cmRepo, cmIdx) + " (scan reports of manifest(s) " + short(cmAmd) + " not attested today); " +
			grafana + " (scan reports of manifest(s) " + short(grafanaAmd) + " not attested today)" + absent
	)
	for _, tc := range []struct {
		name   string
		spoil  func(*LifecycleInputs)
		reason string
		held   bool
	}{
		{"another image unscanned", grafanaUnscanned,
			"incomplete evidence today: " + grafana + " (no report today)" + absent, false},
		{"another image not attested", grafanaNotAttested,
			"incomplete evidence today: " + grafana + " (scan reports of manifest(s) " + short(grafanaAmd) + " not attested today)" + absent, true},
		{"the earlier report and the day's scan disagree", func(in *LifecycleInputs) {
			cmEarlier(in, "2026-09-03T12:00:00Z", high("CVE-2026-00090"))
		}, "no evidence on manifest(s) " + short(cmAmd) + ": the scan report attested before today and the day's scan, not attested, disagree on CVE-2026-00090 (FR-3)", true},
		{"the earlier database older than the filing", func(in *LifecycleInputs) {
			cmEarlier(in, "2026-08-31T12:00:00Z")
		}, "no evidence on manifest(s) " + short(cmAmd) + ": the scan report attested before today was made with a vulnerability database older than the day the issue was filed, 2026-09-01, so it proves nothing on CVE-2026-00090 (FR-3)", true},
	} {
		day := func() LifecycleInputs {
			in := cmOnlyDay()
			tc.spoil(&in)
			return in
		}
		// check holds the run to its one document, cert-manager's, and #90's
		// entry to what it is after it.
		check := func(t *testing.T, a LifecycleActions, asked string, versions ...SeenVersion) {
			t.Helper()
			keptIs(t, a, tc.reason, tc.held)
			if got := documentsFor(a); !slices.Equal(got, []string{cmAmd}) {
				t.Errorf("documents for %q, want cert-manager's alone", got)
			}
			e := entryOf(t, a, 90)
			if !e.Complete || e.Asked != asked || !reflect.DeepEqual(e.Versions, append([]SeenVersion{}, versions...)) {
				t.Errorf("entry %+v, want complete, asked %s, versions %+v", e, asked, versions)
			}
		}
		t.Run(tc.name, func(t *testing.T) {
			check(t, decide(day()), today)
		})
		t.Run(tc.name+", the finding still listed on a version", func(t *testing.T) {
			check(t, decide(day(), listed), today, SeenVersion{PURL: listed, First: answered, Last: answered})
		})
		// The planning run has no answers yet: it must be handed the document.
		t.Run(tc.name+", no answer", func(t *testing.T) {
			check(t, Lifecycle(day()), yesterday)
		})
	}

	for _, tc := range []struct {
		name      string
		spoil     func(*LifecycleInputs)
		documents []string
		versions  int
		reason    string
	}{
		{"its own image unscanned", func(in *LifecycleInputs) {
			in.Issues[0].Images = []string{grafanaRepo, cmRepo}
			grafanaUnscanned(in)
		}, []string{cmAmd}, 1, "incomplete evidence today: " + grafana + " (no report today)" + absent},
		{"its only image not attested", cmNotAttested, []string{}, 0,
			"incomplete evidence today: " + refOf(cmRepo, cmIdx) + " (scan reports of manifest(s) " + short(cmAmd) + " not attested today)" + absent},
		{"no supported digest examined", func(in *LifecycleInputs) {
			grafanaNotAttested(in)
			cmNotAttested(in)
		}, []string{}, 0, both},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := cmOnlyDay()
			tc.spoil(&in)
			a := decide(in, listed)
			keptIs(t, a, tc.reason, !strings.Contains(tc.reason, "no report today"))
			if got := documentsFor(a); !slices.Equal(got, tc.documents) {
				t.Errorf("documents for %q, want %q", got, tc.documents)
			}
			if e := entryOf(t, a, 90); e.Asked != yesterday || len(e.Versions) != tc.versions {
				t.Errorf("entry %+v, want asked %s and %d versions", e, yesterday, tc.versions)
			}
		})
	}

	// Three runs kept by the other image, then a full one.
	for _, tc := range []struct {
		name  string
		spoil func(*LifecycleInputs)
	}{
		{"three days with another image unscanned, then a close", grafanaUnscanned},
		{"three days with another image not attested, then a close", grafanaNotAttested},
	} {
		t.Run(tc.name, func(t *testing.T) {
			before := cmOnlyDay().Seen
			for _, made := range []string{today, "2026-09-06T06:20:00Z", "2026-09-07T06:20:00Z"} {
				in := cmOnlyDay()
				in.Seen = before
				tc.spoil(&in)
				a := decide(madeAt(in, made))
				if e := entryOf(t, a, 90); !e.Complete || e.Asked != made {
					t.Errorf("%s: entry %+v, want complete and asked that day", made, e)
				}
				before = SeenBefore{State: SeenRead, Record: *a.Seen}
			}
			in := cmOnlyDay()
			in.Seen = before
			a := decide(madeAt(in, "2026-09-08T06:20:00Z"))
			closesWith(t, a, "resolved:fixed", "the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 ("+short(cmAmd)+")")
		})
	}
}
