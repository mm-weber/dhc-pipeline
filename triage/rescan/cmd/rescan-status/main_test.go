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

// F71, Req 6.63 (PR C item 18, follow-up of slice 19): a digest whose
// re-attestation failed today has its document NOT read. scripts/compile-vex.sh
// writes the document in place, so a compile that dies mid-write leaves a
// truncated file in <reattest>/<name>__<12 hex>/out/, and the record's line
// for that digest says failed:"compile". Given --reattest-record, that file
// does not stop the status: the status is built, the digest reads "not
// re-attested today" with the failed step, and a finding only it carries
// keeps its last known clocks (the previous row). A healthy digest's
// document that does not parse still ends the run naming that file, and so
// does any document when no record is given: a clock read from half the
// evidence would be wrong by construction.
//
// The example: valkey@sha256:1a2b... failed with "compile", its
// out/valkey.openvex.json is cut off after the statements' opening bracket;
// grafana@sha256:9f8e... re-attested and healthy. The valkey HIGH
// CVE-2026-31001, first seen 2026-11-02 and decided (affected) 2026-11-05 in
// the previous status, keeps both dates on 2026-12-05.
func TestRescanStatus_AFailedDigestsDocumentIsNotRead(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	tmp := t.TempDir()
	bin := filepath.Join(tmp, "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	const (
		grafana       = "ghcr.io/mm-weber/dhc/grafana"
		valkey        = "ghcr.io/mm-weber/dhc/valkey"
		grafanaDigest = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		grafanaAMD64  = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		valkeyDigest  = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"
		valkeyAMD64   = "sha256:5beeedeb1e23ebdbdf003f129a737fec7788d736967d8fc3c88f8110479307df"
		grafanaWork   = "grafana__9f8ebabb37c6"
		valkeyWork    = "valkey__1a2b763ad062"
		kept          = "CVE-2026-31001"

		healthyDoc   = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-05T06:05:00Z","version":1,"statements":[]}`
		truncatedDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","statements":[`
	)

	// fixture writes the smallest input set the command takes, with the two
	// documents given, and returns the flags; record false leaves out
	// --reattest-record.
	fixture := func(t *testing.T, grafanaDoc, valkeyDoc string, record bool) (dir string, args []string) {
		t.Helper()
		dir = t.TempDir()
		write := func(rel, content string) {
			t.Helper()
			p := filepath.Join(dir, rel)
			must(os.MkdirAll(filepath.Dir(p), 0o755))
			must(os.WriteFile(p, []byte(content), 0o644))
		}
		write("enumeration.tsv",
			grafana+"\t13.1.5-alpine3.23\t"+grafanaDigest+"\tlinux/amd64\t"+grafanaAMD64+"\tsupported\n"+
				valkey+"\t9-alpine3.23\t"+valkeyDigest+"\tlinux/amd64\t"+valkeyAMD64+"\tsupported\n")
		write(filepath.Join("reattest", grafanaWork, "out", "grafana.openvex.json"), grafanaDoc)
		write(filepath.Join("reattest", valkeyWork, "out", "valkey.openvex.json"), valkeyDoc)
		write(filepath.Join("trivy", grafanaWork+"__linux-amd64.json"),
			`{"CreatedAt":"2026-12-05T06:00:00Z","ArtifactName":"`+grafana+"@"+grafanaAMD64+`","Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}`)
		write(filepath.Join("trivy", valkeyWork+"__linux-amd64.json"),
			`{"CreatedAt":"2026-12-05T06:10:00Z","ArtifactName":"`+valkey+"@"+valkeyAMD64+`","Results":[{"Target":"usr/local/bin/valkey-server",`+
				`"Vulnerabilities":[{"VulnerabilityID":"`+kept+`","PkgName":"stdlib","Severity":"HIGH"}]}]}`)
		write("reattest.jsonl",
			`{"repository":"`+grafana+`","digest":"`+grafanaDigest+`","status":"supported","tags":["13.1.5-alpine3.23"],"manifests":["`+grafanaAMD64+`"],"reports_attested":1,"previous_documents":1,"retries":0,"differs":true,"reattested":true,"dry_run":false}`+"\n"+
				`{"repository":"`+valkey+`","digest":"`+valkeyDigest+`","failed":"compile","retries":0}`+"\n")
		write("previous.json", `{"schema_version":1,"generated_at":"2026-12-04T07:00:00Z",`+
			`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[],`+
			`"findings":[{"repository":"`+valkey+`","id":"`+kept+`","severity":"HIGH","kev":false,"digests":["`+valkeyDigest+`"],`+
			`"status":"decided","decision":"affected","first_seen":"2026-11-02T00:00:00Z","decided":"2026-11-05T00:00:00Z"}],`+
			`"aggregates":{"findings":1,"undecided":0,"over_ceiling":0,"decided":1,"fixed":0}}`)
		args = []string{
			"--enumeration", filepath.Join(dir, "enumeration.tsv"),
			"--reattest", filepath.Join(dir, "reattest"),
			"--reports", filepath.Join(dir, "trivy"),
			"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
			"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
			"--previous", filepath.Join(dir, "previous.json"), "--today", "2026-12-05",
			"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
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
	// refused wants a non-zero exit whose stderr names the document, and no
	// metrics.json: the day's status is withheld.
	refused := func(t *testing.T, dir string, args []string, doc string) {
		t.Helper()
		stderr, err := run(args)
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit naming %s (stderr: %q)", doc, stderr)
		}
		if !strings.Contains(stderr, doc) {
			t.Errorf("stderr does not name the document that does not parse, %s: %q", doc, stderr)
		}
		if _, err := os.Stat(filepath.Join(dir, "metrics.json")); err == nil {
			t.Errorf("metrics.json was written; the status is withheld when %s does not parse", doc)
		}
	}

	t.Run("a the failed digest's truncated document does not stop the status", func(t *testing.T) {
		dir, args := fixture(t, healthyDoc, truncatedDoc, true)
		if stderr, err := run(args); err != nil {
			t.Fatalf("%v; want exit 0, valkey@%s failed with compile and its document is not read (stderr: %q)", err, valkeyDigest, stderr)
		}
		data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
		must(err)
		var s struct {
			Repositories []struct {
				Repository string `json:"repository"`
				Digests    []struct {
					Digest            string `json:"digest"`
					Document          bool   `json:"document"`
					Attestation       string `json:"attestation"`
					AttestationFailed string `json:"attestation_failed"`
				} `json:"digests"`
			} `json:"repositories"`
			Findings []struct {
				Repository string `json:"repository"`
				ID         string `json:"id"`
				Status     string `json:"status"`
				Decision   string `json:"decision"`
				FirstSeen  string `json:"first_seen"`
				Decided    string `json:"decided"`
				Fixed      string `json:"fixed"`
			} `json:"findings"`
		}
		must(json.Unmarshal(data, &s))
		attestation := map[string][2]string{}
		document := map[string]bool{}
		for _, r := range s.Repositories {
			for _, d := range r.Digests {
				attestation[r.Repository+"@"+d.Digest] = [2]string{d.Attestation, d.AttestationFailed}
				document[r.Repository+"@"+d.Digest] = d.Document
			}
		}
		if got, want := attestation[valkey+"@"+valkeyDigest], [2]string{"not re-attested today", "compile"}; got != want {
			t.Errorf("valkey@%s: attestation, attestation_failed %q; want %q", valkeyDigest, got, want)
		}
		if got, want := attestation[grafana+"@"+grafanaDigest], [2]string{"attested", ""}; got != want {
			t.Errorf("grafana@%s: attestation, attestation_failed %q; want %q", grafanaDigest, got, want)
		}
		// No document was read for the failed digest that day; the healthy one's was.
		if document[valkey+"@"+valkeyDigest] {
			t.Errorf("valkey@%s publishes \"document\": true; want false, its document is not read the day its re-attestation failed", valkeyDigest)
		}
		if !document[grafana+"@"+grafanaDigest] {
			t.Errorf("grafana@%s publishes \"document\": false; want true, its document was read today", grafanaDigest)
		}
		found := false
		for _, f := range s.Findings {
			if f.Repository != valkey || f.ID != kept {
				continue
			}
			found = true
			if f.Status != "decided" || f.Decision != "affected" || f.FirstSeen != "2026-11-02T00:00:00Z" || f.Decided != "2026-11-05T00:00:00Z" || f.Fixed != "" {
				t.Errorf("%s on the failed valkey digest keeps its previous row (decided, affected, first seen 2026-11-02, decided 2026-11-05); got %+v", kept, f)
			}
		}
		if !found {
			t.Errorf("no valkey row for %s in metrics.json; want the previous row kept", kept)
		}
		if body, err := os.ReadFile(filepath.Join(dir, "issue.md")); err != nil || len(body) == 0 {
			t.Errorf("the issue body is written: %v, %d bytes", err, len(body))
		}
	})

	t.Run("b a healthy digest's truncated document still ends the run, naming the file", func(t *testing.T) {
		dir, args := fixture(t, truncatedDoc, healthyDoc, true)
		refused(t, dir, args, filepath.Join(dir, "reattest", grafanaWork, "out", "grafana.openvex.json"))
	})

	t.Run("c without --reattest-record a truncated document ends the run, naming the file", func(t *testing.T) {
		dir, args := fixture(t, healthyDoc, truncatedDoc, false)
		refused(t, dir, args, filepath.Join(dir, "reattest", valkeyWork, "out", "valkey.openvex.json"))
	})

	// F69, Req 6.64 (review of PR C): an enumerated digest with no line in
	// --reattest-record ends the run naming it, and no status is written: a
	// missing line is not a guess. Both documents parse, so only the record
	// can stop the run; the record holds grafana's line and not valkey's.
	t.Run("d an enumerated digest with no line in the record ends the run, naming it", func(t *testing.T) {
		dir, args := fixture(t, healthyDoc, healthyDoc, true)
		record := filepath.Join(dir, "reattest.jsonl")
		data, err := os.ReadFile(record)
		must(err)
		must(os.WriteFile(record, []byte(strings.SplitAfter(string(data), "\n")[0]), 0o644))
		stderr, err := run(args)
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit naming %s@%s, which has no line in the record (stderr: %q)", valkey, valkeyDigest, stderr)
		}
		if !strings.Contains(stderr, valkey+"@"+valkeyDigest) {
			t.Errorf("stderr does not name the digest without a line, %s@%s: %q", valkey, valkeyDigest, stderr)
		}
		for _, out := range []string{"metrics.json", "issue.md"} {
			if _, err := os.Stat(filepath.Join(dir, out)); err == nil {
				t.Errorf("%s was written; the status is withheld when a digest has no line in the record", out)
			}
		}
	})
}
