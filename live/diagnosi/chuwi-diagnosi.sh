#!/system/bin/sh
# CHUWI-ANDROID - canale di diagnosi (binario 2-C, fase 2.2). Gira sul tablet (vendor, servizio
# chuwi_diag di init.diagnosi.rc) e fa partire, SOLO se la riga di comando del kernel contiene
# chuwi.diagnosi=1, la raccolta dei registri di un avvio, anche se non arriva alla home:
#   kmsg.log     /dev/kmsg (log del kernel, di init, avvisi SELinux), dal primo messaggio
#   logcat.log   logcat di tutti i buffer, non appena logd c'e'
#   stato.log    istantanea periodica (proprieta' di avvio, servizi di init, montaggi, rete)
#   diag.log     gli eventi di questo script
#   pstore.txt   registri lasciati dall'avvio precedente in /sys/fs/pstore (se ci sono)
# Tutto va prima in RAM (/dev/chuwi-diag), poi per due strade indipendenti:
#   1. rete: il tablet apre da solo il collegamento verso il ricevitore sul server
#      (live/diagnosi/ricevitore-diagnosi.sh). L'interfaccia e' scelta per tipo (scheda di rete
#      USB, per esempio il telefono in tethering USB; poi qualunque ethernet), l'indirizzo arriva
#      dal DHCP: nessun nome di interfaccia o indirizzo del tablet scritto qui. Il protocollo
#      (blocchi con offset, risposta OK) e' descritto in ricevitore.py.
#   2. riserva: copia su una partizione della chiavetta, GPT "chuwi-log" (ext4, vedi
#      istruzioni-utente.md e il rapporto), montata da init (regola in init.diagnosi.rc).
# Se la rete non va, la riserva da sola basta; se manca anche la partizione, restano i registri in RAM.
# Parametri della riga di comando del kernel:
#   chuwi.diagnosi=1               accende tutto (senza, lo script esce subito e non fa nulla)
#   chuwi.diagnosi.server=IP:PORTA ricevitore (predefinito 192.168.0.2:8765); la porta PORTA
#                                  e' anche quella del ponte adb (stesso ricevitore)
# Chiamato da "toybox dhcp -s" con un nome d'evento come primo argomento: configura l'interfaccia.

SPOOL=/dev/chuwi-diag
RISERVA=$SPOOL/riserva
VENDOR_BIN=/vendor/bin/chuwi-diagnosi.sh
TABELLA=7777
PREF=50
ADB_LOCALE=127.0.0.1:5555

ev() { echo "$(date '+%F %T') [$(cut -d' ' -f1 /proc/uptime)] $*" >>$SPOOL/diag.log; }

# --- evento di dhcp (toybox dhcp -s): variabili interface, ip, subnet, router -------------------
if [ "$1" = bound ] || [ "$1" = renew ] || [ "$1" = deconfig ] || [ "$1" = nak ] || [ "$1" = leasefail ]; then
    read -r SERVER <$SPOOL/server 2>/dev/null
    SERVER_IP=${SERVER%:*}
    case "$1" in
        bound | renew)
            gw=${router%%[ ,]*}
            ip addr flush dev "$interface" 2>/dev/null
            ip addr add "$ip/${subnet:-255.255.255.0}" dev "$interface"
            ip link set "$interface" up
            ip rule del pref $PREF 2>/dev/null
            if [ -n "$gw" ]; then
                ip route replace "$gw/32" dev "$interface" scope link table $TABELLA
                ip route replace default via "$gw" dev "$interface" table $TABELLA
            else
                ip route replace "${ip%.*}.0/24" dev "$interface" table $TABELLA
            fi
            # Solo il traffico verso il ricevitore passa di qui; precede le regole di netd (pref 10000 e oltre).
            ip rule add pref $PREF to "$SERVER_IP/32" lookup $TABELLA
            ev "dhcp $1: $interface $ip/${subnet:-?} gw ${gw:-nessuno}"
            echo "$interface" >$SPOOL/rete.ok
            ;;
        *)
            rm -f $SPOOL/rete.ok
            ev "dhcp $1"
            ;;
    esac
    exit 0
fi

# --- partenza --------------------------------------------------------------------------------------
cmdline=" $(cat /proc/cmdline) "
case "$cmdline" in
    *" chuwi.diagnosi=1 "*) ;;
    *) exit 0 ;;
esac

[ -d $SPOOL ] || mkdir -m 0700 $SPOOL || exit 1
SERVER=192.168.0.2:8765
for w in $cmdline; do
    case "$w" in chuwi.diagnosi.server=*) SERVER=${w#*=} ;; esac
done
SERVER_IP=${SERVER%:*}
SERVER_PORTA=${SERVER##*:}
echo "$SERVER" >$SPOOL/server
read -r BOOTID </proc/sys/kernel/random/boot_id
BREVE=${BOOTID%%-*}
ev "diagnosi accesa, server $SERVER, boot $BOOTID"

# --- raccolta ----------------------------------------------------------------------------------------
# Un solo lettore per sorgente, tutti in RAM. kmsg parte per primo: il buffer del kernel viene letto dall'inizio.
(
    while :; do
        cat /dev/kmsg >>$SPOOL/kmsg.log 2>>$SPOOL/diag.log
        ev "lettura di /dev/kmsg finita, riprendo"
        sleep 1
    done
) &

(
    # logd parte dopo di noi: finche' non c'e' logcat esce subito e si riprova. Se logcat cade a meta'
    # si riparte da zero (qualche riga doppia, nessuna persa). Tetto di 64 MiB in RAM.
    while :; do
        logcat -b all -v threadtime >>$SPOOL/logcat.log 2>/dev/null
        dim=$(stat -c %s $SPOOL/logcat.log 2>/dev/null || echo 0)
        if [ "$dim" -gt 67108864 ]; then
            ev "logcat.log oltre 64 MiB: raccolta del logcat interrotta"
            exit 0
        fi
        sleep 2
    done
) &

(
    if [ -d /sys/fs/pstore ]; then
        for f in /sys/fs/pstore/*; do
            [ -f "$f" ] || continue
            echo "=== $f ===" >>$SPOOL/pstore.txt
            cat "$f" >>$SPOOL/pstore.txt 2>/dev/null
            echo >>$SPOOL/pstore.txt
        done
    fi
    while :; do
        {
            echo "=== $(date '+%F %T') uptime $(cut -d' ' -f1 /proc/uptime) ==="
            getprop 2>/dev/null | grep -E 'sys.boot|dev.bootcomplete|init.svc|ro.boot|vendor.chuwi|ro.build.fingerprint'
            echo "--- mount"
            cat /proc/mounts
            echo "--- rete"
            ip -o addr 2>/dev/null
            ip rule 2>/dev/null
            echo "--- partizioni"
            cat /proc/partitions 2>/dev/null
        } >>$SPOOL/stato.log 2>&1
        sleep 15
    done
) &

# --- riserva sulla chiavetta ---------------------------------------------------------------------------
(
    # SICUREZZA (la live non tocca il disco interno): la riserva si cerca SOLO sul disco della chiavetta,
    # cioe' quello che contiene la partizione con PARTUUID = androidboot.boot_part_uuid (la ESP), come
    # fa lo stadio zero. Una partizione "chuwi-log" di qualunque altro disco non si guarda e non si monta.
    bpu=
    for w in $cmdline; do
        case "$w" in
            androidboot.boot_part_uuid=*) bpu=${w#*=} ;;
            # solo per le prove in QEMU con -kernel, dove androidboot.boot_part_uuid farebbe ignorare boot_devices
            chuwi.diagnosi.boot_part_uuid=*) [ -n "$bpu" ] || bpu=${w#*=} ;;
        esac
    done
    if [ -z "$bpu" ]; then
        ev "riserva: manca androidboot.boot_part_uuid, nessuna riserva (resta la rete)"
        exit 0
    fi
    bpu=$(echo "$bpu" | tr 'A-Z' 'a-z')
    dev=
    tentativi=0
    # La chiavetta USB puo' comparire tardi: si riprova per circa 2 minuti, poi si rinuncia.
    while [ -z "$dev" ] && [ $tentativi -lt 40 ]; do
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
        if [ -n "$esp" ]; then
            # disco = componente prima di <partizione> nel collegamento simbolico di sysfs
            l=$(readlink "/sys/class/block/$esp")
            l=${l%/*}
            disco=${l##*/}
            if [ -n "$disco" ] && [ "$disco" != "$esp" ]; then
                for u in /sys/class/block/$disco/$disco*/uevent; do
                    if grep -qx 'PARTNAME=chuwi-log' "$u" 2>/dev/null; then
                        d=${u%/uevent}
                        dev=${d##*/}
                        break
                    fi
                done
            fi
            # la ESP c'e' ma il disco non ha chuwi-log: niente da aspettare
            if [ -z "$dev" ]; then
                ev "riserva: il disco di avvio ($disco) non ha la partizione chuwi-log: nessuna riserva (resta la rete)"
                exit 0
            fi
        fi
        [ -n "$dev" ] || { tentativi=$((tentativi + 1)); sleep 3; }
    done
    if [ -z "$dev" ]; then
        ev "riserva: disco di avvio (PARTUUID $bpu) non trovato: nessuna riserva (resta la rete)"
        exit 0
    fi
    ev "riserva: trovata la partizione chuwi-log ($dev) sul disco di avvio ($disco)"
    montata=0
    prove=0
    while [ $montata = 0 ]; do
        # Monta lo script stesso (non init: se la coda delle azioni di init e' bloccata, che e' proprio
        # il caso da diagnosticare, una regola di init non scatterebbe).
        mount -t ext4 -o nosuid,nodev,noexec,noatime,context=u:object_r:chuwi_diag_file:s0 "/dev/block/$dev" $RISERVA 2>>$SPOOL/diag.log
        if grep -q " $RISERVA " /proc/mounts; then
            montata=1
        else
            prove=$((prove + 1))
            ev "riserva: montaggio non riuscito (tentativo $prove)"
            [ $prove -lt 10 ] || exit 0
            sleep 10
        fi
    done
    dest=$RISERVA/$(date '+%Y%m%d-%H%M%S')-$BREVE
    mkdir -p "$dest" || {
        ev "riserva: impossibile creare $dest"
        exit 0
    }
    ev "riserva: montata, registri in $dest"
    # Copia per aggiunta: per ogni sorgente si ricorda quanti byte sono gia' copiati.
    while :; do
        for nome in kmsg.log logcat.log stato.log diag.log pstore.txt; do
            [ -f $SPOOL/$nome ] || continue
            off=0
            [ -f $SPOOL/riserva.$nome ] && read -r off <$SPOOL/riserva.$nome
            dim=$(stat -c %s $SPOOL/$nome)
            if [ "$dim" -gt "$off" ]; then
                tail -c +$((off + 1)) $SPOOL/$nome | head -c $((dim - off)) >>"$dest/$nome" && echo "$dim" >$SPOOL/riserva.$nome
            fi
        done
        sync
        sleep 3
    done
) &

# --- rete e invio ------------------------------------------------------------------------------------------
# Trova la scheda di rete: prima le USB (telefono in tethering, adattatori), dopo 60 s anche le altre
# ethernet. Esclusi: loopback, wireless, virtuali (senza "device"), tipo diverso da ethernet.
trova_interfaccia() {
    usb=
    altre=
    for d in /sys/class/net/*; do
        n=${d##*/}
        [ "$n" = lo ] && continue
        [ -e "$d/wireless" ] && continue
        [ -e "$d/phy80211" ] && continue
        [ -e "$d/device" ] || continue
        tipo=
        read -r tipo <"$d/type"
        [ "$tipo" = 1 ] || continue
        p=$(readlink -f "$d/device")
        case "$p" in
            */usb[0-9]*) usb="$usb $n" ;;
            *) altre="$altre $n" ;;
        esac
    done
    IF_USB=${usb# }
    IF_ALTRE=${altre# }
}

# Manda un blocco di un file (max 1 MiB) e aspetta la risposta del ricevitore.
invia_blocco() {
    nome=$1
    f=$SPOOL/$nome
    [ -f "$f" ] || return 0
    off=0
    [ -f $SPOOL/off.$nome ] && read -r off <$SPOOL/off.$nome
    dim=$(stat -c %s "$f")
    [ "$dim" -gt "$off" ] || return 0
    n=$((dim - off))
    [ $n -le 1048576 ] || n=1048576
    risp=$({
        echo "CHUWI-DIAG 1 $BREVE $nome $off $n"
        tail -c +$((off + 1)) "$f" | head -c $n
    } | nc -w 5 -q 5 "$SERVER_IP" "$SERVER_PORTA" 2>/dev/null)
    case "$risp" in
        "OK $((off + n))")
            echo $((off + n)) >$SPOOL/off.$nome
            INVIATI=1
            ;;
        RESEND\ [0-9]*) echo "${risp#RESEND }" >$SPOOL/off.$nome ;;
        *) return 1 ;;
    esac
    return 0
}

(
    inizio=$(cut -d. -f1 /proc/uptime)
    while :; do
        if [ ! -f $SPOOL/rete.ok ]; then
            trova_interfaccia
            ifc=${IF_USB%% *}
            if [ -n "$ifc" ]; then
                ev "rete: scheda USB $ifc, chiedo l'indirizzo (DHCP)"
                ip link set "$ifc" up
                toybox dhcp -i "$ifc" -q -n -t 4 -T 3 -A 5 -s $VENDOR_BIN >>$SPOOL/diag.log 2>&1
            else
                ora=$(cut -d. -f1 /proc/uptime)
                ifc=${IF_ALTRE%% *}
                # Un'ethernet non USB si usa solo se ha gia' un indirizzo (la configura qualcun altro).
                if [ -n "$ifc" ] && [ $((ora - inizio)) -gt 60 ] && ip -4 -o addr show dev "$ifc" 2>/dev/null | grep -q inet; then
                    ev "rete: nessuna scheda USB, uso $ifc (gia' configurata)"
                    echo "$ifc" >$SPOOL/rete.ok
                fi
            fi
            [ -f $SPOOL/rete.ok ] || {
                sleep 2
                continue
            }
        fi
        INVIATI=0
        falliti=0
        for nome in diag.log kmsg.log logcat.log stato.log pstore.txt; do
            # finche' resta qualcosa da mandare (al piu' 40 blocchi per giro) si insiste senza pause
            k=0
            while [ $k -lt 40 ]; do
                invia_blocco $nome || { falliti=1; break; }
                o=0
                read -r o <$SPOOL/off.$nome 2>/dev/null
                [ "${o:-0}" -lt "$(stat -c %s $SPOOL/$nome 2>/dev/null || echo 0)" ] || break
                k=$((k + 1))
            done
        done
        if [ $falliti = 1 ]; then
            ev "rete: invio fallito, ricontrollo il collegamento"
            rm -f $SPOOL/rete.ok
            sleep 3
        elif [ $INVIATI = 0 ]; then
            sleep 2
        else
            sleep 1
        fi
    done
) &

# --- ponte adb (facoltativo) ----------------------------------------------------------------------------------
# adbd del tablet e' dietro il NAT del telefono e dal server non si raggiunge: e' il tablet a collegarsi al
# ricevitore, che lo espone sul server (127.0.0.1:5586): "adb connect 127.0.0.1:5586". Serve adbd in rete
# (porta 5555, vedi init.chuwiandroid.rc); se non c'e', il ponte riprova ogni pochi secondi.
(
    [ -p $SPOOL/adbf ] || mkfifo $SPOOL/adbf
    while :; do
        if [ -f $SPOOL/rete.ok ]; then
            { echo "CHUWI-ADB 1 $BREVE"; cat $SPOOL/adbf; } | nc -w 5 "$SERVER_IP" "$SERVER_PORTA" 2>/dev/null |
                nc "${ADB_LOCALE%:*}" "${ADB_LOCALE#*:}" >$SPOOL/adbf 2>/dev/null
        fi
        sleep 3
    done
) &

wait
