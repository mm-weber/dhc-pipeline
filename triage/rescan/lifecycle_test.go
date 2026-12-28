package rescan

import (
	"encoding/json"
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"
	"unicode/utf8"
)

// ---- builders for the lifecycle tests ----

const (
	cmRepo     = "ghcr.io/mm-weber/dhc/cert-manager-controller"
	cmIdx      = "sha256:e613128f45259adc0e192367fce5a76c2a39a704b33fe745332f21c6e6775707"
	cmAmd      = "sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa"
	grafanaAmd = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
	valkeyAmd  = "sha256:7df46601ea372c1f16f65821915dabfacbab547fc759794e5b700828e5ee6524"
)

func issueBody(id string, images []string, pkgs ...string) string {
	var b strings.Builder
	b.WriteString("## " + id + " — HIGH\n\n<!-- rescan-cve: " + id + " -->\n\n| Field | Value |\n|---|---|\n")
	b.WriteString("| Affected images | " + strings.Join(images, ", ") + " |\n\n### Package(s)\n\n")
	for _, p := range pkgs {
		b.WriteString("- " + p + "\n")
	}
	b.WriteString("\n### Details\n")
	return b.String()
}

// cutBody is issueBody with the second row of a cut list, left being its cell.
func cutBody(id string, images []string, left string, pkgs ...string) string {
	return strings.Replace(issueBody(id, images, pkgs...), " |\n\n### Package(s)",
		" |\n| Images left out | "+left+" |\n\n### Package(s)", 1)
}

// The packages of the cut list issues: stdlib is fixed in every SBOM that
// carries it, the other package is in none.
var (
	std  = []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}
	gone = []Package{{Name: "github.com/gone/pkg", Installed: "v1.0.0"}}
)

// report builds one platform manifest's report: reported (uncovered) findings,
// and suppressed ones as (id, status, source, statement) quadruples.
func manifestReport(repo, manifest string, reported []TrivyVuln, suppressed ...[4]string) TrivyReport {
	mods := []TrivyModified{}
	for _, s := range suppressed {
		mods = append(mods, TrivyModified{Type: "vulnerability", Status: s[1], Source: s[2], Statement: s[3],
			Finding: TrivyVuln{VulnerabilityID: s[0], PkgName: "stdlib", InstalledVersion: "v1.26.4", Severity: "HIGH"}})
	}
	return TrivyReport{CreatedAt: "2026-09-05T06:20:00Z", ArtifactName: repo + "@" + manifest, Trivy: TrivyVersion{Version: "0.72.0"},
		Results: []TrivyResult{{Target: "bin", Vulnerabilities: reported, ExperimentalModifiedFindings: mods}}}
}
func exception(id string) [4]string {
	return [4]string{id, "ignored", "triage/accepted-risk/grafana.yaml", "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+"}
}
func vexed(id, status string) [4]string {
	return [4]string{id, status, "rescan-out/vex/grafana__837727c/grafana.openvex.json", "Commit ancestry against the pinned source"}
}

// comp writes a component as syft does: Go's "go" prefix is not part of the
// version in the package URL.
func comp(name, version string) SBOMComponent {
	return SBOMComponent{Type: "library", Name: name, Version: version, PURL: "pkg:golang/" + name + "@" + strings.TrimPrefix(version, "go")}
}

func baseLifecycle() LifecycleInputs {
	grafana := SupportedDigest{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"},
		Reports: []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil)}}
	cm := SupportedDigest{Repository: cmRepo, Digest: cmIdx, Tags: []string{"1.21.1-alpine3.23"},
		Reports: []TrivyReport{manifestReport(cmRepo, cmAmd, nil)}}
	return LifecycleInputs{
		Aperture: []string{"CRITICAL", "HIGH"},
		Digests:  []SupportedDigest{grafana, cm},
		SBOMs: map[string][]SBOMComponent{
			grafanaAmd: {comp("stdlib", "go1.26.4"), comp("google.golang.org/grpc", "v1.82.1"), comp("google.golang.org/grpc", "v1.83.1")},
			cmAmd:      {comp("stdlib", "go1.27.0"), comp("golang.org/x/crypto", "v0.54.0")},
		},
		Scanner:    Scanner{Version: "0.72.0", DBUpdatedAt: "2026-09-04T13:08:55Z"},
		VEXSources: map[string][]string{"CVE-2026-21728": {"triage/vex/CVE-2026-21728.openvex.json"}},

		EvidenceLines: 100, // more than any small case has, so a comment shows every line
	}
}

func closeFor(t *testing.T, a LifecycleActions, number int) CloseAction {
	t.Helper()
	for _, c := range a.Close {
		if c.Number == number {
			return c
		}
	}
	t.Fatalf("no close for #%d in %+v (kept: %+v)", number, a.Close, a.Kept)
	return CloseAction{}
}

// -----------------------------------------------------------------------------
// the issue template is our own, so it is read back exactly
// -----------------------------------------------------------------------------

func TestParseCVEIssue(t *testing.T) {
	body := issueBody("CVE-2026-27145", []string{"ghcr.io/mm-weber/dhc/grafana:13-alpine3.23"},
		"`stdlib` v1.26.3 → fixed in 1.25.11, 1.26.4", "`libssl3` 3.5.7-r1 → no fix available")
	is, ok := ParseCVEIssue(22, "OPEN", []string{"cve", "security"}, body)
	if !ok || is.Number != 22 || is.ID != "CVE-2026-27145" || is.State != "open" {
		t.Fatalf("parse: %v %+v", ok, is)
	}
	want := []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.25.11, 1.26.4"}, {Name: "libssl3", Installed: "3.5.7-r1"}}
	if !reflect.DeepEqual(is.Packages, want) || !reflect.DeepEqual(is.Images, []string{"ghcr.io/mm-weber/dhc/grafana:13-alpine3.23"}) {
		t.Errorf("packages/images: %+v", is)
	}
	if _, ok := ParseCVEIssue(1, "OPEN", nil, "no marker here"); ok {
		t.Errorf("an issue without the marker is not ours")
	}
}

// The second row says how many repositories the first one left out when the
// issue was filed, and of how many (FR-4). No second row, or one that is not
// our two numbers, is a whole list.
func TestParseCVEIssue_ReadsHowManyImagesWereLeftOut(t *testing.T) {
	const id = "CVE-2026-00080"
	const pkg = "`stdlib` v1.26.3 → fixed in 1.26.4"

	for _, tc := range []struct {
		name              string
		body              string
		leftOut, affected int
		images            []string
	}{
		{"one of two left out", cutBody(id, []string{grafanaRepo}, "1 of 2", pkg), 1, 2, []string{grafanaRepo}},
		{"all left out", cutBody(id, nil, "3 of 3", pkg), 3, 3, nil},
		{"no second row", issueBody(id, []string{grafanaRepo}), 0, 0, []string{grafanaRepo}},
		{"not two numbers", cutBody(id, []string{grafanaRepo}, "some of them", pkg), 0, 0, []string{grafanaRepo}},
	} {
		is, ok := ParseCVEIssue(80, "OPEN", nil, tc.body)
		if !ok {
			t.Fatalf("%s: the issue is ours", tc.name)
		}
		if is.LeftOut != tc.leftOut || is.Affected != tc.affected {
			t.Errorf("%s: LeftOut, Affected = %d, %d, want %d, %d", tc.name, is.LeftOut, is.Affected, tc.leftOut, tc.affected)
		}
		if !slices.Equal(is.Images, tc.images) {
			t.Errorf("%s: Images = %v, want %v", tc.name, is.Images, tc.images)
		}
		// The body with no second row carries no package line.
		if tc.name != "no second row" && len(is.Packages) != 1 {
			t.Errorf("%s: %d packages, want 1: %+v", tc.name, len(is.Packages), is.Packages)
		}
	}
}

// -----------------------------------------------------------------------------
// Req 6.52, 6.56: absent everywhere, graded by the attested SBOMs
// -----------------------------------------------------------------------------

func TestLifecycle_AbsentEverywhere_FixedWhenThePackageBumped(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open", Images: []string{grafanaRepo + ":13-alpine3.23"},
		Packages: []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}}}
	a := decide(in)
	c := closeFor(t, a, 22)
	if c.Label != "resolved:fixed" {
		t.Errorf("stdlib v1.26.3 recorded, go1.26.4 and go1.27.0 in every supported SBOM carrying it: fixed; got %+v", c)
	}
	for _, want := range []string{"Req 6.52", "trivy 0.72.0", "2026-09-04T13:08:55Z", grafanaIdx[:19], cmIdx[:19], "`stdlib`", "v1.26.3", "go1.26.4", "resolved:fixed"} {
		if !strings.Contains(c.Comment, want) {
			t.Errorf("comment lacks %q:\n%s", want, c.Comment)
		}
	}
	if strings.Contains(strings.ToLower(c.Comment), "decid") && !strings.Contains(c.Comment, "not a decision") {
		t.Errorf("the comment must not read as a triage decision (Req 6.54):\n%s", c.Comment)
	}
}

func TestLifecycle_GradeReadsOnlyTheIssuesImages_NoSupportedDigest(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{{Number: 50, ID: "CVE-2026-50001", State: "open",
		Images:   []string{"ghcr.io/mm-weber/dhc/drill-app@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
		Packages: []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}}}
	a := decide(in)
	c := closeFor(t, a, 50)
	if c.Label != "resolved:absent" {
		t.Errorf("the issue names drill-app only, which holds no supported digest today, so the stdlib bumps in grafana's and cert-manager's SBOMs are not its evidence: absent; got %+v", c)
	}
	for _, want := range []string{"ghcr.io/mm-weber/dhc/drill-app", "holds a supported digest today"} {
		if !strings.Contains(c.Comment, want) {
			t.Errorf("comment lacks %q:\n%s", want, c.Comment)
		}
	}
}

func TestLifecycle_GradeReadsOnlyTheIssuesImages_RemovedFromItsOwnImage(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{{Number: 51, ID: "CVE-2026-50002", State: "open", Images: []string{cmRepo + ":1.21.1-alpine3.23"},
		Packages: []Package{{Name: "google.golang.org/grpc", Installed: "v1.82.1", Fixed: "1.83.0"}}}}
	a := decide(in)
	c := closeFor(t, a, 51)
	if c.Label != "resolved:removed" {
		t.Errorf("the issue names cert-manager, whose supported SBOM lists no grpc at all today, so the package left the issue's own image: removed; got %+v", c)
	}
	if !strings.Contains(c.Comment, "in no supported manifest's SBOM now") {
		t.Errorf("comment lacks %q:\n%s", "in no supported manifest's SBOM now", c.Comment)
	}
	if strings.Contains(c.Comment, "v1.83.1") {
		t.Errorf("grafana's grpc v1.83.1 is not evidence for a cert-manager issue and must not be read:\n%s", c.Comment)
	}
}

func TestLifecycle_AbsentEverywhere_RemovedAndAbsentGrades(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{
		{Number: 30, ID: "GHSA-r277-6w6q-xmqw", State: "open", Packages: []Package{{Name: "github.com/gone/pkg", Installed: "v1.0.0"}}},
		{Number: 31, ID: "CVE-2026-00099", State: "open", Packages: []Package{{Name: "google.golang.org/grpc", Installed: "v1.82.1"}}},
		{Number: 32, ID: "CVE-2026-00098", State: "open"},
	}
	a := decide(in)
	if c := closeFor(t, a, 30); c.Label != "resolved:removed" {
		t.Errorf("the package left every supported SBOM: removed; got %+v", c)
	}
	c := closeFor(t, a, 31)
	if c.Label != "resolved:absent" || !strings.Contains(c.Comment, "v1.82.1") {
		t.Errorf("grpc v1.82.1 is still in a supported SBOM, only the scanner stopped reporting: absent, naming the version; got %+v", c)
	}
	if c := closeFor(t, a, 32); c.Label != "resolved:absent" {
		t.Errorf("no package recorded on the issue: nothing to prove a bump with, so absent; got %+v", c)
	}
}

// Req 6.72 (task 26.4): a close because the finding is absent everywhere
// carries everything examined as data, with full digests, where the comment
// shortens them. Example: #60 was filed against grafana and cert-manager and
// trivy now rates its finding MEDIUM on both grafana manifests, so its evidence
// names all three supported digests and those two reports. #22 names no image
// and no report lists its finding: those lists are empty, not null, and so are
// the tags of the untagged valkey digest.
func TestLifecycle_AnAbsentCloseCarriesWhatItExamined(t *testing.T) {
	in := baseLifecycle()
	grafanaArm := "sha256:3333333333333333333333333333333333333333333333333333333333333333"
	medium := []TrivyVuln{{VulnerabilityID: "CVE-2026-00060", PkgName: "x", Severity: "MEDIUM"}}
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, medium), manifestReport(grafanaRepo, grafanaArm, medium)}
	in.Digests = append(in.Digests, SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Reports: []TrivyReport{manifestReport(valkeyRepo, valkeyAmd, nil)}})
	in.SBOMs[grafanaArm] = []SBOMComponent{comp("stdlib", "go1.26.4")}
	in.SBOMs[valkeyAmd] = []SBOMComponent{{Name: "libssl3", Version: "3.5.7-r1", PURL: "pkg:apk/alpine/libssl3@3.5.7-r1"}}
	filed := []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"}
	in.Issues = []CVEIssue{
		{Number: 60, ID: "CVE-2026-00060", State: "open", Images: filed},
		{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}},
	}
	a := decide(in)
	got := []Evidence{closeFor(t, a, 60).Evidence, closeFor(t, a, 22).Evidence}
	got[0].SBOM, got[1].SBOM = nil, nil       // compared in the next test
	got[0].Earlier, got[1].Earlier = nil, nil // compared in TestLifecycle_ACloseCarriesTheEarlierReportsItCounted

	scanner := EvidenceScanner{Version: "0.72.0", DBUpdatedAt: "2026-09-04T13:08:55Z"}
	examined := []ExaminedDigest{
		{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"}, Manifests: []string{grafanaAmd, grafanaArm}},
		{Repository: cmRepo, Digest: cmIdx, Tags: []string{"1.21.1-alpine3.23"}, Manifests: []string{cmAmd}},
		{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{}, Manifests: []string{valkeyAmd}},
	}
	want := []Evidence{
		{SchemaVersion: 3, Issue: 60, ID: "CVE-2026-00060", Action: "close", Reason: "absent", Label: "resolved:absent", Scanner: scanner,
			FiledAgainst: filed, Examined: examined, Outside: []OutsideFinding{
				{Repository: grafanaRepo, Manifest: grafanaAmd, Severity: "MEDIUM"},
				{Repository: grafanaRepo, Manifest: grafanaArm, Severity: "MEDIUM"},
			}},
		{SchemaVersion: 3, Issue: 22, ID: "CVE-2026-27145", Action: "close", Reason: "absent", Label: "resolved:fixed", Scanner: scanner,
			FiledAgainst: []string{}, Examined: examined, Outside: []OutsideFinding{}},
	}
	if !reflect.DeepEqual(got, want) {
		g, _ := json.Marshal(got)
		w, _ := json.Marshal(want)
		t.Errorf("a close on absence carries everything it examined, digests in full and no list null;\n got  %s\n want %s", g, w)
	}
}

// Req 6.56, 6.72 (task 26.4): a close on absence carries what the SBOMs of
// the issue's images show of each package it recorded. Example: #71 recorded
// grpc v1.82.1, fixed in 1.83.1. cert-manager's SBOM holds v1.83.1 and
// grafana's holds both versions, so its evidence lists three occurrences, one
// of them the recorded version, which the scanner still reports. #73 recorded no
// installed version: what the SBOMs hold is listed, but nothing is asked. #75
// lacks an SBOM, so its scanner is not asked either. An empty list is a list,
// not null.
func TestLifecycle_AnAbsentCloseCarriesWhatItsSBOMsShow(t *testing.T) {
	in := baseLifecycle()
	valkeyArm := "sha256:8888888888888888888888888888888888888888888888888888888888888888"
	in.Digests = append(in.Digests, SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx,
		Reports: []TrivyReport{manifestReport(valkeyRepo, valkeyAmd, nil), manifestReport(valkeyRepo, valkeyArm, nil)}})
	in.SBOMs[valkeyArm] = []SBOMComponent{} // read, but without components; valkeyAmd has no SBOM at all
	in.SBOMs[cmAmd] = append(in.SBOMs[cmAmd], comp("google.golang.org/grpc", "v1.83.1"))
	grafana, cm, valkey := grafanaRepo+":13-alpine3.23", cmRepo+":1.21.0-alpine3.23", valkeyRepo+":9-alpine3.23"
	stdlib := Package{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}
	in.Issues = []CVEIssue{
		{Number: 70, ID: "CVE-2026-00070", State: "open", Images: []string{grafana, cm}, Packages: []Package{stdlib}},
		{Number: 71, ID: "CVE-2026-00071", State: "open", Images: []string{grafana, cm}, Packages: []Package{{Name: "google.golang.org/grpc", Installed: "v1.82.1", Fixed: "1.83.1"}}},
		{Number: 72, ID: "CVE-2026-00072", State: "open", Images: []string{grafana}, Packages: []Package{stdlib, {Name: "github.com/gone/pkg", Installed: "v1.0.0"}}},
		{Number: 73, ID: "CVE-2026-00073", State: "open", Images: []string{grafana}, Packages: []Package{{Name: "stdlib", Fixed: "1.26.4"}}},
		{Number: 74, ID: "CVE-2026-00074", State: "open", Images: []string{grafana}},
		{Number: 75, ID: "CVE-2026-00075", State: "open", Images: []string{cm, valkey}, Packages: []Package{stdlib}},
		{Number: 76, ID: "CVE-2026-00076", State: "open", Images: []string{"ghcr.io/mm-weber/dhc/drill-app:1"}, Packages: []Package{stdlib}}, // no supported digest
	}
	a := decide(in)
	got := map[int]*SBOMEvidence{}
	labels := map[int]string{}
	for _, is := range in.Issues {
		c := closeFor(t, a, is.Number)
		got[is.Number], labels[is.Number] = c.Evidence.SBOM, c.Label
		checkEvidenceFile(t, c.Evidence, a.Checks)
		// The documents were compared there: here the rest of each check is.
		for i := range c.Evidence.SBOM.Checks {
			c.Evidence.SBOM.Checks[i].Document = nil
		}
	}

	wantLabels := map[int]string{70: "resolved:fixed", 71: "resolved:absent", 72: "resolved:fixed", 73: "resolved:absent",
		74: "resolved:absent", 75: "resolved:absent", 76: "resolved:absent"}
	if !reflect.DeepEqual(labels, wantLabels) {
		t.Errorf("labels = %v, want %v", labels, wantLabels)
	}
	const still = "- `google.golang.org/grpc` recorded v1.82.1 when filed; no fix shown: the scanner still reports CVE-2026-00071 on v1.82.1 (sha256:cc46dc5b6979…; HIGH, fixed in 1.83.1)"
	if c := closeFor(t, a, 71); !slices.Contains(strings.Split(c.Comment, "\n"), still) {
		t.Errorf("#71: the comment lacks the line %q:\n%s", still, c.Comment)
	}

	none := []string{}
	// found is one occurrence in cert-manager's or grafana's SBOM.
	found := func(manifest, name, version, answer string) PackageFound {
		return PackageFound{Manifest: manifest, Version: version, PURL: comp(name, version).PURL, Answer: answer}
	}
	// control is the recorded version on one manifest, which the scanner reports.
	control := func(manifest, purl, fixed string) PackageControl {
		return PackageControl{Manifest: manifest, PURL: purl, Answer: "reported", Severity: "HIGH", FixedNow: fixed}
	}
	// asked is one check per manifest, its document left out.
	asked := func(manifests ...string) []CheckEvidence {
		checks := []CheckEvidence{}
		for _, m := range manifests {
			checks = append(checks, CheckEvidence{Manifest: m, AskedAt: "2026-09-05T06:31:00Z"})
		}
		return checks
	}
	const stdControl, grpc = "pkg:golang/stdlib@v1.26.3", "google.golang.org/grpc"
	const grpcControl = "pkg:golang/google.golang.org/grpc@v1.82.1"
	noControl := []PackageControl{}
	inGrafana := found(grafanaAmd, "stdlib", "go1.26.4", "not reported")
	inCM := found(cmAmd, "stdlib", "go1.27.0", "not reported")
	stdlibIn := func(shown string, controls []PackageControl, occurrences ...PackageFound) PackageEvidence {
		return PackageEvidence{Name: "stdlib", Recorded: "v1.26.3", Fixed: "1.26.4", Shown: shown, Controls: controls,
			Found: append([]PackageFound{}, occurrences...)}
	}
	// The recorded version is the one grafana still holds, so it is reported there.
	stillHeld := found(grafanaAmd, grpc, "v1.82.1", "reported")
	stillHeld.Severity, stillHeld.FixedNow = "HIGH", "1.83.1"
	// Where the scanner was asked, what the record of seenNothing held.
	held := &RecordEvidence{Since: "2026-09-04T06:20:00Z", Complete: true, Asked: "2026-09-04T06:20:00Z", Versions: 0}
	want := map[int]*SBOMEvidence{
		70: {Read: []string{cmAmd, grafanaAmd}, Missing: none, Record: held, Checks: asked(cmAmd, grafanaAmd), Packages: []PackageEvidence{
			stdlibIn("fixed", []PackageControl{control(cmAmd, stdControl, "1.26.4"), control(grafanaAmd, stdControl, "1.26.4")}, inCM, inGrafana)}},
		71: {Read: []string{cmAmd, grafanaAmd}, Missing: none, Record: held, Checks: asked(cmAmd, grafanaAmd), Packages: []PackageEvidence{
			{Name: grpc, Recorded: "v1.82.1", Fixed: "1.83.1", Shown: "not shown",
				Controls: []PackageControl{control(cmAmd, grpcControl, "1.83.1"), control(grafanaAmd, grpcControl, "1.83.1")},
				Found: []PackageFound{
					found(cmAmd, grpc, "v1.83.1", "not reported"),
					stillHeld,
					found(grafanaAmd, grpc, "v1.83.1", "not reported"),
				}}}},
		72: {Read: []string{grafanaAmd}, Missing: none, Record: held, Checks: asked(grafanaAmd), Packages: []PackageEvidence{
			stdlibIn("fixed", []PackageControl{control(grafanaAmd, stdControl, "1.26.4")}, inGrafana),
			{Name: "github.com/gone/pkg", Recorded: "v1.0.0", Shown: "removed", Controls: noControl, Found: []PackageFound{}}}},
		73: {Read: []string{grafanaAmd}, Missing: none, Checks: asked(), Packages: []PackageEvidence{
			{Name: "stdlib", Fixed: "1.26.4", Shown: "not shown", Controls: noControl,
				Found: []PackageFound{found(grafanaAmd, "stdlib", "go1.26.4", "not asked")}}}},
		74: {Read: []string{grafanaAmd}, Missing: none, Checks: asked(), Packages: []PackageEvidence{}},
		75: {Read: []string{cmAmd}, Missing: []string{valkeyAmd, valkeyArm}, Checks: asked(), Packages: []PackageEvidence{
			stdlibIn("not asked", noControl, found(cmAmd, "stdlib", "go1.27.0", "not asked"))}},
		76: {Read: none, Missing: none, Checks: asked(), Packages: []PackageEvidence{stdlibIn("not asked", noControl)}},
	}
	if !reflect.DeepEqual(got, want) {
		g, _ := json.Marshal(got)
		w, _ := json.Marshal(want)
		t.Errorf("a close on absence carries what the SBOMs of the issue's images show, digests in full and no list null;\n got  %s\n want %s", g, w)
	}
}

func TestLifecycle_NoClaimWithoutCompleteEvidence(t *testing.T) {
	in := baseLifecycle()
	delete(in.SBOMs, cmAmd) // one scanned manifest without a verified SBOM
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}}
	if c := closeFor(t, decide(in), 22); c.Label != "resolved:absent" || !strings.Contains(c.Comment, cmAmd[:19]) {
		t.Errorf("a bump is proven only when every scanned manifest's SBOM was read: absent, naming the missing one; got %+v", c)
	}

	in = baseLifecycle()
	in.Digests[1].Reports = nil // a supported digest not scanned today
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open"}}
	a := decide(in)
	if len(a.Close) != 0 || len(a.Kept) != 1 || !strings.Contains(a.Kept[0].Reason, cmIdx[:19]) {
		t.Errorf("a supported digest without a report today blocks every close, by name; got %+v", a)
	}
}

// -----------------------------------------------------------------------------
// Req 6.53, 6.56: covered wherever listed, graded by the covering artifact
// -----------------------------------------------------------------------------

func TestLifecycle_CoveredWhereverListed(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil,
		exception("CVE-2026-39822"), vexed("CVE-2026-21728", "fixed"), vexed("CVE-2026-42151", "not_affected"), exception("CVE-2026-00077"), vexed("CVE-2026-00077", "not_affected"))}
	in.Issues = []CVEIssue{
		{Number: 26, ID: "CVE-2026-39822", State: "open", Images: []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"}, Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
		{Number: 23, ID: "CVE-2026-21728", State: "open"},
		{Number: 25, ID: "CVE-2026-42151", State: "open"},
		{Number: 77, ID: "CVE-2026-00077", State: "open"},
	}
	a := decide(in)
	c := closeFor(t, a, 26)
	if c.Label != "resolved:accepted" {
		t.Errorf("an exception is the covering artifact: accepted; got %+v", c)
	}
	for _, want := range []string{"Req 6.53", "triage/accepted-risk/grafana.yaml", "transfer: waiting on a grafana release", grafanaAmd[:19], "cert-manager-controller"} {
		if !strings.Contains(c.Comment, want) {
			t.Errorf("comment lacks %q:\n%s", want, c.Comment)
		}
	}
	c = closeFor(t, a, 23)
	if c.Label != "resolved:fixed" || !strings.Contains(c.Comment, "triage/vex/CVE-2026-21728.openvex.json") {
		t.Errorf("a fixed statement covers it, the source file named; got %+v", c)
	}
	if c := closeFor(t, a, 25); c.Label != "resolved:not_affected" {
		t.Errorf("a not_affected statement covers it; got %+v", c)
	}
	if c := closeFor(t, a, 77); c.Label != "resolved:accepted" {
		t.Errorf("exception beside a statement: the weakest grade wins; got %+v", c)
	}
}

// Req 6.53, 6.72 (task 26.4): a close on coverage carries every covering
// artifact, in the order of the comment's lines, and every digest examined.
// Example: a fixed statement covers #23's finding on both grafana manifests, so
// its evidence lists the statement twice, each time with its two source files
// in the repository, and cert-manager, whose report does not list the finding,
// is among the examined digests. #77's finding is covered on grafana by a
// statement and by an exception: the exception has no source files, an empty
// list and not null, and so has #25's statement, which none names.
func TestLifecycle_ACoveredCloseCarriesItsCoveringArtifacts(t *testing.T) {
	in := baseLifecycle()
	grafanaArm := "sha256:3333333333333333333333333333333333333333333333333333333333333333"
	in.Digests[0].Reports = []TrivyReport{
		manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"), vexed("CVE-2026-21728", "fixed"), vexed("CVE-2026-42151", "not_affected"),
			vexed("CVE-2026-00077", "not_affected"), exception("CVE-2026-00077")),
		manifestReport(grafanaRepo, grafanaArm, nil, vexed("CVE-2026-21728", "fixed")),
	}
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, nil, vexed("CVE-2026-00077", "fixed"))}
	fixedIn := []string{"triage/vex/CVE-2026-21728.openvex.json", "triage/vex/grafana.openvex.json"}
	bothIn := []string{"triage/vex/CVE-2026-00077.openvex.json"}
	in.VEXSources = map[string][]string{"CVE-2026-21728": fixedIn, "CVE-2026-00077": bothIn}
	filed := []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"}
	in.Issues = []CVEIssue{
		{Number: 26, ID: "CVE-2026-39822", State: "open", Images: filed},
		{Number: 23, ID: "CVE-2026-21728", State: "open"},
		{Number: 25, ID: "CVE-2026-42151", State: "open"},
		{Number: 77, ID: "CVE-2026-00077", State: "open"},
	}
	a := decide(in)
	got := []Evidence{}
	for _, is := range in.Issues {
		e := closeFor(t, a, is.Number).Evidence
		e.Earlier = nil // compared in TestLifecycle_ACloseCarriesTheEarlierReportsItCounted
		got = append(got, e)
	}

	none := []string{}
	covered := func(number int, id, label string, filed []string, covering ...CoveringArtifact) Evidence {
		return Evidence{SchemaVersion: 3, Issue: number, ID: id, Action: "close", Reason: "covered", Label: label,
			Scanner:      EvidenceScanner{Version: "0.72.0", DBUpdatedAt: "2026-09-04T13:08:55Z"},
			FiledAgainst: filed,
			Examined: []ExaminedDigest{
				{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"}, Manifests: []string{grafanaAmd, grafanaArm}},
				{Repository: cmRepo, Digest: cmIdx, Tags: []string{"1.21.1-alpine3.23"}, Manifests: []string{cmAmd}},
			},
			Outside: []OutsideFinding{}, Covering: covering}
	}
	accepted := CoveringArtifact{Repository: grafanaRepo, Digest: grafanaIdx, Manifest: grafanaAmd, Kind: "accepted", Source: "triage/accepted-risk/grafana.yaml",
		VEXSources: none, Statement: "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+"}
	statement := func(repo, digest, manifest, kind string, sources []string) CoveringArtifact {
		return CoveringArtifact{Repository: repo, Digest: digest, Manifest: manifest, Kind: kind, Source: "grafana.openvex.json",
			VEXSources: sources, Statement: "Commit ancestry against the pinned source"}
	}
	want := []Evidence{
		covered(26, "CVE-2026-39822", "resolved:accepted", filed, accepted),
		covered(23, "CVE-2026-21728", "resolved:fixed", none,
			statement(grafanaRepo, grafanaIdx, grafanaAmd, "fixed", fixedIn),
			statement(grafanaRepo, grafanaIdx, grafanaArm, "fixed", fixedIn)),
		covered(25, "CVE-2026-42151", "resolved:not_affected", none,
			statement(grafanaRepo, grafanaIdx, grafanaAmd, "not_affected", none)),
		covered(77, "CVE-2026-00077", "resolved:accepted", none,
			statement(grafanaRepo, grafanaIdx, grafanaAmd, "not_affected", bothIn),
			accepted,
			statement(cmRepo, cmIdx, cmAmd, "fixed", bothIn)),
	}
	if !reflect.DeepEqual(got, want) {
		g, _ := json.Marshal(got)
		w, _ := json.Marshal(want)
		t.Errorf("a close on coverage carries each covering artifact and everything examined, digests in full and no list null;\n got  %s\n want %s", g, w)
	}
}

// Req 6.53, 6.72 (task 26.4): a close on coverage also lists the reports of
// its finding below the decision aperture. Example: a statement covers #25's
// finding on grafana and trivy rates it MEDIUM on cert-manager, so its evidence
// names cert-manager's report.
func TestLifecycle_ACoveredCloseCarriesTheReportsOutsideTheAperture(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, vexed("CVE-2026-42151", "not_affected"))}
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{{VulnerabilityID: "CVE-2026-42151", PkgName: "x", Severity: "MEDIUM"}})}
	in.Issues = []CVEIssue{{Number: 25, ID: "CVE-2026-42151", State: "open"}}
	e := closeFor(t, decide(in), 25).Evidence
	want := []OutsideFinding{{Repository: cmRepo, Manifest: cmAmd, Severity: "MEDIUM"}}
	if e.Reason != "covered" || !reflect.DeepEqual(e.Outside, want) {
		t.Errorf("a close on coverage lists the reports below the decision aperture;\n got  %s %+v\n want covered %+v", e.Reason, e.Outside, want)
	}
}

func TestLifecycle_ReportedAnywhereStaysOpen(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{high("CVE-2026-39822")}, exception("CVE-2026-39822"))}
	in.Issues = []CVEIssue{{Number: 26, ID: "CVE-2026-39822", State: "open"}}
	a := decide(in)
	if len(a.Close) != 0 || len(a.Kept) != 1 || !strings.Contains(a.Kept[0].Reason, grafanaAmd[:19]) {
		t.Errorf("reported on one binary and covered on another is reported: open, naming where; got %+v", a)
	}
}

// -----------------------------------------------------------------------------
// Req 6.57: a returning finding reopens its issue, never a duplicate
// -----------------------------------------------------------------------------

func TestLifecycle_Reopen(t *testing.T) {
	in := baseLifecycle()
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-33818"))}
	in.Issues = []CVEIssue{
		{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"cve", "resolved:fixed"}},
		{Number: 40, ID: "CVE-2026-56852", State: "closed", Labels: []string{"cve", "resolved:absent"}},
		{Number: 86, ID: "CVE-2026-33818", State: "closed", Labels: []string{"cve", "resolved:accepted"}},
	}
	a := decide(in)
	if len(a.Reopen) != 1 || a.Reopen[0].Number != 39 || !reflect.DeepEqual(a.Reopen[0].RemoveLabels, []string{"resolved:fixed"}) {
		t.Fatalf("the original (lowest-numbered) closed issue for the finding reopens, history intact, its resolved label removed; got %+v", a.Reopen)
	}
	for _, want := range []string{"Req 6.57", cmIdx[:19], cmAmd[:19], "HIGH", "trivy 0.72.0"} {
		if !strings.Contains(a.Reopen[0].Comment, want) {
			t.Errorf("reopen comment lacks %q:\n%s", want, a.Reopen[0].Comment)
		}
	}
	// suppressed is not reported: #86 stays closed; and an open twin means no reopen
	in.Issues = append(in.Issues, CVEIssue{Number: 41, ID: "CVE-2026-56852", State: "open"})
	if a := decide(in); len(a.Reopen) != 0 {
		t.Errorf("an open issue already tracks the finding: no reopen; got %+v", a.Reopen)
	}
}

// Req 6.57, 6.72 (task 26.4): a reopen carries as data every attested report
// that names its finding in the decision aperture, in the order of the
// comment's lines, and everything examined. Example: #39's finding is back on
// both grafana manifests and on valkey, which has no tags, so its evidence
// lists three reports, valkey's with an empty tag list and not null. #40's is
// HIGH on one grafana manifest and MEDIUM on the other, which is listed as
// outside the aperture. #41's is in cert-manager's earlier attested report,
// which counts, and in hardened-app's report, which was not attested today and
// has no earlier one: only cert-manager's is listed.
func TestLifecycle_AReopenCarriesTheReportsThatNameItsFinding(t *testing.T) {
	in := baseLifecycle()
	grafanaArm := "sha256:3333333333333333333333333333333333333333333333333333333333333333"
	appRepo := "ghcr.io/mm-weber/dhc/hardened-app"
	appIdx := "sha256:5555555555555555555555555555555555555555555555555555555555555555"
	appAmd := "sha256:6666666666666666666666666666666666666666666666666666666666666666"
	medium := TrivyVuln{VulnerabilityID: "CVE-2026-00040", PkgName: "x", Severity: "MEDIUM"}
	in.Digests[0].Reports = []TrivyReport{
		manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{high("CVE-2026-56852"), high("CVE-2026-00040")}),
		manifestReport(grafanaRepo, grafanaArm, []TrivyVuln{high("CVE-2026-56852"), medium}),
	}
	in.Digests[0].Attestation = DigestAttested
	cmReport := manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-00041")})
	in.Digests[1].Reports = []TrivyReport{cmReport}
	in.Digests[1].Attestation, in.Digests[1].AttestationFailed = DigestNotReattestedToday, "scan report attestation"
	in.Digests = append(in.Digests,
		SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Attestation: DigestAttested,
			Reports: []TrivyReport{manifestReport(valkeyRepo, valkeyAmd, []TrivyVuln{critical("CVE-2026-56852")})}},
		SupportedDigest{Repository: appRepo, Digest: appIdx, Tags: []string{"1.0.0"}, Attestation: DigestNotReattestedToday, AttestationFailed: "scan report attestation",
			Reports: []TrivyReport{manifestReport(appRepo, appAmd, []TrivyVuln{high("CVE-2026-00041")})}})
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: cmReport, AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	filed := []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"}
	in.Issues = []CVEIssue{
		{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}, Images: filed},
		{Number: 40, ID: "CVE-2026-00040", State: "closed"},
		{Number: 41, ID: "CVE-2026-00041", State: "closed"},
	}
	got := []Evidence{}
	for _, r := range decide(in).Reopen {
		got = append(got, r.Evidence)
	}

	grafanaTags, cmTags := []string{"13-alpine3.23", "13.1.5-alpine3.23"}, []string{"1.21.1-alpine3.23"}
	reopened := func(number int, id string, filed []string, outside []OutsideFinding, reported ...ReportedFinding) Evidence {
		return Evidence{SchemaVersion: 3, Issue: number, ID: id, Action: "reopen", Reason: "reported",
			Scanner:      EvidenceScanner{Version: "0.72.0", DBUpdatedAt: "2026-09-04T13:08:55Z"},
			FiledAgainst: filed,
			Examined: []ExaminedDigest{
				{Repository: grafanaRepo, Digest: grafanaIdx, Tags: grafanaTags, Manifests: []string{grafanaAmd, grafanaArm}},
				{Repository: cmRepo, Digest: cmIdx, Tags: cmTags, Manifests: []string{cmAmd}},
				{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{}, Manifests: []string{valkeyAmd}},
			},
			Outside: outside,
			Earlier: []EarlierEvidence{
				{Repository: cmRepo, Manifest: cmAmd, AttestedAt: "2026-09-04T06:41:12Z", Scanner: EvidenceScanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}},
			},
			Reported: reported}
	}
	want := []Evidence{
		reopened(39, "CVE-2026-56852", filed, []OutsideFinding{},
			ReportedFinding{Repository: grafanaRepo, Digest: grafanaIdx, Tags: grafanaTags, Manifest: grafanaAmd, Severity: "HIGH"},
			ReportedFinding{Repository: grafanaRepo, Digest: grafanaIdx, Tags: grafanaTags, Manifest: grafanaArm, Severity: "HIGH"},
			ReportedFinding{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{}, Manifest: valkeyAmd, Severity: "CRITICAL"}),
		reopened(40, "CVE-2026-00040", []string{}, []OutsideFinding{{Repository: grafanaRepo, Manifest: grafanaArm, Severity: "MEDIUM"}},
			ReportedFinding{Repository: grafanaRepo, Digest: grafanaIdx, Tags: grafanaTags, Manifest: grafanaAmd, Severity: "HIGH"}),
		reopened(41, "CVE-2026-00041", []string{}, []OutsideFinding{},
			ReportedFinding{Repository: cmRepo, Digest: cmIdx, Tags: cmTags, Manifest: cmAmd, Severity: "HIGH"}),
	}
	if !reflect.DeepEqual(got, want) {
		g, _ := json.Marshal(got)
		w, _ := json.Marshal(want)
		t.Errorf("a reopen carries each attested report that names its finding and everything examined, digests in full and no list null;\n got  %s\n want %s", g, w)
	}
}

// Req 6.57, 6.72, FR-3 (task 26.4): a reopen's evidence lists every report that
// counts for its finding and no other. Example: grafana's report attested today
// brings #39's finding back. cert-manager was not scanned completely, but the
// earlier report of its scanned manifest names the finding too, so that report
// is listed. Neither valkey nor hardened-app was attested today. On valkey's arm64
// manifest today's scan names the finding at MEDIUM and the earlier report does
// not name it: neither report is listed. On its amd64 manifest both name it at
// MEDIUM: both are listed. hardened-app names it at MEDIUM and has no earlier
// report: it is not listed.
func TestLifecycle_AReopenListsOnlyTheReportsThatCount(t *testing.T) {
	in := baseLifecycle()
	cmArm := "sha256:ad5b94b49f42818db187722f90bf39396f8310a28084ecd299dbbbbbbbbbbbbb"
	valkeyArm := "sha256:3333333333333333333333333333333333333333333333333333333333333333"
	appRepo := "ghcr.io/mm-weber/dhc/hardened-app"
	appIdx := "sha256:5555555555555555555555555555555555555555555555555555555555555555"
	appAmd := "sha256:6666666666666666666666666666666666666666666666666666666666666666"
	found := []TrivyVuln{high("CVE-2026-56852")}
	medium := []TrivyVuln{{VulnerabilityID: "CVE-2026-56852", PkgName: "x", Severity: "MEDIUM"}}
	in.Digests[0].Attestation = DigestAttested
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, found)}
	in.Digests[1].Attestation = DigestAttestedEarlier
	in.Digests[1].Manifests = []string{cmAmd, cmArm} // two platform manifests, one report
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, found)}
	in.Digests = append(in.Digests,
		SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Attestation: DigestNotReattestedToday, AttestationFailed: "scan report attestation",
			Reports: []TrivyReport{manifestReport(valkeyRepo, valkeyArm, medium), manifestReport(valkeyRepo, valkeyAmd, medium)}},
		SupportedDigest{Repository: appRepo, Digest: appIdx, Attestation: DigestNotReattestedToday, AttestationFailed: "scan report attestation",
			Reports: []TrivyReport{manifestReport(appRepo, appAmd, medium)}})
	earlier := func(repo, manifest string, reported []TrivyVuln) EarlierReport {
		return EarlierReport{Report: manifestReport(repo, manifest, reported), AttestedAt: "2026-09-04T06:41:12Z",
			Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}
	}
	in.Earlier = map[string]EarlierReport{
		cmAmd:     earlier(cmRepo, cmAmd, found),
		valkeyArm: earlier(valkeyRepo, valkeyArm, nil),
		valkeyAmd: earlier(valkeyRepo, valkeyAmd, medium),
	}
	in.Issues = []CVEIssue{{Number: 39, ID: "CVE-2026-56852", State: "closed"}}
	a := decide(in)
	if len(a.Reopen) != 1 {
		t.Fatalf("grafana's attested report names the finding, so #39 reopens once; got %+v", a.Reopen)
	}

	type listed struct {
		Reported []ReportedFinding
		Earlier  []EarlierEvidence
		Outside  []OutsideFinding
	}
	e := a.Reopen[0].Evidence
	got := listed{e.Reported, e.Earlier, e.Outside}
	made := EvidenceScanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}
	want := listed{
		Reported: []ReportedFinding{
			{Repository: grafanaRepo, Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"}, Manifest: grafanaAmd, Severity: "HIGH"},
			{Repository: cmRepo, Digest: cmIdx, Tags: []string{"1.21.1-alpine3.23"}, Manifest: cmAmd, Severity: "HIGH"},
		},
		Earlier: []EarlierEvidence{
			{Repository: cmRepo, Manifest: cmAmd, AttestedAt: "2026-09-04T06:41:12Z", Scanner: made},
			{Repository: valkeyRepo, Manifest: valkeyAmd, AttestedAt: "2026-09-04T06:41:12Z", Scanner: made},
		},
		Outside: []OutsideFinding{{Repository: valkeyRepo, Manifest: valkeyAmd, Severity: "MEDIUM"}},
	}
	if !reflect.DeepEqual(got, want) {
		g, _ := json.Marshal(got)
		w, _ := json.Marshal(want)
		t.Errorf("a reopen lists every report that counts for its finding and no other;\n got  %s\n want %s", g, w)
	}
}

func TestLifecycle_ReopenNeedsNoCompleteScan(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Reports = nil // grafana not scanned today
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Issues = []CVEIssue{{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}}}
	if a := decide(in); len(a.Reopen) != 1 {
		t.Errorf("positive evidence on one digest reopens, whatever the others' scans did; got %+v", a)
	}
}

func TestLifecycle_OrderAndVersions(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{
		{Number: 50, ID: "CVE-2026-00050", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
		{Number: 49, ID: "CVE-2026-00049", State: "open", Packages: []Package{{Name: "libssl3", Installed: "3.5.7-r1"}}},
	}
	in.SBOMs[valkeyAmd] = []SBOMComponent{{Name: "libssl3", Version: "3.5.7-r1", PURL: "pkg:apk/alpine/libssl3@3.5.7-r1"}}
	in.Digests = append(in.Digests, SupportedDigest{Repository: valkeyRepo, Digest: valkeyIdx, Reports: []TrivyReport{manifestReport(valkeyRepo, valkeyAmd, nil)}})
	a := decide(in)
	if len(a.Close) != 2 || a.Close[0].Number != 49 || a.Close[1].Number != 50 {
		t.Fatalf("closes sorted by issue number; got %+v", a.Close)
	}
	if a.Close[0].Label != "resolved:absent" || a.Close[1].Label != "resolved:fixed" {
		t.Errorf("same apk version present: absent; go1.26.4 against v1.26.3: fixed; got %+v", a.Close)
	}
}

// -----------------------------------------------------------------------------
// parsers for the I/O the command does
// -----------------------------------------------------------------------------

func TestParseCycloneDX(t *testing.T) {
	predicate := `{"bomFormat":"CycloneDX","components":[{"name":"stdlib","version":"go1.26.4","purl":"pkg:golang/stdlib@1.26.4","type":"library"}]}`
	cs, err := ParseCycloneDX([]byte(predicate))
	if err != nil || len(cs) != 1 || cs[0].Name != "stdlib" || cs[0].Version != "go1.26.4" {
		t.Errorf("predicate form: %v %+v", err, cs)
	}
	statement := `{"_type":"https://in-toto.io/Statement/v0.1","predicateType":"https://cyclonedx.org/bom","predicate":` + predicate + `}`
	if cs, err := ParseCycloneDX([]byte(statement)); err != nil || len(cs) != 1 {
		t.Errorf("in-toto statement form: %v %+v", err, cs)
	}
}

func TestParseScanner(t *testing.T) {
	s, err := ParseScanner([]byte(`{"Version":"0.72.0","VulnerabilityDB":{"Version":2,"UpdatedAt":"2026-09-04T13:08:55.575059601Z"}}`))
	if err != nil || s.Version != "0.72.0" || s.DBUpdatedAt != "2026-09-04T13:08:55.575059601Z" {
		t.Errorf("trivy version --format json: %v %+v", err, s)
	}
}

func TestParseIssuesJSON(t *testing.T) {
	data := `[{"number":22,"state":"OPEN","labels":[{"name":"cve"}],"body":"<!-- rescan-cve: CVE-2026-27145 -->\n| Affected images | a |\n- ` + "`stdlib`" + ` v1.26.3 → fixed in 1.26.4\n"},{"number":5,"state":"OPEN","labels":[],"body":"dashboard"}]`
	issues, err := ParseIssuesJSON([]byte(data))
	if err != nil || len(issues) != 1 || issues[0].ID != "CVE-2026-27145" || issues[0].Labels[0] != "cve" || issues[0].Packages[0].Installed != "v1.26.3" {
		t.Errorf("gh issue list --json number,state,body,labels: %v %+v", err, issues)
	}
}

func TestLifecycle_EmptyListsAreLists(t *testing.T) {
	data, err := json.Marshal(Lifecycle(baseLifecycle()))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{`"close":[]`, `"reopen":[]`, `"relabel":[]`, `"kept":[]`,
		`"held":[]`, // FR-4, slice 1.5c2: the apply step iterates .held[] with jq
	} {
		if !strings.Contains(string(data), want) {
			t.Errorf("the workflow iterates these with jq, so an empty list must be [] not null; got %s", data)
		}
	}
}

// -----------------------------------------------------------------------------
// the review of 2026-09-05: what the first version got wrong
// -----------------------------------------------------------------------------

// Req 6.57, FR-4b (slice 1.8a, the owner's word of 2026-12-18): a closed issue
// reopens only on a finding reported again in a supported digest's attested
// scan report. scripts/reattest.sh skips a digest that was not scanned
// completely: it attests none of that digest's reports and writes a skip line,
// which LoadReattestRecord reads as DigestAttestedEarlier, DigestNotAttested or
// DigestAttestationUnknown. So a partially scanned digest always carries one of
// those three, and the report of its scanned manifest is not attested today: a
// sighting there holds the reopen, named, as a sighting on a digest whose
// signing failed does (TestLifecycle_NoReopenOnAReportNotAttested). The close
// stays blocked by the unscanned manifest as before, an ordinary keep the scan
// step already reports, not in Held.
func TestLifecycle_PartialScanBlocksClosesAndHoldsReopens(t *testing.T) {
	for _, state := range []string{DigestAttestedEarlier, DigestNotAttested, DigestAttestationUnknown} {
		t.Run(state, func(t *testing.T) {
			in := baseLifecycle()
			cmArm := "sha256:ad5b94b49f42818db187722f90bf39396f8310a28084ecd299dbbbbbbbbbbbbb"
			in.Digests[0].Attestation = DigestAttested
			in.Digests[1].Attestation = state
			in.Digests[1].Manifests = []string{cmAmd, cmArm} // two platform manifests, one report
			in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
			in.Issues = []CVEIssue{
				{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
				{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}},
			}
			a := decide(in)
			var kept22, kept39 []KeptIssue
			for _, k := range a.Kept {
				switch k.Number {
				case 22:
					kept22 = append(kept22, k)
				case 39:
					kept39 = append(kept39, k)
				}
			}
			if len(a.Close) != 0 || len(kept22) != 1 || !strings.Contains(kept22[0].Reason, cmArm[:19]) {
				t.Errorf("a platform manifest without a report today blocks every close, by name; got %+v", a)
			}
			for _, r := range a.Reopen {
				if r.Number == 39 {
					t.Errorf("the only sighting is in the report of cert-manager's scanned manifest, which the skip line left unattested today, so #39 must not reopen; got %+v", r)
				}
			}
			if len(kept39) != 1 || !strings.Contains(kept39[0].Reason, cmAmd[:19]) {
				t.Errorf("the held reopen of #39 is kept once, its reason naming cert-manager's scanned platform manifest %s; got %+v", cmAmd[:19], a.Kept)
			}
			var held22, held39 bool
			for _, h := range a.Held {
				held22 = held22 || h.Number == 22
				held39 = held39 || h.Number == 39
			}
			if !held39 {
				t.Errorf("the reopen of #39 waits on an attested report, so it is held (FR-4); got %+v", a.Held)
			}
			if held22 {
				t.Errorf("the close of #22 is kept for the partial scan, an ordinary keep the scan step already reports, not a held action; got %+v", a.Held)
			}
		})
	}
}

func TestLifecycle_ReopenWithoutResolvedLabelIsAList(t *testing.T) {
	in := baseLifecycle()
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Issues = []CVEIssue{{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"cve"}}}
	data, _ := json.Marshal(decide(in))
	if !strings.Contains(string(data), `"remove_labels":[]`) {
		t.Errorf("a hand-closed issue has no resolved label; the list must be [] for the workflow's jq: %s", data)
	}
}

func TestLifecycle_FixedNeedsTheScannersSilence(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open",
		Packages: []Package{{Name: "stdlib", Installed: "v1.26.2", Fixed: "1.25.11, 1.26.4"}}}}
	in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.3")}
	in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.26.3")}
	if c := closeFor(t, decide(in, "pkg:golang/stdlib@1.26.3"), 22); c.Label != "resolved:absent" || !strings.Contains(c.Comment, "no fix shown") {
		t.Errorf("a different version the scanner still reports is no fix: absent; got %+v", c)
	}
	in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.4")}
	in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.0")}
	if c := closeFor(t, decide(in), 22); c.Label != "resolved:fixed" {
		t.Errorf("reported on neither version found: fixed; got %+v", c)
	}
	in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.27.0")} // one version on every manifest
	if c := closeFor(t, decide(in), 22); c.Label != "resolved:fixed" {
		t.Errorf("a newer release line the scanner does not report: fixed; got %+v", c)
	}
	in.Issues[0].Packages = []Package{{Name: "libssl3", Installed: "3.5.7-r1", Fixed: "3.5.8-r0"}}
	libssl := SBOMComponent{Name: "libssl3", Version: "3.5.8-r1", PURL: "pkg:apk/alpine/libssl3@3.5.8-r1?arch=x86_64&distro=alpine-3.23.0&upstream=openssl"}
	in.SBOMs = map[string][]SBOMComponent{grafanaAmd: {libssl}, cmAmd: {libssl}}
	if c := closeFor(t, decide(in), 22); c.Label != "resolved:fixed" {
		t.Errorf("an apk release the scanner does not report: fixed; got %+v", c)
	}
}

func TestLifecycle_EmptySBOMIsNoEvidence(t *testing.T) {
	in := baseLifecycle()
	in.SBOMs[cmAmd] = []SBOMComponent{}
	in.Issues = []CVEIssue{{Number: 30, ID: "GHSA-r277-6w6q-xmqw", State: "open", Packages: []Package{{Name: "github.com/gone/pkg", Installed: "v1.0.0"}}}}
	if c := closeFor(t, decide(in), 30); c.Label != "resolved:absent" || !strings.Contains(c.Comment, cmAmd[:19]) {
		t.Errorf("a document without components proves no removal: absent, naming the manifest; got %+v", c)
	}
}

func TestParseCVEIssue_EmptyInstalledVersion(t *testing.T) {
	is, ok := ParseCVEIssue(9, "OPEN", nil, issueBody("CVE-2026-00009", nil, "`github.com/x/y`  → fixed in 1.2.3"))
	if !ok || len(is.Packages) != 1 || is.Packages[0].Installed != "" || is.Packages[0].Fixed != "1.2.3" {
		t.Fatalf("a package line with no installed version still parses: %+v", is)
	}
	in := baseLifecycle()
	in.Issues = []CVEIssue{is}
	if c := closeFor(t, decide(in), 9); c.Label != "resolved:absent" || !strings.Contains(c.Comment, "recorded no installed version") {
		t.Errorf("no installed version, no bump shown; got %+v", c)
	}
}

func TestLifecycle_AbsentListIsPerDigest(t *testing.T) {
	in := baseLifecycle()
	second := "sha256:1111111111111111111111111111111111111111111111111111111111111111"
	secondAmd := "sha256:2222222222222222222222222222222222222222222222222222222222222222"
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}
	in.Digests = append(in.Digests, SupportedDigest{Repository: grafanaRepo, Digest: second, Tags: []string{"12-alpine3.23"},
		Reports: []TrivyReport{manifestReport(grafanaRepo, secondAmd, nil)}})
	in.SBOMs[secondAmd] = []SBOMComponent{comp("stdlib", "go1.27.0")}
	in.Issues = []CVEIssue{{Number: 26, ID: "CVE-2026-39822", State: "open"}}
	c := closeFor(t, decide(in), 26)
	if !strings.Contains(c.Comment, second[:19]) {
		t.Errorf("a same-repository digest where the finding is absent is named as examined:\n%s", c.Comment)
	}
}

func TestLifecycle_ScannerVersionFromTheReports(t *testing.T) {
	in := baseLifecycle()
	in.Scanner = Scanner{}
	in.Issues = []CVEIssue{{Number: 32, ID: "CVE-2026-00098", State: "open"}}
	if c := closeFor(t, decide(in), 32); !strings.Contains(c.Comment, "scanner trivy 0.72.0") {
		t.Errorf("the reports carry the scanner version; got:\n%s", c.Comment)
	}
}

func TestLifecycle_StaleResolvedLabels(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{high("CVE-2026-39822")})}
	in.Issues = []CVEIssue{
		{Number: 26, ID: "CVE-2026-39822", State: "open", Labels: []string{"cve", "resolved:fixed"}},
		{Number: 32, ID: "CVE-2026-00098", State: "open", Labels: []string{"cve", "resolved:absent", "resolved:removed"}},
	}
	a := decide(in)
	if len(a.Relabel) != 1 || a.Relabel[0].Number != 26 || !reflect.DeepEqual(a.Relabel[0].RemoveLabels, []string{"resolved:fixed"}) {
		t.Errorf("an open issue that stays open sheds its resolved label; got %+v", a.Relabel)
	}
	c := closeFor(t, a, 32)
	if c.Label != "resolved:absent" || !reflect.DeepEqual(c.RemoveLabels, []string{"resolved:removed"}) {
		t.Errorf("a close removes the other grades' labels and keeps its own; got %+v", c)
	}
}

func TestLifecycle_SuppressedOutsideTheAperture(t *testing.T) {
	in := baseLifecycle()
	medium := [4]string{"CVE-2026-42151", "not_affected", "rescan-out/vex/grafana__837727c/grafana.openvex.json", "The vulnerability is in the Prometheus server"}
	r := manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{{VulnerabilityID: "CVE-2026-00060", PkgName: "x", Severity: "MEDIUM"}}, medium)
	r.Results[0].ExperimentalModifiedFindings[0].Finding.Severity = "MEDIUM"
	in.Digests[0].Reports = []TrivyReport{r}
	in.Issues = []CVEIssue{
		{Number: 25, ID: "CVE-2026-42151", State: "open"},
		{Number: 60, ID: "CVE-2026-00060", State: "open"},
	}
	a := decide(in)
	if c := closeFor(t, a, 25); c.Label != "resolved:not_affected" {
		t.Errorf("a suppressed finding at any severity is covered, and the artifact is named; got %+v", c)
	}
	if c := closeFor(t, a, 60); c.Label != "resolved:absent" || !strings.Contains(c.Comment, "below the decision aperture") {
		t.Errorf("a finding re-rated below the aperture closes with that said; got %+v", c)
	}
}

func TestLifecycle_LabelsFromThePolicy(t *testing.T) {
	in := baseLifecycle()
	in.Labels = map[string]string{"accepted": "triage:accepted", "fixed": "triage:fixed"}
	in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Issues = []CVEIssue{
		{Number: 26, ID: "CVE-2026-39822", State: "open"},
		{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"triage:fixed"}},
	}
	a := decide(in)
	if c := closeFor(t, a, 26); c.Label != "triage:accepted" {
		t.Errorf("the label names come from the policy file; got %+v", c)
	}
	if len(a.Reopen) != 1 || !reflect.DeepEqual(a.Reopen[0].RemoveLabels, []string{"triage:fixed"}) {
		t.Errorf("a declared label is recognised on reopen; got %+v", a.Reopen)
	}
}

// Req 6.52, 6.54, FR-2 (slice 1.3a): a digest whose scan reports failed to be
// attested today holds no evidence, so a close that claims absence on every
// supported digest is kept, naming that digest's platform manifest.
func TestLifecycle_ScanReportFailureKeepsTheClose(t *testing.T) {
	issue := CVEIssue{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}

	in := baseLifecycle()
	for i := range in.Digests {
		in.Digests[i].Attestation = DigestAttested
	}
	in.Issues = []CVEIssue{issue}
	closeFor(t, decide(in), 22) // control: every digest attested today, the absent finding closes

	in = baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Issues = []CVEIssue{issue}
	a := decide(in)
	for _, c := range a.Close {
		if c.Number == 22 {
			t.Errorf("cert-manager's scan reports were not attested today, so they are no evidence and #22 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 22 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#22 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.52, 6.54 (slice 1.3a2): scripts/reattest.sh reads a digest's build
// record (scripts/definition-of.sh) apart from the scan step, so the scan can
// be complete while that read fails at "definition unreadable"; then nothing
// was attested for the digest today, its reports are no evidence, and a close
// that claims absence on every supported digest is kept, naming its manifest.
func TestLifecycle_DefinitionUnreadableKeepsTheClose(t *testing.T) {
	issue := CVEIssue{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}

	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "definition unreadable"
	in.Issues = []CVEIssue{issue}
	a := decide(in)
	for _, c := range a.Close {
		if c.Number == 22 {
			t.Errorf("cert-manager's definition could not be read, so nothing was attested for it today, its reports are no evidence and #22 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 22 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#22 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.54, FR-2 (slice 1.3b): the four OpenVEX steps of scripts/reattest.sh
// run after the digest's scan reports were attested, and a close rests on the
// attested scan reports, SBOMs and merged triage files, never on the OpenVEX
// attestation; so a failure at one of them keeps nothing and the close applies
// as if the digest were attested. Real event, 2026-12-11: Grafana's supported
// digest failed only at its OpenVEX attestation and the close of #460 waited
// 11 h 40 min for nothing.
func TestLifecycle_OpenVEXFailureKeepsNothing(t *testing.T) {
	issue := CVEIssue{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}

	for _, step := range []string{"previous document unreadable", "previous documents merge", "compile", "openvex attestation"} {
		t.Run(step, func(t *testing.T) {
			in := baseLifecycle()
			in.Digests[0].Attestation = DigestAttested
			in.Digests[1].Attestation = DigestNotReattestedToday
			in.Digests[1].AttestationFailed = step
			in.Issues = []CVEIssue{issue}
			a := decide(in)
			closeFor(t, a, 22)
			for _, k := range a.Kept {
				if k.Number == 22 {
					t.Errorf("cert-manager failed only at %q, after its scan reports were attested, so #22 is not kept; got %+v", step, k)
				}
			}
		})
	}
}

// Req 6.57, FR-2, FR-4 (slice 1.3d): a closed issue reopens when its finding is
// reported again in a supported digest's attested scan report. A digest whose
// re-attestation failed at "scan report attestation" has no attested scan
// report today, so a sighting in its report is no evidence: the issue stays
// closed, its resolved label stays, and the held reopen is kept, naming that
// digest's platform manifest.
func TestLifecycle_NoReopenOnAReportNotAttested(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Issues = []CVEIssue{{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}}}
	a := decide(in)
	for _, r := range a.Reopen {
		if r.Number == 39 {
			t.Errorf("the only sighting is in cert-manager's scan report, not attested today, so it is no evidence and #39 must not reopen; got %+v", r)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 39 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("the held reopen of #39 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
	for _, r := range a.Relabel {
		if r.Number == 39 {
			t.Errorf("#39 stays closed, so its resolved label stays; got %+v", r)
		}
	}
}

// Req 6.52, 6.54, FR-3, FR-5 (slice 1.4a): when the day's signing failed at
// "scan report attestation", the registry still holds the scan report attested
// to that platform manifest earlier, because a failed `cosign attest --replace`
// writes nothing over it. Read through verification, that earlier report is an
// attested scan report, so it counts as the manifest's evidence on a finding
// where it agrees with the day's scan: here the finding is absent from both,
// the close applies, and its comment names the earlier report it counted (the
// manifest, when it was attested, its scanner and database versions).
func TestLifecycle_EarlierAttestedReportCountsWhereItAgrees(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open", Filed: "2026-09-01T00:00:00Z", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}}
	a := decide(in)
	c := closeFor(t, a, 22)
	for _, k := range a.Kept {
		if k.Number == 22 {
			t.Errorf("cert-manager's earlier attested scan report agrees with the day's scan that the finding is absent, so #22 is not kept; got %+v", k)
		}
	}
	for _, want := range []string{cmAmd[:19], "2026-09-04T06:41:12Z", "0.71.0", "2026-09-03T12:00:00Z"} {
		if !strings.Contains(c.Comment, want) {
			t.Errorf("the close of #22 names the earlier report it counted, %q missing from %q", want, c.Comment)
		}
	}
}

// Req 6.52, 6.54, FR-3, FR-4 (slice 1.4b): the earlier attested scan report
// counts as a manifest's evidence on a finding only where it agrees with the
// day's scan on that finding, held per finding and not per digest. The day's
// unattested scan can only keep a close, never make one; where the two
// disagree, the manifest has no evidence on that finding. Here the earlier
// report reports CVE-2026-56852 where the day's scan has it absent, so the
// close of #39 is kept, naming the manifest, while #22, absent from both,
// still closes.
func TestLifecycle_EarlierReportHeldPerFinding(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")}), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{
		{Number: 22, ID: "CVE-2026-27145", State: "open", Filed: "2026-09-01T00:00:00Z", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
		{Number: 39, ID: "CVE-2026-56852", State: "open"},
	}
	a := decide(in)
	closeFor(t, a, 22)
	for _, c := range a.Close {
		if c.Number == 39 {
			t.Errorf("cert-manager's earlier attested scan report reports CVE-2026-56852 where the day's unattested scan has it absent, so that manifest has no evidence on it and #39 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 39 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#39 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.53, 6.54, FR-3 (slice 1.4b2): the earlier attested scan report agrees
// with the day's scan on a finding only where the finding's whole state on the
// manifest is the same: absent, reported, or suppressed with the same kind and
// source. A close resting on coverage cites the covering artifact, so where the
// earlier report has CVE-2026-21728 covered by an accepted-risk exception and
// the day's scan has it covered by a VEX statement, the earlier report does not
// support the coverage the close would cite: the two disagree, and #41 is kept,
// naming the manifest. The control first: both covered by the same VEX
// statement, they agree and #41 closes.
func TestLifecycle_EarlierReportOtherSuppressionDisagrees(t *testing.T) {
	setup := func(earlier [4]string) LifecycleInputs {
		in := baseLifecycle()
		in.Digests[0].Attestation = DigestAttested
		in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, nil, vexed("CVE-2026-21728", "not_affected"))}
		in.Digests[1].Attestation = DigestNotReattestedToday
		in.Digests[1].AttestationFailed = "scan report attestation"
		in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil, earlier), AttestedAt: "2026-09-04T06:41:12Z",
			Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
		in.Issues = []CVEIssue{{Number: 41, ID: "CVE-2026-21728", State: "open", Filed: "2026-09-01T00:00:00Z"}}
		return in
	}

	// control: the same VEX statement in both reports, so they agree
	closeFor(t, Lifecycle(setup(vexed("CVE-2026-21728", "not_affected"))), 41)

	// case: an exception earlier, a VEX statement today
	a := Lifecycle(setup(exception("CVE-2026-21728")))
	for _, c := range a.Close {
		if c.Number == 41 {
			t.Errorf("cert-manager's earlier attested scan report covers CVE-2026-21728 by an accepted-risk exception where the day's unattested scan covers it by a VEX statement, so that manifest has no evidence for the coverage the close would cite and #41 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 41 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#41 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.53, 6.54, FR-3 (slice 1.4b3): the day's unattested scan can only keep a
// close, never make one. Where the day's scan has CVE-2026-21728 covered by a
// VEX statement on a manifest and the earlier attested scan report does not
// name it at all, the two disagree just as when the earlier report names it
// differently: otherwise the close would rest on, and cite as its covering
// artifact, the day's unattested coverage. So #41 is kept, naming the manifest.
func TestLifecycle_EarlierReportSilentWhereTheDaysScanCovers(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, nil, vexed("CVE-2026-21728", "not_affected"))}
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{{Number: 41, ID: "CVE-2026-21728", State: "open"}}
	a := decide(in)
	for _, c := range a.Close {
		if c.Number == 41 {
			t.Errorf("cert-manager's earlier attested scan report does not name CVE-2026-21728 where the day's unattested scan covers it by a VEX statement, so that manifest has no evidence for the coverage the close would cite and #41 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 41 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#41 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.53, FR-5 (slice 1.4a2): a close resting on coverage that counts a scan
// report attested before that day names that report in its comment, just as a
// close on absence does: the time it was attested and its scanner and database
// versions. Here cert-manager's earlier attested scan report and the day's
// unattested scan cover CVE-2026-21728 by the same not_affected VEX statement,
// so they agree, #41 closes as not_affected, and its comment names the earlier
// report it counted.
func TestLifecycle_CoveredCloseNamesTheEarlierReport(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, nil, vexed("CVE-2026-21728", "not_affected"))}
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil, vexed("CVE-2026-21728", "not_affected")), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{{Number: 41, ID: "CVE-2026-21728", State: "open", Filed: "2026-09-01T00:00:00Z"}}
	c := closeFor(t, decide(in), 41)
	if c.Label != "resolved:not_affected" {
		t.Errorf("a not_affected statement covers it in both reports: not_affected; got %+v", c)
	}
	for _, want := range []string{"2026-09-04T06:41:12Z", "0.71.0", "2026-09-03T12:00:00Z"} {
		if !strings.Contains(c.Comment, want) {
			t.Errorf("the covered close of #41 names the earlier report it counted, %q missing from %q", want, c.Comment)
		}
	}
}

// Req 6.72, FR-3 (task 26.4): a close names each earlier attested scan report
// it counted as data, in the order of the comment's lines. Example: grafana's
// two reports could not be attested today, so #22, absent, and #41, covered,
// both list the two reports attested to its manifests before. cert-manager was
// attested today, so its earlier report is not counted. With grafana attested
// today too, both lists are empty, not null.
func TestLifecycle_ACloseCarriesTheEarlierReportsItCounted(t *testing.T) {
	in := baseLifecycle()
	grafanaArm := "sha256:3333333333333333333333333333333333333333333333333333333333333333"
	amd := manifestReport(grafanaRepo, grafanaAmd, nil, vexed("CVE-2026-21728", "not_affected"))
	arm := manifestReport(grafanaRepo, grafanaArm, nil)
	in.Digests[0].Reports = []TrivyReport{amd, arm}
	in.Digests[0].Attestation = DigestNotReattestedToday
	in.Digests[0].AttestationFailed = "scan report attestation"
	in.Digests[1].Attestation = DigestAttested
	in.Earlier = map[string]EarlierReport{
		grafanaAmd: {Report: amd, AttestedAt: "2026-09-04T06:41:12Z", Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}},
		grafanaArm: {Report: arm, AttestedAt: "2026-09-03T06:40:07Z", Scanner: Scanner{Version: "0.70.0", DBUpdatedAt: "2026-09-02T12:00:00Z"}},
		cmAmd:      {Report: in.Digests[1].Reports[0], AttestedAt: "2026-09-04T06:42:30Z", Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}},
	}
	in.Issues = []CVEIssue{
		{Number: 22, ID: "CVE-2026-27145", State: "open", Filed: "2026-09-01T00:00:00Z"},
		{Number: 41, ID: "CVE-2026-21728", State: "open", Filed: "2026-09-01T00:00:00Z"},
	}
	check := func(when string, want []EarlierEvidence) {
		t.Helper()
		a := decide(in)
		for number, reason := range map[int]string{22: "absent", 41: "covered"} {
			e := closeFor(t, a, number).Evidence
			if e.Reason != reason {
				t.Fatalf("%s: #%d closes as %s; got %q", when, number, reason, e.Reason)
			}
			if !reflect.DeepEqual(e.Earlier, want) {
				g, _ := json.Marshal(e.Earlier)
				w, _ := json.Marshal(want)
				t.Errorf("%s: the %s close of #%d names each earlier report it counted, digests in full and the list never null;\n got  %s\n want %s", when, reason, number, g, w)
			}
		}
	}
	check("grafana not attested today", []EarlierEvidence{
		{Repository: grafanaRepo, Manifest: grafanaAmd, AttestedAt: "2026-09-04T06:41:12Z", Scanner: EvidenceScanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}},
		{Repository: grafanaRepo, Manifest: grafanaArm, AttestedAt: "2026-09-03T06:40:07Z", Scanner: EvidenceScanner{Version: "0.70.0", DBUpdatedAt: "2026-09-02T12:00:00Z"}},
	})

	in.Digests[0].Attestation, in.Digests[0].AttestationFailed = DigestAttested, ""
	check("every digest attested today", []EarlierEvidence{})
}

// Req 6.52, 6.54, FR-3 (slice 1.4c): an earlier attested scan report counts on
// a finding only when its vulnerability database was updated on or after the
// day that finding's issue was filed, compared by UTC day. A report made with a
// database that did not yet know the vulnerability says "absent" out of
// ignorance and proves nothing. Here cert-manager's earlier report was made
// with a database of 2026-09-03 and #22 was filed on 2026-09-04, so that
// manifest has no evidence on the finding and #22 is kept, naming the manifest.
func TestLifecycle_EarlierReportWithAnOlderDatabaseKeeps(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open", Filed: "2026-09-04T08:00:00Z", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}}
	a := decide(in)
	for _, c := range a.Close {
		if c.Number == 22 {
			t.Errorf("cert-manager's earlier attested scan report was made with a database of 2026-09-03, the day before #22 was filed, so its absence proves nothing and #22 must not close; got %+v", c)
		}
	}
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 22 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
		t.Errorf("#22 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
	}
}

// Req 6.52, 6.54, FR-3 (slice 1.4c3): the bound on an earlier attested scan
// report's database fails closed. When the issue's filing time is unknown
// (empty) or unreadable, the bound cannot be shown to hold, so the earlier
// report does not count for that issue: #22 is kept, its reason naming the
// manifest. In the pipeline every issue comes with gh's createdAt, so an issue
// without one is a read gone wrong, not a reason to close.
func TestLifecycle_EarlierReportNeedsTheIssuesFilingTime(t *testing.T) {
	for _, tc := range []struct{ name, filed string }{
		{"filing time empty", ""},
		{"filing time unreadable", "not a time"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := baseLifecycle()
			in.Digests[0].Attestation = DigestAttested
			in.Digests[1].Attestation = DigestNotReattestedToday
			in.Digests[1].AttestationFailed = "scan report attestation"
			in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, nil), AttestedAt: "2026-09-04T06:41:12Z",
				Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
			in.Issues = []CVEIssue{{Number: 22, ID: "CVE-2026-27145", State: "open", Filed: tc.filed, Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}}
			a := decide(in)
			for _, c := range a.Close {
				if c.Number == 22 {
					t.Errorf("#22's filing time %q cannot show that cert-manager's earlier attested scan report's database is new enough, so the bound fails closed and #22 must not close; got %+v", tc.filed, c)
				}
			}
			var kept []KeptIssue
			for _, k := range a.Kept {
				if k.Number == 22 {
					kept = append(kept, k)
				}
			}
			if len(kept) != 1 || !strings.Contains(kept[0].Reason, cmAmd[:19]) {
				t.Errorf("#22 is kept once, its reason naming cert-manager's platform manifest %s; got %+v", cmAmd[:19], a.Kept)
			}
		})
	}
}

// FR-3 (slice 1.4c2): the issue's filing time bounds an earlier attested scan
// report, and gh gives it as the issue's createdAt field when the list is
// asked for it (`gh issue list --json number,state,body,labels,createdAt`).
// ParseIssuesJSON reads it into Filed, RFC 3339 as gh writes it.
func TestParseIssuesJSON_ReadsTheFilingTime(t *testing.T) {
	data := `[{"number":22,"state":"OPEN","createdAt":"2026-09-04T08:00:00Z","labels":[{"name":"cve"}],"body":"<!-- rescan-cve: CVE-2026-27145 -->\n| Affected images | a |\n- ` + "`stdlib`" + ` v1.26.3 → fixed in 1.26.4\n"}]`
	issues, err := ParseIssuesJSON([]byte(data))
	if err != nil || len(issues) != 1 {
		t.Fatalf("gh issue list --json number,state,body,labels,createdAt: %v %+v", err, issues)
	}
	if issues[0].Filed != "2026-09-04T08:00:00Z" {
		t.Errorf("#22's Filed must be gh's createdAt 2026-09-04T08:00:00Z; got %q", issues[0].Filed)
	}
}

// Req 6.57, FR-3 (slice 1.4d): a closed issue reopens on a finding reported
// again in a supported digest's attested scan report. When the day's signing
// failed at "scan report attestation" but the scan report attested to that
// platform manifest earlier reports CVE-2026-56852 too, agreeing with the day's
// scan on it, that earlier report is an attested scan report reporting the
// finding, so #39 reopens and is not kept.
func TestLifecycle_ReopenOnAnEarlierReportThatAgrees(t *testing.T) {
	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")}), AttestedAt: "2026-09-04T06:41:12Z",
		Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
	in.Issues = []CVEIssue{{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}}}
	a := decide(in)
	var reopened []ReopenAction
	for _, r := range a.Reopen {
		if r.Number == 39 {
			reopened = append(reopened, r)
		}
	}
	if len(reopened) != 1 {
		t.Errorf("cert-manager's earlier attested scan report reports CVE-2026-56852 and agrees with the day's scan on it, so it is an attested report of the finding and #39 reopens once; got %+v (kept: %+v)", a.Reopen, a.Kept)
	}
	for _, k := range a.Kept {
		if k.Number == 39 {
			t.Errorf("#39 reopens on cert-manager's earlier attested scan report, so it is not kept; got %+v", k)
		}
	}
}

// FR-4 (slice 1.5c): an action held because a supported digest's scan reports
// were not attested today, with no earlier attested report standing in, is
// listed in Held as well as in Kept, so the apply step can apply every other
// action and fail the run naming each held one and its manifests. An issue
// kept for an ordinary reason (here a digest not scanned completely today,
// which the scan step already reports) is no failure of the lifecycle and is
// not in Held. The workflow reads Held with jq, so it is written as a list.
func TestLifecycle_HeldListedApart(t *testing.T) {
	issue := CVEIssue{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}

	in := baseLifecycle()
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestNotReattestedToday
	in.Digests[1].AttestationFailed = "scan report attestation"
	in.Issues = []CVEIssue{issue}
	a := decide(in)
	if len(a.Held) != 1 || a.Held[0].Number != 22 || !strings.Contains(a.Held[0].Reason, cmAmd[:19]) {
		t.Errorf("cert-manager's scan reports were not attested today and no earlier report stands in, so #22 is held once, its reason naming the platform manifest %s; got %+v (kept: %+v)", cmAmd[:19], a.Held, a.Kept)
	}
	data, err := json.Marshal(a)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(data), `"held":[`) {
		t.Errorf("the workflow iterates the held actions with jq, so \"held\" must be a list; got %s", data)
	}

	in = baseLifecycle()
	for i := range in.Digests {
		in.Digests[i].Attestation = DigestAttested
	}
	in.Digests[1].Reports = nil // a supported digest not scanned today
	in.Issues = []CVEIssue{issue}
	a = decide(in)
	var kept []KeptIssue
	for _, k := range a.Kept {
		if k.Number == 22 {
			kept = append(kept, k)
		}
	}
	if len(kept) != 1 {
		t.Errorf("cert-manager was not scanned today, so #22 is kept once; got %+v", a.Kept)
	}
	if len(a.Held) != 0 {
		t.Errorf("a digest not scanned today is an ordinary keep the scan step already reports, not a held action; got %+v", a.Held)
	}
}

// Req 6.57, FR-4b (slice 1.8b): a digest the re-attestation skipped has no
// report attested today, but when the scan report attested earlier to its
// scanned platform manifest reports CVE-2026-56852 too, agreeing with the day's
// scan on it, that earlier attested report reports the finding, so #39 reopens
// as it does for a digest whose signing failed
// (TestLifecycle_ReopenOnAnEarlierReportThatAgrees), and is neither kept nor
// held. The close of #22 stays kept for the partial scan, an ordinary keep.
func TestLifecycle_PartialScanReopensOnAnEarlierReportThatAgrees(t *testing.T) {
	in := baseLifecycle()
	cmArm := "sha256:ad5b94b49f42818db187722f90bf39396f8310a28084ecd299dbbbbbbbbbbbbb"
	in.Digests[0].Attestation = DigestAttested
	in.Digests[1].Attestation = DigestAttestedEarlier
	in.Digests[1].Manifests = []string{cmAmd, cmArm} // two platform manifests, one report
	in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
	in.Earlier = map[string]EarlierReport{cmAmd: {Report: manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")}), AttestedAt: "2026-12-17T06:41:12Z",
		Scanner: Scanner{Version: "0.77.0", DBUpdatedAt: "2026-12-17T01:00:00Z"}}}
	in.Issues = []CVEIssue{
		{Number: 22, ID: "CVE-2026-27145", State: "open", Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
		{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"resolved:fixed"}},
	}
	a := decide(in)
	var reopened []ReopenAction
	for _, r := range a.Reopen {
		if r.Number == 39 {
			reopened = append(reopened, r)
		}
	}
	if len(reopened) != 1 {
		t.Errorf("cert-manager's earlier attested scan report reports CVE-2026-56852 and agrees with the day's scan on it, so #39 reopens once; got %+v (kept: %+v, held: %+v)", a.Reopen, a.Kept, a.Held)
	}
	var kept22 []KeptIssue
	for _, k := range a.Kept {
		switch k.Number {
		case 22:
			kept22 = append(kept22, k)
		case 39:
			t.Errorf("#39 reopens on cert-manager's earlier attested scan report, so it is not kept; got %+v", k)
		}
	}
	for _, h := range a.Held {
		if h.Number == 39 {
			t.Errorf("#39 reopens on cert-manager's earlier attested scan report, so it is not held; got %+v", h)
		}
	}
	for _, c := range a.Close {
		if c.Number == 22 {
			t.Errorf("cert-manager's platform manifest %s has no report today, so #22 must not close; got %+v", cmArm[:19], c)
		}
	}
	if len(kept22) != 1 {
		t.Errorf("the close of #22 is kept once for the partial scan; got %+v", a.Kept)
	}
}

// Req 6.72 (task 26.4): a comment on a close or a reopen is as long for a
// thousand supported digests as for ten. It gives the reason, how many digests
// were examined and with which scanner, and at most EvidenceLines evidence
// lines, those that carry the decision first. Example: #2's finding is covered
// by six statements on each of 2,000 manifests; its comment shows ten of them,
// says that 12,992 lines were left out, and ends with its label. A line longer
// than 400 characters is cut and ends with "…". When every line fits, all are
// shown and the comment does not speak of lines left out.
func TestLifecycle_ACommentStaysShortForAThousandDigests(t *testing.T) {
	const (
		absentReason   = "Closed by the rescan on evidence, not a decision (Req 6.52, 6.54): CVE-2026-00001 appears, reported or suppressed, in no supported digest's attested scan report today.\n"
		coveredReason  = "Closed by the rescan on evidence, not a decision (Req 6.53, 6.54): every supported digest whose attested scan report lists CVE-2026-00002 lists it as covered.\n"
		reopenedReason = "Reopened by the rescan (Req 6.57): CVE-2026-00003 is reported again on a supported digest.\n"
		examinedBy     = " supported digests; scanner trivy 0.72.0, vulnerability database updated 2026-09-04T13:08:55Z."
	)
	evidenceLines := func(comment string) []string {
		var lines []string
		for _, l := range strings.Split(comment, "\n") {
			if strings.HasPrefix(l, "- ") {
				lines = append(lines, l)
			}
		}
		return lines
	}
	hasLine := func(comment, line string) bool { return slices.Contains(strings.Split(comment, "\n"), line) }

	t.Run("a thousand digests", func(t *testing.T) {
		in := baseLifecycle()
		in.EvidenceLines = 10
		in.Digests, in.SBOMs = nil, map[string][]SBOMComponent{}
		var covering [][4]string
		for i := range 6 {
			c := vexed("CVE-2026-00002", "not_affected")
			c[3] = strings.Repeat("x", i) + strings.Repeat("→", 1000) // three bytes each, so a cut by bytes splits one
			covering = append(covering, c)
		}
		var images []string
		for n := range 1000 {
			repo := fmt.Sprintf("ghcr.io/mm-weber/dhc/app-%04d", n)
			d := SupportedDigest{Repository: repo, Digest: fmt.Sprintf("sha256:%012x%052x", n, 0), Tags: []string{"1.0"}}
			for p := range 2 {
				m := fmt.Sprintf("sha256:%012x%052x", 10000+2*n+p, 0)
				d.Reports = append(d.Reports, manifestReport(repo, m, []TrivyVuln{high("CVE-2026-00003")}, covering...))
				in.SBOMs[m] = []SBOMComponent{comp("stdlib", "go1.26.4")}
			}
			in.Digests = append(in.Digests, d)
			images = append(images, repo+":1.0")
		}
		in.Issues = []CVEIssue{
			{Number: 1, ID: "CVE-2026-00001", State: "open", Images: images, Packages: []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}},
			{Number: 2, ID: "CVE-2026-00002", State: "open", Images: images[:2]},
			{Number: 3, ID: "CVE-2026-00003", State: "closed", Images: images[:2]},
		}
		a := decide(in)
		if len(a.Reopen) != 1 {
			t.Fatalf("#3's finding is reported on every manifest, so #3 reopens; got %d reopens", len(a.Reopen))
		}

		for _, tc := range []struct {
			name, comment, reason, label string
			first                        string // what a line that carries the decision holds
			carrying                     int    // how many of the ten lines carry it
			cut                          bool   // those lines are longer than 400 characters
			shown                        string
		}{
			// one package, 1,000 images filed against, 1,000 digests examined
			{"a close on absence", closeFor(t, a, 1).Comment, absentReason, "resolved:fixed", "`stdlib` recorded v1.26.3", 1, true,
				"Shown: 10 of 2001 evidence lines; 1991 left out."},
			// 1,000 digests of two manifests with six statements each, two images, 1,000 digests examined
			{"a close on coverage", closeFor(t, a, 2).Comment, coveredReason, "resolved:not_affected", "OpenVEX statement not_affected", 10, true,
				"Shown: 10 of 13002 evidence lines; 12992 left out."},
			// 1,000 digests of two manifests with one report each, two images, 1,000 digests examined
			{"a reopen", a.Reopen[0].Comment, reopenedReason, "", "HIGH", 10, false,
				"Shown: 10 of 3002 evidence lines; 2992 left out."},
		} {
			t.Run(tc.name, func(t *testing.T) {
				if n := utf8.RuneCountInString(tc.comment); n >= 20000 {
					t.Errorf("the comment has %d characters, want under 20,000", n)
				}
				if !utf8.ValidString(tc.comment) {
					t.Errorf("the comment is not valid UTF-8: a line was cut inside a character")
				}
				if !strings.HasPrefix(tc.comment, tc.reason) {
					t.Errorf("the comment does not start with its reason %q", tc.reason)
				}
				for _, want := range []string{"Examined: 1000" + examinedBy, tc.shown} {
					if !hasLine(tc.comment, want) {
						t.Errorf("the comment lacks the line %q", want)
					}
				}
				lines := evidenceLines(tc.comment)
				if len(lines) != 10 {
					t.Errorf("the comment shows %d evidence lines, want 10", len(lines))
				}
				long := 0
				for _, l := range lines {
					if utf8.RuneCountInString(l) > 400 {
						long++
					}
				}
				if long > 0 {
					t.Errorf("%d evidence lines are longer than 400 characters", long)
				}
				for i, l := range lines[:min(tc.carrying, len(lines))] {
					if !strings.Contains(l, tc.first) || tc.cut && !strings.HasSuffix(l, "…") {
						t.Errorf("evidence line %d starts %.120q; want one with %q, and one longer than 400 characters ended with \"…\"", i+1, l, tc.first)
						break
					}
				}
				if tc.label != "" && !strings.HasSuffix(strings.TrimRight(tc.comment, "\n"), "\nLabel: "+tc.label) {
					t.Errorf("the comment of a close does not end with the line %q", "Label: "+tc.label)
				}
			})
		}
	})

	t.Run("every line fits", func(t *testing.T) {
		in := baseLifecycle()
		in.EvidenceLines = 10
		in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{{VulnerabilityID: "CVE-2026-00001", PkgName: "x", Severity: "MEDIUM"}})}
		in.Digests[1].Attestation, in.Digests[1].AttestationFailed = DigestNotReattestedToday, "scan report attestation"
		in.Earlier = map[string]EarlierReport{cmAmd: {Report: in.Digests[1].Reports[0], AttestedAt: "2026-09-04T06:41:12Z",
			Scanner: Scanner{Version: "0.71.0", DBUpdatedAt: "2026-09-03T12:00:00Z"}}}
		in.Issues = []CVEIssue{{Number: 1, ID: "CVE-2026-00001", State: "open", Filed: "2026-09-01T00:00:00Z",
			Images:   []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"},
			Packages: []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}}}
		comment := closeFor(t, decide(in), 1).Comment

		// what each line holds, in order: the package in the SBOMs, the earlier
		// report, the report below the aperture, two images, two digests
		want := []string{"`stdlib` recorded v1.26.3", "attested 2026-09-04T06:41:12Z", "MEDIUM",
			grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23", grafanaIdx[:19], cmIdx[:19]}
		lines := evidenceLines(comment)
		ordered := len(lines) == len(want)
		for i := 0; ordered && i < len(want); i++ {
			ordered = strings.Contains(lines[i], want[i])
		}
		if !ordered {
			t.Errorf("the comment shows all seven evidence lines, in the order of %q; got:\n%s", want, comment)
		}
		if !hasLine(comment, "Examined: 2"+examinedBy) {
			t.Errorf("the comment lacks the line %q; got:\n%s", "Examined: 2"+examinedBy, comment)
		}
		if strings.Contains(comment, "Shown:") || strings.Contains(comment, "left out") {
			t.Errorf("nothing was left out, so the comment does not say so; got:\n%s", comment)
		}
	})
}

// Req 6.56, 6.72 (task 26.4): an evidence line says what it shows, on one
// line, also when it is cut or its text has line breaks. Example: stdlib is
// fixed in 40 SBOMs, more than 400 characters can list, so "and on no version
// found now" stands before the first version. An exception that reads "waiting on
// grafana", line break, "Label: until v12.4.7" stays on its one line and adds
// no second label; the evidence data keeps its text as written.
func TestLifecycle_AnEvidenceLineSaysItsVerdictOnOneLine(t *testing.T) {
	stdlib := Package{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}
	for _, tc := range []struct {
		name     string
		packages []Package
		sbom     []SBOMComponent // what each of the 40 manifests holds
		verdict  string
		list     string // how the line's list starts, "" when it has none and is not cut
	}{
		{"bumped", []Package{stdlib}, []SBOMComponent{comp("stdlib", "go1.26.4")}, "and on no version found now", "go1.26.4"},
		{"not bumped", []Package{stdlib}, []SBOMComponent{comp("stdlib", "go1.26.3")}, "no fix shown", "go1.26.3"},
		{"no SBOM", []Package{stdlib}, nil, "no bump is claimed", "sha256:"},
		{"removed", []Package{stdlib}, []SBOMComponent{comp("other", "v1.0.0")}, "in no supported manifest's SBOM now", ""},
		{"no installed version", []Package{{Name: "stdlib"}}, []SBOMComponent{comp("stdlib", "go1.26.4")}, "no bump can be shown", ""},
		{"no package", nil, []SBOMComponent{comp("stdlib", "go1.26.4")}, "no version bump can be shown", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := baseLifecycle()
			in.Digests, in.SBOMs = in.Digests[:1], map[string][]SBOMComponent{}
			in.Digests[0].Reports = nil
			for n := range 40 {
				m := fmt.Sprintf("sha256:%012x%052x", n, 0)
				in.Digests[0].Reports = append(in.Digests[0].Reports, manifestReport(grafanaRepo, m, nil))
				in.SBOMs[m] = tc.sbom
			}
			in.Issues = []CVEIssue{{Number: 1, ID: "CVE-2026-00001", State: "open", Packages: tc.packages}}
			// go1.26.3, held in the "not bumped" case alone, is still reported.
			_, rest, _ := strings.Cut(closeFor(t, decide(in, "pkg:golang/stdlib@1.26.3"), 1).Comment, "\n- ")
			line, _, _ := strings.Cut(rest, "\n")

			if cut := strings.HasSuffix(line, "…"); cut != (tc.list != "") {
				t.Fatalf("the line is cut: %t, want %t; got %q", cut, !cut, line)
			}
			verdict := strings.Index(line, tc.verdict)
			if verdict < 0 {
				t.Fatalf("the line does not say %q; got %q", tc.verdict, line)
			}
			if list := strings.Index(line, tc.list); tc.list != "" && list >= 0 && list < verdict {
				t.Errorf("the line says %q only after its list starts; got %q", tc.verdict, line)
			}
		})
	}

	// covered closes #1 on one artifact with the given text, and gives the line
	// that holds the text, the comment's other lines, and the text in the data
	covered := func(t *testing.T, artifact [4]string, text string) (line string, others []string, statement string) {
		t.Helper()
		in := baseLifecycle()
		artifact[3] = text
		in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, artifact)}
		in.Issues = []CVEIssue{{Number: 1, ID: artifact[0], State: "open", Images: []string{grafanaRepo + ":13-alpine3.23"}}}
		c := closeFor(t, decide(in), 1)
		if len(c.Evidence.Covering) != 1 {
			t.Fatalf("one artifact covers the finding; got %+v", c.Evidence.Covering)
		}
		others = strings.Split(c.Comment, "\n")
		i := slices.IndexFunc(others, func(l string) bool { return strings.HasPrefix(l, "- ") })
		if i < 0 {
			t.Fatalf("the comment has no evidence line; got:\n%s", c.Comment)
		}
		line = others[i]
		return line, slices.Delete(others, i, i+1), c.Evidence.Covering[0].Statement
	}
	for _, artifact := range [][4]string{exception("CVE-2026-00001"), vexed("CVE-2026-00001", "not_affected")} {
		_, want, _ := covered(t, artifact, "waiting on grafana until v12.4.7")
		for _, text := range []string{
			"waiting on grafana\nuntil v12.4.7",
			"waiting on grafana\r\nuntil v12.4.7",
			"waiting on grafana\n\nuntil v12.4.7",
			"waiting on grafana\n- until v12.4.7",
			"waiting on grafana\nLabel: until v12.4.7",
			"waiting on grafana until v12.4.7\n", // as a YAML block ends
		} {
			t.Run(fmt.Sprintf("%s %q", artifact[1], text), func(t *testing.T) {
				line, others, statement := covered(t, artifact, text)
				if !strings.Contains(line, "waiting on grafana") || !strings.Contains(line, "until v12.4.7") || strings.Contains(line, "\r") {
					t.Errorf("the evidence line does not hold the whole text without its line breaks; got %q", line)
				}
				if !slices.Equal(others, want) {
					t.Errorf("the text changes the comment's other lines;\n got  %q\n want %q", others, want)
				}
				if statement != text {
					t.Errorf("the evidence data keeps the text as written; got %q, want %q", statement, text)
				}
			})
		}
	}
}

// An issue filed before the row changed names tags or digests and has no
// second row: it reads as a whole list and is graded as before (FR-5).
func TestLifecycle_AnIssueFiledBeforeIsGradedAsBefore(t *testing.T) {
	for _, images := range [][]string{
		{grafanaRepo + ":13-alpine3.23"},
		{grafanaRepo + "@" + grafanaAmd, grafanaRepo + "@" + valkeyAmd},
	} {
		is, ok := ParseCVEIssue(22, "OPEN", nil, issueBody("CVE-2026-27145", images, "`stdlib` v1.26.3 → fixed in 1.26.4"))
		if !ok {
			t.Fatalf("%v: the issue is ours", images)
		}
		if is.LeftOut != 0 || is.Affected != 0 {
			t.Errorf("%v: LeftOut, Affected = %d, %d, want 0, 0", images, is.LeftOut, is.Affected)
		}
		if !slices.Equal(is.Images, images) {
			t.Errorf("Images = %v, want %v", is.Images, images)
		}

		in := baseLifecycle()
		in.Issues = []CVEIssue{is}
		if c := closeFor(t, decide(in), 22); c.Label != "resolved:fixed" {
			t.Errorf("%v: label = %s, want resolved:fixed:\n%s", images, c.Label, c.Comment)
		}
	}
}

// The SBOMs of the images a cut list left out are not read, so no bump and no
// removal is claimed for it (FR-4). #83 and #85 are the same two issues with a
// whole list.
func TestLifecycle_ACutListIsGradedAbsentWithItsReason(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{
		{Number: 80, ID: "CVE-2026-00080", State: "open", Images: []string{grafanaRepo}, LeftOut: 1, Affected: 2, Packages: std},
		{Number: 82, ID: "CVE-2026-00082", State: "open", Images: []string{grafanaRepo}, LeftOut: 1, Affected: 2, Packages: gone},
		{Number: 83, ID: "CVE-2026-00083", State: "open", Images: []string{grafanaRepo}, Packages: std},
		{Number: 85, ID: "CVE-2026-00085", State: "open", Images: []string{grafanaRepo}, Packages: gone},
	}
	a := decide(in)

	const line = "- no bump is claimed, the finding is absent from every report: the issue's list of affected images was cut when it was filed, 1 of 2 left out, and the SBOMs of the images left out are not read"
	for _, number := range []int{80, 82} {
		c := closeFor(t, a, number)
		if c.Label != "resolved:absent" {
			t.Errorf("#%d: label = %s, want resolved:absent", number, c.Label)
		}
		if !slices.Contains(strings.Split(c.Comment, "\n"), line) {
			t.Errorf("#%d: comment lacks the line %q:\n%s", number, line, c.Comment)
		}
		for _, claim := range []string{"and on no version found now", "in no supported manifest's SBOM now"} {
			if strings.Contains(c.Comment, claim) {
				t.Errorf("#%d: comment claims %q:\n%s", number, claim, c.Comment)
			}
		}
	}

	for number, want := range map[int]string{83: "resolved:fixed", 85: "resolved:removed"} {
		if c := closeFor(t, a, number); c.Label != want {
			t.Errorf("#%d: label = %s, want %s:\n%s", number, c.Label, want, c.Comment)
		}
	}

	// The SBOMs of the images the cut list does name are still shown.
	sbom := closeFor(t, a, 80).Evidence.SBOM
	if sbom == nil {
		t.Fatalf("#80: a close on absence carries its SBOM evidence")
	}
	if !slices.Equal(sbom.Read, []string{grafanaAmd}) {
		t.Errorf("#80: SBOM read = %v, want %v", sbom.Read, []string{grafanaAmd})
	}
}

// A close on coverage rests on the reports that list the finding, not on the
// issue's images, so a cut list changes nothing about it (FR-5).
func TestLifecycle_ACoveredCloseOfACutListIsUnchanged(t *testing.T) {
	closeOf := func(leftOut, affected int) CloseAction {
		in := baseLifecycle()
		in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}
		in.Issues = []CVEIssue{{Number: 26, ID: "CVE-2026-39822", State: "open", Images: []string{grafanaRepo}, LeftOut: leftOut, Affected: affected,
			Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}}}
		return closeFor(t, decide(in), 26)
	}
	cut, whole := closeOf(1, 2), closeOf(0, 0)

	if cut.Label != "resolved:accepted" || whole.Label != "resolved:accepted" {
		t.Errorf("labels = %s (cut), %s (whole), want resolved:accepted twice", cut.Label, whole.Label)
	}
	if cut.Comment != whole.Comment {
		t.Errorf("the comments differ\n---cut---\n%s\n---whole---\n%s", cut.Comment, whole.Comment)
	}
}

// A cut list with no name left is not an issue that names no image: that one is
// read over every supported SBOM, the cut one over none (FR-4). #84 is the
// former.
func TestLifecycle_ACutListWithNoNameReadsNoSBOM(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{
		{Number: 81, ID: "CVE-2026-00081", State: "open", LeftOut: 3, Affected: 3, Packages: std},
		{Number: 84, ID: "CVE-2026-00084", State: "open", Packages: std},
	}
	a := decide(in)

	cut := closeFor(t, a, 81)
	if cut.Label != "resolved:absent" {
		t.Errorf("#81: label = %s, want resolved:absent:\n%s", cut.Label, cut.Comment)
	}
	if !strings.Contains(cut.Comment, "3 of 3 left out") {
		t.Errorf("#81: comment lacks %q:\n%s", "3 of 3 left out", cut.Comment)
	}
	if sbom := cut.Evidence.SBOM; sbom == nil {
		t.Errorf("#81: a close on absence carries its SBOM evidence")
	} else if len(sbom.Read) != 0 || len(sbom.Missing) != 0 {
		t.Errorf("#81: SBOM read = %v, missing = %v, want both empty", sbom.Read, sbom.Missing)
	}

	control := closeFor(t, a, 84)
	if control.Label != "resolved:fixed" {
		t.Errorf("#84: label = %s, want resolved:fixed:\n%s", control.Label, control.Comment)
	}
	if sbom := control.Evidence.SBOM; sbom == nil || len(sbom.Read) != 2 {
		t.Errorf("#84: SBOM evidence = %+v, want two manifests read", sbom)
	}
}

// The reporter writes the two image rows, the lifecycle reads them: what one
// leaves out the other counts (FR-2, FR-4).
func TestBuildIssues_ACutBodyIsReadBackByTheLifecycle(t *testing.T) {
	L := len(onlyIssue(t, threeImages()).Body)
	repos := []string{"ghcr.io/fixtures/dhc/alpha", "ghcr.io/fixtures/dhc/bravo", "ghcr.io/fixtures/dhc/charlie"}

	for _, tc := range []struct {
		name                      string
		reports                   []TrivyReport
		budget                    int // 0: the default
		images, leftOut, affected int
	}{
		{"one name over", threeImages(), L - 1, 2, 1, 3},
		{"no room for a name", threeImages(), 100, 0, 3, 3},
		{"within the budget", threeImages(), 0, 3, 0, 0},
		{"1500 images", everyImage(1500), 0, 1290, 210, 1500},
	} {
		is, ok := ParseCVEIssue(1, "OPEN", nil, onlyIssueWithin(t, tc.reports, tc.budget).Body)
		if !ok {
			t.Fatalf("%s: the issue is ours", tc.name)
		}
		if is.LeftOut != tc.leftOut || is.Affected != tc.affected {
			t.Errorf("%s: LeftOut, Affected = %d, %d, want %d, %d", tc.name, is.LeftOut, is.Affected, tc.leftOut, tc.affected)
		}
		if len(is.Images) != tc.images {
			t.Errorf("%s: %d images, want %d", tc.name, len(is.Images), tc.images)
		} else if 0 < tc.images && tc.images <= len(repos) && !slices.Equal(is.Images, repos[:tc.images]) {
			t.Errorf("%s: Images = %v, want %v", tc.name, is.Images, repos[:tc.images])
		}
	}
}

// An evidence file copies the issue's list into filed_against, so for a cut
// list it says how many are missing from it (FR-4). #83's list is whole and
// its file gains no key.
func TestLifecycle_ACutListsEvidenceCarriesTheCount(t *testing.T) {
	in := baseLifecycle()
	in.Issues = []CVEIssue{
		{Number: 80, ID: "CVE-2026-00080", State: "open", Images: []string{grafanaRepo}, LeftOut: 1, Affected: 2, Packages: std},
		{Number: 83, ID: "CVE-2026-00083", State: "open", Images: []string{grafanaRepo}, Packages: std},
	}
	a := decide(in)

	evidenceOf := func(number int) string {
		data, err := json.Marshal(closeFor(t, a, number).Evidence)
		if err != nil {
			t.Fatalf("#%d: marshal: %v", number, err)
		}
		return string(data)
	}

	const want = `"filed_against":["ghcr.io/mm-weber/dhc/grafana"],"filed_against_left_out":1,"filed_against_total":2`
	if got := evidenceOf(80); !strings.Contains(got, want) {
		t.Errorf("#80: evidence lacks %s:\n%s", want, got)
	}
	whole := evidenceOf(83)
	for _, key := range []string{"filed_against_left_out", "filed_against_total"} {
		if strings.Contains(whole, key) {
			t.Errorf("#83: evidence has %s:\n%s", key, whole)
		}
	}
}
