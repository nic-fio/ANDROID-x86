# Riconoscimento hardware: prototipo init_dev_config (solo prova)

`chuwi_init_dev_config` e' il binario che init lancia in early-init (`exec_start init_dev_config`, prima di
apexd-bootstrap) tramite `ro.vendor.init_dev_config.path` (in `frammento-prodotto.mk`). Legge DMI, ID ACPI e PCI,
li scrive in kmsg (`/dev/kmsg_debug`, solo build debuggable) e in proprieta' `ro.vendor.chuwi.initdev.*`, sceglie una
SKU di prova (`hi10max-v2` / `generico`) e prova a impostare le proprieta' elencate in `analisi/prova-init-dev-config.md`.
Modo di prova da riga di comando del kernel: `androidboot.chuwi.initdev=fallisci|crash|lento`.
Prova: `script/prove/prova-init-dev-config.sh <prodotti> [scenari]`. Non e' logica di prodotto.
