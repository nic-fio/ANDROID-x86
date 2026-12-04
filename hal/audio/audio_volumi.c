/*
 * chuwi-audio-volumi: accende e porta a un livello sensato i comandi di uscita standard di ogni
 * scheda audio ALSA presente (binario 3-C, passo 3.3-a). Vedi hal/audio/LEGGIMI.md.
 *
 * Motivo: molte schede (HDA in particolare) partono con uscite mute o a volume zero, e l'HAL audio
 * di AOSP non tocca il mixer: il suono andrebbe nel vuoto. Il servizio imposta, per nome e per
 * tipo di controllo, soltanto i controlli di riproduzione piu' comuni:
 *   "<radice> Playback Switch"  (booleano)  -> acceso
 *   "<radice> Playback Volume"  (intero)    -> percentuale della scala, uguale per tutti i canali
 * con <radice> in: Master, Master Mono, Speaker, Headphone, PCM, Front, Line Out, Bass Speaker.
 * Non tocca i controlli di registrazione ne' i mixaggi del microfono (Mic, Capture, Line, ...), ne'
 * l'uscita digitale (IEC958): niente rientri del microfono, niente effetti collaterali.
 * Nessun nome di scheda o di modello: se un controllo non esiste lo salta.
 *
 * Funzionamento: parla direttamente col nodo /dev/snd/controlC<n> (ioctl di sound/asound.h, nessun
 * plugin di tinyalsa). Applica le impostazioni a ogni scheda gia' presente e poi resta in attesa
 * (inotify su /dev/snd) per quelle che compaiono dopo: il controller HDA completa il suo probe in
 * differita, le schede USB si collegano a caldo. Ogni scheda si imposta una volta sola per
 * apparizione del nodo. Con --una-volta applica alle schede presenti ed esce.
 */
#define LOG_TAG "chuwi-audio-volumi"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <log/log.h>
#include <poll.h>
#include <sound/asound.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/system_properties.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define MAX_SCHEDE 32
#define LIVELLO_DIGITALE 100 /* Master, PCM: volumi "digitali", al massimo */
#define LIVELLO_USCITA 90    /* Speaker, Headphone, ...: un poco sotto il massimo dell'amplificatore */

struct radice {
    const char *nome;
    int livello;
};

static const struct radice RADICI[] = {
    {"Master", LIVELLO_DIGITALE},
    {"Master Mono", LIVELLO_DIGITALE},
    {"PCM", LIVELLO_DIGITALE},
    {"Speaker", LIVELLO_USCITA},
    {"Headphone", LIVELLO_USCITA},
    {"Front", LIVELLO_USCITA},
    {"Line Out", LIVELLO_USCITA},
    {"Bass Speaker", LIVELLO_USCITA},
};

static int voci_prova; /* --una-volta: stampa anche su stdout */

/* registro di Android (logcat); con --una-volta anche su stdout. ATTENZIONE: nei primi secondi di avvio logd perde
 * i messaggi dei servizi: l'esito vero e' nella proprieta' vendor.chuwi.audio.volumi (vedi pubblica()) */
#define DIRE(...)                       \
    do {                                \
        ALOGI(__VA_ARGS__);             \
        if (voci_prova) {               \
            printf(__VA_ARGS__);        \
            printf("\n");               \
        }                               \
    } while (0)

/* Esito per scheda, pubblicato nella proprieta' vendor.chuwi.audio.volumi: "<scheda>:<scritti>/<confermati>" per ogni scheda,
 * separate da spazio (es. "0:2/2"): scritti = comandi impostati, confermati = quelli che la rilettura ha trovato al valore
 * scritto. E' la fonte che usa la prova (logcat perde i messaggi dei primi secondi). */
static int esito_scritti[MAX_SCHEDE], esito_confermati[MAX_SCHEDE];
static char esito_presente[MAX_SCHEDE];

static void pubblica(void) {
    char val[PROP_VALUE_MAX];
    size_t l = 0;
    val[0] = '\0';
    for (int n = 0; n < MAX_SCHEDE && l + 24 < sizeof(val); n++) {
        if (!esito_presente[n]) continue;
        l += (size_t)snprintf(val + l, sizeof(val) - l, "%s%d:%d/%d", l ? " " : "", n, esito_scritti[n], esito_confermati[n]);
    }
    if (!val[0]) return;
    if (__system_property_set("vendor.chuwi.audio.volumi", val) < 0) ALOGW("proprieta' vendor.chuwi.audio.volumi non scritta");
}

/* Se "nome" e' "<radice> <suffisso>" con radice conosciuta restituisce il livello (0..100), altrimenti -1. */
static int livello_per(const char *nome, const char *suffisso) {
    size_t ln = strlen(nome), ls = strlen(suffisso);
    if (ln <= ls + 1 || strcmp(nome + ln - ls, suffisso) != 0 || nome[ln - ls - 1] != ' ') return -1;
    size_t lr = ln - ls - 1;
    for (size_t i = 0; i < sizeof(RADICI) / sizeof(RADICI[0]); i++) {
        if (strlen(RADICI[i].nome) == lr && strncasecmp(nome, RADICI[i].nome, lr) == 0)
            return RADICI[i].livello;
    }
    return -1;
}

/* Imposta un controllo; restituisce 1 se l'ha scritto, 0 se non applicabile, -1 se errore. */
static int imposta(int fd, unsigned int numid, int scheda, int *confermato) {
    struct snd_ctl_elem_info info;
    memset(&info, 0, sizeof(info));
    info.id.numid = numid;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &info) < 0) return -1;
    if (!(info.access & SNDRV_CTL_ELEM_ACCESS_WRITE) || (info.access & SNDRV_CTL_ELEM_ACCESS_INACTIVE) ||
        info.count == 0 || info.count > 128)
        return 0;
    const char *nome = (const char *)info.id.name;

    long valore;
    int percento;
    if (info.type == SNDRV_CTL_ELEM_TYPE_BOOLEAN) {
        if (livello_per(nome, "Playback Switch") < 0) return 0;
        valore = 1;
        percento = -1;
    } else if (info.type == SNDRV_CTL_ELEM_TYPE_INTEGER) {
        percento = livello_per(nome, "Playback Volume");
        if (percento < 0) return 0;
        long min = info.value.integer.min, max = info.value.integer.max;
        if (max <= min) return 0;
        valore = min + ((max - min) * percento + 50) / 100;
    } else {
        return 0;
    }

    struct snd_ctl_elem_value v;
    memset(&v, 0, sizeof(v));
    v.id.numid = numid;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_READ, &v) < 0) return -1;
    for (unsigned int i = 0; i < info.count; i++) v.value.integer.value[i] = valore;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_WRITE, &v) < 0) return -1;

    /* rilettura: un controllo puo' arrotondare, o rifiutare in silenzio */
    struct snd_ctl_elem_value r;
    memset(&r, 0, sizeof(r));
    r.id.numid = numid;
    long letto = -1;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_READ, &r) == 0) letto = r.value.integer.value[0];
    if (letto == valore) (*confermato)++;
    if (percento < 0)
        DIRE("scheda %d: \"%s\" = acceso%s", scheda, nome, letto == valore ? "" : " (NON confermato alla rilettura)");
    else
        DIRE("scheda %d: \"%s\" = %d%% (%ld nella scala %ld..%ld, letto %ld)", scheda, nome, percento, valore,
             (long)info.value.integer.min, (long)info.value.integer.max, letto);
    return 1;
}

/* Applica le impostazioni alla scheda <n>; restituisce il numero di controlli scritti, -1 se il nodo non si apre. */
static int applica_scheda(int n) {
    char percorso[64];
    snprintf(percorso, sizeof(percorso), "/dev/snd/controlC%d", n);
    int fd = -1;
    /* ueventd crea il nodo e solo dopo ne fissa proprietario, permessi ed etichetta: si riprova */
    for (int t = 0; t < 25; t++) {
        fd = open(percorso, O_RDWR | O_CLOEXEC);
        if (fd >= 0 || (errno != EACCES && errno != ENOENT && errno != EPERM)) break;
        usleep(200 * 1000);
    }
    if (fd < 0) {
        ALOGE("scheda %d: impossibile aprire %s: %s", n, percorso, strerror(errno));
        return -1;
    }

    struct snd_ctl_elem_id *ids = NULL;
    int scritti = 0, confermati = 0;
    for (int giro = 0; giro < 3; giro++) {
        struct snd_ctl_elem_list lista;
        memset(&lista, 0, sizeof(lista));
        if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &lista) < 0) break;
        if (lista.count == 0) break;
        free(ids);
        ids = calloc(lista.count, sizeof(*ids));
        if (!ids) break;
        lista.space = lista.count;
        lista.pids = ids;
        if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_LIST, &lista) < 0) break;
        if (lista.used < lista.count) continue; /* cambiata nel frattempo: si rilegge */
        for (unsigned int i = 0; i < lista.used; i++) {
            int r = imposta(fd, ids[i].numid, n, &confermati);
            if (r > 0) scritti++;
            else if (r < 0) ALOGW("scheda %d: controllo %u non impostabile: %s", n, ids[i].numid, strerror(errno));
        }
        break;
    }
    free(ids);
    close(fd);
    DIRE("scheda %d: %d controlli impostati (%d confermati)", n, scritti, confermati);
    esito_scritti[n] = scritti;
    esito_confermati[n] = confermati;
    esito_presente[n] = 1;
    pubblica();
    return scritti;
}

static void applica_presenti(void) {
    DIR *d = opendir("/dev/snd");
    if (!d) {
        DIRE("/dev/snd non si apre: %s", strerror(errno));
        return;
    }
    int trovate = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        int n;
        char c;
        if (sscanf(e->d_name, "controlC%d%c", &n, &c) == 1 && n >= 0 && n < MAX_SCHEDE) {
            trovate++;
            applica_scheda(n);
        }
    }
    closedir(d);
    DIRE("schede presenti all'avvio: %d", trovate);
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "--una-volta") == 0) {
        voci_prova = 1;
        applica_presenti();
        return 0;
    }

    int ino = inotify_init1(IN_CLOEXEC);
    if (ino < 0) {
        ALOGE("inotify_init1: %s", strerror(errno));
        return 1;
    }
    int wd_snd = -1;
    int wd_dev = -1;
    char buf[4096] __attribute__((aligned(__alignof__(struct inotify_event))));
    for (;;) {
        if (wd_snd < 0) {
            /* prima il controllo, poi le schede gia' presenti: nessuna si perde fra le due cose */
            wd_snd = inotify_add_watch(ino, "/dev/snd", IN_CREATE | IN_DELETE);
            if (wd_snd >= 0) {
                applica_presenti();
            } else if (wd_dev < 0) {
                /* /dev/snd nasce quando compare la prima scheda (ueventd): si aspetta la sua creazione */
                wd_dev = inotify_add_watch(ino, "/dev", IN_CREATE);
                if (wd_dev < 0) {
                    ALOGE("inotify_add_watch /dev: %s", strerror(errno));
                    return 1;
                }
                if (access("/dev/snd", F_OK) == 0) continue; /* nata fra il tentativo e il controllo */
            }
        }
        ssize_t len = read(ino, buf, sizeof(buf));
        if (len < 0) {
            if (errno == EINTR) continue;
            ALOGE("read inotify: %s", strerror(errno));
            return 1;
        }
        for (char *p = buf; p < buf + len;) {
            const struct inotify_event *ev = (const struct inotify_event *)p;
            p += sizeof(*ev) + ev->len;
            if (ev->wd == wd_dev) {
                if (ev->len && strcmp(ev->name, "snd") == 0) {
                    inotify_rm_watch(ino, wd_dev);
                    wd_dev = -1;
                    wd_snd = -1; /* si riprova col controllo su /dev/snd */
                }
            } else if (ev->wd == wd_snd) {
                if (ev->mask & IN_IGNORED) {
                    wd_snd = -1;
                    continue;
                }
                int n;
                char c;
                if ((ev->mask & IN_CREATE) && ev->len && sscanf(ev->name, "controlC%d%c", &n, &c) == 1 && n >= 0 &&
                    n < MAX_SCHEDE)
                    applica_scheda(n);
            }
        }
    }
}
