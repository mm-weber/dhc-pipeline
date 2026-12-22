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
// given.
func SplitStatus(s StatusData, defs []Definition) []DefinitionStatus {
	return nil
}
