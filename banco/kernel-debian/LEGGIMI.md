# Kernel Debian con binder (binario D-K, Banco misto)

Kernel di prova per il Debian del tablet: uguale a quello in uso (7.3, 19 ott 2026) più il supporto
ad Android in container (podman). Versione **7.3.0-binder**: non tocca `/lib/modules/7.3`, `vmlinuz`,
`initrd.img` né `startup.nsh`.

## Da dove viene la configurazione
Il kernel in uso non ha `/boot/config` né `/proc/config.gz` e la sua cartella di build non esiste più.
`config-base-debian-6.12.117.config` (copia di `/media/CHUWI-KERNEL/config-debian`) portata al 7.3 con
`make olddefconfig` è una ricostruzione, verificata dai moduli: la build produce **tutti i 4130 moduli**
di `/lib/modules/7.3` e solo 13 in più (le tabelle iptables legacy e `xt_TRACE`, volute); vedi
`confronto-moduli.txt`. Non si può provare che le opzioni non-modulo coincidano al 100%: il 7.3 in uso
ha soltanto (a differenza di questo) niente BTF. La `config-7.3-custom` di CHUWI-KERNEL **non** è quella in uso
(399 moduli in meno e 12 in più, ma già il binder).

## File
- `aggiunte-android.config`: le opzioni aggiunte, ciascuna con il motivo.
- `compila-kernel-debian.sh`: gira sul server dalla coda (`script/coda-build.sh kernel-debian -- bash lavoro/kernel-debian/script/compila-kernel-debian.sh`); `SOLO_CONFIG=1` si ferma dopo le verifiche della configurazione.
- `installa-kernel-binder.sh`: sul tablet con sudo.
- `confronto-moduli.txt`: moduli del nuovo contro quelli del 7.3 in uso (esito della build).

## Prodotti (sul server)
`/media/CHUWI-ANDROID/lavoro/kernel-debian/out/`: `bzImage`, `modules.tar.zst`, `config`, `versione`, `SHA256SUMS`, `confronto-moduli.txt`.

## Installazione (sul tablet)
```
mkdir -p ~/kernel-prova/binder
scp 192.168.0.2:/media/CHUWI-ANDROID/lavoro/kernel-debian/out/{bzImage,modules.tar.zst,versione,SHA256SUMS} ~/kernel-prova/binder/
sudo mount /dev/sda1 /mnt
sudo bash banco/kernel-debian/installa-kernel-binder.sh ~/kernel-prova/binder
```
Avvio (lo fa l'utente): riavviare, ESC alla UEFI Shell, al prompt `fs0:` o `fs1:` (quello con `vmlinuz`) la riga che lo script stampa a fine installazione. Per tornare indietro basta riavviare lasciando scorrere `startup.nsh`.
Controllo dopo l'avvio: `uname -r` = 7.3.0-binder, `grep binder /proc/filesystems`, `zcat /proc/config.gz | grep BINDER`.
