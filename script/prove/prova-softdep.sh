#!/usr/bin/env bash
# Prova ripetibile dei "softdep" dei driver wireless (kernel/prepara-per-aosp.sh), costruita sopra
# avvio-qemu.sh. Da lanciare sul server come utente nicfio, su una cartella di prodotti
# (out/target/product/<nome>/ di AOSP). Non serve alcuna scheda: i moduli si caricano anche senza
# dispositivo, e basta guardare cosa porta con se' il caricamento (lo stesso modprobe e la stessa
# libmodprobe che usa ueventd).
# Ultima riga: "SOFTDEP: SI" oppure "SOFTDEP: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
#
# Controlla, nell'immagine avviata:
#   1. modules.softdep dell'immagine ha le righe nuove e nessuna riga che libmodprobe scarta;
#   2. "modprobe -d /vendor/lib/modules iwlwifi" carica anche iwlmvm, iwldvm e iwlmld;
#   3. lo stesso per ALIAS (stringa modalias PCI di una scheda Intel, come la passa ueventd);
#   4. brcmfmac porta con se' i moduli dei fornitori (brcmfmac_wcc, _cyw, _bca);
#   5. mac80211 porta con se' ccm (prima si scarica ccm, se non e' in uso);
#   6. nessun avviso "softdep lines in modules.softdep must have at least 4 entries";
#   7. intel_ish_ipc e' in blocklist (non lo carica il coldboot) ma init lo carica in background a "on init".
# Porta adb dell'host: 5586 (QEMU_PORTA_ADB). Ferma solo la QEMU della propria porta.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-softdep
STATO=$LOG/$NOME.stato
PORTA=${QEMU_PORTA_ADB:-5586}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
S=127.0.0.1:$PORTA
MOD=/vendor/lib/modules
# modalias di una scheda Intel Wi-Fi (come lo scrive il kernel in /sys/.../modalias)
ALIAS_PCI="pci:v00008086d00007E40sv00008086sd00000090bc02sc80i00"

usage() {
    cat <<'EOF'
uso: prova-softdep.sh <cartella dei prodotti>
     prova-softdep.sh --help
Ultima riga: "SOFTDEP: SI" oppure "SOFTDEP: NO (<motivo>)". Porta adb 5586 (QEMU_PORTA_ADB).
Registro: /media/CHUWI-ANDROID/log/prova-softdep-<AAAA-MM-GG-HHMM>.log
EOF
}
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    -*) echo "prova-softdep.sh: opzione sconosciuta: $1" >&2; exit 2 ;;
    "") echo "prova-softdep.sh: manca la cartella dei prodotti (provare --help)" >&2; exit 2 ;;
esac
prodotti=$1
REG=$LOG/$NOME-$(date +%F-%H%M).log
say() { echo "$1" | tee -a "$REG"; }
g() { timeout 60 "$ADB" -s "$S" shell "$@"; }
mods() { g cat /proc/modules | tr -d '\r' | awk '{print $1}'; } # nomi dei moduli caricati
motivo="errore imprevisto"
finale=0
acceso=0
spegni() {
    QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" --ferma >>"$REG" 2>&1 || true
    if [ -n "$ADB" ]; then timeout 10 "$ADB" disconnect "$S" >/dev/null 2>&1 || true; fi
}
trap 'rc=$?
      if [ "$acceso" -eq 1 ]; then spegni; fi
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "SOFTDEP: NO ($motivo)"
          exit 1
      fi' EXIT
# tutti i moduli indicati sono caricati? (nomi con "_")
presenti() { local m c; c=$(mods); for m in "$@"; do grep -qx "$m" <<<"$c" || return 1; done; }
nessuno() { local m c; c=$(mods); for m in "$@"; do ! grep -qx "$m" <<<"$c" || return 1; done; }
scarica() { g "modprobe -r -d $MOD $*" >>"$REG" 2>&1 || true; }

echo "IN CORSO" >"$STATO"
say "=== prova-softdep.sh: $(date '+%F %T') ==="
motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
motivo="adb non trovato"
[ -n "$ADB" ] || exit 1

motivo="avvio della macchina virtuale fallito (vedere $REG)"
acceso=1
uscita_avvio=$(QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" "$prodotti" 400 2>&1) || true
printf '%s\n' "$uscita_avvio" >>"$REG"
printf '%s\n' "$uscita_avvio" | tail -n 1 | grep -q '^AVVIO: SI' || exit 1
timeout 30 "$ADB" -s "$S" root >>"$REG" 2>&1 || true
sleep 3
timeout 20 "$ADB" connect "$S" >>"$REG" 2>&1 || true
motivo="adb dopo root non risponde"
g true || exit 1

# ---------- 1. modules.softdep dell'immagine ----------
g cat $MOD/modules.softdep | tr -d '\r' >"$LOG/$NOME-modules.softdep"
motivo="modules.softdep senza la riga di iwlwifi (post: iwlmvm iwldvm iwlmld)"
grep -qx 'softdep iwlwifi post: iwlmvm iwldvm iwlmld' "$LOG/$NOME-modules.softdep" || exit 1
motivo="modules.softdep senza la riga di brcmfmac"
grep -qx 'softdep brcmfmac post: brcmfmac_wcc brcmfmac_cyw brcmfmac_bca' "$LOG/$NOME-modules.softdep" || exit 1
motivo="modules.softdep senza la riga di mac80211 (pre: ccm)"
grep -qx 'softdep mac80211 pre: ccm' "$LOG/$NOME-modules.softdep" || exit 1
motivo="modules.softdep ha righe che libmodprobe scarta (meno di 4 voci)"
if grep -v '^#' "$LOG/$NOME-modules.softdep" | awk 'NF && NF < 4 {print; bad=1} END {exit !bad}' >>"$REG"; then exit 1; fi
say "1. modules.softdep: righe nuove presenti, nessuna riga scartata"

# ---------- 2. iwlwifi per nome ----------
scarica iwlmvm iwldvm iwlmld iwlwifi
motivo="prima della prova iwlwifi o un modo operativo e' gia' caricato e non si scarica"
nessuno iwlwifi iwlmvm iwldvm iwlmld || exit 1
g "modprobe -d $MOD iwlwifi" >"$LOG/$NOME-modprobe-iwlwifi.txt" 2>&1 || true
cat "$LOG/$NOME-modprobe-iwlwifi.txt" >>"$REG"
motivo="modprobe iwlwifi non ha portato iwlmvm, iwldvm e iwlmld"
presenti iwlwifi iwlmvm iwldvm iwlmld || exit 1
say "2. modprobe iwlwifi: caricati anche iwlmvm, iwldvm, iwlmld"

# ---------- 3. iwlwifi per alias (come ueventd) ----------
scarica iwlmvm iwldvm iwlmld iwlwifi
motivo="prima della prova per alias i moduli iwl* non si scaricano"
nessuno iwlwifi iwlmvm iwldvm iwlmld || exit 1
g "modprobe -d $MOD $ALIAS_PCI" >"$LOG/$NOME-modprobe-alias.txt" 2>&1 || true
cat "$LOG/$NOME-modprobe-alias.txt" >>"$REG"
motivo="modprobe per alias PCI ($ALIAS_PCI) non ha portato iwlwifi e i modi operativi"
presenti iwlwifi iwlmvm iwldvm iwlmld || exit 1
say "3. modprobe per alias PCI: caricati iwlwifi, iwlmvm, iwldvm, iwlmld"

# ---------- 4. brcmfmac ----------
motivo="brcmfmac gia' caricato e non si scarica"
scarica brcmfmac_wcc brcmfmac_cyw brcmfmac_bca brcmfmac
nessuno brcmfmac brcmfmac_wcc brcmfmac_cyw brcmfmac_bca || exit 1
g "modprobe -d $MOD brcmfmac" >"$LOG/$NOME-modprobe-brcmfmac.txt" 2>&1 || true
cat "$LOG/$NOME-modprobe-brcmfmac.txt" >>"$REG"
motivo="modprobe brcmfmac non ha portato i moduli dei fornitori"
presenti brcmfmac brcmfmac_wcc brcmfmac_cyw brcmfmac_bca || exit 1
say "4. modprobe brcmfmac: caricati anche brcmfmac_wcc, brcmfmac_cyw, brcmfmac_bca"

# ---------- 5. mac80211 -> ccm ----------
scarica iwlmvm iwldvm iwlmld iwlwifi mac80211 ccm
if presenti ccm; then
    say "5. (non verificabile: ccm resta caricato, in uso)"
else
    g "modprobe -d $MOD mac80211" >"$LOG/$NOME-modprobe-mac80211.txt" 2>&1 || true
    cat "$LOG/$NOME-modprobe-mac80211.txt" >>"$REG"
    motivo="modprobe mac80211 non ha portato ccm"
    presenti mac80211 ccm || exit 1
    say "5. modprobe mac80211: caricato anche ccm"
fi

# ---------- 6. nessun avviso ----------
motivo="modprobe ha stampato l'avviso sulle righe di modules.softdep"
if grep -h "at least 4 entries" "$LOG/$NOME"-modprobe-*.txt >>"$REG" 2>&1; then exit 1; fi
motivo="ueventd (o init) ha stampato l'avviso sulle righe di modules.softdep durante l'avvio"
n=$(g "dmesg | grep -c 'at least 4 entries'" 2>/dev/null | tr -d '\r' || true)
[ "${n:-0}" = 0 ] || exit 1
say "6. nessun avviso 'at least 4 entries' (ne' nei modprobe ne' nel registro del kernel)"

# ---------- 7. ISH caricato da init, fuori dal coldboot (R-A9 P4) ----------
motivo="modules.blocklist senza intel-ish-ipc (il modalias lo caricherebbe nel coldboot)"
blocklist=$(g cat $MOD/modules.blocklist | tr -d '\r')
grep -E 'blocklist intel[-_]ish[-_]ipc' <<<"$blocklist" >/dev/null || exit 1
motivo="intel_ish_ipc non e' stato caricato in background da init (on init, init.moduli.rc)"
for _ in $(seq 30); do presenti intel_ish_ipc && break; sleep 1; done
presenti intel_ish_ipc || exit 1
say "7. intel_ish_ipc in blocklist e caricato in background da init a \"on init\" (non dal coldboot)"

finale=1
echo "FINITO OK" >"$STATO"
say "SOFTDEP: SI"
