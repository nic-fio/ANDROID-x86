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
 * Non tocca i mixaggi del microfono verso le uscite ("Mic Playback ...": sarebbe un rientro, il microfono
 * si sentirebbe negli altoparlanti), ne' l'uscita digitale (IEC958).
 *
 * Ingresso (microfono): schede come l'HDA partono con la registrazione muta e a guadagno minimo, e l'HAL
 * audio di AOSP non tocca il mixer: AudioRecord leggerebbe silenzio. Per nome e tipo:
 *   "Capture Switch" / "<x> Capture Switch"   (booleano)    -> acceso
 *   "Capture Volume" / "<x> Capture Volume"   (intero)      -> LIVELLO_REGISTRAZIONE
 *   "<x Mic> Boost Volume"                    (intero)      -> LIVELLO_MIC_BOOST (Internal Mic Boost, Mic Boost, ...)
 *   "Input Source" / "Capture Source"         (enumerato)   -> la voce "Internal Mic", altrimenti la prima "Mic"
 * Il passaggio fra microfono incorporato e microfono delle cuffie lo fa il kernel (modo automatico del driver
 * HDA generico: nessun "Input Source" sulle macchine come il Chuwi); questo servizio non segue il jack.
 * Nessun nome di scheda o di modello: se un controllo non esiste lo salta.
 *
 * Funzionamento: parla direttamente col nodo /dev/snd/controlC<n> (ioctl di sound/asound.h, nessun
 * plugin di tinyalsa). Applica le impostazioni a ogni scheda gia' presente e poi resta in attesa
 * (inotify su /dev/snd) per quelle che compaiono dopo: il controller HDA completa il suo probe in
 * differita, le schede USB si collegano a caldo. Ogni scheda si imposta una volta sola per
 * apparizione del nodo. Con --una-volta applica alle schede presenti ed esce.
 */
#define _GNU_SOURCE /* strcasestr */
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
#define LIVELLO_REGISTRAZIONE 75 /* Capture Volume: margine prima di saturare */
#define LIVELLO_MIC_BOOST 0      /* "Mic Boost" a zero: sul Chuwi (microfono digitale) +20 dB saturano, solo crepitii (prova del 2026-12-04) */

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
/* Stessa cosa per i comandi d'ingresso (registrazione), proprieta' vendor.chuwi.audio.ingresso */
static int ingresso_scritti[MAX_SCHEDE], ingresso_confermati[MAX_SCHEDE];

struct conti {
    int scritti[2], confermati[2]; /* indice 0 = uscita, 1 = ingresso */
};

static void pubblica_una(const char *nome, const int *scritti, const int *confermati) {
    char val[PROP_VALUE_MAX];
    size_t l = 0;
    val[0] = '\0';
    for (int n = 0; n < MAX_SCHEDE && l + 24 < sizeof(val); n++) {
        if (!esito_presente[n]) continue;
        l += (size_t)snprintf(val + l, sizeof(val) - l, "%s%d:%d/%d", l ? " " : "", n, scritti[n], confermati[n]);
    }
    if (!val[0]) return;
    if (__system_property_set(nome, val) < 0) ALOGW("proprieta' %s non scritta", nome);
}

static void pubblica(void) {
    pubblica_una("vendor.chuwi.audio.volumi", esito_scritti, esito_confermati);
    pubblica_una("vendor.chuwi.audio.ingresso", ingresso_scritti, ingresso_confermati);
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

/* Vero se "nome" e' "<suffisso>" oppure "<qualcosa> <suffisso>" (maiuscole indifferenti). */
static int finisce_con(const char *nome, const char *suffisso) {
    size_t ln = strlen(nome), ls = strlen(suffisso);
    if (ln < ls || strcasecmp(nome + ln - ls, suffisso) != 0) return 0;
    return ln == ls || nome[ln - ls - 1] == ' ';
}

/* Vero se "nome" contiene la parola "Mic" (Mic, Internal Mic, Headset Mic, ...). */
static int parla_di_mic(const char *nome) {
    return strcasestr(nome, "mic") != NULL;
}

/* Sceglie la voce di un selettore d'ingresso ("Input Source", "Capture Source"): "Internal Mic" se c'e', altrimenti la
 * prima che parla di microfono. Restituisce l'indice, o -1 se non ce n'e' nessuna (il selettore resta com'e'). */
static int voce_microfono(int fd, unsigned int numid, unsigned int voci, const char **scelta_nome, char *nome_voce) {
    int scelta = -1;
    for (unsigned int i = 0; i < voci && i < 64; i++) {
        struct snd_ctl_elem_info e;
        memset(&e, 0, sizeof(e));
        e.id.numid = numid;
        e.value.enumerated.item = i;
        if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &e) < 0) continue;
        const char *n = e.value.enumerated.name;
        if (strcasestr(n, "internal mic") != NULL || strcasestr(n, "int mic") != NULL) {
            snprintf(nome_voce, 64, "%s", n);
            *scelta_nome = nome_voce;
            return (int)i;
        }
        if (scelta < 0 && parla_di_mic(n)) {
            scelta = (int)i;
            snprintf(nome_voce, 64, "%s", n);
            *scelta_nome = nome_voce;
        }
    }
    return scelta;
}

/* Imposta un controllo (uscita o ingresso); restituisce 1 se l'ha scritto, 0 se non applicabile, -1 se errore. */
static int imposta(int fd, unsigned int numid, int scheda, struct conti *c) {
    struct snd_ctl_elem_info info;
    memset(&info, 0, sizeof(info));
    info.id.numid = numid;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_INFO, &info) < 0) return -1;
    if (!(info.access & SNDRV_CTL_ELEM_ACCESS_WRITE) || (info.access & SNDRV_CTL_ELEM_ACCESS_INACTIVE) ||
        info.count == 0 || info.count > 128)
        return 0;
    const char *nome = (const char *)info.id.name;

    long valore;
    int percento = -1;
    int ingresso = 0;
    char nome_voce[64] = "";
    const char *voce = NULL;
    if (info.type == SNDRV_CTL_ELEM_TYPE_BOOLEAN) {
        if (livello_per(nome, "Playback Switch") >= 0) {
            valore = 1;
        } else if (finisce_con(nome, "Capture Switch")) {
            valore = 1;
            ingresso = 1;
        } else {
            return 0;
        }
    } else if (info.type == SNDRV_CTL_ELEM_TYPE_INTEGER) {
        percento = livello_per(nome, "Playback Volume");
        if (percento < 0) {
            if (finisce_con(nome, "Capture Volume")) percento = LIVELLO_REGISTRAZIONE;
            else if (finisce_con(nome, "Boost Volume") && parla_di_mic(nome)) percento = LIVELLO_MIC_BOOST;
            else return 0;
            ingresso = 1;
        }
        long min = info.value.integer.min, max = info.value.integer.max;
        if (max <= min) return 0;
        valore = min + ((max - min) * percento + 50) / 100;
    } else if (info.type == SNDRV_CTL_ELEM_TYPE_ENUMERATED) {
        if (strcasecmp(nome, "Input Source") != 0 && strcasecmp(nome, "Capture Source") != 0 &&
            !finisce_con(nome, "Capture Source"))
            return 0;
        valore = voce_microfono(fd, numid, info.value.enumerated.items, &voce, nome_voce);
        if (valore < 0) return 0;
        ingresso = 1;
    } else {
        return 0;
    }

    struct snd_ctl_elem_value v;
    memset(&v, 0, sizeof(v));
    v.id.numid = numid;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_READ, &v) < 0) return -1;
    for (unsigned int i = 0; i < info.count; i++) {
        if (info.type == SNDRV_CTL_ELEM_TYPE_ENUMERATED) v.value.enumerated.item[i] = (unsigned int)valore;
        else v.value.integer.value[i] = valore;
    }
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_WRITE, &v) < 0) return -1;

    /* rilettura: un controllo puo' arrotondare, o rifiutare in silenzio */
    struct snd_ctl_elem_value r;
    memset(&r, 0, sizeof(r));
    r.id.numid = numid;
    long letto = -1;
    if (ioctl(fd, SNDRV_CTL_IOCTL_ELEM_READ, &r) == 0)
        letto = info.type == SNDRV_CTL_ELEM_TYPE_ENUMERATED ? (long)r.value.enumerated.item[0] : r.value.integer.value[0];
    c->scritti[ingresso]++;
    if (letto == valore) c->confermati[ingresso]++;
    if (voce)
        DIRE("scheda %d: \"%s\" = \"%s\" (voce %ld, letto %ld)", scheda, nome, voce, valore, letto);
    else if (info.type == SNDRV_CTL_ELEM_TYPE_BOOLEAN)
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
    struct conti c;
    memset(&c, 0, sizeof(c));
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
            int r = imposta(fd, ids[i].numid, n, &c);
            if (r < 0) ALOGW("scheda %d: controllo %u non impostabile: %s", n, ids[i].numid, strerror(errno));
        }
        break;
    }
    free(ids);
    close(fd);
    DIRE("scheda %d: %d controlli d'uscita impostati (%d confermati), %d d'ingresso (%d confermati)", n, c.scritti[0],
         c.confermati[0], c.scritti[1], c.confermati[1]);
    esito_scritti[n] = c.scritti[0];
    esito_confermati[n] = c.confermati[0];
    ingresso_scritti[n] = c.scritti[1];
    ingresso_confermati[n] = c.confermati[1];
    esito_presente[n] = 1;
    pubblica();
    return c.scritti[0] + c.scritti[1];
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
