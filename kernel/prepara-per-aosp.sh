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
    # modules.softdep: nessuna riga che libmodprobe scarterebbe (meno di 4 voci, parola iniziale diversa
    # da softdep), le righe nostre presenti, nessun ciclo fra "pre:" e dipendenze rigide.
    python3 -I - "$staging/lib/modules/0.0" "$dir" <<'PYEOF3' || { rm -rf "$staging"; return 1; }
import os, sys
d, moduli = sys.argv[1:3]
presenti = {f[:-3].replace("-", "_") for f in os.listdir(moduli) if f.endswith(".ko")}
righe = [r.rstrip("\n") for r in open(d + "/modules.softdep") if r.strip() and not r.startswith("#")]
cattive = [r for r in righe if r.split()[0] != "softdep" or len(r.split(" ")) < 4 or "  " in r or r.endswith(" ")]
if cattive:
    sys.exit("modules.softdep: righe che libmodprobe scarta: %r" % cattive[:5])
dep = {}
for r in open(d + "/modules.dep"):
    nome, _, resto = r.rstrip("\n").partition(":")
    dep[os.path.basename(nome)[:-3].replace("-", "_")] = [os.path.basename(x)[:-3].replace("-", "_") for x in resto.split()]
def rigide(m, visti=None):
    visti = visti if visti is not None else set()
    for x in dep.get(m, []):
        if x not in visti:
            visti.add(x)
            rigide(x, visti)
    return visti
pre = {}
for r in righe:
    t = r.split(" ")
    stato = None
    for x in t[2:]:
        if x in ("pre:", "post:"):
            stato = x
        elif stato == "pre:":
            pre.setdefault(t[1], []).append(x)
for m, ts in pre.items():
    for t in ts:
        if m in rigide(t):
            sys.exit("modules.softdep: ciclo, %s e' pre: di %s ma dipende da lui" % (t, m))
for drv in ("iwlwifi", "brcmfmac", "mac80211"):
    if drv in presenti:
        assert any(r.split(" ")[1] == drv and ("post:" in r or "pre:" in r) for r in righe), "manca la riga softdep di " + drv
# audio HDA: il controller deve portare con se' tutti i driver dei codec (e almeno il Realtek e il generico)
codec_hda = {m for m in presenti if m.startswith("snd_hda_codec_")}
for drv in ("snd_hda_intel", "snd_soc_hdac_hda"):
    if drv in presenti and codec_hda:
        pre_drv = {x for r in righe if r.split(" ")[1] == drv for x in r.split(" ")[2:] if x not in ("pre:", "post:")}
        assert codec_hda <= pre_drv, "softdep di %s: mancano i codec %s" % (drv, sorted(codec_hda - pre_drv))
if "snd_hda_intel" in presenti:
    assert {"snd_hda_codec_generic", "snd_hda_codec_alc269"} <= codec_hda, "mancano i driver HDA generico/ALC269 nei moduli"
print("modules.softdep: %d righe, tutte leggibili da libmodprobe, nessun ciclo" % len(righe))
PYEOF3
    rm -rf "$staging"
    [ "$nalias" -gt 0 ]
}

# Aggiunge i "softdep" generici (per driver) ai moduli copiati in $1, scrivendoli nel .modinfo dei .ko
# (chiave softdep=, la stessa di MODULE_SOFTDEP): depmod, quello di AOSP che gira durante la build,
# li porta da solo in modules.softdep. Motivo: il kernel di Android non puo' chiamare modprobe da
# solo (CONFIG_STATIC_USERMODEHELPER_PATH vuoto), quindi ogni request_module dei driver fallisce; con una
# riga "post:" ueventd/modprobe carica insieme al driver i moduli che questo chiederebbe.
# modules.softdep lo scrive il Makefile di AOSP (cartella di staging cancellata a ogni build): non c'e'
# un file nostro in cui aggiungere righe, quindi si agisce sui .ko (copie in $DEST, mai l'originale).
# Sintassi di libmodprobe (system/core/libmodprobe/module_config.cpp): "softdep <modulo> pre: a b
# post: c d", token separati da UN solo spazio, almeno 4 voci (le righe piu' corte sono scartate con
# l'avviso "softdep lines ... must have at least 4 entries"); "post:" vale quando si carica il modulo per
# alias (ueventd) o per nome, perche' LoadWithAliases passa sempre da InsmodWithDeps. Si scrive il nome
# del modulo con "_" (libmodprobe confronta la chiave cosi' com'e', senza "-"->"_").
# Si aggiungono solo le righe i cui moduli esistono nel kernel compilato; le righe senza "pre:/post:"
# che i moduli hanno gia' (MODULE_SOFTDEP("nls") di cifs, ...) diventano "pre:", come le intende
# kmod, cosi' libmodprobe non le scarta e non stampa l'avviso.
aggiungi_softdep() {
    local dir=$1 candidati
    candidati=$(mktemp "$LAVORO/lavoro/prepara-softdep.XXXXXX")
    grep -la 'softdep=' "$dir"/*.ko >"$candidati" || true
    python3 -I - "$dir" "$candidati" <<'PYEOF2'
import os, subprocess, sys, tempfile
dir_, candidati = sys.argv[1:3]

# (driver, "pre"|"post", [moduli]) -- una riga per driver che chiama request_module (kernel 7.3):
#  - iwlwifi: carica il "modo operativo" (iwlmvm, iwldvm, iwlmld) con request_module_nowait al termine
#    del caricamento del firmware (iwl-drv.c); i tre registrano il proprio modo e iwlwifi avvia i
#    dispositivi in attesa, quindi l'ordine non conta: "post:" basta. Senza, wlan0 non nasce.
#  - brcmfmac: carica il modulo del fornitore del firmware (brcmfmac-wcc, -cyw, -bca) con request_module
#    in brcmf_fwvid_attach (fwvid.c); se manca il probe fallisce. "pre:" non e' possibile (i moduli del
#    fornitore dipendono da brcmfmac: ciclo); con "post:" il modulo c'e' pochi ms dopo brcmfmac, mentre
#    il firmware si sta ancora leggendo (brcmf_attach gira alla fine, in modo asincrono).
#  - mac80211: alloca ccm(aes) per ogni chiave CCMP (WPA2) con l'API crypto, che chiede il modulo
#    "ccm" a request_module: "pre:" (ccm non dipende da mac80211). Lo carica oggi anche chuwi-wifi.rc.
#  - snd_hda_intel (e snd_soc_hdac_hda, la stessa cosa per i driver ASoC: SOF, AVS): il controller HDA
#    trova i codec nel probe e per ognuno cerca il driver (snd_hda_codec_bind_module: request_module
#    "snd-hda-codec-id:<vendor>", poi il generico). Ueventd carica il controller durante il coldboot e il
#    probe gira subito dopo: i driver dei codec (tutti moduli, anche il generico) devono essere gia'
#    registrati, altrimenti "snd_hda_intel: Cannot probe codecs, giving up" e la scheda non nasce
#    (tablet Chuwi, quinta sessione: il modulo dell'ALC269 arrivava 12 s dopo). "pre:" con TUTTI i
#    moduli snd_hda_codec_* (Realtek, Conexant, IDT, Cirrus, VIA, HDMI, generico, ...: nessun elenco di
#    modelli; se una macchina ha un codec solo, gli altri restano in memoria inutilizzati, pochi KB
#    l'uno). Nessun ciclo: i driver dei codec dipendono da snd_hda_codec, non dai controller.
SOFTDEP = [
    ("iwlwifi", "post", ["iwlmvm", "iwldvm", "iwlmld"]),
    ("brcmfmac", "post", ["brcmfmac_wcc", "brcmfmac_cyw", "brcmfmac_bca"]),
    ("mac80211", "pre", ["ccm"]),
]

def nome(f):
    return os.path.basename(f)[:-3].replace("-", "_")

# Driver dei codec HDA: ricavati dai moduli presenti (stesso prefisso del nome), non da un elenco fisso.
_CODEC_HDA = sorted(nome(f) for f in os.listdir(dir_) if f.endswith(".ko") and nome(f).startswith("snd_hda_codec_"))
for _controller in ("snd_hda_intel", "snd_soc_hdac_hda"):
    SOFTDEP.append((_controller, "pre", _CODEC_HDA))

def leggi_modinfo(ko):
    with tempfile.TemporaryDirectory() as t:
        out = os.path.join(t, "modinfo")
        subprocess.run(["objcopy", "-O", "binary", "--only-section=.modinfo", ko, out], check=True)
        return open(out, "rb").read()

def scrivi_modinfo(ko, dati):
    with tempfile.TemporaryDirectory() as t:
        nuovo = os.path.join(t, "modinfo")
        open(nuovo, "wb").write(dati)
        subprocess.run(["objcopy", "--update-section", ".modinfo=" + nuovo, ko], check=True)

moduli = {nome(f): os.path.join(dir_, f) for f in os.listdir(dir_) if f.endswith(".ko")}

def modifica(ko, aggiunte):
    """Riscrive il .modinfo se c'e' qualcosa da cambiare; dice se l'ha fatto."""
    dati = bytearray(leggi_modinfo(ko))
    originale = bytes(dati)
    voci = bytes(dati).split(b"\0")
    # righe senza pre:/post: -> "pre:" (la vecchia stringa si azzera sul posto, senza spostare nulla)
    pos = 0
    for v in voci:
        if v.startswith(b"softdep="):
            val = v[len(b"softdep="):].decode().strip()
            if not (val.startswith("pre:") or val.startswith("post:")):
                dati[pos:pos + len(v)] = b"\0" * len(v)
                aggiunte.append("pre: " + val)
        pos += len(v) + 1
    for a in aggiunte:
        dati += b"softdep=" + a.encode() + b"\0"
    if bytes(dati) == originale:
        return False
    scrivi_modinfo(ko, bytes(dati))
    return True

fatti = 0
# 1. righe senza prefisso (cifs, ksmbd...): solo i .ko che hanno "softdep=" e non sono nell'elenco sotto
generici = {nome(f) for f in open(candidati).read().split("\n") if f}
for drv, tipo, mods in SOFTDEP:
    if drv not in moduli:
        continue
    presenti = [m for m in mods if m in moduli]
    if not presenti:
        continue
    modifica(moduli[drv], [tipo + ": " + " ".join(presenti)])
    generici.discard(drv)
    fatti += 1
    print("softdep: %s %s: %s" % (drv, tipo, " ".join(presenti)))
for m in sorted(generici):
    if modifica(moduli[m], []):
        print("softdep: %s: righe senza pre:/post: portate a pre:" % m)
PYEOF2
    rm -f "$candidati"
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

    passo="softdep generici nei moduli (post: dei driver che chiamano request_module)"
    aggiungi_softdep "$DEST/moduli"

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
