#!/usr/bin/env python3
"""Controlla un fotogramma PPM (P6) salvato dalla prova delle webcam: non nero, non piatto, e, con
--sorgente, con luminanza media vicina a quella dell'immagine MJPEG che la webcam finta ha trasmesso.
Uso: controlla-fotogramma.py <file.ppm> [--sorgente <file.jpg>]
Stampa una riga "media=<luma> dev=<deviazione> ..." e termina con "ESITO: SI" o "ESITO: NO (motivo)".
Codice d'uscita 0 se SI, 1 se NO. Da lanciare con python3 -I."""
import subprocess
import sys

import numpy as np


def leggi_ppm(percorso):
    with open(percorso, "rb") as f:
        dati = f.read()
    # intestazione: P6 \n w h \n 255 \n
    parti = dati.split(None, 4)
    if parti[0] != b"P6":
        raise ValueError("non e' un PPM P6")
    w, h = int(parti[1]), int(parti[2])
    inizio = len(dati) - w * h * 3
    px = np.frombuffer(dati[inizio:], dtype=np.uint8).reshape(h, w, 3).astype(np.float64)
    return w, h, px


def luma(px):
    return 0.299 * px[..., 0] + 0.587 * px[..., 1] + 0.114 * px[..., 2]


def main():
    args = sys.argv[1:]
    if not args:
        print("uso: controlla-fotogramma.py <file.ppm> [--sorgente <file.jpg>]")
        return 2
    sorgente = None
    if "--sorgente" in args:
        i = args.index("--sorgente")
        sorgente = args[i + 1]
    try:
        w, h, px = leggi_ppm(args[0])
    except Exception as e:  # noqa: BLE001
        print(f"ESITO: NO (fotogramma illeggibile: {e})")
        return 1
    y = luma(px)
    media, dev = float(y.mean()), float(y.std())
    campione = px[:: max(1, h // 60), :: max(1, w // 60)].reshape(-1, 3).astype(np.uint8)
    colori = len({tuple(p) for p in campione.tolist()})
    print(f"media={media:.1f} dev={dev:.1f} colori_distinti={colori} dimensione={w}x{h}")
    if media < 20:
        print(f"ESITO: NO (fotogramma nero: luminanza media {media:.1f} < 20)")
        return 1
    if dev < 8 or colori < 8:
        print(f"ESITO: NO (fotogramma piatto: deviazione {dev:.1f}, colori {colori})")
        return 1
    if sorgente:
        grezzo = subprocess.run(
            ["ffmpeg", "-v", "error", "-i", sorgente, "-f", "rawvideo", "-pix_fmt", "gray", "-"],
            capture_output=True, check=True).stdout
        sy = np.frombuffer(grezzo, dtype=np.uint8).astype(np.float64)
        print(f"sorgente: media={sy.mean():.1f} dev={sy.std():.1f}")
        if abs(sy.mean() - media) > 25:
            print(f"ESITO: NO (la luminanza media {media:.1f} e' lontana da quella trasmessa {sy.mean():.1f})")
            return 1
    print("ESITO: SI")
    return 0


if __name__ == "__main__":
    sys.exit(main())
