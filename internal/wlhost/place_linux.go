package wlhost

import (
	"os"
	"path/filepath"

	"golang.org/x/sys/unix"
)

// What is here takes effect with the window's next frame, as Wayland has it:
// after each of these calls the window has to be drawn anew.

// SetWindow says where the page is in the window's surface. round is the radius
// of its corners: the backdrop keeps out of them, and the window fills what it
// leaves (winx.RoundWindow).
func (h *Host) SetWindow(surface uintptr, page Rect, round int32) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.closed {
		return
	}
	if surface != h.parent {
		h.detach()
		h.dropBackdrop()
		h.parent = surface
	}
	page.W, page.H = max(page.W, 1), max(page.H, 1)
	h.page, h.round = page, round
	h.place()
}

// SetVideo says where the picture is in the page.
func (h *Host) SetVideo(r Rect) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.closed {
		return
	}
	r.W, r.H = max(r.W, 1), max(r.H, 1)
	resized := r.W != h.video.W || r.H != h.video.H
	h.video = r
	h.place()
	if resized {
		h.configure()
	}
}

// Show and hide the picture. mpv draws on under the backdrop.
func (h *Host) Show(on bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if !h.closed {
		h.shown = on
		h.place()
	}
}

// place puts the backdrop and the picture under the page. Called with mu held.
func (h *Host) place() {
	if h.parent == 0 {
		h.attach(h.limbo)
		return
	}
	b := &h.back
	if b.surface == 0 {
		b.surface, _ = h.make(h.own["wl_compositor"], 4, "wl_compositor", "create_surface")
		b.port, _ = h.make(h.own["wp_viewporter"], 1, "wp_viewporter", "get_viewport", b.surface)
		b.sub, _ = h.make(h.own["wl_subcompositor"], 1, "wl_subcompositor", "get_subsurface", b.surface, h.parent)
		h.do(b.surface, "wl_surface", "attach", h.pixel(), int32(0), int32(0))
		h.do(b.surface, "wl_surface", "damage_buffer", int32(0), int32(0), int32(1), int32(1))
	}
	h.do(b.sub, "wl_subsurface", "set_position", h.page.X, h.page.Y+h.round)
	h.do(b.port, "wp_viewport", "set_destination", h.page.W, max(h.page.H-2*h.round, 1))
	h.do(b.surface, "wl_surface", "commit") // kept until the window's own
	h.do(b.sub, "wl_subsurface", "place_below", h.parent)
	if h.top == nil {
		return
	}
	s := h.top.surface.proxy
	h.attach(h.parent)
	h.do(h.sub, "wl_subsurface", "set_position", h.page.X+h.video.X, h.page.Y+h.video.Y)
	if h.shown {
		h.do(h.sub, "wl_subsurface", "place_below", h.parent)
		h.do(b.sub, "wl_subsurface", "place_below", s)
	} else {
		h.do(h.sub, "wl_subsurface", "place_below", b.surface)
	}
}

// pixel is a buffer of one pixel in the player's #0b0b0d, stretched to any size.
func (h *Host) pixel() uintptr {
	if h.dot != 0 {
		return h.dot
	}
	fd, err := unix.MemfdCreate("myplayergo", unix.MFD_CLOEXEC)
	if err != nil {
		return 0
	}
	defer unix.Close(fd)
	if _, err := unix.Write(fd, []byte{0x0d, 0x0b, 0x0b, 0xff}); err != nil {
		return 0
	}
	pool, err := h.make(h.own["wl_shm"], 1, "wl_shm", "create_pool", fd, int32(4))
	if err != nil {
		return 0
	}
	h.dot, _ = h.make(pool, 1, "wl_shm_pool", "create_buffer", int32(0), int32(1), int32(1), int32(4), uint32(1)) // XRGB8888
	h.do(pool, "wl_shm_pool", "destroy")
	return h.dot
}

// attach makes mpv's surface part of another. While the window is hidden (it
// plays in the background) that is one that never shows: a surface without any
// place is not worked off, and mpv's next frames would be an error.
func (h *Host) attach(to uintptr) {
	if h.top != nil && h.sub == 0 {
		h.sub, _ = h.make(h.own["wl_subcompositor"], 1, "wl_subcompositor", "get_subsurface", h.top.surface.proxy, to)
		h.do(h.sub, "wl_subsurface", "set_desync") // the film doesn't wait for the page
	}
}

func (h *Host) detach() {
	if h.sub != 0 {
		h.do(h.sub, "wl_subsurface", "destroy")
		h.sub = 0
	}
}

// unplace takes mpv's surface out of the window. Called with mu held.
func (h *Host) unplace() {
	h.detach()
	h.top = nil
}

func (h *Host) dropBackdrop() {
	b := &h.back
	if b.surface != 0 {
		h.do(b.sub, "wl_subsurface", "destroy")
		h.do(b.port, "wp_viewport", "destroy")
		h.do(b.surface, "wl_surface", "destroy")
		h.back = backdrop{}
	}
}

// Close ends mpv's connection and removes its picture. The window may be gone
// already.
func (h *Host) Close() {
	h.mu.Lock()
	if h.closed {
		h.mu.Unlock()
		return
	}
	h.closed = true
	h.ln.Close()
	for c := range h.clients {
		c.end()
	}
	h.dropBackdrop()
	h.do(h.limbo, "wl_surface", "destroy")
	if h.dot != 0 {
		h.do(h.dot, "wl_buffer", "destroy")
	}
	h.mu.Unlock()
	lib.flush(h.display)
	_, _ = unix.Write(h.wake, []byte{1, 0, 0, 0, 0, 0, 0, 0})
	_ = os.RemoveAll(filepath.Dir(h.path))
}
