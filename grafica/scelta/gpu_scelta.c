/*
 * chuwi-gpu-scelta: sceglie all'avvio il driver Vulkan e la scheda dello schermo.
 *
 * Legge da sysfs (/sys/class/drm) le schede DRM presenti, ne ricava il produttore dal
 * dispositivo PCI (device/vendor, device/class) e imposta le proprieta' vendor.chuwi.gpu.*
 * che le regole di init (chuwi-gpu-scelta.rc) copiano in ro.hardware.vulkan e
 * vendor.hwc.drm.device. Nessun valore dipende dal modello: conta solo il produttore.
 *
 * Regola per piu' schede (documentata in grafica/LEGGIMI.md): si sceglie la scheda "dello
 * schermo", cioe' quella che pilota il monitor, con questo ordine di preferenza:
 *   1. ha almeno un connettore collegato;
 *   2. e' di un produttore con driver Vulkan nostro (Intel, AMD, Nvidia);
 *   3. e' la scheda su cui il firmware ha acceso lo schermo (boot_vga = 1);
 *   4. ha il numero cardN piu' basso.
 * Il driver Vulkan e' quello del produttore della scheda scelta; se la scheda scelta non ha un
 * driver nostro (virtio-gpu, schermo di base simpledrm/bochs, produttore sconosciuto) o non c'e'
 * nessuna scheda, resta il ripiego software (SwiftShader, "pastel"), che disegna sulla stessa
 * scheda dello schermo.
 *
 * Verifica del driver: scelto un driver Vulkan di un produttore (non il software), un processo
 * figlio lo carica come HAL (vulkan.<nome>.so, simbolo HMI), crea un'istanza ed enumera i
 * dispositivi fisici: deve trovarne uno del produttore atteso. Il figlio e' isolato (se il driver
 * si pianta o crasha non trascina il servizio) e ha un tempo limite. Se la verifica fallisce il
 * ripiego e' "pastel" e il motivo va in vendor.chuwi.gpu.motivo. Vale anche per il driver
 * forzato dalla riga di comando del kernel. Nessun elenco di modelli.
 *
 * Nodi di /dev: la scheda compare in sysfs (/sys/class/drm) prima che ueventd abbia creato i suoi nodi
 * in /dev/dri (cardN e renderD*), e ueventd, mentre carica i moduli, puo' metterci qualche secondo.
 * Senza il nodo render il driver Vulkan non vede nessun dispositivo ("nessun dispositivo fisico"):
 * sul Chuwi (2026-12-03, terza sessione) il controllo partiva con ueventd ancora al lavoro e ricadeva
 * sul software. Quindi, scelta la scheda, il servizio aspetta (al massimo --attesa-nodi-ms, 10 s) che
 * esistano il suo cardN e, se deve verificare un driver di un produttore, i suoi renderD*
 * (ricavati da sysfs: .../cardN/device/drm/), e se la verifica fallisce in modo che potrebbe essere
 * transitorio (nessun dispositivo, istanza non creata, apertura fallita, dispositivo di un altro
 * produttore) la ripete (fino a 3 volte in tutto, con una pausa fra l'una e l'altra, sempre dentro
 * la stessa scadenza dei nodi). Nel registro scrive cosa c'e' in /dev/dri (proprietario, permessi,
 * esito di open() sul nodo render) e il motivo vero del fallimento.
 *
 * Grafica software su una scheda vera: se la scheda scelta e' di un produttore con driver nostro
 * (Intel, AMD, Nvidia) ma il driver non e' stato usato (verifica fallita, driver assente), l'utente
 * deve accorgersene: vendor.chuwi.gpu.degradata=1 e un avviso a livello ERROR nel registro (non
 * quando il software e' stato chiesto da androidboot.hardware.vulkan=pastel).
 *
 * Prova fuori da Android: compilato con -DCHUWI_PROVA legge la radice di sysfs dalla variabile
 * CHUWI_SYSFS_RADICE, la cartella dei driver da CHUWI_PROVA_DIR_DRIVER e stampa le proprieta'
 * su stdout invece di impostarle. Il binario di Android non contiene questo ramo (il
 * preprocessore lo esclude).
 *
 * Nessun dispositivo DRM (nessun driver di scheda caricato, nessun framebuffer di base): senza
 * una scheda il ripiego software non ha dove disegnare. Il servizio imposta senza_drm=1 e
 * chuwi-gpu-scelta.rc carica il modulo vkms (schermo virtuale, solo se compilato: CONFIG_DRM_VKMS=m)
 * e lo rilancia con --ripasso; vendor.chuwi.gpu.card compare allora per la scheda vkms.
 *
 * Etichette SELinux: non le mette piu' il servizio (fino alla 6.1 le applicava con lsetxattr, e per questo
 * aveva relabelfrom su tutto sysfs e CAP_FOWNER). I file di sysfs che le librerie grafiche leggono
 * (attributi dei dispositivi PCI, connettori, retroilluminazione) li etichetta ueventd con
 * file_contexts (grafica/sepolicy/file_contexts) alla comparsa di ogni dispositivo.
 *
 * Uscita: sempre 0 (init non deve bloccarsi); in ogni caso vendor.chuwi.gpu.vulkan e
 * vendor.chuwi.gpu.pronto vengono impostate.
 */
#define _GNU_SOURCE
#define VK_NO_PROTOTYPES /* i driver si usano via HAL, non si linka libvulkan */
#include <ctype.h>
#include <dlfcn.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <drm/drm.h>
#include <drm/drm_mode.h>
#include <hardware/hwvulkan.h>
#include <vulkan/vulkan.h>

#ifdef __ANDROID__
#include <android/log.h>
#include <sys/system_properties.h>
#elif !defined(CHUWI_PROVA)
#error "fuori da Android questo programma si compila solo con -DCHUWI_PROVA"
#endif

#define PREFISSO_PROP "vendor.chuwi.gpu."
#define VALORE_MAX 92 /* PROP_VALUE_MAX di Android */
#define SCHEDE_MAX 16
#define PERCORSO_MAX 512 /* radice di sysfs e cartella class/drm; i percorsi interni hanno il doppio */

#define ATTESA_MAX_PREDEFINITA_MS 10000
#define ASSESTAMENTO_PREDEFINITO_MS 1000
#define PASSO_MS 100
#define VERIFICA_MAX_PREDEFINITA_MS 8000
#define ATTESA_NODI_PREDEFINITA_MS 10000
#define NODI_PASSO_MS 50
#define VERIFICA_TENTATIVI_PREDEFINITI 3
#define RIPROVA_PREDEFINITA_MS 700
#define DIR_DRIVER_ANDROID "/vendor/lib64/hw"

#define PCI_CLASSE_DISPLAY 0x03 /* byte alto della classe PCI: controller di display */

/* Produttori PCI. Se ne riconosce il produttore, non il modello. */
#define PCI_INTEL 0x8086
#define PCI_AMD 0x1002
#define PCI_NVIDIA 0x10de
#define PCI_VIRTIO 0x1af4

/* Valori di ro.hardware.vulkan: sono i nomi delle librerie vulkan.<nome>.so nell'immagine. */
#define VK_INTEL "intel"
#define VK_AMD "radeon"
#define VK_NVIDIA "nouveau"
#define VK_SOFTWARE "pastel" /* SwiftShader */

enum tipo {
    TIPO_ALTRO,  /* PCI di classe non display, o produttore non riconosciuto */
    TIPO_BASE,   /* senza dispositivo PCI con produttore: simpledrm, vkms, USB... */
    TIPO_INTEL,
    TIPO_AMD,
    TIPO_NVIDIA,
    TIPO_VIRTIO,
};

struct scheda {
    int numero;      /* N di /dev/dri/cardN */
    unsigned vendor; /* produttore PCI, 0 se assente */
    int ha_vendor;
    unsigned classe; /* classe PCI (24 bit), 0 se assente */
    enum tipo tipo;
    int connessa;  /* almeno un connettore con stato "connected" */
    int boot_vga;  /* device/boot_vga == 1 */
    const char *vulkan; /* driver Vulkan del produttore, NULL se non ne abbiamo */
};

struct esito {
    const char *vulkan; /* valore di ro.hardware.vulkan */
    int card;           /* numero della scheda dello schermo, -1 se nessuna */
    char motivo[VALORE_MAX];
};

/* ---------- ambiente (Android o prova) ---------- */

static const char *radice_sysfs(void)
{
#ifdef CHUWI_PROVA
    const char *r = getenv("CHUWI_SYSFS_RADICE");
    if (r && *r)
        return r;
#endif
    return "/sys";
}

static const char *radice_dev(void)
{
#ifdef CHUWI_PROVA
    const char *r = getenv("CHUWI_DEV_RADICE");
    if (r && *r)
        return r;
#endif
    return "/dev";
}

static const char *valore_forzato(void)
{
    /* Uscita di sicurezza: androidboot.hardware.vulkan=<nome> sulla riga di comando del kernel
     * (stesso nome che usano goldfish e Cuttlefish). */
#ifdef CHUWI_PROVA
    const char *v = getenv("CHUWI_PROVA_FORZA");
    return (v && *v) ? v : NULL;
#else
    static char buf[PROP_VALUE_MAX];
    if (__system_property_get("ro.boot.hardware.vulkan", buf) > 0 && buf[0])
        return buf;
    return NULL;
#endif
}

/* Priorita' del registro: informazione o avviso (livello ERROR su Android, per vederlo subito). */
static void registra_livello(int avviso, const char *fmt, va_list ap)
{
    char riga[512];
    vsnprintf(riga, sizeof(riga), fmt, ap);
#ifdef __ANDROID__
    __android_log_print(avviso ? ANDROID_LOG_ERROR : ANDROID_LOG_INFO, "chuwi-gpu", "%s", riga);
#else
    (void)avviso;
    fprintf(stderr, "chuwi-gpu: %s\n", riga);
#endif
}

static void registra(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    registra_livello(0, fmt, ap);
    va_end(ap);
}

static void registra_avviso(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    registra_livello(1, fmt, ap);
    va_end(ap);
}

static void imposta(const char *chiave, const char *valore)
{
    char nome[64];
    snprintf(nome, sizeof(nome), PREFISSO_PROP "%s", chiave);
#ifdef __ANDROID__
    if (__system_property_set(nome, valore) != 0)
        registra("impossibile impostare %s", nome);
#else
    printf("%s=%s\n", nome, valore);
#endif
}

/* ---------- lettura di sysfs ---------- */

/* Legge la prima riga di un file, senza il fine riga. Ritorna 0 se riuscito; altrimenti -1 con errno
 * dell'errore (fopen o lettura) conservato. */
static int leggi_riga(const char *percorso, char *buf, size_t n)
{
    FILE *f = fopen(percorso, "re");
    if (!f)
        return -1;
    if (!fgets(buf, (int)n, f)) {
        int e = errno; /* fclose potrebbe cambiarlo */
        fclose(f);
        errno = e;
        return -1;
    }
    fclose(f);
    buf[strcspn(buf, "\r\n")] = '\0';
    return 0;
}

static int leggi_esadecimale(const char *percorso, unsigned *out)
{
    char buf[32];
    char *fine;
    unsigned long v;
    if (leggi_riga(percorso, buf, sizeof(buf)) != 0 || !buf[0])
        return -1;
    v = strtoul(buf, &fine, 16); /* "0x8086": strtoul con base 16 accetta il prefisso 0x */
    if (fine == buf || *fine != '\0' || v > 0xffffffffUL)
        return -1;
    *out = (unsigned)v;
    return 0;
}

/* true se il nome e' "card" seguito solo da cifre; scrive il numero in *n. */
static int nome_scheda(const char *nome, int *n)
{
    const char *p;
    long v;
    if (strncmp(nome, "card", 4) != 0 || !isdigit((unsigned char)nome[4]))
        return 0;
    for (p = nome + 4; *p; p++)
        if (!isdigit((unsigned char)*p))
            return 0;
    v = strtol(nome + 4, NULL, 10);
    if (v < 0 || v > 255)
        return 0;
    *n = (int)v;
    return 1;
}

/* true se il nome e' "card<n>-<connettore>" della scheda n. */
static int connettore_di(const char *nome, int n)
{
    char pre[16];
    int l = snprintf(pre, sizeof(pre), "card%d-", n);
    return l > 0 && strncmp(nome, pre, (size_t)l) == 0;
}

static enum tipo classifica(const struct scheda *s)
{
    if (!s->ha_vendor)
        return TIPO_BASE;
    if ((s->classe >> 16) != PCI_CLASSE_DISPLAY)
        return TIPO_ALTRO;
    switch (s->vendor) {
    case PCI_INTEL: return TIPO_INTEL;
    case PCI_AMD: return TIPO_AMD;
    case PCI_NVIDIA: return TIPO_NVIDIA;
    case PCI_VIRTIO: return TIPO_VIRTIO;
    default: return TIPO_ALTRO;
    }
}

static const char *vulkan_del_tipo(enum tipo t)
{
    switch (t) {
    case TIPO_INTEL: return VK_INTEL;
    case TIPO_AMD: return VK_AMD;
    case TIPO_NVIDIA: return VK_NVIDIA;
    default: return NULL;
    }
}

static long ms_ora(void);

/* Stato dei connettori via ioctl DRM su /dev/dri/cardN. I file sysfs ".../status" all'avvio non sono
 * ancora etichettati sysfs_gpu (ueventd ha la coda arretrata dopo il coldboot, SEL-38): leggerli da
 * "on init" da' EACCES. Il nodo /dev, invece, e' accessibile subito. Niente libdrm.
 * Attenzione: in "on init" siamo i primi ad aprire cardN, quindi diventiamo DRM master (drm_master_open).
 * Da master, GETCONNECTOR con count_modes == 0 fa una rilevazione completa (fill_modes), lenta sui
 * connettori DP/HDMI Type-C ("timeout waiting for PHY ready"). Con count_modes > 0 il kernel non rileva
 * mai (drm_mode_getconnector) e restituisce lo stato in cache: si passa quindi un buffer per un solo
 * modo (copiato solo se il connettore ne ha uno, altrimenti si legge solo il conteggio). */
#define CONNETTORI_MAX 32
/* valori di drm_mode_get_connector.connection (enum del kernel, non negli uapi) */
#define DRM_CONNESSO 1
#define DRM_SCOLLEGATO 2

static const char *tipo_connettore(uint32_t t)
{
    switch (t) {
    case DRM_MODE_CONNECTOR_VGA: return "VGA";
    case DRM_MODE_CONNECTOR_DVII: return "DVI-I";
    case DRM_MODE_CONNECTOR_DVID: return "DVI-D";
    case DRM_MODE_CONNECTOR_DVIA: return "DVI-A";
    case DRM_MODE_CONNECTOR_LVDS: return "LVDS";
    case DRM_MODE_CONNECTOR_DisplayPort: return "DP";
    case DRM_MODE_CONNECTOR_HDMIA: return "HDMI-A";
    case DRM_MODE_CONNECTOR_HDMIB: return "HDMI-B";
    case DRM_MODE_CONNECTOR_eDP: return "eDP";
    case DRM_MODE_CONNECTOR_VIRTUAL: return "Virtual";
    case DRM_MODE_CONNECTOR_DSI: return "DSI";
    case DRM_MODE_CONNECTOR_USB: return "USB";
    default: return "altro";
    }
}

/* Legge i connettori della scheda con le ioctl. Ritorna 0 e imposta *connessa (almeno uno con
 * connection == connected) e riassunto (nome e stato di ogni connettore); altrimenti -1 con errno. */
static int connettori_ioctl(int numero, int *connessa, char *riassunto, size_t rn)
{
    char dev[PERCORSO_MAX];
    struct drm_mode_card_res res;
    uint32_t ids[CONNETTORI_MAX];
    uint32_t i;
    size_t u = 0;
    int fd, e;

    snprintf(dev, sizeof(dev), "%s/dri/card%d", radice_dev(), numero);
    fd = open(dev, O_RDWR | O_CLOEXEC);
    if (fd < 0)
        fd = open(dev, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    /* prima passata: solo i conteggi; seconda: l'array dei connector_id */
    memset(&res, 0, sizeof(res));
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0)
        goto errore;
    if (res.count_connectors > CONNETTORI_MAX)
        res.count_connectors = CONNETTORI_MAX;
    {
        uint32_t quanti = res.count_connectors;
        memset(&res, 0, sizeof(res));
        res.count_connectors = quanti;
        res.connector_id_ptr = (uint64_t)(uintptr_t)ids;
        if (quanti > 0 && ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res) < 0)
            goto errore;
        if (res.count_connectors < quanti)
            quanti = res.count_connectors;
        res.count_connectors = quanti;
    }
    *connessa = 0;
    riassunto[0] = '\0';
    for (i = 0; i < res.count_connectors; i++) {
        struct drm_mode_get_connector c;
        const char *stato;
        int w;
        struct drm_mode_modeinfo modo;
        memset(&c, 0, sizeof(c));
        c.connector_id = ids[i];
        c.count_modes = 1; /* > 0: nessuna rilevazione, stato in cache (vedi sopra) */
        c.modes_ptr = (uint64_t)(uintptr_t)&modo;
        if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c) < 0)
            goto errore;
        if (c.connection == DRM_CONNESSO) {
            *connessa = 1;
            stato = "collegato";
        } else if (c.connection == DRM_SCOLLEGATO) {
            stato = "scollegato";
        } else {
            stato = "sconosciuto";
        }
        if (u < rn) {
            w = snprintf(riassunto + u, rn - u, "%s%s-%u %s", u ? ", " : "",
                         tipo_connettore(c.connector_type), c.connector_type_id, stato);
            if (w > 0)
                u += (size_t)w;
        }
    }
    close(fd);
    return 0;
errore:
    e = errno;
    close(fd);
    errno = e;
    return -1;
}

/* Ripiego (solo se l'ioctl fallisce): tentativi e pausa per leggere "status" quando l'accesso e' negato
 * (EACCES/EPERM: ueventd puo' non aver ancora messo l'etichetta sysfs_gpu, GRA-29), con una scadenza
 * unica di 1 s per scheda. */
#define STATUS_TENTATIVI 10
#define STATUS_PAUSA_MS 100
#define STATUS_SCADENZA_MS 1000

/* Legge lo "status" sysfs di un connettore; ritenta solo con EACCES/EPERM, entro la scadenza assoluta
 * (ms_ora). Ritorna 0 se riuscito; altrimenti -1 con errno, e per EACCES/EPERM scrive un avviso. */
static int leggi_status_connettore(const char *percorso, const char *nome, char *buf, size_t n,
                                   long scadenza)
{
    int t;
    for (t = 0;; t++) {
        if (leggi_riga(percorso, buf, n) == 0)
            return 0;
        if (errno != EACCES && errno != EPERM)
            return -1;
        if (t + 1 >= STATUS_TENTATIVI || ms_ora() + STATUS_PAUSA_MS > scadenza)
            break;
        usleep(STATUS_PAUSA_MS * 1000);
    }
    registra_avviso("status di %s non leggibile (%s): considerato non collegato", nome,
                    errno == EACCES ? "EACCES" : "EPERM");
    return -1;
}

/* Registra il metodo usato per una scheda solo quando cambia (la scansione si ripete ogni 100 ms). */
static void registra_metodo(int numero, int avviso, const char *msg)
{
    static char ultimo[SCHEDE_MAX][256];
    int k = numero % SCHEDE_MAX;
    if (numero < 0 || strcmp(ultimo[k], msg) == 0)
        return;
    snprintf(ultimo[k], sizeof(ultimo[k]), "%s", msg);
    if (avviso)
        registra_avviso("%s", msg);
    else
        registra("%s", msg);
}

/* Elenca le schede DRM. Ritorna quante ne ha trovate (al massimo SCHEDE_MAX). */
static int scansiona(struct scheda *out)
{
    char dir[PERCORSO_MAX], p[2 * PERCORSO_MAX], buf[64];
    struct dirent *e;
    DIR *d;
    int n = 0, i;

    snprintf(dir, sizeof(dir), "%s/class/drm", radice_sysfs());
    d = opendir(dir);
    if (!d)
        return 0;
    while ((e = readdir(d)) != NULL && n < SCHEDE_MAX) {
        int num;
        struct scheda *s;
        if (!nome_scheda(e->d_name, &num))
            continue;
        s = &out[n];
        memset(s, 0, sizeof(*s));
        s->numero = num;
        snprintf(p, sizeof(p), "%s/%s/device/vendor", dir, e->d_name);
        s->ha_vendor = leggi_esadecimale(p, &s->vendor) == 0;
        snprintf(p, sizeof(p), "%s/%s/device/class", dir, e->d_name);
        if (leggi_esadecimale(p, &s->classe) != 0)
            s->classe = 0;
        snprintf(p, sizeof(p), "%s/%s/device/boot_vga", dir, e->d_name);
        s->boot_vga = leggi_riga(p, buf, sizeof(buf)) == 0 && strcmp(buf, "1") == 0;
        s->tipo = classifica(s);
        s->vulkan = vulkan_del_tipo(s->tipo);
        n++;
    }
    /* connettori: prima via ioctl DRM sul nodo /dev (accessibile subito); se non riesce, ripiego su
     * sysfs "status" con avviso nel log (tentativi su EACCES/EPERM entro 1 s per scheda) */
    for (i = 0; i < n; i++) {
        int conn = 0;
        long scadenza;
        char riass[200], msg[256];
        if (connettori_ioctl(out[i].numero, &conn, riass, sizeof(riass)) == 0) {
            out[i].connessa = conn;
            snprintf(msg, sizeof(msg), "connettori via ioctl: card%d %s", out[i].numero,
                     riass[0] ? riass : "nessun connettore");
            registra_metodo(out[i].numero, 0, msg);
            continue;
        }
        snprintf(msg, sizeof(msg),
                 "connettori card%d: ioctl DRM non riuscita (%s), ripiego su sysfs status", out[i].numero,
                 strerror(errno));
        registra_metodo(out[i].numero, 1, msg);
        scadenza = ms_ora() + STATUS_SCADENZA_MS;
        rewinddir(d);
        while ((e = readdir(d)) != NULL) {
            if (!connettore_di(e->d_name, out[i].numero))
                continue;
            snprintf(p, sizeof(p), "%s/%s/status", dir, e->d_name);
            if (leggi_status_connettore(p, e->d_name, buf, sizeof(buf), scadenza) == 0 &&
                strcmp(buf, "connected") == 0)
                out[i].connessa = 1;
        }
    }
    closedir(d);
    return n;
}

/* ---------- scelta ---------- */

/* Ordine di preferenza: vero se a e' preferibile a b. */
static int preferita(const struct scheda *a, const struct scheda *b)
{
    int sa, sb;
    if (a->connessa != b->connessa)
        return a->connessa > b->connessa;
    sa = a->vulkan != NULL;
    sb = b->vulkan != NULL;
    if (sa != sb)
        return sa > sb;
    if (a->boot_vga != b->boot_vga)
        return a->boot_vga > b->boot_vga;
    return a->numero < b->numero;
}

static int vulkan_valido(const char *nome)
{
    return !strcmp(nome, VK_INTEL) || !strcmp(nome, VK_AMD) || !strcmp(nome, VK_NVIDIA) ||
           !strcmp(nome, VK_SOFTWARE);
}

static const char *descrizione_tipo(enum tipo t)
{
    switch (t) {
    case TIPO_INTEL: return "Intel";
    case TIPO_AMD: return "AMD";
    case TIPO_NVIDIA: return "Nvidia";
    case TIPO_VIRTIO: return "virtio-gpu";
    case TIPO_BASE: return "schermo di base";
    default: return "produttore non riconosciuto";
    }
}

static void scegli(const struct scheda *s, int n, const char *forza, struct esito *e)
{
    const struct scheda *migliore = NULL;
    int i;

    for (i = 0; i < n; i++)
        if (!migliore || preferita(&s[i], migliore))
            migliore = &s[i];

    e->vulkan = VK_SOFTWARE;
    e->card = migliore ? migliore->numero : -1;

    if (!migliore) {
        snprintf(e->motivo, sizeof(e->motivo), "nessuna scheda DRM: ripiego software");
    } else if (migliore->vulkan) {
        e->vulkan = migliore->vulkan;
        snprintf(e->motivo, sizeof(e->motivo), "card%d %s (0x%04x)%s%s", migliore->numero,
                 descrizione_tipo(migliore->tipo), migliore->vendor,
                 migliore->connessa ? ", schermo collegato" : "",
                 n > 1 ? ", scelta fra piu' schede" : "");
    } else {
        snprintf(e->motivo, sizeof(e->motivo), "card%d %s: nessun driver Vulkan, ripiego software",
                 migliore->numero, descrizione_tipo(migliore->tipo));
    }

    if (forza) {
        if (vulkan_valido(forza)) {
            e->vulkan = forza;
            snprintf(e->motivo, sizeof(e->motivo), "forzato da androidboot.hardware.vulkan=%s", forza);
        } else {
            registra("androidboot.hardware.vulkan=%s non valido, ignorato", forza);
        }
    }
}

/* ---------- attesa che le schede siano comparse e stabili ---------- */

static long ms_ora(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long)t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

/* Impronta dell'elenco: cambia se compare una scheda o cambia lo stato dei connettori. */
static uint32_t impronta(const struct scheda *s, int n)
{
    uint32_t h = 2166136261u; /* FNV-1a */
    int i;
    for (i = 0; i < n; i++) {
        uint32_t v[5] = { (uint32_t)s[i].numero, s[i].vendor, s[i].classe, (uint32_t)s[i].connessa,
                          (uint32_t)s[i].boot_vga };
        unsigned char *b = (unsigned char *)v;
        size_t k;
        for (k = 0; k < sizeof(v); k++)
            h = (h ^ b[k]) * 16777619u;
    }
    return h ^ (uint32_t)n;
}

/* Aspetta che compaia almeno una scheda e che l'elenco resti invariato per assestamento_ms
 * (i driver di schede diverse possono comparire a distanza di tempo); in ogni caso non oltre
 * attesa_max_ms. Con attesa 0 e assestamento 0 guarda una volta sola. */
static int attendi_schede(struct scheda *s, long attesa_max_ms, long assestamento_ms)
{
    long inizio = ms_ora(), ultima_modifica = inizio;
    uint32_t prec = 0;
    int primo = 1;

    for (;;) {
        int n = scansiona(s);
        uint32_t h = impronta(s, n);
        long ora = ms_ora();
        if (primo || h != prec) {
            prec = h;
            ultima_modifica = ora;
            primo = 0;
        }
        if (n > 0 && ora - ultima_modifica >= assestamento_ms)
            return n;
        if (ora - inizio >= attesa_max_ms)
            return n;
        usleep(PASSO_MS * 1000);
    }
}

/* ---------- attesa dei nodi di /dev/dri della scheda scelta ---------- */

#define ELENCO_MAX 160

static int esiste(const char *percorso)
{
    struct stat st;
    return stat(percorso, &st) == 0;
}

/* true se il nome e' "renderD" seguito solo da cifre. */
static int nome_render(const char *nome)
{
    const char *p;
    if (strncmp(nome, "renderD", 7) != 0 || !isdigit((unsigned char)nome[7]))
        return 0;
    for (p = nome + 7; *p; p++)
        if (!isdigit((unsigned char)*p))
            return 0;
    return 1;
}

/* Aggiunge un nome all'elenco (separato da spazi), se ci sta. */
static void aggiungi_nome(char *elenco, size_t n, const char *nome)
{
    size_t l = strlen(elenco);
    if (l + strlen(nome) + 2 > n)
        return;
    snprintf(elenco + l, n - l, "%s%s", l ? " " : "", nome);
}

/* Nodi che la scheda "card" deve avere in /dev/dri: il suo cardN e, se serve_render, i suoi renderD*
 * (il nome lo dice sysfs: /sys/class/drm/cardN/device/drm/renderD128). In presenti i nodi che ci
 * sono, in mancanti quelli che non ci sono (se sysfs non mostra nessun renderD e serve il render:
 * "renderD*"). Ritorna 1 se non manca nulla. */
static int nodi_scheda(int card, int serve_render, char *presenti, size_t np, char *mancanti, size_t nm)
{
    char p[2 * PERCORSO_MAX], dir[2 * PERCORSO_MAX], nome[32];
    struct dirent *e;
    DIR *d;
    int render = 0;

    presenti[0] = mancanti[0] = '\0';
    snprintf(nome, sizeof(nome), "card%d", card);
    snprintf(p, sizeof(p), "%s/dri/%s", radice_dev(), nome);
    aggiungi_nome(esiste(p) ? presenti : mancanti, esiste(p) ? np : nm, nome);

    if (serve_render) {
        snprintf(dir, sizeof(dir), "%s/class/drm/card%d/device/drm", radice_sysfs(), card);
        d = opendir(dir);
        while (d && (e = readdir(d)) != NULL) {
            if (!nome_render(e->d_name))
                continue;
            render++;
            snprintf(p, sizeof(p), "%s/dri/%s", radice_dev(), e->d_name);
            if (esiste(p))
                aggiungi_nome(presenti, np, e->d_name);
            else
                aggiungi_nome(mancanti, nm, e->d_name);
        }
        if (d)
            closedir(d);
        if (!render)
            aggiungi_nome(mancanti, nm, "renderD*");
    }
    return mancanti[0] == '\0';
}

/* Aspetta fino a scadenza_ms (orologio ms_ora) che i nodi ci siano tutti. Ritorna 1 se ci sono. */
static int attendi_nodi(int card, int serve_render, long scadenza_ms, char *presenti, size_t np,
                        char *mancanti, size_t nm)
{
    for (;;) {
        if (nodi_scheda(card, serve_render, presenti, np, mancanti, nm))
            return 1;
        if (ms_ora() >= scadenza_ms)
            return 0;
        usleep(NODI_PASSO_MS * 1000);
    }
}

/* Registro di diagnosi: cosa c'e' in /dev/dri visto da questo processo (stesso utente, gruppo e
 * contesto SELinux del figlio che verifica il driver): per ogni voce modo, proprietario e, per i
 * nodi render, l'esito di open(). Serve a capire il motivo vero di un fallimento. */
static void diagnosi_dri(int card)
{
    char dir[PERCORSO_MAX], p[2 * PERCORSO_MAX], elenco[ELENCO_MAX] = "";
    struct dirent *e;
    DIR *d;
    int n = 0;

    snprintf(dir, sizeof(dir), "%s/dri", radice_dev());
    d = opendir(dir);
    if (!d) {
        registra("diagnosi: %s non si apre (%s)", dir, strerror(errno));
        return;
    }
    while ((e = readdir(d)) != NULL) {
        struct stat st;
        char apertura[64] = "";
        if (e->d_name[0] == '.')
            continue;
        n++;
        snprintf(p, sizeof(p), "%s/%s", dir, e->d_name);
        if (stat(p, &st) != 0) {
            registra("diagnosi: %s: stat %s", p, strerror(errno));
            continue;
        }
        if (nome_render(e->d_name)) {
            int fd = open(p, O_RDWR | O_CLOEXEC);
            if (fd >= 0) {
                close(fd);
                snprintf(apertura, sizeof(apertura), ", open ok");
            } else {
                snprintf(apertura, sizeof(apertura), ", open FALLITA (%s)", strerror(errno));
            }
        }
        registra("diagnosi: %s modo %04o proprietario %u:%u%s", p, (unsigned)(st.st_mode & 07777),
                 (unsigned)st.st_uid, (unsigned)st.st_gid, apertura);
    }
    closedir(d);
    if (!n)
        registra("diagnosi: %s e' vuota (ueventd non ha creato nessun nodo)", dir);
    snprintf(dir, sizeof(dir), "%s/class/drm/card%d/device/drm", radice_sysfs(), card);
    d = opendir(dir);
    while (d && (e = readdir(d)) != NULL)
        if (e->d_name[0] != '.')
            aggiungi_nome(elenco, sizeof(elenco), e->d_name);
    if (d)
        closedir(d);
    registra("diagnosi: sysfs della card%d dichiara: %s", card, elenco[0] ? elenco : "(niente)");
}

/* ---------- verifica che il driver scelto trovi davvero un dispositivo ---------- */

/* Esiti della prova (anche codici d'uscita del processo figlio). */
enum prova {
    PROVA_OK = 0,
    PROVA_NON_CARICABILE = 10,
    PROVA_SENZA_HAL = 11,
    PROVA_APERTURA = 12,
    PROVA_ISTANZA = 13,
    PROVA_NESSUN_DISPOSITIVO = 14,
    PROVA_ALTRO_PRODUTTORE = 15,
    PROVA_SEGNALE = 100,  /* il figlio e' stato terminato da un segnale */
    PROVA_TEMPO = 101,    /* tempo scaduto, figlio ucciso */
    PROVA_FORK = 102,
};

static unsigned vendor_del_driver(const char *vk)
{
    if (!strcmp(vk, VK_INTEL))
        return PCI_INTEL;
    if (!strcmp(vk, VK_AMD))
        return PCI_AMD;
    if (!strcmp(vk, VK_NVIDIA))
        return PCI_NVIDIA;
    return 0;
}

static const char *dir_driver(void)
{
#ifdef CHUWI_PROVA
    const char *d = getenv("CHUWI_PROVA_DIR_DRIVER");
    if (d && *d)
        return d;
#endif
    return DIR_DRIVER_ANDROID;
}

/* Eseguita nel processo figlio: carica il driver come fa il loader Vulkan di Android
 * (hw_get_module: dlopen, simbolo HMI, open("vk0")), crea un'istanza ed enumera i dispositivi
 * fisici. Ritorna un valore di enum prova. */
static int prova_driver(const char *percorso, unsigned vendor)
{
    void *h = dlopen(percorso, RTLD_NOW | RTLD_LOCAL);
    const hwvulkan_module_t *m;
    hw_device_t *dev = NULL;
    hwvulkan_device_t *d;
    VkApplicationInfo app;
    VkInstanceCreateInfo ci;
    VkInstance inst = NULL;
    PFN_vkEnumeratePhysicalDevices enumera;
    PFN_vkGetPhysicalDeviceProperties proprieta;
    VkPhysicalDevice fisici[8];
    uint32_t n = 0, i;

    if (!h) {
        registra("dlopen %s: %s", percorso, dlerror());
        return PROVA_NON_CARICABILE;
    }
    m = (const hwvulkan_module_t *)dlsym(h, HAL_MODULE_INFO_SYM_AS_STR);
    if (!m || !m->common.methods || !m->common.methods->open) {
        registra("%s: simbolo %s assente", percorso, HAL_MODULE_INFO_SYM_AS_STR);
        return PROVA_SENZA_HAL;
    }
    if (m->common.methods->open(&m->common, HWVULKAN_DEVICE_0, &dev) != 0 || !dev) {
        registra("%s: open(%s) fallita", percorso, HWVULKAN_DEVICE_0);
        return PROVA_APERTURA;
    }
    d = (hwvulkan_device_t *)dev;
    memset(&app, 0, sizeof(app));
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "chuwi-gpu-scelta";
    app.apiVersion = VK_API_VERSION_1_0;
    memset(&ci, 0, sizeof(ci));
    ci.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    ci.pApplicationInfo = &app;
    if (d->CreateInstance(&ci, NULL, &inst) != VK_SUCCESS || !inst) {
        registra("%s: vkCreateInstance fallita", percorso);
        return PROVA_ISTANZA;
    }
    enumera = (PFN_vkEnumeratePhysicalDevices)d->GetInstanceProcAddr(inst, "vkEnumeratePhysicalDevices");
    proprieta = (PFN_vkGetPhysicalDeviceProperties)d->GetInstanceProcAddr(inst, "vkGetPhysicalDeviceProperties");
    if (!enumera || !proprieta || enumera(inst, &n, NULL) != VK_SUCCESS || n == 0) {
        registra("%s: nessun dispositivo fisico", percorso);
        return PROVA_NESSUN_DISPOSITIVO;
    }
    if (n > 8)
        n = 8;
    if (enumera(inst, &n, fisici) < 0) /* VK_INCOMPLETE (positivo) va bene */
        return PROVA_NESSUN_DISPOSITIVO;
    for (i = 0; i < n; i++) {
        VkPhysicalDeviceProperties p;
        memset(&p, 0, sizeof(p));
        proprieta(fisici[i], &p);
        registra("%s: dispositivo %u: produttore 0x%04x \"%s\"", percorso, i, p.vendorID, p.deviceName);
        if (p.vendorID == vendor)
            return PROVA_OK;
    }
    return PROVA_ALTRO_PRODUTTORE;
}

/* Lancia prova_driver in un processo figlio con tempo limite. Ritorna un valore di enum prova;
 * in *segnale il numero del segnale se PROVA_SEGNALE. */
static int verifica_driver(const char *vk, long limite_ms, int *segnale)
{
    char percorso[PERCORSO_MAX];
    pid_t pid;
    long inizio;
    int stato = 0;

    snprintf(percorso, sizeof(percorso), "%s/vulkan.%s.so", dir_driver(), vk);
    fflush(NULL);
    pid = fork();
    if (pid < 0)
        return PROVA_FORK;
    if (pid == 0)
        _exit(prova_driver(percorso, vendor_del_driver(vk))); /* _exit: niente distruttori del driver */
    inizio = ms_ora();
    for (;;) {
        pid_t r = waitpid(pid, &stato, WNOHANG);
        if (r == pid)
            break;
        if (r < 0 && errno != EINTR)
            return PROVA_FORK;
        if (ms_ora() - inizio >= limite_ms) {
            kill(pid, SIGKILL);
            waitpid(pid, &stato, 0);
            return PROVA_TEMPO;
        }
        usleep(PASSO_MS * 1000 / 2);
    }
    if (WIFSIGNALED(stato)) {
        *segnale = WTERMSIG(stato);
        return PROVA_SEGNALE;
    }
    return WIFEXITED(stato) ? WEXITSTATUS(stato) : PROVA_SEGNALE;
}

/* Una verifica fallita puo' essere transitoria (nodo DRM non ancora creato da ueventd, driver
 * del kernel ancora in avvio)? Libreria assente, HAL senza simbolo, crash, blocco: no. */
static int riprovabile(int esito)
{
    return esito == PROVA_APERTURA || esito == PROVA_ISTANZA || esito == PROVA_NESSUN_DISPOSITIVO ||
           esito == PROVA_ALTRO_PRODUTTORE;
}

static const char *causa_verifica(int esito, int segnale, char *buf, size_t n)
{
    switch (esito) {
    case PROVA_NON_CARICABILE: return "non caricabile";
    case PROVA_SENZA_HAL: return "HAL assente";
    case PROVA_APERTURA: return "apertura fallita";
    case PROVA_ISTANZA: return "istanza Vulkan non creata";
    case PROVA_NESSUN_DISPOSITIVO: return "nessun dispositivo trovato";
    case PROVA_ALTRO_PRODUTTORE: return "dispositivo di un altro produttore";
    case PROVA_TEMPO: return "tempo scaduto";
    case PROVA_SEGNALE:
        snprintf(buf, n, "terminato dal segnale %d", segnale);
        return buf;
    default: return "errore nella verifica";
    }
}

/* Lancia la verifica fino a "tentativi" volte (solo se l'esito puo' essere transitorio), con una
 * pausa fra l'una e l'altra; prima di ogni nuovo tentativo guarda se i nodi sono comparsi (al piu'
 * fino a scadenza_nodi_ms). In *fatti il numero di tentativi eseguiti. */
static int verifica_con_riprove(const char *vk, int card, long limite_ms, int tentativi, long pausa_ms,
                                long scadenza_nodi_ms, int *segnale, int *fatti)
{
    int esito = PROVA_FORK, t;
    char presenti[ELENCO_MAX], mancanti[ELENCO_MAX], buf[48];

    for (t = 1; t <= tentativi; t++) {
        *fatti = t;
        esito = verifica_driver(vk, limite_ms, segnale);
        if (esito == PROVA_OK || t == tentativi || !riprovabile(esito))
            break;
        registra("verifica: tentativo %d/%d fallito (%s), riprovo fra %ld ms", t, tentativi,
                 causa_verifica(esito, *segnale, buf, sizeof(buf)), pausa_ms);
        usleep((useconds_t)pausa_ms * 1000);
        if (card >= 0 &&
            !attendi_nodi(card, 1, scadenza_nodi_ms, presenti, sizeof(presenti), mancanti, sizeof(mancanti)))
            registra("verifica: nodi ancora assenti (%s)", mancanti);
    }
    return esito;
}

/* Frase per vendor.chuwi.gpu.motivo quando la verifica fallisce (al massimo VALORE_MAX byte).
 * nodi_mancanti: nodi di /dev/dri che al momento del fallimento non c'erano (vuoto se c'erano tutti). */
static void motivo_verifica(const char *vk, int esito, int segnale, const char *nodi_mancanti, char *out,
                            size_t n)
{
    char buf[48];
    if (nodi_mancanti[0])
        snprintf(out, n, "vulkan.%s.so: nodi DRM assenti (%.40s), ripiego software", vk, nodi_mancanti);
    else
        snprintf(out, n, "vulkan.%s.so: %s, ripiego software", vk, causa_verifica(esito, segnale, buf, sizeof(buf)));
}

/* ---------- principale ---------- */

static void aiuto(void)
{
    puts("uso: chuwi-gpu-scelta [--attesa-ms N] [--assestamento-ms N] [--verifica-ms N] [--senza-verifica]\n"
         "                      [--attesa-nodi-ms N] [--tentativi N] [--riprova-ms N] [--ripasso]\n"
         "  --attesa-ms N        attesa massima della comparsa delle schede (predefinito 10000)\n"
         "  --assestamento-ms N  tempo senza cambiamenti prima di decidere (predefinito 1000)\n"
         "  --verifica-ms N      tempo limite della verifica del driver Vulkan (predefinito 8000)\n"
         "  --senza-verifica     non verifica che il driver trovi un dispositivo (solo per prove)\n"
         "  --attesa-nodi-ms N   attesa massima dei nodi /dev/dri della scheda scelta (predefinito 10000)\n"
         "  --tentativi N        quante volte provare il driver se il fallimento puo' essere transitorio (predefinito 3)\n"
         "  --riprova-ms N       pausa fra due tentativi (predefinito 700)\n"
         "  --ripasso            seconda passata dopo il caricamento di vkms: non rimette senza_drm ne' pronto\n"
         "Imposta vendor.chuwi.gpu.{vulkan,card,motivo,cpuvulkan,fence_inaffidabile,sfocatura,\n"
         "nodi,tentativi,degradata,senza_drm,pronto};\n"
         "vedi grafica/LEGGIMI.md.");
}

static int numero_ms(const char *testo, long *out)
{
    char *fine;
    long v = strtol(testo, &fine, 10);
    if (fine == testo || *fine != '\0' || v < 0 || v > 600000)
        return -1;
    *out = v;
    return 0;
}

/* Valori per il ripiego software: Vulkan 1.3 (VK_MAKE_API_VERSION(0,1,3,0)) di SwiftShader, e
 * nessun fence di presentazione affidabile. Con una scheda vera: 0 e false (valori neutri). */
#define CPUVULKAN_SOFTWARE "4206592"

int main(int argc, char **argv)
{
    long attesa = ATTESA_MAX_PREDEFINITA_MS, assestamento = ASSESTAMENTO_PREDEFINITO_MS;
    long verifica_ms = VERIFICA_MAX_PREDEFINITA_MS, attesa_nodi = ATTESA_NODI_PREDEFINITA_MS;
    long riprova_ms = RIPROVA_PREDEFINITA_MS, tentativi = VERIFICA_TENTATIVI_PREDEFINITI;
    int con_verifica = 1, ripasso = 0;
    struct scheda schede[SCHEDE_MAX];
    struct esito e;
    char card[32], presenti[ELENCO_MAX], mancanti[ELENCO_MAX], nodi[VALORE_MAX], tentativi_fatti[16];
    const char *forza;
    long scadenza_nodi = 0;
    int n, i, software, hardware_scelto, verifica_fallita = 0, nodi_ok = 1, fatti = 0, degradata = 0;
    const struct scheda *scelta = NULL;

    for (i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
            aiuto();
            return 0;
        } else if (!strcmp(argv[i], "--attesa-ms") && i + 1 < argc) {
            if (numero_ms(argv[++i], &attesa) != 0) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --attesa-ms\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--assestamento-ms") && i + 1 < argc) {
            if (numero_ms(argv[++i], &assestamento) != 0) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --assestamento-ms\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--verifica-ms") && i + 1 < argc) {
            if (numero_ms(argv[++i], &verifica_ms) != 0) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --verifica-ms\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--attesa-nodi-ms") && i + 1 < argc) {
            if (numero_ms(argv[++i], &attesa_nodi) != 0) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --attesa-nodi-ms\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--riprova-ms") && i + 1 < argc) {
            if (numero_ms(argv[++i], &riprova_ms) != 0) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --riprova-ms\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--tentativi") && i + 1 < argc) {
            if (numero_ms(argv[++i], &tentativi) != 0 || tentativi < 1 || tentativi > 10) {
                fprintf(stderr, "chuwi-gpu-scelta: valore non valido per --tentativi\n");
                return 2;
            }
        } else if (!strcmp(argv[i], "--senza-verifica")) {
            con_verifica = 0;
        } else if (!strcmp(argv[i], "--ripasso")) {
            ripasso = 1;
        } else {
            fprintf(stderr, "chuwi-gpu-scelta: argomento sconosciuto: %s\n", argv[i]);
            return 2;
        }
    }

    n = attendi_schede(schede, attesa, assestamento);
    for (i = 0; i < n; i++)
        registra("card%d: produttore %s0x%04x classe 0x%06x tipo %s%s%s", schede[i].numero,
                 schede[i].ha_vendor ? "" : "(assente) ", schede[i].vendor, schede[i].classe,
                 descrizione_tipo(schede[i].tipo), schede[i].connessa ? ", collegata" : "",
                 schede[i].boot_vga ? ", boot_vga" : "");
    forza = valore_forzato();
    scegli(schede, n, forza, &e);
    for (i = 0; i < n; i++)
        if (schede[i].numero == e.card)
            scelta = &schede[i];
    /* la scheda c'e' in sysfs, ma i suoi nodi in /dev/dri li crea ueventd, magari qualche secondo dopo */
    hardware_scelto = strcmp(e.vulkan, VK_SOFTWARE) != 0;
    scadenza_nodi = ms_ora() + attesa_nodi;
    nodi[0] = '\0';
    if (e.card >= 0) {
        long inizio_nodi = ms_ora();
        nodi_ok = attendi_nodi(e.card, hardware_scelto, scadenza_nodi, presenti, sizeof(presenti), mancanti,
                               sizeof(mancanti));
        if (nodi_ok) {
            registra("nodi DRM della card%d presenti: %s (dopo %ld ms)", e.card, presenti, ms_ora() - inizio_nodi);
        } else {
            registra_avviso("nodi DRM della card%d: mancano %s dopo %ld ms (presenti: %s)", e.card, mancanti,
                            ms_ora() - inizio_nodi, presenti[0] ? presenti : "nessuno");
            diagnosi_dri(e.card);
        }
    }

    /* il driver di un produttore deve trovare davvero un dispositivo, altrimenti ripiego */
    if (con_verifica && hardware_scelto) {
        int segnale = 0, esito = verifica_con_riprove(e.vulkan, e.card, verifica_ms, (int)tentativi, riprova_ms,
                                                      scadenza_nodi, &segnale, &fatti);
        if (esito == PROVA_OK) {
            registra("verifica: vulkan.%s.so ha trovato un dispositivo (tentativo %d)", e.vulkan, fatti);
        } else {
            /* nodi al momento del fallimento: se mancano e' questo il motivo da dire */
            if (e.card >= 0)
                nodi_ok = nodi_scheda(e.card, 1, presenti, sizeof(presenti), mancanti, sizeof(mancanti));
            motivo_verifica(e.vulkan, esito, segnale, nodi_ok ? "" : mancanti, e.motivo, sizeof(e.motivo));
            registra_avviso("verifica fallita dopo %d tentativi: %s", fatti, e.motivo);
            if (e.card >= 0)
                diagnosi_dri(e.card);
            e.vulkan = VK_SOFTWARE;
            verifica_fallita = 1;
        }
    }
    software = strcmp(e.vulkan, VK_SOFTWARE) == 0;
    /* stato finale dei nodi (dopo attesa e verifica) per vendor.chuwi.gpu.nodi */
    if (e.card >= 0) {
        if (nodi_scheda(e.card, hardware_scelto, presenti, sizeof(presenti), mancanti, sizeof(mancanti)))
            snprintf(nodi, sizeof(nodi), "ok");
        else
            snprintf(nodi, sizeof(nodi), "mancano %.80s", mancanti);
    }
    snprintf(tentativi_fatti, sizeof(tentativi_fatti), "%d", fatti);

    if (e.card >= 0)
        snprintf(card, sizeof(card), "/dev/dri/card%d", e.card);
    else
        card[0] = '\0';

    registra("scelta: vulkan=%s card=%s (%s)", e.vulkan, card[0] ? card : "-", e.motivo);
    /* grafica software su una scheda vera (produttore con driver nostro) che non e' stata chiesta
     * da androidboot.hardware.vulkan=pastel: lenta, e l'utente deve accorgersene */
    degradata = software && scelta && scelta->vulkan && !(forza && strcmp(forza, VK_SOFTWARE) == 0);
    if (degradata) {
        registra_avviso("ATTENZIONE: GRAFICA SOFTWARE su una scheda %s (card%d) che ha un driver Vulkan: %s",
                        descrizione_tipo(scelta->tipo), scelta->numero, verifica_fallita ? e.motivo : "driver non usato");
        registra_avviso("ATTENZIONE: l'interfaccia sara' molto lenta; cause e prove in vendor.chuwi.gpu.motivo e nel "
                        "registro di questa diagnosi (righe 'diagnosi:' e 'nodi DRM')");
    }
    /* nessun dispositivo DRM: chuwi-gpu-scelta.rc carica vkms e rilancia il servizio con --ripasso
     * (una volta sola: il ripasso non rimette la proprieta') */
    if (!ripasso)
        imposta("senza_drm", n == 0 ? "1" : "0");
    imposta("vulkan", e.vulkan);
    if (card[0]) /* senza scheda la proprieta' non esiste: init non prova a copiarla */
        imposta("card", card);
    imposta("motivo", e.motivo);
    if (card[0]) {
        imposta("nodi", nodi);
        imposta("tentativi", tentativi_fatti);
    }
    imposta("degradata", degradata ? "1" : "0");
    imposta("cpuvulkan", software ? CPUVULKAN_SOFTWARE : "0");
    imposta("fence_inaffidabile", software ? "true" : "false");
    imposta("sfocatura", software ? "0" : "1"); /* ro.surface_flinger.supports_background_blur */
    /* sempre per ultima. Nel ripasso (--ripasso) non si rimette: la regola .rc del caso senza DRM scatta
     * quando senza_drm=1 e pronto=1, e riscrivere pronto la farebbe scattare di nuovo, all'infinito
     * (visto nella prova di vkms: modprobe e servizio rilanciati ogni secondo). */
    if (!ripasso)
        imposta("pronto", "1");
    return 0;
}
