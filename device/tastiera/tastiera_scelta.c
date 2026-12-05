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
 * Sui portatili (chassis 9, 10, ...) il servizio imposta la proprieta' a 0 e non tocca la tastiera; resta solo in
 * attesa di un eventuale interruttore SW_TABLET_MODE (sezione "Convertibili" qui sotto). Senza interruttore nulla cambia.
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
 * Convertibili (binario 4-E, fase 4.5): sulle macchine che NON sono tablet per chassis (portatili, convertibili
 * con la cerniera a 360 gradi, chassis 31) il servizio non esce: resta in attesa (poll, una scansione di
 * /dev/input al secondo per i dispositivi che compaiono dopo) di un dispositivo di ingresso con l'interruttore
 * SW_TABLET_MODE (intel-vbtn, intel-hid, asus-wmi, ideapad-laptop, ...). Android da solo con quell'interruttore
 * non fa nulla (lo legge solo InputManagerService, che lo passa ai listener: nessuna tastiera viene tolta e
 * LatinIME resta nascosto). Con l'interruttore acceso (tastiera rivoltata dietro lo schermo) la porta serio
 * "i8042 KBD port" si stacca dal suo driver (bind_mode=manual, drvctl=none): la tastiera interna sparisce per
 * Android, che mostra la tastiera a schermo e (con patch-aosp/desktop) torna a tutto schermo; a interruttore
 * spento si riattacca (bind_mode=auto, drvctl=rescan: atkbd ricrea il dispositivo con la tabella completa).
 * Piu' dispositivi con l'interruttore: basta uno acceso. Se il dispositivo dell'interruttore sparisce vale
 * "spento". All'avvio con l'interruttore gia' spento non si tocca nulla. Limite: solo la tastiera sulla porta
 * i8042; una tastiera interna su altri bus (I2C-HID, USB interna) resta com'e' (il controllo delle finestre,
 * nel Shell, la ignora comunque in modo tablet, ma la tastiera a schermo non compare).
 *
 * Esito nelle proprieta' vendor.chuwi.tastiera.tablet (0/1, per chassis), vendor.chuwi.tastiera.ridotte (numero di
 * tastiere ridotte) e vendor.chuwi.tastiera.rivoltata (0/1, interruttore SW_TABLET_MODE; assente se la macchina
 * e' un tablet per chassis), registro "chuwi-tastiera".
 */
#include <android/log.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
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
#define CARTELLA_INPUT "/dev/input"
#define MAX_EVENT 256
#define SCANSIONE_MS 1000
#define RIPROVA_MS 10000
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

/* --- Convertibili: interruttore SW_TABLET_MODE ------------------------------------------------------ */

static int fd_sw[MAX_EVENT];    /* dispositivo con SW_TABLET_MODE aperto (-1 = nessuno) */
static int stato_sw[MAX_EVENT]; /* ultimo stato dell'interruttore di quel dispositivo */
static int visto[MAX_EVENT];    /* nodo gia' esaminato e senza interruttore */

static int bit_attivo(const unsigned char *mappa, unsigned bit)
{
    return (mappa[bit / 8] >> (bit % 8)) & 1;
}

static void chiudi_sw(int n)
{
    if (fd_sw[n] >= 0)
        close(fd_sw[n]);
    fd_sw[n] = -1;
    stato_sw[n] = 0;
}

/* Esamina i nodi /dev/input/eventN nuovi: apre e tiene aperti quelli con SW_TABLET_MODE; dimentica quelli spariti. */
static void scansiona_input(void)
{
    unsigned char presente[MAX_EVENT];
    memset(presente, 0, sizeof presente);
    DIR *d = opendir(CARTELLA_INPUT);
    if (!d)
        return;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        unsigned n;
        char resto;
        if (sscanf(e->d_name, "event%u%c", &n, &resto) != 1 || n >= MAX_EVENT)
            continue;
        presente[n] = 1;
        if (fd_sw[n] >= 0 || visto[n])
            continue;
        char dev[64];
        snprintf(dev, sizeof dev, CARTELLA_INPUT "/%s", e->d_name);
        int fd = open(dev, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0)
            continue; /* nodo non ancora utilizzabile: si riprova alla scansione dopo */
        unsigned char tipi[(EV_MAX + 8) / 8];
        unsigned char sw[(SW_MAX + 8) / 8];
        memset(tipi, 0, sizeof tipi);
        memset(sw, 0, sizeof sw);
        if (ioctl(fd, EVIOCGBIT(0, sizeof tipi), tipi) >= 0 && bit_attivo(tipi, EV_SW) &&
            ioctl(fd, EVIOCGBIT(EV_SW, sizeof sw), sw) >= 0 && bit_attivo(sw, SW_TABLET_MODE)) {
            unsigned char stato[(SW_MAX + 8) / 8];
            memset(stato, 0, sizeof stato);
            if (ioctl(fd, EVIOCGSW(sizeof stato), stato) < 0)
                memset(stato, 0, sizeof stato);
            fd_sw[n] = fd;
            stato_sw[n] = bit_attivo(stato, SW_TABLET_MODE);
            registro("%s: interruttore SW_TABLET_MODE trovato, stato %d", dev, stato_sw[n]);
        } else {
            close(fd);
            visto[n] = 1;
        }
    }
    closedir(d);
    for (int n = 0; n < MAX_EVENT; n++) {
        if (!presente[n]) {
            visto[n] = 0;
            if (fd_sw[n] >= 0) {
                registro("event%d: dispositivo con l'interruttore sparito", n);
                chiudi_sw(n);
            }
        }
    }
}

/* Legge gli eventi pendenti da un dispositivo con l'interruttore; lo chiude se e' sparito. */
static void leggi_eventi_sw(int n)
{
    struct input_event ev[16];
    for (;;) {
        ssize_t r = read(fd_sw[n], ev, sizeof ev);
        if (r < 0) {
            if (errno != EAGAIN && errno != EINTR)
                chiudi_sw(n); /* ENODEV: il dispositivo e' stato rimosso */
            return;
        }
        if (r == 0) {
            chiudi_sw(n);
            return;
        }
        for (size_t i = 0; i < (size_t)r / sizeof ev[0]; i++) {
            if (ev[i].type == EV_SW && ev[i].code == SW_TABLET_MODE)
                stato_sw[n] = ev[i].value ? 1 : 0;
        }
    }
}

static int rivoltata_ora(void)
{
    for (int n = 0; n < MAX_EVENT; n++)
        if (fd_sw[n] >= 0 && stato_sw[n])
            return 1;
    return 0;
}

static int scrivi_sysfs(const char *percorso, const char *valore)
{
    int fd = open(percorso, O_WRONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    ssize_t r = write(fd, valore, strlen(valore));
    close(fd);
    return r < 0 ? -1 : 0;
}

/* Stacca (staccare=1) o riattacca (staccare=0) ogni porta serio "i8042 KBD port". Restituisce quante ne ha
 * trattate, 0 se non ne ha trovate. */
static int porte_tastiera(int staccare)
{
    DIR *d = opendir(CARTELLA_SERIO);
    if (!d)
        return 0;
    int trattate = 0;
    struct dirent *e;
    while ((e = readdir(d)) != NULL) {
        if (strncmp(e->d_name, "serio", 5) != 0)
            continue;
        char perc[256], desc[64];
        snprintf(perc, sizeof perc, CARTELLA_SERIO "/%s/description", e->d_name);
        if (leggi(perc, desc, sizeof desc) != 0 || strcmp(desc, NOME_PORTA_TASTIERA) != 0)
            continue;
        char bind[256], drv[256];
        snprintf(bind, sizeof bind, CARTELLA_SERIO "/%s/bind_mode", e->d_name);
        snprintf(drv, sizeof drv, CARTELLA_SERIO "/%s/drvctl", e->d_name);
        if (staccare) {
            /* bind_mode=manual: il kernel non riaggancia atkbd da solo (dopo una sospensione o un reconnect) */
            if (scrivi_sysfs(bind, "manual") != 0)
                registro("%s: bind_mode=manual non riuscito: %s", e->d_name, strerror(errno));
            if (scrivi_sysfs(drv, "none") != 0) {
                registro("%s: drvctl=none non riuscito: %s", e->d_name, strerror(errno));
                continue;
            }
        } else {
            if (scrivi_sysfs(bind, "auto") != 0)
                registro("%s: bind_mode=auto non riuscito: %s", e->d_name, strerror(errno));
            if (scrivi_sysfs(drv, "rescan") != 0) {
                registro("%s: drvctl=rescan non riuscito: %s", e->d_name, strerror(errno));
                continue;
            }
        }
        trattate++;
    }
    closedir(d);
    return trattate;
}

static long ms_ora(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

/* Resta in attesa dell'interruttore e segue la posizione della tastiera (vedi l'intestazione). Non ritorna. */
static void segui_interruttore(void)
{
    for (int n = 0; n < MAX_EVENT; n++)
        fd_sw[n] = -1;
    int voluta = 0;      /* stato che l'interruttore chiede */
    int applicata = 0;   /* stato in cui abbiamo messo la tastiera: 1 = i8042 staccata da noi */
    long da_riprovare = 0; /* fino a quando riprovare se la porta non c'e' ancora (ms, 0 = niente) */
    for (;;) {
        scansiona_input();
        struct pollfd pfd[MAX_EVENT];
        int idx[MAX_EVENT];
        int np = 0;
        for (int n = 0; n < MAX_EVENT; n++) {
            if (fd_sw[n] < 0)
                continue;
            pfd[np].fd = fd_sw[n];
            pfd[np].events = POLLIN;
            pfd[np].revents = 0;
            idx[np++] = n;
        }
        poll(np ? pfd : NULL, np, SCANSIONE_MS);
        for (int i = 0; i < np; i++) {
            if (fd_sw[idx[i]] < 0)
                continue;
            if (pfd[i].revents & (POLLIN | POLLERR | POLLHUP))
                leggi_eventi_sw(idx[i]);
        }
        int nuova = rivoltata_ora();
        if (nuova != voluta) {
            voluta = nuova;
            registro("interruttore SW_TABLET_MODE: %s", voluta ? "acceso (tastiera rivoltata)" : "spento (tastiera davanti)");
            imposta("vendor.chuwi.tastiera.rivoltata", voluta ? "1" : "0");
            da_riprovare = ms_ora() + RIPROVA_MS;
        }
        if (voluta != applicata && da_riprovare && ms_ora() <= da_riprovare) {
            int t = porte_tastiera(voluta);
            if (t > 0) {
                registro("tastiera i8042 %s (%d porte)", voluta ? "staccata" : "riattaccata", t);
                applicata = voluta;
                da_riprovare = 0;
            }
        } else if (voluta == applicata) {
            da_riprovare = 0;
        }
    }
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
             tablet ? "tablet (tastiera i8042 ridotta ai tasti di sistema)" : "portatile/desktop (la tastiera non si tocca; si segue SW_TABLET_MODE se c'e')");

    imposta("vendor.chuwi.tastiera.ridotte", "0");
    imposta("vendor.chuwi.tastiera.tablet", tablet ? "1" : "0");
    if (!tablet) {
        imposta("vendor.chuwi.tastiera.rivoltata", "0");
        segui_interruttore(); /* convertibili: non ritorna */
        return 0;
    }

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
