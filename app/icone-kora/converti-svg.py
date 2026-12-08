#!/usr/bin/env python3
"""Converte un SVG in PNG quadrato (libreria di sistema librsvg, via ctypes: nessun programma o pacchetto in piu').

uso: converti-svg.py <lato in pixel> <file.svg> <file.png>

Il disegno e' reso nel quadrato <lato> x <lato> mantenendo le proporzioni e centrato, su fondo trasparente
(un SVG non quadrato non viene deformato). Usa librsvg-2.so.2 e libcairo.so.2, gia' presenti nel server
(Debian: librsvg2-2, libcairo2). Esce con 1 e un messaggio su stderr se qualcosa non va.
"""
import ctypes
import sys


class Rettangolo(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double),
                ("width", ctypes.c_double), ("height", ctypes.c_double)]


class GError(ctypes.Structure):
    _fields_ = [("domain", ctypes.c_uint32), ("code", ctypes.c_int), ("message", ctypes.c_char_p)]


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    lato = int(argv[1])
    svg, png = argv[2], argv[3]
    rsvg = ctypes.CDLL("librsvg-2.so.2")
    cairo = ctypes.CDLL("libcairo.so.2")
    gobj = ctypes.CDLL("libgobject-2.0.so.0")

    rsvg.rsvg_handle_new_from_file.restype = ctypes.c_void_p
    rsvg.rsvg_handle_new_from_file.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.POINTER(GError))]
    rsvg.rsvg_handle_render_document.restype = ctypes.c_int
    rsvg.rsvg_handle_render_document.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(Rettangolo),
                                                  ctypes.POINTER(ctypes.POINTER(GError))]
    cairo.cairo_image_surface_create.restype = ctypes.c_void_p
    cairo.cairo_image_surface_create.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int]
    cairo.cairo_create.restype = ctypes.c_void_p
    cairo.cairo_create.argtypes = [ctypes.c_void_p]
    cairo.cairo_surface_write_to_png.restype = ctypes.c_int
    cairo.cairo_surface_write_to_png.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    cairo.cairo_destroy.argtypes = [ctypes.c_void_p]
    cairo.cairo_surface_destroy.argtypes = [ctypes.c_void_p]
    cairo.cairo_status.argtypes = [ctypes.c_void_p]
    cairo.cairo_surface_status.argtypes = [ctypes.c_void_p]
    gobj.g_object_unref.argtypes = [ctypes.c_void_p]

    err = ctypes.POINTER(GError)()
    h = rsvg.rsvg_handle_new_from_file(svg.encode(), ctypes.byref(err))
    if not h:
        print("lettura SVG fallita (%s): %s" % (svg, err.contents.message.decode() if err else "?"), file=sys.stderr)
        return 1
    CAIRO_FORMAT_ARGB32 = 0
    surf = cairo.cairo_image_surface_create(CAIRO_FORMAT_ARGB32, lato, lato)
    if cairo.cairo_surface_status(surf) != 0:
        print("superficie cairo non creata", file=sys.stderr)
        return 1
    cr = cairo.cairo_create(surf)
    vp = Rettangolo(0, 0, lato, lato)
    err = ctypes.POINTER(GError)()
    ok = rsvg.rsvg_handle_render_document(h, cr, ctypes.byref(vp), ctypes.byref(err))
    if not ok:
        print("resa SVG fallita (%s): %s" % (svg, err.contents.message.decode() if err else "?"), file=sys.stderr)
        return 1
    if cairo.cairo_surface_write_to_png(surf, png.encode()) != 0:
        print("scrittura PNG fallita: %s" % png, file=sys.stderr)
        return 1
    cairo.cairo_destroy(cr)
    cairo.cairo_surface_destroy(surf)
    gobj.g_object_unref(h)
    return 0


sys.exit(main(sys.argv))
