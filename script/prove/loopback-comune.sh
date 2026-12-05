# Scheda ALSA Loopback del server (snd-aloop): presa e rilascio, in comune alle prove audio che la usano
# (prova-microfono-voce.sh, prova-microfono-browser.sh, prova-pagina-microfono-qemu.sh, prova-sequenza-rete-qemu.sh).
# Da includere con: source "$AQUI/loopback-comune.sh"   (non si lancia da solo).
#
# Perche' esiste. La scheda e' una sola e chi la usa la tiene aperta con due processi: ffmpeg che suona su hw:Loopback,0,0
# e QEMU che registra da hw:Loopback,1,0. Una prova che scriveva la riga finale PRIMA di fermarli lasciava la scheda
# occupata per qualche secondo dopo la riga "...: SI": chi partiva appena letta quella riga trovava ffmpeg ancora vivo
# e si fermava. Regola ora: (1) chi finisce ferma ffmpeg e la VM, aspetta che siano davvero morti e che la scheda risulti
# libera, e solo dopo scrive la riga finale; (2) chi parte aspetta che la scheda sia libera (per LOOPBACK_ATTESA_MAX secondi,
# dicendo chi la tiene) invece di fermarsi subito.
#
# Chi la tiene si legge da /proc/asound/Loopback/pcm0p/sub0/status e pcm1c/sub0/status ("closed" oppure "owner_pid: N"),
# piu' ogni ffmpeg con hw:Loopback nella riga di comando (anche prima che abbia aperto il dispositivo).
LOOPBACK_ATTESA_MAX=${LOOPBACK_ATTESA_MAX:-60}   # secondi di attesa all'ingresso (abbassabile per le prove)
LOOPBACK_ATTESA_RILASCIO=${LOOPBACK_ATTESA_RILASCIO:-15} # secondi di attesa all'uscita, dopo aver fermato i propri processi
LOOPBACK_OCCUPATA_DA=

loopback_occupanti() { # stampa "pid/comando" per riga, di chi tiene la scheda; niente se e' libera
    local f pid p
    {
        for f in /proc/asound/Loopback/pcm0p/sub0/status /proc/asound/Loopback/pcm1c/sub0/status; do
            sed -n 's/^owner_pid *: *\([0-9][0-9]*\).*/\1/p' "$f" 2>/dev/null || true
        done
        for p in $(pgrep -x ffmpeg 2>/dev/null || true); do
            if tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null | grep -q 'hw:Loopback'; then echo "$p"; fi
        done
    } | while read -r pid; do
        # owner_pid puo' essere un thread del processo: si porta tutto al pid del processo (Tgid)
        sed -n 's/^Tgid:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null || true
    done | sort -un | while read -r pid; do
        [ -n "$pid" ] || continue
        echo "$pid/$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | cut -c1-70 | sed 's/ *$//')"
    done
}

loopback_attendi_libera() { # [secondi]: 0 = libera; 1 = scaduto il tempo (chi la tiene resta in LOOPBACK_OCCUPATA_DA)
    local max=${1:-$LOOPBACK_ATTESA_MAX} t0=$SECONDS ultimo=-100 chi
    while true; do
        chi=$(loopback_occupanti | paste -sd ',' -)
        if [ -z "$chi" ]; then LOOPBACK_OCCUPATA_DA=; return 0; fi
        LOOPBACK_OCCUPATA_DA=$chi
        [ $((SECONDS - t0)) -lt "$max" ] || return 1
        if [ $((SECONDS - ultimo)) -ge 10 ]; then
            echo "scheda Loopback occupata da $chi: aspetto (fino a ${max} s, passati $((SECONDS - t0)) s)"
            ultimo=$SECONDS
        fi
        sleep 1
    done
}

loopback_ferma_feeder() { # <pid di ffmpeg>: lo ferma, aspetta che sia morto (TERM, dopo 8 s KILL) e che la scheda sia libera
    local pid=${1:-} i
    [ -n "$pid" ] || return 0
    kill "$pid" 2>/dev/null || true
    for i in $(seq 1 16); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
    done
    kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null || true
    return 0
}

# loopback_rilascia: ferma tutto cio' che la prova tiene sulla scheda e aspetta che sia libera; idempotente (si chiama
# dalla riga finale e dalla trap di uscita). Usa le variabili dello script chiamante: FEEDER (pid di ffmpeg o vuoto),
# PRIMA_ACCESA (1 = c'e' una VM sua da spegnere), PORTA (porta adb della VM), AVVIO_QEMU, e D (o LOG) per spegnimento.txt.
loopback_rilascia() {
    local f=${FEEDER:-} fatto=0
    FEEDER=
    if [ -n "$f" ]; then fatto=1; loopback_ferma_feeder "$f"; fi
    if [ "${PRIMA_ACCESA:-0}" = 1 ]; then
        fatto=1
        PRIMA_ACCESA=0
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"${D:-$LOG}/spegnimento.txt" 2>&1 || true
    fi
    # se non c'era nulla di nostro da fermare la scheda puo' essere di altri: non si aspetta e non si dice nulla
    [ "$fatto" = 1 ] || return 0
    loopback_attendi_libera "$LOOPBACK_ATTESA_RILASCIO" >/dev/null || echo "ATTENZIONE: la scheda Loopback risulta ancora occupata da $LOOPBACK_OCCUPATA_DA"
    return 0
}
