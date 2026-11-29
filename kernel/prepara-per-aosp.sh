#!/usr/bin/env bash
# Dispone kernel, moduli e firmware nella cartella che la build di AOSP legge (componente
# device/moduli, binario 1-D). Da lanciare sul server come utente nicfio, dopo compila-kernel.sh.
# Si stacca in background e ritorna subito (scaricare e copiare il pacchetto dei firmware richiede
# qualche minuto).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
KERNEL=$LAVORO/kernel
OUT=$KERNEL/out
MODULI=$OUT/moduli
LOG=$LAVORO/log
NOME=prepara-per-aosp
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")

# Cartella letta dalla build: device/chuwiandroid/x86_64/prebuilt/moduli (percorsi.mk del componente).
# NON dentro moduli/: sincronizza.sh cancella ogni cosa che non e' nel progetto, ma lascia la
# cartella /prebuilt/ alla radice di device/chuwiandroid/x86_64.
DEST_PREDEFINITA=$LAVORO/aosp/device/chuwiandroid/x86_64/prebuilt/moduli
DEST=${CHUWI_MODULI_PREBUILT:-$DEST_PREDEFINITA}
# Cartella di uscita di AOSP da cui leggere (se c'e') l'elenco di quello che i moduli Soong installano in
# vendor/firmware (soong/installs-*.mk) e il depmod di AOSP: OUT_DIR (come in AOSP, relativa a aosp/ o
# assoluta), predefinita out. Se non esiste (build da zero) si usano solo i sorgenti e il depmod del sistema.
USCITA_AOSP=${OUT_DIR:-out}
case $USCITA_AOSP in /*) ;; *) USCITA_AOSP=$LAVORO/aosp/$USCITA_AOSP ;; esac

# Firmware: linux-firmware, versione e impronta fissate qui (archivio ufficiale di kernel.org;
# l'impronta e' quella di sha256sums.asc, il file firmato nella stessa cartella). Motivo della
# scelta: ultima versione al momento della messa a punto, quindi con i nomi di file che si
# aspettano i driver del kernel 7.3; l'archivio e' la fonte diretta (i pacchetti Debian sono
# divisi per famiglia e compressi).
FW_VERSIONE=20261124
FW_SHA256=2cabe10253005f55bf4bbc0ebb25c0964d66f7c4121ffa47853ff1e70ea1aa54
FW_URL=https://cdn.kernel.org/pub/linux/kernel/firmware/linux-firmware-$FW_VERSIONE.tar.xz
ESTERNI=$KERNEL/esterni/linux-firmware
FW_ARCHIVIO=$ESTERNI/linux-firmware-$FW_VERSIONE.tar.xz
FW_SORGENTI=$ESTERNI/linux-firmware-$FW_VERSIONE
FW_INSTALLATO=$ESTERNI/installato-$FW_VERSIONE

usage() {
    cat <<'EOF'
uso: prepara-per-aosp.sh [--senza-firmware]
     prepara-per-aosp.sh --stato
     prepara-per-aosp.sh --help

Prende i prodotti di compila-kernel.sh (/media/CHUWI-ANDROID/kernel/out) e li dispone in
  $CHUWI_MODULI_PREBUILT   (predefinita: aosp/device/chuwiandroid/x86_64/prebuilt/moduli)
dove li leggono i frammenti del componente device/moduli:
  kernel          il bzImage (la versione deve avere tre numeri: X.Y.Z-suffisso)
  moduli/*.ko     tutti i moduli, in una cartella piatta (nomi unici, non compressi)
  firmware/       pacchetto completo linux-firmware (versione fissata nello script), installato
                  con "make install" del pacchetto, non compresso, con i suoi alias (symlink)
  firmware.stamp  marcatore: versione, impronta e numero di file del pacchetto
  firmware.list   elenco dei file e degli alias da installare (uno per riga; firmware.esclusi: quelli
                  con spazi nel nome, che PRODUCT_COPY_FILES non puo' portare); firmware.moduli-aosp:
                  moduli prebuilt_firmware di external/linux-firmware (da mettere in PRODUCT_PACKAGES),
                  i cui file non stanno in firmware.list
  .find-ignore    perche' Soong non scorra migliaia di file alla ricerca di Android.bp
Prima verifica che depmod (quello di AOSP, se c'e') legga la cartella piatta e produca modules.alias.
Il pacchetto dei firmware si scarica una volta in /media/CHUWI-ANDROID/kernel/esterni/linux-firmware
(impronta controllata). E' ripetibile (rifa le copie ogni volta).

  --senza-firmware       salta i firmware (kernel e moduli soltanto)
  CHUWI_FIRMWARE_ESCLUDI="qcom netronome"   variabile: elenco di voci di primo livello da lasciar
                         fuori da firmware/ (per ridurre lo spazio); gli alias rimasti senza
                         destinazione vengono tolti. Predefinito: nessuna (pacchetto completo)
  CHUWI_MODULI_PREBUILT  variabile: cartella di destinazione diversa (per le prove)
  OUT_DIR                variabile (come in AOSP; relativa a aosp/ o assoluta; predefinita out): cartella di
                         uscita da cui leggere soong/installs-*.mk e il depmod di AOSP; se non esiste
                         (build da zero) si lavora dai soli sorgenti

  --stato      stampa lo stato attuale e le ultime righe del registro
  -h, --help   mostra questo aiuto

Si stacca in background. Registro: /media/CHUWI-ANDROID/log/prepara-per-aosp-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/prepara-per-aosp.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "prepara-per-aosp.sh: $1" >&2
    echo "provare: prepara-per-aosp.sh --help" >&2
    exit 2
}

in_corso() {
    ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuna preparazione registrata"
    fi
    if [ -d "$LOG" ] && in_corso; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# Scarica e prepara il pacchetto dei firmware in $FW_INSTALLATO/fw (se manca).
prepara_firmware() {
    local fatto=$FW_INSTALLATO/.fatto-$FW_VERSIONE
    if [ -f "$fatto" ]; then
        echo "Firmware: pacchetto $FW_VERSIONE gia' pronto in $FW_INSTALLATO"
        return 0
    fi
    mkdir -p "$ESTERNI"
    if [ ! -f "$FW_ARCHIVIO" ]; then
        passo="scaricamento di $FW_URL"
        echo "Firmware: scarico $FW_URL"
        curl -fsSL --retry 3 -o "$FW_ARCHIVIO.parziale" "$FW_URL"
        mv "$FW_ARCHIVIO.parziale" "$FW_ARCHIVIO"
    fi
    passo="controllo dell'impronta sha256 dell'archivio dei firmware"
    echo "$FW_SHA256  $FW_ARCHIVIO" | sha256sum -c -
    passo="estrazione dell'archivio dei firmware"
    rm -rf "$FW_SORGENTI" "$FW_INSTALLATO"
    nice -n 10 tar -C "$ESTERNI" -xf "$FW_ARCHIVIO"
    [ -f "$FW_SORGENTI/WHENCE" ]
    passo="installazione dei firmware (make install del pacchetto)"
    mkdir -p "$FW_INSTALLATO"
    nice -n 10 make -C "$FW_SORGENTI" DESTDIR="$FW_INSTALLATO" FIRMWAREDIR=/fw install
    rm -rf "$FW_SORGENTI" # l'archivio resta; la cartella estratta e' il doppio dello spazio
    touch "$fatto"
}

# Toglie da $1 le voci di primo livello elencate in CHUWI_FIRMWARE_ESCLUDI e poi i symlink rimasti
# senza destinazione.
escludi_firmware() {
    local dir=$1 voce
    for voce in ${CHUWI_FIRMWARE_ESCLUDI:-}; do
        case "$voce" in */* | .* | "") echo "CHUWI_FIRMWARE_ESCLUDI: voce non valida: $voce" >&2; return 1 ;; esac
        rm -rf "${dir:?}/$voce"
    done
    if [ -n "${CHUWI_FIRMWARE_ESCLUDI:-}" ]; then
        find "$dir" -xtype l -delete
    fi
}

# Verifica che depmod legga la cartella piatta (come fa il Makefile di AOSP: lib/modules/0.0 in
# una cartella di staging) e che modules.alias non sia vuoto. Stampa i numeri.
prova_depmod() {
    local dir=$1 depmod staging nalias
    depmod=$USCITA_AOSP/host/linux-x86/bin/depmod
    [ -x "$depmod" ] || depmod=$LAVORO/aosp/out/host/linux-x86/bin/depmod
    [ -x "$depmod" ] || depmod=$(command -v depmod)
    staging=$(mktemp -d "$LAVORO/lavoro/prepara-depmod.XXXXXX")
    mkdir -p "$staging/lib/modules/0.0"
    cp "$dir"/*.ko "$staging/lib/modules/0.0/"
    "$depmod" -b "$staging" 0.0
    nalias=$(grep -c '^alias ' "$staging/lib/modules/0.0/modules.alias")
    echo "depmod ($depmod): $(wc -l <"$staging/lib/modules/0.0/modules.dep") moduli in modules.dep, $nalias alias, $(wc -l <"$staging/lib/modules/0.0/modules.softdep") righe in modules.softdep"
    rm -rf "$staging"
    [ "$nalias" -gt 0 ]
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local con_firmware=$1 inizio=$SECONDS
    passo="errore imprevisto"
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perche' la legge il trap di uscita
    trap 'rc=$?
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: ${passo}${riga_err}" >"$STATO"
              echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== prepara-per-aosp.sh: destinazione $DEST, inizio $(date '+%F %T') ==="

    passo="controllo dei prodotti del kernel in $OUT"
    local bz=$OUT/arch/x86/boot/bzImage release moduli_dir
    [ -f "$bz" ] || { echo "manca $bz: lanciare prima compila-kernel.sh" >&2; return 1; }
    [ -d "$MODULI/lib/modules" ] || { echo "mancano i moduli in $MODULI: lanciare prima compila-kernel.sh" >&2; return 1; }
    [ "$(cat "$STATO_KERNEL" 2>/dev/null)" = "FINITO OK" ] || { echo "l'ultima compilazione del kernel non e' 'FINITO OK' ($STATO_KERNEL)" >&2; return 1; }
    release=$(make -s -C "$KERNEL/src" O="$OUT" kernelrelease)
    [[ "$release" =~ ^[0-9]+\.[0-9]+\.[0-9]+- ]] || { echo "versione del kernel senza tre numeri: $release" >&2; return 1; }
    moduli_dir=$MODULI/lib/modules/$release
    [ -d "$moduli_dir" ] || { echo "cartella dei moduli non trovata: $moduli_dir" >&2; return 1; }
    echo "Kernel $release, bzImage $(du -h "$bz" | cut -f1)"

    passo="elenco dei moduli (nomi unici, non compressi)"
    local elenco
    elenco=$(mktemp "$LAVORO/lavoro/prepara-moduli.XXXXXX")
    find "$moduli_dir/kernel" -type f -name '*.ko' >"$elenco"
    [ "$(find "$moduli_dir/kernel" -type f \( -name '*.ko.zst' -o -name '*.ko.xz' -o -name '*.ko.gz' \) | wc -l)" -eq 0 ]
    local doppi
    doppi=$(sed 's|.*/||' "$elenco" | sort | uniq -d)
    [ -z "$doppi" ] || { echo "moduli con lo stesso nome (in una cartella piatta si pesterebbero): $doppi" >&2; return 1; }
    echo "Moduli: $(wc -l <"$elenco")"

    passo="creazione della destinazione $DEST"
    mkdir -p "$DEST/moduli"
    touch "$DEST/.find-ignore"

    passo="copia del kernel"
    cp -f "$bz" "$DEST/kernel.nuovo"
    mv -f "$DEST/kernel.nuovo" "$DEST/kernel"
    echo "$release" >"$DEST/kernel.versione"

    passo="copia dei moduli"
    rm -f "$DEST"/moduli/*.ko
    xargs -a "$elenco" -d '\n' cp -t "$DEST/moduli/"
    rm -f "$elenco"
    echo "Moduli copiati: $(find "$DEST/moduli" -name '*.ko' | wc -l), $(du -sh "$DEST/moduli" | cut -f1)"

    passo="prova di depmod sulla cartella piatta"
    prova_depmod "$DEST/moduli"

    if [ "$con_firmware" -eq 1 ]; then
        prepara_firmware
        passo="copia dei firmware in $DEST/firmware"
        local tmp=$DEST/firmware.nuovo
        rm -rf "$tmp"
        mkdir -p "$tmp"
        nice -n 10 cp -a "$FW_INSTALLATO/fw/." "$tmp/"
        escludi_firmware "$tmp"
        rm -rf "$DEST/firmware"
        mv "$tmp" "$DEST/firmware"
        passo="elenco dei firmware per PRODUCT_COPY_FILES"
        # La build di AOSP mette nell'immagine solo i file che conosce come installati: ognuno (anche
        # ogni alias, che cp segue) e' una coppia di PRODUCT_COPY_FILES; le copie identiche
        # occupano lo spazio una volta sola (ext4_share_dup_blocks). I nomi con spazi o due punti
        # non possono stare in una coppia: restano fuori e sono elencati in firmware.esclusi.
        (cd "$DEST/firmware" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort) >"$DEST/firmware.tutti"
        # AOSP ha gia' dei moduli prebuilt_firmware (external/linux-firmware, un sottoinsieme scelto
        # da Google per le macchine comuni): i loro file escono da questa lista (kati rifiuta due
        # regole per lo stesso file) e i moduli si aggiungono a PRODUCT_PACKAGES (firmware.moduli-aosp).
        python3 -I - "$LAVORO/aosp" "$DEST/firmware.tutti" "$DEST/firmware.moduli-aosp" "$DEST/firmware.di-aosp" "$USCITA_AOSP" <<'PYEOF'
import glob, re, sys
radice, tutti, out_moduli, out_file, uscita = sys.argv[1:6]
moduli, file_aosp = [], set()
# destinazioni che i moduli Soong installano in vendor/firmware (alcune hanno un nome diverso
# dal file sorgente, come gli alias di iwlwifi): se la cartella di uscita esiste; in ogni caso si
# leggono anche i sorgenti dai file Android.bp (srcs e installed_location), cosi' il risultato non
# dipende dall'esistenza di una build precedente (provato: stesso elenco con e senza installs-*.mk).
for mk in glob.glob(uscita + "/soong/installs-*.mk"):
    for riga in open(mk, errors="replace"):
        m = re.match(r"[^/]+/target/product/[^/]+/vendor/firmware/(.+?):", riga)
        if m:
            file_aosp.add(m.group(1))
for bp in sorted(glob.glob(radice + "/external/linux-firmware/*/Android.bp")):
    # destinazioni dichiarate da moduli install_symlink / prebuilt_firmware con "installed_location":
    # gli alias di iwlwifi, rtl_bt/rtl8822cu_config.bin, ...: senza questa riga, in un albero mai compilato
    # (nessun installs-*.mk) l'elenco di quello che AOSP installa gia' sarebbe incompleto
    file_aosp.update(re.findall(r'installed_location:\s*"firmware/([^"]+)"', open(bp).read()))
    for blocco in re.findall(r"prebuilt_firmware\s*\{(.*?)\n\}", open(bp).read(), re.S):
        m = re.search(r'name:\s*"([^"]+)"', blocco)
        srcs = re.search(r"srcs:\s*\[(.*?)\]", blocco, re.S)
        if not m or not srcs or m.group(1).endswith("_recovery"):
            continue
        moduli.append(m.group(1))
        file_aosp.update(re.findall(r'"([^"]+)"', srcs.group(1)))
open(out_moduli, "w").write("\n".join(moduli) + ("\n" if moduli else ""))
open(out_file, "w").write("\n".join(sorted(file_aosp)) + ("\n" if file_aosp else ""))
PYEOF
        LC_ALL=C grep -vxFf "$DEST/firmware.di-aosp" "$DEST/firmware.tutti" | LC_ALL=C grep -v '[[:space:]:]' >"$DEST/firmware.list" || true
        LC_ALL=C grep '[[:space:]:]' "$DEST/firmware.tutti" >"$DEST/firmware.esclusi" || true
        rm -f "$DEST/firmware.tutti"
        echo "Firmware in PRODUCT_COPY_FILES: $(wc -l <"$DEST/firmware.list") voci; $(wc -l <"$DEST/firmware.di-aosp") file da $(wc -l <"$DEST/firmware.moduli-aosp") moduli di AOSP; fuori ($(wc -l <"$DEST/firmware.esclusi")): nomi con spazi (firmware.esclusi)"
        passo="marcatore dei firmware"
        local nfile nlink dim
        nfile=$(find "$DEST/firmware" -type f | wc -l)
        nlink=$(find "$DEST/firmware" -type l | wc -l)
        dim=$(du -sh "$DEST/firmware" | cut -f1)
        {
            echo "linux-firmware $FW_VERSIONE"
            echo "sha256 $FW_SHA256"
            echo "file $nfile alias $nlink"
            echo "esclusi: ${CHUWI_FIRMWARE_ESCLUDI:-nessuno}"
        } >"$DEST/firmware.stamp"
        echo "Firmware: $nfile file e $nlink alias, $dim (esclusi: ${CHUWI_FIRMWARE_ESCLUDI:-nessuno})"
    else
        echo "Firmware: saltati (--senza-firmware)"
    fi

    local durata=$((SECONDS - inizio))
    echo "=== FINE ==="
    printf 'Tempo impiegato: %dm %02ds\n' $((durata / 60)) $((durata % 60))
    du -sh "$DEST"
    finale=1
    echo "FINITO OK" >"$STATO"
    echo "[$(date +%T)] FINITO OK"
}

STATO_KERNEL=$LOG/compila-kernel.stato

# --- Avvio ---
con_firmware=1
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --interno) shift; lavoratore "$@"; exit 0 ;; # uso riservato: lo chiama lo script stesso
    --senza-firmware) con_firmware=0; shift ;;
    -*) errore_uso "opzione sconosciuta: $1" ;;
esac
[ $# -eq 0 ] || errore_uso "troppi parametri"

[ -d "$LOG" ] || { echo "prepara-per-aosp.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
for c in make curl sha256sum tar xargs cp find; do
    command -v "$c" >/dev/null 2>&1 || { echo "prepara-per-aosp.sh: comando mancante: $c" >&2; exit 1; }
done

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finche' lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "prepara-per-aosp.sh: una preparazione e' gia' in corso (vedere: prepara-per-aosp.sh --stato)" >&2
    exit 1
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
export CHUWI_MODULI_PREBUILT=$DEST CHUWI_FIRMWARE_ESCLUDI=${CHUWI_FIRMWARE_ESCLUDI:-}
setsid nohup bash "$SELF" --interno "$con_firmware" >>"$REG" 2>&1 </dev/null &
echo "Preparazione avviata in background (pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
