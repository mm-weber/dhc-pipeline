// Command rescan-report turns Trivy scan output, plus EPSS/KEV enrichment and the
// set of already-open CVE issues, into the list of new GitHub issues to file. It
// is pure glue around the tested rescan package: read the inputs, call
// BuildIssues, print the resulting issues as JSON on stdout. All network I/O
// (scanning, fetching EPSS/KEV, listing/creating issues) lives in rescan.yml.
//
// Usage:
//
//	rescan-report --trivy <dir> --aperture <CRITICAL,HIGH,...> [--epss f | --epss-failed-on YYYY-MM-DD] [--kev f] [--existing f]
//
// --trivy is a directory of Trivy image-scan JSON reports (one per image). The
// enrichment/dedup inputs are optional. A missing or unreadable --epss or
// --existing file degrades to empty (no enrichment / no dedup) rather than
// failing the run. A --kev file that cannot be read, or that ParseKEV refuses,
// ends the run with no issues printed, as rescan-status does: the KEV cell of
// a filed issue is a claim about the catalogue, never a guess from an empty set.
// A listed id reads "yes (listed <date>)" there, with the entry's dateAdded.
//
// --epss-failed-on is the day (YYYY-MM-DD) the EPSS lookup failed on; the
// workflow passes it instead of --epss, and the issues then say "unavailable
// (lookup failed on <date>)" in the EPSS cell instead of "n/a". A value that
// is not a date of that shape is a usage error: the run ends with no issues
// printed.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/mm-weber/dhc-pipeline/triage/rescan"
)

func main() {
	trivyDir := flag.String("trivy", "", "directory of Trivy image-scan JSON reports (*.json) — required")
	epssFile := flag.String("epss", "", "EPSS response JSON (FIRST.org) — optional")
	epssFailedOn := flag.String("epss-failed-on", "", "day (YYYY-MM-DD) the EPSS lookup failed on, passed instead of --epss; optional")
	kevFile := flag.String("kev", "", "CISA KEV catalog JSON — optional")
	existingFile := flag.String("existing", "", "JSON array of already-open CVE IDs — optional")
	apertureFlag := flag.String("aperture", "", "decision aperture, comma-separated severities in rank order (catalogue-policy.yaml triage.aperture) — required")
	flag.Parse()

	if *trivyDir == "" {
		fatal("--trivy <dir> is required")
	}
	if *apertureFlag == "" {
		fatal("--aperture <CRITICAL,HIGH,…> is required: the decision aperture is declared, never assumed (Req 6.49)")
	}
	aperture := strings.Split(*apertureFlag, ",")
	if *epssFailedOn != "" {
		if _, err := time.Parse("2006-01-02", *epssFailedOn); err != nil {
			fatal("--epss-failed-on " + *epssFailedOn + ": not a YYYY-MM-DD date")
		}
	}

	reports, err := loadTrivy(*trivyDir)
	if err != nil {
		fatal(err.Error())
	}

	in := rescan.Inputs{
		Aperture:     aperture,
		EPSSFailedOn: *epssFailedOn,
		Reports:      reports,
		EPSS:         map[string]rescan.EPSSScore{},
		KEV:          map[string]bool{},
		Existing:     map[string]bool{},
	}
	if *epssFile != "" {
		if m, err := readInto(*epssFile, rescan.ParseEPSS); err != nil {
			warn("epss: %v (continuing without EPSS enrichment)", err)
		} else {
			in.EPSS = m
		}
	}
	if *kevFile != "" {
		m, err := readInto(*kevFile, rescan.ParseKEV)
		if err != nil {
			fatal("kev: " + err.Error())
		}
		in.KEV = m
		dates, err := readInto(*kevFile, rescan.ParseKEVDates)
		if err != nil {
			fatal("kev: " + err.Error())
		}
		in.KEVListed = dates
	}
	if *existingFile != "" {
		if m, err := readInto(*existingFile, rescan.ParseExisting); err != nil {
			warn("existing: %v (continuing without dedup)", err)
		} else {
			in.Existing = m
		}
	}

	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	if err := enc.Encode(rescan.BuildIssues(in)); err != nil {
		fatal(err.Error())
	}
}

// loadTrivy parses every *.json in dir as a Trivy report. A file that fails to
// parse is skipped with a warning rather than aborting the whole rescan.
func loadTrivy(dir string) ([]rescan.TrivyReport, error) {
	matches, err := filepath.Glob(filepath.Join(dir, "*.json"))
	if err != nil {
		return nil, err
	}
	var reports []rescan.TrivyReport
	for _, f := range matches {
		data, err := os.ReadFile(f)
		if err != nil {
			return nil, err
		}
		r, err := rescan.ParseTrivy(data)
		if err != nil {
			warn("skipping %s: %v", f, err)
			continue
		}
		reports = append(reports, r)
	}
	return reports, nil
}

func readInto[T any](path string, parse func([]byte) (T, error)) (T, error) {
	var zero T
	data, err := os.ReadFile(path)
	if err != nil {
		return zero, err
	}
	return parse(data)
}

func warn(format string, a ...any) { fmt.Fprintf(os.Stderr, "rescan-report: "+format+"\n", a...) }

func fatal(msg string) {
	fmt.Fprintln(os.Stderr, "rescan-report: "+msg)
	os.Exit(1)
}
