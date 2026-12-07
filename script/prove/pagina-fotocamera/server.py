#!/usr/bin/env python3
# Piccolo server http della pagina di prova delle fotocamere (binario 5-E, pagina-fotocamera.sh).
# uso: server.py <cartella di uscita> <porta> [--indirizzo A]
# Serve pagina.html (e i file accanto a questo script) e riceve:
#   POST /salva?nome=<file>   salva il corpo (foto, video, riepilogo.json) in <cartella di uscita>/<file> (solo nomi semplici)
#   POST /log                 aggiunge il corpo a <cartella di uscita>/pagina.log
#   GET  /ping                200 "ok" (la pagina lo usa per sapere se c'e' il server)
# Come server.py della prova del microfono, ma con il limite di dimensione dei file e senza rumore sulla console del browser
# (favicon, ping). Solo libreria standard; scrive l'indirizzo in ascolto su <cartella di uscita>/server.pronto.
import http.server
import os
import re
import sys
import urllib.parse

QUI = os.path.dirname(os.path.abspath(__file__))
USCITA = os.path.abspath(sys.argv[1])
PORTA = int(sys.argv[2])
INDIRIZZO = "127.0.0.1"
if len(sys.argv) > 4 and sys.argv[3] == "--indirizzo":
    INDIRIZZO = sys.argv[4]
MAX_CORPO = 300 * 1024 * 1024  # un video di 10 s e' di pochi MB: oltre 300 MB e' un errore
os.makedirs(USCITA, exist_ok=True)


class Gestore(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=QUI, **k)

    def log_message(self, fmt, *args):  # niente rumore sul terminale
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")  # la pagina si modifica spesso: mai quella vecchia
        super().end_headers()

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Private-Network", "true")

    def _risposta(self, codice, corpo=b""):
        self.send_response(codice)
        self._cors()
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        if corpo:
            self.wfile.write(corpo)

    def do_OPTIONS(self):
        self._risposta(204)

    def do_GET(self):
        percorso = urllib.parse.urlparse(self.path).path
        if percorso == "/ping":
            self._risposta(200, b"ok")
        elif percorso == "/favicon.ico":
            self._risposta(204)
        else:
            super().do_GET()

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > MAX_CORPO:
            self._risposta(413)
            return
        corpo = self.rfile.read(n)
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == "/salva":
            nome = (q.get("nome") or [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9._-]+", nome) or nome.startswith("."):
                self._risposta(400)
                return
            with open(os.path.join(USCITA, nome), "wb") as f:
                f.write(corpo)
        elif u.path == "/log":
            with open(os.path.join(USCITA, "pagina.log"), "ab") as f:
                f.write(corpo)
        else:
            self._risposta(404)
            return
        self._risposta(200)


srv = http.server.ThreadingHTTPServer((INDIRIZZO, PORTA), Gestore)
with open(os.path.join(USCITA, "server.pronto"), "w") as f:
    f.write("%s:%d\n" % (INDIRIZZO, PORTA))
srv.serve_forever()
