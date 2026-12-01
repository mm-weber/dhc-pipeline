package main

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// F19 (requirements check, cluster 3.6): the KEV cell of a filed issue is a
// claim about the CISA catalogue. A --kev file that cannot be read, or that
// ParseKEV refuses, ends the run (non-zero exit, a message naming kev on
// stderr, no issue JSON on stdout), as cmd/rescan-status does; it never files
// issues that say "KEV | no" from an empty set.
func TestRescanReport_AnUnusableKEVFileIsFatal(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	dir := t.TempDir()
	bin := filepath.Join(dir, "rescan-report")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	testdata := filepath.Join("..", "..", "testdata")
	trivy := filepath.Join(dir, "trivy")
	must(os.MkdirAll(trivy, 0o755))
	report, err := os.ReadFile(filepath.Join(testdata, "trivy-grafana.json"))
	must(err)
	must(os.WriteFile(filepath.Join(trivy, "grafana.json"), report, 0o644))
	html := filepath.Join(dir, "kev-html.json")
	must(os.WriteFile(html, []byte("<html>"), 0o644))
	empty := filepath.Join(dir, "kev-empty.json")
	must(os.WriteFile(empty, []byte("{}"), 0o644))

	run := func(kev string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, "--trivy", trivy, "--aperture", "CRITICAL,HIGH", "--kev", kev)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return so.String(), se.String(), err
	}

	for _, tc := range []struct{ name, kev string }{
		{"a missing file", filepath.Join(dir, "no-such-kev.json")},
		{"a file that is not JSON", html},
		{"a JSON file without a list", empty},
	} {
		stdout, stderr, err := run(tc.kev)
		if err == nil {
			t.Errorf("%s: exit 0; want a non-zero exit (stderr: %q)", tc.name, stderr)
		}
		if !strings.Contains(strings.ToLower(stderr), "kev") {
			t.Errorf("%s: stderr does not name kev: %q", tc.name, stderr)
		}
		if stdout != "" {
			t.Errorf("%s: stdout must stay empty, no issues from an unknown KEV set; got %d bytes", tc.name, len(stdout))
		}
	}

	stdout, stderr, err := run(filepath.Join(testdata, "kev.json"))
	if err != nil {
		t.Fatalf("the valid catalogue: %v (stderr: %q)", err, stderr)
	}
	var issues []json.RawMessage
	if err := json.Unmarshal([]byte(stdout), &issues); err != nil {
		t.Errorf("the valid catalogue: stdout is not a JSON array: %v\n%s", err, stdout)
	}
}

// F18 (requirements check, cluster 3.6): a failed EPSS lookup is not "no
// score". The workflow passes --epss-failed-on <YYYY-MM-DD> when the lookup
// failed (no --epss file exists then), and the issues carry the cell that
// names the failure and its day, so a later run can fill it in. A value that
// is not a date of that shape is a usage error: non-zero exit, no issue JSON
// on stdout.
func TestRescanReport_EPSSFailedOnFlagNamesTheFailedLookupInTheIssues(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	dir := t.TempDir()
	bin := filepath.Join(dir, "rescan-report")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	testdata := filepath.Join("..", "..", "testdata")
	trivy := filepath.Join(dir, "trivy")
	must(os.MkdirAll(trivy, 0o755))
	report, err := os.ReadFile(filepath.Join(testdata, "trivy-grafana.json"))
	must(err)
	must(os.WriteFile(filepath.Join(trivy, "grafana.json"), report, 0o644))

	run := func(failedOn string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, "--trivy", trivy, "--aperture", "CRITICAL,HIGH",
			"--kev", filepath.Join(testdata, "kev.json"), "--epss-failed-on", failedOn)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return so.String(), se.String(), err
	}

	stdout, stderr, err := run("2026-12-01")
	if err != nil {
		t.Errorf("--epss-failed-on 2026-12-01: %v; want exit 0 (stderr: %q)", err, stderr)
	}
	var issues []struct {
		CVE  string `json:"cve"`
		Body string `json:"body"`
	}
	if err := json.Unmarshal([]byte(stdout), &issues); err != nil {
		t.Errorf("--epss-failed-on 2026-12-01: stdout is not a JSON array of issues: %v\n%s", err, stdout)
	}
	const cell = "| EPSS | unavailable (lookup failed on 2026-12-01) |"
	found := false
	for _, iss := range issues {
		if strings.Contains(iss.Body, cell) {
			found = true
		}
	}
	if !found {
		t.Errorf("--epss-failed-on 2026-12-01: no issue body holds %q (%d issues)", cell, len(issues))
	}

	stdout, stderr, err = run("tomorrow")
	if err == nil {
		t.Errorf("--epss-failed-on tomorrow: exit 0; want a non-zero exit, the value is not a YYYY-MM-DD date (stderr: %q)", stderr)
	}
	if stdout != "" {
		t.Errorf("--epss-failed-on tomorrow: stdout must stay empty; got %d bytes", len(stdout))
	}
}
