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
	releases := grafanaByDigest(t, dir, trivy)
	html := filepath.Join(dir, "kev-html.json")
	must(os.WriteFile(html, []byte("<html>"), 0o644))
	empty := filepath.Join(dir, "kev-empty.json")
	must(os.WriteFile(empty, []byte("{}"), 0o644))

	run := func(kev string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, "--trivy", trivy, "--aperture", "CRITICAL,HIGH", "--kev", kev, "--enumeration", releases)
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
	releases := grafanaByDigest(t, dir, trivy)

	run := func(failedOn string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, "--trivy", trivy, "--aperture", "CRITICAL,HIGH",
			"--kev", filepath.Join(testdata, "kev.json"), "--epss-failed-on", failedOn, "--enumeration", releases)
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

// F18, F19 (requirements check, cluster 3.6): the second mode. --refresh <file>
// reads the open cve issues as [{"number", "id", "body"}] and prints the JSON
// array [{"number", "body"}] of exactly those whose body RefreshIssueBody
// changed, in input order. --trivy and --aperture are not needed there; --kev
// is required, since the KEV cell cannot be refreshed without the catalogue:
// without it the run ends non-zero with nothing on stdout.
func TestRescanReport_RefreshModePrintsTheIssuesWhoseBodyChanged(t *testing.T) {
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
	kev := filepath.Join(dir, "kev.json")
	must(os.WriteFile(kev, []byte(`{"count": 2, "vulnerabilities": [
		{"cveID": "CVE-2026-1111", "dateAdded": "2026-11-28"},
		{"cveID": "CVE-2026-3333", "dateAdded": "2026-11-30"}]}`), 0o644))
	epss := filepath.Join(dir, "epss.json")
	must(os.WriteFile(epss, []byte(`{"data": [
		{"cve": "CVE-2026-1111", "epss": "0.500000000", "percentile": "0.900000000"},
		{"cve": "CVE-2026-2222", "epss": "0.008450000", "percentile": "0.512300000"}]}`), 0o644))

	body := func(id, epssCell, kevCell string) string {
		return "## " + id + " \u2014 HIGH\n\n<!-- rescan-cve: " + id + " -->\n\n" +
			"| Field | Value |\n|---|---|\n| Severity | HIGH |\n" +
			"| EPSS | " + epssCell + " |\n| CISA KEV | " + kevCell + " |\n" +
			"| Affected images | ghcr.io/mm-weber/dhc/grafana:0.1.0 |\n\n### Triage\n\n- [ ] Assess.\n"
	}
	type openIssue struct {
		Number int    `json:"number"`
		ID     string `json:"id"`
		Body   string `json:"body"`
	}
	open, err := json.Marshal([]openIssue{
		{41, "CVE-2026-1111", body("CVE-2026-1111", "unavailable (lookup failed on 2026-11-29)", "no")},
		{42, "CVE-2026-2222", body("CVE-2026-2222", "0.0085 (51.2 pct)", "no")},
		{43, "CVE-2026-3333", body("CVE-2026-3333", "0.1234 (56.7 pct)", "no")},
	})
	must(err)
	refresh := filepath.Join(dir, "open-issues.json")
	must(os.WriteFile(refresh, open, 0o644))

	run := func(args ...string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, args...)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return so.String(), se.String(), err
	}

	asked := filepath.Join(dir, "cves.txt")
	must(os.WriteFile(asked, []byte("CVE-2026-1111\nCVE-2026-2222\nCVE-2026-3333\n"), 0o644))

	stdout, stderr, err := run("--refresh", refresh, "--kev", kev, "--epss", epss, "--asked", asked)
	if err != nil {
		t.Errorf("--refresh with --kev, --epss and --asked: %v; want exit 0 (stderr: %q)", err, stderr)
	}
	type edit struct {
		Number int    `json:"number"`
		Body   string `json:"body"`
	}
	var got []edit
	if err := json.Unmarshal([]byte(stdout), &got); err != nil {
		t.Errorf("--refresh: stdout is not a JSON array of {number, body}: %v\n%s", err, stdout)
	}
	want := []edit{
		{41, body("CVE-2026-1111", "0.5000 (90.0 pct)", "yes (listed 2026-11-28)")},
		{43, body("CVE-2026-3333", "0.1234 (56.7 pct)", "yes (listed 2026-11-30)")},
	}
	if len(got) != len(want) {
		t.Errorf("--refresh: %d issues on stdout; want %d (#41 and #43, #42 is up to date)\n%s", len(got), len(want), stdout)
	}
	for i := range want {
		if i >= len(got) {
			break
		}
		if got[i] != want[i] {
			t.Errorf("--refresh: entry %d is\n%+v\nwant\n%+v", i, got[i], want[i])
		}
	}

	stdout, stderr, err = run("--refresh", refresh, "--epss", epss)
	if err == nil {
		t.Errorf("--refresh without --kev: exit 0; want a non-zero exit (stderr: %q)", stderr)
	}
	if stdout != "" {
		t.Errorf("--refresh without --kev: stdout must stay empty; got %d bytes", len(stdout))
	}
}

// Review H1, M1, L1, L2 (requirements check, cluster 3.6): in --refresh mode
// --asked <file> names the ids today's EPSS lookup asked for, one per line
// (the workflow passes cves.txt; a line not starting with CVE- is ignored).
// An unavailable EPSS cell is filled in only for an id on that list: an id the
// lookup never asked has no answer, and "n/a" there would be a guess. Without
// --asked no EPSS cell is rewritten. An --asked file that cannot be read ends
// the run with nothing printed, as an unusable --kev file, a malformed
// --epss-failed-on and an unreadable --refresh file do. The filing mode names
// the day of a KEV listing in the issue it files.
func TestRescanReport_RefreshFillsOnlyTheEPSSCellsTheLookupAskedFor(t *testing.T) {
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
	// The catalogue lists neither open issue, so their KEV rows ("no") are up
	// to date and only an EPSS rewrite can put an issue on stdout.
	kev := filepath.Join(dir, "kev.json")
	must(os.WriteFile(kev, []byte(`{"count": 1, "vulnerabilities": [
		{"cveID": "CVE-2024-0001", "dateAdded": "2026-11-27"}]}`), 0o644))
	kevEmpty := filepath.Join(dir, "kev-empty.json")
	must(os.WriteFile(kevEmpty, []byte("{}"), 0o644))
	epss := filepath.Join(dir, "epss.json")
	must(os.WriteFile(epss, []byte(`{"data": [
		{"cve": "CVE-2026-1111", "epss": "0.500000000", "percentile": "0.900000000"},
		{"cve": "CVE-2026-2222", "epss": "0.008450000", "percentile": "0.512300000"}]}`), 0o644))
	asked := filepath.Join(dir, "cves.txt")
	must(os.WriteFile(asked, []byte("GHSA-aaaa-bbbb-cccc\nCVE-2026-1111\n"), 0o644))
	missing := filepath.Join(dir, "no-such-file")

	body := func(id, epssCell, kevCell string) string {
		return "## " + id + " \u2014 HIGH\n\n<!-- rescan-cve: " + id + " -->\n\n" +
			"| Field | Value |\n|---|---|\n| Severity | HIGH |\n" +
			"| EPSS | " + epssCell + " |\n| CISA KEV | " + kevCell + " |\n" +
			"| Affected images | ghcr.io/mm-weber/dhc/grafana:0.1.0 |\n\n### Triage\n\n- [ ] Assess.\n"
	}
	type openIssue struct {
		Number int    `json:"number"`
		ID     string `json:"id"`
		Body   string `json:"body"`
	}
	const unavailable = "unavailable (lookup failed on 2026-11-29)"
	open, err := json.Marshal([]openIssue{
		{41, "CVE-2026-1111", body("CVE-2026-1111", unavailable, "no")},
		{42, "CVE-2026-2222", body("CVE-2026-2222", unavailable, "no")},
	})
	must(err)
	refresh := filepath.Join(dir, "open-issues.json")
	must(os.WriteFile(refresh, open, 0o644))

	run := func(args ...string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, args...)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return so.String(), se.String(), err
	}
	type edit struct {
		Number int    `json:"number"`
		Body   string `json:"body"`
	}
	// edits runs the command, wants exit 0 and returns the decoded stdout.
	edits := func(t *testing.T, args ...string) []edit {
		t.Helper()
		stdout, stderr, err := run(args...)
		if err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		var got []edit
		if err := json.Unmarshal([]byte(stdout), &got); err != nil {
			t.Fatalf("stdout is not a JSON array of {number, body}: %v\n%s", err, stdout)
		}
		return got
	}
	// refused runs the command and wants a non-zero exit with empty stdout.
	refused := func(t *testing.T, args ...string) (stderr string) {
		t.Helper()
		stdout, stderr, err := run(args...)
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit (stderr: %q)", stderr)
		}
		if stdout != "" {
			t.Errorf("stdout must stay empty; got %d bytes", len(stdout))
		}
		return stderr
	}

	t.Run("a --asked lists only the first id: the second keeps its unavailable cell", func(t *testing.T) {
		got := edits(t, "--refresh", refresh, "--kev", kev, "--epss", epss, "--asked", asked)
		want := edit{41, body("CVE-2026-1111", "0.5000 (90.0 pct)", "no")}
		if len(got) != 1 {
			t.Fatalf("%d issues on stdout; want 1 (#41; #42 was not asked for): %+v", len(got), got)
		}
		if got[0] != want {
			t.Errorf("the entry is\n%+v\nwant\n%+v", got[0], want)
		}
	})
	t.Run("b without --asked no EPSS cell is rewritten", func(t *testing.T) {
		if got := edits(t, "--refresh", refresh, "--kev", kev, "--epss", epss); len(got) != 0 {
			t.Errorf("%d issues on stdout; want [] (no id was asked for, the KEV rows are up to date): %+v", len(got), got)
		}
	})
	t.Run("c --kev file holding {} is fatal", func(t *testing.T) {
		stderr := refused(t, "--refresh", refresh, "--kev", kevEmpty, "--epss", epss, "--asked", asked)
		if !strings.Contains(strings.ToLower(stderr), "kev") {
			t.Errorf("stderr does not name kev: %q", stderr)
		}
	})
	t.Run("d --epss-failed-on tomorrow is fatal", func(t *testing.T) {
		refused(t, "--refresh", refresh, "--kev", kev, "--epss-failed-on", "tomorrow")
	})
	t.Run("e --refresh file missing is fatal", func(t *testing.T) {
		refused(t, "--refresh", missing, "--kev", kev, "--epss", epss)
	})
	t.Run("f --asked file missing is fatal", func(t *testing.T) {
		stderr := refused(t, "--refresh", refresh, "--kev", kev, "--epss", epss, "--asked", missing)
		if !strings.Contains(stderr, "rescan-report: asked: ") {
			t.Errorf("stderr does not report the unreadable --asked file as \"rescan-report: asked: ...\": %q", stderr)
		}
	})
	t.Run("g filing mode names the day of the KEV listing", func(t *testing.T) {
		trivy := filepath.Join(dir, "trivy")
		must(os.MkdirAll(trivy, 0o755))
		releases := grafanaByDigest(t, dir, trivy)
		const cell = "| CISA KEV | yes (listed 2026-11-27) |"
		for _, iss := range edits(t, "--trivy", trivy, "--aperture", "CRITICAL,HIGH", "--kev", kev, "--enumeration", releases) {
			if strings.Contains(iss.Body, cell) {
				return
			}
		}
		t.Errorf("no issue body holds %q", cell)
	})
	// Mutation review pins: the asked ids count only together with a readable
	// EPSS answer. #41 is on the --asked list and its cell says unavailable;
	// without an answer the cell stays, it is not rewritten to "n/a".
	t.Run("h --asked lists the id but there is no --epss file: its unavailable cell stays", func(t *testing.T) {
		if got := edits(t, "--refresh", refresh, "--kev", kev, "--asked", asked); len(got) != 0 {
			t.Errorf("%d issues on stdout; want [] (no EPSS answer, the KEV rows are up to date): %+v", len(got), got)
		}
	})
	t.Run("i --asked lists the id but the --epss file holds <html>: its unavailable cell stays", func(t *testing.T) {
		epssHTML := filepath.Join(dir, "epss-html.json")
		must(os.WriteFile(epssHTML, []byte("<html>"), 0o644))
		if got := edits(t, "--refresh", refresh, "--kev", kev, "--epss", epssHTML, "--asked", asked); len(got) != 0 {
			t.Errorf("%d issues on stdout; want [] (no readable EPSS answer, the KEV rows are up to date): %+v", len(got), got)
		}
	})
	// Second review pin: the --asked file as a Windows editor or a hand edit
	// leaves it. CRLF line endings and spaces around an id do not hide a CVE
	// id, and a GHSA line never counts: its issue keeps the unavailable cell
	// although the EPSS file holds a score under that id.
	t.Run("j --asked with CRLF endings, spaces around an id and a GHSA line gives exactly the CVE ids", func(t *testing.T) {
		const ghsa = "GHSA-aaaa-bbbb-cccc"
		askedCRLF := filepath.Join(dir, "cves-crlf.txt")
		must(os.WriteFile(askedCRLF, []byte("CVE-2026-1111\r\n  CVE-2026-2222  \r\n"+ghsa+"\r\n"), 0o644))
		epssGHSA := filepath.Join(dir, "epss-ghsa.json")
		must(os.WriteFile(epssGHSA, []byte(`{"data": [
			{"cve": "CVE-2026-1111", "epss": "0.500000000", "percentile": "0.900000000"},
			{"cve": "CVE-2026-2222", "epss": "0.008450000", "percentile": "0.512300000"},
			{"cve": "GHSA-aaaa-bbbb-cccc", "epss": "0.700000000", "percentile": "0.950000000"}]}`), 0o644))
		open, err := json.Marshal([]openIssue{
			{41, "CVE-2026-1111", body("CVE-2026-1111", unavailable, "no")},
			{42, "CVE-2026-2222", body("CVE-2026-2222", unavailable, "no")},
			{44, ghsa, body(ghsa, unavailable, "no")},
		})
		must(err)
		refreshGHSA := filepath.Join(dir, "open-issues-ghsa.json")
		must(os.WriteFile(refreshGHSA, open, 0o644))

		got := edits(t, "--refresh", refreshGHSA, "--kev", kev, "--epss", epssGHSA, "--asked", askedCRLF)
		want := []edit{
			{41, body("CVE-2026-1111", "0.5000 (90.0 pct)", "no")},
			{42, body("CVE-2026-2222", "0.0084 (51.2 pct)", "no")},
		}
		if len(got) != len(want) {
			t.Fatalf("%d issues on stdout; want %d (#41 and #42; #44 is a GHSA id, never asked): %+v", len(got), len(want), got)
		}
		for i := range want {
			if got[i] != want[i] {
				t.Errorf("entry %d is\n%+v\nwant\n%+v", i, got[i], want[i])
			}
		}
	})
}

// grafanaImage is testdata's grafana report addressed by digest, as the
// rescan's scans are.
const grafanaImage = "ghcr.io/mm-weber/dhc/grafana@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

// grafanaByDigest writes that report into trivy, and into dir the enumeration
// that holds its manifest under one release; it returns the enumeration's
// path.
func grafanaByDigest(t *testing.T, dir, trivy string) string {
	t.Helper()
	report, err := os.ReadFile(filepath.Join("..", "..", "testdata", "trivy-grafana.json"))
	if err != nil {
		t.Fatal(err)
	}
	const tagged = "ghcr.io/mm-weber/dhc/grafana:0.1.0-alpine3.23"
	if !bytes.Contains(report, []byte(tagged)) {
		t.Fatalf("testdata/trivy-grafana.json no longer names %s", tagged)
	}
	report = bytes.ReplaceAll(report, []byte(tagged), []byte(grafanaImage))
	if err := os.WriteFile(filepath.Join(trivy, "grafana.json"), report, 0o644); err != nil {
		t.Fatal(err)
	}
	repo, manifest, _ := strings.Cut(grafanaImage, "@")
	row := strings.Join([]string{repo, "13.1.11-alpine3.23", "sha256:" + strings.Repeat("1", 64), "linux/amd64", manifest, "supported"}, "\t")
	path := filepath.Join(dir, "tags.tsv")
	if err := os.WriteFile(path, []byte(row+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

// Req 6.75: the filing mode takes the releases from --enumeration. Without a
// usable one, or with a report whose image it does not hold, no issue is
// printed at all: its row would silently lack the release. No file here has
// "enumeration" in its path, so stderr holds the word only where the command
// writes it.
func TestRescanReport_TheFilingModeNamesEachImagesRelease(t *testing.T) {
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
	kev := filepath.Join("..", "..", "testdata", "kev.json")
	trivy := filepath.Join(dir, "trivy")
	must(os.MkdirAll(trivy, 0o755))
	tags := grafanaByDigest(t, dir, trivy)

	run := func(trivyDir string, args ...string) (stdout, stderr string, err error) {
		cmd := exec.Command(bin, append([]string{"--trivy", trivyDir, "--aperture", "CRITICAL,HIGH", "--kev", kev}, args...)...)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return so.String(), se.String(), err
	}
	// refused wants a non-zero exit, nothing on stdout and, on stderr, the
	// command's own message holding name.
	refused := func(t *testing.T, name, trivyDir string, args ...string) {
		t.Helper()
		stdout, stderr, err := run(trivyDir, args...)
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit (stderr: %q)", stderr)
		}
		if !strings.Contains(stderr, "rescan-report: ") || !strings.Contains(stderr, name) {
			t.Errorf("stderr has no message of the command naming %q: %q", name, stderr)
		}
		if stdout != "" {
			t.Errorf("stdout must stay empty; got %d bytes", len(stdout))
		}
	}

	t.Run("the row names the release", func(t *testing.T) {
		stdout, stderr, err := run(trivy, "--enumeration", tags)
		if err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		var issues []struct {
			CVE  string `json:"cve"`
			Body string `json:"body"`
		}
		if err := json.Unmarshal([]byte(stdout), &issues); err != nil {
			t.Fatalf("stdout is not a JSON array of issues: %v\n%s", err, stdout)
		}
		if len(issues) != 3 {
			t.Fatalf("%d issues, want 3", len(issues))
		}
		const row = "\n| Affected images | ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23 |\n"
		for _, iss := range issues {
			if !strings.Contains(iss.Body, row) {
				t.Errorf("%s: body lacks %q\n---body---\n%s", iss.CVE, row, iss.Body)
			}
		}
	})

	t.Run("without the flag", func(t *testing.T) {
		refused(t, "enumeration", trivy)
	})

	five := strings.Join([]string{"ghcr.io/mm-weber/dhc/grafana", "13.1.11-alpine3.23", "sha256:1", "linux/amd64", "sha256:a"}, "\t") + "\n"
	empty := filepath.Join(dir, "empty.tsv")
	must(os.WriteFile(empty, nil, 0o644))
	short := filepath.Join(dir, "short.tsv")
	must(os.WriteFile(short, []byte(five), 0o644))
	for _, tc := range []struct{ name, path string }{
		{"a missing file", filepath.Join(dir, "no-such.tsv")},
		{"an empty file", empty},
		{"a row of five columns", short},
	} {
		t.Run(tc.name, func(t *testing.T) {
			refused(t, "enumeration", trivy, "--enumeration", tc.path)
		})
	}

	const unknown = "ghcr.io/mm-weber/dhc/valkey@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	for _, tc := range []struct{ name, results string }{
		{"an image it does not hold, with a finding in the aperture", `[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2024-0003","PkgName":"p","Severity":"HIGH"}]}]`},
		{"an image it does not hold, with a finding outside the aperture", `[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2024-0003","PkgName":"p","Severity":"MEDIUM"}]}]`},
		{"an image it does not hold, with no finding", `[]`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			two := filepath.Join(dir, strings.ReplaceAll(tc.name, " ", "-"))
			must(os.MkdirAll(two, 0o755))
			grafanaByDigest(t, dir, two)
			must(os.WriteFile(filepath.Join(two, "second.json"), []byte(`{"ArtifactName":"`+unknown+`","Results":`+tc.results+`}`), 0o644))
			refused(t, unknown, two, "--enumeration", tags)
		})
	}
}
