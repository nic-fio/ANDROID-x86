/*
 * Ponte fra l'app "AOSP Live" (app/installa/) e il motore di installazione chuwi-installa (R-I4).
 *
 * Lo avvia init (init.installa.rc) quando l'app scrive una proprieta' sys.chuwi.installa.*; gira nel dominio SELinux
 * chuwi_installa (sepolicy-system-ext/private/chuwi_installa.te): e' l'unico processo dell'immagine che puo' scrivere sui
 * dischi. L'app NON tocca i dischi: passa solo il nome del disco e legge qui sotto l'uscita del motore.
 *
 * uso:  chuwi-installa-ponte elenca   <id>
 *       chuwi-installa-ponte installa <id> <disco>
 *
 * Fa solo tre cose:
 *   1. controlla gli argomenti (id numerico, nome del disco fatto di minuscole e cifre) e che si sia in live
 *      (ro.boot.chuwi_live=1): nel sistema installato il disco su cui si gira NON e' escluso dal motore (non c'e' una
 *      chiavetta da proteggere), quindi li' il ponte rifiuta di installare;
 *   2. lancia il motore (MOTORE qui sotto) con l'interfaccia fissata:
 *        chuwi-installa --elenca
 *        chuwi-installa --installa <disco> --conferma CANCELLA
 *      (la conferma vera, doppia, l'ha gia' data l'utente nell'app);
 *   3. copia l'uscita del motore, riga per riga, in /data/chuwi-installa/<azione>.txt, preceduta da "ID <id>" e seguita
 *      da "FINE <codice di uscita>": l'app la legge da li' (la cartella la crea init, tipo chuwi_installa_data_file,
 *      leggibile dall'app).
 * Se il motore tace troppo a lungo lo ferma e chiude con "FINE 124".
 *
 * Il motore (app/installa/motore/) e' installato come MOTORE; se cambia il percorso va cambiata anche la riga omonima di
 * sepolicy-system-ext/private/file_contexts (stessa etichetta del ponte).
 */
#define LOG_TAG "chuwi-installa-ponte"

#include <android/log.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/system_properties.h>
#include <sys/wait.h>
#include <unistd.h>

#define MOTORE "/system_ext/bin/chuwi-installa"
#define CARTELLA "/data/chuwi-installa"
#define SILENZIO_ELENCA_MS 120000   /* nessuna riga dal motore */
#define SILENZIO_INSTALLA_MS 600000

#define LOG(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)

static int tutto_scritto(int fd, const char *p, size_t n) {
    while (n > 0) {
        ssize_t w = write(fd, p, n);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        p += w;
        n -= (size_t)w;
    }
    return 0;
}

static int numero_valido(const char *s) {
    size_t n = strlen(s);
    if (n == 0 || n > 18) return 0;
    for (size_t i = 0; i < n; i++)
        if (!isdigit((unsigned char)s[i])) return 0;
    return 1;
}

/* nome-kernel di un disco: minuscole e cifre, da 1 a 31 caratteri (sda, nvme0n1, mmcblk0) */
static int disco_valido(const char *s) {
    size_t n = strlen(s);
    if (n == 0 || n > 31) return 0;
    for (size_t i = 0; i < n; i++)
        if (!islower((unsigned char)s[i]) && !isdigit((unsigned char)s[i])) return 0;
    return 1;
}

static int in_live(void) {
    char v[PROP_VALUE_MAX] = "";
    __system_property_get("ro.boot.chuwi_live", v);
    return strcmp(v, "1") == 0;
}

int main(int argc, char **argv) {
    const char *azione = argc > 1 ? argv[1] : "";
    int installa = strcmp(azione, "installa") == 0;
    if (!installa && strcmp(azione, "elenca") != 0) {
        LOG("azione sconosciuta: %s", azione);
        return 2;
    }
    if (argc != (installa ? 4 : 3) || !numero_valido(argv[2]) || (installa && !disco_valido(argv[3]))) {
        LOG("argomenti non validi per %s", azione);
        return 2;
    }
    const char *id = argv[2];
    const char *disco = installa ? argv[3] : NULL;

    char percorso[128];
    snprintf(percorso, sizeof percorso, CARTELLA "/%s.txt", azione);
    int out = open(percorso, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (out < 0) {
        LOG("impossibile scrivere %s: %s", percorso, strerror(errno));
        return 1;
    }
    fchmod(out, 0644); /* init lancia i servizi con umask 077: l'app (altro uid) deve poter leggere */
    char riga[256];
    int n = snprintf(riga, sizeof riga, "ID %s\n", id);
    tutto_scritto(out, riga, (size_t)n);

    if (!in_live()) {
        LOG("rifiutato: non si e' in live (ro.boot.chuwi_live != 1)");
        n = snprintf(riga, sizeof riga, "%s: NO (l'installazione e' disponibile solo avviando dalla chiavetta)\nFINE 1\n",
                     installa ? "ESITO" : "ELENCO");
        tutto_scritto(out, riga, (size_t)n);
        close(out);
        return 1;
    }

    int p[2], e[2]; /* p: stdout del motore (righe per l'app), e: stderr (diagnostica, va solo nel logcat) */
    if (pipe2(p, O_CLOEXEC) < 0 || pipe2(e, O_CLOEXEC) < 0) {
        LOG("pipe: %s", strerror(errno));
        return 1;
    }
    LOG("avvio del motore: %s %s%s%s (richiesta %s)", MOTORE, installa ? "--installa " : "--elenca", installa ? disco : "",
        installa ? " --conferma CANCELLA" : "", id);
    pid_t figlio = fork();
    if (figlio < 0) {
        LOG("fork: %s", strerror(errno));
        return 1;
    }
    if (figlio == 0) {
        int nul = open("/dev/null", O_RDONLY);
        if (nul >= 0) dup2(nul, 0);
        dup2(p[1], 1);
        dup2(e[1], 2);
        if (installa)
            execl(MOTORE, MOTORE, "--installa", disco, "--conferma", "CANCELLA", (char *)NULL);
        else
            execl(MOTORE, MOTORE, "--elenca", (char *)NULL);
        LOG("exec di %s fallita: %s", MOTORE, strerror(errno));
        _exit(127);
    }
    close(p[1]);
    close(e[1]);

    int silenzio_ms = installa ? SILENZIO_INSTALLA_MS : SILENZIO_ELENCA_MS;
    int scaduto = 0;
    char buf[4096];
    int aperto_e = 1;
    for (;;) {
        struct pollfd pf[2] = {{.fd = p[0], .events = POLLIN}, {.fd = aperto_e ? e[0] : -1, .events = POLLIN}};
        int r = poll(pf, 2, silenzio_ms);
        if (r < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (r == 0) {
            scaduto = 1;
            break;
        }
        if (aperto_e && (pf[1].revents & (POLLIN | POLLHUP))) {
            ssize_t k = read(e[0], buf, sizeof buf - 1);
            if (k > 0) {
                buf[k] = 0;
                __android_log_write(ANDROID_LOG_INFO, LOG_TAG, buf);
            } else if (k == 0 || errno != EINTR) {
                aperto_e = 0;
            }
        }
        if (pf[0].revents & (POLLIN | POLLHUP)) {
            ssize_t k = read(p[0], buf, sizeof buf);
            if (k < 0 && errno == EINTR) continue;
            if (k <= 0) break;
            if (tutto_scritto(out, buf, (size_t)k) < 0) break;
        }
    }
    int codice;
    if (scaduto) {
        kill(figlio, SIGKILL);
        codice = 124;
        LOG("il motore non risponde da %d s: fermato", silenzio_ms / 1000);
        n = snprintf(riga, sizeof riga, "%s: NO (il motore non risponde)\n", installa ? "ESITO" : "ELENCO");
        tutto_scritto(out, riga, (size_t)n);
    }
    int st = 0;
    while (waitpid(figlio, &st, 0) < 0 && errno == EINTR) {}
    if (!scaduto) codice = WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
    n = snprintf(riga, sizeof riga, "FINE %d\n", codice);
    tutto_scritto(out, riga, (size_t)n);
    fsync(out);
    close(out);
    LOG("motore finito con codice %d", codice);
    return 0;
}
