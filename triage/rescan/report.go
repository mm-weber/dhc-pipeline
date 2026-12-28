// Package rescan is a pure "reporter" for the CVE rescan pipeline. It takes
// scan + enrichment data (all plain data, no network or I/O) and decides which
// NEW HIGH/CRITICAL CVEs warrant a GitHub issue, producing the templated issue
// content.
package rescan

import (
	"encoding/json"
	"fmt"
	"slices"
	"sort"
	"strconv"
	"strings"
)

// ---- Trivy image-scan JSON (subset we consume) ----
type TrivyReport struct {
	CreatedAt    string        `json:"CreatedAt"`
	ArtifactName string        `json:"ArtifactName"`
	Trivy        TrivyVersion  `json:"Trivy"` // the scanner's own version block (Req 6.55)
	Results      []TrivyResult `json:"Results"`
}
type TrivyVersion struct {
	Version string `json:"Version"`
}
type TrivyResult struct {
	Target          string      `json:"Target"`
	Vulnerabilities []TrivyVuln `json:"Vulnerabilities"`
	// The findings a VEX statement or an accepted-risk exception suppressed,
	// present because every scan runs --show-suppressed (Req 6.55): a
	// finding is "absent" only when it is neither reported nor suppressed.
	ExperimentalModifiedFindings []TrivyModified `json:"ExperimentalModifiedFindings"`
}
type TrivyModified struct {
	Type      string    `json:"Type"`
	Status    string    `json:"Status"`
	Source    string    `json:"Source"`
	Statement string    `json:"Statement"`
	Finding   TrivyVuln `json:"Finding"`
}
type TrivyVuln struct {
	VulnerabilityID  string `json:"VulnerabilityID"`
	PkgName          string `json:"PkgName"`
	InstalledVersion string `json:"InstalledVersion"`
	FixedVersion     string `json:"FixedVersion"`
	Severity         string `json:"Severity"`
	Title            string `json:"Title"`
	PrimaryURL       string `json:"PrimaryURL"`
	// The package the finding is about, as the report identifies it: its
	// purl, empty where the report names none.
	PkgIdentifier TrivyPkgIdentifier `json:"PkgIdentifier"`
}
type TrivyPkgIdentifier struct {
	PURL string `json:"PURL"`
}

// ---- EPSS (FIRST.org) response (subset) ----
type EPSSResponse struct {
	Data []EPSSItem `json:"data"`
}
type EPSSItem struct {
	CVE        string `json:"cve"`
	EPSS       string `json:"epss"`
	Percentile string `json:"percentile"`
}
type EPSSScore struct {
	Score      float64
	Percentile float64
}

// ---- CISA KEV catalog (subset) ----
type KEVCatalog struct {
	Count           *int      `json:"count"` // the feed's own tally of its list; a pointer so a missing field is told from 0
	Vulnerabilities []KEVItem `json:"vulnerabilities"`
}
type KEVItem struct {
	CveID     string `json:"cveID"`
	DateAdded string `json:"dateAdded"` // the day the catalogue listed the id (YYYY-MM-DD)
}

// ---- aggregated finding ----
type Package struct {
	Name      string
	Installed string
	Fixed     string
}
type Finding struct {
	CVE      string
	Severity string    // "CRITICAL" or "HIGH" (max across images)
	Images   []string  // sorted, unique ArtifactNames where this CVE appears
	Packages []Package // sorted by Name, unique
	Title    string
	URL      string
}

// ---- output ----
type Issue struct {
	CVE      string   `json:"cve"`
	Severity string   `json:"severity"`
	Images   []string `json:"images"`
	Title    string   `json:"title"`
	Body     string   `json:"body"`
	Labels   []string `json:"labels"`
}

// ---- inputs to BuildIssues (all data, no I/O) ----
type Inputs struct {
	// Aperture is the decision aperture in rank order, first = most severe,
	// as declared in catalogue-policy.yaml (Req 6.49). Nothing outside it is
	// reported; nothing inside it is hard-coded here (task 10.1).
	Aperture []string
	Reports  []TrivyReport
	EPSS     map[string]EPSSScore
	// EPSSFailedOn is the day (YYYY-MM-DD) today's EPSS lookup failed on;
	// empty means the lookup answered (F18).
	EPSSFailedOn string
	// EPSSAsked is the set of ids today's EPSS lookup asked for (review H1).
	EPSSAsked map[string]bool
	KEV       map[string]bool
	// KEVListed is cve id to the catalogue entry's dateAdded (ParseKEVDates).
	KEVListed map[string]string
	Existing  map[string]bool
	// BodyBudget is the most bytes a body takes; zero means IssueBodyBudget.
	BodyBudget int
	// Releases is <repository>@<platform manifest> to its full release tags (ParseReleases, Req 6.75).
	Releases map[string][]string
}

// Aggregate collapses all HIGH/CRITICAL vulns across reports into one Finding
// per CVE. Severity = max across images (CRITICAL > HIGH). Images and Packages
// are de-duplicated and sorted (Images ascending; Packages by Name). Non-
// HIGH/CRITICAL severities are ignored. Result sorted: CRITICAL before HIGH,
// then CVE id ascending.
func Aggregate(reports []TrivyReport, aperture []string) []Finding {
	type agg struct {
		rank   int
		sev    string
		images map[string]bool
		pkgs   map[string]Package
		title  string
		url    string
	}
	byCVE := map[string]*agg{}
	for _, report := range reports {
		for _, result := range report.Results {
			for _, v := range result.Vulnerabilities {
				rank := sevRank(v.Severity, aperture)
				if rank == 0 {
					continue // outside the declared aperture
				}
				a := byCVE[v.VulnerabilityID]
				if a == nil {
					a = &agg{images: map[string]bool{}, pkgs: map[string]Package{}}
					byCVE[v.VulnerabilityID] = a
				}
				if rank > a.rank {
					a.rank = rank
					a.sev = strings.ToUpper(v.Severity)
				}
				a.images[report.ArtifactName] = true
				if _, seen := a.pkgs[v.PkgName]; !seen {
					a.pkgs[v.PkgName] = Package{
						Name:      v.PkgName,
						Installed: v.InstalledVersion,
						Fixed:     v.FixedVersion,
					}
				}
				if a.title == "" {
					a.title = v.Title
				}
				if a.url == "" {
					a.url = v.PrimaryURL
				}
			}
		}
	}

	findings := make([]Finding, 0, len(byCVE))
	for cve, a := range byCVE {
		images := make([]string, 0, len(a.images))
		for img := range a.images {
			images = append(images, img)
		}
		sort.Strings(images)

		pkgs := make([]Package, 0, len(a.pkgs))
		for _, p := range a.pkgs {
			pkgs = append(pkgs, p)
		}
		sort.Slice(pkgs, func(i, j int) bool { return pkgs[i].Name < pkgs[j].Name })

		findings = append(findings, Finding{
			CVE:      cve,
			Severity: a.sev,
			Images:   images,
			Packages: pkgs,
			Title:    a.title,
			URL:      a.url,
		})
	}

	sort.Slice(findings, func(i, j int) bool {
		ri, rj := sevRank(findings[i].Severity, aperture), sevRank(findings[j].Severity, aperture)
		if ri != rj {
			return ri > rj // most severe first, in the aperture's own order
		}
		return findings[i].CVE < findings[j].CVE
	})
	return findings
}

// sevRank ranks a Trivy severity by its position in the declared aperture:
// the first entry ranks highest, anything outside the aperture is 0.
func sevRank(s string, aperture []string) int {
	s = strings.ToUpper(s)
	for i, a := range aperture {
		if strings.ToUpper(a) == s {
			return len(aperture) - i
		}
	}
	return 0
}

// BuildIssues aggregates, drops CVEs already tracked (in.Existing[cve]==true),
// enriches with EPSS + KEV (and the day of the KEV listing, in.KEVListed), renders title/body/labels, and returns issues sorted
// CRITICAL-first, then EPSS score descending, then CVE id ascending.
func BuildIssues(in Inputs) []Issue {
	type enriched struct {
		f       Finding
		epss    EPSSScore
		hasEPSS bool
		kev     bool
		kevDate string
	}

	var items []enriched
	for _, f := range Aggregate(in.Reports, in.Aperture) {
		if in.Existing[f.CVE] {
			continue // already-tracked CVE: no new issue
		}
		s, ok := in.EPSS[f.CVE]
		items = append(items, enriched{
			f:       f,
			epss:    s,
			hasEPSS: ok,
			kev:     in.KEV[f.CVE],
			kevDate: in.KEVListed[f.CVE],
		})
	}

	sort.Slice(items, func(i, j int) bool {
		ri, rj := sevRank(items[i].f.Severity, in.Aperture), sevRank(items[j].f.Severity, in.Aperture)
		if ri != rj {
			return ri > rj // most severe block first
		}
		if items[i].epss.Score != items[j].epss.Score {
			return items[i].epss.Score > items[j].epss.Score // EPSS descending
		}
		return items[i].f.CVE < items[j].f.CVE // then CVE id ascending
	})

	budget := in.BodyBudget
	if budget == 0 {
		budget = IssueBodyBudget
	}

	issues := make([]Issue, 0, len(items))
	for _, it := range items {
		issues = append(issues, renderIssue(it.f, it.epss, it.hasEPSS, in.EPSSFailedOn, it.kev, it.kevDate, in.Releases, budget))
	}
	return issues
}

// IssueBodyBudget is the most bytes an issue body takes (Req 6.75; task 26.6.2).
// GitHub documents 65,536 characters for a body: the 5,536 left free are room
// for the cells RefreshIssueBody rewrites later. Bytes, since a body never holds
// more characters than bytes.
const IssueBodyBudget = 60000

// renderIssue turns an enriched Finding into the templated GitHub Issue. EPSS
// scores CVE ids only, so the EPSS cell of any other id (a GHSA advisory, for
// example) says so; a CVE id without a score reads "n/a", unless the lookup
// failed (epssFailedOn is its day, empty when it answered): then the cell names
// the failure and its day, since a failed lookup is not "no score" (F18). The
// KEV cell of a listed id reads "yes (listed <kevListed>)", kevListed being the
// catalogue entry's dateAdded, or plain "yes" where the entry carries none (F19).
// The affected images row names, for each repository of f.Images, one
// <repository>:<tag> per full release tag that releases holds for those images,
// and the bare repository for an image with none, each once, sorted, with no
// digest (Req 6.75); the issue's Images keep the full references. The row gets
// the bytes the rest of the body leaves of budget. The title names the
// repositories alone, by their last path segment (Req 6.3).
func renderIssue(f Finding, epss EPSSScore, hasEPSS bool, epssFailedOn string, kev bool, kevListed string, releases map[string][]string, budget int) Issue {
	repos := make([]string, len(f.Images))
	for i, image := range f.Images {
		repos[i] = imageRepo(image)
	}
	slices.Sort(repos)
	repos = slices.Compact(repos)
	names := shortNames(repos)

	var entries []string
	for _, image := range f.Images {
		repo, tags := imageRepo(image), releases[image]
		if len(tags) == 0 {
			entries = append(entries, repo)
		}
		for _, tag := range tags {
			entries = append(entries, repo+":"+tag)
		}
	}
	slices.Sort(entries)
	entries = slices.Compact(entries)

	epssCell := epssNoScoreCell
	if hasEPSS {
		epssCell = epssScoreCell(epss)
	} else if !strings.HasPrefix(f.CVE, "CVE-") {
		epssCell = "n/a (no CVE id; EPSS scores CVEs only)"
	} else if epssFailedOn != "" {
		epssCell = fmt.Sprintf("%s (lookup failed on %s)", epssUnavailable, epssFailedOn)
	}
	kevCell := kevCellFor(kev, kevListed)

	var b strings.Builder
	fmt.Fprintf(&b, "## %s — %s\n\n", f.CVE, f.Severity)
	fmt.Fprintf(&b, "<!-- rescan-cve: %s -->\n\n", f.CVE)

	b.WriteString("| Field | Value |\n")
	b.WriteString("|---|---|\n")
	fmt.Fprintf(&b, "| Severity | %s |\n", f.Severity)
	fmt.Fprintf(&b, "%s%s%s\n", epssRowStart, epssCell, rowEnd)
	fmt.Fprintf(&b, "%s%s%s\n", kevRowStart, kevCell, rowEnd)
	head := b.String()
	b.Reset() // from here on b holds what follows the image rows

	b.WriteString("\n### Package(s)\n\n")
	for _, p := range f.Packages {
		if p.Fixed == "" {
			fmt.Fprintf(&b, "- `%s` %s → no fix available\n", p.Name, p.Installed)
		} else {
			fmt.Fprintf(&b, "- `%s` %s → fixed in %s\n", p.Name, p.Installed, p.Fixed)
		}
	}
	b.WriteString("\n")

	b.WriteString("### Details\n\n")
	if f.Title != "" {
		fmt.Fprintf(&b, "%s\n\n", f.Title)
	}
	if f.URL != "" {
		fmt.Fprintf(&b, "%s\n\n", f.URL)
	}

	b.WriteString("### Triage\n\n")
	b.WriteString("- [ ] Assess exploitability in our build context.\n")
	b.WriteString("- [ ] If not-affected, publish an OpenVEX statement under `triage/vex/` (task 7.3) and record it in `triage/LOG.md`.\n")
	// The issue's page then lists the fix, and a closing keyword would close it
	// before the rescan's evidence does (Req 6.5, 6.52 to 6.54).
	b.WriteString("- [ ] If a fix is warranted, open a version-bump or rebuild pull request that names this issue's number in its description or in a comment, with no closing keyword (Req 6.5).\n")

	tail := b.String()

	return Issue{
		CVE:      f.CVE,
		Severity: f.Severity,
		Images:   f.Images,
		Title:    fmt.Sprintf("%s: %s in %s", f.CVE, f.Severity, titleNames(names)),
		Body:     head + imageRows(entries, budget-len(head)-len(tail)) + tail,
		Labels:   []string{"security", "cve", "severity:" + strings.ToLower(f.Severity)},
	}
}

// imageRows is the table's affected images row, holding as many of entries from
// the start as fit in room bytes. A second row, written only when an entry is
// left out, counts those and takes its bytes from the same room. With no room
// for any entry the first row is empty.
func imageRows(entries []string, room int) string {
	const start, end = "| Affected images | ", rowEnd + "\n"
	named, cell, leftOut := len(entries), len(strings.Join(entries, ", ")), ""
	for named > 0 && len(start)+cell+len(end)+len(leftOut) > room {
		named--
		cell -= len(entries[named])
		if named > 0 {
			cell -= len(", ")
		}
		leftOut = fmt.Sprintf("| Images left out | %d of %d |\n", len(entries)-named, len(entries))
	}
	return start + strings.Join(entries[:named], ", ") + end + leftOut
}

// The EPSS and CISA KEV rows of the issue table, and the cell wordings that
// renderIssue writes and RefreshIssueBody reads back or rewrites.
const (
	epssRowStart    = "| EPSS | "
	kevRowStart     = "| CISA KEV | "
	rowEnd          = " |"
	epssNoScoreCell = "n/a"
	epssUnavailable = "unavailable" // how the cell of a failed lookup starts
)

// epssScoreCell is the EPSS cell of an id the lookup scored.
func epssScoreCell(s EPSSScore) string {
	return fmt.Sprintf("%.4f (%.1f pct)", s.Score, s.Percentile*100)
}

// kevCellFor is the CISA KEV cell: "no", or for a listed id "yes (listed
// <day>)", plain "yes" where the catalogue entry carries no day.
func kevCellFor(kev bool, listed string) string {
	if !kev {
		return "no"
	}
	if listed == "" {
		return "yes"
	}
	return fmt.Sprintf("yes (listed %s)", listed)
}

// RefreshIssueBody brings the EPSS and CISA KEV rows of a filed issue's body
// up to today's inputs for the id (F18, F19). The CISA KEV row is rewritten to
// the cell today's inputs give, whatever it said. The EPSS row is rewritten
// only when its cell starts with "unavailable", today's lookup answered
// (in.EPSSFailedOn empty) and it asked for the id (in.EPSSAsked[id], review
// H1): to the score, or to "n/a" when the lookup has none for the id. An id
// the lookup did not ask keeps its unavailable cell, and a scored or n/a cell
// is never touched. Rows are matched at line
// start and must end with the table's closing " |"; every other byte of the
// body is kept, and changed is true only when the text differs.
func RefreshIssueBody(body, id string, in Inputs) (newBody string, changed bool) {
	lines := strings.Split(body, "\n")
	for i, line := range lines {
		row := strings.TrimSuffix(line, "\r")
		cr := line[len(row):]
		if !strings.HasSuffix(row, rowEnd) {
			continue
		}
		switch {
		case strings.HasPrefix(row, kevRowStart):
			lines[i] = kevRowStart + kevCellFor(in.KEV[id], in.KEVListed[id]) + rowEnd + cr
		case strings.HasPrefix(row, epssRowStart+epssUnavailable) && in.EPSSFailedOn == "" && in.EPSSAsked[id]:
			cell := epssNoScoreCell
			if s, ok := in.EPSS[id]; ok {
				cell = epssScoreCell(s)
			}
			lines[i] = epssRowStart + cell + rowEnd + cr
		}
	}
	newBody = strings.Join(lines, "\n")
	return newBody, newBody != body
}

// shortName reduces a full image ref to its bare name: the last path segment
// with any :tag stripped (e.g. ghcr.io/mm-weber/dhc/grafana:0.1.0 -> grafana).
func shortName(ref string) string {
	name := ref
	if i := strings.LastIndex(name, "/"); i >= 0 {
		name = name[i+1:]
	}
	if i := strings.Index(name, ":"); i >= 0 {
		name = name[:i]
	}
	return name
}

// shortNames maps refs to unique short names, preserving input order.
func shortNames(refs []string) []string {
	seen := map[string]bool{}
	out := make([]string, 0, len(refs))
	for _, ref := range refs {
		n := shortName(ref)
		if !seen[n] {
			seen[n] = true
			out = append(out, n)
		}
	}
	return out
}

// titleNames joins names for the issue title, capping at 3 with a "+N more".
func titleNames(names []string) string {
	if len(names) <= 3 {
		return strings.Join(names, ", ")
	}
	return strings.Join(names[:3], ", ") + fmt.Sprintf(", +%d more", len(names)-3)
}

func ParseTrivy(data []byte) (TrivyReport, error) { // one report
	var r TrivyReport
	if err := json.Unmarshal(data, &r); err != nil {
		return TrivyReport{}, err
	}
	return r, nil
}

// ParseEPSS returns cve -> score for an EPSS answer, the epss and percentile
// strings parsed to float64. An answer that parses but holds no data list ({}
// or an error body) must not read as "the lookup answered, no scores", so it
// is refused unless it is an object whose 'data' is a list. An empty list is
// a valid answer and gives an empty map.
func ParseEPSS(data []byte) (map[string]EPSSScore, error) {
	var resp struct {
		Data *[]EPSSItem `json:"data"`
	}
	if err := json.Unmarshal(data, &resp); err != nil {
		return nil, err
	}
	if resp.Data == nil {
		return nil, fmt.Errorf("epss: the answer holds no 'data' list")
	}
	out := make(map[string]EPSSScore, len(*resp.Data))
	for _, item := range *resp.Data {
		score, err := strconv.ParseFloat(item.EPSS, 64)
		if err != nil {
			continue // skip rows with a malformed/empty epss value
		}
		pct, err := strconv.ParseFloat(item.Percentile, 64)
		if err != nil {
			continue
		}
		out[item.CVE] = EPSSScore{Score: score, Percentile: pct}
	}
	return out, nil
}

// ParseKEV returns cve -> true for every cveID of a KEV catalogue. A file that
// parses but holds no list ({} or an error body) must not read as "nothing is
// KEV-listed" (F26), so the catalogue is refused unless 'vulnerabilities' is a
// non-empty list and the feed's 'count' equals its length.
func ParseKEV(data []byte) (map[string]bool, error) {
	items, err := parseKEVItems(data)
	if err != nil {
		return nil, err
	}
	out := make(map[string]bool, len(items))
	for _, v := range items {
		out[v.CveID] = true
	}
	return out, nil
}

// ParseKEVDates returns cve id -> dateAdded for every entry of a KEV
// catalogue, under the same shape rule as ParseKEV. An entry without a
// dateAdded is still returned, with an empty date.
func ParseKEVDates(data []byte) (map[string]string, error) {
	items, err := parseKEVItems(data)
	if err != nil {
		return nil, err
	}
	out := make(map[string]string, len(items))
	for _, v := range items {
		out[v.CveID] = v.DateAdded
	}
	return out, nil
}

// parseKEVItems is the shape rule ParseKEV and ParseKEVDates share: the
// entries of a catalogue, or an error unless 'vulnerabilities' is a non-empty
// list and the feed's 'count' equals its length.
func parseKEVItems(data []byte) ([]KEVItem, error) {
	var cat KEVCatalog
	if err := json.Unmarshal(data, &cat); err != nil {
		return nil, err
	}
	if len(cat.Vulnerabilities) == 0 {
		return nil, fmt.Errorf("KEV catalogue: 'vulnerabilities' is missing or empty")
	}
	if cat.Count == nil {
		return nil, fmt.Errorf("KEV catalogue: 'count' is missing")
	}
	if *cat.Count != len(cat.Vulnerabilities) {
		return nil, fmt.Errorf("KEV catalogue: 'count' is %d but 'vulnerabilities' holds %d entries", *cat.Count, len(cat.Vulnerabilities))
	}
	return cat.Vulnerabilities, nil
}

func ParseExisting(data []byte) (map[string]bool, error) { // input is a JSON array of CVE strings -> set{cve:true}
	var cves []string
	if err := json.Unmarshal(data, &cves); err != nil {
		return nil, err
	}
	out := make(map[string]bool, len(cves))
	for _, cve := range cves {
		out[cve] = true
	}
	return out, nil
}
