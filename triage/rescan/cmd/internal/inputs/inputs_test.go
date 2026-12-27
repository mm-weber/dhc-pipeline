package inputs

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/mm-weber/dhc-pipeline/triage/rescan"
)

func TestLoadSupported(t *testing.T) {
	dir := t.TempDir()
	const (
		repo  = "ghcr.io/acme/dhc/grafana"
		index = "sha256:837727cbdb7058ee72e8a67c78cd2110677746127cc4da969abc2733ec514569"
		amd   = "sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170"
		arm   = "sha256:5cd9002a2e453d1134f8f028bb173cab19a3870171dbba5ce85baf6da2791690"
		old   = "sha256:6e3918484d9b4257881a0411268d55519f1c2abcbe5d1775fb79e4798e4b817d"
	)
	tsv := repo + "\t13.1.5-alpine3.23\t" + index + "\tlinux/amd64\t" + amd + "\tsupported\n" +
		repo + "\t13-alpine3.23\t" + index + "\tlinux/amd64\t" + amd + "\tsupported\n" +
		repo + "\t13.1.5-alpine3.23\t" + index + "\tlinux/arm64\t" + arm + "\tsupported\n" +
		repo + "\t13.1.2-alpine3.23\t" + old + "\tlinux/amd64\tsha256:5d2e\tsuperseded\n"
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	must(os.WriteFile(filepath.Join(dir, "enumeration.tsv"), []byte(tsv), 0o644))
	must(os.MkdirAll(filepath.Join(dir, "reattest", "grafana__837727cbdb70", "out"), 0o755))
	must(os.WriteFile(filepath.Join(dir, "reattest", "grafana__837727cbdb70", "out", "grafana.openvex.json"),
		[]byte(`{"@id":"x","statements":[{"vulnerability":{"name":"CVE-1"},"status":"affected","timestamp":"2026-09-03T00:00:00Z"}]}`), 0o644))
	must(os.MkdirAll(filepath.Join(dir, "trivy"), 0o755))
	must(os.WriteFile(filepath.Join(dir, "trivy", "grafana__837727cbdb70__linux-amd64.json"),
		[]byte(`{"CreatedAt":"2026-09-05T06:00:00Z","ArtifactName":"`+repo+`@`+amd+`","Results":[]}`), 0o644))
	ds, err := LoadSupported(filepath.Join(dir, "enumeration.tsv"), filepath.Join(dir, "trivy"))
	must(err)
	must(LoadDocuments(filepath.Join(dir, "reattest"), ds))
	if len(ds) != 1 {
		t.Fatalf("one supported digest, the superseded row skipped; got %+v", ds)
	}
	d := ds[0]
	if d.Repository != repo || d.Digest != index || len(d.Tags) != 2 || len(d.Manifests) != 2 || d.Manifests[1] != arm {
		t.Errorf("tags and platform manifests deduplicated from the enumeration: %+v", d)
	}
	if len(d.Platforms) != 2 || d.Platforms[0] != "linux/amd64" || d.Platforms[1] != "linux/arm64" {
		t.Errorf("platforms read from the enumeration, deduplicated, in order (Req 6.61): %+v", d.Platforms)
	}
	if d.Document == nil || d.Document.Statements[0].Vulnerability.Name != "CVE-1" {
		t.Errorf("the attested document is read by the work-directory naming: %+v", d.Document)
	}
	if len(d.Reports) != 1 || d.Reports[0].ArtifactName != repo+"@"+amd {
		t.Errorf("reports are read by the <name>__<12 hex>__ prefix: %+v", d.Reports)
	}
	must(os.WriteFile(filepath.Join(dir, "trivy", "grafana__837727cbdb70__linux-arm64.json"), []byte("not json"), 0o644))
	if _, err := LoadSupported(filepath.Join(dir, "enumeration.tsv"), filepath.Join(dir, "trivy")); err == nil {
		t.Errorf("a report that does not parse is an error, not an empty input")
	}
}

// The re-attestation record as the status's per-digest input (F69, Req 6.64;
// task 17). scripts/reattest.sh writes one line per digest of the enumeration:
// a full line for a digest re-attested or found unchanged (reattested true or
// false, no failed key), a skip line with what the registry showed on the
// digest's .att tag (openvex_before.index.openvex: 1 or more, 0, or -1 when
// the registry could not say), or a failed line naming the step that failed.
// Each digest's attestation is read from its own line; a digest with no line
// is an error naming it, because a missing line is not a guess.
func TestLoadReattestRecord(t *testing.T) {
	const (
		grafana = "ghcr.io/mm-weber/dhc/grafana"
		valkey  = "ghcr.io/mm-weber/dhc/valkey"
		// grafana 13.1.5 re-attested today; grafana 13.1.2 skipped, its arm64
		// scan failed, the registry shows one OpenVEX attestation on it
		reattested = "sha256:4c1d2acf6fbf654a3289b370f2891c1869d9b0f82bb4c9a2e18e859e578a86cd"
		skipped1   = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		// valkey: unchanged, skipped with two attestations shown, skipped
		// with none, skipped with the registry unable to say, failed
		unchanged = "sha256:7e3f95ad3e780dc7ebf53bc7fb7d46de1272aea37caf2f10b53eb90c8fe9aac1"
		skipped2  = "sha256:b05c011ed7be6e7b37fffc58251f6cf006775b343c68c9887efadd64775c9953"
		skipped0  = "sha256:d2a97040718fedbc08efceaa8893eee7bc0ceb1aa4ae9edb07b78dc6a10276a3"
		skippedU  = "sha256:38f6e8c212327b140ebcb68cd8e2310ec0f984bc1b11d5d28aef5acad85c3572"
		failed    = "sha256:1a2b763ad0621433f49624435906e42dbe146f3594d5b152e62d65134626d6a3"
		arm       = "sha256:5cd944df4068e6422fb257f35a9f2ba03bd72527db8cd945827c6b803c046fe9"
	)
	full := func(repo, digest string, reattested bool) string {
		did := "false"
		differs := "false"
		if reattested {
			did, differs = "true", "true"
		}
		return `{"repository":"` + repo + `","digest":"` + digest + `","status":"supported","tags":["13.1.5-alpine3.23"],"manifests":["` + arm + `"],` +
			`"reports_attested":1,"previous_documents":1,"retries":0,"openvex_before":{"index":{"openvex":1,"rekor":[512345678]},"manifests":{"` + arm + `":{"openvex":1,"rekor":[512345679]}}},` +
			`"differs":` + differs + `,"wrong_count":false,"reattested":` + did + `,"dry_run":false,"openvex_after":{"index":{"openvex":1,"rekor":[512399999]}},"rekor_retained":[],` +
			`"compiled":{"statements":14,"affected":1,"under_investigation":0,"lapsed":0}}`
	}
	skip := func(repo, digest string, openvex int, rekor string) string {
		return `{"repository":"` + repo + `","digest":"` + digest + `","skipped":"missing report: ` + arm + ` (linux/arm64)","openvex_before":{"index":{"openvex":` +
			strconv.Itoa(openvex) + `,"rekor":` + rekor + `}}}`
	}
	lines := []string{
		full(grafana, reattested, true),
		skip(grafana, skipped1, 1, "[512345678]"),
		full(valkey, unchanged, false),
		skip(valkey, skipped2, 2, "[512345678,512345690]"),
		skip(valkey, skipped0, 0, "[]"),
		skip(valkey, skippedU, -1, "[]"),
		`{"repository":"` + valkey + `","digest":"` + failed + `","failed":"compile","retries":0}`,
	}
	dir := t.TempDir()
	record := filepath.Join(dir, "reattest.jsonl")
	if err := os.WriteFile(record, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	digests := func() []rescan.SupportedDigest {
		return []rescan.SupportedDigest{
			{Repository: grafana, Digest: reattested},
			{Repository: grafana, Digest: skipped1},
			{Repository: valkey, Digest: unchanged},
			{Repository: valkey, Digest: skipped2},
			{Repository: valkey, Digest: skipped0},
			{Repository: valkey, Digest: skippedU},
			{Repository: valkey, Digest: failed},
		}
	}
	ds := digests()
	if err := LoadReattestRecord(record, ds); err != nil {
		t.Fatalf("every digest of the enumeration has its line: %v", err)
	}
	for _, c := range []struct {
		name, digest, attestation, failed string
	}{
		{"re-attested today", reattested, "attested", ""},
		{"skipped, the registry shows one OpenVEX attestation", skipped1, "attested earlier, not re-checked today", ""},
		{"unchanged today", unchanged, "attested", ""},
		{"skipped, the registry shows two", skipped2, "attested earlier, not re-checked today", ""},
		{"skipped, the registry shows none", skipped0, "not attested", ""},
		{"skipped, the registry could not say", skippedU, "not re-checked, attestation unknown", ""},
		{"failed, with the step that failed", failed, "not re-attested today", "compile"},
	} {
		t.Run(c.name, func(t *testing.T) {
			var got *rescan.SupportedDigest
			for i := range ds {
				if ds[i].Digest == c.digest {
					got = &ds[i]
				}
			}
			if got.Attestation != c.attestation || got.AttestationFailed != c.failed {
				t.Errorf("%s@%s: want attestation %q, failed %q; got %q, %q", got.Repository, c.digest, c.attestation, c.failed, got.Attestation, got.AttestationFailed)
			}
		})
	}

	// A digest of the enumeration the record has no line for: the error names it.
	short := filepath.Join(dir, "short.jsonl")
	if err := os.WriteFile(short, []byte(strings.Join(lines[:6], "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	err := LoadReattestRecord(short, digests())
	if err == nil {
		t.Fatalf("valkey@%s has no line in the record: an error, not a guess", failed)
	}
	if !strings.Contains(err.Error(), valkey+"@"+failed) {
		t.Errorf("the error names the digest without a line as repository@digest: %v", err)
	}

	// A skip line without openvex_before, the shape scripts/reattest.sh wrote
	// before PR C, says nothing of what the registry shows: the digest reads
	// "not re-checked, attestation unknown", never "not attested". It is the
	// same valkey digest whose skip line above shows 0.
	bare := filepath.Join(dir, "bare.jsonl")
	if err := os.WriteFile(bare, []byte(`{"repository":"`+valkey+`","digest":"`+skipped0+`","skipped":"missing report: `+arm+` (linux/arm64)"}`+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	one := []rescan.SupportedDigest{{Repository: valkey, Digest: skipped0}}
	if err := LoadReattestRecord(bare, one); err != nil {
		t.Fatalf("the digest has its line: %v", err)
	}
	if one[0].Attestation != "not re-checked, attestation unknown" || one[0].AttestationFailed != "" {
		t.Errorf("%s@%s, skipped without openvex_before: want attestation %q, failed %q; got %q, %q",
			valkey, skipped0, "not re-checked, attestation unknown", "", one[0].Attestation, one[0].AttestationFailed)
	}
}

// The catalogue page's inputs (Req 6.61; task 15.8).

func TestLoadDefinitions(t *testing.T) {
	dir := t.TempDir()
	tsv := "grafana\tactive\tghcr.io/acme/dhc/grafana\t13-alpine3.23,13.1.5-alpine3.23\n" +
		"valkey-compat\tinactive\tghcr.io/acme/dhc/valkey\t9-alpine3.23-compat\n" +
		"empty\tactive\tghcr.io/acme/dhc/empty\t\n"
	path := filepath.Join(dir, "definitions.tsv")
	if err := os.WriteFile(path, []byte(tsv), 0o644); err != nil {
		t.Fatal(err)
	}
	defs, err := LoadDefinitions(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(defs) != 3 || defs[0].Name != "grafana" || !defs[0].Active || defs[0].Repository != "ghcr.io/acme/dhc/grafana" || len(defs[0].Tags) != 2 || defs[0].Tags[1] != "13.1.5-alpine3.23" {
		t.Errorf("name, active flag, repository and tags per row, declared order: %+v", defs)
	}
	if defs[1].Active || defs[1].Tags[0] != "9-alpine3.23-compat" {
		t.Errorf("inactive reads as inactive: %+v", defs[1])
	}
	if len(defs[2].Tags) != 0 {
		t.Errorf("an empty tag list is empty, not one empty tag: %+v", defs[2])
	}
	if err := os.WriteFile(path, []byte("grafana\tmaybe\tghcr.io/acme/dhc/grafana\t13-alpine3.23\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadDefinitions(path); err == nil {
		t.Errorf("a flag other than active or inactive is an error, not a guess")
	}
	if err := os.WriteFile(path, []byte("grafana\tactive\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadDefinitions(path); err == nil {
		t.Errorf("a short row is an error")
	}
}

func TestLoadAdmission(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "verify-catalogue.json")
	doc := `{"control": "ghcr.io/acme/dhc/grafana@sha256:46", "resources": [
	  {"name": "admit-001", "ref": "ghcr.io/acme/dhc/grafana@sha256:aa", "tags": "13-alpine3.23", "result": "pass", "message": ""},
	  {"name": "admit-002", "ref": "ghcr.io/acme/dhc/valkey@sha256:bb", "tags": "9-alpine3.23", "result": "fail", "message": "no signature"},
	  {"name": "control-must-reject", "ref": "ghcr.io/acme/dhc/grafana@sha256:46", "tags": "(declared control)", "result": "fail", "message": ""}],
	  "failures": [], "warnings": []}`
	if err := os.WriteFile(path, []byte(doc), 0o644); err != nil {
		t.Fatal(err)
	}
	adm, err := LoadAdmission(path)
	if err != nil {
		t.Fatal(err)
	}
	if v, ok := adm["ghcr.io/acme/dhc/grafana@sha256:aa"]; !ok || !v {
		t.Errorf("a pass verdict reads as admitted: %+v", adm)
	}
	if v, ok := adm["ghcr.io/acme/dhc/valkey@sha256:bb"]; !ok || v {
		t.Errorf("a fail verdict reads as not admitted: %+v", adm)
	}
	if _, ok := adm["ghcr.io/acme/dhc/grafana@sha256:46"]; ok {
		t.Errorf("the control is the policy's proof, not a catalogue digest: %+v", adm)
	}
	if err := os.WriteFile(path, []byte("{"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadAdmission(path); err == nil {
		t.Errorf("a proof that does not parse is an error")
	}
}

// The provenance coverage the rescan measured (Req 2.29, 2.30; task 18.4):
// what scripts/check-provenance.sh printed on stdout, one line per reference.
func TestLoadProvenance(t *testing.T) {
	const (
		grafana = "ghcr.io/acme/dhc/grafana@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
		grafArm = "ghcr.io/acme/dhc/grafana@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
		valkey  = "ghcr.io/acme/dhc/valkey@sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
		valkArm = "ghcr.io/acme/dhc/valkey@sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
		reason  = "no attestation: gh attestation verify found none covered by the policy"
	)
	dir := t.TempDir()
	n := 0
	write := func(t *testing.T, content string) string {
		t.Helper()
		n++
		path := filepath.Join(dir, "provenance-"+strconv.Itoa(n)+".tsv")
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
		return path
	}
	absent := filepath.Join(dir, "absent.tsv")
	mixed := "covered\t" + valkey + "\n" +
		"uncovered\t" + valkArm + "\t" + reason + "\n" +
		"covered\t" + grafana + "\n" +
		"uncovered\t" + grafArm + "\t" + reason + "\n"

	read := []struct {
		name, mode, content string
		covered, total      int
		uncovered           []string
		json                string
	}{
		{"report, covered and uncovered mixed", "report", mixed, 2, 4, []string{valkArm, grafArm},
			`{"mode":"report","covered":2,"total":4,"uncovered":["` + valkArm + `","` + grafArm + `"]}`},
		{"required, the same file", "required", mixed, 2, 4, []string{valkArm, grafArm},
			`{"mode":"required","covered":2,"total":4,"uncovered":["` + valkArm + `","` + grafArm + `"]}`},
		{"required, all covered", "required", "covered\t" + grafana + "\ncovered\t" + grafArm + "\n", 2, 2, []string{},
			`{"mode":"required","covered":2,"total":2,"uncovered":[]}`},
		{"report, the one reference uncovered", "report", "uncovered\t" + grafana + "\t" + reason + "\n", 0, 1, []string{grafana},
			`{"mode":"report","covered":0,"total":1,"uncovered":["` + grafana + `"]}`},
	}
	for _, tc := range read {
		t.Run(tc.name, func(t *testing.T) {
			got, err := LoadProvenance(tc.mode, write(t, tc.content))
			if err != nil {
				t.Fatalf("what the check printed is read: %v", err)
			}
			if got == nil {
				t.Fatalf("mode %s reads the file; got no result", tc.mode)
			}
			if got.Mode != tc.mode || got.Covered != tc.covered || got.Total != tc.total {
				t.Errorf("mode %s, %d of %d covered; got %+v", tc.mode, tc.covered, tc.total, *got)
			}
			if got.Uncovered == nil || !slices.Equal(got.Uncovered, tc.uncovered) {
				t.Errorf("the uncovered references in file order, empty and not nil when there are none: want %q, got %#v", tc.uncovered, got.Uncovered)
			}
			if data, err := json.Marshal(got); err != nil || string(data) != tc.json {
				t.Errorf("the published form:\nwant %s\n got %s (%v)", tc.json, data, err)
			}
		})
	}

	off := []struct{ name, file string }{
		{"off, a path that does not exist", absent},
		{"off, the empty path", ""},
		{"off, a file with lines is not read", write(t, mixed)},
		{"off, a file that would not parse is not read", write(t, "nonsense\n")},
	}
	for _, tc := range off {
		t.Run(tc.name, func(t *testing.T) {
			got, err := LoadProvenance("off", tc.file)
			if err != nil {
				t.Fatalf("with the mode off nothing is read, so nothing can fail: %v", err)
			}
			if got == nil {
				t.Fatalf("the mode off is a result of its own (Req 2.30), not an absent one")
			}
			if got.Mode != "off" || got.Covered != 0 || got.Total != 0 || got.Uncovered == nil || len(got.Uncovered) != 0 {
				t.Errorf("off: nothing verified, 0 of 0, an empty list that is not nil; got %#v", *got)
			}
			if data, err := json.Marshal(got); err != nil || string(data) != `{"mode":"off","covered":0,"total":0,"uncovered":[]}` {
				t.Errorf("the published form of off: %s (%v)", data, err)
			}
		})
	}

	for _, file := range []string{absent, "", write(t, mixed), write(t, "nonsense\n")} {
		if got, err := LoadProvenance("", file); got != nil || err != nil {
			t.Errorf("no mode given (file %q): nil and no error, nothing read; got %+v, %v", file, got, err)
		}
	}

	for _, word := range []string{"REPORT", "on", "Off", "require", "enforced"} {
		got, err := LoadProvenance(word, write(t, mixed))
		if err == nil {
			t.Errorf("mode %q is none of off, report, required: an error, not a guess; got %+v", word, got)
			continue
		}
		if got != nil {
			t.Errorf("mode %q: no result beside the error; got %+v", word, *got)
		}
		if !strings.Contains(err.Error(), strconv.Quote(word)) {
			t.Errorf("mode %q: the error holds the word, quoted: %v", word, err)
		}
	}

	good := "covered\t" + grafana + "\n"
	bad := []struct {
		name, mode, content string
		line                int // the bad line's number, 0 when the file as a whole is at fault
	}{
		{"an empty file", "report", "", 0},
		{"an empty file, required", "required", "", 0},
		{"a file of one line end", "report", "\n", 0},
		{"a first field that is neither word", "report", good + good + "maybe\t" + valkey + "\n" + good, 3},
		{"a first field in another case", "required", good + "Covered\t" + valkey + "\n", 2},
		{"a first field with a blank before it", "report", " covered\t" + valkey + "\n", 1},
		{"a covered line with a third field", "report", good + "covered\t" + valkey + "\t" + reason + "\n" + good, 2},
		{"an uncovered line without a third field", "report", good + good + "uncovered\t" + valkey + "\n", 3},
		{"an uncovered line without a third field, required", "required", "uncovered\t" + valkey + "\n" + good, 1},
		{"a covered line without a reference", "report", good + "covered\n" + good, 2},
		{"a covered line with an empty reference", "report", good + "covered\t\n", 2},
		{"an uncovered line with an empty reference", "report", good + good + good + "uncovered\t\t" + reason + "\n", 4},
		{"the fields separated by blanks", "report", good + "uncovered " + valkey + " " + reason + "\n", 2},
		{"a blank line in the middle", "report", good + "\n" + good, 2},
		{"a blank line in the middle, required", "required", good + good + "\n" + "uncovered\t" + valkey + "\t" + reason + "\n", 3},
	}
	for _, tc := range bad {
		t.Run(tc.name, func(t *testing.T) {
			path := write(t, tc.content)
			got, err := LoadProvenance(tc.mode, path)
			if err == nil {
				t.Fatalf("an error, not a coverage read past it; got %+v", got)
			}
			if got != nil {
				t.Errorf("never a partial result beside an error; got %+v", *got)
			}
			if !strings.Contains(err.Error(), path) {
				t.Errorf("the error names the file %s: %v", path, err)
			}
			rest := strings.ReplaceAll(err.Error(), path, "")
			if tc.line != 0 && !regexp.MustCompile(`\b`+strconv.Itoa(tc.line)+`\b`).MatchString(rest) {
				t.Errorf("the error names line %d: %v", tc.line, err)
			}
		})
	}
	for _, mode := range []string{"report", "required"} {
		got, err := LoadProvenance(mode, "")
		if err == nil || got != nil {
			t.Errorf("mode %s without a file: an error and no result; got %+v, %v", mode, got, err)
		}
		got, err = LoadProvenance(mode, absent)
		if err == nil || got != nil {
			t.Errorf("mode %s with a file that does not exist: an error and no result; got %+v, %v", mode, got, err)
		} else if !strings.Contains(err.Error(), absent) {
			t.Errorf("mode %s: the error names the file %s: %v", mode, absent, err)
		}
	}
}

func TestLoadExpiries(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "accepted-risk.txt")
	report := "lint-accepted-risk: 13 entries\n" +
		"::warning file=triage/accepted-risk/grafana.yaml,line=12::risk treatment: CVE-2026-1 expires in 9 days (2026-09-18) \u2014 owner mm-weber\n" +
		"::error file=triage/accepted-risk/valkey.yaml,line=4::risk treatment (Req 6.11): CVE-2026-2 has lapsed: expired_at 2026-09-01 is the first day without coverage, Trivy already counts this finding again, so re-decide the risk or drop the entry\n" +
		"::error file=triage/accepted-risk/grafana.yaml,line=30::risk treatment (Req 6.7): decided_at is missing\n" +
		"all good otherwise\n"
	if err := os.WriteFile(path, []byte(report), 0o644); err != nil {
		t.Fatal(err)
	}
	ex, err := LoadExpiries(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(ex) != 2 {
		t.Fatalf("only the lapsing and lapsed lines, keyed by the exception file's definition: %+v", ex)
	}
	if ex[0].Definition != "grafana" || ex[0].Lapsed || ex[0].Message != "CVE-2026-1 expires in 9 days (2026-09-18) \u2014 owner mm-weber" {
		t.Errorf("a warning is a lapsing exception with the lint's own words: %+v", ex[0])
	}
	if ex[1].Definition != "valkey" || !ex[1].Lapsed || !strings.HasPrefix(ex[1].Message, "CVE-2026-2 has lapsed: expired_at 2026-09-01 is the first day without coverage") {
		t.Errorf("a line that says \"has lapsed\" is a lapsed exception with the lint's own words: %+v", ex[1])
	}
	if _, err := LoadExpiries(filepath.Join(dir, "absent.txt")); err == nil {
		t.Errorf("an absent report is an error, not an empty list")
	}
}

func TestCountSuperseded(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "enumeration.tsv")
	tsv := "r\t1.0\tsha256:a\tlinux/amd64\tsha256:a1\tsuperseded\n" +
		"r\t1.0\tsha256:a\tlinux/arm64\tsha256:a2\tsuperseded\n" +
		"r\t1.1\tsha256:b\tlinux/amd64\tsha256:b1\tsupported\n" +
		"r\t0.9\tsha256:c\t-\tsha256:c\tsuperseded\n"
	if err := os.WriteFile(path, []byte(tsv), 0o644); err != nil {
		t.Fatal(err)
	}
	n, err := CountSuperseded(path)
	if err != nil {
		t.Fatal(err)
	}
	if n != 2 {
		t.Errorf("superseded tags counted once whatever their platforms: got %d", n)
	}
	if _, err := CountSuperseded(filepath.Join(dir, "absent.tsv")); err == nil {
		t.Errorf("an absent enumeration is an error")
	}
}

// A failed line for a digest no supported release points at sets nothing on
// the supported digest of the same repository (Req 6.52, FR-2; slice 1.3c).
// The record covers every tag-referenced digest, older releases included, and
// on 2026-12-11 four of the six failed digests of the first attempt were older
// Grafana and cert-manager digests while only one supported digest failed. The
// older digest's line comes last, so a record matched by repository alone
// would let it mark the supported digest as failed.
func TestLoadReattestRecord_FailedLineOfAnOlderDigestSetsNothing(t *testing.T) {
	const (
		grafana   = "ghcr.io/mm-weber/dhc/grafana"
		supported = "sha256:4c1d2acf6fbf654a3289b370f2891c1869d9b0f82bb4c9a2e18e859e578a86cd"
		older     = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
	)
	lines := []string{
		`{"repository":"` + grafana + `","digest":"` + supported + `","status":"supported","reattested":true,"differs":true,"retries":0}`,
		`{"repository":"` + grafana + `","digest":"` + older + `","failed":"scan report attestation","retries":0}`,
	}
	record := filepath.Join(t.TempDir(), "reattest.jsonl")
	if err := os.WriteFile(record, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	ds := []rescan.SupportedDigest{{Repository: grafana, Digest: supported}}
	if err := LoadReattestRecord(record, ds); err != nil {
		t.Fatalf("the supported digest has its line: %v", err)
	}
	if ds[0].Attestation != rescan.DigestAttested || ds[0].AttestationFailed != "" {
		t.Errorf("%s@%s, re-attested, with a failed line for the older %s: want attestation %q, failed %q; got %q, %q",
			grafana, supported, older, rescan.DigestAttested, "", ds[0].Attestation, ds[0].AttestationFailed)
	}
}

// The scan report attested to a platform manifest before today, read from the
// bare vuln predicate scripts/read-earlier-reports.sh writes per manifest
// (Req 6.58, FR-3; slice 1.5b). The predicate's shape is the one measured on a
// real attestation on 2026-12-18
// (data/per-digest-lifecycle-2026-12-18/grafana-b2ce-vuln-predicate-fields.json):
// scanner.version, scanner.db.version (the database's update time),
// scanner.result (the whole Trivy report) and metadata.scanFinishedOn (the
// time the signed record was made).
func TestLoadEarlier(t *testing.T) {
	const (
		hex        = "b2ce3f12aabe499707298e184b631a12571b2bc29abe34c94865be976713e3e3"
		artifact   = "ghcr.io/acme/dhc/grafana@sha256:" + hex
		dbUpdated  = "2026-12-15T01:13:46.649904606Z"
		attestedAt = "2026-12-15T02:13:36.914014438Z"
	)
	predicate := `{"scanner":{"uri":"pkg:github/aquasecurity/trivy@0.77.0","version":"0.77.0",` +
		`"db":{"uri":"ghcr.io/aquasecurity/trivy-db:2","version":"` + dbUpdated + `"},` +
		`"result":{"SchemaVersion":2,"CreatedAt":"2026-12-15T02:05:34.148721006Z","ArtifactName":"` + artifact + `",` +
		`"Trivy":{"Version":"0.77.0"},"Results":[{"Target":"usr/share/grafana/bin/grafana","Vulnerabilities":[` +
		`{"VulnerabilityID":"CVE-2026-56852","PkgName":"stdlib","InstalledVersion":"v1.26.4","Severity":"HIGH"}]}]}},` +
		`"metadata":{"scanStartedOn":"` + attestedAt + `","scanFinishedOn":"` + attestedAt + `"}}`
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "sha256-"+hex+".vuln.json"), []byte(predicate), 0o644); err != nil {
		t.Fatal(err)
	}
	earlier, err := LoadEarlier(dir)
	if err != nil {
		t.Fatalf("a predicate as attested is read: %v", err)
	}
	if len(earlier) != 1 {
		t.Fatalf("one file, one entry; got %+v", earlier)
	}
	got, ok := earlier["sha256:"+hex]
	if !ok {
		t.Fatalf("the entry is keyed by the manifest digest sha256:%s, from the file name; got %+v", hex, earlier)
	}
	if got.Report.ArtifactName != artifact {
		t.Errorf("the report is scanner.result: want ArtifactName %q, got %q", artifact, got.Report.ArtifactName)
	}
	if len(got.Report.Results) != 1 || len(got.Report.Results[0].Vulnerabilities) != 1 ||
		got.Report.Results[0].Vulnerabilities[0].VulnerabilityID != "CVE-2026-56852" {
		t.Errorf("the report's one finding is CVE-2026-56852; got %+v", got.Report.Results)
	}
	if got.Scanner.Version != "0.77.0" {
		t.Errorf("the scanner version is scanner.version: want %q, got %q", "0.77.0", got.Scanner.Version)
	}
	if got.Scanner.DBUpdatedAt != dbUpdated {
		t.Errorf("the database's update time is scanner.db.version: want %q, got %q", dbUpdated, got.Scanner.DBUpdatedAt)
	}
	if got.AttestedAt != attestedAt {
		t.Errorf("the time the signed record was made is metadata.scanFinishedOn: want %q, got %q", attestedAt, got.AttestedAt)
	}
}

// TestLoadEarlier_RefusesAFileThatDoesNotParse guards that a predicate cut
// off is an error naming the file, never skipped: a read made through
// verification that does not parse is a fault to see, and a skipped file
// would let the lifecycle keep closes for no reason shown (Req 6.58, FR-3;
// slice 1.5b2). A directory that does not exist is no error and gives an
// empty map.
func TestLoadEarlier_RefusesAFileThatDoesNotParse(t *testing.T) {
	const hex = "b2ce3f12aabe499707298e184b631a12571b2bc29abe34c94865be976713e3e3"
	name := "sha256-" + hex + ".vuln.json"
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(`{"scanner":`), 0o644); err != nil {
		t.Fatal(err)
	}
	earlier, err := LoadEarlier(dir)
	if err == nil {
		t.Fatalf("a predicate cut off is an error, not skipped; got no error and %+v", earlier)
	}
	if !strings.Contains(err.Error(), name) {
		t.Errorf("the error names the file %s; got %q", name, err.Error())
	}

	none, err := LoadEarlier(filepath.Join(t.TempDir(), "none"))
	if err != nil {
		t.Fatalf("a directory that does not exist is no error; got %v", err)
	}
	if len(none) != 0 {
		t.Errorf("a directory that does not exist gives an empty map; got %+v", none)
	}
}

// TestLoadReattestRecord_RefusesALineCutOff guards that a record whose last
// line is cut off, as a re-attestation cancelled mid-write leaves it, is an
// error naming the file and the line number, never read as far as it goes
// (Req 6.54; track per-digest-lifecycle_20261218, slice 1.5e1). The lifecycle
// command prints that error by name and stops before it writes any action.
func TestLoadReattestRecord_RefusesALineCutOff(t *testing.T) {
	const (
		grafana = "ghcr.io/acme/dhc/grafana"
		whole   = "sha256:9f8ebabb37c65b116004c1cce0c678894d647a1c4cf4a8e282fd5f42c381a65e"
		cutOff  = "sha256:4c1d2acf6fbf654a3289b370f2891c1869d9b0f82bb4c9a2e18e859e578a86cd"
	)
	lines := []string{
		`{"repository":"` + grafana + `","digest":"` + whole + `","reattested":true,"retries":0}`,
		`{"repository":"` + grafana + `","digest":"sha256:4c1d`,
	}
	record := filepath.Join(t.TempDir(), "reattest.jsonl")
	if err := os.WriteFile(record, []byte(strings.Join(lines, "\n")), 0o644); err != nil {
		t.Fatal(err)
	}
	ds := []rescan.SupportedDigest{{Repository: grafana, Digest: whole}, {Repository: grafana, Digest: cutOff}}
	err := LoadReattestRecord(record, ds)
	if err == nil {
		t.Fatalf("a record whose last line is cut off is an error; got none, with %+v", ds)
	}
	if !strings.Contains(err.Error(), record) || !strings.Contains(err.Error(), ":2:") {
		t.Errorf("the error names the record and its line 2 as %q; got %q", record+":2:", err.Error())
	}
}

// Req 6.79: no record file on a fetched status branch is a first run. One that
// cannot be read is no record, and says why.
func TestLoadSeen(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "seen-versions.json")
	write := func(content string) {
		t.Helper()
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	// notRead holds what is no record: no state, the reason, and nothing else.
	notRead := func(name, got string, seen rescan.SeenBefore, note string) {
		t.Helper()
		if seen.State != "" || seen.Why != got || note != got || len(seen.Record.Entries) != 0 {
			t.Errorf("%s: %+v, note %q, want no state and %q for both", name, seen, note, got)
		}
	}

	if seen, note := LoadSeen(""); seen.State != "" || seen.Why != "no --seen-previous was given" || note != "" {
		t.Errorf("no path: %+v, note %q", seen, note)
	}
	if seen, note := LoadSeen(path); seen.State != rescan.SeenNone || seen.Why != "" || note != "" {
		t.Errorf("no file: %+v, note %q, want state %q", seen, note, rescan.SeenNone)
	}
	write(`{"schema_version":1,"reports_at":"2026-09-04T06:20:00Z","entries":[]}`)
	seen, note := LoadSeen(path)
	if seen.State != rescan.SeenRead || seen.Record.SchemaVersion != 1 || seen.Record.ReportsAt != "2026-09-04T06:20:00Z" || seen.Why != "" || note != "" {
		t.Errorf("a record: %+v, note %q", seen, note)
	}
	write(`{"schema_version":2}`)
	seen, note = LoadSeen(path)
	notRead("another schema_version", "seen-versions.json: schema_version is 2, not 1", seen, note)

	// A folder where the file should be: it is there and cannot be read.
	if err := os.Remove(path); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(path, 0o755); err != nil {
		t.Fatal(err)
	}
	seen, note = LoadSeen(path)
	if !strings.HasPrefix(seen.Why, "seen-versions.json: ") {
		t.Errorf("a folder: why %q, want it to start with the file's name", seen.Why)
	}
	notRead("a folder", seen.Why, seen, note)
}
