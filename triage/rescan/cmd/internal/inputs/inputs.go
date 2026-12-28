// Package inputs reads the rescan's per-digest outputs by their naming for
// the commands that compute over the supported set (rescan-status,
// rescan-lifecycle). It is the one place that knows the layout:
// <reattest>/<name>__<12 hex>/out/*.openvex.json for the document attested
// today and <reports>/<name>__<12 hex>__<platform>.json for the scan reports.
// The control check's answers lie at <control>/<issue>/<manifest hex>.
package inputs

import (
	"bufio"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"

	"github.com/mm-weber/dhc-pipeline/triage/rescan"
)

// LoadSupported reads the enumeration and, for every supported digest, its
// platform manifests and the reports. A report that does not parse is an
// error, not an empty input: a computation over half the evidence would be
// wrong by construction. It reads no documents: LoadDocuments does, and
// rescan-status calls it after LoadReattestRecord, so that the document of a
// digest the record does not call attested is not read (F71, F69).
func LoadSupported(enumeration, reportsDir string) ([]rescan.SupportedDigest, error) {
	f, err := os.Open(enumeration)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	type key struct{ repo, digest string }
	byKey := map[key]*rescan.SupportedDigest{}
	order := []key{}
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1024*1024), 1024*1024)
	for sc.Scan() {
		cols := strings.Split(sc.Text(), "\t")
		if len(cols) < 6 || cols[5] != "supported" {
			continue
		}
		k := key{cols[0], cols[2]}
		d := byKey[k]
		if d == nil {
			d = &rescan.SupportedDigest{Repository: cols[0], Digest: cols[2]}
			byKey[k] = d
			order = append(order, k)
		}
		if !slices.Contains(d.Tags, cols[1]) {
			d.Tags = append(d.Tags, cols[1])
		}
		if !slices.Contains(d.Manifests, cols[4]) {
			d.Manifests = append(d.Manifests, cols[4])
		}
		if !slices.Contains(d.Platforms, cols[3]) {
			d.Platforms = append(d.Platforms, cols[3])
		}
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	out := make([]rescan.SupportedDigest, 0, len(order))
	for _, k := range order {
		d := byKey[k]
		work := rescan.StatusWorkDirName(d.Repository, d.Digest)
		reports, _ := filepath.Glob(filepath.Join(reportsDir, work+"__*.json"))
		sort.Strings(reports)
		for _, r := range reports {
			data, err := os.ReadFile(r)
			if err != nil {
				return nil, err
			}
			rep, err := rescan.ParseTrivy(data)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", r, err)
			}
			d.Reports = append(d.Reports, rep)
		}
		out = append(out, *d)
	}
	return out, nil
}

// LoadDocuments sets each digest's document, the one attested today, from
// <reattestDir>/<name>__<12 hex>/out/*.openvex.json; a digest without one
// keeps none. A digest the record does not call attested (an Attestation set
// by LoadReattestRecord that is not rescan.DigestAttested, the rule
// BuildStatus uses) has its document not read: its re-attestation failed
// (F71, Req 6.63) and the step that failed may have left it cut off, or it
// was skipped, not scanned completely (F69, Req 6.64), and whatever its
// folder holds was not attested today. Its findings keep their last known
// clocks instead. A digest with no word (no record read) has its document
// read. Any other document that does not parse is an error naming the file.
func LoadDocuments(reattestDir string, digests []rescan.SupportedDigest) error {
	for i := range digests {
		d := &digests[i]
		if d.Attestation != "" && d.Attestation != rescan.DigestAttested {
			continue
		}
		docs, _ := filepath.Glob(filepath.Join(reattestDir, rescan.StatusWorkDirName(d.Repository, d.Digest), "out", "*.openvex.json"))
		if len(docs) == 0 {
			continue
		}
		sort.Strings(docs)
		data, err := os.ReadFile(docs[0])
		if err != nil {
			return err
		}
		doc, err := rescan.ParseVEX(data)
		if err != nil {
			return fmt.Errorf("%s: %w", docs[0], err)
		}
		d.Document = &doc
	}
	return nil
}

// LoadReattestRecord sets each digest's attestation from its own line of the
// re-attestation record, scripts/reattest.sh's reattest.jsonl (F69, Req 6.64;
// task 17): a failed line is [rescan.DigestNotReattestedToday] with the
// failed step; a skip line reads what the registry showed on the digest's
// .att tag (openvex_before.index.openvex 1 or more:
// [rescan.DigestAttestedEarlier], 0: [rescan.DigestNotAttested], -1 or
// absent: [rescan.DigestAttestationUnknown]); any other line (re-attested or
// unchanged) is [rescan.DigestAttested], with its count of scan reports kept
// (reports_kept, Req 6.42 as amended 2026-12-21; absent reads 0). A digest of
// the enumeration with no line is an error naming it: a missing line is not a
// guess.
func LoadReattestRecord(path string, digests []rescan.SupportedDigest) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	type line struct {
		Repository    string `json:"repository"`
		Digest        string `json:"digest"`
		Skipped       string `json:"skipped"`
		Failed        string `json:"failed"`
		ReportsKept   int    `json:"reports_kept"`
		OpenVEXBefore struct {
			Index struct {
				OpenVEX *int `json:"openvex"`
			} `json:"index"`
		} `json:"openvex_before"`
	}
	byRef := map[string]line{}
	for i, raw := range strings.Split(string(data), "\n") {
		if strings.TrimSpace(raw) == "" {
			continue
		}
		var l line
		if err := json.Unmarshal([]byte(raw), &l); err != nil {
			return fmt.Errorf("%s:%d: %w", path, i+1, err)
		}
		byRef[l.Repository+"@"+l.Digest] = l
	}
	var missing []string
	for i := range digests {
		d := &digests[i]
		ref := d.Repository + "@" + d.Digest
		l, ok := byRef[ref]
		switch {
		case !ok:
			missing = append(missing, ref)
		case l.Failed != "":
			d.Attestation, d.AttestationFailed = rescan.DigestNotReattestedToday, l.Failed
		case l.Skipped != "":
			n := l.OpenVEXBefore.Index.OpenVEX
			switch {
			case n != nil && *n >= 1:
				d.Attestation = rescan.DigestAttestedEarlier
			case n != nil && *n == 0:
				d.Attestation = rescan.DigestNotAttested
			default:
				d.Attestation = rescan.DigestAttestationUnknown
			}
		default:
			d.Attestation, d.ReportsKept = rescan.DigestAttested, l.ReportsKept
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("%s: no line for %s", path, strings.Join(missing, ", "))
	}
	return nil
}

// LoadEarlier reads every <dir>/sha256-<hex>.vuln.json into the map the
// lifecycle takes, keyed "sha256:<hex>" (Req 6.58; track
// per-digest-lifecycle_20261218 FR-3): the scan report attested to a platform
// manifest before today, which a failed re-attestation writes nothing over.
// Each file is the bare vuln predicate scripts/read-earlier-reports.sh wrote
// after verification: scanner.result is the report, scanner.version and
// scanner.db.version the scanner and its database's update time, and
// metadata.scanFinishedOn the time the signed record was made. A file that
// does not parse is an error naming it: a read made through verification is
// not a guess. A missing or empty directory gives an empty map (no digest
// failed today, or none had an earlier report).
func LoadEarlier(dir string) (map[string]rescan.EarlierReport, error) {
	files, _ := filepath.Glob(filepath.Join(dir, "sha256-*.vuln.json"))
	sort.Strings(files)
	out := map[string]rescan.EarlierReport{}
	for _, f := range files {
		data, err := os.ReadFile(f)
		if err != nil {
			return nil, err
		}
		var p struct {
			Scanner struct {
				Version string `json:"version"`
				DB      struct {
					Version string `json:"version"`
				} `json:"db"`
				Result json.RawMessage `json:"result"`
			} `json:"scanner"`
			Metadata struct {
				ScanFinishedOn string `json:"scanFinishedOn"`
			} `json:"metadata"`
		}
		if err := json.Unmarshal(data, &p); err != nil {
			return nil, fmt.Errorf("%s: %w", f, err)
		}
		rep, err := rescan.ParseTrivy(p.Scanner.Result)
		if err != nil {
			return nil, fmt.Errorf("%s: scanner.result: %w", f, err)
		}
		hex := strings.TrimSuffix(strings.TrimPrefix(filepath.Base(f), "sha256-"), ".vuln.json")
		out["sha256:"+hex] = rescan.EarlierReport{
			Report:     rep,
			AttestedAt: p.Metadata.ScanFinishedOn,
			Scanner:    rescan.Scanner{Version: p.Scanner.Version, DBUpdatedAt: p.Scanner.DB.Version},
		}
	}
	return out, nil
}

// LoadControl reads what scripts/control-check.sh left in dir into the map the
// lifecycle takes, keyed like ControlCheck.Key (Req 6.78): each
// <issue>/<hex>.answer.json beside its document <hex>.cdx.json, with the
// checksum of that document's bytes. run is the scanner of this run:
// dir/scanner.json has to name the same version and database date, or no answer
// is read. A file that cannot count is never an answer: it gives a note, and the
// close that needs it is held. A document without an answer needs no note, the
// held close names its manifest.
func LoadControl(dir string, run rescan.Scanner) (map[string]rescan.ControlAnswer, []string, error) {
	data, err := os.ReadFile(filepath.Join(dir, "scanner.json"))
	var asked rescan.Scanner
	if err == nil {
		asked, err = rescan.ParseScanner(data)
	}
	if err != nil {
		return nil, []string{fmt.Sprintf("scanner.json: %v, so no answer is read", err)}, nil
	}
	if asked != run {
		return nil, []string{fmt.Sprintf("scanner.json names %s, this run's is %s, so no answer is read", asked, run)}, nil
	}
	docs, err := filepath.Glob(filepath.Join(dir, "*", "*.cdx.json"))
	if err != nil {
		return nil, nil, err
	}
	out := map[string]rescan.ControlAnswer{}
	var notes []string
	for _, f := range docs {
		key := filepath.Base(filepath.Dir(f)) + "/" + strings.TrimSuffix(filepath.Base(f), ".cdx.json")
		data, err := os.ReadFile(strings.TrimSuffix(f, ".cdx.json") + ".answer.json")
		if errors.Is(err, fs.ErrNotExist) {
			continue
		}
		var answer rescan.ControlAnswer
		if err == nil {
			answer, err = rescan.ParseControlAnswer(data)
		}
		var doc []byte
		if err == nil {
			doc, err = os.ReadFile(f)
		}
		if err != nil {
			notes = append(notes, fmt.Sprintf("%s.answer.json: %v", key, err))
			continue
		}
		answer.DocumentSHA256 = fmt.Sprintf("%x", sha256.Sum256(doc))
		out[key] = answer
	}
	return out, notes, nil
}

// LoadSeen reads the record of the versions each finding was reported on, as
// the run before left it (Req 6.79). No file there is a first run. A file that
// cannot be read or is no record gives no state, with the reason in Why and as
// the note.
func LoadSeen(path string) (rescan.SeenBefore, string) {
	if path == "" {
		return rescan.SeenBefore{Why: "no --seen-previous was given"}, ""
	}
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return rescan.SeenBefore{State: rescan.SeenNone}, ""
	}
	var record rescan.SeenRecord
	if err == nil {
		record, err = rescan.ParseSeenRecord(data)
	}
	if err != nil {
		// Why ends up in workflow commands, which end at the newline.
		why := strings.ReplaceAll(filepath.Base(path)+": "+err.Error(), "\n", " ")
		return rescan.SeenBefore{Why: why}, why
	}
	return rescan.SeenBefore{State: rescan.SeenRead, Record: record}, ""
}

// The catalogue page's inputs (Req 6.61; task 15.8).

// LoadDefinitions reads the definitions list the status step derives through
// definition-lib.sh: one row per definition, name, "active" or "inactive",
// the published repository, and the declared tags comma-joined (empty for
// none), in the order the step wrote them.
func LoadDefinitions(path string) ([]rescan.Definition, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var out []rescan.Definition
	for i, line := range strings.Split(strings.TrimRight(string(data), "\n"), "\n") {
		if line == "" {
			continue
		}
		cols := strings.Split(line, "\t")
		if len(cols) != 4 || cols[0] == "" || cols[2] == "" {
			return nil, fmt.Errorf("%s:%d: expected name, active|inactive, repository, tags; got %q", path, i+1, line)
		}
		var active bool
		switch cols[1] {
		case "active":
			active = true
		case "inactive":
		default:
			return nil, fmt.Errorf("%s:%d: %q is neither active nor inactive", path, i+1, cols[1])
		}
		d := rescan.Definition{Name: cols[0], Active: active, Repository: cols[2]}
		if cols[3] != "" {
			d.Tags = strings.Split(cols[3], ",")
		}
		out = append(out, d)
	}
	return out, nil
}

// LoadAdmission reads scripts/verify-catalogue.sh's record: the verification
// policy's verdict per tag-referenced digest, keyed by "<repository>@<digest>";
// true for pass, false for anything else. The declared must-reject control is
// the policy's proof, not a catalogue digest, and is left out.
func LoadAdmission(path string) (map[string]bool, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var doc struct {
		Control   string `json:"control"`
		Resources []struct {
			Name   string `json:"name"`
			Ref    string `json:"ref"`
			Result string `json:"result"`
		} `json:"resources"`
	}
	if err := json.Unmarshal(data, &doc); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	out := map[string]bool{}
	for _, r := range doc.Resources {
		if strings.HasPrefix(r.Name, "control") || r.Ref == doc.Control {
			continue
		}
		out[r.Ref] = r.Result == "pass"
	}
	return out, nil
}

// LoadProvenance reads what scripts/check-provenance.sh printed on stdout
// under the provenance mode given, the policy file's release.provenance
// (Req 2.29): one line per reference, "covered<TAB>reference" or
// "uncovered<TAB>reference<TAB>what the check said". With the mode off
// nothing was checked, so nothing is read and the result says so (Req 2.30);
// with no mode given there is no result at all. A line that is not one of the
// two forms, or a file without lines, is an error and not a smaller coverage:
// a number counted past a line nobody understood would be a claim invented.
func LoadProvenance(mode, file string) (*rescan.ProvenanceStatus, error) {
	switch mode {
	case "":
		return nil, nil
	case "off":
		return &rescan.ProvenanceStatus{Mode: mode, Uncovered: []string{}}, nil
	case "report", "required":
	default:
		return nil, fmt.Errorf("provenance mode %q is none of off, report, required", mode)
	}
	if file == "" {
		return nil, fmt.Errorf("provenance mode %s: no file with the check's output given", mode)
	}
	data, err := os.ReadFile(file)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", file, err)
	}
	text := strings.TrimSuffix(string(data), "\n")
	if text == "" {
		return nil, fmt.Errorf("%s: no lines: a coverage of nothing is no report", file)
	}
	out := &rescan.ProvenanceStatus{Mode: mode, Uncovered: []string{}}
	for i, line := range strings.Split(text, "\n") {
		cols := strings.Split(line, "\t")
		switch {
		case len(cols) == 2 && cols[0] == "covered" && cols[1] != "":
			out.Covered++
		case len(cols) == 3 && cols[0] == "uncovered" && cols[1] != "" && cols[2] != "":
			out.Uncovered = append(out.Uncovered, cols[1])
		default:
			return nil, fmt.Errorf("%s:%d: expected covered, reference or uncovered, reference, what the check said, tab-separated; got %q", file, i+1, line)
		}
		out.Total++
	}
	return out, nil
}

// LoadExpiries reads scripts/lint-accepted-risk.sh's report as the rescan's
// expiries step keeps it: every workflow-command line about an exception file
// that says an entry "expires in" (lapsing within the warning window) or "has
// lapsed" (expired_at, the first day without coverage, has come), attributed
// to the definition the file is named for.
// Other findings of the lint are not the page's to show.
func LoadExpiries(path string) ([]rescan.Expiry, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var out []rescan.Expiry
	for _, line := range strings.Split(string(data), "\n") {
		m := expiryLine.FindStringSubmatch(line)
		if m == nil {
			continue
		}
		msg := m[2]
		lapsed := strings.Contains(msg, "has lapsed")
		if !lapsed && !strings.Contains(msg, "expires in") {
			continue
		}
		msg = strings.TrimSpace(strings.TrimPrefix(strings.TrimPrefix(msg, "risk treatment (Req 6.11):"), "risk treatment:"))
		out = append(out, rescan.Expiry{Definition: m[1], Lapsed: lapsed, Message: msg})
	}
	return out, nil
}

var expiryLine = regexp.MustCompile(`^::(?:warning|error) file=triage/accepted-risk/([^.,]+)\.yaml[^:]*::(.*)$`)

// CountSuperseded counts the catalogue tags the enumeration marked
// superseded, once per (repository, tag) whatever their platforms: the
// support statement's other half as the page prints it (task 15.8).
func CountSuperseded(enumeration string) (int, error) {
	data, err := os.ReadFile(enumeration)
	if err != nil {
		return 0, err
	}
	seen := map[string]bool{}
	for _, line := range strings.Split(string(data), "\n") {
		cols := strings.Split(line, "\t")
		if len(cols) < 6 || cols[5] != "superseded" {
			continue
		}
		seen[cols[0]+"\t"+cols[1]] = true
	}
	return len(seen), nil
}
