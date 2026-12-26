package rescan

import (
	"fmt"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"
)

// The monthly issue's body stays small however large the catalogue is (Req
// 6.47, 6.66; task 26.1): GitHub refuses a body past 65,536 characters, and
// the full list took 86,839 for seven definitions. It shows the undecided
// findings furthest past their ceiling, then the oldest of the others, and
// says how many it left out. Example: 150 days of 90 is 60 past and comes
// after 100 days of 14, which is 86 past; 90 days of 90 is not past at all
// and comes after 16 days of 14.
func TestRenderStatusSummary_IsBoundedForAThousandDefinitions(t *testing.T) {
	const (
		header    = "| Repository | Finding | Package | Severity | KEV | First seen | Age / ceiling | Decision |"
		revHeader = "| Repository | Digest | Date | Reason | Outcome | Advisory |"
		indexURL  = "https://github.com/mm-weber/dhc-pipeline-copy/blob/catalogue-status/index.json"
		pageURL   = "https://mm-weber.github.io/dhc-pipeline-copy/"
		allRows   = "every finding, decided and fixed ones included"
	)
	andMore := regexp.MustCompile(`and \d+ more`)
	// the rows of the table under this header, nil when it is not there
	tableRows := func(body, header string) []string {
		_, rest, found := strings.Cut(body, header+"\n")
		if !found {
			return nil
		}
		var rows []string
		for _, l := range strings.Split(rest, "\n")[1:] { // the first is the separator
			if !strings.HasPrefix(l, "|") {
				break
			}
			rows = append(rows, l)
		}
		return rows
	}
	cell := func(row string, n int) string {
		if cells := strings.Split(row, "|"); n < len(cells) {
			return strings.TrimSpace(cells[n])
		}
		return ""
	}

	t.Run("a thousand definitions", func(t *testing.T) {
		today := time.Date(2026, 12, 22, 0, 0, 0, 0, time.UTC)
		type finding struct {
			def          int
			id, pkg, sev string
			kev          bool
			age, ceiling int
		}
		// the twenty to show, in the order to show them
		shown := []finding{
			// past the ceiling, by days past it
			{900, "CVE-2026-10900", "golang/stdlib", "HIGH", true, 100, 14},
			{850, "CVE-2026-10850", "golang/golang.org/x/net", "CRITICAL", false, 105, 30},
			{500, "CVE-2026-20500", "golang/github.com/go-jose/go-jose/v4", "HIGH", false, 150, 90},
			{700, "CVE-2026-10700", "apk/alpine/openssl", "CRITICAL", false, 70, 30},
			{100, "CVE-2026-10100", "golang/google.golang.org/grpc", "HIGH", false, 120, 90},
			// 20 days past each: by repository, then ID, then package
			{200, "CVE-2026-90002", "golang/stdlib", "HIGH", false, 110, 90},
			{200, "CVE-2026-90003", "apk/alpine/busybox", "HIGH", false, 110, 90},
			{300, "CVE-2026-10300", "apk/alpine/libcrypto3", "HIGH", false, 110, 90},
			{300, "CVE-2026-10300", "apk/alpine/libssl3", "HIGH", false, 110, 90},
			{950, "CVE-2026-10950", "golang/stdlib", "CRITICAL", true, 24, 14},
			{50, "CVE-2026-10050", "golang/golang.org/x/crypto", "HIGH", false, 99, 90},
			{600, "CVE-2026-10600", "apk/alpine/musl", "CRITICAL", false, 33, 30},
			{400, "CVE-2026-10400", "golang/stdlib", "HIGH", true, 16, 14},
			{999, "CVE-2026-20999", "golang/golang.org/x/net", "HIGH", false, 91, 90},
			// not past it, by age
			{10, "CVE-2026-10010", "golang/stdlib", "HIGH", false, 90, 90},
			{800, "CVE-2026-10800", "apk/alpine/zlib", "HIGH", false, 88, 90},
			{20, "CVE-2026-90020", "golang/stdlib", "HIGH", false, 60, 90},
			{21, "CVE-2026-10021", "golang/stdlib", "HIGH", false, 60, 90},
			{750, "CVE-2026-10750", "golang/stdlib", "CRITICAL", false, 29, 30},
			{5, "CVE-2026-10005", "golang/stdlib", "HIGH", false, 28, 90},
		}
		repo := func(def int) string {
			return fmt.Sprintf("ghcr.io/mm-weber/dhc-copy/app-%04d", def)
		}
		// The tracker is a repository of the test's own, not the catalogue's: the
		// rename of a copy (scripts/rename-catalogue.sh, Req 7.19) writes the
		// catalogue's repository in a format and leaves it in an issue's address,
		// and this format and the first row's address below name one repository.
		issueURL := func(def int) string {
			return fmt.Sprintf("https://github.com/example/tracker/issues/%d", 1000+def)
		}
		digest := func(n int) string { return fmt.Sprintf("sha256:%012x%s", n, strings.Repeat("f", 52)) }

		undecided := map[int][]finding{}
		var want []string
		for _, f := range shown {
			undecided[f.def] = append(undecided[f.def], f)
			kev, age := "no", fmt.Sprintf("%d / %d", f.age, f.ceiling)
			if f.kev {
				kev = "yes"
			}
			if f.age > f.ceiling {
				age = "**" + age + "**"
			}
			want = append(want, fmt.Sprintf("| app-%04d | %s | %s | %s | %s | %s | %s | undecided, awaiting a triage decision ([tracker#%d](%s)) |",
				f.def, f.id, f.pkg, f.sev, kev, today.AddDate(0, 0, -f.age).Format("2006-01-02"), age, 1000+f.def, issueURL(f.def)))
		}
		if first := "| app-0900 | CVE-2026-10900 | golang/stdlib | HIGH | yes | 2026-09-13 | **100 / 14** | undecided, awaiting a triage decision ([tracker#1900](https://github.com/example/tracker/issues/1900)) |"; want[0] != first {
			t.Fatalf("the test's own first row: got %q, want %q", want[0], first)
		}

		half, ten := 2.5, 10.0
		s := StatusData{
			SchemaVersion: 1, GeneratedAt: "2026-12-22T06:17:00Z", Month: "2026-12", Run: "https://github.com/mm-weber/dhc-pipeline/actions/runs/7",
			Policy:     StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14},
			Aggregates: StatusAggregates{Findings: 4000, Undecided: 2000, OverCeiling: 14, Decided: 1000, Fixed: 1000, OldestUndecidedDays: days(150), MedianDaysToDecision: &half, MedianDaysToFix: &ten},
			Support:    &SupportStatement{SupportedSet: "the digests each definition's current tags: reference", Superseded: "scanned and attested daily; outside issue scope"},
			Provenance: &ProvenanceStatus{Mode: "report", Covered: 2000, Total: 3000},
		}
		for def := range 1000 {
			s.Repositories = append(s.Repositories, RepoStatus{Repository: repo(def), Digests: []DigestStatus{
				{Digest: digest(def), Tags: []string{"1-alpine3.23", "1.0.0-alpine3.23"}, Platforms: []string{"linux/amd64", "linux/arm64"}, Scanned: true, Document: true}}})
			s.Provenance.Uncovered = append(s.Provenance.Uncovered, repo(def)+"@"+digest(def))

			open := undecided[def]
			for n := len(open); n < 2; n++ {
				open = append(open, finding{def, fmt.Sprintf("CVE-2026-%d%04d", 3+n, def), "golang/golang.org/x/net", "HIGH", false, 1 + def%20, 90})
			}
			for _, f := range open {
				s.Findings = append(s.Findings, FindingClock{Repository: repo(def), ID: f.id, Package: "pkg:" + f.pkg, Severity: f.sev, KEV: f.kev, Digests: []string{digest(def)},
					Status: "undecided", FirstSeen: today.AddDate(0, 0, -f.age).Format(time.RFC3339), AgeDays: days(f.age), CeilingDays: days(f.ceiling), OverCeiling: f.age > f.ceiling,
					Attested: &AttestedDecision{Status: "under_investigation", Summary: "undecided, awaiting a triage decision",
						Links: []Link{{Label: fmt.Sprintf("tracker#%d", 1000+def), URL: issueURL(def)}}}})
			}
			// every row not to be shown is a CVE of 2025
			s.Findings = append(s.Findings,
				FindingClock{Repository: repo(def), ID: fmt.Sprintf("CVE-2025-1%04d", def), Package: "pkg:golang/stdlib", Severity: "HIGH", Digests: []string{digest(def)},
					Status: "decided", Decision: "affected", FirstSeen: "2026-09-01T00:00:00Z", Decided: "2026-09-03T00:00:00Z", DaysToDecision: days(2)},
				FindingClock{Repository: repo(def), ID: fmt.Sprintf("CVE-2025-2%04d", def), Package: "pkg:apk/alpine/openssl", Severity: "CRITICAL",
					Status: "fixed", FirstSeen: "2026-12-01T00:00:00Z", Fixed: "2026-12-11", DaysToFix: days(10)})
		}
		s.Findings = append(s.Findings, FindingClock{Repository: "ghcr.io/mm-weber/dhc-copy/drill-app", ID: "CVE-2025-30204", Severity: "HIGH", Status: "removed", FirstSeen: "2026-08-01T00:00:00Z"})
		slices.Reverse(s.Findings) // so no tie is right by the input's order
		var wantDates []string
		for n := range 50 { // oldest first, as the file is appended to
			date := time.Date(2026, 10, 1+n, 0, 0, 0, 0, time.UTC).Format("2006-01-02")
			s.Revocations = append(s.Revocations, Revocation{Image: repo(n), Digest: digest(5000 + n), Reason: "the 1.0.0 build shipped a compromised upstream tarball", Replacement: digest(6000 + n),
				Advisory: fmt.Sprintf("https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-1111-2222-%04d", n), Date: date})
			if n >= 30 {
				wantDates = append(wantDates, date)
			}
		}
		slices.Reverse(wantDates)
		var earlier []string
		for n := range 24 {
			e := EarlierIssue{Number: 900 - n, Month: time.Date(2026, time.Month(11-n), 1, 0, 0, 0, 0, time.UTC).Format("2006-01")}
			s.EarlierIssues = append(s.EarlierIssues, e)
			earlier = append(earlier, fmt.Sprintf("#%d (%s)", e.Number, e.Month))
		}

		body := RenderStatusSummary(s, SummaryOptions{Findings: 20, IndexURL: indexURL, PageURL: pageURL})

		if len(body) >= 20000 {
			t.Errorf("the body stays under 20000 characters: got %d", len(body))
		}
		if got := tableRows(body, header); !slices.Equal(got, want) {
			t.Errorf("the 20 worst undecided findings, in order: got %d rows\n%s\nwant %d rows\n%s", len(got), strings.Join(got, "\n"), len(want), strings.Join(want, "\n"))
		}
		above, _, _ := strings.Cut(body, header)
		if !strings.Contains(above, "20 of 2000 undecided findings") {
			t.Errorf("above the table a sentence says how many are shown of how many: %q is not there", "20 of 2000 undecided findings")
		}
		for _, line := range []string{
			StatusMarker,
			"<!-- catalogue-status-month: 2026-12 -->",
			"Earlier months: " + strings.Join(earlier, ", "),
			"The supported set is the digests each definition's current tags: reference; a superseded tag-referenced digest is scanned and attested daily; outside issue scope (the support statement, `catalogue-policy.yaml` `triage.support`, Req 6.49).",
			"- generated: 2026-12-22T06:17:00Z ([run](https://github.com/mm-weber/dhc-pipeline/actions/runs/7))",
			"- findings: 4000; undecided: 2000 (over ceiling: 14, oldest: 150 days); decided: 1000; fixed: 1000",
			"- median days to decision: 2.5; median days to fix: 10",
		} {
			if !slices.Contains(strings.Split(body, "\n"), line) {
				t.Errorf("the body carries the line %q", line)
			}
		}
		for _, part := range []string{"](" + indexURL + ")", allRows, "](" + pageURL + ")", "\n- revocations: 50 (Req 9.5)"} {
			if !strings.Contains(body, part) {
				t.Errorf("the body carries %q", part)
			}
		}

		// the first twenty references, in the order given, then the rest as a number
		var refs []string
		for _, ref := range s.Provenance.Uncovered[:20] {
			refs = append(refs, "`"+ref[:strings.Index(ref, "@")]+"@"+shortDigest(ref[strings.Index(ref, "@")+1:])+"`")
		}
		wantStart := "- provenance: 2000 of 3000 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode report, Req 2.29); not covered: " + strings.Join(refs, ", ")
		var provenance string
		for _, l := range strings.Split(body, "\n") {
			if strings.HasPrefix(l, "- provenance:") {
				provenance = l
			}
		}
		if !strings.HasPrefix(provenance, wantStart) || !strings.HasSuffix(provenance, "and 980 more") || strings.Count(provenance, "@sha256:") != 20 {
			t.Errorf("the provenance line names 20 references and counts the rest:\n got %q\nwant %q, then \"and 980 more\"", provenance, wantStart)
		}

		revocations := tableRows(body, revHeader)
		var dates []string
		for _, r := range revocations {
			dates = append(dates, cell(r, 3))
		}
		if !slices.Equal(dates, wantDates) {
			t.Errorf("the 20 newest revocations, newest first:\n got %v\nwant %v", dates, wantDates)
		}
		// the empty line keeps Markdown from reading it as one more row
		if len(revocations) == 0 || !strings.Contains(body, revocations[len(revocations)-1]+"\n\nand 30 more") {
			t.Errorf("after the revocations table and an empty line, a line says %q", "and 30 more")
		}

		if strings.Contains(body, "```") || strings.Contains(body, "JSON block") {
			t.Errorf("the body holds no fenced JSON block and speaks of none")
		}
		if strings.Contains(body, "CVE-2025-") {
			t.Errorf("no decided, fixed or removed finding is listed, but the body names one")
		}
	})

	t.Run("fewer undecided than the limit", func(t *testing.T) {
		s := pageStatus()
		s.Findings = append(s.Findings, FindingClock{Repository: pageValkey, ID: "CVE-2026-7", Severity: "HIGH", Digests: []string{valkeyIdx}, Status: "undecided", FirstSeen: "2026-08-20T00:00:00Z", AgeDays: days(20), CeilingDays: days(90)})
		s.Aggregates.Findings, s.Aggregates.Undecided = 7, 3

		body := RenderStatusSummary(s, SummaryOptions{Findings: 20, IndexURL: indexURL, PageURL: pageURL})

		var got []string
		for _, r := range tableRows(body, header) {
			got = append(got, cell(r, 2))
		}
		if want := []string{"CVE-2026-2", "CVE-2026-7", "CVE-2026-1"}; !slices.Equal(got, want) {
			t.Errorf("all three undecided findings and no other: got %v, want %v", got, want)
		}
		if !strings.Contains(body, "3 of 3 undecided findings") {
			t.Errorf("the sentence says all are shown: %q is not there", "3 of 3 undecided findings")
		}
		if more := andMore.FindString(body); more != "" {
			t.Errorf("nothing is left out, but the body says %q", more)
		}
	})

	t.Run("none undecided and no page", func(t *testing.T) {
		s := pageStatus()
		s.Findings = slices.DeleteFunc(s.Findings, func(f FindingClock) bool { return f.Status == "undecided" })
		s.Aggregates.Findings, s.Aggregates.Undecided, s.Aggregates.OverCeiling, s.Aggregates.OldestUndecidedDays = 4, 0, 0, nil

		body := RenderStatusSummary(s, SummaryOptions{Findings: 20, IndexURL: indexURL})

		if !strings.Contains(body, "No finding is undecided") {
			t.Errorf("the body says there is nothing to decide: %q is not there", "No finding is undecided")
		}
		if strings.Contains(body, header) {
			t.Errorf("with none undecided there is no table")
		}
		if !strings.Contains(body, "]("+indexURL+")") || !strings.Contains(body, allRows) {
			t.Errorf("the index is linked all the same, as %q", allRows)
		}
		if strings.Contains(body, "]()") {
			t.Errorf("without a page URL no page is linked, but there is an empty link")
		}
	})
}
