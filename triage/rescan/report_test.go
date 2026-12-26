package rescan

import (
	"fmt"
	"math"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// ---- image refs used across tests (full ArtifactName form) ----
const (
	grafanaRef = "ghcr.io/mm-weber/dhc-copy/grafana:0.1.0-alpine3.23"
	valkeyRef  = "ghcr.io/mm-weber/dhc-copy/valkey:8.1.3-alpine3.23"
	alphaRef   = "ghcr.io/mm-weber/dhc-copy/alpha:1.0.0"
	bravoRef   = "ghcr.io/mm-weber/dhc-copy/bravo:1.0.0"
	charlieRef = "ghcr.io/mm-weber/dhc-copy/charlie:1.0.0"
	deltaRef   = "ghcr.io/mm-weber/dhc-copy/delta:1.0.0"
)

// ---- tiny builders / lookups ----

func vuln(id, pkg, installed, fixed, sev, title, url string) TrivyVuln {
	return TrivyVuln{
		VulnerabilityID:  id,
		PkgName:          pkg,
		InstalledVersion: installed,
		FixedVersion:     fixed,
		Severity:         sev,
		Title:            title,
		PrimaryURL:       url,
	}
}

func rep(artifact string, vulns ...TrivyVuln) TrivyReport {
	return TrivyReport{
		ArtifactName: artifact,
		Results:      []TrivyResult{{Target: artifact, Vulnerabilities: vulns}},
	}
}

func findFinding(fs []Finding, cve string) (Finding, bool) {
	for _, f := range fs {
		if f.CVE == cve {
			return f, true
		}
	}
	return Finding{}, false
}

func findIssue(is []Issue, cve string) (Issue, bool) {
	for _, i := range is {
		if i.CVE == cve {
			return i, true
		}
	}
	return Issue{}, false
}

func findingCVEs(fs []Finding) []string {
	out := []string{}
	for _, f := range fs {
		out = append(out, f.CVE)
	}
	return out
}

func issueCVEs(is []Issue) []string {
	out := []string{}
	for _, i := range is {
		out = append(out, i.CVE)
	}
	return out
}

// ---- fixtures of the body size tests (task 26.6.2) ----
//
// Their namespace, ghcr.io/fixtures/dhc, is their own and not the catalogue's.
// The tests that read them hold counts of names and of bytes worked out by
// hand for a namespace of these 20 characters, and the rename of a copy
// (scripts/rename-catalogue.sh, Req 7.19) writes the catalogue's namespace: it
// must not move those counts.

// everyImage is one finding under n repositories, each with two platform
// manifests of its own.
func everyImage(n int) []TrivyReport {
	out := make([]TrivyReport, 0, 2*n)
	for i := 0; i < n; i++ {
		repo := fmt.Sprintf("ghcr.io/fixtures/dhc/image-name-of-23ch-%04d", i)
		for p := 0; p < 2; p++ {
			out = append(out, rep(fmt.Sprintf("%s@sha256:%064x", repo, 2*i+p),
				vuln("CVE-2026-97047", "stdlib", "v1.27.4", "1.26.12, 1.27.5", "HIGH", "", "")))
		}
	}
	return out
}

// threeImages is one finding under three repositories.
func threeImages() []TrivyReport {
	v := vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")
	return []TrivyReport{
		rep("ghcr.io/fixtures/dhc/alpha:1.0.0", v),
		rep("ghcr.io/fixtures/dhc/bravo:1.0.0", v),
		rep("ghcr.io/fixtures/dhc/charlie:1.0.0", v),
	}
}

// onlyIssue builds the reports' one issue, with no enrichment and no issue on
// file.
func onlyIssue(t *testing.T, reports []TrivyReport) Issue {
	t.Helper()
	return onlyIssueWithin(t, reports, 0)
}

// onlyIssueWithin is onlyIssue with a body budget; zero means the default.
func onlyIssueWithin(t *testing.T, reports []TrivyReport, budget int) Issue {
	t.Helper()
	got := BuildIssues(Inputs{
		Aperture:   defaultAperture,
		Reports:    reports,
		EPSS:       map[string]EPSSScore{},
		KEV:        map[string]bool{},
		Existing:   map[string]bool{},
		BodyBudget: budget,
	})
	if len(got) != 1 {
		t.Fatalf("want 1 issue, got %d: %v", len(got), issueCVEs(got))
	}
	return got[0]
}

// bodyLine is the body's one line that starts with start.
func bodyLine(t *testing.T, body, start string) string {
	t.Helper()
	var found []string
	for _, line := range strings.Split(body, "\n") {
		if strings.HasPrefix(line, start) {
			found = append(found, line)
		}
	}
	if len(found) != 1 {
		t.Fatalf("want one line starting %q, got %d", start, len(found))
	}
	return found[0]
}

// -----------------------------------------------------------------------------
// Aggregate
// -----------------------------------------------------------------------------

func TestAggregate_MergesImagesAndMaxSeverity(t *testing.T) {
	reports := []TrivyReport{
		rep(grafanaRef, vuln("CVE-2024-1111", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "HIGH", "openssl issue", "https://x/1111")),
		rep(valkeyRef,
			vuln("CVE-2024-1111", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "openssl issue", "https://x/1111"),
			vuln("CVE-2024-2222", "libssl3", "3.1.4-r5", "3.1.4-r6", "HIGH", "tls issue", "https://x/2222"),
		),
	}

	got := Aggregate(reports, defaultAperture)

	a, ok := findFinding(got, "CVE-2024-1111")
	if !ok {
		t.Fatalf("expected a Finding for CVE-2024-1111, got findings for %v", findingCVEs(got))
	}
	if a.Severity != "CRITICAL" {
		t.Errorf("CVE-2024-1111 severity = %q, want CRITICAL (max across images)", a.Severity)
	}
	wantImages := []string{grafanaRef, valkeyRef} // sorted ascending, unique
	if !reflect.DeepEqual(a.Images, wantImages) {
		t.Errorf("CVE-2024-1111 images = %v, want %v", a.Images, wantImages)
	}

	b, ok := findFinding(got, "CVE-2024-2222")
	if !ok {
		t.Fatalf("expected a Finding for CVE-2024-2222, got findings for %v", findingCVEs(got))
	}
	if b.Severity != "HIGH" {
		t.Errorf("CVE-2024-2222 severity = %q, want HIGH", b.Severity)
	}
	if !reflect.DeepEqual(b.Images, []string{valkeyRef}) {
		t.Errorf("CVE-2024-2222 images = %v, want %v", b.Images, []string{valkeyRef})
	}
}

func TestAggregate_IgnoresLowerSeverities(t *testing.T) {
	reports := []TrivyReport{
		rep(grafanaRef,
			vuln("CVE-2024-1111", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "HIGH", "keep me", "https://x/1111"),
			vuln("CVE-2024-5000", "zlib", "1.3-r0", "1.3-r1", "MEDIUM", "drop me", "https://x/5000"),
			vuln("CVE-2024-6000", "ncurses", "6.4-r0", "", "LOW", "drop me", "https://x/6000"),
			vuln("CVE-2024-7000", "musl", "1.2.4-r0", "1.2.4-r1", "UNKNOWN", "drop me", "https://x/7000"),
		),
	}

	got := Aggregate(reports, defaultAperture)

	if _, ok := findFinding(got, "CVE-2024-1111"); !ok {
		t.Fatalf("expected HIGH finding CVE-2024-1111 to be kept, got %v", findingCVEs(got))
	}
	for _, dropped := range []string{"CVE-2024-5000", "CVE-2024-6000", "CVE-2024-7000"} {
		if _, ok := findFinding(got, dropped); ok {
			t.Errorf("non HIGH/CRITICAL %s must be ignored, but it appears in %v", dropped, findingCVEs(got))
		}
	}
}

func TestAggregate_DeterministicOrder(t *testing.T) {
	reports := []TrivyReport{
		rep(grafanaRef,
			vuln("CVE-2024-0009", "p1", "1", "2", "CRITICAL", "c", "https://x/9"),
			vuln("CVE-2024-0008", "p2", "1", "2", "HIGH", "h", "https://x/8"),
			vuln("CVE-2024-0002", "p3", "1", "2", "CRITICAL", "c", "https://x/2"),
			vuln("CVE-2024-0003", "p4", "1", "2", "HIGH", "h", "https://x/3"),
		),
	}

	got := Aggregate(reports, defaultAperture)

	// CRITICAL findings first (id ascending), then HIGH findings (id ascending).
	want := []string{"CVE-2024-0002", "CVE-2024-0009", "CVE-2024-0003", "CVE-2024-0008"}
	if !reflect.DeepEqual(findingCVEs(got), want) {
		t.Errorf("deterministic order = %v, want %v", findingCVEs(got), want)
	}
}

// -----------------------------------------------------------------------------
// BuildIssues
// -----------------------------------------------------------------------------

func TestBuildIssues_ExcludesExisting(t *testing.T) {
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef,
				vuln("CVE-2024-0001", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "keep", "https://x/1"),
				vuln("CVE-2024-9999", "busybox", "1.36.1-r0", "1.36.1-r1", "HIGH", "already open", "https://x/9999"),
			),
		},
		EPSS:     map[string]EPSSScore{},
		KEV:      map[string]bool{},
		Existing: map[string]bool{"CVE-2024-9999": true},
	}

	got := BuildIssues(in)

	if _, ok := findIssue(got, "CVE-2024-0001"); !ok {
		t.Fatalf("new CVE-2024-0001 must produce an issue, got %v", issueCVEs(got))
	}
	if _, ok := findIssue(got, "CVE-2024-9999"); ok {
		t.Errorf("already-tracked CVE-2024-9999 must be excluded, but it appears in %v", issueCVEs(got))
	}
}

func TestBuildIssues_EnrichesEPSSAndKEV(t *testing.T) {
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef,
				vuln("CVE-2024-0001", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "both maps", "https://x/1"),
				vuln("CVE-2024-0002", "libxml2", "2.11.5-r0", "", "HIGH", "no epss", "https://x/2"),
			),
			rep(valkeyRef,
				vuln("CVE-2024-0003", "libssl3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "no kev", "https://x/3"),
			),
		},
		EPSS: map[string]EPSSScore{
			"CVE-2024-0001": {Score: 0.1234, Percentile: 0.5678},
			"CVE-2024-0003": {Score: 0.9900, Percentile: 0.9900},
		},
		KEV:      map[string]bool{"CVE-2024-0001": true}, // 0002 and 0003 absent
		Existing: map[string]bool{},
	}

	got := BuildIssues(in)

	both, ok := findIssue(got, "CVE-2024-0001")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-0001, got %v", issueCVEs(got))
	}
	wantEPSS := fmt.Sprintf("%.4f (%.1f pct)", 0.1234, 0.5678*100) // "0.1234 (56.8 pct)"
	if !strings.Contains(both.Body, wantEPSS) {
		t.Errorf("CVE-2024-0001 body missing formatted EPSS %q\n---body---\n%s", wantEPSS, both.Body)
	}
	if !strings.Contains(both.Body, "yes") {
		t.Errorf("CVE-2024-0001 in KEV must render the KEV cell as yes\n---body---\n%s", both.Body)
	}

	noEPSS, ok := findIssue(got, "CVE-2024-0002")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-0002, got %v", issueCVEs(got))
	}
	if !strings.Contains(noEPSS.Body, "n/a") {
		t.Errorf("CVE-2024-0002 absent from EPSS map must render EPSS cell as n/a\n---body---\n%s", noEPSS.Body)
	}

	noKEV, ok := findIssue(got, "CVE-2024-0003")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-0003, got %v", issueCVEs(got))
	}
	// Absent from the KEV map -> KEV cell is "no"; the distinctive "yes" token
	// must not appear anywhere in the body.
	if strings.Contains(noKEV.Body, "yes") {
		t.Errorf("CVE-2024-0003 absent from KEV must render the KEV cell as no (no \"yes\" token)\n---body---\n%s", noKEV.Body)
	}
}

func TestBuildIssues_BodyHasMarkerAndRequiredSections(t *testing.T) {
	// Same CVE in two images with two different packages: one fixed, one not.
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef, vuln("CVE-2024-0001", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL",
				"openssl: buffer overflow", "https://avd.aquasec.com/nvd/cve-2024-0001")),
			rep(valkeyRef, vuln("CVE-2024-0001", "libxml2", "2.11.5-r0", "", "CRITICAL",
				"openssl: buffer overflow", "https://avd.aquasec.com/nvd/cve-2024-0001")),
		},
		EPSS:     map[string]EPSSScore{"CVE-2024-0001": {Score: 0.5, Percentile: 0.9}},
		KEV:      map[string]bool{"CVE-2024-0001": true},
		Existing: map[string]bool{},
	}

	iss, ok := findIssue(BuildIssues(in), "CVE-2024-0001")
	if !ok {
		t.Fatalf("expected an issue for CVE-2024-0001")
	}
	body := iss.Body

	mustContain := []string{
		"## CVE-2024-0001 — CRITICAL",        // header
		"<!-- rescan-cve: CVE-2024-0001 -->", // marker
		"CRITICAL",                           // severity
		"| Affected images | ghcr.io/mm-weber/dhc-copy/grafana, ghcr.io/mm-weber/dhc-copy/valkey |", // each repository once
		"`libcrypto3`",                              // fixed package rendered with backticks
		"→ fixed in 3.1.4-r6",                       // fixed package line
		"`libxml2`",                                 // unfixed package
		"no fix available",                          // unfixed package line
		"openssl: buffer overflow",                  // Details: Title
		"https://avd.aquasec.com/nvd/cve-2024-0001", // Details: URL
		"### Triage",                                // triage section
		"exploitability",                            // checklist item 1
		"triage/vex/",                               // checklist item 2 (OpenVEX)
		"triage/LOG.md",                             // checklist item 2 (LOG)
		"version-bump",                              // checklist item 3
	}
	for _, want := range mustContain {
		if !strings.Contains(body, want) {
			t.Errorf("body missing %q\n---body---\n%s", want, body)
		}
	}
}

// The fix box of the Triage list asks for a pull request that names this
// issue by number, in its description or in a comment, with no closing keyword
// (Req 6.5). The issue's page then lists the pull request that carried the fix
// out, while the issue still closes only on the rescan's evidence (6.52 to
// 6.54). Of the three issues closed as fixed since September, only #112 lists
// its fix.
func TestBuildIssues_FixCheckboxAsksThePullRequestToNameTheIssue(t *testing.T) {
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef, vuln("CVE-2024-0001", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "t", "https://x/1")),
		},
		EPSS:     map[string]EPSSScore{},
		KEV:      map[string]bool{},
		Existing: map[string]bool{},
	}

	iss, ok := findIssue(BuildIssues(in), "CVE-2024-0001")
	if !ok {
		t.Fatalf("expected an issue for CVE-2024-0001")
	}
	_, triage, found := strings.Cut(iss.Body, "### Triage\n")
	if !found {
		t.Fatalf("body has no Triage section\n---body---\n%s", iss.Body)
	}
	var fixBoxes []string
	for _, line := range strings.Split(triage, "\n") {
		if strings.HasPrefix(line, "- [ ] ") && strings.Contains(line, "fix") {
			fixBoxes = append(fixBoxes, line)
		}
	}
	if len(fixBoxes) != 1 {
		t.Fatalf("want one Triage checkbox about a fix, got %d: %q\n---body---\n%s", len(fixBoxes), fixBoxes, iss.Body)
	}
	box := fixBoxes[0]

	// The whole line, since a box that says the opposite with the same words
	// would pass a check word by word.
	want := "- [ ] If a fix is warranted, open a version-bump or rebuild pull request that names this issue's number in its description or in a comment, with no closing keyword (Req 6.5)."
	if box != want {
		t.Errorf("fix checkbox\n got: %s\nwant: %s", box, want)
	}
}

func TestBuildIssues_TitleAndLabels(t *testing.T) {
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			// two-image case (real tags exercise the :tag strip)
			rep(grafanaRef, vuln("CVE-2024-1000", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "t", "https://x/1000")),
			rep(valkeyRef, vuln("CVE-2024-1000", "libssl3", "3.1.4-r5", "3.1.4-r6", "CRITICAL", "t", "https://x/1000")),
			// four-image case exercises the cap-at-3 + "+N more"
			rep(alphaRef, vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")),
			rep(bravoRef, vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")),
			rep(charlieRef, vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")),
			rep(deltaRef, vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")),
		},
		EPSS:     map[string]EPSSScore{},
		KEV:      map[string]bool{},
		Existing: map[string]bool{},
	}

	got := BuildIssues(in)

	two, ok := findIssue(got, "CVE-2024-1000")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-1000, got %v", issueCVEs(got))
	}
	if want := "CVE-2024-1000: CRITICAL in grafana, valkey"; two.Title != want {
		t.Errorf("title = %q, want %q", two.Title, want)
	}
	wantLabels := []string{"security", "cve", "severity:critical"}
	if !reflect.DeepEqual(two.Labels, wantLabels) {
		t.Errorf("labels = %v, want %v", two.Labels, wantLabels)
	}

	four, ok := findIssue(got, "CVE-2024-4444")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-4444, got %v", issueCVEs(got))
	}
	if want := "CVE-2024-4444: CRITICAL in alpha, bravo, charlie, +1 more"; four.Title != want {
		t.Errorf("title = %q, want %q", four.Title, want)
	}
	if !reflect.DeepEqual(four.Labels, wantLabels) {
		t.Errorf("labels = %v, want %v", four.Labels, wantLabels)
	}
}

// The rescan scans images by digest (repo@sha256:...), one report per platform
// manifest. The title names each repository once, in the order of the
// repository names, and never any part of a tag or digest (Req 6.3, example
// #547).
func TestBuildIssues_TheTitleNamesEachRepositoryOnce(t *testing.T) {
	const cve = "CVE-2024-7777"
	byDigest := func(repo string, n int) string {
		return fmt.Sprintf("%s@sha256:%064x", repo, n)
	}

	cases := []struct {
		name   string
		images []string
		want   string
	}{
		{
			name: "two platform manifests of one repository",
			images: []string{
				byDigest("ghcr.io/mm-weber/dhc-copy/grafana", 1),
				byDigest("ghcr.io/mm-weber/dhc-copy/grafana", 2),
				byDigest("ghcr.io/mm-weber/dhc-copy/valkey", 3),
			},
			want: "CVE-2024-7777: HIGH in grafana, valkey",
		},
		{
			name: "the order of the repository names",
			images: []string{
				byDigest("ghcr.io/mm-weber/dhc-copy/app-b", 1),
				byDigest("ghcr.io/mm-weber/dhc-copy/app", 2),
				byDigest("ghcr.io/mm-weber/dhc-copy/app", 3),
				byDigest("localhost:5000/dhc/zed:1.0.0", 4),
			},
			want: "CVE-2024-7777: HIGH in app, app-b, zed",
		},
		{
			name: "a tag and a digest of one repository",
			images: []string{
				grafanaRef,
				byDigest("ghcr.io/mm-weber/dhc-copy/grafana", 1),
			},
			want: "CVE-2024-7777: HIGH in grafana",
		},
		{
			name: "more than three repositories",
			images: []string{
				byDigest("ghcr.io/mm-weber/dhc-copy/alpha", 1),
				byDigest("ghcr.io/mm-weber/dhc-copy/bravo", 2),
				byDigest("ghcr.io/mm-weber/dhc-copy/charlie", 3),
				byDigest("ghcr.io/mm-weber/dhc-copy/delta", 4),
				byDigest("ghcr.io/mm-weber/dhc-copy/echo", 5),
			},
			want: "CVE-2024-7777: HIGH in alpha, bravo, charlie, +2 more",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			reports := make([]TrivyReport, 0, len(tc.images))
			for _, image := range tc.images {
				reports = append(reports, rep(image, vuln(cve, "p", "1", "2", "HIGH", "t", "https://x/7777")))
			}

			got := BuildIssues(Inputs{
				Aperture: defaultAperture,
				Reports:  reports,
				EPSS:     map[string]EPSSScore{},
				KEV:      map[string]bool{},
				Existing: map[string]bool{},
			})

			iss, ok := findIssue(got, cve)
			if !ok {
				t.Fatalf("expected issue for %s, got %v", cve, issueCVEs(got))
			}
			if iss.Title != tc.want {
				t.Errorf("title = %q, want %q", iss.Title, tc.want)
			}
		})
	}
}

func TestBuildIssues_OrderByCritThenEPSSThenID(t *testing.T) {
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef,
				vuln("CVE-2024-0100", "p", "1", "2", "CRITICAL", "t", "https://x/100"),
				vuln("CVE-2024-0200", "p", "1", "2", "CRITICAL", "t", "https://x/200"),
				vuln("CVE-2024-0300", "p", "1", "2", "CRITICAL", "t", "https://x/300"),
				vuln("CVE-2024-0400", "p", "1", "2", "HIGH", "t", "https://x/400"),
				vuln("CVE-2024-0500", "p", "1", "2", "HIGH", "t", "https://x/500"),
			),
		},
		EPSS: map[string]EPSSScore{
			"CVE-2024-0100": {Score: 0.10, Percentile: 0.1},
			"CVE-2024-0200": {Score: 0.90, Percentile: 0.9},
			"CVE-2024-0300": {Score: 0.90, Percentile: 0.9}, // ties 0200 -> id asc
			"CVE-2024-0400": {Score: 0.50, Percentile: 0.5},
			"CVE-2024-0500": {Score: 0.50, Percentile: 0.5}, // ties 0400 -> id asc
		},
		KEV:      map[string]bool{},
		Existing: map[string]bool{},
	}

	got := BuildIssues(in)

	// CRITICAL block first (EPSS desc, id asc on ties), even though a HIGH has a
	// higher EPSS (0.50) than a CRITICAL (0.10). Then HIGH block.
	want := []string{
		"CVE-2024-0200", "CVE-2024-0300", "CVE-2024-0100", // criticals
		"CVE-2024-0400", "CVE-2024-0500", // highs
	}
	if !reflect.DeepEqual(issueCVEs(got), want) {
		t.Errorf("issue order = %v, want %v", issueCVEs(got), want)
	}
}

// The row names each repository once, not each platform manifest, so a finding
// under a thousand images stays within GitHub's limit (FR-1). The body is not
// printed on a failure: it is too long to read.
func TestBuildIssues_AThousandImagesAreNamedOnceWithinTheBudget(t *testing.T) {
	body := onlyIssue(t, everyImage(1000)).Body

	if len(body) > 60000 {
		t.Errorf("body is %d bytes, want at most 60000", len(body))
	}

	row := bodyLine(t, body, "| Affected images | ")
	cell := strings.TrimSuffix(strings.TrimPrefix(row, "| Affected images | "), " |")
	names := strings.Split(cell, ", ")
	if len(names) != 1000 {
		t.Errorf("row has %d entries, want 1000", len(names))
	}
	for i := 0; i < len(names) && i < 1000; i++ {
		if want := fmt.Sprintf("ghcr.io/fixtures/dhc/image-name-of-23ch-%04d", i); names[i] != want {
			t.Errorf("entry %d = %q, want %q", i, names[i], want)
			break
		}
	}

	if n := strings.Count(body, "@sha256:"); n != 0 {
		t.Errorf("body holds %d digests, want none", n)
	}
	if strings.Contains(body, "Images left out") {
		t.Errorf("body has an Images left out row, want none")
	}
}

// The row is ordered by repository name, and a tag is dropped like a digest
// (FR-1). The references sort app-b first, the names sort app first.
func TestBuildIssues_TheRowIsSortedByRepositoryName(t *testing.T) {
	v := vuln("CVE-2024-5555", "p", "1", "2", "HIGH", "t", "https://x/5555")
	body := onlyIssue(t, []TrivyReport{
		rep("ghcr.io/mm-weber/dhc-copy/app-b@sha256:"+strings.Repeat("1", 64), v),
		rep("ghcr.io/mm-weber/dhc-copy/app@sha256:"+strings.Repeat("2", 64), v),
		rep("ghcr.io/mm-weber/dhc-copy/app@sha256:"+strings.Repeat("3", 64), v),
		rep("ghcr.io/mm-weber/dhc-copy/app:1.0.0", v),
	}).Body

	want := "| Affected images | ghcr.io/mm-weber/dhc-copy/app, ghcr.io/mm-weber/dhc-copy/app-b |"
	if row := bodyLine(t, body, "| Affected images | "); row != want {
		t.Errorf("row\n got: %s\nwant: %s", row, want)
	}
	for _, dropped := range []string{"@sha256:", ":1.0.0"} {
		if strings.Contains(body, dropped) {
			t.Errorf("body contains %q\n---body---\n%s", dropped, body)
		}
	}
}

// The row names repositories, the issue's own list keeps every platform
// manifest, since each entry of it is scanned on its own (FR-3).
func TestBuildIssues_ImagesKeepEveryPlatformManifest(t *testing.T) {
	v := vuln("CVE-2024-6666", "p", "1", "2", "CRITICAL", "t", "https://x/6666")
	alphaA := "ghcr.io/mm-weber/dhc-copy/alpha@sha256:" + strings.Repeat("a", 64)
	alphaB := "ghcr.io/mm-weber/dhc-copy/alpha@sha256:" + strings.Repeat("b", 64)
	bravoC := "ghcr.io/mm-weber/dhc-copy/bravo@sha256:" + strings.Repeat("c", 64)
	bravoD := "ghcr.io/mm-weber/dhc-copy/bravo@sha256:" + strings.Repeat("d", 64)

	iss := onlyIssue(t, []TrivyReport{rep(bravoD, v), rep(alphaA, v), rep(bravoC, v), rep(alphaB, v)})

	if want := []string{alphaA, alphaB, bravoC, bravoD}; !reflect.DeepEqual(iss.Images, want) {
		t.Errorf("Images\n got: %v\nwant: %v", iss.Images, want)
	}
	want := "| Affected images | ghcr.io/mm-weber/dhc-copy/alpha, ghcr.io/mm-weber/dhc-copy/bravo |"
	if row := bodyLine(t, iss.Body, "| Affected images | "); row != want {
		t.Errorf("row\n got: %s\nwant: %s", row, want)
	}
}

// Past the budget the row holds the first names that fit and a second row
// counts the rest (FR-2). At 1292 images, making room for the second row costs
// one more name than the count over the limit.
func TestBuildIssues_NamesThatDoNotFitAreLeftOutAndCounted(t *testing.T) {
	if IssueBodyBudget != 60000 {
		t.Errorf("IssueBodyBudget = %d, want 60000", IssueBodyBudget)
	}

	for _, tc := range []struct {
		images, named int
		secondRow     string // empty: no name is left out
	}{
		{1500, 1290, "| Images left out | 210 of 1500 |"},
		{1292, 1290, "| Images left out | 2 of 1292 |"},
		{1291, 1291, ""},
	} {
		body := onlyIssue(t, everyImage(tc.images)).Body

		if len(body) > IssueBodyBudget {
			t.Errorf("%d images: body is %d bytes, want at most %d", tc.images, len(body), IssueBodyBudget)
		}

		row := bodyLine(t, body, "| Affected images | ")
		cell := strings.TrimSuffix(strings.TrimPrefix(row, "| Affected images | "), " |")
		names := strings.Split(cell, ", ")
		if len(names) != tc.named {
			t.Errorf("%d images: row has %d names, want %d", tc.images, len(names), tc.named)
		}
		first := "ghcr.io/fixtures/dhc/image-name-of-23ch-0000"
		last := fmt.Sprintf("ghcr.io/fixtures/dhc/image-name-of-23ch-%04d", tc.named-1)
		if names[0] != first || names[len(names)-1] != last {
			t.Errorf("%d images: row runs from %q to %q, want %q to %q", tc.images, names[0], names[len(names)-1], first, last)
		}

		if tc.secondRow == "" {
			if strings.Contains(body, "Images left out") {
				t.Errorf("%d images: body has an Images left out row, want none", tc.images)
			}
			continue
		}
		_, rest, _ := strings.Cut(body, row+"\n")
		if next, _, _ := strings.Cut(rest, "\n"); next != tc.secondRow {
			t.Errorf("%d images: line after the row = %q, want %q", tc.images, next, tc.secondRow)
		}
	}
}

// A later run rewrites cells of a filed body, so the budget leaves GitHub's
// limit at least that much room (FR-2). A listing on CISA KEV is such a
// rewrite, and it leaves the two image rows alone.
func TestRefreshIssueBody_GrowsLessThanTheBudgetLeavesFree(t *testing.T) {
	const id = "CVE-2026-97047"
	body := onlyIssue(t, everyImage(1500)).Body

	newBody, changed := RefreshIssueBody(body, id, Inputs{
		KEV:       map[string]bool{id: true},
		KEVListed: map[string]string{id: "2026-12-25"},
	})

	if !changed {
		t.Fatalf("a new KEV listing must report a change")
	}
	grown := len(newBody) - len(body)
	if grown != 21 {
		t.Errorf("body grew by %d bytes, want 21", grown)
	}
	if free := 65536 - IssueBodyBudget; grown > free {
		t.Errorf("body grew by %d bytes, the budget leaves %d free", grown, free)
	}
	for _, start := range []string{"| Affected images | ", "| Images left out | "} {
		if bodyLine(t, newBody, start) != bodyLine(t, body, start) {
			t.Errorf("the row starting %q changed", start)
		}
	}
}

// A body of exactly the budget is whole; one byte less drops the last name and
// counts it, and one byte less than that drops another (FR-2). A dropped name
// saves 30 bytes and the second row costs 29.
func TestBuildIssues_ABodyAtTheBudgetIsWholeAndOneByteOverIsCut(t *testing.T) {
	whole := onlyIssue(t, threeImages()).Body
	L := len(whole)

	at := onlyIssueWithin(t, threeImages(), L).Body
	if at != whole {
		t.Errorf("budget L=%d: body differs from the whole one\n---body---\n%s", L, at)
	}
	if strings.Contains(at, "Images left out") {
		t.Errorf("budget L=%d: body has an Images left out row, want none", L)
	}

	one := onlyIssueWithin(t, threeImages(), L-1).Body
	want := "| Affected images | ghcr.io/fixtures/dhc/alpha, ghcr.io/fixtures/dhc/bravo |\n| Images left out | 1 of 3 |\n\n### Package(s)"
	if !strings.Contains(one, want) {
		t.Errorf("budget L-1: body lacks %q\n---body---\n%s", want, one)
	}
	if len(one) != L-1 {
		t.Errorf("budget L-1: body is %d bytes, want %d", len(one), L-1)
	}

	two := onlyIssueWithin(t, threeImages(), L-2).Body
	for start, want := range map[string]string{
		"| Affected images | ": "| Affected images | ghcr.io/fixtures/dhc/alpha |",
		"| Images left out | ": "| Images left out | 2 of 3 |",
	} {
		// Not bodyLine: a missing row is reported beside the length below.
		if !strings.Contains(two, "\n"+want+"\n") {
			t.Errorf("budget L-2: the row starting %q is not %q\n---body---\n%s", start, want, two)
		}
	}
	if len(two) != L-29 {
		t.Errorf("budget L-2: body is %d bytes, want %d", len(two), L-29)
	}
}

// With no room for a single name the row is empty, every name is counted and
// the rest of the body is still there, over the budget (FR-2).
func TestBuildIssues_ABodyOverTheBudgetWithNoNameIsStillBuilt(t *testing.T) {
	body := onlyIssueWithin(t, threeImages(), 100).Body

	for start, want := range map[string]string{
		"| Affected images | ": "| Affected images |  |",
		"| Images left out | ": "| Images left out | 3 of 3 |",
	} {
		if row := bodyLine(t, body, start); row != want {
			t.Errorf("row\n got: %s\nwant: %s", row, want)
		}
	}
	for _, kept := range []string{"<!-- rescan-cve: CVE-2024-4444 -->", "\n- `p` 1 → fixed in 2\n"} {
		if !strings.Contains(body, kept) {
			t.Errorf("body lacks %q\n---body---\n%s", kept, body)
		}
	}
	if len(body) <= 100 {
		t.Errorf("body is %d bytes, want more than the budget of 100", len(body))
	}
}

// -----------------------------------------------------------------------------
// Parse* helpers
// -----------------------------------------------------------------------------

func TestParseEPSS(t *testing.T) {
	data := []byte(`{"status":"OK","data":[
		{"cve":"CVE-2024-0001","epss":"0.008450000","percentile":"0.512300000"},
		{"cve":"CVE-2024-0003","epss":"0.923400000","percentile":"0.998700000"}
	]}`)

	got, err := ParseEPSS(data)
	if err != nil {
		t.Fatalf("ParseEPSS error: %v", err)
	}

	s, ok := got["CVE-2024-0001"]
	if !ok {
		t.Fatalf("ParseEPSS missing CVE-2024-0001, got keys %v", keys(got))
	}
	if math.Abs(s.Score-0.00845) > 1e-9 {
		t.Errorf("CVE-2024-0001 Score = %v, want 0.00845", s.Score)
	}
	if math.Abs(s.Percentile-0.5123) > 1e-9 {
		t.Errorf("CVE-2024-0001 Percentile = %v, want 0.5123", s.Percentile)
	}

	s3 := got["CVE-2024-0003"]
	if math.Abs(s3.Score-0.9234) > 1e-9 {
		t.Errorf("CVE-2024-0003 Score = %v, want 0.9234", s3.Score)
	}
}

func keys(m map[string]EPSSScore) []string {
	out := []string{}
	for k := range m {
		out = append(out, k)
	}
	return out
}

func TestParseKEV(t *testing.T) {
	data := []byte(`{"count":2,"vulnerabilities":[{"cveID":"CVE-2024-0003"},{"cveID":"CVE-2024-1234"}]}`)

	got, err := ParseKEV(data)
	if err != nil {
		t.Fatalf("ParseKEV error: %v", err)
	}
	for _, want := range []string{"CVE-2024-0003", "CVE-2024-1234"} {
		if !got[want] {
			t.Errorf("ParseKEV set missing %s (got %v)", want, got)
		}
	}
	if got["CVE-2024-9999"] {
		t.Errorf("ParseKEV set must not contain CVE-2024-9999")
	}
}

func TestParseExisting(t *testing.T) {
	data := []byte(`["CVE-2024-9999","CVE-2024-0001"]`)

	got, err := ParseExisting(data)
	if err != nil {
		t.Fatalf("ParseExisting error: %v", err)
	}
	for _, want := range []string{"CVE-2024-9999", "CVE-2024-0001"} {
		if !got[want] {
			t.Errorf("ParseExisting set missing %s (got %v)", want, got)
		}
	}
	if got["CVE-2024-0002"] {
		t.Errorf("ParseExisting set must not contain CVE-2024-0002")
	}
}

// -----------------------------------------------------------------------------
// Golden
// -----------------------------------------------------------------------------

func TestBuildIssues_Golden(t *testing.T) {
	grafana := mustParseTrivy(t, "trivy-grafana.json")
	valkey := mustParseTrivy(t, "trivy-valkey.json")

	epss, err := ParseEPSS(mustRead(t, "epss.json"))
	if err != nil {
		t.Fatalf("ParseEPSS: %v", err)
	}
	kev, err := ParseKEV(mustRead(t, "kev.json"))
	if err != nil {
		t.Fatalf("ParseKEV: %v", err)
	}
	existing, err := ParseExisting(mustRead(t, "existing.json"))
	if err != nil {
		t.Fatalf("ParseExisting: %v", err)
	}

	got := BuildIssues(Inputs{
		Aperture: defaultAperture,
		Reports:  []TrivyReport{grafana, valkey},
		EPSS:     epss,
		KEV:      kev,
		Existing: existing,
	})

	type summary struct {
		CVE      string
		Severity string
		Title    string
		Labels   []string
		Images   []string
	}
	sums := make([]summary, 0, len(got))
	for _, i := range got {
		sums = append(sums, summary{
			CVE:      i.CVE,
			Severity: i.Severity,
			Title:    i.Title,
			Labels:   i.Labels,
			Images:   i.Images,
		})
	}

	want := []summary{
		{
			CVE:      "CVE-2024-0003",
			Severity: "CRITICAL",
			Title:    "CVE-2024-0003: CRITICAL in valkey",
			Labels:   []string{"security", "cve", "severity:critical"},
			Images:   []string{valkeyRef},
		},
		{
			CVE:      "CVE-2024-0001",
			Severity: "CRITICAL",
			Title:    "CVE-2024-0001: CRITICAL in grafana, valkey",
			Labels:   []string{"security", "cve", "severity:critical"},
			Images:   []string{grafanaRef, valkeyRef},
		},
		{
			CVE:      "CVE-2024-0002",
			Severity: "HIGH",
			Title:    "CVE-2024-0002: HIGH in grafana",
			Labels:   []string{"security", "cve", "severity:high"},
			Images:   []string{grafanaRef},
		},
	}

	if !reflect.DeepEqual(sums, want) {
		t.Errorf("golden summary mismatch\n got: %#v\nwant: %#v", sums, want)
	}

	// Body is not golden-matched (too brittle) — only the stable marker is.
	for _, i := range got {
		marker := fmt.Sprintf("<!-- rescan-cve: %s -->", i.CVE)
		if !strings.Contains(i.Body, marker) {
			t.Errorf("issue %s body missing marker %q\n---body---\n%s", i.CVE, marker, i.Body)
		}
	}
}

func mustRead(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatalf("read %s: %v", name, err)
	}
	return b
}

func mustParseTrivy(t *testing.T, name string) TrivyReport {
	t.Helper()
	r, err := ParseTrivy(mustRead(t, name))
	if err != nil {
		t.Fatalf("ParseTrivy %s: %v", name, err)
	}
	return r
}

// The decision aperture is declared in catalogue-policy.yaml (Req 6.49) and
// handed in; the reporter never hard-codes CRITICAL and HIGH (task 10.1).
var defaultAperture = []string{"CRITICAL", "HIGH"}

func TestAggregate_WiderApertureKeepsMedium(t *testing.T) {
	reports := []TrivyReport{
		rep(grafanaRef,
			vuln("CVE-2024-1111", "libcrypto3", "3.1.4-r5", "3.1.4-r6", "HIGH", "keep", "https://x/1111"),
			vuln("CVE-2024-5000", "zlib", "1.3-r0", "1.3-r1", "MEDIUM", "a fork keeps me", "https://x/5000"),
			vuln("CVE-2024-6000", "musl", "1.2-r0", "1.2-r1", "LOW", "still dropped", "https://x/6000"),
		),
	}
	got := Aggregate(reports, []string{"CRITICAL", "HIGH", "MEDIUM"})
	cves := findingCVEs(got)
	if len(got) != 2 || cves[0] != "CVE-2024-1111" || cves[1] != "CVE-2024-5000" {
		t.Fatalf("wider aperture: want HIGH then MEDIUM, LOW dropped; got %v", cves)
	}
	if got[1].Severity != "MEDIUM" {
		t.Errorf("MEDIUM finding severity = %q, want MEDIUM", got[1].Severity)
	}
}

func TestBuildIssues_LabelsFollowTheAperture(t *testing.T) {
	in := Inputs{
		Aperture: []string{"CRITICAL", "HIGH", "MEDIUM"},
		Reports: []TrivyReport{rep(grafanaRef,
			vuln("CVE-2024-7000", "zlib", "1.3-r0", "1.3-r1", "MEDIUM", "m", "https://x/7000"))},
		EPSS: map[string]EPSSScore{}, KEV: map[string]bool{}, Existing: map[string]bool{},
	}
	issues := BuildIssues(in)
	if len(issues) != 1 {
		t.Fatalf("want 1 issue, got %d", len(issues))
	}
	want := "severity:medium"
	found := false
	for _, l := range issues[0].Labels {
		if l == want {
			found = true
		}
	}
	if !found {
		t.Errorf("labels %v lack %q", issues[0].Labels, want)
	}
}

// F26: a KEV file that parses but holds no list must not read as "nothing is
// KEV-listed". ParseKEV refuses the catalogue unless 'vulnerabilities' is a
// non-empty list and the feed's 'count' equals its length.
func TestParseKEV_RefusesACatalogueWithoutAConsistentList(t *testing.T) {
	refused := []struct {
		name string
		data string
	}{
		{"empty object", `{}`},
		{"error body", `{"message":"rate limited"}`},
		{"empty list with count 0", `{"count":0,"vulnerabilities":[]}`},
		{"list of 2 with count 3", `{"count":3,"vulnerabilities":[{"cveID":"CVE-2024-0003"},{"cveID":"CVE-2024-1234"}]}`},
		{"list without a count field", `{"vulnerabilities":[{"cveID":"CVE-2024-0003"},{"cveID":"CVE-2024-1234"}]}`},
	}
	for _, tc := range refused {
		if got, err := ParseKEV([]byte(tc.data)); err == nil {
			t.Errorf("%s: ParseKEV(%s) = %v, nil; want an error", tc.name, tc.data, got)
		}
	}

	got, err := ParseKEV([]byte(`{"count":2,"vulnerabilities":[{"cveID":"CVE-2024-0003"},{"cveID":"CVE-2024-1234"}]}`))
	if err != nil {
		t.Fatalf("list of 2 with count 2: ParseKEV error: %v", err)
	}
	if len(got) != 2 || !got["CVE-2024-0003"] || !got["CVE-2024-1234"] {
		t.Errorf("list of 2 with count 2: got %v, want both ids", got)
	}

	// The repository's own KEV files pass the rule.
	for _, path := range []string{
		filepath.Join("testdata", "kev.json"),
		filepath.Join("..", "drills", "kev-synthetic.json"),
	} {
		data, err := os.ReadFile(path)
		if err != nil {
			t.Fatalf("read %s: %v", path, err)
		}
		set, err := ParseKEV(data)
		if err != nil {
			t.Errorf("%s: ParseKEV error: %v", path, err)
		}
		if len(set) == 0 {
			t.Errorf("%s: ParseKEV returned no ids", path)
		}
	}
}

// F18: EPSS scores CVE ids only. A finding without a CVE id (a GHSA advisory,
// for example) says so in its EPSS cell; a CVE id without a score in a
// successful lookup keeps the plain "n/a".
func TestBuildIssues_EPSSCellNamesAFindingWithoutACVEId(t *testing.T) {
	const ghsa = "GHSA-2c4m-59x9-fr2g"
	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef,
				vuln(ghsa, "github.com/example/mod", "1.0.0", "1.0.1", "HIGH", "advisory without a CVE id", "https://x/ghsa"),
				vuln("CVE-2024-0002", "libxml2", "2.11.5-r0", "", "HIGH", "no score yet", "https://x/2"),
			),
		},
		EPSS:     map[string]EPSSScore{}, // a successful lookup that scored neither id
		KEV:      map[string]bool{},
		Existing: map[string]bool{},
	}

	got := BuildIssues(in)

	noCVE, ok := findIssue(got, ghsa)
	if !ok {
		t.Fatalf("expected issue for %s, got %v", ghsa, issueCVEs(got))
	}
	if want := "| EPSS | n/a (no CVE id; EPSS scores CVEs only) |\n"; !strings.Contains(noCVE.Body, want) {
		t.Errorf("%s body lacks the EPSS row %q\n---body---\n%s", ghsa, want, noCVE.Body)
	}

	noScore, ok := findIssue(got, "CVE-2024-0002")
	if !ok {
		t.Fatalf("expected issue for CVE-2024-0002, got %v", issueCVEs(got))
	}
	if want := "| EPSS | n/a |\n"; !strings.Contains(noScore.Body, want) {
		t.Errorf("CVE-2024-0002 body lacks the EPSS row %q\n---body---\n%s", want, noScore.Body)
	}
}

// F18: a failed EPSS lookup is not "no score". When the lookup failed, the
// EPSS cell of a CVE finding names the failure and its day, so a later run can
// fill it in; a finding without a CVE id keeps its own wording, since no lookup
// would have scored it. With no failure recorded the CVE cell is as before.
func TestBuildIssues_EPSSCellNamesAFailedLookupAndItsDay(t *testing.T) {
	const ghsa = "GHSA-2c4m-59x9-fr2g"
	inputs := func(failedOn string) Inputs {
		return Inputs{
			Aperture: defaultAperture,
			Reports: []TrivyReport{
				rep(grafanaRef,
					vuln(ghsa, "github.com/example/mod", "1.0.0", "1.0.1", "HIGH", "advisory without a CVE id", "https://x/ghsa"),
					vuln("CVE-2024-0002", "libxml2", "2.11.5-r0", "", "HIGH", "lookup failed", "https://x/2"),
				),
			},
			EPSS:         map[string]EPSSScore{}, // a failed lookup scores nothing
			EPSSFailedOn: failedOn,
			KEV:          map[string]bool{},
			Existing:     map[string]bool{},
		}
	}
	epssRow := func(is []Issue, id string) string {
		t.Helper()
		iss, ok := findIssue(is, id)
		if !ok {
			t.Fatalf("expected issue for %s, got %v", id, issueCVEs(is))
		}
		for _, line := range strings.Split(iss.Body, "\n") {
			if strings.HasPrefix(line, "| EPSS |") {
				return line
			}
		}
		t.Fatalf("%s body has no EPSS row\n---body---\n%s", id, iss.Body)
		return ""
	}

	failed := BuildIssues(inputs("2026-12-01"))
	if got, want := epssRow(failed, "CVE-2024-0002"), "| EPSS | unavailable (lookup failed on 2026-12-01) |"; got != want {
		t.Errorf("failed lookup, CVE-2024-0002: EPSS row = %q, want %q", got, want)
	}
	if got, want := epssRow(failed, ghsa), "| EPSS | n/a (no CVE id; EPSS scores CVEs only) |"; got != want {
		t.Errorf("failed lookup, %s: EPSS row = %q, want %q", ghsa, got, want)
	}

	answered := BuildIssues(inputs(""))
	if got, want := epssRow(answered, "CVE-2024-0002"), "| EPSS | n/a |"; got != want {
		t.Errorf("answered lookup, CVE-2024-0002: EPSS row = %q, want %q", got, want)
	}
}

// F19: the KEV row of an issue carries the day the catalogue listed the id.
// ParseKEVDates reads cve id to dateAdded under the same shape rule as
// ParseKEV; a listed id reads "yes (listed <dateAdded>)", a listed entry
// without a dateAdded reads "yes", and an unlisted id reads "no".
func TestBuildIssues_KEVCellNamesTheDayTheIdWasListed(t *testing.T) {
	const catalogue = `{"count":2,"vulnerabilities":[{"cveID":"CVE-2024-0001","dateAdded":"2026-10-01"},{"cveID":"CVE-2024-0002"}]}`

	dates, err := ParseKEVDates([]byte(catalogue))
	if err != nil {
		t.Fatalf("ParseKEVDates error: %v", err)
	}
	if want := map[string]string{"CVE-2024-0001": "2026-10-01", "CVE-2024-0002": ""}; !reflect.DeepEqual(dates, want) {
		t.Errorf("ParseKEVDates = %v, want %v", dates, want)
	}
	if got, err := ParseKEVDates([]byte(`{}`)); err == nil {
		t.Errorf("ParseKEVDates({}) = %v, nil; want an error", got)
	}

	in := Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef,
				vuln("CVE-2024-0001", "openssl", "3.1.4-r0", "3.1.4-r1", "HIGH", "listed with a date", "https://x/1"),
				vuln("CVE-2024-0002", "libxml2", "2.11.5-r0", "", "HIGH", "listed without a date", "https://x/2"),
				vuln("CVE-2024-0003", "zlib", "1.3-r0", "", "HIGH", "not listed", "https://x/3"),
			),
		},
		EPSS:      map[string]EPSSScore{},
		KEV:       map[string]bool{"CVE-2024-0001": true, "CVE-2024-0002": true},
		KEVListed: map[string]string{"CVE-2024-0001": "2026-10-01", "CVE-2024-0002": ""},
		Existing:  map[string]bool{},
	}
	kevRow := func(is []Issue, id string) string {
		t.Helper()
		iss, ok := findIssue(is, id)
		if !ok {
			t.Fatalf("expected issue for %s, got %v", id, issueCVEs(is))
		}
		for _, line := range strings.Split(iss.Body, "\n") {
			if strings.HasPrefix(line, "| CISA KEV |") {
				return line
			}
		}
		t.Fatalf("%s body has no CISA KEV row\n---body---\n%s", id, iss.Body)
		return ""
	}

	got := BuildIssues(in)
	for _, tc := range []struct{ id, want string }{
		{"CVE-2024-0001", "| CISA KEV | yes (listed 2026-10-01) |"},
		{"CVE-2024-0002", "| CISA KEV | yes |"},
		{"CVE-2024-0003", "| CISA KEV | no |"},
	} {
		if row := kevRow(got, tc.id); row != tc.want {
			t.Errorf("%s: KEV row = %q, want %q", tc.id, row, tc.want)
		}
	}
}

// F18, F19: a filed issue's EPSS and KEV cells are fixed at filing, so a later
// run edits them in place. RefreshIssueBody rewrites the CISA KEV row to the
// cell today's inputs give for the id, whatever it said, and the EPSS row only
// when its cell starts with "unavailable" and today's lookup answered: to the
// score, or to "n/a" when the lookup has no score for the id. A scored or n/a
// EPSS cell is never touched, an unavailable cell keeps its old day while the
// lookup still fails, every other byte of the body stays, and changed is true
// only when the text differs.
func TestRefreshIssueBody_RewritesTheEPSSAndKEVRowsInPlace(t *testing.T) {
	const id = "CVE-2024-0001"
	// filed is the body BuildIssues gave the issue on the day it was filed.
	filed := func(epss map[string]EPSSScore, failedOn string, kev map[string]bool, listed map[string]string) string {
		t.Helper()
		is := BuildIssues(Inputs{
			Aperture: defaultAperture,
			Reports: []TrivyReport{
				rep(grafanaRef, vuln(id, "openssl", "3.1.4-r0", "3.1.4-r1", "HIGH", "a filed finding", "https://x/1")),
			},
			EPSS:         epss,
			EPSSFailedOn: failedOn,
			KEV:          kev,
			KEVListed:    listed,
			Existing:     map[string]bool{},
		})
		iss, ok := findIssue(is, id)
		if !ok {
			t.Fatalf("expected issue for %s, got %v", id, issueCVEs(is))
		}
		return iss.Body
	}
	// swap is body with the one row old replaced by the row new; every other
	// byte is the input's, which is what "edited in place" means.
	swap := func(body, old, new string) string {
		t.Helper()
		if strings.Count(body, old+"\n") != 1 {
			t.Fatalf("fixture: body does not hold the row %q exactly once\n---body---\n%s", old, body)
		}
		return strings.Replace(body, old+"\n", new+"\n", 1)
	}

	none := map[string]EPSSScore{}
	scored := map[string]EPSSScore{id: {Score: 0.1234, Percentile: 0.5}}
	rescored := map[string]EPSSScore{id: {Score: 0.9, Percentile: 0.99}}
	notListed, noDates := map[string]bool{}, map[string]string{}
	isListed, listedOn := map[string]bool{id: true}, map[string]string{id: "2026-10-01"}

	const (
		unavailableRow = "| EPSS | unavailable (lookup failed on 2026-11-29) |"
		scoredRow      = "| EPSS | 0.1234 (50.0 pct) |"
		kevNoRow       = "| CISA KEV | no |"
		kevOldYesRow   = "| CISA KEV | yes |"
		kevListedRow   = "| CISA KEV | yes (listed 2026-10-01) |"
	)
	unavailable := filed(none, "2026-11-29", notListed, noDates)
	withScore := filed(scored, "", notListed, noDates)
	// an issue filed before the listing day was shown, edited by hand since
	oldWording := "## " + id + " \u2014 HIGH\n\n| Field | Value |\n|---|---|\n| Severity | HIGH |\n" +
		scoredRow + "\n" + kevOldYesRow + "\n| Affected images | " + grafanaRef + " |\n\nA note the owner added: | EPSS | and | CISA KEV | are checked daily.\n"
	upToDate := filed(scored, "", isListed, listedOn)
	const noTable = "Closed by hand, the table was removed.\n\nEPSS unavailable, CISA KEV no.\n"

	for _, tc := range []struct {
		name        string
		body        string
		in          Inputs
		want        string
		wantChanged bool
	}{
		{
			name:        "1 unavailable EPSS cell, today's lookup scores the id",
			body:        unavailable,
			in:          Inputs{EPSS: scored, EPSSAsked: map[string]bool{id: true}, KEV: notListed, KEVListed: noDates},
			want:        swap(unavailable, unavailableRow, scoredRow),
			wantChanged: true,
		},
		{
			name:        "2 unavailable EPSS cell, today's lookup answered without the id",
			body:        unavailable,
			in:          Inputs{EPSS: none, EPSSAsked: map[string]bool{id: true}, KEV: notListed, KEVListed: noDates},
			want:        swap(unavailable, unavailableRow, "| EPSS | n/a |"),
			wantChanged: true,
		},
		{
			name: "3 unavailable EPSS cell, today's lookup failed too",
			body: unavailable,
			in:   Inputs{EPSS: none, EPSSFailedOn: "2026-11-30", EPSSAsked: map[string]bool{id: true}, KEV: notListed, KEVListed: noDates},
			want: unavailable,
		},
		{
			name: "4 scored EPSS cell, a different score today",
			body: withScore,
			in:   Inputs{EPSS: rescored, KEV: notListed, KEVListed: noDates},
			want: withScore,
		},
		{
			name:        "5 KEV no, listed today with its day",
			body:        withScore,
			in:          Inputs{EPSS: scored, KEV: isListed, KEVListed: listedOn},
			want:        swap(withScore, kevNoRow, kevListedRow),
			wantChanged: true,
		},
		{
			name:        "6 KEV yes in the old wording, listed with its day",
			body:        oldWording,
			in:          Inputs{EPSS: scored, KEV: isListed, KEVListed: listedOn},
			want:        swap(oldWording, kevOldYesRow, kevListedRow),
			wantChanged: true,
		},
		{
			name: "7 nothing differs",
			body: upToDate,
			in:   Inputs{EPSS: scored, KEV: isListed, KEVListed: listedOn},
			want: upToDate,
		},
		{
			name: "8 a body without the table",
			body: noTable,
			in:   Inputs{EPSS: scored, KEV: isListed, KEVListed: listedOn},
			want: noTable,
		},
	} {
		got, changed := RefreshIssueBody(tc.body, id, tc.in)
		if got != tc.want {
			t.Errorf("%s: body differs from the wanted one\n---got---\n%s\n---want---\n%s", tc.name, got, tc.want)
		}
		if changed != tc.wantChanged {
			t.Errorf("%s: changed = %v, want %v", tc.name, changed, tc.wantChanged)
		}
	}
}

// Review H1: the EPSS lookup asks only for today's CVE ids. An open issue
// whose id was not asked today (its scan failed, or its finding is absent
// while the issue stays open) has no answer in today's lookup, so its
// "unavailable" cell stays. The cell is rewritten only when the lookup
// answered and in.EPSSAsked holds the id: to the score when in.EPSS has one,
// else to "n/a".
func TestRefreshIssueBody_KeepsAnUnavailableEPSSCellOfAnIdTheLookupDidNotAsk(t *testing.T) {
	const id = "CVE-2024-0001"
	const unavailableRow = "| EPSS | unavailable (lookup failed on 2026-11-29) |"
	notListed, noDates := map[string]bool{}, map[string]string{}
	is := BuildIssues(Inputs{
		Aperture: defaultAperture,
		Reports: []TrivyReport{
			rep(grafanaRef, vuln(id, "openssl", "3.1.4-r0", "3.1.4-r1", "HIGH", "a filed finding", "https://x/1")),
		},
		EPSS:         map[string]EPSSScore{},
		EPSSFailedOn: "2026-11-29",
		KEV:          notListed,
		KEVListed:    noDates,
		Existing:     map[string]bool{},
	})
	iss, ok := findIssue(is, id)
	if !ok {
		t.Fatalf("expected issue for %s, got %v", id, issueCVEs(is))
	}
	unavailable := iss.Body
	if strings.Count(unavailable, unavailableRow+"\n") != 1 {
		t.Fatalf("fixture: body does not hold the row %q exactly once\n---body---\n%s", unavailableRow, unavailable)
	}
	withRow := func(row string) string {
		return strings.Replace(unavailable, unavailableRow+"\n", row+"\n", 1)
	}

	none := map[string]EPSSScore{}
	scored := map[string]EPSSScore{id: {Score: 0.1234, Percentile: 0.5}}
	otherAsked := map[string]bool{"CVE-2024-0002": true}
	asked := map[string]bool{id: true}

	for _, tc := range []struct {
		name        string
		in          Inputs
		want        string
		wantChanged bool
	}{
		{
			name: "1a lookup answered, nothing recorded as asked",
			in:   Inputs{EPSS: none, KEV: notListed, KEVListed: noDates},
			want: unavailable,
		},
		{
			name: "1b lookup answered, it asked for another id only",
			in:   Inputs{EPSS: none, EPSSAsked: otherAsked, KEV: notListed, KEVListed: noDates},
			want: unavailable,
		},
		{
			name:        "2 lookup asked for the id and scored it",
			in:          Inputs{EPSS: scored, EPSSAsked: asked, KEV: notListed, KEVListed: noDates},
			want:        withRow("| EPSS | 0.1234 (50.0 pct) |"),
			wantChanged: true,
		},
		{
			name:        "3 lookup asked for the id and has no score for it",
			in:          Inputs{EPSS: none, EPSSAsked: asked, KEV: notListed, KEVListed: noDates},
			want:        withRow("| EPSS | n/a |"),
			wantChanged: true,
		},
	} {
		got, changed := RefreshIssueBody(unavailable, id, tc.in)
		if got != tc.want {
			t.Errorf("%s: body differs from the wanted one\n---got---\n%s\n---want---\n%s", tc.name, got, tc.want)
		}
		if changed != tc.wantChanged {
			t.Errorf("%s: changed = %v, want %v", tc.name, changed, tc.wantChanged)
		}
	}
}

// Mutation review pins (requirements check, cluster 3.6) on how
// RefreshIssueBody finds the two rows. A row is a whole line: it starts with
// the row's first cell and ends with the table's closing " |". A carriage
// return before the line feed is not part of the row and stays where it was,
// so a body with CRLF line endings is edited like any other and keeps every
// line ending. A line that only holds a row's text after other text (a
// blockquote, a sentence quoting the row) is not a row, and neither is a line
// that starts like a row but does not end with " |". Every case runs with
// inputs that would rewrite both rows: the lookup answered, asked for the id
// and scored it, and the catalogue lists the id with its day.
func TestRefreshIssueBody_RewritesOnlyWholeRowsAndKeepsEveryLineEnding(t *testing.T) {
	const id = "CVE-2024-0001"
	const (
		unavailableRow = "| EPSS | unavailable (lookup failed on 2026-11-29) |"
		scoredRow      = "| EPSS | 0.1234 (50.0 pct) |"
		kevNoRow       = "| CISA KEV | no |"
		kevListedRow   = "| CISA KEV | yes (listed 2026-10-01) |"
		tail           = "### Triage\n\n- [ ] Assess.\n"
	)
	// table is a filed body down to the end of its table, with the two rows given.
	table := func(epssRow, kevRow string) string {
		return "## " + id + " \u2014 HIGH\n\n<!-- rescan-cve: " + id + " -->\n\n" +
			"| Field | Value |\n|---|---|\n| Severity | HIGH |\n" +
			epssRow + "\n" + kevRow + "\n| Affected images | " + grafanaRef + " |\n\n"
	}
	crlf := func(s string) string { return strings.ReplaceAll(s, "\n", "\r\n") }
	in := Inputs{
		EPSS:      map[string]EPSSScore{id: {Score: 0.1234, Percentile: 0.5}},
		EPSSAsked: map[string]bool{id: true},
		KEV:       map[string]bool{id: true},
		KEVListed: map[string]string{id: "2026-10-01"},
	}
	kevQuotes := "> " + kevNoRow + "\n\nThe row read: " + kevNoRow + "\n"
	epssQuotes := "> " + unavailableRow + "\n\nThe row read: " + unavailableRow + "\n"
	epssTrailingText := table(unavailableRow+" checked by hand", kevListedRow) + tail
	epssNoClosingBar := table(strings.TrimSuffix(unavailableRow, " |"), kevListedRow) + tail
	kevTrailingText := table(scoredRow, kevNoRow+" checked by hand") + tail

	for _, tc := range []struct {
		name        string
		body        string
		want        string
		wantChanged bool
	}{
		{
			name:        "1a CRLF line endings: both rows rewritten, every line ending kept",
			body:        crlf(table(unavailableRow, kevNoRow) + tail),
			want:        crlf(table(scoredRow, kevListedRow) + tail),
			wantChanged: true,
		},
		{
			name:        "1b only the EPSS row ends with CRLF: both rows rewritten, each keeps its own line ending",
			body:        table(unavailableRow+"\r", kevNoRow) + tail,
			want:        table(scoredRow+"\r", kevListedRow) + tail,
			wantChanged: true,
		},
		{
			name:        "2a lines that hold the KEV row after other text: only the row itself is rewritten",
			body:        table(unavailableRow, kevNoRow) + kevQuotes,
			want:        table(scoredRow, kevListedRow) + kevQuotes,
			wantChanged: true,
		},
		{
			name:        "2b lines that hold the unavailable EPSS row after other text: only the row itself is rewritten",
			body:        table(unavailableRow, kevNoRow) + epssQuotes,
			want:        table(scoredRow, kevListedRow) + epssQuotes,
			wantChanged: true,
		},
		{
			name: "3a a line that starts like the unavailable EPSS row and goes on after the closing bar",
			body: epssTrailingText,
			want: epssTrailingText,
		},
		{
			name: "3b a line that starts like the unavailable EPSS row and has no closing bar",
			body: epssNoClosingBar,
			want: epssNoClosingBar,
		},
		{
			name: "3c a line that starts like the KEV row and goes on after the closing bar",
			body: kevTrailingText,
			want: kevTrailingText,
		},
	} {
		got, changed := RefreshIssueBody(tc.body, id, in)
		if got != tc.want {
			t.Errorf("%s: body differs from the wanted one\n---got---\n%q\n---want---\n%q", tc.name, got, tc.want)
		}
		if changed != tc.wantChanged {
			t.Errorf("%s: changed = %v, want %v", tc.name, changed, tc.wantChanged)
		}
	}
}

// Mutation review pin (requirements check, cluster 3.6) on the shape rule of
// F26: the feed's 'count' must equal the length of the list, so a count below
// it is refused like a count above it, by ParseKEV and by ParseKEVDates.
func TestParseKEV_RefusesACountBelowTheLengthOfTheList(t *testing.T) {
	const data = `{"count":1,"vulnerabilities":[{"cveID":"CVE-2024-0003","dateAdded":"2026-10-01"},{"cveID":"CVE-2024-1234","dateAdded":"2026-10-02"}]}`
	if got, err := ParseKEV([]byte(data)); err == nil {
		t.Errorf("list of 2 with count 1: ParseKEV = %v, nil; want an error", got)
	}
	if got, err := ParseKEVDates([]byte(data)); err == nil {
		t.Errorf("list of 2 with count 1: ParseKEVDates = %v, nil; want an error", got)
	}
}

// Second review L-B (requirements check, cluster 3.6): an EPSS answer that
// parses but holds no data list ({} or an error body) must not read as "the
// lookup answered, no scores", which would turn an unavailable cell into n/a.
// ParseEPSS refuses the answer unless it is an object whose 'data' is a list;
// an empty list is a valid answer and gives an empty map.
func TestParseEPSS_RefusesAnAnswerWithoutADataList(t *testing.T) {
	for _, tc := range []struct {
		name string
		data string
	}{
		{"empty object", `{}`},
		{"error body", `{"message":"x"}`},
		{"data that is not a list", `{"data":"x"}`},
	} {
		if got, err := ParseEPSS([]byte(tc.data)); err == nil {
			t.Errorf("%s: ParseEPSS(%s) = %v, nil; want an error", tc.name, tc.data, got)
		}
	}

	got, err := ParseEPSS([]byte(`{"data":[]}`))
	if err != nil {
		t.Fatalf("empty data list: ParseEPSS error: %v", err)
	}
	if got == nil || len(got) != 0 {
		t.Errorf("empty data list: got %#v, want an empty map", got)
	}
}
