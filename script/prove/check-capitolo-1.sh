#!/usr/bin/env bash
# Check finale del capitolo 1, parte "ripetizione": rilancia in sequenza, su una cartella di prodotti,
# le prove dei gate 1.1-1.6 (con i criteri scritti nel registro dei gate di PIANO.md) piu' prova-esc e
# prova-codec, senza nessuna variabile che cambi il predefinito (SELinux deve risultare Enforcing in ogni
# prova che avvia Android). Da lanciare sul server come utente nicfio; si stacca in background.
# Ultima riga del registro: "CHECK CAPITOLO 1: SI" oppure "CHECK CAPITOLO 1: NO (n prove non superate)",
# preceduta da una tabella prova -> esito -> registro. La prova con la scheda vera (RX 6800, serve sudo)
# NON e' compresa: il comando e' stampato in fondo.
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=check-capitolo-1
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
PROVE=$LAVORO/script/prove
BANCO=$PROVE/avvio-qemu.sh
STABILITA=300
PRODOTTI=
CONFIG_KERNEL=$LAVORO/kernel/out/.config
PORTA=${QEMU_PORTA_ADB:-5575}
SERIALE=127.0.0.1:$PORTA

usage() {
    cat <<'EOF'
uso: check-capitolo-1.sh <cartella dei prodotti> [--stabilita S] [--config FILE]
     check-capitolo-1.sh --stato
     check-capitolo-1.sh --help

Rilancia in sequenza, sulla cartella dei prodotti data (<uscita>/target/product/<nome>, per esempio
aosp/out-zero/target/product/chuwiandroid_x86_64), le prove del check finale del capitolo 1:
  0    le copie in uso sul server (sorgenti AOSP: device/, grafica/, avvio/, patch-aosp/, app/...; script/,
       kernel/, dopo-riavvio.sh) coincidono nei CONTENUTI con la copia del progetto (progetto/):
       sincronizza.sh --verifica -> COPIE: SI. Se differiscono il check da NO (si lancia comunque il resto,
       ma i risultati non valgono): allinearle con sincronizza.sh (o script/invia-progetto.sh dal tablet)
  1.1  avvio-qemu.sh sui prodotti: AVVIO: SI; poi, sullo stesso avvio, impronta AOSP/chuwiandroid_x86_64, driver
       Vulkan pastel (grafica software), stessi pid di system_server e launcher dopo S secondi
       (predefinito 300), nessun crash/ANR/watchdog nel registro
  1.2  stesso avvio: kernel in esecuzione 7.3.0-aosp-live (e uguale a quello compilato),
       controlla-config.sh sul .config del kernel -> CONFIG: OK, e nel registro zero errori di
       AddTidToCgroup, zero trigger PSI falliti, zero programmi BPF non caricati (fuori dai messaggi
       accettati con l'analisi 0.6g: UprobeStatsBpfLoad, fuse-bpf, avviso sulla versione del kernel)
  1.3  moduli-automatici.sh -> MODULI: SI
  1.4  immagine-da-prodotti.sh -> IMMAGINE: OK, poi avvio-qemu.sh --disco --uefi da disco NVMe e da
       disco USB -> AVVIO: SI senza kernel passato a mano
  1.5  prova-grafica-qemu.sh nei casi virtio, std, forza, nessuna (vkms: motivo "schermo di base",
       senza_drm=1, modulo vkms caricato, card0) e simpledrm (UEFI con schermo ramfb dall'immagine del
       punto 1.4), e prova-scelta.sh
  1.6  controllo-pacchetti.sh --richiedi-approvato -> PACCHETTI: SI; misure-gate.sh (le tre misure)
  extra  prova-esc.sh (Esc = indietro, Alt+Esc = HOME, app che consuma Esc, pannelli) e prova-codec.sh
Ogni prova che avvia Android deve mostrare SELinux: Enforcing (si legge dal suo registro).
Opzioni: --stabilita S (secondi di attesa di 1.1/1.2 e dei casi grafici), --config FILE (.config del
kernel per 1.2; predefinito kernel/out/.config).
Non si impostano QEMU_SELINUX, QEMU_CMDLINE, QEMU_VGA, QEMU_EXTRA (se presenti nell'ambiente si tolgono).
Ripetibile; tempo totale circa un'ora e mezza. Si stacca in background.
Registro: /media/CHUWI-ANDROID/log/check-capitolo-1-<AAAA-MM-GG-HHMM>.log, con i registri di ogni
prova nella cartella .../check-capitolo-1-<data>/. Stato (una riga): .../check-capitolo-1.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>   (OK = il check e' finito, non che sia passato: leggere
  l'ultima riga del registro)
EOF
}

errore_uso() {
    echo "check-capitolo-1.sh: $1" >&2
    echo "provare: check-capitolo-1.sh --help" >&2
    exit 2
}

in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessun check registrato"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;;
        --stabilita) [ $# -ge 2 ] || errore_uso "manca il valore di --stabilita"; STABILITA=$2; shift 2 ;;
        --config) [ $# -ge 2 ] || errore_uso "manca il valore di --config"; CONFIG_KERNEL=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti"
[[ "$STABILITA" =~ ^[0-9]+$ ]] || errore_uso "--stabilita non valido"
PRODOTTI=$(readlink -f "$PRODOTTI")
[ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ] || errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"
[ -f "$CONFIG_KERNEL" ] || errore_uso "file .config del kernel non trovato: $CONFIG_KERNEL (--config)"
USCITA=$(readlink -f "$PRODOTTI/../../..")

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "check-capitolo-1.sh: un check e' gia' in corso (--stato)" >&2; exit 1; fi
    REG=$LOG/$NOME-$(date +%F-%H%M).log
    echo "IN CORSO" >"$STATO"
    setsid nohup bash "$SELF" --interno "$PRODOTTI" --stabilita "$STABILITA" --config "$CONFIG_KERNEL" >>"$REG" 2>&1 </dev/null &
    echo "Check avviato in background (pid $!). Registro: $REG"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un altro check e' in corso"; exit 1; }
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_EXTRA QEMU_DISCO_TIPO QEMU_SVEGLIO
inizio=$SECONDS
D=$LOG/$NOME-$(date +%F-%H%M)
mkdir -p "$D"
trap 'rc=$?; [ "$rc" -eq 0 ] || echo "FALLITO: interrotto (codice $rc)" >"$STATO"' EXIT
ADB=$USCITA/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb)
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
IMG=$LAVORO/lavoro/check-capitolo-1.img

RIGHE=()      # "id|prova|esito|dettaglio|registro|secondi"
NO=0
ferma() { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }
registra() { # id prova SI|NO dettaglio registro t0
    local t=$((SECONDS - $6))
    RIGHE+=("$1|$2|$3|$4|$5|${t}")
    [ "$3" = SI ] || NO=$((NO + 1))
    printf '[%s] %-6s %-44s %s  %s\n' "$(date +%T)" "$1" "$2" "$3" "$4"
}
ultima_riga() { { grep -v '^[[:space:]]*$' "$1" || true; } | tail -n 1; }
enforcing_in() { # file...  -> 0 se c'e' "SELinux: Enforcing" e non c'e' "SELinux: Permissive"
    grep -qh 'SELinux: Enforcing' "$@" 2>/dev/null && ! grep -qhi 'SELinux: Permissive' "$@" 2>/dev/null
}

# Esegue un comando e giudica dall'ultima riga e (se richiesto) da SELinux nello stesso registro.
prova() { # id nome regex_ultima_riga controlla_selinux(0/1) timeout comando...
    local id=$1 nome=$2 re=$3 enf=$4 to=$5 t0=$SECONDS lg esito=SI det
    shift 5
    lg=$D/$id.log
    echo "== $id $nome ($(date +%T))"
    timeout "$to" "$@" >"$lg" 2>&1 || true
    det=$(ultima_riga "$lg" | cut -c1-120)
    grep -qE "$re" <<<"$det" || esito=NO
    if [ "$enf" -eq 1 ] && ! enforcing_in "$lg"; then
        esito=NO; det="$det; SELinux non Enforcing nel registro"
    fi
    ferma
    registra "$id" "$nome" "$esito" "$det" "$lg" "$t0"
}

echo "=== check-capitolo-1.sh: prodotti $PRODOTTI, inizio $(date '+%F %T') ==="
echo "Registri in $D"
ferma

# ---- 0: le copie in uso coincidono con il progetto (contenuti, non date)
t0=$SECONDS
echo "== 0 copie di lavoro = copia del progetto ($(date +%T))"
if [ -f "$LAVORO/progetto/.versione" ]; then echo "progetto/.versione: $(cat "$LAVORO/progetto/.versione")"; fi
timeout 600 "$LAVORO/script/sincronizza.sh" --verifica >"$D/0-copie.log" 2>&1 || true
det=$(ultima_riga "$D/0-copie.log" | cut -c1-140)
if [ "$det" = "COPIE: SI" ]; then
    registra 0 "copie in uso = copia del progetto (sincronizza.sh --verifica)" SI "$det" "$D/0-copie.log" "$t0"
else
    registra 0 "copie in uso = copia del progetto (sincronizza.sh --verifica)" NO "$det; differenze in 0-copie.log" "$D/0-copie.log" "$t0"
fi

# ---- 1.1 e 1.2: un solo avvio, cinque minuti di stabilita'
echo "== 1.1/1.2 avvio e stabilita' ($(date +%T))"
t0=$SECONDS
lg=$D/1.1-avvio.log
timeout 450 "$BANCO" "$PRODOTTI" 300 >"$lg" 2>&1 || true
det=$(ultima_riga "$lg")
if grep -q '^AVVIO: SI' <<<"$det" && enforcing_in "$lg" && grep -q 'In primo piano:.*launcher' "$lg"; then
    base=SI; extra=""
else
    base=NO; extra="avvio: $det"
fi
if [ "$base" = SI ]; then
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    sleep 4
    "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    pid_di() { sh "pidof $1" 2>/dev/null | awk '{print $1}'; }
    primo_piano() { sh "dumpsys activity activities" | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ /]*\)\/.*/\1/p' | head -n 1; }
    pk=$(primo_piano); ss0=$(pid_di system_server); lau0=$([ -n "$pk" ] && pid_di "$pk" || true)
    {
        echo "impronta: $(sh getprop ro.build.fingerprint)"
        echo "vulkan: $(sh getprop ro.hardware.vulkan)"
        echo "uname: $(sh 'uname -r; uname -v')"
        echo "getenforce: $(sh getenforce)"
        echo "primo piano: $pk; system_server=$ss0; launcher=$lau0"
    } >"$D/1.1-proprieta.txt"
    cat "$D/1.1-proprieta.txt"
    echo "attesa di stabilita': ${STABILITA}s"
    sleep "$STABILITA"
    pk1=$(primo_piano); ss1=$(pid_di system_server); lau1=$([ -n "$pk1" ] && pid_di "$pk1" || true)
    echo "dopo: primo piano: $pk1; system_server=$ss1; launcher=$lau1" | tee -a "$D/1.1-proprieta.txt"
    timeout 120 "$ADB" -s "$SERIALE" logcat -b all -d >"$D/1.1-logcat.txt" 2>&1 || true
    timeout 60 "$ADB" -s "$SERIALE" shell dmesg >"$D/1.1-dmesg.txt" 2>&1 || true
    crash=$(grep -c -E "FATAL EXCEPTION|ANR in|WATCHDOG KILLING" "$D/1.1-logcat.txt" || true)
    problemi=()
    grep -q 'AOSP/chuwiandroid_x86_64' "$D/1.1-proprieta.txt" || problemi+=("impronta non AOSP/chuwiandroid_x86_64 (nome neutro, R-I1)")
    grep -q '^vulkan: pastel' "$D/1.1-proprieta.txt" || problemi+=("driver Vulkan non pastel")
    grep -q '^getenforce: Enforcing' "$D/1.1-proprieta.txt" || problemi+=("getenforce non Enforcing")
    [ -n "$ss0" ] && [ "$ss0" = "$ss1" ] || problemi+=("system_server ha cambiato pid ($ss0 -> $ss1)")
    case "$pk" in *launcher*) ;; *) problemi+=("primo piano non e' il launcher ($pk)") ;; esac
    [ -n "$lau0" ] && [ "$lau0" = "$lau1" ] || problemi+=("il launcher ha cambiato pid ($lau0 -> $lau1)")
    [ "$crash" -eq 0 ] || problemi+=("$crash crash/ANR/watchdog")
    if [ "${#problemi[@]}" -eq 0 ]; then
        registra 1.1 "device tree e banco: avvio, 5 minuti, impronta" SI "AVVIO: SI, $STABILITA s stabili, 0 crash/ANR/watchdog, Enforcing" "$D/1.1-avvio.log" "$t0"
    else
        registra 1.1 "device tree e banco: avvio, 5 minuti, impronta" NO "${problemi[*]}" "$D/1.1-avvio.log" "$t0"
    fi
    # ---- 1.2
    t1=$SECONDS
    problemi=()
    uname_r=$(sed -n 's/^uname: //p' "$D/1.1-proprieta.txt" | head -n 1)
    case "$uname_r" in 7.3.0-aosp-live*) ;; *) problemi+=("kernel in esecuzione '$uname_r'") ;; esac
    if [ -f "$LAVORO/kernel/out/include/config/kernel.release" ]; then
        [ "$(cat "$LAVORO/kernel/out/include/config/kernel.release")" = "$uname_r" ] || problemi+=("kernel diverso da kernel/out (kernel.release)")
    fi
    "$LAVORO/kernel/controlla-config.sh" "$CONFIG_KERNEL" >"$D/1.2-config.log" 2>&1 || true
    [ "$(ultima_riga "$D/1.2-config.log")" = "CONFIG: OK" ] || problemi+=("$(ultima_riga "$D/1.2-config.log")")
    addtid=$(grep -c 'AddTidToCgroup failed' "$D/1.1-logcat.txt" || true)
    psi=$(grep -c -E 'Failed to register psi trigger|libpsi.*write failed' "$D/1.1-logcat.txt" || true)
    # programmi BPF non caricati, tolti i messaggi accettati: UprobeStatsBpfLoad (anche con il 6.12),
    # fuse-bpf (fuseMedia), avviso sulla versione del kernel non LTS di NetBpfLoad
    bpf=$(grep -E ' E (NetBpfLoad|BpfLoader|BpfLoader-rs|[A-Za-z]*BpfLoad)[ :]' "$D/1.1-logcat.txt" | grep -v -E 'UprobeStatsBpfLoad|fuseMedia|Unsupported kernel version' | wc -l)
    echo "AddTidToCgroup falliti: $addtid; trigger PSI falliti: $psi; programmi BPF non caricati (fuori dagli accettati): $bpf" | tee "$D/1.2-contatori.txt"
    [ "$addtid" -eq 0 ] || problemi+=("$addtid AddTidToCgroup falliti")
    [ "$psi" -eq 0 ] || problemi+=("$psi trigger PSI falliti")
    [ "$bpf" -eq 0 ] || problemi+=("$bpf errori BPF non accettati")
    if [ "${#problemi[@]}" -eq 0 ]; then
        registra 1.2 "kernel: $uname_r, CONFIG: OK, contatori a zero" SI "addtid=0 psi=0 bpf=0" "$D/1.2-config.log" "$t1"
    else
        registra 1.2 "kernel nostro: config e registro" NO "${problemi[*]}" "$D/1.2-config.log" "$t1"
    fi
else
    registra 1.1 "device tree e banco: avvio, 5 minuti, impronta" NO "$extra" "$D/1.1-avvio.log" "$t0"
    registra 1.2 "kernel nostro: config e registro" NO "non provato (avvio fallito)" "$D/1.1-avvio.log" "$SECONDS"
fi
ferma

# ---- 1.3
prova 1.3 "moduli e firmware (moduli-automatici.sh)" '^MODULI: SI' 1 1200 bash "$PROVE/moduli-automatici.sh" "$PRODOTTI"

# ---- 1.4
t0=$SECONDS
echo "== 1.4 immagine UEFI ($(date +%T))"
timeout 900 bash "$LAVORO/progetto/avvio/immagine-da-prodotti.sh" "$PRODOTTI" "$IMG" --console-seriale >"$D/1.4-immagine.log" 2>&1 || true
det=$(ultima_riga "$D/1.4-immagine.log" | cut -c1-120)
if grep -q '^IMMAGINE: OK' <<<"$det" && grep -q 'androidboot.selinux=enforcing' "$D/1.4-immagine.log"; then
    registra 1.4a "immagine disco UEFI (immagine-da-prodotti.sh)" SI "$det" "$D/1.4-immagine.log" "$t0"
    for tipo in nvme usb; do
        t1=$SECONDS
        echo "== 1.4 UEFI da disco $tipo ($(date +%T))"
        QEMU_DISCO_TIPO=$tipo timeout 450 "$BANCO" --disco "$IMG" --uefi 300 >"$D/1.4-uefi-$tipo.log" 2>&1 || true
        det=$(ultima_riga "$D/1.4-uefi-$tipo.log")
        if grep -q '^AVVIO: SI' <<<"$det" && enforcing_in "$D/1.4-uefi-$tipo.log" && grep -q 'In primo piano:.*launcher' "$D/1.4-uefi-$tipo.log"; then
            registra "1.4-$tipo" "avvio UEFI da disco $tipo" SI "AVVIO: SI, launcher, Enforcing" "$D/1.4-uefi-$tipo.log" "$t1"
        else
            registra "1.4-$tipo" "avvio UEFI da disco $tipo" NO "$det" "$D/1.4-uefi-$tipo.log" "$t1"
        fi
        ferma
    done
else
    registra 1.4a "immagine disco UEFI (immagine-da-prodotti.sh)" NO "$det" "$D/1.4-immagine.log" "$t0"
    registra 1.4-nvme "avvio UEFI da disco nvme" NO "non provato (immagine non costruita)" "$D/1.4-immagine.log" "$SECONDS"
    registra 1.4-usb "avvio UEFI da disco usb" NO "non provato (immagine non costruita)" "$D/1.4-immagine.log" "$SECONDS"
fi

# ---- 1.5 (parte senza scheda vera)
grafica() { # caso  (variabili in ambiente: PRODOTTI, DISCO)
    local caso=$1 t0=$SECONDS det esito=SI dir lg
    lg=$D/1.5-grafica-$caso.log
    echo "== 1.5 prova-grafica-qemu.sh $caso ($(date +%T))"
    PRODOTTI=$PRODOTTI timeout 1500 bash "$LAVORO/progetto/grafica/prove/prova-grafica-qemu.sh" "$caso" "$STABILITA" 300 >"$lg" 2>&1 || true
    det=$(ultima_riga "$lg" | cut -c1-120)
    grep -q "^PROVA GRAFICA $caso: SI" <<<"$det" || esito=NO
    dir=$(ls -1dt "$LOG"/prova-grafica-"$caso"-* 2>/dev/null | head -n 1 || true)
    if [ -n "$dir" ] && ! enforcing_in "$dir/avvio.txt"; then esito=NO; det="$det; SELinux non Enforcing"; fi
    [ -z "$dir" ] || echo "registri della prova: $dir" >>"$lg"
    ferma
    registra "1.5-$caso" "grafica in QEMU: $caso" "$esito" "$det" "$lg" "$t0"
}
grafica virtio
grafica std
grafica forza
grafica nessuna
if [ -f "$IMG" ]; then DISCO=$IMG grafica simpledrm; else registra 1.5-simpledrm "grafica in QEMU: simpledrm (UEFI)" NO "immagine UEFI assente" "$D/1.4-immagine.log" "$SECONDS"; fi
prova 1.5-scelta "scelta del driver (prova-scelta.sh)" '^PROVA SCELTA: SI' 0 600 bash "$LAVORO/progetto/grafica/prove/prova-scelta.sh"

# ---- 1.6
prova 1.6-pacchetti "elenco pacchetti approvato (controllo-pacchetti.sh)" '^PACCHETTI: SI' 0 900 bash "$PROVE/controllo-pacchetti.sh" --richiedi-approvato "$PRODOTTI"
prova 1.6-misure "tre misure (misure-gate.sh)" '^MISURE: immagine=' 1 1800 bash "$PROVE/misure-gate.sh" --prodotti "$PRODOTTI"

# ---- prova-esc e prova-codec sullo stesso avvio
t0=$SECONDS
echo "== extra: prova-esc e prova-codec ($(date +%T))"
timeout 450 "$BANCO" "$PRODOTTI" 300 >"$D/extra-avvio.log" 2>&1 || true
if grep -q '^AVVIO: SI' <(ultima_riga "$D/extra-avvio.log"); then
    t1=$SECONDS
    timeout 600 bash "$PROVE/prova-esc.sh" --prodotti "$PRODOTTI" >"$D/extra-esc.log" 2>&1 || true
    det=$(ultima_riga "$D/extra-esc.log")
    if [ "$det" = "ESC: SI" ] && grep -q '^SELinux: Enforcing' "$D/extra-esc.log"; then
        registra extra-esc "tasto Esc (prova-esc.sh)" SI "ESC: SI, Enforcing" "$D/extra-esc.log" "$t1"
    else
        registra extra-esc "tasto Esc (prova-esc.sh)" NO "$det" "$D/extra-esc.log" "$t1"
    fi
    t1=$SECONDS
    timeout 900 bash "$PROVE/prova-codec.sh" --fps-min 15 >"$D/extra-codec.log" 2>&1 || true
    det=$(ultima_riga "$D/extra-codec.log")
    if grep -q '^CODEC: SI' <<<"$det"; then
        registra extra-codec "codec e registrazione (prova-codec.sh, 15 fps con grafica software)" SI "$det" "$D/extra-codec.log" "$t1"
    else
        registra extra-codec "codec e registrazione (prova-codec.sh)" NO "$det" "$D/extra-codec.log" "$t1"
    fi
else
    registra extra-esc "tasto Esc (prova-esc.sh)" NO "avvio fallito: $(ultima_riga "$D/extra-avvio.log")" "$D/extra-avvio.log" "$t0"
    registra extra-codec "codec (prova-codec.sh)" NO "avvio fallito" "$D/extra-avvio.log" "$t0"
fi
ferma

# ---- tabella e verdetto
durata=$((SECONDS - inizio))
echo
echo "=== TABELLA: prova -> esito -> registro (prodotti $PRODOTTI) ==="
printf '%-14s | %-62s | %-4s | %5s | %s\n' "id" "prova" "esito" "sec" "registro"
for r in "${RIGHE[@]}"; do
    IFS='|' read -r id nome esito det reg sec <<<"$r"
    printf '%-14s | %-62s | %-4s | %5s | %s\n' "$id" "$nome" "$esito" "$sec" "$reg"
    [ "$esito" = SI ] || echo "                 -> $det"
done
printf 'Tempo totale: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
echo "Prova con la RX 6800 (serve sudo, la lancia l'utente), dopo aver controllato che Remotix non la usi:"
echo "  sudo bash $PROVE/scheda-vera-prepara.sh <BDF>   poi   $PROVE/scheda-vera-avvia.sh <BDF> --prodotti $PRODOTTI"
echo "  poi grafica/prove/prova-scheda-vera.sh (vedi grafica/LEGGIMI.md); a fine prova scheda-vera-prepara.sh --ripristina"
echo "FINITO OK" >"$STATO"
trap - EXIT
if [ "$NO" -eq 0 ]; then
    echo "CHECK CAPITOLO 1: SI"
else
    echo "CHECK CAPITOLO 1: NO ($NO prove non superate)"
    exit 1
fi
