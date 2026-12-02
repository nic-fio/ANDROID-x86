#!/system/bin/sh
# Controllo da eseguire DENTRO Android (live): nessuna partizione di un disco interno deve essere
# montata (ne' usata come swap). Si lancia via adb: lo fa disco-intatto.sh, che copia questo file
# in /data/local/tmp. Non modifica nulla: legge solo /sys, /proc e /dev.
#
# "Disco interno" = disco a blocchi che non e' il disco di avvio (quello che ospita le partizioni
# "super"/"userdata"/"esp" della live, trovate da /dev/block/by-name), non e' rimovibile
# (/sys/block/<d>/removable = 0) e non e' collegato via USB. Nessun nome di dispositivo e'
# scritto a mano: vale per NVMe, eMMC, SATA di qualunque macchina.
# Con l'argomento "elenca" stampa solo "PARTIZIONE <nome>" per ogni partizione di un disco interno.
#
# Ultima riga: "GUEST: NESSUN MONTAGGIO" | "GUEST: MONTAGGI TROVATI" | "GUEST: NESSUN DISCO INTERNO"
# (uscita 0, 1, 3).

# 1. disco di avvio, dalle partizioni della live
avvio=""
for n in super userdata esp metadata; do
    l=/dev/block/by-name/$n
    [ -e "$l" ] || continue
    r=$(readlink -f "$l")
    nome=${r##*/}
    p=$(readlink -f "/sys/class/block/$nome" 2>/dev/null)
    [ -n "$p" ] || continue
    d=${p%/*}
    d=${d##*/}
    [ "$d" = block ] && d=$nome
    avvio=$d
    break
done
[ "$1" = elenca ] || echo "Disco di avvio (live): ${avvio:-sconosciuto}"

# 2. dischi interni e numeri major:minor di dischi e partizioni
interni=""
devs="" # elenco " major:minor=nome" (vuoto se dev non e' leggibile: serve root, vedere sotto)
nomi="" # nomi di dischi e partizioni interni, per confronto con la sorgente dei montaggi
for s in /sys/block/*; do
    n=${s##*/}
    case "$n" in
        loop* | ram* | zram* | dm-* | md* | sr* | fd* | nbd* | mtdblock*) continue ;;
    esac
    [ "$n" = "$avvio" ] && continue
    rim=$(cat "$s/removable" 2>/dev/null)
    perc=$(readlink -f "$s")
    case "$perc" in
        */usb*)
            [ "$1" = elenca ] || echo "Disco $n: esterno (USB), ignorato"
            continue
            ;;
    esac
    if [ -z "$rim" ]; then
        # SELinux nega all'utente shell la lettura di removable: si conta come interno (lato sicuro)
        [ "$1" = elenca ] || echo "Disco $n: removable non leggibile, considerato interno"
        rim=0
    fi
    if [ "$rim" != 0 ]; then
        [ "$1" = elenca ] || echo "Disco $n: rimovibile, ignorato"
        continue
    fi
    [ "$1" = elenca ] || echo "Disco $n: INTERNO"
    interni="$interni $n"
    nomi="$nomi $n"
    devs="$devs $(cat "$s/dev" 2>/dev/null)=$n"
    for p in "$s/$n"*; do
        [ -f "$p/dev" ] || continue
        pn=${p##*/}
        nomi="$nomi $pn"
        devs="$devs $(cat "$p/dev")=$pn"
        [ "$1" = elenca ] && echo "PARTIZIONE $pn"
    done
done
[ "$1" = elenca ] && exit 0

# major:minor di un disco si legge solo da root (SELinux); da utente shell si confronta anche il
# nome della sorgente del montaggio. Disco-intatto.sh lancia il controllo con su quando c'e'.
[ "$(id -u)" = 0 ] || [ "$1" = elenca ] || echo "Attenzione: non sono root, confronto solo per nome di dispositivo"

# 3. mappe device-mapper impilate su un disco interno: contano come il disco
for dm in /sys/block/dm-*; do
    [ -d "$dm/slaves" ] || continue
    for sl in "$dm/slaves/"*; do
        sn=${sl##*/}
        for e in $devs; do
            if [ "${e#*=}" = "$sn" ]; then
                devs="$devs $(cat "$dm/dev")=${dm##*/}(su $sn)"
                break
            fi
        done
    done
done

if [ -z "$interni" ]; then
    echo "Nessun disco interno riconosciuto."
    echo "GUEST: NESSUN DISCO INTERNO"
    exit 3
fi

# 4. montaggi e swap che toccano quei dischi
trovati=0
while read -r id par mm radice punto resto; do
    src=${resto#* - }
    src=${src#* }
    src=${src%% *}
    sn=${src##*/}
    for e in $devs; do
        if [ "${e%%=*}" = "$mm" ] && [ "${e%%=*}" != "=" ]; then
            echo "MONTATO: ${e#*=} su $punto"
            trovati=1
        fi
    done
    for nm in $nomi; do
        if [ "$sn" = "$nm" ]; then
            echo "MONTATO: $nm su $punto (per nome)"
            trovati=1
        fi
    done
done </proc/self/mountinfo
if [ -r /proc/swaps ]; then
    while read -r file resto; do
        [ "$file" = Filename ] && continue
        r=$(readlink -f "$file" 2>/dev/null)
        for nm in $nomi; do
            [ "${r##*/}" = "$nm" ] && { echo "SWAP: $nm"; trovati=1; }
        done
    done </proc/swaps
fi

if [ "$trovati" = 0 ]; then
    echo "GUEST: NESSUN MONTAGGIO"
    exit 0
fi
echo "GUEST: MONTAGGI TROVATI"
exit 1
