/*
 * chuwi-tastiera-scelta: su una macchina che il firmware dichiara tablet o staccabile,
 * la tastiera i8042 non si conta come tastiera fisica (binario T). Vedi device/tastiera/LEGGIMI.md.
 *
 * Il problema: il kernel crea sempre la porta i8042 della tastiera (serio0, "AT Translated Set 2
 * keyboard") anche quando al tablet non e' attaccata nessuna tastiera. Android la conta come tastiera
 * fisica alfabetica (la classe "ALPHAKEY" di EventHub dipende dal tasto Q del layout) e nasconde la
 * tastiera a schermo (LatinIME: onEvaluateInputViewShown e' falso con una tastiera fisica). Un file
 * IDC non basta: non c'e' un'impostazione che tolga a una tastiera la qualita' di "alfabetica" senza
 * toglierle anche i caratteri.
 *
 * La scelta: all'avvio si legge DMI chassis_type (/sys/class/dmi/id/chassis_type: 30 tablet, 32
 * staccabile; tutti gli altri valori, compreso 31 convertibile, o l'assenza di DMI, sono
 * "portatile/desktop": su un convertibile tipo Yoga la tastiera interna e' proprio la i8042) e:
 *  - si imposta vendor.chuwi.tastiera.tablet a 1 o 0 (la legge init: chuwi-tastiera-scelta.rc accende
 *    "mostra la tastiera a schermo anche con quella fisica" dopo l'avvio);
 *  - se e' 1, la porta "i8042 KBD port" di /sys/bus/serio/devices si mette in bind manuale
 *    (bind_mode=manual, che impedisce al kernel di riagganciare atkbd dopo una sospensione o un
 *    "reconnect") e si stacca dal suo driver (drvctl=none): il dispositivo di ingresso sparisce e
 *    Android non vede piu' nessuna tastiera. E' lo stesso effetto del parametro del kernel i8042.nokbd,
 *    deciso pero' all'avvio dal firmware invece che fissato nella riga di comando. Le tastiere
 *    Bluetooth e USB non sono toccate (restano "fisiche" e, con l'impostazione accesa, convivono con
 *    la tastiera a schermo).
 * Sui portatili (chassis 9, 10, ...) il servizio imposta solo la proprieta' a 0 ed esce: nulla cambia.
 *
 * Ripiego manuale: riga di comando del kernel androidboot.chuwi.tastiera=fisica (si comporta da
 * portatile, per un tablet/staccabile con tastiera vera sulla porta PS/2) oppure =schermo (da tablet,
 * per esempio un convertibile senza tastiera vera), che ha la precedenza sul firmware (init la esporta
 * come ro.boot.chuwi.tastiera).
 *
 * La porta i8042 puo' comparire un poco dopo l'avvio di init: sulle macchine "tablet" la si cerca per
 * al piu' 5 s (se la macchina non ha i8042 il servizio finisce da solo; init non lo aspetta).
 * Esito nelle proprieta' vendor.chuwi.tastiera.tablet (0/1) e vendor.chuwi.tastiera.staccate (numero
 * di porte staccate).
 */
#include <android/log.h>
#include <dirent.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/system_properties.h>
#include <time.h>
#include <unistd.h>

#define TAG "chuwi-tastiera"
#define PERCORSO_CHASSIS "/sys/class/dmi/id/chassis_type"
#define CARTELLA_SERIO "/sys/bus/serio/devices"
#define NOME_PORTA_TASTIERA "i8042 KBD port"
#define ATTESA_PORTA_MS 5000
#define PASSO_MS 100

static void registro(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void registro(const char *fmt, ...)
{
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    __android_log_print(ANDROID_LOG_INFO, TAG, "%s", buf);
}

static void imposta(const char *nome, const char *valore)
{
    if (__system_property_set(nome, valore) != 0)
        registro("impossibile impostare %s", nome);
}

/* Legge un file di testo piccolo, senza il newline finale. -1 se non si apre. */
static int leggi(const char *percorso, char *buf, size_t n)
{
    int fd = open(percorso, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    ssize_t r = read(fd, buf, n - 1);
    close(fd);
    if (r < 0)
        return -1;
    buf[r] = 0;
    while (r > 0 && (buf[r - 1] == '\n' || buf[r - 1] == '\r' || buf[r - 1] == ' '))
        buf[--r] = 0;
    return 0;
}

static int scrivi(const char *percorso, const char *testo)
{
    int fd = open(percorso, O_WRONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    ssize_t n = (ssize_t)strlen(testo);
    ssize_t r = write(fd, testo, (size_t)n);
    close(fd);
    return r == n ? 0 : -1;
}

/* Tipo di chassis dichiarato dal firmware (SMBIOS tipo 3, bit di blocco escluso dal kernel); -1 se manca. */
static int tipo_chassis(void)
{
    char buf[32];
    if (leggi(PERCORSO_CHASSIS, buf, sizeof buf) != 0 || !*buf)
        return -1;
    return atoi(buf);
}

/* 30 = tablet, 32 = staccabile (specifica SMBIOS, tipo 3). Non il 31 (convertibile): sugli Yoga e simili
 * la tastiera interna e' la i8042. */
static int chassis_da_tablet(int tipo)
{
    return tipo == 30 || tipo == 32;
}

/* Stacca dal driver ogni porta "i8042 KBD port"; restituisce quante ne ha staccate, o -1 se nessuna. */
static int stacca_porte_tastiera(void)
{
    DIR *d = opendir(CARTELLA_SERIO);
    if (!d)
        return -1;
    int staccate = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (strncmp(e->d_name, "serio", 5) != 0)
            continue;
        char perc[256], desc[64];
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/description", e->d_name);
        if (leggi(perc, desc, sizeof desc) != 0 || strcmp(desc, NOME_PORTA_TASTIERA) != 0)
            continue;
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/bind_mode", e->d_name);
        if (scrivi(perc, "manual") != 0)
            registro("%s: bind_mode=manual non riuscito", e->d_name);
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/drvctl", e->d_name);
        if (scrivi(perc, "none") != 0) {
            registro("%s: drvctl=none non riuscito", e->d_name);
            continue;
        }
        registro("%s: tastiera i8042 staccata", e->d_name);
        staccate++;
    }
    closedir(d);
    return staccate > 0 ? staccate : -1;
}

int main(void)
{
    char scelta[PROP_VALUE_MAX] = "";
    __system_property_get("ro.boot.chuwi.tastiera", scelta);
    int tipo = tipo_chassis();
    int tablet = chassis_da_tablet(tipo);
    if (!strcmp(scelta, "fisica"))
        tablet = 0;
    else if (!strcmp(scelta, "schermo"))
        tablet = 1;
    registro("chassis_type=%d, riga di comando=\"%s\": %s", tipo, scelta,
             tablet ? "tablet (tastiera i8042 non fisica)" : "portatile/desktop (nulla cambia)");

    imposta("vendor.chuwi.tastiera.staccate", "0");
    imposta("vendor.chuwi.tastiera.tablet", tablet ? "1" : "0");
    if (!tablet)
        return 0;

    int tentativi = ATTESA_PORTA_MS / PASSO_MS;
    int staccate = -1;
    for (int i = 0; i < tentativi; i++) {
        staccate = stacca_porte_tastiera();
        if (staccate > 0)
            break;
        struct timespec ts = {0, PASSO_MS * 1000000L};
        nanosleep(&ts, NULL);
    }
    if (staccate > 0) {
        char v[16];
        snprintf(v, sizeof v, "%d", staccate);
        imposta("vendor.chuwi.tastiera.staccate", v);
    } else {
        registro("nessuna porta i8042 della tastiera trovata: niente da staccare");
    }
    return 0;
}
