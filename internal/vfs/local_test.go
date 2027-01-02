package vfs

import (
	"os"
	"path/filepath"
	"testing"
)

func TestScanLocalDirDetectsBDMVAndMKV(t *testing.T) {
	root := t.TempDir()
	// Create a BDMV movie folder
	bdmvDir := filepath.Join(root, "Blade.Runner.2049.2017.UHD.DV.FEL", "BDMV")
	if err := os.MkdirAll(bdmvDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bdmvDir, "index.bdmv"), []byte("INDX"), 0o644); err != nil {
		t.Fatal(err)
	}
	// Create an MKV file
	mkv := filepath.Join(root, "Dune.Part.Two.2024.2160p.DoVi.TrueHD.Atmos.mkv")
	if err := os.WriteFile(mkv, []byte("fake"), 0o644); err != nil {
		t.Fatal(err)
	}

	items, err := ScanLocalDir(root, "sc-1")
	if err != nil {
		t.Fatal(err)
	}
	if len(items) != 2 {
		t.Fatalf("expected 2 items (1 BDMV + 1 MKV), got %d", len(items))
	}
	foundBDMV := false
	foundMKV := false
	for _, it := range items {
		if it.Container == "BDMV" && it.HasBlurayMenu && it.HdrFormat == "DV P7 FEL" {
			foundBDMV = true
		}
		if it.Container == "MKV" && it.Resolution == "4K" && it.AudioCodec == "TrueHD Atmos" {
			foundMKV = true
			if it.ModTime <= 0 {
				t.Fatalf("expected non-zero ModTime on scanned MKV, got %d", it.ModTime)
			}
		}
	}
	if !foundBDMV || !foundMKV {
		t.Fatalf("unexpected scan items: %+v", items)
	}
}

func TestExtractYearSkipsCatalogCodes(t *testing.T) {
	cases := []struct {
		name string
		want int
	}{
		{"DEMO-2009-CD1.strm", 0},
		{"DEMO-1944-CD3.strm", 0},
		{"DEMO-1936-CD2.strm", 0},
		{"DEMO-1912-CD1.strm", 0},
		{"3DEMO-1988.strm", 0},
		{"CAT-REF-2024.strm", 0},
		{"DEMO-2009 (2025).strm", 2025},
		{"Dune.2021.2160p.mkv", 2021},
		{"Dune (2021).mkv", 2021},
		{"Blade Runner - 2049.mkv", 2049},
		{"2001.A.Space.Odyssey.1968.mkv", 2001},
	}
	for _, tc := range cases {
		it := BuildMediaItemFromPath("/media/"+tc.name, tc.name, 0, "local", "", "", false)
		if it.Year != tc.want {
			t.Errorf("BuildMediaItemFromPath(%q).Year = %d, want %d", tc.name, it.Year, tc.want)
		}
	}
}
