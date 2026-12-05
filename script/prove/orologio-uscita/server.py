#!/usr/bin/env python3
# Piccolo server http di orologio-uscita-qemu.sh (binario M10).
# uso: server.py <cartella di uscita> <porta>
# Serve pagina.html (dalla cartella di questo script) e riceve GET /r?<testo>: lo aggiunge, con l'ora del server
# (secondi con decimali, come "date +%s.%N"), a <cartella di uscita>/pagina.log. Solo libreria standard, solo 127.0.0.1.
import http.server
import os
import sys
import time
import urllib.parse

QUI = os.path.dirname(os.path.abspath(__file__))
USCITA = os.path.abspath(sys.argv[1])
PORTA = int(sys.argv[2])
os.makedirs(USCITA, exist_ok=True)


class Gestore(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=QUI, **k)

    def log_message(self, fmt, *args):  # niente rumore sul terminale
        pass

    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        if u.path == "/r":
            testo = urllib.parse.unquote(u.query).replace("\n", " ")
            with open(os.path.join(USCITA, "pagina.log"), "a") as f:
                f.write("%.3f %s\n" % (time.time(), testo))
            self.send_response(200)
            self.end_headers()
            return
        if u.path in ("/", "/pagina.html"):
            self.path = "/pagina.html"
            return super().do_GET()
        self.send_response(404)
        self.end_headers()


http.server.ThreadingHTTPServer(("127.0.0.1", PORTA), Gestore).serve_forever()
