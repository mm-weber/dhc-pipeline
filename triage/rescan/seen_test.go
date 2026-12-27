package rescan

import (
	"reflect"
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
