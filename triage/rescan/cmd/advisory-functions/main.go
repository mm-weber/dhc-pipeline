// Command advisory-functions checks that every function an entry of
// triage/go-advisories/ names exists in its module (Req 6.69). govulncheck
// reads a name its package lacks as absent, without a word (measured
// 2026-12-15), so a misspelt name would hide a vulnerable function. Every name
// is therefore looked up in the module's source at the version the entry was
// read from, database_specific.functions_read_at. The go command fetches the
// module (go mod download, which the Go checksum database verifies) and
// go/parser reads each named package's files, tests left out. A module whose
// go.mod asks for a newer Go than the one running is read from its zip, which
// the go command has fetched and checked but will not unpack: the check builds
// nothing, so that Go version does not matter to it. Names follow Go's
// vulnerability database: Func, and Type.Method for a method, with no asterisk
// for a pointer receiver and no type parameters for a generic type.
//
// Usage:
//
//	advisory-functions [-version <v>] <entry.json>...
//
// -version checks every entry's names in the source of version v instead of
// functions_read_at, and the range check applies to v. The build reads the
// module's version from the binary, and a function renamed after
// functions_read_at would read as absent there though the entry was right
// where it was read (Req 6.69).
//
// Exit 0: every name was found; stdout has one line per entry, its id and how
// many names it lists. Exit 1: an entry was refused, and stderr has one line per
// refusal, naming the entry: the version read (functions_read_at, or -version)
// outside the module's affected range (introduced <= version < fixed, read from
// the entry before anything is fetched), a module that cannot be fetched at that
// version, with the go command's reason, a package path govulncheck would not
// match (neither the module nor the module, a slash and a clean path), a package
// the module lacks at that version, or a name its package lacks there, with the
// module and its version. A refused entry gets no line on stdout, and the
// entries after it are still checked, so that one refusal hides no other. Exit
// 1 also when a package of a fetched module cannot be read; stderr names the
// entry and the reason in one line. Exit 2: no entry given, a flag it does not
// know, or an entry that cannot be read, one stderr line naming the file,
// before anything is fetched. Its dates count: modified and published are read
// as govulncheck reads them, RFC 3339 into a time.Time, since one date it
// cannot parse fails its whole database.
package main

import (
	"archive/zip"
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"slices"
	"strconv"
	"strings"
	"time"
)

// entry is the part of an OSV record the check reads.
type entry struct {
	ID string `json:"id"`
	// Kept raw, to be read the way govulncheck reads them (dates).
	Modified  json.RawMessage `json:"modified"`
	Published json.RawMessage `json:"published"`
	Affected  []struct {
		Package struct {
			Name string `json:"name"`
		} `json:"package"`
		Ranges []struct {
			Events []struct {
				Introduced string `json:"introduced"`
				Fixed      string `json:"fixed"`
			} `json:"events"`
		} `json:"ranges"`
		EcosystemSpecific struct {
			Imports []struct {
				Path    string   `json:"path"`
				Symbols []string `json:"symbols"`
			} `json:"imports"`
		} `json:"ecosystem_specific"`
		DatabaseSpecific struct {
			FunctionsReadAt string `json:"functions_read_at"`
		} `json:"database_specific"`
	} `json:"affected"`
}

func main() {
	version := flag.String("version", "", "check the names in the source of this version, not functions_read_at")
	flag.Usage = func() {
		fmt.Fprintln(os.Stderr, "usage: advisory-functions [-version <v>] <entry.json>...")
	}
	flag.Parse()
	if flag.NArg() < 1 {
		flag.Usage()
		os.Exit(2)
	}
	refused := false
	for _, file := range flag.Args() {
		var e entry
		data, err := os.ReadFile(file)
		if err == nil {
			err = json.Unmarshal(data, &e)
		}
		if err == nil {
			err = dates(e)
		}
		if err != nil {
			fmt.Fprintf(os.Stderr, "advisory-functions: %s: %v\n", file, err)
			os.Exit(2)
		}
		total, missing, err := check(e, *version)
		if err != nil {
			fmt.Fprintf(os.Stderr, "advisory-functions: %s: %v\n", e.ID, err)
			os.Exit(1)
		}
		for _, m := range missing {
			fmt.Fprintf(os.Stderr, "advisory-functions: %s: %s (Req 6.69)\n", e.ID, m)
		}
		if len(missing) > 0 {
			refused = true
			continue
		}
		fmt.Printf("%s: all %d functions found\n", e.ID, total)
	}
	if refused {
		os.Exit(1)
	}
}

// dates reads modified and published into a time.Time, as govulncheck does:
// RFC 3339, strictly, so 2026-02-30 is refused though its form is right. An
// absent date is refused too, as the schema of scripts/lint-go-advisories.sh
// refuses it.
func dates(e entry) error {
	for _, d := range []struct {
		field string
		raw   json.RawMessage
	}{{"modified", e.Modified}, {"published", e.Published}} {
		var t time.Time
		if err := json.Unmarshal(d.raw, &t); err != nil {
			return fmt.Errorf("%s: %v", d.field, err)
		}
	}
	return nil
}

// check is how many names the entry lists, and each refusal: a reading outside
// the affected range, a module that cannot be fetched, a package path
// govulncheck would not match, a package its module lacks, a name its package
// lacks. The names are read at version, or at functions_read_at when it is "".
func check(e entry, version string) (total int, missing []string, err error) {
	what := "-version"
	if version == "" {
		what = "functions_read_at"
	}
	// Names read in a version the advisory does not cover say nothing about the
	// ones it does. The range is in the entry, so nothing is fetched to say so.
	for _, a := range e.Affected {
		// The schema of scripts/lint-go-advisories.sh holds a module to one range
		// of one introduced and one fixed event; further intervals are not read.
		var introduced, fixed string
		for _, r := range a.Ranges {
			for _, ev := range r.Events {
				introduced, fixed = cmp.Or(ev.Introduced, introduced), cmp.Or(ev.Fixed, fixed)
			}
		}
		at := cmp.Or(version, a.DatabaseSpecific.FunctionsReadAt)
		if !inRange(at, introduced, fixed) {
			missing = append(missing, fmt.Sprintf("%s %s lies outside the affected range of %s, introduced %s, fixed %s",
				what, at, a.Package.Name, introduced, fixed))
		}
	}
	if len(missing) > 0 {
		return 0, missing, nil
	}
	for _, a := range e.Affected {
		at := a.Package.Name + "@" + cmp.Or(version, a.DatabaseSpecific.FunctionsReadAt)
		source, err := download(at)
		if err != nil {
			// The go command names the module itself; the line names it once.
			reason := strings.TrimPrefix(strings.TrimSpace(err.Error()), at+": ")
			missing = append(missing, at+" could not be fetched: "+strings.ReplaceAll(reason, "\n", "; "))
			continue
		}
		for _, imp := range a.EcosystemSpecific.Imports {
			// govulncheck matches a package by its exact import path, while joined to
			// the module's directory a path like internal/graph or a/../a/b would
			// still find the source. fs.ValidPath is path.Clean's form, unrooted, with
			// no "." or ".." element and no empty one, so no doubled slash either.
			sub, under := strings.CutPrefix(imp.Path, a.Package.Name+"/")
			if imp.Path != a.Package.Name && (!under || sub == "." || !fs.ValidPath(sub)) {
				missing = append(missing, fmt.Sprintf("package path %s is neither the module %s nor a clean path under it, so govulncheck would match no package by it",
					imp.Path, a.Package.Name))
				continue
			}
			pkg := "."
			if under {
				pkg = sub
			}
			funcs, err := functions(source, pkg)
			// The module's own coordinates name it, not the cache it was read from.
			if errors.Is(err, fs.ErrNotExist) {
				missing = append(missing, at+" has no package "+imp.Path)
				continue
			}
			if err != nil {
				return 0, nil, fmt.Errorf("%s: %v", imp.Path, err)
			}
			for _, name := range imp.Symbols {
				total++
				if !funcs[name] {
					missing = append(missing, imp.Path+" has no function "+name+" at "+at)
				}
			}
		}
	}
	return total, missing, nil
}

// download fetches the module at <module>@<version> through the go command, in
// the environment this command was given, and returns its source as a file
// system rooted at the module, or the go command's reason why it could not.
func download(at string) (fs.FS, error) {
	out, err := exec.Command("go", "mod", "download", "-json", at).Output()
	var got struct{ Dir, Zip, Sum, Error string }
	jerr := json.Unmarshal(out, &got)
	// A module whose go.mod asks for a newer Go than the one running is fetched
	// and its zip checked as any other (Zip and Sum are set before the go command
	// reads that version), but it is not unpacked: Dir stays empty. The check
	// builds nothing, so it reads the zip itself. Only that one error is read
	// around; any other, a checksum mismatch above all, stays a refusal.
	if jerr == nil && got.Dir == "" && got.Zip != "" && got.Sum != "" && strings.HasPrefix(got.Error, at+" requires go >= ") {
		z, err := zip.OpenReader(got.Zip)
		if err != nil {
			return nil, err
		}
		// Every path in a module's zip starts with <module>@<version>/.
		return fs.Sub(z, at)
	}
	if jerr == nil && got.Error != "" {
		return nil, errors.New(got.Error)
	}
	// Failing before it prints any JSON, the go command gives its reason on
	// stderr, which Output keeps; "exit status 1" alone says nothing to fix.
	var exited *exec.ExitError
	if errors.As(err, &exited) && len(bytes.TrimSpace(exited.Stderr)) > 0 {
		return nil, errors.New(string(exited.Stderr))
	}
	if err != nil {
		return nil, err
	}
	return os.DirFS(got.Dir), nil
}

// functions is the set of names the package in dir of the module's source
// declares, in the form of Go's vulnerability database.
func functions(source fs.FS, dir string) (map[string]bool, error) {
	files, err := fs.ReadDir(source, dir)
	if err != nil {
		return nil, err
	}
	names := map[string]bool{}
	fset := token.NewFileSet()
	for _, f := range files {
		if f.IsDir() || !strings.HasSuffix(f.Name(), ".go") || strings.HasSuffix(f.Name(), "_test.go") {
			continue
		}
		file := path.Join(dir, f.Name())
		text, err := fs.ReadFile(source, file)
		if err != nil {
			return nil, err
		}
		src, err := parser.ParseFile(fset, file, text, parser.SkipObjectResolution)
		if err != nil {
			return nil, err
		}
		for _, d := range src.Decls {
			if fn, ok := d.(*ast.FuncDecl); ok {
				names[name(fn)] = true
			}
		}
	}
	return names, nil
}

// name is Func for a function and Type.Method for a method; the receiver loses
// its asterisk and its type parameters, as in Go's vulnerability database.
func name(fn *ast.FuncDecl) string {
	if fn.Recv == nil {
		return fn.Name.Name
	}
	recv := fn.Recv.List[0].Type
	if star, ok := recv.(*ast.StarExpr); ok {
		recv = star.X
	}
	// A generic type is named without its type parameters: Stream[T] is Stream.
	switch generic := recv.(type) {
	case *ast.IndexExpr:
		recv = generic.X
	case *ast.IndexListExpr:
		recv = generic.X
	}
	if id, ok := recv.(*ast.Ident); ok {
		return id.Name + "." + fn.Name.Name
	}
	return fn.Name.Name
}

// inRange says whether v lies in introduced <= v < fixed; introduced "0" is the
// first version. A version not in the form compare reads, which the schema
// refuses first, lies in no range: the entry is refused rather than passed.
func inRange(v, introduced, fixed string) bool {
	from, ok := compare(v, introduced)
	if introduced == "0" {
		from, ok = 1, true
	}
	to, okTo := compare(v, fixed)
	return ok && okTo && from >= 0 && to < 0
}

// compare orders two SemVer versions, with or without Go's leading v, as far
// as Go module versions need: MAJOR.MINOR.PATCH by number, then a pre-release
// before its release; build metadata (+incompatible) orders nothing. Not
// handled: two pre-releases of one release compare as plain text, not by
// SemVer's dot-separated rules, so rc.10 sorts before rc.9. ok is false for a
// version without three numbers.
func compare(a, b string) (c int, ok bool) {
	coreA, preA, okA := semver(a)
	coreB, preB, okB := semver(b)
	if !okA || !okB {
		return 0, false
	}
	if c := slices.Compare(coreA, coreB); c != 0 {
		return c, true
	}
	switch {
	case preA == preB:
		return 0, true
	case preA == "":
		return 1, true
	case preB == "":
		return -1, true
	}
	return strings.Compare(preA, preB), true
}

// semver splits a version into its three numbers and its pre-release.
func semver(v string) (core []int, pre string, ok bool) {
	v, _, _ = strings.Cut(strings.TrimPrefix(v, "v"), "+")
	v, pre, _ = strings.Cut(v, "-")
	parts := strings.Split(v, ".")
	if len(parts) != 3 {
		return nil, "", false
	}
	for _, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil {
			return nil, "", false
		}
		core = append(core, n)
	}
	return core, pre, true
}
