#!/usr/bin/env bash
# Prova del microfono con VOCE VERA in QEMU (binario M4). Da lanciare sul server come nicfio, senza root, in
# background: nohup script/prove/prova-microfono-voce.sh > log/... &. Ultima riga: "MICROFONO VOCE: SI" oppure
# "MICROFONO VOCE: NO (<motivo>)". Porta adb dell'host: 5589 (QEMU_PORTA_ADB). Opzioni: --help, --stato, --prodotti.
#
# Perche' una prova a parte: prova-microfono.sh inietta un tono e controlla l'HAL (frequenza, buchi di silenzio). Dopo
# la correzione M3 l'HAL consegna l'ingresso senza buchi, ma sul tablet la voce registrata da Chromium (modo
# comunicazione, sorgente VOICE_COMMUNICATION) arrivava spezzettata da micro-cali: un tono puro non rivela i danni
# di un soppressore di rumore o d'eco, il parlato si'.
#
# Metodo: come prova-microfono.sh (HDA virtuale, app ProvaMicrofono dentro Android), ma l'ingresso e' una frase parlata
# sintetizzata sul server con il filtro "flite" di ffmpeg (voce inglese, ~12 s), riprodotta a ripetizione IN TEMPO REALE
# sulla scheda ALSA virtuale "Loopback" del server (modulo snd-aloop): ffmpeg suona su hw:Loopback,0,0 e QEMU registra da
# hw:Loopback,1,0. Il tempo reale e' indispensabile: con un file letto a tutta velocita' (plugin "file" di libasound,
# come fa prova-microfono.sh col tono) il mixer audio di QEMU scarta pezzi e anche una registrazione diretta con tinycap
# esce a brandelli (misurato: 98 cali, correlazione 0.11), cioe' il banco falserebbe ogni misura. Se manca la scheda
# Loopback lo script prova "sudo modprobe snd-aloop" (sudo senza password sul server) e altrimenti si ferma.
# Dentro Android si registra 10 s due volte, leggendo a pezzi da 10 ms (480 campioni) come fanno i browser:
#   MIC   sorgente MIC, modo normale (la via del Segnalibro "app-hal");
#   COM   sorgente VOICE_COMMUNICATION con AudioManager in MODE_IN_COMMUNICATION (la via di Chromium/WhatsApp Web);
# piu', se l'immagine ha tinycap (build con la scatola nera), un controllo DIR: 10 s direttamente da ALSA, senza HAL ne'
# effetti, che dice quanto e' fedele il banco.
# misura-voce.py confronta l'inviluppo di ogni registrazione con quello dell'originale (correlazione, finestre di
# parlato perse, cali brevi). Controlli: entrambe le vie registrano (AudioRecord inizializzato, campioni letti);
# entrambe seguono l'originale (soglie di misura-voce.py); la piattaforma non offre ne' aggancia AEC/NS (dopo M4); nessun rifiuto SELinux per l'audio; nessun
# "inserting ... silence" dell'HAL. Si stampano anche gli effetti di elaborazione che Android ha agganciato alla
# sessione COM (dumpsys media.audio_policy) e quelli che offre alle app (AcousticEchoCanceler, NoiseSuppressor...).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck source=loopback-comune.sh
source "$AQUI/loopback-comune.sh"

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_VOCE_LOG:-$LAVORO/log}
NOME=prova-microfono-voce
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
STRUMENTI=$LAVORO/lavoro/3-C/strumenti
PORTA=${QEMU_PORTA_ADB:-5589}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
MISURA=${MISURA_VOCE:-$LAVORO/script/prove/misura-voce.py}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PACCHETTO=org.chuwiandroid.provamicrofono
FRASE=${FRASE_PROVA:-"Hello. This is a test of the tablet microphone. One, two, three, four, five, six, seven, eight, nine, ten. Please say something clear and loud, so that every word can be understood."}

usage() {
    cat <<'EOS'
uso: prova-microfono-voce.sh [--prodotti <cartella>] [--strumenti <cartella>]
     prova-microfono-voce.sh --stato
     prova-microfono-voce.sh --help

Prova del microfono con una frase parlata iniettata nella scheda HDA virtuale di QEMU: registra dentro Android con
sorgente MIC e con sorgente VOICE_COMMUNICATION (modo comunicazione, come i browser) e misura quanto ogni
registrazione segue l'originale (vedere l'intestazione dello script). Ultima riga: MICROFONO VOCE: SI/NO (motivo).
  --prodotti DIR     prodotti della build, in sola lettura (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --strumenti DIR    dove sta ProvaMicrofono.apk (predefinito: /media/CHUWI-ANDROID/lavoro/3-C/strumenti; lo costruisce
                     prova-microfono.sh --compila)
Porta adb della VM: 5589 (QEMU_PORTA_ADB). Registro, file registrati e misure: log/prova-microfono-voce-<data>/.
Soglie di misura (corr >= 0.80, cali <= 3, perdite <= 3%): vedere misura-voce.py.
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
FINALE_FATTO=0
PRIMA_ACCESA=0
FEEDER=
rilascia() { loopback_rilascia; } # ferma ffmpeg e la VM, aspetta la scheda libera; si puo' chiamare piu' volte
finale() { # $1 = SI | NO (motivo); prima rilascia la scheda, poi scrive la riga finale e lo stato
    rilascia
    echo "MICROFONO VOCE: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
    FINALE_FATTO=1
}

PRODOTTI=$PRODOTTI_PREDEFINITI
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-microfono-voce.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --strumenti) [ $# -ge 2 ] || { echo "prova-microfono-voce.sh: manca il valore di --strumenti" >&2; exit 2; }; STRUMENTI=$2; shift 2 ;;
        *) echo "prova-microfono-voce.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

[ -n "$ADB" ] || { echo "MICROFONO VOCE: NO (adb non trovato)"; exit 1; }
[ -f "$STRUMENTI/ProvaMicrofono.apk" ] || { echo "MICROFONO VOCE: NO (manca $STRUMENTI/ProvaMicrofono.apk: lanciare prova-microfono.sh --compila)"; exit 1; }
command -v ffmpeg >/dev/null || { echo "MICROFONO VOCE: NO (manca ffmpeg con il filtro flite per sintetizzare la voce)"; exit 1; }
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"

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

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

echo "== 0. Ingresso iniettato: frase parlata in $D/ingresso.raw"
printf '%s\n' "$FRASE" >"$D/frase.txt"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "flite=textfile=$D/frase.txt:voice=slt" -ar 44100 -ac 2 -f s16le "$D/voce.raw" \
    || { finale "NO (ffmpeg/flite non ha sintetizzato la frase)"; exit 1; }
# livello da parlato vero: picco a circa 20000 su 32768; mezzo secondo di silenzio in coda fra una ripetizione e l'altra;
# rumore di fondo da stanza (gaussiano, passa-basso a un polo, RMS circa 250 contro i circa 5000 del parlato: 26 dB di
# distanza): il microfono vero ha sempre rumore, ed e' quello che un soppressore di rumore deve trattare; senza, un
# soppressore non ha nulla da fare e la prova non lo sollecita. (periodo.raw = una frase + rumore = l'originale per la
# misura; ffmpeg lo ripete)
python3 -I - "$D/voce.raw" "$D/periodo.raw" "${RUMORE_RMS:-250}" <<'PYEOF'
import array, random, sys
c = array.array("h")
c.frombytes(open(sys.argv[1], "rb").read())
rms_rumore = float(sys.argv[3])
picco = max(abs(x) for x in c) or 1
k = 20000.0 / picco
o = array.array("h", (int(x * k) for x in c))
o.extend([0] * (44100 * 2 // 2))
random.seed(12345)
y = 0.0
rum = []
for _ in range(len(o) // 2):
    y = 0.9 * y + random.gauss(0, 1)
    rum.append(y)
sc = rms_rumore / ((sum(v * v for v in rum) / len(rum)) ** 0.5)
for i, v in enumerate(rum):
    for ch in (0, 1):
        o[2 * i + ch] = max(-32768, min(32767, o[2 * i + ch] + int(v * sc)))
open(sys.argv[2], "wb").write(o.tobytes())
print("periodo: %.1f s, 44100 Hz stereo, picco originale %d -> 20000, rumore RMS %.0f" % (len(o) / 2 / 44100, picco, rms_rumore))
PYEOF
cat >"$D/asound.conf" <<EOS
# solo per il processo QEMU di questa prova (ALSA_CONFIG_PATH): ingresso = lato di registrazione della scheda Loopback
# (con "plug" per adattare il formato che chiede QEMU), uscita = nulla. Niente virgole: le opzioni di QEMU le usano come separatore.
pcm.chuwi_in { type plug; slave.pcm { type hw; card Loopback; device 1; subdevice 0 } }
pcm.chuwi_out { type null }
EOS
if ! grep -q Loopback /proc/asound/cards; then
    echo "" | sudo -S /sbin/modprobe snd-aloop >"$D/modprobe.txt" 2>&1 || true
fi
grep -q Loopback /proc/asound/cards || { finale "NO (manca la scheda ALSA Loopback del server: sudo modprobe snd-aloop)"; exit 1; }
# i nodi /dev/snd della Loopback sono root:audio 660 e nicfio non e' nel gruppo audio: apertura a tutti per questa sola scheda
CARTA=$(sed -n 's/^ *\([0-9][0-9]*\) \[Loopback.*/\1/p' /proc/asound/cards | head -n 1)
if [ ! -r /dev/snd/pcmC${CARTA}D0c ] || [ ! -w /dev/snd/pcmC${CARTA}D0c ]; then
    echo "" | sudo -S chmod a+rw /dev/snd/controlC$CARTA /dev/snd/pcmC${CARTA}D* >>"$D/modprobe.txt" 2>&1 || true
fi
# la scheda Loopback e' una sola: se qualcuno la tiene ancora (anche la prova precedente che sta finendo) si aspetta
# (LOOPBACK_ATTESA_MAX, predefinito 60 s); scaduto il limite si esce con NO e il nome di chi la tiene
if ! loopback_attendi_libera; then
    finale "NO (scheda Loopback occupata da $LOOPBACK_OCCUPATA_DA)"
    exit 1
fi
ffmpeg -hide_banner -loglevel error -re -stream_loop -1 -f s16le -ar 44100 -ac 2 -i "$D/periodo.raw" -f alsa hw:Loopback,0,0 >"$D/ffmpeg-loopback.txt" 2>&1 &
FEEDER=$!
sleep 2
kill -0 $FEEDER 2>/dev/null || { finale "NO (ffmpeg non riesce a suonare su hw:Loopback,0,0: $(tail -n 1 "$D/ffmpeg-loopback.txt"))"; exit 1; }

echo "== 1. VM con scheda HDA virtuale (ingresso dalla scheda Loopback)"
PRIMA_ACCESA=1
ALSA_CONFIG_PATH=$D/asound.conf QEMU_PORTA_ADB=$PORTA \
    QEMU_EXTRA="-audiodev alsa,id=chuwimic,in.dev=chuwi_in,out.dev=chuwi_out -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwimic" \
    "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
if ! tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI'; then
    finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"
    exit 1
fi
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
if [ "$(sh getprop sys.boot_completed)" != 1 ]; then
    finale "NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce)"
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"
sh "pidof chuwi-audio-volumi" | grep -q '^[0-9][0-9]*$' || problema "il servizio chuwi-audio-volumi non gira"

echo "== 2. Installazione dell'app di prova"
if ! A install -r "$STRUMENTI/ProvaMicrofono.apk" >"$D/install.txt" 2>&1; then
    finale "NO (installazione di ProvaMicrofono non riuscita: $(tail -n 1 "$D/install.txt"))"
    exit 1
fi
sh "pm grant $PACCHETTO android.permission.RECORD_AUDIO" >"$D/grant.txt" || true
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true

# $1 = etichetta (mic|com), $2.. = parametri dell'am start. Registra 10 s, salva il file, il registro e (per com) gli effetti.
registra() {
    local et=$1
    shift
    sh "am force-stop $PACCHETTO" >/dev/null || true
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n $PACCHETTO/.ProvaMicrofonoActivity --ei secondi 10 --ei attesa 6 --ei lettura 480 --es file $et.raw $*" >/dev/null || true
    sleep 4 # l'app tiene aperta la registrazione altri 6 s dopo la lettura (attesa): qui si guarda la catena degli effetti
    sh "dumpsys media.audio_policy" >"$D/audio-policy-$et.txt" || true
    # in tempo reale: 10 s di registrazione + 6 s di attesa dell'app, dopo di che "FINE: ok"
    for _ in $(seq 1 30); do
        sh "logcat -d -s ProvaMicrofono:I" | grep -q 'FINE: ok' && break
        sleep 2
    done
    sh "logcat -d -s ProvaMicrofono:I" >"$D/registrazione-$et.txt"
    sh "logcat -d -b all" >"$D/logcat-$et.txt" || true
    grep -v '^---' "$D/registrazione-$et.txt" || true
    grep -q 'REGISTRATORE: stato=1' "$D/registrazione-$et.txt" || problema "$et: AudioRecord non inizializzato"
    local letti
    letti=$(sed -n 's/.*LETTI: *//p' "$D/registrazione-$et.txt" | head -n 1)
    [ -n "$letti" ] && [ "$letti" -ge 400000 ] 2>/dev/null || problema "$et: campioni letti insufficienti (LETTI: ${letti:-nessuno}, attesi 480000)"
    grep -q 'FINE: ok' "$D/registrazione-$et.txt" || problema "$et: l'app di prova non e' arrivata alla fine"
    A exec-out "cat /data/data/$PACCHETTO/files/$et.raw" >"$D/$et.raw" 2>"$D/pull-$et.txt" || true
}

# DIR = controllo: 10 s direttamente dal dispositivo ALSA con tinycap, senza HAL ne' effetti (c'e' solo nelle build con la
# scatola nera). Mostra quanto e' fedele l'ingresso iniettato da QEMU, indipendentemente da Android.
if [ -n "$(sh "ls /vendor/bin/tinycap /system/bin/tinycap 2>/dev/null")" ]; then
    echo "== 2b. Controllo DIR (tinycap, senza HAL)"
    sh "tinycap /data/local/tmp/dir.wav -D 0 -d 0 -c 2 -r 48000 -b 16 -T 10" >"$D/tinycap.txt" || true
    A exec-out "cat /data/local/tmp/dir.wav" >"$D/dir.wav" 2>"$D/pull-dir.txt" || true
    ls -l "$D/dir.wav" 2>&1 | sed 's/^/  /'
    VIE=(dir mic com)
else
    echo "(tinycap non c'e' in questa immagine: nessun controllo DIR)"
    VIE=(mic com)
fi

echo "== 3. Registrazione MIC (sorgente 1, modo normale)"
registra mic --ei sorgente 1
echo "== 4. Registrazione COM (sorgente 7 VOICE_COMMUNICATION, modo 3 IN_COMMUNICATION)"
registra com --ei sorgente 7 --ei modo 3
grep -E 'MODO:|EFFETTI:' "$D/registrazione-com.txt" | sed 's/^.*ProvaMicrofono: */  /' || true
# effetti agganciati alla sessione di registrazione: li elenca il dump di audio_policy (quello di audio_flinger
# interrogherebbe l'HAL degli effetti con una chiamata binder che SELinux nega: non e' il percorso normale)
for et in mic com; do
    EFF=$(grep -o -E '"(Acoustic Echo Canceler|Noise Suppression|Automatic Gain Control)"' "$D/audio-policy-$et.txt" | sort -u | tr '\n' ' ' || true)
    echo "effetti agganciati durante $et (dump di audio_policy): ${EFF:-nessuno}"
done

# Il binario M4 toglie dall'immagine la cancellazione d'eco e la soppressione del rumore software di AOSP: le app devono
# vedere che non ci sono (isAvailable() falso: e' da li' che Chromium decide se usare la propria elaborazione) e nessun
# effetto di preprocessing deve essere agganciato alla registrazione COM.
grep -q 'EFFETTI: aec=0 ns=0' "$D/registrazione-com.txt" || problema "com: la piattaforma offre ancora AcousticEchoCanceler/NoiseSuppressor alle app ($(grep -o 'EFFETTI: .*' "$D/registrazione-com.txt" | head -n 1))"
grep -q -E '"(Acoustic Echo Canceler|Noise Suppression)"' "$D/audio-policy-com.txt" && problema "com: cancellazione d'eco o soppressione del rumore agganciate alla registrazione COM"
echo "== 5. SELinux e HAL"
sh "dmesg" >"$D/dmesg-finale.txt"
grep 'avc:' "$D/dmesg-finale.txt" "$D/logcat-mic.txt" "$D/logcat-com.txt" \
    | grep -E 'scontext=u:r:(chuwi_audio_volumi|hal_audio_default|audioserver):|tcontext=u:object_r:(chuwi_audio_volumi[a-z_]*|audio_device):' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-audio.txt" || true
if [ -s "$D/avc-audio.txt" ]; then
    problema "rifiuti SELinux che riguardano l'audio ($(wc -l <"$D/avc-audio.txt")): vedere avc-audio.txt"
    head -n 5 "$D/avc-audio.txt"
else
    echo "nessun rifiuto SELinux per audio"
fi
BUCHI=$(cat "$D/logcat-mic.txt" "$D/logcat-com.txt" | grep -c 'AHAL.*inserting [0-9]* frames of silence' || true)
echo "logcat HAL audio: 'inserting ... frames of silence' = $BUCHI"
[ "$BUCHI" -eq 0 ] || problema "l'HAL audio ha inserito silenzio al posto dei dati d'ingresso $BUCHI volte"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true

echo "== 6. Misura: quanto ogni registrazione segue l'originale"
for et in "${VIE[@]}"; do
    echo "-- $et"
    F=$D/$et.raw
    [ "$et" = dir ] && F=$D/dir.wav
    if [ ! -s "$F" ]; then
        problema "$et: nessun campione registrato"
        continue
    fi
    python3 -I "$MISURA" "$D/periodo.raw" "$F" >"$D/misura-$et.txt" 2>&1 || true
    cat "$D/misura-$et.txt"
    ESITO=$(grep '^ESITO:' "$D/misura-$et.txt" | tail -n 1)
    case $ESITO in
        'ESITO: SI') ;;
        *) problema "$et: la registrazione non segue l'originale (${ESITO#ESITO: NO })" ;;
    esac
done
RIEP="RIEPILOGO:"
for et in "${VIE[@]}"; do
    RIEP="$RIEP $et corr=$(sed -n 's/^CORR: //p' "$D/misura-$et.txt" 2>/dev/null) cali=$(sed -n 's/^CALI: //p' "$D/misura-$et.txt" 2>/dev/null) perdite=$(sed -n 's/^PERDITE: //p' "$D/misura-$et.txt" 2>/dev/null)%;"
done
echo "$RIEP" | tee "$D/riepilogo.txt"

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
