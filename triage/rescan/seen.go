// The record of the versions an open issue's finding was reported on
// (Req 6.79). A version the scanner's database stops listing reads like a
// repaired one, and only the record can tell the two apart.
package rescan

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"
)

// seenTime is the one spelling of a time in the record, so that two of them
// compare as text.
const seenTime = "2006-01-02T15:04:05Z"

// askedGap is the longest an entry stays complete without the scanner being
// asked in full: rescans run daily, one may be missed, two in a row may not.
const askedGap = 60 * time.Hour

// SeenBefore is the record of the run before, as it was handed over. The zero
// value is a record that was not read.
type SeenBefore struct {
	State  string // SeenRead or SeenNone
	Record SeenRecord
	Why    string // why it was not read
}

const (
	SeenRead = "read"
	SeenNone = "none" // the status branch was fetched and holds no record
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
	Asked    string        `json:"asked,omitempty"` // the reports_at of the latest run that asked in full
	Versions []SeenVersion `json:"versions"`
}

type SeenVersion struct {
	PURL  string `json:"purl"`
	First string `json:"first"`
	Last  string `json:"last"`
}

// isSeenTime holds a time of the record to that spelling. Parsing alone also
// takes a fraction and a one-digit hour.
func isSeenTime(s string) bool {
	t, err := time.Parse(seenTime, s)
	return err == nil && t.Format(seenTime) == s
}

// reportsAt is the latest time a scan report of this run was made. A report
// whose CreatedAt is missing, no time or Go's zero time is passed over: a record
// dated in year 1 would make every issue count as filed after it. With none left
// it is empty, and then no record is written.
func reportsAt(digests []SupportedDigest) string {
	latest := ""
	for _, d := range digests {
		for _, r := range d.Reports {
			t, err := time.Parse(time.RFC3339, r.CreatedAt)
			if err != nil || t.IsZero() {
				continue
			}
			// UTC can carry a time out of the years the record can spell.
			if at := t.UTC().Format(seenTime); isSeenTime(at) && at > latest {
				latest = at
			}
		}
	}
	return latest
}

// inAskedGap says whether now is at most askedGap after then. A time that cannot
// be read shows no such thing.
func inAskedGap(then, now string) bool {
	from, fromOK := parseTime(then)
	to, toOK := parseTime(now)
	return fromOK && toOK && to.Sub(from) <= askedGap
}

// entryFor is the open issue's entry for the run dated now: the one on the
// record before, else a new one. Its versions are a copy, so the record handed
// in stays as it was. A new one is complete only where the record before was
// read and the issue was filed after its scan reports were made: an older issue
// may have been reported on a version that nothing wrote down. No entry is
// complete once the scanner was not asked in full for longer than askedGap, a
// new one counted from its filing.
func (b SeenBefore) entryFor(is CVEIssue, now string) SeenEntry {
	for _, e := range b.Record.Entries {
		if e.Issue == is.Number && e.ID == is.ID {
			e.Versions = append([]SeenVersion{}, e.Versions...)
			e.Complete = e.Complete && inAskedGap(e.Asked, now)
			return e
		}
	}
	e := SeenEntry{Issue: is.Number, ID: is.ID, Since: now, Versions: []SeenVersion{}}
	filed, filedOK := parseTime(is.Filed)
	before, beforeOK := parseTime(b.Record.ReportsAt)
	if b.State == SeenRead && filedOK && beforeOK && filed.After(before) && inAskedGap(is.Filed, now) {
		e.Complete, e.Asked = true, filed.UTC().Format(seenTime)
	}
	return e
}

// with is the entry with a package URL reported at that time, its versions
// sorted. A time the record cannot spell is left out: the next run would refuse
// the whole file for it.
func (e SeenEntry) with(purl, at string) SeenEntry {
	if !isSeenTime(at) {
		return e
	}
	if i := slices.IndexFunc(e.Versions, func(v SeenVersion) bool { return v.PURL == purl }); i >= 0 {
		e.Versions[i].Last = max(e.Versions[i].Last, at)
	} else {
		e.Versions = append(e.Versions, SeenVersion{PURL: purl, First: at, Last: at})
	}
	slices.SortFunc(e.Versions, func(a, b SeenVersion) int { return strings.Compare(a.PURL, b.PURL) })
	return e
}

// holds is the version on the entry with this package URL's type, name and
// version, the one reported last where several have them. What follows "?" or
// "#" is left out: a rebuild on a newer base changes it and keeps the version.
func (e SeenEntry) holds(purl string) (held SeenVersion, ok bool) {
	unqualified := func(p string) string {
		if i := strings.IndexAny(p, "?#"); i >= 0 {
			return p[:i]
		}
		return p
	}
	for _, v := range e.Versions {
		if purl != "" && unqualified(v.PURL) == unqualified(purl) && (!ok || v.Last > held.Last) {
			held, ok = v, true
		}
	}
	return held, ok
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
		if e.Asked != "" && !isSeenTime(e.Asked) {
			return SeenRecord{}, fmt.Errorf("#%d: asked %q is no time in UTC to the second", e.Issue, e.Asked)
		}
		if e.Complete && e.Asked == "" {
			return SeenRecord{}, fmt.Errorf("#%d: complete without the time it was last asked in full", e.Issue)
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
