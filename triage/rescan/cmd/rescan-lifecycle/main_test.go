package main

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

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
	tmp := t.TempDir()
	bin := filepath.Join(tmp, "rescan-lifecycle")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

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

	// fixture writes the smallest input set the command takes and returns the
	// flags; record false leaves out --reattest-record.
	fixture := func(t *testing.T, record bool) (dir string, args []string) {
		t.Helper()
		dir = t.TempDir()
		write := func(rel, content string) {
			t.Helper()
			p := filepath.Join(dir, rel)
			must(os.MkdirAll(filepath.Dir(p), 0o755))
			must(os.WriteFile(p, []byte(content), 0o644))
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
		must(err)
		write("issues.json", string(issues))
		write("trivy-version.json", `{"Version":"0.77.0","VulnerabilityDB":{"Version":2,"UpdatedAt":"2026-12-18T01:02:03Z"}}`)
		must(os.MkdirAll(filepath.Join(dir, "vex"), 0o755))
		write("reattest.jsonl", `{"repository":"`+grafana+`","digest":"`+digest+`","failed":"scan report attestation","retries":0}`+"\n")
		write(filepath.Join("earlier", "sha256-"+manifestHex+".vuln.json"),
			`{"scanner":{"uri":"pkg:github/aquasecurity/trivy@0.77.0","version":"0.77.0",`+
				`"db":{"uri":"ghcr.io/aquasecurity/trivy-db:2","version":"`+dbUpdated+`"},`+
				`"result":{"SchemaVersion":2,"CreatedAt":"2026-12-15T02:05:34Z","ArtifactName":"`+grafana+"@"+manifest+`",`+
				`"Trivy":{"Version":"0.77.0"},"Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}},`+
				`"metadata":{"scanStartedOn":"`+attestedAt+`","scanFinishedOn":"`+attestedAt+`"}}`)
		args = []string{
			"--enumeration", filepath.Join(dir, "enumeration.tsv"),
			"--reports", filepath.Join(dir, "trivy"),
			"--sboms", filepath.Join(dir, "sboms"),
			"--issues", filepath.Join(dir, "issues.json"),
			"--scanner", filepath.Join(dir, "trivy-version.json"),
			"--vex-dir", filepath.Join(dir, "vex"),
			"--aperture", "CRITICAL,HIGH",
			"--earlier", filepath.Join(dir, "earlier"),
			"--out", filepath.Join(dir, "actions.json"),
		}
		if record {
			args = append(args, "--reattest-record", filepath.Join(dir, "reattest.jsonl"))
		}
		return dir, args
	}
	run := func(args []string) (stderr string, err error) {
		cmd := exec.Command(bin, args...)
		var so, se bytes.Buffer
		cmd.Stdout, cmd.Stderr = &so, &se
		err = cmd.Run()
		return se.String(), err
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
