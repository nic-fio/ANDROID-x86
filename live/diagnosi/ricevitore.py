#!/usr/bin/env python3
"""Ricevitore dei registri del tablet (binario 2-C, fase 2.2). Lo lancia ricevitore-diagnosi.sh.

Protocollo (una connessione TCP per blocco, aperta dal tablet; la prima riga decide):
  CHUWI-DIAG 1 <boot> <nome> <offset> <n>\\n + n byte
      scrive i n byte in <cartella sessione>/<nome> a partire da <offset> (idempotente: un blocco
      rimandato sovrascrive gli stessi byte) e risponde "OK <offset+n>\\n". Se <offset> e' oltre la
      fine del file risponde "RESEND <dimensione>\\n": il tablet riparte da li'.
  CHUWI-ADB 1 <boot>\\n
      il tablet offre un collegamento verso il proprio adbd; resta in attesa. Quando qualcuno si
      collega a 127.0.0.1:<porta adb> (predefinita 5586) il ricevitore lo unisce a quello piu' recente.
Cartella di una sessione (un avvio del tablet, riconosciuto da <boot>): <radice>/<AAAA-MM-GG-HHMMSS>/.
"""
import argparse
import os
import re
import socket
import socketserver
import sys
import threading
import time

RADICE = None
SESSIONI = {}  # boot -> cartella
BLOCCO = threading.Lock()
PONTI = []  # collegamenti adb del tablet in attesa
PONTI_LOCK = threading.Lock()
RE_BOOT = re.compile(r"^[0-9a-f]{4,32}$")
RE_NOME = re.compile(r"^[A-Za-z0-9._-]{1,48}$")
MAX_BLOCCO = 4 * 1024 * 1024


def log(msg):
    print(time.strftime("%F %T"), msg, flush=True)


def cartella_sessione(boot, peer):
    with BLOCCO:
        if boot in SESSIONI:
            return SESSIONI[boot]
        for d in sorted(os.listdir(RADICE)):
            marca = os.path.join(RADICE, d, ".sessione")
            try:
                with open(marca) as f:
                    if f.read().strip() == boot:
                        SESSIONI[boot] = os.path.join(RADICE, d)
                        return SESSIONI[boot]
            except OSError:
                pass
        d = os.path.join(RADICE, time.strftime("%Y-%m-%d-%H%M%S"))
        n = 1
        while os.path.exists(d):
            n += 1
            d = os.path.join(RADICE, time.strftime("%Y-%m-%d-%H%M%S") + "-%d" % n)
        os.makedirs(d)
        with open(os.path.join(d, ".sessione"), "w") as f:
            f.write(boot + "\n")
        with open(os.path.join(d, "info.txt"), "w") as f:
            f.write("boot %s\nprimo contatto %s da %s\n" % (boot, time.strftime("%F %T"), peer))
        SESSIONI[boot] = d
        log("nuova sessione %s (boot %s, da %s)" % (d, boot, peer))
        return d


def leggi_riga(conn):
    buf = b""
    while len(buf) < 256:
        c = conn.recv(1)
        if not c:
            break
        if c == b"\n":
            return buf.decode("ascii", "replace")
        buf += c
    return None


def leggi_n(conn, n):
    dati = bytearray()
    while len(dati) < n:
        c = conn.recv(min(65536, n - len(dati)))
        if not c:
            return None
        dati += c
    return bytes(dati)


def pompa(a, b):
    try:
        while True:
            d = a.recv(65536)
            if not d:
                break
            b.sendall(d)
    except OSError:
        pass
    for s in (a, b):
        try:
            s.close()
        except OSError:
            pass


class Gestore(socketserver.BaseRequestHandler):
    def handle(self):
        conn = self.request
        peer = "%s:%d" % self.client_address
        conn.settimeout(15)
        try:
            riga = leggi_riga(conn)
        except OSError:
            return
        if not riga:
            return
        campi = riga.split()
        try:
            if campi[0] == "CHUWI-DIAG" and len(campi) == 6 and campi[1] == "1":
                self.diag(conn, peer, campi)
            elif campi[0] == "CHUWI-ADB" and len(campi) == 3 and campi[1] == "1":
                self.adb(conn, peer)
        except OSError:
            pass

    def diag(self, conn, peer, c):
        boot, nome = c[2], c[3]
        if not RE_BOOT.match(boot) or not RE_NOME.match(nome):
            return
        off, n = int(c[4]), int(c[5])
        if off < 0 or n < 0 or n > MAX_BLOCCO:
            return
        dati = leggi_n(conn, n) if n else b""
        if dati is None:
            return
        cart = cartella_sessione(boot, peer)
        percorso = os.path.join(cart, nome)
        with BLOCCO:
            dim = os.path.getsize(percorso) if os.path.exists(percorso) else 0
            if off > dim:
                conn.sendall(("RESEND %d\n" % dim).encode())
                return
            with open(percorso, "r+b" if dim else "wb") as f:
                f.seek(off)
                f.write(dati)
        conn.sendall(("OK %d\n" % (off + n)).encode())

    def adb(self, conn, peer):
        conn.settimeout(None)
        log("ponte adb: il tablet %s offre un collegamento" % peer)
        with PONTI_LOCK:
            for vecchio in PONTI:
                try:
                    vecchio.close()
                except OSError:
                    pass
            PONTI[:] = [conn]
        # il socket resta aperto finche' lo usa il ponte (o lo sostituisce uno piu' recente)
        try:
            conn.setblocking(True)
            while conn.fileno() != -1:
                time.sleep(0.5)
        except OSError:
            pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


class GestoreAdb(socketserver.BaseRequestHandler):
    def handle(self):
        with PONTI_LOCK:
            tablet = PONTI.pop() if PONTI else None
        if tablet is None:
            log("ponte adb: richiesta senza tablet in attesa")
            return
        log("ponte adb: collegamento unito")
        t = threading.Thread(target=pompa, args=(tablet, self.request), daemon=True)
        t.start()
        pompa(self.request, tablet)
        t.join(5)


def main():
    global RADICE
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--porta", type=int, default=8765)
    p.add_argument("--porta-adb", type=int, default=5586)
    p.add_argument("--cartella", required=True)
    a = p.parse_args()
    RADICE = a.cartella
    os.makedirs(RADICE, exist_ok=True)
    srv = Server(("0.0.0.0", a.porta), Gestore)
    adb = Server(("127.0.0.1", a.porta_adb), GestoreAdb)
    threading.Thread(target=adb.serve_forever, daemon=True).start()
    log("in ascolto sulla porta %d (ponte adb su 127.0.0.1:%d), registri in %s" % (a.porta, a.porta_adb, RADICE))
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    sys.exit(main())
