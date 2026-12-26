package main

import (
	"bytes"
	"encoding/json"
	"html"
	"maps"
	"net/url"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline-copy/triage/rescan"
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
		grafana       = "ghcr.io/mm-weber/dhc-copy/grafana"
		valkey        = "ghcr.io/mm-weber/dhc-copy/valkey"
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
			"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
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

// F69, Req 6.64 (PR D item 23): a skip line of the re-attestation record
// reaches the status builder. scripts/reattest.sh skips a digest one of whose
// platform reports is missing, and its skip line carries what the registry
// showed on the digest's .att tag. Given that record, the command builds the
// status, the digest reads "attested earlier, not re-checked today", and a
// finding its remaining report carries keeps its previous row, decision and
// dates alike: no document of the digest is read that day.
//
// The example: grafana@sha256:9f8e..., built for linux/amd64 and
// linux/arm64, has today's amd64 report only; its skip line carries
// openvex_before.index.openvex 1. The HIGH CVE-2026-32001 in the amd64
// report, first seen 2026-11-02 and decided not_affected 2026-11-05 in the
// previous status, keeps both dates on 2026-12-06.
func TestRescanStatus_ASkippedDigestKeepsItsRows(t *testing.T) {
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
		grafana = "ghcr.io/mm-weber/dhc-copy/grafana"
		digest  = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		amd64   = "sha256:e5bab32e4d4bdfed5fb310e9f5944c5199c093a33163cc67d1d4b13cc0134d76"
		arm64   = "sha256:b38448ee2ee515828df30ef26f1401a6ce78bd7cb01cef74b862fb5074c1b715"
		work    = "grafana__9f8ebabb37c6"
		kept    = "CVE-2026-32001"
	)
	dir := t.TempDir()
	write := func(rel, content string) {
		t.Helper()
		p := filepath.Join(dir, rel)
		must(os.MkdirAll(filepath.Dir(p), 0o755))
		must(os.WriteFile(p, []byte(content), 0o644))
	}
	write("enumeration.tsv",
		grafana+"\t13.1.2-alpine3.23\t"+digest+"\tlinux/amd64\t"+amd64+"\tsupported\n"+
			grafana+"\t13.1.2-alpine3.23\t"+digest+"\tlinux/arm64\t"+arm64+"\tsupported\n")
	// today's amd64 report only: the arm64 scan failed
	write(filepath.Join("trivy", work+"__linux-amd64.json"),
		`{"CreatedAt":"2026-12-06T06:00:00Z","ArtifactName":"`+grafana+"@"+amd64+`","Results":[{"Target":"usr/share/grafana/bin/grafana",`+
			`"Vulnerabilities":[{"VulnerabilityID":"`+kept+`","PkgName":"stdlib","Severity":"HIGH"}]}]}`)
	// the skip line, as scripts/reattest.sh writes it; no work directory
	// holds a document for the skipped digest
	write("reattest.jsonl",
		`{"repository":"`+grafana+`","digest":"`+digest+`","skipped":"missing report: `+arm64+` (linux/arm64)",`+
			`"openvex_before":{"index":{"openvex":1,"rekor":[512345678]}}}`+"\n")
	write("previous.json", `{"schema_version":1,"generated_at":"2026-12-05T07:00:00Z",`+
		`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[],`+
		`"findings":[{"repository":"`+grafana+`","id":"`+kept+`","severity":"HIGH","kev":false,"digests":["`+digest+`"],`+
		`"status":"decided","decision":"not_affected","first_seen":"2026-11-02T00:00:00Z","decided":"2026-11-05T00:00:00Z"}],`+
		`"aggregates":{"findings":1,"undecided":0,"over_ceiling":0,"decided":1,"fixed":0}}`)
	args := []string{
		"--enumeration", filepath.Join(dir, "enumeration.tsv"),
		"--reattest", filepath.Join(dir, "reattest"),
		"--reports", filepath.Join(dir, "trivy"),
		"--reattest-record", filepath.Join(dir, "reattest.jsonl"),
		"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
		"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
		"--previous", filepath.Join(dir, "previous.json"), "--today", "2026-12-06",
		"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
		"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
	}
	cmd := exec.Command(bin, args...)
	var se bytes.Buffer
	cmd.Stderr = &se
	if err := cmd.Run(); err != nil {
		t.Fatalf("%v; want exit 0, %s@%s was skipped and the status is still built (stderr: %q)", err, grafana, digest, se.String())
	}

	data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
	must(err)
	var s struct {
		Repositories []struct {
			Repository string `json:"repository"`
			Digests    []struct {
				Digest            string `json:"digest"`
				Attestation       string `json:"attestation"`
				AttestationFailed string `json:"attestation_failed"`
			} `json:"digests"`
		} `json:"repositories"`
		Findings []struct {
			Repository  string `json:"repository"`
			ID          string `json:"id"`
			Status      string `json:"status"`
			Decision    string `json:"decision"`
			FirstSeen   string `json:"first_seen"`
			Decided     string `json:"decided"`
			Fixed       string `json:"fixed"`
			Attestation string `json:"attestation"`
		} `json:"findings"`
	}
	must(json.Unmarshal(data, &s))
	attestation := map[string][2]string{}
	for _, r := range s.Repositories {
		for _, d := range r.Digests {
			attestation[r.Repository+"@"+d.Digest] = [2]string{d.Attestation, d.AttestationFailed}
		}
	}
	if got, want := attestation[grafana+"@"+digest], [2]string{"attested earlier, not re-checked today", ""}; got != want {
		t.Errorf("grafana@%s: attestation, attestation_failed %q; want %q", digest, got, want)
	}
	found := false
	for _, f := range s.Findings {
		if f.Repository != grafana || f.ID != kept {
			continue
		}
		found = true
		if f.Status != "decided" || f.Decision != "not_affected" || f.FirstSeen != "2026-11-02T00:00:00Z" || f.Decided != "2026-11-05T00:00:00Z" ||
			f.Fixed != "" || f.Attestation != "" {
			t.Errorf("%s on the skipped grafana digest keeps its previous row (decided, not_affected, first seen 2026-11-02, decided 2026-11-05, no mark); got %+v", kept, f)
		}
	}
	if !found {
		t.Errorf("no grafana row for %s in metrics.json; want the previous row kept", kept)
	}
}

// F69, Req 6.64 (review of PR D, finding 4): a digest whose line in the
// re-attestation record is a skip line has its document NOT read, as a
// failed digest's is not (TestRescanStatus_AFailedDigestsDocumentIsNotRead):
// no document of a digest not scanned completely is read that day. A
// document left cut off in its <reattest>/<name>__<12 hex>/out/ does not
// stop the status: the status is built, the digest reads its skip word with
// no failed step and publishes "document": false, and a finding its
// remaining report carries keeps its previous row. One case per skip word,
// by the registry's count on the digest's .att tag: 1, 0 and -1. A healthy
// digest's document that does not parse still ends the run naming the file
// (subtest b of TestRescanStatus_AFailedDigestsDocumentIsNotRead).
//
// The example: grafana@sha256:9f8e..., built for linux/amd64 and
// linux/arm64, has today's amd64 report only and a skip line; its
// out/grafana.openvex.json is cut off after the statements' opening
// bracket. The HIGH CVE-2026-32001 in the amd64 report, first seen
// 2026-11-02 and decided not_affected 2026-11-05 in the previous status,
// keeps both dates on 2026-12-06.
func TestRescanStatus_ASkippedDigestsDocumentIsNotRead(t *testing.T) {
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
		grafana = "ghcr.io/mm-weber/dhc-copy/grafana"
		digest  = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		amd64   = "sha256:e5bab32e4d4bdfed5fb310e9f5944c5199c093a33163cc67d1d4b13cc0134d76"
		arm64   = "sha256:b38448ee2ee515828df30ef26f1401a6ce78bd7cb01cef74b862fb5074c1b715"
		work    = "grafana__9f8ebabb37c6"
		kept    = "CVE-2026-32001"

		truncatedDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","statements":[`
	)

	for _, c := range []struct {
		openvex string // openvex_before.index.openvex on the skip line
		word    string // the digest's attestation in metrics.json
	}{
		{"1", "attested earlier, not re-checked today"},
		{"0", "not attested"},
		{"-1", "not re-checked, attestation unknown"},
	} {
		t.Run(c.word, func(t *testing.T) {
			dir := t.TempDir()
			write := func(rel, content string) {
				t.Helper()
				p := filepath.Join(dir, rel)
				must(os.MkdirAll(filepath.Dir(p), 0o755))
				must(os.WriteFile(p, []byte(content), 0o644))
			}
			write("enumeration.tsv",
				grafana+"\t13.1.2-alpine3.23\t"+digest+"\tlinux/amd64\t"+amd64+"\tsupported\n"+
					grafana+"\t13.1.2-alpine3.23\t"+digest+"\tlinux/arm64\t"+arm64+"\tsupported\n")
			// today's amd64 report only: the arm64 scan failed
			write(filepath.Join("trivy", work+"__linux-amd64.json"),
				`{"CreatedAt":"2026-12-06T06:00:00Z","ArtifactName":"`+grafana+"@"+amd64+`","Results":[{"Target":"usr/share/grafana/bin/grafana",`+
					`"Vulnerabilities":[{"VulnerabilityID":"`+kept+`","PkgName":"stdlib","Severity":"HIGH"}]}]}`)
			// a document left cut off in the skipped digest's work directory
			write(filepath.Join("reattest", work, "out", "grafana.openvex.json"), truncatedDoc)
			// the skip line, as scripts/reattest.sh writes it
			write("reattest.jsonl",
				`{"repository":"`+grafana+`","digest":"`+digest+`","skipped":"missing report: `+arm64+` (linux/arm64)",`+
					`"openvex_before":{"index":{"openvex":`+c.openvex+`,"rekor":[]}}}`+"\n")
			write("previous.json", `{"schema_version":1,"generated_at":"2026-12-05T07:00:00Z",`+
				`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[],`+
				`"findings":[{"repository":"`+grafana+`","id":"`+kept+`","severity":"HIGH","kev":false,"digests":["`+digest+`"],`+
				`"status":"decided","decision":"not_affected","first_seen":"2026-11-02T00:00:00Z","decided":"2026-11-05T00:00:00Z"}],`+
				`"aggregates":{"findings":1,"undecided":0,"over_ceiling":0,"decided":1,"fixed":0}}`)
			args := []string{
				"--enumeration", filepath.Join(dir, "enumeration.tsv"),
				"--reattest", filepath.Join(dir, "reattest"),
				"--reports", filepath.Join(dir, "trivy"),
				"--reattest-record", filepath.Join(dir, "reattest.jsonl"),
				"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
				"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
				"--previous", filepath.Join(dir, "previous.json"), "--today", "2026-12-06",
				"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
				"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
			}
			cmd := exec.Command(bin, args...)
			var se bytes.Buffer
			cmd.Stderr = &se
			if err := cmd.Run(); err != nil {
				t.Fatalf("%v; want exit 0, %s@%s was skipped and its document is not read (stderr: %q)", err, grafana, digest, se.String())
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
					Repository  string `json:"repository"`
					ID          string `json:"id"`
					Status      string `json:"status"`
					Decision    string `json:"decision"`
					FirstSeen   string `json:"first_seen"`
					Decided     string `json:"decided"`
					Fixed       string `json:"fixed"`
					Attestation string `json:"attestation"`
				} `json:"findings"`
			}
			must(json.Unmarshal(data, &s))
			seen := false
			for _, r := range s.Repositories {
				for _, d := range r.Digests {
					if r.Repository != grafana || d.Digest != digest {
						continue
					}
					seen = true
					if got, want := [2]string{d.Attestation, d.AttestationFailed}, [2]string{c.word, ""}; got != want {
						t.Errorf("grafana@%s: attestation, attestation_failed %q; want %q", digest, got, want)
					}
					if d.Document {
						t.Errorf("grafana@%s publishes \"document\": true; want false, no document of a skipped digest is read that day", digest)
					}
				}
			}
			if !seen {
				t.Errorf("no digest grafana@%s in metrics.json", digest)
			}
			found := false
			for _, f := range s.Findings {
				if f.Repository != grafana || f.ID != kept {
					continue
				}
				found = true
				if f.Status != "decided" || f.Decision != "not_affected" || f.FirstSeen != "2026-11-02T00:00:00Z" || f.Decided != "2026-11-05T00:00:00Z" ||
					f.Fixed != "" || f.Attestation != "" {
					t.Errorf("%s on the skipped grafana digest keeps its previous row (decided, not_affected, first seen 2026-11-02, decided 2026-11-05, no mark); got %+v", kept, f)
				}
			}
			if !found {
				t.Errorf("no grafana row for %s in metrics.json; want the previous row kept", kept)
			}
		})
	}
}

// Req 6.68 (PR G item 41, first half): the command takes --removed <file>,
// the repositories the policy file's removed list names that no definition
// publishes to, one a line, as scripts/definition-lib.sh's
// removed_unpublished prints them (an empty file: none), and hands them to
// BuildStatus as StatusInputs.Removed. A row of such a repository that is not
// fixed then reads removed in metrics.json, counts in none of the aggregates,
// and the issue body does not name it. The same run with an empty file shows the row as before:
// undecided and counted.
//
// The example: on 2026-12-06 the previous status shows drill-app's
// CVE-2025-30204 (HIGH, golang-jwt) undecided since 2026-10-18; the
// enumeration has no digest of drill-app, only grafana's. With --removed
// naming a file whose one line is ghcr.io/mm-weber/dhc-copy/drill-app the row
// reads removed, the status counts 0 findings and 0 undecided, and the issue
// body does not name it (Req 6.66, 6.68). With --removed naming an empty file
// the row reads undecided, 49 days old, the status counts 1 and the body
// lists it.
func TestRescanStatus_TheRemovedListIsHandedToTheStatus(t *testing.T) {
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
		grafana       = "ghcr.io/mm-weber/dhc-copy/grafana"
		drill         = "ghcr.io/mm-weber/dhc-copy/drill-app" // on the removed list, no definition publishes to it
		grafanaDigest = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		grafanaAMD64  = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		drillIdx      = "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a"
		grafanaWork   = "grafana__9f8ebabb37c6"
		jwtOpen       = "CVE-2025-30204" // drill-app, HIGH, undecided since 2026-10-18
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"

		healthyDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-06T06:05:00Z","version":1,"statements":[]}`
	)

	type finding struct {
		Repository string `json:"repository"`
		ID         string `json:"id"`
		Package    string `json:"package"`
		Severity   string `json:"severity"`
		Status     string `json:"status"`
		FirstSeen  string `json:"first_seen"`
		Decided    string `json:"decided"`
		Fixed      string `json:"fixed"`
		AgeDays    *int   `json:"age_days"`
	}
	type aggregates struct {
		Findings            int  `json:"findings"`
		Undecided           int  `json:"undecided"`
		OverCeiling         int  `json:"over_ceiling"`
		Decided             int  `json:"decided"`
		Fixed               int  `json:"fixed"`
		OldestUndecidedDays *int `json:"oldest_undecided_days"`
	}
	days := func(p *int) string {
		if p == nil {
			return "none"
		}
		return strconv.Itoa(*p)
	}
	// statusOf runs the command with --removed naming a file of the given
	// content and returns drill-app's row, the aggregates and the body.
	statusOf := func(t *testing.T, removed string) (row *finding, ag aggregates, body string) {
		t.Helper()
		dir := t.TempDir()
		write := func(rel, content string) {
			t.Helper()
			p := filepath.Join(dir, rel)
			must(os.MkdirAll(filepath.Dir(p), 0o755))
			must(os.WriteFile(p, []byte(content), 0o644))
		}
		// grafana alone is enumerated: nothing scans drill-app
		write("enumeration.tsv", grafana+"\t13.1.5-alpine3.23\t"+grafanaDigest+"\tlinux/amd64\t"+grafanaAMD64+"\tsupported\n")
		write(filepath.Join("reattest", grafanaWork, "out", "grafana.openvex.json"), healthyDoc)
		write(filepath.Join("trivy", grafanaWork+"__linux-amd64.json"),
			`{"CreatedAt":"2026-12-06T06:00:00Z","ArtifactName":"`+grafana+"@"+grafanaAMD64+`","Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}`)
		write("previous.json", `{"schema_version":1,"generated_at":"2026-12-05T07:00:00Z",`+
			`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[],`+
			`"findings":[{"repository":"`+drill+`","id":"`+jwtOpen+`","package":"`+jwt+`","severity":"HIGH","kev":false,"digests":["`+drillIdx+`"],`+
			`"status":"undecided","first_seen":"2026-10-18T00:00:00Z","age_days":48,"ceiling_days":90,"over_ceiling":false}],`+
			`"aggregates":{"findings":1,"undecided":1,"over_ceiling":0,"decided":0,"fixed":0,"oldest_undecided_days":48}}`)
		// as scripts/definition-lib.sh's removed_unpublished prints it
		write("removed.txt", removed)
		args := []string{
			"--enumeration", filepath.Join(dir, "enumeration.tsv"),
			"--reattest", filepath.Join(dir, "reattest"),
			"--reports", filepath.Join(dir, "trivy"),
			"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
			"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
			"--previous", filepath.Join(dir, "previous.json"), "--today", "2026-12-06",
			"--removed", filepath.Join(dir, "removed.txt"),
			"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
			"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
		}
		cmd := exec.Command(bin, args...)
		var se bytes.Buffer
		cmd.Stderr = &se
		if err := cmd.Run(); err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, se.String())
		}
		data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
		must(err)
		var s struct {
			Findings   []finding  `json:"findings"`
			Aggregates aggregates `json:"aggregates"`
		}
		must(json.Unmarshal(data, &s))
		for i, f := range s.Findings {
			if f.Repository == drill && f.ID == jwtOpen {
				row = &s.Findings[i]
			}
		}
		if row == nil {
			t.Fatalf("no drill-app row for %s in metrics.json; want the previous row carried; got %+v", jwtOpen, s.Findings)
		}
		b, err := os.ReadFile(filepath.Join(dir, "issue.md"))
		must(err)
		return row, s.Aggregates, string(b)
	}

	t.Run("a a repository the file names reads removed and leaves the numbers", func(t *testing.T) {
		row, ag, body := statusOf(t, drill+"\n")
		if row.Status != "removed" || row.Severity != "HIGH" || row.Package != jwt || row.FirstSeen != "2026-10-18T00:00:00Z" ||
			row.Decided != "" || row.Fixed != "" || row.AgeDays != nil {
			t.Errorf("drill-app's %s reads removed, HIGH, first seen 2026-10-18 as published, no decision, no fix date, no age; got %+v, age %s", jwtOpen, *row, days(row.AgeDays))
		}
		if ag.Findings != 0 || ag.Undecided != 0 || ag.OverCeiling != 0 || ag.Decided != 0 || ag.Fixed != 0 || ag.OldestUndecidedDays != nil {
			t.Errorf("counts: drill-app's removed row counts nowhere, 0 findings, 0 undecided, no oldest undecided; got %+v, oldest %s", ag, days(ag.OldestUndecidedDays))
		}
		if strings.Contains(body, jwtOpen) {
			t.Errorf("the issue body names %s, a removed repository's finding; got:\n%s", jwtOpen, body)
		}
	})

	t.Run("b an empty file names none and the row reads undecided as before", func(t *testing.T) {
		row, ag, body := statusOf(t, "")
		if row.Status != "undecided" || row.FirstSeen != "2026-10-18T00:00:00Z" || row.AgeDays == nil || *row.AgeDays != 49 {
			t.Errorf("without a removed repository drill-app's %s reads undecided, first seen 2026-10-18, 49 days old; got %+v, age %s", jwtOpen, *row, days(row.AgeDays))
		}
		if ag.Findings != 1 || ag.Undecided != 1 || ag.OverCeiling != 0 {
			t.Errorf("counts: drill-app's undecided row counts, 1 finding, 1 undecided, 0 over ceiling; got %+v", ag)
		}
		if !strings.Contains(body, jwtOpen) {
			t.Errorf("the issue body does not list %s, undecided; got:\n%s", jwtOpen, body)
		}
	})
}

// Req 6.68 (PR G item 41, slice 169): --removed naming a file the command
// cannot read ends the run, as every other input does. The line on stderr
// names the input, "removed: ", and the path; no metrics.json and no issue
// body are written: the day's status is withheld. A list silently read as
// empty would keep every removed repository's row among the open findings.
//
// The example: on 2026-12-06 the previous status shows drill-app's
// CVE-2025-30204 (HIGH, golang-jwt) undecided since 2026-10-18, the
// enumeration holds grafana alone, and --removed names removed.txt in the
// run's directory, a file that was never written. Read as empty, the list
// would leave drill-app's row undecided and counted.
func TestRescanStatus_ARemovedListThatCannotBeReadIsNamed(t *testing.T) {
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
		grafana       = "ghcr.io/mm-weber/dhc-copy/grafana"
		drill         = "ghcr.io/mm-weber/dhc-copy/drill-app" // on the removed list, no definition publishes to it
		grafanaDigest = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		grafanaAMD64  = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		drillIdx      = "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a"
		grafanaWork   = "grafana__9f8ebabb37c6"
		jwtOpen       = "CVE-2025-30204" // drill-app, HIGH, undecided since 2026-10-18
		jwt           = "pkg:golang/github.com/golang-jwt/jwt/v5"

		healthyDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-06T06:05:00Z","version":1,"statements":[]}`
	)

	dir := t.TempDir()
	write := func(rel, content string) {
		t.Helper()
		p := filepath.Join(dir, rel)
		must(os.MkdirAll(filepath.Dir(p), 0o755))
		must(os.WriteFile(p, []byte(content), 0o644))
	}
	// grafana alone is enumerated: nothing scans drill-app
	write("enumeration.tsv", grafana+"\t13.1.5-alpine3.23\t"+grafanaDigest+"\tlinux/amd64\t"+grafanaAMD64+"\tsupported\n")
	write(filepath.Join("reattest", grafanaWork, "out", "grafana.openvex.json"), healthyDoc)
	write(filepath.Join("trivy", grafanaWork+"__linux-amd64.json"),
		`{"CreatedAt":"2026-12-06T06:00:00Z","ArtifactName":"`+grafana+"@"+grafanaAMD64+`","Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[]}]}`)
	write("previous.json", `{"schema_version":1,"generated_at":"2026-12-05T07:00:00Z",`+
		`"policy":{"aperture":["CRITICAL","HIGH"],"ceilings_days":{"CRITICAL":30,"HIGH":90},"kev_ceiling_days":14},"repositories":[],`+
		`"findings":[{"repository":"`+drill+`","id":"`+jwtOpen+`","package":"`+jwt+`","severity":"HIGH","kev":false,"digests":["`+drillIdx+`"],`+
		`"status":"undecided","first_seen":"2026-10-18T00:00:00Z","age_days":48,"ceiling_days":90,"over_ceiling":false}],`+
		`"aggregates":{"findings":1,"undecided":1,"over_ceiling":0,"decided":0,"fixed":0,"oldest_undecided_days":48}}`)
	// never written: the command cannot read it
	missing := filepath.Join(dir, "removed.txt")

	cmd := exec.Command(bin,
		"--enumeration", filepath.Join(dir, "enumeration.tsv"),
		"--reattest", filepath.Join(dir, "reattest"),
		"--reports", filepath.Join(dir, "trivy"),
		"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
		"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
		"--previous", filepath.Join(dir, "previous.json"), "--today", "2026-12-06",
		"--removed", missing,
		"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
		"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
	)
	var so, se bytes.Buffer
	cmd.Stdout, cmd.Stderr = &so, &se
	err := cmd.Run()
	stderr := se.String()

	if err == nil {
		t.Errorf("exit 0; want a non-zero exit naming the removed list %s, which cannot be read (stderr: %q)", missing, stderr)
	}
	named := false
	for _, line := range strings.Split(stderr, "\n") {
		if strings.Contains(line, "removed: ") && strings.Contains(line, missing) {
			named = true
		}
	}
	if !named {
		t.Errorf("no line on stderr names the input, \"removed: \", and the path %s: %q", missing, stderr)
	}
	for _, out := range []string{"metrics.json", "issue.md"} {
		if data, err := os.ReadFile(filepath.Join(dir, out)); err == nil {
			t.Errorf("%s was written; the status is withheld when the removed list cannot be read; got:\n%s", out, data)
		}
	}
}

// Req 6.42 as amended 2026-12-21 (track attest-on-change_20261218 FR-2): a
// platform manifest whose attested scan report was kept, because today's
// scan found the same, was still re-checked today. The status data says so
// per digest: "reports_kept" is the number in the digest's own line of the
// re-attestation record, and it is left out when that number is 0. A digest
// whose reports were kept reads "attested" like one whose reports were
// attested anew.
//
// The example (made up): on 2026-12-21 grafana@sha256:9f8e... keeps the
// reports of both its platform manifests, valkey@sha256:1a2b... has both
// attested anew.
func TestRescanStatus_ADigestsKeptReportsAreRecorded(t *testing.T) {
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
		grafana       = "ghcr.io/mm-weber/dhc-copy/grafana"
		valkey        = "ghcr.io/mm-weber/dhc-copy/valkey"
		grafanaDigest = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		grafanaAMD64  = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		grafanaARM64  = "sha256:3d1f0c5a7e92b8461d5ce07f9a3b28e4c61f7d0592ab4e83f6c9d1702b5e8a34"
		valkeyDigest  = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"
		valkeyAMD64   = "sha256:5beeedeb1e23ebdbdf003f129a737fec7788d736967d8fc3c88f8110479307df"
		valkeyARM64   = "sha256:8e4b6a2d90c7f15334ae8bd1076f5c29e3b1d84a62f70c9b5d18e7a3460fc2b9"

		healthyDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-21T06:05:00Z","version":1,"statements":[]}`
	)

	dir := t.TempDir()
	write := func(rel, content string) {
		t.Helper()
		p := filepath.Join(dir, rel)
		must(os.MkdirAll(filepath.Dir(p), 0o755))
		must(os.WriteFile(p, []byte(content), 0o644))
	}
	var enumeration, record strings.Builder
	for _, d := range []struct{ name, repository, tag, digest, amd64, arm64, reports string }{
		{"grafana", grafana, "13.1.5-alpine3.23", grafanaDigest, grafanaAMD64, grafanaARM64, `"reports_attested":0,"reports_kept":2`},
		{"valkey", valkey, "9-alpine3.23", valkeyDigest, valkeyAMD64, valkeyARM64, `"reports_attested":2,"reports_kept":0`},
	} {
		work := d.name + "__" + strings.TrimPrefix(d.digest, "sha256:")[:12]
		write(filepath.Join("reattest", work, "out", d.name+".openvex.json"), healthyDoc)
		for _, p := range [][2]string{{"amd64", d.amd64}, {"arm64", d.arm64}} {
			enumeration.WriteString(d.repository + "\t" + d.tag + "\t" + d.digest + "\tlinux/" + p[0] + "\t" + p[1] + "\tsupported\n")
			write(filepath.Join("trivy", work+"__linux-"+p[0]+".json"),
				`{"CreatedAt":"2026-12-21T06:00:00Z","ArtifactName":"`+d.repository+"@"+p[1]+`","Results":[{"Target":"`+d.name+`","Vulnerabilities":[]}]}`)
		}
		// the closing line, as scripts/reattest.sh writes it
		record.WriteString(`{"repository":"` + d.repository + `","digest":"` + d.digest + `","status":"supported","tags":["` + d.tag + `"],"manifests":["` + d.amd64 + `","` + d.arm64 + `"],` +
			d.reports + `,"previous_documents":1,"retries":0,"differs":false,"reattested":true,"dry_run":false}` + "\n")
	}
	write("enumeration.tsv", enumeration.String())
	write("reattest.jsonl", record.String())

	cmd := exec.Command(bin,
		"--enumeration", filepath.Join(dir, "enumeration.tsv"),
		"--reattest", filepath.Join(dir, "reattest"),
		"--reattest-record", filepath.Join(dir, "reattest.jsonl"),
		"--reports", filepath.Join(dir, "trivy"),
		"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
		"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
		"--today", "2026-12-21",
		"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
		"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
	)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("%v; want exit 0\n%s", err, out)
	}
	data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
	must(err)
	// the digest objects as raw keys: an absent key is not a 0
	var s struct {
		Repositories []struct {
			Repository string                       `json:"repository"`
			Digests    []map[string]json.RawMessage `json:"digests"`
		} `json:"repositories"`
	}
	must(json.Unmarshal(data, &s))
	digests := map[string]map[string]json.RawMessage{}
	for _, r := range s.Repositories {
		for _, d := range r.Digests {
			var digest string
			must(json.Unmarshal(d["digest"], &digest))
			digests[r.Repository+"@"+digest] = d
		}
	}
	for _, ref := range []string{grafana + "@" + grafanaDigest, valkey + "@" + valkeyDigest} {
		if digests[ref] == nil {
			t.Fatalf("no digest object for %s in metrics.json; got:\n%s", ref, data)
		}
		if got := string(digests[ref]["attestation"]); got != `"attested"` {
			t.Errorf("%s: attestation %s; want \"attested\", its reports were re-checked today", ref, got)
		}
	}
	if got, ok := digests[grafana+"@"+grafanaDigest]["reports_kept"]; !ok || string(got) != "2" {
		t.Errorf("grafana@%s: reports_kept %q (present: %t); want 2, as its record line says", grafanaDigest, got, ok)
	}
	if got, ok := digests[valkey+"@"+valkeyDigest]["reports_kept"]; ok {
		t.Errorf("valkey@%s: reports_kept %s; want no such key, its record line kept 0", valkeyDigest, got)
	}
}

// Req 6.47 (task 26.1): with --out-dir the command writes the status data
// split by definition, and index.json naming every file. Joined again they
// are the metrics.json of the same run, so a reader of the split loses
// nothing. An index never names a file that is not there: when one cannot be
// written, there is no index.
//
// The example (made up): grafana and valkey are definitions, drill-app is a
// repository no definition publishes to. valkey has one undecided HIGH.
func TestRescanStatus_TheStatusIsWrittenOneFilePerDefinition(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	const (
		registry   = "ghcr.io/mm-weber/dhc-copy/"
		healthyDoc = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-21T06:05:00Z","version":1,"statements":[]}`
	)

	// fixture writes the inputs and returns the flags, without --definitions.
	// The split goes to dir/split, which does not exist yet.
	fixture := func(t *testing.T) (dir string, args []string) {
		t.Helper()
		dir = t.TempDir()
		write := func(rel, content string) {
			t.Helper()
			p := filepath.Join(dir, rel)
			must(os.MkdirAll(filepath.Dir(p), 0o755))
			must(os.WriteFile(p, []byte(content), 0o644))
		}
		var enumeration strings.Builder
		for _, d := range []struct{ name, tag, digest, amd64, vulnerabilities string }{
			{"drill-app", "1.0.0", "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a",
				"sha256:3d1f0c5a7e92b8461d5ce07f9a3b28e4c61f7d0592ab4e83f6c9d1702b5e8a34", ""},
			{"grafana", "13.1.5-alpine3.23", "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e",
				"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170", ""},
			{"valkey", "9-alpine3.23", "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3",
				"sha256:5beeedeb1e23ebdbdf003f129a737fec7788d736967d8fc3c88f8110479307df",
				`{"VulnerabilityID":"CVE-2026-31001","PkgName":"stdlib","Severity":"HIGH"}`},
		} {
			work := d.name + "__" + strings.TrimPrefix(d.digest, "sha256:")[:12]
			enumeration.WriteString(registry + d.name + "\t" + d.tag + "\t" + d.digest + "\tlinux/amd64\t" + d.amd64 + "\tsupported\n")
			write(filepath.Join("reattest", work, "out", d.name+".openvex.json"), healthyDoc)
			write(filepath.Join("trivy", work+"__linux-amd64.json"),
				`{"CreatedAt":"2026-12-21T06:00:00Z","ArtifactName":"`+registry+d.name+"@"+d.amd64+`","Results":[{"Target":"`+d.name+`","Vulnerabilities":[`+d.vulnerabilities+`]}]}`)
		}
		write("enumeration.tsv", enumeration.String())
		write("definitions.tsv",
			"grafana\tactive\t"+registry+"grafana\t13.1.5-alpine3.23\n"+
				"valkey\tactive\t"+registry+"valkey\t9-alpine3.23\n")
		return dir, []string{
			"--enumeration", filepath.Join(dir, "enumeration.tsv"),
			"--reattest", filepath.Join(dir, "reattest"),
			"--reports", filepath.Join(dir, "trivy"),
			"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
			"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
			"--today", "2026-12-21",
			"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
			"--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
			"--out-dir", filepath.Join(dir, "split"),
		}
	}
	noIndex := func(t *testing.T, dir string) {
		t.Helper()
		if data, err := os.ReadFile(filepath.Join(dir, "split", "index.json")); err == nil {
			t.Errorf("index.json was written; want none after a failed split; got:\n%s", data)
		}
	}

	t.Run("written", func(t *testing.T) {
		dir, args := fixture(t)
		args = append(args, "--definitions", filepath.Join(dir, "definitions.tsv"))
		if out, err := exec.Command(bin, args...).CombinedOutput(); err != nil {
			t.Fatalf("%v; want exit 0\n%s", err, out)
		}
		data, err := os.ReadFile(filepath.Join(dir, "split", "index.json"))
		if err != nil {
			t.Fatalf("index.json cannot be read: %v; want it written under --out-dir", err)
		}
		var idx rescan.StatusIndex
		must(json.Unmarshal(data, &idx))

		var names []string
		files := map[string]rescan.DefinitionStatus{}
		for _, e := range idx.Files {
			names = append(names, e.File)
			data, err := os.ReadFile(filepath.Join(dir, "split", e.File))
			if err != nil {
				t.Errorf("the index names %s, which cannot be read: %v", e.File, err)
				continue
			}
			var f rescan.DefinitionStatus
			must(json.Unmarshal(data, &f))
			files[e.File] = f
		}
		if want := []string{"definitions/grafana.json", "definitions/valkey.json", "unowned/drill-app.json"}; !slices.Equal(names, want) {
			t.Errorf("the index names %q; want %q", names, want)
		}

		joined, err := rescan.JoinStatus(idx, files)
		if err != nil {
			t.Fatalf("JoinStatus: %v", err)
		}
		got, err := json.MarshalIndent(joined, "", "  ")
		must(err)
		want, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
		must(err)
		if !bytes.Equal(got, bytes.TrimSpace(want)) {
			t.Errorf("the files joined are not the metrics.json of the same run; got:\n%s\nwant:\n%s", got, want)
		}
	})

	t.Run("no --definitions", func(t *testing.T) {
		dir, args := fixture(t)
		out, err := exec.Command(bin, args...).CombinedOutput()
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit, --out-dir needs --definitions (output: %q)", out)
		}
		for _, name := range []string{"--out-dir", "--definitions"} {
			if !strings.Contains(string(out), name) {
				t.Errorf("the output does not name %s: %q", name, out)
			}
		}
		noIndex(t, dir)
	})

	t.Run("a file that cannot be written", func(t *testing.T) {
		dir, args := fixture(t)
		args = append(args, "--definitions", filepath.Join(dir, "definitions.tsv"))
		// a directory stands where valkey's file goes
		blocked := filepath.Join(dir, "split", "definitions", "valkey.json")
		must(os.MkdirAll(blocked, 0o755))
		out, err := exec.Command(bin, args...).CombinedOutput()
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit naming %s (output: %q)", blocked, out)
		}
		if !strings.Contains(string(out), blocked) {
			t.Errorf("the output does not name %s: %q", blocked, out)
		}
		noIndex(t, dir)
	})
}

// Req 6.67 (task 26.1): with --previous-dir the command reads the previous
// status from the split files --out-dir writes. The clocks are the same as
// from the equal metrics.json. A file that is missing or cut off ends the run
// naming it, with no metrics.json: going on without it would restart the
// clocks of its findings unseen.
//
// The example (made up): valkey's HIGH CVE-2026-31001 was first seen
// 2026-11-02, and drill-app, which no definition publishes to, has a HIGH
// first seen 2026-11-10. grafana is new in the catalogue: the earlier index
// has no file for it, and its HIGH is first seen in today's report.
func TestRescanStatus_ThePreviousStatusIsReadFromItsFiles(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	cutInHalf := func(path string) error {
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		return os.WriteFile(path, data[:len(data)/2], 0o644)
	}

	t.Run("written then read", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		run := func(flagName, previous string) []byte {
			t.Helper()
			if out, err := exec.Command(bin, append(slices.Clone(args), "--issue-findings", "20", "--index-url", "https://example.org/status/index.json", flagName, filepath.Join(dir, previous))...).CombinedOutput(); err != nil {
				t.Fatalf("%s: %v; want exit 0\n%s", flagName, err, out)
			}
			data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
			must(err)
			return data
		}
		want := run("--previous", "previous.json")
		got := run("--previous-dir", "previous")

		var s, w rescan.StatusData
		must(json.Unmarshal(got, &s))
		must(json.Unmarshal(want, &w))
		firstSeen := map[string]string{}
		for _, f := range s.Findings {
			firstSeen[f.ID] = f.FirstSeen
		}
		for _, c := range []struct{ id, day, why string }{
			{"CVE-2026-31001", "2026-11-02", "valkey's, as in its earlier file"},
			{"CVE-2026-31003", "2026-11-10", "drill-app's, as in its earlier file"},
			{"CVE-2026-31002", "2026-12-21", "grafana's, new in the catalogue, as in today's report"},
		} {
			if !strings.HasPrefix(firstSeen[c.id], c.day) {
				t.Errorf("%s: first_seen %q; want %s (%s)", c.id, firstSeen[c.id], c.day, c.why)
			}
		}
		// generated_at is the time of each run, so it may differ by a second
		got = bytes.Replace(got, []byte(s.GeneratedAt), []byte(w.GeneratedAt), 1)
		if !bytes.Equal(got, want) {
			t.Errorf("--previous-dir does not write the metrics.json --previous writes; got:\n%s\nwant:\n%s", got, want)
		}
	})

	for _, tc := range []struct {
		name, file string
		damage     func(path string) error
	}{
		{"missing", "definitions/valkey.json", os.Remove},
		{"damaged", "definitions/valkey.json", cutInHalf},
		{"damaged index", "index.json", cutInHalf},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir, args := previousStatusFixture(t)
			must(tc.damage(filepath.Join(dir, "previous", tc.file)))
			out, err := exec.Command(bin, append(args, "--issue-findings", "20", "--index-url", "https://example.org/status/index.json", "--previous-dir", filepath.Join(dir, "previous"))...).CombinedOutput()
			if err == nil {
				t.Errorf("exit 0; want a non-zero exit naming %s (output: %q)", tc.file, out)
			}
			if !strings.Contains(string(out), tc.file) {
				t.Errorf("the output does not name %s: %q", tc.file, out)
			}
			if _, err := os.Stat(filepath.Join(dir, "metrics.json")); !os.IsNotExist(err) {
				t.Errorf("metrics.json is there (stat error: %v); want none written", err)
			}
		})
	}
}

// previousStatusFixture writes today's inputs, and the earlier status both as
// previous.json and split under dir/previous. It returns the flags
// without the previous status.
func previousStatusFixture(t *testing.T) (dir string, args []string) {
	t.Helper()
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	const (
		registry     = "ghcr.io/mm-weber/dhc-copy/"
		healthyDoc   = `{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/x","author":"dhc-pipeline","timestamp":"2026-12-21T06:05:00Z","version":1,"statements":[]}`
		drillDigest  = "sha256:7c2e9a41d0b35f86e1a4c7d92b06f358ae1d4c90b72e5f13a8c6d04e97b21f5a"
		valkeyDigest = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"
	)
	earlier := rescan.StatusData{
		SchemaVersion: 1, GeneratedAt: "2026-12-20",
		Repositories: []rescan.RepoStatus{
			{Repository: registry + "drill-app", Digests: []rescan.DigestStatus{{Digest: drillDigest, Tags: []string{"1.0.0"}, Scanned: true, Document: true}}},
			{Repository: registry + "valkey", Digests: []rescan.DigestStatus{{Digest: valkeyDigest, Tags: []string{"9-alpine3.23"}, Scanned: true, Document: true}}},
		},
		Findings: []rescan.FindingClock{
			{Repository: registry + "drill-app", ID: "CVE-2026-31003", Severity: "HIGH", Digests: []string{drillDigest}, Status: "undecided", FirstSeen: "2026-11-10T00:00:00Z"},
			{Repository: registry + "valkey", ID: "CVE-2026-31001", Severity: "HIGH", Digests: []string{valkeyDigest}, Status: "undecided", FirstSeen: "2026-11-02T00:00:00Z"},
		},
		EarlierIssues: []rescan.EarlierIssue{{Number: 479, Month: "2026-11"}},
	}

	dir = t.TempDir()
	write := func(rel, content string) {
		t.Helper()
		p := filepath.Join(dir, rel)
		must(os.MkdirAll(filepath.Dir(p), 0o755))
		must(os.WriteFile(p, []byte(content), 0o644))
	}
	writeJSON := func(rel string, v any) {
		t.Helper()
		data, err := json.MarshalIndent(v, "", "  ")
		must(err)
		write(rel, string(data))
	}
	var enumeration strings.Builder
	for _, d := range []struct{ name, tag, digest, amd64, cve string }{
		{"drill-app", "1.0.0", drillDigest, "sha256:3d1f0c5a7e92b8461d5ce07f9a3b28e4c61f7d0592ab4e83f6c9d1702b5e8a34", "CVE-2026-31003"},
		{"grafana", "13.1.5-alpine3.23", "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e",
			"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170", "CVE-2026-31002"},
		{"valkey", "9-alpine3.23", valkeyDigest, "sha256:5beeedeb1e23ebdbdf003f129a737fec7788d736967d8fc3c88f8110479307df", "CVE-2026-31001"},
	} {
		work := d.name + "__" + strings.TrimPrefix(d.digest, "sha256:")[:12]
		enumeration.WriteString(registry + d.name + "\t" + d.tag + "\t" + d.digest + "\tlinux/amd64\t" + d.amd64 + "\tsupported\n")
		write(filepath.Join("reattest", work, "out", d.name+".openvex.json"), healthyDoc)
		write(filepath.Join("trivy", work+"__linux-amd64.json"),
			`{"CreatedAt":"2026-12-21T06:00:00Z","ArtifactName":"`+registry+d.name+"@"+d.amd64+`","Results":[{"Target":"`+d.name+`","Vulnerabilities":[{"VulnerabilityID":"`+d.cve+`","PkgName":"stdlib","Severity":"HIGH"}]}]}`)
	}
	write("enumeration.tsv", enumeration.String())

	writeJSON("previous.json", earlier)
	files := rescan.SplitStatus(earlier, []rescan.Definition{{Name: "valkey", Active: true, Repository: registry + "valkey", Tags: []string{"9-alpine3.23"}}})
	idx := rescan.IndexStatus(earlier, files)
	for i, e := range idx.Files {
		writeJSON(filepath.Join("previous", e.File), files[i])
	}
	writeJSON(filepath.Join("previous", "index.json"), idx)
	return dir, []string{
		"--enumeration", filepath.Join(dir, "enumeration.tsv"),
		"--reattest", filepath.Join(dir, "reattest"),
		"--reports", filepath.Join(dir, "trivy"),
		"--aperture", "CRITICAL,HIGH", "--ceilings", "CRITICAL=30,HIGH=90", "--kev-ceiling", "14",
		"--support", `{"supported_set":"the tags each active definition declares","superseded":"attested, not re-checked"}`,
		"--today", "2026-12-21",
		"--out-json", filepath.Join(dir, "metrics.json"), "--out-body", filepath.Join(dir, "issue.md"),
	}
}

// Req 6.72 (task 26.4): the evidence files share the status data's directory
// and the index does not name them. One beside the previous status changes no
// output, and one already in --out-dir is still there, byte for byte.
//
// The example is previousStatusFixture's, with evidence/22.json: the evidence
// rescan-lifecycle wrote when it closed issue #22.
func TestRescanStatus_AnEvidenceFileIsNeitherReadNorRemoved(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	const (
		registry = "ghcr.io/mm-weber/dhc-copy/"
		evidence = `{"schema_version":1,"issue":22,"id":"CVE-2026-31001","action":"close","reason":"absent"}` + "\n"
	)
	// run puts the evidence file in dir/<beside>, or nowhere when that is
	// empty, and returns what the command printed and every file it wrote,
	// without the time of the run.
	run := func(t *testing.T, beside string) map[string]string {
		t.Helper()
		dir, args := previousStatusFixture(t)
		must(os.WriteFile(filepath.Join(dir, "definitions.tsv"), []byte(
			"grafana\tactive\t"+registry+"grafana\t13.1.5-alpine3.23\n"+
				"valkey\tactive\t"+registry+"valkey\t9-alpine3.23\n"), 0o644))
		if beside != "" {
			must(os.MkdirAll(filepath.Join(dir, beside, "evidence"), 0o755))
			must(os.WriteFile(filepath.Join(dir, beside, "evidence", "22.json"), []byte(evidence), 0o644))
		}
		out, err := exec.Command(bin, append(args, "--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
			"--definitions", filepath.Join(dir, "definitions.tsv"),
			"--previous-dir", filepath.Join(dir, "previous"), "--out-dir", filepath.Join(dir, "split"))...).CombinedOutput()
		if err != nil {
			t.Fatalf("%v; want exit 0\n%s", err, out)
		}
		written := map[string]string{"what it printed": string(out)}
		for _, name := range []string{"metrics.json", "issue.md", "split"} {
			must(filepath.WalkDir(filepath.Join(dir, name), func(p string, e os.DirEntry, err error) error {
				if err != nil || e.IsDir() {
					return err
				}
				data, err := os.ReadFile(p)
				if err != nil {
					return err
				}
				rel, err := filepath.Rel(dir, p)
				written[filepath.ToSlash(rel)] = string(data)
				return err
			}))
		}
		var s rescan.StatusData
		must(json.Unmarshal([]byte(written["metrics.json"]), &s))
		for name, content := range written {
			written[name] = strings.ReplaceAll(content, s.GeneratedAt, "the time of the run")
		}
		return written
	}
	same := func(t *testing.T, got, want map[string]string) {
		t.Helper()
		if g, w := slices.Sorted(maps.Keys(got)), slices.Sorted(maps.Keys(want)); !slices.Equal(g, w) {
			t.Errorf("the outputs are %q; want %q", g, w)
		}
		for name := range want {
			if got[name] != want[name] {
				t.Errorf("%s is not the same as without an evidence file; got:\n%s\nwant:\n%s", name, got[name], want[name])
			}
		}
	}

	without := run(t, "")
	for _, name := range []string{"metrics.json", "issue.md", "split/index.json", "split/definitions/valkey.json"} {
		if without[name] == "" {
			t.Fatalf("no %s without an evidence file; want it written", name)
		}
	}

	t.Run("in --previous-dir", func(t *testing.T) {
		same(t, run(t, "previous"), without)
	})

	t.Run("in --out-dir", func(t *testing.T) {
		const file = "split/evidence/22.json"
		got := run(t, "split")
		if got[file] != evidence {
			t.Errorf("%s holds %q afterwards; want it as it was: %q", file, got[file], evidence)
		}
		delete(got, file)
		same(t, got, without)
	})
}

// Req 6.67 (task 26.1): the move of the previous status from the issue to
// the files. With --previous-dir and --previous-body together, an empty
// directory means the files were never written, so the issue is read and no
// clock is lost. Once there is an index the files are used and the issue is
// not. A directory that is not there, or that has files but no index, is a
// failure and not a first run: the run ends and writes no metrics.json.
//
// The example is previousStatusFixture's: valkey's HIGH first seen
// 2026-11-02, drill-app's 2026-11-10, grafana's in today's report.
func TestRescanStatus_WithoutAnIndexTheIssueIsReadOnce(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	// writeBody writes an older issue of the fixture's earlier status, changed
	// by edit, its data in a fenced block, and returns its path.
	writeBody := func(t *testing.T, dir string, edit func(*rescan.StatusData)) string {
		t.Helper()
		data, err := os.ReadFile(filepath.Join(dir, "previous.json"))
		must(err)
		var s rescan.StatusData
		must(json.Unmarshal(data, &s))
		edit(&s)
		data, err = json.MarshalIndent(s, "", " ")
		must(err)
		path := filepath.Join(dir, "previous-body.md")
		must(os.WriteFile(path, []byte(rescan.StatusMarker+"\n```json\n"+string(data)+"\n```\n"), 0o644))
		return path
	}
	asIs := func(*rescan.StatusData) {}
	emptyDir := func(t *testing.T, dir string) string {
		t.Helper()
		path := filepath.Join(dir, "empty")
		must(os.Mkdir(path, 0o755))
		return path
	}
	run := func(args []string, more ...string) (stderr string, err error) {
		cmd := exec.Command(bin, append(append(slices.Clone(args), "--issue-findings", "20", "--index-url", "https://example.org/status/index.json"), more...)...)
		var se bytes.Buffer
		cmd.Stderr = &se
		err = cmd.Run()
		return se.String(), err
	}
	metrics := func(t *testing.T, dir string) (data []byte, s rescan.StatusData) {
		t.Helper()
		data, err := os.ReadFile(filepath.Join(dir, "metrics.json"))
		must(err)
		must(json.Unmarshal(data, &s))
		return data, s
	}
	wantFirstSeen := func(t *testing.T, s rescan.StatusData, valkey, drillApp, grafana string) {
		t.Helper()
		got := map[string]string{}
		for _, f := range s.Findings {
			got[f.ID] = f.FirstSeen
		}
		for _, c := range []struct{ name, id, day string }{
			{"valkey", "CVE-2026-31001", valkey},
			{"drill-app", "CVE-2026-31003", drillApp},
			{"grafana", "CVE-2026-31002", grafana},
		} {
			if !strings.HasPrefix(got[c.id], c.day) {
				t.Errorf("%s's %s: first_seen %q; want %s", c.name, c.id, got[c.id], c.day)
			}
		}
	}
	refused := func(t *testing.T, dir, stderr string, err error, name string) {
		t.Helper()
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit naming %s (stderr: %q)", name, stderr)
		}
		if !strings.Contains(stderr, name) {
			t.Errorf("stderr does not name %s: %q", name, stderr)
		}
		if _, err := os.Stat(filepath.Join(dir, "metrics.json")); !os.IsNotExist(err) {
			t.Errorf("metrics.json is there (stat error: %v); want none written", err)
		}
	}

	t.Run("1 empty directory", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		body := writeBody(t, dir, asIs)
		if stderr, err := run(args, "--previous-body", body); err != nil {
			t.Fatalf("--previous-body alone: %v; want exit 0 (stderr: %q)", err, stderr)
		}
		want, w := metrics(t, dir)
		wantFirstSeen(t, w, "2026-11-02", "2026-11-10", "2026-12-21")
		must(os.Remove(filepath.Join(dir, "metrics.json")))

		stderr, err := run(args, "--previous-dir", emptyDir(t, dir), "--previous-body", body)
		if err != nil {
			t.Fatalf("empty --previous-dir with --previous-body: %v; want exit 0, the issue is read (stderr: %q)", err, stderr)
		}
		got, s := metrics(t, dir)
		// generated_at is the time of each run, so it may differ by a second
		got = bytes.Replace(got, []byte(s.GeneratedAt), []byte(w.GeneratedAt), 1)
		if !bytes.Equal(got, want) {
			t.Errorf("metrics.json is not the one --previous-body alone writes; got:\n%s\nwant:\n%s", got, want)
		}
		// the paths are taken out, so only the message's own words count
		said := 0
		for _, line := range strings.Split(strings.ReplaceAll(stderr, dir, ""), "\n") {
			if strings.Contains(line, "index") && strings.Contains(line, "issue") {
				said++
			}
		}
		if said != 1 {
			t.Errorf("%d stderr lines say that there is no index and the issue is read; want 1 (stderr: %q)", said, stderr)
		}
	})

	t.Run("2 index and files", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		body := writeBody(t, dir, func(s *rescan.StatusData) {
			for i := range s.Findings {
				s.Findings[i].FirstSeen = "2026-10-01T00:00:00Z"
			}
		})
		stderr, err := run(args, "--previous-dir", filepath.Join(dir, "previous"), "--previous-body", body)
		if err != nil {
			t.Fatalf("%v; want exit 0 (stderr: %q)", err, stderr)
		}
		_, s := metrics(t, dir)
		wantFirstSeen(t, s, "2026-11-02", "2026-11-10", "2026-12-21")
	})

	t.Run("3 files without their index", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		body := writeBody(t, dir, asIs)
		previous := filepath.Join(dir, "previous")
		must(os.Remove(filepath.Join(previous, "index.json")))
		if _, err := os.Stat(filepath.Join(previous, "definitions", "valkey.json")); err != nil {
			t.Fatalf("the fixture has no valkey file: %v", err)
		}
		stderr, err := run(args, "--previous-dir", previous, "--previous-body", body)
		refused(t, dir, stderr, err, "index.json")
	})

	t.Run("4 no directory", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		body := writeBody(t, dir, asIs)
		gone := filepath.Join(dir, "gone")
		stderr, err := run(args, "--previous-dir", gone, "--previous-body", body)
		refused(t, dir, stderr, err, gone)
	})

	t.Run("5 empty directory and no body", func(t *testing.T) {
		dir, args := previousStatusFixture(t)
		stderr, err := run(args, "--previous-dir", emptyDir(t, dir))
		if err != nil {
			t.Fatalf("empty --previous-dir without --previous-body: %v; want exit 0, a catalogue's first run (stderr: %q)", err, stderr)
		}
		_, s := metrics(t, dir)
		wantFirstSeen(t, s, "2026-12-21", "2026-12-21", "2026-12-21")
		if !strings.Contains(stderr, "today's evidence") {
			t.Errorf("stderr does not warn that the clocks start from today's evidence: %q", stderr)
		}
	})
}

// Req 6.66 (task 26.1): the issue body is the bounded summary. It lists at
// most --issue-findings undecided findings, the worst first, and links the
// index and the page; it holds no JSON, which would grow with the catalogue.
// metrics.json still holds every finding. Without a limit above 0 or without
// the index's URL the run ends naming the flag and writes no metrics.json.
//
// The example is previousStatusFixture's without grafana: valkey's HIGH, 49
// days old, is worse than drill-app's, 41 days old.
func TestRescanStatus_TheIssueBodyIsTheBoundedSummary(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	const (
		worse    = "CVE-2026-31001" // valkey's
		other    = "CVE-2026-31003" // drill-app's
		indexURL = "https://example.org/status/index.json"
		pageURL  = "https://example.org/catalogue/"
	)
	fixture := func(t *testing.T) (dir string, args []string) {
		t.Helper()
		dir, args = previousStatusFixture(t)
		path := filepath.Join(dir, "enumeration.tsv")
		data, err := os.ReadFile(path)
		must(err)
		var kept strings.Builder
		for _, line := range strings.SplitAfter(string(data), "\n") {
			if !strings.Contains(line, "/grafana\t") {
				kept.WriteString(line)
			}
		}
		must(os.WriteFile(path, []byte(kept.String()), 0o644))
		return dir, append(args, "--previous-dir", filepath.Join(dir, "previous"))
	}

	for _, tc := range []struct {
		name  string
		flags []string
		page  bool
	}{
		{"with the page", []string{"--issue-findings", "1", "--index-url", indexURL, "--page-url", pageURL}, true},
		{"without the page", []string{"--issue-findings", "1", "--index-url", indexURL}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir, args := fixture(t)
			if out, err := exec.Command(bin, append(args, tc.flags...)...).CombinedOutput(); err != nil {
				t.Fatalf("%v; want exit 0\n%s", err, out)
			}
			data, err := os.ReadFile(filepath.Join(dir, "issue.md"))
			must(err)
			body := string(data)
			for _, want := range []string{"1 of 2 undecided findings", worse, "](" + indexURL + ")"} {
				if !strings.Contains(body, want) {
					t.Errorf("the issue body does not hold %q", want)
				}
			}
			if strings.Contains(body, other) {
				t.Errorf("the issue body names %s; want only the worse finding, %s", other, worse)
			}
			if got := strings.Contains(body, "]("+pageURL+")"); got != tc.page {
				t.Errorf("the issue body links the catalogue page: %v; want %v", got, tc.page)
			}
			if strings.Contains(body, "```") {
				t.Error("the issue body holds a fenced block; want none")
			}
			if t.Failed() {
				t.Logf("the issue body:\n%s", body)
			}

			data, err = os.ReadFile(filepath.Join(dir, "metrics.json"))
			must(err)
			var s rescan.StatusData
			must(json.Unmarshal(data, &s))
			var got []string
			for _, f := range s.Findings {
				if f.Status == "undecided" {
					got = append(got, f.ID)
				}
			}
			slices.Sort(got)
			if want := []string{worse, other}; !slices.Equal(got, want) {
				t.Errorf("metrics.json's undecided findings: got %v, want %v", got, want)
			}
		})
	}

	for _, tc := range []struct {
		name, flag string
		flags      []string
	}{
		{"no limit", "--issue-findings", []string{"--index-url", indexURL}},
		{"limit 0", "--issue-findings", []string{"--issue-findings", "0", "--index-url", indexURL}},
		{"limit below 0", "--issue-findings", []string{"--issue-findings", "-3", "--index-url", indexURL}},
		{"no index URL", "--index-url", []string{"--issue-findings", "1"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir, args := fixture(t)
			out, err := exec.Command(bin, append(args, tc.flags...)...).CombinedOutput()
			if err == nil {
				t.Errorf("exit 0; want a non-zero exit naming %s (output: %q)", tc.flag, out)
			}
			if !strings.Contains(string(out), tc.flag) {
				t.Errorf("the output does not name %s: %q", tc.flag, out)
			}
			if _, err := os.Stat(filepath.Join(dir, "metrics.json")); !os.IsNotExist(err) {
				t.Errorf("metrics.json is there (stat error: %v); want none written", err)
			}
		})
	}
}

// Req 6.67 (task 26.1): the issue body is a summary once the data is in the
// status files. A summary with no index beside it means the files were lost,
// and starting afresh would lose every clock, so the run ends and writes no
// metrics.json. An empty body or one without the marker is no status issue:
// the clocks start from today's evidence. With an index the body is not read.
//
// The example is previousStatusFixture's: valkey's HIGH first seen
// 2026-11-02, drill-app's 2026-11-10, grafana's in today's report.
func TestRescanStatus_ASummaryIsNoPreviousStatus(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	const indexURL = "https://example.org/status/index.json"
	const today = "2026-12-21"
	fresh := []string{today, today, today}
	asIs := func(summary string) string { return summary }

	for _, tc := range []struct {
		name        string
		body        func(summary string) string
		previousDir string   // "" for no flag, else a directory of the fixture
		firstSeen   []string // valkey, drill-app, grafana; nil when the run is refused
		warns       bool
	}{
		{"1 summary alone", asIs, "", nil, false},
		{"2 summary and an empty directory", asIs, "empty", nil, false},
		{"3 empty body", func(string) string { return "" }, "", fresh, true},
		{"4 body without the marker", func(s string) string { return strings.ReplaceAll(s, rescan.StatusMarker, "") }, "", fresh, true},
		{"5 summary and an index", asIs, "previous", []string{"2026-11-02", "2026-11-10", today}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir, args := previousStatusFixture(t)
			must(os.Mkdir(filepath.Join(dir, "empty"), 0o755))
			data, err := os.ReadFile(filepath.Join(dir, "previous.json"))
			must(err)
			var earlier rescan.StatusData
			must(json.Unmarshal(data, &earlier))
			summary := rescan.RenderStatusSummary(earlier, rescan.SummaryOptions{Findings: 20, IndexURL: indexURL})
			if !strings.Contains(summary, rescan.StatusMarker) || strings.Contains(summary, "```") {
				t.Fatalf("the fixture's summary needs the marker and no fenced block:\n%s", summary)
			}
			body := filepath.Join(dir, "body.md")
			must(os.WriteFile(body, []byte(tc.body(summary)), 0o644))

			args = append(args, "--issue-findings", "20", "--index-url", indexURL, "--previous-body", body)
			if tc.previousDir != "" {
				args = append(args, "--previous-dir", filepath.Join(dir, tc.previousDir))
			}
			out, err := exec.Command(bin, args...).CombinedOutput()

			if tc.firstSeen == nil {
				if err == nil {
					t.Errorf("exit 0; want a non-zero exit, the summary holds no clocks (output: %q)", out)
				}
				// one line says it all: the empty directory's warning names the flag too
				said := false
				for _, line := range strings.Split(string(out), "\n") {
					said = said || strings.Contains(line, "--previous-body") && strings.Contains(line, "summary") && strings.Contains(line, "no status data")
				}
				if !said {
					t.Errorf("no line names --previous-body and says that the issue holds a summary and no status data: %q", out)
				}
				if _, err := os.Stat(filepath.Join(dir, "metrics.json")); !os.IsNotExist(err) {
					t.Errorf("metrics.json is there (stat error: %v); want none written", err)
				}
				return
			}

			if err != nil {
				t.Fatalf("%v; want exit 0 (output: %q)", err, out)
			}
			if got := strings.Contains(string(out), "today's evidence"); got != tc.warns {
				t.Errorf("warns that the clocks start from today's evidence: %v; want %v (output: %q)", got, tc.warns, out)
			}
			data, err = os.ReadFile(filepath.Join(dir, "metrics.json"))
			must(err)
			var s rescan.StatusData
			must(json.Unmarshal(data, &s))
			got := map[string]string{}
			for _, f := range s.Findings {
				got[f.ID] = f.FirstSeen
			}
			for i, id := range []string{"CVE-2026-31001", "CVE-2026-31003", "CVE-2026-31002"} {
				if !strings.HasPrefix(got[id], tc.firstSeen[i]) {
					t.Errorf("%s: first_seen %q; want %s", id, got[id], tc.firstSeen[i])
				}
			}
		})
	}
}

// Req 6.61, 6.62 (task 26.1): with --out-site the command writes the
// catalogue site: an index page, one page per definition drawn from that
// definition's own file, and the status files --out-dir writes. A reader who
// follows a link within the site always finds a file, also when --out-dir is
// not given.
//
// The example is previousStatusFixture's: grafana and valkey have one HIGH
// each, and no definition publishes to drill-app. valkey-compat is inactive
// and shares valkey's repository, so its page shows none of valkey's rows. An
// exception of valkey is about to expire.
func TestRescanStatus_TheSiteIsOnePagePerDefinition(t *testing.T) {
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(t.TempDir(), "rescan-status")
	if out, err := exec.Command("go", "build", "-o", bin, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}

	const registry = "ghcr.io/mm-weber/dhc-copy/"
	defs := []rescan.Definition{
		{Name: "grafana", Active: true, Repository: registry + "grafana", Tags: []string{"13.1.5-alpine3.23"}},
		{Name: "valkey", Active: true, Repository: registry + "valkey", Tags: []string{"9-alpine3.23"}},
		{Name: "valkey-compat", Repository: registry + "valkey", Tags: []string{"9-alpine3.23-compat"}},
	}
	expiries := []rescan.Expiry{{Definition: "valkey", Message: "CVE-2026-30999 expires in 5 days"}}
	siteFiles := []string{
		"definitions/grafana.html", "definitions/grafana.json",
		"definitions/valkey-compat.html", "definitions/valkey-compat.json",
		"definitions/valkey.html", "definitions/valkey.json",
		"index.html", "index.json",
		"unowned/drill-app.json",
	}

	// fixture returns the flags without --definitions and the output flags
	// under test. The site goes to dir/site, which does not exist yet.
	fixture := func(t *testing.T) (dir string, args []string) {
		t.Helper()
		dir, args = previousStatusFixture(t)
		var lines strings.Builder
		for _, d := range defs {
			state := "inactive"
			if d.Active {
				state = "active"
			}
			lines.WriteString(d.Name + "\t" + state + "\t" + d.Repository + "\t" + strings.Join(d.Tags, ",") + "\n")
		}
		must(os.WriteFile(filepath.Join(dir, "definitions.tsv"), []byte(lines.String()), 0o644))
		must(os.WriteFile(filepath.Join(dir, "expiries.txt"),
			[]byte("::warning file=triage/accepted-risk/valkey.yaml,line=3::risk treatment: "+expiries[0].Message+"\n"), 0o644))
		return dir, append(args, "--issue-findings", "20", "--index-url", "https://example.org/status/index.json",
			"--expiries", filepath.Join(dir, "expiries.txt"))
	}
	// tree reads every file under root, keyed by its path with slashes
	tree := func(t *testing.T, root string) map[string]string {
		t.Helper()
		files := map[string]string{}
		if _, err := os.Stat(root); os.IsNotExist(err) {
			return files
		}
		must(filepath.WalkDir(root, func(p string, e os.DirEntry, err error) error {
			if err != nil || e.IsDir() {
				return err
			}
			data, err := os.ReadFile(p)
			if err != nil {
				return err
			}
			rel, err := filepath.Rel(root, p)
			files[filepath.ToSlash(rel)] = string(data)
			return err
		}))
		return files
	}
	hrefRE := regexp.MustCompile(`href="([^"]*)"`)
	checkSite := func(t *testing.T, site map[string]string) {
		t.Helper()
		if got := slices.Sorted(maps.Keys(site)); !slices.Equal(got, siteFiles) {
			t.Fatalf("--out-site holds %q; want %q", got, siteFiles)
		}
		for name, page := range site {
			if !strings.HasSuffix(name, ".html") {
				continue
			}
			for _, m := range hrefRE.FindAllStringSubmatch(page, -1) {
				link, err := url.Parse(html.UnescapeString(m[1]))
				must(err)
				if link.IsAbs() || link.Path == "" {
					continue // another site, or a place on the same page
				}
				target := path.Join(path.Dir(name), link.Path)
				if _, ok := site[target]; !ok {
					t.Errorf("%s links to %s: the site has no %s", name, m[1], target)
				}
			}
		}
	}

	t.Run("beside --out-dir", func(t *testing.T) {
		dir, args := fixture(t)
		args = append(args, "--definitions", filepath.Join(dir, "definitions.tsv"),
			"--out-dir", filepath.Join(dir, "split"), "--out-site", filepath.Join(dir, "site"))
		if out, err := exec.Command(bin, args...).CombinedOutput(); err != nil {
			t.Fatalf("%v; want exit 0\n%s", err, out)
		}
		site, split := tree(t, filepath.Join(dir, "site")), tree(t, filepath.Join(dir, "split"))
		checkSite(t, site)

		for name, want := range split {
			if site[name] != want {
				t.Errorf("%s is not the file --out-dir writes; got:\n%s\nwant:\n%s", name, site[name], want)
			}
		}
		var idx rescan.StatusIndex
		must(json.Unmarshal([]byte(split["index.json"]), &idx))
		if want := rescan.RenderIndexPage(idx, defs); site["index.html"] != want {
			t.Errorf("index.html is not the index page; got:\n%s\nwant:\n%s", site["index.html"], want)
		}
		for _, d := range defs {
			var file rescan.DefinitionStatus
			must(json.Unmarshal([]byte(split["definitions/"+d.Name+".json"]), &file))
			page := site["definitions/"+d.Name+".html"]
			if want := rescan.RenderDefinitionPage(idx, file, d, expiries); page != want {
				t.Errorf("%s's page is not drawn from its own file; got:\n%s\nwant:\n%s", d.Name, page, want)
			}
			for text, owner := range map[string]string{
				"CVE-2026-31002": "grafana", "CVE-2026-31001": "valkey", expiries[0].Message: "valkey",
			} {
				if got, want := strings.Contains(page, text), owner == d.Name; got != want {
					t.Errorf("%s's page shows %q: %t; want %t", d.Name, text, got, want)
				}
			}
		}
	})

	t.Run("without --out-dir", func(t *testing.T) {
		dir, args := fixture(t)
		args = append(args, "--definitions", filepath.Join(dir, "definitions.tsv"), "--out-site", filepath.Join(dir, "site"))
		if out, err := exec.Command(bin, args...).CombinedOutput(); err != nil {
			t.Fatalf("%v; want exit 0\n%s", err, out)
		}
		checkSite(t, tree(t, filepath.Join(dir, "site")))
	})

	t.Run("no --definitions", func(t *testing.T) {
		dir, args := fixture(t)
		out, err := exec.Command(bin, append(args, "--out-site", filepath.Join(dir, "site"))...).CombinedOutput()
		if err == nil {
			t.Errorf("exit 0; want a non-zero exit, --out-site needs --definitions (output: %q)", out)
		}
		for _, name := range []string{"--out-site", "--definitions"} {
			if !strings.Contains(string(out), name) {
				t.Errorf("the output does not name %s: %q", name, out)
			}
		}
	})

	t.Run("--out-html is gone", func(t *testing.T) {
		dir, args := fixture(t)
		args = append(args, "--definitions", filepath.Join(dir, "definitions.tsv"), "--out-html", filepath.Join(dir, "index.html"))
		out, err := exec.Command(bin, args...).CombinedOutput()
		if err == nil || !strings.Contains(string(out), "not defined: -out-html") {
			t.Errorf("--out-html: error %v, output %q; want it refused as an unknown flag", err, out)
		}
	})
}
