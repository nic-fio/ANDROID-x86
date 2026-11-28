#!/usr/bin/env bash
# Prova a secco del componente device/moduli dentro lo scheletro di AOSP (binario 1-D, gate di
# binario 3): configura il prodotto e lancia ninja in modalita' "-n" (non esegue nulla), poi controlla
# che i frammenti siano stati raccolti e che la build sappia come produrre kernel, moduli, indici di
# depmod, ueventd.rc e firmware. Da lanciare sul server come utente nicfio, SOLO dopo il via della
# sessione principale (tocca la configurazione di build dell'albero AOSP, che altrimenti sta usando
# il programmatore del binario 1-A/gate 1.1) e dopo:
#   1. kernel/prepara-per-aosp.sh   (prodotti pronti in device/chuwiandroid/x86_64/prebuilt/moduli)
#   2. script/sincronizza.sh        (device/moduli dentro l'albero)
# Passa da script/coda-build.sh (una compilazione alla volta). Ultima riga: "SECCO: SI" oppure
# "SECCO: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
COMP=$AOSP/device/chuwiandroid/x86_64/moduli
PRE=$AOSP/device/chuwiandroid/x86_64/prebuilt/moduli
BERSAGLIO=${BERSAGLIO:-chuwiandroid_x86_64-aosp_current-userdebug}
CODA=$LAVORO/script/coda-build.sh
RAPPORTO=$LOG/prova-secco-moduli-$(date +%F-%H%M).log

usage() {
    cat <<'EOF'
uso: prova-secco-aosp.sh
     prova-secco-aosp.sh --help

Controlla che device/moduli e i prodotti pronti siano nell'albero AOSP, poi (dentro coda-build.sh,
etichetta "1D-secco") esegue: source build/envsetup.sh; lunch <bersaglio>; get_build_var ...;
NINJA_ARGS=-n m droid. Verifica sul registro:
  - PRODUCT_COPY_FILES ha UNA sola destinazione "kernel" e viene da prebuilt/moduli/kernel
    (cioe' kernel-aosp-prodotto.mk e' stato saltato: vedere il gancio chiesto al proprietario di device/);
  - BOARD_VENDOR_KERNEL_MODULES elenca i .ko di prebuilt/moduli/moduli (almeno 3000);
  - BOARD_VENDOR_KERNEL_MODULES_LOAD vuota, BOARD_SYSTEM_KERNEL_MODULES e
    BOARD_VENDOR_RAMDISK_KERNEL_MODULES vuote (nessun elenco fisso, nessun modulo nel ramdisk);
  - ninja -n non da errori e il file ninja di kati contiene depmod del vendor, ueventd.rc e i firmware (e100/d101s_ucode.bin in vendor/firmware).
Variabile: BERSAGLIO (predefinito chuwiandroid_x86_64-aosp_current-userdebug).
Rapporto: /media/CHUWI-ANDROID/log/prova-secco-moduli-<AAAA-MM-GG-HHMM>.log
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    "") ;;
    *) echo "prova-secco-aosp.sh: parametro sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
esac

motivo="errore imprevisto"
finale=0
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then echo "SECCO: NO ($motivo)"; fi' EXIT

motivo="manca il componente nell'albero AOSP: $COMP (lanciare script/sincronizza.sh)"
[ -f "$COMP/frammento-board.mk" ] && [ -f "$COMP/frammento-prodotto.mk" ]
motivo="mancano i prodotti pronti in $PRE (lanciare kernel/prepara-per-aosp.sh)"
[ -f "$PRE/kernel" ] && [ -f "$PRE/firmware.stamp" ] && [ -s "$PRE/firmware.list" ] && [ -d "$PRE/moduli" ]
motivo="coda-build.sh non trovato: $CODA"
[ -x "$CODA" ]

# Script che gira dentro la coda di build.
INTERNO=$(mktemp "$LAVORO/lavoro/prova-secco-XXXXXX.sh")
trap 'rc=$?; rm -f "$INTERNO"
      if [ "$finale" -eq 0 ]; then echo "SECCO: NO ($motivo)"; fi' EXIT
cat >"$INTERNO" <<EOF
#!/usr/bin/env bash
cd "$AOSP" || exit 1
source build/envsetup.sh >/dev/null 2>&1
lunch "$BERSAGLIO" >/dev/null || exit 1
echo "VAR PRODUCT_COPY_FILES_KERNEL: \$(get_build_var PRODUCT_COPY_FILES | tr ' ' '\n' | grep -E ':kernel\$' | tr '\n' ' ')"
echo "VAR N_MODULI_VENDOR: \$(get_build_var BOARD_VENDOR_KERNEL_MODULES | wc -w)"
echo "VAR MODULI_LOAD: [\$(get_build_var BOARD_VENDOR_KERNEL_MODULES_LOAD)]"
echo "VAR MODULI_SYSTEM: [\$(get_build_var BOARD_SYSTEM_KERNEL_MODULES)]"
echo "VAR MODULI_RAMDISK: [\$(get_build_var BOARD_VENDOR_RAMDISK_KERNEL_MODULES)]"
NINJA_ARGS=-n m droid -j8
echo "ESITO ninja -n: \$?"
EOF
chmod +x "$INTERNO"

motivo="la configurazione o ninja -n sono falliti (vedere $RAPPORTO)"
"$CODA" 1D-secco -- bash "$INTERNO" >"$RAPPORTO" 2>&1 || true
echo "Rapporto: $RAPPORTO"

esito=$(grep -E '^ESITO ninja -n: ' "$RAPPORTO" | tail -n 1 | sed 's/.*: //')
motivo="ninja -n non e' arrivato in fondo (vedere $RAPPORTO)"
[ -n "$esito" ]
motivo="ninja -n ha dato errore, esito $esito (vedere $RAPPORTO)"
[ "$esito" = 0 ]

copie=$(grep -E '^VAR PRODUCT_COPY_FILES_KERNEL: ' "$RAPPORTO" | sed 's/^[^:]*: //')
n_kernel=$(echo "$copie" | wc -w)
motivo="PRODUCT_COPY_FILES: $n_kernel destinazioni 'kernel' ($copie), ne serve una sola da prebuilt/moduli/kernel (gancio chuwi-ha-frammento non applicato?)"
[ "$n_kernel" -eq 1 ] && [[ "$copie" == *prebuilt/moduli/kernel:kernel* ]]

nmod=$(grep -E '^VAR N_MODULI_VENDOR: ' "$RAPPORTO" | sed 's/.*: //')
motivo="BOARD_VENDOR_KERNEL_MODULES ha ${nmod:-0} moduli, ne servono almeno 3000"
[ "${nmod:-0}" -ge 3000 ]
motivo="BOARD_VENDOR_KERNEL_MODULES_LOAD, BOARD_SYSTEM_KERNEL_MODULES o BOARD_VENDOR_RAMDISK_KERNEL_MODULES non sono vuote"
grep -qE '^VAR MODULI_LOAD: \[(false)?\]$' "$RAPPORTO" && grep -q '^VAR MODULI_SYSTEM: \[\]$' "$RAPPORTO" && grep -q '^VAR MODULI_RAMDISK: \[\]$' "$RAPPORTO"

# ninja -n (siso) non stampa i comandi: il piano si legge nel file ninja generato da kati.
NINJA=$(ls -t "$AOSP"/out/build-*.ninja 2>/dev/null | head -n 1)
motivo="file ninja di kati non trovato in $AOSP/out"
[ -n "$NINJA" ]
motivo="nel piano di build manca depmod del vendor"
grep -q 'depmod_VENDOR' "$NINJA"
motivo="nel piano di build manca ueventd.rc di vendor"
grep -q 'vendor/etc/ueventd.rc' "$NINJA"
motivo="nel piano di build manca il firmware vendor/firmware/e100/d101s_ucode.bin"
grep -q 'vendor/firmware/e100/d101s_ucode.bin' "$NINJA"

finale=1
echo "SECCO: SI"
