#!/usr/bin/env bash
# Lettura della scatola nera (binario S): da Debian sul tablet, dopo una sessione Android dalla chiavetta di
# sviluppo, copia nel progetto (log/scatola-nera-<data>/) e sul server (/media/CHUWI-ANDROID/log/scatola-nera-<data>/)
# tutto cio' che la scatola nera ha registrato sulla partizione GPT "chuwi-log", e stampa un sommario.
# La partizione si cerca per nome GPT SOLO su dischi rimovibili o USB (mai sul disco interno), si monta in
# sola lettura (sudo con password vuota), si copia e si smonta. Ultima riga: "SCATOLA NERA: SI" oppure
# "SCATOLA NERA: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato. Vedi app/scatola-nera/LEGGIMI.md.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

QUI=$(dirname "$(readlink -f "$0")")
RADICE=$(git -C "$QUI" rev-parse --show-toplevel 2>/dev/null || (cd "$QUI/.." && pwd))
SERVER=${CHUWI_SERVER:-nicfio@192.168.0.2}
SERVER_LOG=/media/CHUWI-ANDROID/log
SUDO_PASS=${CHUWI_SUDO_PASS:-}

usage() {
    cat <<'EOF'
uso: leggi-scatola-nera.sh [--senza-server] [--cartella <dest>] [--immagine <file>] [--dispositivo <partizione>]
     leggi-scatola-nera.sh --help

Da lanciare sul tablet sotto Debian, con la chiavetta di sviluppo collegata (dopo una sessione Android).
  1. cerca la partizione GPT "chuwi-log" fra i dischi RIMOVIBILI o USB (mai il disco interno);
  2. la monta in sola lettura (sudo, password vuota: echo "" | sudo -S); se il file system non e' stato chiuso
     bene (spegnimento di colpo) riprova con "noload", senza riparare nulla;
  3. copia tutto in <progetto>/log/scatola-nera-<AAAAMMGG-HHMM>/ (log/ non e' tracciato da git) e, se il server
     risponde, in /media/CHUWI-ANDROID/log/scatola-nera-<AAAAMMGG-HHMM>/;
  4. smonta; per ogni avvio crea kmsg-datato.log (le righe del kernel con data e ora, ricavate dalle righe
     "chuwi-nera: ORA" che la scatola nera scrive ogni 30 s); stampa un sommario (avvii, durata, fotografie,
     segnalibri, dimensione).
  --senza-server   non copia sul server
  --cartella DEST  copia in DEST invece che in log/scatola-nera-<data>/ del progetto
  --immagine FILE  invece della chiavetta, un file immagine disco (per le prove sul server: losetup in sola lettura)
  --dispositivo P  usa la partizione P (per esempio /dev/sda3) invece di cercarla; si rifiuta se P non e' su un
                   disco rimovibile o USB (a meno di --immagine)
Variabili: CHUWI_SERVER (nicfio@192.168.0.2), CHUWI_SUDO_PASS (vuota).
Ultima riga: "SCATOLA NERA: SI" oppure "SCATOLA NERA: NO (<motivo>)".
EOF
}

SENZA_SERVER=0
DEST=
IMMAGINE=
DISPOSITIVO=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --senza-server) SENZA_SERVER=1 ;;
        --cartella) DEST=${2:?--cartella richiede una cartella}; shift ;;
        --immagine) IMMAGINE=${2:?--immagine richiede un file}; shift ;;
        --dispositivo) DISPOSITIVO=${2:?--dispositivo richiede una partizione}; shift ;;
        *) echo "leggi-scatola-nera.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
    esac
    shift
done

fine() { # $1 = SI | NO, $2 = motivo
    if [ "$1" = SI ]; then
        echo "SCATOLA NERA: SI${2:+ ($2)}"
        exit 0
    fi
    echo "SCATOLA NERA: NO ($2)"
    exit 1
}
sudo_() { printf '%s\n' "$SUDO_PASS" | sudo -S -p '' "$@"; }

TS=$(date +%Y%m%d-%H%M)
[ -n "$DEST" ] || DEST=$RADICE/log/scatola-nera-$TS
MONTE=
MONTATO_DA_NOI=0
LOOP=
trap '
    set +e
    if [ "$MONTATO_DA_NOI" = 1 ] && [ -n "$MONTE" ]; then sudo_ umount "$MONTE" 2>/dev/null; rmdir "$MONTE" 2>/dev/null; fi
    if [ -n "$LOOP" ]; then sudo_ losetup -d "$LOOP" 2>/dev/null; fi
' EXIT

# --- 1. la partizione -----------------------------------------------------------------------------------
PART=
if [ -n "$IMMAGINE" ]; then
    [ -f "$IMMAGINE" ] || fine NO "immagine non trovata: $IMMAGINE"
    LOOP=$(sudo_ losetup -r -P -f --show "$IMMAGINE") || fine NO "losetup su $IMMAGINE non riuscito"
    udevadm settle 2>/dev/null || true
    sleep 1
    PART=$(lsblk -rpno NAME,PARTLABEL "$LOOP" | awk '$2 == "chuwi-log" { print $1; exit }')
    [ -n "$PART" ] || fine NO "nessuna partizione chuwi-log in $IMMAGINE"
else
    disco_ok() { # $1 = disco (percorso): rimovibile o su USB
        local d=$1 n rimov tran
        n=${d##*/}
        rimov=$(cat "/sys/block/$n/removable" 2>/dev/null || echo 0)
        tran=$(lsblk -dno TRAN "$d" 2>/dev/null | tr -d ' ' || true)
        [ "$rimov" = 1 ] || [ "$tran" = usb ]
    }
    if [ -n "$DISPOSITIVO" ]; then
        [ -b "$DISPOSITIVO" ] || fine NO "non e' un dispositivo a blocchi: $DISPOSITIVO"
        d=/dev/$(lsblk -no PKNAME "$DISPOSITIVO" | head -n 1)
        disco_ok "$d" || fine NO "$DISPOSITIVO non e' su un disco rimovibile o USB: mi rifiuto"
        PART=$DISPOSITIVO
    else
        trovate=()
        while read -r nome etichetta padre; do
            [ "$etichetta" = chuwi-log ] || continue
            [ -n "$padre" ] || continue
            if disco_ok "/dev/$padre"; then
                trovate+=("$nome")
            else
                echo "salto $nome: il disco /dev/$padre non e' rimovibile ne' USB (disco interno?)"
            fi
        done < <(lsblk -rpno NAME,PARTLABEL,PKNAME 2>/dev/null)
        [ ${#trovate[@]} -gt 0 ] || fine NO "nessuna partizione chuwi-log su dischi rimovibili o USB (chiavetta collegata?)"
        PART=${trovate[0]}
        [ ${#trovate[@]} -eq 1 ] || echo "piu' partizioni chuwi-log (${trovate[*]}): uso $PART"
    fi
fi
echo "partizione: $PART"

# --- 2. montaggio in sola lettura -------------------------------------------------------------------------
MONTE=$(lsblk -no MOUNTPOINT "$PART" | head -n 1)
if [ -n "$MONTE" ]; then
    echo "gia' montata in $MONTE: la uso senza smontarla"
else
    MONTE=$(mktemp -d /tmp/scatola-nera.XXXXXX)
    if sudo_ mount -o ro,nosuid,nodev,noexec "$PART" "$MONTE" 2>/dev/null; then
        MONTATO_DA_NOI=1
    elif sudo_ mount -o ro,noload,nosuid,nodev,noexec "$PART" "$MONTE" 2>/dev/null; then
        MONTATO_DA_NOI=1
        echo "montata con noload (file system non chiuso bene: gli ultimi secondi potrebbero mancare)"
    else
        rmdir "$MONTE" 2>/dev/null || true
        MONTE=
        fine NO "montaggio di $PART non riuscito"
    fi
fi

# --- 3. copia ------------------------------------------------------------------------------------------------
mkdir -p "$DEST"
sudo_ cp -a "$MONTE"/. "$DEST"/ || fine NO "copia in $DEST non riuscita"
sudo_ chown -R "$(id -u):$(id -g)" "$DEST" || true
chmod -R u+rwX "$DEST" || true
if [ "$MONTATO_DA_NOI" = 1 ]; then
    sudo_ umount "$MONTE" 2>/dev/null && rmdir "$MONTE" 2>/dev/null || true
    MONTATO_DA_NOI=0
fi
shopt -s nullglob
AVVII=("$DEST"/avvio-*/)
[ ${#AVVII[@]} -gt 0 ] || fine NO "la partizione non contiene nessun avvio (avvio-*): scatola nera mai partita?"

# --- 4. kmsg con la data -------------------------------------------------------------------------------------
datazione() { # $1 = cartella di un avvio: scrive kmsg-datato.log
    python3 -I - "$1" <<'PYEOF' || true
import calendar, glob, re, sys, time
cart = sys.argv[1]
righe = []
for f in sorted(glob.glob(cart + "/kmsg-*.log")):
    with open(f, "r", errors="replace") as fh:
        righe.extend(fh.read().split("\n"))
rec = re.compile(r"^(\d+),(\d+),(\d+),[^;]*;(.*)$")
ori = re.compile(r"chuwi-nera: ORA (\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) (\S+) epoch=(\d+)")
marc = []
for r in righe:
    m = rec.match(r)
    if m:
        o = ori.search(m.group(4))
        if o:
            # ora "a muro" di Android (nel suo fuso) come numero di secondi, per sommare la differenza di tempo kernel
            muro = calendar.timegm(time.strptime(o.group(1), "%Y-%m-%d %H:%M:%S"))
            marc.append((int(m.group(3)) / 1e6, muro, o.group(2)))
if not marc:
    sys.exit(0)
marc.sort()
out = open(cart + "/kmsg-datato.log", "w")
j = 0
for r in righe:
    m = rec.match(r)
    if not m:
        if r.strip():
            out.write("                              " + r.strip() + "\n")
        continue
    t = int(m.group(3)) / 1e6
    while j + 1 < len(marc) and marc[j + 1][0] <= t:
        j += 1
    ep = marc[j][1] + (t - marc[j][0])
    out.write("%s.%03d %s [%10.3f] %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(int(ep))), int((ep - int(ep)) * 1000), marc[j][2], t, m.group(4)))
out.close()
PYEOF
}
if command -v python3 >/dev/null 2>&1; then
    for a in "${AVVII[@]}"; do datazione "${a%/}"; done
fi

# --- 5. server ----------------------------------------------------------------------------------------------------
NOTA_SERVER=
if [ "$SENZA_SERVER" = 0 ]; then
    NOME_DEST=scatola-nera-$TS
    if tar -C "$DEST" -cf - . | ssh -o BatchMode=yes -o ConnectTimeout=8 "$SERVER" "mkdir -p '$SERVER_LOG/$NOME_DEST' && tar -C '$SERVER_LOG/$NOME_DEST' -xf -" 2>/dev/null; then
        NOTA_SERVER="copiata anche sul server: $SERVER_LOG/$NOME_DEST"
    else
        NOTA_SERVER="copia sul server NON riuscita (server non raggiunto?)"
    fi
fi

# --- 6. sommario ---------------------------------------------------------------------------------------------------
echo
echo "== Sommario: $DEST"
estremi() { # $1 = cartella avvio: stampa "prima ultima durata_s" dalle intestazioni delle fotografie
    cat /dev/null "$1"/foto-*.txt 2>/dev/null | sed -n 's/^=== FOTOGRAFIA ([a-z]*) \(.*\) epoch=\([0-9]*\) uptime=.*/\2 \1/p' | sed -n '1p;$p' | awk 'NR == 1 { a = $1; da = $0 } { b = $1; db = $0 } END { if (a != "") printf "%s|%s|%d\n", da, db, b - a }'
}
TOT_SEG=0
for a in "${AVVII[@]}"; do
    a=${a%/}
    nome=${a##*/}
    nfoto=$(cat /dev/null "$a"/foto-*.txt 2>/dev/null | grep -c '^=== FOTOGRAFIA' || true)
    nseg=$(find "$a" -maxdepth 1 -type d -name 'segnalibro-*' | wc -l)
    TOT_SEG=$((TOT_SEG + nseg))
    salti=$(cat /dev/null "$a"/foto-*.txt 2>/dev/null | grep -c '^ATTENZIONE' || true)
    dim=$(du -sh "$a" | cut -f1)
    e=$(estremi "$a" || true)
    if [ -n "$e" ]; then
        durata=$(echo "$e" | cut -d'|' -f3)
        durata_txt="$((durata / 3600)) h $((durata % 3600 / 60)) min (fotografie dal $(echo "$e" | cut -d'|' -f1 | cut -d' ' -f2-3) al $(echo "$e" | cut -d'|' -f2 | cut -d' ' -f2-3))"
    else
        durata_txt="nessuna fotografia"
    fi
    echo "- $nome: $durata_txt; $nfoto fotografie; $nseg segnalibri; $salti salti di orologio/sospensione; $dim"
    for s in "$a"/segnalibro-*/; do
        [ -d "$s" ] || continue
        echo "    ${s%/}: $(ls "${s%/}" | tr '\n' ' ')"
    done
done
echo "Avvii: ${#AVVII[@]}; segnalibri: $TOT_SEG; dimensione totale: $(du -sh "$DEST" | cut -f1)"
[ -z "$NOTA_SERVER" ] || echo "$NOTA_SERVER"
case "$NOTA_SERVER" in *"NON riuscita"*) fine SI "copia sul server non riuscita" ;; esac
fine SI
