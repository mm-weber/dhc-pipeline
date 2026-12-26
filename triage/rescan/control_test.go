package rescan

import (
	"bytes"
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
