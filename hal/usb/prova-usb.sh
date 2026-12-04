#!/usr/bin/env bash
# Prova ripetibile del passo 3.7 (collegamenti esterni: chiavette e dischi USB, tastiera e mouse USB a
# caldo). Da lanciare sul server come nicfio, senza root. Ultima riga: "USB: SI" oppure "USB: NO (<motivo>)".
# Porta adb dell'host: 5602 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della propria porta.
#
# Metodo: la VM (QEMU normale, prodotti nostri, SELinux enforcing) ha un controller xHCI virtuale. Le
# chiavette sono immagini disco collegate come "usb-storage": una FAT32 con tabella MBR gia' presente
# all'avvio, una exFAT con tabella MBR e una FAT32 senza tabella (come molte chiavette) collegate a sistema
# acceso dal monitor di QEMU (drive_add + device_add). Per ciascuna:
#   - compare in vold come volume pubblico MONTATO, con il tipo di file system e l'etichetta giusti;
#   - e' visibile al file manager: la radice compare nel provider dei documenti (ExternalStorageProvider,
#     quello che usa DocumentsUI);
#   - si legge (un file preparato fuori dalla VM, solo FAT32) e si scrive (8 MiB casuali; sha256 uguale dopo
#     aver svuotato la cache);
#   - si stacca: "sm unmount" (espulsione) senza errori di vold, poi sparisce anche il disco; per la exFAT
#     lo stacco e' brusco (device_del senza espulsione) e subito dopo la chiavetta si ricollega e il file
#     scritto e' intatto;
#   - a fine prova, fuori dalla VM, i file system delle immagini passano fsck (fsck.vfat / fsck.exfat) e il
#     file scritto sulle FAT32 e' quello giusto (sha256 letto con mtools).
# Poi tastiera e mouse USB virtuali collegati a caldo: compaiono in EventHub, i tasti partono dal kernel
# (getevent) e arrivano ad Android (KEYCODE_POWER dalla tastiera USB spegne e riaccende lo schermo), il mouse
# manda movimenti; staccati, spariscono. Infine: vold sempre lo stesso processo, nessun processo caduto e
# nessun rifiuto SELinux per vold, fsck o i file system dei rimovibili.
#
# I prodotti devono avere la voce voldmanaged in /vendor/etc/fstab.chuwiandroid (device/fstab.chuwiandroid)
# e exFAT fisso nel kernel (kernel/android.config, sezione 22).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_USB_LOG:-$LAVORO/log}
NOME=prova-usb
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5602}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
MON_SOCK=$LOG/avvio-qemu-$PORTA.run/monitor.sock
MIB=1048576

usage() {
    cat <<'EOS'
uso: prova-usb.sh [--prodotti <cartella>]
     prova-usb.sh --stato
     prova-usb.sh --help

Prova del passo 3.7 in QEMU: chiavette USB (FAT32 con e senza tabella, exFAT) collegate all'avvio e a
caldo compaiono in vold e nel provider dei documenti, si leggono, si scrivono, si espellono e si staccano
senza errori; tastiera e mouse USB collegati a caldo funzionano. Vedere l'intestazione dello script.
  --prodotti DIR   prodotti della build, in sola lettura, da avviare in QEMU
                   (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
Porta adb della VM: 5602 (QEMU_PORTA_ADB). Registri e immagini: /media/CHUWI-ANDROID/log/prova-usb-<data>/.
Stato: log/prova-usb.stato. Ultima riga: USB: SI | USB: NO (<motivo>).
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "USB: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-usb.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        *) echo "prova-usb.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

[ -n "$ADB" ] || { echo "USB: NO (adb non trovato)"; exit 1; }
for t in mformat mcopy mkfs.exfat sfdisk fsck.vfat fsck.exfat python3; do
    command -v "$t" >/dev/null 2>&1 || { echo "USB: NO (manca lo strumento $t sul server)"; exit 1; }
done
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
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

# Dialogo col monitor di QEMU (HMP): mon "<comando>"; la risposta va su stdout.
mon() {
    [ -S "$MON_SOCK" ] || return 1
    timeout 20 python3 -I -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(3)
s.connect(sys.argv[1])
def leggi():
    out = b""
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            out += d
            if b"(qemu)" in out[-32:]:
                break
    except socket.timeout:
        pass
    return out
leggi()
s.sendall(sys.argv[2].encode() + b"\n")
sys.stdout.write(leggi().decode("utf-8", "replace"))
' "$MON_SOCK" "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\r'
}

NID=0
collega() { # <nome> <immagine>: collega una chiavetta a caldo (xHCI)
    NID=$((NID + 1))
    mon "drive_add 0 if=none,id=d$NID,format=raw,file=$2" >>"$D/monitor.txt" 2>&1 || true
    mon "device_add usb-storage,id=u-$1,drive=d$NID,bus=xhciusb.0" >>"$D/monitor.txt" 2>&1 || true
    echo "$1 d$NID" >>"$D/monitor.txt"
}
scollega() { # <nome> <numero del drive>: stacco brusco (come tirare via la chiavetta)
    mon "device_del u-$1" >>"$D/monitor.txt" 2>&1 || true
    sleep 2
    mon "drive_del d$2" >>"$D/monitor.txt" 2>&1 || true
}

# ---- Immagini --------------------------------------------------------------------------------
echo "== 0. Immagini delle chiavette in $D"
IMG_FAT=$D/fat32-mbr.img
IMG_EXF=$D/exfat-mbr.img
IMG_PIA=$D/fat32-piatta.img
TESTO="ciao dalla chiavetta fat32 ($NOME)"
printf '%s\n' "$TESTO" >"$D/leggimi.txt"
# FAT32 con MBR: partizione da 1 MiB
truncate -s 256M "$IMG_FAT"
printf 'label: dos\nstart=2048, type=c\n' | sfdisk -q "$IMG_FAT" >/dev/null
mformat -i "$IMG_FAT@@$MIB" -F -v FATUSB ::
mcopy -i "$IMG_FAT@@$MIB" "$D/leggimi.txt" ::LEGGIMI.TXT
mmd -i "$IMG_FAT@@$MIB" ::Foto
# exFAT con MBR (tipo 07)
truncate -s 255M "$D/exfat-part.raw"
mkfs.exfat -L EXFUSB "$D/exfat-part.raw" >"$D/mkfs-exfat.txt" 2>&1
truncate -s 256M "$IMG_EXF"
printf 'label: dos\nstart=2048, type=7\n' | sfdisk -q "$IMG_EXF" >/dev/null
dd if="$D/exfat-part.raw" of="$IMG_EXF" bs=1M seek=1 conv=notrunc 2>/dev/null
rm -f "$D/exfat-part.raw"
# FAT32 senza tabella delle partizioni (come molte chiavette)
truncate -s 128M "$IMG_PIA"
mformat -i "$IMG_PIA" -F -v PIATTA ::
mcopy -i "$IMG_PIA" "$D/leggimi.txt" ::LEGGIMI.TXT

# ---- VM --------------------------------------------------------------------------------------
echo "== 1. VM con controller xHCI e la chiavetta FAT32 gia' collegata all'avvio"
PRIMA_ACCESA=1
QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="-device qemu-xhci,id=xhciusb -drive if=none,id=d0,format=raw,file=$IMG_FAT -device usb-storage,id=u-fat,drive=d0,bus=xhciusb.0" \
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
# da root: con SELinux in enforcing la shell di adb non puo' leggere dmesg ne' scrivere sui rimovibili
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
VOLD0=$(sh "pidof vold" | tr -d ' ')
echo "SELinux: $(sh getenforce); vold pid $VOLD0"
[ -n "$VOLD0" ] || { finale "NO (vold non gira)"; exit 1; }
sh "ls /vendor/etc/fstab.chuwiandroid >/dev/null && grep voldmanaged /vendor/etc/fstab.chuwiandroid" >"$D/fstab-voldmanaged.txt"
grep -q 'voldmanaged=usb' "$D/fstab-voldmanaged.txt" || problema "manca la voce voldmanaged=usb in /vendor/etc/fstab.chuwiandroid"
sh "grep -E 'vfat|exfat' /proc/filesystems" | tr '\n\t' '  ' >"$D/filesystems.txt"
for fs in vfat exfat; do
    grep -q "$fs" "$D/filesystems.txt" || problema "il kernel non ha $fs in /proc/filesystems (vold lo vuole fisso)"
done

# ---- Una chiavetta -----------------------------------------------------------------------------
VOLID=""
UUID=""
attendi_volume() { # <secondi>: aspetta un volume pubblico montato; imposta VOLID e UUID
    local t=$1 riga
    VOLID=""
    UUID=""
    while [ "$t" -gt 0 ]; do
        riga=$(sh "sm list-volumes public" | awk '$2=="mounted"{print $1" "$3; exit}')
        if [ -n "$riga" ]; then
            VOLID=${riga%% *}
            UUID=${riga#* }
            return 0
        fi
        sleep 2
        t=$((t - 2))
    done
    return 1
}
attendi_assenza() { # <secondi>: aspetta che non ci sia piu' nessun disco ne' volume pubblico
    local t=$1
    while [ "$t" -gt 0 ]; do
        [ -z "$(sh "sm list-disks" | tr -d ' ')" ] && [ -z "$(sh "sm list-volumes public" | tr -d ' ')" ] && return 0
        sleep 2
        t=$((t - 2))
    done
    return 1
}
info_volume() { # <file di uscita>: dumpsys mount del volume pubblico corrente
    sh "dumpsys mount" | awk -v id="$VOLID" '$0 ~ "VolumeInfo\\{" id "\\}" {f=1} f&&/^$/{exit} f{print}' >"$1"
}
radice_documenti() { # il file manager (DocumentsUI) mostra le radici di ExternalStorageProvider
    sh "content query --uri content://com.android.externalstorage.documents/root" | grep -c "root_id=$UUID" || true
}
elenco_documenti() { # contenuto della cartella radice del volume, come lo vede il file manager (provider dei documenti)
    sh "content query --uri 'content://com.android.externalstorage.documents/tree/${UUID}%3A/document/${UUID}%3A/children'"
}

stacca() { # <nome> <numero del drive o "" se la chiavetta era collegata all'avvio>
    if [ -n "$2" ]; then
        scollega "$1" "$2"
    else
        mon "device_del u-fat" >>"$D/monitor.txt" 2>&1 || true
        sleep 2
        mon "drive_del d0" >>"$D/monitor.txt" 2>&1 || true
    fi
}

prova_chiavetta() { # <nome> <fs atteso> <etichetta> <scrivi file letto da fuori (sì|no)> <modo di stacco> <numero del drive o "" se all'avvio>
    local nome=$1 fs=$2 etichetta=$3 leggi=$4 stacco=$5 drive=$6
    local base=$D/$nome P sha1 sha2
    echo "== Chiavetta $nome ($fs, etichetta $etichetta)"
    if ! attendi_volume 60; then
        sh "sm list-disks; sm list-volumes" >"$base-volumi.txt"
        sh "dmesg | tail -n 40" >"$base-dmesg.txt"
        sh "logcat -d -s vold:V | tail -n 60" >"$base-vold.txt"
        problema "$nome: nessun volume pubblico montato in 60 s (vedere $nome-volumi.txt e $nome-vold.txt)"
        stacca "$nome" "$drive"
        attendi_assenza 30 || true
        return 1
    fi
    echo "volume $VOLID, uuid $UUID"
    info_volume "$base-dumpsys-mount.txt"
    grep -q "type=PUBLIC" "$base-dumpsys-mount.txt" || problema "$nome: il volume non e' di tipo PUBLIC"
    grep -q "fsType=$fs" "$base-dumpsys-mount.txt" || problema "$nome: tipo di file system non $fs ($(grep -o 'fsType=[a-z0-9]*' "$base-dumpsys-mount.txt" | head -n 1))"
    grep -q "fsLabel=$etichetta" "$base-dumpsys-mount.txt" || problema "$nome: etichetta non $etichetta ($(grep -o 'fsLabel=[A-Za-z0-9]*' "$base-dumpsys-mount.txt" | head -n 1))"
    grep -q "state=MOUNTED" "$base-dumpsys-mount.txt" || problema "$nome: stato non MOUNTED"
    P=/mnt/media_rw/$UUID
    echo "percorso di lavoro: $P"
    # file manager: i volumi pubblici non adottabili non sono montati nella vista delle app (/storage/<uuid>:
    # per progetto di AOSP, StorageManagerService li rende visibili solo se adottabili o primari): le app li
    # usano tramite il provider dei documenti (ExternalStorageProvider), che lavora sul montaggio grezzo
    # /mnt/media_rw/<uuid>, e che e' anche quello del file manager (DocumentsUI)
    [ "$(radice_documenti)" -ge 1 ] || problema "$nome: la radice $UUID non compare nel provider dei documenti (file manager)"
    sh "content query --uri content://com.android.externalstorage.documents/root" | grep "root_id=$UUID" >"$base-radice.txt" || true
    grep -q "title=$etichetta" "$base-radice.txt" || problema "$nome: il file manager mostra la radice con un titolo diverso da $etichetta ($(cut -c1-120 "$base-radice.txt"))"
    # lettura di un file preparato fuori
    if [ "$leggi" = si ]; then
        if [ "$(sh "cat $P/LEGGIMI.TXT" | head -n 1)" != "$TESTO" ]; then
            problema "$nome: LEGGIMI.TXT non letto correttamente ($(sh "cat $P/LEGGIMI.TXT" | head -n 1))"
        fi
        elenco_documenti >"$base-documenti.txt"
        grep -q "_display_name=LEGGIMI.TXT" "$base-documenti.txt" || problema "$nome: il file manager non elenca LEGGIMI.TXT"
        [ "$nome" != fat32-mbr ] || grep -q "_display_name=Foto" "$base-documenti.txt" || problema "$nome: il file manager non elenca la cartella Foto"
    fi
    # scrittura e rilettura
    sh "dd if=/dev/urandom of=$P/prova.bin bs=1048576 count=8 2>&1; sync" >"$base-scrittura.txt"
    sha1=$(sh "sha256sum $P/prova.bin" | awk '{print $1}')
    sh "echo 3 > /proc/sys/vm/drop_caches" >/dev/null || true
    sha2=$(sh "sha256sum $P/prova.bin" | awk '{print $1}')
    echo "sha256 scritto $sha1 riletto $sha2"
    if [ -z "$sha1" ] || [ ${#sha1} -ne 64 ] || [ "$sha1" != "$sha2" ]; then
        problema "$nome: scrittura/rilettura di 8 MiB non coerente ($sha1 / $sha2)"
    fi
    echo "$sha1" >"$base-sha.txt"
    elenco_documenti >"$base-documenti-dopo.txt"
    grep -q "_display_name=prova.bin.*_size=8388608" "$base-documenti-dopo.txt" || problema "$nome: il file manager non elenca prova.bin da 8 MiB scritto sul volume"
    # stacco
    case $stacco in
        espelli)
            sh "sm unmount $VOLID" >"$base-unmount.txt"
            sleep 4
            sh "sm list-volumes public" >"$base-dopo-unmount.txt"
            awk '$2 == "mounted"' "$base-dopo-unmount.txt" | grep -q . && problema "$nome: dopo 'sm unmount' il volume risulta ancora montato"
            grep -q " unmounted " "$base-dopo-unmount.txt" || problema "$nome: dopo 'sm unmount' il volume non risulta smontato ($(tr '\n' ' ' <"$base-dopo-unmount.txt"))"
            sh "logcat -d -s vold:V" | grep -E "Failed to unmount|unmount.*(fail|EBUSY|busy)|Device or resource busy" >"$base-errori-unmount.txt" || true
            [ -s "$base-errori-unmount.txt" ] && problema "$nome: errori di vold nell'espulsione (vedere $nome-errori-unmount.txt)"
            ;;
        brusco) ;;
    esac
    stacca "$nome" "$drive"
    if ! attendi_assenza 40; then
        sh "sm list-disks; sm list-volumes" >"$base-residui.txt"
        problema "$nome: dopo lo stacco restano dischi o volumi ($(tr '\n' ' ' <"$base-residui.txt"))"
        return 1
    fi
    echo "chiavetta staccata: nessun disco ne' volume"
    return 0
}

echo "== 2. Chiavetta FAT32 con MBR, gia' collegata all'avvio, espulsa e staccata"
prova_chiavetta fat32-mbr vfat FATUSB si espelli "" || true

echo "== 3. La stessa chiavetta ricollegata a caldo: il file scritto prima c'e' ancora"
collega fat32-mbr-bis "$IMG_FAT"
if attendi_volume 60; then
    P=/mnt/media_rw/$UUID
    shr=$(sh "sha256sum $P/prova.bin" | awk '{print $1}')
    echo "sha256 dopo il ricollegamento: $shr (atteso $(cat "$D/fat32-mbr-sha.txt" 2>/dev/null))"
    [ -n "$shr" ] && [ "$shr" = "$(cat "$D/fat32-mbr-sha.txt" 2>/dev/null)" ] || problema "fat32-mbr: il file scritto non c'e' piu' o e' diverso dopo il ricollegamento"
    sh "sm unmount $VOLID" >/dev/null || true
    sleep 3
else
    problema "fat32-mbr: la chiavetta ricollegata a caldo non compare"
fi
scollega fat32-mbr-bis "$NID"
attendi_assenza 40 || problema "fat32-mbr: dopo lo stacco del ricollegamento restano dischi o volumi"

echo "== 4. Chiavetta exFAT con MBR collegata a caldo, scrittura, stacco brusco, ricollegamento"
collega exfat-mbr "$IMG_EXF"
prova_chiavetta exfat-mbr exfat EXFUSB no brusco "$NID" || true
collega exfat-mbr-bis "$IMG_EXF"
if attendi_volume 60; then
    P=/mnt/media_rw/$UUID
    shr=$(sh "sha256sum $P/prova.bin" | awk '{print $1}')
    echo "sha256 dopo il ricollegamento: $shr (atteso $(cat "$D/exfat-mbr-sha.txt" 2>/dev/null))"
    [ -n "$shr" ] && [ "$shr" = "$(cat "$D/exfat-mbr-sha.txt" 2>/dev/null)" ] || problema "exfat-mbr: il file scritto non c'e' piu' o e' diverso dopo lo stacco brusco e il ricollegamento"
    sh "sm unmount $VOLID" >/dev/null || true
    sleep 3
else
    problema "exfat-mbr: la chiavetta ricollegata dopo lo stacco brusco non compare"
fi
scollega exfat-mbr-bis "$NID"
attendi_assenza 40 || problema "exfat-mbr: dopo lo stacco del ricollegamento restano dischi o volumi"

echo "== 5. Chiavetta FAT32 senza tabella delle partizioni, collegata a caldo"
collega fat32-piatta "$IMG_PIA"
prova_chiavetta fat32-piatta vfat PIATTA si espelli "$NID" || true

echo "== 6. Tastiera e mouse USB collegati a caldo"
sh "logcat -c" >/dev/null || true
mon "device_add usb-kbd,id=u-tastiera,bus=xhciusb.0" >>"$D/monitor.txt" 2>&1 || true
mon "device_add usb-mouse,id=u-mouse,bus=xhciusb.0" >>"$D/monitor.txt" 2>&1 || true
sleep 6
sh "logcat -d | grep -E 'EventHub: New device|InputReader: Device added'" >"$D/input-nuovi.txt" || true
grep -q "name='QEMU QEMU USB Keyboard'.*KEYBOARD" "$D/input-nuovi.txt" || problema "la tastiera USB collegata a caldo non compare in EventHub come tastiera"
grep -q "name='QEMU QEMU USB Keyboard'.*ALPHAKEY" "$D/input-nuovi.txt" || problema "la tastiera USB non e' vista come alfabetica (ALPHAKEY)"
grep -q "name='QEMU QEMU USB Mouse'.*CURSOR" "$D/input-nuovi.txt" || problema "il mouse USB collegato a caldo non compare in EventHub come puntatore"
cut -c1-200 "$D/input-nuovi.txt" | head -n 6
# i tasti partono dal kernel: getevent in guest per qualche secondo mentre si mandano tasto e movimento
( sleep 3; mon "sendkey a"; mon "mouse_move 20 10"; mon "mouse_button 1"; mon "mouse_button 0" ) >>"$D/monitor.txt" 2>&1 &
sh "timeout 9 getevent -l" >"$D/getevent.txt" || true
wait
nodo_tastiera=$(sh "for d in /sys/class/input/event*; do echo \${d##*/} \$(cat \$d/device/name); done" | awk '/QEMU USB Keyboard/{print $1}')
nodo_mouse=$(sh "for d in /sys/class/input/event*; do echo \${d##*/} \$(cat \$d/device/name); done" | awk '/QEMU USB Mouse/{print $1}')
grep -q "/dev/input/$nodo_tastiera: EV_KEY *KEY_A *DOWN" "$D/getevent.txt" || problema "il tasto A della tastiera USB non arriva dal kernel (getevent su $nodo_tastiera)"
grep -q "/dev/input/$nodo_mouse: EV_REL *REL_X" "$D/getevent.txt" || problema "il movimento del mouse USB non arriva dal kernel (getevent su $nodo_mouse)"
# il tasto di accensione della tastiera USB arriva ad Android: spegne lo schermo (pressione breve), poi lo riaccende
sh "dumpsys power" | grep -E '^ *mWakefulness=' | head -n 1 >"$D/sveglio-0.txt" || true
grep -q 'Awake' "$D/sveglio-0.txt" || { sh "input keyevent KEYCODE_WAKEUP" >/dev/null || true; sleep 2; }
mon "sendkey power" >>"$D/monitor.txt" 2>&1 || true
sleep 3
sh "dumpsys power" | grep -E '^ *mWakefulness=' | head -n 1 >"$D/sveglio-1.txt" || true
grep -q 'Asleep' "$D/sveglio-1.txt" || problema "KEYCODE_POWER dalla tastiera USB non ha spento lo schermo ($(cat "$D/sveglio-1.txt"))"
mon "sendkey power" >>"$D/monitor.txt" 2>&1 || true
sleep 3
sh "dumpsys power" | grep -E '^ *mWakefulness=' | head -n 1 >"$D/sveglio-2.txt" || true
grep -q 'Awake' "$D/sveglio-2.txt" || problema "una seconda pressione di accensione dalla tastiera USB non ha riacceso lo schermo ($(cat "$D/sveglio-2.txt"))"
echo "schermo: $(tr -s ' ' <"$D/sveglio-0.txt") -> $(tr -s ' ' <"$D/sveglio-1.txt") -> $(tr -s ' ' <"$D/sveglio-2.txt")"
mon "device_del u-tastiera" >>"$D/monitor.txt" 2>&1 || true
mon "device_del u-mouse" >>"$D/monitor.txt" 2>&1 || true
sleep 4
sh "logcat -d | grep -E 'EventHub: Removed device'" >"$D/input-tolti.txt" || true
grep -q "QEMU USB Keyboard" "$D/input-tolti.txt" || problema "la tastiera USB staccata non risulta tolta da EventHub"
grep -q "QEMU USB Mouse" "$D/input-tolti.txt" || problema "il mouse USB staccato non risulta tolto da EventHub"

echo "== 7. vold, processi, SELinux"
VOLD1=$(sh "pidof vold" | tr -d ' ')
echo "vold pid prima $VOLD0, dopo $VOLD1"
[ "$VOLD0" = "$VOLD1" ] || problema "vold e' stato riavviato durante la prova ($VOLD0 -> $VOLD1)"
sh "logcat -d -b crash" >"$D/crash.txt" || true
[ -s "$D/crash.txt" ] && problema "processi caduti durante la prova (vedere crash.txt)"
sh "logcat -d -s vold:V" >"$D/vold.txt" || true
sh "dmesg" >"$D/dmesg.txt" || true
sh "logcat -d -b all" >"$D/logcat.txt" || true
grep 'avc:.*denied' "$D/dmesg.txt" "$D/logcat.txt" \
    | grep -E 'scontext=u:r:(vold|fsck|fsck_untrusted):|tcontext=u:object_r:(vfat|exfat|sdcardfs|fuse|usb_device|usb_storage)[a-z_]*:' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-usb.txt" || true
if [ -s "$D/avc-usb.txt" ]; then
    problema "rifiuti SELinux per vold/fsck/rimovibili ($(wc -l <"$D/avc-usb.txt")): vedere avc-usb.txt"
    head -n 5 "$D/avc-usb.txt"
else
    echo "nessun rifiuto SELinux per vold, fsck e rimovibili"
fi

echo "== 8. Controllo dei file system dalle immagini, fuori dalla VM"
PRIMA_ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true
sleep 2
for nome in fat32-mbr fat32-piatta; do
    case $nome in fat32-mbr) img=$IMG_FAT; off="@@$MIB" ;; *) img=$IMG_PIA; off="" ;; esac
    if [ "$nome" = fat32-mbr ]; then
        dd if="$img" of="$D/$nome-part.raw" bs=1M skip=1 2>/dev/null
        fsck.vfat -n "$D/$nome-part.raw" >"$D/$nome-fsck.txt" 2>&1 || problema "$nome: fsck.vfat non e' pulito (vedere $nome-fsck.txt)"
        rm -f "$D/$nome-part.raw"
    else
        fsck.vfat -n "$img" >"$D/$nome-fsck.txt" 2>&1 || problema "$nome: fsck.vfat non e' pulito (vedere $nome-fsck.txt)"
    fi
    # prova.bin sulle FAT32: quello scritto dalla VM (sha256)
    shi=$(mcopy -n -i "$img$off" ::prova.bin - 2>/dev/null | sha256sum | awk '{print $1}') || shi=""
    atteso=$(cat "$D/$nome-sha.txt" 2>/dev/null || true)
    echo "$nome: sha256 di prova.bin letto dall'immagine $shi (scritto dalla VM: $atteso)"
    [ -n "$atteso" ] && [ "$shi" = "$atteso" ] || problema "$nome: il file scritto dalla VM non e' nell'immagine, o e' diverso"
done
dd if="$IMG_EXF" of="$D/exfat-part.raw" bs=1M skip=1 2>/dev/null
fsck.exfat -n "$D/exfat-part.raw" >"$D/exfat-mbr-fsck.txt" 2>&1 || problema "exfat-mbr: fsck.exfat non e' pulito (vedere exfat-mbr-fsck.txt)"
rm -f "$D/exfat-part.raw"

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
