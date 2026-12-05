#!/usr/bin/env python3
"""Legge l'uscita di "aapt2 dump xmltree --file AndroidManifest.xml <apk>" e stampa le attivita' (e gli alias)
del pacchetto, una per riga, separate da tabulazioni:
  tipo  nome  esportata(0/1)  abilitata(0/1)  permesso  azioni(virgole)  schemi(virgole)  mime(virgole)
"esportata" vale 1 se l'attributo exported e' true oppure, mancando l'attributo, se c'e' un intent-filter
(regola di Android prima della 12, utile come ipotesi; da android 12 l'attributo e' obbligatorio con i filtri).
Uso: manifest.py <file di aapt2>"""
import re
import sys

RE_ELEM = re.compile(r'^(\s*)E: (\S+)')
RE_ATTR = re.compile(r'^(\s*)A: (?:[^ ]*:)?([A-Za-z]+)(?:\(0x[0-9a-f]+\))?=(.*)$')


def valore(v):
    m = re.search(r'\(Raw: "(.*)"\)\s*$', v)
    if m:
        return m.group(1)
    v = v.strip()
    if v.startswith('"') and v.endswith('"'):
        return v[1:-1]
    return v


def main():
    pila = []  # (livello, nome elemento, dati)
    comp = []
    with open(sys.argv[1], errors="replace") as f:
        for riga in f:
            riga = riga.rstrip("\n")
            m = RE_ELEM.match(riga)
            if m:
                liv = len(m.group(1))
                while pila and pila[-1][0] >= liv:
                    pila.pop()
                dati = {}
                pila.append((liv, m.group(2), dati))
                if m.group(2) in ("activity", "activity-alias"):
                    dati.update(tipo=m.group(2), azioni=[], schemi=[], mime=[], filtri=0)
                    comp.append(dati)
                continue
            m = RE_ATTR.match(riga)
            if m and pila:
                nome, val = m.group(2), valore(m.group(3))
                el = pila[-1][1]
                dati = pila[-1][2]
                if el in ("activity", "activity-alias"):
                    dati[nome] = val
                elif el in ("action", "data") and len(pila) >= 2:
                    # risale all'attivita'
                    att = next((p[2] for p in reversed(pila) if p[1] in ("activity", "activity-alias")), None)
                    if att is None:
                        continue
                    if el == "action" and nome == "name":
                        att["azioni"].append(val)
                    elif el == "data" and nome == "scheme":
                        att["schemi"].append(val)
                    elif el == "data" and nome == "mimeType":
                        att["mime"].append(val)
                continue
            if "E: intent-filter" in riga:
                pass
    # conta i filtri: seconda passata semplice
    filtri = {}
    pila = []
    cor = None
    with open(sys.argv[1], errors="replace") as f:
        for riga in f:
            m = RE_ELEM.match(riga.rstrip("\n"))
            if not m:
                continue
            liv = len(m.group(1))
            while pila and pila[-1][0] >= liv:
                pila.pop()
            pila.append((liv, m.group(2)))
            if m.group(2) in ("activity", "activity-alias"):
                cor = len(filtri)
                filtri[cor] = 0
            elif m.group(2) == "intent-filter" and cor is not None and any(p[1] in ("activity", "activity-alias") for p in pila):
                filtri[cor] += 1
            elif m.group(2) in ("service", "receiver", "provider", "application"):
                if m.group(2) != "application":
                    cor = None
    for i, a in enumerate(comp):
        a["filtri"] = filtri.get(i, 0)
    for a in comp:
        nome = a.get("name", "?")
        esp = a.get("exported")
        if esp is None:
            esportata = 1 if a["filtri"] else 0
        else:
            esportata = 1 if esp in ("true", "0xffffffff", "-1") else 0
        ena = 0 if a.get("enabled") in ("false", "0x0", "0") else 1
        print("\t".join([a["tipo"], nome, str(esportata), str(ena), a.get("permission", ""),
                         ",".join(a["azioni"]), ",".join(a["schemi"]), ",".join(a["mime"])]))


if __name__ == "__main__":
    main()
