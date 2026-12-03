#!/system/bin/sh
# CHUWI-ANDROID - canale di diagnosi (binario 2-C, fase 2.2). Gira sul tablet (vendor, servizio
# chuwi_diag di init.diagnosi.rc) e fa partire, SOLO se la riga di comando del kernel contiene
# chuwi.diagnosi=1, la raccolta dei registri di un avvio, anche se non arriva alla home:
#   kmsg.log     /dev/kmsg (log del kernel, di init, avvisi SELinux), dal primo messaggio
#   logcat.log   logcat di tutti i buffer, non appena logd c'e'
#   stato.log    istantanea periodica (proprieta' di avvio, servizi di init, montaggi, rete)
#   diag.log     gli eventi di questo script: ogni passo lascia una riga (wake lock, USB e interfacce visti
#                all'avvio, attesa della scheda di rete USB, interfaccia scelta, DHCP, tentativi verso il
#                server con il motivo dell'errore, riserva), cosi' si capisce dove si e' fermato
#   pstore.txt   registri lasciati dall'avvio precedente in /sys/fs/pstore (se ci sono)
# Tutto va prima in RAM (/dev/chuwi-diag), poi per due strade indipendenti:
#   1. rete: il tablet apre da solo il collegamento verso il ricevitore sul server
#      (live/diagnosi/ricevitore-diagnosi.sh). L'interfaccia e' scelta per tipo (scheda di rete
#      USB, per esempio il telefono in tethering USB; poi qualunque ethernet), l'indirizzo arriva
#      dal DHCP: nessun nome di interfaccia o indirizzo del tablet scritto qui. Il protocollo
#      (blocchi con offset, risposta OK) e' descritto in ricevitore.py.
#   2. riserva: copia su una partizione della chiavetta, GPT "chuwi-log" (ext4, vedi
#      istruzioni-utente.md e il rapporto), montata da init (regola in init.diagnosi.rc).
# Il tablet non va in sospensione finche' la diagnosi e' accesa (wake lock del kernel).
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
# Una riga di diag.log per ogni riga letta da stdin, con un prefisso ($1).
ev_righe() {
    while IFS= read -r ev_l; do ev "$1$ev_l"; done
}

# --- fotografie per capire dove si ferma la rete (diag.log e stato.log) -----------------------------------
# Dispositivi USB visti dal kernel (sysfs, niente lsusb): "usb <porta> <vendor>:<prodotto> <costruttore>
# <prodotto> interfacce(classe/sottoclasse/protocollo:driver)". Un telefono collegato compare qui anche con
# il tethering spento (di solito come MTP: classe ff o 06); col tethering acceso ha un'interfaccia di classe
# e0 (RNDIS), 02 (CDC: NCM/ECM) o ff e un driver (rndis_host, cdc_ncm, cdc_ether); "nessun-driver" vuol
# dire che il modulo non c'e' o non e' stato caricato. I numeri sono in esadecimale, come in sysfs.
elenca_usb() {
    u_radici=0
    for u_d in /sys/bus/usb/devices/*; do
        [ -e "$u_d/idVendor" ] || continue
        u_n=${u_d##*/}
        case "$u_n" in
            *:*) continue ;;
            usb*) u_radici=$((u_radici + 1)); continue ;;
        esac
        u_v= u_p= u_m= u_pr=
        read -r u_v <"$u_d/idVendor" 2>/dev/null
        read -r u_p <"$u_d/idProduct" 2>/dev/null
        read -r u_m <"$u_d/manufacturer" 2>/dev/null
        read -r u_pr <"$u_d/product" 2>/dev/null
        u_lista=
        for u_i in "$u_d":*; do
            [ -e "$u_i/bInterfaceClass" ] || continue
            u_c= u_s= u_pp= u_drv=
            read -r u_c <"$u_i/bInterfaceClass" 2>/dev/null
            read -r u_s <"$u_i/bInterfaceSubClass" 2>/dev/null
            read -r u_pp <"$u_i/bInterfaceProtocol" 2>/dev/null
            if [ -e "$u_i/driver" ]; then
                u_drv=$(readlink "$u_i/driver")
                u_drv=${u_drv##*/}
            fi
            u_lista="$u_lista $u_c/$u_s/$u_pp:${u_drv:-nessun-driver}"
        done
        echo "usb $u_n $u_v:$u_p \"$u_m\" \"$u_pr\" interfacce$u_lista"
    done
    echo "usb: controller radice $u_radici"
} 2>/dev/null
# Interfacce di rete del kernel con un dispositivo vero dietro (niente lo, dummy, tunnel...):
# "rete <nome> tipo=<1 = ethernet> stato=<operstate> driver=<driver> ip=<indirizzo>".
elenca_rete() {
    for r_d in /sys/class/net/*; do
        [ -e "$r_d/device" ] || continue
        r_n=${r_d##*/}
        r_t= r_o= r_drv= r_ip=
        read -r r_t <"$r_d/type" 2>/dev/null
        read -r r_o <"$r_d/operstate" 2>/dev/null
        if [ -e "$r_d/device/driver" ]; then
            r_drv=$(readlink "$r_d/device/driver")
            r_drv=${r_drv##*/}
        fi
        r_ip=$(ip -4 -o addr show dev "$r_n" 2>/dev/null | sed -n 's/.* inet \([^ ]*\).*/\1/p' | head -n 1)
        echo "rete $r_n tipo=${r_t:-?} stato=${r_o:-?} driver=${r_drv:--} ip=${r_ip:--}"
    done
} 2>/dev/null
# Moduli del kernel per le schede di rete USB: "caricato" (anche se integrato nel kernel), "presente" (il .ko
# c'e' ma non e' stato caricato: nessun dispositivo li ha chiesti), "assente".
elenca_moduli_rete() {
    m_out=
    for m_m in usbnet rndis_host cdc_ether cdc_ncm; do
        if [ -d /sys/module/$m_m ]; then
            m_s=caricato
        elif [ -e /vendor/lib/modules/$m_m.ko ] || [ -e /vendor_dlkm/lib/modules/$m_m.ko ] || [ -e /system/lib/modules/$m_m.ko ]; then
            m_s=presente
        else
            m_s=assente
        fi
        m_out="$m_out $m_m=$m_s"
    done
    echo "moduli rete USB:$m_out"
} 2>/dev/null
# Porte USB-C: se il kernel non le descrive (nessun controller Type-C) la classe non esiste.
elenca_typec() {
    t_l=$(ls /sys/class/typec 2>/dev/null | tr '\n' ' ')
    t_r=$(ls /sys/class/usb_role 2>/dev/null | tr '\n' ' ')
    echo "typec: ${t_l:-nessuna porta descritta dal kernel} / ruoli usb: ${t_r:-nessuno}"
} 2>/dev/null

# --- evento di dhcp (toybox dhcp -s): variabili interface, ip, subnet, router -------------------
if [ "$1" = bound ] || [ "$1" = renew ] || [ "$1" = deconfig ] || [ "$1" = nak ] || [ "$1" = leasefail ]; then
    read -r SERVER <$SPOOL/server 2>/dev/null
    SERVER_IP=${SERVER%:*}
    case "$1" in
        bound | renew)
            gw=${router%%[ ,]*}
            ip addr flush dev "$interface" 2>/dev/null
            ip addr add "$ip/${subnet:-255.255.255.0}" dev "$interface" 2>>$SPOOL/diag.log || ev "dhcp: ip addr add $ip/${subnet:-?} su $interface fallito"
            ip link set "$interface" up 2>>$SPOOL/diag.log || ev "dhcp: ip link set $interface up fallito"
            ip rule del pref $PREF 2>/dev/null
            if [ -n "$gw" ]; then
                ip route replace "$gw/32" dev "$interface" scope link table $TABELLA 2>>$SPOOL/diag.log || ev "dhcp: rotta verso il gateway $gw fallita"
                ip route replace default via "$gw" dev "$interface" table $TABELLA 2>>$SPOOL/diag.log || ev "dhcp: rotta predefinita via $gw fallita"
            else
                ip route replace "${ip%.*}.0/24" dev "$interface" table $TABELLA 2>>$SPOOL/diag.log || ev "dhcp: rotta della sottorete fallita"
            fi
            # Solo il traffico verso il ricevitore passa di qui; precede le regole di netd (pref 10000 e oltre).
            ip rule add pref $PREF to "$SERVER_IP/32" lookup $TABELLA 2>>$SPOOL/diag.log || ev "dhcp: regola verso $SERVER_IP fallita"
            # Se il collegamento cade e si rifa' il DHCP di continuo, la riga si scrive solo quando qualcosa cambia.
            riga="dhcp $1: $interface $ip/${subnet:-?} gw ${gw:-nessuno}"
            ultima=
            [ -f $SPOOL/dhcp.ultima ] && read -r ultima <$SPOOL/dhcp.ultima
            if [ "$riga" != "$ultima" ]; then
                echo "$riga" >$SPOOL/dhcp.ultima
                ev "$riga"
            fi
            echo "$interface" >$SPOOL/rete.ok
            ;;
        *)
            rm -f $SPOOL/rete.ok
            # "deconfig" precede ogni DHCP: dopo il primo indirizzo ottenuto non si scrive piu'
            [ "$1" = deconfig ] && [ -f $SPOOL/dhcp.ultima ] || ev "dhcp $1"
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
ev "kernel: $(cut -d' ' -f1-3 /proc/version)"

# Niente sospensione finche' la diagnosi e' accesa: nella prima sessione sul tablet (2026-12-03) Android e'
# andato in sospensione (S3) dopo circa 100 s di schermo nero e tutto, rete e registri compresi, e' rimasto
# fermo per 6 minuti. Un wake lock del kernel fa fallire la scrittura in /sys/power/state di system_suspend.
if [ -w /sys/power/wake_lock ]; then
    if echo chuwi-diag >/sys/power/wake_lock 2>>$SPOOL/diag.log; then
        ev "wake lock chuwi-diag preso: il tablet non va in sospensione"
    else
        ev "wake lock: scrittura in /sys/power/wake_lock fallita, il tablet puo' andare in sospensione"
    fi
else
    ev "wake lock: /sys/power/wake_lock non disponibile, il tablet puo' andare in sospensione"
fi

# Com'e' la situazione USB e di rete alla partenza (kmsg.log perde i messaggi dei primi secondi: il buffer
# del kernel si riempie prima che si cominci a leggerlo).
elenca_usb | ev_righe "all'avvio: "
elenca_rete | ev_righe "all'avvio: "
elenca_moduli_rete | ev_righe "all'avvio: "
elenca_typec | ev_righe "all'avvio: "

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
    prec=$(cut -d. -f1 /proc/uptime)
    while :; do
        # sleep non conta il tempo di sospensione, /proc/uptime si': un salto grosso = il tablet dormiva
        # (o era bloccato), ed e' la prima cosa da sapere leggendo i registri.
        ora=$(cut -d. -f1 /proc/uptime)
        [ $((ora - prec)) -le 45 ] || ev "ATTENZIONE: $((ora - prec)) s dall'istantanea precedente (previsti 15): il tablet era in sospensione o bloccato"
        prec=$ora
        {
            echo "=== $(date '+%F %T') uptime $(cut -d' ' -f1 /proc/uptime) ==="
            getprop 2>/dev/null | grep -E 'sys.boot|dev.bootcomplete|init.svc|ro.boot|vendor.chuwi|ro.build.fingerprint'
            echo "--- mount"
            cat /proc/mounts
            echo "--- rete"
            ip -o addr 2>/dev/null
            ip rule 2>/dev/null
            ip route show table $TABELLA 2>/dev/null
            elenca_rete
            echo "--- usb"
            elenca_usb
            elenca_moduli_rete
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
    if [ ! -f $SPOOL/invio.tentato ]; then
        : >$SPOOL/invio.tentato
        ev "rete: primo tentativo di invio a $SERVER_IP:$SERVER_PORTA ($nome, $n byte)"
    fi
    risp=$({
        echo "CHUWI-DIAG 1 $BREVE $nome $off $n"
        tail -c +$((off + 1)) "$f" | head -c $n
    } | nc -w 5 -q 5 "$SERVER_IP" "$SERVER_PORTA" 2>$SPOOL/nc.err)
    rc=$?
    case "$risp" in
        "OK $((off + n))")
            echo $((off + n)) >$SPOOL/off.$nome
            INVIATI=1
            if [ ! -f $SPOOL/invio.ok ]; then
                : >$SPOOL/invio.ok
                ev "rete: il server ha accettato il primo blocco ($nome fino a $((off + n)))"
            fi
            ;;
        RESEND\ [0-9]*) echo "${risp#RESEND }" >$SPOOL/off.$nome ;;
        *)
            ERR_INVIO="nc codice $rc, risposta '$(echo "$risp" | head -c 60)', errore '$(head -c 100 $SPOOL/nc.err 2>/dev/null | tr '\n' ' ')'"
            return 1
            ;;
    esac
    return 0
}

# Scrive una riga al piu' ogni 30 s (per non riempire diag.log mentre si aspetta).
raro() { # $1 = nome del contatore, poi il messaggio
    raro_n=$1
    shift
    raro_ora=$(cut -d. -f1 /proc/uptime)
    eval "raro_prec=\${RARO_$raro_n:--100}"
    [ $((raro_ora - raro_prec)) -ge 30 ] || return 0
    eval "RARO_$raro_n=$raro_ora"
    ev "$@"
}

(
    inizio=$(cut -d. -f1 /proc/uptime)
    quadro_prec=
    err_prec=
    ifc_nota=
    altra_nota=
    nuova=0
    nfalliti=0
    ev "rete: cerco una scheda di rete USB (telefono in tethering o adattatore), poi dopo 60 s anche un'ethernet gia' configurata"
    while :; do
        if [ -f $SPOOL/rete.ok ]; then
            # In uso c'e' una scheda non USB (ethernet gia' configurata, scelta dopo 60 s) e nel frattempo e'
            # comparsa una scheda USB (telefono collegato o tethering acceso a sistema gia' avviato): si passa a quella.
            in_uso=
            read -r in_uso <$SPOOL/rete.ok
            trova_interfaccia
            case " $IF_USB " in
                *" ${in_uso:-nessuna} "*) ;;
                "  ") ;;
                *)
                    ev "rete: e' comparsa la scheda USB ${IF_USB%% *} mentre si usava ${in_uso:-?}: passo alla scheda USB"
                    rm -f $SPOOL/rete.ok
                    ;;
            esac
        fi
        if [ ! -f $SPOOL/rete.ok ]; then
            trova_interfaccia
            ifc=${IF_USB%% *}
            if [ -n "$ifc" ]; then
                drv=
                [ -e /sys/class/net/$ifc/device/driver ] && drv=$(readlink /sys/class/net/$ifc/device/driver)
                # Se l'invio cade il DHCP si rifa' di continuo: le righe si scrivono solo per una scheda nuova.
                if [ "$ifc" != "$ifc_nota" ]; then
                    ifc_nota=$ifc
                    nuova=1
                    ev "rete: scheda USB $ifc (driver ${drv##*/}), chiedo l'indirizzo (DHCP)"
                    dhcp_out=$SPOOL/diag.log
                else
                    nuova=0
                    dhcp_out=/dev/null
                fi
                ip link set "$ifc" up 2>>$SPOOL/diag.log || ev "rete: ip link set $ifc up fallito"
                toybox dhcp -i "$ifc" -q -n -t 4 -T 3 -A 5 -s $VENDOR_BIN >>$dhcp_out 2>&1
                rc=$?
                if [ -f $SPOOL/rete.ok ]; then
                    [ $nuova = 0 ] && [ $nfalliti != 0 ] || ev "rete: indirizzo ottenuto su $ifc (dhcp codice $rc)"
                    quadro_prec=
                else
                    raro dhcp "rete: nessun indirizzo da $ifc (dhcp codice $rc): il telefono ha il tethering USB acceso e il Wi-Fi collegato?"
                fi
            else
                ora=$(cut -d. -f1 /proc/uptime)
                ifc=${IF_ALTRE%% *}
                ifc_nota=
                # Un'ethernet non USB si usa solo se ha gia' un indirizzo (la configura qualcun altro).
                if [ -n "$ifc" ] && [ $((ora - inizio)) -gt 60 ] && ip -4 -o addr show dev "$ifc" 2>/dev/null | grep -q inet; then
                    [ "$ifc" = "$altra_nota" ] || ev "rete: nessuna scheda USB, uso $ifc (gia' configurata)"
                    altra_nota=$ifc
                    echo "$ifc" >$SPOOL/rete.ok
                else
                    # Si aspetta: si scrive cosa c'e' di USB e di rete ogni volta che cambia, e ogni 30 s che si e' ancora fermi.
                    quadro=$({
                        elenca_usb
                        elenca_rete
                    })
                    if [ "$quadro" != "$quadro_prec" ]; then
                        quadro_prec=$quadro
                        ev "rete: nessuna scheda di rete USB, vedo:"
                        echo "$quadro" | ev_righe "    "
                    else
                        raro attesa "rete: ancora nessuna scheda di rete USB ($((ora - inizio)) s dalla partenza della diagnosi)"
                    fi
                fi
            fi
            [ -f $SPOOL/rete.ok ] || {
                sleep 2
                continue
            }
        fi
        INVIATI=0
        falliti=0
        ERR_INVIO=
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
            [ $falliti = 0 ] || break
        done
        if [ $falliti = 1 ]; then
            nfalliti=$((nfalliti + 1))
            rete_ifc=
            [ -f $SPOOL/rete.ok ] && read -r rete_ifc <$SPOOL/rete.ok
            if [ "$ERR_INVIO" != "$err_prec" ]; then
                err_prec=$ERR_INVIO
                ev "rete: invio fallito su ${rete_ifc:-?} ($ERR_INVIO); rotta: $(ip route get "$SERVER_IP" 2>&1 | head -n 1)"
            else
                raro errore "rete: invio ancora fallito ($nfalliti volte di fila)"
            fi
            # Si rifa' subito il DHCP (e quindi indirizzo, rotta e regola): Android stesso gestisce le schede
            # ethernet/USB e puo' svuotare l'indirizzo e le rotte messe da noi (provato in QEMU: dopo il primo
            # blocco "Network is unreachable"); un DHCP in piu' costa un decimo di secondo.
            ev_ric="rete: ricontrollo il collegamento (interfaccia ${rete_ifc:-?} $([ -d "/sys/class/net/${rete_ifc:-nessuna}" ] && echo presente || echo sparita), $nfalliti insuccessi di fila)"
            raro ricontrollo "$ev_ric"
            rm -f $SPOOL/rete.ok
            sleep 3
        else
            if [ $nfalliti -gt 0 ]; then
                ev "rete: l'invio e' ripreso dopo $nfalliti insuccessi"
                nfalliti=0
                err_prec=
            fi
            if [ $INVIATI = 0 ]; then
                sleep 2
            else
                sleep 1
            fi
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
