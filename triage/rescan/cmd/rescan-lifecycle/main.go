// Command rescan-lifecycle decides, on today's evidence, which cve issues
// close and with which graded label, and which closed ones reopen (task
// 10.6; Req 6.52 to 6.57). Glue around the tested rescan package: read the
// issues gh listed, the supported set's reports, the verified SBOMs, the
// scanner version and the VEX sources; call Lifecycle; write the actions.
// The gh calls that apply them live in scripts/lifecycle-apply.sh.
//
// Usage:
//
//	rescan-lifecycle --enumeration <tsv> --reports <dir> --sboms <dir> --issues <json> \
//	  --aperture CRITICAL,HIGH [--scanner trivy-version.json] [--vex-dir triage/vex] \
//	  --reattest-record reattest.jsonl [--earlier <dir>] --evidence-lines <n> \
//	  [--control-dir <dir>] [--seen-previous <file>] [--seen-out <file>] \
//	  --evidence-dir <dir> --out actions.json
//	rescan-lifecycle <the same inputs> --control-dir <dir> --control-plan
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
// Req 6.72). --evidence-dir is where evidence/<issue number>.json goes, the
// whole evidence of one close or reopen; actions.json names each file and its
// sha256 (Req 6.72). The files are written first, so a failed write leaves no
// actions.json naming a missing file. The closing line counts the held actions too: the
// ones kept because evidence on a manifest was missing today (FR-4), and
// each held action gets its own `::error::issue lifecycle: #<n> (<id>) held:
// <reason>` line, naming the manifests, so the GitHub log shows it as an
// annotation (Req 6.63). The exit stays 0: on such a day the run is already
// failed by the re-attestation step.
//
// A close on absence rests on the scanner's answers (Req 6.78), so a rescan
// runs this twice. With --control-plan it only writes the documents it wants
// asked, to --control-dir as <issue>/<manifest hex>.cdx.json, and decides
// nothing; --evidence-dir and --out are not needed. scripts/control-check.sh
// puts the answers beside them. The second run, without --control-plan, reads
// them and decides: a close without its answer is held, and an answer that
// cannot count is named in an '::error::control check:' line.
//
// --seen-previous is seen-versions.json as the run before left it on the status
// branch, --seen-out where the day's is written, after actions.json (Req 6.79).
// No file at --seen-previous is a first run. Without the flag, or with a file
// that is no record, every close that could read fixed is held and no record is
// written; such a file is named in an '::error::seen versions:' line.
package main

import (
	"crypto/sha256"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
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
	evidenceDir := flag.String("evidence-dir", "", "where to write evidence/<issue number>.json for each close and reopen (required; Req 6.72)")
	outFile := flag.String("out", "", "where to write actions.json (required)")
	controlDir := flag.String("control-dir", "", "where the control documents and the scanner's answers to them lie (optional; without it every close that needs an answer is held; Req 6.78)")
	controlPlan := flag.Bool("control-plan", false, "only write the documents to be asked to --control-dir and decide nothing (Req 6.78)")
	seenPrevious := flag.String("seen-previous", "", "the record of the versions reported, as the run before left it; no file there is a first run (optional; without the flag every close that needs the record is held; Req 6.79)")
	seenOut := flag.String("seen-out", "", "where to write the day's record (optional; Req 6.79)")
	flag.Parse()
	type required struct{ name, value string }
	needed := []required{{"--enumeration", *enumeration}, {"--reports", *reportsDir}, {"--sboms", *sbomsDir},
		{"--issues", *issuesFile}, {"--scanner", *scannerFile}, {"--vex-dir", *vexDir}, {"--aperture", *apertureFlag},
		{"--reattest-record", *reattestRecord}}
	if *controlPlan {
		needed = append(needed, required{"--control-dir", *controlDir})
	} else {
		needed = append(needed, required{"--evidence-dir", *evidenceDir}, required{"--out", *outFile})
	}
	for _, req := range needed {
		if req.value == "" {
			fatal(req.name + " is required")
		}
	}
	if *evidenceLines < 1 {
		fatal("--evidence-lines is required, a whole number of at least 1")
	}
	// Before anything can fail: what an earlier run left is never read as today's.
	if *controlPlan {
		if err := clearControl(*controlDir); err != nil {
			fatal("control-dir: " + err.Error())
		}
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

	if !*controlPlan && *controlDir != "" {
		var notes []string
		if in.Control, notes, err = inputs.LoadControl(*controlDir, in.Scanner); err != nil {
			fatal("control-dir: " + err.Error())
		}
		for _, note := range notes {
			// A workflow command ends at the newline.
			fmt.Printf("::error::control check: %s\n", strings.ReplaceAll(note, "\n", " "))
		}
	}

	// The documents asked do not depend on the record, so plan mode reads none.
	if !*controlPlan {
		var note string
		if in.Seen, note = inputs.LoadSeen(*seenPrevious); note != "" {
			fmt.Printf("::error::seen versions: %s; no close that could read fixed is graded and the file is left as it is until it is put back or removed (Req 6.79)\n", note)
		}
	}

	actions := rescan.Lifecycle(in)
	if *controlPlan {
		if err := writeDocuments(*controlDir, actions.Checks); err != nil {
			fatal("control-dir: " + err.Error())
		}
		fmt.Printf("rescan-lifecycle: %d control document(s) written under %s\n", len(actions.Checks), *controlDir)
		return
	}
	for i := range actions.Close {
		a := &actions.Close[i]
		if a.EvidenceFile, err = writeEvidence(*evidenceDir, a.Evidence); err != nil {
			fatal("evidence: " + err.Error())
		}
	}
	for i := range actions.Reopen {
		a := &actions.Reopen[i]
		if a.EvidenceFile, err = writeEvidence(*evidenceDir, a.Evidence); err != nil {
			fatal("evidence: " + err.Error())
		}
	}
	out, err := json.MarshalIndent(actions, "", "  ")
	if err != nil {
		fatal(err.Error())
	}
	if err := os.WriteFile(*outFile, append(out, '\n'), 0o644); err != nil {
		fatal(err.Error())
	}
	// After actions.json: a record is kept only of a day that was decided.
	if actions.Seen != nil && *seenOut != "" {
		if err := writeSeen(*seenOut, actions.Seen); err != nil {
			fatal("seen-out: " + err.Error())
		}
	}
	fmt.Printf("rescan-lifecycle: %d issue(s) examined over %d supported digest(s), %d SBOM(s): close %d, reopen %d, keep %d, held %d\n",
		len(issues), len(digests), len(in.SBOMs), len(actions.Close), len(actions.Reopen), len(actions.Kept), len(actions.Held))
	for _, h := range actions.Held {
		fmt.Printf("::error::issue lifecycle: #%d (%s) held: %s\n", h.Number, h.ID, h.Reason)
	}
}

// ownControlFile is a file the control check leaves under --control-dir, by its
// path from there: the documents, and scripts/control-check.sh's answers, whole
// or half written.
var ownControlFile = regexp.MustCompile(`^(scanner\.json|pairs\.answer\.json(\.part)?|[0-9]+/[0-9a-f]+\.(cdx\.json|answer\.json(\.part)?))$`)

// clearControl makes dir and removes what an earlier run left in it: an old
// answer beside a document written now would be read as given on it. Only our
// own files go, and a folder only when that emptied it, so a mistyped path
// costs no other file.
func clearControl(dir string) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}
	for _, e := range entries {
		if !e.IsDir() {
			if ownControlFile.MatchString(e.Name()) {
				if err := os.Remove(filepath.Join(dir, e.Name())); err != nil {
					return err
				}
			}
			continue
		}
		if strings.Trim(e.Name(), "0123456789") != "" {
			continue // no issue's folder
		}
		folder := filepath.Join(dir, e.Name())
		files, err := os.ReadDir(folder)
		if err != nil {
			return err
		}
		removed := 0
		for _, f := range files {
			if f.IsDir() || !ownControlFile.MatchString(e.Name()+"/"+f.Name()) {
				continue
			}
			if err := os.Remove(filepath.Join(folder, f.Name())); err != nil {
				return err
			}
			removed++
		}
		if removed > 0 && removed == len(files) {
			if err := os.Remove(folder); err != nil {
				return err
			}
		}
	}
	return nil
}

// writeDocuments writes each document to be asked where its answer is looked
// for, <dir>/<issue>/<manifest hex>.cdx.json.
func writeDocuments(dir string, checks []rescan.ControlCheck) error {
	for _, c := range checks {
		file := filepath.Join(dir, c.Key()+".cdx.json")
		if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(file, c.Document, 0o644); err != nil {
			return err
		}
	}
	return nil
}

// writeEvidence writes one action's evidence to evidence/<issue number>.json
// under dir and returns how actions.json names it (Req 6.72).
func writeEvidence(dir string, e rescan.Evidence) (rescan.EvidenceFile, error) {
	data, err := json.MarshalIndent(e, "", "  ")
	if err != nil {
		return rescan.EvidenceFile{}, err
	}
	data = append(data, '\n')
	path := fmt.Sprintf("evidence/%d.json", e.Issue)
	file := filepath.Join(dir, path)
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return rescan.EvidenceFile{}, err
	}
	if err := os.WriteFile(file, data, 0o644); err != nil {
		return rescan.EvidenceFile{}, err
	}
	return rescan.EvidenceFile{Path: path, SHA256: fmt.Sprintf("%x", sha256.Sum256(data))}, nil
}

// writeSeen writes the day's record of the versions reported (Req 6.79). It
// makes the folder itself: a day without a close or a reopen has no evidence
// file that would have made it.
func writeSeen(path string, record *rescan.SeenRecord) error {
	data, err := json.MarshalIndent(record, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, append(data, '\n'), 0o644)
}

func warn(format string, a ...any) { fmt.Fprintf(os.Stderr, "rescan-lifecycle: "+format+"\n", a...) }

func fatal(msg string) {
	fmt.Fprintln(os.Stderr, "rescan-lifecycle: "+msg)
	os.Exit(1)
}
