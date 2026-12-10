#!/usr/bin/env python3
# Analisi di orologio-uscita-qemu.sh (binario M10): legge pagina.log (risultati della pagina) e le fotografie di
# "dumpsys media.audio_flinger" prese durante la prima variante, stampa la tabella e il verdetto.
# uso: analizza.py <cartella dei dati> [pid del browser, separati da virgola: Firefox suona dal processo dei contenuti]
# File letti: pagina.log, foto-1.txt, foto-2.txt (e foto-1.ora, foto-2.ora: orario del server in secondi, una riga).
# Ultima riga: "VERDETTO: SI" oppure "VERDETTO: NO (<motivo>)".
import json
import os
import re
import sys

D = sys.argv[1]
PIDS = {int(x) for x in (sys.argv[2] if len(sys.argv) > 2 else "").split(",") if x.isdigit() and int(x) > 0}
PID = 0  # solo per i messaggi
SOGLIA_MIN, SOGLIA_MAX = 0.97, 1.03
VARIANTI = ["1-interactive", "2-interactive-44100", "3-playback", "4-interactive-sp"]

RIGA_TRACCIA = re.compile(r"^\s*-?\s*(\d+)\s+(yes|no)\s+(\d+)/\s*(\d+)\s+(\d+)\s+(\d+)\s+(\w)\s+0x[0-9a-f]+\s")


mmap_righe = []  # tracce dei thread MMAP dell'ultima fotografia letta


mixer_hal = {}  # frame per giro dei thread MIXER dell'ultima fotografia letta (nome -> HAL frame count)
HAL_MAX = 1536  # patch audio/0004: circa 1024 frame per giro (20 ms); prima della patch 4096


def leggi_foto(percorso):
    """Elenco di righe di traccia: dict(thread, hal, id, attiva, pid, frmcnt, underruns)."""
    righe = []
    mmap_righe.clear()
    mixer_hal.clear()
    mixer = False
    mmap = False
    hal = None
    thread = None
    colonna_fine = None
    with open(percorso, errors="replace") as f:
        for riga in f:
            riga = riga.rstrip("\n")
            m = re.match(r"^-?\s*Output thread \S+, name (\S+),(.*)", riga)
            if m:
                thread = m.group(1)
                hal = None
                mmap = "MMAP_PLAYBACK" in m.group(2)
                mixer = "(MIXER)" in m.group(2)
                continue
            # thread MMAP (AAudio in modo esclusivo, quello di Firefox): niente traccia del mixer, niente contatore di
            # underrun; una riga per client con pid/uid, sessione, porta, formato, maschera, frequenza
            m = re.match(r"^\s+(\d+)/\s*(\d+)\s+(\d+)\s+(\d+)\s+[0-9a-f]+\s+[0-9a-f]+\s+(\d+)\s", riga)
            if m and mmap and thread is not None and not riga.lstrip().startswith("-"):
                mmap_righe.append({"thread": thread, "hal": hal, "pid": int(m.group(1)), "srate": int(m.group(5))})
                continue
            m = re.match(r"^-?\s*HAL frame count: (\d+)", riga)
            if m and thread is not None and hal is None:
                hal = int(m.group(1))
                if mixer:
                    mixer_hal[thread] = hal
                continue
            if re.match(r"^\s*-?\s*Type\s+Id\s+Active", riga):
                colonna_fine = riga.index("Underruns") + len("Underruns")
                continue
            m = RIGA_TRACCIA.match(riga)
            if m and colonna_fine:
                campi = riga[:colonna_fine].split()
                underruns = int(campi[-1]) if campi[-1].isdigit() else None
                # FrmCnt e' il campo prima di FrmRdy, FrmRdy prima di F, F prima di Underruns: da destra, -4
                frm = campi[-4].rstrip("r") if len(campi) >= 4 else ""
                righe.append({"thread": thread, "hal": hal, "id": int(m.group(1)), "attiva": m.group(2) == "yes",
                              "pid": int(m.group(3)), "frmcnt": int(frm) if frm.isdigit() else None,
                              "underruns": underruns})
    return righe


def traccia_chromium(righe, id_noto=None):
    attive = [r for r in righe if r["attiva"] and (not PIDS or r["pid"] in PIDS)]
    if id_noto is not None:
        for r in righe:
            if r["id"] == id_noto and (not PIDS or r["pid"] in PIDS):
                return r
    return attive[0] if attive else None


def orario(percorso):
    try:
        return float(open(percorso).read().split()[0])
    except (OSError, ValueError, IndexError):
        return None


# --- risultati della pagina
risultati = {}
errori = []
fine = False
try:
    with open(os.path.join(D, "pagina.log"), errors="replace") as f:
        for riga in f:
            _, _, testo = riga.rstrip("\n").partition(" ")
            m = re.match(r"^(\d-\S+) (\{.*\})$", testo)
            if m:
                try:
                    risultati[m.group(1)] = json.loads(m.group(2))
                except ValueError:
                    pass
            elif testo.startswith("ERRORE"):
                errori.append(testo)
            elif testo == "FINE":
                fine = True
except OSError:
    pass

print("== Rapporto fra l'orologio di AudioContext e quello vero (atteso 1,00; accettato %.2f-%.2f)" % (SOGLIA_MIN, SOGLIA_MAX))
print("%-22s %9s %11s %6s" % ("variante", "rapporto", "rapportoTs", "rate"))
problemi = []
for nome in VARIANTI:
    r = risultati.get(nome)
    if r is None:
        print("%-22s %9s %11s %6s" % (nome, "-", "-", "-"))
        problemi.append("variante %s senza risultato" % nome)
        continue
    print("%-22s %9.3f %11.3f %6d" % (nome, r["rapporto"], r["rapportoTs"], r["rate"]))
    if not (SOGLIA_MIN <= r["rapporto"] <= SOGLIA_MAX):
        problemi.append("rapporto %.3f in %s" % (r["rapporto"], nome))
r4 = risultati.get("4-interactive-sp")
if r4 and r4.get("intervalli"):
    iv = r4["intervalli"]
    print("   ScriptProcessor: %d callback, intervalli (ms) %s" % (r4["ncb"], " ".join(str(x) for x in iv[:12])))
for e in errori:
    problemi.append("la pagina ha segnalato: " + e)
if not fine:
    problemi.append("la pagina non e' arrivata in fondo")

# --- fotografie di AudioFlinger durante la prima variante
print()
print("== AudioFlinger durante la variante 1-interactive (dumpsys media.audio_flinger, due fotografie)")
f1 = os.path.join(D, "foto-1.txt")
f2 = os.path.join(D, "foto-2.txt")
if not (os.path.exists(f1) and os.path.exists(f2)):
    problemi.append("fotografie di AudioFlinger mancanti")
    print("(mancano)")
else:
    r1 = leggi_foto(f1)
    m1 = list(mmap_righe)
    r2 = leggi_foto(f2)
    m2 = list(mmap_righe)
    mixer2 = dict(mixer_hal)
    # controllo esplicito della patch audio/0004: i thread del mixer devono girare a circa 1024 frame, non a 4096
    # (con 4096 il Web Audio di un client con buffer da 1920 frame gira a mezza velocita': AUD-19)
    for nome, hal in sorted(mixer2.items()):
        print("%-34s %s: %d frame per giro" % ("thread del mixer", nome, hal))
        if hal > HAL_MAX:
            problemi.append("il thread %s del mixer gira a %d frame per giro (attesi circa 1024, patch audio/0004)" % (nome, hal))
    if not mixer2:
        problemi.append("nessun thread del mixer nella fotografia di AudioFlinger")
    t1 = traccia_chromium(r1)
    t2 = traccia_chromium(r2, t1["id"] if t1 else None)
    o1, o2 = orario(os.path.join(D, "foto-1.ora")), orario(os.path.join(D, "foto-2.ora"))
    dt = (o2 - o1) if (o1 and o2) else None
    b1 = [x for x in m1 if not PIDS or x["pid"] in PIDS]
    b2 = [x for x in m2 if not PIDS or x["pid"] in PIDS]
    if (not t1 or not t2) and b1 and b2:
        # Firefox in AAudio MMAP esclusivo salta il mixer di AudioFlinger, cioe' proprio il punto corretto dalla patch
        # audio/0004: cosi' la prova non scoprirebbe una regressione. La prova costringe AAudio a passare dal mixer
        # (backend OpenSL di Gecko): se qui c'e' ancora un thread MMAP la preferenza non e' stata rispettata
        print("%-34s %s (MMAP_PLAYBACK, AAudio esclusivo: non passa dal mixer)" % ("thread del browser", b1[0]["thread"]))
        problemi.append("il browser suona in MMAP esclusivo (thread %s), senza passare dal mixer: la prova non verifica la patch audio/0004; "
                        "serve media.cubeb.backend=opensl nel profilo di Firefox" % b1[0]["thread"])
    elif not t1 or not t2:
        problemi.append("traccia attiva del browser non trovata nelle fotografie")
        print("(traccia attiva del browser non trovata: pid %s)" % (",".join(map(str, sorted(PIDS))) or "qualsiasi"))
    else:
        cresc = (t2["underruns"] - t1["underruns"]) if (t1["underruns"] is not None and t2["underruns"] is not None) else None
        print("%-34s %s" % ("thread del mixer", t1["thread"]))
        print("%-34s %s" % ("frame per giro del mixer (HAL)", t1["hal"]))
        print("%-34s %s" % ("buffer della traccia del browser", t1["frmcnt"]))
        print("%-34s %s -> %s" % ("underrun della traccia (foto 1 -> 2)", t1["underruns"], t2["underruns"]))
        print("%-34s %s" % ("distanza fra le fotografie (s)", "%.1f" % dt if dt else "?"))
        print("%-34s %s" % ("crescita degli underrun", cresc))
        if cresc is None:
            problemi.append("underrun non leggibili")
        elif cresc > 0:
            problemi.append("underrun in crescita (+%d in %s s)" % (cresc, "%.1f" % dt if dt else "?"))
print()
if problemi:
    print("VERDETTO: NO (%s)" % "; ".join(problemi))
    sys.exit(1)
print("VERDETTO: SI")
