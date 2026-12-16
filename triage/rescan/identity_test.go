package rescan

import (
	"os"
	"strings"
	"testing"
)

// The package a purl names is the purl without its version, qualifiers and
// subpath (Req 6.40). The rule exists twice, here and as package_identity in
// scripts/compile-vex.sh, and the two must not drift: both suites read the
// same vectors, testdata/package-identity.tsv (scripts/compile-vex_test.sh,
// 33l, is the other reader).

func TestPackageIdentity_SharedVectors(t *testing.T) {
	raw, err := os.ReadFile("testdata/package-identity.tsv")
	if err != nil {
		t.Fatal(err)
	}
	vectors := 0
	for n, line := range strings.Split(strings.TrimSuffix(string(raw), "\n"), "\n") {
		if strings.HasPrefix(line, "#") {
			continue
		}
		purl, want, ok := strings.Cut(line, "\t")
		if !ok {
			t.Fatalf("line %d is not purl<TAB>identity: %q", n+1, line)
		}
		vectors++
		if got := packageIdentity(purl); got != want {
			t.Errorf("packageIdentity(%q) = %q, want %q", purl, got, want)
		}
	}
	if vectors == 0 {
		t.Fatal("no vectors read: a file of comments only would pass as agreement")
	}
}
