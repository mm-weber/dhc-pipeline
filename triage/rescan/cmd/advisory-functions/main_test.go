package main

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Req 6.69: govulncheck reads a misspelt function as absent without a word, so
// every name an entry lists is checked against its module's source at
// functions_read_at. Names follow Go's vulnerability database: Func, and
// Type.Method with no asterisk, whatever the receiver. When every name is
// there, the entry passes with one line saying how many were found.
func TestAdvisoryFunctions_AcceptsAnEntryWhoseEveryFunctionExists(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

	if exit != 0 {
		t.Errorf("exit %d; want 0 (stderr: %q)", exit, stderr)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line for the one entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q does not name the entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
}

// Req 6.69: a misspelt name is the case the check exists for, since govulncheck
// would read it as absent without a word. It is refused by name, on one stderr
// line naming the entry, the package and the name, and the entry gets no line
// on stdout, which holds only the entries that passed.
func TestAdvisoryFunctions_RefusesAMisspeltNameByName(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "unoin", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for x_DHC-2026-90001; want none for a refused entry", stdout)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one missing name", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "example.com/fga/internal/graph", "unoin"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
}

// Req 6.69: the check runs over the whole folder, so a refused entry must not
// hide the ones after it. Every entry given is checked: the refused one is
// named on stderr, the good one after it still gets its line on stdout, and
// the exit says that one was refused.
func TestAdvisoryFunctions_ChecksEveryEntryAfterARefusedOne(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	refused := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "unoin", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")
	good := writeEntry(t, "x_DHC-2026-90002", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, refused, good)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one missing name", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "example.com/fga/internal/graph", "unoin"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
	if strings.Contains(stderr, "x_DHC-2026-90002") {
		t.Errorf("stderr %q names the good entry x_DHC-2026-90002", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line, for the good entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90002") {
		t.Errorf("stdout %q does not name the good entry x_DHC-2026-90002", stdout)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for the refused entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
}

// Req 6.69: a method of a generic type goes by the name Go's vulnerability
// database gives it, Type.Method with the type parameters left out, for a
// pointer and for a value receiver. govulncheck v1.6.0 builds its names so
// (dbFuncName: "func (c C[T]) do -> C.do"; debug/gosym drops the brackets in
// a binary), and no symbol of Go's database carries a bracket: GO-2026-4403
// names the generic doInRoot[T any] of os as doInRoot.
func TestAdvisoryFunctions_FindsAMethodOfAGenericTypeByTypeAndMethod(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go":  graphGo,
		"internal/graph/cache.go":  cacheGo,
		"internal/graph/stream.go": streamGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"Stream.Next", "Pair.Key")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

	if exit != 0 {
		t.Errorf("exit %d; want 0 (stderr: %q)", exit, stderr)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line for the one entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q does not name the entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])2([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 2 functions were found", stdout)
	}
}

// Req 6.69: a package path the module does not have names no function
// govulncheck could ever find. It is refused by name, on one stderr line naming
// the entry, the package and the module's version, and the entries after it
// are still checked.
func TestAdvisoryFunctions_RefusesAPackageTheModuleDoesNotHave(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	refused := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/nosuch",
		"union")
	good := writeEntry(t, "x_DHC-2026-90002", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, refused, good)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one missing package", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "example.com/fga/internal/nosuch", "v1.18.3", "no package"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
	// The line names the module and its version itself, not the module cache it
	// was read from. Every directory of this test, GOMODCACHE too, lies under one
	// root.
	if root := filepath.Dir(t.TempDir()); strings.Contains(stderr, root) {
		t.Errorf("stderr %q names the module cache under %s; want the module and its version", stderr, root)
	}
	if strings.Contains(stderr, "x_DHC-2026-90002") {
		t.Errorf("stderr %q names the good entry x_DHC-2026-90002", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line, for the good entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90002") {
		t.Errorf("stdout %q does not name the good entry x_DHC-2026-90002", stdout)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for the refused entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
}

// Req 6.69: names read in a version the advisory does not cover say nothing
// about the versions it does: v1.23.0 is the fixed version, outside
// introduced 1.10.3 <= version < fixed 1.23.0. The entry is refused on one
// stderr line naming the id, the version and the range. The range is in the
// entry, so nothing is fetched to say so: the module cache stays without the
// module, though the proxy holds it with every name in place.
func TestAdvisoryFunctions_RefusesAReadingOutsideTheAffectedRange(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.23.0", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.23.0",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for x_DHC-2026-90001; want none for a refused entry", stdout)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one refusal", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "v1.23.0", "1.10.3"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
	// 1.23.0 twice: once as the version read, once as the range's fixed end.
	if n := strings.Count(stderr, "1.23.0"); n < 2 {
		t.Errorf("stderr %q names 1.23.0 %d times; want the version read and the range's fixed end", stderr, n)
	}
	// Every directory of this test, GOMODCACHE too, lies under one root; a
	// download would leave the module there as example.com/fga@v1.23.0.
	filepath.WalkDir(filepath.Dir(t.TempDir()), func(path string, d fs.DirEntry, err error) error {
		if err == nil && d.IsDir() && d.Name() == "fga@v1.23.0" {
			t.Errorf("the module was downloaded to %s; the range alone refuses the entry", path)
		}
		return nil
	})
}

// Req 6.69: CI runs the command from triage/rescan, a module with a go.mod and
// no go.sum, and go mod download run inside a module may write there. So the
// command is run from such a module, which must be left byte for byte as it
// was: no go.sum, the go.mod unchanged.
func TestAdvisoryFunctions_LeavesTheModuleItRunsFromUntouched(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")
	module := t.TempDir()
	const gomod = "module example.com/caller\n\ngo 1.25\n"
	if err := os.WriteFile(filepath.Join(module, "go.mod"), []byte(gomod), 0o644); err != nil {
		t.Fatal(err)
	}

	exit, stdout, stderr := runAdvisoryFunctionsIn(t, module, proxy, entry)

	if exit != 0 {
		t.Errorf("exit %d; want 0 (stderr: %q)", exit, stderr)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line for the one entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q does not name the entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
	files, err := os.ReadDir(module)
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, f := range files {
		names = append(names, f.Name())
	}
	if len(names) != 1 || names[0] != "go.mod" {
		t.Errorf("the module holds %v after the run; want only its go.mod", names)
	}
	if got, err := os.ReadFile(filepath.Join(module, "go.mod")); err != nil || string(got) != gomod {
		t.Errorf("go.mod is %q after the run (%v); want it unchanged, %q", got, err, gomod)
	}
}

// Req 6.69: a module the proxy cannot serve leaves its names unchecked. It is
// refused by name, on one stderr line naming the entry and the module at its
// version, and the entries after it are still checked. v1.18.3 lies inside the
// suite's range, so the range check lets the entry through to the fetch.
func TestAdvisoryFunctions_RefusesAModuleThatCannotBeFetched(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	refused := writeEntry(t, "x_DHC-2026-90001", "example.com/nosuch", "v1.18.3",
		"example.com/nosuch/internal/graph",
		"union")
	good := writeEntry(t, "x_DHC-2026-90002", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, refused, good)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one module", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "example.com/nosuch@v1.18.3", "could not be fetched"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
	if strings.Contains(stderr, "x_DHC-2026-90002") {
		t.Errorf("stderr %q names the good entry x_DHC-2026-90002", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line, for the good entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90002") {
		t.Errorf("stdout %q does not name the good entry x_DHC-2026-90002", stdout)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for the refused entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
}

// Req 6.69: functions_read_at is read against the entry's range as OSV's
// SEMVER ranges are: introduced <= version < fixed, introduced "0" meaning from
// the first version, a pre-release sorting before its release. A version the
// command cannot read lies in no range. The proxy holds the module at each
// version that can be fetched, so only the range can refuse it, and a refusal
// names the range.
func TestAdvisoryFunctions_ReadsTheAffectedRangeAsOSVDoes(t *testing.T) {
	for _, tc := range []struct {
		name, introduced, readAt string
		inside                   bool
	}{
		{"introduced 0 holds the first versions", "0", "v0.1.0", true},
		{"a version below introduced", "1.10.3", "v1.10.2", false},
		{"the introduced version itself", "1.10.3", "v1.10.3", true},
		{"a pre-release of the fixed version", "1.10.3", "v1.23.0-rc.1", true},
		{"a version the command cannot read", "1.10.3", "vX", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			published := tc.readAt
			if tc.readAt == "vX" {
				published = "v1.18.3" // no proxy serves a version that is not one
			}
			proxy := moduleProxy(t, "example.com/fga", published, map[string]string{
				"internal/graph/graph.go": graphGo,
				"internal/graph/cache.go": cacheGo,
			})
			entry := writeEntryInRange(t, "x_DHC-2026-90001", "example.com/fga", tc.introduced, "1.23.0", tc.readAt,
				"example.com/fga/internal/graph",
				"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

			exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

			if tc.inside {
				if exit != 0 || stderr != "" {
					t.Errorf("%s: exit %d, stderr %q; want 0 and nothing", tc.readAt, exit, stderr)
				}
				if strings.Count(stdout, "\n") != 1 || !strings.Contains(stdout, "x_DHC-2026-90001") {
					t.Errorf("%s: stdout is %q; want the one line of the entry", tc.readAt, stdout)
				}
				return
			}
			if exit != 1 {
				t.Errorf("%s: exit %d; want 1 (stdout: %q, stderr: %q)", tc.readAt, exit, stdout, stderr)
			}
			if strings.Contains(stdout, "x_DHC-2026-90001") {
				t.Errorf("%s: stdout %q has a line for the refused entry", tc.readAt, stdout)
			}
			if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
				t.Errorf("%s: stderr is %q; want one line for the one refusal", tc.readAt, stderr)
			}
			for _, want := range []string{"x_DHC-2026-90001", tc.readAt, tc.introduced, "1.23.0"} {
				if !strings.Contains(stderr, want) {
					t.Errorf("%s: stderr %q does not name %q", tc.readAt, stderr, want)
				}
			}
		})
	}
}

// Req 6.69: govulncheck matches a package by its exact import path, so a path
// that is not the module or the module, a slash and a clean subpath names a
// package it never finds, and every function listed there would read as absent.
// Joined to the module's directory, these paths would still find the source
// (measured with govulncheck in the review of 2026-12-15), so each is refused
// as written, before any function is looked up.
func TestAdvisoryFunctions_RefusesAPackagePathGovulncheckWouldNotMatch(t *testing.T) {
	for _, tc := range []struct{ name, path string }{
		{"relative to the module", "internal/graph"},
		{"the module without its slash", "example.com/fgainternal/graph"},
		{"a trailing slash", "example.com/fga/internal/graph/"},
		{"a dot-dot element", "example.com/fga/internal/../internal/graph"},
		{"the module and a dot", "example.com/fga/."},
		{"a dot-dot leaving the module", "example.com/fga/../fga/internal/graph"},
		{"a doubled slash", "example.com/fga//internal/graph"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
				"internal/graph/graph.go": graphGo,
				"internal/graph/cache.go": cacheGo,
			})
			entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3", tc.path,
				"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

			exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

			if exit != 1 {
				t.Errorf("%q: exit %d; want 1 (stdout: %q, stderr: %q)", tc.path, exit, stdout, stderr)
			}
			if strings.Contains(stdout, "x_DHC-2026-90001") {
				t.Errorf("%q: stdout %q has a line for the refused entry", tc.path, stdout)
			}
			if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
				t.Errorf("%q: stderr is %q; want one line for the one path", tc.path, stderr)
			}
			if !strings.Contains(stderr, "x_DHC-2026-90001") {
				t.Errorf("%q: stderr %q does not name the entry", tc.path, stderr)
			}
			// As written: standing on its own, not as part of a longer path.
			asWritten := regexp.MustCompile(`(^|[^\w./-])` + regexp.QuoteMeta(tc.path) + `($|[^\w./-])`)
			if !asWritten.MatchString(stderr) {
				t.Errorf("%q: stderr %q does not name the path as written", tc.path, stderr)
			}
		})
	}
}

// Req 6.69: govulncheck reads the merged database whole and parses every date
// as RFC 3339, so one impossible date ("day out of range") makes it fail for
// every Go binary (review finding 3), though the schema lets the string pass.
// The entry is read as govulncheck will read it: it cannot be read, exit 2,
// one line naming the file and the field, before anything is fetched.
func TestAdvisoryFunctions_RefusesAnImpossibleDateAsGovulncheckWouldParseIt(t *testing.T) {
	for _, field := range []string{"modified", "published"} {
		t.Run(field, func(t *testing.T) {
			proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
				"internal/graph/graph.go": graphGo,
				"internal/graph/cache.go": cacheGo,
			})
			entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
				"example.com/fga/internal/graph",
				"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")
			data, err := os.ReadFile(entry)
			if err != nil {
				t.Fatal(err)
			}
			good := `"` + field + `": "2026-12-15T00:00:00Z"`
			if strings.Count(string(data), good) != 1 {
				t.Fatalf("the entry does not hold %s once:\n%s", good, data)
			}
			impossible := strings.Replace(string(data), good, `"`+field+`": "2026-02-30T00:00:00Z"`, 1)
			if err := os.WriteFile(entry, []byte(impossible), 0o644); err != nil {
				t.Fatal(err)
			}

			exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

			if exit != 2 {
				t.Errorf("exit %d; want 2, an entry that cannot be read (stdout: %q, stderr: %q)", exit, stdout, stderr)
			}
			if strings.Contains(stdout, "x_DHC-2026-90001") {
				t.Errorf("stdout %q has a line for the entry that cannot be read", stdout)
			}
			if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
				t.Errorf("stderr is %q; want one line", stderr)
			}
			for _, want := range []string{entry, field} {
				if !strings.Contains(stderr, want) {
					t.Errorf("stderr %q does not name %q", stderr, want)
				}
			}
			// Every directory of this test, GOMODCACHE too, lies under one root; a
			// download would leave the module there as example.com/fga@v1.18.3.
			filepath.WalkDir(filepath.Dir(t.TempDir()), func(path string, d fs.DirEntry, err error) error {
				if err == nil && d.IsDir() && d.Name() == "fga@v1.18.3" {
					t.Errorf("the module was downloaded to %s; the date alone refuses the entry", path)
				}
				return nil
			})
		})
	}
}

// Req 6.69: the check reads a module's source, it builds nothing, so the Go
// version the module's go.mod asks for does not matter to it. go mod download
// fetches and verifies the zip even when that version is newer than the job's
// Go (review finding 4: "requires go >= 1.26.0" under go1.25.14, while the
// catalogue's own test job is on go1.26.11). Such a module is read as any
// other.
func TestAdvisoryFunctions_ReadsAModuleThatAsksForANewerGo(t *testing.T) {
	proxy := moduleProxyForGo(t, "example.com/fga", "v1.18.3", "1.99.0", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry)

	if exit != 0 {
		t.Errorf("exit %d; want 0 (stderr: %q)", exit, stderr)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
	if strings.Count(stdout, "\n") != 1 || !strings.HasSuffix(stdout, "\n") {
		t.Errorf("stdout is %q; want one line for the one entry", stdout)
	}
	if !strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q does not name the entry x_DHC-2026-90001", stdout)
	}
	// The count stands on its own, not as a digit of the id or the version.
	if !regexp.MustCompile(`(^|[^\w.])4([^\w.]|$)`).MatchString(stdout) {
		t.Errorf("stdout %q does not say that 4 functions were found", stdout)
	}
}

// Req 6.69: when the go command fails before it prints any JSON, its reason is
// on its own stderr, and "exit status 1" alone says nothing about what to fix
// (review finding 6). Run from a module, as CI runs it from triage/rescan, a
// GOFLAGS naming a go.mod that does not exist makes it fail so, with the one
// line "go: open nope.mod: ...". The refusal carries that reason on the
// entry's line.
func TestAdvisoryFunctions_KeepsTheGoCommandsReasonWhenItPrintsNoJSON(t *testing.T) {
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union", "fastPathUnion", "LocalChecker.weight2", "CachedCheckResolver.ResolveCheck")
	module := t.TempDir()
	if err := os.WriteFile(filepath.Join(module, "go.mod"), []byte("module example.com/caller\n\ngo 1.25\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	exit, stdout, stderr := runAdvisoryFunctionsWith(t, module, proxy, []string{"GOFLAGS=-modfile=nope.mod"}, entry)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for the refused entry", stdout)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line", stderr)
	}
	// nope.mod is named only by the go command's own message.
	for _, want := range []string{"x_DHC-2026-90001", "nope.mod"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
}

// Req 6.69: in the build the binary carries its own version of the module,
// and a function renamed in a later release would read as absent there though
// the entry's names were right at functions_read_at. -version checks the names
// in the source of the version given instead: union, read at v1.18.3, is
// unionAll at v1.20.0, and is refused there by name.
func TestAdvisoryFunctions_ChecksTheNamesAtTheVersionGiven(t *testing.T) {
	files := map[string]string{
		"internal/graph/graph.go": graphGo,
		"internal/graph/cache.go": cacheGo,
	}
	proxy := moduleProxy(t, "example.com/fga", "v1.18.3", files)
	renamed := strings.ReplaceAll(graphGo, "union()", "unionAll()")
	if !strings.Contains(renamed, "func unionAll()") {
		t.Fatalf("graphGo no longer declares union(); the rename did nothing:\n%s", renamed)
	}
	publish(t, proxy, "example.com/fga", "v1.20.0", "1.21", map[string]string{
		"internal/graph/graph.go": renamed,
		"internal/graph/cache.go": cacheGo,
	})
	entry := writeEntry(t, "x_DHC-2026-90001", "example.com/fga", "v1.18.3",
		"example.com/fga/internal/graph",
		"union")

	// Without -version the names are read at functions_read_at, where union is.
	if exit, stdout, stderr := runAdvisoryFunctions(t, proxy, entry); exit != 0 {
		t.Fatalf("without -version: exit %d; want 0, union is in v1.18.3 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}

	exit, stdout, stderr := runAdvisoryFunctions(t, proxy, "-version", "v1.20.0", entry)

	if exit != 1 {
		t.Errorf("exit %d; want 1 (stdout: %q, stderr: %q)", exit, stdout, stderr)
	}
	if strings.Contains(stdout, "x_DHC-2026-90001") {
		t.Errorf("stdout %q has a line for the refused entry", stdout)
	}
	if strings.Count(stderr, "\n") != 1 || !strings.HasSuffix(stderr, "\n") {
		t.Errorf("stderr is %q; want one line for the one missing name", stderr)
	}
	for _, want := range []string{"x_DHC-2026-90001", "example.com/fga@v1.20.0"} {
		if !strings.Contains(stderr, want) {
			t.Errorf("stderr %q does not name %q", stderr, want)
		}
	}
	// union on its own, not as part of unionAll.
	if !regexp.MustCompile(`(^|\W)union(\W|$)`).MatchString(stderr) {
		t.Errorf("stderr %q does not name union", stderr)
	}
}

// graphGo and cacheGo are a package spread over two files, as real ones are:
// a plain function, a method of a pointer receiver and one of a value receiver.
const graphGo = `package graph

type LocalChecker struct{ depth int }

func (c *LocalChecker) weight2() int { return c.depth }

func union() bool { return true }

func fastPathUnion() bool { return union() }
`

const cacheGo = `package graph

type CachedCheckResolver struct{}

func (r CachedCheckResolver) ResolveCheck() error { return nil }
`

// streamGo holds two generic types: one with a method of a pointer receiver,
// one with two type parameters and a method of a value receiver.
const streamGo = `package graph

type Stream[T any] struct{ items []T }

func (s *Stream[T]) Next() (T, bool) {
	var zero T
	if len(s.items) == 0 {
		return zero, false
	}
	item := s.items[0]
	s.items = s.items[1:]
	return item, true
}

type Pair[K comparable, V any] struct {
	key   K
	value V
}

func (p Pair[K, V]) Key() K { return p.key }
`

// entryForm is an entry of triage/go-advisories/ in the openfga entry's form,
// with one package: id, module, introduced, fixed, package path, symbols (a
// JSON list) and functions_read_at.
const entryForm = `{
  "schema_version": "1.3.1",
  "id": "%s",
  "modified": "2026-12-15T00:00:00Z",
  "published": "2026-12-15T00:00:00Z",
  "aliases": ["CVE-2026-90001"],
  "summary": "A test entry",
  "details": "Written for the suite of advisory-functions.",
  "affected": [
    {
      "package": {"name": "%s", "ecosystem": "Go"},
      "ranges": [{"type": "SEMVER", "events": [{"introduced": "%s"}, {"fixed": "%s"}]}],
      "ecosystem_specific": {"imports": [{"path": "%s", "symbols": %s}]},
      "database_specific": {"functions_read_at": "%s"}
    }
  ],
  "references": [{"type": "FIX", "url": "https://example.com/fga/commit/1"}]
}
`

// writeEntry writes an entry to <id>.json, as the folder names its files, and
// returns its path. Its range, introduced 1.10.3 and fixed 1.23.0, holds v1.18.3.
func writeEntry(t *testing.T, id, module, readAt, path string, symbols ...string) string {
	t.Helper()
	return writeEntryInRange(t, id, module, "1.10.3", "1.23.0", readAt, path, symbols...)
}

// writeEntryInRange is writeEntry with the range given.
func writeEntryInRange(t *testing.T, id, module, introduced, fixed, readAt, path string, symbols ...string) string {
	t.Helper()
	names, err := json.Marshal(symbols)
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), id+".json")
	entry := fmt.Sprintf(entryForm, id, module, introduced, fixed, path, names, readAt)
	if err := os.WriteFile(file, []byte(entry), 0o644); err != nil {
		t.Fatal(err)
	}
	return file
}

// moduleProxy writes a module proxy of files, the layout GOPROXY=file:// reads,
// holding one module at one version, and returns its directory: the suite
// needs no network and no real module. The module's go.mod asks for go 1.21.
func moduleProxy(t *testing.T, module, version string, files map[string]string) string {
	t.Helper()
	return moduleProxyForGo(t, module, version, "1.21", files)
}

// moduleProxyForGo is moduleProxy with the Go version the module's go.mod asks for.
func moduleProxyForGo(t *testing.T, module, version, goVersion string, files map[string]string) string {
	t.Helper()
	proxy := t.TempDir()
	publish(t, proxy, module, version, goVersion, files)
	return proxy
}

// publish adds the module at one more version to the proxy, its go.mod asking
// for goVersion.
func publish(t *testing.T, proxy, module, version, goVersion string, files map[string]string) {
	t.Helper()
	dir := filepath.Join(proxy, filepath.FromSlash(module), "@v")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	gomod := "module " + module + "\n\ngo " + goVersion + "\n"
	var zipped bytes.Buffer
	w := zip.NewWriter(&zipped)
	// Every path in a module's zip starts with <module>@<version>/.
	add := func(name, content string) {
		f, err := w.Create(module + "@" + version + "/" + name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.Write([]byte(content)); err != nil {
			t.Fatal(err)
		}
	}
	add("go.mod", gomod)
	for name, content := range files {
		add(name, content)
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	for name, content := range map[string][]byte{
		version + ".info": []byte(`{"Version":"` + version + `","Time":"2026-01-01T00:00:00Z"}`),
		version + ".mod":  []byte(gomod),
		version + ".zip":  zipped.Bytes(),
	} {
		if err := os.WriteFile(filepath.Join(dir, name), content, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	// The list names every version the proxy holds, one per line.
	list, err := os.OpenFile(filepath.Join(dir, "list"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := list.WriteString(version + "\n"); err != nil {
		t.Fatal(err)
	}
	if err := list.Close(); err != nil {
		t.Fatal(err)
	}
}

// runAdvisoryFunctions builds the command and runs it on the entries. The go
// command it calls fetches from the proxy alone, with no checksum database and
// its own caches, and it runs outside any module, so nothing in this
// repository or on this machine is changed.
func runAdvisoryFunctions(t *testing.T, proxy string, entries ...string) (exit int, stdout, stderr string) {
	t.Helper()
	work := filepath.Join(t.TempDir(), "work")
	if err := os.MkdirAll(work, 0o755); err != nil {
		t.Fatal(err)
	}
	return runAdvisoryFunctionsIn(t, work, proxy, entries...)
}

// runAdvisoryFunctionsIn is runAdvisoryFunctions run from the directory work.
func runAdvisoryFunctionsIn(t *testing.T, work, proxy string, entries ...string) (exit int, stdout, stderr string) {
	t.Helper()
	return runAdvisoryFunctionsWith(t, work, proxy, nil, entries...)
}

// runAdvisoryFunctionsWith is runAdvisoryFunctionsIn with env added after the
// suite's own settings, so a variable named in both takes env's value.
func runAdvisoryFunctionsWith(t *testing.T, work, proxy string, env []string, entries ...string) (exit int, stdout, stderr string) {
	t.Helper()
	command := filepath.Join(t.TempDir(), "advisory-functions")
	if out, err := exec.Command("go", "build", "-o", command, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	sandbox := t.TempDir()
	home := filepath.Join(sandbox, "home")
	// The go command keeps telemetry counters under HOME, written by a child
	// process that can outlive it and race t.TempDir's removal. Off, it writes
	// nothing there.
	telemetry := filepath.Join(home, ".config", "go", "telemetry")
	if err := os.MkdirAll(telemetry, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(telemetry, "mode"), []byte("off"), 0o644); err != nil {
		t.Fatal(err)
	}
	modcache := filepath.Join(sandbox, "modcache")
	// The go command leaves its module cache read-only, which t.TempDir could
	// not remove.
	t.Cleanup(func() { makeWritable(modcache) })
	cmd := exec.Command(command, entries...)
	cmd.Dir = work
	cmd.Env = append(os.Environ(),
		"GOPROXY=file://"+filepath.ToSlash(proxy), "GOSUMDB=off", "GOFLAGS=-mod=mod",
		"GOMODCACHE="+modcache, "GOCACHE="+filepath.Join(sandbox, "gocache"),
		"GOTOOLCHAIN=local", "HOME="+home)
	cmd.Env = append(cmd.Env, env...)
	var so, se bytes.Buffer
	cmd.Stdout, cmd.Stderr = &so, &se
	var exited *exec.ExitError
	if err := cmd.Run(); err != nil && !errors.As(err, &exited) {
		t.Fatal(err)
	}
	return cmd.ProcessState.ExitCode(), so.String(), se.String()
}

// makeWritable opens every directory under dir for writing again.
func makeWritable(dir string) {
	filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err == nil && d.IsDir() {
			os.Chmod(path, 0o755)
		}
		return nil
	})
}
