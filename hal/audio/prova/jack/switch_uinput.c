/*
 * Prova del jack (R-A11, AUD-01): crea un dispositivo input uinput con gli interruttori SW_HEADPHONE_INSERT e
 * SW_MICROPHONE_INSERT, come fa il driver HDA generico per un jack con rilevamento, e li muove su comando.
 * Uso: switch_uinput <secondi di vita> <cuffie|cuffie-mic|fuori> [<cuffie|cuffie-mic|fuori> ...]
 *   ogni argomento dopo i secondi e' uno stato, applicato a distanza di 6 s dal precedente (il primo dopo 6 s).
 * Si compila statico sul server (gcc -static) e si lancia come root dal guest (non e' nell'immagine).
 */
#include <fcntl.h>
#include <sys/ioctl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void ev(int fd, int type, int code, int val) {
    struct input_event e;
    memset(&e, 0, sizeof e);
    e.type = type; e.code = code; e.value = val;
    if (write(fd, &e, sizeof e) < 0) perror("write");
}

int main(int argc, char** argv) {
    if (argc < 3) return 2;
    int vita = atoi(argv[1]);
    int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
    if (fd < 0) { perror("/dev/uinput"); return 1; }
    ioctl(fd, UI_SET_EVBIT, EV_SW);
    ioctl(fd, UI_SET_SWBIT, SW_HEADPHONE_INSERT);
    ioctl(fd, UI_SET_SWBIT, SW_MICROPHONE_INSERT);
    struct uinput_setup us;
    memset(&us, 0, sizeof us);
    us.id.bustype = BUS_VIRTUAL; us.id.vendor = 0x1234; us.id.product = 0x5678;
    strcpy(us.name, "Prova HDA Headphone Jack");
    ioctl(fd, UI_DEV_SETUP, &us);
    ioctl(fd, UI_DEV_CREATE);
    sleep(6);
    for (int i = 2; i < argc; i++) {
        int cuffie = strcmp(argv[i], "fuori") != 0;
        int mic = strcmp(argv[i], "cuffie-mic") == 0;
        ev(fd, EV_SW, SW_HEADPHONE_INSERT, cuffie);
        ev(fd, EV_SW, SW_MICROPHONE_INSERT, mic);
        ev(fd, EV_SYN, SYN_REPORT, 0);
        printf("stato %s\n", argv[i]); fflush(stdout);
        sleep(6);
    }
    sleep(vita);
    ioctl(fd, UI_DEV_DESTROY);
    close(fd);
    return 0;
}
