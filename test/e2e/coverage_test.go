package e2e

import (
	"strconv"
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline-copy/test/harness"
)

// TestSpecCoverage pins the guard TestMain uses against a silently empty run:
// a chart is covered only when an entry in the list has exactly that Name, and
// a chart without one yields an error that names the chart and the list it is
// missing from. The list is built by hand with four different strings, because
// in the real componentSpecs a chart's name, release, namespace and selector
// value are the same string: a guard that compared any of the others, or only
// part of the name, would pass against the real list.
func TestSpecCoverage(t *testing.T) {
	specs := []componentSpec{{
		Component: harness.Component{Name: "a", Release: "b", Namespace: "c"},
		Selector:  "app=d",
	}}

	if err := specCoverage("a", specs); err != nil {
		t.Errorf("specCoverage(%q) = %v, want nil: the list has an entry with that Name", "a", err)
	}

	for _, tc := range []struct{ name, why string }{
		{"b", "it is the entry's Release, not its Name"},
		{"c", "it is the entry's Namespace, not its Name"},
		{"d", "it is the entry's Selector value, not its Name"},
		{"ab", "it only starts with the entry's Name"},
		{"", "the empty name is no chart"},
	} {
		err := specCoverage(tc.name, specs)
		if err == nil {
			t.Errorf("specCoverage(%q) = nil, want an error: %s, so no spec would run for it", tc.name, tc.why)
			continue
		}
		for _, want := range []string{strconv.Quote(tc.name), "componentSpecs"} {
			if !strings.Contains(err.Error(), want) {
				t.Errorf("specCoverage(%q) error = %q, want it to contain %s", tc.name, err, want)
			}
		}
	}
}

// TestEveryHarnessComponentHasSpecs holds harness.Components and componentSpecs
// together on every pull request. TestMain refuses a selected chart that has no
// specs, but only when that chart's e2e leg runs; this test runs cluster-free
// under `go test ./...`, so a chart added to the harness registry without specs
// fails before any e2e leg is started. The other direction needs no test: a spec
// that names a chart missing from the harness registry panics at package init,
// through component().
func TestEveryHarnessComponentHasSpecs(t *testing.T) {
	for _, c := range harness.Components {
		if err := specCoverage(c.Name, componentSpecs); err != nil {
			t.Errorf("harness.Components has chart %q, which has no specs: %v; add %q to componentSpecs in test/e2e/components_test.go", c.Name, err, c.Name)
		}
	}
}
