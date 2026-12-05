#!/usr/bin/env bash
# Prova fuori linea del filtro d'ingresso dell'HAL audio contro il colpo d'apertura del microfono (binario M5).
# Da lanciare sul server come nicfio, senza root. Ultima riga: "FILTRO APERTURA: SI" oppure "FILTRO APERTURA: NO (<motivo>)".
# Opzioni: --help, --stato.
#
# Il filtro e' la classe InputOpenFilter (include/core-impl/InputOpenFilter.h nella patch audio 0001): questo script ne
# ESTRAE il codice dalla patch (cosi' si prova esattamente quello che va nell'HAL), lo compila sul server (g++, host) dentro
# filtro-apertura/filtro-apertura.cpp, che legge un WAV, lo passa a blocchi nel filtro come se il dispositivo fosse stato
# aperto all'inizio del file e scrive il WAV filtrato. Poi misura:
#  - registrazioni CON il colpo all'apertura (app-hal.wav: prima apertura nel Segnalibro; debian-ambiente.wav: Debian, stesso
#    tablet): silenzio per tutta la parte satura, silenziamento fra 100 ms e 1 s, poi nessun campione saturo e nessuna
#    continua residua, e la parte oltre 1,5 s (solo rumore d'ambiente) uguale all'originale (correlazione >= 0,98 senza la deriva lenta);
#  - registrazioni SENZA colpo (diretto.wav, app-comunicazione.wav) e un tono: nulla silenziato, correlazione >= 0,99 con
#    l'originale (il passa-alto a 20 Hz non cambia in modo udibile), livello (RMS) entro il 3%;
#  - casi sintetici: segnale saturo per sempre (si deve riaprire entro 1 s: il microfono non si mangia per sempre) e colpo
#    sintetico (saturo 300 ms + coda di continua con costante di tempo 170 ms, poi un tono).
# I WAV reali sono quelli di log/scatola-nera-20261205-0924/ e log/m4/ (variabili FILTRO_BASE_SEGNALIBRO, FILTRO_DEBIAN).
# Limite: prova il filtro come funzione, non l'HAL dentro Android (quello lo provano prova-microfono.sh e compagne).
set -Eeuo pipefail
LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_FILTRO_LOG:-$LAVORO/log}
NOME=prova-filtro-apertura
STATO=$LOG/$NOME.stato
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
BASE=${FILTRO_BASE_SEGNALIBRO:-$LAVORO/log/scatola-nera-20261205-0924/avvio-0001-20261205-082106/segnalibro-1}
DEBIAN=${FILTRO_DEBIAN:-$LAVORO/log/m4/debian-ambiente.wav}
PATCH=${FILTRO_PATCH:-}
if [ -z "$PATCH" ]; then
    for c in "$AQUI/../../patch-aosp/audio" "$LAVORO/progetto/patch-aosp/audio"; do
        [ -f "$c/0001-hal-audio-ingresso-alsa-lettura-diretta.patch" ] && { PATCH=$c/0001-hal-audio-ingresso-alsa-lettura-diretta.patch; break; }
    done
fi

usage() {
    cat <<'EOS'
uso: prova-filtro-apertura.sh
     prova-filtro-apertura.sh --stato
     prova-filtro-apertura.sh --help

Compila sul server il codice del filtro d'ingresso dell'HAL (estratto dalla patch audio) e lo prova fuori linea su WAV
reali del tablet (con e senza colpo d'apertura) e su casi sintetici. Ultima riga: FILTRO APERTURA: SI/NO (motivo).
Registro, file filtrati e misure: log/prova-filtro-apertura-<data>/. Variabili: FILTRO_PATCH, FILTRO_BASE_SEGNALIBRO,
FILTRO_DEBIAN (percorsi dei dati). Dettagli nell'intestazione dello script.
EOS
}
case ${1:-} in
    -h | --help) usage; exit 0 ;;
    --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
    '') ;;
    *) echo "prova-filtro-apertura.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
esac

mkdir -p "$LOG"
stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { echo "FILTRO APERTURA: $1"; case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac; }
stato "IN CORSO"
[ -n "$PATCH" ] && [ -f "$PATCH" ] || { finale "NO (patch audio non trovata)"; exit 1; }
command -v g++ >/dev/null || { finale "NO (manca g++ sul server)"; exit 1; }
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D/inc/core-impl"

if [ -n "${FILTRO_HEADER:-}" ]; then # solo per lo sviluppo del filtro: un'altra copia dell'intestazione al posto di quella della patch
    echo "== 1. ATTENZIONE: intestazione presa da $FILTRO_HEADER (non dalla patch)"
    cp "$FILTRO_HEADER" "$D/inc/core-impl/InputOpenFilter.h"
else
echo "== 1. Codice del filtro estratto da $PATCH"
python3 -I - "$PATCH" "$D/inc/core-impl/InputOpenFilter.h" <<'PYEOF'
import sys
dentro = False
out = []
for r in open(sys.argv[1], encoding="utf-8").read().split("\n"):
    if r.startswith("+++ b/") and r.endswith("/InputOpenFilter.h"):
        dentro = True
        continue
    if dentro:
        if r.startswith("--- a/") or r.startswith("diff "):
            break
        if r.startswith("@@"):
            continue
        if r.startswith("+"):
            out.append(r[1:])
if not out:
    sys.exit("InputOpenFilter.h non trovato nella patch")
open(sys.argv[2], "w", encoding="utf-8").write("\n".join(out) + "\n")
print("estratte %d righe" % len(out))
PYEOF
fi
echo "== 2. Compilazione (g++ -std=c++17 -O2 -Wall -Wextra)"
g++ -std=c++17 -O2 -Wall -Wextra -I "$D/inc" -o "$D/filtro-apertura" "$AQUI/filtro-apertura/filtro-apertura.cpp" >"$D/compilazione.txt" 2>&1 \
    || { cat "$D/compilazione.txt"; finale "NO (la compilazione del filtro non riesce)"; exit 1; }
[ ! -s "$D/compilazione.txt" ] || { echo "avvisi del compilatore:"; cat "$D/compilazione.txt"; }

echo "== 3. Prove"
rc=0
python3 -I - "$D" "$D/filtro-apertura" "$BASE/app-hal.wav" "$DEBIAN" "$BASE/diretto.wav" "$BASE/app-comunicazione.wav" <<'PYEOF' || rc=$?
import array, math, os, subprocess, sys

D, PROG, F_HAL, F_DEB, F_DIR, F_COM = sys.argv[1:7]
PROBLEMI = []


def leggi(p):
    d = open(p, "rb").read()
    pos = 12
    ch = rate = 0
    while pos + 8 <= len(d):
        t, n = d[pos:pos + 4], int.from_bytes(d[pos + 4:pos + 8], "little")
        if t == b"fmt ":
            ch = int.from_bytes(d[pos + 10:pos + 12], "little")
            rate = int.from_bytes(d[pos + 12:pos + 16], "little")
        elif t == b"data":
            a = array.array("h")
            dati = d[pos + 8:pos + 8 + n]
            a.frombytes(dati[:len(dati) // 2 * 2])
            return ch, rate, a
        pos += 8 + n + (n & 1)
    raise SystemExit("WAV senza dati: " + p)


def scrivi(p, ch, rate, a):
    dati = a.tobytes()
    h = b"RIFF" + (36 + len(dati)).to_bytes(4, "little") + b"WAVEfmt " + (16).to_bytes(4, "little")
    h += (1).to_bytes(2, "little") + ch.to_bytes(2, "little") + rate.to_bytes(4, "little")
    h += (rate * ch * 2).to_bytes(4, "little") + (ch * 2).to_bytes(2, "little") + (16).to_bytes(2, "little")
    open(p, "wb").write(h + b"data" + len(dati).to_bytes(4, "little") + dati)


def corr(a, b):
    n = min(len(a), len(b))
    if n < 10:
        return 0.0
    ma, mb = sum(a[:n]) / n, sum(b[:n]) / n
    num = sum((x - ma) * (y - mb) for x, y in zip(a, b))
    da = sum((x - ma) ** 2 for x in a[:n])
    db = sum((y - mb) ** 2 for y in b[:n])
    return num / math.sqrt(da * db) if da > 0 and db > 0 else 0.0


def rms(a):
    return (sum(x * x for x in a) / max(1, len(a))) ** 0.5


def esegui(nome, wav, blocco=1024):
    out = os.path.join(D, nome + "-filtrato.wav")
    r = subprocess.run([PROG, wav, out, str(blocco)], capture_output=True, text=True)
    if r.returncode != 0:
        PROBLEMI.append("%s: filtro-apertura fallito: %s" % (nome, r.stderr.strip()))
        return None
    sil = int([x for x in r.stdout.split("\n") if x.startswith("SILENZIATI_MS")][0].split(":")[1])
    ch, rate, a = leggi(wav)
    ch2, rate2, b = leggi(out)
    return {"sil": sil, "ch": ch, "rate": rate, "in": a[0::ch], "out": b[0::ch], "righe": r.stdout.strip().replace("\n", "; ")}


def controlla(nome, ok, msg):
    print("   %s %s: %s" % ("ok " if ok else "NO ", nome, msg))
    if not ok:
        PROBLEMI.append("%s: %s" % (nome, msg))


def caso_colpo(nome, wav):
    print("-- %s (con colpo d'apertura): %s" % (nome, wav))
    if not os.path.isfile(wav):
        PROBLEMI.append("%s: manca il file %s" % (nome, wav))
        return
    r = esegui(nome, wav)
    if r is None:
        return
    rate, i, o = r["rate"], r["in"], r["out"]
    print("   %s" % r["righe"])
    # fine del tratto saturo all'inizio (ultimo campione saturo nei primi 2 s)
    fine_sat = max([k for k in range(min(len(i), 2 * rate)) if abs(i[k]) >= 32112] or [0])
    ms_sat = fine_sat * 1000 // rate
    print("   tratto saturo dell'ingresso: %d ms; silenziati: %d ms; continua dell'ingresso a 600 ms: %d" % (
        ms_sat, r["sil"], sum(i[int(0.55 * rate):int(0.65 * rate)]) // max(1, int(0.1 * rate))))
    controlla(nome + " silenzio sul colpo", max(abs(x) for x in o[:fine_sat + 1]) == 0, "uscita a zero per tutto il tratto saturo (%d ms)" % ms_sat)
    controlla(nome + " durata silenziamento", ms_sat <= r["sil"] <= 1000, "%d ms fra la fine del tratto saturo (%d) e 1000" % (r["sil"], ms_sat))
    t = int(1.2 * rate)
    sat = sum(1 for x in o[t:] if abs(x) >= 32112)
    controlla(nome + " nessun campione saturo dopo 1,2 s", sat == 0, "%d campioni saturi" % sat)
    w = int(0.1 * rate)
    dc = max(abs(sum(o[k:k + w]) // w) for k in range(t, len(o) - w, w))
    controlla(nome + " nessuna continua residua", dc < 150, "media massima su 100 ms oltre 1,2 s: %d (ingresso: %d)" % (
        dc, max(abs(sum(i[k:k + w]) // w) for k in range(t, len(i) - w, w))))
    # il resto: oltre 1,5 s l'ingresso ha ancora una deriva lenta (coda della continua) che il passa-alto toglie per
    # progetto: si confronta senza la media di ogni blocco da 20 ms (a destra e a sinistra), cioe' tutto cio' che e' sopra
    # circa 50 Hz
    t2 = int(1.5 * rate)
    b = rate // 50
    def senza_media(a):
        r = []
        for k in range(0, len(a) - b + 1, b):
            m = sum(a[k:k + b]) / b
            r.extend(x - m for x in a[k:k + b])
        return r
    c = corr(senza_media(o[t2:]), senza_media(i[t2:]))
    # oltre 1,5 s c'e' solo rumore d'ambiente, con molta energia sotto i 100 Hz dove il passa-alto a 20 Hz sfasa (14 gradi a
    # 80 Hz): la soglia e' piu' bassa di quella delle registrazioni con la voce
    controlla(nome + " resto uguale all'originale", c >= 0.98, "correlazione oltre 1,5 s senza la deriva lenta: %.4f (soglia 0,98: solo rumore d'ambiente)" % c)


def caso_pulito(nome, wav, attenzione=0.1):
    print("-- %s (senza colpo): %s" % (nome, wav))
    if not os.path.isfile(wav):
        PROBLEMI.append("%s: manca il file %s" % (nome, wav))
        return
    r = esegui(nome, wav)
    if r is None:
        return
    rate, i, o = r["rate"], r["in"], r["out"]
    print("   %s" % r["righe"])
    controlla(nome + " niente silenziato", r["sil"] == 0, "%d ms silenziati" % r["sil"])
    k = int(attenzione * rate)
    c = corr(o[k:], i[k:])
    controlla(nome + " segue l'originale", c >= 0.99, "correlazione (dopo %d ms): %.5f" % (int(attenzione * 1000), c))
    rr = rms(o[k:]) / max(1e-9, rms(i[k:]))
    controlla(nome + " livello invariato", 0.97 <= rr <= 1.03, "RMS uscita/ingresso %.3f" % rr)


def sintetico(nome, funz, secondi):
    rate = 48000
    a = array.array("h")
    for k in range(rate * secondi):
        v = funz(k / rate, k)
        a.append(int(max(-32768, min(32767, v))))
        a.append(int(max(-32768, min(32767, v))))
    p = os.path.join(D, nome + ".wav")
    scrivi(p, 2, rate, a)
    return p


print("-- registrazioni reali con il colpo")
caso_colpo("app-hal", F_HAL)
caso_colpo("debian-ambiente", F_DEB)
print("-- registrazioni reali senza il colpo")
caso_pulito("diretto", F_DIR)
caso_pulito("app-comunicazione", F_COM)
print("-- casi sintetici")
caso_pulito("tono-440", sintetico("tono-440", lambda t, k: 16000 * math.sin(2 * math.pi * 440 * t), 3))
# saturo per sempre: onda quadra a fondo scala (senza continua) per 3 s
p = sintetico("saturo-per-sempre", lambda t, k: 32767 if (k // 1000) % 2 == 0 else -32768, 3)
r = esegui("saturo-per-sempre", p)
if r:
    print("   %s" % r["righe"])
    controlla("saturo-per-sempre riapre entro 1 s", 900 <= r["sil"] <= 1010, "%d ms silenziati (attesi 900-1010: la finestra e' di 1 s, a blocchi di 10 ms)" % r["sil"])
    rate = r["rate"]
    controlla("saturo-per-sempre poi passa", rms(r["out"][int(1.2 * rate):]) > 1000, "RMS oltre 1,2 s: %.0f" % rms(r["out"][int(1.2 * rate):]))
# colpo sintetico: saturo 300 ms, coda di continua (tau 170 ms) sotto un tono lieve, tono pulito da 1,5 s
def colpo(t, k):
    tono = 8000 * math.sin(2 * math.pi * 300 * t) if t >= 1.5 else 0
    if t < 0.3:
        return -32768
    return -32768 * math.exp(-(t - 0.3) / 0.17) + tono
r = esegui("colpo-sintetico", sintetico("colpo-sintetico", colpo, 3))
if r:
    rate, i, o = r["rate"], r["in"], r["out"]
    print("   %s" % r["righe"])
    controlla("colpo-sintetico durata silenziamento", 300 <= r["sil"] <= 1000, "%d ms" % r["sil"])
    controlla("colpo-sintetico silenzio sul colpo", max(abs(x) for x in o[:int(0.3 * rate)]) == 0, "uscita a zero nei primi 300 ms")
    c = corr(o[int(1.6 * rate):], i[int(1.6 * rate):])
    controlla("colpo-sintetico tono dopo il colpo", c >= 0.99, "correlazione del tono: %.4f" % c)
    controlla("colpo-sintetico livello del tono", 0.95 <= rms(o[int(1.6 * rate):]) / rms(i[int(1.6 * rate):]) <= 1.05, "RMS %.0f contro %.0f" % (rms(o[int(1.6 * rate):]), rms(i[int(1.6 * rate):])))
# blocchi di dimensioni diverse (l'HAL puo' consegnare 480, 1024 o 4096 frame per volta): stesso esito sul colpo reale
if os.path.isfile(F_HAL):
    print("-- indipendenza dalla dimensione del blocco (app-hal)")
    base = esegui("app-hal-1024", F_HAL, 1024)
    for b in (480, 4096, 100):
        x = esegui("app-hal-%d" % b, F_HAL, b)
        if x and base:
            controlla("blocco %d" % b, abs(x["sil"] - base["sil"]) <= 20 and corr(x["out"][48000 * 2:], base["out"][48000 * 2:]) >= 0.999,
                      "silenziati %d ms contro %d" % (x["sil"], base["sil"]))
if PROBLEMI:
    print("PROBLEMI: %d" % len(PROBLEMI))
    for p in PROBLEMI:
        print(" - " + p)
    sys.exit(1)
print("tutti i controlli superati")
PYEOF
if [ $rc -eq 0 ]; then finale "SI"; exit 0; fi
finale "NO (vedere i controlli segnati NO sopra)"
exit 1
