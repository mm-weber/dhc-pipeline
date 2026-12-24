// Command gofunc-address prints the address of the symbol go:func.* of a Go
// binary, for the pull request's govulncheck step (Req 6.13): govulncheck reads
// which functions a binary contains, inlined copies included, from that symbol.
// The address is read from the Go runtime's module record, which a stripped binary
// still has. Where the binary's symbol table names go:func.*, it is the control:
// the two must give the same address. The command reads a binary only for a pair
// of Go release and processor in gofuncPlaces, the pairs its answers are tested on.
//
// Usage:
//
//	gofunc-address <binary>
//
// Exit 0: stdout is the address, 0x plus lowercase hex. Exit 1: the binary
// cannot be read, was built by a Go release whose module record the command does
// not know for the binary's processor, has no module record the command
// can find or more than one, names another address in its symbol table, or has an
// address in the record that lies outside the section its Go release puts go:func.*
// in; stdout is empty and stderr gives the reason in one line, with the Go release
// once that is known. Exit 2: wrong number of arguments.
package main

import (
	"debug/buildinfo"
	"debug/elf"
	"errors"
	"fmt"
	"go/version"
	"os"
	"strings"
)

// gofuncKey is a Go minor release and the processor a binary is built for.
type gofuncKey struct {
	minor   string
	machine elf.Machine
}

// gofuncPlaces is, by Go minor release and processor, the offset at which the module
// record holds the address of go:func.*, and the section that address lies in. The
// offset is that of the field gofunc of the struct moduledata in the release's
// src/runtime/symtab.go. Every pair is written out, because a release or a
// processor nobody measured must not inherit either. A new pair needs its entry
// here and in builtHere, the suite's list of the pairs that
// TestGofuncAddress_PrintsTheRightAddressForEveryPairItKnows builds a program for.
var gofuncPlaces = map[gofuncKey]struct {
	offset  int
	section string
}{
	{"go1.20", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.21", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.22", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.23", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.24", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.25", elf.EM_X86_64}:  {320, ".rodata"},
	{"go1.26", elf.EM_X86_64}:  {320, ".gopclntab"},
	{"go1.27", elf.EM_X86_64}:  {344, ".gopclntab"},
	{"go1.20", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.21", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.22", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.23", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.24", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.25", elf.EM_AARCH64}: {320, ".rodata"},
	{"go1.26", elf.EM_AARCH64}: {320, ".gopclntab"},
	{"go1.27", elf.EM_AARCH64}: {344, ".gopclntab"},
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: gofunc-address <binary>")
		os.Exit(2)
	}
	addr, err := gofuncAddress(os.Args[1])
	if err != nil {
		fmt.Fprintf(os.Stderr, "gofunc-address: %s: %v\n", os.Args[1], err)
		os.Exit(1)
	}
	fmt.Printf("%#x\n", addr)
}

// gofuncAddress is the address of go:func.* in the module record. A symbol table
// that names another address is a refusal: the offset for that release is then
// wrong, or the binary is, and nothing here tells which. A pair of release and
// processor missing from gofuncPlaces is refused before either is read: nobody has
// measured where such a binary keeps that data, and a wrong address looks like any
// other.
//
// An address outside the section its release puts go:func.* in is refused too. One
// inside is no proof of the right field: up to go1.25 the fields on both sides of
// it also point into .rodata, so there the suite's build per pair is what
// proves the offset.
func gofuncAddress(path string) (_ uint64, err error) {
	// debug/elf checks little of what a file says about itself, and its documentation
	// says that a malformed file may make it panic. Uncaught, that would exit with 2,
	// the code for a wrong number of arguments.
	//
	// The Go release is added here and not in each refusal, so that none can leave it
	// out. It is quoted, because it is text from the binary: a line break in it must not
	// break the one line.
	var release string
	defer func() {
		if recover() != nil {
			err = errors.New("malformed ELF file")
		}
		if err != nil && release != "" {
			err = fmt.Errorf("built by %q: %w", release, err)
		}
	}()
	f, err := elf.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	info, err := buildinfo.ReadFile(path)
	if err != nil {
		return 0, err
	}
	release = info.GoVersion
	// A build with a Go experiment says so after its release: up to go1.25 after a space,
	// which is cut off here, from go1.26 as "-X:", which go/version reads.
	plain, _, _ := strings.Cut(release, " ")
	// A pair missing from gofuncPlaces is one refusal, whichever half nobody measured. It
	// names the processor, and the deferred function adds the release. The processor is
	// judged only here, so that a file that is no Go program is refused as that.
	place, known := gofuncPlaces[gofuncKey{version.Lang(plain), f.Machine}]
	if !known {
		return 0, fmt.Errorf("this command does not know the module record of that Go release for %s", f.Machine)
	}
	addr, err := addressInModuleRecord(f, place.offset)
	if err != nil {
		return 0, err
	}
	// A symbol table whose section header gives it no bytes is refused here, before
	// debug/elf reads it. Up to go1.25 debug/elf crashes on such a table, and from go1.26
	// it takes it for none at all, as in a stripped binary, so the address would go out
	// without the control the file says it has.
	if s := f.SectionByType(elf.SHT_SYMTAB); s != nil && s.Size == 0 {
		return 0, fmt.Errorf("the symbol table %s holds no bytes", s.Name)
	}
	symbols, err := f.Symbols()
	if err != nil && !errors.Is(err, elf.ErrNoSymbols) {
		return 0, err
	}
	for _, s := range symbols {
		if s.Name == "go:func.*" && s.Value != addr {
			return 0, fmt.Errorf("the symbol table names %#x for go:func.*, the module record %#x", s.Value, addr)
		}
	}
	if s := f.Section(place.section); s == nil || addr < s.Addr || addr >= s.Addr+s.Size {
		return 0, fmt.Errorf("the module record gives %#x for go:func.*, which is not in %s, where that Go release puts it", addr, place.section)
	}
	return addr, nil
}

// addressInModuleRecord finds the runtime's module record in the writable data the
// program loads and reads the address of go:func.* at the given offset in it. The
// runtime reads the record from memory, so a section that is never loaded cannot hold
// it, and is passed over before its data is read or unpacked. The record starts
// with the address of the function table, the section .gopclntab; its second field
// points inside that section, which tells the record from a lone pointer to the table.
// All the loaded writable data is searched: a second place that starts the same way is a
// refusal, also where it gives the same address, because nothing here tells which one
// is the runtime's.
func addressInModuleRecord(f *elf.File, offset int) (uint64, error) {
	table := f.Section(".gopclntab")
	if table == nil {
		return 0, errors.New("no section .gopclntab, so no module record of the Go runtime can be found")
	}
	var found []uint64
	for _, s := range f.Sections {
		if s.Type != elf.SHT_PROGBITS || s.Flags&elf.SHF_WRITE == 0 || s.Flags&elf.SHF_ALLOC == 0 {
			continue
		}
		data, err := s.Data()
		if err != nil {
			return 0, fmt.Errorf("section %q: %w", s.Name, err)
		}
		for ; len(data) >= offset+8; data = data[8:] {
			first, second := f.ByteOrder.Uint64(data), f.ByteOrder.Uint64(data[8:])
			if first == table.Addr && second >= table.Addr && second < table.Addr+table.Size {
				found = append(found, f.ByteOrder.Uint64(data[offset:]))
			}
		}
	}
	switch len(found) {
	case 0:
		return 0, errors.New("no module record of the Go runtime found")
	case 1:
		return found[0], nil
	}
	return 0, fmt.Errorf("%d module records of the Go runtime found, and nothing tells which one is right", len(found))
}
