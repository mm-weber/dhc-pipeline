package rescan

import (
	"fmt"
	"regexp"
	"slices"
	"strings"
)

// versionedTag splits a tag into its version and the text after it, as TAG in
// scripts/lint-vex-append.sh does.
var versionedTag = regexp.MustCompile(`(?s)^([0-9]+(?:\.[0-9]+)*)(.*)$`)

// extends tells whether the tag other continues tag: the same text after the
// version and more version components, the first ones those of tag (extends()
// in scripts/lint-vex-append.sh).
func extends(other, tag string) bool {
	a, b := versionedTag.FindStringSubmatch(tag), versionedTag.FindStringSubmatch(other)
	if a == nil || b == nil || a[2] != b[2] {
		return false
	}
	mine, theirs := strings.Split(a[1], "."), strings.Split(b[1], ".")
	return len(theirs) > len(mine) && slices.Equal(theirs[:len(mine)], mine)
}

// ParseReleases reads the rescan's enumeration.tsv (the columns of
// scripts/enumerate-catalogue.sh) into <repository>@<platform manifest> to the
// full release tags of that manifest, sorted (Req 6.75). It holds every
// manifest of a supported digest, one without such a tag too. A file it cannot
// read whole is refused: a row left out would be a release left out of an issue.
func ParseReleases(data []byte) (map[string][]string, error) {
	type digest struct{ repo, digest string }
	type row struct {
		digest
		tag, manifest string
	}
	var rows []row
	supported := map[digest]bool{}
	tags := map[string][]string{} // every tag of a repository, superseded ones too
	for i, line := range strings.Split(strings.TrimSuffix(string(data), "\n"), "\n") {
		cols := strings.Split(line, "\t")
		if len(cols) != 6 || slices.Contains(cols, "") || cols[5] != "supported" && cols[5] != "superseded" {
			return nil, fmt.Errorf("enumeration line %d: not a row of six columns ending in supported or superseded: %q", i+1, line)
		}
		r := row{digest{cols[0], cols[2]}, cols[1], cols[4]}
		rows = append(rows, r)
		tags[r.repo] = append(tags[r.repo], r.tag)
		if cols[5] == "supported" {
			supported[r.digest] = true
		}
	}

	out := map[string][]string{}
	for _, r := range rows {
		if !supported[r.digest] {
			continue
		}
		ref := r.repo + "@" + r.manifest
		full := out[ref]
		// A tag that another one continues floats: it moves on to the next release.
		if !slices.ContainsFunc(tags[r.repo], func(other string) bool { return extends(other, r.tag) }) {
			full = append(full, r.tag)
			slices.Sort(full)
			full = slices.Compact(full)
		}
		out[ref] = full
	}
	return out, nil
}
