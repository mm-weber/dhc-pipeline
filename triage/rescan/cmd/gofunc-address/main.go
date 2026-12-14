// Command gofunc-address prints the address of the symbol go:func.* of a Go
// binary, for the pull request's govulncheck step (Req 6.13): govulncheck reads
// which functions a binary contains, inlined copies included, from that symbol.
// The address is read from the binary's symbol table or, where that does not
// name the symbol, as in a stripped binary, from the Go runtime's module record.
//
// Usage:
//
//	gofunc-address <binary>
//
// Exit 0: stdout is the address, 0x plus lowercase hex. Exit 1: the binary
// cannot be read or holds the address in neither place; stdout is empty and
// stderr gives the reason in one line. Exit 2: wrong number of arguments.
package main

import (
	"debug/elf"
	"errors"
	"fmt"
	"os"
)

// gofuncOffset is where the module record of go1.20 to go1.26 holds the address of go:func.*.
const gofuncOffset = 320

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

// gofuncAddress is the value of the symbol go:func.* where the binary's symbol
// table names it, and the address in the module record where it does not.
func gofuncAddress(path string) (uint64, error) {
	f, err := elf.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	symbols, err := f.Symbols()
	if err != nil && !errors.Is(err, elf.ErrNoSymbols) {
		return 0, err
	}
	for _, s := range symbols {
		if s.Name == "go:func.*" {
			return s.Value, nil
		}
	}
	return addressInModuleRecord(f)
}

// addressInModuleRecord finds the runtime's module record in the writable data
// and reads the address of go:func.* from it. The record starts with the address
// of the function table, the section .gopclntab; its second field points inside
// that section, which tells the record from a lone pointer to the table.
func addressInModuleRecord(f *elf.File) (uint64, error) {
	table := f.Section(".gopclntab")
	if table == nil {
		return 0, errors.New("no symbol go:func.* and no section .gopclntab")
	}
	for _, s := range f.Sections {
		if s.Type != elf.SHT_PROGBITS || s.Flags&elf.SHF_WRITE == 0 {
			continue
		}
		data, err := s.Data()
		if err != nil {
			return 0, fmt.Errorf("section %s: %w", s.Name, err)
		}
		for ; len(data) >= gofuncOffset+8; data = data[8:] {
			first, second := f.ByteOrder.Uint64(data), f.ByteOrder.Uint64(data[8:])
			if first == table.Addr && second >= table.Addr && second < table.Addr+table.Size {
				return f.ByteOrder.Uint64(data[gofuncOffset:]), nil
			}
		}
	}
	return 0, errors.New("no symbol go:func.* and no module record of the Go runtime")
}
