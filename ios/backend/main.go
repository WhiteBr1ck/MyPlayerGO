// Package main is the iOS app's backend: the services of the desktop app
// (package service and what it uses) as a C archive.
//
// The Swift side calls MPGStart once, then the methods of service.AppAPI
// by name with MPGCall (arguments and results are JSON, as on the desktop's
// page), gets events, and reads files with MPGOpen / MPGRead.
package main

/*
#include <stdint.h>
#include <stdlib.h>

// kind: 0 a call's result, 1 a call's error, 2 an event (name is set).
typedef void (*mpg_callback)(int64_t id, int32_t kind, const char *name, const void *data, int64_t len);

static inline void mpg_send(mpg_callback cb, int64_t id, int32_t kind, const char *name, const void *data, int64_t len) {
	if (cb) cb(id, kind, name, data, len);
}
*/
import "C"

import (
	"encoding/json"
	"errors"
	"io"
	"sync"
	"sync/atomic"
	"unsafe"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

var callback atomic.Pointer[C.mpg_callback]

func send(id int64, kind int32, name string, data []byte) {
	cb := callback.Load()
	if cb == nil {
		return
	}
	var cn *C.char
	if name != "" {
		cn = C.CString(name)
		defer C.free(unsafe.Pointer(cn))
	}
	var p unsafe.Pointer
	if len(data) > 0 {
		p = unsafe.Pointer(&data[0])
	}
	C.mpg_send(*cb, C.int64_t(id), C.int32_t(kind), cn, p, C.int64_t(len(data)))
}

// MPGStart starts the backend. config is a JSON startConfig. It returns nil,
// or an error text to be freed with MPGFree.
//
//export MPGStart
func MPGStart(config *C.char, cb C.mpg_callback) *C.char {
	callback.Store(&cb)
	var c startConfig
	if err := json.Unmarshal([]byte(C.GoString(config)), &c); err != nil {
		return C.CString(err.Error())
	}
	if err := start(c); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

// MPGCall calls a method of the services: args is a JSON array. The answer
// comes through the callback with id.
//
//export MPGCall
func MPGCall(id C.int64_t, method *C.char, args *C.char) {
	m, a := C.GoString(method), []byte(C.GoString(args))
	go func() {
		out, err := call(m, a)
		if err != nil {
			send(int64(id), 1, "", []byte(err.Error()))
			return
		}
		send(int64(id), 0, "", out)
	}()
}

//export MPGFree
func MPGFree(p unsafe.Pointer) { C.free(p) }

/* ---------- Files ---------- */

var files = struct {
	sync.RWMutex
	next int64
	m    map[int64]*vfs.HostFile
}{m: map[int64]*vfs.HostFile{}}

func addFile(f *vfs.HostFile) int64 {
	files.Lock()
	defer files.Unlock()
	files.next++
	files.m[files.next] = f
	return files.next
}

func fileOf(h C.int64_t) *vfs.HostFile {
	files.RLock()
	defer files.RUnlock()
	return files.m[int64(h)]
}

// MPGOpen opens a file of a server (or a local path) for reading. It
// returns a handle, or 0 with *fail set to an error text (MPGFree).
//
//export MPGOpen
func MPGOpen(server, path *C.char, size *C.int64_t, fail **C.char) C.int64_t {
	f, err := api.HostOpen(C.GoString(server), C.GoString(path))
	if err != nil {
		*fail = C.CString(err.Error())
		return 0
	}
	*size = C.int64_t(f.Size())
	return C.int64_t(addFile(f))
}

// MPGFork is another reader of the same file, with its own position.
//
//export MPGFork
func MPGFork(h C.int64_t) C.int64_t {
	f := fileOf(h)
	if f == nil {
		return 0
	}
	n := f.Independent()
	if n == nil {
		return 0
	}
	return C.int64_t(addFile(n))
}

// MPGRead reads up to n bytes from off into buf: the bytes read, 0 at the
// end, -1 an error, -2 canceled.
//
//export MPGRead
func MPGRead(h C.int64_t, buf unsafe.Pointer, n C.int64_t, off C.int64_t) C.int64_t {
	f := fileOf(h)
	if f == nil || n < 0 {
		return -1
	}
	if n == 0 {
		return 0
	}
	got, err := f.ReadAt(unsafe.Slice((*byte)(buf), int(n)), int64(off))
	switch {
	case got > 0 || err == nil || errors.Is(err, io.EOF):
		return C.int64_t(got)
	case errors.Is(err, vfs.ErrHostCanceled):
		return -2
	}
	noteReadError(int64(h), err)
	return -1
}

// MPGCancel ends the read under way; later reads work.
//
//export MPGCancel
func MPGCancel(h C.int64_t) {
	if f := fileOf(h); f != nil {
		f.Cancel()
	}
}

//export MPGClose
func MPGClose(h C.int64_t) {
	files.Lock()
	f := files.m[int64(h)]
	delete(files.m, int64(h))
	files.Unlock()
	readErrors.Delete(int64(h))
	if f != nil {
		f.Close()
	}
}

// MPGReadError is why the last read of h failed, for people (MPGFree); nil
// when none did.
//
//export MPGReadError
func MPGReadError(h C.int64_t) *C.char {
	if s := readError(int64(h)); s != "" {
		return C.CString(s)
	}
	return nil
}

// MPGFetched is how many bytes came from servers so far.
//
//export MPGFetched
func MPGFetched() C.int64_t { return C.int64_t(vfs.HostBytesFetched()) }

// MPGOpenFiles is how many readers are open (for tests).
//
//export MPGOpenFiles
func MPGOpenFiles() C.int64_t {
	files.RLock()
	defer files.RUnlock()
	return C.int64_t(len(files.m))
}

func main() {}
