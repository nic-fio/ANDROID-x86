#!/usr/bin/env bash
# Prepara il server di compilazione (Debian 13) per AOSP e QEMU/KVM.
# Da lanciare come root dopo ogni riavvio, perché la radice è in RAM. Idempotente.
set -Eeuo pipefail

ESSENZIALI=(
    git gnupg flex bison build-essential zip unzip curl zlib1g-dev libc6-dev-i386
    x11proto-core-dev libx11-dev lib32z1-dev libgl1-mesa-dev libxml2-utils xsltproc
    fontconfig rsync python3 ca-certificates openssh-client acl
)
MACCHINA_VIRTUALE=(
    qemu-system-x86 qemu-utils ovmf mtools dosfstools gdisk systemd-boot-efi libpulse0 libnss3 libxkbfile1 libxcomposite1
    libxcursor1 libxi6 libxtst6 libasound2t64 libgl1
)
COMODITA=(tmux htop less pciutils shellcheck)
KERNEL=(bc libelf-dev libssl-dev dwarves cpio kmod zstd xz-utils)
# ffmpeg: serve a scarica-vlc.sh quando lo spezzone di prova non e' in cache; python3-numpy: prove del microfono.
# python3-venv, python3-dev, libdbus-glib-1-2, jq: installati a mano sul server il 2026-12-08 (apt history), uso non
# documentato in nessuno script del progetto; messi qui perche' un server rifatto da zero abbia lo stesso stato.
FACOLTATIVI=(ffmpeg python3-numpy python3-venv python3-dev libdbus-glib-1-2 jq)
REPO_URL=https://storage.googleapis.com/git-repo-downloads/repo
LAVORO=/media/CHUWI-ANDROID
CHROMIUM_PACCHETTI=$LAVORO/app/browser/pacchetti.txt # gruppo facoltativo CHROMIUM

if [ "$(id -u)" -ne 0 ]; then
    echo "uso: sudo bash dopo-riavvio.sh   (va lanciato come root)" >&2
    exit 1
fi

# Qualunque uscita con errore stampa come ultima riga "SERVER NON PRONTO: <motivo>".
# "passo" descrive l'operazione in corso: è il motivo se qualcosa fallisce lì.
passo="errore imprevisto"
riga_err=""
finale=0
rc=0 # dichiarata qui perche' la legge il trap di uscita
trap 'riga_err=" (riga $LINENO)"' ERR
trap 'rc=$?; if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then echo; echo "SERVER NON PRONTO: ${passo}${riga_err}"; fi' EXIT

owner=${SUDO_USER:-nicfio}
[ "$owner" != root ] || owner=nicfio
if ! id -u "$owner" >/dev/null 2>&1; then
    echo "ERRORE: l'utente $owner non esiste su questo server" >&2
    passo="utente $owner inesistente"
    exit 1
fi
export DEBIAN_FRONTEND=noninteractive

# --- Pacchetti ---
passo="apt-get update fallito: controllare la rete"
apt-get update
# Gli essenziali per primi: se falliscono lo script si ferma.
passo="installazione dei pacchetti essenziali fallita"
apt-get install -y --no-install-recommends "${ESSENZIALI[@]}"
# Gli altri gruppi: un fallimento viene solo segnalato nel riepilogo.
non_installati=()
apt-get install -y --no-install-recommends "${MACCHINA_VIRTUALE[@]}" || non_installati+=("macchina virtuale")
apt-get install -y --no-install-recommends "${COMODITA[@]}" || non_installati+=("comodità")
apt-get install -y --no-install-recommends "${KERNEL[@]}" || non_installati+=("kernel")
apt-get install -y --no-install-recommends "${FACOLTATIVI[@]}" || non_installati+=("facoltativi (ffmpeg, numpy)")
# Chromium: i pacchetti (uno per riga) li elenca il file dell'app, se esiste.
if [ -f "$CHROMIUM_PACCHETTI" ]; then
    mapfile -t chromium < <(grep -vE '^[[:space:]]*(#|$)' "$CHROMIUM_PACCHETTI" | tr -d '\r' || true)
    if [ "${#chromium[@]}" -gt 0 ]; then
        apt-get install -y --no-install-recommends "${chromium[@]}" || non_installati+=("chromium")
    fi
fi

passo="errore imprevisto nella preparazione di KVM"
# --- Accesso a KVM per il proprietario ---
# Gruppo kvm: vale per le nuove sessioni. ACL: vale subito.
acl_ok=1
if getent group kvm >/dev/null; then
    usermod -aG kvm "$owner"
fi
[ -e /dev/vhost-net ] || modprobe vhost_net 2>/dev/null || echo "AVVISO: vhost_net non caricato (non fatale)" >&2
# Scheda audio Loopback: la usano le prove del microfono (prova-microfono-voce, pagina-microfono-qemu).
grep -q "Loopback" /proc/asound/cards 2>/dev/null || modprobe snd-aloop 2>/dev/null || echo "AVVISO: snd-aloop non caricato (servono le prove del microfono)" >&2
# Regola udev: se i nodi vengono ricreati (evento udev) l'ACL si rimette da sola.
# La radice è in RAM: la regola va riscritta a ogni avvio (idempotente: si sovrascrive).
# Numero 99: deve girare DOPO 73-seat-late.rules, il cui "uaccess" riscrive le ACL e toglie quella
# del proprietario (causa della perdita di accesso a /dev/kvm del 2026-12-07, 07:28; provato).
setfacl_bin="$(command -v setfacl || true)"
if [ -n "$setfacl_bin" ]; then
    rm -f /etc/udev/rules.d/70-chuwi-proprietario.rules # nome vecchio, girava prima di uaccess
    regola=/etc/udev/rules.d/99-chuwi-proprietario.rules
    cat > "$regola" <<EOF_REGOLA
# Generato da dopo-riavvio.sh: accesso del proprietario a KVM, vhost-net e /dev/snd.
KERNEL=="kvm", RUN+="$setfacl_bin -m u:$owner:rw \$devnode"
KERNEL=="vhost-net", RUN+="$setfacl_bin -m u:$owner:rw \$devnode"
SUBSYSTEM=="sound", ENV{DEVNAME}=="/dev/snd/*", RUN+="$setfacl_bin -m u:$owner:rw \$devnode"
EOF_REGOLA
    udevadm control --reload || echo "AVVISO: udevadm control --reload fallito" >&2
else
    echo "AVVISO: setfacl non trovato: regola udev non installata" >&2
fi
for dev in /dev/kvm /dev/vhost-net /dev/snd/*; do
    if [ -e "$dev" ]; then
        if ! setfacl -m "u:$owner:rw" "$dev"; then
            echo "AVVISO: setfacl su $dev fallito" >&2
            [ "$dev" != /dev/kvm ] || acl_ok=0
        fi
    fi
done
if [ -e /dev/kvm ] && ! getfacl -p /dev/kvm 2>/dev/null | grep -q "^user:$owner:rw"; then
    acl_ok=0
fi

# --- Swap ---
# Si attiva solo se è di root con permessi 600 (altrimenti swapon si rifiuta o è insicuro).
if [ -e /media/swapfile ] && ! grep -q '^/media/swapfile[[:space:]]' /proc/swaps; then
    if [ "$(stat -c '%U %a' /media/swapfile)" = "root 600" ]; then
        swapon /media/swapfile || echo "AVVISO: swapon di /media/swapfile fallito" >&2
    else
        echo "AVVISO: /media/swapfile non è di root con permessi 600: swap non attivata" >&2
    fi
fi

# --- Cartelle di lavoro (chown NON ricorsivo: aosp/ sarà enorme) ---
mkdir -p "$LAVORO" "$LAVORO/aosp" "$LAVORO/log" "$LAVORO/bin"
chown -h "$owner": "$LAVORO" "$LAVORO/aosp" "$LAVORO/log" "$LAVORO/bin"

# --- Strumento repo ---
# Scaricato come proprietario: root non scrive nelle sue cartelle.
if [ ! -e "$LAVORO/bin/repo" ]; then
    passo="scaricamento di repo fallito"
    tmp=$(runuser -u "$owner" -- mktemp "$LAVORO/bin/repo.XXXXXX")
    if runuser -u "$owner" -- curl --fail --silent --show-error --location "$REPO_URL" -o "$tmp" &&
        runuser -u "$owner" -- chmod 755 "$tmp" &&
        runuser -u "$owner" -- mv "$tmp" "$LAVORO/bin/repo"; then
        :
    else
        runuser -u "$owner" -- rm -f "$tmp"
        echo "ERRORE: scaricamento di repo fallito ($REPO_URL)" >&2
        exit 1
    fi
fi
passo="errore imprevisto nella configurazione finale"
# Il file è modificabile dal proprietario: usare repo solo come quell'utente, mai come root.
ln -sfn "$LAVORO/bin/repo" /usr/local/bin/repo

# --- Configurazione git del proprietario (la home può essere in RAM) ---
git_come_owner() { runuser -u "$owner" -- git "$@"; }
[ -n "$(git_come_owner config --global --get user.name || true)" ] || git_come_owner config --global user.name "$owner"
[ -n "$(git_come_owner config --global --get user.email || true)" ] || git_come_owner config --global user.email "$owner@localhost"
[ -n "$(git_come_owner config --global --get color.ui || true)" ] || git_come_owner config --global color.ui false

# --- Claude Code (installato sul disco persistente; la home è in RAM) ---
# Si rimettono, come proprietario, i collegamenti in ~/.local e il blocco in ~/.bashrc. Idempotente.
CLAUDE_DISCO=$LAVORO/claude-code
claude_msg="Claude Code: non installato sul disco ($CLAUDE_DISCO): passo saltato"
if [ -d "$CLAUDE_DISCO/share/versions" ] && [ -n "$(ls -A "$CLAUDE_DISCO/share/versions")" ]; then
    passo="errore imprevisto nel ripristino di Claude Code"
    claude_ver=$(ls -1 "$CLAUDE_DISCO/share/versions" | sort -V | tail -n1)
    owner_home=$(getent passwd "$owner" | cut -d: -f6)
    runuser -u "$owner" -- mkdir -p "$owner_home/.local/share" "$owner_home/.local/bin" "$CLAUDE_DISCO/config"
    runuser -u "$owner" -- ln -sfn "$CLAUDE_DISCO/share" "$owner_home/.local/share/claude"
    runuser -u "$owner" -- ln -sfn "$CLAUDE_DISCO/share/versions/$claude_ver" "$owner_home/.local/bin/claude"
    if ! grep -qs '^# >>> chuwi-claude-code >>>$' "$owner_home/.bashrc"; then
        runuser -u "$owner" -- tee -a "$owner_home/.bashrc" >/dev/null <<EOF
# >>> chuwi-claude-code >>>
export CLAUDE_CONFIG_DIR=$CLAUDE_DISCO/config
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH" ;; esac
# <<< chuwi-claude-code <<<
EOF
    fi
    claude_msg="Claude Code: collegamenti rimessi (versione $claude_ver)"
fi
echo "$claude_msg"

# --- Riepilogo ---
motivi=()
riga() { # nome, comando...
    local nome=$1
    shift
    if command -v "$1" >/dev/null 2>&1; then
        printf '%-22s %s\n' "$nome" "$("$@" 2>&1 | head -n1)"
    else
        printf '%-22s MANCANTE\n' "$nome"
        return 1
    fi
}

echo
echo "=== RIEPILOGO ==="
riga git git --version || motivi+=("git mancante")
riga python3 python3 --version || motivi+=("python3 mancante")
riga gcc gcc --version || motivi+=("gcc mancante")
riga make make --version || motivi+=("make mancante")
riga qemu qemu-system-x86_64 --version || motivi+=("qemu-system-x86_64 mancante")
if [ -x "$LAVORO/bin/repo" ] && [ -L /usr/local/bin/repo ]; then
    printf '%-22s presente (%s)\n' repo /usr/local/bin/repo
else
    printf '%-22s MANCANTE\n' repo
    motivi+=("repo mancante")
fi

if runuser -u "$owner" -- bash -c 'test -r /dev/kvm && test -w /dev/kvm' 2>/dev/null; then
    printf '%-22s accessibile (lettura e scrittura) a %s\n' "/dev/kvm" "$owner"
else
    printf '%-22s NON accessibile a %s\n' "/dev/kvm" "$owner"
    motivi+=("/dev/kvm non accessibile a $owner")
fi
if grep -q "Loopback" /proc/asound/cards 2>/dev/null; then
    # shellcheck disable=SC2016  # il test gira nella shell dell'utente, non qui
    if runuser -u "$owner" -- bash -c 'test -r /dev/snd/controlC0 && for n in /dev/snd/pcmC*D*; do test -r "$n" && test -w "$n" || exit 1; done' 2>/dev/null; then
        printf '%-22s accessibile a %s\n' "/dev/snd" "$owner"
    else
        printf '%-22s NON accessibile a %s\n' "/dev/snd" "$owner"
        motivi+=("/dev/snd non accessibile a $owner")
    fi
fi
if [ "$acl_ok" -eq 0 ]; then
    echo "AVVISO: ACL su /dev/kvm non applicata (le sessioni già aperte non hanno accesso: serve un nuovo login)"
fi

if grep -q '^/media/swapfile[[:space:]]' /proc/swaps; then
    printf '%-22s attiva (%s)\n' swap "$(swapon --show=NAME,SIZE --noheadings | awk '$1=="/media/swapfile"{print $2}')"
else
    printf '%-22s NON attiva\n' swap
fi

printf '%-22s %s liberi\n' "spazio su /media" "$(df -h --output=avail /media | tail -n1 | tr -d ' ')"

if [ "${#non_installati[@]}" -gt 0 ]; then
    echo "Gruppi di pacchetti NON installati: ${non_installati[*]}"
else
    echo "Gruppi di pacchetti non installati: nessuno"
fi

echo
finale=1
if [ "${#motivi[@]}" -eq 0 ]; then
    echo "SERVER PRONTO"
else
    echo "SERVER NON PRONTO: $(IFS=';'; echo "${motivi[*]}")"
    exit 1
fi
