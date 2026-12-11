#!/usr/bin/env bash
# Costruisce un'immagine disco completa (GPT + partizione EFI con systemd-boot + partizioni di
# Android) a partire dai prodotti di una build di AOSP e dal nostro kernel.
# Da lanciare sul server come utente nicfio, senza root: niente mount, niente loop (sfdisk,
# mkfs.vfat e mtools scrivono direttamente dentro il file immagine).
# Ultima riga: "IMMAGINE: OK <percorso>" oppure "IMMAGINE: NO (<motivo>)".
# Opzione --stato: stampa la riga di stato dell'ultima esecuzione.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # sfdisk e mkfs.vfat stanno li', e non sempre nel PATH di un utente normale

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=${CREA_IMMAGINE_LOG:-$LAVORO/log}
NOME=crea-immagine
DIR=$(dirname "$(readlink -f "$0")")
STATO=$LOG/$NOME.stato
BOOTLOADER_PREDEFINITO=/usr/lib/systemd/boot/efi/systemd-bootx64.efi
MIB=1048576
SETTORI_MIB=2048 # settori da 512 byte in 1 MiB
GUID_ESP=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
GUID_DATI=0FC63DAF-8483-4772-8E79-3D69D8477DE4
GUID_DATI_MS=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7 # "Microsoft basic data": Windows assegna una lettera
RAPPORTI_MIB_PREDEFINITA=64
USERDATA_MIB_PREDEFINITA=1024
METADATA_MIB_PREDEFINITA=16

usage() {
    cat <<'EOF'
uso: crea-immagine.sh --kernel <bzImage> --initrd <file> [--initrd <file> ...] \
                      --super <super.img> --out <immagine.img> [opzioni]
     crea-immagine.sh --stato
     crea-immagine.sh --help

Costruisce un'immagine disco avviabile da un firmware UEFI (senza Secure Boot), senza root:

  tabella GPT
   1. "esp"      FAT32, tipo EFI System: systemd-boot (EFI/BOOT/BOOTX64.EFI), la sua
                 configurazione (loader/loader.conf, loader/entries/android.conf), il kernel
                 e le ramdisk (android/)
   2. "super"    partizione dinamica di Android (super.img, non sparsa)
   3. "vbmeta"   se data con --vbmeta
   4. altre      una per ogni --parte; se non dichiarate si aggiungono "userdata" vuota da
                 1024 MiB (la formatta Android nel secondo stadio: e' "formattable") e
                 "metadata" da 16 MiB formattata ext4 qui (il primo stadio non la formatta)
   ultima        "chuwi-rapporti" FAT32 da 64 MiB (--rapporti-mib), etichetta di volume RAPPORTI, tipo GPT
                 "Microsoft basic data": e' la partizione dove l'app Diagnostica (app/diagnostica/) scrive il
                 rapporto, perche' dopo si possa leggere da Windows (che le da' una lettera); l'etichetta e' di 8
                 caratteri perche' FAT ne ammette 11. In fondo, cosi' le altre partizioni non cambiano numero.

Come Android trova le proprie partizioni: nessun identificativo di disco e' scritto a mano.
All'immagine si assegna, alla costruzione, un UUID di partizione casuale per la partizione
"esp" (quella da cui parte il kernel) e lo si passa al kernel come
androidboot.boot_part_uuid=<uuid>: init di Android cerca la partizione con quell'UUID, ne
ricava il disco e crea li' i collegamenti /dev/block/by-name/<nome> (nome = nome GPT della
partizione). Funziona su qualunque disco o chiavetta di tipo NVMe, eMMC o SCSI/SATA/USB; NON
su virtio-blk (in QEMU usare -device nvme, virtio-scsi o usb-storage).

Obbligatori:
  --kernel FILE     bzImage con EFI stub (CONFIG_EFI_STUB=y)
  --initrd FILE     ramdisk, ripetibile; vengono unite byte per byte nell'ordine dato in un solo
                    file android/ramdisk.img (di norma: prima quella di vendor_boot, poi quella
                    generica di init_boot/boot)
  --super FILE      super.img non sparso (se sparso, si converte con simg2img)
  --out FILE        immagine da produrre (se esiste viene sostituita)

Opzionali:
  --vbmeta FILE     partizione "vbmeta"
  --parte N=FILE    partizione GPT di nome N con il contenuto di FILE (ripetibile)
  --parte N=MIB     partizione GPT di nome N vuota da MIB mebibyte (ripetibile)
                    Se non si dichiara "userdata", se ne aggiunge una vuota da 1024 MiB.
                    Se non si dichiara "metadata", se ne aggiunge una da 16 MiB; una "metadata"
                    vuota (NOME=MIB o automatica) viene formattata ext4, senza root, con mke2fs
                    (e2fsprogs): la versione 1.47 attiva orphan_file e metadata_csum_seed, che
                    richiedono un kernel >= 6.5 (il nostro e' 7.3).
  --cmdline TESTO   altri parametri per il kernel, in coda (ripetibile)
  --hardware NOME   aggiunge androidboot.hardware=NOME (nome scelto dal device tree)
  --bootloader FILE binario EFI di systemd-boot
                    (predefinito: /usr/lib/systemd/boot/efi/systemd-bootx64.efi,
                    pacchetto Debian systemd-boot-efi)
  --titolo TESTO    titolo della voce di menu (predefinito: CHUWI-ANDROID)
  --timeout SEC     attesa del menu in secondi (predefinito: 0 = menu nascosto, parte subito la voce predefinita,
                    il menu si apre tenendo premuto un tasto all'avvio; con --menu il predefinito e' 5 s: menu
                    visibile, il conto si ferma al primo tasto)
  --menu            al posto della sola voce predefinita, il menu di avvio di avvio/menu/ (voci.conf):
                    due voci, "CHUWI-ANDROID" (chuwi.live=auto, predefinita) e "Installa CHUWI-ANDROID"
                    (chuwi.installa=1: versione a testo dell'installazione su disco); le modalita' ram e
                    chiavetta e la diagnosi non sono nel menu ma i parametri chuwi.live=ram|chiavetta
                    e chuwi.diagnosi=1 restano validi (--cmdline, o modifica della voce nel menu)
  --rapporti-mib N  dimensione della partizione chuwi-rapporti (predefinito: 64; 0 = non crearla; minimo 34)
  --esp-mib N       dimensione della partizione EFI (predefinito: contenuto + 32 MiB, min 64)
  --uuid-esp UUID   UUID della partizione EFI (predefinito: casuale)
  -h, --help        mostra questo aiuto
  --stato           stampa la riga di stato dell'ultima esecuzione

Parametri che l'immagine passa sempre al kernel:
  androidboot.boot_part_uuid=<uuid>          (vedere sopra)
  androidboot.verifiedbootstate=orange       Secure Boot spento, chiavi di prova di AOSP:
  androidboot.vbmeta.device_state=unlocked   la verifica AVB non blocca l'avvio
  [androidboot.hardware=NOME]                solo con --hardware
  quiet loglevel=3 log_buf_len=16M           a schermo solo gli errori del kernel; il registro (dmesg,
                                             scatola nera) resta completo dal primo istante, con buffer da
                                             16 MiB (predefinito 128 KiB). Per vedere tutto (prove in QEMU,
                                             --console-seriale): --cmdline loglevel=7, che viene dopo
  poi quanto dato con --cmdline.
Si usa la riga di comando e non il bootconfig (il nostro kernel non ha CONFIG_BOOT_CONFIG).

Strumenti necessari (sul server): sfdisk e mkfs.vfat (util-linux, dosfstools), mcopy e mmd
(pacchetto mtools), il binario di systemd-boot (pacchetto systemd-boot-efi); simg2img solo
se super.img o una --parte e' sparsa (si cerca in PATH, in $ANDROID_HOST_OUT/bin e in
/media/CHUWI-ANDROID/aosp/out/host/linux-x86/bin). Mancando uno strumento lo script si ferma
subito dicendo quale.

Registro: /media/CHUWI-ANDROID/log/crea-immagine-<AAAA-MM-GG-HHMMSS>.log
Stato (una riga): /media/CHUWI-ANDROID/log/crea-immagine.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
Accanto all'immagine si scrive <immagine>.info (UUID, versione di systemd-boot, impronte degli
ingressi, parametri del kernel). Ultima riga stampata: "IMMAGINE: OK <percorso>" oppure
"IMMAGINE: NO (<motivo>)".
EOF
}

errore_uso() {
    echo "crea-immagine.sh: $1" >&2
    echo "provare: crea-immagine.sh --help" >&2
    exit 2
}

# --- Argomenti ---
kernel=""
initrd=()
super=""
out=""
vbmeta=""
parti=() # elementi "nome=valore"
extra=()
hardware=""
bootloader=$BOOTLOADER_PREDEFINITO
titolo="CHUWI-ANDROID"
timeout_menu="" # vuoto = predefinito: 5 con --menu, 0 senza
menu=0
esp_mib=""
uuid_esp=""
rapporti_mib=$RAPPORTI_MIB_PREDEFINITA

while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --menu) menu=1; shift ;;
        --kernel | --initrd | --super | --out | --vbmeta | --parte | --cmdline | --hardware | \
            --bootloader | --titolo | --timeout | --esp-mib | --uuid-esp | --rapporti-mib)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --kernel) kernel=$2 ;;
                --initrd) initrd+=("$2") ;;
                --super) super=$2 ;;
                --out) out=$2 ;;
                --vbmeta) vbmeta=$2 ;;
                --parte) parti+=("$2") ;;
                --cmdline) extra+=("$2") ;;
                --hardware) hardware=$2 ;;
                --bootloader) bootloader=$2 ;;
                --titolo) titolo=$2 ;;
                --timeout) timeout_menu=$2 ;;
                --esp-mib) esp_mib=$2 ;;
                --uuid-esp) uuid_esp=$2 ;;
                --rapporti-mib) rapporti_mib=$2 ;;
            esac
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done

[ -n "$kernel" ] || errore_uso "manca --kernel"
[ "${#initrd[@]}" -gt 0 ] || errore_uso "manca --initrd (almeno una)"
[ -n "$super" ] || errore_uso "manca --super"
[ -n "$out" ] || errore_uso "manca --out"
[ -n "$timeout_menu" ] || { [ "$menu" -eq 1 ] && timeout_menu=5 || timeout_menu=0; }
[[ "$timeout_menu" =~ ^[0-9]+$ ]] || errore_uso "--timeout non valido: $timeout_menu"
[ -z "$esp_mib" ] || { [[ "$esp_mib" =~ ^[0-9]+$ ]] && [ "$esp_mib" -ge 34 ]; } ||
    errore_uso "--esp-mib non valido: $esp_mib (almeno 34, minimo di FAT32)"
[[ "$rapporti_mib" =~ ^[0-9]+$ ]] && { [ "$rapporti_mib" -eq 0 ] || [ "$rapporti_mib" -ge 34 ]; } ||
    errore_uso "--rapporti-mib non valido: $rapporti_mib (0 oppure almeno 34, minimo di FAT32)"
[ -z "$uuid_esp" ] || [[ "$uuid_esp" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] ||
    errore_uso "--uuid-esp non valido: $uuid_esp (formato 8-4-4-4-12, cifre esadecimali minuscole)"
[ -z "$hardware" ] || [[ "$hardware" =~ ^[A-Za-z0-9_.-]+$ ]] || errore_uso "--hardware non valido: $hardware"
case "$titolo" in *[$'\n\r']*) errore_uso "--titolo non puo' contenere a capo" ;; esac

[ "$menu" -eq 0 ] || [ -x "$DIR/menu/genera-menu.sh" ] || errore_uso "--menu: manca $DIR/menu/genera-menu.sh"
[ -d "$LOG" ] || { echo "crea-immagine.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
say() { # messaggio su stdout e nel registro
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

# Qualunque uscita dopo questo punto stampa come ultima riga l'esito.
motivo="errore imprevisto"
finale=0
tmp_out=""
tmp_dir=""
trap 'rc=$?
      [ -z "$tmp_out" ] || rm -f "$tmp_out"
      [ -z "$tmp_dir" ] || rm -rf "$tmp_dir"
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "IMMAGINE: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== crea-immagine.sh: $(date '+%F %T') ==="

# --- Controlli sugli ingredienti (tutti prima di scrivere qualcosa) ---
dim() { stat -c %s "$1"; }

file_leggibile() { # etichetta percorso
    [ -f "$2" ] && [ -r "$2" ] || { motivo="$1 non trovato o non leggibile: $2"; return 1; }
}

strumento() { # comando pacchetto
    command -v "$1" >/dev/null 2>&1 ||
        { motivo="manca il comando $1 (pacchetto Debian $2)"; return 1; }
}

motivo="manca uno strumento"
strumento sfdisk util-linux
strumento mkfs.vfat dosfstools
strumento mcopy mtools
strumento mmd mtools
strumento truncate coreutils
strumento dd coreutils
strumento sha256sum coreutils
strumento od coreutils

file_leggibile "kernel" "$kernel" || exit 1
motivo="il kernel $kernel non e' un bzImage x86 (manca la firma HdrS)"
[ "$(dd if="$kernel" bs=1 skip=514 count=4 2>/dev/null)" = "HdrS" ] || exit 1
motivo="il kernel $kernel non ha l'EFI stub (manca la firma MZ): serve CONFIG_EFI_STUB=y"
[ "$(dd if="$kernel" bs=1 count=2 2>/dev/null)" = "MZ" ] || exit 1

for r in "${initrd[@]}"; do
    file_leggibile "ramdisk" "$r" || exit 1
    motivo="la ramdisk $r e' vuota"
    [ "$(dim "$r")" -gt 0 ] || exit 1
done
file_leggibile "super.img" "$super" || exit 1
[ -z "$vbmeta" ] || file_leggibile "vbmeta" "$vbmeta" || exit 1

motivo="binario di systemd-boot non trovato: $bootloader (pacchetto Debian systemd-boot-efi, o --bootloader)"
[ -f "$bootloader" ] && [ -r "$bootloader" ] || exit 1
motivo="$bootloader non e' un binario EFI (manca la firma MZ)"
[ "$(dd if="$bootloader" bs=1 count=2 2>/dev/null)" = "MZ" ] || exit 1
versione_boot=$(strings -a "$bootloader" 2>/dev/null | sed -n 's/^#### LoaderInfo: \(.*\) ####$/\1/p' | head -n 1 || true)
[ -n "$versione_boot" ] || versione_boot="sconosciuta"

motivo="cartella di destinazione di --out non trovata: $(dirname "$out")"
[ -d "$(dirname "$out")" ] || exit 1
motivo="--out non puo' essere una cartella: $out"
[ ! -d "$out" ] || exit 1

# simg2img: cercato solo se serve.
trova_simg2img() {
    local c
    for c in "$(command -v simg2img 2>/dev/null || true)" \
        "${ANDROID_HOST_OUT:+$ANDROID_HOST_OUT/bin/simg2img}" \
        "$AOSP/out/host/linux-x86/bin/simg2img"; do
        if [ -n "$c" ] && [ -x "$c" ]; then echo "$c"; return 0; fi
    done
    return 1
}

e_sparso() { # file: vero se comincia con la firma dei file Android "sparsi" (3a ff 26 ed)
    [ "$(od -An -tx1 -N4 "$1" | tr -d ' \n')" = "3aff26ed" ]
}

# Elenco delle partizioni di Android: nomi[], sorgenti[] (percorso o vuoto), mib[] (dimensione).
nomi=()
sorgenti=()
mibs=()
aggiungi_parte() { # nome sorgente|"" mib
    local n
    for n in "${nomi[@]}"; do
        if [ "$n" = "$1" ]; then
            motivo="partizione \"$1\" dichiarata due volte"
            return 1
        fi
    done
    nomi+=("$1")
    sorgenti+=("$2")
    mibs+=("$3")
}

mib_di_file() { echo $((($(dim "$1") + MIB - 1) / MIB)); }

motivo="errore nell'elenco delle partizioni"
aggiungi_parte super "$super" "$(mib_di_file "$super")" || exit 1
[ -z "$vbmeta" ] || aggiungi_parte vbmeta "$vbmeta" "$(mib_di_file "$vbmeta")" || exit 1
for p in "${parti[@]}"; do
    nome=${p%%=*}
    valore=${p#*=}
    motivo="--parte \"$p\" non valida: atteso NOME=FILE oppure NOME=MIB"
    [ "$nome" != "$p" ] && [ -n "$valore" ] || exit 1
    [[ "$nome" =~ ^[a-z0-9_][a-z0-9_-]{0,35}$ ]] || { motivo="nome di partizione non valido: \"$nome\" (minuscole, cifre, _ e -, non all'inizio)"; exit 1; }
    if [ "$nome" = "esp" ] || [ "$nome" = "super" ] || { [ "$nome" = "vbmeta" ] && [ -n "$vbmeta" ]; }; then
        motivo="il nome di partizione \"$nome\" e' gia' riservato"
        exit 1
    fi
    if [[ "$valore" =~ ^[0-9]+$ ]]; then
        [ "$valore" -ge 1 ] || { motivo="--parte \"$p\": dimensione zero"; exit 1; }
        aggiungi_parte "$nome" "" "$valore" || exit 1
    else
        file_leggibile "contenuto della partizione $nome" "$valore" || exit 1
        aggiungi_parte "$nome" "$valore" "$(mib_di_file "$valore")" || exit 1
    fi
done
presente=0
for n in "${nomi[@]}"; do [ "$n" != "userdata" ] || presente=1; done
motivo="errore nell'elenco delle partizioni"
[ "$presente" -eq 1 ] || aggiungi_parte userdata "" "$USERDATA_MIB_PREDEFINITA" || exit 1
presente=0
for n in "${nomi[@]}"; do [ "$n" != "metadata" ] || presente=1; done
[ "$presente" -eq 1 ] || aggiungi_parte metadata "" "$METADATA_MIB_PREDEFINITA" || exit 1

# "metadata" vuota va formattata ext4 qui: il primo stadio di Android non la formatta
# (first_stage_mount.cpp:375-377 ignora l'errore di una partizione "formattable"). "userdata" vuota
# invece si lascia vuota: fs_mgr_mount_all (fs_mgr.cpp:1709-1716) la formatta da se' nel secondo
# stadio se e' "wiped" e il fstab la dichiara formattable.
trova_mke2fs() {
    local c
    for c in "$(command -v mke2fs 2>/dev/null || true)" /sbin/mke2fs /usr/sbin/mke2fs \
        "${ANDROID_HOST_OUT:+$ANDROID_HOST_OUT/bin/mke2fs}" "$AOSP/out/host/linux-x86/bin/mke2fs"; do
        if [ -n "$c" ] && [ -x "$c" ]; then echo "$c"; return 0; fi
    done
    return 1
}
for i in "${!nomi[@]}"; do
    if [ "${nomi[$i]}" = "metadata" ] && [ -z "${sorgenti[$i]}" ]; then
        motivo="manca mke2fs (pacchetto Debian e2fsprogs) per formattare la partizione metadata"
        trova_mke2fs >/dev/null || exit 1
    fi
done

# Controllo dei file sparsi prima di cominciare.
for i in "${!sorgenti[@]}"; do
    s=${sorgenti[$i]}
    [ -n "$s" ] || continue
    if e_sparso "$s"; then
        motivo="${nomi[$i]} ($s) e' un'immagine sparsa e simg2img non e' stato trovato (PATH, \$ANDROID_HOST_OUT/bin, $AOSP/out/host/linux-x86/bin)"
        trova_simg2img >/dev/null || exit 1
    fi
done

# --- Misure ---
if [ -z "$esp_mib" ]; then
    contenuto=$(dim "$kernel")
    for r in "${initrd[@]}"; do contenuto=$((contenuto + $(dim "$r"))); done
    contenuto=$((contenuto + $(dim "$bootloader")))
    esp_mib=$(((contenuto + MIB - 1) / MIB + 32))
    [ "$esp_mib" -ge 64 ] || esp_mib=64
fi
totale_mib=$((1 + esp_mib + 1)) # 1 MiB iniziale (GPT e allineamento), 1 MiB finale (GPT di riserva)
for m in "${mibs[@]}"; do totale_mib=$((totale_mib + m)); done
totale_mib=$((totale_mib + rapporti_mib))
disco_libero=$(df -Pk "$(dirname "$out")" | awk 'NR==2 {print $4}')
motivo="spazio insufficiente in $(dirname "$out"): servono ${totale_mib} MiB, liberi $((disco_libero / 1024)) MiB"
[ $((disco_libero / 1024)) -gt "$totale_mib" ] || exit 1

[ -n "$uuid_esp" ] || uuid_esp=$(tr 'A-F' 'a-f' </proc/sys/kernel/random/uuid)
uuid_disco=$(tr 'A-F' 'a-f' </proc/sys/kernel/random/uuid)

# --- Parametri del kernel ---
cmdline="androidboot.boot_part_uuid=$uuid_esp androidboot.verifiedbootstate=orange androidboot.vbmeta.device_state=unlocked quiet loglevel=3 log_buf_len=16M"
[ -z "$hardware" ] || cmdline="$cmdline androidboot.hardware=$hardware"
for e in "${extra[@]}"; do cmdline="$cmdline $e"; done
motivo="i parametri del kernel contengono un a capo"
case "$cmdline" in *[$'\n\r']*) exit 1 ;; esac

say "Kernel:      $kernel ($(dim "$kernel") byte)"
for r in "${initrd[@]}"; do say "Ramdisk:     $r ($(dim "$r") byte)"; done
say "systemd-boot: $versione_boot ($bootloader)"
for i in "${!nomi[@]}"; do say "Partizione:  ${nomi[$i]} ${mibs[$i]} MiB ${sorgenti[$i]:+da ${sorgenti[$i]}}"; done
say "Partizione:  esp ${esp_mib} MiB, UUID $uuid_esp"
[ "$rapporti_mib" -eq 0 ] || say "Partizione:  chuwi-rapporti ${rapporti_mib} MiB (FAT32, etichetta RAPPORTI, tipo Microsoft basic data)"
say "Immagine:    $out (${totale_mib} MiB)"
say "Kernel cmdline: $cmdline"

# --- Costruzione (su un file temporaneo accanto alla destinazione, poi mv) ---
tmp_out=$(mktemp "$out.XXXXXX.tmp")
tmp_dir=$(mktemp -d "$LOG/$NOME.XXXXXX")

motivo="creazione del file immagine non riuscita"
truncate -s "${totale_mib}M" "$tmp_out"

# Tabella GPT: tutte le partizioni allineate a 1 MiB.
motivo="scrittura della tabella GPT con sfdisk non riuscita (vedere il registro)"
{
    echo "label: gpt"
    echo "label-id: $uuid_disco"
    echo "unit: sectors"
    echo "first-lba: $SETTORI_MIB"
    inizio=$SETTORI_MIB
    echo "start=$inizio, size=$((esp_mib * SETTORI_MIB)), type=$GUID_ESP, uuid=$uuid_esp, name=\"esp\""
    inizio=$((inizio + esp_mib * SETTORI_MIB))
    for i in "${!nomi[@]}"; do
        echo "start=$inizio, size=$((mibs[i] * SETTORI_MIB)), type=$GUID_DATI, name=\"${nomi[$i]}\""
        inizio=$((inizio + mibs[i] * SETTORI_MIB))
    done
    if [ "$rapporti_mib" -gt 0 ]; then
        echo "start=$inizio, size=$((rapporti_mib * SETTORI_MIB)), type=$GUID_DATI_MS, name=\"chuwi-rapporti\""
    fi
} >"$tmp_dir/gpt.sfdisk"
sfdisk --no-reread --no-tell-kernel "$tmp_out" <"$tmp_dir/gpt.sfdisk" >>"$REG" 2>&1

# Partizione EFI: FAT32 dentro il file all'offset di 1 MiB, riempita con mtools.
esp_offset=$MIB
mt="$tmp_out@@$esp_offset"
# Con --offset mkfs.vfat sceglie la dimensione dei cluster in base alla dimensione dell'INTERO file
# e non della partizione: su un disco grande verrebbero troppo grossi e il FAT32 avrebbe meno dei
# 65525 cluster minimi (il firmware UEFI lo rifiuta: "Not Found"). Si fissa quindi a mano la
# dimensione del cluster: la piu' grande che lasci almeno 70000 cluster.
esp_settori=$((esp_mib * SETTORI_MIB))
spc=1
while [ $((esp_settori / (spc * 2))) -ge 70000 ] && [ "$spc" -lt 64 ]; do spc=$((spc * 2)); done
motivo="formattazione FAT32 della partizione EFI non riuscita (vedere il registro)"
mkfs.vfat -F 32 -n ESP -s "$spc" --offset "$SETTORI_MIB" "$tmp_out" $((esp_mib * 1024)) >>"$REG" 2>&1

# Controllo: il numero di cluster calcolato dal settore di avvio deve essere almeno 65525.
campo() { # offset in byte dal settore di avvio, lunghezza (1, 2 o 4): valore little-endian
    od -An -tu"$2" -j $((esp_offset + $1)) -N "$2" --endian=little "$tmp_out" | tr -d ' \n'
}
motivo="lettura del settore di avvio della partizione EFI non riuscita"
bpb_spc=$(campo 13 1)
bpb_riservati=$(campo 14 2)
bpb_fat=$(campo 16 1)
bpb_totale=$(campo 32 4)
bpb_fatsz=$(campo 36 4)
cluster=$(((bpb_totale - bpb_riservati - bpb_fat * bpb_fatsz) / bpb_spc))
motivo="la partizione EFI avrebbe solo $cluster cluster FAT32 (minimo 65525): aumentare --esp-mib"
[ "$cluster" -ge 65525 ] || exit 1
say "Partizione EFI: FAT32, $cluster cluster da $((bpb_spc * 512)) byte"

# Configurazione di systemd-boot (file di testo).
motivo="scrittura della configurazione di systemd-boot non riuscita"
mkdir -p "$tmp_dir/loader/entries"
if [ "$menu" -eq 1 ]; then
    # Menu: una voce per riga di avvio/menu/voci.conf (la prima e' android.conf, la predefinita).
    motivo="genera-menu.sh non e' riuscito (vedere il registro)"
    voci_menu=$(bash "$DIR/menu/genera-menu.sh" --out "$tmp_dir" --cmdline "$cmdline" --titolo "$titolo" \
        --timeout "$timeout_menu" 2>>"$REG")
else
    voci_menu="android.conf"
    {
        echo "default android.conf"
        echo "timeout $timeout_menu"
        echo "editor yes"
    } >"$tmp_dir/loader/loader.conf"
    {
        echo "title   $titolo"
        echo "linux   /android/bzImage"
        echo "initrd  /android/ramdisk.img"
        echo "options $cmdline"
    } >"$tmp_dir/loader/entries/android.conf"
fi

motivo="copia dei file nella partizione EFI non riuscita (vedere il registro)"
MTOOLS_SKIP_CHECK=1 mmd -i "$mt" ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries ::/android >>"$REG" 2>&1
MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$bootloader" ::/EFI/BOOT/BOOTX64.EFI >>"$REG" 2>&1
MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$tmp_dir/loader/loader.conf" ::/loader/loader.conf >>"$REG" 2>&1
for v in $voci_menu; do
    MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$tmp_dir/loader/entries/$v" "::/loader/entries/$v" >>"$REG" 2>&1
done
MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$kernel" ::/android/bzImage >>"$REG" 2>&1
# Le ramdisk si uniscono qui, byte per byte, in un solo file (come fa un bootloader Android) e non
# con piu' righe "initrd" di systemd-boot: questo le separa con zeri di allineamento, e il
# decompressore lz4 del kernel, davanti a due flussi lz4 non adiacenti, fallisce
# ("Initramfs unpacking failed: Decoding failed", misurato).
cat "${initrd[@]}" >"$tmp_dir/ramdisk.img"
MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$tmp_dir/ramdisk.img" ::/android/ramdisk.img >>"$REG" 2>&1

# Partizioni di Android: si copia il contenuto all'offset giusto (i vuoti restano a zero).
inizio_mib=$((1 + esp_mib))
for i in "${!nomi[@]}"; do
    s=${sorgenti[$i]}
    if [ -n "$s" ]; then
        motivo="copia di ${nomi[$i]} nella partizione non riuscita"
        if e_sparso "$s"; then
            simg=$(trova_simg2img)
            say "${nomi[$i]}: immagine sparsa, converto con $simg"
            motivo="conversione di ${nomi[$i]} con simg2img non riuscita (vedere il registro)"
            "$simg" "$s" "$tmp_dir/${nomi[$i]}.raw" >>"$REG" 2>&1
            s=$tmp_dir/${nomi[$i]}.raw
            motivo="la conversione di ${nomi[$i]} e' piu' grande della partizione"
            [ "$(mib_di_file "$s")" -le "${mibs[$i]}" ] || exit 1
            motivo="copia di ${nomi[$i]} nella partizione non riuscita"
        fi
        dd if="$s" of="$tmp_out" bs=1M seek="$inizio_mib" conv=notrunc,sparse status=none >>"$REG" 2>&1
        rm -f "$tmp_dir/${nomi[$i]}.raw"
    elif [ "${nomi[$i]}" = "metadata" ]; then
        # ext4 dentro il file all'offset della partizione, senza root. mke2fs 1.47 attiva
        # orphan_file e metadata_csum_seed: richiedono un kernel >= 6.5 (il nostro e' 7.3).
        mke2fs=$(trova_mke2fs)
        motivo="formattazione ext4 di metadata con $mke2fs non riuscita (vedere il registro)"
        "$mke2fs" -t ext4 -q -F -E "offset=$((inizio_mib * MIB))" "$tmp_out" "${mibs[$i]}M" >>"$REG" 2>&1
        say "metadata: formattata ext4 con $mke2fs"
        # Etichetta SELinux della radice (6.1): un ext4 appena formattato non ha l'attributo e il kernel la vede "unlabeled" finche'
        # init non la rietichetta; ueventd (parte prima) vi cerca ("search" su "/") e lasciava un rifiuto a ogni avvio.
        # Non fatale: senza debugfs resta solo il rifiuto.
        debugfs=$(dirname "$mke2fs")/debugfs
        if [ -x "$debugfs" ]; then
            off="$tmp_out?offset=$((inizio_mib * MIB))"
            "$debugfs" -w -R 'ea_set / security.selinux u:object_r:metadata_file:s0' "$off" >>"$REG" 2>&1 || true
            # debugfs esce con 0 anche se fallisce: si rilegge l'attributo
            # (l'uscita si salva prima: con pipefail un "grep -q" in pipeline puo' chiudere la pipe e far fallire debugfs)
            etichetta_radice=$("$debugfs" -R 'ea_get / security.selinux' "$off" 2>&1) || etichetta_radice=
            if grep -q metadata_file <<<"$etichetta_radice"; then
                say "metadata: radice etichettata metadata_file"
            else
                say "metadata: etichetta della radice non scritta (vedere il registro)"
            fi
        else
            say "metadata: debugfs non trovato accanto a mke2fs, radice senza etichetta SELinux"
        fi
    fi
    inizio_mib=$((inizio_mib + mibs[i]))
done

# Partizione dei rapporti: FAT32 con etichetta di volume, in fondo (stessi accorgimenti sul numero dei cluster della ESP).
if [ "$rapporti_mib" -gt 0 ]; then
    motivo="formattazione FAT32 della partizione chuwi-rapporti non riuscita (vedere il registro)"
    rapporti_offset_settori=$((inizio_mib * SETTORI_MIB))
    rapporti_settori=$((rapporti_mib * SETTORI_MIB))
    spc_r=1
    while [ $((rapporti_settori / (spc_r * 2))) -ge 70000 ] && [ "$spc_r" -lt 64 ]; do spc_r=$((spc_r * 2)); done
    mkfs.vfat -F 32 -n RAPPORTI -s "$spc_r" --offset "$rapporti_offset_settori" "$tmp_out" $((rapporti_mib * 1024)) >>"$REG" 2>&1
    say "chuwi-rapporti: FAT32, etichetta RAPPORTI, cluster da $((spc_r * 512)) byte"
fi

# --- Verifica ---
motivo="la tabella GPT prodotta non e' valida (sfdisk --verify)"
sfdisk --verify "$tmp_out" >>"$REG" 2>&1
motivo="UUID della partizione EFI letto dall'immagine diverso da quello previsto"
[ "$(sfdisk --part-uuid "$tmp_out" 1 | tr 'A-F' 'a-f')" = "$uuid_esp" ] || exit 1
for i in "${!nomi[@]}"; do
    motivo="nome della partizione $((i + 2)) letto dall'immagine diverso da \"${nomi[$i]}\""
    [ "$(sfdisk --part-label "$tmp_out" $((i + 2)))" = "${nomi[$i]}" ] || exit 1
done
if [ "$rapporti_mib" -gt 0 ]; then
    motivo="nome o tipo della partizione chuwi-rapporti letti dall'immagine non sono quelli previsti"
    n_r=$((${#nomi[@]} + 2))
    [ "$(sfdisk --part-label "$tmp_out" "$n_r")" = "chuwi-rapporti" ] || exit 1
    [ "$(sfdisk --part-type "$tmp_out" "$n_r" | tr 'a-f' 'A-F')" = "$GUID_DATI_MS" ] || exit 1
fi
motivo="il contenuto della partizione EFI non e' leggibile con mtools"
MTOOLS_SKIP_CHECK=1 mdir -i "$mt" -/ ::/ >>"$REG" 2>&1 || true
for f in ::/EFI/BOOT/BOOTX64.EFI ::/loader/loader.conf ::/loader/entries/android.conf ::/android/bzImage; do
    MTOOLS_SKIP_CHECK=1 mtype -i "$mt" "$f" >/dev/null 2>&1 || { motivo="manca $f nella partizione EFI"; exit 1; }
done

# --- Consegna ---
motivo="spostamento dell'immagine in $out non riuscito"
chmod 0644 "$tmp_out" # mktemp la crea riservata al proprietario
mv -f "$tmp_out" "$out"
tmp_out=""
{
    echo "immagine: $out"
    echo "data: $(date '+%F %T')"
    echo "systemd-boot: $versione_boot"
    echo "systemd-boot sha256: $(sha256sum "$bootloader" | cut -d' ' -f1)"
    echo "uuid disco: $uuid_disco"
    echo "uuid partizione esp: $uuid_esp"
    echo "kernel: $kernel sha256 $(sha256sum "$kernel" | cut -d' ' -f1)"
    for r in "${initrd[@]}"; do echo "ramdisk: $r sha256 $(sha256sum "$r" | cut -d' ' -f1)"; done
    for i in "${!nomi[@]}"; do echo "partizione $((i + 2)): ${nomi[$i]} ${mibs[$i]} MiB ${sorgenti[$i]}"; done
    [ "$rapporti_mib" -eq 0 ] || echo "partizione $((${#nomi[@]} + 2)): chuwi-rapporti ${rapporti_mib} MiB FAT32 RAPPORTI"
    echo "kernel cmdline: $cmdline"
    echo "--- sfdisk -d ---"
    sfdisk -d "$out"
} >"$out.info"

finale=1
echo "FINITO OK" >"$STATO"
say "Tabella delle partizioni verificata (sfdisk --verify); informazioni in $out.info"
say "IMMAGINE: OK $out"
