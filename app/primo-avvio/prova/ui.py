#!/usr/bin/env python3
"""Aiuto di prova-primo-avvio.sh: legge un file di "uiautomator dump" e risponde a domande semplici.
uso: ui.py find FILE id|text|ci|prefisso|contiene VALORE -> "x y" del centro del primo nodo trovato (uscita 1 se manca)
     ui.py get FILE ID ATTRIBUTO                       -> valore dell'attributo del nodo con quel resource-id (suffisso dopo "id/")
     ui.py focused FILE                                -> resource-id (suffisso) del nodo con il fuoco, vuoto se nessuno
     ui.py lista FILE                                  -> "x ymin ymax" della lista aperta dalla finestra di scelta
     ui.py testi FILE                                  -> tutti i testi non vuoti, separati da " | "
"""
import re
import sys
import xml.etree.ElementTree as ET


def nodi(path):
    return list(ET.parse(path).getroot().iter("node"))


def limiti(n):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds", ""))
    return tuple(int(v) for v in m.groups()) if m else (0, 0, 0, 0)


def corto(rid):
    return rid.split("/", 1)[1] if "/" in rid else rid


def main():
    cmd, path = sys.argv[1], sys.argv[2]
    ns = nodi(path)
    if cmd == "find":
        kind, val = sys.argv[3], sys.argv[4]
        for n in ns:
            t, rid = n.get("text", ""), n.get("resource-id", "")
            ok = ((kind == "id" and corto(rid) == val) or (kind == "text" and t == val)
                  or (kind == "ci" and t.lower() == val.lower())
                  or (kind == "prefisso" and t.startswith(val)) or (kind == "contiene" and val in t))
            if ok:
                x1, y1, x2, y2 = limiti(n)
                print((x1 + x2) // 2, (y1 + y2) // 2)
                return 0
        return 1
    if cmd == "get":
        for n in ns:
            if corto(n.get("resource-id", "")) == sys.argv[3]:
                print(n.get(sys.argv[4], ""))
                return 0
        return 1
    if cmd == "focused":
        for n in ns:
            if n.get("focused") == "true":
                print(corto(n.get("resource-id", "")))
                return 0
        print("")
        return 0
    if cmd == "lista":
        for n in ns:
            if n.get("class") == "android.widget.ListView":
                x1, y1, x2, y2 = limiti(n)
                print((x1 + x2) // 2, y1, y2)
                return 0
        return 1
    if cmd == "testi":
        print(" | ".join(n.get("text") for n in ns if n.get("text")))
        return 0
    return 2


sys.exit(main())
