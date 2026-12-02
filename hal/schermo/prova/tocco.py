#!/usr/bin/env python3
"""Prova del tocco in QEMU (usata da prova-schermo.sh): un tocco iniettato in un punto noto
dello schermo deve arrivare nel punto giusto dell'immagine, anche con lo schermo ruotato.

uso: tocco.py <adb> <seriale adb> <socket qmp> <socket monitor> <cartella di uscita> <etichetta>
             [--rotazione-attesa id|cw|ccw|qualunque]

Metodo, indipendente dalla teoria della rotazione:
 1. show_touches acceso: Android disegna un cerchio dove registra il tocco;
 2. schermata "logica" (adb screencap, come la vede Android) e schermata "fisica" (screendump
    del monitor di QEMU: il framebuffer del pannello, come lo vede l'utente) della stessa home;
 3. si confronta la schermata fisica con quella logica ruotata in tutti i modi possibili: la
    rotazione che combacia dice come l'immagine e' disposta sul pannello (id = nessuna;
    cw/ccw = il pannello e' ruotato di 90 gradi in senso orario/antiorario rispetto all'immagine);
 4. per ogni punto dell'immagine si calcola dove sta sul pannello, ci si inietta un tocco con il
    dispositivo virtio-multitouch (QMP, coordinate assolute del pannello, come farebbe un vero
    touchscreen) e si cerca nella schermata logica il cerchio di show_touches: deve stare nel
    punto dell'immagine scelto (tolleranza 4% dell'asse);
 5. due dita insieme: due cerchi, nei due punti scelti.
Salva le schermate in PNG in <cartella>/<etichetta>-*.png. Ultima riga: "TOCCO <etichetta>: SI/NO (...)".
"""
import json
import os
import socket
import struct
import subprocess
import sys
import time
import zlib

TOLLERANZA = 0.04
SOGLIA_DIFF = 60


def esegui(*cmd, **kw):
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=kw.get("timeout", 60))


class Prova:
    def __init__(self, adb, seriale, qmp, mon, uscita, etichetta):
        self.adb, self.seriale, self.qmp_path, self.mon_path = adb, seriale, qmp, mon
        self.uscita, self.etichetta = uscita, etichetta
        self.errori = []
        self.qmp = None
        self.dita = 0

    # ---- adb ----
    def sh(self, comando):
        return esegui(self.adb, "-s", self.seriale, "shell", comando).stdout.decode(errors="replace")

    def screencap(self):
        """Schermata logica: (larghezza, altezza, byte RGBA)."""
        dati = esegui(self.adb, "-s", self.seriale, "exec-out", "screencap", timeout=120).stdout
        w, h = struct.unpack("<II", dati[:8])
        intest = len(dati) - w * h * 4
        if intest not in (12, 16):
            raise RuntimeError("formato di screencap inatteso (%d byte per %dx%d)" % (len(dati), w, h))
        return w, h, dati[intest:]

    # ---- QEMU ----
    def monitor(self, comando):
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(10)
        s.connect(self.mon_path)
        time.sleep(0.3)
        s.recv(65536)
        s.sendall((comando + "\n").encode())
        time.sleep(1.0)
        try:
            s.recv(65536)
        except socket.timeout:
            pass
        s.close()

    def screendump(self):
        """Schermata fisica (framebuffer del pannello): (larghezza, altezza, byte RGB)."""
        f = os.path.join(self.uscita, self.etichetta + "-fisica.ppm")
        if os.path.exists(f):
            os.remove(f)
        self.monitor("screendump " + f)
        for _ in range(20):
            if os.path.exists(f) and os.path.getsize(f) > 100:
                break
            time.sleep(0.5)
        with open(f, "rb") as fh:
            dati = fh.read()
        # PPM P6: "P6\n<w> <h>\n255\n" + RGB
        parti = dati.split(b"\n", 3)
        w, h = (int(x) for x in parti[1].split())
        return w, h, parti[3]

    def qmp_apri(self):
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(10)
        s.connect(self.qmp_path)
        s.recv(65536)
        s.sendall(b'{"execute":"qmp_capabilities"}\n')
        s.recv(65536)
        self.qmp = s

    def qmp_eventi(self, eventi):
        self.qmp.sendall(json.dumps({"execute": "input-send-event", "arguments": {"events": eventi}}).encode() + b"\n")
        risposta = self.qmp.recv(65536).decode()
        if '"error"' in risposta:
            raise RuntimeError("QMP: " + risposta)

    @staticmethod
    def _dato(slot, tid, asse, valore):
        return {"type": "mtt", "data": {"type": "data", "slot": slot, "tracking-id": tid, "axis": asse, "value": valore}}

    @staticmethod
    def _ctl(tipo, slot, tid):
        return {"type": "mtt", "data": {"type": tipo, "slot": slot, "tracking-id": tid, "axis": "x", "value": 0}}

    @staticmethod
    def _tasto(giu):
        # BTN_TOUCH: senza, Android considera il dito "in hovering" e non lo recapita come tocco
        return {"type": "btn", "data": {"down": giu, "button": "touch"}}

    def dito_giu(self, slot, vx, vy):
        ev = [self._ctl("begin", slot, slot), self._dato(slot, slot, "x", vx), self._dato(slot, slot, "y", vy)]
        if self.dita == 0:
            ev.append(self._tasto(True))
        self.dita += 1
        self.qmp_eventi(ev)

    def dito_su(self, slot):
        # con "end" QEMU passa al kernel il valore di tracking-id cosi' com'e': -1 libera davvero lo slot
        ev = [self._ctl("end", slot, -1)]
        self.dita -= 1
        if self.dita == 0:
            ev.append(self._tasto(False))
        self.qmp_eventi(ev)

    # ---- immagini ----
    @staticmethod
    def scrivi_png(percorso, w, h, dati, canali):
        riga = w * canali
        grezzo = b"".join(b"\x00" + dati[y * riga:(y + 1) * riga] for y in range(h))

        def blocco(tipo, d):
            c = struct.pack(">I", len(d)) + tipo + d
            return c + struct.pack(">I", zlib.crc32(tipo + d) & 0xFFFFFFFF)

        tipo_colore = 6 if canali == 4 else 2
        with open(percorso, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + blocco(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, tipo_colore, 0, 0, 0)) +
                    blocco(b"IDAT", zlib.compress(grezzo, 6)) + blocco(b"IEND", b""))

    @staticmethod
    def pixel_l(L, x, y):
        w, h, d = L
        i = (y * w + x) * 4
        return d[i], d[i + 1], d[i + 2]

    @staticmethod
    def pixel_f(P, x, y):
        w, h, d = P
        i = (y * w + x) * 3
        return d[i], d[i + 1], d[i + 2]

    @staticmethod
    def da_logico_a_fisico(rot, W, H, lx, ly):
        """Punto (lx, ly) dell'immagine logica W x H -> punto del pannello."""
        if rot == "id":
            return lx, ly
        if rot == "cw":  # il pannello e' H x W: l'angolo in alto a sinistra dell'immagine va in alto a destra
            return H - 1 - ly, lx
        if rot == "ccw":
            return ly, W - 1 - lx
        if rot == "180":
            return W - 1 - lx, H - 1 - ly
        raise ValueError(rot)

    def trova_rotazione(self, L, P):
        W, H = L[0], L[1]
        candidati = ["id", "180"] if (P[0], P[1]) == (W, H) else ["cw", "ccw"] if (P[0], P[1]) == (H, W) else []
        if not candidati:
            raise RuntimeError("dimensioni incompatibili: logica %dx%d, fisica %dx%d" % (W, H, P[0], P[1]))
        punti = [(int(W * (i + 0.5) / 23), int(H * (j + 0.5) / 17)) for i in range(23) for j in range(17)]
        migliore, errore_migliore = None, None
        for rot in candidati:
            tot = 0
            for lx, ly in punti:
                px, py = self.da_logico_a_fisico(rot, W, H, lx, ly)
                a, b = self.pixel_l(L, lx, ly), self.pixel_f(P, px, py)
                tot += sum(abs(a[k] - b[k]) for k in range(3))
            tot /= len(punti)
            print("  disposizione sul pannello '%s': errore medio %.1f" % (rot, tot))
            if errore_migliore is None or tot < errore_migliore:
                migliore, errore_migliore = rot, tot
        return migliore

    def cerchi(self, L0, L1, L2, atteso):
        """Centri dei cerchi di show_touches. L0 = prima del tocco, L1 = dito appoggiato, L2 = dito sollevato.
        Un pixel appartiene al cerchio se cambia fra L0 e L1 ma e' tornato com'era in L2: i cambiamenti che
        restano (orologio, animazioni dell'interfaccia) non contano. Per ogni punto atteso: il centroide dei
        pixel del cerchio nella zona intorno (finestra di +-24% dell'asse corto)."""
        W, H, d0 = L0
        d1, d2 = L1[2], L2[2]
        r = int(0.24 * min(W, H))
        centri = []
        def cerca(x0, x1, y0, y1):
            sx = sy = n = 0
            for y in range(max(0, y0), min(H, y1), 2):
                base = y * W * 4
                for x in range(max(0, x0), min(W, x1), 2):
                    i = base + x * 4
                    if abs(d1[i] - d0[i]) + abs(d1[i + 1] - d0[i + 1]) + abs(d1[i + 2] - d0[i + 2]) > SOGLIA_DIFF and \
                            abs(d2[i] - d0[i]) + abs(d2[i + 1] - d0[i + 1]) + abs(d2[i + 2] - d0[i + 2]) <= SOGLIA_DIFF:
                        sx += x
                        sy += y
                        n += 1
            return (sx / n, sy / n, n) if n >= 10 else None

        for ex, ey in atteso:
            c = cerca(ex - r, ex + r, ey - r, ey + r)
            if c is None:  # niente vicino: si cerca altrove, solo per dire dove e' finito il tocco
                c = cerca(0, W, 0, H)
            centri.append(c)
        return centri

    def verifica(self, nome, centro, atteso, W, H):
        if centro is None:
            self.errori.append("%s: nessun cerchio di show_touches vicino a %s" % (nome, atteso))
            print("  NO  %s: nessun tocco registrato vicino a %s" % (nome, atteso))
            return
        ex = abs(centro[0] - atteso[0]) / W
        ey = abs(centro[1] - atteso[1]) / H
        ok = ex <= TOLLERANZA and ey <= TOLLERANZA
        print("  %s  %s: atteso (%d,%d) trovato (%d,%d) errore %.1f%% %.1f%%" % (
            "ok" if ok else "NO", nome, atteso[0], atteso[1], centro[0], centro[1], ex * 100, ey * 100))
        if not ok:
            self.errori.append("%s: atteso %s trovato (%d,%d)" % (nome, atteso, centro[0], centro[1]))

    def corri(self, rotazione_attesa):
        self.qmp_apri()
        self.sh("settings put system show_touches 1; input keyevent 3")
        time.sleep(3)
        L = self.screencap()
        P = self.screendump()
        W, H = L[0], L[1]
        print("  schermata logica %dx%d, fisica %dx%d" % (W, H, P[0], P[1]))
        self.scrivi_png(os.path.join(self.uscita, self.etichetta + "-logica.png"), W, H, L[2], 4)
        self.scrivi_png(os.path.join(self.uscita, self.etichetta + "-fisica.png"), P[0], P[1], P[2], 3)
        rot = self.trova_rotazione(L, P)
        print("  disposizione dell'immagine sul pannello: %s" % rot)
        if rotazione_attesa not in (None, "qualunque") and rot != rotazione_attesa:
            self.errori.append("disposizione %s, attesa %s" % (rot, rotazione_attesa))
        PW, PH = P[0], P[1]

        def valori(lx, ly):
            px, py = self.da_logico_a_fisico(rot, W, H, lx, ly)
            return round(px / (PW - 1) * 32767), round(py / (PH - 1) * 32767)

        # cinque punti: quattro angoli (a distanza dai bordi, per non attivare i gesti di sistema) e centro
        punti = [("alto-sinistra", 0.15, 0.2), ("alto-destra", 0.85, 0.2), ("basso-sinistra", 0.15, 0.65),
                 ("basso-destra", 0.85, 0.65), ("centro", 0.5, 0.5)]
        for nome, fx, fy in punti:
            lx, ly = int(W * fx), int(H * fy)
            base = self.screencap()
            vx, vy = valori(lx, ly)
            self.dito_giu(0, vx, vy)
            time.sleep(1.0)
            toccata = self.screencap()
            if nome == "centro":
                self.scrivi_png(os.path.join(self.uscita, self.etichetta + "-tocco-centro.png"), W, H, toccata[2], 4)
            self.dito_su(0)
            time.sleep(0.8)
            rilasciata = self.screencap()
            self.sh("input keyevent 3")
            time.sleep(1.0)
            self.verifica(nome, self.cerchi(base, toccata, rilasciata, [(lx, ly)])[0], (lx, ly), W, H)

        # due dita insieme
        a, b = (int(W * 0.3), int(H * 0.5)), (int(W * 0.7), int(H * 0.5))
        base = self.screencap()
        self.dito_giu(0, *valori(*a))
        self.dito_giu(1, *valori(*b))
        time.sleep(1.0)
        toccata = self.screencap()
        self.scrivi_png(os.path.join(self.uscita, self.etichetta + "-due-dita.png"), W, H, toccata[2], 4)
        self.dito_su(0)
        self.dito_su(1)
        time.sleep(0.8)
        rilasciata = self.screencap()
        self.sh("input keyevent 3")
        c = self.cerchi(base, toccata, rilasciata, [a, b])
        self.verifica("due dita, primo", c[0], a, W, H)
        self.verifica("due dita, secondo", c[1], b, W, H)
        self.sh("settings put system show_touches 0")
        return rot


def main():
    args = sys.argv[1:]
    attesa = None
    if "--rotazione-attesa" in args:
        i = args.index("--rotazione-attesa")
        attesa = args[i + 1]
        del args[i:i + 2]
    if len(args) != 6:
        sys.exit(__doc__)
    adb, seriale, qmp, mon, uscita, etichetta = args
    os.makedirs(uscita, exist_ok=True)
    p = Prova(adb, seriale, qmp, mon, uscita, etichetta)
    try:
        p.corri(attesa)
    except Exception as e:  # noqa: BLE001 - qualunque errore e' un "no" con il motivo
        p.errori.append("eccezione: %r" % (e,))
    if p.errori:
        print("TOCCO %s: NO (%s)" % (etichetta, "; ".join(p.errori)))
        sys.exit(1)
    print("TOCCO %s: SI" % etichetta)


if __name__ == "__main__":
    main()
