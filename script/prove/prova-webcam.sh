#!/usr/bin/env bash
# Prova ripetibile del passo 5.4 (webcam USB, binario 5-D). Da lanciare sul server come nicfio, senza root.
# Parte in background (--primo-piano per restare in primo piano). Ultima riga: "WEBCAM: SI" oppure "WEBCAM: NO (<motivo>)".
# Porta adb dell'host: 5593 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della propria porta.
#
# Metodo. In QEMU non esiste una webcam emulata (nessun dispositivo video/UVC in qemu-system-x86_64, e senza
# webcam vera sul server non c'e' nulla da passare con usb-host), e il gadget USB UVC del kernel (f_uvc) non
# puo' collegarsi a dummy_hcd, che non supporta i trasferimenti isocroni (provato: "Unable to allocate streaming
# EP"). SURROGATO: la webcam e' un modulo del kernel nostro (hal/webcam/prova/modulo/chuwi_webcam_finta.c,
# compilato fuori albero da questa prova) che registra due nodi V4L2 come uvcvideo (cattura MJPEG con le
# dimensioni 640x480 e 1280x720, e metadati) e trasmette un fotogramma JPEG dato dalla prova; "collegare" e
# "staccare" = registrare/cancellare i nodi (uevent, ueventd, /dev/videoN, come con una UVC vera). Tutto il
# resto e' quello vero del prodotto: ueventd, permessi, SELinux, provider "external camera" di AOSP,
# cameraserver, un client camera2 (NDK, chuwi-webcam-prova).
# NON provato qui (resta da provare con una webcam vera sul tablet): uvcvideo e lo stack USB, descrittori e
# stranezze di una webcam di marca, alimentazione/hub, velocita' USB 3, frequenze e dimensioni vere, qualita'.
#
# Fasi:
#  1. avvio senza webcam: provider e cameraserver vivi, zero dispositivi esterni (dumpsys media.camera) e, in QEMU senza vimc
#     ne' fotocamere integrate, zero fotocamere anche per l'API camera2; funzione camera.external dichiarata (camera.any/.front
#     dipendono dalla HAL delle fotocamere integrate, hal/fotocamera: solo riportate); nessun rifiuto SELinux del nostro componente;
#  2. webcam collegata a caldo: compare (dumpsys + API camera2, livello EXTERNAL), i processi restano gli stessi;
#  3. anteprima attraverso cameraserver (client NDK): un fotogramma salvato in <cartella>/ come PPM e PNG,
#     non nero, non piatto e con la luminanza di quello trasmesso; a due dimensioni;
#  4. distacco a caldo MENTRE la webcam e' in uso: il client riceve la disconnessione ed esce pulito, la
#     fotocamera sparisce, nessun crash (stessi pid di provider e cameraserver); un secondo collegamento
#     funziona ancora (anteprima di nuovo); distacco a riposo e di nuovo collegamento;
#  5. caso negativo: una webcam che trasmette solo fotogrammi neri deve far dire NO al controllo del fotogramma
#     (se il controllo dicesse SI la prova stessa e' difettosa e fallisce).
# Infine: nessun crash (logcat -b crash, tombstone) e nessun rifiuto SELinux di provider/cameraserver.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_WEBCAM_LOG:-$LAVORO/log}
NOME=prova-webcam
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5593}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")/webcam
PROGETTO=$(cd "$(dirname "$SELF")/../.." && pwd)
SYS=/sys/devices/platform/chuwi-webcam-finta
GUEST=/data/local/tmp/webcam
PROVIDER=android.hardware.camera.provider-V1-external-service

MODULO_PRONTO=""
usage() {
    cat <<'EOS'
uso: prova-webcam.sh [--prodotti <cartella>] [--primo-piano]
     prova-webcam.sh --stato
     prova-webcam.sh --help

Prova del passo 5.4 in QEMU: webcam USB finta (modulo V4L2 nostro che imita i nodi di uvcvideo, MJPEG) collegata
e staccata a caldo; anteprima attraverso cameraserver con un client camera2 (NDK). Vedere l'intestazione dello
script per le fasi e per cio' che NON prova (uvcvideo / USB vero).
  --prodotti DIR   prodotti della build (in sola lettura), che devono contenere gli strumenti di prova
                   (build userdebug del nostro bersaglio); predefinito aosp/out/target/product/chuwiandroid_x86_64
  --modulo FILE    modulo chuwi_webcam_finta.ko gia' compilato (altrimenti lo compila la prova con
                   hal/webcam/prova/modulo/compila.sh, a partire dalla cartella del progetto di questo script)
  --primo-piano    non si stacca: scrive sul terminale (di serie parte in background e scrive nel registro)
Porta adb della VM: 5593 (QEMU_PORTA_ADB). Registri e fotogrammi: /media/CHUWI-ANDROID/log/prova-webcam-<data>/
(il registro generale e' prova-webcam-<data>.log). Stato: log/prova-webcam.stato.
Ultima riga: WEBCAM: SI | WEBCAM: NO (<motivo>). Serve ffmpeg e python3 con numpy sul server.
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "WEBCAM: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
PRIMO_PIANO=0
INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-webcam.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --modulo) [ $# -ge 2 ] || { echo "prova-webcam.sh: manca il valore di --modulo" >&2; exit 2; }; MODULO_PRONTO=$2; shift 2 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) INTERNO=1; PRIMO_PIANO=1; shift ;;
        *) echo "prova-webcam.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    stato "IN CORSO"
    setsid nohup bash "$SELF" --interno --prodotti "$PRODOTTI" ${MODULO_PRONTO:+--modulo "$MODULO_PRONTO"} >"$REG" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!)."
    echo "Registro: $REG"
    echo "Controllo: $SELF --stato   (ultima riga del registro: WEBCAM: SI/NO)"
    exit 0
fi

[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
for t in ffmpeg python3; do
    command -v "$t" >/dev/null 2>&1 || { finale "NO (manca $t sul server)"; exit 1; }
done
python3 -I -c 'import numpy' 2>/dev/null || { finale "NO (python3 senza numpy)"; exit 1; }
for f in controlla-fotogramma.py; do
    [ -f "$AQUI/$f" ] || { finale "NO (manca $AQUI/$f)"; exit 1; }
done
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"
echo "Cartella della prova: $D"

MODULO=$D/chuwi_webcam_finta.ko
if [ -n "$MODULO_PRONTO" ]; then
    cp "$MODULO_PRONTO" "$MODULO"
else
    echo "== Compilazione del modulo della webcam finta"
    [ -x "$PROGETTO/hal/webcam/prova/modulo/compila.sh" ] || { finale "NO (manca $PROGETTO/hal/webcam/prova/modulo/compila.sh: usare --modulo)"; exit 1; }
    "$PROGETTO/hal/webcam/prova/modulo/compila.sh" "$MODULO" >"$D/compila-modulo.txt" 2>&1 || { finale "NO (compilazione del modulo fallita: $D/compila-modulo.txt)"; exit 1; }
fi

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
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

# ---- Fotogrammi MJPEG (due dimensioni; un set normale e uno nero per il caso negativo) ------------------
echo "== 0. Fotogrammi MJPEG per la webcam finta"
mkdir -p "$D/ok" "$D/neri"
for dim in 640x480 1280x720; do
    ffmpeg -v error -y -f lavfi -i "testsrc2=size=$dim:rate=1" -frames:v 6 -pix_fmt yuvj420p -q:v 4 "$D/ok/${dim}_%d.jpg"
    ffmpeg -v error -y -f lavfi -i "color=c=black:size=$dim:rate=1" -frames:v 3 -pix_fmt yuvj420p -q:v 4 "$D/neri/${dim}_%d.jpg"
done
ls "$D/ok" "$D/neri" | tr '\n' ' ' >"$D/fotogrammi.txt"

# ---- VM ------------------------------------------------------------------------------------------------
echo "== 1. VM senza nessuna webcam"
PRIMA_ACCESA=1
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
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
sleep 3
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"
echo "SELinux: $(sh getenforce)"

for f in /system/bin/chuwi-webcam-prova /vendor/etc/external_camera_config.xml \
         /vendor/bin/hw/$PROVIDER /odm/etc/ueventd.rc; do
    sh "ls $f >/dev/null 2>&1 && echo si || echo no" | grep -q si || { finale "NO (manca nell'immagine: $f)"; exit 1; }
done
sh "mkdir -p $GUEST"
A push "$MODULO" $GUEST/chuwi_webcam_finta.ko >/dev/null
A push "$D/ok" $GUEST/ok >/dev/null 2>&1 || { sh "mkdir -p $GUEST/ok"; for f in "$D"/ok/*.jpg; do A push "$f" $GUEST/ok/ >/dev/null; done; }
sh "mkdir -p $GUEST/neri"; for f in "$D"/neri/*.jpg; do A push "$f" $GUEST/neri/ >/dev/null; done
sh "ls $GUEST/ok $GUEST/neri" | tr '\n' ' ' >"$D/fotogrammi-guest.txt"

cs_prov() { sh "pidof $PROVIDER" | tr -d ' ' ; }
cs_cam() { sh "pidof cameraserver" | tr -d ' ' ; }
PROV0=$(cs_prov)
CAM0=$(cs_cam)
echo "pid: provider '$PROV0', cameraserver '$CAM0'"
[ -n "$PROV0" ] || problema "il provider delle webcam ($PROVIDER) non gira"
[ -n "$CAM0" ] || problema "cameraserver non gira"
sh "ls -lZ /dev/video* 2>&1" >"$D/video-all-avvio.txt"
sh "dumpsys media.camera" >"$D/dumpsys-senza.txt"
sh "service list" | grep -i "camera" >"$D/service-list.txt" || true
grep -q 'ICameraProvider/external/0' "$D/service-list.txt" \
    || problema "il servizio ICameraProvider/external/0 non e' registrato (service list)"
N0=$(grep -m1 -i 'Number of camera devices' "$D/dumpsys-senza.txt" | grep -o '[0-9]*$' || true)
echo "dumpsys media.camera: dispositivi '$N0'"
# Senza webcam nessun dispositivo "external" (il provider delle fotocamere integrate, hal/fotocamera, e' un altro: libcamera/N).
grep -o 'device@[0-9.]*/external/[0-9]*' "$D/dumpsys-senza.txt" | sort -u >"$D/dispositivi-esterni-senza.txt" || true
[ ! -s "$D/dispositivi-esterni-senza.txt" ] || problema "senza webcam dumpsys media.camera elenca dispositivi esterni ($(tr '\n' ' ' <"$D/dispositivi-esterni-senza.txt"))"
# In QEMU senza vimc non ci sono nemmeno fotocamere integrate: il totale deve essere zero (i controlli successivi contano il totale).
[ "$N0" = 0 ] || problema "senza webcam ne' fotocamere integrate dumpsys media.camera non dichiara zero dispositivi (letto '$N0')"
sh "chuwi-webcam-prova --elenco" >"$D/elenco-senza.txt"
grep -q 'PROVA: ELENCO 0$' "$D/elenco-senza.txt" || problema "senza webcam l'API camera2 non elenca zero fotocamere ($(head -n 1 "$D/elenco-senza.txt"))"
sh "pm list features" >"$D/funzioni.txt"
grep -q 'android.hardware.camera.external' "$D/funzioni.txt" || problema "manca la funzione android.hardware.camera.external"
# R-D5b/SN-1: le funzioni camera/.front/.any sono fisse (FOT-44): anche senza fotocamere integrate (nessun sensore ACPI, nessuna camera
# USB interna) restano dichiarate e i due APEX com.chuwiandroid.camera.* restano attivi; chuwi-camere-funzioni rileva "nessuna".
for f in android.hardware.camera android.hardware.camera.front android.hardware.camera.any; do
    grep -qE "^feature:$f( |\$)" "$D/funzioni.txt" || problema "manca la funzione fissa $f ($(grep -i 'android.hardware.camera' "$D/funzioni.txt" | tr '\n' ' '))"
done
for _ in $(seq 20); do [ -n "$(sh getprop vendor.chuwi.camere.fonte)" ] && break; sleep 2; done  # il servizio parte in on boot
sh "ls -d /apex/com.chuwiandroid.camera.* 2>&1; echo fonte=\$(getprop vendor.chuwi.camere.fonte) front=\$(getprop vendor.chuwi.camere.frontale) back=\$(getprop vendor.chuwi.camere.posteriore)" >"$D/apex-funzioni.txt"
echo "funzioni di fotocamera (R-D5b): $(tr '\n' ' ' <"$D/apex-funzioni.txt")"
[ "$(grep -c '^/apex/com.chuwiandroid.camera\.\(front\|back\)$' "$D/apex-funzioni.txt")" = 2 ] || problema "i due APEX delle funzioni di fotocamera non sono entrambi attivi ($(grep '^/apex' "$D/apex-funzioni.txt" | tr '\n' ' '))"
grep -q 'front=0 back=0' "$D/apex-funzioni.txt" || problema "chuwi-camere-funzioni non ha rilevato 'nessuna fotocamera' ($(tail -n 1 "$D/apex-funzioni.txt"))"
sh "logcat -d -s chuwi-camere:I" >"$D/chuwi-camere-funzioni.txt" || true
sh "dmesg | grep -i 'chuwi_camere_funzioni'" >"$D/chuwi-camere-funzioni-dmesg.txt" || true
cat "$D/chuwi-camere-funzioni.txt" "$D/chuwi-camere-funzioni-dmesg.txt" | tail -n 6
if grep -q 'android.hardware.camera.autofocus' "$D/funzioni.txt"; then
    problema "Android dichiara l'autofocus, che nessun componente fornisce (vedere funzioni.txt)"
fi
sh "logcat -d -b all" >"$D/logcat-senza.txt"
sh "dmesg" >"$D/dmesg-senza.txt"
avc_nostri() { # file...: rifiuti SELinux che riguardano provider o cameraserver
    grep -h 'avc:.*denied' "$@" 2>/dev/null \
        | grep -E 'scontext=u:r:(hal_camera_default|cameraserver):' \
        | sed -e 's/^[^:]*:[^:]*: *//' | sort -u || true
}
avc_nostri "$D/logcat-senza.txt" "$D/dmesg-senza.txt" >"$D/avc-senza.txt"
if [ -s "$D/avc-senza.txt" ]; then
    problema "rifiuti SELinux di provider/cameraserver all'avvio senza webcam ($(wc -l <"$D/avc-senza.txt")): vedere avc-senza.txt"
    head -n 5 "$D/avc-senza.txt"
fi
grep -E "ExternalCameraProvider|CameraProvider.*ext|ExternalCameraUtils|external camera" "$D/logcat-senza.txt" >"$D/provider-avvio.txt" || true

# ---- Webcam finta: modulo del kernel ------------------------------------------------------------------------
echo "== 2. Webcam collegata a caldo"
sh "modprobe -d /vendor/lib/modules videobuf2-vmalloc; modprobe -d /vendor/lib/modules videobuf2-v4l2; modprobe -d /vendor/lib/modules videodev; insmod $GUEST/chuwi_webcam_finta.ko; echo insmod=\$?" >"$D/modulo-carica.txt"
cat "$D/modulo-carica.txt"
grep -q 'insmod=0' "$D/modulo-carica.txt" || { sh dmesg | tail -n 15 >"$D/modulo-dmesg.txt"; finale "NO (il modulo della webcam finta non si carica: $(tr '\n' ' ' <"$D/modulo-carica.txt" | cut -c1-200))"; exit 1; }
sh "ls $SYS" >"$D/modulo-sysfs.txt"
grep -q connected "$D/modulo-sysfs.txt" || { finale "NO (il modulo non ha creato $SYS)"; exit 1; }

collega() { # <cartella dei fotogrammi nel guest: ok|neri> <etichetta>
    sh "cat $GUEST/$1/640x480_1.jpg >$SYS/jpg_640x480; cat $GUEST/$1/1280x720_1.jpg >$SYS/jpg_1280x720; echo 1 >$SYS/connected; echo collegata=\$(cat $SYS/connected)" >>"$D/collega-$2.txt"
}
scollega() { # <etichetta>
    sh "echo 0 >$SYS/connected; echo collegata=\$(cat $SYS/connected)" >>"$D/collega-$1.txt"
}
attendi_camere() { # <numero atteso> <secondi>: aspetta che dumpsys media.camera dica quel numero
    local n=$1 t=$2 i letto=""
    for ((i = 0; i < t * 2; i++)); do
        letto=$(sh "dumpsys media.camera" | grep -m1 -i 'Number of camera devices' | grep -o '[0-9]*$' || true)
        [ "$letto" = "$n" ] && return 0
        sleep 0.5
    done
    echo "dumpsys media.camera: dispositivi '$letto' (atteso $n)"
    return 1
}
id_camera() { sh "chuwi-webcam-prova --elenco" | sed -n 's/^PROVA: ELENCO [0-9]* *//p' | awk '{print $1}'; }
scarica_log() { # <etichetta>: registri della VM utili a capire un problema
    sh "dmesg | grep -i -E 'chuwi|video|v4l'" >"$D/dmesg-$1.txt" || true
    sh "logcat -d -b all | grep -i -E 'ExternalCamera|CameraProvider|CameraService|cameraserver|camera'" >"$D/logcat-camera-$1.txt" || true
}

collega ok uno
if ! attendi_camere 1 30; then
    scarica_log uno
    problema "la webcam collegata a caldo non compare in dumpsys media.camera"
fi
sleep 2
sh "ls -lZ /dev/video*" >"$D/video-uno.txt"
sh "for f in /sys/class/video4linux/*; do echo \$f \$(cat \$f/name) \$(cat \$f/index 2>/dev/null); done" >"$D/video-sysfs-uno.txt"
sh "dumpsys media.camera" >"$D/dumpsys-uno.txt"
sh "chuwi-webcam-prova --elenco" >"$D/elenco-uno.txt"
ID=$(id_camera)
echo "id della fotocamera: '$ID' ($(head -n 1 "$D/elenco-uno.txt"))"
[ -n "$ID" ] || problema "l'API camera2 non elenca la webcam collegata"
echo "nodi: $(tr '\n' ' ' <"$D/video-sysfs-uno.txt")"
[ "$(cs_prov)" = "$PROV0" ] || problema "il provider e' stato riavviato al collegamento ($PROV0 -> $(cs_prov))"
[ "$(cs_cam)" = "$CAM0" ] || problema "cameraserver e' stato riavviato al collegamento ($CAM0 -> $(cs_cam))"

echo "== 3. Anteprima attraverso cameraserver"
anteprima() { # <id> <dimensione> <etichetta> <sorgente jpg> [opzioni del client]: salva e controlla; stampa l'esito del controllo
    local id=$1 dim=$2 et=$3 src=$4
    shift 4
    sh "rm -f $GUEST/$et.ppm; timeout 60 chuwi-webcam-prova --id $id --dimensione $dim --uscita $GUEST/$et.ppm $*; echo CODICE=\$?" >"$D/client-$et.txt"
    cat "$D/client-$et.txt"
    A pull $GUEST/$et.ppm "$D/anteprima-$et.ppm" >/dev/null 2>&1 || { echo "ESITO: NO (nessun file salvato)"; return 1; }
    ffmpeg -v error -y -i "$D/anteprima-$et.ppm" "$D/anteprima-$et.png" 2>/dev/null || true
    python3 -I "$AQUI/controlla-fotogramma.py" "$D/anteprima-$et.ppm" --sorgente "$src" | tee "$D/controllo-$et.txt"
    grep -q '^ESITO: SI' "$D/controllo-$et.txt"
}
if [ -n "$ID" ]; then
    anteprima "$ID" 640x480 640x480 "$D/ok/640x480_1.jpg" >"$D/anteprima-640x480.out" 2>&1 || {
        scarica_log uno
        problema "anteprima 640x480 non valida: $(grep -E 'ESITO|PROVA: (NESSUNA|nessun|apertura|sessione)' "$D/anteprima-640x480.out" | tr '\n' ' ' | cut -c1-200)"
    }
    cat "$D/anteprima-640x480.out"
    grep -q 'PROVA: livello hardware 4' "$D/client-640x480.txt" || problema "la fotocamera non dichiara il livello hardware EXTERNAL"
    anteprima "$ID" 1280x720 1280x720 "$D/ok/1280x720_1.jpg" >"$D/anteprima-1280x720.out" 2>&1 || {
        scarica_log uno
        problema "anteprima 1280x720 non valida: $(grep -E 'ESITO|PROVA: (NESSUNA|nessun|apertura|sessione)' "$D/anteprima-1280x720.out" | tr '\n' ' ' | cut -c1-200)"
    }
    cat "$D/anteprima-1280x720.out"
fi
scarica_log uno
[ "$(cs_prov)" = "$PROV0" ] || problema "il provider e' caduto durante l'anteprima ($PROV0 -> $(cs_prov))"
[ "$(cs_cam)" = "$CAM0" ] || problema "cameraserver e' caduto durante l'anteprima ($CAM0 -> $(cs_cam))"

echo "== 4. Distacco a caldo con la webcam in uso, secondo collegamento"
if [ -n "$ID" ]; then
    sh "rm -f $GUEST/uso.ppm $GUEST/uso.txt; setsid nohup sh -c 'timeout 90 chuwi-webcam-prova --id $ID --dimensione 640x480 --resta 40 --uscita $GUEST/uso.ppm >$GUEST/uso.txt 2>&1; echo CODICE=\$? >>$GUEST/uso.txt' </dev/null >/dev/null 2>&1 &" >/dev/null
    for ((i = 0; i < 40; i++)); do
        sh "grep -c 'PROVA: FOTOGRAMMA' $GUEST/uso.txt 2>/dev/null" | grep -q '^1' && break
        sleep 0.5
    done
    sh "cat $GUEST/uso.txt" | grep -q 'PROVA: FOTOGRAMMA' || problema "il client non ha ricevuto fotogrammi prima del distacco"
    scollega staccata-in-uso
    sleep 6
    sh "cat $GUEST/uso.txt" >"$D/client-uso.txt"
    cat "$D/client-uso.txt"
    grep -q 'PROVA: DISCONNESSA' "$D/client-uso.txt" || problema "il client in uso non ha ricevuto la disconnessione quando la webcam e' stata staccata"
    grep -q 'CODICE=0' "$D/client-uso.txt" || problema "il client e' uscito con errore dopo il distacco ($(grep CODICE "$D/client-uso.txt"))"
else
    scollega staccata-in-uso
fi
attendi_camere 0 20 || problema "dopo il distacco la fotocamera e' ancora in dumpsys media.camera"
sh "chuwi-webcam-prova --elenco" >"$D/elenco-staccata.txt"
grep -q 'PROVA: ELENCO 0$' "$D/elenco-staccata.txt" || problema "dopo il distacco l'API camera2 elenca ancora fotocamere ($(head -n 1 "$D/elenco-staccata.txt"))"
sh "ls /dev/video* 2>&1" >"$D/video-staccata.txt"
[ "$(cs_prov)" = "$PROV0" ] || problema "il provider e' caduto/riavviato al distacco ($PROV0 -> $(cs_prov))"
[ "$(cs_cam)" = "$CAM0" ] || problema "cameraserver e' caduto/riavviato al distacco ($CAM0 -> $(cs_cam))"
scarica_log staccata

echo "-- secondo collegamento"
collega ok due
if attendi_camere 1 30; then
    sleep 2
    ID2=$(id_camera)
    echo "id della fotocamera dopo il secondo collegamento: '$ID2'"
    if [ -n "$ID2" ]; then
        anteprima "$ID2" 640x480 secondo "$D/ok/640x480_1.jpg" >"$D/anteprima-secondo.out" 2>&1 || {
            scarica_log due
            problema "anteprima dopo il secondo collegamento non valida: $(grep -E 'ESITO|PROVA: (NESSUNA|nessun|apertura|sessione)' "$D/anteprima-secondo.out" | tr '\n' ' ' | cut -c1-200)"
        }
        cat "$D/anteprima-secondo.out"
    else
        problema "dopo il secondo collegamento l'API camera2 non elenca la webcam"
    fi
else
    scarica_log due
    problema "dopo il secondo collegamento la webcam non compare"
fi
scollega due-fine
attendi_camere 0 20 || problema "dopo il secondo distacco la fotocamera e' ancora elencata"

echo "== 5. Caso negativo: webcam che trasmette solo fotogrammi neri"
collega neri neri
if attendi_camere 1 30; then
    sleep 2
    IDN=$(id_camera)
    if [ -n "$IDN" ]; then
        if anteprima "$IDN" 640x480 nera "$D/neri/640x480_1.jpg" >"$D/anteprima-nera.out" 2>&1; then
            cat "$D/anteprima-nera.out"
            problema "CASO NEGATIVO NON RICONOSCIUTO: il controllo ha detto SI su fotogrammi neri (la prova non sa dire NO)"
        else
            cat "$D/anteprima-nera.out"
            if grep -q '^ESITO: NO (fotogramma nero' "$D/anteprima-nera.out"; then
                echo "caso negativo dimostrato: il controllo dice NO su fotogrammi neri ($(grep '^ESITO' "$D/anteprima-nera.out" | head -n 1))"
            else
                problema "caso negativo: NO ma per un altro motivo (non 'fotogramma nero'): $(grep '^ESITO' "$D/anteprima-nera.out" | head -n 1)"
            fi
        fi
    else
        problema "caso negativo: la webcam nera non compare nell'elenco camera2"
    fi
else
    problema "caso negativo: la webcam nera non compare in dumpsys media.camera"
fi
scollega neri-fine
attendi_camere 0 20 || problema "dopo il distacco della webcam nera la fotocamera e' ancora elencata"

echo "== 5b. Verso della camera (R-D5a, livello 1: file di un dispositivo USB finto; il kernel vero non c'e')"
# <etichetta> <removable> <panel> <nome V4L2> <verso atteso: 0 frontale, 1 posteriore, 2 esterna> <tipo>
verso_caso() {
    local et=$1 rem=$2 pan=$3 nome=$4 atteso=$5
    sh "echo $rem >$SYS/removable; echo $pan >$SYS/physical_location/panel; echo '$nome' >$SYS/nome_v4l2; echo fatto" >"$D/verso-$et-attr.txt"
    collega ok "verso-$et"
    if ! attendi_camere 1 30; then
        scarica_log "verso-$et"
        problema "verso $et: la webcam finta non compare"
        scollega "verso-$et-fine"
        return
    fi
    sleep 2
    local idv
    idv=$(id_camera)
    if [ -z "$idv" ]; then problema "verso $et: l'API camera2 non elenca la camera"; else
        anteprima "$idv" 640x480 "verso-$et" "$D/ok/640x480_1.jpg" >"$D/anteprima-verso-$et.out" 2>&1 \
            || problema "verso $et: anteprima non valida ($(grep -E 'ESITO' "$D/anteprima-verso-$et.out" | head -n 1))"
        local letto
        letto=$(sed -n "s/^PROVA: orientamento dell'obiettivo \([0-9]\).*/\1/p" "$D/client-verso-$et.txt" | head -n 1)
        echo "verso $et (removable=$rem panel=$pan nome='$nome'): letto '$letto', atteso '$atteso'"
        [ "$letto" = "$atteso" ] || problema "verso $et: android.lens.facing $letto invece di $atteso"
        grep -q 'PROVA: livello hardware 4' "$D/client-verso-$et.txt" || problema "verso $et: il livello hardware non e' EXTERNAL"
    fi
    scollega "verso-$et-fine"
    attendi_camere 0 20 || problema "verso $et: dopo il distacco la camera e' ancora elencata"
}
verso_caso esterna-unknown unknown unknown 'Webcam Front' 2
verso_caso esterna-rimovibile removable front 'Webcam Front' 2
verso_caso fissa-front fixed front 'Camera' 0
verso_caso fissa-back fixed back 'Camera Front' 1
verso_caso fissa-nome-front fixed top 'USB Cam: Front Cam' 0
verso_caso fissa-nome-rear fixed unknown 'USB Cam: Rear Cam' 1
verso_caso fissa-senza-indizi fixed unknown 'Camera' 0
sh "echo unknown >$SYS/removable; echo unknown >$SYS/physical_location/panel; echo chuwi_webcam_finta >$SYS/nome_v4l2" >/dev/null
sh "logcat -d -s ExtCamDev:I | grep verso" >"$D/provider-verso.txt" || true
tail -n 8 "$D/provider-verso.txt"

echo "== 6. Crash e SELinux sull'intera prova"
sh "logcat -d -b crash" >"$D/crash.txt" || true
[ -s "$D/crash.txt" ] && problema "processi caduti durante la prova (vedere crash.txt)"
sh "ls /data/tombstones 2>/dev/null | grep -v '\.pb$' | head -n 20" >"$D/tombstone.txt" || true
[ -s "$D/tombstone.txt" ] && problema "tombstone trovati in /data/tombstones (vedere tombstone.txt)"
sh "logcat -d -b all" >"$D/logcat.txt" || true
sh "dmesg" >"$D/dmesg.txt" || true
avc_nostri "$D/logcat.txt" "$D/dmesg.txt" >"$D/avc-nostri.txt"
grep -h 'avc:.*denied' "$D/logcat.txt" "$D/dmesg.txt" | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-tutti.txt" || true
if [ -s "$D/avc-nostri.txt" ]; then
    problema "rifiuti SELinux di provider/cameraserver ($(wc -l <"$D/avc-nostri.txt")): vedere avc-nostri.txt"
    head -n 8 "$D/avc-nostri.txt"
else
    echo "nessun rifiuto SELinux di provider e cameraserver (su $(wc -l <"$D/avc-tutti.txt") rifiuti complessivi: avc-tutti.txt, il resto e' degli strumenti di prova in dominio su)"
fi
[ "$(cs_prov)" = "$PROV0" ] || problema "il provider ha cambiato pid durante la prova ($PROV0 -> $(cs_prov))"
[ "$(cs_cam)" = "$CAM0" ] || problema "cameraserver ha cambiato pid durante la prova ($CAM0 -> $(cs_cam))"

echo "== Spegnimento della VM"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true

echo "Registri e fotogrammi: $D"
if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
