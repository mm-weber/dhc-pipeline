package rescan

import (
	"cmp"
	"fmt"
	"slices"
	"strings"
)

// The monthly status issue's body as a bounded summary (Req 6.47, 6.66; task
// 26.1).

// SummaryOptions bounds the summary's lists and names what it links.
type SummaryOptions struct {
	Findings int    // the most rows or references any one list shows
	IndexURL string // the index of the status files
	PageURL  string // the catalogue page; empty: not linked
}

// RenderStatusSummary is the body of the monthly status issue: the numbers
// and the undecided findings that need attention first. Its size does not
// grow with the catalogue; every list that leaves rows out says how many.
func RenderStatusSummary(s StatusData, o SummaryOptions) string {
	var b strings.Builder
	writeStatusHead(&b, s)
	writeSupport(&b, s.Support)
	writeCounts(&b, s)
	writeProvenance(&b, s.Provenance, o.Findings)
	newest := slices.Clone(s.Revocations)
	slices.SortStableFunc(newest, func(x, y Revocation) int { return cmp.Compare(y.Date, x.Date) })
	writeRevocations(&b, newest, o.Findings)

	var undecided []FindingClock
	for _, f := range s.Findings {
		if f.Status == "undecided" {
			undecided = append(undecided, f)
		}
	}
	slices.SortFunc(undecided, func(x, y FindingClock) int {
		return cmp.Or(
			cmp.Compare(daysPast(y), daysPast(x)),
			cmp.Compare(age(y), age(x)),
			cmp.Compare(x.Repository, y.Repository),
			cmp.Compare(x.ID, y.ID),
			cmp.Compare(x.Package, y.Package),
		)
	})
	if len(undecided) == 0 {
		b.WriteString("No finding is undecided.\n\n")
	} else {
		shown := undecided[:min(o.Findings, len(undecided))]
		fmt.Fprintf(&b, "%d of %d undecided findings, those furthest past their ceiling first, then the oldest of the others:\n\n", len(shown), len(undecided))
		b.WriteString("| Repository | Finding | Package | Severity | KEV | First seen | Age / ceiling | Decision |\n")
		b.WriteString("|---|---|---|---|---|---|---|---|\n")
		for _, f := range shown {
			fmt.Fprintf(&b, "| %s | %s | %s | %s | %s | %s | %s | %s |\n",
				shortName(f.Repository), f.ID, packageCell(f.Package), f.Severity, yesNo(f.KEV), day(f.FirstSeen), ageCell(f), decisionCell(f.Attested))
		}
		b.WriteString("\n")
	}

	fmt.Fprintf(&b, "The [status index](%s) names the files that hold every finding, decided and fixed ones included.\n", o.IndexURL)
	if o.PageURL != "" {
		fmt.Fprintf(&b, "The [catalogue page](%s) shows the same data per definition.\n", o.PageURL)
	}
	return b.String()
}

// daysPast is how many days a finding is past its ceiling, 0 when it is not.
func daysPast(f FindingClock) int {
	if !f.OverCeiling || f.AgeDays == nil || f.CeilingDays == nil {
		return 0
	}
	return *f.AgeDays - *f.CeilingDays
}

// ageCell is the Age / ceiling column, in bold when past the ceiling.
func ageCell(f FindingClock) string {
	if f.AgeDays == nil {
		return "n/a"
	}
	cell := fmt.Sprintf("%d / %s", *f.AgeDays, intOrNA(f.CeilingDays))
	if f.OverCeiling {
		cell = "**" + cell + "**"
	}
	return cell
}

// writeStatusHead writes the markers, the heading and the earlier months.
func writeStatusHead(b *strings.Builder, s StatusData) {
	b.WriteString(StatusMarker + "\n")
	if s.Month != "" {
		fmt.Fprintf(b, StatusMonthMarker+"\n", s.Month)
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
		fmt.Fprintf(b, "Earlier months: %s\n\n", strings.Join(names, ", "))
	}
}

// writeSupport writes the support sentence, when there is a statement.
func writeSupport(b *strings.Builder, support *SupportStatement) {
	if support != nil {
		fmt.Fprintf(b, "The supported set is %s; a superseded tag-referenced digest is %s (the support statement, `catalogue-policy.yaml` `triage.support`, Req 6.49).\n\n", support.SupportedSet, support.Superseded)
	}
}

// writeCounts writes the generated, findings and median lines.
func writeCounts(b *strings.Builder, s StatusData) {
	ag := s.Aggregates
	run := s.GeneratedAt
	if s.Run != "" {
		run = fmt.Sprintf("%s ([run](%s))", s.GeneratedAt, s.Run)
	}
	fmt.Fprintf(b, "- generated: %s\n", run)
	oldest := ""
	if ag.OldestUndecidedDays != nil {
		oldest = fmt.Sprintf(", oldest: %d days", *ag.OldestUndecidedDays)
	}
	fmt.Fprintf(b, "- findings: %d; undecided: %d (over ceiling: %d%s); decided: %d; fixed: %d\n", ag.Findings, ag.Undecided, ag.OverCeiling, oldest, ag.Decided, ag.Fixed)
	fmt.Fprintf(b, "- median days to decision: %s; median days to fix: %s\n", num(ag.MedianDaysToDecision), num(ag.MedianDaysToFix))
}

// writeProvenance writes the provenance line, naming at most limit
// references not covered and counting the rest.
func writeProvenance(b *strings.Builder, p *ProvenanceStatus, limit int) {
	// The coverage is published where the check measured one (Req 2.29):
	// the count, and each reference not covered by name.
	if p != nil && (p.Mode == "report" || p.Mode == "required") {
		fmt.Fprintf(b, "- provenance: %d of %d supported digests and platform manifests carry an admissible SLSA provenance attestation (mode %s, Req 2.29)", p.Covered, p.Total, p.Mode)
		var names []string
		for _, ref := range p.Uncovered[:min(limit, len(p.Uncovered))] {
			name, digest, _ := strings.Cut(ref, "@")
			names = append(names, "`"+name+"@"+shortDigest(digest)+"`")
		}
		if more := len(p.Uncovered) - len(names); more > 0 {
			names = append(names, fmt.Sprintf("and %d more", more))
		}
		if len(names) > 0 {
			b.WriteString("; not covered: " + strings.Join(names, ", "))
		}
		b.WriteString("\n")
	}
	// With the mode off nothing was verified, and the line says exactly that
	// (Req 2.30): no count and no list, whatever numbers the data carries. A
	// mode that is none of the three writes no line at all.
	if p != nil && p.Mode == "off" {
		b.WriteString("- provenance: off, releases attest no SLSA provenance and none was verified (mode off, Req 2.30)\n")
	}
}

// writeRevocations writes the revocations line and the table of the first
// limit of them, counting the rest below it.
func writeRevocations(b *strings.Builder, revocations []Revocation, limit int) {
	if len(revocations) == 0 {
		b.WriteString("- revocations: none\n\n")
	} else {
		fmt.Fprintf(b, "- revocations: %d (Req 9.5), listed below\n\n", len(revocations))
		b.WriteString("| Repository | Digest | Date | Reason | Outcome | Advisory |\n")
		b.WriteString("|---|---|---|---|---|---|\n")
		for _, r := range revocations[:min(limit, len(revocations))] {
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
			fmt.Fprintf(b, "| %s | `%s` | %s | %s | %s | %s |\n",
				shortName(r.Image), shortDigest(r.Digest), r.Date, r.Reason, outcome, advisory)
		}
		b.WriteString("\n")
		if more := len(revocations) - limit; more > 0 {
			fmt.Fprintf(b, "and %d more\n\n", more)
		}
	}
}
