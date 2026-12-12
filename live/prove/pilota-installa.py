#!/usr/bin/env python3
# Pilota della versione a testo dell'installazione (app/installa/motore/chuwi-installa.c, --interattivo) dalla console
# seriale di QEMU (socket unix). Lanciato da prova-installa-testo.sh con "python3 -I".
# uso: pilota-installa.py <socket> <scenario> <registro> [disco-atteso-nel-modello]
#   scenario: annulla (scrive 0), conferma-sbagliata (scrive "erase", minuscolo), installa (scrive ERASE); i messaggi del motore sono in inglese
# Esce 0 se lo scenario e' andato come previsto; altrimenti 1 con il motivo su stderr.
import re, socket, sys, time

sock_path, scenario, registro = sys.argv[1:4]
modello = sys.argv[4] if len(sys.argv) > 4 else "QEMU NVMe Ctrl"
s = socket.socket(socket.AF_UNIX)
for _ in range(120):
    try:
        s.connect(sock_path)
        break
    except OSError:
        time.sleep(0.5)
else:
    sys.exit("socket seriale non raggiungibile")
s.settimeout(1)
log = open(registro, "ab")
buf = ""
pos = 0


def leggi(secondi):
    global buf
    fine = time.time() + secondi
    while time.time() < fine:
        try:
            d = s.recv(65536)
        except socket.timeout:
            continue
        if not d:
            break
        log.write(d)
        log.flush()
        buf += d.decode(errors="replace").replace("\r", "")
        return True
    return False


# Le righe del kernel ("[   24.341297] nvme0n1: p1 ...") possono arrivare sulla stessa console in mezzo a una frase del
# motore: si tolgono (solo le righe complete) prima di cercare. pos e' una posizione nel testo ripulito: le righe tolte
# stanno sempre dopo pos, quindi il testo ripulito prima di pos non cambia.
RIGA_KERNEL = re.compile(r"\[ *\d+\.\d+\] [^\n]*\n")


def pulito():
    return RIGA_KERNEL.sub("", buf)


def aspetta(testo, timeout):
    global pos
    fine = time.time() + timeout
    while time.time() < fine:
        b = pulito()
        i = b.find(testo, pos)
        e = b.find("ERROR:", pos)
        if e >= 0 and (i < 0 or e < i):
            sys.exit("il motore ha dato un errore: %r" % b[e : e + 200])
        if i >= 0:
            pos = i + len(testo)
            return True
        leggi(2)
    sys.exit("non e' comparso: %r (ultime righe: %r)" % (testo, buf[-400:]))


def scrivi(t):
    s.sendall(t.encode())


aspetta("Type the disk number", 420)
elenco = pulito()[: pos]
elenco = elenco[elenco.rfind("Disks you can install on") :]
voci = re.findall(r"^\s*(\d+)\) (.*?) - ([\d.]+) GB - (\w+) \((\w+)\)$", elenco, re.M)
print("elenco dei dischi:\n" + elenco.strip())
if len(voci) != 1 or modello not in voci[0][1]:
    sys.exit("attesa una sola voce con %r, trovate: %r" % (modello, voci))
if "sda (sorgente)" not in elenco:
    sys.exit("la chiavetta sorgente non e' indicata come non adatta (sorgente): %r" % elenco)
# i dischi troppo piccoli, per nome: deve esserci l'altro NVMe (quello da 2 GiB), mai la chiavetta ne' il disco scelto
piccoli = re.findall(r"(\w+) \(too small, needs at least (\d+) GB\)", elenco)
if not piccoli:
    sys.exit("il disco piccolo non e' indicato come \"too small, needs at least N GB\": %r" % elenco)
for nome_p, gb in piccoli:
    if nome_p == "sda" or nome_p == voci[0][4] or not nome_p.startswith("nvme"):
        sys.exit("disco indicato come troppo piccolo per errore: %s (%r)" % (nome_p, elenco))
    if not 3 <= int(gb) <= 20:
        sys.exit("lo spazio richiesto indicato (%s GB) non e' plausibile per questo sistema" % gb)
numero = voci[0][0]

if scenario == "annulla":
    scrivi("0\n")
    aspetta("Cancelled: no disk was touched", 30)
    aspetta("Press Enter to restart", 30)
    scrivi("\n")
    print("annullato al primo prompt")
elif scenario == "conferma-sbagliata":
    scrivi(numero + "\n")
    aspetta("Type ERASE to confirm", 30)
    scrivi("erase\n")
    aspetta("Cancelled: no disk was touched", 30)
    aspetta("Press Enter to restart", 30)
    scrivi("\n")
    print("annullato con conferma sbagliata")
elif scenario == "installa":
    scrivi(numero + "\n")
    aspetta("ALL the contents of", 30)
    aspetta("Type ERASE to confirm", 30)
    scrivi("ERASE\n")
    aspetta("Installing on", 30)
    for p in (10, 50, 100):
        aspetta("  %d%%" % p, 1500)
    aspetta("Installation complete", 600)
    aspetta("Remove the USB stick and press Enter to restart", 30)
    scrivi("\n")
    print("installazione completata")
else:
    sys.exit("scenario sconosciuto")
time.sleep(2)
leggi(3)
