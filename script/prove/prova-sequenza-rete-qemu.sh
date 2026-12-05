#!/usr/bin/env bash
# Prova di sequenza-rete-tablet.sh in QEMU (binario M9): al posto del tablet c'e' una VM con i prodotti di una chiavetta (predefinito: la
# build in aosp/out), con voce iniettata nella scheda HDA virtuale come in prova-pagina-microfono-qemu.sh; la sequenza riceve il seriale adb
# della VM (--seriale) e va in modo --automatico (A e B partono da sole). La prova C si simula: dopo "ORA SUL TABLET" la VM viene messa a
# dormire (deve risvegliarla la guardia dello schermo), poi si copia in /sdcard/Download un mp3 (come il sito) e un file audio "vecchio" messo
# prima dell'avvio (che NON deve contare come nuovo). Si controlla anche che schermo e impostazioni tornino come prima.
# Da lanciare sul server come nicfio, senza root, in background: nohup script/prove/prova-sequenza-rete-qemu.sh > log/... &
# Ultima riga: "PROVA SEQUENZA RETE QEMU: SI" oppure "PROVA SEQUENZA RETE QEMU: NO (<motivo>)". Porta adb della VM: 5593 (QEMU_PORTA_ADB).
# Non parte se c'e' gia' una VM accesa (pgrep -af qemu-system): aspetta fino a 30 minuti che si spenga; non parte se c'e' Remotix acceso.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_SEQUENZA_LOG:-$LAVORO/log}
NOME=prova-sequenza-rete-qemu
STATO=$LOG/$NOME.stato
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck source=loopback-comune.sh
source "$AQUI/loopback-comune.sh"
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5593}
AVVIO_QEMU=${AVVIO_QEMU:-$AQUI/avvio-qemu.sh}
SERIE=127.0.0.1:$PORTA
FRASE=${FRASE_PROVA:-"Hello. This is a test of the tablet microphone. One, two, three, four, five, six, seven, eight, nine, ten. Please say something clear and loud, so that every word can be understood."}
ADB=${ADB:-$LAVORO/aosp/out/host/linux-x86/bin/adb}
[ -x "$ADB" ] || ADB=$(command -v adb || true)

usage() {
    cat <<'EOS'
uso: prova-sequenza-rete-qemu.sh [--prodotti <cartella>] [--sec N]
     prova-sequenza-rete-qemu.sh --stato | --help
Avvia una VM (scheda HDA virtuale con voce dalla scheda ALSA Loopback) e lancia sequenza-rete-tablet.sh --primo-piano --automatico
--seriale 127.0.0.1:5593 (carico verso 10.0.2.2, senza controllo wlan*). La prova C la simula questo script (vedere l'intestazione).
Cartella dei dati: log/prova-sequenza-rete-qemu-<data>/ (dentro, sequenza-rete-tablet-prova/).
EOS
}
stato() { printf '%s\n' "$1" >"$STATO"; }
FINALE_FATTO=0
FEEDER=
SIMULATORE=
PRIMA_ACCESA=0
rilascia() { loopback_rilascia; } # ferma ffmpeg e la VM, aspetta la scheda libera; si puo' chiamare piu' volte
# la riga finale si scrive solo dopo aver rilasciato la scheda Loopback (vedere loopback-comune.sh)
finale() { rilascia; echo "PROVA SEQUENZA RETE QEMU: $1"; case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac; FINALE_FATTO=1; }

SEC=10
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti | --sec)
            [ $# -ge 2 ] || { echo "manca il valore di $1" >&2; exit 2; }
            case $1 in --prodotti) PRODOTTI=$2 ;; --sec) SEC=$2 ;; esac
            shift 2 ;;
        *) echo "argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
[ -d "$PRODOTTI" ] || { echo "PROVA SEQUENZA RETE QEMU: NO (cartella dei prodotti non trovata: $PRODOTTI)"; exit 1; }
command -v ffmpeg >/dev/null || { echo "PROVA SEQUENZA RETE QEMU: NO (manca ffmpeg con flite)"; exit 1; }
mkdir -p "$LOG"
stato "IN CORSO"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
pulizia() {
    local rc=$?
    set +e
    [ -z "$SIMULATORE" ] || kill "$SIMULATORE" 2>/dev/null
    # uscita imprevista (errore non gestito, segnale): lo stato non resta mai "IN CORSO" e la riga finale c'e' sempre
    if [ "$FINALE_FATTO" != 1 ]; then
        finale "NO (uscita imprevista dello script, codice $rc: vedere $D)"
        [ "$rc" -ne 0 ] || exit 1
    else
        rilascia
    fi
}
trap pulizia EXIT
trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP # segnali: passano da pulizia (stato e scheda)

# server condiviso: una VM alla volta, niente Remotix
for _ in $(seq 1 180); do
    pgrep -af qemu-system >/dev/null || break
    echo "c'e' un'altra VM accesa (pgrep -af qemu-system): aspetto ($(date +%T))"
    sleep 10
done
if pgrep -af qemu-system >/dev/null; then finale "NO (un'altra VM e' rimasta accesa per 30 minuti)"; exit 1; fi
if pgrep -af -i remotix | grep -v -e pgrep -e "$NOME" >/dev/null; then
    finale "NO (c'e' qualcosa di Remotix acceso: non lo spengo, avvisare l'utente)"; exit 1
fi

echo "== 0. Voce da iniettare (frase sintetica con rumore da stanza, 44100 Hz stereo)"
printf '%s\n' "$FRASE" >"$D/frase.txt"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "flite=textfile=$D/frase.txt:voice=slt" -ar 44100 -ac 2 -f s16le "$D/sint-grezza.raw" \
    || { finale "NO (ffmpeg/flite non ha sintetizzato la frase)"; exit 1; }
python3 -I - "$D/sint-grezza.raw" "$D/voce.raw" <<'PYEOF'
import array, random, sys
c = array.array("h")
c.frombytes(open(sys.argv[1], "rb").read())
picco = max(abs(x) for x in c) or 1
k = 20000.0 / picco
o = array.array("h", (int(x * k) for x in c))
o.extend([0] * (44100 * 2 // 2))
random.seed(12345)
y = 0.0
for i in range(len(o) // 2):
    y = 0.9 * y + random.gauss(0, 1)
    for ch in (0, 1):
        o[2 * i + ch] = max(-32768, min(32767, o[2 * i + ch] + int(y * 40)))
open(sys.argv[2], "wb").write(o.tobytes())
PYEOF
cat >"$D/asound.conf" <<EOS
pcm.chuwi_in { type plug; slave.pcm { type hw; card Loopback; device 1; subdevice 0 } }
pcm.chuwi_out { type null }
EOS
if ! grep -q Loopback /proc/asound/cards; then
    echo "" | sudo -S /sbin/modprobe snd-aloop >"$D/modprobe.txt" 2>&1 || true
fi
grep -q Loopback /proc/asound/cards || { finale "NO (manca la scheda ALSA Loopback: sudo modprobe snd-aloop)"; exit 1; }
CARTA=$(sed -n 's/^ *\([0-9][0-9]*\) \[Loopback.*/\1/p' /proc/asound/cards | head -n 1)
if [ ! -r /dev/snd/pcmC${CARTA}D0c ] || [ ! -w /dev/snd/pcmC${CARTA}D0c ]; then
    echo "" | sudo -S chmod a+rw /dev/snd/controlC$CARTA /dev/snd/pcmC${CARTA}D* >>"$D/modprobe.txt" 2>&1 || true
fi
# la scheda Loopback e' una sola: se qualcuno la tiene ancora (anche la prova precedente che sta finendo) si aspetta
# (LOOPBACK_ATTESA_MAX, predefinito 60 s); scaduto il limite si esce con NO e il nome di chi la tiene
if ! loopback_attendi_libera; then finale "NO (scheda Loopback occupata da $LOOPBACK_OCCUPATA_DA)"; exit 1; fi
ffmpeg -hide_banner -loglevel error -re -stream_loop -1 -f s16le -ar 44100 -ac 2 -i "$D/voce.raw" -f alsa hw:Loopback,0,0 >"$D/ffmpeg-loopback.txt" 2>&1 &
FEEDER=$!
sleep 2
kill -0 $FEEDER 2>/dev/null || { finale "NO (ffmpeg non suona su hw:Loopback,0,0: $(tail -n 1 "$D/ffmpeg-loopback.txt"))"; exit 1; }

echo "== 1. VM (prodotti: $PRODOTTI)"
PRIMA_ACCESA=1
ALSA_CONFIG_PATH=$D/asound.conf QEMU_PORTA_ADB=$PORTA \
    QEMU_EXTRA="-audiodev alsa,id=chuwimic,in.dev=chuwi_in,out.dev=chuwi_out -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwimic" \
    "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI' || { finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"; exit 1; }

vm() { timeout 30 "$ADB" -s "$SERIE" shell "$@" </dev/null 2>&1 | tr -d '\r'; }
echo "== 2. Stato iniziale della VM e file 'vecchio' nei download"
timeout 20 "$ADB" connect "$SERIE" >/dev/null 2>&1 || true
T0=$(vm "settings get system screen_off_timeout"); S0=$(vm "settings get global stay_on_while_plugged_in")
echo "screen_off_timeout=$T0 stay_on_while_plugged_in=$S0"
ffmpeg -hide_banner -loglevel error -y -f s16le -ar 44100 -ac 2 -i "$D/voce.raw" -t 5 -ar 48000 -ac 1 "$D/vecchio.mp3"
timeout 60 "$ADB" -s "$SERIE" push "$D/vecchio.mp3" /sdcard/Download/vecchio.mp3 </dev/null >/dev/null 2>&1 || { finale "NO (adb push del file vecchio non riuscito)"; exit 1; }

REG=$D/sequenza-rete-tablet-prova.log
# simulatore della prova C: alla comparsa dell'invito, la VM va a dormire; dopo ~90 s (la guardia dello schermo gira ogni ~60 s) arriva l'mp3
(
    set +e
    for _ in $(seq 1 600); do
        grep -q 'ORA SUL TABLET: aprire online-voice-recorder' "$REG" 2>/dev/null && break
        sleep 2
    done
    sleep 5
    vm "input keyevent KEYCODE_SLEEP" >"$D/simulatore-sleep.txt" 2>&1
    sleep 90
    ffmpeg -hide_banner -loglevel error -y -f s16le -ar 44100 -ac 2 -i "$D/voce.raw" -t 25 -ar 48000 -ac 1 -b:a 128k "$D/Record (prova).mp3"
    timeout 60 "$ADB" -s "$SERIE" push "$D/Record (prova).mp3" "/sdcard/Download/Record (prova).mp3" </dev/null >"$D/simulatore-push.txt" 2>&1
    echo "mp3 messo nei download: $(date +%T)" >>"$D/simulatore-push.txt"
) >"$D/simulatore.txt" 2>&1 &
SIMULATORE=$!

echo "== 3. sequenza-rete-tablet.sh --seriale $SERIE --automatico"
set +e
SEQUENZA_RETE_LOG=$D SEQUENZA_RETE_STAMP=prova "$AQUI/sequenza-rete-tablet.sh" --primo-piano --automatico --seriale "$SERIE" --attesa 3 \
    --attesa-ripresa 3 --attesa-prova 10 --attesa-c 6 --sec "$SEC" --indirizzo-server 10.0.2.2 --senza-controllo-wifi 2>&1 | tee "$D/sequenza-rete-tablet.out"
set -e
ultima=$(grep '^SEQUENZA RETE:' "$D/sequenza-rete-tablet.out" | tail -n 1 || true)
[ -z "$SIMULATORE" ] || { kill "$SIMULATORE" 2>/dev/null || true; }
SIMULATORE=

echo "== 4. Controlli"
T1=$(vm "settings get system screen_off_timeout"); S1=$(vm "settings get global stay_on_while_plugged_in")
echo "schermo alla fine: screen_off_timeout=$T1 (prima $T0) stay_on_while_plugged_in=$S1 (prima $S0)"
SEQ=$D/sequenza-rete-tablet-prova
motivi=()
[ "$ultima" = 'SEQUENZA RETE: SI' ] || motivi+=("${ultima:-nessun esito dalla sequenza}")
{ [ "$T1" = "$T0" ] && [ "$S1" = "$S0" ]; } || motivi+=("impostazioni dello schermo non ripristinate")
compgen -G "$SEQ/copiato/sdcard/Download/Record*" >/dev/null && echo "copiatore: ok ($(ls "$SEQ/copiato/sdcard/Download" | tr '\n' ' '))" || motivi+=("il copiatore non ha copiato l'mp3 della prova C")
[ -e "$SEQ/copiato/sdcard/Download/vecchio.mp3" ] || motivi+=("il copiatore non ha copiato il file vecchio")
{ ls "$SEQ/C" | grep -q '^vecchio'; } && motivi+=("il file vecchio e' stato scambiato per la registrazione della prova C")
grep -q 'Throughput B' "$D/sequenza-rete-tablet.out" || motivi+=("manca la riga del throughput di B")
if [ -s "$SEQ/standby.log" ]; then echo "guardia dello schermo: ok ($(wc -l <"$SEQ/standby.log") risvegli)"; else echo "guardia dello schermo: NESSUN risveglio registrato (la VM non si e' addormentata o la guardia non e' scattata)"; fi
if [ ${#motivi[@]} -eq 0 ]; then finale SI; else finale "NO ($(IFS='; '; echo "${motivi[*]}"))"; exit 1; fi
