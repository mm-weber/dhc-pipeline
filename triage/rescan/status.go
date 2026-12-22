// The clocks and the status issue (task 10.4; Req 6.46, 6.47). BuildStatus
// reads, for every finding within the decision aperture on every supported
// digest, first seen and decided from the attested OpenVEX statements, and
// fixed as the first day the finding was absent, reported and suppressed
// alike, from every supported digest of its repository, carried forward
// from the previously published status data. It is pure data in, data out;
// the command and the workflow do the reading and the publishing.
package rescan

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
	"time"
)

// ---- OpenVEX (subset the compiler writes) ----
type VEXDocument struct {
	ID         string         `json:"@id"`
	Timestamp  string         `json:"timestamp,omitempty"`
	Statements []VEXStatement `json:"statements"`
}
type VEXStatement struct {
	Vulnerability            VEXVulnerability `json:"vulnerability"`
	Products                 []VEXProduct     `json:"products,omitempty"`
	Status                   string           `json:"status"`
	Timestamp                string           `json:"timestamp"`
	LastUpdated              string           `json:"last_updated,omitempty"`
	ActionStatementTimestamp string           `json:"action_statement_timestamp,omitempty"`
	// The decision in the statement's own words (task 15.9): what the
	// published status carries beside the clock.
	Justification   string `json:"justification,omitempty"`
	ImpactStatement string `json:"impact_statement,omitempty"`
	ActionStatement string `json:"action_statement,omitempty"`
	StatusNotes     string `json:"status_notes,omitempty"`
}
type VEXVulnerability struct {
	Name string `json:"name"`
}

// UnmarshalJSON accepts both spellings OpenVEX allows: an object with a name,
// or the bare identifier string.
func (v *VEXVulnerability) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err == nil {
		v.Name = s
		return nil
	}
	var o struct {
		Name string `json:"name"`
	}
	if err := json.Unmarshal(b, &o); err != nil {
		return err
	}
	v.Name = o.Name
	return nil
}

type VEXProduct struct {
	ID            string            `json:"@id"`
	Subcomponents []VEXSubcomponent `json:"subcomponents,omitempty"`
}
type VEXSubcomponent struct {
	ID string `json:"@id"`
}

func ParseVEX(data []byte) (VEXDocument, error) {
	var d VEXDocument
	if err := json.Unmarshal(data, &d); err != nil {
		return VEXDocument{}, err
	}
	return d, nil
}

// ---- inputs ----

// SupportedDigest is one tag-referenced digest of the supported set with what
// today's rescan produced for it: the document it attested (nil when the
// digest was skipped) and the scan reports of its platform manifests (none
// when it was not scanned).
type SupportedDigest struct {
	Repository string
	Digest     string
	Tags       []string
	Manifests  []string // its platform manifest digests, from the enumeration
	Platforms  []string // its platforms (os/arch), from the enumeration, in order (Req 6.61)
	Document   *VEXDocument
	Reports    []TrivyReport
	// Attestation is what the re-attestation record says of the digest
	// (F69, Req 6.64): one of the record's words, DigestAttested,
	// DigestAttestedEarlier, DigestNotAttested, DigestAttestationUnknown or
	// DigestNotReattestedToday; AttestationFailed is the failed step of the
	// last.
	Attestation       string
	AttestationFailed string
	// ReportsKept is the record's reports_kept: how many of the digest's
	// attested scan reports were kept because today's scan found the same
	// (Req 6.42 as amended 2026-12-21).
	ReportsKept int
}

type StatusInputs struct {
	Today string    // YYYY-MM-DD, UTC
	Now   time.Time // the build's time; zero means time.Now()
	Run   string    // the run's URL, informational
	// SourceURL is the base under which the repository's files are served
	// ("<server>/<owner>/<repo>/blob/<ref>"); with it, the files a
	// statement's notes name become links (task 15.9). Empty: no file links.
	SourceURL string
	// HandStatements names the CVEs with a hand-written statement under
	// triage/vex/, so the page can link the source of a fixed or
	// not_affected decision; nil: none linked.
	HandStatements map[string]bool
	Aperture       []string
	Ceilings       map[string]int // severity -> days (catalogue-policy.yaml triage.ceilings)
	KEVCeiling     int            // days (triage.kev_ceiling)
	KEV            map[string]bool
	Digests        []SupportedDigest
	Previous       *StatusData // the previously published status data, nil on the first run
	// Month is the UTC month the status issue covers (YYYY-MM, Req 6.66);
	// empty: no month named. Rollover starts that month: the previous rows
	// with status fixed stay in the previous month's issue and are dropped
	// before the clocks are computed, so the month starts from the previous
	// status's open findings only. The previous rows with status removed and
	// the rows of a repository in Removed stay behind the same way, leaving
	// no first seen (Req 6.66 as amended 2026-12-06, 6.68). PreviousIssue is
	// the issue the month continues, 0 for none; on a rollover it heads the
	// earlier months the body links, with the previous status's month, and
	// the previous status's list follows (Req 6.66 as amended 2026-12-06).
	Month         string
	Rollover      bool
	PreviousIssue int
	// Removed names the repositories the policy file's removed list names and no current definition publishes to (Req 6.68); nil: none.
	// A previous row shown as removed whose repository is not in it is read as undecided or decided again, outside a rollover.
	Removed map[string]bool
}

// The re-attestation record's words for a digest (F69, F71; Req 6.63,
// 6.64). LoadReattestRecord (cmd/internal/inputs) reads each from the
// digest's own line of scripts/reattest.sh's reattest.jsonl into
// SupportedDigest.Attestation; the status data and the catalogue page show
// it as written. page.html.tmpl compares with the literal "attested" and
// writes "attested" or "not attested" for older data that has no word.
const (
	// DigestAttested: a line with neither "failed" nor "skipped", the
	// closing line of a digest re-attested today or found unchanged.
	DigestAttested = "attested"
	// DigestNotReattestedToday: a line with "failed", the digest's
	// re-attestation failed today (Req 6.63); the step it names is
	// AttestationFailed. It is also the mark of a finding row read from
	// today's report alone (FindingClock.Attestation).
	DigestNotReattestedToday = "not re-attested today"
	// DigestAttestedEarlier: a line with "skipped", the digest not
	// scanned completely today, whose openvex_before.index.openvex is 1 or
	// more: the registry shows an OpenVEX attestation on it (Req 6.64).
	DigestAttestedEarlier = "attested earlier, not re-checked today"
	// DigestNotAttested: a skip line whose openvex_before.index.openvex is
	// 0: the registry shows none (Req 6.64).
	DigestNotAttested = "not attested"
	// DigestAttestationUnknown: a skip line whose
	// openvex_before.index.openvex is -1 or absent: the registry could not
	// say (Req 6.64).
	DigestAttestationUnknown = "not re-checked, attestation unknown"
)

// The other reasons a finding is held at its last published clocks, beside
// DigestNotReattestedToday (FindingClock.HeldReason; Req 6.63, 6.64 as
// amended 2026-12-11). The reason is the repository's, whichever of its
// digests carries the finding.
const (
	// HeldNotScannedCompletely: a supported digest of the repository was not
	// scanned completely today. Where the re-attestation of one failed too,
	// it follows that reason: "not re-attested today, not scanned completely
	// today".
	HeldNotScannedCompletely = "not scanned completely today"
	// HeldNoSupportedDigest: the enumeration lists no supported digest of the
	// repository today, so nothing of it was looked at.
	HeldNoSupportedDigest = "no supported digest today"
)

// ---- the published data (metrics.json) ----

const StatusSchemaVersion = 1

// StatusMarker is the hidden marker the workflow finds the status issue by.
const StatusMarker = "<!-- catalogue-status -->"

// StatusMonthMarker is the second hidden marker, the month the issue covers,
// as scripts/status-issue.sh reads it (Req 6.66).
const StatusMonthMarker = "<!-- catalogue-status-month: %s -->"

// Revocation is one entry of triage/revocations.yaml (Req 9.5), read from the
// JSON scripts/check-revocations.sh derives from it. The status issue lists
// every entry (task 13.3) so whoever reads the status sees what was
// withdrawn, why, and what replaced it.
type Revocation struct {
	Image       string `json:"image"`
	Digest      string `json:"digest"`
	Reason      string `json:"reason"`
	Replacement string `json:"replacement"`
	Withdrawal  string `json:"withdrawal,omitempty"`
	Tombstone   string `json:"tombstone,omitempty"`
	Advisory    string `json:"advisory"`
	Date        string `json:"date"`
}

type StatusData struct {
	SchemaVersion int              `json:"schema_version"`
	GeneratedAt   string           `json:"generated_at"`
	Month         string           `json:"month,omitempty"` // YYYY-MM, the month the issue covers (Req 6.66)
	Run           string           `json:"run,omitempty"`
	Policy        StatusPolicy     `json:"policy"`
	Repositories  []RepoStatus     `json:"repositories"`
	Findings      []FindingClock   `json:"findings"`
	Aggregates    StatusAggregates `json:"aggregates"`
	Revocations   []Revocation     `json:"revocations"`
	// Support is the support statement as declared in catalogue-policy.yaml
	// (triage.support, Req 6.49), read through scripts/triage-policy.sh and
	// published here so the statement and the clocks it scopes cannot
	// disagree (review D7). nil when the tool was not given one.
	Support *SupportStatement `json:"support,omitempty"`
	// SupersededTags counts the catalogue tags the enumeration marked
	// superseded (referenced, scanned and attested, outside the supported
	// set): the support statement's other half, as a number (task 15.8).
	SupersededTags int `json:"superseded_tags"`
	// Provenance is the provenance coverage the day's check measured (Req
	// 2.29, 2.30), as the status tool loaded it; nil when it was given none.
	Provenance *ProvenanceStatus `json:"provenance,omitempty"`
	// PreviousIssue is the earlier month's status issue the month continues,
	// the first of EarlierIssues. It is published data (F72 follow-up): the
	// workflow passes --previous-issue only on the rollover day, so the next
	// days carry it forward from the previous status; absent when 0. The body
	// writes the line of earlier months when it or EarlierIssues names an
	// issue (Req 6.66 as amended 2026-12-06).
	PreviousIssue int `json:"previous_issue,omitempty"`
	// EarlierIssues are the earlier months' status issues the body links on
	// one line, newest first: "Earlier months: #479 (2026-12), #151" (Req
	// 6.66 as amended 2026-12-06); absent when none. Data with a
	// PreviousIssue and no EarlierIssues (built by hand, or published before
	// the list) counts as the list of that one number without a month. The
	// list alone writes the line, with or without a PreviousIssue.
	EarlierIssues []EarlierIssue `json:"earlier_issues,omitempty"`
}

// EarlierIssue is one earlier month's status issue: its number and, where the
// status it was published in named one, its month (YYYY-MM).
type EarlierIssue struct {
	Number int    `json:"number"`
	Month  string `json:"month,omitempty"`
}

// SupportStatement names the supported set and what a superseded digest
// keeps; both sentences are the policy file's, verbatim.
type SupportStatement struct {
	SupportedSet string `json:"supported_set"`
	Superseded   string `json:"superseded"`
}

// ProvenanceStatus is the coverage the rescan's provenance check measured
// over the supported digests and their platform manifests (Req 2.29), or,
// with the mode off, the statement that nothing was verified (Req 2.30).
type ProvenanceStatus struct {
	Mode      string   `json:"mode"` // off | report | required, the policy file's release.provenance
	Covered   int      `json:"covered"`
	Total     int      `json:"total"`
	Uncovered []string `json:"uncovered"` // the references not covered, in the order the check printed them
}

// Definition is one definition directory as the catalogue page draws it
// (Req 6.61): its name, whether the active set lists it, the repository it
// publishes to and the tags it declares. Read from the list the status step
// derives through definition-lib.sh, never from YAML here.
type Definition struct {
	Name       string
	Active     bool
	Repository string
	Tags       []string
}

// Expiry is one accepted-risk exception the lint reports as lapsing within
// the warning window, or lapsed, attributed to the definition whose
// exception file carries it (Req 6.10, 6.61).
type Expiry struct {
	Definition string
	Lapsed     bool
	Message    string
}
type StatusPolicy struct {
	Aperture   []string       `json:"aperture"`
	Ceilings   map[string]int `json:"ceilings_days"`
	KEVCeiling int            `json:"kev_ceiling_days"`
}
type RepoStatus struct {
	Repository string         `json:"repository"`
	Digests    []DigestStatus `json:"digests"`
}
type DigestStatus struct {
	Digest    string   `json:"digest"`
	Tags      []string `json:"tags"`
	Platforms []string `json:"platforms,omitempty"` // os/arch per platform manifest (task 15.8)
	Scanned   bool     `json:"scanned"`             // at least one platform manifest report today
	Document  bool     `json:"document"`            // a compiled document today
	// Attestation is the re-attestation record's word for the digest, and
	// AttestationFailed the failed step when it was not re-attested today
	// (F69, Req 6.64). Document stays for the reader of older data.
	Attestation       string `json:"attestation,omitempty"`
	AttestationFailed string `json:"attestation_failed,omitempty"`
	// ReportsKept is how many of the digest's attested scan reports were
	// kept because that day's scan found the same, so re-checked that day
	// (Req 6.42 as amended 2026-12-21); absent when none was.
	ReportsKept int `json:"reports_kept,omitempty"`
	// Admitted is the day's admission proof for this digest (verify-catalogue,
	// Req 2.23): true when the verification policy admitted it, false when it
	// did not, absent when no proof was read (task 15.8).
	Admitted *bool `json:"admitted,omitempty"`
}

// FindingClock is one finding's stopwatch in one repository, over that
// repository's supported digests.
type FindingClock struct {
	Repository string   `json:"repository"`
	ID         string   `json:"id"`
	Package    string   `json:"package,omitempty"` // the purl without version, qualifiers and subpath; empty where the report names none
	Severity   string   `json:"severity"`
	KEV        bool     `json:"kev"`
	Digests    []string `json:"digests,omitempty"`  // supported digests carrying it today
	Status     string   `json:"status"`             // undecided | decided | fixed | removed (a repository on the removed list, not fixed; Req 6.68)
	Decision   string   `json:"decision,omitempty"` // affected | not_affected | fixed, once decided
	FirstSeen  string   `json:"first_seen"`         // the statement timestamp, never later than published before
	Decided    string   `json:"decided,omitempty"`  // action_statement_timestamp (affected) or the statement timestamp
	Fixed      string   `json:"fixed,omitempty"`    // YYYY-MM-DD: the first day absent from every supported digest of the repository
	// Attestation marks a row read from today's report alone because the
	// only digests carrying it are ones the re-attestation record does not
	// call attested, failed or skipped, and no previous row exists or the
	// previous row says fixed (F69, F71; Req 6.63, 6.64 as amended
	// 2026-12-06): "not re-attested today". The mark is kept on a row held
	// from the previous one, its only digests still not called attested,
	// and on a row carried forward while its repository is not looked at
	// completely today; a row that turns fixed carries none. Absent
	// otherwise.
	Attestation string `json:"attestation,omitempty"`

	// HeldSince and HeldReason mark a row held at its last published clocks
	// because its repository was not looked at completely today (Req 6.63,
	// 6.64 as amended 2026-12-11): the day those clocks were last computed
	// (YYYY-MM-DD) and why they were not computed today. Example: on
	// 2026-12-11 the re-attestation of grafana 13.1.11 failed, so its
	// CVE-2026-137181 kept the row of the status of 2026-12-10: held since
	// "2026-12-10", "not re-attested today". Absent on every other row.
	HeldSince  string `json:"held_since,omitempty"`
	HeldReason string `json:"held_reason,omitempty"`

	// Attested is the decision as the statement the clock was read from
	// states it (Req 6.47 as amended; task 15.9); carried forward for a
	// finding absent today, absent for one that never had a statement.
	Attested *AttestedDecision `json:"attested,omitempty"`

	AgeDays        *int `json:"age_days,omitempty"`     // undecided only: today minus first seen
	CeilingDays    *int `json:"ceiling_days,omitempty"` // undecided only: the KEV ceiling if listed, else the severity's
	OverCeiling    bool `json:"over_ceiling"`
	DaysToDecision *int `json:"days_to_decision,omitempty"`
	DaysToFix      *int `json:"days_to_fix,omitempty"`
}
type StatusAggregates struct {
	Findings             int      `json:"findings"`
	Undecided            int      `json:"undecided"`
	OverCeiling          int      `json:"over_ceiling"`
	Decided              int      `json:"decided"`
	Fixed                int      `json:"fixed"`
	OldestUndecidedDays  *int     `json:"oldest_undecided_days,omitempty"`
	MedianDaysToDecision *float64 `json:"median_days_to_decision,omitempty"`
	MedianDaysToFix      *float64 `json:"median_days_to_fix,omitempty"`
}

func ParseStatus(data []byte) (StatusData, error) {
	var s StatusData
	if err := json.Unmarshal(data, &s); err != nil {
		return StatusData{}, err
	}
	return s, nil
}

// ---- time helpers: the clocks count whole days in UTC ----

func parseTime(s string) (time.Time, bool) {
	for _, layout := range []string{time.RFC3339Nano, time.RFC3339, "2006-01-02"} {
		if t, err := time.Parse(layout, strings.TrimSpace(s)); err == nil {
			return t.UTC(), true
		}
	}
	return time.Time{}, false
}
func dateOf(t time.Time) time.Time {
	y, m, d := t.UTC().Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}
func dayDiff(from, to time.Time) int { // whole days from one date to the other, never negative
	n := int(dateOf(to).Sub(dateOf(from)).Hours() / 24)
	if n < 0 {
		return 0
	}
	return n
}
func earlier(a, b string) string { // the earlier of two timestamps; an unparsable one loses
	ta, oka := parseTime(a)
	tb, okb := parseTime(b)
	switch {
	case !oka:
		return b
	case !okb:
		return a
	case tb.Before(ta):
		return b
	}
	return a
}

// ---- per digest: what the document says about one finding ----

type digestClock struct {
	firstSeen string
	undecided bool
	decided   string // the earliest decision on this digest
	decision  string
	weak      int           // how weak the decision is: the higher, the weaker (affected 3, not_affected 2, fixed 1)
	statement *VEXStatement // the statement the decision (or the under_investigation) was read from
}

// answersFor says whether a statement answers for a package: one of its
// subcomponents names the package (packageIdentity on both sides, so the
// version does not matter), or one of its products names no subcomponent
// and so answers every package of its id. The empty package is answered
// only by the latter.
func answersFor(st VEXStatement, pkg string) bool {
	want := packageIdentity(pkg)
	for _, p := range st.Products {
		if len(p.Subcomponents) == 0 {
			return true
		}
		if want == "" {
			continue
		}
		for _, s := range p.Subcomponents {
			if packageIdentity(s.ID) == want {
				return true
			}
		}
	}
	return false
}

// readDigest reads one finding's statements from the digest's own document
// (the compiler already scoped every statement to this digest). No
// statement means undecided with first seen from the report. Any
// under_investigation statement that is no correction (F23, below) means
// undecided, whatever the document order, and the statement returned is the
// earliest such one, or, where there is a correction, the latest correction
// (below). First seen is the earliest usable timestamp among all the statements
// that answer for the package, decided or open. Where a statement is open
// and none of the statements has a timestamp that parses, first seen is
// the report's; a decided finding whose statements carry no usable
// timestamp publishes an empty first seen.
// When no statement is open and the
// decided statements disagree, the weakest answer is the decision: affected
// over not_affected over fixed, the order closeCovered grades by, whatever
// the document order. The decision time and the statement returned are
// those of the earliest statement carrying that weakest status:
// action_statement_timestamp for affected (Req 6.46), the statement
// timestamp for not_affected and fixed.
//
// Only the statements that answer for the package are read (answersFor):
// a statement for another package of the same id is no statement here.
//
// VEX is additive (F23): an under_investigation strictly later than a
// not_affected or fixed is a correction. The corrections and the
// not_affected and fixed statements strictly earlier than the latest of them
// are not read for the decision; first seen still counts them, so the clock
// does not restart. At one and the same instant the statement earlier in the
// document decides, as Trivy reads it (measured): a not_affected or fixed at
// the latest correction's instant and after it in the document is corrected
// too, a decided statement at that instant and before it counts as later.
// Where a decided statement is later than the latest correction, those later
// statements alone decide; otherwise what is left decides as above. Where
// the package is undecided and there is a correction, the statement read is
// the latest correction (the newest statement, the one Trivy reads), unless
// an under_investigation left names a lapsed exception (namesLapse): that
// one says why the finding is reported again and is read before it.
func readDigest(d *VEXDocument, cve, pkg, reportStamp string) digestClock {
	c := digestClock{undecided: true}
	if d == nil {
		c.firstSeen = reportStamp
		return c
	}
	var all []VEXStatement // the statements that answer for the package
	for _, st := range d.Statements {
		if st.Vulnerability.Name == cve && answersFor(st, pkg) {
			all = append(all, st)
		}
	}
	if len(all) == 0 {
		c.firstSeen = reportStamp
		return c
	}
	for _, st := range all {
		if c.firstSeen == "" {
			c.firstSeen = st.Timestamp
		} else {
			c.firstSeen = earlier(c.firstSeen, st.Timestamp)
		}
	}
	latest := latestCorrection(all)
	read := withoutCorrections(all)
	if len(read) == 0 {
		// only claims and their corrections: undecided, read from the
		// latest correction
		if latest >= 0 {
			st := all[latest]
			c.statement = &st
		}
		if _, ok := parseTime(c.firstSeen); !ok {
			c.firstSeen = reportStamp
		}
		return c
	}
	var open *VEXStatement // the earliest under_investigation statement
	weakest := 0           // the weakest decided status seen so far
	for _, st := range read {
		var at string
		var weak int // how weak the answer is: the higher, the weaker
		switch st.Status {
		case "affected":
			weak = 3
			at = st.ActionStatementTimestamp
			if at == "" {
				at = st.Timestamp
			}
		case "not_affected":
			weak = 2
			at = st.Timestamp
		case "fixed":
			weak = 1
			at = st.Timestamp
		default: // under_investigation, or anything this compiler does not write
			if open == nil || st.Timestamp != open.Timestamp && earlier(open.Timestamp, st.Timestamp) == st.Timestamp {
				st := st
				open = &st
			}
			continue
		}
		if weak > weakest || weak == weakest && earlier(c.decided, at) == at && at != c.decided {
			st := st
			weakest = weak
			c.decided, c.decision, c.weak, c.statement = at, st.Status, weak, &st
		}
	}
	if open != nil {
		if latest >= 0 {
			// the latest correction is read, unless an open statement
			// names a lapsed exception
			st := all[latest]
			open = &st
			for _, o := range read {
				if !isDecided(o.Status) && namesLapse(o) {
					o := o
					open = &o
					break
				}
			}
		}
		// first seen stays the earliest usable timestamp of all the
		// package's statements, decided or open; the report's stamp serves
		// only when none of them has one
		c = digestClock{firstSeen: c.firstSeen, undecided: true, statement: open}
		if _, ok := parseTime(c.firstSeen); !ok {
			c.firstSeen = reportStamp
		}
		return c
	}
	c.undecided = false
	return c
}

// isClaim says whether a status is a claim a later under_investigation
// corrects: not_affected or fixed.
func isClaim(status string) bool { return status == "not_affected" || status == "fixed" }

// isDecided says whether a status is a decision: affected, not_affected or
// fixed.
func isDecided(status string) bool { return status == "affected" || isClaim(status) }

// strictlyLater says whether timestamp a is strictly later than b; an
// unparsable one is never later.
func strictlyLater(a, b string) bool {
	ta, oka := parseTime(a)
	tb, okb := parseTime(b)
	return oka && okb && ta.After(tb)
}

// latestCorrection returns the index in all of the latest correction (an
// under_investigation strictly later than a claim), the first in the
// document among those at that instant; -1 with no correction.
func latestCorrection(all []VEXStatement) int {
	at := -1
	for i, st := range all {
		if !isDecided(st.Status) && isCorrection(st, all) && (at < 0 || strictlyLater(st.Timestamp, all[at].Timestamp)) {
			at = i
		}
	}
	return at
}

// namesLapse says whether an under_investigation is the one the compiler
// writes for a finding whose accepted-risk exception expired (compile-vex,
// Req 6.41): its status_notes name the lapse.
func namesLapse(st VEXStatement) bool {
	return strings.HasPrefix(st.StatusNotes, "accepted-risk exception (") && strings.Contains(st.StatusNotes, ") expired on ")
}

// withoutCorrections returns the statements readDigest decides from (F23):
// without the corrections (an under_investigation strictly later than a
// claim) and the claims earlier than the latest correction (strictly
// earlier, or at its instant and after it in the document); where a decided
// statement is later than that correction (strictly later, or at its
// instant and before it in the document), only those later statements.
// With no correction, the statements as they are.
func withoutCorrections(all []VEXStatement) []VEXStatement {
	at := latestCorrection(all)
	if at < 0 {
		return all
	}
	latest := all[at].Timestamp // the timestamp of the latest correction
	var after, left []VEXStatement
	for i, st := range all {
		ts, ok := parseTime(st.Timestamp)
		tl, okl := parseTime(latest)
		sameInstant := ok && okl && ts.Equal(tl)
		switch {
		case isDecided(st.Status) && (strictlyLater(st.Timestamp, latest) || sameInstant && i < at):
			after = append(after, st)
		case isClaim(st.Status) && (strictlyLater(latest, st.Timestamp) || sameInstant && i > at):
			// a corrected claim
		case !isDecided(st.Status) && isCorrection(st, all):
			// a correction
		default:
			left = append(left, st)
		}
	}
	if len(after) > 0 {
		return after
	}
	return left
}

// isCorrection says whether an open statement is strictly later than a claim.
func isCorrection(st VEXStatement, all []VEXStatement) bool {
	for _, claim := range all {
		if isClaim(claim.Status) && strictlyLater(st.Timestamp, claim.Timestamp) {
			return true
		}
	}
	return false
}

// ---- BuildStatus ----

// findingKey names one row: a finding on one package in one repository. The
// package is packageIdentity of the report's purl, empty where the report
// names none.
type findingKey struct{ repo, cve, pkg string }

func BuildStatus(in StatusInputs) StatusData {
	today, ok := parseTime(in.Today)
	if !ok {
		today = time.Now().UTC()
	}
	todayStr := dateOf(today).Format("2006-01-02")
	now := in.Now
	if now.IsZero() {
		now = time.Now()
	}

	previous := map[findingKey]FindingClock{}
	previousOrder := []findingKey{}
	fixedSeen := map[findingKey]string{} // the published first seen of each fixed row a rollover leaves behind
	previousDay := ""                    // the day the previous status was generated, the day its rows not held were last computed
	if in.Previous != nil {
		if t, ok := parseTime(in.Previous.GeneratedAt); ok {
			previousDay = t.Format("2006-01-02")
		}
		for _, f := range in.Previous.Findings {
			k := findingKey{f.Repository, f.ID, f.Package}
			if in.Rollover && f.Status == "fixed" {
				fixedSeen[k] = f.FirstSeen
				continue // a fixed row stays in the month it was fixed in
			}
			if in.Rollover && (f.Status == "removed" || in.Removed[f.Repository]) {
				// a removed row, or one of a repository now in Removed,
				// stays in the month it was shown in and leaves no first
				// seen: nothing scans its repository again (Req 6.66 as
				// amended 2026-12-06, 6.68)
				continue
			}
			if f.Status == "removed" && !in.Removed[f.Repository] {
				// a row shown as removed whose repository has left the
				// removed list is a finding again: the rule holds only
				// while the list names the repository (Req 6.68). It is
				// read as it stood before it was removed, decided where it
				// carries a decision, else undecided, everything else as
				// published, so every rule below reads it like any other
				// row. Example: drill-app published again in the month its
				// rows read removed, its entry gone from the list, its
				// undecided CVE-2025-30204 reads undecided and over its
				// ceiling again.
				f.Status = "undecided"
				if f.Decision != "" {
					f.Status = "decided"
				}
			}
			if _, dup := previous[k]; !dup {
				previousOrder = append(previousOrder, k)
			}
			previous[k] = f
		}
	}

	// today's evidence per (repository, finding, package), in input order
	type acc struct {
		key       findingKey
		sev       string
		rank      int
		digests   []string
		undecided bool
		decided   string // the latest decision across the digests carrying it
		decision  string
		weak      int // how weak that decision is, as readDigest ranks it
		statement *VEXStatement
		openSeen  string // first seen of the digest that statement is from
		firstSeen string
		// healthy: a digest trusted today carries it (one the record calls
		// attested, or one given no word); untrustedSeen: the earliest
		// report time on the digests not trusted today
		healthy       bool
		untrustedSeen string
	}
	accs := map[findingKey]*acc{}
	order := []findingKey{}
	repoScanned := map[string]bool{}
	// why a repository was not looked at completely, read by held below
	repoNotReattested, repoNotScanned := map[string]bool{}, map[string]bool{}
	repoOrder := []string{}
	repos := map[string]*RepoStatus{}

	for _, d := range in.Digests {
		if repos[d.Repository] == nil {
			repos[d.Repository] = &RepoStatus{Repository: d.Repository}
			repoOrder = append(repoOrder, d.Repository)
		}
		complete, _ := d.scanState()
		repos[d.Repository].Digests = append(repos[d.Repository].Digests, DigestStatus{
			Digest: d.Digest, Tags: d.Tags, Platforms: d.Platforms, Scanned: complete, Document: d.Document != nil,
			Attestation: d.Attestation, AttestationFailed: d.AttestationFailed, ReportsKept: d.ReportsKept})
		// A repository counts as looked at only when every platform manifest
		// of every supported digest has a report: absence read from half a
		// scan would be a fix date invented.
		if _, seen := repoScanned[d.Repository]; !seen {
			repoScanned[d.Repository] = true
		}
		if !complete {
			repoScanned[d.Repository] = false
		}
		// A digest the re-attestation record does not call "attested" is
		// not trusted today: its re-attestation failed (F71, Req 6.63) or
		// it was skipped, not scanned completely (F69, Req 6.64). No
		// document of it is read that day, so a finding only such digests
		// carry holds its last published row (below), and its repository
		// writes no fix date that day. A digest given no word (no record
		// read) is trusted.
		untrusted := d.Attestation != "" && d.Attestation != DigestAttested
		if untrusted {
			repoScanned[d.Repository] = false
		}
		// A failed digest is usually scanned completely; any other word but
		// "attested" is a skip's, which means it was not.
		failed := d.Attestation == DigestNotReattestedToday
		if failed {
			repoNotReattested[d.Repository] = true
		}
		if !complete || untrusted && !failed {
			repoNotScanned[d.Repository] = true
		}
		// present today: reported or suppressed alike, within the aperture
		// per package: the same id on two packages is two findings, each
		// with its own severity
		type present struct{ cve, pkg string }
		presentSev := map[present]string{}
		presentRank := map[present]int{}
		stamp := ""
		for _, r := range d.Reports {
			if stamp == "" || earlier(stamp, r.CreatedAt) == r.CreatedAt {
				stamp = r.CreatedAt
			}
			eachFinding(r, func(f reportFinding) {
				rank := sevRank(f.Severity, in.Aperture)
				if rank == 0 {
					return
				}
				p := present{f.ID, packageIdentity(f.PURL)}
				if rank > presentRank[p] {
					presentRank[p] = rank
					presentSev[p] = f.Severity
				}
			})
		}
		found := make([]present, 0, len(presentSev))
		for p := range presentSev {
			found = append(found, p)
		}
		sort.Slice(found, func(i, j int) bool {
			if found[i].cve != found[j].cve {
				return found[i].cve < found[j].cve
			}
			return found[i].pkg < found[j].pkg
		})
		for _, p := range found {
			k := findingKey{d.Repository, p.cve, p.pkg}
			a := accs[k]
			if a == nil {
				a = &acc{key: k}
				accs[k] = a
				order = append(order, k)
			}
			if presentRank[p] > a.rank {
				a.rank, a.sev = presentRank[p], presentSev[p]
			}
			a.digests = append(a.digests, d.Digest)
			if untrusted {
				if a.untrustedSeen == "" {
					a.untrustedSeen = stamp
				} else {
					a.untrustedSeen = earlier(a.untrustedSeen, stamp)
				}
				continue
			}
			a.healthy = true
			dc := readDigest(d.Document, p.cve, p.pkg, stamp)
			// First seen of a package is the earliest across all digests
			// carrying it, decided or not.
			if a.firstSeen == "" {
				a.firstSeen = dc.firstSeen
			} else {
				a.firstSeen = earlier(a.firstSeen, dc.firstSeen)
			}
			if dc.undecided {
				a.undecided = true
				// The statement of an undecided row is the earliest open
				// one across the undecided digests, whatever the digest
				// order; on a tie the first digest's stays. Its date is
				// kept apart from first seen, which a decided digest may
				// have moved earlier.
				open := dc.statement != nil && dc.statement.Status == "under_investigation"
				if a.statement == nil || a.statement.Status != "under_investigation" ||
					open && dc.firstSeen != a.openSeen && earlier(a.openSeen, dc.firstSeen) == dc.firstSeen {
					a.statement, a.openSeen = dc.statement, dc.firstSeen
				}
				continue
			}
			// Where the decided digests disagree, the weakest answer is the
			// row's decision and statement, the rule readDigest applies
			// within one document; between answers of the same weakness the
			// latest one is read. The decision date is the latest across
			// the digests, whichever answer it belongs to.
			// A decided digest never replaces the statement of an undecided
			// row.
			newer := a.decided == "" || earlier(a.decided, dc.decided) == a.decided && dc.decided != a.decided
			if dc.weak > a.weak || dc.weak == a.weak && newer {
				a.weak, a.decision = dc.weak, dc.decision
				if !a.undecided {
					a.statement = dc.statement
				}
			}
			if newer {
				a.decided = dc.decided
			}
		}
	}

	// held marks a row that keeps the clocks of its previous row p: since the
	// day p itself says it is held since, else the day of the previous status,
	// so a row held again keeps its first day (Req 6.63, 6.64 as amended
	// 2026-12-11). The reason is today's and its repository's; one with
	// neither of the first two has no digest listed today.
	held := func(f *FindingClock, p FindingClock) {
		f.HeldSince = previousDay
		if p.HeldSince != "" {
			f.HeldSince = p.HeldSince
		}
		var why []string
		if repoNotReattested[f.Repository] {
			why = append(why, DigestNotReattestedToday)
		}
		if repoNotScanned[f.Repository] {
			why = append(why, HeldNotScannedCompletely)
		}
		if len(why) == 0 {
			why = append(why, HeldNoSupportedDigest)
		}
		f.HeldReason = strings.Join(why, ", ")
	}

	// rows: what is present today, then what the previous data knew and today does not list
	rows := []FindingClock{}
	seen := map[findingKey]bool{}
	handedOn := map[findingKey]bool{} // the published rows without a package that served as a package's previous row in this run
	for _, k := range order {
		a := accs[k]
		f := FindingClock{Repository: k.repo, ID: k.cve, Package: k.pkg, Severity: a.sev, KEV: in.KEV[k.cve], Digests: a.digests, FirstSeen: a.firstSeen}
		p, ok := previous[k]
		fixedFirst := fixedSeen[k] // the published first seen of the fixed row a rollover leaves behind for this row, read by both paths below
		if !ok {
			// The migration from rows per CVE id: a published row without
			// a package serves as the previous row of every package found
			// today under its id that has no published row of its own,
			// unless its id is reported today without a purl in the
			// repository: then the published row is that finding's own
			// and the package starts its own clock. A published row with
			// a package never serves another package.
			without := findingKey{k.repo, k.cve, ""}
			if accs[without] == nil {
				if p, ok = previous[without]; ok {
					handedOn[without] = true
				}
				// On a rollover a fixed row without a package serves its
				// published first seen the same way, to a package with no
				// fixed row of its own (Req 6.66 as amended 2026-12-06,
				// review of PR E, finding 5): the fixed row stays in its
				// month and only its first seen is left, under its key.
				if fixedFirst == "" {
					fixedFirst = fixedSeen[without]
				}
			}
		}
		if !a.healthy {
			// Carried only by digests not trusted today, failed or skipped
			// (Req 6.63, 6.64): no document of theirs was read, so the row
			// last published is held as it was, decision and clocks alike,
			// rather than read undecided from a report alone, and marked held
			// since the day it was computed (as amended 2026-12-11). With no
			// previous row it is undecided from today's report, marked not
			// re-attested today. A previous row that says fixed is not kept
			// (Req 6.63 and 6.64 as amended 2026-12-06): the report carries
			// the finding again, so it is drawn as one with no previous row,
			// except that its first seen never moves later than the
			// published one, on a rollover too, where the fixed row itself
			// stays in its month and only its first seen is read.
			if ok && p.Status != "fixed" {
				f.Severity, f.KEV = p.Severity, f.KEV || p.KEV
				f.Status, f.Decision, f.FirstSeen, f.Decided, f.Fixed, f.Attested, f.Attestation = p.Status, p.Decision, p.FirstSeen, p.Decided, p.Fixed, p.Attested, p.Attestation
				held(&f, p)
			} else {
				f.Status, f.FirstSeen, f.Attestation = "undecided", earlier(a.untrustedSeen, fixedFirst), DigestNotReattestedToday
				if ok {
					f.FirstSeen = earlier(f.FirstSeen, p.FirstSeen)
				}
			}
			rows = append(rows, f)
			seen[k] = true
			continue
		}
		// First seen of a package never moves later: it is the earlier
		// of today's and the published one. An empty first seen of
		// today's loses to the published one inside earlier(). On a
		// rollover that holds for a finding the previous status shows
		// as fixed and a trusted digest carries again too (Req 6.66 as
		// amended 2026-12-06): the fixed row stays in its month, so its
		// published first seen is read from fixedFirst, only when a
		// fixed row left one behind, so an ordinary day is untouched.
		if fixedFirst != "" {
			f.FirstSeen = earlier(f.FirstSeen, fixedFirst)
		}
		if ok {
			f.FirstSeen = earlier(f.FirstSeen, p.FirstSeen)
		}
		if a.undecided {
			f.Status = "undecided"
		} else {
			f.Status, f.Decided, f.Decision = "decided", a.decided, a.decision
		}
		f.Attested = attestedDecision(a.statement, k.cve, in.SourceURL, in.HandStatements)
		rows = append(rows, f)
		seen[k] = true
	}
	for _, k := range previousOrder {
		if seen[k] {
			continue
		}
		// The migration from rows per CVE id, the other half: a published
		// row without a package that handed its clock to a package row in
		// this run is replaced by those rows. It is not carried forward
		// and does not read as fixed. One that handed its clock to nobody
		// is carried forward like any other row.
		if handedOn[k] {
			continue
		}
		p := previous[k]
		f := FindingClock{Repository: k.repo, ID: k.cve, Package: k.pkg, Severity: p.Severity, KEV: in.KEV[k.cve] || p.KEV,
			Status: p.Status, Decision: p.Decision, FirstSeen: p.FirstSeen, Decided: p.Decided, Fixed: p.Fixed, Attested: p.Attested}
		switch {
		case in.Removed[k.repo] && p.Status != "fixed":
			// a repository on the removed list that no definition publishes
			// to: nothing scans it, so the row could never read fixed, and
			// nothing is left to decide for. It reads removed with its first
			// seen, decision and decision time as published, gets no age or
			// ceiling and counts in none of the numbers (Req 6.68)
			f.Status = "removed"
		case repoScanned[k.repo]:
			// absent from every supported digest of a repository that was
			// looked at today: fixed, on the first such day (Req 6.46)
			f.Status = "fixed"
			if f.Fixed == "" {
				f.Fixed = todayStr
			}
		default:
			// not looked at completely today: carried as published, its
			// "not re-attested today" mark included, and marked held since
			// the day it was computed, unless it says fixed: a fix date is
			// final (Req 6.63, 6.64 as amended 2026-12-11)
			f.Attestation = p.Attestation
			if p.Status != "fixed" {
				held(&f, p)
			}
		}
		rows = append(rows, f)
	}

	// the derived numbers
	for i := range rows {
		f := &rows[i]
		first, okFirst := parseTime(f.FirstSeen)
		if okFirst {
			if f.Decided != "" {
				if t, ok := parseTime(f.Decided); ok {
					n := dayDiff(first, t)
					f.DaysToDecision = &n
				}
			}
			if f.Fixed != "" {
				if t, ok := parseTime(f.Fixed); ok {
					n := dayDiff(first, t)
					f.DaysToFix = &n
				}
			}
			if f.Status == "undecided" {
				n := dayDiff(first, today)
				f.AgeDays = &n
				if c, ok := ceilingFor(in, f.Severity, f.KEV); ok {
					f.CeilingDays = &c
					f.OverCeiling = n > c
				}
			}
		}
	}
	sortFindings(rows)

	sort.Strings(repoOrder)
	repoList := make([]RepoStatus, 0, len(repoOrder))
	for _, r := range repoOrder {
		repoList = append(repoList, *repos[r])
	}
	return StatusData{
		SchemaVersion: StatusSchemaVersion,
		GeneratedAt:   now.UTC().Format("2006-01-02T15:04:05Z"),
		Month:         in.Month,
		PreviousIssue: previousIssue(in),
		EarlierIssues: earlierIssues(in),
		Run:           in.Run,
		Policy:        StatusPolicy{Aperture: in.Aperture, Ceilings: in.Ceilings, KEVCeiling: in.KEVCeiling},
		Repositories:  repoList,
		Findings:      rows,
		Aggregates:    aggregate(rows),
	}
}

// sortFindings puts rows in the published order: repository, ID, package.
func sortFindings(rows []FindingClock) {
	sort.SliceStable(rows, func(i, j int) bool {
		if rows[i].Repository != rows[j].Repository {
			return rows[i].Repository < rows[j].Repository
		}
		if rows[i].ID != rows[j].ID {
			return rows[i].ID < rows[j].ID
		}
		return rows[i].Package < rows[j].Package
	})
}

// previousIssue is the earlier month's issue the status links: the run's
// --previous-issue when given, else, outside a rollover, the number the
// previous status carried (F72 follow-up). A rollover without one links none.
func previousIssue(in StatusInputs) int {
	if in.PreviousIssue > 0 {
		return in.PreviousIssue
	}
	if !in.Rollover && in.Previous != nil {
		return in.Previous.PreviousIssue
	}
	return 0
}

// earlierIssues is the list of earlier months the status links (Req 6.66 as
// amended 2026-12-06): on a rollover with --previous-issue N, N with the
// previous status's month, then the previous status's list; outside a
// rollover the previous status's list, unchanged, so the line is kept in
// every later status of the month. A rollover without --previous-issue
// links none.
func earlierIssues(in StatusInputs) []EarlierIssue {
	if !in.Rollover {
		if in.Previous == nil {
			return nil
		}
		return earlierOf(*in.Previous)
	}
	if in.PreviousIssue <= 0 {
		return nil
	}
	if in.Previous == nil {
		return []EarlierIssue{{Number: in.PreviousIssue}}
	}
	return append([]EarlierIssue{{Number: in.PreviousIssue, Month: in.Previous.Month}}, earlierOf(*in.Previous)...)
}

// earlierOf is the list of earlier months a status links: its EarlierIssues,
// or, for data with only a PreviousIssue (built by hand, or published before
// the list), that one number without a month.
func earlierOf(s StatusData) []EarlierIssue {
	if len(s.EarlierIssues) > 0 {
		return s.EarlierIssues
	}
	if s.PreviousIssue > 0 {
		return []EarlierIssue{{Number: s.PreviousIssue}}
	}
	return nil
}

func ceilingFor(in StatusInputs, severity string, kev bool) (int, bool) {
	if kev {
		return in.KEVCeiling, in.KEVCeiling > 0
	}
	c, ok := in.Ceilings[strings.ToUpper(severity)]
	return c, ok
}

func aggregate(rows []FindingClock) StatusAggregates {
	ag := StatusAggregates{}
	var toDecision, toFix []float64
	for _, f := range rows {
		if f.Status == "removed" {
			continue // a removed repository's row counts nowhere (Req 6.68)
		}
		ag.Findings++
		switch f.Status {
		case "undecided":
			ag.Undecided++
			if f.OverCeiling {
				ag.OverCeiling++
			}
			if f.AgeDays != nil && (ag.OldestUndecidedDays == nil || *f.AgeDays > *ag.OldestUndecidedDays) {
				n := *f.AgeDays
				ag.OldestUndecidedDays = &n
			}
		case "decided":
			ag.Decided++
		case "fixed":
			ag.Fixed++
		}
		if f.DaysToDecision != nil {
			toDecision = append(toDecision, float64(*f.DaysToDecision))
		}
		if f.DaysToFix != nil {
			toFix = append(toFix, float64(*f.DaysToFix))
		}
	}
	ag.MedianDaysToDecision = median(toDecision)
	ag.MedianDaysToFix = median(toFix)
	return ag
}

func median(xs []float64) *float64 {
	if len(xs) == 0 {
		return nil
	}
	sort.Float64s(xs)
	var m float64
	if n := len(xs); n%2 == 1 {
		m = xs[n/2]
	} else {
		m = (xs[n/2-1] + xs[n/2]) / 2
	}
	return &m
}

// ---- the status issue (Req 6.47) ----

// RenderStatusIssue is the issue body: the marker, the numbers, the open
// findings against their ceilings, the fixed ones folded away, the removed
// ones folded apart when there are any (Req 6.68), and the metrics JSON in a
// fenced block the next run reads back (ExtractFencedJSON).
// shortDigest renders sha256:<64 hex> as sha256:<12 hex>, the table's width.
func shortDigest(d string) string {
	const prefix = "sha256:"
	if strings.HasPrefix(d, prefix) && len(d) > len(prefix)+12 {
		return d[:len(prefix)+12]
	}
	return d
}

func RenderStatusIssue(s StatusData) string {
	var b strings.Builder
	b.WriteString(StatusMarker + "\n")
	if s.Month != "" {
		fmt.Fprintf(&b, StatusMonthMarker+"\n", s.Month)
	}
	b.WriteString("## Catalogue status\n\n")
	if earlier := earlierOf(s); len(earlier) > 0 {
		var names []string
		for _, e := range earlier {
			name := fmt.Sprintf("#%d", e.Number)
			if e.Month != "" {
				name += " (" + e.Month + ")"
			}
			names = append(names, name)
		}
		fmt.Fprintf(&b, "Earlier months: %s\n\n", strings.Join(names, ", "))
	}
	b.WriteString("The clocks over the supported set (Req 6.46, 6.47), read from the attested OpenVEX statements and today's attested scan reports: ")
	b.WriteString("first seen is the statement's timestamp, decided its decision time, fixed the first day a finding was absent, reported and suppressed alike, from every supported digest of its repository. ")
	b.WriteString("Ages of undecided findings are measured against the policy file's ceilings. Maintained by the daily rescan; the JSON block below is the same data as the `catalogue-status` artifact.\n\n")
	if s.Support != nil {
		fmt.Fprintf(&b, "The supported set is %s; a superseded tag-referenced digest is %s (the support statement, `catalogue-policy.yaml` `triage.support`, Req 6.49).\n\n", s.Support.SupportedSet, s.Support.Superseded)
	}

	ag := s.Aggregates
	run := s.GeneratedAt
	if s.Run != "" {
		run = fmt.Sprintf("%s ([run](%s))", s.GeneratedAt, s.Run)
	}
	fmt.Fprintf(&b, "- generated: %s\n", run)
	oldest := ""
	if ag.OldestUndecidedDays != nil {
		oldest = fmt.Sprintf(", oldest: %d days", *ag.OldestUndecidedDays)
	}
	fmt.Fprintf(&b, "- findings: %d; undecided: %d (over ceiling: %d%s); decided: %d; fixed: %d\n", ag.Findings, ag.Undecided, ag.OverCeiling, oldest, ag.Decided, ag.Fixed)
	fmt.Fprintf(&b, "- median days to decision: %s; median days to fix: %s\n", num(ag.MedianDaysToDecision), num(ag.MedianDaysToFix))
	// The coverage is published where the check measured one (Req 2.29):
	// the count, and each reference not covered by name.
	if p := s.Provenance; p != nil && (p.Mode == "report" || p.Mode == "required") {
		fmt.Fprintf(&b, "- provenance: %d of %d supported digests and platform manifests carry an admissible SLSA provenance attestation (mode %s, Req 2.29)", p.Covered, p.Total, p.Mode)
		for i, ref := range p.Uncovered {
			sep := ", "
			if i == 0 {
				sep = "; not covered: "
			}
			name, digest, _ := strings.Cut(ref, "@")
			b.WriteString(sep + "`" + name + "@" + shortDigest(digest) + "`")
		}
		b.WriteString("\n")
	}
	// With the mode off nothing was verified, and the line says exactly that
	// (Req 2.30): no count and no list, whatever numbers the data carries. A
	// mode that is none of the three writes no line at all.
	if p := s.Provenance; p != nil && p.Mode == "off" {
		b.WriteString("- provenance: off, releases attest no SLSA provenance and none was verified (mode off, Req 2.30)\n")
	}
	if len(s.Revocations) == 0 {
		b.WriteString("- revocations: none\n\n")
	} else {
		fmt.Fprintf(&b, "- revocations: %d (Req 9.5), listed below\n\n", len(s.Revocations))
		b.WriteString("| Repository | Digest | Date | Reason | Outcome | Advisory |\n")
		b.WriteString("|---|---|---|---|---|---|\n")
		for _, r := range s.Revocations {
			outcome := "withdrawn (" + orNA(r.Withdrawal) + ")"
			if r.Replacement != "" && r.Replacement != "none" {
				outcome = "replaced by `" + shortDigest(r.Replacement) + "`"
			} else if r.Tombstone != "" {
				outcome += ", tombstone `" + shortDigest(r.Tombstone) + "`"
			}
			advisory := r.Advisory
			if i := strings.LastIndex(r.Advisory, "/"); i >= 0 && i+1 < len(r.Advisory) {
				advisory = fmt.Sprintf("[%s](%s)", r.Advisory[i+1:], r.Advisory)
			}
			fmt.Fprintf(&b, "| %s | `%s` | %s | %s | %s | %s |\n",
				shortName(r.Image), shortDigest(r.Digest), r.Date, r.Reason, outcome, advisory)
		}
		b.WriteString("\n")
	}

	open := []FindingClock{}
	fixed := []FindingClock{}
	removed := []FindingClock{}
	for _, f := range s.Findings {
		switch f.Status {
		case "fixed":
			fixed = append(fixed, f)
		case "removed":
			removed = append(removed, f)
		default:
			open = append(open, f)
		}
	}
	sort.SliceStable(open, func(i, j int) bool {
		a, c := open[i], open[j]
		if (a.Status == "undecided") != (c.Status == "undecided") {
			return a.Status == "undecided"
		}
		if a.Status == "undecided" {
			if a.OverCeiling != c.OverCeiling {
				return a.OverCeiling
			}
			if age(a) != age(c) {
				return age(a) > age(c)
			}
		}
		if a.Repository != c.Repository {
			return a.Repository < c.Repository
		}
		return a.ID < c.ID
	})

	b.WriteString("| Repository | Finding | Package | Severity | KEV | Status | First seen | Decided | Age / ceiling | Decision |\n")
	b.WriteString("|---|---|---|---|---|---|---|---|---|---|\n")
	if len(open) == 0 {
		b.WriteString("| n/a | nothing undecided or decided-and-present today | | | | | | | | |\n")
	}
	for _, f := range open {
		ageCell := "n/a"
		if f.AgeDays != nil {
			ceiling := "n/a"
			if f.CeilingDays != nil {
				ceiling = fmt.Sprint(*f.CeilingDays)
			}
			ageCell = fmt.Sprintf("%d / %s", *f.AgeDays, ceiling)
			if f.OverCeiling {
				ageCell = "**" + ageCell + "**"
			}
		}
		fmt.Fprintf(&b, "| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n",
			shortName(f.Repository), f.ID, packageCell(f.Package), f.Severity, yesNo(f.KEV), f.StatusCell(), day(f.FirstSeen), day(f.Decided), ageCell, decisionCell(f.Attested))
	}
	b.WriteString("\n")

	fmt.Fprintf(&b, "<details><summary>fixed (%d)</summary>\n\n", len(fixed))
	if len(fixed) > 0 {
		b.WriteString("| Repository | Finding | Package | Severity | First seen | Decided | Fixed | Days to fix | Last decision |\n")
		b.WriteString("|---|---|---|---|---|---|---|---|---|\n")
		for _, f := range fixed {
			fmt.Fprintf(&b, "| %s | %s | %s | %s | %s | %s | %s | %s | %s |\n",
				shortName(f.Repository), f.ID, packageCell(f.Package), f.Severity, day(f.FirstSeen), day(f.Decided), orNA(f.Fixed), intOrNA(f.DaysToFix), decisionCell(f.Attested))
		}
		b.WriteString("\n")
	}
	b.WriteString("</details>\n\n")

	// A removed repository's rows follow, apart and folded (Req 6.68); with
	// none there is no block, and the body reads as before.
	if len(removed) > 0 {
		fmt.Fprintf(&b, "<details><summary>removed (%d)</summary>\n\n", len(removed))
		b.WriteString("Findings of repositories on the policy file's removed list that no definition publishes to, as last published: counted in none of the numbers above (Req 6.68) and not carried into the next month's issue (Req 6.66).\n\n")
		b.WriteString("| Repository | Finding | Package | Severity | First seen | Decided | Last decision |\n")
		b.WriteString("|---|---|---|---|---|---|---|\n")
		for _, f := range removed {
			// A row that carries no decision reads "undecided when removed",
			// then its record's links: nothing is awaited for a repository
			// that left the catalogue, so the record's "awaiting a triage
			// decision" does not fit (Req 6.68; the owner's decision of
			// 2026-12-06). A decided row keeps its decision as attested.
			last := decisionCell(f.Attested)
			if f.Decision == "" {
				last = "undecided when removed"
				if f.Attested != nil {
					last += linksCell(f.Attested.Links)
				}
			}
			fmt.Fprintf(&b, "| %s | %s | %s | %s | %s | %s | %s |\n",
				shortName(f.Repository), f.ID, packageCell(f.Package), f.Severity, day(f.FirstSeen), day(f.Decided), last)
		}
		b.WriteString("\n</details>\n\n")
	}

	data, _ := json.MarshalIndent(s, "", " ")
	b.WriteString("```json\n")
	b.Write(data)
	b.WriteString("\n```\n")
	return b.String()
}

// ExtractFencedJSON returns the last ```json block after the marker (or in
// the whole text when the marker is absent): the previously published data.
func ExtractFencedJSON(body string) ([]byte, bool) {
	from := 0
	if i := strings.Index(body, StatusMarker); i >= 0 {
		from = i + len(StatusMarker)
	}
	rest := body[from:]
	start := strings.LastIndex(rest, "```json\n")
	if start < 0 {
		return nil, false
	}
	start += len("```json\n")
	end := strings.Index(rest[start:], "\n```")
	if end < 0 {
		return nil, false
	}
	return []byte(rest[start : start+end]), true
}

// StatusWorkDirName is the rescan's per-digest naming, <name>__<12 hex>: the
// re-attest work directory and the prefix of the digest's report files.
func StatusWorkDirName(repository, digest string) string {
	hex := strings.TrimPrefix(digest, "sha256:")
	if len(hex) > 12 {
		hex = hex[:12]
	}
	return shortName(repository) + "__" + hex
}

func age(f FindingClock) int {
	if f.AgeDays == nil {
		return -1
	}
	return *f.AgeDays
}
func yesNo(b bool) string {
	if b {
		return "yes"
	}
	return "no"
}
func day(ts string) string {
	if t, ok := parseTime(ts); ok {
		return dateOf(t).Format("2006-01-02")
	}
	return orNA(ts)
}
func orNA(s string) string {
	if s == "" {
		return "n/a"
	}
	return s
}
func intOrNA(n *int) string {
	if n == nil {
		return "n/a"
	}
	return fmt.Sprint(*n)
}
func num(f *float64) string {
	if f == nil {
		return "n/a"
	}
	return fmt.Sprintf("%g", *f)
}

// StatusCell is the Status column of the open findings: the status with its
// decision, then for a held row since when and why, "decided (affected),
// held since 2026-12-10, not re-attested today", and for a row that is not
// held its mark, "undecided, not re-attested today" (Req 6.47, 6.63, 6.64 as
// amended 2026-12-11). A held row's mark is not written: it is of an earlier
// day, the reason is today's. Without a known day a held row names none.
func (f FindingClock) StatusCell() string {
	cell := f.Status
	if f.Decision != "" {
		cell += " (" + f.Decision + ")"
	}
	switch {
	case f.HeldReason != "" && f.HeldSince != "":
		cell += ", held since " + f.HeldSince + ", " + f.HeldReason
	case f.HeldReason != "":
		cell += ", held, " + f.HeldReason
	case f.Attestation != "":
		cell += ", " + f.Attestation
	}
	return cell
}

// packageCell is the Package column of the issue's tables: the package as
// a reader sees it, with a pipe escaped so it cannot end the cell.
func packageCell(pkg string) string {
	return strings.ReplaceAll(packageLabel(pkg), "|", "\\|")
}

// decisionCell is the Decision column of the issue's tables: the short form
// and the statement's links as Markdown; "n/a" for a finding that never had
// a statement. The full statement stays on the page (task 15.9).
func decisionCell(d *AttestedDecision) string {
	if d == nil {
		return "n/a"
	}
	return strings.ReplaceAll(d.Summary, "|", "\\|") + linksCell(d.Links)
}

// linksCell is a decision's links as the issue's tables write them after
// the cell's words, " ([label](url), ...)"; "" for none.
func linksCell(links []Link) string {
	if len(links) == 0 {
		return ""
	}
	parts := make([]string, 0, len(links))
	for _, l := range links {
		parts = append(parts, fmt.Sprintf("[%s](%s)", l.Label, l.URL))
	}
	return " (" + strings.Join(parts, ", ") + ")"
}
