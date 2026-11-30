package e2e

import (
	"strings"
	"testing"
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
