package rescan

import (
	"bytes"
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
