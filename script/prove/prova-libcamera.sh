#!/usr/bin/env bash
# Prova ripetibile del passo 5.2 (libcamera in AOSP, binario 5-B). Da lanciare sul server come nicfio, senza sudo.
# Parte in background (--primo-piano per restare in primo piano). Ultima riga: "LIBCAMERA: SI" oppure "LIBCAMERA: NO (<motivo>)".
# Porta adb dell'host: 5596 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della propria porta.
#
# Metodo. In QEMU non c'e' nessuna fotocamera vera: si usa vimc, la fotocamera virtuale del kernel (modulo, CONFIG_VIDEO_VIMC=m in
# kernel/android.config, caricato qui con modprobe), che libcamera conosce con una pipeline dedicata. Si prova con lo strumento
# cam e con le componenti vere del prodotto: libcamera, moduli IPA, ueventd e permessi dei nodi, SELinux.
# NON provato qui (resta da provare sul tablet): la pipeline "simple" con l'elaborazione software (softISP) su un sensore Bayer vero:
# in QEMU vimc usa la sua pipeline, non "simple"; di "simple" e della softISP si verifica solo che sono compilate dentro libcamera e che
# il modulo IPA softisp e' installato.
#
# Fasi:
#  1. contenuto dell'immagine: librerie, moduli IPA (softisp, vimc), dati degli IPA, strumento cam, servizio di prova; SELinux enforcing;
#     simple e softISP presenti dentro libcamera.so;
#  2. vimc: modprobe, nodi /dev/media0, /dev/video*, /dev/v4l-subdev* con proprietario system:camera e le etichette attese;
#  3. da terminale (adb root, dominio su): "cam --list" elenca la fotocamera di vimc; "cam" salva 5 fotogrammi PPM; il registro mostra le
#     pipeline "simple" e "vimc" registrate e i moduli IPA caricati; i fotogrammi sono validi (non neri, non piatti, dimensione giusta);
#  4. nel dominio proprio (servizio di init chuwi-libcamera-scatto, dominio libcamera_cam, utente system): stessa cosa, e nessun
#     rifiuto SELinux di libcamera_cam o dei suoi tipi;
#  5. controllo del controllo: il controllo dei fotogrammi sa dire NO su un fotogramma nero e su uno piatto (autoprova);
#  6. nessun crash, nessun tombstone, il provider delle webcam (5-D) e cameraserver non sono stati toccati.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_LIBCAMERA_LOG:-$LAVORO/log}
NOME=prova-libcamera
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5596}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")/libcamera
GUEST_SHELL=/data/local/tmp/libcamera
GUEST_SERV=/data/vendor/libcamera
SERVIZIO=chuwi-libcamera-scatto
PROVIDER=android.hardware.camera.provider-V1-external-service
MODULO_VIMC=""
FOTOGRAMMI=5

usage() {
    cat <<'EOS'
uso: prova-libcamera.sh [--prodotti <cartella>] [--modulo-vimc <file.ko>] [--primo-piano]
     prova-libcamera.sh --stato
     prova-libcamera.sh --help

Prova del passo 5.2 in QEMU: libcamera compilata in AOSP, con la fotocamera virtuale vimc del kernel; si salva un fotogramma
da terminale (cam). Vedere l'intestazione dello script per le fasi e per cio' che NON prova (pipeline "simple" con la softISP
su un sensore vero: sul tablet).
  --prodotti DIR      prodotti della build (in sola lettura), che devono contenere libcamera e lo strumento cam (build userdebug del
                      nostro bersaglio dopo prepara-libcamera.sh); predefinito aosp/out/target/product/chuwiandroid_x86_64
  --modulo-vimc FILE  vimc.ko gia' compilato, da usare se il kernel dell'immagine non ha vimc (CONFIG_VIDEO_VIMC=m non ancora
                      compilato): senza questa opzione la prova esige che il modulo ci sia nell'immagine
  --primo-piano       non si stacca: scrive sul terminale (di serie parte in background e scrive nel registro)
Porta adb della VM: 5596 (QEMU_PORTA_ADB). Registri e fotogrammi: /media/CHUWI-ANDROID/log/prova-libcamera-<data>/ (il registro
generale e' prova-libcamera-<data>.log). Stato: log/prova-libcamera.stato. Serve python3 sul server.
Ultima riga: LIBCAMERA: SI | LIBCAMERA: NO (<motivo>).
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "LIBCAMERA: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
PRIMO_PIANO=0
INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-libcamera.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --modulo-vimc) [ $# -ge 2 ] || { echo "prova-libcamera.sh: manca il valore di --modulo-vimc" >&2; exit 2; }; MODULO_VIMC=$2; shift 2 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) INTERNO=1; PRIMO_PIANO=1; shift ;;
        *) echo "prova-libcamera.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    stato "IN CORSO"
    setsid nohup bash "$SELF" --interno --prodotti "$PRODOTTI" ${MODULO_VIMC:+--modulo-vimc "$MODULO_VIMC"} >"$REG" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!)."
    echo "Registro: $REG"
    echo "Controllo: $SELF --stato   (ultima riga del registro: LIBCAMERA: SI/NO)"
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

MANCANO=""
for f in /vendor/lib64/libcamera.so /vendor/lib64/libcamera-base.so /vendor/lib64/libcamera/ipa/ipa_softisp.so \
         /vendor/lib64/libcamera/ipa/ipa_vimc.so /vendor/etc/libcamera/ipa/softisp/uncalibrated.yaml \
         /vendor/etc/libcamera/ipa/vimc/vimc.conf /vendor/bin/cam /vendor/etc/init/libcamera-cam.rc /odm/etc/ueventd.rc; do
    sh "ls $f >/dev/null 2>&1 && echo si || echo no" | grep -q si || MANCANO="$MANCANO $f"
done
if [ -n "$MANCANO" ]; then
    finale "NO (manca nell'immagine:$MANCANO)"
    exit 1
fi
sh "ls -lZ /vendor/bin/cam /vendor/lib64/libcamera.so" >"$D/etichette-immagine.txt"
cat "$D/etichette-immagine.txt"
grep -q 'libcamera_cam_exec' "$D/etichette-immagine.txt" || problema "/vendor/bin/cam non ha l'etichetta libcamera_cam_exec (file_contexts)"
sh "cam --version" >"$D/versione.txt"
echo "cam --version: $(tr '\n' ' ' <"$D/versione.txt")"
grep -q 'v0.8.0\|0\.8\.0' "$D/versione.txt" || problema "cam --version non dice 0.8.0 ($(head -n 1 "$D/versione.txt"))"
# simple e softISP sono dentro libcamera.so (stringhe dei file sorgente / dei nomi di categoria)
sh "grep -c SoftwareIsp /vendor/lib64/libcamera.so" >"$D/softisp-in-libcamera.txt"
[ "$(head -n 1 "$D/softisp-in-libcamera.txt" | tr -d ' ')" -ge 1 ] 2>/dev/null || problema "la softISP non risulta dentro libcamera.so (nessuna occorrenza di SoftwareIsp)"
sh "grep -c SimplePipeline /vendor/lib64/libcamera.so" >"$D/simple-in-libcamera.txt"
[ "$(head -n 1 "$D/simple-in-libcamera.txt" | tr -d ' ')" -ge 1 ] 2>/dev/null || problema "la pipeline simple non risulta dentro libcamera.so (nessuna occorrenza di SimplePipeline)"

cs_prov() { sh "pidof $PROVIDER" | tr -d ' '; }
cs_cam() { sh "pidof cameraserver" | tr -d ' '; }
PROV0=$(cs_prov)
CAM0=$(cs_cam)
echo "pid: provider webcam '$PROV0', cameraserver '$CAM0'"

# ---- 2. vimc -------------------------------------------------------------------------------------------------------
echo "== 2. Fotocamera virtuale vimc"
sh "modprobe -d /vendor/lib/modules vimc; echo modprobe=\$?" >"$D/vimc-carica.txt"
if ! grep -q 'modprobe=0' "$D/vimc-carica.txt"; then
    if [ -n "$MODULO_VIMC" ]; then
        sh "mkdir -p $GUEST_SHELL"
        A push "$MODULO_VIMC" $GUEST_SHELL/vimc.ko >/dev/null
        sh "modprobe -d /vendor/lib/modules v4l2-tpg; modprobe -d /vendor/lib/modules videobuf2-vmalloc; modprobe -d /vendor/lib/modules videobuf2-dma-contig; insmod $GUEST_SHELL/vimc.ko; echo insmod=\$?" >>"$D/vimc-carica.txt"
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
cat "$D/nodi.txt"
grep -q '/dev/media0' "$D/nodi.txt" || { finale "NO (vimc caricato ma manca /dev/media0)"; exit 1; }
grep -q 'system *camera' "$D/nodi.txt" || problema "i nodi non sono system:camera (ueventd.rc in /odm/etc: regole /dev/media* e /dev/v4l-subdev*)"
grep '/dev/media0' "$D/nodi.txt" | grep -q 'libcamera_media_device' || problema "/dev/media0 non ha l'etichetta libcamera_media_device (file_contexts)"
grep '/dev/v4l-subdev' "$D/nodi.txt" | grep -qv 'libcamera_media_device' && problema "qualche /dev/v4l-subdev* non ha l'etichetta libcamera_media_device"
sh "cat /sys/class/media/media0/model 2>&1; ls /sys/class/media" >"$D/media-sysfs.txt"

# ---- 3. Da terminale (adb root) ---------------------------------------------------------------------------------
echo "== 3. cam da terminale (adb root)"
sh "rm -rf $GUEST_SHELL/out; mkdir -p $GUEST_SHELL/out"
LIVELLI="*:INFO,Camera:DEBUG,IPAManager:DEBUG,Pipeline:DEBUG"
sh "LIBCAMERA_LOG_LEVELS='$LIVELLI' LIBCAMERA_LOG_FILE=$GUEST_SHELL/out/lista.log cam --list; echo CODICE=\$?" >"$D/cam-lista.txt"
cat "$D/cam-lista.txt"
grep -q 'CODICE=0' "$D/cam-lista.txt" || problema "cam --list e' uscito con errore ($(grep CODICE "$D/cam-lista.txt"))"
grep -qi "Sensor B\|vimc" "$D/cam-lista.txt" || problema "cam --list non elenca la fotocamera di vimc ($(head -n 3 "$D/cam-lista.txt" | tr '\n' ' '))"
sh "LIBCAMERA_LOG_LEVELS='$LIVELLI' LIBCAMERA_LOG_FILE=$GUEST_SHELL/out/scatto.log timeout 90 cam --camera=1 --capture=$FOTOGRAMMI --file=$GUEST_SHELL/out/shell-#.ppm; echo CODICE=\$?" >"$D/cam-scatto.txt"
tail -n 12 "$D/cam-scatto.txt"
grep -q 'CODICE=0' "$D/cam-scatto.txt" || problema "cam --capture e' uscito con errore ($(grep CODICE "$D/cam-scatto.txt"))"
mkdir -p "$D/shell"
A pull $GUEST_SHELL/out/. "$D/shell/" >/dev/null 2>&1 || true
N=$(ls "$D"/shell/shell-*.ppm 2>/dev/null | wc -l)
echo "fotogrammi salvati da terminale: $N (attesi $FOTOGRAMMI)"
[ "$N" -ge 1 ] || problema "cam non ha salvato nessun fotogramma da terminale"
[ "$N" -ge "$FOTOGRAMMI" ] || problema "cam ha salvato $N fotogrammi su $FOTOGRAMMI"
BUONI=0
for f in "$D"/shell/shell-*.ppm; do
    [ -f "$f" ] || continue
    python3 -I "$AQUI/controlla-fotogramma.py" "$f" >"$f.controllo" 2>&1 && BUONI=$((BUONI + 1)) || { echo "$(basename "$f"): $(tail -n 1 "$f.controllo")"; }
done
[ "$N" -eq 0 ] || echo "fotogrammi validi: $BUONI su $N: $(tail -n 1 "$(ls "$D"/shell/shell-*.ppm.controllo | head -n 1)")"
[ "$BUONI" -ge 1 ] || problema "nessun fotogramma da terminale e' valido (non nero, non piatto, dimensione giusta)"
[ "$BUONI" -eq "$N" ] || problema "$((N - BUONI)) fotogrammi da terminale non sono validi"
# Registro di libcamera: pipeline registrate e moduli IPA
for f in lista scatto; do
    [ -f "$D/shell/$f.log" ] || continue
    for et in "pipeline handler 'simple'" "pipeline handler 'vimc'" "ipa_softisp.so" "ipa_vimc.so"; do
        grep -q "$et" "$D/shell/$f.log" || problema "nel registro di libcamera ($f.log) manca '$et'"
    done
    break
done
[ -f "$D/shell/lista.log" ] || [ -f "$D/shell/scatto.log" ] || problema "cam non ha scritto il registro di libcamera (LIBCAMERA_LOG_FILE)"

# ---- 4. Dominio proprio ---------------------------------------------------------------------------------------------
echo "== 4. cam nel dominio proprio (servizio $SERVIZIO)"
sh "ls $GUEST_SERV >/dev/null 2>&1 && echo si || echo no" | grep -q si || problema "manca la cartella $GUEST_SERV (libcamera-cam.rc, on post-fs-data)"
sh "rm -f $GUEST_SERV/scatto-*.ppm $GUEST_SERV/scatto.log; start $SERVIZIO"
for ((i = 0; i < 90; i++)); do
    [ "$(sh "getprop init.svc.$SERVIZIO")" = stopped ] && [ "$i" -ge 2 ] && break
    sleep 1
done
echo "stato del servizio: $(sh "getprop init.svc.$SERVIZIO")"
sh "ls -lZ $GUEST_SERV" >"$D/servizio-file.txt"
cat "$D/servizio-file.txt"
mkdir -p "$D/servizio"
A pull $GUEST_SERV/. "$D/servizio/" >/dev/null 2>&1 || true
NS=$(ls "$D"/servizio/scatto-*.ppm 2>/dev/null | wc -l)
echo "fotogrammi salvati dal servizio: $NS (attesi $FOTOGRAMMI)"
sh "logcat -d -b all" >"$D/logcat.txt" || true
sh "dmesg" >"$D/dmesg.txt" || true
grep -h "$SERVIZIO" "$D/logcat.txt" "$D/dmesg.txt" | grep -i "exited\|killed\|could not\|failed" >"$D/servizio-init.txt" || true
cat "$D/servizio-init.txt"
grep -q 'exited with status 0' "$D/servizio-init.txt" || problema "il servizio $SERVIZIO non e' uscito con stato 0 (init: $(head -n 2 "$D/servizio-init.txt" | tr '\n' ' '))"
[ "$NS" -ge "$FOTOGRAMMI" ] || problema "il servizio nel dominio proprio ha salvato $NS fotogrammi su $FOTOGRAMMI"
BUONI=0
for f in "$D"/servizio/scatto-*.ppm; do
    [ -f "$f" ] || continue
    python3 -I "$AQUI/controlla-fotogramma.py" "$f" >"$f.controllo" 2>&1 && BUONI=$((BUONI + 1)) || echo "$(basename "$f"): $(tail -n 1 "$f.controllo")"
done
[ "$BUONI" -eq "$NS" ] && [ "$NS" -ge 1 ] || problema "fotogrammi del servizio non validi ($BUONI su $NS)"

# ---- 5. Crash e SELinux sull'intera prova -----------------------------------------------------------------------
echo "== 5. Crash e SELinux"
sh "logcat -d -b crash" >"$D/crash.txt" || true
[ -s "$D/crash.txt" ] && problema "processi caduti durante la prova (vedere crash.txt)"
sh "ls /data/tombstones 2>/dev/null | grep -v '\.pb$' | head -n 20" >"$D/tombstone.txt" || true
[ -s "$D/tombstone.txt" ] && problema "tombstone trovati in /data/tombstones (vedere tombstone.txt)"
grep -h 'avc:.*denied' "$D/logcat.txt" "$D/dmesg.txt" | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-tutti.txt" || true
grep -E 'scontext=u:r:libcamera_cam:|tcontext=u:object_r:(libcamera_[a-z_]*):' "$D/avc-tutti.txt" >"$D/avc-nostri.txt" || true
if [ -s "$D/avc-nostri.txt" ]; then
    problema "rifiuti SELinux di libcamera_cam o dei suoi tipi ($(wc -l <"$D/avc-nostri.txt")): vedere avc-nostri.txt e correggere hal/libcamera/sepolicy"
    head -n 12 "$D/avc-nostri.txt"
else
    echo "nessun rifiuto SELinux di libcamera_cam (su $(wc -l <"$D/avc-tutti.txt") rifiuti complessivi: avc-tutti.txt, il resto e' di altri componenti o del dominio su)"
fi
if [ -n "$PROV0" ]; then
    [ "$(cs_prov)" = "$PROV0" ] || problema "il provider delle webcam (5-D) ha cambiato pid durante la prova ($PROV0 -> $(cs_prov))"
fi
[ -z "$CAM0" ] || [ "$(cs_cam)" = "$CAM0" ] || problema "cameraserver ha cambiato pid durante la prova ($CAM0 -> $(cs_cam))"
sh "dumpsys media.camera" | grep -m1 -i 'Number of camera devices' >"$D/dumpsys-camere.txt" || true
echo "nota: $(cat "$D/dumpsys-camere.txt" 2>/dev/null) (le fotocamere di vimc non sono MJPEG: l'HAL delle webcam le deve scartare; l'HAL di libcamera e' del binario 5-C)"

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
