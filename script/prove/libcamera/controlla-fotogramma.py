#!/usr/bin/env python3
"""Controlla un fotogramma PPM (P6, 8 bit) salvato da "cam" (prova-libcamera.sh, binario 5-B).

SI se: intestazione valida, dimensione del file = intestazione + larghezza*altezza*3, non e' nero, non e' piatto
(almeno 16 valori diversi e una deviazione standard sensata). La fotocamera vimc produce una scacchiera di barre colorate:
un file vuoto, tutto nero o di un solo colore e' un errore.
Con --autoprova si controlla il controllo: un fotogramma nero e uno piatto devono dare NO.
Uso: controlla-fotogramma.py <file.ppm> | --autoprova. Ultima riga: ESITO: SI | ESITO: NO (<motivo>).
"""
import math
import sys


def leggi(path):
    dati = open(path, "rb").read()
    parti = dati.split(b"\n", 3)
    if len(parti) < 4 or parti[0] != b"P6":
        return None, "intestazione non P6"
    try:
        larg, alt = (int(x) for x in parti[1].split())
        massimo = int(parti[2])
    except ValueError:
        return None, "intestazione illeggibile"
    if larg <= 0 or alt <= 0 or massimo != 255:
        return None, "dimensioni o massimo non validi (%dx%d, %d)" % (larg, alt, massimo)
    pixel = parti[3]
    if len(pixel) != larg * alt * 3:
        return None, "dimensione sbagliata: %d byte di pixel, attesi %d (%dx%d)" % (len(pixel), larg * alt * 3, larg, alt)
    return (larg, alt, pixel), ""


def valuta(larg, alt, pixel):
    n = len(pixel)
    media = sum(pixel) / n
    var = sum((b - media) ** 2 for b in pixel) / n
    dev = math.sqrt(var)
    distinti = len(set(pixel))
    info = "%dx%d media %.1f dev %.1f valori %d" % (larg, alt, media, dev, distinti)
    if max(pixel) < 8:
        return False, "fotogramma nero (%s)" % info
    if distinti < 16 or dev < 8:
        return False, "fotogramma piatto (%s)" % info
    return True, info


def controlla(path):
    ris, errore = leggi(path)
    if ris is None:
        return False, errore
    return valuta(*ris)


def autoprova():
    nero = (64, 48, bytes(64 * 48 * 3))
    piatto = (64, 48, bytes([120]) * (64 * 48 * 3))
    barre = (64, 48, bytes(((x * 4) % 256) for _ in range(48) for x in range(64) for _ in range(3)))
    ok = True
    for nome, f, atteso in (("nero", nero, False), ("piatto", piatto, False), ("barre", barre, True)):
        r, msg = valuta(*f)
        print("autoprova %s: %s (%s)" % (nome, "SI" if r else "NO", msg))
        ok = ok and (r == atteso)
    return ok


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--autoprova":
        sys.exit(0 if autoprova() else 1)
    if len(sys.argv) != 2:
        print("uso: controlla-fotogramma.py <file.ppm> | --autoprova", file=sys.stderr)
        sys.exit(2)
    r, msg = controlla(sys.argv[1])
    print("ESITO: SI (%s)" % msg if r else "ESITO: NO (%s)" % msg)
    sys.exit(0 if r else 1)
