package rescan

import (
	"bytes"
	"encoding/json"
	"reflect"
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
