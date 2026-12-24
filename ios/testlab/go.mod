module github.com/WhiteBr1ck/MyPlayerGO/ios/testlab

go 1.27.4

replace (
	github.com/WhiteBr1ck/MyPlayerGO => ../..
	github.com/egoist/mygo => ../backend/mygo
)

require (
	github.com/WhiteBr1ck/MyPlayerGO v0.0.0-00010101000000-000000000000
	github.com/go-git/go-billy/v5 v5.9.2
	github.com/pkg/sftp v1.13.13
	github.com/willscott/go-nfs v0.1.0
	golang.org/x/crypto v0.57.0
	golang.org/x/image v0.49.0
	golang.org/x/net v0.59.0
	golang.org/x/text v0.45.0
)

require (
	github.com/cyphar/filepath-securejoin v0.6.1 // indirect
	github.com/dhowden/tag v0.0.0-20240417053706-3d75831295e8 // indirect
	github.com/ebitengine/purego v0.11.1 // indirect
	github.com/egoist/mygo v0.10.0 // indirect
	github.com/geoffgarside/ber v1.1.0 // indirect
	github.com/google/uuid v1.6.0 // indirect
	github.com/hashicorp/golang-lru/v2 v2.0.7 // indirect
	github.com/hirochachacha/go-smb2 v1.1.0 // indirect
	github.com/jlaffaye/ftp v0.2.4 // indirect
	github.com/kr/fs v0.1.0 // indirect
	github.com/rasky/go-xdr v0.0.0-20170124162913-1a41d1a06c93 // indirect
	github.com/willscott/go-nfs-client v0.0.0-20261119163802-435f28074572 // indirect
	golang.org/x/sys v0.51.0 // indirect
)
