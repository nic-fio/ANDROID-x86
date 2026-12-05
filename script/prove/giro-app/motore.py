#!/usr/bin/env python3
"""Motore del giro delle app di base (binario 4-C, gate 4.3). Lo lancia script/prove/giro-app.sh: parla con la VM
QEMU gia' accesa via adb (porta in rete), scrive tabelle TSV e schermate nella cartella dei risultati.

Sottocomandi (ognuno scrive <out>/<nome>.tsv; righe: etichetta, esito, dettaglio, schermata):
  app          apre una per una le app con icona nel launcher
  attivita     avvia tutte le attivita' esportate di com.android.settings (elenco da aapt2 sul suo APK)
  azioni       avvia le azioni standard android.settings.* (elenco in azioni-standard.txt)
  menu         percorre il menu reale di Impostazioni con uiautomator (livelli 1 e 2)
  apk          installa un APK di prova dal file manager (DocumentsUI -> PackageInstaller) e lo avvia
  riepilogo    legge i TSV e scrive RIEPILOGO.txt; stampa l'esito sull'ultima riga

Esiti possibili (colonna 2):
  OK        l'attivita' e' arrivata in primo piano, nessun crash/ANR
  CHIUSA    si e' avviata e chiusa da sola senza errori (non e' un errore: tipica di intent che servono a
            un risultato o che richiedono dati che non abbiamo)
  PERMESSO  rifiutata per permesso (SecurityException): non e' raggiungibile da una voce di menu
  INESISTENTE  componente o azione non risolvibile (disabilitata, tolta o senza app che la gestisca)
  CRASH / ANR  errore dell'app
  NON-APRE  (menu) il tocco non ha cambiato nulla
  VICOLO-CIECO  (menu) il tocco porta a un messaggio d'errore o a una pagina vuota
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ATTESA = 3.0  # secondi di attesa dopo l'avvio di un'attivita' prima di guardare lo stato


class Errore(Exception):
    pass


class Dev:
    def __init__(self, adb, seriale, out):
        self.adb_bin = adb
        self.seriale = seriale
        self.out = out
        os.makedirs(os.path.join(out, "schermate"), exist_ok=True)
        os.makedirs(os.path.join(out, "log-anomalie"), exist_ok=True)
        self.w, self.h = 1280, 800
        self._schermo()

    def adb(self, *a, timeout=90, binario=False):
        for tentativo in range(3):
            try:
                r = subprocess.run([self.adb_bin, "-s", self.seriale, *a], capture_output=True, timeout=timeout)
                if r.returncode != 0 and b"device" in r.stderr and b"not found" in r.stderr:
                    raise Errore("la VM non risponde (adb: %s)" % r.stderr.decode(errors="replace").strip())
                return r.stdout if binario else r.stdout.decode(errors="replace").replace("\r", "")
            except subprocess.TimeoutExpired:
                if tentativo == 2:
                    raise Errore("adb non risponde (timeout %ss): %s" % (timeout, " ".join(a)))
        return ""

    def sh(self, cmd, timeout=90):
        return self.adb("shell", cmd, timeout=timeout)

    def _schermo(self):
        m = re.search(r"(\d+)x(\d+)", self.sh("wm size").split("Physical size:")[-1])
        if m:
            self.w, self.h = int(m.group(1)), int(m.group(2))

    # ---- stato
    def top(self):
        o = self.sh("dumpsys activity activities")
        m = re.search(r"topResumedActivity=ActivityRecord\{[^ ]* [^ ]* ([^ ]*) ", o)
        return m.group(1) if m else ""

    def top_id(self):
        """Identita' dell'istanza in primo piano (indirizzo del record e compito): cambia a ogni nuova attivita',
        anche se il nome e' lo stesso (SubSettings)."""
        o = self.sh("dumpsys activity activities")
        m = re.search(r"topResumedActivity=ActivityRecord\{([^ ]*) [^ ]* ([^ ]*) t(\d+)", o)
        return "%s/%s/%s" % (m.group(1), m.group(2), m.group(3)) if m else ""

    def logcat_pulisci(self):
        self.sh("logcat -b all -c")

    def errori_log(self):
        """Righe di crash/ANR dal logcat dall'ultima pulizia: lista di stringhe brevi (vuota = nessun errore)."""
        o = self.sh("logcat -d -b all -v brief", timeout=120)
        trovati = []
        lines = o.split("\n")
        for i, l in enumerate(lines):
            if "FATAL EXCEPTION" in l:
                proc = ""
                for k in lines[i + 1:i + 4]:
                    m = re.search(r"Process: ([^,\s]+)", k)
                    if m:
                        proc = m.group(1)
                eccez = ""
                for k in lines[i + 1:i + 12]:
                    m = re.search(r"AndroidRuntime\): ([A-Za-z0-9_.$]+(?:Exception|Error)[^\n]*)", k)
                    if m:
                        eccez = m.group(1)[:140]
                        break
                trovati.append("CRASH %s %s" % (proc, eccez))
            elif re.search(r"ActivityManager.*ANR in ", l) or re.search(r"am_anr", l):
                trovati.append("ANR " + l.strip()[:140])
            elif re.search(r"F/libc.*Fatal signal|DEBUG.*Fatal signal", l) or "Fatal signal" in l:
                trovati.append("CRASH-NATIVO " + l.strip()[:140])
        return trovati, o

    def salva_log_anomalia(self, nome, testo):
        p = os.path.join(self.out, "log-anomalie", re.sub(r"[^A-Za-z0-9_.-]", "_", nome)[:120] + ".txt")
        with open(p, "w") as f:
            f.write(testo[-60000:])
        return p

    def schermata(self, nome):
        p = os.path.join(self.out, "schermate", re.sub(r"[^A-Za-z0-9_.-]", "_", nome)[:100] + ".png")
        d = self.adb("exec-out", "screencap", "-p", timeout=60, binario=True)
        if d[:4] == b"\x89PNG":
            with open(p, "wb") as f:
                f.write(d)
            return os.path.relpath(p, self.out)
        return ""

    # ---- ingresso
    def tasto(self, k):
        self.sh("input keyevent " + k)

    def tocco(self, x, y):
        self.sh("input tap %d %d" % (x, y))

    def scorri_su(self):
        # swipe lento (nessun "lancio"): la lista si ferma dove si lascia il dito e le posizioni lette restano valide
        self.sh("input swipe %d %d %d %d 1300" % (self.w // 2, int(self.h * 0.72), self.w // 2, int(self.h * 0.25)))
        time.sleep(0.7)

    def scorri_giu(self):
        self.sh("input swipe %d %d %d %d 900" % (self.w // 2, int(self.h * 0.25), self.w // 2, int(self.h * 0.78)))
        time.sleep(0.4)

    def ui(self):
        """Gerarchia uiautomator come albero di dict; lista vuota se non si riesce a leggerla."""
        for _ in range(4):
            o = self.sh("uiautomator dump /sdcard/giro-ui.xml >/dev/null 2>&1; cat /sdcard/giro-ui.xml", timeout=90)
            i = o.find("<?xml")
            if i < 0:
                time.sleep(1.0)
                continue
            try:
                radice = ET.fromstring(o[i:])
            except ET.ParseError:
                time.sleep(1.0)
                continue
            return [nodo(e) for e in radice]
        return []

    def riparti(self):
        """Riporta il sistema alla schermata iniziale e chiude eventuali finestre di errore."""
        self.tasto("KEYCODE_BACK")
        self.tasto("KEYCODE_HOME")
        time.sleep(0.8)


def nodo(e):
    a = e.attrib
    m = re.match(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", a.get("bounds", ""))
    b = tuple(int(x) for x in m.groups()) if m else (0, 0, 0, 0)
    return {
        "pkg": a.get("package", ""), "cls": a.get("class", ""), "rid": a.get("resource-id", ""),
        "testo": a.get("text", ""), "desc": a.get("content-desc", ""),
        "clic": a.get("clickable") == "true", "check": a.get("checkable") == "true",
        "abil": a.get("enabled") != "false", "scorr": a.get("scrollable") == "true", "b": b,
        "figli": [nodo(c) for c in e],
    }


def percorri(nodi):
    for n in nodi:
        yield n
        yield from percorri(n["figli"])


def testi(nodi):
    return [n["testo"] for n in percorri(nodi) if n["testo"]]


def firma(nodi):
    return hashlib.md5("|".join(testi(nodi)).encode()).hexdigest()[:10]


def tsv(path, riga):
    with open(path, "a", encoding="utf-8") as f:
        f.write("\t".join(str(x).replace("\t", " ").replace("\n", " ") for x in riga) + "\n")


# ---------------------------------------------------------------------------------------------- avvio e classifica
RE_ERR_AM = re.compile(r"(Error:|Exception|unable to resolve|does not exist|Permission Denial)")


def avvia_e_classifica(dev, etichetta, args_am, pacchetto_atteso=None, schermata=False, attesa=ATTESA):
    """Avvia con "am start" e classifica. Ritorna (esito, dettaglio, schermata)."""
    dev.logcat_pulisci()
    o = dev.sh("am start -W " + args_am, timeout=120)
    time.sleep(attesa)
    errori, log = dev.errori_log()
    cima = dev.top()
    foto = dev.schermata(etichetta) if schermata else ""
    if errori:
        dev.salva_log_anomalia(etichetta, log)
        esito = "ANR" if errori[0].startswith("ANR") else "CRASH"
        dev.riparti()
        return esito, "; ".join(errori[:2]) + (" [cima: %s]" % cima), foto
    if "Permission Denial" in o or "SecurityException" in o:
        return "PERMESSO", re.sub(r"\s+", " ", o.strip())[-160:], foto
    if "does not exist" in o or "unable to resolve" in o or "Error type" in o or "Error:" in o:
        return "INESISTENTE", re.sub(r"\s+", " ", o.strip())[-160:], foto
    if "Exception" in o:
        return "CRASH", "am start: " + re.sub(r"\s+", " ", o.strip())[-160:], foto
    pk = cima.split("/")[0] if cima else ""
    home = pk in ("com.android.launcher3", "")
    if pacchetto_atteso and pk == pacchetto_atteso:
        esito, det = "OK", cima
    elif home:
        esito, det = "CHIUSA", "tornata alla schermata iniziale (cima: %s)" % (cima or "?")
    elif pacchetto_atteso:
        esito, det = "OK", "in primo piano: %s (al posto di %s)" % (cima, pacchetto_atteso)
    else:
        esito, det = "OK", cima
    dev.riparti()
    return esito, det, foto


# ---------------------------------------------------------------------------------------------- app
def cmd_app(dev, a):
    out = os.path.join(a.out, "app.tsv")
    o = dev.sh("cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER")
    comps = [l.strip() for l in o.split("\n") if re.match(r"^\s*[\w.]+/[\w.$]+\s*$", l)]
    if a.extra:
        comps += a.extra
    print("app con icona nel launcher: %d" % len(comps))
    for c in comps:
        pk = c.split("/")[0]
        esito, det, foto = avvia_e_classifica(dev, "app-" + c.replace("/", "_"), "-n " + c, pacchetto_atteso=pk,
                                              schermata=True, attesa=5)
        # una app con icona che si chiude subito da sola non "si apre": per le app e' un errore
        if esito == "CHIUSA":
            esito = "NON-APRE"
        print("  %-60s %s %s" % (c, esito, det))
        tsv(out, [c, esito, det, foto])
        dev.sh("am force-stop " + pk)


# ---------------------------------------------------------------------------------------------- attivita' di Settings
def cmd_attivita(dev, a):
    out = os.path.join(a.out, "attivita.tsv")
    righe = [l.rstrip("\n").split("\t") for l in open(a.elenco, encoding="utf-8") if l.strip()]
    pacch = a.pacchetto
    if a.extra:
        for e in a.extra:
            righe.append(["activity", e.split("/")[-1], "1", "1", "", "", "", ""])
    # solo le esportate e abilitate (le altre non sono raggiungibili da fuori); le disabilitate si registrano
    n = 0
    for r in righe:
        tipo, nome, esp, ena, perm = r[0], r[1], r[2], r[3], r[4]
        comp = "%s/%s" % (pacch if "/" not in nome else nome.split("/")[0], nome.split("/")[-1])
        if esp != "1":
            continue
        n += 1
        if ena != "1":
            tsv(out, [comp, "DISABILITATA", "enabled=false nel manifest (non raggiungibile)", ""])
            continue
        etic = "att-" + nome.split(".")[-1]
        esito, det, foto = avvia_e_classifica(dev, etic, "-n " + comp, pacchetto_atteso=pacch,
                                              schermata=False, attesa=2.0)
        if perm and esito == "PERMESSO":
            det = "richiede %s: %s" % (perm, det)
        print("  [%d] %-80s %s %s" % (n, comp, esito, det[:100]))
        tsv(out, [comp, esito, det, foto])
        if n % 25 == 0:
            dev.sh("am force-stop " + pacch)
    dev.sh("am force-stop " + pacch)


# ---------------------------------------------------------------------------------------------- azioni standard
# Dati e extra per le azioni che senza non avrebbero senso (formato: azione -> argomenti di "am start").
DATI = {
    "android.settings.APPLICATION_DETAILS_SETTINGS": "-d package:com.android.settings",
    "android.settings.MANAGE_APP_LONG_RUNNING_JOBS": "-d package:com.android.settings",
    "android.settings.APP_LOCALE_SETTINGS": "-d package:com.android.settings",
    "android.settings.MANAGE_APP_OVERLAY_PERMISSION": "-d package:com.android.settings",
    "android.settings.action.MANAGE_OVERLAY_PERMISSION": "-d package:com.android.settings",
    "android.settings.action.MANAGE_WRITE_SETTINGS": "-d package:com.android.settings",
    "android.settings.MANAGE_UNKNOWN_APP_SOURCES": "-d package:com.android.documentsui",
    "android.settings.REQUEST_SCHEDULE_EXACT_ALARM": "-d package:com.android.settings",
    "android.settings.MANAGE_APP_ALL_FILES_ACCESS_PERMISSION": "-d package:com.android.settings",
    "android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT": "-d package:com.android.settings",
    "android.settings.REQUEST_MANAGE_MEDIA": "-d package:com.android.settings",
    "android.settings.APP_OPEN_BY_DEFAULT_SETTINGS": "-d package:com.android.settings",
    "android.settings.MANAGE_DOMAIN_URLS": "-d package:com.android.settings",
    "android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS": "-d package:com.android.settings",
    "android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS": "-d package:com.android.settings",
    "android.settings.USAGE_ACCESS_SETTINGS": "-d package:com.android.settings",
    "android.settings.APP_NOTIFICATION_SETTINGS":
        "--es android.provider.extra.APP_PACKAGE com.android.settings --ei app_uid 1000",
    "android.settings.APP_NOTIFICATION_BUBBLE_SETTINGS":
        "--es android.provider.extra.APP_PACKAGE com.android.settings --ei app_uid 1000",
    "android.settings.NOTIFICATION_LISTENER_DETAIL_SETTINGS":
        "--es android.provider.extra.NOTIFICATION_LISTENER_COMPONENT_NAME com.android.settings/.Settings",
    "android.settings.NOTIFICATION_POLICY_ACCESS_DETAIL_SETTINGS": "-d package:com.android.settings",
    "android.settings.ACCESSIBILITY_DETAILS_SETTINGS": "-d package:com.android.settings",
    "android.settings.APP_PERMISSIONS_SETTINGS": "-d package:com.android.settings",
    "android.settings.WIFI_ADD_NETWORKS": "",
    "android.settings.INPUT_METHOD_SUBTYPE_SETTINGS": "--es input_method_id com.android.inputmethod.latin/.LatinIME",
}
# Azioni che cambiano lo stato del sistema (accendono la modalita' aereo, lanciano pagamenti...) o che per
# definizione non si aprono da sole: si saltano dichiarandolo.
SALTA = {
    "android.settings.VOICE_CONTROL_AIRPLANE_MODE": "comando vocale: cambia la modalita' aereo",
    "android.settings.VOICE_CONTROL_BATTERY_SAVER_MODE": "comando vocale: cambia il risparmio energetico",
    "android.settings.VOICE_CONTROL_DO_NOT_DISTURB_MODE": "comando vocale: cambia Non disturbare",
    "android.settings.SHOW_REMOTE_BUGREPORT_DIALOG": "dialogo riservato al proprietario del dispositivo",
}


def cmd_azioni(dev, a):
    out = os.path.join(a.out, "azioni.tsv")
    azioni = [l.strip() for l in open(a.elenco, encoding="utf-8") if l.strip() and not l.startswith("#")]
    if a.extra:
        azioni += a.extra
    n = 0
    for az in azioni:
        n += 1
        if az in SALTA:
            tsv(out, [az, "SALTATA", SALTA[az], ""])
            continue
        dati = DATI.get(az, "")
        etic = "azione-" + az.replace("android.settings.", "")
        esito, det, foto = avvia_e_classifica(dev, etic, "-a %s %s" % (az, dati), schermata=False, attesa=2.0)
        print("  [%d/%d] %-60s %s %s" % (n, len(azioni), az, esito, det[:90]))
        tsv(out, [az, esito, det, foto])
        if n % 25 == 0:
            dev.sh("am force-stop com.android.settings")
    dev.sh("am force-stop com.android.settings")


# ---------------------------------------------------------------------------------------------- menu di Impostazioni
SALTA_TITOLI = {"Search Settings", "Search settings", "Cerca nelle impostazioni"}
RE_ERRORE_UI = re.compile(r"(keeps stopping|isn.t responding|has stopped|Can.t open|No app found|Nessuna app|"
                          r"not available|Unfortunately|Something went wrong)", re.I)


def righe_pagina(nodi, dev):
    """Righe cliccabili di navigazione della pagina: lista di (titolo, sottotitolo, centro_x, centro_y).
    Si escludono righe con interruttori o caselle (si cambierebbe lo stato del sistema) e quelle sotto la barra di
    navigazione."""
    righe = []
    limite_y = dev.h - 70
    for n in percorri(nodi):
        if not n["clic"] or not n["abil"] or n["pkg"] != "com.android.settings":
            continue
        sotto = list(percorri(n["figli"]))
        if n["check"] or any(s["check"] or "Switch" in s["cls"] or "CheckBox" in s["cls"] or "switch_widget" in s["rid"]
                             or "checkbox" in s["rid"] for s in sotto):
            continue
        tit = next((s["testo"] for s in sotto if s["rid"].endswith("/title") and s["testo"]), "")
        if not tit:
            tit = next((s["testo"] for s in sotto if s["testo"]), "")
        if not tit or tit in SALTA_TITOLI:
            continue
        x1, y1, x2, y2 = n["b"]
        if x2 - x1 < 50 or y2 - y1 < 20:
            continue
        cy = (y1 + y2) // 2
        if cy < 60 or cy > limite_y:
            continue
        sub = next((s["testo"] for s in sotto if s["rid"].endswith("/summary") and s["testo"]), "")
        righe.append((tit, sub, (x1 + x2) // 2, cy))
    return righe


def titoli_tutti(nodi):
    """Tutti i titoli di riga visibili (anche non cliccabili e con interruttore): identificano la pagina."""
    return {n["testo"] for n in percorri(nodi) if n["rid"].endswith("/title") and n["testo"]}


def e_home(nodi):
    return any(t in SALTA_TITOLI for t in testi(nodi))


def stessa_pagina(nodi, ref):
    """True se i titoli visibili appartengono (in gran parte) alla pagina di riferimento."""
    v = titoli_tutti(nodi)
    if not v or e_home(nodi):
        return False
    return len(v & ref) >= max(1, int(0.6 * len(v)))


def pagina_completa(dev, massimo=10):
    """Scorre la pagina e raccoglie le righe di navigazione (titolo, sottotitolo) e tutti i titoli, poi torna in
    cima."""
    viste, ordine, tutti = set(), [], set()
    ult = None
    for _ in range(massimo):
        nodi = dev.ui()
        tutti |= titoli_tutti(nodi)
        for tit, sub, x, y in righe_pagina(nodi, dev):
            if tit not in viste:
                viste.add(tit)
                ordine.append((tit, sub))
        f = firma(nodi)
        if f == ult:
            break
        ult = f
        dev.scorri_su()
        time.sleep(0.5)
    for _ in range(massimo):
        dev.scorri_giu()
    time.sleep(0.4)
    return ordine, tutti


def cerca_e_tocca(dev, titolo, massimo=12):
    """Cerca la riga con quel titolo (dal punto in cui si e' e poi dalla cima) e la tocca. Ritorna i nodi della
    pagina visti subito prima del tocco, oppure None se la riga non c'e'."""
    for passata in range(2):
        ult = None
        for _ in range(massimo):
            nodi = dev.ui()
            for tit, sub, x, y in righe_pagina(nodi, dev):
                if tit == titolo:
                    dev.id_prima = dev.top_id()
                    dev.tocco(x, y)
                    return nodi
            f = firma(nodi)
            if f == ult:
                break
            ult = f
            dev.scorri_su()
            time.sleep(0.4)
        for _ in range(massimo):
            dev.scorri_giu()
        time.sleep(0.4)
    return None


def apri_settings(dev):
    dev.sh("am force-stop com.android.settings")
    dev.sh("am start -n com.android.settings/.Settings", timeout=60)
    time.sleep(2.5)
    return dev.ui()


def vai_home(dev):
    """Torna alla schermata iniziale di Impostazioni (con "indietro", altrimenti riaprendo). Ritorna i nodi."""
    for _ in range(6):
        nodi = dev.ui()
        # la gerarchia di uiautomator puo' restare indietro (vedere dopo_tocco): si fida solo se anche l'attivita'
        # in primo piano e' la schermata iniziale di Impostazioni
        if e_home(nodi) and "SettingsHomepageActivity" in dev.top():
            return nodi
        dev.tasto("KEYCODE_BACK")
        time.sleep(1.0)
    return apri_settings(dev)


def rientra(dev, t1, titoli1):
    """Riparte dalla schermata iniziale e rientra nella pagina di primo livello t1. True se ci riesce."""
    for _ in range(2):
        dev.riparti()
        apri_settings(dev)
        if cerca_e_tocca(dev, t1) is None:
            continue
        time.sleep(3.0)
        if stessa_pagina(dev.ui(), titoli1):
            return True
    return False


def dopo_tocco(dev, prima, etichetta):
    """Dopo un tocco classifica l'effetto rispetto ai nodi "prima". Ritorna (esito, dettaglio, schermata)."""
    time.sleep(2.0)
    errori, log = dev.errori_log()
    nodi = dev.ui()
    cima = dev.top()
    foto = dev.schermata(etichetta)
    if errori:
        dev.salva_log_anomalia(etichetta, log)
        return "ANR" if errori[0].startswith("ANR") else "CRASH", "; ".join(errori[:2]), foto
    tutti = " | ".join(testi(nodi))
    m = RE_ERRORE_UI.search(tutti)
    if m:
        return "VICOLO-CIECO", "messaggio d'errore a schermo: ..%s.." % tutti[max(0, m.start() - 30):m.end() + 40], foto
    id_prima = getattr(dev, "id_prima", "")
    for _ in range(3):
        # a macchina carica la gerarchia letta da uiautomator puo' restare indietro rispetto allo schermo (la
        # finestra in primo piano e' gia' un'altra): si rilegge dopo una pausa, al massimo tre volte
        if firma(nodi) != firma(prima):
            break
        time.sleep(2.5)
        nodi = dev.ui()
        cima = dev.top()
        foto = dev.schermata(etichetta)
        if dev.top_id() == id_prima and firma(nodi) == firma(prima) and _ >= 1:
            break
    if firma(nodi) == firma(prima):
        if id_prima and dev.top_id() != id_prima:
            return "OK", "%s (nuova attivita'; gerarchia di uiautomator non aggiornata, vedere la schermata)" % cima, foto
        return "NON-APRE", "nessun cambiamento dopo il tocco (cima: %s)" % cima, foto
    if cima.startswith("com.android.launcher3"):
        return "VICOLO-CIECO", "il tocco riporta alla schermata iniziale (nessuna app gestisce la voce)", foto
    grande = any("ImageView" in n["cls"] and (n["b"][2] - n["b"][0]) > 400 and (n["b"][3] - n["b"][1]) > 150
                 for n in percorri(nodi))
    if not testi(nodi) and not grande and cima.startswith("com.android.settings"):
        return "VUOTA", "pagina senza alcun testo (%s): elenco vuoto o pagina morta, da guardare nella schermata" % cima, foto
    dialogo = any(n["rid"].endswith("alertTitle") or n["rid"].endswith("/parentPanel") for n in percorri(nodi))
    primo = next(iter(sorted(titoli_tutti(nodi))), "")
    return "OK", "%s%s" % (cima, " (dialogo)" if dialogo else ""), foto


def cmd_menu(dev, a):
    out = os.path.join(a.out, "menu.tsv")
    home = apri_settings(dev)
    l1, _ = pagina_completa(dev)
    print("livello 1: %d voci" % len(l1))
    for tit, sub in l1:
        print("   -", tit, "|", sub)
    if a.limite_l1:
        l1 = l1[:a.limite_l1]
    if a.extra_voce:
        l1.append((a.extra_voce, ""))
    for i1, (t1, s1) in enumerate(l1):
        if a.solo and t1 not in a.solo.split(","):
            continue
        home = vai_home(dev)
        prima = cerca_e_tocca(dev, t1)
        if prima is None:
            tsv(out, [t1, "NON-TROVATA", "la voce non e' piu' raggiungibile nella schermata iniziale", ""])
            print("  L1 %-40s NON-TROVATA" % t1)
            continue
        dev.logcat_pulisci()
        esito, det, foto = dopo_tocco(dev, prima, "menu-%02d-%s" % (i1, t1))
        tsv(out, [t1, esito, det, foto])
        print("  L1 %-40s %s %s" % (t1, esito, det[:110]), flush=True)
        if esito != "OK" or a.livelli < 2:
            continue
        cima1 = dev.top()
        if "gerarchia di uiautomator non aggiornata" in det:
            tsv(out, [t1 + " > (secondo livello)", "NON-VERIFICATO",
                      "uiautomator non legge questa pagina (restituisce la finestra precedente): secondo livello non percorso", ""])
            print("     livello 2 di '%s': non verificabile (uiautomator legge la finestra precedente)" % t1, flush=True)
            continue
        if not cima1.startswith("com.android.settings"):
            tsv(out, [t1 + " > (altra app)", "OK", "la voce apre " + cima1, ""])
            continue
        voci, titoli1 = pagina_completa(dev)
        print("     livello 2 di '%s': %d voci" % (t1, len(voci)), flush=True)
        for i2, (t2, s2) in enumerate(voci):
            if a.limite_l2 and i2 >= a.limite_l2:
                break
            nome = "%s > %s" % (t1, t2)
            nodi = dev.ui()
            if not stessa_pagina(nodi, titoli1) or not dev.top().startswith("com.android.settings"):
                if not rientra(dev, t1, titoli1):
                    tsv(out, [nome, "NON-TROVATA", "non si e' tornati alla pagina '%s'" % t1, ""])
                    continue
            prima = cerca_e_tocca(dev, t2)
            if prima is None:
                # la pagina si carica a pezzi: una seconda possibilita' dopo una pausa e un nuovo ingresso
                time.sleep(3)
                if not rientra(dev, t1, titoli1):
                    tsv(out, [nome, "NON-TROVATA", "non si e' tornati alla pagina '%s'" % t1, ""])
                    continue
                prima = cerca_e_tocca(dev, t2)
            if prima is None:
                tsv(out, [nome, "NON-TROVATA", "la riga non e' piu' visibile", ""])
                continue
            dev.logcat_pulisci()
            esito, det, foto = dopo_tocco(dev, prima, "menu-%02d-%02d-%s" % (i1, i2, t2))
            tsv(out, [nome, esito, det, foto])
            print("     L2 %-52s %s %s" % (nome[:52], esito, det[:100]), flush=True)
            for _ in range(5):
                if dev.top().startswith("com.android.settings") is False:
                    break  # altra app: si rientra dalla schermata iniziale al giro dopo
                n2 = dev.ui()
                if stessa_pagina(n2, titoli1):
                    break
                dev.tasto("KEYCODE_BACK")
                time.sleep(1.2)
    dev.riparti()


# ---------------------------------------------------------------------------------------------- APK dal file manager
def cmd_apk(dev, a):
    out = os.path.join(a.out, "apk.tsv")
    pk = a.pacchetto_apk
    nome_file = os.path.basename(a.apk)
    passi = []

    def passo(nome, ok, det=""):
        passi.append(ok)
        tsv(out, [nome, "OK" if ok else "NO", det, ""])
        print("  %-60s %s %s" % (nome, "OK" if ok else "NO", det))
        return ok

    dev.sh("pm uninstall %s >/dev/null 2>&1" % pk)
    dev.adb("push", a.apk, "/sdcard/Download/" + nome_file)
    dev.sh("am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Download/%s >/dev/null 2>&1" % nome_file)
    passo("APK nella memoria condivisa (Download)", nome_file in dev.sh("ls /sdcard/Download"))
    dev.sh("appops set com.android.documentsui REQUEST_INSTALL_PACKAGES default")  # parte da "chiedi"
    dev.logcat_pulisci()
    # 1. il file manager mostra la cartella Download
    dev.sh("am start -a android.intent.action.VIEW -t vnd.android.document/directory "
           "-d content://com.android.externalstorage.documents/document/primary%3ADownload", timeout=60)
    time.sleep(4)
    nodi = dev.ui()
    dev.schermata("apk-1-filemanager")
    passo("il file manager (DocumentsUI) mostra la cartella Download e il file",
          dev.top().startswith("com.android.documentsui") and nome_file in testi(nodi),
          "cima: %s" % dev.top())
    # 2. tocco sul file
    toccato = False
    for n in percorri(nodi):
        if n["testo"] == nome_file:
            x1, y1, x2, y2 = n["b"]
            dev.tocco((x1 + x2) // 2, (y1 + y2) // 2)
            toccato = True
            break
    passo("tocco sul file nel file manager", toccato)
    time.sleep(4)
    # 3. dal file manager al PackageInstaller: passaggi di conferma (avviso di DocumentsUI "Continue", eventuale
    # richiesta "origini sconosciute" con pagina delle Impostazioni, "Install this app?")
    time.sleep(4)
    cima = dev.top()
    dev.schermata("apk-2-dopo-tocco")
    passo("dal file manager si arriva al PackageInstaller o alla richiesta di permesso",
          "packageinstaller" in cima or "settings" in cima or "documentsui" in cima,
          "cima: %s" % cima)
    installato = False
    visti = []
    for giro in range(8):
        if pk in dev.sh("pm list packages " + pk):
            installato = True
            break
        nodi = dev.ui()
        cima = dev.top()
        t = " | ".join(testi(nodi))
        azione = None
        scelta = None
        cliccabili = [n for n in percorri(nodi) if n["clic"] and n["testo"]]
        by = {n["testo"].lower(): n for n in cliccabili}
        if "settings" in cima and "packageinstaller" not in cima:
            # pagina "Install unknown apps" della sorgente: interruttore e indietro
            for n in percorri(nodi):
                if "Switch" in n["cls"] or "switch" in n["rid"].lower():
                    scelta = n
                    azione = "interruttore origini sconosciute"
                    break
            if scelta is None:
                azione = "indietro"
        else:
            for k in ("install", "installa", "continue", "continua", "update", "ok", "done"):
                if k in by:
                    scelta, azione = by[k], "tocco su '%s'" % by[k]["testo"]
                    break
            if scelta is None and "settings" in by:
                scelta, azione = by["settings"], "tocco su 'Settings' (origini sconosciute)"
        dev.schermata("apk-3-passo-%d" % giro)
        visti.append("%s: %s | %s" % (cima.split("/")[0], azione, t[:90]))
        if scelta is not None:
            x1, y1, x2, y2 = scelta["b"]
            dev.tocco((x1 + x2) // 2, (y1 + y2) // 2)
        elif azione == "indietro":
            dev.tasto("KEYCODE_BACK")
        else:
            break  # nessun pulsante riconosciuto
        time.sleep(3)
        if azione == "interruttore origini sconosciute":
            time.sleep(1)
            dev.tasto("KEYCODE_BACK")
            time.sleep(3)
    passo("conferme nel file manager e nel PackageInstaller (Continue, Install)", bool(visti),
          " >> ".join(visti)[:400])
    if not installato:
        for _ in range(20):
            time.sleep(2)
            if pk in dev.sh("pm list packages " + pk):
                break
    installato = pk in dev.sh("pm list packages " + pk)
    dev.schermata("apk-5-dopo-installazione")
    passo("il pacchetto e' installato", installato)
    dev.riparti()
    if installato:
        # 5. si avvia
        res = dev.sh("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER " + pk)
        comp = [l.strip() for l in res.split("\n") if "/" in l and "priority" not in l]
        dev.logcat_pulisci()
        esito, det, foto = avvia_e_classifica(dev, "apk-6-avvio", "-n " + (comp[0] if comp else pk + "/.ProvaGiroActivity"),
                                              pacchetto_atteso=pk, schermata=True, attesa=4)
        passo("l'APK installato si avvia (primo piano)", esito == "OK", "%s %s" % (esito, det))
        log = dev.sh("logcat -d -s ProvaGiro:I")
        passo("l'APK scrive nel registro (codice eseguito)", "AVVIATA" in log)
        dev.sh("pm uninstall %s >/dev/null 2>&1" % pk)
    dev.sh("rm -f /sdcard/Download/" + nome_file)
    if a.dopo_pulisci:
        pass


# ---------------------------------------------------------------------------------------------- riepilogo
def leggi(p):
    if not os.path.exists(p):
        return None
    return [l.rstrip("\n").split("\t") + [""] * 4 for l in open(p, encoding="utf-8") if l.strip()]


def conta(righe):
    c = {}
    for r in righe or []:
        c[r[1]] = c.get(r[1], 0) + 1
    return c


def cmd_riepilogo(dev, a):
    d = a.out
    app, att, azi = leggi(d + "/app.tsv"), leggi(d + "/attivita.tsv"), leggi(d + "/azioni.tsv")
    menu, apk = leggi(d + "/menu.tsv"), leggi(d + "/apk.tsv")
    vicoli_noti = {}
    if a.vicoli_noti and os.path.exists(a.vicoli_noti):
        for l in open(a.vicoli_noti, encoding="utf-8"):
            if l.strip() and not l.startswith("#"):
                k, _, motivo = l.rstrip("\n").partition("\t")
                vicoli_noti[k.strip()] = motivo.strip()
    L = []
    L.append("RIEPILOGO DEL GIRO DELLE APP  (%s)" % time.strftime("%F %T"))
    L.append("Cartella dei risultati: %s" % d)
    L.append("")
    problemi = []

    def sezione(titolo, righe, colonne=("voce", "esito", "dettaglio")):
        L.append("== " + titolo)
        if righe is None:
            L.append("   (fase non eseguita)")
            L.append("")
            return
        c = conta(righe)
        L.append("   totale %d: %s" % (len(righe), ", ".join("%s %d" % (k, v) for k, v in sorted(c.items()))))
        for r in righe:
            L.append("   %-75s %-13s %s" % (r[0][:75], r[1], r[2][:110]))
        L.append("")

    sezione("1. App con icona nel launcher (si aprono, nessun crash)", app)
    for r in app or []:
        if r[1] != "OK":
            problemi.append("app %s: %s (%s)" % (r[0], r[1], r[2][:80]))
    sezione("2. Installazione di un APK dal file manager", apk)
    for r in apk or []:
        if r[1] != "OK":
            problemi.append("APK: passo '%s' non riuscito" % r[0])
    if menu is not None:
        sezione("3. Menu reale di Impostazioni (livelli 1 e 2, uiautomator)", menu)
        for r in menu:
            if r[1] in ("CRASH", "ANR"):
                problemi.append("menu %s: %s %s" % (r[0], r[1], r[2][:80]))
            elif r[1] in ("VICOLO-CIECO", "NON-APRE", "NON-TROVATA", "VUOTA", "NON-VERIFICATO"):
                if r[0] in vicoli_noti:
                    L.append("   (noto, accettato: %s -> %s)" % (r[0], vicoli_noti[r[0]]))
                else:
                    problemi.append("vicolo cieco nel menu: %s (%s: %s)" % (r[0], r[1], r[2][:80]))
    else:
        sezione("3. Menu reale di Impostazioni", None)
    sezione("4. Attivita' esportate di com.android.settings", att)
    for r in att or []:
        if r[1] in ("CRASH", "ANR"):
            if r[0] in vicoli_noti:
                L.append("   (noto, accettato: %s -> %s)" % (r[0], vicoli_noti[r[0]]))
            else:
                problemi.append("attivita' %s: %s %s" % (r[0], r[1], r[2][:80]))
    sezione("5. Azioni standard android.settings.*", azi)
    for r in azi or []:
        if r[1] in ("CRASH", "ANR"):
            if r[0] in vicoli_noti:
                L.append("   (noto, accettato: %s -> %s)" % (r[0], vicoli_noti[r[0]]))
            else:
                problemi.append("azione %s: %s %s" % (r[0], r[1], r[2][:80]))

    inesist = [r for r in (azi or []) if r[1] == "INESISTENTE"]
    L.append("== 6. Azioni non risolvibili (vicolo cieco solo se una voce visibile del menu le usa)")
    usate = {}
    if a.usi_azioni and os.path.exists(a.usi_azioni):
        for l in open(a.usi_azioni, encoding="utf-8"):
            if "\t" in l:
                k, v = l.rstrip("\n").split("\t", 1)
                usate[k] = v
    for r in inesist:
        uso = usate.get(r[0], "")
        L.append("   %-60s %s" % (r[0], ("USATA DAL MENU: " + uso) if uso else "non usata da voci di menu"))
        if uso:
            problemi.append("azione %s non risolvibile ma usata dal menu (%s)" % (r[0], uso))
    if not inesist:
        L.append("   (nessuna)")
    L.append("")
    L.append("== ELENCO DEI VICOLI CIECHI E DEI CRASH")
    if problemi:
        for p in problemi:
            L.append("   - " + p)
    else:
        L.append("   (nessuno)")
    L.append("")
    testo = "\n".join(L)
    with open(d + "/RIEPILOGO.txt", "w", encoding="utf-8") as f:
        f.write(testo + "\n")
    with open(d + "/problemi.txt", "w", encoding="utf-8") as f:
        f.write("\n".join(problemi) + ("\n" if problemi else ""))
    print("riepilogo scritto in %s/RIEPILOGO.txt (%d problemi)" % (d, len(problemi)))


# ---------------------------------------------------------------------------------------------- main
def main():
    p = argparse.ArgumentParser()
    p.add_argument("cmd", choices=["app", "attivita", "azioni", "menu", "apk", "riepilogo"])
    p.add_argument("--adb", default="adb")
    p.add_argument("--seriale", default="127.0.0.1:5594")
    p.add_argument("--out", required=True)
    p.add_argument("--elenco", help="attivita: file di manifest.py; azioni: azioni-standard.txt")
    p.add_argument("--pacchetto", default="com.android.settings")
    p.add_argument("--extra", action="append", help="voce in piu' da provare (autoverifica)")
    p.add_argument("--livelli", type=int, default=2)
    p.add_argument("--limite-l2", type=int, default=0)
    p.add_argument("--limite-l1", type=int, default=0)
    p.add_argument("--solo", help="menu: solo queste voci di primo livello, separate da virgole")
    p.add_argument("--extra-voce")
    p.add_argument("--apk")
    p.add_argument("--pacchetto-apk", default="org.chuwiandroid.provagiro")
    p.add_argument("--dopo-pulisci", action="store_true")
    p.add_argument("--vicoli-noti")
    p.add_argument("--usi-azioni")
    a = p.parse_args()
    os.makedirs(a.out, exist_ok=True)
    dev = Dev(a.adb, a.seriale, a.out)
    globals()["cmd_" + a.cmd](dev, a)


if __name__ == "__main__":
    try:
        main()
    except Errore as e:
        print("ERRORE: %s" % e, file=sys.stderr)
        sys.exit(3)
