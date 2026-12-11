package main

// f67probe <binary> [names-file]
// Reads the Go function table (.gopclntab) and the inline trees, the way
// golang.org/x/vuln v1.6.0 internal/buildinfo does, but finds go:func.* either
// from the symbol table (route A) or, when stripped, from runtime.firstmoduledata
// located by scanning for the pcHeader pointer (route B).
import (
	"bufio"
	"debug/buildinfo"
	"debug/elf"
	"encoding/binary"
	"fmt"
	"io"
	"os"
	"strings"

	"f67probe/gosym"
)

// moduledata.gofunc offset: 320 for go1.20 to go1.26, 344 from go1.27 (typedesclen, itaboffset, itabsize added)
var gofuncOff uint64 = 320

func progFor(f *elf.File, addr uint64) *elf.Prog {
	for _, p := range f.Progs {
		if p.Type == elf.PT_LOAD && addr >= p.Vaddr && addr < p.Vaddr+p.Filesz {
			return p
		}
	}
	return nil
}

func read8(f *elf.File, addr uint64) (uint64, bool) {
	p := progFor(f, addr)
	if p == nil {
		return 0, false
	}
	b := make([]byte, 8)
	if _, err := p.ReadAt(b, int64(addr-p.Vaddr)); err != nil {
		return 0, false
	}
	return binary.LittleEndian.Uint64(b), true
}

func main() {
	path := os.Args[1]
	if bi, err := buildinfo.ReadFile(path); err == nil {
		fmt.Printf("go version: %s\n", bi.GoVersion)
		if strings.HasPrefix(bi.GoVersion, "go1.27") || strings.HasPrefix(bi.GoVersion, "go1.28") { gofuncOff = 344 }
	}
	f, err := elf.Open(path)
	if err != nil { fmt.Println("open:", err); os.Exit(1) }
	text := f.Section(".text")
	pcln := f.Section(".gopclntab")
	data, err := pcln.Data()
	if err != nil { fmt.Println("pclntab:", err); os.Exit(1) }
	lt := gosym.NewLineTable(data, text.Addr)
	tab, err := gosym.NewTable(nil, lt)
	if err != nil { fmt.Println("table:", err); os.Exit(1) }

	var gofuncA, mdA uint64
	syms, serr := f.Symbols()
	if serr == nil {
		for _, s := range syms {
			switch s.Name {
			case "go:func.*":
				gofuncA = s.Value
			case "runtime.firstmoduledata":
				mdA = s.Value
			}
		}
	}
	fmt.Printf("symbol table: %v\n", serr == nil)
	if mdA != 0 {
		for off := uint64(0); off < 400; off += 8 {
			if v, ok := read8(f, mdA+off); ok && v == gofuncA {
				fmt.Printf("route A: go:func.* = %#x, at moduledata+%d\n", gofuncA, off)
			}
		}
	}
	if mdA != 0 {
		v0, _ := read8(f, mdA)
		v1, _ := read8(f, mdA+8)
		sec := ""
		for _, s := range f.Sections { if mdA >= s.Addr && mdA < s.Addr+s.Size { sec = s.Name } }
		fmt.Printf("debug: firstmoduledata %#x in %s; [0]=%#x [8]=%#x pclntab=%#x size=%#x\n", mdA, sec, v0, v1, pcln.Addr, pcln.Size)
	}
	// route B: scan .noptrdata for a pointer to the pclntab start
	var mdB []uint64
	for _, nd := range f.Sections {
		if nd.Type != elf.SHT_PROGBITS || nd.Flags&elf.SHF_WRITE == 0 { continue }
		b, _ := nd.Data()
		for i := 0; i+8 <= len(b); i += 8 {
			if binary.LittleEndian.Uint64(b[i:]) == pcln.Addr {
				cand := nd.Addr + uint64(i)
				// check: next field (funcnametab data pointer) points into the pclntab
				if v, ok := read8(f, cand+8); ok && v > pcln.Addr && v < pcln.Addr+pcln.Size {
					mdB = append(mdB, cand)
				}
			}
		}
	}
	var gofuncB uint64
	for _, c := range mdB {
		v, _ := read8(f, c+gofuncOff)
		fmt.Printf("route B: moduledata at %#x, go:func.* = %#x\n", c, v)
		gofuncB = v
	}
	secOf := func(a uint64) string { for _, s := range f.Sections { if s.Addr != 0 && a >= s.Addr && a < s.Addr+s.Size { return s.Name } }; return "?" }
	if gofuncB != 0 { fmt.Printf("route B: go:func.* lies in %s\n", secOf(gofuncB)) }
	if gofuncA != 0 { fmt.Printf("route A: go:func.* lies in %s\n", secOf(gofuncA)) }
	gofunc := gofuncA
	if gofunc == 0 {
		gofunc = gofuncB
	}
	if gofuncA != 0 && gofuncB != 0 {
		fmt.Printf("routes agree: %v\n", gofuncA == gofuncB)
	}
	p := progFor(f, gofunc)
	if p == nil { fmt.Println("no prog for go:func.*"); os.Exit(1) }
	var r io.ReaderAt = p

	standalone := map[string]bool{}
	inlined := map[string]bool{}
	for _, fn := range tab.Funcs {
		if fn.Func == nil { continue }
		standalone[fn.Sym.Name] = true
		it, err := lt.InlineTree(&fn, gofunc, p.Vaddr, r)
		if err != nil { fmt.Println("InlineTree:", err); os.Exit(1) }
		for _, ic := range it {
			inlined[ic.Name] = true
		}
	}
	only := 0
	for n := range inlined {
		if !standalone[n] { only++ }
	}
	fmt.Printf("functions in function table: %d; names seen inlined: %d; inlined only (no standalone copy): %d\n", len(standalone), len(inlined), only)
	if len(os.Args) > 2 {
		qf, _ := os.Open(os.Args[2])
		sc := bufio.NewScanner(qf)
		for sc.Scan() {
			q := strings.TrimSpace(sc.Text())
			if q == "" || strings.HasPrefix(q, "#") { continue }
			st := "absent"
			if standalone[q] { st = "standalone" } else if inlined[q] { st = "inlined only" }
			fmt.Printf("  %-70s %s\n", q, st)
		}
	}
	if len(os.Args) > 3 && os.Args[3] == "--list-inlined-only" {
		for n := range inlined { if !standalone[n] { fmt.Println("IO", n) } }
	}
}
