#!/usr/bin/env python3
# Simula la risoluzione di file_contexts (grafica/sepolicy/file_contexts) su una finta cartella sysfs: per ogni file
# regolare stampa "<contesto> <percorso relativo>" (solo i file che hanno un'etichetta); il percorso reale e' quello
# che il kernel mostrerebbe sotto /sys. Precedenza come libselinux (selabel_file): fra le voci che corrispondono per
# intero vince quella con il prefisso letterale piu' lungo, a parita' la stringa piu' lunga, a parita' l'ultima.
# uso: etichette-prova.py <file_contexts> <radice della finta sysfs>
import os
import re
import sys


def voci(percorso):
    out = []
    with open(percorso) as f:
        for riga in f:
            riga = riga.strip()
            if not riga or riga.startswith("#"):
                continue
            parti = riga.split()
            if len(parti) < 2 or not parti[0].startswith("/sys/"):
                continue
            regex, ctx = parti[0], parti[-1]
            stem = re.split(r"[.\[\](){}*+?|^$\\]", regex, maxsplit=1)[0]
            out.append((len(stem), len(regex), len(out), re.compile(regex), ctx))
    return out


def main():
    fc, radice = sys.argv[1], sys.argv[2]
    regole = voci(fc)
    for cartella, _dirs, files in os.walk(radice):
        for nome in files:
            p = os.path.join(cartella, nome)
            if os.path.islink(p):
                continue
            rel = os.path.relpath(p, radice)
            reale = "/sys/" + rel
            trovate = [v for v in regole if v[3].fullmatch(reale)]
            if trovate:
                print(max(trovate)[4], rel)


main()
