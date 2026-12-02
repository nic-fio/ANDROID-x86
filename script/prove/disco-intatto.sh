#!/usr/bin/env bash
# Prova del disco intatto (fasi 2.1 e 2.6): dimostra che la live non tocca il disco interno.
# Modo QEMU (sul server, come utente nicfio, senza root): crea un disco "interno" realistico
# (GPT con ESP FAT32 + ext4), ne prende l'impronta (sha256 dell'immagine intera e di ogni
# partizione), avvia la live in QEMU con quel disco come NVMe interno e l'immagine live come
# chiavetta USB, aspetta la home, controlla in Android che nessuna partizione del disco interno
# sia montata, usa il sistema per un po', lo spegne e confronta le impronte.
# Modo tablet (aiuto per la fase 2.6): --tablet lancia via adb il controllo dei montaggi.
# Ultima riga (modo QEMU): "DISCO INTATTO: SI" oppure "DISCO INTATTO: NO (<motivi>)".
# Con --autoverifica: "AUTOVERIFICA: SI/NO" (SI = la prova ha rilevato la modifica fatta apposta).
# Uscita 0 = si, 1 = no, 2 = uso errato.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # sfdisk, sgdisk, mkfs.* stanno li', e non sempre nel PATH di un utente normale

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=disco-intatto
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
GUEST_SCRIPT=$DIR/disco-intatto/controllo-guest.sh
PORTA=${QEMU_PORTA_ADB:-5584}
SERIALE_ADB=127.0.0.1:$PORTA
LIVE_PREDEFINITA=$LAVORO/lavoro/2-F/live.img
INTERNO_MIB=256
ESP_MIB=64

usage() {
    cat <<'EOF'
uso: disco-intatto.sh [opzioni]                        prova in QEMU (gate 2.1)
     disco-intatto.sh --tablet [seriale adb]           controllo sul tablet in live (gate 2.6)
     disco-intatto.sh --stato | --help

Prova in QEMU: crea un disco "interno" virtuale da 256 MiB (GPT: ESP FAT32 da 64 MiB con
finti file di avvio di Debian + ext4 con un albero di file casuali), ne calcola l'impronta
(sha256 dell'immagine intera e di ogni partizione), avvia la live in QEMU (avvio-qemu.sh,
--disco --uefi) con la live come chiavetta USB (xhci + usb-storage) e il disco interno come
NVMe, attende sys.boot_completed via adb, esegue dentro Android disco-intatto/controllo-guest.sh
(nessuna partizione dei dischi interni montata ne' in swap), usa il sistema per --uso secondi
(file scritti in /data, app, comandi di sistema), riesegue il controllo, spegne con "reboot -p",
riprende l'impronta e confronta. Esito SI solo se: almeno un disco interno e' stato riconosciuto,
nessun montaggio in entrambi i controlli, impronte identiche.
Il disco interno e' collegato direttamente (nessun overlay): qualunque scrittura si vedrebbe.

Opzioni:
  --live IMMAGINE      immagine live da usare come chiavetta (predefinita:
                       /media/CHUWI-ANDROID/lavoro/2-F/live.img, costruita da
                       avvio/immagine-da-prodotti.sh --console-seriale; quando ci sara' la
                       live del binario 2-A si passa quella)
  --memoria GB         memoria del guest: 8 (predefinito) o 4 (il minimo dichiarato)
  --interno IMMAGINE   usa un disco interno gia' pronto (raw) invece di crearne uno; non viene
                       cancellato. Va tenuto in una cartella scrivibile.
  --uso SECONDI        durata dell'uso del sistema prima dello spegnimento (predefinito 60)
  --attesa SECONDI     attesa massima dell'avvio (predefinito 300)
  --autoverifica MODO  la prova DEVE dire NO: modifica apposta il disco e controlla l'esito.
                         byte    scrive un byte nella partizione ext4 a spegnimento avvenuto
                         file    copia un file nell'ESP a spegnimento avvenuto (mtools)
                         monta   dentro Android (su, userdebug) monta e scrive sulla partizione
                                 ext4 del disco interno prima del controllo dei montaggi
                       Ultima riga: "AUTOVERIFICA: SI" (la prova ha detto NO come previsto)
                       oppure "AUTOVERIFICA: NO (...)" (la prova non si e' accorta: e' rotta).
  --tieni              non cancellare il disco interno a fine prova
  --tablet [SERIALE]   modo tablet: esegue via adb (sul tablet in live, con adb in rete) il
                       controllo dei montaggi. Senza SERIALE usa l'unico dispositivo adb.
                       Ultima riga "CONTROLLO TABLET: SI/NO". Non sostituisce i controlli
                       successivi in Debian: vedere disco-intatto-istruzioni.md.
  --stato              stampa la riga di stato dell'ultima esecuzione
  -h, --help           mostra questo aiuto

Variabili: QEMU_PORTA_ADB (5584), AVVIO_QEMU (percorso di avvio-qemu.sh, predefinito quello nella
stessa cartella o in /media/CHUWI-ANDROID/script/prove/), ADB (binario adb).
Il guest e' spento anche se la prova fallisce; mai toccati QEMU di altri (si usa solo il proprio
pidfile e la porta indicata).
Registro: /media/CHUWI-ANDROID/log/disco-intatto-<data>.log (con le impronte e le uscite del
controllo); avvio: .../disco-intatto-<data>.avvio.log (uscita di avvio-qemu.sh).
Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "disco-intatto.sh: $1" >&2
    echo "provare: disco-intatto.sh --help" >&2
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

# Comando che lancia il controllo nel guest: da root (su, userdebug) se possibile, perche' SELinux
# nega all'utente shell la lettura di /sys/block/*/dev e removable; altrimenti da shell.
cmd_guest() { # cmd_guest [argomento del controllo]
    echo "F=/data/local/tmp/controllo-guest.sh; if su 0 true >/dev/null 2>&1; then su 0 sh \$F ${1:-}; else sh \$F ${1:-}; fi"
}
# ---- modo tablet ------------------------------------------------------------------------
modo_tablet() {
    local ser=${1:-} out ultima
    trova_adb || { echo "adb non trovato (impostare ADB)"; echo "CONTROLLO TABLET: NO (adb non trovato)"; exit 1; }
    [ -f "$GUEST_SCRIPT" ] || { echo "CONTROLLO TABLET: NO (manca $GUEST_SCRIPT)"; exit 1; }
    local a=("$ADB")
    [ -z "$ser" ] || a+=(-s "$ser")
    timeout 30 "${a[@]}" get-state >/dev/null 2>&1 || { echo "CONTROLLO TABLET: NO (nessun dispositivo adb raggiungibile)"; exit 1; }
    timeout 30 "${a[@]}" push "$GUEST_SCRIPT" /data/local/tmp/controllo-guest.sh >/dev/null 2>&1 \
        || { echo "CONTROLLO TABLET: NO (copia del controllo sul tablet fallita)"; exit 1; }
    out=$(timeout 60 "${a[@]}" shell "$(cmd_guest)" 2>&1 | tr -d '\r' || true)
    echo "$out"
    ultima=$(printf '%s\n' "$out" | tail -n 1)
    case "$ultima" in
        "GUEST: NESSUN MONTAGGIO") echo "CONTROLLO TABLET: SI"; exit 0 ;;
        "GUEST: MONTAGGI TROVATI") echo "CONTROLLO TABLET: NO (partizioni del disco interno montate)"; exit 1 ;;
        "GUEST: NESSUN DISCO INTERNO") echo "CONTROLLO TABLET: NO (nessun disco interno riconosciuto: controllo non significativo)"; exit 1 ;;
        *) echo "CONTROLLO TABLET: NO (uscita del controllo non riconosciuta)"; exit 1 ;;
    esac
}

# ---- opzioni ----------------------------------------------------------------------------
live=$LIVE_PREDEFINITA
memoria=8
interno=""
uso=60
attesa=300
auto=""
tieni=0
tablet=0
tablet_ser=""
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --live | --memoria | --interno | --uso | --attesa | --autoverifica)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --live) live=$2 ;;
                --memoria) memoria=$2 ;;
                --interno) interno=$2 ;;
                --uso) uso=$2 ;;
                --attesa) attesa=$2 ;;
                --autoverifica) auto=$2 ;;
            esac
            shift 2
            ;;
        --tieni) tieni=1; shift ;;
        --tablet)
            tablet=1
            shift
            if [ $# -gt 0 ] && [[ "$1" != -* ]]; then tablet_ser=$1; shift; fi
            ;;
        *) errore_uso "opzione sconosciuta: $1" ;;
    esac
done

[ "$tablet" -eq 0 ] || modo_tablet "$tablet_ser"

case "$memoria" in 8 | 4) ;; *) errore_uso "--memoria vale 8 o 4 (GB)" ;; esac
[[ "$uso" =~ ^[0-9]+$ ]] || errore_uso "--uso non valido: $uso"
[[ "$attesa" =~ ^[0-9]+$ ]] && [ "$attesa" -ge 1 ] || errore_uso "--attesa non valida: $attesa"
case "$auto" in "" | byte | file | monta) ;; *) errore_uso "--autoverifica: byte, file o monta" ;; esac
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "QEMU_PORTA_ADB non valida"
[ -f "$live" ] || errore_uso "immagine live non trovata: $live"
[ -f "$GUEST_SCRIPT" ] || errore_uso "manca $GUEST_SCRIPT"
if [ -n "${AVVIO_QEMU:-}" ]; then
    avvio_qemu=$AVVIO_QEMU
elif [ -x "$DIR/avvio-qemu.sh" ]; then
    avvio_qemu=$DIR/avvio-qemu.sh
else
    avvio_qemu=$LAVORO/script/prove/avvio-qemu.sh
fi
[ -x "$avvio_qemu" ] || errore_uso "avvio-qemu.sh non trovato: $avvio_qemu"
trova_adb || errore_uso "adb non trovato (impostare ADB)"
[ -d "$LOG" ] || { echo "disco-intatto.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
live=$(readlink -f "$live")

data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
AVVIO_LOG=$LOG/$NOME-$data.avvio.log
PIDFILE=$LOG/avvio-qemu-$PORTA.pid
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}
cree_interno=0
if [ -z "$interno" ]; then
    interno=$LOG/$NOME-$data.interno.img
    cree_interno=1
else
    interno=$(readlink -f "$interno")
    [ -f "$interno" ] || errore_uso "disco interno non trovato: $interno"
fi
IMP_PRIMA=$LOG/$NOME-$data.impronta-prima.txt
IMP_DOPO=$LOG/$NOME-$data.impronta-dopo.txt
echo "IN CORSO" >"$STATO"

qemu_vivo() {
    local pid cmd
    pid=$(cat "$PIDFILE" 2>/dev/null) || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$pid/cmdline" ] || return 1
    cmd=$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null) || return 1
    [[ "$cmd" == *qemu-system* ]]
}

# Spegne solo il QEMU di questa prova (pidfile della nostra porta), mai altri.
spegni_qemu() {
    QEMU_PORTA_ADB=$PORTA "$avvio_qemu" --ferma >>"$AVVIO_LOG" 2>&1 || true
}

pulizia() {
    local codice=$?
    if [ "$codice" -ne 0 ] && [ "$(cat "$STATO" 2>/dev/null)" = "IN CORSO" ]; then
        echo "FALLITO: errore imprevisto (uscita $codice)" >"$STATO"
    fi
    if qemu_vivo; then spegni_qemu; fi
    [ "$cree_interno" -eq 0 ] || [ "$tieni" -eq 1 ] || rm -f "$interno"
    return $codice
}
trap pulizia EXIT

# ---- disco interno ----------------------------------------------------------------------

# Stampa "<n> <primo settore> <settori>" per ogni partizione dell'immagine (sfdisk -d).
partizioni() {
    sfdisk -d "$1" 2>/dev/null | sed -n 's/^[^ ]*\([0-9]\+\) *: *start= *\([0-9]\+\), *size= *\([0-9]\+\),.*/\1 \2 \3/p'
}

crea_interno() {
    local out=$1 t="$LOG/$NOME-$data.tmp" ini1 ini2 n1 n2
    mkdir -p "$t/albero/etc" "$t/albero/boot" "$t/albero/var/log" "$t/albero/home/utente" "$t/esp/EFI/debian"
    truncate -s "${INTERNO_MIB}M" "$out"
    sgdisk -o -n "1:2048:+${ESP_MIB}M" -t 1:EF00 -c 1:"EFI System Partition" \
        -n 2:0:0 -t 2:8300 -c 2:"debian-root" "$out" >/dev/null
    read -r _ ini1 n1 < <(partizioni "$out" | sed -n 1p)
    read -r _ ini2 n2 < <(partizioni "$out" | sed -n 2p)
    # contenuto verosimile di un Debian installato
    printf 'PRETTY_NAME="Debian GNU/Linux 12 (bookworm)"\nID=debian\n' >"$t/albero/etc/os-release"
    printf 'UUID=0000-0000 /boot/efi vfat umask=0077 0 1\n/dev/nvme0n1p2 / ext4 errors=remount-ro 0 1\n' >"$t/albero/etc/fstab"
    head -c 6000000 /dev/urandom >"$t/albero/boot/vmlinuz-6.1.0-debian"
    head -c 20000000 /dev/urandom >"$t/albero/home/utente/dati.bin"
    head -c 300000 /dev/urandom >"$t/albero/var/log/syslog"
    head -c 900000 /dev/urandom >"$t/esp/EFI/debian/grubx64.efi"
    printf 'search --set=root --file /boot/vmlinuz-6.1.0-debian\n' >"$t/esp/EFI/debian/grub.cfg"
    # file system in file separati (senza root), poi copiati all'offset della partizione
    truncate -s "$((n1 * 512))" "$t/esp.img"
    mkfs.vfat -F 32 -n ESP "$t/esp.img" >/dev/null
    mcopy -s -i "$t/esp.img" "$t/esp/EFI" ::EFI
    truncate -s "$((n2 * 512))" "$t/root.img"
    mkfs.ext4 -q -F -L debian-root -d "$t/albero" "$t/root.img"
    dd if="$t/esp.img" of="$out" bs=512 seek="$ini1" conv=notrunc status=none
    dd if="$t/root.img" of="$out" bs=512 seek="$ini2" conv=notrunc status=none
    rm -rf "$t"
}

# impronta <immagine> <file di uscita>: "intero <sha>" e "partizione N <sha>"
impronta() {
    local img=$1 out=$2 n ini sz
    {
        echo "intero $(sha256sum <"$img" | cut -d' ' -f1)"
        while read -r n ini sz; do
            echo "partizione $n $(dd if="$img" bs=512 skip="$ini" count="$sz" status=none | sha256sum | cut -d' ' -f1)"
        done < <(partizioni "$img")
    } >"$out"
}

# ---- Android via adb --------------------------------------------------------------------
gsh() { timeout "${GSH_TIMEOUT:-60}" "$ADB" -s "$SERIALE_ADB" shell "$@" 2>&1 | tr -d '\r'; }

# controlla <etichetta>: esegue il controllo nel guest; imposta ult (ultima riga) e lo scrive nel registro
controlla() {
    local out
    timeout 30 "$ADB" -s "$SERIALE_ADB" push "$GUEST_SCRIPT" /data/local/tmp/controllo-guest.sh >/dev/null 2>&1 || true
    out=$(gsh "$(cmd_guest)" || true)
    say "Controllo montaggi ($1):"
    printf '%s\n' "$out" | sed 's/^/    /' | tee -a "$REG"
    ult=$(printf '%s\n' "$out" | tail -n 1)
}

# attivita' di uso: file in /data, comandi di sistema, un'app; per $uso secondi
usa_sistema() {
    local fine=$((SECONDS + uso)) i=0
    say "Uso del sistema per $uso secondi ..."
    gsh "monkey -p com.android.settings -c android.intent.category.LAUNCHER 1" >/dev/null || true
    while [ "$SECONDS" -lt "$fine" ]; do
        i=$((i + 1))
        gsh "dd if=/dev/urandom of=/data/local/tmp/uso-$((i % 4)).bin bs=1M count=20 2>/dev/null; sync; \
            pm list packages | wc -l; dumpsys meminfo | head -3; cat /proc/meminfo | head -2; \
            logcat -d | tail -5 >/dev/null; settings put system screen_off_timeout 600000" >/dev/null || true
        gsh "am start -a android.intent.action.VIEW -d about:blank" >/dev/null || true
        sleep 5
    done
    gsh "rm -f /data/local/tmp/uso-*.bin" >/dev/null || true
}

# ---- svolgimento ------------------------------------------------------------------------
motivi=()
say "Prova del disco intatto: live=$live memoria=${memoria}GB porta adb=$PORTA autoverifica=${auto:-no}"
if [ -r "/proc/net/tcp" ] && ss -ltn "sport = :$PORTA" 2>/dev/null | grep -q LISTEN; then
    say "La porta $PORTA e' gia' in uso: prova non avviata."
    echo "FALLITO: porta $PORTA occupata" >"$STATO"
    echo "DISCO INTATTO: NO (porta $PORTA occupata)"
    trap - EXIT
    exit 1
fi
if qemu_vivo; then
    say "C'e' gia' un QEMU con il pidfile $PIDFILE: prova non avviata."
    echo "FALLITO: QEMU gia' acceso sulla porta $PORTA" >"$STATO"
    echo "DISCO INTATTO: NO (QEMU gia' acceso sulla porta $PORTA)"
    trap - EXIT
    exit 1
fi

if [ "$cree_interno" -eq 1 ]; then
    say "Creo il disco interno virtuale ($interno) ..."
    crea_interno "$interno"
fi
say "Partizioni del disco interno:"
partizioni "$interno" | sed 's/^/    n=/' | tee -a "$REG"
impronta "$interno" "$IMP_PRIMA"
say "Impronta prima:"
sed 's/^/    /' "$IMP_PRIMA" | tee -a "$REG"

say "Avvio della live in QEMU (registro $AVVIO_LOG) ..."
avvio_ok=0
env QEMU_PORTA_ADB="$PORTA" QEMU_MEM=$((memoria * 1024)) QEMU_DISCO_TIPO=usb \
    QEMU_EXTRA="-drive file=$interno,if=none,id=interno0,format=raw -device nvme,drive=interno0,serial=disco-interno" \
    "$avvio_qemu" --disco "$live" --uefi "$attesa" >"$AVVIO_LOG" 2>&1 || avvio_ok=1
ultima_avvio=$(tail -n 1 "$AVVIO_LOG")
say "avvio-qemu.sh: $ultima_avvio"
if [ "$avvio_ok" -ne 0 ] || [ "$ultima_avvio" != "AVVIO: SI" ]; then
    motivi+=("la live non e' partita ($ultima_avvio)")
fi

mont1="" mont2=""
if [ "${#motivi[@]}" -eq 0 ]; then
    if [ "$auto" = monta ]; then
        say "Autoverifica: monto e scrivo sulla partizione ext4 del disco interno, da Android ..."
        timeout 30 "$ADB" -s "$SERIALE_ADB" push "$GUEST_SCRIPT" /data/local/tmp/controllo-guest.sh >/dev/null 2>&1 || true
        part=$(gsh "$(cmd_guest elenca)" || true)
        p2=$(printf '%s\n' "$part" | sed -n 's/^PARTIZIONE //p' | sed -n 2p)
        if [ -n "$p2" ]; then
            gsh "su 0 sh -c 'mkdir -p /data/local/tmp/mnt-prova && mount -t ext4 /dev/block/$p2 /data/local/tmp/mnt-prova && echo modifica > /data/local/tmp/mnt-prova/modifica-apposta.txt && sync'" | tee -a "$REG" || true
        else
            say "Autoverifica: partizione interna non trovata."
        fi
    fi
    controlla "inizio"
    mont1=$ult
    usa_sistema
    controlla "dopo l'uso"
    mont2=$ult
    for m in "$mont1" "$mont2"; do
        case "$m" in
            "GUEST: NESSUN MONTAGGIO") ;;
            "GUEST: MONTAGGI TROVATI") motivi+=("partizioni del disco interno montate in Android") ;;
            "GUEST: NESSUN DISCO INTERNO") motivi+=("il disco interno non e' stato riconosciuto in Android: controllo non significativo") ;;
            *) motivi+=("uscita del controllo in Android non riconosciuta ($m)") ;;
        esac
    done
    # un solo motivo per tipo
    if [ "${#motivi[@]}" -gt 0 ]; then
        mapfile -t motivi < <(printf '%s\n' "${motivi[@]}" | awk '!v[$0]++')
    fi

    say "Spegnimento della live (reboot -p) ..."
    gsh "reboot -p" >/dev/null 2>&1 || true
    for _ in $(seq 1 60); do
        qemu_vivo || break
        sleep 2
    done
    if qemu_vivo; then
        say "ATTENZIONE: spegnimento ordinato non riuscito in 120 s, spegnimento forzato."
        spegni_qemu
    else
        say "Live spenta."
        spegni_qemu # ripulisce adb e la cartella .run
    fi
fi
if qemu_vivo; then spegni_qemu; fi

# modifiche apposta a guest spento
if [ "$auto" = byte ] || [ "$auto" = file ]; then
    read -r _ ini1 n1 < <(partizioni "$interno" | sed -n 1p)
    read -r _ ini2 n2 < <(partizioni "$interno" | sed -n 2p)
    if [ "$auto" = byte ]; then
        say "Autoverifica: scrivo un byte nella partizione ext4 (settore $((ini2 + 100)))."
        printf '\377' | dd of="$interno" bs=1 seek=$(((ini2 + 100) * 512 + 7)) conv=notrunc status=none
    else
        say "Autoverifica: copio un file nell'ESP."
        echo "modifica apposta" >"$LOG/$NOME-$data.mod.txt"
        mcopy -i "$interno@@$((ini1 * 512))" "$LOG/$NOME-$data.mod.txt" ::MODIFICA.TXT
        rm -f "$LOG/$NOME-$data.mod.txt"
    fi
fi

impronta "$interno" "$IMP_DOPO"
say "Impronta dopo:"
sed 's/^/    /' "$IMP_DOPO" | tee -a "$REG"
if ! diff -q "$IMP_PRIMA" "$IMP_DOPO" >/dev/null; then
    cambiate=$(diff "$IMP_PRIMA" "$IMP_DOPO" | sed -n 's/^> \(intero\|partizione [0-9]*\).*/\1/p' | tr '\n' ',' | sed 's/,$//' || true)
    motivi+=("impronta cambiata: $cambiate")
fi

# ---- esito ------------------------------------------------------------------------------
if [ "${#motivi[@]}" -eq 0 ]; then
    esito="DISCO INTATTO: SI"
    giusto=1
else
    esito="DISCO INTATTO: NO ($(printf '%s; ' "${motivi[@]}" | sed 's/; $//'))"
    giusto=0
fi
if [ -n "$auto" ]; then
    echo "$esito" | tee -a "$REG"
    if [ "$giusto" -eq 0 ]; then
        echo "FINITO OK (autoverifica $auto: la prova ha detto NO)" >"$STATO"
        say "AUTOVERIFICA: SI"
        exit 0
    fi
    echo "FALLITO: autoverifica $auto: la prova non ha rilevato la modifica" >"$STATO"
    say "AUTOVERIFICA: NO (la prova non si e' accorta della modifica)"
    exit 1
fi
if [ "$giusto" -eq 1 ]; then
    echo "FINITO OK" >"$STATO"
    say "$esito"
    exit 0
fi
echo "FALLITO: ${motivi[*]}" >"$STATO"
say "$esito"
exit 1
