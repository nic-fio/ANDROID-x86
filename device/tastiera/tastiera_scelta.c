/*
 * chuwi-tastiera-scelta: su una macchina che il firmware dichiara tablet o staccabile, la tastiera i8042
 * non si conta come tastiera fisica alfabetica (binario T, rivisto nel binario V). Vedi
 * device/tastiera/LEGGIMI.md.
 *
 * Il problema: il kernel crea sempre la porta i8042 della tastiera (serio0, "AT Translated Set 2
 * keyboard") anche quando al tablet non e' attaccata nessuna tastiera. Android la conta come tastiera
 * fisica alfabetica (la classe "ALPHAKEY" di EventHub dipende dal tasto Q: la tastiera interna e'
 * alfabetica se nel suo bitmap dei tasti c'e' lo scancode del Q) e nasconde la tastiera a schermo
 * (LatinIME: onEvaluateInputViewShown e' falso con una tastiera fisica). Un file IDC non basta: non c'e'
 * un'impostazione che tolga a una tastiera la qualita' di "alfabetica" senza toglierle i caratteri.
 * Scollegare la porta (versione precedente) toglieva pero' anche i tasti del volume, che sul Chuwi
 * arrivano proprio dalla i8042 (scancode ae/b0 = KEY_VOLUMEDOWN/KEY_VOLUMEUP).
 *
 * La scelta: all'avvio si legge DMI chassis_type (/sys/class/dmi/id/chassis_type: 30 tablet, 32
 * staccabile; tutti gli altri valori, compreso 31 convertibile, o l'assenza di DMI, sono
 * "portatile/desktop": su un convertibile tipo Yoga la tastiera interna e' proprio la i8042) e:
 *  - si imposta vendor.chuwi.tastiera.tablet a 1 o 0;
 *  - se e' 1, la tastiera i8042 (il dispositivo di ingresso sotto la porta serio "i8042 KBD port") si
 *    "riduce": con EVIOCGKEYCODE_V2/EVIOCSKEYCODE_V2 (tabella per indice) ogni scancode il cui keycode non
 *    e' un tasto di sistema (volume, muto, accensione, luminosita', multimediali, ...) si rimappa a
 *    KEY_RESERVED. Il kernel (input_default_setkeycode) toglie da solo dal bitmap dei tasti il vecchio
 *    keycode se nessun altro scancode lo usa: Android, aprendo il dispositivo, vede una tastiera senza
 *    lettere (non alfabetica) e i tasti di sistema continuano a funzionare. La porta resta collegata, nessun
 *    bind_mode toccato. Le tastiere Bluetooth e USB non sono toccate (restano "fisiche" e, finche' ce n'e'
 *    una, la tastiera a schermo sparisce).
 * Sui portatili (chassis 9, 10, ...) il servizio imposta solo la proprieta' a 0 ed esce: nulla cambia.
 *
 * Ordine: il servizio parte da init (on init) e cerca la tastiera per al piu' 10 s; Android apre i
 * dispositivi di ingresso (system_server, EventHub) diversi secondi dopo, quando il dispositivo e' gia'
 * modificato.
 *
 * Ripiego manuale: riga di comando del kernel androidboot.chuwi.tastiera=fisica (si comporta da
 * portatile, per un tablet/staccabile con tastiera vera sulla porta PS/2) oppure =schermo (da tablet,
 * per esempio un convertibile senza tastiera vera), che ha la precedenza sul firmware (init la esporta
 * come ro.boot.chuwi.tastiera).
 *
 * Esito nelle proprieta' vendor.chuwi.tastiera.tablet (0/1) e vendor.chuwi.tastiera.ridotte (numero di
 * tastiere ridotte), registro "chuwi-tastiera".
 */
#include <android/log.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/system_properties.h>
#include <time.h>
#include <unistd.h>

#define TAG "chuwi-tastiera"
#define PERCORSO_CHASSIS "/sys/class/dmi/id/chassis_type"
#define CARTELLA_SERIO "/sys/bus/serio/devices"
#define NOME_PORTA_TASTIERA "i8042 KBD port"
#define ATTESA_PORTA_MS 10000
#define MAX_INDICI 4096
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

/* Tasti di sistema: gli unici che una tastiera i8042 di tablet deve continuare a dare (volume, muto,
 * accensione, sospensione, luminosita', multimediali, rotazione/blocco dello schermo, radio). Lista generica,
 * non legata a un modello. */
static int tasto_di_sistema(unsigned keycode)
{
    switch (keycode) {
    case KEY_POWER:
    case KEY_SLEEP:
    case KEY_WAKEUP:
    case KEY_SUSPEND:
    case KEY_MUTE:
    case KEY_VOLUMEDOWN:
    case KEY_VOLUMEUP:
    case KEY_MICMUTE:
    case KEY_BRIGHTNESSDOWN:
    case KEY_BRIGHTNESSUP:
    case KEY_BRIGHTNESS_CYCLE:
    case KEY_BRIGHTNESS_AUTO:
    case KEY_DISPLAY_OFF:
    case KEY_SWITCHVIDEOMODE:
    case KEY_KBDILLUMTOGGLE:
    case KEY_KBDILLUMDOWN:
    case KEY_KBDILLUMUP:
    case KEY_PLAYPAUSE:
    case KEY_PLAY:
    case KEY_PAUSECD:
    case KEY_PLAYCD:
    case KEY_STOPCD:
    case KEY_NEXTSONG:
    case KEY_PREVIOUSSONG:
    case KEY_FASTFORWARD:
    case KEY_REWIND:
    case KEY_ROTATE_DISPLAY:
    case KEY_ROTATE_LOCK_TOGGLE:
    case KEY_SCREENLOCK:
    case KEY_HOMEPAGE:
    case KEY_BACK:
    case KEY_RFKILL:
    case KEY_WLAN:
    case KEY_BLUETOOTH:
        return 1;
    default:
        return 0;
    }
}

/* Riduce una tastiera evdev ai soli tasti di sistema: rimappa a KEY_RESERVED ogni scancode (per indice) il
 * cui keycode non e' di sistema. Restituisce il numero di scancode rimappati, o -1 se la tabella non si
 * legge/scrive (permessi, dispositivo non pronto). *tenuti = scancode con un tasto di sistema. */
static int riduci_tastiera(const char *evdev, int *tenuti)
{
    int fd = open(evdev, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    int rimappati = 0;
    *tenuti = 0;
    for (unsigned i = 0; i < MAX_INDICI; i++) {
        struct input_keymap_entry ke;
        memset(&ke, 0, sizeof ke);
        ke.flags = INPUT_KEYMAP_BY_INDEX;
        ke.index = (__u16)i;
        if (ioctl(fd, EVIOCGKEYCODE_V2, &ke) < 0) {
            if (i == 0) {
                registro("%s: EVIOCGKEYCODE_V2: %s", evdev, strerror(errno));
                close(fd);
                return -1;
            }
            break; /* fine della tabella (EINVAL oltre keycodemax) */
        }
        if (ke.keycode == KEY_RESERVED)
            continue;
        if (tasto_di_sistema(ke.keycode)) {
            (*tenuti)++;
            continue;
        }
        ke.keycode = KEY_RESERVED;
        if (ioctl(fd, EVIOCSKEYCODE_V2, &ke) < 0) {
            registro("%s: EVIOCSKEYCODE_V2 indice %u: %s", evdev, i, strerror(errno));
            close(fd);
            return -1;
        }
        rimappati++;
    }
    close(fd);
    return rimappati;
}

/* Riduce ogni tastiera sotto una porta serio "i8042 KBD port": serioN/input/inputM/eventK ->
 * /dev/input/eventK. Restituisce quante tastiere ha ridotto, o -1 se non ne ha trovata nessuna. */
static int riduci_tastiere_i8042(void)
{
    DIR *d = opendir(CARTELLA_SERIO);
    if (!d)
        return -1;
    int ridotte = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (strncmp(e->d_name, "serio", 5) != 0)
            continue;
        char perc[256], desc[64];
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/description", e->d_name);
        if (leggi(perc, desc, sizeof desc) != 0 || strcmp(desc, NOME_PORTA_TASTIERA) != 0)
            continue;
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/input", e->d_name);
        DIR *di = opendir(perc);
        if (!di)
            continue; /* atkbd non ancora agganciata alla porta */
        struct dirent *ei;
        while ((ei = readdir(di)) != NULL) {
            if (strncmp(ei->d_name, "input", 5) != 0)
                continue;
            char cart[512];
            snprintf(cart, sizeof cart, CARTELLA_SERIO "/%s/input/%s", e->d_name, ei->d_name);
            DIR *dd = opendir(cart);
            if (!dd)
                continue;
            struct dirent *ev;
            while ((ev = readdir(dd)) != NULL) {
                if (strncmp(ev->d_name, "event", 5) != 0)
                    continue;
                char dev[64];
                snprintf(dev, sizeof dev, "/dev/input/%s", ev->d_name);
                int tenuti = 0;
                int r = riduci_tastiera(dev, &tenuti);
                if (r < 0)
                    continue; /* nodo non ancora creato da ueventd o errore: si riprova */
                registro("%s (%s): ridotta, %d scancode rimappati a KEY_RESERVED, %d tasti di sistema tenuti", dev,
                         e->d_name, r, tenuti);
                ridotte++;
            }
            closedir(dd);
        }
        closedir(di);
    }
    closedir(d);
    return ridotte > 0 ? ridotte : -1;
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
             tablet ? "tablet (tastiera i8042 ridotta ai tasti di sistema)" : "portatile/desktop (nulla cambia)");

    imposta("vendor.chuwi.tastiera.ridotte", "0");
    imposta("vendor.chuwi.tastiera.tablet", tablet ? "1" : "0");
    if (!tablet)
        return 0;

    int tentativi = ATTESA_PORTA_MS / PASSO_MS;
    int ridotte = -1;
    for (int i = 0; i < tentativi; i++) {
        ridotte = riduci_tastiere_i8042();
        if (ridotte > 0)
            break;
        struct timespec ts = {0, PASSO_MS * 1000000L};
        nanosleep(&ts, NULL);
    }
    if (ridotte > 0) {
        char v[16];
        snprintf(v, sizeof v, "%d", ridotte);
        imposta("vendor.chuwi.tastiera.ridotte", v);
    } else {
        registro("nessuna tastiera i8042 trovata: niente da ridurre");
    }
    return 0;
}
