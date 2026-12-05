#!/usr/bin/env bash
# Prova di pagina-microfono-tablet.sh in QEMU (binario M6, punto A): al posto del tablet c'e' una VM con i prodotti di una
# chiavetta (predefinito: la build in aosp/out, uguale a tablet-18), con voce iniettata nella scheda HDA virtuale come in
# prova-microfono-browser.sh; lo script della pagina riceve il seriale adb della VM (--seriale) e va in modo --automatico.
# Da lanciare sul server come nicfio, senza root, in background: nohup script/prove/prova-pagina-microfono-qemu.sh > log/... &
# Ultima riga: "PAGINA MICROFONO QEMU: SI" oppure "PAGINA MICROFONO QEMU: NO (<motivo>)". Porta adb della VM: 5593 (QEMU_PORTA_ADB).
# Non parte se c'e' gia' una VM accesa (pgrep -af qemu-system): aspetta fino a 30 minuti che si spenga.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_PAGINA_LOG:-$LAVORO/log}
NOME=prova-pagina-microfono-qemu
STATO=$LOG/$NOME.stato
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck source=loopback-comune.sh
source "$AQUI/loopback-comune.sh"
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5593}
AVVIO_QEMU=${AVVIO_QEMU:-$AQUI/avvio-qemu.sh}
FRASE=${FRASE_PROVA:-"Hello. This is a test of the tablet microphone. One, two, three, four, five, six, seven, eight, nine, ten. Please say something clear and loud, so that every word can be understood."}

usage() {
    cat <<'EOS'
uso: prova-pagina-microfono-qemu.sh [--prodotti <cartella>] [--sec N] [--modo par|seq] [--varianti a,b,..] [--senza-ritardo-anomalo]
     prova-pagina-microfono-qemu.sh --stato | --help
Avvia una VM (scheda HDA virtuale con voce dalla scheda ALSA Loopback) e lancia pagina-microfono-tablet.sh --primo-piano
--automatico --seriale 127.0.0.1:5593. Cartella dei dati: log/pagina-microfono-tablet-<data>/.
Varianti (--varianti): quelle di pagina-microfono-tablet.sh, anche con uscita audio aperta (tutto-sil, tutto-bas, nulla-sil, ...) e,
binario M8, con prelievo come i siti (tutto-sp, nulla-ctx, tutto-sp-carico, ...: misure e copie a +4096 nel registro, riga LETTURA).
--senza-ritardo-anomalo (binario M7): l'esito e' NO se il logcat della VM ha un "Large audio delay" con ritardo di cattura oltre
10 s (orario di cattura zero del primo blocco); il numero di righe si legge comunque nell'uscita, riga "logcat:".
EOS
}
stato() { printf '%s\n' "$1" >"$STATO"; }
FINALE_FATTO=0
FEEDER=
PRIMA_ACCESA=0
rilascia() { loopback_rilascia; } # ferma ffmpeg e la VM, aspetta la scheda libera; si puo' chiamare piu' volte
# la riga finale si scrive solo dopo aver rilasciato la scheda Loopback (vedere loopback-comune.sh)
finale() { rilascia; echo "PAGINA MICROFONO QEMU: $1"; case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac; FINALE_FATTO=1; }

SEC=10
SENZA_RITARDO=0
EXTRA_PAGINA=()
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --senza-ritardo-anomalo) SENZA_RITARDO=1; shift ;;
        --prodotti | --sec | --modo | --varianti)
            [ $# -ge 2 ] || { echo "manca il valore di $1" >&2; exit 2; }
            case $1 in --prodotti) PRODOTTI=$2 ;; --sec) SEC=$2; EXTRA_PAGINA+=(--sec "$2") ;; *) EXTRA_PAGINA+=("$1" "$2") ;; esac
            shift 2 ;;
        *) echo "argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
[ -d "$PRODOTTI" ] || { echo "PAGINA MICROFONO QEMU: NO (cartella dei prodotti non trovata: $PRODOTTI)"; exit 1; }
command -v ffmpeg >/dev/null || { echo "PAGINA MICROFONO QEMU: NO (manca ffmpeg con flite)"; exit 1; }
mkdir -p "$LOG"
stato "IN CORSO"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
pulizia() {
    local rc=$?
    set +e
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

# server condiviso: una VM alla volta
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

echo "== 2. pagina-microfono-tablet.sh --seriale 127.0.0.1:$PORTA --automatico"
set +e
PAGINA_TABLET_LOG=$LOG "$AQUI/pagina-microfono-tablet.sh" --primo-piano --automatico --seriale "127.0.0.1:$PORTA" --attesa 3 --attesa-prova 10 \
    --sec "$SEC" "${EXTRA_PAGINA[@]}" 2>&1 | tee "$D/pagina-microfono-tablet.out"
set -e
ultima=$(grep '^PAGINA MICROFONO TABLET:' "$D/pagina-microfono-tablet.out" | tail -n 1 || true)
rilascia
ritardo_anomalo=$(sed -n 's/.*(oltre 10 s: \([0-9][0-9]*\)).*/\1/p' "$D/pagina-microfono-tablet.out" | tail -n 1)
if [ "$SENZA_RITARDO" = 1 ] && [ "${ritardo_anomalo:-0}" -gt 0 ]; then
    finale "NO (${ritardo_anomalo} avvisi 'Large audio delay' con ritardo di cattura oltre 10 s)"; exit 1
fi
case $ultima in
    'PAGINA MICROFONO TABLET: SI') finale "SI" ;;
    *) finale "NO (${ultima:-nessun esito dallo script della pagina})"; exit 1 ;;
esac
