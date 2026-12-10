#!/usr/bin/env bash
# Costruisce l'immagine disco avviabile da UEFI a partire dalla cartella dei prodotti di una build
# di AOSP (out/target/product/<nome>/): ricava gli ingredienti e chiama crea-immagine.sh.
# Da lanciare sul server come utente nicfio, senza root.
# Ultima riga: "IMMAGINE: OK <percorso>" oppure "IMMAGINE: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${CREA_IMMAGINE_LOG:-$LAVORO/log}
NOME=immagine-da-prodotti
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")

usage() {
    cat <<'EOF'
uso: immagine-da-prodotti.sh <cartella dei prodotti> <immagine di uscita> [opzioni]
     immagine-da-prodotti.sh --stato
     immagine-da-prodotti.sh --help

Costruisce, con crea-immagine.sh, l'immagine disco (GPT + partizione EFI con systemd-boot +
partizioni di Android) dai prodotti di una build. Cerca nella cartella dei prodotti:
  kernel               bzImage con EFI stub                              (obbligatorio)
  vendor_ramdisk.img   ramdisk vendor, caricata per prima                (obbligatoria)
  ramdisk.img          ramdisk generica, caricata per seconda            (obbligatoria)
  super.img            partizione dinamica, non sparsa (o sparsa: si converte)  (obbligatorio)
  userdata.img         contenuto della partizione "userdata" (se manca: vuota, la formatta
                       Android al primo avvio)
  kernel_cmdline.txt   parametri del kernel: androidboot.hardware=NOME diventa --hardware, il
                       resto va in --cmdline (senza duplicare androidboot.hardware)  (facoltativo)
L'ordine vendor poi generica e' quello di un bootloader Android (vendor_boot, poi init_boot) e
quello verificato in QEMU: il primo stadio trova fstab e moduli della vendor e l'init della generica.
La partizione "metadata" (ext4, 16 MiB) la crea e formatta crea-immagine.sh. vbmeta.img non si
usa: con AVB spento nel fstab non serve (e crea-immagine.sh passa lo stato "orange").
Nessun nome di dispositivo e' scritto qui: tutto viene dai file dei prodotti.

Opzioni:
  --console-seriale   aggiunge console=ttyS0 loglevel=7 (per le prove in QEMU; non per la chiavetta)
  --cmdline TESTO     altri parametri per il kernel (ripetibile)
  --bootloader FILE   binario EFI di systemd-boot (predefinito: quello di crea-immagine.sh)
  --titolo TESTO      titolo della voce di menu
  --timeout SEC       attesa del menu in secondi
  --menu              menu di avvio con piu' voci (vedere crea-immagine.sh --help)
  --stato             stampa la riga di stato dell'ultima esecuzione
  -h, --help          mostra questo aiuto

Per non essere disturbati da una compilazione in corso, copiare prima i prodotti in una cartella
propria e passare quella. Registro: /media/CHUWI-ANDROID/log/immagine-da-prodotti-<data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/immagine-da-prodotti.stato
EOF
}

errore_uso() {
    echo "immagine-da-prodotti.sh: $1" >&2
    echo "provare: immagine-da-prodotti.sh --help" >&2
    exit 2
}

prodotti=""
uscita=""
console=0
extra=()
passa=() # opzioni inoltrate a crea-immagine.sh
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --console-seriale) console=1; shift ;;
        --menu) passa+=("$1"); shift ;;
        --cmdline) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; extra+=("$2"); shift 2 ;;
        --bootloader | --titolo | --timeout)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            passa+=("$1" "$2")
            shift 2
            ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *)
            if [ -z "$prodotti" ]; then prodotti=$1
            elif [ -z "$uscita" ]; then uscita=$1
            else errore_uso "troppi parametri: $1"; fi
            shift
            ;;
    esac
done
[ -n "$prodotti" ] || errore_uso "manca la cartella dei prodotti"
[ -n "$uscita" ] || errore_uso "manca l'immagine di uscita"

[ -d "$LOG" ] || { echo "immagine-da-prodotti.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
REG=$LOG/$NOME-$(date +%F-%H%M%S).log
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

motivo="errore imprevisto"
finale=0
trap 'if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "IMMAGINE: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT
echo "IN CORSO" >"$STATO"
say "=== immagine-da-prodotti.sh: $prodotti -> $uscita, $(date '+%F %T') ==="

motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
for f in kernel vendor_ramdisk.img ramdisk.img super.img; do
    motivo="manca $f nella cartella dei prodotti ($prodotti)"
    [ -f "$prodotti/$f" ] || exit 1
done

args=(--kernel "$prodotti/kernel" --initrd "$prodotti/vendor_ramdisk.img" --initrd "$prodotti/ramdisk.img"
    --super "$prodotti/super.img" --out "$uscita")
[ ! -f "$prodotti/userdata.img" ] || args+=(--parte "userdata=$prodotti/userdata.img")

# kernel_cmdline.txt: androidboot.hardware=NOME -> --hardware; il resto -> --cmdline.
hardware=""
resto=()
if [ -f "$prodotti/kernel_cmdline.txt" ]; then
    motivo="lettura di kernel_cmdline.txt non riuscita"
    read -r -a parole <<<"$(tr '\n' ' ' <"$prodotti/kernel_cmdline.txt")"
    for p in "${parole[@]}"; do
        case "$p" in
            androidboot.hardware=*) [ -n "$hardware" ] || hardware=${p#androidboot.hardware=} ;;
            androidboot.boot_part_uuid=*) say "kernel_cmdline.txt: $p ignorato (lo genera crea-immagine.sh)" ;;
            *) resto+=("$p") ;;
        esac
    done
fi
# Android legge il PRIMO androidboot.<chiave> della riga di comando: un parametro androidboot.* dato
# con --cmdline (es. androidboot.selinux=enforcing per una prova) deve quindi SOSTITUIRE quello
# letto dal file, non seguirlo.
for e in "${extra[@]}"; do
    for w in $e; do
        case "$w" in
            androidboot.*=*)
                nuovo=()
                for p in "${resto[@]}"; do
                    [ "${p%%=*}" = "${w%%=*}" ] && say "kernel_cmdline.txt: $p sostituito da $w" || nuovo+=("$p")
                done
                resto=("${nuovo[@]}")
                ;;
        esac
    done
done
[ -z "$hardware" ] || args+=(--hardware "$hardware")
[ "${#resto[@]}" -eq 0 ] || args+=(--cmdline "${resto[*]}")
[ "$console" -eq 0 ] || args+=(--cmdline console=ttyS0 --cmdline loglevel=7)
for e in "${extra[@]}"; do args+=(--cmdline "$e"); done
args+=("${passa[@]}")

say "hardware: ${hardware:-(nessuno)}; parametri dal file: ${resto[*]:-(nessuno)}; console seriale: $console"
motivo="crea-immagine.sh ha fallito"
set +e
CREA_IMMAGINE_LOG=$LOG bash "$DIR/crea-immagine.sh" "${args[@]}" 2>&1 | tee -a "$REG"
rc=${PIPESTATUS[0]}
set -e
if [ "$rc" -ne 0 ]; then
    motivo=$(grep -h '^IMMAGINE: NO' "$REG" | tail -n 1 | sed 's/^IMMAGINE: NO (\(.*\))$/\1/' || true)
    [ -n "$motivo" ] || motivo="crea-immagine.sh ha fallito (codice $rc)"
    finale=1
    echo "FALLITO: $motivo" >"$STATO"
    # crea-immagine.sh di norma ha gia' stampato la riga finale (non su un errore d'uso)
    case "$(tail -n 1 "$REG")" in "IMMAGINE: NO"*) ;; *) say "IMMAGINE: NO ($motivo)" ;; esac
    exit 1
fi
finale=1
echo "FINITO OK" >"$STATO"
