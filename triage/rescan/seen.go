// The record of the versions an open issue's finding was reported on
// (Req 6.79). A version the scanner's database stops listing reads like a
// repaired one, and only the record can tell the two apart.
package rescan

import (
	"encoding/json"
	"errors"
	"fmt"
	"time"
)

type SeenRecord struct {
	SchemaVersion int         `json:"schema_version"`
	ReportsAt     string      `json:"reports_at"`
	Entries       []SeenEntry `json:"entries"`
}

type SeenEntry struct {
	Issue    int           `json:"issue"`
	ID       string        `json:"id"`
	Since    string        `json:"since"`
	Complete bool          `json:"complete"`
	Versions []SeenVersion `json:"versions"`
}

type SeenVersion struct {
	PURL  string `json:"purl"`
	First string `json:"first"`
	Last  string `json:"last"`
}

// isSeenTime holds a time of the record to one spelling, so that two of them
// compare as text. Parsing alone also takes a fraction and a one-digit hour.
func isSeenTime(s string) bool {
	const layout = "2006-01-02T15:04:05Z"
	t, err := time.Parse(layout, s)
	return err == nil && t.Format(layout) == s
}

// ParseSeenRecord refuses whatever lacks a part: read half, a record would hide
// a version from a close, which then reads fixed. A missing "complete" reads as
// false, which shows no fix.
func ParseSeenRecord(data []byte) (SeenRecord, error) {
	var r SeenRecord
	if err := json.Unmarshal(data, &r); err != nil {
		return SeenRecord{}, err
	}
	if r.SchemaVersion != 1 {
		return SeenRecord{}, fmt.Errorf("schema_version is %d, not 1", r.SchemaVersion)
	}
	if !isSeenTime(r.ReportsAt) {
		return SeenRecord{}, fmt.Errorf("reports_at %q is no time in UTC to the second", r.ReportsAt)
	}
	if r.Entries == nil {
		return SeenRecord{}, errors.New("no entries list")
	}
	issues := map[int]bool{}
	for _, e := range r.Entries {
		if e.Issue <= 0 || e.ID == "" {
			return SeenRecord{}, errors.New("an entry without its issue number or its finding id")
		}
		if issues[e.Issue] {
			return SeenRecord{}, fmt.Errorf("two entries for #%d", e.Issue)
		}
		issues[e.Issue] = true
		if !isSeenTime(e.Since) {
			return SeenRecord{}, fmt.Errorf("#%d: since %q is no time in UTC to the second", e.Issue, e.Since)
		}
		if e.Versions == nil {
			return SeenRecord{}, fmt.Errorf("#%d: no versions list", e.Issue)
		}
		purls := map[string]bool{}
		for _, v := range e.Versions {
			if v.PURL == "" || purls[v.PURL] {
				return SeenRecord{}, fmt.Errorf("#%d: a version without its package URL, or one given twice", e.Issue)
			}
			purls[v.PURL] = true
			if !isSeenTime(v.First) || !isSeenTime(v.Last) || v.First > v.Last {
				return SeenRecord{}, fmt.Errorf("#%d: %s: first %q and last %q are not two times in UTC to the second, in that order",
					e.Issue, v.PURL, v.First, v.Last)
			}
		}
	}
	return r, nil
}
