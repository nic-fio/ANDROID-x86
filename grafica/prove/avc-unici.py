#!/usr/bin/env python3
# uso: python3 -I avc-unici.py <logcat.txt>...
# Raggruppa i rifiuti SELinux ("avc: denied") dei registri logcat in una riga per
# (dominio, tipo di destinazione, classe, nome o percorso normalizzato): permessi, numero di
# eventi, processo, percorso. Serve a scrivere le regole mancanti senza leggere migliaia di righe;
# i numeri nei percorsi (pid, indici) e la parte PCI di /sys/devices diventano N e "...".
# Si leggono solo le righe di auditd (una per evento). In enforcing tenere conto che il primo
# rifiuto ferma l'operazione (le righe successive del permissive non compaiono).
import re, sys, glob, collections
righe = collections.OrderedDict()
pat = re.compile(r'avc: +denied +\{ ([a-z_ ]+) \} for (.*)')
for f in sys.argv[1:]:
    for l in open(f, errors='replace'):
        if 'auditd' not in l or 'avc:' not in l or 'denied' not in l:
            continue
        m = pat.search(l)
        if not m:
            continue
        perm, resto = m.group(1).strip(), m.group(2)
        sc = re.search(r'scontext=u:r:([a-z_0-9]+):s0', resto)
        tc = re.search(r'tcontext=u:(?:object_)?r:([a-z_0-9]+):s0', resto)
        cl = re.search(r'tclass=([a-z_]+)', resto)
        comm = re.search(r'comm="([^"]*)"', resto)
        path = re.search(r' (?:path|name)="([^"]*)"', resto)
        p = path.group(1) if path else ''
        p = re.sub(r'/[0-9]+(?=/|$)', '/N', p)
        p = re.sub(r'\.[0-9]+\.tmp', '.N.tmp', p)
        p = re.sub(r'(pci0000:00/)[0-9a-f:./]+', r'\1...', p)
        if not (sc and tc and cl):
            continue
        pm = re.search(r'permissive=([01])', resto)
        modo = 'BLOCCA' if pm and pm.group(1) == '0' else 'permissive'
        k = (sc.group(1), tc.group(1), cl.group(1), p if len(p) < 90 else p[:90], modo)
        d = righe.setdefault(k, [set(), set(), 0])
        d[0].update(perm.split())
        d[1].add(comm.group(1) if comm else '')
        d[2] += 1
for k, d in sorted(righe.items()):
    print('%-10s %-26s %-30s %-10s {%s} n=%d comm=%s %s' % (k[4], k[0], k[1], k[2], ' '.join(sorted(d[0])), d[2], ','.join(sorted(d[1]))[:30], k[3]))
