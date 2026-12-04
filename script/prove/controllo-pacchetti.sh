#!/usr/bin/env bash
# Prova ripetibile (gate 1.6): confronta i pacchetti di un'immagine con l'elenco approvato
# e cerca componenti Google o proprietari. Da lanciare sul server come utente nicfio.
# uso: controllo-pacchetti.sh [opzioni] <cartella dei prodotti di build>
# Registro: /media/CHUWI-ANDROID/log/controllo-pacchetti-<data>.log
# Ultima riga: "PACCHETTI: SI" oppure "PACCHETTI: NO (<motivo sintetico>)".
set -Eeuo pipefail

SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
ELENCO_PREDEFINITO=$DIR/../../device/pacchetti/elenco-approvato.txt
[ -f "$ELENCO_PREDEFINITO" ] || ELENCO_PREDEFINITO=/media/CHUWI-ANDROID/aosp/device/chuwiandroid/x86_64/pacchetti/elenco-approvato.txt
LOG_DIR=${LOG_DIR:-/media/CHUWI-ANDROID/log}

usage() {
    cat <<'EOF'
uso: controllo-pacchetti.sh [opzioni] <cartella dei prodotti di build>
     controllo-pacchetti.sh --autoprova
     controllo-pacchetti.sh --help

La cartella è quella dei prodotti di build, per esempio
/media/CHUWI-ANDROID/aosp/out/target/product/emu64x (contiene installed-files*.txt).
Non compila e non avvia nulla: legge soltanto gli elenchi dei file installati, gli APK
(con aapt2) e il database di conformità che la build scrive in
<out>/soong/compliance-metadata/<prodotto>/compliance-metadata.db.
<out> si ricava dalla cartella dei prodotti (<out>/target/product/<nome>): vale anche per una
build fatta con OUT_DIR diversa da out (per esempio aosp/out-zero/target/product/<nome>).

Opzioni:
  --elenco FILE         elenco approvato (predefinito: device/pacchetti/elenco-approvato.txt)
  --db FILE             database di conformità (predefinito: quello trovato sotto <out>/soong)
  --senza-metadati      non richiedere il database di conformità (salta i criteri di
                        sorgente e licenza; ammesso solo per prove su cartelle finte)
  --richiedi-approvato  risponde NO se l'elenco è ancora in stato PROPOSTA (per il gate)
  --registro FILE       dove scrivere il registro (predefinito: $LOG_DIR/controllo-pacchetti-<data>.log)
  --autoprova           costruisce una cartella finta con esattamente l'elenco e verifica
                        che la prova sappia dire sì e no (gate di binario 1-G)

Che cosa viene confrontato (a): si contano tre tipi di voce, ricavati dai file installati.
  apk:<nome>   ogni file .apk (nome = nome del file senza .apk, overlay compresi)
  apex:<nome>  ogni file .apex/.capex
  hal:<nome>   ogni eseguibile in */bin/hw/ (servizi HAL)
Differenze nei due versi: "estranei" (installati ma non nell'elenco) e "mancanti" (nell'elenco,
senza @opz, ma non installati). Le voci con @opz sono ammesse ma non richieste; i nomi
nell'elenco possono contenere * (fnmatch).

Componenti Google o proprietari (b), criteri dichiarati:
  GOOGLE         pacchetto APK (letto con aapt2) o nome APEX che inizia con com.google., o è
                 com.android.vending / com.android.chrome / com.chrome.*; nome del file che
                 contiene gms, gsf, gmscore, phonesky, vending, playstore, googleplay, gapps,
                 velvet, googlequicksearchbox, o che inizia con "Google" (solo APK/APEX).
                 In AOSP i moduli aggiornabili sono com.android.*: le varianti com.google.android.*
                 esistono solo nelle build di Google.
  PROPRIETARIO   pacchetto APK con prefisso com.qualcomm./com.qti./com.samsung./com.sec./
                 com.huawei./com.mediatek./com.nvidia./com.motorola./com.oneplus./com.xiaomi./
                 com.miui./com.oppo./com.vivo.
  SENZA-SORGENTE APK, APEX, HAL, eseguibili e librerie condivise (.so) installati da un modulo
                 precompilato (tipo android_app_import, webview_app_import, prebuilt_apex,
                 cc_prebuilt_binary, cc_prebuilt_library_shared, prebuilt_firmware, prebuilt_bin) o la
                 cui cartella sorgente sta sotto vendor/ (tranne vendor/chuwiandroid, codice nostro) o
                 prebuilts/ (dal database di conformità). Tipi di eccezione: apk apex hal firmware
                 modulo bin lib.
  FIRMWARE       file installati in */firmware/ (blob binari senza sorgente).
  LICENZA        modulo installato con una licenza registrata dalla build come legacy_proprietary.
  (avviso, non blocca) licenza legacy_by_exception_only senza alcun identificatore libero.
Una violazione non conta se l'elenco ha la riga "eccezione <CRITERIO> <tipo>:<nome>  # motivo"
(tipi: apk, apex, hal, firmware, modulo).

Esito: 0 = SI, 1 = NO, 2 = uso errato o cartella non valida.
EOF
}

elenco=$ELENCO_PREDEFINITO
db=""
registro=""
senza_metadati=0
richiedi_approvato=0
modo=controlla
cartella=""

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --elenco) elenco=${2:?manca il file dopo --elenco}; shift ;;
        --db) db=${2:?manca il file dopo --db}; shift ;;
        --registro) registro=${2:?manca il file dopo --registro}; shift ;;
        --senza-metadati) senza_metadati=1 ;;
        --richiedi-approvato) richiedi_approvato=1 ;;
        --autoprova) modo=autoprova ;;
        -*) echo "opzione sconosciuta: $1 (vedi --help)" >&2; exit 2 ;;
        *) cartella=$1 ;;
    esac
    shift
done

if [ "$modo" = controlla ] && [ -z "$cartella" ]; then
    usage >&2
    exit 2
fi
if [ -z "$registro" ]; then
    mkdir -p "$LOG_DIR" 2>/dev/null || true
    if [ -w "$LOG_DIR" ]; then
        registro=$LOG_DIR/controllo-pacchetti-$(date +%F-%H%M%S).log
    else
        registro=$(mktemp /tmp/controllo-pacchetti-XXXXXX.log)
    fi
fi

# Tutta la logica sta in un unico programma Python (sottocomandi: controlla, autoprova).
python3 -I - "$modo" "$SELF" "$elenco" "$db" "$registro" "$senza_metadati" "$richiedi_approvato" "$cartella" <<'PY'
import fnmatch
import glob
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile

MODO, SELF, ELENCO, DB, REGISTRO, SENZA_META, RICHIEDI_APPROVATO, CARTELLA = sys.argv[1:9]
SENZA_META = SENZA_META == "1"
RICHIEDI_APPROVATO = RICHIEDI_APPROVATO == "1"

TIPI = ("apk", "apex", "hal", "firmware", "modulo", "bin", "lib")
CRITERI = ("GOOGLE", "PROPRIETARIO", "SENZA-SORGENTE", "FIRMWARE", "LICENZA")
LISTE_INSTALLATI = [
    "installed-files.txt",
    "installed-files-product.txt",
    "installed-files-system_ext.txt",
    "installed-files-vendor.txt",
    "installed-files-odm.txt",
]

GOOGLE_PKG = re.compile(r"^(com\.google\.|com\.android\.(vending|chrome)(\.|$)|com\.chrome\.)")
GOOGLE_NOME = re.compile(
    r"(^|[^a-z0-9])(gms|gsf|gmscore|phonesky|vending|playstore|googleplay|gapps|velvet|googlequicksearchbox)([^a-z0-9]|$)",
    re.I,
)
GOOGLE_INIZIO = re.compile(r"^google", re.I)
PROP_PKG = re.compile(
    r"^com\.(qualcomm|qti|samsung|sec|huawei|mediatek|nvidia|motorola|oneplus|xiaomi|miui|oppo|vivo)\."
)
TIPI_PRECOMPILATI = re.compile(
    r"^(android_app_import|webview_app_import|prebuilt_apex|apex_set|cc_prebuilt_binary|prebuilt_firmware|prebuilt_bin)$"
)
# vendor/chuwiandroid e' codice nostro (sorgenti compilati dalla build); le sue parti PRECOMPILATE sono
# comunque prese dal tipo di modulo (TIPI_PRECOMPILATI*), non dalla cartella.
CARTELLA_SORGENTE_ESTERNA = re.compile(r"^(vendor/(?!chuwiandroid(/|$))|prebuilts/)")
# librerie condivise installate da moduli precompilati (es. i driver Vulkan di Mesa compilati fuori dalla build)
TIPI_PRECOMPILATI_LIB = re.compile(r"^(cc_prebuilt_library_shared|cc_prebuilt_library|cc_prebuilt_library_static|cc_prebuilt_object)$")
LIBRERIA = re.compile(r"^/(system|system_ext|product|vendor|odm)/lib(64)?/(.*/)?[^/]+\.so$")
CARTELLA_FIRMWARE = re.compile(r"^/(system|system_ext|product|vendor|odm)(/etc)?/firmware/[^/]+$")


def errore(msg, codice=2):
    print("errore: " + msg, file=sys.stderr)
    sys.exit(codice)


# ---------------------------------------------------------------- elenco approvato
def leggi_elenco(percorso):
    voci = []  # (tipo, nome, opzionale, riga)
    eccezioni = []  # (criterio, tipo, nome, motivo)
    stato = "SCONOSCIUTO"
    try:
        righe = open(percorso, encoding="utf-8").read().splitlines()
    except OSError as e:
        errore("elenco non leggibile: %s" % e)
    for n, raw in enumerate(righe, 1):
        m = re.match(r"^#\s*STATO:\s*(\S+)", raw)
        if m:
            stato = m.group(1)
            continue
        corpo, _, commento = raw.partition("#")
        parti = corpo.split()
        if not parti:
            continue
        if parti[0] == "eccezione":
            if len(parti) != 3 or parti[1] not in CRITERI or ":" not in parti[2]:
                errore("%s:%d: riga di eccezione non valida: %s" % (percorso, n, raw))
            tipo, _, nome = parti[2].partition(":")
            if tipo not in TIPI:
                errore("%s:%d: tipo sconosciuto: %s" % (percorso, n, tipo))
            eccezioni.append((parti[1], tipo, nome, commento.strip()))
            continue
        tipo, _, nome = parti[0].partition(":")
        if tipo not in ("apk", "apex", "hal") or not nome:
            errore("%s:%d: voce non valida: %s" % (percorso, n, raw))
        extra = parti[1:]
        if any(x != "@opz" for x in extra):
            errore("%s:%d: marcatore sconosciuto: %s" % (percorso, n, " ".join(extra)))
        voci.append((tipo, nome, "@opz" in extra, n))
    return voci, eccezioni, stato


# ---------------------------------------------------------------- immagine
def leggi_installati(cartella):
    percorsi = []
    trovato = False
    for nome in LISTE_INSTALLATI:
        f = os.path.join(cartella, nome)
        if not os.path.isfile(f):
            continue
        trovato = trovato or nome == "installed-files.txt"
        for riga in open(f, encoding="utf-8", errors="replace"):
            parti = riga.split(None, 1)
            if len(parti) == 2:
                percorsi.append(parti[1].strip())
    if not trovato:
        errore("%s non contiene installed-files.txt: non è una cartella dei prodotti di build" % cartella)
    return sorted(set(percorsi))


def classifica(p):
    base = p.rsplit("/", 1)[-1]
    if p.endswith(".apk"):
        return "apk", base[:-4]
    if re.search(r"/apex/[^/]+\.(apex|capex)$", p):
        return "apex", re.sub(r"\.(apex|capex)$", "", base)
    if re.match(r"^/(system|system_ext|product|vendor|odm)/bin/hw/[^/]+$", p):
        return "hal", base
    if CARTELLA_FIRMWARE.match(p):
        return "firmware", base
    return None, None


def trova_aapt2(cartella):
    out = os.path.realpath(os.path.join(cartella, "..", "..", ".."))
    for c in (os.environ.get("AAPT2", ""), os.path.join(out, "host/linux-x86/bin/aapt2"), shutil.which("aapt2") or ""):
        if c and os.access(c, os.X_OK):
            return c
    return None


def nome_pacchetto(aapt2, cartella, p):
    if not aapt2:
        return None
    try:
        r = subprocess.run([aapt2, "dump", "packagename", cartella.rstrip("/") + p],
                           capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    righe = r.stdout.split()
    return righe[0] if righe else None


def trova_db(cartella):
    if DB:
        return DB if os.path.isfile(DB) else None
    out = os.path.realpath(os.path.join(cartella, "..", "..", ".."))
    cand = glob.glob(os.path.join(out, "soong/compliance-metadata/*/compliance-metadata.db"))
    if not cand:
        return None
    return max(cand, key=os.path.getmtime)


def carica_db(db, cartella, immagine):
    """Restituisce (moduli_per_file, licenze_per_modulo, n_moduli_toccati)."""
    prodotto = os.path.basename(os.path.realpath(cartella))
    # il database scrive i percorsi relativi alla radice di AOSP: "<cartella di uscita>/target/product/..."
    # (la cartella di uscita e' "out", o quella data da OUT_DIR, per esempio "out-zero")
    uscita = os.path.basename(os.path.realpath(os.path.join(cartella, "..", "..", "..")))
    pre = "%s/target/product/%s/" % (uscita, prodotto)
    img = set(p.lstrip("/") for p in immagine)
    con = sqlite3.connect("file:%s?mode=ro" % db, uri=True)
    kinds = {}
    for nome, k in con.execute("select name, lic_license_kinds from modules where module_type='license'"):
        kinds.setdefault(nome, set()).update((k or "").split())
    per_file = {}
    moduli = {}
    for nome, tipo, pacchetto, lic, inst in con.execute(
        "select name, module_type, package, licenses, installed_files from modules "
        "where module_type != 'license' and installed_files like ?", ("%" + pre + "%",)):
        file_img = [f[len(pre):] for f in (inst or "").split() if f.startswith(pre) and f[len(pre):] in img]
        if not file_img:
            continue
        m = (nome, tipo or "", pacchetto or "", (lic or "").split())
        moduli[nome] = m
        for f in file_img:
            per_file.setdefault("/" + f, []).append(m)
    con.close()
    return per_file, kinds, moduli


# ---------------------------------------------------------------- controllo
def eccezione_valida(eccezioni, criterio, tipo, nome):
    for c, t, n, motivo in eccezioni:
        if c == criterio and t == tipo and fnmatch.fnmatchcase(nome, n):
            return motivo or "(senza motivo)"
    return None


def controlla():
    cartella = CARTELLA
    if not os.path.isdir(cartella):
        errore("cartella inesistente: %s" % cartella)
    voci, eccezioni, stato = leggi_elenco(ELENCO)
    immagine = leggi_installati(cartella)
    aapt2 = trova_aapt2(cartella)

    elementi = []  # (tipo, nome, percorso)
    for p in immagine:
        t, n = classifica(p)
        if t:
            elementi.append((t, n, p))
    conti = {t: sum(1 for e in elementi if e[0] == t) for t in ("apk", "apex", "hal", "firmware")}

    # (a) differenze nei due versi, limitate ai tipi apk/apex/hal
    estranei = []
    usate = set()
    for t, n, p in elementi:
        if t not in ("apk", "apex", "hal"):
            continue
        hit = [i for i, v in enumerate(voci) if v[0] == t and fnmatch.fnmatchcase(n, v[1])]
        if not hit:
            estranei.append((t, n, p))
        usate.update(hit)
    mancanti = [(v[0], v[1], v[3]) for i, v in enumerate(voci) if i not in usate and not v[2]]
    opz_assenti = [(v[0], v[1]) for i, v in enumerate(voci) if i not in usate and v[2]]

    # (b) componenti Google, proprietari, senza sorgente, non liberi
    violazioni = []  # (criterio, tipo, nome, dettaglio)
    avvisi = []
    non_leggibili = 0
    pacchetti = {}
    for t, n, p in elementi:
        if t == "apk":
            pkg = nome_pacchetto(aapt2, cartella, p)
            if pkg is None:
                non_leggibili += 1
            pacchetti[p] = pkg
            if pkg and GOOGLE_PKG.search(pkg):
                violazioni.append(("GOOGLE", t, n, "pacchetto %s" % pkg))
            elif GOOGLE_NOME.search(n) or GOOGLE_INIZIO.search(n):
                violazioni.append(("GOOGLE", t, n, "nome del file %s" % p))
            if pkg and PROP_PKG.search(pkg):
                violazioni.append(("PROPRIETARIO", t, n, "pacchetto %s" % pkg))
        elif t == "apex":
            if GOOGLE_PKG.search(n) or GOOGLE_NOME.search(n):
                violazioni.append(("GOOGLE", t, n, "APEX %s" % p))
        elif t == "firmware":
            violazioni.append(("FIRMWARE", t, n, p))

    metadati = "assenti"
    n_moduli = 0
    db = trova_db(cartella)
    motivi_blocco = []
    if db is None:
        if SENZA_META:
            avvisi.append("database di conformità non usato (--senza-metadati): criteri SENZA-SORGENTE e LICENZA saltati")
        else:
            motivi_blocco.append("database di conformità non trovato (cercato sotto <out>/soong/compliance-metadata; usare --db)")
    else:
        metadati = db
        try:
            per_file, kinds, moduli = carica_db(db, cartella, immagine)
        except sqlite3.Error as e:
            errore("database di conformità non leggibile (%s): %s" % (db, e))
        n_moduli = len(moduli)
        if n_moduli == 0:
            motivi_blocco.append("il database di conformità non corrisponde a questa immagine (0 moduli)")
        senza_modulo = 0
        for t, n, p in elementi:
            if t in ("apk", "apex", "hal"):
                mm = per_file.get(p, [])
                if not mm:
                    senza_modulo += 1
                for nome, tipo_mod, pacchetto, _ in mm:
                    if TIPI_PRECOMPILATI.match(tipo_mod):
                        violazioni.append(("SENZA-SORGENTE", t, n, "modulo %s precompilato (%s)" % (nome, tipo_mod)))
                        break
                    if CARTELLA_SORGENTE_ESTERNA.match(pacchetto):
                        violazioni.append(("SENZA-SORGENTE", t, n, "modulo %s da %s" % (nome, pacchetto)))
                        break
        # eseguibili fuori da bin/hw: si controllano solo per la provenienza (precompilati)
        for p in immagine:
            if re.match(r"^/(system|system_ext|product|vendor|odm)/x?bin/[^/]+$", p):
                for nome, tipo_mod, pacchetto, _ in per_file.get(p, []):
                    if TIPI_PRECOMPILATI.match(tipo_mod) or CARTELLA_SORGENTE_ESTERNA.match(pacchetto):
                        violazioni.append(("SENZA-SORGENTE", "bin", p.rsplit("/", 1)[-1],
                                           "modulo %s (%s, %s)" % (nome, tipo_mod, pacchetto)))
                        break
        # librerie condivise (.so): si controlla la provenienza (precompilate, o da vendor/ e prebuilts/ esterni)
        n_lib = 0
        for p in immagine:
            if LIBRERIA.match(p):
                n_lib += 1
                for nome, tipo_mod, pacchetto, _ in per_file.get(p, []):
                    if TIPI_PRECOMPILATI_LIB.match(tipo_mod) or CARTELLA_SORGENTE_ESTERNA.match(pacchetto):
                        violazioni.append(("SENZA-SORGENTE", "lib", p.rsplit("/", 1)[-1],
                                           "modulo %s (%s, %s)" % (nome, tipo_mod, pacchetto)))
                        break
        for nome, (_, tipo_mod, pacchetto, lic) in moduli.items():
            for l in lic:
                k = kinds.get(l, set())
                if "legacy_proprietary" in k:
                    violazioni.append(("LICENZA", "modulo", nome, "licenza %s: legacy_proprietary" % l))
                elif ("legacy_by_exception_only" in k
                      and not any(x.startswith("SPDX-license-identifier-") or x in
                                  ("legacy_notice", "legacy_unencumbered", "legacy_restricted", "legacy_reciprocal")
                                  for x in k)):
                    avvisi.append("licenza %s di %s: solo legacy_by_exception_only (da verificare, non blocca)" % (l, nome))
        if senza_modulo:
            avvisi.append("%d voci apk/apex/hal senza modulo nel database di conformità (provenienza non verificabile)" % senza_modulo)
    if aapt2 is None:
        avvisi.append("aapt2 non trovato: i pacchetti degli APK sono giudicati solo dal nome del file")
    elif non_leggibili:
        avvisi.append("%d APK non leggibili con aapt2: giudicati solo dal nome del file" % non_leggibili)

    # eccezioni dichiarate nell'elenco
    attive = []
    reali = []
    visti = set()
    for crit, t, n, dett in violazioni:
        k = (crit, t, n)
        if k in visti:
            continue
        visti.add(k)
        motivo = eccezione_valida(eccezioni, crit, t, n)
        if motivo:
            attive.append((crit, t, n, dett, motivo))
        else:
            reali.append((crit, t, n, dett))

    # esito
    if RICHIEDI_APPROVATO and stato != "APPROVATO":
        motivi_blocco.append("elenco non approvato (STATO: %s)" % stato)
    parti = []
    if estranei:
        parti.append("%d estranei" % len(estranei))
    if mancanti:
        parti.append("%d mancanti" % len(mancanti))
    if reali:
        parti.append("%d componenti Google/proprietari/senza sorgente" % len(reali))
    parti += motivi_blocco
    esito = "PACCHETTI: SI" if not parti else "PACCHETTI: NO (%s)" % ", ".join(parti)

    righe = []
    r = righe.append
    r("== Controllo pacchetti ==")
    r("Immagine : %s" % cartella)
    r("Elenco   : %s (STATO: %s)" % (ELENCO, stato))
    r("Database : %s (moduli toccati dall'immagine: %d)" % (metadati, n_moduli))
    cmd = ""
    try:
        cmd = open(os.path.join(cartella, "kernel_cmdline.txt"), encoding="utf-8").read()
    except OSError:
        pass
    m_selinux = re.search(r"androidboot\.selinux=(\S+)", cmd)
    r("SELinux  : %s (androidboot.selinux in kernel_cmdline.txt; il controllo e' statico, getenforce lo stampano le prove d'avvio)" % (
        m_selinux.group(1) if m_selinux else "non indicato"))
    r("Installati: apk %d, apex %d, hal %d, firmware %d | nell'elenco: %d voci (%d opzionali)" % (
        conti["apk"], conti["apex"], conti["hal"], conti["firmware"], len(voci), sum(1 for v in voci if v[2])))
    r("")
    r("(a) ESTRANEI all'elenco (installati, non approvati): %d" % len(estranei))
    for t, n, p in estranei:
        r("    %s:%s    %s" % (t, n, p))
    r("(a) MANCANTI (nell'elenco, non installati): %d" % len(mancanti))
    for t, n, riga in mancanti:
        r("    %s:%s    (elenco, riga %d)" % (t, n, riga))
    r("    opzionali assenti (ammessi): %d" % len(opz_assenti))
    r("")
    n_ko = sum(1 for p in immagine if p.endswith(".ko"))
    r("Coperto: apk, apex, servizi HAL (bin/hw), eseguibili in bin/, librerie condivise (.so) e firmware (provenienza,")
    r("          nomi Google/proprietari, licenze registrate dalla build).")
    r("NON coperto (da controllare a parte): %d moduli del kernel (.ko, prodotti dal nostro kernel in kernel/, non dalla" % n_ko)
    r("          build di AOSP: sorgenti Linux, nessun database di conformita'); il kernel e le ramdisk; i file di")
    r("          configurazione e i dati (init .rc, sepolicy, mappe dei tasti, XML); i contenuti dei firmware (blob).")
    r("")
    r("(b) Componenti Google/proprietari/senza sorgente/non liberi: %d (ammessi per eccezione: %d)" % (len(reali), len(attive)))
    for crit, t, n, dett in reali:
        r("    %-14s %s:%s    %s" % (crit, t, n, dett))
    for crit, t, n, dett, motivo in attive:
        r("    ammesso %-14s %s:%s    %s -- %s" % (crit, t, n, dett, motivo))
    if avvisi:
        r("")
        r("Avvisi:")
        for a in avvisi:
            r("    " + a)
    r("")
    dettaglio = righe[:]
    try:
        with open(REGISTRO, "w", encoding="utf-8") as f:
            f.write("\n".join(dettaglio + [esito]) + "\n")
    except OSError as e:
        print("avviso: registro non scrivibile (%s)" % e, file=sys.stderr)
    # a video: al massimo 12 righe per ogni elenco lungo, il resto sta nel registro
    stampa = []
    sezione_righe = 0
    for riga in dettaglio:
        if riga.startswith("    ") and not riga.startswith("    opzionali"):
            sezione_righe += 1
            if sezione_righe > 12:
                if sezione_righe == 13:
                    stampa.append("    ... (elenco completo nel registro)")
                continue
        else:
            sezione_righe = 0
        stampa.append(riga)
    print("\n".join(stampa))
    print("Registro: %s" % REGISTRO)
    print(esito)
    sys.exit(0 if not parti else 1)


# ---------------------------------------------------------------- autoprova
def crea_apk(aapt2, android_jar, destinazione, pacchetto, lavoro):
    """Crea un APK vuoto ma valido con il nome di pacchetto dato; se non riesce, un file vuoto."""
    os.makedirs(os.path.dirname(destinazione), exist_ok=True)
    if aapt2 and android_jar:
        manifest = os.path.join(lavoro, "AndroidManifest.xml")
        with open(manifest, "w", encoding="utf-8") as f:
            f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                    '<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="%s"/>\n' % pacchetto)
        r = subprocess.run([aapt2, "link", "--manifest", manifest, "-I", android_jar,
                            "--min-sdk-version", "30", "--target-sdk-version", "34", "-o", destinazione],
                           capture_output=True, text=True)
        if r.returncode == 0:
            return True
    open(destinazione, "wb").close()
    return False


def costruisci_immagine(radice, voci, extra_apk=(), togli=(), licenza_proprietaria=None, aapt2=None, android_jar=None):
    """Cartella finta con esattamente le voci (non opzionali, senza *) dell'elenco, piu' extra."""
    prodotto = os.path.join(radice, "out/target/product/finto")
    shutil.rmtree(radice, ignore_errors=True)
    os.makedirs(prodotto)
    lavoro = tempfile.mkdtemp(prefix="autoprova-")
    righe = {"installed-files.txt": [], "installed-files-vendor.txt": []}
    moduli = []  # (nome, tipo_modulo, pacchetto_cartella, licenze, file)
    concreti = [(t, n) for t, n, opz, _ in voci if not opz and "*" not in n and (t, n) not in togli]
    veri = 0
    totale_apk = 0
    elementi = [(t, n, "com.finto." + re.sub(r"[^A-Za-z0-9]", "_", n)) for t, n in concreti]
    elementi += [("apk", a[0], a[1]) for a in extra_apk]
    for t, n, pkg in elementi:
        if t == "apk":
            p = "/system/priv-app/%s/%s.apk" % (n, n)
            totale_apk += 1
            if crea_apk(aapt2, android_jar, prodotto + p, pkg, lavoro):
                veri += 1
            tipo_mod = "android_app_import" if n in ("Chromium", "ChuwiWebView") else ("webview_app_import" if n == "webview" else "android_app")
            cart = "packages/apps/" + n
            part = "installed-files.txt"
        elif t == "apex":
            p = "/system/apex/%s.apex" % n
            os.makedirs(os.path.dirname(prodotto + p), exist_ok=True)
            open(prodotto + p, "wb").close()
            tipo_mod = "prebuilt_apex" if n == "com.android.apex.cts.shim" else "apex"
            cart = "packages/modules/" + n
            part = "installed-files.txt"
        else:
            p = "/vendor/bin/hw/%s" % n
            os.makedirs(os.path.dirname(prodotto + p), exist_ok=True)
            open(prodotto + p, "wb").close()
            tipo_mod = "cc_binary"
            cart = "hardware/interfaces/" + n
            part = "installed-files-vendor.txt"
        righe[part].append("%12d  %s" % (1000, p))
        lic = ["Android-Apache-2.0"]
        if licenza_proprietaria and n == licenza_proprietaria:
            lic = ["licenza_proprietaria_finta"]
        moduli.append((n, tipo_mod, cart, " ".join(lic), "out/target/product/finto" + p))
    for nome, contenuto in righe.items():
        with open(os.path.join(prodotto, nome), "w", encoding="utf-8") as f:
            f.write("\n".join(contenuto) + "\n")
    dbdir = os.path.join(radice, "out/soong/compliance-metadata/finto")
    os.makedirs(dbdir)
    con = sqlite3.connect(os.path.join(dbdir, "compliance-metadata.db"))
    con.execute("create table modules (id text, name text, package text, module_type text, licenses text, "
                "lic_license_kinds text, installed_files text, prebuilt_src_file text)")
    con.execute("insert into modules (name, module_type, lic_license_kinds) values "
                "('Android-Apache-2.0','license','SPDX-license-identifier-Apache-2.0')")
    con.execute("insert into modules (name, module_type, lic_license_kinds) values "
                "('licenza_proprietaria_finta','license','legacy_proprietary')")
    for nome, tipo_mod, cart, lic, f in moduli:
        con.execute("insert into modules (name, module_type, package, licenses, installed_files) values (?,?,?,?,?)",
                    (nome, tipo_mod, cart, lic, f))
    con.commit()
    con.close()
    if aapt2:
        os.makedirs(os.path.join(radice, "out/host/linux-x86/bin"))
        os.symlink(aapt2, os.path.join(radice, "out/host/linux-x86/bin/aapt2"))
    shutil.rmtree(lavoro, ignore_errors=True)
    return prodotto, veri, totale_apk


def lancia(prodotto, elenco, extra_opzioni=()):
    reg = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(prodotto)))), "registro.log")
    r = subprocess.run(["bash", SELF] + list(extra_opzioni) + ["--elenco", elenco, "--registro", reg, prodotto],
                       capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def autoprova():
    base = os.environ.get("AUTOPROVA_DIR", "/media/CHUWI-ANDROID/lavoro/1-G/autoprova")
    if not os.path.isfile(ELENCO):
        errore("elenco non trovato: %s" % ELENCO)
    voci, eccezioni, stato = leggi_elenco(ELENCO)
    out_ref = "/media/CHUWI-ANDROID/aosp/out"
    aapt2 = os.environ.get("AAPT2") or (out_ref + "/host/linux-x86/bin/aapt2")
    aapt2 = aapt2 if os.access(aapt2, os.X_OK) else shutil.which("aapt2")
    android_jar = os.environ.get("ANDROID_JAR", "/media/CHUWI-ANDROID/aosp/prebuilts/sdk/current/public/android.jar")
    android_jar = android_jar if os.path.isfile(android_jar) else None
    print("autoprova: elenco %s (STATO: %s), aapt2 %s" % (ELENCO, stato, aapt2 or "assente"))
    risultati = []

    def prova(nome, atteso_si, contiene, **kw):
        opz_run = kw.pop("opz_run", ())
        elenco_usato = kw.pop("elenco", ELENCO)
        prodotto, veri, tot = costruisci_immagine(os.path.join(base, nome), voci, aapt2=aapt2, android_jar=android_jar, **kw)
        cod, testo = lancia(prodotto, elenco_usato, opz_run)
        ultima = testo.strip().splitlines()[-1] if testo.strip() else ""
        ok = (cod == 0) == atteso_si and ultima.startswith("PACCHETTI: " + ("SI" if atteso_si else "NO"))
        for c in contiene:
            ok = ok and c in testo
        risultati.append(ok)
        print("  [%s] %-28s atteso %s -> %s%s" % ("ok" if ok else "FALLITA", nome, "SI" if atteso_si else "NO", ultima,
                                                   "" if not contiene else "  (deve citare: %s)" % ", ".join(contiene)))
        if not ok:
            print("\n".join("      | " + l for l in testo.strip().splitlines()[-25:]))
        return veri, tot

    veri, tot = prova("01-esatto", True, [])
    print("    (APK finti con pacchetto leggibile da aapt2: %d/%d)" % (veri, tot))
    prova("02-estraneo-Dialer", False, ["apk:Dialer"], extra_apk=[("Dialer", "com.android.dialer")])
    prova("03-gms-finto", False, ["com.google.android.gms", "GOOGLE"], extra_apk=[("GmsCore", "com.google.android.gms")])
    prova("04-manca-Settings", False, ["apk:Settings"], togli=[("apk", "Settings")])
    prova("05-licenza-proprietaria", False, ["LICENZA", "legacy_proprietary"], licenza_proprietaria="Settings")
    prova("06-pacchetto-qualcomm", False, ["PROPRIETARIO", "com.qualcomm.qti.foo"], extra_apk=[("QtiFoo", "com.qualcomm.qti.foo")])
    # senza le righe di eccezione il WebView precompilato (nostro, importato) deve essere segnalato
    senza_ecc = os.path.join(base, "elenco-senza-eccezioni.txt")
    os.makedirs(base, exist_ok=True)
    with open(senza_ecc, "w", encoding="utf-8") as f:
        f.write("".join(l for l in open(ELENCO, encoding="utf-8") if not l.lstrip().startswith("eccezione ")))
    prova("07-senza-eccezioni", False, ["SENZA-SORGENTE", "apk:ChuwiWebView"], elenco=senza_ecc)
    prova("08-richiedi-approvato", stato == "APPROVATO", [] if stato == "APPROVATO" else ["STATO: " + stato],
          opz_run=("--richiedi-approvato",))
    n_ok = sum(1 for x in risultati if x)
    if n_ok == len(risultati):
        print("AUTOPROVA: SI (%d/%d)" % (n_ok, len(risultati)))
        sys.exit(0)
    print("AUTOPROVA: NO (%d/%d)" % (n_ok, len(risultati)))
    sys.exit(1)


if MODO == "autoprova":
    autoprova()
else:
    controlla()
PY
