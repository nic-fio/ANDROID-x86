#!/usr/bin/env bash
# Banco di prova (fase 1.1): avvia un'immagine Android nostra in QEMU normale (qemu-system-x86_64
# del server, non l'emulatore di Android), aspetta l'avvio completato via adb in rete, salva una
# schermata e risponde sì/no. Da lanciare sul server come utente nicfio.
# Ultima riga: "AVVIO: SI" oppure "AVVIO: NO (<motivo>)". Uscita 0 = sì, 1 = no, 2 = uso errato.
# Su host ibridi (core veloci + core efficienti) QEMU parte vincolato (taskset) ai soli core veloci,
# da /sys/devices/cpu_core/cpus, e il server adb si accende prima di QEMU: è il rimedio della
# fase 1.0 (motivo e misure in SERVER.md), ripreso da avvia-emulatore.sh. Su host non ibridi
# nessun vincolo. Variabile QEMU_CPU_HOST: "libero" = nessun vincolo; un elenco = quello.
# Opzioni --ferma, --stato, --help; per tutto il resto vedere --help.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # sfdisk sta li', e non sempre nel PATH di un utente normale

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=avvio-qemu
PORTA=${QEMU_PORTA_ADB:-5575}
PORTA_GUEST=${QEMU_ADB_GUEST:-5555}
PIDFILE=${QEMU_PIDFILE:-$LOG/$NOME-$PORTA.pid}
STATO=${PIDFILE%.pid}.stato
[ "$STATO" != "$PIDFILE" ] || STATO=$PIDFILE.stato
RUN=$LOG/$NOME-$PORTA.run # overlay dei dischi, monitor, firmware UEFI; si cancella allo spegnimento
MON=$RUN/monitor.sock
SERIALE_ADB=127.0.0.1:$PORTA
ATTESA_PREDEFINITA=300
# Cartella di sysfs con cpu_core/ e cpu_atom/; si cambia solo nelle prove (host ibrido simulato).
SYSFS_CPU=${QEMU_SYSFS_PROVA:-/sys/devices}
MEM=${QEMU_MEM:-4096}  # MB di RAM del guest
SMP=${QEMU_SMP:-4}     # processori virtuali
MACCHINA=${QEMU_MACCHINA:-q35}
VGA=${QEMU_VGA:-std}
# Slot PCI fissi dei dischi virtio: il nome vdX nel guest segue lo slot. Stesso ordine
# dell'emulatore di Android (vda sistema, vdb cache, vdc dati, vdd chiave di cifratura).
SLOT_SISTEMA=3
SLOT_CACHE=4
SLOT_DATI=5
SLOT_CHIAVE=6
SLOT_RETE=10
SVEGLIO=${QEMU_SVEGLIO:-1} # 1 = tiene sveglio il guest durante la prova (vedere --help)

usage() {
    cat <<'EOF'
uso: avvio-qemu.sh <cartella dei prodotti> [secondi di attesa]
     avvio-qemu.sh --disco <immagine> --uefi [secondi di attesa]
     avvio-qemu.sh --ferma
     avvio-qemu.sh --stato
     avvio-qemu.sh --help

Avvia un'immagine Android in QEMU normale (KVM, senza finestra), aspetta che
"adb shell getprop sys.boot_completed" dia 1 (adb in rete, porta inoltrata) e salva una
schermata in /media/CHUWI-ANDROID/log/avvio-qemu-<AAAA-MM-GG-HHMMSS>.png.

Modo 1 (fase 1.1): <cartella> e' out/target/product/<nome>/ di AOSP. QEMU carica kernel e
ramdisk direttamente (-kernel/-initrd/-append) e le partizioni da dischi virtio. Lo script
cerca, in ordine (la prima che esiste):
  kernel      QEMU_KERNEL | kernel | kernel-ranchu | bzImage
  ramdisk     QEMU_RAMDISK | ramdisk-qemu.img | ramdisk.img + vendor_ramdisk.img
  cmdline     kernel_cmdline.txt e VerifiedBootParams.textproto (se ci sono) + QEMU_CMDLINE
Dischi, due schemi:
 a) se c'e' system-qemu.img (bersagli come l'emulatore di Android), quattro dischi:
  sistema     system-qemu.img (disco GPT con vbmeta + super)                 -> slot 3 (vda)
  cache       cache.img                                        [facoltativo]  -> slot 4 (vdb)
  dati        userdata-qemu.img | userdata.img                 [facoltativo]  -> slot 5 (vdc)
  chiave      encryptionkey.img                                [facoltativo]  -> slot 6 (vdd)
 b) altrimenti, se c'e' super.img (il nostro bersaglio), un solo disco GPT che il banco compone
  da se' in .run/avvio.img (sfdisk + dd, senza root) con tre partizioni dai nomi GPT esatti:
  "super" (da super.img; se sparso, convertito con simg2img), "metadata" (vuota, QEMU_METADATA_MB,
  predefinito 16, formattata ext4 dal banco) e "userdata" (da userdata.img se c'e', altrimenti vuota; almeno QEMU_DATA_MB,
  predefinito 1024). Collegato allo slot 3 col tipo di QEMU_DISCO_TIPO.
I prodotti non vengono mai modificati: ogni disco e' un overlay qcow2 in
/media/CHUWI-ANDROID/log/avvio-qemu-<porta>.run/, cancellato allo spegnimento.
Il guest deve avere adbd in ascolto su TCP (porta 5555, vedere QEMU_ADB_GUEST).
Dopo "AVVIO: SI" il registro riporta, se adb risponde, "In primo piano: <attivita'>" (solo
informativo, non cambia l'esito).

Modo 2 (fase 1.4): --disco <immagine> --uefi avvia una sola immagine disco con firmware UEFI
(OVMF), senza kernel passato a mano. Cerca /usr/share/OVMF/OVMF_CODE_4M.fd (+ OVMF_VARS_4M.fd),
altrimenti /usr/share/ovmf/OVMF.fd; se manca, fallisce con il motivo (pacchetto ovmf).
--disco senza --uefi usa il BIOS di QEMU (SeaBIOS). L'immagine non viene modificata (overlay).
In questo modo la console seriale e adb dipendono da cio' che c'e' dentro l'immagine: la riga
di comando del kernel (nel bootloader) deve avere console=ttyS0 e il sistema adbd su TCP
(porta QEMU_ADB_GUEST). Android trova il disco di avvio con androidboot.boot_part_uuid solo se
e' di tipo mmc, nvme o scsi (non virtio-blk): per questo il tipo predefinito qui e' nvme.

  [secondi]    tempo massimo di attesa dell'avvio (predefinito: 300); allo scadere si salvano
               le diagnosi, QEMU viene spento e lo script esce con errore
  --ferma      spegne il QEMU avviato da questo script (rispetta QEMU_PORTA_ADB e QEMU_PIDFILE)
  --stato      stampa la riga di stato dell'ultima esecuzione
  -h, --help   mostra questo aiuto

Dopo "AVVIO: SI" QEMU resta acceso (per le prove successive): spegnerlo con --ferma.

Variabili d'ambiente (valore predefinito fra parentesi):
  QEMU_MEM (4096)         MB di RAM del guest
  QEMU_SMP (4)            processori virtuali
  QEMU_MACCHINA (q35)     tipo di macchina QEMU
  QEMU_DISCO_TIPO         come si collega il disco: virtio | nvme | usb (usb-storage su xhci,
                          come una chiavetta) | sata (ahci). Predefinito: nvme con --disco,
                          virtio con la cartella dei prodotti. Nel modo cartella, se impostato,
                          vale per il solo disco di sistema (gli altri restano virtio) e con
                          usb o sata androidboot.boot_devices non viene scritto
  QEMU_VGA (std)          scheda video (-vga); "none" per toglierla
  QEMU_SVEGLIO (1)        1 = tiene sveglio il guest: finche' sys.boot_completed non e' letto, ogni
                          giro d'attesa (circa 5 s) manda dal monitor di QEMU un tasto ("sendkey
                          shift", e "system_wakeup" se il guest risulta sospeso), anche se adb non
                          risponde ancora; poi via adb "svc power stayon true", "input keyevent
                          KEYCODE_WAKEUP" e "wm dismiss-keyguard", e solo dopo la schermata. E'
                          un'impostazione della prova, non dell'immagine (vale fino allo spegnimento
                          del guest). 0 = niente di tutto questo (per provare la sospensione).
  QEMU_PORTA_ADB (5575)   porta locale inoltrata alla porta adb del guest
  QEMU_ADB_GUEST (5555)   porta adb del guest
  QEMU_PIDFILE            file del pid (predefinito: log/avvio-qemu-<porta>.pid); lo stato
                          e' lo stesso nome con .stato
  QEMU_EXTRA              argomenti QEMU in piu' (separati da spazi), es. periferiche virtuali
  QEMU_CMDLINE            parametri in piu' per il kernel (modo 1)
  QEMU_SELINUX            enforcing | permissive (modo 1): sostituisce androidboot.selinux del
                          kernel_cmdline.txt dei prodotti (predefinito: enforcing), senza cambiare i prodotti;
                          QEMU_SELINUX=permissive per la diagnosi.
                          Con --disco --uefi la riga di comando e' dentro l'immagine: usare
                          scheda-vera-avvia.sh --selinux o ricreare l'immagine con --cmdline.
  QEMU_DATA_MB            schema a): dimensione del disco dei dati se maggiore di quella
                          dell'immagine; schema b): dimensione minima della partizione userdata (1024)
  QEMU_METADATA_MB (16)   schema b): dimensione della partizione metadata
  QEMU_CPU_HOST           CPU dell'host per QEMU: vuota = automatico; "libero" = nessun
                          vincolo; un elenco per "taskset -c" (es. 0-11, 0-3,12-15)
  QEMU_KERNEL, QEMU_RAMDISK, QEMU_OVMF_CODE, QEMU_OVMF_VARS   percorsi da forzare
  ADB                     binario adb (predefinito: quello di AOSP, poi quello del PATH)
  QEMU_TIENI=1            non cancellare la cartella .run allo spegnimento (per le prove)
La scelta delle CPU e' scritta nel registro ("CPU di QEMU: ...").

Se l'avvio non si completa (tempo scaduto o QEMU morto), prima di spegnere si salvano le
tracce per la diagnosi in /media/CHUWI-ANDROID/log/avvio-qemu-<data>.diag/ (thread di QEMU
sull'host, stato adb, stato e schermata dal monitor di QEMU, coda della console seriale,
e se adb risponde dmesg, logcat e proprieta').

Ultima riga stampata: "AVVIO: SI" oppure "AVVIO: NO (<motivo>)".
Registro (anche l'output di QEMU): /media/CHUWI-ANDROID/log/avvio-qemu-<data>.log
Console seriale del guest: /media/CHUWI-ANDROID/log/avvio-qemu-<data>.seriale.log
Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "avvio-qemu.sh: $1" >&2
    echo "provare: avvio-qemu.sh --help" >&2
    exit 2
}

trova_adb() {
    [ -n "${ADB:-}" ] && return 0
    if [ -x "$LAVORO/aosp/out/host/linux-x86/bin/adb" ]; then
        ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
    else
        ADB=$(command -v adb 2>/dev/null || true)
    fi
    [ -n "$ADB" ]
}

# Vero se il pid nel file e' vivo ed e' un QEMU.
qemu_vivo() {
    local pid cmd
    pid=$(cat "$PIDFILE" 2>/dev/null) || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$pid/cmdline" ] || return 1
    cmd=$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null) || return 1
    [[ "$cmd" == *qemu-system* ]]
}

# Spegne il gruppo di processi di QEMU (TERM, poi KILL se serve), scollega adb e cancella .run.
spegni() {
    local pid
    if qemu_vivo; then
        pid=$(cat "$PIDFILE")
        kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 1
        done
        if kill -0 "$pid" 2>/dev/null; then
            kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
        fi
    fi
    rm -f "$PIDFILE"
    # adb disconnect solo di questa porta: il server adb e' condiviso, non lo si ferma mai.
    if trova_adb; then timeout 10 "$ADB" disconnect "$SERIALE_ADB" >/dev/null 2>&1 || true; fi
    [ "${QEMU_TIENI:-0}" = 1 ] || rm -rf "$RUN"
}

# Dialoga col monitor di QEMU: monitor "<comando HMP>" stampa la risposta.
monitor() {
    [ -S "$MON" ] || return 1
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
' "$MON" "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\r'
}

# Schermata dal monitor di QEMU (da usare se adb non risponde): schermata_monitor <file.png>
schermata_monitor() {
    local f=$1
    monitor "screendump $f -f png" >/dev/null 2>&1 || true
    [ -s "$f" ] && return 0
    rm -f "$f"
    f=${f%.png}.ppm
    monitor "screendump $f" >/dev/null 2>&1 || true
    [ -s "$f" ] || { rm -f "$f"; return 1; }
    echo "$f"
}

case "${1:-}" in "") errore_uso "mancano i parametri" ;; esac
azione=avvia
disco=""
uefi=0
pos=()
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --ferma) azione=ferma; shift ;;
        --stato) azione=stato; shift ;;
        --uefi) uefi=1; shift ;;
        --disco)
            [ $# -ge 2 ] || errore_uso "--disco richiede il percorso di un'immagine"
            disco=$2
            shift 2
            ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) pos+=("$1"); shift ;;
    esac
done

case "$azione" in
    ferma)
        if qemu_vivo; then
            spegni
            echo "QEMU spento."
        else
            spegni
            echo "Nessun QEMU in esecuzione (avviato da questo script, porta $PORTA)."
        fi
        exit 0
        ;;
    stato)
        if [ -r "$STATO" ]; then
            cat "$STATO"
        else
            echo "nessuna esecuzione registrata"
        fi
        exit 0
        ;;
esac

[[ "$PORTA" =~ ^[0-9]+$ ]] && [ "$PORTA" -ge 1024 ] && [ "$PORTA" -le 65535 ] || errore_uso "QEMU_PORTA_ADB non valida: $PORTA"
[[ "$PORTA_GUEST" =~ ^[0-9]+$ ]] || errore_uso "QEMU_ADB_GUEST non valida: $PORTA_GUEST"
[[ "$MEM" =~ ^[0-9]+$ ]] && [ "$MEM" -ge 512 ] || errore_uso "QEMU_MEM non valida (MB, almeno 512): $MEM"
[[ "$SMP" =~ ^[0-9]+$ ]] && [ "$SMP" -ge 1 ] || errore_uso "QEMU_SMP non valida: $SMP"
case "${QEMU_DISCO_TIPO:-}" in
    "" | virtio | nvme | usb | sata) ;;
    *) errore_uso "QEMU_DISCO_TIPO non valido: ${QEMU_DISCO_TIPO} (atteso virtio, nvme, usb o sata)" ;;
esac
if [ -n "$disco" ]; then
    tipo_disco=${QEMU_DISCO_TIPO:-nvme}
    [ ${#pos[@]} -le 1 ] || errore_uso "con --disco si accetta solo [secondi di attesa]"
    cartella=""
    attesa=${pos[0]:-$ATTESA_PREDEFINITA}
else
    [ "$uefi" -eq 0 ] || errore_uso "--uefi richiede --disco <immagine>"
    [ ${#pos[@]} -ge 1 ] || errore_uso "manca la cartella dei prodotti"
    [ ${#pos[@]} -le 2 ] || errore_uso "troppi parametri"
    tipo_disco=${QEMU_DISCO_TIPO:-virtio}
    cartella=${pos[0]}
    attesa=${pos[1]:-$ATTESA_PREDEFINITA}
fi
[[ "$attesa" =~ ^[0-9]+$ ]] && [ "$attesa" -ge 1 ] || errore_uso "secondi di attesa non validi: $attesa"

[ -d "$LOG" ] || { echo "avvio-qemu.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
SERIALE=$LOG/$NOME-$data.seriale.log
say() { # messaggio su stdout e nel registro
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

# Raccoglie le tracce per capire un avvio fallito in $LOG/$NOME-$data.diag/; da chiamare PRIMA di
# spegni. Ogni comando ha il suo timeout e nessuno puo' far fallire lo script (tempo massimo ~100 s).
# Se QEMU e' gia' morto si salvano solo stato di adb e coda della console.
diagnosi() {
    local d=$LOG/$NOME-$data.diag pid="" stato_adb=""
    mkdir -p "$d" 2>/dev/null || return 0
    # salva <file> <secondi> <comando...>: uscita e errori nel file, mai un errore verso lo script
    salva() { local f=$1 t=$2; shift 2; timeout "$t" "$@" >"$d/$f" 2>&1 || true; }
    say "Raccolta della diagnosi in $d ..."
    tail -n 300 "$SERIALE" >"$d/seriale-coda.txt" 2>&1 || true
    if trova_adb; then
        salva adb.txt 10 "$ADB" devices -l
        timeout 5 "$ADB" connect "$SERIALE_ADB" >>"$d/adb.txt" 2>&1 || true
        stato_adb=$(timeout 10 "$ADB" -s "$SERIALE_ADB" get-state 2>&1 || true)
        echo "get-state: $stato_adb" >>"$d/adb.txt"
    fi
    if qemu_vivo; then
        pid=$(cat "$PIDFILE" 2>/dev/null || true)
        {
            echo "qemu pid=$pid"
            tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null || true
            echo
            timeout 10 ps -L -o tid,psr,pcpu,stat,comm -p "$pid" || true
            echo
            timeout 10 taskset -cp "$pid" || true
        } >"$d/host-threads.txt" 2>&1 || true
        { monitor "info status"; monitor "info cpus"; monitor "info block"; monitor "info qtree"; } >"$d/monitor.txt" 2>&1 || true
        schermata_monitor "$d/schermata-monitor.png" >/dev/null 2>&1 || true
        if [ "$stato_adb" = "device" ]; then # solo se adb risponde davvero (altrimenti i comandi restano appesi)
            salva props.txt 10 "$ADB" -s "$SERIALE_ADB" shell "getprop | grep -E 'boot|init.svc'"
            salva dmesg.txt 15 "$ADB" -s "$SERIALE_ADB" shell dmesg
            salva logcat.txt 25 "$ADB" -s "$SERIALE_ADB" logcat -d
            salva guest-top.txt 10 "$ADB" -s "$SERIALE_ADB" shell "cat /proc/loadavg; top -b -n 1 | head -25"
        fi
        sleep 2
        [ -z "$pid" ] || salva host-threads-2.txt 10 ps -L -o tid,psr,pcpu,stat,comm -p "$pid"
    else
        echo "QEMU non piu' in esecuzione al momento della diagnosi" >"$d/host-threads.txt"
    fi
    say "Diagnosi salvata in $d"
}

# Dalla console seriale: a che punto e' arrivato il guest (una frase breve per il motivo).
indizio_console() {
    if [ ! -s "$SERIALE" ]; then
        echo "console seriale vuota: il kernel non e' partito"
    elif grep -q 'Kernel panic' "$SERIALE"; then
        echo "kernel in panic, vedere la console"
    elif grep -qE 'init: |Run /init' "$SERIALE"; then
        echo "kernel e init avviati ma sys.boot_completed non arrivato"
    elif grep -q 'Linux version' "$SERIALE"; then
        echo "kernel avviato, init non raggiunto"
    else
        echo "il kernel non e' stato caricato (console senza messaggi del kernel: firmware o bootloader?)"
    fi
}

# Sceglie le CPU di QEMU: imposta cpu_vincolo (vuoto = nessun vincolo) e cpu_descr
# (testo per il registro). Valore non valido di QEMU_CPU_HOST: imposta motivo e ritorna 1.
cpu_vincolo=""
cpu_descr=""
scegli_cpu() {
    local richiesta=${QEMU_CPU_HOST:-} veloci efficienti
    cpu_vincolo=""
    if [ "$richiesta" = "libero" ]; then
        cpu_descr="tutte (QEMU_CPU_HOST=libero)"
    elif [ -n "$richiesta" ]; then
        if ! [[ "$richiesta" =~ ^[0-9]+(-[0-9]+)?(,[0-9]+(-[0-9]+)?)*$ ]]; then
            motivo="QEMU_CPU_HOST non valida: \"$richiesta\" (atteso \"libero\" o un elenco come 12-19 o 0-3,12-15)"
            return 1
        fi
        cpu_vincolo=$richiesta
        cpu_descr="$richiesta (QEMU_CPU_HOST)"
    else
        veloci=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_core/cpus" || true)
        efficienti=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_atom/cpus" || true)
        if [ -n "$veloci" ] && [ -n "$efficienti" ]; then
            cpu_vincolo=$veloci
            cpu_descr="$veloci (host ibrido, solo core veloci)"
        else
            cpu_descr="tutte (host non ibrido)"
        fi
    fi
}

# Primo file esistente fra i candidati nella cartella dei prodotti (stampa il percorso).
primo_file() {
    local f
    for f in "$@"; do
        [ -f "$cartella/$f" ] && { echo "$cartella/$f"; return 0; }
    done
    return 1
}

# Formato di un'immagine (raw, qcow2, ...) secondo qemu-img.
formato_immagine() {
    qemu-img info "$1" 2>/dev/null | sed -n 's/^file format: *//p' | head -1
}

# Dimensione virtuale (byte) di un'immagine.
dimensione_immagine() {
    qemu-img info --output=json "$1" 2>/dev/null | grep -o '"virtual-size": *[0-9]*' | grep -o '[0-9]*$' | head -1
}

# aggiungi_disco <id> <slot> <immagine> [MB minimi] [tipo]: overlay qcow2 in $RUN sopra l'immagine
# (che non viene mai toccata), collegato come virtio | nvme | usb | sata (predefinito virtio).
# virtio e nvme stanno allo slot PCI indicato; usb (usb-storage su xhci) e sata (ahci) no.
dischi=()
xhci_aggiunto=0
aggiungi_disco() {
    local id=$1 slot=$2 src minimo=${4:-} tipo=${5:-virtio} fmt ov=$RUN/$1.qcow2 byte dim=() dev bi=""
    src=$(realpath -- "$3") # il file di appoggio dell'overlay deve avere un percorso assoluto
    fmt=$(formato_immagine "$src")
    [ -n "$fmt" ] || { motivo="immagine illeggibile per qemu-img: $src"; return 1; }
    if [ -n "$minimo" ]; then
        byte=$(dimensione_immagine "$src")
        [ -n "$byte" ] && [ "$byte" -lt $((minimo * 1048576)) ] && dim=("${minimo}M")
    fi
    qemu-img create -q -f qcow2 -b "$src" -F "$fmt" "$ov" "${dim[@]}" >>"$REG" 2>&1 ||
        { motivo="creazione dell'overlay di $src non riuscita"; return 1; }
    [ "$id" != disco0 ] || bi=",bootindex=0" # il disco di avvio del modo --disco
    dischi+=(-drive "file=$ov,if=none,id=$id,format=qcow2,cache=unsafe")
    case "$tipo" in
        virtio) dev="virtio-blk-pci,drive=$id,addr=$(printf '0x%x' "$slot")" ;;
        nvme) dev="nvme,drive=$id,serial=$id,addr=$(printf '0x%x' "$slot")" ;;
        usb)
            if [ "$xhci_aggiunto" -eq 0 ]; then
                dischi+=(-device "qemu-xhci,id=xhci")
                xhci_aggiunto=1
            fi
            dev="usb-storage,drive=$id,bus=xhci.0"
            ;;
        sata) dev="ide-hd,drive=$id,bus=ide.0" ;;
        *) motivo="tipo di disco non valido: $tipo"; return 1 ;;
    esac
    dischi+=(-device "$dev$bi")
    say "Disco $id (slot $slot): $src [$fmt, $tipo]"
}

# simg2img: cercato solo se serve (stessi posti di avvio/crea-immagine.sh).
trova_simg2img() {
    local c
    for c in "$(command -v simg2img 2>/dev/null || true)" \
        "${ANDROID_HOST_OUT:+$ANDROID_HOST_OUT/bin/simg2img}" \
        "$LAVORO/aosp/out/host/linux-x86/bin/simg2img"; do
        if [ -n "$c" ] && [ -x "$c" ]; then echo "$c"; return 0; fi
    done
    return 1
}

# Vero se il file comincia con la firma dei file Android "sparsi" (3a ff 26 ed).
e_sparso() {
    [ "$(od -An -tx1 -N4 "$1" | tr -d ' \n')" = "3aff26ed" ]
}

# MiB (per eccesso) occupati da un file.
mib_di_file() { echo $((($(stat -c %s "$1") + 1048575) / 1048576)); }

# Se l'immagine e' sparsa la converte in $RUN/<nome>.raw, altrimenti la lascia com'e'; il percorso
# da usare resta in $raw_out (variabile e non stampa, cosi' il motivo dell'errore arriva al chiamante).
raw_out=""
rendi_raw() {
    local src=$1 nome=$2 simg
    raw_out=$src
    if e_sparso "$src"; then
        simg=$(trova_simg2img) || { motivo="$src e' un'immagine sparsa e simg2img non e' stato trovato"; return 1; }
        "$simg" "$src" "$RUN/$nome.raw" >>"$REG" 2>&1 || { motivo="conversione di $src con simg2img non riuscita"; return 1; }
        raw_out=$RUN/$nome.raw
    fi
}

# componi_disco_gpt <super.img> <userdata.img o vuoto>: compone in $RUN/avvio.img un unico disco GPT
# con le partizioni "super", "metadata" e "userdata" (nomi GPT esatti, come li cerca Android in
# /dev/block/by-name), senza root: sfdisk su un file e dd con conv=notrunc,sparse. File sparso,
# in $RUN, cancellato allo spegnimento; le immagini originali non si toccano.
componi_disco_gpt() {
    local super=$1 dati=$2 mib_super mib_meta=${QEMU_METADATA_MB:-16} mib_dati=${QEMU_DATA_MB:-1024}
    local out=$RUN/avvio.img inizio totale s
    command -v sfdisk >/dev/null 2>&1 || { motivo="sfdisk non installato (util-linux): serve a comporre il disco GPT"; return 1; }
    [[ "$mib_meta" =~ ^[0-9]+$ ]] && [ "$mib_meta" -ge 1 ] || { motivo="QEMU_METADATA_MB non valida: $mib_meta"; return 1; }
    [[ "$mib_dati" =~ ^[0-9]+$ ]] && [ "$mib_dati" -ge 1 ] || { motivo="QEMU_DATA_MB non valida: $mib_dati"; return 1; }
    rendi_raw "$super" super || return 1
    super=$raw_out
    mib_super=$(mib_di_file "$super")
    if [ -n "$dati" ]; then
        rendi_raw "$dati" userdata || return 1
        dati=$raw_out
        [ "$(mib_di_file "$dati")" -le "$mib_dati" ] || mib_dati=$(mib_di_file "$dati")
    fi
    totale=$((1 + mib_super + mib_meta + mib_dati + 1)) # 1 MiB iniziale e 1 MiB finale (GPT di riserva)
    truncate -s "${totale}M" "$out" || { motivo="creazione del disco GPT in $RUN non riuscita"; return 1; }
    {
        echo "label: gpt"
        echo "unit: sectors"
        echo "first-lba: 2048"
        inizio=2048
        echo "start=$inizio, size=$((mib_super * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=\"super\""
        inizio=$((inizio + mib_super * 2048))
        echo "start=$inizio, size=$((mib_meta * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=\"metadata\""
        inizio=$((inizio + mib_meta * 2048))
        echo "start=$inizio, size=$((mib_dati * 2048)), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name=\"userdata\""
    } >"$RUN/gpt.sfdisk"
    sfdisk --no-reread --no-tell-kernel "$out" <"$RUN/gpt.sfdisk" >>"$REG" 2>&1 ||
        { motivo="scrittura della tabella GPT con sfdisk non riuscita (vedere il registro)"; return 1; }
    # metadata: il primo stadio di Android non la formatta, quindi la si formatta ext4 qui, dentro il
    # file all'offset della partizione (senza root). mke2fs del sistema, altrimenti quello di AOSP.
    mke2fs=$(command -v mke2fs 2>/dev/null || true)
    [ -n "$mke2fs" ] || mke2fs=$LAVORO/aosp/out/host/linux-x86/bin/mke2fs
    [ -x "$mke2fs" ] || { motivo="mke2fs non trovato (ne' nel sistema ne' in AOSP): serve a formattare metadata"; return 1; }
    "$mke2fs" -t ext4 -q -F -E "offset=$(((1 + mib_super) * 1048576))" "$out" "${mib_meta}M" >>"$REG" 2>&1 ||
        { motivo="formattazione ext4 di metadata con $mke2fs non riuscita (vedere il registro)"; return 1; }
    say "Partizione metadata formattata ext4 con $mke2fs"
    dd if="$super" of="$out" bs=1M seek=1 conv=notrunc,sparse status=none >>"$REG" 2>&1 ||
        { motivo="copia di super nel disco GPT non riuscita"; return 1; }
    if [ -n "$dati" ]; then
        dd if="$dati" of="$out" bs=1M seek=$((1 + mib_super + mib_meta)) conv=notrunc,sparse status=none >>"$REG" 2>&1 ||
            { motivo="copia di userdata nel disco GPT non riuscita"; return 1; }
    fi
    for s in "$RUN/super.raw" "$RUN/userdata.raw"; do rm -f "$s"; done
    sfdisk --verify "$out" >>"$REG" 2>&1 || { motivo="la tabella GPT composta non e' valida (sfdisk --verify)"; return 1; }
    say "Disco GPT composto: $out (${totale} MiB: super ${mib_super}, metadata ${mib_meta}, userdata ${mib_dati} MiB${dati:+, userdata da immagine})"
}

# Qualunque uscita dopo questo punto stampa come ultima riga l'esito.
motivo="errore imprevisto"
finale=0
lanciato=0 # vale 1 solo se QEMU e' stato avviato da questa esecuzione
run_mio=0  # vale 1 dopo che questa esecuzione ha creato $RUN
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then
          if [ "$lanciato" -ne 0 ]; then
              [ "$motivo" = "interrotto da segnale" ] || diagnosi || true
              spegni
          elif [ "$run_mio" -ne 0 ] && [ "${QEMU_TIENI:-0}" != 1 ]; then
              rm -rf "$RUN"
          fi
          echo "FALLITO: $motivo" >"$STATO"
          say "AVVIO: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
if [ -n "$disco" ]; then
    say "=== avvio-qemu.sh: disco $disco$([ "$uefi" -eq 1 ] && echo ' (UEFI)'), attesa massima ${attesa}s, $(date '+%F %T') ==="
else
    say "=== avvio-qemu.sh: cartella $cartella, attesa massima ${attesa}s, $(date '+%F %T') ==="
fi

motivo="qemu-system-x86_64 o qemu-img non installati"
command -v qemu-system-x86_64 >/dev/null 2>&1 && command -v qemu-img >/dev/null 2>&1 || exit 1
motivo="python3 non installato (serve per il monitor di QEMU)"
command -v python3 >/dev/null 2>&1 || exit 1

motivo="QEMU gia' in esecuzione su questa porta/pidfile (usare --ferma)"
! qemu_vivo || exit 1

motivo="/dev/kvm non accessibile all'utente $(id -un)"
[ -r /dev/kvm ] && [ -w /dev/kvm ] || exit 1

motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
trova_adb || exit 1

# Scelta delle CPU (vedere scegli_cpu); se serve il vincolo, taskset deve esserci e accettare l'elenco.
motivo="scelta delle CPU di QEMU fallita"
scegli_cpu || exit 1
if [ -n "$cpu_vincolo" ]; then
    motivo="taskset non installato (serve per vincolare QEMU alle CPU $cpu_vincolo)"
    command -v taskset >/dev/null 2>&1 || exit 1
    motivo="taskset rifiuta l'elenco di CPU \"$cpu_vincolo\" (QEMU_CPU_HOST o sysfs)"
    taskset -c "$cpu_vincolo" true >/dev/null 2>&1 || exit 1
fi

# --- Preparazione di dischi e parametri ---
rm -rf "$RUN"
mkdir -p "$RUN" 2>/dev/null || { motivo="impossibile creare $RUN"; exit 1; }
run_mio=1
args=(-machine "$MACCHINA,accel=kvm" -cpu host -smp "$SMP" -m "$MEM"
    -display none -vga "$VGA" -no-reboot -rtc base=utc
    -serial "file:$SERIALE" -monitor "unix:$MON,server,nowait"
    -device virtio-rng-pci
    -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:$PORTA_GUEST"
    -device "virtio-net-pci,netdev=rete0,addr=$(printf '0x%x' "$SLOT_RETE")")
if [ -n "$disco" ]; then
    motivo="immagine disco non trovata: $disco"
    [ -f "$disco" ] || exit 1
    aggiungi_disco disco0 "$SLOT_SISTEMA" "$disco" "" "$tipo_disco" || exit 1
    if [ "$uefi" -eq 1 ]; then
        codice=${QEMU_OVMF_CODE:-}
        vars=${QEMU_OVMF_VARS:-}
        if [ -z "$codice" ]; then
            if [ -f /usr/share/OVMF/OVMF_CODE_4M.fd ]; then
                codice=/usr/share/OVMF/OVMF_CODE_4M.fd
                vars=${vars:-/usr/share/OVMF/OVMF_VARS_4M.fd}
            elif [ -f /usr/share/ovmf/OVMF.fd ]; then
                codice=/usr/share/ovmf/OVMF.fd
            fi
        fi
        motivo="firmware UEFI (OVMF) non trovato sul server: installare il pacchetto ovmf o indicare QEMU_OVMF_CODE"
        [ -n "$codice" ] && [ -f "$codice" ] || exit 1
        if [ -n "$vars" ]; then
            motivo="variabili UEFI non trovate: $vars"
            [ -f "$vars" ] || exit 1
            cp "$vars" "$RUN/OVMF_VARS.fd"
            args+=(-drive "if=pflash,format=raw,unit=0,readonly=on,file=$codice"
                -drive "if=pflash,format=raw,unit=1,file=$RUN/OVMF_VARS.fd")
        else
            args+=(-bios "$codice")
        fi
        say "Firmware UEFI: $codice"
    fi
    args+=("${dischi[@]}")
else
    motivo="cartella dei prodotti non trovata: $cartella"
    [ -d "$cartella" ] || exit 1
    kernel=${QEMU_KERNEL:-$(primo_file kernel kernel-ranchu bzImage || true)}
    motivo="kernel non trovato in $cartella (cercati: kernel, kernel-ranchu, bzImage; si puo' indicare con QEMU_KERNEL)"
    [ -n "$kernel" ] && [ -f "$kernel" ] || exit 1
    ramdisk=${QEMU_RAMDISK:-$(primo_file ramdisk-qemu.img || true)}
    if [ -z "$ramdisk" ]; then
        # ramdisk generico + ramdisk del vendor: archivi cpio concatenati, il kernel li srotola in fila
        base=$(primo_file ramdisk.img || true)
        motivo="ramdisk non trovato in $cartella (cercati: ramdisk-qemu.img, ramdisk.img; si puo' indicare con QEMU_RAMDISK)"
        [ -n "$base" ] || exit 1
        ramdisk=$RUN/initrd
        cat "$base" >"$ramdisk"
        vendor=$(primo_file vendor_ramdisk.img || true)
        [ -z "$vendor" ] || cat "$vendor" >>"$ramdisk"
    fi
    motivo="ramdisk non trovato: $ramdisk"
    [ -f "$ramdisk" ] || exit 1
    say "Kernel: $kernel"
    say "Ramdisk: $ramdisk"
    sistema=$(primo_file system-qemu.img || true)
    if [ -n "$sistema" ]; then
        # schema a quattro dischi (bersagli come l'emulatore di Android)
        aggiungi_disco sistema "$SLOT_SISTEMA" "$sistema" "" "$tipo_disco" || exit 1
        cache=$(primo_file cache.img || true)
        [ -z "$cache" ] || aggiungi_disco cache "$SLOT_CACHE" "$cache" || exit 1
        dati=$(primo_file userdata-qemu.img userdata.img || true)
        [ -z "$dati" ] || aggiungi_disco dati "$SLOT_DATI" "$dati" "${QEMU_DATA_MB:-}" || exit 1
        chiave=$(primo_file encryptionkey.img || true)
        [ -z "$chiave" ] || aggiungi_disco chiave "$SLOT_CHIAVE" "$chiave" || exit 1
    else
        # schema a disco unico: lo compone il banco da super.img (e userdata.img)
        super=$(primo_file super.img || true)
        motivo="disco di sistema non trovato in $cartella (serve system-qemu.img oppure super.img)"
        [ -n "$super" ] || exit 1
        dati=$(primo_file userdata.img || true)
        componi_disco_gpt "$super" "$dati" || exit 1
        aggiungi_disco sistema "$SLOT_SISTEMA" "$RUN/avvio.img" "" "$tipo_disco" || exit 1
    fi
    cmdline="console=ttyS0 androidboot.console=ttyS0"
    # boot_devices e' il percorso PCI del disco di sistema: vale per virtio e nvme (stesso slot);
    # con usb o sata il percorso e' un altro, quindi non lo si scrive (indicarlo con QEMU_CMDLINE).
    case "$tipo_disco" in
        virtio | nvme) cmdline="$cmdline androidboot.boot_devices=pci0000:00/0000:00:$(printf '%02x' "$SLOT_SISTEMA").0" ;;
    esac
    if [ -s "$cartella/kernel_cmdline.txt" ]; then
        cmdline="$cmdline $(tr '\n' ' ' <"$cartella/kernel_cmdline.txt")"
    fi
    # parametri di Verified Boot (androidboot.vbmeta.*) che AOSP produce accanto alle immagini
    if [ -s "$cartella/VerifiedBootParams.textproto" ]; then
        cmdline="$cmdline $(sed -n 's/^param: *"\(.*\)"$/\1/p' "$cartella/VerifiedBootParams.textproto" | tr '\n' ' ')"
    fi
    cmdline="$cmdline ${QEMU_CMDLINE:-}"
    # Android legge il PRIMO androidboot.selinux: per cambiarlo si toglie quello dei prodotti
    case "${QEMU_SELINUX:-}" in
        "") ;;
        enforcing | permissive)
            cmdline=$(sed -E 's/(^| )androidboot\.selinux=[^ ]*//g' <<<"$cmdline")
            cmdline="$cmdline androidboot.selinux=$QEMU_SELINUX"
            ;;
        *) motivo="QEMU_SELINUX deve essere enforcing o permissive (non \"$QEMU_SELINUX\")"; exit 1 ;;
    esac
    say "Parametri del kernel: $cmdline"
    args+=(-kernel "$kernel" -initrd "$ramdisk" -append "$cmdline" "${dischi[@]}")
fi
if [ -n "${QEMU_EXTRA:-}" ]; then
    read -r -a extra <<<"$QEMU_EXTRA"
    args+=("${extra[@]}")
    say "Argomenti QEMU in piu': $QEMU_EXTRA"
fi

# --- Avvio QEMU, staccato dalla sessione; il pid va nel file (exec mantiene lo stesso pid) ---
# taskset fa exec di QEMU, quindi il pid nel file resta quello di qemu; il vincolo di CPU e'
# ereditato dai suoi thread.
motivo="avvio di QEMU non riuscito"
say "CPU di QEMU: $cpu_descr"
say "Memoria ${MEM} MB, ${SMP} CPU virtuali, adb: porta locale $PORTA -> guest $PORTA_GUEST"
# Il server adb deve essere gia' attivo prima di QEMU (rimedio della 1.0, vedere SERVER.md).
# Mai kill-server: il server e' condiviso con le altre prove.
timeout 30 "$ADB" start-server >>"$REG" 2>&1 || true
vincolo=()
[ -z "$cpu_vincolo" ] || vincolo=(taskset -c "$cpu_vincolo")
: >"$SERIALE"
SECONDS=0
lanciato=1
setsid bash -c 'echo $$ >"$1"; shift; exec "$@"' _ "$PIDFILE" \
    "${vincolo[@]}" qemu-system-x86_64 "${args[@]}" \
    >>"$REG" 2>&1 </dev/null &
sleep 2
say "QEMU avviato (pid $(cat "$PIDFILE" 2>/dev/null || echo '?')), attendo il completamento dell'avvio..."

# --- Attesa dell'avvio, con tempo limite ---
avviato=0
t_attesa0=$SECONDS
while [ "$SECONDS" -lt "$attesa" ]; do
    if ! qemu_vivo; then
        motivo="QEMU si e' fermato prima di completare l'avvio ($(indizio_console); vedere il registro)"
        exit 1
    fi
    if [ "$SVEGLIO" = 1 ]; then
        # attivita' utente dal monitor: funziona anche se adb non e' ancora raggiungibile
        # niente tasti nei primi 40 s: con un menu di avvio visibile (immagini live, timeout 5 s, R-I) il primo
        # tasto ne fermerebbe il conto
        [ $((SECONDS - t_attesa0)) -lt 40 ] || monitor "sendkey shift" >/dev/null 2>&1 || true
        case "$(monitor "info status" 2>/dev/null || true)" in
            *suspended*) monitor "system_wakeup" >/dev/null 2>&1 || true; say "Guest sospeso: mandato system_wakeup" ;;
        esac
    fi
    timeout 5 "$ADB" connect "$SERIALE_ADB" >/dev/null 2>&1 || true
    # Appena adb risponde si accende "stayon": con l'avvio piu' rapido (R-A9) il guest senza wake lock va in
    # sospensione profonda (~17 s) prima che il giro d'attesa riesca a leggere sys.boot_completed, e poi
    # si riaddormenta dopo ogni system_wakeup (visto in prova-diagnosi C e prova-live-tablet).
    [ "$SVEGLIO" != 1 ] || timeout 8 "$ADB" -s "$SERIALE_ADB" shell svc power stayon true >/dev/null 2>&1 || true
    if [ "$(timeout 15 "$ADB" -s "$SERIALE_ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)" = "1" ]; then
        avviato=1
        break
    fi
    sleep 5
done
motivo="tempo scaduto: avvio non completato entro ${attesa}s ($(indizio_console))"
[ "$avviato" -eq 1 ] || exit 1

# --- Schermata ---
say "Avvio completato dopo ${SECONDS}s."
say "SELinux: $(timeout 20 "$ADB" -s "$SERIALE_ADB" shell getenforce 2>/dev/null | tr -d '\r' || echo ?)"
if [ "$SVEGLIO" = 1 ]; then
    say "Guest tenuto sveglio (QEMU_SVEGLIO=1): stayon, wakeup, dismiss-keyguard"
    for cmd in "svc power stayon true" "input keyevent KEYCODE_WAKEUP" "wm dismiss-keyguard"; do
        timeout 20 "$ADB" -s "$SERIALE_ADB" shell "$cmd" >>"$REG" 2>&1 || say "AVVISO: \"$cmd\" non riuscito"
    done
else
    say "Guest lasciato libero di sospendersi (QEMU_SVEGLIO=0)"
fi
sleep 10 # lascia assestare la schermata iniziale
png=$LOG/$NOME-$data.png
if timeout 30 "$ADB" -s "$SERIALE_ADB" exec-out screencap -p >"$png" 2>>"$REG" && [ -s "$png" ] &&
    [ "$(head -c 4 "$png" | tail -c 3)" = "PNG" ]; then
    say "Schermata salvata in $png (adb screencap)"
elif risultato=$(schermata_monitor "$png"); then
    say "Schermata salvata in ${risultato:-$png} (monitor di QEMU)"
else
    rm -f "$png"
    say "AVVISO: schermata non riuscita (l'avvio e' comunque completato)"
fi

# Informazione, non cambia l'esito: attivita' in primo piano.
primo_piano=$(timeout 20 "$ADB" -s "$SERIALE_ADB" shell "dumpsys activity activities | grep -m1 -E 'topResumedActivity|mResumedActivity'" 2>/dev/null |
    tr -d '\r' | sed 's/^ *//' | head -1 || true)
say "In primo piano: ${primo_piano:-(non rilevata)}"

finale=1
echo "FINITO OK" >"$STATO"
say "AVVIO: SI"
