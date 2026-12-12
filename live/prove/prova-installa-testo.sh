#!/usr/bin/env bash
# Prova end-to-end (QEMU) dell'installazione a testo (R-I, I2+I3): avvia la live da una chiavetta USB virtuale con
# chuwi.installa=1 (la voce "Installa" resa predefinita nella copia della chiavetta) e console seriale, e la pilota da
# seriale (live/prove/pilota-installa.py) su un disco NVMe virtuale vuoto da 20 GiB (piu' un NVMe da 2 GiB, sotto lo
# spazio che serve alla sorgente, che deve risultare "too small, needs at least N GB"; la chiavetta ha la misura
# dell'immagine, senza ingrandimenti: la soglia dipende dalla sorgente, non e' piu' fissa. Il limite esatto e' in prova-motore-installa.sh).
#   giro 1  si scrive 0 (annulla)                       -> il disco da 20 GiB resta intatto (nessun blocco scritto)
#   giro 2  si sceglie il disco e si scrive "erase"     -> idem
#   giro 3  si scrive ERASE                              -> installazione; poi Invio e riavvio
#   poi     GPT valida, partizioni attese, ESP con la voce riscritta (PARTUUID nuovo, niente chuwi.live/chuwi.installa,
#           chuwi.installato=1, timeout 0, nessuna voce "installa"), chiavetta identica (impronta)
#   giro 4  avvio dal SOLO disco NVMe (nessuna chiavetta): sys.boot_completed=1 (console seriale) e, via adb (immagine di
#           sviluppo), cmdline senza chuwi.live, /data ext4 su by-name/userdata o sulla partizione userdata, un file scritto
#   giro 5  riavvio (taglio dell'alimentazione dopo sync): il file di /data c'e' ancora
# uso: prova-installa-testo.sh [--prodotti <cartella>] [--immagine <live-seriale.img>] [--porta N]
#   --prodotti   prodotti di una build con adb (predefinito: aosp/out/target/product/chuwiandroid_x86_64); se non c'e'
#                --immagine, si crea l'immagine con live/crea-immagine-live.sh --console-seriale
#   --immagine   immagine live gia' pronta con console seriale (NON si modifica: la prova lavora su una copia)
#   --porta      porta adb dell'host (predefinita 5583)
# Registri: /media/CHUWI-ANDROID/log/prova-installa-testo-<data>.* ; ultima riga:
#   "PROVA INSTALLA TESTO: SI" oppure "PROVA INSTALLA TESTO: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
DIR=$(dirname "$(readlink -f "$0")")
RADICE=$(dirname "$(dirname "$DIR")")
LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
IMMAGINE=""
PORTA=5583
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) sed -n 2,22p "$0"; exit 0 ;;
        --prodotti) PRODOTTI=$2; shift 2 ;;
        --immagine) IMMAGINE=$2; shift 2 ;;
        --porta) PORTA=$2; shift 2 ;;
        *) echo "parametro sconosciuto: $1" >&2; exit 2 ;;
    esac
done
data=$(date +%F-%H%M%S)
REG=$LOG/prova-installa-testo-$data.log
W=$(mktemp -d "$LAVORO/lavoro/prova-installa.XXXXXX")
SER=127.0.0.1:$PORTA
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
say() { echo "$1"; echo "[$(date +%T)] $1" >>"$REG"; }
motivo="errore imprevisto"
qpid=""
ferma() {
    if [ -n "$qpid" ] && kill -0 "$qpid" 2>/dev/null; then
        kill "$qpid" 2>/dev/null || true
        for _ in $(seq 20); do kill -0 "$qpid" 2>/dev/null || break; sleep 0.5; done
        kill -9 "$qpid" 2>/dev/null || true
    fi
    qpid=""
}
trap 'rc=$?; ferma; rm -rf "$W"; if [ "$rc" -ne 0 ]; then say "PROVA INSTALLA TESTO: NO ($motivo)"; fi' EXIT
mon() { python3 -I - "$W/monitor.sock" "$1" <<'PY'
import socket,sys,time
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.settimeout(2)
time.sleep(0.2)
try: s.recv(4096)
except Exception: pass
s.send((sys.argv[2]+"\n").encode()); time.sleep(0.5)
try: print(s.recv(4096).decode(errors="replace"))
except Exception: pass
PY
}
adbq() { timeout 30 "$ADB" -s "$SER" "$@"; }
cpu=()
v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
[ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$W/vars.fd"
OVMF=/usr/share/OVMF/OVMF_CODE_4M.fd
[ -r "$OVMF" ] || { motivo="OVMF non trovato"; exit 1; }
[ -r /dev/kvm ] && [ -w /dev/kvm ] || { motivo="/dev/kvm non accessibile"; exit 1; }

# --- immagine live (copia propria) ---
if [ -z "$IMMAGINE" ]; then
    say "creo l'immagine live da $PRODOTTI"
    motivo="crea-immagine-live.sh ha fallito (vedere $REG)"
    bash "$RADICE/live/crea-immagine-live.sh" "$PRODOTTI" "$W/live.img" --console-seriale >>"$REG" 2>&1
    IMMAGINE=$W/live.img
    mv "$IMMAGINE" "$W/chiave.img"
else
    motivo="copia dell'immagine non riuscita"
    cp --sparse=always "$IMMAGINE" "$W/chiave.img"
fi
# voce "Installa" predefinita (la scelta con i tasti dal menu e' provata da avvio/menu/prova-menu.sh)
motivo="impossibile rendere predefinita la voce Installa"
printf 'default installa.conf\ntimeout 0\neditor yes\n' >"$W/loader.conf"
MTOOLS_SKIP_CHECK=1 mtype -i "$W/chiave.img@@1M" ::/loader/entries/installa.conf >"$W/installa.conf" || exit 1
grep -q 'chuwi.installa=1' "$W/installa.conf" || exit 1
MTOOLS_SKIP_CHECK=1 mcopy -o -i "$W/chiave.img@@1M" "$W/loader.conf" ::/loader/loader.conf
sfdisk -d "$W/chiave.img" >"$W/chiave.dump" 2>/dev/null || true
IMP_CHIAVE=$(sha256sum "$W/chiave.img" | cut -d' ' -f1)
truncate -s 20G "$W/nvme.raw"
truncate -s 2G "$W/piccolo.raw"

# QEMU con la chiavetta (installazione): giro <n> <scenario>
giro_installa() {
    local n=$1 scenario=$2
    rm -f "$W/ser.sock" "$W/monitor.sock"
    say "--- giro $n: $scenario ---"
    "${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 8192 \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "unix:$W/ser.sock,server=on,wait=off" -monitor "unix:$W/monitor.sock,server,nowait" \
        -device virtio-rng-pci \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF" -drive "if=pflash,format=raw,unit=1,file=$W/vars.fd" \
        -device qemu-xhci,id=xhci \
        -drive "file=$W/chiave.img,if=none,id=chiave,format=raw,cache=unsafe" \
        -device usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0 \
        -drive "file=$W/nvme.raw,if=none,id=nvme0,format=raw,cache=unsafe" -device nvme,drive=nvme0,serial=obiettivo \
        -drive "file=$W/piccolo.raw,if=none,id=nvme1,format=raw,cache=unsafe" -device nvme,drive=nvme1,serial=piccolo \
        >"$W/qemu.out" 2>&1 </dev/null &
    qpid=$!
    motivo="giro $n ($scenario): il pilota seriale ha fallito (vedere $LOG/prova-installa-testo-$data.seriale-$n)"
    python3 -I "$DIR/pilota-installa.py" "$W/ser.sock" "$scenario" "$LOG/prova-installa-testo-$data.seriale-$n" | tee -a "$REG"
    motivo="giro $n: QEMU non si e' fermato dopo il riavvio"
    for _ in $(seq 60); do kill -0 "$qpid" 2>/dev/null || break; sleep 1; done
    ! kill -0 "$qpid" 2>/dev/null || exit 1
    qpid=""
}
sparso() { du -k "$1" | cut -f1; }

giro_installa 1 annulla
motivo="dopo l'annullamento il disco da 20 GiB e' stato scritto ($(sparso "$W/nvme.raw") KiB)"
[ "$(sparso "$W/nvme.raw")" -eq 0 ] || exit 1
giro_installa 2 conferma-sbagliata
motivo="dopo la conferma sbagliata il disco da 20 GiB e' stato scritto ($(sparso "$W/nvme.raw") KiB)"
[ "$(sparso "$W/nvme.raw")" -eq 0 ] || exit 1
[ "$(sparso "$W/piccolo.raw")" -eq 0 ] || { motivo="il disco da 2 GiB e' stato scritto"; exit 1; }
say "[ok] annullare e sbagliare la conferma non tocca i dischi (file ancora vuoti)"
giro_installa 3 installa

# --- controlli sul disco installato ---
N=$W/nvme.raw
motivo="sfdisk --verify non passa sul disco installato"
sfdisk --verify "$N" >>"$REG" 2>&1
sfdisk -d "$N" >"$W/nvme.dump"
nomi=$(sed -n 's/.*name="\([^"]*\)".*/\1/p' "$W/nvme.dump" | tr '\n' ' ')
say "partizioni installate: $nomi"
motivo="partizioni installate inattese: $nomi"
sed -n 's/.*name="\([^"]*\)".*/\1/p' "$W/chiave.dump" | grep -v '^userdata$\|^chuwi-log$\|^chuwi-rapporti$' >"$W/attese.txt" || true
echo userdata >>"$W/attese.txt"
[ "$(echo "$nomi" | tr ' ' '\n' | sed '/^$/d')" = "$(cat "$W/attese.txt")" ] || exit 1
[ -z "$(sparso "$W/piccolo.raw" | grep -v '^0$')" ] || { motivo="il disco da 2 GiB e' stato scritto"; exit 1; }
[ "$(sha256sum "$W/chiave.img" | cut -d' ' -f1)" = "$IMP_CHIAVE" ] || { motivo="la chiavetta e' cambiata"; exit 1; }
say "[ok] GPT valida, partizioni attese, chiavetta identica"
NUOVO=$(sfdisk --part-uuid "$N" 1 | tr 'A-F' 'a-f')
motivo="PARTUUID della esp installata uguale a quello della chiavetta"
[ "$NUOVO" != "$(sfdisk --part-uuid "$W/chiave.img" 1 | tr 'A-F' 'a-f')" ] || exit 1
motivo="voce di avvio del disco installato non corretta"
MTOOLS_SKIP_CHECK=1 mtype -i "$N@@1M" ::/loader/entries/android.conf >"$W/voce.conf"
MTOOLS_SKIP_CHECK=1 mtype -i "$N@@1M" ::/loader/loader.conf >"$W/loader.inst"
MTOOLS_SKIP_CHECK=1 mdir -b -i "$N@@1M" ::/loader/entries >"$W/entries.txt"
cat "$W/voce.conf" "$W/loader.inst" >>"$REG"
grep -q "androidboot.boot_part_uuid=$NUOVO" "$W/voce.conf" || exit 1
grep -q 'chuwi.live\|chuwi.installa=\|androidboot.chuwi_live' "$W/voce.conf" && exit 1
grep -q 'chuwi.installato=1' "$W/voce.conf" || exit 1
grep -q 'androidboot.chuwi_installato=1' "$W/voce.conf" || exit 1
grep -qx 'title   AOSP Live' "$W/voce.conf" || exit 1
grep -q 'timeout 0' "$W/loader.inst" || exit 1
[ "$(wc -l <"$W/entries.txt")" -eq 1 ] || exit 1
ESP_START=$(grep 'name="esp"' "$W/nvme.dump" | sed -n 's/.*start=\s*\([0-9]*\),.*/\1/p')
ESP_SIZE=$(grep 'name="esp"' "$W/nvme.dump" | sed -n 's/.*size=\s*\([0-9]*\),.*/\1/p')
dd if="$N" of="$W/esp-dst.img" bs=512 skip="$ESP_START" count="$ESP_SIZE" status=none
motivo="fsck.vfat -n segnala problemi sulla ESP installata"
fsck.vfat -n "$W/esp-dst.img" >>"$REG" 2>&1 || exit 1
rm -f "$W/esp-dst.img"
say "[ok] voce di avvio riscritta dal motore direttamente nella FAT32 della ESP (fsck.vfat -n pulito)"

# --- avvio dal solo disco installato ---
avvia_installato() { # <n>
    rm -f "$W/monitor.sock"
    : >"$W/seriale-$1.log"
    "$ADB" start-server >/dev/null 2>&1 || true
    "${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 8192 \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$LOG/prova-installa-testo-$data.seriale-$1" -monitor "unix:$W/monitor.sock,server,nowait" \
        -device virtio-rng-pci -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF" -drive "if=pflash,format=raw,unit=1,file=$W/vars.fd" \
        -drive "file=$N,if=none,id=nvme0,format=raw,cache=unsafe" -device nvme,drive=nvme0,serial=obiettivo,bootindex=0 \
        >"$W/qemu.out" 2>&1 </dev/null &
    qpid=$!
    local t=0 ok=0
    motivo="giro $1: sys.boot_completed non comparso (console: $LOG/prova-installa-testo-$data.seriale-$1)"
    while [ $t -lt 600 ]; do
        kill -0 "$qpid" 2>/dev/null || { motivo="giro $1: QEMU terminato durante l'avvio"; exit 1; }
        if [ $t -ge 40 ]; then mon "system_wakeup" >/dev/null 2>&1 || true; fi
        timeout 10 "$ADB" connect "$SER" >/dev/null 2>&1 || true
        if [ "$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then ok=1; break; fi
        grep -q 'aosp-live: ERRORE' "$LOG/prova-installa-testo-$data.seriale-$1" 2>/dev/null && { motivo="giro $1: errore dello stadio zero"; exit 1; }
        sleep 5; t=$((t + 6))
    done
    [ "$ok" -eq 1 ] || exit 1
    say "giro $1: sys.boot_completed=1 dopo circa $t s (solo disco NVMe, nessuna chiavetta)"
    adbq shell "svc power stayon true; input keyevent KEYCODE_WAKEUP" >/dev/null 2>&1 || true
}
avvia_installato 4
cmd=$(adbq shell cat /proc/cmdline | tr -d '\r')
say "cmdline: $cmd"
motivo="cmdline dell'installato non corretta: $cmd"
case "$cmd" in *"chuwi.live="* | *"androidboot.chuwi_live"* | *"chuwi.installa="*) exit 1 ;; esac
case "$cmd" in *"chuwi.installato=1"*"androidboot.boot_part_uuid=$NUOVO"* | *"androidboot.boot_part_uuid=$NUOVO"*"chuwi.installato=1"*) ;; *) exit 1 ;; esac
case "$cmd" in *"androidboot.chuwi_installato=1"*) ;; *) exit 1 ;; esac
dati=$(adbq shell "grep ' /data ' /proc/mounts" | tr -d '\r')
say "/data: $dati"
motivo="/data non e' ext4 su userdata: $dati"
case "$dati" in *" /data ext4 "*) ;; *) exit 1 ;; esac
case "$dati" in */dev/block/by-name/userdata\ * | */dev/block/nvme0n1p9\ * | */dev/block/dm-*) ;; *) exit 1 ;; esac
motivo="scrittura del file di prova in /data non riuscita"
adbq shell "echo installato > /data/local/tmp/segno-installa && sync" >/dev/null
[ "$(adbq shell cat /data/local/tmp/segno-installa | tr -d '\r')" = installato ] || exit 1
say "[ok] giro 4: il sistema parte dal solo disco installato, /data ext4 su userdata"
# F4: nel sistema installato l'app dell'installer non esiste per PackageManager (init monta una cartella vuota sopra)
motivo="giro 4: ro.boot.chuwi_installato non e' 1 ($(adbq shell getprop ro.boot.chuwi_installato | tr -d '\r'))"
[ "$(adbq shell getprop ro.boot.chuwi_installato | tr -d '\r')" = 1 ] || exit 1
pacchetti=$(adbq shell pm list packages | tr -d '\r')
motivo="giro 4: nel sistema installato c'e' ancora il pacchetto org.chuwiandroid.installa"
case "$pacchetti" in *org.chuwiandroid.installa*) exit 1 ;; esac
say "[ok] giro 4: pacchetto dell'installer assente nel sistema installato"
# taglio dell'alimentazione (dopo sync)
mon "quit" >/dev/null 2>&1 || true
for _ in $(seq 30); do kill -0 "$qpid" 2>/dev/null || break; sleep 1; done
ferma
timeout 10 "$ADB" disconnect "$SER" >/dev/null 2>&1 || true
avvia_installato 5
motivo="il file scritto in /data non c'e' dopo il riavvio"
[ "$(adbq shell cat /data/local/tmp/segno-installa | tr -d '\r')" = installato ] || exit 1
say "[ok] giro 5: i dati restano dopo il riavvio"
ferma
timeout 10 "$ADB" disconnect "$SER" >/dev/null 2>&1 || true
trap - EXIT
rm -rf "$W"
say "PROVA INSTALLA TESTO: SI"
