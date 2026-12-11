/*
 * CHUWI-ANDROID - "stadio zero" della live (binario 2-A).
 *
 * E' l'/init della ramdisk della live: gira prima dell'init di primo stadio di Android (che
 * resta nella ramdisk come /init.android). Senza il parametro "chuwi.live=" nella riga di comando
 * non fa nulla e passa subito la mano a /init.android (immagine non live: il nostro cpio e'
 * innocuo). Con "chuwi.live=ram|chiavetta|auto":
 *   1. trova la chiavetta: la partizione con PARTUUID = androidboot.boot_part_uuid (la ESP), il
 *      disco che la contiene e le partizioni sorelle per nome GPT (nessun nome di dispositivo fisso);
 *   2. sceglie la modalita' (auto = RAM se MemTotal >= somma delle partizioni di sistema + margine
 *      E se la copia, stimata da una lettura di prova della chiavetta, dura meno di COPIA_MAX_S);
 *   3. RAM: copia le partizioni erofs in file su tmpfs, collegati a loop device; chiavetta: usa le
 *      partizioni della chiavetta. In ogni caso, per ciascuna, crea un dispositivo device-mapper lineare
 *      con il nome della partizione (vold lo cerca) e un nodo di blocco in /postinstall/dev;
 *   4. metadata: copia della partizione "metadata" (ext4 gia' formattato) in un file su tmpfs, montata
 *      via loop su /metadata;
 *   5. userdata: una zram (compressa, in RAM) che device/live/live.rc collega a by-name/userdata;
 *   6. scrive il fstab del primo stadio (/first_stage_ramdisk/fstab.<hw>) con le sole voci
 *      first_stage_mount di system, vendor, product, system_ext, system_dlkm che puntano a quei nodi:
 *      il primo stadio di Android le monta e passa a system come radice. Poi passa a /init.android.
 * Nessun disco interno viene toccato: si guardano solo i dischi che contengono la ESP.
 * Messaggi: tutto va in /dev/kmsg (registro completo); a schermo (stderr) solo le poche righe di
 * avanzamento (avanza()) e gli errori fatali.
 * Un errore con "chuwi.live=" presente: messaggio su console e /dev/kmsg, pausa di 60 s, riavvio.
 * Altri due parametri (R-I, installazione su disco):
 *   chuwi.installa=1   non avvia Android: monta /proc /sys /dev, aspetta la chiavetta e lancia /chuwi-installa
 *                      --interattivo sulla console (versione a testo dell'installazione); a lavoro finito riavvia.
 *   chuwi.installato=1 il sistema installato da /chuwi-installa: come "chuwi.live=chiavetta" (stesse partizioni
 *                      erofs del disco, nodi dm in RAM_DIR/dev) ma con /data vera (la partizione userdata del
 *                      disco, nessuna zram) e /metadata montata direttamente dalla partizione (niente copia).
 * Si compila statico (gcc -static); vedere live/costruisci-stadio-zero.sh.
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <linux/dm-ioctl.h>
#include <linux/loop.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <unistd.h>

/* Margine di "auto", in MiB: la RAM che deve restare libera oltre alle partizioni copiate.
 * Android a riposo usa circa 1040 MiB (misura del capitolo 1: 1037 MiB); il resto e' lavoro di
 * sistema e di app e userdata, che sta in RAM (zram, compressa). Con 3,0 GB di sistema la soglia
 * di "auto" e' circa 5 GiB: 4 GB di RAM leggono dalla chiavetta, 6 GB e piu' copiano in RAM.
 * Nessun numero legato a un modello di macchina: si cambia solo qui. */
#define MARGINE_MIB 2048

/* Scelta automatica RAM/chiavetta (P5): oltre alla condizione sulla RAM, "auto" sceglie la RAM
 * solo se la copia di tutte le partizioni di sistema, stimata dalla velocita' di lettura della
 * chiavetta (VELOCITA_PROVA_MIB letti prima di decidere), dura meno di COPIA_MAX_S secondi: su una
 * chiavetta o una porta lenta (~40 MB/s) copiare 3 GB in RAM costa piu' di un minuto, e conviene
 * avviare dalla chiavetta. La misura si ferma comunque dopo VELOCITA_PROVA_MAX_S secondi. */
#define COPIA_MAX_S 20
#define VELOCITA_PROVA_MIB 64
#define VELOCITA_PROVA_MAX_S 4

/* Parte della RAM data a userdata (zram): spazio virtuale e tetto di memoria realmente usata
 * (il tetto fa dare "disco pieno" invece di far morire il sistema per memoria). */
#define USERDATA_VIRTUALE_PERCENTO 75
#define USERDATA_TETTO_PERCENTO 50

#define ATTESA_CHIAVETTA_S 60
#define PAUSA_ERRORE_S 60

/* Partizioni di sistema (erofs): nome GPT = punto di mount. */
static const char *const PARTI[] = {"system", "vendor", "product", "system_ext", "system_dlkm"};
#define NPARTI (sizeof(PARTI) / sizeof(PARTI[0]))
#define PARTE_METADATA "metadata"
/* Punto di mount del tmpfs della live: deve esistere gia' nell'immagine di system (la radice di
 * system "as root" ha /postinstall, inutilizzato su un dispositivo senza A/B) perche' il primo stadio
 * di Android sposta li' tutti i mount quando passa a system come radice. */
#define RAM_DIR "/postinstall"

static int kmsg_fd = -1;
static int chuwi_live = 0; /* "chuwi.live=" presente: gli errori sono fatali (pausa e riavvio) */
static int installato = 0; /* "chuwi.installato=1": sistema installato su disco (userdata e metadata vere) */

/* Solo nel registro del kernel (/dev/kmsg); senza kmsg, su stderr. */
static void logm(int livello, const char *fmt, ...)
{
    char buf[512], riga[560];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    snprintf(riga, sizeof riga, "<%d>chuwi-live: %s\n", livello, buf);
    if (kmsg_fd >= 0) {
        if (write(kmsg_fd, riga, strlen(riga)) < 0) { /* niente */ }
    } else {
        fprintf(stderr, "chuwi-live: %s\n", buf);
    }
}

/* Riga di avanzamento: nel registro e anche a schermo (stderr = console). */
static void avanza(const char *fmt, ...)
{
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    logm(6, "%s", buf);
    if (kmsg_fd >= 0) fprintf(stderr, "chuwi-live: %s\n", buf);
}

static double ora_s(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void fatale(const char *fmt, ...)
{
    char buf[400];
    int err = errno; /* prima di qualunque altra chiamata */
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    logm(3, "ERRORE: %s (errno: %s)", buf, strerror(err));
    logm(3, "la live non puo' partire: riavvio fra %d secondi", PAUSA_ERRORE_S);
    if (kmsg_fd >= 0) { /* senza kmsg, logm() ha gia' scritto su stderr */
        fprintf(stderr, "chuwi-live: ERRORE: %s (errno: %s)\n", buf, strerror(err));
        fprintf(stderr, "chuwi-live: la live non puo' partire: riavvio fra %d secondi\n", PAUSA_ERRORE_S);
    }
    sync();
    sleep(PAUSA_ERRORE_S);
    reboot(RB_AUTOBOOT);
    for (;;) pause();
}

static int leggi_file(const char *percorso, char *buf, size_t n)
{
    int fd = open(percorso, O_RDONLY | O_CLOEXEC);
    ssize_t r;
    if (fd < 0) return -1;
    r = read(fd, buf, n - 1);
    close(fd);
    if (r < 0) return -1;
    buf[r] = 0;
    return 0;
}

static int scrivi_file(const char *percorso, const char *testo)
{
    int fd = open(percorso, O_WRONLY | O_CLOEXEC);
    ssize_t r;
    if (fd < 0) return -1;
    r = write(fd, testo, strlen(testo));
    close(fd);
    return r < 0 ? -1 : 0;
}

/* Valore di "chiave=" nella riga di comando (parola intera); vale l'ULTIMA occorrenza (il menu
 * di avvio mette il proprio parametro in coda). 0 se assente. */
static int param(const char *cmdline, const char *chiave, char *out, size_t n)
{
    size_t kl = strlen(chiave);
    const char *p = cmdline;
    int trovato = 0;
    while (*p) {
        while (*p == ' ' || *p == '\n') p++;
        if (!strncmp(p, chiave, kl) && p[kl] == '=') {
            size_t i = 0;
            const char *v = p + kl + 1;
            while (*v && *v != ' ' && *v != '\n' && i + 1 < n) out[i++] = *v++;
            out[i] = 0;
            trovato = 1;
        }
        while (*p && *p != ' ' && *p != '\n') p++;
    }
    return trovato;
}

static void passa_ad_android(char **argv)
{
    char *args[] = {"/init", NULL};
    (void)argv;
    umount("/dev");
    umount("/sys");
    umount("/proc");
    execv("/init.android", args);
    /* se anche questo fallisce non c'e' altro da fare */
    fprintf(stderr, "chuwi-live: execv /init.android fallita: %s\n", strerror(errno));
    sleep(PAUSA_ERRORE_S);
    reboot(RB_AUTOBOOT);
    for (;;) pause();
}

static int trova_partuuid(const char *uuid, char *nome, size_t n);
static int disco_di(const char *parte, char *disco, size_t n);

/* Versione a testo dell'installazione (chuwi.installa=1): non si avvia Android. Si aspetta che la chiavetta
 * compaia, si da' un po' di tempo agli altri dischi (eMMC, NVMe, USB) per essere riconosciuti, poi
 * /chuwi-installa --interattivo parla con l'utente sulla console (l'ultima console= della riga di comando,
 * altrimenti lo schermo) e a fine lavoro si riavvia. Non ritorna. */
static void installa_a_testo(const char *cmdline)
{
    char uuid[128] = "", esp[64], disco[64];
    int i, st = 0, fd;
    pid_t pid;
    if (param(cmdline, "androidboot.boot_part_uuid", uuid, sizeof uuid)) {
        for (i = 0; i < ATTESA_CHIAVETTA_S * 2; i++) {
            if (!trova_partuuid(uuid, esp, sizeof esp) && !disco_di(esp, disco, sizeof disco)) break;
            usleep(500000);
        }
    }
    avanza("installazione su disco (versione a testo)");
    sleep(4);
    pid = fork();
    if (pid == 0) {
        char *args[] = {"/chuwi-installa", "--interattivo", NULL};
        setsid();
        fd = open("/dev/console", O_RDWR);
        if (fd < 0) fd = open("/dev/tty1", O_RDWR);
        if (fd >= 0) {
            dup2(fd, 0);
            dup2(fd, 1);
            dup2(fd, 2);
            if (fd > 2) close(fd);
        }
        execv("/chuwi-installa", args);
        fprintf(stderr, "chuwi-live: execv /chuwi-installa fallita: %s\n", strerror(errno));
        _exit(127);
    }
    if (pid < 0) {
        errno = EAGAIN;
        fatale("fork di /chuwi-installa");
    }
    while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
    logm(6, "installazione finita (stato %d), riavvio", st);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == 127) {
        errno = ECHILD;
        fatale("/chuwi-installa non e' riuscito a partire o e' terminato in modo anomalo");
    }
    sync();
    reboot(RB_AUTOBOOT);
    for (;;) pause();
}

/* Cerca in /sys/class/block la partizione con PARTUUID dato (senza badare alle maiuscole);
 * scrive il nome (es. sda1) in nome. 0 = trovata. */
static int trova_partuuid(const char *uuid, char *nome, size_t n)
{
    DIR *d = opendir("/sys/class/block");
    struct dirent *e;
    int trovata = -1;
    if (!d) return -1;
    while ((e = readdir(d))) {
        char p[PATH_MAX], buf[2048], *riga;
        if (e->d_name[0] == '.') continue;
        snprintf(p, sizeof p, "/sys/class/block/%s/uevent", e->d_name);
        if (leggi_file(p, buf, sizeof buf)) continue;
        for (riga = strtok(buf, "\n"); riga; riga = strtok(NULL, "\n"))
            if (!strncmp(riga, "PARTUUID=", 9) && !strcasecmp(riga + 9, uuid)) {
                snprintf(nome, n, "%.*s", (int)n - 1, e->d_name);
                trovata = 0;
            }
        if (!trovata) break;
    }
    closedir(d);
    return trovata;
}

/* Disco che contiene la partizione: dal collegamento simbolico in sysfs ".../block/<disco>/<parte>". */
static int disco_di(const char *parte, char *disco, size_t n)
{
    char p[PATH_MAX], t[PATH_MAX], *s, *s2;
    ssize_t r;
    snprintf(p, sizeof p, "/sys/class/block/%s", parte);
    r = readlink(p, t, sizeof t - 1);
    if (r < 0) return -1;
    t[r] = 0;
    s = strrchr(t, '/');
    if (!s) return -1;
    *s = 0;
    s2 = strrchr(t, '/');
    snprintf(disco, n, "%.*s", (int)n - 1, s2 ? s2 + 1 : t);
    return 0;
}

/* Nome del dispositivo (es. sda3) della partizione di nome GPT dato sul disco; 0 = trovata. */
static int parte_per_nome(const char *disco, const char *nomegpt, char *dev, size_t n)
{
    char p[PATH_MAX];
    DIR *d;
    struct dirent *e;
    int trovata = -1;
    snprintf(p, sizeof p, "/sys/class/block/%s", disco);
    d = opendir(p);
    if (!d) return -1;
    while ((e = readdir(d))) {
        char u[PATH_MAX + 300], buf[2048], *riga;
        if (strncmp(e->d_name, disco, strlen(disco))) continue;
        snprintf(u, sizeof u, "%s/%s/uevent", p, e->d_name);
        if (leggi_file(u, buf, sizeof buf)) continue;
        for (riga = strtok(buf, "\n"); riga; riga = strtok(NULL, "\n"))
            if (!strncmp(riga, "PARTNAME=", 9) && !strcmp(riga + 9, nomegpt)) {
                snprintf(dev, n, "%.*s", (int)n - 1, e->d_name);
                trovata = 0;
            }
        if (!trovata) break;
    }
    closedir(d);
    return trovata;
}

static unsigned long long dimensione_byte(const char *dev)
{
    char p[PATH_MAX], buf[64];
    snprintf(p, sizeof p, "/sys/class/block/%s/size", dev);
    if (leggi_file(p, buf, sizeof buf)) return 0;
    return strtoull(buf, NULL, 10) * 512ULL;
}

static unsigned long long memtotal_kib(void)
{
    char buf[4096], *p;
    if (leggi_file("/proc/meminfo", buf, sizeof buf)) return 0;
    p = strstr(buf, "MemTotal:");
    return p ? strtoull(p + 9, NULL, 10) : 0;
}

/* Copia "dev" (nodo in /dev) nel file "dst" (su tmpfs). Lettura diretta (O_DIRECT) per non riempire
 * la page cache della chiavetta; ripiego senza O_DIRECT + fadvise. */
static int copia(const char *src, const char *dst, unsigned long long byte)
{
    const size_t BLK = 4u << 20;
    void *buf = NULL;
    int in = open(src, O_RDONLY | O_DIRECT | O_CLOEXEC), out, diretto = 1;
    unsigned long long fatto = 0, ultimo = 0;
    if (in < 0) {
        diretto = 0;
        in = open(src, O_RDONLY | O_CLOEXEC);
    }
    if (in < 0) return -1;
    out = open(dst, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    if (out < 0) { close(in); return -1; }
    if (posix_memalign(&buf, 4096, BLK)) { close(in); close(out); errno = ENOMEM; return -1; }
    while (fatto < byte) {
        size_t chiedi = byte - fatto < BLK ? (size_t)(byte - fatto) : BLK;
        ssize_t r = read(in, buf, chiedi), w;
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) { free(buf); close(in); close(out); if (!r) errno = EIO; return -1; }
        for (w = 0; w < r;) {
            ssize_t k = write(out, (char *)buf + w, r - w);
            if (k < 0 && errno == EINTR) continue;
            if (k < 0) { free(buf); close(in); close(out); return -1; }
            w += k;
        }
        fatto += r;
        if (!diretto) posix_fadvise(in, 0, fatto, POSIX_FADV_DONTNEED);
        if (fatto - ultimo >= (512ULL << 20)) {
            logm(6, "  copiati %llu MiB di %llu", fatto >> 20, byte >> 20);
            ultimo = fatto;
        }
    }
    free(buf);
    close(in);
    close(out);
    return 0;
}

/* Misura la velocita' di lettura sequenziale di "src" (MiB/s): legge fino a VELOCITA_PROVA_MIB dall'inizio
 * (o per VELOCITA_PROVA_MAX_S secondi, il primo dei due), con O_DIRECT e blocchi da 4 MiB come copia();
 * ripiego senza O_DIRECT + fadvise DONTNEED (anche se la prima read in O_DIRECT fallisce: una sola riprova), cosi' la lettura non riempie la page cache e non
 * falsa la copia che segue. Un solo buffer da 4 MiB. 0 = misurata, -1 = non misurabile (chi chiama
 * si comporta come se la misura non ci fosse). */
static int misura_velocita(const char *src, unsigned long long byte, double *mib_s)
{
    const size_t BLK = 4u << 20;
    unsigned long long tetto = (unsigned long long)VELOCITA_PROVA_MIB << 20, fatto = 0;
    int diretto = 1, in = open(src, O_RDONLY | O_DIRECT | O_CLOEXEC);
    double t0, dt;
    void *buf = NULL;
    if (in < 0) {
        diretto = 0;
        in = open(src, O_RDONLY | O_CLOEXEC);
    }
    if (in < 0) return -1;
    if (posix_memalign(&buf, 4096, BLK)) { close(in); errno = ENOMEM; return -1; }
    if (tetto > byte) tetto = byte;
    t0 = ora_s();
    while (fatto < tetto && ora_s() - t0 < VELOCITA_PROVA_MAX_S) {
        ssize_t r = read(in, buf, BLK);
        if (r < 0 && errno == EINTR) continue;
        if (r < 0 && diretto && !fatto) { /* O_DIRECT non regge questo dispositivo: una sola riprova senza */
            close(in);
            diretto = 0;
            in = open(src, O_RDONLY | O_CLOEXEC);
            if (in < 0) { free(buf); return -1; }
            t0 = ora_s();
            continue;
        }
        if (r <= 0) { free(buf); close(in); if (!r) errno = EIO; return -1; }
        fatto += r;
        if (!diretto) posix_fadvise(in, 0, fatto, POSIX_FADV_DONTNEED);
    }
    dt = ora_s() - t0;
    free(buf);
    close(in);
    if (!fatto || dt <= 0) { errno = EIO; return -1; }
    *mib_s = (fatto / 1048576.0) / dt;
    return 0;
}

/* Crea (hot_add) una zram e ne imposta algoritmo, dimensione e tetto di memoria. Restituisce
 * il numero del dispositivo, o -1. */
static int nuova_zram(unsigned long long disksize, unsigned long long mem_limit, const char *algo)
{
    char buf[64], p[PATH_MAX];
    int id;
    if (leggi_file("/sys/class/zram-control/hot_add", buf, sizeof buf)) return -1;
    id = atoi(buf);
    snprintf(p, sizeof p, "/sys/block/zram%d/comp_algorithm", id);
    if (scrivi_file(p, algo)) logm(4, "zram%d: algoritmo %s non accettato, resta il predefinito", id, algo);
    if (mem_limit) {
        snprintf(p, sizeof p, "/sys/block/zram%d/mem_limit", id);
        snprintf(buf, sizeof buf, "%llu", mem_limit);
        if (scrivi_file(p, buf)) return -1;
    }
    snprintf(p, sizeof p, "/sys/block/zram%d/disksize", id);
    snprintf(buf, sizeof buf, "%llu", disksize);
    if (scrivi_file(p, buf)) return -1;
    return id;
}

/* Collega il file a un loop device libero e ne scrive il percorso in dev. 0 = riuscito.
 * Serve a metadata: ext4 con blocchi da 1 KiB non si monta su zram (settore logico da 4 KiB). */
static int loop_collega(const char *file, char *dev, size_t n, int sola_lettura)
{
    int ctl = open("/dev/loop-control", O_RDWR | O_CLOEXEC), nr, fd, lf;
    struct loop_config cfg;
    if (ctl < 0) return -1;
    nr = ioctl(ctl, LOOP_CTL_GET_FREE);
    close(ctl);
    if (nr < 0) return -1;
    snprintf(dev, n, "/dev/loop%d", nr);
    for (lf = 0; lf < 100 && access(dev, F_OK); lf++) usleep(50000);
    fd = open(dev, O_RDWR | O_CLOEXEC);
    lf = open(file, sola_lettura ? O_RDONLY | O_CLOEXEC : O_RDWR | O_CLOEXEC);
    if (fd < 0 || lf < 0) return -1;
    memset(&cfg, 0, sizeof cfg);
    cfg.fd = lf;
    if (sola_lettura) cfg.info.lo_flags = LO_FLAGS_READ_ONLY;
    if (ioctl(fd, LOOP_CONFIGURE, &cfg) < 0) return -1;
    close(lf);
    close(fd);
    return 0;
}

/* Crea un dispositivo device-mapper lineare in sola lettura di nome "nome" sopra il dispositivo a blocchi
 * maj:min (tutto, "settori" settori da 512 byte). Serve perche' alcuni servizi di Android (vold)
 * cercano per nome le partizioni "logical" del fstab del disco ("system", "vendor", ...) e vanno in
 * abort se il dispositivo dm non esiste; sul disco li crea il primo stadio da super. Qui la
 * "partizione logica" e' la partizione della chiavetta (o la sua copia in RAM). Scrive in dmaj:dmin
 * i numeri del nuovo dispositivo. 0 = riuscito. */
static int dm_lineare(const char *nome, unsigned maj, unsigned min, unsigned long long settori, unsigned *dmaj, unsigned *dmin)
{
    static char buf[16384] __attribute__((aligned(8)));
    struct dm_ioctl *io = (struct dm_ioctl *)buf;
    struct dm_target_spec *ts;
    char *params;
    size_t plen;
    int fd = open("/dev/mapper/control", O_RDWR | O_CLOEXEC), i;
    if (fd < 0) {
        for (i = 0; i < 100 && fd < 0; i++) { usleep(50000); fd = open("/dev/mapper/control", O_RDWR | O_CLOEXEC); }
        if (fd < 0) return -1;
    }
#define DM_INIT(flag) do { memset(buf, 0, sizeof buf); io->version[0] = 4; io->version[1] = 0; io->version[2] = 0; \
        io->data_size = sizeof buf; io->data_start = sizeof(struct dm_ioctl); io->flags = (flag); \
        snprintf(io->name, sizeof io->name, "%s", nome); } while (0)
    DM_INIT(DM_READONLY_FLAG);
    if (ioctl(fd, DM_DEV_CREATE, io) < 0) { close(fd); return -1; }
    *dmaj = major(io->dev);
    *dmin = minor(io->dev);
    DM_INIT(DM_READONLY_FLAG);
    io->target_count = 1;
    ts = (struct dm_target_spec *)(buf + io->data_start);
    ts->sector_start = 0;
    ts->length = settori;
    snprintf(ts->target_type, sizeof ts->target_type, "linear");
    params = (char *)(ts + 1);
    plen = snprintf(params, 64, "%u:%u 0", maj, min) + 1;
    ts->next = (sizeof(*ts) + plen + 7) & ~7u;
    if (ioctl(fd, DM_TABLE_LOAD, io) < 0) { close(fd); return -1; }
    DM_INIT(DM_READONLY_FLAG);
    io->flags = DM_READONLY_FLAG;
    if (ioctl(fd, DM_DEV_SUSPEND, io) < 0) { close(fd); return -1; } /* senza DM_SUSPEND_FLAG = resume */
    close(fd);
    return 0;
#undef DM_INIT
}

static void aspetta_nodo(const char *p)
{
    int i;
    for (i = 0; i < 100 && access(p, F_OK); i++) usleep(50000);
}

int main(int argc, char **argv)
{
    char cmdline[4096], modo[32] = "auto", uuid[128] = "", val[64];
    char esp[64], disco[64], dev[NPARTI][64], devmeta[64], p[PATH_MAX], q[PATH_MAX];
    unsigned long long dim[NPARTI], somma = 0, memkib, soglia, dmeta;
    int ram, i, id;
    int attesa;
    double t_copia;
    (void)argc;

    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    if (leggi_file("/proc/cmdline", cmdline, sizeof cmdline)) passa_ad_android(argv); /* niente /proc: non si tocca nulla */
    if (param(cmdline, "chuwi.installa", val, sizeof val) && !strcmp(val, "1")) {
        /* versione a testo dell'installazione: non si avvia Android */
        chuwi_live = 1;
        mount("sysfs", "/sys", "sysfs", 0, NULL);
        mount("devtmpfs", "/dev", "devtmpfs", 0, "mode=0755");
        kmsg_fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
        logm(6, "stadio zero avviato, chuwi.installa=1");
        installa_a_testo(cmdline);
    }
    if (param(cmdline, "chuwi.installato", val, sizeof val) && !strcmp(val, "1")) {
        /* sistema installato su disco: come la live "chiavetta" ma con userdata e metadata vere */
        installato = 1;
        snprintf(modo, sizeof modo, "chiavetta");
    } else if (!param(cmdline, "chuwi.live", modo, sizeof modo)) {
        /* immagine non live: non si tocca nulla */
        passa_ad_android(argv);
    }
    chuwi_live = 1;
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, "mode=0755");
    kmsg_fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    logm(6, "stadio zero avviato, %s=%s", installato ? "chuwi.installato" : "chuwi.live", installato ? "1" : modo);

    if (strcmp(modo, "ram") && strcmp(modo, "chiavetta") && strcmp(modo, "auto")) {
        logm(4, "valore di chuwi.live non valido (%s): uso auto", modo);
        snprintf(modo, sizeof modo, "auto");
    }
    if (!param(cmdline, "androidboot.boot_part_uuid", uuid, sizeof uuid)) {
        errno = ENOENT;
        fatale("manca androidboot.boot_part_uuid nella riga di comando");
    }

    /* 1. la chiavetta: ESP, disco, partizioni sorelle (si aspetta che compaiano: USB e' lenta) */
    for (attesa = 0; attesa < ATTESA_CHIAVETTA_S * 2; attesa++) {
        int ok = 1;
        if (trova_partuuid(uuid, esp, sizeof esp) || disco_di(esp, disco, sizeof disco)) { ok = 0; }
        else {
            for (i = 0; i < (int)NPARTI; i++)
                if (parte_per_nome(disco, PARTI[i], dev[i], sizeof dev[i])) ok = 0;
            if (parte_per_nome(disco, PARTE_METADATA, devmeta, sizeof devmeta)) ok = 0;
        }
        if (ok) break;
        usleep(500000);
    }
    if (attesa >= ATTESA_CHIAVETTA_S * 2) {
        errno = ENODEV;
        fatale("chiavetta non trovata entro %d s (PARTUUID %s, o partizioni di sistema mancanti)", ATTESA_CHIAVETTA_S, uuid);
    }
    avanza("chiavetta trovata (disco %s)", disco);
    logm(6, "chiavetta: disco %s (ESP %s, PARTUUID %s)", disco, esp, uuid);
    for (i = 0; i < (int)NPARTI; i++) {
        dim[i] = dimensione_byte(dev[i]);
        somma += dim[i];
        snprintf(p, sizeof p, "/dev/%s", dev[i]);
        aspetta_nodo(p);
        logm(6, "  %s = %s, %llu MiB", PARTI[i], dev[i], dim[i] >> 20);
    }
    dmeta = dimensione_byte(devmeta);
    snprintf(p, sizeof p, "/dev/%s", devmeta);
    aspetta_nodo(p);

    /* 2. modalita' */
    memkib = memtotal_kib();
    soglia = somma + ((unsigned long long)MARGINE_MIB << 20);
    if (!strcmp(modo, "ram")) ram = 1;
    else if (!strcmp(modo, "chiavetta")) ram = 0;
    else ram = (memkib * 1024ULL >= soglia);
    logm(6, "soglia di auto: MemTotal %llu MiB, partizioni di sistema %llu MiB, margine %d MiB, soglia %llu MiB: RAM sufficiente = %s",
         memkib >> 10, somma >> 20, MARGINE_MIB, soglia >> 20, memkib * 1024ULL >= soglia ? "si" : "no");
    if (ram && !strcmp(modo, "auto")) {
        /* la RAM basta: la si usa solo se la copia e' abbastanza rapida (chiavetta veloce) */
        double mib_s, stima_s;
        snprintf(p, sizeof p, "/dev/%s", dev[0]);
        if (misura_velocita(p, dim[0], &mib_s)) {
            logm(4, "velocita' della chiavetta non misurabile (%s): resta la scelta sulla sola RAM", strerror(errno));
        } else {
            stima_s = (somma / 1048576.0) / mib_s;
            ram = (stima_s <= COPIA_MAX_S);
            avanza("lettura chiavetta %.0f MiB/s, copia stimata %.0f s (limite %d s)", mib_s, stima_s, COPIA_MAX_S);
        }
    }
    avanza("modalita' %s (%s)", ram ? "RAM" : "chiavetta",
           strcmp(modo, "auto") ? "imposta dal parametro" : ram ? "automatica: RAM sufficiente e copia rapida" : "automatica: RAM scarsa o copia lenta");
    logm(6, "modalita' scelta = %s%s", ram ? "ram" : "chiavetta", strcmp(modo, "auto") ? " (imposta dal parametro)" : " (auto)");
    if (ram && memkib * 1024ULL < somma + (512ULL << 20)) {
        errno = ENOMEM;
        fatale("modalita' ram impossibile: MemTotal %llu MiB, servono almeno %llu MiB", memkib >> 10, (somma >> 20) + 512);
    }

    /* 3. userdata in zram, metadata in file su tmpfs + loop. zram0 e' dello swap di Android (fstab): non lo tocchiamo.
     * Ci serve che userdata sia zram1 (e nel fstab della live). Sul disco installato niente di tutto questo:
     * userdata e' la partizione vera (by-name di init) e metadata si monta dalla partizione. */
    if (!installato && access("/sys/block/zram0", F_OK)) {
        id = nuova_zram(4096, 0, "lz4"); /* crea zram0 se mancasse, per non scalzare l'ordine */
        (void)id;
    }
    if (!installato) {
        unsigned long long mem = memkib * 1024ULL;
        id = nuova_zram(mem / 100 * USERDATA_VIRTUALE_PERCENTO, mem / 100 * USERDATA_TETTO_PERCENTO, "zstd");
        if (id != 1) { errno = EBUSY; fatale("userdata: attesa zram1, creata zram%d", id); }
        logm(6, "userdata: zram1, %llu MiB virtuali, tetto %llu MiB di memoria", (mem / 100 * USERDATA_VIRTUALE_PERCENTO) >> 20,
             (mem / 100 * USERDATA_TETTO_PERCENTO) >> 20);
    }

    /* tmpfs della live: contiene metadata e, in modalita' ram, le copie del sistema */
    mkdir(RAM_DIR, 0700); /* niente MS_NODEV sul tmpfs: ci stanno i nodi di blocco da montare */
    snprintf(q, sizeof q, "size=%lluM,mode=0700", ((ram ? somma : 0) >> 20) + 64);
    if (mount("tmpfs", RAM_DIR, "tmpfs", MS_NOSUID, q)) fatale("mount del tmpfs %s", RAM_DIR);
    snprintf(p, sizeof p, "/dev/%s", devmeta);
    if (installato) {
        snprintf(q, sizeof q, "%s", p); /* disco installato: metadata si monta dalla partizione, senza copia */
    } else {
        if (copia(p, RAM_DIR "/metadata.img", dmeta)) fatale("copia di metadata in RAM");
        if (loop_collega(RAM_DIR "/metadata.img", q, sizeof q, 0)) fatale("collegamento di metadata a un loop device");
    }
    mkdir("/metadata", 0755);
    if (mount(q, "/metadata", "ext4", MS_NOSUID | MS_NODEV | MS_NOATIME, NULL))
        fatale("mount di /metadata (ext4 da %s)", q);
    logm(6, "metadata montata da %s", q);
    /* Etichetta SELinux della radice di /metadata (6.1): la policy non e' ancora caricata, e un ext4 appena formattato non ha
     * l'attributo sulla radice: ueventd (che parte prima che init la rietichetti) la trovava "unlabeled" e lasciava un rifiuto
     * "search" a ogni avvio. Con l'attributo scritto ora, il kernel la etichetta da solo appena la policy e' caricata.
     * Non fatale: senza, resta solo il rifiuto. */
    {
        static const char ctx[] = "u:object_r:metadata_file:s0";
        if (setxattr("/metadata", "security.selinux", ctx, sizeof ctx, 0)) logm(4, "etichetta di /metadata non scritta: %s", strerror(errno));
    }

    /* 4. sistema */
    if (ram) avanza("copia del sistema in RAM in corso (%llu MiB)", somma >> 20);
    t_copia = ora_s();
    /* Le partizioni di sistema non le monta lo stadio zero: lo fa il primo stadio di Android, che
     * monta system su /system e poi passa a system come radice (SwitchRoot: system.img e' "system as
     * root"). Qui gli si prepara tutto: in ogni caso un NODO DI BLOCCO in RAM_DIR/dev/<nome>, che il
     * fstab indica come sorgente (il primo stadio vuole in /dev solo i dischi della ESP per boot_part_uuid,
     * quindi un percorso in /dev non andrebbe bene; un nodo altrove si': e' solo un mount di un
     * dispositivo a blocchi). In modalita' ram il nodo e' un loop device sul file copiato in tmpfs
     * (il montaggio erofs "file-backed" non funziona su tmpfs: ENOTBLK, niente read_folio); in
     * modalita' chiavetta e' la partizione stessa (stessi numeri major:minor). */
    snprintf(p, sizeof p, "%s/dev", RAM_DIR);
    mkdir(p, 0755);
    for (i = 0; i < (int)NPARTI; i++) {
        char src[PATH_MAX], nodo[PATH_MAX];
        unsigned maj, min;
        snprintf(nodo, sizeof nodo, "%s/dev/%s", RAM_DIR, PARTI[i]);
        if (ram) {
            char lp[64];
            snprintf(src, sizeof src, RAM_DIR "/%s.img", PARTI[i]);
            snprintf(p, sizeof p, "/dev/%s", dev[i]);
            logm(6, "copia di %s in RAM (%llu MiB)", PARTI[i], dim[i] >> 20);
            if (copia(p, src, dim[i])) fatale("copia di %s in RAM", PARTI[i]);
            if (loop_collega(src, lp, sizeof lp, 1)) fatale("collegamento di %s a un loop device", src);
            maj = 7;
            min = (unsigned)atoi(lp + strlen("/dev/loop"));
        } else {
            snprintf(p, sizeof p, "/sys/class/block/%s/dev", dev[i]);
            if (leggi_file(p, val, sizeof val) || sscanf(val, "%u:%u", &maj, &min) != 2) fatale("numeri del dispositivo di %s", dev[i]);
        }
        {
            unsigned dmaj, dmin;
            if (dm_lineare(PARTI[i], maj, min, dim[i] / 512, &dmaj, &dmin)) fatale("creazione del dispositivo dm \"%s\"", PARTI[i]);
            maj = dmaj;
            min = dmin;
        }
        if (mknod(nodo, S_IFBLK | 0600, makedev(maj, min))) fatale("creazione del nodo %s", nodo);
        logm(6, "%s: nodo %s = dm %u:%u (%s)", PARTI[i], nodo, maj, min, ram ? "copia in RAM" : dev[i]);
    }

    if (ram) avanza("copia in RAM finita in %.0f s", ora_s() - t_copia);

    /* 5. fstab del primo stadio (/first_stage_ramdisk/fstab.<hardware>, e' quello che legge): una voce
     * first_stage_mount per partizione di sistema, con il nodo preparato sopra. userdata e swap li
     * vede solo il secondo stadio (fstab del vendor, vedi device/live/live.rc). */
    {
        char hw[64] = "chuwiandroid", dst[PATH_MAX];
        FILE *f;
        param(cmdline, "androidboot.hardware", hw, sizeof hw);
        snprintf(dst, sizeof dst, "/first_stage_ramdisk/fstab.%s", hw);
        f = fopen(dst, "w");
        if (!f) fatale("scrittura di %s", dst);
        fputs("# fstab del primo stadio della live, scritto dallo stadio zero (live/stadio-zero/chuwi-live-init.c).\n"
              "# <src>  <mnt_point>  <type>  <mnt_flags and options>  <fs_mgr_flags>\n", f);
        for (i = 0; i < (int)NPARTI; i++)
            fprintf(f, RAM_DIR "/dev/%s  /%s  erofs  ro  first_stage_mount\n", PARTI[i], PARTI[i]);
        fclose(f);
        logm(6, "fstab del primo stadio scritto in %s", dst);
    }
    avanza("avvio di Android");
    logm(6, "stadio zero finito, passo all'init di Android");
    if (kmsg_fd >= 0) close(kmsg_fd);
    passa_ad_android(argv);
    return 1;
}
