#!/usr/bin/env python3
"""Riepilogo della pagina di prova delle fotocamere (binario 5-E): legge riepilogo.json scritto dalla pagina e controlla
che foto e video siano davvero arrivati nella cartella, con la dimensione dichiarata; se c'e' ffprobe guarda anche che le
foto siano immagini della risoluzione dichiarata e che i video abbiano flusso video (e audio, se la pagina lo dichiara).
Uso: riepilogo.py <cartella dei dati>
Stampa il riepilogo e termina con "VERDETTO: SI" oppure "VERDETTO: NO (motivi)" (codice d'uscita 0 / 1). Da lanciare con python3 -I."""
import json
import os
import shutil
import subprocess
import sys


def ffprobe(percorso):
    """Elenco dei flussi (tipo, codec, larghezza, altezza) o None se ffprobe non c'e' o non legge il file."""
    exe = shutil.which("ffprobe")
    if not exe:
        return None
    try:
        out = subprocess.run([exe, "-v", "error", "-show_entries", "stream=codec_type,codec_name,width,height", "-of", "json", percorso],
                             capture_output=True, text=True, timeout=60)
        return json.loads(out.stdout).get("streams", []) if out.returncode == 0 else None
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def main():
    if len(sys.argv) != 2:
        print("uso: riepilogo.py <cartella dei dati>")
        return 2
    cart = sys.argv[1]
    percorso = os.path.join(cart, "riepilogo.json")
    if not os.path.isfile(percorso):
        print("VERDETTO: NO (la pagina non ha inviato riepilogo.json)")
        return 1
    try:
        r = json.load(open(percorso, encoding="utf-8"))
    except ValueError as e:
        print("VERDETTO: NO (riepilogo.json illeggibile: %s)" % e)
        return 1
    motivi = []
    ha_ffprobe = shutil.which("ffprobe") is not None
    print("Pagina: esito %s; browser: %s" % (r.get("esito"), r.get("browser")))
    print("Microfoni elencati: %s; contesto sicuro: %s" % (r.get("microfoni_elencati"), r.get("contesto_sicuro")))
    if not ha_ffprobe:
        print("NOTA: ffprobe non trovato sul server: controllo dei file limitato a esistenza e dimensione")
    for c in r.get("fotocamere", []):
        if c.get("scollegata"):
            print("Fotocamera %s (%s): scollegata durante la prova, non contata" % (c.get("indice"), c.get("etichetta")))
            continue
        nome = "fotocamera %s (%s)" % (c.get("indice"), c.get("etichetta") or "senza nome")
        print("%s" % nome.capitalize())
        cap = c.get("capacita")
        if cap:
            print("  capacita': larghezza %s, altezza %s, fps %s" % (cap.get("width"), cap.get("height"), cap.get("frameRate")))
        for a in c.get("anteprime", []):
            print("  anteprima: chiesta %s, ottenuta %s, %s fotogrammi/s (dichiarati %s), scartati %s" %
                  (a.get("richiesta"), a.get("ottenuta"), a.get("fps"), a.get("fps_dichiarati"), a.get("scartati")))
        valide = 0
        for f in c.get("foto", []):
            p = os.path.join(cart, f["nome"])
            dim = os.path.getsize(p) if os.path.isfile(p) else -1
            ok = f.get("valida") and dim == f.get("byte")
            if ok and ha_ffprobe:
                fl = ffprobe(p)
                if not fl or fl[0].get("width") != f.get("larghezza") or fl[0].get("height") != f.get("altezza"):
                    ok = False
            print("  foto %s: %s byte, luminanza %s, %s" % (f["nome"], dim, f.get("luminanza"), "ok" if ok else "NON VALIDA"))
            valide += 1 if ok else 0
        if valide == 0:
            motivi.append("%s: nessuna foto valida arrivata al server" % nome)
        v = c.get("video")
        ok = False
        if v:
            p = os.path.join(cart, v["nome"])
            dim = os.path.getsize(p) if os.path.isfile(p) else -1
            ok = bool(v.get("valido")) and dim == v.get("byte")
            extra = ""
            if ok and ha_ffprobe:
                fl = ffprobe(p)
                tipi = [s.get("codec_type") for s in fl] if fl else []
                if "video" not in tipi:
                    ok = False
                    extra = " (ffprobe: nessun flusso video)"
                elif v.get("audio") and "audio" not in tipi:
                    ok = False
                    extra = " (ffprobe: manca il flusso audio dichiarato)"
                else:
                    extra = " (ffprobe: %s)" % ",".join("%s/%s" % (s.get("codec_type"), s.get("codec_name")) for s in fl)
            mic = v.get("microfono") or {}
            print("  video %s: %s byte, %s s, audio %s, picco microfono %s dB, leggibile %s: %s%s" %
                  (v["nome"], dim, v.get("durata_s"), "si" if v.get("audio") else "no", mic.get("picco_db"), v.get("leggibile"), "ok" if ok else "NON VALIDO", extra))
        else:
            print("  video: nessuno")
        if not ok:
            motivi.append("%s: nessuna registrazione valida arrivata al server" % nome)
    ch = r.get("chiamata")
    if ch:
        print("Videochiamata: %s; camera %s, %s (chiesta %s), %s s su %s chiesti, connessa %s, codec %s, audio inviato %s" %
              (ch.get("esito"), ch.get("fotocamera"), ch.get("risoluzione_ottenuta"), ch.get("risoluzione_chiesta"), ch.get("durata_s"),
               ch.get("richiesti_s"), ch.get("connessa"), ch.get("codec"), ch.get("audio_inviato")))
        for i, riga in enumerate(ch.get("righe_10s", []), 1):
            print("  [%d] %s s: ricevuti %s fps (inviati %s, fotocamera %s), %s kbit/s, scartati %s, persi %s pacchetti, jitter max %s ms" %
                  (i, riga.get("secondi"), riga.get("fps_ricevuti"), riga.get("fps_inviati"), riga.get("fps_fotocamera"), riga.get("kbps"),
                   riga.get("fotogrammi_scartati"), riga.get("pacchetti_persi"), riga.get("jitter_max_ms")))
        t = ch.get("riassunto")
        if t:
            print("  MEDIA: ricevuti %s fps (inviati %s, fotocamera %s, rapporto %s), %s kbit/s, scartati %s (%s), pacchetti persi %s (%s), jitter max %s ms, "
                  "interruzioni %s (pausa piu' lunga %s s), audio %s" %
                  (t.get("fps_ricevuti"), t.get("fps_inviati"), t.get("fps_fotocamera"), t.get("rapporto"), t.get("kbps"), t.get("fotogrammi_scartati"),
                   t.get("scartati_quota"), t.get("pacchetti_persi"), t.get("pacchetti_persi_quota"), t.get("jitter_max_ms"), t.get("interruzioni"),
                   t.get("pausa_piu_lunga_s"), json.dumps(t.get("audio"))))
        for a in ch.get("avvisi", []):
            print("  AVVISO: %s" % a)
        if ch.get("esito") != "SI":
            motivi.append("videochiamata: %s" % ("; ".join(ch.get("motivi", [])) or "non riuscita"))
    else:
        motivi.append("videochiamata non eseguita")
    for a in r.get("avvisi", []):
        print("AVVISO: %s" % a)
    for e in r.get("errori", []):
        print("ERRORE (diagnosi): %s" % e)
    for p in r.get("problemi", []):
        motivi.append(p)
    if r.get("esito") != "SI":
        for m in r.get("motivi", []):
            motivi.append(m)
        if not r.get("motivi"):
            motivi.append("la pagina ha detto NO")
    visti = []
    for m in motivi:
        if m not in visti:
            visti.append(m)
    if visti:
        print("VERDETTO: NO (%s)" % "; ".join(visti))
        return 1
    print("VERDETTO: SI")
    return 0


sys.exit(main())
