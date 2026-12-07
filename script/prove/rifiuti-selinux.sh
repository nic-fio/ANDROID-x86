#!/usr/bin/env bash
# Raccolta dei rifiuti SELinux (binario 6-A, fase 6.1). Estrae le righe "avc: denied" da un dispositivo acceso
# (adb: dmesg + logcat -b all, anche una VM QEMU con porta adb) e/o da registri gia' raccolti (kmsg, logcat, le
# cartelle di leggi-scatola-nera.sh, i registri di log/), li deduplica per (scontext, tcontext, tclass,
# permesso, permissive), conta le occorrenze e li classifica: "nostro" se scontext o tcontext e' un tipo (o
# attributo) dichiarato in una nostra .te, altrimenti "AOSP". Uscita: tabella leggibile nel registro e file TSV.
# Da lanciare sul server come utente nicfio; si stacca in background. Ultima riga del registro:
# "RIFIUTI SELINUX: N" (N = rifiuti distinti, 0 = pulito) oppure "RIFIUTI SELINUX: NO (motivo)".
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=rifiuti-selinux
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
QUI=$(dirname "$SELF")
RADICE=$(cd "$QUI/../.." && pwd)

usage() {
    cat <<'EOF'
uso: rifiuti-selinux.sh [--adb SERIALE|IP:PORTA]... [--file PERCORSO]... [--progetto DIR] [--primo-piano]
     rifiuti-selinux.sh --stato
     rifiuti-selinux.sh --help

Serve almeno una sorgente (--adb o --file, ripetibili e combinabili):
  --adb S        dispositivo acceso: dmesg e "logcat -b all -d" (per IP:porta si fa prima "adb connect"; se dmesg
                 e' negato alla shell si riprova con "su 0"); anche una VM QEMU con adb in rete
  --file P       file di testo (kmsg, logcat, registri seriali) oppure cartella (cercata ricorsivamente, solo
                 file di testo): per esempio le cartelle di script/leggi-scatola-nera.sh o i registri di
                 /media/CHUWI-ANDROID/log/
  --progetto D   radice dove cercare le nostre .te (predefinita: quella dello script)
  --primo-piano  non si stacca: lavora in questo terminale
  --stato        stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Una riga "avc: denied" con piu' permessi { read write } conta come un rifiuto per permesso. Lo stesso evento
(stesso "audit(tempo:numero)") visto in kmsg e in logcat, o in file copiati, e' contato una volta sola.
Righe senza permissive=0|1 (registri tagliati) hanno permissive "?".
Classi: "nostro" se scontext o tcontext (solo il tipo, terzo campo) e' dichiarato con type, attribute o
typealias in una .te del progetto; "AOSP" negli altri casi.
Uscita: tabella (conteggio, classe, scontext, tcontext, tclass, permesso, permissive, esempio) nel registro
/media/CHUWI-ANDROID/log/rifiuti-selinux-<data>.log e TSV con le stesse colonne in .../rifiuti-selinux-<data>.tsv.
Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: "RIFIUTI SELINUX: N" oppure "RIFIUTI SELINUX: NO (motivo)".
Codice d'uscita (primo piano e lavoratore): 0 nessun rifiuto, 1 ci sono rifiuti, 3 non riuscito; 2 uso errato.
EOF
}

errore_uso() {
    echo "rifiuti-selinux.sh: $1" >&2
    echo "provare: rifiuti-selinux.sh --help" >&2
    exit 2
}

in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna esecuzione registrata"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    # shellcheck disable=SC2012
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

INTERNO=0
PRIMO_PIANO=0
REGISTRO=
PROGETTO=$RADICE
SORGENTI=() # coppie tipo:valore, tipo = adb | file
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --registro) [ $# -ge 2 ] || errore_uso "manca il valore di --registro"; REGISTRO=$2; shift 2 ;;
        --adb) [ $# -ge 2 ] || errore_uso "manca il valore di --adb"; SORGENTI+=("adb:$2"); shift 2 ;;
        --file) [ $# -ge 2 ] || errore_uso "manca il valore di --file"; SORGENTI+=("file:$2"); shift 2 ;;
        --progetto) [ $# -ge 2 ] || errore_uso "manca il valore di --progetto"; PROGETTO=$2; shift 2 ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done
[ "${#SORGENTI[@]}" -gt 0 ] || errore_uso "serve almeno una sorgente (--adb o --file)"
[ -d "$PROGETTO" ] || errore_uso "--progetto: cartella inesistente: $PROGETTO"
PROGETTO=$(readlink -f "$PROGETTO")
# i percorsi dei file diventano assoluti subito (il lavoratore parte da un'altra cartella)
for i in "${!SORGENTI[@]}"; do
    case ${SORGENTI[$i]} in
        file:*)
            p=${SORGENTI[$i]#file:}
            [ -e "$p" ] || errore_uso "--file: percorso inesistente: $p"
            SORGENTI[i]="file:$(readlink -f "$p")" ;;
    esac
done

if [ "$INTERNO" -eq 0 ] && [ "$PRIMO_PIANO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "rifiuti-selinux.sh: un'esecuzione e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    args=()
    for s in "${SORGENTI[@]}"; do args+=("--${s%%:*}" "${s#*:}"); done
    # shellcheck disable=SC2094
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" --progetto "$PROGETTO" "${args[@]}" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Raccolta avviata in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
mkdir -p "$LOG"
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "RIFIUTI SELINUX: NO (un'altra esecuzione e' in corso)"; exit 3; }
[ -n "$REGISTRO" ] || REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
[ "$PRIMO_PIANO" -eq 0 ] || echo "IN CORSO" >"$STATO"
D=${REGISTRO%.log}
TSV=$D.tsv
mkdir -p "$D"
FINE_SCRITTA=0

# fine <N|NO> <motivo>: ultima riga, stato, uscita
fine() {
    FINE_SCRITTA=1
    if [ "$1" = NO ]; then
        echo "RIFIUTI SELINUX: NO ($2)" | tee -a "$REGISTRO"
        echo "FALLITO: $2" >"$STATO"
        exit 3
    fi
    echo "FINITO OK" >"$STATO"
    echo "RIFIUTI SELINUX: $1" | tee -a "$REGISTRO"
    [ "$1" -eq 0 ] && exit 0
    exit 1
}
# shellcheck disable=SC2317
all_uscita() {
    local rc=$?
    if [ "$FINE_SCRITTA" -eq 0 ]; then
        echo "FALLITO: interrotto (codice $rc)" >"$STATO"
        echo "RIFIUTI SELINUX: NO (interrotto, codice $rc)"
    fi
}
trap all_uscita EXIT
# in primo piano il registro e' il terminale: lo si copia comunque nel file
if [ "$PRIMO_PIANO" -eq 1 ]; then exec > >(tee -a "$REGISTRO") 2>&1; fi

# --- 1. i tipi dichiarati dalle nostre .te ---------------------------------------------------------------
NOSTRI=$D/tipi-nostri.txt
# shellcheck disable=SC2016
find "$PROGETTO" -name .git -prune -o -type f -name '*.te' -print0 |
    xargs -0 -r awk '
        { sub(/#.*/, "") }
        $1 == "type" || $1 == "attribute" || $1 == "typealias" { n = $2; sub(/[;,].*/, "", n); if (n != "") print n }
        # macro che dichiarano un tipo di proprieta'"'"' (vendor_public_prop(x), system_restricted_prop(x)...)
        match($0, /^[ \t]*(vendor|system)_[a-z_]*prop\(/) {
            n = substr($0, RSTART, RLENGTH + 200); sub(/^[^(]*\(/, "", n); sub(/[,) \t].*/, "", n); if (n != "") print n
        }
    ' | sort -u >"$NOSTRI"
echo "Tipi nostri dichiarati nelle .te sotto $PROGETTO: $(wc -l <"$NOSTRI")"
[ -s "$NOSTRI" ] || fine NO "nessuna dichiarazione di tipo trovata nelle .te sotto $PROGETTO"

# --- 2. le sorgenti --------------------------------------------------------------------------------------
GREZZO=$D/righe-avc.txt # "<sorgente>\t<riga>"
: >"$GREZZO"
ADB=${ADB:-}
[ -n "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
for s in "${SORGENTI[@]}"; do
    tipo=${s%%:*}
    val=${s#*:}
    case $tipo in
        adb)
            [ -n "$ADB" ] || fine NO "adb non trovato (serve per --adb $val)"
            sicuro=${val//[^A-Za-z0-9._-]/_}
            mkdir -p "$D/adb-$sicuro"
            case $val in *:*) timeout 30 "$ADB" connect "$val" >/dev/null 2>&1 || true ;; esac
            timeout 40 "$ADB" -s "$val" wait-for-device >/dev/null 2>&1 || fine NO "dispositivo $val non raggiungibile con adb"
            timeout 120 "$ADB" -s "$val" shell dmesg 2>/dev/null | tr -d '\r' >"$D/adb-$sicuro/dmesg.txt" || true
            if [ ! -s "$D/adb-$sicuro/dmesg.txt" ] || grep -q -i "Operation not permitted\|permission denied" "$D/adb-$sicuro/dmesg.txt"; then
                echo "dmesg negato alla shell su $val: riprovo con su 0"
                timeout 120 "$ADB" -s "$val" shell "su 0 dmesg" 2>/dev/null | tr -d '\r' >"$D/adb-$sicuro/dmesg.txt" || true
            fi
            [ -s "$D/adb-$sicuro/dmesg.txt" ] || echo "AVVISO: dmesg vuoto o non leggibile da $val (resta il logcat)"
            timeout 300 "$ADB" -s "$val" logcat -b all -d 2>/dev/null | tr -d '\r' >"$D/adb-$sicuro/logcat.txt" || true
            [ -s "$D/adb-$sicuro/logcat.txt" ] || echo "AVVISO: logcat vuoto da $val"
            [ -s "$D/adb-$sicuro/dmesg.txt" ] || [ -s "$D/adb-$sicuro/logcat.txt" ] || fine NO "nessun dato letto da $val"
            echo "adb $val: dmesg $(wc -l <"$D/adb-$sicuro/dmesg.txt") righe, logcat $(wc -l <"$D/adb-$sicuro/logcat.txt") righe"
            grep -rIH -E 'avc: +denied' "$D/adb-$sicuro" |
                awk -v s="adb:$val" '{ i = index($0, ":"); f = substr($0, 1, i - 1); sub(/.*\//, "", f); print s "/" f "\t" substr($0, i + 1) }' >>"$GREZZO" || true
            ;;
        file)
            # -I salta i file binari (immagini disco, archivi); -r scende nelle cartelle
            n=$(grep -rIc --exclude-dir="$NOME-*" --exclude="$NOME-*" -E 'avc: +denied' "$val" 2>/dev/null | awk -F: '{ t += $NF } END { print t + 0 }')
            echo "file $val: $n righe con avc: denied"
            # le uscite di questo stesso script (rifiuti-selinux-*) si escludono: sotto log/ si rileggerebbero
            # senza fine; tetto di sicurezza sul numero di righe
            grep -rIH --exclude-dir="$NOME-*" --exclude="$NOME-*" -E 'avc: +denied' "$val" 2>/dev/null | head -n 20000000 |
                awk -v base="$val" '{ i = index($0, ":"); f = substr($0, 1, i - 1); sub("^" base "/?", "", f); if (f == "") { f = base; sub(/.*\//, "", f) } print f "\t" substr($0, i + 1) }' >>"$GREZZO" || true
            ;;
    esac
done
echo "Righe avc: denied raccolte: $(wc -l <"$GREZZO")"

# --- 3. deduplica, conteggio, classificazione ------------------------------------------------------------
# colonne: conteggio, classe, scontext, tcontext, tclass, permesso, permissive, esempio
awk -F'\t' -v nostri="$NOSTRI" '
    BEGIN {
        while ((getline t < nostri) > 0) mio[t] = 1
        close(nostri)
        OFS = "\t"
    }
    function tipo(ctx,   a) { split(ctx, a, ":"); return a[3] }
    function campo(riga, nome,   r, v) {
        # valore di nome=...; (con o senza virgolette) fino al prossimo spazio
        if (match(riga, "(^|[ \t])" nome "=\"[^\"]*\"")) { v = substr(riga, RSTART, RLENGTH); sub(/^[ \t]*[a-z]+="/, "", v); sub(/"$/, "", v); return v }
        if (match(riga, "(^|[ \t])" nome "=[^ \t]+")) { v = substr(riga, RSTART, RLENGTH); sub(/^[ \t]*[a-z]+=/, "", v); return v }
        return ""
    }
    {
        src = $1
        riga = $0; sub(/^[^\t]*\t/, "", riga)
        if (!match(riga, /avc: +denied +\{[^}]*\}/)) next
        blocco = substr(riga, RSTART, RLENGTH)
        sub(/^avc: +denied +\{ */, "", blocco); sub(/ *\}$/, "", blocco)
        sc = tipo(campo(riga, "scontext")); tc = tipo(campo(riga, "tcontext"))
        cl = campo(riga, "tclass")
        pm = campo(riga, "permissive")
        if (pm != "0" && pm != "1") pm = "?"
        if (sc == "" || tc == "" || cl == "") { scartate++; next }
        # lo stesso evento (audit(tempo:numero)) visto piu'"'"' volte: una sola
        id = ""
        if (match(riga, /audit\([0-9.]+:[0-9]+\)/)) id = substr(riga, RSTART, RLENGTH)
        ev = id (id != "" ? " " sc " " tc " " cl " " blocco : "")
        if (id != "") { if (ev in visto) { doppi++; next } visto[ev] = 1 }
        ese = campo(riga, "comm")
        x = campo(riga, "name"); if (x == "") x = campo(riga, "path"); if (x == "") x = campo(riga, "property"); if (x == "") x = campo(riga, "service"); if (x == "") x = campo(riga, "dev")
        ese = "comm=" ese (x != "" ? " " x : "") " [" src "]"
        np = split(blocco, perm, /[ \t]+/)
        for (i = 1; i <= np; i++) {
            if (perm[i] == "") continue
            k = sc SUBSEP tc SUBSEP cl SUBSEP perm[i] SUBSEP pm
            if (!(k in n)) { n[k] = 0; esempio[k] = ese; ordine[++tot] = k }
            n[k]++
        }
    }
    END {
        for (j = 1; j <= tot; j++) {
            k = ordine[j]; split(k, c, SUBSEP)
            cls = (c[1] in mio || c[2] in mio) ? "nostro" : "AOSP"
            print n[k], cls, c[1], c[2], c[3], c[4], c[5], esempio[k]
        }
        print "righe scartate (senza scontext/tcontext/tclass): " scartate + 0 > "/dev/stderr"
        print "eventi doppi (stesso audit) ignorati: " doppi + 0 > "/dev/stderr"
    }
' "$GREZZO" | sort -t$'\t' -k1,1nr -k2,2 -k3,3 -k4,4 -k5,5 -k6,6 >"$TSV.dati"
{ printf 'conteggio\tclasse\tscontext\ttcontext\ttclass\tpermesso\tpermissive\tesempio\n'; cat "$TSV.dati"; } >"$TSV"
rm -f "$TSV.dati"

N=$(($(wc -l <"$TSV") - 1))
NN=$(awk -F'\t' 'NR > 1 && $2 == "nostro"' "$TSV" | wc -l)
NA=$((N - NN))
OCC=$(awk -F'\t' 'NR > 1 { t += $1 } END { print t + 0 }' "$TSV")
OCN=$(awk -F'\t' 'NR > 1 && $2 == "nostro" { t += $1 } END { print t + 0 }' "$TSV")
PER=$(awk -F'\t' 'NR > 1 && $7 == "1"' "$TSV" | wc -l)

echo
echo "=== Rifiuti distinti: $N ($NN nostri, $NA AOSP); occorrenze: $OCC ($OCN nostre, $((OCC - OCN)) AOSP); in modalita' permissive: $PER ==="
if [ "$N" -gt 0 ]; then
    echo
    echo "--- Nostri ---"
    awk -F'\t' 'NR == 1 || $2 == "nostro"' "$TSV" | column -t -s $'\t' | cut -c1-260
    echo
    echo "--- AOSP ---"
    awk -F'\t' 'NR == 1 || $2 == "AOSP"' "$TSV" | column -t -s $'\t' | cut -c1-260
fi
echo
echo "TSV: $TSV"
echo "Dati grezzi e tipi nostri: $D/"
fine "$N"
