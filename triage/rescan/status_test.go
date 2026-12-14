package rescan

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"
)

// ---- builders for the status tests ----

const (
	grafanaRepo = "ghcr.io/mm-weber/dhc/grafana"
	valkeyRepo  = "ghcr.io/mm-weber/dhc/valkey"
	grafanaIdx  = "sha256:837727cbdb7058ee72e8a67c78cd2110677746127cc4da969abc2733ec514569"
	valkeyIdx   = "sha256:505b98c4b31828bb25b20d2ca56047b127e6bfc480857fecd65f3089fb8ac714"
	compatIdx   = "sha256:6e080491a512c7e8aee6d6ae0e5df9b9aefccf5522059a61a2cd86773d6c9029"
)

func stmt(cve, status, ts string) VEXStatement {
	return VEXStatement{Vulnerability: VEXVulnerability{Name: cve}, Status: status, Timestamp: ts,
		Products: []VEXProduct{{ID: "pkg:oci/x@" + grafanaIdx}}}
}
func affected(cve, ts, decidedAt string) VEXStatement {
	s := stmt(cve, "affected", ts)
	s.ActionStatementTimestamp = decidedAt
	return s
}
func doc(sts ...VEXStatement) *VEXDocument {
	return &VEXDocument{ID: "https://openvex.dev/docs/test", Statements: sts}
}

// present builds one report listing the given CVEs, reported or suppressed alike.
func present(createdAt string, reported []TrivyVuln, suppressed []TrivyVuln) TrivyReport {
	mods := make([]TrivyModified, 0, len(suppressed))
	for _, v := range suppressed {
		mods = append(mods, TrivyModified{Type: "vulnerability", Status: "ignored", Finding: v})
	}
	return TrivyReport{CreatedAt: createdAt, ArtifactName: "ghcr.io/mm-weber/dhc/x@sha256:manifest",
		Results: []TrivyResult{{Target: "bin", Vulnerabilities: reported, ExperimentalModifiedFindings: mods}}}
}
func high(cve string) TrivyVuln {
	return TrivyVuln{VulnerabilityID: cve, PkgName: "stdlib", Severity: "HIGH"}
}
func critical(cve string) TrivyVuln {
	return TrivyVuln{VulnerabilityID: cve, PkgName: "stdlib", Severity: "CRITICAL"}
}

// highOn is high for a finding whose report names its package by purl.
func highOn(cve, purl string) TrivyVuln {
	v := high(cve)
	v.PkgIdentifier = TrivyPkgIdentifier{PURL: purl}
	return v
}

func policyInputs(today string) StatusInputs {
	return StatusInputs{
		Today:      today,
		Run:        "https://github.com/mm-weber/dhc-pipeline/actions/runs/1",
		Aperture:   []string{"CRITICAL", "HIGH"},
		Ceilings:   map[string]int{"CRITICAL": 30, "HIGH": 90},
		KEVCeiling: 14,
		KEV:        map[string]bool{},
	}
}

func clock(t *testing.T, s StatusData, repo, cve string) FindingClock {
	t.Helper()
	for _, f := range s.Findings {
		if f.Repository == repo && f.ID == cve {
			return f
		}
	}
	t.Fatalf("no clock for %s %s in %+v", repo, cve, s.Findings)
	return FindingClock{}
}
func days(n int) *int { return &n }

// packageClock finds the row of one package of one CVE id in one repository;
// false when the status has none.
func packageClock(s StatusData, repo, cve, pkg string) (FindingClock, bool) {
	for _, f := range s.Findings {
		if f.Repository == repo && f.ID == cve && f.Package == pkg {
			return f, true
		}
	}
	return FindingClock{}, false
}

// -----------------------------------------------------------------------------
// Req 6.46: the clocks are read from the attested statements
// -----------------------------------------------------------------------------

func TestBuildStatus_ClocksFromStatements(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.KEV["CVE-2026-00005"] = true
	in.Digests = []SupportedDigest{{
		Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"},
		Document: doc(
			affected("CVE-2026-00001", "2026-09-03T20:37:32.637857634Z", "2026-09-03T00:00:00Z"),
			stmt("CVE-2026-00002", "not_affected", "2026-07-26T00:00:00Z"),
			stmt("CVE-2026-00003", "under_investigation", "2026-08-20T06:00:00Z"),
			stmt("CVE-2026-00004", "under_investigation", "2026-07-01T06:00:00Z"),
			stmt("CVE-2026-00005", "under_investigation", "2026-08-15T06:00:00Z"),
		),
		Reports: []TrivyReport{present("2026-09-05T06:20:00Z",
			[]TrivyVuln{high("CVE-2026-00003"), critical("CVE-2026-00004"), high("CVE-2026-00005")},
			[]TrivyVuln{high("CVE-2026-00001"), high("CVE-2026-00002")})},
	}}
	s := BuildStatus(in)

	a := clock(t, s, grafanaRepo, "CVE-2026-00001")
	if a.Status != "decided" || a.Decision != "affected" || a.FirstSeen != "2026-09-03T20:37:32.637857634Z" || a.Decided != "2026-09-03T00:00:00Z" {
		t.Errorf("affected: decided from action_statement_timestamp, first seen from timestamp; got %+v", a)
	}
	if a.DaysToDecision == nil || *a.DaysToDecision != 0 || a.AgeDays != nil {
		t.Errorf("a decided finding has days_to_decision and no age; got %+v", a)
	}
	b := clock(t, s, grafanaRepo, "CVE-2026-00002")
	if b.Status != "decided" || b.Decision != "not_affected" || b.Decided != "2026-07-26T00:00:00Z" {
		t.Errorf("not_affected: decided from the statement timestamp; got %+v", b)
	}
	c := clock(t, s, grafanaRepo, "CVE-2026-00003")
	if c.Status != "undecided" || c.AgeDays == nil || *c.AgeDays != 16 || c.CeilingDays == nil || *c.CeilingDays != 90 || c.OverCeiling {
		t.Errorf("under_investigation HIGH: age 16 against 90; got %+v", c)
	}
	d := clock(t, s, grafanaRepo, "CVE-2026-00004")
	if d.Severity != "CRITICAL" || d.AgeDays == nil || *d.AgeDays != 66 || *d.CeilingDays != 30 || !d.OverCeiling {
		t.Errorf("under_investigation CRITICAL: age 66 over 30; got %+v", d)
	}
	e := clock(t, s, grafanaRepo, "CVE-2026-00005")
	if !e.KEV || *e.CeilingDays != 14 || *e.AgeDays != 21 || !e.OverCeiling {
		t.Errorf("KEV-listed: the KEV ceiling whatever the severity; got %+v", e)
	}
	if got := clock(t, s, grafanaRepo, "CVE-2026-00001").Digests; !reflect.DeepEqual(got, []string{grafanaIdx}) {
		t.Errorf("digests carrying the finding today: %v", got)
	}
}

func TestBuildStatus_ApertureAndSeverityAcrossDigests(t *testing.T) {
	in := policyInputs("2026-09-05")
	medium := TrivyVuln{VulnerabilityID: "CVE-2026-00009", PkgName: "x", Severity: "MEDIUM"}
	in.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{"9.1.2-alpine3.23"},
			Document: doc(stmt("CVE-2026-00007", "under_investigation", "2026-09-01T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00007"), medium}, nil)}},
		{Repository: valkeyRepo, Digest: compatIdx, Tags: []string{"9.1.2-alpine3.23-compat"},
			Document: doc(stmt("CVE-2026-00007", "under_investigation", "2026-09-02T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{critical("CVE-2026-00007")}, nil)}},
	}
	s := BuildStatus(in)
	if len(s.Findings) != 1 {
		t.Fatalf("MEDIUM is outside the aperture and one finding spans both digests; got %+v", s.Findings)
	}
	f := s.Findings[0]
	if f.Severity != "CRITICAL" || !reflect.DeepEqual(f.Digests, []string{valkeyIdx, compatIdx}) || f.FirstSeen != "2026-09-01T00:00:00Z" {
		t.Errorf("severity is the max across digests, first seen the earliest; got %+v", f)
	}
}

func TestBuildStatus_TwoDigestsDecideTogether(t *testing.T) {
	in := policyInputs("2026-09-05")
	plain := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx,
		Document: doc(affected("CVE-2026-00008", "2026-08-01T00:00:00Z", "2026-09-01T00:00:00Z")),
		Reports:  []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{high("CVE-2026-00008")})}}
	compat := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx,
		Document: doc(stmt("CVE-2026-00008", "under_investigation", "2026-08-01T00:00:00Z")),
		Reports:  []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00008")}, nil)}}
	in.Digests = []SupportedDigest{plain, compat}
	if f := clock(t, BuildStatus(in), valkeyRepo, "CVE-2026-00008"); f.Status != "undecided" || f.Decided != "" {
		t.Errorf("one supported digest still under investigation keeps the finding undecided; got %+v", f)
	}
	compat.Document = doc(affected("CVE-2026-00008", "2026-08-01T00:00:00Z", "2026-09-03T00:00:00Z"))
	compat.Reports = plain.Reports
	in.Digests = []SupportedDigest{plain, compat}
	f := clock(t, BuildStatus(in), valkeyRepo, "CVE-2026-00008")
	if f.Status != "decided" || f.Decided != "2026-09-03T00:00:00Z" || f.DaysToDecision == nil || *f.DaysToDecision != 33 {
		t.Errorf("decided when the last supported digest carrying it was decided; got %+v", f)
	}
}

// -----------------------------------------------------------------------------
// Req 6.46: fixed is the first day absent, carried forward from the previous status data
// -----------------------------------------------------------------------------

func previousWith(findings ...FindingClock) *StatusData {
	return &StatusData{SchemaVersion: 1, GeneratedAt: "2026-09-04", Findings: findings}
}

func TestBuildStatus_FixedIsTheFirstDayAbsent(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00010", Severity: "HIGH",
		Status: "undecided", FirstSeen: "2026-08-01T00:00:00Z"})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
		Document: doc(), Reports: []TrivyReport{present("2026-09-05T06:00:00Z", nil, nil)}}}
	f := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00010")
	if f.Status != "fixed" || f.Fixed != "2026-09-05" || f.DaysToFix == nil || *f.DaysToFix != 35 || f.AgeDays != nil {
		t.Errorf("absent from every supported digest of its repository today: fixed today, 35 days after first seen; got %+v", f)
	}

	// the day after, the date stands
	in.Today = "2026-09-06"
	in.Previous = previousWith(f)
	g := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00010")
	if g.Fixed != "2026-09-05" || *g.DaysToFix != 35 {
		t.Errorf("a fix date is carried forward, not recomputed; got %+v", g)
	}

	// and a finding that comes back is back, with its original first seen
	in.Today = "2026-09-07"
	in.Previous = previousWith(g)
	in.Digests[0].Document = doc(stmt("CVE-2026-00010", "under_investigation", "2026-09-07T06:00:00Z"))
	in.Digests[0].Reports = []TrivyReport{present("2026-09-07T06:00:00Z", []TrivyVuln{high("CVE-2026-00010")}, nil)}
	h := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00010")
	if h.Status != "undecided" || h.Fixed != "" || h.FirstSeen != "2026-08-01T00:00:00Z" || *h.AgeDays != 37 {
		t.Errorf("a returning finding clears fixed and keeps first seen; got %+v", h)
	}
}

func TestBuildStatus_NoReportInventsNoAbsence(t *testing.T) {
	in := policyInputs("2026-09-05")
	prev := FindingClock{Repository: valkeyRepo, ID: "CVE-2026-00011", Severity: "HIGH",
		Status: "undecided", FirstSeen: "2026-08-20T00:00:00Z", AgeDays: days(15), CeilingDays: days(90)}
	in.Previous = previousWith(prev)
	in.Digests = []SupportedDigest{{Repository: valkeyRepo, Digest: valkeyIdx, Document: nil, Reports: nil}}
	f := clock(t, BuildStatus(in), valkeyRepo, "CVE-2026-00011")
	if f.Status != "undecided" || f.Fixed != "" || f.AgeDays == nil || *f.AgeDays != 16 {
		t.Errorf("a repository not scanned today carries its rows forward, ages advance, nothing is declared absent; got %+v", f)
	}
}

func TestBuildStatus_FirstSeenNeverMovesLater(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00012", Severity: "HIGH",
		Status: "undecided", FirstSeen: "2026-07-01T00:00:00Z"})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
		Document: doc(stmt("CVE-2026-00012", "under_investigation", "2026-09-04T00:00:00Z")),
		Reports:  []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00012")}, nil)}}}
	if f := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00012"); f.FirstSeen != "2026-07-01T00:00:00Z" {
		t.Errorf("first seen is the earliest of the statement and the published data; got %+v", f)
	}
}

func TestBuildStatus_PresentWithoutStatementIsUndecided(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(),
		Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00013")}, nil)}}}
	f := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00013")
	if f.Status != "undecided" || f.FirstSeen != "2026-09-05T06:00:00Z" || *f.AgeDays != 0 {
		t.Errorf("a reported finding no statement names is undecided, first seen from the report; got %+v", f)
	}
}

// The compiler writes an empty timestamp into an under_investigation
// statement when the scan report it was derived from has no CreatedAt. Such a
// statement, or one whose timestamp does not parse, still opens the finding's
// clock: first seen then falls back to the report's stamp, the value used
// when no statement names the finding, so the row has an age and a ceiling.
// When some of the under_investigation statements carry a timestamp that
// parses, the earliest of those is first seen, whatever the document order.
func TestBuildStatus_OpenStatementWithoutUsableTimestampFallsBackToTheReport(t *testing.T) {
	const cve = "CVE-2026-00017"
	const reportStamp, parsable = "2026-09-03T06:00:00Z", "2026-07-01T06:00:00Z"
	open := func(ts string) VEXStatement { return stmt(cve, "under_investigation", ts) }
	for _, tc := range []struct {
		name          string
		statements    []VEXStatement
		wantFirstSeen string
		wantAge       int
		wantOver      bool
	}{
		{"empty timestamp", []VEXStatement{open("")}, reportStamp, 2, false},
		{"unparsable timestamp", []VEXStatement{open("not-a-time")}, reportStamp, 2, false},
		{"empty then parsable", []VEXStatement{open(""), open(parsable)}, parsable, 66, true},
		{"parsable then empty", []VEXStatement{open(parsable), open("")}, parsable, 66, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
				Document: doc(tc.statements...),
				Reports:  []TrivyReport{present(reportStamp, []TrivyVuln{critical(cve)}, nil)}}}
			f := clock(t, BuildStatus(in), grafanaRepo, cve)
			if f.Status != "undecided" {
				t.Errorf("an under_investigation statement means undecided; got %+v", f)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %q, got %q", tc.wantFirstSeen, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != tc.wantAge {
				got := "none"
				if f.AgeDays != nil {
					got = strconv.Itoa(*f.AgeDays)
				}
				t.Errorf("age in days: want %d, got %s", tc.wantAge, got)
			}
			if f.CeilingDays == nil || *f.CeilingDays != 30 || f.OverCeiling != tc.wantOver {
				t.Errorf("an open CRITICAL runs against its 30 day ceiling, over it: want %v; got %+v", tc.wantOver, f)
			}
		})
	}
}

// One document can hold, for one package of a CVE id, a decision
// (not_affected, fixed or affected) and an under_investigation statement side
// by side: the compiler writes one entry per binary, so one binary's copy of
// the package can be decided while another's is still open. The package then
// reads as undecided, and the statement read is the earliest
// under_investigation one. First seen is the earliest usable timestamp among
// all the statements that answer for the package, decided or open, whatever
// their order in the document: the package was known on this digest from the
// day its first statement was written, also when that statement is one
// binary's decision. This is the rule the row already follows across digests
// (TestBuildStatus_FirstSeenIsTheEarliestAcrossAllDigestsCarryingThePackage),
// so the result does not depend on whether two statements for one package
// sit in one document or in two. Keeping the decided timestamp out dates
// from the time statements were read per CVE id, when it kept another
// package's decision date out of an open clock; statements for another
// package of the id are no longer read at all
// (TestReadDigest_ReadsTheStatementsOfOnePackage). An open statement whose
// timestamp is empty does not hide a decided statement's usable one.
func TestReadDigest_DecisionAndUnderInvestigationForOnePackage(t *testing.T) {
	const cve = "CVE-2026-00014"
	const early, late = "2026-08-01T06:00:00Z", "2026-08-20T06:00:00Z"
	const pkg = "pkg:golang/example.com/a@v1.0.0"
	const binA, binB, binC = "usr/bin/a", "usr/bin/b", "usr/bin/c"
	// inBinary is a statement for the one package as one binary carries it;
	// its notes name the binary, so the statement read shows which one it is.
	inBinary := func(status, ts, binary string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		s.StatusNotes = binary
		return s
	}
	type testCase struct {
		name          string
		statements    []VEXStatement
		wantFirstSeen string
		wantBinary    string // the binary of the under_investigation statement read
	}
	cases := []testCase{}
	// decided in binary a, under investigation in binary b: both orders, the
	// decision earlier and later than the open question; first seen is the
	// earlier of the two either way
	for _, decided := range []string{"not_affected", "fixed", "affected"} {
		cases = append(cases,
			testCase{decided + " first and earlier", []VEXStatement{
				inBinary(decided, early, binA), inBinary("under_investigation", late, binB)}, early, binB},
			testCase{decided + " first and later", []VEXStatement{
				inBinary(decided, late, binA), inBinary("under_investigation", early, binB)}, early, binB},
			testCase{"under_investigation first, " + decided + " earlier", []VEXStatement{
				inBinary("under_investigation", late, binB), inBinary(decided, early, binA)}, early, binB},
			testCase{"under_investigation first, " + decided + " later", []VEXStatement{
				inBinary("under_investigation", early, binB), inBinary(decided, late, binA)}, early, binB},
		)
	}
	// under investigation in binaries b and c: the earlier of the two, in
	// either order, and the statement read is the earlier one
	cases = append(cases,
		testCase{"two under_investigation, the earlier first", []VEXStatement{
			inBinary("under_investigation", early, binB), inBinary("under_investigation", late, binC)}, early, binB},
		testCase{"two under_investigation, the later first", []VEXStatement{
			inBinary("under_investigation", late, binC), inBinary("under_investigation", early, binB)}, early, binB},
		// the open statement carries no timestamp (the compiler writes an
		// empty one when the report has no CreatedAt): the decision's
		// timestamp is the earliest usable one, not the report's stamp
		testCase{"under_investigation without a timestamp, not_affected with one", []VEXStatement{
			inBinary("not_affected", early, binA), inBinary("under_investigation", "", binB)}, early, binB},
	)
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := readDigest(doc(tc.statements...), cve, pkg, "2026-09-05T06:00:00Z")
			if !c.undecided {
				t.Errorf("an under_investigation statement for the package means undecided; got %+v", c)
			}
			if c.decision != "" || c.decided != "" {
				t.Errorf("undecided carries no decision: got decision %q, decided %q", c.decision, c.decided)
			}
			if c.statement == nil || c.statement.Status != "under_investigation" || c.statement.StatusNotes != tc.wantBinary {
				t.Errorf("the statement read is the under_investigation one of %s; got %+v", tc.wantBinary, c.statement)
			}
			if c.firstSeen != tc.wantFirstSeen {
				t.Errorf("first seen is the earliest usable timestamp of all the package's statements: want %s, got %s", tc.wantFirstSeen, c.firstSeen)
			}
		})
	}
}

// A digest's document is read for one package of a CVE id (the owner's
// decision of 2026-11-29: one row per repository, CVE id and package). Only
// the statements that answer for that package are considered: a statement
// whose subcomponents name the package, compared by package identity (the
// purl without version, qualifiers and subpath, so a hand statement without
// a version and a compiler statement carrying another version both answer),
// or a statement with a product naming no subcomponent, which answers every
// package of its id. A finding whose report gives no purl has the empty
// package, and only a statement with a product naming no subcomponent
// answers it. A package no statement answers for is undecided from the
// report's stamp, whatever the document says about the id's other packages.
func TestReadDigest_ReadsTheStatementsOfOnePackage(t *testing.T) {
	const cve = "CVE-2026-00019"
	const dayA, dayB, dayAll, reportStamp = "2026-08-01T06:00:00Z", "2026-08-20T06:00:00Z", "2026-08-10T06:00:00Z", "2026-09-05T06:00:00Z"
	const pkgA, pkgB, pkgC = "pkg:golang/example.com/a", "pkg:golang/example.com/b", "pkg:golang/example.com/c"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	// package a decided by a hand statement without a version, package b
	// under investigation by a compiler statement carrying its version
	perPackage := []VEXStatement{
		scoped("not_affected", dayA, pkgA),
		scoped("under_investigation", dayB, pkgB+"@v1.0.0"),
	}
	// the same, plus a statement whose product names no subcomponent
	withAll := append(append([]VEXStatement{}, perPackage...), stmt(cve, "fixed", dayAll))
	for _, tc := range []struct {
		name          string
		statements    []VEXStatement
		pkg           string // the package the document is read for
		wantUndecided bool
		wantDecision  string
		wantDecided   string
		wantFirstSeen string
		wantStatement string // the timestamp of the statement read, empty for none
	}{
		{"package a reads its own decision", perPackage, pkgA + "@v1.0.0", false, "not_affected", dayA, dayA, dayA},
		{"package b, asked with another version, reads its own open question", perPackage, pkgB + "@v1.1.0", true, "", "", dayB, dayB},
		{"package c has no statement", perPackage, pkgC + "@v1.0.0", true, "", "", reportStamp, ""},
		{"the empty package has no statement", perPackage, "", true, "", "", reportStamp, ""},
		{"package c reads the statement naming no subcomponent", withAll, pkgC + "@v1.0.0", false, "fixed", dayAll, dayAll, dayAll},
		{"the empty package reads the statement naming no subcomponent", withAll, "", false, "fixed", dayAll, dayAll, dayAll},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := readDigest(doc(tc.statements...), cve, tc.pkg, reportStamp)
			if c.undecided != tc.wantUndecided {
				t.Errorf("undecided: want %v, got %v", tc.wantUndecided, c.undecided)
			}
			if c.decision != tc.wantDecision || c.decided != tc.wantDecided {
				t.Errorf("decision: want %q at %q, got %q at %q", tc.wantDecision, tc.wantDecided, c.decision, c.decided)
			}
			if c.firstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, c.firstSeen)
			}
			got := ""
			if c.statement != nil {
				got = c.statement.Timestamp
			}
			if got != tc.wantStatement {
				t.Errorf("the statement read: want the one of %q, got %+v", tc.wantStatement, c.statement)
			}
		})
	}
}

// One package of a CVE id is one row for every supported digest of a
// repository that carries it. Where those digests agree on whether the
// package is open, the row's first seen is the earliest across them, whatever
// the order of the digests: the earlier of two open statements where both
// digests have the package under investigation, the earlier of two decisions
// where both have it decided.
func TestBuildStatus_FirstSeenAcrossDigestsAgreeingOnOnePackageIsTheEarliest(t *testing.T) {
	const cve = "CVE-2026-00016"
	const decidedEarly, decidedLate = "2026-06-01T00:00:00Z", "2026-07-01T00:00:00Z"
	const openEarly, openLate = "2026-08-10T00:00:00Z", "2026-08-20T00:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	// on is a digest carrying the package, with one statement for it in its
	// document. Under investigation the finding is reported, decided it is
	// suppressed: present today either way.
	on := func(idx, status, ts string) SupportedDigest {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(s)}
		if status == "under_investigation" {
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)}
		} else {
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")})}
		}
		return d
	}
	openLater, openEarlier := on(valkeyIdx, "under_investigation", openLate), on(compatIdx, "under_investigation", openEarly)
	decidedFirst, decidedLater := on(valkeyIdx, "not_affected", decidedEarly), on(compatIdx, "not_affected", decidedLate)

	for _, tc := range []struct {
		name          string
		digests       []SupportedDigest
		wantStatus    string
		wantFirstSeen string
		wantAge       *int // undecided only
	}{
		{"both digests undecided: the earliest of the two, the later first",
			[]SupportedDigest{openLater, openEarlier}, "undecided", openEarly, days(26)},
		{"both digests undecided: the earliest of the two, the earlier first",
			[]SupportedDigest{openEarlier, openLater}, "undecided", openEarly, days(26)},
		{"both digests decided: the earliest of the two, the earlier first",
			[]SupportedDigest{decidedFirst, decidedLater}, "decided", decidedEarly, nil},
		{"both digests decided: the earliest of the two, the later first",
			[]SupportedDigest{decidedLater, decidedFirst}, "decided", decidedEarly, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f, ok := packageClock(BuildStatus(in), valkeyRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if len(f.Digests) != 2 {
				t.Errorf("both digests carry the package: want both on its row, got %v", f.Digests)
			}
			if f.Status != tc.wantStatus {
				t.Errorf("status: want %q, got %q", tc.wantStatus, f.Status)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, f.FirstSeen)
			}
			switch {
			case tc.wantAge == nil && f.AgeDays != nil:
				t.Errorf("a decided finding has no age; got %d", *f.AgeDays)
			case tc.wantAge != nil && f.AgeDays == nil:
				t.Errorf("age: want %d, got none", *tc.wantAge)
			case tc.wantAge != nil && *f.AgeDays != *tc.wantAge:
				t.Errorf("age: want %d, got %d", *tc.wantAge, *f.AgeDays)
			}
			if tc.wantStatus == "undecided" && f.OverCeiling {
				t.Errorf("an open finding of %d days is under the HIGH ceiling of 90; got over ceiling", *tc.wantAge)
			}
		})
	}
}

// First seen of a row is the earliest across all digests carrying the
// package today, decided or not (the owner's decision of 2026-11-29; Req
// 6.46). With one row per package the same package was already there on the
// decided digest, so an open statement on another digest does not start the
// clock again: under investigation since 2026-08-20 on one digest and
// not_affected since 2026-06-01 on another, the row is undecided and its
// first seen is 2026-06-01, whatever the order of the digests and however
// many decided digests stand beside the open one.
func TestBuildStatus_FirstSeenIsTheEarliestAcrossAllDigestsCarryingThePackage(t *testing.T) {
	const cve = "CVE-2026-00047"
	const decidedEarly, decidedLate = "2026-06-01T00:00:00Z", "2026-07-01T00:00:00Z"
	const openAt = "2026-08-20T00:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	// on is a digest carrying the package, with one statement for it in its
	// document. Under investigation the finding is reported, decided it is
	// suppressed: present today either way.
	on := func(idx, status, ts string) SupportedDigest {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(s)}
		if status == "under_investigation" {
			d.Reports = []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)}
		} else {
			d.Reports = []TrivyReport{present("2026-08-22T06:00:00Z", nil, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")})}
		}
		return d
	}
	open := on(valkeyIdx, "under_investigation", openAt)
	decided := on(compatIdx, "not_affected", decidedEarly)
	// a third digest of the repository, decided later than the other one
	decidedLater := on(grafanaIdx, "not_affected", decidedLate)

	for _, tc := range []struct {
		name    string
		digests []SupportedDigest
	}{
		{"one digest undecided, one decided earlier: the undecided digest first",
			[]SupportedDigest{open, decided}},
		{"one digest undecided, one decided earlier: the decided digest first",
			[]SupportedDigest{decided, open}},
		{"three digests: the undecided one between two decided ones, the earliest last",
			[]SupportedDigest{decidedLater, open, decided}},
		{"three digests: the undecided one last, the earliest first",
			[]SupportedDigest{decided, decidedLater, open}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Digests = tc.digests
			f, ok := packageClock(BuildStatus(in), valkeyRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if len(f.Digests) != len(tc.digests) {
				t.Errorf("every digest carries the package: want %d on its row, got %v", len(tc.digests), f.Digests)
			}
			if f.Status != "undecided" {
				t.Errorf("a digest is undecided: the row is undecided; got status %q", f.Status)
			}
			if f.FirstSeen != decidedEarly {
				t.Errorf("first seen: want %s, the earliest of all digests carrying the package; got %s", decidedEarly, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 82 {
				t.Errorf("age: want 82, got %s", intOrNA(f.AgeDays))
			}
			if f.OverCeiling {
				t.Errorf("an open finding of 82 days is under the HIGH ceiling of 90; got over ceiling")
			}
		})
	}
}

// Against the row published before for the same package, first seen is
// simply the earlier of the two (the owner's decision of 2026-11-29; Req
// 6.46): today's evidence can move it earlier and never later, whether the
// row was published as decided or undecided and whichever it is today. A
// decision that lapsed keeps its date either way: the compiler carries the
// package's first seen forward in the open statement's own timestamp. A
// second package opening under a decided id is not a case of this rule, it
// is a row of its own with its own clock (TestBuildStatus_OneRowPerPackage).
func TestBuildStatus_FirstSeenIsTheEarlierOfTodaysAndThePublishedRowOfThePackage(t *testing.T) {
	const cve = "CVE-2026-00034"
	const publishedFirstSeen, publishedDecided = "2026-07-01T00:00:00Z", "2026-07-05T00:00:00Z"
	const openEarlier, openLater = "2026-06-20T00:00:00Z", "2026-08-20T00:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	scoped := func(status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		return s
	}
	publishedDecision := FindingClock{Repository: grafanaRepo, ID: cve, Package: pkg, Severity: "HIGH",
		Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided}
	publishedOpen := FindingClock{Repository: grafanaRepo, ID: cve, Package: pkg, Severity: "HIGH",
		Status: "undecided", FirstSeen: publishedFirstSeen}

	for _, tc := range []struct {
		name          string
		previous      FindingClock
		statement     VEXStatement
		wantStatus    string
		wantFirstSeen string
		wantAge       *int // undecided only
	}{
		{"published decided, the decision lapsed: the package's first seen carried in the open statement",
			publishedDecision, scoped("under_investigation", publishedFirstSeen),
			"undecided", publishedFirstSeen, days(52)},
		{"published decided, the open statement is earlier than the published first seen: the statement's",
			publishedDecision, scoped("under_investigation", openEarlier),
			"undecided", openEarlier, days(63)},
		{"published undecided, still undecided with a later statement: the published first seen stands",
			publishedOpen, scoped("under_investigation", openLater),
			"undecided", publishedFirstSeen, days(52)},
		{"published decided, still decided with a later statement: the published first seen stands",
			publishedDecision, scoped("not_affected", publishedDecided),
			"decided", publishedFirstSeen, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(tc.previous)
			// an open package is reported, a decided one suppressed: present
			// today either way
			report := present("2026-08-22T06:00:00Z", nil, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")})
			if tc.wantStatus == "undecided" {
				report = present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)
			}
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
				Document: doc(tc.statement), Reports: []TrivyReport{report}}}
			f, ok := packageClock(BuildStatus(in), grafanaRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if f.Status != tc.wantStatus {
				t.Errorf("status: want %q, got %q", tc.wantStatus, f.Status)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, f.FirstSeen)
			}
			switch {
			case tc.wantAge == nil && f.AgeDays != nil:
				t.Errorf("a decided finding has no age; got %d", *f.AgeDays)
			case tc.wantAge != nil && f.AgeDays == nil:
				t.Errorf("age: want %d, got none", *tc.wantAge)
			case tc.wantAge != nil && *f.AgeDays != *tc.wantAge:
				t.Errorf("age: want %d, got %d", *tc.wantAge, *f.AgeDays)
			}
		})
	}
}

// A package's row published as decided keeps its published first seen when
// the decision is gone today and the package reads as undecided: a digest
// without a document, a document without a statement for the package, a
// second digest carrying the package without a document, and a withdrawn
// decision whose open statement the compiler stamped today. First seen is
// the earlier of today's and the published one, so none of them restarts
// the clock of an old finding at age 0 (Req 6.46).
func TestBuildStatus_PublishedFirstSeenStandsWhenThePackagesDecisionIsGone(t *testing.T) {
	const cve = "CVE-2026-00041"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z" // today's report: the fallback where no statement gives a first seen
	const compiledToday = "2026-08-22T05:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	scoped := func(status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		return s
	}
	// a digest whose document holds decisions only has the finding
	// suppressed; any other digest (no document, no statement for the
	// package, the package under investigation) reports it: present today
	// either way, on the one package
	digest := func(idx string, document *VEXDocument) SupportedDigest {
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: document}
		decidedOnly := document != nil && len(document.Statements) > 0
		if document != nil {
			for _, s := range document.Statements {
				decidedOnly = decidedOnly && s.Status != "under_investigation"
			}
		}
		if decidedOnly {
			d.Reports = []TrivyReport{present(reportStamp, nil, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")})}
		} else {
			d.Reports = []TrivyReport{present(reportStamp, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)}
		}
		return d
	}

	for _, tc := range []struct {
		name    string
		digests []SupportedDigest
	}{
		{"the digest has no document today",
			[]SupportedDigest{digest(valkeyIdx, nil)}},
		{"the document has no statement for the package",
			[]SupportedDigest{digest(valkeyIdx, doc())}},
		{"one digest still decided, a second digest without a document",
			[]SupportedDigest{digest(valkeyIdx, doc(scoped("not_affected", publishedDecided))), digest(compatIdx, nil)}},
		{"the decision was withdrawn, only an open statement stamped today remains",
			[]SupportedDigest{digest(valkeyIdx, doc(scoped("under_investigation", compiledToday)))}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Package: pkg, Severity: "HIGH",
				Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
			in.Digests = tc.digests
			f, ok := packageClock(BuildStatus(in), valkeyRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if f.Status != "undecided" {
				t.Errorf("status: want %q, got %q", "undecided", f.Status)
			}
			if f.FirstSeen != publishedFirstSeen {
				t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
			}
			switch {
			case f.AgeDays == nil:
				t.Errorf("age: want 174, got none")
			case *f.AgeDays != 174:
				t.Errorf("age: want 174, got %d", *f.AgeDays)
			}
		})
	}
}

// Against the row published before for the same package, first seen never
// moves later, and there is no exception (the owner's decision of
// 2026-11-29; Req 6.46). A decision that still stands under the id today
// does not let an open statement's own later day replace the published
// first seen: not when it stands for the same package in another binary of
// the same digest, not when it stands for another package of the id (that
// package has its own row and its own clock), and not when it stands for
// the same package on another digest, whatever the order of the digests.
// The package was first seen on the published day, so an old finding that
// is open today is aged from then and stands over its ceiling.
func TestBuildStatus_PublishedFirstSeenOfThePackageNeverMovesLater(t *testing.T) {
	const cve = "CVE-2026-00046"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z"
	const openLater = "2026-08-20T00:00:00Z"
	const decidedOnTheOtherDigest = "2026-06-01T00:00:00Z"
	const pkg, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	on := func(p, status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: p + "@v1.0.0"}}
		return s
	}
	// an open package is reported, a decided one suppressed: present today
	// either way
	reported := []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}
	// the package under investigation on the plain digest, decided on the
	// compat digest
	openDigest := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx,
		Document: doc(on(pkg, "under_investigation", openLater)),
		Reports:  []TrivyReport{present(reportStamp, reported, nil)}}
	decidedDigest := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx,
		Document: doc(on(pkg, "not_affected", decidedOnTheOtherDigest)),
		Reports:  []TrivyReport{present(reportStamp, nil, reported)}}

	for _, tc := range []struct {
		name    string
		digests []SupportedDigest
	}{
		// the compiler writes one entry per binary: one binary's copy of the
		// package is still decided, another's is open
		{"one document decides the package in one binary and has it under investigation in another",
			[]SupportedDigest{{Repository: valkeyRepo, Digest: valkeyIdx,
				Document: doc(on(pkg, "not_affected", publishedDecided), on(pkg, "under_investigation", openLater)),
				Reports:  []TrivyReport{present(reportStamp, reported, nil)}}}},
		{"the package is under investigation, another package of the id is decided and suppressed on the same digest",
			[]SupportedDigest{{Repository: valkeyRepo, Digest: valkeyIdx,
				Document: doc(on(pkg, "under_investigation", openLater), on(pkgB, "not_affected", publishedDecided)),
				Reports:  []TrivyReport{present(reportStamp, reported, []TrivyVuln{highOn(cve, pkgB+"@v1.0.0")})}}}},
		{"under investigation on one digest, decided on another: the undecided digest first",
			[]SupportedDigest{openDigest, decidedDigest}},
		{"under investigation on one digest, decided on another: the decided digest first",
			[]SupportedDigest{decidedDigest, openDigest}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Package: pkg, Severity: "HIGH",
				Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
			in.Digests = tc.digests
			f, ok := packageClock(BuildStatus(in), valkeyRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if f.Status != "undecided" {
				t.Errorf("status: want %q, got %q", "undecided", f.Status)
			}
			if f.FirstSeen != publishedFirstSeen {
				t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 174 {
				t.Errorf("age: want 174, got %s", intOrNA(f.AgeDays))
			}
			if !f.OverCeiling {
				t.Errorf("an open finding of 174 days is over the HIGH ceiling of 90; got under the ceiling")
			}
		})
	}
}

// The status published before the rows were split per package has rows
// without a package (the fenced JSON of the status issue, read back as the
// previous data). Such a row is about the finding as such. Where its CVE id
// is present today on one or more packages of the repository, it hands its
// first seen to each of those rows (the earlier of the package's own and the
// handed one) and is replaced by them: it is not carried forward and does
// not read as fixed, which would be a fix date invented beside a clock
// reset (Req 6.46). Where its id is absent today it is carried forward as
// before, still without a package. A published row with a package is never
// used for another package.
func TestBuildStatus_PublishedRowWithoutAPackageHandsItsClockOn(t *testing.T) {
	const cve = "CVE-2026-00052"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z"
	const openA, openB = "2026-08-20T00:00:00Z", "2026-08-21T00:00:00Z" // the packages' own statements, later than published
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	on := func(p, status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: p + "@v1.0.0"}}
		return s
	}
	// one fully scanned digest of the repository: the document and what the
	// report lists, reported (open) or suppressed (decided)
	build := func(previous FindingClock, document *VEXDocument, reported, suppressed []TrivyVuln) StatusData {
		in := policyInputs("2026-08-22")
		in.Previous = previousWith(previous)
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
			Document: document, Reports: []TrivyReport{present(reportStamp, reported, suppressed)}}}
		return BuildStatus(in)
	}
	// the rows of the id, and that none of them is the published row carried
	// forward: no row without a package and no row read as fixed
	replaced := func(t *testing.T, s StatusData, want int) {
		t.Helper()
		if len(s.Findings) != want {
			t.Errorf("rows: want %d, got %d: %+v", want, len(s.Findings), s.Findings)
		}
		if f, ok := packageClock(s, grafanaRepo, cve, ""); ok {
			t.Errorf("the published row without a package is replaced by the package rows: want no row with the empty package, got %+v", f)
		}
		if s.Aggregates.Fixed != 0 {
			t.Errorf("the id is present today: want no fixed row, got %d in %+v", s.Aggregates.Fixed, s.Findings)
		}
	}
	publishedOpen := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH",
		Status: "undecided", FirstSeen: publishedFirstSeen}

	t.Run("published undecided, the id on one package today: the package's row takes the published first seen", func(t *testing.T) {
		s := build(publishedOpen, doc(on(pkgA, "under_investigation", openA)),
			[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0")}, nil)
		replaced(t, s, 1)
		f, ok := packageClock(s, grafanaRepo, cve, pkgA)
		if !ok {
			t.Fatalf("want a row for package %q, got %+v", pkgA, s.Findings)
		}
		if f.Status != "undecided" {
			t.Errorf("status: want %q, got %q", "undecided", f.Status)
		}
		if f.FirstSeen != publishedFirstSeen {
			t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
		}
		if f.AgeDays == nil || *f.AgeDays != 174 {
			t.Errorf("age: want 174, got %s", intOrNA(f.AgeDays))
		}
		if !f.OverCeiling {
			t.Errorf("an open finding of 174 days is over the HIGH ceiling of 90; got under the ceiling")
		}
	})

	t.Run("published decided, the package still decided today: decided, with the published first seen", func(t *testing.T) {
		published := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH",
			Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided,
			Attested: &AttestedDecision{Status: "not_affected"}}
		// today's statement alone would give first seen its own timestamp,
		// the decision day
		s := build(published, doc(on(pkgA, "not_affected", publishedDecided)),
			nil, []TrivyVuln{highOn(cve, pkgA+"@v1.0.0")})
		replaced(t, s, 1)
		f, ok := packageClock(s, grafanaRepo, cve, pkgA)
		if !ok {
			t.Fatalf("want a row for package %q, got %+v", pkgA, s.Findings)
		}
		if f.Status != "decided" || f.Decision != "not_affected" || f.Decided != publishedDecided {
			t.Errorf("want decided not_affected at %s, got %q %q at %q", publishedDecided, f.Status, f.Decision, f.Decided)
		}
		if f.FirstSeen != publishedFirstSeen {
			t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
		}
		if f.DaysToDecision == nil || *f.DaysToDecision != 4 {
			t.Errorf("days to decision: want 4, got %s", intOrNA(f.DaysToDecision))
		}
		if f.Attested == nil || f.Attested.Status != "not_affected" {
			t.Errorf("attested: want the package's not_affected statement, got %+v", f.Attested)
		}
	})

	// The accepted flaw of the migration: the published row does not say
	// which package it was about, so an id present today on two packages
	// gives both the published first seen, also the one that arrived later.
	t.Run("published undecided, the id on two packages today: both rows take the published first seen", func(t *testing.T) {
		s := build(publishedOpen, doc(on(pkgA, "under_investigation", openA), on(pkgB, "under_investigation", openB)),
			[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0"), highOn(cve, pkgB+"@v1.0.0")}, nil)
		replaced(t, s, 2)
		for _, pkg := range []string{pkgA, pkgB} {
			f, ok := packageClock(s, grafanaRepo, cve, pkg)
			if !ok {
				t.Errorf("want a row for package %q, got %+v", pkg, s.Findings)
				continue
			}
			if f.Status != "undecided" {
				t.Errorf("%s status: want %q, got %q", pkg, "undecided", f.Status)
			}
			if f.FirstSeen != publishedFirstSeen {
				t.Errorf("%s first seen: want the published %s, got %s", pkg, publishedFirstSeen, f.FirstSeen)
			}
		}
	})

	t.Run("published undecided, the id absent today from a fully scanned repository: carried forward without a package, fixed today", func(t *testing.T) {
		s := build(publishedOpen, doc(), nil, nil)
		if len(s.Findings) != 1 {
			t.Errorf("rows: want 1, got %d: %+v", len(s.Findings), s.Findings)
		}
		f, ok := packageClock(s, grafanaRepo, cve, "")
		if !ok {
			t.Fatalf("want the published row carried forward with the empty package, got %+v", s.Findings)
		}
		if f.Status != "fixed" || f.Fixed != "2026-08-22" {
			t.Errorf("want fixed on 2026-08-22, got %q on %q", f.Status, f.Fixed)
		}
		if f.FirstSeen != publishedFirstSeen {
			t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
		}
		if f.DaysToFix == nil || *f.DaysToFix != 174 {
			t.Errorf("days to fix: want 174, got %s", intOrNA(f.DaysToFix))
		}
	})

	// A returning finding clears fixed and keeps first seen
	// (TestBuildStatus_FixedIsTheFirstDayAbsent); it does the same across
	// the migration.
	t.Run("published fixed, the id back today on a package: the package's row is open again with the published first seen", func(t *testing.T) {
		published := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH",
			Status: "fixed", FirstSeen: publishedFirstSeen, Fixed: "2026-08-10", DaysToFix: days(162)}
		s := build(published, doc(on(pkgA, "under_investigation", openA)),
			[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0")}, nil)
		replaced(t, s, 1)
		f, ok := packageClock(s, grafanaRepo, cve, pkgA)
		if !ok {
			t.Fatalf("want a row for package %q, got %+v", pkgA, s.Findings)
		}
		if f.Status != "undecided" || f.Fixed != "" || f.DaysToFix != nil {
			t.Errorf("a returning finding clears fixed: want undecided without a fix date, got %q fixed %q, days to fix %s", f.Status, f.Fixed, intOrNA(f.DaysToFix))
		}
		if f.FirstSeen != publishedFirstSeen {
			t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
		}
		if f.AgeDays == nil || *f.AgeDays != 174 {
			t.Errorf("age: want 174, got %s", intOrNA(f.AgeDays))
		}
	})

	t.Run("published with package a, the id on package b only today: b keeps its own first seen, a reads fixed", func(t *testing.T) {
		published := publishedOpen
		published.Package = pkgA
		s := build(published, doc(on(pkgB, "under_investigation", openB)),
			[]TrivyVuln{highOn(cve, pkgB+"@v1.0.0")}, nil)
		if len(s.Findings) != 2 {
			t.Errorf("rows: want 2 (package a carried forward, package b), got %d: %+v", len(s.Findings), s.Findings)
		}
		if b, ok := packageClock(s, grafanaRepo, cve, pkgB); !ok {
			t.Errorf("want a row for package %q, got %+v", pkgB, s.Findings)
		} else {
			if b.Status != "undecided" {
				t.Errorf("package b status: want %q, got %q", "undecided", b.Status)
			}
			if b.FirstSeen != openB {
				t.Errorf("package b first seen: want its own statement's %s, got %s", openB, b.FirstSeen)
			}
			if b.AgeDays == nil || *b.AgeDays != 1 {
				t.Errorf("package b age: want 1, got %s", intOrNA(b.AgeDays))
			}
		}
		if a, ok := packageClock(s, grafanaRepo, cve, pkgA); !ok {
			t.Errorf("want the published row of package %q carried forward, got %+v", pkgA, s.Findings)
		} else if a.Status != "fixed" || a.Fixed != "2026-08-22" || a.FirstSeen != publishedFirstSeen {
			t.Errorf("package a: want fixed on 2026-08-22 with first seen %s, got %q on %q, first seen %s", publishedFirstSeen, a.Status, a.Fixed, a.FirstSeen)
		}
	})
}

// A row without a package is not always a row published before the rows
// were split per package: a finding whose report gives no purl has the empty
// package, and its row is that finding's own. So the published row without a
// package is replaced only when it actually handed its clock to a package
// row on this run, and it hands its clock on only when its id is not
// reported today without a purl. Otherwise it is an ordinary row: continued
// while its finding is present, fixed on the first day it is absent from a
// fully scanned repository (Req 6.46). A row that disappears without a fix
// date, or a package that starts with another finding's first seen, would be
// a clock invented.
func TestBuildStatus_ARowWithoutAPackageOfItsOwnIsNotMistakenForAPublishedOne(t *testing.T) {
	const cve = "CVE-2026-00069"
	const publishedFirstSeen = "2026-03-10T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z"
	on := func(p, status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: p}}
		return s
	}
	// one fully scanned digest of the repository: the document and what the
	// report lists as reported (open)
	build := func(previous []FindingClock, document *VEXDocument, reported []TrivyVuln) StatusData {
		in := policyInputs("2026-08-22")
		in.Previous = previousWith(previous...)
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
			Document: document, Reports: []TrivyReport{present(reportStamp, reported, nil)}}}
		return BuildStatus(in)
	}
	// the row of the finding whose report gave no purl, published undecided
	withoutAPackage := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH", Digests: []string{grafanaIdx},
		Status: "undecided", FirstSeen: publishedFirstSeen}

	// The only package found today has a published row of its own, so the
	// row without a package handed its clock to nobody: it is not replaced,
	// its finding left.
	t.Run("its finding is absent today, the package found has a published row of its own: fixed today, first seen kept", func(t *testing.T) {
		const stdlib, stdlibSeen = "pkg:golang/stdlib", "2026-04-01T00:00:00Z"
		s := build([]FindingClock{withoutAPackage,
			{Repository: grafanaRepo, ID: cve, Package: stdlib, Severity: "HIGH", Digests: []string{grafanaIdx},
				Status: "undecided", FirstSeen: stdlibSeen}},
			doc(on(stdlib+"@v1.25.0", "under_investigation", stdlibSeen)),
			[]TrivyVuln{highOn(cve, stdlib+"@v1.25.0")})
		if len(s.Findings) != 2 {
			t.Errorf("rows: want 2 (the row without a package fixed, stdlib open), got %d: %+v", len(s.Findings), s.Findings)
		}
		if f, ok := packageClock(s, grafanaRepo, cve, ""); !ok {
			t.Errorf("the row without a package: want it kept and fixed, got none in %+v", s.Findings)
		} else {
			if f.Status != "fixed" || f.Fixed != "2026-08-22" {
				t.Errorf("the row without a package: want fixed on 2026-08-22, got %q on %q", f.Status, f.Fixed)
			}
			if f.FirstSeen != publishedFirstSeen {
				t.Errorf("the row without a package first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
			}
			if f.DaysToFix == nil || *f.DaysToFix != 165 {
				t.Errorf("the row without a package days to fix: want 165, got %s", intOrNA(f.DaysToFix))
			}
		}
		if f, ok := packageClock(s, grafanaRepo, cve, stdlib); !ok {
			t.Errorf("want a row for package %q, got %+v", stdlib, s.Findings)
		} else if f.Status != "undecided" || f.FirstSeen != stdlibSeen {
			t.Errorf("stdlib: want undecided with its own first seen %s, got %q with %s", stdlibSeen, f.Status, f.FirstSeen)
		}
		if s.Aggregates.Fixed != 1 || s.Aggregates.Undecided != 1 {
			t.Errorf("aggregates count rows: want 1 fixed and 1 undecided, got %d and %d", s.Aggregates.Fixed, s.Aggregates.Undecided)
		}
	})

	// The id is still reported today without a purl, so the published row
	// is that finding's own and continues. A package reported today for the
	// first time starts its own clock.
	t.Run("its finding is still reported without a purl, a package arrives today: the package is first seen by its own statement", func(t *testing.T) {
		const xnet, xnetSeen = "pkg:golang/golang.org/x/net", "2026-08-21T00:00:00Z"
		s := build([]FindingClock{withoutAPackage},
			doc(on(xnet+"@v0.30.0", "under_investigation", xnetSeen)),
			[]TrivyVuln{high(cve), highOn(cve, xnet+"@v0.30.0")})
		if len(s.Findings) != 2 {
			t.Errorf("rows: want 2 (the row without a package and x/net, both open), got %d: %+v", len(s.Findings), s.Findings)
		}
		if f, ok := packageClock(s, grafanaRepo, cve, xnet); !ok {
			t.Errorf("want a row for package %q, got %+v", xnet, s.Findings)
		} else {
			if f.Status != "undecided" {
				t.Errorf("x/net status: want %q, got %q", "undecided", f.Status)
			}
			if f.FirstSeen != xnetSeen {
				t.Errorf("x/net first seen: want its own statement's %s, got %s", xnetSeen, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 1 {
				t.Errorf("x/net age: want 1, got %s", intOrNA(f.AgeDays))
			}
		}
		if f, ok := packageClock(s, grafanaRepo, cve, ""); !ok {
			t.Errorf("the row without a package: want it continued, got none in %+v", s.Findings)
		} else {
			if f.Status != "undecided" || f.Fixed != "" {
				t.Errorf("the row without a package: want undecided and not fixed, got %q fixed %q", f.Status, f.Fixed)
			}
			if f.FirstSeen != publishedFirstSeen {
				t.Errorf("the row without a package first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 165 {
				t.Errorf("the row without a package age: want 165, got %s", intOrNA(f.AgeDays))
			}
		}
		if s.Aggregates.Fixed != 0 || s.Aggregates.Undecided != 2 {
			t.Errorf("aggregates count rows: want 0 fixed and 2 undecided, got %d and %d", s.Aggregates.Fixed, s.Aggregates.Undecided)
		}
	})
}

// One package of a CVE id is one row for all supported digests of a
// repository that carry it, and while
// any digest is undecided the row publishes one open statement beside its
// first seen. That statement is the earliest under_investigation statement
// across the undecided digests, whatever the order of the digests, so a
// reordered input publishes the same row. First seen is the earliest across
// all digests carrying the package (the owner's decision of 2026-11-29):
// where a decided digest's statement is the earlier one, first seen is that
// statement's and the statement published is still the open one. A decided
// digest's statement is never published on an undecided row, before or after
// the undecided digest: the row is open, and a decision beside an open clock
// would read as an answer nobody gave (Req 6.46, 6.47).
func TestBuildStatus_UndecidedRowPublishesTheEarliestOpenStatementWhateverTheOrder(t *testing.T) {
	const cve = "CVE-2026-00018"
	const decidedAt = "2026-08-01T00:00:00Z"
	const openEarly, openLate = "2026-08-10T00:00:00Z", "2026-08-20T00:00:00Z"
	// on is a digest whose document holds one statement of the given status
	// and timestamp; its text names the digest, so the published statement
	// shows which digest's statement was read. An undecided digest reports
	// the finding, a decided one has it suppressed: present today either way.
	on := func(idx, status, ts string) SupportedDigest {
		s := stmt(cve, status, ts)
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx}
		if status == "under_investigation" {
			s.StatusNotes = "open on " + idx
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high(cve)}, nil)}
		} else {
			s.ImpactStatement = "decision on " + idx
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{high(cve)})}
		}
		d.Document = doc(s)
		return d
	}
	earlier, later := on(compatIdx, "under_investigation", openEarly), on(valkeyIdx, "under_investigation", openLate)
	decided := on(valkeyIdx, "not_affected", decidedAt)

	for _, tc := range []struct {
		name          string
		digests       []SupportedDigest
		wantFirstSeen string
		wantDigest    string // the digest of the open statement published
	}{
		{"both digests undecided: the earlier open statement, its digest first",
			[]SupportedDigest{earlier, later}, openEarly, compatIdx},
		{"both digests undecided: the earlier open statement, its digest second",
			[]SupportedDigest{later, earlier}, openEarly, compatIdx},
		{"one digest undecided, one decided: the open statement, the undecided digest first",
			[]SupportedDigest{earlier, decided}, decidedAt, compatIdx},
		{"one digest undecided, one decided: the open statement, the decided digest first",
			[]SupportedDigest{decided, earlier}, decidedAt, compatIdx},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" {
				t.Errorf("a digest is undecided: the finding is undecided; got status %q", f.Status)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, f.FirstSeen)
			}
			wantNotes := "open on " + tc.wantDigest
			if f.Attested == nil || f.Attested.Status != "under_investigation" || f.Attested.Notes != wantNotes {
				t.Errorf("the statement published is the open one first seen is taken from: want status %q, notes %q; got %+v",
					"under_investigation", wantNotes, f.Attested)
			}
		})
	}
}

// One document can hold, for one package of a CVE id, decided statements
// that disagree: the compiler writes one entry per binary, so the package can
// be not_affected in one binary and carry an accepted-risk exception
// (affected) in another. The package's decision is then the weakest answer,
// affected over not_affected over fixed (the order closeCovered grades by),
// never the earliest one: a shipped accepted risk must not disappear behind
// an earlier not_affected for another binary. The decision time and the
// statement published are those of the earliest statement carrying that
// weakest status, whatever the order of the statements in the document.
// Decisions for different packages of the id never meet: each package is a
// row of its own (TestBuildStatus_OneRowPerPackage).
func TestBuildStatus_DisagreeingDecisionsForOnePackageReadAsTheWeakest(t *testing.T) {
	const cve = "CVE-2026-00015"
	const early, mid, late = "2026-08-04T00:00:00Z", "2026-08-10T00:00:00Z", "2026-08-20T00:00:00Z"
	const compiled = "2026-09-03T20:37:32Z" // an affected statement's own timestamp: the compile time, never its decision time
	const pkg = "pkg:golang/example.com/a"
	const binA, binB, binC = "usr/bin/a", "usr/bin/b", "usr/bin/c"
	// decidedIn is a statement of the given status for the one package as one
	// binary carries it, decided at the given time; its text names the
	// binary, so the published decision shows which statement was read.
	decidedIn := func(status, at, binary string) VEXStatement {
		var s VEXStatement
		if status == "affected" {
			s = affected(cve, compiled, at)
			s.ActionStatement = "decision for " + binary
		} else {
			s = stmt(cve, status, at)
			s.ImpactStatement = "decision for " + binary
		}
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		return s
	}
	type testCase struct {
		name         string
		statements   []VEXStatement
		wantDecision string
		wantDecided  string
		wantBinary   string // the binary of the statement the decision is read from
	}
	cases := []testCase{}
	// two decisions that disagree, the stronger in binary a and the weaker in
	// binary b: both document orders, the weaker earlier, later and at the
	// same time
	for _, pair := range [][2]string{{"affected", "not_affected"}, {"affected", "fixed"}, {"not_affected", "fixed"}} {
		weaker, stronger := pair[0], pair[1]
		for _, when := range []struct{ name, weakerAt, strongerAt string }{
			{weaker + " earlier", early, mid},
			{weaker + " later", mid, early},
			{"both at the same time", mid, mid},
		} {
			w, s := decidedIn(weaker, when.weakerAt, binB), decidedIn(stronger, when.strongerAt, binA)
			cases = append(cases,
				testCase{weaker + " and " + stronger + ": " + stronger + " first in the document, " + when.name,
					[]VEXStatement{s, w}, weaker, when.weakerAt, binB},
				testCase{weaker + " and " + stronger + ": " + weaker + " first in the document, " + when.name,
					[]VEXStatement{w, s}, weaker, when.weakerAt, binB},
			)
		}
	}
	// two statements carry the weakest status: the earlier of the two counts,
	// not the stronger statement before them and not the later weakest one
	na, b, c := decidedIn("not_affected", early, binA), decidedIn("affected", mid, binB), decidedIn("affected", late, binC)
	cases = append(cases,
		testCase{"two affected and an earlier not_affected, in time order", []VEXStatement{na, b, c}, "affected", mid, binB},
		testCase{"two affected and an earlier not_affected, in reverse time order", []VEXStatement{c, b, na}, "affected", mid, binB},
	)
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"},
				Document: doc(tc.statements...),
				Reports:  []TrivyReport{present("2026-09-05T06:20:00Z", nil, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")})}}}
			f, ok := packageClock(BuildStatus(in), grafanaRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if f.Status != "decided" {
				t.Errorf("decided statements only: the finding is decided; got status %q", f.Status)
			}
			if f.Decision != tc.wantDecision {
				t.Errorf("the weakest answer is the decision: want %q, got %q", tc.wantDecision, f.Decision)
			}
			if f.Decided != tc.wantDecided {
				t.Errorf("decided at the earliest %s statement's decision time: want %s, got %s", tc.wantDecision, tc.wantDecided, f.Decided)
			}
			wantStatement := "decision for " + tc.wantBinary
			if f.Attested == nil || f.Attested.Status != tc.wantDecision || f.Attested.Statement != wantStatement {
				t.Errorf("the statement published is the %s one for %s: want status %q, statement %q; got %+v",
					tc.wantDecision, tc.wantBinary, tc.wantDecision, wantStatement, f.Attested)
			}
		})
	}
}

// The digests of one repository can each hold, under one CVE id, a decision
// that disagrees with the other's: an accepted-risk exception (affected) on
// one digest and not_affected on the other. The row is keyed by repository,
// CVE id and package, so it shows one decision for both, and that is the weakest
// answer, affected over not_affected over fixed (the order readDigest reads
// one document by), never the latest one: a shipped accepted risk on one
// digest must not disappear behind a later not_affected on another. The
// statement published is the weakest decision's own, whatever the order of
// the digests and whichever decision is the later one. The decision time
// stays the latest across the digests: the row is decided only once its last
// digest is (Req 6.46).
func TestBuildStatus_DisagreeingDecisionsAcrossDigestsReadAsTheWeakest(t *testing.T) {
	const cve = "CVE-2026-00017"
	const early, late = "2026-08-04T00:00:00Z", "2026-08-20T00:00:00Z"
	const compiled = "2026-09-03T20:37:32Z" // an affected statement's own timestamp: the compile time, never its decision time
	// decidedOn is a digest whose document holds one statement of the given
	// status, decided at the given time; its text names the digest, so the
	// published decision shows which digest's statement was read.
	decidedOn := func(idx, status, at string) SupportedDigest {
		var s VEXStatement
		if status == "affected" {
			s = affected(cve, compiled, at)
			s.ActionStatement = "decision on " + idx
		} else {
			s = stmt(cve, status, at)
			s.ImpactStatement = "decision on " + idx
		}
		return SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(s),
			Reports: []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{high(cve)})}}
	}
	type testCase struct {
		name         string
		digests      []SupportedDigest
		wantDecision string
		wantDigest   string // the digest of the statement the decision is read from
	}
	cases := []testCase{}
	// two digests that disagree, the weaker decision on the compat digest and
	// the stronger on the plain one: both digest orders, the weaker earlier
	// and later
	for _, pair := range [][2]string{{"affected", "not_affected"}, {"affected", "fixed"}, {"not_affected", "fixed"}} {
		weaker, stronger := pair[0], pair[1]
		for _, when := range []struct{ name, weakerAt, strongerAt string }{
			{weaker + " earlier", early, late},
			{weaker + " later", late, early},
		} {
			w, s := decidedOn(compatIdx, weaker, when.weakerAt), decidedOn(valkeyIdx, stronger, when.strongerAt)
			cases = append(cases,
				testCase{weaker + " and " + stronger + ": the " + stronger + " digest first, " + when.name,
					[]SupportedDigest{s, w}, weaker, compatIdx},
				testCase{weaker + " and " + stronger + ": the " + weaker + " digest first, " + when.name,
					[]SupportedDigest{w, s}, weaker, compatIdx},
			)
		}
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "decided" {
				t.Errorf("every digest is decided: the finding is decided; got status %q", f.Status)
			}
			if f.Decision != tc.wantDecision {
				t.Errorf("the weakest answer across the digests is the decision: want %q, got %q", tc.wantDecision, f.Decision)
			}
			if f.Decided != late {
				t.Errorf("decided when the last supported digest carrying it was decided: want %s, got %s", late, f.Decided)
			}
			wantStatement := "decision on " + tc.wantDigest
			if f.Attested == nil || f.Attested.Status != tc.wantDecision || f.Attested.Statement != wantStatement {
				t.Errorf("the statement published is the %s one: want status %q, statement %q; got %+v",
					tc.wantDecision, tc.wantDecision, wantStatement, f.Attested)
			}
		})
	}
}

// Where the decided digests of one repository agree on the answer, the row
// publishes one statement for all of them, and between answers of the same
// weakness the latest one is read: the statement beside the decision date is
// then the statement that date belongs to, whatever the order of the digests
// (Req 6.46, 6.47).
func TestBuildStatus_AgreeingDecisionsAcrossDigestsReadTheLatest(t *testing.T) {
	const cve = "CVE-2026-00042"
	const early, late = "2026-08-04T00:00:00Z", "2026-08-20T00:00:00Z"
	const compiled = "2026-09-03T20:37:32Z" // an affected statement's own timestamp: the compile time, never its decision time
	// decidedOn is a digest whose document holds one statement of the given
	// status, decided at the given time; its text names the digest, so the
	// published decision shows which digest's statement was read.
	decidedOn := func(idx, status, at string) SupportedDigest {
		var s VEXStatement
		if status == "affected" {
			s = affected(cve, compiled, at)
			s.ActionStatement = "decision on " + idx
		} else {
			s = stmt(cve, status, at)
			s.ImpactStatement = "decision on " + idx
		}
		return SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(s),
			Reports: []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{high(cve)})}}
	}
	for _, status := range []string{"affected", "not_affected", "fixed"} {
		earlier, later := decidedOn(valkeyIdx, status, early), decidedOn(compatIdx, status, late)
		for _, tc := range []struct {
			name    string
			digests []SupportedDigest
		}{
			{status + " on both digests: the earlier digest first", []SupportedDigest{earlier, later}},
			{status + " on both digests: the later digest first", []SupportedDigest{later, earlier}},
		} {
			t.Run(tc.name, func(t *testing.T) {
				in := policyInputs("2026-09-05")
				in.Digests = tc.digests
				f := clock(t, BuildStatus(in), valkeyRepo, cve)
				if f.Status != "decided" || f.Decision != status {
					t.Errorf("every digest is decided %s: want status %q, decision %q; got %q, %q", status, "decided", status, f.Status, f.Decision)
				}
				if f.Decided != late {
					t.Errorf("decided when the last supported digest carrying it was decided: want %s, got %s", late, f.Decided)
				}
				wantStatement := "decision on " + compatIdx
				if f.Attested == nil || f.Attested.Status != status || f.Attested.Statement != wantStatement {
					t.Errorf("the statement published is the latest of the agreeing ones: want status %q, statement %q; got %+v",
						status, wantStatement, f.Attested)
				}
			})
		}
	}
}

// Two undecided digests whose open statements carry the same timestamp: first
// seen does not move with the second digest, so the statement published
// stays the first digest's in input order. This is the behaviour as built: on
// a tie the row is not order-independent, the first digest read is the one
// published (Req 6.46, 6.47).
func TestBuildStatus_UndecidedRowKeepsTheFirstOpenStatementOnATie(t *testing.T) {
	const cve = "CVE-2026-00043"
	const openAt = "2026-08-10T00:00:00Z"
	on := func(idx string) SupportedDigest {
		s := stmt(cve, "under_investigation", openAt)
		s.StatusNotes = "open on " + idx
		return SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(s),
			Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high(cve)}, nil)}}
	}
	for _, tc := range []struct {
		name       string
		digests    []SupportedDigest
		wantDigest string
	}{
		{"the plain digest first", []SupportedDigest{on(valkeyIdx), on(compatIdx)}, valkeyIdx},
		{"the compat digest first", []SupportedDigest{on(compatIdx), on(valkeyIdx)}, compatIdx},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" || f.FirstSeen != openAt {
				t.Errorf("want undecided, first seen %s; got %q, %s", openAt, f.Status, f.FirstSeen)
			}
			wantNotes := "open on " + tc.wantDigest
			if f.Attested == nil || f.Attested.Status != "under_investigation" || f.Attested.Notes != wantNotes {
				t.Errorf("on a tie the first digest's open statement stays: want notes %q; got %+v", wantNotes, f.Attested)
			}
		})
	}
}

// An undecided digest without an open statement (no document today) never
// takes the published statement away from a digest that has one, even where
// first seen moves to that digest's report time: the row keeps the open
// statement it has, it is not published without a statement. This is the
// behaviour as built: first seen and the statement beside it then come from
// different digests (Req 6.46, 6.47).
func TestBuildStatus_UndecidedDigestWithoutAStatementKeepsTheOpenStatementPublished(t *testing.T) {
	const cve = "CVE-2026-00044"
	const openAt = "2026-08-20T00:00:00Z"
	const reportEarlier = "2026-08-10T06:00:00Z" // the documentless digest's report: its first seen, earlier than the open statement
	open := stmt(cve, "under_investigation", openAt)
	open.StatusNotes = "open on " + valkeyIdx
	withStatement := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(open),
		Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high(cve)}, nil)}}
	withoutDocument := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx,
		Reports: []TrivyReport{present(reportEarlier, []TrivyVuln{high(cve)}, nil)}}

	for _, tc := range []struct {
		name    string
		digests []SupportedDigest
	}{
		{"the digest with the open statement first", []SupportedDigest{withStatement, withoutDocument}},
		{"the digest without a document first", []SupportedDigest{withoutDocument, withStatement}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" || f.FirstSeen != reportEarlier {
				t.Errorf("want undecided, first seen %s; got %q, %s", reportEarlier, f.Status, f.FirstSeen)
			}
			wantNotes := "open on " + valkeyIdx
			if f.Attested == nil || f.Attested.Status != "under_investigation" || f.Attested.Notes != wantNotes {
				t.Errorf("the open statement stays published: want notes %q; got %+v", wantNotes, f.Attested)
			}
		})
	}
}

// A decision left in the document of a digest whose reports no longer list
// the package says nothing about today's finding: a fixed statement stays in
// such a document after the package was upgraded, a not_affected one after
// the package left the image. The package's row is built from the digests
// carrying it today only: open on the one digest that still has it, the row
// is undecided, lists that digest alone, and keeps the published first seen
// of the package, the earlier of the two (Req 6.46).
func TestBuildStatus_DecisionOnADigestNotCarryingThePackageTodayStaysOutOfTheRow(t *testing.T) {
	const cve = "CVE-2026-00045"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z"
	const openLater = "2026-08-20T00:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	scoped := func(status, ts string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		return s
	}
	// the decision is still in the plain digest's document, its report lists
	// the finding neither as reported nor as suppressed
	left := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(scoped("not_affected", publishedDecided)),
		Reports: []TrivyReport{present(reportStamp, nil, nil)}}
	// the package is open on the compat digest, which carries it today
	open := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx, Document: doc(scoped("under_investigation", openLater)),
		Reports: []TrivyReport{present(reportStamp, []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)}}

	in := policyInputs("2026-08-22")
	in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Package: pkg, Severity: "HIGH",
		Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
	in.Digests = []SupportedDigest{left, open}
	f, ok := packageClock(BuildStatus(in), valkeyRepo, cve, pkg)
	if !ok {
		t.Fatalf("want a row for package %q", pkg)
	}
	if f.Status != "undecided" {
		t.Errorf("status: want %q, got %q", "undecided", f.Status)
	}
	if want := []string{compatIdx}; !reflect.DeepEqual(f.Digests, want) {
		t.Errorf("the digests carrying the package today: want %v, got %v", want, f.Digests)
	}
	if f.FirstSeen != publishedFirstSeen {
		t.Errorf("first seen: want the published %s, got %s", publishedFirstSeen, f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 174 {
		t.Errorf("age: want 174, got %s", intOrNA(f.AgeDays))
	}
}

// A status row is one package of one CVE id in one repository (the owner's
// decision of 2026-11-29; Req 6.46): the package is the finding's purl
// without version, qualifiers and subpath, the rule of packageIdentity, and
// each package has its own clock. One id present on two packages of one
// digest, one decided and one under investigation, is therefore two rows,
// each read from the statement that answers for its package: the decided
// package keeps its decision and its published first seen, the open package
// is aged from its own statement's day and never from the other package's.
// A finding whose report gives no purl has the empty package.
func TestBuildStatus_OneRowPerPackage(t *testing.T) {
	const cve, cveNoPurl = "CVE-2026-00040", "CVE-2026-00041"
	const dayA, dayB = "2026-03-01T00:00:00Z", "2026-08-20T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	const impactA, notesB = "package a is not reachable", "package b is under review"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	decidedA := scoped("not_affected", dayA, pkgA)
	decidedA.ImpactStatement = impactA
	openB := scoped("under_investigation", dayB, pkgB+"@v1.0.0")
	openB.StatusNotes = notesB

	in := policyInputs("2026-08-22")
	// published before: one row for the id, carrying package a's identity
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Package: pkgA, Severity: "HIGH",
		Status: "decided", Decision: "not_affected", FirstSeen: dayA, Decided: dayA})
	// package a's decision has the finding suppressed, package b and the
	// finding without a purl are reported: present today either way
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
		Document: doc(decidedA, openB),
		Reports: []TrivyReport{present("2026-08-22T06:00:00Z",
			[]TrivyVuln{highOn(cve, pkgB+"@v1.0.0"), high(cveNoPurl)},
			[]TrivyVuln{highOn(cve, pkgA+"@v1.2.3?type=module")})}}}
	s := BuildStatus(in)

	if len(s.Findings) != 3 {
		t.Errorf("rows: want 3 (package a, package b, the finding without a purl), got %d: %+v", len(s.Findings), s.Findings)
	}

	if a, ok := packageClock(s, grafanaRepo, cve, pkgA); !ok {
		t.Errorf("package a: want a row with package %q, got none in %+v", pkgA, s.Findings)
	} else {
		if a.Status != "decided" || a.Decision != "not_affected" || a.Decided != dayA {
			t.Errorf("package a: want decided not_affected at %s, got %q %q at %q", dayA, a.Status, a.Decision, a.Decided)
		}
		if a.FirstSeen != dayA {
			t.Errorf("package a first seen: want %s, got %s", dayA, a.FirstSeen)
		}
		if a.AgeDays != nil {
			t.Errorf("package a: a decided row has no age; got %d", *a.AgeDays)
		}
		if a.Attested == nil || a.Attested.Status != "not_affected" || a.Attested.Statement != impactA {
			t.Errorf("package a attested: want its own not_affected statement (%q), got %+v", impactA, a.Attested)
		}
	}

	if b, ok := packageClock(s, grafanaRepo, cve, pkgB); !ok {
		t.Errorf("package b: want a row with package %q, got none in %+v", pkgB, s.Findings)
	} else {
		if b.Status != "undecided" || b.Decision != "" || b.Decided != "" {
			t.Errorf("package b: want undecided without a decision, got %q %q at %q", b.Status, b.Decision, b.Decided)
		}
		if b.FirstSeen != dayB {
			t.Errorf("package b first seen: want its own statement's %s, got %s", dayB, b.FirstSeen)
		}
		if b.AgeDays == nil || *b.AgeDays != 2 {
			t.Errorf("package b age: want 2, got %s", intOrNA(b.AgeDays))
		}
		if b.Attested == nil || b.Attested.Status != "under_investigation" || b.Attested.Notes != notesB {
			t.Errorf("package b attested: want its own under_investigation statement (%q), got %+v", notesB, b.Attested)
		}
	}

	// no purl in the report: the empty package
	if n, ok := packageClock(s, grafanaRepo, cveNoPurl, ""); !ok {
		t.Errorf("the finding without a purl: want a row with the empty package, got none in %+v", s.Findings)
	} else if n.Status != "undecided" {
		t.Errorf("the finding without a purl: want undecided, got %q", n.Status)
	}
	// and the id on two packages has no row without a package
	if f, ok := packageClock(s, grafanaRepo, cve, ""); ok {
		t.Errorf("%s is present on two packages: want no row with the empty package, got %+v", cve, f)
	}
}

// One package of an id leaves while its neighbour stays (Req 6.46, per
// package since the owner's decision of 2026-11-29): the id was published
// on packages a and b, today the fully scanned repository reports it on b
// only. Package a reads fixed today with its first seen kept; package b
// keeps its row and its clock. The id being present on another package
// holds no package's row open.
func TestBuildStatus_OnePackageLeavingReadsFixedWhileItsNeighbourStays(t *testing.T) {
	const cve = "CVE-2026-00060"
	const seenA, seenB = "2026-03-01T00:00:00Z", "2026-04-01T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	openB := stmt(cve, "under_investigation", seenB)
	openB.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkgB + "@v1.0.0"}}

	in := policyInputs("2026-08-22")
	in.Previous = previousWith(
		FindingClock{Repository: grafanaRepo, ID: cve, Package: pkgA, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "undecided", FirstSeen: seenA},
		FindingClock{Repository: grafanaRepo, ID: cve, Package: pkgB, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "undecided", FirstSeen: seenB})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(openB),
		Reports: []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkgB+"@v1.0.0")}, nil)}}}
	s := BuildStatus(in)

	if len(s.Findings) != 2 {
		t.Errorf("rows: want 2 (package a fixed, package b open), got %d: %+v", len(s.Findings), s.Findings)
	}
	if a, ok := packageClock(s, grafanaRepo, cve, pkgA); !ok {
		t.Errorf("package a: want its row kept, got none in %+v", s.Findings)
	} else {
		if a.Status != "fixed" || a.Fixed != "2026-08-22" {
			t.Errorf("package a: want fixed on 2026-08-22, got %q on %q", a.Status, a.Fixed)
		}
		if a.FirstSeen != seenA {
			t.Errorf("package a first seen: want the published %s, got %s", seenA, a.FirstSeen)
		}
		if a.DaysToFix == nil || *a.DaysToFix != 174 {
			t.Errorf("package a days to fix: want 174, got %s", intOrNA(a.DaysToFix))
		}
		if len(a.Digests) != 0 {
			t.Errorf("package a: no digest carries it today, got %v", a.Digests)
		}
	}
	if b, ok := packageClock(s, grafanaRepo, cve, pkgB); !ok {
		t.Errorf("package b: want its row kept, got none in %+v", s.Findings)
	} else {
		if b.Status != "undecided" || b.Fixed != "" {
			t.Errorf("package b: want undecided and not fixed, got %q fixed %q", b.Status, b.Fixed)
		}
		if b.FirstSeen != seenB {
			t.Errorf("package b first seen: want its own %s, got %s", seenB, b.FirstSeen)
		}
		if b.AgeDays == nil || *b.AgeDays != 143 {
			t.Errorf("package b age: want 143, got %s", intOrNA(b.AgeDays))
		}
		if want := []string{grafanaIdx}; !reflect.DeepEqual(b.Digests, want) {
			t.Errorf("package b digests: want %v, got %v", want, b.Digests)
		}
	}
	if s.Aggregates.Fixed != 1 || s.Aggregates.Undecided != 1 {
		t.Errorf("aggregates count rows: want 1 fixed and 1 undecided, got %d and %d", s.Aggregates.Fixed, s.Aggregates.Undecided)
	}
}

// The package's clock survives a version move and a new digest (the owner's
// decision of 2026-11-29): the row's key is the package without version,
// qualifiers and subpath, and the digests are a list on the row, not part
// of the key. Published is package a, undecided, first seen 2026-03-01, on
// the digest the tag referenced then. Today the tag references another
// digest, which reports a at another version and with other qualifiers.
// That is the same row: first seen stays 2026-03-01 and nothing reads as
// fixed, whether the open statement carries the old stamp (carried forward
// by the compiler) or today's.
func TestBuildStatus_VersionMoveAndNewDigestKeepThePackagesClock(t *testing.T) {
	const cve = "CVE-2026-00061"
	const published = "2026-03-01T00:00:00Z"
	for _, tc := range []struct{ name, pkg, stamp string }{
		{"the statement stamped by carry-forward", "pkg:golang/example.com/a", published},
		{"the statement stamped today", "pkg:golang/example.com/a", "2026-08-22T05:00:00Z"},
		// the "@" of a scope belongs to the name, the rule of packageIdentity
		{"a scoped name, the statement stamped by carry-forward", "pkg:npm/@scope/name", published},
		{"a scoped name, the statement stamped today", "pkg:npm/@scope/name", "2026-08-22T05:00:00Z"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			pkg := tc.pkg
			open := stmt(cve, "under_investigation", tc.stamp)
			open.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v2.0.0"}}

			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Package: pkg, Severity: "HIGH",
				Digests: []string{valkeyIdx}, Status: "undecided", FirstSeen: published})
			in.Digests = []SupportedDigest{{Repository: valkeyRepo, Digest: compatIdx, Document: doc(open),
				Reports: []TrivyReport{present("2026-08-22T06:00:00Z",
					[]TrivyVuln{highOn(cve, pkg+"@v2.0.0?type=module&goos=linux#cmd/a")}, nil)}}}
			s := BuildStatus(in)

			if len(s.Findings) != 1 {
				t.Fatalf("rows: want 1 (the package's own row, continued), got %d: %+v", len(s.Findings), s.Findings)
			}
			f, ok := packageClock(s, valkeyRepo, cve, pkg)
			if !ok {
				t.Fatalf("want the row of package %q, got %+v", pkg, s.Findings)
			}
			if f.Status != "undecided" || f.Fixed != "" {
				t.Errorf("want undecided and not fixed, got %q fixed %q", f.Status, f.Fixed)
			}
			if f.FirstSeen != published {
				t.Errorf("first seen: want the published %s, got %s", published, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 174 {
				t.Errorf("age: want 174, got %s", intOrNA(f.AgeDays))
			}
			if want := []string{compatIdx}; !reflect.DeepEqual(f.Digests, want) {
				t.Errorf("digests: want today's %v, got %v", want, f.Digests)
			}
			if s.Aggregates.Fixed != 0 || s.Aggregates.Findings != 1 {
				t.Errorf("aggregates: want 1 finding and none fixed, got %d and %d", s.Aggregates.Findings, s.Aggregates.Fixed)
			}
		})
	}
}

// A statement with a product that names no subcomponent answers every
// package of its CVE id (the owner's decision of 2026-11-29), the finding
// whose report gives no purl included: all three rows are decided, each
// with that statement. The same holds when another product of the
// statement names a subcomponent that is none of the packages found.
func TestBuildStatus_StatementNamingNoSubcomponentAnswersEveryPackageOfItsID(t *testing.T) {
	const cve = "CVE-2026-00062"
	const decidedAt = "2026-07-26T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	const impact = "the vulnerable code is not in the image"
	whole := stmt(cve, "not_affected", decidedAt)
	whole.ImpactStatement = impact
	beside := whole
	beside.Products = []VEXProduct{
		{ID: "pkg:oci/x@" + grafanaIdx, Subcomponents: []VEXSubcomponent{{ID: "pkg:golang/example.com/other@v1.0.0"}}},
		{ID: "pkg:oci/y@" + grafanaIdx}}

	for _, tc := range []struct {
		name string
		st   VEXStatement
	}{
		{"its only product names no subcomponent", whole},
		{"a product naming none beside one naming another package", beside},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(tc.st),
				Reports: []TrivyReport{present("2026-08-22T06:00:00Z", nil,
					[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0"), highOn(cve, pkgB+"@v2.1.0"), high(cve)})}}}
			s := BuildStatus(in)

			if len(s.Findings) != 3 {
				t.Errorf("rows: want 3 (package a, package b, the finding without a purl), got %d: %+v", len(s.Findings), s.Findings)
			}
			for _, pkg := range []string{pkgA, pkgB, ""} {
				f, ok := packageClock(s, grafanaRepo, cve, pkg)
				if !ok {
					t.Errorf("package %q: want a row, got none in %+v", pkg, s.Findings)
					continue
				}
				if f.Status != "decided" || f.Decision != "not_affected" || f.Decided != decidedAt {
					t.Errorf("package %q: want decided not_affected at %s, got %q %q at %q", pkg, decidedAt, f.Status, f.Decision, f.Decided)
				}
				if f.FirstSeen != decidedAt {
					t.Errorf("package %q first seen: want the statement's %s, got %s", pkg, decidedAt, f.FirstSeen)
				}
				if f.Attested == nil || f.Attested.Status != "not_affected" || f.Attested.Statement != impact {
					t.Errorf("package %q attested: want the statement (%q), got %+v", pkg, impact, f.Attested)
				}
			}
			if s.Aggregates.Decided != 3 || s.Aggregates.Undecided != 0 {
				t.Errorf("aggregates: want 3 decided and none undecided, got %d and %d", s.Aggregates.Decided, s.Aggregates.Undecided)
			}
		})
	}
}

// Severity is the package's, KEV the id's (the owner's decision of
// 2026-11-29): one id HIGH on package a and CRITICAL on package b gives
// each row its own severity and, with that, its own ceiling, so the same
// age is under the one and over the other. Once the id is KEV-listed both
// rows are KEV and both are measured against the KEV ceiling, each still
// with its own severity.
func TestBuildStatus_SeverityIsPerPackageAndKEVPerID(t *testing.T) {
	const cve = "CVE-2026-00063"
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	const seen = "2026-07-13T00:00:00Z" // 40 days before today
	on := func(pkg string) VEXStatement {
		s := stmt(cve, "under_investigation", seen)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
		return s
	}
	criticalOn := critical(cve)
	criticalOn.PkgIdentifier = TrivyPkgIdentifier{PURL: pkgB + "@v1.0.0"}
	build := func(kev bool) StatusData {
		in := policyInputs("2026-08-22")
		in.KEV[cve] = kev
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(on(pkgA), on(pkgB)),
			Reports: []TrivyReport{present("2026-08-22T06:00:00Z",
				[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0"), criticalOn}, nil)}}}
		return BuildStatus(in)
	}
	check := func(t *testing.T, s StatusData, pkg, severity string, kev bool, ceiling int, over bool) {
		t.Helper()
		f, ok := packageClock(s, grafanaRepo, cve, pkg)
		if !ok {
			t.Errorf("package %q: want a row, got none in %+v", pkg, s.Findings)
			return
		}
		if f.Severity != severity {
			t.Errorf("package %q severity: want its own %s, got %s", pkg, severity, f.Severity)
		}
		if f.KEV != kev {
			t.Errorf("package %q KEV: want %v, got %v", pkg, kev, f.KEV)
		}
		if f.AgeDays == nil || *f.AgeDays != 40 {
			t.Errorf("package %q age: want 40, got %s", pkg, intOrNA(f.AgeDays))
		}
		if f.CeilingDays == nil || *f.CeilingDays != ceiling {
			t.Errorf("package %q ceiling: want %d, got %s", pkg, ceiling, intOrNA(f.CeilingDays))
		}
		if f.OverCeiling != over {
			t.Errorf("package %q over its ceiling: want %v, got %v", pkg, over, f.OverCeiling)
		}
	}

	t.Run("not KEV-listed: each row against its own severity's ceiling", func(t *testing.T) {
		s := build(false)
		check(t, s, pkgA, "HIGH", false, 90, false)
		check(t, s, pkgB, "CRITICAL", false, 30, true)
		if s.Aggregates.OverCeiling != 1 {
			t.Errorf("over ceiling: want 1 row (package b), got %d", s.Aggregates.OverCeiling)
		}
	})
	t.Run("KEV-listed: both rows KEV, each its own severity", func(t *testing.T) {
		s := build(true)
		check(t, s, pkgA, "HIGH", true, 14, true)
		check(t, s, pkgB, "CRITICAL", true, 14, true)
		if s.Aggregates.OverCeiling != 2 {
			t.Errorf("over ceiling: want 2 rows, got %d", s.Aggregates.OverCeiling)
		}
	})
	// Two reports of one digest (its platforms) that grade one package
	// differently: the row carries the higher severity, whichever report
	// comes first.
	criticalOnA := critical(cve)
	criticalOnA.PkgIdentifier = TrivyPkgIdentifier{PURL: pkgA + "@v1.0.0"}
	for _, tc := range []struct {
		name          string
		first, second TrivyVuln
	}{
		{"one package graded twice on one digest, the higher first", criticalOnA, highOn(cve, pkgA+"@v1.0.0")},
		{"one package graded twice on one digest, the higher last", highOn(cve, pkgA+"@v1.0.0"), criticalOnA},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(on(pkgA)),
				Reports: []TrivyReport{
					present("2026-08-22T06:00:00Z", []TrivyVuln{tc.first}, nil),
					present("2026-08-22T06:00:00Z", []TrivyVuln{tc.second}, nil)}}}
			s := BuildStatus(in)
			if len(s.Findings) != 1 {
				t.Errorf("rows: want 1, got %d: %+v", len(s.Findings), s.Findings)
			}
			check(t, s, pkgA, "CRITICAL", false, 30, true)
		})
	}
}

// KEV belongs to the CVE id, so it also reaches the row of a package that
// is not reported today: listed today, the row carried forward is KEV; and
// a row published as KEV stays KEV when it is carried forward.
func TestBuildStatus_PackageThatLeftCarriesTheKEVOfItsID(t *testing.T) {
	const cve = "CVE-2026-00064"
	const pkgA, pkgB = "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	for _, tc := range []struct {
		name                 string
		publishedKEV, listed bool
	}{
		{"listed today, published without", false, true},
		{"published as KEV, not in today's list", true, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.KEV[cve] = tc.listed
			in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Package: pkgA, Severity: "HIGH",
				KEV: tc.publishedKEV, Status: "undecided", FirstSeen: "2026-03-01T00:00:00Z"})
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
				Reports: []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkgB+"@v1.0.0")}, nil)}}}
			a, ok := packageClock(BuildStatus(in), grafanaRepo, cve, pkgA)
			if !ok {
				t.Fatalf("package a: want its row carried forward")
			}
			if a.Status != "fixed" {
				t.Errorf("package a: want fixed, got %q", a.Status)
			}
			if !a.KEV {
				t.Errorf("package a: want KEV (published %v, listed today %v), got not KEV", tc.publishedKEV, tc.listed)
			}
		})
	}
}

// The rows of one CVE id in one repository are ordered by package, whatever
// the order the digests and the published data name them in: the row
// without a package first, then the packages in byte order, rows carried
// forward among them.
func TestBuildStatus_RowsOfOneIDAreOrderedByPackage(t *testing.T) {
	const cve = "CVE-2026-00065"
	const pkg0, pkgA, pkgB = "pkg:golang/example.com/0", "pkg:golang/example.com/a", "pkg:golang/example.com/b"
	in := policyInputs("2026-08-22")
	in.Previous = previousWith(
		FindingClock{Repository: valkeyRepo, ID: cve, Package: pkgB, Severity: "HIGH", Status: "undecided", FirstSeen: "2026-03-01T00:00:00Z"},
		FindingClock{Repository: valkeyRepo, ID: cve, Package: pkg0, Severity: "HIGH", Status: "undecided", FirstSeen: "2026-03-01T00:00:00Z"})
	in.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx,
			Reports: []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkgB+"@v1.0.0")}, nil)}},
		{Repository: valkeyRepo, Digest: compatIdx,
			Reports: []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkgA+"@v1.0.0"), high(cve)}, nil)}},
	}
	got := []string{}
	for _, f := range BuildStatus(in).Findings {
		got = append(got, f.Package)
	}
	if want := []string{"", pkg0, pkgA, pkgB}; !reflect.DeepEqual(got, want) {
		t.Errorf("row order by package:\n got %q\nwant %q", got, want)
	}
}

// A statement answers for the packages its subcomponents name and for no
// other (the owner's decision of 2026-11-29): the package is compared
// whole, so a statement for example.com/a is none for example.com/a/v2 nor
// the other way round, and none for a name that differs in case. Every
// subcomponent of a statement counts, not only the first. A statement
// without any product names nothing and answers no package.
func TestBuildStatus_StatementAnswersOnlyThePackagesItNames(t *testing.T) {
	const cve = "CVE-2026-00066"
	const decidedAt = "2026-07-26T00:00:00Z"
	const pkgA, pkgV2, pkgUpper = "pkg:golang/example.com/a", "pkg:golang/example.com/a/v2", "pkg:golang/example.com/A"
	naming := func(pkgs ...string) VEXStatement {
		s := stmt(cve, "not_affected", decidedAt)
		for _, p := range pkgs {
			s.Products[0].Subcomponents = append(s.Products[0].Subcomponents, VEXSubcomponent{ID: p + "@v1.0.0"})
		}
		return s
	}
	noProduct := stmt(cve, "not_affected", decidedAt)
	noProduct.Products = nil

	for _, tc := range []struct {
		name    string
		st      VEXStatement
		decided []string
	}{
		{"the shorter name", naming(pkgA), []string{pkgA}},
		{"the longer name", naming(pkgV2), []string{pkgV2}},
		{"two subcomponents", naming(pkgUpper, pkgV2), []string{pkgUpper, pkgV2}},
		{"no product at all", noProduct, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(tc.st),
				Reports: []TrivyReport{present("2026-08-22T06:00:00Z",
					[]TrivyVuln{highOn(cve, pkgA+"@v1.0.0"), highOn(cve, pkgV2+"@v2.0.0"), highOn(cve, pkgUpper+"@v1.0.0")}, nil)}}}
			s := BuildStatus(in)
			for _, pkg := range []string{pkgA, pkgV2, pkgUpper} {
				want := "undecided"
				for _, d := range tc.decided {
					if d == pkg {
						want = "decided"
					}
				}
				f, ok := packageClock(s, grafanaRepo, cve, pkg)
				if !ok {
					t.Errorf("package %q: want a row, got none in %+v", pkg, s.Findings)
					continue
				}
				if f.Status != want {
					t.Errorf("package %q: want %s, got %s", pkg, want, f.Status)
				}
				if (f.Attested != nil) != (want == "decided") {
					t.Errorf("package %q: a statement is published only for a package it names, got %+v", pkg, f.Attested)
				}
			}
		})
	}
}

// Two statements of one document that answer for one package alike, with
// the same timestamp: the first in document order is the one read, for two
// open statements and for two decisions of the same status.
func TestBuildStatus_OnATieWithinOneDocumentTheFirstStatementStays(t *testing.T) {
	const cve = "CVE-2026-00067"
	const stamp = "2026-07-26T00:00:00Z"
	const pkg = "pkg:golang/example.com/a"
	for _, status := range []string{"under_investigation", "not_affected"} {
		t.Run(status, func(t *testing.T) {
			first, second := stmt(cve, status, stamp), stmt(cve, status, stamp)
			first.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg + "@v1.0.0"}}
			first.StatusNotes, second.StatusNotes = "the first statement", "the second statement"
			in := policyInputs("2026-08-22")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(first, second),
				Reports: []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{highOn(cve, pkg+"@v1.0.0")}, nil)}}}
			f, ok := packageClock(BuildStatus(in), grafanaRepo, cve, pkg)
			if !ok {
				t.Fatalf("want a row for package %q", pkg)
			}
			if f.Attested == nil || f.Attested.Status != status || f.Attested.Notes != "the first statement" {
				t.Errorf("attested: want the first %s statement, got %+v", status, f.Attested)
			}
		})
	}
}

// An affected statement without an action_statement_timestamp is decided at
// the statement's own timestamp.
func TestBuildStatus_AffectedWithoutAnActionTimestampIsDecidedAtTheStatements(t *testing.T) {
	const cve = "CVE-2026-00068"
	const stamp = "2026-07-26T00:00:00Z"
	in := policyInputs("2026-08-22")
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(stmt(cve, "affected", stamp)),
		Reports: []TrivyReport{present("2026-08-22T06:00:00Z", nil, []TrivyVuln{high(cve)})}}}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "decided" || f.Decision != "affected" || f.Decided != stamp {
		t.Errorf("want decided affected at the statement's %s, got %q %q at %q", stamp, f.Status, f.Decision, f.Decided)
	}
	if f.DaysToDecision == nil || *f.DaysToDecision != 0 {
		t.Errorf("days to decision: want 0, got %s", intOrNA(f.DaysToDecision))
	}
}

// -----------------------------------------------------------------------------
// Aggregates and the published forms (Req 6.47)
// -----------------------------------------------------------------------------

func TestBuildStatus_Aggregates(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.Previous = previousWith(
		FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00020", Severity: "HIGH", Status: "fixed",
			FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)},
		FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00021", Severity: "HIGH", Status: "undecided",
			FirstSeen: "2026-08-15T00:00:00Z"})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
		Document: doc(
			affected("CVE-2026-00022", "2026-08-01T00:00:00Z", "2026-08-05T00:00:00Z"),
			affected("CVE-2026-00023", "2026-08-01T00:00:00Z", "2026-08-21T00:00:00Z"),
			stmt("CVE-2026-00024", "under_investigation", "2026-05-01T00:00:00Z"),
		),
		Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{critical("CVE-2026-00024")},
			[]TrivyVuln{high("CVE-2026-00022"), high("CVE-2026-00023")})}}}
	s := BuildStatus(in)
	ag := s.Aggregates
	if ag.Findings != 5 || ag.Undecided != 1 || ag.OverCeiling != 1 || ag.Decided != 2 || ag.Fixed != 2 {
		t.Errorf("counts: 5 findings, 1 undecided (over its 30-day ceiling), 2 decided, 2 fixed (one today); got %+v", ag)
	}
	if ag.OldestUndecidedDays == nil || *ag.OldestUndecidedDays != 127 {
		t.Errorf("oldest undecided: 127 days; got %+v", ag.OldestUndecidedDays)
	}
	if ag.MedianDaysToDecision == nil || *ag.MedianDaysToDecision != 12 {
		t.Errorf("median days to decision of 4 and 20 is 12; got %v", ag.MedianDaysToDecision)
	}
	if ag.MedianDaysToFix == nil || *ag.MedianDaysToFix != 15.5 {
		t.Errorf("median days to fix of 10 and 21 is 15.5; got %v", ag.MedianDaysToFix)
	}
	if s.Policy.KEVCeiling != 14 || s.Policy.Ceilings["HIGH"] != 90 || !reflect.DeepEqual(s.Policy.Aperture, []string{"CRITICAL", "HIGH"}) {
		t.Errorf("the policy numbers travel with the data; got %+v", s.Policy)
	}
	if len(s.Repositories) != 1 || s.Repositories[0].Repository != grafanaRepo || len(s.Repositories[0].Digests) != 1 || !s.Repositories[0].Digests[0].Scanned {
		t.Errorf("the supported set is listed per repository; got %+v", s.Repositories)
	}
}

func TestBuildStatus_DeterministicOrder(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(stmt("CVE-2026-00002", "under_investigation", "2026-09-01T00:00:00Z")),
			Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00002")}, nil)}},
		{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(
			stmt("CVE-2026-00003", "under_investigation", "2026-09-01T00:00:00Z"),
			stmt("CVE-2026-00001", "under_investigation", "2026-09-01T00:00:00Z")),
			Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00003"), high("CVE-2026-00001")}, nil)}},
	}
	s := BuildStatus(in)
	got := []string{}
	for _, f := range s.Findings {
		got = append(got, shortName(f.Repository)+" "+f.ID)
	}
	want := []string{"grafana CVE-2026-00001", "grafana CVE-2026-00003", "valkey CVE-2026-00002"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("findings sorted by repository then id: got %v want %v", got, want)
	}
}

func TestRenderStatusIssue_RoundTrip(t *testing.T) {
	in := policyInputs("2026-09-05")
	in.KEV["CVE-2026-00031"] = true
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00033", Severity: "HIGH",
		Status: "fixed", FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"},
		Document: doc(
			affected("CVE-2026-00030", "2026-09-03T20:37:32Z", "2026-09-03T00:00:00Z"),
			stmt("CVE-2026-00031", "under_investigation", "2026-08-01T00:00:00Z")),
		Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00031")}, []TrivyVuln{high("CVE-2026-00030")})}}}
	s := BuildStatus(in)
	body := RenderStatusIssue(s)

	if !strings.Contains(body, StatusMarker) {
		t.Errorf("the body carries the hidden marker the workflow finds the issue by")
	}
	for _, want := range []string{"| grafana | CVE-2026-00031 | n/a | HIGH | yes | undecided |", "35 / 14", "| grafana | CVE-2026-00030 | n/a | HIGH | no | decided (affected) |", "2026-09-03", "fixed (1)"} {
		if !strings.Contains(body, want) {
			t.Errorf("table row missing %q in:\n%s", want, body)
		}
	}
	raw, ok := ExtractFencedJSON(body)
	if !ok {
		t.Fatalf("no fenced json block in:\n%s", body)
	}
	back, err := ParseStatus(raw)
	if err != nil {
		t.Fatalf("fenced block does not parse: %v", err)
	}
	want, _ := json.Marshal(s)
	got, _ := json.Marshal(back)
	if string(want) != string(got) {
		t.Errorf("the fenced block is the metrics JSON verbatim:\n%s\n!=\n%s", got, want)
	}
	if !strings.Contains(body, "over ceiling: 1") {
		t.Errorf("aggregates are in the prose: %s", body)
	}
}

// The status issue names the package of each row (the owner's decision of
// 2026-11-29: one row per repository, CVE id and package). Both tables carry
// a "Package" column directly after "Finding": the package identity without
// the leading "pkg:", and "n/a" for a row whose report named no purl. Two
// packages of one CVE id are two table lines. A pipe in a package is escaped
// as in the Decision cell, so it cannot break the table. The fenced JSON
// keeps the package of every row through render, extract and parse.
func TestRenderStatusIssue_ShowsThePackageOfEachRow(t *testing.T) {
	const (
		cve      = "CVE-2026-00040"
		pkgA     = "pkg:golang/example.com/a"
		pkgB     = "pkg:golang/example.com/b"
		pkgPipe  = "pkg:generic/odd|name"
		fixedCVE = "CVE-2026-00041"
	)
	open := func(id, pkg string) FindingClock {
		return FindingClock{Repository: grafanaRepo, ID: id, Package: pkg, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(4), CeilingDays: days(90)}
	}
	gone := func(id, pkg string) FindingClock {
		return FindingClock{Repository: grafanaRepo, ID: id, Package: pkg, Severity: "HIGH",
			Status: "fixed", FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)}
	}
	s := StatusData{SchemaVersion: 1, GeneratedAt: "2026-09-05T06:17:00Z", Findings: []FindingClock{
		open(cve, pkgA), open(cve, pkgB), open("CVE-2026-00042", pkgPipe), open("CVE-2026-00043", ""),
		gone(fixedCVE, pkgA), gone(fixedCVE, ""),
	}}
	body := RenderStatusIssue(s)

	for _, want := range []string{
		// the table of the undecided and the decided: header, its rule, one line per package
		"| Repository | Finding | Package | Severity | KEV | Status | First seen | Decided | Age / ceiling | Decision |\n|---|---|---|---|---|---|---|---|---|---|\n",
		"| grafana | " + cve + " | golang/example.com/a | HIGH | no | undecided |",
		"| grafana | " + cve + " | golang/example.com/b | HIGH | no | undecided |",
		"| grafana | CVE-2026-00042 | generic/odd\\|name | HIGH | no | undecided |",
		"| grafana | CVE-2026-00043 | n/a | HIGH | no | undecided |",
		// the table of the fixed
		"| Repository | Finding | Package | Severity | First seen | Decided | Fixed | Days to fix | Last decision |\n|---|---|---|---|---|---|---|---|---|\n",
		"| grafana | " + fixedCVE + " | golang/example.com/a | HIGH | 2026-08-01 | n/a | 2026-08-11 | 10 | n/a |",
		"| grafana | " + fixedCVE + " | n/a | HIGH | 2026-08-01 | n/a | 2026-08-11 | 10 | n/a |",
	} {
		if !strings.Contains(body, want) {
			t.Errorf("missing %q in:\n%s", want, body)
		}
	}

	raw, ok := ExtractFencedJSON(body)
	if !ok {
		t.Fatalf("no fenced json block in:\n%s", body)
	}
	back, err := ParseStatus(raw)
	if err != nil {
		t.Fatalf("fenced block does not parse: %v", err)
	}
	for _, f := range s.Findings {
		if _, ok := packageClock(back, f.Repository, f.ID, f.Package); !ok {
			t.Errorf("the row of %s on package %q did not survive the round trip: %+v", f.ID, f.Package, back.Findings)
		}
	}
	if len(back.Findings) != len(s.Findings) {
		t.Errorf("rows after the round trip: got %d want %d", len(back.Findings), len(s.Findings))
	}
}

func TestExtractFencedJSON_TakesTheBlockAfterTheMarker(t *testing.T) {
	body := "intro\n```json\n{\"decoy\": true}\n```\n" + StatusMarker + "\ntext\n```json\n{\"schema_version\": 1}\n```\n"
	raw, ok := ExtractFencedJSON(body)
	if !ok || strings.TrimSpace(string(raw)) != `{"schema_version": 1}` {
		t.Errorf("got %q ok=%v", raw, ok)
	}
	if _, ok := ExtractFencedJSON("no block here"); ok {
		t.Errorf("no block, no data")
	}
}

func TestParseVEX_VulnerabilityAsObjectOrString(t *testing.T) {
	obj := `{"@id":"x","statements":[{"vulnerability":{"name":"CVE-1"},"status":"affected","timestamp":"2026-01-01T00:00:00Z","action_statement_timestamp":"2026-01-02T00:00:00Z","products":[{"@id":"pkg:oci/x@sha256:1","subcomponents":[{"@id":"pkg:golang/stdlib@v1"}]}]}]}`
	d, err := ParseVEX([]byte(obj))
	if err != nil || d.Statements[0].Vulnerability.Name != "CVE-1" || d.Statements[0].ActionStatementTimestamp != "2026-01-02T00:00:00Z" {
		t.Errorf("object form: %v %+v", err, d)
	}
	str := `{"@id":"x","statements":[{"vulnerability":"CVE-2","status":"not_affected","timestamp":"2026-01-01T00:00:00Z"}]}`
	d, err = ParseVEX([]byte(str))
	if err != nil || d.Statements[0].Vulnerability.Name != "CVE-2" {
		t.Errorf("string form: %v %+v", err, d)
	}
}

func TestParseTrivy_ReadsSuppressedFindings(t *testing.T) {
	data := `{"CreatedAt":"2026-09-05T06:00:00Z","ArtifactName":"a","Results":[{"Target":"t","Vulnerabilities":[{"VulnerabilityID":"CVE-1","Severity":"HIGH"}],"ExperimentalModifiedFindings":[{"Type":"vulnerability","Status":"ignored","Source":"triage/accepted-risk/grafana.yaml","Finding":{"VulnerabilityID":"CVE-2","Severity":"HIGH"}}]}]}`
	r, err := ParseTrivy([]byte(data))
	if err != nil || r.CreatedAt != "2026-09-05T06:00:00Z" || len(r.Results[0].ExperimentalModifiedFindings) != 1 || r.Results[0].ExperimentalModifiedFindings[0].Finding.VulnerabilityID != "CVE-2" {
		t.Errorf("suppressed findings travel with the report (Req 6.55): %v %+v", err, r)
	}
}

// A finding carries the purl its report gives it, reported and suppressed
// alike, and the empty string where the report names none: the package a
// status row is keyed by is read from it.
func TestEachFinding_CarriesThePurl(t *testing.T) {
	data := `{"CreatedAt":"2026-09-05T06:00:00Z","ArtifactName":"a","Results":[{"Target":"t","Vulnerabilities":[{"VulnerabilityID":"CVE-1","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/stdlib@v1.26.4","UID":"1"}},{"VulnerabilityID":"CVE-3","Severity":"HIGH"}],"ExperimentalModifiedFindings":[{"Type":"vulnerability","Status":"not_affected","Source":"triage/vex/grafana.openvex.json","Finding":{"VulnerabilityID":"CVE-2","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/google.golang.org/grpc@v1.82.1","UID":"2"}}}]}]}`
	r, err := ParseTrivy([]byte(data))
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]reportFinding{}
	eachFinding(r, func(f reportFinding) { got[f.ID] = f })
	if len(got) != 3 {
		t.Fatalf("three findings, two reported and one suppressed: %+v", got)
	}
	if f := got["CVE-1"]; !f.Reported || f.PURL != "pkg:golang/stdlib@v1.26.4" {
		t.Errorf("a reported finding carries its purl: got %q, want %q", f.PURL, "pkg:golang/stdlib@v1.26.4")
	}
	if f := got["CVE-2"]; f.Reported || f.PURL != "pkg:golang/google.golang.org/grpc@v1.82.1" {
		t.Errorf("a suppressed finding carries its purl: got %q, want %q", f.PURL, "pkg:golang/google.golang.org/grpc@v1.82.1")
	}
	if f := got["CVE-3"]; !f.Reported || f.PURL != "" {
		t.Errorf("a finding whose report gives no purl has the empty one: got %q", f.PURL)
	}
}

func TestStatusWorkDirName(t *testing.T) {
	if got := StatusWorkDirName(valkeyRepo, compatIdx); got != "valkey__6e080491a512" {
		t.Errorf("the rescan's naming, <name>__<12 hex>: got %q", got)
	}
}

// -----------------------------------------------------------------------------
// Fixture attestations: the document attested to grafana 13.1.5 on 2026-09-04
// and that digest's amd64 report (trimmed to the fields the tool reads), with a
// prior status JSON in the shape the issue carries.
// -----------------------------------------------------------------------------

func TestBuildStatus_FixtureAttestations(t *testing.T) {
	read := func(name string) []byte {
		t.Helper()
		data, err := os.ReadFile(filepath.Join("testdata", "status", name))
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	document, err := ParseVEX(read("grafana.openvex.json"))
	if err != nil {
		t.Fatal(err)
	}
	report, err := ParseTrivy(read("grafana__837727cbdb70__linux-amd64.json"))
	if err != nil {
		t.Fatal(err)
	}
	previous, err := ParseStatus(read("previous.json"))
	if err != nil {
		t.Fatal(err)
	}
	in := policyInputs("2026-09-05")
	in.Previous = &previous
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
		Tags: []string{"13-alpine3.23", "13.1-alpine3.23", "13.1.5-alpine3.23"}, Document: &document, Reports: []TrivyReport{report}}}
	s := BuildStatus(in)

	if s.Aggregates.Findings != 14 || s.Aggregates.Decided != 13 || s.Aggregates.Fixed != 1 || s.Aggregates.Undecided != 0 {
		t.Errorf("13 suppressed findings, all decided, plus one the previous data knew and today's report does not list: %+v", s.Aggregates)
	}
	// an exception: decided at decided_at, first seen never later than published before
	e := clock(t, s, grafanaRepo, "CVE-2026-33818")
	if e.Status != "decided" || e.Decision != "affected" || e.Decided != "2026-09-03T00:00:00Z" || e.FirstSeen != "2026-08-16T06:03:58Z" || *e.DaysToDecision != 18 {
		t.Errorf("exception clock: %+v", e)
	}
	// a fixed statement from triage/vex: decided at its own timestamp
	f := clock(t, s, grafanaRepo, "CVE-2026-21728")
	if f.Decision != "fixed" || f.Decided != "2026-08-05T00:00:00Z" || f.FirstSeen != "2026-08-05T00:00:00Z" {
		t.Errorf("fixed statement clock: %+v", f)
	}
	// the finding the previous data tracked that no supported grafana digest lists today
	g := clock(t, s, grafanaRepo, "CVE-2026-42504")
	if g.Status != "fixed" || g.Fixed != "2026-09-05" || *g.DaysToFix != 31 {
		t.Errorf("absent today, fixed today: %+v", g)
	}
	if len(s.Repositories) != 1 || !s.Repositories[0].Digests[0].Scanned || !s.Repositories[0].Digests[0].Document {
		t.Errorf("the supported digest is listed as scanned with a document: %+v", s.Repositories)
	}
}

// The attestation of each digest (F69, Req 6.64; task 17): the status carries,
// per digest, what the re-attestation record says of it, in one of five words,
// beside the document field the reader of older data reads. Example: grafana
// 13.1.2 (sha256:9f8e...) whose arm64 scan failed today was skipped by the
// re-attestation; the registry shows its OpenVEX attestation, so it reads
// "attested earlier, not re-checked today", not "not attested".
func TestBuildStatus_EachDigestCarriesItsAttestation(t *testing.T) {
	const (
		skipped    = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		reattested = "sha256:4c1d2acf6fbf654a3289b370f2891c1869d9b0f82bb4c9a2e18e859e578a86cd"
		unchanged  = "sha256:7e3f95ad3e780dc7ebf53bc7fb7d46de1272aea37caf2f10b53eb90c8fe9aac1"
		none       = "sha256:d2a97040718fedbc08efceaa8893eee7bc0ceb1aa4ae9edb07b78dc6a10276a3"
		unknown    = "sha256:38f6e8c212327b140ebcb68cd8e2310ec0f984bc1b11d5d28aef5acad85c3572"
		failed     = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"
	)
	report := TrivyReport{CreatedAt: "2026-12-05T06:00:00Z", ArtifactName: grafanaRepo + "@" + reattested}
	in := policyInputs("2026-12-05")
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: reattested, Tags: []string{"13.1.5-alpine3.23"}, Document: doc(), Reports: []TrivyReport{report}, Attestation: "attested"},
		{Repository: grafanaRepo, Digest: skipped, Tags: []string{"13.1.2-alpine3.23"}, Attestation: "attested earlier, not re-checked today"},
		{Repository: valkeyRepo, Digest: unchanged, Tags: []string{"9-alpine3.23"}, Document: doc(), Attestation: "attested"},
		{Repository: valkeyRepo, Digest: none, Tags: []string{"9.1-alpine3.23"}, Attestation: "not attested"},
		{Repository: valkeyRepo, Digest: unknown, Tags: []string{"9.0-alpine3.23"}, Attestation: "not re-checked, attestation unknown"},
		{Repository: valkeyRepo, Digest: failed, Tags: []string{"9-alpine3.23-compat"}, Attestation: "not re-attested today", AttestationFailed: "compile"},
	}
	data, err := json.Marshal(BuildStatus(in))
	if err != nil {
		t.Fatal(err)
	}
	var got struct {
		Repositories []struct {
			Repository string
			Digests    []map[string]any
		}
	}
	if err := json.Unmarshal(data, &got); err != nil {
		t.Fatal(err)
	}
	byDigest := map[string]map[string]any{}
	for _, r := range got.Repositories {
		for _, d := range r.Digests {
			byDigest[d["digest"].(string)] = d
		}
	}
	for _, c := range []struct {
		name, digest, attestation, failed string
		document                          bool
	}{
		{"re-attested today", reattested, "attested", "", true},
		{"skipped, attested earlier", skipped, "attested earlier, not re-checked today", "", false},
		{"unchanged today", unchanged, "attested", "", true},
		{"skipped, none shown", none, "not attested", "", false},
		{"skipped, the registry could not say", unknown, "not re-checked, attestation unknown", "", false},
		{"failed, with its reason", failed, "not re-attested today", "compile", false},
	} {
		t.Run(c.name, func(t *testing.T) {
			d, ok := byDigest[c.digest]
			if !ok {
				t.Fatalf("%s is in the status", c.digest)
			}
			if d["attestation"] != c.attestation {
				t.Errorf("attestation of %s: want %q, got %v", c.digest, c.attestation, d["attestation"])
			}
			if c.failed != "" && d["attestation_failed"] != c.failed {
				t.Errorf("a failed re-attestation carries its reason: want %q, got %v", c.failed, d["attestation_failed"])
			}
			if c.failed == "" {
				if _, has := d["attestation_failed"]; has {
					t.Errorf("only a failed re-attestation carries a reason: got %v", d["attestation_failed"])
				}
			}
			if doc, has := d["document"]; !has || doc != c.document {
				t.Errorf("the document field stays in the JSON for the reader of older data: want %v, got %v (present %v)", c.document, doc, has)
			}
		})
	}
}

func TestBuildStatus_PartialScanInventsNoAbsence(t *testing.T) {
	in := policyInputs("2026-09-05")
	arm := "sha256:5cd9002a2e453d1134f8f028bb173cab19a3870171dbba5ce85baf6da2791690"
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: "CVE-2026-00014", Severity: "HIGH",
		Status: "undecided", FirstSeen: "2026-08-20T00:00:00Z"})
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Manifests: []string{"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170", arm},
		Document: doc(), Reports: []TrivyReport{{CreatedAt: "2026-09-05T06:00:00Z", ArtifactName: grafanaRepo + "@sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"}}}}
	f := clock(t, BuildStatus(in), grafanaRepo, "CVE-2026-00014")
	if f.Status != "undecided" || f.Fixed != "" {
		t.Errorf("one platform manifest unscanned: the repository was not fully looked at, nothing is declared absent; got %+v", f)
	}
	if s := BuildStatus(in); s.Repositories[0].Digests[0].Scanned {
		t.Errorf("a partially scanned digest is not listed as scanned")
	}
}

func TestRenderStatusIssue_ListsRevocations(t *testing.T) {
	s := StatusData{SchemaVersion: 1, GeneratedAt: "2026-09-07T06:17:00Z"}
	body := RenderStatusIssue(s)
	if !strings.Contains(body, "- revocations: none") {
		t.Fatalf("an empty record must read as none:\n%s", body)
	}
	s.Revocations = []Revocation{{
		Image: "ghcr.io/acme/dhc/solo", Digest: "sha256:" + strings.Repeat("a", 64),
		Reason:      "the 1.0.0 build shipped a compromised upstream tarball",
		Replacement: "sha256:" + strings.Repeat("b", 64),
		Advisory:    "https://github.com/acme/dhc/security/advisories/GHSA-abcd-ef12-3456", Date: "2026-09-07",
	}, {
		Image: "ghcr.io/acme/dhc/valkey", Digest: "sha256:" + strings.Repeat("c", 64),
		Reason: "withdrawn, no fixed upstream release exists", Replacement: "none", Withdrawal: "delete-version",
		Advisory: "https://github.com/acme/dhc/security/advisories/GHSA-1111-2222-3333", Date: "2026-09-07",
	}}
	body = RenderStatusIssue(s)
	for _, want := range []string{
		"- revocations: 2 (Req 9.5), listed below",
		"| solo | `sha256:aaaaaaaaaaaa` | 2026-09-07 | the 1.0.0 build shipped a compromised upstream tarball | replaced by `sha256:bbbbbbbbbbbb` | [GHSA-abcd-ef12-3456](https://github.com/acme/dhc/security/advisories/GHSA-abcd-ef12-3456) |",
		"| valkey | `sha256:cccccccccccc` | 2026-09-07 | withdrawn, no fixed upstream release exists | withdrawn (delete-version) | [GHSA-1111-2222-3333](https://github.com/acme/dhc/security/advisories/GHSA-1111-2222-3333) |",
	} {
		if !strings.Contains(body, want) {
			t.Errorf("missing %q in:\n%s", want, body)
		}
	}
	raw, ok := ExtractFencedJSON(body)
	if !ok {
		t.Fatal("no fenced JSON")
	}
	var back StatusData
	if err := json.Unmarshal([]byte(raw), &back); err != nil {
		t.Fatal(err)
	}
	if len(back.Revocations) != 2 || back.Revocations[1].Withdrawal != "delete-version" {
		t.Fatalf("revocations did not round-trip: %+v", back.Revocations)
	}
}

func TestRenderStatusIssue_PublishesTheSupportStatement(t *testing.T) {
	s := StatusData{SchemaVersion: 1, GeneratedAt: "2026-09-09T06:17:00Z"}
	if body := RenderStatusIssue(s); strings.Contains(body, "support statement") {
		t.Fatalf("without a statement nothing is claimed:\n%s", body)
	}
	s.Support = &SupportStatement{SupportedSet: "the digests each definition's current tags: reference", Superseded: "scanned and attested daily; outside issue scope"}
	body := RenderStatusIssue(s)
	want := "The supported set is the digests each definition's current tags: reference; a superseded tag-referenced digest is scanned and attested daily; outside issue scope (the support statement, `catalogue-policy.yaml` `triage.support`, Req 6.49)."
	if !strings.Contains(body, want) {
		t.Errorf("the statement is published as declared; want %q in:\n%s", want, body)
	}
	raw, ok := ExtractFencedJSON(body)
	if !ok {
		t.Fatalf("no fenced json block in:\n%s", body)
	}
	back, err := ParseStatus(raw)
	if err != nil {
		t.Fatalf("fenced block does not parse: %v", err)
	}
	if back.Support == nil || *back.Support != *s.Support {
		t.Errorf("the statement round-trips through the data: got %+v", back.Support)
	}
}

// The provenance coverage in the status issue (task 18.4, plan 3.3.2; Req
// 2.29): one line in the summary list, directly after the medians, naming
// what is not covered; the data carries the same numbers back.
func TestRenderStatusIssue_PublishesTheProvenanceCoverage(t *testing.T) {
	const (
		valkeyArm  = "ghcr.io/acme/dhc/valkey@sha256:505b98c4b31828bb25b20d2ca56047b127e6bfc480857fecd65f3089fb8ac714"
		grafanaArm = "ghcr.io/acme/dhc/grafana@sha256:837727cbdb7058ee72e8a67c78cd2110677746127cc4da969abc2733ec514569"
	)
	provenanceLines := func(body string) (lines []string, before, after string) {
		all := strings.Split(body, "\n")
		for i, l := range all {
			if strings.HasPrefix(l, "- provenance:") {
				lines = append(lines, l)
				if i > 0 {
					before = all[i-1]
				}
				if i+1 < len(all) {
					after = all[i+1]
				}
			}
		}
		return lines, before, after
	}

	base := StatusData{SchemaVersion: 1, GeneratedAt: "2026-11-19T06:17:00Z"}
	if lines, _, _ := provenanceLines(RenderStatusIssue(base)); len(lines) != 0 {
		t.Fatalf("without a coverage nothing is claimed: %q", lines)
	}

	// The second uncovered reference is built by shortDigest's rule (the
	// prefix and twelve hex digits); the first is written out.
	grafanaShort := grafanaArm[:strings.Index(grafanaArm, "@")+1] + shortDigest(grafanaArm[strings.Index(grafanaArm, "@")+1:])
	if grafanaShort != "ghcr.io/acme/dhc/grafana@sha256:837727cbdb70" {
		t.Fatalf("the test's own shortening: %q", grafanaShort)
	}

	cases := []struct {
		name       string
		provenance ProvenanceStatus
		want       string
	}{
		{"report, all covered", ProvenanceStatus{Mode: "report", Covered: 21, Total: 21, Uncovered: []string{}},
			"- provenance: 21 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode report, Req 2.29)"},
		{"report, two not covered", ProvenanceStatus{Mode: "report", Covered: 19, Total: 21, Uncovered: []string{valkeyArm, grafanaArm}},
			"- provenance: 19 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode report, Req 2.29); not covered: `ghcr.io/acme/dhc/valkey@sha256:505b98c4b318`, `" + grafanaShort + "`"},
		{"required, all covered", ProvenanceStatus{Mode: "required", Covered: 21, Total: 21, Uncovered: []string{}},
			"- provenance: 21 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode required, Req 2.29)"},
		{"required, one not covered", ProvenanceStatus{Mode: "required", Covered: 20, Total: 21, Uncovered: []string{grafanaArm}},
			"- provenance: 20 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode required, Req 2.29); not covered: `ghcr.io/acme/dhc/grafana@sha256:837727cbdb70`"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			s := base
			p := tc.provenance
			s.Provenance = &p
			body := RenderStatusIssue(s)
			lines, before, after := provenanceLines(body)
			if len(lines) != 1 {
				t.Fatalf("one provenance line in the summary list, got %d %q in:\n%s", len(lines), lines, body)
			}
			if lines[0] != tc.want {
				t.Errorf("the coverage line:\n got %q\nwant %q", lines[0], tc.want)
			}
			if !strings.HasPrefix(before, "- median days to decision") {
				t.Errorf("the line stands directly after the medians, got before it: %q", before)
			}
			if !strings.HasPrefix(after, "- revocations:") {
				t.Errorf("the line stands directly before the revocations, got after it: %q", after)
			}
			raw, ok := ExtractFencedJSON(body)
			if !ok {
				t.Fatalf("no fenced json block in:\n%s", body)
			}
			back, err := ParseStatus(raw)
			if err != nil {
				t.Fatalf("fenced block does not parse: %v", err)
			}
			if back.Provenance == nil || !reflect.DeepEqual(*back.Provenance, p) {
				t.Errorf("the coverage round-trips through the data: want %+v, got %+v", p, back.Provenance)
			}
		})
	}
}

// The provenance line for the mode off (task 18.4, plan 3.3.3; Req 2.30):
// the statement that nothing was verified, at the coverage line's place,
// with no count and no list; a mode the tool does not know writes no line.
func TestRenderStatusIssue_PublishesProvenanceOff(t *testing.T) {
	const (
		offLine   = "- provenance: off, releases attest no SLSA provenance and none was verified (mode off, Req 2.30)"
		valkeyArm = "ghcr.io/acme/dhc/valkey@sha256:505b98c4b31828bb25b20d2ca56047b127e6bfc480857fecd65f3089fb8ac714"
	)
	provenanceLines := func(body string) (lines []string, before, after string) {
		all := strings.Split(body, "\n")
		for i, l := range all {
			if strings.HasPrefix(l, "- provenance:") {
				lines = append(lines, l)
				if i > 0 {
					before = all[i-1]
				}
				if i+1 < len(all) {
					after = all[i+1]
				}
			}
		}
		return lines, before, after
	}
	base := StatusData{SchemaVersion: 1, GeneratedAt: "2026-11-19T06:17:00Z"}

	off := []struct {
		name       string
		provenance ProvenanceStatus
	}{
		{"off, nothing measured", ProvenanceStatus{Mode: "off", Covered: 0, Total: 0, Uncovered: []string{}}},
		// Numbers that reached the data under the mode off are not published
		// in the line: off states that nothing was verified.
		{"off, stray numbers", ProvenanceStatus{Mode: "off", Covered: 3, Total: 5, Uncovered: []string{valkeyArm}}},
	}
	for _, tc := range off {
		t.Run(tc.name, func(t *testing.T) {
			s := base
			p := tc.provenance
			s.Provenance = &p
			body := RenderStatusIssue(s)
			lines, before, after := provenanceLines(body)
			if len(lines) != 1 {
				t.Fatalf("one provenance line in the summary list, got %d %q in:\n%s", len(lines), lines, body)
			}
			if lines[0] != offLine {
				t.Errorf("the line for the mode off:\n got %q\nwant %q", lines[0], offLine)
			}
			if !strings.HasPrefix(before, "- median days to decision") {
				t.Errorf("the line stands directly after the medians, got before it: %q", before)
			}
			if !strings.HasPrefix(after, "- revocations:") {
				t.Errorf("the line stands directly before the revocations, got after it: %q", after)
			}
			summary, _, _ := strings.Cut(body, "```json\n")
			for _, never := range []string{"not covered", "carry an admissible SLSA provenance attestation", "Req 2.29"} {
				if strings.Contains(summary, never) {
					t.Errorf("the mode off publishes no coverage, found %q in:\n%s", never, summary)
				}
			}
			raw, ok := ExtractFencedJSON(body)
			if !ok {
				t.Fatalf("no fenced json block in:\n%s", body)
			}
			back, err := ParseStatus(raw)
			if err != nil {
				t.Fatalf("fenced block does not parse: %v", err)
			}
			if back.Provenance == nil || !reflect.DeepEqual(*back.Provenance, p) {
				t.Errorf("the mode off round-trips through the data: want %+v, got %+v", p, back.Provenance)
			}
		})
	}

	// A mode the tool does not know is never dressed as a statement.
	for _, mode := range []string{"", "audit", "OFF", "off ", "disabled"} {
		t.Run("unknown mode "+strconv.Quote(mode), func(t *testing.T) {
			s := base
			p := ProvenanceStatus{Mode: mode, Covered: 0, Total: 0, Uncovered: []string{}}
			s.Provenance = &p
			body := RenderStatusIssue(s)
			if lines, _, _ := provenanceLines(body); len(lines) != 0 {
				t.Errorf("a mode the tool does not know writes no provenance line, got %q", lines)
			}
			raw, ok := ExtractFencedJSON(body)
			if !ok {
				t.Fatalf("no fenced json block in:\n%s", body)
			}
			back, err := ParseStatus(raw)
			if err != nil {
				t.Fatalf("fenced block does not parse: %v", err)
			}
			if back.Provenance == nil || !reflect.DeepEqual(*back.Provenance, p) {
				t.Errorf("the data keeps the mode as given: want %+v, got %+v", p, back.Provenance)
			}
		})
	}
}

// generated_at is the time of the status build, in UTC to the second, so two
// runs of one day can be told apart (F27); the day the clocks count from
// stays the date of Today, whatever the build's time and zone.
func TestBuildStatus_GeneratedAtIsTheBuildTimeInUTCAndTheClocksKeepTheDay(t *testing.T) {
	in := policyInputs("2026-09-05")
	// the build's UTC day (2026-09-06) is not the day of Today (2026-09-05)
	in.Now = time.Date(2026, 9, 7, 1, 0, 42, 0, time.FixedZone("CEST", 2*60*60))
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(),
		Reports: []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high("CVE-2026-00013")}, nil)}}}
	s := BuildStatus(in)
	if s.GeneratedAt != "2026-09-06T23:00:42Z" {
		t.Errorf("generated_at is the build's time in UTC, RFC 3339 to the second: want %q, got %q", "2026-09-06T23:00:42Z", s.GeneratedAt)
	}
	f := clock(t, s, grafanaRepo, "CVE-2026-00013")
	if day(f.FirstSeen) != "2026-09-05" || f.AgeDays == nil || *f.AgeDays != 0 {
		t.Errorf("the clocks count from the day of Today: first seen 2026-09-05, age 0; got %+v", f)
	}
}

// With Now unset, the way cmd/rescan-status calls it, generated_at is the
// wall clock of the build and not the midnight of Today (F27).
func TestBuildStatus_GeneratedAtIsTheWallClockWhenNowIsUnset(t *testing.T) {
	in := policyInputs("2020-01-15")
	before := time.Now().UTC().Truncate(time.Second)
	s := BuildStatus(in)
	after := time.Now().UTC()
	got, err := time.Parse("2006-01-02T15:04:05Z", s.GeneratedAt)
	if err != nil {
		t.Fatalf("generated_at is RFC 3339 in UTC to the second, got %q: %v", s.GeneratedAt, err)
	}
	if got.Before(before) || got.After(after) {
		t.Errorf("generated_at is the time of the build: want between %s and %s, got %q",
			before.Format(time.RFC3339), after.Format(time.RFC3339), s.GeneratedAt)
	}
}

// -----------------------------------------------------------------------------
// Req 6.66, 6.47 (F72): one status issue per UTC month, the rollover in the builder
// -----------------------------------------------------------------------------

// The month in the status and the rollover (spec.md, Plan 2.4, batch 2, PR B
// item 12). rescan-status takes --month, --rollover and --previous-issue;
// they reach the builder as StatusInputs.Month, .Rollover and .PreviousIssue.
// With the rollover, the previous rows with status fixed are dropped before
// the clocks are computed, so the new month starts from the previous status's
// open findings only. The spec's example: December's issue holds 40 rows, 12
// of them fixed; January's first issue starts from the 28 open ones; a
// finding fixed on 2027-01-01 itself is computed against December's open rows
// and is January's first fixed row. The body carries both markers (the one
// scripts/status-issue.sh finds the issue by, and the month it reads) and
// "Earlier months: #M"; the JSON carries the month.
func TestBuildStatus_RolloverStartsTheMonthFromThePreviousOpenFindings(t *testing.T) {
	const decemberIssue = 500
	cve := func(n int) string { return "CVE-2026-2" + strconv.Itoa(1000+n) }
	// December's rows: 0..23 undecided, 24..27 decided (affected), 28..39 fixed
	var december []FindingClock
	for n := 0; n < 40; n++ {
		f := FindingClock{Repository: grafanaRepo, ID: cve(n), Severity: "HIGH", FirstSeen: "2026-11-15T00:00:00Z"}
		switch {
		case n < 24:
			f.Status = "undecided"
		case n < 28:
			f.Status, f.Decision, f.Decided = "decided", "affected", "2026-11-20T00:00:00Z"
		default:
			f.Status, f.Fixed, f.DaysToFix = "fixed", "2026-12-0"+strconv.Itoa(1+n%9), days(17)
		}
		december = append(december, f)
	}
	// the open row 23 is first seen on 2026-12-10 and absent on 2027-01-01
	december[23].FirstSeen = "2026-12-10T00:00:00Z"

	// December's data links November's issue #400
	january := func(rollover bool, previousIssue int) StatusData {
		in := policyInputs("2027-01-01")
		in.Month = "2027-01"
		in.Rollover = rollover
		in.PreviousIssue = previousIssue
		in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", PreviousIssue: 400, Findings: december}
		var reported []TrivyVuln
		var sts []VEXStatement
		for n := 0; n < 28; n++ {
			if n == 23 {
				continue // fixed today
			}
			reported = append(reported, high(cve(n)))
			if n >= 24 {
				sts = append(sts, affected(cve(n), "2026-11-20T00:00:00Z", "2026-11-20T00:00:00Z"))
			}
		}
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
			Document: doc(sts...), Reports: []TrivyReport{present("2027-01-01T06:00:00Z", reported, nil)}}}
		return BuildStatus(in)
	}

	s := january(true, decemberIssue)
	for n := 28; n < 40; n++ {
		if _, ok := packageClock(s, grafanaRepo, cve(n), ""); ok {
			t.Errorf("a row fixed in December stays in December's issue; %s is in January's", cve(n))
		}
	}
	if ag := s.Aggregates; ag.Findings != 28 || ag.Undecided != 23 || ag.Decided != 4 || ag.Fixed != 1 {
		t.Errorf("January starts from December's 28 open rows, one of them fixed today; got %+v", ag)
	}
	if f := clock(t, s, grafanaRepo, cve(23)); f.Status != "fixed" || f.Fixed != "2027-01-01" || f.DaysToFix == nil || *f.DaysToFix != 22 {
		t.Errorf("a finding absent on 2027-01-01 is computed against December's open rows and is January's first fixed row, 22 days after first seen; got %+v", f)
	}
	// a decided row is open: it crosses the rollover with its first-seen date
	for n := 24; n < 28; n++ {
		if f := clock(t, s, grafanaRepo, cve(n)); f.Status != "decided" || f.FirstSeen != "2026-11-15T00:00:00Z" {
			t.Errorf("a decided row keeps its first-seen date 2026-11-15 across the rollover; got %+v", f)
		}
	}
	if s.Month != "2027-01" {
		t.Errorf("the status carries its month; got %q", s.Month)
	}

	body := RenderStatusIssue(s)
	for _, want := range []string{StatusMarker, "<!-- catalogue-status-month: 2027-01 -->", "Earlier months: #500", "fixed (1)"} {
		if !strings.Contains(body, want) {
			t.Errorf("the January body carries %q; got:\n%s", want, body)
		}
	}
	raw, ok := ExtractFencedJSON(body)
	if !ok {
		t.Fatalf("no fenced json block in:\n%s", body)
	}
	var data map[string]any
	if err := json.Unmarshal(raw, &data); err != nil {
		t.Fatalf("fenced block does not parse: %v", err)
	}
	if data["month"] != "2027-01" {
		t.Errorf("month joins the JSON; got %v in:\n%s", data["month"], raw)
	}
	if back, err := ParseStatus(raw); err != nil || back.Month != "2027-01" {
		t.Errorf("the month round-trips through the data; got %q, %v", back.Month, err)
	}

	// a status naming no earlier issue, by previous_issue or by the list, has no "Earlier months" line
	s.PreviousIssue = 0
	s.EarlierIssues = nil
	if body := RenderStatusIssue(s); strings.Contains(body, "Earlier months") {
		t.Errorf("no earlier issue given, none named; got:\n%s", body)
	}

	// without --rollover the previous fixed rows are carried forward, as before
	kept := january(false, decemberIssue)
	if ag := kept.Aggregates; ag.Findings != 40 || ag.Fixed != 13 {
		t.Errorf("only the rollover drops the fixed rows; without it all 40 stay, 13 fixed; got %+v", ag)
	}

	// a rollover without --previous-issue links nothing, not December's #400
	if unlinked := january(true, 0); unlinked.PreviousIssue != 0 || strings.Contains(RenderStatusIssue(unlinked), "Earlier months") {
		t.Errorf("a rollover without --previous-issue does not carry the previous status's #400; got %d", unlinked.PreviousIssue)
	}
}

// The earlier month's issue is part of the published data (F72 follow-up,
// found by GREEN-121). The workflow passes --previous-issue only on the
// rollover day, so the number has to ride in the status data (JSON
// "previous_issue", absent when 0) and be carried forward from the previous
// status when no --previous-issue is given and no rollover happens; a
// rollover with --previous-issue sets the new value. December rolls over from
// #151 on 2026-12-06; on 2026-12-07 rescan-status runs without
// --previous-issue and the body still says "Earlier months: #151"; on
// 2027-01-01 it rolls over with --previous-issue 170 and names both, newest
// first, #170 with the previous status's month (Req 6.66 as amended
// 2026-12-06).
func TestBuildStatus_PreviousIssueIsCarriedForwardInTheData(t *testing.T) {
	// publish renders the body and reads back the data the next run is given
	publish := func(s StatusData) (string, map[string]any, StatusData) {
		t.Helper()
		body := RenderStatusIssue(s)
		raw, ok := ExtractFencedJSON(body)
		if !ok {
			t.Fatalf("no fenced json block in:\n%s", body)
		}
		var data map[string]any
		if err := json.Unmarshal(raw, &data); err != nil {
			t.Fatalf("fenced block does not parse: %v", err)
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("the data does not parse back: %v", err)
		}
		return body, data, back
	}

	// before any rollover: no earlier issue, no key in the data; built
	// without a month, as the legacy issue #151 it stands for named none (it
	// was published before months existed)
	in := policyInputs("2026-12-05")
	_, data, november := publish(BuildStatus(in))
	if _, ok := data["previous_issue"]; ok {
		t.Errorf("no earlier issue, no previous_issue in the data; got %v", data["previous_issue"])
	}

	// 2026-12-06: the rollover from #151
	in = policyInputs("2026-12-06")
	in.Month = "2026-12"
	in.Rollover = true
	in.PreviousIssue = 151
	in.Previous = &november
	body, data, dec6 := publish(BuildStatus(in))
	if !strings.Contains(body, "Earlier months: #151") {
		t.Errorf("the rollover day links #151; got:\n%s", body)
	}
	if data["previous_issue"] != float64(151) {
		t.Errorf("the data carries previous_issue 151; got %v", data["previous_issue"])
	}

	// 2026-12-07: no --previous-issue, no rollover; the number is carried forward
	in = policyInputs("2026-12-07")
	in.Month = "2026-12"
	in.Previous = &dec6
	body, data, dec7 := publish(BuildStatus(in))
	if !strings.Contains(body, "Earlier months: #151") {
		t.Errorf("the day after the rollover still links #151; got:\n%s", body)
	}
	if data["previous_issue"] != float64(151) {
		t.Errorf("previous_issue 151 is carried forward; got %v", data["previous_issue"])
	}

	// 2027-01-01: the rollover with --previous-issue 170 sets the new value
	// and puts it in front of #151
	in = policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 170
	in.Previous = &dec7
	body, data, _ = publish(BuildStatus(in))
	if line := "\nEarlier months: #170 (2026-12), #151\n"; !strings.Contains(body, line) {
		t.Errorf("January links #170 with the previous status's month, then #151; got:\n%s", body)
	}
	if data["previous_issue"] != float64(170) {
		t.Errorf("the rollover sets previous_issue 170; got %v", data["previous_issue"])
	}
}

// -----------------------------------------------------------------------------
// F71, Req 6.63: last known clocks for a digest whose re-attestation failed
// -----------------------------------------------------------------------------

// The digest of the spec's example (PR C item 18): valkey@sha256:1a2b...,
// whose re-attestation failed today with "previous document unreadable".
const failedValkeyIdx = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"

// failedValkey is that digest as the status is given it: scanned today, its
// re-attestation failed with the reason, and whatever document the work
// directory holds (nil for none).
func failedValkey(document *VEXDocument, reports ...TrivyReport) SupportedDigest {
	return SupportedDigest{Repository: valkeyRepo, Digest: failedValkeyIdx, Tags: []string{"9-alpine3.23-compat"},
		Document: document, Reports: reports,
		Attestation: "not re-attested today", AttestationFailed: "previous document unreadable"}
}

// rowJSON is one status row as the published JSON carries it.
func rowJSON(t *testing.T, f FindingClock) map[string]any {
	t.Helper()
	data, err := json.Marshal(f)
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(data, &m); err != nil {
		t.Fatal(err)
	}
	return m
}

// A finding carried only by a digest whose re-attestation failed keeps its
// previous row: status, first seen, decided and the attested decision, as
// the last published status had them, whatever the failed digest's document
// says today. A repository with a failed digest writes no fix date that day:
// a previous valkey row absent today stays as it was, while a grafana row
// absent from its healthy repository turns fixed as before. The spec's
// example: the HIGH first seen 2026-11-02, decided 2026-11-05, keeps both
// dates; nothing in valkey turns "fixed" on 2026-12-05.
func TestBuildStatus_FailedReattestationKeepsTheLastKnownClocks(t *testing.T) {
	const (
		kept     = "CVE-2026-31001" // on the failed digest only, with a previous row
		absentV  = "CVE-2026-31002" // valkey, previous row, absent today
		absentG  = "CVE-2026-31003" // grafana, previous row, absent today
		decidedV = "CVE-2026-31004" // valkey, previous fixed row stays fixed
	)
	attested := &AttestedDecision{Status: "affected", Treatment: "mitigated",
		Statement: "mitigated: the listener is bound to localhost", Summary: "affected, mitigated"}
	in := policyInputs("2026-12-05")
	in.Previous = previousWith(
		FindingClock{Repository: valkeyRepo, ID: kept, Severity: "HIGH", Digests: []string{failedValkeyIdx},
			Status: "decided", Decision: "affected", FirstSeen: "2026-11-02T00:00:00Z", Decided: "2026-11-05T00:00:00Z",
			Attested: attested, DaysToDecision: days(3)},
		FindingClock{Repository: valkeyRepo, ID: absentV, Severity: "HIGH",
			Status: "undecided", FirstSeen: "2026-11-10T00:00:00Z"},
		FindingClock{Repository: grafanaRepo, ID: absentG, Severity: "HIGH",
			Status: "undecided", FirstSeen: "2026-11-10T00:00:00Z"},
		FindingClock{Repository: valkeyRepo, ID: decidedV, Severity: "HIGH",
			Status: "fixed", FirstSeen: "2026-11-01T00:00:00Z", Fixed: "2026-11-20", DaysToFix: days(19)},
	)
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Document: doc(), Attestation: "attested",
			Reports: []TrivyReport{present("2026-12-05T06:00:00Z", nil, nil)}},
		{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(), Attestation: "attested",
			Reports: []TrivyReport{present("2026-12-05T06:00:00Z", nil, nil)}},
		// the failed digest's work directory holds a document that would
		// reopen the finding today; it is not the attested one and is not read
		failedValkey(doc(stmt(kept, "under_investigation", "2026-12-05T05:00:00Z")),
			present("2026-12-05T06:00:00Z", []TrivyVuln{high(kept)}, nil)),
	}
	s := BuildStatus(in)

	f := clock(t, s, valkeyRepo, kept)
	if f.Status != "decided" || f.Decision != "affected" || f.FirstSeen != "2026-11-02T00:00:00Z" || f.Decided != "2026-11-05T00:00:00Z" {
		t.Errorf("a finding only on a failed digest keeps its previous row: decided (affected), first seen 2026-11-02, decided 2026-11-05; got %+v", f)
	}
	if !reflect.DeepEqual(f.Attested, attested) {
		t.Errorf("a finding only on a failed digest keeps its previous attested decision %+v; got %+v", attested, f.Attested)
	}
	if f.Fixed != "" || f.AgeDays != nil {
		t.Errorf("the kept row is neither fixed nor aged as undecided; got %+v", f)
	}

	if g := clock(t, s, valkeyRepo, absentV); g.Status != "undecided" || g.Fixed != "" || g.FirstSeen != "2026-11-10T00:00:00Z" {
		t.Errorf("a repository with a failed digest writes no fix date that day: the valkey row absent today stays undecided, first seen 2026-11-10; got %+v", g)
	}
	if g := clock(t, s, valkeyRepo, decidedV); g.Status != "fixed" || g.Fixed != "2026-11-20" {
		t.Errorf("a row fixed before keeps its fix date; got %+v", g)
	}
	for _, r := range s.Findings {
		if r.Repository == valkeyRepo && r.Fixed == "2026-12-05" {
			t.Errorf("nothing in valkey turns fixed on the day a valkey digest failed; got %+v", r)
		}
	}
	if g := clock(t, s, grafanaRepo, absentG); g.Status != "fixed" || g.Fixed != "2026-12-05" {
		t.Errorf("a repository without a failed digest still writes its fix date: the grafana row absent today is fixed today; got %+v", g)
	}
}

// A finding also on a healthy digest of the same repository is computed from
// the healthy digests alone: the failed digest's document neither reopens it
// nor moves its first seen. Example: valkey's healthy digest decides the HIGH
// not_affected, first seen 2026-11-20; the failed digest's work directory
// holds an under_investigation from 2026-10-01 for it. The row reads decided
// (not_affected), first seen 2026-11-20.
func TestBuildStatus_FindingAlsoOnAHealthyDigestIsComputedFromTheHealthyOnes(t *testing.T) {
	const cve = "CVE-2026-31011"
	in := policyInputs("2026-12-05")
	in.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx, Attestation: "attested",
			Document: doc(stmt(cve, "not_affected", "2026-11-20T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-12-05T06:00:00Z", nil, []TrivyVuln{high(cve)})}},
		failedValkey(doc(stmt(cve, "under_investigation", "2026-10-01T00:00:00Z")),
			present("2026-12-05T06:00:00Z", []TrivyVuln{high(cve)}, nil)),
	}
	f := clock(t, BuildStatus(in), valkeyRepo, cve)
	if f.Status != "decided" || f.Decision != "not_affected" || f.Decided != "2026-11-20T00:00:00Z" {
		t.Errorf("a finding also on a healthy digest is decided as the healthy digest says (not_affected, 2026-11-20); got %+v", f)
	}
	if f.FirstSeen != "2026-11-20T00:00:00Z" {
		t.Errorf("first seen is read from the healthy digest, 2026-11-20, not the failed digest's 2026-10-01; got %q", f.FirstSeen)
	}
	if f.Attested == nil || f.Attested.Status != "not_affected" {
		t.Errorf("the attested decision is the healthy digest's not_affected; got %+v", f.Attested)
	}
}

// A finding on a failed digest with no previous row has no attested statement:
// it is shown undecided from today's report, first seen the report's time,
// its severity the report's and its ceiling the policy's for that severity,
// and the row says so in the JSON, "attestation": "not re-attested today".
// The failed digest's document, which here decides it, is not read. A row
// computed from a healthy digest carries no such mark.
func TestBuildStatus_NewFindingOnAFailedDigestIsUndecidedAndMarked(t *testing.T) {
	const (
		fresh   = "CVE-2026-31021" // on the failed digest only, no previous row
		healthy = "CVE-2026-31022" // on the healthy digest
	)
	in := policyInputs("2026-12-05")
	in.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx, Attestation: "attested",
			Document: doc(stmt(healthy, "under_investigation", "2026-12-01T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-12-05T06:00:00Z", []TrivyVuln{high(healthy)}, nil)}},
		failedValkey(doc(stmt(fresh, "not_affected", "2026-12-04T00:00:00Z")),
			present("2026-12-05T06:20:00Z", nil, []TrivyVuln{high(fresh)})),
	}
	s := BuildStatus(in)

	f := clock(t, s, valkeyRepo, fresh)
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" || f.Attested != nil {
		t.Errorf("a finding on a failed digest with no previous row is undecided, with no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if f.FirstSeen != "2026-12-05T06:20:00Z" || f.AgeDays == nil || *f.AgeDays != 0 {
		t.Errorf("its first seen is today's report, 2026-12-05T06:20:00Z, age 0; got %+v", f)
	}
	if f.Severity != "HIGH" || f.CeilingDays == nil || *f.CeilingDays != 90 {
		t.Errorf("its severity is the report's HIGH and its ceiling the policy's 90 days for HIGH; got severity %q, ceiling %s", f.Severity, intOrNA(f.CeilingDays))
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}

	h := clock(t, s, valkeyRepo, healthy)
	if _, has := rowJSON(t, h)["attestation"]; has {
		t.Errorf("a row computed from a healthy digest carries no attestation mark; got %v", rowJSON(t, h)["attestation"])
	}
}

// A row drawn from a failed digest's report keeps its mark while the digest
// still fails (F71, Req 6.63, PR C item 18: the previous row is kept
// unchanged). Day 1's row is new on the failed digest and is marked "not
// re-attested today"; on day 2 the same digest fails again and the row is
// carried from day 1's published status, read back from the issue body's
// JSON as the next run reads it. It keeps the mark, its status and its
// first seen. Example: valkey@sha256:1a2b... fails with "compile" on
// 2026-12-06 and again on 2026-12-07; CVE-2026-31004 is new on it on day 1.
func TestBuildStatus_NewFindingOnAFailedDigestKeepsItsMarkWhileTheDigestStillFails(t *testing.T) {
	const cve = "CVE-2026-31004"
	// publish renders the body and reads back the data the next run is given
	publish := func(s StatusData) StatusData {
		t.Helper()
		raw, ok := ExtractFencedJSON(RenderStatusIssue(s))
		if !ok {
			t.Fatalf("no fenced json block in:\n%s", RenderStatusIssue(s))
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("the data does not parse back: %v", err)
		}
		return back
	}
	// the failed digest of one day: its re-attestation failed at the compile
	// step, its report of that day lists the finding, no document is read
	failedOn := func(reportAt string) SupportedDigest {
		d := failedValkey(nil, present(reportAt, []TrivyVuln{high(cve)}, nil))
		d.AttestationFailed = "compile"
		return d
	}

	// 2026-12-06: new on the failed digest, no previous row
	in := policyInputs("2026-12-06")
	in.Digests = []SupportedDigest{failedOn("2026-12-06T06:20:00Z")}
	dec6 := publish(BuildStatus(in))
	first := clock(t, dec6, valkeyRepo, cve)
	if first.Status != "undecided" || first.FirstSeen != "2026-12-06T06:20:00Z" || first.Attestation != "not re-attested today" {
		t.Fatalf("day 1: the new finding is undecided, first seen 2026-12-06T06:20:00Z, marked \"not re-attested today\" in the published data; got %+v", first)
	}

	// 2026-12-07: the same digest fails again; the row is the previous one
	in = policyInputs("2026-12-07")
	in.Previous = &dec6
	in.Digests = []SupportedDigest{failedOn("2026-12-07T06:20:00Z")}
	f := clock(t, BuildStatus(in), valkeyRepo, cve)
	if f.Status != "undecided" || f.FirstSeen != "2026-12-06T06:20:00Z" {
		t.Errorf("day 2: the row keeps its status undecided and first seen 2026-12-06T06:20:00Z; got %+v", f)
	}
	if f.Decision != "" || f.Decided != "" || f.Attested != nil {
		t.Errorf("day 2: the row stays without a decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("day 2: the row keeps \"attestation\": \"not re-attested today\" while its only digest still fails; got %v", got)
	}
}

// A row carried only by failed digests takes its severity and KEV from the
// previous row (F71, Req 6.63; review of PR C): the severity is the previous
// row's whatever today's report rates it, and the row is a KEV finding when
// the previous row or today's KEV catalogue says so. Example: valkey's failed
// digest valkey@sha256:1a2b... reports CVE-2026-31031 CRITICAL today, rated
// HIGH in the previous row, and the row stays HIGH; CVE-2026-31032 was KEV in
// the previous row and is not in today's catalogue, CVE-2026-31033 is in
// today's catalogue only: both rows are KEV.
func TestBuildStatus_RowOnlyOnFailedDigestsKeepsThePreviousSeverityAndKEV(t *testing.T) {
	const (
		rerated   = "CVE-2026-31031" // HIGH in the previous row, CRITICAL in today's report
		kevBefore = "CVE-2026-31032" // KEV in the previous row only
		kevToday  = "CVE-2026-31033" // KEV in today's catalogue only
	)
	row := func(cve string, kev bool) FindingClock {
		return FindingClock{Repository: valkeyRepo, ID: cve, Severity: "HIGH", KEV: kev, Digests: []string{failedValkeyIdx},
			Status: "undecided", FirstSeen: "2026-11-02T00:00:00Z"}
	}
	in := policyInputs("2026-12-05")
	in.KEV = map[string]bool{kevToday: true}
	in.Previous = previousWith(row(rerated, false), row(kevBefore, true), row(kevToday, false))
	in.Digests = []SupportedDigest{failedValkey(nil,
		present("2026-12-05T06:00:00Z", []TrivyVuln{critical(rerated), high(kevBefore), high(kevToday)}, nil))}
	s := BuildStatus(in)

	if f := clock(t, s, valkeyRepo, rerated); f.Severity != "HIGH" {
		t.Errorf("%s keeps the previous row's severity HIGH, not today's CRITICAL; got %q", rerated, f.Severity)
	}
	if f := clock(t, s, valkeyRepo, kevBefore); !f.KEV {
		t.Errorf("%s was KEV in the previous row: the carried row is KEV; got %+v", kevBefore, f)
	}
	if f := clock(t, s, valkeyRepo, kevToday); !f.KEV {
		t.Errorf("%s is in today's KEV catalogue: the carried row is KEV; got %+v", kevToday, f)
	}
}

// A new finding carried by two failed digests of one repository is first seen
// at the earlier of their two reports, whichever digest comes first (F71, Req
// 6.63; review of PR C). Example: valkey@sha256:1a2b... and
// valkey@sha256:505b... both failed at the compile step; CVE-2026-31041 is new
// on both, reported at 06:20 on the one and 06:05 on the other: first seen
// 2026-12-05T06:05:00Z.
func TestBuildStatus_NewFindingOnTwoFailedDigestsIsFirstSeenAtTheEarlierReport(t *testing.T) {
	const cve = "CVE-2026-31041"
	later := failedValkey(nil, present("2026-12-05T06:20:00Z", []TrivyVuln{high(cve)}, nil))
	earlierOne := failedValkey(nil, present("2026-12-05T06:05:00Z", []TrivyVuln{high(cve)}, nil))
	earlierOne.Digest, earlierOne.Tags = valkeyIdx, []string{"9-alpine3.23"}
	for _, c := range []struct {
		name    string
		digests []SupportedDigest
	}{
		{"the later report first", []SupportedDigest{later, earlierOne}},
		{"the earlier report first", []SupportedDigest{earlierOne, later}},
	} {
		t.Run(c.name, func(t *testing.T) {
			in := policyInputs("2026-12-05")
			in.Digests = c.digests
			if f := clock(t, BuildStatus(in), valkeyRepo, cve); f.FirstSeen != "2026-12-05T06:05:00Z" {
				t.Errorf("first seen is the earlier of the two reports, 2026-12-05T06:05:00Z; got %q", f.FirstSeen)
			}
		})
	}
}

// The digest of the amended example (PR C item 18, Req 6.63 as amended on
// 2026-12-06): valkey@sha256:64cbb1870ae4..., whose re-attestation failed
// today at the compile step.
const returnedValkeyIdx = "sha256:64cbb1870ae4c97f9ab18cf5a5165b026a0a186a7acfcb374678297071c33d31"

// A finding last published fixed that a failed digest's report carries again
// is not kept fixed (F71, Req 6.63 as amended 2026-12-06; review of PR C,
// finding 1, the owner's option A): kept, the row would say "fixed" on a day
// the scan sees the finding, which no healthy day says. It is shown
// undecided, marked "not re-attested today", first seen the earlier of the
// published one and today's report, with no decided date, no fix date and
// no attested decision; the status and valkey's card count it among the
// undecided findings, not the fixed ones. A finding on the same failed digest
// whose previous row is not fixed is still kept unchanged. Example:
// valkey@sha256:64cbb1870ae4... fails with "compile" on 2026-12-06; its report
// carries CVE-2026-31005 (zlib, HIGH), first seen 2026-11-20, decided
// 2026-11-22 and fixed 2026-12-02 in the published status, and CVE-2026-31006,
// decided not_affected.
func TestBuildStatus_FixedFindingBackOnAFailedDigestIsUndecidedAndMarked(t *testing.T) {
	const (
		returned = "CVE-2026-31005" // zlib: fixed in the previous row, in today's report again
		kept     = "CVE-2026-31006" // decided not_affected in the previous row, in today's report
		zlib     = "pkg:apk/alpine/zlib"
	)
	keptAttested := &AttestedDecision{Status: "not_affected", Justification: "vulnerable_code_not_in_execute_path",
		Statement: "the vulnerable function is not called", Summary: "not_affected, vulnerable code not in execute path"}
	in := policyInputs("2026-12-06")
	in.Previous = previousWith(
		FindingClock{Repository: valkeyRepo, ID: returned, Package: zlib, Severity: "HIGH",
			Status: "fixed", Decision: "affected", FirstSeen: "2026-11-20T00:00:00Z", Decided: "2026-11-22T00:00:00Z", Fixed: "2026-12-02",
			Attested: &AttestedDecision{Status: "affected", Treatment: "update",
				Statement: "update: zlib 1.3.1-r2 removes it", Summary: "affected, update"},
			DaysToDecision: days(2), DaysToFix: days(12)},
		FindingClock{Repository: valkeyRepo, ID: kept, Severity: "HIGH", Digests: []string{returnedValkeyIdx},
			Status: "decided", Decision: "not_affected", FirstSeen: "2026-11-15T00:00:00Z", Decided: "2026-11-18T00:00:00Z",
			Attested: keptAttested, DaysToDecision: days(3)},
	)
	failed := failedValkey(nil, present("2026-12-06T06:20:00Z",
		[]TrivyVuln{highOn(returned, zlib+"@1.3.1-r2?arch=x86_64&distro=3.23")}, []TrivyVuln{high(kept)}))
	failed.Digest, failed.AttestationFailed = returnedValkeyIdx, "compile"
	in.Digests = []SupportedDigest{failed}
	s := BuildStatus(in)

	f, ok := packageClock(s, valkeyRepo, returned, zlib)
	if !ok {
		t.Fatalf("no row for %s on %s in %+v", returned, zlib, s.Findings)
	}
	if f.Status != "undecided" {
		t.Errorf("a finding published fixed that the failed digest's report carries again reads undecided, not %q; got %+v", f.Status, f)
	}
	if f.FirstSeen != "2026-11-20T00:00:00Z" || f.AgeDays == nil || *f.AgeDays != 16 {
		t.Errorf("its first seen is the earlier of the published 2026-11-20 and today's report, age 16 days; got %+v", f)
	}
	if f.Decision != "" || f.Decided != "" || f.Fixed != "" || f.Attested != nil || f.DaysToDecision != nil || f.DaysToFix != nil {
		t.Errorf("it has no decided date, no fix date and no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}

	k := clock(t, s, valkeyRepo, kept)
	if k.Status != "decided" || k.Decision != "not_affected" || k.FirstSeen != "2026-11-15T00:00:00Z" ||
		k.Decided != "2026-11-18T00:00:00Z" || k.Fixed != "" || k.Attestation != "" || !reflect.DeepEqual(k.Attested, keptAttested) {
		t.Errorf("a finding on the same failed digest whose previous row is not fixed keeps that row unchanged: decided (not_affected), first seen 2026-11-15, decided 2026-11-18, attested %+v, no mark; got %+v (attested %+v)", keptAttested, k, k.Attested)
	}

	if ag := s.Aggregates; ag.Undecided != 1 || ag.Decided != 1 || ag.Fixed != 0 || ag.MedianDaysToFix != nil {
		t.Errorf("the aggregates count the returned finding undecided and none fixed: undecided 1, decided 1, fixed 0, no median days to fix; got %+v", ag)
	}
	p := BuildPage(s, []Definition{{Name: "valkey", Active: true, Repository: valkeyRepo, Tags: []string{"9-alpine3.23-compat"}}}, nil)
	if c := p.Cards[0]; c.Undecided != 1 || c.Fixed != 0 {
		t.Errorf("valkey's card counts the returned finding among the undecided, not the fixed: undecided 1, fixed 0; got undecided %d, fixed %d", c.Undecided, c.Fixed)
	}
}

// -----------------------------------------------------------------------------
// PR D, Req 6.64: last known clocks for a digest not scanned completely
// -----------------------------------------------------------------------------

// The digest of the spec's example (PR D item 22): grafana@sha256:9f8e...,
// built for linux/amd64 and linux/arm64, whose arm64 scan failed today, so
// the re-attestation skipped it.
const (
	skippedGrafanaIdx   = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
	skippedGrafanaAmd64 = "sha256:e5bab32e4d4bdfed5fb310e9f5944c5199c093a33163cc67d1d4b13cc0134d76"
	skippedGrafanaArm64 = "sha256:b38448ee2ee515828df30ef26f1401a6ce78bd7cb01cef74b862fb5074c1b715"
)

// skippedGrafana is that digest as the status is given it: the record's word
// for a skipped digest, no document, and the amd64 report alone, its arm64
// report missing.
func skippedGrafana(word string, amd64 TrivyReport) SupportedDigest {
	amd64.ArtifactName = grafanaRepo + "@" + skippedGrafanaAmd64
	return SupportedDigest{Repository: grafanaRepo, Digest: skippedGrafanaIdx, Tags: []string{"13.1.2-alpine3.23"},
		Manifests: []string{skippedGrafanaAmd64, skippedGrafanaArm64}, Platforms: []string{"linux/amd64", "linux/arm64"},
		Reports: []TrivyReport{amd64}, Attestation: word}
}

// A finding carried only by a digest the re-attestation skipped keeps its
// previous row (PR D item 22, Req 6.64 as amended 2026-12-06): status,
// decision, first seen, decided date and the attested decision, as the last
// published status had them, whichever of the record's three words for a
// skipped digest it carries. It gets no "attestation" mark, that of a row
// read from a report alone; since when and why it is held is marked apart
// from it (Req 6.64 as amended 2026-12-11). The skipped digest has no
// document that day; its remaining report is no reason to read the
// finding undecided. The status counts it decided, not undecided and not
// over its ceiling. Example: grafana@sha256:9f8e... misses its arm64 report
// on 2026-12-06; its amd64 report carries CVE-2026-32001, a HIGH first seen
// 2026-11-02 and decided not_affected 2026-11-05 in the published status.
func TestBuildStatus_SkippedDigestKeepsTheLastKnownClocks(t *testing.T) {
	const cve = "CVE-2026-32001"
	attested := &AttestedDecision{Status: "not_affected", Justification: "vulnerable_code_not_in_execute_path",
		Statement: "the vulnerable function is not called", Summary: "not_affected, vulnerable code not in execute path"}
	for _, word := range []string{
		"attested earlier, not re-checked today",
		"not attested",
		"not re-checked, attestation unknown",
	} {
		t.Run(word, func(t *testing.T) {
			in := policyInputs("2026-12-06")
			in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH", Digests: []string{skippedGrafanaIdx},
				Status: "decided", Decision: "not_affected", FirstSeen: "2026-11-02T00:00:00Z", Decided: "2026-11-05T00:00:00Z",
				Attested: attested, DaysToDecision: days(3)})
			in.Digests = []SupportedDigest{skippedGrafana(word, present("2026-12-06T06:00:00Z", nil, []TrivyVuln{high(cve)}))}
			s := BuildStatus(in)

			f := clock(t, s, grafanaRepo, cve)
			if f.Status != "decided" || f.Decision != "not_affected" || f.FirstSeen != "2026-11-02T00:00:00Z" || f.Decided != "2026-11-05T00:00:00Z" {
				t.Errorf("a finding only on a skipped digest keeps its previous row: decided (not_affected), first seen 2026-11-02, decided 2026-11-05; got %+v", f)
			}
			if !reflect.DeepEqual(f.Attested, attested) {
				t.Errorf("a finding only on a skipped digest keeps its previous attested decision %+v; got %+v", attested, f.Attested)
			}
			if f.Fixed != "" || f.AgeDays != nil {
				t.Errorf("the kept row is neither fixed nor aged as undecided; got %+v", f)
			}
			if got, has := rowJSON(t, f)["attestation"]; has {
				t.Errorf("the kept row carries no attestation mark; got %v", got)
			}
			if ag := s.Aggregates; ag.Decided != 1 || ag.Undecided != 0 || ag.OverCeiling != 0 {
				t.Errorf("the status counts the kept row decided, none undecided and none over ceiling; got %+v", ag)
			}
		})
	}
}

// A held row names the digest carrying the finding today, not the digest
// its published row named (PR D item 22, Req 6.64; review of PR D, finding
// 1): the page places a row on a card by its digests, so a held row naming
// no digest would be drawn on every card of its repository, and one naming
// yesterday's digest on none. Example: the published status names
// grafana@sha256:8377... for CVE-2026-32071, decided not_affected; on
// 2026-12-06 the finding is carried by grafana@sha256:9f8e... alone, skipped
// for its missing arm64 report. The row keeps its decision and names
// grafana@sha256:9f8e....
func TestBuildStatus_HeldRowNamesTheSkippedDigestCarryingItToday(t *testing.T) {
	const cve = "CVE-2026-32071"
	in := policyInputs("2026-12-06")
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH", Digests: []string{grafanaIdx},
		Status: "decided", Decision: "not_affected", FirstSeen: "2026-11-02T00:00:00Z", Decided: "2026-11-05T00:00:00Z", DaysToDecision: days(3)})
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:00:00Z", nil, []TrivyVuln{high(cve)}))}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "decided" || f.Decision != "not_affected" || f.FirstSeen != "2026-11-02T00:00:00Z" {
		t.Errorf("the row is held as published: decided (not_affected), first seen 2026-11-02; got %+v", f)
	}
	if want := []string{skippedGrafanaIdx}; !reflect.DeepEqual(f.Digests, want) {
		t.Errorf("the held row names the skipped digest carrying it today, %v, neither the published %s nor none; got %v", want, grafanaIdx, f.Digests)
	}
}

// A finding new on a skipped digest, with no previous row, has no attested
// statement read today (PR D item 23, Req 6.64): it is shown undecided from
// the digest's remaining report, first seen at that report's time, its
// severity that report's and its ceiling the policy's for that severity, and
// the row says so in the published JSON, "attestation": "not re-attested today".
// Example: grafana@sha256:9f8e... misses its arm64 report on 2026-12-06; its
// amd64 report of 06:20 carries CVE-2026-32011, which no published row has.
func TestBuildStatus_NewFindingOnASkippedDigestIsUndecidedAndMarked(t *testing.T) {
	const cve = "CVE-2026-32011"
	in := policyInputs("2026-12-06")
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:20:00Z", []TrivyVuln{high(cve)}, nil))}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" || f.Attested != nil {
		t.Errorf("a finding new on a skipped digest is undecided, with no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if f.FirstSeen != "2026-12-06T06:20:00Z" || f.AgeDays == nil || *f.AgeDays != 0 {
		t.Errorf("its first seen is the amd64 report's time, 2026-12-06T06:20:00Z, age 0; got %+v", f)
	}
	if f.Severity != "HIGH" || f.CeilingDays == nil || *f.CeilingDays != 90 {
		t.Errorf("its severity is the amd64 report's HIGH and its ceiling the policy's 90 days for HIGH; got severity %q, ceiling %s", f.Severity, intOrNA(f.CeilingDays))
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}
}

// A finding last published fixed that a skipped digest's report carries
// again is not kept fixed (PR D item 23, Req 6.64 as amended 2026-12-06,
// with 6.63's exception for a returned fix): it is shown undecided, marked
// "not re-attested today", first seen the published one, with no decided
// date, no fix date and no attested decision; the status and grafana's card
// count it undecided, not fixed. Example: grafana@sha256:9f8e... misses its
// arm64 report on 2026-12-06; its amd64 report carries CVE-2026-32021 (zlib,
// HIGH) again, first seen 2026-11-20, decided 2026-11-22 and fixed
// 2026-12-02 in the published status.
func TestBuildStatus_FixedFindingBackOnASkippedDigestIsUndecidedAndMarked(t *testing.T) {
	const (
		cve  = "CVE-2026-32021"
		zlib = "pkg:apk/alpine/zlib"
	)
	in := policyInputs("2026-12-06")
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Package: zlib, Severity: "HIGH",
		Status: "fixed", Decision: "affected", FirstSeen: "2026-11-20T00:00:00Z", Decided: "2026-11-22T00:00:00Z", Fixed: "2026-12-02",
		Attested: &AttestedDecision{Status: "affected", Treatment: "update",
			Statement: "update: zlib 1.3.1-r2 removes it", Summary: "affected, update"},
		DaysToDecision: days(2), DaysToFix: days(12)})
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:20:00Z",
		[]TrivyVuln{highOn(cve, zlib+"@1.3.1-r2?arch=x86_64&distro=3.23")}, nil))}
	s := BuildStatus(in)

	f, ok := packageClock(s, grafanaRepo, cve, zlib)
	if !ok {
		t.Fatalf("no row for %s on %s in %+v", cve, zlib, s.Findings)
	}
	if f.Status != "undecided" {
		t.Errorf("a finding published fixed that the skipped digest's report carries again reads undecided, not %q; got %+v", f.Status, f)
	}
	if f.FirstSeen != "2026-11-20T00:00:00Z" || f.AgeDays == nil || *f.AgeDays != 16 {
		t.Errorf("its first seen is the published 2026-11-20, age 16 days; got %+v", f)
	}
	if f.Decision != "" || f.Decided != "" || f.Fixed != "" || f.Attested != nil || f.DaysToDecision != nil || f.DaysToFix != nil {
		t.Errorf("it has no decided date, no fix date and no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}
	if ag := s.Aggregates; ag.Undecided != 1 || ag.Fixed != 0 || ag.MedianDaysToFix != nil {
		t.Errorf("the aggregates count the returned finding undecided and none fixed: undecided 1, fixed 0, no median days to fix; got %+v", ag)
	}
	p := BuildPage(s, []Definition{{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.2-alpine3.23"}}}, nil)
	if c := p.Cards[0]; c.Undecided != 1 || c.Fixed != 0 {
		t.Errorf("grafana's card counts the returned finding among the undecided, not the fixed: undecided 1, fixed 0; got undecided %d, fixed %d", c.Undecided, c.Fixed)
	}
}

// A finding a skipped digest and a re-attested digest of the same repository
// both carry is computed from the re-attested digest's document (PR D item
// 23, Req 6.64): decided as that document says, with no mark. The skipped
// digest, which has no document that day, does not make it undecided.
// Example: grafana@sha256:8377... was re-attested on 2026-12-06 and its
// document decides CVE-2026-32031 not_affected on 2026-11-20;
// grafana@sha256:9f8e..., skipped for its missing arm64 report, carries the
// finding in its amd64 report.
func TestBuildStatus_FindingAlsoOnAReattestedDigestIsComputedFromTheReattestedOne(t *testing.T) {
	const cve = "CVE-2026-32031"
	in := policyInputs("2026-12-06")
	in.Digests = []SupportedDigest{
		skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:20:00Z", []TrivyVuln{high(cve)}, nil)),
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(stmt(cve, "not_affected", "2026-11-20T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-12-06T06:00:00Z", nil, []TrivyVuln{high(cve)})}},
	}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "decided" || f.Decision != "not_affected" || f.Decided != "2026-11-20T00:00:00Z" || f.FirstSeen != "2026-11-20T00:00:00Z" {
		t.Errorf("a finding also on a re-attested digest is decided as its document says (not_affected, first seen and decided 2026-11-20); got %+v", f)
	}
	if f.Attested == nil || f.Attested.Status != "not_affected" {
		t.Errorf("the attested decision is the re-attested digest's not_affected; got %+v", f.Attested)
	}
	if got, has := rowJSON(t, f)["attestation"]; has {
		t.Errorf("a row computed from a re-attested digest carries no attestation mark; got %v", got)
	}
}

// A repository with a skipped digest writes no fix date that day (PR D item
// 23, Req 6.64; Req 6.46): a previous grafana row whose finding is in no
// report today stays as it was, not fixed, while a valkey row absent from
// its completely scanned, re-attested repository turns fixed as before.
// Example: grafana@sha256:9f8e... misses its arm64 report on 2026-12-06;
// CVE-2026-32041, decided not_affected since 2026-11-12, is not in its amd64
// report; nothing in grafana turns fixed on 2026-12-06.
func TestBuildStatus_SkippedDigestWritesNoFixDateInItsRepository(t *testing.T) {
	const (
		absentG = "CVE-2026-32041" // grafana, previous row, in no report today
		absentV = "CVE-2026-32042" // valkey, previous row, in no report today
	)
	in := policyInputs("2026-12-06")
	in.Previous = previousWith(
		FindingClock{Repository: grafanaRepo, ID: absentG, Severity: "HIGH", Digests: []string{skippedGrafanaIdx},
			Status: "decided", Decision: "not_affected", FirstSeen: "2026-11-10T00:00:00Z", Decided: "2026-11-12T00:00:00Z", DaysToDecision: days(2)},
		FindingClock{Repository: valkeyRepo, ID: absentV, Severity: "HIGH", Digests: []string{valkeyIdx},
			Status: "undecided", FirstSeen: "2026-11-10T00:00:00Z"},
	)
	in.Digests = []SupportedDigest{
		skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:20:00Z", nil, nil)),
		{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(), Attestation: "attested",
			Reports: []TrivyReport{present("2026-12-06T06:00:00Z", nil, nil)}},
	}
	s := BuildStatus(in)

	if g := clock(t, s, grafanaRepo, absentG); g.Status != "decided" || g.Decision != "not_affected" || g.Fixed != "" ||
		g.FirstSeen != "2026-11-10T00:00:00Z" || g.Decided != "2026-11-12T00:00:00Z" {
		t.Errorf("a repository with a skipped digest writes no fix date that day: the grafana row absent today stays decided (not_affected), first seen 2026-11-10, decided 2026-11-12; got %+v", g)
	}
	for _, r := range s.Findings {
		if r.Repository == grafanaRepo && r.Fixed == "2026-12-06" {
			t.Errorf("nothing in grafana turns fixed on the day a grafana digest is skipped; got %+v", r)
		}
	}
	if v := clock(t, s, valkeyRepo, absentV); v.Status != "fixed" || v.Fixed != "2026-12-06" {
		t.Errorf("a repository without a skipped digest still writes its fix date: the valkey row absent today is fixed today; got %+v", v)
	}
}

// A row carried only by a skipped digest keeps the published severity and
// KEV (PR D item 23, Req 6.64): the severity is the published row's whatever
// today's report rates it, and the row is a KEV finding when the published
// row or today's KEV catalogue says so. Example: grafana@sha256:9f8e...
// misses its arm64 report on 2026-12-06; its amd64 report rates
// CVE-2026-32051 CRITICAL, published HIGH, and the row stays HIGH;
// CVE-2026-32052 was KEV in the published row and is not in today's
// catalogue, CVE-2026-32053 is in today's catalogue only: both rows are KEV.
func TestBuildStatus_RowOnlyOnASkippedDigestKeepsThePublishedSeverityAndKEV(t *testing.T) {
	const (
		rerated   = "CVE-2026-32051" // HIGH in the published row, CRITICAL in today's report
		kevBefore = "CVE-2026-32052" // KEV in the published row only
		kevToday  = "CVE-2026-32053" // KEV in today's catalogue only
	)
	row := func(cve string, kev bool) FindingClock {
		return FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH", KEV: kev, Digests: []string{skippedGrafanaIdx},
			Status: "undecided", FirstSeen: "2026-11-02T00:00:00Z"}
	}
	in := policyInputs("2026-12-06")
	in.KEV = map[string]bool{kevToday: true}
	in.Previous = previousWith(row(rerated, false), row(kevBefore, true), row(kevToday, false))
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today",
		present("2026-12-06T06:20:00Z", []TrivyVuln{critical(rerated), high(kevBefore), high(kevToday)}, nil))}
	s := BuildStatus(in)

	if f := clock(t, s, grafanaRepo, rerated); f.Severity != "HIGH" {
		t.Errorf("%s keeps the published row's severity HIGH, not today's CRITICAL; got %q", rerated, f.Severity)
	}
	if f := clock(t, s, grafanaRepo, kevBefore); !f.KEV {
		t.Errorf("%s was KEV in the published row: the held row is KEV; got %+v", kevBefore, f)
	}
	if f := clock(t, s, grafanaRepo, kevToday); !f.KEV {
		t.Errorf("%s is in today's KEV catalogue: the held row is KEV; got %+v", kevToday, f)
	}
}

// A published row that carries the mark keeps it on a skipped day (PR D item
// 23, Req 6.64): the row is held as it was published, mark included, while
// its only digest is still not re-checked. Example: grafana@sha256:9f8e...
// missed its arm64 report on 2026-12-05 too, and CVE-2026-32061, new on it
// that day, was published undecided, first seen 2026-12-05T06:20:00Z,
// marked "not re-attested today"; on 2026-12-06 the digest is skipped again
// and its amd64 report still carries the finding.
func TestBuildStatus_MarkedRowKeepsItsMarkOnASkippedDay(t *testing.T) {
	const cve = "CVE-2026-32061"
	in := policyInputs("2026-12-06")
	in.Previous = previousWith(FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH", Digests: []string{skippedGrafanaIdx},
		Status: "undecided", FirstSeen: "2026-12-05T06:20:00Z", Attestation: "not re-attested today", AgeDays: days(0), CeilingDays: days(90)})
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today", present("2026-12-06T06:20:00Z", []TrivyVuln{high(cve)}, nil))}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "undecided" || f.FirstSeen != "2026-12-05T06:20:00Z" || f.Decision != "" || f.Decided != "" || f.Attested != nil {
		t.Errorf("the row is held as published: undecided, first seen 2026-12-05T06:20:00Z, no decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row keeps \"attestation\": \"not re-attested today\" on a day its only digest is skipped again; got %v", got)
	}
}

// A published row marked "not re-attested today" whose finding is in no
// report today is carried forward as it was published, the mark included,
// while its repository is not looked at completely (Req 6.64, with 6.63's
// "last published clocks"; review of PR D, finding 2): the row stays
// undecided, keeps its first seen, is not fixed and keeps the mark, as a
// marked row a report of that day still carries does. Day 1's row is new on
// the skipped digest and marked; on day 2 the digest is skipped again, its
// remaining report no longer lists the finding, and the row is carried from
// day 1's published status, read back from the issue body's JSON as the next
// run reads it. Example: grafana@sha256:9f8e... misses its arm64 report on
// 2026-12-08 and again on 2026-12-09; CVE-2026-99001 is new in its amd64
// report on day 1 and no longer in it on day 2.
func TestBuildStatus_MarkedRowInNoReportKeepsItsMarkWhileItsDigestIsStillSkipped(t *testing.T) {
	const cve = "CVE-2026-99001"
	// publish renders the body and reads back the data the next run is given
	publish := func(s StatusData) StatusData {
		t.Helper()
		raw, ok := ExtractFencedJSON(RenderStatusIssue(s))
		if !ok {
			t.Fatalf("no fenced json block in:\n%s", RenderStatusIssue(s))
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("the data does not parse back: %v", err)
		}
		return back
	}

	// 2026-12-08: new on the skipped digest, no previous row
	in := policyInputs("2026-12-08")
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today",
		present("2026-12-08T06:20:00Z", []TrivyVuln{high(cve)}, nil))}
	dec8 := publish(BuildStatus(in))
	first := clock(t, dec8, grafanaRepo, cve)
	if first.Status != "undecided" || first.FirstSeen != "2026-12-08T06:20:00Z" || first.Attestation != "not re-attested today" {
		t.Fatalf("day 1: the new finding is undecided, first seen 2026-12-08T06:20:00Z, marked \"not re-attested today\" in the published data; got %+v", first)
	}

	// 2026-12-09: the same digest is skipped again; its amd64 report no
	// longer carries the finding, so no report of the day does
	in = policyInputs("2026-12-09")
	in.Previous = &dec8
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today",
		present("2026-12-09T06:20:00Z", nil, nil))}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.Status != "undecided" || f.FirstSeen != "2026-12-08T06:20:00Z" || f.Fixed != "" || f.DaysToFix != nil {
		t.Errorf("day 2: the row is carried forward as published: undecided, first seen 2026-12-08T06:20:00Z, not fixed; got %+v", f)
	}
	if f.Decision != "" || f.Decided != "" || f.Attested != nil {
		t.Errorf("day 2: the row stays without a decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("day 2: the row keeps \"attestation\": \"not re-attested today\" while its repository is not looked at completely and no report carries the finding; got %v", got)
	}
}

// A finding last published fixed that a skipped digest's report carries
// again on a month's first run reads the published first seen too (Req 6.63
// and 6.64 as amended 2026-12-06, "its first seen the earlier of the
// published one and that report's"; review of PR D, finding 3): the rollover
// leaves December's fixed rows in December's issue, but a finding that comes
// back that very day on a digest not trusted today is shown undecided,
// marked "not re-attested today", first seen as December published it, its
// age and over-ceiling flag counted from that date, as on any other day. A
// fixed finding that does not come back still has no row in the new month.
// Example: grafana@sha256:9f8e... misses its arm64 report on 2027-01-01, the
// first run of January; CVE-2026-100354 (CRITICAL), first seen 2026-10-16
// and fixed 2026-12-09 in December's status, is in its amd64 report again:
// first seen 2026-10-16, age 77 days, over its 30-day ceiling.
// CVE-2026-100355, fixed 2026-12-12 in December, is in no report and has no
// row in January.
func TestBuildStatus_FixedFindingBackOnASkippedDigestOnTheRolloverKeepsThePublishedFirstSeen(t *testing.T) {
	const (
		returned = "CVE-2026-100354" // fixed in December, in the amd64 report again on 2027-01-01
		gone     = "CVE-2026-100355" // fixed in December, in no report on 2027-01-01
	)
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 500
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", Findings: []FindingClock{
		{Repository: grafanaRepo, ID: returned, Severity: "CRITICAL", Digests: []string{skippedGrafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-10-16T00:00:00Z", Decided: "2026-10-20T00:00:00Z", Fixed: "2026-12-09",
			Attested:       &AttestedDecision{Status: "affected", Treatment: "update", Statement: "update: grafana 13.1.2 removes it", Summary: "affected, update"},
			DaysToDecision: days(4), DaysToFix: days(54)},
		{Repository: grafanaRepo, ID: gone, Severity: "HIGH", Digests: []string{skippedGrafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-11-01T00:00:00Z", Decided: "2026-11-03T00:00:00Z", Fixed: "2026-12-12",
			DaysToDecision: days(2), DaysToFix: days(41)},
	}}
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today",
		present("2027-01-01T06:20:00Z", []TrivyVuln{critical(returned)}, nil))}
	s := BuildStatus(in)

	f, ok := packageClock(s, grafanaRepo, returned, "")
	if !ok {
		t.Fatalf("no row for %s in %+v", returned, s.Findings)
	}
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" || f.Fixed != "" || f.Attested != nil || f.DaysToFix != nil {
		t.Errorf("a finding published fixed that the skipped digest's report carries again on the rollover day reads undecided, with no decided date, no fix date and no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}
	if f.FirstSeen != "2026-10-16T00:00:00Z" {
		t.Errorf("its first seen is December's published 2026-10-16, not the 2027-01-01T06:20:00Z of today's report; got %q", f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 77 {
		t.Errorf("its age counts from the published first seen: 77 days from 2026-10-16 to 2027-01-01; got %s", intOrNA(f.AgeDays))
	}
	if f.CeilingDays == nil || *f.CeilingDays != 30 || !f.OverCeiling {
		t.Errorf("a CRITICAL 77 days old is over its 30-day ceiling; got ceiling %s, over ceiling %v", intOrNA(f.CeilingDays), f.OverCeiling)
	}
	if ag := s.Aggregates; ag.OverCeiling != 1 {
		t.Errorf("the status counts the returned finding over its ceiling: over ceiling 1; got %+v", ag)
	}

	// the rollover still drops a fixed row whose finding does not come back
	if g, has := packageClock(s, grafanaRepo, gone, ""); has {
		t.Errorf("a row fixed in December whose finding is in no report on 2027-01-01 stays in December's issue; got %+v in January's", g)
	}
	if ag := s.Aggregates; ag.Findings != 1 || ag.Undecided != 1 || ag.Fixed != 0 {
		t.Errorf("January holds the returned finding alone, undecided, and no fixed row: findings 1, undecided 1, fixed 0; got %+v", ag)
	}
}

// A finding last published fixed that a re-attested digest carries again on
// a month's first run reads the published first seen too (Req 6.66 as
// amended 2026-12-06, the third review amendment; PR E item 27): the
// rollover leaves the fixed row in December's issue, so the finding has no
// previous row in January, and its digest's document, compiled fresh that
// day, gives a first seen of that day. The row reads the earlier of the two,
// as a first seen never moves later on any other day; it is undecided as the
// document's under_investigation statement says, with no fix date. Example:
// CVE-2026-100354 (HIGH) in grafana, first seen 2026-10-16 and fixed
// 2026-12-09 in December's status, is in the report of the re-attested
// grafana@sha256:8377... again on 2027-01-01, the run that opens "Catalogue
// status 2027-01"; the document's statement for it is of 2027-01-01. The row
// reads first seen 2026-10-16 and 77 days old, not 2027-01-01 and 0 days.
func TestBuildStatus_FixedFindingBackOnAReattestedDigestOnTheRolloverKeepsThePublishedFirstSeen(t *testing.T) {
	const returned = "CVE-2026-100354" // fixed in December, in the re-attested digest's report again on 2027-01-01
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 500
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", Findings: []FindingClock{
		{Repository: grafanaRepo, ID: returned, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-10-16T00:00:00Z", Decided: "2026-10-20T00:00:00Z", Fixed: "2026-12-09",
			Attested:       &AttestedDecision{Status: "affected", Treatment: "update", Statement: "update: grafana 13.1.5 removes it", Summary: "affected, update"},
			DaysToDecision: days(4), DaysToFix: days(54)},
	}}
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(stmt(returned, "under_investigation", "2027-01-01T06:30:00Z")),
			Reports:  []TrivyReport{present("2027-01-01T06:20:00Z", []TrivyVuln{high(returned)}, nil)}},
	}
	s := BuildStatus(in)

	rows := 0
	for _, r := range s.Findings {
		if r.Repository == grafanaRepo && r.ID == returned {
			rows++
		}
	}
	if rows != 1 {
		t.Fatalf("the status holds exactly one row for %s; got %d in %+v", returned, rows, s.Findings)
	}
	f := clock(t, s, grafanaRepo, returned)
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" {
		t.Errorf("the returned finding is undecided, as the document's under_investigation statement says, not fixed; got %+v", f)
	}
	if f.Fixed != "" || f.DaysToFix != nil {
		t.Errorf("the returned finding carries no fix date in January; got fixed %q, days to fix %s", f.Fixed, intOrNA(f.DaysToFix))
	}
	if f.FirstSeen != "2026-10-16T00:00:00Z" {
		t.Errorf("its first seen is December's published 2026-10-16, not the 2027-01-01T06:30:00Z of today's document; got %q", f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 77 {
		t.Errorf("its age counts from the published first seen: 77 days from 2026-10-16 to 2027-01-01; got %s", intOrNA(f.AgeDays))
	}
}

// A finding the previous status shows as fixed in a row without a package,
// a row published before the rows were split per package, that a
// re-attested digest carries again with a purl on a month's first run reads
// the published first seen too (Req 6.66 as amended 2026-12-06, a first
// seen no later than the previous status's; review of PR E, finding 5). On
// any other day the migration from rows per CVE id keeps the clock: the
// published row without a package serves as the previous row of the package
// found today under its id. The rollover leaves the fixed row in December's
// issue and remembers only its first seen, under its key without a package,
// so the row of the package found today must read it from there and not
// start at the day's document. Example: CVE-2026-100356 (HIGH) in grafana,
// published without a package, first seen 2026-10-16 and fixed 2026-12-09
// in December's status, is in the report of the re-attested
// grafana@sha256:8377... again on 2027-01-01, the run that opens "Catalogue
// status 2027-01", with the purl pkg:golang/stdlib@v1.26.4 and in no report
// without a purl; the document's statement for it is of 2027-01-01. The row
// of pkg:golang/stdlib reads first seen 2026-10-16 and 77 days old, not
// 2027-01-01 and 0 days.
func TestBuildStatus_FixedRowWithoutAPackageBackWithOneOnTheRolloverKeepsThePublishedFirstSeen(t *testing.T) {
	const returned = "CVE-2026-100356" // fixed in December in a row without a package, in the re-attested digest's report with a purl on 2027-01-01
	const stdlib = "pkg:golang/stdlib"
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 500
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", Findings: []FindingClock{
		{Repository: grafanaRepo, ID: returned, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-10-16T00:00:00Z", Decided: "2026-10-20T00:00:00Z", Fixed: "2026-12-09",
			Attested:       &AttestedDecision{Status: "affected", Treatment: "update", Statement: "update: grafana 13.1.5 removes it", Summary: "affected, update"},
			DaysToDecision: days(4), DaysToFix: days(54)},
	}}
	open := stmt(returned, "under_investigation", "2027-01-01T06:30:00Z")
	open.Products[0].Subcomponents = []VEXSubcomponent{{ID: stdlib + "@v1.26.4"}}
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(open),
			Reports:  []TrivyReport{present("2027-01-01T06:20:00Z", []TrivyVuln{highOn(returned, stdlib+"@v1.26.4")}, nil)}},
	}
	s := BuildStatus(in)

	rows := 0
	for _, r := range s.Findings {
		if r.Repository == grafanaRepo && r.ID == returned {
			rows++
		}
	}
	if rows != 1 {
		t.Fatalf("the status holds exactly one row for %s; got %d in %+v", returned, rows, s.Findings)
	}
	f, ok := packageClock(s, grafanaRepo, returned, stdlib)
	if !ok {
		t.Fatalf("the one row for %s is the row of package %q; got %+v", returned, stdlib, s.Findings)
	}
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" {
		t.Errorf("the returned finding is undecided, as the document's under_investigation statement says, not fixed; got %+v", f)
	}
	if f.Fixed != "" || f.DaysToFix != nil {
		t.Errorf("the returned finding carries no fix date in January; got fixed %q, days to fix %s", f.Fixed, intOrNA(f.DaysToFix))
	}
	if f.FirstSeen != "2026-10-16T00:00:00Z" {
		t.Errorf("its first seen is December's published 2026-10-16 of the row without a package, not the 2027-01-01T06:30:00Z of today's document; got %q", f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 77 {
		t.Errorf("its age counts from the published first seen: 77 days from 2026-10-16 to 2027-01-01; got %s", intOrNA(f.AgeDays))
	}
}

// On a day that is not a month's first run, a finding with no previous row
// that a re-attested digest carries publishes the first seen today's
// evidence gives it, exactly as before PR E, also when that value does not
// parse as a time. PR E added a line that reads the published first seen of
// a fixed row a rollover leaves behind; outside a rollover there is no such
// row and that first seen is empty, so the line must change nothing (review
// of PR E, finding 10). An empty first seen must not take the place of
// today's one only because today's does not parse. No statement names the
// finding here, so its first seen is the report's time, and that time does
// not parse. Example: CVE-2026-100357 (HIGH) in grafana, in no previous
// status, is in the report of the re-attested grafana@sha256:8377... on
// 2026-12-06, a report whose CreatedAt reads "not-a-time", and the
// document names no statement for it. The row reads first seen
// "not-a-time", not "".
func TestBuildStatus_OutsideARolloverAFirstSeenThatDoesNotParseIsLeftAsItWas(t *testing.T) {
	const cve = "CVE-2026-100357" // in no previous status, in the re-attested digest's report on 2026-12-06
	in := policyInputs("2026-12-06")
	in.Rollover = false
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(),
			Reports:  []TrivyReport{present("not-a-time", []TrivyVuln{high(cve)}, nil)}},
	}
	f := clock(t, BuildStatus(in), grafanaRepo, cve)
	if f.FirstSeen != "not-a-time" {
		t.Errorf("outside a rollover the first seen of a finding with no previous row is the report's time as it stands, \"not-a-time\", as before PR E; got %q", f.FirstSeen)
	}
}

// On a month's first run, a finding last published fixed that a re-attested
// digest carries again reads the earlier of the published first seen and
// the first seen today's document gives it, not the published one whenever
// there is one (Req 6.66 as amended 2026-12-06, a first seen no later than
// the previous status's; review of PR E, the mutant run). "No later than"
// is a bound, not a replacement: when the day's document names the finding
// at a time earlier than December's published first seen, that earlier
// time stands, as a first seen never moves later on any other day. Reading
// the published one alone would make the finding look younger than its
// evidence says. Example: CVE-2026-100358 (HIGH) in grafana, first seen
// 2026-10-16 and fixed 2026-12-09 in December's status, is in the report of
// the re-attested grafana@sha256:8377... again on 2027-01-01, the run that
// opens "Catalogue status 2027-01"; the document's statement for it is of
// 2026-10-01. The row reads first seen 2026-10-01, 92 days old and over its
// 90-day ceiling, not 2026-10-16, 77 days old and within it.
func TestBuildStatus_FixedFindingBackOnTheRolloverReadsTodaysFirstSeenWhenItIsEarlier(t *testing.T) {
	const returned = "CVE-2026-100358" // fixed in December, in the re-attested digest's report again on 2027-01-01, its statement of 2026-10-01
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 500
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", Findings: []FindingClock{
		{Repository: grafanaRepo, ID: returned, Severity: "HIGH", Digests: []string{grafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-10-16T00:00:00Z", Decided: "2026-10-20T00:00:00Z", Fixed: "2026-12-09",
			Attested:       &AttestedDecision{Status: "affected", Treatment: "update", Statement: "update: grafana 13.1.5 removes it", Summary: "affected, update"},
			DaysToDecision: days(4), DaysToFix: days(54)},
	}}
	in.Digests = []SupportedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(stmt(returned, "under_investigation", "2026-10-01T00:00:00Z")),
			Reports:  []TrivyReport{present("2027-01-01T06:20:00Z", []TrivyVuln{high(returned)}, nil)}},
	}
	f := clock(t, BuildStatus(in), grafanaRepo, returned)
	if f.Status != "undecided" || f.Fixed != "" {
		t.Errorf("the returned finding is undecided, as the document's under_investigation statement says, with no fix date; got %+v", f)
	}
	if f.FirstSeen != "2026-10-01T00:00:00Z" {
		t.Errorf("its first seen is the earlier of the two, today's document's 2026-10-01, not December's published 2026-10-16; got %q", f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 92 {
		t.Errorf("its age counts from the earlier first seen: 92 days from 2026-10-01 to 2027-01-01; got %s", intOrNA(f.AgeDays))
	}
	if f.CeilingDays == nil || *f.CeilingDays != 90 || !f.OverCeiling {
		t.Errorf("a HIGH 92 days old is over its 90-day ceiling; got ceiling %s, over ceiling %v", intOrNA(f.CeilingDays), f.OverCeiling)
	}
}

// A finding the previous status shows as fixed in a row without a package,
// a row published before the rows were split per package, that a skipped
// digest's report carries again with a purl on a month's first run reads
// the published first seen too (Req 6.64 and 6.66 as amended 2026-12-06;
// review of PR E, finding 5 and the mutant run). The row of a finding only
// digests not trusted today carry reads the published first seen from the
// same place as the row of a re-attested digest: the fixed row under its
// own key or, under the migration from rows per CVE id, the fixed row
// without a package. Read under the package's own key alone it finds
// nothing here, and the clock would start at today's report. Example:
// CVE-2026-100359 (HIGH) in grafana, published without a package, first
// seen 2026-10-16 and fixed 2026-12-09 in December's status, is in the
// amd64 report of grafana@sha256:9f8e... on 2027-01-01, the first run of
// January, with the purl pkg:golang/stdlib@v1.26.4 and in no report without
// a purl; the digest misses its arm64 report, so the re-attestation skipped
// it. The row of pkg:golang/stdlib is undecided, marked "not re-attested
// today", and reads first seen 2026-10-16 and 77 days old, not
// 2027-01-01T06:20:00Z and 0 days.
func TestBuildStatus_FixedRowWithoutAPackageBackWithOneOnASkippedDigestOnTheRolloverKeepsThePublishedFirstSeen(t *testing.T) {
	const returned = "CVE-2026-100359" // fixed in December in a row without a package, in the skipped digest's report with a purl on 2027-01-01
	const stdlib = "pkg:golang/stdlib"
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 500
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", Findings: []FindingClock{
		{Repository: grafanaRepo, ID: returned, Severity: "HIGH", Digests: []string{skippedGrafanaIdx},
			Status: "fixed", Decision: "affected", FirstSeen: "2026-10-16T00:00:00Z", Decided: "2026-10-20T00:00:00Z", Fixed: "2026-12-09",
			Attested:       &AttestedDecision{Status: "affected", Treatment: "update", Statement: "update: grafana 13.1.2 removes it", Summary: "affected, update"},
			DaysToDecision: days(4), DaysToFix: days(54)},
	}}
	in.Digests = []SupportedDigest{skippedGrafana("attested earlier, not re-checked today",
		present("2027-01-01T06:20:00Z", []TrivyVuln{highOn(returned, stdlib+"@v1.26.4")}, nil))}
	s := BuildStatus(in)

	rows := 0
	for _, r := range s.Findings {
		if r.Repository == grafanaRepo && r.ID == returned {
			rows++
		}
	}
	if rows != 1 {
		t.Fatalf("the status holds exactly one row for %s; got %d in %+v", returned, rows, s.Findings)
	}
	f, ok := packageClock(s, grafanaRepo, returned, stdlib)
	if !ok {
		t.Fatalf("the one row for %s is the row of package %q; got %+v", returned, stdlib, s.Findings)
	}
	if f.Status != "undecided" || f.Decision != "" || f.Decided != "" || f.Fixed != "" || f.Attested != nil {
		t.Errorf("the returned finding on the skipped digest reads undecided, with no decided date, no fix date and no attested decision; got %+v (attested %+v)", f, f.Attested)
	}
	if got := rowJSON(t, f)["attestation"]; got != "not re-attested today" {
		t.Errorf("the row is marked \"attestation\": \"not re-attested today\" in the JSON; got %v", got)
	}
	if f.FirstSeen != "2026-10-16T00:00:00Z" {
		t.Errorf("its first seen is December's published 2026-10-16 of the row without a package, not the 2027-01-01T06:20:00Z of today's report; got %q", f.FirstSeen)
	}
	if f.AgeDays == nil || *f.AgeDays != 77 {
		t.Errorf("its age counts from the published first seen: 77 days from 2026-10-16 to 2027-01-01; got %s", intOrNA(f.AgeDays))
	}
}

// -----------------------------------------------------------------------------
// Req 6.68: a removed repository's rows read removed and leave the numbers
// -----------------------------------------------------------------------------

// A finding of a repository the policy file's removed list names and no
// current definition publishes to reads removed and is counted nowhere (Req
// 6.68, added 2026-12-06; PR G item 36). Nothing scans such a repository, so
// its open rows can never read fixed, and no definition is left to decide
// them; carried forward as open, they one day count as over their ceiling. A
// previous row of a repository in StatusInputs.Removed that no digest carries
// today and that is not fixed reads status "removed", keeps its first seen,
// decision, decision time and attested decision as published, has no age and
// no ceiling, and is counted in none of the aggregates: not in the findings,
// the undecided, the over ceiling, the decided, the oldest or the medians. A
// fixed row of that repository stays fixed and is counted as fixed. Example:
// drill-app, on the removed list since 2026-11-08, has CVE-2025-30204 (HIGH,
// golang-jwt) undecided since 2026-10-18 under a ceiling of 90 days. On
// 2027-01-20, an ordinary day of January, its row reads removed and the status
// counts none over ceiling, where without the removed list the row reads
// undecided, 94 days old, and the status counts 1. drill-app's CVE-2025-22869,
// decided not_affected on 2026-10-25, reads removed with that decision; its
// CVE-2025-22871, fixed on 2026-11-02, stays fixed. grafana's two findings of
// the day are counted as before.
func TestBuildStatus_ARemovedRepositorysOpenRowsReadRemovedAndLeaveTheNumbers(t *testing.T) {
	const (
		drill    = "ghcr.io/mm-weber/dhc/drill-app" // on the removed list since 2026-11-08, no definition publishes to it
		drillIdx = "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a"

		jwtOpen       = "CVE-2025-30204" // HIGH, undecided since 2026-10-18
		cryptoDecided = "CVE-2025-22869" // HIGH, decided not_affected on 2026-10-25
		stdlibFixed   = "CVE-2025-22871" // CRITICAL, fixed on 2026-11-02
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"
		xcrypto       = "pkg:golang/golang.org/x/crypto"
		stdlib        = "pkg:golang/stdlib"

		grafanaOpen    = "CVE-2026-100360" // in grafana's report today, under investigation since 2027-01-10
		grafanaDecided = "CVE-2026-100361" // in grafana's report today, affected, decided 2027-01-08
	)
	underInvestigation := func() *AttestedDecision {
		return &AttestedDecision{Status: "under_investigation", Summary: "undecided, awaiting a triage decision"}
	}
	notAffected := func() *AttestedDecision {
		return &AttestedDecision{Status: "not_affected", Justification: "vulnerable_code_not_in_execute_path",
			Statement: "drill-app runs no SSH server", Summary: "not_affected, vulnerable code not in execute path"}
	}
	// the status published on 2027-01-19
	previous := func() *StatusData {
		return &StatusData{SchemaVersion: 1, GeneratedAt: "2027-01-19T06:00:00Z", Month: "2027-01", PreviousIssue: 500, Findings: []FindingClock{
			{Repository: drill, ID: jwtOpen, Package: jwt, Severity: "HIGH", Digests: []string{drillIdx},
				Status: "undecided", FirstSeen: "2026-10-18T00:00:00Z", Attested: underInvestigation(),
				AgeDays: days(93), CeilingDays: days(90), OverCeiling: true},
			{Repository: drill, ID: cryptoDecided, Package: xcrypto, Severity: "HIGH", Digests: []string{drillIdx},
				Status: "decided", Decision: "not_affected", FirstSeen: "2026-10-18T00:00:00Z", Decided: "2026-10-25T00:00:00Z",
				Attested: notAffected(), DaysToDecision: days(7)},
			{Repository: drill, ID: stdlibFixed, Package: stdlib, Severity: "CRITICAL",
				Status: "fixed", FirstSeen: "2026-10-18T00:00:00Z", Fixed: "2026-11-02", DaysToFix: days(15)},
			{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx},
				Status: "undecided", FirstSeen: "2027-01-10T00:00:00Z", AgeDays: days(9), CeilingDays: days(90)},
			{Repository: grafanaRepo, ID: grafanaDecided, Severity: "HIGH", Digests: []string{grafanaIdx},
				Status: "decided", Decision: "affected", FirstSeen: "2027-01-05T00:00:00Z", Decided: "2027-01-08T00:00:00Z", DaysToDecision: days(3)},
		}}
	}
	build := func(removed map[string]bool) StatusData {
		in := policyInputs("2027-01-20")
		in.Month = "2027-01"
		in.Previous = previous()
		in.Removed = removed
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(
				stmt(grafanaOpen, "under_investigation", "2027-01-10T00:00:00Z"),
				affected(grafanaDecided, "2027-01-05T00:00:00Z", "2027-01-08T00:00:00Z")),
			Reports: []TrivyReport{present("2027-01-20T06:20:00Z", []TrivyVuln{high(grafanaOpen)}, []TrivyVuln{high(grafanaDecided)})}}}
		return BuildStatus(in)
	}
	row := func(s StatusData, cve, pkg string) FindingClock {
		t.Helper()
		f, ok := packageClock(s, drill, cve, pkg)
		if !ok {
			t.Fatalf("drill-app's row of %s on %s is in the status; got %+v", cve, pkg, s.Findings)
		}
		return f
	}

	s := build(map[string]bool{drill: true})
	open := row(s, jwtOpen, jwt)
	if open.Status != "removed" || open.Severity != "HIGH" || open.FirstSeen != "2026-10-18T00:00:00Z" || open.Decision != "" || open.Decided != "" || open.Fixed != "" {
		t.Errorf("drill-app's undecided %s reads removed, HIGH, first seen 2026-10-18 as published, with no decision and no fix date; got %+v", jwtOpen, open)
	}
	if !reflect.DeepEqual(open.Attested, underInvestigation()) {
		t.Errorf("the removed %s keeps its attested decision as published; got %+v", jwtOpen, open.Attested)
	}
	if open.AgeDays != nil || open.CeilingDays != nil || open.OverCeiling {
		t.Errorf("the removed %s has no age and no ceiling and is not over it; got age %s, ceiling %s, over ceiling %v", jwtOpen, intOrNA(open.AgeDays), intOrNA(open.CeilingDays), open.OverCeiling)
	}
	decided := row(s, cryptoDecided, xcrypto)
	if decided.Status != "removed" || decided.Decision != "not_affected" || decided.FirstSeen != "2026-10-18T00:00:00Z" || decided.Decided != "2026-10-25T00:00:00Z" || decided.Fixed != "" {
		t.Errorf("drill-app's decided %s reads removed with its published decision not_affected, first seen 2026-10-18 and decided 2026-10-25; got %+v", cryptoDecided, decided)
	}
	if !reflect.DeepEqual(decided.Attested, notAffected()) {
		t.Errorf("the removed %s keeps its attested decision as published; got %+v", cryptoDecided, decided.Attested)
	}
	if decided.AgeDays != nil || decided.CeilingDays != nil || decided.OverCeiling {
		t.Errorf("the removed %s has no age and no ceiling and is not over it; got age %s, ceiling %s, over ceiling %v", cryptoDecided, intOrNA(decided.AgeDays), intOrNA(decided.CeilingDays), decided.OverCeiling)
	}
	if fixed := row(s, stdlibFixed, stdlib); fixed.Status != "fixed" || fixed.Fixed != "2026-11-02" || fixed.DaysToFix == nil || *fixed.DaysToFix != 15 {
		t.Errorf("drill-app's fixed %s stays fixed on 2026-11-02, 15 days after first seen; got %+v", stdlibFixed, fixed)
	}
	ag := s.Aggregates
	if ag.Findings != 3 || ag.Undecided != 1 || ag.OverCeiling != 0 || ag.Decided != 1 || ag.Fixed != 1 {
		t.Errorf("counts: grafana's two rows and drill-app's fixed one, 3 findings, 1 undecided, 0 over ceiling, 1 decided, 1 fixed; the two removed rows count nowhere; got %+v", ag)
	}
	if ag.OldestUndecidedDays == nil || *ag.OldestUndecidedDays != 10 {
		t.Errorf("oldest undecided: grafana's 10 days, not drill-app's 94; got %s", intOrNA(ag.OldestUndecidedDays))
	}
	if ag.MedianDaysToDecision == nil || *ag.MedianDaysToDecision != 3 {
		t.Errorf("median days to decision: grafana's 3 alone, not the median 5 of 3 and drill-app's 7; got %s", num(ag.MedianDaysToDecision))
	}
	if ag.MedianDaysToFix == nil || *ag.MedianDaysToFix != 15 {
		t.Errorf("median days to fix: drill-app's fixed row counts, 15; got %s", num(ag.MedianDaysToFix))
	}

	// without the removed list, as before: the row is open and over its ceiling
	c := build(nil)
	if u := row(c, jwtOpen, jwt); u.Status != "undecided" || u.AgeDays == nil || *u.AgeDays != 94 || u.CeilingDays == nil || *u.CeilingDays != 90 || !u.OverCeiling {
		t.Errorf("without Removed drill-app's %s reads undecided, 94 days old, over its 90-day ceiling; got %+v", jwtOpen, u)
	}
	if d := row(c, cryptoDecided, xcrypto); d.Status != "decided" || d.Decision != "not_affected" {
		t.Errorf("without Removed drill-app's %s reads decided not_affected; got %+v", cryptoDecided, d)
	}
	if ag := c.Aggregates; ag.Findings != 5 || ag.Undecided != 2 || ag.OverCeiling != 1 || ag.Decided != 2 || ag.Fixed != 1 {
		t.Errorf("without Removed: 5 findings, 2 undecided, 1 over ceiling, 2 decided, 1 fixed; got %+v", ag)
	}
	if ag := c.Aggregates; ag.OldestUndecidedDays == nil || *ag.OldestUndecidedDays != 94 || ag.MedianDaysToDecision == nil || *ag.MedianDaysToDecision != 5 {
		t.Errorf("without Removed: oldest undecided 94 days, median days to decision 5; got %s, %s", intOrNA(ag.OldestUndecidedDays), num(ag.MedianDaysToDecision))
	}
}

// A new month leaves a removed repository's rows behind (Req 6.66 as amended
// 2026-12-06, Req 6.68; PR G item 37). A month's first status carries forward
// only the previous status's findings neither fixed nor shown as removed. On a
// rollover a row the previous status shows as removed is not carried, whether
// or not its repository is in StatusInputs.Removed today, and neither is a row
// of a repository in Removed that the previous status still shows undecided or
// decided, because the removed entry was merged after that status was
// published. Such a row stays in its month's issue, as a fixed row does, and
// the new status has no row of it; the rows of the other repositories are
// carried as before. Example: "Catalogue status 2027-01" opens on 2027-01-01
// from December's status (month 2026-12), which shows drill-app's
// CVE-2025-30204 as removed, first seen 2026-10-18, and its CVE-2025-22869 as
// removed with the decision not_affected; January's status has no row of
// drill-app. smoke-app, put on the removed list on 2026-12-31 after December's
// last status was published, has a HIGH undecided since 2026-11-20 and one
// decided affected on 2026-11-25 in that status; January's status has no row
// of smoke-app either. grafana's HIGH, undecided since 2026-12-10 and in
// today's report, is January's one finding, 22 days old. Without the
// rollover the same inputs keep the four rows, each reading removed.
func TestBuildStatus_ARolloverLeavesARemovedRepositorysRowsBehind(t *testing.T) {
	const (
		drill    = "ghcr.io/mm-weber/dhc/drill-app" // on the removed list since 2026-11-08, no definition publishes to it
		smoke    = "ghcr.io/mm-weber/dhc/smoke-app" // on the removed list since 2026-12-31, after December's last status
		smokeIdx = "sha256:3f1b8d0c6a7e52f94b0d18c7e3a65f2d9c4b7a01e8f36d25c9a40b7e1d58f2c6"

		jwtOpen       = "CVE-2025-30204" // drill-app, HIGH, removed in December, first seen 2026-10-18
		cryptoDecided = "CVE-2025-22869" // drill-app, HIGH, removed in December, decided not_affected on 2026-10-25
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"
		xcrypto       = "pkg:golang/golang.org/x/crypto"
		stdlib        = "pkg:golang/stdlib"

		grafanaOpen  = "CVE-2026-100371" // grafana, HIGH, undecided since 2026-12-10, in today's report
		smokeOpen    = "CVE-2026-100372" // smoke-app, HIGH, undecided in December since 2026-11-20
		smokeDecided = "CVE-2026-100373" // smoke-app, HIGH, decided affected in December on 2026-11-25
	)
	// December's last status, published on 2026-12-31 before smoke-app's removed entry was merged
	december := func() *StatusData {
		return &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", PreviousIssue: 400, Findings: []FindingClock{
			{Repository: drill, ID: cryptoDecided, Package: xcrypto, Severity: "HIGH",
				Status: "removed", Decision: "not_affected", FirstSeen: "2026-10-18T00:00:00Z", Decided: "2026-10-25T00:00:00Z", DaysToDecision: days(7)},
			{Repository: drill, ID: jwtOpen, Package: jwt, Severity: "HIGH",
				Status: "removed", FirstSeen: "2026-10-18T00:00:00Z"},
			{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx},
				Status: "undecided", FirstSeen: "2026-12-10T00:00:00Z", AgeDays: days(21), CeilingDays: days(90)},
			{Repository: smoke, ID: smokeOpen, Package: stdlib, Severity: "HIGH", Digests: []string{smokeIdx},
				Status: "undecided", FirstSeen: "2026-11-20T00:00:00Z", AgeDays: days(41), CeilingDays: days(90)},
			{Repository: smoke, ID: smokeDecided, Package: stdlib, Severity: "HIGH", Digests: []string{smokeIdx},
				Status: "decided", Decision: "affected", FirstSeen: "2026-11-20T00:00:00Z", Decided: "2026-11-25T00:00:00Z", DaysToDecision: days(5)},
		}}
	}
	january := func(rollover bool, removed map[string]bool) StatusData {
		in := policyInputs("2027-01-01")
		in.Month = "2027-01"
		in.Rollover = rollover
		in.Previous = december()
		in.Removed = removed
		in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: "attested",
			Document: doc(stmt(grafanaOpen, "under_investigation", "2026-12-10T00:00:00Z")),
			Reports:  []TrivyReport{present("2027-01-01T06:20:00Z", []TrivyVuln{high(grafanaOpen)}, nil)}}}
		return BuildStatus(in)
	}
	// each row as "repository id [package] status", in the status's order
	rows := func(s StatusData) []string {
		out := []string{}
		for _, f := range s.Findings {
			out = append(out, f.Repository+" "+f.ID+" ["+f.Package+"] "+f.Status)
		}
		return out
	}
	both := map[string]bool{drill: true, smoke: true}
	grafanaOnly := []string{grafanaRepo + " " + grafanaOpen + " [] undecided"}

	s := january(true, both)
	if got := rows(s); !reflect.DeepEqual(got, grafanaOnly) {
		t.Errorf("January's first status carries grafana's open row alone: drill-app's rows December shows as removed and smoke-app's rows of a repository now in Removed stay in December's issue;\n got  %q\n want %q", got, grafanaOnly)
	}
	if f, ok := packageClock(s, grafanaRepo, grafanaOpen, ""); !ok || f.Status != "undecided" || f.FirstSeen != "2026-12-10T00:00:00Z" || f.AgeDays == nil || *f.AgeDays != 22 {
		t.Errorf("grafana's row is carried as before: undecided, first seen 2026-12-10, 22 days old; got %+v", f)
	}
	if ag := s.Aggregates; ag.Findings != 1 || ag.Undecided != 1 || ag.OverCeiling != 0 || ag.Decided != 0 || ag.Fixed != 0 {
		t.Errorf("counts: grafana's one undecided row, 1 finding, 1 undecided, 0 over ceiling, 0 decided, 0 fixed; got %+v", ag)
	}

	// a row December shows as removed stays behind with drill-app not in Removed today too
	if got := rows(january(true, map[string]bool{smoke: true})); !reflect.DeepEqual(got, grafanaOnly) {
		t.Errorf("a row the previous status shows as removed is not carried whether or not its repository is in Removed today;\n got  %q\n want %q", got, grafanaOnly)
	}

	// control: the same inputs without the rollover keep the four rows, each reading removed
	c := january(false, both)
	kept := []string{
		drill + " " + cryptoDecided + " [" + xcrypto + "] removed",
		drill + " " + jwtOpen + " [" + jwt + "] removed",
		grafanaRepo + " " + grafanaOpen + " [] undecided",
		smoke + " " + smokeOpen + " [" + stdlib + "] removed",
		smoke + " " + smokeDecided + " [" + stdlib + "] removed",
	}
	if got := rows(c); !reflect.DeepEqual(got, kept) {
		t.Errorf("without the rollover the removed rows stay, reading removed;\n got  %q\n want %q", got, kept)
	}
	if ag := c.Aggregates; ag.Findings != 1 || ag.Undecided != 1 || ag.OverCeiling != 0 || ag.Decided != 0 || ag.Fixed != 0 {
		t.Errorf("without the rollover the removed rows count nowhere: 1 finding, 1 undecided, 0 over ceiling, 0 decided, 0 fixed; got %+v", ag)
	}
}

// The status issue lists a removed repository's rows apart (Req 6.68, added
// 2026-12-06; PR G item 38). A row with status "removed" is not in the table
// of open findings. After the folded block of fixed rows and before the
// fenced JSON, the body carries a second folded block "removed (N)": one
// sentence saying these are findings of repositories on the policy file's
// removed list, as last published, counted in none of the numbers above (Req
// 6.68) and not carried into the next month's issue (Req 6.66 as amended
// 2026-12-06), then a table with the columns Repository, Finding, Package,
// Severity, First seen, Decided and Last decision, one line per removed row,
// its cells rendered as the fixed table renders them, except the last column
// of a row never decided, which reads "undecided when removed" (Req 6.68; the
// owner's decision B of 2026-12-06). A status without a removed row has no
// such block and reads as before; a status whose only rows
// not fixed are removed shows the open table's "nothing undecided or
// decided-and-present today" line.
// Example: on 2027-01-20 drill-app, on the removed list since 2026-11-08,
// has CVE-2025-30204 (golang-jwt) removed, first seen 2026-10-18 and never
// decided, and CVE-2025-22869 (x/crypto) removed, first seen 2026-10-18 and
// decided not_affected on 2026-10-25; its CVE-2025-22871 (stdlib) is fixed
// on 2026-11-02. grafana's CVE-2026-100360, undecided since 2027-01-10, is
// the one open finding.
func TestRenderStatusIssue_RemovedRowsAreListedApartAndFolded(t *testing.T) {
	const (
		drill = "ghcr.io/mm-weber/dhc/drill-app" // on the removed list since 2026-11-08, no definition publishes to it

		jwtRemoved    = "CVE-2025-30204"  // drill-app, HIGH, removed, first seen 2026-10-18, never decided
		cryptoRemoved = "CVE-2025-22869"  // drill-app, HIGH, removed, decided not_affected on 2026-10-25
		stdlibFixed   = "CVE-2025-22871"  // drill-app, CRITICAL, fixed on 2026-11-02
		grafanaOpen   = "CVE-2026-100360" // grafana, HIGH, undecided since 2027-01-10
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"
		xcrypto       = "pkg:golang/golang.org/x/crypto"
		stdlib        = "pkg:golang/stdlib"

		openHeader    = "| Repository | Finding | Package | Severity | KEV | Status | First seen | Decided | Age / ceiling | Decision |\n"
		removedHeader = "| Repository | Finding | Package | Severity | First seen | Decided | Last decision |\n|---|---|---|---|---|---|---|\n"
		nothingOpen   = "| n/a | nothing undecided or decided-and-present today | | | | | | | | |"
		fixedStart    = "<details><summary>fixed ("
		removedStart  = "<details><summary>removed (2)</summary>"
		jsonFence     = "```json\n"
	)
	jwtRow := FindingClock{Repository: drill, ID: jwtRemoved, Package: jwt, Severity: "HIGH",
		Status: "removed", FirstSeen: "2026-10-18T00:00:00Z",
		Attested: &AttestedDecision{Status: "under_investigation", Summary: "undecided, awaiting a triage decision"}}
	cryptoRow := FindingClock{Repository: drill, ID: cryptoRemoved, Package: xcrypto, Severity: "HIGH",
		Status: "removed", Decision: "not_affected", FirstSeen: "2026-10-18T00:00:00Z", Decided: "2026-10-25T00:00:00Z", DaysToDecision: days(7),
		Attested: &AttestedDecision{Status: "not_affected", Justification: "vulnerable_code_not_in_execute_path",
			Statement: "drill-app runs no SSH server", Summary: "not_affected, vulnerable code not in execute path"}}
	fixedRow := FindingClock{Repository: drill, ID: stdlibFixed, Package: stdlib, Severity: "CRITICAL",
		Status: "fixed", FirstSeen: "2026-10-18T00:00:00Z", Fixed: "2026-11-02", DaysToFix: days(15)}
	openRow := FindingClock{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx},
		Status: "undecided", FirstSeen: "2027-01-10T00:00:00Z", AgeDays: days(10), CeilingDays: days(90)}
	status := func(findings ...FindingClock) StatusData {
		return StatusData{SchemaVersion: 1, GeneratedAt: "2027-01-20T06:17:00Z", Month: "2027-01", Findings: findings}
	}
	jwtLine := "| drill-app | " + jwtRemoved + " | golang/github.com/golang-jwt/jwt/v5 | HIGH | 2026-10-18 | n/a | undecided when removed |"
	cryptoLine := "| drill-app | " + cryptoRemoved + " | golang/golang.org/x/crypto | HIGH | 2026-10-18 | 2026-10-25 | not_affected, vulnerable code not in execute path |"
	// parts cuts the body into the open table (everything before the fixed
	// block), the fixed block, and what follows it up to the JSON fence
	parts := func(body string) (open, fixed, between string) {
		t.Helper()
		f := strings.Index(body, fixedStart)
		j := strings.Index(body, jsonFence)
		if f < 0 || j < f {
			t.Fatalf("the body carries the fixed block before the json fence:\n%s", body)
		}
		end := strings.Index(body[f:], "</details>")
		if end < 0 || f+end > j {
			t.Fatalf("the fixed block ends before the json fence:\n%s", body)
		}
		end += f + len("</details>")
		return body[:f], body[f:end], body[end:j]
	}

	body := RenderStatusIssue(status(openRow, jwtRow, cryptoRow, fixedRow))
	open, fixed, between := parts(body)
	for _, id := range []string{jwtRemoved, cryptoRemoved} {
		if strings.Contains(open, id) {
			t.Errorf("the removed %s is not in the table of open findings; got:\n%s", id, open)
		}
	}
	if !strings.Contains(open, openHeader) || !strings.Contains(open, "| grafana | "+grafanaOpen+" | n/a | HIGH | no | undecided |") {
		t.Errorf("grafana's open row is in the table of open findings, as before; got:\n%s", open)
	}
	if !strings.Contains(fixed, "| drill-app | "+stdlibFixed+" | golang/stdlib | CRITICAL | 2026-10-18 | n/a | 2026-11-02 | 15 | n/a |") {
		t.Errorf("drill-app's fixed row stays in the fixed block; got:\n%s", fixed)
	}
	// the removed block: from its summary to its </details>, after the fixed
	// block and before the json fence
	at := strings.Index(between, removedStart)
	end := -1
	if at >= 0 {
		end = strings.Index(between[at:], "</details>")
	}
	if at < 0 || end < 0 {
		t.Errorf("after the fixed block and before the json fence the body carries %q, closed by </details>; got between them:\n%s", removedStart, between)
	} else {
		block := between[at : at+end+len("</details>")]
		for _, want := range []string{"Req 6.68", "removed list", removedHeader, jwtLine, cryptoLine} {
			if !strings.Contains(block, want) {
				t.Errorf("the removed block carries %q; got:\n%s", want, block)
			}
		}
		for _, id := range []string{grafanaOpen, stdlibFixed} {
			if strings.Contains(block, id) {
				t.Errorf("the removed block lists the removed rows alone, not %s; got:\n%s", id, block)
			}
		}
	}

	// without a removed row there is no such block: the body reads as before
	if body := RenderStatusIssue(status(openRow, fixedRow)); strings.Contains(body, "removed (") {
		t.Errorf("a status without a removed row has no removed block; got:\n%s", body)
	}

	// with removed rows the only ones not fixed, the open table says nothing is open
	body = RenderStatusIssue(status(jwtRow, cryptoRow, fixedRow))
	open, _, between = parts(body)
	if !strings.Contains(open, nothingOpen) {
		t.Errorf("with every row not fixed removed, the open table shows %q; got:\n%s", nothingOpen, open)
	}
	for _, id := range []string{jwtRemoved, cryptoRemoved} {
		if strings.Contains(open, id) {
			t.Errorf("the removed %s is not in the table of open findings; got:\n%s", id, open)
		}
	}
	if !strings.Contains(between, removedStart) || !strings.Contains(between, jwtLine) || !strings.Contains(between, cryptoLine) {
		t.Errorf("the two removed rows are in the removed block after the fixed one; got between the fixed block and the json fence:\n%s", between)
	}
}

// -----------------------------------------------------------------------------
// Req 6.66 as amended 2026-12-06: every earlier month on one line
// -----------------------------------------------------------------------------

// A rollover grows the line of earlier months instead of replacing it (Req
// 6.66 as amended 2026-12-06; PR G item 43). The month's issue links, on one
// line, the status issue that month continues, with the month that issue's
// status data names where it names one, followed by every status issue that
// issue linked. The status data carries them as earlier_issues, newest first,
// each with its number and, where it has one, its month. On a rollover with
// --previous-issue N the list is N with the previous status's month, then the
// previous status's list; a previous status that carries only previous_issue
// (published before this change) counts as the list of that one number,
// without a month. previous_issue stays N. Example: on 2027-01-01 "Catalogue
// status 2027-01" rolls over from #479, whose data says month 2026-12 and
// previous_issue 151 and has no earlier_issues; the line reads "Earlier
// months: #479 (2026-12), #151". On 2027-02-01 "Catalogue status 2027-02"
// rolls over from #520, the status of 2027-01; the line reads "Earlier months:
// #520 (2027-01), #479 (2026-12), #151", and the data's earlier_issues names
// the three numbers, the months of the first two and no month for #151.
func TestBuildStatus_ARolloverLinksEveryEarlierMonth(t *testing.T) {
	// publish renders the body and reads back the data the next run is given
	publish := func(s StatusData) (string, map[string]any, StatusData) {
		t.Helper()
		body := RenderStatusIssue(s)
		raw, ok := ExtractFencedJSON(body)
		if !ok {
			t.Fatalf("no fenced json block in:\n%s", body)
		}
		var data map[string]any
		if err := json.Unmarshal(raw, &data); err != nil {
			t.Fatalf("fenced block does not parse: %v", err)
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("the data does not parse back: %v", err)
		}
		return body, data, back
	}

	// #479, December's status as published before this change: month 2026-12,
	// previous_issue 151, no earlier_issues
	december := StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", PreviousIssue: 151}

	// 2027-01-01: January rolls over from #479
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 479
	in.Previous = &december
	s := BuildStatus(in)
	if want := []EarlierIssue{{Number: 479, Month: "2026-12"}, {Number: 151}}; !reflect.DeepEqual(s.EarlierIssues, want) {
		t.Errorf("January links #479 with December's month, then the #151 December linked, without a month;\n got  %+v\n want %+v", s.EarlierIssues, want)
	}
	if s.PreviousIssue != 479 {
		t.Errorf("previous_issue stays the issue the month continues, 479; got %d", s.PreviousIssue)
	}
	body, _, january := publish(s)
	if line := "\nEarlier months: #479 (2026-12), #151\n"; !strings.Contains(body, line) {
		t.Errorf("January's body carries the line %q; got:\n%s", line, body)
	}

	// 2027-02-01: February rolls over from #520, January's issue
	in = policyInputs("2027-02-01")
	in.Month = "2027-02"
	in.Rollover = true
	in.PreviousIssue = 520
	in.Previous = &january
	s = BuildStatus(in)
	if want := []EarlierIssue{{Number: 520, Month: "2027-01"}, {Number: 479, Month: "2026-12"}, {Number: 151}}; !reflect.DeepEqual(s.EarlierIssues, want) {
		t.Errorf("February links #520 with January's month, then January's list;\n got  %+v\n want %+v", s.EarlierIssues, want)
	}
	if s.PreviousIssue != 520 {
		t.Errorf("previous_issue stays the issue the month continues, 520; got %d", s.PreviousIssue)
	}
	body, data, _ := publish(s)
	if line := "\nEarlier months: #520 (2027-01), #479 (2026-12), #151\n"; !strings.Contains(body, line) {
		t.Errorf("February's body carries the line %q; got:\n%s", line, body)
	}
	want := []any{
		map[string]any{"number": float64(520), "month": "2027-01"},
		map[string]any{"number": float64(479), "month": "2026-12"},
		map[string]any{"number": float64(151)},
	}
	if got := data["earlier_issues"]; !reflect.DeepEqual(got, want) {
		t.Errorf("the data's earlier_issues names #520 (2027-01), #479 (2026-12) and #151 with no month key;\n got  %v\n want %v", got, want)
	}
}

// The line of earlier months is kept through the month (Req 6.66 as amended
// 2026-12-06: carried "in that issue and in every later status of that
// month"; PR G item 44). Outside a rollover the list is the previous status's,
// unchanged; a rollover without --previous-issue links nothing, as before.
// Example: on 2027-01-01 "Catalogue status 2027-01" rolls over from #479,
// whose data says month 2026-12 and previous_issue 151 and has no
// earlier_issues; the line reads "Earlier months: #479 (2026-12), #151", and
// on 2027-01-02 and 2027-01-03 it reads the same. December's issue as
// published before this change (previous_issue 151, no earlier_issues) reads
// "Earlier months: #151" on 2026-12-07, its earlier_issues the one number
// without a month.
func TestBuildStatus_TheEarlierMonthsAreKeptThroughTheMonth(t *testing.T) {
	// publish renders the body and reads back the data the next run is given
	publish := func(s StatusData) (string, StatusData) {
		t.Helper()
		body := RenderStatusIssue(s)
		raw, ok := ExtractFencedJSON(body)
		if !ok {
			t.Fatalf("no fenced json block in:\n%s", body)
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("the data does not parse back: %v", err)
		}
		return body, back
	}
	januaryList := []EarlierIssue{{Number: 479, Month: "2026-12"}, {Number: 151}}
	const januaryLine = "\nEarlier months: #479 (2026-12), #151\n"

	// #479, December's status as published before this change: month 2026-12,
	// previous_issue 151, no earlier_issues
	december := StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-31T06:00:00Z", Month: "2026-12", PreviousIssue: 151}

	// 2027-01-01: January rolls over from #479
	in := policyInputs("2027-01-01")
	in.Month = "2027-01"
	in.Rollover = true
	in.PreviousIssue = 479
	in.Previous = &december
	s := BuildStatus(in)
	if !reflect.DeepEqual(s.EarlierIssues, januaryList) {
		t.Errorf("January 1 links #479 with December's month, then #151;\n got  %+v\n want %+v", s.EarlierIssues, januaryList)
	}
	body, jan1 := publish(s)
	if !strings.Contains(body, januaryLine) {
		t.Errorf("January 1's body carries the line %q; got:\n%s", januaryLine, body)
	}

	// 2027-01-02 and 2027-01-03: no rollover, no --previous-issue; each day
	// reads the day before's published data and keeps its list unchanged
	previous := jan1
	for _, today := range []string{"2027-01-02", "2027-01-03"} {
		in = policyInputs(today)
		in.Month = "2027-01"
		prev := previous
		in.Previous = &prev
		s = BuildStatus(in)
		if !reflect.DeepEqual(s.EarlierIssues, januaryList) {
			t.Errorf("%s keeps the list of January 1, unchanged;\n got  %+v\n want %+v", today, s.EarlierIssues, januaryList)
		}
		if s.PreviousIssue != 479 {
			t.Errorf("%s keeps previous_issue 479; got %d", today, s.PreviousIssue)
		}
		body, previous = publish(s)
		if !strings.Contains(body, januaryLine) {
			t.Errorf("%s's body carries the line %q, as on January 1; got:\n%s", today, januaryLine, body)
		}
	}
	jan3 := previous

	// 2026-12-07: December's status of 2026-12-06 as published before this
	// change, previous_issue 151 and no earlier_issues; no rollover
	dec6 := StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-06T06:00:00Z", Month: "2026-12", PreviousIssue: 151}
	in = policyInputs("2026-12-07")
	in.Month = "2026-12"
	in.Previous = &dec6
	s = BuildStatus(in)
	if want := []EarlierIssue{{Number: 151}}; !reflect.DeepEqual(s.EarlierIssues, want) {
		t.Errorf("data with only previous_issue 151 counts as the list of #151 without a month;\n got  %+v\n want %+v", s.EarlierIssues, want)
	}
	body, _ = publish(s)
	if line := "\nEarlier months: #151\n"; !strings.Contains(body, line) {
		t.Errorf("December 7's body carries the line %q; got:\n%s", line, body)
	}

	// 2027-02-01: a rollover without --previous-issue links nothing, as before
	in = policyInputs("2027-02-01")
	in.Month = "2027-02"
	in.Rollover = true
	in.Previous = &jan3
	s = BuildStatus(in)
	if len(s.EarlierIssues) != 0 {
		t.Errorf("a rollover without --previous-issue has no earlier_issues; got %+v", s.EarlierIssues)
	}
	body, _ = publish(s)
	if strings.Contains(body, "Earlier months") {
		t.Errorf("a rollover without --previous-issue has no line of earlier months; got:\n%s", body)
	}
}

// A row shown as removed is a finding again once its repository has left the
// removed list (Req 6.68: the rule holds only WHILE the policy file's removed
// list names the repository; review of PR G, finding 1). A pair published
// again in the month its rows were shown as removed takes its entry off the
// list, as the manual says, and from then on its rows are findings like any
// other. Outside a rollover a previous row with status "removed" whose
// repository is not in StatusInputs.Removed is read as it stood before it was
// removed: decided where it carries a decision, else undecided, everything else
// as published; from there the usual rules apply. With no digest of the
// repository today (P1) the row is carried as undecided, aged against its
// ceiling, or as decided, and counts again. Carried today only by a digest of
// the repository whose re-attestation failed (P2, Req 6.63) the row is held as
// undecided or decided, first seen as published, and counts. A removed row of
// a repository still in Removed stays removed (the control). Example: the
// status of 2027-01-19 shows drill-app's CVE-2025-30204 (HIGH, golang-jwt) as
// removed, first seen 2026-10-18 and never decided, and its CVE-2025-22869 as
// removed with the decision not_affected of 2026-10-25. On 2027-01-20, with
// drill-app published again and its entry gone from the list, CVE-2025-30204
// reads undecided, 94 days old, over its 90-day ceiling, CVE-2025-22869 reads
// decided not_affected, and with grafana's open finding of the day the status
// counts 3 findings, 2 undecided, 1 over ceiling and 1 decided, where with
// drill-app still on the list it counts 1, 1, 0 and 0.
func TestBuildStatus_ARowShownAsRemovedIsAFindingAgainOnceItsRepositoryLeftTheList(t *testing.T) {
	const (
		drill    = "ghcr.io/mm-weber/dhc/drill-app" // published again, its entry gone from the removed list
		drillIdx = "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a"

		jwtOpen       = "CVE-2025-30204" // HIGH, shown as removed, undecided since 2026-10-18
		cryptoDecided = "CVE-2025-22869" // HIGH, shown as removed, decided not_affected on 2026-10-25
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"
		xcrypto       = "pkg:golang/golang.org/x/crypto"

		grafanaOpen = "CVE-2026-100381" // in grafana's report today, under investigation since 2027-01-10
	)
	underInvestigation := func() *AttestedDecision {
		return &AttestedDecision{Status: "under_investigation", Summary: "undecided, awaiting a triage decision"}
	}
	notAffected := func() *AttestedDecision {
		return &AttestedDecision{Status: "not_affected", Justification: "vulnerable_code_not_in_execute_path",
			Statement: "drill-app runs no SSH server", Summary: "not_affected, vulnerable code not in execute path"}
	}
	// the status published on 2027-01-19, drill-app then on the removed list
	previous := func() *StatusData {
		return &StatusData{SchemaVersion: 1, GeneratedAt: "2027-01-19T06:00:00Z", Month: "2027-01", PreviousIssue: 500, Findings: []FindingClock{
			{Repository: drill, ID: jwtOpen, Package: jwt, Severity: "HIGH", Digests: []string{drillIdx},
				Status: "removed", FirstSeen: "2026-10-18T00:00:00Z", Attested: underInvestigation()},
			{Repository: drill, ID: cryptoDecided, Package: xcrypto, Severity: "HIGH", Digests: []string{drillIdx},
				Status: "removed", Decision: "not_affected", FirstSeen: "2026-10-18T00:00:00Z", Decided: "2026-10-25T00:00:00Z",
				Attested: notAffected(), DaysToDecision: days(7)},
			{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx},
				Status: "undecided", FirstSeen: "2027-01-10T00:00:00Z", AgeDays: days(9), CeilingDays: days(90)},
		}}
	}
	grafana := func() SupportedDigest {
		return SupportedDigest{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Attestation: DigestAttested,
			Document: doc(stmt(grafanaOpen, "under_investigation", "2027-01-10T00:00:00Z")),
			Reports:  []TrivyReport{present("2027-01-20T06:20:00Z", []TrivyVuln{high(grafanaOpen)}, nil)}}
	}
	// drill-app's digest of today whose re-attestation failed: its report
	// carries both findings again, reported and suppressed; no document of it
	// is read that day
	failedDrill := func() SupportedDigest {
		return SupportedDigest{Repository: drill, Digest: drillIdx,
			Attestation: DigestNotReattestedToday, AttestationFailed: "previous document unreadable",
			Reports: []TrivyReport{present("2027-01-20T06:20:00Z",
				[]TrivyVuln{highOn(jwtOpen, jwt+"@v5.2.1")}, []TrivyVuln{highOn(cryptoDecided, xcrypto+"@v0.35.0")})}}
	}
	build := func(removed map[string]bool, digests ...SupportedDigest) StatusData {
		in := policyInputs("2027-01-20")
		in.Month = "2027-01"
		in.Previous = previous()
		in.Removed = removed
		in.Digests = digests
		return BuildStatus(in)
	}
	row := func(t *testing.T, s StatusData, cve, pkg string) FindingClock {
		t.Helper()
		f, ok := packageClock(s, drill, cve, pkg)
		if !ok {
			t.Fatalf("drill-app's row of %s on %s is in the status; got %+v", cve, pkg, s.Findings)
		}
		return f
	}
	// a finding again: the undecided row aged over its ceiling, the decided one
	// with its published decision, both counted
	findingAgain := func(t *testing.T, s StatusData) {
		t.Helper()
		open := row(t, s, jwtOpen, jwt)
		if open.Status != "undecided" || open.FirstSeen != "2026-10-18T00:00:00Z" || open.Decision != "" || open.Decided != "" || open.Fixed != "" {
			t.Errorf("drill-app's %s, shown as removed without a decision, reads undecided again, first seen 2026-10-18 as published, with no decision and no fix date; got %+v", jwtOpen, open)
		}
		if open.AgeDays == nil || *open.AgeDays != 94 || open.CeilingDays == nil || *open.CeilingDays != 90 || !open.OverCeiling {
			t.Errorf("drill-app's %s is 94 days old against its 90-day ceiling, over it; got age %s, ceiling %s, over ceiling %v", jwtOpen, intOrNA(open.AgeDays), intOrNA(open.CeilingDays), open.OverCeiling)
		}
		if !reflect.DeepEqual(open.Attested, underInvestigation()) {
			t.Errorf("drill-app's %s keeps its attested decision as published; got %+v", jwtOpen, open.Attested)
		}
		decided := row(t, s, cryptoDecided, xcrypto)
		if decided.Status != "decided" || decided.Decision != "not_affected" || decided.FirstSeen != "2026-10-18T00:00:00Z" || decided.Decided != "2026-10-25T00:00:00Z" || decided.Fixed != "" {
			t.Errorf("drill-app's %s, shown as removed with the decision not_affected, reads decided not_affected again, first seen 2026-10-18, decided 2026-10-25; got %+v", cryptoDecided, decided)
		}
		if decided.AgeDays != nil || decided.CeilingDays != nil || decided.OverCeiling {
			t.Errorf("the decided %s has no age and no ceiling and is not over it; got age %s, ceiling %s, over ceiling %v", cryptoDecided, intOrNA(decided.AgeDays), intOrNA(decided.CeilingDays), decided.OverCeiling)
		}
		if !reflect.DeepEqual(decided.Attested, notAffected()) {
			t.Errorf("drill-app's %s keeps its attested decision as published; got %+v", cryptoDecided, decided.Attested)
		}
		ag := s.Aggregates
		if ag.Findings != 3 || ag.Undecided != 2 || ag.OverCeiling != 1 || ag.Decided != 1 || ag.Fixed != 0 {
			t.Errorf("counts: grafana's row and drill-app's two, 3 findings, 2 undecided, 1 over ceiling, 1 decided, 0 fixed; got %+v", ag)
		}
		if ag.OldestUndecidedDays == nil || *ag.OldestUndecidedDays != 94 {
			t.Errorf("oldest undecided: drill-app's 94 days; got %s", intOrNA(ag.OldestUndecidedDays))
		}
		if ag.MedianDaysToDecision == nil || *ag.MedianDaysToDecision != 7 {
			t.Errorf("median days to decision: drill-app's 7; got %s", num(ag.MedianDaysToDecision))
		}
	}

	t.Run("P1: drill-app off the list, no digest of it today: carried undecided over its ceiling and decided, counted again", func(t *testing.T) {
		findingAgain(t, build(nil, grafana()))
	})

	t.Run("P2: drill-app off the list, its digest's re-attestation failed today: held undecided and decided as published, counted again", func(t *testing.T) {
		findingAgain(t, build(map[string]bool{}, grafana(), failedDrill()))
	})

	t.Run("control: drill-app still on the list, no digest of it today: both rows stay removed and count nowhere", func(t *testing.T) {
		s := build(map[string]bool{drill: true}, grafana())
		if f := row(t, s, jwtOpen, jwt); f.Status != "removed" || f.FirstSeen != "2026-10-18T00:00:00Z" || f.Decision != "" || f.AgeDays != nil || f.CeilingDays != nil || f.OverCeiling {
			t.Errorf("drill-app's %s stays removed, first seen 2026-10-18, with no decision, no age and no ceiling; got %+v", jwtOpen, f)
		}
		if f := row(t, s, cryptoDecided, xcrypto); f.Status != "removed" || f.Decision != "not_affected" || f.Decided != "2026-10-25T00:00:00Z" || f.AgeDays != nil || f.OverCeiling {
			t.Errorf("drill-app's %s stays removed with its decision not_affected of 2026-10-25; got %+v", cryptoDecided, f)
		}
		ag := s.Aggregates
		if ag.Findings != 1 || ag.Undecided != 1 || ag.OverCeiling != 0 || ag.Decided != 0 || ag.Fixed != 0 {
			t.Errorf("counts: grafana's row alone, 1 finding, 1 undecided, 0 over ceiling, 0 decided, 0 fixed; got %+v", ag)
		}
		if ag.OldestUndecidedDays == nil || *ag.OldestUndecidedDays != 10 || ag.MedianDaysToDecision != nil {
			t.Errorf("oldest undecided: grafana's 10 days; no median days to decision; got %s, %s", intOrNA(ag.OldestUndecidedDays), num(ag.MedianDaysToDecision))
		}
	})
}

// The line of earlier months is written from the list (Req 6.66 as amended
// 2026-12-06: the month's issue links "on one line" every earlier status
// issue; review of PR G, finding 7, and the owner's decision of 2026-12-06:
// the line is written whenever the list is there). RenderStatusIssue writes
// the line whenever the status names at least one earlier issue, by its
// EarlierIssues or by its PreviousIssue. Data that carries EarlierIssues
// [{479, "2026-12"}, {151, ""}] and no PreviousIssue reads "Earlier months:
// #479 (2026-12), #151"; data with only PreviousIssue 151 reads "Earlier
// months: #151", as before; data with neither has no line of earlier months.
func TestRenderStatusIssue_TheLineOfEarlierMonthsIsWrittenFromTheList(t *testing.T) {
	status := func(earlier []EarlierIssue, previousIssue int) StatusData {
		return StatusData{SchemaVersion: 1, GeneratedAt: "2027-01-02T06:00:00Z", Month: "2027-01",
			EarlierIssues: earlier, PreviousIssue: previousIssue}
	}

	// the list alone, no previous_issue: the line names the list
	body := RenderStatusIssue(status([]EarlierIssue{{Number: 479, Month: "2026-12"}, {Number: 151}}, 0))
	if line := "\nEarlier months: #479 (2026-12), #151\n"; !strings.Contains(body, line) {
		t.Errorf("data with earlier_issues and no previous_issue carries the line %q; got:\n%s", line, body)
	}

	// previous_issue alone, no list: the line names that one number, as before
	body = RenderStatusIssue(status(nil, 151))
	if line := "\nEarlier months: #151\n"; !strings.Contains(body, line) {
		t.Errorf("data with only previous_issue 151 carries the line %q; got:\n%s", line, body)
	}

	// neither: no line of earlier months
	body = RenderStatusIssue(status(nil, 0))
	if strings.Contains(body, "Earlier months") {
		t.Errorf("data naming no earlier issue has no line of earlier months; got:\n%s", body)
	}
}

// A removed row that was never decided says so (Req 6.68; the owner's
// decision B of 2026-12-06; PR H item 46). In the folded list "removed (N)" a
// row that carries no decision reads "undecided when removed" in its last
// column, followed by the links its attested record carries as decisionCell
// writes them; with no links, the words alone. Nothing is awaited for a
// repository that left the catalogue, so "awaiting a triage decision" is
// nowhere in the removed block. A removed row that was decided keeps its
// decision as attested. The open findings and the fixed list are untouched,
// and the JSON block carries the row's data as published.
// Example: drill-app's CVE-2025-30204, removed, HIGH, first seen 2026-10-18,
// never decided, attested under_investigation ("undecided, awaiting a triage
// decision"), reads "| drill-app | CVE-2025-30204 | n/a | HIGH | 2026-10-18 |
// n/a | undecided when removed |", and with its record's link #262 "...
// | undecided when removed ([#262](https://github.com/mm-weber/dhc-pipeline/issues/262)) |".
// drill-app's CVE-2025-22869, decided not_affected on 2026-10-25, keeps its
// decision; drill-app's CVE-2025-22871, fixed on 2026-11-02 and never
// decided, and grafana's CVE-2026-100360, undecided since 2027-01-10, still
// read "undecided, awaiting a triage decision".
func TestRenderStatusIssue_ARemovedRowNeverDecidedReadsUndecidedWhenRemoved(t *testing.T) {
	const (
		drill = "ghcr.io/mm-weber/dhc/drill-app" // on the removed list, no definition publishes to it

		jwtRemoved    = "CVE-2025-30204"  // drill-app, HIGH, removed, first seen 2026-10-18, never decided
		cryptoRemoved = "CVE-2025-22869"  // drill-app, HIGH, removed, decided not_affected on 2026-10-25
		stdlibFixed   = "CVE-2025-22871"  // drill-app, CRITICAL, fixed on 2026-11-02, never decided
		grafanaOpen   = "CVE-2026-100360" // grafana, HIGH, undecided since 2027-01-10

		awaiting     = "undecided, awaiting a triage decision"
		issue262     = "https://github.com/mm-weber/dhc-pipeline/issues/262"
		logBlob      = "https://github.com/mm-weber/dhc-pipeline/blob/main/triage/LOG.md"
		cryptoVEX    = "https://github.com/mm-weber/dhc-pipeline/blob/main/triage/vex/" + cryptoRemoved + ".openvex.json"
		fixedStart   = "<details><summary>fixed ("
		removedStart = "<details><summary>removed (2)</summary>"
	)
	undecided := func(links ...Link) *AttestedDecision {
		return &AttestedDecision{Status: "under_investigation", Summary: awaiting, Links: links}
	}
	jwtRow := func(links ...Link) FindingClock {
		return FindingClock{Repository: drill, ID: jwtRemoved, Severity: "HIGH",
			Status: "removed", FirstSeen: "2026-10-18T00:00:00Z", Attested: undecided(links...)}
	}
	// the decided row's summary is summarise's for a statement without a
	// justification, and it carries a "|"; its record carries one link
	cryptoRow := FindingClock{Repository: drill, ID: cryptoRemoved, Package: "pkg:golang/golang.org/x/crypto", Severity: "HIGH",
		Status: "removed", Decision: "not_affected", FirstSeen: "2026-10-18T00:00:00Z", Decided: "2026-10-25T00:00:00Z", DaysToDecision: days(7),
		Attested: &AttestedDecision{Status: "not_affected", Statement: "drill-app runs no SSH server | x/crypto/ssh is not linked.",
			Summary: "not affected: drill-app runs no SSH server | x/crypto/ssh is not linked",
			Links:   []Link{{Label: "statement", URL: cryptoVEX}}}}
	fixedRow := FindingClock{Repository: drill, ID: stdlibFixed, Package: "pkg:golang/stdlib", Severity: "CRITICAL",
		Status: "fixed", FirstSeen: "2026-10-18T00:00:00Z", Fixed: "2026-11-02", DaysToFix: days(15), Attested: undecided()}
	openRow := FindingClock{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx},
		Status: "undecided", FirstSeen: "2027-01-10T00:00:00Z", AgeDays: days(10), CeilingDays: days(90), Attested: undecided()}
	status := func(findings ...FindingClock) StatusData {
		return StatusData{SchemaVersion: 1, GeneratedAt: "2027-01-20T06:17:00Z", Month: "2027-01", Findings: findings}
	}

	// the decided row's cell as decisionCell writes it: the summary with its
	// "|" escaped, then the link
	cryptoLine := "| drill-app | " + cryptoRemoved + " | golang/golang.org/x/crypto | HIGH | 2026-10-18 | 2026-10-25 | not affected: drill-app runs no SSH server \\| x/crypto/ssh is not linked ([statement](" + cryptoVEX + ")) |"
	fixedLine := "| drill-app | " + stdlibFixed + " | golang/stdlib | CRITICAL | 2026-10-18 | n/a | 2026-11-02 | 15 | " + awaiting + " |"
	openLine := "| grafana | " + grafanaOpen + " | n/a | HIGH | no | undecided | 2027-01-10 | n/a | 10 / 90 | " + awaiting + " |"

	// check renders the status and reads its parts: the open table before the
	// fixed block, the fixed block, the removed block from its summary to its
	// </details>, and the data of the JSON block
	check := func(name, jwtLine string, jwt FindingClock) {
		t.Helper()
		body := RenderStatusIssue(status(openRow, jwt, cryptoRow, fixedRow))
		f := strings.Index(body, fixedStart)
		if f < 0 {
			t.Fatalf("%s: the body carries the fixed block:\n%s", name, body)
		}
		open := body[:f]
		fixedEnd := strings.Index(body[f:], "</details>")
		if fixedEnd < 0 {
			t.Fatalf("%s: the fixed block is closed by </details>:\n%s", name, body)
		}
		fixed := body[f : f+fixedEnd]
		at := strings.Index(body, removedStart)
		end := -1
		if at >= 0 {
			end = strings.Index(body[at:], "</details>")
		}
		if at < 0 || end < 0 {
			t.Fatalf("%s: the body carries %q, closed by </details>; got:\n%s", name, removedStart, body)
		}
		block := body[at : at+end+len("</details>")]

		// the removed block: the never-decided row says so, the decided one keeps its decision
		if !strings.Contains(block, jwtLine) {
			t.Errorf("%s: in the removed block drill-app's never-decided %s reads %q; got:\n%s", name, jwtRemoved, jwtLine, block)
		}
		if !strings.Contains(block, cryptoLine) {
			t.Errorf("%s: in the removed block drill-app's decided %s keeps its decision, %q; got:\n%s", name, cryptoRemoved, cryptoLine, block)
		}
		if strings.Contains(block, "awaiting a triage decision") {
			t.Errorf("%s: nothing is awaited for a repository that left the catalogue: the removed block does not carry \"awaiting a triage decision\"; got:\n%s", name, block)
		}

		// the open table and the fixed list are untouched
		if !strings.Contains(open, openLine) {
			t.Errorf("%s: grafana's undecided row in the open table still reads %q; got:\n%s", name, openLine, open)
		}
		if strings.Contains(open, "undecided when removed") {
			t.Errorf("%s: the open table does not carry \"undecided when removed\"; got:\n%s", name, open)
		}
		if !strings.Contains(fixed, fixedLine) {
			t.Errorf("%s: drill-app's fixed row still reads %q; got:\n%s", name, fixedLine, fixed)
		}

		// the JSON block carries the removed row's record as published
		raw, ok := ExtractFencedJSON(body)
		if !ok {
			t.Fatalf("%s: no fenced json block in:\n%s", name, body)
		}
		back, err := ParseStatus(raw)
		if err != nil {
			t.Fatalf("%s: the data does not parse back: %v", name, err)
		}
		var got *FindingClock
		for i := range back.Findings {
			if back.Findings[i].ID == jwtRemoved {
				got = &back.Findings[i]
			}
		}
		if got == nil {
			t.Fatalf("%s: the data carries %s; got:\n%s", name, jwtRemoved, raw)
		}
		// as published: its record with the summary as attested, or none
		// where the row has none
		if !reflect.DeepEqual(got.Attested, jwt.Attested) || (jwt.Attested != nil && got.Attested.Summary != awaiting) {
			t.Errorf("%s: the data carries %s's attested record as published (%+v), summary %q where it has one; got %+v", name, jwtRemoved, jwt.Attested, awaiting, got.Attested)
		}
	}

	// no links: the words alone
	check("without links",
		"| drill-app | "+jwtRemoved+" | n/a | HIGH | 2026-10-18 | n/a | undecided when removed |",
		jwtRow())
	// two links: the words, then the links as decisionCell writes them, in
	// the record's order, each "[label](url)", joined by ", "
	check("with the links #262 and LOG",
		"| drill-app | "+jwtRemoved+" | n/a | HIGH | 2026-10-18 | n/a | undecided when removed ([#262]("+issue262+"), [LOG]("+logBlob+")) |",
		jwtRow(Link{Label: "#262", URL: issue262}, Link{Label: "LOG", URL: logBlob}))
	// no attested record at all: the words, never "n/a"
	noRecord := jwtRow()
	noRecord.Attested = nil
	check("without an attested record",
		"| drill-app | "+jwtRemoved+" | n/a | HIGH | 2026-10-18 | n/a | undecided when removed |",
		noRecord)
}

// -----------------------------------------------------------------------------
// Req 6.63 as amended 2026-12-11: a held row says since when and why
// -----------------------------------------------------------------------------

// The digests of the event of 2026-12-11: grafana 13.1.7, the supported one
// when the status of the evening before was computed, and 13.1.11, the
// supported one the next morning, with its two platform manifests.
const (
	grafana1317Idx    = "sha256:617c90bfc75e820fa1af5d11325c7f483dae7a0e49b4d528b7e84d02c4a35655"
	grafana13111Idx   = "sha256:b6974949418cbd4c8dc2a8178fd9449a8072ce3ba050ad7c1b5d384eef9b3991"
	grafana13111Amd64 = "sha256:b2ce3f12aabe499707298e184b631a12571b2bc29abe34c94865be976713e3e3"
	grafana13111Arm64 = "sha256:00ff7767071e28e1b941d22339b708900024aca6e8d32db4c6c54f9170ac062e"
)

// heldGrafanaMorning is what the status was built from on the morning of
// 2026-12-11 (rescan run 48740732431), grafana alone. The previous status is
// the one generated 2026-12-10T23:21:58Z: fifteen rows computed on 13.1.7,
// as published but without their attested texts. Today's one supported digest
// is 13.1.11, scanned on both platforms, its re-attestation failed at
// "openvex attestation" while the transparency log failed its uploads; its
// reports carry three of the fifteen findings, the one on openfga and the
// two on tempo. The reports' time is set to the run's first minutes: no
// published status states it, and no held row reads it.
func heldGrafanaMorning() StatusInputs {
	const (
		kinOpenAPI = "pkg:golang/github.com/getkin/kin-openapi"
		goJose     = "pkg:golang/github.com/go-jose/go-jose/v4"
		openfga    = "pkg:golang/github.com/openfga/openfga"
		tempo      = "pkg:golang/github.com/grafana/tempo"
		xNet       = "pkg:golang/golang.org/x/net"
		stdlib     = "pkg:golang/stdlib"
	)
	row := func(id, pkg, status, decision, firstSeen, decided string) FindingClock {
		return FindingClock{Repository: grafanaRepo, ID: id, Package: pkg, Severity: "HIGH", Digests: []string{grafana1317Idx},
			Status: status, Decision: decision, FirstSeen: firstSeen, Decided: decided}
	}
	in := policyInputs("2026-12-11")
	in.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-10T23:21:58Z", Findings: []FindingClock{
		row("CVE-2026-100349", kinOpenAPI, "decided", "not_affected", "2026-10-18T11:20:17.263009915Z", "2026-10-21T00:00:00Z"),
		row("CVE-2026-100351", kinOpenAPI, "decided", "not_affected", "2026-10-16T11:34:25.476940571Z", "2026-10-21T00:00:00Z"),
		row("CVE-2026-100352", kinOpenAPI, "decided", "not_affected", "2026-10-16T11:34:25.476940571Z", "2026-10-23T00:00:00Z"),
		row("CVE-2026-100353", kinOpenAPI, "decided", "not_affected", "2026-10-16T11:34:25.476940571Z", "2026-10-21T00:00:00Z"),
		row("CVE-2026-100354", kinOpenAPI, "decided", "not_affected", "2026-10-16T11:34:25.476940571Z", "2026-10-23T00:00:00Z"),
		row("CVE-2026-111943", stdlib, "decided", "affected", "2026-10-21T12:02:12.16127734Z", "2026-11-10T00:00:00Z"),
		row("CVE-2026-116587", goJose, "decided", "affected", "2026-10-28T13:10:15.997757576Z", "2026-11-10T00:00:00Z"),
		row("CVE-2026-137181", openfga, "undecided", "", "2026-12-02T02:56:54.032357888Z", ""),
		row("CVE-2026-21728", tempo, "decided", "fixed", "2026-08-05T00:00:00Z", "2026-08-05T00:00:00Z"),
		row("CVE-2026-28377", tempo, "decided", "fixed", "2026-08-05T00:00:00Z", "2026-08-05T00:00:00Z"),
		row("CVE-2026-78661", xNet, "decided", "affected", "2026-11-07T10:10:45.774750446Z", "2026-11-10T00:00:00Z"),
		row("CVE-2026-78667", stdlib, "decided", "affected", "2026-10-09T13:28:12.337955667Z", "2026-10-13T00:00:00Z"),
		row("CVE-2026-78669", xNet, "decided", "affected", "2026-10-10T12:42:56.133077298Z", "2026-10-13T00:00:00Z"),
		row("CVE-2026-78669", stdlib, "decided", "affected", "2026-10-10T12:42:56.133077298Z", "2026-10-13T00:00:00Z"),
		row("CVE-2026-97031", stdlib, "decided", "affected", "2026-10-09T13:28:12.337955667Z", "2026-10-13T00:00:00Z"),
	}}
	report := func(manifest string) TrivyReport {
		r := present("2026-12-11T08:00:00Z", []TrivyVuln{
			highOn("CVE-2026-137181", openfga+"@v1.18.3"),
			highOn("CVE-2026-21728", tempo+"@v1.5.1-0.20260427112133-525d1bab07e0"),
			highOn("CVE-2026-28377", tempo+"@v1.5.1-0.20260427112133-525d1bab07e0"),
		}, nil)
		r.ArtifactName = grafanaRepo + "@" + manifest
		return r
	}
	in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafana13111Idx,
		Tags:      []string{"13-alpine3.23", "13.1-alpine3.23", "13.1.11-alpine3.23"},
		Manifests: []string{grafana13111Amd64, grafana13111Arm64}, Platforms: []string{"linux/amd64", "linux/arm64"},
		Reports:     []TrivyReport{report(grafana13111Amd64), report(grafana13111Arm64)},
		Attestation: "not re-attested today", AttestationFailed: "openvex attestation"}}
	return in
}

// readBack renders a status's issue body and reads its data back, as the next
// run is given it.
func readBack(t *testing.T, s StatusData) *StatusData {
	t.Helper()
	raw, ok := ExtractFencedJSON(RenderStatusIssue(s))
	if !ok {
		t.Fatalf("no fenced json block in:\n%s", RenderStatusIssue(s))
	}
	back, err := ParseStatus(raw)
	if err != nil {
		t.Fatalf("the data does not parse back: %v", err)
	}
	return &back
}

// A finding only a digest not re-attested today carries is held at its last
// published clocks, and its row says so in the published JSON (Req 6.63 as
// amended 2026-12-11): "held_since", the day the previous status was
// generated, the day those clocks were computed, and "held_reason", "not
// re-attested today". Its status, first seen and decision stay the published
// ones. Example: on 2026-12-11 the re-attestation of grafana 13.1.11 failed;
// its reports carry CVE-2026-137181 (openfga), which the status of
// 2026-12-10T23:21:58Z, computed on 13.1.7, shows undecided. The row under
// the 13.1.11 digest read as that day's, though the finding had been
// transferred that night; it now says held since 2026-12-10.
func TestBuildStatus_FindingHeldOnAFailedDigestSaysSinceWhenAndWhy(t *testing.T) {
	const (
		cve     = "CVE-2026-137181"
		openfga = "pkg:golang/github.com/openfga/openfga"
	)
	s := BuildStatus(heldGrafanaMorning())
	f, ok := packageClock(s, grafanaRepo, cve, openfga)
	if !ok {
		t.Fatalf("no row for %s on %s in %+v", cve, openfga, s.Findings)
	}
	if f.Status != "undecided" || f.FirstSeen != "2026-12-02T02:56:54.032357888Z" || f.Decision != "" || f.Decided != "" {
		t.Errorf("the row is held as published: undecided, first seen 2026-12-02T02:56:54.032357888Z, no decision; got %+v", f)
	}
	row := rowJSON(t, f)
	if got := row["held_since"]; got != "2026-12-10" {
		t.Errorf("the held row says \"held_since\": \"2026-12-10\" in the JSON, the day of the previous status; got %v", got)
	}
	if got := row["held_reason"]; got != "not re-attested today" {
		t.Errorf("the held row says \"held_reason\": \"not re-attested today\" in the JSON; got %v", got)
	}
}

// A finding no report of the day carries is carried forward as published
// while its repository is not looked at completely, and says since when and
// why it is held too (Req 6.63 as amended 2026-12-11): the day the previous
// status was generated and "not re-attested today". It keeps its decision
// and both dates, gets no fix date, and names no digest, since none carries
// it. Example: on 2026-12-11 the re-attestation of grafana 13.1.11 failed.
// CVE-2026-111943 (stdlib), decided affected on 13.1.7, is not in 13.1.11 at
// all; its row stood on the page under the 13.1.11 digest with nothing to
// say it was the evening before's. So did all fifteen rows: twelve in no
// report of the morning, three in those of 13.1.11. Each is held since
// 2026-12-10.
func TestBuildStatus_FindingInNoReportOfAFailedDigestSaysSinceWhenAndWhyItIsHeld(t *testing.T) {
	const (
		cve    = "CVE-2026-111943"
		stdlib = "pkg:golang/stdlib"
		since  = "2026-12-10"
		reason = "not re-attested today"
	)
	s := BuildStatus(heldGrafanaMorning())
	f, ok := packageClock(s, grafanaRepo, cve, stdlib)
	if !ok {
		t.Fatalf("no row for %s on %s in %+v", cve, stdlib, s.Findings)
	}
	if f.Status != "decided" || f.Decision != "affected" || f.FirstSeen != "2026-10-21T12:02:12.16127734Z" || f.Decided != "2026-11-10T00:00:00Z" {
		t.Errorf("the row is carried as published: decided (affected), first seen 2026-10-21T12:02:12.16127734Z, decided 2026-11-10; got %+v", f)
	}
	if f.Fixed != "" || len(f.Digests) != 0 {
		t.Errorf("the row has no fix date and names no digest; got fixed %q, digests %v", f.Fixed, f.Digests)
	}

	// the whole card: every row is held, whether a report carries it or not
	inNoReport, in13111 := 0, 0
	for _, r := range s.Findings {
		if r.HeldSince != since || r.HeldReason != reason {
			t.Errorf("%s on %s (digests %v) is held since %q, %q; got %q, %q", r.ID, r.Package, r.Digests, since, reason, r.HeldSince, r.HeldReason)
		}
		switch {
		case len(r.Digests) == 0:
			inNoReport++
		case reflect.DeepEqual(r.Digests, []string{grafana13111Idx}):
			in13111++
		}
	}
	if len(s.Findings) != 15 || inNoReport != 12 || in13111 != 3 {
		t.Errorf("grafana's card has fifteen rows, twelve without a digest and three with the 13.1.11 digest; got %d, %d and %d", len(s.Findings), inNoReport, in13111)
	}
}

// A row held again keeps the day it was first held since (Req 6.63 as
// amended 2026-12-11): its clocks were computed on that day, not on the day
// of the status they are read back from. Example: on 2026-12-11 the rescan
// was started again. Its second attempt read the status the first had
// published at 08:44, with grafana's fifteen rows held since 2026-12-10, and
// grafana 13.1.11 failed again, at "scan report attestation"; its reports
// carried the same three findings. All fifteen rows still say 2026-12-10,
// though the previous status is now one of 2026-12-11. Each status is read
// back from the issue body's JSON, as the next run reads it. The last step
// is made up: that digest failing on 2026-12-12 too, when the real run
// re-attested it. The rows say 2026-12-10 for a second day.
func TestBuildStatus_RowHeldAgainKeepsTheDayItIsHeldSince(t *testing.T) {
	// held checks the fifteen rows of one published status
	held := func(run string, s *StatusData) {
		t.Helper()
		if len(s.Findings) != 15 {
			t.Errorf("%s: grafana's fifteen rows are published; got %d", run, len(s.Findings))
		}
		for _, r := range s.Findings {
			if r.HeldSince != "2026-12-10" {
				t.Errorf("%s: %s on %s is held since \"2026-12-10\", the day its clocks were computed; got %q", run, r.ID, r.Package, r.HeldSince)
			}
			if r.HeldReason != "not re-attested today" {
				t.Errorf("%s: %s on %s is held as \"not re-attested today\"; got %q", run, r.ID, r.Package, r.HeldReason)
			}
		}
	}

	// the first attempt, published at 08:44
	in := heldGrafanaMorning()
	in.Now = time.Date(2026, 12, 11, 8, 44, 50, 0, time.UTC)
	first := readBack(t, BuildStatus(in))
	if first.GeneratedAt != "2026-12-11T08:44:50Z" {
		t.Fatalf("the first attempt's status is generated 2026-12-11T08:44:50Z; got %q", first.GeneratedAt)
	}
	held("the first attempt", first)

	// the second attempt, the same day: its previous status is the first's
	in = heldGrafanaMorning()
	in.Now = time.Date(2026, 12, 11, 10, 47, 59, 0, time.UTC)
	in.Previous = first
	in.Digests[0].AttestationFailed = "scan report attestation"
	second := readBack(t, BuildStatus(in))
	held("the second attempt", second)

	// the next day, the digest failing once more: its previous status is the
	// second attempt's
	in = heldGrafanaMorning()
	in.Today = "2026-12-12"
	in.Now = time.Date(2026, 12, 12, 0, 4, 47, 0, time.UTC)
	in.Previous = second
	held("the next day", readBack(t, BuildStatus(in)))
}

// The reason a row is held is its repository's, not that of the digest that
// carries it: what kept the repository from being looked at completely that
// day (Req 6.63, 6.64 as amended 2026-12-11). "not re-attested today" when
// the re-attestation of a supported digest of it failed, "not scanned
// completely today" when a supported digest of it was not scanned
// completely, both in that order when both hold, "no supported digest today"
// when the enumeration lists none for it. A finding a re-attested digest
// carries is computed that day and is not held, whatever the other digest
// did. The rows held are those of the event, grafana's of 2026-12-10, and
// the failed digest is its 13.1.11. The rest is invented: a supported 13.0.4
// beside it, its arm64 scan missing or itself re-attested, and a morning on
// which the enumeration lists no grafana digest at all. Either sign that a
// digest was not scanned completely is enough, a platform without a report
// or the record's word for a skipped digest, and a failed digest can be one
// of those too.
func TestBuildStatus_HeldReasonIsTheRepositorys(t *testing.T) {
	const (
		kinOpenAPI = "pkg:golang/github.com/getkin/kin-openapi"
		goJose     = "pkg:golang/github.com/go-jose/go-jose/v4"
		openfga    = "pkg:golang/github.com/openfga/openfga"
		tempo      = "pkg:golang/github.com/grafana/tempo"
		stdlib     = "pkg:golang/stdlib"

		notReattested = "not re-attested today"
		notScanned    = "not scanned completely today"
	)
	// 13.1.11, not re-attested: carries openfga's finding and tempo's two
	failed := heldGrafanaMorning().Digests[0]
	// 13.0.4, its arm64 report missing: its amd64 report carries go-jose's
	skipped := skippedGrafana("attested earlier, not re-checked today",
		present("2026-12-11T08:00:00Z", []TrivyVuln{highOn("CVE-2026-116587", goJose+"@v4.1.4")}, nil))
	skipped.Tags = []string{"13.0-alpine3.23", "13.0.4-alpine3.23"}
	// the same digest with no word of the record; and skipped by the
	// record, though both its platforms have a report
	noWord, allReports := skipped, skipped
	noWord.Attestation = ""
	arm64 := skipped.Reports[0]
	arm64.ArtifactName = grafanaRepo + "@" + skippedGrafanaArm64
	allReports.Reports = []TrivyReport{skipped.Reports[0], arm64}
	// 13.1.11, not re-attested and its arm64 report missing
	failedHalf := failed
	failedHalf.Reports = failed.Reports[:1]
	// 13.0.4, re-attested: its document decides tempo's CVE-2026-21728
	tempoAffected := affected("CVE-2026-21728", "2026-08-05T00:00:00Z", "2026-08-05T00:00:00Z")
	tempoAffected.Products[0].Subcomponents = []VEXSubcomponent{{ID: tempo + "@v1.5.0"}}
	reattested := SupportedDigest{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.0-alpine3.23", "13.0.4-alpine3.23"},
		Attestation: "attested", Document: doc(tempoAffected),
		Reports: []TrivyReport{present("2026-12-11T08:00:00Z", []TrivyVuln{highOn("CVE-2026-21728", tempo+"@v1.5.0")}, nil)}}
	valkey := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{"9-alpine3.23"},
		Attestation: "attested", Document: doc(), Reports: []TrivyReport{present("2026-12-11T08:00:00Z", nil, nil)}}

	type row struct {
		carried    string // which report of the day carries it
		id, pkg    string
		status     string
		decision   string
		heldSince  string
		heldReason string
	}
	for _, c := range []struct {
		name    string
		digests []SupportedDigest
		rows    []row
	}{
		{"a digest not scanned completely", []SupportedDigest{skipped}, []row{
			{"the amd64 report", "CVE-2026-116587", goJose, "decided", "affected", "2026-12-10", notScanned},
			{"no report", "CVE-2026-111943", stdlib, "decided", "affected", "2026-12-10", notScanned},
		}},
		// the digest not scanned completely is listed first: the order of
		// the reasons is not that of the digests
		{"one digest of each kind", []SupportedDigest{skipped, failed}, []row{
			{"13.1.11, not re-attested", "CVE-2026-137181", openfga, "undecided", "", "2026-12-10", notReattested + ", " + notScanned},
			{"13.0.4, not scanned completely", "CVE-2026-116587", goJose, "decided", "affected", "2026-12-10", notReattested + ", " + notScanned},
			{"no report", "CVE-2026-111943", stdlib, "decided", "affected", "2026-12-10", notReattested + ", " + notScanned},
		}},
		{"a report missing and no word of the record", []SupportedDigest{noWord}, []row{
			{"no report", "CVE-2026-111943", stdlib, "decided", "affected", "2026-12-10", notScanned},
		}},
		{"skipped by the record, every report there", []SupportedDigest{allReports}, []row{
			{"both reports", "CVE-2026-116587", goJose, "decided", "affected", "2026-12-10", notScanned},
			{"no report", "CVE-2026-111943", stdlib, "decided", "affected", "2026-12-10", notScanned},
		}},
		{"one digest failed and a report of it missing", []SupportedDigest{failedHalf}, []row{
			{"the amd64 report", "CVE-2026-137181", openfga, "undecided", "", "2026-12-10", notReattested + ", " + notScanned},
			{"no report", "CVE-2026-111943", stdlib, "decided", "affected", "2026-12-10", notReattested + ", " + notScanned},
		}},
		{"no supported digest", []SupportedDigest{valkey}, []row{
			{"no report", "CVE-2026-137181", openfga, "undecided", "", "2026-12-10", "no supported digest today"},
			{"no report", "CVE-2026-100349", kinOpenAPI, "decided", "not_affected", "2026-12-10", "no supported digest today"},
		}},
		{"a re-attested digest beside the failed one", []SupportedDigest{reattested, failed}, []row{
			{"13.1.11, not re-attested", "CVE-2026-137181", openfga, "undecided", "", "2026-12-10", notReattested},
			{"both, so computed from 13.0.4", "CVE-2026-21728", tempo, "decided", "affected", "", ""},
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			in := heldGrafanaMorning()
			in.Digests = c.digests
			s := BuildStatus(in)
			for _, w := range c.rows {
				f, ok := packageClock(s, grafanaRepo, w.id, w.pkg)
				if !ok {
					t.Errorf("no row for %s on %s in %+v", w.id, w.pkg, s.Findings)
					continue
				}
				if f.Status != w.status || f.Decision != w.decision || f.Fixed != "" {
					t.Errorf("%s (carried by %s) reads %s, decision %q, no fix date; got %+v", w.id, w.carried, w.status, w.decision, f)
				}
				if f.HeldSince != w.heldSince {
					t.Errorf("%s (carried by %s) is held since %q; got %q", w.id, w.carried, w.heldSince, f.HeldSince)
				}
				if f.HeldReason != w.heldReason {
					t.Errorf("%s (carried by %s) is held for the reason %q; got %q", w.id, w.carried, w.heldReason, f.HeldReason)
				}
			}
		})
	}
}

// Only a row kept at its last published clocks is held (Req 6.63, 6.64 as
// amended 2026-12-11): one computed that day, one that says fixed, one drawn
// from a report alone and one of a removed repository carry neither key. The
// rows are grafana's of the event of 2026-12-11 and drill-app's one row, on
// the removed list since 2026-11-08. What follows the event is invented:
// 13.1.11 re-attested on 2026-12-12 (the real run managed it the evening
// before) and failed once more on 2026-12-13.
func TestBuildStatus_RowsThatAreNotHeldCarryNoHeldKey(t *testing.T) {
	const (
		goJose  = "pkg:golang/github.com/go-jose/go-jose/v4"
		openfga = "pkg:golang/github.com/openfga/openfga"
		stdlib  = "pkg:golang/stdlib"
		drill   = "ghcr.io/mm-weber/dhc/drill-app"
	)
	// morning is the event's, 13.1.11 not re-attested, on another day and
	// after another status
	morning := func(today string, previous *StatusData) StatusInputs {
		in := heldGrafanaMorning()
		in.Today, in.Previous = today, previous
		in.Now, _ = parseTime(today + "T08:44:50Z")
		return in
	}
	rowOf := func(t *testing.T, s StatusData, repo, cve, pkg string) FindingClock {
		t.Helper()
		f, ok := packageClock(s, repo, cve, pkg)
		if !ok {
			t.Fatalf("no row for %s on %q in %+v", cve, pkg, s.Findings)
		}
		return f
	}
	notHeld := func(t *testing.T, f FindingClock) {
		t.Helper()
		row := rowJSON(t, f)
		for _, key := range []string{"held_since", "held_reason"} {
			if got, has := row[key]; has {
				t.Errorf("%s on %q, %s, carries no %q; got %v", f.ID, f.Package, f.Status, key, got)
			}
		}
	}

	// 2026-12-11, all fifteen held; 2026-12-12, 13.1.11 re-attested
	event := readBack(t, BuildStatus(morning("2026-12-11", heldGrafanaMorning().Previous)))
	in := morning("2026-12-12", event)
	in.Digests[0].Attestation, in.Digests[0].AttestationFailed = "attested", ""
	in.Digests[0].Document = doc(
		affected("CVE-2026-137181", "2026-12-02T02:56:54.032357888Z", "2026-12-11T00:00:00Z"),
		stmt("CVE-2026-21728", "fixed", "2026-12-10T23:00:00Z"),
		stmt("CVE-2026-28377", "fixed", "2026-12-10T23:00:00Z"))
	after := BuildStatus(in)

	t.Run("the digest re-attested the day after", func(t *testing.T) {
		for _, f := range event.Findings {
			if f.HeldSince != "2026-12-10" {
				t.Fatalf("the previous status holds every row since 2026-12-10; got %+v", f)
			}
		}
		fixed, computed := 0, 0
		for _, f := range after.Findings {
			notHeld(t, f)
			switch {
			case f.Status == "fixed" && f.Fixed == "2026-12-12" && len(f.Digests) == 0:
				fixed++
			case f.Status == "decided" && len(f.Digests) == 1:
				computed++
			}
		}
		if len(after.Findings) != 15 || fixed != 12 || computed != 3 {
			t.Errorf("of the fifteen rows twelve turn fixed on 2026-12-12 and three are decided by 13.1.11's document; got %d, %d and %d", len(after.Findings), fixed, computed)
		}
		if f := rowOf(t, after, grafanaRepo, "CVE-2026-137181", openfga); f.Decision != "affected" || f.Decided != "2026-12-11T00:00:00Z" {
			t.Errorf("CVE-2026-137181 reads its transfer of 2026-12-11; got %+v", f)
		}
	})
	t.Run("a fixed row in no report", func(t *testing.T) {
		s := BuildStatus(morning("2026-12-13", readBack(t, after)))
		f := rowOf(t, s, grafanaRepo, "CVE-2026-116587", goJose)
		if f.Status != "fixed" || f.Fixed != "2026-12-12" {
			t.Errorf("a row fixed on 2026-12-12 stays so while 13.1.11 is not re-attested; got %+v", f)
		}
		notHeld(t, f)
	})
	t.Run("a fixed row the failed digest's report carries again", func(t *testing.T) {
		in := morning("2026-12-13", readBack(t, after))
		again := &in.Digests[0].Reports[0].Results[0]
		again.Vulnerabilities = append(again.Vulnerabilities, highOn("CVE-2026-111943", stdlib+"@v1.26.11"))
		f := rowOf(t, BuildStatus(in), grafanaRepo, "CVE-2026-111943", stdlib)
		if f.Status != "undecided" || f.Fixed != "" || f.Attestation != "not re-attested today" {
			t.Errorf("a fixed finding the failed digest's report carries again is undecided, marked \"not re-attested today\"; got %+v", f)
		}
		notHeld(t, f)
	})
	t.Run("a finding new on the failed digest, held from the day after", func(t *testing.T) {
		// the evening before without openfga's finding
		before := heldGrafanaMorning().Previous
		known := before.Findings[:0:0]
		for _, f := range before.Findings {
			if f.ID != "CVE-2026-137181" {
				known = append(known, f)
			}
		}
		before.Findings = known
		first := BuildStatus(morning("2026-12-11", before))
		f := rowOf(t, first, grafanaRepo, "CVE-2026-137181", openfga)
		if f.Status != "undecided" || f.FirstSeen != "2026-12-11T08:00:00Z" || f.Attestation != "not re-attested today" {
			t.Errorf("a finding new on the failed digest is undecided from its report, marked \"not re-attested today\"; got %+v", f)
		}
		notHeld(t, f)

		// 2026-12-12, the digest failed again: that row is held now
		f = rowOf(t, BuildStatus(morning("2026-12-12", readBack(t, first))), grafanaRepo, "CVE-2026-137181", openfga)
		if f.Status != "undecided" || f.FirstSeen != "2026-12-11T08:00:00Z" {
			t.Errorf("the day after the row is kept as published; got %+v", f)
		}
		if f.HeldSince != "2026-12-11" || f.HeldReason != "not re-attested today" {
			t.Errorf("the day after the row is held since \"2026-12-11\", the day it was drawn, \"not re-attested today\"; got %q, %q", f.HeldSince, f.HeldReason)
		}
		if f.Attestation != "not re-attested today" {
			t.Errorf("the day after the row keeps its attestation mark; got %q", f.Attestation)
		}
	})
	t.Run("a removed repository's row", func(t *testing.T) {
		in := heldGrafanaMorning()
		in.Removed = map[string]bool{drill: true}
		in.Previous.Findings = append(in.Previous.Findings, FindingClock{Repository: drill, ID: "CVE-2025-30204", Severity: "HIGH",
			Status: "removed", FirstSeen: "2026-10-18T22:38:56.822143423Z"})
		f := rowOf(t, BuildStatus(in), drill, "CVE-2025-30204", "")
		if f.Status != "removed" {
			t.Errorf("drill-app's row stays removed; got %+v", f)
		}
		notHeld(t, f)
	})
}

// A month's first run holds rows like any other (Req 6.63, 6.66): its
// previous status is the last one of the month before, so a row held there
// already keeps its day, and one computed there is held since that status's
// day. Invented, on the rows of the event: grafana 13.1.11 fails on
// 2026-12-31 and on 2027-01-01, the run that opens "Catalogue status
// 2027-01". December's last status holds CVE-2026-137181, in the digest's
// reports, and CVE-2026-111943, in none, since 2026-12-30; January's says so
// too, and 2026-12-31 for the thirteen others.
func TestBuildStatus_RowHeldOnAMonthsFirstRunKeepsItsDay(t *testing.T) {
	in := heldGrafanaMorning()
	in.Today, in.Month = "2027-01-01", "2027-01"
	in.Rollover = true
	in.PreviousIssue = 479
	in.Previous.GeneratedAt, in.Previous.Month = "2026-12-31T23:21:58Z", "2026-12"
	heldInDecember := map[string]bool{"CVE-2026-137181": true, "CVE-2026-111943": true}
	for i := range in.Previous.Findings {
		if f := &in.Previous.Findings[i]; heldInDecember[f.ID] {
			f.HeldSince, f.HeldReason = "2026-12-30", "not re-attested today"
		}
	}
	s := BuildStatus(in)
	if len(s.Findings) != 15 {
		t.Errorf("January's first status carries the fifteen rows; got %d", len(s.Findings))
	}
	for _, f := range s.Findings {
		want := "2026-12-31"
		if heldInDecember[f.ID] {
			want = "2026-12-30"
		}
		if f.HeldSince != want || f.HeldReason != "not re-attested today" {
			t.Errorf("%s on %s is held since %q, \"not re-attested today\"; got %q, %q", f.ID, f.Package, want, f.HeldSince, f.HeldReason)
		}
	}
}

// The status issue's open table says after a row's status that it is held,
// since when and why (Req 6.47, 6.63, 6.64 as amended 2026-12-11), and that
// a row drawn from a report alone was not re-attested today, which Req 6.63
// and 6.64 have asked for since 2026-12-06 and only the JSON said. On
// 2026-12-11 the table showed grafana's CVE-2026-111943 as "decided
// (affected)", like a row of that day. A row that is both held and marked
// says the held words alone, its mark being of an earlier day, a held row
// whose day is not known says no day, and a row computed that day reads as
// before. Invented, on the event's digest: the morning with no row published
// before, the day after it, 13.1.11 failed again or its arm64 scan missing,
// the previous status whose time does not parse, and 13.1.11 re-attested
// that morning.
func TestRenderStatusIssue_OpenRowSaysItIsHeldOrNotReattested(t *testing.T) {
	// nothing published before: the reports' three findings are new
	fresh := heldGrafanaMorning()
	fresh.Previous.Findings = nil
	fresh.Now = time.Date(2026, 12, 11, 8, 44, 50, 0, time.UTC)
	first := BuildStatus(fresh)
	// the day after, 13.1.11 failed again: the same three are held, marked
	dayAfter := heldGrafanaMorning()
	dayAfter.Today, dayAfter.Previous = "2026-12-12", readBack(t, first)
	// the day after, its arm64 report missing instead
	halfScanned := heldGrafanaMorning()
	halfScanned.Today, halfScanned.Previous = "2026-12-12", readBack(t, first)
	halfScanned.Digests[0].Reports = halfScanned.Digests[0].Reports[:1]
	halfScanned.Digests[0].Attestation, halfScanned.Digests[0].AttestationFailed = "attested earlier, not re-checked today", ""
	noDay := heldGrafanaMorning()
	noDay.Previous.GeneratedAt = "n/a"
	goodDay := heldGrafanaMorning()
	goodDay.Digests[0].Attestation, goodDay.Digests[0].AttestationFailed = "attested", ""
	goodDay.Digests[0].Document = doc(stmt("CVE-2026-21728", "fixed", "2026-12-10T23:00:00Z"))

	const (
		openfga = "| grafana | CVE-2026-137181 | golang/github.com/openfga/openfga |"
		stdlib  = "| grafana | CVE-2026-111943 | golang/stdlib |"
		tempo   = "| grafana | CVE-2026-21728 | golang/github.com/grafana/tempo |"
	)
	for _, c := range []struct {
		name   string
		status StatusData
		row    string // how the row starts, up to its package
		rest   string // the rest of it, its status cell third
	}{
		{"held, in no report", BuildStatus(heldGrafanaMorning()), stdlib,
			" HIGH | no | decided (affected), held since 2026-12-10, not re-attested today | 2026-10-21 | 2026-11-10 | n/a | n/a |"},
		{"held, in the failed digest's reports", BuildStatus(heldGrafanaMorning()), openfga,
			" HIGH | no | undecided, held since 2026-12-10, not re-attested today | 2026-12-02 | n/a | 9 / 90 | n/a |"},
		{"new on the failed digest, not held", first, openfga,
			" HIGH | no | undecided, not re-attested today | 2026-12-11 | n/a | 0 / 90 | n/a |"},
		{"held and marked, the reason once", BuildStatus(dayAfter), openfga,
			" HIGH | no | undecided, held since 2026-12-11, not re-attested today | 2026-12-11 | n/a | 1 / 90 | n/a |"},
		{"marked the day before, held for another reason", BuildStatus(halfScanned), openfga,
			" HIGH | no | undecided, held since 2026-12-11, not scanned completely today | 2026-12-11 | n/a | 1 / 90 | n/a |"},
		{"held, its day not known", BuildStatus(noDay), openfga,
			" HIGH | no | undecided, held, not re-attested today | 2026-12-02 | n/a | 9 / 90 | n/a |"},
		{"computed that day", BuildStatus(goodDay), tempo,
			" HIGH | no | decided (fixed) | 2026-08-05 | 2026-12-10 | n/a | fixed, as attested |"},
	} {
		t.Run(c.name, func(t *testing.T) {
			var rows []string
			for _, line := range strings.Split(RenderStatusIssue(c.status), "\n") {
				if strings.HasPrefix(line, c.row) {
					rows = append(rows, line)
				}
			}
			if want := []string{c.row + c.rest}; !reflect.DeepEqual(rows, want) {
				t.Errorf("the open table's row reads\n  %s\ngot\n  %s", want[0], strings.Join(rows, "\n  "))
			}
		})
	}
}
