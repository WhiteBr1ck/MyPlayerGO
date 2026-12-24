package i18n

// iOS refuses connections to the local network until the user allows them,
// and says no more than "no route to host".
func init() {
	zhCN["vfs.err.unreachable"] = "网络不可达。请检查是否在同一局域网，并在 设置 › 隐私与安全性 › 本地网络 里允许 MyPlayerGO"
	enUS["vfs.err.unreachable"] = "Network unreachable. Check that you are on the same LAN, and allow MyPlayerGO in Settings › Privacy & Security › Local Network"
}
