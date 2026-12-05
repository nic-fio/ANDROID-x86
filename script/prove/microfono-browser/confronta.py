#!/usr/bin/env python3
# Misura delle registrazioni del browser (binario M5, prova-microfono-browser.sh): per ogni variante di elaborazione
# (tutto, nulla, aec, ns, agc) dice quanto la registrazione segue l'originale e quanto l'elaborazione ha schiacciato il fondo.
#
# uso: confronta.py <originale.raw> <cartella> <prefisso> [--colpo-ms N] [--misura <misura-voce.py>] [--dir <file.wav>]
#   originale.raw   PCM 16 bit stereo 44100 Hz (il periodo che la prova suona a ripetizione nella scheda Loopback)
#   cartella        dove stanno <prefisso>-<variante>.wav (WAV 16 bit mono che la pagina ha rimandato)
#   --colpo-ms N    i primi N ms dell'originale sono il "colpo" iniettato: non contano ne' come voce ne' come pausa
#   --dir           registrazione di controllo diretta da ALSA (tinycap), solo per confronto
# Per ogni file: corr, cali e perdite seguono misura-voce.py (la misura di prova-microfono-voce.sh: allineamento,
# finestre di parlato perse, cali brevi), ma saltando le finestre del colpo iniettato (--colpo-ms), che un filtro
# puo' sopprimere senza rovinare la voce; i valori di misura-voce.py cosi' com'e', colpo compreso, sono scritti
# tra parentesi. In piu', sulle finestre da 10 ms allineate all'originale (stesso ritardo trovato da misura-voce.py):
#   voce / pausa   finestre con parlato / finestre ben dentro le pause (sotto l'8% del 95-esimo percentile
#                  dell'inviluppo originale, con 100 ms di margine da ogni lato)
#   FONDO_DB       (voce/pausa della registrazione) meno (voce/pausa dell'originale), in dB: positivo = il
#                  fondo e' stato abbassato rispetto alla voce (fondo schiacciato); 0 = fondo come l'originale
#   VAR_DB         deviazione standard (dB) dell'inviluppo sulle finestre di voce, registrazione meno originale:
#                  negative = livello della voce piu' costante dell'originale (compressione, controllo di volume)
#   GUAD_STD_DB    deviazione standard (dB) del guadagno finestra per finestra (registrazione/originale) sul parlato:
#                  alta = il guadagno si muove (AGC, soppressore che apre e chiude)
# Verdetto sulla via "tutto" rispetto alla via "nulla" (stessa catena, elaborazione tutta spenta): "tutto" segue
# l'originale quanto "nulla" se: correlazione (senza il colpo) almeno 0,80 e non sotto quella di "nulla" di piu' di
# 0,05; perdite di parlato non oltre il 3%; cali non piu' di 3 sopra "nulla"; GUAD_STD_DB non piu' di 3 dB sopra
# quello di "nulla"; VAR_DB non piu' di 3 dB sotto quello di "nulla". Il fondo abbassato (FONDO_DB) NON fa fallire il
# verdetto: la riduzione del rumore di WebRTC toglie 15-18 dB nelle pause anche su Linux, e' il suo comportamento normale;
# si stampa soltanto (riga "fondo abbassato di ... dB: informativo"), insieme ai suoi effetti per via. Lo stesso confronto
# vale per aec, ns, agc (si stampa quali superano le soglie: e' l'effetto che rovina la voce).
# Ultima riga: "VERDETTO: SI" oppure "VERDETTO: NO (motivi)"; prima, una riga "RIGA|..." per file (leggibile da script).
import array
import math
import os
import re
import subprocess
import sys

FRAME_MS = 10
VARIANTI = ["tutto", "nulla", "aec", "ns", "agc"]


def leggi_raw_stereo(percorso):
    d = open(percorso, "rb").read()
    d = d[: len(d) // 4 * 4]
    c = array.array("h")
    c.frombytes(d)
    if sys.byteorder != "little":
        c.byteswap()
    return c[0::2], 44100


def leggi_wav(percorso):
    d = open(percorso, "rb").read()
    pos = 12
    ch = rate = 0
    while pos + 8 <= len(d):
        tag, n = d[pos:pos + 4], int.from_bytes(d[pos + 4:pos + 8], "little")
        if tag == b"fmt ":
            ch = int.from_bytes(d[pos + 10:pos + 12], "little")
            rate = int.from_bytes(d[pos + 12:pos + 16], "little")
        elif tag == b"data":
            dati = d[pos + 8:pos + 8 + n]
            dati = dati[: len(dati) // (2 * ch) * (2 * ch)]
            c = array.array("h")
            c.frombytes(dati)
            if sys.byteorder != "little":
                c.byteswap()
            return c[0::ch], rate
        pos += 8 + n + (n & 1)
    raise SystemExit("WAV senza fmt o senza dati: " + percorso)


def inviluppo(c, freq):
    n = freq * FRAME_MS // 1000
    return [(sum(x * x for x in c[i:i + n]) / n) ** 0.5 for i in range(0, len(c) - n + 1, n)]


def db(x):
    return 20 * math.log10(max(x, 1.0))  # sotto 1 LSB si conta 0 dB: i silenzi digitali non gonfiano le deviazioni


def dev_std(v):
    if len(v) < 2:
        return 0.0
    m = sum(v) / len(v)
    return (sum((x - m) ** 2 for x in v) / len(v)) ** 0.5


def misura_base(misura, orig_raw, wav):
    r = subprocess.run([sys.executable, "-I", misura, orig_raw, wav], capture_output=True, text=True)
    out = r.stdout
    m = re.search(r"ritardo di allineamento: (\d+) ms; guadagno medio: ([0-9.]+)", out)
    g = lambda k: (re.search(r"^%s: (\S+)" % k, out, re.M) or [None, None])[1]
    esito = re.findall(r"^ESITO: (.*)$", out, re.M)
    return {
        "lag": int(m.group(1)) // FRAME_MS if m else None,
        "corr": float(g("CORR")) if g("CORR") else None,
        "cali": int(g("CALI")) if g("CALI") else None,
        "perdite": float(g("PERDITE")) if g("PERDITE") else None,
        "esito": esito[-1] if esito else "NO (misura-voce.py senza esito: %s)" % out.strip()[-120:],
    }


def classifica(orig, colpo_win):
    """Indici (finestre dell'originale) di voce e di pausa."""
    N = len(orig)
    p95 = sorted(orig)[int(N * 0.95)]
    voce, pausa = set(), set()
    for j in range(colpo_win, N):
        if orig[j] > 0.15 * p95 and orig[max(j - 1, 0)] > 0.15 * p95 and orig[(j + 1) % N] > 0.15 * p95:
            voce.add(j)
    margine = 10  # 100 ms
    for j in range(colpo_win + margine, N - margine):
        if all(orig[k] < 0.08 * p95 for k in range(j - margine, j + margine + 1)):
            pausa.add(j)
    return voce, pausa


def extra(orig, rec, lag, voce, pausa):
    N, M = len(orig), len(rec)
    ini = min(50, M // 10)  # come misura-voce.py: si salta il primo mezzo secondo della registrazione
    vo, po, vr, pr, ldb, vdb_o, vdb_r = [], [], [], [], [], [], []
    for j in range(ini, M):
        k = (lag + j) % N
        if k in voce:
            vo.append(orig[k] ** 2)
            vr.append(rec[j] ** 2)
            vdb_o.append(db(orig[k]))
            vdb_r.append(db(rec[j]))
            ldb.append(db(rec[j]) - db(orig[k]))
        elif k in pausa:
            po.append(orig[k] ** 2)
            pr.append(rec[j] ** 2)
    if not vo or not po:
        return None
    rms = lambda v: (sum(v) / len(v)) ** 0.5
    snr_o = db(rms(vo)) - db(rms(po))
    snr_r = db(rms(vr)) - db(rms(pr))
    return {
        "fondo_db": snr_r - snr_o,
        "var_db": dev_std(vdb_r) - dev_std(vdb_o),
        "guad_std_db": dev_std(ldb),
        "voce_rms": rms(vr), "pausa_rms": rms(pr), "voce_orig": rms(vo), "pausa_orig": rms(po),
        "n_voce": len(vo), "n_pausa": len(po),
    }


def senza_colpo(orig, rec, lag, colpo_win):
    """Correlazione, cali e perdite come misura-voce.py ma saltando le finestre dell'originale che sono il colpo
    iniettato (indice < colpo_win), e profilo del guadagno (dB, registrazione/originale) per ogni secondo del periodo."""
    N, M = len(orig), len(rec)
    ini = min(50, M // 10)
    # zona del colpo con 100 ms di margine (il ritardo d'allineamento e' a 10 ms: il colpo ne sconfina) e, se c'e' colpo,
    # le ultime 5 finestre del periodo (il colpo ricomincia li')
    fine_zona = colpo_win + 10 if colpo_win else 0
    dentro = lambda k: k >= fine_zona and (not colpo_win or k < N - 5)
    idx = [j for j in range(ini, M) if dentro((lag + j) % N)]
    r = [rec[j] for j in idx]
    o = [orig[(lag + j) % N] for j in idx]
    corr = pearson(r, o) if len(r) > 10 else 0.0
    num = sum(x * y for x, y in zip(r, o))
    den = sum(y * y for y in o)
    g = num / den if den else 0.0
    ordinati = sorted(orig)
    soglia = 0.15 * ordinati[int(N * 0.95)]
    parlato = persi = corsa = 0
    cali = 0
    for j in range(ini + 1, M - 1):
        k, kp, kn = (lag + j) % N, (lag + j - 1) % N, (lag + j + 1) % N
        if not dentro(k):
            if corsa:
                cali += 1
                corsa = 0
            continue
        atteso = g * min(orig[kp], orig[k], orig[kn])
        if orig[k] > soglia and min(orig[kp], orig[kn]) > soglia:
            parlato += 1
            if rec[j] < 0.2 * atteso:
                persi += 1
                corsa += 1
                continue
        if corsa:
            cali += 1
            corsa = 0
    if corsa:
        cali += 1
    # profilo: per ogni secondo del periodo, rapporto delle energie registrazione/originale (dB), tutte le finestre
    en_r = [0.0] * (N // 100 + 1)
    en_o = [0.0] * (N // 100 + 1)
    for j in range(ini, M):
        k = (lag + j) % N
        en_r[k // 100] += rec[j] ** 2
        en_o[k // 100] += orig[k] ** 2
    profilo = []
    for b in range(len(en_o)):
        if en_o[b] > 0 and en_r[b] > 0:
            profilo.append(10 * math.log10(en_r[b] / en_o[b]))
        else:
            profilo.append(None)
    return {"corr_sc": corr, "cali_sc": cali, "perdite_sc": 100.0 * persi / max(1, parlato), "profilo": profilo}


def pearson(a, b):
    n = len(a)
    ma, mb = sum(a) / n, sum(b) / n
    num = sum((x - ma) * (y - mb) for x, y in zip(a, b))
    da = sum((x - ma) ** 2 for x in a)
    db_ = sum((y - mb) ** 2 for y in b)
    if da <= 0 or db_ <= 0:
        return 0.0
    return num / math.sqrt(da * db_)


def main():
    a = sys.argv[1:]
    colpo_ms = 0
    misura = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "misura-voce.py")
    dirwav = None
    pos = []
    i = 0
    while i < len(a):
        if a[i] == "--colpo-ms":
            colpo_ms = int(a[i + 1]); i += 2
        elif a[i] == "--misura":
            misura = a[i + 1]; i += 2
        elif a[i] == "--dir":
            dirwav = a[i + 1]; i += 2
        else:
            pos.append(a[i]); i += 1
    if len(pos) != 3:
        sys.exit("uso: confronta.py <originale.raw> <cartella> <prefisso> [--colpo-ms N] [--misura FILE] [--dir FILE.wav]")
    orig_raw, cartella, pre = pos
    c, f = leggi_raw_stereo(orig_raw)
    orig = inviluppo(c, f)
    voce, pausa = classifica(orig, colpo_ms // FRAME_MS)
    print("originale: %.1f s, finestre di voce %d, di pausa %d (colpo escluso: %d ms)" % (len(orig) * FRAME_MS / 1000, len(voce), len(pausa), colpo_ms))
    ris = {}
    elenco = [(v, os.path.join(cartella, "%s-%s.wav" % (pre, v))) for v in VARIANTI]
    if dirwav:
        elenco.append(("dir", dirwav))
    print("(corr, cali, perdite% sono quelli senza le finestre del colpo iniettato; tra parentesi quelli di misura-voce.py, colpo compreso)")
    print("%-6s %6s %5s %8s %9s %7s %12s  %s" % ("via", "corr", "cali", "perdite%", "fondo_dB", "var_dB", "guad_std_dB", "esito misura-voce"))
    for nome, wav in elenco:
        if not os.path.isfile(wav) or os.path.getsize(wav) < 1000:
            print("%-6s (manca il file %s)" % (nome, os.path.basename(wav)))
            continue
        b = misura_base(misura, orig_raw, wav)
        c, f = leggi_wav(wav)
        rec = inviluppo(c, f)
        e = extra(orig, rec, b["lag"], voce, pausa) if b["lag"] is not None else None
        b["extra"] = e
        if b["lag"] is not None:
            b.update(senza_colpo(orig, rec, b["lag"], colpo_ms // FRAME_MS))
        ris[nome] = b
        if e:
            print("%-6s %6.3f %5d %8.1f %9.1f %7.1f %12.1f  %s  (%.3f, %d, %.1f)" % (nome, b["corr_sc"], b["cali_sc"], b["perdite_sc"], e["fondo_db"], e["var_db"], e["guad_std_db"], b["esito"], b["corr"], b["cali"], b["perdite"]))
            print("RIGA|%s|%.3f|%d|%.1f|%.1f|%.1f|%.1f|%s" % (nome, b["corr_sc"], b["cali_sc"], b["perdite_sc"], e["fondo_db"], e["var_db"], e["guad_std_db"], b["esito"][:2].strip()))
            print("       guadagno per secondo del periodo (dB, registrazione/originale): " + " ".join("--" if x is None else "%+.0f" % x for x in b["profilo"]))
            print("       livelli RMS (voce, pausa): registrazione %.0f / %.0f; originale %.0f / %.0f" % (e["voce_rms"], e["pausa_rms"], e["voce_orig"], e["pausa_orig"]))
        else:
            print("%-6s corr=%s cali=%s: nessuna finestra di voce o di pausa utilizzabile  %s" % (nome, b["corr"], b["cali"], b["esito"]))
    # confronto di ogni via con "nulla"
    rif = ris.get("nulla")
    cattive = []
    motivi_tutto = []
    if not rif or not rif.get("extra"):
        print("VERDETTO: NO (manca la via 'nulla' di riferimento o non si misura)")
        return
    for nome in ("tutto", "aec", "ns", "agc"):
        r = ris.get(nome)
        if not r or not r.get("extra"):
            if nome == "tutto":
                motivi_tutto.append("via 'tutto' mancante")
            continue
        e, er = r["extra"], rif["extra"]
        m = []
        if r["corr_sc"] < 0.80:
            m.append("correlazione %.2f sotto 0.80" % r["corr_sc"])
        if r["perdite_sc"] > 3.0:
            m.append("perdite %.1f%% (massimo 3%%)" % r["perdite_sc"])
        if r["corr_sc"] < rif["corr_sc"] - 0.05:
            m.append("corr %.2f contro %.2f di 'nulla'" % (r["corr_sc"], rif["corr_sc"]))
        if r["cali_sc"] > rif["cali_sc"] + 3:
            m.append("%d cali contro %d" % (r["cali_sc"], rif["cali_sc"]))
        if e["fondo_db"] > er["fondo_db"] + 6:  # solo informativo: non entra nel verdetto
            print("via %s: fondo abbassato di %.1f dB rispetto a 'nulla' (informativo, comportamento normale della riduzione del rumore)" % (nome, e["fondo_db"] - er["fondo_db"]))
        if e["guad_std_db"] > er["guad_std_db"] + 3:
            m.append("guadagno instabile (+%.1f dB di deviazione)" % (e["guad_std_db"] - er["guad_std_db"]))
        if e["var_db"] < er["var_db"] - 3:
            m.append("livello della voce compresso (%.1f dB)" % (e["var_db"] - er["var_db"]))
        if m:
            cattive.append(nome)
            print("via %s peggiore di 'nulla': %s" % (nome, "; ".join(m)))
            if nome == "tutto":
                motivi_tutto = m
        else:
            print("via %s: come 'nulla'" % nome)
    print("EFFETTI CHE ROVINANO: %s" % (" ".join(c for c in cattive if c != "tutto") or "nessuno"))
    print("VERDETTO: SI" if not motivi_tutto else "VERDETTO: NO (%s)" % "; ".join(motivi_tutto))


main()
