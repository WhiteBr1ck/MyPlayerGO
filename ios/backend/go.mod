module github.com/WhiteBr1ck/MyPlayerGO/ios/backend

go 1.27.4

replace (
	github.com/WhiteBr1ck/MyPlayerGO => ../..
	github.com/egoist/mygo => ./mygo
)

require (
	github.com/WhiteBr1ck/MyPlayerGO v0.0.0
	github.com/egoist/mygo v0.10.0
)

require (
	github.com/dhowden/tag v0.0.0-20240417053706-3d75831295e8 // indirect
	github.com/ebitengine/purego v0.11.1 // indirect
	github.com/geoffgarside/ber v1.1.0 // indirect
	github.com/hirochachacha/go-smb2 v1.1.0 // indirect
	github.com/jezek/xgb v1.3.1 // indirect
	github.com/jlaffaye/ftp v0.2.4 // indirect
	github.com/kr/fs v0.1.0 // indirect
	github.com/pkg/sftp v1.13.13 // indirect
	golang.org/x/crypto v0.57.0 // indirect
	golang.org/x/image v0.48.0 // indirect
	golang.org/x/net v0.59.0 // indirect
	golang.org/x/sys v0.50.0 // indirect
	golang.org/x/text v0.44.0 // indirect
)
