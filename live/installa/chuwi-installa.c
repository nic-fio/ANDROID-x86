/*
 * CHUWI-ANDROID - motore di installazione su disco (R-I, binario I2).
 *
 * Programma C statico, nello stile dello stadio zero della live (live/stadio-zero/chuwi-live-init.c).
 * Lo usano due interfacce: la versione a testo (--interattivo, lanciata dallo stadio zero con
 * chuwi.installa=1) e l'app grafica (--elenca / --installa, righe leggibili da una macchina).
 *
 *   chuwi-installa --elenca
 *       DISCO <nome-kernel> <byte> <tipo:emmc|nvme|usb|sata|altro> <modello, spazi permessi>
 *       ESCLUSO <nome-kernel> <motivo-senza-spazi>
 *       ELENCO: SI            (uscita 0)   oppure   ELENCO: NO (<motivo>)   (uscita 1)
 *   chuwi-installa --installa <nome-kernel> --conferma CANCELLA
 *       FASE <parola>, AVANZAMENTO <0-100>, ultima riga ESITO: SI (uscita 0) o ESITO: NO (<motivo>) (uscita 1).
 *       Senza "--conferma CANCELLA" esatto rifiuta senza toccare nulla.
 *   chuwi-installa --interattivo
 *       versione a testo: elenco numerato, conferma CANCELLA, avanzamento, esito (messaggi in italiano).
 *   --sorgente <disco>       solo per le prove: disco sorgente indicato a mano (di norma e' quello che contiene
 *                            la partizione con PARTUUID = androidboot.boot_part_uuid della riga di comando).
 *   --radice-prova <cartella> solo per le prove: /sys, /proc e /dev sono letti da <cartella>/sys, /proc, /dev
 *                            (i "dischi" sono file normali); la voce di avvio non si scrive (serve un mount).
 *   --prova-voce <file> <uuid> solo per le prove: stampa la voce di avvio riscritta da <file> con quel PARTUUID.
 * Le righe di diagnostica vanno su stderr (prefisso "chuwi-installa:"); stdout contiene solo le righe sopra.
 *
 * Regole (il codice scrive sui dischi: ogni dubbio = ci si ferma):
 *  - mai il disco sorgente (ne' alcun disco con lo stesso PARTUUID della ESP), mai mmcblk*boot*, *rpmb, zram, loop,
 *    ram, dm-, md, sr, nbd, mtdblock, dischi di sola lettura, dischi sotto 16 GiB, partizioni (solo dischi interi),
 *    dischi con qualcosa di montato, in swap, sotto device-mapper o loop. Le esclusioni si rifanno dentro --installa.
 *  - tabella GPT nuova (primaria e di riserva, CRC32, MBR protettivo, GUID casuali), stessi nomi e tipi della
 *    sorgente nell'ordine della sorgente (esp, super, ...), poi "userdata" fino a fine disco. Non si copiano
 *    userdata, chuwi-log, chuwi-rapporti.
 *  - La tabella nuova si scrive DOPO la copia e la verifica dei dati: un'interruzione lascia un disco senza tabella
 *    (vuoto e riconoscibile), non una tabella che promette partizioni a meta'.
 *  - la voce di avvio del disco installato: una sola, col PARTUUID nuovo della ESP, senza chuwi.live= ne'
 *    chuwi.installa= ne' androidboot.chuwi_live=, con chuwi.installato=1 (lo stadio zero avvia il sistema dalle
 *    partizioni del disco con /data vero); menu nascosto.
 * Si compila statico: gcc -static -O2 -Wall -Werror (vedere live/costruisci-stadio-zero.sh).
 */
#define _GNU_SOURCE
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
#include <time.h>
#include <linux/fs.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <unistd.h>

#define SETTORE 512u
#define ALLINEA 2048u /* settori in 1 MiB */
#define MIN_DISCO (16ULL << 30)
#define MIN_USERDATA (2ULL << 30)
#define BLK (4u << 20)
#define TESTA_ZERO_MIB 16
#define MAX_VOCI 128
#define MAX_DISCHI 64
#define TITOLO_VOCE "AOSP Live"

/* Percentuali dell'avanzamento: pulizia 0-2, copia 2-52, userdata 52-55, verifica dei dati 55-88,
 * tabella 88-90, avvio 90-98, controllo finale 98-100. */
#define P_PULIZIA 0
#define P_COPIA 2
#define P_COPIA_SPAN 50
#define P_USERDATA 52
#define P_VERIFICA 55
#define P_VERIFICA_SPAN 33
#define P_TABELLA 88
#define P_AVVIO 90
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
};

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

static int apri_disco(const char *nome, int flags)
{
    char p[PATH_MAX];
    percorso(p, sizeof p, "/dev/%s", nome);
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
    if (d->byte < MIN_DISCO) { snprintf(d->motivo, sizeof d->motivo, "troppo-piccolo"); return; }
    if (!strcmp(n, s->disco)) { snprintf(d->motivo, sizeof d->motivo, "sorgente"); return; }
    {
        struct gpt g;
        if (!gpt_di_disco(n, &g) && ha_partuuid(&g, s->uuid)) { snprintf(d->motivo, sizeof d->motivo, "sorgente"); return; }
    }
    if ((m = in_uso(n))) snprintf(d->motivo, sizeof d->motivo, "%s", m);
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
    int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
    ssize_t r;
    if (fd < 0) return -1;
    r = read(fd, g, 16);
    close(fd);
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

static void nome_parte_dev(const char *disco, int i, char *out, size_t n)
{
    size_t l = strlen(disco);
    snprintf(out, n, "%s%s%d", disco, isdigit((unsigned char)disco[l - 1]) ? "p" : "", i);
}

/* Riscrive la voce di avvio nella ESP nuova (montata). 0 = fatto. */
static int scrivi_voce_esp(const char *disco, const char *uuid_nuovo, char *err, size_t en)
{
    char dev[PATH_MAX], pdev[80], dir[PATH_MAX], f[PATH_MAX], in[4096], out[4096], conf[512];
    int i, fd, ok = -1;
    ssize_t r;
    DIR *d;
    struct dirent *e;
    nome_parte_dev(disco, 1, pdev, sizeof pdev);
    snprintf(dev, sizeof dev, "/dev/%s", pdev);
    for (i = 0; i < 150 && access(dev, F_OK); i++) usleep(100000);
    if (access(dev, F_OK)) { err_set(err, en, "partizione-esp-non-comparsa"); return -1; }
    snprintf(dir, sizeof dir, "/dev/.installa-esp");
    mkdir(dir, 0700);
    if (mount(dev, dir, "vfat", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL)) { err_set(err, en, "mount-esp-fallito-%s", strerror(errno)); rmdir(dir); return -1; }
    snprintf(f, sizeof f, "%s/loader/entries/android.conf", dir);
    fd = open(f, O_RDONLY | O_CLOEXEC);
    if (fd < 0) { err_set(err, en, "voce-android.conf-mancante"); goto fuori; }
    r = read(fd, in, sizeof in - 1);
    close(fd);
    if (r <= 0) { err_set(err, en, "voce-android.conf-illeggibile"); goto fuori; }
    in[r] = 0;
    if (genera_voce(in, uuid_nuovo, out, sizeof out)) { err_set(err, en, "voce-senza-options"); goto fuori; }
    snprintf(f, sizeof f, "%s/EFI/BOOT/BOOTX64.EFI", dir);
    if (access(f, F_OK)) { err_set(err, en, "bootloader-EFI-mancante-nella-esp"); goto fuori; }
    /* via le altre voci (installa.conf, ...) */
    snprintf(f, sizeof f, "%s/loader/entries", dir);
    d = opendir(f);
    if (!d) { err_set(err, en, "cartella-voci-mancante"); goto fuori; }
    while ((e = readdir(d))) {
        char q[PATH_MAX + 300];
        if (e->d_name[0] == '.' || !strcmp(e->d_name, "android.conf")) continue;
        snprintf(q, sizeof q, "%s/%s", f, e->d_name);
        if (unlink(q)) { err_set(err, en, "voce-non-rimossa-%s", e->d_name); closedir(d); goto fuori; }
    }
    closedir(d);
    snprintf(f, sizeof f, "%s/loader/entries/android.conf", dir);
    fd = open(f, O_WRONLY | O_TRUNC | O_CLOEXEC);
    if (fd < 0 || write(fd, out, strlen(out)) != (ssize_t)strlen(out) || fsync(fd)) {
        err_set(err, en, "voce-non-scritta-%s", strerror(errno));
        if (fd >= 0) close(fd);
        goto fuori;
    }
    close(fd);
    snprintf(conf, sizeof conf, "default android.conf\ntimeout 0\neditor yes\n");
    snprintf(f, sizeof f, "%s/loader/loader.conf", dir);
    fd = open(f, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0 || write(fd, conf, strlen(conf)) != (ssize_t)strlen(conf) || fsync(fd)) {
        err_set(err, en, "loader.conf-non-scritto-%s", strerror(errno));
        if (fd >= 0) close(fd);
        goto fuori;
    }
    close(fd);
    /* si rilegge cio' che c'e' sul disco montato */
    snprintf(f, sizeof f, "%s/loader/entries/android.conf", dir);
    fd = open(f, O_RDONLY | O_CLOEXEC);
    r = fd < 0 ? -1 : read(fd, in, sizeof in - 1);
    if (fd >= 0) close(fd);
    if (r <= 0) { err_set(err, en, "voce-non-rileggibile"); goto fuori; }
    in[r] = 0;
    if (strcmp(in, out) || !strstr(in, uuid_nuovo)) { err_set(err, en, "voce-riletta-diversa"); goto fuori; }
    ok = 0;
fuori:
    sync();
    for (i = 0; i < 10; i++) {
        if (!umount(dir)) break;
        sleep(1);
    }
    if (i == 10 && ok == 0) { err_set(err, en, "smontaggio-esp-fallito"); ok = -1; }
    rmdir(dir);
    return ok;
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
    char pd[PATH_MAX], ps[PATH_MAX], uuid_esp[40];
    struct stat st;
    off_t sz;
    int esp_ok = 0, super_ok = 0, meta_ok = 0, ud = -1;

    if (!nome_valido(disco)) { err_set(err, en, "nome-disco-non-valido"); return -1; }
    valuta_disco(disco, s, &d);
    if (d.motivo[0]) { err_set(err, en, "disco-escluso-%s", d.motivo); return -1; }

    /* sorgente: tabella e piano */
    percorso(ps, sizeof ps, "/dev/%s", s->disco);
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
    percorso(pd, sizeof pd, "/dev/%s", disco);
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
    if (sz < 0 || (unsigned long long)sz < MIN_DISCO) { err_set(err, en, "troppo-piccolo"); goto fine; }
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
    avanza(P_TABELLA);

    /* 5. tabella GPT nuova: per ultima, dopo che i dati sono giusti */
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
    avanza(P_AVVIO);

    /* 6. il kernel rilegge la tabella; si aspetta che le partizioni compaiano */
    fase("avvio");
    if (blocco) {
        int fr = open(pd, O_RDONLY | O_CLOEXEC), ok = 0;
        if (fr < 0) { err_set(err, en, "riapertura-fallita-%s", strerror(errno)); goto fine; }
        for (tentativo = 0; tentativo < 10 && !ok; tentativo++) {
            if (!ioctl(fr, BLKRRPART)) ok = 1;
            else sleep(1);
        }
        close(fr);
        if (!ok) { err_set(err, en, "rilettura-della-tabella-fallita"); goto fine; }
        for (i = 0; i < np; i++) {
            char pn[80], q[PATH_MAX];
            unsigned long long v = 0;
            nome_parte_dev(disco, i + 1, pn, sizeof pn);
            for (tentativo = 0; tentativo < 150; tentativo++) {
                percorso(q, sizeof q, "/sys/class/block/%s/size", pn);
                if (!leggi_u64(q, &v) && v == pt[i].d_ultimo - pt[i].d_primo + 1) break;
                usleep(100000);
            }
            if (tentativo == 150) { err_set(err, en, "partizione-%d-non-comparsa-o-di-misura-diversa", i + 1); goto fine; }
        }
        if (scrivi_voce_esp(disco, uuid_esp, err, en)) goto fine;
    } else {
        diag("disco non a blocchi (prova): voce di avvio non scritta");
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
                snprintf(non_adatti + l, sizeof non_adatti - l, "%s%s (%s)", l ? ", " : "", v[i].nome, v[i].motivo);
            }
        }
        if (!k) printf("  nessuno (servono almeno 16 GB, e non la chiavetta da cui sei partito)\n");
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
