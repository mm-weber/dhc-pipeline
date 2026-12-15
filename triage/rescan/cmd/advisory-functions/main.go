// Command advisory-functions checks that every function an entry of
// triage/go-advisories/ names exists in its module (Req 6.69). govulncheck
// reads a name its package lacks as absent, without a word (measured
// 2026-12-15), so a misspelt name would hide a vulnerable function. Every name
// is therefore looked up in the module's source at the version the entry was
// read from, database_specific.functions_read_at. The go command fetches the
// module (go mod download, which the Go checksum database verifies) and
// go/parser reads each named package's files, tests left out. Names follow Go's
// vulnerability database: Func, and Type.Method for a method, with no asterisk
// for a pointer receiver.
//
// Usage:
//
//	advisory-functions <entry.json>...
//
// Exit 0: stdout has one line per entry, its id and how many of its names were
// found. Exit 1: a module cannot be fetched at that version, or a package of it
// cannot be read; stderr names the entry and the reason in one line. Exit 2: no
// entry given, or an entry that cannot be read.
package main

import (
	"encoding/json"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// entry is the part of an OSV record the check reads.
type entry struct {
	ID       string `json:"id"`
	Affected []struct {
		Package struct {
			Name string `json:"name"`
		} `json:"package"`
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
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: advisory-functions <entry.json>...")
		os.Exit(2)
	}
	for _, path := range os.Args[1:] {
		var e entry
		data, err := os.ReadFile(path)
		if err == nil {
			err = json.Unmarshal(data, &e)
		}
		if err != nil {
			fmt.Fprintf(os.Stderr, "advisory-functions: %s: %v\n", path, err)
			os.Exit(2)
		}
		found, total, err := count(e)
		if err != nil {
			fmt.Fprintf(os.Stderr, "advisory-functions: %s: %v\n", e.ID, err)
			os.Exit(1)
		}
		fmt.Printf("%s: %d of %d functions found\n", e.ID, found, total)
	}
}

// count is how many of the names the entry lists its packages hold, and how
// many it lists.
func count(e entry) (found, total int, err error) {
	for _, a := range e.Affected {
		dir, err := download(a.Package.Name, a.DatabaseSpecific.FunctionsReadAt)
		if err != nil {
			return 0, 0, err
		}
		for _, imp := range a.EcosystemSpecific.Imports {
			pkgDir := filepath.Join(dir, filepath.FromSlash(strings.TrimPrefix(imp.Path, a.Package.Name)))
			funcs, err := functions(pkgDir)
			if err != nil {
				return 0, 0, fmt.Errorf("%s: %v", imp.Path, err)
			}
			for _, name := range imp.Symbols {
				total++
				if funcs[name] {
					found++
				}
			}
		}
	}
	return found, total, nil
}

// download fetches the module at the version through the go command, in the
// environment this command was given, and returns the directory of its source.
func download(module, version string) (string, error) {
	out, err := exec.Command("go", "mod", "download", "-json", module+"@"+version).Output()
	var got struct{ Dir, Error string }
	if jerr := json.Unmarshal(out, &got); jerr == nil && got.Error != "" {
		return "", fmt.Errorf("go mod download %s@%s: %s", module, version, got.Error)
	}
	if err != nil {
		return "", fmt.Errorf("go mod download %s@%s: %v", module, version, err)
	}
	return got.Dir, nil
}

// functions is the set of names the package in dir declares, in the form of Go's
// vulnerability database.
func functions(dir string) (map[string]bool, error) {
	files, err := os.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	names := map[string]bool{}
	fset := token.NewFileSet()
	for _, f := range files {
		if f.IsDir() || !strings.HasSuffix(f.Name(), ".go") || strings.HasSuffix(f.Name(), "_test.go") {
			continue
		}
		src, err := parser.ParseFile(fset, filepath.Join(dir, f.Name()), nil, parser.SkipObjectResolution)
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
// its asterisk, as in Go's vulnerability database.
func name(fn *ast.FuncDecl) string {
	if fn.Recv == nil {
		return fn.Name.Name
	}
	recv := fn.Recv.List[0].Type
	if star, ok := recv.(*ast.StarExpr); ok {
		recv = star.X
	}
	if id, ok := recv.(*ast.Ident); ok {
		return id.Name + "." + fn.Name.Name
	}
	return fn.Name.Name
}
