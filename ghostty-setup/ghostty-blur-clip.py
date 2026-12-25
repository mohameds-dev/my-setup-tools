#!/usr/bin/env python3
"""Clip Picom's X11 blur region to Ghostty's visible window bounds.

GTK4 client-side decorated windows reserve an invisible resize border (typically
12px on each side, exposed via `_GTK_FRAME_EXTENTS`). Picom v10 blurs the full
X11 window bounding box, which creates a blurry halo around unmaximized Ghostty
windows. Setting `ShapeBounding` (without touching `ShapeInput`, so edge
resizing still works) clips Picom's blur strictly to the visible window area.
"""

from __future__ import annotations

import ctypes
import os
from pathlib import Path
import signal
import sys

GHOSTTY_CLASS = b"com.mitchellh.ghostty"

# X11 constants (from X11/X.h and X11/extensions/shapeconst.h)
SHAPE_BOUNDING = 0
SHAPE_SET = 0
UNSORTED = 0
SUBSTRUCTURE_NOTIFY_MASK = 1 << 19
STRUCTURE_NOTIFY_MASK = 1 << 17
PROPERTY_CHANGE_MASK = 1 << 22
DESTROY_NOTIFY = 17
MAP_NOTIFY = 19
CONFIGURE_NOTIFY = 22
PROPERTY_NOTIFY = 28
ANY_PROPERTY_TYPE = 0


# Keep a 5px outer rim inside _GTK_FRAME_EXTENTS so GTK4's mouse-resize handles
# still receive pointer events comfortably while cutting most of the 12px blur halo.
RESIZE_RIM = 5


def compute_clip_rect(
    width: int,
    height: int,
    extents: tuple[int, int, int, int],
    rim: int = RESIZE_RIM,
) -> tuple[int, int, int, int] | None:
    """Return `(x, y, w, h)` leaving a thin `rim` for mouse resizing, or None."""
    left = max(0, extents[0] - rim)
    right = max(0, extents[1] - rim)
    top = max(0, extents[2] - rim)
    bottom = max(0, extents[3] - rim)
    if left == 0 and right == 0 and top == 0 and bottom == 0:
        return None
    inner_w = width - left - right
    inner_h = height - top - bottom
    if inner_w <= 0 or inner_h <= 0:
        return None
    return (left, top, inner_w, inner_h)


def is_ghostty_class(raw: bytes) -> bool:
    """Return True if a raw WM_CLASS property value belongs to Ghostty."""
    if not raw:
        return False
    parts = [part for part in raw.split(b"\x00") if part]
    return GHOSTTY_CLASS in parts


class XRectangle(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_short),
        ("y", ctypes.c_short),
        ("width", ctypes.c_ushort),
        ("height", ctypes.c_ushort),
    ]


class XAnyEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
    ]


class XDestroyWindowEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
    ]


class XMapEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
        ("override_redirect", ctypes.c_int),
    ]


class XConfigureEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("event", ctypes.c_ulong),
        ("window", ctypes.c_ulong),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("border_width", ctypes.c_int),
        ("above", ctypes.c_ulong),
        ("override_redirect", ctypes.c_int),
    ]


class XPropertyEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("window", ctypes.c_ulong),
        ("atom", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
        ("state", ctypes.c_int),
    ]


class XEvent(ctypes.Union):
    _fields_ = [
        ("type", ctypes.c_int),
        ("xany", XAnyEvent),
        ("xdestroywindow", XDestroyWindowEvent),
        ("xmap", XMapEvent),
        ("xconfigure", XConfigureEvent),
        ("xproperty", XPropertyEvent),
        ("pad", ctypes.c_long * 24),
    ]


ERROR_HANDLER_FUNC = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)


class BlurClipper:
    """Watches Ghostty X11 windows and keeps ShapeBounding synced with _GTK_FRAME_EXTENTS."""

    def __init__(self) -> None:
        self.x11 = ctypes.CDLL("libX11.so.6")
        self.xext = ctypes.CDLL("libXext.so.6")
        self._configure_ctypes()

        # Ignore transient BadWindow errors when windows close mid-inspection.
        self._error_cb = ERROR_HANDLER_FUNC(lambda _dpy, _err: 0)
        self.x11.XSetErrorHandler(self._error_cb)

        self.dpy = self.x11.XOpenDisplay(None)
        if not self.dpy:
            raise RuntimeError("Cannot open X11 display")

        screen = self.x11.XDefaultScreen(self.dpy)
        self.root = self.x11.XRootWindow(self.dpy, screen)
        self.atom_client_list = self.x11.XInternAtom(self.dpy, b"_NET_CLIENT_LIST", False)
        self.atom_wm_class = self.x11.XInternAtom(self.dpy, b"WM_CLASS", False)
        self.atom_gtk_extents = self.x11.XInternAtom(self.dpy, b"_GTK_FRAME_EXTENTS", False)
        self.atom_cardinal = self.x11.XInternAtom(self.dpy, b"CARDINAL", False)
        self.atom_window = self.x11.XInternAtom(self.dpy, b"WINDOW", False)

        self.tracked_ghostty: dict[int, tuple[int, int, int, int] | None] = {}
        self.non_ghostty: set[int] = set()

    def _configure_ctypes(self) -> None:
        self.x11.XOpenDisplay.restype = ctypes.c_void_p
        self.x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
        self.x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
        self.x11.XDefaultScreen.argtypes = [ctypes.c_void_p]
        self.x11.XRootWindow.restype = ctypes.c_ulong
        self.x11.XRootWindow.argtypes = [ctypes.c_void_p, ctypes.c_int]
        self.x11.XInternAtom.restype = ctypes.c_ulong
        self.x11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        self.x11.XGetWindowProperty.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
            ctypes.c_long, ctypes.c_long, ctypes.c_int, ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_void_p),
        ]
        self.x11.XFree.argtypes = [ctypes.c_void_p]
        self.x11.XGetGeometry.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_uint), ctypes.POINTER(ctypes.c_uint),
            ctypes.POINTER(ctypes.c_uint), ctypes.POINTER(ctypes.c_uint),
        ]
        self.x11.XSelectInput.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_long]
        self.x11.XNextEvent.argtypes = [ctypes.c_void_p, ctypes.POINTER(XEvent)]
        self.x11.XFlush.argtypes = [ctypes.c_void_p]
        self.x11.XSetErrorHandler.argtypes = [ERROR_HANDLER_FUNC]
        self.xext.XShapeCombineRectangles.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int,
            ctypes.c_int, ctypes.c_int, ctypes.POINTER(XRectangle),
            ctypes.c_int, ctypes.c_int, ctypes.c_int,
        ]
        self.xext.XShapeCombineMask.argtypes = [
            ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int,
            ctypes.c_int, ctypes.c_int, ctypes.c_ulong, ctypes.c_int,
        ]

    def _get_property(self, wid: int, atom: int, req_type: int, longs: int = 64) -> bytes | None:
        actual_type = ctypes.c_ulong()
        actual_fmt = ctypes.c_int()
        nitems = ctypes.c_ulong()
        bytes_after = ctypes.c_ulong()
        prop_ptr = ctypes.c_void_p()
        rc = self.x11.XGetWindowProperty(
            self.dpy, wid, atom, 0, longs, False, req_type,
            ctypes.byref(actual_type), ctypes.byref(actual_fmt),
            ctypes.byref(nitems), ctypes.byref(bytes_after),
            ctypes.byref(prop_ptr),
        )
        if rc != 0 or not prop_ptr.value:
            return None
        try:
            byte_len = nitems.value * (
                ctypes.sizeof(ctypes.c_ulong) if actual_fmt.value == 32 else actual_fmt.value // 8
            )
            return ctypes.string_at(prop_ptr.value, byte_len)
        finally:
            self.x11.XFree(prop_ptr)

    def _get_geometry(self, wid: int) -> tuple[int, int] | None:
        root_ret = ctypes.c_ulong()
        x_ret = ctypes.c_int()
        y_ret = ctypes.c_int()
        w_ret = ctypes.c_uint()
        h_ret = ctypes.c_uint()
        bw_ret = ctypes.c_uint()
        d_ret = ctypes.c_uint()
        ok = self.x11.XGetGeometry(
            self.dpy, wid, ctypes.byref(root_ret),
            ctypes.byref(x_ret), ctypes.byref(y_ret),
            ctypes.byref(w_ret), ctypes.byref(h_ret),
            ctypes.byref(bw_ret), ctypes.byref(d_ret),
        )
        if not ok:
            return None
        return (int(w_ret.value), int(h_ret.value))

    def _get_extents(self, wid: int) -> tuple[int, int, int, int]:
        raw = self._get_property(wid, self.atom_gtk_extents, self.atom_cardinal, longs=4)
        if not raw:
            return (0, 0, 0, 0)
        long_sz = ctypes.sizeof(ctypes.c_ulong)
        if len(raw) < 4 * long_sz:
            return (0, 0, 0, 0)
        vals = (ctypes.c_ulong * 4).from_buffer_copy(raw[: 4 * long_sz])
        return (int(vals[0]), int(vals[1]), int(vals[2]), int(vals[3]))

    def _check_is_ghostty(self, wid: int) -> bool:
        if wid in self.tracked_ghostty:
            return True
        if wid in self.non_ghostty:
            return False
        raw_cls = self._get_property(wid, self.atom_wm_class, ANY_PROPERTY_TYPE, longs=64)
        if raw_cls is None:
            return False
        if is_ghostty_class(raw_cls):
            self.tracked_ghostty[wid] = None
            self.x11.XSelectInput(self.dpy, wid, STRUCTURE_NOTIFY_MASK | PROPERTY_CHANGE_MASK)
            return True
        self.non_ghostty.add(wid)
        return False

    def sync_window(self, wid: int) -> None:
        if not self._check_is_ghostty(wid):
            return
        geom = self._get_geometry(wid)
        if geom is None:
            return
        extents = self._get_extents(wid)
        clip = compute_clip_rect(geom[0], geom[1], extents)
        if self.tracked_ghostty.get(wid) == clip and clip is not None:
            return
        if clip is None:
            self.xext.XShapeCombineMask(self.dpy, wid, SHAPE_BOUNDING, 0, 0, 0, SHAPE_SET)
        else:
            rect = XRectangle(*clip)
            self.xext.XShapeCombineRectangles(
                self.dpy, wid, SHAPE_BOUNDING, 0, 0, ctypes.byref(rect), 1, SHAPE_SET, UNSORTED
            )
        self.tracked_ghostty[wid] = clip
        self.x11.XFlush(self.dpy)

    def scan_existing(self) -> None:
        raw = self._get_property(self.root, self.atom_client_list, self.atom_window, longs=256)
        if not raw:
            return
        long_sz = ctypes.sizeof(ctypes.c_ulong)
        count = len(raw) // long_sz
        wids = (ctypes.c_ulong * count).from_buffer_copy(raw[: count * long_sz])
        for wid in wids:
            self.sync_window(int(wid))

    def run(self) -> None:
        self.x11.XSelectInput(self.dpy, self.root, SUBSTRUCTURE_NOTIFY_MASK | PROPERTY_CHANGE_MASK)
        self.scan_existing()
        event = XEvent()
        while True:
            self.x11.XNextEvent(self.dpy, ctypes.byref(event))
            etype = event.type
            if etype == MAP_NOTIFY:
                self.sync_window(int(event.xmap.window))
            elif etype == CONFIGURE_NOTIFY:
                wid = int(event.xconfigure.window)
                if wid in self.tracked_ghostty:
                    self.sync_window(wid)
            elif etype == PROPERTY_NOTIFY:
                wid = int(event.xproperty.window)
                atom = int(event.xproperty.atom)
                if wid == self.root and atom == self.atom_client_list:
                    self.scan_existing()
                elif atom == self.atom_gtk_extents and self._check_is_ghostty(wid):
                    self.sync_window(wid)
            elif etype == DESTROY_NOTIFY:
                wid = int(event.xdestroywindow.window)
                self.tracked_ghostty.pop(wid, None)
                self.non_ghostty.discard(wid)


def main() -> int:
    cfg_home = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
    pid_file = cfg_home / "ghostty" / "blur-clip.pid"
    pid_file.parent.mkdir(parents=True, exist_ok=True)
    pid_file.write_text(f"{os.getpid()}\n", encoding="utf-8")

    def cleanup(_signum: int, _frame: object) -> None:
        pid_file.unlink(missing_ok=True)
        sys.exit(0)

    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)

    try:
        BlurClipper().run()
    finally:
        pid_file.unlink(missing_ok=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
