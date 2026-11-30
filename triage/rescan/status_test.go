package rescan

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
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

// One document can hold, under one CVE id, a decision (not_affected, fixed or
// affected) scoped to one package and an under_investigation statement for
// another. The finding then reads as undecided from the under_investigation
// statement, and first seen is the open question's own clock: the earliest
// timestamp among the under_investigation statements. The decided statement's
// timestamp is a decision time for another package and never enters it,
// whatever the order of the statements in the document.
func TestReadDigest_NotAffectedAndUnderInvestigationUnderOneID(t *testing.T) {
	const cve = "CVE-2026-00014"
	const early, late = "2026-08-01T06:00:00Z", "2026-08-20T06:00:00Z"
	const pkgA, pkgB, pkgC = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0", "pkg:golang/example.com/c@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	type testCase struct {
		name          string
		statements    []VEXStatement
		wantFirstSeen string
		wantPkg       string // the package of the under_investigation statement read
	}
	cases := []testCase{}
	// a decided for package a, b under investigation: both orders, the
	// decision earlier and later than the open question
	for _, decided := range []string{"not_affected", "fixed", "affected"} {
		cases = append(cases,
			testCase{decided + " first and earlier", []VEXStatement{
				scoped(decided, early, pkgA), scoped("under_investigation", late, pkgB)}, late, pkgB},
			testCase{decided + " first and later", []VEXStatement{
				scoped(decided, late, pkgA), scoped("under_investigation", early, pkgB)}, early, pkgB},
			testCase{"under_investigation first, " + decided + " earlier", []VEXStatement{
				scoped("under_investigation", late, pkgB), scoped(decided, early, pkgA)}, late, pkgB},
			testCase{"under_investigation first, " + decided + " later", []VEXStatement{
				scoped("under_investigation", early, pkgB), scoped(decided, late, pkgA)}, early, pkgB},
		)
	}
	// b and c both under investigation: the earlier of the two, in either
	// order, and the statement read is the earlier one
	cases = append(cases,
		testCase{"two under_investigation, the earlier first", []VEXStatement{
			scoped("under_investigation", early, pkgB), scoped("under_investigation", late, pkgC)}, early, pkgB},
		testCase{"two under_investigation, the later first", []VEXStatement{
			scoped("under_investigation", late, pkgC), scoped("under_investigation", early, pkgB)}, early, pkgB},
	)
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			// This test reads the id as a whole; it is rewritten per package with the slice that keys rows per package.
			c := readDigestEveryPackage(doc(tc.statements...), cve, "2026-09-05T06:00:00Z")
			if !c.undecided {
				t.Errorf("an under_investigation statement means undecided; got %+v", c)
			}
			if c.decision != "" || c.decided != "" {
				t.Errorf("undecided carries no decision: got decision %q, decided %q", c.decision, c.decided)
			}
			if c.statement == nil || c.statement.Status != "under_investigation" ||
				len(c.statement.Products) != 1 || len(c.statement.Products[0].Subcomponents) != 1 ||
				c.statement.Products[0].Subcomponents[0].ID != tc.wantPkg {
				t.Errorf("the statement read is the under_investigation one for %s; got %+v", tc.wantPkg, c.statement)
			}
			if c.firstSeen != tc.wantFirstSeen {
				t.Errorf("first seen is the earliest under_investigation timestamp: want %s, got %s", tc.wantFirstSeen, c.firstSeen)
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

// One CVE id can carry statements for different packages, so two supported
// digests of one repository can read differently under it: one still has a
// package under investigation, the other holds only a decision for another
// package. The row is then undecided, and its first seen is the open
// question's own clock: the earliest first seen among the undecided digests
// only. A decided digest's first seen is a decision time for another package
// and enters only when no digest is undecided, whatever the order of the
// digests.
func TestBuildStatus_FirstSeenAcrossDigestsIsTheUndecidedDigestsOwn(t *testing.T) {
	const cve = "CVE-2026-00016"
	const decidedEarly, decidedLate = "2026-06-01T00:00:00Z", "2026-07-01T00:00:00Z"
	const openEarly, openLate = "2026-08-10T00:00:00Z", "2026-08-20T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	// a digest with a package under investigation reports the finding, a
	// digest with decisions only has it suppressed: present today either way
	digest := func(idx string, sts ...VEXStatement) SupportedDigest {
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: doc(sts...)}
		open := false
		for _, s := range sts {
			open = open || s.Status == "under_investigation"
		}
		if open {
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", []TrivyVuln{high(cve)}, nil)}
		} else {
			d.Reports = []TrivyReport{present("2026-09-05T06:00:00Z", nil, []TrivyVuln{high(cve)})}
		}
		return d
	}
	mixed := digest(valkeyIdx, scoped("not_affected", decidedEarly, pkgA), scoped("under_investigation", openLate, pkgB))
	decidedOnly := digest(compatIdx, scoped("not_affected", decidedEarly, pkgA))
	openEarlier := digest(compatIdx, scoped("under_investigation", openEarly, pkgB))
	decidedLater := digest(compatIdx, scoped("not_affected", decidedLate, pkgA))
	decidedFirst := digest(valkeyIdx, scoped("not_affected", decidedEarly, pkgA))

	for _, tc := range []struct {
		name          string
		digests       []SupportedDigest
		wantStatus    string
		wantFirstSeen string
		wantAge       *int // undecided only
	}{
		{"one digest undecided, one decided earlier: the undecided digest first",
			[]SupportedDigest{mixed, decidedOnly}, "undecided", openLate, days(16)},
		{"one digest undecided, one decided earlier: the decided digest first",
			[]SupportedDigest{decidedOnly, mixed}, "undecided", openLate, days(16)},
		{"both digests undecided: the earliest of the two, the later first",
			[]SupportedDigest{mixed, openEarlier}, "undecided", openEarly, days(26)},
		{"both digests undecided: the earliest of the two, the earlier first",
			[]SupportedDigest{openEarlier, mixed}, "undecided", openEarly, days(26)},
		{"no digest undecided: the earliest of all, the earlier first",
			[]SupportedDigest{decidedFirst, decidedLater}, "decided", decidedEarly, nil},
		{"no digest undecided: the earliest of all, the later first",
			[]SupportedDigest{decidedLater, decidedFirst}, "decided", decidedEarly, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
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

// A status row is keyed by repository and CVE id, and the statements under
// one id are scoped per package. A row published as decided for package a
// can therefore gain an open package b later, whose under_investigation
// statement carries its own first seen. The row is then undecided and its
// clock is the open question's own: first seen is the open statement's
// (today's evidence), not the published one, so package b is not aged from
// the day package a was first seen (the owner's decision of 2026-11-29; Req
// 6.46). A decision that lapsed on the same package is safe under this rule:
// the compiler carries that package's first seen forward in the open
// statement's own timestamp, so the earlier date stands either way.
// Everything else keeps the earlier of the two: a row published as undecided
// that is still undecided, and a row published as decided that is still
// decided, never move their first seen later.
func TestBuildStatus_PublishedDecisionGainingAnOpenPackageIsAgedFromThePackagesOwnDay(t *testing.T) {
	const cve = "CVE-2026-00034"
	const publishedFirstSeen, publishedDecided = "2026-07-01T00:00:00Z", "2026-07-05T00:00:00Z"
	const openEarlier, openLater = "2026-06-20T00:00:00Z", "2026-08-20T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	publishedDecision := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH",
		Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided}
	publishedOpen := FindingClock{Repository: grafanaRepo, ID: cve, Severity: "HIGH",
		Status: "undecided", FirstSeen: publishedFirstSeen}

	for _, tc := range []struct {
		name          string
		previous      FindingClock
		statements    []VEXStatement
		wantStatus    string
		wantFirstSeen string
		wantAge       *int // undecided only
	}{
		{"published decided, package b opens later: the open statement's own day",
			publishedDecision,
			[]VEXStatement{scoped("not_affected", publishedDecided, pkgA), scoped("under_investigation", openLater, pkgB)},
			"undecided", openLater, days(2)},
		// the controls: the earlier date stands
		{"published decided, the decision lapsed on the same package: its first seen carried in the open statement",
			publishedDecision,
			[]VEXStatement{scoped("under_investigation", publishedFirstSeen, pkgA)},
			"undecided", publishedFirstSeen, days(52)},
		{"published decided, the open statement is earlier than the published first seen",
			publishedDecision,
			[]VEXStatement{scoped("under_investigation", openEarlier, pkgA)},
			"undecided", openEarlier, days(63)},
		{"published undecided, still undecided with a later statement: the published first seen stands",
			publishedOpen,
			[]VEXStatement{scoped("under_investigation", openLater, pkgA)},
			"undecided", publishedFirstSeen, days(52)},
		{"published decided, still decided with a later statement: the published first seen stands",
			publishedDecision,
			[]VEXStatement{scoped("not_affected", publishedDecided, pkgA)},
			"decided", publishedFirstSeen, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(tc.previous)
			// an open package reports the finding, decisions only have it
			// suppressed: present today either way
			report := present("2026-08-22T06:00:00Z", nil, []TrivyVuln{high(cve)})
			if tc.wantStatus == "undecided" {
				report = present("2026-08-22T06:00:00Z", []TrivyVuln{high(cve)}, nil)
			}
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx,
				Document: doc(tc.statements...), Reports: []TrivyReport{report}}}
			f := clock(t, BuildStatus(in), grafanaRepo, cve)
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

// The open statement's own day replaces a decided row's published first seen
// only where a package really opened beside a standing decision. Two things
// must both hold: first seen is read from an open statement's own usable
// timestamp (not from the report-time fallback), and a decision still stands
// under the id in today's documents (a not_affected, fixed or affected
// statement for the id on a supported digest). The standing decision is what
// tells "another package opened" from "the decision is gone". In every other
// case the earlier of the two stands and first seen never moves later: a
// digest without a document, a document without a statement for the id, and
// a withdrawn decision whose open statement the compiler stamped today must
// not restart the clock of an old finding at age 0 (Req 6.46).
func TestBuildStatus_PublishedFirstSeenStandsWhereNoPackageOpened(t *testing.T) {
	const cve = "CVE-2026-00041"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z" // today's report: the fallback where no statement gives a first seen
	const compiledToday = "2026-08-22T05:00:00Z"
	const openLater = "2026-08-20T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	// a digest whose document holds decisions only has the finding
	// suppressed; any other digest (no document, no statement for the id, a
	// package under investigation) reports it: present today either way
	digest := func(idx string, document *VEXDocument) SupportedDigest {
		d := SupportedDigest{Repository: valkeyRepo, Digest: idx, Document: document}
		decidedOnly := document != nil && len(document.Statements) > 0
		if document != nil {
			for _, s := range document.Statements {
				decidedOnly = decidedOnly && s.Status != "under_investigation"
			}
		}
		if decidedOnly {
			d.Reports = []TrivyReport{present(reportStamp, nil, []TrivyVuln{high(cve)})}
		} else {
			d.Reports = []TrivyReport{present(reportStamp, []TrivyVuln{high(cve)}, nil)}
		}
		return d
	}
	decision := scoped("not_affected", publishedDecided, pkgA)

	for _, tc := range []struct {
		name          string
		digests       []SupportedDigest
		wantFirstSeen string
		wantAge       int
	}{
		{"the digest has no document today: the published first seen stands",
			[]SupportedDigest{digest(valkeyIdx, nil)},
			publishedFirstSeen, 174},
		{"the document has no statement for the id: the published first seen stands",
			[]SupportedDigest{digest(valkeyIdx, doc())},
			publishedFirstSeen, 174},
		{"one digest still decided, a second digest without a document: the published first seen stands",
			[]SupportedDigest{digest(valkeyIdx, doc(decision)), digest(compatIdx, nil)},
			publishedFirstSeen, 174},
		{"the decision was withdrawn, only an open statement stamped today remains: the published first seen stands",
			[]SupportedDigest{digest(valkeyIdx, doc(scoped("under_investigation", compiledToday, pkgA)))},
			publishedFirstSeen, 174},
		// the control: a package opened beside a standing decision
		{"the decision stands on one digest, package b opens on the other: the open statement's own day",
			[]SupportedDigest{digest(valkeyIdx, doc(decision)), digest(compatIdx, doc(scoped("under_investigation", openLater, pkgB)))},
			openLater, 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Severity: "HIGH",
				Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" {
				t.Errorf("status: want %q, got %q", "undecided", f.Status)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, f.FirstSeen)
			}
			switch {
			case f.AgeDays == nil:
				t.Errorf("age: want %d, got none", tc.wantAge)
			case *f.AgeDays != tc.wantAge:
				t.Errorf("age: want %d, got %d", tc.wantAge, *f.AgeDays)
			}
		})
	}
}

// A CVE id is one row for all supported digests of a repository, and while
// any digest is undecided the row publishes one open statement beside its
// first seen. That statement is the one first seen is taken from: the
// earliest under_investigation statement across the undecided digests,
// whatever the order of the digests, so the clock and the words beside it
// are read from the same statement and a reordered input publishes the same
// row. A decided digest's statement is never published on an undecided row,
// before or after the undecided digest: the row is open, and a decision
// beside an open clock would read as an answer nobody gave (Req 6.46, 6.47).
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
			[]SupportedDigest{earlier, decided}, openEarly, compatIdx},
		{"one digest undecided, one decided: the open statement, the decided digest first",
			[]SupportedDigest{decided, earlier}, openEarly, compatIdx},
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

// One document can hold, under one CVE id, decided statements for different
// packages that disagree: not_affected for package a and an accepted-risk
// exception (affected) for package b. The finding's decision is then the
// weakest answer, affected over not_affected over fixed (the order
// closeCovered grades by), never the earliest one: a shipped accepted risk
// must not disappear behind an earlier not_affected for another package. The
// decision time and the statement published are those of the earliest
// statement carrying that weakest status, whatever the order of the
// statements in the document.
func TestBuildStatus_DisagreeingDecisionsUnderOneIDReadAsTheWeakest(t *testing.T) {
	const cve = "CVE-2026-00015"
	const early, mid, late = "2026-08-04T00:00:00Z", "2026-08-10T00:00:00Z", "2026-08-20T00:00:00Z"
	const compiled = "2026-09-03T20:37:32Z" // an affected statement's own timestamp: the compile time, never its decision time
	const pkgA, pkgB, pkgC = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0", "pkg:golang/example.com/c@v1.0.0"
	// decidedFor is a statement of the given status for one package, decided
	// at the given time; its text names the package, so the published
	// decision shows which statement was read.
	decidedFor := func(status, at, pkg string) VEXStatement {
		var s VEXStatement
		if status == "affected" {
			s = affected(cve, compiled, at)
			s.ActionStatement = "decision for " + pkg
		} else {
			s = stmt(cve, status, at)
			s.ImpactStatement = "decision for " + pkg
		}
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	type testCase struct {
		name         string
		statements   []VEXStatement
		wantDecision string
		wantDecided  string
		wantPkg      string // the package of the statement the decision is read from
	}
	cases := []testCase{}
	// two decisions that disagree, the stronger for package a and the weaker
	// for package b: both document orders, the weaker earlier, later and at
	// the same time
	for _, pair := range [][2]string{{"affected", "not_affected"}, {"affected", "fixed"}, {"not_affected", "fixed"}} {
		weaker, stronger := pair[0], pair[1]
		for _, when := range []struct{ name, weakerAt, strongerAt string }{
			{weaker + " earlier", early, mid},
			{weaker + " later", mid, early},
			{"both at the same time", mid, mid},
		} {
			w, s := decidedFor(weaker, when.weakerAt, pkgB), decidedFor(stronger, when.strongerAt, pkgA)
			cases = append(cases,
				testCase{weaker + " and " + stronger + ": " + stronger + " first in the document, " + when.name,
					[]VEXStatement{s, w}, weaker, when.weakerAt, pkgB},
				testCase{weaker + " and " + stronger + ": " + weaker + " first in the document, " + when.name,
					[]VEXStatement{w, s}, weaker, when.weakerAt, pkgB},
			)
		}
	}
	// two statements carry the weakest status: the earlier of the two counts,
	// not the stronger statement before them and not the later weakest one
	na, b, c := decidedFor("not_affected", early, pkgA), decidedFor("affected", mid, pkgB), decidedFor("affected", late, pkgC)
	cases = append(cases,
		testCase{"two affected and an earlier not_affected, in time order", []VEXStatement{na, b, c}, "affected", mid, pkgB},
		testCase{"two affected and an earlier not_affected, in reverse time order", []VEXStatement{c, b, na}, "affected", mid, pkgB},
	)
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-09-05")
			in.Digests = []SupportedDigest{{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"},
				Document: doc(tc.statements...),
				Reports:  []TrivyReport{present("2026-09-05T06:20:00Z", nil, []TrivyVuln{high(cve)})}}}
			f := clock(t, BuildStatus(in), grafanaRepo, cve)
			if f.Status != "decided" {
				t.Errorf("decided statements only: the finding is decided; got status %q", f.Status)
			}
			if f.Decision != tc.wantDecision {
				t.Errorf("the weakest answer is the decision: want %q, got %q", tc.wantDecision, f.Decision)
			}
			if f.Decided != tc.wantDecided {
				t.Errorf("decided at the earliest %s statement's decision time: want %s, got %s", tc.wantDecision, tc.wantDecided, f.Decided)
			}
			wantStatement := "decision for " + tc.wantPkg
			if f.Attested == nil || f.Attested.Status != tc.wantDecision || f.Attested.Statement != wantStatement {
				t.Errorf("the statement published is the %s one for %s: want status %q, statement %q; got %+v",
					tc.wantDecision, tc.wantPkg, tc.wantDecision, wantStatement, f.Attested)
			}
		})
	}
}

// The digests of one repository can each hold, under one CVE id, a decision
// that disagrees with the other's: an accepted-risk exception (affected) on
// one digest and not_affected on the other. The row is keyed by repository
// and CVE id, so it shows one decision for both, and that is the weakest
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

// The standing decision that lets an open statement's own day replace a
// decided row's published first seen counts only on a digest that carries
// the finding today, reported or suppressed. A decided statement in the
// document of a digest whose reports no longer list the finding says nothing
// about today's finding: a fixed statement stays in such a document after
// the package was upgraded, and a not_affected one after the package left
// the image. Such a statement must not read as "another package opened
// beside a standing decision", so the published first seen stands and the
// open finding is not aged from the open statement's later day (Req 6.46).
func TestBuildStatus_StandingDecisionCountsOnlyOnADigestCarryingTheFindingToday(t *testing.T) {
	const cve = "CVE-2026-00045"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const reportStamp = "2026-08-22T06:00:00Z"
	const openLater = "2026-08-20T00:00:00Z"
	const pkgA, pkgB = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	// package b is open on the compat digest, which carries the finding today
	open := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx, Document: doc(scoped("under_investigation", openLater, pkgB)),
		Reports: []TrivyReport{present(reportStamp, []TrivyVuln{high(cve)}, nil)}}
	// decided is the plain digest with the decision for package a in its
	// document, and the given report beside it
	decided := func(report TrivyReport) SupportedDigest {
		return SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Document: doc(scoped("not_affected", publishedDecided, pkgA)),
			Reports: []TrivyReport{report}}
	}

	for _, tc := range []struct {
		name          string
		digests       []SupportedDigest
		wantDigests   []string
		wantFirstSeen string
		wantAge       int
	}{
		// the decision is still in the plain digest's document, its reports
		// list the finding neither as reported nor as suppressed
		{"the decided statement is on a digest not carrying the finding today: the published first seen stands",
			[]SupportedDigest{decided(present(reportStamp, nil, nil)), open},
			[]string{compatIdx}, publishedFirstSeen, 174},
		// the control: the plain digest has the finding suppressed by its
		// decision, so the decision stands beside the open package b
		{"the decided statement is on a digest carrying the finding today: the open statement's own day",
			[]SupportedDigest{decided(present(reportStamp, nil, []TrivyVuln{high(cve)})), open},
			[]string{valkeyIdx, compatIdx}, openLater, 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Severity: "HIGH",
				Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" {
				t.Errorf("status: want %q, got %q", "undecided", f.Status)
			}
			if !reflect.DeepEqual(f.Digests, tc.wantDigests) {
				t.Errorf("the digests carrying the finding today: want %v, got %v", tc.wantDigests, f.Digests)
			}
			if f.FirstSeen != tc.wantFirstSeen {
				t.Errorf("first seen: want %s, got %s", tc.wantFirstSeen, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != tc.wantAge {
				t.Errorf("age: want %d, got %s", tc.wantAge, intOrNA(f.AgeDays))
			}
		})
	}
}

// Two undecided digests can give the same first seen from different sources:
// one from an open statement's own timestamp, the other from its report
// (no document today). The row's first seen then counts as the open
// statement's own day, whatever the order of the digests, so a package that
// opened beside a standing decision is aged from that day and not from the
// decided row's published first seen (Req 6.46).
func TestBuildStatus_OwnDayWinsATieWithAReportFallback(t *testing.T) {
	const cve = "CVE-2026-00046"
	const publishedFirstSeen, publishedDecided = "2026-03-01T00:00:00Z", "2026-03-05T00:00:00Z"
	const tie = "2026-08-20T00:00:00Z" // the open statement's timestamp and the documentless digest's report time alike
	const pkgA, pkgB = "pkg:golang/example.com/a@v1.0.0", "pkg:golang/example.com/b@v1.0.0"
	scoped := func(status, ts, pkg string) VEXStatement {
		s := stmt(cve, status, ts)
		s.Products[0].Subcomponents = []VEXSubcomponent{{ID: pkg}}
		return s
	}
	// the decision for package a stands beside the open package b
	ownDay := SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx,
		Document: doc(scoped("not_affected", publishedDecided, pkgA), scoped("under_investigation", tie, pkgB)),
		Reports:  []TrivyReport{present("2026-08-22T06:00:00Z", []TrivyVuln{high(cve)}, nil)}}
	reportFallback := SupportedDigest{Repository: valkeyRepo, Digest: compatIdx,
		Reports: []TrivyReport{present(tie, []TrivyVuln{high(cve)}, nil)}}

	for _, tc := range []struct {
		name    string
		digests []SupportedDigest
	}{
		{"the own-day digest first", []SupportedDigest{ownDay, reportFallback}},
		{"the report-fallback digest first", []SupportedDigest{reportFallback, ownDay}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := policyInputs("2026-08-22")
			in.Previous = previousWith(FindingClock{Repository: valkeyRepo, ID: cve, Severity: "HIGH",
				Status: "decided", Decision: "not_affected", FirstSeen: publishedFirstSeen, Decided: publishedDecided})
			in.Digests = tc.digests
			f := clock(t, BuildStatus(in), valkeyRepo, cve)
			if f.Status != "undecided" {
				t.Errorf("status: want %q, got %q", "undecided", f.Status)
			}
			if f.FirstSeen != tie {
				t.Errorf("first seen: want the open statement's own day %s, got %s", tie, f.FirstSeen)
			}
			if f.AgeDays == nil || *f.AgeDays != 2 {
				t.Errorf("age: want 2, got %s", intOrNA(f.AgeDays))
			}
		})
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
	for _, want := range []string{"| grafana | CVE-2026-00031 | HIGH | yes | undecided |", "35 / 14", "| grafana | CVE-2026-00030 | HIGH | no | decided (affected) |", "2026-09-03", "fixed (1)"} {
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
