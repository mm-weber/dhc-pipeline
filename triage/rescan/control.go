// The question put to the scanner when a close is graded (Req 6.78): is the
// finding still reported on the version recorded when the issue was filed, and
// on the versions the SBOMs name now. A document per issue and manifest holds
// both, so the scanner compares the versions and nothing here does.
package rescan

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"time"
)

type controlComponent struct {
	Type       string              `json:"type"`
	BOMRef     string              `json:"bom-ref"`
	Name       string              `json:"name"`
	Version    string              `json:"version"`
	PURL       string              `json:"purl,omitempty"`       // the operating system has none
	Properties *[2]controlProperty `json:"properties,omitempty"` // a pointer keeps components comparable
}

type controlProperty struct {
	Name  string `json:"name"`
	Value string `json:"value"`
}

// packageCheck is what one document asks about one recorded package.
type packageCheck struct {
	controls []string        // package URLs of the recorded version, each once
	found    []SBOMComponent // every occurrence in the manifest's SBOM, its package URL as asked
}

// purlParts cuts a package URL into its identity, its version and what follows
// the version: the qualifiers and the subpath.
func purlParts(purl string) (identity, version, rest string) {
	identity = packageIdentity(purl)
	version = purl[len(identity):]
	if i := strings.IndexAny(version, "?#"); i >= 0 {
		version, rest = version[:i], version[i:]
	}
	return identity, strings.TrimPrefix(version, "@"), rest
}

// askedPURL is a package URL as a document asks it: the "+" of its version
// written %2B, as syft writes it. One spelling, because asked both of one
// package and version in one document the scanner answers for one alone: the
// control could be reported and the version found beside it silent, which would
// look like fixed.
func askedPURL(purl string) string {
	_, version, rest := purlParts(purl)
	head := strings.TrimSuffix(strings.TrimSuffix(purl, rest), version)
	return head + strings.ReplaceAll(version, "+", "%2B") + rest
}

// controlPURL is the found package URL at the recorded version: the control,
// which tells a silence about the found version from a scanner that no longer
// reports the finding at all.
func controlPURL(found, recorded string) string {
	identity, _, rest := purlParts(found)
	return askedPURL(identity + "@" + url.PathEscape(recorded) + rest)
}

// The forms of a version the scanner is known to read, one per kind of package,
// each measured on Trivy 0.77.0 with a proof in triage/control-pairs.cdx.json.
// A version is matched by its form and never by its order. An unread one is not
// simply asked: the scanner is silent on what it cannot read, which would look
// like fixed.
var (
	goStdlibForm = regexp.MustCompile(`^[0-9]+\.[0-9]+(\.[0-9]+)?$`)
	goModuleForm = regexp.MustCompile(`^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$`)
	apkForm      = regexp.MustCompile(`^[0-9]+(\.[0-9]+)*[a-z]?(_(alpha|beta|pre|rc|cvs|svn|git|hg|p)[0-9]*)*-r[0-9]+$`)
	npmForm      = regexp.MustCompile(`^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$`)
)

// readableVersion says whether a package URL's version is in the form of its
// type. A type without a form is not read.
func readableVersion(purl string) bool {
	identity, version, _ := purlParts(purl)
	version = strings.ReplaceAll(version, "%2B", "+") // as asked; no other escape is read
	switch {
	case identity == "pkg:golang/stdlib":
		return goStdlibForm.MatchString(version)
	case strings.HasPrefix(identity, "pkg:golang/"):
		return goModuleForm.MatchString(version)
	case strings.HasPrefix(identity, "pkg:apk/"):
		return apkForm.MatchString(version)
	case strings.HasPrefix(identity, "pkg:npm/"):
		return npmForm.MatchString(version)
	}
	return false
}

// sourceProperties names the source package of an apk package and its version.
// The scanner lists apk findings by source and is silent on a package asked
// without it. Other kinds need neither.
func sourceProperties(name, purl string) *[2]controlProperty {
	if !strings.HasPrefix(purl, "pkg:apk/") {
		return nil
	}
	_, version, rest := purlParts(purl)
	if v, err := url.PathUnescape(version); err == nil {
		version = v
	}
	qualifiers, _, _ := strings.Cut(strings.TrimPrefix(rest, "?"), "#")
	// In a package URL a "+" is itself and no space, as in the source gtk+3.0.
	q, err := url.ParseQuery(strings.ReplaceAll(qualifiers, "+", "%2B"))
	if err == nil && q.Get("upstream") != "" {
		name = q.Get("upstream")
	}
	return &[2]controlProperty{{"aquasecurity:trivy:SrcName", name}, {"aquasecurity:trivy:SrcVersion", version}}
}

// controlDocument is the CycloneDX document asked about one issue on one
// manifest. ok is false when there is nothing to ask: no component is named
// like a package with a recorded version. The same inputs give the same bytes,
// as an answer counts only for the document it was given on.
func controlDocument(is CVEIssue, manifest string, sbom []SBOMComponent) (doc []byte, byPackage map[string]packageCheck, ok bool) {
	components := []controlComponent{}
	added := map[string]bool{} // package URLs already in the document
	add := func(c SBOMComponent) {
		if !added[c.PURL] {
			added[c.PURL] = true
			components = append(components, controlComponent{Type: c.Type, BOMRef: c.PURL, Name: c.Name, Version: c.Version, PURL: c.PURL,
				Properties: sourceProperties(c.Name, c.PURL)})
		}
	}
	byPackage = map[string]packageCheck{}
	for _, p := range is.Packages {
		if p.Installed == "" {
			continue
		}
		// A body that names a package twice keeps the controls of both rows.
		check := packageCheck{controls: byPackage[p.Name].controls}
		for _, c := range sbom {
			if !strings.EqualFold(c.Name, p.Name) || c.Type == "operating-system" {
				continue
			}
			c.PURL = askedPURL(c.PURL) // c is a copy: the SBOM keeps its own spelling
			check.found = append(check.found, c)
			if c.PURL == "" {
				continue
			}
			control := c
			control.Version, control.PURL = p.Installed, controlPURL(c.PURL, p.Installed)
			if !slices.Contains(check.controls, control.PURL) {
				check.controls = append(check.controls, control.PURL)
			}
			add(control) // whatever its form: it is the spelling the issue recorded
			if readableVersion(c.PURL) {
				add(c)
			}
		}
		if len(check.found) > 0 {
			byPackage[p.Name] = check
		}
	}
	if len(byPackage) == 0 {
		return nil, nil, false
	}
	// The image's operating system: without it the scanner is silent on apk.
	if i := slices.IndexFunc(sbom, func(c SBOMComponent) bool { return c.Type == "operating-system" }); i >= 0 {
		system := controlComponent{Type: sbom[i].Type, BOMRef: "os", Name: sbom[i].Name, Version: sbom[i].Version}
		components = slices.Insert(components, 0, system)
	}

	var b bytes.Buffer
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false) // the & of a package URL stays readable
	enc.SetIndent("", "  ")
	if err := enc.Encode(struct {
		BOMFormat   string             `json:"bomFormat"`
		SpecVersion string             `json:"specVersion"`
		Version     int                `json:"version"`
		Components  []controlComponent `json:"components"`
	}{"CycloneDX", "1.5", 1, components}); err != nil {
		// Strings and a number into a buffer cannot fail. If it ever does, the
		// run stops: "nothing to ask" would grade the close on no question.
		panic("control document of " + is.ID + " on " + manifest + ": " + err.Error())
	}
	return b.Bytes(), byPackage, true
}

// ControlAnswer is what the scanner said about one control document.
type ControlAnswer struct {
	AskedAt        string                      // the answer's CreatedAt, in UTC to the second
	DocumentSHA256 string                      // of the document asked, hex: the caller's to fill, the answer does not say
	Findings       map[string][]ControlFinding // by the bom-ref of the component asked
}

// ControlFinding is one finding the scanner reports on a component asked.
type ControlFinding struct {
	ID, Severity, Fixed string
}

// ParseControlAnswer reads the scanner's report on a control document. A
// component without findings reads as one the scanner no longer reports, so
// whatever is not such a report, or holds a finding that cannot be placed, is
// an error and no answer.
func ParseControlAnswer(data []byte) (ControlAnswer, error) {
	var r struct {
		SchemaVersion int    `json:"SchemaVersion"`
		CreatedAt     string `json:"CreatedAt"`
		ArtifactType  string `json:"ArtifactType"`
		Results       []struct {
			Vulnerabilities []struct {
				VulnerabilityID string `json:"VulnerabilityID"`
				Severity        string `json:"Severity"`
				FixedVersion    string `json:"FixedVersion"`
				PkgIdentifier   struct {
					BOMRef string `json:"BOMRef"` // as asked; the PURL beside it is re-encoded
				} `json:"PkgIdentifier"`
			} `json:"Vulnerabilities"`
		} `json:"Results"`
	}
	if err := json.Unmarshal(data, &r); err != nil {
		return ControlAnswer{}, err
	}
	if r.SchemaVersion != 2 || r.ArtifactType != "cyclonedx" {
		return ControlAnswer{}, errors.New("not the scanner's answer to a CycloneDX document")
	}
	asked, err := time.Parse(time.RFC3339, r.CreatedAt)
	if err != nil {
		return ControlAnswer{}, fmt.Errorf("CreatedAt: %w", err)
	}
	a := ControlAnswer{AskedAt: asked.UTC().Format("2006-01-02T15:04:05Z"), Findings: map[string][]ControlFinding{}}
	for _, result := range r.Results {
		for _, v := range result.Vulnerabilities {
			ref := v.PkgIdentifier.BOMRef
			if v.VulnerabilityID == "" || ref == "" {
				return ControlAnswer{}, fmt.Errorf("a finding without VulnerabilityID or BOMRef: %q on %q", v.VulnerabilityID, ref)
			}
			a.Findings[ref] = append(a.Findings[ref], ControlFinding{ID: v.VulnerabilityID, Severity: v.Severity, Fixed: v.FixedVersion})
		}
	}
	return a, nil
}

// findingOn is the issue's own finding on one component asked: another finding
// of the same package says nothing about this issue.
func findingOn(a ControlAnswer, ref, id string) (ControlFinding, bool) {
	for _, f := range a.Findings[ref] {
		if f.ID == id {
			return f, true
		}
	}
	return ControlFinding{}, false
}

// verdict is a finding as an evidence line quotes it, in the scanner's words of
// today: the fixes recorded at filing are never refreshed.
func (f ControlFinding) verdict() string {
	if f.Fixed == "" {
		return f.Severity
	}
	return f.Severity + ", fixed in " + f.Fixed
}

// grading is the grade of a close on absence with what it rests on, and what it
// still waits for.
type grading struct {
	grade      string
	lines      []string
	packages   []PackageEvidence // nil: graded without the scanner
	checks     []ControlCheck    // the documents it wants asked
	waiting    []string          // manifests, shortened, whose document has no answer: the grade does not count
	reportedOn []SeenVersion     // the versions found that the answers report the finding on (Req 6.79)
	unrecorded bool              // a package would read fixed, and the record that could speak against it was not read
}

// seenView is what the record of the run before holds on the issue graded
// (Req 6.79).
type seenView struct {
	read  bool // a record was read, or the status branch holds none
	entry SeenEntry
}

// controlGrade is the grade the scanner's answers give (Req 6.78, 6.56), with
// its evidence lines, the packages' evidence, the documents it wants asked and
// the manifests it waits for. A package's line and what its evidence says are
// written from one reading of the answers. A package is fixed only where the
// finding is still reported on every control and on no version found, so no
// version is compared here. Without a control's report the silence on the
// versions found shows nothing, and neither does a version found that is not
// read, or one on record as reported and silent now. Nor does any silence where
// the record was not read or does not reach back.
func controlGrade(is CVEIssue, manifests []string, sboms map[string][]SBOMComponent, answers map[string]ControlAnswer, seen seenView) (g grading) {
	type manifestAsked struct {
		manifest string
		packages map[string]packageCheck
		answer   ControlAnswer
	}
	var asked []manifestAsked
	sorted := slices.Clone(manifests) // two digests can share a platform manifest
	slices.Sort(sorted)
	for _, m := range slices.Compact(sorted) {
		doc, byPackage, ok := controlDocument(is, m, sboms[m])
		if !ok {
			continue
		}
		check := ControlCheck{Issue: is.Number, ID: is.ID, Manifest: m, Document: doc}
		g.checks = append(g.checks, check)
		answer := answers[check.Key()]
		// An answer counts only for the document it was given on. None at all has
		// no checksum, so it is waited for like one given on another document.
		if answer.DocumentSHA256 != fmt.Sprintf("%x", sha256.Sum256(doc)) {
			g.waiting = append(g.waiting, short(m))
			answer = ControlAnswer{} // what another document was told is neither graded nor recorded
		}
		asked = append(asked, manifestAsked{m, byPackage, answer})
	}

	for _, p := range is.Packages {
		e := PackageEvidence{Name: p.Name, Recorded: p.Installed, Fixed: p.Fixed, Controls: []PackageControl{}, Found: []PackageFound{}}
		if p.Installed == "" {
			e.Shown, e.Found = "not shown", foundIn(p, sboms)
			g.packages = append(g.packages, e)
			g.lines = append(g.lines, fmt.Sprintf("- `%s`: the issue recorded no installed version, so no bump can be shown", p.Name))
			continue
		}
		var found, reported, unread, dropped []string
		var onControl ControlFinding // the first control's, for the line
		silent := 0
		for _, a := range asked {
			check := a.packages[p.Name]
			for _, ref := range check.controls {
				control := PackageControl{Manifest: a.manifest, PURL: ref, Answer: answerNotReported}
				f, ok := findingOn(a.answer, ref, is.ID)
				if ok {
					control.Answer, control.Severity, control.FixedNow = answerReported, f.Severity, f.Fixed
				}
				switch {
				case !ok:
					silent++
				case onControl.ID == "":
					onControl = f
				}
				e.Controls = append(e.Controls, control)
			}
			for _, c := range check.found {
				occurrence := PackageFound{Manifest: a.manifest, Version: c.Version, PURL: c.PURL, Answer: answerNotReported}
				at := fmt.Sprintf("%s (%s)", c.Version, short(a.manifest))
				found = append(found, at)
				// A report counts whatever the version's form. Silence on a
				// version not read shows nothing, also where the document holds
				// it as a control.
				f, ok := findingOn(a.answer, c.PURL, is.ID)
				switch {
				case ok:
					occurrence.Answer, occurrence.Severity, occurrence.FixedNow = answerReported, f.Severity, f.Fixed
					reported = append(reported, fmt.Sprintf("%s (%s; %s)", c.Version, short(a.manifest), f.verdict()))
					g.reportedOn = append(g.reportedOn, SeenVersion{PURL: c.PURL, First: a.answer.AskedAt, Last: a.answer.AskedAt})
				case !readableVersion(c.PURL):
					occurrence.Answer = answerNotRead
					unread = append(unread, at)
				default:
					if v, held := seen.entry.holds(c.PURL); held {
						occurrence.ReportedUntil = v.Last
						dropped = append(dropped, fmt.Sprintf("%s (%s; reported until %s)", c.Version, short(a.manifest), day(v.Last)))
					}
				}
				e.Found = append(e.Found, occurrence)
			}
		}
		head := fmt.Sprintf("- `%s` recorded %s when filed; ", p.Name, p.Installed)
		switch {
		case len(found) == 0:
			e.Shown = "removed"
			line := head + "in no supported manifest's SBOM now"
			if p.Fixed != "" {
				line += "; fixed in " + p.Fixed
			}
			g.lines = append(g.lines, line)
		case len(reported) > 0:
			e.Shown = "not shown"
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the scanner still reports %s on %s", is.ID, strings.Join(reported, ", ")))
		case len(unread) > 0:
			e.Shown = "not shown"
			g.lines = append(g.lines, head+"no fix shown: the scanner is not known to read "+strings.Join(unread, ", "))
		case len(e.Controls) == 0 || silent > 0:
			e.Shown = "not shown"
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the scanner no longer reports %s on that version itself, so its silence shows nothing on %s", is.ID, strings.Join(found, ", ")))
		case len(dropped) > 0:
			e.Shown = "not shown"
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the scanner reported %s on a version found now and no longer lists it: %s", is.ID, strings.Join(dropped, ", ")))
		case !seen.read:
			e.Shown, g.unrecorded = "not shown", true
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the record of the versions %s was reported on was not read, so a version no longer listed cannot be told from a fix", is.ID))
		case !seen.entry.Complete && seen.entry.Asked == "":
			e.Shown = "not shown"
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the versions %s was reported on are on record since %s only and this issue was filed %s, so a version reported before and no longer listed would not be seen", is.ID, day(seen.entry.Since), day(is.Filed)))
		case !seen.entry.Complete:
			e.Shown = "not shown"
			g.lines = append(g.lines, head+fmt.Sprintf("no fix shown: the record of the versions %s was reported on is complete until %s only, after that the scanner was not asked about every image of this issue for more than two days, so a version reported then and no longer listed would not be seen", is.ID, day(seen.entry.Asked)))
		default:
			e.Shown = "fixed"
			g.lines = append(g.lines, head+fmt.Sprintf("the scanner still reports %s on it (%s) and on no version found now: %s", is.ID, onControl.verdict(), strings.Join(found, ", ")))
		}
		g.packages = append(g.packages, e)
	}
	shown := func(what string) bool {
		return slices.ContainsFunc(g.packages, func(p PackageEvidence) bool { return p.Shown == what })
	}
	switch {
	case shown("not shown"):
		g.grade = "absent"
	case shown("fixed"):
		g.grade = "fixed"
	default:
		g.grade = "removed"
	}
	return g
}
