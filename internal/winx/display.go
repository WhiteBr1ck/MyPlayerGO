package winx

// Display is the screen a window is on, and the light it says it has (nits).
type Display struct {
	Name string `json:"name"`
	HDR  bool   `json:"hdr"`
	Bits int    `json:"bits"`
	// Max, MaxFull and Min are what Windows goes by: the EDID's, or those
	// of a calibration (Windows HDR Calibration).
	Max     float64 `json:"max"`
	MaxFull float64 `json:"maxFull"`
	Min     float64 `json:"min"`
	// The EDID's own, 0 when it doesn't say.
	EdidMax  float64 `json:"edidMax"`
	EdidFull float64 `json:"edidFull"`
	EdidMin  float64 `json:"edidMin"`
}
