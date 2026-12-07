#!/usr/bin/env python3
"""Controlla modello.bp (hal/libcamera, binario 5-B) e modello-hal.bp (hal/fotocamera, binario 5-C) senza compilare nulla.

1. Le liste "srcs" di ogni modulo coincidono con i sorgenti dei bersagli di meson (meson introspect --targets).
   File generati: meson li produce nella cartella di build, nel modello stanno sotto generato/.
2. Ogni sorgente esiste (in <sorgenti> o nella cartella di build).
3. Ogni sorgente C++ trova tutte le sue intestazioni: preprocessore del compilatore dell'host (g++ -MM) con le
   cartelle di inclusione e la config.h del modello (config/libcamera_config.h). Non e' una compilazione: se una
   intestazione manca, e' un errore di percorso del modello, che Soong avrebbe scoperto solo in coda di build.

Uso: controlla-android-bp.py --bp modello.bp [--bp modello-hal.bp] --introspect introspect.json --sorgenti <src con patch>
        --build <cartella di build meson> --lavoro <cartella di lavoro> --aosp <albero AOSP>
(--bp si ripete: i moduli dei file indicati si controllano insieme, come se fossero un file solo, come in prebuilt/Android.bp)
Esce con 0 solo se tutto torna; stampa le differenze.
"""
import argparse
import json
import os
import re
import subprocess
import sys

# modulo del modello -> bersagli di meson che lo compongono
MODULI = {
    "libcamera-base": ["libcamera-base"],
    "libcamera": ["libcamera"],
    "chuwi_libcamera_libipa": ["ipa"],
    "ipa_softisp": ["ipa_softisp"],
    "ipa_vimc": ["ipa_vimc"],
    "libcamera-cam": ["cam", "apps"],
    # HAL Android di libcamera (src/android, -Dandroid=enabled): bersaglio meson "libcamera-hal" (binario 5-C). La copia di
    # camera_metadata.c (bersaglio "camera_metadata") non si compila: la HAL usa libcamera_metadata di AOSP.
    "camera.libcamera": ["libcamera-hal"],
}
# File di meson che in Android non servono (richiedono la chiave di firma dei moduli IPA, che qui non c'e')
IGNORA = {"generato/src/libcamera/ipa_pub_key.cpp"}
# Cartelle di inclusione aggiunte dalle librerie da cui il modulo dipende (static_libs / shared_libs di modello.bp)
INCLUDE_DIPENDENZE = {
    "chuwi_libcamera_libyaml": ["libyaml/include"],
    "libcamera": ["include", "generato/include"],
    "libevent": ["@AOSP/external/libevent/include"],
    # Librerie di AOSP da cui dipende la HAL (binario 5-C): intestazioni esportate da Soong
    "libhardware": ["@AOSP/hardware/libhardware/include"],
    "libcamera_metadata": ["@AOSP/system/media/camera/include"],
    "libcutils": ["@AOSP/system/core/libcutils/include"],
    "libutils": ["@AOSP/system/core/libutils/include"],
    "libsystem_headers": ["@AOSP/system/core/libsystem/include"],
    "liblog": ["@AOSP/system/logging/liblog/include"],
    "libui": ["@AOSP/frameworks/native/libs/ui/include", "@AOSP/frameworks/native/libs/nativewindow/include",
              "@AOSP/frameworks/native/libs/ui/include_types"],
    "libyuv": ["@AOSP/external/libyuv/include"],
    "libexif": ["@AOSP/external/libexif"],
    "libjpeg": ["@AOSP/external/libjpeg-turbo"],
}


def leggi_moduli(testo):
    """Estrae da modello.bp: per ogni modulo tipo, nome, defaults, e le liste di stringhe."""
    moduli = {}
    for m in re.finditer(r"^(cc_\w+|prebuilt_etc|license|package) \{\n(.*?)^\}\n", testo, re.S | re.M):
        tipo, corpo = m.group(1), m.group(2)
        nome = re.search(r'^\s{4}name: "([^"]+)"', corpo, re.M)
        if not nome:
            continue
        liste = {}
        for l in re.finditer(r"^ {4}(\w+): \[(?:([^\]\n]*)\]|\n(.*?)^ {4}\]),?\n", corpo, re.S | re.M):
            val = l.group(2) if l.group(2) is not None else l.group(3)
            liste[l.group(1)] = re.findall(r'"([^"]+)"', re.sub(r"//.*", "", val))
        moduli[nome.group(1)] = {"tipo": tipo, "liste": liste}
    return moduli


def sorgenti_meson(intro, nomi, sorg, build):
    out = set()
    per_nome = {x["name"]: x for x in intro if x["type"] != "custom"}
    for n in nomi:
        for ts in per_nome[n]["target_sources"]:
            if "language" not in ts:
                continue
            for s in ts["sources"]:
                out.add(os.path.relpath(s, sorg))
            for s in ts["generated_sources"]:
                out.add("generato/" + os.path.relpath(s, build))
    return out - IGNORA


def percorso_reale(p, args, dir_bp):
    """Da un percorso del modello (relativo a prebuilt/) alla cartella vera durante la preparazione."""
    if p.startswith("@AOSP/"):
        return os.path.join(args.aosp, p[len("@AOSP/"):])
    if p.startswith("generato/"):
        return os.path.join(args.build, p[len("generato/"):])
    if p == "config" or p.startswith("config/"):
        return os.path.join(dir_bp, p)
    if p.startswith("libyaml/"):
        return os.path.join(args.aosp, "external", p)
    return os.path.join(args.sorgenti, p)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bp", required=True, action="append")
    ap.add_argument("--introspect", required=True)
    ap.add_argument("--sorgenti", required=True)
    ap.add_argument("--build", required=True)
    ap.add_argument("--lavoro", required=True)
    ap.add_argument("--aosp", required=True)
    ap.add_argument("--senza-intestazioni", action="store_true")
    args = ap.parse_args()

    # La cartella di riferimento per "config/" e' quella del primo modello (hal/libcamera).
    dir_bp = os.path.dirname(os.path.abspath(args.bp[0]))
    moduli = leggi_moduli("\n".join(open(b).read() for b in args.bp))
    intro = json.load(open(args.introspect))
    sorg = os.path.abspath(args.sorgenti)
    args.sorgenti = sorg
    args.build = os.path.abspath(args.build)
    problemi = []

    defaults_inc = moduli["chuwi_libcamera_defaults"]["liste"].get("local_include_dirs", [])
    cflags_def = moduli["chuwi_libcamera_defaults"]["liste"].get("cflags", [])
    defines = [c for c in cflags_def if c.startswith("-D")]

    for mod, bersagli in MODULI.items():
        if mod not in moduli:
            problemi.append("modello.bp: manca il modulo %s" % mod)
            continue
        srcs_bp = set(moduli[mod]["liste"].get("srcs", []))
        srcs_meson = sorgenti_meson(intro, bersagli, sorg, args.build)
        for s in sorted(srcs_meson - srcs_bp):
            problemi.append("%s: in meson ma non in modello.bp: %s" % (mod, s))
        for s in sorted(srcs_bp - srcs_meson):
            problemi.append("%s: in modello.bp ma non in meson: %s" % (mod, s))
        print("%-24s %3d sorgenti (meson: %s)" % (mod, len(srcs_bp), "+".join(bersagli)))

        # 2. esistenza
        for s in sorted(srcs_bp):
            if not os.path.isfile(percorso_reale(s, args, dir_bp)):
                problemi.append("%s: il file non esiste: %s" % (mod, s))

        # 3. intestazioni
        if args.senza_intestazioni:
            continue
        inc = list(defaults_inc) + moduli[mod]["liste"].get("local_include_dirs", [])
        for dip in (moduli[mod]["liste"].get("static_libs", []) + moduli[mod]["liste"].get("shared_libs", [])
                    + moduli[mod]["liste"].get("header_libs", [])):
            inc += INCLUDE_DIPENDENZE.get(dip, [])
        # Le cartelle "generato/..." possono stare anche sotto sorgenti (stesso nome, es. include/): si cercano tutte e due.
        flags = []
        for d in inc:
            flags.append("-I" + percorso_reale(d, args, dir_bp))
            if d == "generato/include":
                flags.append("-I" + os.path.join(sorg, "include"))
        flags.append("-I" + os.path.join(sorg, "include"))
        for s in sorted(srcs_bp):
            if not s.endswith(".cpp"):
                continue
            cmd = ["g++", "-std=gnu++20", "-MM", "-w", "-include", os.path.join(dir_bp, "config", "libcamera_config.h")] + defines + flags + [percorso_reale(s, args, dir_bp)]
            r = subprocess.run(cmd, capture_output=True, text=True)
            if r.returncode != 0:
                ultima = [l for l in r.stderr.splitlines() if "error" in l][:2]
                problemi.append("%s: %s: intestazioni non trovate: %s" % (mod, s, " | ".join(ultima)))

    if problemi:
        print("\nPROBLEMI (%d):" % len(problemi))
        for p in problemi:
            print(" -", p)
        sys.exit(1)
    print("\nmodello.bp coincide con meson e ogni sorgente trova le sue intestazioni")


main()
