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
