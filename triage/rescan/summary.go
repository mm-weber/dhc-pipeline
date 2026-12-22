package rescan

// The monthly status issue's body as a bounded summary (Req 6.47, 6.66; task
// 26.1).

// SummaryOptions bounds the summary's lists and names what it links.
type SummaryOptions struct {
	Findings int    // the most rows or references any one list shows
	IndexURL string // the index of the status files
	PageURL  string // the catalogue page; empty: not linked
}

// RenderStatusSummary is the body of the monthly status issue.
func RenderStatusSummary(s StatusData, o SummaryOptions) string {
	return ""
}
