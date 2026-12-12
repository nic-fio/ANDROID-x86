/*
 * STUB TEMPORANEO del motore di installazione (R-I4, ramo binario-I4-app). Simula l'interfaccia fissata del motore
 * vero (chuwi-installa, ramo binario-I2-motore) per provare l'app e il ponte senza scrivere su nessun disco:
 *   chuwi-installa --elenca                                   -> DISCO/ESCLUSO ... e "ELENCO: SI"
 *   chuwi-installa --installa <disco> --conferma CANCELLA     -> FASE/AVANZAMENTO ... e "ESITO: SI" (o NO per sdc)
 * NON tocca nessun disco. Al merge col motore vero si toglie questa cartella e il modulo chuwi-installa-stub dal
 * frammento di prodotto (vedi app/installa/LEGGIMI.md, "Punti da cambiare al merge").
 */
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 2 && strcmp(argv[1], "--elenca") == 0) {
        puts("DISCO nvme0n1 21474836480 nvme QEMU NVMe Ctrl");
        puts("DISCO mmcblk0 64023257088 emmc Memoria eMMC di prova");
        puts("DISCO sda 128035676160 sata Disco SATA di prova");
        puts("DISCO sdc 32017047552 usb Disco guasto di prova");
        puts("ESCLUSO sdb disco della live");
        puts("ESCLUSO mmcblk0boot0 area speciale dell'eMMC");
        puts("ELENCO: SI");
        return 0;
    }
    if (argc == 5 && strcmp(argv[1], "--installa") == 0 && strcmp(argv[3], "--conferma") == 0) {
        if (strcmp(argv[4], "CANCELLA") != 0) {
            puts("ESITO: NO (conferma mancante)");
            return 1;
        }
        const char *disco = argv[2];
        static const char *fasi[] = {"preparazione", "partizioni", "copia", "verifica", "avvio"};
        static const int da[] = {0, 10, 20, 80, 95};
        for (int f = 0; f < 5; f++) {
            printf("FASE %s\n", fasi[f]);
            int a = da[f], fine = f < 4 ? da[f + 1] : 100;
            for (; a < fine; a += 5) {
                printf("AVANZAMENTO %d\n", a);
                if (strcmp(disco, "sdc") == 0 && a >= 40) {
                    puts("ESITO: NO (errore di scrittura sul disco di prova)");
                    return 1;
                }
                usleep(1000000);
            }
        }
        puts("AVANZAMENTO 100");
        puts("ESITO: SI");
        return 0;
    }
    puts("uso: chuwi-installa --elenca | --installa <disco> --conferma CANCELLA");
    return 2;
}
