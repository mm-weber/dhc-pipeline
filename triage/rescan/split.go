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
