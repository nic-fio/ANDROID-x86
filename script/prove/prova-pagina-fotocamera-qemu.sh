#!/usr/bin/env bash
# Prova di pagina-fotocamera/pagina-fotocamera.sh in QEMU (binario 5-E, gate della pagina). Da lanciare sul server come nicfio,
# senza root, in background (--primo-piano per restare in primo piano). Ultima riga:
# "PAGINA FOTOCAMERA QEMU: SI" oppure "PAGINA FOTOCAMERA QEMU: NO (<motivo>)". Porta adb della VM: 5593 (QEMU_PORTA_ADB).
#
# Metodo: al posto del tablet c'e' una VM con i prodotti della nostra immagine; la fotocamera e' la webcam finta di
# prova-webcam.sh (modulo V4L2 nostro che imita i nodi di uvcvideo, MJPEG 640x480 e 1280x720, a 30 fps, sempre lo stesso
# fotogramma di testsrc2): si compila il modulo, si avvia la VM, si "collega" la webcam a caldo, si aspetta che Android la veda
# (dumpsys media.camera) e si lancia pagina-fotocamera.sh --automatico --seriale 127.0.0.1:5593. La pagina (Chromium della
# VM) mostra l'anteprima, scatta, registra e fa la videochiamata locale (di serie 1 minuto, --minuti per cambiare).
# Il microfono e' una scheda HDA virtuale con ingresso silenzioso (-audiodev none): c'e', cosi' si prova il percorso con audio,
# ma non capta voce (la pagina lo dice con un avviso, che non cambia l'esito); --senza-microfono toglie anche la scheda.
# Non parte se c'e' gia' una VM accesa (pgrep -af qemu-system): aspetta fino a 30 minuti che si spenga.
# NON prova: la qualita' reale di una webcam vera, i sensori del tablet (da provare sul Chuwi), la sospensione.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_PAGINA_FOTOCAMERA_LOG:-$LAVORO/log}
NOME=prova-pagina-fotocamera-qemu
STATO=$LOG/$NOME.stato
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
PROGETTO=$(cd "$AQUI/../.." && pwd)
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5593}
AVVIO_QEMU=${AVVIO_QEMU:-$AQUI/avvio-qemu.sh}
PAGINA=${PAGINA_FOTOCAMERA:-$AQUI/pagina-fotocamera/pagina-fotocamera.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SYS=/sys/devices/platform/chuwi-webcam-finta
GUEST=/data/local/tmp/webcam

usage() {
    cat <<'EOS'
uso: prova-pagina-fotocamera-qemu.sh [--prodotti <cartella>] [--modulo FILE] [--senza-microfono] [--primo-piano] [opzioni della pagina]
     prova-pagina-fotocamera-qemu.sh --stato | --help
Avvia una VM con la webcam finta di prova-webcam.sh (modulo V4L2 collegato a caldo) e lancia pagina-fotocamera.sh --automatico:
anteprima, foto, registrazione e videochiamata locale nel Chromium della VM. Ultima riga: PAGINA FOTOCAMERA QEMU: SI/NO (motivo).
  --prodotti DIR      prodotti della build (in sola lettura; predefinito aosp/out/target/product/chuwiandroid_x86_64) oppure
                      un'immagine disco UEFI (live.img, avviata con avvio-qemu.sh --disco --uefi)
  --modulo FILE       modulo chuwi_webcam_finta.ko gia' compilato (altrimenti lo compila hal/webcam/prova/modulo/compila.sh)
  --senza-microfono   niente scheda audio nella VM e pagina con --mic no
  --primo-piano       non si stacca (di serie parte in background)
Le altre opzioni (--minuti, --sec, --ris, --ris-chiamata, --fps-min, --mic, --browser) passano a pagina-fotocamera.sh;
di serie --minuti 1. Dati: log/pagina-fotocamera-<data>/ (della pagina) e log/prova-pagina-fotocamera-qemu-<data>/ (della prova).
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
FINALE_FATTO=0
D=""
PRIMA_ACCESA=0
finale() { # $1 = SI | NO (motivo)
    echo "PAGINA FOTOCAMERA QEMU: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
    FINALE_FATTO=1
}

PRIMO_PIANO=0
SENZA_MIC=0
MODULO_PRONTO=""
EXTRA_PAGINA=()
MINUTI_DATI=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) PRIMO_PIANO=1; shift ;;
        --senza-microfono) SENZA_MIC=1; shift ;;
        --prodotti | --modulo)
            [ $# -ge 2 ] || { echo "manca il valore di $1" >&2; exit 2; }
            case $1 in --prodotti) PRODOTTI=$2 ;; *) MODULO_PRONTO=$2 ;; esac
            shift 2 ;;
        --minuti | --sec | --ris | --ris-chiamata | --camera-chiamata | --mic | --fps-min | --browser)
            [ $# -ge 2 ] || { echo "manca il valore di $1" >&2; exit 2; }
            [ "$1" != --minuti ] || MINUTI_DATI=1
            EXTRA_PAGINA+=("$1" "$2")
            shift 2 ;;
        *) echo "argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
[ "$MINUTI_DATI" = 1 ] || EXTRA_PAGINA+=(--minuti 1)
# R-A8: l'automatico usa i flag di Chromium (permessi finti): Chromium non e' piu' nell'immagine, va installato a
# mano (adb install di ChromePublic.apk); senza --browser si resta su Chromium come prima. Da adeguare a Firefox.
case " ${EXTRA_PAGINA[*]} " in *" --browser "*) ;; *) EXTRA_PAGINA+=(--browser org.chromium.chrome.stable) ;; esac
[ "$SENZA_MIC" = 0 ] || EXTRA_PAGINA+=(--mic no)

mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    stato "IN CORSO"
    args=(--interno --prodotti "$PRODOTTI" "${EXTRA_PAGINA[@]}")
    [ -z "$MODULO_PRONTO" ] || args+=(--modulo "$MODULO_PRONTO")
    [ "$SENZA_MIC" = 0 ] || args+=(--senza-microfono)
    setsid nohup bash "$SELF" "${args[@]}" >"$REG" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!)."
    echo "Registro: $REG"
    echo "Controllo: $SELF --stato   (ultima riga del registro: PAGINA FOTOCAMERA QEMU: SI/NO)"
    exit 0
fi

[ -d "$PRODOTTI" ] || [ -f "$PRODOTTI" ] || { finale "NO (cartella dei prodotti o immagine non trovata: $PRODOTTI)"; exit 1; }
[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
[ -x "$PAGINA" ] || { finale "NO (manca $PAGINA)"; exit 1; }
command -v ffmpeg >/dev/null 2>&1 || { finale "NO (manca ffmpeg sul server)"; exit 1; }
stato "IN CORSO"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
echo "Cartella della prova: $D"

pulizia() {
    local rc=$?
    set +e
    if [ "$PRIMA_ACCESA" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1
    fi
    # uscita imprevista: lo stato non resta mai "IN CORSO" e la riga finale c'e' sempre
    if [ "$FINALE_FATTO" != 1 ]; then
        finale "NO (uscita imprevista dello script, codice $rc: vedere $D)"
        [ "$rc" -ne 0 ] || exit 1
    fi
}
trap pulizia EXIT
trap 'exit 143' TERM; trap 'exit 130' INT; trap 'exit 129' HUP

# server condiviso: una VM alla volta, e niente se c'e' qualcosa di Remotix
for _ in $(seq 1 180); do
    pgrep -af qemu-system >/dev/null || break
    echo "c'e' un'altra VM accesa (pgrep -af qemu-system): aspetto ($(date +%T))"
    sleep 10
done
if pgrep -af qemu-system >/dev/null; then finale "NO (un'altra VM e' rimasta accesa per 30 minuti)"; exit 1; fi
if pgrep -af -i remotix | grep -v -e pgrep -e "$NOME" >/dev/null; then
    finale "NO (c'e' qualcosa di Remotix acceso: non lo spengo, avvisare l'utente)"; exit 1
fi

echo "== 0. Fotogrammi MJPEG e modulo della webcam finta"
mkdir -p "$D/ok"
for dim in 640x480 1280x720; do
    ffmpeg -v error -y -f lavfi -i "testsrc2=size=$dim:rate=1" -frames:v 1 -pix_fmt yuvj420p -q:v 4 "$D/ok/${dim}_1.jpg" \
        || { finale "NO (ffmpeg non ha prodotto il fotogramma $dim)"; exit 1; }
done
MODULO=$D/chuwi_webcam_finta.ko
if [ -n "$MODULO_PRONTO" ]; then
    cp "$MODULO_PRONTO" "$MODULO"
else
    [ -x "$PROGETTO/hal/webcam/prova/modulo/compila.sh" ] || { finale "NO (manca $PROGETTO/hal/webcam/prova/modulo/compila.sh: usare --modulo)"; exit 1; }
    "$PROGETTO/hal/webcam/prova/modulo/compila.sh" "$MODULO" >"$D/compila-modulo.txt" 2>&1 || { finale "NO (compilazione del modulo fallita: $D/compila-modulo.txt)"; exit 1; }
fi

echo "== 1. VM (prodotti: $PRODOTTI)"
PRIMA_ACCESA=1
EXTRA_QEMU=""
[ "$SENZA_MIC" = 1 ] || EXTRA_QEMU="-audiodev none,id=chuwimic -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwimic"
if [ -f "$PRODOTTI" ]; then # immagine disco UEFI (live.img): come il tablet
    QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="$EXTRA_QEMU" "$AVVIO_QEMU" --disco "$PRODOTTI" --uefi 600 >"$D/avvio-qemu.txt" 2>&1 || true
else
    QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="$EXTRA_QEMU" "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
fi
tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI' || { finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"; exit 1; }
SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@" </dev/null; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
[ "$(sh getprop sys.boot_completed)" = 1 ] || { finale "NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"; exit 1; }
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 3

echo "== 2. Webcam finta collegata a caldo"
sh "mkdir -p $GUEST/ok"
A push "$MODULO" $GUEST/chuwi_webcam_finta.ko >/dev/null || { finale "NO (adb push del modulo non riuscito)"; exit 1; }
for f in "$D"/ok/*.jpg; do A push "$f" $GUEST/ok/ >/dev/null || { finale "NO (adb push di $f non riuscito)"; exit 1; }; done
sh "modprobe -d /vendor/lib/modules videobuf2-vmalloc; modprobe -d /vendor/lib/modules videobuf2-v4l2; modprobe -d /vendor/lib/modules videodev; insmod $GUEST/chuwi_webcam_finta.ko; echo insmod=\$?" >"$D/modulo-carica.txt"
grep -q 'insmod=0' "$D/modulo-carica.txt" || { finale "NO (il modulo della webcam finta non si carica: $(tr '\n' ' ' <"$D/modulo-carica.txt" | cut -c1-200))"; exit 1; }
sh "cat $GUEST/ok/640x480_1.jpg >$SYS/jpg_640x480; cat $GUEST/ok/1280x720_1.jpg >$SYS/jpg_1280x720; echo 1 >$SYS/connected; echo collegata=\$(cat $SYS/connected)" >"$D/collega.txt"
grep -q 'collegata=1' "$D/collega.txt" || { finale "NO (la webcam finta non si e' collegata: $(tr '\n' ' ' <"$D/collega.txt" | cut -c1-200))"; exit 1; }
visto=""
for _ in $(seq 1 60); do
    visto=$(sh "dumpsys media.camera" | grep -m1 -i 'Number of camera devices' | grep -o '[0-9]*$' || true)
    [ "$visto" = 1 ] && break
    sleep 0.5
done
[ "$visto" = 1 ] || { finale "NO (Android non vede la webcam finta: dumpsys media.camera dice '$visto' dispositivi)"; exit 1; }
sleep 2
echo "Android vede 1 fotocamera."

echo "== 3. pagina-fotocamera.sh --automatico --seriale $SERIALE ${EXTRA_PAGINA[*]}"
set +e
PAGINA_FOTOCAMERA_LOG=$LOG "$PAGINA" --primo-piano --automatico --seriale "$SERIALE" --attesa 3 "${EXTRA_PAGINA[@]}" 2>&1 | tee "$D/pagina-fotocamera.out"
set -e
ultima=$(grep '^PAGINA FOTOCAMERA:' "$D/pagina-fotocamera.out" | tail -n 1 || true)

echo "== 4. Spegnimento della VM"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true
case $ultima in
    'PAGINA FOTOCAMERA: SI') finale "SI" ;;
    *) finale "NO (${ultima:-nessun esito dallo script della pagina})"; exit 1 ;;
esac
