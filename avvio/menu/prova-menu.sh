#!/usr/bin/env bash
# Prova in isolamento del binario 2-B (menu di avvio): costruisce con immagine-da-prodotti.sh --menu
# l'immagine disco UEFI dei prodotti di una build e la avvia in QEMU con OVMF. Dal 2026-12-11 (R-I, I3)
# il menu e' visibile (timeout 5 s) con due voci, "<titolo>" (chuwi.live=auto, predefinita) e "Installa <titolo>"
# (chuwi.installa=1): si controllano in immagine loader.conf, le voci e i loro titoli, poi un avvio senza tasti
# (voce predefinita, parametri comuni), tre avvii con i parametri usciti dal menu (chuwi.live=ram,
# chuwi.live=chiavetta, chuwi.diagnosi=1) aggiunti alla voce come farebbe --cmdline e un avvio con la voce
# "Installa" resa predefinita (l'immagine dei prodotti non ha lo stadio zero: parte Android, ma il parametro
# chuwi.installa=1 deve arrivare al kernel; l'installazione vera si prova con live/prove/prova-installa-testo.sh):
# in ogni giro si aspetta l'avvio di Android e si controlla via adb /proc/cmdline.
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

Costruisce l'immagine con il menu (immagine-da-prodotti.sh --menu --console-seriale) e controlla:
  - loader.conf con "timeout 5" (menu visibile) e una voce per riga di voci.conf, la seconda col titolo
    "Installa " + il titolo della prima;
  0. nessun tasto: parte la voce predefinita (chuwi.live=auto) con i parametri comuni
     (androidboot.boot_part_uuid, quiet loglevel=3 log_buf_len=16M, console=ttyS0 loglevel=7);
  1. i parametri usciti dal menu (chuwi.live=ram, chuwi.live=chiavetta, chuwi.diagnosi=1), aggiunti alla
     voce dell'immagine come farebbe --cmdline, arrivano ancora al kernel;
  2. la voce "Installa" (resa predefinita in una copia): chuwi.installa=1 arriva al kernel, chuwi.live=auto no.
Il controllo e' su /proc/cmdline via adb (adb inoltrato sulla porta 5582, disco NVMe).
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
mkdir -p "$cartella" 2>/dev/null || true # il collaudo generale la indica nuova (@LAV@/...)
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
while IFS='|' read -r id titolo_voce par; do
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

# Copia dell'immagine con un parametro in piu' nella voce "android" (equivale a --cmdline di
# crea-immagine.sh, senza ricostruire l'immagine): parametro e' aggiunto in coda ad "options".
immagine_con_parametro() { # <parametro> <destinazione>
    local voce
    cp --sparse=always "$img" "$2" || return 1
    voce=$(MTOOLS_SKIP_CHECK=1 mtype -i "$2@@1M" ::/loader/entries/android.conf) || return 1
    printf '%s\n' "$voce" | sed "s|^\(options .*\)\$|\1 $1|" >"$2.voce" || return 1
    MTOOLS_SKIP_CHECK=1 mcopy -o -i "$2@@1M" "$2.voce" ::/loader/entries/android.conf || return 1
    rm -f "$2.voce"
}

# Un giro: giro <numero> <immagine> <parametri attesi in /proc/cmdline> <parametri vietati>
# Nessun tasto: il menu e' nascosto (timeout 0) e parte subito la voce predefinita.
giro() {
    local n=$1 imm=$2 par=$3 vietati=$4 seriale tmp sono i base atteso
    tmp=$cartella/giro-$n
    rm -rf "$tmp"
    mkdir -p "$tmp"
    seriale=$LOG/$NOME-$data.seriale-$n
    MON=$tmp/monitor.sock
    cp "$ovmf_vars" "$tmp/vars.fd"
    say "--- giro $n: attesi \"$par\" ---"
    "${vincolo[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
        -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
        -drive if=pflash,format=raw,file="$tmp/vars.fd" \
        -drive if=none,id=disco,format=raw,file="$imm",snapshot=on -device nvme,serial=menu0,drive=disco \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$seriale" -monitor "unix:$MON,server,nowait" \
        -device virtio-rng-pci -device qemu-xhci -device usb-kbd \
        -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        >"$tmp/qemu.out" 2>&1 </dev/null &
    qpid=$!

    motivo="giro $n: Android non e' partito entro ${attesa}s (console: $seriale)"
    sono=""
    for ((i = 0; i < attesa; i += 5)); do
        kill -0 "$qpid" 2>/dev/null || { motivo="giro $n: QEMU terminato durante l'avvio (console: $seriale)"; return 1; }
        # Il guest senza schermo si sospende (PM: suspend entry): lo si sveglia ad ogni giro.
        # niente tasti nei primi 30 s: col menu visibile (timeout 5 s) il primo tasto ne fermerebbe il conto
        if [ "$i" -ge 30 ]; then
            monitor "system_wakeup" || true
            monitor "sendkey shift" || true
        fi
        timeout 10 "$ADB" connect "127.0.0.1:$PORTA" >/dev/null 2>&1 || true
        sono=$(timeout 10 "$ADB" -s "127.0.0.1:$PORTA" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)
        [ "$sono" = "1" ] && break
        sleep 5
    done
    [ "$sono" = "1" ] || return 1
    base=$(timeout 15 "$ADB" -s "127.0.0.1:$PORTA" shell cat /proc/cmdline | tr -d '\r')
    say "/proc/cmdline: $base"
    echo "$base" >"$tmp/cmdline.txt"
    for atteso in $par; do
        motivo="giro $n: /proc/cmdline non contiene \"$atteso\""
        case " $base " in *" $atteso "*) ;; *) return 1 ;; esac
    done
    for atteso in $vietati; do
        motivo="giro $n: /proc/cmdline contiene \"$atteso\""
        case " $base " in *" $atteso "*) return 1 ;; esac
    done
    say "  [ok] giro $n"
    spegni
    sleep 2
    rm -rf "$tmp"
}

# Parametri che l'immagine passa sempre (crea-immagine.sh) e quelli della console seriale di prova.
comuni="quiet loglevel=3 log_buf_len=16M console=ttyS0 loglevel=7"
tutti_ids="${ids[*]}"
say "voci attese nel menu: $tutti_ids"

# Contenuto della ESP: una voce per riga di voci.conf, menu visibile con attesa di 5 s.
motivo="mtools (mtype) non installato: serve a leggere la configurazione di avvio dell'immagine"
[ "$mtools_ok" -eq 1 ] || exit 1
loader=$(MTOOLS_SKIP_CHECK=1 mtype -i "$img@@1M" ::/loader/loader.conf)
say "loader.conf: $(echo "$loader" | tr '\n' ';')"
motivo="loader.conf senza \"timeout 5\" (menu visibile con attesa di 5 s)"
grep -x 'timeout 5' <<<"$loader" >/dev/null || exit 1
motivo="loader.conf senza \"default android.conf\""
grep -x 'default android.conf' <<<"$loader" >/dev/null || exit 1
t_android=$(MTOOLS_SKIP_CHECK=1 mtype -i "$img@@1M" ::/loader/entries/android.conf | sed -n 's/^title *//p')
t_installa=$(MTOOLS_SKIP_CHECK=1 mtype -i "$img@@1M" ::/loader/entries/installa.conf | sed -n 's/^title *//p')
say "titoli: \"$t_android\" e \"$t_installa\""
motivo="titoli delle voci inattesi: \"$t_android\" / \"$t_installa\" (attesi X e \"Installa X\")"
[ -n "$t_android" ] && [ "$t_installa" = "Installa $t_android" ] || exit 1
voci_img=$(MTOOLS_SKIP_CHECK=1 mdir -b -i "$img@@1M" ::/loader/entries 2>/dev/null | sed 's|.*/||' | wc -l)
motivo="il menu ha $voci_img voci, attese ${#ids[@]}"
[ "$voci_img" -eq "${#ids[@]}" ] || exit 1

# 0. nessun tasto: voce predefinita (parametri di voci.conf)
giro 0 "$img" "${parametri[0]} $comuni" "chuwi.live=ram chuwi.live=chiavetta chuwi.diagnosi=1"
# 1. parametri tolti dal menu, dati come --cmdline: devono arrivare ancora al kernel
k=0
for extra in chuwi.live=ram chuwi.live=chiavetta chuwi.diagnosi=1; do
    k=$((k + 1)) # il numero del giro finisce in percorsi passati a QEMU: niente "=" nel nome
    motivo="copia dell'immagine con $extra non riuscita"
    immagine_con_parametro "$extra" "$cartella/menu-$k.img" || exit 1
    giro "$k" "$cartella/menu-$k.img" "${parametri[0]} $extra $comuni" ""
    rm -f "$cartella/menu-$k.img"
done

# 2. la voce "Installa" resa predefinita: chuwi.installa=1 al kernel, chuwi.live=auto no
motivo="copia dell'immagine con la voce Installa predefinita non riuscita"
cp --sparse=always "$img" "$cartella/menu-installa.img" || exit 1
printf 'default installa.conf\ntimeout 5\neditor yes\n' >"$cartella/loader-installa.conf"
MTOOLS_SKIP_CHECK=1 mcopy -o -i "$cartella/menu-installa.img@@1M" "$cartella/loader-installa.conf" ::/loader/loader.conf || exit 1
giro installa "$cartella/menu-installa.img" "${parametri[1]} $comuni" "chuwi.live=auto"
rm -f "$cartella/menu-installa.img" "$cartella/loader-installa.conf"

finale=1
echo "FINITO OK" >"$STATO"
say "MENU: SI"
