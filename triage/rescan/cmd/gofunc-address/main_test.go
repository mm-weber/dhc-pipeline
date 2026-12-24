package main

import (
	"bytes"
	"debug/buildinfo"
	"debug/elf"
	"encoding/binary"
	"errors"
	"fmt"
	"go/version"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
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

// builtHere is every pair of Go release and processor the command knows: a release of
// its Go minor, the GOARCH a program is built with for that processor, and the machine
// that GOARCH gives.
var builtHere = []struct {
	release, goarch string
	machine         elf.Machine
}{
	{"go1.20.14", "amd64", elf.EM_X86_64},
	{"go1.21.13", "amd64", elf.EM_X86_64},
	{"go1.22.12", "amd64", elf.EM_X86_64},
	{"go1.23.12", "amd64", elf.EM_X86_64},
	{"go1.24.13", "amd64", elf.EM_X86_64},
	{"go1.25.14", "amd64", elf.EM_X86_64},
	{"go1.26.11", "amd64", elf.EM_X86_64},
	{"go1.27.5", "amd64", elf.EM_X86_64},
	{"go1.20.14", "arm64", elf.EM_AARCH64},
	{"go1.21.13", "arm64", elf.EM_AARCH64},
	{"go1.22.12", "arm64", elf.EM_AARCH64},
	{"go1.23.12", "arm64", elf.EM_AARCH64},
	{"go1.24.13", "arm64", elf.EM_AARCH64},
	{"go1.25.14", "arm64", elf.EM_AARCH64},
	{"go1.26.11", "arm64", elf.EM_AARCH64},
	{"go1.27.5", "arm64", elf.EM_AARCH64},
}

// Req 6.13, 6.16: an entry in gofuncPlaces that no build stands behind is a guess, and
// its address looks like any other. The builds are skipped under -short; this is not.
func TestGofuncPlaces_HoldsThePairsThatAreBuiltHereAndNoOther(t *testing.T) {
	built := map[gofuncKey]bool{}
	for _, pair := range builtHere {
		key := gofuncKey{version.Lang(pair.release), pair.machine}
		built[key] = true
		if _, known := gofuncPlaces[key]; !known {
			t.Errorf("builtHere has %s for %s, but gofuncPlaces has no entry %s for %s", pair.release, pair.goarch, key.minor, key.machine)
		}
	}
	for key := range gofuncPlaces {
		if !built[key] {
			t.Errorf("gofuncPlaces has the entry %s for %s, but no build here stands behind it", key.minor, key.machine)
		}
	}
}

// Req 6.13: the runtime's module record is not the same in every Go release, and
// an address read from the wrong place in it looks like any other address. Nothing
// says that a release lays the record out alike for every processor either. So a
// program is built here for real for every pair of Go release and processor the
// command knows; Go builds one for another processor on this machine. A pair is
// added to builtHere and to the command together.
func TestGofuncAddress_PrintsTheRightAddressForEveryPairItKnows(t *testing.T) {
	if testing.Short() {
		t.Skip("-short: needs the network to download Go releases; not proven now: that the address is right for stripped builds of every pair of Go release and processor the command knows")
	}
	for _, pair := range builtHere {
		t.Run(pair.release+"_"+pair.goarch, func(t *testing.T) {
			kept := buildSourceWith(t, "GOARCH="+pair.goarch, pair.release, "", tinySource)
			stripped := buildSourceWith(t, "GOARCH="+pair.goarch, pair.release, "-s -w", tinySource)
			requireBuiltBy(t, kept, pair.release)
			requireBuiltBy(t, stripped, pair.release)
			requireBuiltFor(t, kept, pair.machine)
			requireBuiltFor(t, stripped, pair.machine)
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

// Req 6.13, 6.16: a binary that keeps its symbol table checks the command itself.
// If the table and the module record name different addresses, the offset the
// command has for that release is wrong, and neither address is safe to print. Both
// are named, so that whoever corrects the offset sees how far apart they are.
func TestGofuncAddress_RefusesABinaryWhoseSymbolTableNamesAnotherAddress(t *testing.T) {
	bin := buildProgram(t, "local", "")
	inRecord := nmAddress(t, bin)
	inTable := moveGofuncSymbol(t, bin)
	if got := nmAddress(t, bin); got != inTable || got == inRecord {
		t.Fatalf("go tool nm lists %s for go:func.*; want %s, moved from %s", got, inTable, inRecord)
	}

	exit, stdout, stderr := runGofuncAddress(t, bin)

	if exit != 1 {
		t.Errorf("exit %d; want 1", exit)
	}
	if stdout != "" {
		t.Errorf("stdout must stay empty; got %q", stdout)
	}
	reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
	if !named || !strings.Contains(reason, inTable) || !strings.Contains(reason, inRecord) ||
		strings.Index(reason, "\n") != len(reason)-1 {
		t.Errorf("stderr is %q; want one line that names the binary %s and then both addresses, %s of the symbol table and %s of the module record", stderr, bin, inTable, inRecord)
	}
}

// Req 6.16: a stripped binary has no symbol table to contradict a wrong offset, and
// the field read by mistake may hold a real address. Go puts go:func.* in .rodata,
// from go1.26 in .gopclntab, so an address outside both comes from the wrong field.
// It is named, so that whoever corrects the offset sees what was read.
func TestGofuncAddress_RefusesAnAddressOutsideTheSectionsGoPutsItIn(t *testing.T) {
	inRecord := nmAddress(t, buildProgram(t, "local", ""))
	for _, tc := range []struct {
		name  string
		wrong func(t *testing.T, bin string) uint64
	}{
		{"start of .text", startOfText},
		{"just past the end of the section", justPastRodata},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := buildProgram(t, "local", "-s -w")
			requireNoSymbolTable(t, bin)
			wrong := tc.wrong(t, bin)
			overwriteAddress(t, bin, inRecord, wrong)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, fmt.Sprintf("%#x", wrong)) || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then the address %#x", stderr, bin, wrong)
			}
		})
	}
}

// Req 6.16: each Go release puts go:func.* in one section, .rodata up to go1.25 and
// .gopclntab from go1.26. From go1.26 the field before it in the module record and the
// one two after it hold addresses in .rodata, and the one right after it holds the end of
// .gopclntab, the first address that is no longer inside. So a read from the wrong field
// finds a real address, and a stripped binary has no symbol table to contradict it. The
// section is named, so that whoever corrects the offset sees where the address should
// have been.
func TestGofuncAddress_RefusesAnAddressInTheSectionOfOtherGoReleases(t *testing.T) {
	if testing.Short() {
		t.Skip("-short: needs the network to download Go releases; not proven now: that an address in the section where only other Go releases put go:func.* is refused")
	}
	for _, tc := range []struct{ release, right, wrong string }{
		{"go1.25.14", ".rodata", ".gopclntab"},
		{"go1.27.5", ".gopclntab", ".rodata"},
	} {
		t.Run(tc.release, func(t *testing.T) {
			kept := buildProgram(t, tc.release, "")
			bin := buildProgram(t, tc.release, "-s -w")
			requireBuiltBy(t, kept, tc.release)
			requireBuiltBy(t, bin, tc.release)
			requireNoSymbolTable(t, bin)
			wrong, _ := sectionRange(t, bin, tc.wrong)
			overwriteAddress(t, bin, nmAddress(t, kept), wrong)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, fmt.Sprintf("%#x", wrong)) || !strings.Contains(reason, tc.right) ||
				strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then the address %#x and the section %s it should be in", stderr, bin, wrong, tc.right)
			}
		})
	}
}

// Req 6.16: the command knows the module record by its first two fields only. Where
// a second place in the writable data starts the same way, nothing tells which one is
// the runtime's, and taking the first is a guess. That both give the same address is no
// proof that it is the right one. How many were found is named, so that whoever reads
// the refusal looks at the search and not at the offset.
func TestGofuncAddress_RefusesABinaryWithTwoModuleRecords(t *testing.T) {
	startOf := func(section string) func(t *testing.T, bin, inRecord string) uint64 {
		return func(t *testing.T, bin, inRecord string) uint64 {
			other, _ := sectionRange(t, bin, section)
			if fmt.Sprintf("%#x", other) == inRecord {
				t.Fatalf("both records would give %s; the second one must give another address", inRecord)
			}
			return other
		}
	}
	for _, tc := range []struct {
		name, toolchain string
		// What the second record gives for go:func.*. It lies in the right section, so
		// that the address itself is no reason to refuse.
		second func(t *testing.T, bin, inRecord string) uint64
	}{
		{"giving different addresses", "local", startOf(".rodata")},
		{"giving the same address", "local", func(t *testing.T, bin, inRecord string) uint64 {
			same, err := strconv.ParseUint(inRecord, 0, 64)
			if err != nil {
				t.Fatal(err)
			}
			return same
		}},
		// From go1.26 the runtime's record has a section of its own, .go.module, so the
		// search must not stop at the first section that holds one.
		{"in different sections", "go1.26.11", startOf(".gopclntab")},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if tc.toolchain != "local" && testing.Short() {
				t.Skip("-short: needs the network to download Go releases; not proven now: that all the writable data is searched for a second module record, and not only the first section that holds one")
			}
			inRecord := nmAddress(t, buildSource(t, tc.toolchain, "", sourceWithSpareRecord))
			bin := buildSource(t, tc.toolchain, "-s -w", sourceWithSpareRecord)
			requireNoSymbolTable(t, bin)
			table, _ := sectionRange(t, bin, ".gopclntab")
			second := tc.second(t, bin, inRecord)
			runtimes, _ := findAddress(t, bin, fmt.Sprintf("%#x", table))
			planted, _ := findAddress(t, bin, "0xfa15e00000000000")
			if tc.toolchain != "local" && runtimes.Name == planted.Name {
				t.Fatalf("both records would lie in %s; they must lie in different sections", planted.Name)
			}
			overwriteAddress(t, bin, "0xfa15e00000000000", table)
			overwriteAddress(t, bin, "0xfa15e00000000008", table+8)
			overwriteAddress(t, bin, "0xfa15e00000000320", second)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q, where one record gives %s and the other %#x", stdout, inRecord, second)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !slices.Contains(strings.Fields(reason), "2") || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then says that 2 records were found", stderr, bin)
			}
		})
	}
}

// Req 6.13, 6.16: any pointer to the function table starts like a module record. What
// tells them apart is the second field, which in a record points inside the table as
// well. If a lone pointer counted, a good binary would be refused for a second record.
func TestGofuncAddress_TellsAModuleRecordByItsSecondField(t *testing.T) {
	inRecord := nmAddress(t, buildSource(t, "local", "", sourceWithSpareRecord))
	for _, tc := range []struct {
		name   string
		second func(start, end uint64) uint64
		record bool
	}{
		{"just before the function table", func(start, end uint64) uint64 { return start - 1 }, false},
		{"start of the function table", func(start, end uint64) uint64 { return start }, true},
		{"last byte of the function table", func(start, end uint64) uint64 { return end - 1 }, true},
		{"just past the function table", func(start, end uint64) uint64 { return end }, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := buildSource(t, "local", "-s -w", sourceWithSpareRecord)
			requireNoSymbolTable(t, bin)
			start, end := sectionRange(t, bin, ".gopclntab")
			overwriteAddress(t, bin, "0xfa15e00000000000", start)
			overwriteAddress(t, bin, "0xfa15e00000000008", tc.second(start, end))

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if tc.record {
				if exit != 1 || stdout != "" || !slices.Contains(strings.Fields(stderr), "2") {
					t.Errorf("exit %d, stdout %q, stderr %q; want exit 1, nothing on stdout and a refusal that says 2 records were found", exit, stdout, stderr)
				}
				return
			}
			if exit != 0 || stdout != inRecord+"\n" || stderr != "" {
				t.Errorf("exit %d, stdout %q, stderr %q; want exit 0 and only %s, the address in the one real record", exit, stdout, stderr, inRecord)
			}
		})
	}
}

// Req 6.13, 6.16: whatever the command is given, it answers with an address it is sure
// of or with a refusal that names the file. A crash names neither the file nor a reason,
// and an address on stdout would be taken for an answer. Up to go1.25 Go keeps the
// function table of a position-independent build in another section, where the command
// does not look, so such a build is refused too, also where its symbol table still
// offers an address.
func TestGofuncAddress_RefusesWhatItCannotRead(t *testing.T) {
	for _, tc := range []struct {
		name  string
		input func(t *testing.T) string
	}{
		{"file that does not exist", func(t *testing.T) string { return filepath.Join(t.TempDir(), "missing") }},
		{"directory", func(t *testing.T) string { return t.TempDir() }},
		// Longer than the 16 bytes an ELF file starts with, or it fails like the empty one.
		{"text file", func(t *testing.T) string { return writeFile(t, "a text file, and not a binary\n") }},
		{"empty file", func(t *testing.T) string { return writeFile(t, "") }},
		{"ELF binary that is not a Go program", shellOfThisMachine},
		{"position-independent build of go1.25 with its symbol table", func(t *testing.T) string {
			if testing.Short() {
				t.Skip("-short: needs the network to download Go releases; not proven now: that a position-independent build of go1.25 is refused although its symbol table offers an address")
			}
			bin := buildPositionIndependent(t, "go1.25.14", "amd64", elf.EM_X86_64, "", ".data.rel.ro.gopclntab")
			nmAddress(t, bin)
			return bin
		}},
		{"position-independent build of go1.25, stripped", func(t *testing.T) string {
			if testing.Short() {
				t.Skip("-short: needs the network to download Go releases; not proven now: that a stripped position-independent build of go1.25 is refused")
			}
			bin := buildPositionIndependent(t, "go1.25.14", "amd64", elf.EM_X86_64, "-s -w", ".data.rel.ro.gopclntab")
			requireNoSymbolTable(t, bin)
			return bin
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			path := tc.input(t)

			exit, stdout, stderr := runGofuncAddress(t, path)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+path+": ")
			if !named || strings.TrimSpace(reason) == "" || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the file %s and then a reason", stderr, path)
			}
			if strings.Contains(reason, "panic") || strings.Contains(reason, "runtime error") {
				t.Errorf("stderr is %q; want a reason, not a crash", stderr)
			}
		})
	}

	// A binary the command can read, so that only the number of arguments is wrong.
	good := buildProgram(t, "local", "")
	for _, tc := range []struct {
		name string
		args []string
	}{
		{"no argument", nil},
		{"two arguments", []string{good, good}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			exit, stdout, stderr := runGofuncAddress(t, tc.args...)

			if exit != 2 {
				t.Errorf("exit %d; want 2", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			if want := "usage: gofunc-address <binary>\n"; stderr != want {
				t.Errorf("stderr is %q; want %q", stderr, want)
			}
		})
	}
}

// Req 6.16: a section header that gives the symbol table no bytes makes the file claim a
// symbol table that it does not hold. Go releases disagree on such a file. Up to go1.25,
// Go's ELF reader crashes on it; from go1.26 on, the reader takes it for a stripped
// binary, and the command would print an address without the check against the symbol
// table that the file claims to offer. The command must give the same answer whichever
// Go built it, so it refuses the file with a reason and not with a crash.
func TestGofuncAddress_RefusesAMalformedELFFileWithoutACrash(t *testing.T) {
	bin := buildProgram(t, "local", "")
	claimEmptySymbolTable(t, bin)

	exit, stdout, stderr := runGofuncAddress(t, bin)

	if exit != 1 {
		t.Errorf("exit %d; want 1", exit)
	}
	if stdout != "" {
		t.Errorf("stdout must stay empty; got %q", stdout)
	}
	reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
	if !named || strings.TrimSpace(reason) == "" || strings.Index(reason, "\n") != len(reason)-1 {
		t.Errorf("stderr is %q; want one line that names the binary %s and then a reason", stderr, bin)
	}
	if strings.Contains(reason, "panic") || strings.Contains(reason, "runtime error") {
		t.Errorf("stderr is %q; want a reason, not a crash", stderr)
	}
}

// Req 6.13, 6.16: the runtime reads its module record from memory, so a section that is
// never loaded cannot hold it, whatever it looks like. Counting such a section would
// refuse a good binary, and reading it would let a small compressed one fill the memory.
func TestGofuncAddress_IgnoresAModuleRecordInASectionThatIsNotLoaded(t *testing.T) {
	// Go compresses its debug sections, and a compressed one has no plain bytes to overwrite.
	bin := buildProgram(t, "local", "-compressdwarf=false")
	want := nmAddress(t, bin)
	// In the right section, so that the address itself is no reason to refuse.
	other, _ := sectionRange(t, bin, ".rodata")
	if fmt.Sprintf("%#x", other) == want {
		t.Fatalf("both records would give %s; the one that is not loaded must give another address", want)
	}
	addUnloadedRecord(t, bin, other)

	exit, stdout, stderr := runGofuncAddress(t, bin)

	if exit != 0 {
		t.Errorf("exit %d; want 0", exit)
	}
	if stdout != want+"\n" {
		t.Errorf("stdout is %q; want %q, the address go tool nm lists for go:func.*", stdout, want+"\n")
	}
	if stderr != "" {
		t.Errorf("stderr must stay empty; got %q", stderr)
	}
}

// Req 6.16: a binary that is refused is reported as not measured, by its name and its Go
// release. The release is what somebody needs first: most refusals mean that the command
// does not know that release well enough, so the refusal has to say which one it was.
func TestGofuncAddress_NamesTheGoReleaseInEveryRefusalOnceItIsKnown(t *testing.T) {
	for _, tc := range []struct {
		name  string
		input func(t *testing.T) string
	}{
		{"symbol table names another address", func(t *testing.T) string {
			bin := buildProgram(t, "local", "")
			moveGofuncSymbol(t, bin)
			return bin
		}},
		{"no section .gopclntab", func(t *testing.T) string {
			bin := buildProgram(t, "local", "-s -w")
			renameSection(t, bin, ".gopclntab", ".gopclnta_")
			return bin
		}},
		{"no module record", func(t *testing.T) string {
			bin := buildProgram(t, "local", "-s -w")
			// The record starts with the address of the function table.
			table, _ := sectionRange(t, bin, ".gopclntab")
			overwriteAddress(t, bin, fmt.Sprintf("%#x", table), 0)
			return bin
		}},
		{"two module records", func(t *testing.T) string {
			bin := buildSource(t, "local", "-s -w", sourceWithSpareRecord)
			table, _ := sectionRange(t, bin, ".gopclntab")
			other, _ := sectionRange(t, bin, ".rodata")
			overwriteAddress(t, bin, "0xfa15e00000000000", table)
			overwriteAddress(t, bin, "0xfa15e00000000008", table+8)
			overwriteAddress(t, bin, "0xfa15e00000000320", other)
			return bin
		}},
		{"address outside its section", func(t *testing.T) string {
			inRecord := nmAddress(t, buildProgram(t, "local", ""))
			bin := buildProgram(t, "local", "-s -w")
			overwriteAddress(t, bin, inRecord, startOfText(t, bin))
			return bin
		}},
		{"malformed symbol table", func(t *testing.T) string {
			bin := buildProgram(t, "local", "")
			claimEmptySymbolTable(t, bin)
			return bin
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := tc.input(t)
			info, err := buildinfo.ReadFile(bin)
			if err != nil {
				t.Fatal(err)
			}

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, info.GoVersion) || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then the Go release %s", stderr, bin, info.GoVersion)
			}
		})
	}
}

// Req 6.16: a refusal is printed in the log of a GitHub Actions job, where a line that
// starts with "::error" is a command to GitHub. Section names and the Go release are text
// out of the binary, so a line break in them must not start a line of its own.
func TestGofuncAddress_KeepsARefusalOnOneLineWhateverTheBinarySays(t *testing.T) {
	for _, tc := range []struct {
		name   string
		inject func(t *testing.T, bin string)
	}{
		{"section name", func(t *testing.T, bin string) {
			const injected = "\n::error::"
			// More bytes than the file has, so that the section cannot be read and is named.
			overwriteInSectionHeader(t, bin, ".noptrdata", 32, 1<<40)
			renameSection(t, bin, ".noptrdata", injected)
			f, err := elf.Open(bin)
			if err != nil {
				t.Fatal(err)
			}
			defer f.Close()
			s := f.Section(injected)
			if s == nil || s.Type != elf.SHT_PROGBITS || s.Flags != elf.SHF_WRITE|elf.SHF_ALLOC {
				t.Fatalf("the binary must have a writable, loaded section named %q; got %+v", injected, s)
			}
			if _, err := s.Data(); err == nil {
				t.Fatalf("the data of the section %q must not be readable", injected)
			}
		}},
		{"Go release", func(t *testing.T, bin string) {
			info, err := buildinfo.ReadFile(bin)
			if err != nil {
				t.Fatal(err)
			}
			const injected = "\n::error"
			padding := len(info.GoVersion) - len(injected)
			if padding < 0 {
				t.Fatalf("%q has no room for %q", info.GoVersion, injected)
			}
			overwriteRelease(t, bin, info.GoVersion, injected+strings.Repeat(":", padding))
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := buildProgram(t, "local", "-s -w")
			tc.inject(t, bin)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || strings.TrimSpace(reason) == "" || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then a reason", stderr, bin)
			}
		})
	}
}

// Req 6.13: a binary is read only for a pair of Go release and processor that a build
// in builtHere stands behind, and no build there is for riscv64 or for 386. On riscv64,
// a 64-bit processor like those that are read, the address may well be right, but
// nothing here would notice if it were not. The machine is named, or whoever reads the
// refusal would look for the fault in the module record.
func TestGofuncAddress_RefusesABinaryForAnotherProcessor(t *testing.T) {
	for _, tc := range []struct {
		goarch  string
		machine elf.Machine
	}{
		{"riscv64", elf.EM_RISCV},
		{"386", elf.EM_386},
	} {
		t.Run(tc.goarch, func(t *testing.T) {
			bin := buildSourceWith(t, "GOARCH="+tc.goarch, "local", "", tinySource)
			requireBuiltFor(t, bin, tc.machine)
			inTable := nmAddress(t, bin)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q, where go tool nm lists %s", stdout, inTable)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, tc.machine.String()) || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then the machine %s", stderr, bin, tc.machine)
			}
		})
	}
}

// Req 6.13: a program built with a Go experiment is a build of its release like any other,
// and its module record is laid out the same. Go adds the experiment to the release it
// records in the binary, up to go1.25 after a space and from go1.26 after a hyphen, so
// both spellings must be read as the release they start with.
func TestGofuncAddress_PrintsTheAddressForABuildWithAGoExperiment(t *testing.T) {
	if testing.Short() {
		t.Skip("-short: needs the network to download Go releases; not proven now: that a binary built with a Go experiment is read like any other build of its release")
	}
	for _, tc := range []struct{ release, recorded string }{
		{"go1.25.14", "go1.25.14 X:jsonv2"},
		{"go1.26.11", "go1.26.11-X:jsonv2"},
	} {
		t.Run(tc.release, func(t *testing.T) {
			kept := buildSourceWith(t, "GOEXPERIMENT=jsonv2", tc.release, "", tinySource)
			stripped := buildSourceWith(t, "GOEXPERIMENT=jsonv2", tc.release, "-s -w", tinySource)
			requireBuiltBy(t, kept, tc.recorded)
			requireBuiltBy(t, stripped, tc.recorded)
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

// Req 6.13: from go1.26 a position-independent build keeps its function table in
// .gopclntab like any other build, and its module record in the file holds the same
// addresses its symbol table names. So it is read and not refused. What the linker
// leaves in the file of such a build is each processor's own matter, so the build is
// made for both processors the command reads, and each is held to the address its own
// unstripped build names.
func TestGofuncAddress_PrintsTheAddressForAPositionIndependentBuildOfGo127(t *testing.T) {
	if testing.Short() {
		t.Skip("-short: needs the network to download Go releases; not proven now: that the address is right for a position-independent build of go1.27 for amd64 and for arm64")
	}
	for _, pair := range []struct {
		goarch  string
		machine elf.Machine
	}{
		{"amd64", elf.EM_X86_64},
		{"arm64", elf.EM_AARCH64},
	} {
		t.Run(pair.goarch, func(t *testing.T) {
			kept := buildPositionIndependent(t, "go1.27.5", pair.goarch, pair.machine, "", ".gopclntab")
			stripped := buildPositionIndependent(t, "go1.27.5", pair.goarch, pair.machine, "-s -w", ".gopclntab")
			requireNoSymbolTable(t, stripped)
			want := nmAddress(t, kept) + "\n"
			for _, tc := range []struct{ name, bin string }{
				{"symbol table kept", kept},
				{"stripped", stripped},
			} {
				t.Run(tc.name, func(t *testing.T) {
					exit, stdout, stderr := runGofuncAddress(t, tc.bin)

					if exit != 0 {
						t.Errorf("exit %d; want 0", exit)
					}
					if stdout != want {
						t.Errorf("stdout is %q; want %q, the address go tool nm lists in the unstripped build", stdout, want)
					}
					if stderr != "" {
						t.Errorf("stderr must stay empty; got %q", stderr)
					}
				})
			}
		})
	}
}

// Req 6.16: where a part of the binary the answer rests on is damaged or missing, the
// answer is a refusal. Passing over that part would print an address that one check less
// stands behind, and nobody would see it. What is wrong is named, because each of these
// is found by a check of its own and not by the one that catches a crash.
func TestGofuncAddress_RefusesABinaryWithADamagedSection(t *testing.T) {
	for _, tc := range []struct {
		name  string
		input func(t *testing.T) string
		says  string
	}{
		{"symbol table that is not a whole number of entries", func(t *testing.T) string {
			bin := buildProgram(t, "local", "")
			start, end := sectionRange(t, bin, ".symtab")
			overwriteInSectionHeader(t, bin, ".symtab", 32, end-start-1)
			return bin
		}, "symbol"},
		{"writable section that cannot be read", func(t *testing.T) string {
			bin := buildProgram(t, "local", "-s -w")
			table, _ := sectionRange(t, bin, ".gopclntab")
			if s, _ := findAddress(t, bin, fmt.Sprintf("%#x", table)); s.Name == ".data" {
				t.Fatal("the module record lies in .data; it must lie in another section, so that passing over .data would still find it")
			}
			// More bytes than the file has.
			overwriteInSectionHeader(t, bin, ".data", 32, 1<<40)
			return bin
		}, ".data"},
		{"module record cut off by the end of its section", func(t *testing.T) string {
			inRecord := nmAddress(t, buildProgram(t, "local", ""))
			bin := buildProgram(t, "local", "-s -w")
			s, place := findAddress(t, bin, inRecord)
			// The last byte of the address is outside.
			overwriteInSectionHeader(t, bin, s.Name, 32, place+7)
			return bin
		}, "no module record"},
		{"no section where the release puts the address", func(t *testing.T) string {
			if testing.Short() {
				t.Skip("-short: needs the network to download Go releases; not proven now: that a binary without the section its Go release puts the address in is refused")
			}
			// From go1.26 that section is .gopclntab, without which no record is found at all.
			bin := buildProgram(t, "go1.25.14", "-s -w")
			requireBuiltBy(t, bin, "go1.25.14")
			renameSection(t, bin, ".rodata", ".rodat_")
			return bin
		}, ".rodata"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bin := tc.input(t)

			exit, stdout, stderr := runGofuncAddress(t, bin)

			if exit != 1 {
				t.Errorf("exit %d; want 1", exit)
			}
			if stdout != "" {
				t.Errorf("stdout must stay empty; got %q", stdout)
			}
			reason, named := strings.CutPrefix(stderr, "gofunc-address: "+bin+": ")
			if !named || !strings.Contains(reason, tc.says) || strings.Index(reason, "\n") != len(reason)-1 {
				t.Errorf("stderr is %q; want one line that names the binary %s and then says %q", stderr, bin, tc.says)
			}
		})
	}
}

// sourceWithSpareRecord is a program with room in its writable data for a second
// module record. Each value there is found by itself and replaced: the one at offset
// 0, at 8, and at 320 (40 times 8), where the record holds the address of go:func.*
// up to go1.26. The program writes to the array, so that it stays writable data.
const sourceWithSpareRecord = `package main

var spare = [50]uint64{0: 0xfa15e00000000000, 1: 0xfa15e00000000008, 40: 0xfa15e00000000320}

func main() { spare[2]++; println(spare[2]) }
`

// buildProgram builds the smallest program, for every test that needs nothing
// special in it.
func buildProgram(t *testing.T, toolchain, ldflags string, flags ...string) string {
	t.Helper()
	return buildSource(t, toolchain, ldflags, tinySource, flags...)
}

const tinySource = "package main\n\nfunc main() { println(\"tiny\") }\n"

// buildPositionIndependent builds that program with -buildmode=pie for the given GOARCH
// and stops the test unless the build is for the given machine and Go keeps its function
// table in the given section: .data.rel.ro.gopclntab up to go1.25, .gopclntab as in any
// other build from go1.26.
func buildPositionIndependent(t *testing.T, release, goarch string, machine elf.Machine, ldflags, functionTable string) string {
	t.Helper()
	bin := buildSourceWith(t, "GOARCH="+goarch, release, ldflags, tinySource, "-buildmode=pie")
	requireBuiltBy(t, bin, release)
	requireBuiltFor(t, bin, machine)
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if f.Type != elf.ET_DYN {
		t.Fatalf("the build is %s; want %s, a position-independent one", f.Type, elf.ET_DYN)
	}
	for _, name := range []string{".gopclntab", ".data.rel.ro.gopclntab"} {
		if found := f.Section(name) != nil; found != (name == functionTable) {
			t.Fatalf("the build of %s has a section %s: %t; want its function table in %s only", release, name, found, functionTable)
		}
	}
	return bin
}

// buildSource builds a tiny linux/amd64 program with the given GOTOOLCHAIN,
// -ldflags and further build flags and returns its path. Without -trimpath Go records the -ldflags
// text in the binary and that text moves what comes after it. The kept and the
// stripped build must be laid out alike, or the address the kept one names is
// not the stripped one's.
func buildSource(t *testing.T, toolchain, ldflags, source string, flags ...string) string {
	t.Helper()
	return buildSourceWith(t, "GOARCH=amd64", toolchain, ldflags, source, flags...)
}

// buildSourceWith is buildSource with one more setting in the environment of go build,
// as NAME=value. It also replaces one that buildSource makes.
func buildSourceWith(t *testing.T, setting, toolchain, ldflags, source string, flags ...string) string {
	t.Helper()
	dir := t.TempDir()
	for name, content := range map[string]string{
		"go.mod":  "module tiny\n\ngo 1.20\n",
		"main.go": source,
	} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	bin := filepath.Join(dir, "tiny")
	args := append([]string{"build", "-trimpath", "-ldflags=" + ldflags, "-o", bin}, flags...)
	cmd := exec.Command("go", append(args, ".")...)
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), "GOTOOLCHAIN="+toolchain, "GOFLAGS=",
		"CGO_ENABLED=0", "GOOS=linux", "GOARCH=amd64", setting)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("go build with GOTOOLCHAIN=%s: %v\n%s", toolchain, err, out)
	}
	return bin
}

// writeFile writes a file with the given content and returns its path.
func writeFile(t *testing.T, content string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "file")
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

// shellOfThisMachine is the path of sh: a real ELF binary that is no Go program. Both
// are checked, or the refusal would show something else.
func shellOfThisMachine(t *testing.T) string {
	t.Helper()
	sh, err := exec.LookPath("sh")
	if err != nil {
		t.Fatal(err)
	}
	f, err := elf.Open(sh)
	if err != nil {
		t.Fatalf("%s must be an ELF binary: %v", sh, err)
	}
	f.Close()
	if info, err := buildinfo.ReadFile(sh); err == nil {
		t.Fatalf("%s must not be a Go program; it was built by %s", sh, info.GoVersion)
	}
	return sh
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

// requireBuiltFor stops the test when the binary is for another processor: the
// result would then be reported for a processor that was never tried.
func requireBuiltFor(t *testing.T, bin string, machine elf.Machine) {
	t.Helper()
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if f.Machine != machine {
		t.Fatalf("the program is for %s; want %s", f.Machine, machine)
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
	overwriteRelease(t, bin, built, unknown)
	return unknown
}

// overwriteRelease replaces the Go release the binary says it was built by with another
// text of the same length.
func overwriteRelease(t *testing.T, bin, built, claimed string) {
	t.Helper()
	content, err := os.ReadFile(bin)
	if err != nil {
		t.Fatal(err)
	}
	content = bytes.ReplaceAll(content, []byte(built), []byte(claimed))
	if err := os.WriteFile(bin, content, 0o755); err != nil {
		t.Fatal(err)
	}
	requireBuiltBy(t, bin, claimed)
}

// renameSection overwrites the name of a section in the section name table with another
// one of the same length.
func renameSection(t *testing.T, bin, old, name string) {
	t.Helper()
	if len(name) != len(old) {
		t.Fatalf("the new name %q must be as long as the old one, %q", name, old)
	}
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	names := f.Section(".shstrtab")
	content, err := names.Data()
	if err != nil {
		t.Fatal(err)
	}
	// With the zero byte on both sides, so that it is this name and not part of another.
	entry := []byte("\x00" + old + "\x00")
	if n := bytes.Count(content, entry); n != 1 {
		t.Fatalf("the section name table holds %s %d times; want once", old, n)
	}
	out, err := os.OpenFile(bin, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer out.Close()
	if _, err := out.WriteAt([]byte(name), int64(names.Offset)+int64(bytes.Index(content, entry))+1); err != nil {
		t.Fatal(err)
	}
}

// moveGofuncSymbol adds 8 to the address the binary's symbol table gives go:func.*
// and returns the new address, as 0x plus hex. Nothing else in the file changes, so
// the module record still holds the old one.
func moveGofuncSymbol(t *testing.T, bin string) string {
	t.Helper()
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	symbols, err := f.Symbols()
	if err != nil {
		t.Fatal(err)
	}
	i := slices.IndexFunc(symbols, func(s elf.Symbol) bool { return s.Name == "go:func.*" })
	if i < 0 {
		t.Fatal("the symbol table names no go:func.*; the program must keep its symbol table")
	}
	moved := symbols[i].Value + 8
	value := make([]byte, 8)
	f.ByteOrder.PutUint64(value, moved)
	// Symbols leaves out the table's empty first entry, hence i+1. The value is
	// the 8 bytes at offset 8 of an entry.
	entry := f.SectionByType(elf.SHT_SYMTAB).Offset + uint64(i+1)*elf.Sym64Size
	out, err := os.OpenFile(bin, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer out.Close()
	if _, err := out.WriteAt(value, int64(entry)+8); err != nil {
		t.Fatal(err)
	}
	return fmt.Sprintf("%#x", moved)
}

// claimEmptySymbolTable sets the size in the section header of .symtab to 0. The table
// itself and everything else in the file stay as they were.
func claimEmptySymbolTable(t *testing.T, bin string) {
	t.Helper()
	if start, end := sectionRange(t, bin, ".symtab"); start == end {
		t.Fatal("the program has no symbol table to start with; it must keep it")
	}
	overwriteInSectionHeader(t, bin, ".symtab", 32, 0)
	if start, end := sectionRange(t, bin, ".symtab"); start != end {
		t.Fatalf("the section header of .symtab still gives it %d bytes; want 0", end-start)
	}
}

// addUnloadedRecord writes the start of a module record, with the given address for
// go:func.*, over the debug section .debug_info and marks that section writable. It
// stays a section that is not loaded, so the program never sees the record.
func addUnloadedRecord(t *testing.T, bin string, address uint64) {
	t.Helper()
	const section = ".debug_info"
	overwriteInSectionHeader(t, bin, section, 8, uint64(elf.SHF_WRITE))
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	table, _ := sectionRange(t, bin, ".gopclntab")
	record := make([]byte, 328)
	f.ByteOrder.PutUint64(record, table)
	f.ByteOrder.PutUint64(record[8:], table+8)
	f.ByteOrder.PutUint64(record[320:], address)
	s := f.Section(section)
	if s.Type != elf.SHT_PROGBITS || s.Flags != elf.SHF_WRITE || s.Size < uint64(len(record)) {
		t.Fatalf("%s is %s with the flags %s and %d bytes; want SHT_PROGBITS, writable and not loaded, with room for %d", section, s.Type, s.Flags, s.Size, len(record))
	}
	out, err := os.OpenFile(bin, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer out.Close()
	if _, err := out.WriteAt(record, int64(s.Offset)); err != nil {
		t.Fatal(err)
	}
}

// overwriteInSectionHeader replaces the 8 bytes at the given offset in the header of
// the named section: the flags are at 8, the size is at 32. debug/elf does not say where
// a section header is, so its place is worked out from the ELF header.
func overwriteInSectionHeader(t *testing.T, bin, section string, offset int64, replacement uint64) {
	t.Helper()
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	i := slices.IndexFunc(f.Sections, func(s *elf.Section) bool { return s.Name == section })
	if i < 0 {
		t.Fatalf("the program has no section %s", section)
	}
	file, err := os.OpenFile(bin, os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	var header elf.Header64
	if err := binary.Read(file, f.ByteOrder, &header); err != nil {
		t.Fatal(err)
	}
	value := make([]byte, 8)
	f.ByteOrder.PutUint64(value, replacement)
	if _, err := file.WriteAt(value, int64(header.Shoff)+int64(i)*int64(header.Shentsize)+offset); err != nil {
		t.Fatal(err)
	}
}

// startOfText is the address of the binary's first instruction section: a real
// address, in a place that never holds go:func.*.
func startOfText(t *testing.T, bin string) uint64 {
	t.Helper()
	start, _ := sectionRange(t, bin, ".text")
	return start
}

// justPastRodata is the first address after .rodata, so that a check that is off by
// one shows. Where .gopclntab begins right there, the address is a good one from
// go1.26 on, and the first address after .gopclntab is taken instead.
func justPastRodata(t *testing.T, bin string) uint64 {
	t.Helper()
	_, past := sectionRange(t, bin, ".rodata")
	if start, end := sectionRange(t, bin, ".gopclntab"); past >= start && past < end {
		t.Logf("the address just past .rodata, %#x, belongs to .gopclntab; taken instead: %#x, just past .gopclntab", past, end)
		return end
	}
	return past
}

// sectionRange is the section's first address and the first one after it, as its
// section header gives them.
func sectionRange(t *testing.T, bin, name string) (start, end uint64) {
	t.Helper()
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	s := f.Section(name)
	if s == nil {
		t.Fatalf("the program has no section %s", name)
	}
	return s.Addr, s.Addr + s.Size
}

// overwriteAddress replaces the address old, 0x plus hex, in the binary's writable
// data with another one.
func overwriteAddress(t *testing.T, bin, old string, replacement uint64) {
	t.Helper()
	s, place := findAddress(t, bin, old)
	value := make([]byte, 8)
	binary.LittleEndian.PutUint64(value, replacement)
	out, err := os.OpenFile(bin, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer out.Close()
	if _, err := out.WriteAt(value, int64(s.Offset+place)); err != nil {
		t.Fatal(err)
	}
}

// findAddress is the section of the binary's writable data that holds the address, 0x
// plus hex, and its place there. It is found by the address itself and not by the
// command's search for the module record, so it must be the only one.
func findAddress(t *testing.T, bin, address string) (section elf.SectionHeader, place uint64) {
	t.Helper()
	value, err := strconv.ParseUint(address, 0, 64)
	if err != nil {
		t.Fatal(err)
	}
	f, err := elf.Open(bin)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	held := make([]byte, 8)
	f.ByteOrder.PutUint64(held, value)
	found := 0
	for _, s := range f.Sections {
		if s.Type != elf.SHT_PROGBITS || s.Flags&elf.SHF_WRITE == 0 {
			continue
		}
		data, err := s.Data()
		if err != nil {
			t.Fatal(err)
		}
		if n := bytes.Count(data, held); n > 0 {
			found += n
			section, place = s.SectionHeader, uint64(bytes.Index(data, held))
		}
	}
	if found != 1 {
		t.Fatalf("the writable data holds the address %s %d times; want once, or its place is not certain", address, found)
	}
	return section, place
}

// requireNoSymbolTable stops the test when the binary still has a symbol table:
// the test would then not show that the command works without one.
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
