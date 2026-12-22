package rescan

// The published status split into one file per definition (Req 6.47; task
// 26.1).

// DefinitionStatus is one definition's file: its own digests and the
// findings on them.
type DefinitionStatus struct {
	SchemaVersion int            `json:"schema_version"`
	GeneratedAt   string         `json:"generated_at"`
	Definition    string         `json:"definition"`
	Repository    string         `json:"repository"`
	Digests       []DigestStatus `json:"digests"`
	Findings      []FindingClock `json:"findings"`
}

// SplitStatus returns one DefinitionStatus per definition, in the order
// given. Rows are kept whole: a digest keeps all its tags, a finding all its
// digests.
func SplitStatus(s StatusData, defs []Definition) []DefinitionStatus {
	var out []DefinitionStatus
	for _, d := range defs {
		ds := DefinitionStatus{SchemaVersion: s.SchemaVersion, GeneratedAt: s.GeneratedAt, Definition: d.Name, Repository: d.Repository}
		mine := map[string]bool{}
		for _, r := range s.Repositories {
			if r.Repository != d.Repository {
				continue
			}
			for _, dg := range r.Digests {
				if len(d.tagsOn(dg)) > 0 {
					mine[dg.Digest] = true
					ds.Digests = append(ds.Digests, dg)
				}
			}
		}
		for _, f := range s.Findings {
			if f.Repository == d.Repository && f.onAny(mine) {
				ds.Findings = append(ds.Findings, f)
			}
		}
		out = append(out, ds)
	}
	return out
}

// StatusIndex is the index beside the definitions' files: the status data
// without its repositories' digests and its findings, and one entry per file.
type StatusIndex struct {
	SchemaVersion  int               `json:"schema_version"`
	GeneratedAt    string            `json:"generated_at"`
	Month          string            `json:"month,omitempty"`
	Run            string            `json:"run,omitempty"`
	Policy         StatusPolicy      `json:"policy"`
	Aggregates     StatusAggregates  `json:"aggregates"`
	Revocations    []Revocation      `json:"revocations"`
	Support        *SupportStatement `json:"support,omitempty"`
	SupersededTags int               `json:"superseded_tags"`
	Provenance     *ProvenanceStatus `json:"provenance,omitempty"`
	PreviousIssue  int               `json:"previous_issue,omitempty"`
	EarlierIssues  []EarlierIssue    `json:"earlier_issues,omitempty"`
	Files          []IndexEntry      `json:"files"`
}

// IndexEntry names one definition's file and counts the findings in it.
type IndexEntry struct {
	Definition  string `json:"definition"`
	Repository  string `json:"repository"`
	File        string `json:"file"`
	Undecided   int    `json:"undecided"`
	OverCeiling int    `json:"over_ceiling"`
	Decided     int    `json:"decided"`
	Fixed       int    `json:"fixed"`
}

// IndexStatus returns the index of the given files. The aggregates stay the
// status data's: a finding in two files counts once there.
func IndexStatus(s StatusData, files []DefinitionStatus) StatusIndex {
	idx := StatusIndex{
		SchemaVersion:  s.SchemaVersion,
		GeneratedAt:    s.GeneratedAt,
		Month:          s.Month,
		Run:            s.Run,
		Policy:         s.Policy,
		Aggregates:     s.Aggregates,
		Revocations:    s.Revocations,
		Support:        s.Support,
		SupersededTags: s.SupersededTags,
		Provenance:     s.Provenance,
		PreviousIssue:  s.PreviousIssue,
		EarlierIssues:  s.EarlierIssues,
	}
	for _, f := range files {
		ag := aggregate(f.Findings)
		idx.Files = append(idx.Files, IndexEntry{
			Definition:  f.Definition,
			Repository:  f.Repository,
			File:        "definitions/" + f.Definition + ".json",
			Undecided:   ag.Undecided,
			OverCeiling: ag.OverCeiling,
			Decided:     ag.Decided,
			Fixed:       ag.Fixed,
		})
	}
	return idx
}
