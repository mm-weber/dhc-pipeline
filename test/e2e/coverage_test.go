package e2e

import (
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline/test/harness"
)

// TestSpecCoverage pins the guard TestMain uses against a silently empty run:
// a chart that has an entry in componentSpecs is covered, and a chart without
// one yields an error that names the chart and the list it is missing from.
func TestSpecCoverage(t *testing.T) {
	covered := componentSpecs[0].Name
	if err := specCoverage(covered, componentSpecs); err != nil {
		t.Errorf("specCoverage(%q) = %v, want nil", covered, err)
	}

	err := specCoverage("loki", componentSpecs)
	if err == nil {
		t.Fatalf("specCoverage(%q) = nil, want an error: no spec would run for it", "loki")
	}
	for _, want := range []string{"loki", "componentSpecs"} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("specCoverage(%q) error = %q, want it to contain %q", "loki", err, want)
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
