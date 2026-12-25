package i18n

// HostTag is the phone's language ("zh-TW"), which the app says before it
// starts the backend.
var HostTag string

func systemTag() string { return HostTag }
