#!/usr/bin/env bash
# Prepara una scheda PCI (con tutte le sue funzioni) per il passthrough in QEMU con VFIO.
# E' l'UNICA parte della prova con la scheda vera che richiede i privilegi di root: si lancia a
# mano con sudo, una volta prima delle prove e una volta (--ripristina) alla fine.
# Funziona anche per una grafica integrata (es. Intel) di un server il cui schermo non serve al sistema:
# vedere --consenti-vga-avvio.
# Generica: nessun BDF, identificativo o nome di scheda e' scritto qui. Ultima riga di un'azione
# riuscita: "SCHEDA VERA PREPARATA: ..." / "SCHEDA VERA RIPRISTINATA: ..."; in caso di rifiuto
# o errore: "SCHEDA VERA: NO (motivo)", codice d'uscita 1 (2 = uso errato).
set -Eeuo pipefail

PCI=/sys/bus/pci
STATO_DIR=/run/scheda-vera
LIMITI_DIR=/etc/security/limits.d
MEMLOCK_MB_PREDEFINITO=16384

usage() {
    cat <<'EOF'
uso: sudo bash scheda-vera-prepara.sh <BDF> [--utente U] [--memlock-mb N] [--consenti-vga-avvio]
     sudo bash scheda-vera-prepara.sh <BDF> --ripristina
     scheda-vera-prepara.sh <BDF> --prova     (non modifica nulla, non serve root)
     scheda-vera-prepara.sh [<BDF>] --stato   (non serve root)
     scheda-vera-prepara.sh --help

<BDF> e' l'indirizzo PCI di una funzione della scheda (es. 0000:03:00.0; il dominio si puo'
omettere). Cosa fa (prepara):
  1. trova da se' le altre funzioni dello stesso dispositivo (stesso dominio:bus:slot) e i gruppi
     IOMMU di tutte;
  2. rifiuta se: l'IOMMU non e' attivo; in un gruppo IOMMU c'e' un dispositivo estraneo (non una
     funzione della scheda e non un bridge); la scheda e' la VGA di avvio o pilota uno schermo del
     sistema (salvo --consenti-vga-avvio); un processo ha aperto i nodi /dev/vfio dei gruppi o una VM
     (qemu) la usa gia';
  3. carica vfio-pci se manca; con --consenti-vga-avvio stacca le console framebuffer (vtconsole)
     collegate; lega tutte le funzioni a vfio-pci: driver_override, scollegamento dal driver attuale,
     drivers_probe (lo stato di partenza si salva in /run/scheda-vera/<BDF>.stato);
  4. da' all'utente indicato l'accesso a /dev/vfio/<gruppo> di ogni gruppo;
  5. scrive /etc/security/limits.d/90-scheda-vera-<utente>.conf con il limite memlock (la radice
     del server e' in RAM, il file sparisce al riavvio). VFIO blocca in memoria tutta la RAM del
     guest: il limite deve essere almeno RAM del guest + circa 1 GiB. Vale per le NUOVE sessioni
     ssh dell'utente: riaprire la sessione prima di avviare QEMU.
--ripristina rimette tutto com'era (driver_override, driver originale, proprietario dei nodi,
file dei limiti, console framebuffer ricollegate); rifiuta se la scheda e' ancora in uso da una VM.

--consenti-vga-avvio: per un server senza schermo usato dal sistema (nessuno guarda la console locale),
la cui grafica integrata e' la VGA di avvio. Toglie i due rifiuti "e' la VGA di avvio" e "pilota uno
schermo del sistema", e prima dello scollegamento stacca le console framebuffer (vtconsole il cui nome
contiene "frame buffer", se collegate: bind=0), altrimenti fbcon tiene il driver grafico occupato.
Lo schermo fisico collegato alla scheda resta spento per tutta la durata della prova. Non si usa mai
su un server il cui schermo serve a chi lavora.

  --utente U         utente che usera' QEMU (predefinito: quello che ha invocato sudo)
  --memlock-mb N     limite memlock in MiB (predefinito 16384)
  --consenti-vga-avvio  consente di preparare la VGA di avvio / una scheda che pilota uno schermo, e
                     stacca le console framebuffer (vedere sopra); --ripristina le ricollega
  --prova            mostra funzioni, gruppi, controlli e azioni senza fare nulla
  --stato            stampa driver e gruppi delle funzioni (e lo stato salvato, se c'e')
  -h, --help         mostra questo aiuto
EOF
}

errore_uso() {
    echo "scheda-vera-prepara.sh: $1" >&2
    echo "provare: scheda-vera-prepara.sh --help" >&2
    exit 2
}

rifiuto() {
    echo "SCHEDA VERA: NO ($1)"
    exit 1
}

# --- Argomenti ---
BDF=""
AZIONE=prepara
UTENTE=""
MEMLOCK_MB=$MEMLOCK_MB_PREDEFINITO
PROVA=0
CONSENTI_VGA=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --ripristina) AZIONE=ripristina; shift ;;
        --stato) AZIONE=stato; shift ;;
        --prova) PROVA=1; shift ;;
        --consenti-vga-avvio) CONSENTI_VGA=1; shift ;;
        --utente) [ $# -ge 2 ] || errore_uso "manca il valore di --utente"; UTENTE=$2; shift 2 ;;
        --memlock-mb) [ $# -ge 2 ] || errore_uso "manca il valore di --memlock-mb"; MEMLOCK_MB=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$BDF" ] || errore_uso "troppi parametri"; BDF=$1; shift ;;
    esac
done
[[ "$MEMLOCK_MB" =~ ^[0-9]+$ ]] && [ "$MEMLOCK_MB" -ge 1024 ] || errore_uso "--memlock-mb non valido: $MEMLOCK_MB"

normalizza_bdf() {
    local b=${1,,}
    [[ "$b" =~ ^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$ ]] || b=0000:$b
    [[ "$b" =~ ^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$ ]] || return 1
    echo "$b"
}

if [ "$AZIONE" != stato ] || [ -n "$BDF" ]; then
    if [ -n "$BDF" ]; then
        BDF_NORM=$(normalizza_bdf "$BDF") || errore_uso "BDF non valido (atteso dddd:bb:ss.f): $BDF"
        BDF=$BDF_NORM
    fi
fi
[ "$AZIONE" = stato ] || [ -n "$BDF" ] || errore_uso "manca il BDF"

# --- Strumenti ---
dev_sys() { echo "$PCI/devices/$1"; }

driver_di() { # funzione -> nome del driver o "-"
    local l
    l=$(readlink "$(dev_sys "$1")/driver" 2>/dev/null || true)
    if [ -n "$l" ]; then basename "$l"; else echo "-"; fi
}

gruppo_di() { # funzione -> numero del gruppo IOMMU o "-"
    local l
    l=$(readlink "$(dev_sys "$1")/iommu_group" 2>/dev/null || true)
    if [ -n "$l" ]; then basename "$l"; else echo "-"; fi
}

funzioni_di() { # BDF -> tutte le funzioni dello stesso dispositivo, una per riga
    local base=${1%.*} d
    for d in "$PCI"/devices/"$base".*; do
        [ -e "$d" ] && basename "$d"
    done
}

e_bridge() { # funzione -> 0 se e' un bridge (PCI o host)
    local c
    c=$(cat "$(dev_sys "$1")/class" 2>/dev/null || echo 0)
    [[ "$c" == 0x0600* || "$c" == 0x0604* ]]
}

root() { [ "$(id -u)" -eq 0 ]; }

# Elenca i processi che hanno aperto un nodo /dev/vfio/<gruppo> (serve root per vedere tutti).
processi_su_gruppo() { # gruppo
    local f p
    for f in /proc/[0-9]*/fd/*; do
        [ "$(readlink "$f" 2>/dev/null || true)" = "/dev/vfio/$1" ] || continue
        p=${f#/proc/}
        p=${p%%/*}
        echo "$p $(tr '\0' ' ' </proc/"$p"/cmdline 2>/dev/null | cut -c1-80)"
    done
}

# Console framebuffer (vtconsole) collegate: il nome contiene "frame buffer" (le altre, "dummy device",
# non tengono occupato nessun driver grafico).
VTCON=/sys/class/vtconsole
vtcon_framebuffer_collegate() { # -> nomi (vtcon0, ...) delle console framebuffer con bind=1
    local v
    for v in "$VTCON"/vtcon*; do
        [ -e "$v/name" ] || continue
        grep -qi "frame buffer" "$v/name" 2>/dev/null || continue
        [ "$(cat "$v/bind" 2>/dev/null || echo 0)" = 1 ] && basename "$v"
    done
    return 0
}

file_stato() { echo "$STATO_DIR/$1.stato"; }

limiti_file() { echo "$LIMITI_DIR/90-scheda-vera-$1.conf"; }

# Esegue (o, con --prova, solo mostra) un comando.
agisci() {
    if [ "$PROVA" -eq 1 ]; then
        echo "  [prova] $*"
    else
        "$@"
    fi
}

scrivi() { # file valore
    if [ "$PROVA" -eq 1 ]; then
        echo "  [prova] echo '$2' > $1"
    else
        printf '%s' "$2" >"$1"
    fi
}

# --- Stato ---
mostra_stato() {
    local b f
    if [ -z "$BDF" ]; then
        echo "Stati salvati in $STATO_DIR:"
        ls -1 "$STATO_DIR" 2>/dev/null || echo "  nessuno"
        return 0
    fi
    for f in $(funzioni_di "$BDF"); do
        echo "$f: driver $(driver_di "$f"), gruppo IOMMU $(gruppo_di "$f"), classe $(cat "$(dev_sys "$f")/class"), override '$(cat "$(dev_sys "$f")/driver_override" 2>/dev/null || true)'"
    done
    b=$(file_stato "$BDF")
    if [ -f "$b" ]; then
        echo "--- stato salvato ($b):"
        cat "$b"
    else
        echo "nessuno stato salvato per $BDF (la scheda non risulta preparata da questo script)"
    fi
    for f in "$VTCON"/vtcon*; do
        [ -e "$f/name" ] && echo "  $(basename "$f"): $(cat "$f/name"), bind $(cat "$f/bind" 2>/dev/null)"
    done
    ls -l /dev/vfio 2>/dev/null | sed 's/^/  /' || true
}

# --- Preparazione ---
controlli() {
    local f g d foreign=() usati
    [ -d "$(dev_sys "$BDF")" ] || rifiuto "dispositivo $BDF inesistente"
    [ -d /sys/kernel/iommu_groups ] && [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ] ||
        rifiuto "IOMMU non attivo (nessun gruppo in /sys/kernel/iommu_groups)"
    FUNZIONI=$(funzioni_di "$BDF")
    GRUPPI=""
    for f in $FUNZIONI; do
        g=$(gruppo_di "$f")
        [ "$g" != "-" ] || rifiuto "la funzione $f non ha un gruppo IOMMU"
        case " $GRUPPI " in *" $g "*) ;; *) GRUPPI="$GRUPPI $g" ;; esac
    done
    GRUPPI=${GRUPPI# }
    # dispositivi estranei nei gruppi
    for g in $GRUPPI; do
        for d in /sys/kernel/iommu_groups/"$g"/devices/*; do
            d=$(basename "$d")
            case "$FUNZIONI" in *"$d"*) continue ;; esac
            e_bridge "$d" && continue
            foreign+=("$d (gruppo $g, driver $(driver_di "$d"))")
        done
    done
    [ "${#foreign[@]}" -eq 0 ] || rifiuto "nei gruppi IOMMU ci sono dispositivi estranei alla scheda: ${foreign[*]}"
    # la scheda e' in uso dal sistema?
    for f in $FUNZIONI; do
        if [ "$(cat "$(dev_sys "$f")/boot_vga" 2>/dev/null || echo 0)" = 1 ] && [ "$(driver_di "$f")" != vfio-pci ]; then
            if [ "$CONSENTI_VGA" -eq 1 ]; then
                echo "  Attenzione: la funzione $f e' la VGA di avvio del sistema (consentito da --consenti-vga-avvio)"
            else
                rifiuto "la funzione $f e' la VGA di avvio del sistema (per un server senza schermo in uso: --consenti-vga-avvio)"
            fi
        fi
        for d in "$(dev_sys "$f")"/drm/card*/card*-*; do
            [ -e "$d/enabled" ] || continue
            [ "$(cat "$d/enabled")" != enabled ] && continue
            if [ "$CONSENTI_VGA" -eq 1 ]; then
                echo "  Attenzione: la funzione $f pilota uno schermo ($(basename "$d")), che si spegne (consentito da --consenti-vga-avvio)"
            else
                rifiuto "la funzione $f pilota uno schermo del sistema ($(basename "$d")); per un server senza schermo in uso: --consenti-vga-avvio"
            fi
        done
    done
    # gia' in uso da una VM?
    for g in $GRUPPI; do
        usati=$(processi_su_gruppo "$g")
        [ -z "$usati" ] || rifiuto "il gruppo $g e' in uso: $usati"
    done
    if pgrep -af 'qemu-system' | grep -E "host=($(echo "$FUNZIONI" | paste -sd'|'))" >/dev/null 2>&1; then
        rifiuto "una VM (qemu) usa gia' la scheda"
    fi
}

prepara() {
    local f g orig ovr nodo v
    [ "$PROVA" -eq 1 ] || root || rifiuto "servono i privilegi di root (sudo bash $0 $BDF)"
    if [ -z "$UTENTE" ]; then
        UTENTE=${SUDO_USER:-}
        [ -n "$UTENTE" ] || { [ "$PROVA" -eq 1 ] && UTENTE=$(id -un); }
        [ -n "$UTENTE" ] || rifiuto "utente non indicato: usare --utente o lanciare con sudo"
    fi
    id "$UTENTE" >/dev/null 2>&1 || rifiuto "utente inesistente: $UTENTE"
    controlli
    echo "Scheda $BDF: funzioni: $(echo "$FUNZIONI" | tr '\n' ' '); gruppi IOMMU: $GRUPPI; utente: $UTENTE"
    for f in $FUNZIONI; do
        echo "  $f: driver $(driver_di "$f"), gruppo $(gruppo_di "$f")"
    done
    if [ -f "$(file_stato "$BDF")" ] && [ "$PROVA" -eq 0 ]; then
        rifiuto "gia' preparata (stato in $(file_stato "$BDF")): usare prima --ripristina"
    fi

    # stato di partenza
    if [ "$PROVA" -eq 0 ]; then
        mkdir -p "$STATO_DIR"
        : >"$(file_stato "$BDF")"
        for f in $FUNZIONI; do
            ovr=$(cat "$(dev_sys "$f")/driver_override" 2>/dev/null || true)
            printf 'FUNZIONE %s %s %s\n' "$f" "$(driver_di "$f")" "${ovr:-(null)}" >>"$(file_stato "$BDF")"
        done
        for g in $GRUPPI; do
            nodo=/dev/vfio/$g
            if [ -e "$nodo" ]; then
                printf 'NODO %s %s %s\n' "$g" "$(stat -c %U:%G "$nodo")" "$(stat -c %a "$nodo")" >>"$(file_stato "$BDF")"
            fi
        done
        printf 'UTENTE %s\nLIMITI %s\n' "$UTENTE" "$(limiti_file "$UTENTE")" >>"$(file_stato "$BDF")"
    fi

    [ -d /sys/module/vfio_pci ] || agisci modprobe vfio-pci
    # console framebuffer: con --consenti-vga-avvio si staccano prima di togliere il driver grafico
    # (stato salvato per --ripristina) ma solo se la scheda e' ancora legata a un driver diverso da vfio-pci
    if [ "$CONSENTI_VGA" -eq 1 ]; then
        for f in $FUNZIONI; do
            [ "$(driver_di "$f")" != "-" ] && [ "$(driver_di "$f")" != vfio-pci ] && { DA_SCOLLEGARE=1; break; }
        done
        if [ "${DA_SCOLLEGARE:-0}" -eq 1 ]; then
            for v in $(vtcon_framebuffer_collegate); do
                [ "$PROVA" -eq 1 ] || printf 'VTCON %s\n' "$v" >>"$(file_stato "$BDF")"
                scrivi "$VTCON/$v/bind" 0
            done
        fi
    fi
    for f in $FUNZIONI; do
        orig=$(driver_di "$f")
        scrivi "$(dev_sys "$f")/driver_override" vfio-pci
        if [ "$orig" != "-" ] && [ "$orig" != vfio-pci ]; then
            scrivi "$(dev_sys "$f")/driver/unbind" "$f"
        fi
        if [ "$orig" != vfio-pci ]; then
            scrivi "$PCI/drivers_probe" "$f"
        fi
    done
    if [ "$PROVA" -eq 0 ]; then
        for f in $FUNZIONI; do
            [ "$(driver_di "$f")" = vfio-pci ] || {
                echo "SCHEDA VERA: NO (la funzione $f non e' passata a vfio-pci: driver $(driver_di "$f")); ripristino"
                ripristina_interno "$FUNZIONI" || true
                rm -f "$(file_stato "$BDF")"
                exit 1
            }
        done
    fi

    for g in $GRUPPI; do
        nodo=/dev/vfio/$g
        if [ "$PROVA" -eq 0 ]; then
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                [ -e "$nodo" ] && break
                sleep 0.5
            done
            [ -e "$nodo" ] || rifiuto "il nodo $nodo non e' comparso dopo il legame a vfio-pci"
        fi
        agisci chown "$UTENTE" "$nodo"
        agisci chmod 660 "$nodo"
    done
    if [ "$PROVA" -eq 1 ]; then
        echo "  [prova] scrivere $(limiti_file "$UTENTE") con memlock $((MEMLOCK_MB * 1024)) KiB"
    else
        mkdir -p "$LIMITI_DIR"
        printf '# Creato da scheda-vera-prepara.sh (VFIO blocca in memoria la RAM del guest)\n%s soft memlock %s\n%s hard memlock %s\n' \
            "$UTENTE" $((MEMLOCK_MB * 1024)) "$UTENTE" $((MEMLOCK_MB * 1024)) >"$(limiti_file "$UTENTE")"
    fi
    if [ "$PROVA" -eq 1 ]; then
        echo "PROVA: nulla e' stato modificato (controlli superati per $BDF)"
    else
        echo "SCHEDA VERA PREPARATA: $BDF (funzioni: $(echo "$FUNZIONI" | tr '\n' ' ')gruppi: $GRUPPI); aprire una NUOVA sessione ssh per il limite memlock"
    fi
}

# Rimette a posto le funzioni elencate (usata da --ripristina e dal rollback).
ripristina_interno() { # elenco funzioni
    local f ovr drv st v
    st=$(file_stato "$BDF")
    for f in $1; do
        ovr="(null)"
        if [ -f "$st" ]; then
            ovr=$(awk -v f="$f" '$1 == "FUNZIONE" && $2 == f {print $4}' "$st")
            [ -n "$ovr" ] || ovr="(null)"
        fi
        drv=$(driver_di "$f")
        if [ "$drv" != "-" ] && [ "$drv" = vfio-pci ]; then
            printf '%s' "$f" >"$(dev_sys "$f")/driver/unbind"
        fi
        # "(null)" = nessun override: si svuota il file (scrivere una riga vuota lo azzera)
        if [ "$ovr" = "(null)" ]; then printf '\n' >"$(dev_sys "$f")/driver_override"; else printf '%s' "$ovr" >"$(dev_sys "$f")/driver_override"; fi
        printf '%s' "$f" >"$PCI/drivers_probe" || true
    done
    # console framebuffer staccate da --consenti-vga-avvio: si ricollegano dopo il driver grafico
    if [ -f "$st" ]; then
        for v in $(awk '$1 == "VTCON" {print $2}' "$st"); do
            [ -e "$VTCON/$v/bind" ] && { printf '1' >"$VTCON/$v/bind" || echo "Attenzione: $v non si e' ricollegata"; }
        done
    fi
    return 0
}

ripristina() {
    local g f u st usati nodo
    root || rifiuto "servono i privilegi di root (sudo bash $0 $BDF --ripristina)"
    [ -d "$(dev_sys "$BDF")" ] || rifiuto "dispositivo $BDF inesistente"
    st=$(file_stato "$BDF")
    FUNZIONI=$(funzioni_di "$BDF")
    GRUPPI=""
    for f in $FUNZIONI; do
        g=$(gruppo_di "$f")
        [ "$g" = "-" ] || case " $GRUPPI " in *" $g "*) ;; *) GRUPPI="$GRUPPI $g" ;; esac
    done
    GRUPPI=${GRUPPI# }
    for g in $GRUPPI; do
        usati=$(processi_su_gruppo "$g")
        [ -z "$usati" ] || rifiuto "il gruppo $g e' ancora in uso (spegnere la VM): $usati"
    done
    if pgrep -af 'qemu-system' | grep -E "host=($(echo "$FUNZIONI" | paste -sd'|'))" >/dev/null 2>&1; then
        rifiuto "una VM (qemu) usa ancora la scheda"
    fi
    [ -f "$st" ] || echo "Attenzione: nessuno stato salvato per $BDF; si toglie l'override e si ripristina il driver predefinito"
    ripristina_interno "$FUNZIONI"
    for g in $GRUPPI; do
        nodo=/dev/vfio/$g
        [ -e "$nodo" ] && chown root:root "$nodo" 2>/dev/null && chmod 600 "$nodo" 2>/dev/null || true
    done
    u=""
    [ -f "$st" ] && u=$(awk '$1 == "UTENTE" {print $2}' "$st")
    [ -n "$u" ] && rm -f "$(limiti_file "$u")"
    rm -f "$st"
    for f in $FUNZIONI; do
        echo "  $f: driver $(driver_di "$f")"
    done
    echo "SCHEDA VERA RIPRISTINATA: $BDF"
}

case $AZIONE in
    stato) mostra_stato ;;
    prepara) prepara ;;
    ripristina) ripristina ;;
esac
