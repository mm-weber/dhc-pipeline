package rescan

import "strings"

// packageIdentity is the package a purl names: the purl without its
// qualifiers, subpath and version (Req 6.40). An "@" before the last "/"
// belongs to the name (pkg:npm/@scope/name), not to a version. The same rule
// is package_identity in scripts/compile-vex.sh and the two must agree: both
// suites read testdata/package-identity.tsv.
func packageIdentity(purl string) string {
	for _, sep := range []string{"#", "?"} {
		purl, _, _ = strings.Cut(purl, sep)
	}
	if at := strings.LastIndex(purl, "@"); at >= 0 && !strings.Contains(purl[at:], "/") {
		return purl[:at]
	}
	return purl
}

// packageLabel is the package as a reader sees it: the identity without its
// leading "pkg:", and "n/a" for a row that names no package.
func packageLabel(pkg string) string {
	if pkg == "" {
		return "n/a"
	}
	return strings.TrimPrefix(pkg, "pkg:")
}
