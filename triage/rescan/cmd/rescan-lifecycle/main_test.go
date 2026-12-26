package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline-copy/triage/rescan"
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
		`{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"name":"stdlib","version":"v1.26.4","purl":"pkg:golang/stdlib@v1.26.4"}]}`)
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
// closes, its comment naming when the earlier report was attested.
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
		if stderr, err := run(args); err != nil {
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
