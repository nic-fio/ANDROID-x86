#!/usr/bin/env bash
# Prova in QEMU dell'app Diagnostica (binario 4-G, app/diagnostica/). Da lanciare sul server come nicfio, senza root, in
# background: nohup script/prove/prova-diagnostica.sh > /dev/null 2>&1 &  (circa 10 minuti).
# Ultima riga: "PROVA DIAGNOSTICA: SI" oppure "PROVA DIAGNOSTICA: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
# Opzioni: --stato, --help, --prodotti <cartella>, --immagine <live.img>, --porta <n>.
#
# Metodo: l'immagine live (crea-immagine-live.sh sui prodotti della build, SELinux enforcing, quindi con la partizione
# FAT chuwi-rapporti) parte in QEMU con UEFI da una chiavetta USB virtuale, con dispositivi di prova: un PCI senza driver
# (pci-testdev), una scheda audio HDA, una tastiera USB, un disco NVMe "interno" che non deve cambiare. I numeri di serie
# (DMI, USB, NVMe) e il MAC della scheda di rete hanno valori riconoscibili, che nel rapporto NON devono comparire.
# Si apre l'app con l'extra "automatico" (raccoglie, salva in Download e sulla chiavetta) e si controlla: zip in Download
# integro, riga dell'app nel logcat, riepilogo dei componenti (dispositivi virtuali col loro driver, il PCI di prova
# segnalato come "nessun driver"), nessun serial e nessun MAC in chiaro (nemmeno nei registri compressi), nessun rifiuto
# SELinux nuovo legato alla diagnostica. Poi la VM si spegne e la partizione chuwi-rapporti si legge dall'immagine:
# tipo GPT "dati Microsoft", etichetta di volume, FAT integra (fsck.fat), zip identico a quello di Download (unzip -t).
# Il montaggio vfat vero richiede root: se sudo non e' disponibile senza password, la lettura si fa con mtools.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_DIAG_LOG:-$LAVORO/log}
NOME=prova-diagnostica
STATO=$LOG/$NOME.stato
PRODOTTI=${PRODOTTI:-$LAVORO/aosp/out/target/product/chuwiandroid_x86_64}
QUI=$(dirname "$(readlink -f "$0")")
RADICE=$(dirname "$(dirname "$QUI")")
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PORTA=${DIAGNOSTICA_PORTA_ADB:-5597}
PACCHETTO=org.chuwiandroid.diagnostica
ATTESA_AVVIO=${DIAGNOSTICA_ATTESA:-420}
# valori riconoscibili che NON devono comparire nel rapporto
SER_DMI=SERIALEDMI-PROVA-4242
SER_UUID=3b7c9e2a-1d44-4f6b-9a0e-5c2d8f7a1b66
SER_USB=SERIALEUSB-4242
SER_NVME=SERIALENVME-4242
MAC_PROVA=02:ab:cd:de:ad:be
MAC_CODA=de:ad:be

usage() {
    cat <<'EOS'
uso: prova-diagnostica.sh [--prodotti <cartella>] [--immagine <live.img>] [--porta <n>]
     prova-diagnostica.sh --stato
     prova-diagnostica.sh --help

Prova in QEMU dell'app Diagnostica: rapporto generato dall'app (extra "automatico"), salvato in Download e nella
partizione chuwi-rapporti, contenuto del rapporto (dispositivi virtuali con driver, un PCI di prova senza driver come
"nessun driver", nessun serial/MAC in chiaro), nessun rifiuto SELinux nuovo, partizione FAT letta dopo lo spegnimento.
  --prodotti DIR   prodotti della build da cui creare l'immagine live (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --immagine IMG   usa un'immagine live gia' pronta (non si modifica: la prova lavora su una copia)
  --porta N        porta adb locale della VM (predefinita 5597, DIAGNOSTICA_PORTA_ADB)
Registro e dati: /media/CHUWI-ANDROID/log/prova-diagnostica-<data>/ (registro.txt, zip del rapporto, schermata.png, ...).
Stato: log/prova-diagnostica.stato. Ultima riga: "PROVA DIAGNOSTICA: SI" oppure "PROVA DIAGNOSTICA: NO (<motivo>)".
EOS
}

IMMAGINE=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-diagnostica.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --immagine) [ $# -ge 2 ] || { echo "prova-diagnostica.sh: manca il valore di --immagine" >&2; exit 2; }; IMMAGINE=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-diagnostica.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        *) echo "prova-diagnostica.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
SERIALE=127.0.0.1:$PORTA

mkdir -p "$LOG"
TS=$(date +%Y-%m-%d-%H%M%S)
D=$LOG/$NOME-$TS
mkdir -p "$D"
exec > >(tee -a "$D/registro.txt") 2>&1
echo "IN CORSO ($TS)" >"$STATO"
fine() { # $1 = SI | NO, $2 = motivo
    rm -f "$D/live.img" # 4 GB: non si tiene (la partizione letta resta in rapporti.img)
    if [ "$1" = SI ]; then
        echo "FINITO OK" >"$STATO"
        echo "PROVA DIAGNOSTICA: SI"
        exit 0
    fi
    echo "FALLITO: $2" >"$STATO"
    echo "PROVA DIAGNOSTICA: NO ($2)"
    exit 1
}
[ -n "$ADB" ] || fine NO "adb non trovato"
command -v qemu-system-x86_64 >/dev/null || fine NO "qemu-system-x86_64 non trovato"
for c in sfdisk fsck.fat mdir mcopy unzip qemu-img; do command -v "$c" >/dev/null || fine NO "manca il comando $c"; done
if [ -z "$IMMAGINE" ]; then
    [ -f "$PRODOTTI/super.img" ] || fine NO "mancano i prodotti in $PRODOTTI"
fi

RUN=$LOG/$NOME-$PORTA.run
ferma() {
    if [ -f "$RUN/qemu.pid" ]; then
        local p
        p=$(cat "$RUN/qemu.pid")
        kill "$p" 2>/dev/null || true
        for _ in $(seq 20); do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
        kill -9 "$p" 2>/dev/null || true
        rm -f "$RUN/qemu.pid"
    fi
}
trap ferma EXIT
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ok() { echo "ok: $1"; }

# --- 1. test del filtro di riservatezza (sull'host, stessa funzione dello script del dispositivo) ----------------------------
echo "=== filtro di riservatezza (sanea) ==="
SCRIPT=$RADICE/app/diagnostica/chuwi-diagnostica.sh
[ -f "$SCRIPT" ] || fine NO "manca $SCRIPT"
sed -n '/^sanea() {/,/^}/p' "$SCRIPT" >"$D/sanea.sh"
cat >"$D/sanea-ingresso.txt" <<'EOS'
usb 1-1: SerialNumber: ABC123SERIALE
wlan0: connesso a ssid=CasaMia
    SSID: "RETE DI CASA"
BSSID 12:34:56:78:9a:bc
addr 98:3b:8f:12:34:56 type managed
inet6 fe80::9a3b:8fff:fe12:3456/64
U: Uniq=00:11:22:33:44:55
androidboot.serialno=SECRETO123 androidboot.hardware=prova
riga normale: 0000:00:14.3 8086:7e40
EOS
# shellcheck disable=SC1090
(. "$D/sanea.sh"; sanea <"$D/sanea-ingresso.txt") >"$D/sanea-uscita.txt"
for v in ABC123SERIALE CasaMia "RETE DI CASA" 12:34:56:78:9a:bc 12:34:56 3b:8f:12:34:56 9a3b:8fff 00:11:22:33:44:55 SECRETO123; do
    ! grep -q -- "$v" "$D/sanea-uscita.txt" || problema "sanea: '$v' non e' stato tolto"
done
grep -q '98:3b:8f:xx:xx:xx' "$D/sanea-uscita.txt" || problema "sanea: il MAC non e' stato mascherato lasciando l'OUI"
grep -q 'androidboot.hardware=prova' "$D/sanea-uscita.txt" || problema "sanea: la riga della riga di comando e' sparita"
grep -q 'riga normale: 0000:00:14.3 8086:7e40' "$D/sanea-uscita.txt" || problema "sanea: una riga normale e' stata alterata"
if [ ${#PROBLEMI[@]} -gt 0 ]; then fine NO "$(IFS='; '; echo "${PROBLEMI[*]}")"; fi
ok "sanea toglie serial, nomi di rete e Uniq, maschera MAC e identificatori IPv6, lascia il resto"

# --- 2. immagine ---------------------------------------------------------------------------------------------------------------
if [ -z "$IMMAGINE" ]; then
    echo "=== immagine live da $PRODOTTI ==="
    bash "$RADICE/live/crea-immagine-live.sh" "$PRODOTTI" "$D/live.img" --console-seriale >"$D/crea-immagine.txt" 2>&1 ||
        fine NO "immagine live non creata ($(tail -n 1 "$D/crea-immagine.txt"))"
    IMMAGINE=$D/live.img
    COPIA=$IMMAGINE
else
    echo "=== copia dell'immagine $IMMAGINE ==="
    cp --reflink=auto "$IMMAGINE" "$D/live.img"
    COPIA=$D/live.img
fi
OFF_RAPPORTI=$(sfdisk -d "$COPIA" 2>/dev/null | sed -n '/name="chuwi-rapporti"/s/.*start= *\([0-9]*\),.*/\1/p')
[ -n "$OFF_RAPPORTI" ] || fine NO "l'immagine non ha la partizione chuwi-rapporti"
SIZE_RAPPORTI=$(sfdisk -d "$COPIA" 2>/dev/null | sed -n '/name="chuwi-rapporti"/s/.*size= *\([0-9]*\),.*/\1/p')
sfdisk -d "$COPIA" | grep 'name="chuwi-rapporti"' | grep -qi 'type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7' ||
    problema "la partizione chuwi-rapporti non ha il tipo GPT dati Microsoft"
ok "partizione chuwi-rapporti: settore $OFF_RAPPORTI, $SIZE_RAPPORTI settori"

# --- 3. VM ---------------------------------------------------------------------------------------------------------------------
ferma
rm -rf "$RUN"
mkdir -p "$RUN"
INTERNO=$RUN/interno.raw
head -c 134217728 /dev/urandom >"$INTERNO"
sha256sum "$INTERNO" | cut -d' ' -f1 >"$RUN/interno.sha-prima"
COD=/usr/share/OVMF/OVMF_CODE_4M.fd
VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
[ -f "$COD" ] && [ -f "$VARS" ] || fine NO "firmware UEFI (ovmf) non trovato"
cp "$VARS" "$RUN/vars.fd"
cpu=()
v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
[ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
"$ADB" start-server >/dev/null 2>&1 || true
echo "=== avvio della VM (porta adb $PORTA) ==="
"${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
    -display none -vga std -no-reboot -rtc base=utc \
    -smbios "type=1,manufacturer=CHUWI-PROVA,product=Prova Diagnostica,version=1.0,serial=$SER_DMI,uuid=$SER_UUID" \
    -smbios "type=2,manufacturer=CHUWI-PROVA,product=Scheda Prova,serial=$SER_DMI" \
    -smbios "type=3,manufacturer=CHUWI-PROVA,serial=$SER_DMI" \
    -serial "file:$RUN/seriale.log" -monitor "unix:$RUN/monitor.sock,server,nowait" -pidfile "$RUN/qemu.pid" \
    -device virtio-rng-pci \
    -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device "virtio-net-pci,netdev=rete0,mac=$MAC_PROVA" \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$COD" -drive "if=pflash,format=raw,unit=1,file=$RUN/vars.fd" \
    -device qemu-xhci,id=xhci \
    -drive "file=$COPIA,if=none,id=chiave,format=raw,cache=unsafe" \
    -device "usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0,serial=$SER_USB" \
    -drive "file=$INTERNO,if=none,id=interno,format=raw,cache=unsafe" \
    -device "nvme,drive=interno,serial=$SER_NVME,id=nvme-interno" \
    -device pci-testdev -device intel-hda,id=hda0 -device hda-duplex,bus=hda0.0 -device usb-kbd,bus=xhci.0 \
    -daemonize >>"$D/qemu.txt" 2>&1 || fine NO "QEMU non e' partito"
mon() { python3 -I - "$RUN/monitor.sock" "$1" <<'PY'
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
t=0
avviata=0
while [ $t -lt "$ATTESA_AVVIO" ]; do
    mon "system_wakeup" >/dev/null 2>&1 || true
    # niente tasti nei primi 40 s: con il menu visibile (timeout 5 s, R-I) il primo tasto ne fermerebbe il conto
    [ "$t" -lt 40 ] || mon "sendkey shift" >/dev/null 2>&1 || true
    "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    if [ "$(sh getprop sys.boot_completed)" = 1 ]; then avviata=1; break; fi
    grep -q 'chuwi-live: ERRORE' "$RUN/seriale.log" 2>/dev/null && fine NO "errore dello stadio zero: $(grep 'chuwi-live: ERRORE' "$RUN/seriale.log" | head -1)"
    sleep 5
    t=$((t + 6))
done
[ $avviata = 1 ] || fine NO "avvio non completato in $ATTESA_AVVIO s (console: $RUN/seriale.log)"
echo "avviata dopo circa $t s"
sh "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 3
echo "SELinux: $(sh getenforce)"
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"
sleep 20 # l'avvio finisce di assestarsi prima della base dei rifiuti

avc_norm() { # $1.. = file
    grep -h 'avc: *denied' "$@" 2>/dev/null | sed -E 's/^.*avc: +denied/avc: denied/; s/[0-9]+//g; s/ +/ /g' | sort -u || true
}
raccogli_avc() { # $1 = nome
    sh "dmesg" >"$D/dmesg-$1.txt"
    sh "logcat -d -b all" >"$D/logcat-$1.txt"
    avc_norm "$D/dmesg-$1.txt" "$D/logcat-$1.txt" >"$D/avc-$1.txt"
    echo "rifiuti avc distinti ($1): $(wc -l <"$D/avc-$1.txt")"
}
raccogli_avc prima

# --- 4. app --------------------------------------------------------------------------------------------------------------------
echo "=== app Diagnostica ==="
sh "pm list packages $PACCHETTO" | grep -q "$PACCHETTO" || fine NO "l'app $PACCHETTO non e' installata"
sh "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER" | grep -q "$PACCHETTO" ||
    problema "l'app non compare fra le attivita' del launcher"
sh "ls -l /vendor/bin/chuwi-diagnostica.sh /vendor/etc/init/init.diagnostica.rc" >"$D/file-vendor.txt"
grep -q chuwi-diagnostica.sh "$D/file-vendor.txt" || problema "manca /vendor/bin/chuwi-diagnostica.sh"
sh "mount | grep -c chuwi-rapporti" | grep -qx 0 || problema "la partizione dei rapporti e' montata prima della scrittura"
sh "logcat -c -b all" >/dev/null || true
sh "rm -f /sdcard/Download/RAPPORTO-*.zip" >/dev/null || true
sh "am start -n $PACCHETTO/.DiagnosticaActivity --ez automatico true" | tail -n 2
fatto=0
for _ in $(seq 1 100); do
    sh "logcat -d -b main -s ChuwiDiagnostica:I" >"$D/logcat-app.txt"
    if grep -q 'AUTOMATICO FINITO' "$D/logcat-app.txt"; then fatto=1; break; fi
    sleep 3
done
sed 's/^/    /' "$D/logcat-app.txt" | grep -v '^    ---'
[ $fatto = 1 ] || problema "l'app non ha finito entro 5 minuti (vedere logcat-app.txt)"
sleep 3
A exec-out screencap -p >"$D/schermata.png" 2>/dev/null || true
grep -q 'RACCOLTA FINITA' "$D/logcat-app.txt" || problema "nessuna riga RACCOLTA FINITA dell'app"
grep -q 'DOWNLOAD OK' "$D/logcat-app.txt" || problema "l'app non ha salvato in Download"
grep -qE 'CHIAVETTA SI ' "$D/logcat-app.txt" || problema "l'app non ha scritto sulla chiavetta: $(grep 'CHIAVETTA' "$D/logcat-app.txt" | tail -n 1)"
grep -q 'AUTOMATICO FINITO OK' "$D/logcat-app.txt" || problema "AUTOMATICO FINITO senza OK"
sh "ls /sdcard/Download" >"$D/download-elenco.txt"
NOMEZIP=$(grep -o 'RAPPORTO-[A-Za-z0-9._-]*\.zip' "$D/download-elenco.txt" | head -n 1 || true)
if [ -z "$NOMEZIP" ]; then
    problema "nessun RAPPORTO-*.zip in /sdcard/Download ($(tr '\n' ' ' <"$D/download-elenco.txt"))"
else
    A pull "/sdcard/Download/$NOMEZIP" "$D/download.zip" >/dev/null 2>&1 || problema "impossibile leggere $NOMEZIP da Download"
    if [ -f "$D/download.zip" ]; then
        unzip -tq "$D/download.zip" >"$D/unzip-download.txt" 2>&1 && ok "zip di Download integro: $NOMEZIP ($(stat -c %s "$D/download.zip") byte)" || problema "zip di Download non integro: $(tail -n 1 "$D/unzip-download.txt")"
    fi
fi
case "$NOMEZIP" in RAPPORTO-Prova-Diagnostica-*.zip) ok "nome del rapporto dal modello DMI: $NOMEZIP" ;; *) [ -z "$NOMEZIP" ] || problema "nome del rapporto inatteso: $NOMEZIP" ;; esac
sh "mount | grep -c chuwi-rapporti" | grep -qx 0 || problema "la partizione dei rapporti e' rimasta montata dopo la scrittura"

# --- 5. contenuto del rapporto -------------------------------------------------------------------------------------------------
echo "=== contenuto del rapporto ==="
Z=$D/zip
rm -rf "$Z"
mkdir -p "$Z"
if [ -f "$D/download.zip" ]; then
    unzip -q "$D/download.zip" -d "$Z" || problema "unzip del rapporto non riuscito"
    for f in RAPPORTO.txt riepilogo.txt dati/sistema.txt dati/dmi.txt dati/pci.txt dati/usb.txt dati/moduli.txt dati/kmsg-errori.txt \
        dati/schermo-grafica.txt dati/audio.txt dati/wifi.txt dati/bluetooth.txt dati/sensori.txt dati/fotocamere.txt dati/batteria.txt \
        dati/energia.txt dati/registri/dmesg.txt.gz dati/registri/logcat-sistema.txt.gz; do
        [ -s "$Z/$f" ] || problema "nel rapporto manca o e' vuoto $f"
    done
    # copia leggibile anche dei .gz, per i controlli sotto
    for g in "$Z"/dati/registri/*.gz; do [ -f "$g" ] && gzip -dc "$g" >"${g%.gz}.letto" 2>/dev/null; done
    head -n 25 "$Z/RAPPORTO.txt" | sed 's/^/    /'
    for k in grafica schermo tocco wifi bluetooth audio fotocamere sensori batteria sospensione usb moduli; do
        grep -q "^$k|" "$Z/riepilogo.txt" || problema "riepilogo senza la riga '$k'"
    done
    esito() { grep "^$1|" "$Z/riepilogo.txt" | head -n 1 | cut -d'|' -f3; }
    [ "$(esito grafica)" = funziona ] || problema "grafica: esito '$(esito grafica)' (atteso funziona: bochs-drm)"
    [ "$(esito schermo)" = funziona ] || problema "schermo: esito '$(esito schermo)'"
    [ "$(esito audio)" = funziona ] || problema "audio: esito '$(esito audio)' (atteso funziona: HDA virtuale)"
    [ "$(esito usb)" = funziona ] || problema "usb: esito '$(esito usb)'"
    [ "$(esito wifi)" = non-trovato ] || problema "wifi: esito '$(esito wifi)' (atteso non-trovato: QEMU non ha Wi-Fi)"
    # dispositivi virtuali con il loro driver
    for d in bochs-drm snd_hda_intel xhci_hcd nvme virtio-pci; do
        grep -q "[[:space:]]$d[[:space:]]" "$Z/dati/pci.txt" || problema "pci.txt: il driver $d non risulta agganciato"
    done
    grep -qi 'qemu usb keyboard' "$Z/dati/usb.txt" || problema "usb.txt: la tastiera USB virtuale non compare"
    # il PCI di prova senza driver
    grep -E '^pci' "$Z/dati/pci.txt" | grep -E '1b36:0005' | grep -qE '[[:space:]]-[[:space:]]' || problema "pci.txt: il dispositivo di prova 1b36:0005 non risulta senza driver"
    if grep -E '^altro-' "$Z/riepilogo.txt" | grep '1b36:0005' | grep -q '|nessun-driver|'; then
        ok "il PCI di prova 1b36:0005 e' segnalato come nessun driver"
    else
        problema "riepilogo: il PCI di prova 1b36:0005 non e' segnalato come nessun-driver"
    fi
    grep -q '\[NESSUN DRIVER' "$Z/RAPPORTO.txt" && grep -q '1b36:0005' "$Z/RAPPORTO.txt" || problema "RAPPORTO.txt non riporta il PCI di prova come NESSUN DRIVER"
    grep -q 'Prova Diagnostica' "$Z/dati/dmi.txt" || problema "dmi.txt senza il modello della VM"
    grep -q 'androidboot.hardware=' "$Z/dati/sistema.txt" || problema "sistema.txt senza la riga di comando del kernel"
    # proprieta' di riconoscimento e camere USB (R-D1/R-D4/R-D6/R-D5a); la sezione c'e' sempre, anche senza proprieta' o camere
    grep -q 'riconoscimento hardware (ro.vendor.chuwi.hw' "$Z/dati/sistema.txt" || problema "sistema.txt senza la sezione delle proprieta' di riconoscimento"
    grep -qE '^\[ro\.vendor\.chuwi\.hw\.' "$Z/dati/sistema.txt" && ok "proprieta' ro.vendor.chuwi.hw.* nel rapporto" || problema "sistema.txt senza proprieta' ro.vendor.chuwi.hw.* (non leggibili dal dominio della Diagnostica?)"
    grep -q 'fotocamere USB: removable' "$Z/dati/fotocamere.txt" || problema "fotocamere.txt senza la sezione delle camere USB"
    grep -q 'apexd\|init' "$Z/dati/registri/dmesg.txt.letto" 2>/dev/null || problema "dmesg compresso vuoto o illeggibile"
    # riservatezza
    echo "--- riservatezza"
    TESTI=$(find "$Z" -type f \( -name '*.txt' -o -name '*.letto' \))
    for s in "$SER_DMI" "$SER_UUID" "$SER_USB" "$SER_NVME"; do
        # shellcheck disable=SC2086
        if grep -qi -- "$s" $TESTI 2>/dev/null; then problema "nel rapporto compare '$s': $(grep -li -- "$s" $TESTI | head -n 2 | tr '\n' ' ')"; fi
    done
    # shellcheck disable=SC2086
    if grep -qi -- "$MAC_CODA" $TESTI 2>/dev/null; then problema "il MAC della scheda di rete non e' mascherato: $(grep -li -- "$MAC_CODA" $TESTI | head -n 2 | tr '\n' ' ')"; fi
    # nessun MAC in chiaro (sei coppie esadecimali), salvo 00:...:00 e ff:...:ff
    # shellcheck disable=SC2086
    grep -hoiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' $TESTI 2>/dev/null | grep -viE '^(00:00:00:00:00:00|ff:ff:ff:ff:ff:ff)$' | sort -u >"$D/mac-in-chiaro.txt" || true
    if [ -s "$D/mac-in-chiaro.txt" ]; then problema "nel rapporto ci sono MAC in chiaro: $(head -n 3 "$D/mac-in-chiaro.txt" | tr '\n' ' ')"; else ok "nessun MAC in chiaro, nessun numero di serie nel rapporto"; fi
fi

# --- 6. rifiuti SELinux e montaggi ----------------------------------------------------------------------------------------------
echo "=== SELinux, montaggi, disco interno ==="
raccogli_avc dopo
comm -13 "$D/avc-prima.txt" "$D/avc-dopo.txt" >"$D/avc-nuovi.txt" || true
grep -iE 'diagnostica|chuwi_diag|chuwi-diag|rapporti|raccogli' "$D/avc-nuovi.txt" >"$D/avc-nuovi-diagnostica.txt" || true
echo "rifiuti nuovi in totale: $(wc -l <"$D/avc-nuovi.txt"); legati alla diagnostica: $(wc -l <"$D/avc-nuovi-diagnostica.txt")"
if [ -s "$D/avc-nuovi-diagnostica.txt" ]; then
    problema "$(wc -l <"$D/avc-nuovi-diagnostica.txt") rifiuti SELinux nuovi legati alla diagnostica (avc-nuovi-diagnostica.txt)"
    head -n 6 "$D/avc-nuovi-diagnostica.txt" | sed 's/^/    /'
fi
if [ -s "$D/avc-nuovi.txt" ]; then
    echo "(informativo) rifiuti nuovi non legati alla diagnostica:"
    head -n 6 "$D/avc-nuovi.txt" | sed 's/^/    /'
fi
sh "cat /proc/mounts" >"$D/mounts-finale.txt"
! grep -q chuwi-rapporti "$D/mounts-finale.txt" || problema "chuwi-rapporti ancora montata prima dello spegnimento"
if grep -E 'nvme|/dev/block/vd' "$D/mounts-finale.txt" | grep -q .; then problema "una partizione del disco interno e' montata: $(grep -E 'nvme' "$D/mounts-finale.txt" | head -n 1)"; fi
sh "dmesg" | grep -iE 'FAT-fs|vfat' | sed 's/^/    /' | head -n 5 || true

# --- 7. spegnimento e lettura della partizione ---------------------------------------------------------------------------------
echo "=== spegnimento e lettura della partizione chuwi-rapporti ==="
sh "sync; reboot -p" >/dev/null 2>&1 || true
for _ in $(seq 1 60); do
    [ -f "$RUN/qemu.pid" ] && kill -0 "$(cat "$RUN/qemu.pid")" 2>/dev/null || break
    sleep 2
done
if [ -f "$RUN/qemu.pid" ] && kill -0 "$(cat "$RUN/qemu.pid")" 2>/dev/null; then
    echo "la VM non si e' spenta da sola: spengo QEMU"
    ferma
fi
RAP=$D/rapporti.img
dd if="$COPIA" of="$RAP" bs=512 skip="$OFF_RAPPORTI" count="$SIZE_RAPPORTI" status=none
fsck.fat -n "$RAP" >"$D/fsck.txt" 2>&1 && ok "fsck.fat: la partizione FAT e' integra ($(tail -n 1 "$D/fsck.txt"))" || problema "fsck.fat segnala errori: $(tail -n 3 "$D/fsck.txt" | tr '\n' ' ')"
file "$RAP" 2>/dev/null | grep -q 'label: "RAPPORTI' && ok "etichetta di volume RAPPORTI" || problema "etichetta di volume non RAPPORTI ($(file "$RAP" | sed 's/.*label/label/'))"
MTOOLS_SKIP_CHECK=1 mdir -i "$RAP" ::/ >"$D/mdir.txt" 2>&1 || problema "mdir non legge la partizione"
cat "$D/mdir.txt" | sed 's/^/    /'
mkdir -p "$D/dalla-partizione"
MTOOLS_SKIP_CHECK=1 mcopy -n -i "$RAP" "::/RAPPORTO-*.zip" "$D/dalla-partizione/" >/dev/null 2>&1 || true
ls "$D"/dalla-partizione/RAPPORTO-*.zip >/dev/null 2>&1 || problema "nessun RAPPORTO-*.zip sulla partizione chuwi-rapporti"
for z in "$D"/dalla-partizione/RAPPORTO-*.zip; do
    [ -f "$z" ] || continue
    unzip -tq "$z" >"$D/unzip-partizione.txt" 2>&1 && ok "zip sulla chiavetta integro: ${z##*/} ($(stat -c %s "$z") byte)" || problema "zip sulla chiavetta non integro: $(tail -n 1 "$D/unzip-partizione.txt")"
    if [ -f "$D/download.zip" ]; then
        # i due zip hanno lo stesso contenuto (la copia sulla chiavetta e' quella di Download)
        if cmp -s "$z" "$D/download.zip"; then ok "lo zip della chiavetta e' identico a quello di Download"; else problema "lo zip della chiavetta e' diverso da quello di Download"; fi
    fi
done
if ls "$D"/dalla-partizione/*.parziale >/dev/null 2>&1 || grep -q 'parziale' "$D/mdir.txt"; then problema "file .parziale rimasto sulla partizione"; fi
# montaggio vfat vero sul server, se si puo' (serve root)
if sudo -n true 2>/dev/null; then
    mkdir -p "$D/mnt"
    if sudo -n mount -t vfat -o ro,loop "$RAP" "$D/mnt" 2>"$D/mount.txt"; then
        ls "$D/mnt" | grep -q '^RAPPORTO-.*\.zip$' && ok "montata come vfat sul server: $(ls "$D/mnt" | tr '\n' ' ')" || problema "montata come vfat ma senza il rapporto"
        sudo -n umount "$D/mnt" || true
    else
        problema "mount vfat sul server non riuscito: $(cat "$D/mount.txt")"
    fi
else
    echo "(sudo senza password non disponibile: il montaggio vfat vero non si prova; lettura fatta con fsck.fat e mtools, che leggono la stessa FAT)"
fi
# disco interno e dischi esca intatti
[ "$(sha256sum "$INTERNO" | cut -d' ' -f1)" = "$(cat "$RUN/interno.sha-prima")" ] && ok "disco interno (NVMe) intatto" || problema "il disco interno e' stato modificato"
rm -f "$INTERNO"

if [ ${#PROBLEMI[@]} -gt 0 ]; then
    fine NO "$(IFS='; '; echo "${PROBLEMI[*]}")"
fi
fine SI
