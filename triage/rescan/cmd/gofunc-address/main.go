// Command gofunc-address prints the address of the symbol go:func.* of a Go
// binary, for the pull request's govulncheck step (Req 6.13): govulncheck reads
// which functions a binary contains, inlined copies included, from that symbol.
// The address is read from the binary's symbol table.
//
// Usage:
//
//	gofunc-address <binary>
//
// Exit 0: stdout is the address, 0x plus lowercase hex. Exit 1: the binary
// cannot be read or names no go:func.*; stdout is empty and stderr gives the
// reason in one line. Exit 2: wrong number of arguments.
package main

import (
	"debug/elf"
	"errors"
	"fmt"
	"os"
)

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

// gofuncAddress is the value of the symbol go:func.* in the binary's symbol table.
func gofuncAddress(path string) (uint64, error) {
	f, err := elf.Open(path)
	if err != nil {
		return 0, err
	}
	defer f.Close()
	symbols, err := f.Symbols()
	if err != nil {
		return 0, err
	}
	for _, s := range symbols {
		if s.Name == "go:func.*" {
			return s.Value, nil
		}
	}
	return 0, errors.New("the symbol table names no go:func.*")
}
