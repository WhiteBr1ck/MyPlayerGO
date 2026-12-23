// Command winres writes cmd/myplayergo/rsrc_windows_amd64.syso, the Windows
// resources of MyPlayerGO.exe: the app icon (group 1, which Windows shows for
// the exe and the taskbar, and which mygo loads for every window and
// notification), from assets/brand/icon/icon-<size>.png, and the version
// information (name, publisher, version) its properties, Task Manager and
// virus scanners read. The build scripts
// run it from the repository root before compiling (the .syso is generated,
// not committed):
//
//	go run ./build/tools/winres [-out cmd/myplayergo/rsrc_windows_amd64.syso] [-version x.y.z]
//
// The COFF layout follows mygo's own resource writer (cmd/mygo/winres.go).
package main

import (
	"bytes"
	"encoding/binary"
	"flag"
	"fmt"
	"image/png"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"unicode/utf16"
)

var sizes = []int{16, 20, 24, 32, 40, 48, 64, 96, 128, 256}

const (
	rtIcon      = 3
	rtGroupIcon = 14
	rtVersion   = 16
	langNeutral = 0
	machine     = 0x8664 // AMD64
	relocation  = 0x0003 // IMAGE_REL_AMD64_ADDR32NB
)

func main() {
	out := flag.String("out", filepath.Join("cmd", "myplayergo", "rsrc_windows_amd64.syso"), "the .syso to write")
	version := flag.String("version", "", "the version (the VERSION file's without it)")
	flag.Parse()
	res := map[uint16]map[uint16][]byte{rtIcon: {}}
	var group bytes.Buffer
	le := binary.LittleEndian
	_ = binary.Write(&group, le, [3]uint16{0, 1, uint16(len(sizes))})
	for i, s := range sizes {
		p := filepath.Join("assets", "brand", "icon", fmt.Sprintf("icon-%d.png", s))
		img, err := os.ReadFile(p)
		if err != nil {
			log.Fatal(err)
		}
		cfg, err := png.DecodeConfig(bytes.NewReader(img))
		if err != nil || cfg.Width != s || cfg.Height != s {
			log.Fatalf("%s: want a %d×%d PNG", p, s, s)
		}
		id := uint16(i + 1)
		res[rtIcon][id] = img
		dim := byte(s)
		if s >= 256 {
			dim = 0
		}
		group.Write([]byte{dim, dim, 0, 0})
		_ = binary.Write(&group, le, [2]uint16{1, 32})
		_ = binary.Write(&group, le, uint32(len(img)))
		_ = binary.Write(&group, le, id)
	}
	res[rtGroupIcon] = map[uint16][]byte{1: group.Bytes()}
	if *version == "" {
		b, err := os.ReadFile("VERSION")
		if err != nil {
			log.Fatal(err)
		}
		*version = strings.TrimSpace(string(b))
	}
	info, err := versionInfo(*version)
	if err != nil {
		log.Fatal(err)
	}
	res[rtVersion] = map[uint16][]byte{1: info}
	if err := os.WriteFile(*out, coff(res), 0o644); err != nil {
		log.Fatal(err)
	}
	log.Printf("wrote %s", *out)
}

// versionInfo is the VS_VERSIONINFO resource of version x.y.z or x.y.z-pre.
func versionInfo(version string) ([]byte, error) {
	var n [4]uint16
	numeric, _, _ := strings.Cut(version, "-")
	parts := strings.Split(numeric, ".")
	if len(parts) != 3 {
		return nil, fmt.Errorf("version %q: want x.y.z", version)
	}
	for i, p := range parts {
		v, err := strconv.ParseUint(p, 10, 16)
		if err != nil {
			return nil, fmt.Errorf("version %q: %w", version, err)
		}
		n[i] = uint16(v)
	}
	hi, lo := uint32(n[0])<<16|uint32(n[1]), uint32(n[2])<<16|uint32(n[3])
	var fixed bytes.Buffer // VS_FIXEDFILEINFO: an application for Windows NT
	_ = binary.Write(&fixed, binary.LittleEndian, [13]uint32{0xFEEF04BD, 0x00010000, hi, lo, hi, lo, 0x3F, 0, 0x00040004, 1, 0, 0, 0})
	var table []byte
	for _, kv := range [][2]string{
		{"CompanyName", "WhiteBr1ck"},
		{"FileDescription", "MyPlayerGO"},
		{"FileVersion", version},
		{"InternalName", "MyPlayerGO"},
		{"LegalCopyright", "Copyright (C) 2026 WhiteBr1ck. GPL-3.0-or-later"},
		{"OriginalFilename", "MyPlayerGO.exe"},
		{"ProductName", "MyPlayerGO"},
		{"ProductVersion", version},
	} {
		value := wide(kv[1])
		table = append(pad(table), block(kv[0], 1, len(value)/2, value, nil)...)
	}
	// US English, Unicode: the pair Windows looks for first.
	strs := block("StringFileInfo", 1, 0, nil, block("040904B0", 1, 0, nil, table))
	vars := block("VarFileInfo", 1, 0, nil, block("Translation", 0, 4, []byte{0x09, 0x04, 0xB0, 0x04}, nil))
	return block("VS_VERSION_INFO", 0, fixed.Len(), fixed.Bytes(), append(pad(strs), vars...)), nil
}

// block is one node of the version information: its lengths, whether it is
// text, its key, its value, then its children, each aligned to 4 bytes.
func block(key string, text uint16, valueLen int, value, children []byte) []byte {
	b := append(make([]byte, 6), wide(key)...)
	if len(value) > 0 {
		b = append(pad(b), value...)
	}
	if len(children) > 0 {
		b = append(pad(b), children...)
	}
	le := binary.LittleEndian
	le.PutUint16(b, uint16(len(b)))
	le.PutUint16(b[2:], uint16(valueLen))
	le.PutUint16(b[4:], text)
	return b
}

func pad(b []byte) []byte {
	for len(b)%4 != 0 {
		b = append(b, 0)
	}
	return b
}

// wide is s in UTF-16 with its closing zero.
func wide(s string) []byte {
	var out []byte
	for _, u := range utf16.Encode([]rune(s + "\x00")) {
		out = binary.LittleEndian.AppendUint16(out, u)
	}
	return out
}

func keys[V any](m map[uint16]V) []uint16 {
	out := make([]uint16, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Slice(out, func(i, j int) bool { return out[i] < out[j] })
	return out
}

// coff lays the resources out as a .rsrc section: three levels of
// directories (type, id, language), the data entries, then the data; data
// entries hold relative addresses, which the linker fills from relocations.
func coff(res map[uint16]map[uint16][]byte) []byte {
	le := binary.LittleEndian
	types := keys(res)
	dirSize := func(n int) int { return 16 + 8*n }
	size := dirSize(len(types))
	count := 0
	for _, t := range types {
		size += dirSize(len(res[t])) + len(res[t])*dirSize(1)
		count += len(res[t])
	}
	entriesAt := size
	dataAt := entriesAt + 16*count
	raw := make([]byte, dataAt)
	dir := func(at, n int) { le.PutUint16(raw[at+14:], uint16(n)) }
	var relocs []uint32
	var data bytes.Buffer
	dir(0, len(types))
	next := dirSize(len(types))
	entry := entriesAt
	for i, t := range types {
		le.PutUint32(raw[16+8*i:], uint32(t))
		le.PutUint32(raw[16+8*i+4:], uint32(next)|0x80000000)
		ids := keys(res[t])
		idDir := next
		dir(idDir, len(ids))
		next += dirSize(len(ids))
		for j, id := range ids {
			le.PutUint32(raw[idDir+16+8*j:], uint32(id))
			le.PutUint32(raw[idDir+16+8*j+4:], uint32(next)|0x80000000)
			dir(next, 1)
			le.PutUint32(raw[next+16:], langNeutral)
			le.PutUint32(raw[next+20:], uint32(entry))
			next += dirSize(1)
			for data.Len()%8 != 0 {
				data.WriteByte(0)
			}
			le.PutUint32(raw[entry:], uint32(dataAt+data.Len()))
			le.PutUint32(raw[entry+4:], uint32(len(res[t][id])))
			relocs = append(relocs, uint32(entry))
			entry += 16
			data.Write(res[t][id])
		}
	}
	raw = append(raw, data.Bytes()...)
	for len(raw)%4 != 0 {
		raw = append(raw, 0)
	}
	var out bytes.Buffer
	const headerSize, sectionHeaderSize = 20, 40
	rawAt := headerSize + sectionHeaderSize
	relocAt := rawAt + len(raw)
	symbolsAt := relocAt + 10*len(relocs)
	_ = binary.Write(&out, le, struct {
		Machine, Sections                   uint16
		Time, Symbols, SymbolCount          uint32
		OptionalHeaderSize, Characteristics uint16
	}{machine, 1, 0, uint32(symbolsAt), 1, 0, 0})
	_ = binary.Write(&out, le, struct {
		Name                                        [8]byte
		VirtualSize, VirtualAddress, RawSize, RawAt uint32
		RelocAt, LineNumbersAt                      uint32
		Relocs, LineNumbers                         uint16
		Characteristics                             uint32
	}{[8]byte{'.', 'r', 's', 'r', 'c'}, 0, 0, uint32(len(raw)), uint32(rawAt), uint32(relocAt), 0, uint16(len(relocs)), 0, 0x40000040})
	out.Write(raw)
	for _, r := range relocs {
		_ = binary.Write(&out, le, r)
		_ = binary.Write(&out, le, uint32(0))
		_ = binary.Write(&out, le, uint16(relocation))
	}
	out.Write([]byte{'.', 'r', 's', 'r', 'c', 0, 0, 0})
	_ = binary.Write(&out, le, uint32(0))
	_ = binary.Write(&out, le, uint16(1))
	_ = binary.Write(&out, le, uint16(0))
	out.Write([]byte{3, 0})
	_ = binary.Write(&out, le, uint32(4))
	return out.Bytes()
}
