// Command gofunc-address prints the address of the symbol go:func.* of a Go
// binary, for the pull request's govulncheck step (Req 6.13): govulncheck reads
// which functions a binary contains, inlined copies included, from that symbol.
// The address is read from the Go runtime's module record, which a stripped binary
// still has. Where the binary's symbol table names go:func.*, it is the control:
// the two must give the same address.
//
// Usage:
//
//	gofunc-address <binary>
//
// Exit 0: stdout is the address, 0x plus lowercase hex. Exit 1: the binary
// cannot be read, was built by a Go release whose module record the command does
// not know, has no module record the command can find, names another address in
// its symbol table, or has an address in the record that lies outside the sections
// Go puts go:func.* in; stdout is empty and stderr gives the reason in one line.
// Exit 2: wrong number of arguments.
package main

import (
	"debug/buildinfo"
	"debug/elf"
	"errors"
	"fmt"
	"go/version"
	"os"
)

// gofuncOffsets is where the module record holds the address of go:func.*, by Go
// minor release: the field gofunc of the struct moduledata in the release's
// src/runtime/symtab.go. Every minor is written out, because a release nobody
// measured must not inherit an offset. A new release needs its entry here and its
// case in TestGofuncAddress_PrintsTheRightAddressForEveryGoMinorItKnows.
var gofuncOffsets = map[string]int{
	"go1.20": 320,
	"go1.21": 320,
	"go1.22": 320,
	"go1.23": 320,
	"go1.24": 320,
	"go1.25": 320,
	"go1.26": 320,
	"go1.27": 344,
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
// wrong, or the binary is, and nothing here tells which. A release missing from
// gofuncOffsets is refused before either is read: nobody has measured where it
// keeps that data, and a wrong address looks like any other.
//
// Go puts go:func.* in .rodata up to go1.25 and in .gopclntab from go1.26; either
// is accepted for every release. An address outside both was read from the wrong
// field. One inside is no proof of the right field: others point there too.
func gofuncAddress(path string) (uint64, error) {
	f, err := elf.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	info, err := buildinfo.ReadFile(path)
	if err != nil {
		return 0, err
	}
	offset, known := gofuncOffsets[version.Lang(info.GoVersion)]
	if !known {
		return 0, fmt.Errorf("built by %q, a Go release whose module record this command does not know", info.GoVersion)
	}
	addr, err := addressInModuleRecord(f, offset)
	if err != nil {
		return 0, err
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
	for _, name := range []string{".rodata", ".gopclntab"} {
		if s := f.Section(name); s != nil && addr >= s.Addr && addr < s.Addr+s.Size {
			return addr, nil
		}
	}
	return 0, fmt.Errorf("the module record gives %#x for go:func.*, which is in neither .rodata nor .gopclntab, where Go puts it", addr)
}

// addressInModuleRecord finds the runtime's module record in the writable data
// and reads the address of go:func.* at the given offset in it. The record starts
// with the address of the function table, the section .gopclntab; its second field
// points inside that section, which tells the record from a lone pointer to the table.
func addressInModuleRecord(f *elf.File, offset int) (uint64, error) {
	table := f.Section(".gopclntab")
	if table == nil {
		return 0, errors.New("no section .gopclntab, so no module record of the Go runtime can be found")
	}
	for _, s := range f.Sections {
		if s.Type != elf.SHT_PROGBITS || s.Flags&elf.SHF_WRITE == 0 {
			continue
		}
		data, err := s.Data()
		if err != nil {
			return 0, fmt.Errorf("section %s: %w", s.Name, err)
		}
		for ; len(data) >= offset+8; data = data[8:] {
			first, second := f.ByteOrder.Uint64(data), f.ByteOrder.Uint64(data[8:])
			if first == table.Addr && second >= table.Addr && second < table.Addr+table.Size {
				return f.ByteOrder.Uint64(data[offset:]), nil
			}
		}
	}
	return 0, errors.New("no module record of the Go runtime found")
}
