package rescan

import (
	"bytes"
	"encoding/json"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// -----------------------------------------------------------------------------
// the document the scanner is asked about (Req 6.78)
// -----------------------------------------------------------------------------

// The whole text is pinned: the evidence file keeps the document as asked, and
// an answer counts only for the very bytes it was given on.
func TestControlDocument_HoldsEachControlAndEachVersionFound(t *testing.T) {
	is := CVEIssue{Number: 90, ID: "CVE-2026-00090", State: "open", Images: []string{grafanaRepo, cmRepo},
		Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}
	sbom := []SBOMComponent{comp("google.golang.org/grpc", "v1.83.1"), comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")}

	want := `{
  "bomFormat": "CycloneDX",
  "specVersion": "1.5",
  "version": 1,
  "components": [
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@v1.27.4",
      "name": "stdlib",
      "version": "v1.27.4",
      "purl": "pkg:golang/stdlib@v1.27.4"
    },
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@1.26.12",
      "name": "stdlib",
      "version": "go1.26.12",
      "purl": "pkg:golang/stdlib@1.26.12"
    },
    {
      "type": "library",
      "bom-ref": "pkg:golang/stdlib@1.27.5",
      "name": "stdlib",
      "version": "go1.27.5",
      "purl": "pkg:golang/stdlib@1.27.5"
    }
  ]
}
`
	doc, _, ok := controlDocument(is, grafanaAmd, sbom)
	if !ok {
		t.Fatal("ok is false, want a document")
	}
	if string(doc) != want {
		t.Errorf("document:\n%s\nwant:\n%s", doc, want)
	}
	if again, _, _ := controlDocument(is, grafanaAmd, sbom); !bytes.Equal(again, doc) {
		t.Errorf("second call:\n%s\nfirst call:\n%s", again, doc)
	}

	// Nothing to ask: no component named like a recorded package.
	if doc, _, ok := controlDocument(is, grafanaAmd, []SBOMComponent{comp("google.golang.org/grpc", "v1.83.1")}); ok {
		t.Errorf("an SBOM without the package gave a document:\n%s", doc)
	}
	// Nothing to ask: without a recorded version there is no control.
	is.Packages = []Package{{Name: "stdlib", Fixed: "1.26.12, 1.27.5"}}
	if doc, _, ok := controlDocument(is, grafanaAmd, sbom); ok {
		t.Errorf("a package without a recorded version gave a document:\n%s", doc)
	}
}

// -----------------------------------------------------------------------------
// the scanner's answer to that document (Req 6.78)
// -----------------------------------------------------------------------------

// The answer is recorded from the scanner. It writes "+incompatible" as %2B in
// the package URL it echoes, so only the bom-ref finds the component asked.
func TestParseControlAnswer_ReadsAnAnswerByBOMRef(t *testing.T) {
	a, err := ParseControlAnswer(mustRead(t, "control/quic-go.answer.json"))
	if err != nil {
		t.Fatal(err)
	}
	if a.AskedAt != "2026-12-26T14:05:09Z" {
		t.Errorf("AskedAt = %q, want 2026-12-26T14:05:09Z", a.AskedAt)
	}
	if len(a.Findings) != 3 {
		t.Errorf("Findings has %d keys, want 3: %+v", len(a.Findings), a.Findings)
	}
	const ref = "pkg:golang/github.com/quic-go/quic-go@v0.38.1+incompatible"
	want := []ControlFinding{{ID: "CVE-2023-49295", Severity: "MEDIUM", Fixed: "0.40.1, 0.39.4, 0.38.2, 0.37.7"}}
	if got := a.Findings[ref]; !slices.Equal(got, want) {
		t.Errorf("Findings[%q] = %+v, want %+v", ref, got, want)
	}
	// v0.38.2 was asked and is fixed: the scanner says nothing about it.
	for key := range a.Findings {
		if strings.HasSuffix(key, "@v0.38.2") {
			t.Errorf("a finding under %q, which the scanner did not report", key)
		}
	}

	// The scanner writes no Results key when it reports nothing.
	a, err = ParseControlAnswer([]byte(`{"SchemaVersion":2,"CreatedAt":"2026-12-26T14:05:09Z","ArtifactType":"cyclonedx"}`))
	if err != nil || len(a.Findings) != 0 {
		t.Errorf("an answer without Results: %v %+v, want no finding and no error", err, a)
	}

	// A time in another zone is kept in UTC, to the second.
	a, err = ParseControlAnswer([]byte(`{"SchemaVersion":2,"CreatedAt":"2026-12-26T06:05:09.895695804-08:00","ArtifactType":"cyclonedx"}`))
	if err != nil || a.AskedAt != "2026-12-26T14:05:09Z" {
		t.Errorf("CreatedAt with an offset: %v AskedAt = %q, want 2026-12-26T14:05:09Z", err, a.AskedAt)
	}

	// What is no answer must not read as "nothing reported", and a finding that
	// names no component must not be dropped: either could grade a close fixed.
	const head = `{"SchemaVersion":2,"CreatedAt":"2026-12-26T14:05:09Z","ArtifactType":"cyclonedx","Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2023-49295","Severity":"MEDIUM"`
	const notTheAnswer = "not the scanner's answer to a CycloneDX document"
	for _, tc := range []struct {
		name, data, says string
	}{
		{"no SchemaVersion", `{"Results":[]}`, notTheAnswer},
		{"not JSON", `not json`, ""},
		{"an image scan", `{"SchemaVersion":2,"ArtifactType":"container_image"}`, notTheAnswer},
		{"CreatedAt is no time", `{"SchemaVersion":2,"CreatedAt":"today","ArtifactType":"cyclonedx"}`, ""},
		{"a finding without PkgIdentifier", head + `}]}]}`, ""},
		{"a finding without BOMRef", head + `,"PkgIdentifier":{"PURL":"pkg:golang/github.com/quic-go/quic-go@v0.38.1"}}]}]}`, ""},
		{"a finding with an empty BOMRef", head + `,"PkgIdentifier":{"BOMRef":""}}]}]}`, ""},
		{"no CreatedAt", `{"SchemaVersion":2,"ArtifactType":"cyclonedx"}`, "CreatedAt"},
		{"a finding without VulnerabilityID", `{"SchemaVersion":2,"CreatedAt":"2026-12-26T14:05:09Z","ArtifactType":"cyclonedx","Results":[{"Vulnerabilities":[{"Severity":"MEDIUM","PkgIdentifier":{"BOMRef":"pkg:golang/github.com/quic-go/quic-go@v0.38.1"}}]}]}`, "VulnerabilityID"},
	} {
		a, err := ParseControlAnswer([]byte(tc.data))
		if err == nil {
			t.Errorf("%s: no error, got %+v", tc.name, a)
			continue
		}
		if !strings.Contains(err.Error(), tc.says) {
			t.Errorf("%s: error %q, want it to say %q", tc.name, err, tc.says)
		}
	}
}

// -----------------------------------------------------------------------------
// fixed rests on the scanner's answers (Req 6.78, 6.56)
// -----------------------------------------------------------------------------

// lifecycle90 is #90: stdlib recorded at v1.27.4 with a fix on two release
// lines. grafana holds one version of each line, cert-manager the newer one.
func lifecycle90() LifecycleInputs {
	in := baseLifecycle()
	in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")}
	in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.5")}
	in.Issues = []CVEIssue{{Number: 90, ID: "CVE-2026-00090", State: "open", Images: []string{grafanaRepo, cmRepo},
		Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}}
	return in
}

// An issue records one installed version and a list of fixes, and its images
// hold several versions. go1.26.12 is fixed though it is below 1.27.5, and
// go1.26.11 is not fixed whatever it is compared with: only the scanner says.
func TestLifecycle_FixedOnTheScannersAnswers(t *testing.T) {
	const (
		control = "pkg:golang/stdlib@v1.27.4"
		older   = "pkg:golang/stdlib@1.26.11"
		found   = "pkg:golang/stdlib@1.26.12"
		// another finding of the same package, which says nothing about #90
		other = "CVE-2026-99999"
	)
	// olderIn puts go1.26.11 into cert-manager, a release without the fix.
	olderIn := func() LifecycleInputs {
		in := lifecycle90()
		in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.26.11")}
		return in
	}
	stdlibFinding := func(c ControlCheck, severity string) ControlFinding {
		return ControlFinding{ID: c.ID, Severity: severity, Fixed: "1.26.12, 1.27.5"}
	}
	for _, tc := range []struct {
		name  string
		got   func() LifecycleActions
		label string
		line  string
	}{
		{"reported on the recorded version alone", func() LifecycleActions { return decide(lifecycle90()) }, "resolved:fixed",
			"- `stdlib` recorded v1.27.4 when filed; the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"},
		{"reported on a version found", func() LifecycleActions { return decide(olderIn(), older) }, "resolved:absent",
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:42a9c93208a9…; HIGH, fixed in 1.26.12, 1.27.5)"},
		// The policy opens issues for CRITICAL and HIGH. A severity lowered
		// since then does not make the version a fixed one.
		{"reported below the aperture", func() LifecycleActions {
			return decideWith(olderIn(), func(c ControlCheck, ref string) (ControlFinding, bool) {
				switch ref {
				case control:
					return stdlibFinding(c, "HIGH"), true
				case older:
					return stdlibFinding(c, "MEDIUM"), true
				}
				return ControlFinding{}, false
			})
		}, "resolved:absent",
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:42a9c93208a9…; MEDIUM, fixed in 1.26.12, 1.27.5)"},
		// Silent on the recorded version too: the scanner's database no longer
		// lists the finding there, so its silence elsewhere says nothing.
		{"a control not reported", func() LifecycleActions {
			return decideWith(lifecycle90(), func(c ControlCheck, ref string) (ControlFinding, bool) {
				if c.Manifest == grafanaAmd && ref == control {
					return stdlibFinding(c, "HIGH"), true
				}
				return ControlFinding{}, false
			})
		}, "resolved:absent",
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner no longer reports CVE-2026-00090 on that version itself, so its silence shows nothing on go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"},
		// Only the issue's own finding counts. A control reported for another
		// one shows nothing, or a clean version would read as fixed.
		{"a control reported under another id", func() LifecycleActions {
			return decideWith(lifecycle90(), func(c ControlCheck, ref string) (ControlFinding, bool) {
				if ref != control {
					return ControlFinding{}, false
				}
				f := stdlibFinding(c, "HIGH")
				f.ID = other
				return f, true
			})
		}, "resolved:absent",
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner no longer reports CVE-2026-00090 on that version itself, so its silence shows nothing on go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"},
		{"a version found reported under another id", func() LifecycleActions {
			return decideWith(lifecycle90(), func(c ControlCheck, ref string) (ControlFinding, bool) {
				f := stdlibFinding(c, "HIGH")
				switch ref {
				case control:
					return f, true
				case found:
					f.ID = other
					return f, true
				}
				return ControlFinding{}, false
			})
		}, "resolved:fixed",
			"- `stdlib` recorded v1.27.4 when filed; the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"},
		// The line quotes #90's own finding, with the fixes the scanner names
		// today, which need not be those of the filing.
		{"a control reported under both ids", func() LifecycleActions {
			return decideWithFindings(lifecycle90(), func(c ControlCheck, ref string) []ControlFinding {
				if ref != control {
					return nil
				}
				return []ControlFinding{
					{ID: other, Severity: "CRITICAL", Fixed: "1.99.0"},
					{ID: c.ID, Severity: "HIGH", Fixed: "1.26.12, 1.27.5, 1.28.0"},
				}
			})
		}, "resolved:fixed",
			"- `stdlib` recorded v1.27.4 when filed; the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5, 1.28.0) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := closeFor(t, tc.got(), 90)
			if c.Label != tc.label {
				t.Errorf("label = %s, want %s:\n%s", c.Label, tc.label, c.Comment)
			}
			if !slices.Contains(strings.Split(c.Comment, "\n"), tc.line) {
				t.Errorf("the comment lacks the line %q:\n%s", tc.line, c.Comment)
			}
		})
	}
}

// -----------------------------------------------------------------------------
// a version the scanner is not known to read (Req 6.78)
// -----------------------------------------------------------------------------

// A scanner that cannot order a version may say nothing about it, which looks
// the same as a fixed one. So only a form proved to be read is asked, and
// whatever else comes is not.
func TestReadableVersion_TheFormsRead(t *testing.T) {
	const (
		std    = "pkg:golang/stdlib"
		quic   = "pkg:golang/github.com/quic-go/quic-go"
		ssh    = "pkg:apk/alpine/openssh"
		lodash = "pkg:npm/lodash"
	)
	for _, tc := range []struct {
		want  bool
		purls []string
	}{
		{true, []string{std + "@1.27.4", std + "@1.27"}},
		// Go's own spelling of a release candidate is not ordered before its fix.
		{false, []string{std + "@1.27rc1", std + "@1.28beta1", std + "@go1.27.4", std + "@v1.27.4", std + "@1.27.4.1", std + "@(devel)", std}},
		{true, []string{quic + "@v0.38.1", quic + "@v0.38.1-0.20230801000000-0123456789ab", quic + "@v0.38.2-rc.1", quic + "@v0.38.1+incompatible"}},
		{false, []string{quic + "@0.38.1", quic + "@V0.38.1", quic + "@v0.38", quic + "@v0.38.x", quic + "@(devel)", quic + "@latest"}},
		// syft writes the "+" of a version as %2B, the spelling a document asks.
		// Another escape is not proved.
		{true, []string{"pkg:golang/x/y@v1.0.0%2Bincompatible", lodash + "@4.17.20%2Bbuild"}},
		{false, []string{"pkg:golang/x/y@v1.0.0%2Dx"}},
		{true, []string{"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=alpine-3.23.0", ssh + "@9.3_p2-r0", "pkg:apk/alpine/openssl@1.1.1w-r1", "pkg:apk/alpine/x@1.0_git20240101-r0"}},
		{false, []string{ssh + "@9.3_p1", ssh + "@garbage", ssh + "@9.3_p1-R3", ssh + "@r3"}},
		{true, []string{lodash + "@4.17.21", lodash + "@4.17.21-rc.1", lodash + "@4.17.20+build"}},
		{false, []string{lodash + "@v4.17.20", lodash + "@4.17", lodash + "@^4.17.20", lodash + "@latest"}},
		// A type without a form, and no package URL at all.
		{false, []string{"pkg:pypi/requests@2.31.0", "pkg:deb/debian/openssl@3.0.11-1", ""}},
	} {
		for _, purl := range tc.purls {
			if got := readableVersion(purl); got != tc.want {
				t.Errorf("readableVersion(%q) = %v, want %v", purl, got, tc.want)
			}
		}
	}
}

// The stand-in scanner is silent on whatever the issue did not record, as the
// real one is on a version it cannot read: that silence must not grade fixed.
func TestLifecycle_AVersionNotReadShowsNothing(t *testing.T) {
	const (
		control = "pkg:golang/stdlib@v1.27.4"
		older   = "pkg:golang/stdlib@1.26.11"
		read    = "pkg:golang/stdlib@1.27.5"
		notRead = "- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner is not known to read go1.28rc1 (sha256:42a9c93208a9…)"
	)
	scannerKnows := func(in LifecycleInputs) LifecycleActions { return decide(in) }
	for _, tc := range []struct {
		name  string
		cm    []SBOMComponent // what cert-manager holds
		got   func(LifecycleInputs) LifecycleActions
		line  string
		asked []string // the bom-refs of cert-manager's document
	}{
		{"a release candidate", []SBOMComponent{comp("stdlib", "go1.28rc1")}, scannerKnows,
			notRead, []string{control}},
		// Without a package URL there is nothing to ask, the control included.
		{"a component without a package URL", []SBOMComponent{{Type: "library", Name: "stdlib", Version: "go1.27.5"}}, scannerKnows,
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner is not known to read go1.27.5 (sha256:42a9c93208a9…)", []string{}},
		// The line names the version not read, not the silent one beside it.
		{"beside a version read and silent", []SBOMComponent{comp("stdlib", "go1.27.5"), comp("stdlib", "go1.28rc1")}, scannerKnows,
			notRead, []string{control, read}},
		// grafana's control is silent too: the version not read is said first.
		{"the recorded version reported on one manifest alone", []SBOMComponent{comp("stdlib", "go1.27.5"), comp("stdlib", "go1.28rc1")},
			func(in LifecycleInputs) LifecycleActions {
				return decideWith(in, func(c ControlCheck, ref string) (ControlFinding, bool) {
					if c.Manifest == cmAmd && ref == control {
						return ControlFinding{ID: c.ID, Severity: "HIGH", Fixed: "1.26.12, 1.27.5"}, true
					}
					return ControlFinding{}, false
				})
			}, notRead, []string{control, read}},
		// A report says more than a version nobody asked about.
		{"reported on one version, another not read", []SBOMComponent{comp("stdlib", "go1.28rc1"), comp("stdlib", "go1.26.11")},
			func(in LifecycleInputs) LifecycleActions { return decide(in, older) },
			"- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:42a9c93208a9…; HIGH, fixed in 1.26.12, 1.27.5)", []string{control, older}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := lifecycle90()
			in.SBOMs[cmAmd] = tc.cm

			c := closeFor(t, tc.got(in), 90)
			if c.Label != "resolved:absent" {
				t.Errorf("label = %s, want resolved:absent:\n%s", c.Label, c.Comment)
			}
			if !slices.Contains(strings.Split(c.Comment, "\n"), tc.line) {
				t.Errorf("the comment lacks the line %q:\n%s", tc.line, c.Comment)
			}

			checks := Lifecycle(in).Checks
			i := slices.IndexFunc(checks, func(c ControlCheck) bool { return c.Manifest == cmAmd })
			if i < 0 {
				t.Fatalf("no document for %s in %+v", cmAmd, checks)
			}
			asked := []string{}
			for _, comp := range documentComponents(checks[i]) {
				asked = append(asked, comp.BOMRef)
			}
			doc := string(checks[i].Document)
			if !slices.Equal(asked, tc.asked) {
				t.Errorf("the document asks %q, want %q:\n%s", asked, tc.asked, doc)
			}
			if strings.Contains(doc, "1.28rc1") {
				t.Errorf("the document holds 1.28rc1, which is not read:\n%s", doc)
			}
			if len(tc.asked) == 0 && !strings.Contains(doc, `"components": []`) {
				t.Errorf("the document lacks %q:\n%s", `"components": []`, doc)
			}
		})
	}
}

// -----------------------------------------------------------------------------
// one spelling of "+" in a document (Req 6.78)
// -----------------------------------------------------------------------------

// syft writes the "+" of a version as %2B and the issue records a plain "+".
// Asked both spellings of one package and version in one document, the scanner
// answers for one alone, so a control beside the version found could be
// reported while the other is silent: a wrong fixed. A document asks %2B only.
func TestControlDocument_AsksAPlusInOneSpelling(t *testing.T) {
	const (
		quic     = "github.com/quic-go/quic-go"
		recorded = "v0.38.1+incompatible"
		fixed    = "v0.38.2+incompatible"
		control  = "pkg:golang/" + quic + "@v0.38.1%2Bincompatible"
		found    = "pkg:golang/" + quic + "@v0.38.2%2Bincompatible"
		head     = "- `github.com/quic-go/quic-go` recorded v0.38.1+incompatible when filed; "
	)
	spelled := func(version, plus string) SBOMComponent {
		c := comp(quic, version)
		c.PURL = strings.ReplaceAll(c.PURL, "+", plus)
		return c
	}
	issue := func(c SBOMComponent) LifecycleInputs {
		in := baseLifecycle()
		in.SBOMs[cmAmd] = []SBOMComponent{c}
		in.Issues = []CVEIssue{{Number: 91, ID: "CVE-2023-49295", State: "open", Images: []string{cmRepo},
			Packages: []Package{{Name: quic, Installed: recorded, Fixed: "0.38.2"}}}}
		return in
	}
	asked := func(refAndVersion ...[2]string) []controlComponent {
		components := []controlComponent{}
		for _, r := range refAndVersion {
			components = append(components, controlComponent{Type: "library", BOMRef: r[0], Name: quic, Version: r[1], PURL: r[0]})
		}
		return components
	}

	for _, tc := range []struct {
		name, version string
		components    []controlComponent
		label, line   string
	}{
		{"the recorded version is found", recorded, asked([2]string{control, recorded}), "resolved:absent",
			head + "no fix shown: the scanner still reports CVE-2023-49295 on v0.38.1+incompatible (sha256:42a9c93208a9…; HIGH, fixed in 0.38.2)"},
		{"a fixed version is found", fixed, asked([2]string{control, recorded}, [2]string{found, fixed}), "resolved:fixed",
			head + "the scanner still reports CVE-2023-49295 on it (HIGH, fixed in 0.38.2) and on no version found now: v0.38.2+incompatible (sha256:42a9c93208a9…)"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var escaped []byte // the document for the SBOM in syft's spelling
			for _, spelling := range []struct{ name, plus string }{{"%2B in the SBOM", "%2B"}, {"+ in the SBOM", "+"}} {
				t.Run(spelling.name, func(t *testing.T) {
					in := issue(spelled(tc.version, spelling.plus))
					checks := Lifecycle(in).Checks
					if len(checks) != 1 {
						t.Fatalf("%d documents wanted, want 1: %+v", len(checks), checks)
					}
					doc := checks[0].Document
					if got := documentComponents(checks[0]); !slices.Equal(got, tc.components) {
						t.Errorf("the document asks %+v, want %+v:\n%s", got, tc.components, doc)
					}
					if spelling.plus == "%2B" {
						escaped = doc
					} else if !bytes.Equal(doc, escaped) {
						t.Errorf("document:\n%s\nwant the one for %%2B:\n%s", doc, escaped)
					}

					// The answer is by the bom-ref asked, so the grade has to
					// look there, whatever the SBOM's own spelling.
					c := closeFor(t, decide(in), 91)
					if c.Label != tc.label {
						t.Errorf("label = %s, want %s:\n%s", c.Label, tc.label, c.Comment)
					}
					if !slices.Contains(strings.Split(c.Comment, "\n"), tc.line) {
						t.Errorf("the comment lacks the line %q:\n%s", tc.line, c.Comment)
					}
				})
			}
		})
	}

	// Only the version's "+" is rewritten: one in a qualifier is not of it.
	t.Run("a + outside the version", func(t *testing.T) {
		for _, plus := range []string{"%2B", "+"} {
			c := spelled(fixed, plus)
			c.PURL += "?x=a+b"
			in := issue(c)
			doc, _, ok := controlDocument(in.Issues[0], cmAmd, in.SBOMs[cmAmd])
			if !ok {
				t.Fatalf("SBOM spelled %s: ok is false, want a document", plus)
			}
			want := asked([2]string{control + "?x=a+b", recorded}, [2]string{found + "?x=a+b", fixed})
			if got := documentComponents(ControlCheck{Document: doc}); !slices.Equal(got, want) {
				t.Errorf("SBOM spelled %s: the document asks %+v, want %+v:\n%s", plus, got, want, doc)
			}
		}
	})
}

// -----------------------------------------------------------------------------
// an apk package, its operating system and its source package (Req 6.78)
// -----------------------------------------------------------------------------

// The scanner says nothing about an apk package asked without the image's
// operating system or without the package's source. The components are read as
// raw objects: a key that must not be there counts like one that must.
func TestControlDocument_AnApkPackageNamesItsSourceAndItsSystem(t *testing.T) {
	system := SBOMComponent{Type: "operating-system", Name: "alpine", Version: "3.18.3"}
	libcrypto := SBOMComponent{Type: "library", Name: "libcrypto3", Version: "3.1.4-r0",
		PURL: "pkg:apk/alpine/libcrypto3@3.1.4-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl"}
	// No upstream qualifier: the package is its own source.
	openssh := SBOMComponent{Type: "library", Name: "openssh", Version: "9.3_p2-r3",
		PURL: "pkg:apk/alpine/openssh@9.3_p2-r3?arch=x86_64&distro=alpine-3.18.3"}
	// A source package with a "+" in its name.
	gtk := SBOMComponent{Type: "library", Name: "gtk-update-icon-cache", Version: "3.24.38-r1",
		PURL: "pkg:apk/alpine/gtk-update-icon-cache@3.24.38-r1?arch=x86_64&distro=alpine-3.18.3&upstream=gtk+3.0"}
	const gtkControl = "pkg:apk/alpine/gtk-update-icon-cache@3.24.37-r0?arch=x86_64&distro=alpine-3.18.3&upstream=gtk+3.0"
	// Named like the operating system, and no apk package.
	npm := SBOMComponent{Type: "library", Name: "alpine", Version: "1.0", PURL: "pkg:npm/alpine@1.0.0"}
	sbom := []SBOMComponent{system, libcrypto, npm}
	issue := func(name, installed, fixed string) CVEIssue {
		return CVEIssue{Number: 92, ID: "CVE-2023-5363", State: "open", Images: []string{grafanaRepo},
			Packages: []Package{{Name: name, Installed: installed, Fixed: fixed}}}
	}

	const (
		entry   = `{"type":"operating-system","bom-ref":"os","name":"alpine","version":"3.18.3"}`
		control = "pkg:apk/alpine/libcrypto3@3.1.2-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl"
	)
	components := func(t *testing.T, doc []byte) []map[string]any {
		t.Helper()
		var parsed struct {
			Components []map[string]any `json:"components"`
		}
		if err := json.Unmarshal(doc, &parsed); err != nil {
			t.Fatalf("%v:\n%s", err, doc)
		}
		return parsed.Components
	}

	for _, tc := range []struct {
		name string
		is   CVEIssue
		sbom []SBOMComponent
		want []string // the components asked, in their order
	}{
		{"with an upstream", issue("libcrypto3", "3.1.2-r0", "3.1.4-r0"), sbom, []string{
			entry,
			`{"type":"library","bom-ref":"` + control + `","name":"libcrypto3","version":"3.1.2-r0","purl":"` + control + `",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"openssl"},{"name":"aquasecurity:trivy:SrcVersion","value":"3.1.2-r0"}]}`,
			`{"type":"library","bom-ref":"` + libcrypto.PURL + `","name":"libcrypto3","version":"3.1.4-r0","purl":"` + libcrypto.PURL + `",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"openssl"},{"name":"aquasecurity:trivy:SrcVersion","value":"3.1.4-r0"}]}`,
		}},
		{"without an upstream", issue("openssh", "9.3_p1-r3", "9.3_p2-r3"), []SBOMComponent{system, openssh}, []string{
			entry,
			`{"type":"library","bom-ref":"pkg:apk/alpine/openssh@9.3_p1-r3?arch=x86_64&distro=alpine-3.18.3","name":"openssh","version":"9.3_p1-r3",
				"purl":"pkg:apk/alpine/openssh@9.3_p1-r3?arch=x86_64&distro=alpine-3.18.3",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"openssh"},{"name":"aquasecurity:trivy:SrcVersion","value":"9.3_p1-r3"}]}`,
			`{"type":"library","bom-ref":"` + openssh.PURL + `","name":"openssh","version":"9.3_p2-r3","purl":"` + openssh.PURL + `",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"openssh"},{"name":"aquasecurity:trivy:SrcVersion","value":"9.3_p2-r3"}]}`,
		}},
		// In a package URL a "+" is itself: read as a space, the source would be one
		// the scanner does not know.
		{"an upstream with a +", issue("gtk-update-icon-cache", "3.24.37-r0", "3.24.38-r1"), []SBOMComponent{system, gtk}, []string{
			entry,
			`{"type":"library","bom-ref":"` + gtkControl + `","name":"gtk-update-icon-cache","version":"3.24.37-r0","purl":"` + gtkControl + `",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"gtk+3.0"},{"name":"aquasecurity:trivy:SrcVersion","value":"3.24.37-r0"}]}`,
			`{"type":"library","bom-ref":"` + gtk.PURL + `","name":"gtk-update-icon-cache","version":"3.24.38-r1","purl":"` + gtk.PURL + `",
				"properties":[{"name":"aquasecurity:trivy:SrcName","value":"gtk+3.0"},{"name":"aquasecurity:trivy:SrcVersion","value":"3.24.38-r1"}]}`,
		}},
		// The operating-system entry is no occurrence of a package named like it.
		{"a package named like the system", issue("alpine", "0.9.0", ""), sbom, []string{
			entry,
			`{"type":"library","bom-ref":"pkg:npm/alpine@0.9.0","name":"alpine","version":"0.9.0","purl":"pkg:npm/alpine@0.9.0"}`,
			`{"type":"library","bom-ref":"pkg:npm/alpine@1.0.0","name":"alpine","version":"1.0","purl":"pkg:npm/alpine@1.0.0"}`,
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			doc, _, ok := controlDocument(tc.is, grafanaAmd, tc.sbom)
			if !ok {
				t.Fatal("ok is false, want a document")
			}
			var want []map[string]any
			if err := json.Unmarshal([]byte("["+strings.Join(tc.want, ",")+"]"), &want); err != nil {
				t.Fatal(err)
			}
			if got := components(t, doc); !reflect.DeepEqual(got, want) {
				t.Errorf("the document asks %d components, want %d:\n%s\nwant:\n%s", len(got), len(want), doc, strings.Join(tc.want, "\n"))
			}
			// The & of a package URL stays readable in the evidence.
			if strings.Contains(string(doc), `\u0026`) {
				t.Errorf("the document holds an escaped &:\n%s", doc)
			}
			if tc.name == "with an upstream" && !strings.Contains(string(doc), "&upstream=openssl") {
				t.Errorf("the document lacks &upstream=openssl:\n%s", doc)
			}
		})
	}

	// The scanner is silent on apk without the entry, the control included, so
	// the close is not graded fixed. The document is written all the same.
	t.Run("no operating-system entry", func(t *testing.T) {
		doc, _, ok := controlDocument(issue("libcrypto3", "3.1.2-r0", "3.1.4-r0"), grafanaAmd, []SBOMComponent{libcrypto})
		if !ok {
			t.Fatal("ok is false, want a document")
		}
		asked := components(t, doc)
		if !slices.ContainsFunc(asked, func(c map[string]any) bool { return c["bom-ref"] == control }) {
			t.Errorf("the document lacks the control %s:\n%s", control, doc)
		}
		if slices.ContainsFunc(asked, func(c map[string]any) bool { return c["type"] == "operating-system" || c["bom-ref"] == "os" }) {
			t.Errorf("the document holds an operating-system entry the SBOM lacks:\n%s", doc)
		}
	})
}

// -----------------------------------------------------------------------------
// a close without an answer is held (Req 6.78)
// -----------------------------------------------------------------------------

// A closed issue's label is never graded again, so a grade on a missing answer
// would stay. The issue is left open and the next run decides it.
func TestLifecycle_ACloseWithoutAnAnswerIsHeld(t *testing.T) {
	const (
		cmKey      = "90/42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa"
		grafanaKey = "90/cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		both       = "sha256:42a9c93208a9…, sha256:cc46dc5b6979…"
		cmAlone    = "sha256:42a9c93208a9…"
	)
	// held says that number waits for the manifests named, and that nothing but
	// the wait comes out for it.
	held := func(t *testing.T, a LifecycleActions, number int, id, manifests string) {
		t.Helper()
		want := []KeptIssue{{number, id, "the control check gave no answer for manifest(s) " + manifests + ", so nothing is graded and the close waits for the next run (Req 6.78)"}}
		if !slices.Equal(a.Held, want) {
			t.Errorf("Held = %+v, want %+v", a.Held, want)
		}
		if !slices.Equal(a.Kept, want) {
			t.Errorf("Kept = %+v, want %+v", a.Kept, want)
		}
		// A close carries the comment, the label and the evidence.
		for _, c := range a.Close {
			t.Errorf("#%d closes %s on a missing answer:\n%s", c.Number, c.Label, c.Comment)
		}
		if len(a.Relabel) != 0 {
			t.Errorf("a label changes while the close waits: %+v", a.Relabel)
		}
	}

	t.Run("1 no answer at all", func(t *testing.T) {
		a := Lifecycle(lifecycle90())
		held(t, a, 90, "CVE-2026-00090", both)
		keys := []string{}
		for _, c := range a.Checks {
			keys = append(keys, c.Key())
		}
		if want := []string{cmKey, grafanaKey}; !slices.Equal(keys, want) {
			t.Errorf("the documents wanted have the keys %q, want %q", keys, want)
		}
	})

	t.Run("2 an answer given on another document", func(t *testing.T) {
		in := answered(lifecycle90())
		answer, ok := in.Control[cmKey]
		if !ok {
			t.Fatalf("no answer under %s in %+v", cmKey, in.Control)
		}
		answer.DocumentSHA256 = strings.Repeat("0", 64)
		in.Control[cmKey] = answer
		held(t, Lifecycle(in), 90, "CVE-2026-00090", cmAlone)
	})

	// Neither a close on coverage nor a reopen rests on the scanner's answers.
	t.Run("3 a covered close and a reopen beside it", func(t *testing.T) {
		in := lifecycle90()
		in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}
		in.Digests[1].Reports = []TrivyReport{manifestReport(cmRepo, cmAmd, []TrivyVuln{high("CVE-2026-56852")})}
		in.Issues = append(in.Issues,
			CVEIssue{Number: 26, ID: "CVE-2026-39822", State: "open", Images: []string{grafanaRepo + ":13-alpine3.23", cmRepo + ":1.21.0-alpine3.23"},
				Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}},
			CVEIssue{Number: 39, ID: "CVE-2026-56852", State: "closed", Labels: []string{"cve", "resolved:fixed"}})
		a := Lifecycle(in)

		if len(a.Held) != 1 || a.Held[0].Number != 90 {
			t.Errorf("Held = %+v, want #90 alone", a.Held)
		}
		if len(a.Close) != 1 || a.Close[0].Number != 26 || a.Close[0].Label != "resolved:accepted" {
			t.Errorf("want one close, #26 as resolved:accepted; got %+v", a.Close)
		} else {
			for _, want := range []string{"Req 6.53", "triage/accepted-risk/grafana.yaml", "transfer: waiting on a grafana release", grafanaAmd[:19]} {
				if !strings.Contains(a.Close[0].Comment, want) {
					t.Errorf("#26: comment lacks %q:\n%s", want, a.Close[0].Comment)
				}
			}
		}
		if len(a.Reopen) != 1 || a.Reopen[0].Number != 39 || !slices.Equal(a.Reopen[0].RemoveLabels, []string{"resolved:fixed"}) {
			t.Errorf("want one reopen, #39, its resolved label removed; got %+v", a.Reopen)
		} else {
			for _, want := range []string{"Req 6.57", cmIdx[:19], cmAmd[:19], "HIGH"} {
				if !strings.Contains(a.Reopen[0].Comment, want) {
					t.Errorf("#39: comment lacks %q:\n%s", want, a.Reopen[0].Comment)
				}
			}
		}
	})

	// What the issue and the SBOMs settle alone asks the scanner nothing, so
	// there is no answer to wait for.
	t.Run("4 closes that ask the scanner nothing", func(t *testing.T) {
		in := lifecycle90()
		in.SBOMs[cmAmd] = []SBOMComponent{}
		cut, ok := ParseCVEIssue(80, "OPEN", nil, cutBody("CVE-2026-00080", []string{grafanaRepo}, "1 of 2", "`stdlib` v1.26.3 → fixed in 1.26.4"))
		if !ok {
			t.Fatal("the cut issue is ours")
		}
		in.Issues = append(in.Issues, cut,
			CVEIssue{Number: 74, ID: "CVE-2026-00074", State: "open", Images: []string{grafanaRepo}},
			CVEIssue{Number: 76, ID: "CVE-2026-00076", State: "open", Images: []string{"ghcr.io/mm-weber/dhc/drill-app:1"}, Packages: std},
			CVEIssue{Number: 85, ID: "CVE-2026-00085", State: "open", Images: []string{grafanaRepo}, Packages: gone})
		a := Lifecycle(in)

		for _, tc := range []struct {
			number      int
			label, line string
		}{
			{74, "resolved:absent", "- the issue records no package, so no version bump can be shown; the finding is absent from every report"},
			{76, "resolved:absent", "- no bump is claimed, the finding is absent from every report: none of the issue's images holds a supported digest today (ghcr.io/mm-weber/dhc/drill-app)"},
			{80, "resolved:absent", "- no bump is claimed, the finding is absent from every report: the issue's list of affected images was cut when it was filed, 1 of 2 left out, and the SBOMs of the images left out are not read"},
			{85, "resolved:removed", "- `github.com/gone/pkg` recorded v1.0.0 when filed; in no supported manifest's SBOM now"},
			{90, "resolved:absent", "- no bump is claimed, the finding is absent from every report: no verified SBOM with components for manifest(s) sha256:42a9c93208a9…"},
		} {
			c := closeFor(t, a, tc.number)
			if c.Label != tc.label {
				t.Errorf("#%d: label = %s, want %s:\n%s", tc.number, c.Label, tc.label, c.Comment)
			}
			if !slices.Contains(strings.Split(c.Comment, "\n"), tc.line) {
				t.Errorf("#%d: the comment lacks the line %q:\n%s", tc.number, tc.line, c.Comment)
			}
		}
		if len(a.Held) != 0 {
			t.Errorf("Held = %+v, want none", a.Held)
		}
		for _, c := range a.Checks {
			t.Errorf("#%d wants a document asked on %s:\n%s", c.Issue, c.Manifest, c.Document)
		}
	})

	// Case 2 from the SBOM's side. Read on the old answer, the version that came
	// in since was never asked, and its silence would look like fixed.
	t.Run("5 the SBOM changed between asking and deciding", func(t *testing.T) {
		in := answered(lifecycle90())
		in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.6")}
		held(t, Lifecycle(in), 90, "CVE-2026-00090", cmAlone)
	})

	// Nothing is graded on part of the answers, not even a verdict that the
	// missing one could not turn into fixed.
	t.Run("6 one package not shown already, another manifest unanswered", func(t *testing.T) {
		const older = "pkg:golang/stdlib@1.26.11"
		in := lifecycle90()
		in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.11")}
		in.SBOMs[cmAmd] = []SBOMComponent{comp("golang.org/x/crypto", "v0.54.0")}
		in.Issues[0].Packages = append(in.Issues[0].Packages, Package{Name: "golang.org/x/crypto", Installed: "v0.50.0", Fixed: "0.52.0"})
		in = answered(in, older)

		// With both answers, grafana's alone shows stdlib not fixed.
		const notShown = "- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)"
		if c := closeFor(t, Lifecycle(in), 90); c.Label != "resolved:absent" || !slices.Contains(strings.Split(c.Comment, "\n"), notShown) {
			t.Fatalf("with every answer: label = %s, want resolved:absent with the line %q:\n%s", c.Label, notShown, c.Comment)
		}

		if _, ok := in.Control[cmKey]; !ok {
			t.Fatalf("no answer under %s in %+v", cmKey, in.Control)
		}
		delete(in.Control, cmKey)
		held(t, Lifecycle(in), 90, "CVE-2026-00090", cmAlone)
	})
}

// -----------------------------------------------------------------------------
// the evidence file says what was asked and what was answered (Req 6.78, 6.72)
// -----------------------------------------------------------------------------

// parsedJSON is a JSON text as a value, so two spellings of it compare equal.
func parsedJSON(t *testing.T, data []byte) (v any) {
	t.Helper()
	if err := json.Unmarshal(data, &v); err != nil {
		t.Fatalf("%v:\n%s", err, data)
	}
	return v
}

// checkEvidenceFile writes the evidence as the command does, reads it back and
// holds it to what every such file must say, asked being the documents of the
// run: the schema, no null list, the very documents asked, and every package
// URL the scanner was asked about findable in its manifest's document.
func checkEvidenceFile(t *testing.T, e Evidence, asked []ControlCheck) {
	t.Helper()
	data, err := json.MarshalIndent(e, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	if e.SchemaVersion != 2 {
		t.Errorf("#%d: schema_version = %d, want 2", e.Issue, e.SchemaVersion)
	}
	for _, gone := range []string{"null", "bumped"} {
		if strings.Contains(string(data), gone) {
			t.Errorf("#%d: the evidence file holds %q:\n%s", e.Issue, gone, data)
		}
	}

	type entry struct{ Manifest, PURL, Answer string }
	var file struct {
		SBOM struct {
			Checks []struct {
				Manifest string          `json:"manifest"`
				AskedAt  string          `json:"asked_at"`
				Document json.RawMessage `json:"document"`
			} `json:"checks"`
			Packages []struct{ Controls, Found []entry } `json:"packages"`
		} `json:"sbom"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		t.Fatalf("%v:\n%s", err, data)
	}

	want := []ControlCheck{}
	for _, c := range asked {
		if c.Issue == e.Issue {
			want = append(want, c)
		}
	}
	if len(file.SBOM.Checks) != len(want) {
		t.Fatalf("#%d: the file holds %d documents, %d were asked:\n%s", e.Issue, len(file.SBOM.Checks), len(want), data)
	}
	refs := map[string]bool{} // manifest and bom-ref of every component asked
	for i, got := range file.SBOM.Checks {
		if got.Manifest != want[i].Manifest || got.AskedAt != "2026-09-05T06:31:00Z" {
			t.Errorf("#%d: check %d is of %s at %q, want %s at 2026-09-05T06:31:00Z", e.Issue, i, got.Manifest, got.AskedAt, want[i].Manifest)
		}
		if !reflect.DeepEqual(parsedJSON(t, got.Document), parsedJSON(t, want[i].Document)) {
			t.Errorf("#%d: the document of %s is not the one asked:\n%s\nasked:\n%s", e.Issue, got.Manifest, got.Document, want[i].Document)
		}
		for _, c := range documentComponents(ControlCheck{Document: got.Document}) {
			refs[got.Manifest+" "+c.BOMRef] = true
		}
	}
	for _, p := range file.SBOM.Packages {
		for _, c := range p.Controls {
			if !refs[c.Manifest+" "+c.PURL] {
				t.Errorf("#%d: the control %s of %s is in no document of the file", e.Issue, c.PURL, c.Manifest)
			}
		}
		for _, f := range p.Found {
			if (f.Answer == "reported" || f.Answer == "not reported") && !refs[f.Manifest+" "+f.PURL] {
				t.Errorf("#%d: %s of %s is %q but in no document of the file", e.Issue, f.PURL, f.Manifest, f.Answer)
			}
		}
	}
}

// A reader of the file must be able to see why the label holds and to ask the
// scanner the same again, without the run that wrote it.
func TestLifecycle_AFixedCloseCarriesItsQuestionsAndAnswers(t *testing.T) {
	const (
		onCM      = `{"manifest":"sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa",`
		onGrafana = `{"manifest":"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170",`
		stdlib    = `{"name":"stdlib","recorded":"v1.27.4","fixed":"1.26.12, 1.27.5",`
		verdict   = `"severity":"HIGH","fixed_now":"1.26.12, 1.27.5"}`
		control   = `"purl":"pkg:golang/stdlib@v1.27.4","answer":"reported",` + verdict
		quic      = "github.com/quic-go/quic-go"
		apk       = "pkg:apk/alpine/libcrypto3@"
		qualified = "?arch=x86_64&distro=alpine-3.18.3&upstream=openssl"
		openssl   = `"purl":"pkg:deb/debian/openssl@3.0.11-1",`
		deb       = `[{"name":"openssl","recorded":"3.0.11-1","fixed":"3.0.11-2","shown":"not shown",`
	)
	// inCM is lifecycle90 with the issue filed against cert-manager alone, and
	// cert-manager holding what is given.
	inCM := func(components ...SBOMComponent) LifecycleInputs {
		in := lifecycle90()
		in.Issues[0].Images = []string{cmRepo}
		in.SBOMs[cmAmd] = components
		return in
	}
	// issueInCM is one issue of its own over cert-manager.
	issueInCM := func(number int, id string, p Package, components ...SBOMComponent) LifecycleInputs {
		in := baseLifecycle()
		in.SBOMs[cmAmd] = components
		in.Issues = []CVEIssue{{Number: number, ID: id, State: "open", Images: []string{cmRepo}, Packages: []Package{p}}}
		return in
	}
	older := inCM(comp("stdlib", "go1.26.11"))
	older.Issues[0].Images = []string{grafanaRepo, cmRepo}

	noVersion := inCM(comp("stdlib", "go1.27.5"), comp("golang.org/x/crypto", "v0.54.0"))
	noVersion.Issues[0].Packages = append(noVersion.Issues[0].Packages, Package{Name: "golang.org/x/crypto", Fixed: "0.52.0"})

	cut, ok := ParseCVEIssue(80, "OPEN", nil, cutBody("CVE-2026-00080", []string{grafanaRepo}, "1 of 2", "`stdlib` v1.26.3 → fixed in 1.26.4"))
	if !ok {
		t.Fatal("the cut issue is ours")
	}
	cutList := baseLifecycle()
	cutList.Issues = []CVEIssue{cut}

	// A type without a form, still at the recorded version: the version found is
	// spelled exactly like its control, so the document holds it once.
	stillDeb := issueInCM(93, "CVE-2026-00093", Package{Name: "openssl", Installed: "3.0.11-1", Fixed: "3.0.11-2"},
		SBOMComponent{Type: "library", Name: "openssl", Version: "3.0.11-1", PURL: "pkg:deb/debian/openssl@3.0.11-1"})

	for _, tc := range []struct {
		name     string
		in       LifecycleInputs // with the scanner's answers
		number   int
		label    string
		asked    []string // the manifests whose documents the file holds
		packages string
	}{
		{"the recorded version reported, the version found not", answered(inCM(comp("stdlib", "go1.27.5"))), 90, "resolved:fixed", []string{cmAmd},
			`[` + stdlib + `"shown":"fixed","controls":[` + onCM + control + `],"found":[` +
				onCM + `"version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]}]`},
		{"reported on a version found", answered(older, "pkg:golang/stdlib@1.26.11"), 90, "resolved:absent", []string{cmAmd, grafanaAmd},
			`[` + stdlib + `"shown":"not shown","controls":[` + onCM + control + `,` + onGrafana + control + `],"found":[` +
				onCM + `"version":"go1.26.11","purl":"pkg:golang/stdlib@1.26.11","answer":"reported",` + verdict + `,` +
				onGrafana + `"version":"go1.26.12","purl":"pkg:golang/stdlib@1.26.12","answer":"not reported"},` +
				onGrafana + `"version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]}]`},
		{"a version not read", answered(inCM(comp("stdlib", "go1.28rc1"))), 90, "resolved:absent", []string{cmAmd},
			`[` + stdlib + `"shown":"not shown","controls":[` + onCM + control + `],"found":[` +
				onCM + `"version":"go1.28rc1","purl":"pkg:golang/stdlib@1.28rc1","answer":"not read"}]}]`},
		{"a component without a package URL", answered(inCM(SBOMComponent{Type: "library", Name: "stdlib", Version: "go1.27.5"})), 90, "resolved:absent", []string{cmAmd},
			`[` + stdlib + `"shown":"not shown","controls":[],"found":[` +
				onCM + `"version":"go1.27.5","purl":"","answer":"not read"}]}]`},
		{"a package in no SBOM", answered(inCM(comp("golang.org/x/crypto", "v0.54.0"))), 90, "resolved:removed", []string{},
			`[` + stdlib + `"shown":"removed","controls":[],"found":[]}]`},
		{"a package without a recorded version beside one asked", answered(noVersion), 90, "resolved:absent", []string{cmAmd},
			`[` + stdlib + `"shown":"fixed","controls":[` + onCM + control + `],"found":[` +
				onCM + `"version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]},` +
				`{"name":"golang.org/x/crypto","recorded":"","fixed":"0.52.0","shown":"not shown","controls":[],"found":[` +
				onCM + `"version":"v0.54.0","purl":"pkg:golang/golang.org/x/crypto@v0.54.0","answer":"not asked"}]}]`},
		{"graded before the scanner is asked", cutList, 80, "resolved:absent", []string{},
			`[{"name":"stdlib","recorded":"v1.26.3","fixed":"1.26.4","shown":"not asked","controls":[],"found":[` +
				onGrafana + `"version":"go1.26.4","purl":"pkg:golang/stdlib@1.26.4","answer":"not asked"}]}]`},
		{"not read, spelled like its control, reported", answered(stillDeb), 93, "resolved:absent", []string{cmAmd},
			deb + `"controls":[` + onCM + openssl + `"answer":"reported","severity":"HIGH","fixed_now":"3.0.11-2"}],"found":[` +
				onCM + `"version":"3.0.11-1",` + openssl + `"answer":"reported","severity":"HIGH","fixed_now":"3.0.11-2"}]}]`},
		// The same component was asked, but silence on a version not read says
		// nothing, whatever the document also holds it as.
		{"not read, spelled like its control, silent", answeredWith(stillDeb, func(ControlCheck, string) (ControlFinding, bool) { return ControlFinding{}, false }), 93, "resolved:absent", []string{cmAmd},
			deb + `"controls":[` + onCM + openssl + `"answer":"not reported"}],"found":[` +
				onCM + `"version":"3.0.11-1",` + openssl + `"answer":"not read"}]}]`},
		// The SBOM spells the "+" plain. The file names the package URL as asked,
		// so a reader finds it in the document beside it.
		{"a + in the version", answered(issueInCM(91, "CVE-2023-49295", Package{Name: quic, Installed: "v0.38.1+incompatible", Fixed: "0.38.2"},
			comp(quic, "v0.38.2+incompatible"))), 91, "resolved:fixed", []string{cmAmd},
			`[{"name":"github.com/quic-go/quic-go","recorded":"v0.38.1+incompatible","fixed":"0.38.2","shown":"fixed","controls":[` +
				onCM + `"purl":"pkg:golang/github.com/quic-go/quic-go@v0.38.1%2Bincompatible","answer":"reported","severity":"HIGH","fixed_now":"0.38.2"}],"found":[` +
				onCM + `"version":"v0.38.2+incompatible","purl":"pkg:golang/github.com/quic-go/quic-go@v0.38.2%2Bincompatible","answer":"not reported"}]}]`},
		// An & in a package URL reads back as itself from the file.
		{"an apk package", answered(issueInCM(92, "CVE-2023-5363", Package{Name: "libcrypto3", Installed: "3.1.2-r0", Fixed: "3.1.4-r0"},
			SBOMComponent{Type: "operating-system", Name: "alpine", Version: "3.18.3"},
			SBOMComponent{Type: "library", Name: "libcrypto3", Version: "3.1.4-r0", PURL: apk + "3.1.4-r0" + qualified})), 92, "resolved:fixed", []string{cmAmd},
			`[{"name":"libcrypto3","recorded":"3.1.2-r0","fixed":"3.1.4-r0","shown":"fixed","controls":[` +
				onCM + `"purl":"` + apk + "3.1.2-r0" + qualified + `","answer":"reported","severity":"HIGH","fixed_now":"3.1.4-r0"}],"found":[` +
				onCM + `"version":"3.1.4-r0","purl":"` + apk + "3.1.4-r0" + qualified + `","answer":"not reported"}]}]`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := Lifecycle(tc.in)
			c := closeFor(t, a, tc.number)
			if c.Label != tc.label {
				t.Errorf("label = %s, want %s:\n%s", c.Label, tc.label, c.Comment)
			}
			if c.Evidence.SBOM == nil {
				t.Fatal("the evidence holds no sbom")
			}
			got, err := json.Marshal(c.Evidence.SBOM.Packages)
			if err != nil {
				t.Fatal(err)
			}
			// json.Marshal writes & as \u0026, the same text to a parser.
			if got := strings.ReplaceAll(string(got), `\u0026`, "&"); got != tc.packages {
				t.Errorf("packages:\n%s\nwant:\n%s", got, tc.packages)
			}
			asked := []string{}
			for _, check := range c.Evidence.SBOM.Checks {
				asked = append(asked, check.Manifest)
			}
			if !slices.Equal(asked, tc.asked) {
				t.Errorf("the file holds the documents of %q, want %q", asked, tc.asked)
			}
			checkEvidenceFile(t, c.Evidence, a.Checks)
		})
	}
}

// -----------------------------------------------------------------------------
// the known pairs, asked before any document (Req 6.78)
// -----------------------------------------------------------------------------

// A form of version is read on the strength of a pair that proves it: one
// version the scanner reports and one it is silent on, spelled and asked as a
// document asks it. Without the reported one, a scanner that stopped reading
// the form would pass. Without the silent one, so would a scanner that reports
// whatever it is asked.
func TestControlPairs_EveryFormHasItsPair(t *testing.T) {
	data, err := os.ReadFile("../control-pairs.cdx.json")
	if err != nil {
		t.Fatal(err)
	}
	// Not controlComponent: a pair holds a property more than a document's.
	var file struct {
		Components []struct {
			Type       string            `json:"type"`
			BOMRef     string            `json:"bom-ref"`
			Name       string            `json:"name"`
			PURL       string            `json:"purl"`
			Properties []controlProperty `json:"properties"`
		} `json:"components"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		t.Fatal(err)
	}
	// The scanner is silent on apk without the image's system.
	if len(file.Components) == 0 || file.Components[0].Type != "operating-system" {
		t.Fatal("the first component is not the operating-system entry")
	}

	// proven counts, per form of readableVersion, what its pairs expect.
	proven := map[string]map[string]int{"pkg:golang/stdlib": {}, "pkg:golang/": {}, "pkg:apk/": {}, "pkg:npm/": {}}
	expectation := regexp.MustCompile(`^(reported|silent) [^ ]+$`)
	for _, c := range file.Components[1:] {
		values := map[string][]string{}
		for _, p := range c.Properties {
			values[p.Name] = append(values[p.Name], p.Value)
		}
		expect := values["dhc:control:expect"]
		if len(expect) != 1 || !expectation.MatchString(expect[0]) {
			t.Errorf("%s: dhc:control:expect = %q, want one \"reported <id>\" or \"silent <id>\"", c.PURL, expect)
			continue
		}
		// The answer is matched by bom-ref, and a document's is its package URL.
		if c.BOMRef != c.PURL {
			t.Errorf("%s: bom-ref = %s, want the package URL", c.PURL, c.BOMRef)
		}
		if !readableVersion(c.PURL) {
			t.Errorf("%s: its version is in no form readableVersion reads", c.PURL)
			continue
		}
		if asked := askedPURL(c.PURL); asked != c.PURL {
			t.Errorf("%s: a document asks %s, so the pair proves a spelling that is never asked", c.PURL, asked)
		}
		if want := sourceProperties(c.Name, c.PURL); want != nil {
			for _, p := range want {
				if got := values[p.Name]; !slices.Equal(got, []string{p.Value}) {
					t.Errorf("%s: %s = %q, want %q as a document asks it", c.PURL, p.Name, got, p.Value)
				}
			}
		}

		identity, _, _ := purlParts(c.PURL)
		form := identity
		if identity != "pkg:golang/stdlib" {
			kind, _, _ := strings.Cut(identity, "/")
			form = kind + "/"
		}
		verb, _, _ := strings.Cut(expect[0], " ")
		proven[form][verb]++
	}
	for form, verbs := range proven {
		for _, verb := range []string{"reported", "silent"} {
			if verbs[verb] == 0 {
				t.Errorf("the form of %s has no %q pair", form, verb)
			}
		}
	}
}

// -----------------------------------------------------------------------------
// no version is compared (Req 6.78)
// -----------------------------------------------------------------------------

// The scanner orders versions, the pipeline does not: its own comparison graded
// a close fixed on a version still affected. A guard on the files that grade,
// by the names the comparison went under.
func TestControl_NoVersionIsCompared(t *testing.T) {
	for _, name := range []string{"lifecycle.go", "control.go", "evidence.go", "seen.go"} {
		src, err := os.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		for _, gone := range []string{"bumpedTo", "fixForLine", "compareVersions", "digitsRe", "Bumped"} {
			if strings.Contains(string(src), gone) {
				t.Errorf("%s holds %q: a close is graded on the scanner's answers, not on a version comparison", name, gone)
			}
		}
	}
}
