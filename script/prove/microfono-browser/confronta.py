#!/usr/bin/env python3
# Misura delle registrazioni del browser (binario M5, prova-microfono-browser.sh): per ogni variante di elaborazione
# (tutto, nulla, aec, ns, agc) dice quanto la registrazione segue l'originale e quanto l'elaborazione ha schiacciato il fondo.
#
# uso: confronta.py <originale.raw> <cartella> <prefisso> [--colpo-ms N] [--misura <misura-voce.py>] [--dir <file.wav>]
#                   [--varianti a,b,..] [--corr-minima X] [--margine-corr X]
#   originale.raw   PCM 16 bit stereo 44100 Hz (il periodo che la prova suona a ripetizione nella scheda Loopback)
#   cartella        dove stanno <prefisso>-<variante>.wav (WAV 16 bit mono che la pagina ha rimandato)
#   --colpo-ms N    i primi N ms dell'originale sono il "colpo" iniettato: non contano ne' come voce ne' come pausa
#   --dir           registrazione di controllo diretta da ALSA (tinycap), solo per confronto
#   --corr-minima X     correlazione minima assoluta di ogni via con elaborazione (predefinito 0.80: calibrato su Chromium)
#   --margine-corr X    quanto la correlazione puo' scendere sotto quella di 'nulla' (predefinito 0.05, Chromium). Firefox
#                       (AGC e riduzione del rumore di WebRTC piu' invasive) vuole valori piu' larghi: la prova ne passa
#                       0.65 e 0.30 (prova-microfono-browser.sh); cali, perdite, guadagno instabile restano come sempre.
#   --nulla-corr-minima X  correlazione minima della via 'nulla' (predefinito 0.90, sempre; perdite massime 3%): le soglie larghe
#                       di sopra valgono solo per le vie con l'elaborazione
#   --varianti      elenco delle varianti da misurare (predefinito: tutto,nulla,aec,ns,agc; binario M7: anche quelle con uscita
#                   audio aperta, es. tutto-sil, che si stampano con il loro profilo di guadagno ma non entrano nel verdetto)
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
# 0,05; perdite di parlato non oltre il 3%; cali non piu' di 3 sopra "nulla"; GUAD_STD_DB non piu' di 5 dB sopra (GUAD_MARGINE_DB, tarato: vedi sotto)
# quello di "nulla"; VAR_DB non piu' di 3 dB sotto quello di "nulla". Il fondo abbassato (FONDO_DB) NON fa fallire il
# verdetto: la riduzione del rumore di WebRTC toglie 15-18 dB nelle pause anche su Linux, e' il suo comportamento normale;
# si stampa soltanto (riga "fondo abbassato di ... dB: informativo"), insieme ai suoi effetti per via. Lo stesso confronto
# vale per aec, ns, agc (si stampa quali superano le soglie: e' l'effetto che rovina la voce).
# Ultima riga: "VERDETTO: SI" oppure "VERDETTO: NO (motivi)"; prima, una riga "RIGA|..." per file (leggibile da script).
#
# Secondo modo, SENZA originale (binario M6, pagina-microfono-tablet.sh: voce vera detta dall'utente, nessun riferimento):
#   confronta.py --senza-originale <cartella> <prefisso> [--modo par|seq]
#   cerca <prefisso>-<variante>.wav (+ .json) per tutto, nulla, aec, ns, agc, ovr e <prefisso>-ovr-rec.* (il file del
#   MediaRecorder, decodificato con ffmpeg: mostra se il difetto nasce dopo la codifica). Misure assolute per file, in
#   finestre da 10 ms: primo parlato (s), zeri digitali (silenzio inserito), salti dell'orario di cattura e dimensione
#   dei blocchi (dal .json), rapporto audio/orologio, "cali" = buchi di 10-120 ms quasi muti con voce su entrambi i lati
#   (anche le pause naturali fra sillabe ne danno: conta il confronto con "nulla"). Con --modo par le varianti hanno
#   registrato insieme la stessa voce: i file si allineano sull'inviluppo e per ogni variante si contano i "cali propri",
#   cioe' buchi dove "nulla" ha voce (nascono nel trattamento). Righe "RIGA2|..." per file, poi "SINTESI: ..." (dove
#   nascono i cali) e "VERDETTO: SI" (misura riuscita) oppure "VERDETTO: NO (motivo)".
#   Binario M7: varianti con uscita audio aperta (<base>-sil, <base>-bas, <base>-vis, base = nulla, tutto, aec, ns, agc, ovr; la pagina
#   apre una Web Audio verso l'altoparlante, in silenzio o con suono basso). Per ogni file anche: "voce a" = istante
#   d'arrivo della prima voce dall'avvio della variante (ritardo del primo blocco + primo parlato), livello della voce
#   per secondo (90-esimo percentile dell'inviluppo, dB) e due numeri sull'attenuazione nel tempo: "att.3s" = mediana del livello dei primi
#   3 s meno la mediana del resto (negativo = l'inizio e' piu' basso) e "deriva" = mediana dell'ultimo terzo meno quella del
#   primo (negativo = la voce cala nel tempo). La SINTESI confronta ogni variante con uscita con la sua base senza uscita.
#   Binario M8: varianti che prelevano come i siti (<base>-sp, <base>-ctx, <base>-sp-carico, <base>-ctx-carico: ScriptProcessorNode da 4096
#   o AudioWorklet in un AudioContext, senza o con carico sul filo principale). Per OGNI file (serve numpy; senza, la misura si salta) si
#   cerca la firma dell'mp3 di Online Voice Recorder: "copie a +4096" = finestre da 512 campioni (passo 256, sopra -60 dBFS circa) uguali
#   all'audio di 4096 campioni prima (correlazione > 0,995; come copie-ovr.py), con la loro percentuale, la lunghezza delle corse e il
#   periodo fra l'inizio di una corsa e la successiva (nell'mp3: 8192 campioni); come controllo le stesse a +3072 e +6144 (devono dare ~0).
#   Per le varianti nuove si stampano anche le misure della pagina (meta.prelievo): orologio di AudioContext contro orologio vero,
#   campioni ricevuti contro attesi, callback, ritardi del filo principale; la SINTESI chiude con una LETTURA (dedotta, non misurata)
#   sui due sospetti: orologi diversi oppure filo principale in ritardo.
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


CORR_MIN = 0.80
MARGINE_CORR = 0.05
# Margine di GUAD_STD_DB (dB sopra 'nulla'), tarato sui dati (STR-62, 2026-12-11): su 83 misure di build sane (Firefox, voci sint,
# reale, reale-lp, giri del 10-11 dicembre, con e senza il ramo audio di R-A11) la differenza tutto-meno-nulla ha media 2,2 dB,
# deviazione 0,56, massimo 4,2. Guasto vero con questa misura: il colpo d'apertura grezzo (2026-12-05-112354/colpo-grezzo, prima
# del filtro nell'HAL) ha differenza 18,9 dB (corr -0,01, perdite 54%). Il caso sint con perdite 8,4% (2026-12-05-103329) NON lo
# scopre questo margine (differenza circa -83, perche' "nulla" era rotta): lo scoprono correlazione, perdite e soglie assolute
# di "nulla". reale-colpo (differenza 15,9-17,0) e' solo un confronto: il colpo e' iniettato a flusso aperto e per costruzione
# resta NO. 5,0 = massimo sano + 0,8 dB (circa media + 5 sigma): 4,2 contro 18,9 (solo guasti veri). Era 3,0, dentro il rumore dell'AGC.
GUAD_MARGINE_DB = 5.0
NULLA_CORR_MIN = 0.90   # soglia assoluta della via 'nulla' (HAL e AAudio senza elaborazione): oggi 0,978-0,989
NULLA_PERDITE_MAX = 3.0


def main():
    a = sys.argv[1:]
    colpo_ms = 0
    misura = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "misura-voce.py")
    dirwav = None
    varianti = VARIANTI
    pos = []
    i = 0
    global CORR_MIN, MARGINE_CORR, NULLA_CORR_MIN
    while i < len(a):
        if a[i] == "--corr-minima":
            CORR_MIN = float(a[i + 1]); i += 2
        elif a[i] == "--nulla-corr-minima":
            NULLA_CORR_MIN = float(a[i + 1]); i += 2
        elif a[i] == "--margine-corr":
            MARGINE_CORR = float(a[i + 1]); i += 2
        elif a[i] == "--varianti":
            varianti = [v for v in a[i + 1].split(",") if v]; i += 2
        elif a[i] == "--colpo-ms":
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
    elenco = [(v, os.path.join(cartella, "%s-%s.wav" % (pre, v))) for v in varianti]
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
    # via 'nulla': soglie ASSOLUTE, indipendenti da CORR_MIN/MARGINE_CORR (che allargano solo le vie con l'elaborazione del
    # browser): un HAL che peggiora tutte le vie allo stesso modo non deve passare
    if rif["corr_sc"] < NULLA_CORR_MIN:
        motivi_tutto.append("via 'nulla': correlazione %.2f sotto %.2f" % (rif["corr_sc"], NULLA_CORR_MIN))
    if rif["perdite_sc"] > NULLA_PERDITE_MAX:
        motivi_tutto.append("via 'nulla': perdite %.1f%% (massimo %.0f%%)" % (rif["perdite_sc"], NULLA_PERDITE_MAX))
    for nome in ("tutto", "aec", "ns", "agc"):
        r = ris.get(nome)
        if not r or not r.get("extra"):
            if nome == "tutto":
                motivi_tutto.append("via 'tutto' mancante")
            continue
        e, er = r["extra"], rif["extra"]
        m = []
        if r["corr_sc"] < CORR_MIN:
            m.append("correlazione %.2f sotto %.2f" % (r["corr_sc"], CORR_MIN))
        if r["perdite_sc"] > 3.0:
            m.append("perdite %.1f%% (massimo 3%%)" % r["perdite_sc"])
        if r["corr_sc"] < rif["corr_sc"] - MARGINE_CORR:
            m.append("corr %.2f contro %.2f di 'nulla'" % (r["corr_sc"], rif["corr_sc"]))
        if r["cali_sc"] > rif["cali_sc"] + 3:
            m.append("%d cali contro %d" % (r["cali_sc"], rif["cali_sc"]))
        if e["fondo_db"] > er["fondo_db"] + 6:  # solo informativo: non entra nel verdetto
            print("via %s: fondo abbassato di %.1f dB rispetto a 'nulla' (informativo, comportamento normale della riduzione del rumore)" % (nome, e["fondo_db"] - er["fondo_db"]))
        if e["guad_std_db"] > er["guad_std_db"] + GUAD_MARGINE_DB:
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


# ---------------------------------------------------------------- modo senza originale
BASI_SO = ["nulla", "tutto", "aec", "ns", "agc", "ovr"]
PRELIEVI_SO = ("-sp", "-ctx", "-sp-carico", "-ctx-carico")   # binario M8
VARIANTI_SO = ["nulla", "tutto", "aec", "ns", "agc", "ovr", "ovr-rec"] + [
    b + u + s for u in ("-sil", "-bas", "-vis") + PRELIEVI_SO for b in BASI_SO for s in (("", "-rec") if b == "ovr" else ("",))]


def percentile(v, p):
    o = sorted(v)
    return o[min(len(o) - 1, int(len(o) * p))]


def zeri_digitali(c, freq, min_ms=1.0):
    """Corse di campioni esattamente zero lunghe almeno min_ms: [(inizio_ms, durata_ms)]."""
    minimo = max(2, int(freq * min_ms / 1000))
    corse, i, n = [], 0, len(c)
    while i < n:
        if c[i] == 0:
            j = i
            while j < n and c[j] == 0:
                j += 1
            if j - i >= minimo:
                corse.append((i * 1000.0 / freq, (j - i) * 1000.0 / freq))
            i = j
        else:
            i += 1
    return corse


def copie_a(c, lag, finestra=512, passo=256, rms_min=30.0, soglia=0.995):
    """Rilevatore di copie (come copie-ovr.py, ma a finestre scorrevoli): quota delle finestre con audio uguale a quello di lag
    campioni prima. Ritorna None senza numpy o con audio troppo corto, altrimenti un dizionario:
    pct (copie / finestre valide), valide, corse (numero di corse di finestre consecutive uguali), corsa (lunghezza mediana, campioni),
    periodo (campioni, mediana della distanza fra gli inizi di corse successive; None con meno di 3 corse)."""
    try:
        import numpy as np
    except ImportError:
        return None
    x = np.asarray(c, dtype=np.float64)
    if len(x) < lag + 8 * finestra:
        return None
    a, b, d = x[lag:] * x[:-lag], x[lag:] ** 2, x[:-lag] ** 2
    ca, cb, cd = (np.concatenate(([0.0], np.cumsum(v))) for v in (a, b, d))
    j = np.arange(0, len(a) - finestra + 1, passo)
    num, e1, e2 = ca[j + finestra] - ca[j], cb[j + finestra] - cb[j], cd[j + finestra] - cd[j]
    valida = (e1 >= rms_min ** 2 * finestra) & (e2 >= rms_min ** 2 * finestra)
    r = num / np.sqrt(np.maximum(e1 * e2, 1e-9))
    copia = valida & (r > soglia)
    n_val = int(valida.sum())
    # corse di finestre consecutive: inizio in campioni (posizione della finestra, non della sua origine)
    inizi, lung, i = [], [], 0
    while i < len(copia):
        if copia[i]:
            k = i
            while k < len(copia) and copia[k]:
                k += 1
            inizi.append(int(j[i]) + lag)
            lung.append((k - i) * passo + (finestra - passo))
            i = k
        else:
            i += 1
    periodo = None
    if len(inizi) >= 3:
        dist = sorted(q - p for p, q in zip(inizi, inizi[1:]))
        periodo = dist[len(dist) // 2]
    return {"pct": 100.0 * int(copia.sum()) / max(1, n_val), "valide": n_val, "corse": len(inizi),
            "corsa": None if not lung else sorted(lung)[len(lung) // 2], "periodo": periodo}


def trova_cali(env, soglia):
    """Cali: corse di 1-12 finestre (10-120 ms) sotto il 12% del livello di contorno, con voce vera (sopra 1,5 volte la
    soglia) nelle 3 finestre prima e nelle 3 dopo. Ritorna [(finestra_inizio, finestre)]."""
    cali, n, i = [], len(env), 3
    while i < n - 3:
        prima = sum(env[i - 3:i]) / 3
        if prima >= 1.5 * soglia and env[i] < 0.12 * prima:
            j = i
            while j < n and j - i <= 12 and env[j] < 0.12 * prima:
                j += 1
            if 0 < j - i <= 12 and j + 3 <= n:
                dopo = sum(env[j:j + 3]) / 3
                if dopo >= 1.5 * soglia and env[i] < 0.12 * min(prima, dopo):
                    cali.append((i, j - i))
                    i = j + 3
                    continue
        i += 1
    return cali


def misura_so(c, freq, meta):
    env = inviluppo(c, freq)
    if len(env) < 50:
        return None
    p95, p10 = percentile(env, 0.95), percentile(env, 0.10)
    soglia = max(0.12 * p95, 3 * p10, 1.0)
    voce = [e for e in env if e > soglia]
    primo = next((k for k in range(len(env) - 2) if min(env[k:k + 3]) > soglia), None)
    zeri = zeri_digitali(c, freq)
    cali = trova_cali(env, soglia)
    r = {
        "env": env, "soglia": soglia, "cali": cali, "zeri": zeri,
        "secondi": len(c) / freq,
        "primo_s": None if primo is None else primo * FRAME_MS / 1000.0,
        "voce_s": len(voce) * FRAME_MS / 1000.0,
        "voce_db": db((sum(e * e for e in voce) / max(1, len(voce))) ** 0.5),
        "fondo_db": db(p10),
        "zero_iniziale_ms": zeri[0][1] if zeri and zeri[0][0] < 1.0 else 0.0,
        "zeri_n": len([z for z in zeri if not (z[0] < 1.0)]),
        "zeri_ms": sum(z[1] for z in zeri if not (z[0] < 1.0)),
    }
    m = meta or {}
    # livello della voce per secondo (90-esimo percentile dell'inviluppo di ogni secondo, dB) e attenuazione nel tempo
    sec = 1000 // FRAME_MS
    livelli = [db(percentile(env[i:i + sec], 0.90)) for i in range(0, len(env) - sec + 1, sec)]
    r["livelli"] = livelli
    r["att3"] = r["deriva"] = None
    if len(livelli) >= 8:
        # l'ultimo secondo non conta: la registrazione finisce spesso con la voce che si ferma
        # (mediane, non medie: una pausa di un secondo nel parlato non deve sembrare un'attenuazione)
        liv = livelli[:-1]
        mediana = lambda v: sorted(v)[len(v) // 2]
        r["att3"] = mediana(liv[:3]) - mediana(liv[3:])
        t = len(liv) // 3
        r["deriva"] = mediana(liv[-t:]) - mediana(liv[:t])
    r["arrivo_s"] = None
    if r["primo_s"] is not None and m.get("primoBloccoMs") is not None:
        r["arrivo_s"] = r["primo_s"] + m["primoBloccoMs"] / 1000.0
    r["rapporto"] = (len(c) / freq / m["muroSecondi"]) if m.get("muroSecondi") else None
    so = m.get("saltiOrario") or {}
    r["salti_n"], r["salti_ms"] = so.get("n"), so.get("ms")
    r["primo_blocco_ms"] = m.get("primoBloccoMs")
    r["blocchi"] = m.get("blocchi")
    r["freq"] = freq
    r["prel"] = m.get("prelievo")
    # firma dell'mp3 di Online Voice Recorder (binario M8): copie a +4096 campioni e, di controllo, a +3072 e +6144
    r["copie"] = copie_a(c, 4096)
    r["copie_ctl"] = [copie_a(c, 3072), copie_a(c, 6144)]
    return r


def allinea(a, b, massimo=300):
    """Ritardo (finestre) di b rispetto ad a con la migliore correlazione degli inviluppi (log) e la correlazione:
    a[i] corrisponde a b[i + lag]."""
    la = [math.log(max(x, 1.0)) for x in a]
    lb = [math.log(max(x, 1.0)) for x in b]
    migliore = (0, -1.0)
    # dai ritardi piccoli ai grandi, e si cambia solo per un miglioramento chiaro (voce periodica = piu' picchi quasi uguali)
    for lag in sorted(range(-massimo, massimo + 1, 2), key=abs):
        i0, i1 = max(0, -lag), min(len(la), len(lb) - lag)
        if i1 - i0 < 200:
            continue
        r = pearson(la[i0:i1:2], lb[i0 + lag:i1 + lag:2])
        if r > migliore[1] + 0.01:
            migliore = (lag, r)
    # affinamento a passo 1
    lag0 = migliore[0]
    for lag in range(lag0 - 1, lag0 + 2):
        i0, i1 = max(0, -lag), min(len(la), len(lb) - lag)
        if i1 - i0 < 200:
            continue
        r = pearson(la[i0:i1], lb[i0 + lag:i1 + lag])
        if r > migliore[1]:
            migliore = (lag, r)
    return migliore


def cali_propri(rif, r, lag):
    """Cali di r (inviluppo env) dove il riferimento ha voce vera: [(finestra, finestre)]."""
    e_ref = rif["env"]
    soglia = rif["soglia"]
    propri = []
    for (i, n) in r["cali"]:
        j = i + lag
        if j < 3 or j + n + 3 > len(e_ref):
            continue
        livello = sum(e_ref[j - 3:j]) / 3
        if livello >= 1.5 * soglia and sum(e_ref[j:j + n]) / n >= 0.3 * livello:
            propri.append((i, n))
    return propri


def carica_so(cartella, pre, variante):
    """(campioni, freq, meta) o None. Per ovr-rec decodifica il file del MediaRecorder con ffmpeg."""
    meta = None
    if variante.endswith("-rec"):
        import glob
        import tempfile
        trovati = [f for f in glob.glob(os.path.join(cartella, pre + "-" + variante + ".*"))]
        if not trovati:
            return None
        tmp = os.path.join(tempfile.mkdtemp(prefix="confronta-"), "dec.wav")
        rr = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", trovati[0], "-ac", "1", "-ar", "48000", "-c:a", "pcm_s16le", tmp],
                            capture_output=True, text=True)
        if rr.returncode != 0 or not os.path.isfile(tmp):
            print("%-8s (ffmpeg non decodifica %s: %s)" % (variante, os.path.basename(trovati[0]), rr.stderr.strip()[-100:]))
            return None
        c, f = leggi_wav(tmp)
        os.remove(tmp)
        os.rmdir(os.path.dirname(tmp))
        return c, f, None
    wav = os.path.join(cartella, "%s-%s.wav" % (pre, variante))
    if not os.path.isfile(wav) or os.path.getsize(wav) < 1000:
        return None
    try:
        import json
        meta = json.load(open(os.path.join(cartella, "%s-%s.json" % (pre, variante))))
    except (OSError, ValueError):
        meta = None
    c, f = leggi_wav(wav)
    return c, f, meta


def descrivi_copie(r):
    c = r["copie"]
    ctl = ["-" if x is None else "%.1f%%" % x["pct"] for x in r["copie_ctl"]]
    per = "-" if c["periodo"] is None else "%d campioni (%.0f ms)" % (c["periodo"], c["periodo"] * 1000.0 / r["freq"])
    lun = "-" if c["corsa"] is None else "%.0f ms" % (c["corsa"] * 1000.0 / r["freq"])
    return "copie a +4096: %.1f%% di %d finestre valide, %d corse (lunghezza mediana %s), periodo %s; controllo a +3072 %s, a +6144 %s" % (
        c["pct"], c["valide"], c["corse"], lun, per, ctl[0], ctl[1])


def descrivi_prelievo(r):
    p = r["prel"]
    f = lambda x, fmt="%s": "-" if x is None else fmt % x
    it, fp = p.get("intervalliMs") or {}, p.get("filoPrincipale") or {}
    righe = [
        "prelievo %s%s a %s Hz (traccia %s Hz), baseLatency %s s, outputLatency %s s (inizio) %s s (fine)" % (
            p.get("tipo"), " con carico %sx%s ms" % (p["carico"]["ms"], p["carico"]["ogni"]) if p.get("carico") else "", f(p.get("freq")),
            f(p.get("freqTraccia")), f(p.get("latenzaBase"), "%.4f"), f(p.get("latenzaUscitaInizio"), "%.4f"), f(p.get("latenzaUscitaFine"), "%.4f")),
        "orologio AudioContext / orologio vero: %s (pendenza ai minimi quadrati %s; letto alla fine %s)" % (
            f(p.get("orologioCtxSuReale"), "%.5f"), f(p.get("pendenzaOrologio"), "%.5f"), f(p.get("orologioCtxSuRealeFinale"), "%.5f")),
        "campioni ricevuti %s, attesi %s sull'orologio vero (rapporto %s) e %s su quello di AudioContext (rapporto %s)" % (
            f(p.get("campioniRicevuti")), f(p.get("campioniAttesiReale")), f(p.get("ricevutiSuAttesiReale"), "%.4f"),
            f(p.get("campioniAttesiCtx")), f(p.get("ricevutiSuAttesiCtx"), "%.4f")),
        "callback %s (%s al secondo, blocco %s campioni = %s ms): intervallo mediano %s, p95 %s, max %s ms; %s ravvicinate (< meta' blocco), %s in ritardo (> 1,5 blocchi)" % (
            f(p.get("callback")), f(p.get("callbackAlSecondo")), f(p.get("blocco")), f(p.get("intervalliNominaleMs")),
            f(it.get("mediana")), f(it.get("p95")), f(it.get("max")), f(p.get("raffiche")), f(p.get("intervalliLunghi"))),
        "filo principale (sonda a 20 ms): ritardo mediano %s, p95 %s, max %s ms; %s ritardi oltre 50 ms, %s oltre 100 ms" % (
            f(fp.get("mediana")), f(fp.get("p95")), f(fp.get("max")), f(fp.get("oltre50")), f(fp.get("oltre100"))),
    ]
    return righe


def lettura_m8(ris):
    """Righe di SINTESI del binario M8 per le varianti con prelievo come i siti. La lettura sui due sospetti e' una DEDUZIONE dai numeri,
    non una misura diretta: dice quale spiegazione i numeri sostengono, o che la firma non compare."""
    nuove = {v: r for v, r in ris.items() if r["prel"] is not None}
    righe = []
    sempre = [(v, r) for v, r in ris.items() if r["prel"] is None and not v.endswith("-rec") and r["copie"] is not None]
    if sempre:
        righe.append("COPIE A +4096 nelle varianti di sempre (%s): massimo %.2f%% (firma assente se vicino a 0)" % (
            ", ".join(v for v, _ in sempre), max(r["copie"]["pct"] for _, r in sempre)))
    if not nuove:
        return righe
    presenti = []
    for v, r in nuove.items():
        p = r["prel"]
        c = r["copie"]
        fp = p.get("filoPrincipale") or {}
        righe.append("PRELIEVO %s: orologio AudioContext/reale %s (ricevuti/attesi %s sull'orologio vero, %s su quello di AudioContext); campioni %s/%s; "
                     "copie a +4096 %s (periodo %s); zeri iniziali %.0f ms; buchi %d (zeri interni %d); ritardo del filo principale p95 %s ms, max %s ms" % (
                         v, "-" if p.get("orologioCtxSuReale") is None else "%.5f" % p["orologioCtxSuReale"],
                         "-" if p.get("ricevutiSuAttesiReale") is None else "%.4f" % p["ricevutiSuAttesiReale"],
                         "-" if p.get("ricevutiSuAttesiCtx") is None else "%.4f" % p["ricevutiSuAttesiCtx"],
                         p.get("campioniRicevuti"), p.get("campioniAttesiReale"),
                         "non misurabili" if c is None else "%.1f%%" % c["pct"],
                         "-" if c is None or c["periodo"] is None else "%d campioni" % c["periodo"],
                         r["zero_iniziale_ms"], len(r["cali"]), r["zeri_n"], fp.get("p95", "-"), fp.get("max", "-")))
        if c is not None and c["pct"] >= 5.0 and c["corse"] >= 3:
            presenti.append(v)
    # orologio del contesto contro quello vero (misurato): sotto 1 il contesto "legge" meno in fretta di quanto il microfono riempie
    # (l'ingresso eccede: campioni persi, non duplicati), sopra 1 legge piu' in fretta (nel buffer manca audio nuovo: letture ripetute,
    # cioe' copie); la direzione e' una deduzione dal meccanismo, il rapporto e' misurato
    diversi = [(v, r["prel"].get("orologioCtxSuReale")) for v, r in nuove.items()
               if r["prel"].get("orologioCtxSuReale") is not None and abs(r["prel"]["orologioCtxSuReale"] - 1.0) > 0.005]
    if diversi:
        rapporti = [x for _, x in diversi]
        righe.append("OROLOGI (misurato): AudioContext diverso dall'orologio vero oltre lo 0,5%% in %d varianti su %d, rapporto da %.3f a %.3f; "
                     "ricevuti/attesi sull'orologio di AudioContext da %.3f a %.3f (i campioni seguono l'orologio del contesto, non quello vero)" % (
                         len(diversi), len(nuove), min(rapporti), max(rapporti),
                         min(r["prel"].get("ricevutiSuAttesiCtx") or 0 for r in nuove.values()),
                         max(r["prel"].get("ricevutiSuAttesiCtx") or 0 for r in nuove.values())))
        if max(rapporti) < 1.0:
            righe.append("OROLOGI (dedotto): contesto PIU' LENTO del vero (ingresso in eccesso): il difetto atteso e' la perdita di campioni, non le copie; "
                         "le copie a +4096 (lettura piu' rapida del riempimento) richiederebbero un rapporto sopra 1")
    if not presenti:
        righe.append("LETTURA (dedotta): firma di Online Voice Recorder ASSENTE in tutte le varianti con prelievo come i siti (copie a +4096 sotto il 5%): "
                     "in questa prova la firma (copie a +4096) non si riproduce, ne' con ScriptProcessor ne' con AudioWorklet, ne' con il carico sul filo principale"
                     + ("; i sospetti restano aperti: l'orologio di AudioContext e' diverso dal vero (vedi OROLOGI) ma nel verso che perde campioni" if diversi else ""))
        return righe
    ritardo = [v for v in presenti if ((nuove[v]["prel"].get("filoPrincipale") or {}).get("oltre100") or 0) > 0
               or (nuove[v]["prel"].get("intervalliLunghi") or 0) > 0]
    clock = [v for v in presenti if v in dict(diversi)]
    coppie = []
    for v in presenti:
        if v.endswith("-carico") and v[:-7] in nuove and nuove[v[:-7]]["copie"] is not None:
            coppie.append("%s %.1f%% contro %s %.1f%%" % (v, nuove[v]["copie"]["pct"], v[:-7], nuove[v[:-7]]["copie"]["pct"]))
    righe.append("LETTURA (dedotta): firma PRESENTE in %s. Orologio di AudioContext diverso dal vero oltre lo 0,5%% in: %s. "
                 "Filo principale in ritardo (callback in ritardo di oltre 1,5 blocchi o sonda oltre 100 ms) in: %s. Con e senza carico: %s" % (
                     ", ".join(presenti), ", ".join(clock) or "nessuna", ", ".join(ritardo) or "nessuna", "; ".join(coppie) or "n/d"))
    return righe


def main_senza_originale(a):
    modo = "seq"
    pos, i = [], 0
    while i < len(a):
        if a[i] == "--modo":
            modo = a[i + 1]; i += 2
        else:
            pos.append(a[i]); i += 1
    if len(pos) != 2:
        sys.exit("uso: confronta.py --senza-originale <cartella> <prefisso> [--modo par|seq]")
    cartella, pre = pos
    ris = {}
    print("%-12s %6s %7s %6s %7s %6s %7s %7s %-9s %s" % ("via", "durata", "primo_s", "voce_s", "voce/fondo", "cali", "zeri", "salti", "aud/orol", "blocchi"))
    for v in VARIANTI_SO:
        d = carica_so(cartella, pre, v)
        if d is None:
            if v in ("nulla", "tutto", "aec", "ns", "agc"):
                print("%-12s (manca il file %s-%s.wav)" % (v, pre, v))
            continue
        r = misura_so(d[0], d[1], d[2])
        if r is None:
            print("%-12s (audio troppo corto: %d campioni)" % (v, len(d[0])))
            continue
        ris[v] = r
        bl = r["blocchi"] or {}
        bl_txt = ",".join("%sx%s" % (k, n) for k, n in sorted(bl.items(), key=lambda kv: -kv[1])[:3]) or "-"
        print("%-12s %6.1f %7s %6.1f %10.1f %6d %3d/%3.0fms %4s/%4sms %-9s %s" % (
            v, r["secondi"], "-" if r["primo_s"] is None else "%.2f" % r["primo_s"], r["voce_s"], r["voce_db"] - r["fondo_db"], len(r["cali"]),
            r["zeri_n"], r["zeri_ms"], "-" if r["salti_n"] is None else r["salti_n"], "-" if r["salti_ms"] is None else r["salti_ms"],
            "-" if r["rapporto"] is None else "%.3f" % r["rapporto"], bl_txt))
        print("RIGA2|%s|%.1f|%s|%.1f|%d|%d|%.0f|%s|%s|%s|%.1f|%s|%s|%s" % (
            v, r["secondi"], "-" if r["primo_s"] is None else "%.2f" % r["primo_s"], r["voce_s"], len(r["cali"]), r["zeri_n"], r["zeri_ms"],
            "-" if r["salti_n"] is None else r["salti_n"], "-" if r["salti_ms"] is None else r["salti_ms"],
            "-" if r["primo_blocco_ms"] is None else r["primo_blocco_ms"], r["voce_db"] - r["fondo_db"],
            "-" if r["arrivo_s"] is None else "%.2f" % r["arrivo_s"], "-" if r["att3"] is None else "%.1f" % r["att3"],
            "-" if r["deriva"] is None else "%.1f" % r["deriva"]))
        print("         %s: voce a %s s dall'avvio; attenuazione primi 3 s %s dB, deriva %s dB; livello voce per secondo (dB): %s" % (
            v, "-" if r["arrivo_s"] is None else "%.2f" % r["arrivo_s"], "-" if r["att3"] is None else "%+.1f" % r["att3"],
            "-" if r["deriva"] is None else "%+.1f" % r["deriva"], " ".join("%.0f" % x for x in r["livelli"][:40])))
        if r["zero_iniziale_ms"] > 5:
            print("         %s: %.0f ms di zeri digitali all'inizio (silenzio inserito prima dei primi dati)" % (v, r["zero_iniziale_ms"]))
        nuova = r["prel"] is not None
        if r["copie"] is not None and (nuova or r["copie"]["pct"] >= 1.0):
            print("         %s: %s" % (v, descrivi_copie(r)))
        if nuova:
            for riga in descrivi_prelievo(r):
                print("         %s: %s" % (v, riga))
        if r["cali"]:
            print("         %s: primi cali a (s): %s" % (v, " ".join("%.2f" % (i * FRAME_MS / 1000.0) for i, _ in r["cali"][:12])))
    rif = ris.get("nulla")
    if not rif:
        print("VERDETTO: NO (manca la registrazione 'nulla' di riferimento o e' troppo corta)")
        return
    # allineamento (solo registrazioni insieme) e cali propri
    propri = {}
    if modo == "par":
        for v, r in ris.items():
            if v == "nulla" or v.endswith("-rec"):
                continue
            lag, corr = allinea(rif["env"], r["env"])
            if corr < 0.5:
                print("%-12s non si allinea a 'nulla' (correlazione %.2f): cali propri non valutabili" % (v, corr))
                continue
            propri[v] = cali_propri(rif, r, -lag)  # r[i] corrisponde a nulla[i - lag]
            print("%-12s allineata a 'nulla' (ritardo %+d ms, correlazione %.2f): %d cali di cui %d propri (dove 'nulla' ha voce)" % (
                v, lag * FRAME_MS, corr, len(r["cali"]), len(propri[v])))
        for v in list(ris):
            if v.endswith("-rec") and v[:-4] in ris:
                lag, corr = allinea(ris[v[:-4]]["env"], ris[v]["env"])
                propri[v] = cali_propri(ris[v[:-4]], ris[v], -lag) if corr >= 0.5 else None
                if propri[v] is not None:
                    print("%-12s rispetto a '%s' (stessa traccia, prima della codifica): %d cali propri (ritardo %+d ms, corr %.2f)" % (v, v[:-4], len(propri[v]), lag * FRAME_MS, corr))
    # sintesi
    righe = []
    comuni = []
    if rif["zeri_n"] > 0:
        comuni.append("%d tratti di zeri digitali (%.0f ms) gia' in 'nulla'" % (rif["zeri_n"], rif["zeri_ms"]))
    if rif["salti_n"]:
        comuni.append("%d salti dell'orario di cattura (%d ms) in 'nulla'" % (rif["salti_n"], rif["salti_ms"]))
    if rif["rapporto"] is not None and rif["rapporto"] < 0.97:
        comuni.append("in 'nulla' l'audio e' solo il %.0f%% dell'orologio (campioni mancanti)" % (100 * rif["rapporto"]))
    if rif["zero_iniziale_ms"] > 100:
        comuni.append("%.0f ms di zeri all'inizio di 'nulla'" % rif["zero_iniziale_ms"])
    if rif["primo_s"] is not None and rif["primo_s"] > 2.0:
        comuni.append("il primo parlato in 'nulla' arriva a %.1f s (vuoto iniziale, o voce partita tardi)" % rif["primo_s"])
    nascono = []
    for v, r in ris.items():
        if v == "nulla":
            continue
        if v in propri and propri[v] is not None:
            peggio = len(propri[v]) >= 3
        else:
            peggio = len(r["cali"]) > len(rif["cali"]) + 3
        extra = []
        if r["salti_n"] and r["salti_n"] > (rif["salti_n"] or 0) + 2:
            extra.append("salti dell'orario %d" % r["salti_n"])
        if r["zeri_n"] > rif["zeri_n"] + 2:
            extra.append("zeri digitali %d" % r["zeri_n"])
        if peggio or extra:
            nascono.append(v + (" (" + ", ".join(extra) + ")" if extra else ""))
    cali_nulla = len(rif["cali"])
    per10 = cali_nulla * 10.0 / max(1.0, rif["voce_s"])
    righe.append("'nulla' (nessun trattamento): %d cali in %.0f s di voce (%.1f ogni 10 s), %d tratti di zeri digitali, %s salti dell'orario" % (
        cali_nulla, rif["voce_s"], per10, rif["zeri_n"], "?" if rif["salti_n"] is None else rif["salti_n"]))
    if comuni:
        righe.append("PRIMA DI OGNI TRATTAMENTO: " + "; ".join(comuni))
    if nascono:
        righe.append("CALI IN PIU' RISPETTO A 'nulla' IN: " + ", ".join(nascono))
    elif len(ris) > 1:
        righe.append("nessuna variante con cali in piu' di 'nulla'" + (": se la voce si sente a pezzi, il difetto e' gia' in 'nulla' (HAL, AAudio o microfono)" if per10 >= 1 or comuni else ""))
    for v in ris:
        if v.endswith("-rec") and v[:-4] in ris:
            d = len(ris[v]["cali"]) - len(ris[v[:-4]]["cali"])
            righe.append("MediaRecorder (webm/opus) contro i campioni grezzi della stessa traccia (%s): %+d cali" % (v[:-4], d))
    # binario M7: variante con uscita audio aperta contro la sua base senza uscita
    for v, r in ris.items():
        for suf in ("-sil", "-bas", "-vis"):
            if not (v.endswith(suf) and v[:-4] in ris):
                continue
            b = ris[v[:-4]]
            difetti = []
            if len(r["cali"]) > len(b["cali"]) + 3:
                difetti.append("cali in piu'")
            if r["arrivo_s"] is not None and b["arrivo_s"] is not None and r["arrivo_s"] > b["arrivo_s"] + 1.0:
                difetti.append("voce in ritardo di %.1f s" % (r["arrivo_s"] - b["arrivo_s"]))
            if r["voce_db"] < b["voce_db"] - 6:
                difetti.append("voce attenuata di %.1f dB" % (b["voce_db"] - r["voce_db"]))
            if r["att3"] is not None and b["att3"] is not None and r["att3"] < b["att3"] - 6:
                difetti.append("attenuazione iniziale")
            f = lambda x, fmt: "-" if x is None else fmt % x
            righe.append("USCITA APERTA (%s%s) contro %s: cali %d contro %d; voce a %s s contro %s s; livello voce %+.1f dB; attenuazione primi 3 s %s contro %s dB; deriva %s contro %s dB (%s)" % (
                v[:-4], {"-sil": "", "-bas": " con suono basso", "-vis": " con visualizzatore"}[suf], v[:-4], len(r["cali"]), len(b["cali"]),
                f(r["arrivo_s"], "%.2f"), f(b["arrivo_s"], "%.2f"), r["voce_db"] - b["voce_db"],
                f(r["att3"], "%+.1f"), f(b["att3"], "%+.1f"), f(r["deriva"], "%+.1f"), f(b["deriva"], "%+.1f"),
                "DIFETTO: " + ", ".join(difetti) if difetti else "nessun difetto evidente"))
    righe.extend(lettura_m8(ris))   # binario M8
    for rg in righe:
        print("SINTESI: " + rg)
    print("VERDETTO: SI")


if len(sys.argv) > 1 and sys.argv[1] == "--senza-originale":
    main_senza_originale(sys.argv[2:])
else:
    main()
