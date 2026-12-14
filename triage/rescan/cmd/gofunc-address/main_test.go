package main

import (
	"bytes"
	"debug/buildinfo"
	"debug/elf"
	"errors"
	"go/version"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// Req 6.13: govulncheck reads which functions a Go binary contains from the
// one symbol go:func.*. Where the binary still names that symbol, the address
// the command prints can be checked against the binary's own word for it.
func TestGofuncAddress_PrintsTheAddressTheSymbolTableNames(t *testing.T) {
	bin := buildProgram(t, "local", "")

	exit, stdout, stderr := runGofuncAddress(t, bin)

	if exit != 0 {
		t.Errorf("exit %d; want 0", exit)
	}
	if want := nmAddress(t, bin) + "\n"; stdout != want {
		t.Errorf("stdout is %q; want %q, the address go tool nm lists for go:func.*", stdout, want)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
}

// Req 6.13: most released binaries are stripped, and then only the Go runtime's
// own module record still holds the address. Stripping does not move it, so the
// same program built with its symbol table says what the answer must be.
func TestGofuncAddress_PrintsTheSameAddressForTheStrippedBuild(t *testing.T) {
	want := nmAddress(t, buildProgram(t, "local", "")) + "\n"
	stripped := buildProgram(t, "local", "-s -w")
	requireNoSymbolTable(t, stripped)

	exit, stdout, stderr := runGofuncAddress(t, stripped)

	if exit != 0 {
		t.Errorf("exit %d; want 0", exit)
	}
	if stdout != want {
		t.Errorf("stdout is %q; want %q, the address go tool nm lists in the unstripped build", stdout, want)
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
}

// Req 6.13: the runtime's module record is not the same in every Go release, and
// an address read from the wrong place in it looks like any other address. So
// one release of every minor the command knows is built here for real. A Go
// release that changes the runtime's layout is added here and in the command
// together.
func TestGofuncAddress_PrintsTheRightAddressForEveryGoMinorItKnows(t *testing.T) {
	if testing.Short() {
		t.Skip("-short: needs the network to download Go releases; not proven now: that the address is right for stripped builds of every Go minor release the command knows")
	}
	for _, release := range []string{
		"go1.20.14",
		"go1.21.13",
		"go1.22.12",
		"go1.23.12",
		"go1.24.13",
		"go1.25.14",
		"go1.26.11",
		"go1.27.5",
	} {
		t.Run(release, func(t *testing.T) {
			kept := buildProgram(t, release, "")
			stripped := buildProgram(t, release, "-s -w")
			requireBuiltBy(t, kept, release)
			requireBuiltBy(t, stripped, release)
			requireNoSymbolTable(t, stripped)

			exit, stdout, stderr := runGofuncAddress(t, stripped)

			if exit != 0 {
				t.Errorf("exit %d; want 0", exit)
			}
			if want := nmAddress(t, kept) + "\n"; stdout != want {
				t.Errorf("stdout is %q; want %q, the address go tool nm lists in the unstripped build", stdout, want)
			}
			if stderr != "" {
				t.Errorf("stderr must stay empty; got %q", stderr)
			}
		})
	}
}

// Req 6.16: a Go release nobody measured may keep its data elsewhere, and a wrong
// address looks like any other. So the command refuses such a binary and names the
// release, also where the symbol table still offers an address.
func TestGofuncAddress_RefusesABinaryOfAGoReleaseItDoesNotKnow(t *testing.T) {
	for _, tc := range []struct {
		name, ldflags string
		premise       func(t *testing.T, bin string)
	}{
		{"stripped", "-s -w", requireNoSymbolTable},
		{"symbol table kept", "", func(t *testing.T, bin string) { nmAddress(t, bin) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := buildProgram(t, "local", tc.ldflags)
			release := claimUnknownRelease(t, bin)
			requireBuiltBy(t, bin, release)
			tc.premise(t, bin)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, release) || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then the release %s", stderr, bin, release)
			}
		})
	}
}

// buildProgram builds a tiny linux/amd64 program with the given GOTOOLCHAIN
// and -ldflags and returns its path. Without -trimpath Go records the -ldflags
// text in the binary and that text moves what comes after it. The kept and the
// stripped build must be laid out alike, or the address the kept one names is
// not the stripped one's.
func buildProgram(t *testing.T, toolchain, ldflags string) string {
	t.Helper()
	dir := t.TempDir()
	for name, content := range map[string]string{
		"go.mod":  "module tiny\n\ngo 1.20\n",
		"main.go": "package main\n\nfunc main() { println(\"tiny\") }\n",
	} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(dir, "tiny")
	cmd := exec.Command("go", "build", "-trimpath", "-ldflags="+ldflags, "-o", bin, ".")
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), "GOTOOLCHAIN="+toolchain, "GOFLAGS=",
		"CGO_ENABLED=0", "GOOS=linux", "GOARCH=amd64")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("go build with GOTOOLCHAIN=%s: %v\n%s", toolchain, err, out)
	}
	return bin
}

// runGofuncAddress builds the command and runs it with the given arguments.
func runGofuncAddress(t *testing.T, args ...string) (exit int, stdout, stderr string) {
	t.Helper()
	command := filepath.Join(t.TempDir(), "gofunc-address")
	if out, err := exec.Command("go", "build", "-o", command, ".").CombinedOutput(); err != nil {
		t.Fatalf("go build: %v\n%s", err, out)
	}
	cmd := exec.Command(command, args...)
	var so, se bytes.Buffer
	cmd.Stdout, cmd.Stderr = &so, &se
	var exited *exec.ExitError
	if err := cmd.Run(); err != nil && !errors.As(err, &exited) {
		t.Fatal(err)
	}
	return cmd.ProcessState.ExitCode(), so.String(), se.String()
}

// requireBuiltBy stops the test when another Go release made the binary: the
// result would then be reported for a release that was never tried.
func requireBuiltBy(t *testing.T, bin, release string) {
	t.Helper()
	info, err := buildinfo.ReadFile(bin)
	if err != nil {
		t.Fatal(err)
	}
	if info.GoVersion != release {
		t.Fatalf("the program was built by %s; want %s", info.GoVersion, release)
	}
}

// claimUnknownRelease makes the binary say it was built by a Go minor no release
// has, and returns that release. Nothing else in the file changes: the new text is
// as long as the old one, so every address stays where it was.
func claimUnknownRelease(t *testing.T, bin string) string {
	t.Helper()
	info, err := buildinfo.ReadFile(bin)
	if err != nil {
		t.Fatal(err)
	}
	built := info.GoVersion
	unknown := strings.Replace(built, version.Lang(built), "go1.99", 1)
	if unknown == built || len(unknown) != len(built) {
		t.Fatalf("no unknown release of the same length can be made from %q", built)
	}
	content, err := os.ReadFile(bin)
	if err != nil {
		t.Fatal(err)
	}
	content = bytes.ReplaceAll(content, []byte(built), []byte(unknown))
	if err := os.WriteFile(bin, content, 0o755); err != nil {
		t.Fatal(err)
	}
	return unknown
}

// requireNoSymbolTable stops the test when the binary still has a symbol table:
// the command could then read the address there, and the test would prove nothing.
func requireNoSymbolTable(t *testing.T, bin string) {
	t.Helper()
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if s := f.SectionByType(elf.SHT_SYMTAB); s != nil {
		t.Fatalf("the stripped build still has the symbol table %s", s.Name)
	}
}

// nmAddress is the address go tool nm lists for go:func.*, as 0x plus hex. It
// reads the symbol table only, so it shares nothing with the command's method.
func nmAddress(t *testing.T, bin string) string {
	t.Helper()
	out, err := exec.Command("go", "tool", "nm", bin).CombinedOutput()
	if err != nil {
		t.Fatalf("go tool nm: %v\n%s", err, out)
	}
	for _, line := range strings.Split(string(out), "\n") {
		if f := strings.Fields(line); len(f) == 3 && f[2] == "go:func.*" {
			return "0x" + f[0]
		}
	}
	t.Fatal("go tool nm lists no go:func.*; the program must keep its symbol table")
	return ""
}
