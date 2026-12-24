package main

/*
#include <time.h>

static long mpg_offset(char *name, int size) {
	time_t now = time(NULL);
	struct tm t;
	tzset();
	localtime_r(&now, &t);
	strftime(name, size, "%Z", &t);
	return t.tm_gmtoff;
}
*/
import "C"

import (
	"time"
	_ "time/tzdata" // an app may not count on the system's own
)

// setTimeZone gives Go the phone's time zone by its name: on iOS its local
// time is UTC (time/zoneinfo_ios.go). A name nobody knows: the offset of now.
func setTimeZone(name string) {
	if loc, err := time.LoadLocation(name); err == nil && name != "" {
		time.Local = loc
		return
	}
	var short [32]C.char
	off := C.mpg_offset(&short[0], C.int(len(short)))
	time.Local = time.FixedZone(C.GoString(&short[0]), int(off))
}
