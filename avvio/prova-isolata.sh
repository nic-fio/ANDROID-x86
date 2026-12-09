#!/usr/bin/env bash
# Prova in isolamento del binario 1-E (avvio UEFI): costruisce con crea-immagine.sh un'immagine di
# prova, la avvia in QEMU con firmware UEFI (OVMF) SENZA passare kernel o ramdisk a QEMU e
# verifica sulla console seriale la catena d'avvio: firmware -> systemd-boot -> voce -> kernel.
# Non serve che Android parta (ramdisk e super sono finti). Da lanciare sul server come nicfio.
# Ultima riga: "PROVA: SI" oppure "PROVA: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${CREA_IMMAGINE_LOG:-$LAVORO/log}
NOME=prova-isolata
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
KERNEL_PREDEFINITO=$LAVORO/kernel/out/arch/x86/boot/bzImage
OVMF_CODE_PREDEFINITO=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS_PREDEFINITO=/usr/share/OVMF/OVMF_VARS_4M.fd
# Cartella di sysfs con cpu_core/ e cpu_atom/; si cambia solo nelle prove (host ibrido simulato).
SYSFS_CPU=${PROVA_SYSFS_PROVA:-/sys/devices}

usage() {
    cat <<'EOF'
uso: prova-isolata.sh [--kernel <bzImage>] [--bootloader <systemd-bootx64.efi>] [--secondi N]
     prova-isolata.sh --stato
     prova-isolata.sh --help

Costruisce un'immagine di prova (kernel vero, ramdisk e super finti) con crea-immagine.sh e la
avvia in QEMU/KVM con OVMF, disco NVMe, console seriale. QEMU NON riceve ne' -kernel ne' -initrd:
deve trovarli da solo il bootloader dentro l'immagine. Il risultato e' SI se nel registro seriale
compaiono, in ordine:
  1. l'avvio dal disco da parte del firmware (BdsDxe ... starting Boot0001),
  2. il menu di systemd-boot con il titolo della voce,
  3. la riga di comando del kernel con initrd=... e androidboot.boot_part_uuid=<uuid dell'immagine>,
  4. il kernel che riconosce le partizioni GPT del disco (nvme0n1: p1 p2 p3).
Poi QEMU viene spento.

  --kernel FILE       kernel da usare (predefinito: kernel/out/arch/x86/boot/bzImage sul server)
  --bootloader FILE   binario EFI di systemd-boot (predefinito: quello di crea-immagine.sh)
  --secondi N         tempo massimo di QEMU (predefinito: 40)
  --stato             stampa la riga di stato dell'ultima esecuzione
  -h, --help          mostra questo aiuto

CPU: su host ibrido (cpu_core e cpu_atom non vuoti in /sys/devices) QEMU parte vincolato ai soli
core veloci con taskset, come l'emulatore (SERVER.md, fase 1.0).
Variabili: OVMF_CODE, OVMF_VARS (percorsi del firmware; predefiniti in /usr/share/OVMF).
Registro: /media/CHUWI-ANDROID/log/prova-isolata-<AAAA-MM-GG-HHMMSS>.log (e .seriale con la console)
Stato (una riga): /media/CHUWI-ANDROID/log/prova-isolata.stato
EOF
}

errore_uso() {
    echo "prova-isolata.sh: $1" >&2
    echo "provare: prova-isolata.sh --help" >&2
    exit 2
}

kernel=$KERNEL_PREDEFINITO
bootloader=""
secondi=40
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --kernel | --bootloader | --secondi)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --kernel) kernel=$2 ;;
                --bootloader) bootloader=$2 ;;
                --secondi) secondi=$2 ;;
            esac
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
[[ "$secondi" =~ ^[0-9]+$ ]] && [ "$secondi" -ge 5 ] || errore_uso "--secondi non valido: $secondi (minimo 5)"

[ -d "$LOG" ] || { echo "prova-isolata.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
SERIALE=$LOG/$NOME-$data.seriale
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

motivo="errore imprevisto"
finale=0
tmp=""
trap 'rc=$?
      [ -z "$tmp" ] || rm -rf "$tmp"
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "PROVA: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== prova-isolata.sh: $(date '+%F %T') ==="

ovmf_code=${OVMF_CODE:-$OVMF_CODE_PREDEFINITO}
ovmf_vars=${OVMF_VARS:-$OVMF_VARS_PREDEFINITO}
motivo="firmware UEFI non trovato ($ovmf_code / $ovmf_vars): pacchetto Debian ovmf"
[ -r "$ovmf_code" ] && [ -r "$ovmf_vars" ] || exit 1
motivo="qemu-system-x86_64 non installato (pacchetto Debian qemu-system-x86)"
command -v qemu-system-x86_64 >/dev/null 2>&1 || exit 1
motivo="/dev/kvm non accessibile all'utente $(id -un)"
[ -r /dev/kvm ] && [ -w /dev/kvm ] || exit 1
motivo="manca il comando cpio (pacchetto Debian cpio)"
command -v cpio >/dev/null 2>&1 || exit 1
motivo="kernel non trovato: $kernel"
[ -f "$kernel" ] || exit 1

# Vincolo di CPU come in avvia-emulatore.sh (host ibrido: solo core veloci).
vincolo=()
veloci=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_core/cpus" || true)
efficienti=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_atom/cpus" || true)
if [ -n "$veloci" ] && [ -n "$efficienti" ]; then
    motivo="taskset non installato (serve su host ibrido)"
    command -v taskset >/dev/null 2>&1 || exit 1
    vincolo=(taskset -c "$veloci")
    say "CPU di QEMU: $veloci (host ibrido, solo core veloci)"
else
    say "CPU di QEMU: tutte (host non ibrido)"
fi

tmp=$(mktemp -d "$LOG/$NOME.XXXXXX")

# Ramdisk valida ma inutile (un solo file), super finto da 4 MiB.
motivo="preparazione degli ingredienti finti non riuscita"
echo "ramdisk di prova" >"$tmp/leggimi"
(cd "$tmp" && echo leggimi | cpio -o -H newc 2>/dev/null | gzip -1 >"$tmp/ramdisk.gz")
head -c 4194304 /dev/zero >"$tmp/super.img"

opzioni=("$DIR/crea-immagine.sh" --kernel "$kernel" --initrd "$tmp/ramdisk.gz" --super "$tmp/super.img"
    --out "$tmp/prova.img" --parte userdata=8 --cmdline console=ttyS0 --cmdline loglevel=7 --cmdline panic=-1 --timeout 3)
[ -z "$bootloader" ] || opzioni+=(--bootloader "$bootloader")
motivo="crea-immagine.sh ha fallito (vedere $REG)"
CREA_IMMAGINE_LOG=$LOG bash "${opzioni[@]}" >>"$REG" 2>&1 || {
    motivo=$(grep -h '^IMMAGINE: NO' "$REG" | tail -n 1 | sed 's/^IMMAGINE: NO (\(.*\))$/crea-immagine.sh: \1/')
    exit 1
}
uuid=$(sed -n 's/^uuid partizione esp: //p' "$tmp/prova.img.info")
titolo="CHUWI-ANDROID"
say "Immagine di prova costruita, UUID della partizione EFI: $uuid"

cp "$ovmf_vars" "$tmp/vars.fd"
say "Avvio QEMU (UEFI, NVMe, senza -kernel e senza -initrd), al massimo ${secondi}s"
motivo="QEMU non e' partito (vedere $SERIALE)"
# La fine per tempo (124) e' normale: il kernel di prova non ha un sistema da avviare.
set +e
timeout "$secondi" "${vincolo[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 2 -m 2048 \
    -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
    -drive if=pflash,format=raw,file="$tmp/vars.fd" \
    -drive if=none,id=disco,format=raw,file="$tmp/prova.img" -device nvme,serial=prova0,drive=disco \
    -nographic -no-reboot >"$SERIALE.grezzo" 2>&1 </dev/null
rc=$?
set -e
# Si tolgono i codici di controllo del terminale per poter cercare nel testo.
sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$SERIALE.grezzo" | tr -d '\r' >"$SERIALE"
rm -f "$SERIALE.grezzo"
say "QEMU terminato (codice $rc); console seriale in $SERIALE"

cerca() { # descrizione, espressione: vera se la riga c'e'; scrive l'esito nel registro
    if grep -q -- "$2" "$SERIALE"; then
        say "  [ok] $1"
    else
        say "  [manca] $1"
        return 1
    fi
}
esito=0
cerca "il firmware avvia il disco (BdsDxe starting Boot0001)" 'BdsDxe: starting Boot0001' || esito=1
cerca "il menu di systemd-boot mostra la voce \"$titolo\"" "$titolo" || esito=1
cerca "il kernel riceve initrd=\\android\\ramdisk.img" 'Command line: initrd=\\android\\ramdisk.img' || esito=1
cerca "il kernel riceve androidboot.boot_part_uuid=$uuid" "Command line:.*androidboot.boot_part_uuid=$uuid" || esito=1
cerca "il kernel riconosce le partizioni GPT (nvme0n1: p1 p2 p3)" 'nvme0n1: p1 p2 p3' || esito=1
cerca "il kernel disimpacchetta la ramdisk" 'Unpacking initramfs\|Trying to unpack rootfs image as initramfs' || esito=1
motivo="la catena d'avvio non e' completa (righe [manca] sopra; console in $SERIALE)"
[ "$esito" -eq 0 ] || exit 1

finale=1
echo "FINITO OK" >"$STATO"
say "PROVA: SI"
