#!/usr/bin/env bash
# Genera Generic.kcm e Virtual.kcm del dispositivo a partire da quelli di AOSP, con UNA sola riga
# cambiata: nel blocco "key ESCAPE" la modifica "base: none" diventa "base: fallback BACK", cosi' il
# tasto Esc vale "indietro" quando l'app in primo piano non lo gestisce (Alt+Esc resta HOME, Ctrl+Esc
# MENU). I file di AOSP non si toccano e non si copiano a mano: se in una versione futura il blocco
# cambia, la generazione fallisce con un messaggio invece di installare un file sbagliato.
# uso: gen-kcm.sh <validatekeymaps> <cartella di uscita> <file .kcm di AOSP>...
set -eu
VALIDA=$1
USCITA=$2
shift 2
trovati=0
for src in "$@"; do
    nome=$(basename "$src")
    case "$nome" in
        Generic.kcm | Virtual.kcm) ;;
        *) continue ;;
    esac
    sed -e '/^key ESCAPE {/,/^}/ s/^\([[:space:]]*base:[[:space:]]*\)none[[:space:]]*$/\1fallback BACK/' "$src" >"$USCITA/$nome"
    if ! diff "$src" "$USCITA/$nome" | grep -q '^> .*fallback BACK'; then
        echo "gen-kcm.sh: $nome: il blocco 'key ESCAPE' con 'base: none' non c'e' piu' in AOSP, da rivedere" >&2
        exit 1
    fi
    "$VALIDA" -q "$USCITA/$nome"
    trovati=$((trovati + 1))
done
if [ "$trovati" -ne 2 ]; then
    echo "gen-kcm.sh: servono Generic.kcm e Virtual.kcm di AOSP (trovati $trovati)" >&2
    exit 1
fi
