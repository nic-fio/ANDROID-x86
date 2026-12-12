#!/usr/bin/env python3
# Pilota della versione a testo dell'installazione (app/installa/motore/chuwi-installa.c, --interattivo) dalla console
# seriale di QEMU (socket unix). Lanciato da prova-installa-testo.sh con "python3 -I".
# uso: pilota-installa.py <socket> <scenario> <registro> [disco-atteso-nel-modello]
#   scenario: annulla (scrive 0), conferma-sbagliata (scrive "cancella"), installa (scrive CANCELLA)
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


def aspetta(testo, timeout):
    global pos
    fine = time.time() + timeout
    while time.time() < fine:
        i = buf.find(testo, pos)
        e = buf.find("ERRORE:", pos)
        if e >= 0 and (i < 0 or e < i):
            sys.exit("il motore ha dato un errore: %r" % buf[e : e + 200])
        if i >= 0:
            pos = i + len(testo)
            return True
        leggi(2)
    sys.exit("non e' comparso: %r (ultime righe: %r)" % (testo, buf[-400:]))


def scrivi(t):
    s.sendall(t.encode())


aspetta("Scrivi il numero del disco", 420)
elenco = buf[: pos]
elenco = elenco[elenco.rfind("Dischi su cui si puo' installare") :]
voci = re.findall(r"^\s*(\d+)\) (.*?) - ([\d.]+) GB - (\w+) \((\w+)\)$", elenco, re.M)
print("elenco dei dischi:\n" + elenco.strip())
if len(voci) != 1 or modello not in voci[0][1]:
    sys.exit("attesa una sola voce con %r, trovate: %r" % (modello, voci))
if "sda (sorgente)" not in elenco:
    sys.exit("la chiavetta sorgente non e' indicata come non adatta (sorgente): %r" % elenco)
# i dischi troppo piccoli, per nome: deve esserci l'altro NVMe (quello da 2 GiB), mai la chiavetta ne' il disco scelto
piccoli = re.findall(r"(\w+) \(troppo piccolo, servono almeno (\d+) GB\)", elenco)
if not piccoli:
    sys.exit("il disco piccolo non e' indicato come \"troppo piccolo, servono almeno N GB\": %r" % elenco)
for nome_p, gb in piccoli:
    if nome_p == "sda" or nome_p == voci[0][4] or not nome_p.startswith("nvme"):
        sys.exit("disco indicato come troppo piccolo per errore: %s (%r)" % (nome_p, elenco))
    if not 3 <= int(gb) <= 20:
        sys.exit("lo spazio richiesto indicato (%s GB) non e' plausibile per questo sistema" % gb)
numero = voci[0][0]

if scenario == "annulla":
    scrivi("0\n")
    aspetta("Annullato: nessun disco e' stato toccato", 30)
    aspetta("Invio per riavviare", 30)
    scrivi("\n")
    print("annullato al primo prompt")
elif scenario == "conferma-sbagliata":
    scrivi(numero + "\n")
    aspetta("Scrivi CANCELLA per confermare", 30)
    scrivi("cancella\n")
    aspetta("Annullato: nessun disco e' stato toccato", 30)
    aspetta("Invio per riavviare", 30)
    scrivi("\n")
    print("annullato con conferma sbagliata")
elif scenario == "installa":
    scrivi(numero + "\n")
    aspetta("TUTTO il contenuto di", 30)
    aspetta("Scrivi CANCELLA per confermare", 30)
    scrivi("CANCELLA\n")
    aspetta("Installazione in corso", 30)
    for p in (10, 50, 100):
        aspetta("  %d%%" % p, 1500)
    aspetta("Installazione completata", 600)
    aspetta("Togli la chiavetta e premi Invio per riavviare", 30)
    scrivi("\n")
    print("installazione completata")
else:
    sys.exit("scenario sconosciuto")
time.sleep(2)
leggi(3)
