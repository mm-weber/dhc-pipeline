// Command rescan-report turns Trivy scan output, plus EPSS/KEV enrichment and the
// set of already-open CVE issues, into the list of new GitHub issues to file. It
// is pure glue around the tested rescan package: read the inputs, call
// BuildIssues, print the resulting issues as JSON on stdout. All network I/O
// (scanning, fetching EPSS/KEV, listing/creating issues) lives in rescan.yml.
//
// Usage:
//
//	rescan-report --trivy <dir> --aperture <CRITICAL,HIGH,...> --enumeration f [--epss f | --epss-failed-on YYYY-MM-DD] [--kev f] [--existing f]
//	rescan-report --refresh <file> --kev f [--epss f --asked f | --epss-failed-on YYYY-MM-DD]
//
// --trivy is a directory of Trivy image-scan JSON reports (one per image). The
// enrichment/dedup inputs are optional. A missing or unreadable --epss or
// --existing file degrades to empty (no enrichment / no dedup) rather than
// failing the run. A --kev file that cannot be read, or that ParseKEV refuses,
// ends the run with no issues printed, as rescan-status does: the KEV cell of
// a filed issue is a claim about the catalogue, never a guess from an empty set.
// A listed id reads "yes (listed <date>)" there, with the entry's dateAdded.
//
// --enumeration is the rescan's enumeration.tsv, from which each issue's row of
// affected images takes its release tags (Req 6.75). It is required, and a file
// that cannot be read or that ParseReleases refuses, or a report whose image it
// does not hold, ends the run with no issues printed: the row would lack the
// release without saying so.
//
// --epss-failed-on is the day (YYYY-MM-DD) the EPSS lookup failed on; the
// workflow passes it instead of --epss, and the issues then say "unavailable
// (lookup failed on <date>)" in the EPSS cell instead of "n/a". A value that
// is not a date of that shape is a usage error: the run ends with no issues
// printed.
//
// --refresh <file> is the second mode, for issues that are already filed. The
// file is a JSON array of the open cve issues, [{"number", "id", "body"}] (what
// scripts/open-cve-issues.sh bodies prints). The output is the JSON array
// [{"number", "body"}] of exactly those issues whose body RefreshIssueBody
// changed, in input order, and [] when none did. --trivy, --aperture and
// --enumeration are not needed there. --kev is required: a missing flag or an
// unusable file ends the run with nothing printed. --epss and --epss-failed-on work as in the filing
// mode; with neither, or with an --epss file that cannot be read or parsed (a
// warning), the EPSS cells are left alone. --asked <file> names the ids the
// EPSS lookup asked for, one per line (the workflow's cves.txt); only lines
// starting with CVE- count. An unavailable EPSS cell is filled in only for an
// id on that list, so without --asked no EPSS cell is rewritten. An --asked
// file that cannot be read ends the run with nothing printed. A --refresh file
// that cannot be read or parsed ends the run with nothing printed.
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
	enumerationFile := flag.String("enumeration", "", "the rescan's enumeration.tsv, for the release tags of each image — required")
	apertureFlag := flag.String("aperture", "", "decision aperture, comma-separated severities in rank order (catalogue-policy.yaml triage.aperture) — required")
	refreshFile := flag.String("refresh", "", "JSON array of open cve issues [{number, id, body}]: print the issues whose body needs an edit instead of filing; needs --kev")
	askedFile := flag.String("asked", "", "with --refresh: the ids the EPSS lookup asked for, one per line (lines starting with CVE-); optional")
	flag.Parse()

	if *refreshFile != "" {
		refresh(*refreshFile, *kevFile, *epssFile, *epssFailedOn, *askedFile)
		return
	}
	if *trivyDir == "" {
		fatal("--trivy <dir> is required")
	}
	if *apertureFlag == "" {
		fatal("--aperture <CRITICAL,HIGH,…> is required: the decision aperture is declared, never assumed (Req 6.49)")
	}
	if *enumerationFile == "" {
		fatal("--enumeration <file> is required: an issue names the release it was filed for (Req 6.75)")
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

	releases, err := readInto(*enumerationFile, rescan.ParseReleases)
	if err != nil {
		fatal("enumeration: " + err.Error())
	}
	for _, r := range reports {
		if _, ok := releases[r.ArtifactName]; !ok {
			fatal("enumeration: no row of a supported digest for the scanned image " + r.ArtifactName)
		}
	}

	in := rescan.Inputs{
		Aperture:     aperture,
		EPSSFailedOn: *epssFailedOn,
		Reports:      reports,
		EPSS:         map[string]rescan.EPSSScore{},
		KEV:          map[string]bool{},
		Existing:     map[string]bool{},
		Releases:     releases,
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

// refresh is the --refresh mode: it prints the open issues whose EPSS or KEV
// cell RefreshIssueBody brought up to date, as [{"number", "body"}].
func refresh(refreshFile, kevFile, epssFile, epssFailedOn, askedFile string) {
	if kevFile == "" {
		fatal("--refresh needs --kev <file>: the KEV cell cannot be refreshed without the catalogue")
	}
	if epssFailedOn != "" {
		if _, err := time.Parse("2006-01-02", epssFailedOn); err != nil {
			fatal("--epss-failed-on " + epssFailedOn + ": not a YYYY-MM-DD date")
		}
	}
	type openIssue struct {
		Number int    `json:"number"`
		ID     string `json:"id"`
		Body   string `json:"body"`
	}
	open, err := readInto(refreshFile, func(data []byte) ([]openIssue, error) {
		var v []openIssue
		return v, json.Unmarshal(data, &v)
	})
	if err != nil {
		fatal("refresh: " + err.Error())
	}
	in := rescan.Inputs{EPSSFailedOn: epssFailedOn}
	if in.KEV, err = readInto(kevFile, rescan.ParseKEV); err != nil {
		fatal("kev: " + err.Error())
	}
	if in.KEVListed, err = readInto(kevFile, rescan.ParseKEVDates); err != nil {
		fatal("kev: " + err.Error())
	}
	asked := map[string]bool{}
	if askedFile != "" {
		if asked, err = readInto(askedFile, parseAsked); err != nil {
			fatal("asked: " + err.Error())
		}
	}
	// RefreshIssueBody fills an "unavailable" EPSS cell only for an id in
	// EPSSAsked, with "n/a" for an asked id the lookup has no score for. So
	// the asked ids are handed over only together with a readable EPSS
	// answer: nothing asked, nothing rewritten.
	if epssFile != "" {
		if m, err := readInto(epssFile, rescan.ParseEPSS); err != nil {
			warn("epss: %v (leaving the EPSS cells alone)", err)
		} else {
			in.EPSS = m
			in.EPSSAsked = asked
		}
	}
	type edit struct {
		Number int    `json:"number"`
		Body   string `json:"body"`
	}
	edits := []edit{}
	for _, o := range open {
		if body, changed := rescan.RefreshIssueBody(o.Body, o.ID, in); changed {
			edits = append(edits, edit{o.Number, body})
		}
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	if err := enc.Encode(edits); err != nil {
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

// parseAsked reads the ids the EPSS lookup asked for, one per line; a line
// not starting with CVE- is ignored.
func parseAsked(data []byte) (map[string]bool, error) {
	asked := map[string]bool{}
	for _, line := range strings.Split(string(data), "\n") {
		if id := strings.TrimSpace(line); strings.HasPrefix(id, "CVE-") {
			asked[id] = true
		}
	}
	return asked, nil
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
