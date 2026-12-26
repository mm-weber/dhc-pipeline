// The question put to the scanner when a close is graded (Req 6.78): is the
// finding still reported on the version recorded when the issue was filed, and
// on the versions the SBOMs name now. A document per issue and manifest holds
// both, so the scanner compares the versions and nothing here does.
package rescan

import (
	"bytes"
	"encoding/json"
	"net/url"
	"slices"
	"strings"
)

type controlComponent struct {
	Type    string `json:"type"`
	BOMRef  string `json:"bom-ref"`
	Name    string `json:"name"`
	Version string `json:"version"`
	PURL    string `json:"purl"`
}

// packageCheck is what one document asks about one recorded package.
type packageCheck struct {
	controls []string        // package URLs of the recorded version, each once
	found    []SBOMComponent // every occurrence in the manifest's SBOM
}

// purlParts cuts a package URL into its identity, its version and what follows
// the version: the qualifiers and the subpath.
func purlParts(purl string) (identity, version, rest string) {
	identity = packageIdentity(purl)
	version = purl[len(identity):]
	if i := strings.IndexAny(version, "?#"); i >= 0 {
		version, rest = version[:i], version[i:]
	}
	return identity, strings.TrimPrefix(version, "@"), rest
}

// controlPURL is the found package URL at the recorded version: the control,
// which tells a silence about the found version from a scanner that no longer
// reports the finding at all.
func controlPURL(found, recorded string) string {
	identity, _, rest := purlParts(found)
	return identity + "@" + url.PathEscape(recorded) + rest
}

// controlDocument is the CycloneDX document asked about one issue on one
// manifest. ok is false when there is nothing to ask: no component is named
// like a package with a recorded version. The same inputs give the same bytes,
// as an answer counts only for the document it was given on.
func controlDocument(is CVEIssue, manifest string, sbom []SBOMComponent) (doc []byte, byPackage map[string]packageCheck, ok bool) {
	components := []controlComponent{}
	added := map[string]bool{} // package URLs already in the document
	add := func(c SBOMComponent) {
		if !added[c.PURL] {
			added[c.PURL] = true
			components = append(components, controlComponent{Type: c.Type, BOMRef: c.PURL, Name: c.Name, Version: c.Version, PURL: c.PURL})
		}
	}
	byPackage = map[string]packageCheck{}
	for _, p := range is.Packages {
		if p.Installed == "" {
			continue
		}
		// A body that names a package twice keeps the controls of both rows.
		check := packageCheck{controls: byPackage[p.Name].controls}
		for _, c := range sbom {
			if !strings.EqualFold(c.Name, p.Name) || c.Type == "operating-system" {
				continue
			}
			check.found = append(check.found, c)
			if c.PURL == "" {
				continue
			}
			control := c
			control.Version, control.PURL = p.Installed, controlPURL(c.PURL, p.Installed)
			if !slices.Contains(check.controls, control.PURL) {
				check.controls = append(check.controls, control.PURL)
			}
			add(control)
			add(c)
		}
		if len(check.found) > 0 {
			byPackage[p.Name] = check
		}
	}
	if len(byPackage) == 0 {
		return nil, nil, false
	}

	var b bytes.Buffer
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false) // the & of a package URL stays readable
	enc.SetIndent("", "  ")
	if err := enc.Encode(struct {
		BOMFormat   string             `json:"bomFormat"`
		SpecVersion string             `json:"specVersion"`
		Version     int                `json:"version"`
		Components  []controlComponent `json:"components"`
	}{"CycloneDX", "1.5", 1, components}); err != nil {
		// Strings and a number into a buffer cannot fail. If it ever does, the
		// run stops: "nothing to ask" would grade the close on no question.
		panic("control document of " + is.ID + " on " + manifest + ": " + err.Error())
	}
	return b.Bytes(), byPackage, true
}
