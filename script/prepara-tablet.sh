#!/usr/bin/env bash
# Prepara l'immagine per il tablet dopo una build riuscita e lancia tutte le prove, sempre nello stesso modo.
# Da lanciare sul server come utente nicfio (niente root). Si stacca in background e ritorna subito.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
PROGETTO=${PROGETTO:-$LAVORO/progetto} # variabile: copia del progetto da cui prendere le prove (es. un worktree)
NOME=prepara-tablet
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PORTA=5588
CONSEGNA=${CHUWI_CONSEGNA:-false}
VERSIONE=${CHUWI_VERSIONE:-1.0}
AMICI=${CHUWI_IMMAGINE_AMICI:-false} # immagine amici: adb chiuso come nella consegna (con la scatola nera invisibile; senza Diagnostica, Segnalibro e partizione RAPPORTI)
PRODOTTO=chuwiandroid_x86_64
FILE_PRODOTTI="kernel kernel_cmdline.txt product.img ramdisk.img super_empty.img system_dlkm.img system_ext.img system.img vendor.img vendor_ramdisk.img"
FILE_FACOLTATIVI="super.img" # copiati se ci sono (senza super.img il collaudo e avvio-qemu.sh sulla copia non partono)
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$AOSP/$USCITA ;; esac
CARTELLA_OUT=$USCITA/target/product/$PRODOTTO
SELF=$(readlink -f "$0")

usage() {
    cat <<'EOF2'
uso: prepara-tablet.sh [--consegna | --amici] <nome>      (es. tablet-10)
     prepara-tablet.sh --stato
     prepara-tablet.sh --help

Da lanciare sul server dopo una build riuscita. Si stacca in background e ritorna subito.
Lavora in /media/CHUWI-ANDROID/lavoro/<nome> (il nome non deve esistere già):
  1. copia i prodotti da aosp/${OUT_DIR:-out}/target/product/chuwiandroid_x86_64 in prodotti/
     (errore se ne manca uno; super.img e' facoltativo: se manca, avviso e si prosegue; serve al
     collaudo generale e ad avvio-qemu.sh sulla copia, con cp --sparse=always) e scrive SHA256-prodotti.txt;
  2. crea live.img (+ live.img.sha256) e live-seriale.img (con --console-seriale);
  3. lancia in sequenza, mai in parallelo, tutte sulla porta adb 5588 salvo la bluetooth:
     prova-live (live-seriale.img), prova-live-schermo (live-seriale.img: legge il menu dalla
     console seriale), prova-softdep e prova-bluetooth (sulla cartella out, che ha super.img) e
     prova-diagnostica (live-seriale.img: app Diagnostica, rapporto in Download e sulla partizione chuwi-rapporti; solo nello sviluppo);
  4. riepilogo: una riga per prova, sha256 dell'immagine, e ultima riga
     "PREPARA TABLET: SI" oppure "PREPARA TABLET: NO (<prove fallite>)".
--amici (oppure CHUWI_IMMAGINE_AMICI=true): immagine amici con adb chiuso, solo il controllo d'avvio dalla console seriale (F5 di R-F: niente app
Diagnostica, niente riquadro Segnalibro, niente partizione chuwi-rapporti; la scatola nera resta, invisibile, con la sua partizione chuwi-log;
lo script controlla l'elenco dei file installati: crea-immagine-live.sh --amici).
--consegna (oppure CHUWI_CONSEGNA=true nell'ambiente): prepara l'immagine di CONSEGNA, da una build fatta con
CHUWI_CONSEGNA=true (amici, senza Diagnostica, senza scatola nera e senza canale di diagnosi). Differenze: controlla che nei prodotti non ci siano
Diagnostica, ScatolaNera*, overlay del riquadro Segnalibro, servizio della scatola nera e canale di diagnosi; l'immagine si chiama
aosp-live-<versione>.img (versione 1.0, oppure CHUWI_VERSIONE) e non ha le partizioni chuwi-log e chuwi-rapporti
(live/crea-immagine-live.sh --consegna); la prova-diagnostica non gira (l'app non c'e'), e con adb chiuso (consegna e amici) al posto di prova-live, live-schermo, softdep e bluetooth (che entrano con adb e darebbero NO) gira prova-live-seriale (console seriale: sys.boot_completed, nessun avc nostro, disco interno intatto; in consegna anche nessun riferimento a chuwi-log, scatola nera e Diagnostica). L'immagine
con console seriale per le prove resta live-seriale.img, nella stessa variante.
Dentro script/coda-build.sh (che esporta CHUWI_CODA_BUILD=<pid della coda>, controllato: deve essere vivo) il lucchetto di build e' quello del job stesso: il controllo
si salta (insieme a compila.stato: la build e' quella del job, da concatenare con &&) e il lavoro gira in primo piano, cosi' il lucchetto resta tenuto fino alla fine delle prove.
Controlli iniziali: cartella out presente, ultima build finita con FINITO OK (log/compila.stato),
nessuna build in corso o in coda, nessuna VM sulla porta 5588, nome libero.
Le prove usano la copia del progetto in /media/CHUWI-ANDROID/progetto (inviarla prima con invia-progetto.sh), o quella indicata
nella variabile PROGETTO (per esempio il worktree di un ramo di integrazione). Il nome puo' coincidere con la cartella di un worktree
(lavoro/<nome>/progetto): conta solo che lavoro/<nome>/prodotti non esista.
Variabile OUT_DIR come in compila.sh. Uscite delle prove: lavoro/<nome>/prove/<prova>.out
Registro: /media/CHUWI-ANDROID/log/prepara-tablet-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/prepara-tablet.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF2
}

errore_uso() {
    echo "prepara-tablet.sh: $1" >&2
    echo "provare: prepara-tablet.sh --help" >&2
    exit 2
}

fallisci() {
    echo "prepara-tablet.sh: $1" >&2
    exit 1
}

in_corso() { # $1 = file lucchetto
    ! ( exec 8>>"$1"; flock -n 8 ) 2>/dev/null
}

# Dentro coda-build.sh: CHUWI_CODA_BUILD e' il pid della coda (numerico e ancora vivo), non un valore qualunque.
in_coda() {
    [[ "${CHUWI_CODA_BUILD:-}" =~ ^[0-9]+$ ]] && kill -0 "$CHUWI_CODA_BUILD" 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna preparazione registrata"; fi
    if [ -d "$LOG" ] && in_corso "$LUCCHETTO"; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

porta_occupata() {
    ss -ltn 2>/dev/null | awk -v p=":$PORTA" '$4 ~ p"$" {f=1} END{exit !f}' || pgrep -f "hostfwd=tcp:127.0.0.1:$PORTA-" >/dev/null 2>&1
}

# Variante di consegna: i prodotti non devono contenere Diagnostica, scatola nera, riquadro Segnalibro e relativo overlay.
# Si guarda l'elenco dei file installati della build (installed-files*.txt) e le immagini erofs/ext4 non si aprono.
controlla_consegna() { # $1 = cartella dei prodotti copiati
    local f trovati="" elenchi=()
    for f in "$CARTELLA_OUT"/installed-files*.txt; do [ -f "$f" ] && elenchi+=("$f"); done
    [ "${#elenchi[@]}" -gt 0 ] || fallisci "nessun installed-files*.txt in $CARTELLA_OUT: non posso controllare la consegna"
    trovati=$(grep -hiE 'Diagnostica|ScatolaNera|scatola-nera|scatola_nera|diagnosi' "${elenchi[@]}" || true)
    [ -z "$trovati" ] || { echo "$trovati" | head -n 20; fallisci "i prodotti non sono di consegna (restano Diagnostica o scatola nera): ricompilare con CHUWI_CONSEGNA=true"; }
    echo "[$(date +%T)] consegna: nei prodotti nessuna Diagnostica ne' scatola nera (${#elenchi[@]} elenchi controllati)"
}

# Variante amici (F5 di R-F): l'utente non vede strumenti di diagnosi. Nei prodotti non devono esserci l'app Diagnostica
# (ne' il suo raccoglitore) ne' il riquadro Segnalibro (app, overlay, permesso); la scatola nera invece deve esserci
# (servizio e script), invisibile.
controlla_amici() {
    local f trovati="" elenchi=()
    for f in "$CARTELLA_OUT"/installed-files*.txt; do [ -f "$f" ] && elenchi+=("$f"); done
    [ "${#elenchi[@]}" -gt 0 ] || fallisci "nessun installed-files*.txt in $CARTELLA_OUT: non posso controllare le amici"
    trovati=$(grep -hiE 'Diagnostica|Segnalibro|overlay_scatola_nera|scatolanera' "${elenchi[@]}" || true)
    [ -z "$trovati" ] || { echo "$trovati" | head -n 20; fallisci "i prodotti non sono amici (restano Diagnostica o Segnalibro): ricompilare con CHUWI_IMMAGINE_AMICI=true"; }
    # grep senza -q e senza head in fondo alla pipe: con pipefail un grep -q che esce presto darebbe un falso errore
    trovati=$(grep -hE 'chuwi-scatola-nera\.sh' "${elenchi[@]}" || true)
    [ -n "$trovati" ] || fallisci "nei prodotti manca la scatola nera (chuwi-scatola-nera.sh): in un'immagine amici deve esserci"
    echo "[$(date +%T)] amici: nei prodotti nessuna Diagnostica ne' Segnalibro, scatola nera presente (${#elenchi[@]} elenchi controllati)"
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local nome=$1 D=$LAVORO/lavoro/$1
    local prod=$D/prodotti fallite="" riepilogo=() f p elenco
    passo="errore imprevisto"
    finale=0
    trap 'rc=$?; if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: $passo" >"$STATO"; echo "[$(date +%T)] FALLITO: $passo"
              echo "PREPARA TABLET: NO ($passo)"; fi' EXIT
    cd "$LAVORO"
    echo "=== prepara-tablet.sh: $nome, prodotti da $CARTELLA_OUT, inizio $(date '+%F %T') ==="

    passo="copia dei prodotti"
    mkdir -p "$prod" "$D/prove"
    for f in $FILE_PRODOTTI; do
        [ -f "$CARTELLA_OUT/$f" ] || fallisci "manca $CARTELLA_OUT/$f"
        cp --reflink=auto "$CARTELLA_OUT/$f" "$prod/$f"
    done
    elenco=$FILE_PRODOTTI
    for f in $FILE_FACOLTATIVI; do
        if [ -f "$CARTELLA_OUT/$f" ]; then
            cp --reflink=auto --sparse=always "$CARTELLA_OUT/$f" "$prod/$f"
            elenco="$elenco $f"
        else
            echo "[$(date +%T)] ATTENZIONE: $CARTELLA_OUT/$f assente, non copiato (il collaudo sulla copia non potra' partire)"
        fi
    done
    (cd "$prod" && sha256sum $elenco >"$D/SHA256-prodotti.txt")
    echo "[$(date +%T)] prodotti copiati in $prod"

    local immagine=live.img opz_live=()
    if [ "$CONSEGNA" = true ]; then
        passo="controllo della variante di consegna"
        controlla_consegna "$prod"
        echo "variante di consegna (CHUWI_CONSEGNA=true), prodotti senza scatola nera ne' Diagnostica: collaudo.sh salta le prove che non si applicano" >"$prod/CONSEGNA"
        immagine=aosp-live-$VERSIONE.img
        opz_live=(--consegna)
    elif [ "$AMICI" = true ]; then
        passo="controllo della variante amici"
        controlla_amici "$prod"
        echo "variante amici (CHUWI_IMMAGINE_AMICI=true), prodotti senza Diagnostica ne' Segnalibro (scatola nera presente): collaudo.sh salta prova-diagnostica e prova-scatola-nera" >"$prod/AMICI"
        opz_live=(--amici)
    fi
    passo="creazione di $immagine"
    bash "$PROGETTO/live/crea-immagine-live.sh" "$prod" "$D/$immagine" "${opz_live[@]}" >"$D/prove/crea-live.out" 2>&1
    (cd "$D" && sha256sum "$immagine" >"$immagine.sha256")
    passo="creazione di live-seriale.img"
    bash "$PROGETTO/live/crea-immagine-live.sh" "$prod" "$D/live-seriale.img" --console-seriale "${opz_live[@]}" >"$D/prove/crea-live-seriale.out" 2>&1
    echo "[$(date +%T)] immagini create"

    export LIVE_PORTA_ADB=$PORTA LIVE_SCHERMO_PORTA=$PORTA QEMU_PORTA_ADB=$PORTA
    export LIVE_SCHERMO_CARTELLA=$D/live-schermo # senza, la prova scrive in lavoro/2-J
    # prova <nome> <comando...>: ultima riga della prova nel riepilogo; SI solo se finisce con ": SI" (o ": SI (dettagli)")
    prova() {
        local n=$1 ult rc=0
        shift
        passo="prova $n"
        echo "[$(date +%T)] prova $n: $*"
        "$@" >"$D/prove/$n.out" 2>&1 </dev/null || rc=$?
        ult=$(tail -n 1 "$D/prove/$n.out" 2>/dev/null || true)
        riepilogo+=("$n: ${ult:-(nessun output, codice $rc)}")
        case $ult in
            *": SI" | *": SI ("*) ;; # alcune prove aggiungono dettagli tra parentesi dopo SI
            *) fallite="${fallite:+$fallite, }$n" ;;
        esac
    }
    if [ "$CONSEGNA" = true ] || [ "$AMICI" = true ]; then
        # adb chiuso (ro.adb.secure=1): le prove che entrano con adb darebbero sempre NO; si legge la console seriale
        # (sys.boot_completed entro il tempo limite, nessun rifiuto avc nostro, disco interno intatto)
        local opz_seriale=()
        if [ "$CONSEGNA" = true ]; then opz_seriale=(--consegna); else opz_seriale=(--amici); fi
        prova prova-live-seriale bash "$PROGETTO/live/prove/prova-live-seriale.sh" "$D/live-seriale.img" "${opz_seriale[@]}"
    else
        prova prova-live bash "$PROGETTO/live/prove/prova-live.sh" "$D/live-seriale.img"
        prova prova-live-schermo bash "$PROGETTO/live/prove/prova-live-schermo.sh" "$D/live-seriale.img"
        prova prova-softdep bash "$PROGETTO/script/prove/prova-softdep.sh" "$CARTELLA_OUT"
        # la bluetooth usa la propria porta predefinita
        prova prova-bluetooth env -u QEMU_PORTA_ADB bash "$PROGETTO/hal/bluetooth/prova-bluetooth.sh" --prodotti "$CARTELLA_OUT"
    fi
    if [ "$CONSEGNA" != true ] && [ "$AMICI" != true ]; then # con adb chiuso la Diagnostica non si prova (e nella consegna non c'e')
        prova prova-diagnostica bash "$PROGETTO/script/prove/prova-diagnostica.sh" --immagine "$D/live-seriale.img" --porta "$PORTA"
    fi

    echo "=== RIEPILOGO $nome ==="
    for p in "${riepilogo[@]}"; do echo "$p"; done
    echo "sha256 $(cat "$D/$immagine.sha256")"
    finale=1
    if [ -z "$fallite" ]; then
        echo "FINITO OK" >"$STATO"
        echo "PREPARA TABLET: SI"
    else
        echo "FALLITO: prove fallite: $fallite" >"$STATO"
        echo "PREPARA TABLET: NO ($fallite)"
        exit 1
    fi
}

# --- Avvio ---
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --interno) shift; lavoratore "$@"; exit 0 ;; # uso riservato: lo chiama lo script stesso
    --amici) AMICI=true; shift; [ $# -gt 0 ] || errore_uso "manca il nome (es. tablet-10)" ;;
    --consegna) CONSEGNA=true; shift; [ $# -gt 0 ] || errore_uso "manca il nome (es. tablet-10)" ;;
    -*) errore_uso "opzione sconosciuta: $1" ;;
    "") errore_uso "manca il nome (es. tablet-10)" ;;
esac
[ $# -eq 1 ] || errore_uso "troppi parametri"
nome=$1
[[ "$nome" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || errore_uso "nome non valido: $nome"

[ -d "$LOG" ] || fallisci "cartella $LOG non trovata (lanciare dopo-riavvio.sh)"
[ -d "$CARTELLA_OUT" ] || fallisci "cartella dei prodotti $CARTELLA_OUT non trovata"
# Dentro coda-build.sh la build e' del job stesso (comando composto con "&&": si arriva qui solo se e' riuscita) e non passa da
# compila.sh, quindi compila.stato non la descrive: il controllo si salta.
in_coda || [ "$(cat "$LOG/compila.stato" 2>/dev/null || true)" = "FINITO OK" ] ||
    fallisci "l'ultima build non risulta finita bene (log/compila.stato: $(cat "$LOG/compila.stato" 2>/dev/null || echo assente))"
# Dentro coda-build.sh il lucchetto build.lock e' del job stesso (CHUWI_CODA_BUILD = pid della coda, vivo): non si controlla.
for l in "$LOG/compila.lock" "$LOG/build.lock"; do
    [ "$l" = "$LOG/build.lock" ] && in_coda && continue
    ! in_corso "$l" || fallisci "una build è in corso o in coda ($l occupato)"
done
for f in "$PROGETTO/live/crea-immagine-live.sh" "$PROGETTO/live/prove/prova-live.sh" "$PROGETTO/live/prove/prova-live-schermo.sh" \
    "$PROGETTO/script/prove/prova-softdep.sh" "$PROGETTO/hal/bluetooth/prova-bluetooth.sh"; do
    [ -f "$f" ] || fallisci "manca $f (inviare il progetto con invia-progetto.sh)"
done
[ ! -e "$LAVORO/lavoro/$nome/prodotti" ] || fallisci "il nome $nome è già usato ($LAVORO/lavoro/$nome/prodotti esiste)"
! porta_occupata || fallisci "la porta $PORTA è occupata (VM ancora accesa?): spegnerla prima"

exec 8>>"$LUCCHETTO"
flock -n 8 || fallisci "una preparazione è già in corso (vedere: prepara-tablet.sh --stato)"

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
export CHUWI_CONSEGNA=$CONSEGNA CHUWI_IMMAGINE_AMICI=$AMICI
if in_coda; then
    # dentro la coda: in primo piano, cosi' il lucchetto di build resta tenuto fino alla fine delle prove
    echo "Registro: $REG"
    rc=0
    bash "$SELF" --interno "$nome" >>"$REG" 2>&1 </dev/null || rc=$?
    tail -n 12 "$REG"
    exit "$rc"
fi
setsid nohup bash "$SELF" --interno "$nome" >>"$REG" 2>&1 </dev/null &
echo "Preparazione avviata in background ($nome, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
