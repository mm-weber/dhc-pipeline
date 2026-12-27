package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline/triage/rescan"
)

// The example of the tests in this file: grafana@sha256:9f8e..., one platform
// manifest sha256:b2ce..., and the open issue #22 (CVE-2026-27145).
const (
	grafana     = "ghcr.io/acme/dhc/grafana"
	digest      = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
	manifestHex = "b2ce3f12aabe499707298e184b631a12571b2bc29abe34c94865be976713e3e3"
	manifest    = "sha256:" + manifestHex
	work        = "grafana__9f8ebabb37c6"
	cve         = "CVE-2026-27145"
	attestedAt  = "2026-12-15T02:13:36Z"
	dbUpdated   = "2026-12-15T01:13:46Z"
)

// buildLifecycle builds the command into a temporary directory and returns
// the binary's path.
func buildLifecycle(t *testing.T) string {
	t.Helper()
	bin := filepath.Join(t.TempDir(), "rescan-lifecycle")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	return bin
}

// lifecycleFixture writes the smallest input set the command takes and
// returns the flags; record false leaves out --reattest-record, earlier false
// leaves out --earlier and the scan report attested before today.
func lifecycleFixture(t *testing.T, record, earlier bool) (dir string, args []string) {
	t.Helper()
	dir = t.TempDir()
	write := func(rel, content string) {
		t.Helper()
		p := filepath.Join(dir, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("enumeration.tsv", grafana+"\t13.1.5-alpine3.23\t"+digest+"\tlinux/amd64\t"+manifest+"\tsupported\n")
	write(filepath.Join("trivy", work+"__linux-amd64.json"),
		`{"CreatedAt":"2026-12-18T06:00:00Z","ArtifactName":"`+grafana+"@"+manifest+`","Trivy":{"Version":"0.77.0"},`+
			`"Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}`)
	write(filepath.Join("sboms", "sha256-"+manifestHex+".cdx.json"),
		`{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"type":"library","name":"stdlib","version":"go1.26.4","purl":"pkg:golang/stdlib@1.26.4"}]}`)
	body := "## " + cve + ", HIGH\n\n<!-- rescan-cve: " + cve + " -->\n\n| Field | Value |\n|---|---|\n" +
		"| Affected images | " + grafana + ":13.1.5-alpine3.23 |\n\n### Package(s)\n\n" +
		"- `stdlib` v1.26.3 → fixed in 1.25.11, 1.26.4\n\n### Details\n"
	issues, err := json.Marshal([]map[string]any{{
		"number": 22, "state": "OPEN", "body": body,
		"labels": []map[string]string{{"name": "cve"}}, "createdAt": "2026-12-01T00:00:00Z",
	}})
	if err != nil {
		t.Fatal(err)
	}
	write("issues.json", string(issues))
	write("trivy-version.json", `{"Version":"0.77.0","VulnerabilityDB":{"Version":2,"UpdatedAt":"2026-12-18T01:02:03Z"}}`)
	if err := os.MkdirAll(filepath.Join(dir, "vex"), 0o755); err != nil {
		t.Fatal(err)
	}
	write("reattest.jsonl", `{"repository":"`+grafana+`","digest":"`+digest+`","failed":"scan report attestation","retries":0}`+"\n")
	args = []string{
		"--enumeration", filepath.Join(dir, "enumeration.tsv"),
		"--reports", filepath.Join(dir, "trivy"),
		"--sboms", filepath.Join(dir, "sboms"),
		"--issues", filepath.Join(dir, "issues.json"),
		"--scanner", filepath.Join(dir, "trivy-version.json"),
		"--vex-dir", filepath.Join(dir, "vex"),
		"--aperture", "CRITICAL,HIGH",
		"--evidence-lines", "10",
		"--evidence-dir", filepath.Join(dir, "status"),
		"--out", filepath.Join(dir, "actions.json"),
	}
	if earlier {
		write(filepath.Join("earlier", "sha256-"+manifestHex+".vuln.json"),
			`{"scanner":{"uri":"pkg:github/aquasecurity/trivy@0.77.0","version":"0.77.0",`+
				`"db":{"uri":"ghcr.io/aquasecurity/trivy-db:2","version":"`+dbUpdated+`"},`+
				`"result":{"SchemaVersion":2,"CreatedAt":"2026-12-15T02:05:34Z","ArtifactName":"`+grafana+"@"+manifest+`",`+
				`"Trivy":{"Version":"0.77.0"},"Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}},`+
				`"metadata":{"scanStartedOn":"`+attestedAt+`","scanFinishedOn":"`+attestedAt+`"}}`)
		args = append(args, "--earlier", filepath.Join(dir, "earlier"))
	}
	if record {
		args = append(args, "--reattest-record", filepath.Join(dir, "reattest.jsonl"))
	}
	return dir, args
}

// runLifecycle runs the command and returns what it printed.
func runLifecycle(bin string, args []string) (stdout, stderr string, err error) {
	cmd := exec.Command(bin, args...)
	var so, se bytes.Buffer
	cmd.Stdout, cmd.Stderr = &so, &se
	err = cmd.Run()
	return so.String(), se.String(), err
}

// The control check of the fixture (Req 6.78): #22 records stdlib v1.26.3 and
// its image holds go1.26.4, so the one document asks about both.
const (
	controlRef = "pkg:golang/stdlib@v1.26.3"
	foundRef   = "pkg:golang/stdlib@1.26.4"
	askedAt    = "2026-12-18T06:05:00Z"
	// wantedDocument is where that document lies under --control-dir, and
	// answerName where scripts/control-check.sh writes the answer to it.
	wantedDocument = "22/" + manifestHex + ".cdx.json"
	answerName     = "22/" + manifestHex + ".answer.json"
	// onTheControlAlone is the scanner's answer that shows a fix: the finding
	// on the recorded version and not on the version found.
	onTheControlAlone = `{"SchemaVersion":2,"CreatedAt":"` + askedAt + `","ArtifactType":"cyclonedx","Trivy":{"Version":"0.77.0"},` +
		`"Results":[{"Class":"lang-pkgs","Type":"gobinary","Vulnerabilities":[{"VulnerabilityID":"` + cve + `","PkgName":"stdlib",` +
		`"PkgIdentifier":{"BOMRef":"` + controlRef + `"},"InstalledVersion":"v1.26.3","FixedVersion":"1.25.11, 1.26.4","Severity":"HIGH"}]}]}`
)

func writeFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func readFile(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// filesUnder lists the files below dir, by their path from it, in order.
func filesUnder(t *testing.T, dir string) []string {
	t.Helper()
	files := []string{}
	err := filepath.WalkDir(dir, func(path string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() {
			return err
		}
		rel, err := filepath.Rel(dir, path)
		files = append(files, filepath.ToSlash(rel))
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return files
}

// planControl runs the command's plan mode, which writes the documents it
// wants asked under <dir>/control, and returns that directory and the output.
func planControl(t *testing.T, bin, dir string, args []string) (control, stdout string) {
	t.Helper()
	control = filepath.Join(dir, "control")
	stdout, stderr, err := runLifecycle(bin, append(slices.Clone(args), "--control-dir", control, "--control-plan"))
	if err != nil {
		t.Fatalf("--control-plan: %v; want exit 0 (stderr: %q)", err, stderr)
	}
	return control, stdout
}

// askedAndAnswered does what the rescan does between its two runs of the
// command: the documents are planned, then what scripts/control-check.sh writes
// is put beside them, the answer showing a fix and the fixture's scanner. The
// flags returned are those of the deciding run.
func askedAndAnswered(t *testing.T, bin, dir string, args []string) (control string, decide []string) {
	t.Helper()
	control, _ = planControl(t, bin, dir, args)
	writeFile(t, filepath.Join(control, answerName), onTheControlAlone)
	writeFile(t, filepath.Join(control, "scanner.json"), readFile(t, filepath.Join(dir, "trivy-version.json")))
	return control, append(slices.Clone(args), "--control-dir", control)
}

// errorLine says whether one line of out starts with prefix and holds every part.
func errorLine(out, prefix string, parts ...string) bool {
	return slices.ContainsFunc(strings.Split(out, "\n"), func(line string) bool {
		return strings.HasPrefix(line, prefix) &&
			!slices.ContainsFunc(parts, func(part string) bool { return !strings.Contains(line, part) })
	})
}

// wantHeld runs the decision and checks that #22 waits: exit 0, no close, no
// evidence file, #22 held and named in an error line. It returns the output.
func wantHeld(t *testing.T, bin, dir string, args []string) string {
	t.Helper()
	stdout, stderr, err := runLifecycle(bin, args)
	if err != nil {
		t.Fatalf("%v; want exit 0, a held close fails no run here (stderr: %q)", err, stderr)
	}
	var a rescan.LifecycleActions
	if err := json.Unmarshal([]byte(readFile(t, filepath.Join(dir, "actions.json"))), &a); err != nil {
		t.Fatal(err)
	}
	if len(a.Close) != 0 {
		t.Errorf("closed %+v; want no close without the scanner's answer to the document wanted", a.Close)
	}
	if !slices.ContainsFunc(a.Held, func(h rescan.KeptIssue) bool { return h.Number == 22 }) {
		t.Errorf("#22 (%s) is not in held: %+v", cve, a.Held)
	}
	line := "::error::issue lifecycle: #22 (" + cve + ") held: the control check gave no answer for manifest(s) " + manifest[:19] + "…"
	if !errorLine(stdout, line) {
		t.Errorf("standard output has no line %q\nstdout:\n%s", line, stdout)
	}
	if _, err := os.Stat(filepath.Join(dir, "status", "evidence")); !os.IsNotExist(err) {
		t.Errorf("an evidence directory was written for a held close (stat: %v)", err)
	}
	return stdout
}

// Req 6.78, FR-3 (track fix-line_20261226, slice S8): the command runs twice on
// a rescan. With --control-plan it writes the documents it wants asked to
// --control-dir and decides nothing; scripts/control-check.sh puts the scanner's
// answers beside them; without --control-plan it reads them and decides.
//
// The example, the fixture with the earlier report: #22 (CVE-2026-27145)
// records stdlib v1.26.3 and grafana's manifest sha256:b2ce... holds go1.26.4.
// The scanner reports the finding on v1.26.3 and not on 1.26.4, so #22 closes
// resolved:fixed, its evidence file holding the document asked.
func TestRescanLifecycle_WritesTheDocumentsItWantsAsked(t *testing.T) {
	bin := buildLifecycle(t)
	// bomRefs are the components the planned document asks about, in order.
	bomRefs := func(t *testing.T, control string) []string {
		t.Helper()
		var doc struct {
			Components []struct {
				BOMRef string `json:"bom-ref"`
				PURL   string `json:"purl"`
			} `json:"components"`
		}
		if err := json.Unmarshal([]byte(readFile(t, filepath.Join(control, wantedDocument))), &doc); err != nil {
			t.Fatal(err)
		}
		refs := []string{}
		for _, c := range doc.Components {
			if c.PURL != c.BOMRef {
				t.Errorf("component %q has the package URL %q; want the same", c.BOMRef, c.PURL)
			}
			refs = append(refs, c.BOMRef)
		}
		return refs
	}

	t.Run("1 plan mode writes the document and decides nothing", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		control, stdout := planControl(t, bin, dir, args)
		if got, want := filesUnder(t, control), []string{wantedDocument}; !reflect.DeepEqual(got, want) {
			t.Fatalf("files under --control-dir: got %v, want %v", got, want)
		}
		if got, want := bomRefs(t, control), []string{controlRef, foundRef}; !reflect.DeepEqual(got, want) {
			t.Errorf("the document asks about %v, want %v, the control and the version found", got, want)
		}
		for _, rel := range []string{"actions.json", filepath.Join("status", "evidence")} {
			if _, err := os.Stat(filepath.Join(dir, rel)); !os.IsNotExist(err) {
				t.Errorf("plan mode wrote %s (stat: %v); want nothing decided", rel, err)
			}
		}
		// Nothing is held yet: the question has only just been written.
		if strings.Contains(stdout, "::error::") {
			t.Errorf("plan mode printed an error line:\n%s", stdout)
		}
	})

	// The rescan's plan step passes the decision's flags but the two that name
	// what a decision writes.
	t.Run("2 plan mode needs neither --out nor --evidence-dir", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		for _, name := range []string{"--out", "--evidence-dir"} {
			i := slices.Index(args, name)
			args = slices.Delete(args, i, i+2)
		}
		control, _ := planControl(t, bin, dir, args)
		if got, want := filesUnder(t, control), []string{wantedDocument}; !reflect.DeepEqual(got, want) {
			t.Errorf("files under --control-dir: got %v, want %v", got, want)
		}
	})

	t.Run("3 with the answers the issue closes as fixed", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		control, decide := askedAndAnswered(t, bin, dir, args)
		if stdout, stderr, err := runLifecycle(bin, withRecordOf22(t, dir, decide)); err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		} else if strings.Contains(stdout, "::error::") {
			t.Errorf("an error line beside a full answer:\n%s", stdout)
		}
		var a rescan.LifecycleActions
		if err := json.Unmarshal([]byte(readFile(t, filepath.Join(dir, "actions.json"))), &a); err != nil {
			t.Fatal(err)
		}
		if len(a.Close) != 1 || a.Close[0].Number != 22 || a.Close[0].Label != "resolved:fixed" || len(a.Held) != 0 {
			t.Fatalf("want #22 closed as resolved:fixed and nothing held; got close %+v, held %+v", a.Close, a.Held)
		}
		var e rescan.Evidence
		if err := json.Unmarshal([]byte(readFile(t, filepath.Join(dir, "status", "evidence", "22.json"))), &e); err != nil {
			t.Fatal(err)
		}
		if e.SchemaVersion != 3 {
			t.Errorf("evidence/22.json: schema_version %d, want 3", e.SchemaVersion)
		}
		if e.SBOM == nil || len(e.SBOM.Checks) != 1 {
			t.Fatalf("evidence/22.json: want one entry under sbom.checks; got %+v", e.SBOM)
		}
		check := e.SBOM.Checks[0]
		if check.Manifest != manifest || check.AskedAt != askedAt {
			t.Errorf("the check names manifest %q asked at %q; want %q at %q, the answer's time", check.Manifest, check.AskedAt, manifest, askedAt)
		}
		var written, held any
		if err := json.Unmarshal([]byte(readFile(t, filepath.Join(control, wantedDocument))), &written); err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(check.Document, &held); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(held, written) {
			t.Errorf("the evidence file holds another document than the one asked:\n%s", check.Document)
		}
	})

	// An answer left beside a document would be read as given on the document
	// written now, and a folder left would be asked again.
	t.Run("4 plan mode leaves nothing of an earlier run", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		for _, rel := range []string{"548/" + manifestHex + ".cdx.json", "548/" + manifestHex + ".answer.json", answerName} {
			writeFile(t, filepath.Join(dir, "control", rel), onTheControlAlone)
		}
		control, _ := planControl(t, bin, dir, args)
		if got, want := filesUnder(t, control), []string{wantedDocument}; !reflect.DeepEqual(got, want) {
			t.Errorf("files under --control-dir: got %v, want %v, the documents wanted now alone", got, want)
		}
	})

	t.Run("5 plan mode with nothing to ask leaves an empty directory", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		// The image holds no package #22 records.
		writeFile(t, filepath.Join(dir, "sboms", "sha256-"+manifestHex+".cdx.json"),
			`{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"type":"library","name":"google.golang.org/grpc","version":"v1.83.1","purl":"pkg:golang/google.golang.org/grpc@v1.83.1"}]}`)
		control, _ := planControl(t, bin, dir, args)
		if info, err := os.Stat(control); err != nil || !info.IsDir() {
			t.Fatalf("--control-dir is no directory after plan mode: %v", err)
		}
		if got := filesUnder(t, control); len(got) != 0 {
			t.Errorf("files under --control-dir: got %v, want none", got)
		}
	})
}

// Req 6.78, FR-3 (track fix-line_20261226, slice S8): a close whose document has
// no answer is held, however the answer went missing, and a check that cannot
// count is named in an "::error::control check:" line.
//
// The example: the fixture's #22, asked and answered as in
// TestRescanLifecycle_WritesTheDocumentsItWantsAsked, then one thing under
// --control-dir spoiled. Unspoiled it closes, so each case holds for its own
// reason.
func TestRescanLifecycle_HoldsWithoutAnAnswer(t *testing.T) {
	bin := buildLifecycle(t)
	const scanner = `{"Version":"0.77.0","VulnerabilityDB":{"Version":2,"UpdatedAt":"2026-12-18T01:02:03Z"}}`
	remove := func(t *testing.T, path string) {
		t.Helper()
		if err := os.Remove(path); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range []struct {
		name  string
		spoil func(t *testing.T, control string)
		line  []string // what the "::error::control check:" line holds; nil where the held line says it all
	}{
		{"1 no answer file", func(t *testing.T, control string) {
			remove(t, filepath.Join(control, answerName))
		}, nil},
		{"2 an answer cut off", func(t *testing.T, control string) {
			writeFile(t, filepath.Join(control, answerName), onTheControlAlone[:len(onTheControlAlone)/2])
		}, []string{answerName}},
		{"3 an answer about an image, not about a CycloneDX document", func(t *testing.T, control string) {
			writeFile(t, filepath.Join(control, answerName), strings.Replace(onTheControlAlone, `"cyclonedx"`, `"container_image"`, 1))
		}, []string{answerName}},
		{"4 a document other than the one wanted, its answer beside it", func(t *testing.T, control string) {
			path := filepath.Join(control, wantedDocument)
			writeFile(t, path, strings.ReplaceAll(readFile(t, path), "1.26.4", "1.26.2"))
		}, nil},
		{"5 no scanner.json", func(t *testing.T, control string) {
			remove(t, filepath.Join(control, "scanner.json"))
		}, []string{"scanner.json"}},
		{"6 another database than the run records", func(t *testing.T, control string) {
			writeFile(t, filepath.Join(control, "scanner.json"), strings.Replace(scanner, "2026-12-18T01:02:03Z", "2026-12-17T01:02:03Z", 1))
		}, []string{"2026-12-17T01:02:03Z", "2026-12-18T01:02:03Z"}},
		{"7 another scanner version than the run records", func(t *testing.T, control string) {
			writeFile(t, filepath.Join(control, "scanner.json"), strings.Replace(scanner, "0.77.0", "0.78.0", 1))
		}, []string{"0.78.0", "0.77.0"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			dir, args := lifecycleFixture(t, true, true)
			control, decide := askedAndAnswered(t, bin, dir, args)
			c.spoil(t, control)
			stdout := wantHeld(t, bin, dir, decide)
			if c.line != nil && !errorLine(stdout, "::error::control check:", c.line...) {
				t.Errorf("standard output has no line starting \"::error::control check:\" holding %q\nstdout:\n%s", c.line, stdout)
			}
		})
	}

	t.Run("8 without --control-dir", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		wantHeld(t, bin, dir, args)
	})
}

// Req 6.54, FR-2, FR-3 (track per-digest-lifecycle_20261218, slice 1.5d): the
// command reads the re-attestation record, --reattest-record, and the scan
// reports attested before today, --earlier, so that the lifecycle decides on
// attested evidence end to end. The record is required: closes and reopens
// are decided on attested evidence only, and with no record none is known, so
// the command refuses by name.
//
// The example, TestLifecycle_EarlierAttestedReportCountsWhereItAgrees run
// through the command: grafana@sha256:9f8e..., one platform manifest
// sha256:b2ce..., failed today at "scan report attestation". Its day's scan
// reports nothing, and so does the scan report attested to the manifest on
// 2026-12-15T02:13:36Z, made with a database updated 2026-12-15, after the
// issue was filed on 2026-12-01. The two agree, so #22 (CVE-2026-27145)
// closes, its comment naming when the earlier report was attested. The close
// rests on the scanner's answer too (Req 6.78), given here as the rescan's
// check step leaves it.
func TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := buildLifecycle(t)
	fixture := func(t *testing.T, record bool) (dir string, args []string) {
		t.Helper()
		return lifecycleFixture(t, record, true)
	}
	run := func(args []string) (stderr string, err error) {
		_, stderr, err = runLifecycle(bin, args)
		return stderr, err
	}

	t.Run("1 with the record and the earlier reports the issue closes on the earlier attested report", func(t *testing.T) {
		dir, args := fixture(t, true)
		_, args = askedAndAnswered(t, bin, dir, args)
		if stderr, err := run(withRecordOf22(t, dir, args)); err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		data, err := os.ReadFile(filepath.Join(dir, "actions.json"))
		must(err)
		var a struct {
			Close []struct {
				Number  int    `json:"number"`
				ID      string `json:"id"`
				Comment string `json:"comment"`
			} `json:"close"`
			Kept []struct {
				Number int    `json:"number"`
				Reason string `json:"reason"`
			} `json:"kept"`
		}
		must(json.Unmarshal(data, &a))
		found := false
		for _, c := range a.Close {
			if c.Number != 22 {
				continue
			}
			found = true
			if !strings.Contains(c.Comment, attestedAt) {
				t.Errorf("the close of #22 names the earlier report it counted, attested %s; comment %q", attestedAt, c.Comment)
			}
		}
		if !found {
			t.Errorf("no close for #22 (%s) in actions.json; want it closed on the scan report attested to %s before today, which agrees with the day's scan (close: %+v, kept: %+v)",
				cve, manifest[:19], a.Close, a.Kept)
		}
	})

	t.Run("2 without --reattest-record the command refuses by name", func(t *testing.T) {
		dir, args := fixture(t, false)
		stderr, err := run(args)
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit naming --reattest-record, no record means no attested evidence is known (stderr: %q)", stderr)
		}
		if !strings.Contains(stderr, "--reattest-record") {
			t.Errorf("stderr does not name --reattest-record: %q", stderr)
		}
		if _, err := os.Stat(filepath.Join(dir, "actions.json")); err == nil {
			t.Errorf("actions.json was written; the actions are withheld without the record")
		}
	})
}

// FR-4 (track per-digest-lifecycle_20261218, slice 1.5e2): the run fails
// naming each held action and the manifests it waits on. The re-attestation
// step already fails the run on such a day, naming the failed digests; the
// command names each held action, one line per action on standard output
// starting "::error::issue lifecycle:", so the GitHub log shows each as an
// annotation.
//
// The example, the fixture above without --earlier: the manifest sha256:b2ce...
// failed today at "scan report attestation" and no scan report attested
// before today stands in, so #22 (CVE-2026-27145) is held. The command itself
// exits 0: the run is already red from the re-attestation step.
func TestRescanLifecycle_NamesEachHeldAction(t *testing.T) {
	bin := buildLifecycle(t)
	dir, args := lifecycleFixture(t, true, false)
	stdout, stderr, err := runLifecycle(bin, args)
	if err != nil {
		t.Fatalf("%v; want exit 0, the run is already red from the re-attestation step (stderr: %q)", err, stderr)
	}
	data, err := os.ReadFile(filepath.Join(dir, "actions.json"))
	if err != nil {
		t.Fatal(err)
	}
	var a struct {
		Held []struct {
			Number int    `json:"number"`
			ID     string `json:"id"`
			Reason string `json:"reason"`
		} `json:"held"`
	}
	if err := json.Unmarshal(data, &a); err != nil {
		t.Fatal(err)
	}
	held := false
	for _, h := range a.Held {
		if h.Number == 22 {
			held = true
		}
	}
	if !held {
		t.Fatalf("#22 (%s) is not held in actions.json; want it held, its manifest %s failed at scan report attestation and no earlier attested report stands in (held: %+v)",
			cve, manifest[:19], a.Held)
	}
	const prefix = "::error::issue lifecycle:"
	named := false
	for _, line := range strings.Split(stdout, "\n") {
		if strings.HasPrefix(line, prefix) && strings.Contains(line, "#22") && strings.Contains(line, cve) && strings.Contains(line, manifest[:19]) {
			named = true
		}
	}
	if !named {
		t.Errorf("standard output has no line starting %q naming #22, %s and the manifest %s; want one per held action, so the GitHub log shows it as an annotation (FR-4)\nstdout:\n%s",
			prefix, cve, manifest[:19], stdout)
	}
}

// Req 6.72 (task 26.4): the command writes the whole evidence of each close
// and reopen to a file of its own, and actions.json names the file and its
// checksum instead of repeating the evidence.
//
// The example, on grafana@sha256:9f8e...: #22's finding is in no report and
// #23's is under an exception, so both close; closed #39's is reported again,
// so it reopens; #24's is still reported, so it stays open and only sheds a
// stale label. That gives evidence/22.json, 23.json and 39.json, and none for
// #24. On a day with #24 alone there is no evidence directory at all.
func TestRescanLifecycle_WritesOneEvidenceFilePerCloseAndReopen(t *testing.T) {
	const covered, open, back = "CVE-2026-33818", "CVE-2026-00024", "CVE-2026-56852"
	bin := buildLifecycle(t)
	issue := func(number int, state, id string, labels ...string) map[string]any {
		named := []map[string]string{{"name": "cve"}}
		for _, l := range labels {
			named = append(named, map[string]string{"name": l})
		}
		return map[string]any{"number": number, "state": state, "labels": named, "createdAt": "2026-12-01T00:00:00Z",
			"body": "<!-- rescan-cve: " + id + " -->\n\n| Affected images | " + grafana + ":13.1.5-alpine3.23 |\n"}
	}
	type action struct {
		Number       int             `json:"number"`
		Evidence     json.RawMessage `json:"evidence"`
		EvidenceFile struct {
			Path   string `json:"path"`
			SHA256 string `json:"sha256"`
		} `json:"evidence_file"`
	}
	type actions struct {
		Close   []action `json:"close"`
		Reopen  []action `json:"reopen"`
		Relabel []action `json:"relabel"`
		Kept    []action `json:"kept"`
	}
	numbers := func(as []action) []int {
		out := []int{}
		for _, a := range as {
			out = append(out, a.Number)
		}
		return out
	}
	// run decides on the issues given, every digest attested today, and checks
	// which it closes and reopens; #24 is kept and relabelled each time.
	run := func(t *testing.T, closes, reopens []int, issues ...map[string]any) (evidenceDir string, a actions) {
		t.Helper()
		dir, args := lifecycleFixture(t, true, false)
		list, err := json.Marshal(issues)
		if err != nil {
			t.Fatal(err)
		}
		for rel, content := range map[string]string{
			"issues.json":    string(list),
			"reattest.jsonl": `{"repository":"` + grafana + `","digest":"` + digest + `","retries":0}` + "\n",
			filepath.Join("trivy", work+"__linux-amd64.json"): `{"CreatedAt":"2026-12-18T06:00:00Z","ArtifactName":"` + grafana + "@" + manifest + `","Trivy":{"Version":"0.77.0"},` +
				`"Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[` +
				`{"VulnerabilityID":"` + open + `","PkgName":"stdlib","Severity":"HIGH"},{"VulnerabilityID":"` + back + `","PkgName":"stdlib","Severity":"HIGH"}],` +
				`"ExperimentalModifiedFindings":[{"Type":"vulnerability","Status":"ignored","Source":"triage/accepted-risk/grafana.yaml","Statement":"transfer: waiting on a release",` +
				`"Finding":{"VulnerabilityID":"` + covered + `","PkgName":"stdlib","Severity":"HIGH"}}]}]}`,
		} {
			if err := os.WriteFile(filepath.Join(dir, rel), []byte(content), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		if _, stderr, err := runLifecycle(bin, args); err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		data, err := os.ReadFile(filepath.Join(dir, "actions.json"))
		if err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(data, &a); err != nil {
			t.Fatal(err)
		}
		got := [][]int{numbers(a.Close), numbers(a.Reopen), numbers(a.Relabel), numbers(a.Kept)}
		if want := [][]int{closes, reopens, {24}, {24}}; !reflect.DeepEqual(got, want) {
			t.Fatalf("closed, reopened, relabelled, kept: got %v, want %v", got, want)
		}
		return filepath.Join(dir, "status", "evidence"), a
	}
	kept := issue(24, "OPEN", open, "resolved:fixed")

	t.Run("1 two closes and a reopen beside a kept issue", func(t *testing.T) {
		evidenceDir, a := run(t, []int{22, 23}, []int{39},
			issue(22, "OPEN", cve), issue(23, "OPEN", covered), kept, issue(39, "CLOSED", back, "resolved:fixed"))
		files := []string{}
		entries, err := os.ReadDir(evidenceDir)
		if err != nil {
			t.Errorf("no evidence directory: %v", err)
		}
		for _, e := range entries {
			files = append(files, e.Name())
		}
		if want := []string{"22.json", "23.json", "39.json"}; !reflect.DeepEqual(files, want) {
			t.Errorf("evidence files: got %v, want %v, one per close and reopen", files, want)
		}
		type key struct {
			Issue              int
			ID, Action, Reason string
			Examined           []rescan.ExaminedDigest
		}
		examined := []rescan.ExaminedDigest{{Repository: grafana, Digest: digest, Tags: []string{"13.1.5-alpine3.23"}, Manifests: []string{manifest}}}
		want := map[int]key{
			22: {22, cve, "close", "absent", examined},
			23: {23, covered, "close", "covered", examined},
			39: {39, back, "reopen", "reported", examined},
		}
		for _, act := range append(a.Close, a.Reopen...) {
			if act.Evidence != nil {
				t.Errorf("#%d: actions.json still holds the evidence itself; want only evidence_file", act.Number)
			}
			path := fmt.Sprintf("evidence/%d.json", act.Number)
			if act.EvidenceFile.Path != path {
				t.Errorf("#%d: evidence_file.path is %q, want %q", act.Number, act.EvidenceFile.Path, path)
			}
			data, err := os.ReadFile(filepath.Join(evidenceDir, filepath.Base(path)))
			if err != nil {
				t.Errorf("#%d: %v", act.Number, err)
				continue
			}
			if sum := fmt.Sprintf("%x", sha256.Sum256(data)); act.EvidenceFile.SHA256 != sum {
				t.Errorf("#%d: evidence_file.sha256 is %q, the file's is %q", act.Number, act.EvidenceFile.SHA256, sum)
			}
			var e rescan.Evidence
			if err := json.Unmarshal(data, &e); err != nil {
				t.Errorf("#%d: %s: %v", act.Number, path, err)
				continue
			}
			if got := (key{e.Issue, e.ID, e.Action, e.Reason, e.Examined}); !reflect.DeepEqual(got, want[act.Number]) {
				t.Errorf("#%d: %s\n got %+v\nwant %+v", act.Number, path, got, want[act.Number])
			}
			indented, err := json.MarshalIndent(e, "", "  ")
			if err != nil {
				t.Fatal(err)
			}
			if string(data) != string(indented)+"\n" {
				t.Errorf("#%d: %s is not the evidence as indented JSON with a final newline:\n%s", act.Number, path, data)
			}
			if bytes.Contains(data, []byte("null")) {
				t.Errorf("#%d: %s holds a null; an empty list is a list:\n%s", act.Number, path, data)
			}
		}
	})

	t.Run("2 nothing to close or reopen leaves no evidence directory", func(t *testing.T) {
		evidenceDir, _ := run(t, []int{}, []int{}, kept)
		if _, err := os.Stat(evidenceDir); !os.IsNotExist(err) {
			t.Errorf("%s: got error %v, want it not to exist, so nothing is committed that day", evidenceDir, err)
		}
	})
}

// recordOf22 is the record of the day before the fixture's reports: #22's entry,
// complete and last asked in full then.
const recordOf22 = `{"schema_version":1,"reports_at":"2026-12-17T06:00:00Z","entries":[{"issue":22,"id":"CVE-2026-27145","since":"2026-12-17T06:00:00Z","complete":true,"asked":"2026-12-17T06:00:00Z","versions":[]}]}`

// withRecordOf22 is the deciding run's flags with that record handed over.
func withRecordOf22(t *testing.T, dir string, decide []string) []string {
	t.Helper()
	path := filepath.Join(dir, "ok.json")
	writeFile(t, path, recordOf22)
	return append(slices.Clone(decide), "--seen-previous", path)
}

// Req 6.79: the command reads the record it is handed and writes the day's. The
// fixture's #22 closes resolved:fixed with its answers, unless the record says
// otherwise.
func TestRescanLifecycle_ReadsAndWritesTheRecord(t *testing.T) {
	const (
		reportsAt = "2026-12-18T06:00:00Z"
		heldLine  = "::error::issue lifecycle: #22 (" + cve + ") held: the record of the versions " + cve + " was reported on was not read ("
		heldEnd   = "), so a version no longer listed cannot be told from a fix and the close waits for the next run (Req 6.79)"
		damaged   = "seen-versions.json: schema_version is 2, not 1"
	)
	bin := buildLifecycle(t)
	// fixture is the asked and answered input set, with the file the day's record
	// is to be written to. Its folder is not there: a day without a close or a
	// reopen writes no evidence file that would make it.
	fixture := func(t *testing.T) (dir string, decide []string, out string) {
		t.Helper()
		dir, args := lifecycleFixture(t, true, true)
		_, decide = askedAndAnswered(t, bin, dir, args)
		return dir, decide, filepath.Join(dir, "out", "seen-versions.json")
	}
	run := func(t *testing.T, dir string, args []string) (stdout string, a rescan.LifecycleActions) {
		t.Helper()
		stdout, stderr, err := runLifecycle(bin, args)
		if err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		if err := json.Unmarshal([]byte(readFile(t, filepath.Join(dir, "actions.json"))), &a); err != nil {
			t.Fatal(err)
		}
		return stdout, a
	}
	// written is the record the run wrote, held to its form: what the command
	// reads back, indented by two spaces and ended by one newline.
	written := func(t *testing.T, out string) rescan.SeenRecord {
		t.Helper()
		data := readFile(t, out)
		record, err := rescan.ParseSeenRecord([]byte(data))
		if err != nil {
			t.Fatalf("%v:\n%s", err, data)
		}
		want, err := json.MarshalIndent(record, "", "  ")
		if err != nil {
			t.Fatal(err)
		}
		if data != string(want)+"\n" {
			t.Errorf("record file:\n%q\nwant:\n%q", data, string(want)+"\n")
		}
		return record
	}
	absent := func(t *testing.T, path string) {
		t.Helper()
		if _, err := os.Stat(path); !os.IsNotExist(err) {
			t.Errorf("%s was written (stat: %v)", path, err)
		}
	}
	held := func(t *testing.T, stdout string, a rescan.LifecycleActions, why string) {
		t.Helper()
		if len(a.Close) != 0 || len(a.Held) != 1 || a.Held[0].Number != 22 {
			t.Errorf("want #22 held and nothing closed; got close %+v, held %+v", a.Close, a.Held)
		}
		if line := heldLine + why + heldEnd; !slices.Contains(strings.Split(stdout, "\n"), line) {
			t.Errorf("standard output has no line %q\nstdout:\n%s", line, stdout)
		}
	}

	t.Run("1 a record read, the day's written", func(t *testing.T) {
		dir, decide, out := fixture(t)
		stdout, a := run(t, dir, append(withRecordOf22(t, dir, decide), "--seen-out", out))
		if len(a.Close) != 1 || a.Close[0].Number != 22 || a.Close[0].Label != "resolved:fixed" || len(a.Held) != 0 {
			t.Fatalf("want #22 closed as resolved:fixed and nothing held; got close %+v, held %+v", a.Close, a.Held)
		}
		if strings.Contains(stdout, "::error::") {
			t.Errorf("an error line beside a record that was read:\n%s", stdout)
		}
		want := rescan.SeenRecord{SchemaVersion: 1, ReportsAt: reportsAt, Entries: []rescan.SeenEntry{{
			Issue: 22, ID: cve, Since: "2026-12-17T06:00:00Z", Complete: true, Asked: reportsAt, Versions: []rescan.SeenVersion{},
		}}}
		if got := written(t, out); !reflect.DeepEqual(got, want) {
			t.Errorf("record %+v, want %+v", got, want)
		}
	})

	t.Run("2 no record handed over", func(t *testing.T) {
		dir, decide, out := fixture(t)
		stdout, a := run(t, dir, append(decide, "--seen-out", out))
		held(t, stdout, a, "no --seen-previous was given")
		if errorLine(stdout, "::error::seen versions:") {
			t.Errorf("no file was named, so none is to be put back:\n%s", stdout)
		}
		absent(t, out)
	})

	t.Run("3 a file that is no record is left as it is", func(t *testing.T) {
		dir, decide, out := fixture(t)
		previous := filepath.Join(dir, "seen-versions.json")
		writeFile(t, previous, `{"schema_version":2}`)
		stdout, a := run(t, dir, append(decide, "--seen-previous", previous, "--seen-out", out))
		held(t, stdout, a, damaged)
		const line = "::error::seen versions: " + damaged + "; no close that could read fixed is graded and the file is left as it is until it is put back or removed (Req 6.79)"
		var lines []string
		for _, l := range strings.Split(stdout, "\n") {
			if strings.HasPrefix(l, "::error::seen versions:") {
				lines = append(lines, l)
			}
		}
		if !slices.Equal(lines, []string{line}) {
			t.Errorf("lines %q, want the one %q", lines, line)
		}
		absent(t, out)
	})

	t.Run("4 no record on the status branch is a first run", func(t *testing.T) {
		dir, decide, out := fixture(t)
		stdout, a := run(t, dir, append(decide, "--seen-previous", filepath.Join(dir, "seen-versions.json"), "--seen-out", out))
		const line = "- `stdlib` recorded v1.26.3 when filed; no fix shown: the versions " + cve + " was reported on are on record since 2026-12-18 only and this issue was filed 2026-12-01, so a version reported before and no longer listed would not be seen"
		if len(a.Close) != 1 || a.Close[0].Label != "resolved:absent" || !slices.Contains(strings.Split(a.Close[0].Comment, "\n"), line) {
			t.Errorf("want #22 closed as resolved:absent with the line %q; got %+v", line, a.Close)
		}
		if strings.Contains(stdout, "::error::") {
			t.Errorf("an error line on a first run:\n%s", stdout)
		}
		want := rescan.SeenRecord{SchemaVersion: 1, ReportsAt: reportsAt, Entries: []rescan.SeenEntry{{
			Issue: 22, ID: cve, Since: reportsAt, Versions: []rescan.SeenVersion{},
		}}}
		if got := written(t, out); !reflect.DeepEqual(got, want) {
			t.Errorf("record %+v, want %+v", got, want)
		}
	})

	t.Run("5 plan mode reads and writes no record", func(t *testing.T) {
		dir, args := lifecycleFixture(t, true, true)
		previous := filepath.Join(dir, "seen-versions.json")
		writeFile(t, previous, `{"schema_version":2}`)
		out := filepath.Join(dir, "seen-out.json")
		control, stdout := planControl(t, bin, dir, append(args, "--seen-previous", previous, "--seen-out", out))
		if got, want := filesUnder(t, control), []string{wantedDocument}; !reflect.DeepEqual(got, want) {
			t.Errorf("files under --control-dir: got %v, want %v", got, want)
		}
		if strings.Contains(stdout, "::error::") {
			t.Errorf("plan mode printed an error line:\n%s", stdout)
		}
		absent(t, out)
	})
}
