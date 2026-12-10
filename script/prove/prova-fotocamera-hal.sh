#!/usr/bin/env bash
# Prova ripetibile del passo 5.3 (HAL fotocamera di libcamera, binario 5-C). Da lanciare sul server come nicfio, senza sudo.
# Parte in background (--primo-piano per restare in primo piano). Ultima riga: "FOTOCAMERA HAL: SI" oppure
# "FOTOCAMERA HAL: NO (<motivo>)". Porta adb dell'host: 5597 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della
# propria porta.
#
# Metodo. In QEMU non c'e' nessuna fotocamera vera: si usa vimc, la fotocamera virtuale del kernel (modulo, CONFIG_VIDEO_VIMC=m
# in kernel/android.config), caricata qui con modprobe. Il provider della HAL (servizio
# android.hardware.camera.provider-V1-libcamera-service, istanza libcamera/0) la vede solo se vimc c'e' quando parte, quindi dopo
# il modprobe lo si riavvia (la HAL non segue il collegamento a caldo: libcamera e' costruita senza udev). Tutto il resto e'
# quello vero del prodotto: ueventd e permessi, SELinux (dominio hal_camera_libcamera), HAL di libcamera, provider AIDL,
# cameraserver, un client camera2 NDK (chuwi-webcam-prova, di hal/webcam/prova, solo build userdebug) che chiede l'anteprima
# attraverso cameraserver, come farebbe un'app.
# NON provato qui (resta da provare sul tablet, gate 5.3): le fotocamere vere (pipeline "simple" con l'ISP software su un sensore
# Bayer, GC5035 e GC8034), posizione e rotazione vere dal firmware, l'anteprima nelle quattro rotazioni; e in generale lo scatto
# JPEG (nessun client della prova lo chiede) e piu' flussi insieme.
#
# Fasi:
#  0. autoprova del controllo dei fotogrammi (deve dire NO su un fotogramma nero e su uno piatto);
#  1. contenuto dell'immagine: HAL, provider, servizio, rc, VINTF, camera_hal.yaml, proprieta' ro.hardware.camera, etichetta e
#     dominio SELinux del servizio, servizi registrati (libcamera/0 e, accanto, external/0 di 5-D), nessuna camera all'avvio;
#  2. vimc: modprobe, nodi, riavvio del provider; Android elenca UNA fotocamera, di tipo libcamera e non external (i due provider
#     non si sovrappongono), con la posizione dichiarata in camera_hal.yaml (anteriore);
#  3. anteprima attraverso cameraserver (client NDK): un fotogramma salvato come PPM, non nero, non piatto, della dimensione
#     chiesta, a due dimensioni (la seconda attraversa la conversione RGB -> NV12 con scalatura zero), piu' flusso continuo
#     (almeno 10 fotogrammi) e tre aperture di fila;
#  4. il provider esterno di 5-D (se c'e') e' vivo e non ha cambiato pid; nessun crash, nessun tombstone; nessun rifiuto SELinux
#     di hal_camera_libcamera.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_FOTOCAMERA_HAL_LOG:-$LAVORO/log}
NOME=prova-fotocamera-hal
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5597}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")/libcamera          # controlla-fotogramma.py e' lo stesso di prova-libcamera.sh (5-B)
GUEST=/data/local/tmp/fotocamera-hal
SERVIZIO=vendor.camera.provider-libcamera
BINARIO=android.hardware.camera.provider-V1-libcamera-service
PROVIDER_ESTERNO=android.hardware.camera.provider-V1-external-service
DOMINIO=hal_camera_libcamera
MODULO_VIMC=""
CLIENT=chuwi-webcam-prova

usage() {
    cat <<'EOS'
uso: prova-fotocamera-hal.sh [--prodotti <cartella>] [--modulo-vimc <file.ko>] [--primo-piano]
     prova-fotocamera-hal.sh --stato
     prova-fotocamera-hal.sh --help

Prova del passo 5.3 in QEMU: la HAL di libcamera collegata al servizio fotocamera di Android; Android elenca la fotocamera
virtuale vimc e un client camera2 (NDK) ne mostra l'anteprima attraverso cameraserver. Vedere l'intestazione dello script per le
fasi e per cio' che NON prova (fotocamere vere e rotazioni: sul tablet).
  --prodotti DIR      prodotti della build (in sola lettura), che devono contenere la HAL fotocamera (build userdebug del nostro
                      bersaglio dopo prepara-libcamera.sh), il client chuwi-webcam-prova e il modulo vimc; predefinito
                      aosp/out/target/product/chuwiandroid_x86_64
  --modulo-vimc FILE  vimc.ko gia' compilato, da usare se il kernel dell'immagine non ha vimc (CONFIG_VIDEO_VIMC=m non ancora
                      compilato): senza questa opzione la prova esige che il modulo ci sia nell'immagine
  --primo-piano       non si stacca: scrive sul terminale (di serie parte in background e scrive nel registro)
Porta adb della VM: 5597 (QEMU_PORTA_ADB). Registri e fotogrammi: /media/CHUWI-ANDROID/log/prova-fotocamera-hal-<data>/ (il
registro generale e' prova-fotocamera-hal-<data>.log; PROVA_FOTOCAMERA_HAL_LOG cambia la cartella). Stato:
log/prova-fotocamera-hal.stato. Serve python3 sul server.
Ultima riga: FOTOCAMERA HAL: SI | FOTOCAMERA HAL: NO (<motivo>).
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "FOTOCAMERA HAL: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
PRIMO_PIANO=0
INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-fotocamera-hal.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --modulo-vimc) [ $# -ge 2 ] || { echo "prova-fotocamera-hal.sh: manca il valore di --modulo-vimc" >&2; exit 2; }; MODULO_VIMC=$2; shift 2 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) INTERNO=1; PRIMO_PIANO=1; shift ;;
        *) echo "prova-fotocamera-hal.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    stato "IN CORSO"
    setsid nohup bash "$SELF" --interno --prodotti "$PRODOTTI" ${MODULO_VIMC:+--modulo-vimc "$MODULO_VIMC"} >"$REG" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!)."
    echo "Registro: $REG"
    echo "Controllo: $SELF --stato   (ultima riga del registro: FOTOCAMERA HAL: SI/NO)"
    exit 0
fi

[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
command -v python3 >/dev/null 2>&1 || { finale "NO (manca python3 sul server)"; exit 1; }
[ -f "$AQUI/controlla-fotogramma.py" ] || { finale "NO (manca $AQUI/controlla-fotogramma.py)"; exit 1; }
[ -z "$MODULO_VIMC" ] || [ -f "$MODULO_VIMC" ] || { finale "NO (file --modulo-vimc non trovato: $MODULO_VIMC)"; exit 1; }
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"
echo "Cartella della prova: $D"

PRIMA_ACCESA=0
pulizia() {
    set +e
    if [ "$PRIMA_ACCESA" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1
    fi
}
trap pulizia EXIT

SERIALE=127.0.0.1:$PORTA
A() { timeout 120 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

# ---- 0. Controllo del controllo (senza VM) ---------------------------------------------------------------------
echo "== 0. Autoprova del controllo dei fotogrammi"
python3 -I "$AQUI/controlla-fotogramma.py" --autoprova >"$D/autoprova.txt" 2>&1 || { cat "$D/autoprova.txt"; finale "NO (il controllo dei fotogrammi non sa dire NO su un fotogramma nero o piatto)"; exit 1; }
cat "$D/autoprova.txt"

# ---- 1. VM e contenuto dell'immagine ----------------------------------------------------------------------------
echo "== 1. VM e contenuto dell'immagine"
PRIMA_ACCESA=1
# R-D5b: in QEMU con vimc nessun sensore ACPI ne' camera USB interna: le funzioni di fotocamera (APEX com.chuwiandroid.camera.*) si
# accendono con il ripiego androidboot.chuwi.camere=entrambe (hal/fotocamera/camere_funzioni.cpp).
QEMU_CMDLINE="androidboot.chuwi.camere=entrambe ${QEMU_CMDLINE:-}" QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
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

MANCANO=""
for f in /vendor/lib64/hw/camera.libcamera.so /vendor/lib64/camera.device-libcamera-impl.so \
         /vendor/lib64/android.hardware.camera.provider-V1-libcamera-impl.so /vendor/bin/hw/$BINARIO \
         /vendor/etc/init/$BINARIO.rc /vendor/etc/libcamera/camera_hal.yaml /vendor/lib64/libcamera.so \
         /vendor/lib64/libcamera/ipa/ipa_vimc.so /system/bin/$CLIENT /odm/etc/ueventd.rc; do
    sh "ls $f >/dev/null 2>&1 && echo si || echo no" | grep -q si || MANCANO="$MANCANO $f"
done
if [ -n "$MANCANO" ]; then
    finale "NO (manca nell'immagine:$MANCANO)"
    exit 1
fi
[ "$(sh getprop ro.hardware.camera | tr -d ' ')" = libcamera ] || problema "ro.hardware.camera non e' libcamera ($(sh getprop ro.hardware.camera))"
sh "ls -lZ /vendor/bin/hw/$BINARIO /vendor/lib64/hw/camera.libcamera.so" >"$D/etichette-immagine.txt"
cat "$D/etichette-immagine.txt"
grep -q "${DOMINIO}_exec" "$D/etichette-immagine.txt" || problema "/vendor/bin/hw/$BINARIO non ha l'etichetta ${DOMINIO}_exec (file_contexts)"
sh "grep -rl 'ICameraProvider/libcamera/0' /vendor/etc/vintf" >"$D/vintf.txt" || true
[ -s "$D/vintf.txt" ] || problema "la dichiarazione VINTF di ICameraProvider/libcamera/0 non e' in /vendor/etc/vintf"
sh "pm list features" >"$D/funzioni.txt"
echo "funzioni di fotocamera dichiarate: $(grep -i camera "$D/funzioni.txt" | tr '\n' ' ')"
for f in android.hardware.camera.any android.hardware.camera.front android.hardware.camera; do
    grep -qE "^feature:$f( |$)" "$D/funzioni.txt" || problema "manca la funzione $f (CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=true, predefinito, con androidboot.chuwi.camere=entrambe)"
done
sh "ls -d /apex/com.chuwiandroid.camera.front /apex/com.chuwiandroid.camera.back 2>&1; getprop vendor.chuwi.camere.fonte" >"$D/apex-funzioni.txt"
echo "APEX delle funzioni: $(tr '\n' ' ' <"$D/apex-funzioni.txt")"
[ "$(grep -c '^/apex/com.chuwiandroid.camera\.\(front\|back\)$' "$D/apex-funzioni.txt")" = 2 ] || problema "gli APEX delle funzioni di fotocamera non sono entrambi attivi con il ripiego entrambe"

cs_prov() { sh "pidof $BINARIO" | tr -d ' '; }
cs_ext() { sh "pidof $PROVIDER_ESTERNO" | tr -d ' '; }
cs_cam() { sh "pidof cameraserver" | tr -d ' '; }
PROV0=$(cs_prov)
EXT0=$(cs_ext)
CAM0=$(cs_cam)
echo "pid: provider libcamera '$PROV0', provider webcam '$EXT0', cameraserver '$CAM0'"
[ -n "$PROV0" ] || problema "il servizio $BINARIO non gira all'avvio (vedere logcat-avvio.txt)"
[ -n "$CAM0" ] || problema "cameraserver non gira"
dominio_di() { sh "cat /proc/$1/attr/current" | tr -d '\0 \r\n'; }
if [ -n "$PROV0" ]; then
    echo "dominio SELinux del servizio: $(dominio_di "$PROV0")"
    [ "$(dominio_di "$PROV0")" = "u:r:$DOMINIO:s0" ] || problema "il servizio non gira nel dominio $DOMINIO ($(dominio_di "$PROV0"))"
fi
sh "service list" | grep -i "camera" >"$D/service-list.txt" || true
grep -q 'ICameraProvider/libcamera/0' "$D/service-list.txt" || problema "il servizio ICameraProvider/libcamera/0 non e' registrato (service list)"
if [ -n "$EXT0" ]; then
    grep -q 'ICameraProvider/external/0' "$D/service-list.txt" || problema "il servizio ICameraProvider/external/0 (5-D) non e' registrato (service list)"
fi
sh "dumpsys media.camera" >"$D/dumpsys-senza.txt"
N0=$(grep -m1 -i 'Number of camera devices' "$D/dumpsys-senza.txt" | grep -o '[0-9]*$' || true)
echo "dumpsys media.camera senza vimc: dispositivi '$N0'"
[ "$N0" = 0 ] || problema "senza fotocamere dumpsys media.camera non dichiara zero dispositivi (letto '$N0')"
sh "logcat -d -b all" >"$D/logcat-avvio.txt"
sh "dmesg" >"$D/dmesg-avvio.txt"
grep -E "libcamera|LibcameraProvider|camera.libcamera|CameraHal|HAL" "$D/logcat-avvio.txt" | grep -iE "camera" >"$D/hal-avvio.txt" || true
grep -iE "Failed to load|Could not load camera HAL|not valid|HAL configuration file" "$D/hal-avvio.txt" >"$D/hal-avvio-errori.txt" || true
[ ! -s "$D/hal-avvio-errori.txt" ] || problema "la HAL o il provider segnalano errori all'avvio (hal-avvio-errori.txt): $(head -n 2 "$D/hal-avvio-errori.txt" | tr '\n' ' ' | cut -c1-200)"

# ---- 2. vimc e riavvio del provider --------------------------------------------------------------------------------
echo "== 2. Fotocamera virtuale vimc"
sh "mkdir -p $GUEST"
sh "modprobe -d /vendor/lib/modules vimc; echo modprobe=\$?" >"$D/vimc-carica.txt"
if ! grep -q 'modprobe=0' "$D/vimc-carica.txt"; then
    if [ -n "$MODULO_VIMC" ]; then
        A push "$MODULO_VIMC" $GUEST/vimc.ko >/dev/null
        sh "modprobe -d /vendor/lib/modules v4l2-tpg; modprobe -d /vendor/lib/modules videobuf2-vmalloc; modprobe -d /vendor/lib/modules videobuf2-dma-contig; insmod $GUEST/vimc.ko; echo insmod=\$?" >>"$D/vimc-carica.txt"
    fi
fi
cat "$D/vimc-carica.txt"
if ! grep -q 'modprobe=0\|insmod=0' "$D/vimc-carica.txt"; then
    sh dmesg | tail -n 15 >"$D/vimc-dmesg.txt"
    finale "NO (vimc non si carica: il kernel dell'immagine non ha CONFIG_VIDEO_VIMC=m? va ricompilato (kernel/android.config sezione 23), oppure --modulo-vimc)"
    exit 1
fi
sleep 3
sh "ls -lZ /dev/media* /dev/v4l-subdev* /dev/video* 2>&1" >"$D/nodi.txt"
grep -q '/dev/media0' "$D/nodi.txt" || { finale "NO (vimc caricato ma manca /dev/media0)"; exit 1; }
grep -q 'system *camera' "$D/nodi.txt" || problema "i nodi non sono system:camera (hal/webcam/ueventd.rc in /odm/etc)"

# Prova di una HAL piu' recente di quella dell'immagine, senza rifare l'immagine (CHUWI_HAL_SOSTITUTIVA=<camera.libcamera.so>):
# montata sopra /vendor/lib64/hw/camera.libcamera.so con un bind mount (vale fino al riavvio della VM).
if [ -n "${CHUWI_HAL_SOSTITUTIVA:-}" ]; then
    A push "$CHUWI_HAL_SOSTITUTIVA" $GUEST/camera.libcamera.so >/dev/null
    sh "chcon u:object_r:vendor_file:s0 $GUEST/camera.libcamera.so; mount --bind $GUEST/camera.libcamera.so /vendor/lib64/hw/camera.libcamera.so; echo mount=\$?" | grep -q 'mount=0' || problema "HAL sostitutiva: bind mount non riuscito"
    echo "HAL sostitutiva montata: $CHUWI_HAL_SOSTITUTIVA"
fi
# Altri file piu' recenti di quelli dell'immagine: CHUWI_FILE_SOSTITUTIVI="<file locale>=<percorso nella VM> ..." (stesso bind mount).
for coppia in ${CHUWI_FILE_SOSTITUTIVI:-}; do
    A push "${coppia%%=*}" "$GUEST/sostituto.tmp" >/dev/null
    sh "F=$GUEST/s-\$(basename ${coppia#*=}); mv $GUEST/sostituto.tmp \$F; chmod 755 \$F; chcon \$(ls -Z ${coppia#*=} | cut -d' ' -f1) \$F; mount --bind \$F ${coppia#*=}; echo mount=\$?" | grep -q 'mount=0' || problema "file sostitutivo ${coppia#*=}: bind mount non riuscito"
    echo "file sostitutivo montato: ${coppia#*=}"
done
echo "riavvio del provider ($SERVIZIO)"
sh "stop $SERVIZIO"
sleep 2
sh "start $SERVIZIO"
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
if ! attendi_camere 1 40; then
    echo "la fotocamera non compare: riavvio cameraserver e riprovo (nota: se serve, cameraserver non segue un provider che riparte)"
    sh "pkill cameraserver || killall cameraserver"
    sleep 5
    attendi_camere 1 40 || problema "dopo il riavvio del provider Android non elenca la fotocamera di vimc (dumpsys media.camera)"
fi
sleep 2
PROV1=$(cs_prov)
CAM1=$(cs_cam)
echo "pid dopo il riavvio: provider libcamera '$PROV1', cameraserver '$CAM1'"
[ -n "$PROV1" ] || problema "il servizio $BINARIO non gira dopo il riavvio"
[ -z "$PROV1" ] || [ "$(dominio_di "$PROV1")" = "u:r:$DOMINIO:s0" ] || problema "dopo il riavvio il servizio non gira nel dominio $DOMINIO ($(dominio_di "$PROV1"))"
sh "dumpsys media.camera" >"$D/dumpsys-vimc.txt"
sh "$CLIENT --elenco" >"$D/elenco.txt"
cat "$D/elenco.txt"
ID=$(sed -n 's/^PROVA: ELENCO [0-9]* *//p' "$D/elenco.txt" | awk '{print $1}')
[ "$(sed -n 's/^PROVA: ELENCO \([0-9]*\).*/\1/p' "$D/elenco.txt")" = 1 ] || problema "l'API camera2 non elenca esattamente una fotocamera ($(head -n 1 "$D/elenco.txt"))"
[ -n "$ID" ] || { finale "NO (l'API camera2 non elenca nessuna fotocamera dopo il caricamento di vimc)"; exit 1; }
echo "id della fotocamera: '$ID'"
# Nessuna sovrapposizione con il provider delle webcam USB (5-D): la camera e' del provider libcamera, nessuna e' external.
grep -o 'device@[0-9.]*/[a-z]*/[0-9]*' "$D/dumpsys-vimc.txt" | sort -u >"$D/dispositivi.txt" || true
echo "dispositivi nel dump di cameraserver: $(tr '\n' ' ' <"$D/dispositivi.txt")"
grep -q '/libcamera/' "$D/dispositivi.txt" || problema "nessun dispositivo device@.../libcamera/N nel dump di cameraserver (dumpsys-vimc.txt)"
grep -q '/external/' "$D/dispositivi.txt" && problema "compare anche un dispositivo external: il provider delle webcam ha preso nodi della fotocamera integrata (vedere dispositivi.txt e logcat)"
sh "logcat -d -b all | grep -iE 'ExternalCamera|does not support VIDEO_CAPTURE|Attempt to init camera device'" >"$D/provider-esterno-nodi.txt" || true
echo "il provider esterno ha esaminato i nodi di vimc? $(wc -l <"$D/provider-esterno-nodi.txt") righe in provider-esterno-nodi.txt (informativo)"
# Posizione dichiarata: anteriore (camera_hal.yaml, voce di vimc). Il client stampa LENS_FACING: 0 = FRONT, 1 = BACK, 2 = EXTERNAL.
sh "timeout 60 $CLIENT --id $ID --dimensione 640x480 --uscita $GUEST/informazioni.ppm; echo CODICE=\$?" >"$D/client-informazioni.txt"
FACING=$(sed -n "s/^PROVA: orientamento dell'obiettivo \([0-9]*\).*/\1/p" "$D/client-informazioni.txt" | head -n 1)
echo "posizione dell'obiettivo (LENS_FACING): '$FACING' (atteso 0 = anteriore)"
[ "$FACING" = 0 ] || problema "la posizione della fotocamera non e' anteriore (LENS_FACING '$FACING': camera_hal.yaml non letto o voce sbagliata?)"

# ---- 3. Anteprima attraverso cameraserver ---------------------------------------------------------------------------
echo "== 3. Anteprima attraverso cameraserver (client NDK)"
mkdir -p "$D/fotogrammi"
for dim in 640x480 1280x720; do
    sh "rm -f $GUEST/$dim.ppm; timeout 90 $CLIENT --id $ID --dimensione $dim --uscita $GUEST/$dim.ppm; echo CODICE=\$?" >"$D/client-$dim.txt"
    tail -n 4 "$D/client-$dim.txt"
    grep -q 'CODICE=0' "$D/client-$dim.txt" || problema "il client non ha ottenuto l'anteprima a $dim ($(grep CODICE "$D/client-$dim.txt"): $(grep -m1 'PROVA' "$D/client-$dim.txt" | tail -n 1))"
    A pull "$GUEST/$dim.ppm" "$D/fotogrammi/$dim.ppm" >/dev/null 2>&1 || true
    if [ -f "$D/fotogrammi/$dim.ppm" ]; then
        python3 -I "$AQUI/controlla-fotogramma.py" "$D/fotogrammi/$dim.ppm" >"$D/fotogrammi/$dim.controllo" 2>&1 && echo "fotogramma $dim: $(tail -n 1 "$D/fotogrammi/$dim.controllo")" \
            || problema "il fotogramma a $dim non e' valido: $(tail -n 1 "$D/fotogrammi/$dim.controllo")"
        head -c 20 "$D/fotogrammi/$dim.ppm" | head -n 2 | tail -n 1 | grep -q "^${dim/x/ }$" || problema "la dimensione del fotogramma non e' $dim ($(head -c 20 "$D/fotogrammi/$dim.ppm" | head -n 2 | tail -n 1))"
    else
        problema "il fotogramma a $dim non e' stato salvato"
    fi
done
sh "timeout 60 $CLIENT --id $ID --dimensione 640x480 --salta 2 --resta 8 --uscita $GUEST/continuo.ppm; echo CODICE=\$?" >"$D/client-continuo.txt"
RIC=$(sed -n 's/^PROVA: RICEVUTI \([0-9]*\) in.*/\1/p' "$D/client-continuo.txt" | head -n 1)
echo "flusso continuo: ${RIC:-0} fotogrammi in 8 s"
[ "${RIC:-0}" -ge 10 ] 2>/dev/null || problema "flusso continuo: meno di 10 fotogrammi in 8 s (${RIC:-0}) (client-continuo.txt)"
for i in 1 2 3; do
    sh "timeout 60 $CLIENT --id $ID --dimensione 640x480 --uscita $GUEST/giro-$i.ppm; echo CODICE=\$?" >"$D/client-giro-$i.txt"
    grep -q 'CODICE=0' "$D/client-giro-$i.txt" || problema "apertura numero $i di fila fallita ($(grep CODICE "$D/client-giro-$i.txt"))"
done

# Sequenza ripetuta apri/anteprima/chiudi e uno scatto JPEG con l'anteprima in corso (se il client lo sa fare: --jpeg).
echo "sequenza ripetuta di aperture (15) e scatto JPEG"
for i in $(seq 1 15); do
    sh "timeout 60 $CLIENT --id $ID --dimensione 640x480 --salta 1 --uscita $GUEST/rip.ppm; echo CODICE=\$?" >"$D/client-rip-$i.txt"
    grep -q 'CODICE=0' "$D/client-rip-$i.txt" || problema "apertura ripetuta numero $i fallita ($(grep CODICE "$D/client-rip-$i.txt"))"
done
if sh "$CLIENT --help 2>&1 | grep -q jpeg; echo \$?" | grep -q '^0'; then
    sh "timeout 60 $CLIENT --id $ID --dimensione 640x480 --salta 2 --jpeg $GUEST/scatto.jpg --uscita $GUEST/scatto.ppm; echo CODICE=\$?" >"$D/client-jpeg.txt"
    grep -q 'CODICE=0' "$D/client-jpeg.txt" && grep -q 'PROVA: JPEG [0-9]* byte, inizio ffd8' "$D/client-jpeg.txt" || problema "scatto JPEG non riuscito (client-jpeg.txt)"
    echo "scatto JPEG: $(grep 'PROVA: JPEG' "$D/client-jpeg.txt" | head -n 1)"
else
    problema "il client $CLIENT non riconosce --jpeg: lo scatto JPEG non e' provato"
fi

# ---- 4. Convivenza, crash, SELinux -----------------------------------------------------------------------------------
echo "== 4. Convivenza con 5-D, crash e SELinux"
[ -z "$EXT0" ] || [ "$(cs_ext)" = "$EXT0" ] || problema "il provider delle webcam (5-D) ha cambiato pid durante la prova ($EXT0 -> $(cs_ext))"
[ "$(cs_prov)" = "$PROV1" ] || problema "il provider libcamera ha cambiato pid durante le anteprime ($PROV1 -> $(cs_prov)): e' caduto?"
[ "$(cs_cam)" = "$CAM1" ] || problema "cameraserver ha cambiato pid durante le anteprime ($CAM1 -> $(cs_cam))"
sh "logcat -d -b all" >"$D/logcat.txt" || true
sh "dmesg" >"$D/dmesg.txt" || true
sh "logcat -d -b crash" >"$D/crash.txt" || true
[ -s "$D/crash.txt" ] && problema "processi caduti durante la prova (crash.txt)"
sh "ls /data/tombstones 2>/dev/null | grep -v '\.pb$' | head -n 20" >"$D/tombstone.txt" || true
[ -s "$D/tombstone.txt" ] && problema "tombstone trovati in /data/tombstones (tombstone.txt)"
grep -h 'avc:.*denied' "$D/logcat.txt" "$D/dmesg.txt" | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-tutti.txt" || true
grep -E "scontext=u:r:$DOMINIO:|tcontext=u:r:$DOMINIO:|tcontext=u:object_r:hal_camera_libcamera" "$D/avc-tutti.txt" >"$D/avc-nostri.txt" || true
if [ -s "$D/avc-nostri.txt" ]; then
    problema "rifiuti SELinux di $DOMINIO ($(wc -l <"$D/avc-nostri.txt")): vedere avc-nostri.txt e correggere hal/fotocamera/sepolicy"
    head -n 12 "$D/avc-nostri.txt"
else
    echo "nessun rifiuto SELinux di $DOMINIO (su $(wc -l <"$D/avc-tutti.txt") rifiuti complessivi: avc-tutti.txt)"
fi
grep -E "libcamera|LibcameraProvider|CameraHal|camera\.libcamera" "$D/logcat.txt" | grep -iE " (E|W) " >"$D/hal-avvisi.txt" || true
echo "avvisi/errori della HAL nel logcat: $(wc -l <"$D/hal-avvisi.txt") righe (hal-avvisi.txt, informativo)"
sh "cam --list" >"$D/cam-lista.txt" 2>&1 || true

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
