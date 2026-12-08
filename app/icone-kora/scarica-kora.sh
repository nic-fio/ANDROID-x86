#!/usr/bin/env bash
# Prepara il pacchetto di icone del tema Kora (bikass, GPL-3) per l'immagine: scarica la versione fissata,
# converte in PNG le icone della tabella e scrive in prebuilt/ le risorse, il manifesto e l'Android.bp.
# Da lanciare sul server come utente nicfio. Lavora in primo piano (qualche secondo con la cache).
# Metodo ripreso dal progetto YASDE (pacchetto/icone-kora.sh): commit fissato, tabella
# "pacchetto -> icona", testo della licenza incluso.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
CACHE=$LAVORO/scaricati/kora
LOG=$LAVORO/log
STATO=$LOG/icone-kora.stato
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DEST=$DIR/prebuilt

# --- Versione fissata (per aggiornare: cambiare qui, in versioni e in LEGGIMI.md, e rilanciare) -----
# Ultimo commit del ramo master al 24 nov 2026 (commit del 19 nov 2026): lo stesso fissato da YASDE.
KORA_URL=https://github.com/bikass/kora.git
KORA_COMMIT=ff8ee3ce96b7a7a27fb9db8a2c872840bb05a96e
KORA_DATA=2026-11-19
LATO=256   # pixel dei PNG (le icone del launcher stanno fra 48 e 128 dp)
PACCHETTO=org.chuwiandroid.iconekora
# Stessi limiti di YASDE: pacchetto = lettere, cifre, . _ ; nome icona = lettere, cifre, . _ + -
RE_PKG='^[A-Za-z0-9._]{1,127}$'
RE_NOME='^[A-Za-z0-9._+-]{1,95}$'

usage() {
    cat <<'EOT'
uso: scarica-kora.sh
     scarica-kora.sh --stato
     scarica-kora.sh --help

Legge le tabelle "pacchetto nome-icona-kora" (icone-kora.txt, copia di quella di YASDE; icone-sistema.txt,
le app di sistema di questa immagine), scarica Kora al commit fissato nello script in
/media/CHUWI-ANDROID/scaricati/kora (cache: se e' gia' al commit giusto non scarica nulla), controlla che
LICENSE sia la GPL-3 e che ogni icona della tabella esista, e scrive in <cartella dello script>/prebuilt/
(non in git, non toccata da sincronizza.sh):
  AndroidManifest.xml, Android.bp          modulo ChuwiIconeKora (pacchetto org.chuwiandroid.iconekora,
                                           solo risorse, nessun codice, nessuna attivita')
  res/drawable-nodpi/kora_<icona>.png      un PNG 256x256 con alfa per icona (convertito da SVG con
                                           converti-svg.py, che usa librsvg di sistema: nessun pacchetto in piu')
  res/values/kora_pkg.xml                  un alias "kora_pkg_<pacchetto>" per ogni pacchetto della tabella:
                                           e' il nome che il launcher cerca (patch-aosp/launcher)
  assets/sorgenti/<icona>.svg              gli SVG originali, senza modifiche (sorgente della GPL-3)
Registro: /media/CHUWI-ANDROID/log/icone-kora-<AAAA-MM-GG-HHMM>.log; stato: icone-kora.stato.
Ultima riga: ICONE KORA: SI oppure ICONE KORA: NO (<motivo>).
EOT
}

case ${1:-} in
    -h | --help) usage; exit 0 ;;
    --stato)
        [ -f "$STATO" ] && echo "Stato: $(cat "$STATO")" || echo "Stato: nessuna esecuzione registrata"
        ultimo=$(ls -1 "$LOG"/icone-kora-*.log 2>/dev/null | tail -n 1 || true)
        [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 8 "$ultimo"; }
        exit 0 ;;
    "") ;;
    *) echo "scarica-kora.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
esac

mkdir -p "$LOG" "$(dirname "$CACHE")"
REG=$LOG/icone-kora-$(date +%F-%H%M).log
exec > >(tee -a "$REG") 2>&1
echo "IN CORSO" >"$STATO"
passo="avvio"
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "FALLITO: $passo" >"$STATO"; echo "ICONE KORA: NO ($passo)"; fi' EXIT

# --- Tema Kora al commit fissato ---------------------------------------------------------------------
passo="scaricamento di Kora"
if [ -d "$CACHE/.git" ]; then
    attuale=$(git -C "$CACHE" rev-parse HEAD 2>/dev/null || true)
    if [ "$attuale" = "$KORA_COMMIT" ] && [ -z "$(git -C "$CACHE" status --porcelain)" ]; then
        echo "in cache: $CACHE ($KORA_COMMIT)"
    else
        echo "la cache $CACHE non e' il commit fissato (o ha file cambiati): la rifaccio" >&2
        mv "$CACHE" "$CACHE.vecchia.$(date +%s)"
    fi
fi
if [ ! -d "$CACHE/.git" ]; then
    P=$(mktemp -d "$CACHE.parziale.XXXXXX")
    git init -q "$P"
    ( cd "$P" && git remote add origin "$KORA_URL" && timeout 900 git fetch -q --depth 1 origin "$KORA_COMMIT" \
        && git -c advice.detachedHead=false checkout -q FETCH_HEAD )
    [ "$(git -C "$P" rev-parse HEAD)" = "$KORA_COMMIT" ] || { echo "il commit scaricato non e' $KORA_COMMIT" >&2; false; }
    mv -T "$P" "$CACHE"
fi
passo="controllo della licenza di Kora"
grep -q "GNU GENERAL PUBLIC LICENSE" "$CACHE/LICENSE" && grep -q "Version 3" "$CACHE/LICENSE" \
    || { echo "il LICENSE del tema non e' la GPL-3" >&2; false; }
TEMA=$CACHE/kora/apps/scalable
[ -d "$TEMA" ] || { echo "manca $TEMA" >&2; false; }
RADICE=$(realpath "$CACHE/kora")

# --- Tabelle -------------------------------------------------------------------------------------------
passo="lettura delle tabelle"
TMP=$(mktemp -d)
trap 'rc=$?; rm -rf "$TMP"; if [ "$rc" -ne 0 ]; then echo "FALLITO: $passo" >"$STATO"; echo "ICONE KORA: NO ($passo)"; fi' EXIT
: >"$TMP/coppie.txt"
for t in icone-kora.txt icone-sistema.txt; do
    n=0
    while IFS= read -r riga || [ -n "$riga" ]; do
        n=$((n + 1))
        case "$riga" in '' | '#'*) continue ;; esac
        pkg=${riga%% *}; nome=${riga#* }
        [ "$pkg" != "$riga" ] || { echo "$t riga $n: manca il nome dell'icona" >&2; false; }
        printf '%s\n' "$pkg" | grep -Eq "$RE_PKG" || { echo "$t riga $n: pacchetto non valido: $pkg" >&2; false; }
        printf '%s\n' "$nome" | grep -Eq "$RE_NOME" || { echo "$t riga $n: icona non valida: $nome" >&2; false; }
        case "$nome" in .* | *..*) echo "$t riga $n: icona non valida: $nome" >&2; false ;; esac
        printf '%s %s\n' "$pkg" "$nome" >>"$TMP/coppie.txt"
    done <"$DIR/$t"
done
# Un pacchetto una sola volta (anche fra le due tabelle, anche ignorando le maiuscole).
doppi=$(awk '{print tolower($1)}' "$TMP/coppie.txt" | sort | uniq -d)
[ -z "$doppi" ] || { echo "pacchetti ripetuti nelle tabelle: $doppi" >&2; false; }
awk '{print $2}' "$TMP/coppie.txt" | sort -u >"$TMP/icone.txt"
echo "tabelle: $(wc -l <"$TMP/coppie.txt") pacchetti, $(wc -l <"$TMP/icone.txt") icone distinte"

# nome di risorsa Android da un testo: minuscolo, tutto cio' che non e' [a-z0-9] diventa _
risorsa() { printf '%s' "$1" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '_'; }
# due icone distinte non devono dare lo stesso nome di risorsa
dup=$(while read -r nome; do echo "$(risorsa "$nome") $nome"; done <"$TMP/icone.txt" | sort | awk '{c[$1]++} c[$1]==2{print $1}')
[ -z "$dup" ] || { echo "nomi di risorsa uguali per icone diverse: $dup" >&2; false; }

# --- Conversione ---------------------------------------------------------------------------------------
passo="conversione delle icone"
NUOVO=$DEST.nuovo
rm -rf "$NUOVO"
mkdir -p "$NUOVO/res/drawable-nodpi" "$NUOVO/res/values" "$NUOVO/assets/sorgenti"
N=0
while IFS= read -r nome; do
    src=$TEMA/$nome.svg
    { [ -e "$src" ] || [ -L "$src" ]; } || { echo "l'icona \"$nome\" non esiste nel tema (kora/apps/scalable/$nome.svg)" >&2; false; }
    vero=$(realpath "$src") || { echo "il collegamento di \"$nome\" non porta a nessun file" >&2; false; }
    case "$vero" in "$RADICE"/*) ;; *) echo "\"$nome\" punta fuori dal tema ($vero)" >&2; false ;; esac
    [ -f "$vero" ] || { echo "\"$nome\" non porta a un file normale" >&2; false; }
    cp "$vero" "$NUOVO/assets/sorgenti/$nome.svg"
    python3 -I "$DIR/converti-svg.py" "$LATO" "$vero" "$NUOVO/res/drawable-nodpi/kora_$(risorsa "$nome").png" \
        || { echo "conversione fallita per \"$nome\"" >&2; false; }
    N=$((N + 1))
done <"$TMP/icone.txt"
echo "icone convertite: $N ($LATO x $LATO)"

# Alias: un drawable per pacchetto, che punta al PNG dell'icona.
{
    echo '<?xml version="1.0" encoding="utf-8"?>'
    echo "<!-- Generato da app/icone-kora/scarica-kora.sh (Kora $KORA_COMMIT, $KORA_DATA). Non modificare. -->"
    echo '<resources>'
    while read -r pkg nome; do
        echo "    <item name=\"kora_pkg_$(risorsa "$pkg")\" type=\"drawable\">@drawable/kora_$(risorsa "$nome")</item>"
    done <"$TMP/coppie.txt"
    echo '</resources>'
} >"$NUOVO/res/values/kora_pkg.xml"

VERSIONE_NUM=$(printf '%s' "$KORA_DATA" | tr -d -)
cat >"$NUOVO/AndroidManifest.xml" <<EOT
<?xml version="1.0" encoding="utf-8"?>
<!-- Generato da app/icone-kora/scarica-kora.sh. Solo risorse: nessun codice, nessuna attivita'. -->
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="$PACCHETTO"
    android:versionCode="$VERSIONE_NUM"
    android:versionName="kora-${KORA_COMMIT:0:12}">
    <application android:hasCode="false" android:label="Icone Kora" />
</manifest>
EOT

cat >"$NUOVO/Android.bp" <<EOT
// Generato da app/icone-kora/scarica-kora.sh (Kora $KORA_COMMIT, $KORA_DATA). Non modificare e non mettere in git.
// La licenza sta in ../Android.bp.

android_app {
    name: "ChuwiIconeKora",
    manifest: "AndroidManifest.xml",
    resource_dirs: ["res"],
    asset_dirs: ["assets"],
    sdk_version: "current",
    product_specific: true,
    privileged: false,
    optimize: {
        enabled: false,
    },
    dex_preopt: {
        enabled: false,
    },
    licenses: ["chuwiandroid_icone_kora_license"],
}
EOT

# Un solo passaggio visibile: la cartella vecchia si sostituisce a lavoro finito.
passo="scrittura di $DEST"
rm -rf "$DEST"
mv -T "$NUOVO" "$DEST"
echo "FINITO OK" >"$STATO"
echo "scritto $DEST ($N PNG, $(wc -l <"$TMP/coppie.txt") alias)"
echo "ICONE KORA: SI"
