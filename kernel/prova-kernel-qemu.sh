#!/usr/bin/env bash
# Prova di isolamento del kernel (binario 1-D, gate di binario 1.2): il nostro kernel, in QEMU
# normale, SENZA moduli caricati e senza ramdisk di Android, trova il disco e monta una radice.
# Da lanciare sul server come utente nicfio. Dura circa un minuto; non usa la rete, ne' adb, ne'
# l'emulatore di Android.
# Ultima riga: "KERNEL: SI" oppure "KERNEL: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # mke2fs sta li'

LAVORO=/media/CHUWI-ANDROID
KERNEL=$LAVORO/kernel
OUT=$KERNEL/out
BZIMAGE=${QEMU_KERNEL:-$OUT/arch/x86/boot/bzImage}
LAV=${CHUWI_PROVA_DIR:-$LAVORO/lavoro/1-D/prova-kernel}
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
ATTESA=${ATTESA:-90}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd

usage() {
    cat <<'EOF'
uso: prova-kernel-qemu.sh [tipo-disco ...]
     prova-kernel-qemu.sh --help

Avvia il kernel (/media/CHUWI-ANDROID/kernel/out/arch/x86/boot/bzImage, o QEMU_KERNEL) in QEMU con
KVM, con un initramfs minimo (kernel/prova/init-minimo.c, compilato in statico) e un disco con una
radice ext4. L'init aspetta il disco, lo monta in sola lettura, legge il marcatore, stampa quanti
moduli sono caricati (devono essere 0: i driver dei dischi sono fissi nel kernel) e spegne.

Tipi di disco provati (predefiniti: tutti): virtio nvme sata usb mmc
  virtio  virtio-blk-pci      -> /dev/vda
  nvme    nvme                -> /dev/nvme0n1
  sata    ide-hd su ahci      -> /dev/sda
  usb     usb-storage su xhci -> /dev/sda
  mmc     sdhci-pci + sd-card -> /dev/mmcblk0
In piu', sempre, una prova con firmware UEFI (OVMF, scheda std) per verificare che lo schermo di
base sia il dispositivo DRM "simpledrm" (framebuffer UEFI), e una prova del firmware: scheda
i82559er, l'init di prova carica a mano mii.ko e e100.ko da un disco "vendor" e accende
l'interfaccia; il kernel deve caricare e100/d101s_ucode.bin da /vendor/firmware
(firmware_class.path), non compresso, dal pacchetto di prepara-per-aosp.sh (CHUWI_MODULI_PREBUILT).
Variabili: QEMU_KERNEL (bzImage da provare), CHUWI_PROVA_DIR (cartella di lavoro), ATTESA (secondi
massimi per prova, 90).
Registri: <cartella di lavoro>/<tipo>.seriale.log
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    -*) echo "prova-kernel-qemu.sh: opzione sconosciuta: $1 (provare --help)" >&2; exit 2 ;;
esac
tipi=("$@")
[ ${#tipi[@]} -gt 0 ] || tipi=(virtio nvme sata usb mmc)
for t in "${tipi[@]}"; do
    case "$t" in virtio | nvme | sata | usb | mmc) ;; *) echo "prova-kernel-qemu.sh: tipo di disco non valido: $t" >&2; exit 2 ;; esac
done

motivo="errore imprevisto"
finale=0
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then echo "KERNEL: NO ($motivo)"; fi' EXIT

for c in qemu-system-x86_64 gcc mke2fs gzip; do
    motivo="comando mancante: $c"
    command -v "$c" >/dev/null 2>&1
done
motivo="kernel non trovato: $BZIMAGE (lanciare compila-kernel.sh)"
[ -f "$BZIMAGE" ]
motivo="gen_init_cpio non trovato in $OUT/usr (compilazione del kernel incompleta)"
[ -x "$OUT/usr/gen_init_cpio" ]
motivo="/dev/kvm non accessibile all'utente $(id -un)"
[ -r /dev/kvm ] && [ -w /dev/kvm ]

mkdir -p "$LAV"
echo "Kernel: $BZIMAGE ($(du -h "$BZIMAGE" | cut -f1)), cartella di lavoro: $LAV"

# --- initramfs: solo /init (statico) e le cartelle di appoggio ---
motivo="compilazione di init-minimo.c non riuscita"
gcc -static -O2 -Wall -o "$LAV/init" "$DIR/prova/init-minimo.c"
cat >"$LAV/initramfs.lista" <<EOF
dir /dev 0755 0 0
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /mnt 0755 0 0
dir /vendor 0755 0 0
file /init $LAV/init 0755 0 0
EOF
motivo="creazione dell'initramfs non riuscita"
"$OUT/usr/gen_init_cpio" "$LAV/initramfs.lista" | gzip -1 >"$LAV/initramfs.img"

# --- disco: ext4 con un marcatore, senza bisogno di root (mke2fs -d) ---
rm -rf "$LAV/radice"
mkdir -p "$LAV/radice"
echo "radice-di-prova" >"$LAV/radice/CHUWI-MARKER"
motivo="creazione dell'immagine ext4 non riuscita"
rm -f "$LAV/radice.img"
mke2fs -q -t ext4 -d "$LAV/radice" "$LAV/radice.img" 16M

# prova <tipo> [uefi]: avvia, aspetta lo spegnimento, controlla il registro. Ritorna 0 se ROOT-OK
# e nessun modulo caricato (e, con uefi, il driver DRM e' simpledrm).
fallimenti=()
prova() {
    local tipo=$1 uefi=${2:-0} nome seriale args=() radice disco_args=() r
    nome=$tipo
    [ "$uefi" -eq 0 ] || nome=$tipo-uefi
    seriale=$LAV/$nome.seriale.log
    : >"$seriale"
    case "$tipo" in
        virtio)
            radice=/dev/vda
            disco_args=(-device "virtio-blk-pci,drive=d0") ;;
        nvme)
            radice=/dev/nvme0n1
            disco_args=(-device "nvme,drive=d0,serial=prova") ;;
        sata)
            radice=/dev/sda
            disco_args=(-device "ide-hd,drive=d0,bus=ide.0") ;;
        usb)
            radice=/dev/sda
            disco_args=(-device "qemu-xhci,id=xhci" -device "usb-storage,drive=d0,bus=xhci.0") ;;
        mmc)
            radice=/dev/mmcblk0
            disco_args=(-device sdhci-pci -device "sd-card,drive=d0") ;;
    esac
    args=(-machine "q35,accel=kvm" -cpu host -smp 2 -m 1024 -display none -vga std -no-reboot
        -serial "file:$seriale"
        -kernel "$BZIMAGE" -initrd "$LAV/initramfs.img"
        -append "console=ttyS0 panic=-1 loglevel=6 prova.radice=$radice"
        -drive "file=$LAV/radice.img,if=none,id=d0,format=raw,snapshot=on" "${disco_args[@]}")
    if [ "$uefi" -eq 1 ]; then
        cp "$OVMF_VARS" "$LAV/OVMF_VARS.fd"
        args+=(-drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF_CODE"
            -drive "if=pflash,format=raw,unit=1,file=$LAV/OVMF_VARS.fd")
    fi
    timeout "$ATTESA" qemu-system-x86_64 "${args[@]}" >"$LAV/$nome.qemu.log" 2>&1 || true
    tr -d '\r' <"$seriale" >"$seriale.tmp" && mv "$seriale.tmp" "$seriale" # la console seriale scrive CR+LF
    r=0
    grep -q "^ROOT-OK $radice radice-di-prova" "$seriale" || r=1
    grep -q "^MODULI-CARICATI: 0$" "$seriale" || r=2
    if [ "$uefi" -eq 1 ] && ! grep -q "^DRM-DRIVER: simpledrm" "$seriale"; then r=3; fi
    case $r in
        0) echo "  $nome: OK ($(grep -E '^(ROOT-OK|DRM-DRIVER)' "$seriale" | tr '\r\n' '  '))" ;;
        1) echo "  $nome: NO, radice non montata ($(grep -E '^(ROOT-NO|MOUNT-FALLITO)' "$seriale" | head -1 | tr -d '\r'); vedere $seriale)"
           fallimenti+=("$nome: radice non montata") ;;
        2) echo "  $nome: NO, moduli caricati: $(grep '^MODULI-CARICATI' "$seriale" | tr -d '\r')"
           fallimenti+=("$nome: moduli caricati") ;;
        3) echo "  $nome: NO, driver DRM non e' simpledrm ($(grep '^DRM-DRIVER' "$seriale" | tr -d '\r'))"
           fallimenti+=("$nome: DRM non simpledrm") ;;
    esac
}

# Prova del firmware a livello di kernel: una scheda i82559er (driver e100, modulo) chiede il
# microcodice e100/d101s_ucode.bin quando l'interfaccia viene accesa; il kernel deve trovarlo in
# /vendor/firmware (firmware_class.path), non compresso. I moduli (mii.ko, e100.ko) li carica a
# mano l'init di prova: qui non si prova ueventd (lo prova moduli-automatici.sh), ma il percorso
# del firmware e le opzioni del kernel (FW_LOADER).
prova_firmware() {
    local pre=${CHUWI_MODULI_PREBUILT:-$LAVORO/lavoro/1-D/prebuilt/moduli} seriale=$LAV/firmware.seriale.log mii e100
    if [ ! -f "$pre/firmware/e100/d101s_ucode.bin" ]; then
        echo "  firmware: SALTATA (manca $pre/firmware: lanciare prepara-per-aosp.sh)"
        fallimenti+=("firmware: pacchetto assente")
        return 0
    fi
    mii=$(find "$OUT/moduli" -name mii.ko | head -n 1)
    e100=$(find "$OUT/moduli" -name e100.ko | head -n 1)
    rm -rf "$LAV/vendor"
    mkdir -p "$LAV/vendor/lib/modules" "$LAV/vendor/firmware"
    cp "$mii" "$e100" "$LAV/vendor/lib/modules/"
    cp -a "$pre/firmware/e100" "$LAV/vendor/firmware/"
    rm -f "$LAV/vendor.img"
    mke2fs -q -t ext4 -d "$LAV/vendor" "$LAV/vendor.img" 16M
    : >"$seriale"
    timeout "$ATTESA" qemu-system-x86_64 -machine "q35,accel=kvm" -cpu host -smp 2 -m 1024 -display none -no-reboot \
        -serial "file:$seriale" -kernel "$BZIMAGE" -initrd "$LAV/initramfs.img" \
        -append "console=ttyS0 panic=-1 loglevel=6 prova.radice=/dev/vda prova.vendor=/dev/vdb prova.moduli=mii.ko,e100.ko firmware_class.path=/vendor/firmware dyndbg=\"file drivers/base/firmware_loader/main.c +p\"" \
        -drive "file=$LAV/radice.img,if=none,id=d0,format=raw,snapshot=on" -device "virtio-blk-pci,drive=d0" \
        -drive "file=$LAV/vendor.img,if=none,id=d1,format=raw,snapshot=on" -device "virtio-blk-pci,drive=d1" \
        -device i82559er >"$LAV/firmware.qemu.log" 2>&1 || true
    tr -d '\r' <"$seriale" >"$seriale.tmp" && mv "$seriale.tmp" "$seriale"
    if ! grep -q '^INTERFACCIA-SU: ' "$seriale"; then
        echo "  firmware: NO, interfaccia e100 non accesa ($(grep -E '^(MODULO-NO|FIRMWARE-PROVA)' "$seriale" | head -n 2 | tr '\n' ' '); vedere $seriale)"
        fallimenti+=("firmware: interfaccia non accesa")
    elif grep -qE '^KMSG:.*(failed|Failed).*e100/d101s_ucode\.bin|^KMSG:.*e100/d101s_ucode\.bin.*(failed|Failed)' "$seriale"; then
        echo "  firmware: NO, e100/d101s_ucode.bin non trovato ($(grep -E '^KMSG:.*d101s' "$seriale" | head -n 1 | cut -c1-160))"
        fallimenti+=("firmware: file non trovato")
    elif grep -qE '^KMSG:.*(Loaded FW|direct-loading).*e100/d101s_ucode\.bin' "$seriale"; then
        echo "  firmware: OK ($(grep -E '^KMSG:.*e100/d101s_ucode\.bin' "$seriale" | head -n 1 | cut -c1-120))"
    else
        echo "  firmware: NO, nessuna traccia del caricamento di e100/d101s_ucode.bin (vedere $seriale)"
        fallimenti+=("firmware: nessuna traccia")
    fi
}

echo "=== prove di avvio e montaggio della radice ==="
for t in "${tipi[@]}"; do
    motivo="QEMU non riuscito per il disco $t"
    prova "$t"
done
if [ ! -f "$OVMF_CODE" ] || [ ! -f "$OVMF_VARS" ]; then
    echo "  uefi: SALTATA (manca OVMF in /usr/share/OVMF)"
    fallimenti+=("uefi: OVMF assente")
else
    prova virtio 1
fi
echo "=== prova del firmware (percorso /vendor/firmware, file non compresso) ==="
motivo="QEMU non riuscito per la prova del firmware"
prova_firmware

finale=1
if [ ${#fallimenti[@]} -eq 0 ]; then
    echo "KERNEL: SI"
    exit 0
fi
printf 'KERNEL: NO (%s)\n' "$(IFS=';'; echo "${fallimenti[*]}")"
exit 1
