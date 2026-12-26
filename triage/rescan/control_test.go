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
