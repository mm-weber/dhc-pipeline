package rescan

import (
	"fmt"
	"maps"
	"slices"
	"strings"
)

// The published status split into one file per definition (Req 6.47; task
// 26.1).

// DefinitionStatus is one definition's file: its own digests and the
// findings on them. With Definition empty it is a repository's own file: the
// digests and findings no definition's file holds.
type DefinitionStatus struct {
	SchemaVersion int            `json:"schema_version"`
	GeneratedAt   string         `json:"generated_at"`
	Definition    string         `json:"definition"`
	Repository    string         `json:"repository"`
	Digests       []DigestStatus `json:"digests"`
	Findings      []FindingClock `json:"findings"`
}

// SplitStatus returns one DefinitionStatus per definition, in the order
// given, then one per repository with a digest or finding none of those
// holds, in name order. Rows are kept whole: a digest keeps all its tags, a
// finding all its digests.
func SplitStatus(s StatusData, defs []Definition) []DefinitionStatus {
	var out []DefinitionStatus
	heldDigests := map[string]bool{} // repository@digest
	heldFindings := map[int]bool{}   // index in s.Findings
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
					heldDigests[r.Repository+"@"+dg.Digest] = true
					ds.Digests = append(ds.Digests, dg)
				}
			}
		}
		for i, f := range s.Findings {
			if f.Repository == d.Repository && f.onAny(mine) {
				heldFindings[i] = true
				ds.Findings = append(ds.Findings, f)
			}
		}
		out = append(out, ds)
	}

	unowned := map[string]*DefinitionStatus{}
	fileOf := func(repository string) *DefinitionStatus {
		if unowned[repository] == nil {
			unowned[repository] = &DefinitionStatus{SchemaVersion: s.SchemaVersion, GeneratedAt: s.GeneratedAt, Repository: repository}
		}
		return unowned[repository]
	}
	for _, r := range s.Repositories {
		for _, dg := range r.Digests {
			if !heldDigests[r.Repository+"@"+dg.Digest] {
				ds := fileOf(r.Repository)
				ds.Digests = append(ds.Digests, dg)
			}
		}
	}
	for i, f := range s.Findings {
		if !heldFindings[i] {
			ds := fileOf(f.Repository)
			ds.Findings = append(ds.Findings, f)
		}
	}
	for _, repository := range slices.Sorted(maps.Keys(unowned)) {
		out = append(out, *unowned[repository])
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

// IndexEntry names one file and counts the findings in it. Definition is
// empty for a repository's own file.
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
		file := "definitions/" + f.Definition + ".json"
		if f.Definition == "" {
			file = "unowned/" + shortName(f.Repository) + ".json"
		}
		idx.Files = append(idx.Files, IndexEntry{
			Definition:  f.Definition,
			Repository:  f.Repository,
			File:        file,
			Undecided:   ag.Undecided,
			OverCeiling: ag.OverCeiling,
			Decided:     ag.Decided,
			Fixed:       ag.Fixed,
		})
	}
	return idx
}

// JoinStatus is the reverse of SplitStatus and IndexStatus: the status data
// of an index and its files, keyed by each entry's File. A file the index
// names but files does not hold is an error: joining the rest would restart
// the clocks of the lost findings (Req 6.67). Other files are ignored.
func JoinStatus(idx StatusIndex, files map[string]DefinitionStatus) (StatusData, error) {
	var missing []string
	for _, e := range idx.Files {
		if _, ok := files[e.File]; !ok {
			missing = append(missing, e.File)
		}
	}
	if len(missing) > 0 {
		return StatusData{}, fmt.Errorf("the status index names missing files: %s", strings.Join(missing, ", "))
	}

	s := StatusData{
		SchemaVersion:  idx.SchemaVersion,
		GeneratedAt:    idx.GeneratedAt,
		Month:          idx.Month,
		Run:            idx.Run,
		Policy:         idx.Policy,
		Aggregates:     idx.Aggregates,
		Revocations:    idx.Revocations,
		Support:        idx.Support,
		SupersededTags: idx.SupersededTags,
		Provenance:     idx.Provenance,
		PreviousIssue:  idx.PreviousIssue,
		EarlierIssues:  idx.EarlierIssues,
	}
	digests := map[string][]DigestStatus{} // by repository
	seenDigests := map[string]bool{}       // repository@digest
	seenFindings := map[findingKey]bool{}
	for _, e := range idx.Files {
		f := files[e.File]
		for _, dg := range f.Digests {
			if ref := f.Repository + "@" + dg.Digest; !seenDigests[ref] {
				seenDigests[ref] = true
				digests[f.Repository] = append(digests[f.Repository], dg)
			}
		}
		for _, c := range f.Findings {
			if k := (findingKey{c.Repository, c.ID, c.Package}); !seenFindings[k] {
				seenFindings[k] = true
				s.Findings = append(s.Findings, c)
			}
		}
	}
	for _, repository := range slices.Sorted(maps.Keys(digests)) {
		s.Repositories = append(s.Repositories, RepoStatus{Repository: repository, Digests: digests[repository]})
	}
	sortFindings(s.Findings)
	return s, nil
}
