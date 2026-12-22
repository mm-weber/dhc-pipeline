package rescan

import (
	"bytes"
	_ "embed"
	"fmt"
	"html/template"
	"slices"
	"strings"
)

// The catalogue page (Req 6.61; task 15.8; design Decision 12): the status
// data drawn as one card per definition, with the clocks, the revocation
// record and the support statement beneath. BuildPage derives the view from
// the data the tool already publishes and the definitions list the workflow
// wrote; RenderCataloguePage prints it through one embedded html/template.
// Every number on the page is the JSON's or a count over it, and the page
// loads nothing from anywhere: no script, no stylesheet, no image.

// Page is the view the template renders.
type Page struct {
	GeneratedAt    string
	Run            string
	Policy         StatusPolicy
	Support        *SupportStatement
	Aggregates     StatusAggregates
	SupersededTags int
	Cards          []Card
	Open           []FindingClock // undecided and decided, the issue's order
	Fixed          []FindingClock
	Revocations    []Revocation
}

// Card is one definition as the page shows it.
type Card struct {
	Name        string
	Active      bool
	Repository  string
	Tags        []string
	Digests     []CardDigest    // the repository's supported digests the definition's tags reference
	Unpublished []string        // declared tags no supported digest carries today
	Severities  []SeverityCount // per aperture severity, fixed findings left out
	Undecided   int
	OverCeiling int
	Fixed       int
	// Held counts the findings above, fixed ones left out, that are held at
	// their last published clocks, and HeldSince is the earliest day one of
	// them is held since, empty where none names a day (Req 6.61, 6.63,
	// 6.64). Example: on 2026-12-11 grafana's card counts fifteen, held
	// since 2026-12-10.
	Held      int
	HeldSince string
	Expiries  []Expiry
}

// CardDigest is one supported digest on a card.
type CardDigest struct {
	Digest    string
	Tags      []string
	Platforms []string
	Scanned   bool
	Document  bool
	Admitted  *bool
	// Attestation and AttestationFailed are the status's words for the
	// digest (F69, Req 6.64); empty in data written before them.
	Attestation       string
	AttestationFailed string
}

// SeverityCount is a card's findings of one aperture severity.
type SeverityCount struct {
	Severity    string
	Count       int
	Undecided   int
	OverCeiling int
}

// BuildPage derives the view: a definition's card carries the digests of its
// repository whose tags intersect the definition's declared tags (a runtime
// definition and its compat variant share a repository and are told apart by
// tag), the findings on those digests (a finding naming no digest, fixed or
// carried forward unscanned, counts for every definition of the repository),
// and the exceptions the lint attributed to its exception file.
func BuildPage(s StatusData, defs []Definition, expiries []Expiry) Page {
	p := Page{GeneratedAt: s.GeneratedAt, Run: s.Run, Policy: s.Policy, Support: s.Support, Aggregates: s.Aggregates,
		SupersededTags: s.SupersededTags, Revocations: s.Revocations}
	byRepo := map[string][]DigestStatus{}
	for _, r := range s.Repositories {
		byRepo[r.Repository] = r.Digests
	}
	for _, d := range defs {
		c := Card{Name: d.Name, Active: d.Active, Repository: d.Repository, Tags: d.Tags}
		carried := map[string]bool{}
		mine := map[string]bool{}
		for _, ds := range byRepo[d.Repository] {
			tags := d.tagsOn(ds)
			if len(tags) == 0 {
				continue
			}
			for _, t := range tags {
				carried[t] = true
			}
			mine[ds.Digest] = true
			c.Digests = append(c.Digests, CardDigest{Digest: ds.Digest, Tags: tags, Platforms: ds.Platforms,
				Scanned: ds.Scanned, Document: ds.Document, Admitted: ds.Admitted,
				Attestation: ds.Attestation, AttestationFailed: ds.AttestationFailed})
		}
		for _, t := range d.Tags {
			if !carried[t] {
				c.Unpublished = append(c.Unpublished, t)
			}
		}
		counts := map[string]*SeverityCount{}
		for _, sev := range s.Policy.Aperture {
			sc := &SeverityCount{Severity: sev}
			counts[sev] = sc
			c.Severities = append(c.Severities, *sc)
		}
		for _, f := range s.Findings {
			if f.Repository != d.Repository {
				continue
			}
			if f.Status == "removed" {
				continue // a removed repository's row counts on no card (Req 6.68)
			}
			if f.Status == "fixed" {
				c.Fixed++
				continue
			}
			if !f.onAny(mine) {
				continue
			}
			sc, ok := counts[f.Severity]
			if !ok {
				sc = &SeverityCount{Severity: f.Severity}
				counts[f.Severity] = sc
				c.Severities = append(c.Severities, *sc)
			}
			sc.Count++
			if f.HeldReason != "" {
				c.Held++
				c.HeldSince = earlier(c.HeldSince, f.HeldSince) // an empty day loses
			}
			if f.Status == "undecided" {
				sc.Undecided++
				c.Undecided++
				if f.OverCeiling {
					sc.OverCeiling++
					c.OverCeiling++
				}
			}
		}
		for i := range c.Severities {
			c.Severities[i] = *counts[c.Severities[i].Severity]
		}
		for _, e := range expiries {
			if e.Definition == d.Name {
				c.Expiries = append(c.Expiries, e)
			}
		}
		p.Cards = append(p.Cards, c)
	}
	for _, f := range s.Findings {
		switch f.Status {
		case "removed":
			// a removed repository's row is in no list of the page (Req 6.68)
		case "fixed":
			p.Fixed = append(p.Fixed, f)
		default:
			p.Open = append(p.Open, f)
		}
	}
	return p
}

// tagsOn returns the digest's tags the definition declares; a digest with
// none of them is not the definition's.
func (d Definition) tagsOn(ds DigestStatus) []string {
	var tags []string
	for _, t := range ds.Tags {
		if slices.Contains(d.Tags, t) {
			tags = append(tags, t)
		}
	}
	return tags
}

// onAny reports whether the finding is on one of a definition's digests. A
// finding names the supported digests carrying it today; one that names none
// (carried forward on a day its repository was not scanned) is the
// repository's, so every definition of the repository shows it rather than
// none.
func (f FindingClock) onAny(digests map[string]bool) bool {
	return len(f.Digests) == 0 || slices.ContainsFunc(f.Digests, func(dg string) bool { return digests[dg] })
}

//go:embed page.html.tmpl
var pageTemplate string

var pageFuncs = template.FuncMap{
	"short": shortDigest,
	"join":  func(v []string) string { return strings.Join(v, ", ") },
	"joinInt": func(v map[string]int, keys []string) string {
		parts := make([]string, 0, len(keys))
		for _, k := range keys {
			parts = append(parts, fmt.Sprintf("%s %d days", k, v[k]))
		}
		return strings.Join(parts, ", ")
	},
	"num":       num,
	"package":   packageLabel,
	"shortName": shortName,
	"day":       day,
	"yesNo":     yesNo,
	"deref":     func(b *bool) bool { return b != nil && *b },
	"admission": func(a *bool) string {
		switch {
		case a == nil:
			return "admission not checked"
		case *a:
			return "admitted by the verification policy"
		default:
			return "not admitted"
		}
	},
	"ptr": func(p *int) string {
		if p == nil {
			return "–"
		}
		return fmt.Sprint(*p)
	},
	"advisoryName": func(a string) string {
		if i := strings.LastIndex(a, "/"); i >= 0 && i+1 < len(a) {
			return a[i+1:]
		}
		return a
	},
	"outcome": func(r Revocation) string {
		outcome := "withdrawn (" + orNA(r.Withdrawal) + ")"
		if r.Replacement != "" && r.Replacement != "none" {
			outcome = "replaced by " + shortDigest(r.Replacement)
		} else if r.Tombstone != "" {
			outcome += ", tombstone " + shortDigest(r.Tombstone)
		}
		return outcome
	},
}

// RenderCataloguePage prints the page.
func RenderCataloguePage(p Page) string {
	return render("page", p)
}

// render prints one named template of the embedded file, "page" being the
// file itself. The file is parsed once per call; a template that fails to
// parse or execute is a programming error, and panics rather than publishing
// half a page.
func render(name string, view any) string {
	t := template.Must(template.New("page").Funcs(pageFuncs).Parse(pageTemplate))
	var b bytes.Buffer
	if err := t.ExecuteTemplate(&b, name, view); err != nil {
		panic("catalogue " + name + ": " + err.Error())
	}
	return b.String()
}

// indexView is what the index template renders.
type indexView struct {
	StatusIndex
	Rows []indexRow
}

// indexRow is one definition and its entry in the index, nil when it has no
// status file: that is not the same as counts of 0.
type indexRow struct {
	Definition
	Entry *IndexEntry
}

// RenderIndexPage prints the catalogue page's index: one row per definition,
// in the order given, linking to its own page (Req 6.61; task 26.1).
func RenderIndexPage(idx StatusIndex, defs []Definition) string {
	entries := map[string]*IndexEntry{}
	for i, e := range idx.Files {
		entries[e.Definition] = &idx.Files[i]
	}
	v := indexView{StatusIndex: idx}
	for _, d := range defs {
		v.Rows = append(v.Rows, indexRow{Definition: d, Entry: entries[d.Name]})
	}
	return render("index", v)
}

// RenderDefinitionPage prints one definition's page, served at
// definitions/<name>.html, from that definition's own file (Req 6.61; task
// 26.1).
func RenderDefinitionPage(idx StatusIndex, file DefinitionStatus, d Definition, expiries []Expiry) string {
	s := StatusData{
		GeneratedAt:  idx.GeneratedAt,
		Run:          idx.Run,
		Policy:       idx.Policy,
		Repositories: []RepoStatus{{Repository: file.Repository, Digests: file.Digests}},
		Findings:     file.Findings,
	}
	return render("definition", BuildPage(s, []Definition{d}, expiries))
}
