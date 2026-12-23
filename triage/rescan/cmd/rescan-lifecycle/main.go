// Command rescan-lifecycle decides, on today's evidence, which cve issues
// close and with which graded label, and which closed ones reopen (task
// 10.6; Req 6.52 to 6.57). Glue around the tested rescan package: read the
// issues gh listed, the supported set's reports, the verified SBOMs, the
// scanner version and the VEX sources; call Lifecycle; write the actions.
// The gh calls that apply them live in rescan.yml.
//
// Usage:
//
//	rescan-lifecycle --enumeration <tsv> --reports <dir> --sboms <dir> --issues <json> \
//	  --aperture CRITICAL,HIGH [--scanner trivy-version.json] [--vex-dir triage/vex] \
//	  --reattest-record reattest.jsonl [--earlier <dir>] --evidence-lines <n> --out actions.json
//
// --issues is `gh issue list --state all --label cve --json number,state,body,labels`.
// --sboms holds fetch-sboms.sh's output, sha256-<manifest hex>.cdx.json.
// --reattest-record is scripts/reattest.sh's reattest.jsonl: each digest's
// attestation is read from its own line (F69, Req 6.64), a digest of the
// enumeration with no line is an error naming it. It is required: without it
// no attested evidence is known, so the actions are withheld (no actions.json).
// --earlier holds scripts/read-earlier-reports.sh's output,
// sha256-<manifest hex>.vuln.json: the scan report attested to a manifest
// before today, read through verification (Req 6.58; FR-3). Without it no
// earlier report is read. --evidence-lines is the most evidence lines a comment
// on a closed or reopened issue shows (triage-policy.sh comment-evidence-lines;
// Req 6.72). The closing line counts the held actions too: the
// ones kept because evidence on a manifest was missing today (FR-4), and
// each held action gets its own `::error::issue lifecycle: #<n> (<id>) held:
// <reason>` line, naming the manifests, so the GitHub log shows it as an
// annotation (Req 6.63). The exit stays 0: on such a day the run is already
// failed by the re-attestation step.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/mm-weber/dhc-pipeline/triage/rescan"
	"github.com/mm-weber/dhc-pipeline/triage/rescan/cmd/internal/inputs"
)

func main() {
	enumeration := flag.String("enumeration", "", "the rescan's enumeration.tsv (required)")
	reportsDir := flag.String("reports", "", "supported-set scan reports (rescan-out/trivy) (required)")
	sbomsDir := flag.String("sboms", "", "verified CycloneDX SBOMs, sha256-<hex>.cdx.json (fetch-sboms.sh) (required)")
	issuesFile := flag.String("issues", "", "gh issue list --json number,state,body,labels (required)")
	scannerFile := flag.String("scanner", "", "trivy version --format json (required) (Req 6.52 names the versions)")
	vexDir := flag.String("vex-dir", "", "the OpenVEX source directory, to name covering statements by file (required), absolute (the binary runs under go -C)")
	labelsFile := flag.String("labels", "", "the policy's resolved labels, grade -> {name,...} JSON (triage-policy.sh resolved-labels) (optional)")
	apertureFlag := flag.String("aperture", "", "decision aperture, comma-separated severities in rank order (required)")
	reattestRecord := flag.String("reattest-record", "", "scripts/reattest.sh's reattest.jsonl; each digest's attestation is read from its line, a digest without one is an error (required; F69, Req 6.64)")
	earlierDir := flag.String("earlier", "", "scan reports attested before today, sha256-<hex>.vuln.json (scripts/read-earlier-reports.sh) (optional; Req 6.58, FR-3)")
	evidenceLines := flag.Int("evidence-lines", 0, "the most evidence lines a comment shows, at least 1 (triage-policy.sh comment-evidence-lines) (required; Req 6.72)")
	flag.String("evidence-dir", "", "where to write evidence/<issue number>.json for each close and reopen (required; Req 6.72)")
	outFile := flag.String("out", "", "where to write actions.json (required)")
	flag.Parse()
	for _, req := range []struct{ name, value string }{{"--enumeration", *enumeration}, {"--reports", *reportsDir}, {"--sboms", *sbomsDir},
		{"--issues", *issuesFile}, {"--scanner", *scannerFile}, {"--vex-dir", *vexDir}, {"--aperture", *apertureFlag},
		{"--reattest-record", *reattestRecord}, {"--out", *outFile}} {
		if req.value == "" {
			fatal(req.name + " is required")
		}
	}
	if *evidenceLines < 1 {
		fatal("--evidence-lines is required, a whole number of at least 1")
	}

	digests, err := inputs.LoadSupported(*enumeration, *reportsDir)
	if err != nil {
		fatal(err.Error())
	}
	if err := inputs.LoadReattestRecord(*reattestRecord, digests); err != nil {
		fatal("reattest-record: " + err.Error())
	}
	data, err := os.ReadFile(*issuesFile)
	if err != nil {
		fatal("issues: " + err.Error())
	}
	issues, err := rescan.ParseIssuesJSON(data)
	if err != nil {
		fatal("issues: " + err.Error())
	}
	in := rescan.LifecycleInputs{
		Aperture:   strings.Split(*apertureFlag, ","),
		Issues:     issues,
		Digests:    digests,
		SBOMs:      map[string][]rescan.SBOMComponent{},
		VEXSources: map[string][]string{},

		EvidenceLines: *evidenceLines,
	}
	if *earlierDir != "" {
		if in.Earlier, err = inputs.LoadEarlier(*earlierDir); err != nil {
			fatal("earlier: " + err.Error())
		}
	}
	files, _ := filepath.Glob(filepath.Join(*sbomsDir, "sha256-*.cdx.json"))
	for _, f := range files {
		data, err := os.ReadFile(f)
		if err != nil {
			fatal(err.Error())
		}
		cs, err := rescan.ParseCycloneDX(data)
		if err != nil {
			fatal(fmt.Sprintf("%s: %v", f, err))
		}
		hex := strings.TrimSuffix(strings.TrimPrefix(filepath.Base(f), "sha256-"), ".cdx.json")
		in.SBOMs["sha256:"+hex] = cs
	}
	data, err = os.ReadFile(*scannerFile)
	if err != nil {
		fatal("scanner: " + err.Error())
	}
	if in.Scanner, err = rescan.ParseScanner(data); err != nil {
		fatal("scanner: " + err.Error())
	}
	if *labelsFile != "" {
		data, err := os.ReadFile(*labelsFile)
		if err != nil {
			fatal("labels: " + err.Error())
		}
		var declared map[string]struct {
			Name string `json:"name"`
		}
		if err := json.Unmarshal(data, &declared); err != nil {
			fatal("labels: " + err.Error())
		}
		in.Labels = map[string]string{}
		for grade, l := range declared {
			in.Labels[grade] = l.Name
		}
	}
	sources, _ := filepath.Glob(filepath.Join(*vexDir, "*.json"))
	if len(sources) == 0 {
		warn("no OpenVEX source under %s: covering statements will be named by the applied document only", *vexDir)
	}
	for _, f := range sources {
		data, err := os.ReadFile(f)
		if err != nil {
			warn("%s: %v (not named as a source)", f, err)
			continue
		}
		doc, err := rescan.ParseVEX(data)
		if err != nil {
			warn("%s: %v (not named as a source)", f, err)
			continue
		}
		seen := map[string]bool{}
		for _, st := range doc.Statements {
			if id := st.Vulnerability.Name; id != "" && !seen[id] {
				seen[id] = true
				in.VEXSources[id] = append(in.VEXSources[id], f)
			}
		}
	}

	actions := rescan.Lifecycle(in)
	out, err := json.MarshalIndent(actions, "", "  ")
	if err != nil {
		fatal(err.Error())
	}
	if err := os.WriteFile(*outFile, append(out, '\n'), 0o644); err != nil {
		fatal(err.Error())
	}
	fmt.Printf("rescan-lifecycle: %d issue(s) examined over %d supported digest(s), %d SBOM(s): close %d, reopen %d, keep %d, held %d\n",
		len(issues), len(digests), len(in.SBOMs), len(actions.Close), len(actions.Reopen), len(actions.Kept), len(actions.Held))
	for _, h := range actions.Held {
		fmt.Printf("::error::issue lifecycle: #%d (%s) held: %s\n", h.Number, h.ID, h.Reason)
	}
}

func warn(format string, a ...any) { fmt.Fprintf(os.Stderr, "rescan-lifecycle: "+format+"\n", a...) }

func fatal(msg string) {
	fmt.Fprintln(os.Stderr, "rescan-lifecycle: "+msg)
	os.Exit(1)
}
