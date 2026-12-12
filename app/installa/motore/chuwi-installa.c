/*
 * CHUWI-ANDROID - motore di installazione su disco (R-I, binario I2).
 *
 * Programma C statico, nello stile dello stadio zero della live (live/stadio-zero/chuwi-live-init.c).
 * Lo usano due interfacce: la versione a testo (--interattivo, lanciata dallo stadio zero con
 * chuwi.installa=1) e l'app grafica (--elenca / --installa, righe leggibili da una macchina).
 *
 *   chuwi-installa --elenca
 *       DISCO <nome-kernel> <byte> <tipo:emmc|nvme|usb|sata|altro> <modello, spazi permessi>
 *       ESCLUSO <nome-kernel> <motivo-senza-spazi>   (troppo piccolo: "troppo-piccolo:<byte-necessari>")
 *       ELENCO: SI            (uscita 0)   oppure   ELENCO: NO (<motivo>)   (uscita 1)
 *   chuwi-installa --installa <nome-kernel> --conferma CANCELLA
 *       FASE <parola>, AVANZAMENTO <0-100>, ultima riga ESITO: SI (uscita 0) o ESITO: NO (<motivo>) (uscita 1).
 *       Senza "--conferma CANCELLA" esatto rifiuta senza toccare nulla.
 *   chuwi-installa --interattivo
 *       versione a testo: elenco numerato, conferma CANCELLA, avanzamento, esito (messaggi in italiano).
 *   --sorgente <disco>       solo per le prove: disco sorgente indicato a mano (di norma e' quello che contiene
 *                            la partizione con PARTUUID = androidboot.boot_part_uuid della riga di comando).
 *   --radice-prova <cartella> solo per le prove: /sys, /proc e /dev sono letti da <cartella>/sys, /proc, /dev
 *                            (i "dischi" sono file normali, anche la ESP si riscrive: il codice e' lo stesso).
 *   --prova-voce <file> <uuid> solo per le prove: stampa la voce di avvio riscritta da <file> con quel PARTUUID.
 * Le righe di diagnostica vanno su stderr (prefisso "chuwi-installa:"); stdout contiene solo le righe sopra.
 *
 * Regole (il codice scrive sui dischi: ogni dubbio = ci si ferma):
 *  - mai il disco sorgente (ne' alcun disco con lo stesso PARTUUID della ESP), mai mmcblk*boot*, *rpmb, zram, loop,
 *    ram, dm-, md, sr, nbd, mtdblock, dischi di sola lettura, dischi piu' piccoli dello spazio necessario (calcolato dalla sorgente: partizioni copiate allineate a 1 MiB + GPT di riserva + MIN_USERDATA,
 *    vedere spazio_necessario), partizioni (solo dischi interi),
 *    dischi con qualcosa di montato, in swap, sotto device-mapper o loop. Le esclusioni si rifanno dentro --installa.
 *  - tabella GPT nuova (primaria e di riserva, CRC32, MBR protettivo, GUID casuali), stessi nomi e tipi della
 *    sorgente nell'ordine della sorgente (esp, super, ...), poi "userdata" fino a fine disco. Non si copiano
 *    userdata, chuwi-log, chuwi-rapporti.
 *  - La tabella nuova si scrive DOPO la copia e la verifica dei dati: un'interruzione lascia un disco senza tabella
 *    (vuoto e riconoscibile), non una tabella che promette partizioni a meta'.
 *  - la voce di avvio del disco installato: una sola, col PARTUUID nuovo della ESP, senza chuwi.live= ne'
 *    chuwi.installa= ne' androidboot.chuwi_live=, con chuwi.installato=1 (lo stadio zero avvia il sistema dalle
 *    partizioni del disco con /data vero); menu nascosto. Si scrive direttamente nella FAT32 della ESP (nessun mount,
 *    nessun nodo di partizione, nessun mknod): vedere la sezione FAT32 sotto.
 *
 * ELENCO DI CIO' CHE SI LEGGE E SI SCRIVE (per le regole SELinux del servizio dell'app; <d> = disco intero,
 * <p> = una sua partizione; il nome e' validato: solo [A-Za-z0-9_-]):
 *  /dev/block/<d>  (o /dev/<d> nella ramdisk della live)   apertura dei SOLI dischi interi: lettura (GPT, copia, verifica,
 *                  scansione dei dischi per cercare il PARTUUID della sorgente), scrittura e ioctl BLKFLSBUF, BLKSSZGET,
 *                  BLKRRPART solo sul disco di destinazione. Mai nodi di partizione, mai mknod/mount.
 *  /proc/cmdline                       androidboot.boot_part_uuid (sorgente); mancando, serve --sorgente
 *  /proc/self/mountinfo                (disco in uso: major:minor di <d> e <p>)          obbligatorio per la sicurezza
 *  /proc/swaps                         (disco in swap)
 *  /sys/class/block/                   elenco dei nomi (opendir)
 *  /sys/class/block/<d>/size, ro, dev  dimensione, sola lettura, major:minor
 *  /sys/class/block/<n>/partition      (esistenza) per scartare le partizioni; <n> = qualunque nome dell'elenco
 *  /sys/class/block/<d>/<p>/partition  (esistenza) e /sys/class/block/<p>/dev   le partizioni di <d> per il controllo mountinfo
 *  /sys/class/block/<d> (symlink)      readlink: tipo usb/sata dal percorso      (facoltativo: senza, tipo "altro")
 *  /sys/class/block/<d>/device/model, vendor (sd), name e type (mmc)             (facoltativi: senza, "disco senza nome")
 *  /sys/class/block/<d>/holders/, <d>/<p>/holders/ e /sys/class/block/loopN/loop/backing_file
 *                  (facoltativi, servono solo nella ramdisk della live: dischi sotto device-mapper o loop; se non
 *                  leggibili si ignorano e restano mountinfo e swaps)
 *  getrandom(2)                        GUID casuali (nessun file)
 * Non si usano /sys/class/block/<d>/removable ne' /dev/urandom ne' directory temporanee. Scritture: solo sul nodo del
 * disco di destinazione.
 * Si compila statico: gcc -static -O2 -Wall -Werror (vedere live/costruisci-stadio-zero.sh).
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <unistd.h>

#define SETTORE 512u
#define ALLINEA 2048u /* settori in 1 MiB */
#define MIN_USERDATA (2ULL << 30)
#define BLK (4u << 20)
#define TESTA_ZERO_MIB 16
#define MAX_VOCI 128
#define MAX_DISCHI 64
#define TITOLO_VOCE "AOSP Live"

/* Percentuali dell'avanzamento: pulizia 0-2, copia 2-52, userdata 52-55, verifica dei dati 55-88,
 * avvio (voce nella ESP) 88-94, tabella 94-98, controllo finale 98-100. */
#define P_PULIZIA 0
#define P_COPIA 2
#define P_COPIA_SPAN 50
#define P_USERDATA 52
#define P_VERIFICA 55
#define P_VERIFICA_SPAN 33
#define P_AVVIO 88
#define P_TABELLA 94
#define P_FINALE 98

static char radice[PATH_MAX] = ""; /* prefisso della radice di prova */
static int modo_testo = 0;         /* messaggi per una persona invece che per l'app */
static int pct_stampata = -1;

static const uint8_t TIPO_DATI_LINUX[16] = {0xAF, 0x3D, 0xC6, 0x0F, 0x83, 0x84, 0x72, 0x47,
                                            0x8E, 0x79, 0x3D, 0x69, 0xD8, 0x47, 0x7D, 0xE4};

/* ---------------------------------------------------------------- utilita' */

static void diag(const char *fmt, ...)
{
    va_list ap;
    fprintf(stderr, "chuwi-installa: ");
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
}

static void percorso(char *out, size_t n, const char *fmt, ...)
{
    char tmp[PATH_MAX];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(tmp, sizeof tmp, fmt, ap);
    va_end(ap);
    snprintf(out, n, "%s%s", radice, tmp);
}

static void err_set(char *err, size_t n, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(err, n, fmt, ap);
    va_end(ap);
}

static uint32_t crc_tab[256];
static void crc_init(void)
{
    uint32_t i, k, c;
    for (i = 0; i < 256; i++) {
        c = i;
        for (k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        crc_tab[i] = c;
    }
}
static uint32_t crc32_agg(uint32_t crc, const void *buf, size_t n)
{
    const uint8_t *p = buf;
    crc = ~crc;
    while (n--) crc = crc_tab[(crc ^ *p++) & 0xFF] ^ (crc >> 8);
    return ~crc;
}

static void put16(uint8_t *p, uint16_t v) { p[0] = v & 0xFF; p[1] = v >> 8; }
static void put32(uint8_t *p, uint32_t v) { int i; for (i = 0; i < 4; i++) p[i] = (v >> (8 * i)) & 0xFF; }
static void put64(uint8_t *p, uint64_t v) { int i; for (i = 0; i < 8; i++) p[i] = (v >> (8 * i)) & 0xFF; }
static uint32_t get32(const uint8_t *p) { return p[0] | (p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint64_t get64(const uint8_t *p) { return get32(p) | ((uint64_t)get32(p + 4) << 32); }

static void guid_str(const uint8_t *g, char *out)
{
    snprintf(out, 37, "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x", g[3], g[2], g[1], g[0], g[5], g[4],
             g[7], g[6], g[8], g[9], g[10], g[11], g[12], g[13], g[14], g[15]);
}

static int leggi_testo(const char *p, char *buf, size_t n)
{
    int fd = open(p, O_RDONLY | O_CLOEXEC);
    ssize_t r;
    if (fd < 0) return -1;
    r = read(fd, buf, n - 1);
    close(fd);
    if (r < 0) return -1;
    while (r > 0 && (buf[r - 1] == '\n' || buf[r - 1] == ' ' || buf[r - 1] == '\r' || buf[r - 1] == '\t')) r--;
    buf[r] = 0;
    return 0;
}

static int leggi_u64(const char *p, unsigned long long *v)
{
    char b[64];
    if (leggi_testo(p, b, sizeof b) || !b[0]) return -1;
    *v = strtoull(b, NULL, 10);
    return 0;
}

static ssize_t leggi_tutto(int fd, void *buf, size_t n, off_t off)
{
    size_t fatto = 0;
    while (fatto < n) {
        ssize_t r = pread(fd, (char *)buf + fatto, n - fatto, off + fatto);
        if (r < 0 && errno == EINTR) continue;
        if (r < 0) return -1;
        if (r == 0) break;
        fatto += r;
    }
    return fatto;
}

static int scrivi_tutto(int fd, const void *buf, size_t n, off_t off)
{
    size_t fatto = 0;
    while (fatto < n) {
        ssize_t w = pwrite(fd, (const char *)buf + fatto, n - fatto, off + fatto);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) { if (w == 0) errno = EIO; return -1; }
        fatto += w;
    }
    return 0;
}

static int cmp_str(const void *a, const void *b) { return strcmp((const char *)a, (const char *)b); }

/* ---------------------------------------------------------------- uscita (macchina o persona) */

static const char *descrizione_fase(const char *f, char *buf, size_t n)
{
    if (!strcmp(f, "pulizia")) return "Preparazione del disco";
    if (!strcmp(f, "userdata")) return "Preparazione dello spazio per i dati";
    if (!strcmp(f, "verifica")) return "Verifica";
    if (!strcmp(f, "tabella")) return "Scrittura della tabella delle partizioni";
    if (!strcmp(f, "avvio")) return "Configurazione dell'avvio";
    snprintf(buf, n, "Copia della partizione %s", f);
    return buf;
}

static void fase(const char *f)
{
    char b[96];
    if (modo_testo) printf("\n%s...\n", descrizione_fase(f, b, sizeof b));
    else printf("FASE %s\n", f);
    fflush(stdout);
}

/* Stampa ogni percentuale intera (almeno una riga per 1%), mai all'indietro; a testo solo i multipli di 10. */
static void avanza(int p)
{
    if (p > 100) p = 100;
    while (pct_stampata < p) {
        pct_stampata++;
        if (modo_testo) {
            if (pct_stampata % 10 == 0) { printf("  %d%%\n", pct_stampata); fflush(stdout); }
        } else {
            printf("AVANZAMENTO %d\n", pct_stampata);
            fflush(stdout);
        }
    }
}

static void avanza_su(int base, int span, unsigned long long fatto, unsigned long long tot)
{
    avanza(base + (tot ? (int)((unsigned long long)span * fatto / tot) : span));
}

/* ---------------------------------------------------------------- GPT */

struct gpt_voce {
    uint8_t tipo[16], guid[16], nome_raw[72];
    uint64_t primo, ultimo, attr;
    char nome[40];
};
struct gpt {
    uint8_t guid_disco[16];
    uint64_t primo_utile, ultimo_utile;
    int n;
    struct gpt_voce v[MAX_VOCI];
};

static void nome_ascii(const uint8_t *raw, char *out)
{
    int i;
    for (i = 0; i < 36; i++) {
        unsigned ch = raw[2 * i] | (raw[2 * i + 1] << 8);
        if (!ch) break;
        out[i] = ch < 128 && ch >= 32 ? (char)ch : '?';
    }
    out[i] = 0;
}

/* Legge e controlla (firma, CRC dell'intestazione e della tabella) la GPT primaria. 0 = valida. */
static int leggi_gpt(int fd, uint64_t settori, struct gpt *g)
{
    /* buffer allineati e letture a multipli di 512: il descrittore puo' essere aperto con O_DIRECT */
    static uint8_t h[4096] __attribute__((aligned(4096))), ent[MAX_VOCI * 128] __attribute__((aligned(4096)));
    uint32_t crc, n, es;
    uint64_t lba;
    int i;
    if (leggi_tutto(fd, h, SETTORE, SETTORE) != SETTORE) return -1;
    if (memcmp(h, "EFI PART", 8)) return -1;
    if (get32(h + 12) != 92) return -1;
    crc = get32(h + 16);
    put32(h + 16, 0);
    if (crc32_agg(0, h, 92) != crc) return -1;
    if (get64(h + 24) != 1) return -1;
    n = get32(h + 80);
    es = get32(h + 84);
    lba = get64(h + 72);
    if (es != 128 || n == 0 || n > MAX_VOCI || lba < 2 || lba + 32 > settori) return -1;
    if (leggi_tutto(fd, ent, MAX_VOCI * 128, (off_t)lba * SETTORE) != MAX_VOCI * 128) return -1;
    if (crc32_agg(0, ent, (size_t)n * 128) != get32(h + 88)) return -1;
    memset(g, 0, sizeof *g);
    memcpy(g->guid_disco, h + 56, 16);
    g->primo_utile = get64(h + 40);
    g->ultimo_utile = get64(h + 48);
    for (i = 0; i < (int)n; i++) {
        const uint8_t *e = ent + 128 * i;
        struct gpt_voce *v;
        static const uint8_t zero[16];
        if (!memcmp(e, zero, 16)) continue;
        v = &g->v[g->n++];
        memcpy(v->tipo, e, 16);
        memcpy(v->guid, e + 16, 16);
        v->primo = get64(e + 32);
        v->ultimo = get64(e + 40);
        v->attr = get64(e + 48);
        memcpy(v->nome_raw, e + 56, 72);
        nome_ascii(e + 56, v->nome);
        if (v->ultimo < v->primo || v->ultimo >= settori) return -1;
    }
    return 0;
}

/* ---------------------------------------------------------------- scelta dei dischi */

struct disco {
    char nome[64];
    unsigned long long byte;
    char tipo[8];
    char modello[128];
    char motivo[48]; /* vuoto = adatto */
};

struct sorgente {
    char uuid[64];  /* PARTUUID della ESP */
    char disco[64]; /* nome-kernel del disco che la contiene */
    unsigned long long necessario; /* byte minimi di un disco di destinazione (spazio_necessario); 0 = non calcolato */
};

/* Spazio minimo di un disco di destinazione, dalla GPT della sorgente: stessa disposizione di installa() (le partizioni
 * copiate, cioe' tutte tranne userdata, chuwi-log e chuwi-rapporti, una dopo l'altra a partire da 1 MiB e ciascuna
 * allineata a 1 MiB; la GPT primaria sta nel primo MiB), poi MIN_USERDATA per i dati, poi i 33 settori della GPT di
 * riserva. E' l'unica definizione: la usano --elenca, --interattivo e --installa. 0 = ok, -1 = sorgente anomala. */
static int spazio_necessario(const struct gpt *g, unsigned long long *out)
{
    uint64_t cursore = ALLINEA;
    int i, esp = 0, super = 0, meta = 0;
    for (i = 0; i < g->n; i++) {
        uint64_t len = g->v[i].ultimo - g->v[i].primo + 1;
        const char *n = g->v[i].nome;
        if (!strcmp(n, "userdata") || !strcmp(n, "chuwi-log") || !strcmp(n, "chuwi-rapporti")) continue;
        if (!n[0]) return -1;
        if (!strcmp(n, "esp")) esp = 1;
        if (!strcmp(n, "super")) super = 1;
        if (!strcmp(n, "metadata")) meta = 1;
        cursore = (cursore + len + ALLINEA - 1) / ALLINEA * ALLINEA;
    }
    if (!esp || !super || !meta) return -1;
    *out = (cursore + (MIN_USERDATA / SETTORE) + 33) * SETTORE;
    return 0;
}

static int nome_valido(const char *n)
{
    size_t i, l = strlen(n);
    if (!l || l > 40) return 0;
    for (i = 0; i < l; i++)
        if (!isalnum((unsigned char)n[i]) && n[i] != '_' && n[i] != '-') return 0;
    return 1;
}

static int e_parte_di(const char *dev, const char *disco)
{
    /* dev = "/dev/nvme0n1p2" o "/dev/sda1" o "/dev/sda"; vero se e' il disco o una sua partizione */
    char base[80];
    const char *r;
    snprintf(base, sizeof base, "/dev/%s", disco);
    if (strncmp(dev, base, strlen(base))) return 0;
    r = dev + strlen(base);
    if (!*r) return 1;
    if (*r == 'p') r++;
    if (!*r) return 0;
    for (; *r; r++)
        if (!isdigit((unsigned char)*r)) return 0;
    return 1;
}

static int elenca_parti(const char *disco, char parti[][64], int max)
{
    char p[PATH_MAX], q[PATH_MAX + 300];
    DIR *d;
    struct dirent *e;
    int n = 0;
    percorso(p, sizeof p, "/sys/class/block/%s", disco);
    d = opendir(p);
    if (!d) return 0;
    while ((e = readdir(d))) {
        if (strncmp(e->d_name, disco, strlen(disco)) || !strcmp(e->d_name, disco)) continue;
        snprintf(q, sizeof q, "%s/%s/partition", p, e->d_name);
        if (access(q, F_OK)) continue;
        if (n < max) snprintf(parti[n++], 64, "%s", e->d_name);
    }
    closedir(d);
    return n;
}

static int dir_non_vuota(const char *p)
{
    DIR *d = opendir(p);
    struct dirent *e;
    int si = 0;
    if (!d) return 0;
    while ((e = readdir(d)))
        if (strcmp(e->d_name, ".") && strcmp(e->d_name, "..")) { si = 1; break; }
    closedir(d);
    return si;
}

/* Il disco (o una sua partizione) e' montato, in swap, sotto device-mapper o collegato a un loop?
 * Ritorna il motivo ("montato" / "in-uso") oppure NULL. */
static const char *in_uso(const char *disco)
{
    char parti[64][64], p[PATH_MAX], majmin[64][32], riga[1024], b[64];
    int np = elenca_parti(disco, parti, 64), i, nm = 0;
    FILE *f;
    DIR *d;
    struct dirent *e;

    percorso(p, sizeof p, "/sys/class/block/%s/dev", disco);
    if (!leggi_testo(p, b, sizeof b)) snprintf(majmin[nm++], 32, "%s", b);
    for (i = 0; i < np && nm < 64; i++) {
        percorso(p, sizeof p, "/sys/class/block/%s/dev", parti[i]);
        if (!leggi_testo(p, b, sizeof b)) snprintf(majmin[nm++], 32, "%s", b);
    }
    percorso(p, sizeof p, "/proc/self/mountinfo");
    f = fopen(p, "r");
    if (f) {
        while (fgets(riga, sizeof riga, f)) {
            char *s = riga, *tok;
            int k;
            for (k = 0; k < 2 && (tok = strsep(&s, " ")); k++) {}
            tok = strsep(&s, " ");
            if (!tok) continue;
            for (i = 0; i < nm; i++)
                if (!strcmp(tok, majmin[i])) { fclose(f); return "montato"; }
        }
        fclose(f);
    }
    percorso(p, sizeof p, "/proc/swaps");
    f = fopen(p, "r");
    if (f) {
        while (fgets(riga, sizeof riga, f)) {
            char *sp = strchr(riga, ' ');
            if (sp) *sp = 0;
            if (e_parte_di(riga, disco)) { fclose(f); return "in-uso"; }
        }
        fclose(f);
    }
    percorso(p, sizeof p, "/sys/class/block/%s/holders", disco);
    if (dir_non_vuota(p)) return "in-uso";
    for (i = 0; i < np; i++) {
        percorso(p, sizeof p, "/sys/class/block/%s/%s/holders", disco, parti[i]);
        if (dir_non_vuota(p)) return "in-uso";
    }
    percorso(p, sizeof p, "/sys/class/block");
    d = opendir(p);
    if (d) {
        while ((e = readdir(d))) {
            char q[PATH_MAX + 300], bf[PATH_MAX];
            if (strncmp(e->d_name, "loop", 4)) continue;
            snprintf(q, sizeof q, "%s/%s/loop/backing_file", p, e->d_name);
            if (!leggi_testo(q, bf, sizeof bf) && e_parte_di(bf, disco)) { closedir(d); return "in-uso"; }
        }
        closedir(d);
    }
    return NULL;
}

static void tipo_e_modello(const char *n, char *tipo, size_t nt, char *mod, size_t nm)
{
    char p[PATH_MAX], t[PATH_MAX], v[128] = "", m[128] = "";
    ssize_t r;
    snprintf(tipo, nt, "altro");
    if (!strncmp(n, "nvme", 4)) {
        snprintf(tipo, nt, "nvme");
        percorso(p, sizeof p, "/sys/class/block/%s/device/model", n);
        leggi_testo(p, m, sizeof m);
    } else if (!strncmp(n, "mmcblk", 6)) {
        char ty[32] = "";
        percorso(p, sizeof p, "/sys/class/block/%s/device/type", n);
        leggi_testo(p, ty, sizeof ty);
        snprintf(tipo, nt, !strcmp(ty, "SD") ? "altro" : "emmc");
        percorso(p, sizeof p, "/sys/class/block/%s/device/name", n);
        leggi_testo(p, m, sizeof m);
    } else if (!strncmp(n, "sd", 2)) {
        percorso(p, sizeof p, "/sys/class/block/%s", n);
        r = readlink(p, t, sizeof t - 1);
        if (r > 0) {
            t[r] = 0;
            if (strstr(t, "/usb")) snprintf(tipo, nt, "usb");
            else if (strstr(t, "/ata")) snprintf(tipo, nt, "sata");
        }
        percorso(p, sizeof p, "/sys/class/block/%s/device/vendor", n);
        leggi_testo(p, v, sizeof v);
        percorso(p, sizeof p, "/sys/class/block/%s/device/model", n);
        leggi_testo(p, m, sizeof m);
    } else {
        percorso(p, sizeof p, "/sys/class/block/%s/device/model", n);
        leggi_testo(p, m, sizeof m);
    }
    {
        char tot[260];
        size_t i, o = 0;
        if (v[0] && strncmp(m, v, strlen(v))) snprintf(tot, sizeof tot, "%s %s", v, m);
        else snprintf(tot, sizeof tot, "%s", m);
        for (i = 0; tot[i] && o + 1 < nm; i++) {
            unsigned char c = tot[i];
            if (c < 32 || c > 126) c = ' ';
            if (c == ' ' && o && mod[o - 1] == ' ') continue; /* spazi doppi */
            mod[o++] = c;
        }
        while (o && mod[o - 1] == ' ') o--;
        mod[o] = 0;
        if (!o) snprintf(mod, nm, "disco senza nome");
    }
}

/* Nodo del disco INTERO: in Android sta in /dev/block/<nome>, altrimenti (ramdisk della live) in /dev/<nome>.
 * Non si apre mai il nodo di una partizione: le partizioni si raggiungono con gli scostamenti della GPT. */
static void nodo_disco(const char *nome, char *out, size_t n)
{
    percorso(out, n, "/dev/block/%s", nome);
    if (access(out, F_OK)) percorso(out, n, "/dev/%s", nome);
}

static int apri_disco(const char *nome, int flags)
{
    char p[PATH_MAX];
    nodo_disco(nome, p, sizeof p);
    return open(p, flags | O_CLOEXEC);
}

/* GPT di un disco intero (sola lettura). 0 = letta. */
static int gpt_di_disco(const char *nome, struct gpt *g)
{
    int fd = apri_disco(nome, O_RDONLY);
    off_t sz;
    int r;
    if (fd < 0) return -1;
    sz = lseek(fd, 0, SEEK_END);
    r = sz < 0 ? -1 : leggi_gpt(fd, (uint64_t)sz / SETTORE, g);
    close(fd);
    return r;
}

static int ha_partuuid(const struct gpt *g, const char *uuid)
{
    int i;
    char s[40];
    for (i = 0; i < g->n; i++) {
        guid_str(g->v[i].guid, s);
        if (!strcasecmp(s, uuid)) return 1;
    }
    return 0;
}

static int elenco_nomi(char nomi[][64], int max)
{
    char p[PATH_MAX];
    DIR *d;
    struct dirent *e;
    int n = 0;
    percorso(p, sizeof p, "/sys/class/block");
    d = opendir(p);
    if (!d) return -1;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        if (n < max) snprintf(nomi[n++], 64, "%s", e->d_name);
    }
    closedir(d);
    qsort(nomi, n, 64, cmp_str);
    return n;
}

/* Motivo di esclusione per nome (senza leggere il disco) o NULL. */
static const char *esclusione_per_nome(const char *n)
{
    static const char *const virtuali[] = {"loop", "ram", "zram", "dm-", "md", "nbd", "sr", "fd", "mtdblock", "nullb", NULL};
    int i;
    char p[PATH_MAX];
    for (i = 0; virtuali[i]; i++)
        if (!strncmp(n, virtuali[i], strlen(virtuali[i]))) return "virtuale";
    if (!strncmp(n, "mmcblk", 6)) {
        size_t l = strlen(n);
        if (strstr(n, "boot") || (l >= 4 && !strcmp(n + l - 4, "rpmb"))) return "area-speciale-mmc";
    }
    percorso(p, sizeof p, "/sys/class/block/%s/partition", n);
    if (!access(p, F_OK)) return "partizione";
    return NULL;
}

/* Valuta un disco: riempie d (nome, dimensione, tipo, modello, motivo). Il disco sorgente e' quello di s. */
static void valuta_disco(const char *n, const struct sorgente *s, struct disco *d)
{
    const char *m;
    char p[PATH_MAX];
    unsigned long long v = 0;
    memset(d, 0, sizeof *d);
    snprintf(d->nome, sizeof d->nome, "%s", n);
    tipo_e_modello(n, d->tipo, sizeof d->tipo, d->modello, sizeof d->modello);
    percorso(p, sizeof p, "/sys/class/block/%s/size", n);
    if (!leggi_u64(p, &v)) d->byte = v * 512ULL;
    if ((m = esclusione_per_nome(n))) { snprintf(d->motivo, sizeof d->motivo, "%s", m); return; }
    percorso(p, sizeof p, "/sys/class/block/%s/ro", n);
    if (!leggi_u64(p, &v) && v) { snprintf(d->motivo, sizeof d->motivo, "sola-lettura"); return; }
    if (!d->byte) { snprintf(d->motivo, sizeof d->motivo, "dimensione-sconosciuta"); return; }
    if (!strcmp(n, s->disco)) { snprintf(d->motivo, sizeof d->motivo, "sorgente"); return; }
    {
        struct gpt g;
        if (!gpt_di_disco(n, &g) && ha_partuuid(&g, s->uuid)) { snprintf(d->motivo, sizeof d->motivo, "sorgente"); return; }
    }
    if ((m = in_uso(n))) { snprintf(d->motivo, sizeof d->motivo, "%s", m); return; }
    /* la dimensione per ultima: la chiavetta della live (e i suoi cloni) e' piu' piccola del necessario (userdata segnaposto)
     * e deve uscire come "sorgente", mai come "troppo-piccolo" */
    if (!s->necessario) { snprintf(d->motivo, sizeof d->motivo, "spazio-necessario-sconosciuto"); return; }
    if (d->byte < s->necessario) snprintf(d->motivo, sizeof d->motivo, "troppo-piccolo:%llu", s->necessario);
}

/* Trova la sorgente: forzata (--sorgente) o dal PARTUUID della riga di comando. 0 = trovata. */
static int trova_sorgente(const char *forzata, struct sorgente *s, char *err, size_t en)
{
    char nomi[512][64], cmd[8192], p[PATH_MAX];
    int n, i;
    memset(s, 0, sizeof *s);
    if (forzata) {
        struct gpt g;
        if (!nome_valido(forzata)) { err_set(err, en, "sorgente-non-valida"); return -1; }
        if (gpt_di_disco(forzata, &g)) { err_set(err, en, "sorgente-senza-gpt"); return -1; }
        for (i = 0; i < g.n; i++)
            if (!strcmp(g.v[i].nome, "esp")) { guid_str(g.v[i].guid, s->uuid); break; }
        if (!s->uuid[0]) { err_set(err, en, "sorgente-senza-esp"); return -1; }
        if (spazio_necessario(&g, &s->necessario)) { err_set(err, en, "sorgente-spazio-non-calcolabile"); return -1; }
        snprintf(s->disco, sizeof s->disco, "%s", forzata);
        return 0;
    }
    percorso(p, sizeof p, "/proc/cmdline");
    if (leggi_testo(p, cmd, sizeof cmd)) { err_set(err, en, "riga-di-comando-illeggibile"); return -1; }
    {
        char *t = strstr(cmd, "androidboot.boot_part_uuid=");
        size_t k = 0;
        while (t && t != cmd && t[-1] != ' ') t = strstr(t + 1, "androidboot.boot_part_uuid=");
        if (!t) { err_set(err, en, "sorgente-non-determinabile"); return -1; }
        t += strlen("androidboot.boot_part_uuid=");
        while (t[k] && t[k] != ' ' && k + 1 < sizeof s->uuid) { s->uuid[k] = t[k]; k++; }
        s->uuid[k] = 0;
    }
    if (strlen(s->uuid) != 36) { err_set(err, en, "partuuid-non-valido"); return -1; }
    n = elenco_nomi(nomi, 512);
    if (n < 0) { err_set(err, en, "sysfs-illeggibile"); return -1; }
    for (i = 0; i < n; i++) {
        struct gpt g;
        if (esclusione_per_nome(nomi[i])) continue;
        if (!gpt_di_disco(nomi[i], &g) && ha_partuuid(&g, s->uuid)) {
            if (spazio_necessario(&g, &s->necessario)) { err_set(err, en, "sorgente-spazio-non-calcolabile"); return -1; }
            snprintf(s->disco, sizeof s->disco, "%s", nomi[i]);
            return 0;
        }
    }
    err_set(err, en, "disco-sorgente-non-trovato");
    return -1;
}

static int scansiona(const struct sorgente *s, struct disco *v, int max, char *err, size_t en)
{
    char nomi[512][64];
    int n = elenco_nomi(nomi, 512), i, k = 0;
    if (n < 0) { err_set(err, en, "sysfs-illeggibile"); return -1; }
    for (i = 0; i < n && k < max; i++) valuta_disco(nomi[i], s, &v[k++]);
    return k;
}

/* ---------------------------------------------------------------- voce di avvio */

static int token_da_togliere(const char *t)
{
    static const char *const via[] = {"chuwi.live=", "chuwi.installa=", "chuwi.installato=", "androidboot.chuwi_live=", NULL};
    int i;
    for (i = 0; via[i]; i++)
        if (!strncmp(t, via[i], strlen(via[i]))) return 1;
    return 0;
}

/* Dalla voce della sorgente a quella del disco installato. 0 = fatto. */
static int genera_voce(const char *in, const char *uuid, char *out, size_t n)
{
    char copia[4096], *s, *riga;
    size_t o = 0;
    int ha_options = 0;
    snprintf(copia, sizeof copia, "%s", in);
    o += snprintf(out + o, n - o, "title   %s\n", TITOLO_VOCE);
    for (s = copia; (riga = strsep(&s, "\n"));) {
        size_t l = strlen(riga);
        while (l && (riga[l - 1] == '\r' || riga[l - 1] == ' ')) riga[--l] = 0;
        if (!l) continue;
        if (!strncmp(riga, "title", 5) || !strncmp(riga, "sort-key", 8)) continue;
        if (!strncmp(riga, "options", 7) && (riga[7] == ' ' || riga[7] == '\t')) {
            char *t, *r = riga + 7, nuovo[2048] = "";
            int visto_uuid = 0;
            while ((t = strsep(&r, " \t"))) {
                if (!*t || token_da_togliere(t)) continue;
                if (!strncmp(t, "androidboot.boot_part_uuid=", 27)) {
                    if (visto_uuid) continue;
                    visto_uuid = 1;
                    snprintf(nuovo + strlen(nuovo), sizeof nuovo - strlen(nuovo), "%sandroidboot.boot_part_uuid=%s", nuovo[0] ? " " : "", uuid);
                    continue;
                }
                snprintf(nuovo + strlen(nuovo), sizeof nuovo - strlen(nuovo), "%s%s", nuovo[0] ? " " : "", t);
            }
            if (!visto_uuid) snprintf(nuovo + strlen(nuovo), sizeof nuovo - strlen(nuovo), "%sandroidboot.boot_part_uuid=%s", nuovo[0] ? " " : "", uuid);
            o += snprintf(out + o, n - o, "options %s chuwi.installato=1\n", nuovo);
            ha_options = 1;
            continue;
        }
        o += snprintf(out + o, n - o, "%s\n", riga);
    }
    if (!ha_options || o + 1 >= n) return -1;
    return 0;
}

/* ---------------------------------------------------------------- installazione */

struct parte {
    char nome[40];
    uint8_t tipo[16], guid[16], nome_raw[72];
    uint64_t attr, s_primo, d_primo, d_ultimo;
    uint32_t crc;
    int copia; /* 1 = si copia dalla sorgente; 0 = userdata */
};

static int nome_da_non_copiare(const char *n)
{
    return !strcmp(n, "userdata") || !strcmp(n, "chuwi-log") || !strcmp(n, "chuwi-rapporti");
}

static int guid_casuale(uint8_t *g)
{
    ssize_t r;
    do r = getrandom(g, 16, 0); while (r < 0 && errno == EINTR);
    if (r != 16) return -1;
    g[7] = (g[7] & 0x0F) | 0x40; /* UUID versione 4 */
    g[8] = (g[8] & 0x3F) | 0x80;
    return 0;
}

static int apri_lettura_diretta(const char *p, int *diretto)
{
    int fd = open(p, O_RDONLY | O_DIRECT | O_CLOEXEC);
    *diretto = 1;
    if (fd < 0) {
        *diretto = 0;
        fd = open(p, O_RDONLY | O_CLOEXEC);
    }
    return fd;
}

/* Legge dal disco evitando la cache: O_DIRECT, o (file di prova) fadvise. */
static ssize_t leggi_blocco(int fd, int diretto, void *buf, size_t n, off_t off)
{
    ssize_t r = leggi_tutto(fd, buf, n, off);
    if (!diretto && r > 0) posix_fadvise(fd, off, r, POSIX_FADV_DONTNEED);
    return r;
}

static void scrivi_gpt_buf(uint8_t *ent, const struct parte *pt, int n)
{
    int i;
    memset(ent, 0, MAX_VOCI * 128);
    for (i = 0; i < n; i++) {
        uint8_t *e = ent + 128 * i;
        memcpy(e, pt[i].tipo, 16);
        memcpy(e + 16, pt[i].guid, 16);
        put64(e + 32, pt[i].d_primo);
        put64(e + 40, pt[i].d_ultimo);
        put64(e + 48, pt[i].attr);
        memcpy(e + 56, pt[i].nome_raw, 72);
    }
}

static void intestazione(uint8_t *h, uint64_t corrente, uint64_t altra, uint64_t primo, uint64_t ultimo, const uint8_t *guid_disco,
                         uint64_t lba_ent, uint32_t crc_ent)
{
    memset(h, 0, SETTORE);
    memcpy(h, "EFI PART", 8);
    put32(h + 8, 0x00010000);
    put32(h + 12, 92);
    put64(h + 24, corrente);
    put64(h + 32, altra);
    put64(h + 40, primo);
    put64(h + 48, ultimo);
    memcpy(h + 56, guid_disco, 16);
    put64(h + 72, lba_ent);
    put32(h + 80, MAX_VOCI);
    put32(h + 84, 128);
    put32(h + 88, crc_ent);
    put32(h + 16, crc32_agg(0, h, 92));
}

/* ---------------------------------------------------------------- FAT32 (solo la ESP del disco installato)
 * La voce di avvio si riscrive direttamente nella FAT32 della ESP, lavorando sul nodo del disco INTERO con lo
 * scostamento della partizione: niente mount, niente nodi di partizione. Il codice e' prudente: ogni scostamento e'
 * controllato contro i confini della partizione, le catene di cluster hanno un tetto, i file non crescono mai oltre i
 * cluster che hanno gia' (si accorciano, liberando la coda) e non si creano ne' si spostano voci di directory. */

#define FAT_MAX_CATENA 4096
#define FAT_MAX_DIR (1u << 20)
#define FAT_MAX_VOCI 256
#define FAT_MAX_CLUSTER_BYTE (256u << 10)

struct fat {
    int fd;
    uint64_t base, len; /* scostamento e lunghezza della partizione sul disco */
    uint32_t bps, spc, cs, res, nfat, fatsz, root, nclus, fsinfo;
    uint64_t fat_off, dati_off; /* relativi alla partizione */
};

struct fvoce {
    char nome[64];
    uint8_t attr;
    uint32_t primo, dim;
    uint64_t off_breve, off_lfn[20];
    int nlfn;
};

static uint16_t le16(const uint8_t *p) { return p[0] | (p[1] << 8); }

static int fat_rd(const struct fat *f, uint64_t off, void *buf, size_t n)
{
    uint64_t a, e;
    void *b;
    int r = -1;
    if (off > f->len || n > f->len - off) return -1;
    a = off & ~511ULL;
    e = (off + n + 511) & ~511ULL;
    if (e > f->len) { /* la partizione e' multipla di 512: non dovrebbe succedere */
        return -1;
    }
    if (posix_memalign(&b, 4096, e - a)) return -1;
    if (leggi_tutto(f->fd, b, e - a, (off_t)(f->base + a)) == (ssize_t)(e - a)) {
        memcpy(buf, (char *)b + (off - a), n);
        r = 0;
    }
    free(b);
    return r;
}

static int fat_wr(const struct fat *f, uint64_t off, const void *buf, size_t n)
{
    if (off > f->len || n > f->len - off) return -1;
    return scrivi_tutto(f->fd, buf, n, (off_t)(f->base + off));
}

/* Legge e controlla il settore di avvio. 0 = e' una FAT32 coerente dentro la partizione. */
static int fat_init(struct fat *f, int fd, uint64_t base, uint64_t len, char *err, size_t en)
{
    uint8_t b[512];
    uint64_t tot, dati_sett;
    uint32_t spc;
    memset(f, 0, sizeof *f);
    f->fd = fd;
    f->base = base;
    f->len = len;
    if (len < 4096 || (len & 511)) { err_set(err, en, "esp-misura-anomala"); return -1; }
    if (fat_rd(f, 0, b, 512)) { err_set(err, en, "esp-illeggibile"); return -1; }
    if (b[510] != 0x55 || b[511] != 0xAA || memcmp(b + 82, "FAT32   ", 8)) { err_set(err, en, "esp-non-e-fat32"); return -1; }
    f->bps = le16(b + 11);
    spc = b[13];
    f->res = le16(b + 14);
    f->nfat = b[16];
    f->fatsz = get32(b + 36);
    f->root = get32(b + 44);
    f->fsinfo = le16(b + 48);
    tot = get32(b + 32);
    if ((f->bps != 512 && f->bps != 1024 && f->bps != 2048 && f->bps != 4096) || !spc || (spc & (spc - 1)) || spc > 128) {
        err_set(err, en, "esp-bpb-anomalo"); return -1;
    }
    f->spc = spc;
    f->cs = f->bps * spc;
    if (f->cs > FAT_MAX_CLUSTER_BYTE) { err_set(err, en, "esp-cluster-troppo-grandi"); return -1; }
    if (le16(b + 17) || le16(b + 19) || le16(b + 22) || le16(b + 42) || !f->res || f->nfat < 1 || f->nfat > 4 || !f->fatsz || f->root < 2 ||
        (le16(b + 40) & 0x80)) {
        err_set(err, en, "esp-bpb-non-supportato"); return -1;
    }
    if (tot * f->bps > len || tot == 0) { err_set(err, en, "esp-fuori-dalla-partizione"); return -1; }
    dati_sett = (uint64_t)f->res + (uint64_t)f->nfat * f->fatsz;
    if (dati_sett >= tot) { err_set(err, en, "esp-bpb-incoerente"); return -1; }
    f->nclus = (uint32_t)((tot - dati_sett) / spc);
    if (f->nclus < 65525 || f->nclus >= 0x0FFFFFF5 || (uint64_t)f->fatsz * f->bps < ((uint64_t)f->nclus + 2) * 4 || f->root > f->nclus + 1) {
        err_set(err, en, "esp-bpb-incoerente"); return -1;
    }
    f->fat_off = (uint64_t)f->res * f->bps;
    f->dati_off = dati_sett * f->bps;
    return 0;
}

static uint64_t fat_off_cluster(const struct fat *f, uint32_t c) { return f->dati_off + (uint64_t)(c - 2) * f->cs; }

static int fat_get(const struct fat *f, uint32_t c, uint32_t *v)
{
    uint8_t b[4];
    if (c < 2 || c > f->nclus + 1) return -1;
    if (fat_rd(f, f->fat_off + (uint64_t)c * 4, b, 4)) return -1;
    *v = get32(b) & 0x0FFFFFFF;
    return 0;
}

/* Scrive il valore in TUTTE le copie della FAT, conservando i 4 bit alti. */
static int fat_set(const struct fat *f, uint32_t c, uint32_t v)
{
    uint32_t i;
    if (c < 2 || c > f->nclus + 1) return -1;
    for (i = 0; i < f->nfat; i++) {
        uint8_t b[4];
        uint64_t o = f->fat_off + (uint64_t)i * f->fatsz * f->bps + (uint64_t)c * 4;
        if (fat_rd(f, o, b, 4)) return -1;
        put32(b, (get32(b) & 0xF0000000u) | (v & 0x0FFFFFFF));
        if (fat_wr(f, o, b, 4)) return -1;
    }
    return 0;
}

/* Catena di cluster da "primo". 0 = ok (n >= 1). */
static int fat_catena(const struct fat *f, uint32_t primo, uint32_t *lista, int *n)
{
    uint32_t c = primo, nx;
    *n = 0;
    if (c < 2 || c > f->nclus + 1) return -1;
    for (;;) {
        if (*n >= FAT_MAX_CATENA) return -1; /* troppo lunga, o un anello */
        lista[(*n)++] = c;
        if (fat_get(f, c, &nx)) return -1;
        if (nx >= 0x0FFFFFF8) return 0;
        if (nx < 2 || nx > f->nclus + 1) return -1; /* libero, difettoso o fuori misura: la catena e' rotta */
        c = nx;
    }
}

/* Aggiorna il conteggio dei cluster liberi di FSInfo (se c'e' e se e' valido). */
static void fat_fsinfo(const struct fat *f, int delta)
{
    uint8_t b[512];
    uint64_t o;
    uint32_t libero;
    if (!f->fsinfo || f->fsinfo >= f->res) return;
    o = (uint64_t)f->fsinfo * f->bps;
    if (fat_rd(f, o, b, 512)) return;
    if (get32(b) != 0x41615252 || get32(b + 484) != 0x61417272 || get32(b + 508) != 0xAA550000) return;
    libero = get32(b + 488);
    if (libero == 0xFFFFFFFF) return;
    put32(b + 488, libero + delta);
    (void)fat_wr(f, o + 488, b + 488, 4);
}

static uint8_t lfn_somma(const uint8_t *breve)
{
    uint8_t s = 0;
    int i;
    for (i = 0; i < 11; i++) s = (uint8_t)(((s & 1) << 7) + (s >> 1) + breve[i]);
    return s;
}

/* Voci (file e cartelle) di una directory, con nomi lunghi. 0 = ok. */
static int fat_dir(const struct fat *f, uint32_t primo, struct fvoce *v, int max, int *nv)
{
    static uint32_t cl[FAT_MAX_CATENA];
    static uint8_t dir[FAT_MAX_DIR];
    int ncl, i, nentry, lfn_n = 0, lfn_pos[20];
    uint8_t lfn_sum = 0;
    uint8_t lfn_ord[20];
    *nv = 0;
    if (fat_catena(f, primo, cl, &ncl)) return -1;
    if ((uint64_t)ncl * f->cs > FAT_MAX_DIR) return -1;
    for (i = 0; i < ncl; i++)
        if (fat_rd(f, fat_off_cluster(f, cl[i]), dir + (size_t)i * f->cs, f->cs)) return -1;
    nentry = (int)((uint64_t)ncl * f->cs / 32);
    for (i = 0; i < nentry; i++) {
        const uint8_t *e = dir + 32 * (size_t)i;
        uint64_t off = fat_off_cluster(f, cl[(uint64_t)i * 32 / f->cs]) + ((uint64_t)i * 32) % f->cs;
        if (e[0] == 0x00) break;
        if (e[0] == 0xE5) { lfn_n = 0; continue; }
        if ((e[11] & 0x3F) == 0x0F) { /* voce di nome lungo */
            if (e[0] & 0x40) { lfn_n = 0; lfn_sum = e[13]; }
            if (lfn_n >= 20 || e[13] != lfn_sum) { lfn_n = 21; continue; }
            lfn_pos[lfn_n] = i;
            lfn_ord[lfn_n] = e[0];
            lfn_n++;
            continue;
        }
        if (e[11] & 0x08) { lfn_n = 0; continue; } /* etichetta di volume */
        if (e[0] == '.') { lfn_n = 0; continue; }   /* "." e ".." delle sottocartelle */
        {
            struct fvoce *o;
            char nome[64] = "";
            int valido = 0, k, j;
            if (*nv >= max) return -1;
            o = &v[(*nv)++];
            memset(o, 0, sizeof *o);
            o->attr = e[11];
            o->primo = ((uint32_t)le16(e + 20) << 16) | le16(e + 26);
            o->dim = get32(e + 28);
            o->off_breve = off;
            if (lfn_n >= 1 && lfn_n <= 20 && (lfn_ord[0] & 0x40) && (lfn_ord[0] & 0x3F) == lfn_n && lfn_sum == lfn_somma(e)) {
                valido = 1;
                for (k = 0; k < lfn_n; k++)
                    if ((lfn_ord[k] & 0x3F) != lfn_n - k) valido = 0;
            }
            if (valido) {
                size_t pos = 0;
                for (k = lfn_n - 1; k >= 0; k--) { /* dalla prima parte del nome all'ultima */
                    const uint8_t *l = dir + 32 * (size_t)lfn_pos[k];
                    static const int slot[13] = {1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30};
                    for (j = 0; j < 13; j++) {
                        unsigned ch = le16(l + slot[j]);
                        if (ch == 0 || ch == 0xFFFF) { k = -1; break; }
                        if (pos + 1 < sizeof nome) nome[pos++] = ch < 128 && ch >= 32 ? (char)ch : '?';
                    }
                }
                nome[pos] = 0;
                for (k = 0; k < lfn_n; k++) {
                    int idx = lfn_pos[k];
                    o->off_lfn[o->nlfn++] = fat_off_cluster(f, cl[(uint64_t)idx * 32 / f->cs]) + ((uint64_t)idx * 32) % f->cs;
                }
            } else {
                char b8[9], e3[4];
                int l8, l3;
                memcpy(b8, e, 8); b8[8] = 0;
                memcpy(e3, e + 8, 3); e3[3] = 0;
                if ((uint8_t)b8[0] == 0x05) b8[0] = (char)0xE5;
                for (l8 = 8; l8 > 0 && b8[l8 - 1] == ' '; l8--) {}
                for (l3 = 3; l3 > 0 && e3[l3 - 1] == ' '; l3--) {}
                snprintf(nome, sizeof nome, "%.*s%s%.*s", l8, b8, l3 ? "." : "", l3, e3);
            }
            snprintf(o->nome, sizeof o->nome, "%s", nome);
            lfn_n = 0;
        }
    }
    return 0;
}

static int fat_trova(const struct fat *f, uint32_t dir, const char *nome, int cartella, struct fvoce *ris)
{
    static struct fvoce v[FAT_MAX_VOCI];
    int n, i;
    if (fat_dir(f, dir, v, FAT_MAX_VOCI, &n)) return -1;
    for (i = 0; i < n; i++)
        if (!strcasecmp(v[i].nome, nome) && ((v[i].attr & 0x10) != 0) == (cartella != 0)) { *ris = v[i]; return 0; }
    return 1; /* non c'e' */
}

/* Il cluster iniziale della cartella "loader/entries" (0 = loader/) */
static int fat_cartella(const struct fat *f, const char *percorso, uint32_t *primo)
{
    char copia[64], *s = copia, *p;
    uint32_t cur = f->root;
    struct fvoce v;
    int r;
    snprintf(copia, sizeof copia, "%s", percorso);
    while ((p = strsep(&s, "/"))) {
        if (!*p) continue;
        r = fat_trova(f, cur, p, 1, &v);
        if (r) return r;
        cur = v.primo;
        if (cur < 2 || cur > f->nclus + 1) return -1;
    }
    *primo = cur;
    return 0;
}

/* Contenuto (fino a max-1 byte) del file: la catena deve avere esattamente i cluster che servono. 0 = ok. */
static int fat_leggi_file(const struct fat *f, const struct fvoce *v, char *out, size_t max, size_t *n)
{
    static uint32_t cl[FAT_MAX_CATENA];
    int ncl, i;
    size_t resto = v->dim, k = 0;
    if (v->dim >= max || !v->dim) return -1;
    if (fat_catena(f, v->primo, cl, &ncl)) return -1;
    if ((uint64_t)ncl != ((uint64_t)v->dim + f->cs - 1) / f->cs) return -1;
    for (i = 0; i < ncl && resto; i++) {
        size_t m = resto < f->cs ? resto : f->cs;
        if (fat_rd(f, fat_off_cluster(f, cl[i]), out + k, m)) return -1;
        k += m;
        resto -= m;
    }
    out[k] = 0;
    *n = k;
    return 0;
}

/* Riscrive il contenuto del file nei cluster che ha gia' (la coda in piu' si libera). 0 = ok. */
static int fat_scrivi_file(const struct fat *f, const struct fvoce *v, const char *dati, size_t n, char *err, size_t en)
{
    static uint32_t cl[FAT_MAX_CATENA];
    static uint8_t blocco[FAT_MAX_CLUSTER_BYTE];
    int ncl, serve, i;
    uint8_t d[4];
    if (!n || n > 0x7FFFFFFF) { err_set(err, en, "contenuto-fat-vuoto"); return -1; }
    if (fat_catena(f, v->primo, cl, &ncl)) { err_set(err, en, "catena-fat-rotta-%s", v->nome); return -1; }
    serve = (int)(((uint64_t)n + f->cs - 1) / f->cs);
    if (serve > ncl) { err_set(err, en, "voce-troppo-grande-per-i-cluster-di-%s-(%zu-byte,-%d-cluster-da-%u)", v->nome, n, ncl, f->cs); return -1; }
    for (i = 0; i < serve; i++) {
        size_t m = n - (size_t)i * f->cs < f->cs ? n - (size_t)i * f->cs : f->cs;
        memset(blocco, 0, f->cs);
        memcpy(blocco, dati + (size_t)i * f->cs, m);
        if (fat_wr(f, fat_off_cluster(f, cl[i]), blocco, f->cs)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
    }
    put32(d, (uint32_t)n);
    if (fat_wr(f, v->off_breve + 28, d, 4)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
    if (serve < ncl) { /* si accorcia la catena: ultimo cluster = fine, il resto libero */
        if (fat_set(f, cl[serve - 1], 0x0FFFFFFF)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
        for (i = serve; i < ncl; i++)
            if (fat_set(f, cl[i], 0)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
        fat_fsinfo(f, ncl - serve);
    }
    return 0;
}

/* Segna cancellata la voce (anche le voci di nome lungo) e libera i suoi cluster. 0 = ok. */
static int fat_cancella(const struct fat *f, const struct fvoce *v, char *err, size_t en)
{
    static uint32_t cl[FAT_MAX_CATENA];
    int ncl = 0, i;
    const uint8_t del = 0xE5;
    if (v->attr & 0x10) { err_set(err, en, "non-si-cancellano-cartelle"); return -1; }
    if (v->primo >= 2 && fat_catena(f, v->primo, cl, &ncl)) { err_set(err, en, "catena-fat-rotta-%s", v->nome); return -1; }
    for (i = 0; i < v->nlfn; i++)
        if (fat_wr(f, v->off_lfn[i], &del, 1)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
    if (fat_wr(f, v->off_breve, &del, 1)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
    for (i = 0; i < ncl; i++)
        if (fat_set(f, cl[i], 0)) { err_set(err, en, "scrittura-fat-fallita"); return -1; }
    if (ncl) fat_fsinfo(f, ncl);
    return 0;
}

#define LOADER_CONF "default android.conf\ntimeout 0\neditor yes\n"

/* Scrive nella ESP (partizione 1 del disco, di cui fat e' gia' inizializzata) la voce del sistema installato: unica,
 * senza i parametri della live, PARTUUID nuovo, e loader.conf a menu nascosto. out_voce riceve il testo della voce. */
static int esp_scrivi_voce(const struct fat *f, const char *uuid_nuovo, char *out_voce, size_t nvoce, char *err, size_t en)
{
    char in[4096];
    struct fvoce v, altre[FAT_MAX_VOCI];
    uint32_t entries, loader;
    size_t n;
    int r, k, na, i;
    if (fat_cartella(f, "loader/entries", &entries) || fat_cartella(f, "loader", &loader)) { err_set(err, en, "esp-senza-loader-entries"); return -1; }
    if (fat_trova(f, entries, "android.conf", 0, &v)) { err_set(err, en, "voce-android.conf-mancante"); return -1; }
    if (fat_leggi_file(f, &v, in, sizeof in, &n)) { err_set(err, en, "voce-android.conf-illeggibile"); return -1; }
    if (genera_voce(in, uuid_nuovo, out_voce, nvoce)) { err_set(err, en, "voce-senza-options"); return -1; }
    r = fat_trova(f, loader, "loader.conf", 0, &altre[0]);
    if (r) { err_set(err, en, "loader.conf-mancante"); return -1; }
    if (fat_trova(f, f->root, "EFI", 1, &altre[1])) { err_set(err, en, "bootloader-EFI-mancante-nella-esp"); return -1; }
    /* si scrive prima il contenuto (se non ci sta ci si ferma, senza aver tolto nulla) */
    if (fat_scrivi_file(f, &v, out_voce, strlen(out_voce), err, en)) return -1;
    if (fat_scrivi_file(f, &altre[0], LOADER_CONF, strlen(LOADER_CONF), err, en)) return -1;
    /* via le altre voci (installa.conf, ...) */
    if (fat_dir(f, entries, altre, FAT_MAX_VOCI, &na)) { err_set(err, en, "cartella-voci-illeggibile"); return -1; }
    for (i = 0, k = 0; i < na; i++) {
        if (!strcasecmp(altre[i].nome, "android.conf")) { k++; continue; }
        if (fat_cancella(f, &altre[i], err, en)) return -1;
    }
    if (k != 1) { err_set(err, en, "voce-android.conf-non-unica"); return -1; }
    return 0;
}

/* Rilegge la ESP e controlla che sia come deve: una sola voce, uguale a "voce", e loader.conf. 0 = ok. */
static int esp_controlla_voce(const struct fat *f, const char *voce, char *err, size_t en)
{
    char in[4096];
    struct fvoce v, e[FAT_MAX_VOCI];
    uint32_t entries, loader;
    size_t n;
    int na;
    if (fat_cartella(f, "loader/entries", &entries) || fat_cartella(f, "loader", &loader)) { err_set(err, en, "esp-riletta-senza-loader"); return -1; }
    if (fat_dir(f, entries, e, FAT_MAX_VOCI, &na) || na != 1 || strcasecmp(e[0].nome, "android.conf")) { err_set(err, en, "esp-riletta-voci-diverse"); return -1; }
    if (fat_trova(f, entries, "android.conf", 0, &v) || fat_leggi_file(f, &v, in, sizeof in, &n) || strcmp(in, voce)) {
        err_set(err, en, "esp-riletta-voce-diversa");
        return -1;
    }
    if (fat_trova(f, loader, "loader.conf", 0, &v) || fat_leggi_file(f, &v, in, sizeof in, &n) || strcmp(in, LOADER_CONF)) {
        err_set(err, en, "esp-riletta-loader.conf-diverso");
        return -1;
    }
    return 0;
}

static int ordina_parti(const void *a, const void *b)
{
    const struct parte *x = a, *y = b;
    int ex = !strcmp(x->nome, "esp"), ey = !strcmp(y->nome, "esp");
    if (ex != ey) return ey - ex; /* la esp per prima: sara' la partizione 1 */
    return x->s_primo < y->s_primo ? -1 : x->s_primo > y->s_primo;
}

static int zeri(int fd, off_t off, uint64_t n, void *buf)
{
    memset(buf, 0, BLK);
    while (n) {
        size_t k = n < BLK ? (size_t)n : BLK;
        if (scrivi_tutto(fd, buf, k, off)) return -1;
        off += k;
        n -= k;
    }
    return 0;
}

/* L'installazione vera. 0 = fatta; altrimenti err = motivo (senza spazi). Le righe FASE/AVANZAMENTO si stampano qui. */
static int installa(const char *disco, const struct sorgente *s, char *err, size_t en)
{
    struct disco d;
    struct gpt g, g2;
    struct parte pt[MAX_VOCI];
    int np = 0, i, rc = -1, fs = -1, fd = -1, fv = -1, dirs = 0, dirv = 0, blocco = 0, tentativo;
    uint64_t tot_sett, cursore, copia_byte = 0, fatto;
    uint8_t guid_disco[16], *buf = NULL, ent[MAX_VOCI * 128], h[SETTORE];
    char pd[PATH_MAX], ps[PATH_MAX], uuid_esp[40], voce[4096];
    struct stat st;
    off_t sz;
    int esp_ok = 0, super_ok = 0, meta_ok = 0, ud = -1;

    if (!nome_valido(disco)) { err_set(err, en, "nome-disco-non-valido"); return -1; }
    valuta_disco(disco, s, &d);
    if (d.motivo[0]) { err_set(err, en, "disco-escluso-%s", d.motivo); return -1; }

    /* sorgente: tabella e piano */
    nodo_disco(s->disco, ps, sizeof ps);
    fs = apri_lettura_diretta(ps, &dirs);
    if (fs < 0) { err_set(err, en, "sorgente-non-apribile-%s", strerror(errno)); goto fine; }
    sz = lseek(fs, 0, SEEK_END);
    if (sz < 0 || leggi_gpt(fs, (uint64_t)sz / SETTORE, &g)) { err_set(err, en, "gpt-sorgente-non-valida"); goto fine; }
    memset(pt, 0, sizeof pt);
    for (i = 0; i < g.n; i++) {
        struct parte *p;
        char us[40];
        if (nome_da_non_copiare(g.v[i].nome)) {
            if (!strcmp(g.v[i].nome, "userdata")) { ud = i; }
            continue;
        }
        if (!g.v[i].nome[0] || np >= MAX_VOCI - 1) { err_set(err, en, "sorgente-con-partizioni-anomale"); goto fine; }
        p = &pt[np++];
        snprintf(p->nome, sizeof p->nome, "%s", g.v[i].nome);
        memcpy(p->tipo, g.v[i].tipo, 16);
        memcpy(p->nome_raw, g.v[i].nome_raw, 72);
        p->attr = g.v[i].attr;
        p->s_primo = g.v[i].primo;
        p->d_ultimo = g.v[i].ultimo - g.v[i].primo + 1; /* per ora: lunghezza in settori */
        p->copia = 1;
        if (!strcmp(p->nome, "esp")) {
            guid_str(g.v[i].guid, us);
            if (strcasecmp(us, s->uuid)) { err_set(err, en, "esp-sorgente-incoerente"); goto fine; }
            esp_ok = 1;
        }
        if (!strcmp(p->nome, "super")) super_ok = 1;
        if (!strcmp(p->nome, "metadata")) meta_ok = 1;
    }
    if (!esp_ok || !super_ok || !meta_ok) { err_set(err, en, "sorgente-incompleta-servono-esp-super-metadata"); goto fine; }
    qsort(pt, np, sizeof pt[0], ordina_parti);

    /* destinazione */
    nodo_disco(disco, pd, sizeof pd);
    fd = open(pd, O_RDWR | O_EXCL | O_CLOEXEC);
    if (fd < 0) { err_set(err, en, "destinazione-non-apribile-%s", strerror(errno)); goto fine; }
    if (fstat(fd, &st)) { err_set(err, en, "destinazione-illeggibile"); goto fine; }
    blocco = S_ISBLK(st.st_mode);
    if (!blocco && !radice[0]) { err_set(err, en, "la-destinazione-non-e-un-disco"); goto fine; }
    if (blocco) {
        int ss = 0;
        if (ioctl(fd, BLKSSZGET, &ss) || ss != 512) { err_set(err, en, "settore-logico-non-512"); goto fine; }
    }
    sz = lseek(fd, 0, SEEK_END);
    {
        unsigned long long necessario = 0;
        if (spazio_necessario(&g, &necessario)) { err_set(err, en, "sorgente-spazio-non-calcolabile"); goto fine; }
        if (sz < 0 || (unsigned long long)sz < necessario) { err_set(err, en, "troppo-piccolo:%llu", necessario); goto fine; }
    }
    tot_sett = (uint64_t)sz / SETTORE;
    /* il controllo "in uso" si rifa' con il disco aperto in esclusiva */
    if (in_uso(disco)) { err_set(err, en, "disco-in-uso"); goto fine; }

    /* disposizione: tutto a 1 MiB, userdata fino in fondo */
    cursore = ALLINEA;
    for (i = 0; i < np; i++) {
        uint64_t len = pt[i].d_ultimo;
        pt[i].d_primo = cursore;
        pt[i].d_ultimo = cursore + len - 1;
        cursore = (pt[i].d_ultimo + 1 + ALLINEA - 1) / ALLINEA * ALLINEA;
        copia_byte += len * SETTORE;
        if (guid_casuale(pt[i].guid)) { err_set(err, en, "urandom-illeggibile"); goto fine; }
    }
    {
        uint64_t ultimo_utile = tot_sett - 34, fine_ud = (ultimo_utile + 1) / ALLINEA * ALLINEA - 1;
        struct parte *u = &pt[np];
        if (fine_ud <= cursore || (fine_ud - cursore + 1) * SETTORE < MIN_USERDATA) { err_set(err, en, "spazio-per-userdata-insufficiente"); goto fine; }
        snprintf(u->nome, sizeof u->nome, "userdata");
        memcpy(u->tipo, ud >= 0 ? g.v[ud].tipo : TIPO_DATI_LINUX, 16);
        if (ud >= 0) memcpy(u->nome_raw, g.v[ud].nome_raw, 72);
        else {
            const char *n = "userdata";
            for (i = 0; n[i]; i++) u->nome_raw[2 * i] = n[i];
        }
        u->d_primo = cursore;
        u->d_ultimo = fine_ud;
        u->copia = 0;
        if (guid_casuale(u->guid) || guid_casuale(guid_disco)) { err_set(err, en, "urandom-illeggibile"); goto fine; }
        np++;
    }
    guid_str(pt[0].guid, uuid_esp);
    diag("installazione su %s (%llu byte): %d partizioni, ESP nuova %s", disco, (unsigned long long)sz, np, uuid_esp);
    if (posix_memalign((void **)&buf, 4096, BLK)) { err_set(err, en, "memoria-esaurita"); goto fine; }

    /* 1. pulizia: via la vecchia tabella (primo e ultimo MiB) */
    fase("pulizia");
    avanza(P_PULIZIA);
    if (zeri(fd, 0, 1u << 20, buf) || zeri(fd, sz - (1u << 20), 1u << 20, buf) || fdatasync(fd)) { err_set(err, en, "pulizia-fallita-%s", strerror(errno)); goto fine; }
    avanza(P_COPIA);

    /* 2. copia a blocchi, con CRC di quanto letto */
    fatto = 0;
    for (i = 0; i < np; i++) {
        uint64_t len, off, cap;
        if (!pt[i].copia) continue;
        fase(pt[i].nome);
        len = (pt[i].d_ultimo - pt[i].d_primo + 1) * SETTORE;
        off = 0;
        pt[i].crc = 0;
        cap = 0;
        while (off < len) {
            size_t k = len - off < BLK ? (size_t)(len - off) : BLK;
            ssize_t r = leggi_blocco(fs, dirs, buf, k, (off_t)(pt[i].s_primo * SETTORE + off));
            if (r != (ssize_t)k) { err_set(err, en, "lettura-sorgente-fallita-%s-%s", pt[i].nome, strerror(errno)); goto fine; }
            pt[i].crc = crc32_agg(pt[i].crc, buf, k);
            if (scrivi_tutto(fd, buf, k, (off_t)(pt[i].d_primo * SETTORE + off))) { err_set(err, en, "scrittura-fallita-%s-%s", pt[i].nome, strerror(errno)); goto fine; }
            off += k;
            fatto += k;
            cap += k;
            if (cap >= (64u << 20)) { if (fdatasync(fd)) { err_set(err, en, "scrittura-fallita-%s-%s", pt[i].nome, strerror(errno)); goto fine; } cap = 0; }
            avanza_su(P_COPIA, P_COPIA_SPAN, fatto, copia_byte);
        }
        if (fdatasync(fd)) { err_set(err, en, "scrittura-fallita-%s-%s", pt[i].nome, strerror(errno)); goto fine; }
    }
    avanza(P_USERDATA);

    /* 3. userdata: azzerati i primi e gli ultimi MiB, cosi' Android la formatta al primo avvio */
    fase("userdata");
    {
        struct parte *u = &pt[np - 1];
        uint64_t len = (u->d_ultimo - u->d_primo + 1) * SETTORE, z = (uint64_t)TESTA_ZERO_MIB << 20;
        if (z > len / 2) z = len / 2;
        if (zeri(fd, (off_t)(u->d_primo * SETTORE), z, buf) || zeri(fd, (off_t)(u->d_primo * SETTORE + len - z), z, buf) || fdatasync(fd)) {
            err_set(err, en, "azzeramento-userdata-fallito-%s", strerror(errno));
            goto fine;
        }
    }
    avanza(P_VERIFICA);

    /* 4. verifica dei dati: riletti dal disco (senza cache) e confrontati con quanto letto dalla sorgente */
    fase("verifica");
    if (blocco) ioctl(fd, BLKFLSBUF, 0);
    fv = apri_lettura_diretta(pd, &dirv);
    if (fv < 0) { err_set(err, en, "rilettura-non-possibile-%s", strerror(errno)); goto fine; }
    fatto = 0;
    for (i = 0; i < np; i++) {
        uint64_t len, off;
        uint32_t c = 0;
        if (!pt[i].copia) continue;
        len = (pt[i].d_ultimo - pt[i].d_primo + 1) * SETTORE;
        for (off = 0; off < len;) {
            size_t k = len - off < BLK ? (size_t)(len - off) : BLK;
            if (leggi_blocco(fv, dirv, buf, k, (off_t)(pt[i].d_primo * SETTORE + off)) != (ssize_t)k) {
                err_set(err, en, "rilettura-fallita-%s", pt[i].nome);
                goto fine;
            }
            c = crc32_agg(c, buf, k);
            off += k;
            fatto += k;
            avanza_su(P_VERIFICA, P_VERIFICA_SPAN, fatto, copia_byte);
        }
        if (c != pt[i].crc) { err_set(err, en, "impronta-diversa-%s", pt[i].nome); goto fine; }
    }
    avanza(P_AVVIO);

    /* 5. voce di avvio: si riscrive direttamente nella FAT32 della ESP nuova (nodo del disco intero + scostamento) */
    fase("avvio");
    {
        struct fat fw, fr;
        uint64_t esp_off = pt[0].d_primo * SETTORE, esp_len = (pt[0].d_ultimo - pt[0].d_primo + 1) * SETTORE;
        if (fat_init(&fw, fd, esp_off, esp_len, err, en)) goto fine;
        if (esp_scrivi_voce(&fw, uuid_esp, voce, sizeof voce, err, en)) goto fine;
        if (fdatasync(fd)) { err_set(err, en, "scrittura-esp-fallita-%s", strerror(errno)); goto fine; }
        if (blocco) ioctl(fd, BLKFLSBUF, 0);
        if (fat_init(&fr, fv, esp_off, esp_len, err, en) || esp_controlla_voce(&fr, voce, err, en)) goto fine;
    }
    avanza(P_TABELLA);

    /* 6. tabella GPT nuova: per ultima, dopo che i dati e la ESP sono giusti */
    fase("tabella");
    scrivi_gpt_buf(ent, pt, np);
    {
        uint32_t crc_ent = crc32_agg(0, ent, MAX_VOCI * 128);
        uint8_t mbr[SETTORE];
        uint64_t resto = tot_sett - 1;
        memset(mbr, 0, sizeof mbr);
        mbr[446 + 2] = 0x02; /* CHS d'inizio 0/0/2 */
        mbr[446 + 4] = 0xEE;
        mbr[446 + 5] = mbr[446 + 6] = mbr[446 + 7] = 0xFF;
        put32(mbr + 446 + 8, 1);
        put32(mbr + 446 + 12, resto > 0xFFFFFFFFull ? 0xFFFFFFFFu : (uint32_t)resto);
        put16(mbr + 510, 0xAA55);
        /* tabella di riserva prima, poi quella primaria, poi l'MBR: la primaria compare solo a lavoro finito */
        if (scrivi_tutto(fd, ent, MAX_VOCI * 128, (off_t)(tot_sett - 33) * SETTORE)) goto errgpt;
        intestazione(h, tot_sett - 1, 1, 34, tot_sett - 34, guid_disco, tot_sett - 33, crc_ent);
        if (scrivi_tutto(fd, h, SETTORE, (off_t)(tot_sett - 1) * SETTORE)) goto errgpt;
        if (scrivi_tutto(fd, ent, MAX_VOCI * 128, 2 * SETTORE)) goto errgpt;
        intestazione(h, 1, tot_sett - 1, 34, tot_sett - 34, guid_disco, 2, crc_ent);
        if (scrivi_tutto(fd, h, SETTORE, SETTORE)) goto errgpt;
        if (scrivi_tutto(fd, mbr, SETTORE, 0) || fdatasync(fd)) goto errgpt;
        goto gptok;
    errgpt:
        err_set(err, en, "scrittura-gpt-fallita-%s", strerror(errno));
        goto fine;
    gptok:;
    }
    close(fd);
    fd = -1;
    /* il kernel rilegge la tabella (non serve ai file scritti sopra: solo perche' il sistema in corso veda le partizioni nuove) */
    if (blocco) {
        int fr = open(pd, O_RDONLY | O_CLOEXEC), ok = 0;
        for (tentativo = 0; fr >= 0 && tentativo < 5 && !ok; tentativo++) {
            if (!ioctl(fr, BLKRRPART)) ok = 1;
            else sleep(1);
        }
        if (fr >= 0) close(fr);
        if (!ok) diag("BLKRRPART non riuscito (%s): le partizioni nuove si vedranno al prossimo avvio", strerror(errno));
    }
    avanza(P_FINALE);

    /* 7. controllo finale: la tabella riletta dal disco e' quella prevista */
    fase("verifica");
    if (blocco) ioctl(fv, BLKFLSBUF, 0);
    if (leggi_gpt(fv, tot_sett, &g2) || g2.n != np) { err_set(err, en, "gpt-riletta-non-valida"); goto fine; }
    for (i = 0; i < np; i++) {
        if (memcmp(g2.v[i].guid, pt[i].guid, 16) || memcmp(g2.v[i].tipo, pt[i].tipo, 16) || strcmp(g2.v[i].nome, pt[i].nome) ||
            g2.v[i].primo != pt[i].d_primo || g2.v[i].ultimo != pt[i].d_ultimo) {
            err_set(err, en, "gpt-riletta-diversa-%s", pt[i].nome);
            goto fine;
        }
    }
    avanza(100);
    rc = 0;
fine:
    if (fs >= 0) close(fs);
    if (fd >= 0) close(fd);
    if (fv >= 0) close(fv);
    free(buf);
    return rc;
}

/* ---------------------------------------------------------------- comandi */

static void esito(int ok, const char *motivo)
{
    if (modo_testo) return;
    if (ok) printf("ESITO: SI\n");
    else printf("ESITO: NO (%s)\n", motivo);
    fflush(stdout);
}

static int cmd_elenca(const char *forzata)
{
    struct sorgente s;
    struct disco v[MAX_DISCHI * 4];
    char err[128] = "";
    int n, i;
    if (trova_sorgente(forzata, &s, err, sizeof err)) { printf("ELENCO: NO (%s)\n", err); return 1; }
    n = scansiona(&s, v, MAX_DISCHI * 4, err, sizeof err);
    if (n < 0) { printf("ELENCO: NO (%s)\n", err); return 1; }
    for (i = 0; i < n; i++) {
        if (!strcmp(v[i].motivo, "partizione")) continue; /* solo dischi interi */
        if (v[i].motivo[0]) printf("ESCLUSO %s %s\n", v[i].nome, v[i].motivo);
        else printf("DISCO %s %llu %s %s\n", v[i].nome, v[i].byte, v[i].tipo, v[i].modello);
    }
    printf("ELENCO: SI\n");
    fflush(stdout);
    return 0;
}

static int cmd_installa(const char *nome, const char *conferma, const char *forzata)
{
    struct sorgente s;
    char err[160] = "";
    if (!conferma || strcmp(conferma, "CANCELLA")) { esito(0, "conferma-mancante"); return 1; }
    if (!nome_valido(nome)) { esito(0, "nome-disco-non-valido"); return 1; }
    if (trova_sorgente(forzata, &s, err, sizeof err)) { esito(0, err); return 1; }
    if (installa(nome, &s, err, sizeof err)) { esito(0, err); return 1; }
    esito(1, "");
    return 0;
}

static int leggi_riga(char *b, size_t n)
{
    size_t l;
    if (!fgets(b, n, stdin)) return -1;
    l = strlen(b);
    while (l && (b[l - 1] == '\n' || b[l - 1] == '\r' || b[l - 1] == ' ')) b[--l] = 0;
    return 0;
}

static void attendi_invio(void)
{
    char b[64];
    leggi_riga(b, sizeof b);
}

static int interattivo(const char *forzata)
{
    struct sorgente s;
    struct disco v[MAX_DISCHI * 4];
    int idx[MAX_DISCHI * 4];
    char err[160] = "", riga[128];
    int n, i, k, scelta, rc;
    modo_testo = 1;
    printf("\n=== Installazione di AOSP Live su disco ===\n");
    for (;;) {
        char non_adatti[512] = "";
        if (trova_sorgente(forzata, &s, err, sizeof err)) {
            printf("\nERRORE: non trovo la chiavetta da cui sono partito (%s).\nPremi Invio per riavviare.\n", err);
            fflush(stdout);
            attendi_invio();
            return 1;
        }
        n = scansiona(&s, v, MAX_DISCHI * 4, err, sizeof err);
        if (n < 0) { printf("\nERRORE: %s.\nPremi Invio per riavviare.\n", err); attendi_invio(); return 1; }
        k = 0;
        printf("\nDischi su cui si puo' installare:\n");
        for (i = 0; i < n; i++) {
            if (!v[i].motivo[0]) {
                idx[k++] = i;
                printf("  %d) %s - %.1f GB - %s (%s)\n", k, v[i].modello, v[i].byte / 1e9, v[i].tipo, v[i].nome);
            } else if (strcmp(v[i].motivo, "partizione") && strcmp(v[i].motivo, "virtuale") && strcmp(v[i].motivo, "area-speciale-mmc")) {
                size_t l = strlen(non_adatti);
                if (!strncmp(v[i].motivo, "troppo-piccolo:", 15))
                    snprintf(non_adatti + l, sizeof non_adatti - l, "%s%s (troppo piccolo, servono almeno %llu GB)", l ? ", " : "", v[i].nome,
                             (s.necessario + 999999999ULL) / 1000000000ULL);
                else snprintf(non_adatti + l, sizeof non_adatti - l, "%s%s (%s)", l ? ", " : "", v[i].nome, v[i].motivo);
            }
        }
        if (!k) printf("  nessuno (servono almeno %llu GB, e non la chiavetta da cui sei partito)\n",
                       (s.necessario + 999999999ULL) / 1000000000ULL);
        if (non_adatti[0]) printf("Non adatti: %s\n", non_adatti);
        printf("\nScrivi il numero del disco (0 per annullare, R per rileggere l'elenco): ");
        fflush(stdout);
        if (leggi_riga(riga, sizeof riga)) { printf("\nAnnullato.\n"); return 1; }
        if (!strcasecmp(riga, "r")) { sleep(2); continue; }
        scelta = atoi(riga);
        if (!riga[0] || scelta < 0 || scelta > k || (scelta == 0 && strcmp(riga, "0"))) { printf("Scelta non valida.\n"); continue; }
        if (scelta == 0) {
            printf("\nAnnullato: nessun disco e' stato toccato.\nPremi Invio per riavviare.\n");
            fflush(stdout);
            attendi_invio();
            return 1;
        }
        i = idx[scelta - 1];
        printf("\nATTENZIONE: TUTTO il contenuto di %s (%.1f GB) sara' cancellato.\nScrivi CANCELLA per confermare (altro = annulla): ", v[i].modello,
               v[i].byte / 1e9);
        fflush(stdout);
        if (leggi_riga(riga, sizeof riga) || strcmp(riga, "CANCELLA")) {
            printf("\nAnnullato: nessun disco e' stato toccato.\nPremi Invio per riavviare.\n");
            fflush(stdout);
            attendi_invio();
            return 1;
        }
        printf("\nInstallazione in corso su %s: non spegnere.\n", v[i].nome);
        fflush(stdout);
        rc = installa(v[i].nome, &s, err, sizeof err);
        if (rc) {
            printf("\nERRORE: installazione non riuscita (%s).\nIl disco potrebbe essere incompleto.\nPremi Invio per riavviare.\n", err);
            fflush(stdout);
            attendi_invio();
            return 1;
        }
        printf("\nInstallazione completata.\nTogli la chiavetta e premi Invio per riavviare.\n");
        fflush(stdout);
        attendi_invio();
        return 0;
    }
}

static void uso(FILE *f)
{
    fputs("uso: chuwi-installa --elenca\n"
          "     chuwi-installa --installa <disco> --conferma CANCELLA\n"
          "     chuwi-installa --interattivo\n"
          "  solo per le prove: --sorgente <disco>, --radice-prova <cartella>, --prova-voce <file> <uuid>\n",
          f);
}

int main(int argc, char **argv)
{
    const char *installa_su = NULL, *conferma = NULL, *forzata = NULL;
    int elenca = 0, inter = 0, i;
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGPIPE, SIG_IGN);
    signal(SIGHUP, SIG_IGN);
    crc_init();
    for (i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--elenca")) elenca = 1;
        else if (!strcmp(argv[i], "--interattivo")) inter = 1;
        else if (!strcmp(argv[i], "--installa") && i + 1 < argc) installa_su = argv[++i];
        else if (!strcmp(argv[i], "--conferma") && i + 1 < argc) conferma = argv[++i];
        else if (!strcmp(argv[i], "--sorgente") && i + 1 < argc) forzata = argv[++i];
        else if (!strcmp(argv[i], "--radice-prova") && i + 1 < argc) snprintf(radice, sizeof radice, "%s", argv[++i]);
        else if (!strcmp(argv[i], "--prova-voce") && i + 2 < argc) {
            char in[4096], out[4096];
            int fd = open(argv[i + 1], O_RDONLY | O_CLOEXEC);
            ssize_t r = fd < 0 ? -1 : read(fd, in, sizeof in - 1);
            if (r <= 0) { fprintf(stderr, "chuwi-installa: file illeggibile\n"); return 1; }
            in[r] = 0;
            if (genera_voce(in, argv[i + 2], out, sizeof out)) { fprintf(stderr, "chuwi-installa: voce senza options\n"); return 1; }
            fputs(out, stdout);
            return 0;
        } else if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) { uso(stdout); return 0; }
        else { uso(stderr); return 2; }
    }
    if (elenca + inter + (installa_su != NULL) != 1) { uso(stderr); return 2; }
    if (elenca) return cmd_elenca(forzata);
    if (inter) return interattivo(forzata);
    return cmd_installa(installa_su, conferma, forzata);
}
