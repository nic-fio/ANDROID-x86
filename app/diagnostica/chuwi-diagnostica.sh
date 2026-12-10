#!/system/bin/sh
# CHUWI-ANDROID - raccoglitore della diagnostica (binario 4-G, app "Diagnostica"). Gira sul dispositivo come servizio
# di init (init.diagnostica.rc, dominio su: solo build userdebug/eng) e SOLO su richiesta dell'app, che scrive la
# proprieta' sys.chuwi.diag.raccogli (o sys.chuwi.diag.chiavetta). Tutto in sola lettura, tranne i file del rapporto e la
# scrittura sulla partizione chuwi-rapporti. Vedi LEGGIMI.md.
#   chuwi-diagnostica.sh raccogli [cartella]   legge hardware e stato, prepara <cartella>/rapporto/ (RAPPORTO.txt,
#                                              riepilogo.txt, dati/): l'app ne fa lo zip (su Android non c'e' un "zip")
#   chuwi-diagnostica.sh chiavetta [cartella]  copia <cartella>/rapporto.zip nella partizione FAT chuwi-rapporti (volume RAPPORTI) della
#                                              chiavetta di avvio, montata solo per il tempo della scrittura
# <cartella> predefinita: i dati dell'app (/data/data/org.chuwiandroid.diagnostica/files); si passa un'altra per le prove
# a mano da adb root. Esiti verso l'app: file "stato" e "chiavetta.esito" nella cartella.
# Riservatezza: niente numeri di serie (DMI, USB, NVMe...), MAC mascherati (OUI e basta), nessun SSID/BSSID, niente dati
# delle app (del logcat solo i buffer di sistema e di crash). Il filtro finale (sanea) passa su ogni file di testo.
# Parametro del kernel: chuwi.diagnostica=0 la spegne (lo script esce subito).
# Su Android sh e' mksh: solo costrutti POSIX, niente "local" ne' array.

PKG=org.chuwiandroid.diagnostica
MODO=$1
APP=${2:-/data/data/$PKG/files}
PUNTO=/dev/chuwi-rapporti
cmdline=" $(cat /proc/cmdline) "
case "$cmdline" in
    *" chuwi.diagnostica=0 "*)
        echo "chuwi-diagnostica: spenta da riga di comando (chuwi.diagnostica=0)" >/dev/kmsg 2>/dev/null
        exit 0
        ;;
esac

esegui() { timeout 20 "$@" 2>&1; }
sez() { echo; echo "=== $* ==="; }
primariga() { head -n 1 "$1" 2>/dev/null; }
leggi() { cat "$1" 2>/dev/null | head -n 1; }
log() { echo "chuwi-diagnostica: $*" >/dev/kmsg 2>/dev/null; }

# Nome del driver agganciato a un dispositivo sysfs ("" se nessuno).
nome_driver() {
    nd_x=
    [ -L "$1/driver" ] && nd_x=$(readlink "$1/driver")
    echo "${nd_x##*/}"
}

# Filtro di riservatezza (stdin -> stdout): righe con numeri di serie e nomi di rete via, MAC con solo l'OUI, identificatori
# IPv6 EUI-64 (derivano dal MAC).
sanea() {
    sed -E \
        -e '/[Ss]erial[ _]?[Nn]umber|SerialNumber|product_serial|board_serial|chassis_serial|product_uuid|iSerial|[Ss]erial:/d' \
        -e '/SSID|BSSID|[Ss]sid=/d' \
        -e 's/^(U: Uniq=).+/\1<nascosto>/' \
        -e 's/(serialno[=:] *)[^ ]+/\1<nascosto>/g' \
        -e 's/([0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2})[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}/\1:xx:xx:xx/g' \
        -e 's/([Ff][Ee]80::)[0-9A-Fa-f:]+/\1xxxx/g' \
        -e 's/(^|[^0-9.])(10|127|192\.168|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))(\.[0-9]{1,3}){1,3}([^0-9.]|$)/\1<ip>\6/g' \
        -e 's/(^|[^0-9A-Fa-f:])[23][0-9A-Fa-f]{3}(:[0-9A-Fa-f]{0,4}){2,7}([^0-9A-Fa-f:]|$)/\1<ipv6>\3/g'
# Indirizzi IP: si nascondono quelli di rete locale (10/8, 172.16/12, 192.168/16, 127/8) e 100.64/10 (Tailscale e
# CGNAT), piu' gli IPv6 globali (2000::/3, almeno tre gruppi: i nomi ACPI/I2C e gli id HID come TP738200:00 o
# 222A:0001 devono restare leggibili, APP-25); non tutti gli IPv4, perche' le versioni a quattro numeri (firmware
# 0.29.41.5, Chromium) devono restare leggibili.
}

scrivi_esito() { # $1 = file, resto = testo (il file esiste gia', creato dall'app: si scrive senza cambiarne il proprietario)
    se_f=$1
    shift
    echo "$*" >"$se_f" 2>/dev/null
}

# Dati dell'app: proprietario e contesto SELinux, per rendere leggibili all'app i file creati da root.
dai_all_app() { # $1.. = percorsi
    da_ug=$(stat -c '%u:%g' "$APP" 2>/dev/null)
    da_ctx=$(ls -dZ "$APP" 2>/dev/null | cut -d' ' -f1)
    [ -n "$da_ug" ] && chown -R "$da_ug" "$@" 2>/dev/null
    case "$da_ctx" in u:object_r:*) chcon -R "$da_ctx" "$@" 2>/dev/null ;; esac
    chmod -R u+rwX,go+rX "$@" 2>/dev/null
}

# ---------------------------------------------------------------------------------------------------------
# Modo "chiavetta": zip -> partizione chuwi-rapporti del disco di avvio.
# ---------------------------------------------------------------------------------------------------------
if [ "$MODO" = chiavetta ]; then
    ESITO=$APP/chiavetta.esito
    fine_ch() { # $1 = SI|NO, resto = messaggio
        fc_s=$1
        shift
        log "chiavetta: $fc_s $*"
        scrivi_esito "$ESITO" "$fc_s $*"
        dai_all_app "$ESITO"
        exit 0
    }
    ZIP=$APP/rapporto.zip
    NOME=$(cat "$APP/rapporto/nome-base.txt" 2>/dev/null).zip
    [ -s "$ZIP" ] || fine_ch NO "manca il file del rapporto ($ZIP)"
    case "$NOME" in RAPPORTO-*.zip) ;; *) fine_ch NO "nome del rapporto non valido" ;; esac
    bpu=
    for w in $cmdline; do
        case "$w" in
            androidboot.boot_part_uuid=*) bpu=${w#*=} ;;
            chuwi.diagnostica.boot_part_uuid=*) [ -n "$bpu" ] || bpu=${w#*=} ;; # solo per le prove con -kernel in QEMU
        esac
    done
    [ -n "$bpu" ] || fine_ch NO "il kernel non dice da quale disco e' partito (androidboot.boot_part_uuid)"
    bpu=$(echo "$bpu" | tr 'A-Z' 'a-z')
    # Si cerca SOLO sul disco della chiavetta, cioe' quello che contiene la ESP (PARTUUID = boot_part_uuid): una partizione
    # chuwi-rapporti di un altro disco non si guarda mai, ne' il disco interno.
    esp=
    for u in /sys/class/block/*/uevent; do
        d=${u%/uevent}
        n=${d##*/}
        case "$n" in loop* | zram* | dm-* | ram*) continue ;; esac
        if grep -qix "PARTUUID=$bpu" "$u" 2>/dev/null; then
            esp=$n
            break
        fi
    done
    [ -n "$esp" ] || fine_ch NO "il disco di avvio non c'e' (chiavetta staccata, modalita' in RAM?)"
    l=$(readlink "/sys/class/block/$esp")
    l=${l%/*}
    disco=${l##*/}
    [ -n "$disco" ] && [ "$disco" != "$esp" ] || fine_ch NO "disco di avvio non riconosciuto"
    dev=
    for u in /sys/class/block/$disco/$disco*/uevent; do
        if grep -qx 'PARTNAME=chuwi-rapporti' "$u" 2>/dev/null; then
            d=${u%/uevent}
            dev=${d##*/}
            break
        fi
    done
    [ -n "$dev" ] || fine_ch NO "la chiavetta non ha la partizione chuwi-rapporti (immagine vecchia)"
    # Chiavetta USB: vold monta da solo le partizioni vfat di un disco USB (volume pubblico, /mnt/media_rw/<id>, con "LOST.DIR"),
    # e una seconda montatura della stessa partizione con un altro contesto SELinux fallirebbe ("Same superblock, different
    # security settings"): se e' gia' montata si scrive li' (e si fa sync, senza smontare: la smonta vold). Altrimenti (disco
    # non gestito da vold, per esempio NVMe) la si monta qui, solo per il tempo della scrittura.
    mm=$(cat "/sys/class/block/$dev/dev" 2>/dev/null)
    DEST=
    NOSTRO=0
    while read -r msrc mdir mtipo _; do
        case "$msrc" in "/dev/block/$dev" | "/dev/block/vold/public:${mm%:*},${mm#*:}") ;; *) continue ;; esac
        [ "$mtipo" = vfat ] || continue
        DEST=$mdir
        break
    done </proc/mounts
    if [ -z "$DEST" ]; then
        [ -d "$PUNTO" ] || mkdir -m 0700 "$PUNTO" 2>/dev/null
        if grep -q " $PUNTO " /proc/mounts; then fine_ch NO "la partizione e' gia' montata (un'altra scrittura in corso?)"; fi
        mount -t vfat -o nosuid,nodev,noexec,noatime,sync,context=u:object_r:chuwi_rapporti_file:s0 "/dev/block/$dev" "$PUNTO" 2>$APP/mount.err
        grep -q " $PUNTO " /proc/mounts || fine_ch NO "montaggio di $dev non riuscito: $(tr '\n' ' ' <$APP/mount.err)"
        rm -f $APP/mount.err
        DEST=$PUNTO
        NOSTRO=1
    fi
    [ -d "$DEST" ] && [ -w "$DEST" ] || fine_ch NO "la partizione e' montata in $DEST ma non si puo' scrivere"
    # Spazio: se serve, si tolgono i rapporti piu' vecchi (solo RAPPORTO-*.zip scritti da noi).
    dim=$(stat -c %s "$ZIP")
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        lib=$(df -k "$DEST" 2>/dev/null | awk 'NR == 2 {print $4 + 0}')
        [ "${lib:-0}" -lt $((dim / 1024 * 2 + 1024)) ] || break
        vec=$(ls "$DEST"/RAPPORTO-*.zip 2>/dev/null | head -n 1)
        [ -n "$vec" ] || break
        log "chiavetta: spazio scarso ($lib KiB), tolgo $vec"
        rm -f "$vec"
    done
    rc=0
    cp "$ZIP" "$DEST/$NOME.parziale" 2>$APP/cp.err && mv "$DEST/$NOME.parziale" "$DEST/$NOME" || rc=1
    sync
    if [ $rc = 0 ] && [ "$(stat -c %s "$DEST/$NOME" 2>/dev/null)" = "$dim" ]; then
        esito="SI $NOME"
    else
        esito="NO scrittura non riuscita: $(tr '\n' ' ' <$APP/cp.err)"
        rm -f "$DEST/$NOME.parziale"
    fi
    rm -f $APP/cp.err
    sync
    if [ $NOSTRO = 1 ]; then
        umount "$PUNTO" 2>/dev/null || { sleep 1; umount "$PUNTO" 2>/dev/null; }
        if grep -q " $PUNTO " /proc/mounts; then esito="NO smontaggio non riuscito: la partizione resta montata"; fi
    fi
    fine_ch "${esito%% *}" "${esito#* }"
fi

[ "$MODO" = raccogli ] || { echo "uso: $0 raccogli|chiavetta [cartella]" >&2; exit 2; }

# ---------------------------------------------------------------------------------------------------------
# Modo "raccogli"
# ---------------------------------------------------------------------------------------------------------
ID=$(getprop sys.chuwi.diag.raccogli)
[ -d "$APP" ] || { log "raccogli: manca la cartella dell'app ($APP)"; exit 1; }
STATO=$APP/stato
scrivi_esito "$STATO" "IN CORSO $ID"
log "raccogli: inizio (richiesta $ID)"

R=$APP/rapporto
D=$R/dati
W=$R/lavoro
rm -rf "$R"
mkdir -p "$D" "$W"
exec 2>>"$W/errori-script.txt"

# --- inventario dei dispositivi -----------------------------------------------------------------------------
nome_vendor() {
    case "$1" in
        8086) echo Intel ;; 1002) echo AMD/ATI ;; 1022) echo AMD ;; 10de) echo NVIDIA ;; 10ec) echo Realtek ;;
        14c3) echo MediaTek ;; 168c) echo Qualcomm-Atheros ;; 17cb) echo Qualcomm ;; 14e4) echo Broadcom ;;
        1b36) echo Red-Hat/QEMU ;; 1af4) echo virtio ;; 1234) echo QEMU-VGA ;; 144d) echo Samsung ;;
        1987) echo Phison ;; 1c5c) echo SK-hynix ;; 15b7) echo SanDisk ;; 1217) echo O2-Micro ;; 1b4b) echo Marvell ;;
        *) echo "" ;;
    esac
}

# $W/dev.lst: bus|nome|id|classe|driver|modalias|descrizione  (driver "-" = nessuno). Niente numeri di serie.
elenca_dispositivi() {
    : >"$W/dev.lst"
    for ed_d in /sys/bus/pci/devices/*; do
        [ -d "$ed_d" ] || continue
        ed_v=$(leggi "$ed_d/vendor"); ed_v=${ed_v#0x}
        ed_i=$(leggi "$ed_d/device"); ed_i=${ed_i#0x}
        ed_c=$(leggi "$ed_d/class"); ed_c=${ed_c#0x}
        ed_dr=$(nome_driver "$ed_d")
        echo "pci|${ed_d##*/}|$ed_v:$ed_i|$ed_c|${ed_dr:--}|$(leggi "$ed_d/modalias")|$(nome_vendor "$ed_v")" >>"$W/dev.lst"
    done
    # interfacce USB (il driver e' agganciato alle interfacce)
    for ed_d in /sys/bus/usb/devices/*:*; do
        [ -d "$ed_d" ] || continue
        ed_p=${ed_d%:*}
        ed_cl="$(leggi "$ed_d/bInterfaceClass")$(leggi "$ed_d/bInterfaceSubClass")$(leggi "$ed_d/bInterfaceProtocol")"
        ed_dr=$(nome_driver "$ed_d")
        echo "usb|${ed_d##*/}|$(leggi "$ed_p/idVendor"):$(leggi "$ed_p/idProduct")|$ed_cl|${ed_dr:--}|$(leggi "$ed_d/modalias")|$(leggi "$ed_p/manufacturer") $(leggi "$ed_p/product")" >>"$W/dev.lst"
    done
    # HID
    for ed_d in /sys/bus/hid/devices/*; do
        [ -d "$ed_d" ] || continue
        ed_n=${ed_d##*/}
        ed_dr=$(nome_driver "$ed_d")
        ed_nm=$(sed -n 's/^HID_NAME=//p' "$ed_d/uevent" 2>/dev/null | head -n 1)
        echo "hid|$ed_n|${ed_n%.*}|hid|${ed_dr:--}|$(leggi "$ed_d/modalias")|$ed_nm" >>"$W/dev.lst"
    done
    # I2C (i client, non gli adattatori) e SPI
    for ed_d in /sys/bus/i2c/devices/* /sys/bus/spi/devices/*; do
        [ -d "$ed_d" ] || continue
        [ -e "$ed_d/new_device" ] && continue
        ed_b=i2c
        case "$ed_d" in /sys/bus/spi/*) ed_b=spi ;; esac
        ed_dr=$(nome_driver "$ed_d")
        echo "$ed_b|${ed_d##*/}|$(leggi "$ed_d/name")|$ed_b|${ed_dr:--}|$(leggi "$ed_d/modalias")|" >>"$W/dev.lst"
    done
    # dispositivi della piattaforma nati da ACPI (modalias acpi:)
    for ed_d in /sys/bus/platform/devices/*; do
        [ -d "$ed_d" ] || continue
        ed_m=$(leggi "$ed_d/modalias")
        case "$ed_m" in acpi:*) ;; *) continue ;; esac
        ed_dr=$(nome_driver "$ed_d")
        echo "acpi|${ed_d##*/}|${ed_m#acpi:}|acpi|${ed_dr:--}|$ed_m|" >>"$W/dev.lst"
    done
}
elenca_dispositivi

# Moduli disponibili che combaciano col modalias di ogni dispositivo senza driver: si genera una funzione di shell con un
# "case" per ogni alias di modules.alias (il confronto e' fatto dalla shell, nessun bisogno di awk con le espressioni regolari).
ALIAS=
for ma_f in /vendor/lib/modules/modules.alias /vendor_dlkm/lib/modules/modules.alias /system/lib/modules/modules.alias /lib/modules/modules.alias; do
    [ -r "$ma_f" ] && { ALIAS=$ma_f; break; }
done
sed 's/^\(.*\)$/\1/' /proc/modules 2>/dev/null | cut -d' ' -f1 >"$W/caricati.lst"
if [ -n "$ALIAS" ]; then
    {
        echo 'corrisponde() {'
        sed -n 's/^alias \([A-Za-z0-9_:*?.+-]*\) \([A-Za-z0-9_-]*\)$/case "$1" in \1) echo \2;; esac/p' "$ALIAS"
        echo 'return 0; }'
    } >"$W/corrisponde.sh"
    . "$W/corrisponde.sh"
fi
# $1 = modalias: stampa i moduli corrispondenti, ognuno con "(caricato)" o "(non caricato)"
moduli_per() {
    mp_o=
    for mp_m in $(corrisponde "$1" 2>/dev/null | sort -u); do
        if grep -qx "$mp_m" "$W/caricati.lst" 2>/dev/null; then mp_o="$mp_o $mp_m(caricato)"; else mp_o="$mp_o $mp_m(non-caricato)"; fi
    done
    echo "${mp_o# }"
}

dmesg >"$W/dmesg.txt" 2>&1
logcat -d -b system -b crash -v threadtime -v year >"$W/logcat.txt" 2>&1

# Errori del kernel legati ai driver dati (regex "a|b|c"): fino a 3 righe.
err_drv() {
    grep -E "\] ($1)[ :[]" "$W/dmesg.txt" 2>/dev/null | grep -iE 'fail|error|timed out|unable|cannot|not found|denied|with error' | grep -v 'regulatory.db' | head -n 3
}
# Nome dei firmware che il kernel non ha trovato per i driver dati.
fw_mancanti() {
    grep -E "\] ($1)[ :[]" "$W/dmesg.txt" 2>/dev/null | sed -n 's/.*Direct firmware load for \([^ ]*\) failed.*/\1/p' | sort -u | head -n 3 | tr '\n' ' '
}

RIEP=$W/riepilogo.lst
: >"$RIEP"
riga() { echo "$1|$2|$3|$4" >>"$RIEP"; } # chiave|titolo|esito|motivo (esito: funziona errori nessun-driver non-trovato)

# --- identita' e sistema -------------------------------------------------------------------------------------
{
    sez "immagine"
    for p in ro.build.fingerprint ro.build.display.id ro.build.version.release ro.build.version.sdk ro.build.type ro.build.date ro.product.name ro.build.flavor; do
        echo "$p = $(getprop $p)"
    done
    for f in /vendor/etc/chuwi-versione /system_ext/etc/chuwi-versione; do [ -r $f ] && { echo "--- $f"; cat $f; }; done
    sez "kernel"
    cat /proc/version
    sez "riga di comando del kernel"
    cat /proc/cmdline
    sez "tempo di funzionamento"
    cut -d' ' -f1 /proc/uptime
    date '+%F %T %Z'
    sez "SELinux"
    getenforce
    sez "variabili di build (ro.vendor.chuwi.*)"
    getprop | grep -E '^\[ro\.vendor\.chuwi'
    sez "riconoscimento hardware (ro.vendor.chuwi.hw.*, vendor.chuwi.audio.scheda, vendor.chuwi.tastiera.*)"
    getprop | grep -E '^\[(ro\.vendor\.chuwi\.hw\.|vendor\.chuwi\.audio\.scheda|vendor\.chuwi\.tastiera\.)'
} >"$D/sistema.txt" 2>&1

{
    sez "DMI (solo campi senza numeri di serie)"
    for f in sys_vendor product_name product_version product_family product_sku board_vendor board_name board_version bios_vendor bios_version bios_date bios_release chassis_type modalias; do
        [ -r /sys/class/dmi/id/$f ] && echo "$f = $(leggi /sys/class/dmi/id/$f)"
    done
    [ -d /sys/class/dmi/id ] || echo "(nessuna tabella DMI: il firmware non la fornisce)"
} >"$D/dmi.txt" 2>&1
DMI_MODELLO=$(leggi /sys/class/dmi/id/product_name | tr -c 'A-Za-z0-9\n' '-' | tr -s '-' | sed 's/^-//; s/-$//')
[ -n "$DMI_MODELLO" ] || DMI_MODELLO=dispositivo
DMI_DESC="$(leggi /sys/class/dmi/id/sys_vendor) $(leggi /sys/class/dmi/id/product_name)"

{
    sez "processore (primo core) e numero di core"
    grep -m 12 -E '^(vendor_id|cpu family|model|model name|stepping|microcode|cpu MHz|cache size|flags)' /proc/cpuinfo 2>/dev/null | cut -c1-600
    echo "core logici: $(grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
    sez "frequenze"
    echo "driver cpufreq: $(leggi /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver)  governatore: $(leggi /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor)"
    sez "memoria"
    grep -E 'MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree' /proc/meminfo
    sez "spazio"
    esegui df -h /data /vendor /system
} >"$D/cpu-memoria.txt" 2>&1

# --- PCI, USB, ACPI, I2C/HID, moduli ---------------------------------------------------------------------------
{
    sez "PCI: indirizzo | vendor:device | classe | driver | modalias | note (driver - = nessuno)"
    grep '^pci|' "$W/dev.lst" | tr '|' '\t'
    sez "lspci -nn -k (strumento di Android)"
    esegui lspci -nn -k
} >"$D/pci.txt" 2>&1

{
    sez "USB: interfaccia | vendor:product | classi (classe sottoclasse protocollo) | driver | modalias | produttore e prodotto"
    grep '^usb|' "$W/dev.lst" | tr '|' '\t'
    sez "lsusb (strumento di Android, senza numeri di serie)"
    esegui lsusb
    sez "dispositivi USB: velocita' e classe"
    for u in /sys/bus/usb/devices/*; do
        [ -f "$u/idVendor" ] || continue
        echo "${u##*/}: $(leggi "$u/idVendor"):$(leggi "$u/idProduct") classe $(leggi "$u/bDeviceClass") velocita' $(leggi "$u/speed") Mb/s: $(leggi "$u/manufacturer") $(leggi "$u/product")"
    done
} >"$D/usb.txt" 2>&1

{
    sez "ACPI: dispositivo | HID | stato | dispositivo fisico (con il suo driver) | percorso"
    for a in /sys/bus/acpi/devices/*; do
        [ -d "$a" ] || continue
        ph=
        if [ -d "$a/physical_node" ]; then
            ph="si'; driver $(nome_driver "$a/physical_node")"
        else
            for pn in "$a"/physical_node*; do [ -e "$pn" ] && ph="si'; driver $(nome_driver "$pn")"; done
        fi
        echo "${a##*/} | $(leggi "$a/modalias") | stato $(leggi "$a/status") | ${ph:-nessun dispositivo fisico} | $(leggi "$a/path")"
    done
} >"$D/acpi.txt" 2>&1

{
    sez "I2C, SPI, HID e dispositivi ACPI della piattaforma: bus | nome | id | classe | driver | modalias | descrizione"
    grep -E '^(i2c|spi|hid|acpi)\|' "$W/dev.lst" | tr '|' '\t'
} >"$D/i2c-hid.txt" 2>&1

{
    sez "moduli caricati (lsmod)"
    esegui lsmod
    sez "dispositivi SENZA driver: moduli disponibili che combaciano col modalias (la prima riga di ogni gruppo e' il dispositivo)"
    nessuno=1
    while IFS='|' read -r b n id cl dr mod desc; do
        [ "$dr" = - ] || continue
        [ -n "$mod" ] || continue
        nessuno=0
        mp=$(moduli_per "$mod")
        echo "$b $n ($id classe $cl) $mod"
        echo "    moduli corrispondenti: ${mp:-nessuno}"
    done <"$W/dev.lst"
    [ $nessuno = 1 ] && echo "(nessun dispositivo senza driver con un modalias)"
    sez "file di alias usato"
    echo "${ALIAS:-nessun modules.alias trovato}"
} >"$D/moduli.txt" 2>&1

# --- errori e registri --------------------------------------------------------------------------------------------
{
    sez "firmware non caricati dal kernel"
    grep -iE 'Direct firmware load|firmware.*(failed|not found|missing)|Failed to (load|request) firmware|no suitable firmware' "$W/dmesg.txt" | head -n 80
    sez "errori e avvisi dei driver (kernel)"
    grep -iE 'probe.*failed|failed to (probe|init|register|load|enable|get|request|create|start|read|write)|timed out|-ETIMEDOUT|-ENODEV|-ENOENT|-EIO|-ENOMEM|error -[0-9]+|(^|[^[:alnum:]_])error([^[:alnum:]_]).*(fw|firmware|dma|irq|i2c|usb|pci)|unable to|cannot|WARNING:|BUG:|Oops|call trace' "$W/dmesg.txt" | grep -v 'regulatory.db' | head -n 250
} >"$D/kmsg-errori.txt" 2>&1

# --- grafica, schermo, tocco --------------------------------------------------------------------------------------
HAL_SENSORI=/vendor/bin/hw/android.hardware.sensors-service.chuwi
[ -x "$HAL_SENSORI" ] && timeout 20 "$HAL_SENSORI" --diag 3 >"$W/sensori-diag.txt" 2>&1
{
    sez "schede e uscite DRM"
    for c in /sys/class/drm/card*; do
        [ -e "$c" ] || continue
        n=${c##*/}
        case "$n" in
            card*-*)
                echo "$n: stato $(leggi $c/status) abilitata $(leggi $c/enabled) dpms $(leggi $c/dpms)"
                echo "    modi: $(head -n 4 $c/modes 2>/dev/null | tr '\n' ' ')"
                ;;
            *) echo "$n: driver $(nome_driver $c/device) dispositivo $(leggi $c/device/vendor):$(leggi $c/device/device)" ;;
        esac
    done
    sez "orientamento del pannello e rotazione (diagnosi dell'HAL sensori, vedi anche sensori.txt)"
    grep -E 'rotazione di installazione' "$W/sensori-diag.txt" 2>/dev/null
    grep -iE 'panel.orientation|panel_orientation' "$W/dmesg.txt" | head -n 5
    grep -oE 'video=[^ ]*' /proc/cmdline
    sez "dimensione e densita' (wm)"
    esegui wm size
    esegui wm density
    sez "renderer OpenGL ES (SurfaceFlinger)"
    esegui dumpsys SurfaceFlinger | grep -m 3 -E 'GLES|Renderer|renderer'
    sez "nodi /dev/dri"
    ls -l /dev/dri 2>&1
    sez "messaggi del kernel su schermo e grafica"
    grep -iE 'drm|i915|amdgpu|radeon|nouveau|xe |simpledrm|efifb|vkms|virtio_gpu|bochs|fb[0-9]' "$W/dmesg.txt" | head -n 60
} >"$D/schermo-grafica.txt" 2>&1

{
    sez "dispositivi di ingresso (/proc/bus/input/devices)"
    cat /proc/bus/input/devices
    sez "dispositivi di tocco riconosciuti"
} >"$D/ingressi.txt" 2>&1
# schermi tattili: INPUT_PROP_DIRECT (bit 1 di PROP) oppure ABS_MT_POSITION_X (bit 53 di ABS)
TOCCO=
tocco_valuta() {
    [ -n "$t_name" ] || return 0
    tv_t=0
    case "${t_prop##* }" in *[2367abefABEF]) tv_t=1 ;; esac
    tv_w=${t_abs##* }
    if [ -n "$tv_w" ]; then
        tv_w="0000000000000000$tv_w"
        tv_w=${tv_w#${tv_w%????????????????}}
        tv_d=${tv_w#??}
        tv_d=${tv_d%${tv_d#?}}
        case "$tv_d" in [2367abefABEF]) tv_t=1 ;; esac
    fi
    if [ $tv_t = 1 ]; then
        tv_e=${t_h##*event}
        tv_e=${tv_e%% *}
        tv_p=$(readlink -f "/sys/class/input/event$tv_e/device" 2>/dev/null)
        tv_dr=
        tv_k=0
        while [ -n "$tv_p" ] && [ "$tv_p" != / ] && [ $tv_k -lt 6 ]; do
            tv_dr=$(nome_driver "$tv_p")
            [ -n "$tv_dr" ] && break
            tv_p=${tv_p%/*}
            tv_k=$((tv_k + 1))
        done
        TOCCO="$TOCCO\"$t_name\" (event$tv_e, driver ${tv_dr:-?}); "
        echo "tocco: \"$t_name\" event$tv_e driver ${tv_dr:-?}" >>"$D/ingressi.txt"
    fi
}
t_name=
t_h=
t_prop=
t_abs=
while IFS= read -r t_l; do
    case "$t_l" in
        "N: Name="*) t_name=${t_l#N: Name=\"}; t_name=${t_name%\"} ;;
        "H: Handlers="*) t_h=${t_l#H: Handlers=} ;;
        "B: PROP="*) t_prop=${t_l#B: PROP=} ;;
        "B: ABS="*) t_abs=${t_l#B: ABS=} ;;
        "")
            tocco_valuta
            t_name=; t_h=; t_prop=; t_abs=
            ;;
    esac
done </proc/bus/input/devices
tocco_valuta
[ -n "$TOCCO" ] || echo "(nessuno schermo tattile riconosciuto)" >>"$D/ingressi.txt"

# --- audio ---------------------------------------------------------------------------------------------------------
{
    sez "schede audio (/proc/asound/cards)"
    cat /proc/asound/cards 2>&1
    sez "dispositivi PCM (/proc/asound/pcm)"
    cat /proc/asound/pcm 2>&1
    for c in /proc/asound/card[0-9]*; do
        [ -d "$c" ] || continue
        sez "scheda ${c##*card}: codec"
        for cf in $c/codec#*; do [ -r "$cf" ] && head -n 4 "$cf"; done
        echo "id: $(leggi $c/id)"
    done
    sez "dispositivi di suono /dev/snd"
    ls /dev/snd 2>&1 | tr '\n' ' '
    echo
    sez "messaggi del kernel (audio)"
    grep -iE 'snd_|sof|hda|asoc|alsa|audio|codec|sound' "$W/dmesg.txt" | head -n 60
} >"$D/audio.txt" 2>&1

# --- sensori -------------------------------------------------------------------------------------------------------
{
    sez "sensori IIO (/sys/bus/iio/devices)"
    for s in /sys/bus/iio/devices/iio:device*; do
        [ -d "$s" ] || continue
        echo "${s##*/}: nome $(leggi $s/name) etichetta $(leggi $s/label)"
        sp=$(readlink -f "$s/device" 2>/dev/null)
        sk=0
        while [ -n "$sp" ] && [ "$sp" != / ] && [ $sk -lt 5 ]; do
            if [ -r "$sp/modalias" ]; then echo "    dispositivo padre: ${sp##*/} modalias $(leggi $sp/modalias) driver $(nome_driver $sp)"; break; fi
            sp=${sp%/*}
            sk=$((sk + 1))
        done
        # tutti i file dell'accelerometro (raw x/y/z, scale, mount_matrix...): servono per capire il verso del montaggio
        for mf in "$s"/in_accel_* "$s"/in_anglvel_mount_matrix "$s"/mount_matrix; do
            [ -r "$mf" ] && echo "    ${mf##*/}: $(tr '\n' ' ' <"$mf" 2>/dev/null)"
        done
    done
    sez "HAL sensori: voce hwdb scelta, rotazione del pannello e matrice finale e valori grezzi / per Android (android.hardware.sensors-service.chuwi --diag 3)"
    cat "$W/sensori-diag.txt" 2>/dev/null || echo "(HAL sensori assente)"
    sez "sensori visti da Android (dumpsys sensorservice)"
    esegui dumpsys sensorservice | grep -E '^0x[0-9a-fA-F]+\)' | head -n 30
    sez "rotazione automatica"
    esegui settings get system accelerometer_rotation
} >"$D/sensori.txt" 2>&1

# --- rotazione dello schermo (perche' il tablet non gira: impostazioni, finestre, sensore, stato del dispositivo) -----------
{
    sez "impostazioni di rotazione (system)"
    for k in accelerometer_rotation user_rotation; do echo "system $k = $(settings get system $k 2>/dev/null)"; done
    sez "impostazioni di rotazione e modo finestre (secure e global; null = non impostata)"
    for k in accelerometer_rotation_angles show_rotation_suggestions hide_rotation_lock_toggle_for_accessibility; do echo "secure $k = $(settings get secure $k 2>/dev/null)"; done
    for k in enable_freeform_support force_resizable_activities enable_desktop_mode force_desktop_mode_on_external_displays; do echo "global $k = $(settings get global $k 2>/dev/null)"; done
    sez "proprieta' del nostro modo finestre e dell'immagine (getprop: chuwi, desktop, freeform, rotazione)"
    getprop | grep -iE 'chuwi|desktop|freeform|rotat|orient' | head -n 60
    sez "dumpsys window displays (filtrato: rotazione, orientamento, windowingMode, freeform, desktop)"
    esegui dumpsys window displays | grep -iE 'rotat|orient|freeform|desktop|windowingMode|FixedToUser|IgnoreOrientation|sensor' | head -n 200
    sez "dumpsys window (filtrato)"
    esegui dumpsys window | grep -iE 'rotat|orient|freeform|desktop|windowingMode|FixedToUser|IgnoreOrientation|WindowOrientationListener|mSensorEnabled|ProposedRotation|DesiredRotation|OrientationSensorJudge' | head -n 200
    sez "dumpsys sensorservice (completo, primi 400 righe: ultimi eventi dell'accelerometro con i valori)"
    esegui dumpsys sensorservice | head -n 400
    sez "dumpsys device_state"
    esegui dumpsys device_state | head -n 60
    sez "dumpsys input (filtrato: tablet mode, SW_TABLET_MODE, lid)"
    esegui dumpsys input | grep -iE 'tablet.?mode|SW_TABLET|lid|switch' | head -n 40
} >"$D/rotazione.txt" 2>&1

# --- fotocamere -----------------------------------------------------------------------------------------------------
{
    sez "nodi video4linux (/sys/class/video4linux)"
    for v in /sys/class/video4linux/*; do
        [ -e "$v" ] || continue
        echo "${v##*/}: $(leggi $v/name) driver $(nome_driver $v/device)"
    done
    sez "nodi /dev/video* e /dev/media*"
    ls /dev/video* /dev/media* 2>&1 | tr '\n' ' '
    echo
    sez "fotocamere viste da Android (dumpsys media.camera)"
    esegui dumpsys media.camera | grep -E 'Number of camera devices|Camera [0-9]+ (information|facing|orientation)|Device [0-9]+ is' | head -n 20
    sez "libcamera (cam -l), se lo strumento c'e'"
    if [ -x /vendor/bin/cam ]; then esegui /vendor/bin/cam -l; elif command -v cam >/dev/null 2>&1; then esegui cam -l; else echo "(strumento cam assente)"; fi
    sez "sensori e catene di acquisizione: client i2c con driver e PCI multimediali"
    grep -E '^(i2c|acpi)\|' "$W/dev.lst" | grep -iE 'ov[0-9]|gc[0-9]|imx[0-9]|hi[0-9]{3}|s5k|ar[0-9]{4}|GCTI|OVTI|INT347|IMX|SONY|HIMX|ipu|int3472' | tr '|' '\t'
    grep -E '^pci\|' "$W/dev.lst" | awk -F'|' '$4 ~ /^04/' | tr '|' '\t'
    sez "messaggi del kernel (fotocamere)"
    grep -iE 'ipu[0-9]|v4l2|uvc|camera|gc5035|gc8034|ov[0-9]{4}|imx[0-9]{3}|csi' "$W/dmesg.txt" | grep -vE '\] (init|servicemanager|audit|selinux):' | head -n 60
    # Camere USB: dati per decidere interna/esterna e frontale/posteriore (analisi/fotocamere-usb-verso.md, R-D5a).
    # Per ogni nodo video con un antenato USB: percorso, removable, physical_location, stringhe USB, nome ACPI
    # (firmware_node), porta del root hub (connect_type, location, physical_location) e hub padre.
    sez "fotocamere USB: removable, physical_location, firmware_node e porta del root hub (per nodo video)"
    for v in /sys/class/video4linux/video*; do
        [ -e "$v" ] || continue
        cu_u=$(readlink -f "$v/device" 2>/dev/null)
        while [ -n "$cu_u" ] && [ "$cu_u" != / ] && [ ! -e "$cu_u/idVendor" ]; do cu_u=${cu_u%/*}; done
        echo "--- ${v##*/}: $(leggi $v/name) ($(readlink -f $v))"
        if [ ! -e "$cu_u/idVendor" ]; then echo "(nessun antenato USB)"; continue; fi
        echo "dispositivo USB: $cu_u"
        echo "idVendor:idProduct = $(leggi $cu_u/idVendor):$(leggi $cu_u/idProduct)  manufacturer=$(leggi $cu_u/manufacturer)  product=$(leggi $cu_u/product)  bDeviceClass=$(leggi $cu_u/bDeviceClass)"
        echo "removable = $(leggi $cu_u/removable)"
        for cu_f in "$cu_u"/physical_location/*; do [ -f "$cu_f" ] && echo "physical_location/${cu_f##*/} = $(leggi $cu_f)"; done
        echo "firmware_node = $(readlink -f $cu_u/firmware_node 2>/dev/null)  path = $(leggi $cu_u/firmware_node/path)"
        echo "stringa interface del nodo = $(leggi $v/device/interface)"
        echo "uevent del dispositivo USB:"; cat "$cu_u/uevent" 2>/dev/null
        # porta del root hub (usbN/N-0:1.0/usbN-portM) e hub padre; il dispositivo e' N-M o N-M.K...
        cu_n=${cu_u##*/}
        cu_p=${cu_u%/*}
        cu_bus=${cu_n%%-*}
        cu_porta=${cu_n#*-}
        cu_porta=${cu_porta%%.*}
        for cu_pp in "/sys/bus/usb/devices/usb$cu_bus/$cu_bus-0:1.0/usb$cu_bus-port$cu_porta" "$cu_u/port" "$cu_p/$cu_n/port"; do
            [ -d "$cu_pp" ] || continue
            echo "porta $cu_pp: connect_type=$(leggi $cu_pp/connect_type) location=$(leggi $cu_pp/location) usb3_lpm_permit=$(leggi $cu_pp/usb3_lpm_permit)"
            for cu_f in "$cu_pp"/physical_location/*; do [ -f "$cu_f" ] && echo "  physical_location/${cu_f##*/} = $(leggi $cu_f)"; done
            [ -e "$cu_pp/firmware_node" ] && echo "  firmware_node = $(readlink -f $cu_pp/firmware_node) path = $(leggi $cu_pp/firmware_node/path)"
        done
        if [ -e "$cu_p/idVendor" ]; then
            echo "hub padre $cu_p: $(leggi $cu_p/idVendor):$(leggi $cu_p/idProduct) $(leggi $cu_p/product) bDeviceClass=$(leggi $cu_p/bDeviceClass) removable=$(leggi $cu_p/removable)"
        else
            echo "padre $cu_p: root hub (nessun hub intermedio)"
        fi
    done
} >"$D/fotocamere.txt" 2>&1

# Tavole ACPI DSDT/SSDT in binario (per leggere _UPC/_PLD delle porte USB con iasl, fuori dal filtro di testo; senza numeri di serie).
mkdir -p "$D/acpi-tavole" 2>/dev/null
for f in /sys/firmware/acpi/tables/DSDT /sys/firmware/acpi/tables/SSDT*; do
    [ -f "$f" ] && cp "$f" "$D/acpi-tavole/${f##*/}.aml" 2>/dev/null
done

# --- Wi-Fi e Bluetooth (niente SSID, MAC mascherati dal filtro finale) ---------------------------------------------------
{
    sez "interfacce wireless (iw dev)"
    esegui iw dev
    sez "iw phy (elenco e capacita' essenziali)"
    esegui iw phy | grep -E '^Wiphy|Band [0-9]|Supported interface modes|\* (managed|AP|monitor|P2P)' | head -n 40
    sez "dominio di regolamentazione"
    esegui iw reg get
    sez "interfacce di rete (ip link: i MAC sono mascherati)"
    esegui ip -o link
    sez "stato di Android (cmd wifi status; le righe con il nome della rete sono tolte dal filtro)"
    esegui cmd wifi status | head -n 40
    sez "rfkill"
    for r in /sys/class/rfkill/rfkill*; do
        [ -d "$r" ] || continue
        echo "${r##*/}: $(leggi $r/type) $(leggi $r/name) soft=$(leggi $r/soft) hard=$(leggi $r/hard)"
    done
    sez "messaggi del kernel (Wi-Fi)"
    grep -iE 'iwlwifi|ath[0-9]+k|ath1[0-9]|brcm|rtw|rtl8|mt76|mt79|cfg80211|mac80211|wlan|wifi|wl[0-9]' "$W/dmesg.txt" | head -n 80
} >"$D/wifi.txt" 2>&1

{
    sez "adattatori Bluetooth (/sys/class/bluetooth)"
    for b in /sys/class/bluetooth/hci*; do
        [ -e "$b" ] || continue
        echo "${b##*/}: driver $(nome_driver $b/device) tipo $(leggi $b/type)"
    done
    sez "interfacce USB di classe Bluetooth (e0/01/01)"
    grep -E '^usb\|' "$W/dev.lst" | awk -F'|' '$4 == "e00101"' | tr '|' '\t'
    sez "Bluetooth attivo? (impostazione di Android)"
    esegui settings get global bluetooth_on
    sez "stato (dumpsys bluetooth_manager, senza nomi e indirizzi dei dispositivi)"
    esegui dumpsys bluetooth_manager | grep -iE '^ *(state|enabled|mEnable|Bluetooth.*(state|ON|OFF)|name:)' | grep -viE 'name:' | head -n 12
    sez "messaggi del kernel (Bluetooth)"
    grep -iE 'bluetooth|btusb|btintel|btrtl|btmtk|hci[0-9]' "$W/dmesg.txt" | head -n 60
} >"$D/bluetooth.txt" 2>&1

# --- batteria, energia ---------------------------------------------------------------------------------------------------
{
    sez "alimentazione (/sys/class/power_supply, senza numeri di serie)"
    for s in /sys/class/power_supply/*; do
        [ -d "$s" ] || continue
        echo "${s##*/}: $(for f in type status present capacity technology health voltage_now current_now temp online charge_full charge_full_design energy_full energy_full_design cycle_count; do [ -r $s/$f ] && echo -n "$f=$(leggi $s/$f) "; done)"
    done
    sez "dumpsys battery"
    esegui dumpsys battery | head -n 25
} >"$D/batteria.txt" 2>&1

{
    sez "/sys/power"
    for f in state mem_sleep disk pm_freeze_timeout wakeup_count; do [ -r /sys/power/$f ] && echo "$f = $(leggi /sys/power/$f)"; done
    sez "statistiche di sospensione (/sys/power/suspend_stats)"
    for f in /sys/power/suspend_stats/*; do [ -r "$f" ] && [ ! -d "$f" ] && echo "${f##*/} = $(leggi $f)"; done
    sez "messaggi del kernel (PM)"
    grep -E 'PM:|ACPI: PM|suspend|s2idle' "$W/dmesg.txt" | head -n 40
} >"$D/energia.txt" 2>&1

# --- partizioni ------------------------------------------------------------------------------------------------------------
{
    sez "partizioni viste dal kernel (/proc/partitions)"
    cat /proc/partitions
    sez "nomi GPT (PARTNAME) dei dischi"
    for u in /sys/class/block/*/uevent; do
        pn=$(sed -n 's/^PARTNAME=//p' "$u" 2>/dev/null)
        [ -n "$pn" ] && echo "${u%/uevent}: $pn" | sed 's#/sys/class/block/##'
    done
} >"$D/partizioni.txt" 2>&1

# =====================================================================================================================
# Esiti per componente
# =====================================================================================================================
# $1 = chiave dei dispositivi PCI per classe (prefisso), stampa "id|driver" per riga
pci_classe() { grep '^pci|' "$W/dev.lst" | awk -F'|' -v p="$1" 'substr($4, 1, length(p)) == p {print $3 "|" $5 "|" $6}'; }

# --- grafica ---
comp_grafica() {
    g_hw=
    g_senza=
    g_drv=
    for g_x in $(pci_classe 03); do
        g_id=${g_x%%\|*}
        g_r=${g_x#*\|}
        g_dr=${g_r%%\|*}
        g_hw="$g_hw $g_id"
        if [ "$g_dr" = - ]; then g_senza="$g_senza $g_id"; else g_drv="$g_drv $g_dr"; fi
    done
    g_cards=
    for g_c in /sys/class/drm/card[0-9]*; do
        [ -e "$g_c" ] || continue
        case "${g_c##*/}" in *-*) continue ;; esac
        g_cards="$g_cards ${g_c##*/}($(nome_driver $g_c/device))"
    done
    g_ren=$(esegui dumpsys SurfaceFlinger | grep -m 1 '^GLES:' | sed 's/^GLES: *//' | cut -c1-120)
    g_sw=
    case "$g_ren" in *llvmpipe* | *softpipe* | *SwiftShader* | *swiftshader* | *Software* | *software*) g_sw=" (rendering software: nessuna accelerazione della scheda)" ;; esac
    if [ -n "$g_senza" ]; then
        riga grafica Grafica nessun-driver "scheda grafica PCI$g_senza senza driver"
    elif [ -n "$g_cards" ]; then
        riga grafica Grafica funziona "schede DRM:$g_cards; ${g_ren:-renderer non letto}$g_sw"
    elif [ -n "$g_hw" ]; then
        g_e=$(err_drv "$(echo $g_drv | tr ' ' '|')" | head -n 1 | cut -c1-160)
        riga grafica Grafica errori "scheda PCI$g_hw col driver$g_drv ma nessuna scheda DRM${g_e:+: $g_e}"
    else
        riga grafica Grafica non-trovato "nessuna scheda grafica PCI e nessun nodo DRM"
    fi
}
comp_grafica

# --- schermo ---
comp_schermo() {
    s_tot=0
    s_con=
    for s_c in /sys/class/drm/card*-*; do
        [ -e "$s_c" ] || continue
        s_tot=$((s_tot + 1))
        if [ "$(leggi $s_c/status)" = connected ]; then
            s_m=$(head -n 1 $s_c/modes 2>/dev/null)
            s_con="$s_con ${s_c##*/}(${s_m:-senza modi})"
        fi
    done
    s_rot=$(grep -m 1 'rotazione di installazione' "$W/sensori-diag.txt" 2>/dev/null | sed 's/rotazione di installazione del pannello/rotazione del pannello/')
    s_wm=$(esegui wm size | head -n 1)
    if [ -n "$s_con" ]; then
        riga schermo Schermo funziona "uscite collegate:$s_con; $s_wm${s_rot:+; $s_rot}"
    elif [ $s_tot -gt 0 ]; then
        riga schermo Schermo errori "$s_tot uscite video ma nessuna collegata (schermo non riconosciuto o spento)"
    else
        riga schermo Schermo non-trovato "nessuna uscita video (/sys/class/drm)"
    fi
}
comp_schermo

# --- tocco ---
comp_tocco() {
    tc_hid=
    while IFS='|' read -r b n id cl dr mod desc; do
        case "$b" in hid | i2c) ;; *) continue ;; esac
        [ "$dr" = - ] || continue
        [ "$b" = hid ] && tc_hid="$tc_hid hid:${desc:-$n}"
        [ "$b" = i2c ] && case "$mod" in *hid* | *HID*) tc_hid="$tc_hid i2c:$n" ;; esac
    done <"$W/dev.lst"
    if [ -n "$TOCCO" ]; then
        riga tocco Tocco funziona "${TOCCO%; }"
    elif [ -n "$tc_hid" ]; then
        riga tocco Tocco nessun-driver "dispositivi HID/I2C senza driver:$tc_hid"
    else
        riga tocco Tocco non-trovato "nessuno schermo tattile (restano mouse, tastiera e puntatori)"
    fi
}
comp_tocco

# --- Wi-Fi ---
comp_wifi() {
    w_hw=
    w_senza=
    w_drv=
    for w_x in $(pci_classe 0280); do
        w_id=${w_x%%\|*}
        w_r=${w_x#*\|}
        w_dr=${w_r%%\|*}
        w_hw="$w_hw $w_id"
        if [ "$w_dr" = - ]; then w_senza="$w_senza $w_id|${w_r#*\|}"; else w_drv="$w_drv $w_dr"; fi
    done
    w_if=
    for w_n in /sys/class/net/*; do
        [ -d "$w_n/wireless" ] || [ -d "$w_n/phy80211" ] || continue
        w_if="$w_if ${w_n##*/}($(nome_driver $w_n/device))"
    done
    w_st=$(esegui cmd wifi status | head -n 1 | cut -c1-60)
    w_spento=
    case "$w_st" in *[Dd]isabled*) w_spento="; Wi-Fi spento: accenderlo e rifare il rapporto per provarlo" ;; esac
    w_drl=$(echo $w_drv | tr ' ' '|')
    if [ -n "$w_if" ]; then
        w_fw=$(fw_mancanti "${w_drl:-iwlwifi}")
        riga wifi Wi-Fi funziona "interfacce:$w_if${w_hw:+; scheda PCI$w_hw}; ${w_st:-stato non letto}${w_spento}${w_fw:+; firmware non trovati (provati altri): $w_fw}"
    elif [ -n "$w_senza" ]; then
        w_i=${w_senza# }
        w_i=${w_i%%\|*}
        w_mod=$(moduli_per "$(grep "^pci|[^|]*|$w_i|" "$W/dev.lst" | head -n 1 | cut -d'|' -f6)")
        riga wifi Wi-Fi nessun-driver "scheda PCI $w_i senza driver (moduli corrispondenti: ${w_mod:-nessuno})"
    elif [ -n "$w_hw" ]; then
        w_fw=$(fw_mancanti "$w_drl")
        w_e=$(err_drv "$w_drl" | head -n 1 | cut -c1-160)
        riga wifi Wi-Fi errori "scheda PCI$w_hw, driver$w_drv caricato ma nessuna interfaccia wireless${w_fw:+; firmware non caricato: $w_fw}${w_e:+; $w_e}"
    else
        riga wifi Wi-Fi non-trovato "nessuna scheda Wi-Fi (PCI di classe rete wireless) e nessuna interfaccia wireless"
    fi
}
comp_wifi

# --- Bluetooth ---
comp_bluetooth() {
    b_hci=
    for b_n in /sys/class/bluetooth/hci*; do
        [ -e "$b_n" ] || continue
        b_hci="$b_hci ${b_n##*/}($(nome_driver $b_n/device))"
    done
    b_usb=
    b_senza=
    b_drv=
    while IFS='|' read -r b n id cl dr mod desc; do
        [ "$b" = usb ] && [ "$cl" = e00101 ] || continue
        b_usb="$b_usb $id"
        if [ "$dr" = - ]; then b_senza="$b_senza $id"; else b_drv="$b_drv $dr"; fi
    done <"$W/dev.lst"
    b_on=$(settings get global bluetooth_on 2>/dev/null)
    if [ -n "$b_hci" ]; then
        riga bluetooth Bluetooth funziona "adattatori:$b_hci; impostazione di Android: $([ "$b_on" = 1 ] && echo attivo || echo "spento; Bluetooth spento: accenderlo e rifare il rapporto per provarlo")"
    elif [ -n "$b_senza" ]; then
        riga bluetooth Bluetooth nessun-driver "controller USB $b_senza senza driver"
    elif [ -n "$b_usb" ]; then
        b_e=$(err_drv "btusb|btintel|btrtl|btmtk|btbcm|Bluetooth" | head -n 1 | cut -c1-160)
        riga bluetooth Bluetooth errori "controller USB$b_usb, driver$b_drv caricato ma nessun adattatore hci${b_e:+: $b_e}"
    else
        riga bluetooth Bluetooth non-trovato "nessun controller Bluetooth USB e nessun adattatore hci"
    fi
}
comp_bluetooth

# --- audio ---
comp_audio() {
    a_cards=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\) *\]: *\(.*\)$/\1 (\2)/p' /proc/asound/cards 2>/dev/null | tr -s ' ' | tr '\n' ';')
    a_play=$(grep -c playback /proc/asound/pcm 2>/dev/null)
    a_cap=$(grep -c capture /proc/asound/pcm 2>/dev/null)
    a_hw=
    a_senza=
    a_drv=
    for a_x in $(pci_classe 0401) $(pci_classe 0403); do
        a_id=${a_x%%\|*}
        a_r=${a_x#*\|}
        a_dr=${a_r%%\|*}
        a_hw="$a_hw $a_id"
        if [ "$a_dr" = - ]; then a_senza="$a_senza $a_id"; else a_drv="$a_drv $a_dr"; fi
    done
    if [ -n "$a_cards" ]; then
        if [ "${a_play:-0}" -gt 0 ]; then
            riga audio Audio funziona "schede: ${a_cards%;}; uscite ${a_play:-0}, ingressi ${a_cap:-0}"
        else
            riga audio Audio errori "schede: ${a_cards%;} ma nessuna uscita audio (PCM di riproduzione)"
        fi
    elif [ -n "$a_senza" ]; then
        riga audio Audio nessun-driver "scheda audio PCI$a_senza senza driver"
    elif [ -n "$a_hw" ]; then
        a_l=$(echo $a_drv | tr ' ' '|')
        a_fw=$(fw_mancanti "$a_l")
        a_e=$(err_drv "$a_l" | head -n 1 | cut -c1-160)
        riga audio Audio errori "scheda audio PCI$a_hw, driver$a_drv caricato ma nessuna scheda ALSA${a_fw:+; firmware non caricato: $a_fw}${a_e:+; $a_e}"
    else
        riga audio Audio non-trovato "nessuna scheda audio (PCI audio o USB audio) e nessuna scheda ALSA"
    fi
}
comp_audio

# --- fotocamere ---
comp_fotocamere() {
    f_n=$(esegui dumpsys media.camera | sed -n 's/.*Number of camera devices: *\([0-9][0-9]*\).*/\1/p' | head -n 1)
    f_v=
    for f_x in /sys/class/video4linux/video*; do
        [ -e "$f_x" ] || continue
        f_v="$f_v ${f_x##*/}($(leggi $f_x/name))"
    done
    f_cam=$(grep -E '^i2c\|' "$W/dev.lst" | grep -iE 'ov[0-9]|gc[0-9]|imx[0-9]|hi[0-9]{3}|s5k|ar[0-9]{4}' | awk -F'|' '$5 != "-" {print $3"("$5")"}' | tr '\n' ' ')
    f_camsd=$(grep -E '^(i2c|acpi)\|' "$W/dev.lst" | grep -E 'GCTI|OVTI|HIMX|SONY|INT3472|INT347' | awk -F'|' '$5 == "-" {print $3}' | tr '\n' ' ')
    f_ipu=$(grep -E '^pci\|' "$W/dev.lst" | awk -F'|' '$4 ~ /^0480/ && $5 != "-" {print $3"("$5")"}' | tr '\n' ' ')
    if [ "${f_n:-0}" -gt 0 ] 2>/dev/null; then
        riga fotocamere Fotocamere funziona "$f_n fotocamere viste da Android; nodi video:${f_v:- nessuno}"
    elif [ -n "$f_v" ]; then
        riga fotocamere Fotocamere errori "nodi video presenti ($f_v) ma Android non vede nessuna fotocamera (HAL fotocamera o libcamera)"
    elif [ -n "$f_cam" ] || [ -n "$f_ipu" ]; then
        riga fotocamere Fotocamere errori "sensori agganciati ${f_cam:-}${f_ipu:+e scheda di acquisizione $f_ipu}ma nessun nodo video: catena di acquisizione incompleta"
    elif [ -n "$f_camsd" ]; then
        riga fotocamere Fotocamere nessun-driver "sensori ACPI senza driver: $f_camsd"
    else
        riga fotocamere Fotocamere non-trovato "nessuna fotocamera (nessun nodo video, nessun sensore di immagine)"
    fi
}
comp_fotocamere

# --- sensori ---
comp_sensori() {
    se_iio=
    for se_s in /sys/bus/iio/devices/iio:device*; do
        [ -d "$se_s" ] || continue
        se_iio="$se_iio $(leggi $se_s/name)"
    done
    se_acc=$(grep -E '^- (accelerometro|giroscopio|luce)' "$W/sensori-diag.txt" 2>/dev/null | head -n 3 | cut -c1-200 | tr '\n' ';')
    se_voce=$(grep -iE 'hwdb' "$W/sensori-diag.txt" 2>/dev/null | head -n 1 | cut -c1-200)
    if [ -n "$se_acc" ]; then
        riga sensori Sensori funziona "IIO:$se_iio; HAL: ${se_acc%;}${se_voce:+; $se_voce}"
    elif [ -n "$se_iio" ]; then
        riga sensori Sensori errori "sensori IIO presenti ($se_iio) ma l'HAL non ne espone nessuno (rotazione automatica non disponibile)"
    else
        se_nd=$(grep -E '^(i2c|hid)\|' "$W/dev.lst" | awk -F'|' '$5 == "-" {print $2}' | head -n 5 | tr '\n' ' ')
        if [ -n "$se_nd" ]; then
            riga sensori Sensori nessun-driver "nessun sensore IIO; dispositivi i2c/HID senza driver: $se_nd"
        else
            riga sensori Sensori non-trovato "nessun sensore IIO (accelerometro, giroscopio, luce): la rotazione automatica non e' disponibile"
        fi
    fi
}
comp_sensori

# --- batteria ---
comp_batteria() {
    ba_s=
    for ba_x in /sys/class/power_supply/*; do
        [ -d "$ba_x" ] || continue
        [ "$(leggi $ba_x/type)" = Battery ] || continue
        ba_s="$ba_s ${ba_x##*/}: $(leggi $ba_x/capacity)% $(leggi $ba_x/status)"
    done
    ba_acpi=$(ls /sys/bus/acpi/devices 2>/dev/null | grep -c '^PNP0C0A')
    if [ -n "$ba_s" ]; then
        riga batteria Batteria funziona "$ba_s"
    elif [ "${ba_acpi:-0}" -gt 0 ]; then
        riga batteria Batteria nessun-driver "batteria ACPI ($ba_acpi) ma nessun dispositivo di alimentazione di tipo batteria"
    else
        riga batteria Batteria non-trovato "nessuna batteria (dispositivo fisso o batteria non esposta)"
    fi
}
comp_batteria

# --- sospensione ---
comp_sospensione() {
    so_st=$(leggi /sys/power/state)
    so_ms=$(leggi /sys/power/mem_sleep)
    so_fail=$(leggi /sys/power/suspend_stats/fail)
    if [ ! -r /sys/power/state ]; then
        riga sospensione Sospensione non-trovato "il kernel non espone /sys/power/state"
    elif [ "${so_fail:-0}" -gt 0 ] 2>/dev/null; then
        riga sospensione Sospensione errori "stati: $so_st; modi: $so_ms; sospensioni fallite: $so_fail (ultimo errore: $(leggi /sys/power/suspend_stats/last_failed_errno))"
    else
        riga sospensione Sospensione funziona "stati: $so_st; modi di sospensione: ${so_ms:-n.d.}"
    fi
}
comp_sospensione

# --- USB ---
comp_usb() {
    u_hw=
    u_senza=
    for u_x in $(pci_classe 0c03); do
        u_id=${u_x%%\|*}
        u_r=${u_x#*\|}
        u_dr=${u_r%%\|*}
        if [ "$u_dr" = - ]; then u_senza="$u_senza $u_id"; else u_hw="$u_hw $u_id($u_dr)"; fi
    done
    u_n=$(ls /sys/bus/usb/devices 2>/dev/null | grep -cE '^[0-9]+-[0-9.]+$')
    u_e=$(grep -E 'usb [0-9.-]+: .*(device descriptor read.*error|unable to enumerate|device not accepting address|cannot enable|can.t set config|error -[0-9]+)' "$W/dmesg.txt" | head -n 2 | cut -c1-150 | tr '\n' ';')
    if [ -n "$u_senza" ]; then
        riga usb USB nessun-driver "controller USB PCI$u_senza senza driver"
    elif [ -n "$u_hw" ]; then
        if [ -n "$u_e" ]; then
            riga usb USB errori "controller:$u_hw; $u_n dispositivi; errori: $u_e"
        else
            riga usb USB funziona "controller:$u_hw; $u_n dispositivi collegati"
        fi
    elif [ "$u_n" -gt 0 ]; then
        riga usb USB funziona "$u_n dispositivi USB (controller non PCI)"
    else
        riga usb USB non-trovato "nessun controller USB PCI e nessun dispositivo USB"
    fi
}
comp_usb

# --- moduli e altri dispositivi senza driver ---
comp_moduli() {
    mo_n=0
    mo_l=
    : >"$W/altri.lst"
    while IFS='|' read -r b n id cl dr mod desc; do
        [ "$dr" = - ] || continue
        case "$b" in pci | usb | hid | i2c | spi) ;; *) continue ;; esac
        # esclusi: bridge PCI (classe 06), interfacce di hub USB (09), e le classi che hanno la loro riga
        case "$b:$cl" in pci:06* | pci:03* | pci:0280* | pci:0401* | pci:0403* | usb:09*) continue ;; esac
        mp=$(moduli_per "$mod")
        mo_n=$((mo_n + 1))
        case "$mp" in
            *non-caricato*) mo_l="$mo_l $n($mp)" ;;
        esac
        echo "$b|$n|$id|$cl|$mp|$desc" >>"$W/altri.lst"
    done <"$W/dev.lst"
    if [ -n "$mo_l" ]; then
        riga moduli "Moduli del kernel" errori "moduli disponibili ma non caricati per dispositivi senza driver:$mo_l"
    else
        riga moduli "Moduli del kernel" funziona "$(wc -l <"$W/caricati.lst" | tr -d ' ') moduli caricati; nessun modulo disponibile resta non caricato per un dispositivo senza driver"
    fi
}
comp_moduli
while IFS='|' read -r b n id cl mp desc; do
    nome_b=$(echo "$b" | tr 'a-z' 'A-Z')
    riga "altro-$n" "Altro: $nome_b $id" nessun-driver "$nome_b $n ($id${desc:+, $desc}, classe $cl) senza driver; moduli corrispondenti: ${mp:-nessuno}"
done <"$W/altri.lst"

# rotazione: riga in fondo al riepilogo (nessuna attesa: e' una fotografia, non una prova)
comp_rotazione() {
    r_auto=$(settings get system accelerometer_rotation 2>/dev/null)
    r_att=$(esegui dumpsys window displays | grep -m 1 -oE 'mCurrentRotation=[A-Za-z_0-9]+|rotation=[A-Za-z_0-9]+' | head -n 1)
    esegui dumpsys sensorservice >"$W/sensorservice.txt" 2>&1
    if grep -qE 'ts ?= ?[0-9.]+.*wall' "$W/sensorservice.txt" 2>/dev/null; then r_ev=si; else r_ev=no; fi
    riga rotazione Rotazione funziona "rotazione automatica: $([ "$r_auto" = 1 ] && echo accesa || echo "spenta ($r_auto)"); display: ${r_att:-non letta}; sensore con eventi recenti: $r_ev (dettagli in dati/rotazione.txt)"
}
comp_rotazione

# =====================================================================================================================
# Registri compressi
# =====================================================================================================================
mkdir -p "$D/registri"
sanea <"$W/dmesg.txt" | tail -c 4000000 | gzip -c >"$D/registri/dmesg.txt.gz" 2>/dev/null
# logcat: solo system e crash; il filtro toglie le righe con SSID/BSSID e maschera i MAC
sanea <"$W/logcat.txt" | tail -c 6000000 | gzip -c >"$D/registri/logcat-sistema.txt.gz" 2>/dev/null
# scatola nera (solo le chiavette di sviluppo): kmsg degli ultimi avvii precedenti. Il logcat della scatola nera ha tutti i
# buffer (anche le app): non si include.
SN=/dev/chuwi-nera/log
if [ -d "$SN" ]; then
    mkdir -p "$D/registri/scatola-nera"
    cur=$(cat /dev/chuwi-nera/contatore 2>/dev/null)
    n=0
    for av in $(ls -d "$SN"/avvio-* 2>/dev/null | sort -r); do
        [ "${av##*/avvio-}" != "" ] || continue
        case "${av##*/}" in avvio-"$cur"-*) continue ;; esac
        n=$((n + 1))
        [ $n -le 2 ] || break
        nome=${av##*/}
        {
            for k in "$av"/kmsg-*.log; do [ -f "$k" ] && cat "$k"; done
        } | sanea | tail -c 3000000 | gzip -c >"$D/registri/scatola-nera/$nome-kmsg.txt.gz" 2>/dev/null
        [ -f "$av"/nera-001.txt ] && sanea <"$av"/nera-001.txt | tail -n 200 >"$D/registri/scatola-nera/$nome-eventi.txt"
    done
    echo "avvii precedenti inclusi: $n (solo kmsg, senza logcat)" >"$D/registri/scatola-nera/LEGGIMI.txt"
else
    echo "(la scatola nera non e' montata su questo dispositivo)" >"$D/registri/scatola-nera.txt"
fi

# =====================================================================================================================
# RAPPORTO.txt e riepilogo
# =====================================================================================================================
DATA_FILE=$(date '+%Y%m%d-%H%M%S')
echo "RAPPORTO-$DMI_MODELLO-$DATA_FILE" >"$R/nome-base.txt"
cp "$RIEP" "$R/riepilogo.txt"
etichetta() {
    case "$1" in
        funziona) echo "FUNZIONA          " ;;
        errori) echo "DRIVER CON ERRORI " ;;
        nessun-driver) echo "NESSUN DRIVER     " ;;
        non-trovato) echo "NON TROVATO       " ;;
        *) echo "$1" ;;
    esac
}
{
    echo "RAPPORTO DI DIAGNOSTICA - CHUWI-ANDROID"
    echo "Data: $(date '+%F %T %Z')"
    echo "Dispositivo: $DMI_DESC (BIOS $(leggi /sys/class/dmi/id/bios_version), $(leggi /sys/class/dmi/id/bios_date))"
    echo "Immagine: $(getprop ro.build.display.id) / $(getprop ro.build.fingerprint)"
    echo "Kernel: $(cut -d' ' -f1-3 /proc/version)"
    echo
    echo "== Riepilogo per componente =="
    echo "(l'esito e' automatico e puo' sbagliare: i dati veri sono nei file di dati/)"
    echo
    for e in funziona errori nessun-driver non-trovato; do
        grep -q "^[^|]*|[^|]*|$e|" "$RIEP" || continue
        while IFS='|' read -r k t es mo; do
            [ "$es" = "$e" ] || continue
            echo "[$(etichetta "$es")] $t: $mo"
        done <"$RIEP"
    done
    echo
    echo "== Contenuto di questo rapporto =="
    echo "RAPPORTO.txt        questo riepilogo"
    echo "riepilogo.txt       lo stesso riepilogo in forma di tabella (componente|titolo|esito|motivo)"
    echo "dati/sistema.txt    versione dell'immagine, kernel, riga di comando, SELinux"
    echo "dati/dmi.txt        produttore, modello, BIOS (senza numeri di serie)"
    echo "dati/cpu-memoria.txt, pci.txt, usb.txt, acpi.txt, i2c-hid.txt   processore, memoria e dispositivi con il driver agganciato o assente"
    echo "dati/moduli.txt     moduli caricati e moduli disponibili che combaciano con dispositivi senza driver"
    echo "dati/kmsg-errori.txt   firmware non trovati ed errori dei driver"
    echo "dati/schermo-grafica.txt, ingressi.txt, audio.txt, sensori.txt, rotazione.txt, fotocamere.txt, wifi.txt, bluetooth.txt, batteria.txt, energia.txt, partizioni.txt"
    echo "dati/registri/      dmesg e logcat (solo buffer di sistema e di crash) dell'avvio corrente; avvii precedenti della scatola nera (solo kmsg)"
    echo
    echo "== Riservatezza =="
    echo "Non contiene: numeri di serie (DMI, USB, dischi), nomi delle reti Wi-Fi, indirizzi MAC completi (restano le"
    echo "prime tre cifre del costruttore), dati delle app. I registri di sistema sono filtrati."
} >"$R/RAPPORTO.txt"

# filtro finale su ogni file di testo del rapporto
for f in "$R/RAPPORTO.txt" "$R/riepilogo.txt" "$R/nome-base.txt" "$D"/*.txt "$D"/registri/*.txt "$D"/registri/scatola-nera/*.txt; do
    [ -f "$f" ] || continue
    sanea <"$f" >"$f.n" 2>/dev/null && mv "$f.n" "$f"
done
# lo script e i suoi appoggi non fanno parte del rapporto
mv "$W/errori-script.txt" "$D/errori-del-raccoglitore.txt" 2>/dev/null
sanea <"$D/errori-del-raccoglitore.txt" >"$D/errori-del-raccoglitore.txt.n" 2>/dev/null && mv "$D/errori-del-raccoglitore.txt.n" "$D/errori-del-raccoglitore.txt"
rm -rf "$W"

dai_all_app "$R"
sync
scrivi_esito "$STATO" "FINITO $ID"
dai_all_app "$STATO"
log "raccogli: finito (richiesta $ID)"
exit 0
