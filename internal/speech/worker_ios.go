//go:build ios

package speech

// RunWorker: iOS starts no processes.
func RunWorker([]string) int { return 1 }
