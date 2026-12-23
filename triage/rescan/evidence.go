package rescan

// The evidence of a close or a reopen as data (Req 6.72; task 26.4): whole,
// where the issue comment stays short.

// Evidence is what one close or reopen of a cve issue rests on. Digests are
// written in full and an empty list is a list, never null.
type Evidence struct {
	SchemaVersion int              `json:"schema_version"`
	Issue         int              `json:"issue"`
	ID            string           `json:"id"`
	Action        string           `json:"action"` // close | reopen
	Reason        string           `json:"reason"` // absent | covered | reported
	Label         string           `json:"label,omitempty"`
	Scanner       EvidenceScanner  `json:"scanner"`
	FiledAgainst  []string         `json:"filed_against"`    // the images the issue named when filed
	Examined      []ExaminedDigest `json:"examined"`         // every supported digest examined
	Outside       []OutsideFinding `json:"outside_aperture"` // the reports of the finding below the decision aperture
	SBOM          *SBOMEvidence    `json:"sbom,omitempty"`   // nil on evidence that reads no SBOM, never on a close on absence
}

// EvidenceScanner is the scanner and the vulnerability database of the run.
type EvidenceScanner struct {
	Version     string `json:"version"`
	DBUpdatedAt string `json:"db_updated_at"`
}

// ExaminedDigest is one supported digest whose scan reports were read.
type ExaminedDigest struct {
	Repository string   `json:"repository"`
	Digest     string   `json:"digest"`
	Tags       []string `json:"tags"`
	Manifests  []string `json:"manifests"` // its platform manifests
}

// OutsideFinding is one platform manifest's report of the finding at a
// severity below the decision aperture.
type OutsideFinding struct {
	Repository string `json:"repository"`
	Manifest   string `json:"manifest"`
	Severity   string `json:"severity"`
}

// SBOMEvidence is what the attested SBOMs show of the issue's packages.
type SBOMEvidence struct {
	Read     []string          `json:"read"`    // the manifests whose attested SBOM graded the close
	Missing  []string          `json:"missing"` // the manifests examined for it without a verified SBOM with components
	Packages []PackageEvidence `json:"packages"`
}

// PackageEvidence is one package the issue recorded and where the SBOMs
// read hold it now.
type PackageEvidence struct {
	Name     string         `json:"name"`
	Recorded string         `json:"recorded"` // the installed version when filed
	Fixed    string         `json:"fixed"`    // the fixed versions when filed
	Found    []PackageFound `json:"found"`
}

// PackageFound is one occurrence of a package in one manifest's SBOM.
type PackageFound struct {
	Manifest string `json:"manifest"`
	Version  string `json:"version"`
	Bumped   bool   `json:"bumped"`
}

// absentEvidence is the evidence of a close on absence (Req 6.52). The
// sightings are the finding's own, one per platform manifest naming it.
func absentEvidence(is CVEIssue, label string, examined []digestRef, sightings []sighting, scanner Scanner) Evidence {
	e := Evidence{
		SchemaVersion: 1,
		Issue:         is.Number,
		ID:            is.ID,
		Action:        "close",
		Reason:        "absent",
		Label:         label,
		Scanner:       EvidenceScanner{Version: scanner.Version, DBUpdatedAt: scanner.DBUpdatedAt},
		FiledAgainst:  listOf(is.Images),
		Examined:      []ExaminedDigest{},
		Outside:       []OutsideFinding{},
	}
	for _, d := range examined {
		e.Examined = append(e.Examined, ExaminedDigest{Repository: d.repo, Digest: d.index, Tags: listOf(d.tags), Manifests: listOf(d.manifests)})
	}
	for _, s := range sightings {
		if s.reported && !s.inAperture {
			e.Outside = append(e.Outside, OutsideFinding{Repository: s.repo, Manifest: s.manifest, Severity: s.severity})
		}
	}
	return e
}

// listOf copies a list, an absent one to an empty one, so JSON never holds null.
func listOf(in []string) []string { return append([]string{}, in...) }
