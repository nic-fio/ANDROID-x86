#!/usr/bin/env bash
# Immagine disco della live (binario 2-A): GPT con ESP (systemd-boot, menu, kernel, tre ramdisk)
# e le partizioni erofs di sistema come partizioni separate (niente super: lo stadio zero le monta
# da se', vedi live/stadio-zero/chuwi-live-init.c). Si appoggia a avvio/crea-immagine.sh.
# Da lanciare sul server come utente nicfio. Ultima riga: "IMMAGINE LIVE: OK <percorso>" o "NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
DIR=$(dirname "$(readlink -f "$0")")
RADICE=$(dirname "$DIR")
LAVORO=/media/CHUWI-ANDROID
LOG=${CREA_IMMAGINE_LOG:-$LAVORO/log}

# Partizioni di sistema che lo stadio zero si aspetta (nome GPT = file nella cartella dei prodotti).
PARTI_SISTEMA=(system vendor product system_ext system_dlkm)
# PARTIZIONI EXTRA: voci "nome=file" oppure "nome=MiB" (vuota, NON formattata), aggiunte come --parte.
PARTI_EXTRA=()
# Partizioni extra formattate ext4 qui (nome=MiB): chuwi-log e' la riserva dei registri della
# diagnosi (binario 2-C, live/diagnosi/), cercata per nome GPT sul solo disco di avvio.
PARTI_EXT4=(chuwi-log=512)
# Con --consegna (variante di consegna, R-A10): niente chuwi-log e niente chuwi-rapporti sulla chiavetta.
# Con --amici (F5 di R-F): niente chuwi-rapporti (serviva solo alla Diagnostica, che nelle amici non c'e'); chuwi-log resta
# (la scatola nera, invisibile, ci scrive i registri).
consegna=0

usage() {
    cat <<'EOS'
uso: crea-immagine-live.sh <cartella dei prodotti> <immagine di uscita> [opzioni]
Opzioni: --console-seriale (console=ttyS0 loglevel=7, per le prove), --mostra-tocchi (androidboot.chuwi.mostra_tocchi=1: show_touches e posizione del puntatore
         accesi dopo l'avvio, solo build debuggable), --selinux enforcing|permissive (solo diagnosi), --cmdline TESTO (ripetibile),
         --timeout SEC, --titolo TESTO, --bootloader FILE (passate a crea-immagine.sh),
         --consegna (immagine di consegna: niente partizioni chuwi-log e chuwi-rapporti, vedi CHUWI_CONSEGNA),
         --amici (immagine amici: niente chuwi-rapporti, chuwi-log resta per la scatola nera).
La cartella dei prodotti e' out/target/product/<nome>/ (servono kernel, ramdisk.img,
vendor_ramdisk.img, system/vendor/product/system_ext/system_dlkm.img, super_empty.img).
Il menu e' quello di avvio/menu (--menu, due voci: live e Installa; attesa predefinita 5 s): la modalita' (chuwi.live=) la sceglie il menu,
qui non si scrive. Si aggiunge androidboot.chuwi_live=1 (serve a device/live/live.rc).
La chiavetta ha: ESP, le cinque partizioni di sistema erofs, metadata (16 MiB, ext4 vuoto),
una "super" segnaposto (crea-immagine.sh la richiede) e una "userdata" segnaposto da 1 MiB:
userdata vera sta in RAM (zram).
EOS
}
prodotti=""; uscita=""; passa=(); extra=(); selinux=""
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --selinux) selinux=$2; shift 2 ;;
        --consegna) consegna=1; PARTI_EXT4=(); passa+=(--rapporti-mib 0); shift ;;
        --amici) passa+=(--rapporti-mib 0); shift ;;
        --console-seriale) extra+=(--cmdline console=ttyS0 --cmdline loglevel=7); shift ;;
        --mostra-tocchi) extra+=(--cmdline androidboot.chuwi.mostra_tocchi=1); shift ;;
        --cmdline | --timeout | --titolo | --bootloader) passa+=("$1" "$2"); shift 2 ;;
        -*) echo "opzione sconosciuta: $1" >&2; exit 2 ;;
        *) if [ -z "$prodotti" ]; then prodotti=$1; elif [ -z "$uscita" ]; then uscita=$1; else echo "troppi parametri" >&2; exit 2; fi; shift ;;
    esac
done
[ -n "$prodotti" ] && [ -n "$uscita" ] || { usage >&2; exit 2; }
no() { echo "IMMAGINE LIVE: NO ($1)"; exit 1; }
for f in kernel ramdisk.img vendor_ramdisk.img super_empty.img "${PARTI_SISTEMA[@]/%/.img}"; do
    [ -f "$prodotti/$f" ] || no "manca $f in $prodotti"
done
# AVVIO e' la cartella di avvio/ della stessa copia del progetto (sul server: progetto/avvio)
CREA=$RADICE/avvio/crea-immagine.sh
[ -f "$CREA" ] || no "manca $CREA"
tmp=$(mktemp -d "$LAVORO/lavoro/2-A/tmp.XXXXXX" 2>/dev/null || mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash "$DIR/costruisci-stadio-zero.sh" "$prodotti" "$tmp/stadio-zero.cpio.lz4" || no "stadio zero non costruito"

# kernel_cmdline.txt dei prodotti: androidboot.hardware -> --hardware, il resto in --cmdline
hardware=""; resto=()
if [ -f "$prodotti/kernel_cmdline.txt" ]; then
    read -r -a parole <<<"$(tr '\n' ' ' <"$prodotti/kernel_cmdline.txt")"
    for p in "${parole[@]}"; do
        case "$p" in
            androidboot.hardware=*) [ -n "$hardware" ] || hardware=${p#androidboot.hardware=} ;;
            androidboot.boot_part_uuid=*) ;;
            androidboot.selinux=*) resto+=("androidboot.selinux=${selinux:-${p#androidboot.selinux=}}") ;;
            *) resto+=("$p") ;;
        esac
    done
fi
args=(--kernel "$prodotti/kernel" --initrd "$prodotti/vendor_ramdisk.img" --initrd "$prodotti/ramdisk.img"
    --initrd "$tmp/stadio-zero.cpio.lz4" --super "$prodotti/super_empty.img" --out "$uscita" --menu)
for s in "${PARTI_SISTEMA[@]}"; do args+=(--parte "$s=$prodotti/$s.img"); done
args+=(--parte userdata=1)
for x in "${PARTI_EXTRA[@]}"; do args+=(--parte "$x"); done
for x in "${PARTI_EXT4[@]}"; do
    nome=${x%%=*}; mib=${x#*=}
    mke2fs -t ext4 -q -F -L "$nome" "$tmp/$nome.img" "${mib}M" || no "formattazione ext4 di $nome non riuscita"
    args+=(--parte "$nome=$tmp/$nome.img")
done
[ -z "$hardware" ] || args+=(--hardware "$hardware")
[ "${#resto[@]}" -eq 0 ] || args+=(--cmdline "${resto[*]}")
args+=(--cmdline androidboot.chuwi_live=1 "${extra[@]}" "${passa[@]}")
if bash "$CREA" "${args[@]}"; then echo "IMMAGINE LIVE: OK $uscita"; else no "crea-immagine.sh ha fallito"; fi
