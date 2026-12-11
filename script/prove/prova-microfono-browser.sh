#!/usr/bin/env bash
# Prova del microfono NEL BROWSER con voce vera in QEMU (binario M5). Da lanciare sul server come nicfio, senza root, in
# background: nohup script/prove/prova-microfono-browser.sh > log/... &. Ultima riga: "MICROFONO BROWSER: SI" oppure
# "MICROFONO BROWSER: NO (<motivo>)". Porta adb dell'host: 5591 (QEMU_PORTA_ADB). Opzioni: --help, --stato.
#
# Perche': sul tablet vero le registrazioni di un'app Android (sorgenti MIC e VOICE_COMMUNICATION, prova-microfono-voce.sh
# e Segnalibro) si sentono bene, la nota vocale di WhatsApp Web registrata nel browser no (fondo schiacciato a zero tra le
# parole, livello quasi costante: elaborazione WebRTC del browser). Qui si apre dentro Android una pagina nostra
# (script/prove/microfono-browser/pagina.html) che con getUserMedia registra la stessa voce con tutto acceso (come
# WhatsApp: audio:true), tutto spento e ciascuno dei tre effetti (echoCancellation, noiseSuppression, autoGainControl) da
# solo, e rimanda al server l'audio grezzo (WAV PCM 16 bit da Web Audio, non opus). confronta.py misura ogni file
# (correlazione, cali, fondo nelle pause rispetto alla voce, variazione del livello) e confronta ogni via con "nulla".
#
# Metodo (come prova-microfono-voce.sh): HDA virtuale con ingresso dalla scheda ALSA Loopback del server (snd-aloop),
# dove ffmpeg suona IN TEMPO REALE un periodo di voce a ripetizione; QEMU lo registra da hw:Loopback,1,0. Una sola VM per
# tutte le voci: tra una voce e l'altra si riavvia solo ffmpeg. Voci iniettate (--voci, predefinite tutte):
#   sint         la frase sintetica di prova-microfono-voce.sh (flite + rumore da stanza, RMS 250);
#   sint-colpo   come sint, con davanti i primi 0,5 s di log/m4/debian-ambiente.wav (il colpo saturato e il DC che il
#                microfono digitale dà all'apertura, registrati da Debian sul tablet);
#   reale        la registrazione VERA del tablet (Segnalibro, diretto.wav, 48 kHz stereo, 10 s), con i difetti reali
#                del microfono digitale, fischio a ~20 kHz nel silenzio compreso;
#   reale-lp     come reale, con un passa-basso a 15 kHz (toglie il fischio, lascia il resto);
#   reale-colpo  come reale, con davanti il colpo di debian-ambiente.wav.
# Il confronto reale / reale-lp dice se conta il fischio; sint / sint-colpo e reale / reale-colpo se conta il colpo.
# Il browser e' Firefox (org.mozilla.firefox, GeckoView; R-A10 punto 1, prima Chromium). Il permesso del microfono: pm grant
# RECORD_AUDIO e, nel profilo di Firefox (solo build userdebug: adb root), un user.js con media.navigator.permission.disabled
# (getUserMedia senza richiesta) e le preferenze di autoplay (firefox-comune.sh). La pagina e' servita da un piccolo server python sul server e raggiunta
# come http://localhost:<porta> con "adb reverse" (contesto sicuro, nessun permesso di rete locale); i file tornano con POST.
#
# VERDETTO: per ogni voce la via "tutto" deve seguire l'originale quanto la via "nulla" (correlazione, cali, perdite, guadagno
# instabile: soglie in confronta.py). Il margine del guadagno instabile (GUAD_MARGINE_DB = 5 dB sopra "nulla") e'
# tarato sui dati di STR-62: build sane fino a 4,2 dB (media 2,2, 83 misure), colpo d'apertura grezzo 18,9 dB (dettagli in confronta.py). Il fondo abbassato nelle pause NON fa fallire la prova (la riduzione del rumore di
# WebRTC lo toglie anche su Linux: comportamento normale), si stampa soltanto. Dopo il rimedio M5 (filtro del colpo
# d'apertura nell'HAL) attese: sint, sint-colpo(*), reale, reale-lp a SI; reale-colpo resta NO perche' li' il colpo e'
# iniettato a flusso GIA' APERTO (torna a ogni ripetizione del periodo), non all'apertura del dispositivo: il filtro agisce
# solo all'apertura, quindi quella voce non e' un difetto del rimedio. (*) idem per sint-colpo, ma meno violento.
#
# LIMITI (dichiarati): (1) in QEMU il colpo non nasce all'apertura del dispositivo, come sul tablet: il colpo iniettato
# torna a ogni ripetizione del periodo, in un punto qualsiasi della registrazione, quindi non prova l'effetto "colpo
# all'apertura sul primo guadagno dell'AGC", solo la reazione al colpo a flusso gia' aperto; (2) la scheda audio e' una
# HDA virtuale a 44,1 kHz (la voce a 48 kHz viene portata a 44,1 kHz dal plugin ALSA): il fischio a 20 kHz c'e' ancora, ma
# attraversa un ricampionamento in piu'; (3) la prova nel browser in QEMU gira senza il modo "comunicazione" di Android
# (getUserMedia usa la sorgente predefinita dell'AudioRecord del browser), e senza riproduzione in corso: l'AEC di WebRTC non ha un riferimento da
# cancellare, come in una nota vocale; (4) la CPU del tablet e quella del server sono diverse (tempi dei blocchi).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_BROWSER_LOG:-$LAVORO/log}
NOME=prova-microfono-browser
STATO=$LOG/$NOME.stato
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck source=loopback-comune.sh
source "$AQUI/loopback-comune.sh"
# stessi file di lavoro/tablet-17/prodotti (verificato con cmp), che pero' non ha super.img: serve la cartella della build
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5591}
AVVIO_QEMU=${AVVIO_QEMU:-$AQUI/avvio-qemu.sh}
MISURA=${MISURA_VOCE:-$AQUI/misura-voce.py}
PAGINA_DIR=$AQUI/microfono-browser
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
# R-A8: il browser dell'immagine e' Firefox ufficiale (R-A10: la prova non apre piu' Chromium)
PKG=${MICROFONO_BROWSER_PKG:-org.mozilla.firefox}
# shellcheck source=firefox-comune.sh
source "$AQUI/firefox-comune.sh"
VOCE_REALE_WAV=${VOCE_REALE_WAV:-$LAVORO/log/scatola-nera-20261205-0924/avvio-0001-20261205-082106/segnalibro-1/diretto.wav}
COLPO_WAV=${COLPO_WAV:-$LAVORO/log/m4/debian-ambiente.wav}
COLPO_MS=500
FRASE=${FRASE_PROVA:-"Hello. This is a test of the tablet microphone. One, two, three, four, five, six, seven, eight, nine, ten. Please say something clear and loud, so that every word can be understood."}

usage() {
    cat <<'EOS'
uso: prova-microfono-browser.sh [--prodotti <cartella>] [--voci a,b,..] [--sec N] [--modo seq|par] [--varianti a,b,..]
     prova-microfono-browser.sh --stato
     prova-microfono-browser.sh --help

Apre in Firefox dentro Android (QEMU) una pagina che registra con getUserMedia la voce iniettata nella scheda audio
virtuale con tutta l'elaborazione accesa (come WhatsApp Web), tutta spenta e con ciascuno degli effetti da solo, e misura
i file grezzi (vedere l'intestazione dello script). Ultima riga: MICROFONO BROWSER: SI/NO (motivo).
  --prodotti DIR    prodotti della build, in sola lettura (predefinito: aosp/out/target/product/chuwiandroid_x86_64, uguale a tablet-17)
  --voci LISTA      voci iniettate, fra sint, sint-colpo, reale, reale-lp, reale-colpo (predefinito: sint, reale, reale-lp; le voci con il colpo a flusso aperto solo a richiesta)
  --sec N           secondi per variante (predefinito 12: piu' di un periodo di voce, per vedere anche la ripetizione)
  --modo seq|par    una variante dopo l'altra (predefinito) oppure tutte insieme, ognuna col suo getUserMedia
  --varianti LISTA  varianti della pagina (predefinito: tutto,nulla,aec,ns,agc)
  --voce-extra NOME=FILE.raw  aggiunge una voce (PCM 16 bit stereo 44100 Hz, un periodo; ripetibile). Con "grezzo" nel nome
                    i primi 1,5 s (colpo e coda) non contano nella misura. Serve per provare, per esempio, l'uscita
                    del filtro dell'HAL (script/prove/filtro-apertura/) in ingresso al browser
Porta adb della VM: 5591 (QEMU_PORTA_ADB). Registro, file registrati e misure: log/prova-microfono-browser-<data>/.
La pagina si usa anche a mano: server.py <cartella> <porta> serve pagina.html; un tocco su "Registra".
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
FINALE_FATTO=0
PRIMA_ACCESA=0
FEEDER=
rilascia() { loopback_rilascia; } # ferma ffmpeg e la VM, aspetta la scheda libera; si puo' chiamare piu' volte
finale() { # $1 = SI | NO (motivo); prima rilascia la scheda Loopback, poi scrive la riga finale e lo stato
    rilascia
    echo "MICROFONO BROWSER: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
    FINALE_FATTO=1
}

PRODOTTI=$PRODOTTI_PREDEFINITI
# Firefox: le voci con il colpo iniettato a flusso aperto restano selezionabili (--voci) ma non sono di serie: AGC e riduzione
# del rumore di Firefox reagiscono al colpo con cali e perdite (come gia' reale-colpo con Chromium), non e' un difetto dell'HAL
VOCI=sint,reale,reale-lp
# soglie di correlazione per Firefox (vedere confronta.py): la sua elaborazione allontana la registrazione dall'originale
# piu' di quella di Chromium (sint 0,80, reale 0,85-0,89 contro 0,98-0,99 di 'nulla' e 'dir'); cali, perdite e guadagno restano rigidi.
# La via 'nulla' (senza elaborazione) ha soglie assolute sempre: correlazione >= 0,90 e perdite <= 3% (confronta.py)
CORR_MINIMA=${MICROFONO_BROWSER_CORR_MINIMA:-0.65}
MARGINE_CORR=${MICROFONO_BROWSER_MARGINE_CORR:-0.30}
SEC=12
MODO=seq
VARIANTI=tutto,nulla,aec,ns,agc
EXTRA=() # voci in piu' date dall'utente: NOME=FILE.raw (PCM 16 bit stereo 44100 Hz, un periodo; "grezzo" nel nome = colpo da escludere dalla misura)
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --voce-extra)
            [ $# -ge 2 ] && [[ "$2" == *=* ]] || { echo "prova-microfono-browser.sh: --voce-extra vuole NOME=FILE.raw" >&2; exit 2; }
            EXTRA+=("$2"); shift 2 ;;
        --prodotti | --voci | --sec | --modo | --varianti)
            [ $# -ge 2 ] || { echo "prova-microfono-browser.sh: manca il valore di $1" >&2; exit 2; }
            case $1 in
                --prodotti) PRODOTTI=$2 ;; --voci) VOCI=$2 ;; --sec) SEC=$2 ;; --modo) MODO=$2 ;; --varianti) VARIANTI=$2 ;;
            esac
            shift 2 ;;
        *) echo "prova-microfono-browser.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
case $MODO in seq | par) ;; *) echo "prova-microfono-browser.sh: --modo vuole seq o par" >&2; exit 2 ;; esac

[ -n "$ADB" ] || { echo "MICROFONO BROWSER: NO (adb non trovato)"; exit 1; }
[ -d "$PRODOTTI" ] || { echo "MICROFONO BROWSER: NO (cartella dei prodotti non trovata: $PRODOTTI)"; exit 1; }
[ -f "$PAGINA_DIR/pagina.html" ] || { echo "MICROFONO BROWSER: NO (manca $PAGINA_DIR/pagina.html)"; exit 1; }
command -v ffmpeg >/dev/null || { echo "MICROFONO BROWSER: NO (manca ffmpeg con il filtro flite per sintetizzare la voce)"; exit 1; }
# server condiviso con Remotix: si lavora a un progetto alla volta; se c'e' qualcosa di Remotix acceso ci si ferma
if pgrep -af -i remotix | grep -v -e pgrep -e "$NOME" >/dev/null; then
    echo "MICROFONO BROWSER: NO (c'e' qualcosa di Remotix acceso sul server: non lo spengo, avvisare l'utente)"
    exit 1
fi
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"

SERVER_PID=
PORTA_WEB=
SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
pulizia() {
    local rc=$?
    set +e
    [ -z "$SERVER_PID" ] || kill "$SERVER_PID" 2>/dev/null
    if [ "$PRIMA_ACCESA" = 1 ]; then
        sh "am force-stop $PKG" >/dev/null 2>&1
        [ -z "$PORTA_WEB" ] || A reverse --remove "tcp:$PORTA_WEB" >/dev/null 2>&1
    fi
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
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

# tocca_testo <espressione>: se sullo schermo c'e' un elemento con quel testo (uiautomator dump) lo tocca
tocca_testo() {
    sh "uiautomator dump /sdcard/ui-prova.xml" >/dev/null 2>&1 || return 1
    local xy
    xy=$(sh "cat /sdcard/ui-prova.xml" | python3 -I -c '
import re, sys
rx = re.compile(sys.argv[1], re.I)
for m in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    n = m.group(0)
    t = re.search(r" text=\"([^\"]*)\"", n)
    b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
    if t and b and rx.fullmatch(t.group(1).replace("&apos;", "\u0027")):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break' "$1") || return 1
    [ -n "$xy" ] || return 1
    echo "tocco '$1' in $xy"
    sh "input tap $xy" >/dev/null 2>&1
}

echo "== 0. Voci da iniettare (44100 Hz stereo s16le) in $D/voce-*.raw"
# frase sintetica con rumore da stanza: stessa costruzione di prova-microfono-voce.sh
printf '%s\n' "$FRASE" >"$D/frase.txt"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "flite=textfile=$D/frase.txt:voice=slt" -ar 44100 -ac 2 -f s16le "$D/sint-grezza.raw" \
    || { finale "NO (ffmpeg/flite non ha sintetizzato la frase)"; exit 1; }
python3 -I - "$D/sint-grezza.raw" "$D/voce-sint.raw" "${RUMORE_RMS:-250}" <<'PYEOF'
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
print("sint: %.1f s, picco originale %d -> 20000, rumore RMS %.0f" % (len(o) / 2 / 44100, picco, rms_rumore))
PYEOF
if [ -f "$COLPO_WAV" ]; then
    ffmpeg -hide_banner -loglevel error -y -t 0.5 -i "$COLPO_WAV" -ar 44100 -ac 2 -f s16le "$D/colpo.raw"
    cat "$D/colpo.raw" "$D/voce-sint.raw" >"$D/voce-sint-colpo.raw"
else
    echo "AVVISO: manca $COLPO_WAV: niente voci con il colpo"
fi
if [ -f "$VOCE_REALE_WAV" ]; then
    ffmpeg -hide_banner -loglevel error -y -i "$VOCE_REALE_WAV" -ar 44100 -ac 2 -f s16le "$D/voce-reale.raw"
    ffmpeg -hide_banner -loglevel error -y -i "$VOCE_REALE_WAV" -af "lowpass=f=15000,lowpass=f=15000,lowpass=f=15000" -ar 44100 -ac 2 -f s16le "$D/voce-reale-lp.raw"
    [ ! -f "$D/colpo.raw" ] || cat "$D/colpo.raw" "$D/voce-reale.raw" >"$D/voce-reale-colpo.raw"
else
    echo "AVVISO: manca $VOCE_REALE_WAV: niente voci reali"
fi
for e in "${EXTRA[@]}"; do
    [ -f "${e#*=}" ] || { finale "NO (--voce-extra: manca ${e#*=})"; exit 1; }
    cp "${e#*=}" "$D/voce-${e%%=*}.raw"
    VOCI="$VOCI,${e%%=*}"
done
VOCI_OK=()
for v in ${VOCI//,/ }; do
    if [ -s "$D/voce-$v.raw" ]; then VOCI_OK+=("$v"); else echo "AVVISO: voce '$v' non disponibile: saltata"; fi
done
[ ${#VOCI_OK[@]} -gt 0 ] || { finale "NO (nessuna voce da iniettare)"; exit 1; }
ls -l "$D"/voce-*.raw | sed 's/^/  /'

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

# suona_voce <nome>: riavvia ffmpeg con il periodo di quella voce (in tempo reale, a ripetizione)
suona_voce() {
    [ -z "$FEEDER" ] || { loopback_ferma_feeder "$FEEDER"; FEEDER=; sleep 1; }
    ffmpeg -hide_banner -loglevel error -re -stream_loop -1 -f s16le -ar 44100 -ac 2 -i "$D/voce-$1.raw" -f alsa hw:Loopback,0,0 >"$D/ffmpeg-loopback-$1.txt" 2>&1 &
    FEEDER=$!
    sleep 2
    kill -0 $FEEDER 2>/dev/null || { finale "NO (ffmpeg non riesce a suonare su hw:Loopback,0,0: $(tail -n 1 "$D/ffmpeg-loopback-$1.txt"))"; exit 1; }
}

echo "== 1. VM con scheda HDA virtuale (ingresso dalla scheda Loopback)"
suona_voce "${VOCI_OK[0]}"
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
echo "pacchetto browser: $(sh "pm list packages $PKG")"
sh "pm list packages $PKG" | grep -q "$PKG" || { finale "NO (il browser $PKG non e' nell'immagine)"; exit 1; }
echo "versione: $(sh "dumpsys package $PKG" | sed -n 's/.*versionName=//p' | head -n 1)"
sh "pm grant $PKG android.permission.RECORD_AUDIO" >"$D/grant.txt" || true
sh "dumpsys package $PKG" | grep -E 'RECORD_AUDIO' | head -n 2 | sed 's/^/  /'
# preferenze nel profilo di Firefox (permesso di getUserMedia e autoplay senza tocchi a mano)
firefox_prefs_scrivi sh "$PKG" >"$D/prefs-firefox.txt" 2>&1 || { cat "$D/prefs-firefox.txt"; finale "NO ($(tail -n 1 "$D/prefs-firefox.txt"))"; exit 1; }
cat "$D/prefs-firefox.txt"
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME; settings put global stay_on_while_plugged_in 7" >/dev/null || true
sh "am force-stop $PKG" >/dev/null || true

# misura_voce <nome>: serve la pagina, la apre nel browser, aspetta la fine della serie
registra_voce() {
    local v=$1 V=$D/$1 colpo=0
    mkdir -p "$V"
    case $v in *colpo) colpo=$COLPO_MS ;; *grezzo) colpo=1500 ;; esac
    suona_voce "$v"
    PORTA_WEB=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
    python3 -I "$PAGINA_DIR/server.py" "$V" "$PORTA_WEB" >"$V/server.log" 2>&1 &
    SERVER_PID=$!
    sleep 1
    A reverse "tcp:$PORTA_WEB" "tcp:$PORTA_WEB" >"$V/reverse.txt" 2>&1 || problema "$v: adb reverse non riuscito ($(cat "$V/reverse.txt"))"
    local url="http://localhost:$PORTA_WEB/pagina.html?auto=1&id=$v&sec=$SEC&modo=$MODO&var=$VARIANTI"
    echo "== voce $v: $url"
    sh "logcat -b all -c" >/dev/null 2>&1 || true
    sh "am force-stop $PKG" >/dev/null || true
    sh "am start -W -a android.intent.action.VIEW -d '$url' -p $PKG" >"$V/am-start.txt" 2>&1 || true
    local n_var=$(echo "$VARIANTI" | tr ',' '\n' | wc -l)
    local massimo=$(( n_var * (SEC + 6) + 90 )) t=0 finita=0 t_log=-1 n_dump=0
    while [ $t -lt $massimo ]; do
        sleep 5
        t=$((t + 5))
        # STR-62: fotografia del flusso di cattura MENTRE Firefox registra (audio flinger: thread e tracce d'ingresso; policy: input
        # attivi, mixPort, profilo, dispositivo): una a ~5 s e una a ~20 s da quando la pagina ha cominciato a scrivere
        if [ -s "$V/pagina.log" ]; then
            [ $t_log -ge 0 ] || t_log=$t
            if { [ $n_dump -eq 0 ] && [ $((t - t_log)) -ge 4 ]; } || { [ $n_dump -eq 1 ] && [ $((t - t_log)) -ge 20 ]; }; then
                n_dump=$((n_dump + 1))
                sh "dumpsys media.audio_flinger" >"$V/audio-flinger-in-registrazione-$n_dump.txt" 2>&1 || true
                sh "dumpsys media.audio_policy" >"$V/audio-policy-in-registrazione-$n_dump.txt" 2>&1 || true
            fi
        fi
        [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:$PORTA_WEB/serie-finita" || true)" = 200 ] && { finita=1; break; }
        # finestre del primo avvio di Firefox, finche' la pagina non ha ancora scritto nulla
        if [ $t -le 90 ] && [ ! -s "$V/pagina.log" ]; then
            tocca_testo "$FIREFOX_RE_PULSANTI" || true
        fi
    done
    sh "logcat -d -b all" >"$V/logcat.txt" 2>&1 || true
    A exec-out screencap -p >"$V/schermata.png" 2>/dev/null || true
    sh "am force-stop $PKG" >/dev/null || true
    A reverse --remove "tcp:$PORTA_WEB" >/dev/null 2>&1 || true
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
    SERVER_PID=
    PORTA_WEB=
    sed 's/^/   | /' "$V/pagina.log" 2>/dev/null | grep -E 'ERRORE|RIMANDO|impostazioni effettive|AudioContext|FINE ' | head -n 20 || true
    [ "$finita" = 1 ] || { problema "$v: la pagina non ha finito la serie in $massimo s (vedere $V/pagina.log e la schermata)"; return 0; }
    # controllo DIR: 10 s direttamente da ALSA (tinycap), senza HAL ne' browser: quanto e' fedele il banco con questa voce
    local dir=
    if [ -n "$(sh "ls /vendor/bin/tinycap /system/bin/tinycap 2>/dev/null")" ]; then
        sh "tinycap /data/local/tmp/dir.wav -D 0 -d 0 -c 2 -r 48000 -b 16 -T 10" >"$V/tinycap.txt" || true
        A exec-out "cat /data/local/tmp/dir.wav" >"$V/dir.wav" 2>/dev/null || true
        [ -s "$V/dir.wav" ] && dir="--dir $V/dir.wav"
    fi
    python3 -I "$PAGINA_DIR/confronta.py" "$D/voce-$v.raw" "$V" "$v" --colpo-ms "$colpo" --misura "$MISURA" --varianti "$VARIANTI" --corr-minima "$CORR_MINIMA" --margine-corr "$MARGINE_CORR" $dir >"$V/misure.txt" 2>&1 || true
    sed 's/^/   /' "$V/misure.txt"
    local verdetto
    verdetto=$(grep '^VERDETTO:' "$V/misure.txt" | tail -n 1)
    case $verdetto in
        'VERDETTO: SI') ;;
        *) problema "$v: ${verdetto:-nessun verdetto} (effetti: $(sed -n 's/^EFFETTI CHE ROVINANO: //p' "$V/misure.txt"))" ;;
    esac
}

for v in "${VOCI_OK[@]}"; do registra_voce "$v"; done

echo "== SELinux e HAL (tutte le voci)"
sh "dmesg" >"$D/dmesg-finale.txt"
sh "dumpsys media.audio_policy" >"$D/audio-policy-finale.txt" || true   # STR-62: serve a capire i giri instabili (dispositivi d'ingresso disponibili)
cat "$D"/*/logcat.txt "$D/dmesg-finale.txt" 2>/dev/null | grep 'avc:' | grep -E 'scontext=u:r:(hal_audio_default|audioserver|chuwi_audio_volumi|untrusted_app[a-z_0-9]*|chromium[a-z_]*):|tcontext=u:object_r:audio_device:' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-audio.txt" || true
if [ -s "$D/avc-audio.txt" ]; then
    echo "rifiuti SELinux che riguardano audio o browser ($(wc -l <"$D/avc-audio.txt")): vedere avc-audio.txt (informativo)"
    head -n 5 "$D/avc-audio.txt"
else
    echo "nessun rifiuto SELinux per audio o browser"
fi
BUCHI=$(cat "$D"/*/logcat.txt | grep -c 'AHAL.*inserting [0-9]* frames of silence' || true)
echo "logcat HAL audio: 'inserting ... frames of silence' = $BUCHI"
[ "$BUCHI" -eq 0 ] || problema "l'HAL audio ha inserito silenzio al posto dei dati d'ingresso $BUCHI volte"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true

echo "== Riepilogo: via (colonne) per voce (righe): corr / cali / fondo_dB / guad_std_dB"
python3 -I - "$D" "$VARIANTI" "${VOCI_OK[@]}" <<'PYEOF' | tee "$D/riepilogo.txt"
import os, sys
d, varianti = sys.argv[1], ["dir"] + sys.argv[2].split(",")
voci = sys.argv[3:]
print("%-12s" % "voce" + "".join("%-26s" % v for v in varianti))
for v in voci:
    righe = {}
    try:
        for r in open(os.path.join(d, v, "misure.txt")):
            if r.startswith("RIGA|"):
                p = r.rstrip("\n").split("|")
                righe[p[1]] = "%s/%s/%s/%s" % (p[2], p[3], p[5], p[7])
    except OSError:
        pass
    print("%-12s" % v + "".join("%-26s" % righe.get(x, "-") for x in varianti))
PYEOF

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
