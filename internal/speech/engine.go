// Package speech writes down what is said in a film (the
// ext-speech-subtitles extension): sherpa-onnx with the SenseVoice model and
// the Silero voice detector, in a process of its own (worker.go), so that
// its memory goes with it and a fault of it isn't the player's.
package speech

import (
	"os"
	"path/filepath"
	"strings"
)

// ID is the extension.
const ID = "ext-speech-subtitles"

// Rate is the sound the engine takes: mono, 16-bit, so many samples a second.
const Rate = 16000

// Languages the model knows; "" lets it find out.
var Languages = []string{"", "zh", "yue", "en", "ja", "ko"}

func Dir(root string) string { return filepath.Join(root, "extensions", "speech-subtitles") }

func library(platform string) (engine, runtime string) {
	switch {
	case strings.HasPrefix(platform, "windows-"):
		return "sherpa-onnx-c-api.dll", "onnxruntime.dll"
	case strings.HasPrefix(platform, "darwin-"):
		return "libsherpa-onnx-c-api.dylib", "libonnxruntime.dylib"
	}
	return "libsherpa-onnx-c-api.so", "libonnxruntime.so"
}

const (
	modelFile  = "model.int8.onnx"
	tokensFile = "tokens.txt"
	voiceFile  = "silero_vad.onnx"
)

// Valid reports whether dir holds the engine and its models.
func Valid(dir, platform string) bool {
	engine, runtime := library(platform)
	for _, n := range []string{engine, runtime, modelFile, tokensFile, voiceFile} {
		if st, err := os.Stat(filepath.Join(dir, n)); err != nil || !st.Mode().IsRegular() || st.Size() == 0 {
			return false
		}
	}
	return true
}
