package rescan

import "testing"

// ---- F23: a later under_investigation corrects an earlier claim ----
//
// VEX is additive (the owner's decision of 2026-12-01): a published claim is
// never removed, a wrong one is corrected by a later statement. The worked
// example is CVE-2026-100349 on grafana: the source holds not_affected for
// kin-openapi at 13.1.7-alpine3.23 (2026-10-21), then an under_investigation
// for the same product and subcomponent (2026-12-01) whose status_notes give
// the reason. Trivy 0.76.1 reads the newest statement, so the finding is
// reported again, and the compiler derives a statement of its own for it:
// an affected (an exception) or an under_investigation (from the scan),
// dated with the finding's first seen.
//
// A source under_investigation strictly later than a not_affected or fixed
// for the same package is a correction: it and the claims it corrects are
// not the decision. What is left decides: a derived affected is decided at
// its action_statement_timestamp, a derived under_investigation is
// undecided, nothing left is undecided, and a claim later than the
// correction decides. Where the package is undecided, the statement read is
// the correction (the newest statement, the one Trivy reads), not the
// compiler's own under_investigation dated with first seen; only one naming
// a lapsed exception is read before it (TestReadDigest_TheLatestCorrection).
// First seen stays the earliest timestamp of all the package's statements,
// the corrected ones included: the clock does not restart. Today any
// under_investigation makes the package undecided for ever.

const (
	correctionCVE   = "CVE-2026-100349"
	kinOpenAPI      = "pkg:golang/github.com/getkin/kin-openapi"
	kinOpenAPIAt    = kinOpenAPI + "@v0.133.0"
	firstSeenDay    = "2026-09-30T00:00:00Z" // the finding's first seen, the date of what the compiler derives
	claimDay        = "2026-10-21T00:00:00Z" // the source's not_affected (or fixed)
	correctionDay   = "2026-12-01T00:00:00Z" // the source's correction
	exceptionDay    = "2026-12-01T06:00:00Z" // the derived affected's action_statement_timestamp
	laterClaimDay   = "2026-12-05T00:00:00Z" // a claim after the correction
	correctionNotes = "Correction of the not_affected of 2026-10-21: the claim no longer holds."
)

// onKin scopes a statement to kin-openapi, as the source names it (no
// version) or as the compiler derives it (with the version the scan read).
func onKin(s VEXStatement, subcomponent string) VEXStatement {
	s.Products[0].Subcomponents = []VEXSubcomponent{{ID: subcomponent}}
	return s
}
func sourceClaim(status, ts string) VEXStatement {
	return onKin(stmt(correctionCVE, status, ts), kinOpenAPI)
}
func sourceCorrection() VEXStatement {
	s := onKin(stmt(correctionCVE, "under_investigation", correctionDay), kinOpenAPI)
	s.StatusNotes = correctionNotes
	return s
}
func derivedAffected() VEXStatement {
	s := onKin(affected(correctionCVE, firstSeenDay, exceptionDay), kinOpenAPIAt)
	s.ActionStatement = "accepted: the exception for the corrected claim. Expires: 2027-03-01."
	return s
}
func derivedOpen() VEXStatement {
	return onKin(stmt(correctionCVE, "under_investigation", firstSeenDay), kinOpenAPIAt)
}

func TestReadDigest_ALaterUnderInvestigationCorrectsAnEarlierClaim(t *testing.T) {
	for _, tc := range []struct {
		name          string
		statements    []VEXStatement
		wantUndecided bool
		wantDecision  string
		wantDecided   string
		wantFirstSeen string
		wantStatement string // status and timestamp of the statement read; "" where the case does not pin it
	}{
		{"not_affected corrected, the derived affected decides",
			[]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection(), derivedAffected()},
			false, "affected", exceptionDay, firstSeenDay, "affected " + firstSeenDay},
		{"the same, whatever the document order",
			[]VEXStatement{derivedAffected(), sourceCorrection(), sourceClaim("not_affected", claimDay)},
			false, "affected", exceptionDay, firstSeenDay, "affected " + firstSeenDay},
		{"fixed corrected, the derived affected decides",
			[]VEXStatement{sourceClaim("fixed", claimDay), sourceCorrection(), derivedAffected()},
			false, "affected", exceptionDay, firstSeenDay, "affected " + firstSeenDay},
		// changed: this case pinned the derived under_investigation as the
		// statement read; it is now the correction, as Trivy reads it
		{"not_affected corrected, the derived under_investigation leaves it open, the correction is read",
			[]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection(), derivedOpen()},
			true, "", "", firstSeenDay, "under_investigation " + correctionDay},
		{"not_affected corrected, nothing left is undecided",
			[]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection()},
			true, "", "", claimDay, ""},
		{"a claim after the correction decides",
			[]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection(), derivedAffected(), sourceClaim("fixed", laterClaimDay)},
			false, "fixed", laterClaimDay, firstSeenDay, "fixed " + laterClaimDay},
		{"a claim after the correction decides, nothing derived",
			[]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection(), sourceClaim("fixed", laterClaimDay)},
			false, "fixed", laterClaimDay, claimDay, "fixed " + laterClaimDay},
		// today's rule, unchanged: an under_investigation with no earlier
		// claim, or one not strictly later than the claim, is open
		{"an under_investigation before the claim stays open",
			[]VEXStatement{derivedOpen(), sourceClaim("not_affected", claimDay)},
			true, "", "", firstSeenDay, "under_investigation " + firstSeenDay},
		{"an under_investigation at the claim's own time is no correction",
			[]VEXStatement{sourceClaim("not_affected", claimDay), onKin(stmt(correctionCVE, "under_investigation", claimDay), kinOpenAPI)},
			true, "", "", claimDay, "under_investigation " + claimDay},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := readDigest(doc(tc.statements...), correctionCVE, kinOpenAPIAt, "2026-12-01T06:20:00Z")
			if c.undecided != tc.wantUndecided {
				t.Errorf("undecided: want %v, got %v (%+v)", tc.wantUndecided, c.undecided, c)
			}
			if c.decision != tc.wantDecision || c.decided != tc.wantDecided {
				t.Errorf("decision: want %q at %q, got %q at %q", tc.wantDecision, tc.wantDecided, c.decision, c.decided)
			}
			if c.firstSeen != tc.wantFirstSeen {
				t.Errorf("first seen is the earliest of all the package's statements, the corrected ones included: want %s, got %s", tc.wantFirstSeen, c.firstSeen)
			}
			if tc.wantStatement != "" {
				got := ""
				if c.statement != nil {
					got = c.statement.Status + " " + c.statement.Timestamp
				}
				if got != tc.wantStatement {
					t.Errorf("the statement read: want %q, got %q", tc.wantStatement, got)
				}
			}
			if c.statement != nil && c.statement.StatusNotes == correctionNotes && !tc.wantUndecided {
				t.Errorf("the correction is not the statement of a decided package; got %+v", c.statement)
			}
		})
	}
}

// The status row of the worked example, with its neighbours: another
// package of the same id and another id, each with only a not_affected,
// keep their decisions.
func TestBuildStatus_ACorrectedClaimReopensTheRowWithoutRestartingItsClock(t *testing.T) {
	const otherPkg = "pkg:golang/example.com/other"
	const otherCVE = "CVE-2026-100351"
	neighbours := []VEXStatement{
		onKin(stmt(correctionCVE, "not_affected", claimDay), otherPkg),
		onKin(stmt(otherCVE, "not_affected", claimDay), kinOpenAPI),
	}
	build := func(derived VEXStatement) StatusData {
		in := policyInputs("2026-12-01")
		in.Digests = []SupportedDigest{{
			Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13.1.7-alpine3.23"},
			Document: doc(append([]VEXStatement{sourceClaim("not_affected", claimDay), sourceCorrection(), derived}, neighbours...)...),
			Reports: []TrivyReport{present("2026-12-01T06:20:00Z",
				[]TrivyVuln{highOn(correctionCVE, kinOpenAPIAt)},
				[]TrivyVuln{highOn(correctionCVE, otherPkg+"@v1.0.0"), highOn(otherCVE, kinOpenAPIAt)})},
		}}
		return BuildStatus(in)
	}
	neighboursKeepTheirDecisions := func(t *testing.T, s StatusData) {
		t.Helper()
		for _, n := range []struct{ cve, pkg string }{{correctionCVE, otherPkg}, {otherCVE, kinOpenAPI}} {
			f, ok := packageClock(s, grafanaRepo, n.cve, n.pkg)
			if !ok || f.Status != "decided" || f.Decision != "not_affected" || f.Decided != claimDay {
				t.Errorf("%s %s keeps its not_affected of %s; got %+v (found %v)", n.cve, n.pkg, claimDay, f, ok)
			}
		}
	}

	t.Run("the derived affected decides", func(t *testing.T) {
		s := build(derivedAffected())
		f, ok := packageClock(s, grafanaRepo, correctionCVE, kinOpenAPI)
		if !ok {
			t.Fatalf("no row for %s %s in %+v", correctionCVE, kinOpenAPI, s.Findings)
		}
		if f.Status != "decided" || f.Decision != "affected" || f.Decided != exceptionDay {
			t.Errorf("decided affected at the action_statement_timestamp %s; got %+v", exceptionDay, f)
		}
		if f.FirstSeen != firstSeenDay {
			t.Errorf("first seen does not restart: want %s, got %s", firstSeenDay, f.FirstSeen)
		}
		if f.DaysToDecision == nil || *f.DaysToDecision != 62 || f.AgeDays != nil {
			t.Errorf("62 days from first seen to the decision, no age; got %+v", f)
		}
		if f.Attested == nil || f.Attested.Status != "affected" {
			t.Errorf("the attested decision is the derived affected; got %+v", f.Attested)
		}
		neighboursKeepTheirDecisions(t, s)
	})

	// changed: this subtest pinned the derived statement as the attested
	// one; the correction is now the statement read
	t.Run("the derived under_investigation leaves the row open, the correction is attested", func(t *testing.T) {
		s := build(derivedOpen())
		f, ok := packageClock(s, grafanaRepo, correctionCVE, kinOpenAPI)
		if !ok {
			t.Fatalf("no row for %s %s in %+v", correctionCVE, kinOpenAPI, s.Findings)
		}
		if f.Status != "undecided" || f.Decision != "" || f.Decided != "" {
			t.Errorf("undecided, no decision; got %+v", f)
		}
		if f.FirstSeen != firstSeenDay || f.AgeDays == nil || *f.AgeDays != 62 {
			t.Errorf("first seen does not restart, age 62 days; got %+v", f)
		}
		if f.Attested == nil || f.Attested.Status != "under_investigation" || f.Attested.Notes != correctionNotes {
			t.Errorf("the open statement read is the correction, not the derived one; got %+v", f.Attested)
		}
		neighboursKeepTheirDecisions(t, s)
	})
}

// ---- F23: a re-claim corrected again ----
//
// The worked example continued: the not_affected of 2026-10-21 is corrected
// on 2026-12-01, claimed again on 2026-12-05 and corrected again on
// 2026-12-10. Trivy 0.76.1 (measured) reads the newest statement for the
// finding; at one and the same instant the array order decides (measured:
// not_affected first, then under_investigation, suppressed; the other
// order, reported). readDigest agrees: the latest correction later than the
// latest claim leaves the package undecided and is the statement read, a
// claim strictly later than it decides, a claim at its very instant is not
// cancelled by it (strictly earlier only) and meets it by array order. An
// under_investigation the compiler wrote naming a lapsed exception says why
// the finding is reported again and is read before the correction.

const (
	secondCorrectionDay   = "2026-12-10T00:00:00Z" // the correction of the re-claim
	secondCorrectionNotes = "Correction of the not_affected of 2026-12-05: the claim no longer holds."
	lapseNotes            = "accepted-risk exception (accept, decided 2026-12-01) expired on 2026-12-08; the finding is still listed in this digest's attested scan report (scan.json); awaiting a new decision"
)

func secondCorrection() VEXStatement {
	s := onKin(stmt(correctionCVE, "under_investigation", secondCorrectionDay), kinOpenAPI)
	s.StatusNotes = secondCorrectionNotes
	return s
}

// derivedLapse is the compiler's under_investigation for a finding whose
// exception expired (compile-vex, Req 6.41): dated with first seen, its
// notes naming the lapse.
func derivedLapse() VEXStatement {
	s := derivedOpen()
	s.StatusNotes = lapseNotes
	return s
}

func TestReadDigest_TheLatestCorrection(t *testing.T) {
	claim := func() VEXStatement { return sourceClaim("not_affected", claimDay) }
	reClaim := func() VEXStatement { return sourceClaim("not_affected", laterClaimDay) }
	for _, tc := range []struct {
		name          string
		statements    []VEXStatement
		wantUndecided bool
		wantDecision  string
		wantDecided   string
		wantFirstSeen string
		wantStatement string // status and timestamp of the statement read
		wantNotes     string // its status_notes
	}{
		// (1) the re-claim corrected again
		{"a re-claim corrected again: undecided, the latest correction is read",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), secondCorrection(), derivedOpen()},
			true, "", "", firstSeenDay, "under_investigation " + secondCorrectionDay, secondCorrectionNotes},
		{"the same, whatever the document order",
			[]VEXStatement{derivedOpen(), secondCorrection(), reClaim(), sourceCorrection(), claim()},
			true, "", "", firstSeenDay, "under_investigation " + secondCorrectionDay, secondCorrectionNotes},
		{"the same, nothing derived: the latest correction, not the earliest",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), secondCorrection()},
			true, "", "", claimDay, "under_investigation " + secondCorrectionDay, secondCorrectionNotes},
		// (2) the re-claim stands
		{"a re-claim after the correction, not corrected again: it decides",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), derivedOpen()},
			false, "not_affected", laterClaimDay, firstSeenDay, "not_affected " + laterClaimDay, ""},
		{"the same, nothing derived",
			[]VEXStatement{claim(), sourceCorrection(), reClaim()},
			false, "not_affected", laterClaimDay, claimDay, "not_affected " + laterClaimDay, ""},
		// (3) the lapse is read before the correction
		{"an expired exception: the under_investigation naming the lapse is read, not the correction",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), secondCorrection(), derivedLapse()},
			true, "", "", firstSeenDay, "under_investigation " + firstSeenDay, lapseNotes},
		{"the same with one correction",
			[]VEXStatement{claim(), sourceCorrection(), derivedLapse()},
			true, "", "", firstSeenDay, "under_investigation " + firstSeenDay, lapseNotes},
		// (4) strictly earlier only: a claim at the correction's instant,
		// before it in the array, is not cancelled and decides (Trivy:
		// suppressed)
		{"a claim at the correction's very instant, first in the array, is not cancelled",
			[]VEXStatement{claim(), sourceClaim("fixed", correctionDay), sourceCorrection()},
			false, "fixed", correctionDay, claimDay, "fixed " + correctionDay, ""},
		// (5) a decided statement at the latest correction's instant: the
		// array order decides, as in Trivy
		{"a claim at the latest correction's instant, before it in the array: decided (Trivy: suppressed)",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), sourceClaim("not_affected", secondCorrectionDay), secondCorrection()},
			false, "not_affected", secondCorrectionDay, claimDay, "not_affected " + secondCorrectionDay, ""},
		{"a claim at the latest correction's instant, after it in the array: undecided (Trivy: reported)",
			[]VEXStatement{claim(), sourceCorrection(), reClaim(), secondCorrection(), sourceClaim("not_affected", secondCorrectionDay)},
			true, "", "", claimDay, "under_investigation " + secondCorrectionDay, secondCorrectionNotes},
		{"a claim at the only correction's instant, after it in the array: undecided (Trivy: reported)",
			[]VEXStatement{claim(), sourceCorrection(), sourceClaim("not_affected", correctionDay)},
			true, "", "", claimDay, "under_investigation " + correctionDay, correctionNotes},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := readDigest(doc(tc.statements...), correctionCVE, kinOpenAPIAt, "2026-12-11T06:20:00Z")
			if c.undecided != tc.wantUndecided {
				t.Errorf("undecided: want %v, got %v (%+v)", tc.wantUndecided, c.undecided, c)
			}
			if c.decision != tc.wantDecision || c.decided != tc.wantDecided {
				t.Errorf("decision: want %q at %q, got %q at %q", tc.wantDecision, tc.wantDecided, c.decision, c.decided)
			}
			if c.firstSeen != tc.wantFirstSeen {
				t.Errorf("first seen is the earliest of all the package's statements: want %s, got %s", tc.wantFirstSeen, c.firstSeen)
			}
			got, notes := "", ""
			if c.statement != nil {
				got, notes = c.statement.Status+" "+c.statement.Timestamp, c.statement.StatusNotes
			}
			if got != tc.wantStatement || notes != tc.wantNotes {
				t.Errorf("the statement read: want %q (notes %q), got %q (notes %q)", tc.wantStatement, tc.wantNotes, got, notes)
			}
		})
	}
}
