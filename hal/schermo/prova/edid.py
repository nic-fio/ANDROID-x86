#!/usr/bin/env python3
"""Genera un blocco EDID base (128 byte) con una risoluzione e le dimensioni fisiche in mm.

uso: edid.py <larghezza px> <altezza px> <larghezza mm> <altezza mm> <nome> <file di uscita>

Serve alla prova prova-schermo.sh: con drm.edid_firmware=<connettore>:edid/<file> il kernel
usa questo EDID al posto di quello del connettore virtuale di QEMU (che non permette di
scegliere le misure fisiche), cosi' la prova puo' simulare un tablet da 10" e un monitor da 24".
"""
import sys


def edid(w, h, mmw, mmh, nome):
    b = bytearray(128)
    b[0:8] = bytes([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00])
    b[8:10] = bytes([0x43, 0x48])  # produttore "CH" (ID a 3 lettere, valore di prova)
    b[10:12] = bytes([0x01, 0x00])  # prodotto
    b[12:16] = bytes([1, 0, 0, 0])
    b[16] = 1  # settimana
    b[17] = 34  # anno 2024
    b[18] = 1
    b[19] = 4  # EDID 1.4
    b[20] = 0xA5  # ingresso digitale, 8 bit, DisplayPort
    b[21] = min(255, round(mmw / 10))  # dimensioni in cm (l'asse orizzontale)
    b[22] = min(255, round(mmh / 10))
    b[23] = 120  # gamma 2.2
    b[24] = 0x0A  # RGB, funzioni
    # cromaticita': valori di sRGB
    b[25:35] = bytes([0xEE, 0x91, 0xA3, 0x54, 0x4C, 0x99, 0x26, 0x0F, 0x50, 0x54])
    b[35:38] = bytes([0, 0, 0])  # nessun modo "established"
    for i in range(8):  # modi standard inutilizzati
        b[38 + 2 * i:40 + 2 * i] = bytes([0x01, 0x01])
    # descrittore 1: modo preferito (DTD) con dimensioni dell'immagine in mm
    hb, vb = 40, 12  # blanking orizzontale e verticale
    ht, vt = w + hb, h + vb
    clock = round(ht * vt * 60 / 10000)  # unita' di 10 kHz
    d = bytearray(18)
    d[0:2] = clock.to_bytes(2, "little")
    d[2] = w & 0xFF
    d[3] = hb & 0xFF
    d[4] = ((w >> 8) << 4) | (hb >> 8)
    d[5] = h & 0xFF
    d[6] = vb & 0xFF
    d[7] = ((h >> 8) << 4) | (vb >> 8)
    hfp, hsw, vfp, vsw = 8, 16, 2, 4
    d[8] = hfp & 0xFF
    d[9] = hsw & 0xFF
    d[10] = ((vfp & 0xF) << 4) | (vsw & 0xF)
    d[11] = ((hfp >> 8) << 6) | ((hsw >> 8) << 4) | ((vfp >> 4) << 2) | (vsw >> 4)
    d[12] = mmw & 0xFF
    d[13] = mmh & 0xFF
    d[14] = ((mmw >> 8) << 4) | (mmh >> 8)
    d[15] = d[16] = 0
    d[17] = 0x1E  # non interlacciato, sincronismi digitali
    b[54:72] = d
    # descrittore 2: nome del monitor
    n = nome.encode("ascii")[:13]
    b[72:75] = bytes([0, 0, 0])
    b[75] = 0xFC
    b[76] = 0
    b[77:90] = (n + b"\n" + b" " * 13)[:13]
    # descrittore 3: limiti di frequenza (V min/max Hz, H min/max kHz, clock massimo in 10 MHz)
    b[90:95] = bytes([0, 0, 0, 0xFD, 0])
    b[95:100] = bytes([50, 75, 30, 90, 20])
    b[100] = 0  # formula di temporizzazione predefinita
    b[101] = 0x0A
    b[102:108] = b" " * 6
    # descrittore 4: vuoto
    b[108:111] = bytes([0, 0, 0])
    b[111] = 0x10
    b[112] = 0
    b[126] = 0  # nessuna estensione
    b[127] = (256 - sum(b[:127]) % 256) % 256
    return bytes(b)


def main():
    if len(sys.argv) != 7:
        sys.exit(__doc__)
    w, h, mmw, mmh = (int(x) for x in sys.argv[1:5])
    with open(sys.argv[6], "wb") as f:
        f.write(edid(w, h, mmw, mmh, sys.argv[5]))


if __name__ == "__main__":
    main()
