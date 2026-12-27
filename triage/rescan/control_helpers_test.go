package rescan

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"maps"
	"reflect"
	"slices"
	"strings"
)

// -----------------------------------------------------------------------------
// the stand-in scanner (Req 6.78)
// -----------------------------------------------------------------------------

// documentComponents are the components of the document a check asks about.
func documentComponents(c ControlCheck) []controlComponent {
	var doc struct {
		Components []controlComponent `json:"components"`
	}
	if err := json.Unmarshal(c.Document, &doc); err != nil {
		panic("control document of " + c.ID + " on " + c.Manifest + ": " + err.Error())
	}
	return doc.Components
}

// decideWith is decideWithFindings for a scanner that has at most one finding
// on a component.
func decideWith(in LifecycleInputs, says func(c ControlCheck, ref string) (ControlFinding, bool)) LifecycleActions {
	return Lifecycle(answeredWith(in, says))
}

// answeredWith is answeredWithFindings for that scanner.
func answeredWith(in LifecycleInputs, says func(c ControlCheck, ref string) (ControlFinding, bool)) LifecycleInputs {
	return answeredWithFindings(in, func(c ControlCheck, ref string) []ControlFinding {
		if f, ok := says(c, ref); ok {
			return []ControlFinding{f}
		}
		return nil
	})
}

// decideWithFindings runs the lifecycle as the rescan does with a scanner in
// between: once to learn which documents it wants asked, then again with an
// answer to each of them, saying of every component what says returns.
func decideWithFindings(in LifecycleInputs, says func(c ControlCheck, ref string) []ControlFinding) LifecycleActions {
	return Lifecycle(answeredWithFindings(in, says))
}

// seenNothing is a record under which Req 6.78 alone decides: every open issue
// has a complete entry with no version on it.
func seenNothing(issues []CVEIssue) SeenBefore {
	entries := []SeenEntry{}
	for _, is := range issues {
		if is.State == "open" {
			entries = append(entries, SeenEntry{Issue: is.Number, ID: is.ID, Since: "2026-09-04T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z", Versions: []SeenVersion{}})
		}
	}
	return recordBefore(entries...)
}

// answeredWithFindings is in with those answers, for a test that changes them,
// or the inputs, before the second run. A test that hands over no record gets
// seenNothing.
func answeredWithFindings(in LifecycleInputs, says func(c ControlCheck, ref string) []ControlFinding) LifecycleInputs {
	if reflect.ValueOf(in.Seen).IsZero() {
		in.Seen = seenNothing(in.Issues)
	}
	checks := Lifecycle(in).Checks
	// in is a copy but its maps are not: the answers go into a map of their own.
	in.Control = maps.Clone(in.Control)
	if in.Control == nil {
		in.Control = map[string]ControlAnswer{}
	}
	for _, c := range checks {
		a := ControlAnswer{AskedAt: "2026-09-05T06:31:00Z", DocumentSHA256: fmt.Sprintf("%x", sha256.Sum256(c.Document)), Findings: map[string][]ControlFinding{}}
		for _, comp := range documentComponents(c) {
			if f := says(c, comp.BOMRef); len(f) > 0 {
				a.Findings[comp.BOMRef] = f
			}
		}
		in.Control[c.Key()] = a
	}
	return in
}

// decide is decideWith a scanner that still knows the finding: it reports
// every component at a version the issue recorded, and those named in reported.
func decide(in LifecycleInputs, reported ...string) LifecycleActions {
	return Lifecycle(answered(in, reported...))
}

// answered is in with the answers of that scanner.
func answered(in LifecycleInputs, reported ...string) LifecycleInputs {
	return answeredWith(in, func(c ControlCheck, ref string) (ControlFinding, bool) {
		is := in.Issues[slices.IndexFunc(in.Issues, func(is CVEIssue) bool { return is.Number == c.Issue })]
		components := documentComponents(c)
		asked := components[slices.IndexFunc(components, func(x controlComponent) bool { return x.BOMRef == ref })]
		recorded := slices.ContainsFunc(is.Packages, func(p Package) bool {
			return p.Installed != "" && p.Installed == asked.Version && strings.EqualFold(p.Name, asked.Name)
		})
		if !recorded && !slices.Contains(reported, ref) {
			return ControlFinding{}, false
		}
		return ControlFinding{ID: c.ID, Severity: "HIGH", Fixed: is.Packages[0].Fixed}, true
	})
}
