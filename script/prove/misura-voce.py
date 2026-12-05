#!/usr/bin/env python3
# Misura quanto una registrazione di parlato segue l'originale (binario M4, prova-microfono-voce.sh).
#
# uso: misura-voce.py <originale.raw> <registrazione.raw> [--corr-min X] [--cali-max N] [--perdite-max P]
#   originale.raw      PCM 16 bit little endian, stereo, 44100 Hz (il file che QEMU riproduce a ripetizione
#                      nell'ingresso della scheda HDA virtuale; la registrazione parte da un punto qualsiasi)
#   registrazione.raw  PCM 16 bit little endian, mono, 48000 Hz (come la scrive ProvaMicrofono); oppure un .wav
#                      PCM 16 bit a 48000 Hz (tinycap; si misura il canale 0)
#
# Metodo: inviluppo (RMS a finestre di 10 ms) dei due segnali; la registrazione si allinea all'originale
# (che si ripete) cercando il ritardo con la correlazione massima; poi si cerca dove la registrazione e'
# molto piu' bassa di quanto l'originale prevede. Per ogni finestra con parlato nell'originale (inviluppo
# sopra il 15% del 95-esimo percentile) la registrazione e' "persa" se il suo inviluppo e' sotto il 20% di
# quello atteso (guadagno medio gia' compensato; atteso = il minimo fra la finestra e le due vicine, per non
# contare gli spostamenti di un'unita'). Un "calo" e' una sequenza di finestre perse consecutive (almeno 1,
# cioe' 10 ms: il guasto riferito dall'utente sono cali brevi e irregolari dentro la voce).
# Stampa righe "chiave: valore"; l'ultima e' "ESITO: SI" oppure "ESITO: NO (motivo)".
# Soglie predefinite: corr >= 0.80, cali <= 3, perdite <= 3% del parlato.
import array
import math
import sys

FRAME_MS = 10


def leggi(percorso, canali, freq):
    """Ritorna (campioni del canale 0, frequenza)."""
    dati = open(percorso, "rb").read()
    if percorso.endswith(".wav"):  # WAV PCM 16 bit (tinycap): canali, frequenza e dati dall'intestazione
        canali, freq, dati = leggi_wav(dati)
    dati = dati[: len(dati) // (2 * canali) * (2 * canali)]
    c = array.array("h")
    c.frombytes(dati)
    if sys.byteorder != "little":
        c.byteswap()
    return c[0::canali], freq


def leggi_wav(d):
    pos = 12
    ch = rate = 0
    while pos + 8 <= len(d):
        tag, n = d[pos:pos + 4], int.from_bytes(d[pos + 4:pos + 8], "little")
        if tag == b"fmt ":
            ch = int.from_bytes(d[pos + 10:pos + 12], "little")
            rate = int.from_bytes(d[pos + 12:pos + 16], "little")
        elif tag == b"data":
            return ch or 1, rate, d[pos + 8:pos + 8 + n]
        pos += 8 + n + (n & 1)
    sys.exit("WAV senza fmt o senza dati")


def inviluppo(c, freq):
    n = freq * FRAME_MS // 1000
    out = []
    for i in range(0, len(c) - n + 1, n):
        f = c[i:i + n]
        out.append((sum(x * x for x in f) / n) ** 0.5)
    return out


def pearson(a, b):
    n = len(a)
    ma, mb = sum(a) / n, sum(b) / n
    num = sum((x - ma) * (y - mb) for x, y in zip(a, b))
    da = sum((x - ma) ** 2 for x in a)
    db = sum((y - mb) ** 2 for y in b)
    if da <= 0 or db <= 0:
        return 0.0
    return num / math.sqrt(da * db)


def main():
    args = sys.argv[1:]
    soglie = {"--corr-min": 0.80, "--cali-max": 3, "--perdite-max": 3.0}
    pos = []
    i = 0
    while i < len(args):
        if args[i] in soglie:
            soglie[args[i]] = float(args[i + 1])
            i += 2
        else:
            pos.append(args[i])
            i += 1
    if len(pos) != 2:
        sys.exit("uso: misura-voce.py <originale.raw> <registrazione.raw> [--corr-min X] [--cali-max N] [--perdite-max P]")
    c, f = leggi(pos[0], 2, 44100)
    orig = inviluppo(c, f)
    c, f = leggi(pos[1], 1, 48000)
    rec = inviluppo(c, f)
    N, M = len(orig), len(rec)
    print("originale: %.2f s; registrazione: %.2f s" % (N * FRAME_MS / 1000, M * FRAME_MS / 1000))
    if M < 100 or N < 100:
        print("ESITO: NO (registrazione o originale troppo corti)")
        return
    # ignora il primo mezzo secondo della registrazione (avvio del flusso)
    ini = min(50, M // 10)
    r = rec[ini:]
    best = (-2.0, 0)
    for lag in range(N):
        o = [orig[(lag + ini + j) % N] for j in range(len(r))]
        c = pearson(r, o)
        if c > best[0]:
            best = (c, lag)
    corr, lag = best
    o = [orig[(lag + j) % N] for j in range(M)]
    num = sum(x * y for x, y in zip(rec[ini:], o[ini:]))
    den = sum(y * y for y in o[ini:])
    g = num / den if den else 0.0
    ordinati = sorted(orig)
    p95 = ordinati[int(len(ordinati) * 0.95)]
    soglia_parlato = 0.15 * p95
    parlato = persi = 0
    cali = []
    corsa = 0
    for j in range(ini + 1, M - 1):
        atteso = g * min(o[j - 1], o[j], o[j + 1])
        if o[j] > soglia_parlato and min(o[j - 1], o[j + 1]) > soglia_parlato:
            parlato += 1
            if rec[j] < 0.2 * atteso:
                persi += 1
                corsa += 1
                continue
        if corsa:
            cali.append((j - corsa, corsa))
            corsa = 0
    if corsa:
        cali.append((M - 1 - corsa, corsa))
    perdite = 100.0 * persi / max(1, parlato)
    print("ritardo di allineamento: %d ms; guadagno medio: %.2f" % (lag * FRAME_MS, g))
    print("correlazione degli inviluppi: %.3f" % corr)
    print("finestre di parlato (10 ms): %d; perse: %d (%.1f%%)" % (parlato, persi, perdite))
    print("cali (sequenze di finestre perse): %d; durata ms: %s; istanti s: %s" % (
        len(cali), [n * FRAME_MS for _, n in cali][:30], ["%.2f" % (j * FRAME_MS / 1000) for j, _ in cali][:30]))
    print("CORR: %.3f" % corr)
    print("CALI: %d" % len(cali))
    print("PERDITE: %.1f" % perdite)
    motivi = []
    if corr < soglie["--corr-min"]:
        motivi.append("correlazione %.2f sotto %.2f" % (corr, soglie["--corr-min"]))
    if len(cali) > soglie["--cali-max"]:
        motivi.append("%d cali (massimo %d)" % (len(cali), soglie["--cali-max"]))
    if perdite > soglie["--perdite-max"]:
        motivi.append("perdite %.1f%% (massimo %.1f%%)" % (perdite, soglie["--perdite-max"]))
    if parlato < 100:
        motivi.append("troppo poco parlato nell'originale allineato (%d finestre)" % parlato)
    print("ESITO: SI" if not motivi else "ESITO: NO (%s)" % "; ".join(motivi))


main()
