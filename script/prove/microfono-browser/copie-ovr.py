#!/usr/bin/env python3
# Registrazione di Online Voice Recorder (mp3 o altro): (1) regolarita' delle copie "a +4096 campioni"; (2) le copie sono INSERITE
# (togliendole l'audio torna continuo) o SOSTITUISCONO audio perso? (3) i tratti di fondo fra le parole sono copie di audio precedente?
# Derivato da log/ovr-registrazioni-2026-12-05/analisi/copie-ovr.py, reso generico (file qualunque, nessun numero di blocco fisso).
# uso: copie-ovr.py <file audio | cartella con "Record (online-voice-recorder.com).mp3"> [--ritardo N]
#   --ritardo N   campioni (a 48 kHz) da scartare all'inizio: ritardo del decodificatore (predefinito 1105 per .mp3, 0 per gli altri)
# Ultime righe: "SINTESI: ..." (leggibili da script). Serve numpy e ffmpeg.
import sys, os, subprocess, math
import numpy as np

args = sys.argv[1:]
RIT = None
if "--ritardo" in args:
    i = args.index("--ritardo")
    RIT = int(args[i + 1]); del args[i:i + 2]
if len(args) != 1:
    sys.exit("uso: copie-ovr.py <file audio | cartella> [--ritardo N]")
P = args[0]
if os.path.isdir(P):
    P = os.path.join(P, "Record (online-voice-recorder.com).mp3")
if RIT is None:
    RIT = 1105 if P.lower().endswith(".mp3") else 0
F = 48000; B = 2048
r = subprocess.run(["ffmpeg", "-v", "error", "-i", P, "-ac", "1", "-ar", str(F), "-f", "s16le", "-"], capture_output=True)
x = np.frombuffer(r.stdout, dtype="<i2").astype(np.float64)[RIT:]
n = len(x) // B
if n < 8:
    print("SINTESI: file troppo corto o non decodificabile (%d blocchi da %d campioni)" % (n, B))
    sys.exit(0)
blk = lambda k: x[k * B:(k + 1) * B]
corr = lambda a, b: float((a * b).sum() / np.sqrt((a * a).sum() * (b * b).sum() + 1e-9))
lv = lambda s: 20 * np.log10(max(np.sqrt((s ** 2).mean()), 1e-3) / 32768)
livelli = [lv(blk(k)) for k in range(n)]
copie = [k for k in range(2, n) if livelli[k] > -140 and corr(blk(k), blk(k - 2)) > 0.94]
print("file %s: %.2f s decodificati a %d Hz mono, %d blocchi da %d campioni (ritardo scartato %d)" % (os.path.basename(P), len(x) / F, F, n, B, RIT))
print("blocchi copia (r>0,94 con il blocco 4096 campioni prima):", copie)
dist = [b - a for a, b in zip(copie, copie[1:])]
print("distanze fra copie (in blocchi da 2048):", dist)
print("copie: indice mod 4:", [k % 4 for k in copie])
# (2) continuita': salto misurato come scarto dalla previsione lineare a cavallo della giunzione, in unita' della |diff| mediana locale
def giunzione(a_fine, b_inizio):
    # a_fine: indice dell'ultimo campione prima; b_inizio: indice del primo dopo (media su 4 campioni per togliere il preeco)
    if a_fine < 200 or b_inizio + 200 > len(x):
        return float("nan")
    pa = x[a_fine - 3:a_fine + 1].mean(); pb = x[b_inizio:b_inizio + 4].mean()
    loc = np.median(np.abs(np.diff(x[a_fine - 200:a_fine]))) + np.median(np.abs(np.diff(x[b_inizio:b_inizio + 200]))) + 2
    return abs(pb - pa) / loc
reale_in, reale_out, tolta = [], [], []
for k in copie:
    if k + 1 >= n or (k - 1) in copie or (k + 1) in copie: continue
    if livelli[k - 1] < -40 or livelli[k + 1] < -40: continue
    reale_in.append(giunzione(k * B - 1, k * B)); reale_out.append(giunzione((k + 1) * B - 1, (k + 1) * B)); tolta.append(giunzione(k * B - 1, (k + 1) * B))
def med(v):
    v = [a for a in v if a == a]
    return float(np.median(v)) if v else float("nan")
# riferimento: giunzioni interne ai blocchi (nessun bordo)
rif = [giunzione(k * B + 1000, k * B + 1001) for k in range(n) if livelli[k] > -40]
print(f"salto alle giunzioni (in |diff| mediane locali), copie singole in voce n={len(tolta)}: entrata nella copia {med(reale_in):.1f}, uscita dalla copia {med(reale_out):.1f}, "
      f"togliendo la copia (fine del blocco prima -> inizio del blocco dopo) {med(tolta):.1f}; riferimento dentro i blocchi {med(rif):.1f}")
print("  togliendo la copia, valori:", " ".join(f"{v:.1f}" for v in tolta))
# (3) i blocchi di fondo dopo l'inizio della voce: sono copie di audio molto precedente? (al massimo 150 blocchi: la ricerca costa)
voce = [k for k in range(n) if livelli[k] > -40]
K0 = (voce[0] + 5) if voce else n
quieti = [k for k in range(K0, n) if livelli[k] < -50 and livelli[k] > -140]
print("tratti di fondo dopo l'inizio della voce (blocchi sotto -50 dBFS dal blocco %d in poi, al massimo 150): miglior somiglianza con audio precedente (tutto il file)" % K0)
for k in quieti[:150]:
    s = blk(k)
    prima = x[:k * B]
    m = 1 << int(math.ceil(math.log2(len(prima) + B)))
    c = np.fft.irfft(np.fft.rfft(prima, m) * np.conj(np.fft.rfft(s, m)), m)[:len(prima) - B + 1]
    cs = np.concatenate(([0.0], np.cumsum(prima * prima))); e = cs[B:B + len(c)] - cs[:len(c)]
    rr = c / np.sqrt(np.maximum(e, 1e-9) * (s * s).sum()); j = int(np.argmax(rr))
    print(f"  blocco {k} ({(k*B+RIT)/F:.3f}s, {livelli[k]:.1f} dBFS): r max {rr[j]:.3f} con l'audio {(k*B-j)} campioni prima ({(k*B-j)/B:.2f} blocchi)")
# tratti di fondo: elenco con durata
tr = []; k = K0
while k < n:
    if -140 < livelli[k] < -50:
        j = k
        while j < n and -140 < livelli[j] < -50: j += 1
        tr.append((k, j)); k = j
    else: k += 1
print("tratti di fondo a bordi di blocco:", ", ".join(f"{(a*B+RIT)/F:.3f}-{(b*B+RIT)/F:.3f}s ({(b-a)} blocchi = {(b-a)*B/F*1000:.0f} ms)" for a, b in tr))
# spettro del fondo nei vuoti contro il fondo iniziale e contro la voce
def sp(s):
    S = np.abs(np.fft.rfft(s * np.hanning(len(s)))) ** 2; f = np.fft.rfftfreq(len(s), 1 / F)
    return " ".join(f"{10*np.log10(S[(f>=a)&(f<b)].mean()+1e-9):.0f}" for a, b in [(0,300),(300,1000),(1000,3000),(3000,8000),(8000,16000)])
parti = []
if voce and voce[0] >= 4:
    parti.append(f"iniziale (blocchi {voce[0]-4}-{voce[0]-3}): " + sp(x[(voce[0] - 4) * B:(voce[0] - 2) * B]))
if quieti:
    parti.append(f"primo vuoto (blocchi {quieti[0]}-{quieti[0]+1}): " + sp(x[quieti[0] * B:(quieti[0] + 2) * B]))
if voce:
    kv = int(np.argmax(livelli))
    parti.append(f"voce piu' forte (blocchi {kv}-{kv+1}): " + sp(x[kv * B:(kv + 2) * B]))
print("spettro del fondo (dB; bande 0-0,3 / 0,3-1 / 1-3 / 3-8 / 8-16 kHz):", " | ".join(parti) or "n/d")
# sintesi (per chi legge lo script: una riga sola per cosa)
attivi = [k for k in range(2, n) if livelli[k] > -60]
copie_att = [k for k in copie if livelli[k] > -60]
perc = 100.0 * len(copie_att) / len(attivi) if attivi else 0.0
piu_freq = max(set(dist), key=dist.count) if dist else None
print("SINTESI: copie a +4096 campioni: %d blocchi su %d non muti (sopra -60 dBFS), %.1f%%; distanza piu' frequente fra copie %s blocchi (8192 campioni = 4 blocchi nell'mp3 di Online Voice Recorder)" % (
    len(copie_att), len(attivi), perc, piu_freq if piu_freq is not None else "n/d"))
print("SINTESI: giunzioni (|diff| mediane locali): togliendo la copia %.1f contro riferimento %.1f (copie inserite se vicino al riferimento, audio sostituito se molto sopra)" % (med(tolta), med(rif)))
