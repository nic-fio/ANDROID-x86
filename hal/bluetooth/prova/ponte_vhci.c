/*
 * chuwi-bt-ponte-vhci - STRUMENTO DI PROVA, non entra nell'immagine (vedi LEGGIMI.md).
 *
 * Collega /dev/vhci (controller Bluetooth virtuale del kernel, modulo hci_vhci) a un controller
 * simulato che gira fuori dal guest (root-canal di AOSP, porta HCI 6402) parlando HCI "H4" su TCP.
 * Il kernel vede cosi' un adattatore hci0 in tutto uguale a uno vero: lo sistema con la sua
 * sequenza di avvio e lo concede al canale utente (HCI_CHANNEL_USER) usato dall'HAL.
 *
 * Uso: chuwi-bt-ponte-vhci <indirizzo> <porta>     (nel guest QEMU: 10.0.2.2 6402)
 * Resta in primo piano finche' una delle due parti chiude.
 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#define HCI_VENDOR_PKT 0xff
#define HCI_PRIMARY 0x00

static int connetti(const char* indirizzo, int porta) {
    for (int prova = 0; prova < 30; prova++) {
        int s = socket(AF_INET, SOCK_STREAM, 0);
        if (s < 0) return -1;
        struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(porta)};
        if (inet_pton(AF_INET, indirizzo, &a.sin_addr) != 1) {
            fprintf(stderr, "indirizzo non valido: %s\n", indirizzo);
            close(s);
            return -1;
        }
        if (connect(s, (struct sockaddr*)&a, sizeof(a)) == 0) {
            int uno = 1;
            setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &uno, sizeof(uno));
            return s;
        }
        close(s);
        sleep(1);
    }
    fprintf(stderr, "connessione a %s:%d fallita: %s\n", indirizzo, porta, strerror(errno));
    return -1;
}

/* Lunghezza totale del pacchetto H4 che comincia in buf (n byte disponibili); 0 = servono altri byte. */
static size_t lunghezza_h4(const uint8_t* buf, size_t n) {
    if (n < 1) return 0;
    switch (buf[0]) {
        case 1: return n < 4 ? 0 : 4 + (size_t)buf[3];                              /* comando */
        case 2: return n < 5 ? 0 : 5 + (size_t)(buf[3] | (buf[4] << 8));           /* ACL */
        case 3: return n < 4 ? 0 : 4 + (size_t)buf[3];                              /* SCO */
        case 4: return n < 3 ? 0 : 3 + (size_t)buf[2];                              /* evento */
        case 5: return n < 5 ? 0 : 5 + (size_t)((buf[3] | (buf[4] << 8)) & 0x3fff); /* ISO */
        default: return (size_t)-1;
    }
}

int main(int argc, char** argv) {
    if (argc != 3) {
        fprintf(stderr, "uso: %s <indirizzo> <porta>\n", argv[0]);
        return 2;
    }
    int vhci = open("/dev/vhci", O_RDWR);
    if (vhci < 0) {
        perror("open /dev/vhci");
        return 1;
    }
    int tcp = connetti(argv[1], atoi(argv[2]));
    if (tcp < 0) return 1;

    /* Crea il controller virtuale (primario). */
    const uint8_t crea[2] = {HCI_VENDOR_PKT, HCI_PRIMARY};
    if (write(vhci, crea, sizeof(crea)) != sizeof(crea)) {
        perror("creazione controller vhci");
        return 1;
    }
    fprintf(stderr, "ponte pronto\n");

    uint8_t da_tcp[8192];
    size_t n_tcp = 0;
    struct pollfd pf[2] = {{.fd = vhci, .events = POLLIN}, {.fd = tcp, .events = POLLIN}};
    for (;;) {
        if (poll(pf, 2, -1) < 0) {
            if (errno == EINTR) continue;
            perror("poll");
            return 1;
        }
        if (pf[0].revents & POLLIN) {
            uint8_t pkt[4096];
            ssize_t r = read(vhci, pkt, sizeof(pkt));
            if (r < 0 && errno != EAGAIN && errno != EINTR) {
                perror("read vhci");
                return 1;
            }
            /* Il pacchetto "vendor" 0xff con l'indice del controller non va inoltrato. */
            if (r > 0 && pkt[0] != HCI_VENDOR_PKT && write(tcp, pkt, r) != r) {
                perror("write tcp");
                return 1;
            }
        } else if (pf[0].revents & (POLLERR | POLLHUP)) {
            return 1;
        }
        if (pf[1].revents & POLLIN) {
            ssize_t r = read(tcp, da_tcp + n_tcp, sizeof(da_tcp) - n_tcp);
            if (r <= 0) {
                fprintf(stderr, "controller simulato scollegato\n");
                return 0;
            }
            n_tcp += r;
            for (;;) {
                size_t l = lunghezza_h4(da_tcp, n_tcp);
                if (l == (size_t)-1) {
                    fprintf(stderr, "tipo di pacchetto H4 sconosciuto: %u\n", da_tcp[0]);
                    return 1;
                }
                if (l == 0 || l > n_tcp) break;
                if (write(vhci, da_tcp, l) != (ssize_t)l) perror("write vhci");
                memmove(da_tcp, da_tcp + l, n_tcp - l);
                n_tcp -= l;
            }
        } else if (pf[1].revents & (POLLERR | POLLHUP)) {
            return 0;
        }
    }
}
