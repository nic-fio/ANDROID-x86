#!/usr/bin/env bash
# Prova in isolamento del microfono (binario M, resto della 3.3: microfono incorporato). Da lanciare sul
# server come nicfio, senza root. Parte in primo piano ma scrive tutto nel registro: per lanciarla in
# background "nohup script/prove/prova-microfono.sh > log/... &". Ultima riga: "MICROFONO: SI" oppure
# "MICROFONO: NO (<motivo>)". Porta adb dell'host: 5588 (QEMU_PORTA_ADB). Opzioni: --help, --stato.
#
# Metodo: la VM ha una scheda audio HDA virtuale con ingresso (intel-hda + hda-duplex, la stessa famiglia
# di controller del tablet). L'ingresso lo fornisce il backend "alsa" di QEMU, ma sull'host non c'e' una
# scheda: libasound legge la configurazione da ALSA_CONFIG_PATH (solo per il processo QEMU) e il PCM
# "chuwi_in" e' il plugin "file" di libasound con infile = un file raw con un tono noto (882 Hz, stereo, 44100
# Hz, 16 bit, a ripetizione: sull'host nessun suono vero). L'uscita va a un PCM "null". Un'app di prova
# (ProvaMicrofono) registra 5 s con AudioRecord (sorgente MIC): passa da audioserver, audio policy, HAL
# audio e ALSA come ogni app. I campioni finiscono in un file che la prova rilegge e misura.
#
# Controlli (il primo che fallisce non ferma gli altri; tutti i problemi finiscono nel motivo):
#   1. kernel: la scheda 0 esiste con ingresso (/dev/snd/pcmC0D0c) e il suo "Capture Switch" non e' muto
#      (guardato nel dump del codec: Amp-In vals senza il bit di mute);
#   2. il servizio chuwi-audio-volumi ha impostato almeno un comando d'ingresso (Capture Switch e/o Volume)
#      con la rilettura confermata (proprieta' vendor.chuwi.audio.ingresso);
#   3. audio policy: il microfono incorporato (Built-In Mic) e' un dispositivo d'ingresso disponibile
#      (dumpsys media.audio_policy);
#   4. l'app registra: AudioRecord inizializzato, campioni letti, dispositivo d'ingresso scelto = microfono
#      incorporato (tipo AudioDeviceInfo 15 = TYPE_BUILTIN_MIC);
#   5. nessun rifiuto SELinux (avc) per audioserver, HAL audio e servizio dei volumi;
#   6. il file registrato NON e' silenzio ed ha il tono iniettato (picco/RMS a finestre di 100 ms; frequenza
#      dai passaggi per lo zero nella finestra piu' forte, 882 Hz);
#   7. nessun buco: dentro il tono (dal primo all'ultimo campione forte) nessuna sequenza di zeri o quasi zeri
#      (|campione| <= 8) piu' lunga di 5 ms; un tono puro non ne ha, la voce spezzettata dall'HAL si'. Nel logcat
#      della prova (log dell'HAL audio) nessun "inserting ... frames of silence" (consegna di silenzio al posto
#      dei dati) ne' "skipping transfer" (trasferimento saltato). Si stampano sempre i conteggi.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_MICROFONO_LOG:-$LAVORO/log}
NOME=prova-microfono
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
STRUMENTI=$LAVORO/lavoro/3-C/strumenti
PORTA=${QEMU_PORTA_ADB:-5588}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
FREQ_TONO=882
PACCHETTO=org.chuwiandroid.provamicrofono

usage() {
    cat <<'EOS'
uso: prova-microfono.sh [--prodotti <cartella>] [--strumenti <cartella>]
     prova-microfono.sh --compila
     prova-microfono.sh --stato
     prova-microfono.sh --help

Prova del microfono incorporato in QEMU con una scheda HDA virtuale il cui ingresso e' un file con un tono noto
(vedere l'intestazione dello script per il metodo e i controlli).
  --prodotti DIR     prodotti della build, in sola lettura, da avviare in QEMU
                     (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --strumenti DIR    dove sta ProvaMicrofono.apk (predefinito: /media/CHUWI-ANDROID/lavoro/3-C/strumenti)
  --compila          costruisce l'app di prova passando dalla coda delle build e la copia in <strumenti>;
                     toglie la copia lasciata in out/target/product/*/system/app (altrimenti finirebbe
                     nelle immagini). Poi si lancia la prova.
Porta adb della VM: 5588 (QEMU_PORTA_ADB). Registro, file registrato e misure:
/media/CHUWI-ANDROID/log/prova-microfono-<data>/. Stato: log/prova-microfono.stato.
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "MICROFONO: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
COMPILA=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-microfono.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --strumenti) [ $# -ge 2 ] || { echo "prova-microfono.sh: manca il valore di --strumenti" >&2; exit 2; }; STRUMENTI=$2; shift 2 ;;
        --compila) COMPILA=1; shift ;;
        *) echo "prova-microfono.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

if [ "$COMPILA" = 1 ]; then
    mkdir -p "$STRUMENTI"
    PRODOTTO_OUT=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
    "$LAVORO/script/coda-build.sh" M-strumenti -- bash -c "
        set -e
        cd $LAVORO/aosp && source build/envsetup.sh >/dev/null && lunch chuwiandroid_x86_64-aosp_current-userdebug >/dev/null
        m -j8 ProvaMicrofono
        cp \$(find out/soong/.intermediates -name ProvaMicrofono.apk -path '*vendor/chuwiandroid/audio*' | head -n 1) $STRUMENTI/ProvaMicrofono.apk
        rm -rf $PRODOTTO_OUT/system/app/ProvaMicrofono
        ls -l $STRUMENTI
    "
    exit $?
fi

[ -n "$ADB" ] || { echo "MICROFONO: NO (adb non trovato)"; exit 1; }
[ -f "$STRUMENTI/ProvaMicrofono.apk" ] || { echo "MICROFONO: NO (manca $STRUMENTI/ProvaMicrofono.apk: lanciare prova-microfono.sh --compila)"; exit 1; }
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
RAW=$D/registrazione.raw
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

echo "== 0. Ingresso iniettato: tono di $FREQ_TONO Hz in $D/ingresso.raw"
python3 -I - "$D/ingresso.raw" "$FREQ_TONO" <<'PYEOF'
import array, math, sys
percorso, f = sys.argv[1], int(sys.argv[2])
r = 44100  # 882 Hz = 50 campioni per periodo: la ripetizione del file e' senza salti
a = array.array("h")
for i in range(r * 10):
    v = int(12000 * math.sin(2 * math.pi * f * i / r))
    a.append(v)
    a.append(v)
open(percorso, "wb").write(a.tobytes())
PYEOF
cat >"$D/asound.conf" <<EOS
# solo per il processo QEMU di questa prova (ALSA_CONFIG_PATH): ingresso = file, uscita = nulla
pcm.chuwi_in {
    type file
    slave.pcm { type null }
    infile "$D/ingresso.raw"
    file "/dev/null"    # obbligatorio anche senza uscita da registrare
    format raw
}
pcm.chuwi_out { type null }
EOS

echo "== 1. VM con scheda HDA virtuale (ingresso da file)"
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
# da root: con SELinux in enforcing la shell di adb non puo' leggere dmesg ne' /proc/asound ne' i dati dell'app
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce)"
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"

echo "== 2. Scheda, ingresso e comandi di registrazione"
sh "cat /proc/asound/cards" >"$D/asound-cards.txt"
sh "cat /proc/asound/card0/codec#0" >"$D/codec0.txt"
sh "ls -lZ /dev/snd" >"$D/dev-snd.txt"
cat "$D/asound-cards.txt"
grep -E '^ *0 ' "$D/asound-cards.txt" >/dev/null 2>&1 || problema "la scheda 0 non e' in /proc/asound/cards"
grep -q 'pcmC0D0c' "$D/dev-snd.txt" || problema "manca /dev/snd/pcmC0D0c (ingresso sulla scheda 0)"
# "Capture Switch" del codec: nel dump, "Amp-In vals: [0x80 0x80]" = muto (bit 7), "[0x00 0x00]" = acceso
# (il valore e' per ogni nodo d'ingresso; basta che ne esista uno non muto)
grep -E 'Amp-In vals' "$D/codec0.txt" | sed 's/^ *//' >"$D/amp-in.txt" || true
echo "Amp-In dei nodi del codec:"; cat "$D/amp-in.txt"
if grep -q 'Amp-In vals' "$D/codec0.txt"; then
    grep -E 'Amp-In vals' "$D/codec0.txt" | grep -q -E '\[0x[0-7][0-9a-f]( 0x[0-7][0-9a-f])?\]' \
        || problema "tutti i comandi d'ingresso del codec sono muti (Capture Switch spento: il servizio dei volumi non lo accende)"
else
    problema "il dump del codec non ha comandi d'ingresso (Amp-In)"
fi
sh "pidof chuwi-audio-volumi" | grep -q '^[0-9][0-9]*$' || problema "il servizio chuwi-audio-volumi non gira"
INGRESSO=$(sh "getprop vendor.chuwi.audio.ingresso")
echo "vendor.chuwi.audio.ingresso = '$INGRESSO' (volumi: '$(sh "getprop vendor.chuwi.audio.volumi")')"
echo "$INGRESSO" >"$D/ingresso-esito.txt"
SCHEDA0=$(echo "$INGRESSO" | tr ' ' '\n' | sed -n 's/^0://p' | head -n 1)
if [ -z "$SCHEDA0" ]; then
    problema "il servizio non ha pubblicato nessun esito d'ingresso per la scheda 0 (vendor.chuwi.audio.ingresso = '$INGRESSO')"
else
    SCRITTI0=${SCHEDA0%%/*}
    CONFERMATI0=${SCHEDA0##*/}
    [ "$SCRITTI0" -ge 1 ] 2>/dev/null || problema "scheda 0: il servizio non ha impostato nessun comando d'ingresso"
    [ "$SCRITTI0" = "$CONFERMATI0" ] || problema "scheda 0: $SCRITTI0 comandi d'ingresso scritti ma solo $CONFERMATI0 confermati alla rilettura"
fi

echo "== 3. Audio policy"
sh "dumpsys media.audio_policy" >"$D/audio-policy.txt" || true
if grep -q -i 'builtin.mic\|built-in mic' "$D/audio-policy.txt"; then
    echo "audio policy: microfono incorporato presente"
else
    problema "audio policy: nessun microfono incorporato fra i dispositivi (dumpsys media.audio_policy)"
fi

echo "== 4. Registrazione dall'app (AudioRecord, sorgente MIC)"
if A install -r "$STRUMENTI/ProvaMicrofono.apk" >"$D/install.txt" 2>&1; then
    sh "pm grant $PACCHETTO android.permission.RECORD_AUDIO" >"$D/grant.txt" || true
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n $PACCHETTO/.ProvaMicrofonoActivity" >/dev/null || true
    sleep 14
    sh "logcat -d -s ProvaMicrofono:I" >"$D/registrazione.txt"
    grep -v '^---' "$D/registrazione.txt" || true
    grep -q 'REGISTRATORE: stato=1' "$D/registrazione.txt" || problema "AudioRecord non inizializzato (audioserver, policy o HAL senza ingresso; permesso: $(tr '\n' ' ' <"$D/grant.txt"))"
    LETTI=$(sed -n 's/.*LETTI: *//p' "$D/registrazione.txt" | head -n 1)
    [ -n "$LETTI" ] && [ "$LETTI" -ge 200000 ] 2>/dev/null || problema "campioni letti insufficienti (LETTI: ${LETTI:-nessuno}, attesi 240000)"
    grep -q 'FINE: ok' "$D/registrazione.txt" || problema "l'app di prova non e' arrivata alla fine"
    TIPO=$(sed -n 's/.*DISPOSITIVO: tipo=//p' "$D/registrazione.txt" | head -n 1)
    [ "$TIPO" = 15 ] || problema "dispositivo d'ingresso scelto dalla policy: tipo ${TIPO:-nessuno} (atteso 15, microfono incorporato)"
    sh "dumpsys media.audio_flinger" >"$D/audio-flinger.txt" || true
    sh "dumpsys media.audio_policy" >"$D/audio-policy-dopo.txt" || true
    A exec-out "cat /data/data/$PACCHETTO/files/registrazione.raw" >"$RAW" 2>"$D/pull.txt" || true
else
    problema "installazione di ProvaMicrofono non riuscita ($(tail -n 1 "$D/install.txt"))"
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
# buchi dichiarati dall'HAL audio: silenzio inserito al posto dei dati, trasferimenti saltati (solo log dell'HAL)
BUCHI_INSERITI=$(grep -c 'AHAL.*inserting [0-9]* frames of silence' "$D/logcat.txt" || true)
TRASF_SALTATI=$(grep -c 'AHAL.*skipping transfer' "$D/logcat.txt" || true)
echo "logcat HAL audio: 'inserting ... frames of silence' = $BUCHI_INSERITI, 'skipping transfer' = $TRASF_SALTATI"
echo "inserting=$BUCHI_INSERITI skipping=$TRASF_SALTATI" >"$D/buchi-hal.txt"
[ "$BUCHI_INSERITI" -eq 0 ] || problema "l'HAL audio ha inserito silenzio al posto dei dati d'ingresso $BUCHI_INSERITI volte (vedere logcat.txt: 'inserting ... frames of silence')"
[ "$TRASF_SALTATI" -eq 0 ] || problema "l'HAL audio ha saltato $TRASF_SALTATI trasferimenti ('skipping transfer' nel logcat.txt)"
sh "logcat -d -b crash" >"$D/crash.txt" || true
grep -q -i -E 'audio' "$D/crash.txt" && problema "e' caduto un processo audio (vedere crash.txt)"

echo "== 6. File registrato"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true
if [ ! -s "$RAW" ]; then
    problema "nessun campione registrato dall'app ($RAW vuoto o assente)"
else
    python3 -I - "$RAW" "$D/misura.txt" "$FREQ_TONO" <<'PYEOF' >"$D/misura.out" 2>&1 || problema "la registrazione non e' valida: $(tail -n 1 "$D/misura.out")"
import array, sys
percorso, uscita, atteso = sys.argv[1], sys.argv[2], float(sys.argv[3])
freq = 48000  # lo fissa l'app di prova
dati = open(percorso, "rb").read()
dati = dati[: len(dati) // 2 * 2]
c = array.array("h")
c.frombytes(dati)
if sys.byteorder != "little":
    c.byteswap()
n = len(c)
finestra = freq // 10
picco = max((abs(x) for x in c), default=0)
migliore = (0.0, 0)
for i in range(0, n - finestra + 1, finestra):
    f = c[i:i + finestra]
    rms = (sum(x * x for x in f) / len(f)) ** 0.5
    if rms > migliore[0]:
        migliore = (rms, i)
rms, inizio = migliore
f = c[inizio:inizio + finestra]
passaggi = sum(1 for a, b in zip(f, f[1:]) if a < 0 <= b)
fr = passaggi * freq / max(1, len(f))
# quante finestre da 100 ms hanno un segnale (RMS > 50): un tono continuo le riempie quasi tutte
con = sum(1 for i in range(0, n - finestra + 1, finestra)
          if (sum(x * x for x in c[i:i + finestra]) / finestra) ** 0.5 > 50)
totali = max(1, n // finestra)
# buchi dentro il tono: sequenze di zeri / quasi zeri (|x| <= 8) piu' lunghe di 5 ms fra il primo e l'ultimo
# campione forte (|x| > 1000); fuori da quell'intervallo il silenzio e' lecito (avvio e fine della registrazione)
lim_buco = freq * 5 // 1000
forti = [i for i, x in enumerate(c) if abs(x) > 1000]
buchi, buco_max = 0, 0
if forti:
    corsa = 0
    for x in c[forti[0]:forti[-1] + 1]:
        if abs(x) <= 8:
            corsa += 1
        else:
            if corsa > lim_buco:
                buchi += 1
            buco_max = max(buco_max, corsa)
            corsa = 0
righe = [
    "campioni: %d (%.1f s a %d Hz, mono, 16 bit)" % (n, n / freq, freq),
    "picco: %d / 32768" % picco,
    "RMS massimo (finestre di 100 ms): %.0f" % rms,
    "finestre con segnale: %d su %d" % (con, totali),
    "frequenza stimata nella finestra piu' forte: %.0f Hz (iniettata: %.0f Hz)" % (fr, atteso),
    "buchi (zeri/quasi zeri > 5 ms) dentro il tono: %d; sequenza di zeri piu' lunga: %.1f ms" % (buchi, buco_max * 1000.0 / freq),
]
open(uscita, "w").write("\n".join(righe) + "\n")
print("\n".join(righe))
if picco < 100 or rms < 50:
    sys.exit("silenzio")
if abs(fr - atteso) > 40:
    sys.exit("frequenza %.0f Hz lontana dai %.0f Hz iniettati" % (fr, atteso))
if con < totali * 0.6:
    sys.exit("il segnale c'e' solo in %d finestre su %d" % (con, totali))
if buchi > 0:
    sys.exit("%d buchi di silenzio dentro il tono (il piu' lungo %.1f ms, limite 5 ms)" % (buchi, buco_max * 1000.0 / freq))
PYEOF
    cat "$D/misura.out"
fi

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
