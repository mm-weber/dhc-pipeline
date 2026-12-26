// Command rescan-status computes the clocks over the supported set and
// renders the status issue (task 10.4; Req 6.46, 6.47). It is glue around the
// tested rescan package: read the rescan's outputs by their naming, call
// BuildStatus, write metrics.json and the issue body. Reading the previous
// status issue and publishing the new one live in rescan.yml.
//
// Usage:
//
//	rescan-status --enumeration <tsv> --reattest <dir> [--reattest-record reattest.jsonl] --reports <dir> \
//	  --aperture CRITICAL,HIGH --ceilings CRITICAL=30,HIGH=90 --kev-ceiling 14 \
//	  --support '{"supported_set": "...", "superseded": "..."}' \
//	  [--kev f] [--previous metrics.json | --previous-dir <dir> [--previous-body issue.md] | --previous-body issue.md] [--today YYYY-MM-DD] [--run url] \
//	  [--definitions definitions.tsv --admission verify-catalogue.json --expiries accepted-risk.txt --out-site <dir>] \
//	  [--source-url <server>/<owner>/<repo>/blob/<ref> --statements triage/vex] \
//	  [--provenance-mode off|report|required --provenance provenance.tsv] \
//	  [--month YYYY-MM [--rollover] [--previous-issue N]] [--removed removed.txt] \
//	  --issue-findings 20 --index-url <url> [--page-url <url>] \
//	  --out-json metrics.json --out-body issue.md
//
// --out-body is the bounded summary (Req 6.66): at most --issue-findings
// undecided findings, the worst first, with links to the status index at
// --index-url and the catalogue page at --page-url. It holds no JSON; the
// data is in --out-json.
// --out-dir writes the same data split into one file per definition, and an index.json (Req 6.47).
// --previous-dir reads the previous status from such a directory; a file that is missing or does not parse is an error (Req 6.67).
// When that directory is empty, no index was ever written: --previous-body is read instead, and without it the clocks start from today's evidence.
// A --previous-body that is a summary holds no status data: reading the clocks from it is an error (Req 6.67).
// --month names the UTC month the status issue covers (Req 6.66): the body
// carries its marker and the data its month. --rollover starts that month
// from the previous status's open findings: its fixed rows and the rows it
// shows as removed, and the rows of a repository in --removed, stay in the
// earlier issue (Req 6.66 as amended 2026-12-06, 6.68). --previous-issue N,
// on a rollover, puts #N with the previous status's month in front of the
// issues the previous status linked: "Earlier months: #479 (2026-12), #151".
// The list rides in the data as earlier_issues and is kept through the month.
// --removed names the repositories the policy file's removed list names and
// no definition publishes to, one a line, as scripts/definition-lib.sh's
// removed_unpublished prints them (Req 6.68): a row of one that is not fixed
// reads removed and counts in none of the numbers. A blank line names none.
// --support is the support statement as scripts/triage-policy.sh prints it
// (Req 6.49); the issue publishes it beside the clocks it scopes (review D7).
// --out-site writes the catalogue site from the same data (Req 6.61; task
// 26.1): index.html, a page per definition in definitions/<name>.html, and
// the files --out-dir writes, so every link on the pages has its file.
// --definitions lists the definitions (the status step derives it
// through definition-lib.sh), --admission adds the verification policy's
// verdict per digest to the data and the pages, --expiries the exception
// lint's lapsing entries to the pages. Each finding's decision as attested
// (Req 6.47 as amended; task 15.9) rides in the data as `attested`, read
// from the statement its clock came from; --source-url turns the files a
// statement's notes name into links, --statements marks the hand-written
// statements on disk so their source is linked too.
// --provenance-mode is the policy file's release.provenance and --provenance
// what scripts/check-provenance.sh printed on stdout under it: with report or
// required the issue and the data carry how many of the supported digests and
// platform manifests are covered and which are not (Req 2.29), with off they
// say that nothing was attested and nothing verified (Req 2.30). Without the
// mode there is no provenance line at all; a file without its mode is an
// error, since a coverage nobody reads would be dropped unseen.
// --enumeration is the rescan's enumeration.tsv (repository, tag, digest,
// platform, manifest, supported|superseded); only supported rows count.
// --reattest is the re-attest work directory: <name>__<12 hex>/out/*.openvex.json
// is the document attested today. --reports holds the supported set's scan
// reports, <name>__<12 hex>__<platform>.json, scanned with --show-suppressed.
// --reattest-record is scripts/reattest.sh's reattest.jsonl: each digest's
// attestation (F69, Req 6.64) is read from its own line; a digest of the
// enumeration with no line is an error naming it. The record is read before
// the documents: a digest whose line is failed has its document not read
// (F71, Req 6.63), so a document its failed step left cut off does not stop
// the status; its "document" is false and its findings keep their last known
// clocks. Without the record every document is read.
// A document read or a report that does not parse is an error, not an empty
// input: a clock read from half the evidence would be wrong by construction.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/mm-weber/dhc-pipeline-copy/triage/rescan"
	"github.com/mm-weber/dhc-pipeline-copy/triage/rescan/cmd/internal/inputs"
)

func main() {
	enumeration := flag.String("enumeration", "", "the rescan's enumeration.tsv (required)")
	reattestDir := flag.String("reattest", "", "re-attest work directory (rescan-out/reattest) (required)")
	reattestRecord := flag.String("reattest-record", "", "scripts/reattest.sh's reattest.jsonl; each digest's attestation is read from its line, a digest without one is an error, a failed digest's document is not read (optional; F69, F71, Req 6.64, 6.63)")
	reportsDir := flag.String("reports", "", "supported-set scan reports (rescan-out/trivy) (required)")
	kevFile := flag.String("kev", "", "CISA KEV catalog JSON (optional)")
	apertureFlag := flag.String("aperture", "", "decision aperture, comma-separated severities in rank order (required)")
	ceilingsFlag := flag.String("ceilings", "", "exception ceilings in days per severity, SEV=days comma-separated (required)")
	kevCeiling := flag.Int("kev-ceiling", 0, "ceiling in days for a KEV-listed finding (required)")
	previousFile := flag.String("previous", "", "previously published metrics.json (optional)")
	previousDir := flag.String("previous-dir", "", "the previously published status split by definition, as --out-dir writes it; the clocks are read from it (optional; Req 6.67)")
	previousBody := flag.String("previous-body", "", "the status issue's body, the fenced JSON block is read (optional)")
	todayFlag := flag.String("today", "", "YYYY-MM-DD; default: the latest report's date, else now (UTC)")
	runURL := flag.String("run", "", "the run's URL, recorded in the data (optional)")
	revocationsFile := flag.String("revocations", "", "the revocation record as JSON, scripts/check-revocations.sh's output; its revocations list is carried into the status (optional)")
	supportFlag := flag.String("support", "", "the support statement as JSON {supported_set, superseded}, scripts/triage-policy.sh's support output; published in the issue (required)")
	definitionsFile := flag.String("definitions", "", "the definitions list for the catalogue site and the split status: name, active|inactive, repository, tags comma-joined, tab-separated (required with --out-site and --out-dir)")
	admissionFile := flag.String("admission", "", "scripts/verify-catalogue.sh's record; the verdict per digest joins the data and the page (optional)")
	provenanceMode := flag.String("provenance-mode", "", "the policy file's release.provenance: off, report or required; with it the provenance coverage joins the data and the issue (optional; Req 2.29, 2.30)")
	provenanceFile := flag.String("provenance", "", "what scripts/check-provenance.sh printed on stdout under that mode, one line per reference (required with --provenance-mode report or required)")
	expiriesFile := flag.String("expiries", "", "scripts/lint-accepted-risk.sh's report as the expiries step keeps it; lapsing exceptions join the page (optional)")
	outSite := flag.String("out-site", "", "where to write the catalogue site: index.html, definitions/<name>.html and the status files beside them (optional; Req 6.61)")
	outDir := flag.String("out-dir", "", "where to write the status data split by definition: definitions/<name>.json, unowned/<name>.json and index.json (optional; Req 6.47)")
	sourceURL := flag.String("source-url", "", "the base the repository's files are served under (<server>/<owner>/<repo>/blob/<ref>); with it, the files a statement's notes name become links (optional; task 15.9)")
	statementsDir := flag.String("statements", "", "the hand-written statements directory (triage/vex): a <CVE>.openvex.json there is linked as the decision's source (optional; task 15.9)")
	monthFlag := flag.String("month", "", "YYYY-MM, the UTC month the status issue covers; its marker joins the body and month the data (optional; Req 6.66)")
	rollover := flag.Bool("rollover", false, "start the month from the previous status's open findings: its fixed rows and the rows it shows as removed, and the rows of a repository in --removed, stay in the earlier issue; ignored, with --previous-issue, where the previous status is already of --month (optional; Req 6.66, 6.68)")
	previousIssue := flag.Int("previous-issue", 0, "the earlier month's status issue number; on a rollover #N, with the previous status's month, heads the line of earlier months, followed by the issues the previous status linked: \"Earlier months: #N (YYYY-MM), ...\"; the list is kept through the month (optional; Req 6.66)")
	removedFile := flag.String("removed", "", "the repositories the policy file's removed list names that no definition publishes to, one a line, as scripts/definition-lib.sh's removed_unpublished prints them; a row of one that is not fixed reads removed and counts in none of the numbers (optional; Req 6.68)")
	outJSON := flag.String("out-json", "", "where to write metrics.json (required)")
	outBody := flag.String("out-body", "", "where to write the issue body (required)")
	issueFindings := flag.Int("issue-findings", 0, "the most undecided findings the status issue lists, catalogue-policy.yaml's triage.status_issue_findings (required; Req 6.66)")
	indexURL := flag.String("index-url", "", "where the status index is read (required; Req 6.66)")
	pageURL := flag.String("page-url", "", "the catalogue page (optional; Req 6.66)")
	flag.Parse()

	for name, v := range map[string]string{"--enumeration": *enumeration, "--reattest": *reattestDir, "--reports": *reportsDir,
		"--aperture": *apertureFlag, "--ceilings": *ceilingsFlag, "--out-json": *outJSON, "--out-body": *outBody, "--index-url": *indexURL} {
		if v == "" {
			fatal(name + " is required")
		}
	}
	if *kevCeiling <= 0 {
		fatal("--kev-ceiling <days> is required: the ceilings are declared, never assumed (Req 6.49)")
	}
	if *issueFindings <= 0 {
		fatal("--issue-findings <n> is required, a whole number above 0: the limit is declared, never assumed (Req 6.66)")
	}
	var support rescan.SupportStatement
	if *supportFlag == "" {
		fatal("--support is required: the support statement is declared, never assumed (Req 6.49)")
	}
	if err := json.Unmarshal([]byte(*supportFlag), &support); err != nil {
		fatal("--support: not the JSON scripts/triage-policy.sh prints: " + err.Error())
	}
	if support.SupportedSet == "" || support.Superseded == "" {
		fatal("--support: both supported_set and superseded are required (Req 6.49)")
	}
	ceilings := map[string]int{}
	for _, kv := range strings.Split(*ceilingsFlag, ",") {
		parts := strings.SplitN(strings.TrimSpace(kv), "=", 2)
		if len(parts) != 2 {
			fatal("--ceilings: expected SEV=days, got " + kv)
		}
		n, err := strconv.Atoi(strings.TrimSpace(parts[1]))
		if err != nil || n <= 0 {
			fatal("--ceilings: " + kv + " is not a number of days")
		}
		ceilings[strings.ToUpper(strings.TrimSpace(parts[0]))] = n
	}

	if *monthFlag != "" {
		if t, err := time.Parse("2006-01", *monthFlag); err != nil || t.Format("2006-01") != *monthFlag {
			fatal("--month: expected YYYY-MM, got " + *monthFlag)
		}
	}

	digests, err := inputs.LoadSupported(*enumeration, *reportsDir)
	if err != nil {
		fatal(err.Error())
	}
	if *reattestRecord != "" {
		if err := inputs.LoadReattestRecord(*reattestRecord, digests); err != nil {
			fatal("reattest-record: " + err.Error())
		}
	}
	if err := inputs.LoadDocuments(*reattestDir, digests); err != nil {
		fatal(err.Error())
	}

	in := rescan.StatusInputs{
		Run:        *runURL,
		SourceURL:  *sourceURL,
		Aperture:   strings.Split(*apertureFlag, ","),
		Ceilings:   ceilings,
		KEVCeiling: *kevCeiling,
		KEV:        map[string]bool{},
		Digests:    digests,

		Month:         *monthFlag,
		Rollover:      *rollover,
		PreviousIssue: *previousIssue,
	}
	if *statementsDir != "" {
		files, err := filepath.Glob(filepath.Join(*statementsDir, "*.openvex.json"))
		if err != nil {
			fatal("statements: " + err.Error())
		}
		in.HandStatements = map[string]bool{}
		for _, f := range files {
			in.HandStatements[strings.TrimSuffix(filepath.Base(f), ".openvex.json")] = true
		}
	}
	if *removedFile != "" {
		data, err := os.ReadFile(*removedFile)
		if err != nil {
			fatal("removed: " + err.Error())
		}
		in.Removed = map[string]bool{}
		for _, line := range strings.Split(string(data), "\n") {
			if repo := strings.TrimSpace(line); repo != "" {
				in.Removed[repo] = true
			}
		}
	}
	if *kevFile != "" {
		data, err := os.ReadFile(*kevFile)
		if err != nil {
			fatal("kev: " + err.Error())
		}
		if in.KEV, err = rescan.ParseKEV(data); err != nil {
			fatal("kev: " + err.Error())
		}
	}
	if *previousFile == "" && *previousDir != "" {
		// Only an empty directory means no status was written yet. A missing
		// one is a failed fetch, and files without an index are a damaged status.
		entries, err := os.ReadDir(*previousDir)
		if err != nil {
			fatal("previous-dir: " + err.Error())
		}
		if len(entries) == 0 {
			if *previousBody != "" {
				warn("previous-dir: %s holds no index, reading the issue from --previous-body", *previousDir)
			} else {
				warn("previous-dir: %s holds no index, starting the clocks from today's evidence", *previousDir)
			}
			*previousDir = ""
		}
	}
	switch {
	case *previousFile != "":
		data, err := os.ReadFile(*previousFile)
		if err != nil {
			fatal("previous: " + err.Error())
		}
		prev, err := rescan.ParseStatus(data)
		if err != nil {
			fatal("previous: " + err.Error())
		}
		in.Previous = &prev
	case *previousDir != "":
		prev, err := readSplit(*previousDir)
		if err != nil {
			fatal("previous-dir: " + err.Error())
		}
		in.Previous = &prev
	case *previousBody != "":
		data, err := os.ReadFile(*previousBody)
		if err != nil {
			fatal("previous-body: " + err.Error())
		}
		if raw, ok := rescan.ExtractFencedJSON(string(data)); ok {
			prev, err := rescan.ParseStatus(raw)
			if err != nil {
				fatal("previous-body: the fenced block does not parse: " + err.Error())
			}
			in.Previous = &prev
		} else if strings.Contains(string(data), rescan.StatusMarker) {
			// Written after the data moved to the status files: starting
			// afresh would lose every clock.
			fatal("--previous-body: the issue holds a summary and no status data, the clocks are in the status files --previous-dir reads (Req 6.67)")
		} else {
			warn("previous-body: no fenced JSON block, starting the clocks from today's evidence")
		}
	}
	in.Today = *todayFlag
	if in.Today == "" {
		in.Today = latestReportDay(digests)
	}

	status := rescan.BuildStatus(in)
	status.Support = &support
	if status.SupersededTags, err = inputs.CountSuperseded(*enumeration); err != nil {
		fatal(err.Error())
	}
	if *admissionFile != "" {
		admitted, err := inputs.LoadAdmission(*admissionFile)
		if err != nil {
			fatal("admission: " + err.Error())
		}
		for i := range status.Repositories {
			for j := range status.Repositories[i].Digests {
				d := &status.Repositories[i].Digests[j]
				if v, ok := admitted[status.Repositories[i].Repository+"@"+d.Digest]; ok {
					v := v
					d.Admitted = &v
				}
			}
		}
	}
	if *provenanceFile != "" && *provenanceMode == "" {
		fatal("--provenance needs --provenance-mode: a coverage without the mode it was measured under would be dropped unseen (Req 2.29)")
	}
	if status.Provenance, err = inputs.LoadProvenance(*provenanceMode, *provenanceFile); err != nil {
		fatal("provenance: " + err.Error())
	}
	if *revocationsFile != "" {
		data, err := os.ReadFile(*revocationsFile)
		if err != nil {
			fatal(fmt.Sprintf("read %s: %v", *revocationsFile, err))
		}
		var record struct {
			Revocations []rescan.Revocation `json:"revocations"`
		}
		if err := json.Unmarshal(data, &record); err != nil {
			fatal(fmt.Sprintf("parse %s: %v", *revocationsFile, err))
		}
		status.Revocations = record.Revocations
	}
	data, err := json.MarshalIndent(status, "", "  ")
	if err != nil {
		fatal(err.Error())
	}
	if err := os.WriteFile(*outJSON, append(data, '\n'), 0o644); err != nil {
		fatal(err.Error())
	}
	body := rescan.RenderStatusSummary(status, rescan.SummaryOptions{Findings: *issueFindings, IndexURL: *indexURL, PageURL: *pageURL})
	if err := os.WriteFile(*outBody, []byte(body), 0o644); err != nil {
		fatal(err.Error())
	}
	if *outDir != "" || *outSite != "" {
		if *definitionsFile == "" && *outSite != "" {
			fatal("--out-site needs --definitions: the site is one page per definition (Req 6.61)")
		}
		if *definitionsFile == "" {
			fatal("--out-dir needs --definitions: the status is split by definition (Req 6.47)")
		}
		defs, err := inputs.LoadDefinitions(*definitionsFile)
		if err != nil {
			fatal("definitions: " + err.Error())
		}
		files := rescan.SplitStatus(status, defs)
		idx := rescan.IndexStatus(status, files)
		if *outDir != "" {
			if err := writeSplit(*outDir, idx, files); err != nil {
				fatal("out-dir: " + err.Error())
			}
		}
		if *outSite != "" {
			var expiries []rescan.Expiry
			if *expiriesFile != "" {
				if expiries, err = inputs.LoadExpiries(*expiriesFile); err != nil {
					fatal("expiries: " + err.Error())
				}
			}
			if err := writeSite(*outSite, idx, files, defs, expiries); err != nil {
				fatal("out-site: " + err.Error())
			}
		}
	}
	ag := status.Aggregates
	fmt.Printf("rescan-status: %d finding(s) over %d supported digest(s): %d undecided (%d over ceiling), %d decided, %d fixed\n",
		ag.Findings, len(digests), ag.Undecided, ag.OverCeiling, ag.Decided, ag.Fixed)
}

// writeSplit writes the status split by definition under dir. The index is
// written last, so it never names a file that is not there.
func writeSplit(dir string, idx rescan.StatusIndex, files []rescan.DefinitionStatus) error {
	write := func(name string, v any) error {
		data, err := json.MarshalIndent(v, "", "  ")
		if err != nil {
			return err
		}
		return writeFile(filepath.Join(dir, name), append(data, '\n'))
	}
	for i, f := range files {
		if err := write(idx.Files[i].File, f); err != nil {
			return err
		}
	}
	return write("index.json", idx)
}

// writeSite writes the catalogue site under dir: the files writeSplit writes,
// a page per definition and index.html, last for the same reason. files are
// SplitStatus's, so the definitions' own come first, in the order of defs.
func writeSite(dir string, idx rescan.StatusIndex, files []rescan.DefinitionStatus, defs []rescan.Definition, expiries []rescan.Expiry) error {
	if err := writeSplit(dir, idx, files); err != nil {
		return err
	}
	for i, d := range defs {
		page := rescan.RenderDefinitionPage(idx, files[i], d, expiries)
		if err := writeFile(filepath.Join(dir, "definitions", d.Name+".html"), []byte(page)); err != nil {
			return err
		}
	}
	return writeFile(filepath.Join(dir, "index.html"), []byte(rescan.RenderIndexPage(idx, defs)))
}

// writeFile writes one file and the directories above it.
func writeFile(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}

// readSplit reads the status writeSplit wrote under dir. A file that is
// missing or does not parse is an error naming it.
func readSplit(dir string) (rescan.StatusData, error) {
	read := func(name string, v any) error {
		path := filepath.Join(dir, name)
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if err := json.Unmarshal(data, v); err != nil {
			return fmt.Errorf("parse %s: %w", path, err)
		}
		return nil
	}
	var idx rescan.StatusIndex
	if err := read("index.json", &idx); err != nil {
		return rescan.StatusData{}, err
	}
	files := map[string]rescan.DefinitionStatus{}
	for _, e := range idx.Files {
		var f rescan.DefinitionStatus
		if err := read(e.File, &f); err != nil {
			return rescan.StatusData{}, err
		}
		files[e.File] = f
	}
	return rescan.JoinStatus(idx, files)
}

// latestReportDay is the UTC date of the newest report, the day the
// evidence was taken; without reports, today.
func latestReportDay(digests []rescan.SupportedDigest) string {
	var latest time.Time
	for _, d := range digests {
		for _, r := range d.Reports {
			for _, layout := range []string{time.RFC3339Nano, time.RFC3339} {
				if t, err := time.Parse(layout, r.CreatedAt); err == nil && t.After(latest) {
					latest = t
					break
				}
			}
		}
	}
	if latest.IsZero() {
		latest = time.Now()
	}
	return latest.UTC().Format("2006-01-02")
}

func warn(format string, a ...any) { fmt.Fprintf(os.Stderr, "rescan-status: "+format+"\n", a...) }

func fatal(msg string) {
	fmt.Fprintln(os.Stderr, "rescan-status: "+msg)
	os.Exit(1)
}
