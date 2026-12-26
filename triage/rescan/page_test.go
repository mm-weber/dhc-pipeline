package rescan

import (
	"fmt"
	"html"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"
)

// The catalogue site (Req 6.61; tasks 15.8, 26.1): an index with the counts,
// revocations and support statement, and a page per definition with its card
// and clocks. Every number on them is the JSON's or a count over it.

// The status test's repository and digest constants are reused; the compat
// digest is the one the valkey chart's variant publishes beside it.
const pageValkey = valkeyRepo

func pageStatus() StatusData {
	yes, no := true, false
	return StatusData{
		SchemaVersion: 1, GeneratedAt: "2026-09-09", Run: "https://github.com/mm-weber/dhc-pipeline/actions/runs/7",
		Policy: StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14},
		Repositories: []RepoStatus{
			{Repository: grafanaRepo, Digests: []DigestStatus{
				{Digest: grafanaIdx, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"}, Platforms: []string{"linux/amd64", "linux/arm64"}, Scanned: true, Document: true, Admitted: &yes}}},
			{Repository: pageValkey, Digests: []DigestStatus{
				{Digest: valkeyIdx, Tags: []string{"9-alpine3.23"}, Platforms: []string{"linux/amd64"}, Scanned: true, Document: true, Admitted: &no},
				{Digest: compatIdx, Tags: []string{"9-alpine3.23-compat"}, Platforms: []string{"linux/amd64"}, Scanned: false, Document: true}}},
		},
		Findings: []FindingClock{
			{Repository: grafanaRepo, ID: "CVE-2026-1", Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(8), CeilingDays: days(90)},
			{Repository: grafanaRepo, ID: "CVE-2026-2", Severity: "CRITICAL", KEV: true, Digests: []string{grafanaIdx}, Status: "undecided", FirstSeen: "2026-08-01T00:00:00Z", AgeDays: days(39), CeilingDays: days(14), OverCeiling: true},
			{Repository: grafanaRepo, ID: "CVE-2026-3", Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "decided", Decision: "affected", FirstSeen: "2026-09-01T00:00:00Z", Decided: "2026-09-03T00:00:00Z", DaysToDecision: days(2)},
			{Repository: grafanaRepo, ID: "CVE-2026-4", Severity: "HIGH", Status: "fixed", FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)},
			{Repository: pageValkey, ID: "CVE-2026-5", Severity: "HIGH", Digests: []string{compatIdx}, Status: "decided", Decision: "not_affected", FirstSeen: "2026-09-01T00:00:00Z", Decided: "2026-09-01T00:00:00Z", DaysToDecision: days(0)},
			{Repository: pageValkey, ID: "CVE-2026-6", Severity: "HIGH", Status: "decided", Decision: "affected", FirstSeen: "2026-09-01T00:00:00Z", Decided: "2026-09-02T00:00:00Z", DaysToDecision: days(1)},
		},
		Aggregates:     StatusAggregates{Findings: 5, Undecided: 2, OverCeiling: 1, Decided: 2, Fixed: 1, OldestUndecidedDays: days(39)},
		Revocations:    []Revocation{{Image: pageValkey, Digest: "sha256:" + strings.Repeat("c", 64), Reason: "withdrawn <b>", Replacement: "none", Withdrawal: "delete-version", Advisory: "https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-1111-2222-3333", Date: "2026-09-07"}},
		Support:        &SupportStatement{SupportedSet: "the digests each definition's current tags: reference", Superseded: "scanned and attested daily; outside issue scope"},
		SupersededTags: 3,
	}
}

func pageDefinitions() []Definition {
	return []Definition{
		{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13-alpine3.23", "13.1.5-alpine3.23"}},
		{Name: "valkey", Active: true, Repository: pageValkey, Tags: []string{"9-alpine3.23"}},
		{Name: "valkey-compat", Active: false, Repository: pageValkey, Tags: []string{"9-alpine3.23-compat", "9.1-alpine3.23-compat"}},
	}
}

// definitionPage is the named definition's page, drawn from its own file as
// the command draws it.
func definitionPage(t *testing.T, s StatusData, defs []Definition, name string, expiries []Expiry) string {
	t.Helper()
	at := slices.IndexFunc(defs, func(d Definition) bool { return d.Name == name })
	if at < 0 {
		t.Fatalf("%s is not among the definitions", name)
	}
	files := SplitStatus(s, defs)
	return RenderDefinitionPage(IndexStatus(s, files), files[at], defs[at], expiries)
}

func TestBuildPage_OneCardPerDefinition(t *testing.T) {
	p := BuildPage(pageStatus(), pageDefinitions(), []Expiry{
		{Definition: "grafana", Message: "CVE-2026-3 expires in 9 days (2026-09-18)"},
		{Definition: "valkey-compat", Lapsed: true, Message: "CVE-2026-9 has lapsed: expired_at 2026-09-01 is the first day without coverage"},
	})
	if len(p.Cards) != 3 || p.Cards[0].Name != "grafana" || p.Cards[2].Name != "valkey-compat" {
		t.Fatalf("one card per definition, declared order: %+v", p.Cards)
	}
	g := p.Cards[0]
	if !g.Active || len(g.Digests) != 1 || g.Digests[0].Digest != grafanaIdx || len(g.Digests[0].Platforms) != 2 || g.Digests[0].Admitted == nil || !*g.Digests[0].Admitted {
		t.Errorf("the card carries the repository's digests its tags reference, with platforms and the admission verdict: %+v", g.Digests)
	}
	if len(g.Severities) != 2 || g.Severities[0].Severity != "CRITICAL" || g.Severities[0].Count != 1 || g.Severities[0].OverCeiling != 1 ||
		g.Severities[1].Severity != "HIGH" || g.Severities[1].Count != 2 || g.Severities[1].Undecided != 1 {
		t.Errorf("findings by aperture severity, fixed ones left out, undecided and over-ceiling counted: %+v", g.Severities)
	}
	if g.Undecided != 2 || g.OverCeiling != 1 || g.Fixed != 1 {
		t.Errorf("the card's totals: %+v", g)
	}
	if len(g.Expiries) != 1 || g.Expiries[0].Message != "CVE-2026-3 expires in 9 days (2026-09-18)" {
		t.Errorf("lapsing exceptions attributed by the exception file's name: %+v", g.Expiries)
	}
	// The shared repository: the compat card carries only the digest its own
	// tags reference, and only the findings on that digest.
	v, c := p.Cards[1], p.Cards[2]
	if len(v.Digests) != 1 || v.Digests[0].Digest != valkeyIdx || v.Digests[0].Admitted == nil || *v.Digests[0].Admitted {
		t.Errorf("valkey's card: its own digest, not admitted today: %+v", v.Digests)
	}
	if len(c.Digests) != 1 || c.Digests[0].Digest != compatIdx || c.Digests[0].Admitted != nil || c.Digests[0].Scanned {
		t.Errorf("valkey-compat's card: its own digest, admission not checked, not scanned: %+v", c.Digests)
	}
	if c.Active || len(c.Unpublished) != 1 || c.Unpublished[0] != "9.1-alpine3.23-compat" {
		t.Errorf("inactive, with the declared tag no digest carries today listed: %+v", c)
	}
	if v.Severities[1].Count != 1 || c.Severities[1].Count != 2 || c.Fixed != 0 {
		t.Errorf("findings attributed by digest; one naming no digest is the repository's and shows on both cards: valkey %+v, compat %+v", v.Severities, c.Severities)
	}
	if len(c.Expiries) != 1 || !c.Expiries[0].Lapsed {
		t.Errorf("a lapsed exception is carried as lapsed: %+v", c.Expiries)
	}
}

// The index and the definitions' pages show together what the one catalogue
// page showed, each value on the page it belongs to.
func TestRenderPages_ShowTheDataAndNothingElse(t *testing.T) {
	s, defs := pageStatus(), pageDefinitions()
	expiries := []Expiry{{Definition: "grafana", Message: "CVE-2026-3 expires in 9 days (2026-09-18) <script>x</script>"}}
	every := []string{
		"<!doctype html>",
		"generated 2026-09-09",
		`href="https://github.com/mm-weber/dhc-pipeline/actions/runs/7"`,
		"aperture CRITICAL, HIGH", "CRITICAL 30 days", "HIGH 90 days", "KEV 14 days",
	}
	for _, c := range []struct {
		name, page string
		want       []string
	}{
		{"index", RenderIndexPage(IndexStatus(s, SplitStatus(s, defs)), defs), []string{
			"<title>dhc catalogue</title>",
			"The supported set is the digests each definition&#39;s current tags: reference",
			"scanned and attested daily; outside issue scope",
			"3 superseded tag",
			"<td>active</td>", "<td>inactive</td>",
			"undecided 2", "over ceiling 1", "fixed 1",
			"withdrawn &lt;b&gt;", "GHSA-1111-2222-3333",
			`href="index.json"`,
		}},
		{"grafana", definitionPage(t, s, defs, "grafana", expiries), []string{
			`<h2 id="grafana">grafana</h2>`, ">active<",
			"13-alpine3.23", "13.1.5-alpine3.23", "sha256:837727cbdb70", "linux/amd64, linux/arm64",
			"scanned", "attested", "admitted by the verification policy",
			"CRITICAL 1", "HIGH 2", "undecided 2", "over ceiling 1", "fixed 1",
			"CVE-2026-3 expires in 9 days (2026-09-18) &lt;script&gt;x&lt;/script&gt;",
			"<td>CVE-2026-2</td>", "39 / 14",
			`href="grafana.json"`,
		}},
		{"valkey", definitionPage(t, s, defs, "valkey", expiries), []string{"not admitted"}},
		{"valkey-compat", definitionPage(t, s, defs, "valkey-compat", expiries), []string{
			`<h2 id="valkey-compat">valkey-compat</h2>`, ">inactive<",
			"admission not checked",
			`declared, no digest today: <span class="mono">9.1-alpine3.23-compat</span>`,
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			for _, want := range slices.Concat(every, c.want) {
				if !strings.Contains(c.page, want) {
					t.Errorf("page lacks %q", want)
				}
			}
			if strings.Contains(c.page, "<script") {
				t.Errorf("the page runs no code and every message is escaped")
			}
			if strings.Contains(c.page, "http://") || strings.Count(c.page, "https://") != strings.Count(c.page, `href="https://`) {
				t.Errorf("the page loads nothing from anywhere: every https:// is a link, not a resource")
			}
		})
	}
}

func TestRenderIndexPage_NoDefinitionsIsNamed(t *testing.T) {
	s := pageStatus()
	const named = "no definitions were listed"
	if html := RenderIndexPage(IndexStatus(s, SplitStatus(s, nil)), nil); !strings.Contains(html, named) {
		t.Errorf("an empty definitions list is named on the page, not an empty table")
	}
	if html := RenderIndexPage(IndexStatus(s, SplitStatus(s, pageDefinitions())), pageDefinitions()); strings.Contains(html, named) {
		t.Errorf("a page with definitions does not say none were listed")
	}
}

// The package of each row (owner's decision of 2026-11-29: one row per
// repository, finding id and package): both tables carry a Package column
// directly after the finding id, showing the package identity without its
// leading "pkg:" and "n/a" for a row whose report named no package. Two
// packages of one id are two table rows, and the cards count rows, so the
// same id under investigation on two packages counts twice.
func TestRenderPage_ShowsThePackageOfEachRow(t *testing.T) {
	s := StatusData{
		SchemaVersion: 1, GeneratedAt: "2026-09-09",
		Policy: StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14},
		Repositories: []RepoStatus{
			{Repository: grafanaRepo, Digests: []DigestStatus{{Digest: grafanaIdx, Tags: []string{"13-alpine3.23"}, Scanned: true, Document: true}}}},
		Findings: []FindingClock{
			{Repository: grafanaRepo, ID: "CVE-2026-7", Package: "pkg:golang/stdlib", Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "undecided", FirstSeen: "2026-09-01T00:00:00Z", AgeDays: days(8), CeilingDays: days(90)},
			{Repository: grafanaRepo, ID: "CVE-2026-7", Package: "pkg:apk/alpine/openssl", Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "undecided", FirstSeen: "2026-09-05T00:00:00Z", AgeDays: days(4), CeilingDays: days(90)},
			{Repository: grafanaRepo, ID: "CVE-2026-8", Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "decided", Decision: "affected", FirstSeen: "2026-09-01T00:00:00Z", Decided: "2026-09-03T00:00:00Z", DaysToDecision: days(2)},
			{Repository: grafanaRepo, ID: "CVE-2026-9", Package: "pkg:golang/github.com/getkin/kin-openapi", Severity: "HIGH", Status: "fixed", FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)},
			{Repository: grafanaRepo, ID: "CVE-2026-10", Severity: "HIGH", Status: "fixed", FirstSeen: "2026-08-01T00:00:00Z", Fixed: "2026-08-11", DaysToFix: days(10)},
		},
	}
	defs := []Definition{{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13-alpine3.23"}}}
	p := BuildPage(s, defs, nil)

	// The control: counts are per row. One id on two packages, both
	// undecided, is two findings on the card, beside the row without a package.
	g := p.Cards[0]
	if g.Severities[1].Severity != "HIGH" || g.Severities[1].Count != 3 || g.Severities[1].Undecided != 2 || g.Undecided != 2 || g.Fixed != 2 {
		t.Errorf("the card counts rows, two packages of one id counting twice: %+v", g)
	}

	html := definitionPage(t, s, defs, "grafana", nil)
	if got := strings.Count(html, "<th>Finding</th><th>Package</th>"); got != 2 {
		t.Errorf("the open and the fixed table each carry a Package column directly after the finding id: found %d of 2", got)
	}
	for _, want := range []string{
		// Two packages of one id are two rows, each naming its package.
		"<td>CVE-2026-7</td><td>golang/stdlib</td>",
		"<td>CVE-2026-7</td><td>apk/alpine/openssl</td>",
		// A row without a package says so.
		"<td>CVE-2026-8</td><td>n/a</td>",
		// The fixed table, the same two cases.
		"<td>CVE-2026-9</td><td>golang/github.com/getkin/kin-openapi</td>",
		"<td>CVE-2026-10</td><td>n/a</td>",
	} {
		if !strings.Contains(html, want) {
			t.Errorf("page lacks %q", want)
		}
	}
	if strings.Contains(html, "pkg:") {
		t.Errorf("the package is shown without its leading \"pkg:\"")
	}
	if got := strings.Count(html, "<td>CVE-2026-7</td>"); got != 2 {
		t.Errorf("two packages of one id render as two table rows: found %d", got)
	}
}

// The card draws each digest's attestation word (F69, Req 6.64; task 17), not
// a yes or no read from whether a document was compiled today. grafana 13.1.2
// (sha256:9f8e...) whose arm64 scan failed was skipped by the re-attestation
// with an OpenVEX attestation shown on it: it reads "not scanned, attested
// earlier, not re-checked today", never "not attested".
func TestRenderDefinitionPage_DrawsTheAttestationOfEachDigest(t *testing.T) {
	const skipped = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
	s := StatusData{
		SchemaVersion: 1, GeneratedAt: "2026-12-05",
		Policy: StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14},
		Repositories: []RepoStatus{
			{Repository: grafanaRepo, Digests: []DigestStatus{{Digest: skipped, Tags: []string{"13.1.2-alpine3.23"}, Platforms: []string{"linux/amd64", "linux/arm64"},
				Scanned: false, Document: false, Attestation: "attested earlier, not re-checked today"}}}},
	}
	defs := []Definition{{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.2-alpine3.23"}}}
	p := BuildPage(s, defs, nil)
	if len(p.Cards) != 1 || len(p.Cards[0].Digests) != 1 || p.Cards[0].Digests[0].Attestation != "attested earlier, not re-checked today" {
		t.Fatalf("the card digest carries the status's attestation: %+v", p.Cards)
	}
	html := definitionPage(t, s, defs, "grafana", nil)
	if !strings.Contains(html, "attested earlier, not re-checked today") {
		t.Errorf("the skipped digest reads \"attested earlier, not re-checked today\" on its card")
	}
	if strings.Contains(html, ">not attested<") {
		t.Errorf("a digest the registry shows attested is not drawn as \"not attested\"")
	}
}

// Each attestation word is drawn in its style (F69, Req 6.64; review of PR
// C): a digest re-attested today reads "attested" in the green style, and a
// digest whose re-attestation failed reads "not re-attested today" with the
// step that failed, in the red style. Status data written before F69 has no
// "attestation" on its digests and is drawn from "document" as before:
// "attested" green, "not attested" red. Example: grafana@sha256:837727...
// re-attested today; valkey@sha256:1a2b... failed at the compile step.
func TestRenderDefinitionPage_DrawsEachAttestationWordInItsStyle(t *testing.T) {
	policy := StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14}
	defs := []Definition{
		{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.5-alpine3.23"}},
		{Name: "valkey", Active: true, Repository: valkeyRepo, Tags: []string{"9-alpine3.23"}},
	}
	today := StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-05", Policy: policy,
		Repositories: []RepoStatus{
			{Repository: grafanaRepo, Digests: []DigestStatus{{Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Platforms: []string{"linux/amd64", "linux/arm64"},
				Scanned: true, Document: true, Attestation: "attested"}}},
			{Repository: valkeyRepo, Digests: []DigestStatus{{Digest: failedValkeyIdx, Tags: []string{"9-alpine3.23"}, Platforms: []string{"linux/amd64"},
				Scanned: true, Document: false, Attestation: "not re-attested today", AttestationFailed: "compile"}}}}}
	// the same two digests as data written before F69 carries them: no
	// "attestation" key, only "document"
	before, err := ParseStatus([]byte(`{"schema_version":1,"generated_at":"2026-11-20",` +
		`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[` +
		`{"repository":"` + grafanaRepo + `","digests":[{"digest":"` + grafanaIdx + `","tags":["13.1.5-alpine3.23"],"platforms":["linux/amd64","linux/arm64"],"scanned":true,"document":true}]},` +
		`{"repository":"` + valkeyRepo + `","digests":[{"digest":"` + failedValkeyIdx + `","tags":["9-alpine3.23"],"platforms":["linux/amd64"],"scanned":true,"document":false}]}],` +
		`"findings":[],"aggregates":{"findings":0,"undecided":0,"over_ceiling":0,"decided":0,"fixed":0}}`))
	if err != nil {
		t.Fatal(err)
	}
	// line is one digest's line on its card, from its short digest to the
	// end of the list item
	line := func(t *testing.T, html, digest string) string {
		t.Helper()
		at := strings.Index(html, shortDigest(digest))
		if at < 0 {
			t.Fatalf("%s is not drawn on the page", digest)
		}
		end := strings.Index(html[at:], "</li>")
		if end < 0 {
			t.Fatalf("the line of %s does not end", digest)
		}
		return html[at : at+end]
	}
	for _, c := range []struct {
		name   string
		s      StatusData
		def    string
		digest string
		want   string
	}{
		{"re-attested today: attested, green", today, "grafana", grafanaIdx, `<span class="yes">attested</span>`},
		{"failed at the compile step: not re-attested today (compile), red", today, "valkey", failedValkeyIdx, `<span class="no">not re-attested today (compile)</span>`},
		{"before F69, a document: attested, green", before, "grafana", grafanaIdx, `<span class="yes">attested</span>`},
		{"before F69, no document: not attested, red", before, "valkey", failedValkeyIdx, `<span class="no">not attested</span>`},
	} {
		t.Run(c.name, func(t *testing.T) {
			got := line(t, definitionPage(t, c.s, defs, c.def, nil), c.digest)
			if !strings.Contains(got, c.want) {
				t.Errorf("%s is drawn %s; got %q", c.digest, c.want, got)
			}
		})
	}
}

// A removed repository's row is on no list and on no card of the catalogue
// page (Req 6.68, added 2026-12-06; PR G item 39). The status issue lists such
// a row apart, folded; the page shows it nowhere: neither among the open
// findings nor among the fixed ones, and no card counts it. A card is a
// definition and a repository on the removed list has none, so the case is
// built with a definition still naming the repository: the removed row names
// no digest, and a row naming no digest counts on every card of its
// repository, so only its status keeps it off that card. Example: drill-app,
// on the removed list since 2026-11-08, has CVE-2025-30204 (HIGH, golang-jwt)
// first seen 2026-10-18; on 2027-01-20 its row reads removed, and the page
// lists it nowhere and counts it on no card, while grafana's undecided finding
// of the day is listed and counted as before. The control: the same row
// reading undecided is in the open list and on the card.
func TestBuildPage_ARemovedRowIsOnNoListAndNoCard(t *testing.T) {
	const (
		// on the removed list since 2026-11-08
		drill       = "ghcr.io/mm-weber/dhc-copy/drill-app"
		removed     = "CVE-2025-30204" // HIGH, golang-jwt, first seen 2026-10-18
		jwt         = "pkg:golang/github.com/golang-jwt/jwt/v5"
		grafanaOpen = "CVE-2026-100360" // in grafana's report today, undecided since 2027-01-10
	)
	defs := []Definition{
		{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.5-alpine3.23"}},
		// a definition still naming drill-app's repository: the card that could count the row
		{Name: "drill-app", Active: false, Repository: drill, Tags: []string{"0-alpine3.23"}},
	}
	// build returns the view and the definitions' pages, in the order of defs
	build := func(status string) (Page, []string) {
		s := StatusData{
			SchemaVersion: 1, GeneratedAt: "2027-01-20T06:00:00Z",
			Policy: StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14},
			Repositories: []RepoStatus{
				{Repository: grafanaRepo, Digests: []DigestStatus{{Digest: grafanaIdx, Tags: []string{"13.1.5-alpine3.23"}, Platforms: []string{"linux/amd64", "linux/arm64"},
					Scanned: true, Document: true, Attestation: "attested"}}}},
			Findings: []FindingClock{
				{Repository: grafanaRepo, ID: grafanaOpen, Severity: "HIGH", Digests: []string{grafanaIdx}, Status: "undecided",
					FirstSeen: "2027-01-10T00:00:00Z", AgeDays: days(10), CeilingDays: days(90)},
				// as BuildStatus carries a removed row: no digest, no age, no ceiling
				{Repository: drill, ID: removed, Package: jwt, Severity: "HIGH", Status: status, FirstSeen: "2026-10-18T00:00:00Z",
					Attested: &AttestedDecision{Status: "under_investigation", Summary: "undecided, awaiting a triage decision"}},
			},
			Aggregates: StatusAggregates{Findings: 1, Undecided: 1, OldestUndecidedDays: days(10)},
		}
		p := BuildPage(s, defs, nil)
		if len(p.Cards) != 2 || p.Cards[0].Name != "grafana" || p.Cards[1].Name != "drill-app" {
			t.Fatalf("one card per definition, declared order: %+v", p.Cards)
		}
		return p, []string{definitionPage(t, s, defs, "grafana", nil), definitionPage(t, s, defs, "drill-app", nil)}
	}
	listed := func(rows []FindingClock, id string) bool {
		for _, f := range rows {
			if f.ID == id {
				return true
			}
		}
		return false
	}
	high := func(c Card) SeverityCount {
		for _, sc := range c.Severities {
			if sc.Severity == "HIGH" {
				return sc
			}
		}
		return SeverityCount{}
	}

	// The control: the same row reading undecided is in the open list and
	// counted on drill-app's card, so the card is one that could count it.
	ctl, ctlPages := build("undecided")
	if !listed(ctl.Open, removed) || high(ctl.Cards[1]).Count != 1 || ctl.Cards[1].Undecided != 1 ||
		!strings.Contains(ctlPages[1], "<td>"+removed+"</td>") {
		t.Fatalf("control: drill-app's %s reading undecided is in the open list and on drill-app's card; open %+v, card %+v", removed, ctl.Open, ctl.Cards[1])
	}

	p, pages := build("removed")
	if listed(p.Open, removed) {
		t.Errorf("drill-app's removed %s is not in the page's open list; got %+v", removed, p.Open)
	}
	if listed(p.Fixed, removed) {
		t.Errorf("drill-app's removed %s is not in the page's fixed list; got %+v", removed, p.Fixed)
	}
	if len(p.Open) != 1 || p.Open[0].ID != grafanaOpen || len(p.Fixed) != 0 {
		t.Errorf("the open list is grafana's %s alone and the fixed list is empty; got open %+v, fixed %+v", grafanaOpen, p.Open, p.Fixed)
	}
	d := p.Cards[1]
	for _, sc := range d.Severities {
		if sc.Count != 0 || sc.Undecided != 0 || sc.OverCeiling != 0 {
			t.Errorf("drill-app's card counts no %s finding: the removed %s counts on no card; got %+v", sc.Severity, removed, sc)
		}
	}
	if d.Undecided != 0 || d.OverCeiling != 0 || d.Fixed != 0 {
		t.Errorf("drill-app's card: undecided 0, over ceiling 0, fixed 0; got undecided %d, over ceiling %d, fixed %d", d.Undecided, d.OverCeiling, d.Fixed)
	}
	if g := p.Cards[0]; high(g).Count != 1 || high(g).Undecided != 1 || g.Undecided != 1 {
		t.Errorf("grafana's card counts its undecided %s as before; got %+v", grafanaOpen, g)
	}
	for i, html := range pages {
		if strings.Contains(html, removed) {
			t.Errorf("%s's rendered page names drill-app's removed %s nowhere", defs[i].Name, removed)
		}
	}
}

// The catalogue page's clocks say what the status issue's open table says of
// a row (Req 6.61, 6.63, 6.64 as amended 2026-12-11): that it is held, since
// when and why, or that it was drawn from a report alone. On 2026-12-11 the
// page showed grafana's CVE-2026-111943 as "decided (affected)" beside a card
// naming 13.1.11, which does not carry it; only that card's digest line said
// "not re-attested today". So the test reads the row's own status cell, not
// the page. Invented, on the event's digest: the morning with no row
// published before, so that CVE-2026-137181 is new on it, and 13.1.11
// re-attested that morning, whose row reads as before.
func TestRenderDefinitionPage_ClockSaysItIsHeldOrNotReattested(t *testing.T) {
	fresh := heldGrafanaMorning()
	fresh.Previous.Findings = nil
	goodDay := heldGrafanaMorning()
	goodDay.Digests[0].Attestation, goodDay.Digests[0].AttestationFailed = "attested", ""
	goodDay.Digests[0].Document = doc(stmt("CVE-2026-21728", "fixed", "2026-12-10T23:00:00Z"))
	defs := []Definition{{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.11-alpine3.23"}}}

	for _, c := range []struct {
		name    string
		in      StatusInputs
		id, pkg string
		want    string
	}{
		{"held", heldGrafanaMorning(), "CVE-2026-111943", "golang/stdlib",
			"<td>decided (affected), held since 2026-12-10, not re-attested today</td>"},
		{"new on the failed digest, not held", fresh, "CVE-2026-137181", "golang/github.com/openfga/openfga",
			"<td>undecided, not re-attested today</td>"},
		{"computed that day", goodDay, "CVE-2026-21728", "golang/github.com/grafana/tempo",
			"<td>decided (fixed)</td>"},
	} {
		t.Run(c.name, func(t *testing.T) {
			html := definitionPage(t, BuildStatus(c.in), defs, "grafana", nil)
			// the row up to its KEV cell; the status cell is the next one
			row := "<tr><td>grafana</td><td>" + c.id + "</td><td>" + c.pkg + "</td><td>HIGH</td><td>no</td>"
			if n := strings.Count(html, row); n != 1 {
				t.Fatalf("the clocks have one row starting %s; got %d", row, n)
			}
			_, rest, _ := strings.Cut(html, row)
			cell, _, _ := strings.Cut(rest, "</td>")
			if got := cell + "</td>"; got != c.want {
				t.Errorf("the status cell of %s is %s; got %s", c.id, c.want, got)
			}
		})
	}
}

// A definition's card says how many of its findings are held and since which
// day at the earliest (Req 6.61, 6.63, 6.64; FR-4 of track
// held-rows_20261211, the owner's answer of 2026-12-14). The card is read
// first: on 2026-12-11 grafana's said "HIGH 15; undecided 1, over ceiling 0;
// fixed 0" under the 13.1.11 digest, and all fifteen were the evening
// before's. The held rows are counted by the rule of the card's other
// numbers: one that names digests on the card of those digests, one that
// names none on every card of its repository. With none held the line reads
// as before. All but the event is invented: on grafana's digest a second day
// of failure, rows whose day is not known and mornings with nothing held,
// and on the repository valkey and valkey-compat share, a failed compat
// digest beside a re-attested valkey.
func TestRenderDefinitionPage_CardCountsItsHeldFindings(t *testing.T) {
	// two days: the evening before had CVE-2026-21728 alone, so the two other
	// findings of the reports are new on 2026-12-11 and held from 2026-12-12
	// on, the one listed before it and the one listed after it
	firstDay := heldGrafanaMorning()
	firstDay.Now = time.Date(2026, 12, 11, 8, 44, 50, 0, time.UTC)
	for _, f := range firstDay.Previous.Findings {
		if f.ID == "CVE-2026-21728" {
			firstDay.Previous.Findings = []FindingClock{f}
		}
	}
	secondDay := heldGrafanaMorning()
	secondDay.Today, secondDay.Previous = "2026-12-12", readBack(t, BuildStatus(firstDay))

	// no day: the previous status's time does not parse; in the second one
	// CVE-2026-137181 was held before and names its own
	noDay, oneDay := heldGrafanaMorning(), heldGrafanaMorning()
	noDay.Previous.GeneratedAt, oneDay.Previous.GeneratedAt = "n/a", "n/a"
	for i := range oneDay.Previous.Findings {
		if f := &oneDay.Previous.Findings[i]; f.ID == "CVE-2026-137181" {
			f.HeldSince, f.HeldReason = "2026-12-10", "not re-attested today"
		}
	}

	// nothing held: 13.1.11 re-attested; and failed with no row published
	// before, its three findings marked but not held
	goodDay := heldGrafanaMorning()
	goodDay.Digests[0].Attestation, goodDay.Digests[0].AttestationFailed = "attested", ""
	goodDay.Digests[0].Document = doc(
		affected("CVE-2026-137181", "2026-12-02T02:56:54.032357888Z", "2026-12-11T00:00:00Z"),
		stmt("CVE-2026-21728", "fixed", "2026-12-10T23:00:00Z"),
		stmt("CVE-2026-28377", "fixed", "2026-12-10T23:00:00Z"))
	fresh := heldGrafanaMorning()
	fresh.Previous.Findings = nil

	// the shared repository: one finding on valkey's digest, computed; one on
	// the failed compat digest, held since 2026-12-09; one in no report, held
	// since 2026-12-10
	const onValkey, onCompat, onNone = "CVE-2026-33001", "CVE-2026-33002", "CVE-2026-33003"
	shared := policyInputs("2026-12-11")
	published := func(id, heldSince string) FindingClock {
		return FindingClock{Repository: valkeyRepo, ID: id, Severity: "HIGH", Status: "undecided", FirstSeen: "2026-12-01T00:00:00Z", HeldSince: heldSince}
	}
	shared.Previous = &StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-10T23:21:58Z", Findings: []FindingClock{
		published(onValkey, ""), published(onCompat, "2026-12-09"), published(onNone, "")}}
	shared.Digests = []SupportedDigest{
		{Repository: valkeyRepo, Digest: valkeyIdx, Tags: []string{"9-alpine3.23"}, Attestation: "attested",
			Document: doc(stmt(onValkey, "under_investigation", "2026-12-01T00:00:00Z")),
			Reports:  []TrivyReport{present("2026-12-11T08:00:00Z", []TrivyVuln{high(onValkey)}, nil)}},
		failedValkey(nil, present("2026-12-11T08:00:00Z", []TrivyVuln{high(onCompat)}, nil)),
	}

	defs := []Definition{
		{Name: "grafana", Active: true, Repository: grafanaRepo, Tags: []string{"13.1.11-alpine3.23"}},
		{Name: "valkey", Active: true, Repository: valkeyRepo, Tags: []string{"9-alpine3.23"}},
		{Name: "valkey-compat", Active: true, Repository: valkeyRepo, Tags: []string{"9-alpine3.23-compat"}},
	}
	for _, c := range []struct {
		name string
		in   StatusInputs
		card string
		want string // the line after "findings within the aperture: "
	}{
		{"the event", heldGrafanaMorning(), "grafana",
			"CRITICAL 0 &middot; HIGH 15; undecided 1, over ceiling 0; fixed 0; held 15, since 2026-12-10"},
		{"held since two days, the earlier one", secondDay, "grafana",
			"CRITICAL 0 &middot; HIGH 3; undecided 2, over ceiling 0; fixed 0; held 3, since 2026-12-10"},
		{"one row's day known, all counted", oneDay, "grafana",
			"CRITICAL 0 &middot; HIGH 15; undecided 1, over ceiling 0; fixed 0; held 15, since 2026-12-10"},
		{"no row's day known", noDay, "grafana",
			"CRITICAL 0 &middot; HIGH 15; undecided 1, over ceiling 0; fixed 0; held 15"},
		{"a shared repository, the re-attested digest's card", shared, "valkey",
			"CRITICAL 0 &middot; HIGH 2; undecided 2, over ceiling 0; fixed 0; held 1, since 2026-12-10"},
		{"a shared repository, the failed digest's card", shared, "valkey-compat",
			"CRITICAL 0 &middot; HIGH 2; undecided 2, over ceiling 0; fixed 0; held 2, since 2026-12-09"},
		{"nothing held, re-attested", goodDay, "grafana",
			"CRITICAL 0 &middot; HIGH 3; undecided 0, over ceiling 0; fixed 12"},
		{"nothing held, new on the failed digest", fresh, "grafana",
			"CRITICAL 0 &middot; HIGH 3; undecided 3, over ceiling 0; fixed 0"},
	} {
		t.Run(c.name, func(t *testing.T) {
			html := definitionPage(t, BuildStatus(c.in), defs, c.card, nil)
			_, card, ok := strings.Cut(html, `<h2 id="`+c.card+`">`)
			if !ok {
				t.Fatalf("the page has no card of %s", c.card)
			}
			card, _, _ = strings.Cut(card, "</section>")
			const start = "<div>findings within the aperture: "
			_, line, ok := strings.Cut(card, start)
			if !ok {
				t.Fatalf("%s's card has no line of its findings; got:\n%s", c.card, card)
			}
			line, _, _ = strings.Cut(line, "\n")
			if want := c.want + "</div>"; line != want {
				t.Errorf("%s's card says\n  %s%s\ngot\n  %s%s", c.card, start, want, start, line)
			}
		})
	}
}

// The catalogue page's index stays small and complete however many
// definitions there are (Req 6.61; task 26.1): one row per definition with
// its counts and a link to its own page, no finding and no digest. The rows
// are read as cells, so a count in the wrong column or on the wrong row
// shows. Example: valkey-compat has no file in the index, so its row says
// "no status file"; 0 would read as nothing undecided.
func TestRenderIndexPage_ListsAThousandDefinitionsSmall(t *testing.T) {
	header := []string{"Definition", "State", "Repository", "Undecided", "Over ceiling", "Fixed"}
	tags := regexp.MustCompile(`<[^>]*>`)
	rowRE := regexp.MustCompile(`(?s)<tr(?:\s[^>]*)?>(.*?)</tr>`)
	cellRE := regexp.MustCompile(`(?s)<t[hd](?:\s[^>]*)?>(.*?)</t[hd]>`)
	// text is what a reader sees of a piece of the page
	text := func(part string) string {
		return strings.Join(strings.Fields(html.UnescapeString(tags.ReplaceAllString(part, ""))), " ")
	}
	rows := func(part string) [][]string {
		var out [][]string
		for _, r := range rowRE.FindAllStringSubmatch(part, -1) {
			var cells []string
			for _, c := range cellRE.FindAllStringSubmatch(r[1], -1) {
				cells = append(cells, text(c[1]))
			}
			out = append(out, cells)
		}
		return out
	}
	// parts cuts the page into its head, the definitions' table and the revocations
	parts := func(t *testing.T, page string) (head, table, revocations string) {
		t.Helper()
		above, revocations, ok := strings.Cut(page, "<h3>Revocations</h3>")
		at := strings.Index(above, "<table")
		if !ok || at < 0 {
			t.Fatalf("the page is a head, a table of definitions and the revocations; got a page of %d characters without them", len(page))
		}
		return above[:at], above[at:], revocations
	}
	wantRows := func(t *testing.T, table string, want [][]string) {
		t.Helper()
		got := rows(table)
		want = append([][]string{header}, want...)
		if len(got) != len(want) {
			t.Fatalf("a header and one row per definition: got %d rows, want %d", len(got), len(want))
		}
		for i := range want {
			if !slices.Equal(got[i], want[i]) {
				t.Fatalf("row %d of the table:\n got %q\nwant %q", i, got[i], want[i])
			}
		}
	}
	loadsNothing := func(t *testing.T, page string) {
		t.Helper()
		for _, bad := range []string{"<script", "<link", "<img", "<iframe", "src=", "@import", "url(", "http://"} {
			if strings.Contains(page, bad) {
				t.Errorf("the page runs no code and loads nothing; it has %q", bad)
			}
		}
		if strings.Count(page, "https://") != strings.Count(page, `href="https://`) {
			t.Errorf("every https:// on the page is a link, not a resource")
		}
	}

	t.Run("a thousand definitions", func(t *testing.T) {
		const n = 1000
		s := StatusData{SchemaVersion: 1, GeneratedAt: "2026-12-22",
			Policy: StatusPolicy{Aperture: []string{"CRITICAL", "HIGH"}, Ceilings: map[string]int{"CRITICAL": 30, "HIGH": 90}, KEVCeiling: 14}}
		var defs []Definition
		var want [][]string
		for i := range n {
			name := fmt.Sprintf("image-%04d", i)
			repo, digest := "ghcr.io/mm-weber/dhc-copy/"+name, fmt.Sprintf("sha256:%064x", i+1)
			defs = append(defs, Definition{Name: name, Active: i%3 != 0, Repository: repo, Tags: []string{"1-alpine3.23"}})
			s.Repositories = append(s.Repositories, RepoStatus{Repository: repo, Digests: []DigestStatus{{Digest: digest, Tags: []string{"1-alpine3.23"}, Scanned: true, Document: true}}})
			// 0 to 4 undecided, up to 2 of them over the ceiling, 1 decided, 0 to 6 fixed
			undecided, over, fixed := i%5, min(i%5, i%3), i%7
			add := func(status string, overCeiling bool) {
				f := FindingClock{Repository: repo, ID: fmt.Sprintf("CVE-2026-%d", len(s.Findings)+1), Severity: "HIGH", Status: status, OverCeiling: overCeiling,
					FirstSeen: "2026-12-01T00:00:00Z", Attested: &AttestedDecision{Summary: strings.Repeat("a long decision ", 10)}}
				if status != "fixed" {
					f.Digests = []string{digest}
				}
				s.Findings = append(s.Findings, f)
			}
			for j := range undecided {
				add("undecided", j < over)
			}
			add("decided", false)
			for range fixed {
				add("fixed", false)
			}
			state := "active"
			if i%3 == 0 {
				state = "inactive"
			}
			want = append(want, []string{name, state, repo, fmt.Sprint(undecided), fmt.Sprint(over), fmt.Sprint(fixed)})
		}
		idx := IndexStatus(s, SplitStatus(s, defs))
		// the page's order is that of defs, neither the index's nor the names'
		slices.Reverse(defs)
		slices.Reverse(want)

		page := RenderIndexPage(idx, defs)
		_, table, revocations := parts(t, page)
		wantRows(t, table, want)
		for _, d := range defs {
			if link := `<a href="definitions/` + d.Name + `.html">` + d.Name + "</a>"; strings.Count(table, link) != 1 {
				t.Fatalf("%s links to its own page once, as %s; got %d", d.Name, link, strings.Count(table, link))
			}
		}
		if len(page) >= 500_000 {
			t.Errorf("the page of %d definitions is under 500000 characters; got %d", n, len(page))
		}
		if strings.Contains(page, "CVE-") || strings.Contains(page, "sha256:") {
			t.Errorf("findings and digests are on the definitions' pages, not on the index")
		}
		if !strings.Contains(revocations, "none recorded") {
			t.Errorf("a catalogue without revocations says none recorded")
		}
		loadsNothing(t, page)
	})

	t.Run("the head, the counts and the revocations", func(t *testing.T) {
		s := pageStatus()
		page := RenderIndexPage(IndexStatus(s, SplitStatus(s, pageDefinitions())), pageDefinitions())
		head, table, revocations := parts(t, page)
		if !strings.HasPrefix(page, "<!doctype html>") {
			t.Errorf("the page is a whole HTML document")
		}
		// decided 2 is the catalogue's; the files add up to 3, as CVE-2026-6 is in both of valkey's
		for _, want := range []string{
			"generated 2026-09-09 (run)",
			"The supported set is the digests each definition's current tags: reference; a superseded tag-referenced digest is scanned and attested daily; outside issue scope. Today: 3 superseded tag(s)",
			"Decision aperture CRITICAL, HIGH; exception ceilings CRITICAL 30 days, HIGH 90 days, KEV 14 days.",
			"Findings 5, undecided 2 (over ceiling 1, oldest 39 days), decided 2, fixed 1; median days to decision n/a, to fix n/a.",
		} {
			if !strings.Contains(text(head), want) {
				t.Errorf("the head lacks %q; got %q", want, text(head))
			}
		}
		for _, want := range []string{`<a href="https://github.com/mm-weber/dhc-pipeline/actions/runs/7">run</a>`, `href="index.json"`} {
			if !strings.Contains(head, want) {
				t.Errorf("the head lacks the link %s", want)
			}
		}
		if strings.Contains(page, "metrics.json") {
			t.Errorf("the status data is index.json; the page still names metrics.json")
		}
		wantRows(t, table, [][]string{
			{"grafana", "active", grafanaRepo, "2", "1", "1"},
			{"valkey", "active", pageValkey, "0", "0", "0"},
			{"valkey-compat", "inactive", pageValkey, "0", "0", "0"},
		})
		wantRevocations := [][]string{
			{"Repository", "Digest", "Date", "Reason", "Outcome", "Advisory"},
			{"valkey", "sha256:cccccccccccc", "2026-09-07", "withdrawn <b>", "withdrawn (delete-version)", "GHSA-1111-2222-3333"},
		}
		if got := rows(revocations); !reflect.DeepEqual(got, wantRevocations) {
			t.Errorf("the revocation record below the table:\n got %q\nwant %q", got, wantRevocations)
		}
		if !strings.Contains(revocations, `href="https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-1111-2222-3333"`) {
			t.Errorf("a revocation links its advisory")
		}
		for _, f := range s.Findings {
			if strings.Contains(page, f.ID) {
				t.Errorf("the index lists no finding; it names %s", f.ID)
			}
		}
		for _, dg := range []string{grafanaIdx, valkeyIdx, compatIdx} {
			if strings.Contains(page, shortDigest(dg)) {
				t.Errorf("the index lists no definition's digest; it names %s", dg)
			}
		}
		loadsNothing(t, page)
	})

	t.Run("a definition without an entry", func(t *testing.T) {
		s := pageStatus()
		idx := IndexStatus(s, SplitStatus(s, pageDefinitions()[:2]))
		// valkey-compat has none, though its repository has valkey's file and its own
		if last := idx.Files[len(idx.Files)-1]; len(idx.Files) != 3 || last.Definition != "" || last.Repository != pageValkey {
			t.Fatalf("control: the files are grafana's, valkey's and valkey's repository's: %+v", idx.Files)
		}
		_, table, _ := parts(t, RenderIndexPage(idx, pageDefinitions()))
		wantRows(t, table, [][]string{
			{"grafana", "active", grafanaRepo, "2", "1", "1"},
			{"valkey", "active", pageValkey, "0", "0", "0"},
			{"valkey-compat", "inactive", pageValkey, "no status file"},
		})
	})

	t.Run("hostile values are escaped", func(t *testing.T) {
		const hostile = `x"><script>alert(1)</script>`
		s := pageStatus()
		s.GeneratedAt, s.Run = hostile, "javascript:alert(1)"
		s.Support.SupportedSet, s.Support.Superseded = hostile, hostile
		s.Revocations[0].Reason, s.Revocations[0].Advisory = hostile, "javascript:alert(1)"
		defs := []Definition{{Name: hostile, Active: true, Repository: hostile}}
		page := RenderIndexPage(IndexStatus(s, SplitStatus(s, defs)), defs)
		head, table, revocations := parts(t, page)
		wantRows(t, table, [][]string{{hostile, "active", hostile, "0", "0", "0"}})
		if got := strings.Count(text(head), hostile); got != 3 {
			t.Errorf("the head shows the time and both support sentences as text: got %d of 3", got)
		}
		if got := rows(revocations); len(got) != 2 || len(got[1]) != 6 || got[1][3] != hostile {
			t.Errorf("a revocation's reason is shown as text: got %q", got)
		}
		if strings.Contains(page, `href="javascript:`) {
			t.Errorf("no link runs code")
		}
		loadsNothing(t, page)
	})
}

// One definition's page is drawn from its own file (Req 6.61; task 26.1): it
// shows what the catalogue page shows of that definition, its card and its
// two clock tables, and nothing of another definition. Cells are read by
// their column's name, so a value in the wrong column shows. Example: valkey
// and valkey-compat share a repository; CVE-2026-5 is on the compat digest,
// so valkey's page names neither.
func TestRenderDefinitionPage_IsDrawnFromItsOwnFile(t *testing.T) {
	tags := regexp.MustCompile(`<[^>]*>`)
	rowRE := regexp.MustCompile(`(?s)<tr(?:\s[^>]*)?>(.*?)</tr>`)
	cellRE := regexp.MustCompile(`(?s)<t[hd](?:\s[^>]*)?>(.*?)</t[hd]>`)
	hrefRE := regexp.MustCompile(`href="([^"]*)"`)
	// text is what a reader sees of a piece of the page
	text := func(part string) string {
		return strings.Join(strings.Fields(html.UnescapeString(tags.ReplaceAllString(part, ""))), " ")
	}
	element := func(page, name string) string {
		_, rest, _ := strings.Cut(page, "<"+name+">")
		in, _, _ := strings.Cut(rest, "</"+name+">")
		return text(in)
	}
	// rows reads the named columns of the part's one table; a row that is a
	// single cell over all columns is returned as that cell
	rows := func(t *testing.T, part string, columns []string) [][]string {
		t.Helper()
		if n := strings.Count(part, "<table"); n != 1 {
			t.Fatalf("one table of open findings, and one of fixed ones if there are any: got %d tables in one part", n)
		}
		var header []string
		var out [][]string
		for i, r := range rowRE.FindAllStringSubmatch(part, -1) {
			var cells []string
			for _, c := range cellRE.FindAllStringSubmatch(r[1], -1) {
				cells = append(cells, text(c[1]))
			}
			if i == 0 {
				header = cells
				continue
			}
			if len(cells) == 1 {
				out = append(out, cells)
				continue
			}
			if len(cells) != len(header) {
				t.Fatalf("a row has one cell per column: got %q under %q", cells, header)
			}
			var picked []string
			for _, c := range columns {
				at := slices.Index(header, c)
				if at < 0 {
					t.Fatalf("the table has a column %q; got %q", c, header)
				}
				picked = append(picked, cells[at])
			}
			out = append(out, picked)
		}
		return out
	}
	loadsNothing := func(t *testing.T, page string) {
		t.Helper()
		for _, bad := range []string{"<script", "<link", "<img", "<iframe", "src=", "@import", "url(", "http://", `href="javascript:`} {
			if strings.Contains(page, bad) {
				t.Errorf("the page runs no code and loads nothing; it has %q", bad)
			}
		}
		if strings.Count(page, "https://") != strings.Count(page, `href="https://`) {
			t.Errorf("every https:// on the page is a link, not a resource")
		}
	}
	openColumns := []string{"Finding", "Package", "Severity", "KEV", "Status", "First seen", "Decided", "Age / ceiling", "Decision"}
	fixedColumns := []string{"Finding", "Package", "Severity", "Decided", "Last decision", "First seen", "Fixed", "Days to fix"}
	const foldedFixed = "<details><summary>fixed ("

	s := pageStatus()
	s.Findings[0].HeldSince, s.Findings[0].HeldReason = "2026-09-08", "not re-attested today"
	s.Findings[3].Package = "pkg:golang/stdlib"
	// a removed row can be in a definition's file, but on no page
	const removed = "CVE-2025-30204"
	s.Findings = append(s.Findings, FindingClock{Repository: grafanaRepo, ID: removed, Severity: "HIGH", Status: "removed", FirstSeen: "2026-08-01T00:00:00Z"})
	// redis is declared and not yet published
	defs := append(pageDefinitions(), Definition{Name: "redis", Active: true, Repository: "ghcr.io/mm-weber/dhc-copy/redis", Tags: []string{"8-alpine3.23"}})
	files := SplitStatus(s, defs)
	idx := IndexStatus(s, files)
	expiries := []Expiry{
		{Definition: "grafana", Message: "CVE-2026-3 expires in 9 days (2026-09-18)"},
		{Definition: "valkey-compat", Lapsed: true, Message: "CVE-2026-9 has lapsed: expired_at 2026-09-01 is the first day without coverage"},
	}
	if !slices.ContainsFunc(files[0].Findings, func(f FindingClock) bool { return f.ID == removed }) {
		t.Fatalf("control: the removed row is in grafana's file: %+v", files[0].Findings)
	}
	if len(files[3].Digests) != 0 || len(files[3].Findings) != 0 {
		t.Fatalf("control: redis's file has neither digest nor finding: %+v", files[3])
	}

	for i, c := range []struct {
		name    string
		state   string
		digests []string
		card    []string // what the card says
		open    [][]string
		fixed   [][]string
	}{
		{"grafana", "active", []string{grafanaIdx},
			[]string{
				"13-alpine3.23, 13.1.5-alpine3.23 → " + shortDigest(grafanaIdx) + " (linux/amd64, linux/arm64) today: scanned, attested, admitted by the verification policy",
				"findings within the aperture: CRITICAL 1 · HIGH 2; undecided 2, over ceiling 1; fixed 1; held 1, since 2026-09-08",
				"exception lapsing: CVE-2026-3 expires in 9 days (2026-09-18)",
			},
			[][]string{
				{"CVE-2026-1", "n/a", "HIGH", "no", "undecided, held since 2026-09-08, not re-attested today", "2026-09-01", "n/a", "8 / 90", "n/a"},
				{"CVE-2026-2", "n/a", "CRITICAL", "yes", "undecided", "2026-08-01", "n/a", "39 / 14", "n/a"},
				{"CVE-2026-3", "n/a", "HIGH", "no", "decided (affected)", "2026-09-01", "2026-09-03", "n/a", "n/a"},
			},
			[][]string{{"CVE-2026-4", "golang/stdlib", "HIGH", "n/a", "n/a", "2026-08-01", "2026-08-11", "10"}}},
		{"valkey", "active", []string{valkeyIdx},
			[]string{
				"9-alpine3.23 → " + shortDigest(valkeyIdx) + " (linux/amd64) today: scanned, attested, not admitted",
				"findings within the aperture: CRITICAL 0 · HIGH 1; undecided 0, over ceiling 0; fixed 0",
			},
			[][]string{{"CVE-2026-6", "n/a", "HIGH", "no", "decided (affected)", "2026-09-01", "2026-09-02", "n/a", "n/a"}},
			nil},
		{"valkey-compat", "inactive", []string{compatIdx},
			[]string{
				"9-alpine3.23-compat → " + shortDigest(compatIdx) + " (linux/amd64) today: not scanned, attested, admission not checked",
				"declared, no digest today: 9.1-alpine3.23-compat",
				"findings within the aperture: CRITICAL 0 · HIGH 2; undecided 0, over ceiling 0; fixed 0",
				"exception lapsed: CVE-2026-9 has lapsed: expired_at 2026-09-01 is the first day without coverage",
			},
			[][]string{
				{"CVE-2026-5", "n/a", "HIGH", "no", "decided (not_affected)", "2026-09-01", "2026-09-01", "n/a", "n/a"},
				{"CVE-2026-6", "n/a", "HIGH", "no", "decided (affected)", "2026-09-01", "2026-09-02", "n/a", "n/a"},
			},
			nil},
		{"redis", "active", nil,
			[]string{
				"declared, no digest today: 8-alpine3.23",
				"findings within the aperture: CRITICAL 0 · HIGH 0; undecided 0, over ceiling 0; fixed 0",
			},
			[][]string{{"nothing undecided or decided-and-present today"}},
			nil},
	} {
		t.Run(c.name, func(t *testing.T) {
			page := RenderDefinitionPage(idx, files[i], defs[i], expiries)
			if !strings.HasPrefix(page, "<!doctype html>") {
				t.Fatalf("%s's page is a whole HTML document; got a page of %d characters: %.80q", c.name, len(page), page)
			}
			for _, e := range []string{"title", "h1"} {
				if got := element(page, e); !slices.Contains(strings.Fields(got), c.name) {
					t.Errorf("the %s carries the definition's name %q; got %q", e, c.name, got)
				}
			}

			seen := text(page)
			for _, want := range append([]string{
				"generated 2026-09-09 (run)",
				"Decision aperture CRITICAL, HIGH; exception ceilings CRITICAL 30 days, HIGH 90 days, KEV 14 days.",
				defs[i].Repository,
			}, c.card...) {
				if !strings.Contains(seen, want) {
					t.Errorf("%s's page lacks %q", c.name, want)
				}
			}
			if !strings.Contains(page, ">"+c.state+"<") {
				t.Errorf("%s's card says it is %s", c.name, c.state)
			}
			if strings.Contains(seen, "median days") || strings.Contains(seen, "Findings 5") {
				t.Errorf("the catalogue-wide counts are on the index, not on %s's page", c.name)
			}

			// the page is in definitions/, beside its data
			var links []string
			for _, m := range hrefRE.FindAllStringSubmatch(page, -1) {
				links = append(links, m[1])
			}
			wantLinks := []string{"../index.html", c.name + ".json", s.Run}
			for _, want := range wantLinks {
				if !slices.Contains(links, want) {
					t.Errorf("%s's page links to %s; got %q", c.name, want, links)
				}
			}
			for _, l := range links {
				if !slices.Contains(wantLinks, l) {
					t.Errorf("%s's page has a link to %q, which is not its own", c.name, l)
				}
			}

			open, fixed, folded := strings.Cut(page, foldedFixed)
			if got := rows(t, open, openColumns); !reflect.DeepEqual(got, c.open) {
				t.Errorf("%s's undecided and decided findings:\n got %q\nwant %q", c.name, got, c.open)
			}
			if folded != (len(c.fixed) > 0) {
				t.Errorf("%s has %d fixed findings, folded if there are any; got a folded table: %v", c.name, len(c.fixed), folded)
			}
			if folded {
				if got := rows(t, fixed, fixedColumns); !reflect.DeepEqual(got, c.fixed) {
					t.Errorf("%s's fixed findings:\n got %q\nwant %q", c.name, got, c.fixed)
				}
			}

			// nothing of another definition, and no removed row
			for _, f := range s.Findings {
				own := func(r []string) bool { return r[0] == f.ID }
				if !slices.ContainsFunc(c.open, own) && !slices.ContainsFunc(c.fixed, own) && strings.Contains(page, f.ID) {
					t.Errorf("%s (%s, %s) is not on %s's page", f.ID, f.Repository, f.Status, c.name)
				}
			}
			for _, dg := range []string{grafanaIdx, valkeyIdx, compatIdx} {
				if !slices.Contains(c.digests, dg) && strings.Contains(page, shortDigest(dg)) {
					t.Errorf("%s is another definition's digest, not on %s's page", dg, c.name)
				}
			}
			for _, e := range expiries {
				if e.Definition != c.name && strings.Contains(seen, e.Message) {
					t.Errorf("%s's exception is not on %s's page", e.Definition, c.name)
				}
			}
			loadsNothing(t, page)
		})
	}

	t.Run("hostile values are escaped", func(t *testing.T) {
		const hostile = `x"><script>alert(1)</script>`
		s := pageStatus()
		s.GeneratedAt, s.Run = hostile, "javascript:alert(1)"
		d := Definition{Name: hostile, Active: true, Repository: hostile, Tags: []string{hostile}}
		s.Repositories = []RepoStatus{{Repository: hostile, Digests: []DigestStatus{{Digest: grafanaIdx, Tags: []string{hostile}, Platforms: []string{hostile}}}}}
		s.Findings = []FindingClock{
			{Repository: hostile, ID: hostile, Package: hostile, Severity: "HIGH", Status: "undecided", Attested: &AttestedDecision{Summary: hostile}},
			{Repository: hostile, ID: hostile, Package: hostile, Severity: "HIGH", Status: "fixed", Fixed: hostile},
		}
		files := SplitStatus(s, []Definition{d})
		page := RenderDefinitionPage(IndexStatus(s, files), files[0], d, []Expiry{{Definition: hostile, Message: hostile}})
		for _, e := range []string{"title", "h1"} {
			if got := element(page, e); !strings.Contains(got, hostile) {
				t.Errorf("the %s shows the name as text; got %q", e, got)
			}
		}
		for _, want := range []string{"generated " + hostile, hostile + " → " + shortDigest(grafanaIdx) + " (" + hostile + ")", "exception lapsing: " + hostile} {
			if !strings.Contains(text(page), want) {
				t.Errorf("the page shows %q as text", want)
			}
		}
		open, fixed, folded := strings.Cut(page, foldedFixed)
		if !folded {
			t.Fatalf("the fixed finding is folded below the open one")
		}
		if got, want := rows(t, open, []string{"Finding", "Package", "Decision"}), [][]string{{hostile, hostile, hostile}}; !reflect.DeepEqual(got, want) {
			t.Errorf("the open finding is shown as text: got %q, want %q", got, want)
		}
		if got, want := rows(t, fixed, []string{"Finding", "Package", "Fixed"}), [][]string{{hostile, hostile, hostile}}; !reflect.DeepEqual(got, want) {
			t.Errorf("the fixed finding is shown as text: got %q, want %q", got, want)
		}
		loadsNothing(t, page)
	})
}
