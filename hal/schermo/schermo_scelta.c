/*
 * chuwi-schermo-scelta: sceglie all'avvio densita' e orientamento di base dello schermo
 * (binario 2-E, fase 2.5). Vedi hal/schermo/LEGGIMI.md.
 *
 * Legge dal kernel DRM (ioctl su /dev/dri/cardN: la stessa fonte di drm_hwcomposer) i
 * connettori collegati: tipo, modo preferito, dimensioni fisiche dichiarate (mm_width e
 * mm_height, ricavate dall'EDID o dal pannello) e la proprieta' "panel orientation". Imposta le
 * proprieta' vendor.chuwi.schermo.* che chuwi-schermo-scelta.rc copia in ro.sf.lcd_density,
 * ro.surface_flinger.primary_display_orientation e debug.sf.ignore_hwc_physical_display_orientation.
 * Nessun valore dipende dal modello.
 *
 * Schermo primario: il primo connettore collegato e di tipo interno (LVDS, eDP, DSI, DPI, SPI,
 * Virtual, sconosciuto: lo stesso elenco di drm_hwcomposer, DrmConnector::IsInternal); se non ce
 * ne sono, il primo collegato di qualunque tipo. Per i soli schermi interni SurfaceFlinger usa
 * ro.sf.lcd_density: gli esterni li calcola da solo il framework dai dpi dichiarati.
 *
 * Densita':
 *  1. dpi fisici = larghezza in pixel / larghezza in pollici (mm_width). Sono "plausibili" fra
 *     70 e 800 dpi e, se e' dichiarata anche mm_height, se i due assi non divergono oltre il 35%
 *     (l'EDID di alcuni schermi porta valori di comodo, per esempio 16x9 cm).
 *  2. dpi plausibili: si sceglie il valore standard di Android piu' vicino (120, 160, 213, 240,
 *     280, 320, 360, 400, 420, 440, 480, 560, 640; distanza in scala logaritmica) dopo aver
 *     alzato i dpi del 6%: a parita' di distanza vince il valore piu' grande, perche' su un
 *     tablet scritte e pulsanti troppo piccoli sono un difetto peggiore di quelli un poco
 *     grandi. Minimo 160 (un monitor da scrivania da 92 dpi non scende a 120).
 *  3. dpi non plausibili o misure non dichiarate (mm_width = 0: virtio-gpu senza EDID, schermi di
 *     base): ripiego dalla risoluzione, con l'ipotesi di un lato corto di 800 dp: densita' =
 *     160 * lato_corto / 800, valore standard piu' vicino, fra 160 e 320.
 *  4. nessuno schermo collegato (nemmeno dopo l'attesa): 160.
 *
 * Orientamento di base (SurfaceFlinger, installOrientation): un pannello verticale di natura
 * (altezza > larghezza) di uno schermo interno deve comparire dritto in orizzontale come su un
 * tablet.
 *  - se il kernel dichiara un "panel orientation" diverso da Normal (VBT, tabella dei modelli di
 *    drm_panel_orientation_quirks.c, video=...:panel_orientation=) drm_hwcomposer lo passa a
 *    SurfaceFlinger (RIGHT_UP -> installOrientation 90, LEFT_UP -> 270, BOTTOM_UP -> 180) e qui non si
 *    tocca nulla (ORIENTATION_0, la proprieta' di SurfaceFlinger che ignora il valore di
 *    drm_hwcomposer resta spenta);
 *  - se il kernel non dichiara nulla, OPPURE dichiara "Normal" (i915 espone la proprieta' con valore
 *    Normal anche quando non sa nulla del pannello: un pannello interno verticale di natura
 *    dichiarato Normal e' il caso normale dei tablet, e si tratta come non dichiarato), ripiego:
 *    rotazione di 90 gradi (o il valore di androidboot.chuwi.rotazione=0|90|180|270 sulla riga di
 *    comando, se c'e'), e si accende debug.sf.ignore_hwc_physical_display_orientation perche'
 *    SurfaceFlinger legga la nostra proprieta' al posto di quella (Normal) di drm_hwcomposer. Il
 *    ripiego a 90 ha lo stesso verso di RIGHT_UP (la voce piu' diffusa fra i tablet con pannello
 *    verticale); il verso giusto (90 o 270) dipende da come e' montato il pannello e non e'
 *    ricavabile dai dati dichiarati: si corregge con il parametro del kernel o con la voce del
 *    modello nel kernel, senza ricompilare Android. Un pannello orizzontale o esterno non si ruota.
 *  - androidboot.chuwi.rotazione ha la precedenza su tutto (anche sui pannelli orizzontali).
 * Il tocco segue la rotazione di installazione per ogni touchscreen diretto: lo compone il
 * framework (patch-aosp/tocco: TouchInputMapper somma installOrientation del display alla
 * rotazione del dispositivo); qui non serve altro.
 *
 * Attesa: si aspetta un connettore collegato (al piu' 6 s); poi si rilegge finche' due letture di
 * fila di TUTTI i connettori collegati di tutte le schede sono identiche (nomi, modi, misure,
 * orientamento: i driver completano EDID e proprieta' dopo il primo hotplug), al piu' 2 s. Il
 * servizio gira in init, prima di tutto cio' che usa lo schermo (zygote, SurfaceFlinger,
 * drm_hwcomposer): il compositore parte con i connettori gia' stabili.
 *
 * Prova fuori da Android: compilato con -DCHUWI_PROVA (prima di tutto con --logica, che esegue la
 * tabella dei casi sulle funzioni di decisione e stampa "LOGICA: SI/NO"; poi a mano nel guest di
 * QEMU) stampa le proprieta' su stdout invece di impostarle. Il binario di Android non contiene
 * questo ramo. Opzioni: --attesa-ms N (attesa massima di un connettore collegato, 6000),
 * --rotazione GRADI (come androidboot.chuwi.rotazione, solo in prova).
 *
 * Uscita: sempre 0 (init non deve bloccarsi); vendor.chuwi.schermo.pronto=1 alla fine.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#include <drm/drm.h>
#include <drm/drm_mode.h>

#ifndef CHUWI_PROVA
#include <android/log.h>
#include <sys/system_properties.h>
#endif

#define ATTESA_PREDEFINITA_MS 6000
#define ASSESTAMENTO_MS 300
#define ASSESTAMENTO_MAX_MS 2000
#define ORIENTAMENTO_KERNEL_NORMAL 0 /* DRM_MODE_PANEL_ORIENTATION_NORMAL (valore dell'enum della proprieta') */
#define PASSO_MS 100
#define MAX_SCHEDE 16
#define CONNETTORE_COLLEGATO 1 /* drm_mode_get_connector.connection (DRM_MODE_CONNECTED di libdrm) */
#define MAX_PROPRIETA 64

#define DENSITA_FALLBACK 160
#define DPI_MIN_PLAUSIBILE 70.0
#define DPI_MAX_PLAUSIBILE 800.0
#define DIVERGENZA_ASSI_MAX 0.35
#define SPINTA_SU 1.06
#define DENSITA_MIN_MISURATA 160
#define DENSITA_MIN_RIPIEGO 160
#define DENSITA_MAX_RIPIEGO 320
#define LATO_CORTO_DP 800.0

static const int densita_standard[] = {120, 160, 213, 240, 280, 320, 360, 400, 420, 440, 480, 560, 640};
#define N_STANDARD ((int)(sizeof densita_standard / sizeof densita_standard[0]))

struct schermo {
    int trovato;
    char nome[40];      /* es. "card0-DSI-1" */
    uint32_t tipo;      /* DRM_MODE_CONNECTOR_* */
    int interno;
    int largh_px, alt_px;
    int mm_l, mm_a;
    int ha_orientamento; /* "panel orientation" dichiarata dal kernel */
    int orientamento_kernel;
    unsigned long firma; /* impronta di tutti i connettori collegati di tutte le schede */
};

static int prova_stampa; /* stampa invece di impostare le proprieta' */

/* ---------- uscita: proprieta' e registro ---------- */

static void registro(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void registro(const char *fmt, ...)
{
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
#ifndef CHUWI_PROVA
    __android_log_print(ANDROID_LOG_INFO, "chuwi-schermo", "%s", buf);
#else
    fprintf(stderr, "chuwi-schermo: %s\n", buf);
#endif
}

static void imposta(const char *chiave, const char *valore)
{
    char nome[64];
    snprintf(nome, sizeof nome, "vendor.chuwi.schermo.%s", chiave);
#ifdef CHUWI_PROVA
    (void)prova_stampa;
    printf("%s=%s\n", nome, valore);
#else
    if (prova_stampa)
        printf("%s=%s\n", nome, valore);
    else if (__system_property_set(nome, valore) != 0)
        registro("impossibile impostare %s", nome);
#endif
}

static void imposta_int(const char *chiave, int valore)
{
    char v[16];
    snprintf(v, sizeof v, "%d", valore);
    imposta(chiave, v);
}

/* ---------- decisioni (funzioni pure, provate da --logica) ---------- */

/* Valore standard di Android piu' vicino a "dpi" (scala logaritmica) fra min e max; con
 * spinta > 1 i dpi vengono prima moltiplicati (a distanza uguale vince il valore piu' grande). */
static int densita_vicina(double dpi, double spinta, int minimo, int massimo)
{
    int meglio = densita_standard[0];
    double dmeglio = -1;
    double x = dpi * spinta;
    for (int i = 0; i < N_STANDARD; i++) {
        int d = densita_standard[i];
        if (d < minimo || d > massimo)
            continue;
        double dist = x > d ? x / d : d / x;
        if (dmeglio < 0 || dist < dmeglio - 1e-9 ||
            (dist < dmeglio + 1e-9 && d > meglio)) {
            dmeglio = dist;
            meglio = d;
        }
    }
    if (dmeglio < 0) /* nessun valore nell'intervallo (non dovrebbe succedere) */
        return minimo;
    return meglio;
}

/* dpi fisici da risoluzione e misure dichiarate; 0 se mancano o non sono plausibili. */
static double dpi_fisici(int largh_px, int alt_px, int mm_l, int mm_a)
{
    if (largh_px <= 0 || alt_px <= 0 || mm_l <= 0)
        return 0;
    double dx = largh_px * 25.4 / mm_l;
    if (dx < DPI_MIN_PLAUSIBILE || dx > DPI_MAX_PLAUSIBILE)
        return 0;
    if (mm_a > 0) {
        double dy = alt_px * 25.4 / mm_a;
        if (dy < DPI_MIN_PLAUSIBILE || dy > DPI_MAX_PLAUSIBILE)
            return 0;
        double r = dy > dx ? dy / dx : dx / dy;
        if (r - 1.0 > DIVERGENZA_ASSI_MAX)
            return 0;
    }
    return dx;
}

/* Densita' scelta; *origine = "misure" (dai dati dichiarati) o "ripiego" (dalla risoluzione). */
static int scegli_densita(int largh_px, int alt_px, int mm_l, int mm_a, const char **origine)
{
    double dpi = dpi_fisici(largh_px, alt_px, mm_l, mm_a);
    if (dpi > 0) {
        *origine = "misure";
        return densita_vicina(dpi, SPINTA_SU, DENSITA_MIN_MISURATA, 640);
    }
    *origine = "ripiego";
    if (largh_px <= 0 || alt_px <= 0)
        return DENSITA_FALLBACK;
    int corto = largh_px < alt_px ? largh_px : alt_px;
    return densita_vicina(160.0 * corto / LATO_CORTO_DP, 1.0, DENSITA_MIN_RIPIEGO, DENSITA_MAX_RIPIEGO);
}

static const char *nome_orientamento(int gradi)
{
    switch (gradi) {
    case 90:
        return "ORIENTATION_90";
    case 180:
        return "ORIENTATION_180";
    case 270:
        return "ORIENTATION_270";
    default:
        return "ORIENTATION_0";
    }
}

/* Orientamento di base. rotazione_forzata: -1 se non c'e', altrimenti 0/90/180/270.
 * Restituisce i gradi per la proprieta' di SurfaceFlinger; *ignora_hwc = 1 se SurfaceFlinger deve
 * ignorare quella di drm_hwcomposer; *motivo spiega la scelta. */
static int scegli_orientamento(const struct schermo *s, int rotazione_forzata, int *ignora_hwc,
                               const char **motivo)
{
    *ignora_hwc = 0;
    if (rotazione_forzata >= 0) {
        *ignora_hwc = 1;
        *motivo = "forzata dalla riga di comando";
        return rotazione_forzata;
    }
    if (!s->trovato || s->alt_px <= s->largh_px || !s->interno) {
        *motivo = s->trovato && s->alt_px > s->largh_px ? "verticale ma non interno: nessuna rotazione"
                                                         : "orizzontale o assente";
        return 0;
    }
    if (s->ha_orientamento && s->orientamento_kernel != ORIENTAMENTO_KERNEL_NORMAL) {
        *motivo = "dichiarata dal kernel (la passa drm_hwcomposer)";
        return 0;
    }
    *ignora_hwc = 1;
    *motivo = s->ha_orientamento
        ? "pannello interno verticale dichiarato Normal dal kernel: trattato come non dichiarato, ripiego a 90"
        : "pannello interno verticale senza orientamento dichiarato: ripiego a 90";
    return 90;
}

/* ---------- lettura di DRM ---------- */

static long ora_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static int interno(uint32_t tipo)
{
    return tipo == DRM_MODE_CONNECTOR_Unknown || tipo == DRM_MODE_CONNECTOR_LVDS ||
           tipo == DRM_MODE_CONNECTOR_eDP || tipo == DRM_MODE_CONNECTOR_VIRTUAL ||
           tipo == DRM_MODE_CONNECTOR_DSI || tipo == DRM_MODE_CONNECTOR_DPI ||
           tipo == DRM_MODE_CONNECTOR_SPI;
}

static const char *nome_tipo(uint32_t tipo)
{
    static const char *nomi[] = {"Unknown", "VGA", "DVI-I", "DVI-D", "DVI-A", "Composite", "SVIDEO",
                                 "LVDS", "Component", "DIN", "DP", "HDMI-A", "HDMI-B", "TV", "eDP",
                                 "Virtual", "DSI", "DPI", "Writeback", "SPI", "USB"};
    return tipo < sizeof nomi / sizeof nomi[0] ? nomi[tipo] : "Unknown";
}

/* Legge un connettore: false se non e' collegato o non ha modi. */
static int leggi_connettore(int fd, int scheda, uint32_t id, struct schermo *s)
{
    struct drm_mode_get_connector c;
    struct drm_mode_modeinfo *modi = NULL;
    uint32_t *prop = NULL;
    uint64_t *valori = NULL;
    int ok = 0;

    memset(&c, 0, sizeof c);
    c.connector_id = id;
    if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) != 0)
        return 0;
    if (c.connection != CONNETTORE_COLLEGATO || c.count_modes == 0)
        return 0;
    /* seconda chiamata con i buffer (come libdrm); il numero di modi o proprieta' puo' cambiare
     * fra le due: si riprova con le dimensioni nuove, poche volte */
    for (int giro = 0; giro < 4; giro++) {
        uint32_t nm = c.count_modes, np = c.count_props;
        free(modi); free(prop); free(valori);
        modi = calloc(nm ? nm : 1, sizeof *modi);
        prop = calloc(np ? np : 1, sizeof *prop);
        valori = calloc(np ? np : 1, sizeof *valori);
        if (!modi || !prop || !valori)
            goto fine;
        memset(&c, 0, sizeof c);
        c.connector_id = id;
        c.count_modes = nm;
        c.modes_ptr = (uintptr_t)modi;
        c.count_props = np;
        c.props_ptr = (uintptr_t)prop;
        c.prop_values_ptr = (uintptr_t)valori;
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) != 0)
            goto fine;
        if (c.count_modes <= nm && c.count_props <= np)
            break;
    }
    if (c.connection != CONNETTORE_COLLEGATO || c.count_modes == 0 || c.count_modes > 4096)
        goto fine;

    int scelto = 0;
    for (uint32_t i = 0; i < c.count_modes; i++)
        if (modi[i].type & DRM_MODE_TYPE_PREFERRED) {
            scelto = (int)i;
            break;
        }
    memset(s, 0, sizeof *s);
    s->trovato = 1;
    s->tipo = c.connector_type;
    s->interno = interno(c.connector_type);
    s->largh_px = modi[scelto].hdisplay;
    s->alt_px = modi[scelto].vdisplay;
    s->mm_l = (int)c.mm_width;
    s->mm_a = (int)c.mm_height;
    snprintf(s->nome, sizeof s->nome, "card%d-%s-%u", scheda, nome_tipo(c.connector_type),
             c.connector_type_id);

    for (uint32_t i = 0; i < c.count_props; i++) {
        struct drm_mode_get_property p;
        memset(&p, 0, sizeof p);
        p.prop_id = prop[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETPROPERTY, &p) != 0)
            continue;
        if (strcmp(p.name, "panel orientation") == 0) {
            s->ha_orientamento = 1;
            s->orientamento_kernel = (int)valori[i];
            break;
        }
    }
    /* impronta del connettore (FNV-1a su nome, modo scelto, numero di modi, misure, orientamento) */
    {
        unsigned long h = 1469598103934665603UL;
        const char *n = s->nome;
        for (; *n; n++)
            h = (h ^ (unsigned char)*n) * 1099511628211UL;
        int campi[] = {s->largh_px, s->alt_px, (int)c.count_modes, s->mm_l, s->mm_a,
                       s->ha_orientamento, s->orientamento_kernel};
        for (size_t k = 0; k < sizeof campi / sizeof campi[0]; k++)
            h = (h ^ (unsigned long)(unsigned int)campi[k]) * 1099511628211UL;
        s->firma = h;
    }
    ok = 1;
fine:
    free(modi); free(prop); free(valori);
    return ok;
}

/* Cerca lo schermo primario in tutte le schede DRM presenti. */
static int cerca_schermo(struct schermo *primo)
{
    struct schermo migliore;
    int ho = 0;
    unsigned long totale = 0; /* somma delle impronte di tutti i connettori collegati */
    memset(&migliore, 0, sizeof migliore);
    for (int n = 0; n < MAX_SCHEDE; n++) {
        char percorso[32];
        snprintf(percorso, sizeof percorso, "/dev/dri/card%d", n);
        int fd = open(percorso, O_RDWR | O_CLOEXEC);
        if (fd < 0)
            continue;
        struct drm_mode_card_res r;
        memset(&r, 0, sizeof r);
        if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &r) == 0 && r.count_connectors > 0 &&
            r.count_connectors < 256) {
            uint32_t nc = r.count_connectors;
            uint32_t *ids = calloc(nc, sizeof *ids);
            if (ids) {
                memset(&r, 0, sizeof r);
                r.count_connectors = nc;
                r.connector_id_ptr = (uintptr_t)ids;
                if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &r) == 0) {
                    for (uint32_t i = 0; i < nc && i < r.count_connectors; i++) {
                        struct schermo s;
                        if (!leggi_connettore(fd, n, ids[i], &s))
                            continue;
                        totale += s.firma;
                        /* primo interno; altrimenti primo qualunque */
                        if (!ho || (s.interno && !migliore.interno)) {
                            migliore = s;
                            ho = 1;
                        }
                    }
                }
                free(ids);
            }
        }
        close(fd);
    }
    if (ho) {
        *primo = migliore;
        primo->firma = totale;
    }
    return ho;
}

/* ---------- prova della logica ---------- */

static int verifiche_fallite;

static void verifica_int(const char *caso, int ottenuto, int atteso)
{
    if (ottenuto != atteso) {
        printf("  NO  %s: ottenuto %d, atteso %d\n", caso, ottenuto, atteso);
        verifiche_fallite++;
    } else {
        printf("  ok  %s = %d\n", caso, ottenuto);
    }
}

static void caso_densita(const char *caso, int w, int h, int mmw, int mmh, int atteso, const char *origine_attesa)
{
    const char *o;
    int d = scegli_densita(w, h, mmw, mmh, &o);
    verifica_int(caso, d, atteso);
    if (strcmp(o, origine_attesa) != 0) {
        printf("  NO  %s: origine %s, attesa %s\n", caso, o, origine_attesa);
        verifiche_fallite++;
    }
}

static void caso_orientamento(const char *caso, struct schermo s, int forzata, int atteso, int ignora_atteso)
{
    int ign;
    const char *m;
    int g = scegli_orientamento(&s, forzata, &ign, &m);
    verifica_int(caso, g, atteso);
    verifica_int(caso, ign, ignora_atteso);
}

static int prova_logica(void)
{
    puts("densita' (dpi fisici -> valore standard):");
    /* tablet 10,1" 1200x1920 (lato corto 135 mm): 226 dpi -> 240 */
    caso_densita("tablet 10,1\" 1200x1920 135x217mm", 1200, 1920, 135, 217, 240, "misure");
    caso_densita("tablet 10,1\" orizzontale 1920x1200 217x135mm", 1920, 1200, 217, 135, 240, "misure");
    caso_densita("tablet 10,3\" 1920x1200 224x140mm (224 dpi)", 1920, 1200, 224, 140, 240, "misure");
    caso_densita("tablet 8\" 1280x800 172x108mm (189 dpi)", 1280, 800, 172, 108, 213, "misure");
    caso_densita("portatile 13,3\" 1920x1080 294x165mm (166 dpi)", 1920, 1080, 294, 165, 160, "misure");
    caso_densita("monitor 24\" 1920x1080 531x299mm (92 dpi)", 1920, 1080, 531, 299, 160, "misure");
    caso_densita("monitor 27\" 4K 597x336mm (163 dpi)", 3840, 2160, 597, 336, 160, "misure");
    caso_densita("telefono 6,1\" 1080x2340 67x145mm (409 dpi)", 1080, 2340, 67, 145, 440, "misure");
    caso_densita("telefono molto denso 1440x3200 (560 dpi)", 1440, 3200, 65, 144, 560, "misure");
    puts("densita' (ripiego: misure assenti o implausibili):");
    caso_densita("senza misure 1200x1920", 1200, 1920, 0, 0, 240, "ripiego");
    caso_densita("senza misure 800x1280", 800, 1280, 0, 0, 160, "ripiego");
    caso_densita("senza misure 1920x1080", 1920, 1080, 0, 0, 213, "ripiego");
    caso_densita("senza misure 4K", 3840, 2160, 0, 0, 320, "ripiego");
    caso_densita("senza misure 1024x768", 1024, 768, 0, 0, 160, "ripiego");
    caso_densita("misure di comodo 16x9 mm", 1920, 1080, 16, 9, 213, "ripiego");
    caso_densita("assi in disaccordo", 1920, 1080, 531, 100, 213, "ripiego");
    caso_densita("solo larghezza (altezza non dichiarata)", 1920, 1200, 217, 0, 240, "misure");
    caso_densita("risoluzione nulla", 0, 0, 100, 100, DENSITA_FALLBACK, "ripiego");

    puts("orientamento:");
    struct schermo dsi = {.trovato = 1, .interno = 1, .largh_px = 1200, .alt_px = 1920};
    struct schermo dsi_kernel = dsi;
    dsi_kernel.ha_orientamento = 1;
    dsi_kernel.orientamento_kernel = 3; /* right side up */
    struct schermo virt_v = dsi; /* Virtual e' interno */
    struct schermo hdmi_v = dsi;
    hdmi_v.interno = 0;
    struct schermo orizz = {.trovato = 1, .interno = 1, .largh_px = 1920, .alt_px = 1080};
    struct schermo orizz_hdmi = {.trovato = 1, .interno = 0, .largh_px = 1920, .alt_px = 1080};
    struct schermo nessuno = {0};
    caso_orientamento("DSI verticale, kernel tace -> 90 + ignora hwc", dsi, -1, 90, 1);
    caso_orientamento("DSI verticale, kernel dichiara -> nulla (lo passa hwc)", dsi_kernel, -1, 0, 0);
    struct schermo dsi_normal = dsi; /* i915: proprieta' presente, valore Normal, il pannello non e' noto */
    dsi_normal.ha_orientamento = 1;
    dsi_normal.orientamento_kernel = 0;
    caso_orientamento("DSI verticale, kernel dichiara Normal -> come non dichiarato: 90 + ignora hwc", dsi_normal, -1, 90, 1);
    struct schermo dsi_sx = dsi_kernel;
    dsi_sx.orientamento_kernel = 2; /* left side up */
    caso_orientamento("DSI verticale, kernel dichiara left side up -> nulla (lo passa hwc)", dsi_sx, -1, 0, 0);
    struct schermo dsi_giu = dsi_kernel;
    dsi_giu.orientamento_kernel = 1; /* upside down */
    caso_orientamento("DSI verticale, kernel dichiara upside down -> nulla (lo passa hwc)", dsi_giu, -1, 0, 0);
    struct schermo hdmi_normal = hdmi_v;
    hdmi_normal.ha_orientamento = 1;
    caso_orientamento("HDMI verticale dichiarato Normal (pivot) -> nulla", hdmi_normal, -1, 0, 0);
    struct schermo orizz_normal = {.trovato = 1, .interno = 1, .largh_px = 1920, .alt_px = 1080,
                                   .ha_orientamento = 1, .orientamento_kernel = 0};
    caso_orientamento("interno orizzontale dichiarato Normal -> nulla", orizz_normal, -1, 0, 0);
    caso_orientamento("forzata 270 su pannello dichiarato Normal", dsi_normal, 270, 270, 1);
    caso_orientamento("Virtual verticale -> 90", virt_v, -1, 90, 1);
    caso_orientamento("HDMI verticale (monitor in pivot) -> nulla", hdmi_v, -1, 0, 0);
    caso_orientamento("interno orizzontale -> nulla", orizz, -1, 0, 0);
    caso_orientamento("HDMI orizzontale -> nulla", orizz_hdmi, -1, 0, 0);
    caso_orientamento("nessuno schermo -> nulla", nessuno, -1, 0, 0);
    caso_orientamento("forzata 270 su verticale", dsi, 270, 270, 1);
    caso_orientamento("forzata 0 su verticale (spegne il ripiego)", dsi, 0, 0, 1);
    caso_orientamento("forzata 180 su orizzontale", orizz, 180, 180, 1);

    puts("scelta della densita' vicina:");
    verifica_int("100 dpi, min 160", densita_vicina(100, SPINTA_SU, 160, 640), 160);
    verifica_int("226 dpi spinta", densita_vicina(226, SPINTA_SU, 160, 640), 240);
    verifica_int("226 dpi senza spinta", densita_vicina(226, 1.0, 160, 640), 213);
    verifica_int("1000 dpi", densita_vicina(1000, SPINTA_SU, 160, 640), 640);

    if (verifiche_fallite == 0) {
        puts("LOGICA: SI");
        return 0;
    }
    printf("LOGICA: NO (%d casi falliti)\n", verifiche_fallite);
    return 1;
}

/* ---------- main ---------- */

static int numero(const char *s, long *out)
{
    char *fine;
    errno = 0;
    long v = strtol(s, &fine, 10);
    if (errno || fine == s || *fine)
        return -1;
    *out = v;
    return 0;
}

/* androidboot.chuwi.rotazione (ro.boot.chuwi.rotazione); in prova --rotazione. -1 se assente
 * o non valida. */
static int rotazione_da_riga_di_comando(const char *opzione)
{
    const char *v = opzione;
#ifndef CHUWI_PROVA
    char buf[PROP_VALUE_MAX];
    if (!v) {
        if (__system_property_get("ro.boot.chuwi.rotazione", buf) > 0)
            v = buf;
    }
#endif
    if (!v || !*v)
        return -1;
    long g;
    if (numero(v, &g) != 0 || (g != 0 && g != 90 && g != 180 && g != 270)) {
        registro("rotazione non valida (%s): ignorata", v);
        return -1;
    }
    return (int)g;
}

int main(int argc, char **argv)
{
    long attesa = ATTESA_PREDEFINITA_MS;
    const char *rot_opz = NULL;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
            puts("uso: chuwi-schermo-scelta [--attesa-ms N] [--stampa]\n"
#ifdef CHUWI_PROVA
                 "           [--rotazione 0|90|180|270] | --logica\n"
#endif
                 "  --attesa-ms N  attesa massima di un connettore collegato (predefinito 6000)\n"
                 "  --stampa       stampa le proprieta' invece di impostarle\n"
#ifdef CHUWI_PROVA
                 "  --logica       esegue la tabella dei casi sulle funzioni di decisione\n"
#endif
            );
            return 0;
        } else if (!strcmp(argv[i], "--attesa-ms") && i + 1 < argc) {
            if (numero(argv[++i], &attesa) != 0 || attesa < 0) {
                fprintf(stderr, "chuwi-schermo-scelta: valore non valido per --attesa-ms\n");
                return 0;
            }
        } else if (!strcmp(argv[i], "--stampa")) {
            prova_stampa = 1;
#ifdef CHUWI_PROVA
        } else if (!strcmp(argv[i], "--logica")) {
            return prova_logica();
        } else if (!strcmp(argv[i], "--rotazione") && i + 1 < argc) {
            rot_opz = argv[++i];
#endif
        } else {
            fprintf(stderr, "chuwi-schermo-scelta: parametro sconosciuto: %s\n", argv[i]);
            return 0;
        }
    }

    /* attende il primo connettore collegato; poi un breve assestamento (i driver completano la
     * lettura dell'EDID e le proprieta' dopo il primo hotplug) e rilegge */
    struct schermo s;
    memset(&s, 0, sizeof s);
    long inizio = ora_ms();
    int trovato = 0;
    for (;;) {
        trovato = cerca_schermo(&s);
        if (trovato || ora_ms() - inizio >= attesa)
            break;
        usleep(PASSO_MS * 1000);
    }
    if (trovato) {
        /* assestamento: si rilegge finche' due letture di fila sono identiche (tutti i connettori
         * collegati di tutte le schede), al piu' ASSESTAMENTO_MAX_MS; poi si parte comunque */
        long inizio_ass = ora_ms();
        int stabile = 0;
        for (;;) {
            usleep(ASSESTAMENTO_MS * 1000);
            struct schermo s2;
            int ancora = cerca_schermo(&s2);
            if (ancora && s2.firma == s.firma) {
                stabile = 1;
                break;
            }
            if (ancora)
                s = s2;
            if (ora_ms() - inizio_ass >= ASSESTAMENTO_MAX_MS)
                break;
        }
        registro("connettori %s dopo %ld ms di assestamento", stabile ? "stabili" : "ancora in cambiamento",
                 ora_ms() - inizio_ass);
    }

    const char *origine = "ripiego";
    int densita = DENSITA_FALLBACK;
    if (trovato)
        densita = scegli_densita(s.largh_px, s.alt_px, s.mm_l, s.mm_a, &origine);
    else
        origine = "nessuno schermo";

    int ignora = 0;
    const char *motivo_or = "";
    int forzata = rotazione_da_riga_di_comando(rot_opz);
    int gradi = scegli_orientamento(&s, forzata, &ignora, &motivo_or);

    imposta_int("densita", densita);
    imposta("orientamento", nome_orientamento(gradi));
    imposta_int("ignora_hwc", ignora);
    imposta("densita_origine", origine);
    imposta("orientamento_motivo", motivo_or);
    if (trovato) {
        char v[96];
        imposta("connettore", s.nome);
        snprintf(v, sizeof v, "%dx%d", s.largh_px, s.alt_px);
        imposta("modo", v);
        snprintf(v, sizeof v, "%dx%d", s.mm_l, s.mm_a);
        imposta("mm", v);
        if (s.ha_orientamento)
            imposta_int("orientamento_kernel", s.orientamento_kernel);
    }
    registro("schermo %s %dx%d mm %dx%d interno=%d: densita %d (%s), orientamento %d (%s)",
             trovato ? s.nome : "(nessuno)", s.largh_px, s.alt_px, s.mm_l, s.mm_a, s.interno, densita,
             origine, gradi, motivo_or);
    imposta("pronto", "1");
    return 0;
}
