#!/usr/bin/env bash
# Prova in isolamento del binario 3-C, passo 3.3-a (audio: altoparlanti). Da lanciare sul server come nicfio,
# senza root. Ultima riga: "AUDIO: SI" oppure "AUDIO: NO (<motivo>)". Porta adb dell'host: 5588 (QEMU_PORTA_ADB).
#
# Metodo: la VM ha una scheda audio HDA virtuale (intel-hda + hda-output, la stessa famiglia di controller del
# tablet) la cui uscita QEMU registra su un file wav (-audiodev wav). Un'app di prova (ProvaAudio) suona un
# tono di 440 Hz con AudioTrack, cioe' passando da audioserver, dall'HAL audio e da ALSA, come ogni app. Il
# file registrato dice se il suono e' davvero uscito. Android, HAL, kernel e SELinux sono quelli dei prodotti.
#
# Controlli (il primo che fallisce non ferma gli altri; tutti i problemi finiscono nel motivo):
#   1. kernel: nessun "Cannot probe codecs" nel registro; la scheda esiste in /proc/asound/cards, con il suo
#      codec (/proc/asound/card0/codec#0) e il nodo /dev/snd/controlC0;
#   2. i driver dei codec HDA sono caricati TUTTI (snd_hda_codec_generic, alc269, conexant, hdmi, ...: li porta
#      il softdep di snd_hda_intel, kernel/prepara-per-aosp.sh), non solo quello della scheda;
#   3. il servizio chuwi-audio-volumi gira e ha impostato almeno un comando acceso (Playback Switch) e un
#      volume (Playback Volume), con la rilettura confermata, nella scheda 0 (lo dice la proprieta'
#      vendor.chuwi.audio.volumi);
#   4. l'app di prova suona il tono (AudioTrack inizializzata, campioni scritti, nessun errore);
#   5. il file wav registrato NON e' silenzio: picco e RMS misurati a finestre di 100 ms; e il tono e'
#      quello suonato (circa 440 Hz, dal conteggio dei passaggi per lo zero nella finestra piu' forte);
#   3b. (patch audio 0005) l'HAL ha scelto la scheda attesa (vendor.chuwi.audio.scheda) e la policy espone o no il
#      microfono interno come atteso; le varianti si danno con PROVA_AUDIO_* (vedere sotto e prova-scelta-scheda.sh);
#   6. nessun rifiuto SELinux (avc) per il servizio dei volumi ne' per i nodi /dev/snd di HAL e audioserver.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_AUDIO_LOG:-$LAVORO/log}
NOME=prova-audio
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
STRUMENTI=$LAVORO/lavoro/3-C/strumenti
PORTA=${QEMU_PORTA_ADB:-5588}
# Varianti per prova-scelta-scheda.sh (patch audio 0005, scelta della scheda ALSA nell'HAL); i predefiniti sono la prova di sempre.
#   PROVA_AUDIO_DISPOSITIVI  dispositivi QEMU del guest ("@WAV@" = file wav dell'uscita, "@WAVUSB@" = file wav di una scheda usb-audio); predefinito: intel-hda + hda-output
#   PROVA_AUDIO_SCHEDA       numero della scheda ALSA che l'HAL deve scegliere (predefinito 0)
#   PROVA_AUDIO_ATTESO       valore atteso di vendor.chuwi.audio.scheda (<scheda>:<dev riproduzione>:<dev cattura>); predefinito 0:0:-1
#   PROVA_AUDIO_MIC          si | no: la policy deve offrire (si) o no il microfono interno "Built-In Mic"; predefinito no
#   PROVA_AUDIO_TONO         hda (predefinito) | usb: con una scheda USB collegata dall'avvio la policy (R-A11) manda il suono
#                            alla scheda USB: il tono si misura sul wav di usb-audio ("@WAVUSB@" nei dispositivi), non su quello della HDA
#   QEMU_CMDLINE             parametri in piu' per il kernel (es. snd_hda_intel.index=1)
DISPOSITIVI=${PROVA_AUDIO_DISPOSITIVI:--device intel-hda,id=chuwihda -device hda-output,bus=chuwihda.0,audiodev=chuwiwav}
SCHEDA=${PROVA_AUDIO_SCHEDA:-0}
ATTESO=${PROVA_AUDIO_ATTESO:-0:0:-1}
MIC=${PROVA_AUDIO_MIC:-no}
TONO=${PROVA_AUDIO_TONO:-hda}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)

usage() {
    cat <<'EOS'
uso: prova-audio.sh [--prodotti <cartella>] [--strumenti <cartella>]
     prova-audio.sh --compila
     prova-audio.sh --stato
     prova-audio.sh --help

Prova del passo 3.3-a (altoparlanti) in QEMU con una scheda HDA virtuale registrata su file (vedere
l'intestazione dello script per il metodo e i controlli).
  --prodotti DIR     prodotti della build, in sola lettura, da avviare in QEMU
                     (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --strumenti DIR    dove sta ProvaAudio.apk (predefinito: /media/CHUWI-ANDROID/lavoro/3-C/strumenti)
  --compila          costruisce l'app di prova passando dalla coda delle build e la copia in <strumenti>;
                     toglie la copia lasciata in out/target/product/*/system/app (altrimenti finirebbe
                     nelle immagini). Poi si lancia la prova.
Porta adb della VM: 5588 (QEMU_PORTA_ADB). Registro e wav: /media/CHUWI-ANDROID/log/prova-audio-<data>/.
Stato: log/prova-audio.stato.
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "AUDIO: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
COMPILA=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-audio.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --strumenti) [ $# -ge 2 ] || { echo "prova-audio.sh: manca il valore di --strumenti" >&2; exit 2; }; STRUMENTI=$2; shift 2 ;;
        --compila) COMPILA=1; shift ;;
        *) echo "prova-audio.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

if [ "$COMPILA" = 1 ]; then
    mkdir -p "$STRUMENTI"
    PRODOTTO_OUT=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
    "$LAVORO/script/coda-build.sh" 3C-strumenti -- bash -c "
        set -e
        cd $LAVORO/aosp && source build/envsetup.sh >/dev/null && lunch chuwiandroid_x86_64-aosp_current-userdebug >/dev/null
        m -j8 ProvaAudio
        cp \$(find out/soong/.intermediates -name ProvaAudio.apk -path '*vendor/chuwiandroid/audio*' | head -n 1) $STRUMENTI/ProvaAudio.apk
        rm -rf $PRODOTTO_OUT/system/app/ProvaAudio
        ls -l $STRUMENTI
    "
    exit $?
fi

[ -n "$ADB" ] || { echo "AUDIO: NO (adb non trovato)"; exit 1; }
[ -f "$STRUMENTI/ProvaAudio.apk" ] || { echo "AUDIO: NO (manca $STRUMENTI/ProvaAudio.apk: lanciare prova-audio.sh --compila)"; exit 1; }
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
WAV=$D/uscita.wav
stato "IN CORSO"

PRIMA_ACCESA=0
pulizia() {
    set +e
    if [ "$PRIMA_ACCESA" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1
    fi
}
trap pulizia EXIT

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
# sempre riuscita: il codice d'uscita del comando remoto non interessa (set -e / pipefail)
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

echo "== 0. VM con scheda HDA virtuale registrata su $WAV"
PRIMA_ACCESA=1
DISPOSITIVI_RISOLTI=${DISPOSITIVI//@WAV@/$WAV}; DISPOSITIVI_RISOLTI=${DISPOSITIVI_RISOLTI//@WAVUSB@/$D/usb.wav}
QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="-audiodev wav,id=chuwiwav,path=$WAV ${DISPOSITIVI_RISOLTI}" \
    "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
ULTIMA=$(tail -n 1 "$D/avvio-qemu.txt")   # su variabile, poi si cerca: niente "| grep -q" sotto pipefail (SIGPIPE, STR-35)
if ! grep -q '^AVVIO: SI' <<<"$ULTIMA"; then
    finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"
    exit 1
fi
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
if [ "$(sh getprop sys.boot_completed)" != 1 ]; then
    finale "NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi
# da root: con SELinux in enforcing la shell di adb non puo' leggere dmesg ne' /proc/asound
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce)"
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"

echo "== 1. Scheda e codec nel kernel"
sh "dmesg" >"$D/dmesg.txt"
sh "cat /proc/asound/cards" >"$D/asound-cards.txt"
sh "cat /proc/asound/card$SCHEDA/codec#0 | head -n 12" >"$D/codec0.txt"
sh "ls -lZ /dev/snd" >"$D/dev-snd.txt"
grep -i -E 'snd_hda_intel|hda' "$D/dmesg.txt" | head -n 20 >"$D/dmesg-hda.txt" || true
if grep -q 'Cannot probe codecs' "$D/dmesg.txt"; then
    problema "il kernel dice 'Cannot probe codecs, giving up' (il controller HDA e' partito prima dei driver dei codec)"
fi
grep -E "^ *$SCHEDA " "$D/asound-cards.txt" >/dev/null 2>&1 || problema "la scheda $SCHEDA non e' in /proc/asound/cards ($(tr '\n' ' ' <"$D/asound-cards.txt"))"
grep -q '^Codec:' "$D/codec0.txt" || problema "/proc/asound/card$SCHEDA/codec#0 senza codec"
grep -q "controlC$SCHEDA" "$D/dev-snd.txt" || problema "manca /dev/snd/controlC$SCHEDA"
grep -q "pcmC${SCHEDA}D0p" "$D/dev-snd.txt" || problema "manca /dev/snd/pcmC${SCHEDA}D0p (uscita analogica sulla scheda $SCHEDA)"
cat "$D/asound-cards.txt"
head -n 3 "$D/codec0.txt"

echo "== 2. Driver dei codec HDA caricati"
sh "lsmod" >"$D/lsmod.txt"
NCODEC=$(grep -c '^snd_hda_codec_' "$D/lsmod.txt" || true)
echo "moduli snd_hda_codec_* caricati: $NCODEC"
if sh "ls /vendor/lib/modules" | grep -q '^snd-hda-codec-alc269.ko'; then
    for m in snd_hda_codec_generic snd_hda_codec_alc269 snd_hda_codec_conexant snd_hda_codec_hdmi; do
        grep -q "^$m " "$D/lsmod.txt" || problema "il driver $m non e' caricato (softdep di snd_hda_intel)"
    done
else
    echo "(i prodotti non hanno i driver dei codec HDA come moduli: controllo saltato)"
fi

echo "== 3. Servizio dei volumi"
sh "pidof chuwi-audio-volumi" | grep -q '^[0-9][0-9]*$' || problema "il servizio chuwi-audio-volumi non gira"
# l'esito sta nella proprieta' vendor.chuwi.audio.volumi, "<scheda>:<scritti>/<confermati>" per scheda (logcat perde i
# messaggi dei primi secondi di avvio, quando il servizio fa il suo lavoro: lo si legge solo come informazione)
VOLUMI=$(sh "getprop vendor.chuwi.audio.volumi")
echo "vendor.chuwi.audio.volumi = '$VOLUMI'"
echo "$VOLUMI" >"$D/volumi.txt"
sh "logcat -d -b all -s chuwi-audio-volumi:V" | grep -v '^---' >"$D/volumi-logcat.txt" || true
SCHEDA0=$(echo "$VOLUMI" | tr ' ' '\n' | sed -n "s/^$SCHEDA://p" | head -n 1)
if [ -z "$SCHEDA0" ]; then
    problema "il servizio non ha pubblicato nessun esito per la scheda $SCHEDA (proprieta' vendor.chuwi.audio.volumi = '$VOLUMI')"
else
    SCRITTI0=${SCHEDA0%%/*}
    CONFERMATI0=${SCHEDA0##*/}
    [ "$SCRITTI0" -ge 2 ] 2>/dev/null || problema "scheda $SCHEDA: il servizio ha impostato solo $SCRITTI0 comandi (attesi almeno un Playback Switch e un Playback Volume)"
    [ "$SCRITTI0" = "$CONFERMATI0" ] || problema "scheda $SCHEDA: $SCRITTI0 comandi scritti ma solo $CONFERMATI0 confermati alla rilettura"
fi

echo "== 3b. Scelta della scheda nell'HAL (patch audio 0005)"
# l'HAL pubblica la sua scelta in vendor.chuwi.audio.scheda; la policy e' fissa ma l'HAL toglie il microfono se la scheda non ha cattura
SCELTA=$(sh "getprop vendor.chuwi.audio.scheda")
echo "vendor.chuwi.audio.scheda = '$SCELTA' (atteso '$ATTESO')"
echo "$SCELTA" >"$D/scelta-scheda.txt"
sh "logcat -d -b all -s AHAL_AlsaSelection:V" | grep -v '^---' >"$D/scelta-logcat.txt" || true
cat "$D/scelta-logcat.txt"
[ "$SCELTA" = "$ATTESO" ] || problema "l'HAL ha scelto '$SCELTA' invece di '$ATTESO' (vendor.chuwi.audio.scheda)"
sh "dumpsys media.audio_policy" >"$D/audio-policy.txt" || true
# un dump vuoto o monco non deve far passare lo scenario senza microfono: l'altoparlante deve comparire sempre
NSPK=$(grep -c 'Speaker' "$D/audio-policy.txt" || true)
echo "voci 'Speaker' in dumpsys media.audio_policy: $NSPK (atteso almeno 1)"
[ "$NSPK" -gt 0 ] || problema "dumpsys media.audio_policy vuoto o senza 'Speaker': i controlli sul microfono non valgono"
NMIC=$(grep -c 'Built-In Mic' "$D/audio-policy.txt" || true)
echo "voci 'Built-In Mic' in dumpsys media.audio_policy: $NMIC (microfono atteso: $MIC)"
if [ "$MIC" = si ]; then
    [ "$NMIC" -gt 0 ] || problema "il microfono interno doveva essere esposto e non lo e'"
else
    [ "$NMIC" -eq 0 ] || problema "il microfono interno non doveva essere esposto (scheda senza cattura) e c'e'"
    NCUFFIE=$(grep -c 'Wired Headset Mic' "$D/audio-policy.txt" || true)
    echo "voci 'Wired Headset Mic' in dumpsys media.audio_policy: $NCUFFIE (atteso 0: scheda senza cattura)"
    [ "$NCUFFIE" -eq 0 ] || problema "il microfono delle cuffie non doveva essere esposto (scheda senza cattura) e c'e'"
    # mixPort d'ingresso ("primary input", "mmap_no_irq_in"): senza sorgenti l'HAL li toglie con le loro rotte
    NINGRESSI=$(grep -cE 'primary input|mmap_no_irq_in' "$D/audio-policy.txt" || true)
    echo "voci di ingresso ('primary input', 'mmap_no_irq_in'): $NINGRESSI (atteso 0)"
    [ "$NINGRESSI" -eq 0 ] || problema "restano mixPort d'ingresso senza microfono ($NINGRESSI voci)"
fi

echo "== 4. Suono"
if A install -r "$STRUMENTI/ProvaAudio.apk" >"$D/install.txt" 2>&1; then
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    # volume multimediale alto, perche' la misura abbia un buon margine sul silenzio (il predefinito di Android e' a meta' scala)
    sh "cmd media_session volume --stream 3 --set 12" >/dev/null || true
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n org.chuwiandroid.provaaudio/.ProvaAudioActivity" >/dev/null || true
    sleep 12
    sh "logcat -d -s ProvaAudio:I" >"$D/suono.txt"
    grep -v '^---' "$D/suono.txt" || true
    grep -q 'TRACCIA: stato=1' "$D/suono.txt" || problema "AudioTrack non inizializzata (audioserver o HAL senza uscita)"
    SCRITTI=$(sed -n 's/.*SCRITTI: *//p' "$D/suono.txt" | head -n 1)
    [ -n "$SCRITTI" ] && [ "$SCRITTI" -gt 0 ] 2>/dev/null || problema "scrittura dei campioni non riuscita (SCRITTI: ${SCRITTI:-nessuno})"
    grep -q 'FINE: ok' "$D/suono.txt" || problema "l'app di prova non e' arrivata alla fine"
    sh "dumpsys media.audio_flinger" >"$D/audio-flinger.txt" || true
else
    problema "installazione di ProvaAudio non riuscita ($(tail -n 1 "$D/install.txt"))"
fi

echo "== 5. SELinux e processi"
sh "logcat -d -b all" >"$D/logcat.txt" || true
sh "dmesg" >"$D/dmesg-finale.txt"
grep 'avc:' "$D/dmesg-finale.txt" "$D/logcat.txt" \
    | grep -E 'scontext=u:r:(chuwi_audio_volumi|hal_audio_default|audioserver):|tcontext=u:object_r:(chuwi_audio_volumi[a-z_]*|audio_device):' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-audio.txt" || true
if [ -s "$D/avc-audio.txt" ]; then
    problema "rifiuti SELinux che riguardano l'audio ($(wc -l <"$D/avc-audio.txt")): vedere avc-audio.txt"
    head -n 5 "$D/avc-audio.txt"
else
    echo "nessun rifiuto SELinux per audio"
fi
sh "logcat -d -b crash" >"$D/crash.txt" || true
grep -q -i -E 'audio' "$D/crash.txt" && problema "e' caduto un processo audio (vedere crash.txt)"

echo "== 6. Wav registrato"
# QEMU chiude il wav (e ne scrive l'intestazione) allo spegnimento: si ferma la VM prima di misurare.
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true
if [ "$TONO" = usb ]; then
    # con la scheda USB collegata all'avvio la policy (R-A11) manda il suono alla USB: il tono si misura sul wav di usb-audio
    # (@WAVUSB@ nei dispositivi); quello della scheda HDA interna resta in uscita.wav e non si controlla
    echo "(suono diretto alla scheda USB dalla policy: si misura il wav di usb-audio)"
    WAV=$D/usb.wav
fi
if [ ! -s "$WAV" ]; then
    problema "QEMU non ha scritto il file wav ($WAV)"
else
    python3 -I - "$WAV" "$D/misura-wav.txt" <<'PYEOF' >"$D/misura-wav.out" 2>&1 || problema "il wav registrato non e' valido: $(tail -n 1 "$D/misura-wav.out")"
import array, struct, sys
percorso, uscita = sys.argv[1:3]
dati = open(percorso, "rb").read()
canali, freq, bit = 2, 44100, 16
corpo = dati
if dati[:4] == b"RIFF":
    pos = 12
    while pos + 8 <= len(dati):
        tipo, dim = dati[pos:pos + 4], struct.unpack("<I", dati[pos + 4:pos + 8])[0]
        if tipo == b"fmt ":
            _, canali, freq, _, _, bit = struct.unpack("<HHIIHH", dati[pos + 8:pos + 24])
        if tipo == b"data":
            corpo = dati[pos + 8:]  # la dimensione dichiarata puo' essere sbagliata se QEMU non ha chiuso il file
            break
        pos += 8 + dim + (dim & 1)
if bit != 16:
    sys.exit("formato non gestito: %d bit" % bit)
corpo = corpo[: len(corpo) // 2 * 2]
c = array.array("h")
c.frombytes(corpo)
if sys.byteorder != "little":
    c.byteswap()
n = len(c) // canali
sinistro = c[0::canali]
finestra = max(1, freq // 10)
picco = max((abs(x) for x in c), default=0)
migliore = (0.0, 0)
for i in range(0, n - finestra + 1, finestra):
    f = sinistro[i:i + finestra]
    rms = (sum(x * x for x in f) / len(f)) ** 0.5
    if rms > migliore[0]:
        migliore = (rms, i)
rms, inizio = migliore
# frequenza: passaggi per lo zero (da negativo a positivo) nella finestra piu' forte
f = sinistro[inizio:inizio + finestra]
passaggi = sum(1 for a, b in zip(f, f[1:]) if a < 0 <= b)
fr = passaggi * freq / max(1, len(f))
righe = [
    "campioni per canale: %d (%.1f s a %d Hz, %d canali, %d bit)" % (n, n / freq, freq, canali, bit),
    "picco: %d / 32768" % picco,
    "RMS massimo (finestre di 100 ms, canale sinistro): %.0f" % rms,
    "frequenza stimata nella finestra piu' forte: %.0f Hz" % fr,
]
open(uscita, "w").write("\n".join(righe) + "\n")
print("\n".join(righe))
if picco < 100 or rms < 50:
    sys.exit("silenzio")
if not 400 <= fr <= 480:
    sys.exit("frequenza %.0f Hz lontana dai 440 Hz suonati" % fr)
PYEOF
    cat "$D/misura-wav.out"
fi

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
