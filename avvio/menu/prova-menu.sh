#!/usr/bin/env bash
# Prova in isolamento del binario 2-B (menu di avvio): costruisce con immagine-da-prodotti.sh --menu
# l'immagine disco UEFI dei prodotti di una build, la avvia in QEMU con OVMF, cattura la schermata
# del menu (screendump dal monitor di QEMU, in PNG) e sceglie in automatico ogni voce coi tasti
# (sendkey dal monitor); per ognuna aspetta l'avvio di Android e controlla via adb che
# /proc/cmdline contenga il parametro atteso (e nessuno di quelli delle altre voci).
# Prima prova: nessun tasto, il timeout deve far partire la voce predefinita.
# Da lanciare sul server come nicfio, senza root. Porta adb dell'host: 5582 (QEMU_PORTA_ADB).
# Ultima riga: "MENU: SI" oppure "MENU: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${CREA_IMMAGINE_LOG:-$LAVORO/log}
NOME=prova-menu
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
CARTELLA_PREDEFINITA=$LAVORO/lavoro/2-B
PORTA=${QEMU_PORTA_ADB:-5582}
OVMF_CODE_PREDEFINITO=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS_PREDEFINITO=/usr/share/OVMF/OVMF_VARS_4M.fd
SYSFS_CPU=${PROVA_SYSFS_PROVA:-/sys/devices}

usage() {
    cat <<'EOF'
uso: prova-menu.sh [--prodotti <cartella>] [--cartella <cartella di lavoro>] [--attesa SEC]
     prova-menu.sh --stato
     prova-menu.sh --help

Costruisce l'immagine con il menu (immagine-da-prodotti.sh --menu --console-seriale) e, per ogni
voce di voci.conf, avvia Android in QEMU/UEFI (disco NVMe, adb inoltrato sulla porta 5582):
  0. nessun tasto: dopo il timeout parte la voce predefinita                  (chuwi.live=auto)
  1. tasti: giu' x N, invio, per ognuna delle voci
Controlla in /proc/cmdline (via adb) il parametro della voce scelta e l'assenza di quelli delle
altre voci, e che i parametri comuni (androidboot.boot_part_uuid=...) ci siano ancora.
La schermata del menu (con la selezione spostata) si salva in <cartella>/menu.png.
  --prodotti DIR   prodotti della build, in sola lettura
                   (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --cartella DIR   cartella di lavoro (predefinito: /media/CHUWI-ANDROID/lavoro/2-B)
  --attesa SEC     tempo massimo per l'avvio di Android (predefinito: 240)
Registro: /media/CHUWI-ANDROID/log/prova-menu-<data>.log (e .seriale-N con la console di ogni giro)
Stato (una riga): /media/CHUWI-ANDROID/log/prova-menu.stato
EOF
}

errore_uso() {
    echo "prova-menu.sh: $1" >&2
    echo "provare: prova-menu.sh --help" >&2
    exit 2
}

prodotti=$PRODOTTI_PREDEFINITI
cartella=$CARTELLA_PREDEFINITA
attesa=240
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --prodotti | --cartella | --attesa)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --prodotti) prodotti=$2 ;;
                --cartella) cartella=$2 ;;
                --attesa) attesa=$2 ;;
            esac
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
[[ "$attesa" =~ ^[0-9]+$ ]] && [ "$attesa" -ge 30 ] || errore_uso "--attesa non valido: $attesa (minimo 30)"
[ -d "$LOG" ] || { echo "prova-menu.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

motivo="errore imprevisto"
finale=0
qpid=""
MON=""
spegni() { # spegne solo la QEMU di questo giro (mai quelle altrui)
    if [ -n "$qpid" ] && kill -0 "$qpid" 2>/dev/null; then
        kill "$qpid" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$qpid" 2>/dev/null || break; sleep 1; done
        kill -9 "$qpid" 2>/dev/null || true
    fi
    qpid=""
    if [ -n "${ADB:-}" ]; then timeout 10 "$ADB" disconnect "127.0.0.1:$PORTA" >/dev/null 2>&1 || true; fi
}
trap 'rc=$?
      spegni
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "MENU: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== prova-menu.sh: $(date '+%F %T') ==="

motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
motivo="cartella di lavoro non trovata: $cartella"
[ -d "$cartella" ] || exit 1
ovmf_code=${OVMF_CODE:-$OVMF_CODE_PREDEFINITO}
ovmf_vars=${OVMF_VARS:-$OVMF_VARS_PREDEFINITO}
motivo="firmware UEFI non trovato ($ovmf_code / $ovmf_vars): pacchetto Debian ovmf"
[ -r "$ovmf_code" ] && [ -r "$ovmf_vars" ] || exit 1
motivo="qemu-system-x86_64 non installato"
command -v qemu-system-x86_64 >/dev/null 2>&1 || exit 1
motivo="/dev/kvm non accessibile all'utente $(id -un)"
[ -r /dev/kvm ] && [ -w /dev/kvm ] || exit 1
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
motivo="adb non trovato"
[ -n "$ADB" ] || exit 1
motivo="la porta $PORTA e' gia' in uso: un'altra QEMU? (non la spengo)"
if (exec 3<>"/dev/tcp/127.0.0.1/$PORTA") 2>/dev/null; then exit 1; fi

vincolo=()
veloci=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_core/cpus" || true)
efficienti=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_atom/cpus" || true)
if [ -n "$veloci" ] && [ -n "$efficienti" ]; then
    command -v taskset >/dev/null 2>&1 && vincolo=(taskset -c "$veloci")
fi

# Voci attese: identificativo, titolo, parametri (da voci.conf).
ids=()
parametri=()
while IFS='|' read -r id suffisso par; do
    case "$id" in "" | \#*) continue ;; esac
    ids+=("$id")
    parametri+=("$par")
done <"$DIR/voci.conf"
motivo="voci.conf vuoto"
[ "${#ids[@]}" -gt 0 ] || exit 1

# --- Immagine con il menu ---
img=$cartella/menu.img
motivo="immagine-da-prodotti.sh --menu ha fallito (vedere $REG)"
CREA_IMMAGINE_LOG=$LOG bash "$DIR/../immagine-da-prodotti.sh" "$prodotti" "$img" --console-seriale --menu >>"$REG" 2>&1 || {
    motivo=$(grep -h '^IMMAGINE: NO' "$REG" | tail -n 1 | sed 's/^IMMAGINE: NO (\(.*\))$/immagine: \1/')
    exit 1
}
say "Immagine con il menu: $img"
mtools_ok=1
command -v mtype >/dev/null 2>&1 || mtools_ok=0
if [ "$mtools_ok" -eq 1 ]; then
    for v in $(MTOOLS_SKIP_CHECK=1 mdir -b -i "$img@@1M" ::/loader/entries 2>/dev/null | sed 's|.*/||'); do
        say "  voce nell'immagine: $v: $(MTOOLS_SKIP_CHECK=1 mtype -i "$img@@1M" "::/loader/entries/$v" | grep '^title')"
    done
fi

# Dialoga col monitor di QEMU: monitor "<comando HMP>"
monitor() {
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
leggi()
' "$MON" "$1"
}

# Un giro: giro <numero> <voce scelta (indice)> <modo: tempo | tasti> <schermata: si | no>
giro() {
    local n=$1 scelta=$2 modo=$3 schermata=$4 id par seriale tmp sono i altri base atteso
    id=${ids[$scelta]}
    par=${parametri[$scelta]}
    tmp=$cartella/giro-$n
    rm -rf "$tmp"
    mkdir -p "$tmp"
    seriale=$LOG/$NOME-$data.seriale-$n
    MON=$tmp/monitor.sock
    cp "$ovmf_vars" "$tmp/vars.fd"
    say "--- giro $n: voce \"$id\" ($par), scelta con $modo ---"
    "${vincolo[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
        -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
        -drive if=pflash,format=raw,file="$tmp/vars.fd" \
        -drive if=none,id=disco,format=raw,file="$img",snapshot=on -device nvme,serial=menu0,drive=disco \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$seriale" -monitor "unix:$MON,server,nowait" \
        -device virtio-rng-pci -device qemu-xhci -device usb-kbd \
        -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        >"$tmp/qemu.out" 2>&1 </dev/null &
    qpid=$!

    # Il menu e' pronto quando il titolo della prima voce compare sulla console seriale.
    motivo="giro $n: il menu non e' comparso entro 90 s (console: $seriale)"
    for ((i = 0; i < 90; i++)); do
        grep -aq 'CHUWI-ANDROID' "$seriale" 2>/dev/null && break
        kill -0 "$qpid" 2>/dev/null || { motivo="giro $n: QEMU e' terminato prima del menu (vedere $tmp/qemu.out)"; return 1; }
        sleep 1
    done
    grep -aq 'CHUWI-ANDROID' "$seriale" 2>/dev/null || return 1
    if [ "$modo" = tasti ]; then
        # Il primo tasto (shift: non sposta la selezione) ferma il conto alla rovescia; poi si
        # scende di "scelta" voci. Da qui in poi si sceglie con calma.
        monitor "sendkey shift" || { motivo="giro $n: monitor di QEMU non raggiungibile"; return 1; }
        sleep 1
        for ((i = 0; i < scelta; i++)); do monitor "sendkey down"; sleep 0.5; done
        if [ "$schermata" = si ]; then
            sleep 1
            monitor "screendump $cartella/menu.png -f png" || true
            say "schermata del menu: $cartella/menu.png"
        fi
        sleep 0.5
        monitor "sendkey ret" || { motivo="giro $n: invio non consegnato"; return 1; }
    fi

    motivo="giro $n: Android non e' partito entro ${attesa}s (console: $seriale)"
    sono=""
    for ((i = 0; i < attesa; i += 5)); do
        kill -0 "$qpid" 2>/dev/null || { motivo="giro $n: QEMU terminato durante l'avvio (console: $seriale)"; return 1; }
        # Il guest senza schermo si sospende (PM: suspend entry): lo si sveglia ad ogni giro.
        monitor "system_wakeup" || true
        monitor "sendkey shift" || true
        timeout 10 "$ADB" connect "127.0.0.1:$PORTA" >/dev/null 2>&1 || true
        sono=$(timeout 10 "$ADB" -s "127.0.0.1:$PORTA" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)
        [ "$sono" = "1" ] && break
        sleep 5
    done
    [ "$sono" = "1" ] || return 1
    base=$(timeout 15 "$ADB" -s "127.0.0.1:$PORTA" shell cat /proc/cmdline | tr -d '\r')
    say "/proc/cmdline: $base"
    echo "$base" >"$tmp/cmdline.txt"
    motivo="giro $n: /proc/cmdline non contiene \"$par\""
    for atteso in $par; do
        case " $base " in *" $atteso "*) ;; *) return 1 ;; esac
    done
    for i in "${!ids[@]}"; do
        [ "$i" -ne "$scelta" ] || continue
        for altri in ${parametri[$i]}; do
            case " $par " in *" $altri "*) continue ;; esac
            motivo="giro $n: /proc/cmdline contiene \"$altri\" di un'altra voce"
            case " $base " in *" $altri "*) return 1 ;; esac
        done
    done
    motivo="giro $n: mancano i parametri comuni (androidboot.boot_part_uuid, androidboot.hardware)"
    case "$base" in *androidboot.boot_part_uuid=*androidboot.hardware=*) ;; *androidboot.hardware=*androidboot.boot_part_uuid=*) ;; *) return 1 ;; esac
    say "  [ok] giro $n: voce \"$id\""
    spegni
    sleep 2
    rm -rf "$tmp"
}

giro 0 0 tempo no
giro 1 0 tasti no
for ((k = 1; k < ${#ids[@]}; k++)); do
    sch=no
    [ "$k" -ne 1 ] || sch=si
    giro $((k + 1)) "$k" tasti "$sch"
done
[ -s "$cartella/menu.png" ] || { motivo="schermata del menu non catturata"; exit 1; }
say "schermata: $cartella/menu.png ($(stat -c %s "$cartella/menu.png") byte)"

finale=1
echo "FINITO OK" >"$STATO"
say "MENU: SI"
