// The evidence-based issue lifecycle over the supported set (task 10.6;
// Req 6.52 to 6.57). Lifecycle decides, from today's attested scan reports,
// the attested SBOMs and the merged triage artifacts, which open cve issues
// close and with which graded label, which closed ones reopen, and which
// open ones wear a stale resolved label. It records evidence, never a
// decision (Req 6.54): every comment names what was examined and what was
// found. Pure data in, data out; the command and the workflow do the
// reading and the gh calls.
package rescan

import (
	"encoding/json"
	"fmt"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
)

// ---- our own issue template, read back ----

type CVEIssue struct {
	Number   int
	ID       string // the hidden marker's id: the durable finding identity
	State    string // open | closed
	Labels   []string
	Images   []string  // what the issue named when filed
	Packages []Package // name, installed version and fixed versions when filed
	Filed    string    // when the issue was filed, RFC 3339 (gh's createdAt)
	// LeftOut is how many repositories the images row left out when filed,
	// Affected of how many (Req 6.75); both 0 for a body without that row.
	LeftOut  int
	Affected int
}

var (
	markerRe  = regexp.MustCompile(`<!--\s*rescan-cve:\s*([A-Za-z0-9][A-Za-z0-9._-]*)\s*-->`)
	imagesRe  = regexp.MustCompile(`(?m)^\|\s*Affected images\s*\|\s*(.*?)\s*\|\s*$`)
	leftOutRe = regexp.MustCompile(`(?m)^\|\s*Images left out\s*\|\s*(\d+) of (\d+)\s*\|\s*$`)
	packageRe = regexp.MustCompile("(?m)^- `([^`]+)` (\\S*) → (?:fixed in (.+?)|no fix available)\\s*$")
)

// ParseCVEIssue reads an issue the reporter filed: the marker is the finding
// identity, the images row, the row counting the images left out of it and the
// package lines are what it recorded at filing time (the versions a bump is
// measured against). An issue without the marker is not ours.
func ParseCVEIssue(number int, state string, labels []string, body string) (CVEIssue, bool) {
	m := markerRe.FindStringSubmatch(body)
	if m == nil {
		return CVEIssue{}, false
	}
	is := CVEIssue{Number: number, ID: m[1], State: strings.ToLower(state), Labels: labels}
	if im := imagesRe.FindStringSubmatch(body); im != nil {
		for _, ref := range strings.Split(im[1], ",") {
			if ref = strings.TrimSpace(ref); ref != "" {
				is.Images = append(is.Images, ref)
			}
		}
	}
	if lm := leftOutRe.FindStringSubmatch(body); lm != nil {
		// Digits only, so Atoi fails on overflow alone, and then gives the
		// largest int: the list still reads as cut.
		is.LeftOut, _ = strconv.Atoi(lm[1])
		is.Affected, _ = strconv.Atoi(lm[2])
	}
	for _, pm := range packageRe.FindAllStringSubmatch(body, -1) {
		is.Packages = append(is.Packages, Package{Name: pm[1], Installed: pm[2], Fixed: strings.TrimSpace(pm[3])})
	}
	return is, true
}

// ParseIssuesJSON reads `gh issue list --json number,state,body,labels,createdAt`.
func ParseIssuesJSON(data []byte) ([]CVEIssue, error) {
	var raw []struct {
		Number    int    `json:"number"`
		State     string `json:"state"`
		Body      string `json:"body"`
		CreatedAt string `json:"createdAt"`
		Labels    []struct {
			Name string `json:"name"`
		} `json:"labels"`
	}
	if err := json.Unmarshal(data, &raw); err != nil {
		return nil, err
	}
	out := []CVEIssue{}
	for _, r := range raw {
		labels := make([]string, 0, len(r.Labels))
		for _, l := range r.Labels {
			labels = append(labels, l.Name)
		}
		if is, ok := ParseCVEIssue(r.Number, r.State, labels, r.Body); ok {
			is.Filed = r.CreatedAt
			out = append(out, is)
		}
	}
	return out, nil
}

// ---- attested SBOMs and the scanner ----

type SBOMComponent struct {
	Type    string `json:"type"`
	Name    string `json:"name"`
	Version string `json:"version"`
	PURL    string `json:"purl"`
}

// ParseCycloneDX accepts the bare CycloneDX document or the in-toto statement
// verify-attestation returns it in.
func ParseCycloneDX(data []byte) ([]SBOMComponent, error) {
	var doc struct {
		Predicate  *struct{ Components []SBOMComponent } `json:"predicate"`
		Components []SBOMComponent                       `json:"components"`
	}
	if err := json.Unmarshal(data, &doc); err != nil {
		return nil, err
	}
	if doc.Predicate != nil {
		return doc.Predicate.Components, nil
	}
	return doc.Components, nil
}

type Scanner struct {
	Version     string
	DBUpdatedAt string
}

// ParseScanner reads `trivy version --format json`: the scanner and the
// vulnerability database the run scanned with (Req 6.55).
func ParseScanner(data []byte) (Scanner, error) {
	var v struct {
		Version string `json:"Version"`
		DB      struct {
			UpdatedAt string `json:"UpdatedAt"`
		} `json:"VulnerabilityDB"`
	}
	if err := json.Unmarshal(data, &v); err != nil {
		return Scanner{}, err
	}
	return Scanner{Version: v.Version, DBUpdatedAt: v.DB.UpdatedAt}, nil
}

func (s Scanner) String() string {
	return fmt.Sprintf("scanner trivy %s, vulnerability database updated %s", orUnknown(s.Version), orUnknown(s.DBUpdatedAt))
}
func orUnknown(s string) string {
	if s == "" {
		return "unknown"
	}
	return s
}

// ---- inputs and actions ----

type LifecycleInputs struct {
	Aperture   []string
	Issues     []CVEIssue                 // every cve issue, open and closed
	Digests    []SupportedDigest          // the supported set with today's reports
	SBOMs      map[string][]SBOMComponent // platform manifest digest -> its attested CycloneDX components
	Scanner    Scanner
	VEXSources map[string][]string      // finding id -> the source files under triage/vex naming it
	Labels     map[string]string        // evidence grade -> label name (catalogue-policy.yaml); default resolved:<grade>
	Earlier    map[string]EarlierReport // platform manifest digest -> the scan report attested to it before today, read through verification (FR-3); absent: none was read

	EvidenceLines int // the most evidence lines a comment shows (catalogue-policy.yaml, triage.comment_evidence_lines)
}

// EarlierReport is a scan report attested before today: a failed
// `cosign attest --replace` writes nothing over it (FR-3).
type EarlierReport struct {
	Report     TrivyReport
	AttestedAt string  // when it was attested, RFC 3339
	Scanner    Scanner // the scanner and database versions it was made with
}

// EvidenceFile names the file holding an action's evidence (Req 6.72).
type EvidenceFile struct {
	Path   string `json:"path"`   // evidence/<issue number>.json, under the command's --evidence-dir
	SHA256 string `json:"sha256"` // of the file's bytes, in hex
}
type CloseAction struct {
	Number       int          `json:"number"`
	ID           string       `json:"id"`
	Label        string       `json:"label"`
	RemoveLabels []string     `json:"remove_labels"` // stale resolved labels of another grade
	Comment      string       `json:"comment"`
	Evidence     Evidence     `json:"-"`             // what the close rests on, whole (Req 6.72)
	EvidenceFile EvidenceFile `json:"evidence_file"` // filled by the command
}
type ReopenAction struct {
	Number       int          `json:"number"`
	ID           string       `json:"id"`
	Comment      string       `json:"comment"`
	RemoveLabels []string     `json:"remove_labels"`
	Evidence     Evidence     `json:"-"`             // what the reopen rests on, whole (Req 6.72)
	EvidenceFile EvidenceFile `json:"evidence_file"` // filled by the command
}
type RelabelAction struct { // an open issue that stays open wearing a resolved label
	Number       int      `json:"number"`
	ID           string   `json:"id"`
	RemoveLabels []string `json:"remove_labels"`
	Reason       string   `json:"reason"`
}
type KeptIssue struct {
	Number int    `json:"number"`
	ID     string `json:"id"`
	Reason string `json:"reason"`
}
type LifecycleActions struct {
	Close   []CloseAction   `json:"close"`
	Reopen  []ReopenAction  `json:"reopen"`
	Relabel []RelabelAction `json:"relabel"`
	Kept    []KeptIssue     `json:"kept"`
	Held    []KeptIssue     `json:"held"` // the actions kept because evidence on a manifest was missing today (FR-4)
}

const grades = "fixed removed not_affected accepted absent"

func (in LifecycleInputs) labelFor(grade string) string {
	if l := in.Labels[grade]; l != "" {
		return l
	}
	return "resolved:" + grade
}

// resolvedLabels are the labels on an issue that this lifecycle owns.
func (in LifecycleInputs) resolvedLabels(labels []string) []string {
	owned := map[string]bool{}
	for _, g := range strings.Fields(grades) {
		owned[in.labelFor(g)] = true
	}
	out := []string{}
	for _, l := range labels {
		if owned[l] || strings.HasPrefix(l, "resolved:") {
			out = append(out, l)
		}
	}
	return out
}

// ---- evidence ----

type coverage struct {
	kind      string // accepted | not_affected | fixed
	source    string // the document or ignorefile the scanner applied
	statement string
}
type sighting struct { // one platform manifest's report on one finding
	repo, index, manifest string
	tags                  []string
	reported              bool
	inAperture            bool
	severity              string
	coverage              []coverage
	unattested            bool // the digest's scan reports were not attested today
}

// coverageOf is the coverage a suppressed finding carries: an accepted-risk
// exception is `accepted`, an OpenVEX statement its status; any other
// suppression covers nothing.
func coverageOf(f reportFinding) (coverage, bool) {
	var kind string
	switch f.Suppressed.Status {
	case "ignored":
		kind = "accepted"
	case "not_affected", "fixed":
		kind = f.Suppressed.Status
	default:
		return coverage{}, false
	}
	return coverage{kind: kind, source: f.Suppressed.Source, statement: f.Suppressed.Statement}, true
}

// state is a finding's whole state on a manifest, as FR-3 compares an
// earlier attested report with the day's scan: whether it is reported, and
// the kind and source of every suppression that covers it.
func (s *sighting) state() string {
	set := map[string]bool{}
	for _, c := range s.coverage {
		set[c.kind+" "+c.source] = true
	}
	keys := make([]string, 0, len(set))
	for k := range set {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return fmt.Sprintf("%t %q", s.reported, keys)
}

type digestRef struct {
	repo, index string
	tags        []string
	manifests   []string
	earlier     bool // counted on the scan reports attested before today (FR-3)
}

func short(ref string) string {
	if len(ref) > 19 {
		return ref[:19] + "…"
	}
	return ref
}
func refOf(repo, digest string) string { return repo + "@" + short(digest) }
func without(labels []string, keep string) []string {
	out := []string{}
	for _, l := range labels {
		if l != keep {
			out = append(out, l)
		}
	}
	return out
}

// Lifecycle is the decision, as specified: an open issue closes when its
// finding is absent from every supported digest's report (Req 6.52) or
// covered on every one that lists it (Req 6.53), graded by the evidence
// (Req 6.56); a closed issue reopens when its finding is reported again on
// a supported digest (Req 6.57). A supported digest without a complete set
// of reports today, or whose reports were not attested today, blocks every
// close, because absence cannot be read from a scan that did not happen or
// from reports that are no evidence; a reopen needs only the positive
// evidence, read from an attested report.
func Lifecycle(in LifecycleInputs) LifecycleActions {
	sightings := map[string][]sighting{}
	held := map[string][]string{}  // finding id -> manifests whose earlier attested report disagrees with the day's scan on it
	earlierOf := map[string]bool{} // repo@digest -> counted on the scan reports attested before today (FR-3)
	supported := []digestRef{}     // every supported digest, scanned completely today or not
	examined := []digestRef{}
	unscanned := []string{}
	notAttested := []string{} // the entries of unscanned whose scan reports were not attested today, with no earlier report standing in (FR-4)
	for _, d := range in.Digests {
		complete, missing := d.scanState()
		if !complete {
			what := "no report today"
			if len(missing) > 0 {
				ms := make([]string, 0, len(missing))
				for _, m := range missing {
					ms = append(ms, short(m))
				}
				what = "no report today for manifest(s) " + strings.Join(ms, ", ")
			}
			unscanned = append(unscanned, fmt.Sprintf("%s (%s)", refOf(d.Repository, d.Digest), what))
		}
		// Req 6.52, 6.54, 6.57: reports whose attestation failed today (the
		// "definition unreadable" or "scan report attestation" step of
		// scripts/reattest.sh) are no evidence, for a close or a reopen.
		// FR-4b: nor are the reports of a digest the re-attestation skipped
		// as not scanned completely; its skip line attests none of them.
		skipped := d.Attestation == DigestAttestedEarlier || d.Attestation == DigestNotAttested || d.Attestation == DigestAttestationUnknown
		unattested := skipped || d.Attestation == DigestNotReattestedToday && (d.AttestationFailed == "definition unreadable" || d.AttestationFailed == "scan report attestation")
		ref := digestRef{repo: d.Repository, index: d.Digest, tags: d.Tags}
		for _, r := range d.Reports {
			m := manifestOf(r)
			ref.manifests = append(ref.manifests, m)
			seen := map[string]*sighting{}
			eachFinding(r, func(f reportFinding) {
				s := seen[f.ID]
				if s == nil {
					s = &sighting{repo: d.Repository, index: d.Digest, manifest: m, tags: d.Tags, unattested: unattested}
					seen[f.ID] = s
				}
				rank := sevRank(f.Severity, in.Aperture)
				if f.Reported {
					s.reported = true
					if rank > 0 {
						s.inAperture = true
					}
					if rank > sevRank(s.severity, in.Aperture) || s.severity == "" {
						s.severity = f.Severity
					}
					return
				}
				if c, ok := coverageOf(f); ok {
					s.coverage = append(s.coverage, c)
				}
			})
			ids := make([]string, 0, len(seen))
			for id := range seen {
				ids = append(ids, id)
			}
			sort.Strings(ids)
			for _, id := range ids {
				sightings[id] = append(sightings[id], *seen[id])
			}
			// FR-3, FR-4: the earlier attested report counts as this
			// manifest's evidence on a finding only where it agrees with the
			// day's unattested scan on that finding; where they disagree, the
			// manifest has no evidence on it.
			if e, ok := in.Earlier[m]; ok && unattested {
				named := map[string]*sighting{} // finding id -> its state on the earlier report
				eachFinding(e.Report, func(f reportFinding) {
					if named[f.ID] == nil {
						named[f.ID] = &sighting{}
					}
					if f.Reported {
						named[f.ID].reported = true
					} else if c, ok := coverageOf(f); ok {
						named[f.ID].coverage = append(named[f.ID].coverage, c)
					}
				})
				for id, earlier := range named {
					if s := seen[id]; s == nil || s.state() != earlier.state() {
						held[id] = append(held[id], m)
					}
				}
				// A finding the day's scan names where the earlier report
				// names nothing disagrees too.
				for id := range seen {
					if named[id] == nil {
						held[id] = append(held[id], m)
					}
				}
			}
		}
		// FR-3: the failed `--replace` wrote nothing over the scan reports
		// attested earlier; read for every manifest, they are attested
		// evidence and the digest counts as examined.
		ref.earlier = unattested
		for _, m := range ref.manifests {
			if _, ok := in.Earlier[m]; !ok {
				ref.earlier = false
			}
		}
		earlierOf[d.Repository+"@"+d.Digest] = ref.earlier
		supported = append(supported, ref)
		// Absence is no more read from unattested reports than from a scan
		// that did not happen.
		if complete && unattested && !ref.earlier {
			ms := make([]string, 0, len(ref.manifests))
			for _, m := range ref.manifests {
				ms = append(ms, short(m))
			}
			entry := fmt.Sprintf("%s (scan reports of manifest(s) %s not attested today)", refOf(d.Repository, d.Digest), strings.Join(ms, ", "))
			unscanned = append(unscanned, entry)
			notAttested = append(notAttested, entry)
			complete = false
		}
		if complete {
			examined = append(examined, ref)
		}
	}
	sort.Strings(unscanned)

	scanner := in.Scanner
	if scanner.Version == "" { // the reports carry the scanner's own version block
		for _, d := range in.Digests {
			for _, r := range d.Reports {
				if r.Trivy.Version != "" {
					scanner.Version = r.Trivy.Version
					break
				}
			}
		}
	}

	// Empty lists are lists, never null: the workflow iterates them with jq.
	out := LifecycleActions{Close: []CloseAction{}, Reopen: []ReopenAction{}, Relabel: []RelabelAction{}, Kept: []KeptIssue{}, Held: []KeptIssue{}}
	openIDs := map[string]bool{}
	for _, is := range in.Issues {
		if is.State == "open" {
			openIDs[is.ID] = true
		}
	}

	// open issues: close on evidence, or keep with the reason
	for _, is := range in.Issues {
		if is.State != "open" {
			continue
		}
		var reportedAt []string
		for _, s := range sightings[is.ID] {
			if s.reported && s.inAperture {
				reportedAt = append(reportedAt, fmt.Sprintf("%s (%s)", refOf(s.repo, s.manifest), s.severity))
			}
		}
		keep := func(reason string) {
			out.Kept = append(out.Kept, KeptIssue{is.Number, is.ID, reason})
			if stale := in.resolvedLabels(is.Labels); len(stale) > 0 {
				out.Relabel = append(out.Relabel, RelabelAction{is.Number, is.ID, stale, "open, so no resolved label applies: " + reason})
			}
		}
		// FR-4: kept because evidence on a manifest was missing today
		hold := func(reason string) {
			keep(reason)
			out.Held = append(out.Held, KeptIssue{is.Number, is.ID, reason})
		}
		// FR-3: an earlier attested report counts only when its database was
		// updated on or after the UTC day the issue was filed; one that did
		// not yet know the vulnerability proves nothing. The bound fails closed:
		// with the filing time unknown or unreadable it cannot be shown to hold.
		filed, filedOK := parseTime(is.Filed)
		var olderDB []string
		for _, d := range examined {
			for _, m := range d.manifests {
				if db, _ := parseTime(in.Earlier[m].Scanner.DBUpdatedAt); d.earlier && (!filedOK || dateOf(db).Before(dateOf(filed))) {
					olderDB = append(olderDB, short(m))
				}
			}
		}
		switch {
		case len(reportedAt) > 0:
			keep("reported on " + strings.Join(reportedAt, ", "))
			continue
		case len(unscanned) > 0:
			reason := "incomplete evidence today: " + strings.Join(unscanned, "; ") + "; absence cannot be read"
			if len(notAttested) > 0 {
				hold(reason)
			} else {
				keep(reason)
			}
			continue
		case len(examined) == 0:
			keep("no supported digest examined today")
			continue
		case len(held[is.ID]) > 0:
			ms := make([]string, 0, len(held[is.ID]))
			for _, m := range held[is.ID] {
				ms = append(ms, short(m))
			}
			hold("no evidence on manifest(s) " + strings.Join(ms, ", ") + ": the scan report attested before today and the day's scan, not attested, disagree on " + is.ID + " (FR-3)")
			continue
		case len(olderDB) > 0:
			why := "was made with a vulnerability database older than the day the issue was filed, " + day(is.Filed)
			if !filedOK {
				why = "cannot be shown to use a vulnerability database as new as the day the issue was filed, which is unknown (" + orNA(is.Filed) + ")"
			}
			hold("no evidence on manifest(s) " + strings.Join(olderDB, ", ") + ": the scan report attested before today " + why + ", so it proves nothing on " + is.ID + " (FR-3)")
			continue
		}
		conclude := closeAbsent
		if slices.ContainsFunc(sightings[is.ID], func(s sighting) bool { return len(s.coverage) > 0 }) {
			conclude = closeCovered
		}
		evidence, comment := conclude(is, sightings[is.ID], examined, scanner, in)
		out.Close = append(out.Close, CloseAction{Number: is.Number, ID: is.ID, Label: evidence.Label,
			RemoveLabels: without(in.resolvedLabels(is.Labels), evidence.Label), Comment: comment, Evidence: evidence})
	}

	// closed issues: the original (lowest-numbered) closed issue per finding
	// reopens when the finding is reported again, in the aperture
	original := map[string]CVEIssue{}
	for _, is := range in.Issues {
		if is.State != "closed" || openIDs[is.ID] {
			continue
		}
		if cur, ok := original[is.ID]; !ok || is.Number < cur.Number {
			original[is.ID] = is
		}
	}
	for id, is := range original {
		// FR-3: a report attested before today counts where it agrees with
		// the day's scan.
		earlierCounts := func(repo, index, manifest string) bool {
			return earlierOf[repo+"@"+index] && !slices.Contains(held[id], manifest)
		}
		var waits []string
		var again []sighting   // the sightings that reopen
		var counted []sighting // the sightings in a report that counts, in the aperture or not
		for _, s := range sightings[id] {
			// Req 6.57: only an attested scan report reopens.
			counts := !s.unattested || earlierCounts(s.repo, s.index, s.manifest)
			if counts {
				counted = append(counted, s)
			}
			if !s.reported || !s.inAperture {
				continue
			}
			if !counts {
				waits = append(waits, short(s.manifest))
				continue
			}
			again = append(again, s)
		}
		if len(again) == 0 {
			// The issue stays closed, so its resolved label is right: no relabel.
			if len(waits) > 0 {
				k := KeptIssue{is.Number, id, "reported again only in scan reports not attested today, manifest(s) " + strings.Join(waits, ", ") + "; the reopen waits on an attested report"}
				out.Kept = append(out.Kept, k)
				out.Held = append(out.Held, k) // FR-4
			}
			continue
		}
		var earlier []digestRef // the supported digests, each with the manifests whose earlier report counts
		for _, ref := range supported {
			var ms []string
			for _, m := range ref.manifests {
				if earlierCounts(ref.repo, ref.index, m) {
					ms = append(ms, m)
				}
			}
			ref.manifests = ms
			earlier = append(earlier, ref)
		}
		evidence := reopenEvidence(is, again, examined, earlier, counted, scanner, in)
		var lines []string
		for _, r := range evidence.Reported {
			lines = append(lines, fmt.Sprintf("- %s (%s), manifest %s: %s", refOf(r.Repository, r.Digest), strings.Join(r.Tags, ", "), short(r.Manifest), r.Severity))
		}
		comment := commentOf(fmt.Sprintf("Reopened by the rescan (Req 6.57): %s is reported again on a supported digest.", id), lines, evidence, in.EvidenceLines)
		out.Reopen = append(out.Reopen, ReopenAction{Number: is.Number, ID: id, Comment: comment, RemoveLabels: in.resolvedLabels(is.Labels), Evidence: evidence})
	}

	sort.Slice(out.Close, func(i, j int) bool { return out.Close[i].Number < out.Close[j].Number })
	sort.Slice(out.Reopen, func(i, j int) bool { return out.Reopen[i].Number < out.Reopen[j].Number })
	sort.Slice(out.Relabel, func(i, j int) bool { return out.Relabel[i].Number < out.Relabel[j].Number })
	sort.Slice(out.Kept, func(i, j int) bool { return out.Kept[i].Number < out.Kept[j].Number })
	sort.Slice(out.Held, func(i, j int) bool { return out.Held[i].Number < out.Held[j].Number })
	return out
}

// maxLineLength is the most characters an evidence line of a comment has.
const maxLineLength = 400

// commentOf is the comment on a close or a reopen (Req 6.72): the reason, how
// many digests were examined and with which scanner, at most limit evidence
// lines, and the label of a close. The lines given carry the decision and come
// first; the rest of the evidence follows.
func commentOf(reason string, lines []string, e Evidence, limit int) string {
	for _, r := range e.Earlier {
		lines = append(lines, fmt.Sprintf("- %s: scan report attested %s, before today, counted as today's was not attested (FR-3); %s", refOf(r.Repository, r.Manifest), r.AttestedAt, Scanner(r.Scanner)))
	}
	for _, o := range e.Outside {
		lines = append(lines, fmt.Sprintf("- %s: reported at %s, below the decision aperture, which holds no issues", refOf(o.Repository, o.Manifest), o.Severity))
	}
	for _, image := range e.FiledAgainst {
		lines = append(lines, "- filed against "+image)
	}
	for _, d := range e.Examined {
		ms := make([]string, 0, len(d.Manifests))
		for _, m := range d.Manifests {
			ms = append(ms, short(m))
		}
		lines = append(lines, fmt.Sprintf("- examined %s (%s): manifests %s", refOf(d.Repository, d.Digest), strings.Join(d.Tags, ", "), strings.Join(ms, ", ")))
	}
	shown := min(limit, len(lines))
	var b strings.Builder
	fmt.Fprintf(&b, "%s\n\nExamined: %d supported digests; %s.\n\n", reason, len(e.Examined), Scanner(e.Scanner))
	for _, l := range lines[:shown] {
		b.WriteString(cutLine(l) + "\n")
	}
	if left := len(lines) - shown; left > 0 {
		fmt.Fprintf(&b, "\nShown: %d of %d evidence lines; %d left out.\n", shown, len(lines), left)
	}
	if e.Label != "" {
		fmt.Fprintf(&b, "\nLabel: %s\n", e.Label)
	}
	return b.String()
}

// cutLine puts a line's text on one line, each run of whitespace a single
// space, and shortens it to maxLineLength characters, the last one "…".
func cutLine(line string) string {
	line = strings.Join(strings.Fields(line), " ")
	if r := []rune(line); len(r) > maxLineLength {
		return string(r[:maxLineLength-1]) + "…"
	}
	return line
}

// closeCovered: Req 6.53, graded by the covering artifacts (Req 6.56). The
// weakest grade wins: an exception anywhere is `accepted`, else a
// not_affected statement anywhere, else every cover is a fixed statement.
func closeCovered(is CVEIssue, sightings []sighting, examined []digestRef, scanner Scanner, in LifecycleInputs) (Evidence, string) {
	grade := "fixed"
	for _, s := range sightings {
		for _, c := range s.coverage {
			switch c.kind {
			case "accepted":
				grade = "accepted"
			case "not_affected":
				if grade != "accepted" {
					grade = "not_affected"
				}
			}
		}
	}
	e := coveredEvidence(is, in.labelFor(grade), examined, sightings, scanner, in)
	var lines []string
	for _, c := range e.Covering {
		var line string
		if c.Kind == "accepted" {
			line = fmt.Sprintf("- %s: accepted-risk exception, %s", refOf(c.Repository, c.Manifest), c.Source)
		} else {
			line = fmt.Sprintf("- %s: OpenVEX statement %s, applied from %s", refOf(c.Repository, c.Manifest), c.Kind, c.Source)
			if len(c.VEXSources) > 0 {
				line += ", source " + strings.Join(c.VEXSources, ", ")
			}
		}
		if c.Statement != "" {
			line += fmt.Sprintf(": \"%s\"", c.Statement)
		}
		lines = append(lines, line)
	}
	reason := fmt.Sprintf("Closed by the rescan on evidence, not a decision (Req 6.53, 6.54): every supported digest whose attested scan report lists %s lists it as covered.", is.ID)
	return e, commentOf(reason, lines, e, in.EvidenceLines)
}

// closeAbsent: Req 6.52, graded by the attested SBOMs (Req 6.56): `fixed`
// only when every occurrence of every recorded package moved to a fixed
// version, `removed` when the packages left every SBOM, `absent` otherwise,
// and never a claim without every examined manifest's SBOM in hand. The
// SBOMs read are those of the images the issue names; an issue naming none
// is read over every supported digest's (Req 6.56). An issue whose images row
// was cut when it was filed (Req 6.75) is `absent` whatever the SBOMs say: the
// repositories left out are not named, so their SBOMs are not read.
func closeAbsent(is CVEIssue, sightings []sighting, examined []digestRef, scanner Scanner, in LifecycleInputs) (Evidence, string) {
	manifests, sboms, named := issueManifests(is, examined, in.SBOMs)
	var grade string
	var lines []string
	switch {
	case is.LeftOut > 0:
		grade = "absent"
		lines = []string{fmt.Sprintf("- no bump is claimed, the finding is absent from every report: the issue's list of affected images was cut when it was filed, %d of %d left out, and the SBOMs of the images left out are not read", is.LeftOut, is.Affected)}
	case len(is.Images) > 0 && len(manifests) == 0:
		grade = "absent"
		lines = []string{fmt.Sprintf("- no bump is claimed, the finding is absent from every report: none of the issue's images holds a supported digest today (%s)", strings.Join(named, ", "))}
	default:
		grade, lines = sbomGrade(is, manifests, sboms)
	}
	e := absentEvidence(is, in.labelFor(grade), examined, sightings, scanner, in)
	reason := fmt.Sprintf("Closed by the rescan on evidence, not a decision (Req 6.52, 6.54): %s appears, reported or suppressed, in no supported digest's attested scan report today.", is.ID)
	return e, commentOf(reason, lines, e, in.EvidenceLines)
}

// issueManifests picks the manifests whose SBOMs grade the issue: those of
// the examined digests in the repositories the issue's images name, or every
// examined manifest when the issue names no image and left none out (Req 6.56,
// 6.75). The SBOM map is cut to the same manifests, so a bump in another image's
// SBOM is never read. named lists the repositories the issue names, in order.
// A cut list with no name gives no manifest: reading every SBOM for it would
// take evidence from images it was perhaps never filed against, the defect of
// #325.
func issueManifests(is CVEIssue, examined []digestRef, all map[string][]SBOMComponent) (manifests []string, sboms map[string][]SBOMComponent, named []string) {
	if len(is.Images) == 0 && is.LeftOut == 0 {
		for _, d := range examined {
			manifests = append(manifests, d.manifests...)
		}
		return manifests, all, nil
	}
	repos := map[string]bool{}
	for _, img := range is.Images {
		if r := imageRepo(img); !repos[r] {
			repos[r] = true
			named = append(named, r)
		}
	}
	sboms = map[string][]SBOMComponent{}
	for _, d := range examined {
		if !repos[d.repo] {
			continue
		}
		manifests = append(manifests, d.manifests...)
		for _, m := range d.manifests {
			sboms[m] = all[m]
		}
	}
	return manifests, sboms, named
}

// imageRepo is the repository of an image as the issue names it, `repo:tag`
// or `repo@sha256:...`; a colon before the last slash is a registry port,
// not a tag.
func imageRepo(image string) string {
	repo, _, _ := strings.Cut(image, "@")
	if i := strings.LastIndex(repo, ":"); i > strings.LastIndex(repo, "/") {
		repo = repo[:i]
	}
	return repo
}

// sbomGrade is the grade the SBOMs give and its evidence lines. A line says
// its verdict before any list, so shortening it cuts the list, not the verdict.
func sbomGrade(is CVEIssue, manifests []string, sboms map[string][]SBOMComponent) (string, []string) {
	if len(is.Packages) == 0 {
		return "absent", []string{"- the issue records no package, so no version bump can be shown; the finding is absent from every report"}
	}
	var missing []string
	for _, m := range manifests {
		if len(sboms[m]) == 0 { // unread, or a document without components, is no evidence
			missing = append(missing, short(m))
		}
	}
	if len(missing) > 0 {
		return "absent", []string{"- no bump is claimed, the finding is absent from every report: no verified SBOM with components for manifest(s) " + strings.Join(missing, ", ")}
	}
	bumped, removed, same := 0, 0, 0
	var lines []string
	for _, p := range is.Packages {
		if p.Installed == "" {
			same++
			lines = append(lines, fmt.Sprintf("- `%s`: the issue recorded no installed version, so no bump can be shown", p.Name))
			continue
		}
		var now, still []string
		for _, f := range foundIn(p, sboms) {
			at := fmt.Sprintf("%s (%s)", f.Version, short(f.Manifest))
			if f.Bumped {
				now = append(now, at)
			} else {
				still = append(still, at)
			}
		}
		fixedNote := ""
		if p.Fixed != "" {
			fixedNote = "; fixed in " + p.Fixed
		}
		switch {
		case len(now) == 0 && len(still) == 0:
			removed++
			lines = append(lines, fmt.Sprintf("- `%s` recorded %s when filed; in no supported manifest's SBOM now%s", p.Name, p.Installed, fixedNote))
		case len(still) == 0:
			bumped++
			lines = append(lines, fmt.Sprintf("- `%s` recorded %s when filed; every occurrence bumped%s; now %s", p.Name, p.Installed, fixedNote, strings.Join(now, ", ")))
		default:
			same++
			lines = append(lines, fmt.Sprintf("- `%s` recorded %s when filed; not shown as bumped, the scanner stopped reporting it%s; still %s", p.Name, p.Installed, fixedNote, strings.Join(still, ", ")))
		}
	}
	switch {
	case same > 0:
		return "absent", lines
	case bumped > 0:
		return "fixed", lines
	default:
		return "removed", lines
	}
}

// bumpedTo says whether a version now in an SBOM shows the recorded package
// bumped: different from what the issue recorded and, when the issue
// recorded fixed versions, at or above the fix on the installed version's
// own release line (the scanner lists one fix per line: 1.25.11, 1.26.4). A
// version that cannot be compared shows nothing.
func bumpedTo(p Package, version string) bool {
	if sameVersion(p.Installed, version) {
		return false
	}
	if strings.TrimSpace(p.Fixed) == "" {
		return true
	}
	fix, ok := fixForLine(p.Installed, strings.Split(p.Fixed, ","))
	if !ok {
		return false
	}
	cmp, ok := compareVersions(version, fix)
	return ok && cmp >= 0
}

// fixForLine picks, among the fixed versions, the one sharing the longest
// numeric prefix with the installed version: the fix for its release line.
func fixForLine(installed string, fixes []string) (string, bool) {
	inst := digitsRe.FindAllString(normVersion(installed), -1)
	best, bestLen := "", -1
	for _, f := range fixes {
		f = strings.TrimSpace(f)
		fd := digitsRe.FindAllString(normVersion(f), -1)
		if len(fd) == 0 {
			continue
		}
		n := 0
		for n < len(inst) && n < len(fd) && inst[n] == fd[n] {
			n++
		}
		if n > bestLen {
			best, bestLen = f, n
		}
	}
	return best, bestLen >= 0
}

// sameVersion compares as the scanner and the SBOM tool spell versions:
// trivy writes Go versions with a v, syft writes the standard library as goN.
func sameVersion(a, b string) bool { return normVersion(a) == normVersion(b) }
func normVersion(s string) string {
	s = strings.TrimSpace(s)
	s = strings.TrimPrefix(s, "go")
	return strings.TrimPrefix(s, "v")
}

var digitsRe = regexp.MustCompile(`\d+`)

// compareVersions compares the numeric runs of two versions in order
// (1.26.4 against 1.26.4, 3.5.8-r1 against 3.5.8-r0); versions without a
// number cannot be compared.
func compareVersions(a, b string) (int, bool) {
	na, nb := digitsRe.FindAllString(normVersion(a), -1), digitsRe.FindAllString(normVersion(b), -1)
	if len(na) == 0 || len(nb) == 0 {
		return 0, false
	}
	for i := 0; i < len(na) && i < len(nb); i++ {
		x, _ := strconv.Atoi(na[i])
		y, _ := strconv.Atoi(nb[i])
		if x != y {
			if x < y {
				return -1, true
			}
			return 1, true
		}
	}
	switch {
	case len(na) < len(nb):
		return -1, true
	case len(na) > len(nb):
		return 1, true
	}
	return 0, true
}
