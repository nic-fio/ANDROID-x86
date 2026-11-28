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
 * Prova fuori da Android: compilato con -DCHUWI_PROVA legge la radice di sysfs dalla variabile
 * CHUWI_SYSFS_RADICE, la cartella dei driver da CHUWI_PROVA_DIR_DRIVER e stampa le proprieta'
 * su stdout invece di impostarle. Il binario di Android non contiene questo ramo (il
 * preprocessore lo esclude).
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
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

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

static void registra(const char *fmt, ...)
{
    char riga[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(riga, sizeof(riga), fmt, ap);
    va_end(ap);
#ifdef __ANDROID__
    __android_log_print(ANDROID_LOG_INFO, "chuwi-gpu", "%s", riga);
#else
    fprintf(stderr, "chuwi-gpu: %s\n", riga);
#endif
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

/* Legge la prima riga di un file, senza il fine riga. Ritorna 0 se riuscito. */
static int leggi_riga(const char *percorso, char *buf, size_t n)
{
    FILE *f = fopen(percorso, "re");
    if (!f)
        return -1;
    if (!fgets(buf, (int)n, f)) {
        fclose(f);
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
    /* connettori: una seconda lettura della cartella, per associarli alla scheda */
    rewinddir(d);
    while ((e = readdir(d)) != NULL) {
        for (i = 0; i < n; i++) {
            if (!connettore_di(e->d_name, out[i].numero))
                continue;
            snprintf(p, sizeof(p), "%s/%s/status", dir, e->d_name);
            if (leggi_riga(p, buf, sizeof(buf)) == 0 && strcmp(buf, "connected") == 0)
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

/* Frase per vendor.chuwi.gpu.motivo quando la verifica fallisce. */
static void motivo_verifica(const char *vk, int esito, int segnale, char *out, size_t n)
{
    const char *causa;
    char buf[48];
    switch (esito) {
    case PROVA_NON_CARICABILE: causa = "non caricabile"; break;
    case PROVA_SENZA_HAL: causa = "HAL assente"; break;
    case PROVA_APERTURA: causa = "apertura fallita"; break;
    case PROVA_ISTANZA: causa = "istanza Vulkan non creata"; break;
    case PROVA_NESSUN_DISPOSITIVO: causa = "nessun dispositivo trovato"; break;
    case PROVA_ALTRO_PRODUTTORE: causa = "dispositivo di un altro produttore"; break;
    case PROVA_TEMPO: causa = "tempo scaduto"; break;
    case PROVA_SEGNALE:
        snprintf(buf, sizeof(buf), "terminato dal segnale %d", segnale);
        causa = buf;
        break;
    default: causa = "errore nella verifica"; break;
    }
    snprintf(out, n, "vulkan.%s.so: %s, ripiego software", vk, causa);
}

/* ---------- principale ---------- */

static void aiuto(void)
{
    puts("uso: chuwi-gpu-scelta [--attesa-ms N] [--assestamento-ms N] [--verifica-ms N] [--senza-verifica]\n"
         "  --attesa-ms N        attesa massima della comparsa delle schede (predefinito 10000)\n"
         "  --assestamento-ms N  tempo senza cambiamenti prima di decidere (predefinito 1000)\n"
         "  --verifica-ms N      tempo limite della verifica del driver Vulkan (predefinito 8000)\n"
         "  --senza-verifica     non verifica che il driver trovi un dispositivo (solo per prove)\n"
         "Imposta vendor.chuwi.gpu.{vulkan,card,motivo,cpuvulkan,fence_inaffidabile,sfocatura,pronto};\n"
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
    long verifica_ms = VERIFICA_MAX_PREDEFINITA_MS;
    int con_verifica = 1;
    struct scheda schede[SCHEDE_MAX];
    struct esito e;
    char card[32];
    int n, i, software;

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
        } else if (!strcmp(argv[i], "--senza-verifica")) {
            con_verifica = 0;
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
    scegli(schede, n, valore_forzato(), &e);

    /* il driver di un produttore deve trovare davvero un dispositivo, altrimenti ripiego */
    if (con_verifica && strcmp(e.vulkan, VK_SOFTWARE) != 0) {
        int segnale = 0, esito = verifica_driver(e.vulkan, verifica_ms, &segnale);
        if (esito == PROVA_OK) {
            registra("verifica: vulkan.%s.so ha trovato un dispositivo", e.vulkan);
        } else {
            motivo_verifica(e.vulkan, esito, segnale, e.motivo, sizeof(e.motivo));
            registra("verifica fallita: %s", e.motivo);
            e.vulkan = VK_SOFTWARE;
        }
    }
    software = strcmp(e.vulkan, VK_SOFTWARE) == 0;

    if (e.card >= 0)
        snprintf(card, sizeof(card), "/dev/dri/card%d", e.card);
    else
        card[0] = '\0';

    registra("scelta: vulkan=%s card=%s (%s)", e.vulkan, card[0] ? card : "-", e.motivo);
    imposta("vulkan", e.vulkan);
    if (card[0]) /* senza scheda la proprieta' non esiste: init non prova a copiarla */
        imposta("card", card);
    imposta("motivo", e.motivo);
    imposta("cpuvulkan", software ? CPUVULKAN_SOFTWARE : "0");
    imposta("fence_inaffidabile", software ? "true" : "false");
    imposta("sfocatura", software ? "0" : "1"); /* ro.surface_flinger.supports_background_blur */
    imposta("pronto", "1"); /* sempre per ultima */
    return 0;
}
