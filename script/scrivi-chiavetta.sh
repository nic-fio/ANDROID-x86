#!/usr/bin/env bash
# Scrittura della chiavetta (fase 2.3): scrive l'immagine live su una chiavetta reale, la
# rilegge dal dispositivo e confronta l'impronta sha256 dei soli byte dell'immagine.
# Gira sul tablet (Debian), unica eccezione alla regola "sul tablet solo testo": scrivere una
# chiavetta e' leggero. L'immagine puo' essere un file locale oppure arrivare dal server via ssh
# in streaming (--dal-server), senza salvarla sul tablet.
# Ultima riga: "CHIAVETTA: SI" oppure "CHIAVETTA: NO (<motivo>)". Uscita 0 = si, 1 = no, 2 = uso errato.
# Sicurezza: vedi --help. Lo script non scrive mai su una destinazione che non abbia superato i controlli.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # blockdev, sgdisk stanno li', e non sempre nel PATH di un utente normale

NOME=scrivi-chiavetta
SYS=${CHUWI_SYSFS:-/sys}                    # solo per le prove: sysfs finto
DEVDIR=${CHUWI_DEV:-/dev}                   # solo per le prove
MOUNTS=${CHUWI_MOUNTS:-/proc/self/mounts}   # solo per le prove
SWAPS=${CHUWI_SWAPS:-/proc/swaps}           # solo per le prove
SSH=${CHUWI_SSH:-ssh}                       # solo per le prove (ssh finto)
SERVER_PREDEFINITO=nicfio@192.168.0.2
BS=4M
PUNTI_SMONTABILI=(/media /run/media /mnt)

if [[ -n ${CHUWI_LOG:-} ]]; then LOG=$CHUWI_LOG
elif [[ -d /media/CHUWI-ANDROID/log && -w /media/CHUWI-ANDROID/log ]]; then LOG=/media/CHUWI-ANDROID/log
else LOG=$HOME/chuwi-log; fi
STATO=$LOG/$NOME.stato
REG=$LOG/$NOME-$(date +%Y%m%d-%H%M%S).log

usage() {
    cat <<'EOF'
uso: scrivi-chiavetta.sh IMMAGINE DISPOSITIVO [opzioni]
     scrivi-chiavetta.sh --dal-server PERCORSO DISPOSITIVO [opzioni]
     scrivi-chiavetta.sh --elenca
     scrivi-chiavetta.sh --stato | --help

Scrive l'immagine live (immagine disco con GPT, p. es. quella di avvio/crea-immagine.sh) su una
chiavetta, poi la rilegge e confronta l'impronta sha256 dei soli byte dell'immagine.
Ultima riga: "CHIAVETTA: SI" oppure "CHIAVETTA: NO (motivo)".

Origine dell'immagine (una delle due):
  IMMAGINE               file locale
  --dal-server PERCORSO  file sul server (p. es. /media/CHUWI-ANDROID/lavoro/.../live.img),
                         letto via ssh in streaming: nulla viene salvato sul tablet. Dimensione e
                         impronta di riferimento si calcolano sul server; la rilettura e' locale.
  --server UTENTE@HOST   server per --dal-server (predefinito nicfio@192.168.0.2)

DISPOSITIVO: disco intero, p. es. sdb o /dev/sdb. Si veda --elenca.

Controlli di sicurezza (tutti obbligatori, il rifiuto e' definitivo):
  - solo un disco INTERO (mai una partizione) che sia rimovibile (/sys/block/<d>/removable = 1)
    oppure collegato via USB (percorso del dispositivo in sysfs sotto un controller usbN);
  - mai nvme*, mmcblk* (eMMC e lettori interni), loop, ram, dm, md, sr...;
  - mai il disco che ospita / o che ha qualcosa montato fuori da /media, /run/media, /mnt;
    mai un disco con swap attivo; mai il disco che contiene il file immagine;
  - le partizioni della chiavetta montate sotto /media, /run/media, /mnt (automontaggio) vengono
    smontate prima di scrivere (solo quelle della chiavetta);
  - l'immagine non deve superare la capacita' del disco;
  - viene mostrato modello, dimensione e bus, e si chiede di scrivere il nome del dispositivo
    (saltabile solo con --si-sono-sicuro).
La scrittura cancella tutto il contenuto della chiavetta.

Scrittura: dd (bs 4M, conv=fsync, avanzamento), poi sync, blockdev --flushbufs e svuotamento della
cache (drop_caches), poi rilettura dal dispositivo dei soli byte dell'immagine e confronto.
Serve root per scrivere e rileggere: lo script usa sudo solo per quei comandi (lo lancia l'utente,
che inserisce la propria password).

GPT di riserva: se la chiavetta e' piu' grande dell'immagine, DOPO la verifica la GPT viene
spostata in fondo al disco con "sgdisk -e" (se sgdisk c'e'; --non-correggi-gpt per saltare).
La verifica riguarda quindi i byte scritti PRIMA della correzione: sgdisk modifica l'intestazione
primaria (LBA 1: indirizzo della GPT di riserva e CRC) e scrive la copia di riserva in fondo al
disco, per cui una rilettura successiva non avrebbe piu' l'impronta dell'immagine.
Un errore di sgdisk e' solo un avviso: l'esito dipende dalla verifica.

Opzioni:
  --elenca               mostra i dischi candidati (solo rimovibili o USB) e basta
  --si-sono-sicuro       salta la richiesta di conferma
  --non-correggi-gpt     non sposta la GPT di riserva
  --prova-su-file FILE   destinazione = un file (creato se manca, non si tronca), senza i controlli
                         del disco e senza sudo: per le prove in isolamento
  --stato                stampa la riga di stato dell'ultima esecuzione
  -h, --help             mostra questo aiuto

Registro: cartella log/ del progetto se esiste e si puo' scrivere, altrimenti ~/chuwi-log/
(file scrivi-chiavetta-<data>.log, con le impronte). Stato: IN CORSO | FINITO OK | FALLITO: <motivo>.
EOF
}

errore_uso() { echo "scrivi-chiavetta.sh: $1" >&2; echo "prova: scrivi-chiavetta.sh --help" >&2; exit 2; }

log() { mkdir -p "$LOG"; printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$REG" >&2; }

# ---------- elenco e controlli del disco ----------

nome_blocco() { local p; p=$(readlink -f "$1"); echo "${p##*/}"; }

bus_di() { # nome disco -> usb | sata | mmc | nvme | altro
    local p; p=$(readlink -f "$SYS/block/$1" 2>/dev/null || true)
    if [[ $p =~ /usb[0-9]+/ ]]; then echo usb
    elif [[ $p == */ata[0-9]*/* ]]; then echo sata
    elif [[ $p == */mmc* ]]; then echo mmc
    elif [[ $p == */nvme/* || $1 == nvme* ]]; then echo nvme
    else echo altro; fi
}

dischi_sotto() { # nome di blocco (disco o partizione) -> nomi dei dischi interi sottostanti
    local n=$1 s r
    if [[ -d $SYS/block/$n ]]; then
        if [[ -d $SYS/block/$n/slaves ]] && compgen -G "$SYS/block/$n/slaves/*" >/dev/null; then
            for s in "$SYS/block/$n/slaves/"*; do dischi_sotto "${s##*/}"; done
        else echo "$n"; fi
    elif [[ -e $SYS/class/block/$n ]]; then
        r=$(readlink -f "$SYS/class/block/$n"); r=${r%/*}; echo "${r##*/}"
    fi
}

dischi_di_sorgente() { # sorgente di montaggio -> dischi interi (vuoto se non e' un dispositivo)
    local src=$1
    [[ $src == /dev/* ]] || return 0
    dischi_sotto "$(nome_blocco "$src")"
}

smonta_ok() {
    local m=$1 p
    for p in "${PUNTI_SMONTABILI[@]}"; do
        if [[ $m == "$p" || $m == "$p"/* ]]; then return 0; fi
    done
    return 1
}

# Ritorna 1 e riempie MOTIVO se il disco non e' accettabile; riempie DA_SMONTARE con i punti di montaggio.
controlla_disco() {
    local d=$1 rem usb src mp resto dd_ s radice_trovata=0
    MOTIVO=""; DA_SMONTARE=()
    case $d in
        nvme*|mmcblk*) MOTIVO="$d e' un disco interno (NVMe/eMMC/lettore interno): mai"; return 1;;
        loop*|ram*|zram*|dm-*|md*|nbd*|sr*|fd*) MOTIVO="$d non e' una chiavetta"; return 1;;
    esac
    if [[ ! -d $SYS/block/$d ]]; then
        if [[ -e $SYS/class/block/$d ]]; then MOTIVO="$d e' una partizione, non un disco intero"
        else MOTIVO="$d non e' un dispositivo a blocchi conosciuto"; fi
        return 1
    fi
    rem=$(cat "$SYS/block/$d/removable" 2>/dev/null || echo 0)
    usb=no; if [[ $(bus_di "$d") == usb ]]; then usb=si; fi
    if [[ $rem != 1 && $usb != si ]]; then MOTIVO="$d non e' rimovibile ne' collegato via USB"; return 1; fi
    if [[ $(cat "$SYS/block/$d/size" 2>/dev/null || echo 0) -le 0 ]]; then
        MOTIVO="$d ha dimensione zero (nessun supporto inserito?)"; return 1
    fi
    while read -r src mp resto; do
        # radice in RAM (rootfs, tmpfs, ramfs: p. es. il server di compilazione): / non sta su nessun disco
        if [[ $mp == / && $src != /dev/* ]]; then
            case ${resto%% *} in rootfs|tmpfs|ramfs) radice_trovata=1;; esac
        fi
        [[ $src == /dev/* ]] || continue
        mp=$(printf '%b' "$mp")
        dd_=$(dischi_di_sorgente "$src")
        if [[ $mp == / ]]; then
            radice_trovata=1
            if [[ -z $dd_ ]]; then MOTIVO="non riesco a stabilire il disco di /"; return 1; fi
        fi
        for s in $dd_; do
            [[ $s == "$d" ]] || continue
            if [[ $mp == / ]]; then MOTIVO="$d ospita / (il sistema in uso)"; return 1; fi
            if smonta_ok "$mp"; then DA_SMONTARE+=("$mp")
            else MOTIVO="$d ha qualcosa montato in $mp (fuori da ${PUNTI_SMONTABILI[*]}): rifiuto"; return 1; fi
        done
    done <"$MOUNTS"
    if [[ $radice_trovata != 1 ]]; then MOTIVO="non trovo / fra i montaggi: non posso escludere che sia $d"; return 1; fi
    if [[ -r $SWAPS ]]; then
        while read -r src resto; do
            [[ $src == /dev/* ]] || continue
            for s in $(dischi_di_sorgente "$src"); do
                if [[ $s == "$d" ]]; then MOTIVO="$d ha uno swap attivo ($src)"; return 1; fi
            done
        done < <(tail -n +2 "$SWAPS")
    fi
    return 0
}

descrivi_disco() { # nome -> "modello, dimensione, bus"
    local d=$1 mod size
    mod=$(printf '%s %s' "$(cat "$SYS/block/$d/device/vendor" 2>/dev/null || true)" \
                         "$(cat "$SYS/block/$d/device/model" 2>/dev/null || true)" | tr -s ' ')
    if [[ -z ${mod// /} ]]; then mod="(modello sconosciuto)"; fi
    size=$(( $(cat "$SYS/block/$d/size") * 512 ))
    printf '%s, %s (%d byte), bus %s, rimovibile=%s' "$mod" \
        "$(numfmt --to=iec --suffix=B "$size" 2>/dev/null || echo "$size B")" \
        "$size" "$(bus_di "$d")" "$(cat "$SYS/block/$d/removable" 2>/dev/null || echo ?)"
}

elenca() {
    local b d trovati=0
    echo "Dischi candidati (solo rimovibili o USB; nessuno e' stato modificato):"
    for b in "$SYS"/block/*; do
        [[ -e $b ]] || continue
        d=${b##*/}
        case $d in nvme*|mmcblk*|loop*|ram*|zram*|dm-*|md*|nbd*|sr*|fd*) continue;; esac
        if controlla_disco "$d"; then
            printf '  /dev/%-8s %s' "$d" "$(descrivi_disco "$d")"
            if [[ ${#DA_SMONTARE[@]} -gt 0 ]]; then printf ' [montato: %s]' "${DA_SMONTARE[*]}"; fi
            echo; trovati=1
        elif [[ $(cat "$b/removable" 2>/dev/null || echo 0) == 1 || $(bus_di "$d") == usb ]]; then
            printf '  /dev/%-8s NON UTILIZZABILE: %s\n' "$d" "$MOTIVO"; trovati=1
        fi
    done
    if [[ $trovati != 1 ]]; then echo "  (nessuno: inserisci la chiavetta e riprova)"; fi
}

# ---------- argomenti ----------

DAL_SERVER=""; SERVER=$SERVER_PREDEFINITO; SICURO=0; CORREGGI=1
PROVA_FILE=""; SOLO_CONTROLLO=""; ALTERA_OFFSET=""; POS=()
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help) usage; exit 0;;
        --stato) cat "$STATO" 2>/dev/null || echo "nessuna esecuzione registrata"; exit 0;;
        --elenca) elenca; exit 0;;
        --dal-server) [[ $# -ge 2 ]] || errore_uso "--dal-server vuole un percorso"; DAL_SERVER=$2; shift 2;;
        --server) [[ $# -ge 2 ]] || errore_uso "--server vuole utente@host"; SERVER=$2; shift 2;;
        --si-sono-sicuro) SICURO=1; shift;;
        --non-correggi-gpt) CORREGGI=0; shift;;
        --prova-su-file) [[ $# -ge 2 ]] || errore_uso "--prova-su-file vuole un file"; PROVA_FILE=$2; shift 2;;
        --solo-controllo) [[ $# -ge 2 ]] || errore_uso "--solo-controllo vuole un nome"; SOLO_CONTROLLO=$2; shift 2;;  # nascosta: prova dei controlli
        --altera-dopo-scrittura) [[ $# -ge 2 ]] || errore_uso "manca l'offset"; ALTERA_OFFSET=$2; shift 2;;          # nascosta: aggancio di prova
        -*) errore_uso "opzione sconosciuta: $1";;
        *) POS+=("$1"); shift;;
    esac
done

if [[ -n $SOLO_CONTROLLO ]]; then
    d=${SOLO_CONTROLLO#/dev/}
    if controlla_disco "$d"; then echo "ACCETTATO: $d"; exit 0; else echo "RIFIUTATO: $d ($MOTIVO)"; exit 1; fi
fi

IMMAGINE=""; DEST_ARG=""
if [[ -n $DAL_SERVER ]]; then
    if [[ -n $PROVA_FILE ]]; then [[ ${#POS[@]} -eq 0 ]] || errore_uso "argomenti in piu'"
    else [[ ${#POS[@]} -eq 1 ]] || errore_uso "con --dal-server serve solo il DISPOSITIVO"; DEST_ARG=${POS[0]}; fi
else
    if [[ -n $PROVA_FILE ]]; then [[ ${#POS[@]} -eq 1 ]] || errore_uso "serve l'IMMAGINE (o --dal-server)"; IMMAGINE=${POS[0]}
    else [[ ${#POS[@]} -eq 2 ]] || errore_uso "servono IMMAGINE e DISPOSITIVO"; IMMAGINE=${POS[0]}; DEST_ARG=${POS[1]}; fi
    [[ -f $IMMAGINE ]] || errore_uso "immagine non trovata: $IMMAGINE"
fi
if [[ -n $ALTERA_OFFSET && -z $PROVA_FILE ]]; then errore_uso "--altera-dopo-scrittura solo con --prova-su-file"; fi

mkdir -p "$LOG"
echo "IN CORSO" >"$STATO"
fine() { # fine SI|NO "motivo"
    trap - ERR
    if [[ $1 == SI ]]; then echo "FINITO OK" >"$STATO"; log "CHIAVETTA: SI"; echo "CHIAVETTA: SI"; exit 0
    else echo "FALLITO: $2" >"$STATO"; log "CHIAVETTA: NO ($2)"; echo "CHIAVETTA: NO ($2)"; exit 1; fi
}
trap 'fine NO "errore inatteso alla riga $LINENO"' ERR

if [[ $EUID -eq 0 || -n $PROVA_FILE || -n ${CHUWI_SENZA_SUDO:-} ]]; then SUDO=(); else SUDO=(sudo); fi  # CHUWI_SENZA_SUDO: solo prove

# ---------- origine: dimensione e impronta di riferimento ----------

SSHCMD=(); q=""
if [[ -n $DAL_SERVER ]]; then
    CTL=$(mktemp -d)
    trap '"$SSH" -O exit -o ControlPath="$CTL/c" "$SERVER" >/dev/null 2>&1 || true; rm -rf "$CTL"' EXIT
    SSHCMD=("$SSH" -o ControlMaster=auto -o ControlPath="$CTL/c" -o ControlPersist=120 "$SERVER")
    q=$(printf '%q' "$DAL_SERVER")
    log "origine: $SERVER:$DAL_SERVER (streaming); calcolo dimensione e impronta sul server"
    ris=$("${SSHCMD[@]}" "stat -c %s -- $q && sha256sum -- $q") || fine NO "lettura dell'immagine sul server fallita"
    DIM=$(echo "$ris" | sed -n 1p); RIF=$(echo "$ris" | sed -n 2p | cut -d' ' -f1)
else
    log "origine: file locale $IMMAGINE; calcolo l'impronta"
    DIM=$(stat -c %s -- "$IMMAGINE"); RIF=$(sha256sum -- "$IMMAGINE" | cut -d' ' -f1)
fi
[[ $DIM =~ ^[0-9]+$ && $DIM -gt 0 && $RIF =~ ^[0-9a-f]{64}$ ]] || fine NO "dimensione o impronta di riferimento non valide"
log "immagine: $DIM byte, sha256 $RIF"

produci() { # scrive l'immagine sullo standard output
    if [[ -n $DAL_SERVER ]]; then "${SSHCMD[@]}" "cat -- $q"; else cat -- "$IMMAGINE"; fi
}

# ---------- destinazione ----------

d=""
if [[ -n $PROVA_FILE ]]; then
    DEST=$PROVA_FILE
    [[ -e $DEST ]] || : >"$DEST"
    log "destinazione di PROVA: file $DEST (controlli del disco saltati)"
else
    d=${DEST_ARG#/dev/}; d=${d%/}
    [[ $d =~ ^[A-Za-z0-9_-]+$ ]] || fine NO "nome di dispositivo non valido: $DEST_ARG"
    DEST=$DEVDIR/$d
    if [[ -z ${CHUWI_SYSFS:-} && ! -b $DEST ]]; then fine NO "$DEST non e' un dispositivo a blocchi"; fi
    controlla_disco "$d" || fine NO "$MOTIVO"
    if [[ -n $IMMAGINE ]]; then  # l'immagine locale non deve stare sul disco di destinazione
        sorg=$(df --output=source -- "$IMMAGINE" 2>/dev/null | tail -n 1 || true)
        for s in $(dischi_di_sorgente "$sorg"); do
            if [[ $s == "$d" ]]; then fine NO "il file immagine sta sul disco di destinazione"; fi
        done
    fi
    CAP=$(( $(cat "$SYS/block/$d/size") * 512 ))
    (( DIM <= CAP )) || fine NO "l'immagine ($DIM byte) e' piu' grande del disco ($CAP byte)"
    log "destinazione: $DEST - $(descrivi_disco "$d")"
    if [[ $SICURO != 1 ]]; then
        echo
        echo "ATTENZIONE: tutto il contenuto di $DEST verra' CANCELLATO."
        echo "  $(descrivi_disco "$d")"
        if [[ ${#DA_SMONTARE[@]} -gt 0 ]]; then echo "  montato in: ${DA_SMONTARE[*]} (verra' smontato)"; fi
        printf 'Per confermare scrivi il nome del dispositivo (%s): ' "$d"
        read -r risposta || risposta=""
        [[ $risposta == "$d" ]] || fine NO "conferma non data"
    fi
    if [[ ${#SUDO[@]} -gt 0 ]]; then
        log "serve sudo per scrivere: inserisci la password se richiesta"
        sudo -v || fine NO "sudo non disponibile"
    fi
    for mp in "${DA_SMONTARE[@]}"; do
        log "smonto $mp"
        "${SUDO[@]}" umount -- "$mp" || fine NO "non riesco a smontare $mp"
    done
fi

# ---------- scrittura ----------

OPT_DD=(bs=$BS iflag=fullblock conv=fsync status=progress)
if [[ -n $PROVA_FILE ]]; then OPT_DD=(bs=$BS iflag=fullblock conv=fsync,notrunc status=progress); fi
log "scrittura in corso (dd $BS, conv=fsync)"
if ! produci | "${SUDO[@]}" dd of="$DEST" "${OPT_DD[@]}" 2> >(tee -a "$REG" >&2); then
    fine NO "scrittura fallita (origine o dd)"
fi
echo >&2
log "sync"
sync
if [[ -z $PROVA_FILE ]]; then
    "${SUDO[@]}" blockdev --flushbufs "$DEST" || log "avviso: blockdev --flushbufs non riuscito"
    echo 3 | "${SUDO[@]}" tee /proc/sys/vm/drop_caches >/dev/null || log "avviso: drop_caches non riuscito (rilettura forse dalla cache)"
elif [[ -n $ALTERA_OFFSET ]]; then
    # aggancio di prova: altera un byte della destinazione dopo la scrittura, prima della rilettura
    log "AGGANCIO DI PROVA: altero il byte $ALTERA_OFFSET di $DEST"
    printf 'Z' | dd of="$DEST" bs=1 seek="$ALTERA_OFFSET" conv=notrunc status=none
    sync
fi

# ---------- verifica ----------

log "rilettura di $DIM byte da $DEST"
LETTA=$("${SUDO[@]}" head -c "$DIM" -- "$DEST" | sha256sum | cut -d' ' -f1)
log "impronta riferimento: $RIF"
log "impronta riletta:     $LETTA"
[[ $LETTA == "$RIF" ]] || fine NO "impronta diversa dopo la rilettura (la chiavetta non ha i byte dell'immagine)"

# ---------- GPT di riserva (dopo la verifica) ----------

if [[ -z $PROVA_FILE && $CORREGGI == 1 ]]; then
    CAP=$(( $(cat "$SYS/block/$d/size") * 512 ))
    if (( CAP > DIM )); then
        if command -v sgdisk >/dev/null 2>&1; then
            log "chiavetta piu' grande dell'immagine: sposto la GPT di riserva in fondo (sgdisk -e); la verifica sopra riguarda i byte scritti prima di questa correzione"
            "${SUDO[@]}" env PATH="$PATH" sgdisk -e "$DEST" >>"$REG" 2>&1 \
                || log "avviso: sgdisk -e non riuscito (la GPT di riserva resta dov'e'; di norma il firmware avvia lo stesso)"
        else
            log "avviso: sgdisk non trovato, la GPT di riserva non e' stata spostata in fondo al disco"
        fi
    fi
fi
if [[ -z $PROVA_FILE ]]; then log "puoi estrarre la chiavetta (sync gia' fatto)"; fi
fine SI
