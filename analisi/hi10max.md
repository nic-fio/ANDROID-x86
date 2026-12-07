# Chuwi Hi10 Max (tablet di un amico) — prima prova di genericità (6.4)

Fonte: rapporto da Windows 11 fatto dal Claude Code dell'amico il 2026-12-06 (originale non conservato: conteneva
seriale, MAC, rete e indirizzi), più l'esito riferito della chiavetta `amici-1`.

| Voce | Valore | Nell'immagine |
|---|---|---|
| Modello / scheda | CHUWI Hi10 Max, scheda CW132M V2, BIOS AMI CW132M.V01.13 (2026-04-06) | — |
| CPU / grafica | Core Ultra 5 125U (Meteor Lake), Arc Xe-LPG; NPU 8086:7D1D | i915/xe presenti; grafica a posto |
| RAM | 12 GB LPDDR5x | — |
| Schermo | BOE 0A4D, 2880x1920 (3:2), 13", tocco HID con penna | tocco a posto |
| Wi-Fi | **Realtek RTL8851BE**, PCI 10EC:B851, 1x1, Wi-Fi 6 | `rtw89_8851be` (alias giusto, dipendenze in modules.dep), firmware `rtw89/rtw8851b_fw.bin`: presenti. **Non si attiva**, causa da trovare (ipotesi: ASPM/clkreq di rtw89 su Intel recente) |
| Bluetooth | Realtek, USB 0BDA:B850 (stesso chip) | funziona (`rtl_bt/rtl8851bu_*`) |
| Accelerometro | Memsic MXC6655 | voce hwdb `svnCHUWIInnovationAndTechnology*:pnHi10Max` 0,-1,0;1,0,0. **Rotazione invertita**: da capire se la voce combacia e quale rotazione del pannello legge l'HAL |
| Fotocamere | anteriore e posteriore "HY 8M 8058" | non provate |
| Tastiera base e touchpad | USB 258A:0020 | non riferito |
| Audio | High Definition Audio | non provato |
| Batteria | ACPI SNBL004 | non riferito |
| Funzionano (riferito) | avvio, tocco, Bluetooth, luminosità | |

## Registri della scatola nera (estratti dall'amico, 2026-12-06, due avvii)

- **Wi-Fi**: `rtw89_8851be` carica il firmware `rtw8851b_fw-1.bin` (0.29.41.5) e crea `wlan0`; all'accensione
  `wpa_supplicant` parte ma `addStaInterface` fallisce ("Unable to add iface wlan0") e Android spegne il Wi-Fi in
  meno di 0,1 s. Sul Hi10 X1 la stessa sequenza crea anche `p2p-dev-wlan0`; rtw89 non dichiara
  `NL80211_IFTYPE_P2P_DEVICE`. Ipotesi in verifica in QEMU con `mac80211_hwsim support_p2p_device=0` (binario W2).
- **Rotazione**: DMI `svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10Max:pvrV1:...:rnCW132M:rvrV2`,
  sensore `mxc4005`, voce hwdb `pnHi10Max` (systemd, aggiunta 2024 e corretta 2025 per l'Hi10 Max N100)
  `0,-1,0;1,0,0`, pannello 0 (orizzontale di natura), matrice totale `[0,1,0;-1,0,0]`: risultato a 180°.
  La revisione Core Ultra (CW132M V2) ha il sensore montato in modo diverso: voce nostra in un secondo file hwdb
  (binario S2), da proporre a systemd dopo la conferma.
