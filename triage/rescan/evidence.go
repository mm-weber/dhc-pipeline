package rescan

import (
	"path/filepath"
	"sort"
	"strings"
)

// The evidence of a close or a reopen as data (Req 6.72; task 26.4): whole,
// where the issue comment stays short.

// Evidence is what one close or reopen of a cve issue rests on. Digests are
// written in full and an empty list is a list, never null.
type Evidence struct {
	SchemaVersion int             `json:"schema_version"`
	Issue         int             `json:"issue"`
	ID            string          `json:"id"`
	Action        string          `json:"action"` // close | reopen
	Reason        string          `json:"reason"` // absent | covered | reported
	Label         string          `json:"label,omitempty"`
	Scanner       EvidenceScanner `json:"scanner"`
	FiledAgainst  []string        `json:"filed_against"` // the images the issue named when filed
	// How many images that list left out when filed, and of how many (Req 6.75);
	// both absent for a whole list.
	FiledAgainstLeftOut int                `json:"filed_against_left_out,omitempty"`
	FiledAgainstTotal   int                `json:"filed_against_total,omitempty"`
	Examined            []ExaminedDigest   `json:"examined"`           // every supported digest examined
	Outside             []OutsideFinding   `json:"outside_aperture"`   // the reports of the finding below the decision aperture
	Earlier             []EarlierEvidence  `json:"earlier_reports"`    // the reports attested before today that were counted (FR-3)
	SBOM                *SBOMEvidence      `json:"sbom,omitempty"`     // nil on evidence that reads no SBOM, never on a close on absence
	Covering            []CoveringArtifact `json:"covering,omitempty"` // what covers the finding, on a close on coverage only
	Reported            []ReportedFinding  `json:"reported,omitempty"` // the attested reports that name the finding, on a reopen only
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

// ReportedFinding is one platform manifest's attested report of the finding
// at a severity in the decision aperture.
type ReportedFinding struct {
	Repository string   `json:"repository"`
	Digest     string   `json:"digest"` // the supported digest
	Tags       []string `json:"tags"`
	Manifest   string   `json:"manifest"`
	Severity   string   `json:"severity"`
}

// OutsideFinding is one platform manifest's report of the finding at a
// severity below the decision aperture.
type OutsideFinding struct {
	Repository string `json:"repository"`
	Manifest   string `json:"manifest"`
	Severity   string `json:"severity"`
}

// EarlierEvidence is one platform manifest's scan report attested before
// today, counted where today's was not attested (FR-3).
type EarlierEvidence struct {
	Repository string          `json:"repository"`
	Manifest   string          `json:"manifest"`
	AttestedAt string          `json:"attested_at"` // RFC 3339
	Scanner    EvidenceScanner `json:"scanner"`     // what the report was made with
}

// CoveringArtifact is one exception or OpenVEX statement that covers the
// finding on one platform manifest.
type CoveringArtifact struct {
	Repository string   `json:"repository"`
	Digest     string   `json:"digest"` // the supported digest
	Manifest   string   `json:"manifest"`
	Kind       string   `json:"kind"`        // accepted | not_affected | fixed
	Source     string   `json:"source"`      // where the scanner applied it from: an exception's path, an OpenVEX document's base name
	VEXSources []string `json:"vex_sources"` // the statement's source files under triage/vex, empty for an exception
	Statement  string   `json:"statement"`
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
	Bumped   bool   `json:"bumped"` // the scanner was asked about it and did not report the finding
}

// baseEvidence is what every close and reopen have in common. The sightings
// are the finding's own, one per platform manifest naming it; earlier holds
// the digests whose earlier reports are listed.
func baseEvidence(is CVEIssue, action, reason, label string, examined, earlier []digestRef, sightings []sighting, scanner Scanner, in LifecycleInputs) Evidence {
	e := Evidence{
		SchemaVersion:       1,
		Issue:               is.Number,
		ID:                  is.ID,
		Action:              action,
		Reason:              reason,
		Label:               label,
		Scanner:             EvidenceScanner{Version: scanner.Version, DBUpdatedAt: scanner.DBUpdatedAt},
		FiledAgainst:        listOf(is.Images),
		FiledAgainstLeftOut: is.LeftOut,
		FiledAgainstTotal:   is.Affected,
		Examined:            []ExaminedDigest{},
		Outside:             []OutsideFinding{},
		Earlier:             []EarlierEvidence{},
	}
	for _, d := range examined {
		e.Examined = append(e.Examined, ExaminedDigest{Repository: d.repo, Digest: d.index, Tags: listOf(d.tags), Manifests: listOf(d.manifests)})
	}
	for _, d := range earlier {
		if !d.earlier {
			continue
		}
		for _, m := range d.manifests {
			r := in.Earlier[m]
			e.Earlier = append(e.Earlier, EarlierEvidence{Repository: d.repo, Manifest: m, AttestedAt: r.AttestedAt, Scanner: EvidenceScanner{Version: r.Scanner.Version, DBUpdatedAt: r.Scanner.DBUpdatedAt}})
		}
	}
	for _, s := range sightings {
		if s.reported && !s.inAperture {
			e.Outside = append(e.Outside, OutsideFinding{Repository: s.repo, Manifest: s.manifest, Severity: s.severity})
		}
	}
	return e
}

// absentEvidence is the evidence of a close on absence (Req 6.52). packages is
// what the grade found where the scanner was asked, nil where it was not.
func absentEvidence(is CVEIssue, label string, examined []digestRef, sightings []sighting, scanner Scanner, in LifecycleInputs, packages []PackageEvidence) Evidence {
	e := baseEvidence(is, "close", "absent", label, examined, examined, sightings, scanner, in)
	e.SBOM = sbomEvidence(is, examined, in.SBOMs)
	if packages != nil {
		e.SBOM.Packages = packages
	}
	return e
}

// coveredEvidence is the evidence of a close on coverage (Req 6.53): every
// covering artifact, in the order of the sightings.
func coveredEvidence(is CVEIssue, label string, examined []digestRef, sightings []sighting, scanner Scanner, in LifecycleInputs) Evidence {
	e := baseEvidence(is, "close", "covered", label, examined, examined, sightings, scanner, in)
	for _, s := range sightings {
		for _, c := range s.coverage {
			a := CoveringArtifact{Repository: s.repo, Digest: s.index, Manifest: s.manifest, Kind: c.kind, Source: c.source, VEXSources: []string{}, Statement: c.statement}
			if c.kind != "accepted" {
				a.Source = filepath.Base(c.source)
				a.VEXSources = listOf(in.VEXSources[is.ID])
			}
			e.Covering = append(e.Covering, a)
		}
	}
	return e
}

// reopenEvidence is the evidence of a reopen (Req 6.57): again holds the
// sightings that reopen the issue, in the order of the comment; earlier and
// sightings hold only what counts for the finding.
func reopenEvidence(is CVEIssue, again []sighting, examined, earlier []digestRef, sightings []sighting, scanner Scanner, in LifecycleInputs) Evidence {
	e := baseEvidence(is, "reopen", "reported", "", examined, earlier, sightings, scanner, in)
	for _, s := range again {
		e.Reported = append(e.Reported, ReportedFinding{Repository: s.repo, Digest: s.index, Tags: listOf(s.tags), Manifest: s.manifest, Severity: s.severity})
	}
	return e
}

// sbomEvidence is what the SBOMs that grade the issue show of each package
// it recorded (Req 6.56).
func sbomEvidence(is CVEIssue, examined []digestRef, all map[string][]SBOMComponent) *SBOMEvidence {
	manifests, sboms, _ := issueManifests(is, examined, all)
	e := &SBOMEvidence{Read: []string{}, Missing: []string{}, Packages: []PackageEvidence{}}
	for m, components := range sboms {
		if len(components) > 0 {
			e.Read = append(e.Read, m)
		}
	}
	sort.Strings(e.Read)
	for _, m := range manifests {
		if len(sboms[m]) == 0 {
			e.Missing = append(e.Missing, m)
		}
	}
	for _, p := range is.Packages {
		e.Packages = append(e.Packages, PackageEvidence{Name: p.Name, Recorded: p.Installed, Fixed: p.Fixed, Found: foundIn(p, sboms)})
	}
	return e
}

// foundIn lists every occurrence of a recorded package in the SBOMs, by
// manifest digest, where the scanner was not asked: no bump is shown.
func foundIn(p Package, sboms map[string][]SBOMComponent) []PackageFound {
	manifests := make([]string, 0, len(sboms))
	for m := range sboms {
		manifests = append(manifests, m)
	}
	sort.Strings(manifests)
	found := []PackageFound{}
	for _, m := range manifests {
		for _, c := range sboms[m] {
			if strings.EqualFold(c.Name, p.Name) {
				found = append(found, PackageFound{Manifest: m, Version: c.Version})
			}
		}
	}
	return found
}

// listOf copies a list, an absent one to an empty one, so JSON never holds null.
func listOf(in []string) []string { return append([]string{}, in...) }
