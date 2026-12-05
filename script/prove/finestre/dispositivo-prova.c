/*
 * dispositivo-prova: strumento di prova per script/prove/prova-finestre.sh (binario 4-E). Gira DENTRO il guest
 * (compilato statico sull'host e passato con adb push; NON e' nell'immagine) e crea con uinput un dispositivo di
 * ingresso finto che il resto del sistema vede come uno vero:
 *
 *   dispositivo-prova interruttore <fifo>   un dispositivo con l'interruttore SW_TABLET_MODE (come intel-vbtn,
 *                                           intel-hid, asus-wmi, ideapad-laptop su un convertibile)
 *   dispositivo-prova tastiera <fifo>       una tastiera completa su un bus INTERNO (BUS_I2C: per Android non e'
 *                                           USB ne' Bluetooth, quindi !isExternal), per provare che in modo
 *                                           tablet il controllo delle finestre ignora le tastiere interne non i8042
 *
 * Dalla <fifo> (creata con mkfifo prima di lanciare) legge righe: "1" = interruttore acceso, "0" = spento
 * (per "tastiera" sono ignorate), "fine" = distrugge il dispositivo ed esce. Il dispositivo nasce con
 * l'interruttore spento. Lo si lancia in background e in una sessione propria (setsid nohup ... &).
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static void emetti(int fd, int tipo, int codice, int valore)
{
    struct input_event ev;
    memset(&ev, 0, sizeof ev);
    ev.type = (unsigned short)tipo;
    ev.code = (unsigned short)codice;
    ev.value = valore;
    if (write(fd, &ev, sizeof ev) < 0)
        perror("write uinput");
}

int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[1], "interruttore") && strcmp(argv[1], "tastiera"))) {
        fprintf(stderr, "uso: %s interruttore|tastiera <fifo>\n", argv[0]);
        return 2;
    }
    int interruttore = !strcmp(argv[1], "interruttore");
    int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
    if (fd < 0) {
        perror("/dev/uinput");
        return 1;
    }
    if (interruttore) {
        ioctl(fd, UI_SET_EVBIT, EV_SW);
        ioctl(fd, UI_SET_SWBIT, SW_TABLET_MODE);
    } else {
        ioctl(fd, UI_SET_EVBIT, EV_KEY);
        for (int k = 1; k < KEY_MAX && k < 249; k++)
            ioctl(fd, UI_SET_KEYBIT, k);
    }
    ioctl(fd, UI_SET_EVBIT, EV_SYN);
    struct uinput_setup us;
    memset(&us, 0, sizeof us);
    us.id.bustype = interruttore ? BUS_HOST : BUS_I2C;
    us.id.vendor = 0x1234;
    us.id.product = interruttore ? 0x0001 : 0x0002;
    snprintf(us.name, sizeof us.name, "%s", interruttore ? "Prova interruttore SW_TABLET_MODE" : "Prova tastiera interna I2C");
    if (ioctl(fd, UI_DEV_SETUP, &us) < 0 || ioctl(fd, UI_DEV_CREATE) < 0) {
        perror("uinput setup/create");
        return 1;
    }
    printf("dispositivo creato: %s\n", us.name);
    fflush(stdout);

    int f = open(argv[2], O_RDWR); /* O_RDWR: la fifo non da' mai EOF */
    if (f < 0) {
        perror(argv[2]);
        return 1;
    }
    char buf[64];
    for (;;) {
        ssize_t r = read(f, buf, sizeof buf - 1);
        if (r <= 0) {
            if (r < 0 && errno == EINTR)
                continue;
            break;
        }
        buf[r] = 0;
        for (char *riga = strtok(buf, "\n"); riga; riga = strtok(NULL, "\n")) {
            if (!strcmp(riga, "fine"))
                goto fine;
            if (interruttore && (!strcmp(riga, "0") || !strcmp(riga, "1"))) {
                emetti(fd, EV_SW, SW_TABLET_MODE, riga[0] - '0');
                emetti(fd, EV_SYN, SYN_REPORT, 0);
                printf("SW_TABLET_MODE=%s\n", riga);
                fflush(stdout);
            }
        }
    }
fine:
    ioctl(fd, UI_DEV_DESTROY);
    close(fd);
    return 0;
}
