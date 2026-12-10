/*
 * chuwi-sospensione: prepara la sospensione del sistema (binario 3-F, fase 3.6). Vedi
 * hal/sospensione/LEGGIMI.md.
 *
 * Il servizio di AOSP che sospende davvero (android.system.suspend, con il suo HAL AIDL) c'e' gia' e
 * scrive sempre "mem" in /sys/power/state; mancano tre cose che dipendono dalla macchina, e le fa questo
 * piccolo servizio, avviato da init a boot_completed:
 *
 *  1. Modo di sospensione. Cosa sia "mem" lo decide /sys/power/mem_sleep: s2idle (S0ix, tutto il
 *     sistema resta acceso ma in riposo) oppure deep (S3). Il kernel sceglie da solo il modo giusto:
 *     s2idle se il firmware dichiara "Low Power S0 Idle" (LPS0, i PC e i tablet Intel moderni, dove S3
 *     di solito non c'e' o non funziona), deep se la macchina ha S3 e nessun S0ix. "auto" (predefinito)
 *     lascia quella scelta e la registra con il motivo; la riga di comando del kernel puo' forzarla:
 *     chuwi.sospensione=auto|deep|s2idle (se il modo chiesto non esiste su questa macchina si tiene
 *     quello del kernel). Esito in vendor.chuwi.sospensione.modo e .motivo.
 *  2. Sorgenti di risveglio. Il kernel lascia "disabled" power/wakeup di quasi tutto (tastiere USB
 *     comprese): senza, la macchina sospesa non si sveglia mai con la tastiera. Per ogni dispositivo
 *     di input che e' un tasto di accensione/sospensione/risveglio (KEY_POWER, KEY_SLEEP, KEY_WAKEUP:
 *     ACPI, gpio-keys, intel-hid...), un coperchio (SW_LID) o una tastiera con le lettere, si abilita
 *     power/wakeup di lui e di tutti i suoi antenati in sysfs (interfaccia USB, hub, controller xHCI,
 *     ...: la catena deve essere abilitata per intero). Mouse e touch NON svegliano (un tablet in tasca
 *     non deve riaccendersi). I dispositivi che compaiono dopo (USB) si vedono ogni pochi secondi.
 *  2b. Eccezione alla regola "mouse e touch non svegliano": controller Bluetooth USB Realtek. Per i chip
 *     Realtek btusb, alla sospensione di sistema, se il dispositivo USB non puo' svegliare la macchina
 *     (power/wakeup disabled) imposta reset_resume: il chip perde il firmware, viene azzerato a ogni
 *     risveglio, il firmware ricaricato e lo stack Bluetooth riparte (BLU-16). Con power/wakeup enabled il
 *     dispositivo resta alimentato e non si azzera. Per ogni controller in /sys/class/bluetooth legato a
 *     btusb E Realtek (idVendor 0bda o manufacturer "Realtek", letti dal dispositivo USB) si abilita
 *     power/wakeup del solo dispositivo USB (il genitore dell'interfaccia). Gli altri controller (es. Intel)
 *     non si toccano: il loro esito e' "non necessario". Spento con chuwi.bt_risveglio=0 sulla riga di
 *     comando; esito in vendor.chuwi.sospensione.btrisveglio. Effetto: il Bluetooth Realtek puo' svegliare
 *     il tablet; gli avvisi di questo punto si scrivono solo quando lo stato di un controller cambia.
 *  3. Bluetooth senza adattatore. Se il Bluetooth e' acceso e non c'e' nessun adattatore, lo stack di
 *     Android resta "in accensione" per sempre tenendo preso il wakelock "bluetooth_gd_timer": la
 *     macchina non si sospende piu' (PC senza Bluetooth, QEMU). Se dopo un'attesa non c'e' nessun hciN
 *     si spegne il Bluetooth (vendor.chuwi.sospensione.bt=spegni, init lancia "cmd bluetooth_manager
 *     disable"); se l'adattatore arriva dopo (chiavetta USB) lo si riaccende (=accendi). Si spegne con
 *     chuwi.sospensione.bt=0 sulla riga di comando.
 *
 * Nessun valore dipende dal modello. Compilato con -DCHUWI_PROVA gira anche sul server (prova su un
 * finto sysfs, vedi prova/prova-host.sh): la radice di sysfs, la riga di comando e le proprieta'
 * (stampate invece di essere scritte) si passano dall'ambiente.
 */

#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifdef CHUWI_PROVA
static void log_(const char *liv, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    fprintf(stdout, "LOG %s ", liv);
    vfprintf(stdout, fmt, ap);
    fputc('\n', stdout);
    fflush(stdout);
    va_end(ap);
}
#define LOGI(...) log_("I", __VA_ARGS__)
#define LOGW(...) log_("W", __VA_ARGS__)
#define LOGE(...) log_("E", __VA_ARGS__)
static void imposta_prop(const char *nome, const char *valore) {
    printf("PROP %s=%s\n", nome, valore);
    fflush(stdout);
}
#else
#include <android/log.h>
#include <sys/system_properties.h>
#define LOG_TAG "chuwi-sospensione"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)
static void imposta_prop(const char *nome, const char *valore) {
    if (__system_property_set(nome, valore) != 0) LOGE("impossibile scrivere %s=%s", nome, valore);
}
#endif

#define PROP_MODO "vendor.chuwi.sospensione.modo"
#define PROP_MOTIVO "vendor.chuwi.sospensione.motivo"
#define PROP_BT "vendor.chuwi.sospensione.bt"
#define PROP_RISVEGLI "vendor.chuwi.sospensione.risvegli"
#define PROP_BT_RISVEGLIO "vendor.chuwi.sospensione.btrisveglio"

/* codici dei tasti (linux/input-event-codes.h) e interruttore del coperchio */
#define K_ENTER 28
#define K_Q 16
#define K_SPACE 57
#define K_POWER 116
#define K_SLEEP 142
#define K_WAKEUP 143
#define SW_LID_BIT 0

/* buffer per un percorso composto da due pezzi lunghi quanto PATH_MAX piu' il nome di un file */
#define PB (2 * PATH_MAX + 512)

#define ATTESA_BT_S 20       /* dopo boot_completed, prima di dire "nessun adattatore" */
#define INTERVALLO_MS 3000   /* ogni quanto si guardano dispositivi nuovi e adattatori */

static const char *radice = ""; /* prefisso di tutti i percorsi di sysfs e /proc (solo prova) */
static const char *file_cmdline = NULL; /* predefinito: /proc/cmdline sotto la radice */
static volatile sig_atomic_t fermati;

static const char *pct(char *buf, size_t n, const char *fmt, ...) {
    va_list ap;
    int k = snprintf(buf, n, "%s", radice);
    va_start(ap, fmt);
    if (k >= 0 && (size_t)k < n) vsnprintf(buf + k, n - (size_t)k, fmt, ap);
    va_end(ap);
    return buf;
}

/* legge un file di testo in buf (terminato, senza spazi finali); -1 se non si apre */
static int leggi(const char *path, char *buf, size_t n) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t k;
    if (fd < 0) return -1;
    k = read(fd, buf, n - 1);
    close(fd);
    if (k < 0) return -1;
    while (k > 0 && isspace((unsigned char)buf[k - 1])) k--;
    buf[k] = 0;
    return (int)k;
}

static int scrivi(const char *path, const char *testo) {
    int fd = open(path, O_WRONLY | O_TRUNC | O_CLOEXEC); /* O_TRUNC: sysfs lo ignora, serve al finto sysfs della prova */
    ssize_t k;
    if (fd < 0) return -1;
    k = write(fd, testo, strlen(testo));
    close(fd);
    return k < 0 ? -1 : 0;
}

/* ---- 1. modo di sospensione --------------------------------------------------------------------- */

/* Valore di "nome=" fra i parametri della riga di comando (l'ultimo vince); 0 se assente. */
static int param_cmdline(const char *cmdline, const char *nome, char *valore, size_t n) {
    size_t ln = strlen(nome);
    const char *p = cmdline;
    int trovato = 0;
    while (*p) {
        const char *fine;
        size_t len;
        while (*p == ' ' || *p == '\n' || *p == '\t') p++;
        fine = p;
        while (*fine && *fine != ' ' && *fine != '\n' && *fine != '\t') fine++;
        len = (size_t)(fine - p);
        if (len > ln && strncmp(p, nome, ln) == 0 && p[ln] == '=') {
            size_t lv = len - ln - 1;
            if (lv >= n) lv = n - 1;
            memcpy(valore, p + ln + 1, lv);
            valore[lv] = 0;
            trovato = 1;
        }
        p = fine;
    }
    return trovato;
}

/* Cerca "modo" fra le voci di mem_sleep ("s2idle [deep]"); *scelto = 1 se e' quella fra parentesi. */
static int modo_presente(const char *elenco, const char *modo, int *scelto) {
    const char *p = elenco;
    size_t lm = strlen(modo);
    while (*p) {
        const char *fine;
        int par = 0;
        while (*p == ' ') p++;
        if (*p == '[') { par = 1; p++; }
        fine = p;
        while (*fine && *fine != ' ' && *fine != ']') fine++;
        if ((size_t)(fine - p) == lm && strncmp(p, modo, lm) == 0) {
            if (scelto) *scelto = par;
            return 1;
        }
        p = fine;
        if (*p == ']') p++;
    }
    return 0;
}

static void scegli_modo(const char *cmdline) {
    char path[PATH_MAX], elenco[128], richiesto[32] = "auto", scelto[32] = "", motivo[48];
    int sel = 0, n_modi = 0;
    const char *p;

    pct(path, sizeof path, "/sys/power/mem_sleep");
    if (leggi(path, elenco, sizeof elenco) <= 0) {
        LOGW("mem_sleep non leggibile (%s): il kernel non offre la sospensione?", path);
        imposta_prop(PROP_MODO, "nessuno");
        imposta_prop(PROP_MOTIVO, "mem_sleep-assente");
        return;
    }
    for (p = elenco; *p; p++)
        if (*p != ' ' && (p == elenco || p[-1] == ' ')) n_modi++;
    param_cmdline(cmdline, "chuwi.sospensione", richiesto, sizeof richiesto);
    motivo[0] = 0;

    if (strcmp(richiesto, "deep") == 0 || strcmp(richiesto, "s2idle") == 0) {
        if (!modo_presente(elenco, richiesto, &sel)) {
            LOGW("chuwi.sospensione=%s chiesto, ma questa macchina offre solo \"%s\": resta la scelta del kernel", richiesto, elenco);
            snprintf(motivo, sizeof motivo, "cmdline-non-disponibile");
        } else if (sel) {
            snprintf(motivo, sizeof motivo, "cmdline");
        } else if (scrivi(path, richiesto) == 0) {
            snprintf(motivo, sizeof motivo, "cmdline");
        } else {
            LOGE("scrittura di %s in %s fallita: %s", richiesto, path, strerror(errno));
            snprintf(motivo, sizeof motivo, "cmdline-scrittura-fallita");
        }
    } else {
        if (strcmp(richiesto, "auto") != 0)
            LOGW("chuwi.sospensione=%s non valido (atteso auto, deep o s2idle): si usa auto", richiesto);
        /* auto: si tiene la scelta del kernel (s2idle se il firmware dichiara S0ix, altrimenti deep). Il
         * motivo dice quale delle due strade e' stata presa. */
        if (n_modi <= 1) {
            snprintf(motivo, sizeof motivo, "auto-unico");
        } else {
            char lps0[PATH_MAX], tmp[32];
            int s0ix = leggi(pct(lps0, sizeof lps0, "/sys/devices/system/cpu/cpuidle/low_power_idle_system_residency_us"),
                             tmp, sizeof tmp) >= 0;
            snprintf(motivo, sizeof motivo, "%s", modo_presente(elenco, "s2idle", &sel) && sel ? (s0ix ? "auto-s0ix" : "auto-kernel") : "auto-s3");
        }
    }
    if (leggi(path, elenco, sizeof elenco) > 0) {
        const char *a = strchr(elenco, '[');
        const char *b = a ? strchr(a, ']') : NULL;
        if (a && b && b - a - 1 < (int)sizeof scelto) {
            memcpy(scelto, a + 1, (size_t)(b - a - 1));
            scelto[b - a - 1] = 0;
        }
    }
    if (!scelto[0] && strncmp(motivo, "cmdline", 7) == 0 && strcmp(motivo, "cmdline-non-disponibile") != 0 &&
        strcmp(motivo, "cmdline-scrittura-fallita") != 0)
        snprintf(scelto, sizeof scelto, "%s", richiesto); /* finto sysfs senza parentesi */
    LOGI("mem_sleep: \"%s\" (scelto: %s, motivo: %s)", elenco, scelto[0] ? scelto : "?", motivo);
    imposta_prop(PROP_MODO, scelto[0] ? scelto : "sconosciuto");
    imposta_prop(PROP_MOTIVO, motivo);
}

/* ---- 2. sorgenti di risveglio ------------------------------------------------------------------- */

/* bit "bit" di una mappa di sysfs (capabilities/key: parole esadecimali separate da spazi, la piu'
 * significativa per prima, lunghe quanto un unsigned long del kernel). */
static int bit_acceso(const char *mappa, int bit) {
    unsigned long parole[64];
    int n = 0, i;
    char *copia = strdup(mappa), *tok, *salva = NULL;
    int risultato = 0;
    if (!copia) return 0;
    for (tok = strtok_r(copia, " \n", &salva); tok && n < 64; tok = strtok_r(NULL, " \n", &salva))
        parole[n++] = strtoul(tok, NULL, 16);
    i = n - 1 - bit / (int)(8 * sizeof(unsigned long));
    if (i >= 0 && i < n) risultato = (int)((parole[i] >> (bit % (int)(8 * sizeof(unsigned long)))) & 1UL);
    free(copia);
    return risultato;
}

/* Abilita power/wakeup del dispositivo e di tutti i suoi antenati sotto /sys/devices. Restituisce quanti
 * file ha cambiato; *incapaci conta quelli che non si sono lasciati scrivere. */
static int abilita_catena(const char *reale, int *incapaci) {
    char dir[PATH_MAX], path[PB], val[32];
    char base[PATH_MAX];
    int cambiati = 0;
    pct(base, sizeof base, "/sys/devices");
    snprintf(dir, sizeof dir, "%s", reale);
    while (strlen(dir) > strlen(base) && strncmp(dir, base, strlen(base)) == 0) {
        char *slash;
        snprintf(path, sizeof path, "%s/power/wakeup", dir);
        if (leggi(path, val, sizeof val) >= 0 && strcmp(val, "disabled") == 0) {
            if (scrivi(path, "enabled") == 0) {
                LOGI("risveglio abilitato: %s", dir + strlen(radice));
                cambiati++;
            } else {
                LOGW("risveglio non abilitabile (%s): %s", path + strlen(radice), strerror(errno));
                if (incapaci) (*incapaci)++;
            }
        }
        slash = strrchr(dir, '/');
        if (!slash) break;
        *slash = 0;
    }
    return cambiati;
}

/* Guarda i dispositivi di input e abilita il risveglio per i tasti di accensione, i coperchi e le tastiere.
 * Restituisce il numero di sorgenti riconosciute. */
static int scansiona_input(int *cambiati_tot) {
    char classe[PATH_MAX], path[PB], reale[PATH_MAX], mappa[1024];
    DIR *d;
    struct dirent *e;
    int riconosciuti = 0;

    pct(classe, sizeof classe, "/sys/class/input");
    d = opendir(classe);
    if (!d) return 0;
    while ((e = readdir(d)) != NULL) {
        int pulsante, coperchio, tastiera;
        char nome[96] = "";
        if (strncmp(e->d_name, "input", 5) != 0) continue; /* niente eventN, mouseN, jsN */
        snprintf(path, sizeof path, "%s/%s/capabilities/key", classe, e->d_name);
        pulsante = tastiera = 0;
        if (leggi(path, mappa, sizeof mappa) >= 0) {
            pulsante = bit_acceso(mappa, K_POWER) || bit_acceso(mappa, K_SLEEP) || bit_acceso(mappa, K_WAKEUP);
            /* tastiera con le lettere: Invio, Q e spazio insieme (esclude tasti di sistema, volume, mouse) */
            tastiera = bit_acceso(mappa, K_ENTER) && bit_acceso(mappa, K_Q) && bit_acceso(mappa, K_SPACE);
        }
        snprintf(path, sizeof path, "%s/%s/capabilities/sw", classe, e->d_name);
        coperchio = leggi(path, mappa, sizeof mappa) >= 0 && bit_acceso(mappa, SW_LID_BIT);
        if (!pulsante && !coperchio && !tastiera) continue;
        snprintf(path, sizeof path, "%s/%s", classe, e->d_name);
        if (!realpath(path, reale)) continue;
        snprintf(path, sizeof path, "%s/%s/name", classe, e->d_name);
        leggi(path, nome, sizeof nome);
        riconosciuti++;
        LOGI("sorgente di risveglio: %s \"%s\" (%s%s%s)", e->d_name, nome, pulsante ? "tasto " : "", coperchio ? "coperchio " : "",
             tastiera ? "tastiera" : "");
        *cambiati_tot += abilita_catena(reale, NULL);
    }
    closedir(d);
    return riconosciuti;
}

/* ---- 2b. Bluetooth USB: power/wakeup del dispositivo ---------------------------------------------- */

/* Dispositivo USB di un controller Bluetooth legato a btusb: risale da /sys/class/bluetooth/hciN fino alla
 * cartella che ha il collegamento "driver" verso btusb (l'interfaccia USB); il dispositivo e' il suo genitore.
 * Scrive in udev il percorso reale; 0 se il controller non e' un btusb. */
static int dispositivo_btusb(const char *hci, char *udev, size_t n) {
    char dir[PATH_MAX], base[PATH_MAX], path[PB], dest[PATH_MAX];
    char *slash;
    if (!realpath(hci, dir)) return 0;
    pct(base, sizeof base, "/sys/devices");
    while (strlen(dir) > strlen(base) && strncmp(dir, base, strlen(base)) == 0) {
        ssize_t k;
        snprintf(path, sizeof path, "%s/driver", dir);
        k = readlink(path, dest, sizeof dest - 1);
        if (k > 0) {
            const char *nome;
            dest[k] = 0;
            nome = strrchr(dest, '/');
            if (strcmp(nome ? nome + 1 : dest, "btusb") != 0) return 0;
            slash = strrchr(dir, '/');
            if (!slash) return 0;
            *slash = 0;
            snprintf(udev, n, "%s", dir);
            return 1;
        }
        slash = strrchr(dir, '/');
        if (!slash) break;
        *slash = 0;
    }
    return 0;
}

/* Controller Realtek (gli unici per cui btusb imposta reset_resume, BTUSB_WAKEUP_AUTOSUSPEND): idVendor 0bda
 * oppure manufacturer che contiene "Realtek" (maiuscole indifferenti), letti dal dispositivo USB. */
static int dispositivo_realtek(const char *udev) {
    char path[PB], val[128];
    size_t i;
    snprintf(path, sizeof path, "%s/idVendor", udev);
    if (leggi(path, val, sizeof val) > 0 && strcasecmp(val, "0bda") == 0) return 1;
    snprintf(path, sizeof path, "%s/manufacturer", udev);
    if (leggi(path, val, sizeof val) > 0) {
        for (i = 0; val[i]; i++) val[i] = (char)tolower((unsigned char)val[i]);
        if (strstr(val, "realtek")) return 1;
    }
    return 0;
}

/* Ultimo esito per controller (chiave: hciN + dispositivo USB): gli avvisi si scrivono solo quando cambia,
 * non a ogni giro di 3 s. Restituisce 1 se l'esito e' diverso dall'ultimo ricordato (e lo ricorda). */
#define BT_MAX 8
enum { BT_E_ABILITATO = 1, BT_E_SENZA_WAKEUP, BT_E_NON_ABILITABILE, BT_E_NON_REALTEK };
static struct { char chiave[PB]; int esito; } bt_ricordo[BT_MAX];
static int bt_esito_cambiato(const char *chiave, int esito) {
    int i, libero = -1;
    for (i = 0; i < BT_MAX; i++) {
        if (bt_ricordo[i].chiave[0] && strcmp(bt_ricordo[i].chiave, chiave) == 0) {
            if (bt_ricordo[i].esito == esito) return 0;
            bt_ricordo[i].esito = esito;
            return 1;
        }
        if (!bt_ricordo[i].chiave[0] && libero < 0) libero = i;
    }
    if (libero >= 0) {
        snprintf(bt_ricordo[libero].chiave, sizeof bt_ricordo[libero].chiave, "%s", chiave);
        bt_ricordo[libero].esito = esito;
    }
    return 1; /* tabella piena: nel dubbio si scrive */
}

/* Abilita power/wakeup del dispositivo USB dei controller Bluetooth btusb Realtek. Restituisce quanti ne hanno il
 * risveglio abilitato (gia' o ora); *cambiati conta le scritture riuscite, *incapaci i controller Realtek che non lo
 * accettano (file assente o non scrivibile), *non_necessari i controller non Realtek (non toccati). */
static int scansiona_bt(int *cambiati, int *incapaci, int *non_necessari) {
    char classe[PATH_MAX], hci[PB], udev[PATH_MAX], path[PB], val[32], chiave[PB];
    DIR *d;
    struct dirent *e;
    int ok = 0;

    pct(classe, sizeof classe, "/sys/class/bluetooth");
    d = opendir(classe);
    if (!d) return 0;
    while ((e = readdir(d)) != NULL) {
        if (strncmp(e->d_name, "hci", 3) != 0 || strchr(e->d_name, ':')) continue;
        snprintf(hci, sizeof hci, "%s/%s", classe, e->d_name);
        if (!dispositivo_btusb(hci, udev, sizeof udev)) continue;
        snprintf(chiave, sizeof chiave, "%s|%s", e->d_name, udev);
        if (!dispositivo_realtek(udev)) {
            if (bt_esito_cambiato(chiave, BT_E_NON_REALTEK))
                LOGI("%s: controller non Realtek, risveglio del dispositivo USB non toccato (%s)", e->d_name, udev + strlen(radice));
            (*non_necessari)++;
            continue;
        }
        snprintf(path, sizeof path, "%s/power/wakeup", udev);
        if (leggi(path, val, sizeof val) < 0) {
            if (bt_esito_cambiato(chiave, BT_E_SENZA_WAKEUP))
                LOGW("%s: il dispositivo USB non ha power/wakeup (%s): il chip sara' azzerato a ogni risveglio", e->d_name,
                     udev + strlen(radice));
            (*incapaci)++;
        } else if (strcmp(val, "enabled") == 0) {
            bt_esito_cambiato(chiave, BT_E_ABILITATO);
            ok++;
        } else if (scrivi(path, "enabled") == 0) {
            LOGI("%s: risveglio del dispositivo Bluetooth USB abilitato: %s", e->d_name, udev + strlen(radice));
            bt_esito_cambiato(chiave, BT_E_ABILITATO);
            (*cambiati)++;
            ok++;
        } else {
            if (bt_esito_cambiato(chiave, BT_E_NON_ABILITABILE))
                LOGW("%s: risveglio non abilitabile (%s): %s", e->d_name, path + strlen(radice), strerror(errno));
            (*incapaci)++;
        }
    }
    closedir(d);
    return ok;
}

/* valore di vendor.chuwi.sospensione.btrisveglio dai contatori */
static const char *esito_bt(int ok, int inc, int non_nec, char *num, size_t n) {
    if (ok > 0) {
        snprintf(num, n, "%d", ok);
        return num;
    }
    return inc ? "non-supportato" : (non_nec ? "non-realtek" : "nessuno");
}

/* ---- 3. Bluetooth senza adattatore -------------------------------------------------------------- */

static int adattatore_bt(void) {
    char dir[PATH_MAX];
    DIR *d = opendir(pct(dir, sizeof dir, "/sys/class/bluetooth"));
    struct dirent *e;
    int trovato = 0;
    if (!d) return 0;
    while ((e = readdir(d)) != NULL)
        if (strncmp(e->d_name, "hci", 3) == 0 && !strchr(e->d_name, ':')) trovato = 1; /* hci0, non hci0:1 */
    closedir(d);
    return trovato;
}

/* firma dell'elenco dei dispositivi di input: cambia quando ne compare o sparisce uno */
static unsigned long firma_input(void) {
    char dir[PATH_MAX];
    DIR *d = opendir(pct(dir, sizeof dir, "/sys/class/input"));
    struct dirent *e;
    unsigned long h = 5381;
    if (!d) return 0;
    while ((e = readdir(d)) != NULL) {
        const char *c;
        unsigned long s = 0;
        for (c = e->d_name; *c; c++) s = s * 131 + (unsigned char)*c; /* indipendente dall'ordine: somma */
        h += s;
    }
    closedir(d);
    return h;
}

static void ferma(int sig) {
    (void)sig;
    fermati = 1;
}

static long ms_ora(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)(ts.tv_sec * 1000L + ts.tv_nsec / 1000000L);
}

int main(int argc, char **argv) {
    char cmdline[4096] = "", valore[32];
    int una_volta = 0, guardia_bt = 1, cambiati = 0, riconosciuti;
    int bt_risveglio = 1, bt_ok = -1, bt_inc = 0, bt_camb = 0, bt_nn = 0;
    long inizio, intervallo = INTERVALLO_MS, attesa_bt = ATTESA_BT_S * 1000L;
    enum { BT_ATTESA, BT_SPENTO, BT_OK } bt = BT_ATTESA;
    unsigned long firma;
    char num[16];
    int i;

    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--una-volta") == 0) una_volta = 1;
        else {
            fprintf(stderr, "uso: chuwi-sospensione [--una-volta]\n");
            return 2;
        }
    }
#ifdef CHUWI_PROVA
    if (getenv("CHUWI_SYSFS")) radice = getenv("CHUWI_SYSFS");
    if (getenv("CHUWI_CMDLINE_FILE")) file_cmdline = getenv("CHUWI_CMDLINE_FILE");
    if (getenv("CHUWI_INTERVALLO_MS")) intervallo = atol(getenv("CHUWI_INTERVALLO_MS"));
    if (getenv("CHUWI_ATTESA_BT_MS")) attesa_bt = atol(getenv("CHUWI_ATTESA_BT_MS"));
#endif

    signal(SIGTERM, ferma);
    signal(SIGINT, ferma);
    {
        char cl[PATH_MAX];
        leggi(file_cmdline ? file_cmdline : pct(cl, sizeof cl, "/proc/cmdline"), cmdline, sizeof cmdline);
    }
    if (param_cmdline(cmdline, "chuwi.sospensione.bt", valore, sizeof valore) && strcmp(valore, "0") == 0) guardia_bt = 0;

    if (param_cmdline(cmdline, "chuwi.bt_risveglio", valore, sizeof valore) && strcmp(valore, "0") == 0) bt_risveglio = 0;

    scegli_modo(cmdline);
    riconosciuti = scansiona_input(&cambiati);
    snprintf(num, sizeof num, "%d", riconosciuti);
    imposta_prop(PROP_RISVEGLI, num);
    LOGI("sorgenti di risveglio riconosciute: %d, file power/wakeup abilitati: %d", riconosciuti, cambiati);
    if (!bt_risveglio) {
        LOGI("risveglio dei controller Bluetooth USB spento (chuwi.bt_risveglio=0)");
        imposta_prop(PROP_BT_RISVEGLIO, "spento");
    } else {
        bt_ok = scansiona_bt(&bt_camb, &bt_inc, &bt_nn);
        imposta_prop(PROP_BT_RISVEGLIO, esito_bt(bt_ok, bt_inc, bt_nn, num, sizeof num));
    }
    if (una_volta) return 0;

    firma = firma_input();
    inizio = ms_ora();
    if (!guardia_bt) {
        LOGI("guardia del Bluetooth spenta (chuwi.sospensione.bt=0)");
        bt = BT_OK;
    }
    while (!fermati) {
        struct timespec dorme = {intervallo / 1000, (intervallo % 1000) * 1000000L};
        nanosleep(&dorme, NULL);
        if (fermati) break;
        if (firma_input() != firma) {
            int n = 0;
            firma = firma_input();
            riconosciuti = scansiona_input(&n);
            cambiati += n;
            snprintf(num, sizeof num, "%d", riconosciuti);
            imposta_prop(PROP_RISVEGLI, num);
        }
        if (bt_risveglio) { /* controller comparso dopo (hotplug) o ricomparso con un altro indirizzo */
            int c = 0, inc = 0, nn = 0, ok = scansiona_bt(&c, &inc, &nn);
            if (ok != bt_ok || inc != bt_inc || nn != bt_nn) {
                bt_ok = ok;
                bt_inc = inc;
                bt_nn = nn;
                imposta_prop(PROP_BT_RISVEGLIO, esito_bt(ok, inc, nn, num, sizeof num));
            }
        }
        if (bt == BT_ATTESA) {
            if (adattatore_bt()) {
                bt = BT_OK;
            } else if (ms_ora() - inizio >= attesa_bt) {
                LOGW("nessun adattatore Bluetooth dopo %ld s: spengo il Bluetooth (terrebbe sveglia la macchina)", attesa_bt / 1000);
                imposta_prop(PROP_BT, "spegni");
                bt = BT_SPENTO;
            }
        } else if (bt == BT_SPENTO && adattatore_bt()) {
            LOGI("adattatore Bluetooth comparso: riaccendo il Bluetooth");
            imposta_prop(PROP_BT, "accendi");
            bt = BT_OK;
        }
    }
    return 0;
}
