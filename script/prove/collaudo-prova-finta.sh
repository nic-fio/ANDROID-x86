#!/usr/bin/env bash
# Prova di collaudo.sh stesso con un catalogo di prove FINTE (nessuna VM, nessuna build, nessun sudo, niente nel
# server vero: registri, stato, lucchetto e lavoro stanno in una cartella temporanea). Da lanciare sul server come
# nicfio, circa due minuti. Ultima riga: "PROVA COLLAUDO FINTO: SI" oppure "PROVA COLLAUDO FINTO: NO (<motivi>)".
# Uscita 0 = si', 1 = no.
#
# Cosa controlla (le prove finte stampano SI/NO, una si blocca, una fallisce, alcune si staccano in background):
#   1. catalogo misto: ogni prova ha l'esito atteso, il tempo massimo ferma la prova bloccata, una prova senza
#      riga finale e' NO, la riga finale e' "COLLAUDO: NO (<prove fallite>)", il riepilogo e la tabella dei gate ci
#      sono, un secondo collaudo lanciato mentre il primo gira viene rifiutato;
#   2. MAI DUE PROVE INSIEME: ogni prova finta, all'inizio e alla fine, aggiorna un contatore delle prove attive (anche
#      quelle che si staccano, fino alla fine del loro processo staccato, con uno stato vecchio "FINITO OK" lasciato
#      apposta); il contatore non deve mai superare uno;
#   3. catalogo tutto SI -> "COLLAUDO: SI"; --solo -> "COLLAUDO PARZIALE: SI (...)"; --da e --salta;
#   4. prova che si stacca e non finisce -> collaudo interrotto, le prove dopo non partono;
#   5. prova che si dice staccata ma non parte, prova con processo morto (stato IN CORSO e lucchetto libero) -> NO;
#   6. build in corso (lucchetto occupato) -> il collaudo non parte; --a-secco, --stato, --help, uso errato.
# shellcheck disable=SC2046,SC2012  # $(...) dei controlli stampa sempre una sola parola (0 o 1)
set -Eeuo pipefail

AQUI=$(dirname "$(readlink -f "$0")")
COLLAUDO=$AQUI/collaudo.sh
[ -x "$COLLAUDO" ] || { echo "PROVA COLLAUDO FINTO: NO (manca $COLLAUDO)"; exit 1; }
SC=$(mktemp -d "${TMPDIR:-/tmp}/collaudo-finto.XXXXXX")
trap 'pkill -f "$SC/bin/" 2>/dev/null || true; rm -rf "$SC"' EXIT
B=$SC/bin
mkdir -p "$B" "$SC/log" "$SC/tracce" "$SC/out/target/product/finto" "$SC/out/host/linux-x86/bin"
touch "$SC/out/target/product/finto/super.img" "$SC/out/target/product/finto/kernel"
printf '#!/bin/sh\necho "List of devices attached"\n' >"$SC/out/host/linux-x86/bin/adb"
chmod +x "$SC/out/host/linux-x86/bin/adb"
PRODOTTI=$SC/out/target/product/finto
export COLLAUDO_LOG=$SC/log COLLAUDO_LAVORO=$SC COLLAUDO_SONDAGGIO=1 COLLAUDO_AVVIO_MAX=8 FINTO_TRACCE=$SC/tracce

# ---- prove finte -------------------------------------------------------------------------------------------------
cat >"$B/traccia.sh" <<'EOF'
# contatore delle prove attive (mai piu' di una) e sequenza con orari
T=${FINTO_TRACCE:?}
inizio() {
    ( flock 9
      n=$(cat "$T/attive" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" >"$T/attive"
      echo "$(date +%T.%N | cut -c1-12) INIZIO $1 (attive: $n)" >>"$T/sequenza.txt"
      [ "$n" -le 1 ] || echo "$1 parte con altre $((n - 1)) prove attive" >>"$T/violazioni.txt"
    ) 9>"$T/blocco"
}
fine() {
    ( flock 9
      n=$(cat "$T/attive"); n=$((n - 1)); echo "$n" >"$T/attive"
      echo "$(date +%T.%N | cut -c1-12) FINE   $1 (attive: $n)" >>"$T/sequenza.txt"
    ) 9>"$T/blocco"
}
EOF
fg() { # nome corpo: prova in primo piano
    printf '#!/usr/bin/env bash\n. %s/traccia.sh\ninizio %s; trap '"'"'fine %s'"'"' EXIT\n%s\n' "$B" "$1" "$1" "$2" >"$B/$1.sh"
    chmod +x "$B/$1.sh"
}
bg() { # nome ultima-riga secondi: prova che si stacca (stato e registro come gli script del progetto)
    cat >"$B/$1.sh" <<EOF
#!/usr/bin/env bash
. $B/traccia.sh
L=\$COLLAUDO_LOG; REG=\$L/$1-registro.log
echo "IN CORSO" >"\$L/$1.stato"
inizio $1
setsid nohup bash -c '. $B/traccia.sh; exec 8>>"'"\$L"'/$1.lock"; flock -n 8 || exit 1; sleep $3; echo "$2"; echo "FINITO OK" >"'"\$L"'/$1.stato"; fine $1' >"\$REG" 2>&1 </dev/null &
echo "Prova avviata in background."
echo "Registro: \$REG"
EOF
    chmod +x "$B/$1.sh"
}
fg ok-uno 'sleep 1; echo "riga intermedia"; echo "FINTA UNO: SI"'
fg ok-due 'sleep 1; echo "FINTA DUE: SI"'
fg fallisce 'sleep 1; echo "FINTA FALLITA: NO (motivo finto)"; exit 1'
fg blocca 'echo "parto e mi blocco"; sleep 600'
fg senza-riga 'sleep 1; echo "finito ma senza riga finale"'
bg bg-ok 'FINTA BG: SI' 4
bg bg-no 'FINTA BG NO: NO (esito finto)' 3
bg bg-blocca 'mai scritta' 600
printf '#!/usr/bin/env bash\necho "non faccio niente e non scrivo nessuno stato"\n' >"$B/non-parte.sh"
cat >"$B/morto.sh" <<'EOF'
#!/usr/bin/env bash
echo "IN CORSO" >"$COLLAUDO_LOG/morto.stato"
echo "Registro: $COLLAUDO_LOG/morto-registro.log"
echo "(il processo muore subito)" >"$COLLAUDO_LOG/morto-registro.log"
EOF
chmod +x "$B/non-parte.sh" "$B/morto.sh"

# ---- cataloghi ----------------------------------------------------------------------------------------------------
cat >"$SC/misto.txt" <<EOF
@gate|9.1|Gate finto uno|no
@gate|9.2|Gate finto due|no
@gate|9.3|Gate finto tre (solo manuale)|si
ok-uno|auto|fg|-|-|20|^FINTA UNO: SI|9.1|passa in primo piano|-|$B/ok-uno.sh
bg-ok|auto|bg|bg-ok|bg-ok|60|^FINTA BG: SI|9.1,9.2|si stacca e passa|-|$B/bg-ok.sh
blocca|auto|fg|-|-|6|^MAI SI|9.2|si blocca (tempo massimo 6 s)|-|$B/blocca.sh
fallisce|auto|fg|-|-|20|^FINTA FALLITA: SI|9.2|fallisce|-|$B/fallisce.sh
bg-no|auto|bg|bg-no|bg-no|60|^FINTA BG NO: SI|9.2|si stacca e fallisce|-|$B/bg-no.sh
senza-riga|auto|fg|-|-|20|^FINTA: SI|9.2|senza riga finale|-|$B/senza-riga.sh
ok-due|auto|fg|-|-|20|^FINTA DUE: SI|9.1|ultima, passa|-|$B/ok-due.sh
EOF
cat >"$SC/tutto-si.txt" <<EOF
@gate|9.1|Gate finto uno|no
ok-uno|auto|fg|-|-|20|^FINTA UNO: SI|9.1|passa|-|$B/ok-uno.sh
bg-ok|auto|bg|bg-ok|bg-ok|60|^FINTA BG: SI|9.1|si stacca e passa|-|$B/bg-ok.sh
ok-due|auto|fg|-|-|20|^FINTA DUE: SI|9.1|passa|-|$B/ok-due.sh
EOF
cat >"$SC/bg-bloccata.txt" <<EOF
@gate|9.1|Gate finto uno|no
bg-blocca|auto|bg|bg-blocca|bg-blocca|6|^MAI SI|9.1|si stacca e non finisce mai (tempo massimo 6 s)|-|$B/bg-blocca.sh
ok-uno|auto|fg|-|-|20|^FINTA UNO: SI|9.1|non deve partire|-|$B/ok-uno.sh
EOF
cat >"$SC/bg-guaste.txt" <<EOF
@gate|9.1|Gate finto uno|no
non-parte|auto|bg|non-parte|-|60|^SI|9.1|dice di staccarsi ma non scrive lo stato|-|$B/non-parte.sh
morto|auto|bg|morto|morto|300|^SI|9.1|stato IN CORSO ma nessun processo|-|$B/morto.sh
ok-uno|auto|fg|-|-|20|^FINTA UNO: SI|9.1|ultima|-|$B/ok-uno.sh
EOF

# ---- strumenti della prova -----------------------------------------------------------------------------------------
MOTIVI=()
verifica() { # descrizione condizione-vera(0)
    if [ "$2" -eq 0 ]; then echo "  ok: $1"; else echo "  NO: $1"; MOTIVI+=("$1"); fi
}
contiene() { grep -qF -- "$2" "$1"; }  # file stringa
ultima() { grep -v '^[[:space:]]*$' "$1" | tail -n 1; }
# attende (massimo 240 s) che il collaudo non sia piu' in esecuzione (con pipefail grep -q chiuderebbe la pipe
# a meta' di --stato: si legge l'uscita intera)
finito() { [[ $("$COLLAUDO" --stato) == *"Processo: non in esecuzione"* ]]; }
attendi_fine() { local _; for _ in $(seq 1 240); do finito && return 0; sleep 1; done; return 1; }
# lancia <catalogo> [opzioni]: avvia il collaudo, aspetta che finisca (massimo 240 s), lascia il registro in $REG
lancia() {
    local cat=$1; shift
    rm -f "$SC"/log/collaudo-2*.log
    "$COLLAUDO" "$PRODOTTI" --catalogo "$cat" --pausa 0 "$@" >"$SC/avvio.txt" 2>&1 || true
    sleep 1
    attendi_fine || true
    REG=$(ls -1t "$SC"/log/collaudo-2*.log 2>/dev/null | head -n 1 || true)
    [ -n "$REG" ] || REG=/dev/null
}
riga_prova() { grep -E "^\[[0-9:]+\] $1 +" "$REG" | head -n 1; }
esito() { # prova atteso (SI/NO)
    local r; r=$(riga_prova "$1")
    case $r in *"] $1 "*" $2 "*) return 0 ;; *) return 1 ;; esac
}
senza_violazioni() { [ ! -s "$SC/tracce/violazioni.txt" ]; }
azzera_tracce() { rm -f "$SC/tracce/violazioni.txt" "$SC/tracce/sequenza.txt" "$SC/tracce/attive"; }

# ---- 0. a secco, aiuto, uso errato, stato -------------------------------------------------------------------------
echo "== 0. --help, --stato, --a-secco, uso errato"
rc=0; "$COLLAUDO" --help >"$SC/o.txt" 2>&1 || rc=$?
verifica "--help esce con 0 e stampa l'uso" $([ "$rc" -eq 0 ] && contiene "$SC/o.txt" "uso: collaudo.sh" && echo 0 || echo 1)
"$COLLAUDO" --stato >"$SC/o.txt" 2>&1 || true
verifica "--stato senza collaudi: nessun collaudo registrato" $(contiene "$SC/o.txt" "nessun collaudo registrato" && echo 0 || echo 1)
rc=0; "$COLLAUDO" "$PRODOTTI" --catalogo "$SC/misto.txt" --a-secco >"$SC/o.txt" 2>&1 || rc=$?
verifica "--a-secco: uscita 0 e ultima riga COLLAUDO A SECCO: SI" $([ "$rc" -eq 0 ] && [ "$(ultima "$SC/o.txt")" = "COLLAUDO A SECCO: SI" ] && echo 0 || echo 1)
verifica "--a-secco non ha scritto nulla (registri, lavoro, lucchetto)" $([ -z "$(ls -A "$SC/log")" ] && [ ! -e "$SC/lavoro" ] && echo 0 || echo 1)
verifica "--a-secco elenca le 7 prove" $([ "$(grep -cE '^ *[0-9]+/7 ' "$SC/o.txt")" -eq 7 ] && echo 0 || echo 1)
rc=0; "$COLLAUDO" --pausa x >"$SC/o.txt" 2>&1 || rc=$?
verifica "uso errato: uscita 2" $([ "$rc" -eq 2 ] && echo 0 || echo 1)
rc=0; "$COLLAUDO" "$PRODOTTI" --catalogo "$SC/misto.txt" --solo inesistente >"$SC/o.txt" 2>&1 || rc=$?
verifica "--solo con una prova sconosciuta: uscita 2" $([ "$rc" -eq 2 ] && echo 0 || echo 1)

# ---- 1. catalogo misto ---------------------------------------------------------------------------------------------
echo "== 1. catalogo misto (SI, SI staccata, bloccata, fallita, staccata fallita, senza riga finale, SI)"
azzera_tracce
echo "FINITO OK" >"$SC/log/bg-ok.stato"   # stato vecchio: il collaudo non deve fidarsi
t0=$SECONDS
"$COLLAUDO" "$PRODOTTI" --catalogo "$SC/misto.txt" --pausa 0 >"$SC/avvio.txt" 2>&1 || true
sleep 3
rc=0; "$COLLAUDO" "$PRODOTTI" --catalogo "$SC/misto.txt" --pausa 0 >"$SC/o.txt" 2>&1 || rc=$?
verifica "un secondo collaudo mentre il primo gira e' rifiutato (uscita 1)" $([ "$rc" -eq 1 ] && contiene "$SC/o.txt" "gia' in corso" && echo 0 || echo 1)
"$COLLAUDO" --stato >"$SC/o.txt" 2>&1 || true
verifica "--stato durante: Processo: in esecuzione e prova in corso" $(contiene "$SC/o.txt" "Processo: in esecuzione" && contiene "$SC/o.txt" "Prova in corso:" && echo 0 || echo 1)
attendi_fine || true
REG=$(ls -1t "$SC"/log/collaudo-2*.log | head -n 1)
echo "  (durata $((SECONDS - t0)) s; registro $REG)"
verifica "ok-uno SI" $(esito ok-uno SI && echo 0 || echo 1)
verifica "bg-ok SI (aspettata la fine vera, non lo stato vecchio)" $(esito bg-ok SI && echo 0 || echo 1)
verifica "blocca NO per tempo scaduto" $(riga_prova blocca | grep -q 'NO .*tempo scaduto (6s)' && echo 0 || echo 1)
verifica "fallisce NO" $(esito fallisce NO && echo 0 || echo 1)
verifica "bg-no NO (esito dall'ultima riga del registro, non dallo stato FINITO OK)" $(esito bg-no NO && echo 0 || echo 1)
verifica "senza-riga NO" $(esito senza-riga NO && echo 0 || echo 1)
verifica "ok-due SI (il collaudo e' andato avanti dopo i fallimenti)" $(esito ok-due SI && echo 0 || echo 1)
verifica "ultima riga: COLLAUDO: NO (blocca,fallisce,bg-no,senza-riga)" $([ "$(ultima "$REG")" = "COLLAUDO: NO (blocca,fallisce,bg-no,senza-riga)" ] && echo 0 || echo 1)
verifica "riepilogo e tabella dei gate presenti" $(contiene "$REG" "RIEPILOGO COLLAUDO" && contiene "$REG" "GATE dei capitoli 1-5" && [ -s "$(dirname "$REG")/$(basename "$REG" .log)/RIEPILOGO.txt" ] && echo 0 || echo 1)
verifica "gate 9.1 tutte SI, gate 9.2 con NO" $(grep -E '^9\.1 .*tutte SI \(3/3\)' "$REG" >/dev/null && grep -E '^9\.2 .*NO:' "$REG" >/dev/null && echo 0 || echo 1)
verifica "stato finale FINITO OK" $([ "$(cat "$SC/log/collaudo.stato")" = "FINITO OK" ] && echo 0 || echo 1)
verifica "MAI due prove insieme (contatore sempre <= 1, a zero alla fine)" $(senza_violazioni && [ "$(cat "$SC/tracce/attive")" -eq 0 ] && [ "$(grep -c INIZIO "$SC/tracce/sequenza.txt")" -eq 7 ] && echo 0 || echo 1)
verifica "nessun processo della prova bloccata rimasto" $(! pgrep -f "$B/blocca.sh" >/dev/null && echo 0 || echo 1)
"$COLLAUDO" --stato >"$SC/o.txt" 2>&1 || true
verifica "--stato dopo: Processo: non in esecuzione, ultime righe del registro" $(contiene "$SC/o.txt" "Processo: non in esecuzione" && contiene "$SC/o.txt" "COLLAUDO: NO" && echo 0 || echo 1)

# ---- 3. SI, parziale, --da, --salta ----------------------------------------------------------------------------------
echo "== 3. catalogo tutto SI, --solo, --da, --salta"
azzera_tracce
lancia "$SC/tutto-si.txt"
verifica "tutto SI: ultima riga COLLAUDO: SI" $([ "$(ultima "$REG")" = "COLLAUDO: SI" ] && echo 0 || echo 1)
lancia "$SC/misto.txt" --solo ok-uno,bg-ok
verifica "--solo: COLLAUDO PARZIALE: SI (2 prove)" $([ "$(ultima "$REG")" = "COLLAUDO PARZIALE: SI (2 prove)" ] && echo 0 || echo 1)
lancia "$SC/misto.txt" --da fallisce --salta blocca,bg-no,senza-riga
verifica "--da/--salta: solo fallisce e ok-due, COLLAUDO PARZIALE: NO (fallisce)" $([ "$(ultima "$REG")" = "COLLAUDO PARZIALE: NO (fallisce)" ] && esito ok-due SI && [ "$(grep -cE '^\[[0-9:]+\] ' "$REG")" -eq 2 ] && echo 0 || echo 1)
verifica "MAI due prove insieme anche qui" $(senza_violazioni && echo 0 || echo 1)

# ---- 4. prova staccata che non finisce ---------------------------------------------------------------------------------
echo "== 4. prova staccata che non finisce: collaudo interrotto"
lancia "$SC/bg-bloccata.txt"
verifica "bg-blocca NO per tempo scaduto" $(riga_prova bg-blocca | grep -q 'NO .*tempo scaduto (6s)' && echo 0 || echo 1)
verifica "collaudo interrotto: ok-uno non e' partita, ultima riga COLLAUDO: NO (interrotto: ...)" $(! riga_prova ok-uno >/dev/null && ultima "$REG" | grep -q '^COLLAUDO: NO (interrotto: bg-blocca' && echo 0 || echo 1)
pkill -f "sleep 600" 2>/dev/null || true; sleep 1

# ---- 5. prove staccate guaste -------------------------------------------------------------------------------------------
echo "== 5. prova staccata che non parte, prova staccata con processo morto (circa 40 s)"
lancia "$SC/bg-guaste.txt"
verifica "non-parte NO: stato rimasto IN ATTESA" $(riga_prova non-parte | grep -q "NO .*non e' partita" && echo 0 || echo 1)
verifica "morto NO: processo morto con lo stato IN CORSO" $(riga_prova morto | grep -q 'NO .*processo e'"'"' morto' && echo 0 || echo 1)
verifica "ok-uno SI dopo i due guasti, COLLAUDO: NO (non-parte,morto)" $(esito ok-uno SI && [ "$(ultima "$REG")" = "COLLAUDO: NO (non-parte,morto)" ] && echo 0 || echo 1)

# ---- 6. server occupato --------------------------------------------------------------------------------------------------
echo "== 6. build in corso (lucchetto occupato): il collaudo non parte"
rm -f "$SC"/log/collaudo-2*.log
( flock "$SC/log/build.lock" sleep 6 ) &
sleep 1
rc=0; "$COLLAUDO" "$PRODOTTI" --catalogo "$SC/tutto-si.txt" --pausa 0 >"$SC/o.txt" 2>&1 || rc=$?
verifica "uscita 1 con 'lucchetto occupato: build.lock', nessun registro scritto" $([ "$rc" -eq 1 ] && contiene "$SC/o.txt" "lucchetto occupato: build.lock" && [ -z "$(ls "$SC"/log/collaudo-2*.log 2>/dev/null)" ] && echo 0 || echo 1)
wait

# ---- 7. cataloghi e tabella veri (nessuna prova lanciata) ---------------------------------------------------------------
echo "== 7. catalogo vero: copertura e a secco (nessuna prova lanciata)"
unset COLLAUDO_LOG COLLAUDO_LAVORO
rc=0; "$COLLAUDO" --copertura >"$SC/o.txt" 2>&1 || rc=$?
verifica "catalogo vero: COPERTURA: SI" $([ "$rc" -eq 0 ] && ultima "$SC/o.txt" | grep -q '^COPERTURA: SI' && echo 0 || echo 1)

if [ "${#MOTIVI[@]}" -eq 0 ]; then
    echo "PROVA COLLAUDO FINTO: SI"
    exit 0
fi
echo "PROVA COLLAUDO FINTO: NO ($(IFS=';'; echo "${MOTIVI[*]}"))"
exit 1
