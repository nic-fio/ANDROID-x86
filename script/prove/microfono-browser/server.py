#!/usr/bin/env python3
# Piccolo server http della prova del microfono nel browser (binario M5, prova-microfono-browser.sh).
# uso: server.py <cartella di uscita> <porta> [--indirizzo A]
# Serve pagina.html (e i file accanto a questo script) e riceve:
#   POST /salva?nome=<file>   salva il corpo in <cartella di uscita>/<file> (solo nomi semplici)
#   POST /log                 aggiunge il corpo a <cartella di uscita>/pagina.log
#   GET  /serie-finita        200 se nel log c'e' "FINE SERIE", altrimenti 204 (per chi aspetta)
# Con CORS aperto, cosi' la pagina puo' rimandare i file anche da un'altra origine (prove a mano sul tablet).
# Solo libreria standard; scrive l'indirizzo in ascolto su <cartella di uscita>/server.pronto.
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
os.makedirs(USCITA, exist_ok=True)


class Gestore(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=QUI, **k)

    def log_message(self, fmt, *args):  # niente rumore sul terminale
        pass

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Private-Network", "true")

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/serie-finita"):
            try:
                finita = "FINE SERIE" in open(os.path.join(USCITA, "pagina.log"), errors="replace").read()
            except OSError:
                finita = False
            self.send_response(200 if finita else 204)
            self._cors()
            self.end_headers()
            return
        super().do_GET()

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        corpo = self.rfile.read(n)
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == "/salva":
            nome = (q.get("nome") or [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9._-]+", nome) or nome.startswith("."):
                self.send_response(400)
                self._cors()
                self.end_headers()
                return
            with open(os.path.join(USCITA, nome), "wb") as f:
                f.write(corpo)
        elif u.path == "/log":
            with open(os.path.join(USCITA, "pagina.log"), "ab") as f:
                f.write(corpo)
        else:
            self.send_response(404)
            self._cors()
            self.end_headers()
            return
        self.send_response(200)
        self._cors()
        self.end_headers()


srv = http.server.ThreadingHTTPServer((INDIRIZZO, PORTA), Gestore)
open(os.path.join(USCITA, "server.pronto"), "w").write("%s:%d\n" % (INDIRIZZO, PORTA))
srv.serve_forever()
