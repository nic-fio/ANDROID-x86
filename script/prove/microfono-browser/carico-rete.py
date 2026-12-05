#!/usr/bin/env python3
# Server del carico di rete per la prova B di sequenza-rete-tablet.sh: a ogni connessione TCP manda zeri senza fermarsi (fino a
# <MB> mega per connessione, poi chiude) e conta i byte spediti. Il tablet scarica con "nc" dall'indirizzo LAN del server: il
# traffico passa dal Wi-Fi, NON da adb. Solo libreria standard.
# uso: carico-rete.py <porta> <file dei conteggi> [--mb N]
#   file dei conteggi   una riga al secondo: "<epoca> <byte spediti in tutto> <connessioni aperte>"
#   --mb N              mega per connessione (predefinito 64)
# Scrive <file dei conteggi>.pronto quando e' in ascolto (su 0.0.0.0).
import os
import socket
import sys
import threading
import time

if len(sys.argv) < 3:
    sys.exit("uso: carico-rete.py <porta> <file dei conteggi> [--mb N]")
PORTA = int(sys.argv[1])
CONTEGGI = sys.argv[2]
MB = 64
a = sys.argv[3:]
while a:
    if a[0] == "--mb" and len(a) > 1:
        MB = int(a[1]); a = a[2:]
    else:
        sys.exit("argomento sconosciuto: " + a[0])

blocco = b"\0" * 65536
lock = threading.Lock()
totale = 0
aperte = 0


def servi(c, indirizzo):
    global totale, aperte
    with lock:
        aperte += 1
    mandati = 0
    try:
        while mandati < MB * 1024 * 1024:
            c.sendall(blocco)
            mandati += len(blocco)
            with lock:
                totale += len(blocco)
    except OSError:
        pass
    finally:
        with lock:
            aperte -= 1
        c.close()


def scrivi():
    with open(CONTEGGI, "w") as f:
        while True:
            with lock:
                riga = "%.3f %d %d\n" % (time.time(), totale, aperte)
            f.write(riga)
            f.flush()
            time.sleep(1)


s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("0.0.0.0", PORTA))
s.listen(16)
threading.Thread(target=scrivi, daemon=True).start()
open(CONTEGGI + ".pronto", "w").write("0.0.0.0:%d\n" % PORTA)
while True:
    c, ind = s.accept()
    threading.Thread(target=servi, args=(c, ind[0]), daemon=True).start()
