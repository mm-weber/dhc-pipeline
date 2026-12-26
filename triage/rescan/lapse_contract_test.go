package rescan

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// ---- the lapse note: one contract, two sides ----
//
// scripts/compile-vex.sh writes the under_investigation for a finding whose
// accepted-risk exception expired (Req 6.41) with a note naming the lapse;
// namesLapse recognises that note by its words, and readDigest reads such a
// statement before a correction. The two sides share no code, only the
// wording, so this test runs the REAL compiler (owner's decision of
// 2026-12-02): a rewording on either side turns it red.
//
// The worked example is CVE-2026-100349 on kin-openapi: the source holds the
// not_affected of 2026-10-21 and its correction of 2026-12-01, the exception
// expired on 2026-11-30, the release-time scan of 2026-12-01 still lists the
// finding, and the previous document carries the compiler's own
// under_investigation first seen on 2026-09-30 (so the derived statement is
// dated before the claim and is no correction itself).
func TestLapseNote_TheCompilerWritesWhatNamesLapseReads(t *testing.T) {
	for _, tool := range []string{"bash", "python3"} {
		if _, err := exec.LookPath(tool); err != nil {
			t.Skipf("%s is not on PATH: the compiler cannot run here", tool)
		}
	}
	const (
		g7       = "pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc-copy%2Fgrafana"
		digest   = "sha256:b6987eb3910fe3f4a05011f76f76c5d56728017a6db1afb491d7f4ba51ff182e"
		server   = "usr/share/grafana/bin/grafana"
		why      = "The not_affected claim of 2026-10-21 rested on the server linking no openapi3filter; a plugin was found that links it, so the claim no longer holds."
		expiry   = "2026-11-30"
		reportAt = "2026-12-01T06:00:00Z"
	)
	dir := t.TempDir()
	write := func(name string, v any) string {
		t.Helper()
		b, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		p := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, b, 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}
	statement := func(status, ts, product, sub, notes string) map[string]any {
		st := map[string]any{
			"vulnerability": map[string]any{"name": correctionCVE},
			"products":      []any{map[string]any{"@id": product, "subcomponents": []any{map[string]any{"@id": sub}}}},
			"status":        status,
			"timestamp":     ts,
		}
		if status == "not_affected" {
			st["justification"] = "vulnerable_code_not_in_execute_path"
		}
		if notes != "" {
			st["status_notes"] = notes
		}
		return st
	}
	vexDoc := func(id string, sts ...map[string]any) map[string]any {
		return map[string]any{"@context": "https://openvex.dev/ns/v0.2.0", "@id": id,
			"author": "test", "version": 1, "statements": sts}
	}
	write("src/"+correctionCVE+".openvex.json", vexDoc("https://openvex.dev/docs/public/t",
		statement("not_affected", claimDay, g7, kinOpenAPI, ""),
		statement("under_investigation", correctionDay, g7, kinOpenAPI, why)))
	previous := write("previous.json", vexDoc("https://openvex.dev/docs/dhc/previous",
		statement("under_investigation", firstSeenDay, "pkg:oci/grafana@"+digest, kinOpenAPIAt,
			"uncovered at release time")))
	scan := write("scan.json", map[string]any{
		"SchemaVersion": 2, "CreatedAt": reportAt, "ArtifactName": "ghcr.io/mm-weber/dhc-copy/grafana",
		"Results": []any{map[string]any{"Target": server, "Class": "lang-pkgs", "Type": "gobinary",
			"Vulnerabilities": []any{map[string]any{"VulnerabilityID": correctionCVE,
				"PkgName": "github.com/getkin/kin-openapi", "Severity": "HIGH",
				"PkgIdentifier": map[string]any{"PURL": kinOpenAPIAt}}}}},
	})
	exceptions := filepath.Join(dir, "accepted-risk", "grafana.yaml")
	if err := os.MkdirAll(filepath.Dir(exceptions), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(exceptions, []byte(`vulnerabilities:
  - id: `+correctionCVE+`
    purls: ["`+kinOpenAPI+`"]
    treatment: accept
    owner: mm-weber
    statement: "accept: the exception for the corrected claim"
    decided_at: 2026-11-02
    expired_at: `+expiry+`
`), 0o644); err != nil {
		t.Fatal(err)
	}

	out := filepath.Join(dir, "out")
	cmd := exec.Command("bash", filepath.Join("..", "..", "scripts", "compile-vex.sh"),
		filepath.Join(dir, "src"), out, "grafana", digest, "13.1.7-alpine3.23", "13-alpine3.23")
	var env []string
	for _, kv := range os.Environ() {
		if !strings.HasPrefix(kv, "COMPILE_VEX_") {
			env = append(env, kv)
		}
	}
	cmd.Env = append(env,
		"COMPILE_VEX_ROOT="+dir, // no definition tree: the product is the given name
		"COMPILE_VEX_EXCEPTIONS="+exceptions,
		"COMPILE_VEX_SCAN_REPORTS="+scan,
		"COMPILE_VEX_PREVIOUS="+previous,
	)
	if b, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("compile-vex.sh: %v\n%s", err, b)
	}
	data, err := os.ReadFile(filepath.Join(out, "grafana.openvex.json"))
	if err != nil {
		t.Fatal(err)
	}
	compiled, err := ParseVEX(data)
	if err != nil {
		t.Fatal(err)
	}

	// The compiler's side: exactly one statement names the lapse, and it is
	// the under_investigation derived for the expired exception, not the
	// source's correction.
	var lapse *VEXStatement
	for _, st := range compiled.Statements {
		if !namesLapse(st) {
			continue
		}
		if lapse != nil {
			t.Fatalf("two statements name the lapse: %+v and %+v", *lapse, st)
		}
		st := st
		lapse = &st
	}
	if lapse == nil {
		t.Fatalf("namesLapse recognises no statement the compiler wrote; the compiled notes are:\n%s", notesOf(compiled))
	}
	if lapse.Status != "under_investigation" || !strings.Contains(lapse.StatusNotes, "expired on "+expiry) {
		t.Errorf("the statement naming the lapse is the derived under_investigation for the exception expired on %s; got %+v", expiry, *lapse)
	}

	// readDigest's side: the corrected claim plus the lapse statement leaves
	// the package undecided, and the statement read is the one naming the
	// lapse, not the correction.
	c := readDigest(&compiled, correctionCVE, kinOpenAPIAt, reportAt)
	if !c.undecided {
		t.Errorf("a corrected claim with a lapsed exception is undecided; got %+v", c)
	}
	if c.statement == nil || c.statement.StatusNotes != lapse.StatusNotes {
		got := "(none)"
		if c.statement != nil {
			got = c.statement.StatusNotes
		}
		t.Errorf("the statement read names the lapse:\nwant %q\n got %q", lapse.StatusNotes, got)
	}
}

func notesOf(d VEXDocument) string {
	var b strings.Builder
	for _, st := range d.Statements {
		b.WriteString(st.Status + ": " + st.StatusNotes + "\n")
	}
	return b.String()
}
