// chuwi-webcam-finta: webcam UVC finta per le prove (binario 5-D). SOLO per le build di sviluppo.
//
// Il kernel offre il lato "dispositivo" di una webcam UVC con il gadget USB f_uvc (configfs), ma i fotogrammi
// li deve dare un programma in spazio utente. Questo e' quel programma, minimo: risponde alle richieste di
// controllo UVC dello streaming (PROBE/COMMIT) e a ogni richiesta di avvio manda fotogrammi MJPEG presi da
// file .jpg (nomi "<larghezza>x<altezza>_<n>.jpg" nella cartella data con -i), uno ogni intervallo di
// fotogramma. In QEMU il gadget e' collegato al controller finto dummy_hcd: sull'altro lato il driver
// uvcvideo vede una webcam UVC vera, con le sue interfacce e i suoi nodi /dev/video*.
//
// Uso: chuwi-webcam-finta -i <cartella> [-d /dev/videoN] [-t secondi] [-v]
//   -d   nodo video del gadget; senza -d si prende il primo nodo che ha "function_name" in sysfs
//        (lo hanno solo i nodi del gadget f_uvc); lo si aspetta fino a 30 s
//   -t   esce da solo dopo tanti secondi (0 = mai, predefinito)
// Esce con 0 quando riceve SIGTERM/SIGINT o scade -t; scrive su stderr "FINTA: ..." per ogni evento.
//
// Stile del protocollo: lo stesso dell'esempio uvc-gadget (richieste di classe UVC in UVC_EVENT_SETUP/DATA,
// risposta con UVCIOC_SEND_RESPONSE, stallo con length = -EL2HLT). Scritto da zero per il nostro progetto.

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/usb/g_uvc.h>
#include <linux/usb/video.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>

#define NBUF 4
#define MAX_FOTO 64
#define LUNGHEZZA_CTRL 34 // sizeof(struct uvc_streaming_control) con i campi della UVC 1.1

static volatile sig_atomic_t g_fine = 0;
static int g_verboso = 0;

#define LOG(...)                                   \
    do {                                           \
        fprintf(stderr, "FINTA: " __VA_ARGS__);    \
        fputc('\n', stderr);                       \
    } while (0)
#define VLOG(...)           \
    do {                    \
        if (g_verboso) LOG(__VA_ARGS__); \
    } while (0)

struct foto {
    uint8_t* dati;
    size_t n;
};

struct stato {
    int fd;
    const char* cartella;
    struct uvc_streaming_control probe, commit;
    uint8_t ultimo_controllo; // PROBE o COMMIT dell'ultimo SET_CUR
    uint8_t errore_richiesta; // per VC_REQUEST_ERROR_CODE_CONTROL
    unsigned larghezza, altezza, sizeimage;
    unsigned intervallo; // in unita' di 100 ns
    struct foto foto[MAX_FOTO];
    int nfoto, prossima;
    void* mappe[NBUF];
    size_t lunghezza_mappa[NBUF];
    int streaming, tfd;
};

static void su_segnale(int s) { (void)s; g_fine = 1; }

static int ioc(int fd, unsigned long rq, void* arg) {
    int r;
    do {
        r = ioctl(fd, rq, arg);
    } while (r < 0 && errno == EINTR);
    return r;
}

// ---- fotogrammi ----------------------------------------------------------------------------------------
static void libera_foto(struct stato* s) {
    for (int i = 0; i < s->nfoto; i++) free(s->foto[i].dati);
    s->nfoto = 0;
    s->prossima = 0;
}

static int confronta(const void* a, const void* b) { return strcmp(*(char* const*)a, *(char* const*)b); }

static void carica_foto(struct stato* s, unsigned w, unsigned h) {
    libera_foto(s);
    DIR* d = opendir(s->cartella);
    if (!d) { LOG("cartella %s non apribile: %s", s->cartella, strerror(errno)); return; }
    char* nomi[256];
    int n = 0;
    char prefisso[32];
    snprintf(prefisso, sizeof prefisso, "%ux%u_", w, h);
    struct dirent* e;
    while ((e = readdir(d)) && n < 256) {
        size_t l = strlen(e->d_name);
        if (l > 4 && !strcmp(e->d_name + l - 4, ".jpg") && !strncmp(e->d_name, prefisso, strlen(prefisso)))
            nomi[n++] = strdup(e->d_name);
    }
    closedir(d);
    qsort(nomi, n, sizeof(char*), confronta);
    for (int i = 0; i < n && s->nfoto < MAX_FOTO; i++) {
        char p[512];
        snprintf(p, sizeof p, "%s/%s", s->cartella, nomi[i]);
        FILE* f = fopen(p, "rb");
        if (f) {
            fseek(f, 0, SEEK_END);
            long l = ftell(f);
            fseek(f, 0, SEEK_SET);
            uint8_t* b = malloc(l);
            if (b && fread(b, 1, l, f) == (size_t)l) {
                s->foto[s->nfoto].dati = b;
                s->foto[s->nfoto].n = l;
                s->nfoto++;
            } else {
                free(b);
            }
            fclose(f);
        }
        free(nomi[i]);
    }
    LOG("%d fotogrammi %ux%u caricati da %s", s->nfoto, w, h, s->cartella);
}

// ---- formato e controlli UVC -----------------------------------------------------------------------------
// Il gadget conosce un solo formato (indice 1, MJPEG) e le sue dimensioni: si interrogano con V4L2.
static int dimensioni_frame(struct stato* s, unsigned indice_frame, unsigned* w, unsigned* h) {
    struct v4l2_frmsizeenum fs = {.index = indice_frame - 1, .pixel_format = V4L2_PIX_FMT_MJPEG};
    if (ioc(s->fd, VIDIOC_ENUM_FRAMESIZES, &fs) < 0 || fs.type != V4L2_FRMSIZE_TYPE_DISCRETE) return -1;
    *w = fs.discrete.width;
    *h = fs.discrete.height;
    return 0;
}

// intervallo piu' vicino (in 100 ns) fra quelli del frame; 0 se non ce n'e'.
static unsigned intervallo_vicino(struct stato* s, unsigned w, unsigned h, unsigned voluto) {
    unsigned migliore = 0;
    for (unsigned i = 0;; i++) {
        struct v4l2_frmivalenum fi = {.index = i, .pixel_format = V4L2_PIX_FMT_MJPEG, .width = w, .height = h};
        if (ioc(s->fd, VIDIOC_ENUM_FRAMEINTERVALS, &fi) < 0) break;
        unsigned v = (unsigned)((uint64_t)fi.discrete.numerator * 10000000ULL / fi.discrete.denominator);
        unsigned dv = v > voluto ? v - voluto : voluto - v;
        unsigned db = migliore > voluto ? migliore - voluto : voluto - migliore;
        if (!migliore || dv < db) migliore = v;
    }
    return migliore;
}

// Compila i campi di PROBE a partire da cio' che l'host ha chiesto.
static void completa_probe(struct stato* s, struct uvc_streaming_control* c) {
    unsigned w, h;
    if (c->bFormatIndex != 1) c->bFormatIndex = 1;
    if (c->bFrameIndex < 1 || dimensioni_frame(s, c->bFrameIndex, &w, &h) < 0) {
        c->bFrameIndex = 1;
        if (dimensioni_frame(s, 1, &w, &h) < 0) { w = 640; h = 480; }
    }
    unsigned iv = intervallo_vicino(s, w, h, c->dwFrameInterval ? c->dwFrameInterval : 333333);
    c->dwFrameInterval = iv ? iv : 333333;
    struct v4l2_format f = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT};
    f.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG;
    f.fmt.pix.width = w;
    f.fmt.pix.height = h;
    unsigned size = (unsigned)w * h * 2;
    if (ioc(s->fd, VIDIOC_TRY_FMT, &f) == 0 && f.fmt.pix.sizeimage) size = f.fmt.pix.sizeimage;
    c->dwMaxVideoFrameSize = size;
    c->dwMaxPayloadTransferSize = 1024; // = streaming_maxpacket del gadget (prova-webcam: 1024 x 1 x 1)
    c->dwClockFrequency = 48000000;
    c->bmFramingInfo = 3;
    c->bPreferedVersion = 1;
    c->bMinVersion = 1;
    c->bMaxVersion = 1;
}

static int imposta_formato(struct stato* s, const struct uvc_streaming_control* c) {
    unsigned w, h;
    if (dimensioni_frame(s, c->bFrameIndex, &w, &h) < 0) return -1;
    struct v4l2_format f = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT};
    f.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG;
    f.fmt.pix.width = w;
    f.fmt.pix.height = h;
    f.fmt.pix.sizeimage = c->dwMaxVideoFrameSize;
    if (ioc(s->fd, VIDIOC_S_FMT, &f) < 0) { LOG("S_FMT %ux%u: %s", w, h, strerror(errno)); return -1; }
    struct v4l2_streamparm p = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT};
    p.parm.output.timeperframe.numerator = c->dwFrameInterval;
    p.parm.output.timeperframe.denominator = 10000000;
    ioc(s->fd, VIDIOC_S_PARM, &p);
    s->larghezza = w;
    s->altezza = h;
    s->sizeimage = f.fmt.pix.sizeimage;
    s->intervallo = c->dwFrameInterval;
    carica_foto(s, w, h);
    LOG("formato scelto: MJPEG %ux%u, intervallo %u (x100ns), buffer %u", w, h, s->intervallo, s->sizeimage);
    return 0;
}

static void rispondi(struct stato* s, const void* dati, int lunghezza) {
    struct uvc_request_data r;
    memset(&r, 0, sizeof r);
    r.length = lunghezza;
    if (dati && lunghezza > 0) memcpy(r.data, dati, lunghezza > (int)sizeof r.data ? (int)sizeof r.data : lunghezza);
    if (ioc(s->fd, UVCIOC_SEND_RESPONSE, &r) < 0) VLOG("SEND_RESPONSE: %s", strerror(errno));
}

static void stallo(struct stato* s) {
    s->errore_richiesta = 6; // "invalid control"
    struct uvc_request_data r;
    memset(&r, 0, sizeof r);
    r.length = -EL2HLT;
    ioc(s->fd, UVCIOC_SEND_RESPONSE, &r);
}

static void richiesta_streaming(struct stato* s, const struct usb_ctrlrequest* rq) {
    unsigned cs = rq->wValue >> 8;
    unsigned lung = rq->wLength;
    if (cs != UVC_VS_PROBE_CONTROL && cs != UVC_VS_COMMIT_CONTROL) { stallo(s); return; }
    struct uvc_streaming_control* c = cs == UVC_VS_PROBE_CONTROL ? &s->probe : &s->commit;
    uint8_t buf[64];
    memset(buf, 0, sizeof buf);
    switch (rq->bRequest) {
        case UVC_SET_CUR:
            s->ultimo_controllo = cs;
            rispondi(s, NULL, lung); // apre la fase dati: i byte arrivano con UVC_EVENT_DATA
            return;
        case UVC_GET_CUR:
        case UVC_GET_MIN:
        case UVC_GET_MAX:
        case UVC_GET_DEF: {
            struct uvc_streaming_control t = *c;
            if (rq->bRequest != UVC_GET_CUR) {
                memset(&t, 0, sizeof t);
                t.bFormatIndex = 1;
                t.bFrameIndex = 1;
                completa_probe(s, &t);
            }
            memcpy(buf, &t, sizeof t < sizeof buf ? sizeof t : sizeof buf);
            rispondi(s, buf, lung > LUNGHEZZA_CTRL ? LUNGHEZZA_CTRL : lung);
            return;
        }
        case UVC_GET_RES:
            rispondi(s, buf, lung > LUNGHEZZA_CTRL ? LUNGHEZZA_CTRL : lung);
            return;
        case UVC_GET_LEN:
            buf[0] = LUNGHEZZA_CTRL;
            rispondi(s, buf, 2);
            return;
        case UVC_GET_INFO:
            buf[0] = 3; // supporta GET e SET
            rispondi(s, buf, 1);
            return;
        default:
            stallo(s);
    }
}

static void richiesta_controllo(struct stato* s, const struct usb_ctrlrequest* rq) {
    unsigned unita = rq->wIndex >> 8, cs = rq->wValue >> 8;
    // Codice d'errore dell'ultima richiesta (UVC 1.5, 4.2.1.2): l'host lo chiede dopo uno stallo.
    if (unita == 0 && cs == UVC_VC_REQUEST_ERROR_CODE_CONTROL) {
        uint8_t b[2] = {rq->bRequest == UVC_GET_INFO ? 1 : s->errore_richiesta, 0};
        rispondi(s, b, rq->bRequest == UVC_GET_LEN ? 2 : 1);
        return;
    }
    // Nessun controllo di fotocamera / elaborazione (luminosita' ecc.): la webcam finta ne dichiara
    // zero in configfs (bmControls = 0) e per ogni richiesta residua si risponde con lo stallo.
    stallo(s);
}

static void evento_setup(struct stato* s, const struct usb_ctrlrequest* rq) {
    VLOG("SETUP tipo %02x richiesta %02x valore %04x indice %04x lunghezza %u", rq->bRequestType, rq->bRequest,
         rq->wValue, rq->wIndex, rq->wLength);
    if ((rq->bRequestType & USB_TYPE_MASK) != USB_TYPE_CLASS ||
        (rq->bRequestType & USB_RECIP_MASK) != USB_RECIP_INTERFACE) {
        stallo(s);
        return;
    }
    if ((rq->wIndex & 0xff) == UVC_STRING_STREAMING_IDX) richiesta_streaming(s, rq);
    else richiesta_controllo(s, rq);
}

static void evento_dati(struct stato* s, const struct uvc_request_data* d) {
    if (d->length <= 0) return;
    struct uvc_streaming_control t;
    memset(&t, 0, sizeof t);
    memcpy(&t, d->data, (size_t)d->length < sizeof t ? (size_t)d->length : sizeof t);
    if (s->ultimo_controllo == UVC_VS_PROBE_CONTROL) {
        completa_probe(s, &t);
        s->probe = t;
    } else if (s->ultimo_controllo == UVC_VS_COMMIT_CONTROL) {
        completa_probe(s, &t);
        s->commit = t;
        imposta_formato(s, &t);
    }
}

// ---- trasmissione ----------------------------------------------------------------------------------------
static void riempi(struct stato* s, int i, struct v4l2_buffer* b) {
    size_t n = 0;
    if (s->nfoto > 0) {
        struct foto* f = &s->foto[s->prossima++ % s->nfoto];
        n = f->n <= s->lunghezza_mappa[i] ? f->n : s->lunghezza_mappa[i];
        memcpy(s->mappe[i], f->dati, n);
    }
    b->bytesused = n;
}

static int avvia_trasmissione(struct stato* s) {
    struct v4l2_requestbuffers rb = {.count = NBUF, .type = V4L2_BUF_TYPE_VIDEO_OUTPUT, .memory = V4L2_MEMORY_MMAP};
    if (ioc(s->fd, VIDIOC_REQBUFS, &rb) < 0) { LOG("REQBUFS: %s", strerror(errno)); return -1; }
    if (rb.count > NBUF) rb.count = NBUF;
    for (unsigned i = 0; i < rb.count; i++) {
        struct v4l2_buffer b = {.index = i, .type = V4L2_BUF_TYPE_VIDEO_OUTPUT, .memory = V4L2_MEMORY_MMAP};
        if (ioc(s->fd, VIDIOC_QUERYBUF, &b) < 0) { LOG("QUERYBUF: %s", strerror(errno)); return -1; }
        s->lunghezza_mappa[i] = b.length;
        s->mappe[i] = mmap(NULL, b.length, PROT_READ | PROT_WRITE, MAP_SHARED, s->fd, b.m.offset);
        if (s->mappe[i] == MAP_FAILED) { LOG("mmap: %s", strerror(errno)); s->mappe[i] = NULL; return -1; }
        riempi(s, i, &b);
        if (ioc(s->fd, VIDIOC_QBUF, &b) < 0) { LOG("QBUF: %s", strerror(errno)); return -1; }
    }
    int tipo = V4L2_BUF_TYPE_VIDEO_OUTPUT;
    if (ioc(s->fd, VIDIOC_STREAMON, &tipo) < 0) { LOG("STREAMON: %s", strerror(errno)); return -1; }
    s->streaming = 1;
    struct itimerspec it = {0};
    long long ns = (long long)(s->intervallo ? s->intervallo : 333333) * 100;
    it.it_value.tv_sec = it.it_interval.tv_sec = ns / 1000000000LL;
    it.it_value.tv_nsec = it.it_interval.tv_nsec = ns % 1000000000LL;
    timerfd_settime(s->tfd, 0, &it, NULL);
    LOG("trasmissione avviata");
    return 0;
}

static void ferma_trasmissione(struct stato* s) {
    struct itimerspec zero = {0};
    timerfd_settime(s->tfd, 0, &zero, NULL);
    if (s->streaming) {
        int tipo = V4L2_BUF_TYPE_VIDEO_OUTPUT;
        ioc(s->fd, VIDIOC_STREAMOFF, &tipo);
        s->streaming = 0;
        LOG("trasmissione fermata");
    }
    for (int i = 0; i < NBUF; i++)
        if (s->mappe[i]) { munmap(s->mappe[i], s->lunghezza_mappa[i]); s->mappe[i] = NULL; }
    struct v4l2_requestbuffers rb = {.count = 0, .type = V4L2_BUF_TYPE_VIDEO_OUTPUT, .memory = V4L2_MEMORY_MMAP};
    ioc(s->fd, VIDIOC_REQBUFS, &rb);
}

static void tic(struct stato* s) {
    uint64_t n;
    if (read(s->tfd, &n, sizeof n) < 0 || !s->streaming) return;
    struct v4l2_buffer b = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT, .memory = V4L2_MEMORY_MMAP};
    if (ioc(s->fd, VIDIOC_DQBUF, &b) < 0) return; // nessun buffer finito: si salta un giro
    riempi(s, b.index, &b);
    if (ioc(s->fd, VIDIOC_QBUF, &b) < 0) VLOG("QBUF: %s", strerror(errno));
}

static void evento(struct stato* s) {
    struct v4l2_event ev;
    memset(&ev, 0, sizeof ev);
    if (ioc(s->fd, VIDIOC_DQEVENT, &ev) < 0) return;
    const struct uvc_event* ue = (const void*)&ev.u.data;
    switch (ev.type) {
        case UVC_EVENT_CONNECT: LOG("evento: CONNECT"); break;
        case UVC_EVENT_DISCONNECT: LOG("evento: DISCONNECT"); ferma_trasmissione(s); break;
        case UVC_EVENT_SETUP: evento_setup(s, &ue->req); break;
        case UVC_EVENT_DATA: evento_dati(s, &ue->data); break;
        case UVC_EVENT_STREAMON:
            LOG("evento: STREAMON");
            if (avvia_trasmissione(s) < 0) ferma_trasmissione(s);
            break;
        case UVC_EVENT_STREAMOFF: LOG("evento: STREAMOFF"); ferma_trasmissione(s); break;
        default: break;
    }
}

// ---- ricerca del nodo del gadget ---------------------------------------------------------------------------
static int trova_nodo(char* uscita, size_t n, int secondi) {
    for (int t = 0; t < secondi * 200 && !g_fine; t++) {
        for (int i = 0; i < 64; i++) {
            char p[96];
            snprintf(p, sizeof p, "/sys/class/video4linux/video%d/function_name", i);
            if (access(p, F_OK) == 0) { snprintf(uscita, n, "/dev/video%d", i); return 0; }
        }
        struct timespec ts = {0, 5 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }
    return -1;
}

int main(int argc, char** argv) {
    struct stato s;
    memset(&s, 0, sizeof s);
    const char* nodo = NULL;
    int secondi = 0;
    s.cartella = ".";
    for (int a = 1; a < argc; a++) {
        if (!strcmp(argv[a], "-d") && a + 1 < argc) nodo = argv[++a];
        else if (!strcmp(argv[a], "-i") && a + 1 < argc) s.cartella = argv[++a];
        else if (!strcmp(argv[a], "-t") && a + 1 < argc) secondi = atoi(argv[++a]);
        else if (!strcmp(argv[a], "-v")) g_verboso = 1;
        else { fprintf(stderr, "uso: %s -i <cartella> [-d /dev/videoN] [-t secondi] [-v]\n", argv[0]); return 2; }
    }
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = su_segnale;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    char trovato[32];
    if (!nodo) {
        if (trova_nodo(trovato, sizeof trovato, 30) < 0) { LOG("nessun nodo del gadget UVC entro 30 s"); return 1; }
        nodo = trovato;
    }
    s.fd = open(nodo, O_RDWR | O_NONBLOCK);
    if (s.fd < 0) { LOG("apertura di %s: %s", nodo, strerror(errno)); return 1; }
    for (unsigned t = UVC_EVENT_FIRST; t <= UVC_EVENT_LAST; t++) {
        struct v4l2_event_subscription sub = {.type = t};
        if (ioc(s.fd, VIDIOC_SUBSCRIBE_EVENT, &sub) < 0) { LOG("SUBSCRIBE_EVENT %u: %s", t, strerror(errno)); return 1; }
    }
    s.tfd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK);
    LOG("pronta su %s (cartella %s)", nodo, s.cartella);

    time_t fine = secondi > 0 ? time(NULL) + secondi : 0;
    while (!g_fine && (!fine || time(NULL) < fine)) {
        struct pollfd pf[2] = {{s.fd, POLLPRI, 0}, {s.tfd, POLLIN, 0}};
        int r = poll(pf, 2, 500);
        if (r < 0) { if (errno == EINTR) continue; break; }
        if (pf[0].revents & POLLPRI) evento(&s);
        if (pf[1].revents & POLLIN) tic(&s);
        if (pf[0].revents & (POLLERR | POLLNVAL | POLLHUP)) { LOG("il nodo %s e' sparito", nodo); break; }
    }
    ferma_trasmissione(&s);
    libera_foto(&s);
    close(s.fd);
    LOG("fine");
    return 0;
}
